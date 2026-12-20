@tool
extends RefCounted
## Compile a reviewed set of whole prop replacements against an immutable
## revision. The caller publishes under the normal write lock. Nothing here
## modifies the current manifest, backup, or immutable pages.
const Parts=preload("res://runtime/partitions.gd")
const Graph=preload("res://addons/grove/graph.gd")

const Limits=preload("res://addons/grove/limits.gd")
var _meter
var _replaced:Dictionary
var _scratch:FileAccess
var _offsets={}
var _metrics={"payload_reads":0,"payload_bytes":0,"peak_pages":0,"peak_page_bytes":0,
	"reused_payload_pages":0,"written_payload_pages":0,"affected_cells":0,"scratch_bytes":0}
var _prior={}
var _budget:int
var _edge:int

# An empty batch validates the entire existing revision without rewriting it.
static func compile(path:String,revision:String,edits:Dictionary)->Dictionary:
	var source=FileAccess.open(path,FileAccess.READ)
	if not source or source.get_length()>Parts.MAX_FILE:return Parts._bad("Cannot open a valid partition manifest.")
	var raw=source.get_buffer(source.get_length()).get_string_from_utf8()
	source.close()
	if raw.sha256_text()!=revision:return {"error":Parts.WRONG_REVISION}
	return new()._compile(path,raw,edits)

# A history root can point to immutable pages outside the current manifest.
static func validate_snapshot(path:String,raw:String)->String:
	return new()._compile(path,raw,{}).get("error","")

func _compile(path:String,raw:String,edits:Dictionary)->Dictionary:
	var byte_count=raw.to_utf8_buffer().size()
	if byte_count>Parts.MAX_FILE:return Parts._bad("Oversized manifest.")
	var parsed=Parts._decode(raw)
	if parsed.has("error"):return parsed
	var head:Dictionary=parsed.data
	if head.get("format")!=Parts.FORMAT:return Parts._bad("Open a partitioned world to edit its pages.")
	var issue=Parts._header(head,byte_count)
	if issue:return Parts._bad(issue)
	var source=Parts._restore(path,{"head":head,"revision":raw.sha256_text()},true)
	if source.has("error"):return source
	var original:Dictionary=source.world
	var errors=Graph.errors(original)
	if errors:return Parts._bad("\n".join(errors))
	var cfg=Parts.config(original)
	_edge=int(cfg.size)
	_budget=int(cfg.page_kib)*1024
	var candidate=original.duplicate()
	candidate.props=original.props.duplicate()
	var dirty={}
	for id in edits:
		if not id is String or not Graph.is_id(id):return Parts._bad("Invalid object ID.")
		var record=edits[id]
		if original.props.has(id):dirty[_key(original.props[id])]=true
		if record==null:
			if not candidate.props.has(id):return Parts._bad("Unknown object "+id+".")
			candidate.props.erase(id)
		elif record is Dictionary:
			candidate.props[id]=record
		else:return Parts._bad("Expected a complete replacement or removal for "+id+".")
	if not edits.is_empty():
		errors=Graph.errors(candidate)
		if errors:return Parts._bad("\n".join(errors))
		for id in edits:
			if edits[id]!=null:dirty[_key(edits[id])]=true
	_meter=Limits.new(candidate)
	_replaced=edits
	for id in edits:
		if edits[id]!=null:_meter.count(id,edits[id])
	_metrics.affected_cells=dirty.size()
	# Physical order is by location, but old saves use alphabetical ID order.
	# Reorder via a disposable file, avoiding repeated reads for interleaved IDs.
	_scratch=FileAccess.create_temp(FileAccess.READ_WRITE,"grove-rows","bin")
	if not _scratch:return Parts._bad("Cannot create temporary storage for verification.")
	var total=byte_count
	for entry in head.catalog+head.payloads:
		_prior[entry.sha]=true
		total+=int(entry.bytes)
	for entry in head.payloads:
		issue=_scan_page(path,entry,source)
		if issue:return Parts._bad(issue)
	issue=_meter.issue()
	if issue:return Parts._bad(issue)
	_scratch.flush()
	if _scratch.get_error()!=OK:return Parts._bad("Cannot finish temporary verification data.")
	_metrics.scratch_bytes=_scratch.get_length()
	if _fingerprint(original,{})!=head.fingerprint:return Parts._bad("World fingerprint mismatch.")
	if edits.is_empty():
		_metrics.reused_payload_pages=head.payloads.size()
		return {"raw":raw,"blobs":{},"total":total,"catalog":head.catalog,"payloads":head.payloads,"stats":_metrics}
	var digest=_fingerprint(candidate,edits)
	if digest=="":return Parts._bad("Cannot read temporary verification data.")
	return _assemble(head,source.pages,candidate,edits,dirty,digest)

