@tool
extends RefCounted
## The same walker checks every structured reference and builds the reverse index.
## Never infer a dependency from a coincidence in prose. No scene data is evaluated.

const Locales = preload("res://runtime/locales.gd")
const Components=preload("res://runtime/components.gd")
const Lore = preload("res://runtime/lore.gd")
const Saves = preload("res://runtime/saves.gd")
const LOD = preload("res://runtime/lod.gd")
const Partitions = preload("res://runtime/partitions.gd")
const TextureSettings=preload("res://runtime/texture_settings.gd")
const Terrain = preload("res://runtime/terrain.gd")
const Levels = preload("res://runtime/levels.gd")
const Architecture = preload("res://runtime/architecture.gd")
const Forge = preload("res://runtime/forge.gd")
const Finish = preload("res://runtime/finish.gd")
const Rig = preload("res://runtime/rig.gd")
const Expressions = preload("res://runtime/expressions.gd")
const Speech = preload("res://runtime/speech.gd")
const Builds = preload("res://runtime/builds.gd")
const Tactics = preload("res://runtime/tactics.gd")
const Settings = preload("res://runtime/settings.gd")
const Exchange = preload("res://runtime/exchange.gd")
const Diplomacy = preload("res://runtime/diplomacy.gd")
const Deadlines = preload("res://runtime/deadlines.gd")
const Residents = preload("res://runtime/residents.gd")
const Goals = preload("res://runtime/goals.gd")
const Migration = preload("res://runtime/migration.gd")
const ScriptParse = preload("res://runtime/script_parse.gd")
const REQUIRED = ["zones", "actors", "props", "enemies", "items", "factions", "quests", "dialogue"]
const TABLES = REQUIRED + ["goals", "scripts"]
const MODULES = ["combat", "inventory", "journal", "progression"]
const KINDS = ["box", "crate", "rock", "tree", "lantern", "tower", "portal", "house", "fence", "sign", "console", "pickup", "sphere", "barrel", "bridge", "antenna", "cactus", "wall", "building","level"]
const TEXTURES = ["plain", "wood", "stone", "brick", "metal", "rust", "cloth", "marble", "moss"]
const STYLES = ["desert", "industrial", "oasis", "empty"]
const STATS = ["speech", "combat", "repair"]
const GROUPS = ["items", "rep", "flags", "quests", "skills"]
const SKINS = ["desert", "horror", "cozy", "noir", "dreamlike", "neutral"]
const GRAPHICS = ["standard", "ps2", "pixel"]
const ITEM_KINDS = ["key", "weapon", "armor", "heal", "misc"]
const SPATIAL = ["name", "zone", "pos"]
const MAX_REPORT = 100

var _extent = 45.0
var _outputs = {}
var _writes = {}
var _world: Dictionary
var _issues = PackedStringArray()
var _incoming = {}
var _catalog = []
var _indexing = false

static func is_id(s: String) -> bool:
	if s.is_empty() or s.length() > 48:
		return false
	for i in s.length():
		var c = s.unicode_at(i)
		if c >= 97 and c <= 122:
			continue
		if i == 0 or (c != 95 and (c < 48 or c > 57)):
			return false
	return true

static func validate_memory(notes:Variant)->String:
	if not notes is Dictionary or notes.size()>4096:return "Use up to 4,096 project decisions."
	var sha=RegEx.create_from_string("^[0-9a-f]{64}\\z")
	for key in notes:
		if not key is String or not is_id(key):return "Choose a stable decision ID."
		var row=notes[key]
		if not row is Dictionary or row.size()!=2 or not row.get("text") is String or row.text.length()>1200 or row.text.strip_edges().is_empty():
			return "Write a decision in 1 to 1,200 characters."
		if not row.get("watch") is Dictionary or row.watch.size()>32:return "Watch up to 32 records per decision."
		for target in row.watch:
			if not target is String or target.count(".")!=1 or target.get_slice(".",0) not in TABLES or not is_id(target.get_slice(".",1)):
				return "Use a table and record ID for a watch."
			if not row.watch[target] is String or not sha.search(row.watch[target]):return "Invalid decision reference fingerprint."
	return ""

static func errors(w: Dictionary) -> PackedStringArray:
	var check = new()
	check._scan(w, false)
	return check._issues

