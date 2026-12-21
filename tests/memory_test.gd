extends SceneTree
## Save continuity is independent of all four optional game modules.
const State = preload("res://runtime/state.gd")
const Migration = preload("res://runtime/migration.gd")
const Graph = preload("res://addons/grove/graph.gd")

var path = "user://memory_%d.json" % OS.get_process_id()
var checks = 0
var failures = 0

func check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(label)

func legacy() -> Dictionary:
	return {
		"version":1, "title":"Greenhouse", "theme":{"mood":"neutral","voice":"quiet"},
		"modules":{"combat":false,"inventory":false,"journal":false,"progression":false},
		"zones":{"hall":{"name":"Hall"},"yard":{"name":"Yard"}},
		"start":"hall", "spawn":[0,0], "items":{}, "enemies":{}, "quests":{}, "factions":{},
		"actors":{"bee":{"name":"Bee","pos":[5,6],"zone":"hall","patrol":[[0,2],[4,5]]}},
		"props":{"door":{"name":"Exit","kind":"portal","pos":[1,1],"zone":"hall","to":"yard","arrival":[-1,3]}},
		"dialogue":{}
	}

func garden() -> Dictionary:
	var w = legacy()
	w.simulation = {"start":1439, "step":10, "streaming":{"enabled":true,"extent":120}}
	w.props.door.arrival = [90.0,-120.0]
	return w

func save_payload(source: String, candidate: Dictionary) -> void:
	var envelope = JSON.parse_string(FileAccess.get_file_as_string(source))
	envelope.payload = JSON.stringify(candidate)
	# Test schema validation even if the checksum can be regenerated.
	envelope.sha256 = envelope.payload.sha256_text()
	var f = FileAccess.open(path + ".bad", FileAccess.WRITE)
	f.store_string(JSON.stringify(envelope))
	f.close()

func check_snapshots() -> void:
	var w = garden()
	check(Graph.errors(w).is_empty(), "Non-RPG garden validates")
	var state = State.new()
	state.reset(w)
	check(state.data.sim.minute == 1439.0 and state.data.sim.actors.bee.zone == "hall", "Use authored defaults")
	state.data.sim.actors.bee.pos[0] = 12
	check(w.actors.bee.pos[0] == 5, "Simulated positions are separate from authoring data")
	state.data.sim.minute = 2890.75
	state.data.sim.actors.bee.merge({"pos":[97.5,-63.25],"zone":"yard","activity":"Gathering pollen",
		"patrol":1,"wait":1.5,"pending":9.75}, true)
	check(state.talk_to("bee") != "", "Disallow interaction at former location")
	check(state.interact("door") == "" and state.data.pos == [90.0,-120.0], "Portal respects extended world bounds")
	check(state.talk_to("bee") == "", "Use current actor zone")
	check(state.save_game(path) == "", "Save dynamic actors and clock")
	var snapshot = state.data.duplicate(true)
	state.reset(w)
	check(state.load_game(path) == "" and state.data == snapshot, "Restore day, position, activity, waypoint and delayed update")
	check(state.data.sim.actors.bee.patrol is int, "Restore patrol index as integer")
	for edit in [{"zone":"void"},{"pos":[-121,2]},{"pos":{}},{"pos":["2",3]},
			{"reacting":"true"},{"activity":"a".repeat(81)},{"activity":false},{"patrol":2},{"patrol":0.5},
			{"wait":1.51},{"wait":null},{"pending":10.01},{"pending":-1},{"path_cache":[]}]:
		var d = snapshot.duplicate(true)
		d.sim.actors.bee.merge(edit, true)
		save_payload(path, d)
		check(state.load_game(path+".bad") != "" and state.data == snapshot, "Reject actor field " + str(edit))
	for edit in [{"minute":-0.5},{"minute":1_000_000_001},{"minute":"late"},{"actors":{}},
			{"actors":{"bee":null}},{"actors":{"bee":snapshot.sim.actors.bee,"fly":{}}},{"navigation":{}}]:
		var d = snapshot.duplicate(true)
		d.sim.merge(edit, true)
		save_payload(path, d)
		check(state.load_game(path+".bad") != "" and state.data == snapshot, "Reject simulation field " + str(edit))
	state.data.sim.minute = INF
	check(state.save_game(path) != "", "Reject non-finite local time")
	state.data.sim.minute = 30.5
	state.data.sim.actors.bee.pos = [NAN, 0]
	check(state.save_game(path) != "" and state.load_game(path) == "" and state.data == snapshot,
		"Corrupt actor cannot overwrite good save")
	var blank = legacy()
	blank.actors.clear()
	blank.simulation = {}
	state.reset(blank)
	check(state.data.sim == {"minute":480.0, "actors":{}} and state.save_game(path) == "", "Empty simulation is valid")
	blank.simulation.streaming = {"enabled":false, "extent":120}
	state.reset(blank)
	state.data.pos = [90,0]
	check(state.save_game(path) != "", "Disabled streaming uses original bounds")

