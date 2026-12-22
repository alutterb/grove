@tool
extends RefCounted
## Single source of truth for both editor and command line. A plan is pure data.
## A model proposes changes to the world. Only the editor chooses disk paths.
const RoomGroup = preload("res://addons/grove/room_group.gd")
const Graph = preload("res://addons/grove/graph.gd")
const Parts = preload("res://runtime/partitions.gd")
const Recovery=preload("res://addons/grove/recovery.gd")
const WORLD = "res://world/game.json"
const MAX_BYTES = 16777216
const LIMIT = 24
const MANAGED = ["version","format","migrations"]
const _SIGNAL := &"grove_signal"
const _PERSON_STOP := &"person_stop"
const _PERSON_NOTE := &"person_note"
const _RETRYABLE := &"retryable"
const _UNCHANGED := &"unchanged"
const REMOVABLE = {"dialogue":["translations","variants","expression"],"actors":["speed","elevation","schedule","reaction","rig","voice","mind","expression"],"goals":["timer"],"factions":["links","drift"],
	"zones":["terrain","triangle_limit"],"props":["box_size","room_id","texture","solid","mesh","finish","lod","elevation","arrival_elevation","level"],"enemies":["tactics","rig","expression","kind","box_size","texture","mesh","finish","lod","building","level"],"items":["weapon"]}
var path: String
var world: Dictionary = {}
var history: Array = []
var future: Array = []
var revision = ""
var failure = ""
var _manifest = ""

func _init(target:String = WORLD):
	path = target

static func blank() -> Dictionary:
	return {"version":1,"title":"Untitled","start":"main","spawn":[0,7],
		"theme":{"mood":"neutral","graphics":"standard","voice":"neutral","notes":""},
		"zones":{"main":{"name":"Main","style":"empty"}},
		"actors":{},"props":{},"enemies":{},"items":{},"factions":{},"quests":{},"dialogue":{}}

static func parse(raw:String) -> Dictionary:
	var reader = JSON.new()
	if reader.parse(raw) != OK:
		return {"error":"Invalid JSON at line %d. %s" % [reader.get_error_line(),reader.get_error_message()]}
	if not reader.data is Dictionary:
		return {"error":"Expected a JSON object."}
	return reader.data

# Keep decoded model JSON separate from Grove's own error/signal dictionaries.
static func parse_object(raw:String) -> Dictionary:
	var reader = JSON.new()
	if reader.parse(raw) != OK:
		return {"error":"Invalid JSON at line %d. %s" % [reader.get_error_line(),reader.get_error_message()]}
	if not reader.data is Dictionary:
		return {"error":"Expected a JSON object."}
	return {"doc":reader.data}

# Internal result signals use StringName values, which JSON.parse never produces.
static func person_issue(message:String,stops:bool=true) -> Dictionary:
	return {"error":message,_SIGNAL:_PERSON_STOP if stops else _PERSON_NOTE}

static func is_person(result) -> bool:
	return result is Dictionary and typeof(result.get(_SIGNAL))==TYPE_STRING_NAME and result.get(_SIGNAL) in [_PERSON_STOP,_PERSON_NOTE]

static func person_stops(result) -> bool:
	return result is Dictionary and typeof(result.get(_SIGNAL))==TYPE_STRING_NAME and result.get(_SIGNAL)==_PERSON_STOP

static func retry_issue(message:String,extra:Dictionary={}) -> Dictionary:
	var out = extra.duplicate()
	out.error = message
	out[_SIGNAL] = _RETRYABLE
	return out

static func is_retryable(result) -> bool:
	return result is Dictionary and typeof(result.get(_SIGNAL))==TYPE_STRING_NAME and result.get(_SIGNAL)==_RETRYABLE

static func unchanged_issue(message:String) -> Dictionary:
	return {"error":message,_SIGNAL:_UNCHANGED}

static func is_unchanged(result) -> bool:
	return result is Dictionary and typeof(result.get(_SIGNAL))==TYPE_STRING_NAME and result.get(_SIGNAL)==_UNCHANGED

static func _load(source:String) -> Dictionary:
	var loaded=Parts.read(source)
	if loaded.has("error"): return loaded
	var errors=Graph.errors(loaded.world)
	if errors: return {"error":"\n".join(errors)}
	return loaded

static func read_world(source:String) -> Dictionary:
	var loaded=_load(source)
	if loaded.has("error"): return loaded
	return {"world":loaded.world,"revision":loaded.revision}

func check_disk() -> String:
	if failure: return failure
	if revision=="": return "Reload this world before applying."
	return Parts.audit(path,revision)

