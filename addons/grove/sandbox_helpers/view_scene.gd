extends SceneTree
## Runs inside the closed bwrap box on a private headless Wayland display.
## Boots main_scene (or loads --scene) for N frames, renders a PNG from an orbit camera, and writes
## plain JSON picking boxes + runtime-spawned items + optional var_to_bytes(false)
## plain geometry summary so Grove's host editor never calls ResourceLoader.load.
## With --live it stays running instead: game rules are frozen, stdin commands move
## the camera, and frames go to the slot files that live_view.gd reads.

const LivePick = preload("live_pick.gd")
const ScriptOrder = preload("script_order.gd")
const MAX_GROUP_DIST := 24.0 # Farther away than this, a group's items are too small to see.

var _scene_path := ""
var _level_call := ""
var _level_call_done := false
var _level_error := ""
var _hide_ui := false
var _screen := false # Show the game's own camera and menus instead of the world view.
var _screen_calls := []
var _screen_error := ""
var _screen_calls_checked := false
var _screen_call_next := 0
var _screen_call_ms := 0
var _screen_cam: Camera3D
var _pick_targets_path := ""
var _pick_targets := []
const MAX_BLOCK_RECTS := 4096
var _model_file := ""
var _out_png := ""
var _out_json := ""
var _out_bytes := ""
var _out_seq_dir := ""
var _seq_format := "png"
var _yaw_deg := 32.0
var _pitch_deg := 22.0
var _dist := 0.0
var _target_id := ""
var _target_items := []
var _target_scenes := []
var _target_script := ""
var _highlight_id := ""
var _has_target_pos := false
var _target_pos := Vector3.ZERO
var _has_from_pos := false
var _from_pos := Vector3.ZERO
var _has_from_look := false
var _from_look := Vector3.ZERO
var _flight_frames := 0
var _manual_orbit := false
var _use_game_cam := false
var _frames := 8
var _seq_every := 0
var _live := false
var _live_w := 1280
var _live_h := 720
var _live_flight_w := 896
var _live_flight_h := 504
var _keep_camera := false
var _has_init_cam_pos := false
var _init_cam_pos := Vector3.ZERO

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
var _live_vp: SubViewport
var _live_has_3d := true
var _live_items := []
var _items_sent := false
var _live_target_found := false
var _live_slot := 0
var _picker: RefCounted
var _views := {}
var _selection_request := 0
var _live_scene_radius := 12.0
var _live_mutex: Mutex
var _live_stdin_thread: Thread
var _live_pending_pose := {}
var _live_cmd_queue := []
var _live_eof := false
var _live_flight_active := false
var _live_flight_seq := 0
var _live_flight_step := 0
var _live_flight_total := 0
var _live_flight_move_w := 896
var _live_flight_move_h := 504
var _live_flight_crisp_w := 1280
var _live_flight_crisp_h := 720
var _live_settled_frames := 0
var _live_active_seq := 0
var _live_last_cmd_ms := 0
var _shot_paths := []
var _flight_meta := []
var _flight_from_pos := Vector3.ZERO
var _flight_from_look := Vector3.ZERO
var _flight_to_pos := Vector3.ZERO
var _flight_to_look := Vector3.ZERO
var _flight_center := Vector3.ZERO
var _flight_dist := 6.0
var _flight_same_spot := false
var _flight_target_item := {}
var _flight_focus_name := ""
var _flight_items_cache := []
var _final_cam_pos := Vector3.ZERO
var _final_cam_look := Vector3.ZERO
var _final_yaw_deg := 32.0
var _final_pitch_deg := 22.0
var _has_game_cam := false
var _game_cam_pos := Vector3.ZERO
var _game_cam_look := Vector3.ZERO
var _standalone_root: Node3D
var _shadow_lights := [] # The world's lights that cast shadows.
var _autoloads := []
var _fresh := {} # Every variable as it is before a world loads.

func _init() -> void:
	for property in get_property_list():
		if property.usage & PROPERTY_USAGE_SCRIPT_VARIABLE and property.name != "_fresh":
			_fresh[property.name] = get(property.name)
	_fresh = _fresh.duplicate(true)
	_read_args(OS.get_cmdline_user_args())
	if _live:
		_live_mutex = Mutex.new()
		_live_stdin_thread = Thread.new()
		_live_stdin_thread.start(_live_read_stdin)
	node_added.connect(_on_node_added)

func _read_args(args: PackedStringArray) -> void:
	var i := 0
	while i < args.size():
		var k := args[i]
		var v := args[i + 1] if i + 1 < args.size() else ""
		match k:
			"--scene": _scene_path = v; i += 1
			"--level-call": _level_call = v; i += 1
			"--hide-ui": _hide_ui = true
			"--screen": _screen = true
			"--screen-call": _screen_calls.append(v); i += 1
			"--pick-targets": _pick_targets_path = v; i += 1
			"--model-file": _model_file = v; i += 1
			"--out-png": _out_png = v; i += 1
			"--out-json": _out_json = v; i += 1
			"--out-bytes": _out_bytes = v; i += 1
			"--out-seq-dir": _out_seq_dir = v; i += 1
			"--seq-format": _seq_format = v.to_lower(); i += 1
			"--seq-every": _seq_every = maxi(1, int(v)); i += 1
			"--flight-frames": _flight_frames = maxi(0, int(v)); i += 1
			"--yaw": _yaw_deg = float(v); i += 1
			"--pitch": _pitch_deg = float(v); i += 1
			"--dist": _dist = float(v); i += 1
			"--target": _target_id = v; i += 1
			"--target-item": _target_items.append(v); i += 1
			"--target-scene": _target_scenes.append(v); i += 1
			"--target-script": _target_script = v; i += 1
			"--highlight-id": _highlight_id = v; i += 1
			"--target-pos":
				var tp := _parse_vec3(v)
				if tp.ok: _has_target_pos = true; _target_pos = tp.vec
				i += 1
			"--from-pos":
				var fp := _parse_vec3(v)
				if fp.ok: _has_from_pos = true; _from_pos = fp.vec
				i += 1
			"--from-look":
				var fl := _parse_vec3(v)
				if fl.ok: _has_from_look = true; _from_look = fl.vec
				i += 1
			"--frames": _frames = maxi(2, int(v)); i += 1
			"--manual-orbit": _manual_orbit = true
			"--game-camera": _use_game_cam = true
			"--live": _live = true
			"--live-w": _live_w = clampi(int(v), 64, 1920); i += 1
			"--live-h": _live_h = clampi(int(v), 64, 1080); i += 1
			"--flight-w": _live_flight_w = clampi(int(v), 64, 1920); i += 1
			"--flight-h": _live_flight_h = clampi(int(v), 64, 1080); i += 1
			"--keep-camera": _keep_camera = true
			"--cam-pos":
				var cp := _parse_vec3(v)
				if cp.ok: _has_init_cam_pos = true; _init_cam_pos = cp.vec
				i += 1
		i += 1
	if _seq_format not in ["png", "jpg", "jpeg", "webp"]:
		_seq_format = "png"
	_read_pick_targets()

func _read_pick_targets() -> void:
	if not _pick_targets_path.is_empty() and FileAccess.file_exists(_pick_targets_path):
		var pf := FileAccess.open(_pick_targets_path, FileAccess.READ)
		if pf:
			var parsed = JSON.parse_string(pf.get_as_text())
			pf.close()
			if parsed is Array:
				_pick_targets = parsed

func _parse_vec3(raw: String) -> Dictionary:
	var parts := raw.split(",")
	if parts.size() < 3:
		return {"ok": false, "vec": Vector3.ZERO}
	return {"ok": true, "vec": Vector3(float(parts[0]), float(parts[1]), float(parts[2]))}

func _slug(raw: String) -> String:
	var out := ""
	var prev_u := true
	var low := raw.to_lower()
	for i in low.length():
		var c := low.unicode_at(i)
		var alnum := (c >= 97 and c <= 122) or (c >= 48 and c <= 57)
		if alnum:
			out += char(c)
			prev_u = false
		elif not prev_u:
			out += "_"
			prev_u = true
	return out.trim_suffix("_")

func _on_node_added(node: Node) -> void:
	if not _started or node == root or node == current_scene or node == _orbit_cam or node == _fill_light or node == _live_vp:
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

func _node_aabb(node: Node3D) -> Dictionary:
	var box := AABB()
	var found := false
	var stack := [node]
	while not stack.is_empty():
		var cur: Node = stack.pop_back()
		if cur is MeshInstance3D and cur.mesh != null and cur.is_visible_in_tree():
			var b: AABB = cur.global_transform * cur.get_aabb()
			box = b if not found else box.merge(b)
			found = true
		elif cur is MultiMeshInstance3D and cur.multimesh != null and cur.multimesh.instance_count > 0 and cur.is_visible_in_tree():
			var mb: AABB = cur.global_transform * cur.get_aabb()
			if mb.size.length_squared() > 0.0001:
				box = mb if not found else box.merge(mb)
				found = true
		elif cur is CSGShape3D and cur.is_visible_in_tree():
			var cb: AABB = cur.global_transform * cur.get_aabb()
			if cb.size.length_squared() > 0.0001:
				box = cb if not found else box.merge(cb)
				found = true
		for ch in cur.get_children():
			stack.append(ch)
	return {"found": found, "box": box}

func _has_skeleton_child(node: Node) -> bool:
	for ch in node.get_children():
		if ch is Skeleton3D:
			return true
	return false

func _is_batched_primitive_node(node: Node) -> bool:
	if not (node is MultiMeshInstance3D):
		return false
	if not _node_gid(node).is_empty() or node.get_script() != null:
		return false
	var nm := str(node.name).to_lower()
	for pref in ["box_", "ball_", "sphere_", "cyl_", "cylinder_", "cone_", "tube_", "post_", "quad_", "plane_", "ring_", "rock_", "capsule_", "mesh_", "node_", "csg_"]:
		if nm.begins_with(pref):
			return true
	return false

func _scene_has_3d_geometry(scene_root: Node) -> bool:
	if scene_root == null: return false
	var stack := [scene_root]
	while not stack.is_empty():
		var cur: Node = stack.pop_back()
		if cur is MeshInstance3D and cur.mesh != null:
			return true
		if cur is MultiMeshInstance3D and cur.multimesh != null and cur.multimesh.instance_count > 0:
			return true
		if cur is CSGShape3D:
			return true
		for ch in cur.get_children():
			stack.append(ch)
	return false

