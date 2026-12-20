@tool
extends RefCounted
## Shared planning and verification for local specialists and structured briefs.
const Store = preload("res://addons/grove/workspace.gd")
const Model = preload("res://addons/grove/model.gd")
const English = preload("res://addons/grove/english.gd")
const Explorer = preload("res://addons/grove/explorer.gd")
const Graph = preload("res://addons/grove/graph.gd")
const MAX_TASKS = 12
const MAX_REPAIRS = 2
const AUTHOR = {"actors":"gameplay","items":"gameplay","props":"level","enemies":"combat",
	"zones":"level","goals":"gameplay","dialogue":"quests","quests":"quests","factions":"gameplay"}
var source: Dictionary
var draft: Dictionary
var operations = []
var logbook = []
var repairs = []
var routes = []
var claims = {}
var preferences = {}
var before: Dictionary
var attempts = 0
var active = {}
var submitter: Callable
var progress: Callable

static func is_blank(w:Dictionary) -> bool:
	if w.has("partition") or w.has("textures"): return false
	var Migration = preload("res://runtime/migration.gd")
	return Migration.fingerprint(w)==Migration.fingerprint(Store.blank())

static func compile(text:String, base:Dictionary, focus:Dictionary={}) -> Dictionary:
	var work = new()
	work._start(base,focus)
	var failure = work._offline(text)
	if failure: return {"error":failure}
	return work._finish()

func _start(base:Dictionary,focus:Dictionary):
	source = base
	draft = base
	active = focus
	before = Explorer.explore(source)

static func _parts(text:String) -> Array:
	# Honor decimal numbers, scoped IDs and quoted dialogue.
	var result = []
	var quoted = false
	var current = ""
	var body = text.replace("“",'"').replace("”",'"').replace("\r","\n")+"\n"
	for i in body.length():
		var c = body[i]
		if c=='"': quoted = not quoted
		if c=="\n" or (not quoted and (c==";" or (c=="." and body[i+1] in [" ","\t","\n"]))):
			var clause = current.strip_edges()
			if clause and not clause.begins_with("#"): result.append(clause)
			current = ""
		else: current+=c
	return result

func _owner(op:Dictionary) -> String:
	if op.op=="patch" and op.get("table")=="actors" and op.value.has("elevation"):return "level"
	if op.op=="project" and op.value.has("spawn_elevation"):return "structures"
	if op.get("table")=="props" and (op.value.has("level") or op.value.has("elevation") or op.value.has("arrival_elevation")):return "structures"
	if op.op=="project" and op.value.keys()==["partition"]: return "partition"
	if op.op=="project" and op.value.keys()==["textures"]: return "atlas"
	if op.op=="project" and op.value.keys()==["exchange"]: return "economy"
	if op.op=="project" and op.value.keys()==["diplomacy"]: return "diplomacy"
	if op.op=="project" and op.value.keys()==["saves"]: return "continuity"
	if op.op=="project" and op.value.keys()==["lore"]: return "archivist"
	if op.op=="project" and op.value.keys()==["localization"]: return "translation"
	if op.op=="project" and op.value.keys()==["builds"]: return "progression"
	if op.op=="project" and op.value.keys()==["simulation"]: return "simulation"
	if op.op=="project": return "lighting" if op.value.has("theme") else "general"
	if op.op=="patch":
		for role in ["terrain","architecture","detail","residents","deadlines","translation","sculpting","surfaces","voices","rigging","acting","tactics","simulation","textures","writing","animation","modeling","lighting"]:
			var matches = true
			for key in op.value:
				if not Model._permitted(Model.CEILING[role],op.table,key): matches = false
			if matches: return role
		if op.table=="props" and op.value.has("requires"): return "gameplay"
	return AUTHOR[op.table]

func _note(role:String, line:String, count:int):
	logbook.append({"role":role,"task":line.left(360),"edits":count})

