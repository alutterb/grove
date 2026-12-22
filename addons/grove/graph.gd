@tool
extends RefCounted
## Structured links support search and review, including unresolved references.
const Components=preload("res://runtime/components.gd")
const Lore = preload("res://runtime/lore.gd")
const Playable=preload("res://runtime/playable.gd")
const Forge = preload("res://runtime/forge.gd")
const Exchange = preload("res://runtime/exchange.gd")
const Diplomacy = preload("res://runtime/diplomacy.gd")
const Deadlines = preload("res://runtime/deadlines.gd")
const Residents = preload("res://runtime/residents.gd")
const Goals = preload("res://runtime/goals.gd")
const ScriptParse = preload("res://runtime/script_parse.gd")
const REQUIRED = ["zones", "actors", "props", "enemies", "items", "factions", "quests", "dialogue"]
const TABLES = REQUIRED + ["goals", "scripts"]
const KINDS = ["box", "crate", "rock", "tree", "lantern", "tower", "portal", "house", "fence", "sign", "console", "pickup", "sphere", "barrel", "bridge", "antenna", "cactus", "wall", "building","level"]
const TEXTURES = ["plain", "wood", "stone", "brick", "metal", "rust", "cloth", "marble", "moss"]
const ITEM_KINDS = ["key", "weapon", "armor", "heal", "misc"]
var _outputs = {}
var _incoming = {}
var _catalog = []

static func is_id(s: String) -> bool:
	return Playable.is_id(s)

static func match_id(records: Dictionary, typed: String, by_name: bool = false) -> Dictionary:
	var raw = typed.strip_edges()
	if raw.is_empty(): return {}
	if not by_name and records.has(raw): return {"id": raw}
	var lower = raw.to_lower()
	var exact = []
	var folded = []
	var named = []
	for key in records:
		var id = str(key)
		if id == raw: exact.append(id)
		elif id.to_lower() == lower: folded.append(id)
		if by_name and records[key] is Dictionary and str(records[key].get("name", "")).to_lower() == lower: named.append(id)
	var hits = exact if exact else folded
	for id in named:
		if id not in hits: hits.append(id)
	hits.sort()
	return {"id": hits[0]} if hits.size() == 1 else ({"ambiguous": hits} if hits.size() > 1 else {})

static func prop_errors(_w:Dictionary,id:String,obj:Dictionary)->PackedStringArray:
	if not is_id(id): return ["Invalid prop ID."]
	var mesh = obj.get("mesh")
	if mesh is Dictionary and mesh.get("profile")=="scene":
		var problem = Forge.SceneArt.path_issue(mesh)
		if problem: return ["props."+id+".mesh "+problem]
	return []

const MEMORY_LIMIT = 65536
const MEMORY_TEXT_LIMIT = 16000
const MEMORY_WATCH_LIMIT = 256

static func validate_memory(notes:Variant)->String:
	if not notes is Dictionary or notes.size()>MEMORY_LIMIT:return "Use up to 65,536 project decisions."
	var sha=RegEx.create_from_string("^[0-9a-f]{64}\\z")
	for key in notes:
		if not key is String or not is_id(key):return "Choose a stable decision ID."
		var row=notes[key]
		if not row is Dictionary or row.size()!=2 or not row.get("text") is String or row.text.length()>MEMORY_TEXT_LIMIT or row.text.strip_edges().is_empty():
			return "Write a decision in 1 to 16,000 characters."
		if not row.get("watch") is Dictionary or row.watch.size()>MEMORY_WATCH_LIMIT:return "Watch up to 256 records per decision."
		for target in row.watch:
			if not target is String or target.count(".")!=1 or target.get_slice(".",0) not in TABLES or not is_id(target.get_slice(".",1)):
				return "Use a table and record ID for a watch."
			if not row.watch[target] is String or not sha.search(row.watch[target]):return "Invalid decision reference fingerprint."
	return ""

static func errors(w: Dictionary) -> PackedStringArray:
	# Check the file envelope and executable content. Links are data.
	var metadata=preload("res://runtime/migration.gd").errors(w)
	if metadata: return metadata
	if w.get("version")!=1: return ["Expected world version 1."]
	for table in TABLES:
		if table not in REQUIRED and not w.has(table): continue
		if not w.get(table) is Dictionary: return [table+" needs an object keyed by ID."]
		for id in w[table]:
			if not (id is String or id is StringName) or not is_id(id):
				return [table+" contains an invalid ID."]
			var obj=w[table][id]
			var path=table+"."+id
			if not obj is Dictionary: return [path+" needs a record."]
			if table in Forge.SceneArt.TABLES:
				var issues=prop_errors(w,id,obj)
				if issues: return PackedStringArray([table+issues[0].trim_prefix("props")])
			if table=="scripts" and obj.has("source"):
				var program=ScriptParse.parse(obj.source)
				if program.has("error"): return [path+".source "+program.error]
	if w.get("components") is Dictionary:
		for id in w.components:
			if not is_id(id) or not w.components[id] is Dictionary: return ["Invalid component record."]
			var program=Components.compile_component(w.components[id])
			if program.has("error"): return ["components."+id+" "+program.error]
	return []

