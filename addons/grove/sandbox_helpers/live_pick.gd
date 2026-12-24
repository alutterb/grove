extends RefCounted
## Geometry belongs to the frozen scene. Share triangle trees between copies and
## build them only for meshes whose bounds the ray actually enters.

const MAX_PIECES := 20000 # More copies than this are only tested as one box per item.
const MAX_TRIANGLES := 200000
const MAX_RAYS := 256
const MAX_POINTS := 40000

var _pieces := []
var _items := {}
var _parents := {}
var _rows := {}
var _categories := {}
var _meshes := {}
var _images := {}
var _paths := {}
var _unnamed := {}
var _aliases := {}
var _copies := {}
var _surfaces := {}
var _declared := {}
var _split_materials := {}
var _shared := {} # MultiMesh paths that no single item owns
var _runtime := {}
var _box_faces := BoxMesh.new().get_faces()

func _init(scene: Node, targets: Array, items: Array) -> void:
	for item in items:
		if item.has("path"):
			_runtime[item.path] = item
	_find_unnamed(scene, targets)
	for target in targets:
		var id := str(target.id)
		_categories[id] = str(target.get("category", ""))
		for path in target.get("nodes", []):
			var kind := _unnumbered(path)
			if kind == path:
				if _paths.get_or_add(path, id) != id: _shared[path] = true
			elif target.get("clustered", false):
				_shared[kind] = true
		if target.has("surfaces"): _declared[id] = true
		for field in ["copies", "surfaces"]:
			var owners := _copies if field == "copies" else _surfaces
			for path in target.get(field, {}):
				if _unnumbered(path) != path: continue
				var indices: Dictionary = owners.get_or_add(path, {})
				for index in target[field][path]: indices[int(index)] = id
		if target.has("parent_id"):
			_parents[id] = str(target.parent_id)
		_rows[id] = ([target.kind_id] if target.has("kind_id") else []) + target.get("holder_ids", [])
	_collect(scene, scene, ".", ".", "", "", "", [])
	for piece in _pieces:
		var ids := _chain(piece.id)
		for id in piece.line:
			if id not in ids: ids.append(id)
		for id in ids.duplicate():
			for row in _rows.get(id, []):
				if row not in ids: ids.append(row)
		for id in ids:
			if not _items.has(id): _items[id] = {"pieces": [], "decals": []}
			_items[id]["decals" if piece.decal else "pieces"].append(piece)
	for item in _items.values():
		if item.pieces.is_empty(): item.pieces = item.decals
		item.box = item.pieces[0].bounds
		for piece in item.pieces: item.box = item.box.merge(piece.bounds)

# Generated names (@Class@23) get other numbers on every load, so the number says nothing.
func _unnumbered(path: String) -> String:
	var parts := path.split("/")
	for i in parts.size():
		var bits := parts[i].split("@")
		if bits.size() == 3: parts[i] = "@" + bits[1]
	return "/".join(parts)

func _spot(pos) -> Vector3i:
	return Vector3i(roundi(snappedf(pos[0], 0.001) * 1000), roundi(snappedf(pos[1], 0.001) * 1000), roundi(snappedf(pos[2], 0.001) * 1000))

# An unnamed node is an item's node when parent path, class and position agree with that item only.
# A cluster's position is the middle of some copies, so there one item must list every such node.
func _find_unnamed(scene: Node, targets: Array) -> void:
	var saved := {}
	for target in targets:
		var spots: Array = target.get("places", []).duplicate()
		if not target.get("clustered", false) and target.get("pos") is Array and target.pos not in spots: spots.append(target.pos)
		var kinds := {}
		for path in target.get("nodes", []):
			if _unnumbered(path) != path: kinds[_unnumbered(path)] = kinds.get(_unnumbered(path), 0) + 1
		for kind in kinds:
			if target.get("clustered", false): saved.get_or_add([kind, null], {})[str(target.id)] = kinds[kind]
			for pos in spots:
				var key := [kind, _spot(pos)]
				if not saved.has(key): saved[key] = {}
				saved[key][str(target.id)] = saved[key].get(str(target.id), 0) + 1
	if saved.is_empty(): return
	var live := {}
	for node in scene.find_children("*", "Node3D", true, false):
		for spot in [_spot(node.global_position), null]:
			var key := [_unnumbered(str(scene.get_path_to(node))), spot]
			if saved.has(key): live.get_or_add(key, []).append(node)
	for key in live:
		var ids: Dictionary = saved[key]
		if ids.size() == 1 and live[key].size() <= ids.values()[0]:
			for node in live[key]: _unnamed[node] = ids.keys()[0]