# Reuse the same record checks when bringing one page into a validated
# routing graph. Remote objects need no expansion to resolve an ID.
static func prop_errors(w:Dictionary,id:String,obj:Dictionary)->PackedStringArray:
	var check=new()
	check._world=w
	check._extent=Settings.extent(w)
	var path="props."+id
	if not is_id(id): check._issue(path,"has an invalid ID.")
	check._common("props",obj,path)
	check._prop(obj,path)
	return check._issues

func _common(table:String,obj:Dictionary,p:String)->void:
	if table != "dialogue":
		_text(obj.get("name"), p + ".name", 100)
	if table in ["props", "actors", "enemies"]:
		_edge("zones", obj.get("zone"), p + ".zone")
		_pos(obj.get("pos"), p + ".pos")
		if obj.has("color"):
			_color(obj.color, p + ".color")
		if obj.has("dialogue"):
			_edge("dialogue", obj.dialogue, p + ".dialogue")
	if obj.has("description"):
		_text(obj.description, p + ".description", 4000, true)

static func references(w: Dictionary, table: String, id: String) -> Array:
	var check = new()
	check._scan(w, true)
	return check._incoming.get(table + "." + id, [])

func _issue(path: String, reason: String) -> void:
	if _issues.size() < MAX_REPORT:
		_issues.append(path + " " + reason)
	elif _issues.size() == MAX_REPORT:
		_issues.append("More issues were found. Correct these first.")

func _fields(value, path: String, required: Array, optional: Array = []) -> bool:
	if not value is Dictionary:
		_issue(path, "must be an object.")
		return false
	for key in required:
		if not value.has(key):
			_issue(path + "." + key, "is required.")
	for key in value:
		if not (key is String or key is StringName):
			_issue(path, "contains a non-text key.")
		elif key not in required and key not in optional:
			_issue(path + "." + str(key).left(70), "is not a supported field.")
	return true

func _text(value, path: String, size: int = 4000, blank: bool = false) -> void:
	if not value is String or value.length() > size or (not blank and value.strip_edges().is_empty()):
		_issue(path, "needs %s text up to %d characters." % ["plain" if blank else "nonempty", size])

func _number(value, path: String, low: float, high: float, integer: bool = true) -> void:
	if not (value is int or value is float) or not is_finite(value) or value < low or value > high or (integer and value != floor(value)):
		_issue(path, "must be %s from %s to %s." % ["an integer" if integer else "a number", low, high])

func _enum(value, path: String, allowed: Array) -> void:
	if not value is String or value not in allowed:
		_issue(path, "must be one of " + ", ".join(allowed) + ".")

func _pos(value, path: String) -> void:
	if not value is Array or value.size() != 2:
		_issue(path, "must be [x, z].")
		return
	for i in 2:
		_number(value[i], path + "[%d]" % i, -_extent, _extent, false)

func _color(value, path: String) -> void:
	if value is String and value.length() == 7 and value.begins_with("#"):
		var valid = true
		for i in range(1, 7):
			if value[i] not in "0123456789abcdefABCDEF":
				valid = false
		if valid:
			return
	_issue(path, "needs a six-digit color such as #e19c43.")

func _edge(table: String, id, path: String) -> bool:
	if not (id is String or id is StringName) or not is_id(id):
		_issue(path, "needs a valid " + table + " ID.")
		return false
	if _indexing:
		var key = table + "." + id
		if not _incoming.has(key):
			_incoming[key] = []
		_incoming[key].append(path)
	if not _world.get(table) is Dictionary or not _world[table].has(id):
		_issue(path, "points to missing " + table + "." + id + ".")
		return false
	return true

