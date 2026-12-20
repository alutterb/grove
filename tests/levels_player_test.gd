extends SceneTree
## Drive the ordinary controller with real input. Persist and reload while
## collision, disk page eviction and component ticks are all in use.
const Game = preload("res://runtime/game.gd")
const State = preload("res://runtime/state.gd")
const Store = preload("res://addons/grove/workspace.gd")
const Parts = preload("res://runtime/partitions.gd")
const Migration = preload("res://runtime/migration.gd")
const Forge = preload("res://runtime/forge.gd")
var folder = "user://levels-%d-%d" % [OS.get_process_id(), Time.get_ticks_usec()]
var path = folder + "/game.json"
var slot = folder + "/save.json"
var checks = 0
var failures = 0
var walking = 0
var distance = 0.0

func _initialize():
	call_deferred("_run")

func check(ok: bool, label: String) -> bool:
	checks += 1
	if not ok:
		failures += 1
		push_error("Player #%d · %s" % [checks, label])
	return ok

func _wait(count: int):
	for i in count: await physics_frame

func _key(code: int, pressed: bool):
	var event = InputEventKey.new()
	event.keycode = code
	event.physical_keycode = code
	event.pressed = pressed
	Input.parse_input_event(event)
	Input.flush_buffered_events()

func _level(shape: String, z: float, y: float, depth: float, yaw: float = 0) -> Dictionary:
	return {"name":shape.capitalize(), "zone":"main", "kind":"level", "pos":[0,z],
		"elevation":y, "yaw":yaw, "level":{"shape":shape,"rise":4,"width":6,"depth":depth}}

func _course() -> Dictionary:
	var w = Store.blank()
	w.spawn = [0,30]
	w.zones.main.terrain = {"biome":"meadow","slope":5}
	w.partition = {"size":8,"cache":1,"prefetch":0}
	w.simulation = {"streaming":{"enabled":true,"radius":1,"size":8,"prefetch":2,"budget":2,"extent":64}}
	w.props.steps = _level("stairs",24,0,8)
	w.props.span = _level("bridge",4,4,32)
	w.props.room = _level("room",-16,4,8)
	w.props.ramp = _level("ramp",-24,0,8,180)
	w.props.upper = {"name":"Upper","zone":"main","pos":[1.6,-16],"kind":"box","elevation":4,
		"text":"The upper bell.","mesh":Forge.recipe("bell"),"lod":{"near":4,"far":9}}
	w.props.lower = {"name":"Lower","zone":"main","pos":[1.6,-16],"kind":"box","text":"The lower bell."}
	w.actors.listener = {"name":"Listener","zone":"main","pos":[-1.6,-16],"dialogue":"reply"}
	w.dialogue.reply = {"text":"I hear it.","choices":[]}
	w.components = {"rangefinder":{"state":{"meters":0},"tick":{"meters":"distance"}}}
	w.bindings = {"upper":{"component":"rangefinder"},"lower":{"component":"rangefinder"}}
	return w

func _walk(g, z: float, expected: float):
	var sign_z = signf(z - g.player.position.z)
	var key = KEY_UP if sign_z < 0 else KEY_DOWN
	var start = g.player.position.z
	var before: Vector3 = g.player.position
	var max_step = 0.0
	var max_drift = 0.0
	var on_surface = true
	var valid = true
	_key(key,true)
	for i in 1000:
		await physics_frame
		walking += 1
		var pos = g.player.position
		var dy = clampf((28.0 - absf(pos.z)) * 0.5, 0, 4)
		max_drift = maxf(max_drift,absf(pos.y - dy))
		max_step = maxf(max_step,pos.distance_to(before))
		before = pos
		if not g.player.is_on_floor() and on_surface: print("Lost floor at ",pos," angle ",rad_to_deg(g.player.floor_max_angle)," vel ",g.player.velocity)
		on_surface = on_surface and g.player.is_on_floor()
		valid = valid and g.state._valid_data(g.state.data) and is_equal_approx(g.state.data.elevation,pos.y)
		if (z-pos.z)*sign_z <= 0.15 or not g._active: break
	_key(key,false)
	await _wait(12)
	var at = g.player.position
	distance += absf(at.z - start)
	check(g._active and g.partition_error == "", "Course stays live")
	check(absf(at.z - z) < 0.17 and absf(at.x) < 0.06, "Reach z=%.2f, got %s" % [z,at])
	check(absf(at.y - expected) < 0.12 and max_drift < 0.13, "Contact along the entire route · %.4f m" % max_drift)
	check(on_surface and max_step < 0.095,"Unbroken grounded walk · maximum step %.4f m" % max_step)
	check(valid,"Every walking frame has a restorable height")
	check(g.quicksave(slot) == "", "Snapshot walking surface at " + str(z))

