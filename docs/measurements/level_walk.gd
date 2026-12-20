extends SceneTree
## Build from English, or drive one exported pack through the player's normal input.
## Tides uses the game's F5/F9 slot. Use a private, fresh save directory for each run.
var game
var ticks = 0
var meters = 0.0
var previous:Vector3
var zone = ""
var tracking = false
var restoring = false
var report = {"checks":0, "errors":[], "events":{}, "trace":[]}

func _initialize():
	run.call_deferred()

func check(ok:bool, reason:String) -> bool:
	report.checks += 1
	if not ok: report.errors.append(reason)
	return ok

func run():
	var args = OS.get_cmdline_user_args()
	if "--build" in args:
		if check(args.size() == 2 and args[0] == "--build" and args[1].is_absolute_path() and DirAccess.dir_exists_absolute(args[1]), "Supply --build and an absolute path to an empty directory."):
			report.builds = {}
			for title in ["Tides", "Kiln"]:
				if not build(args[1], title): break
	else:
		await play()
	if is_instance_valid(game): game.free()
	report.passed = report.errors.is_empty() and (report.has("builds") or report.events.has("complete"))
	print("LEVEL_WALK ", JSON.stringify(report))
	quit(int(not report.passed))

func build(folder:String, title:String) -> bool:
	# Packed games exclude authoring scripts. Load only on the editor side.
	var English = load("res://addons/grove/english.gd")
	var Store = load("res://addons/grove/workspace.gd")
	var Pack = load("res://addons/grove/pack.gd")
	var path = "res://examples/levels/%s.txt" % title.to_lower()
	var json = folder.path_join(title + ".json")
	var pack = folder.path_join(title + ".pck")
	if not check(not FileAccess.file_exists(json) and not FileAccess.file_exists(pack) and not DirAccess.dir_exists_absolute(json + ".parts"), "Choose a new folder before building " + title): return false
	var w = Store.blank()
	var plan = English.plan(FileAccess.get_file_as_string(path), w, {})
	if not check(not plan.has("error"), plan.get("error", "")): return false
	var done = Store.apply(w, plan)
	if not check(done.has("world"), done.get("error", "")): return false
	var err = Store.export_world(done.world, json)
	if not check(err == "", err): return false
	var read = Store.read_world(json)
	if not check(read.has("world"), read.get("error", "Reopen " + title)): return false
	if not check(read.world == Store.parse(Store.encode(done.world)) and read.world.title == title, "Round trip " + title): return false
	err = Pack.build(read.world, pack)
	if not check(err == "", err): return false
	report.builds[title] = {"props":read.world.props.size(), "ops":plan.ops.size(), "source":FileAccess.get_sha256(path), "json":FileAccess.get_sha256(json), "pack":FileAccess.get_sha256(pack)}
	return true

func xyz(p:Vector3) -> Array:
	return [snappedf(p.x, 0.001), snappedf(p.y, 0.001), snappedf(p.z, 0.001)]

func mark(label:String):
	var d = game.state.data
	var record = {"tick":ticks, "draw":Engine.get_frames_drawn(), "zone":d.zone, "xyz":xyz(game.player.position), "yaw":snappedf(d.yaw, 0.001), "floor":game.player.is_on_floor(), "target":game.target_id, "flags":d.flags.duplicate(), "goals":d.goals.duplicate()}
	if d.has("timers"): record.timers = d.timers.duplicate(true)
	report.events[label] = record
	print("MARK ", label, " ", record)

func key(code:Key, down:bool):
	var e = InputEventKey.new()
	e.keycode = code
	e.physical_keycode = code
	e.pressed = down
	Input.parse_input_event(e)
	Input.flush_buffered_events()
	report.keys.append([ticks, OS.get_keycode_string(code), down])

func wait(n:int):
	for i in n:
		await physics_frame
		ticks += 1
		if not tracking: continue
		var p:Vector3 = game.player.position
		var current:String = game.state.data.zone
		if not game.player.is_on_floor(): report.airborne_ticks += 1
		if ticks % 6 == 0: report.trace.append([ticks, Engine.get_frames_drawn(), current] + xyz(p))
		if current == zone and not restoring:
			meters += p.distance_to(previous)
			report.largest_height_step_m = maxf(report.largest_height_step_m, absf(p.y - previous.y))
		previous = p
		zone = current
		restoring = false

func hold(code:Key, frames:int, settle:int = 0):
	key(code, true)
	await wait(frames)
	key(code, false)
	await wait(settle)

# Stop by observing a coordinate. Grade changes speed, so avoid assuming a
# particular number of ticks on an incline. Only ordinary movement keys steer.
func walk(axis:int, destination:float) -> bool:
	var direction = signf(destination - game.player.position[axis])
	key(KEY_W, true)
	for i in 480:
		if (destination - game.player.position[axis]) * direction < 0.19: break
		await wait(1)
	key(KEY_W, false)
	await wait(10)
	return check(absf(game.player.position[axis] - destination) < 0.13, "Walk to %s %.2f, stopped at %s" % [["X", "Y", "Z"][axis], destination, game.player.position])

func near_point(label:String, where:Vector3) -> bool:
	mark(label)
	return check(game.player.position.distance_to(where) < 0.25 and absf(game.player.position.y - where.y) < 0.03 and game.player.is_on_floor(), "%s expected %s, got %s" % [label, where, game.player.position])

