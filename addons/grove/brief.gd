@tool
extends RefCounted
## Shared planning and verification for local specialists and structured briefs.
const Store = preload("res://addons/grove/workspace.gd")
const Model = preload("res://addons/grove/model.gd")
const English = preload("res://addons/grove/english.gd")
const Explorer = preload("res://addons/grove/explorer.gd")
const Graph = preload("res://addons/grove/graph.gd")
const Placement=preload("res://addons/grove/scene_placement.gd")
const AUTHOR = {"actors":"gameplay","items":"gameplay","props":"level","enemies":"combat",
	"zones":"level","goals":"gameplay","dialogue":"quests","quests":"quests","factions":"gameplay"}
var source: Dictionary
var draft: Dictionary
var operations = []
var logbook = []
var repairs = []
var stopped = ""
var routes = []
var claims = {}
var preferences = {}
var before: Dictionary
var active = {}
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
	if op.op=="remove": return "general"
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

func _connect(places:String,paired:bool) -> String:
	var names = RegEx.create_from_string("(?i)\\s+(?:to|then)\\s+").sub(places,"\n",true).split("\n")
	if names.size()<2 or names.size()>13: return "Link 2–13 zones, e.g. Link Main (oasis) to Foundry (industrial)."
	var previous = ""
	for label in names:
		var m = RegEx.create_from_string("(?i)^([a-z][a-z0-9 _-]*?)(?:\\s*\\((oasis|industrial|empty|desert)\\))?$").search(label.strip_edges())
		if not m: return "Expected a zone name with optional style in parentheses. Check "+label+"."
		var title = m.get_string(1).strip_edges()
		var style = m.get_string(2).to_lower()
		var hit = Graph.match_id(draft.zones, title, true)
		if hit.has("ambiguous"): return "Ambiguous zone "+title+". Name the ID."
		var id = hit.get("id", "")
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
				var op = Placement.passage(draft,a,b,rev)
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
		if not draft.quests[q].get("stages") is Dictionary: continue
		for stage in draft.quests[q].stages: need[q+"."+stage] = true
	for key in report.paths: need.erase(key)
	return need.keys()

func _finish() -> Dictionary:
	var report = Explorer.explore(draft)
	var missing = _missing(report)
	# Never unlock an existing gate. Try one reverse route pass only over
	# newly generated forward links, then rerun the complete check.
	if missing and routes and not report.truncated:
		var count = 0
		for pair in routes:
			var op = Placement.passage(draft,pair[0],pair[1],true)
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
	return _proposal(report)

func _proposal(report:Dictionary) -> Dictionary:
	if operations.is_empty(): return {"error":"\n".join(["No new changes in this brief."]+repairs)}
	var plan = {"ops":operations}
	var output = Store.apply(source,plan)
	if output.has("error"): return output
	if output.world!=draft: return {"error":"Combined handoffs diverged from the tested world."}
	return {"plan":plan,"world":draft,"tasks":logbook,"repairs":repairs,"routes":report.paths,"visited":report.visited}


