@tool
extends RefCounted
## One-way, data-only migration from the browser edition of Grove.
## The caller owns preview, confirmation, and writes. Input is never mutated.

const Graph = preload("res://addons/grove/graph.gd")
const BIOMES = {"sky":"empty", "meadow":"oasis", "snow":"industrial", "desert":"desert", "volcanic":"industrial"}
const MODELS = {
	"player":"sign", "birch":"tree", "bush":"cactus", "mushroom":"rock", "campfire":"lantern",
	"custom":"box", "chest":"crate", "coin":"sphere", "crystal":"sphere", "key":"sign", "slime":"sphere"
}
const BEHAVIOR = {"player":"control", "key":"collect", "coin":"collect", "crystal":"collect", "portal":"portal", "slime":"patrol"}
const MODES = ["still","spin","float","patrol","chase","collect","portal","control","hurt","win"]
const NODE_FIELDS = ["id","name","kind","x","y","z","yaw","color","scale","texture","behavior","target","speed","range","requires","locked","visible","solid","text","rules","parts","direction"]
const TOKEN = "grove_token"
const FINAL = "grove_goal"

var _w = {
	"version":1, "title":"", "start":"", "spawn":[0,7],
	"theme":{"mood":"neutral","graphics":"standard","voice":"neutral","notes":""},
	"zones":{}, "props":{}, "actors":{}, "enemies":{}, "dialogue":{}, "items":{}, "factions":{}, "quests":{}
}
var _notes = []
var _aliases = {}
var _arrivals = {}
var _ratios = {}
var _object_ids = {}
var _failure = ""
var _old_id = RegEx.create_from_string("^[a-zA-Z0-9_-]{1,64}\\z")
var _bad_id = RegEx.create_from_string("[^a-z0-9_]")

static func convert(p: Dictionary) -> Dictionary:
	return new()._convert(p)

func _fields(obj: Dictionary, allowed: Array) -> bool:
	for key in obj:
		if not (key is String or key is StringName) or key not in allowed:
			return false
	return true

func _label(v) -> bool:
	return v is String and v.length() <= 60 and not v.strip_edges().is_empty()

func _valid_id(v) -> bool:
	return v is String and _old_id.search(v) != null

func _between(v, a: float, b: float) -> bool:
	return (v is float or v is int) and is_finite(v) and a <= v and v <= b

func _unique(original: String, taken: Dictionary) -> String:
	var key = _bad_id.sub(original.to_lower(), "_", true)
	if key[0] not in "abcdefghijklmnopqrstuvwxyz":
		key = "g_" + key
	key = key.left(48)
	var id = key
	var i = 2
	while taken.has(id):
		var suffix = "_" + str(i)
		id = key.left(48 - suffix.length()) + suffix
		i += 1
	return id