# From the whole asset down to this item. Only parts climb; characters never do.
func _chain(id: String) -> Array:
	var chain := []
	while not id.is_empty() and id not in chain:
		chain.push_front(id)
		id = "" if _categories.get(id) == "character" else _parents.get(id, "")
	return chain

# In stable, unnamed nodes go by class and order: Props/@MeshInstance3D#2. In ordinal, this node always does.
func _collect(scene: Node, node: Node, stable: String, ordinal: String, owner: String, fallback: String, actor: String, line: Array) -> void:
	var path := str(scene.get_path_to(node))
	var listed: String = _paths.get(stable, _unnamed.get(node, ""))
	if node is MultiMeshInstance3D and not _unnamed.has(node) and _shared.has(_unnumbered(path)):
		listed = ""
		owner = ""
		fallback = path
	if not listed.is_empty():
		owner = listed
		if not actor.is_empty() and not _parents.has(owner): _parents[owner] = actor
		if _categories[owner] == "character": actor = owner
		_aliases[path] = owner
		line = line + [owner]
	if _runtime.has(path):
		fallback = str(_runtime[path].id) if _runtime[path].get("explicit_id", false) else path
		if owner.is_empty():
			_aliases[path] = fallback
			line = line + [fallback]
	var key := owner if not owner.is_empty() else fallback
	if node is GeometryInstance3D and node.is_visible_in_tree() and node.cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY:
		if node is MeshInstance3D and node.mesh != null:
			var mesh: Mesh = node.mesh
			if node.get_skin_reference() != null:
				mesh = node.bake_mesh_from_current_skeleton_pose()
			elif node.get_blend_shape_count() > 0:
				mesh = node.bake_mesh_from_current_blend_shape_mix()
			var surfaces: Dictionary = _surfaces.get(stable, {})
			if surfaces.is_empty() or mesh == null:
				_add(key, line, node, mesh, node.global_transform)
			else:
				# Split only the pick geometry. The renderer keeps the original batch.
				for i in mesh.get_surface_count():
					var part := ArrayMesh.new()
					part.add_surface_from_arrays(mesh.surface_get_primitive_type(i) if mesh is ArrayMesh else Mesh.PRIMITIVE_TRIANGLES, mesh.surface_get_arrays(i))
					_split_materials[part] = _material(node, mesh, i)
					var id: String = surfaces.get(i, key)
					_add(id, [] if _declared.has(id) else line, node, part, node.global_transform)
		elif node is MultiMeshInstance3D and node.multimesh != null:
			var mm: MultiMesh = node.multimesh
			if mm.mesh != null and mm.transform_format == MultiMesh.TRANSFORM_3D:
				var copies: Dictionary = _copies.get(ordinal, _copies.get(stable, {}))
				var count := mm.instance_count if mm.visible_instance_count < 0 else mm.visible_instance_count
				var boxes = {} if _pieces.size() + count > MAX_PIECES else null
				for i in count:
					var id: String = copies.get(i, key)
					_add(id, [] if _declared.has(id) else line, node, mm.mesh, node.global_transform * mm.get_instance_transform(i), boxes)
				_add_boxes(line, node, boxes)
		elif node is CSGShape3D and node.is_root_shape():
			var meshes: Array = node.get_meshes()
			if meshes.size() == 2: _add(key, line, node, meshes[1], node.global_transform * meshes[0])
		elif node is SpriteBase3D or node is Label3D:
			var quad: TriangleMesh = node.generate_triangle_mesh()
			if quad != null:
				var arrays := []
				arrays.resize(Mesh.ARRAY_MAX)
				arrays[Mesh.ARRAY_VERTEX] = quad.get_faces()
				var mesh := ArrayMesh.new()
				mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
				_add(key, line, node, mesh, node.global_transform)
	elif node is GridMap and node.is_visible_in_tree():
		var cells: Array = node.get_meshes()
		var boxes = {} if _pieces.size() + cells.size() / 2 > MAX_PIECES else null
		for i in range(0, cells.size(), 2):
			_add(key, line, node, cells[i + 1], node.global_transform * cells[i], boxes)
		_add_boxes(line, node, boxes)
	var counts := {}
	for child in node.get_children():
		var kind := child.get_class()
		var base := "" if stable == "." else stable + "/"
		var numbered := base + "@%s#%d" % [kind, counts.get(kind, 0)]
		counts[kind] = counts.get(kind, 0) + 1
		var named := str(child.name).split("@").size() != 3
		_collect(scene, child, base + str(child.name) if named else numbered, numbered, owner, fallback, actor, line)

