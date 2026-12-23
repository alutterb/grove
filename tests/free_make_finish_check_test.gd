extends SceneTree
## finish is refused only for a script error, a crash or a game that does not
## start, never for what Godot prints while the game closes.

const Sandbox = preload("res://addons/grove/sandbox.gd")
const Needs = preload("res://tests/sandbox_needs.gd")
const FreeMake = preload("res://addons/grove/free_make.gd")

var checks := 0
var failures := 0

func _check(cond: bool, msg: String) -> void:
	checks += 1
	if not cond:
		failures += 1
		printerr("FAILED: ", msg)

# One small game, and what the model's finish call gets back for it.
func _finish(host: Node, project_dir: String, ready_body: String, main_scene := "res://main.tscn") -> Dictionary:
	var dirs := FreeMake.layout(project_dir)
	DirAccess.make_dir_recursive_absolute(str(dirs.game))
	var overlay := FreeMake.open_overlay(project_dir)
	var files := {
		"project.godot": "config_version=5\n[application]\nconfig/name=\"t\"\nrun/main_scene=\"%s\"\n" % main_scene,
		"main.tscn": "[gd_scene load_steps=2 format=3]\n[ext_resource type=\"Script\" path=\"res://main.gd\" id=\"1\"]\n[node name=\"Main\" type=\"Node3D\"]\nscript = ExtResource(\"1\")\n",
		"main.gd": "extends Node3D\nfunc _ready() -> void:\n" + ready_body}
	for f in files:
		FileAccess.open(str(overlay.upper).path_join(f), FileAccess.WRITE).store_string(files[f])
	var ctx := {"dirs": dirs, "overlay": overlay, "cancelled": Callable(), "notify": Callable()}
	var r := await FreeMake._execute_tool_calls(host, project_dir, [{"id": "c1", "name": "finish", "arguments": {"summary": "Done."}}], {}, ctx, [], [])
	FreeMake.discard_overlay(overlay)
	return {"finished": r.finished, "is_error": r.results[0].is_error, "output": str(r.results[0].output)}

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	if Needs.skip("free_make_finish_check_test"):
		quit(0)
		return
	var host := Node.new()
	root.add_child(host)
	var tmp := OS.get_temp_dir().path_join("grove-fm-finish-test-%d" % OS.get_process_id())
	Sandbox.remove_tree(tmp)

	# A song that is never let go: Godot says so while the check closes the game.
	var music := await _finish(host, tmp.path_join("music"), """
	ResourceSaver.save(AudioStreamWAV.new(), "user://song.res")
	var song := load("user://song.res")
	song.set_meta("itself", song)
""")
	_check("still in use at exit" in music.output, "the music game leaves its closing lines: " + music.output)
	_check(music.finished and not music.is_error, "closing lines do not refuse finish")

	var broken := await _finish(host, tmp.path_join("broken"), "\tvar n: Node = null\n\tn.queue_free()\n")
	_check(not broken.finished and "SCRIPT ERROR" in broken.output, "a script error refuses finish")
	_check(not "GROVE_CHECK_JSON" in broken.output, "the item list is not part of the error text")

	var crash := await _finish(host, tmp.path_join("crash"), "\tOS.crash(\"on purpose\")\n")
	_check(not crash.finished and crash.is_error, "a crash refuses finish")

	var absent := await _finish(host, tmp.path_join("absent"), "\tpass\n", "res://gone.tscn")
	_check(not absent.finished and "Could not load" in absent.output, "a game that does not start refuses finish")

	Sandbox.remove_tree(tmp)
	host.queue_free()
	await process_frame
	print("%s free_make_finish_check_test: %d checks, %d failures" % ["PASS" if failures == 0 else "FAILED", checks, failures])
	quit(int(failures > 0))
