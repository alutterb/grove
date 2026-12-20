@tool
extends RefCounted
## Private backup records. Each record contains a bounded metadata block, the
## exact root, optional editor checks, one copy of each referenced page and
## one copy of each pinned Godot scene the world uses.
## Page order and length come only from the verified partition manifest.
## Each pinned scene follows as a 32-bit length and its bytes.
const Parts=preload("res://runtime/partitions.gd")
const SceneArt=preload("res://runtime/scene_art.gd")
const LIMIT=5
const MAX_CHECKS=16384
const MAX_META=8192
const FORMAT="Grove backup 1"
const REASONS=["World edit","Checks edit","Before restore","Import","Export replacement"]
const STALE="Files changed since review. Refresh backups before continuing."
const BLOCKED="Could not secure a verified backup. The project has not been replaced. "

static func absolute(path:String)->String:
	return ProjectSettings.globalize_path(path).simplify_path()

static func folder(path:String)->String:
	return absolute(path)+".grove-backups"

static func checks_path(path:String)->String:
	return absolute(path).get_base_dir().path_join("checks.txt")

static func _plain(path:String)->bool:
	var dir=DirAccess.open(path.get_base_dir())
	return dir!=null and not dir.is_link(path.get_file()) and not dir.dir_exists(path.get_file())

static func stamp(path:String)->String:
	if not _plain(path):return "unsafe"
	return FileAccess.get_sha256(path) if FileAccess.file_exists(path) else "missing"

static func _text(path:String,limit:int)->Dictionary:
	if not _plain(path):return {"error":"A link or directory occupies "+path.get_file()+"."}
	if not FileAccess.file_exists(path):return {"text":null,"sha":"missing"}
	var fp=FileAccess.open(path,FileAccess.READ)
	if not fp or fp.get_length()>limit:return {"error":"Unreadable or oversized "+path.get_file()+"."}
	var count=fp.get_length()
	var data=fp.get_buffer(count)
	fp.close()
	var value=data.get_string_from_utf8()
	if data.size()!=count or data.has(0) or value.to_utf8_buffer()!=data:return {"error":"Invalid UTF-8 in "+path.get_file()+"."}
	return {"text":value,"sha":value.sha256_text()}

static func _write(path:String,data:PackedByteArray,sha:String)->String:
	if not _plain(path):return "Cannot replace a linked file or a directory."
	var temp=path+".stage-"+Crypto.new().generate_random_bytes(8).hex_encode()
	var fp=FileAccess.open(temp,FileAccess.WRITE)
	if not fp:return "Cannot stage "+path.get_file()+"."
	var ok=fp.store_buffer(data)
	fp.flush()
	fp.close()
	if not ok or FileAccess.get_sha256(temp)!=sha or DirAccess.rename_absolute(temp,path)!=OK:
		DirAccess.remove_absolute(temp)
		return "Cannot verify or install "+path.get_file()+"."
	return ""

# One lock covers the primary file, checks and the recovery journal. A lock
# without owner information may belong to a CP09 editor and needs confirmation.
static func reserve(path:String)->String:
	var lock=absolute(path)+".grove-write"
	if DirAccess.make_dir_absolute(lock)!=OK:
		return "Could not reserve the project. Check write access or open Backups after closing any other writer."
	var nonce="%d %s"%[OS.get_process_id(),Crypto.new().generate_random_bytes(8).hex_encode()]
	var issue=_write(lock.path_join("owner"),nonce.to_utf8_buffer(),nonce.sha256_text())
	if issue:DirAccess.remove_absolute(lock)
	return issue

static func release(path:String):
	var lock=absolute(path)+".grove-write"
	DirAccess.remove_absolute(lock.path_join("owner"))
	if FileAccess.file_exists(lock.path_join("restore")):return
	DirAccess.remove_absolute(lock)

static func _stages(path:String)->Dictionary:
	var found={}
	for suffix in [".grove-tmp",".bak.grove-tmp"]:
		var stage=absolute(path)+suffix
		if FileAccess.file_exists(stage):found[suffix]=stamp(stage)
	return found

