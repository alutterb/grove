extends SceneTree
## Runs inside the closed bwrap box on a private headless Wayland display.
## Loads a scene (or boots main_scene for N frames, with optional scripted input),
## renders a PNG from either an orbit camera or the game's own camera, and writes
## plain JSON picking boxes + runtime-spawned items + optional var_to_bytes(false)
## plain geometry summary so Grove's host editor never calls ResourceLoader.load.

var _scene_path := ""
var _out_png := ""
var _out_json := ""
var _out_bytes := ""
var _out_seq_dir := ""
var _yaw_deg := 32.0
var _pitch_deg := 22.0
var _dist := 0.0
var _target_id := ""
var _frames := 8
var _seq_every := 0
var _use_game_cam := false
var _anim_name := ""
var _time_sec := -1.0
var _inputs := [] # [{"key": String, "from": int, "to": int}]

var _started := false
var _cam_ready := false
var _quitting := false
var _step := 0
var _start_msec := 0
var _shot_idx := 0
var _runtime_items := []
var _creator_by_id := {} # instance_id -> "res://Script.gd:line"
var _orbit_cam: Camera3D
var _fill_light: DirectionalLight3D
var _held_keys := {}
var _shot_paths := []

func _init() -> void:
	var args := OS.get_cmdline_user_args()
	var i := 0
	while i < args.size():
		var k := args[i]
		var v := args[i + 1] if i + 1 < args.size() else ""
		match k:
			"--scene": _scene_path = v; i += 1
			"--out-png": _out_png = v; i += 1
			"--out-json": _out_json = v; i += 1
			"--out-bytes": _out_bytes = v; i += 1
			"--out-seq-dir": _out_seq_dir = v; i += 1
			"--seq-every": _seq_every = maxi(1, int(v)); i += 1
			"--yaw": _yaw_deg = float(v); i += 1
			"--pitch": _pitch_deg = float(v); i += 1
			"--dist": _dist = float(v); i += 1
			"--target": _target_id = v; i += 1
			"--frames": _frames = maxi(2, int(v)); i += 1
			"--anim": _anim_name = v; i += 1
			"--time-sec": _time_sec = float(v); i += 1
			"--use-game-cam": _use_game_cam = true
			"--input":
				# Format: KEY:start_frame:end_frame (e.g. W:2:15 or E:10:12)
				var parts := v.split(":")
				if parts.size() >= 3:
					_inputs.append({"key": parts[0].to_upper(), "from": int(parts[1]), "to": int(parts[2])})
				i += 1
		i += 1
	node_added.connect(_on_node_added)

func _on_node_added(node: Node) -> void:
	if not _started or node == root or node == current_scene or node == _orbit_cam or node == _fill_light:
		return
	var creator := ""
	for frame in get_stack():
		var src := str(frame.get("source", ""))
		if src and not src.ends_with("view_scene.gd"):
			creator = "%s:%d" % [src, int(frame.get("line", 0))]
			break
	if not creator.is_empty():
		_creator_by_id[node.get_instance_id()] = creator
	var gid := _node_gid(node)
	var nm := str(node.name)
	if nm.begins_with("@") or nm.begins_with("_Grove"): return
	if gid.is_empty() and not (node is Node3D and (not str(node.scene_file_path).is_empty() or not creator.is_empty())):
		return
	_runtime_items.append({
		"grove_id": gid,
		"name": str(node.get_meta("display_name", nm)) if node.has_meta("display_name") else nm,
		"type": node.get_class(),
		"scene": str(node.scene_file_path),
		"creator": creator,
		"frame": _step
	})

func _key_code(name: String) -> int:
	if name == "SPACE": return KEY_SPACE
	if name == "ENTER" or name == "RETURN": return KEY_ENTER
	if name == "ESC" or name == "ESCAPE": return KEY_ESCAPE
	if name == "UP": return KEY_UP
	if name == "DOWN": return KEY_DOWN
	if name == "LEFT": return KEY_LEFT
	if name == "RIGHT": return KEY_RIGHT
	if name == "SHIFT": return KEY_SHIFT
	var code := OS.find_keycode_from_string(name)
	return code if code != KEY_NONE else 0