func _key(p:Dictionary)->Array:
	return [p.zone,Parts.cell_of(p,_edge)]

func _scan_page(path:String,entry:Dictionary,source:Dictionary)->String:
	var page=Parts.load_page(path,entry)
	if page.has("error"):return page.error
	_metrics.payload_reads+=1
	_metrics.payload_bytes+=int(entry.bytes)
	_metrics.peak_pages=1
	_metrics.peak_page_bytes=maxi(_metrics.peak_page_bytes,int(entry.bytes))
	for id in page.records:
		var p=page.records[id]
		if not p is Dictionary or _offsets.has(id) or source.pages.get(id,{}).get("sha")!=entry.sha:
			return "Unexpected record "+id+"."
		var errors=Graph.prop_errors(source.world,id,p)
		if errors:return "\n".join(errors)
		if Parts.project_prop(p)!=source.world.props[id]:return "Index mismatch for "+id+"."
		if _meter.totals and not _replaced.has(id): _meter.count(id,p)
		var data=Parts._canonical(p).to_utf8_buffer()
		_offsets[id]=[_scratch.get_position(),data.size()]
		if not _scratch.store_buffer(data):return "Cannot write temporary verification data."
	return ""

func _record(id:String,edits:Dictionary)->PackedByteArray:
	if edits.has(id):return Parts._canonical(edits[id]).to_utf8_buffer()
	var span=_offsets[id]
	_scratch.seek(span[0])
	var bytes=_scratch.get_buffer(span[1])
	return bytes if bytes.size()==span[1] else PackedByteArray()

# Feed exactly Migration.fingerprint's normalized JSON, including its key
# sorting, separators and exclusions. No full prop table string is created.
func _fingerprint(world:Dictionary,edits:Dictionary)->String:
	var digest=HashingContext.new()
	digest.start(HashingContext.HASH_SHA256)
	var fields=PackedStringArray(world.keys())
	fields.sort()
	var sep="{"
	for field in fields:
		if field in ["partition","textures","migrations"]:continue
		digest.update((sep+JSON.stringify(field)+":").to_utf8_buffer())
		sep=","
		if field!="props":
			digest.update(Parts._canonical(world[field]).to_utf8_buffer())
			continue
		digest.update("{".to_utf8_buffer())
		var ids=PackedStringArray(world.props.keys())
		ids.sort()
		var comma=""
		for id in ids:
			var data=_record(id,edits)
			if data.is_empty():return ""
			digest.update((comma+JSON.stringify(id)+":").to_utf8_buffer())
			digest.update(data)
			comma=","
		digest.update("}".to_utf8_buffer())
	digest.update("}".to_utf8_buffer())
	return digest.finish().hex_encode()

