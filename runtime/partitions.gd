@tool
extends RefCounted
## Immutable page files sit beside one revision manifest. No file path comes
## from a prompt or a record ID. All paths are derived from the chosen root.
const Forge=preload("res://runtime/forge.gd")
const Migration=preload("res://runtime/migration.gd")
const DEFAULTS={"size":32,"cache":8,"prefetch":1,"page_kib":512}
const LIMITS={"size":[8,256],"cache":[1,64],"prefetch":[0,4],"page_kib":[64,4096]}
const MAX_FILE=16*1024*1024
const MAX_TOTAL=128*1024*1024
const FORMAT="grove-partitions-1"
const TABLES=["actors","enemies","items","dialogue","zones","goals","quests","factions"]
static func config(w:Dictionary)->Dictionary:
	var result=DEFAULTS.duplicate()
	result.merge(w.get("partition",{}),true)
	return result

static func _integer(n,lo,hi)->bool:
	return (n is int or n is float) and is_finite(n) and n>=lo and n<=hi and n==floor(n)

static func validate(cfg:Variant)->String:
	if not cfg is Dictionary: return "World partitioning requires a dictionary of settings."
	for key in cfg:
		if key=="monitor":
			if not cfg[key] is bool:return "Show or hide partition stats."
			continue
		if key not in LIMITS: return "Unknown partition option %s."%str(key)
		var r=LIMITS[key]
		if not _integer(cfg[key],r[0],r[1]):
			return "Choose an integer for %s between %d and %d."%[key,r[0],r[1]]
	return ""

static func project_prop(p:Dictionary)->Dictionary:
	var outline=p.duplicate()
	for k in ["text","description","color","finish","texture","lod"]: outline.erase(k)
	if p.has("mesh") and p.mesh.has("collision"):
		# Route through openings even when the visual page is absent. Exclude
		# surface data and imported PNGs from the navigation index.
		outline.mesh=p.mesh.duplicate()
		outline.mesh.erase("surfaces")
	elif p.has("mesh"):
		outline.mesh=Forge.recipe("column")
		for key in ["sides","twist","flutes"]: outline.mesh[key]=float(outline.mesh[key])
		outline.mesh.size=p.mesh.size.duplicate()
	return outline

static func directory(path:String)->String:
	return path.trim_suffix(".bak")+".parts"

static func blob_path(path:String,sha:String)->String:
	return directory(path).path_join(sha+".json")

const MAX_PAGES=65536
const WRONG_REVISION="Another editor changed this project. Reload before applying."

static func _sha(data:PackedByteArray)->String:
	var digest=HashingContext.new()
	digest.start(HashingContext.HASH_SHA256)
	digest.update(data)
	return digest.finish().hex_encode()

static func _hex(v)->bool:
	return v is String and v.length()==64 and v.is_valid_hex_number(false) and v==v.to_lower() and not v.begins_with("-") and not v.begins_with("+")

# A number authored as an integer is read back as a float by Godot. Normalize
# this once before hashing so an unrelated edit keeps all untouched page names.
static func _canonical(value)->String:
	return JSON.stringify(JSON.parse_string(JSON.stringify(value,"",true,true)),"",true,true)

static func _decode(raw:String)->Dictionary:
	var json=JSON.new()
	if json.parse(raw)!=OK:
		return {"error":"Invalid JSON at line %d. %s"%[json.get_error_line(),json.get_error_message()]}
	if not json.data is Dictionary: return {"error":"Expected a JSON object."}
	return {"data":json.data}

static func _bad(reason:String)->Dictionary:
	return {"error":"World partition · "+reason}

static func cell_of(p:Dictionary,edge:int)->Vector2i:
	return Vector2i(floori(float(p.pos[0])/edge),floori(float(p.pos[1])/edge))

# Build shared records in stable ID order. Split only between complete records.
# A single oversized record can exceed the target, never the hard file limit.
static func _emit(out:Dictionary,rows:PackedStringArray,locator:Dictionary,ids:Array)->String:
	if rows.is_empty(): return ""
	var bytes=("{"+",".join(rows)+"}\n").to_utf8_buffer()
	if bytes.size()>MAX_FILE: return "An individual record exceeds the 16 MiB page limit."
	out.total+=bytes.size()
	if out.total>MAX_TOTAL: return "The partitioned project exceeds 128 MiB including indexes."
	if out.catalog.size()+out.payloads.size()>=MAX_PAGES: return "Too many pages. Increase the partition size or page budget."
	var sha=_sha(bytes)
	if out.keep: out.blobs[sha]=bytes
	var entry=locator.duplicate()
	entry.merge({"bytes":bytes.size(),"sha":sha,"count":ids.size()})
	if locator.has("zone"):
		out.payloads.append(entry)
		for id in ids: out.lookup[id]=sha
	else: out.catalog.append(entry)
	return ""

