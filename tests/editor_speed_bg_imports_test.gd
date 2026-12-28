extends SceneTree
## Finished imports, item lists and tool checks are kept and reused, and slow file
## work runs in the background without old results replacing newer ones.
## The first groups need no sandbox, display or graphics card.

const BoxIO = preload("res://addons/grove/box_io.gd")
const Sandbox = preload("res://addons/grove/sandbox.gd")
const Index = preload("res://addons/grove/free_index.gd")
const FreeMake = preload("res://addons/grove/free_make.gd")
const FreeWatch = preload("res://addons/grove/free_watch.gd")
const CleanMap = preload("res://addons/grove/clean_map.gd")
const LiveView = preload("res://addons/grove/live_view.gd")
const Studio = preload("res://addons/grove/studio.gd")
const Needs = preload("res://tests/sandbox_needs.gd")

const PROJECT := "config_version=5\n[application]\nconfig/name=\"Quay\"\nrun/main_scene=\"res://main.tscn\"\n[rendering]\nrenderer/rendering_method=\"gl_compatibility\"\n"
const SCENE := "[gd_scene load_steps=3 format=3]\n[ext_resource type=\"Script\" path=\"res://main.gd\" id=\"1\"]\n[sub_resource type=\"BoxMesh\" id=\"2\"]\n[node name=\"Main\" type=\"Node3D\"]\nscript = ExtResource(\"1\")\n[node name=\"Crate\" type=\"MeshInstance3D\" parent=\".\"]\nmesh = SubResource(\"2\")\n"
const BARREL := "[node name=\"Barrel\" type=\"MeshInstance3D\" parent=\".\"]\nposition = Vector3(3, 0, 0)\nmesh = SubResource(\"2\")\n"

var checks := 0
var failures := 0
var parts_done := 0

func _check(cond: bool, msg: String) -> void:
	checks += 1
	if not cond:
		failures += 1
		printerr("FAILED: ", msg)

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	var host := Node.new()
	root.add_child(host)
	var tmp := OS.get_temp_dir().path_join("grove-bg-imports-test-%d" % OS.get_process_id())
	Sandbox.remove_tree(tmp)
	DirAccess.make_dir_recursive_absolute(tmp)
	test_import_never_writes_to_game(tmp.path_join("args"))
	test_new_build_starts_from_saved_imports(tmp.path_join("seed"))
	test_apply_keeps_the_builds_imports(tmp)
	test_undo_imports_only_when_needed(tmp.path_join("undo"))
	test_failed_undo_changes_nothing(tmp.path_join("undo_error"))
	test_item_list_follows_apply(tmp.path_join("list"))
	await test_watch_scans_in_order(host, tmp.path_join("watch"))
	await test_item_names_and_maps_load_in_background(host, tmp)
	await test_old_view_stops_in_background(host)
	if not Needs.skip("editor_speed_bg_imports_test sandbox checks"):
		# Each has its own game and mostly waits for Godot, so they run together.
		test_second_import_converts_nothing(host, tmp.path_join("imports"))
		test_known_batches_skip_the_headless_pass(host, tmp.path_join("batches"))
		await test_board(tmp.path_join("board"))
		while parts_done < 2: await process_frame
	Sandbox.remove_tree(tmp)
	host.queue_free()
	await process_frame
	print("%s editor_speed_bg_imports_test: %d checks, %d failures" % ["PASS" if failures == 0 else "FAILED", checks, failures])
	quit(int(failures > 0))

# --- Checks that need no sandbox ---

# A build's files, as the sandbox would leave them after a finished import.
func _build(project: String, files: Dictionary, imported := "new") -> Dictionary:
	var ov := FreeMake.open_overlay(project)
	for rel in files: BoxIO.write_regular_text(ov.upper, rel, files[rel])
	BoxIO.write_regular_text(ov.upper, ".godot/imported/a.ctex", imported)
	ov.imports_ready = true
	return ov

func _cached(dirs: Dictionary) -> String:
	return FileAccess.get_file_as_string(str(dirs.godot_cache).path_join("imported/a.ctex"))

