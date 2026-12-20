extends SceneTree
## Run only on the exported pack using an isolated user data directory.
## After -- supply an absolute report filename and optionally --photos.
## Movement and save/reload go through ordinary keyboard input.
const SAVE = "user://grove_slot.json"
const MANIFEST = "res://world/game.json"
var game
var output := ""
var capture := false
var isolated := false
var started = Time.get_ticks_usec()
var playing := 0
var last_position: Vector3
var last_cell: Vector2i
var previous_frame := -1
var stamp := 0
var changed := false
var seen := {}
var skipped_restore := false
var intervals := []
var seams := []
var phase := "north"
var distance := 0.0
var report = {"checks":0,"errors":[],"events":{},"trace":[],"photos":[],"ticks":0,
	"support":{"airborne_ticks":0,"lower_ticks":0,"upper_ticks":0,"max_vertical_delta_m":0.0,"max_step_m":0.0,"max_drift_m":0.0},
	"stream":{"cell_changes":0,"peak_mounted":0,"peak_mounts":0,"peak_pending":0,"peak_residents":0,"sessions":[]},
	"actor":{"id":"ari","remounted":false},"timings":{}}

func _initialize():
	_run.call_deferred()

func check(ok: bool, issue: String) -> bool:
	report.checks += 1
	if not ok:
		report.errors.append(issue)
		printerr(issue)
	return ok

func key(code: Key, down: bool):
	var e = InputEventKey.new()
	e.keycode = code
	e.physical_keycode = code
	e.pressed = down
	Input.parse_input_event(e)
	Input.flush_buffered_events()

func quantiles(samples: Array) -> Dictionary:
	var n = samples.size()
	if not n:return {"count":0}
	var ordered = samples.duplicate()
	ordered.sort()
	var row = {"count":n,"max":ordered[-1]}
	for p in [50,95,99]:
		row["p%d"%p] = ordered[ceili(p*n*0.01)-1]
	return row

func sample() -> Dictionary:
	var p = game.player.position
	var s = game.stream_stats()
	return {"tick":report.ticks,"phase":phase,"x":snappedf(p.x,0.001),"y":snappedf(p.y,0.001),"z":snappedf(p.z,0.001),
		"cell_x":s.cell_x,"cell_z":s.cell_z,"mounted":s.mounted,"residents":game.actors.size(),"draw":Engine.get_frames_drawn()}

func photo(name: String, label: String):
	var row = sample()
	row.event = name
	row.file = "%02d-%s.webp" % [report.photos.size(),name]
	row.label = label
	var im = root.get_texture().get_image()
	if check(im != null and not im.is_empty(),"Missing image at "+name):
		if check(im.save_webp(output.get_base_dir().path_join(row.file),false,0.92)==OK,"Cannot write "+row.file):
			report.photos.append(row)

func mark(name: String, label: String):
	report.events[name] = sample()
	if capture:
		RenderingServer.frame_post_draw.connect(photo.bind(name,label),CONNECT_ONE_SHOT)
	print(name," · ",report.ticks," ticks · ",game.player.position," · ",snappedf(distance,0.1)," m")

