@tool
extends RefCounted
## A read-only index of one revision plus a bounded cache of verified pages.
## The compact world stays compact. Only detached copies leave fetch().
const Parts = preload("res://runtime/partitions.gd")
const ReadPage = preload("res://runtime/page_cache.gd").ReadPage
const Graph = preload("res://addons/grove/graph.gd")

var path := ""
var revision := ""
var fingerprint := ""
var world := {}
var head := {}
var pages := {}

var _capacity := 4
var _cache := {} # SHA -> loaded records and file timestamp, oldest first
var _zones := {} # zone ID -> cell -> prop IDs
var _ids := []
var _edge := 32
var _counts := {"reads":0, "hits":0, "evictions":0, "bytes":0, "peak":0,
	"bytes_read":0, "peak_bytes":0, "catalog_bytes":0, "manifest_bytes":0,
	"revision_checks":0, "failures":0}

## Read the root only. A partitioned total includes the manifest and all its
## referenced pages, excluding retained history and any unrelated files.
static func probe(source:String) -> Dictionary:
	var root := Parts._root(source)
	if root.has("error"): return root
	var size := FileAccess.get_size(source)
	if size < 0: return {"error":"Unable to size the project."}
	var paged:bool = root.head.has("format")
	if paged:
		for entry in root.head.catalog: size += int(entry.bytes)
		for entry in root.head.payloads: size += int(entry.bytes)
	return {"partitioned":paged, "total":size}

func close() -> void:
	path = ""
	revision = ""
	fingerprint = ""
	world = {}
	head = {}
	pages = {}
	_cache.clear()
	_zones.clear()
	_ids.clear()
	for key in _counts: _counts[key] = 0

func open(source:String, capacity:int=4) -> String:
	close()
	var problem := set_capacity(capacity)
	if problem: return problem
	var loaded := Parts.read(source,true)
	if loaded.has("error"): return loaded.error
	if not loaded.has("pages"): return "Enable world partitioning before using focused editing."
	var issues := Graph.errors(loaded.world)
	if issues: return "\n".join(issues)
	# Recheck the root after reading the catalog, in case a different process
	# published an edit during the read. No object payload has been opened.
	var root := Parts._root(source)
	if root.has("error"): return root.error
	if root.revision != loaded.revision: return Parts.WRONG_REVISION
	path = source
	head = root.head
	world = loaded.world
	pages = loaded.pages
	revision = loaded.revision
	fingerprint = loaded.fingerprint
	_counts.manifest_bytes = FileAccess.get_size(path)
	for entry in head.catalog: _counts.catalog_bytes += int(entry.bytes)
	# Protect the shared references beneath a shallow draft. Editing an object
	# starts with a detached copy, so a cancelled preview leaves no side effects.
	ReadPage.freeze(world)
	ReadPage.freeze(head)
	for entry in pages.values():
		if not entry.is_read_only(): entry.make_read_only()
	pages.make_read_only()
	_edge = int(Parts.config(world).size)
	_ids = pages.keys()
	_ids.sort()
	for id in _ids:
		var entry:Dictionary = pages[id]
		var cells:Dictionary = _zones.get_or_add(entry.zone,{})
		cells.get_or_add(Vector2i(int(entry.x),int(entry.z)),[]).append(id)
	return ""

func clear_cache() -> void:
	_cache.clear()
	_counts.bytes = 0

func _evict() -> void:
	var oldest = _cache.keys()[0]
	_counts.bytes -= _cache[oldest].bytes
	_cache.erase(oldest)
	_counts.evictions += 1

func set_capacity(n:int) -> String:
	if n < 1 or n > 64: return "Choose between 1 and 64 editor pages."
	_capacity = n
	while _cache.size() > n: _evict()
	return ""

func check_revision() -> String:
	if revision.is_empty(): return "Open a partitioned project first."
	_counts.revision_checks += 1
	if FileAccess.get_size(path) != _counts.manifest_bytes or FileAccess.get_sha256(path) != revision:
		clear_cache()
		return Parts.WRONG_REVISION
	return ""

func stats() -> Dictionary:
	var result := _counts.duplicate()
	result.merge({"capacity":_capacity, "resident":_cache.size(), "objects":pages.size(),
		"total_pages":head.get("payloads",[]).size()})
	return result

func _validate_page(data:Dictionary, sha:String) -> String:
	# Checking every record once also covers unselected neighbors on the page.
	# load_page has already verified the hash, byte size and record count.
	for key in data:
		if not pages.has(key) or pages[key].sha != sha or not data[key] is Dictionary:
			return "Unexpected object in page "+sha.left(12)+"."
		var issues := Graph.prop_errors(world,key,data[key])
		if issues: return issues[0]
		if Parts.project_prop(data[key]) != world.props[key]:
			return "Object props."+key+" does not match its routing record."
	return ""

func _fail(reason:String) -> Dictionary:
	_counts.failures += 1
	return {"error":reason}

func fetch(id:String) -> Dictionary:
	var key := id.trim_prefix("props.")
	if not pages.has(key): return _fail("Unknown object props."+key+".")
	var issue := check_revision()
	if issue: return _fail(issue)
	return _fetch(key)