func _scan(w: Dictionary, indexing: bool) -> void:
	_world = w
	_indexing = indexing
	_fields(w, "world", ["title", "version", "theme", "spawn", "start"] + REQUIRED, ["goals", "scripts", "modules", "migrations", "simulation", "builds", "saves", "localization", "lore", "memory", "components", "bindings", "exchange", "diplomacy", "partition", "textures", "spawn_elevation"])
	if w.has("memory"): _check_feature("memory",validate_memory(w.memory))
	_extent = Settings.extent(w)
	if w.has("simulation"): _simulation(w.simulation)
	if w.has("partition"): _check_feature("partition",Partitions.validate(w.partition))
	if w.has("textures"): _check_feature("textures",TextureSettings.validate(w.textures))
	_outputs.clear()
	_writes.clear()
	if w.has("components") or w.has("bindings"):
		var problem=Components.validate(w)
		if problem:_issue("components",problem)
		else:
			for id in w.get("bindings",{}):
				var owner="bindings."+id
				_edge("props",id,owner+".target")
				var name=w.bindings[id].component
				_edge("components",name,owner+".component")
				for event in ["use","tick"]:
					for output in w.components[name].get(event,{}):
						if output.begins_with("flag_"):_writes[output.substr(5)]="components."+name+"."+event+"."+output
	if w.has("exchange"):
		var invalid = Exchange.validate(w)
		if invalid: _issue("exchange",invalid)
		else:
			for edge in Exchange.edges(w): _edge(edge.table,edge.id,edge.path)
			for rule in Exchange.rules(w): _conditions(rule.requires,rule.path,false)
	if w.has("diplomacy"):
		var invalid = Diplomacy.validate(w.diplomacy)
		if invalid: _issue("diplomacy",invalid)
		else:
			for edge in Diplomacy.edges(w.diplomacy): _edge(edge.table,edge.id,edge.path)
			for name in w.diplomacy.get("pacts",{}):
				for mode in Diplomacy.MODES: _outputs[name+"_"+mode] = "diplomacy.pacts."+name
	if w.has("lore"):
		var invalid=Lore.validate(w.lore)
		if invalid: _issue("lore",invalid)
		else:
			for edge in Lore.edges(w.lore): _edge(edge.table,edge.id,edge.path)
	if w.has("saves"):
		var problems=[]
		Saves.validate(w,problems)
		for issue in problems: _issue("saves",issue)
	if w.has("localization"): _check_feature("localization",Locales.validate(w.localization))
	if w.has("builds"): _check_feature("builds",Builds.validate(w.builds))
	if w.has("modules") and _fields(w.modules, "modules", [], MODULES):
		for field in MODULES:
			if w.modules.has(field) and not w.modules[field] is bool:
				_issue("modules." + field, "needs a boolean.")
	if w.has("migrations"):
		if not w.migrations is Array:
			_issue("migrations", "needs an array of migration records.")
		else:
			for problem in Migration.errors(w):
				_issue("world", problem)
	_number(w.get("version"), "version", 1, 1)
	_text(w.get("title"), "title", 100)
	_pos(w.get("spawn"), "spawn")
	if w.has("spawn_elevation"): _number(w.spawn_elevation,"spawn_elevation",-128,256,false)
	_edge("zones", w.get("start"), "world.start")
	var t = w.get("theme")
	if _fields(t, "theme", [], ["mood", "graphics", "voice", "notes"]):
		if t.has("mood"):
			_enum(t.mood, "theme.mood", SKINS)
		if t.has("graphics"):
			_enum(t.graphics, "theme.graphics", GRAPHICS)
		for field in ["voice", "notes"]:
			if t.has(field):
				_text(t[field], "theme." + field, 4000, true)
	for table in TABLES:
		if table not in REQUIRED and not w.has(table):
			continue
		if not w.get(table) is Dictionary:
			_issue(table, "must be an object keyed by ID.")
			continue
		for id in w[table]:
			if not (id is String or id is StringName) or not is_id(id):
				_issue(table, "contains an invalid ID. Use [a-z][a-z0-9_]{0,47}.")
				continue
			var obj = w[table][id]
			var p = table + "." + id
			if not obj is Dictionary:
				_issue(p, "must be an object.")
				continue
			_common(table,obj,p)
			match table:
				"zones":
					_fields(obj, p, ["name"], ["style", "description","terrain","triangle_limit"])
					if obj.has("triangle_limit"): _number(obj.triangle_limit,p+".triangle_limit",1,1000000000)
					if obj.has("terrain"): _check_feature(p+".terrain",Terrain.validate(obj.terrain,_extent))
					if obj.has("style"):
						_enum(obj.style, p + ".style", STYLES)
				"actors":
					_actor(obj, p)
				"props":
					_prop(obj, p)
				"enemies":
					_enemy(obj, p)
				"items":
					_fields(obj, p, ["name", "kind"], ["value", "description","weapon"])
					if obj.has("weapon"):
						if obj.get("kind")!="weapon": _issue(p+".weapon","requires a weapon item.")
						_check_feature(p+".weapon",Tactics.validate_weapon(obj.weapon))
					_enum(obj.get("kind"), p + ".kind", ITEM_KINDS)
					if obj.has("value"):
						_number(obj.value, p + ".value", 1 if obj.get("kind") in ["weapon", "heal"] else 0, 100000)
				"factions":
					_faction(obj,p,id)
				"quests":
					_quest(obj, p)
				"dialogue":
					_dialogue(obj, p)
				"goals":
					_goal(obj, p, id)
				"scripts":
					_fields(obj, p, ["name", "source"])
					var program = ScriptParse.parse(obj.get("source"))
					if program.has("error"): _issue(p + ".source", program.error)
					else:
						for ref in program.refs: _edge(ref[0], ref[1], p + ".source")
	for flag in _writes:
		if _outputs.has(flag): _issue(_writes[flag],"is controlled by "+_outputs[flag]+".")

