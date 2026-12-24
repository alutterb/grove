extends SceneTree
## Runs inside the closed bwrap box (headless, or on a private display when
## MultiMesh positions need a renderer) to verify a free-made Godot
## project boots cleanly and discover items created at boot (run-first!),
## including the creator script:line for each procedurally added node.

const SKIP_3D_TYPES := ["Camera3D", "DirectionalLight3D", "OmniLight3D", "SpotLight3D", "WorldEnvironment", "CollisionShape3D", "AnimationPlayer", "AudioStreamPlayer", "AudioStreamPlayer3D", "Timer"]
const GENERIC_NAMES := ["Node", "Node2D", "Node3D", "MeshInstance3D", "StaticBody3D", "CharacterBody3D", "RigidBody3D", "Area3D", "CanvasLayer", "Control", "ColorRect", "Label", "Panel", "PanelContainer"]
const MAX_RICH_NODES := 600
const MAX_FREED_MESHES := 24000
const MAX_MM_CLUSTERS := 120

var _started := false
var _frames := 0
var _max_frames := 8
var _runtime_items := []
var _seen_nodes := {}
var _creator_by_id := {}
var _mesh_added := {}
var _freed_meshes := {}
var _freed_total := 0
var _xf_snap := {}
var _moved_ids := {}
var _skel_owners := {}
var _limb_owners := {}
var _scene_override := ""
var _out_path := ""
var _rich_mode := false
var _needs_renderer := false
var _no_render_loop := false
var _quitting := false
var _level_calls_path := ""
var _level_specs := []
var _level_idx := -1
var _level_wait := 0
var _level_node: Node = null
var _rich_levels := []
# ASCII punctuation only, so names in any script stay distinct.
var _name_sep_re := RegEx.create_from_string("[\\x00-\\x2f\\x3a-\\x40\\x5b-\\x60\\x7b-\\x7f]+")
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
		elif args[i] == "--no-render-loop":
			_no_render_loop = true
			RenderingServer.render_loop_enabled = false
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
	if _rich_mode:
		node_removed.connect(_on_node_removed)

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

func _clean_stack() -> Array:
	var out := []
	for frame in get_stack():
		var src := str(frame.get("source", ""))
		if src.is_empty() or src.ends_with("check_project.gd"):
			continue
		out.append({"source": src, "function": str(frame.get("function", "")), "line": int(frame.get("line", 0))})
		if out.size() >= 6:
			break
	return out

func _creator_from_stack() -> String:
	for frame in get_stack():
		var src := str(frame.get("source", ""))
		if src.is_empty() or src.ends_with("check_project.gd"):
			continue
		return "%s:%d" % [src, int(frame.get("line", 0))]
	return ""

func _on_node_added(node: Node) -> void:
	if not _started or node == root or node == current_scene:
		return
	if _rich_mode and node is MeshInstance3D and node.get_parent() != null and _freed_total < MAX_FREED_MESHES:
		_mesh_added[node.get_instance_id()] = {"pid": node.get_parent().get_instance_id(), "stack": _clean_stack()}
	if _seen_nodes.has(node):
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

func _on_node_removed(node: Node) -> void:
	if not _rich_mode or not (node is MeshInstance3D) or node.mesh == null or _freed_total >= MAX_FREED_MESHES:
		return
	var nid := node.get_instance_id()
	if not _mesh_added.has(nid):
		return
	var rec: Dictionary = _mesh_added[nid]
	_mesh_added.erase(nid)
	var pid: int = rec.pid
	if not _freed_meshes.has(pid):
		_freed_meshes[pid] = []
	_freed_meshes[pid].append({"mesh": node.mesh, "xf": node.transform, "stack": rec.stack})
	_freed_total += 1

func _visual_count(node: Node) -> int:
	return node.find_children("*", "GeometryInstance3D", true, false).size()

func _figure_root(near: Node3D, sc: Node) -> Node3D:
	var cur := near
	# Animated pivots can move off the origin. Stop at the first identified
	# owner, even when it stands at the origin itself.
	while not _has_identity(cur) and (cur.position.is_zero_approx() or _moved_ids.has(cur.get_instance_id())):
		var p := cur.get_parent()
		if p == sc or not (p is Node3D) or _visual_count(p) != _visual_count(cur):
			return near
		cur = p
	return cur

func _compute_character_owners(sc: Node) -> void:
	_skel_owners.clear()
	_limb_owners.clear()
	for sk in sc.find_children("*", "Skeleton3D", true, false):
		if sk.get_parent() is Node3D and sk.get_parent() != sc:
			_skel_owners[_figure_root(sk.get_parent(), sc).get_instance_id()] = true
	for node in sc.find_children("*", "Node3D", true, false):
		if node.get_children().filter(func(ch): return _moved_ids.has(ch.get_instance_id())).size() >= 2:
			var own := _figure_root(node, sc)
			# An identified figure may draw its limbs with MultiMeshes. Normal
			# scenery still uses the stricter grouping rule in _collect_rich_nodes.
			if _has_identity(own) and _is_mesh_only_prop(node, false, true):
				_limb_owners[own.get_instance_id()] = true