func _hide_2d_overlays(scene_root: Node) -> void:
	if scene_root == null or not _hide_ui or _screen:
		return
	if not _scene_has_3d_geometry(scene_root):
		return
	for ch in scene_root.get_children():
		if ch is Control or ch is CanvasLayer:
			ch.visible = false

func _apply_level_call(scene_root: Node) -> bool:
	if _level_call.is_empty() or _level_call_done or scene_root == null:
		return false
	_level_call_done = true
	var parts := _level_call.split(":", true, 2)
	var method := parts[0].strip_edges() if parts.size() >= 1 else ""
	var arg_type := parts[1].strip_edges() if parts.size() >= 2 else "none"
	var raw_arg := parts[2] if parts.size() >= 3 else ""
	if not _is_method_name(method):
		_level_error = "Invalid level loader method '%s'." % method
		return false
	var target: Node = null
	if scene_root.has_method(method):
		target = scene_root
	else:
		for ch in scene_root.get_children():
			if ch.has_method(method):
				target = ch
				break
	if target == null:
		_level_error = "Level loader '%s' not found on scene." % method
		return false
	if arg_type == "int":
		target.call(method, int(raw_arg))
	elif arg_type == "string":
		target.call(method, str(raw_arg))
	else:
		target.call(method)
	return true

func _is_method_name(method: String) -> bool:
	return RegEx.create_from_string("^[A-Za-z_][A-Za-z0-9_]*$").search(method) != null

# Checks the screen's calls on the scene root: every one must exist and need no arguments,
# so a bad call leaves the game on its opening screen.
func _check_screen_calls(scene_root: Node) -> void:
	var needs := {}
	for m in scene_root.get_method_list():
		needs[str(m.name)] = m.args.size() - m.default_args.size()
	for m in _screen_calls:
		if not _is_method_name(str(m)) or int(needs.get(str(m), -1)) != 0:
			_screen_error = "The game has no '%s' to open this screen." % str(m)
			_screen_call_next = _screen_calls.size()
			return

# The view draws the game's own menus: its 2D canvas and layers, laid out at the game's size.
func _share_screen_canvas(scene_root: Node) -> void:
	_live_vp.world_2d = root.world_2d
	_live_vp.size_2d_override = root.content_scale_size
	_live_vp.size_2d_override_stretch = true
	for layer in scene_root.find_children("*", "CanvasLayer", true, false):
		if layer.custom_viewport == null:
			layer.custom_viewport = _live_vp

# Looks through the game's own camera.
func _match_screen_camera() -> void:
	if _screen_cam == null or _orbit_cam == null:
		return
	_orbit_cam.global_transform = _screen_cam.global_transform
	_orbit_cam.projection = _screen_cam.projection
	_orbit_cam.fov = _screen_cam.fov
	_orbit_cam.size = _screen_cam.size
	_orbit_cam.near = _screen_cam.near
	_orbit_cam.far = _screen_cam.far
	_orbit_cam.keep_aspect = _screen_cam.keep_aspect
	if _screen_cam.environment != null:
		_orbit_cam.environment = _screen_cam.environment
	if _screen_cam.attributes != null:
		_orbit_cam.attributes = _screen_cam.attributes
	_orbit_cam.current = true
	_final_cam_pos = _orbit_cam.global_position
	_final_cam_look = _final_cam_pos - _orbit_cam.global_basis.z.normalized() * _flight_dist
	_sync_angles_from_pose(_final_cam_pos, _final_cam_look)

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
	var level_containers := {} # parent node -> bool, so its children are not scanned again for each child
	var stack := [scene_root]
	while not stack.is_empty():
		var cur: Node = stack.pop_back()
		if cur != scene_root and cur is Node3D and cur != _orbit_cam and cur != _fill_light:
			if _is_batched_primitive_node(cur):
				continue
			var gid := _node_gid(cur)
			var is_inst := not str(cur.scene_file_path).is_empty()
			var has_skel := _has_skeleton_child(cur)
			var par := cur.get_parent()
			if not level_containers.has(par):
				level_containers[par] = par != null and par.get_parent() == scene_root and par is Node3D and not _has_skeleton_child(par) and str(par.scene_file_path).is_empty()
			var par_is_level_container: bool = level_containers[par]
			var is_skip := cur is Camera3D or cur is Light3D or cur is WorldEnvironment or cur is GPUParticles3D or cur is CollisionShape3D or cur is AudioStreamPlayer3D
			var is_named_item := (not gid.is_empty()) or is_inst or has_skel or (cur is Label3D) or ((par == scene_root or par_is_level_container) and not is_skip)
			if is_named_item:
				var ab := _node_aabb(cur)
				if not ab.found and cur is Label3D:
					var lp: Vector3 = cur.global_position
					ab = {"found": true, "box": AABB(lp - Vector3(0.9, 0.4, 0.4), Vector3(1.8, 0.8, 0.8))}
				var pos: Vector3 = cur.global_position
				var scr: Script = cur.get_script()
				var iid := gid if not gid.is_empty() else str(cur.name)
				var is_level_holder := par == scene_root and not has_skel and not is_inst and gid.is_empty() and cur.get_child_count() >= 4 and not (cur is MeshInstance3D) and not (cur is CharacterBody3D) and not (cur is RigidBody3D)
				if not is_level_holder:
					var item := {
						"id": iid,
						"explicit_id": not gid.is_empty(),
						"name": str(cur.get_meta("display_name", cur.name)) if cur.has_meta("display_name") else (str(cur.text).strip_edges() if cur is Label3D and not str(cur.text).strip_edges().is_empty() else str(cur.name)),
						"type": cur.get_class(),
						"scene": str(cur.scene_file_path),
						"place": str(scene_root.scene_file_path),
						"path": str(scene_root.get_path_to(cur)),
						"script": str(scr.resource_path) if scr != null else "",
						"creator": str(_creator_by_id.get(cur.get_instance_id(), "")),
						"pos": [snappedf(pos.x, 0.001), snappedf(pos.y, 0.001), snappedf(pos.z, 0.001)],
						"animations": _node_anims(cur),
						"has_bounds": ab.found
					}
					if ab.found:
						var b: AABB = ab.box
						item.aabb_min = [snappedf(b.position.x, 0.001), snappedf(b.position.y, 0.001), snappedf(b.position.z, 0.001)]
						item.aabb_max = [snappedf(b.end.x, 0.001), snappedf(b.end.y, 0.001), snappedf(b.end.z, 0.001)]
						item.backdrop = _is_backdrop_box(b.size)
					out.append(item)
				if is_inst or has_skel:
					# Only inspect nested children of an instanced scene or rigged actor if they carry an explicit grove_id.
					for child in cur.get_children():
						if not _node_gid(child).is_empty(): stack.append(child)
					continue
		for child in cur.get_children():
			stack.append(child)
	# Append CleanMap pick targets first (with exact CleanMap stable IDs).
	for pt in _pick_targets:
		if not pt is Dictionary: continue
		var pid := str(pt.get("id", "")).strip_edges()
		if pid.is_empty(): continue
		var lo_arr = pt.get("aabb_min")
		var hi_arr = pt.get("aabb_max")
		var pos_arr = pt.get("pos")
		if not (lo_arr is Array and lo_arr.size() >= 3 and hi_arr is Array and hi_arr.size() >= 3):
			if pos_arr is Array and pos_arr.size() >= 3:
				lo_arr = [float(pos_arr[0]) - 0.85, float(pos_arr[1]), float(pos_arr[2]) - 0.85]
				hi_arr = [float(pos_arr[0]) + 0.85, float(pos_arr[1]) + 1.9, float(pos_arr[2]) + 0.85]
			else:
				continue
		out.push_front({
			"id": pid,
			"explicit_id": true,
			"clean_map_target": true,
			"backdrop": bool(pt.get("backdrop", false)),
			"name": str(pt.get("name", pid)),
			"type": str(pt.get("kind", "item")),
			"scene": "",
			"script": "",
			"creator": "",
			"pos": pos_arr if pos_arr is Array else [0.0, 0.0, 0.0],
			"animations": [],
			"has_bounds": true,
			"aabb_min": lo_arr,
			"aabb_max": hi_arr
		})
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
					"place": str(scene_root.scene_file_path),
					"path": ".",
					"pos": [snappedf(p.x, 0.001), snappedf(p.y, 0.001), snappedf(p.z, 0.001)],
					"animations": _node_anims(scene_root),
					"has_bounds": true,
					"aabb_min": [snappedf(b.position.x, 0.001), snappedf(b.position.y, 0.001), snappedf(b.position.z, 0.001)],
					"aabb_max": [snappedf(b.end.x, 0.001), snappedf(b.end.y, 0.001), snappedf(b.end.z, 0.001)]
				})
	return out

# Generated names such as @MultiMeshInstance3D@23 get a new number on every load.
func _leaf_key(path: String) -> String:
	var leaf := path.get_file()
	return "@" + leaf.get_slice("@", 1) if leaf.begins_with("@") else leaf

# One click target per batched item, with a rectangle for each block of it on screen.
func _collect_batched_targets(scene_root: Node, cam: Camera3D) -> Array:
	var by_path := {}
	var by_leaf := {}
	var targets := []
	for pt in _pick_targets:
		if not pt is Dictionary or not pt.get("nodes") is Array: continue
		var target := {"id": str(pt.id), "explicit_id": true, "clean_map_target": true, "backdrop": true, "name": str(pt.name), "type": str(pt.kind), "path": "", "has_bounds": false, "instance_rects": []}
		targets.append(target)
		for np in pt.nodes:
			by_path[str(np)] = target
			# A parent's name can change between loads; a leaf name shared by two items is ambiguous.
			var key := _leaf_key(str(np))
			by_leaf[key] = target if not by_leaf.has(key) or is_same(by_leaf[key], target) else {}
	if targets.is_empty() or scene_root == null: return []
	for node in scene_root.find_children("*", "MultiMeshInstance3D", true, false):
		var mm: MultiMesh = node.multimesh
		if mm == null or mm.mesh == null or mm.transform_format != MultiMesh.TRANSFORM_3D or not node.is_visible_in_tree(): continue
		var path := str(scene_root.get_path_to(node))
		var target: Dictionary = by_path.get(path, by_leaf.get(_leaf_key(path), {}))
		if target.is_empty(): continue
		var count := mm.instance_count if mm.visible_instance_count < 0 else mm.visible_instance_count
		var boxes := []
		if count > MAX_BLOCK_RECTS:
			boxes.append(node.global_transform * node.get_aabb())
		else:
			var mesh_box := mm.mesh.get_aabb()
			for i in count: boxes.append(node.global_transform * mm.get_instance_transform(i) * mesh_box)
		var blocks := boxes.map(func(b: AABB): return {"has_bounds": true, "aabb_min": [b.position.x, b.position.y, b.position.z], "aabb_max": [b.end.x, b.end.y, b.end.z]})
		_project_boxes(cam, blocks)
		for block in blocks:
			if block.has("screen_rect"): target.instance_rects.append(block.screen_rect)
	return targets.filter(func(t): return not t.instance_rects.is_empty())

