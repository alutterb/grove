extends SceneTree
const Game = preload("res://runtime/game.gd")
const Explorer = preload("res://addons/grove/explorer.gd")
const Graph = preload("res://addons/grove/graph.gd")
const Store = preload("res://addons/grove/workspace.gd")
const English = preload("res://addons/grove/english.gd")
const State = preload("res://runtime/state.gd")
const Deadlines = preload("res://runtime/deadlines.gd")

# This is the runnable example in docs/DEADLINES.md.
const ROUTE = """Add a scene called Gallery.
Add a portal called Lift in Main at (0, 1) to Gallery at (0, 5).
Add a portal called Exit in Gallery at (4, 2) to Main at (0, 7).
Add a console named Switch in Main at (2, 5).
Add a lantern named Signal in Main at (-2, 5).
Add a console named Hold in Gallery at (2, 3).
Add a console named Continue in Gallery at (2, 1).
Add a console named Abort in Gallery at (-2, 3).
Add a console named Reset in Gallery at (-2, 1).
Add a sphere named Lens in Gallery at (0, -2).
Add a quest called Exposure.
Add a stage trying to Exposure: Align the lens.
Add a final stage late to Exposure: The light faded.
Add a final stage aligned to Exposure: The image appeared.
Add an objective called Visit: enter Gallery.
When Visit is complete set visited true.
Add an objective called Beacon: use Signal then enter Gallery then use Lens.
Give Beacon a deadline of 30 seconds.
Start Beacon at Switch.
Pause Beacon at Hold.
Resume Beacon at Continue.
Fail Beacon at Abort.
Restart Beacon at Reset.
When Beacon fails set missed true and set Exposure to late.
When Beacon restarts set missed false and set Exposure to trying.
When Beacon is complete set Exposure to aligned and give 8 xp."""
var checks = 0
var failures = 0
var slot = "user://deadline_test_%s.json" % OS.get_process_id()