func _check_feature(path:String,problem:String):
	if problem!="": _issue(path,problem)

func _simulation(cfg) -> void:
	if not _fields(cfg,"simulation",[],Settings.DEFAULTS.keys()): return
	for k in ["navigation","factions","daylight"]:
		if cfg.has(k) and not cfg[k] is bool: _issue("simulation."+k,"needs a boolean.")
	if cfg.has("start"): _number(cfg.start,"simulation.start",0,1439)
	if cfg.has("rate"): _number(cfg.rate,"simulation.rate",0,60,false)
	if cfg.has("step"): _number(cfg.step,"simulation.step",0.1,10,false)
	if cfg.has("clearance"): _number(cfg.clearance,"simulation.clearance",0.4,1.5,false)
	if not cfg.has("streaming"): return
	var st=cfg.streaming
	if not _fields(st,"simulation.streaming",[],Settings.DEFAULTS.streaming.keys()): return
	if st.has("enabled") and not st.enabled is bool: _issue("simulation.streaming.enabled","needs a boolean.")
	for limits in [["size",8,64],["radius",1,4],["prefetch",1,6],["budget",1,128],["extent",45,1024]]:
		if st.has(limits[0]):
			_number(st[limits[0]],"simulation.streaming."+limits[0],limits[1],limits[2])
	var near=st.get("radius",1)
	var far=st.get("prefetch",2)
	if (near is int or near is float) and (far is int or far is float) and near>far:
		_issue("simulation.streaming.prefetch","must cover at least the active radius.")

func _destination(o:Dictionary,p:String) -> void:
	if o.has("elevation"):_number(o.elevation,p+".elevation",-128,268,false)
	_edge("zones",o.get("zone"),p+".zone")
	_pos(o.get("pos"),p+".pos")
	_text(o.get("activity"),p+".activity",80)

func _faction(o:Dictionary,p:String,id:String) -> void:
	_fields(o,p,["name"],["links","drift"])
	if o.has("drift"): _number(o.drift,p+".drift",-100,100)
	if not o.has("links"): return
	if not o.links is Dictionary:
		_issue(p+".links","requires destination IDs and signed percentages.")
		return
	for to in o.links:
		var path=p+".links."+str(to)
		if to==id: _issue(path,"cannot propagate to itself.")
		_edge("factions",to,path)
		_number(o.links[to],path,-100,100)