static func _lock(path:String)->Dictionary:
	var where=absolute(path)+".grove-write"
	var dir=DirAccess.open(where.get_base_dir())
	if not dir or dir.is_link(where.get_file()):return {"state":"unsafe","token":"unsafe"}
	if not DirAccess.dir_exists_absolute(where):
		return {"state":"interrupted" if _stages(path) else "free","token":"free"}
	var owner=_text(where.path_join("owner"),128)
	if owner.has("error"):return {"state":"unsafe","token":"unsafe"}
	var marker=str(owner.get("text",""))
	var pid=marker.get_slice(" ",0).to_int()
	var busy=pid>0 and (pid==OS.get_process_id() or OS.is_process_running(pid))
	return {"state":"busy" if busy else "interrupted","token":str([owner.sha,stamp(where.path_join("restore"))])}

static func _id(id:String)->bool:
	return id.length()==86 and id.left(16).is_valid_int() and not id.begins_with("-") and not id.begins_with("+") and id[16]=="-" and Parts._hex(id.substr(17,64)) and id.ends_with(".snap")

static func _entries(path:String)->Array:
	var ids=[]
	var destination=folder(path)
	var parent=DirAccess.open(destination.get_base_dir())
	if not parent or parent.is_link(destination.get_file()):return ids
	var dir=DirAccess.open(destination)
	if not dir:return ids
	for name in dir.get_files():
		if _id(name) and not dir.is_link(name):ids.append(name)
	ids.sort()
	ids.reverse()
	return ids

static func _pages(head:Dictionary)->Array:
	if not head.has("format"):return []
	var unique={}
	for entry in head.catalog+head.payloads:unique[entry.sha]=entry
	return unique.values()

static func _title(path:String,head:Dictionary)->String:
	if head.has("format"):
		for entry in head.catalog:
			if entry.table=="world":
				var values=Parts.load_page(path,entry).get("records",{})
				if values.has("title"):return str(values.title).left(256)
	return str(head.get("title","World")).left(256)

static func _read(path:String,id:String,include_data=false)->Dictionary:
	var damaged={"id":id,"title":"Damaged backup","time":"","revision":"","checks":false,"reason":"","error":"Verification failed. Choose another backup."}
	if not _id(id):return damaged
	var file=folder(path).path_join(id)
	var fp=FileAccess.open(file,FileAccess.READ) if _plain(file) else null
	if not fp or fp.get_length()<4 or fp.get_length()>2*Parts.MAX_TOTAL+MAX_META+MAX_CHECKS+4:return damaged
	var total=fp.get_length()
	if FileAccess.get_sha256(file)!=id.substr(17,64):return damaged
	var bytes=fp.get_32()
	if bytes<2 or bytes>MAX_META or bytes+4>total:return damaged
	var meta=Parts._decode(fp.get_buffer(bytes).get_string_from_utf8()).get("data",{})
	if meta.get("format")!=FORMAT or not Parts._hex(meta.get("revision")) or not meta.get("title") is String or not meta.get("time") is String or meta.get("reason") not in REASONS:return damaged
	if not Parts._integer(meta.get("size"),1,Parts.MAX_FILE) or not Parts._integer(meta.get("checks"),-1,MAX_CHECKS):return damaged
	if fp.get_position()+int(meta.size)+maxi(0,int(meta.checks))>total:return damaged
	var result={"id":id,"title":meta.title,"time":meta.time,"revision":meta.revision,"checks":meta.checks>=0,"reason":meta.reason,"contents":str(meta.get("contents","")),"error":""}
	if not include_data:return result
	var raw=fp.get_buffer(int(meta.size)).get_string_from_utf8()
	if raw.sha256_text()!=meta.revision:return damaged
	var parsed=Parts._decode(raw)
	if parsed.has("error"):return damaged
	var head=parsed.data
	if head.has("format") and Parts._header(head,int(meta.size))!="":return damaged
	result.raw=raw
	result.text=null
	if result.checks:
		var data=fp.get_buffer(int(meta.checks))
		result.text=data.get_string_from_utf8()
		if data.has(0) or data!=result.text.to_utf8_buffer():return damaged
	result.blobs={}
	for page in _pages(head):
		if fp.get_position()+int(page.bytes)>total:return damaged
		var data=fp.get_buffer(int(page.bytes))
		if Parts._sha(data)!=page.sha:return damaged
		result.blobs[page.sha]=data
	result.scenes={}
	while fp.get_position()+4<=total:
		var size=fp.get_32()
		if size<1 or size>SceneArt.MAX_BYTES or fp.get_position()+size>total:return damaged
		var data=fp.get_buffer(size)
		result.scenes[Parts._sha(data)]=data
	if fp.get_position()!=total or FileAccess.get_sha256(file)!=id.substr(17,64):return damaged
	return result