func use(id:String) -> bool:
	if not check(game.target_id == id, "Expected %s, facing %s at %s" % [id, game.target_id, game.player.position]): return false
	await hold(KEY_E, 3, 9)
	return check(game._active and not game.partition_error and game.panel == "", "Use " + id + " in play")

func tides():
	var s = game.state
	for suffix in ["", ".tmp", ".bak"]:
		if not check(not FileAccess.file_exists(game.SLOT + suffix), "Use a fresh, private user directory for this F5/F9 replay."): return
	if not check(not s.world.components.moon.has("tests"), "Editor tests absent from pack"): return
	if not await walk(Vector3.AXIS_Z, 0): return
	if not near_point("under", Vector3.ZERO): return
	await wait(12)
	if not await walk(Vector3.AXIS_Z, -10): return
	mark("turn")
	await hold(KEY_RIGHT, 47, 5)
	await hold(KEY_PAGEUP, 10, 16)
	mark("stair")
	if not await walk(Vector3.AXIS_X, 10): return
	if not near_point("top", Vector3(10, 4, -10)): return
	await hold(KEY_PAGEDOWN, 19, 3)
	await hold(KEY_RIGHT, 47, 10)
	mark("promenade")
	if not await walk(Vector3.AXIS_Z, -0.14): return
	await hold(KEY_RIGHT, 47, 15)
	mark("crossing")
	if not await walk(Vector3.AXIS_X, 0): return
	if not near_point("over", Vector3(0, 4, 0)): return
	await hold(KEY_F5, 3, 46)
	if not check(FileAccess.file_exists(game.SLOT), "F5 writes bridge save"): return
	if not await walk(Vector3.AXIS_X, -11.05): return
	if not near_point("inside", Vector3(-11.05, 4, 0)): return
	await wait(32)
	if not await use("pearl"): return
	await wait(77)
	mark("tide")
	check(s.data.flags.get("hightide", false) and s.data.goals.values() == [1], "Pearl sets the flag and completes the objective")
	for id in ["pearl", "ebb", "flow"]:
		check(s.data.components[id].values.high > 0.99 and game.props[id].get_meta("grove_component_material").last.high > 0.99, "Live material changes on " + id)
	restoring = true
	await hold(KEY_F9, 3, 12)
	if not near_point("restored", Vector3(0, 4, 0)): return
	check(s.data.goals.is_empty() and not s.data.flags.get("hightide", false) and s.data.components.pearl.uses == 0, "F9 rolls back the objective and component state")
	check(absf(report.events.restored.yaw - report.events.over.yaw) < 0.001, "Restore heading")
	await wait(63)
	mark("complete")

func kiln():
	var s = game.state
	await hold(KEY_PAGEUP, 6, 0)
	if not await walk(Vector3.AXIS_Z, -1.35): return
	await hold(KEY_PAGEDOWN, 13, 25)
	if not near_point("gate", Vector3(0, 4, -1.35)): return
	check(s.data.timers.quench.phase == "waiting", "No countdown on the first ramp")
	if not await use("forge"): return
	if not near_point("arrived", Vector3(0, 4, 9)): return
	if not check(s.data.zone == "foundry" and s.data.timers.quench.phase == "active", "Enter Foundry and start the clock"): return
	await hold(KEY_PAGEDOWN, 17, 20)
	if not await walk(Vector3.AXIS_Z, -4.3): return
	if not near_point("low", Vector3(0, 0, -4.3)): return
	await hold(KEY_PAGEUP, 11, 0)
	if not await walk(Vector3.AXIS_Z, -6.1): return
	mark("furnace")
	await wait(22)
	if not await use("furnace"): return
	mark("quench")
	check(s.data.timers.quench.phase == "complete" and s.data.flags.get("quenched", false) and s.data.goals.quench == 2, "Quench before expiry")
	await wait(85)
	mark("complete")

func play():
	if not check(str(ProjectSettings.get_setting("application/config/custom_user_dir_name", "")).begins_with("GroveGames/"), "Launch with --main-pack."): return
	game = load("res://main.tscn").instantiate()
	root.add_child(game)
	await wait(12)
	if not check(game._active and Engine.physics_ticks_per_second == 60, "60 Hz player startup"): return
	previous = game.player.position
	zone = game.state.data.zone
	tracking = true
	report.merge({"title":game.state.world.title, "airborne_ticks":0, "largest_height_step_m":0.0, "keys":[]})
	mark("start")
	await wait(45)
	match report.title:
		"Tides": await tides()
		"Kiln": await kiln()
		_: check(false, "Use the Tides or Kiln pack.")
	report.ticks = ticks
	report.draws = Engine.get_frames_drawn()
	report.meters = snappedf(meters, 0.001)
	report.largest_height_step_m = snappedf(report.largest_height_step_m, 0.0001)
	report.pages = game.partition_stats()
	check(report.airborne_ticks == 0, "Continuous floor contact")
	check(report.largest_height_step_m < 0.08, "Continuous vertical motion")
	check(report.pages.enabled and report.pages.peak <= report.pages.capacity and not game.partition_error, "Bounded resident page count")
	check(game.panel == "" and game.state.component_error == "", "Uninterrupted play")