func _sim_fields(w:Dictionary) -> Dictionary:
	var fields = {}
	for key in w.get("simulation",{}):
		var value=w.simulation[key]
		if key=="streaming" and value is Dictionary:
			for subkey in value: fields["simulation.streaming."+subkey]=value[subkey]
		else:
			fields["simulation."+key]=value
	return fields

func _sim_changes(before_world:Dictionary,after_world:Dictionary) -> Dictionary:
	var a=_sim_fields(before_world)
	var b=_sim_fields(after_world)
	var changes={}
	for k in a.keys()+b.keys():
		if a.get(k)!=b.get(k): changes[k]=b.get(k)
	return changes

# Independent storage controls can compose without overwriting one another.
func _storage_changes(a:Dictionary,b:Dictionary)->Dictionary:
	var result={}
	for name in ["partition","textures"]:
		if a.get(name)==b.get(name):continue
		result[name]=b.has(name)
		if not b.has(name):continue
		var old=a.get(name,{})
		for key in b[name]:
			if b[name][key]!=old.get(key):result[name+"."+key]=b[name][key]
	return result

func _local_ops(plan:Dictionary, label:String) -> String:
	if plan.has("error"): return str(plan.error)
	var owners = {}
	for op in plan.ops:
		if op.op=="remove": return "Briefs cannot delete records. Review removals separately in English mode."
		var role = _owner(op)
		var denied = Model.authorize({"ops":[op]},role)
		if denied: return denied
		owners[role] = int(owners.get(role,0))+1
		if op.op=="patch":
			for field in op.value: claims[op.table+"."+op.id+"."+field] = op.value[field]
	var candidate = Store.apply(draft,plan)
	if candidate.has("error"): return candidate.error
	for name in ["start","spawn","spawn_elevation","builds","saves","localization","lore","memory","components","bindings","exchange","diplomacy"]:
		if draft.get(name)!=candidate.world.get(name): claims[name]=candidate.world.get(name)
	claims.merge(_sim_changes(draft,candidate.world),true)
	claims.merge(_storage_changes(draft,candidate.world),true)
	for role in owners: _note(role,label,owners[role])
	operations.append_array(plan.ops)
	draft = candidate.world
	return ""

static func _key(name:String) -> String:
	return RegEx.create_from_string("[^a-z0-9]+").sub(name.to_lower(),"_",true).trim_suffix("_")

static func _usable(world:Dictionary,zone:String,p:Array) -> bool:
	for table in ["props","actors","enemies"]:
		for rec in world[table].values():
			if rec.zone==zone and Vector2(rec.pos[0]-p[0],rec.pos[1]-p[1]).length()<1.9: return false
	return true

func _passage(a:String,b:String,reverse:bool) -> Dictionary:
	for r in draft.props.values():
		if r.zone==a and r.kind=="portal" and r.to==b: return {}
	var id = a+"_to_"+b
	if id.length()>48: id = id.left(38)+"_"+id.sha256_text().left(9)
	if draft.props.has(id): return {"error":"Choose a different ID for props."+id}
	var point = []
	var arrival = []
	for x in [0,4,-4,8,-8,12,-12,16,-16]:
		var p = [x,10 if reverse else -6]
		if point.is_empty() and _usable(draft,a,p): point=p
		var dest = [x,-3 if reverse else 6]
		if arrival.is_empty() and _usable(draft,b,dest): arrival=dest
	if point.is_empty() or arrival.is_empty(): return {"error":"Place a portal manually between %s and %s."%[a,b]}
	return {"op":"put","table":"props","id":id,"value":{
		"name":"To "+draft.zones[b].name,"kind":"portal","zone":a,"pos":point,"to":b,"arrival":arrival}}

