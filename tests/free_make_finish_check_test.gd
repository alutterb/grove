extends SceneTree
## finish is refused for a script error, a crash or a game that does not start.
## Other errors from importing or starting go back to the model once; what Godot
## prints while the game closes never holds finish up.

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
func _finish(host: Node, project_dir: String, ready_body: String, main_scene := "res://main.tscn", later := []) -> Dictionary:
	var dirs := FreeMake.layout(project_dir)
	DirAccess.make_dir_recursive_absolute(str(dirs.game))
	var overlay := FreeMake.open_overlay(project_dir)
	var files := {
		"project.godot": "config_version=5\n[application]\nconfig/name=\"t\"\nrun/main_scene=\"%s\"\n" % main_scene,
		"main.tscn": "[gd_scene load_steps=2 format=3]\n[ext_resource type=\"Script\" path=\"res://main.gd\" id=\"1\"]\n[node name=\"Main\" type=\"Node3D\"]\nscript = ExtResource(\"1\")\n",
	}
	for f in files:
		FileAccess.open(str(overlay.upper).path_join(f), FileAccess.WRITE).store_string(files[f])
	var ctx := {"dirs": dirs, "overlay": overlay, "cancelled": Callable(), "notify": Callable()}
	var cmd_state := {}
	var r := {}
	var bodies := [ready_body] + later
	for i in bodies.size():
		FileAccess.open(str(overlay.upper).path_join("main.gd"), FileAccess.WRITE).store_string("extends Node3D\nfunc _ready() -> void:\n" + str(bodies[i]))
		r = await FreeMake._execute_tool_calls(host, project_dir, [{"id": "c%d" % i, "name": "finish", "arguments": {"summary": "Done."}}], cmd_state, ctx, [], [])
	FreeMake.discard_overlay(overlay)
	return {"finished": r.finished, "is_error": r.results[0].is_error, "output": str(r.results[0].output)}

# A whole build turn: the model gets the errors back and the user sees what is left.
func _whole_turn(host: Node, project_dir: String) -> void:
	FreeMake.init_project(project_dir)
	var overlay := FreeMake.open_overlay(project_dir)
	var st := {"asks": 0, "returned": ""}
	var ask := func(_sys: String, turns: Array, _tools: Array) -> Dictionary:
		st.asks += 1
		if st.asks > 1: st.returned = JSON.stringify(turns[-1])
		var calls := [{"id": "f%d" % st.asks, "name": "finish", "arguments": {"summary": "Done."}}]
		if st.asks == 1:
			calls = [
				{"id": "w1", "name": "write_file", "arguments": {"path": "project.godot", "content": "config_version=5\n[application]\nrun/main_scene=\"res://main.tscn\"\n"}},
				{"id": "w2", "name": "write_file", "arguments": {"path": "main.tscn", "content": "[gd_scene load_steps=2 format=3]\n[ext_resource type=\"Script\" path=\"res://main.gd\" id=\"1\"]\n[node name=\"Main\" type=\"Node3D\"]\nscript = ExtResource(\"1\")\n"}},
				{"id": "w3", "name": "write_file", "arguments": {"path": "main.gd", "content": "extends Node3D\nfunc _ready() -> void:\n\tload(\"res://art/hero.png\")\n"}},
				{"id": "w4", "name": "write_file", "arguments": {"path": "art/torn.png", "content": "not a picture"}}] + calls
		return {"provider": "mock", "raw_items": [], "messages": [], "tool_calls": calls}
	var res := await FreeMake.run_turn(host, project_dir, overlay, "Build it.", {"ask_tools": ask, "internet": false})
	_check(res.ok and st.asks == 2, "the turn goes on after the first finish and ends at the second: %s" % st.asks)
	_check("art/hero.png" in st.returned and "art/torn.png" in st.returned, "import and start errors both reach the model: " + st.returned)
	var shown := FreeMake.load_chat(project_dir).filter(func(row): return row.role == "status" and "res://art/hero.png" in str(row.display_text))
	_check(shown.size() == 1 and "Error importing 'res://art/torn.png'" in shown[0].display_text, "the user sees the remaining start and import errors in chat: %s" % [shown])
	FreeMake.discard_overlay(overlay)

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

	_check("started cleanly" in music.output, "closing lines are not reported as startup errors: " + music.output)

	var no_art := "\tprint(\"score 12\")\n\tpush_error(\"no hero\")\n\tload(\"res://art/hero.png\")\n"
	var art := await _finish(host, tmp.path_join("art"), no_art)
	_check(not art.finished and art.is_error and "res://art/hero.png" in art.output and "res://main.gd:5" in art.output, "a wrong picture path comes back to the model: " + art.output)
	var art_again := await _finish(host, tmp.path_join("art_again"), no_art, "res://main.tscn", [no_art])
	_check(art_again.finished and not art_again.is_error and "res://art/hero.png" in art_again.output, "the same startup error does not refuse a second finish: " + art_again.output)
	var numbered := "\tfor i in %s: load(\"res://art/%%d.png\" %% i)\n"
	var both := await _finish(host, tmp.path_join("both"), numbered % "[1, 2]")
	_check(not both.finished and "res://art/1.png" in both.output and "res://art/2.png" in both.output, "every numbered missing file comes back: " + both.output)
	var next_one := await _finish(host, tmp.path_join("next_one"), numbered % "[1]", "res://main.tscn", [numbered % "[2]"])
	_check(not next_one.finished and "res://art/2.png" in next_one.output, "a new numbered error is not taken for the seen one: " + next_one.output)
	var many := await _finish(host, tmp.path_join("many"), numbered % "40")
	_check("res://art/0.png" in many.output and not "res://art/39.png" in many.output and "more not shown" in many.output, "a long list says it is cut: " + many.output)
	var many_next := await _finish(host, tmp.path_join("many_next"), numbered % "40", "res://main.tscn", [numbered % "40"])
	_check(not many_next.finished and not "res://art/0.png" in many_next.output, "errors that were cut off come back next: " + many_next.output)
	var null_call := "\tvar n: Node = null\n\tn.queue_free()\n"
	var broken_twice := await _finish(host, tmp.path_join("broken_twice"), null_call, "res://main.tscn", [null_call])
	_check(not broken_twice.finished and "SCRIPT ERROR" in broken_twice.output, "a script error refuses every finish")
	await _whole_turn(host, tmp.path_join("turn"))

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