func _match_item_id(it: Dictionary, want: String) -> bool:
	if want.is_empty(): return false
	var id := str(it.get("id", ""))
	var path := str(it.get("path", ""))
	var nm := str(it.get("name", ""))
	if id == want or path == want or nm == want: return true
	var ws := _slug(want)
	return not ws.is_empty() and (_slug(id) == ws or _slug(nm) == ws)

func _match_item_script(it: Dictionary, want_script: String) -> bool:
	if want_script.is_empty(): return false
	var clean := want_script.trim_prefix("res://")
	var sc := str(it.get("script", "")).trim_prefix("res://")
	var cr := str(it.get("creator", "")).trim_prefix("res://").get_slice(":", 0)
	var sn := str(it.get("scene", "")).trim_prefix("res://")
	if sc == clean or cr == clean or sn == clean:
		return true
	var folder := clean.get_base_dir()
	if not folder.is_empty() and folder != "." and folder.begins_with("items/"):
		return sc.begins_with(folder + "/") or cr.begins_with(folder + "/") or sn.begins_with(folder + "/")
	return false

func _is_backdrop_box(sz: Vector3) -> bool:
	return maxf(sz.x, sz.z) > 28.0 or (maxf(sz.x, sz.z) > 22.0 and sz.y < 1.2)

func _find_game_camera(scene_root: Node) -> Camera3D:
	var existing := root.get_camera_3d()
	if existing != null and existing != _orbit_cam and is_instance_valid(existing):
		return existing
	if scene_root != null:
		for c in scene_root.find_children("*", "Camera3D", true, false):
			if c is Camera3D and c != _orbit_cam:
				return c
	return null

func _capture_initial_game_cam(scene_root: Node) -> void:
	if _has_game_cam: return
	var gcam := _find_game_camera(scene_root)
	if gcam == null: return
	_has_game_cam = true
	_game_cam_pos = gcam.global_position
	var fwd := -gcam.global_transform.basis.z.normalized()
	if fwd.length_squared() < 0.01:
		fwd = Vector3.FORWARD
	_game_cam_look = _game_cam_pos + fwd * 8.0

func _find_node_for_item(scene_root: Node, it: Dictionary) -> Node:
	if scene_root == null or it.is_empty(): return null
	var want_id := str(it.get("id", ""))
	var want_nm := str(it.get("name", ""))
	var stack := [scene_root]
	while not stack.is_empty():
		var cur: Node = stack.pop_back()
		if cur != scene_root and cur is Node3D and cur != _orbit_cam and cur != _fill_light:
			var gid := _node_gid(cur)
			if (not want_id.is_empty() and (gid == want_id or str(cur.name) == want_id)) or (not want_nm.is_empty() and str(cur.name) == want_nm):
				return cur
		for ch in cur.get_children():
			stack.append(ch)
	return null

func _collect_occluders(scene_root: Node, exclude_node: Node) -> Array:
	var boxes := []
	if scene_root == null: return boxes
	var stack := [scene_root]
	while not stack.is_empty():
		var cur: Node = stack.pop_back()
		if cur == exclude_node or cur == _orbit_cam or cur == _fill_light:
			continue
		if cur is MeshInstance3D and cur.mesh != null and cur.is_visible_in_tree():
			var b: AABB = cur.global_transform * cur.get_aabb()
			var sz := b.size
			if sz.length() >= 0.45 and maxf(sz.x, sz.z) <= 22.0 and not (sz.y < 0.35 and maxf(sz.x, sz.z) > 6.0):
				boxes.append(b)
		for ch in cur.get_children():
			stack.append(ch)
	return boxes

func _ray_hits_aabb(origin: Vector3, dir: Vector3, max_t: float, box: AABB) -> bool:
	var tmin := 0.12
	var tmax := max_t - 0.25
	if tmax <= tmin: return false
	for axis in 3:
		var o := origin[axis]
		var d := dir[axis]
		var bmin := box.position[axis]
		var bmax := box.end[axis]
		if absf(d) < 0.00001:
			if o < bmin or o > bmax: return false
		else:
			var inv := 1.0 / d
			var t1 := (bmin - o) * inv
			var t2 := (bmax - o) * inv
			if t1 > t2:
				var tmp := t1; t1 = t2; t2 = tmp
			tmin = maxf(tmin, t1)
			tmax = minf(tmax, t2)
			if tmax < tmin: return false
	return true

func _choose_visible_camera(scene_root: Node, center: Vector3, dist: float, exclude_node: Node, pref_yaw_deg: float, pref_pitch_deg: float, keep_dist: bool) -> Dictionary:
	var pitch_deg := clampf(pref_pitch_deg, -55.0, 78.0)
	if _manual_orbit:
		var yr := deg_to_rad(pref_yaw_deg)
		var pr := deg_to_rad(pitch_deg)
		var pos := center + Vector3(sin(yr) * cos(pr), sin(pr), cos(yr) * cos(pr)) * dist
		return {"pos": pos, "yaw": pref_yaw_deg, "pitch": pitch_deg}

	# Prefer viewing from the game camera's open/front side when one exists.
	var base_yaw := pref_yaw_deg
	if _has_game_cam:
		var to_gcam := _game_cam_pos - center
		to_gcam.y = 0.0
		if to_gcam.length_squared() > 0.04:
			base_yaw = rad_to_deg(atan2(to_gcam.x, to_gcam.z))
			pitch_deg = clampf(maxf(pitch_deg, 14.0), 10.0, 32.0)

	var occs := _collect_occluders(scene_root, exclude_node)
	var space: PhysicsDirectSpaceState3D = root.get_world_3d().direct_space_state if root.get_world_3d() != null else null
	var gcam_dist := _game_cam_pos.distance_to(center) if _has_game_cam else 0.0
	var best_pos := center + Vector3(0.0, 1.5, dist)
	var best_yaw := base_yaw
	var best_pitch := pitch_deg
	var best_score := INF
	for off_deg in [0.0, 26.0, -26.0, 55.0, -55.0, 90.0, -90.0, 130.0, -130.0, 180.0]:
		var cand_yaw := fmod(base_yaw + off_deg + 360.0, 360.0)
		var eff_dist := dist
		if not keep_dist and _has_game_cam and absf(off_deg) <= 30.0 and gcam_dist >= 2.2:
			eff_dist = minf(dist, gcam_dist * 0.96)
		for p_try in [pitch_deg, minf(pitch_deg + 14.0, 48.0)]:
			var yr := deg_to_rad(cand_yaw)
			var pr := deg_to_rad(p_try)
			var cand_pos := center + Vector3(sin(yr) * cos(pr), sin(pr), cos(yr) * cos(pr)) * eff_dist
			var to_c := center - cand_pos
			var seg_len := to_c.length()
			if seg_len < 0.2: continue
			var dir := to_c / seg_len
			var hits := 0
			var inside := 0
			for b in occs:
				var ab: AABB = b
				if ab.grow(0.18).has_point(cand_pos):
					inside += 1
				elif _ray_hits_aabb(cand_pos, dir, seg_len, ab):
					hits += 1
			if space != null:
				var q := PhysicsRayQueryParameters3D.create(center + Vector3(0.0, 0.25, 0.0), cand_pos)
				if not space.intersect_ray(q).is_empty():
					hits += 2
			var score := float(inside) * 5000.0 + float(hits) * 1000.0 + absf(off_deg) * 0.4 + absf(p_try - pitch_deg) * 1.5
			if score < best_score:
				best_score = score
				best_pos = cand_pos
				best_yaw = cand_yaw
				best_pitch = p_try
			if hits == 0 and inside == 0 and absf(off_deg) <= 26.0 and p_try == pitch_deg:
				return {"pos": best_pos, "yaw": best_yaw, "pitch": best_pitch}
	return {"pos": best_pos, "yaw": best_yaw, "pitch": best_pitch}

func _sync_angles_from_pose(pos: Vector3, look: Vector3) -> void:
	var rel := pos - look
	var horiz := Vector2(rel.x, rel.z).length()
	if rel.length_squared() > 0.001:
		_final_yaw_deg = fmod(rad_to_deg(atan2(rel.x, rel.z)) + 360.0, 360.0)
		var p_lo := -85.0 if _live else -55.0
		var p_hi := 85.0 if _live else 80.0
		_final_pitch_deg = clampf(rad_to_deg(atan2(rel.y, maxf(horiz, 0.001))), p_lo, p_hi)

func _close_up_dist(box: AABB) -> float:
	return maxf(box.size.length() * 0.65, 1.6) * 2.15

# The box around all target items, or only the first named one when they are too far apart.
func _target_items_box(items: Array) -> Dictionary:
	var box := AABB()
	var first_box := AABB()
	var matched := []
	if _target_items.is_empty(): return {"box": box, "matched": matched}
	# Keep target order, then scene order, even when a path is another item's id.
	var rows_by_target := {}
	for want in _target_items:
		rows_by_target[want] = []
	for i in items.size():
		var it: Dictionary = items[i]
		if not it.get("has_bounds", false): continue
		if it.id in rows_by_target: rows_by_target[it.id].append(i)
		var path = it.get("path")
		if path != it.id and path in rows_by_target: rows_by_target[path].append(i)
	var seen := {}
	for want in rows_by_target:
		for i in rows_by_target[want]:
			if i in seen: continue
			seen[i] = true
			var it: Dictionary = items[i]
			var lo := Vector3(it.aabb_min[0], it.aabb_min[1], it.aabb_min[2])
			var hi := Vector3(it.aabb_max[0], it.aabb_max[1], it.aabb_max[2])
			if _is_backdrop_box(hi - lo):
				_has_target_pos = false
				continue
			var b := AABB(lo, hi - lo)
			if matched.is_empty(): first_box = b
			box = b if matched.is_empty() else box.merge(b)
			matched.append(it)
	if matched.size() > 1 and _close_up_dist(box) > MAX_GROUP_DIST:
		return {"box": first_box, "matched": [matched[0]]}
	return {"box": box, "matched": matched}