static func _counts(head:Dictionary)->String:
	var actors=0
	var props=0
	if head.has("format"):
		for entry in head.catalog:
			if entry.table=="actors":actors+=int(entry.count)
		for entry in head.payloads:props+=int(entry.count)
	else:
		actors=head.get("actors",{}).size()
		props=head.get("props",{}).size()
	return "%d props   ·   %d actors"%[props,actors]

# Called under the writer lock. Verify all bytes before publishing the
# requested edit. A retried write must not evict distinct older versions.
static func capture(path:String,expected:String,reason="World edit")->String:
	path=absolute(path)
	var root=Parts._root(path)
	if not _plain(path) or root.get("revision")!=expected:return Parts.WRONG_REVISION
	var checks=_text(checks_path(path),MAX_CHECKS)
	if checks.has("error"):return BLOCKED+checks.error
	var dir=folder(path)
	var parent=DirAccess.open(path.get_base_dir())
	if not parent or parent.is_link(dir.get_file()):return BLOCKED+"Unsafe backup directory."
	if not DirAccess.dir_exists_absolute(dir) and DirAccess.make_dir_absolute(dir)!=OK:return BLOCKED+"Cannot create the backup directory."
	var raw=FileAccess.get_file_as_bytes(path)
	if raw.size()>Parts.MAX_FILE or Parts._sha(raw)!=expected:return Parts.WRONG_REVISION
	var ids=_entries(path)
	if ids and _read(path,ids[0]).revision==expected:
		var latest=_read(path,ids[0],true)
		if not latest.error and latest.text==checks.text and latest.raw.to_utf8_buffer()==raw:
			if stamp(path)!=expected or stamp(checks_path(path))!=checks.sha:return STALE
			return ""
	var text=checks.text.to_utf8_buffer() if checks.text!=null else PackedByteArray()
	var metadata={"format":FORMAT,"time":Time.get_datetime_string_from_system(true,true)+" UTC","title":_title(path,root.head),
		"revision":expected,"contents":_counts(root.head),"size":raw.size(),"reason":reason,"checks":text.size() if checks.text!=null else -1}
	var meta=JSON.stringify(metadata).to_utf8_buffer()
	if meta.size()>MAX_META:return BLOCKED+"Backup metadata exceeds its limit."
	var temp=dir.path_join("draft-"+Crypto.new().generate_random_bytes(10).hex_encode())
	var fp=FileAccess.open(temp,FileAccess.WRITE)
	if not fp:return BLOCKED+"Cannot create a backup file."
	var ok=fp.store_32(meta.size()) and fp.store_buffer(meta) and fp.store_buffer(raw)
	if not text.is_empty():ok=ok and fp.store_buffer(text)
	var pins={}
	if not root.head.has("format"):_pins(root.head,pins)
	for entry in _pages(root.head):
		if not ok:break
		var source=FileAccess.open(Parts.blob_path(path,entry.sha),FileAccess.READ)
		if not source or source.get_length()!=entry.bytes:
			ok=false
			break
		var data=source.get_buffer(int(entry.bytes))
		source.close()
		ok=Parts._sha(data)==entry.sha and fp.store_buffer(data)
		if entry.has("zone"):
			var page=data.get_string_from_utf8()
			if "\"profile\":\"scene\"" in page:_pins({"props":Parts._decode(page).get("data",{})},pins)
	var total=0
	for sha in pins:
		# A lost or altered copy cannot be backed up, and copies stop at the
		# size limit. Keep saving the world.
		if not ok or not FileAccess.file_exists(SceneArt.path(sha)):continue
		var data=FileAccess.get_file_as_bytes(SceneArt.path(sha))
		if Parts._sha(data)!=sha:continue
		if total+data.size()>Parts.MAX_TOTAL:break
		total+=data.size()
		ok=fp.store_32(data.size()) and fp.store_buffer(data)
	fp.flush()
	fp.close()
	var seq=int(Time.get_unix_time_from_system()*1000000)
	if ids:seq=maxi(seq,int(ids.front().left(16))+1)
	var id="%016d-%s.snap"%[seq,FileAccess.get_sha256(temp)]
	var final=dir.path_join(id)
	if not ok or not _id(id) or FileAccess.file_exists(final) or DirAccess.rename_absolute(temp,final)!=OK:
		DirAccess.remove_absolute(temp)
		return BLOCKED+"Check storage and page files."
	var verified=_read(path,id,true)
	if verified.error or verified.revision!=expected or verified.text!=checks.text or stamp(path)!=expected or stamp(checks_path(path))!=checks.sha:
		DirAccess.remove_absolute(final)
		return BLOCKED+"Verification failed or the source changed."
	# Keep the latest five good generations. A broken entry cannot push a
	# usable generation out of retention.
	var good=1
	for old in ids:
		if _read(path,old).error:continue
		good+=1
		if good>LIMIT:DirAccess.remove_absolute(dir.path_join(old))
	return ""

