@tool
extends RefCounted
## Atomic persistence for an in-progress GameDraft beside the active project file.
## Never modifies the project file itself.
const Graph = preload("res://addons/grove/graph.gd")
const SUFFIX = ".grove-draft.json"
const TEMP_SUFFIX = ".grove-draft.tmp"
const FORMAT_VERSION = 1

static func path_for(project_path:String) -> String:
	if project_path.is_empty(): return ""
	return ProjectSettings.globalize_path(project_path).simplify_path() + SUFFIX

static func _plain(path:String) -> bool:
	var dir = DirAccess.open(path.get_base_dir())
	return dir != null and not dir.is_link(path.get_file()) and not dir.dir_exists(path.get_file())

static func exists(project_path:String) -> bool:
	var target = path_for(project_path)
	return not target.is_empty() and _plain(target) and FileAccess.file_exists(target)

static func _saved_id(project_path:String) -> String:
	var json = JSON.new()
	if json.parse(FileAccess.get_file_as_string(path_for(project_path))) != OK or not json.data is Dictionary: return ""
	return str(json.data.get("id", ""))

## Only a draft's own proposal may replace or remove it. An explicit Discard
## draft calls clear() instead.
static func may_change(project_path:String, id:String) -> bool:
	return not exists(project_path) or (not id.is_empty() and _saved_id(project_path) == id)

static func finish(project_path:String, id:String) -> void:
	if may_change(project_path, id): clear(project_path)

static func unfinished(saved:Dictionary) -> bool:
	return not str(saved.get("note", "")).is_empty() or saved.has("pending_find") or saved.has("pending_read") or not saved.get("owed", []).is_empty()

static func save(project_path:String, data:Dictionary) -> String:
	var target = path_for(project_path)
	if target.is_empty(): return ""
	if not may_change(project_path, str(data.get("id", ""))):
		return "An earlier saved draft is still on disk, so Grove did not save this request as a draft. Continue or discard the earlier draft to save new ones."
	var temp = ProjectSettings.globalize_path(project_path).simplify_path() + TEMP_SUFFIX
	if not _plain(target) or not _plain(temp):
		return "Cannot save draft beside a linked file or directory."
	var payload = {
		"version":FORMAT_VERSION,
		"id":str(data.get("id", "")),
		"kind":str(data.get("kind", "extend")),
		"base_revision":str(data.get("base_revision", "")),
		"prompt":str(data.get("prompt", "")),
		"active":data.get("active", {}),
		"draft":data.get("draft", {}),
		"operations":data.get("operations", []),
		"note":str(data.get("note", "")),
		"replies":int(data.get("replies", 0)),
		"repairs":data.get("repairs", []),
		"missing":data.get("missing", []),
		"logbook":data.get("logbook", []),
		"lookup_reads":data.get("lookup_reads", []),
		"lookup_finds":data.get("lookup_finds", []),
		"owed":data.get("owed", []),
		"saved_at":Time.get_datetime_string_from_system(true, true) + " UTC"
	}
	if data.has("pending_find") and data.pending_find != null: payload.pending_find = data.pending_find
	if data.has("pending_read") and data.pending_read != null: payload.pending_read = data.pending_read
	var raw = JSON.stringify(payload, "", true, true) + "\n"
	var out = FileAccess.open(temp, FileAccess.WRITE)
	if not out: return "Cannot write the draft file."
	var ok = out.store_string(raw)
	out.flush()
	out.close()
	if not ok or FileAccess.get_sha256(temp) != raw.sha256_text() or DirAccess.rename_absolute(temp, target) != OK:
		DirAccess.remove_absolute(temp)
		return "Could not verify or save the draft file."
	return ""

static func load_draft(project_path:String) -> Dictionary:
	var target = path_for(project_path)
	if target.is_empty() or not FileAccess.file_exists(target): return {}
	if not _plain(target): return {"error":"Saved draft path is not a regular file."}
	var raw = FileAccess.get_file_as_string(target)
	if raw.is_empty(): return {"error":"Saved draft file is empty."}
	var json = JSON.new()
	if json.parse(raw) != OK or not json.data is Dictionary:
		return {"error":"Saved draft file contains invalid JSON."}
	var data:Dictionary = json.data
	if int(data.get("version", 0)) != FORMAT_VERSION or str(data.get("kind", "")) not in ["new", "extend"]:
		return {"error":"Saved draft format is unrecognized."}
	if str(data.get("id", "")).is_empty() or not data.get("owed", []) is Array or not data.get("draft") is Dictionary or not data.get("operations") is Array or not data.get("prompt") is String:
		return {"error":"Saved draft is incomplete."}
	var issues = Graph.errors(data.draft)
	if not issues.is_empty():
		return {"error":"Saved draft failed verification: " + issues[0]}
	return data

static func clear(project_path:String) -> void:
	if project_path.is_empty(): return
	var base = ProjectSettings.globalize_path(project_path).simplify_path()
	for suffix in [SUFFIX, TEMP_SUFFIX]:
		var f = base + suffix
		if _plain(f) and FileAccess.file_exists(f):
			DirAccess.remove_absolute(f)