static func references(w: Dictionary, table: String, id: String) -> Array:
	var check = new()
	check._scan(w)
	return check.incoming(table,id)

func _edge(table:String,id,path:String):
	if (id is String or id is StringName) and id:
		_incoming.get_or_add(table+"."+id,[]).append(path)

func _conditions(values,path:String):
	if not values is Dictionary: return
	for field in ["items","quests","rep"]:
		if not values.get(field) is Dictionary: continue
		for id in values[field]:
			_edge("factions" if field=="rep" else field,id,path+"."+field+"."+id)

func _scan(w:Dictionary):
	_incoming.clear()
	_outputs.clear()
	_edge("zones",w.get("start"),"world.start")
	for id in w.get("bindings",{}):
		if w.bindings[id] is Dictionary:
			_edge("props",id,"bindings."+id+".target")
			_edge("components",w.bindings[id].get("component"),"bindings."+id+".component")
	if w.get("exchange") is Dictionary or w.get("diplomacy") is Dictionary: w=w.duplicate()
	if w.get("exchange") is Dictionary:
		w.exchange=w.exchange.duplicate(true)
		Playable.exchange(w,w.exchange)
		for edge in Exchange.edges(w): _edge(edge.table,edge.id,edge.path)
		for rule in Exchange.rules(w): _conditions(rule.requires,rule.path)
	if w.get("diplomacy") is Dictionary:
		w.diplomacy=w.diplomacy.duplicate(true)
		Playable.diplomacy(w,w.diplomacy)
		for id in w.diplomacy.get("pacts",{}):
			for mode in Diplomacy.MODES: _outputs[id+"_"+mode]="diplomacy.pacts."+id
		for edge in Diplomacy.edges(w.diplomacy): _edge(edge.table,edge.id,edge.path)
	if w.has("lore") and not Lore.validate(w.lore):
		for edge in Lore.edges(w.lore): _edge(edge.table,edge.id,edge.path)
	for table in ["actors","enemies","props"]:
		for id in w.get(table,{}):
			var o=w[table][id]
			var p=table+"."+id
			_edge("zones",o.get("zone"),p+".zone")
			_edge("dialogue",o.get("dialogue"),p+".dialogue")
			if table=="props":
				_edge("props",o.get("room_id"),p+".room_id")
				_edge("items",o.get("item"),p+".item")
				_edge("zones",o.get("to"),p+".to")
				_conditions(o.get("requires"),p+".requires")
			if table=="enemies" and o.get("drops") is Dictionary:
				for item in o.drops: _edge("items",item,p+".drops."+item)
			if table in ["actors","enemies"] and o.get("rig") is Dictionary and o.rig.get("reach") is Dictionary:
				_edge("props",o.rig.reach.get("prop"),p+".rig.reach.prop")
			if table=="actors":
				_edge("factions",o.get("faction"),p+".faction")
				if o.get("schedule") is Array:
					for i in o.schedule.size():
						if o.schedule[i] is Dictionary: _edge("zones",o.schedule[i].get("zone"),p+".schedule[%d].zone"%i)
				if o.get("reaction") is Dictionary: _edge("zones",o.reaction.get("zone"),p+".reaction.zone")
				if o.get("mind") is Dictionary:
					var spec=o.mind.duplicate(true)
					Playable.mind(spec)
					for flag in Residents.outputs(spec): _outputs[flag]=p+".mind"
					for edge in Residents.edges(spec): _edge(edge.table,edge.id,p+".mind."+edge.path)
	for id in w.get("factions",{}):
		var links=w.factions[id].get("links")
		if links is Dictionary:
			for key in links: _edge("factions",key,"factions."+id+".links."+key)
	for id in w.get("goals",{}):
		var o=w.goals[id]
		var p="goals."+id
		for field in ["requires","effects"]: _conditions(o.get(field),p+"."+field)
		if o.get("timer") is Dictionary:
			for key in Deadlines.CONTROLS: _edge("props",o.timer.get(key),p+".timer."+key)
			for key in ["failure","retry"]: _conditions(o.timer.get(key),p+".timer."+key)
		if o.get("steps") is Array:
			for i in o.get("steps",[]).size():
				var step=o.steps[i]
				if step is Dictionary and Goals.TARGETS.has(step.get("on")):
					_edge(Goals.TARGETS[step.on],step.get("target"),p+".steps[%d].target"%i)
	for id in w.get("dialogue",{}):
		var o=w.dialogue[id]
		var p="dialogue."+id
		var speaker=o.get("speaker")
		_edge("props" if w.props.has(speaker) else "actors",speaker,p+".speaker")
		for group in ["choices","variants"]:
			if not o.get(group) is Array: continue
			for i in o[group].size():
				var entry=o[group][i]
				if not entry is Dictionary: continue
				var path=p+".%s[%d]"%[group,i]
				_edge("actors",entry.get("speaker"),path+".speaker")
				_edge("dialogue",entry.get("next"),path+".next")
				for key in ["requires","effects"]: _conditions(entry.get(key),path+"."+key)
	for id in w.get("scripts",{}):
		for ref in ScriptParse.parse(w.scripts[id].get("source")).get("refs",[]):
			_edge(ref[0],ref[1],"scripts."+id+".source")