static func token(path:String,owned=false)->String:
	var lock=_lock(path)
	return str([stamp(absolute(path)),stamp(checks_path(path)),"free" if owned else lock.token,_stages(path),_entries(path),stamp(absolute(path)+".bak")]).sha256_text()

static func status(db)->Dictionary:
	var path=absolute(db.path)
	var lock=_lock(path)
	var rows=[]
	var current=token(path)
	for id in _entries(path):
		rows.append(_read(path,id))
	var state="Current world unavailable" if db.failure else "Verified"
	var migration="Open a valid world to check upgrade and save compatibility."
	var problem=db.check_disk()
	if problem:state=problem.left(280)
	else:
		state+="   ·   "+("Partitioned" if db.world.has("partition") else "Single file")
		var chain=db.world.get("migrations",[])
		migration="World v1   ·   CP09 compatible   ·   No project conversion needed"
		if not chain:migration+="   ·   No save migrations"
		elif Parts.Migration.fingerprint(db.world) in chain.back().target:migration+="   ·   %d approved save %s"%[chain.size(),"migration" if chain.size()==1 else "migrations"]
		else:migration+="   ·   Prior save migrations no longer lead to this revision"
	var available=rows.filter(func(row):return row.error=="").size()
	state+="   ·   %d %s"%[available,"backup" if available==1 else "backups"]
	if rows.size()>available:state+="   ·   %d damaged"%(rows.size()-available)
	if lock.state=="busy":state+="   ·   Writer active"
	if lock.state=="unsafe":state+="   ·   Check the project lock"
	var legacy=path+".bak"
	if available==0 and _plain(legacy) and FileAccess.file_exists(legacy):
		var previous=db.read_world(legacy)
		if previous.has("world"):state+="   ·   Legacy copy available"
		rows.append({"id":"legacy","title":previous.get("world",{}).get("title","Previous world"),"revision":previous.get("revision",""),"time":"Legacy .bak","reason":"World only","checks":false,"error":previous.get("error","")})
	return {"status":state,"migration":migration,"interrupted":lock.state=="interrupted","busy":lock.state in ["busy","unsafe"],"token":current,"backups":rows}

# A restore commits the world first. The durable journal selects the correct
# checks by the root revision after interruption. Existing checks can only
# change from one of the two reviewed values to the other.
static func _journal(path:String)->String:
	return absolute(path)+".grove-write/restore"

static func _begin(path:String,before:String,after:String,previous,next)->String:
	var raw=JSON.stringify({"before":before,"after":after,"previous":previous,"next":next})
	var text=raw.sha256_text()+"\n"+raw
	return _write(_journal(path),text.to_utf8_buffer(),text.sha256_text())