# An untagged item placed inside another item's scene is not a listed item, so find its live node
# by the edited script, then by scene file: the item's own, then the one that contains it.
func _find_nested_target(scene_root: Node, items: Array) -> Dictionary:
	if scene_root == null: return {}
	var nodes := scene_root.find_children("*", "Node3D", true, false)
	var files := _target_scenes.duplicate()
	# Listed items that run the script are framed together by _find_focus_box instead.
	if not _target_script.is_empty() and not items.any(func(it): return str(it.get("script", "")) == _target_script):
		files.push_front(_target_script)
	for file in files:
		for node in nodes:
			var scr: Script = node.get_script()
			if str(node.scene_file_path) != file and (scr == null or scr.resource_path != file): continue
			var ab := _node_aabb(node)
			if not ab.found or _is_backdrop_box(ab.box.size): continue
			var lo: Vector3 = ab.box.position
			var hi: Vector3 = ab.box.end
			return {"id": str(node.name), "name": str(node.name), "has_bounds": true, "aabb_min": [lo.x, lo.y, lo.z], "aabb_max": [hi.x, hi.y, hi.z]}
	return {}

func _find_focus_box(scene_root: Node, items: Array) -> Dictionary:
	var box := AABB()
	var found := false
	var matched_item := {}
	var is_whole_scene := true
	var group := _target_items_box(items)
	if not group.matched.is_empty():
		box = group.box
		found = true
		matched_item = group.matched[0] if group.matched.size() == 1 else {}
		is_whole_scene = false
	if not found and not _target_id.is_empty():
		for it in items:
			if (str(it.get("id", "")) == _target_id or str(it.get("path", "")) == _target_id) and it.get("has_bounds", false):
				var lo := Vector3(it.aabb_min[0], it.aabb_min[1], it.aabb_min[2])
				var hi := Vector3(it.aabb_max[0], it.aabb_max[1], it.aabb_max[2])
				if _is_backdrop_box(hi - lo):
					_has_target_pos = false
					continue
				box = AABB(lo, hi - lo)
				found = true
				matched_item = it
				is_whole_scene = false
				break
		if not found:
			for it in items:
				if _match_item_id(it, _target_id) and it.get("has_bounds", false):
					var lo := Vector3(it.aabb_min[0], it.aabb_min[1], it.aabb_min[2])
					var hi := Vector3(it.aabb_max[0], it.aabb_max[1], it.aabb_max[2])
					if _is_backdrop_box(hi - lo):
						_has_target_pos = false
						continue
					box = AABB(lo, hi - lo)
					found = true
					matched_item = it
					is_whole_scene = false
					break
	if not found:
		var nested := _find_nested_target(scene_root, items)
		if not nested.is_empty():
			var lo := Vector3(nested.aabb_min[0], nested.aabb_min[1], nested.aabb_min[2])
			box = AABB(lo, Vector3(nested.aabb_max[0], nested.aabb_max[1], nested.aabb_max[2]) - lo)
			found = true
			matched_item = nested
			is_whole_scene = false
	if not found and not _target_script.is_empty():
		for it in items:
			if not it.get("has_bounds", false): continue
			if _match_item_script(it, _target_script):
				var lo := Vector3(it.aabb_min[0], it.aabb_min[1], it.aabb_min[2])
				var hi := Vector3(it.aabb_max[0], it.aabb_max[1], it.aabb_max[2])
				var sz := hi - lo
				if _is_backdrop_box(sz):
					_has_target_pos = false
					continue
				var b := AABB(lo, sz)
				box = b if not found else box.merge(b)
				matched_item = {} if found else it
				found = true
				is_whole_scene = false
	if not found and _has_target_pos:
		box = AABB(_target_pos - Vector3(1.5, 0.5, 1.5), Vector3(3.0, 2.5, 3.0))
		found = true
		is_whole_scene = false
	if not found:
		for it in items:
			if not it.get("has_bounds", false): continue
			var lo := Vector3(it.aabb_min[0], it.aabb_min[1], it.aabb_min[2])
			var hi := Vector3(it.aabb_max[0], it.aabb_max[1], it.aabb_max[2])
			var sz := hi - lo
			# Skip huge ground/ocean backdrops during whole-scene auto-framing when foreground items exist.
			if _is_backdrop_box(sz): continue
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
	var named: Dictionary = group.matched[0] if not group.matched.is_empty() else matched_item
	return {"box": box, "item": matched_item, "name": named.get("name", ""), "whole_scene": is_whole_scene, "group": group.matched.size() > 1}

func _view_vp() -> Viewport:
	return _live_vp if _live_vp != null else root

func _ensure_orbit_camera(scene_root: Node) -> Camera3D:
	var existing := root.get_camera_3d()
	if _orbit_cam == null:
		_orbit_cam = Camera3D.new()
		_orbit_cam.name = "_GroveOrbitCam"
		_orbit_cam.fov = 52.0
		_orbit_cam.far = maxf(500.0, _live_scene_radius * 12.0)
		_orbit_cam.near = clampf(_live_scene_radius * 0.002, 0.05, 0.35)
		_view_vp().add_child(_orbit_cam)
	var env_src: Camera3D = existing if (existing != null and existing != _orbit_cam and existing.environment != null) else null
	if env_src == null and scene_root != null:
		for c in scene_root.find_children("*", "Camera3D", true, false):
			if c is Camera3D and c != _orbit_cam and c.environment != null:
				env_src = c
				break
	if env_src != null and env_src.environment != null:
		_orbit_cam.environment = env_src.environment
	_orbit_cam.current = true
	return _orbit_cam

func _setup_orbit_camera(scene_root: Node, items: Array) -> Camera3D:
	_capture_initial_game_cam(scene_root)
	var focus := _find_focus_box(scene_root, items)
	var box: AABB = focus.box
	var is_whole := bool(focus.get("whole_scene", false))
	var cam := _ensure_orbit_camera(scene_root)
	if is_whole and _use_game_cam and _has_game_cam:
		cam.position = _game_cam_pos
		var up := Vector3.UP if absf((_game_cam_look - _game_cam_pos).normalized().dot(Vector3.UP)) < 0.99 else Vector3.FORWARD
		cam.look_at(_game_cam_look, up)
		cam.current = true
		_final_cam_pos = cam.position
		_final_cam_look = _game_cam_look
		_flight_dist = clampf(_game_cam_pos.distance_to(_game_cam_look), 2.5, 24.0)
		_sync_angles_from_pose(_final_cam_pos, _final_cam_look)
		return cam
	var center := box.get_center()
	var radius := maxf(box.size.length() * 0.65, 2.2)
	var d := _dist if _dist > 0.0 else clampf(radius * 1.45, 2.5, 45.0)
	_flight_dist = d
	if _use_game_cam and not is_whole:
		var ex_node := _find_node_for_item(scene_root, focus.get("item", {}))
		var chosen := _choose_visible_camera(scene_root, center, d, ex_node, _yaw_deg, _pitch_deg, bool(focus.get("group", false)))
		cam.position = chosen.pos
	else:
		var yaw := deg_to_rad(_yaw_deg)
		var pitch := deg_to_rad(clampf(_pitch_deg, -60.0, 82.0))
		var offset := Vector3(sin(yaw) * cos(pitch), sin(pitch), cos(yaw) * cos(pitch)) * d
		cam.position = center + offset
	cam.look_at(center, Vector3.UP)
	cam.current = true
	_final_cam_pos = cam.position
	_final_cam_look = center
	_sync_angles_from_pose(_final_cam_pos, _final_cam_look)
	return cam

func _prepare_flight(scene_root: Node, items: Array) -> void:
	_capture_initial_game_cam(scene_root)
	var focus := _find_focus_box(scene_root, items)
	var box: AABB = focus.box
	var is_whole := bool(focus.get("whole_scene", false))
	_flight_target_item = focus.item
	_flight_focus_name = focus.name
	if is_whole and not _manual_orbit and _has_game_cam:
		_flight_to_pos = _game_cam_pos
		_flight_to_look = _game_cam_look
		_flight_center = _game_cam_look
		_flight_dist = clampf(_game_cam_pos.distance_to(_game_cam_look), 2.5, 24.0)
	else:
		var center := box.get_center()
		var radius := maxf(box.size.length() * 0.65, 1.6)
		var d := _dist if _dist > 0.0 else (clampf(_close_up_dist(box), 2.6, MAX_GROUP_DIST if focus.group else 14.0) if not is_whole else clampf(radius * 1.45, 2.8, 32.0))
		var ex_node := _find_node_for_item(scene_root, _flight_target_item)
		var chosen := _choose_visible_camera(scene_root, center, d, ex_node, _yaw_deg, _pitch_deg, focus.group)
		_flight_center = center
		_flight_dist = d
		_flight_to_look = center
		_flight_to_pos = chosen.pos
	_sync_angles_from_pose(_flight_to_pos, _flight_to_look)

	if _has_from_pos and _has_from_look:
		_flight_from_pos = _from_pos
		_flight_from_look = _from_look
		_flight_same_spot = _flight_from_pos.distance_to(_flight_to_pos) < 0.35 and _flight_from_look.distance_to(_flight_to_look) < 0.35
	else:
		# First reveal: start slightly angled/wider on the same visible side, then glide smoothly in.
		var rel := _flight_to_pos - _flight_to_look
		var start_rel := rel.rotated(Vector3.UP, deg_to_rad(-16.0)) * 1.18 + Vector3(0.0, minf(rel.length() * 0.08, 0.9), 0.0)
		_flight_from_look = _flight_to_look
		_flight_from_pos = _flight_to_look + start_rel
		_flight_same_spot = false
	_ensure_orbit_camera(scene_root)