static func _split(out:Dictionary,records:Dictionary,locator:Dictionary,budget:int)->String:
	var keys=PackedStringArray(records.keys())
	keys.sort()
	var rows=PackedStringArray()
	var ids=[]
	var used=3
	for id in keys:
		var row=JSON.stringify(str(id))+":"+_canonical(records[id])
		var size=row.to_utf8_buffer().size()
		if used+size>budget and not rows.is_empty():
			var issue=_emit(out,rows,locator,ids)
			if issue:return issue
			ids.clear()
			rows.clear()
			used=3
		used+=size+1
		ids.append(id)
		rows.append(row)
	return _emit(out,rows,locator,ids)

# Only valid editor worlds reach this compiler. Global systems stay available
# while individual object records may be absent from a running game.
static func _compile(w:Dictionary,keep:bool)->Dictionary:
	var issue=validate(w.get("partition"))
	if issue: return _bad(issue)
	var cfg=config(w)
	var budget=int(cfg.page_kib)*1024
	var out={"total":0,"keep":keep,"catalog":[],"payloads":[],"lookup":{},"blobs":{}}
	var shared=w.duplicate()
	var tables=[]
	shared.erase("props")
	for table in TABLES:
		if w.has(table):
			shared.erase(table)
			tables.append(table)
			issue=_split(out,w[table],{"table":table},budget)
			if issue:return _bad(issue)
	issue=_split(out,shared,{"table":"world"},budget)
	if issue:return _bad(issue)
	var cells={}
	for id in w.props:
		var prop=w.props[id]
		var key=cell_of(prop,int(cfg.size))
		var group=cells.get_or_add(prop.zone,{})
		group.get_or_add(key,{})[id]=prop
	var zones=PackedStringArray(cells.keys())
	zones.sort()
	for zone in zones:
		var keys=cells[zone].keys()
		keys.sort()
		for key in keys:
			issue=_split(out,cells[zone][key],{"zone":zone,"x":key.x,"z":key.y},budget)
			if issue:return _bad(issue)
	var index={}
	for id in w.props: index[id]=[out.lookup[id],project_prop(w.props[id])]
	issue=_split(out,index,{"table":"index"},budget)
	if issue:return _bad(issue)
	var head={"format":FORMAT,"catalog":out.catalog,"payloads":out.payloads,"tables":tables,
		"fingerprint":Migration.fingerprint(w) if keep else "0".repeat(64)}
	head.seal=_canonical(head).sha256_text()
	var raw=JSON.stringify(head,"",true,true)+"\n"
	var root_bytes=raw.to_utf8_buffer().size()
	if root_bytes>MAX_FILE: return _bad("Manifest exceeds 16 MiB. Increase the partition size or page budget.")
	if out.total+root_bytes>MAX_TOTAL:return _bad("The partitioned project exceeds 128 MiB including indexes.")
	return {"raw":raw,"blobs":out.blobs,"total":out.total+root_bytes,"payloads":out.payloads,"catalog":out.catalog}

static func check(w:Dictionary)->String:
	return _compile(w,false).get("error","")

static func prepare(w:Dictionary)->Dictionary:
	return _compile(w,true)

static func preview(w:Dictionary)->Dictionary:
	return _compile(w,false)