func _dirty(dirs: Dictionary) -> bool:
	return FileAccess.file_exists(dirs.imports_dirty)

func test_import_never_writes_to_game(dir: String) -> void:
	var game := dir.path_join("game")
	DirAccess.make_dir_recursive_absolute(game.path_join(".godot"))
	var opts := {"game_ro_dir": game, "godot_cache_dir": dir.path_join("cache")}
	var play := " ".join(Sandbox._base_bwrap_args(opts))
	_check("--ro-bind %s /work" % game in play and "--ro-bind %s /work/.godot" % opts.godot_cache_dir in play and "overlay" not in play, "Play and views still mount the game and its imports read-only")
	opts.godot_cache_rw = true
	var import := " ".join(Sandbox._base_bwrap_args(opts))
	_check("--overlay-src %s --tmp-overlay /work" % game in import and "bind %s /work " % game not in import, "An import writes to a throwaway layer over the game")
	_check("--bind %s /work/.godot" % opts.godot_cache_dir in import, "An import keeps its results in the project's import cache")

func test_new_build_starts_from_saved_imports(project: String) -> void:
	var ov := FreeMake.open_overlay(project)
	var made := str(ov.upper).path_join(".godot")
	FreeMake._seed_imports(ov.dirs, ov)
	_check(not DirAccess.dir_exists_absolute(made), "Without saved imports a build starts without any")
	BoxIO.write_regular_text(ov.dirs.godot_cache, "imported/a.ctex", "saved")
	BoxIO.write_regular_text(ov.dirs.saves, "save.dat", "private")
	DirAccess.open(ov.dirs.godot_cache).create_link(str(ov.dirs.saves), "imported/link")
	FreeMake._seed_imports(ov.dirs, ov)
	_check(FileAccess.get_file_as_string(made.path_join("imported/a.ctex")) == "saved", "A new build starts from the saved imports")
	_check(BoxIO.is_symlink(made.path_join("imported/link")), "A link among the imports is copied as a link, never followed")
	_check(not DirAccess.dir_exists_absolute(str(ov.upper).path_join("saves")), "Saves are not shared with the build")
	var seen := Sandbox.overlay_changes(ov.dirs.game, ov.upper)
	_check(seen.ok and seen.added.is_empty() and seen.modified.is_empty() and seen.symlinks.is_empty(), "Copied imports are not changes to the game")
	BoxIO.write_regular_text(made, "imported/a.ctex", "of this build")
	FreeMake._seed_imports(ov.dirs, ov)
	_check(FileAccess.get_file_as_string(made.path_join("imported/a.ctex")) == "of this build", "A build that already has imports keeps its own")
	Sandbox.remove_tree(made)
	DirAccess.rename_absolute(ov.dirs.godot_cache, project.path_join("elsewhere"))
	DirAccess.open(project).create_link(project.path_join("elsewhere"), "godot_cache")
	FreeMake._seed_imports(ov.dirs, ov)
	_check(not DirAccess.dir_exists_absolute(made), "A linked import cache is not followed")