## Hydrate a bounded preview in caller order, loading each distinct page at
## most once even if a nearest-first list alternates between adjacent cells.
func fetch_many(ids:Array) -> Dictionary:
	if ids.size() > 1024: return _fail("Request at most 1,024 preview objects.")
	var issue := check_revision()
	if issue: return _fail(issue)
	var groups := {}
	var records := {}
	for id in ids:
		if not id is String: return _fail("Expected object IDs.")
		var key:String = id.trim_prefix("props.")
		if not pages.has(key): return _fail("Unknown object props."+key+".")
		if records.has(key): continue
		records[key] = null
		groups.get_or_add(pages[key].sha,[]).append(key)
	for group in groups.values():
		for key in group:
			var got := _fetch(key)
			if got.has("error"): return got
			records[key] = got.record
	issue = check_revision()
	if issue: return _fail(issue)
	return {"records":records}

func _fetch(key:String) -> Dictionary:
	var entry:Dictionary = pages[key]
	var sha:String = entry.sha
	var file := Parts.blob_path(path,sha)
	var modified := FileAccess.get_modified_time(file)
	if _cache.has(sha):
		var saved:Dictionary = _cache[sha]
		_cache.erase(sha)
		if saved.modified == modified and FileAccess.get_size(file) == saved.bytes:
			_cache[sha] = saved
			_counts.hits += 1
			return {"record":saved.records[key].duplicate(true)}
		_counts.bytes -= saved.bytes
	_counts.reads += 1
	var page := Parts.load_page(path,entry)
	if page.has("error"): return _fail(page.error)
	_counts.bytes_read += int(entry.bytes)
	var issue := _validate_page(page.records,sha)
	if issue: return _fail(issue)
	while _cache.size() >= _capacity: _evict()
	_cache[sha] = {"records":page.records,"bytes":int(entry.bytes),"modified":modified}
	_counts.bytes += int(entry.bytes)
	_counts.peak = maxi(_counts.peak,_cache.size())
	_counts.peak_bytes = maxi(_counts.peak_bytes,_counts.bytes)
	return {"record":page.records[key].duplicate(true)}

## Exact IDs first, then exact names, prefixes and substrings. Equal matches
## keep stable ID order, including across offsets and page evictions.
func search(query:String, zone:String="", limit:int=80, offset:int=0) -> Dictionary:
	var q := query.strip_edges().to_lower().trim_prefix("props.")
	var alias := RegEx.create_from_string("[^a-z0-9]+").sub(q,"_",true).trim_prefix("_").trim_suffix("_")
	var kind := {"boxes":"box","cacti":"cactus","cactuses":"cactus"}.get(q,q.trim_suffix("s")) as String
	var buckets := [[],[],[],[]]
	var total := 0
	var end := maxi(0,offset)+maxi(0,limit)
	for id in _ids:
		var prop:Dictionary = world.props[id]
		if zone != "" and prop.zone != zone: continue
		var rank := 0
		if not q.is_empty() and id != q and id != alias:
			var label:String = prop.name.to_lower()
			if label == q: rank = 1
			elif id.begins_with(q) or label.begins_with(q) or (alias != "" and id.begins_with(alias)): rank = 2
			elif q in label or q in id or q in prop.kind or prop.kind == kind or (alias != "" and alias in id): rank = 3
			else: continue
		total += 1
		if buckets[rank].size() < end: buckets[rank].append(id)
	var result := []
	var skip := maxi(0,offset)
	for bucket in buckets:
		for id in bucket:
			if result.size() >= limit: break
			if skip > 0: skip -= 1
			else: result.append(id)
	return {"ids":result,"total":total}

## Circle on X/Z coordinates. Walk only occupied cells of the requested zone
## for large areas and use direct cell lookups for a small selection radius.
func nearby(zone:String, pos:Vector2, radius:float, limit:int=64) -> Array:
	if not _zones.has(zone) or radius < 0 or not is_finite(radius) or not pos.is_finite() or limit <= 0:
		return []
	var cells:Dictionary = _zones[zone]
	var lo := ((pos-Vector2.ONE*radius)/_edge).floor()
	var hi := ((pos+Vector2.ONE*radius)/_edge).floor()
	var candidates := []
	if (hi.x-lo.x+1)*(hi.y-lo.y+1) < cells.size() and lo.x>=-128 and lo.y>=-128 and hi.x<=128 and hi.y<=128:
		for x in range(int(lo.x),int(hi.x)+1):
			for z in range(int(lo.y),int(hi.y)+1):
				var cell := Vector2i(x,z)
				if cells.has(cell): candidates.append(cell)
	else:
		for cell in cells:
			if cell.x>=lo.x and cell.x<=hi.x and cell.y>=lo.y and cell.y<=hi.y:
				candidates.append(cell)
	var within := {}
	for cell in candidates:
		for id in cells[cell]:
			var p:Array = world.props[id].pos
			var distance := pos.distance_squared_to(Vector2(p[0],p[1]))
			if distance <= radius*radius: within[id] = distance
	var ids := within.keys()
	ids.sort_custom(func(a,b): return a<b if within[a]==within[b] else within[a]<within[b])
	return ids.slice(0,mini(limit,ids.size()))