func _snapshot_local_xfs(sc: Node) -> void:
	_xf_snap.clear()
	_moved_ids.clear()
	if sc == null:
		return
	var stack := [sc]
	while not stack.is_empty():
		var cur: Node = stack.pop_back()
		if cur != sc and cur is Node3D:
			_xf_snap[cur.get_instance_id()] = cur.transform
		for ch in cur.get_children():
			stack.append(ch)

func _sample_moved_xfs(sc: Node) -> void:
	if sc == null or _xf_snap.is_empty():
		return
	var stack := [sc]
	while not stack.is_empty():
		var cur: Node = stack.pop_back()
		if cur != sc and cur is Node3D:
			var iid := cur.get_instance_id()
			if not _moved_ids.has(iid) and _xf_snap.has(iid):
				var prev: Transform3D = _xf_snap[iid]
				var now: Transform3D = cur.transform
				if prev.origin.distance_squared_to(now.origin) > 1e-10 or prev.basis.x.distance_squared_to(now.basis.x) > 1e-10 or prev.basis.y.distance_squared_to(now.basis.y) > 1e-10:
					_moved_ids[iid] = true
		for ch in cur.get_children():
			stack.append(ch)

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

func _v3(v: Vector3) -> Array:
	return [snappedf(v.x, 0.001), snappedf(v.y, 0.001), snappedf(v.z, 0.001)]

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

func _has_label(node: Node) -> bool:
	return not _node_gid(node).is_empty() or not str(node.get_meta("display_name", "")).strip_edges().is_empty()

func _has_identity(node: Node) -> bool:
	return node.get_script() != null or not str(node.scene_file_path).is_empty() or _has_label(node)

func _is_mesh_only_prop(node: Node, labelled := false, figure := false) -> bool:
	labelled = labelled or _has_label(node)
	if node.get_class() != "Node3D":
		return false
	var chs := node.get_children()
	if chs.is_empty():
		return false
	var has_mesh := false
	for ch in chs:
		if not str(ch.scene_file_path).is_empty() or ch.get_script() != null or ch is Label3D or (ch is MultiMeshInstance3D and not (labelled or figure)):
			return false
		if ch is CharacterBody3D or ch is RigidBody3D or ch is Area3D or ch is StaticBody3D:
			return false
		if ch is Node3D and chs.size() > 1 and ch.position.length() > 2.5:
			return false
		if ch is MeshInstance3D or ch is MultiMeshInstance3D or ch is CSGShape3D:
			has_mesh = true
		elif ch is CollisionShape3D or ch is Light3D or ch is AudioStreamPlayer3D:
			pass
		elif not _is_mesh_only_prop(ch, labelled, figure):
			return false
		elif figure:
			# A rig can keep all its meshes on the limbs.
			has_mesh = true
	return has_mesh

func _name_slug(raw: String) -> String:
	return _name_sep_re.sub(raw.to_lower(), "_", true).trim_prefix("_").trim_suffix("_")

# The topmost node named like the level holds it; deeper matches are objects inside it.
func _find_level_node(sc: Node, spec: Dictionary) -> Node:
	var want := _name_slug(str(spec.get("name", "")))
	if want.is_empty():
		return null
	var queue: Array = sc.get_children() if str(spec.get("source", "")) == "method" else [sc]
	var i := 0
	while i < queue.size():
		var cur: Node = queue[i]
		if _name_slug(str(cur.name)) == want and not (cur is CharacterBody3D or cur is CharacterBody2D or cur is RigidBody3D):
			return cur
		queue.append_array(cur.get_children())
		i += 1
	return null

