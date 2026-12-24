@tool
extends RefCounted
## Reassemble primitives in construction order, across material batches.
## A run ends when the builder starts over or the next shape stands apart.
## Unless a builder is called repeatedly, a wide base is split from what stands on it.
## Without construction evidence, a MultiMesh slot stands on its own.

const FLOOR_RATIO := 4.0

static func _vector(v: Array) -> Vector3:
	return Vector3(v[0], v[1], v[2])

static func groups(nodes: Array) -> Array:
	var builders := {}
	for node in nodes:
		for source in node.get("pieces", []):
			var part: Dictionary = source.duplicate()
			part.path = node.path
			var lo := _vector(part.lo)
			part.box = AABB(lo, _vector(part.hi) - lo)
			var key := [node.parent_path, part.file, part.fn]
			if not builders.has(key): builders[key] = []
			builders[key].append(part)
	var out := []
	for key in builders:
		var parts: Array = builders[key]
		parts.sort_custom(func(a, b): return a.order < b.order)
		var current := {}
		var runs := []
		# A repeated entry into a multi-line builder delimits its calls.
		var entry: int = parts.front().line
		var repeated := false
		var previous := entry
		var repeated_lines := {}
		for part in parts:
			if part.line == entry and previous != entry: repeated = true
			if part != parts.front() and part.line == previous: repeated_lines[part.line] = true
			previous = part.line
		for p in parts:
			var split := current.is_empty()
			if not split:
				if repeated:
					split = (p.line == entry and current.last != entry) or not current.box.grow(0.001).intersects(p.box)
				else:
					split = not _continues(current, p, repeated_lines)
			if split:
				current = {"parts": [], "box": p.box, "first": p.line, "last": p.line}
				runs.append(current)
			current.box = current.box.merge(p.box)
			current.parts.append(p)
			current.last = p.line
		if not repeated:
			var standing := []
			for run in runs:
				for own in _off_floors(run.parts):
					var box: AABB = own[0].box
					for p in own: box = box.merge(p.box)
					standing.append({"parts": own, "box": box, "first": own[0].line})
			runs = standing
		# Use a builder name only when it describes one construction pattern.
		var single := runs.all(func(run): return run.first == entry)
		var variations := {}
		for run in runs:
			run.builder = str(key[2]) if single and not str(key[2]).begins_with("_") else ""
			run.signature = _signature(run, repeated)
			run.pattern = [int(run.first) - entry, run.parts.map(func(p): return int(p.signature))]
			if not variations.has(run.pattern): variations[run.pattern] = {}
			variations[run.pattern][run.signature] = true
		for run in runs:
			# A loop may randomize the scale of each occurrence of one pattern.
			if not repeated and run.first > 0 and variations[run.pattern].size() > 1:
				run.signature = str([key[1], key[2], run.pattern]).sha256_text().left(16)
			out.append(run)
	return out

static func _continues(run: Dictionary, p: Dictionary, repeated_lines: Dictionary) -> bool:
	if p.order == 0 or p.line == 0: return false
	if p.line < run.last: return false
	if p.line != run.last and repeated_lines.has(run.last) and run.parts.size() == 1: return false
	var last: Dictionary = run.parts.back()
	# Rows of identical touching tiles are distinct. A rotated or bent
	# segment can still join a chain built from the same source line.
	if run.first == run.last and p.signature == last.signature and p.box.size.is_equal_approx(last.box.size):
		return false
	if p.line != last.line and repeated_lines.has(p.line) and not last.box.get_center().is_equal_approx(p.box.get_center()):
		if last.box.size.x > p.box.size.x and last.box.size.z > p.box.size.z: return false
	if p.line != last.line and run.first == run.last and run.parts.size() > 1: return false
	# A new leg may touch the tabletop without touching the previous leg.
	return run.box.grow(0.001).intersects(p.box) and run.parts.any(func(other): return other.box.grow(0.001).intersects(p.box))

static func _footprint(box: AABB) -> float:
	return box.size.x * box.size.z

static func _rests(p: Dictionary, base: Dictionary) -> bool:
	return p.box.grow(0.001).intersects(base.box) and p.box.position.y >= base.box.get_center().y - 0.001 and p.box.end.y > base.box.end.y

static func _off_floors(parts: Array) -> Array:
	for base in parts:
		var size: Vector3 = base.box.size
		if size.y >= minf(size.x, size.z): continue
		var area := _footprint(base.box)
		if area <= 0.0 or not parts.any(func(p): return _rests(p, base) and area >= FLOOR_RATIO * _footprint(p.box)): continue
		var left := parts.filter(func(p): return not is_same(p, base))
		var kept := [base]
		var out := []
		while not left.is_empty():
			var group := [left.pop_front()]
			var box: AABB = group[0].box
			for p in group:
				var near := left.filter(func(other): return other.box.grow(0.001).intersects(p.box))
				left = left.filter(func(other): return not other.box.grow(0.001).intersects(p.box))
				group.append_array(near)
				for other in near: box = box.merge(other.box)
			if area >= FLOOR_RATIO * _footprint(box) and group.any(func(p): return _rests(p, base)): out.append(group)
			else: kept.append_array(group)
		if out.is_empty(): continue
		out.push_front(kept)
		var split := []
		for group in out:
			group.sort_custom(func(a, b): return a.order < b.order)
			split.append_array(_off_floors(group))
		return split
	return [parts]