func open() -> String:
	var loaded = _load(path)
	if loaded.has("error"):
		revision = _stamp(path)
		failure = "Could not open %s. %s" % [path,loaded.error]
		return failure
	_manifest = ""
	if loaded.has("pages"):
		_manifest = FileAccess.get_file_as_string(path)
		if _manifest.sha256_text()!=loaded.revision:
			failure = "Another editor changed the world while opening it. Reload the project."
			return failure
	world = loaded.world
	revision = loaded.revision
	history.clear()
	future.clear()
	failure = ""
	return ""

# A design lock guards the generator recipe through all ordinary patch paths.
# An explicit unlock is a separate operation. Generic placement, links and
# material overrides remain independent of the underlying design.
static func design_change(obj:Dictionary,patch:Dictionary)->String:
	var before=obj.get("mesh")
	if not before is Dictionary or before.get("profile")!="atelier" or before.get("locked")!=true or not patch.has("mesh"):return ""
	var candidate=before.duplicate(true)
	candidate.locked=false
	if patch.mesh==candidate or patch.mesh==before:return ""
	return "Unlock the design of "+str(obj.get("name","this asset"))+" before changing its mesh."

static func merge_record(record:Dictionary,tab:String,patch:Dictionary):
	record.merge(patch.duplicate(true),true)
	for key in REMOVABLE.get(tab,[]):
		if patch.has(key) and patch[key]==null:record.erase(key)

# Only the local room compiler adds a PackedStringArray. JSON replies decode
# to ordinary Arrays and must still contain just the operations.
static func valid_plan(plan:Dictionary) -> bool:
	if plan.size()!=1 and not (plan.size()==2 and plan.get("room_warnings") is PackedStringArray):
		return false
	return plan.get("ops") is Array and not plan.ops.is_empty()

static func apply(base:Dictionary, plan:Dictionary) -> Dictionary:
	if plan.has("error"):
		return {"error":str(plan.error)}
	if not valid_plan(plan):
		return {"error":"Expected a nonempty ops array."}
	var w = base.duplicate(true)
	for i in plan.ops.size():
		var result = apply_edit(w,plan.ops[i],i+1)
		if result.has("error"): return result
	return verify(w)

# Mutate a private draft only after the edit's structural checks pass.
# Callers still verify executable content, file references and world pages.
static func apply_edit(w:Dictionary,edit,number:int) -> Dictionary:
	var at = "Edit %d. " % number
	if not edit is Dictionary or not edit.get("op") in ["put","patch","remove","project"]:
		return {"error":at + "Unsupported operation."}
	var v = edit.get("value")
	if edit.op != "remove" and (not v is Dictionary):
		return {"error":at + "Supply a record."}
	if edit.op == "project":
		if edit.size() != 2:
			return {"error":at + "Project takes a value only."}
		for key in v:
			if key in Graph.TABLES or key in MANAGED:
				return {"error":at + "Use record operations for tables. Grove manages the file version and migrations."}
		w.merge(v.duplicate(true),true)
		for key in ["simulation","builds","localization","lore","memory","components","bindings","saves","exchange","diplomacy","partition","textures","spawn_elevation"]:
			if v.has(key) and v[key]==null: w.erase(key)
		return {}
	var tab = edit.get("table")
	var id = edit.get("id")
	if tab not in Graph.TABLES or not id is String or not Graph.is_id(id):
		return {"error":at + "Use a valid world table and ID."}
	if edit.size() != (3 if edit.op == "remove" else 4):
		return {"error":at + "Unexpected operation fields."}
	var items = w.get(tab,{})
	if edit.op == "put":
		if items.has(id):
			return {"error":at + tab + "." + id + " already exists. Patch it or choose a new ID."}
		items[id] = v.duplicate(true)
		w[tab] = items
	elif not items.has(id):
		return {"error":at + "Unknown record " + tab + "." + id + "."}
	elif edit.op == "remove":
		if tab=="props" and RoomGroup.is_room(items[id]):
			# Deleting a shell must never silently delete its contents.
			for child in RoomGroup.members(w,id):items[child].erase("room_id")
		items.erase(id)
	else:
		if tab in Graph.Forge.SceneArt.TABLES:
			var blocked=design_change(items[id],v)
			if blocked:return person_issue(at+blocked,false)
		if tab=="props":
			for change in RoomGroup.children(w,id,v):
				items[change.id].merge(change.value,true)
		merge_record(items[id],tab,v)
	return {}

# Check one edit against a small world with only its record. Later edits cannot
# hide unsafe content, and the rest of the project is not copied or reparsed.
static func check_edit(w:Dictionary,edit:Dictionary,number:int) -> Dictionary:
	var probe = blank()
	for table in Graph.REQUIRED: probe[table] = {}
	if edit.op=="project":
		for key in w:
			if key not in Graph.TABLES: probe[key] = w[key]
	elif w.get(edit.table,{}).has(edit.id):
		probe[edit.table] = {edit.id:w[edit.table][edit.id].duplicate(true)}
	var result = apply_edit(probe,edit,number)
	if result.has("error"): return result
	var broken = Graph.errors(probe)
	return {"error":"\n".join(broken)} if broken else {}