func _drive_inputs(frame: int) -> void:
	var want := {}
	for spec in _inputs:
		if frame >= spec.from and frame <= spec.to:
			want[spec.key] = true
	for k in want:
		if not _held_keys.has(k):
			var ev := InputEventKey.new()
			ev.keycode = _key_code(k)
			ev.physical_keycode = ev.keycode
			ev.pressed = true
			Input.parse_input_event(ev)
			_held_keys[k] = true
	for k in _held_keys.keys():
		if not want.has(k):
			var ev := InputEventKey.new()
			ev.keycode = _key_code(k)
			ev.physical_keycode = ev.keycode
			ev.pressed = false
			Input.parse_input_event(ev)
			_held_keys.erase(k)

func _node_aabb(node: Node3D) -> Dictionary:
	var box := AABB()
	var found := false
	var meshes := node.find_children("*", "MeshInstance3D", true, false)
	if node is MeshInstance3D: meshes.append(node)
	for m in meshes:
		if m is MeshInstance3D and m.mesh != null and m.is_visible_in_tree():
			var b: AABB = m.global_transform * m.get_aabb()
			box = b if not found else box.merge(b)
			found = true
	return {"found": found, "box": box}

func _node_gid(node: Node) -> String:
	for k in ["grove_id", "character_id", "item_id"]:
		if node.has_meta(k):
			var v := str(node.get_meta(k, "")).strip_edges()
			if not v.is_empty(): return v
	return ""

func _node_anims(node: Node) -> Array:
	var out := []
	for child in node.get_children():
		if child is AnimationPlayer:
			for nm in child.get_animation_list():
				var s := str(nm)
				if s != "RESET" and s not in out: out.append(s)
	return out

func _collect_items(scene_root: Node) -> Array:
	var out := []
	if scene_root == null: return out
	var stack := [scene_root]
	while not stack.is_empty():
		var cur: Node = stack.pop_back()
		if cur != scene_root and cur is Node3D and cur != _orbit_cam and cur != _fill_light:
			var gid := _node_gid(cur)
			var is_inst := not str(cur.scene_file_path).is_empty()
			var is_named_item := (not gid.is_empty()) or is_inst or (cur.get_parent() == scene_root and not (cur is Camera3D or cur is Light3D or cur is WorldEnvironment))
			if is_named_item:
				var ab := _node_aabb(cur)
				var pos: Vector3 = cur.global_position
				var item := {
					"id": gid if not gid.is_empty() else str(cur.name),
					"explicit_id": not gid.is_empty(),
					"name": str(cur.get_meta("display_name", cur.name)) if cur.has_meta("display_name") else str(cur.name),
					"type": cur.get_class(),
					"scene": str(cur.scene_file_path),
					"creator": str(_creator_by_id.get(cur.get_instance_id(), "")),
					"pos": [snappedf(pos.x, 0.001), snappedf(pos.y, 0.001), snappedf(pos.z, 0.001)],
					"animations": _node_anims(cur),
					"has_bounds": ab.found
				}
				if ab.found:
					var b: AABB = ab.box
					item.aabb_min = [snappedf(b.position.x, 0.001), snappedf(b.position.y, 0.001), snappedf(b.position.z, 0.001)]
					item.aabb_max = [snappedf(b.end.x, 0.001), snappedf(b.end.y, 0.001), snappedf(b.end.z, 0.001)]
				out.append(item)
				if is_inst:
					# Only inspect nested children of an instanced scene if they carry an explicit grove_id.
					for child in cur.get_children():
						if not _node_gid(child).is_empty(): stack.append(child)
					continue
		for child in cur.get_children():
			stack.append(child)
	# Standalone item scene (e.g. Hana.scn inspected directly): expose root itself if it has an ID or no instanced children.
	if scene_root is Node3D:
		var rgid := _node_gid(scene_root)
		var has_inst_child := out.any(func(it): return not str(it.get("scene", "")).is_empty() or bool(it.get("explicit_id", false)))
		if not rgid.is_empty() or not has_inst_child:
			var ab := _node_aabb(scene_root)
			if ab.found:
				var p: Vector3 = scene_root.global_position
				var b: AABB = ab.box
				out.push_front({
					"id": rgid if not rgid.is_empty() else str(scene_root.name),
					"explicit_id": not rgid.is_empty(),
					"name": str(scene_root.get_meta("display_name", scene_root.name)) if scene_root.has_meta("display_name") else str(scene_root.name),
					"type": scene_root.get_class(),
					"scene": str(scene_root.scene_file_path),
					"pos": [snappedf(p.x, 0.001), snappedf(p.y, 0.001), snappedf(p.z, 0.001)],
					"animations": _node_anims(scene_root),
					"has_bounds": true,
					"aabb_min": [snappedf(b.position.x, 0.001), snappedf(b.position.y, 0.001), snappedf(b.position.z, 0.001)],
					"aabb_max": [snappedf(b.end.x, 0.001), snappedf(b.end.y, 0.001), snappedf(b.end.z, 0.001)]
				})
	return out

