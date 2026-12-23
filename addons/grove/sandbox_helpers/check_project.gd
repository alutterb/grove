extends SceneTree
## Runs inside the closed bwrap box (headless) to verify a free-made Godot
## project boots cleanly and discover items created at boot (run-first!),
## including the creator script:line for each procedurally added node.

const SKIP_3D_TYPES := ["Camera3D", "DirectionalLight3D", "OmniLight3D", "SpotLight3D", "WorldEnvironment", "CollisionShape3D", "AnimationPlayer", "AudioStreamPlayer", "AudioStreamPlayer3D", "Timer"]
const GENERIC_NAMES := ["Node", "Node2D", "Node3D", "MeshInstance3D", "StaticBody3D", "CharacterBody3D", "RigidBody3D", "Area3D", "CanvasLayer", "Control", "ColorRect", "Label", "Panel", "PanelContainer"]
const MAX_RICH_NODES := 600

var _started := false
var _frames := 0
var _max_frames := 8
var _runtime_items := []
var _seen_nodes := {}
var _creator_by_id := {}
var _scene_override := ""
var _out_path := ""
var _rich_mode := false
var _level_calls_path := ""
var _level_specs := []
var _level_idx := -1
var _level_wait := 0
var _rich_levels := []
var _id_re := RegEx.create_from_string("^[A-Za-z_][A-Za-z0-9_]*$")

func _init() -> void:
	var args := OS.get_cmdline_user_args()
	var i := 0
	while i < args.size():
		if args[i] == "--frames" and i + 1 < args.size():
			_max_frames = maxi(2, int(args[i + 1])); i += 1
		elif args[i] == "--scene" and i + 1 < args.size():
			_scene_override = args[i + 1]; i += 1
		elif args[i] == "--out" and i + 1 < args.size():
			_out_path = args[i + 1]; i += 1
		elif args[i] == "--rich":
			_rich_mode = true
		elif args[i] == "--level-calls" and i + 1 < args.size():
			_level_calls_path = args[i + 1]; i += 1
		i += 1
	if _rich_mode and not _level_calls_path.is_empty() and FileAccess.file_exists(_level_calls_path):
		var f := FileAccess.open(_level_calls_path, FileAccess.READ)
		if f:
			var parsed = JSON.parse_string(f.get_as_text())
			f.close()
			if parsed is Array:
				_level_specs = parsed
	node_added.connect(_on_node_added)

func _node_gid(node: Node) -> String:
	for k in ["grove_id", "character_id", "item_id"]:
		if node.has_meta(k):
			var v := str(node.get_meta(k, "")).strip_edges()
			if not v.is_empty(): return v
	return ""

func _inside_instanced_scene(node: Node) -> bool:
	var p := node.get_parent()
	while p != null and p != root and p != current_scene:
		if not str(p.scene_file_path).is_empty():
			return true
		p = p.get_parent()
	return false

func _node_anims(node: Node) -> Array:
	var out := []
	for child in node.get_children():
		if child is AnimationPlayer:
			for nm in child.get_animation_list():
				var s := str(nm)
				if s != "RESET" and s not in out: out.append(s)
	return out

func _creator_from_stack() -> String:
	for frame in get_stack():
		var src := str(frame.get("source", ""))
		if src.is_empty() or src.ends_with("check_project.gd"):
			continue
		return "%s:%d" % [src, int(frame.get("line", 0))]
	return ""