static func verify(w:Dictionary) -> Dictionary:
	var broken = Graph.errors(w)
	if broken.size() > 0:
		return {"error":"\n".join(broken)}
	if w.has("partition"):
		var problem=Parts.check(w)
		if problem: return {"error":problem}
	return {"world":w}

static func compare(a:Dictionary,b:Dictionary) -> Array:
	var changes = []
	for k in a.merged(b):
		if k in Graph.TABLES: continue
		if a.has(k)!=b.has(k) or a.get(k) != b.get(k):
			changes.append({"record":"World","field":k,"before":a.get(k),"after":b.get(k)})
	for table in Graph.TABLES:
		for id in a.get(table,{}):
			var record = table + "." + id
			if not b.get(table,{}).has(id):
				changes.append({"record":record,"field":"Remove","before":a[table][id],"after":null})
				continue
			var lhs = a[table][id]
			var rhs = b[table][id]
			if lhs == rhs: continue
			var fields = lhs.keys()
			for key in rhs:
				if key not in fields: fields.append(key)
			for key in fields:
				if lhs.has(key)!=rhs.has(key) or lhs.get(key) != rhs.get(key):
					changes.append({"record":record,"field":key,"before":lhs.get(key),"after":rhs.get(key)})
		for id in b.get(table,{}):
			if not a.get(table,{}).has(id):
				changes.append({"record":table+"."+id,"field":"Add","before":null,"after":b[table][id]})
	return changes

static func encode(w:Dictionary) -> String:
	return JSON.stringify(w,"\t",true,true)+"\n"

# The root path is the commit point. A partition manifest only becomes visible
# after all referenced immutable pages have been written and checked.
static func _validated_bundle(w:Dictionary) -> Dictionary:
	var errors=Graph.errors(w)
	if errors: return {"error":"\n".join(errors)}
	# prepare checks the same limits as check, while retaining the page
	# bytes. Avoid compiling a large project twice on every commit.
	return bundle(w)

static func bundle(w:Dictionary) -> Dictionary:
	if w.has("partition"): return Parts.prepare(w)
	var raw=encode(w)
	return {"raw":raw,"blobs":{}}

static func _install(file_path:String,raw:String,expected:String="") -> String:
	var temp=file_path+".grove-tmp"
	var parent=DirAccess.open(temp.get_base_dir())
	if not parent or parent.is_link(file_path.get_file()) or parent.is_link(temp.get_file()) or parent.file_exists(temp.get_file()):
		return "Cannot safely stage the new file."
	var out=FileAccess.open(temp,FileAccess.WRITE)
	if not out: return "Cannot write a temporary file beside the project."
	var written=out.store_string(raw)
	out.flush()
	out.close()
	if not written or FileAccess.get_file_as_string(temp)!=raw:
		DirAccess.remove_absolute(temp)
		return "Could not verify the new file."
	if expected!="":
		var previous=FileAccess.get_file_as_string(file_path)
		if previous.sha256_text()!=expected:
			DirAccess.remove_absolute(temp)
			return "Another editor changed this project. Reload before applying."
		var problem=_install(file_path+".bak",previous)
		if problem:
			DirAccess.remove_absolute(temp)
			return "Cannot create a recovery copy. "+problem
	if expected!="" and FileAccess.get_sha256(file_path)!=expected:
		DirAccess.remove_absolute(temp)
		return Parts.WRONG_REVISION
	if DirAccess.rename_absolute(temp,file_path)!=OK:
		DirAccess.remove_absolute(temp)
		return "Could not publish the new file."
	return ""

static func _publish_locked(target:String,compiled:Dictionary,expected:String,reason="World edit") -> String:
	# Check every previously referenced page before writing anything, including
	# pages which a proposed edit would replace or cease to reference.
	if expected!="":
		var stale=Parts.audit(target,expected)
		if stale: return stale
		for suffix in [".grove-tmp",".bak.grove-tmp"]:
			if not Recovery._plain(target+suffix) or FileAccess.file_exists(target+suffix):
				return "Review the previous write before saving. A staging file remains."
		var backup=Recovery.capture(target,expected,reason)
		if backup:return backup
	if not compiled.blobs.is_empty():
		var issue=Parts.publish(target,compiled.blobs)
		if issue: return issue
	return _install(target,compiled.raw,expected)

static func _valid_destination(target:String) -> bool:
	var canonical=ProjectSettings.globalize_path(target).simplify_path().replace("\\","/").to_lower()
	return not (target.is_empty() or canonical.ends_with(".bak") or canonical.ends_with(".parts") or ".parts/" in canonical or ".grove-backups/" in canonical or ".grove-write/" in canonical or canonical.ends_with(".grove-backups") or canonical.ends_with(".grove-write") or canonical.get_file()=="checks.txt")