func _convert(p: Dictionary) -> Dictionary:
	if not _fields(p, ["format","name","scenes","theme","agents"]) or not _between(p.get("format", 2), 2, 2) or not _label(p.get("name")):
		return {"error":"Choose a browser Grove project JSON with a name and supported format."}
	if not p.get("scenes") is Array or p.scenes.is_empty() or p.scenes.size() > 24:
		return {"error":"Expected 1–24 scenes from browser Grove."}
	var theme = p.get("theme", {})
	if not theme is Dictionary or not _fields(theme, ["mood","graphics","voice","notes","intensity"]):
		return {"error":"Unsupported browser theme."}
	for k in _w.theme:
		if theme.has(k):
			_w.theme[k] = theme[k]
	if p.has("agents"):
		_notes.append("Browser AI settings were excluded. The Godot editor keeps its own specialist file.")
	if theme.has("intensity"):
		_notes.append("The Godot renderer sets mood intensity.")
	_notes.append("Zones use flat ground and new colliders. Check spacing, collision, lighting, weather and paths before play.")
	_notes.append("IDs are normalized and made unique. Movement speeds, ranges and solid overrides are replaced with Godot defaults.")
	_w.title = p.name
	# First pass assigns every zone and spawn before resolving forward portals.
	for s in p.scenes:
		if not s is Dictionary or not _fields(s, ["id","name","env","nodes"]) or not _valid_id(s.get("id")) or not _label(s.get("name")):
			return {"error":"Each scene needs a browser scene ID and name."}
		if _aliases.has(s.id) or not s.get("nodes") is Array or s.nodes.size() > 160:
			return {"error":"Check for duplicate scene IDs or an invalid object list in " + s.name + "."}
		var env = s.get("env", {})
		if not env is Dictionary or not _fields(env, ["biome","time","weather","path"]) or not env.get("biome","sky") is String or not BIOMES.has(env.get("biome","sky")):
			return {"error":"Unsupported environment in " + s.name + "."}
		if env.get("time","day") not in ["day","sunset","dawn","night"] or env.get("weather","clear") not in ["clear","rain","snow","mist"] or not env.get("path",false) is bool:
			return {"error":"Check the weather, time and path in " + s.name + "."}
		var zone = _unique(s.id, _w.zones)
		_aliases[s.id] = zone
		if _w.start == "" and s.id not in ["vale","frost"]:
			_w.start = zone
		var biome = env.get("biome", "sky")
		var context = "Browser environment · %s, %s, %s, path %s" % [biome, env.get("time","day"), env.get("weather","clear"), "on" if env.get("path",false) else "off"]
		_w.zones[zone] = {"name":s.name, "style":BIOMES[biome], "description":context}
		var spawn = [0,7]
		var seen = {}
		var player = false
		var extent = 45.0
		for node in s.nodes:
			if not node is Dictionary or not _valid_id(node.get("id")) or not _fields(node, NODE_FIELDS) or seen.has(node.id) or not _valid_node(node):
				return {"error":"Invalid or duplicate object in " + s.name + " at index " + str(seen.size()) + "."}
			seen[node.id] = true
			extent = maxf(extent, maxf(absf(node.x), absf(node.z)))
			if _mode(node) == "control" and node.get("visible",true):
				if player:
					return {"error":"Two player spawns in " + s.name + "."}
				spawn = [node.x, node.z]
				player = true
		var ratio = 45.0 / extent
		_ratios[zone] = ratio
		_arrivals[zone] = _point(spawn[0], spawn[1], ratio if player else 1.0)
		if ratio < 1.0:
			_notes.append("%s · X/Z positions scaled to %.2f%% to fit ±45 m. Model sizes are unchanged." % [s.name, ratio * 100])
	if _w.start == "":
		_w.start = _aliases[p.scenes[0].id]
	_w.spawn = _arrivals[_w.start].duplicate()
	for s in p.scenes:
		var zone = _aliases[s.id]
		for node in s.nodes:
			_place(node, zone)
			if not _failure.is_empty():
				return {"error":_failure}
	var issues = Graph.errors(_w)
	if not issues.is_empty():
		return {"error":"Cannot import this project. " + issues[0]}
	return {"world":_w, "notes":_notes}

func _valid_node(n: Dictionary) -> bool:
	if not _label(n.get("name")) or not n.get("kind") is String:
		return false
	if not MODELS.has(n.kind) and n.kind not in ["portal","tree","rock","lantern","tower","bridge","crate","fence","box","sphere"]:
		return false
	if not _between(n.get("x"), -512, 512) or not _between(n.get("z"), -512, 512) or not _between(n.get("y",0), -512,512):
		return false
	if not _between(n.get("scale",1), 0.15,5) or not _between(n.get("yaw",0), -3600,3600) or not _between(n.get("requires",0),0,99) or int(n.get("requires",0)) != n.get("requires",0):
		return false
	if not _between(n.get("speed",1.3), 0,12) or not _between(n.get("range",1.5), 0,10):
		return false
	for field in ["locked", "visible", "solid"]:
		if not n.get(field, false) is bool:
			return false
	if not n.get("text","") is String or n.get("text","").length() > 200 or not n.get("direction","") is String:
		return false
	if not n.get("target","") is String or not n.get("color","") is String or n.get("texture","plain") not in Graph.TEXTURES:
		return false
	if not n.get("rules",[]) is Array or not n.get("parts",[]) is Array:
		return false
	return n.get("behavior","still") in MODES

func _point(x: float, z: float, ratio: float) -> Array:
	return [clampf(x * ratio, -45, 45), clampf(z * ratio, -45, 45)]

func _mode(n: Dictionary) -> String:
	return n.get("behavior", BEHAVIOR.get(n.kind, "still"))

func _tokens() -> void:
	_w.items[TOKEN] = {"name":"Grove token", "kind":"key", "description":"One coin, crystal, key or treasure from a browser scene."}