static func _finish(path:String)->String:
	var file=_journal(path)
	if not FileAccess.file_exists(file):return ""
	var contents=_text(file,MAX_CHECKS*12+512)
	if contents.has("error"):return contents.error
	var raw=contents.text.substr(65)
	var entry=Parts._decode(raw).get("data",{})
	if contents.text.left(64)!=raw.sha256_text() or not entry.has_all(["before","after","previous","next"]) or not Parts._hex(entry.after):
		return "Damaged restore journal. Keep a copy of the project and lock for inspection."
	var root=stamp(path)
	if root!=entry.before and root!=entry.after:return STALE
	var checks=checks_path(path)
	var live=_text(checks,MAX_CHECKS)
	if live.has("error"):return live.error
	if live.text!=entry.previous and live.text!=entry.next:return STALE
	var target=entry.next if root==entry.after else entry.previous
	if target!=null and (not target is String or target.to_utf8_buffer().size()>MAX_CHECKS or target.to_utf8_buffer().has(0)):
		return "Invalid saved checks. Inspect the restore journal."
	if live.text!=target:
		if target==null:
			if DirAccess.remove_absolute(checks)!=OK:return "Cannot remove the newer checks."
		else:
			var issue=_write(checks,target.to_utf8_buffer(),target.sha256_text())
			if issue:return issue
	if stamp(checks)!=("missing" if target==null else target.sha256_text()):return STALE
	if DirAccess.remove_absolute(file)!=OK:return "Cannot close the restore journal."
	return ""

# Collect the pinned scenes used by a table of props.
static func _pins(world:Dictionary,pins:Dictionary):
	for prop in world.get("props",{}).values():
		var mesh=prop.get("mesh") if prop is Dictionary else null
		if mesh is Dictionary and mesh.get("profile")=="scene":pins[mesh.sha256]=true

# Write a scene to its pinned path, named by its SHA-256. A verified pinned
# copy is never rewritten. Godot's editor does not list the folder.
static func pin(data:PackedByteArray,sha:String)->String:
	var target=SceneArt.path(sha)
	if stamp(target)==sha:return ""
	var dir=SceneArt.DIRECTORY
	if not DirAccess.dir_exists_absolute(dir) and DirAccess.make_dir_recursive_absolute(dir)!=OK:return "Cannot create "+dir+"."
	var ignore=dir.path_join(".gdignore")
	if not FileAccess.file_exists(ignore):
		var issue=_write(ignore,PackedByteArray(),"".sha256_text())
		if issue:return issue
	return _write(target,data,sha)

# Repair a page only from bytes whose digest matches its immutable filename.
# A verified existing page is never rewritten.
static func _repair(path:String,blobs:Dictionary)->String:
	if not blobs:return ""
	var pages=Parts.directory(path)
	var parent=DirAccess.open(pages.get_base_dir())
	if not parent or parent.is_link(pages.get_file()):return "Cannot restore to a linked page folder."
	if not DirAccess.dir_exists_absolute(pages) and DirAccess.make_dir_absolute(pages)!=OK:return "Cannot create the matching page folder."
	for sha in blobs:
		var dest=Parts.blob_path(path,sha)
		if not _plain(dest):return "A link or directory occupies a page."
		if stamp(dest)!=sha:
			var issue=_write(dest,blobs[sha],sha)
			if issue:return issue
	return ""

