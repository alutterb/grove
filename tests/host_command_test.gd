extends SceneTree
## Names chosen by a game or a model must stay plain text when Grove passes them
## to host commands. Each hostile name would create a file here if a shell read it.

const BoxIO = preload("res://addons/grove/box_io.gd")
const Sandbox = preload("res://addons/grove/sandbox.gd")
const FreeMake = preload("res://addons/grove/free_make.gd")
const FreeWatch = preload("res://addons/grove/free_watch.gd")
const GamesPage = preload("res://addons/grove/games_page.gd")

const MARKER = "grove_shell_ran"
const HOSTILE = ["x$(touch grove_shell_ran)", "x`touch grove_shell_ran`"]

var checks := 0
var failures := 0

func _check(cond: bool, msg: String) -> void:
	checks += 1
	if not cond:
		failures += 1
		printerr("FAILED: ", msg)

func _check_no_command_ran(what: String) -> void:
	var marker := ProjectSettings.globalize_path("res://").path_join(MARKER)
	_check(not FileAccess.file_exists(marker), what + ": the command in the name did not run")
	DirAccess.remove_absolute(marker)

func _initialize() -> void:
	if OS.get_name() != "Linux":
		print("SKIPPED host_command_test: 0 checks, Linux only")
		quit(0)
		return
	var tmp := OS.get_temp_dir().path_join("grove-host-command-test-%d" % OS.get_process_id())
	DirAccess.make_dir_recursive_absolute(tmp)
	test_remove_folders(tmp)
	test_crafted_active_overlay(tmp)
	test_discard_in_hostile_game_folder(tmp)
	test_apply_over_hostile_folder(tmp)
	test_display_files(tmp)
	Sandbox.remove_tree(tmp)
	_check(not DirAccess.dir_exists_absolute(tmp), "test folder removed")
	if failures == 0:
		print("PASS host_command_test: %d checks, 0 failures" % checks)
		quit(0)
	else:
		printerr("FAILED host_command_test: %d checks, %d failures" % [checks, failures])
		quit(1)

func test_remove_folders(tmp: String) -> void:
	for name in HOSTILE + ["plain", "with space"]:
		var dir := tmp.path_join(name)
		BoxIO.write_regular_text(tmp, name + "/sub/a.txt", "a")
		FileAccess.set_unix_permissions(dir.path_join("sub"), 0)
		Sandbox.remove_tree(dir)
		_check(not DirAccess.dir_exists_absolute(dir), "remove_tree removes %s and its locked folder" % name)
		_check_no_command_ran("remove_tree")
		BoxIO.write_regular_text(tmp, name + "/sub/a.txt", "a")
		FreeWatch.remove_snapshot(dir)
		_check(not DirAccess.dir_exists_absolute(dir), "remove_snapshot removes %s" % name)
		_check_no_command_ran("remove_snapshot")

func test_crafted_active_overlay(tmp: String) -> void:
	var proj := tmp.path_join("crafted")
	var dirs: Dictionary = FreeMake.init_project(proj).dirs
	var page := GamesPage.new()
	for id in HOSTILE + ["job-1-0123abcd$(touch grove_shell_ran)", "job-1-0123abcd\n", "../game", ""]:
		var upper: String = str(dirs.overlays).path_join(id).path_join("upper")
		DirAccess.make_dir_recursive_absolute(upper)
		var project := FileAccess.open(upper.path_join("project.godot"), FileAccess.WRITE)
		project.store_string("[application]\nconfig/name=\"Crafted\"\n")
		project.close()
		BoxIO.write_regular_text(proj, "active_overlay.json", JSON.stringify({"id": id, "start_rev": 0}))
		_check(page._title(proj) != "Crafted", "Games page ignores crafted overlay id: " + id.c_escape())
		var ov := FreeMake.resume_overlay(proj)
		_check(ov.is_empty(), "crafted overlay id is refused: " + id.c_escape())
		FreeMake.discard_overlay(ov)
		_check_no_command_ran("crafted overlay")
	page.free()
	var fresh := FreeMake.open_overlay(proj)
	_check(fresh.ok and FreeMake.resume_overlay(proj).get("id", "") == fresh.id, "a normal overlay replaces the crafted one and is reattached")
	FreeMake.discard_overlay(fresh)
	_check(not DirAccess.dir_exists_absolute(fresh.dir) and FreeMake.resume_overlay(proj).is_empty(), "discarding a normal overlay removes it")

func test_discard_in_hostile_game_folder(tmp: String) -> void:
	for name in HOSTILE:
		var ov := FreeMake.open_overlay(tmp.path_join(name))
		_check(FreeMake.resume_overlay(tmp.path_join(name)).get("id", "") == ov.id, "a game folder may have any name")
		FreeMake.discard_overlay(ov)
		_check(not DirAccess.dir_exists_absolute(ov.dir), "discard works in a game folder with any name")
		_check_no_command_ran("discard")

# The .uid file keeps the old folder in place until Apply puts a file there.
func test_apply_over_hostile_folder(tmp: String) -> void:
	for i in HOSTILE.size():
		var name: String = HOSTILE[i]
		var proj := tmp.path_join("apply_%d" % i)
		var dirs: Dictionary = FreeMake.init_project(proj).dirs
		BoxIO.write_regular_text(dirs.game, name + "/a.gd.uid", "uid://a\n")
		var ov := FreeMake.open_overlay(proj)
		BoxIO.write_regular_text(ov.upper, name, "now a file")
		_check(FreeMake.apply_overlay(proj, ov, "Replace folder").ok, "apply replaces the folder")
		_check(FileAccess.get_file_as_string(str(dirs.game).path_join(name)) == "now a file", "the new file is in the game")
		_check_no_command_ran("apply")

func test_display_files(tmp: String) -> void:
	for name in ["d", HOSTILE[0]]:
		var dir := tmp.path_join(name)
		DirAccess.make_dir_recursive_absolute(dir)
		var disp := Sandbox._prepare_private_display(dir)
		_check(FileAccess.get_unix_permissions(disp.launcher) & FileAccess.UNIX_EXECUTE_OWNER != 0, "chmod makes the display launcher executable")
		var proxy := Sandbox._start_wayland_proxy(dir.path_join("upstream.sock"), dir)
		_check(proxy.ok, "test -S sees the filter socket: " + str(proxy.get("error", "")))
		Sandbox._stop_wayland_proxy(proxy)
		_check(not proxy.ok or not OS.is_process_running(proxy.pid), "the filter is stopped")
		_check_no_command_ran("display files")
	_check(not BoxIO.exec_capture("/usr/bin/test", ["-S", tmp]).ok, "test -S refuses a folder")