func _apply_flight_camera(u_raw: float) -> Camera3D:
	var u := clampf(u_raw, 0.0, 1.0)
	var e := u * u * (3.0 - 2.0 * u)
	var pos: Vector3
	var look: Vector3
	if _flight_same_spot:
		# Subtle gentle showcase arc when the same item is refined in place.
		var sweep := deg_to_rad(14.0) * sin(u * PI)
		var rel := _flight_to_pos - _flight_to_look
		pos = _flight_to_look + rel.rotated(Vector3.UP, sweep)
		look = _flight_to_look
	else:
		pos = _flight_from_pos.lerp(_flight_to_pos, e)
		look = _flight_from_look.lerp(_flight_to_look, e)
		var chord := _flight_from_pos.distance_to(_flight_to_pos)
		if chord > 1.0:
			var lift := minf(chord * 0.14, 4.0) * sin(u * PI)
			pos.y += lift
	if _orbit_cam == null:
		return null
	if pos.distance_to(look) < 0.05:
		pos = look + Vector3(0.0, 1.5, 3.0)
	_orbit_cam.position = pos
	var up := Vector3.UP if absf((look - pos).normalized().dot(Vector3.UP)) < 0.99 else Vector3.FORWARD
	_orbit_cam.look_at(look, up)
	_orbit_cam.current = true
	_final_cam_pos = pos
	_final_cam_look = look
	_sync_angles_from_pose(pos, look)
	return _orbit_cam

func _unproject_scale() -> Vector2:
	var vp := _view_vp()
	var img_sz := Vector2(vp.size)
	var vis_sz := vp.get_visible_rect().size
	if vis_sz.x <= 0.0 or vis_sz.y <= 0.0:
		return Vector2.ONE
	return Vector2(img_sz.x / vis_sz.x, img_sz.y / vis_sz.y)

func _project_one_box(cam: Camera3D, lo: Vector3, hi: Vector3) -> Array:
	if cam == null: return []
	var img_sz := Vector2(_view_vp().size)
	var sc := _unproject_scale()
	var b := AABB(lo, hi - lo)
	var min2 := Vector2(INF, INF)
	var max2 := Vector2(-INF, -INF)
	var visible_pt := false
	for c in 8:
		var pt := b.get_endpoint(c)
		if cam.is_position_behind(pt): continue
		var p2 := cam.unproject_position(pt) * sc
		min2 = min2.min(p2)
		max2 = max2.max(p2)
		visible_pt = true
	if visible_pt:
		min2 = min2.clamp(Vector2.ZERO, img_sz)
		max2 = max2.clamp(Vector2.ZERO, img_sz)
		var rw := max2.x - min2.x
		var rh := max2.y - min2.y
		if rw >= 8.0 and rh >= 8.0 and (rw < img_sz.x * 0.92 or rh < img_sz.y * 0.92):
			return [roundi(min2.x), roundi(min2.y), roundi(rw), roundi(rh)]
	return []

func _project_highlight(cam: Camera3D, items: Array) -> Array:
	var group := _target_items_box(items)
	if not group.matched.is_empty():
		return _project_one_box(cam, group.box.position, group.box.end)
	var want := _highlight_id if not _highlight_id.is_empty() else _target_id
	if not want.is_empty():
		for it in items:
			if _match_item_id(it, want) and it.get("has_bounds", false):
				var lo := Vector3(it.aabb_min[0], it.aabb_min[1], it.aabb_min[2])
				var hi := Vector3(it.aabb_max[0], it.aabb_max[1], it.aabb_max[2])
				if _is_backdrop_box(hi - lo): continue
				return _project_one_box(cam, lo, hi)
	if not _flight_target_item.is_empty() and _flight_target_item.get("has_bounds", false):
		var it := _flight_target_item
		return _project_one_box(cam, Vector3(it.aabb_min[0], it.aabb_min[1], it.aabb_min[2]), Vector3(it.aabb_max[0], it.aabb_max[1], it.aabb_max[2]))
	if not _target_script.is_empty():
		var merged := AABB()
		var got := false
		for it in items:
			if not it.get("has_bounds", false): continue
			if _match_item_script(it, _target_script):
				var lo := Vector3(it.aabb_min[0], it.aabb_min[1], it.aabb_min[2])
				var hi := Vector3(it.aabb_max[0], it.aabb_max[1], it.aabb_max[2])
				var sz := hi - lo
				if _is_backdrop_box(sz): continue
				var b := AABB(lo, sz)
				merged = b if not got else merged.merge(b)
				got = true
		if got:
			return _project_one_box(cam, merged.position, merged.end)
	return []

func _project_boxes(cam: Camera3D, items: Array) -> void:
	if cam == null: return
	var img_sz := Vector2(_view_vp().size)
	var sc := _unproject_scale()
	for it in items:
		it.erase("screen_rect")
		if not it.has_bounds: continue
		var lo := Vector3(it.aabb_min[0], it.aabb_min[1], it.aabb_min[2])
		var hi := Vector3(it.aabb_max[0], it.aabb_max[1], it.aabb_max[2])
		var b := AABB(lo, hi - lo)
		var min2 := Vector2(INF, INF)
		var max2 := Vector2(-INF, -INF)
		var visible_pt := false
		for c in 8:
			var pt := b.get_endpoint(c)
			var pts := [pt]
			if cam.is_position_behind(pt):
				pts = []
				for bit in [1, 2, 4]:
					var other := b.get_endpoint(c ^ bit)
					if not cam.is_position_behind(other):
						var d0 := -cam.to_local(pt).z
						var d1 := -cam.to_local(other).z
						pts.append(pt.lerp(other, clampf((cam.near * 1.1 - d0) / maxf(d1 - d0, 0.0001), 0.0, 1.0)))
			for q in pts:
				var p2: Vector2 = cam.unproject_position(q) * sc
				min2 = min2.min(p2)
				max2 = max2.max(p2)
				visible_pt = true
		if visible_pt:
			min2 = min2.clamp(Vector2.ZERO, img_sz)
			max2 = max2.clamp(Vector2.ZERO, img_sz)
			if max2.x > min2.x and max2.y > min2.y:
				it.screen_rect = [roundi(min2.x), roundi(min2.y), roundi(max2.x - min2.x), roundi(max2.y - min2.y)]

func _save_frame(path: String, fmt: String = "png") -> bool:
	# A busy display may skip frames while _process keeps running, so draw the current
	# camera now instead of saving an older frame. No swap: that could wait on the display.
	if _orbit_cam != null: _orbit_cam.force_update_transform()
	RenderingServer.force_draw(false)
	var tex := root.get_texture()
	if tex == null: return false
	var img := tex.get_image()
	if img == null or img.is_empty(): return false
	if fmt == "jpg" or fmt == "jpeg":
		return img.save_jpg(path, 0.82) == OK
	if fmt == "webp":
		return img.save_webp(path, true, 0.80) == OK
	return img.save_png(path) == OK

func _save_png(path: String) -> bool:
	return _save_frame(path, "png")

func _load_standalone_model(path: String) -> bool:
	var abs_p := ProjectSettings.globalize_path(path)
	if not FileAccess.file_exists(abs_p):
		return false
	var ext := abs_p.get_extension().to_lower()
	var holder := Node3D.new()
	holder.name = abs_p.get_file().get_basename()
	if ext in ["glb", "gltf"]:
		var doc := GLTFDocument.new()
		var state := GLTFState.new()
		if doc.append_from_file(abs_p, state) != OK:
			holder.free()
			return false
		var gen := doc.generate_scene(state)
		if gen == null:
			holder.free()
			return false
		holder.add_child(gen)
	elif ext == "obj":
		var mesh := _load_obj_mesh(abs_p)
		if mesh == null:
			holder.free()
			return false
		var mi := MeshInstance3D.new()
		mi.name = holder.name
		mi.mesh = mesh
		var mat := StandardMaterial3D.new()
		mat.albedo_color = Color(0.78, 0.82, 0.86)
		mat.roughness = 0.55
		mi.material_override = mat
		holder.add_child(mi)
	else:
		holder.free()
		return false
	var env_node := WorldEnvironment.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.09, 0.12, 0.15)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.85, 0.90, 0.96)
	env.ambient_light_energy = 0.55
	env_node.environment = env
	holder.add_child(env_node)
	_standalone_root = holder
	root.add_child(holder)
	return true

func _load_obj_mesh(abs_p: String) -> ArrayMesh:
	var f := FileAccess.open(abs_p, FileAccess.READ)
	if f == null: return null
	var verts := PackedVector3Array()
	var tris := PackedVector3Array()
	while not f.eof_reached():
		var ln := f.get_line().strip_edges()
		if ln.begins_with("v "):
			var p := ln.split(" ", false)
			if p.size() >= 4:
				verts.append(Vector3(float(p[1]), float(p[2]), float(p[3])))
		elif ln.begins_with("f "):
			var p := ln.split(" ", false)
			if p.size() >= 4:
				var idx := []
				for j in range(1, p.size()):
					var raw_i := int(p[j].get_slice("/", 0))
					var vi := raw_i - 1 if raw_i > 0 else verts.size() + raw_i
					if vi >= 0 and vi < verts.size(): idx.append(vi)
				for j in range(1, idx.size() - 1):
					tris.append(verts[idx[0]])
					tris.append(verts[idx[j]])
					tris.append(verts[idx[j + 1]])
		if tris.size() >= 600000:
			break
	f.close()
	if tris.is_empty(): return null
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for v in tris:
		st.add_vertex(v)
	st.generate_normals()
	return st.commit()

func _active_scene() -> Node:
	return _standalone_root if _standalone_root != null else current_scene