func _connect(places:String,paired:bool) -> String:
	var names = RegEx.create_from_string("(?i)\\s+(?:to|then)\\s+").sub(places,"\n",true).split("\n")
	if names.size()<2 or names.size()>13: return "Link 2–13 zones, e.g. Link Main (oasis) to Foundry (industrial)."
	var previous = ""
	for label in names:
		var m = RegEx.create_from_string("(?i)^([a-z][a-z0-9 _-]{0,46}?)(?:\\s*\\((oasis|industrial|empty|desert)\\))?$").search(label.strip_edges())
		if not m: return "Expected a zone name with optional style in parentheses. Check "+label+"."
		var title = m.get_string(1).strip_edges()
		var style = m.get_string(2).to_lower()
		var id = ""
		for test in draft.zones:
			if test==title.to_lower() or draft.zones[test].name.to_lower()==title.to_lower():
				if id!="": return "Ambiguous zone "+title+". Name the ID."
				id=test
		if id=="":
			id = _key(title)
			var err = _local_ops({"ops":[{"op":"put","table":"zones","id":id,"value":{"name":title,"style":style if style else "empty"}}]},"Create "+title)
			if err: return err
		elif style and style!=draft.zones[id].get("style"):
			var err = _local_ops({"ops":[{"op":"patch","table":"zones","id":id,"value":{"style":style}}]},"Set "+title+" to "+style)
			if err: return err
		if previous!="":
			if id==previous: return "A route needs different neighboring zones."
			for rev in ([false,true] if paired else [false]):
				var a = id if rev else previous
				var b = previous if rev else id
				var op = _passage(a,b,rev)
				if op.has("error"): return op.error
				if op.is_empty(): continue
				var err = _local_ops({"ops":[op]},"Connect "+a+" → "+b)
				if err: return err
				if not paired: routes.append([b,a])
		previous = id
	return ""

func _offline(text:String) -> String:
	var expanded=preload("res://addons/grove/series.gd").expand(text)
	if expanded.has("error"):return expanded.error
	text=expanded.text
	if text.length()>32768: return "Split this brief into smaller sections."
	var clauses = _parts(text)
	if clauses.size()>128 or clauses.is_empty(): return "Enter 1–128 sentences."
	var commands = []
	var connections = 0
	for c in clauses:
		var links = RegEx.create_from_string("(?i)^(link|connect|route through) (?!reputation )(.+)$").search(c)
		if links and not (links.get_string(1).to_lower()=="connect" and " with " in links.get_string(2).to_lower()):
			connections+=1
			if connections>4: return "Split the brief into sections with at most four route instructions each."
			var err = _connect(links.get_string(2),links.get_string(1).to_lower()!="route through")
			if err: return err
			continue
		var gate = RegEx.create_from_string("(?i)^unlock (.+?) after (.+)$").search(c)
		if gate:
			var name = gate.get_string(2)
			var flag = "solved_"+_key(name)
			commands.append("When "+name+" is complete set "+flag+" true")
			commands.append("Require "+flag+" is true for "+gate.get_string(1))
			continue
		var win = RegEx.create_from_string("(?i)^to (?:win|finish),? (.+)$").search(c)
		commands.append("Add a goal named Finish: "+win.get_string(1) if win else c)
	if commands:
		var plan = English.plan("\n".join(commands),draft,active)
		if plan.has("error"): return str(plan.error)
		# Unlock shortcuts must never erase an existing gate or payout.
		var touched = {}
		for op in plan.ops:
			if op.op!="patch": continue
			for key in op.value:
				if key not in ["requires","effects"]: continue
				var path = op.table+"."+op.id+"."+key
				var old = touched.get(path,draft.get(op.table,{}).get(op.id,{}).get(key,{}))
				if old and old!=op.value[key]: return path+" already has rules. Combine them explicitly in English mode."
				touched[path] = op.value[key]
		var err = _local_ops(plan,"Compose "+str(commands.size())+" instructions")
		if err: return err
	return ""

func _missing(report:Dictionary) -> Array:
	var need = {}
	for key in before.paths: need[key] = true
	for id in draft.get("goals",{}): need["goal."+id] = true
	for q in draft.quests:
		for stage in draft.quests[q].stages: need[q+"."+stage] = true
	for key in report.paths: need.erase(key)
	return need.keys()