const Trail = preload("res://addons/grove/trail.gd")
const Director = preload("res://addons/grove/director.gd")
static func team(text:String,base:Dictionary,focus:Dictionary,model,model_id:String="",notify:Callable=Callable()) -> Dictionary:
	var work = new()
	work._start(base,focus)
	work.progress = notify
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
		var policy = RegEx.create_from_string(r"(?i)^keep (?:the )?(first|last) proposal for ([^ \t.]+(?:\.[^ \t.]+){0,2})\.?$").search(sentence)
		if policy:
			var parts=policy.get_string(2).split(".")
			var field=policy.get_string(2).to_lower()
			if parts.size()>=2 and parts[0].to_lower() in Model.TABLES:
				var tbl=parts[0].to_lower()
				var hit=Graph.match_id(draft.get(tbl,{}),parts[1])
				if hit.has("ambiguous"): return {"error":"Ambiguous record "+parts[1]+" in "+policy.get_string(2)+"."}
				parts[0]=tbl
				parts[1]=hit.get("id",parts[1])
				if parts.size()==3: parts[2]=parts[2].to_lower()
				field=".".join(parts)
			if preferences.has(field): return {"error":"Choose a single priority for "+field+"."}
			preferences[field]=policy.get_string(1).to_lower()
			continue
		if sentence.begins_with("@"):
			var m = RegEx.create_from_string("^@([a-z]+) (new|world|[a-z]+\\.[^ :\\t\\r\\n]{1,48}):\\s*(.+)$").search(sentence)
			if not m: return {"error":"Try @textures props.beacon: Give it a brushed metal surface."}
			tasks.append({"role":m.get_string(1),"target":m.get_string(2),"request":m.get_string(3)})
		else: rules.append(line)
	var explicit = not tasks.is_empty()
	if preferences and not explicit: return {"error":"Give each specialist an @role assignment when using a proposal priority."}
	if rules and rules[0].to_lower().begins_with("trail:"):
		if not is_blank(source): return {"error":"Trail creates a new route. Start with New empty sky or use Brief to extend this world."}
		var query = "\n".join(rules).substr(6).strip_edges()
		if query.is_empty(): return {"error":"Describe a trail."}
		var cfg = Model._config("general")
		if cfg.has("error"): return cfg
		_status("Planning a sequence of interactive places…")
		var review = {}
		var layout = func(raw): return Trail.layout(Store.parse(raw))
		var spec = await Model.Feedback.single(model,cfg,model_id,Trail.PROMPT+query,layout,review)
		repairs.append_array(review.notes)
		if spec.has("error"): return spec
		for k in ["zones","objects"]:
			var err = _local_ops({"ops":spec[k]},"Plan trail "+k)
			if err: return {"error":err}
		for index in range(1,spec.objects.size()):
			var a = spec.objects[index-1].value.zone
			var b = spec.objects[index].value.zone
			for link in [Placement.passage(draft,a,b,false),Placement.passage(draft,b,a,true)]:
				if link.has("error"): return link
				var err = _local_ops({"ops":[link]},"Add travel to "+link.value.to)
				if err: return {"error":err}
		var failure = _local_ops({"ops":[spec.goal]},"Verify the activation sequence")
		if failure: return {"error":failure}
		if not explicit: return _proposal(Explorer.explore(draft))
	elif explicit and rules:
		var err = _offline("\n".join(rules))
		if err: return {"error":err}
	elif not explicit:
		_status("Director is planning specialist tasks…")
		var answer = await Director.request(model,model_id,text,source,active,repairs)
		if answer.has("error"): return answer
		tasks = answer.tasks
	var calls = 0
	var dir_streak = 0
	while calls<tasks.size():
		var step = tasks[calls]
		var scope = Director.scope_for(step,explicit,draft,source,active)
		var result = scope
		if not scope.has("error"):
			var prompt = step.request
			# Recover the author's exact quote even if the director paraphrased it.
			if not explicit and step.role=="writing" and active.get("table")=="props":
				var quoted = RegEx.create_from_string('"([^"]+)"').search_all(text)
				if quoted.size()==1 and quoted[0].get_string(1) in prompt:
					prompt = "Set the text to "+JSON.stringify(quoted[0].get_string(1))
			_status("%d / %d   ·   %s   ·   %s"%[calls+1,tasks.size(),step.role.capitalize(),step.target])
			result = await _worker(model,model_id,prompt,scope,step.role,explicit)
		if result.has("error"):
			if stopped and operations: break
			if explicit or stopped: return result
			var feedback = Model.Feedback.feedback(model,[Model.Feedback.problem(step,result.error)],tasks.slice(0,calls),repairs)
			feedback += "\nReturn every task still to do, in order. Leave out the kept tasks. Your answer replaces the failed task and these queued tasks: "+JSON.stringify(tasks.slice(calls+1))
			dir_streak += 1
			if not await Model.Feedback.wait_retry(model,Model.Feedback.retry_delay(dir_streak-1),"Director task rejected."):
				if not operations: return {"error":"Cancelled."}
				repairs.append("Cancelled."); break
			var answer = await Director.request(model,model_id,text+feedback,draft,active,repairs)
			if answer.has("error"):
				if not operations: return answer
				repairs.append(answer.error); break
			tasks = tasks.slice(0,calls)+answer.tasks
			continue
		dir_streak = 0
		calls+=1
		draft=result.world
		operations.append_array(result.accepted)
		_note(step.role,step.target+" · "+step.request,result.accepted.size())
		if stopped: break
	return _proposal(Explorer.explore(draft))