func _write_payload(items: Array, png_ok: bool) -> void:
	var elapsed_ms := maxi(1, Time.get_ticks_msec() - _start_msec)
	var avg_ms := snappedf(float(elapsed_ms) / float(maxi(1, _step)), 0.1)
	var fps := snappedf(Engine.get_frames_per_second() if Engine.get_frames_per_second() > 0.0 else (1000.0 / maxf(avg_ms, 0.1)), 0.1)
	var tris := int(Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME))
	var draws := int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME))
	var adapter := RenderingServer.get_video_adapter_name()
	var alow := adapter.to_lower()
	var sw_ren := adapter.is_empty() or ("llvmpipe" in alow) or ("softpipe" in alow) or ("swiftshader" in alow)
	var sc := _active_scene()
	var sc_path := _model_file if _standalone_root != null else (str(sc.scene_file_path) if sc else _scene_path)
	var payload := {
		"ok": _level_error.is_empty(),
		"level_error": _level_error,
		"screen_error": _screen_error,
		"scene": sc_path,
		"frame": _step,
		"width": root.size.x,
		"height": root.size.y,
		"png_ok": png_ok,
		"camera": {
			"yaw": snappedf(_final_yaw_deg, 0.1), "pitch": snappedf(_final_pitch_deg, 0.1), "dist": _dist if _dist > 0.0 else snappedf(_flight_dist, 0.01),
			"pos": [snappedf(_final_cam_pos.x, 0.001), snappedf(_final_cam_pos.y, 0.001), snappedf(_final_cam_pos.z, 0.001)],
			"look": [snappedf(_final_cam_look.x, 0.001), snappedf(_final_cam_look.y, 0.001), snappedf(_final_cam_look.z, 0.001)],
			"target": _target_id, "highlight_id": _highlight_id
		},
		"perf": {"fps": fps, "frame_ms": avg_ms, "triangles": tris, "draw_calls": draws, "adapter": adapter, "software_renderer": sw_ren},
		"items": items,
		"runtime_items": _runtime_items,
		"sequence": _shot_paths,
		"flight_frames": _flight_meta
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

func _live_read_stdin() -> void:
	while true:
		var raw := OS.read_string_from_stdin(65536)
		if raw.is_empty():
			_live_mutex.lock()
			_live_eof = true
			_live_mutex.unlock()
			break
		var ln := raw.strip_edges()
		if ln.is_empty():
			continue
		var parsed = JSON.parse_string(ln)
		if parsed is Dictionary:
			var op := str(parsed.get("op", ""))
			_live_mutex.lock()
			if op == "pose":
				_live_pending_pose = parsed
			else:
				if op in ["frame", "reload", "quit"]:
					_live_pending_pose = {}
				if _live_cmd_queue.size() < 64:
					_live_cmd_queue.append(parsed)
			_live_mutex.unlock()

func _freeze_game_rules(scene_root: Node) -> void:
	# SceneTree timers run while paused by default. Keep timed exits out of the live preview.
	Engine.time_scale = 0.0
	paused = true
	for tw in get_processed_tweens():
		if tw != null and tw.is_valid():
			tw.kill()
	if scene_root == null: return
	var stack := [scene_root]
	while not stack.is_empty():
		var cur: Node = stack.pop_back()
		if cur == _live_vp or cur == _orbit_cam or cur == _fill_light:
			continue
		cur.process_mode = Node.PROCESS_MODE_DISABLED
		cur.set_process(false)
		cur.set_physics_process(false)
		cur.set_process_input(false)
		cur.set_process_unhandled_input(false)
		cur.set_process_unhandled_key_input(false)
		if cur is AudioStreamPlayer or cur is AudioStreamPlayer3D:
			cur.stop()
		for ch in cur.get_children():
			stack.append(ch)

func _apply_live_pose(pos: Vector3, yaw_deg: float, pitch_deg: float, dist: float) -> void:
	if _orbit_cam == null: return
	var cl_pitch := clampf(pitch_deg, -85.0, 85.0)
	var yr := deg_to_rad(yaw_deg)
	var pr := deg_to_rad(cl_pitch)
	var fwd := Vector3(-sin(yr) * cos(pr), -sin(pr), -cos(yr) * cos(pr)).normalized()
	if fwd.length_squared() < 0.001:
		fwd = Vector3.FORWARD
	var use_dist := maxf(dist, 0.5)
	var look := pos + fwd * use_dist
	var up := Vector3.UP if absf(fwd.dot(Vector3.UP)) < 0.995 else Vector3.FORWARD
	_orbit_cam.position = pos
	_orbit_cam.look_at(look, up)
	_orbit_cam.current = true
	_final_cam_pos = pos
	_final_cam_look = look
	_final_yaw_deg = fposmod(yaw_deg, 360.0)
	_final_pitch_deg = cl_pitch
	_flight_dist = use_dist

# Remember the displayed projection while up to two more poses are in flight.
func _remember_view() -> void:
	var size := Vector2(_view_vp().size)
	var origin := _orbit_cam.global_position
	var corner := _orbit_cam.project_position(Vector2.ZERO, 1.0)
	_views[_step] = {
		"eye": _orbit_cam.global_transform, "origin": origin, "ray": corner - origin,
		"dx": _orbit_cam.project_position(Vector2(size.x, 0), 1.0) - corner,
		"dy": _orbit_cam.project_position(Vector2(0, size.y), 1.0) - corner
	}
	if _views.size() > 3: _views.erase(_views.keys()[0])

func _select(cmd: Dictionary) -> void:
	var id := str(cmd.get("highlight_id", ""))
	if cmd.has("uv"):
		var frame := int(cmd.frame)
		if _views.has(frame):
			var view: Dictionary = _views[frame]
			var dir: Vector3 = view.ray + view.dx * float(cmd.uv[0]) + view.dy * float(cmd.uv[1])
			id = _picker.pick(view.eye, view.origin + dir * _orbit_cam.near, view.origin + dir * _orbit_cam.far, str(cmd.drill))
	_selection_request = int(cmd.request)
	if not cmd.has("uv") or not id.is_empty():
		_highlight_id = id
	var result := {"request": cmd.request, "id": id, "frame": _views.keys().back(), "rect": _picker.rect(_orbit_cam, id)}
	print("GROVE_LIVE_SELECT " + JSON.stringify(result))

# The lists stay the same once the world has loaded, so a camera stop sends them only once.
# Watch flights always send them: they add screen boxes, and Grove skips frames of a replaced flight.
func _item_lists(want_items: bool, flight_total: int) -> Dictionary:
	var same := want_items and _items_sent and flight_total < 2
	if want_items and flight_total < 2: _items_sent = true
	if not want_items or same: return {"items_same": same, "items": [], "runtime_items": []}
	return {"items_same": false, "items": _live_items, "runtime_items": _runtime_items}

# Shadows cost the most of all while the camera moves, and are hardest to see then.
func _show_shadows(on: bool) -> void:
	for light in _shadow_lights:
		if is_instance_valid(light) and light.shadow_enabled != on: light.shadow_enabled = on

func _emit_live_frame(seq: int, w: int, h: int, want_items: bool, flight_step: int = 0, flight_total: int = 0) -> void:
	_show_shadows(want_items or _screen)
	var sc := _active_scene()
	var t0 := Time.get_ticks_usec()
	if _live_vp != null:
		var tw := clampi(w, 64, 1920)
		var th := clampi(h, 64, 1080)
		if _live_vp.size != Vector2i(tw, th):
			_live_vp.size = Vector2i(tw, th)
		_live_vp.render_target_update_mode = SubViewport.UPDATE_ONCE
	if _orbit_cam != null:
		_orbit_cam.force_update_transform()
	RenderingServer.force_draw(false)
	var tex := _view_vp().get_texture()
	if tex == null: return
	var img := tex.get_image()
	if img == null or img.is_empty(): return
	if img.get_format() != Image.FORMAT_RGB8:
		img.convert(Image.FORMAT_RGB8)
	var iw := img.get_width()
	var ih := img.get_height()
	var raw := img.get_data()
	var hdr := PackedByteArray()
	hdr.resize(16)
	hdr.encode_u32(0, 0x47525646) # "GRVF"
	hdr.encode_u32(4, seq)
	hdr.encode_u32(8, iw)
	hdr.encode_u32(12, ih)
	var slot := _live_slot
	_live_slot = (_live_slot + 1) % 3
	var raw_tmp := "/home/sandbox/.tmp_slot_%d.raw" % slot
	var raw_path := "/home/sandbox/slot_%d.raw" % slot
	var rf := FileAccess.open(raw_tmp, FileAccess.WRITE)
	if rf == null: return
	rf.store_buffer(hdr)
	rf.store_buffer(raw)
	rf.close()
	DirAccess.rename_absolute(raw_tmp, raw_path)

	var frame_ms := snappedf(float(Time.get_ticks_usec() - t0) / 1000.0, 0.1)
	var fps := snappedf(1000.0 / maxf(frame_ms, 0.1), 0.1)
	var tris := int(Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME))
	var draws := int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME))
	var adapter := RenderingServer.get_video_adapter_name()
	var alow := adapter.to_lower()
	var sw_ren := adapter.is_empty() or ("llvmpipe" in alow) or ("softpipe" in alow) or ("swiftshader" in alow)
	var sc_path := _model_file if _standalone_root != null else (str(sc.scene_file_path) if sc else _scene_path)
	if _picker == null:
		_picker = LivePick.new(sc, _pick_targets, _live_items)
	_remember_view()
	var hrect: Array = _picker.rect(_orbit_cam, _highlight_id)
	# Watch flights can follow a script, scene or group without a selectable row.
	if flight_total >= 2 and (hrect.is_empty() or not _target_items.is_empty()):
		hrect = _project_highlight(_orbit_cam, _live_items)
	if flight_total >= 2 and want_items:
		_project_boxes(_orbit_cam, _live_items)
	var meta := {
		"ok": _level_error.is_empty(),
		"level_error": _level_error,
		"screen_error": _screen_error,
		"scene": sc_path,
		"frame": _step,
		"seq": seq,
		"width": iw,
		"height": ih,
		"png_ok": true,
		"has_items": want_items,
		"highlight_rect": hrect,
		"flight_step": flight_step,
		"target_found": _live_target_found,
		"focus_name": _flight_focus_name if flight_total >= 2 else "",
		"flight_total": flight_total,
		"camera": {
			"yaw": snappedf(_final_yaw_deg, 0.1),
			"pitch": snappedf(_final_pitch_deg, 0.1),
			"dist": snappedf(_flight_dist, 0.01),
			"scene_radius": snappedf(_live_scene_radius, 0.01),
			"pos": [snappedf(_final_cam_pos.x, 0.001), snappedf(_final_cam_pos.y, 0.001), snappedf(_final_cam_pos.z, 0.001)],
			"look": [snappedf(_final_cam_look.x, 0.001), snappedf(_final_cam_look.y, 0.001), snappedf(_final_cam_look.z, 0.001)],
			"target": _target_id,
			"highlight_id": _highlight_id
		},
		"perf": {"fps": fps, "frame_ms": frame_ms, "triangles": tris, "draw_calls": draws, "adapter": adapter, "software_renderer": sw_ren}
	}
	meta.merge(_item_lists(want_items, flight_total))
	var gb_tmp := "/home/sandbox/.tmp_slot_%d.gbytes" % slot
	var gb_path := "/home/sandbox/slot_%d.gbytes" % slot
	var bf := FileAccess.open(gb_tmp, FileAccess.WRITE)
	if bf:
		bf.store_buffer(var_to_bytes(meta))
		bf.close()
		DirAccess.rename_absolute(gb_tmp, gb_path)
	print("GROVE_LIVE_FRAME %d %d %d %d %d %d %d" % [seq, slot, iw, ih, 1 if want_items else 0, flight_step, flight_total])

