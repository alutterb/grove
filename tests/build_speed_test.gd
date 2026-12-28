extends SceneTree
## What keeps a build's steps short: hints for the model, small pictures that are
## encoded once, a shader cache kept per game, and one importer kept open per turn.

const BoxIO = preload("res://addons/grove/box_io.gd")
const Sandbox = preload("res://addons/grove/sandbox.gd")
const FreeMake = preload("res://addons/grove/free_make.gd")
const WarmImport = preload("res://addons/grove/warm_import.gd")
const Needs = preload("res://tests/sandbox_needs.gd")

const PROJECT := "config_version=5\n[application]\nconfig/name=\"Speed\"\nrun/main_scene=\"res://main.tscn\"\n[autoload]\nAuto=\"*res://auto.gd\"\n"
const SCENE := "[gd_scene load_steps=2 format=3]\n[ext_resource type=\"Script\" path=\"res://main.gd\" id=\"1\"]\n[node name=\"Main\" type=\"Node3D\"]\nscript = ExtResource(\"1\")\n"
const IMPORT := ["bash", "-lc", "godot --headless --import 2>&1"]
const NEW_EDITOR := "Godot Engine v" # only a Godot that has just started prints this

var checks := 0
var failures := 0

func _check(cond: bool, msg: String) -> void:
	checks += 1
	if not cond:
		failures += 1
		printerr("FAILED: ", msg)

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	if Needs.skip("build_speed_test"):
		quit(0)
		return
	var host := Node.new()
	root.add_child(host)
	var tmp := OS.get_temp_dir().path_join("grove-build-speed-test-%d" % OS.get_process_id())
	DirAccess.make_dir_recursive_absolute(tmp)
	await test_text_prompt(host, tmp.path_join("text"))
	test_pictures(tmp)
	await test_shader_cache(host, tmp)
	await test_importer(host, tmp.path_join("importer"))
	await test_importer_ends_with_turn(host, tmp.path_join("turn"))
	Sandbox.remove_tree(tmp)
	host.queue_free()
	await process_frame
	print("%s build_speed_test: %d checks, %d failures" % ["PASS" if failures == 0 else "FAILED", checks, failures])
	quit(int(failures > 0))

func _check_run_hints(prompt: String) -> void:
	_check("--headless --fixed-fps 60" in prompt and "real-clock timers" in prompt, "the model learns when to use --fixed-fps")

func test_text_prompt(host: Node, project_dir: String) -> void:
	var overlay := FreeMake.open_overlay(project_dir)
	var prompts := []
	var ask := func(_sys: String, prompt: String, _images: Array) -> Dictionary:
		prompts.append(prompt)
		return {"raw": "Done."}
	await FreeMake.run_turn(host, project_dir, overlay, "Hello.", {"ask": ask, "internet": false, "tools_summary": "godot"})
	_check(prompts.size() == 1, "the model without tool calls was asked once")
	for prompt in prompts: _check_run_hints(prompt)
	FreeMake.discard_overlay(overlay)

func _picture(alpha: float, size := 64) -> Image:
	var img := Image.create(size, size, false, Image.FORMAT_RGBA8)
	for x in size:
		for y in size: img.set_pixel(x, y, Color(randf(), randf(), randf(), 1.0 if x > 0 else alpha))
	return img

func _sent(dir: String, names: Array) -> Dictionary:
	var refs := names.map(func(name): return {"root": dir, "rel": name, "label": name})
	var turns := FreeMake._build_wire_turns([
		{"role": "assistant", "tool_calls": [{"id": "v", "name": "view_images"}]},
		{"role": "tool_results", "results": [{"call_id": "v", "name": "view_images", "output": "", "image_refs": refs}]}])
	return turns[-1].results[0]

