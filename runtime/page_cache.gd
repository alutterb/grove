@tool
extends RefCounted
## One owner per open manifest. Only the main thread updates the index or LRU.
## The worker sees one immutable descriptor and reads no live game state.
const Parts = preload("res://runtime/partitions.gd")

const EMPTY_TOTALS = {"reads":0, "hits":0, "evictions":0, "peak":0, "bytes":0, "peak_bytes":0,
	"worker_jobs":0, "prefetch_hits":0, "discarded":0, "prefetch_errors":0,
	"last_prefetch_error":"", "demand_reads":0, "waits":0, "bytes_read":0}

class ReadPage:
	var path: String
	var entry: Dictionary
	var generation: int
	var result: Dictionary

	func run() -> void:
		result = load_records(path, entry)

	static func freeze(value: Variant) -> void:
		if value is Dictionary:
			for key in value: freeze(value[key])
			value.make_read_only()
		elif value is Array:
			for item in value: freeze(item)
			value.make_read_only()

	static func load_records(file_path: String, descriptor: Dictionary) -> Dictionary:
		var page := Parts.load_page(file_path, descriptor)
		if page.has("records"): freeze(page.records)
		return page

var failure := ""
var _path := ""
var _by_id := {} # prop ID -> content hash
var _entries := {} # content hash -> page descriptor
var _cells := {} # zone -> Vector2i -> one or more page hashes
var _span := 32
var _rings := 1
var _capacity := 8
var _resident := {} # insertion order is least to most recently used
var _speculative := {}
var _zone := ""
var _center := Vector2i.ZERO
var _generation := 0
var _wanted := {}
var _queue := []
var _job: ReadPage
var _task := -1
var _totals := EMPTY_TOTALS.duplicate()

func setup(path: String, pages: Dictionary, cfg: Dictionary) -> void:
	close()
	_totals = EMPTY_TOTALS.duplicate()
	failure = Parts.validate(cfg)
	if failure: return
	_path = path
	_span = int(cfg.get("size", Parts.DEFAULTS.size))
	_rings = int(cfg.get("prefetch", Parts.DEFAULTS.prefetch))
	_capacity = int(cfg.get("cache", Parts.DEFAULTS.cache))

	var counts := {}
	for id in pages:
		var entry: Dictionary = pages[id]
		var sha: String = entry.sha
		_by_id[id] = sha
		counts[sha] = int(counts.get(sha, 0)) + 1
		if _entries.has(sha): continue
		var copy := entry.duplicate(true)
		ReadPage.freeze(copy)
		_entries[sha] = copy
		var cell := Vector2i(int(entry.x), int(entry.z))
		_cells.get_or_add(entry.zone, {}).get_or_add(cell, []).append(sha)
	for sha in counts:
		if counts[sha] != _entries[sha].count:
			failure = "The world index does not match page %s." % sha
			return

func _move(zone: String, center: Vector2i, pos: Vector2) -> void:
	_generation += 1
	_center = center
	_zone = zone
	_wanted.clear()
	_queue.clear()
	if not _rings or not _cells.has(zone): return
	var cells: Dictionary = _cells[zone]
	var distances := {}
	var local := pos / float(_span) - Vector2(center)
	for x in range(-_rings, _rings+1):
		for z in range(-_rings, _rings+1):
			var offset := Vector2i(x, z)
			if not cells.has(center + offset): continue
			# Rank by the nearest edge of each candidate at crossing time.
			var lo := Vector2(offset)
			distances[offset] = local.distance_squared_to(local.clamp(lo, lo + Vector2.ONE))
	var offsets := distances.keys()
	offsets.sort_custom(func(a: Vector2i, b: Vector2i):
		if distances[a] != distances[b]: return distances[a] < distances[b]
		if a.length_squared() != b.length_squared(): return a.length_squared() < b.length_squared()
		return a < b)
	# A finite plan per crossing avoids evicting and rereading a dense window.
	for offset in offsets:
		for sha in cells[center + offset]:
			_wanted[sha] = true
			if not _resident.has(sha): _queue.append(sha)
			if _wanted.size() == _capacity: return