func _room(g):
	if not check(g.props.has("upper") and g.props.has("lower") and g.actors.has("listener"),"Room loaded"): return
	var p = g.props.upper
	check(p.has_meta("grove_lod") and p.position.y == 4 and g.props.lower.position.y == 0,"Correct levels on hydrated LOD and ordinary props")
	var bound = g.state.data.components
	check(absf(bound.upper.values.meters-1.6) < 0.1 and bound.lower.values.meters > 4.2,"Three-dimensional component proximity across floors")
	for obj in [g.props.lower,g.actors.listener]:
		check(obj.position.distance_to(g.player.position) < Game.REACH,"Close enough for a use without occlusion")
		check(not g._sight(g.camera.global_position,obj.global_position+Vector3.UP,obj),"Solid floor blocks sight")
	g.interact_id("listener","actors")
	g.interact_id("lower","props")
	check(g.panel == "" and g.state.data.talk == "" and g.state.data.components.lower.uses == 0,"Floor blocks talk and use")
	g.interact_id("upper","props")
	check(g.panel == "note" and g._log_entry == "The upper bell.","Use on same floor")
	g.open_panel("")

func _traverse():
	var w = _course()
	var error = Store.export_world(w,path)
	if not check(error == "", "Publish course · " + error): return
	var g = Game.new()
	g._world_path = path
	root.add_child(g)
	await _wait(12)
	if not check(g._active and g.stream != null and g.partition_stats().enabled,"Boot ordinary streamed player"):
		g.free()
		return
	check(not g.props.has("upper") and g.state.world.props.upper.elevation == 4,"Compact routing retains elevation")
	for waypoint in [[24,2],[15,4],[0,4],[-16,4],[-24,2],[-30,0],[-16,4],[15,4],[30,0]]:
		await _walk(g,waypoint[0],waypoint[1])
		if absf(g.player.position.z - waypoint[0]) > 0.3: break
		if waypoint[0] == -16: _room(g)
		if waypoint[0] in [24,0,-24]:
			var prev = g.player.position
			check(g.quickload(slot) == "" and prev.distance_to(g.player.position) < 0.002, "Restore exact body altitude on a slope or span")
			await _wait(12)
			check(g.player.is_on_floor() and g.player.position.distance_to(prev) < 0.06,"Standing after restore")
	check(is_equal_approx(g.player.floor_max_angle,deg_to_rad(5)),"Original terrain slope cap outside climb")
	check(not g.props.has("upper") and g.partition_stats().evictions > 2 and g.partition_stats().peak == 1,"Evict distant visual payloads")
	check(g.state.data.components.upper.uses == 2,"Uses persist through eviction and return")
	# Same XZ as the suspended room, on the ground this time.
	g.state.data.pos = [0,-16]
	g.state.data.elevation = 0
	g.rebuild_zone()
	await _wait(8)
	g.interact_id("listener","actors")
	check(g.panel == "dialogue" and g.state.data.talk == "reply","Ground-level conversation succeeds below the room")
	g.open_panel("")
	g.interact_id("upper","props")
	check(g.panel == "" and g.state.data.components.upper.uses == 2,"Floor also blocks reach from below")
	g.interact_id("lower","props")
	check(g.panel == "note" and g._log_entry == "The lower bell.","Use below the same room")
	g.free()
	await _wait(3)

func _portals() -> Dictionary:
	var w = Store.blank()
	w.spawn = [0,2]
	w.spawn_elevation = 4
	w.saves = {"slots":["Landing"], "autosaves":2, "travel":true}
	w.zones.yard = {"name":"Yard","style":"empty"}
	w.props.hall = _level("tunnel",0,4,10)
	w.props.high = {"kind":"portal","pos":[0,0],"zone":"main","name":"High","elevation":4,"to":"yard","arrival":[0,2]}
	w.props.low = {"kind":"portal","pos":[0,0],"zone":"main","name":"Low","to":"yard","arrival":[1,2]}
	w.props.return_gate = {"kind":"portal","pos":[0,0],"zone":"yard","name":"Return","to":"main","arrival":[0,2],"arrival_elevation":8}
	return w