func _actor(o: Dictionary, p: String) -> void:
	_fields(o, p, SPATIAL, ["color", "role", "dialogue", "patrol", "faction", "speed", "schedule", "reaction","rig","voice","mind","expression","elevation"])
	if o.has("elevation"):_number(o.elevation,p+".elevation",-128,268,false)
	var issues_before=_issues.size()
	if o.has("mind"):
		var reason = Residents.validate(o.mind,_extent)
		if not _world.has("simulation"): _issue(p+".mind","enable simulation for memory and trust.")
		if reason: _issue(p+".mind",reason)
		else:
			for flag in Residents.outputs(o.mind):
				if _outputs.has(flag): _issue(p+".mind","flag %s already belongs to %s." % [flag,_outputs[flag]])
				_outputs[flag] = p+".mind"
			for edge in Residents.edges(o.mind):
				var path = p+".mind."+edge.path
				if _edge(edge.table,edge.id,path) and edge.get("pickup",false):
					var prop = _world.props[edge.id]
					if not prop is Dictionary or prop.get("kind") != "pickup": _issue(path,"needs a pickup.")
	if o.get("rig") is Dictionary and o.rig.get("reach") is Dictionary:
		_edge("props",o.rig.reach.get("prop"),p+".rig.reach.prop")
	if o.has("rig"): _check_feature(p+".rig",Rig.validate(o.rig))
	if o.has("voice"): _check_feature(p+".voice",Speech.validate(o.voice))
	if o.has("expression"):
		_check_feature(p+".expression",Expressions.validate(o.expression))
		if not o.has("rig"): _issue(p+".expression","requires a rigged actor. Rig the actor or clear its expression.")
	if o.has("speed"):
		_number(o.speed,p+".speed",0.1,8,false)
	if o.has("schedule"):
		if not o.schedule is Array or o.schedule.size()<1 or o.schedule.size()>24:
			_issue(p+".schedule","needs 1 to 24 stops.")
		else:
			var prev=-1
			for i in o.schedule.size():
				var entry=o.schedule[i]
				var path=p+".schedule[%d]"%i
				if not _fields(entry,path,["at","zone","pos","activity"],["elevation"]): continue
				_number(entry.get("at"),path+".at",0,1439)
				if entry.get("at") is int or entry.get("at") is float:
					if entry.at<=prev: _issue(path+".at","needs a unique time in ascending order.")
					prev=entry.at
				_destination(entry,path)
	if o.has("reaction") and _fields(o.reaction,p+".reaction",["flag","value","zone","pos","activity"],["elevation"]):
		if not o.reaction.get("flag") is String or not is_id(o.reaction.flag):
			_issue(p+".reaction.flag","needs a valid flag ID.")
		if not o.reaction.get("value") is bool:
			_issue(p+".reaction.value","needs a boolean.")
		_destination(o.reaction,p+".reaction")
	if o.has("role"):
		_text(o.role, p + ".role", 100, true)
	if o.has("faction"):
		_edge("factions", o.faction, p + ".faction")
	if o.has("patrol"):
		if not o.patrol is Array or o.patrol.size() > 64:
			_issue(p + ".patrol", "needs up to 64 [x, z] or [x, z, elevation] waypoints.")
		else:
			for i in o.patrol.size():
				var point=o.patrol[i]
				var path=p+".patrol[%d]"%i
				if point is Array and point.size()==3:
					_pos(point.slice(0,2),path)
					_number(point[2],path+"[2]",-128,268,false)
				else:_pos(point,path)
	if _issues.size()==issues_before and not _world.has("simulation") and _issues.is_empty():
		if preload("res://runtime/altitude.gd").vertical(o):
			_issue(p,"enable simulation for multilevel actors.")