func _finish() -> Dictionary:
	if operations.is_empty(): return {"error":"No new changes in this brief."}
	var report = Explorer.explore(draft)
	var missing = _missing(report)
	# Never unlock an existing gate. Try one reverse route pass only over
	# newly generated forward links, then rerun the complete check.
	if missing and routes and not report.truncated:
		var count = 0
		for pair in routes:
			var op = _passage(pair[0],pair[1],true)
			if op.has("error"): return op
			if op:
				var error = _local_ops({"ops":[op]},"Repair return travel on the requested route")
				if error: return {"error":error}
				count+=1
		if count:
			repairs.append("Unreachable at first · "+", ".join(missing)+". Added "+str(count)+(" return passage" if count==1 else " return passages")+" and verified the route.")
			report=Explorer.explore(draft)
			missing=_missing(report)
	if missing or report.truncated or before.truncated:
		return {"error":("Search limit reached. Split the brief." if report.truncated or before.truncated else "No route found for "+", ".join(missing)+". Check gates and return travel.")+" No edits saved."}
	for key in report.actions:
		var replay = Explorer.replay(draft,report.actions[key])
		if replay.get("error",""): return {"error":"Route replay failed for "+key+". "+str(replay.error)}
	var plan = {"ops":operations}
	var output = Store.apply(source,plan)
	if output.has("error"): return output
	if output.world!=draft: return {"error":"Combined handoffs diverged from the tested world."}
	return {"plan":plan,"world":draft,"tasks":logbook,"repairs":repairs,"routes":report.paths,"visited":report.visited}


# Team mode accepts either explicit calls at the end of a structured brief
# or a local director's proposed task list. Each worker sees the new draft.
# No model is allowed to invent permission to change existing world records.
const Trail = preload("res://addons/grove/trail.gd")
const DIRECTOR = """Split this design brief into 1–12 ordered tasks. Respond with JSON only, exactly
{"tasks":[{"role":"level","target":"new","request":"Create a zone with ID coast and a portal from main to it."},{"role":"textures","target":"props.dock","request":"Give the dock a wood texture."}]}
Use actual requests, consistent IDs, no examples. Role level creates connected zones and props. Role structures builds walkable rooms, multistory buildings, stairs, bridges, ramps, tunnels and decks. Gameplay creates actors, pickups, items and goals. Quests creates quests with dialogue and backlinks. Combat creates enemies. Only those roles may use target new. Target a single record like props.dock for writing (text), textures, modeling (shape), lighting (zones), animation (actor patrol) or combat. Use terrain for a selected zone's biome and landforms, architecture for a selected building's layout and detail for a procedural mesh's LOD distances. For the selected actor use level (position and elevation), animation (patrol stops), simulation (schedules and reactions) or residents (trust, memories and priorities). For elevated travel the project must have simulation enabled first. For a selected goal use deadlines (timer settings). Each task must leave all its references valid before the next task starts. Mention the exact IDs in every instruction. You may add new records. Edit existing records only if selected. Preserve unrelated records, permissions and game systems. Never delete. Return tasks only."""
const WORLD_ROLES = ["structures","simulation","progression","continuity","translation","archivist","economy","diplomacy","partition","atlas"]
const NEW_ROLES = ["gameplay","quests","level","combat","structures"]

static func team(text:String,base:Dictionary,focus:Dictionary,model,model_id:String="",notify:Callable=Callable()) -> Dictionary:
	var work = new()
	work._start(base,focus)
	work.progress = notify
	work.submitter = Callable(model,"request")
	return await work._run_team(text,model,model_id)

func _status(s:String):
	if progress.is_valid(): progress.call(s)