# A manifest is published only after the pages it names have been staged,
# read back and checked. Keep previous generations for backups and open games.
static func publish(path:String,blobs:Dictionary)->String:
	var dir=ProjectSettings.globalize_path(directory(path))
	if DirAccess.make_dir_recursive_absolute(dir)!=OK: return "Cannot create the world page directory."
	var parent=DirAccess.open(dir.get_base_dir())
	if not parent or parent.is_link(dir.get_file()): return "Choose a world directory without a linked page folder."
	var folder=DirAccess.open(dir)
	if not folder:return "Cannot open the world page directory."
	for sha in blobs:
		if not _hex(sha) or not blobs[sha] is PackedByteArray or blobs[sha].size()>MAX_FILE:
			return "Invalid world page."
		var file=sha+".json"
		var target=dir.path_join(file)
		if folder.is_link(file):return "A linked world page cannot be replaced."
		if FileAccess.file_exists(target):
			if FileAccess.get_sha256(target)!=sha:return "Damaged immutable page "+sha.left(12)+". Restore its original contents."
			continue
		var temp=target+".%d-%d.grove-tmp"%[OS.get_process_id(),Time.get_ticks_usec()]
		var stream=FileAccess.open(temp,FileAccess.WRITE)
		if not stream:return "Cannot stage a world page."
		stream.store_buffer(blobs[sha])
		stream.flush()
		stream.close()
		if FileAccess.get_sha256(temp)!=sha or DirAccess.rename_absolute(temp,target)!=OK:
			DirAccess.remove_absolute(temp)
			return "Unable to verify or publish page "+sha.left(12)+"."
	return ""

static func _header(head:Dictionary,n:int)->String:
	if head.get("format")!=FORMAT or head.size()!=6 or not _hex(head.get("fingerprint")) or not _hex(head.get("seal")):
		return "Invalid partition manifest."
	if not head.get("tables") is Array or not head.get("catalog") is Array or not head.get("payloads") is Array:
		return "Incomplete partition manifest."
	if head.catalog.is_empty() or head.catalog.size()+head.payloads.size()>MAX_PAGES:return "Invalid page count."
	if head.tables.size()>TABLES.size():return "Unexpected global table."
	for table in head.tables:
		if not table is String or table not in TABLES or head.tables.count(table)!=1: return "Invalid global table."
	var unsigned=head.duplicate()
	unsigned.erase("seal")
	if _canonical(unsigned).sha256_text()!=head.seal: return "Manifest checksum failed. Restore its matching revision."
	var seen={}
	for entry in head.catalog+head.payloads:
		if not entry is Dictionary or not _hex(entry.get("sha")) or not _integer(entry.get("bytes"),2,MAX_FILE) or not _integer(entry.get("count"),1,MAX_FILE):
			return "Malformed page reference."
		# Identical dictionaries in separate tables can share one blob.
		var descriptor=str(entry.get("table",""))+":"+entry.sha
		if seen.has(descriptor):return "Repeated page reference."
		seen[descriptor]=true
		n+=int(entry.bytes)
		if n>MAX_TOTAL:return "Manifest references over 128 MiB of page data."
	for entry in head.catalog:
		if entry.size()!=4 or not entry.get("table") is String or entry.table not in head.tables+["world","index"]:
			return "Invalid catalog entry."
	for entry in head.payloads:
		if entry.size()!=6 or not entry.get("zone") is String or not _integer(entry.get("x"),-128,128) or not _integer(entry.get("z"),-128,128):
			return "Invalid partition cell."
	return ""

# Only validated descriptors are passed to background reads. Read and hash
# the same buffer, preventing a mismatched file from crossing the boundary.
static func load_page(path:String,entry:Dictionary)->Dictionary:
	if not _hex(entry.get("sha")) or not _integer(entry.get("bytes"),2,MAX_FILE):return _bad("Invalid page reference.")
	var label=entry.sha.left(12)
	var file=FileAccess.open(blob_path(path,entry.sha),FileAccess.READ)
	if not file or file.get_length()!=entry.bytes:return _bad("Page "+label+" is missing or has the wrong size. Restore the matching .parts folder.")
	var data=file.get_buffer(int(entry.bytes))
	file.close()
	if _sha(data)!=entry.sha:return _bad("Checksum mismatch in page "+label+".")
	var parsed=_decode(data.get_string_from_utf8())
	if parsed.has("error"):return _bad(label+" · "+parsed.error)
	if parsed.data.size()!=entry.count:return _bad("Wrong number of records in page "+label+".")
	return {"records":parsed.data}

static func _root(path:String)->Dictionary:
	var file=FileAccess.open(path,FileAccess.READ)
	if not file:return {"error":"Cannot open world file "+path}
	if file.get_length()>MAX_FILE:return {"error":"File exceeds 16 MB. Enable world partitioning before expanding this world."}
	var data=file.get_buffer(file.get_length())
	file.close()
	var raw=data.get_string_from_utf8()
	var parsed=_decode(raw)
	if parsed.has("error"):return parsed
	if parsed.data.has("format"):
		var reason=_header(parsed.data,data.size())
		if reason:return _bad(reason)
	return {"head":parsed.data,"revision":_sha(data)}

