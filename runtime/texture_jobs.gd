@tool
extends RefCounted
## CPU staging for one texture stream. Only the owner touches the queue.
## The worker reads a private recipe or a verified tile, never a model,
## material, live world record or GPU resource. The renderer owns uploads.
const Tile = preload("res://runtime/texture_tile.gd")

# Pack and player share exactly the same name. The root comes from the
# engine and the rest is always a codec tag and a lowercase content key.
static func path(source:String,key:String,compression:String)->String:
	if source.is_empty() or compression not in ["zstd","raw"]: return ""
	if key.length()!=64 or key!=key.to_lower() or not key.is_valid_hex_number(): return ""
	if key.begins_with("-") or key.begins_with("+"): return ""
	return source.path_join(key+"."+compression+".gtile")

class Work:
	var key:String
	var pixels:int
	var recipe:Dictionary
	var file:String
	var codec:String
	var result:Dictionary
	var baked:=false
	var corrupt:=false
	var encoded_bytes:=0
	var decoded_bytes:=0

	func _read()->PackedByteArray:
		var f=FileAccess.open(file,FileAccess.READ)
		if not f: return PackedByteArray()
		var count=f.get_length()
		if count<=0 or count>Tile.max_encoded_bytes(pixels): return PackedByteArray()
		var bytes=f.get_buffer(count)
		if bytes.size()!=count: return PackedByteArray()
		return bytes

	func run()->void:
		var blob=PackedByteArray()
		if file!="" and FileAccess.file_exists(file):
			blob=_read()
			if not blob.is_empty():
				result=Tile.decode(blob,key,pixels,codec)
				baked=result.has_all(["color","data"])
			corrupt=not baked
		if not baked:
			# Invalid derived data never replaces the authored recipe.
			blob=Tile.encode(recipe,pixels,codec)
			if blob.is_empty():
				result={"error":"Could not generate texture tile."}
				return
			result=Tile.decode(blob,key,pixels,codec)
		if result.has_all(["color","data"]):
			encoded_bytes=blob.size()
			decoded_bytes=Tile.bytes(pixels)
		elif not result.has("error"):
			result={"error":"Incomplete texture tile."}

var _source:String
var _codec:String
var _capacity:int
var _queued:Dictionary={}
var _ready:Dictionary={}
var _current:Work
var _task:=-1
var _discard:=false
var _closed:=false
var _counts:Dictionary={
	"jobs_peak":0,"jobs_baked":0,"jobs_generated":0,"jobs_corrupt":0,
	"jobs_failed":0,"jobs_cancelled":0,"jobs_stale":0,
	"jobs_encoded_bytes":0,"jobs_decoded_bytes":0,"jobs_ready_bytes":0,
	"jobs_peak_ready_bytes":0,"jobs_started":0,"jobs_delivered":0
}

func _init(cfg:Dictionary,source:String=""):
	_source=source
	_codec=cfg.get("compression","zstd")
	_capacity=clampi(2*int(cfg.get("uploads",2)),4,32)

func _pending()->int:
	return _queued.size()+_ready.size()+int(_task!=-1)

func _finish()->void:
	# Called after completion, or once during teardown. A result is never
	# touched before the task has joined. No worker can see another's work.
	WorkerThreadPool.wait_for_task_completion(_task)
	_task=-1
	var item:=_current
	_current=null
	_counts.jobs_encoded_bytes+=item.encoded_bytes
	_counts.jobs_decoded_bytes+=item.decoded_bytes
	if item.corrupt: _counts.jobs_corrupt+=1
	if item.result.has("error"): _counts.jobs_failed+=1
	elif item.baked: _counts.jobs_baked+=1
	else: _counts.jobs_generated+=1
	if _discard:
		_counts.jobs_stale+=1
		_counts.jobs_cancelled+=1
	else:
		_ready[item.key]=item
		_counts.jobs_ready_bytes+=item.decoded_bytes
		_counts.jobs_peak_ready_bytes=maxi(_counts.jobs_peak_ready_bytes,_counts.jobs_ready_bytes)
	_discard=false

func _advance()->void:
	if _closed: return
	if _task!=-1:
		if not WorkerThreadPool.is_task_completed(_task): return
		_finish()
	if not _queued: return
	var key:String=_queued.keys()[0]
	_current=_queued[key]
	_queued.erase(key)
	_task=WorkerThreadPool.add_task(_current.run,false,"Grove texture tile")
	_counts.jobs_started+=1

## An accepted key stays outstanding until take(), cancellation or close().
## Callers can try again later if staging is full. Projection-only variants
## share a key, so a duplicate request never consumes a second slot.
func request(key:String,spec:Dictionary,size:int)->bool:
	if _closed or size not in [32,64,128,256] or _codec not in ["raw","zstd"]: return false
	if key.is_empty() or Tile.key(spec,size)!=key: return false
	_advance()
	if _current and _current.key==key:
		_discard=false
		return true
	if _ready.has(key) or _queued.has(key): return true
	if _pending()>=_capacity: return false
	var item:=Work.new()
	item.key=key
	item.pixels=size
	item.recipe=spec.duplicate(true)
	item.recipe.erase("when")
	item.recipe.make_read_only()
	item.file=path(_source,key,_codec)
	item.codec=_codec
	_queued[key]=item
	_counts.jobs_peak=maxi(_counts.jobs_peak,_pending())
	_advance()
	return true

## A demand change can reprioritize the accepted queue. Mark a running
## task as obsolete without blocking on it. Reusing a still-running key is
## safe because its recipe, size and output channels are content-addressed.
func retain(keys:Dictionary)->void:
	if _closed: return
	if _current: _discard=not keys.has(_current.key)
	for key in _ready.keys():
		if keys.has(key): continue
		_counts.jobs_ready_bytes-=_ready[key].decoded_bytes
		_ready.erase(key)
		_counts.jobs_cancelled+=1
	if _queued:
		var kept={}
		for key in keys:
			if _queued.has(key): kept[key]=_queued[key]
			if kept.size()==_queued.size(): break
		_counts.jobs_cancelled+=_queued.size()-kept.size()
		_queued=kept
	_advance()

## Also call after the last desired key disappears, so obsolete workers
## release their staged images promptly even when the camera is stationary.
func poll()->void:
	_advance()

func take(key:String)->Dictionary:
	_advance()
	if not _ready.has(key): return {}
	var item:Work=_ready[key]
	_ready.erase(key)
	_counts.jobs_ready_bytes-=item.decoded_bytes
	_counts.jobs_delivered+=1
	return item.result

func stats()->Dictionary:
	_advance()
	var s=_counts.duplicate()
	s.jobs_capacity=_capacity
	s.jobs_queued=_queued.size()
	s.jobs_active=int(_task!=-1)
	s.jobs_ready=_ready.size()
	s.jobs_pending=_pending()
	return s

func close()->void:
	if _closed: return
	_closed=true
	_counts.jobs_cancelled+=_queued.size()+_ready.size()
	_queued.clear()
	_ready.clear()
	_counts.jobs_ready_bytes=0
	if _task!=-1:
		_discard=true
		_finish()

func _notification(what:int)->void:
	# At refcount zero script methods cannot be called on self. This
	# fallback reaps the single task if the owner was dropped abruptly.
	if what==NOTIFICATION_PREDELETE and _task!=-1:
		WorkerThreadPool.wait_for_task_completion(_task)