func _setup_orbit_camera(scene_root: Node, items: Array) -> Camera3D:
	if _use_game_cam:
		var existing := root.get_camera_3d()
		if existing != null:
			return existing
	var box := AABB()
	var found := false
	if not _target_id.is_empty():
		for it in items:
			if (it.id == _target_id or it.name == _target_id) and it.has_bounds:
				var lo := Vector3(it.aabb_min[0], it.aabb_min[1], it.aabb_min[2])
				var hi := Vector3(it.aabb_max[0], it.aabb_max[1], it.aabb_max[2])
				box = AABB(lo, hi - lo)
				found = true
				break
	if not found:
		for it in items:
			if not it.get("has_bounds", false): continue
			var lo := Vector3(it.aabb_min[0], it.aabb_min[1], it.aabb_min[2])
			var hi := Vector3(it.aabb_max[0], it.aabb_max[1], it.aabb_max[2])
			var sz := hi - lo
			# Skip huge flat ground/ocean backdrops during whole-scene auto-framing when other items exist.
			if maxf(sz.x, sz.z) > 30.0 and sz.y < 1.0: continue
			var b := AABB(lo, sz)
			box = b if not found else box.merge(b)
			found = true
	if not found and scene_root is Node3D:
		var all_ab := _node_aabb(scene_root)
		if all_ab.found:
			box = all_ab.box
			found = true
	if not found:
		box = AABB(Vector3(-4, 0, -4), Vector3(8, 3, 8))
	var center := box.get_center()
	var radius := maxf(box.size.length() * 0.65, 2.2)
	var d := _dist if _dist > 0.0 else clampf(radius * 1.45, 2.5, 45.0)
	var yaw := deg_to_rad(_yaw_deg)
	var pitch := deg_to_rad(clampf(_pitch_deg, -60.0, 82.0))
	var offset := Vector3(sin(yaw) * cos(pitch), sin(pitch), cos(yaw) * cos(pitch)) * d
	if _orbit_cam == null:
		_orbit_cam = Camera3D.new()
		_orbit_cam.name = "_GroveOrbitCam"
		_orbit_cam.fov = 52.0
		_orbit_cam.far = 500.0
		root.add_child(_orbit_cam)
	_orbit_cam.position = center + offset
	_orbit_cam.look_at(center, Vector3.UP)
	_orbit_cam.current = true
	return _orbit_cam

func _project_boxes(cam: Camera3D, items: Array) -> void:
	if cam == null: return
	var sz := Vector2(root.size)
	for it in items:
		if not it.has_bounds: continue
		var lo := Vector3(it.aabb_min[0], it.aabb_min[1], it.aabb_min[2])
		var hi := Vector3(it.aabb_max[0], it.aabb_max[1], it.aabb_max[2])
		var b := AABB(lo, hi - lo)
		var min2 := Vector2(INF, INF)
		var max2 := Vector2(-INF, -INF)
		var visible_pt := false
		for c in 8:
			var pt := b.get_endpoint(c)
			if cam.is_position_behind(pt): continue
			var p2 := cam.unproject_position(pt)
			min2 = min2.min(p2)
			max2 = max2.max(p2)
			visible_pt = true
		if visible_pt:
			min2 = min2.clamp(Vector2.ZERO, sz)
			max2 = max2.clamp(Vector2.ZERO, sz)
			if max2.x > min2.x and max2.y > min2.y:
				it.screen_rect = [roundi(min2.x), roundi(min2.y), roundi(max2.x - min2.x), roundi(max2.y - min2.y)]

func _save_png(path: String) -> bool:
	var tex := root.get_texture()
	if tex == null: return false
	var img := tex.get_image()
	if img == null or img.is_empty(): return false
	return img.save_png(path) == OK