func check_migrations() -> void:
	var state = State.new()
	var before = legacy()
	state.reset(before)
	state.data.flags.open = true
	check(not state.data.has("sim") and state.save_game(path+".old") == "", "Preserve CP02 slot format")
	var enabled = garden()
	state.reset(enabled)
	check(state.load_game(path+".old") != "", "Require approval before enabling simulation")
	var prepared = Migration.prepare(before, enabled)
	check(not prepared.has("error"), "Can approve enabling simulation")
	var first = prepared.world
	check(Graph.errors(first).is_empty(), "Clock defaults validate in approved link")
	state.reset(first)
	check(state.load_game(path+".old") == "" and state.data.flags.open and state.data.sim.minute == 1439,
		"Carry legacy player state and initialize clock")
	check(state.data.sim.actors.bee.pos == [5,6], "Initialize all actors on first activation")
	state.data.sim.minute = 2055.375
	state.data.sim.actors.bee.merge({"zone":"yard","pos":[116.0,13.25],"activity":"Resting",
		"patrol":1,"wait":0.2,"pending":0.55}, true)
	check(state.interact("door") == "" and state.save_game(path+".moving") == "", "Persist an inactive actor away from spawn")
	var prior = state.data.duplicate(true)
	var next = first.duplicate(true)
	next.simulation.start = 120
	next.actors.bee.pos = [0,2]
	next.actors.moth = {"name":"Moth","zone":"yard","pos":[80,10]}
	var second = Migration.prepare(first, next).world
	var third = second.duplicate(true)
	third.actors.drone = third.actors.bee
	third.actors.erase("bee")
	third.actors.moth.zone = "field"
	third.zones.field = third.zones.yard
	third.zones.erase("yard")
	third.props.door.to = "field"
	var mapped = Migration.prepare(second, third, {"actors":{"bee":"drone"},"zones":{"yard":"field"}})
	check(not mapped.has("error"), "Approve both dynamic actor and zone remaps")
	var w = JSON.parse_string(JSON.stringify(mapped.world))
	check(Graph.errors(w).is_empty(), "Converted chain validates after JSON round trip")
	state.reset(w)
	check(state.load_game(path+".moving") == "", "Upgrade through actor addition and two ID remaps")
	check(state.data.sim.minute == prior.sim.minute and state.data.zone == "field", "Preserve absolute time despite a new start")
	var expected = prior.sim.actors.bee.duplicate(true)
	expected.zone = "field"
	check(state.data.sim.actors.drone == expected and not state.data.sim.actors.has("bee"), "Remap current zone, retain movement")
	check(state.data.sim.actors.moth == Migration.actor_state(w.actors.moth), "New actor initialized and remapped in later revision")
	var migrated = state.data.duplicate(true)
	var old_actor = prior.sim.actors.bee
	for broken in [null, {}, {"bee":false}, {"bee":{}}, {"bee":expected}, {"drone":old_actor},
			{"bee":old_actor,"drone":old_actor},{"bee":old_actor,"moth":old_actor}]:
		var invalid = prior.duplicate(true)
		invalid.sim.actors = broken
		save_payload(path+".moving", invalid)
		check(state.load_game(path+".bad") != "" and state.data == migrated, "Reject malformed or colliding source actors")
	check(state.load_game(path+".old") == "" and state.data.sim.minute == 1439 and state.data.sim.actors.drone.pos == [5.0,6.0],
		"CP02 slot gets the first approved simulation defaults before subsequent remaps")
	for edit in [{"start":false},{"start":1440},{"added":{"bad id":{}}},{"added":{"moth":{"zone":"yard","pos":[0,"far"]}}},
			{"added":{"moth":{"zone":"yard","pos":[0,1],"code":"bogus"}}},{"unknown":0}]:
		var forged = w.duplicate(true)
		forged.migrations[1].sim.merge(edit,true)
		check(not Migration.errors(forged).is_empty(), "Reject malformed migration defaults " + str(edit))
	var reduced = w.duplicate(true)
	reduced.simulation.streaming.extent = 100
	check(Migration.prepare(w, reduced).has("error"), "Refuse potentially out-of-bounds positions")
	reduced = w.duplicate(true)
	reduced.actors.drone.patrol.pop_back()
	check(Migration.prepare(w, reduced).has("error"), "Refuse invalidated waypoint index")
	reduced = w.duplicate(true)
	reduced.actors.erase("moth")
	check(Migration.prepare(w, reduced).has("error"), "Require explicit remap of tracked actors")
	var simple = legacy()
	simple.simulation = {}
	check(Migration.prepare(simple, legacy()).has("error"), "Refuse losing the clock")