func test_apply_keeps_the_builds_imports(tmp: String) -> void:
	var project := tmp.path_join("apply")
	var ov := _build(project, {"art/a.png": "pixels", "art/a.png.import": "mode=0", "main.gd": "extends Node\n"})
	var dirs: Dictionary = ov.dirs
	BoxIO.write_regular_text(dirs.godot_cache, "imported/a.ctex", "old")
	var refused := FreeMake.apply_overlay(project, ov, "Edit", {"max_apply_bytes": 1})
	_check(refused.get("needs_confirm_large", false) and _cached(dirs) == "old" and not _dirty(dirs), "Asking about a large change leaves the saved imports alone")
	DirAccess.open(ov.upper).create_link("/etc/hostname", "link.txt")
	refused = FreeMake.apply_overlay(project, ov)
	_check(not refused.ok and _cached(dirs) == "old" and not _dirty(dirs), "A refused Apply leaves the saved imports alone")
	DirAccess.remove_absolute(str(ov.upper).path_join("link.txt"))
	_check(FreeMake.apply_overlay(project, ov).ok and _cached(dirs) == "new" and not _dirty(dirs), "Apply keeps the build's imports and asks for no other import")
	_check(DirAccess.get_directories_at(str(dirs.game).path_join(".godot")).is_empty(), "Apply puts no imports in the game folder")

	ov = _build(project, {"main.gd": "extends Node2D\n"}, "unfinished")
	ov.erase("imports_ready")
	_check(FreeMake.apply_overlay(project, ov).ok and _cached(dirs) == "new" and _dirty(dirs), "Without a finished import Apply asks for one")
	DirAccess.remove_absolute(dirs.imports_dirty)
	ov = _build(project, {"main.gd": "extends Node3D\n", "art/a.png.import": "mode=1"}, "other settings")
	_check(FreeMake.apply_overlay(project, ov).ok and _cached(dirs) == "new" and _dirty(dirs), "Import settings that Apply leaves out are not kept as imports either")
	DirAccess.remove_absolute(dirs.imports_dirty)
	BoxIO.write_regular_text(dirs.game, ".godot/imported/b.ctex", "from the Godot editor")
	ov = _build(project, {"main.gd": "extends Control\n"}, "partial")
	_check(FreeMake.apply_overlay(project, ov).ok and _cached(dirs) == "new" and _dirty(dirs), "A game folder with its own imports is imported again")

func _apply(project: String, files: Dictionary) -> void:
	var res := FreeMake.apply_overlay(project, _build(project, files))
	_check(res.ok, "The change applies: " + str(res.get("error", "")))

func test_undo_imports_only_when_needed(project: String) -> void:
	var dirs := FreeMake.layout(project)
	_apply(project, {"main.gd": "extends Node\n", "main.tscn": SCENE, "hero.gd": "class_name Hero\nextends Node\n"})
	_apply(project, {"main.gd": "extends Node3D\n", "main.tscn": SCENE + BARREL, "notes.txt": "hi"})
	_check(FreeMake.undo(project).ok and not _dirty(dirs), "Undoing scripts, scenes and text needs no import")
	_check(FreeMake.redo(project).ok and not _dirty(dirs), "Redoing them needs no import")
	for change in [
		["art", {"art/a.png": "pixels"}],
		["a new class_name script", {"foe.gd": "extends Node\nclass_name Foe\n"}],
		["a script that loses its class_name", {"hero.gd": "extends Node\n"}],
		["project settings", {"project.godot": PROJECT}]]:
		_apply(project, change[1])
		for way in ["undo", "redo"]:
			DirAccess.remove_absolute(dirs.imports_dirty)
			var res: Dictionary = FreeMake.undo(project) if way == "undo" else FreeMake.redo(project)
			_check(res.ok and _dirty(dirs), "%s of %s asks for an import" % [way.capitalize(), change[0]])
	BoxIO.write_regular_text(dirs.root, "imports_dirty", "")
	_apply(project, {"notes.txt": "again"})
	BoxIO.write_regular_text(dirs.root, "imports_dirty", "")
	_check(FreeMake.undo(project).ok and _dirty(dirs), "Undo never drops an import that is still needed")

func test_failed_undo_changes_nothing(project: String) -> void:
	var dirs := FreeMake.layout(project)
	_apply(project, {"a.txt": "a1", "b.txt": "b1"})
	_apply(project, {"a.txt": "a2", "b.txt": "b2", "c.txt": "c2"})
	var saved := str(dirs.history).path_join("rev_000002/before/b.txt")
	DirAccess.rename_absolute(saved, saved + ".gone")
	var stacks := FileAccess.get_file_as_string(dirs.revisions)
	var res := FreeMake.undo(project)
	_check(not res.ok and "b.txt" in str(res.error), "An Undo that cannot read a file says which one (got %s)" % str(res))
	var now := ["a.txt", "b.txt", "c.txt"].map(func(rel): return FileAccess.get_file_as_string(str(dirs.game).path_join(rel)))
	_check(now == ["a2", "b2", "c2"] and FileAccess.get_file_as_string(dirs.revisions) == stacks, "A failed Undo puts every file back (got %s)" % str(now))
	DirAccess.rename_absolute(saved + ".gone", saved)
	_check(FreeMake.undo(project).ok and not FileAccess.file_exists(str(dirs.game).path_join("c.txt")), "The same Undo works once the file is back")