func _place(n: Dictionary, zone: String) -> void:
	var label = "%s / %s" % [_w.zones[zone].name, n.name]
	var losses = []
	var mode = _mode(n)
	var target = n.get("target", "")
	if not target.is_empty() and not _aliases.has(target):
		_failure = label + " points to a missing destination."
		return
	if not target.is_empty() and mode != "portal":
		losses.append("inactive portal destination omitted")
	if n.get("locked",false):
		losses.append("editor lock removed")
	if not n.get("visible",true):
		losses.append("hidden object now visible")
	if not n.get("rules",[]).is_empty():
		losses.append("%d event rules need rebuilding" % n.rules.size())
	if not n.get("parts",[]).is_empty() or n.kind == "custom":
		losses.append("custom primitive parts replaced with a box")
	if not n.get("direction","").is_empty():
		losses.append("individual art direction omitted")
	if n.get("y",0) != 0:
		losses.append("height projected to ground")
	var id = _unique(n.id, _object_ids)
	_object_ids[id] = true
	var pos = _point(n.x, n.z, _ratios[zone])
	var prop = {"name":n.name, "pos":pos, "zone":zone}
	if not n.get("color","").is_empty():
		prop.color = n.color
	if mode == "control" and n.get("visible", true):
		losses.append("player position becomes a spawn, appearance, facing and controls are replaced")
		if not n.get("text","").is_empty():
			losses.append("player line retained on a nearby sign")
			prop.kind = "sign"
			prop.text = n.text
			prop.pos[0] += -1.5 if pos[0] >= 0 else 1.5
			_w.props[id] = prop
	elif mode in ["chase","hurt"] or (n.kind == "slime" and mode == "patrol"):
		losses.append("replaced with a hostile drone using Godot combat, mesh and movement")
		if n.get("text","") != "":
			losses.append("enemy line moved to a nearby sign")
			var marker = _unique(id + "_sign", _object_ids)
			_object_ids[marker] = true
			var offset = -1.5 if pos[0] >= 0 else 1.5
			_w.props[marker] = {"zone":zone, "name":n.name, "kind":"sign", "pos":[pos[0] + offset,pos[1]], "text":n.text}
		if n.get("requires",0) > 0 or n.get("texture","plain") != "plain":
			losses.append("enemy collectible gates and material patterns omitted")
		_w.enemies[id] = prop
	else:
		prop.scale = n.get("scale", 1)
		prop.yaw = n.get("yaw", 0)
		prop.texture = n.get("texture", "plain")
		if not n.get("text", "").is_empty():
			prop.text = n.text
		if n.get("requires",0) > 0:
			_tokens()
			prop.requires = {"items":{TOKEN:int(n.requires)}}
		if mode == "portal" and not target.is_empty():
			prop.kind = "portal"
			prop.to = _aliases[target]
			prop.arrival = _arrivals[prop.to].duplicate()
			if prop.has("text"):
				losses.append("travel text retained for locked interactions only")
		elif mode in ["portal", "win"]:
			prop.kind = "console"
			prop.dialogue = id
			_w.quests[FINAL] = {"name":"Reach the goal", "stages":{"done":"Goal reached."}, "end":["done"]}
			_w.dialogue[id] = {"speaker":id, "text":n.get("text","") if not n.get("text","").strip_edges().is_empty() else n.name,
				"choices":[{"label":"Complete the objective", "effects":{"quests":{FINAL:"done"}}}]}
			losses.append("win trigger becomes an interactive quest ending")
		elif mode == "collect" or n.kind == "chest":
			_tokens()
			prop.kind = "pickup"
			prop.item = TOKEN
			prop.count = 1
			if not prop.get("text","").strip_edges().is_empty():
				prop.dialogue = id
				_w.dialogue[id] = {"speaker":id, "text":prop.text, "choices":[]}
			losses.append("collect manually as one shared token")
		else:
			prop.kind = MODELS.get(n.kind, n.kind)
			if prop.kind == "portal":
				prop.kind = "console"
			if mode != "still":
				losses.append(mode + " motion or control omitted")
		if prop.kind != n.kind and n.kind != "custom":
			losses.append(n.kind + " becomes " + prop.kind)
		_w.props[id] = prop
	if not losses.is_empty():
		_notes.append(label + " · " + ", ".join(losses) + ".")

