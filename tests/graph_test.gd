extends SceneTree
const Graph = preload("res://addons/grove/graph.gd")

var _checks = 0
var _failed = 0

func expect(value: bool, why: String) -> void:
	_checks += 1
	if not value:
		_failed += 1
		printerr("Graph check failed: ", why)

func example() -> Dictionary:
	return {
		"version":1, "title":"Departure", "start":"pier", "spawn":[0,7],
		"theme":{"mood":"dreamlike", "graphics":"pixel", "notes":"The tidal engine."},
		"zones":{"pier":{"name":"The Pier", "style":"oasis"}, "lift":{"name":"Lift House"}},
		"actors":{"sailor":{"name":"Mira Coil", "zone":"pier", "pos":[1,2], "role":"Sailor", "dialogue":"ask", "faction":"union", "patrol":[[1,5]]}},
		"props":{
			"way":{"kind":"portal", "name":"Lift", "zone":"pier", "pos":[3,1], "to":"lift", "arrival":[0,0], "requires":{"flags":{"power":true}}},
			"lost":{"kind":"pickup", "name":"Lost parcel", "zone":"pier", "pos":[1,1], "item":"fuse", "count":1, "texture":"metal", "color":"#A080B5"},
		},
		"enemies":{"bird":{"name":"Gull", "zone":"pier","pos":[-2,-2], "hp":10, "damage":3, "drops":{"fuse":1}}},
		"factions":{"union":{"name":"Dockworkers"}},
		"items":{"fuse":{"name":"Salt fuse", "kind":"key", "description":"Salvaged copper"}},
		"quests":{"restore":{"name":"A new tide", "stages":{"fix":"Repair the lift.", "done":"Find the sailor."},"end":["done"]}},
		"dialogue":{
			"ask":{"speaker":"sailor", "text":"Seen the lift?", "choices":[
				{"label":"I will fix it.", "next":"answer", "requires":{"quests":{"restore":"none"}}, "effects":{"quests":{"restore":"fix"}}}]},
			"answer":{"speaker":"way", "text":"One more step.", "choices":[
				{"label":"Use the fuse.", "requires":{"items":{"fuse":1},"quests":{"restore":"fix"},"rep":{"union":0},"skills":{"repair":1}}, "effects":{"quests":{"restore":"done"}, "items":{"fuse":-1}, "rep":{"union":1}, "flags":{"power":true}, "xp":100, "heal":5}}]},
		}
	}

func reject(w: Dictionary, path: String) -> void:
	var reasons = Graph.errors(w)
	expect(path in "\n".join(reasons), "Missing error path " + path + " in " + str(reasons))