func test_item_list_follows_apply(project: String) -> void:
	var board_script = load("res://addons/grove/free_board.gd")
	var ov := _build(project, {"project.godot": PROJECT, "main.tscn": SCENE, "main.gd": "extends Node3D\n"})
	var key := Index.files_key(Index.effective_files(ov.dirs.game, ov.upper))
	BoxIO.write_regular_text(ov.upper, "main.gd", "extends Node3D\nvar more := 1\n")
	var later := Index.files_key(Index.effective_files(ov.dirs.game, ov.upper))
	_check(key != later, "Changing a script changes what the item list was made from")
	var res: Dictionary = board_script._apply_files(project, ov, "Edit", false, later)
	_check(res.ok and res.get("files_key", "") == Index.files_key(Index.effective_files(ov.dirs.game)), "Apply keeps an item list made from the same files")
	ov = _build(project, {"main.gd": "extends Node3D\nvar other := 1\n"})
	res = board_script._apply_files(project, ov, "Edit", false, later)
	_check(res.ok and not res.has("files_key"), "Apply does not keep an older item list")

func test_watch_scans_in_order(host: Node, project: String) -> void:
	var game: String = FreeMake.init_project(project).dirs.game
	BoxIO.write_regular_text(game, "a.txt", "a")
	var watch := FreeWatch.new()
	watch.set_panel_visible(false)
	watch.begin_build(host, project, {})
	_check(watch._baseline_mtimes.is_empty(), "Starting a build does not wait for the file scan")
	await watch.begin_build(host, project, {})
	_check(watch._baseline_mtimes.keys() == ["a.txt"], "The build starts from the files as they were")
	var rev := watch._files_rev
	BoxIO.write_regular_text(game, "b.txt", "b")
	watch.on_step({"step": 1, "project_dir": project})
	BoxIO.write_regular_text(game, "c.txt", "c")
	await watch.on_step({"step": 2, "project_dir": project})
	for i in 30: await process_frame
	_check(watch._baseline_mtimes.size() == 3 and watch.stats.steps_seen == 2 and watch._files_rev > rev, "An older scan never replaces a newer one (got %s)" % str(watch._baseline_mtimes.keys()))
	BoxIO.write_regular_text(game, "d.txt", "d")
	watch.on_step({"step": 3, "project_dir": project})
	watch.cancel_pending()
	for i in 30: await process_frame
	_check(watch._baseline_mtimes.size() == 3, "A stopped step's file is still new to the next step")
	watch.dispose()

func test_item_names_and_maps_load_in_background(host: Node, tmp: String) -> void:
	var projects := [tmp.path_join("map_one"), tmp.path_join("map_two")]
	for project in projects:
		FreeMake.init_project(project)
		var map := CleanMap.empty_map(project.get_file())
		map.items = {"crate": CleanMap._make_item("crate", "Crate", "prop", "prop")}
		CleanMap.save_map(project, map)
	var cm := CleanMap.new()
	cm.attach(host, projects[0])
	_check(cm.current_map.is_empty(), "Opening a game does not wait for its saved item list")
	await cm.attach(host, projects[1])
	for i in 30: await process_frame
	_check(cm.current_map.title == "map_two", "A list that loads late does not replace the next game's list")
	var shown := []
	cm.map_updated.connect(func(map): shown.append(map.items.crate.name))
	cm.rename_item("crate", "First Name")
	_check(shown == ["First Name"], "A new name shows at once")
	var renamed := await cm.rename_item("crate", "Old Crate")
	for i in 30: await process_frame
	_check(renamed.ok and CleanMap.load_map(projects[1]).map.items.crate.name == "Old Crate" and CleanMap.load_map(projects[0]).map.items.crate.name == "Crate", "The last name is saved, in its own game")
	cm.dispose()