func observe():
	# An interval is one process frame, even if it includes six physics
	# updates. Attribute each crossing to the frame in which the stream shifted.
	var frame = Engine.get_process_frames()
	if previous_frame != frame:
		var now = Time.get_ticks_usec()
		if previous_frame >= 0:
			var elapsed = (now-stamp)*0.001
			intervals.append(elapsed)
			if changed:seams.append(elapsed)
		previous_frame = frame
		stamp = now
		changed = false
	report.ticks += 1
	var at: Vector3 = game.player.position
	var path = report.support
	var step = at.distance_to(last_position)
	if skipped_restore and step > 4:
		report.restore_jump_m = step
		skipped_restore = false
	else:
		distance += step
		path.max_step_m = maxf(path.max_step_m,step)
		path.max_vertical_delta_m = maxf(path.max_vertical_delta_m,absf(at.y-last_position.y))
	last_position = at
	var expected = clampf((72-absf(at.z))*0.5,0,4) if phase=="north" else 0.0
	path.max_drift_m = maxf(path.max_drift_m,absf(at.y-expected))
	if not game.player.is_on_floor():path.airborne_ticks += 1
	if absf(at.y-4)<0.05:path.upper_ticks += 1
	if absf(at.y)<0.05:path.lower_ticks += 1
	var s = game.stream_stats()
	var cell = Vector2i(s.cell_x,s.cell_z)
	seen[cell]=true
	if last_cell != cell:
		changed = true
		report.stream.cell_changes += 1
		last_cell = cell
	report.stream.peak_mounted = maxi(report.stream.peak_mounted,s.mounted)
	report.stream.peak_mounts = maxi(report.stream.peak_mounts,s.peak_mounts)
	report.stream.peak_pending = maxi(report.stream.peak_pending,s.pending)
	report.stream.peak_residents = maxi(report.stream.peak_residents,game.actors.size())
	if report.ticks % 60 == 0:report.trace.append(sample())

func wait(n: int):
	for i in n:
		await physics_frame
		observe()

func press(code: Key, ticks: int):
	key(code,true)
	await wait(ticks)
	key(code,false)

func aim(side: int, tilt: int):
	var horizontal = KEY_LEFT if side>0 else KEY_RIGHT
	var vertical = KEY_PAGEUP if tilt>0 else KEY_PAGEDOWN
	if side:key(horizontal,true)
	if tilt:key(vertical,true)
	for i in maxi(absi(side),absi(tilt)):
		await wait(1)
		if i+1==absi(side):key(horizontal,false)
		if i+1==absi(tilt):key(vertical,false)
	await wait(8)

func walk(code: Key, destination: float, height: float) -> bool:
	var axis := 0 if code in [KEY_A,KEY_D] else 2
	var from: float = game.player.position[axis]
	var direction = signf(destination-from)
	var look = 0
	key(code,true)
	for i in 120+ceili(absf(destination-from)*24):
		await wait(1)
		if look:
			key(look,false)
			look = 0
		if not game._active or (destination-game.player.position[axis])*direction <= 0.18:break
		# Keyboard look advances in 1/30 rad increments. Correct the small
		# residual heading error on the southbound leg with one-tick turns.
		if phase=="south" and axis==2:
			if game.player.position.x > 4.06 and game._heading < 0:look = KEY_RIGHT
			elif game.player.position.x < 3.94 and game._heading > 0:look = KEY_LEFT
			if look:key(look,true)
	key(code,false)
	await wait(12)
	var pos = game.player.position
	return check(game._active and game.panel=="" and not game.partition_error and absf(pos[axis]-destination)<0.15 and absf(pos.y-height)<0.11 and game.player.is_on_floor(),
		"%s to %.2f at %.2f m stopped at %s · %s" % [OS.get_keycode_string(code),destination,height,pos,game.partition_error])

func save_and_return() -> bool:
	var saved = game.player.position
	var previous_region = game.region.get_instance_id()
	var started_save = Time.get_ticks_usec()
	await press(KEY_F5,1)
	report.timings.f5_to_next_tick_ms = (Time.get_ticks_usec()-started_save)*0.001
	await wait(10)
	if not check(FileAccess.file_exists(SAVE),"F5 did not write the save."):return false
	mark("saved","Quicksave on the north span")
	if not await walk(KEY_W,-7,4):return false
	report.stream.sessions.append(game.stream_stats())
	var started_load = Time.get_ticks_usec()
	skipped_restore = true
	await press(KEY_F9,1)
	report.timings.f9_to_next_tick_ms = (Time.get_ticks_usec()-started_load)*0.001
	await wait(18)
	if not check(game.region.get_instance_id()!=previous_region and not skipped_restore and saved.distance_to(game.player.position)<0.07 and game.player.is_on_floor(),
		"F9 must rebuild the region and restore the upper floor."):return false
	mark("restored","Back on the upper walkway after reloading")
	return true

