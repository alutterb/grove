@tool
extends RefCounted
## Decides when a running 3D view can load a changed game without a new process,
## and gives its read-only folder the new files. live_view.gd does the loading.

const BoxIO = preload("res://addons/grove/box_io.gd")
const Index = preload("res://addons/grove/free_index.gd")
const ScriptOrder = preload("res://addons/grove/sandbox_helpers/script_order.gd")

# Describes everything a running view cannot load again: all files except scripts and
# scenes, and the scripts and scenes behind autoloads. "" when it always needs a new
# process, because Godot keeps the old values of static variables on a reload.
# Adds the scripts and scenes it can load again to reloadable.
static func fingerprint(game_dir: String, cache_dir: String, reloadable := {}) -> String:
	var files := {}
	Index._walk_files(game_dir, "", files)
	var texts := {}
	var kept := PackedStringArray()
	var static_var := RegEx.create_from_string("\\bstatic\\s+var\\b")
	for rel in files:
		var ext := str(rel).get_extension()
		var hidden: bool = rel.begins_with(".") or "/." in rel
		if ext in ["gd", "tscn"] and not hidden:
			var text := FileAccess.get_file_as_string(files[rel].abs)
			if ext == "gd" and static_var.search(text) != null: return ""
			texts["res://" + rel] = text
			reloadable[rel] = true
			continue
		if ext == "uid": texts["res://" + rel] = FileAccess.get_file_as_string(files[rel].abs)
		kept.append("%s %s" % [rel, FileAccess.get_md5(files[rel].abs)])
	var autoloads := _autoloads(FileAccess.get_file_as_string(game_dir.path_join("project.godot")))
	if not autoloads.is_empty():
		if autoloads.any(func(path): return path.begins_with("uid://")): autoloads = texts.keys()
		for path in ScriptOrder.reachable(ScriptOrder.read_links(texts), autoloads):
			kept.append("%s %s" % [path, str(texts.get(path, "")).md5_text()])
	for dir in [game_dir.path_join(".godot"), cache_dir]:
		var imports := {}
		if not dir.is_empty(): Index._walk_files(dir, "", imports)
		for rel in imports:
			# The Godot editor's own notes, which a game never reads.
			if not rel.begins_with("editor/"): kept.append(".godot/%s %s" % [rel, FileAccess.get_md5(imports[rel].abs)])
	# Apply replaces the import cache, and a running view would keep the deleted one.
	if not cache_dir.is_empty():
		kept.append(BoxIO.exec_capture("/usr/bin/stat", ["-c", "%d:%i", "--", cache_dir]).output)
	kept.sort()
	return "\n".join(kept).sha256_text()

static func _autoloads(project: String) -> Array:
	var section := ("\n" + project).get_slice("\n[autoload]", 1) if "\n[autoload]" in "\n" + project else ""
	return RegEx.create_from_string("\"\\*?((?:res|uid)://[^\"]+)\"").search_all(section.get_slice("\n[", 0)).map(func(found): return found.get_string(1))

# The view reads the folder it started with, even under another name. So the new files
# move into that folder, it takes the new snapshot's name, and the old files keep the old name.
static func swap_snapshots(mounted: String, next: String) -> bool:
	var aside := mounted + ".old"
	return DirAccess.make_dir_absolute(aside) == OK \
		and _move_files(mounted, aside) and _move_files(next, mounted) \
		and DirAccess.remove_absolute(next) == OK \
		and DirAccess.rename_absolute(mounted, next) == OK \
		and DirAccess.rename_absolute(aside, mounted) == OK

static func _move_files(from: String, to: String) -> bool:
	var dir := DirAccess.open(from)
	dir.include_hidden = true
	for entry in dir.get_directories() + dir.get_files():
		if dir.rename(from.path_join(entry), to.path_join(entry)) != OK: return false
	return true