func test_pictures(tmp: String) -> void:
	var dir := tmp.path_join("pictures")
	DirAccess.make_dir_absolute(dir)
	var opaque := _picture(1.0)
	BoxIO.write_regular_bytes(dir, "opaque.png", opaque.save_png_to_buffer())
	BoxIO.write_regular_bytes(dir, "clear.png", _picture(0.5).save_png_to_buffer())
	BoxIO.write_regular_bytes(dir, "photo.jpg", opaque.save_jpg_to_buffer(0.5))
	var images: Array = _sent(dir, ["opaque.png", "clear.png", "photo.jpg"]).images
	var jpeg := Image.new()
	_check(images[0].mime_type == "image/jpeg" and jpeg.load_jpg_from_buffer(Marshalls.base64_to_raw(images[0].data)) == OK and jpeg.get_size() == opaque.get_size(), "an opaque PNG is sent as JPEG")
	_check(images[0].data.length() < FileAccess.get_size(dir.path_join("opaque.png")), "the JPEG is smaller")
	_check(images[1].mime_type == "image/png" and Marshalls.base64_to_raw(images[1].data) == FileAccess.get_file_as_bytes(dir.path_join("clear.png")), "a PNG with transparency is sent unchanged")
	_check(images[2].mime_type == "image/jpeg" and Marshalls.base64_to_raw(images[2].data) == FileAccess.get_file_as_bytes(dir.path_join("photo.jpg")), "a JPEG is sent unchanged")

	BoxIO._model_images[dir.path_join("opaque.png")].data = "kept"
	_check(_sent(dir, ["opaque.png"]).images[0].data == "kept", "the next step does not encode the picture again")
	BoxIO.write_regular_bytes(dir, "opaque.png", _picture(1.0, 32).save_png_to_buffer())
	_check(_sent(dir, ["opaque.png"]).images[0].data != "kept", "a changed picture is encoded again")
	DirAccess.rename_absolute(dir.path_join("opaque.png"), dir.path_join("real.png"))
	DirAccess.open(dir).create_link(dir.path_join("real.png"), "opaque.png")
	_check(not _sent(dir, ["opaque.png"]).has("images"), "a kept picture that became a symlink is refused")
	BoxIO.write_regular_bytes(dir, "clear.png", "not a picture".to_utf8_buffer())
	_check(not _sent(dir, ["clear.png"]).has("images"), "a kept picture that is no longer one is refused")
	for i in BoxIO.MAX_MODEL_IMAGES + 4:
		BoxIO.write_regular_bytes(dir, "n%d.png" % i, _picture(1.0, 8).save_png_to_buffer())
		_sent(dir, ["n%d.png" % i])
	_check(BoxIO._model_images.size() == BoxIO.MAX_MODEL_IMAGES, "only the newest pictures are kept")

# A game that draws, saves to user:// and says what it found there from last time.
func test_shader_cache(host: Node, tmp: String) -> void:
	var overlay := FreeMake.open_overlay(tmp.path_join("shaders"))
	var dirs: Dictionary = overlay.dirs
	BoxIO.write_regular_text(overlay.upper, "project.godot", "config_version=5\n[application]\nconfig/name=\"Shade: a/b?.\"\nrun/main_scene=\"res://main.tscn\"\n")
	BoxIO.write_regular_text(overlay.upper, "main.tscn", SCENE)
	BoxIO.write_regular_text(overlay.upper, "main.gd", "extends Node3D\nfunc _ready() -> void:\n\tprint(\"FOUND \", DirAccess.get_files_at(\"user://\"), DirAccess.get_files_at(\"user://shader_cache\"))\n\tFileAccess.open(\"user://save.dat\", FileAccess.WRITE).store_string(\"save\")\n\tFileAccess.open(\"user://shader_cache/kept\", FileAccess.WRITE).store_string(\"\")\n\tadd_child(Camera3D.new())\n\tfor i in 5: await get_tree().process_frame\n\tget_tree().quit()\n")
	var display := await Sandbox.start_private_display(host)
	_check(display.ok, "private display started: " + str(display.get("error", "")))
	var ctx := {"logs_dir": overlay.logs, "want_internet": false, "pasta_bin": "", "nft_bin": "", "bwrap_bin": Sandbox.BWRAP, "cancelled": Callable(), "notify": Callable()}
	var state := {"cmd_seq": 0, "ensure_display": func(): return display.wayland_socket}
	var draw := ["godot", "--rendering-method", "gl_compatibility"]
	var first := await FreeMake._run_sandbox_cmd(host, dirs, overlay, draw, state, ctx)
	_check("FOUND [][]" in first.output, "the first test starts without saves or shaders: " + first.output)
	_check(not DirAccess.get_directories_at(dirs.shader_cache).is_empty(), "Godot put its shaders there")
	var second := await FreeMake._run_sandbox_cmd(host, dirs, overlay, draw, state, ctx)
	_check("FOUND [][\"kept\"]" in second.output, "the next test finds the shaders but no saves: " + second.output)
	Sandbox.stop_private_display(display)
	FreeMake.discard_overlay(overlay)

	var private := tmp.path_join("private")
	DirAccess.make_dir_recursive_absolute(private)
	Sandbox.remove_tree(dirs.shader_cache)
	DirAccess.open(dirs.root).create_link(private, "shader_cache")
	var args := Sandbox._base_bwrap_args({"work_dir": dirs.game, "shader_cache_dir": dirs.shader_cache, "game_title": "Shade"})
	_check(not dirs.shader_cache in args, "a symlinked shader cache is not opened to the game")