static func audit(path:String,revision:String)->String:
	var root=_root(path)
	if root.has("error") or root.revision!=revision:return WRONG_REVISION
	if root.head.has("format"):
		for entry in root.head.catalog+root.head.payloads:
			var file=blob_path(path,entry.sha)
			if not FileAccess.file_exists(file) or FileAccess.get_sha256(file)!=entry.sha:
				return "Missing or changed partition page "+entry.sha.left(12)+". Restore the matching revision before editing."
	return ""

static func _merge(dest:Dictionary,rows:Dictionary)->bool:
	var count=dest.size()+rows.size()
	dest.merge(rows)
	return dest.size()==count

static func read_snapshot(path:String,raw:String)->Dictionary:
	var bytes=raw.to_utf8_buffer().size()
	if bytes>MAX_FILE:return _bad("Oversized history manifest.")
	var parsed=_decode(raw)
	if parsed.has("error"):return parsed
	var reason=_header(parsed.data,bytes)
	if reason:return _bad(reason)
	return _restore(path,{"head":parsed.data,"revision":raw.sha256_text()},false)

static func read(path:String,lazy:bool=false)->Dictionary:
	return _restore(path,_root(path),lazy)

static func _restore(path:String,result:Dictionary,lazy:bool)->Dictionary:
	if result.has("error"):return result
	var head=result.head
	if not head.has("format"):return {"world":head,"revision":result.revision}
	var shared={}
	var index={}
	var world={"props":{}}
	for table in head.tables: world[table]={}
	for entry in head.catalog:
		var page=load_page(path,entry)
		if page.has("error"):return page
		var target=shared if entry.table=="world" else (index if entry.table=="index" else world[entry.table])
		if not _merge(target,page.records):return _bad("Duplicate catalog record.")
	for table in TABLES+["props"]:
		if shared.has(table):return _bad("A shared page shadows a world table.")
	if not shared.has("partition") or validate(shared.partition)!="":return _bad("Invalid partition settings.")
	world.merge(shared)
	var edge=int(config(world).size)
	var by_sha={}
	var counts={}
	for entry in head.payloads:
		by_sha[entry.sha]=entry
		counts[entry.sha]=0
	var pages={}
	for id in index:
		var pair=index[id]
		if not pair is Array or pair.size()!=2 or not pair[0] is String or not by_sha.has(pair[0]) or not pair[1] is Dictionary:
			return _bad("Unresolved record "+id+".")
		var entry=by_sha[pair[0]]
		var prop=pair[1]
		var pos=prop.get("pos")
		if prop.get("zone")!=entry.zone or not pos is Array or pos.size()!=2 or not (pos[0] is int or pos[0] is float) or not (pos[1] is int or pos[1] is float) or not is_finite(pos[0]) or not is_finite(pos[1]):
			return _bad("Invalid index location for "+id+".")
		if cell_of(prop,edge)!=Vector2i(int(entry.x),int(entry.z)):return _bad("Mismatched cell for "+id+".")
		counts[pair[0]]+=1
		pages[id]=entry
		world.props[id]=prop
	for entry in head.payloads:
		if counts[entry.sha]!=entry.count:return _bad("Incomplete spatial index.")
		if lazy:continue
		var page=load_page(path,entry)
		if page.has("error"):return page
		for id in page.records:
			if not pages.has(id) or pages[id].sha!=entry.sha or not page.records[id] is Dictionary:return _bad("Unexpected record "+id+".")
			var obj=page.records[id]
			if obj.has("mesh") and (not obj.mesh is Dictionary or not obj.mesh.get("size") is Array):return _bad("Malformed mesh.")
			if project_prop(obj)!=world.props[id]:return _bad("Index mismatch for "+id+".")
			world.props[id]=obj
	if not lazy:
		if not world.get("theme") is Dictionary or Migration.fingerprint(world)!=head.fingerprint:return _bad("World fingerprint mismatch.")
	return {"world":world,"revision":result.revision,"pages":pages,"fingerprint":head.fingerprint}

