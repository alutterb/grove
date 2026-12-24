extends SceneTree
## Runs headless inside the closed bwrap box to inspect every .tscn and .scn
## scene in /work without Grove's host editor ever calling ResourceLoader.load.
## Instantiates each PackedScene off-tree (so _ready() does not execute) and
## writes plain JSON (node names, IDs, types, positions, scripts, animations).

const IGNORED_TOP := [".godot", ".grove_logs", ".grove_ref"]

var _out_path := ""

func _init() -> void:
	var args := OS.get_cmdline_user_args()
	for i in args.size():
		if args[i] == "--out" and i + 1 < args.size():
			_out_path = args[i + 1]
	var scenes := {}
	var errors := []
	var rels := []
	_walk_scenes("res://", "", rels)
	rels.sort()
	for rel in rels:
		var res_path: String = "res://" + str(rel)
		var packed := ResourceLoader.load(res_path, "", ResourceLoader.CACHE_MODE_IGNORE)
		if packed == null or not packed is PackedScene:
			errors.append("Could not load scene %s" % res_path)
			continue
		var inst: Node = packed.instantiate()
		if inst == null:
			errors.append("Could not instantiate scene %s" % res_path)
			continue
		var nodes := []
		_collect_nodes(inst, "", rel, true, nodes)
		scenes[rel] = {"scene": rel, "nodes": nodes}
		inst.free()
	var payload := {"ok": true, "scenes": scenes, "errors": errors}
	var json_str := JSON.stringify(payload)
	if not _out_path.is_empty():
		var f := FileAccess.open(_out_path, FileAccess.WRITE)
		if f:
			f.store_string(json_str)
			f.close()
	else:
		print("GROVE_INDEX_JSON ", json_str)
	quit(0)

func _walk_scenes(base: String, rel_prefix: String, out: Array) -> void:
	var cur := base if rel_prefix.is_empty() else base.path_join(rel_prefix)
	var d := DirAccess.open(cur)
	if d == null: return
	d.include_hidden = false
	for sub in d.get_directories():
		if sub in [".", ".."]: continue
		if rel_prefix.is_empty() and sub in IGNORED_TOP: continue
		var next := sub if rel_prefix.is_empty() else (rel_prefix + "/" + sub)
		_walk_scenes(base, next, out)
	for f in d.get_files():
		if f.ends_with(".tscn") or f.ends_with(".scn"):
			out.append(f if rel_prefix.is_empty() else (rel_prefix + "/" + f))

func _node_id(node: Node) -> String:
	for key in ["grove_id", "character_id", "item_id"]:
		if node.has_meta(key):
			var v := str(node.get_meta(key, "")).strip_edges()
			if not v.is_empty(): return v
	return ""

func _node_animations(node: Node) -> Array:
	var out := []
	for child in node.get_children():
		if child is AnimationPlayer:
			for nm in child.get_animation_list():
				var s := str(nm)
				if s != "RESET" and s not in out:
					out.append(s)
	return out

func _has_skeleton(node: Node) -> bool:
	for child in node.get_children():
		if child is Skeleton3D:
			return true
		if child is Node3D and str(child.scene_file_path).is_empty() and _has_skeleton(child):
			return true
	return false

func _collect_nodes(node: Node, parent_path: String, rel_scene: String, is_root: bool, out: Array) -> void:
	var scr: Script = node.get_script()
	var inst_path := "" if is_root else str(node.scene_file_path)
	var has_skel := (not is_root) and (node is Node3D) and _has_skeleton(node)
	var rec := {
		"name": str(node.name),
		"display_name": str(node.get_meta("display_name", "")).strip_edges() if node.has_meta("display_name") else "",
		"type": node.get_class(),
		"parent": "" if is_root else parent_path,
		"instance": inst_path,
		"script": str(scr.resource_path) if scr != null else "",
		"grove_id": _node_id(node),
		"has_skeleton": has_skel,
		"pos": null,
		"animations": _node_animations(node),
		"scene": rel_scene
	}
	if node is Node3D:
		var p: Vector3 = node.position
		rec.pos = [snappedf(p.x, 0.001), snappedf(p.y, 0.001), snappedf(p.z, 0.001)]
	out.append(rec)
	# Do not explode internal skeleton/mesh parts of an instanced child scene or skeletal character unless a child carries an explicit grove_id.
	var next_parent := "." if is_root else (str(node.name) if parent_path == "." else (parent_path + "/" + str(node.name)))
	for child in node.get_children():
		if not inst_path.is_empty() or has_skel:
			if not _node_id(child).is_empty():
				_collect_nodes(child, next_parent, rel_scene, false, out)
		else:
			_collect_nodes(child, next_parent, rel_scene, false, out)