func test_importer(host: Node, project_dir: String) -> void:
	var overlay := FreeMake.open_overlay(project_dir)
	var upper: String = overlay.upper
	for file in [["project.godot", PROJECT], ["main.tscn", SCENE], ["main.gd", "extends Node3D\nconst Dep = preload(\"res://dep.gd\")\nfunc _ready() -> void:\n\tDep.go()\n"], ["dep.gd", "static func go() -> void: pass\n"], ["auto.gd", "extends Node\n"]]:
		BoxIO.write_regular_text(upper, file[0], file[1])
	BoxIO.write_regular_bytes(upper, "a.png", _picture(1.0).save_png_to_buffer())
	var ctx := {"logs_dir": overlay.logs, "want_internet": false, "pasta_bin": "", "nft_bin": "", "bwrap_bin": Sandbox.BWRAP, "cancelled": Callable(), "notify": Callable()}
	var importer := {}
	var state := {"cmd_seq": 0, "ensure_display": func(): return "", "importer": importer}
	var run := func(argv: Array) -> Dictionary:
		return await FreeMake._run_sandbox_cmd(host, overlay.dirs, overlay, argv, state, ctx)
	var imported := func(name: String) -> bool:
		return FileAccess.file_exists(upper.path_join(name + ".import")) and Array(DirAccess.get_files_at(upper.path_join(".godot/imported"))).any(func(f): return f.begins_with(name))

	var first: Dictionary = await run.call(IMPORT)
	_check(first.ok and NEW_EDITOR in first.output and imported.call("a.png"), "the first import starts an editor: " + first.output)
	_check(WarmImport.is_open(importer), "then one stays open")
	var pid: int = importer.pid
	await _wait_until_ready(overlay)

	BoxIO.write_regular_bytes(upper, "b.png", _picture(1.0).save_png_to_buffer())
	var second: Dictionary = await run.call(IMPORT)
	_check(second.ok and not NEW_EDITOR in second.output and imported.call("b.png"), "the open editor imports a new picture: " + second.output)
	var old_import := FileAccess.get_md5(_imported_file(upper, "b.png"))
	BoxIO.write_regular_bytes(upper, "b.png", _picture(1.0, 32).save_png_to_buffer())
	var started := Time.get_ticks_msec()
	var direct: Dictionary = await run.call(["godot", "--headless", "--path", "/work", "--import"])
	print("import by the open editor, with its sandbox: %d ms" % (Time.get_ticks_msec() - started))
	_check(direct.ok and not NEW_EDITOR in direct.output and FileAccess.get_md5(_imported_file(upper, "b.png")) != old_import, "it imports a changed picture again: " + direct.output)

	BoxIO.write_regular_text(upper, "torn.png", "not a picture")
	BoxIO.write_regular_text(upper, "dep.gd", "static func other() -> void: pass\n")
	var broken: Dictionary = await run.call(IMPORT)
	_check(not NEW_EDITOR in broken.output and "Error importing 'res://torn.png'" in broken.output, "import errors come back: " + broken.output)
	_check("Static function \"go()\" not found" in broken.output and "res://main.gd" in broken.output and not "/opt/grove" in broken.output, "so do errors in scripts that use a changed one: " + broken.output)
	BoxIO.write_regular_text(upper, "dep.gd", "static func go() -> void: pass\n")
	DirAccess.remove_absolute(upper.path_join("torn.png"))
	var fixed: Dictionary = await run.call(IMPORT)
	_check(not NEW_EDITOR in fixed.output and not "ERROR" in fixed.output, "fixed files import without errors: " + fixed.output)
	var version: Dictionary = await run.call(["bash", "-lc", "godot --version; mkdir /tmp/other; cd /tmp/other; touch project.godot; godot --headless --import"])
	_check("4." in version.output and NEW_EDITOR in version.output, "anything but an import of the game goes to the real Godot: " + version.output)
	# The open editor saves its own files at any time, through files that exist only briefly.
	var saved := str(overlay.dir).path_join("importer/shared/project/.godot")
	var saving := OS.create_process("/bin/bash", ["-c", "while cd \"$0\"; do touch {.,editor}/brief-{1..300}; rm -f {.,editor}/brief-*; done", saved])
	for i in 5:
		BoxIO.write_regular_bytes(upper, "saving%d.png" % i, _picture(1.0).save_png_to_buffer())
		var during: Dictionary = await run.call(IMPORT)
		_check(during.ok and not NEW_EDITOR in during.output and not "Traceback" in during.output and imported.call("saving%d.png" % i), "an import works while the open editor saves its own files: " + during.output)
	OS.kill(saving)
	_check(not Array(DirAccess.get_files_at(upper.path_join(".godot/editor"))).any(func(f): return f.begins_with("brief-")), "the open editor's own files stay in its copy")
	_check(importer.pid == pid, "one editor did all of this")

	BoxIO.write_regular_text(upper, "project.godot", PROJECT.replace("Speed", "Speedy"))
	var settings: Dictionary = await run.call(IMPORT)
	_check(settings.ok and NEW_EDITOR in settings.output and importer.pid != pid and WarmImport.is_open(importer), "changed project settings need a new editor")
	await _wait_until_ready(overlay)

	DirAccess.remove_absolute(str(overlay.dir).path_join("importer/shared/home/log"))
	BoxIO.write_regular_bytes(upper, "early.png", _picture(1.0).save_png_to_buffer())
	var early: Dictionary = await run.call(IMPORT)
	_check(WarmImport.is_open(importer) and early.ok and NEW_EDITOR in early.output and imported.call("early.png"), "an import before the open editor has a log goes to the real Godot: " + early.output)

	BoxIO.exec_capture("/usr/bin/kill", ["-9", str(importer.pid)])
	while WarmImport.is_open(importer): OS.delay_msec(5)
	BoxIO.write_regular_bytes(upper, "c.png", _picture(1.0).save_png_to_buffer())
	var fallback: Dictionary = await run.call(IMPORT)
	_check(fallback.ok and NEW_EDITOR in fallback.output and imported.call("c.png"), "without the open editor the import still works: " + fallback.output)
	_check(FreeMake.diff_overlay(project_dir, overlay).added.all(func(rel): return not "importer" in rel), "the editor's copy is not part of the changes")
	pid = importer.pid
	WarmImport.close(importer)
	_check(not OS.is_process_running(pid) and importer.is_empty() and not DirAccess.dir_exists_absolute(str(overlay.dir).path_join("importer")), "closing it leaves no process and no files")
	FreeMake.discard_overlay(overlay)

