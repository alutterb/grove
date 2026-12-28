extends SceneTree
## Runs inside the closed bwrap box (headless, or on a private display when
## MultiMesh positions need a renderer) to verify a free-made Godot
## project boots cleanly and discover items created at boot (run-first!),
## including the creator script:line for each procedurally added node.

const SKIP_3D_TYPES := ["Camera3D", "DirectionalLight3D", "OmniLight3D", "SpotLight3D", "WorldEnvironment", "CollisionShape3D", "AnimationPlayer", "AudioStreamPlayer", "AudioStreamPlayer3D", "Timer"]
const GENERIC_NAMES := ["Node", "Node2D", "Node3D", "MeshInstance3D", "StaticBody3D", "CharacterBody3D", "RigidBody3D", "Area3D", "CanvasLayer", "Control", "ColorRect", "Label", "Panel", "PanelContainer"]
const MAX_FREED_MESHES := 24000

var _started := false
var _frames := 0
var _max_frames := 8
var _runtime_items := []
var _seen_nodes := {}
var _creator_by_id := {}
var _mesh_added := {}
var _freed_meshes := {}
var _freed_total := 0
var _creation_order := 0
var _xf_snap := {}
var _moved_ids := {}
var _skel_owners := {}
var _limb_owners := {}
var _scene_override := ""
var _out_path := ""
var _rich_mode := false
var _needs_renderer := false
var _portraits := false
var _mesh_info := {}
var _batch_paths := {}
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
	_portraits = "--portraits" in args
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
		if FileAccess.file_exists("res://grove.relations.json"):
			var doc = JSON.parse_string(FileAccess.get_file_as_string("res://grove.relations.json"))
			if doc is Dictionary and doc.get("items") is Dictionary:
				for item in doc.items.values():
					if not item is Dictionary: continue
					for field in ["copies", "surfaces"]:
						if item.get(field) is Dictionary:
							for path in item[field]: _batch_paths[path] = true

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
		_creation_order += 1
		_mesh_added[node.get_instance_id()] = {"order": _creation_order, "pid": node.get_parent().get_instance_id(), "stack": _clean_stack()}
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
	_freed_meshes[pid].append({"mesh": node.mesh, "materials": _materials(node, node.mesh), "xf": node.transform, "stack": rec.stack, "order": rec.order})
	_freed_total += 1

func _visual_count(node: Node) -> int:
	return node.find_children("*", "GeometryInstance3D", true, false).size()

func _figure_root(near: Node3D, sc: Node) -> Node3D:
	var cur := near
	var own := near
	var rigged := not near.find_children("*", "Skeleton3D", true, false).is_empty()
	while cur.get_script() == null and not _has_label(cur):
		var is_inst := not str(cur.scene_file_path).is_empty()
		if is_inst:
			own = cur
		var is_pivot := _moved_ids.has(cur.get_instance_id()) and not is_inst and not rigged
		if not cur.position.is_zero_approx() and not is_pivot:
			return cur
		var p := cur.get_parent()
		if p == sc or not (p is Node3D) or _visual_count(p) != _visual_count(cur):
			return own
		cur = p
	return cur

func _compute_character_owners(sc: Node) -> void:
	_skel_owners.clear()
	_limb_owners.clear()
	for sk in sc.find_children("*", "Skeleton3D", true, false):
		if sk.get_parent() is Node3D and sk.get_parent() != sc:
			_skel_owners[_figure_root(sk.get_parent(), sc).get_instance_id()] = true
	for node in sc.find_children("*", "Node3D", true, false):
		if node.get_children().filter(func(ch): return _moved_ids.has(ch.get_instance_id())).size() >= 2 and _is_mesh_only_prop(node):
			var own := _figure_root(node, sc)
			if _has_identity(own):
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
		if cur is Node3D and not cur.is_visible_in_tree(): continue
		if cur is MeshInstance3D and cur.mesh != null:
			var b: AABB = cur.global_transform * cur.get_aabb()
			box = b if not found else box.merge(b)
			found = true
		elif cur is MultiMeshInstance3D and cur.multimesh != null and cur.multimesh.instance_count > 0:
			var mb: AABB = cur.global_transform * cur.get_aabb()
			if mb.size.length_squared() > 0.0001:
				box = mb if not found else box.merge(mb)
				found = true
		elif cur is Label3D:
			var lb: AABB = cur.global_transform * cur.get_aabb()
			box = box.merge(lb) if found else lb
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

