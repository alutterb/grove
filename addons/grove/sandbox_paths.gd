@tool
extends RefCounted
## Validate host paths before creating workspace folders or preparing mounts.
## Check missing paths too: an existing prefix may already redirect creation.

const BoxIO = preload("res://addons/grove/box_io.gd")
const REFUSAL := "Refused unsafe sandbox path (symlink or traversal): "
const MOUNT_POINTS := [".godot", ".grove_logs", ".grove_ref"]
const PROJECT_PATHS := [
	"active_overlay.json", "overlays", "godot_cache", "shader_cache", "logs", "saves",
	"history", "home_dir", ".godot", "chat/ref", "chat/views", "views/watch", "views/latest",
	"views/watch_snapshots", "revisions.json", ".gdignore"
]
const OVERLAY_PATHS := [
	"work", "out", "logs", "home_dir", "importer/godot", "importer/shared/home",
	"importer/shared/project/.godot"
]

static func _children(parent: String, names: Array) -> String:
	if not BoxIO.safe_host_path(parent): return REFUSAL + parent
	if not DirAccess.dir_exists_absolute(parent): return ""
	for name in names:
		if not BoxIO.safe_rel_path(parent, name).ok: return REFUSAL + parent.path_join(name)
	return ""

# The user chooses where a project lives, so links above it are resolved. The
# project folder itself and everything below it must not be links.
static func project_root(project_dir: String) -> String:
	var path := ProjectSettings.globalize_path(project_dir).trim_suffix("/")
	if path != path.simplify_path(): return path
	return BoxIO.real_path(path.get_base_dir()).path_join(path.get_file())

static func project_error(project_dir: String) -> String:
	var root := project_root(project_dir)
	var error := _children(root, PROJECT_PATHS)
	if not error.is_empty(): return error
	return _children(root.path_join("game"), MOUNT_POINTS)

static func overlay_error(dir: String) -> String:
	var error := _children(dir, OVERLAY_PATHS)
	if not error.is_empty(): return error
	return _children(dir.path_join("upper"), MOUNT_POINTS)

static func build_error(project_dir: String, overlay: Dictionary) -> String:
	var error := project_error(project_dir)
	if not error.is_empty(): return error
	var id := str(overlay.get("id", ""))
	if not BoxIO.is_safe_name_segment(id): return "Invalid overlay folder name."
	var dir := project_root(project_dir).path_join("overlays").path_join(id)
	if overlay.get("dir") != dir: return REFUSAL + dir
	for key in ["upper", "work", "logs", "out"]:
		if overlay.has(key) and overlay[key] != dir.path_join(key): return REFUSAL + str(overlay[key])
	return overlay_error(dir)

# A command can also use a standalone directory or a temporary snapshot.
# For Grove's game/ and overlays/<id>/upper paths check their state siblings,
# even on commands that don't need a particular bind (e.g. chat/ref).
static func mount_error(opts: Dictionary) -> String:
	for key in ["base_dir", "game_ro_dir", "game_dir", "work_dir", "overlay_upper", "overlay_work",
			"home_dir", "save_dir", "godot_cache_dir", "shader_cache_dir", "logs_ro_dir",
			"ref_ro_dir", "log_path", "import_dir"]:
		var path := str(opts.get(key, ""))
		if path.is_empty(): continue
		var error := ""
		if key in ["base_dir", "game_ro_dir", "game_dir", "work_dir", "overlay_upper"]:
			error = _workspace_error(path.trim_suffix("/"))
		elif key == "import_dir":
			error = _children(path, ["godot", "shared/home", "shared/project/.godot"])
		elif not BoxIO.safe_host_path(path):
			return REFUSAL + path
		if not error.is_empty(): return error
	var network = opts.get("pasta_net")
	if network is Dictionary and not network.is_empty():
		for key in ["resolv", "hosts", "nft"]:
			var path := str(network.get(key, ""))
			if not BoxIO.safe_host_path(path): return REFUSAL + path
	var home := str(opts.get("home_dir", ""))
	if not home.is_empty() and not str(opts.get("shader_cache_dir", "")).is_empty():
		var target := home.path_join(shader_path(opts))
		if not BoxIO.safe_host_path(target): return REFUSAL + target
	return ""

static func _workspace_error(path: String) -> String:
	if not BoxIO.safe_host_path(path): return REFUSAL + path
	var parent := path.get_base_dir()
	if path.get_file() == "game":
		return project_error(parent)
	if path.get_file() == "upper" and parent.get_base_dir().get_file() == "overlays":
		return overlay_error(parent)
	return _children(path, MOUNT_POINTS)

static func shader_path(opts: Dictionary) -> String:
	return ".data/godot/app_userdata/" + _user_folder(str(opts.get("game_title", ""))) + "/shader_cache"

# The folder Godot names after a game's title (OS::get_safe_dir_name in Godot).
static func _user_folder(title: String) -> String:
	var folder := title.strip_edges()
	if folder == ".": return "dot"
	if folder == "..": return "twodots"
	for c in ":*?\"<>|/\\": folder = folder.replace(c, "-")
	return folder.rstrip(".")