func _live_apply_frame_cmd(cmd: Dictionary) -> void:
	var sc := _active_scene()
	if sc == null: return
	_live_flight_active = false
	var seq := int(cmd.get("seq", _live_active_seq + 1))
	_live_active_seq = seq
	if _screen:
		_emit_live_frame(seq, _live_w, _live_h, true, 0, 0)
		return
	_target_id = str(cmd.get("target", ""))
	_target_items = cmd.get("target_items", []) if cmd.get("target_items") is Array else []
	_target_scenes = cmd.get("target_scenes", []) if cmd.get("target_scenes") is Array else []
	_target_script = str(cmd.get("target_script", ""))
	_highlight_id = str(cmd.get("highlight_id", ""))
	var tp = cmd.get("target_pos")
	if tp is Array and tp.size() >= 3:
		_has_target_pos = true
		_target_pos = Vector3(float(tp[0]), float(tp[1]), float(tp[2]))
	else:
		_has_target_pos = false
	var fp = cmd.get("from_pos")
	var fl = cmd.get("from_look")
	if fp is Array and fp.size() >= 3 and fl is Array and fl.size() >= 3:
		_has_from_pos = true
		_from_pos = Vector3(float(fp[0]), float(fp[1]), float(fp[2]))
		_has_from_look = true
		_from_look = Vector3(float(fl[0]), float(fl[1]), float(fl[2]))
	else:
		_has_from_pos = true
		_from_pos = _final_cam_pos
		_has_from_look = true
		_from_look = _final_cam_look
	if cmd.has("yaw"): _yaw_deg = float(cmd.get("yaw", _final_yaw_deg))
	if cmd.has("pitch"): _pitch_deg = float(cmd.get("pitch", _final_pitch_deg))
	_dist = float(cmd.get("dist", 0.0))
	_manual_orbit = bool(cmd.get("manual_orbit", false))
	_use_game_cam = bool(cmd.get("game_camera", false))
	var ff := maxi(0, int(cmd.get("flight_frames", 0)))
	var cw := clampi(int(cmd.get("crisp_w", _live_w)), 64, 1920)
	var ch := clampi(int(cmd.get("crisp_h", _live_h)), 64, 1080)
	var mw := clampi(int(cmd.get("move_w", _live_flight_w)), 64, 1920)
	var mh := clampi(int(cmd.get("move_h", _live_flight_h)), 64, 1080)
	if ff >= 2:
		_prepare_flight(sc, _live_items)
		_live_flight_active = true
		_live_flight_seq = seq
		_live_flight_step = 0
		_live_flight_total = ff
		_live_flight_move_w = mw
		_live_flight_move_h = mh
		_live_flight_crisp_w = cw
		_live_flight_crisp_h = ch
		_step_live_flight()
	else:
		_flight_target_item = {}
		_setup_orbit_camera(sc, _live_items)
		_emit_live_frame(seq, cw, ch, true, 0, 0)

func _step_live_flight() -> void:
	if not _live_flight_active: return
	_live_flight_step += 1
	var total := maxi(2, _live_flight_total)
	var u := float(_live_flight_step - 1) / float(total - 1)
	_apply_flight_camera(u)
	var is_last := _live_flight_step >= total
	var w := _live_flight_crisp_w if is_last else _live_flight_move_w
	var h := _live_flight_crisp_h if is_last else _live_flight_move_h
	_emit_live_frame(_live_flight_seq, w, h, is_last, _live_flight_step, total)
	if is_last:
		_live_flight_active = false

func _live_quit() -> void:
	if _quitting: return
	_quitting = true
	RenderingServer.render_loop_enabled = true
	if _live_vp != null and is_instance_valid(_live_vp):
		_live_vp.free()
		_live_vp = null
	quit(0)

# Loads the changed game in this process. The game's autoloads stay as the last world
# left them. Every variable here starts again, except the input from Grove, the frame
# numbers and the list of autoloads.
func _live_reload(cmd: Dictionary) -> void:
	for node in root.get_children():
		if node not in _autoloads: node.free()
	var fresh := _fresh.duplicate(true)
	for key in fresh:
		if key in ["_live_mutex", "_live_stdin_thread", "_live_pending_pose", "_live_cmd_queue", "_live_eof", "_live_slot", "_selection_request", "_step", "_autoloads"]: continue
		set(key, fresh[key])
	_read_args(PackedStringArray(cmd.args))
	_live_active_seq = int(cmd.seq)
	root.disable_3d = false
	RenderingServer.render_loop_enabled = true
	var files := {}
	_read_game_files("res://", files)
	# Scripts hold on to the scenes they preload. Forget those, and the meshes and
	# materials inside them, so that the scripts load them again from the new files.
	var part := RegEx.create_from_string("\\[sub_resource [^\\]]*\\bid=\"([^\"]+)\"")
	for path in files:
		if path.get_extension() not in ["tscn", "tres"]: continue
		_forget_resource(path)
		for found in part.search_all(files[path]): _forget_resource(path + "::" + found.get_string(1))
	for path in files.keys():
		if path.ends_with(".tres"): files.erase(path)
	for path in ScriptOrder.parents_first(ScriptOrder.read_links(files)):
		ResourceLoader.load(path, "GDScript", ResourceLoader.CACHE_MODE_IGNORE)

func _read_game_files(dir: String, files: Dictionary) -> void:
	for file in DirAccess.get_files_at(dir):
		if file.get_extension() in ["gd", "uid", "tscn", "tres"]:
			files[dir.path_join(file)] = FileAccess.get_file_as_string(dir.path_join(file))
	for sub in DirAccess.get_directories_at(dir):
		_read_game_files(dir.path_join(sub), files)

func _forget_resource(path: String) -> void:
	var old := ResourceLoader.get_cached_ref(path)
	if old != null: old.resource_path = ""