func test_old_view_stops_in_background(host: Node) -> void:
	var lv := LiveView.new()
	lv.attach(host)
	var old := OS.execute_with_pipe("/usr/bin/sleep", ["30"], false)
	lv._proc = {"pid": old.pid, "stdio": old.stdio, "stderr": old.stderr, "rx": {"mutex": Mutex.new(), "stop": false}, "threads": []}
	var t0 := Time.get_ticks_msec()
	# A click's answer can reload the view; the view that is stopping has not failed.
	var failed := []
	lv.load_failed.connect(func(reason, _info): failed.append(reason))
	lv.selection_ready.connect(func(_id, _rect, _picked): lv.load_scene({"game_dir": "/nonexistent-grove-game", "force_reload": true}), CONNECT_ONE_SHOT)
	lv._selection_seq = 1
	lv._proc.rx.merge({"frames": [], "error_line": "", "selection": "{\"request\": 1, \"id\": \"crate\", \"frame\": 1}"})
	lv.poll(0.016)
	if Sandbox.available().ok:
		_check(failed.is_empty(), "Reloading from a click is not a failed view (got %s)" % str(failed))
		_check(Time.get_ticks_msec() - t0 < 100 and lv._stopping_old and lv._proc.is_empty(), "Loading a view does not wait for the old one to stop")
	var until := Time.get_ticks_msec() + 5000
	while lv._stopping_old and Time.get_ticks_msec() < until: await process_frame
	if Sandbox.available().ok:
		_check(not lv._stopping_old and not DirAccess.dir_exists_absolute("/proc/%d" % old.pid), "The old view is gone before the next one starts")
	else: OS.kill(old.pid)
	lv.dispose()

# --- Checks in the real sandbox ---

func _picture(color: Color) -> PackedByteArray:
	var img := Image.create(16, 16, false, Image.FORMAT_RGBA8)
	img.fill(color)
	return img.save_png_to_buffer()

# Each file's name, content and time.
func _listing(dir: String) -> Dictionary:
	var found := {}
	Index._walk_files(dir, "", found)
	for rel in found: found[rel] = [FileAccess.get_md5(found[rel].abs), FileAccess.get_modified_time(found[rel].abs)]
	return found

# The inode changes whenever Godot writes a converted file again.
func _converted(cache: String) -> String:
	return BoxIO.exec_capture("/usr/bin/find", [cache.path_join("imported"), "-name", "*.ctex", "-printf", "%f %i %T@\n"]).output

func test_second_import_converts_nothing(host: Node, project: String) -> void:
	var ov := FreeMake.open_overlay(project)
	var dirs: Dictionary = ov.dirs
	BoxIO.write_regular_text(ov.upper, "project.godot", PROJECT)
	BoxIO.write_regular_text(ov.upper, "main.tscn", SCENE)
	BoxIO.write_regular_text(ov.upper, "main.gd", "extends Node3D\n")
	for color in ["red", "blue"]: BoxIO.write_regular_bytes(ov.upper, "art/%s.png" % color, _picture(Color(color)))
	var built := await FreeMake.verify_project(host, project, ov)
	_check(built.ok and ov.get("imports_ready", false), "The build imports: " + str(built.errors))
	_check(FreeMake.apply_overlay(project, ov).ok and not _dirty(dirs), "Apply keeps those imports")
	var game := _listing(dirs.game)
	var converted := _converted(dirs.godot_cache)
	_check(converted.count(".ctex") == 2, "Both pictures are in the kept imports (got %s)" % converted)
	var res := await FreeMake.sync_game_imports(host, project)
	_check(res.ok and _converted(dirs.godot_cache) == converted, "Importing right after Apply converts nothing: " + str(res.output).right(400))

	Sandbox.remove_tree(dirs.godot_cache)
	res = await FreeMake.sync_game_imports(host, project)
	converted = _converted(dirs.godot_cache)
	var records := Array(DirAccess.get_files_at(str(dirs.godot_cache).path_join("imported"))).filter(func(name): return name.ends_with(".md5"))
	_check(res.ok and converted.count(".ctex") == 2 and records.size() == 2, "An import from nothing finishes its records (got %s)" % str(records))
	res = await FreeMake.sync_game_imports(host, project)
	_check(res.ok and _converted(dirs.godot_cache) == converted, "A second import converts nothing")
	_check(_listing(dirs.game) == game and DirAccess.get_directories_at(str(dirs.game).path_join(".godot")).is_empty(), "Imports leave the game folder untouched")

	var next := FreeMake.open_overlay(project)
	FreeMake._seed_imports(dirs, next)
	var seeded := _converted(str(next.upper).path_join(".godot"))
	BoxIO.write_regular_bytes(next.upper, "art/green.png", _picture(Color.GREEN))
	built = await FreeMake.verify_project(host, project, next)
	var after := _converted(str(next.upper).path_join(".godot"))
	_check(built.ok and after.count(".ctex") == 3 and Array(seeded.split("\n", false)).all(func(line): return line in after), "The next build only converts its new picture")
	FreeMake.discard_overlay(next)
	parts_done += 1