func _init() -> void:
	var w = example()
	var snapshot = w.duplicate(true)
	expect(Graph.errors(w).is_empty(), "Unexpected errors " + str(Graph.errors(w)))
	expect(Graph.warnings(w).is_empty(), "Unexpected warnings " + str(Graph.warnings(w)))
	expect(Graph.errors(JSON.parse_string(JSON.stringify(w))).is_empty(), "JSON round trip")
	expect(Graph.is_id("a1_b") and Graph.is_id("z".repeat(48)), "Valid IDs")
	for valid in ["_", "3cats", "aA", "ß", "中", "ab\n", "w".repeat(49)]:
		expect(Graph.is_id(valid), "Valid ID " + valid)
	for bad in ["", "a.b", "a/b", "a@b", "a:b", "a%b", 'a"b']:
		expect(not Graph.is_id(bad), "Invalid ID " + bad)
	expect(Graph.references(w, "zones", "pier").size() == 5, "Start, two props, an actor and a drone")
	expect(Graph.references(w, "items", "fuse").size() == 4, "Pickup, drop, condition and cost")
	expect("dialogue.answer.choices[0].effects.items.fuse" in Graph.references(w, "items", "fuse"), "Specific usage paths")
	expect(Graph.references(w, "actors", "sailor") == ["dialogue.ask.speaker"], "Speaker")
	expect(Graph.references(w, "props", "way") == ["dialogue.answer.speaker"], "Prop speaking")
	expect(Graph.references(w, "dialogue", "answer") == ["dialogue.ask.choices[0].next"], "Dialogue branch")
	expect(Graph.references(w, "factions", "union").size() == 3, "Faction membership and guards")
	expect(Graph.references(w, "quests", "restore").size() == 4, "Quest guards and effects")
	expect(Graph.search(w, "MIRA COIL", 1)[0].id == "sailor", "Character name")
	expect(Graph.search(w, "items.fuse", 1)[0].id == "fuse", "Qualified ID")
	expect(Graph.search(w, "salvaged copper", 1)[0].id == "fuse", "Object lore")
	expect(Graph.search(w, "seen the lift")[0].id == "ask", "Dialogue text")
	expect(Graph.search(w, "dockworkers", 1)[0].table == "factions", "Faction names")
	expect(Graph.search(w, "zzzz").is_empty(), "No results")
	expect(Graph.search(w, "", 3).size() == 3 and Graph.search(w, "", 0).is_empty(), "Result limit")
	var index = Graph.new()
	index.build_index(w)
	var first = index.lookup("Mira", 1)
	expect(first == Graph.search(w, "Mira", 1), "Indexed ranking equals static ranking")
	first[0].id = "modified"
	index.incoming("items","fuse").clear()
	expect(index.lookup("Mira", 1)[0].id == "sailor", "Returned rows are detached")
	expect(index.incoming("items","fuse").size() == 4, "Returned references are detached")
	var other = w.duplicate(true)
	other.actors.sailor.name = "Jun"
	other.enemies.bird.drops.clear()
	index.build_index(other)
	expect(index.lookup("Mira").is_empty() and index.incoming("items","fuse").size() == 3, "Refresh removes stale rows and edges")
	other.actors.sailor.name = "Zia"
	expect(index.lookup("Jun").size() > 0, "Snapshot does not alias a mutable draft")
	index.build_index({})
	expect(index.lookup("").is_empty() and index.incoming("items","fuse").is_empty(), "An invalid draft cannot retain stale hits")
	expect(w == snapshot, "Queries leave the original world untouched")

	for path in ["version"] + Graph.REQUIRED:
		var missing = w.duplicate(true)
		missing.erase(path)
		reject(missing, path)
	for val in [NAN, INF, false, 46.01, -46, "20", null, [], {}]:
		var bad = w.duplicate(true)
		bad.props.way.pos[0] = val
		expect(Graph.errors(bad).is_empty(),"Keep position "+str(val))
	for table in Graph.TABLES:
		var bad = w.duplicate(true)
		if not bad.has(table):
			bad[table] = {}
		bad[table]["invalid"] = null
		reject(bad, table + ".invalid")
	for group in ["items", "flags", "quests", "rep", "skills", "heal", "xp", "run_script"]:
		var bad = w.duplicate(true)
		bad.dialogue.answer.choices[0].effects[group] = "wrong"
		expect(Graph.errors(bad).is_empty(),"Keep effect "+group)
	for path in [
		["items", "fuse", "props.lost.item"],
		["zones", "lift", "props.way.to"],
		["factions", "union", "actors.sailor.faction"],
		["quests", "restore", "effects.quests.restore"],
		["dialogue", "answer", "choices[0].next"],
		["dialogue", "ask", "actors.sailor.dialogue"],
		["actors", "sailor", "dialogue.ask.speaker"]
	]:
		var bad = w.duplicate(true)
		bad[path[0]].erase(path[1])
		expect(Graph.errors(bad).is_empty(),"Keep reference "+path[2])
	var invalid = w.duplicate(true)
	invalid.quests.restore.end = ["done", "done"]
	invalid.props.lost.count = 0.5
	invalid.dialogue.answer.choices[0].effects.quests.restore = "fin"
	invalid.dialogue.answer.choices[0].requires.skills.hack = 2
	invalid.enemies.bird.range = 31
	invalid.actors.sailor.patrol = [false]
	invalid.theme.mood = "mystery"
	invalid.actors.sailor.script = "res://unwanted.gd"
	invalid.props.way.texture = "unavailable"
	invalid.props.lost.color = "#Z01357"
	invalid.factions.union.name = "a".repeat(101)
	expect(Graph.errors(invalid).is_empty(),"Keep unknown fields and values")
	var isolated = w.duplicate(true)
	isolated.zones.arch = {"name":"Arch"}
	isolated.actors.sailor.erase("dialogue")
	isolated.dialogue.answer.choices[0].next = "ask"
	var hints = "\n".join(Graph.warnings(isolated))
	for key in ["zones.arch", "dialogue.ask", "dialogue.answer", "quests.restore.stages.done", "power"]:
		expect(key in hints, "Missing warning for " + key)
	var loop = w.duplicate(true)
	loop.dialogue.answer.choices[0].next = "ask"
	loop.props.way.to = "pier"
	loop.zones.erase("lift")
	expect(Graph.warnings(loop).is_empty(), "Cyclic reachability should terminate")
	# Scripts that set flags or give items (static or dynamic) stop false alarms.
	var sw = w.duplicate(true)
	sw.dialogue.answer.choices[0].effects.erase("flags")
	sw.props.erase("lost")
	sw.enemies.bird.drops.clear()
	expect("power" in "\n".join(Graph.warnings(sw)) and "fuse" in "\n".join(Graph.warnings(sw)), "Unset flag and missing item warn without scripts")
	var sw_false = sw.duplicate(true)
	sw_false.scripts = {"s":{"name":"S","source":"on start:\n\tset_flag(\"power\", false)"}}
	expect("power" in "\n".join(Graph.warnings(sw_false)), "Setting flag only to false still warns")
	var sw_static = sw.duplicate(true)
	sw_static.scripts = {"s":{"name":"S","source":"on start:\n\tset_flag(\"power\", true)\n\tgive(\"fuse\", 1)"}}
	expect(Graph.warnings(sw_static).is_empty(), "Static script set_flag and give clear warnings · " + str(Graph.warnings(sw_static)))
	var sw_dyn = sw.duplicate(true)
	sw_dyn.scripts = {"s":{"name":"S","source":"on start:\n\tvar k = \"pow\" + \"er\"\n\tset_flag(k, true)\n\tvar it = \"fu\" + \"se\"\n\tgive(it, 1)"}}
	expect(Graph.warnings(sw_dyn).is_empty(), "Dynamic script set_flag and give clear warnings · " + str(Graph.warnings(sw_dyn)))
	if "--large" in OS.get_cmdline_user_args():
		_large_catalog()
	print("Grove graph: ", _checks, " checks, ", _failed, " failed")
	quit(1 if _failed else 0)