func _worker(model,model_id:String,prompt:String,scope:Dictionary,role:String,explicit:bool,policy:=Callable()) -> Dictionary:
	var target = {} if scope.get("table")=="project" else scope
	var follow = ""
	var calls = 0
	var streak = 0
	while true:
		var review = {"assigned":_assigned.bind(scope,role,explicit),"streak":streak}
		var plan = await model.request(prompt+follow,draft.duplicate(true),target.duplicate(),role,model_id,review)
		repairs.append_array(review.get("notes",[]))
		stopped = review.get("stopped","")
		if stopped and plan.has("error"): repairs.append(stopped)
		if plan.has("error"):
			if Store.is_person(plan) and not Store.person_stops(plan):
				if str(plan.error) not in repairs: repairs.append(str(plan.error))
				return {"world":draft,"accepted":[],"calls":calls+review.get("calls",1)}
			return plan
		calls+=review.get("calls",1)
		if plan.get("ops")==[]: return {"world":draft,"accepted":[],"calls":calls}
		var result = _check_worker(plan,scope,role,explicit,policy)
		if not result.has("error"): result.calls = calls; return result
		if Store.is_person(result): stopped = result.error; repairs.append(stopped)
		if stopped: return {"error":stopped}
		follow = Model.Feedback.feedback(model,[Model.Feedback.problem(plan,result.error)],[],repairs)
		streak += 1
		if not await Model.Feedback.wait_retry(model,Model.Feedback.retry_delay(streak-1),"Worker edit rejected."):
			stopped = "Cancelled."; repairs.append(stopped)
			return {"error":stopped}
	return {}

func _assigned(op:Dictionary,kept:Array,scope:Dictionary,role:String,explicit:bool) -> String:
	if scope.get("table")=="project":
		if op.op!="project" or role not in Director.WORLD_ROLES or not explicit:
			return "Only explicit world assignments can edit project settings."
		return ""
	if scope.is_empty():
		return "" if op.op=="put" else "A new-record task can only create records."
	if role=="structures" and op.op=="put" and op.table=="props" and op.value.get("room_id")==scope.id:
		if draft.props.has(op.id):return "Room furnishings need new IDs."
		for prior in kept:
			var v=prior.get("value",{})
			if prior.op=="patch" and v.get("kind")=="level" and v.get("level") is Dictionary and v.level.get("shape")=="room" and Model.RoomModel.can_design(draft,scope):
				return ""
	var target = Model._target(draft,scope,role)
	if op.op not in ["patch","remove"] or op.table!=target.get("table") or op.id!=target.get("id"):
		return "Edit the assigned target."
	if not explicit and source.get(op.table,{}).has(op.id) and op.table!=scope.table:
		if source.get(scope.table,{}).get(scope.id,{}).get("dialogue")!=op.id:
			return "A dialogue handoff cannot redirect edits to another record."
	return ""

func _check_worker(plan:Dictionary,scope:Dictionary,role:String,explicit:bool,policy:=Callable()) -> Dictionary:
	if plan.has("error"): return {"error":str(plan.error)}
	var denied = Model.authorize(plan,role)
	if denied: return {"error":denied}
	var own = {}
	var accepted = []
	var decisions = []
	for original in plan.ops:
		var op=original.duplicate(true)
		denied=Model.check_scope({"ops":[op]},scope,draft,role)
		if not denied: denied=_assigned(op,accepted,scope,role,explicit)
		if denied:return {"error":denied}
		if op.op in ["remove","put"]:
			accepted.append(op)
			continue
		for field in op.value.keys():
			if op.op=="project" and field in ["simulation","partition","textures"]: continue
			var key = field if op.op=="project" else op.table+"."+op.id+"."+field

			if claims.has(key) and claims[key]!=op.value[field]:
				var choice=_resolve_conflict(key,op.value[field],decisions)
				if choice=="first":
					op.value.erase(field)
					continue
			own[key]=op.value[field]
		if op.value: accepted.append(op)
	# Validate the full answer, even edits later excluded by a preference.
	var result=Store.apply(draft,plan)
	if result.has("error"): return result
	var storage=_storage_changes(draft,result.world)
	for key in storage:
		var proposed=storage[key]
		if claims.has(key) and claims[key]!=proposed:
			var choice=_resolve_conflict(key,proposed,decisions)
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
	elif not Store.compare(draft,result.world):
		result={"world":draft}
		accepted.clear()
		decisions.append("%s already matched the draft."%(scope.table+"."+scope.id if scope.has("id") else "The world"))
	if policy.is_valid(): denied=policy.call(result.world)
	if denied: return {"error":denied}
	repairs.append_array(decisions)
	if plan.has("room_warnings"):repairs.append_array(Array(plan.room_warnings))
	claims.merge(own,true)
	result.accepted=accepted
	return result

func _resolve_conflict(key:String, value, decisions:Array) -> String:
	var choice=preferences.get(key,"last")
	if choice:
		decisions.append("Kept the %s proposal for %s. Earlier %s · later %s"%[choice,key,JSON.stringify(claims[key]).left(120),JSON.stringify(value).left(120)])
	return choice