func _summarize_parts(node: Node, path: String) -> Array:
	var parts := []
	for ch in node.get_children():
		var nm := str(ch.name)
		if nm.begins_with("@") or nm.begins_with("_Grove"):
			continue
		var part := {"name": nm, "type": ch.get_class()}
		if ch is Node3D and ch.is_visible_in_tree() and _node_gid(ch).is_empty():
			var bounds := _node_bounds(ch)
			if bounds.found:
				part.path = path.path_join(nm)
				part.pos = _v3(ch.global_position)
				part.aabb_min = _v3(bounds.box.position)
				part.aabb_max = _v3(bounds.box.end)
		parts.append(part)
	return parts

func _has_label(node: Node) -> bool:
	return not _node_gid(node).is_empty() or not str(node.get_meta("display_name", "")).strip_edges().is_empty()

func _has_identity(node: Node) -> bool:
	return node.get_script() != null or not str(node.scene_file_path).is_empty() or _has_label(node)

func _is_mesh_only_prop(node: Node, labelled := false) -> bool:
	labelled = labelled or _has_label(node)
	if node.get_class() != "Node3D":
		return false
	var chs := node.get_children()
	if chs.is_empty():
		return false
	var has_mesh := false
	for ch in chs:
		if not str(ch.scene_file_path).is_empty() or ch.get_script() != null or ch is Label3D or (ch is MultiMeshInstance3D and not labelled):
			return false
		if ch is CharacterBody3D or ch is RigidBody3D or ch is Area3D or ch is StaticBody3D:
			return false
		if ch is Node3D and chs.size() > 1 and ch.position.length() > 2.5:
			return false
		if ch is MeshInstance3D or ch is MultiMeshInstance3D or ch is CSGShape3D:
			has_mesh = true
		elif ch is CollisionShape3D or ch is Light3D or ch is AudioStreamPlayer3D:
			pass
		elif not _is_mesh_only_prop(ch, labelled):
			return false
	return has_mesh

func _engine_named(node: Node) -> bool:
	return str(node.name).begins_with("@") or str(node.name).rstrip("0123456789") == node.get_class()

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

# Generated @Class@number names change between processes. Match the live
# picker's zero-based ordinal among all direct siblings of the same class.
func _child_key(path: String, ch: Node, counts: Dictionary) -> String:
	var cls := ch.get_class()
	var ordinal := int(counts.get(cls, 0))
	counts[cls] = ordinal + 1
	var segment := "@%s#%d" % [cls, ordinal] if str(ch.name).begins_with("@") else str(ch.name)
	return segment if path.is_empty() else path.path_join(segment)

func _collect_rich_nodes(node: Node, rel_path: String, parent_path: String, out: Array) -> void:
	if node == null:
		return
	var nm := str(node.name)
	if nm.begins_with("_Grove"):
		return
	var scr: Script = node.get_script()
	var sc_path := str(node.scene_file_path)
	var iid := node.get_instance_id()
	var has_skel := _skel_owners.has(iid)
	var has_limbs := _limb_owners.has(iid)
	var counts := {}
	if nm.begins_with("@") and not (has_skel or has_limbs or scr != null or not sc_path.is_empty() or node is Label3D or node is MeshInstance3D or node is MultiMeshInstance3D or node is CSGShape3D or node is CharacterBody3D or node is RigidBody3D or node is StaticBody3D):
		for ch in node.get_children():
			var cpath := _child_key(rel_path, ch, counts)
			_collect_rich_nodes(ch, cpath, rel_path, out)
		return
	var is_inst := not rel_path.is_empty() and not sc_path.is_empty()
	var is_body := node is CharacterBody3D or node is CharacterBody2D or node is RigidBody3D or node is StaticBody3D or node is Area3D
	var is_prop_grp := not rel_path.is_empty() and _is_mesh_only_prop(node)
	if is_prop_grp and not _has_identity(node) and _visual_count(node) > 1:
		# Unnamed pieces need the same grouping as a batch.
		if node.get_children().any(func(ch): return _engine_named(ch) and (ch is GeometryInstance3D or _visual_count(ch) > 0)):
			is_prop_grp = false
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
		rec.visible = node.is_visible_in_tree()
		if collapse_children or node is MeshInstance3D or node is MultiMeshInstance3D or node is CSGShape3D or node is Label3D:
			var nb := _node_bounds(node)
			if node is MultiMeshInstance3D:
				rec.pieces = _copies(node, nb)
				if not rec.pieces.is_empty():
					rec.pos = _v3(nb.box.get_center())
			elif node is MeshInstance3D and node.mesh != null:
				if _batch_paths.has(rel_path): rec.surfaces = _surface_bounds(node)
				rec.pieces = [_piece(node.mesh, _materials(node, node.mesh), node.global_transform, _mesh_added.get(iid, {}), -1)]
			elif _engine_named(node) and not _has_identity(node):
				var meshes := node.find_children("*", "MeshInstance3D", true, false).filter(func(m): return m.mesh != null and m.is_visible_in_tree())
				rec.pieces = meshes.map(func(m): return _piece(m.mesh, _materials(m, m.mesh), m.global_transform, _mesh_added.get(m.get_instance_id(), {}), -1))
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
		rec.parts = _summarize_parts(node, rel_path)
	out.append(rec)
	for ch in node.get_children():
		var cpath := _child_key(rel_path, ch, counts)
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

