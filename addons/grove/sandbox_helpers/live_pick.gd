extends RefCounted
## Geometry belongs to the frozen scene. Share triangle trees between copies and
## build them only for meshes whose bounds the ray actually enters.

var _pieces := []
var _members := {}
var _parents := {}
var _chains := {}
var _meshes := {}
var _images := {}
var _paths := {}
var _copies := {}
var _runtime := {}

func _init(scene: Node, targets: Array, items: Array) -> void:
	for item in items:
		if item.has("path"):
			_runtime[item.path] = item
	for target in targets:
		var id := str(target.id)
		for path in target.get("nodes", []):
			_paths[path] = id
		for path in target.get("copies", {}):
			if not _copies.has(path): _copies[path] = {}
			for index in target.copies[path]:
				_copies[path][int(index)] = id
		if target.has("parent_id"):
			_parents[id] = str(target.parent_id)
	_collect(scene, scene, "", "")
	# Keep the path to the root once per item, even when it owns many copies.
	for piece in _pieces:
		var id: String = piece.id
		if not _chains.has(id):
			var chain := []
			var key := id
			while not key.is_empty() and key not in chain:
				chain.push_front(key)
				key = _parents.get(key, "")
			_chains[id] = chain
		for key in _chains[id]:
			if not _members.has(key): _members[key] = []
			_members[key].append(piece)

func _collect(scene: Node, node: Node, owner: String, fallback: String, ordinal := 0) -> void:
	var path := str(scene.get_path_to(node))
	if _paths.has(path):
		var id: String = _paths[path]
		# Older maps only record the node hierarchy.
		if not _parents.has(id) and owner != id: _parents[id] = owner
		owner = id
	if _runtime.has(path):
		fallback = str(_runtime[path].id) if _runtime[path].get("explicit_id", false) else path
	var key := owner if not owner.is_empty() else fallback
	if node is GeometryInstance3D and node.is_visible_in_tree() and node.cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY:
		if node is MeshInstance3D and node.mesh != null:
			var mesh: Mesh = node.mesh
			if node.get_skin_reference() != null:
				mesh = node.bake_mesh_from_current_skeleton_pose()
			elif node.get_blend_shape_count() > 0:
				mesh = node.bake_mesh_from_current_blend_shape_mix()
			if mesh != null: _add(key, node, mesh, node.global_transform)
		elif node is MultiMeshInstance3D and node.multimesh != null:
			var mm: MultiMesh = node.multimesh
			if mm.mesh != null and mm.transform_format == MultiMesh.TRANSFORM_3D:
				# Anonymous node numbers differ when the probe loaded earlier levels.
				var stable := path.get_base_dir().path_join("@MultiMeshInstance3D#%d" % ordinal)
				var copies: Dictionary = _copies.get(stable, _copies.get(path, {}))
				for i in (mm.instance_count if mm.visible_instance_count < 0 else mm.visible_instance_count):
					_add(copies.get(i, key), node, mm.mesh, node.global_transform * mm.get_instance_transform(i))
		elif node is CSGShape3D and node.is_root_shape():
			var meshes: Array = node.get_meshes()
			if meshes.size() == 2: _add(key, node, meshes[1], node.global_transform * meshes[0])
	var index := 0
	for child in node.get_children():
		_collect(scene, child, owner, fallback, index)
		if child is MultiMeshInstance3D: index += 1

func _add(id: String, node: GeometryInstance3D, mesh: Mesh, transform: Transform3D) -> void:
	if transform.basis.determinant() == 0.0: return
	# Blended planes are often decals or contact shadows. Keep them
	# selectable on their own without widening a solid object's outline.
	var mat := node.material_override
	if node is MeshInstance3D and mesh.get_surface_count() > 0: mat = node.get_active_material(0)
	var decal: bool = mesh is PlaneMesh and mat is BaseMaterial3D and mat.transparency == BaseMaterial3D.TRANSPARENCY_ALPHA
	var piece := {"id": id, "decal": decal, "node": node, "mesh": mesh, "transform": transform, "bounds": transform * mesh.get_aabb()}
	_pieces.append(piece)

func _geometry(mesh: Mesh) -> Dictionary:
	if _meshes.has(mesh): return _meshes[mesh]
	var vertices := PackedVector3Array()
	var surfaces := []
	var end := 0
	for i in mesh.get_surface_count():
		var arrays := mesh.surface_get_arrays(i)
		if arrays.is_empty() or not arrays[Mesh.ARRAY_VERTEX] is PackedVector3Array: continue
		var indices = arrays[Mesh.ARRAY_INDEX]
		vertices.append_array(arrays[Mesh.ARRAY_VERTEX])
		end += indices.size() if indices != null else arrays[Mesh.ARRAY_VERTEX].size()
		surfaces.append({"index": i, "end": end, "arrays": arrays})
	var geo := {"vertices": vertices, "surfaces": surfaces}
	_meshes[mesh] = geo
	return geo