func actor() -> Array:
	return game.state.data.sim.actors.ari.pos.duplicate()

func traverse() -> bool:
	mark("start","South stair from street level")
	await wait(18)
	if not await walk(KEY_W,68,2):return false
	mark("ascent","Halfway up the stair")
	if not await walk(KEY_W,60,4):return false
	await press(KEY_D,55)
	await wait(10)
	report.rail_x = game.player.position.x
	if not check(report.rail_x>5.4 and report.rail_x<5.88 and absf(game.player.position.y-4)<0.04,"Rail failed to stop lateral movement."):return false
	await aim(-28,-13)
	mark("terraces","Looking across the first span from the east rail")
	await aim(28,13)
	if not await walk(KEY_A,4,4):return false
	if not await walk(KEY_W,52,4):return false
	await aim(24,-4)
	mark("studio","The first salon above a walkable tunnel")
	await aim(-24,4)
	if not await walk(KEY_W,44,4):return false
	if not check(game.actors.has("ari"),"Resident missing below the bridge."):return false
	var first = game.actors.ari.get_instance_id()
	report.actor.first = actor()
	mark("over","Ari patrols below the footbridge")
	if not await walk(KEY_W,36,4):return false
	await aim(41,-9)
	mark("sun","First terrace facing the west blocks")
	await aim(-41,9)
	for row in [[29,"gallery","Approach to the second salon"],[20,"inside","Inside the gallery"],[12,"horizon","Crossing above the central arcade"]]:
		if not await walk(KEY_W,row[0],4):return false
		mark(row[1],row[2])
	if not await walk(KEY_W,-1,4):return false
	if not check(not game.actors.has("ari") and not is_instance_id_valid(first),"Resident was not evicted."):return false
	report.actor.evicted = actor()
	if not await save_and_return():return false
	for row in [[-12,"lodge","Timber salon"],[-28,"tower","A view down the viaduct"],[-44,"workshop","Inside the last salon"],[-60,"far","North end of the viaduct"]]:
		if not await walk(KEY_W,row[0],4):return false
		mark(row[1],row[2])
	if not await walk(KEY_W,-68,2):return false
	await aim(0,-15)
	mark("ramp","Descending to grade on the north ramp")
	await aim(0,15)
	if not await walk(KEY_W,-76,0):return false
	phase = "detour"
	if not await walk(KEY_D,9,0):return false
	await aim(-94,0)
	mark("street","Turning back toward the low route")
	if not await walk(KEY_W,-60,0):return false
	await aim(-33,7)
	mark("side","The underside of the northern bridge")
	await aim(33,-7)
	if not await walk(KEY_D,4,0):return false
	phase = "south"
	mark("beneath","Returning under the viaduct")
	for row in [[-52,"entrance","The workshop passage"],[-44,"under","Four metres below the workshop"],[-28,"arcade","Street-level arcade"],[-12,"arches","Under the lodge"],[0,"crossing","At the central seam"],[20,"passage","Below the gallery"],[36,"atrium","First terrace at street level"]]:
		if not await walk(KEY_W,row[0],0):return false
		mark(row[1],row[2])
	if not await walk(KEY_W,44,0):return false
	var a = report.actor
	a.returned = actor()
	a.remounted = game.actors.has("ari") and game.actors.ari.get_instance_id()!=first
	if not check(a.remounted and a.evicted != a.returned and absf(game.actors.ari.position.y)<0.06,"Ground patrol did not return."):return false
	await aim(46,-4)
	mark("revisit","Meet Ari below the same footbridge")
	await aim(-46,4)
	if not await walk(KEY_W,52,0):return false
	mark("tunnel","Street passage directly beneath the studio")
	if not await walk(KEY_W,60,0):return false
	mark("end","Back at the south stair")
	await wait(18)
	var top = report.events.studio
	var below = report.events.tunnel
	var diff = Vector2(top.x,top.z).distance_to(Vector2(below.x,below.z))
	return check(diff<0.16 and absf(top.y-below.y-4)<0.05,"Same horizontal position with four metres of vertical separation.")