func _collect_rich_nodes(node: Node, rel_path: String, parent_path: String, out: Array) -> void:
	if out.size() >= MAX_RICH_NODES or node == null:
		return
	var nm := str(node.name)
	if nm.begins_with("_Grove"):
		return
	var scr: Script = node.get_script()
	var sc_path := str(node.scene_file_path)
	var iid := node.get_instance_id()
	var has_skel := _skel_owners.has(iid)
	var has_limbs := _limb_owners.has(iid)
	if nm.begins_with("@") and not (has_skel or has_limbs or scr != null or not sc_path.is_empty() or node is Label3D or node is MeshInstance3D or node is MultiMeshInstance3D or node is CSGShape3D or node is CharacterBody3D or node is RigidBody3D or node is StaticBody3D):
		for ch in node.get_children():
			var cnm := str(ch.name)
			var cpath := cnm if rel_path.is_empty() else (rel_path + "/" + cnm)
			_collect_rich_nodes(ch, cpath, rel_path, out)
		return
	var is_inst := not rel_path.is_empty() and not sc_path.is_empty()
	var is_body := node is CharacterBody3D or node is CharacterBody2D or node is RigidBody3D or node is StaticBody3D or node is Area3D
	var is_prop_grp := (not rel_path.is_empty()) and _is_mesh_only_prop(node)
	# The level's own node is not an item, so its children must be listed separately.
	var is_level_node := node == _level_node
	var collapse_children := (not rel_path.is_empty()) and not is_level_node and (has_skel or has_limbs or is_inst or is_body or is_prop_grp)
	var rec := {
		"path": rel_path,
		"parent_path": parent_path,
		"level_node": is_level_node,
		"name": nm,
		"display_name": str(node.get_meta("display_name", "")).strip_edges() if node.has_meta("display_name") else "",
		"type": node.get_class(),
		"scene": sc_path,
		"script": str(scr.resource_path) if scr != null else "",
		"grove_id": _node_gid(node),
		"creator": str(_creator_by_id.get(iid, "")),
		"animations": _node_anims(node),
		"has_skeleton": has_skel,
		"has_moving_limbs": has_limbs,
		"has_visual": node is GeometryInstance3D or _visual_count(node) > 0
	}
	if node is Node3D:
		rec.pos = _v3(node.global_position)
		rec.visible = node.visible
		if collapse_children or node is MeshInstance3D or node is MultiMeshInstance3D or node is CSGShape3D or node is Label3D:
			var nb := _node_bounds(node)
			if node is MultiMeshInstance3D:
				rec.clusters = _mm_clusters(node, nb)
				if not rec.clusters.is_empty():
					rec.pos = _v3(nb.box.get_center())
			if nb.found:
				rec.aabb_min = _v3(nb.box.position)
				rec.aabb_max = _v3(nb.box.end)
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
		rec.mesh_size = _v3(node.multimesh.mesh.get_aabb().size) if node.multimesh.mesh != null else []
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

func _caller_frame(stack: Array) -> Dictionary:
	if stack.is_empty():
		return {}
	var base_src := str(stack[0].get("source", ""))
	for fr in stack:
		if str(fr.get("source", "")) != base_src:
			return fr
	for fr in stack:
		var fn := str(fr.get("function", ""))
		if not fn.is_empty() and not fn.begins_with("_"):
			return fr
	return stack[0]

func _aabb_touch(a: AABB, b: AABB, pad: float) -> bool:
	return (a.position.x - pad <= b.end.x and a.end.x + pad >= b.position.x and
		a.position.y - pad <= b.end.y and a.end.y + pad >= b.position.y and
		a.position.z - pad <= b.end.z and a.end.z + pad >= b.position.z)

func _cluster_aabbs(boxes: Array, pad: float) -> Array:
	if boxes.is_empty():
		return []
	var cell := 1.5
	var grid := {}
	for i in boxes.size():
		var b: AABB = boxes[i].aabb
		var x0 := floori((b.position.x - pad) / cell); var x1 := floori((b.end.x + pad) / cell)
		var y0 := floori((b.position.y - pad) / cell); var y1 := floori((b.end.y + pad) / cell)
		var z0 := floori((b.position.z - pad) / cell); var z1 := floori((b.end.z + pad) / cell)
		if (x1 - x0 + 1) * (y1 - y0 + 1) * (z1 - z0 + 1) > 256:
			continue
		for gx in range(x0, x1 + 1):
			for gy in range(y0, y1 + 1):
				for gz in range(z0, z1 + 1):
					var gk := Vector3i(gx, gy, gz)
					if not grid.has(gk): grid[gk] = []
					grid[gk].append(i)
	var par := PackedInt32Array(); par.resize(boxes.size())
	for i in boxes.size(): par[i] = i
	for gk in grid:
		var bucket: Array = grid[gk]
		if bucket.size() < 2: continue
		for a_i in bucket.size():
			var ia: int = bucket[a_i]; var ba: AABB = boxes[ia].aabb
			for b_i in range(a_i + 1, bucket.size()):
				var ib: int = bucket[b_i]
				var ra := ia
				while par[ra] != ra: par[ra] = par[par[ra]]; ra = par[ra]
				var rb := ib
				while par[rb] != rb: par[rb] = par[par[rb]]; rb = par[rb]
				if ra != rb and _aabb_touch(ba, boxes[ib].aabb, pad):
					par[ra] = rb
	var comps := {}
	for i in boxes.size():
		var r := i
		while par[r] != r: par[r] = par[par[r]]; r = par[r]
		if not comps.has(r): comps[r] = []
		comps[r].append(i)
	var out := []
	for r in comps:
		var idxs: Array = comps[r]
		var box: AABB = boxes[idxs[0]].aabb
		var piece := 0.0
		for ii in idxs:
			var b: AABB = boxes[ii].aabb
			box = box.merge(b)
			piece = maxf(piece, maxf(b.size.x, b.size.z))
		out.append({"count": idxs.size(), "box": box, "piece": piece, "frame": boxes[idxs[0]].frame})
	return out