# Optional data-only check: godot --headless --script tests/graph_test.gd -- --large
# No geometry is instantiated. These timings measure search, not streaming or FPS.
func _large_catalog() -> void:
	var w = example()
	for i in 50:
		var zone = "district_%d" % i
		w.zones[zone] = {"name":"District %d" % i}
		for j in 100:
			w.props["drum_%d_%d" % [i,j]] = {
				"zone":zone, "pos":[j % 10, int(j / 10)], "name":"Fuel drum %d %d" % [i,j], "kind":"barrel", "texture":"rust"
			}
	var start = Time.get_ticks_usec()
	var errors = Graph.errors(w)
	var validated = Time.get_ticks_usec()
	var index = Graph.new()
	index.build_index(w)
	var built = Time.get_ticks_usec()
	var found = []
	for i in 10:
		found = index.lookup("props.drum_43_7", 1)
	var searched = Time.get_ticks_usec()
	var incoming = []
	for i in 1000:
		incoming = index.incoming("zones", "district_43")
	var referenced = Time.get_ticks_usec()
	expect(errors.is_empty(), "Large catalog")
	expect(found.size() == 1 and found[0].id == "drum_43_7", "Find exact ID among 5,000 props")
	expect(incoming.size() == 100, "District links among 5,000 props")
	print("5,000 extra props across 50 zones · validation %.2f ms · index build %.2f ms · lookup %.2f ms · references %.2f us" % [
		(validated-start)/1000.0,(built-validated)/1000.0,(searched-built)/10000.0,(referenced-searched)/1000.0])