func check(ok: bool, reason: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		printerr("Deadline check failed: ", reason)

func edit(w: Dictionary, lines: String) -> Dictionary:
	var plan = English.plan(lines, w)
	check(not plan.has("error"), plan.get("error", ""))
	if plan.has("error"): return {}
	var out = Store.apply(w, plan)
	check(not out.has("error"), out.get("error", ""))
	return out.get("world", {})

func use(state, ids: Array) -> void:
	for id in ids:
		var error = state.interact(id)
		check(error == "", "Use " + id + ". " + error)

func reload_state(state) -> void:
	var snapshot = state.data.duplicate(true)
	# JSON restores coordinates as floats even if the blank spawn used ints.
	snapshot.pos = [float(snapshot.pos[0]), float(snapshot.pos[1])]
	var error = state.save_game(slot)
	check(error == "", "Save. " + error)
	state.reset(state.world)
	error = state.load_game(slot)
	check(error == "" and state.data == snapshot, "Load. " + error)

func authoring(w: Dictionary) -> void:
	var original = English.plan("Start the clock at 08:00.\nStart in Main at (0, 5).", w)
	check(not original.has("error"), "Retain clock and spawn instructions")
	var cfg = w.goals.beacon.timer
	check(Graph.warnings(w).is_empty(), "Failure and recovery stage sources are tracked")
	var locked = w.duplicate(true)
	locked.goals.beacon.timer.erase("resume")
	locked.goals.beacon.timer.erase("restart")
	var warnings = "\n".join(Graph.warnings(locked))
	check("no reachable resume" in warnings and "needs a reachable restart" in warnings, "Unusable controls reported")
	check("stages.trying is never set" in warnings, "Unusable retries cannot establish stages")
	var spent = w.duplicate(true)
	spent.items.piece = {"name":"Piece", "kind":"key"}
	spent.props.signal.kind = "pickup"
	spent.props.signal.item = "piece"
	spent.goals.beacon.steps[0].on = "collect"
	check("cannot restore this single-use target" in "\n".join(Graph.warnings(spent)), "Consumed steps warn before retry")
	check(cfg.seconds == 30 and cfg.pause == "hold" and cfg.resume == "continue", "English timer and controls")
	check(cfg.failure.quests.exposure == "late" and cfg.retry.flags.missed == false, "Outcome mappings")
	check("goals.beacon.timer.pause" in Graph.references(w, "props", "hold"), "Control dependency")
	check("goals.beacon.timer.failure.quests.exposure" in Graph.references(w, "quests", "exposure"), "Failure dependency")
	check("goals.beacon.timer.retry.quests.exposure" in Graph.references(w, "quests", "exposure"), "Restart dependency")
	for invalid in [null, [], {}, {"seconds":NAN}, {"seconds":0}, {"seconds":INF}, {"seconds":86401},
			{"seconds":1, "pause":"hold", "resume":"hold"}, {"seconds":4, "failure":{"xp":3}},
			{"seconds":4, "retry":{"items":{"cash":2}}}, {"seconds":1, "fail":"missing"},
			{"seconds":1, "failure":{"quests":{"exposure":"invisible"}}}, {"seconds":1, "foo":"bar"}]:
		var bad = w.duplicate(true)
		bad.goals.beacon.timer = invalid
		check(Graph.errors(bad).is_empty(), "Reject invalid timer " + str(invalid))
	for line in ["Pause Beacon at Unknown", "When Beacon fails give 1 xp", "Give Beacon a deadline of -1 seconds", "Set the deadline for Beacon to 1441 minutes"]:
		check(English.plan(line, w).has("ops"), "Keep " + line)
	for line in ["Start Visit at Switch"]:
		check(English.plan(line,w).has("ops"),"Keep "+line)
	for line in ["Give Nothing a deadline of 1 minute"]:
		check(English.plan(line, w).has("error"), "Reject " + line)
	var revised = edit(w, """Set the deadline for Beacon to 1.5 minutes.
Remove the fail control from Beacon.
Clear the failure effects for Beacon.
Clear the restart effects for Beacon.""")
	if not revised.is_empty():
		var timer = revised.goals.beacon.timer
		check(timer.seconds == 90 and not timer.has("failure") and not timer.has("retry") and not timer.has("fail"), "Scoped timer edits")
	var ordinary = edit(w, "Remove the deadline from Beacon.")
	if not ordinary.is_empty():
		var s = State.new()
		s.reset(ordinary)
		check(not s.data.has("timers") and not ordinary.goals.beacon.has("timer"), "Old worlds keep original shape")
		check(w.goals.beacon.timer == cfg, "Preview did not mutate source data")

func play(w: Dictionary) -> void:
	var s = State.new()
	s.reset(w)
	check(s.data.timers.beacon.phase == "waiting", "Explicit start gate")
	reload_state(s)
	use(s, ["signal"])
	Deadlines.advance(s, 120)
	check(s.data.goals.is_empty() and s.data.timers.beacon.remaining == 30, "Waiting blocks steps and time")
	use(s, ["switch", "signal"])
	var snapshot = s.data
	Deadlines.advance(s, 6.25)
	check(snapshot.timers.beacon.remaining == 30 and s.data.timers.beacon.remaining == 23.75, "Elapsed time preserves previous snapshots")
	reload_state(s)
	use(s, ["switch", "lift", "hold"])
	check(s.data.goals.beacon == 2 and s.data.flags.visited, "Independent route completed in second zone")
	Deadlines.advance(s, 180)
	use(s, ["lens"])
	check(s.data.timers.beacon.remaining == 23.75 and s.data.goals.beacon == 2 and not s.data.xp, "Suspension freezes steps and clock")
	reload_state(s)
	use(s, ["continue"])
	check(Deadlines.advance(s, 23.75).contains("Beacon"), "Exact expiry emits notification")
	check(s.data.timers.beacon.phase == "failed" and not s.data.goals.has("beacon"), "Progress clears at expiry")
	check(s.data.flags.missed and s.data.quests.exposure == "late" and s.data.flags.visited, "Optional failure leaves main route complete")
	reload_state(s)
	use(s, ["lens", "continue", "abort"])
	check(s.data.xp == 0 and s.data.quests.exposure == "late", "Failed attempts cannot complete")
	use(s, ["reset"])
	check(s.data.timers.beacon.remaining == 30 and not s.data.flags.missed and s.data.quests.exposure == "trying", "Explicit retry")
	Deadlines.advance(s, 2)
	use(s, ["reset"])
	check(s.data.timers.beacon.remaining == 28, "Cannot repeatedly refill an active clock")
	use(s, ["hold", "abort"])
	check(s.data.timers.beacon.phase == "failed" and s.data.flags.missed, "Manual failure can end a suspended trial")
	use(s, ["reset", "exit", "signal", "lift", "lens"])
	check(s.data.xp == 8 and s.data.quests.exposure == "aligned" and s.data.timers.beacon.phase == "complete", "Single successful payout")
	reload_state(s)
	use(s, ["abort", "reset", "exit", "switch", "signal", "lift", "lens"])
	Deadlines.advance(s, 600)
	check(s.data.xp == 8 and s.data.quests.exposure == "aligned" and not s.data.flags.missed, "No late or repeated payout after completion")

func edge_cases(w: Dictionary) -> void:
	var s = State.new()
	var plain = w.duplicate(true)
	plain.goals.beacon.timer = {"seconds":10}
	plain.goals.visit.timer = {"seconds":3}
	s.reset(plain)
	check(s.data.timers.visit.phase == "active" and s.data.timers.beacon.phase == "waiting", "Automatic starts")
	Deadlines.advance(s, NAN)
	Deadlines.advance(s, -2)
	check(s.data.timers.visit.remaining == 3, "Reject invalid time increments")
	Deadlines.advance(s, 2)
	use(s, ["signal"])
	check(s.data.timers.beacon.phase == "active" and s.data.timers.beacon.remaining == 10, "First matching step starts a chain")
	Deadlines.advance(s, 1)
	use(s, ["lift", "lens"])
	check(s.data.timers.visit.phase == "failed" and s.data.timers.beacon.phase == "complete", "Concurrent clocks are independent")
	for malformed in [{}, {"phase":"other", "remaining":1}, {"phase":"active","remaining":0},
			{"phase":"failed","remaining":1}, {"phase":"paused","remaining":NAN}, {"phase":"active","remaining":31},
			{"phase":"waiting","remaining":25}, {"phase":"complete","remaining":3}, {"phase":"failed","remaining":0,"extra":1}]:
		s.reset(w)
		s.data.timers.beacon = malformed
		check(not s._valid_data(s.data), "Reject inconsistent timer " + str(malformed))
	s.reset(w)
	s.data.goals.beacon = 1
	check(not s._valid_data(s.data), "Reject progress on a waiting goal")
	var collision = w.duplicate(true)
	collision.goals.visit.steps[0] = {"on":"interact", "target":"abort", "label":"Use Abort"}
	collision.goals.visit.effects = {"flags":{"missed":false}}
	s.reset(collision)
	use(s, ["switch", "signal", "lift"])
	var before = s.data.duplicate(true)
	check(s.interact("abort").contains("Conflicting") and s.data == before, "Conflicting manual outcomes roll back the entire event")
	collision.goals.visit.timer = {"seconds":30, "failure":{"flags":{"missed":false}}}
	s.reset(collision)
	use(s, ["switch"])
	var message = Deadlines.advance(s, 30)
	check(message.contains("Conflicting") and s.data.flags.is_empty() and s.data.quests.is_empty(), "Tied conflicting deadlines skip all writes")
	check(s.data.timers.beacon.phase == "failed" and s.data.timers.visit.phase == "failed", "Tied expiry still closes both clocks")
	collision.goals.visit.timer.seconds = 29
	s.reset(collision)
	use(s, ["switch"])
	Deadlines.advance(s, 31)
	check(s.data.flags.missed and s.data.quests.exposure == "late", "Long frames respect chronological order")

func puzzle() -> void:
	var w = edit(Store.blank(), """Disable combat, inventory, journal and progression.
Add a sphere called Bell at (1, 6).
Add a console called Replay at (-1, 6).
Add a goal called Echo: use Bell then use Bell.
Give it a time limit of 0.5 seconds.
Restart Echo by using Replay.
When Echo expires set silent true.
When Echo restarts set silent false.
When Echo is complete set ringing true.""")
	if w.is_empty(): return
	var s = State.new()
	s.reset(w)
	use(s, ["bell"])
	Deadlines.advance(s, 0.5)
	check(s.data.flags.silent and s.data.timers.echo.phase == "failed", "Puzzle timeout needs no adventure modules")
	use(s, ["replay", "bell", "bell"])
	check(not s.data.flags.silent and s.data.flags.ringing, "Puzzle recovery needs no quest stages")

func verify_routes(w: Dictionary) -> void:
	var report = Explorer.explore(w)
	check(report.actions.has_all(["exposure.late", "exposure.trying", "exposure.aligned", "goal.visit", "goal.beacon"]), "Search reaches both endings and recovery")
	var failed = report.actions.get("exposure.late", [])
	check({"kind":"wait", "id":"deadline"} in failed, "Search can deliberately wait until expiry")
	for stage in ["late", "trying", "aligned"]:
		var replay = Explorer.replay(w, report.actions.get("exposure." + stage, []))
		check(not replay.error and replay.data.quests.get("exposure") == stage, "Replay " + stage)

func controller(w: Dictionary) -> void:
	var scene = w.duplicate(true)
	scene.goals.erase("visit")
	scene.goals.beacon.timer.seconds = 0.1
	var file = FileAccess.open(slot + ".world", FileAccess.WRITE)
	file.store_string(Store.encode(scene))
	file.close()
	var game = Game.new()
	game._world_path = slot + ".world"
	game.save_prefix = slot + "_"
	root.add_child(game)
	await physics_frame
	await physics_frame
	check(game.hud.objective == "Start at Switch" and game._waypoint.get("id") == "switch", "HUD points to the start control")
	game.interact_id("switch")
	check(game.hud.objective == "Use Signal", "Ordinary object activation starts the live clock")
	game.open_panel("pause")
	for i in 10: await physics_frame
	check(game.state.data.timers.beacon.remaining == 0.1, "Controller freezes countdown in menus")
	game.open_panel("")
	for i in 10: await physics_frame
	check(game.state.data.timers.beacon.phase == "failed" and game.state.data.flags.get("missed", false), "Live physics expires a timer without world simulation")
	check(game.hud.objective == "Restart at Reset" and game._waypoint.get("id") == "lift", "HUD routes across zones to the recovery control")
	game.free()
	await process_frame

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	puzzle()
	var w = edit(Store.blank(), ROUTE)
	check(not w.is_empty(), "Compile the fixture")
	if not w.is_empty():
		authoring(w)
		play(w)
		edge_cases(w)
		verify_routes(w)
		await controller(w)
	for suffix in ["", ".bak", ".tmp", ".world"]:
		if FileAccess.file_exists(slot + suffix):
			DirAccess.remove_absolute(slot + suffix)
	print("Timed objectives • %d checks, %d failures" % [checks, failures])
	quit(1 if failures else 0)