func _gate_test():
	var w = _portals()
	var error = Store.export_world(w,path)
	if not check(not error,"Publish stacked gates · "+error): return
	var g = Game.new()
	g._world_path = path
	g.save_prefix = folder + "/gate-"
	root.add_child(g)
	await _wait(8)
	if not check(g._active and g.props.has("high"),"Stacked gate project boots"):
		g.free()
		return
	check(g.player.is_on_floor() and absf(g.player.position.y - 4) < 0.04,"Spawn inside tunnel")
	check(g.target_id == "high" and g.props.high.position.y == 4,"Select upper of two gates sharing coordinates")
	g.interact_id("low","props")
	check(g.state.data.zone == "main","Cannot travel through floor")
	check(g.quicksave(slot) == "" and "4.0 m" in g.state.inspect_save(slot).summary,"Save preview includes altitude")
	g.interact_id("high","props")
	await _wait(6)
	check(g.state.data.zone == "yard" and not g.state.data.has("elevation"),"Leave for a ground-only zone")
	check(absf(g.player.position.y) < 0.02,"No inherited height after travel")
	g.interact_id("return_gate","props")
	await _wait(6)
	check(g.state.data.zone == "main" and absf(g.player.position.y - 8) < 0.03,"Portal arrives on roof above spawn")
	var rows = g.saves.rows(g.state)
	check(rows[1].valid and "8.0 m" in rows[1].summary and rows[2].valid and "Yard" in rows[2].summary,"Travel autosaves target levels")
	check(g.quickload(slot) == "" and absf(g.player.position.y - 4) < 0.02,"Return to tunnel via quickload")
	await _wait(6)
	check(g.quickload(rows[1].path) == "" and absf(g.player.position.y - 8) < 0.02,"Return to roof via autosave")
	await _wait(6)
	_key(KEY_DOWN,true)
	for i in 100:
		await physics_frame
		if g.player.position.y < 7.4: break
	_key(KEY_DOWN,false)
	var mid = g.player.position
	check(mid.y < 7.4 and mid.y > 6 and not g.player.is_on_floor(),"Walk off roof into air")
	check(g.quicksave(slot) == "","Save while falling")
	await _wait(98)
	check(g.player.is_on_floor() and absf(g.player.position.y) < 0.04,"Gravity returns player to ground")
	check(g.quickload(slot) == "" and g.player.position.distance_to(mid) < 0.005,"Load at actual fall height")
	await _wait(98)
	check(g.player.is_on_floor() and absf(g.player.position.y) < 0.04,"Restored fall eventually touches ground")
	g.free()
	await _wait(2)

