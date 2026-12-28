extends SceneTree
## Runs inside a Godot editor that Grove keeps open for one build (warm_import.gd).
## warm_import.txt puts changed files into this copy of the game, then writes
## their names to REQUEST. The file goes away once they are imported.

const REQUEST := "/home/sandbox/request"

func _initialize() -> void:
	_serve.call_deferred()

func _serve() -> void:
	await process_frame
	await _import_finished()
	while true:
		await process_frame
		if not FileAccess.file_exists(REQUEST): continue
		var changed: Array = JSON.parse_string(FileAccess.get_file_as_string(REQUEST))
		EditorInterface.get_resource_filesystem().scan()
		await _import_finished()
		_report_script_errors(changed)
		DirAccess.remove_absolute(REQUEST)

func _import_finished() -> void:
	var files := EditorInterface.get_resource_filesystem()
	while files.is_scanning() or files.is_importing(): await process_frame
	# The editor starts importing what a scan found later in the frame the scan ends in.
	await process_frame

# A new editor loads the autoloads and the main scene and prints their errors.
# This one already has them, so load them again. The changed scripts come first,
# silently, because Godot would otherwise check against their old versions.
func _report_script_errors(changed: Array) -> void:
	Engine.print_error_messages = false
	for path in changed:
		if str(path).ends_with(".gd"): ResourceLoader.load("res://" + str(path), "", ResourceLoader.CACHE_MODE_IGNORE)
	Engine.print_error_messages = true
	var paths := []
	for setting in ProjectSettings.get_property_list():
		if str(setting.name).begins_with("autoload/"): paths.append(str(ProjectSettings.get_setting(setting.name)).trim_prefix("*"))
	paths.append(str(ProjectSettings.get_setting("application/run/main_scene", "")))
	for path in paths:
		if not path.is_empty(): ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE_DEEP)