func _on_node_added(node: Node) -> void:
	if not _started or node == root or node == current_scene or _seen_nodes.has(node):
		return
	var nm := str(node.name)
	if nm.begins_with("_Grove"):
		return
	var creator := _creator_from_stack()
	if not creator.is_empty():
		_creator_by_id[node.get_instance_id()] = creator
	if nm.begins_with("@"):
		return
	var gid := _node_gid(node)
	var sc_path := str(node.scene_file_path)
	if gid.is_empty() and _inside_instanced_scene(node):
		return
	var is_named_custom := not (nm in GENERIC_NAMES)
	var track := false
	if not gid.is_empty() or not sc_path.is_empty():
		track = true
	elif node is Node3D and not (node.get_class() in SKIP_3D_TYPES) and (is_named_custom or not creator.is_empty()):
		track = true
	elif (node is Label or node is Control) and is_named_custom and not creator.is_empty():
		track = true
	if not track:
		return
	_seen_nodes[node] = true
	var scr: Script = node.get_script()
	var rec := {
		"grove_id": gid,
		"name": str(node.get_meta("display_name", nm)) if node.has_meta("display_name") else nm,
		"node_name": nm,
		"type": node.get_class(),
		"scene": sc_path,
		"script": str(scr.resource_path) if scr != null else "",
		"creator": creator,
		"place": str(current_scene.scene_file_path) if current_scene else "",
		"path": str(current_scene.get_path_to(node)) if current_scene and current_scene.is_ancestor_of(node) else "",
		"animations": _node_anims(node)
	}
	if node is Node3D:
		var p: Vector3 = node.position
		rec.pos = [snappedf(p.x, 0.001), snappedf(p.y, 0.001), snappedf(p.z, 0.001)]
	_runtime_items.append(rec)

func _has_skeleton_child(node: Node) -> bool:
	for ch in node.get_children():
		if ch is Skeleton3D:
			return true
	return false

func _node_bounds(node: Node3D) -> Dictionary:
	var box := AABB()
	var found := false
	var stack := [node]
	while not stack.is_empty():
		var cur: Node = stack.pop_back()
		if cur is MeshInstance3D and cur.mesh != null:
			var b: AABB = cur.global_transform * cur.get_aabb()
			box = b if not found else box.merge(b)
			found = true
		elif cur is MultiMeshInstance3D and cur.multimesh != null and cur.multimesh.instance_count > 0:
			var mb: AABB = cur.global_transform * cur.get_aabb()
			if mb.size.length_squared() > 0.0001:
				box = mb if not found else box.merge(mb)
				found = true
		elif cur is CSGShape3D:
			var cb: AABB = cur.global_transform * cur.get_aabb()
			if cb.size.length_squared() > 0.0001:
				box = cb if not found else box.merge(cb)
				found = true
		for ch in cur.get_children():
			stack.append(ch)
	return {"found": found, "box": box}

func _summarize_parts(node: Node) -> Array:
	var parts := []
	for ch in node.get_children():
		var nm := str(ch.name)
		if nm.begins_with("@") or nm.begins_with("_Grove"):
			continue
		parts.append({"name": nm, "type": ch.get_class()})
		if parts.size() >= 16:
			break
	return parts

func _is_mesh_only_prop(node: Node) -> bool:
	if node.get_class() != "Node3D":
		return false
	var chs := node.get_children()
	if chs.is_empty():
		return false
	var has_mesh := false
	for ch in chs:
		if not str(ch.scene_file_path).is_empty() or ch.get_script() != null or ch is Label3D:
			return false
		if ch is CharacterBody3D or ch is RigidBody3D or ch is Area3D or ch is StaticBody3D:
			return false
		if ch is Node3D and chs.size() > 1 and ch.position.length() > 2.5:
			return false
		if ch is MeshInstance3D or ch is MultiMeshInstance3D or ch is CSGShape3D:
			has_mesh = true
		elif ch is CollisionShape3D or ch is Light3D or ch is AudioStreamPlayer3D:
			pass
		elif not _is_mesh_only_prop(ch):
			return false
	return has_mesh