# Cache shared geometry once. Only the naming pass needs the projected
# outline. Bound its vertex sample independently of the source mesh size.
func _geometry(mesh: Mesh) -> Dictionary:
	if _mesh_info.has(mesh): return _mesh_info[mesh]
	var points := PackedVector3Array()
	var key := [mesh.get_class(), mesh.resource_path]
	for i in mesh.get_surface_count():
		var arrays := mesh.surface_get_arrays(i)
		if arrays.is_empty() or not arrays[Mesh.ARRAY_VERTEX] is PackedVector3Array: continue
		var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		key.append(hash(vertices))
		if _portraits:
			for j in range(0, vertices.size(), maxi(1, ceili(vertices.size() / 128.0))):
				points.append(vertices[j])
	_mesh_info[mesh] = {"id": hash(key), "points": points}
	return _mesh_info[mesh]

func _materials(node: GeometryInstance3D, mesh: Mesh) -> Array:
	if mesh == null: return []
	return range(mesh.get_surface_count()).map(func(i):
		if node is MeshInstance3D: return node.get_active_material(i)
		return node.material_override if node.material_override != null else mesh.surface_get_material(i))

# Ordinary meshes and batched primitives share the same description. Runtime
# instance indices are retained even when spatially identical copies overlap.
func _piece(mesh: Mesh, materials: Array, xf: Transform3D, source: Dictionary, index: int) -> Dictionary:
	var b := xf * mesh.get_aabb()
	var frame := _caller_frame(source.get("stack", []))
	var geometry := _geometry(mesh)
	var look := [geometry.id]
	for mat in materials:
		var tint := Color.GRAY
		var material: String = mat.resource_path if mat != null else ""
		if mat is BaseMaterial3D:
			tint = mat.albedo_color
			material += str([mat.roughness, mat.metallic, mat.albedo_texture.resource_path if mat.albedo_texture else ""])
		elif mat is ShaderMaterial and mat.shader: material += mat.shader.code.md5_text()
		look.append_array([material, tint])
	var color: Color = look[2] if look.size() > 1 else Color.GRAY
	var identity := hash(look)
	var result := {"index": index, "order": source.get("order", 0), "lo": _v3(b.position), "hi": _v3(b.end),
		"shape": mesh.get_class(), "color": color.to_html(), "signature": identity, "scale": _v3(xf.basis.get_scale().abs()),
		"fn": frame.get("function", ""), "file": frame.get("source", ""), "line": frame.get("line", 0)}
	if not geometry.points.is_empty():
		var projected := PackedVector2Array()
		for v in xf * geometry.points:
			projected.append(Vector2(v.x - v.z * 0.5, -v.y + v.x * 0.25 + v.z * 0.5))
		result.outline = Marshalls.raw_to_base64(Geometry2D.convex_hull(projected).to_byte_array())
	return result

# Only measure individual surfaces for meshes mentioned in the build.
func _surface_bounds(node: MeshInstance3D) -> Array:
	var out := []
	for i in node.mesh.get_surface_count():
		var arrays := node.mesh.surface_get_arrays(i)
		if arrays.is_empty() or not arrays[Mesh.ARRAY_VERTEX] is PackedVector3Array or arrays[Mesh.ARRAY_VERTEX].is_empty(): return []
		var points: PackedVector3Array = node.global_transform * arrays[Mesh.ARRAY_VERTEX]
		var box := AABB(points[0], Vector3.ZERO)
		for v in points: box = box.expand(v)
		out.append({"lo": _v3(box.position), "hi": _v3(box.end)})
	return out