func test_known_batches_skip_the_headless_pass(host: Node, project: String) -> void:
	var game: String = FreeMake.init_project(project).dirs.game
	BoxIO.write_regular_text(game, "project.godot", PROJECT)
	BoxIO.write_regular_text(game, "main.tscn", SCENE)
	BoxIO.write_regular_text(game, "main.gd", "extends Node3D\nfunc _ready() -> void:\n\tvar node := MultiMeshInstance3D.new()\n\tnode.name = \"Posts\"\n\tnode.multimesh = MultiMesh.new()\n\tnode.multimesh.transform_format = MultiMesh.TRANSFORM_3D\n\tnode.multimesh.mesh = BoxMesh.new()\n\tnode.multimesh.instance_count = 3\n\tfor i in 3: node.multimesh.set_instance_transform(i, Transform3D(Basis(), Vector3(i * 4, 0, 0)))\n\tadd_child(node)\n")
	var first := await CleanMap.build_clean_map(host, project)
	var second := await CleanMap.build_clean_map(host, project)
	_check(first.ok and first.probe.passes == 2 and first.map.needs_renderer_mm, "The first list finds batched scenery (%d passes)" % int(first.probe.get("passes", -1)))
	_check(second.ok and second.probe.passes == 1 and second.map.needs_renderer_mm, "The next list starts with the renderer (%d passes)" % int(second.probe.get("passes", -1)))
	var places := func(map: Dictionary) -> Array:
		var found: Array = map.items.values().map(func(it): return "%s %s %d" % [it.id, it.pos, it.parts.size()])
		found.sort()
		return found
	_check(places.call(first.map) == places.call(second.map) and first.map.items.size() >= 2, "Both lists have the same items in the same places (got %s and %s)" % [places.call(first.map), places.call(second.map)])
	var levels := [{"id": "main", "name": "Main", "source": "scene", "scene": "res://main.tscn"}, {"id": "gone", "name": "Gone", "source": "scene", "scene": "res://gone.tscn"}]
	var mixed := await CleanMap.probe_levels_sandboxed(host, game, levels, {"needs_renderer_mm": true})
	_check(mixed.ok and mixed.passes == 2 and mixed.levels.main.ok and not mixed.levels.main.nodes.is_empty(), "When the renderer pass misses a level the headless pass still runs")
	BoxIO.write_regular_text(game, "main.gd", "extends Node3D\n")
	var plain := await CleanMap.build_clean_map(host, project)
	_check(plain.ok and not plain.map.needs_renderer_mm, "A game without batches goes back to the headless pass")
	parts_done += 1

func _wait_board(fb) -> void:
	var until := Time.get_ticks_msec() + 40000
	await process_frame
	while (fb.busy or fb._view_busy or fb._watch.is_render_busy() or fb._clean_map.is_busy() or fb._live_view.is_loading()) and Time.get_ticks_msec() < until: await process_frame