func _process(_dt: float) -> bool:
	if _quitting:
		return false
	if not _started:
		_started = true
		_start_msec = Time.get_ticks_msec()
		var target := _scene_path if not _scene_path.is_empty() else str(ProjectSettings.get_setting("application/run/main_scene", ""))
		if target.is_empty():
			printerr("GROVE_VIEW_ERROR: no scene specified and no main_scene configured.")
			quit(2)
			return true
		var err := change_scene_to_file(target)
		if err != OK:
			printerr("GROVE_VIEW_ERROR: could not load scene %s (err %d)." % [target, err])
			quit(3)
			return true
		return false

	_step += 1
	if not _cam_ready and current_scene != null:
		_cam_ready = true
		if not _anim_name.is_empty():
			for ap in current_scene.find_children("*", "AnimationPlayer", true, false):
				if ap is AnimationPlayer and ap.has_animation(_anim_name):
					ap.play(_anim_name)
					if _time_sec >= 0.0:
						ap.seek(_time_sec, true)
						ap.pause()
		if not _use_game_cam and current_scene.find_children("*", "Light3D", true, false).is_empty():
			_fill_light = DirectionalLight3D.new()
			_fill_light.name = "_GrovePreviewLight"
			_fill_light.rotation_degrees = Vector3(-42.0, 28.0, 0.0)
			_fill_light.light_energy = 1.15
			root.add_child(_fill_light)
		var items_init := _collect_items(current_scene)
		_setup_orbit_camera(current_scene, items_init)
	_drive_inputs(_step)

	if _step == _frames - 1:
		var items_pre := _collect_items(current_scene)
		_setup_orbit_camera(current_scene, items_pre)
		return false

	if _seq_every > 0 and not _out_seq_dir.is_empty() and _step < _frames and (_step % _seq_every) == 0:
		_shot_idx += 1
		var sp := _out_seq_dir.path_join("frame_%03d.png" % _shot_idx)
		if _save_png(sp): _shot_paths.append(sp)

	if _step >= _frames:
		var items := _collect_items(current_scene)
		var cam := _setup_orbit_camera(current_scene, items)
		_project_boxes(cam, items)
		var png_ok := false
		if not _out_png.is_empty():
			png_ok = _save_png(_out_png)
		var elapsed_ms := maxi(1, Time.get_ticks_msec() - _start_msec)
		var avg_ms := snappedf(float(elapsed_ms) / float(maxi(1, _step)), 0.1)
		var fps := snappedf(Engine.get_frames_per_second() if Engine.get_frames_per_second() > 0.0 else (1000.0 / maxf(avg_ms, 0.1)), 0.1)
		var tris := int(Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME))
		var draws := int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME))
		var adapter := RenderingServer.get_video_adapter_name()
		var alow := adapter.to_lower()
		var sw_ren := adapter.is_empty() or ("llvmpipe" in alow) or ("softpipe" in alow) or ("swiftshader" in alow)
		var payload := {
			"ok": true,
			"scene": str(current_scene.scene_file_path) if current_scene else _scene_path,
			"frame": _step,
			"width": root.size.x,
			"height": root.size.y,
			"png_ok": png_ok,
			"camera": {"yaw": _yaw_deg, "pitch": _pitch_deg, "dist": _dist, "target": _target_id, "anim": _anim_name, "time_sec": _time_sec, "use_game_cam": _use_game_cam},
			"perf": {"fps": fps, "frame_ms": avg_ms, "triangles": tris, "draw_calls": draws, "adapter": adapter, "software_renderer": sw_ren},
			"items": items,
			"runtime_items": _runtime_items,
			"sequence": _shot_paths
		}
		if not _out_json.is_empty():
			var jf := FileAccess.open(_out_json, FileAccess.WRITE)
			if jf:
				jf.store_string(JSON.stringify(payload, "  "))
				jf.close()
		if not _out_bytes.is_empty():
			# Pure data only (no Objects) so host decodes safely with bytes_to_var(raw, false).
			var bf := FileAccess.open(_out_bytes, FileAccess.WRITE)
			if bf:
				bf.store_buffer(var_to_bytes(payload))
				bf.close()
		# Let --quit-after end Main::iteration cleanly at the frame boundary (avoids Mesa Wayland EGL quit deadlock).
		_quitting = true
		return false
	return false