func _imported_file(upper: String, name: String) -> String:
	var folder := upper.path_join(".godot/imported")
	for file in DirAccess.get_files_at(folder):
		if file.begins_with(name) and file.ends_with(".ctex"): return folder.path_join(file)
	return ""

# An import waits for the editor, but only once it has opened its log.
func _wait_until_ready(overlay: Dictionary) -> void:
	while not FileAccess.file_exists(str(overlay.dir).path_join("importer/shared/home/log")): await process_frame

func test_importer_ends_with_turn(host: Node, project_dir: String) -> void:
	for stop in [false, true]:
		var overlay := FreeMake.open_overlay(project_dir)
		var dir := str(overlay.dir).path_join("importer")
		var seen := {"asks": 0, "open": false, "system": ""}
		var ask := func(sys: String, _turns: Array, _tools: Array) -> Dictionary:
			seen.asks += 1
			seen.system = sys
			var calls := [{"id": "f", "name": "finish", "arguments": {"summary": "Done."}}]
			if seen.asks == 1:
				calls = [["project.godot", PROJECT], ["main.tscn", SCENE], ["main.gd", "extends Node3D\n"], ["auto.gd", "extends Node\n"]].map(func(f): return {"id": f[0], "name": "write_file", "arguments": {"path": f[0], "content": f[1]}})
				calls.append({"id": "i", "name": "run", "arguments": {"argv": IMPORT}})
			else:
				await _wait_until_ready(overlay)
				seen.open = _processes(overlay) > 0
			return {"provider": "mock", "raw_items": [], "messages": [], "tool_calls": calls}
		var res := await FreeMake.run_turn(host, project_dir, overlay, "Build it.", {"ask_tools": ask, "internet": false, "tools_summary": "godot", "cancelled": func(): return stop and seen.open})
		_check(seen.open and bool(res.get("cancelled", false)) == stop and res.ok != stop, "the turn ran with an open editor: %s" % [res.get("error", "")])
		_check_run_hints(seen.system)
		_check("One reply can hold several tool calls" in seen.system, "the model learns that a reply can hold several calls")
		_check(_processes(overlay) == 0 and not DirAccess.dir_exists_absolute(dir), "the editor closes when the turn %s" % ["is stopped" if stop else "ends"])
		FreeMake.discard_overlay(overlay)

func _processes(overlay: Dictionary) -> int:
	return BoxIO.exec_capture("/usr/bin/pgrep", ["-f", "--", str(overlay.dir).path_join("importer")]).output.split("\n", false).size()