## Structured navigation. A result is an editor selection, never executable code.
## Match canonical IDs first, then names, source prose and incoming paths.
static func search(w: Dictionary, query: String, limit: int = 24) -> Array:
	if limit <= 0:
		return []
	var index = new()
	index.build_index(w)
	return index.lookup(query, limit)

## Keep one immutable snapshot per editor view. Rebuild after switching from the
## committed world to a preview or back. Neither selections nor input records are
## stored by reference, so changing a draft cannot alter the previous index.
func build_index(w: Dictionary) -> void:
	_incoming.clear()
	_catalog.clear()
	if errors(w): return
	_scan(w)
	for table in TABLES:
		var ids = w.get(table, {}).keys()
		ids.sort()
		for raw_id in ids:
			var id = str(raw_id)
			var o = w[table][id]
			var key = table + "." + id
			var refs = _incoming.get(key, [])
			var title = str(o.get("name", id))
			if table == "dialogue":
				var speaker = o.get("speaker", "")
				var owner = w.actors.get(speaker, w.props.get(speaker, {}))
				title = (str(owner.get("name", "Dialogue")) + " · " + str(o.get("text","")).replace("\n", " ")).left(90)
			var parts = PackedStringArray()
			if o.has("zone"):
				parts.append(str(w.zones.get(o.zone,{}).get("name",o.zone)))
			for field in ["role", "kind", "style", "description"]:
				if o.get(field) is String and o[field]:
					parts.append(o[field].replace("\n", " ").left(80))
			if table=="actors" and o.get("schedule") is Array:
				parts.append("%d daily stops"%o.schedule.size())
			if table == "dialogue":
				parts.append("%d choices" % o.get("choices",[]).size())
			if table == "quests":
				parts.append("%d stages" % o.get("stages",[]).size())
			if table == "goals":
				parts.append("%d steps" % o.get("steps",[]).size())
			parts.append("%d incoming" % refs.size())
			var row = {"table":table, "id":id, "name":title, "detail":" · ".join(parts)}
			_catalog.append({"row":row, "key":key, "title":title.to_lower(),
				"body":JSON.stringify(o, "", false).to_lower(), "links":" ".join(refs)})

func incoming(table: String, id: String) -> Array:
	return _incoming.get(table + "." + id, []).duplicate()

func lookup(query: String, limit: int = 24) -> Array:
	if limit <= 0:
		return []
	var needle = query.strip_edges().to_lower()
	var tokens = needle.replace("_", " ").replace(".", " ").replace("-", " ").split(" ", false)
	var hits = []
	if tokens.is_empty():
		for i in mini(limit, _catalog.size()):
			hits.append(_catalog[i].row.duplicate())
		return hits
	# A few distinct scores are cheaper to sort than thousands of tied matches.
	var buckets = {}
	for entry in _catalog:
		var id: String = entry.row.id
		var term: String = entry.title
		var score = 0
		for token in tokens:
			if token == id or token == term:
				score += 50
			elif token in id or token in term:
				score += 20
			elif token in entry.row.table:
				score += 8
			elif token in entry.body:
				score += 4
			elif token in entry.links:
				score += 1
			else:
				score = -1
				break
		if score < 0:
			continue
		if needle == entry.key:
			score += 2000
		elif needle == id or needle == term:
			score += 500
		elif term.begins_with(needle) or id.begins_with(needle):
			score += 100
		if not buckets.has(score):
			buckets[score] = []
		if buckets[score].size() < limit:
			buckets[score].append(entry.row)
	var scores = buckets.keys()
	scores.sort()
	scores.reverse()
	for score in scores:
		for row in buckets[score]:
			hits.append(row.duplicate())
			if hits.size() >= limit:
				return hits
	return hits