func _add(id: String, line: Array, node: Node3D, mesh: Mesh, transform: Transform3D, boxes = null) -> void:
	if mesh == null or mesh.get_surface_count() == 0: return
	if not transform.is_finite() or transform.basis.determinant() == 0.0 or not mesh.get_aabb().is_finite(): return
	var bounds := transform * mesh.get_aabb()
	# Blended planes are often decals or contact shadows. Keep them
	# selectable on their own without widening a solid object's outline.
	var mat := _material(node, mesh, 0)
	var decal: bool = mesh is PlaneMesh and mat is BaseMaterial3D and mat.transparency == BaseMaterial3D.TRANSPARENCY_ALPHA
	var facing := BaseMaterial3D.BILLBOARD_DISABLED
	var fixed := false
	var keep_scale := true
	if node is SpriteBase3D or node is Label3D:
		facing = node.billboard
		fixed = node.fixed_size
	elif mat is BaseMaterial3D:
		facing = mat.billboard_mode
		fixed = mat.fixed_size
		keep_scale = mat.billboard_keep_scale
	if facing != BaseMaterial3D.BILLBOARD_DISABLED or fixed:
		var reach := 0.0
		for i in 8: reach = maxf(reach, transform.origin.distance_to(bounds.get_endpoint(i)))
		bounds = AABB(transform.origin, Vector3.ZERO).grow(reach)
	if boxes != null:
		boxes[id] = boxes[id].merge(bounds) if boxes.has(id) else bounds
		return
	_pieces.append({"id": id, "line": line, "decal": decal, "node": node, "mesh": mesh, "transform": transform, "bounds": bounds, "facing": facing, "fixed": fixed, "keep_scale": keep_scale})

func _add_boxes(line: Array, node: Node3D, boxes) -> void:
	if boxes == null: return
	for id in boxes:
		_pieces.append({"id": id, "line": line, "decal": false, "node": node, "mesh": null, "bounds": boxes[id], "fixed": false})

func _material(node: Node3D, mesh: Mesh, surface: int) -> Material:
	if _split_materials.has(mesh): return _split_materials[mesh]
	if node is MeshInstance3D and surface < node.get_surface_override_material_count(): return node.get_active_material(surface)
	if node is GeometryInstance3D and node.material_override != null: return node.material_override
	return mesh.surface_get_material(surface)

func _bounds(piece: Dictionary, eye: Transform3D) -> AABB:
	if not piece.fixed: return piece.bounds
	var center: Vector3 = piece.transform.origin
	return AABB(center, Vector3.ZERO).grow(piece.bounds.size.x * 0.5 * maxf(0.0, -(eye.affine_inverse() * center).z))

# Billboards and fixed-size signs are turned and scaled by their shader.
func _placed(piece: Dictionary, eye: Transform3D) -> Transform3D:
	var at: Transform3D = piece.transform
	if piece.facing != BaseMaterial3D.BILLBOARD_DISABLED:
		var turn := eye.basis
		if piece.facing == BaseMaterial3D.BILLBOARD_FIXED_Y:
			turn = Basis(Vector3.UP.cross(eye.basis.z).normalized(), Vector3.UP, eye.basis.x.cross(Vector3.UP).normalized())
		at.basis = turn * Basis.from_scale(at.basis.get_scale().abs()) if piece.keep_scale else turn
	if piece.fixed: at.basis = at.basis * Basis.from_scale(Vector3.ONE * maxf(0.001, -(eye.affine_inverse() * at.origin).z))
	return at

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
	var geo := {"vertices": vertices, "surfaces": surfaces, "corners": end}
	_meshes[mesh] = geo
	return geo

func _tree(piece: Dictionary) -> TriangleMesh:
	if piece.mesh == null: return null
	var geo := _geometry(piece.mesh)
	if not geo.has("tree"): geo.tree = piece.mesh.generate_triangle_mesh() if geo.corners <= MAX_TRIANGLES * 3 else null
	return geo.tree

# Fully transparent texels (including alpha-scissored leaves) are holes.
# A translucent surface is selectable when there is nothing solid behind it.
func _opacity(piece: Dictionary, geo: Dictionary, hit: Dictionary, direction: Vector3) -> float:
	var node: Node3D = piece.node
	if node is SpriteBase3D or node is Label3D: return 1.0
	var first := int(hit.face_index) * 3
	var start := 0
	for surface in geo.surfaces:
		if first >= surface.end:
			start = surface.end
			continue
		var mat := _material(node, piece.mesh, surface.index)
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
		var alpha: float = 1.0 - node.transparency if node is GeometryInstance3D else 1.0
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

