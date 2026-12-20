@tool
extends RefCounted
## Publish focused edits without serializing a world full of index placeholders.
## A history entry is the exact prior manifest, with all pages kept immutable.
const Store=preload("res://addons/grove/workspace.gd")
const Parts=preload("res://runtime/partitions.gd")
const PageLens=preload("res://addons/grove/page_lens.gd")
const PageWriter=preload("res://addons/grove/page_writer.gd")

var path:String=""
var revision:String=""
var lens=PageLens.new()
var history:Array=[]
var future:Array=[]
var last_write:Dictionary={}
var _raw:String=""

func close()->void:
	lens.close()
	history.clear()
	future.clear()
	last_write={}
	revision=""
	_raw=""
	path=""

func open(target:String,capacity:int=4)->String:
	if not _allowed(target):return "Choose an editable world JSON file outside the page directory."
	var next=PageLens.new()
	var issue=next.open(target,capacity)
	if issue:return issue
	var raw=FileAccess.get_file_as_string(target)
	if raw.sha256_text()!=next.revision:return Parts.WRONG_REVISION
	close()
	path=target
	revision=next.revision
	_raw=raw
	lens=next
	return ""

func commit(edits:Dictionary,expected:String)->String:
	if revision=="" or expected!=revision:return "The project changed. Rebuild the preview first."
	if edits.is_empty():return "No changes to apply."
	var compiled=PageWriter.compile(path,expected,edits)
	if compiled.has("error"):return compiled.error
	if compiled.raw==_raw:return "No changes to apply."
	var previous=_raw
	var issue=_publish(compiled,expected)
	if issue:return issue
	history.append(previous)
	if history.size()>Store.LIMIT:history.pop_front()
	future.clear()
	last_write=compiled.stats.duplicate(true)
	return ""

func travel(back:bool)->String:
	var source=history if back else future
	var target=future if back else history
	if source.is_empty():return "No history in this direction."
	var requested=source.back()
	if not requested is String:return "Invalid history entry."
	# Check retired pages before rotating the good backup or moving either cursor.
	var issue=PageWriter.validate_snapshot(path,requested)
	if issue:return "Cannot restore history. "+issue
	var previous=_raw
	issue=_publish({"raw":requested,"blobs":{}},revision)
	if issue:return issue
	source.pop_back()
	target.append(previous)
	last_write={"history":"undo" if back else "redo","written_payload_pages":0}
	return ""

func _publish(compiled:Dictionary,expected:String)->String:
	var issue=_check_target(path,true)
	if issue:return issue
	var capacity=int(lens.stats().capacity)
	issue=Store._publish(path,compiled,expected)
	if issue:return issue
	# Store._publish checks the current manifest and all referenced files while
	# holding its writer lock. Another writer may publish after it releases it.
	var next=PageLens.new()
	issue=next.open(path,capacity)
	if issue or next.revision!=compiled.raw.sha256_text():
		close()
		return "The edit was published but the project changed while reopening. Reload from disk. "+issue
	lens.close()
	lens=next
	revision=next.revision
	_raw=compiled.raw
	return ""

static func _allowed(target:String)->bool:
	return target.get_extension().to_lower()=="json" and Store._valid_destination(target)

# Resolve directory aliases for containment and identity comparisons. A linked
# root itself is never a writing target. Ordinary symlinked project folders
# (including system /tmp aliases) can still hold a Grove world.
static func _address(target:String)->String:
	var full=ProjectSettings.globalize_path(target).simplify_path()
	var parent=DirAccess.open(full.get_base_dir())
	if not parent or parent.is_link(full):return ""
	for _i in 16:
		var folder=full.get_base_dir()
		while not folder.is_empty() and folder!=folder.get_base_dir() and not parent.is_link(folder):
			folder=folder.get_base_dir()
		if folder.is_empty() or folder==folder.get_base_dir():return full
		var linked=parent.read_link(folder)
		if linked=="":return ""
		if not linked.is_absolute_path():linked=folder.get_base_dir().path_join(linked)
		full=linked.path_join(full.substr(folder.length()).trim_prefix("/")).simplify_path()
	return ""