## Conservative, linear reachability checks. Guards are ignored on purpose.
## A path in this graph is necessary for playability, never sufficient.
static func _walk(edges: Dictionary, roots: Array) -> Dictionary:
	var seen = {}
	var work = roots.duplicate()
	while not work.is_empty():
		var id = work.pop_back()
		if not seen.has(id):
			seen[id] = true
			work.append_array(edges.get(id, []))
	return seen

static func warnings(w: Dictionary) -> PackedStringArray:
	var out = PackedStringArray()
	if not errors(w).is_empty():
		return out
	w=Playable.world(w)
	if w.has("lore"): out.append_array(Lore.warnings(w))
	out.append_array(preload("res://runtime/landings.gd").warnings(w))
	var paths = {}
	var seeds = []
	var active = {}
	var items = {}
	var flags = {}
	var needs = []
	for script in w.get("scripts", {}).values():
		if not script.has("source"): continue
		var parsed = ScriptParse.parse(script.source)
		flags.merge(parsed.get("flags", {}))
		items.merge(parsed.get("items", {}))
	for id in w.get("bindings", {}):
		var comp = w.get("components", {}).get(w.bindings[id].component, {})
		for event in ["use", "tick"]:
			for field in comp.get(event, {}):
				if field.begins_with("flag_"): flags[field.substr(5)] = true
	for name in w.get("diplomacy",{}).get("pacts",{}):
		for mode in Diplomacy.MODES: flags[name+"_"+mode] = true
	for actor in w.actors.values():
		for f in Residents.outputs(actor.get("mind",{})): flags[f] = true
	for station in w.get("exchange",{}).get("stations",{}).values():
		for id in station.get("offers",{}): items[id] = true
		for id in station.get("recipes",{}): items[id] = true
	for rule in Exchange.rules(w): needs.append([rule.path, rule.requires])
	for z in w.zones:
		paths[z] = []
	for o in w.props.values():
		if o.kind == "portal" and paths.has(o.zone):
			paths[o.zone].append(o.to)
	var places = _walk(paths, [w.start])
	var checks = {}
	for actor in w.actors:
		var person = w.actors[actor]
		if not person.has("schedule") and not person.has("reaction"): continue
		if not w.has("simulation"):
			out.append("actors.%s has inactive behavior. Enable simulation to use it."%actor)
			continue
		# A reaction can interrupt any stop. When the signal clears, a
		# return trip may be needed even for an otherwise stationary actor.
		var routine=person.get("schedule",[])
		var journeys=[]
		if routine:
			journeys.append([person.zone,routine[0].zone])
			for i in routine.size(): journeys.append([routine[i-1].zone,routine[i].zone])
		if person.has("reaction"):
			var stop=person.reaction.zone
			journeys.append([person.zone,stop])
			if not routine: journeys.append([stop,person.zone])
			for dest in routine:
				journeys.append([dest.zone,stop])
				journeys.append([stop,dest.zone])
		var warned={}
		for leg in journeys:
			if leg[0]==leg[1]: continue
			if not checks.has(leg[0]): checks[leg[0]]=_walk(paths,[leg[0]])
			if not checks[leg[0]].has(leg[1]):
				var message="actors.%s cannot get from %s to %s. Add a usable portal."%[actor,leg[0],leg[1]]
				if not warned.has(message):
					out.append(message)
					warned[message]=true
	for key in w.factions:
		if not w.get("simulation",{}).get("factions",false) and (w.factions[key].has("links") or w.factions[key].has("drift")):
			out.append("factions.%s has inactive rules. Enable factions to simulate them."%key)
	for id in w.zones:
		if not places.has(id):
			out.append("zones.%s has no portal path from %s." % [id, w.start])
	for table in ["actors", "props", "enemies"]:
		if table == "enemies" and not w.get("modules", {}).get("combat", true):
			continue
		for raw_id in w[table]:
			var id = str(raw_id)
			var o = w[table][id]
			if not places.has(o.zone):
				continue
			if o.has("dialogue"):
				seeds.append(o.dialogue)
			if o.has("item"):
				items[o.item] = true
			for item_id in o.get("drops", {}):
				items[item_id] = true
			if o.has("requires"):
				needs.append([table + "." + id, o.requires])
	var links = {}
	for id in w.dialogue:
		links[id] = []
		for choice in w.dialogue[id].choices:
			if not choice.get("next", "").is_empty():
				links[id].append(choice.next)
	var reachable = _walk(links, seeds)
	var rewards = []
	for id in w.dialogue:
		if not reachable.has(id):
			out.append("dialogue.%s has no path from a reachable actor or prop." % id)
			continue
		var choices = w.dialogue[id].choices
		for i in choices.size():
			var c = choices[i]
			rewards.append(c.get("effects", {}))
			if c.has("requires"):
				needs.append(["dialogue.%s.choices[%d]" % [id, i], c.requires])
	var arrivals = {}
	for zone in places:
		for arrival in paths.get(zone,[]):
			arrivals[arrival] = true
	for id in w.get("goals", {}):
		var goal = w.goals[id]
		var possible = true
		var spent = {}
		var timer = goal.get("timer", {})
		var controls = {}
		for action in Deadlines.CONTROLS:
			if not timer.has(action):
				continue
			if not w.props.has(timer[action]): continue
			var prop = w.props[timer[action]]
			var path = "goals.%s.timer.%s" % [id, action]
			if not places.has(prop.zone):
				out.append("%s needs props.%s, outside the reachable route." % [path, timer[action]])
				if action == "start":
					possible = false
			else:
				controls[action] = true
			if prop.kind == "pickup" and action in ["pause", "resume", "restart"]:
				out.append("%s uses a pickup and will only work once." % path)
		if controls.has("pause") and not controls.has("resume"):
			out.append("goals.%s.timer.pause has no reachable resume control." % id)
		if controls.has("resume") and not controls.has("pause"):
			out.append("goals.%s.timer.resume has no reachable pause control." % id)
		if timer.has("retry") and not controls.has("restart"):
			out.append("goals.%s.timer.retry needs a reachable restart control." % id)
		# An automatic multi-step timer can expire as soon as its first event
		# succeeds. Later unavailable steps cannot rule out this outcome.
		var can_start = possible
		for i in goal.steps.size():
			var step = goal.steps[i]
			var table = Goals.TARGETS[step.on]
			if not w[table].has(step.target):
				possible=false
				continue
			var obj = w[table][step.target]
			var at = "goals.%s.steps[%d]" % [id, i]
			if (table == "zones" and not arrivals.has(step.target)) or (table != "zones" and not places.has(obj.zone)):
				possible = false
				out.append("%s needs %s.%s, outside the reachable route." % [at, table, step.target])
			if i == 0 and goal.steps.size() > 1 and not timer.has("start"):
				can_start = possible
			if table == "enemies" or (table == "props" and obj.kind == "pickup"):
				var key = table + "." + step.target
				if controls.has("restart") and i < goal.steps.size() - 1:
					out.append("%s uses %s. Restarting the goal cannot restore this single-use target." % [at, key])
				if spent.has(key):
					possible = false
					out.append("%s requires the same single-use target twice (%s)." % [at, key])
				spent[key] = true
		if can_start and not timer.is_empty():
			rewards.append(timer.get("failure", {}))
			if controls.has("restart"):
				rewards.append(timer.get("retry", {}))
		if possible:
			rewards.append(goal.get("effects", {}))
			if goal.has("requires"):
				needs.append(["goals." + id, goal.requires])
	for fx in rewards:
		for q in fx.get("quests", {}): active[q + "." + fx.quests[q]] = true
		for item in fx.get("items", {}):
			if fx.items[item] > 0: items[item] = true
		for f in fx.get("flags", {}):
			if fx.flags[f]: flags[f] = true
	for id in w.quests:
		var quest = w.quests[id]
		if quest.end.is_empty(): out.append("quests.%s has no terminal stage." % id)
		for stage in quest.stages:
			if not active.has(id + "." + stage): out.append("quests.%s.stages.%s is never set by a reachable choice or objective." % [id, stage])
	for pair in needs:
		var req = pair[1]
		if not flags.has(""):
			for flag in req.get("flags", {}):
				if req.flags[flag] and not flags.has(flag):
					out.append("%s needs %s, but no reachable choice or objective sets that flag." % [pair[0], flag])
		if not items.has(""):
			for item in req.get("items", {}):
				if not items.has(item):
					out.append("%s needs %s, but no reachable source provides that item." % [pair[0], item])
	return out