func pick(eye: Transform3D, origin: Vector3, end: Vector3, drill: String) -> String:
	var best := ""
	var glass := ""
	var boxed := ""
	var nearest := INF
	var glass_dist := INF
	var rays := MAX_RAYS
	var entered := []
	for i in _pieces.size():
		var bounds := _bounds(_pieces[i], eye)
		var at = origin if bounds.has_point(origin) else bounds.intersects_segment(origin, end)
		if at != null: entered.append([origin.distance_squared_to(at), i])
	entered.sort()
	for entry in entered:
		if entry[0] >= nearest: break
		var piece: Dictionary = _pieces[entry[1]]
		var tree := _tree(piece) if rays > 0 else null
		if tree == null:
			var too_dense: bool = piece.mesh != null and _geometry(piece.mesh).corners > MAX_TRIANGLES * 3
			if too_dense and entry[0] > 0.0:
				best = piece.id
				nearest = entry[0]
				break
			if boxed.is_empty(): boxed = piece.id
			if rays == 0: break
			continue
		var at := _placed(piece, eye)
		var inv := at.affine_inverse()
		var start := inv * origin
		var finish := inv * end
		while rays > 0:
			rays -= 1
			var hit: Dictionary = tree.intersect_segment(start, finish)
			if hit.is_empty() or not hit.position.is_finite(): break
			var distance := origin.distance_squared_to(at * hit.position)
			if distance >= nearest: break
			var alpha := _opacity(piece, _geometry(piece.mesh), hit, finish - start)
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
	if best.is_empty(): best = glass if not glass.is_empty() else boxed
	# Return the whole asset first. Only a repeated click descends one edge.
	if best.is_empty(): return ""
	var chain := _chain(best)
	return chain[mini(chain.find(_aliases.get(drill, drill)) + 1, chain.size() - 1)]

func rect(cam: Camera3D, id: String) -> Array:
	var item: Dictionary = _items.get(id, _items.get(_aliases.get(id, ""), {}))
	if item.is_empty(): return []
	var size := Vector2(cam.get_viewport().size)
	var eye := cam.global_transform
	var view := eye.affine_inverse()
	var focal := size.y * 0.5 / tan(deg_to_rad(cam.fov) * 0.5)
	var span := [Vector2.INF, -Vector2.INF]
	var left := MAX_POINTS
	for piece in item.pieces:
		var depth := view * _bounds(piece, eye)
		left -= 1
		if depth.position.z < -cam.near:
			var cut := depth.end.z > -cam.near
			if piece.mesh == null:
				_extend(span, _in_front(view * _box_transform(piece.bounds) * _box_faces, cam.near), size, focal)
				continue
			var geo := _geometry(piece.mesh)
			left -= geo.corners if cut else geo.vertices.size()
			if left >= 0:
				if cut and not geo.has("faces"): geo.faces = piece.mesh.get_faces()
				var points: PackedVector3Array = view * _placed(piece, eye) * (geo.faces if cut else geo.vertices)
				_extend(span, _in_front(points, cam.near) if cut else points, size, focal)
		if left < 0:
			span = [Vector2.INF, -Vector2.INF]
			_extend(span, _in_front(view * _box_transform(item.box) * _box_faces, cam.near), size, focal)
			break
	if span[0].x > span[1].x: return []
	var lo: Vector2 = span[0].floor().clamp(Vector2.ZERO, size)
	var hi: Vector2 = span[1].ceil().clamp(Vector2.ZERO, size)
	if lo.x >= hi.x or lo.y >= hi.y: return []
	return [int(lo.x), int(lo.y), int(hi.x - lo.x), int(hi.y - lo.y)]

func _box_transform(box: AABB) -> Transform3D:
	return Transform3D(Basis.from_scale(box.size), box.get_center())

# The visible corners of triangles, cut where their edges cross the near plane.
func _in_front(points: PackedVector3Array, near: float) -> PackedVector3Array:
	var out := PackedVector3Array()
	for i in points.size():
		var a := points[i]
		var b := points[i - 2 if i % 3 == 2 else i + 1]
		if -a.z >= near: out.append(a)
		if (-a.z >= near) != (-b.z >= near): out.append(a.lerp(b, (-near - a.z) / (b.z - a.z)))
	return out

func _extend(span: Array, points: PackedVector3Array, size: Vector2, focal: float) -> void:
	var lo: Vector2 = span[0]
	var hi: Vector2 = span[1]
	var half := size * 0.5
	for p in points:
		if not p.is_finite(): continue
		var pixel := half + Vector2(p.x, -p.y) * (focal / -p.z)
		lo = lo.min(pixel)
		hi = hi.max(pixel)
	span[0] = lo
	span[1] = hi