static func _check_target(target:String,replace:bool)->String:
	if not _allowed(target) or not _allowed(_address(target)):return "Choose a world JSON file outside the page directory."
	var full=ProjectSettings.globalize_path(target).simplify_path()
	var parent=DirAccess.open(full.get_base_dir())
	if not parent:return "Choose an existing folder for the world."
	var name=full.get_file()
	for suffix in ["",".bak",".parts",".grove-tmp",".bak.grove-tmp"]:
		var child=name+suffix
		if parent.is_link(child):return "Choose a world path without linked files or a linked page folder."
		if parent.dir_exists(child) and suffix!=".parts":return "A directory occupies "+child+"."
		if parent.file_exists(child) and suffix not in ["",".bak"]:return "A file occupies "+child+"."
	if replace!=parent.file_exists(name):
		return "Choose a new file or supply the revision of the world being replaced."
	if not replace and (parent.dir_exists(name+".parts") or parent.file_exists(name+".bak")):
		return "Choose a new file without existing pages or a backup."
	if replace and parent.file_exists(name+".bak"):
		var backup=Parts._root(full+".bak")
		if backup.has("error") or (not backup.head.has("format") and not Store.Graph.errors(backup.head).is_empty()):
			return "Move the unrelated or damaged backup before saving."
	return ""

## Explicit expected applies to the destination only. An empty expected value
## can never replace a file. All file paths come from the editor's file pickers.
static func copy_world(source:String,destination:String,expected:String="")->String:
	var src=ProjectSettings.globalize_path(source).simplify_path()
	var dst=ProjectSettings.globalize_path(destination).simplify_path()
	var resolved=_address(source)
	if not _allowed(source) or not _allowed(resolved) or resolved.to_lower()==_address(destination).to_lower():
		return "Choose distinct source and destination world files."
	var issue=_check_target(dst,expected!="")
	if issue:return issue
	issue=Store.Recovery.reserve(dst)
	if issue:return issue
	issue=_copy_locked(src,dst,expected)
	Store.Recovery.release(dst)
	return issue

static func _copy_locked(src:String,dst:String,expected:String)->String:
	# Repeat the existence check under the same lock used by the main editor.
	var issue=_check_target(dst,expected!="")
	if issue:return issue
	if expected!="":
		issue=Parts.audit(dst,expected)
		if issue:return issue
		var existing=Parts._root(dst)
		if existing.has("error") or existing.revision!=expected:return Parts.WRONG_REVISION
		if not existing.head.has("format") and Store.read_world(dst).has("error"):
			return "Only replace a valid Grove design."
	var source=Parts._root(src)
	if source.has("error"):return source.error
	if not source.head.has("format"):return "Focused editing needs a partitioned source."
	var raw=FileAccess.get_file_as_string(src)
	if raw.sha256_text()!=source.revision:return Parts.WRONG_REVISION
	issue=PageWriter.validate_snapshot(src,raw)
	if issue:return issue
	# Only descriptors in the selected revision are copied. Unrelated files,
	# backups and old revisions do not travel with the new design.
	var entries=source.head.catalog+source.head.payloads
	for entry in entries:
		issue=_transfer(src,dst,entry)
		if issue:break
	if not issue and FileAccess.get_sha256(src)!=source.revision:
		issue="The source changed while copying. Reopen it before retrying."
	if not issue and not expected and FileAccess.file_exists(dst):
		issue="A file appeared at the destination. Choose a new name."
	if not issue:issue=Store._publish_locked(dst,{"raw":raw,"blobs":{}},expected,"Import")
	if issue and not expected and not FileAccess.file_exists(dst):
		# The destination had no page directory before this copy. Remove only
		# files with the exact bytes just published, leaving unrelated data alone.
		var parent=DirAccess.open(dst.get_base_dir())
		if parent and not parent.is_link(dst.get_file()+".parts"):
			for entry in entries:
				var file=Parts.blob_path(dst,entry.sha)
				if FileAccess.file_exists(file) and FileAccess.get_sha256(file)==entry.sha:
					DirAccess.remove_absolute(file)
			DirAccess.remove_absolute(Parts.directory(dst))
	return issue

static func _transfer(src:String,dst:String,entry:Dictionary)->String:
	var file=FileAccess.open(Parts.blob_path(src,entry.sha),FileAccess.READ)
	if not file or file.get_length()!=entry.bytes:return "A source page is missing or incomplete."
	var bytes=file.get_buffer(int(entry.bytes))
	file.close()
	if Parts._sha(bytes)!=entry.sha:return "A source page changed while copying."
	return Parts.publish(dst,{entry.sha:bytes})