func _collect_rich_nodes(node: Node, rel_path: String, parent_path: String, out: Array) -> void:
	if out.size() >= MAX_RICH_NODES or node == null:
		return
	var nm := str(node.name)
	if nm.begins_with("_Grove"):
		return
	var scr: Script = node.get_script()
	var sc_path := str(node.scene_file_path)
	var has_skel := _has_skeleton_child(node)
	if nm.begins_with("@") and not (has_skel or scr != null or not sc_path.is_empty() or node is Label3D or node is MeshInstance3D or node is CSGShape3D or node is CharacterBody3D or node is RigidBody3D or node is StaticBody3D):
		for ch in node.get_children():
			var cnm := str(ch.name)
			var cpath := cnm if rel_path.is_empty() else (rel_path + "/" + cnm)
			_collect_rich_nodes(ch, cpath, rel_path, out)
		return
	var is_inst := not rel_path.is_empty() and not sc_path.is_empty()
	var is_body := node is CharacterBody3D or node is CharacterBody2D or node is RigidBody3D or node is StaticBody3D or node is Area3D
	var is_prop_grp := (not rel_path.is_empty()) and _is_mesh_only_prop(node)
	var collapse_children := (not rel_path.is_empty()) and (has_skel or is_inst or is_body or is_prop_grp)
	var rec := {
		"path": rel_path,
		"parent_path": parent_path,
		"name": nm,
		"display_name": str(node.get_meta("display_name", "")).strip_edges() if node.has_meta("display_name") else "",
		"type": node.get_class(),
		"scene": sc_path,
		"script": str(scr.resource_path) if scr != null else "",
		"grove_id": _node_gid(node),
		"creator": str(_creator_by_id.get(node.get_instance_id(), "")),
		"animations": _node_anims(node),
		"has_skeleton": has_skel
	}
	if node is Node3D:
		var p: Vector3 = node.global_position
		rec.pos = [snappedf(p.x, 0.001), snappedf(p.y, 0.001), snappedf(p.z, 0.001)]
		rec.visible = node.visible
		if collapse_children or node is MeshInstance3D or node is MultiMeshInstance3D or node is CSGShape3D or node is Label3D:
			var nb := _node_bounds(node)
			if nb.found:
				var b: AABB = nb.box
				rec.aabb_min = [snappedf(b.position.x, 0.001), snappedf(b.position.y, 0.001), snappedf(b.position.z, 0.001)]
				rec.aabb_max = [snappedf(b.end.x, 0.001), snappedf(b.end.y, 0.001), snappedf(b.end.z, 0.001)]
	elif node is Node2D:
		var p2: Vector2 = node.global_position
		rec.pos = [snappedf(p2.x, 0.001), snappedf(p2.y, 0.001), 0.0]
		rec.visible = node.visible
	if node is Label3D:
		rec.label_text = str(node.text).strip_edges()
	elif node is Label:
		rec.label_text = str(node.text).strip_edges()
	elif node is AudioStreamPlayer or node is AudioStreamPlayer3D or node is AudioStreamPlayer2D:
		if node.stream != null:
			rec.audio_stream = str(node.stream.resource_path)
	if node is MultiMeshInstance3D and node.multimesh != null:
		rec.multimesh_count = int(node.multimesh.instance_count)
	if collapse_children:
		rec.parts = _summarize_parts(node)
	out.append(rec)
	for ch in node.get_children():
		var cnm := str(ch.name)
		var cpath := cnm if rel_path.is_empty() else (rel_path + "/" + cnm)
		if collapse_children:
			if not _node_gid(ch).is_empty():
				_collect_rich_nodes(ch, cpath, rel_path, out)
		else:
			_collect_rich_nodes(ch, cpath, rel_path, out)

func _capture_level_snapshot(spec: Dictionary) -> Dictionary:
	var sc := current_scene
	if sc == null:
		return {"id": str(spec.get("id", "main")), "ok": false, "error": "No active scene.", "nodes": []}
	var nodes := []
	_collect_rich_nodes(sc, "", "", nodes)
	return {
		"id": str(spec.get("id", "main")),
		"name": str(spec.get("name", sc.name)),
		"ok": true,
		"scene": str(sc.scene_file_path),
		"root_name": str(sc.name),
		"nodes": nodes
	}

func _activate_level_spec(spec: Dictionary) -> Dictionary:
	var src := str(spec.get("source", "scene"))
	var want_scene := str(spec.get("scene", ""))
	if src == "scene" and not want_scene.is_empty():
		var cur_p := str(current_scene.scene_file_path) if current_scene != null else ""
		if cur_p != want_scene:
			var err := change_scene_to_file(want_scene)
			if err != OK:
				return {"ok": false, "error": "Could not load scene %s (err %d)." % [want_scene, err]}
		return {"ok": true}
	if src == "method":
		var method := str(spec.get("method", "")).strip_edges()
		if method.is_empty() or _id_re.search(method) == null:
			return {"ok": false, "error": "Invalid level loader method name."}
		var main_sc := want_scene if not want_scene.is_empty() else str(ProjectSettings.get_setting("application/run/main_scene", ""))
		if current_scene == null or (not main_sc.is_empty() and str(current_scene.scene_file_path) != main_sc):
			if not main_sc.is_empty():
				var err := change_scene_to_file(main_sc)
				if err != OK:
					return {"ok": false, "error": "Could not reload main scene %s (err %d)." % [main_sc, err]}
				return {"ok": true, "need_retry": true}
		var target: Node = null
		if current_scene != null and current_scene.has_method(method):
			target = current_scene
		elif current_scene != null:
			for ch in current_scene.get_children():
				if ch.has_method(method):
					target = ch
					break
		if target == null:
			return {"ok": false, "error": "Level loader method '%s' was not found on the active scene." % method}
		var arg_type := str(spec.get("arg_type", "none"))
		if arg_type == "int":
			target.call(method, int(spec.get("arg", 0)))
		elif arg_type == "string":
			target.call(method, str(spec.get("arg", "")))
		else:
			target.call(method)
		return {"ok": true}
	return {"ok": true}