func check_standings() -> void:
	var w = garden()
	w.factions = {
		"sun":{"name":"Sun","drift":1,"links":{"rain":50,"shade":-50}},
		"rain":{"name":"Rain","drift":-2,"links":{"sun":100,"soil":50}},
		"shade":{"name":"Shade"}, "soil":{"name":"Soil"}
	}
	w.actors.bee.dialogue = "welcome"
	w.dialogue.welcome = {"speaker":"bee","text":"Plant a seed?","choices":[{"label":"Yes","effects":{"rep":{"sun":5}}}]}
	var state = State.new()
	state.reset(w)
	state.drift_hours(4)
	check(state.apply_effects({"rep":{"sun":5}}) == "" and state.data.rep == {"sun":5,"rain":0,"shade":0,"soil":0},
		"Standing links and drift are opt-in")
	w.simulation.factions = true
	check(Graph.errors(w).is_empty(), "Reputation graph works independently of optional modules")
	state.reset(w)
	check(state.talk_to("bee") == "" and state.choose(0) == "", "Pay dialogue reward")
	check(state.data.rep == {"sun":5,"rain":3,"shade":-3,"soil":0}, "Signed nearest rounding and no second-hop effects")
	check(state.apply_effects({"rep":{"sun":-5}}) == "" and state.data.rep == {"sun":0,"rain":0,"shade":0,"soil":0},
		"Negative direct changes invert linked contributions")
	var fx = {"rep":{"sun":4,"rain":-2}}
	check(state.apply_effects(fx) == "" and state.data.rep == {"sun":2,"rain":0,"shade":-2,"soil":-1},
		"Merge direct and linked changes without cycling")
	check(fx == {"rep":{"sun":4,"rain":-2}}, "Keep authored reward immutable")
	state.reset(w)
	state.drift_hours(3)
	var batch = state.data.rep.duplicate()
	check(batch == {"sun":-3,"rain":-3,"shade":-3,"soil":-3}, "Apply rounded links once per hour")
	state.reset(w)
	for i in 3:
		state.drift_hours(1)
	check(batch == state.data.rep, "Large and small clock steps have identical drift")
	state.data.rep.rain = State.LIMIT
	var previous = state.data.duplicate(true)
	for bad in [{"sun":2},{"sun":1.1},{"cloud":3}]:
		check(state.apply_effects({"flags":{"done":true},"rep":bad}) != "" and state.data == previous,
			"Invalid linked event rolls back unrelated effects")
	check(state.apply_effects({"rep":{"sun":2,"rain":-1}}) == "" and state.data.rep.rain == State.LIMIT,
		"Validate net change after offsetting credit and debit")
	state.data.rep.sun = -State.LIMIT
	state.drift_hours(4)
	check(state.data.rep.sun == -State.LIMIT, "Clock drift saturates at limits")
	w.goals = {"visit":{"name":"Find bee","steps":[{"on":"talk","target":"bee","label":"Say hello"}],
		"effects":{"rep":{"sun":2}}}}
	state.reset(w)
	state.data.rep.rain = State.LIMIT
	check(state.talk_to("bee") != "" and state.data.goals.is_empty() and state.data.talk == "",
		"Linked overflow leaves objective and dialogue unchanged")
	state.data.rep.rain = 0
	check(state.talk_to("bee") == "" and state.data.rep.rain == 1 and state.data.goals.visit == 1,
		"Retry and apply objective reward once")
	check(state.talk_to("bee") == "" and state.data.rep.rain == 1, "No duplicate payout")
	check(state.save_game(path) == "" and state.load_game(path) == "" and state.data.rep.rain == 1,
		"Loading reputation never reapplies links")

func _initialize() -> void:
	check_snapshots()
	check_migrations()
	check_standings()
	for suffix in ["", ".bad", ".old", ".moving"]:
		for part in ["", ".bak", ".tmp"]:
			var file = path + suffix + part
			if FileAccess.file_exists(file):
				DirAccess.remove_absolute(file)
	print("Memory • %d checks, %d failures" % [checks, failures])
	quit(1 if failures else 0)
