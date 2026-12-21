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
var _object_ids = {}

static func convert(p: Dictionary) -> Dictionary:
	return new()._convert(p)

func _unique(original: String, taken: Dictionary) -> String:
	var id=original
	var i=2
	while taken.has(id):
		id=original+"_"+str(i)
		i+=1
	return id

func _convert(p: Dictionary) -> Dictionary:
	if p.get("format",2)!=2 or not p.get("scenes") is Array or p.scenes.is_empty():
		return {"error":"Choose a browser Grove project with scenes."}
	var theme=p.get("theme",{})
	if theme is Dictionary: _w.theme.merge(theme,true)
	if p.has("agents"):
		_notes.append("Browser AI settings were excluded. The Godot editor keeps its own specialist file.")
	_notes.append("Check spacing, collision, lighting, weather and paths before play.")
	_w.title=p.get("name","")
	# Index entry points before resolving forward portals.
	for scene in p.scenes:
		if not scene is Dictionary or not scene.get("id") is String or not Graph.is_id(scene.id) or _w.zones.has(scene.id):
			return {"error":"Each browser scene needs a unique zone ID."}
		if not scene.get("nodes",[]) is Array: return {"error":"Expected a browser object list."}
		if not _w.start and scene.id not in ["vale","frost"]: _w.start=scene.id
		var zone=scene.duplicate(true)
		zone.erase("nodes")
		zone.erase("id")
		var env=zone.get("env",{})
		var biome=env.get("biome","sky") if env is Dictionary else "sky"
		zone.merge({"name":scene.id,"style":BIOMES.get(biome,biome),"description":str(env)})
		_w.zones[scene.id]=zone
		var seen={}
		for node in scene.get("nodes",[]):
			if not node is Dictionary or not node.get("id") is String or not Graph.is_id(node.id) or seen.has(node.id):
				return {"error":"Invalid or duplicate object ID in "+scene.id+"."}
			seen[node.id]=true
			if _mode(node)=="control" and node.get("visible",true):
				_arrivals[scene.id]=[node.get("x",0),node.get("z",0)]
		if not _arrivals.has(scene.id): _arrivals[scene.id]=[0,7]
	if not _w.start: _w.start=p.scenes[0].id
	_w.spawn=_arrivals[_w.start].duplicate()
	for scene in p.scenes:
		for node in scene.get("nodes",[]):
			var copy=node.duplicate(true)
			copy.merge({"kind":"","name":node.id,"x":0,"z":0})
			_place(copy,scene.id)
	var issues = Graph.errors(_w)
	if issues: return {"error":"Cannot import this project. " + issues[0]}
	return {"world":_w, "notes":_notes}

func _mode(n: Dictionary) -> String:
	return str(n.get("behavior", BEHAVIOR.get(n.get("kind"), "still")))

func _tokens() -> void:
	_w.items[TOKEN] = {"name":"Grove token", "kind":"key", "description":"One coin, crystal, key or treasure from a browser scene."}

func _place(n: Dictionary, zone: String) -> void:
	var label = "%s / %s" % [_w.zones[zone].name, n.name]
	var losses = []
	var mode = _mode(n)
	var target = n.get("target", "")
	if not n.get("visible",true):
		losses.append("hidden object now visible")
	if n.get("rules") is Array and n.rules:
		losses.append("%d event rules need rebuilding" % n.rules.size())
	if n.get("parts") or n.kind == "custom":
		losses.append("custom primitive parts replaced with a box")
	var id = _unique(n.id, _object_ids)
	_object_ids[id] = true
	var pos=[n.x,n.z]
	var prop=n.duplicate(true)
	prop.erase("id")
	prop.zone=zone
	prop.merge({"pos":pos,"elevation":n.get("y",0)})
	if mode == "control" and n.get("visible", true):
		losses.append("player position becomes a spawn, appearance, facing and controls are replaced")
		if n.get("text"):
			losses.append("player line retained on a sign")
			prop.kind = "sign"
			prop.text = n.text
			_w.props[id] = prop
	elif mode in ["chase","hurt"] or (n.kind == "slime" and mode == "patrol"):
		losses.append("replaced with a hostile drone using Godot combat, mesh and movement")
		_w.enemies[id] = prop
	else:
		prop.scale = n.get("scale", 1)
		prop.yaw = n.get("yaw", 0)
		prop.texture = n.get("texture", "plain")
		if n.get("text"):
			prop.text = n.text
		if n.get("requires") is int or n.get("requires") is float:
			_tokens()
			prop.requires = {"items":{TOKEN:n.requires}}
		if mode == "portal" and target:
			prop.kind = "portal"
			prop.to = target
			if _arrivals.has(target): prop.arrival = _arrivals[target].duplicate()
			if prop.has("text"):
				losses.append("travel text retained for locked interactions only")
		elif mode in ["portal", "win"]:
			prop.kind = "console"
			prop.dialogue = id
			_w.quests[FINAL] = {"name":"Reach the goal", "stages":{"done":"Goal reached."}, "end":["done"]}
			_w.dialogue[id] = {"speaker":id, "text":n.get("text","") if n.get("text") else n.name,
				"choices":[{"label":"Complete the objective", "effects":{"quests":{FINAL:"done"}}}]}
			losses.append("win trigger becomes an interactive quest ending")
		elif mode == "collect" or n.kind == "chest":
			_tokens()
			prop.kind = "pickup"
			prop.item = TOKEN
			prop.count = 1
			if prop.get("text"):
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
			losses.append(str(n.kind) + " becomes " + str(prop.kind))
		_w.props[id] = prop
	if not losses.is_empty():
		_notes.append(label + " · " + ", ".join(losses) + ".")