func _emit_and_quit(payload: Dictionary, code: int) -> void:
	var s := JSON.stringify(payload)
	if not _out_path.is_empty():
		var f := FileAccess.open(_out_path, FileAccess.WRITE)
		if f:
			f.store_string(s)
			f.close()
	if not _rich_mode:
		print("GROVE_CHECK_JSON ", s)
	printerr("GROVE_CHECK_QUIT")
	quit(code)

func _process(_dt: float) -> bool:
	if not _started:
		_started = true
		var main_scene := _scene_override if not _scene_override.is_empty() else str(ProjectSettings.get_setting("application/run/main_scene", ""))
		if main_scene.is_empty():
			_emit_and_quit({"ok": false, "error": "project.godot has no application/run/main_scene."}, 2)
			return true
		var err := change_scene_to_file(main_scene)
		if err != OK:
			_emit_and_quit({"ok": false, "error": "Could not load %s (err %d)." % [main_scene, err], "main_scene": main_scene}, 3)
			return true
		return false
	_frames += 1
	if _rich_mode:
		if _level_specs.is_empty():
			if _frames >= _max_frames:
				var snap := _capture_level_snapshot({"id": "main", "name": str(current_scene.name) if current_scene else "Main"})
				_emit_and_quit({
					"ok": true,
					"main_scene": str(current_scene.scene_file_path) if current_scene else "",
					"frames": _frames,
					"levels": [snap],
					"runtime_items": _runtime_items
				}, 0)
				return true
			return false
		if _level_idx < 0:
			if _frames < 2:
				return false
			_level_idx = 0
			_level_wait = 0
		while _level_idx < _level_specs.size():
			var spec: Dictionary = _level_specs[_level_idx] if _level_specs[_level_idx] is Dictionary else {}
			if _level_wait == 0:
				var act := _activate_level_spec(spec)
				if act.get("need_retry", false):
					return false
				if not act.get("ok", false):
					_rich_levels.append({"id": str(spec.get("id", "level_%d" % _level_idx)), "name": str(spec.get("name", "")), "ok": false, "error": str(act.get("error", "")), "nodes": [], "markers": [], "bindings": [], "rects": []})
					_level_idx += 1
					continue
				_level_wait = 1
				return false
			_level_wait += 1
			if _level_wait < 4:
				return false
			_rich_levels.append(_capture_level_snapshot(spec))
			_level_idx += 1
			_level_wait = 0
		_emit_and_quit({
			"ok": true,
			"main_scene": str(ProjectSettings.get_setting("application/run/main_scene", "")),
			"frames": _frames,
			"levels": _rich_levels,
			"runtime_items": _runtime_items
		}, 0)
		return true
	if _frames >= _max_frames:
		# Refresh animations/positions after _ready() finishes populating children.
		for node in _seen_nodes:
			if not is_instance_valid(node): continue
			for rec in _runtime_items:
				if str(rec.get("node_name", "")) == str(node.name) and str(rec.get("type", "")) == node.get_class():
					if rec.animations.is_empty():
						rec.animations = _node_anims(node)
					if node is Node3D:
						var p: Vector3 = node.global_position
						rec.pos = [snappedf(p.x, 0.001), snappedf(p.y, 0.001), snappedf(p.z, 0.001)]
					break
		_emit_and_quit({
			"ok": true,
			"main_scene": str(current_scene.scene_file_path) if current_scene else "",
			"frames": _frames,
			"runtime_items": _runtime_items
		}, 0)
		return true
	return false