func _assemble(head:Dictionary,pages:Dictionary,world:Dictionary,edits:Dictionary,dirty:Dictionary,digest:String)->Dictionary:
	# Shared tables are immutable in this editing scope. The index alone
	# receives a new layout when an object's page address changes.
	var out={"keep":true,"total":0,"catalog":[],"payloads":[],"lookup":{},"blobs":{}}
	for entry in head.catalog:
		if entry.table=="index":continue
		out.catalog.append(_descriptor(entry))
		out.total+=int(entry.bytes)
	var retained={}
	for entry in head.payloads:
		var cell=[entry.zone,Vector2i(int(entry.x),int(entry.z))]
		if not dirty.has(cell):
			retained.get_or_add(cell,[]).append(_descriptor(entry))
	var locations={}
	var index={}
	for id in world.props:
		var p:Dictionary=world.props[id]
		var cell=_key(p)
		locations.get_or_add(p.zone,{}).get_or_add(cell[1],[]).append(id)
		if not dirty.has(cell):out.lookup[id]=pages[id].sha
	var zones=PackedStringArray(locations.keys())
	zones.sort()
	for zone in zones:
		var cells=locations[zone].keys()
		cells.sort()
		for key in cells:
			if retained.has([zone,key]):
				for entry in retained[[zone,key]]:
					out.payloads.append(entry)
					out.total+=entry.bytes
					_metrics.reused_payload_pages+=1
			else:
				var issue=_rebuild_cell(out,locations[zone][key],{"zone":zone,"x":key.x,"z":key.y},edits)
				if issue:return Parts._bad(issue)
	for id in world.props:
		index[id]=[out.lookup[id],Parts.project_prop(world.props[id]) if edits.has(id) else world.props[id]]
	var reason=Parts._split(out,index,{"table":"index"},_budget)
	if reason:return Parts._bad(reason)
	for key in out.blobs.keys():
		if _prior.has(key):out.blobs.erase(key)
	var result={"format":Parts.FORMAT,"catalog":out.catalog,"payloads":out.payloads,"tables":head.tables,"fingerprint":digest}
	result.seal=Parts._canonical(result).sha256_text()
	var raw=JSON.stringify(result,"",true,true)+"\n"
	var size_bytes=raw.to_utf8_buffer().size()
	if size_bytes>Parts.MAX_FILE:return Parts._bad("Manifest exceeds 16 MiB.")
	reason=Parts._header(result,size_bytes)
	if reason:return Parts._bad(reason)
	return {"raw":raw,"blobs":out.blobs,"total":out.total+size_bytes,"payloads":out.payloads,"catalog":out.catalog,"stats":_metrics}

func _descriptor(entry:Dictionary)->Dictionary:
	# JSON loads numbers as floats. Match the integer fields of Parts.prepare
	# so full editing and focused editing publish byte-identical roots.
	var result=entry.duplicate()
	for field in ["bytes","count","x","z"]:
		if result.has(field):result[field]=int(entry[field])
	return result

func _emit(out:Dictionary,rows:PackedStringArray,locator:Dictionary,ids:Array)->String:
	if rows.is_empty():return ""
	var err=Parts._emit(out,rows,locator,ids)
	if err:return err
	var sha=out.payloads.back().sha
	if _prior.has(sha):
		out.blobs.erase(sha)
		_metrics.reused_payload_pages+=1
	else:_metrics.written_payload_pages+=1
	return ""

# Split a dirty cell with exactly the same budget as Parts._split, even
# if every prop in the design occupies the same square.
func _rebuild_cell(out:Dictionary,ids:Array,locator:Dictionary,edits:Dictionary)->String:
	ids.sort()
	var rows=PackedStringArray()
	var current=[]
	var used=3
	for id in ids:
		var data=_record(id,edits)
		if data.is_empty():return "Cannot read temporary object data."
		var prefix=JSON.stringify(id)+":"
		var length=prefix.to_utf8_buffer().size()+data.size()
		if used+length>_budget and not rows.is_empty():
			var issue=_emit(out,rows,locator,current)
			if issue:return issue
			current.clear()
			rows.clear()
			used=3
		rows.append(prefix+data.get_string_from_utf8())
		current.append(id)
		used+=length+1
	return _emit(out,rows,locator,current)