func _run_team(text:String,model,model_id:String) -> Dictionary:
	if text.length()>16000 or not text.strip_edges(): return {"error":"Use a brief between 1 and 16,000 characters."}
	var tasks = []
	var rules = []
	for line in text.split("\n"):
		var sentence = line.strip_edges()
		if not sentence: continue
		# Only the author can set a priority. A specialist reply never reaches this parser.
		var policy = RegEx.create_from_string(r"(?i)^keep (?:the )?(first|last) proposal for ([a-z][a-z0-9_]*(?:\.[a-z][a-z0-9_]*){0,2})\.?$").search(sentence)
		if policy:
			var field=policy.get_string(2).to_lower()
			if preferences.has(field): return {"error":"Choose a single priority for "+field+"."}
			preferences[field]=policy.get_string(1).to_lower()
			continue
		if sentence.begins_with("@"):
			var m = RegEx.create_from_string("^@([a-z]+) (new|world|[a-z]+\\.[a-z][a-z0-9_]{0,47}):\\s*(.+)$").search(sentence)
			if not m: return {"error":"Try @textures props.beacon: Give it a brushed metal surface."}
			tasks.append({"role":m.get_string(1),"target":m.get_string(2),"request":m.get_string(3)})
		else: rules.append(line)
	var explicit = not tasks.is_empty()
	if preferences and not explicit: return {"error":"Give each specialist an @role assignment when using a proposal priority."}
	if rules and rules[0].to_lower().begins_with("trail:"):
		if not is_blank(source): return {"error":"Trail creates a new route. Start with New empty sky or use Brief to extend this world."}
		var query = "\n".join(rules).substr(6).strip_edges()
		if query.is_empty(): return {"error":"Describe a trail through two to eight places."}
		var cfg = Model._config("general")
		if cfg.has("error"): return cfg
		_status("Planning a sequence of interactive places…")
		var reply = await model._ask(cfg,model_id,Trail.PROMPT+query)
		if reply.has("error"): return reply
		var spec = Trail.layout(Store.parse(reply.get("raw","") if reply.get("raw") is String else ""),query)
		if spec.has("error"): return spec
		repairs.append_array(spec.corrections)
		for k in ["zones","objects"]:
			var err = _local_ops({"ops":spec[k]},"Plan trail "+k)
			if err: return {"error":err}
		for index in range(1,spec.objects.size()):
			var a = spec.objects[index-1].value.zone
			var b = spec.objects[index].value.zone
			for link in [_passage(a,b,false),_passage(b,a,true)]:
				if link.has("error"): return link
				var err = _local_ops({"ops":[link]},"Add travel to "+link.value.to)
				if err: return {"error":err}
		var failure = _local_ops({"ops":[spec.goal]},"Verify the activation sequence")
		if failure: return {"error":failure}
		if not explicit: return _finish()
	elif explicit and rules:
		var err = _offline("\n".join(rules))
		if err: return {"error":err}
	elif not explicit:
		_status("Director is planning specialist tasks…")
		var cfg = Model._config("general")
		if cfg.has("error"): return cfg
		var focused = active.get("table")=="props" and source.props.has(active.get("id"))
		var question = DIRECTOR+"\nWorld data:\n"+Model._context(text,source,active)+"\nDesign brief:\n"+text
		var allowed = ["writing","textures","modeling"]
		if focused:
			var prop = source.props[active.id]
			var site_role = Model.Campaign.site_prop_role(prop)
			var options = '"writing" (text), "textures" (surface or tint), "modeling" (shape or size)'
			if prop.kind=="level":
				allowed.append("structures")
				options += ', "structures" (walkable geometry, elevation, doors, windows, rails, roof and stairs)'
			elif Model.RoomModel.can_design(source,active):
				allowed.append("structures")
				options += ', "structures" (convert this cube into any walkable interior and describe all its furnishings together as one task)'
			elif prop.has("room_id"):
				allowed.append("structures")
				options += ', "structures" (replace this furnishing with a different object)'
			if site_role:
				allowed.append(site_role)
				options += ', "architecture" (building layout, doors, roof, windows, walls)' if site_role=="architecture" else ', "detail" (mesh detail distances or LOD)'
			question = """You are planning edits to a single %s. For each requested change choose a specialist and task. Return ONLY a JSON dictionary mapping role to task. Keys must be one of %s. Do not add other fields. Split requests. Example: {"writing":"Set text to Rain","textures":"Give it a wood texture."}
Request: %s"""%[prop.kind,options,text]
		var reply = await model._ask(cfg,model_id,question)
		if reply.has("error"): return reply
		var doc = Store.parse(reply.get("raw","") if reply.get("raw") is String else "")
		if focused:
			for role in doc:
				if role not in allowed: return {"error":"Choose a supported role for this prop from "+", ".join(allowed)+"."}
				tasks.append({"role":role,"request":doc[role],"target":"props."+active.id})
		elif doc.size()==1 and doc.get("tasks") is Array:
			tasks=doc.tasks
		else:
			return {"error":"The director did not return a task list. Edit the brief or use explicit @role lines."}
	if tasks.is_empty() or tasks.size()>MAX_TASKS: return {"error":"Use 1–12 tasks per team brief."}
	var calls = 0
	for step in tasks:
		if not step is Dictionary or step.size()!=3 or not step.get("role") is String or step.role=="general" or step.role not in Model.roles() or not step.get("request") is String or not step.request.strip_edges() or step.request.length()>1600 or not step.get("target") is String:
			return {"error":"A team task needs a non-director role, target and a request under 1,600 characters."}
		var scope = {}
		if step.target=="world":
			if not explicit or step.role not in WORLD_ROLES: return {"error":"Use an explicit @role world assignment for project settings."}
			scope={"table":"project"}
		elif step.target=="new":
			if step.role not in NEW_ROLES: return {"error":"Select a record for "+step.role+"."}
		else:
			var ref = step.target.split(".")
			if ref.size()!=2 or not ref[0] in Graph.TABLES or not draft.get(ref[0],{}).has(ref[1]):
				return {"error":"A handoff targets an unknown record. Check "+step.target+"."}
			scope = {"table":ref[0],"id":ref[1]}
			if not explicit and source.get(ref[0],{}).has(ref[1]) and scope!=active:
				return {"error":"The director tried to edit an unselected record ("+step.target+"). Select it or name the target on an @role line."}
		calls+=1
		var prompt = step.request
		# Recover the user's exact quote. A director may otherwise paraphrase
		# dialogue or substitute single quotes in its task description.
		if not explicit and step.role=="writing" and active.get("table")=="props":
			var quoted = RegEx.create_from_string('"([^"]+)"').search_all(text)
			if quoted.size()==1 and quoted[0].get_string(1) in prompt:
				prompt = "Set the text to "+JSON.stringify(quoted[0].get_string(1))
		while true:
			_status("%d / %d   ·   %s   ·   %s"%[calls,tasks.size(),step.role.capitalize(),step.target])
			var plan = await submitter.call(prompt,draft.duplicate(true),{} if scope.get("table")=="project" else scope,step.role,model_id)
			var issue = _check_worker(plan,scope,step.role,explicit)
			if issue.has("error"):
				var reason = str(issue.error)
				if not issue.get("retry",false) or attempts>=MAX_REPAIRS:
					return {"error":step.role.capitalize()+" could not complete "+step.target+". "+reason+" Nothing saved."}
				attempts+=1
				repairs.append("Retry %d · %s · %s"%[attempts,step.role,reason.left(200)])
				prompt=step.request+"\nCorrect the failed proposal. "+reason.left(460)+" Return the entire corrected change for this task only."
				continue
			draft=issue.world
			var accepted=issue.get("accepted",plan.ops)
			operations.append_array(accepted)
			_note(step.role,step.target+" · "+step.request,accepted.size())
			break
	return _finish()