func _persistence():
	var w = _portals()
	var state = State.new()
	state.reset(w)
	var first = state.data.duplicate(true)
	check(first.elevation == 4 and state.save_game(slot) == "","Start and save inside an elevated tunnel")
	for y in [null,"4",true,NAN,INF,-2,3.91,2.5,7.95,600]:
		var tampered = first.duplicate(true)
		tampered.elevation = y
		check(not state._valid_data(tampered),"Reject malformed, buried, or intersecting height "+str(y))
	var absent = first.duplicate(true)
	absent.erase("elevation")
	check(not state._valid_data(absent),"Reject missing height in a stacked zone")
	for y in [0,4,8]:
		var candidate = first.duplicate(true)
		candidate.elevation = y
		check(state._valid_data(candidate),"Distinct valid surfaces at same coordinates · %d"%y)
	var changed = w.duplicate(true)
	changed.props.hall.level.style = "lodge"
	changed.props.hall.color = "#003366"
	var approved = Migration.prepare(w,changed)
	if check(approved.has("world"),"Allow finish-only changes"):
		state.reset(approved.world)
		check(state.load_game(slot) == "" and state.data.elevation == 4,"Preserve floor through approved restyling")
	for option in ["depth","height","roof","move","rotation","remove","add","shape","window"]:
		changed = w.duplicate(true)
		var hall = changed.props.hall
		match option:
			"depth": hall.level.depth += 2
			"height": hall.elevation += 1
			"roof": hall.level.roof = false
			"move": hall.pos[0] = 2
			"rotation": hall.yaw = 45
			"remove": changed.props.erase("hall")
			"add": changed.props.next = _level("deck",20,8,8)
			"shape": hall.level.shape = "deck"
			"window": hall.level.windows = false
		check("new run" in Migration.prepare(w,changed).get("error",""),"Protect structural edit · "+option)
	var course = _course()
	changed = course.duplicate(true)
	changed.props.room.level.doors = ["back", "front"]
	changed.props.steps.level.rails = true
	changed.title = "Revised"
	check(Migration.prepare(course,changed).has("world"),"Explicit defaults and reordered doors maintain the walkable surface")
	changed.props.room.level.doors.pop_back()
	check(Migration.prepare(course,changed).has("error"),"Closing an entrance requires a new run")
	changed = course.duplicate(true)
	changed.props.steps.level.rails = false
	check(Migration.prepare(course,changed).has("error"),"Keep rails around saved positions")
	var blank = Store.blank()
	state.reset(blank)
	check(not state.data.has("elevation") and state.save_game(slot) == "","Original ground-only save shape")
	changed = blank.duplicate(true)
	changed.props.lamp = {"name":"Lamp","kind":"lantern","zone":"main","pos":[1,1],"elevation":3}
	approved = Migration.prepare(blank,changed)
	if check(approved.has("world"),"Allow a floating prop"):
		state.reset(approved.world)
		check(state.load_game(slot) == "" and state.data.elevation == 0,"Recover ground from legacy payload after approval")
		check(state.save_game(slot) == "","Resave with elevation")
		var back = blank.duplicate(true)
		back.title = "Restored"
		var reset = Migration.prepare(approved.world,back)
		if check(reset.has("world"),"Remove final raised prop"):
			state.reset(reset.world)
			check(state.load_game(slot) == "" and not state.data.has("elevation"),"Restore ground format after verified conversion")

func _steep_test():
	# Maximum permitted grade on a quarter-turned staircase. The ground
	# beneath it has a five-degree limit, much lower than the climb.
	var w = Store.blank()
	w.zones.main.terrain = {"biome":"dune","slope":5}
	w.spawn = [-4,0]
	w.props.steps = _level("stairs",0,0,4,-90)
	w.props.steps.level.rise = 2.6
	w.props.deck = _level("deck",0,2.6,6,-90)
	w.props.deck.pos = [5,0]
	var error = Store.export_world(w,path)
	if not check(not error,"Publish rotated climb · "+error): return
	var g = Game.new()
	g._world_path = path
	root.add_child(g)
	await _wait(10)
	if not check(g._active,"Boot rotated stairs"):
		g.free()
		return
	g._heading = -PI/2
	for way in [-1,1]:
		var code = KEY_UP if way == -1 else KEY_DOWN
		var start = g.player.position.x
		var grounded = true
		var max_error = 0.0
		_key(code,true)
		for i in 240:
			await physics_frame
			walking += 1
			var pos = g.player.position
			max_error = maxf(max_error,absf(pos.y - clampf((pos.x+2)*0.65,0,2.6)))
			grounded = grounded and g.player.is_on_floor()
			if -way * pos.x >= 3.9: break
		_key(code,false)
		await _wait(12)
		distance += absf(g.player.position.x - start)
		check(grounded,"Sustained contact on 65 percent grade")
		check(max_error < 0.12,"Rotated step height · %.3f m maximum error" % max_error)
		check(-way * g.player.position.x >= 3.9 and absf(g.player.position.z) < 0.05,"Reach rotated landing")
		check(is_equal_approx(g.player.floor_max_angle,deg_to_rad(5)),"Restore terrain cap on each landing")
	g.free()
	await _wait(2)

func _run():
	if DirAccess.make_dir_recursive_absolute(folder) != OK:
		quit(1)
		return
	_persistence()
	await _traverse()
	await _gate_test()
	await _steep_test()
	var parts = Parts.directory(path)
	if DirAccess.dir_exists_absolute(parts):
		for file in DirAccess.get_files_at(parts): DirAccess.remove_absolute(parts.path_join(file))
		DirAccess.remove_absolute(parts)
	for file in DirAccess.get_files_at(folder): DirAccess.remove_absolute(folder.path_join(file))
	DirAccess.remove_absolute(folder)
	print("Level player · %.2f m · %d walking ticks · %d checks, %d failures" % [distance,walking,checks,failures])
	quit(int(failures>0))