func test_board(project: String) -> void:
	var game: String = FreeMake.init_project(project).dirs.game
	BoxIO.write_regular_text(game, "project.godot", PROJECT)
	BoxIO.write_regular_text(game, "main.tscn", SCENE)
	BoxIO.write_regular_text(game, "main.gd", "extends Node3D\n")
	var studio := Studio.new()
	studio.size = Vector2(1280, 800)
	root.add_child(studio)
	await process_frame
	studio._free_make(project)
	var fb = studio.free_board
	var searched := []
	fb._live_view.frame_ready.connect(func(_info): searched.append(fb.index_data.has("files_key")))
	await _wait_board(fb)
	_check(not searched.is_empty() and not searched[0] and fb.index_data.has("files_key"), "Opening a game shows it before searching it for items (got %s)" % str(searched.slice(0, 3)))
	_check(fb._status_lbl.text.begins_with("View updated"), "The view's status stays after the search (got %s)" % fb._status_lbl.text)

	# The remembered item list and tool check are marked, so using them shows in the prompt.
	await Sandbox.probe_tools(fb, false)
	var tools_key := [false, Sandbox.PASTA, Sandbox.NFT]
	_check(Sandbox._probed_tools.has(tools_key), "A finished tool check is remembered")
	Sandbox._probed_tools[tools_key].summary = "REMEMBERED TOOLS"
	studio.model.internet_access = false
	fb.index_data.items.crate_mark = fb.index_data.items.values()[0].duplicate(true)
	fb.index_data.items.crate_mark.name = "REMEMBERED ITEM"
	var prompts := []
	fb.ask_tools_override = func(sys: String, turns: Array, _tools: Array) -> Dictionary:
		prompts.append(sys + str(turns))
		var call := {"id": "c%d" % prompts.size(), "name": "finish", "arguments": {"summary": "Added a barrel."}}
		if prompts.size() == 1:
			call.name = "write_file"
			call.arguments = {"path": "main.tscn", "content": SCENE + BARREL}
		return {"provider": "mock", "raw_items": [], "messages": [], "tool_calls": [call]}
	fb._prompt_edit.text = "Add a barrel."
	await fb._on_send()
	await _wait_board(fb)
	_check("REMEMBERED TOOLS" in prompts[0], "Send reuses the tool check")
	_check("REMEMBERED ITEM" in prompts[0], "Send reuses the item list")
	_check(fb.index_data.items.has("barrel") and not fb.index_data.items.has("crate_mark"), "The finished build has a new item list")
	_check(fb.overlay.get("imports_ready", false), "The finished build is imported")

	var view_pid := int(fb._live_view._proc.get("pid", -1))
	var loads := int(fb._live_view.stats.loads)
	fb.index_data.items.barrel.name = "Kept Barrel"
	await fb._on_apply()
	_check(fb.overlay.is_empty() and not fb._imports_dirty and not fb._importing and not fb._view_busy, "Apply finishes without another import")
	_check(fb._live_view.is_running() and int(fb._live_view._proc.pid) == view_pid and int(fb._live_view.stats.loads) == loads, "Apply keeps the 3D view open")
	_check(fb.index_data.items.barrel.name == "Kept Barrel" and fb.index_data.files_key == Index.files_key(Index.effective_files(game)), "Apply keeps the item list")
	await _wait_board(fb)
	_check(fb._clean_map_data().items.values().any(func(it): return "Barrel" in str(it.name)), "The saved item list follows Apply")

	await fb._on_undo()
	await _wait_board(fb)
	_check(not fb._imports_dirty and not fb.index_data.items.has("barrel") and int(fb._live_view.stats.loads) > loads, "Undo shows the earlier game")
	fb.close_board()
	var until := Time.get_ticks_msec() + 20000
	while studio.free_board != null and Time.get_ticks_msec() < until: await process_frame
	_check(studio.free_board == null, "The board closes")
	studio.queue_free()
	await process_frame