func _prop(o: Dictionary, p: String) -> void:
	var required = SPATIAL + ["kind"]
	var optional = ["color", "texture", "scale", "yaw", "text", "requires", "dialogue","mesh","finish","lod","elevation","room_id"]
	if o.has("room_id"):
		var path=p+".room_id"
		if o.get("kind")=="level" or p=="props."+str(o.room_id):
			_issue(path,"Only individual objects can belong to a room.")
		elif _edge("props",o.room_id,path):
			var owner=_world.props[o.room_id]
			if not Levels.is_room(owner) or owner.get("zone")!=o.get("zone"):
				_issue(path,"Choose a room in the same zone.")
	if o.get("kind")=="box":
		if o.has("mesh"):
			optional.append("solid")
			if o.has("solid") and not o.solid is bool: _issue(p+".solid","Use true or false.")
		else:
			optional.append("box_size")
			if o.has("box_size"):
				if not o.box_size is Array or o.box_size.size()!=3:
					_issue(p+".box_size","Use [width, height, depth] in meters.")
				else:
					for axis in 3: _number(o.box_size[axis],p+".box_size[%d]"%axis,0.15,12 if axis==1 else 64,false)
	if o.has("elevation"): _number(o.elevation,p+".elevation",-128,256,false)
	if o.has("lod"): _check_feature(p+".lod",LOD.validate(o))
	if o.has("mesh"):
		if o.get("kind") in ["portal","pickup","bridge","building","level"]: _issue(p+".mesh","requires a single solid prop.")
		_check_feature(p+".mesh",Forge.validate(o.mesh))
		if o.has("finish") and o.mesh is Dictionary and o.mesh.has("surfaces"):
			_issue(p+".mesh","Clear the shader finish before applying a portable material.")
		if o.has("finish") and o.mesh is Dictionary and o.mesh.get("profile")=="scene":
			_issue(p+".finish","Godot owns this scene's materials. Clear the finish.")
	if o.has("finish"): _check_feature(p+".finish",Finish.validate(o.finish))
	_enum(o.get("kind"), p + ".kind", KINDS)
	if o.get("kind") is String:
		match o.kind:
			"level":
				required.append_array(["level","elevation"])
				if o.get("scale",1)!=1: _issue(p+".scale","resize walkable surfaces in meters.")
				if o.has("texture"): _issue(p+".texture","choose a style, color or finish for a walkable surface.")
				var invalid=Levels.validate(o.get("level"))
				if invalid: _issue(p+".level",invalid)
				elif _issues.is_empty() and (o.get("yaw",0) is float or o.get("yaw",0) is int) and is_finite(o.get("yaw",0)):
					var turn=deg_to_rad(o.get("yaw",0))
					var half=Vector2(o.level.width,o.level.depth)*0.5
					var span=Vector2.from_angle(turn).abs()*half.x+Vector2.from_angle(turn+PI/2).abs()*half.y
					if maxf(absf(o.pos[0])+span.x,absf(o.pos[1])+span.y)>_extent+0.001:
						_issue(p+".level","keep the rotated footprint within the playable bounds.")
			"building":
				required.append("building")
				if o.get("scale",1) != 1: _issue(p+".scale","resize the building in meters to keep door clearance.")
				if o.has("texture"): _issue(p+".texture","choose a building style, color or finish.")
				var invalid = Architecture.validate(o.get("building"))
				if invalid: _issue(p+".building",invalid)
				elif _issues.is_empty() and (o.get("yaw",0) is float or o.get("yaw",0) is int) and is_finite(o.get("yaw",0)):
					_check_feature(p+".building", Architecture.site_error(o,_world.zones[o.zone],_extent))
			"pickup":
				required.append("item")
				optional.append("count")
				_edge("items", o.get("item"), p + ".item")
				if o.has("count"):
					_number(o.count, p + ".count", 1, 100000)
			"portal":
				required.append("to")
				optional.append_array(["arrival","arrival_elevation"])
				if o.has("arrival_elevation"): _number(o.arrival_elevation,p+".arrival_elevation",-128,256,false)
				_edge("zones", o.get("to"), p + ".to")
				if o.has("arrival"):
					_pos(o.arrival, p + ".arrival")
	_fields(o, p, required, optional)
	if o.has("texture"):
		_enum(o.texture, p + ".texture", TEXTURES)
	if o.has("scale"):
		_number(o.scale, p + ".scale", 0.15, 5, false)
	if o.has("yaw"):
		_number(o.yaw, p + ".yaw", -3600, 3600, false)
	if o.has("text"):
		_text(o.text, p + ".text", 4000, true)
	if o.has("requires"):
		_conditions(o.requires, p + ".requires", false)

func _enemy(o: Dictionary, p: String) -> void:
	_fields(o, p, SPATIAL, ["color", "hp", "damage", "range", "drops","tactics"])
	if o.has("tactics"): _check_feature(p+".tactics",Tactics.validate(o.tactics))
	if o.has("hp"):
		_number(o.hp, p + ".hp", 1, 100000)
	if o.has("damage"):
		_number(o.damage, p + ".damage", 1, 100000)
	if o.has("range"):
		_number(o.range, p + ".range", 1, 30, false)
	if o.has("drops"):
		_group(o.drops, p + ".drops", "items", false)

func _quest(o: Dictionary, p: String) -> void:
	_fields(o, p, ["name", "stages", "end"], ["description"])
	var stages = o.get("stages")
	if not stages is Dictionary or stages.is_empty():
		_issue(p + ".stages", "needs at least one stage.")
		return
	for id in stages:
		if not (id is String or id is StringName) or not is_id(id) or id == "none":
			_issue(p + ".stages", "contains an invalid or reserved ID.")
		else:
			_text(stages[id], p + ".stages." + id)
	if not o.get("end") is Array:
		_issue(p + ".end", "needs an array of terminal stage IDs.")
		return
	var seen = {}
	for id in o.end:
		if not id is String or not stages.has(id) or seen.has(id):
			_issue(p + ".end", "needs unique IDs from this quest’s stages.")
		else:
			seen[id] = true