func _mm_clusters(node: MultiMeshInstance3D, bounds: Dictionary) -> Array:
	var mm := node.multimesh
	if mm == null or mm.mesh == null or mm.instance_count <= 0:
		return []
	var pid := node.get_parent().get_instance_id()
	var freed: Array = _freed_meshes.get(pid, []).filter(func(fm): return fm.mesh == mm.mesh)
	var placed := []
	if DisplayServer.get_name().to_lower() == "headless":
		if freed.size() != mm.instance_count:
			_needs_renderer = true
			return []
		placed = freed
		_freed_meshes[pid] = _freed_meshes[pid].filter(func(fm): return fm.mesh != mm.mesh)
	else:
		var stacks := {}
		for fm in freed:
			stacks[Vector3i((fm.xf.origin * 50.0).round())] = fm.stack
		for i in mm.instance_count:
			var xf := mm.get_instance_transform(i)
			placed.append({"xf": xf, "stack": stacks.get(Vector3i((xf.origin * 50.0).round()), [])})
	var buckets := {}
	for pl in placed:
		var fr := _caller_frame(pl.stack)
		var gk := "%s::%s" % [fr.get("source", ""), fr.get("function", "")]
		if not buckets.has(gk): buckets[gk] = []
		buckets[gk].append({"aabb": (node.global_transform * pl.xf) * mm.mesh.get_aabb(), "frame": fr})
	var found := []
	for gk in buckets:
		found.append_array(_cluster_aabbs(buckets[gk], 0.08))
	found.sort_custom(func(a, b): return a.count > b.count)
	while found.size() > MAX_MM_CLUSTERS:
		var last: Dictionary = found.pop_back()
		found[-1].box = found[-1].box.merge(last.box)
		found[-1].count += last.count
	var out := []
	for cl in found:
		var b: AABB = cl.box
		bounds.box = bounds.box.merge(b) if bounds.found else b
		bounds.found = true
		var rec := {"count": cl.count, "piece": cl.piece, "creator_fn": str(cl.frame.get("function", "")), "pos": _v3(b.get_center()), "aabb_min": _v3(b.position), "aabb_max": _v3(b.end)}
		if not cl.frame.is_empty():
			rec.creator = "%s:%d" % [cl.frame.source, int(cl.frame.line)]
		out.append(rec)
	return out

func _capture_level_snapshot(spec: Dictionary) -> Dictionary:
	var sc := current_scene
	if sc == null:
		return {"id": str(spec.get("id", "main")), "ok": false, "error": "No active scene.", "nodes": []}
	_compute_character_owners(sc)
	_needs_renderer = false
	_level_node = _find_level_node(sc, spec)
	var nodes := []
	_collect_rich_nodes(sc, "", "", nodes)
	return {
		"id": str(spec.get("id", "main")),
		"name": str(spec.get("name", sc.name)),
		"ok": true,
		"scene": str(sc.scene_file_path),
		"root_name": str(sc.name),
		"needs_renderer_mm": _needs_renderer,
		"nodes": nodes
	}

func _reset_level_trackers() -> void:
	_mesh_added.clear()
	_freed_meshes.clear()
	_freed_total = 0
	_xf_snap.clear()
	_moved_ids.clear()

func _activate_level_spec(spec: Dictionary) -> Dictionary:
	var src := str(spec.get("source", "scene"))
	var want_scene := str(spec.get("scene", ""))
	if src == "scene" and not want_scene.is_empty():
		var cur_p := str(current_scene.scene_file_path) if current_scene != null else ""
		if cur_p != want_scene:
			_reset_level_trackers()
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
				_reset_level_trackers()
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
		_reset_level_trackers()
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
	if _no_render_loop:
		_quitting = true
		return
	quit(code)

func _process(_dt: float) -> bool:
	if _quitting:
		return true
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
			if _frames == 2 and current_scene != null:
				_snapshot_local_xfs(current_scene)
			elif _frames > 2 and current_scene != null:
				_sample_moved_xfs(current_scene)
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
					_rich_levels.append({"id": str(spec.get("id", "level_%d" % _level_idx)), "name": str(spec.get("name", "")), "ok": false, "error": str(act.get("error", "")), "nodes": []})
					_level_idx += 1
					continue
				_level_wait = 1
				return false
			_level_wait += 1
			if _level_wait == 2 and current_scene != null:
				_snapshot_local_xfs(current_scene)
			elif _level_wait > 2 and current_scene != null:
				_sample_moved_xfs(current_scene)
			if _level_wait < 5:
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