# Fully transparent texels (including alpha-scissored leaves) are holes.
# A translucent surface is selectable when there is nothing solid behind it.
func _opacity(piece: Dictionary, geo: Dictionary, hit: Dictionary, direction: Vector3) -> float:
	var first := int(hit.face_index) * 3
	var start := 0
	for surface in geo.surfaces:
		if first >= surface.end:
			start = surface.end
			continue
		var node: GeometryInstance3D = piece.node
		var mat := node.material_override
		if node is MeshInstance3D:
			mat = node.get_active_material(surface.index)
		elif mat == null:
			mat = piece.mesh.surface_get_material(surface.index)
		var arrays: Array = surface.arrays
		var idx = arrays[Mesh.ARRAY_INDEX]
		var v: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var a: int = first - start if idx == null else idx[first - start]
		var b: int = a + 1 if idx == null else idx[first - start + 1]
		var c: int = a + 2 if idx == null else idx[first - start + 2]
		# TriangleMesh is two-sided. Godot renders clockwise faces by default.
		var front := (v[b] - v[a]).cross(v[c] - v[a]).dot(direction) > 0.0
		var cull: int = mat.cull_mode if mat is BaseMaterial3D else BaseMaterial3D.CULL_BACK
		if (not front and cull == BaseMaterial3D.CULL_BACK) or (front and cull == BaseMaterial3D.CULL_FRONT):
			return 0.0
		var alpha := 1.0 - node.transparency
		if not mat is BaseMaterial3D or mat.transparency == BaseMaterial3D.TRANSPARENCY_DISABLED:
			return alpha
		alpha *= mat.albedo_color.a
		var uv = arrays[Mesh.ARRAY_TEX_UV]
		if mat.albedo_texture != null and uv != null:
			var w := Geometry3D.get_triangle_barycentric_coords(hit.position, v[a], v[b], v[c])
			alpha *= _texture_alpha(mat, uv[a] * w.x + uv[b] * w.y + uv[c] * w.z)
		if mat.transparency == BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR:
			return 1.0 if alpha >= mat.alpha_scissor_threshold else 0.0
		return alpha
	return 1.0

func _texture_alpha(mat: BaseMaterial3D, p: Vector2) -> float:
	var tex := mat.albedo_texture
	if not _images.has(tex):
		var img := tex.get_image()
		if img != null and img.is_compressed(): img.decompress()
		_images[tex] = img
	var image: Image = _images[tex]
	if image == null or image.is_empty(): return 1.0
	p = p * Vector2(mat.uv1_scale.x, mat.uv1_scale.y) + Vector2(mat.uv1_offset.x, mat.uv1_offset.y)
	if mat.texture_repeat: p = p.posmod(1.0)
	var pixel := Vector2i(p * Vector2(image.get_size()))
	return image.get_pixelv(pixel.clamp(Vector2i.ZERO, image.get_size() - Vector2i.ONE)).a

func pick(origin: Vector3, end: Vector3, drill: String) -> String:
	var best := ""
	var glass := ""
	var nearest := INF
	var glass_dist := INF
	for piece in _pieces:
		if piece.bounds.intersects_segment(origin, end) == null: continue
		var inv: Transform3D = piece.transform.affine_inverse()
		var geo := _geometry(piece.mesh)
		if not geo.has("tree"): geo.tree = piece.mesh.generate_triangle_mesh()
		if geo.tree == null: continue
		var start: Vector3 = inv * origin
		var finish: Vector3 = inv * end
		while true:
			var hit: Dictionary = geo.tree.intersect_segment(start, finish)
			if hit.is_empty(): break
			var distance := origin.distance_squared_to(piece.transform * hit.position)
			if distance >= nearest: break
			var alpha := _opacity(piece, geo, hit, finish - start)
			if alpha >= 0.5:
				best = piece.id
				nearest = distance
				break
			if alpha > 0.0 and distance < glass_dist:
				glass = piece.id
				glass_dist = distance
			# Another leaf or solid surface may share this same mesh.
			var next: Vector3 = hit.position.move_toward(finish, 0.0001)
			if next.distance_squared_to(finish) >= start.distance_squared_to(finish) or next == finish: break
			start = next
	if nearest == INF: best = glass
	# Return the whole asset first. Only a repeated click descends one edge.
	if best.is_empty(): return ""
	var chain: Array = _chains[best]
	return chain[mini(chain.find(drill) + 1, chain.size() - 1)]

func rect(cam: Camera3D, id: String) -> Array:
	var size := Vector2(cam.get_viewport().size)
	var lo := size
	var hi := Vector2.ZERO
	var view := cam.global_transform.affine_inverse()
	var focal := size.y * 0.5 / tan(deg_to_rad(cam.fov) * 0.5)
	var pieces: Array = _members.get(id, [])
	var solid := pieces.any(func(p): return not p.decal)
	for piece in pieces:
		if solid and piece.decal: continue
		var vertices: PackedVector3Array = _geometry(piece.mesh).vertices
		var points: PackedVector3Array = (view * piece.transform) * vertices
		for p: Vector3 in points:
			if -p.z < cam.near: continue
			var pixel := size * 0.5 + Vector2(p.x, -p.y) * (focal / -p.z)
			lo = lo.min(pixel)
			hi = hi.max(pixel)
	if lo.x >= hi.x or lo.y >= hi.y: return []
	lo = lo.floor().max(Vector2.ZERO)
	hi = hi.ceil().min(size)
	return [int(lo.x), int(lo.y), int(hi.x - lo.x), int(hi.y - lo.y)]
