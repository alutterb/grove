extends SceneTree
const Graph = preload("res://addons/grove/graph.gd")
const Legacy = preload("res://addons/grove/legacy.gd")
const State = preload("res://runtime/state.gd")
var checks = 0
var failed = 0

func expect(cond: bool, msg: String) -> void:
	checks += 1
	if not cond:
		printerr("Browser migration check failed: ", msg)
		failed += 1

func _init() -> void:
	var source = {
		"format":2, "name":"Old Grove",
		"theme":{"mood":"noir","voice":"wry","graphics":"ps2","notes":"A red sunset.","intensity":75},
		"agents":{"writing":{"system":"old agent prompt"}},
		"scenes":[
			{"name":"Sample", "id":"vale", "env":{"biome":"meadow"}, "nodes":[]},
			{"name":"Depot", "id":"7-UP", "env":{"biome":"sky"}, "nodes":[
				{"name":"Lead","id":"hero","kind":"player","x":4,"z":3},
				{"name":"Mast","id":"TX-1","kind":"tower","x":2.5,"z":-8,"y":1,"color":"#bb7733","yaw":21,"scale":2.5,"texture":"rust","text":"A radio."},
				{"name":"Cup","id":"tx_1","kind":"custom","x":1,"z":1,"parts":[{"shape":"sphere"}],"rules":[{"on":"approach"}]},
				{"name":"Coin","id":"t","kind":"coin","x":-4,"z":-4,"text":"A bit of copper."},
				{"name":"Exit","id":"door","kind":"portal","x":0,"z":-7,"target":"Distant","requires":1}]},
			{"name":"Water","id":"Distant","env":{"biome":"desert"},"nodes":[
				{"name":"Lead","id":"hero","kind":"player","x":3,"z":7},
				{"name":"Goal","id":"door","kind":"portal","x":100,"z":-20,"text":"Almost free."},
				{"name":"Watcher","id":"beast","kind":"slime","x":0,"z":2,"behavior":"chase","text":"Beware the fog."}]}
		]}
	var original = source.duplicate(true)
	var converted = Legacy.convert(source)
	expect(source == original, "Input must be immutable")
	expect(converted.has("world"), str(converted.get("error","Missing world")))
	if converted.has("world"):
		var w = converted.world
		var loglines = "\n".join(converted.notes)
		expect(Graph.errors(w).is_empty(), "Valid graph")
		expect(w.title == "Old Grove" and w.zones.size() == 3, "Title and scenes")
		expect(w.start == "g_7_up" and w.spawn == [4.0,3.0], "Custom scene and player spawn")
		expect(w.theme.notes == "A red sunset." and w.theme.mood == "noir" and w.theme.graphics == "ps2" and w.theme.voice == "wry", "Theme")
		expect("old agent prompt" not in JSON.stringify(converted), "Private browser prompts should be discarded")
		var p = w.props.tx_1
		expect(p.name == "Mast" and p.pos == [2.5,-8.0] and p.kind == "tower" and p.scale == 2.5 and p.yaw == 21 and p.texture == "rust" and p.color == "#bb7733" and p.text == "A radio.", "Object transform, materials, text")
		expect(w.props.tx_1_2.kind == "box", "ID aliases and placeholder")
		expect(w.props.door_2.pos == [45.0, -9.0], "Uniform position scale")
		expect(w.enemies.has("beast"), "Hostile drone")
		expect(w.props.beast_sign.text == "Beware the fog.", "Enemy text is readable on a sign")
		for loss in ["scaled", "height", "custom primitive", "event rules", "specialist", "intensity", "hostile drone"]:
			expect(loss in loglines, "Migration should report " + loss)
		var game = State.new()
		game.reset(w)
		expect(not game.interact("door").is_empty(), "Locked door")
		expect(game.interact("t").is_empty(), "Collect token")
		expect(game.data.talk == "t" and w.dialogue.t.text == "A bit of copper.", "Pickup dialogue")
		game.begin("")
		expect(game.interact("door").is_empty(), "Open door")
		expect(game.data.zone == "distant" and game.data.pos == [1.35,3.15], "Arrival based on spawn")
		expect(game.interact("door_2").is_empty(), "Open goal")
		expect(game.choose(0).is_empty() and game.data.quests.has("grove_goal"), "Finish")
		expect(Legacy.convert(source) == converted, "Repeatable preview and IDs")
	for invalid in [{}, {"scenes":[]}, {"name":"Old","scenes":[null]}, {"name":"Old","scenes":[{"id":"n","name":"N","nodes":[1]}]}]:
		expect(Legacy.convert(invalid).has("error"), "Invalid root or node")
	var custom = source.duplicate(true)
	custom.scenes[1].nodes[1].color = "unsafe"
	expect(Legacy.convert(custom).has("world"), "Keep custom color data")
	for entry in [{"z":NAN},{"x":"0"},{"kind":"script"},{"script":"res://test.gd"},{"pos":[]},{"texture":"glossy"},{"target":"unknown"}]:
		var bad = source.duplicate(true)
		bad.scenes[1].nodes[1].merge(entry, true)
		expect(Legacy.convert(bad).has("error"), "Invalid node field " + str(entry))
	# Optional real browser project, supplied explicitly by the test operator.
	for path in OS.get_cmdline_user_args():
		var result = Legacy.convert(JSON.parse_string(FileAccess.get_file_as_string(path)))
		expect(result.has("world"), str(result.get("error", "Missing world")))
		if result.has("world"):
			var world = result.world
			expect(Graph.errors(world).is_empty(), "External project graph")
			print("External browser export: %d zones, %d props, %d enemies." % [world.zones.size(),world.props.size(),world.enemies.size()])
	print("Grove browser import: ", checks, " checks, ", failed, " failed")
	quit(1 if failed else 0)