static func _restore_locked(db,path:String,id:String,reviewed:String)->String:
	if token(path,true)!=reviewed:return STALE
	var before=stamp(path)
	if before!="missing" and not Parts._hex(before):return "Cannot replace this project file."
	if before!=db.revision:return "Reload the current project before restoring a backup."
	var checks=_text(checks_path(path),MAX_CHECKS)
	if checks.has("error"):return checks.error
	var backup={}
	if id=="legacy":
		var legacy=path+".bak"
		if not _plain(legacy):return "Cannot recover a linked backup."
		var previous=db.read_world(legacy)
		if previous.has("error"):return previous.error
		backup={"raw":FileAccess.get_file_as_string(legacy),"revision":previous.revision,"text":checks.text,"blobs":{}}
		if backup.raw.sha256_text()!=previous.revision:return STALE
	else:
		if id not in _entries(path):return "Choose a listed backup."
		backup=_read(path,id,true)
		if backup.error:return backup.error
	var intact=db.read_world(path).has("world")
	if intact==(db.failure!=""):return "Project health changed. Reload it before restoring."
	if intact and before==backup.revision and checks.text==backup.text:return "That world and its checks are already current."
	if token(path,true)!=reviewed:return STALE
	if intact:
		var issue=capture(path,before,"Before restore")
		if issue:return issue
	var problem=_repair(path,backup.blobs)
	for sha in backup.get("scenes",{}):
		if not problem:problem=pin(backup.scenes[sha],sha)
	if problem:return problem
	# Resolve and validate the complete design before publishing the root.
	var candidate=Parts.read_snapshot(path,backup.raw) if backup.blobs else {"world":db.parse(backup.raw)}
	if candidate.has("error"):return candidate.error
	var validated=db.verify(candidate.world)
	if validated.has("error"):return validated.error
	if stamp(path)!=before or stamp(checks_path(path))!=checks.sha:return STALE
	if checks.text!=backup.text:
		problem=_begin(path,before,backup.revision,checks.text,backup.text)
		if problem:return problem
	if before!=backup.revision:
		problem=db._install(path,backup.raw,before if intact else "")
	if problem:
		# No commit means the original checks still apply.
		var rollback=_finish(path)
		return rollback if rollback else problem
	var finalized=_finish(path)
	if finalized:return "The world was restored. Finish recovering checks from Backups. "+finalized
	return ""

static func restore(db,id:String,reviewed:String)->String:
	var path=absolute(db.path)
	if not db._valid_destination(path) or reviewed=="" or reviewed!=token(path):return STALE
	var issue=reserve(path)
	if issue:return issue
	issue=_restore_locked(db,path,id,reviewed)
	release(path)
	if issue:return issue
	return db.open()

static func interrupted(db,reviewed:String)->String:
	var path=absolute(db.path)
	if reviewed=="" or token(path)!=reviewed or _lock(path).state!="interrupted":return STALE
	var lock=path+".grove-write"
	if not DirAccess.dir_exists_absolute(lock):
		var reserved=reserve(path)
		if reserved:return reserved
		if token(path,true)!=reviewed:
			release(path)
			return STALE
		DirAccess.remove_absolute(lock.path_join("owner"))
	var dir=DirAccess.open(lock)
	if not dir:return "Cannot read the interrupted write."
	dir.include_hidden=true
	if dir.get_directories().size()>0:return "Unexpected directory in the writer lock. Inspect it first."
	var staged=[]
	for child in dir.get_files():
		if child in ["restore","owner"]:continue
		var nonce=child.get_slice(".stage-",1)
		if not (child.begins_with("restore.stage-") or child.begins_with("owner.stage-")) or nonce.length()!=16 or not nonce.is_valid_hex_number(false):
			return "Unexpected file in the writer lock. Inspect it first."
		staged.append(lock.path_join(child))
	for suffix in _stages(path):staged.append(path+suffix)
	# Preserve interrupted staging bytes separately. They have never been
	# committed and must not be silently promoted over the current project.
	for file in staged:
		var destination=folder(path)
		var parent=DirAccess.open(path.get_base_dir())
		if not parent or parent.is_link(destination.get_file()) or not _plain(file):return "Cannot move linked staging files."
		if not DirAccess.dir_exists_absolute(destination) and DirAccess.make_dir_absolute(destination)!=OK:return BLOCKED
		var output=destination.path_join("interrupted-"+Crypto.new().generate_random_bytes(8).hex_encode()+".raw")
		if DirAccess.rename_absolute(file,output)!=OK:return "Cannot preserve the interrupted staging file."
	var issue=_finish(path)
	if issue:return issue
	release(path)
	if DirAccess.dir_exists_absolute(lock):return "Could not release the interrupted write."
	db.open()
	return ""

