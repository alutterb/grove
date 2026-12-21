extends SceneTree
## Test the simulation and search separately from rendering and physics.
const Graph = preload("res://addons/grove/graph.gd")
const Explorer = preload("res://addons/grove/explorer.gd")
const Goals = preload("res://runtime/goals.gd")
const State = preload("res://runtime/state.gd")

var checks = 0
var failures = 0

func check(ok: bool, reason: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		printerr("Objective check failed: ", reason)

func step(on: String, target: String) -> Dictionary:
	return {"on":on, "target":target, "label":on.capitalize() + " " + target.capitalize()}

func puzzle() -> Dictionary:
	return {
		"version":1, "title":"Repeat the note", "theme":{}, "start":"stage", "spawn":[0, 0],
		"modules":{"combat":false, "inventory":false, "journal":false, "progression":false},
		"zones":{"stage":{"name":"Stage"}, "hall":{"name":"Hall"}},
		"items":{}, "enemies":{}, "factions":{}, "quests":{}, "actors":{}, "dialogue":{},
		"props":{
			"key":{"name":"Bell", "kind":"sphere", "zone":"stage", "pos":[2, 2]},
			"lift":{"name":"Lift", "kind":"portal", "zone":"stage", "pos":[-2, 2], "to":"hall",
				"requires":{"flags":{"open":true}}},
			"lamp":{"name":"Lamp", "kind":"lantern", "zone":"hall", "pos":[-2, 2]}
		},
		"goals":{
			"echo":{"name":"Echo", "steps":[step("interact","key"), step("interact","key")],
				"effects":{"flags":{"open":true}}},
			"shine":{"name":"Shine", "steps":[step("enter","hall"), step("interact","lamp")],
				"requires":{"flags":{"open":true}}, "effects":{"flags":{"lit":true}}}
		}
	}

func mixed() -> Dictionary:
	var w = puzzle()
	w.erase("modules")
	w.actors.guide = {"name":"Guide","pos":[-1,0],"zone":"stage"}
	w.items.chip = {"name":"Chip","kind":"key"}
	w.props.cache = {"name":"Cache","kind":"pickup","item":"chip","zone":"stage","pos":[2,4]}
	w.quests.relay = {"name":"Relay","stages":{"on":"Restore the line","done":"Line powered"},"end":["done"]}
	w.enemies.drone = {"name":"Drone","zone":"hall","pos":[3,2],"hp":34}
	w.goals = {
		"line":{"name":"First contact","steps":[step("talk","guide"),step("collect","cache")],
			"effects":{"flags":{"open":true},"quests":{"relay":"on"}}},
		"restore":{"name":"Restoration","steps":[step("enter","hall"),step("defeat","drone"),step("interact","lamp")],
			"requires":{"quests":{"relay":"on"},"items":{"chip":1}},
			"effects":{"quests":{"relay":"done"},"xp":37,"items":{"chip":-1}}}
	}
	return w

func accept_content(w: Dictionary, path: String) -> void:
	check(Graph.errors(w).is_empty(),"Keep "+path)

func validation() -> void:
	var w = mixed()
	check(Graph.errors(w).is_empty(), "Typed objective graph validates")
	check(Graph.warnings(w).is_empty(), "Goal effects count as flag and quest sources")
	check(Graph.references(w,"props","cache") == ["goals.line.steps[1].target"], "Pickup ID reverse edge")
	check(Graph.references(w,"actors","guide") == ["goals.line.steps[0].target"], "Talk reverse edge")
	check(Graph.references(w,"enemies","drone") == ["goals.restore.steps[1].target"], "Combat reverse edge")
	check("goals.restore.steps[0].target" in Graph.references(w,"zones","hall"), "Entry reverse edge")
	check("goals.restore.requires.items.chip" in Graph.references(w,"items","chip"), "Requirement reverse edge")
	check("goals.restore.effects.quests.relay" in Graph.references(w,"quests","relay"), "Effect reverse edge")
	var found = Graph.search(w, "goals.restore", 1)
	check(found.size() == 1 and found[0].id == "restore" and found[0].table == "goals", "Goal is searchable")
	check(Goals.targets(w,"interact","lamp") and not Goals.targets(w,"interact","key"), "Only targeted props activate")
	for value in [null, false, "x", ["x"], {"a":null}]:
		var bad = w.duplicate(true)
		bad.goals = value
		check(not Graph.errors(bad).is_empty(),"Record envelope")
	for value in [null, false, "x", [], [true], [{}], [step("attack","drone")],
			[step("enter","lamp")], [step("talk","cache")], [step("collect","lamp")],
			[step("interact","guide")], [step("defeat","guide")],
			[{"on":"talk","target":"guide","label":"a".repeat(301)}],
			[{"on":23,"target":{},"label":[],"run":"code"}]]:
		var bad = w.duplicate(true)
		bad.goals.line.steps = value
		accept_content(bad, "goals.line.steps")
	var chain = w.duplicate(true)
	chain.goals.line.steps = []
	for i in 128:
		chain.goals.line.steps.append(step("talk","guide"))
	check(Graph.errors(chain).is_empty(), "128 valid steps")
	chain.goals.line.steps.append(step("talk","guide"))
	accept_content(chain, "goals.line.steps")
	for value in ["no", [], null, {"unknown":true}, {"combat":1}, {"inventory":""}, {"combat":{}}]:
		var bad = w.duplicate(true)
		bad.modules = value
		accept_content(bad,"modules")
	var off = w.duplicate(true)
	off.modules = {"combat":false}
	accept_content(off,"goals.restore.steps[1].on")
	var bad = w.duplicate(true)
	bad.goals.line.effects = {"run_script":"x"}
	bad.goals.restore.requires.flags = {"lost":42}
	bad.migrations = {}
	check(not Graph.errors(bad).is_empty(),"Migration metadata")
	bad.erase("migrations")
	accept_content(bad,"goals.line.effects")
	accept_content(bad,"goals.restore.requires")
	bad = w.duplicate(true)
	bad.quests.goal = {"name":"Same key","stages":{"restore":"Conflict"},"end":["restore"]}
	accept_content(bad,"goals.restore")
	bad = w.duplicate(true)
	bad.goals.line.steps.append(step("interact","cache"))
	check("single-use" in "\n".join(Graph.warnings(bad)), "Detect repeated pickup including alias event")
	bad = w.duplicate(true)
	bad.props.erase("lift")
	check("goals.restore.steps[0]" in "\n".join(Graph.warnings(bad)), "Unreachable destination warns")
	bad = w.duplicate(true)
	bad.goals.restore.steps = [step("enter","stage")]
	check("goals.restore.steps[0]" in "\n".join(Graph.warnings(bad)), "Spawning is not portal entry")

func puzzle_checks() -> void:
	var w = puzzle()
	var snapshot = w.duplicate(true)
	var s = State.new()
	s.reset(w)
	var prior = s.data
	check(s.interact("lift") != "" and s.data.goals.is_empty(), "Locked gate does not advance")
	check(s.interact("key") == "" and s.data.goals == {"echo":1}, "Repeated target needs distinct inputs")
	check(prior.goals.is_empty() and prior.flags.is_empty(), "Earlier snapshot remains intact")
	check(s.interact("key") == "" and s.data.goals == {"echo":2} and s.data.flags.open, "Switch opens gate")
	check(s.interact("lift") == "" and s.data.goals.shine == 1 and s.data.zone == "hall", "Portal emits an entry")
	check(s.interact("lamp") == "" and s.data.flags.lit, "Puzzle reward has no RPG prerequisites")
	var result = Explorer.explore(w)
	check(not result.truncated and result.actions.size() == 2, "No quests needed for route search")
	var expected = [{"kind":"prop","id":"key"},{"kind":"prop","id":"key"},{"kind":"prop","id":"lift"},{"kind":"prop","id":"lamp"}]
	check(result.actions.get("goal.shine") == expected, "Structured actions include textless props")
	var replay = Explorer.replay(w, expected)
	check(replay.error == "" and replay.data == s.data, "Replay matches live state")
	check(Explorer.explore(w, 1).truncated, "Route limit respected")
	w.props.lift.requires.flags = {"missing":true}
	var blocked = Explorer.explore(w)
	check(blocked.paths.has("goal.echo") and not blocked.paths.has("goal.shine"), "Broken link costs one route")
	check(blocked.blocked["goal.shine"].step.target == "hall", "First unreached event reported")
	check("Action 3" in Explorer.replay(w, expected).error, "Stale witness identifies failed action")
	w.props.lift.requires.flags = {"open":true}
	check(w == snapshot, "World unchanged by replay")
	w.goals.echo.steps = [step("interact","key")]
	w.goals.duplicate_gate = {"name":"Shared trigger", "steps":[step("interact","lift"),step("enter","hall")]}
	s.reset(w)
	s.interact("key")
	s.interact("lift")
	check(s.data.goals.get("duplicate_gate") == 1, "At most one step per goal per portal use")
	check(not Explorer.explore(w).paths.has("goal.duplicate_gate"), "Search matches simultaneous event semantics")

func mixed_checks() -> void:
	var w = mixed()
	var original = w.duplicate(true)
	var report = Explorer.explore(w)
	check(report.actions.has_all(["relay.on","relay.done","goal.line","goal.restore"]), "Quest and objective routes agree")
	check(report.paths.get("goal.restore", []).size() == 5, "Talk, collect, enter, defeat and interact")
	check(report.actions.get("goal.restore", []) == report.actions.get("relay.done", []), "Completion also reaches final journal stage")
	var replay = Explorer.replay(w, JSON.parse_string(JSON.stringify(report.actions.get("goal.restore", []))))
	check(replay.error == "" and replay.data.dead.has("drone") and replay.data.xp == 37 and replay.data.inventory.is_empty(), "Lootless combat replay reaches payout")
	check(w == original, "Graph and records immutable")
	var s = State.new()
	s.reset(w)
	check(s.interact("cache") == "" and s.data.goals.is_empty(), "Out-of-order pickup does not advance")
	s.reset(w)
	s.talk_to("guide")
	s.interact("cache")
	s.interact("lift")
	var slot = "user://grove_objective_test_%d.json" % OS.get_process_id()
	check(s.save_game(slot) == "", "Save midway")
	s.reset(w)
	check(s.load_game(slot) == "" and s.data.goals.restore == 1, "Restore progress")
	for i in 3:
		check(s.attack("drone") == "" and s.data.goals.restore == 1, "Hit is not defeat")
	check(s.attack("drone") == "" and s.data.goals.restore == 2, "Final blow advances once")
	s.interact("lamp")
	check(s.data.quests.relay == "done" and s.data.xp == 37, "Paid once")
	check(s.save_game(slot) == "", "Save completed run")
	s.reset(w)
	check(s.load_game(slot) == "" and s.interact("lamp") == "" and s.data.xp == 37, "Reload blocks repeat rewards")
	for value in [-1,0,1.2,4,{},null]:
		s.data.goals.restore = value
		check(s.save_game(slot) != "", "Impossible progress cannot be saved")
	for suffix in ["",".bak",".tmp"]:
		if FileAccess.file_exists(slot + suffix):
			DirAccess.remove_absolute(slot + suffix)
	var sample = JSON.parse_string(FileAccess.get_file_as_string("res://examples/last_relay.json"))
	var previous = Explorer.explore(sample)
	check(previous.actions.size() == 7, "All seven legacy routes have witnesses")
	for key in previous.actions:
		var route = JSON.parse_string(JSON.stringify(previous.actions[key]))
		var result = Explorer.replay(sample, route)
		check(result.error == "" and result.data.quests[key.get_slice(".",0)] == key.get_slice(".",1), "Replay " + key)
	for route in [[false], [{"kind":"choose","id":"0"}], [{"kind":"choose","id":0.5}],
			[{"kind":"prop","id":"lamp"}], [{"kind":"defeat","id":"drone"}], [{"kind":"begin","id":"hello"}],
			[{"kind":"talk_to","id":"mara"},{"kind":"prop","id":"rations"}]]:
		check(Explorer.replay(sample, route).error != "", "Reject invalid or impossible actions")

func atomic_checks() -> void:
	var w = mixed()
	w.props.erase("lift")
	w.props.gate = {"name":"Gate","zone":"stage","pos":[0,4],"kind":"portal","to":"hall"}
	w.goals = {
		"first":{"name":"First","steps":[step("interact","gate")],"effects":{"flags":{"open":true},"xp":17}},
		"second":{"name":"Second","steps":[step("enter","hall")],"effects":{"items":{"chip":-1}}}
	}
	var s = State.new()
	s.reset(w)
	var before = s.data.duplicate(true)
	check(s.interact("gate") != "" and s.data == before, "Unpaid simultaneous goal rolls back travel and all rewards")
	w.goals.second.effects = {"flags":{"open":false}}
	s.reset(w)
	check("Conflicting" in s.interact("gate") and s.data == before, "Contradictory rewards never silently overwrite")
	w.goals.second.effects = {"xp":8}
	w.goals.third = {"name":"Wait","requires":{"flags":{"open":true}},"steps":[step("enter","hall")]}
	s.reset(w)
	check(s.interact("gate") == "" and s.data.xp == 25 and not s.data.goals.has("third"), "Simultaneous eligibility evaluated before combined rewards")
	w.goals = {"test":{"name":"No credit","steps":[step("collect","cache")],"effects":{"items":{"chip":-2}}}}
	s.reset(w)
	before = s.data.duplicate(true)
	check(s.interact("cache") != "" and s.data == before, "Failed charge restores pickup and inventory")
	w.goals.test.effects.items.chip = -1
	s.reset(w)
	check(s.interact("cache") == "" and s.data.taken.has("cache") and s.data.inventory.is_empty(), "Collected item funds cost atomically")
	w.goals.test.steps = [step("defeat","drone")]
	w.enemies.drone.zone = "stage"
	w.enemies.drone.hp = 1
	s.reset(w)
	before = s.data.duplicate(true)
	check(s.attack("drone") != "" and s.data == before, "Failed charge restores enemy state")
	w.goals.test.steps = [step("talk","guide")]
	w.actors.guide.dialogue = "greeting"
	w.dialogue.greeting = {"text":"Welcome","choices":[]}
	s.reset(w)
	before = s.data.duplicate(true)
	check(s.talk_to("guide") != "" and s.data == before, "Failed charge restores dialogue state")
	w.goals.test.steps = [step("interact","key")]
	w.goals.test.effects = {"xp":5}
	s.reset(w)
	for i in 10:
		Goals.fire(s,"interact","key")
	check(s.data.xp == 5 and s.data.goals == {"test":1}, "Completed goals never repeat effects")

func _initialize() -> void:
	validation()
	puzzle_checks()
	mixed_checks()
	atomic_checks()
	print("Event objectives and route replay • %d checks, %d failures" % [checks, failures])
	quit(1 if failures else 0)