func _goal(o: Dictionary, p: String, id: String) -> void:
	_fields(o, p, ["name", "steps"], ["requires", "effects", "description","timer"])
	if o.has("timer"):
		var invalid = Deadlines.validate(o.timer)
		if invalid: _issue(p+".timer",invalid)
		else:
			for action in Deadlines.CONTROLS:
				if o.timer.has(action): _edge("props",o.timer[action],p+".timer."+action)
			for field in ["failure","retry"]:
				if o.timer.has(field): _conditions(o.timer[field],p+".timer."+field,true)
	# Keep route keys unambiguous without reserving a quest ID in older worlds.
	if _world.get("quests") is Dictionary and _world.quests.get("goal") is Dictionary:
		var stages = _world.quests.goal.get("stages")
		if stages is Dictionary and stages.has(id):
			_issue(p, "collides with the route key for quests.goal.stages." + id + ".")
	for field in ["requires", "effects"]:
		if o.has(field):
			_conditions(o[field], p + "." + field, field == "effects")
	if not o.get("steps") is Array or o.steps.is_empty() or o.steps.size() > 128:
		_issue(p + ".steps", "needs 1 to 128 ordered events.")
		return
	for i in o.steps.size():
		var step = o.steps[i]
		var at = p + ".steps[%d]" % i
		if not _fields(step, at, ["on", "target", "label"]):
			continue
		_text(step.get("label"), at + ".label", 300)
		var event = step.get("on")
		_enum(event, at + ".on", Goals.TARGETS.keys())
		if not event is String or not Goals.TARGETS.has(event):
			continue
		if not _edge(Goals.TARGETS[event], step.get("target"), at + ".target"):
			continue
		if event == "collect":
			var prop = _world.props[step.target]
			if not prop is Dictionary or prop.get("kind") != "pickup":
				_issue(at + ".target", "must identify a pickup prop.")
		if event == "defeat" and _world.get("modules") is Dictionary and _world.modules.get("combat") is bool and not _world.modules.combat:
			_issue(at + ".on", "cannot require defeat while combat is disabled.")

func _expression_speaker(id:Variant,path:String)->void:
	var actor=_world.actors.get(id) if _world.get("actors") is Dictionary and id is String else null
	if not actor is Dictionary or not actor.has("rig"):
		_issue(path,"requires a rigged actor as the speaker. Rig the actor or clear the line’s expression.")

func _dialogue(o: Dictionary, p: String) -> void:
	_fields(o, p, ["text", "choices"], ["speaker","translations","variants","expression"])
	if o.has("expression"):
		_check_feature(p+".expression",Expressions.validate(o.expression))
		_expression_speaker(o.get("speaker"),p+".expression")
	var problem=Locales.validate_line(o)
	if problem: _issue(p,problem)
	else:
		var idx=0
		for alt in o.get("variants",[]):
			var path=p+".variants[%d]"%idx
			_conditions(alt.requires,path+".requires",false)
			if alt.has("speaker"):
				_edge("actors",alt.speaker,path+".speaker")
				if o.has("expression"): _expression_speaker(alt.speaker,path+".speaker")
			if alt.has("profile") and not alt.has("speaker"): _edge("actors",o.get("speaker"),path+".speaker")
			idx+=1
	_text(o.get("text"), p + ".text")
	var id = o.get("speaker", "")
	if not id is String:
		_issue(p + ".speaker", "needs an actor or prop ID.")
	elif not id.is_empty():
		var actor = _world.get("actors") is Dictionary and _world.actors.has(id)
		var prop = _world.get("props") is Dictionary and _world.props.has(id)
		if actor and prop:
			_issue(p + ".speaker", "is ambiguous. Both a prop and an actor use " + id + ".")
		else:
			_edge("props" if prop else "actors", id, p + ".speaker")
	if not o.get("choices") is Array or o.choices.size() > 64:
		_issue(p + ".choices", "needs an array of up to 64 choices.")
		return
	for i in o.choices.size():
		var choice = o.choices[i]
		var at = p + ".choices[%d]" % i
		if not _fields(choice, at, ["label"], ["next", "requires", "effects"]):
			continue
		_text(choice.get("label"), at + ".label", 300)
		var next = choice.get("next", "")
		if not next is String or not next.is_empty():
			_edge("dialogue", next, at + ".next")
		for field in ["requires", "effects"]:
			if choice.has(field):
				_conditions(choice[field], at + "." + field, field == "effects")