static func _signature(run: Dictionary, repeated: bool) -> String:
	# Repeated builder calls can randomize decoration counts and spacing.
	if repeated:
		var palette := {}
		for p in run.parts: palette[[int(p.line) - int(run.first), int(p.signature)]] = true
		var keys := palette.keys()
		keys.sort()
		return str([run.builder, keys]).sha256_text().left(16)
	var shapes := []
	var center: Vector3 = run.box.get_center()
	for part in run.parts:
		var radius: float = part.box.get_center().distance_to(center)
		shapes.append([int(part.signature), part.scale, roundi(radius * 100)])
	shapes.sort()
	return str(shapes).sha256_text().left(16)

# A picture per unknown kind, packed into contact sheets for the single
# naming request. Use only the sample's own meshes, without occluders.
const TILE := 96
const GRID := 8

static func portraits(entries: Array, levels: Dictionary) -> Array:
	var sources := {}
	for lid in levels:
		sources[lid] = {}
		for node in levels[lid].get("nodes", []):
			if node.has("pieces"): sources[lid][node.path] = node.pieces
	var images := []
	var tiles := []
	for entry in entries:
		var sample: Dictionary = entry.sample
		var lookup: Dictionary = sources.get(sample.level_id, {})
		var parts := []
		for path in sample.nodes:
			parts.append_array(lookup.get(path, []))
		for path in sample.get("copies", {}):
			var batch: Array = lookup.get(path, [])
			for i in sample.copies[path]:
				if int(i) < batch.size(): parts.append(batch[int(i)])
		if parts.any(func(p): return p.has("outline")):
			tiles.append({"parts": parts, "row": entry.row})
	for start in range(0, tiles.size(), GRID * GRID):
		var count := mini(GRID * GRID, tiles.size() - start)
		var sheet := Image.create(mini(GRID, count) * TILE, ceili(float(count) / GRID) * TILE, false, Image.FORMAT_RGB8)
		sheet.fill(Color("18202c"))
		var label := "Object sheet %d" % (images.size() + 1)
		for i in count:
			var tile: Dictionary = tiles[start + i]
			var cell := Vector2i(i % GRID, i / GRID)
			tile.row.picture = "%s row %d column %d" % [label, cell.y + 1, cell.x + 1]
			_draw_sample(sheet, cell * TILE, tile.parts)
		images.append({"mime_type": "image/png", "data": Marshalls.raw_to_base64(sheet.save_png_to_buffer()), "label": label})
	return images

static func _draw_sample(sheet: Image, origin: Vector2i, parts: Array) -> void:
	var layers := []
	var bounds := Rect2()
	for part in parts:
		var outline := Marshalls.base64_to_raw(part.get("outline", "")).to_vector2_array()
		if outline.size() < 3: continue
		if layers.is_empty(): bounds.position = outline[0]
		for point in outline: bounds = bounds.expand(point)
		var depth := (_vector(part.lo) + _vector(part.hi)).dot(Vector3(0.5, 0.625, 1))
		layers.append({"depth": depth, "polygon": outline, "color": Color.from_string(part.color, Color.GRAY)})
	if layers.is_empty(): return
	layers.sort_custom(func(a, b): return a.depth < b.depth)
	var scale := (TILE - 10) / maxf(0.001, maxf(bounds.size.x, bounds.size.y))
	var center := Vector2(origin) + Vector2.ONE * TILE * 0.5
	sheet.fill_rect(Rect2i(origin + Vector2i.ONE, Vector2i.ONE * (TILE - 2)), Color("344155"))
	for layer in layers:
		var poly: PackedVector2Array = layer.polygon
		# Rasterize each convex outline one horizontal span at a time.
		var spans := {}
		for i in range(1, poly.size()):
			var a := center + (poly[i - 1] - bounds.get_center()) * scale
			var b := center + (poly[i] - bounds.get_center()) * scale
			for y in range(ceili(minf(a.y, b.y)), ceili(maxf(a.y, b.y))):
				var x := roundi(lerpf(a.x, b.x, (y - a.y) / (b.y - a.y)))
				if spans.has(y):
					sheet.fill_rect(Rect2i(mini(x, spans[y]), y, absi(x - spans[y]) + 1, 1), layer.color)
				else: spans[y] = x