func _evict(sha: String) -> void:
	_resident.erase(sha)
	_speculative.erase(sha)
	_totals.bytes -= int(_entries[sha].bytes)
	_totals.evictions += 1

func _accept(sha: String, result: Dictionary, speculative: bool) -> String:
	if result.has("error"): return str(result.error)
	var records: Dictionary = result.records
	var entry: Dictionary = _entries[sha]
	if records.size() != entry.count:
		return "Record count does not match page %s." % sha
	for id in records:
		if _by_id.get(id, "") != sha or not records[id] is Dictionary:
			return "Object %s does not belong to page %s." % [id, sha]
	if _resident.size() >= _capacity:
		# Speculation must never displace a nearer page in this same plan.
		for key in _resident.keys():
			if speculative and _wanted.has(key): continue
			_evict(key)
			break
		if _resident.size() >= _capacity: return "World page cache has no free slot."
	_resident[sha] = records
	if speculative: _speculative[sha] = true
	_totals.bytes += int(entry.bytes)
	_totals.peak_bytes = maxi(_totals.peak_bytes, _totals.bytes)
	_totals.peak = maxi(_totals.peak, _resident.size())
	return ""

func _finish() -> void:
	WorkerThreadPool.wait_for_task_completion(_task)
	var done := _job
	_job = null
	_task = -1
	_totals.reads += 1
	if not done.result.has("error"): _totals.bytes_read += int(done.entry.bytes)
	if done.generation != _generation:
		_totals.discarded += 1
		return
	var error := _accept(done.entry.sha, done.result, true)
	if error:
		# Never break the player's current region on a speculative miss.
		# A later demand must recheck the file and surface a persistent error.
		_totals.prefetch_errors += 1
		_totals.last_prefetch_error = error

func tick(zone: String, pos: Vector2) -> void:
	if _path.is_empty() or failure: return
	var center := Vector2i(floori(pos.x / _span), floori(pos.y / _span))
	# Advance the generation before polling, even for a completed old read.
	if _zone != zone or _center != center: _move(zone, center, pos)
	if _task != -1:
		if not WorkerThreadPool.is_task_completed(_task): return
		_finish()
	while _queue:
		var sha: String = _queue.pop_front()
		if _resident.has(sha): continue
		_job = ReadPage.new()
		_job.path = _path
		_job.entry = _entries[sha]
		_job.generation = _generation
		_task = WorkerThreadPool.add_task(_job.run, false, "Grove world page")
		_totals.worker_jobs += 1
		return

func fetch(id: String) -> Dictionary:
	if failure: return {}
	if _path.is_empty() or not _by_id.has(id):
		failure = "No world page is indexed for object %s." % id
		return {}
	var sha: String = _by_id[id]
	# Demand can overtake a worker. Join only a matching job, never an
	# unrelated prefetch, to avoid duplicate reads of the required page.
	if _task != -1 and _job.entry.sha == sha:
		if not WorkerThreadPool.is_task_completed(_task): _totals.waits += 1
		_finish()
	if _resident.has(sha):
		var records: Dictionary = _resident[sha]
		_resident.erase(sha)
		_resident[sha] = records
		_totals.hits += 1
		if _speculative.erase(sha): _totals.prefetch_hits += 1
	else:
		_totals.reads += 1
		_totals.demand_reads += 1
		var loaded := ReadPage.load_records(_path, _entries[sha])
		if not loaded.has("error"): _totals.bytes_read += int(_entries[sha].bytes)
		var error := _accept(sha, loaded, false)
		if error:
			failure = "Cannot load object %s from page %s. %s" % [id, sha, error]
			return {}
	return _resident[sha][id]

func stats() -> Dictionary:
	var out := _totals.duplicate()
	out.resident = _resident.size()
	out.pending = _queue.size() + int(_task != -1)
	out.capacity = _capacity
	out.pages = _entries.size()
	out.cell_x = _center.x
	out.cell_z = _center.y
	return out

func close() -> void:
	_generation += 1
	if _task != -1: _finish()
	_queue.clear()
	_wanted.clear()
	_speculative.clear()
	_resident.clear()
	_cells.clear()
	_by_id.clear()
	_entries.clear()
	_totals.bytes = 0
	_path = ""
	_zone = ""
	_center = Vector2i.ZERO