func _conditions(o, p: String, effect: bool) -> void:
	if not _fields(o, p, [], GROUPS + (["heal", "xp"] if effect else [])):
		return
	for key in GROUPS:
		if o.has(key):
			_group(o[key], p + "." + key, key, effect)
	if effect:
		for key in ["heal", "xp"]:
			if o.has(key):
				_number(o[key], p + "." + key, 0, 100000)

func _group(values, p: String, group: String, effect: bool) -> void:
	if not values is Dictionary:
		_issue(p, "must be an object keyed by ID.")
		return
	for id in values:
		if not (id is String or id is StringName) or not is_id(id):
			_issue(p, "contains an invalid ID.")
			continue
		var value = values[id]
		var path = p + "." + id
		match group:
			"flags":
				if effect: _writes[id] = path
				if not value is bool:
					_issue(path, "needs a boolean.")
			"items":
				_edge("items", id, path)
				_number(value, path, -100000 if effect else 1, 100000)
			"skills":
				_enum(id, p, STATS)
				_number(value, path, -100000 if effect else 0, 100000)
			"rep":
				_edge("factions", id, path)
				_number(value, path, -100000, 100000)
			"quests":
				if not _edge("quests", id, path):
					continue
				var q = _world.quests[id]
				if not value is String:
					_issue(path, "needs a stage ID.")
				elif value != "none" and (not q is Dictionary or not q.get("stages") is Dictionary or not q.stages.has(value)):
					_issue(path, "points to an unknown stage " + value.left(48) + ".")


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
	_issues.clear()
	_scan(w, true)
	_world = {}
	if not _issues.is_empty():
		_incoming.clear()
		return
	for table in TABLES:
		var ids = w.get(table, {}).keys()
		ids.sort()
		for raw_id in ids:
			var id = str(raw_id)
			var o = w[table][id]
			var key = table + "." + id
			var refs = _incoming.get(key, [])
			var title = o.get("name", "")
			if table == "dialogue":
				var speaker = o.get("speaker", "")
				var owner = w.actors.get(speaker, w.props.get(speaker, {}))
				title = (owner.get("name", "Dialogue") + " · " + o.text.replace("\n", " ")).left(90)
			var parts = PackedStringArray()
			if o.has("zone"):
				parts.append(w.zones[o.zone].name)
			for field in ["role", "kind", "style", "description"]:
				if o.has(field) and not o[field].is_empty():
					parts.append(o[field].replace("\n", " ").left(80))
			if table=="actors" and o.has("schedule"):
				parts.append("%d daily stops"%o.schedule.size())
			if table == "dialogue":
				parts.append("%d choices" % o.choices.size())
			if table == "quests":
				parts.append("%d stages" % o.stages.size())
			if table == "goals":
				parts.append("%d steps" % o.steps.size())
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
	if w.has("lore"): out.append_array(Lore.warnings(w))
	out.append_array(preload("res://runtime/landings.gd").warnings(w))
	var paths = {}
	var seeds = []
	var active = {}
	var items = {}
	var flags = {}
	var needs = []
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
		if o.kind == "portal":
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
		for arrival in paths[zone]:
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
		for q in fx.get("quests", {}):
			active[q + "." + fx.quests[q]] = true
		for item in fx.get("items", {}):
			if fx.items[item] > 0:
				items[item] = true
		for f in fx.get("flags", {}):
			if fx.flags[f]:
				flags[f] = true
	for id in w.quests:
		var quest = w.quests[id]
		if quest.end.is_empty():
			out.append("quests.%s has no terminal stage." % id)
		for stage in quest.stages:
			if not active.has(id + "." + stage):
				out.append("quests.%s.stages.%s is never set by a reachable choice or objective." % [id, stage])
	for pair in needs:
		var req = pair[1]
		for flag in req.get("flags", {}):
			if req.flags[flag] and not flags.has(flag):
				out.append("%s needs %s, but no reachable choice or objective sets that flag." % [pair[0], flag])
		for item in req.get("items", {}):
			if not items.has(item):
				out.append("%s needs %s, but no reachable source provides that item." % [pair[0], item])
	return out