func _live_process() -> bool:
	if _quitting:
		return true
	if not _started:
		_started = true
		_start_msec = Time.get_ticks_msec()
		# Pause SceneTree BEFORE loading the scene so _ready() and call_deferred()
		# build the world normally while _process() / _physics_process() / Tweens
		# never advance even one frame of game rules. Timers ignore the pause, and the
		# first frame's delta includes the load time, so stop the clock here too.
		paused = true
		Engine.time_scale = 0.0
		if _autoloads.is_empty(): _autoloads = root.get_children()
		if not _model_file.is_empty():
			if not _load_standalone_model(_model_file):
				var msg := "could not load standalone model %s." % _model_file
				print("GROVE_LIVE_ERROR " + msg)
				printerr("GROVE_VIEW_ERROR: " + msg)
				quit(3)
				return true
			return false
		var target := _scene_path if not _scene_path.is_empty() else str(ProjectSettings.get_setting("application/run/main_scene", ""))
		if target.is_empty():
			var msg := "no scene specified and no main_scene configured."
			print("GROVE_LIVE_ERROR " + msg)
			printerr("GROVE_VIEW_ERROR: " + msg)
			quit(2)
			return true
		var packed: PackedScene = ResourceLoader.load(target, "PackedScene", ResourceLoader.CACHE_MODE_IGNORE)
		var err := change_scene_to_packed(packed) if packed != null else ERR_CANT_OPEN
		if err != OK:
			var msg := "could not load scene %s (err %d)." % [target, err]
			print("GROVE_LIVE_ERROR " + msg)
			printerr("GROVE_VIEW_ERROR: " + msg)
			quit(3)
			return true
		return false

	var sc := _active_scene()
	if sc == null:
		return false
	if _screen and not _level_call_done:
		# Lay menus out at the view size when the game sets no size of its own.
		if root.content_scale_mode == Window.CONTENT_SCALE_MODE_DISABLED or root.content_scale_size == Vector2i.ZERO:
			root.content_scale_mode = Window.CONTENT_SCALE_MODE_CANVAS_ITEMS
			root.content_scale_size = Vector2i(_live_w, _live_h)
		root.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_KEEP
		# Draw text and edges for the view's size, not for this process's tiny window.
		root.oversampling_override = float(_live_h) / root.content_scale_size.y
		if not _screen_calls_checked:
			_screen_calls_checked = true
			_check_screen_calls(sc)
			_screen_call_ms = Time.get_ticks_msec()
			# Let the game run while its screen opens; the freeze below stops it again.
			paused = false
			Engine.time_scale = 1.0
			return false
		# Run the calls one at a time with the game drawing in between, so a screen
		# the game fades or wipes in arrives as the game draws it, not mid-fade.
		var now_ms := Time.get_ticks_msec()
		if _screen_call_next < _screen_calls.size():
			if now_ms - _screen_call_ms >= 450:
				sc.call(str(_screen_calls[_screen_call_next]))
				_screen_call_next += 1
				_screen_call_ms = now_ms
				for ci in sc.find_children("*", "CanvasItem", true, false):
					ci.queue_redraw()
			return false
		if now_ms - _screen_call_ms >= 500:
			paused = true
			Engine.time_scale = 0.0
			_level_call_done = true
		return false
	if not _level_call.is_empty() and not _level_call_done:
		_apply_level_call(sc)
		_has_game_cam = false
		if not _level_error.is_empty():
			var err_meta := {"ok": false, "level_error": _level_error, "scene": _scene_path}
			var bf := FileAccess.open("/home/sandbox/slot_0.gbytes", FileAccess.WRITE)
			if bf:
				bf.store_buffer(var_to_bytes(err_meta))
				bf.close()
			print("GROVE_LIVE_ERROR LEVEL: " + _level_error)
			quit(4)
			return true
		return false

	_step += 1
	if not _cam_ready:
		# Freeze rules immediately so _process / _physics_process / tweens never advance
		# during the settle frame, while still letting deferred builders and meshes settle.
		_freeze_game_rules(sc)
		_live_settled_frames += 1
		if _live_settled_frames < 2:
			return false
		_freeze_game_rules(sc)
		_cam_ready = true
		_capture_initial_game_cam(sc)
		if _screen:
			_screen_cam = _find_game_camera(sc)
		_live_items = _collect_items(sc)
		var focus := _find_focus_box(sc, _live_items)
		var fg_box: AABB = focus.box
		_live_target_found = not focus.whole_scene
		var fg_rad := clampf(fg_box.size.length() * 0.5, 2.0, 200.0)
		var world_rad := fg_rad
		if sc is Node3D:
			var all_ab := _node_aabb(sc)
			if all_ab.found:
				world_rad = maxf(world_rad, all_ab.box.size.length() * 0.5)
		_live_scene_radius = fg_rad
		_live_has_3d = _scene_has_3d_geometry(sc)
		if _live_has_3d or _screen:
			var msaa := root.msaa_3d
			_live_vp = SubViewport.new()
			_live_vp.name = "_GroveLiveVP"
			_live_vp.own_world_3d = false
			_live_vp.msaa_3d = msaa
			_live_vp.size = Vector2i(_live_w, _live_h)
			_live_vp.render_target_update_mode = SubViewport.UPDATE_ONCE
			root.disable_3d = true
			root.add_child(_live_vp)
			if _screen:
				_share_screen_canvas(sc)
		else:
			DisplayServer.window_set_size(Vector2i(_live_w, _live_h))
		if _live_has_3d and not _screen and sc.find_children("*", "Light3D", true, false).is_empty():
			_fill_light = DirectionalLight3D.new()
			_fill_light.name = "_GrovePreviewLight"
			_fill_light.rotation_degrees = Vector3(-42.0, 28.0, 0.0)
			_fill_light.light_energy = 1.15
			root.add_child(_fill_light)
		_shadow_lights = root.find_children("*", "Light3D", true, false).filter(func(light): return light.shadow_enabled)
		var cam := _ensure_orbit_camera(sc)
		cam.far = maxf(500.0, world_rad * 6.0)
		cam.near = clampf(fg_rad * 0.002, 0.05, 0.35)
		if _hide_ui:
			_hide_2d_overlays(sc)
		if _keep_camera and _has_init_cam_pos:
			_apply_live_pose(_init_cam_pos, _yaw_deg, _pitch_deg, _dist if _dist > 0.0 else maxf(fg_rad * 1.4, 4.0))
		elif _flight_frames >= 2 and not _screen:
			_prepare_flight(sc, _live_items)
			_live_flight_active = true
			_live_flight_seq = _live_active_seq
			_live_flight_step = 0
			_live_flight_total = _flight_frames
			_live_flight_move_w = _live_flight_w
			_live_flight_move_h = _live_flight_h
			_live_flight_crisp_w = _live_w
			_live_flight_crisp_h = _live_h
		else:
			_setup_orbit_camera(sc, _live_items)
		_match_screen_camera()
		_freeze_game_rules(sc)
		RenderingServer.render_loop_enabled = false
		if _live_flight_active:
			_step_live_flight()
		else:
			_emit_live_frame(_live_active_seq, _live_w, _live_h, true, 0, 0)
		return false

	_live_mutex.lock()
	var is_eof := _live_eof
	var cmd := {}
	if not _live_cmd_queue.is_empty():
		cmd = _live_cmd_queue.pop_front()
	var pose_cmd := _live_pending_pose
	if cmd.is_empty():
		_live_pending_pose = {}
	_live_mutex.unlock()

	if is_eof:
		_live_quit()
		return true

	if not cmd.is_empty():
		_live_last_cmd_ms = Time.get_ticks_msec()
		var op := str(cmd.get("op", ""))
		if op == "quit":
			_live_quit()
			return true
		if op == "reload":
			_live_reload(cmd)
			return false
		if op == "frame":
			_live_apply_frame_cmd(cmd)
			return false
		if op == "flight_next":
			if _live_flight_active and int(cmd.get("seq", _live_flight_seq)) == _live_flight_seq:
				_step_live_flight()
			return false
		if op == "pick":
			_live_flight_active = false
			var pseq := int(cmd.get("seq", _live_active_seq + 1))
			_live_active_seq = pseq
			_emit_live_frame(pseq, clampi(int(cmd.get("w", _live_w)), 64, 1920), clampi(int(cmd.get("h", _live_h)), 64, 1080), true, 0, 0)
			return false
		if op == "select":
			_select(cmd)
			return false
		if op == "targets":
			_pick_targets_path = "/home/sandbox/pick_targets.json"
			_read_pick_targets()
			_picker = LivePick.new(sc, _pick_targets, _live_items)
			return false

	if not pose_cmd.is_empty():
		_live_last_cmd_ms = Time.get_ticks_msec()
		_live_flight_active = false
		var pseq := int(pose_cmd.get("seq", _live_active_seq + 1))
		_live_active_seq = pseq
		var pa = pose_cmd.get("pos", [_final_cam_pos.x, _final_cam_pos.y, _final_cam_pos.z])
		var pos := Vector3(float(pa[0]), float(pa[1]), float(pa[2])) if (pa is Array and pa.size() >= 3) else _final_cam_pos
		var yaw := float(pose_cmd.get("yaw", _final_yaw_deg))
		var pitch := float(pose_cmd.get("pitch", _final_pitch_deg))
		var dist := float(pose_cmd.get("dist", _flight_dist))
		# Camera input already in flight can still carry the previous selection.
		if int(pose_cmd.get("selection", 0)) >= _selection_request:
			_highlight_id = str(pose_cmd.get("highlight_id", ""))
		_apply_live_pose(pos, yaw, pitch, dist)
		var pw := clampi(int(pose_cmd.get("w", _live_flight_w)), 64, 1920)
		var ph := clampi(int(pose_cmd.get("h", _live_flight_h)), 64, 1080)
		var want_items := bool(pose_cmd.get("want_items", false))
		_emit_live_frame(pseq, pw, ph, want_items, 0, 0)
		return false

	OS.delay_msec(1 if (Time.get_ticks_msec() - _live_last_cmd_ms) < 400 else 16)
	return false

func _process(_dt: float) -> bool:
	if _live:
		return _live_process()
	if _quitting:
		return false
	if not _started:
		_started = true
		_start_msec = Time.get_ticks_msec()
		if not _model_file.is_empty():
			if not _load_standalone_model(_model_file):
				printerr("GROVE_VIEW_ERROR: could not load standalone model %s." % _model_file)
				quit(3)
				return true
			return false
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

	var sc := _active_scene()
	if not _level_call.is_empty() and not _level_call_done and sc != null:
		_apply_level_call(sc)
		_has_game_cam = false
		return false
	_step += 1
	if _hide_ui and sc != null:
		_hide_2d_overlays(sc)
	if not _cam_ready and sc != null:
		_cam_ready = true
		if sc.find_children("*", "Light3D", true, false).is_empty():
			_fill_light = DirectionalLight3D.new()
			_fill_light.name = "_GrovePreviewLight"
			_fill_light.rotation_degrees = Vector3(-42.0, 28.0, 0.0)
			_fill_light.light_energy = 1.15
			root.add_child(_fill_light)
		var items_init := _collect_items(sc)
		if _flight_frames >= 2:
			_flight_items_cache = items_init
			_prepare_flight(sc, items_init)
			_apply_flight_camera(0.0)
		else:
			_setup_orbit_camera(sc, items_init)

	# Flight mode: smoothly glide camera across _flight_frames frames, saving each frame to seq/.
	if _flight_frames >= 2 and _cam_ready and sc != null:
		var f_idx := _step - 1 # 1.._flight_frames (capture after frame 1 renders pose 0)
		if f_idx >= 1 and f_idx <= _flight_frames:
			if f_idx == 1 or f_idx == _flight_frames:
				_flight_items_cache = _collect_items(sc)
			var items_now: Array = _flight_items_cache
			var hrect := _project_highlight(_orbit_cam, items_now)
			if not _out_seq_dir.is_empty():
				var fn := "frame_%03d.%s" % [f_idx, _seq_format]
				var sp := _out_seq_dir.path_join(fn)
				if _save_frame(sp, _seq_format):
					_shot_paths.append(sp)
					_flight_meta.append({
						"file": fn,
						"highlight_rect": hrect,
						"cam_pos": [snappedf(_final_cam_pos.x, 0.001), snappedf(_final_cam_pos.y, 0.001), snappedf(_final_cam_pos.z, 0.001)],
						"cam_look": [snappedf(_final_cam_look.x, 0.001), snappedf(_final_cam_look.y, 0.001), snappedf(_final_cam_look.z, 0.001)]
					})
			if f_idx < _flight_frames:
				_apply_flight_camera(float(f_idx) / float(maxi(1, _flight_frames - 1)))
				# Checkpoint metadata periodically in case a game script quits early.
				if f_idx == 2 or (f_idx % 5) == 0:
					_project_boxes(_orbit_cam, items_now)
					_write_payload(items_now, false)
				return false
			_project_boxes(_orbit_cam, items_now)
			var png_ok := false
			if not _out_png.is_empty():
				png_ok = _save_png(_out_png)
			_write_payload(items_now, png_ok)
			_quitting = true
			return false
		return false

	if _step == _frames - 1 and sc != null:
		var items_pre := _collect_items(sc)
		_setup_orbit_camera(sc, items_pre)
		return false

	if _seq_every > 0 and not _out_seq_dir.is_empty() and _step < _frames and (_step % _seq_every) == 0:
		_shot_idx += 1
		var sp := _out_seq_dir.path_join("frame_%03d.%s" % [_shot_idx, _seq_format])
		if _save_frame(sp, _seq_format): _shot_paths.append(sp)

	if _step >= _frames:
		var items := _collect_items(sc)
		var cam := _setup_orbit_camera(sc, items)
		_project_boxes(cam, items)
		items.append_array(_collect_batched_targets(sc, cam))
		var png_ok := false
		if not _out_png.is_empty():
			png_ok = _save_png(_out_png)
		_write_payload(items, png_ok)
		# Let --quit-after end Main::iteration cleanly at the frame boundary (avoids Mesa Wayland EGL quit deadlock).
		_quitting = true
		return false
	return false