func _check_worker(plan:Dictionary,scope:Dictionary,role:String,explicit:bool) -> Dictionary:
	if plan.has("error"): return {"error":str(plan.error)}
	var denied = Model.authorize(plan,role)
	if not denied: denied = Model.check_scope(plan,scope,draft,role)
	if denied: return {"error":denied}
	var own = {}
	var accepted = []
	var decisions = []
	var expanding=false
	for original in plan.ops:
		var op=original.duplicate(true)
		if scope.get("table")=="project":
			if op.op!="project" or role not in WORLD_ROLES or not explicit:
				return {"error":"Only explicit world assignments can edit project settings."}
			# Simulation and partitioning are resolved by changed subfield below.
		elif scope.is_empty():
			if op.op!="put": return {"error":"A new-record task can only create records."}
		elif expanding and op.op=="put" and op.table=="props" and op.value.get("room_id")==scope.id:
			if draft.props.has(op.id):return {"error":"Room furnishings need new IDs."}
		else:
			var target = Model._target(draft,scope,role)
			if op.op!="patch" or op.table!=target.table or op.id!=target.id:
				return {"error":"Only patch the assigned target."}
			if role=="structures" and Model.RoomModel.can_design(draft,scope) and op.value.get("kind")=="level" and op.value.get("level") is Dictionary and op.value.level.get("shape")=="room":
				expanding=true
			if not explicit and source.get(op.table,{}).has(op.id) and op.table!=scope.table:
				if source.get(scope.table,{}).get(scope.id,{}).get("dialogue")!=op.id:
					return {"error":"A dialogue handoff cannot redirect edits to another record."}
		for field in op.value.keys():
			if op.op=="put" or (op.op=="project" and field in ["simulation","partition","textures"]): continue
			var key = field if op.op=="project" else op.table+"."+op.id+"."+field
			if own.has(key) and own[key]!=op.value[field]: return {"error":"One response changed "+key+" twice."}
			if claims.has(key) and claims[key]!=op.value[field]:
				var choice=_resolve_conflict(key,op.value[field],decisions)
				if not choice: return _conflict(key,op.value[field])
				if choice=="first":
					op.value.erase(field)
					continue
			own[key]=op.value[field]
		if op.value: accepted.append(op)
	# Validate the full answer, even edits later excluded by a preference.
	var result=Store.apply(draft,plan)
	if result.has("error"): return {"error":result.error,"retry":true}
	var storage=_storage_changes(draft,result.world)
	for key in storage:
		var proposed=storage[key]
		if claims.has(key) and claims[key]!=proposed:
			var choice=_resolve_conflict(key,proposed,decisions)
			if not choice: return _conflict(key,proposed)
			if choice=="first":
				if key in ["partition","textures"]:
					accepted.clear()
					break
				accepted[0].value[key.get_slice(".",0)][key.get_slice(".",1)]=claims[key]
				continue
		own[key]=proposed
	for key in _sim_changes(draft,result.world):
		var proposed=_sim_fields(result.world).get(key)
		if claims.has(key):
			var choice=_resolve_conflict(key,proposed,decisions)
			if not choice: return _conflict(key,proposed)
			if choice=="first":
				var parts=key.split(".")
				var cfg=accepted[0].value.get("simulation")
				if not cfg is Dictionary: return {"error":"Reset simulation separately."}
				var parent=cfg
				if parts.size()==3:
					if not cfg.has("streaming"): cfg.streaming={}
					parent=cfg.streaming
				if claims[key]==null: parent.erase(parts[-1])
				else: parent[parts[-1]]=claims[key]
				continue
		own[key]=proposed
	if decisions:
		result=Store.apply(draft,{"ops":accepted}) if accepted else {"world":draft}
		if result.has("error"): return result
		repairs.append_array(decisions)
	elif not Store.compare(draft,result.world): return {"error":"No changes to the assigned target."}
	if plan.has("room_warnings"):repairs.append_array(Array(plan.room_warnings))
	claims.merge(own,true)
	result.accepted=accepted
	return result

func _resolve_conflict(key:String, value, decisions:Array) -> String:
	var choice=preferences.get(key,"")
	if choice:
		decisions.append("Kept the %s proposal for %s. Earlier %s · later %s"%[choice,key,JSON.stringify(claims[key]).left(120),JSON.stringify(value).left(120)])
	return choice

func _conflict(key:String, value) -> Dictionary:
	return {"error":"Two proposals disagree on %s (%s or %s). Add a line “Keep the first proposal for %s” or “Keep the last proposal for %s” to the explicit team brief."%[key,JSON.stringify(claims[key]).left(100),JSON.stringify(value).left(100),key,key]}