static func _publish(target:String,compiled:Dictionary,expected:String="") -> String:
	if not _valid_destination(target):
		return "Choose a world path outside the page and backup files."
	var final_path=ProjectSettings.globalize_path(target).simplify_path()
	# Two Grove processes must not both pass the revision check and then
	# publish competing roots. An exclusive directory covers this short write.
	var issue=Recovery.reserve(final_path)
	if issue:return issue
	var reason="World edit"
	if not expected and FileAccess.file_exists(final_path):
		var existing=read_world(final_path)
		if existing.has("error") and compiled.blobs and FileAccess.get_sha256(final_path)==compiled.raw.sha256_text():
			# An orphaned copy of this exact manifest needs only its missing
			# immutable pages. Leave the root untouched during the repair.
			issue=Parts.publish(final_path,compiled.blobs)
			if not issue:issue=Parts.audit(final_path,compiled.raw.sha256_text())
			Recovery.release(final_path)
			return issue
		if existing.has("error"):
			issue="Choose another destination. The existing file is not a readable Grove world."
		else:
			expected=existing.revision
			reason="Export replacement"
	if not issue:issue=_publish_locked(final_path,compiled,expected,reason)
	Recovery.release(final_path)
	return issue

static func export_world(w:Dictionary,target:String) -> String:
	if ProjectSettings.globalize_path(target).simplify_path()==ProjectSettings.globalize_path(WORLD).simplify_path():
		return "Export to a separate path. Apply changes through the editor."
	var compiled=_validated_bundle(w)
	if compiled.has("error"): return compiled.error
	return _publish(target,compiled)

func _write(next:Dictionary,expected:String) -> String:
	if failure: return failure
	if expected!=revision or revision=="":
		return "The project changed. Rebuild the preview first."
	if next==world: return "No changes to apply."
	var compiled=_validated_bundle(next)
	if compiled.has("error"): return compiled.error
	var err=_publish(path,compiled,expected)
	if err: return err
	revision=compiled.raw.sha256_text()
	_manifest=compiled.raw if next.has("partition") else ""
	world=next.duplicate(true)
	return ""

# Recovery is separate from normal commit. It cannot overwrite a working
# project with an older snapshot or rotate a bad root into the good backup.
static func _stamp(target:String) -> String:
	if not FileAccess.file_exists(target): return "missing"
	return FileAccess.get_sha256(target)

func _recover_locked(file_path:String,expected:String,backup_revision:String) -> String:
	if expected=="" or _stamp(file_path)!=expected:
		return "The damaged project changed. Reload before recovery."
	if read_world(file_path).has("world"):
		return "The current project is readable again. Reload it first."
	var previous=read_world(file_path+".bak")
	if previous.has("error"): return "Cannot recover the backup. "+previous.error
	if backup_revision!="" and previous.revision!=backup_revision:
		return "The backup changed since preview. Review it again."
	var raw=FileAccess.get_file_as_string(file_path+".bak")
	if _stamp(file_path)!=expected or raw.sha256_text()!=previous.revision:
		return "A file changed during recovery. Reload and try again."
	return _install(file_path,raw)

func restore_backup(expected:String,backup_revision:String="") -> String:
	if not failure or expected!=revision or not _valid_destination(path):
		return "Recovery is only available for a failed project load."
	var file_path=ProjectSettings.globalize_path(path).simplify_path()
	var issue=Recovery.reserve(file_path)
	if issue:return issue
	issue=_recover_locked(file_path,expected,backup_revision)
	Recovery.release(file_path)
	if issue: return issue
	return open()

# A partitioned revision keeps only its compact root in the undo stack.
# The immutable pages it references also support already running games.
func _snapshot() -> Variant:
	return _manifest if _manifest!="" else world

func commit(next:Dictionary,expected:String) -> String:
	var original = _snapshot()
	var err = _write(next,expected)
	if err == "":
		history.append(original)
		if history.size() > LIMIT: history.pop_front()
		future.clear()
	return err

func travel(back:bool) -> String:
	var source = history if back else future
	var target = future if back else history
	if source.is_empty(): return "No history in this direction."
	var previous = source.back()
	if previous is String:
		var restored=Parts.read_snapshot(path,previous)
		if restored.has("error"): return "Cannot restore history. "+restored.error
		previous=restored.world
	var original = _snapshot()
	var err = _write(previous,revision)
	if err == "":
		source.pop_back()
		target.append(original)
	return err

func recovery_status()->Dictionary:
	return Recovery.status(self)

func restore_snapshot(id:String,reviewed:String)->String:
	return Recovery.restore(self,id,reviewed)

func recover_interrupted(reviewed:String)->String:
	return Recovery.interrupted(self,reviewed)