func _run():
	var args = OS.get_cmdline_user_args()
	if args.is_empty() or not args[0].is_absolute_path() or not ProjectSettings.get_setting("application/config/custom_user_dir_name","").begins_with("GroveGames/"):
		push_error("Run the exported High-Line.pck with -- /absolute/report.json [--photos].")
		quit(1)
		return
	output = args[0]
	capture = args.has("--photos")
	if capture and DisplayServer.get_name()=="headless":
		push_error("Photos require a display.")
		quit(1)
		return
	for suffix in ["",".bak",".tmp"]:
		if FileAccess.file_exists(SAVE+suffix):
			push_error("Run with an isolated user data folder. A slot already exists.")
			quit(1)
			return
	game = load("res://main.tscn").instantiate()
	root.add_child(game)
	for i in 12:await physics_frame
	if not check(game._active and game.state.world.title=="High Line" and game.stream and game.partition_stats().enabled and Engine.physics_ticks_per_second==60,"Launch the High Line pack at 60 physics ticks per second."):
		quit(1)
		return
	isolated = true
	var w = game.state.world
	var levels = 0
	for p in w.props.values():
		if p.kind=="level":levels += 1
	report.world = {"props":w.props.size(),"levels":levels,"residents":w.actors.size(),"pages":game.partition_stats().pages,
		"manifest_hash":FileAccess.get_sha256(MANIFEST),"partition":w.partition,"streaming":w.simulation.streaming}
	report.engine = Engine.get_version_info().string
	report.renderer = RenderingServer.get_video_adapter_name() if DisplayServer.get_name()!="headless" else "headless"
	report.resolution = [root.size.x,root.size.y]
	playing = Time.get_ticks_usec()
	report.timings.boot_ms = (playing-started)*0.001
	last_position = game.player.position
	var s = game.stream_stats()
	last_cell = Vector2i(s.cell_x,s.cell_z)
	report.trace.append(sample())
	if check(levels==2329 and w.props.size()==8481 and w.actors.size()==80,"Unexpected district size."):
		await traverse()
	finish()

func finish():
	report.timings.wall_ms = (Time.get_ticks_usec()-playing)*0.001
	report.timings.interval_ms = quantiles(intervals)
	report.timings.cell_transition_ms = quantiles(seams)
	report.pages = game.partition_stats()
	report.stream.sessions.append(game.stream_stats())
	report.stream.distinct_cells = seen.size()
	report.draws = Engine.get_frames_drawn()
	report.memory = {"godot_static_peak":OS.get_static_memory_peak_usage(),"godot_static_end":OS.get_static_memory_usage()}
	report.meters = snappedf(distance,0.001)
	var path = report.support
	check(path.airborne_ticks==0 and path.max_drift_m<0.09 and path.max_step_m<0.09,"Unexpected loss of contact, floor height or movement discontinuity.")
	check(report.stream.peak_mounts<=8 and report.pages.peak<=12 and not report.pages.error,"Streaming budget or page errors.")
	check(report.stream.cell_changes>=38 and report.stream.distinct_cells>=23 and distance>300,"Route incomplete.")
	check(not capture or report.photos.size()==report.events.size(),"Missing captures.")
	report.passed = report.errors.is_empty() and report.events.has("end")
	game.free()
	if isolated and FileAccess.file_exists(SAVE):DirAccess.remove_absolute(SAVE)
	var f = FileAccess.open(output,FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify(report,"  ")+"\n")
		f.close()
	else:
		push_error("Cannot write "+output)
		quit(1)
		return
	print("DISTRICT · ",report.passed," · ",report.meters," m · ",report.checks," checks · ",report.timings.wall_ms," ms")
	quit(int(not report.passed))
