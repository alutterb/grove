extends SceneTree
## Runs inside the closed bwrap box (headless) to verify a free-made Godot
## project boots cleanly and discover items created at boot (run-first!),
## including the creator script:line for each procedurally added node.

const SKIP_3D_TYPES := ["Camera3D", "DirectionalLight3D", "OmniLight3D", "SpotLight3D", "WorldEnvironment", "CollisionShape3D", "AnimationPlayer", "AudioStreamPlayer", "AudioStreamPlayer3D", "Timer"]
const GENERIC_NAMES := ["Node", "Node2D", "Node3D", "MeshInstance3D", "StaticBody3D", "CharacterBody3D", "RigidBody3D", "Area3D", "CanvasLayer", "Control", "ColorRect", "Label", "Panel", "PanelContainer"]

var _started := false
var _frames := 0
var _max_frames := 8
var _runtime_items := []
var _seen_nodes := {}
var _scene_override := ""
var _out_path := ""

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
		i += 1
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
	if nm.begins_with("@") or nm.begins_with("_Grove"):
		return
	var gid := _node_gid(node)
	var sc_path := str(node.scene_file_path)
	if gid.is_empty() and _inside_instanced_scene(node):
		return
	var creator := _creator_from_stack()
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

func _emit_and_quit(payload: Dictionary, code: int) -> void:
	var s := JSON.stringify(payload)
	if not _out_path.is_empty():
		var f := FileAccess.open(_out_path, FileAccess.WRITE)
		if f:
			f.store_string(s)
			f.close()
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