func _copies(node: MultiMeshInstance3D, bounds: Dictionary) -> Array:
	var mm := node.multimesh
	if mm == null or mm.mesh == null or mm.instance_count <= 0 or mm.visible_instance_count == 0 or mm.transform_format != MultiMesh.TRANSFORM_3D: return []
	var count := mm.instance_count if mm.visible_instance_count < 0 else mm.visible_instance_count
	var pid := node.get_parent().get_instance_id()
	var materials := _materials(node, mm.mesh)
	var freed: Array = _freed_meshes.get(pid, []).filter(func(fm): return fm.mesh == mm.mesh and fm.materials == materials)
	# A batcher may reorder the meshes. The renderer is authoritative for
	# copy indices. Use creation records only to recover provenance.
	if DisplayServer.get_name() == "headless":
		_needs_renderer = true
		return []
	var by_transform := {}
	for fm in freed:
		if not by_transform.has(fm.xf): by_transform[fm.xf] = []
		by_transform[fm.xf].append(fm)
	var pieces := []
	for i in count:
		var xf := mm.get_instance_transform(i)
		var matches: Array = by_transform.get(xf, [])
		var source: Dictionary = matches.pop_front() if not matches.is_empty() else {}
		var world := node.global_transform * xf
		var b := world * mm.mesh.get_aabb()
		bounds.box = bounds.box.merge(b) if bounds.found else b
		bounds.found = true
		var piece := _piece(mm.mesh, materials, world, source, i)
		if mm.use_colors:
			piece.color = (Color(piece.color) * mm.get_instance_color(i)).to_html()
			piece.signature = hash([piece.signature, piece.color])
		pieces.append(piece)
	return pieces

func _capture_level_snapshot(spec: Dictionary) -> Dictionary:
	var sc := current_scene
	if sc == null:
		return {"id": str(spec.get("id", "main")), "ok": false, "error": "No active scene.", "nodes": []}
	_compute_character_owners(sc)
	_needs_renderer = false
	_level_node = _find_level_node(sc, spec)
	var nodes := []
	_collect_rich_nodes(sc, "", "", nodes)
	# A batch can be inside a body or an instanced scene whose children
	# normally collapse into one row. Expose it only for resolving claims.
	if not _batch_paths.is_empty():
		var present := {}
		for rec in nodes: present[rec.path] = true
		for path in _batch_paths:
			if present.has(path) or path.is_empty() or path.begins_with("/") or ":" in path or ".." in path.split("/"): continue
			var child := sc.get_node_or_null(NodePath(path))
			if not (child is MeshInstance3D or child is MultiMeshInstance3D) or str(sc.get_path_to(child)) != path: continue
			var extra := []
			_collect_rich_nodes(child, path, path.get_base_dir(), extra)
			if extra.is_empty(): continue
			extra[0].batch_only = true
			nodes.append(extra[0])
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
	if _out_path.is_empty():
		print("GROVE_CHECK_JSON ", s)
	else:
		var f := FileAccess.open(_out_path, FileAccess.WRITE)
		if f:
			f.store_string(s)
			f.close()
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
		# Nodes that share a name and type all refresh the first record of that name and type.
		var first_rec := {}
		for rec in _runtime_items:
			var key := "%s|%s" % [rec.node_name, rec.type]
			if not first_rec.has(key): first_rec[key] = rec
		for node in _seen_nodes:
			if not is_instance_valid(node): continue
			var rec = first_rec.get("%s|%s" % [node.name, node.get_class()])
			if rec == null: continue
			if rec.animations.is_empty():
				rec.animations = _node_anims(node)
			if node is Node3D:
				var p: Vector3 = node.global_position
				rec.pos = [snappedf(p.x, 0.001), snappedf(p.y, 0.001), snappedf(p.z, 0.001)]
		_emit_and_quit({
			"ok": true,
			"main_scene": str(current_scene.scene_file_path) if current_scene else "",
			"frames": _frames,
			"runtime_items": _runtime_items
		}, 0)
		return true
	return false
