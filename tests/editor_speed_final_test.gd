extends SceneTree
## The running 3D view loads a changed game without a new process, folded item list
## rows are made when they are needed, and shadows are off only while the camera moves.
## The first groups need no sandbox, display or graphics card.

const BoxIO = preload("res://addons/grove/box_io.gd")
const Sandbox = preload("res://addons/grove/sandbox.gd")
const FreeMake = preload("res://addons/grove/free_make.gd")
const FreeWatch = preload("res://addons/grove/free_watch.gd")
const FreeBoard = preload("res://addons/grove/free_board.gd")
const CleanMap = preload("res://addons/grove/clean_map.gd")
const LiveView = preload("res://addons/grove/live_view.gd")
const ViewReload = preload("res://addons/grove/view_reload.gd")
const ScriptOrder = preload("res://addons/grove/sandbox_helpers/script_order.gd")
const Studio = preload("res://addons/grove/studio.gd")
const Needs = preload("res://tests/sandbox_needs.gd")

const PROJECT := "config_version=5\n[application]\nconfig/name=\"Quay\"\nrun/main_scene=\"res://main.tscn\"\n[rendering]\nrenderer/rendering_method=\"gl_compatibility\"\n"

var checks := 0
var failures := 0
var unapplied_done := false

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
	var tmp := OS.get_temp_dir().path_join("grove-speed-final-test-%d" % OS.get_process_id())
	Sandbox.remove_tree(tmp)
	for dir in ["fingerprint/game", "fingerprint/cache", "swap/snap_0", "swap/snap_1", "helper"]:
		DirAccess.make_dir_recursive_absolute(tmp.path_join(dir))
	test_script_order()
	test_what_needs_a_new_process(tmp.path_join("fingerprint"))
	test_snapshot_swap(tmp.path_join("swap"))
	if OS.get_name() == "Linux": test_reload_rules(host)
	test_view_helper(tmp.path_join("helper"))
	await test_folded_rows(tmp.path_join("rows"))
	if not Needs.skip("editor_speed_final_test sandbox checks"):
		# Each has its own game and mostly waits for Godot, so they run together.
		test_unapplied_changes(host, tmp.path_join("overlay"))
		await test_reload_in_place(host, tmp.path_join("reload"))
		while not unapplied_done: await process_frame
	Sandbox.remove_tree(tmp)
	host.queue_free()
	await process_frame
	print("%s editor_speed_final_test: %d checks, %d failures" % ["PASS" if failures == 0 else "FAILED", checks, failures])
	quit(int(failures > 0))

# --- Checks that need no sandbox ---

func _order(files: Dictionary) -> Array:
	return ScriptOrder.parents_first(ScriptOrder.read_links(files)).map(func(path): return path.trim_prefix("res://"))

func test_script_order() -> void:
	var order := _order({
		"res://a_kid.gd": "extends Middle\n", "res://middle.gd": "class_name Middle extends \"base/z_base.gd\"\n",
		"res://base/z_base.gd": "extends Node\nconst T = preload(\"tool.gd\")\n", "res://base/tool.gd": "extends RefCounted\n"})
	_check(order == ["base/tool.gd", "base/z_base.gd", "middle.gd", "a_kid.gd"], "Scripts come after what they extend and preload (got %s)" % [order])
	order = _order({"res://a.gd": "extends Node\nfunc f(): return B.SPEED + load(\"uid://cc\").X\n", "res://b.gd": "extends Node\nclass_name B\n", "res://c.gd": "extends Node\n", "res://c.gd.uid": "uid://cc\n"})
	_check(order == ["b.gd", "c.gd", "a.gd"], "Class names and uid:// paths count too (got %s)" % [order])
	order = _order({"res://a.gd": "class_name A\nextends Node\nvar b: B # Kid\n", "res://b.gd": "class_name B\nextends Node\nvar kid: Kid\n", "res://kid.gd": "class_name Kid\nextends A\n"})
	_check(order.size() == 3 and order.find("a.gd") < order.find("kid.gd"), "In a circle a script still comes after the one it extends (got %s)" % [order])
	order = _order({"res://a.gd": "extends \"b.gd\"\n", "res://b.gd": "extends \"a.gd\"\n", "res://c.gd": "extends \"b.gd\"\n"})
	_check(order.size() == 3, "Scripts that extend each other end the search (got %s)" % [order])
	var links := ScriptOrder.read_links({"res://a.gd": "extends Node\nclass Inner extends B:\n\tpass\n", "res://b.gd": "class_name B\n"})
	_check(links["res://a.gd"] == {"parent": "", "uses": ["res://b.gd"]}, "An inner class does not change what the script extends")

func test_what_needs_a_new_process(dir: String) -> void:
	var game := dir.path_join("game")
	var cache := dir.path_join("cache")
	var project := PROJECT + "[autoload]\nState=\"*res://state.gd\"\n[input]\n"
	var files := {
		"project.godot": project, "main.gd": "extends Node3D\n", "main.tscn": "[gd_scene format=3]\n", "state.gd": "extends Node\nconst R = preload(\"rules.gd\")\n",
		"rules.gd": "extends Node\n", "art/a.png": "red", "art/a.png.import": "mode=0", "look.tres": "a", "main.gd.uid": "uid://a",
		".godot/uid_cache.bin": "1", ".godot/editor/notes.cfg": "1"}
	for rel in files: BoxIO.write_regular_text(game, rel, files[rel])
	BoxIO.write_regular_text(cache, "imported/a.ctex", "red")
	var linux := OS.get_name() == "Linux"
	var before := ViewReload.fingerprint(game, cache if linux else "")
	var now := func() -> String: return ViewReload.fingerprint(game, cache if linux else "")
	for change in [["main.gd", "extends Node3D\nvar a := 1\n"], ["main.tscn", "[gd_scene format=3]\n\n"], ["new.gd", "extends Node\n"], [".godot/editor/notes.cfg", "2"]]:
		BoxIO.write_regular_text(game, change[0], change[1])
		_check(not before.is_empty() and now.call() == before, "%s can change in the running view" % change[0])
	for change in [["project.godot", project + "a=1\n"], ["state.gd", "extends Node\nvar a := 1\n"], ["rules.gd", "extends Node\nconst A = 1\n"], ["art/a.png", "blu"], ["art/a.png.import", "mode=1"], ["look.tres", "b"], ["main.gd.uid", "uid://b"], [".godot/uid_cache.bin", "2"]]:
		BoxIO.write_regular_text(game, change[0], change[1])
		_check(now.call() != before, "%s needs a new process" % change[0])
		BoxIO.write_regular_text(game, change[0], files[change[0]])
	_check(now.call() == before, "The same files need no new process")
	if linux:
		BoxIO.write_regular_text(cache, "imported/a.ctex", "blu")
		_check(now.call() != before, "Newly imported art needs a new process")
		BoxIO.write_regular_text(cache, "imported/a.ctex", "red")
		DirAccess.rename_absolute(cache, cache + ".old")
		DirAccess.make_dir_absolute(cache)
		BoxIO.write_regular_text(cache, "imported/a.ctex", "red")
		_check(now.call() != before, "A replaced import folder needs a new process")
	BoxIO.write_regular_text(game, "main.gd", "extends Node3D\nstatic var a := 1\n")
	_check(now.call() == "", "A game with static variables always gets a new process")

func test_snapshot_swap(dir: String) -> void:
	var old := dir.path_join("snap_0")
	var next := dir.path_join("snap_1")
	for rel in ["main.gd", "gone.gd", ".godot/a.bin"]: BoxIO.write_regular_text(old, rel, "old")
	for rel in ["main.gd", "sub/new.gd", ".godot/a.bin"]: BoxIO.write_regular_text(next, rel, "new")
	var inode := func(path: String) -> String: return BoxIO.exec_capture("/usr/bin/stat", ["-c", "%i", path]).output if OS.get_name() == "Linux" else ""
	var mounted: String = inode.call(old)
	_check(ViewReload.swap_snapshots(old, next), "Two snapshots change places")
	_check(inode.call(next) == mounted, "The folder a view reads is the one with the new files")
	var read := func(path: String) -> String: return FileAccess.get_file_as_string(path)
	_check(read.call(next.path_join("main.gd")) == "new" and read.call(next.path_join("sub/new.gd")) == "new" and read.call(next.path_join(".godot/a.bin")) == "new" and not FileAccess.file_exists(next.path_join("gone.gd")), "The new name has the new files")
	_check(read.call(old.path_join("main.gd")) == "old" and read.call(old.path_join("gone.gd")) == "old" and not DirAccess.dir_exists_absolute(old.path_join("sub")), "The old name keeps the old files")
	_check(Array(DirAccess.get_directories_at(dir)) == ["snap_0", "snap_1"], "Nothing else is left behind")

func test_reload_rules(host: Node) -> void:
	var lv := LiveView.new()
	lv.attach(host)
	var spec := {"game_dir": "/a", "home_dir": "/h", "scene": "res://one.tscn"}
	_check(not lv._can_reload(spec), "Without a running view there is nothing to reload")
	var old := OS.execute_with_pipe("/usr/bin/sleep", ["60"], false)
	lv._proc = {"pid": old.pid, "stdio": old.stdio, "stderr": old.stderr, "rx": {"mutex": Mutex.new(), "stop": false, "frames": []}, "threads": [], "reloads": 0}
	lv._current_spec = spec
	_check(lv._can_reload(spec.merged({"scene": "res://two.tscn", "yaw": 3.0, "hide_ui": true}, true)), "Another scene or camera can load in the running view")
	for key in ["game_dir", "home_dir", "model_file", "level_call", "screen", "screen_calls", "rendering_method", "snapshot_of"]:
		_check(not lv._can_reload(spec.merged({key: "other"}, true)), "A different %s needs a new process" % key)
	lv._current_spec = spec.merged({"snapshot_of": "/game"})
	_check(lv._can_reload(spec.merged({"snapshot_of": "/game", "game_dir": "/b"}, true)), "Another snapshot of the same game can load in the running view")
	_check(not lv._can_reload(spec), "Unapplied changes are never moved into the game's own folder")
	lv._proc.reloads = LiveView.MAX_RELOADS
	_check(not lv._can_reload(lv._current_spec), "After %d reloads a new process starts" % LiveView.MAX_RELOADS)
	lv._proc.reloads = 0
	lv._loading = true
	_check(not lv._can_reload(lv._current_spec), "A view that is still loading is not reloaded")
	lv._load_seq = 7
	lv._handle_frame_event({"seq": 6, "slot": 0})
	_check(lv._loading and not lv._proc.is_empty(), "A late frame of the last world does not end the load")
	lv.dispose()

const PROBE := """extends "view_scene.gd"
func _live_read_stdin() -> void: pass

func _emit_live_frame(seq: int, w: int, h: int, want_items: bool, flight_step := 0, flight_total := 0) -> void:
	_show_shadows(want_items or _screen)
	var names := _live_items.map(func(it): return it.name)
	names.sort()
	var lamps := ["Sun", "Dim"].map(func(title): return current_scene.get_node(title).shadow_enabled)
	var seen: Array = root.get_node("State").seen # A reload keeps only autoloads.
	seen.append({"seq": seq, "says": current_scene.says(), "names": names, "made": _runtime_items.map(func(it): return it.name),
		"same": _item_lists(want_items, flight_total).items_same, "lamps": lamps, "shows": [_highlight_id, _yaw_deg]})
	match seen.size():
		1: _live_pending_pose = {"seq": 1, "want_items": false}
		2: _live_pending_pose = {"seq": 2, "want_items": true}
		3:
			_live_pending_pose = {"seq": 3, "want_items": false}
			_screen = true
		4:
			_screen = false
			current_scene.get_node("Sun").free()
			_show_shadows(false)
			_show_shadows(true)
			for file in DirAccess.get_files_at("res://.next"): DirAccess.copy_absolute("res://.next/" + file, "res://" + file)
			_live_cmd_queue = [{"op": "reload", "seq": 9, "args": ["--live", "--yaw", "50"]}]
		5:
			var roots := root.get_children().map(func(node): return node.name)
			var out := FileAccess.open("res://out.json", FileAccess.WRITE)
			out.store_string(JSON.stringify({"seen": seen, "roots": roots, "views": _views.size(), "far": _orbit_cam.far}))
			out.close()
			_live_stdin_thread.wait_to_finish()
			quit()
"""

func _game(size: float, kid: String, extra := "") -> Dictionary:
	return {
		"base.gd": "class_name Base\nextends Node3D\nconst TAG = \"base%d\"\nfunc says(): return TAG\n" % size,
		"kid.gd": "class_name Kid\nextends Base\nconst WORD = \"%s\"\n" % kid,
		"crate.tscn": "[gd_scene load_steps=2 format=3]\n[sub_resource type=\"BoxMesh\" id=\"1\"]\nsize = Vector3(%s, 1, 1)\n[node name=\"Crate\" type=\"MeshInstance3D\"]\nmesh = SubResource(\"1\")\n" % size,
		"main.gd": "extends Node3D\nconst CRATE = preload(\"res://crate.tscn\")\nfunc _ready():\n\tvar crate := CRATE.instantiate()\n\tcrate.name = \"Made%s\"\n\tadd_child(crate)\nfunc says():\n\tvar kid := Kid.new()\n\tvar words := [kid.TAG, kid.WORD, get_node(\"Made%s\").mesh.size.x, $Placed.mesh.size.x]\n\tkid.free()\n\treturn words\n" % [kid, kid],
		"main.tscn": "[gd_scene load_steps=3 format=3]\n[ext_resource type=\"Script\" path=\"res://main.gd\" id=\"1\"]\n[ext_resource type=\"PackedScene\" path=\"res://crate.tscn\" id=\"2\"]\n[node name=\"Main\" type=\"Node3D\"]\nscript = ExtResource(\"1\")\n[node name=\"Sun\" type=\"DirectionalLight3D\" parent=\".\"]\nshadow_enabled = true\n[node name=\"Dim\" type=\"OmniLight3D\" parent=\".\"]\n[node name=\"Placed\" parent=\".\" instance=ExtResource(\"2\")]\n" + extra}

func test_view_helper(game: String) -> void:
	BoxIO.write_regular_text(game, "project.godot", PROJECT + "[autoload]\nState=\"*res://state.gd\"\n")
	BoxIO.write_regular_text(game, "state.gd", "extends Node\nvar seen := []\n")
	for file in ["view_scene.gd", "live_pick.gd", "script_order.gd"]:
		BoxIO.write_regular_text(game, ".probe/" + file, FileAccess.get_file_as_string("res://addons/grove/sandbox_helpers/" + file))
	BoxIO.write_regular_text(game, ".probe/probe.gd", PROBE)
	var next := _game(2, "new", "[node name=\"Barrel\" type=\"Node3D\" parent=\".\"]\n")
	var now := _game(1, "old")
	for file in now: BoxIO.write_regular_text(game, file, now[file])
	for file in next: BoxIO.write_regular_text(game, ".next/" + file, next[file])
	# The editor writes the list of class names a game starts with.
	BoxIO.write_regular_text(game, ".godot/global_script_class_cache.cfg", "list=[%s]\n" % ", ".join([["Base", "Node3D"], ["Kid", "Base"]].map(func(row):
		return "{\"base\": &\"%s\", \"class\": &\"%s\", \"icon\": \"\", \"is_abstract\": false, \"is_tool\": false, \"language\": &\"GDScript\", \"path\": \"res://%s.gd\"}" % [row[1], row[0], row[0].to_lower()])))
	var ran := BoxIO.exec_capture(OS.get_executable_path(), ["--headless", "--no-header", "--path", game, "--quit-after", "2000", "--script", "res://.probe/probe.gd", "--", "--live", "--highlight-id", "Crate"])
	var report := BoxIO.read_plain_json(game, "out.json")
	if not report.ok or not report.data is Dictionary:
		_check(false, "The view helper runs: " + str(ran.output).right(3000))
		return
	var seen: Array = report.data.seen
	_check(not LiveView.has_script_error(ran.output), "The view helper reports no script errors: " + str(ran.output).right(2000))
	_check(seen[0].says == ["base1", "old", 1.0, 1.0] and seen[0].seq == 0, "The game loads (got %s)" % [seen[0]])
	_check(seen[0].lamps == [true, false] and seen[1].lamps == [false, false], "Shadows go off while the camera moves")
	_check(seen[2].lamps == [true, false], "Only lights that had shadows get them back when the camera stops")
	_check(seen[3].lamps == [true, false], "A shown screen keeps its shadows")
	_check(seen[4].seq == 9 and seen[4].says == ["base2", "new", 2.0, 2.0], "A reload runs the new parent, child, preloaded and placed scenes (got %s)" % [seen[4]])
	_check("Barrel" in seen[4].names and "Madenew" in seen[4].names and "Madeold" not in seen[4].names and seen[4].made == seen[4].made.filter(func(title): return title != "Madeold"), "A reload lists the new world's items only (got %s, %s)" % [seen[4].names, seen[4].made])
	_check(seen[2].same and not seen[4].same, "The new world's lists are sent again")
	_check(seen[4].shows == ["", 50.0] and seen[4].lamps == [true, false], "A reload starts from its own settings (got %s)" % [seen[4]])
	_check(report.data.roots == ["State", "Main", "_GroveLiveVP"], "Only autoloads stay from the last world (got %s)" % [report.data.roots])

func _outline(row: TreeItem, depth := 0) -> Array:
	var out := []
	while row != null:
		out.append("-".repeat(depth) + (row.get_text(0) if row.get_metadata(0) != null else "?") + ("+" if row.collapsed and row.get_first_child() != null else ""))
		out.append_array(_outline(row.get_first_child(), depth + 1))
		row = row.get_next()
	return out

func _row(board, label: String) -> TreeItem:
	var row: TreeItem = board._item_tree.get_root()
	while row != null and row.get_text(0) != label: row = row.get_next_in_tree()
	return row

func _unfold(board, label: String) -> void:
	_row(board, label).collapsed = false
	await process_frame
	await process_frame

func test_folded_rows(project: String) -> void:
	FreeMake.init_project(project)
	var studio := Studio.new(); root.add_child(studio)
	var board := FreeBoard.new(); root.add_child(board)
	await board.open(studio, project)
	while board._clean_map.is_busy() or board._view_busy: await process_frame
	var map := CleanMap.empty_map()
	map.levels = [{"id": "yard", "name": "Yard", "probed": true, "places": [{"id": "gate", "name": "Gate"}]}, {"id": "cave", "name": "Cave", "probed": true, "places": [{"id": "pool", "name": "Pool"}]}, {"id": "attic", "name": "Attic", "probed": false, "places": []}]
	for row in [["barrel", "prop", {"level_id": "yard", "place_id": "gate"}], ["cart", "prop", {"level_id": "yard"}], ["frog", "prop", {"level_id": "cave", "place_id": "pool"}],
			["chest", "prop", {"level_id": "cave", "members": ["coins"]}], ["coins", "prop", {"level_id": "cave", "holder_id": "chest", "members": ["coin_a", "coin_b"]}],
			["coin_a", "prop", {"level_id": "cave", "kind_id": "coins"}], ["coin_b", "prop", {"level_id": "cave", "kind_id": "coins"}],
			["jump", "rule", {"group": "player.gd"}], ["run", "rule", {"group": "player.gd"}], ["score", "rule", {"group": "game.gd"}], ["hero", "character", {"parts": [{"name": "Hat", "type": "Mesh"}]}]]:
		map.items[row[0]] = CleanMap._make_item(row[0], row[0].capitalize(), row[1], row[1]).merged(row[2], true)
	board._clean_map.current_map = map
	board._on_clean_map_updated(map)
	var yard := ["-Levels (3)", "--Yard", "---Gate (1)", "----Barrel", "---Cart"]
	var folded := ["?", "-Whole game"] + yard + ["--Cave+", "---?", "--Attic (not opened yet)+", "---not opened yet", "-Characters (1)", "--Hero+", "---?", "-Rules & Code (3)+", "--?"]
	var tree: Tree = board._item_tree
	_check(_outline(tree.get_root()) == folded, "Folded levels, sections and items have no rows yet (got %s)" % [_outline(tree.get_root())])
	board._populate_tree()
	_check(_outline(tree.get_root()) == folded and board._unfilled.size() == 3, "Rebuilding keeps them empty")

	await _unfold(board, "Rules & Code (3)")
	_check(_outline(_row(board, "Rules & Code (3)")) == ["Rules & Code (3)", "-game.gd (1)+", "--?", "-player.gd (2)+", "--?"], "Opening a section lists its folded groups (got %s)" % [_outline(_row(board, "Rules & Code (3)"))])
	await _unfold(board, "player.gd (2)")
	_check(_outline(_row(board, "player.gd (2)")) == ["player.gd (2)", "-Jump", "-Run"], "Opening a group lists its items")
	await _unfold(board, "Hero")
	_check(_outline(_row(board, "Hero")) == ["Hero", "-Hat (Mesh)"], "Opening an item lists its parts")
	_row(board, "Rules & Code (3)").collapsed = true
	board._populate_tree()
	_check(_row(board, "Jump") != null and _row(board, "Rules & Code (3)").collapsed and not _row(board, "player.gd (2)").collapsed, "A rebuild keeps rows that were opened and the reader's folds")

	# A click in the picture on an item three folded rows deep.
	board.last_view = {"ok": true, "level_id": "cave", "items": [{"id": "coin_b", "name": "Coin B"}]}
	board._on_selection_ready("coin_b", [0, 0, 10, 10], true)
	var row: TreeItem = tree.get_selected()
	var line := []
	while row != null and row != tree.get_root():
		line.append(row.get_text(0))
		row = row.get_parent()
		_check(row == null or not row.collapsed, "%s is shown" % line[-1])
	_check(board.selected_item == "coin_b" and line == ["Coin B", "Coins ×2", "Chest", "Cave", "Levels (3)"], "Jumping to an item opens every row above it (got %s)" % [line])
	_check((await board._clean_map.rename_item("coin_b", "Old Coin")).ok and tree.get_selected().get_text(0) == "Old Coin" and board.selected_item == "coin_b", "Renaming a selected item keeps its row selected")
	board.selected_item = "score"
	board._populate_tree()
	_check(tree.get_selected() == _row(board, "Score") and not _row(board, "game.gd (1)").collapsed, "A selected item in a folded group gets its row")

	# The rows that wait must not outlive the list they are in.
	_row(board, "Hero").collapsed = true
	board.selected_item = ""
	board._clean_map.current_map = CleanMap.empty_map()
	board._clean_map.current_map.items = {"box": CleanMap._make_item("box", "Box", "rule", "rule")}
	board._populate_tree()
	_check(_outline(tree.get_root()) == ["?", "-Whole game", "-Rules & Code (1)", "--Box"], "Another item list replaces the rows (got %s)" % [_outline(tree.get_root())])
	_check(board._unfilled.keys().all(func(waiting): return is_instance_valid(waiting)) and board._tree_rows.values().all(func(made): return is_instance_valid(made)), "No removed row is kept")
	board._clean_map.current_map = CleanMap.empty_map()
	board._clean_map.current_map.items = {"guard": CleanMap._make_item("guard", "Guard", "character", "character").merged({"parts": [{"name": "Hat", "type": "Mesh"}]}, true)}
	board._populate_tree()
	_check(_outline(_row(board, "Guard")) == ["Guard+", "-?"], "The next item's parts have no rows yet (got %s)" % [_outline(_row(board, "Guard"))])
	board.last_view = {"ok": true, "items": [{"id": "guard", "name": "Guard"}]}
	board._on_selection_ready("guard", [0, 0, 10, 10], true)
	_check(tree.get_selected() == _row(board, "Guard") and _outline(_row(board, "Guard")) == ["Guard", "-Hat (Mesh)"], "Picking an item with parts lists them (got %s)" % [_outline(_row(board, "Guard"))])
	await board._switch_project_dir(project.path_join("other"))
	_check(board._unfilled.keys().all(func(waiting): return is_instance_valid(waiting)), "Another game forgets the waiting rows")
	board.close_board(); studio.queue_free()
	await process_frame

# --- Checks in the real sandbox ---

# got.shown is the last frame the view sent, got.failed its failure reasons.
func _view(host: Node, got: Dictionary) -> LiveView:
	var lv := LiveView.new()
	lv.attach(host)
	got.merge({"shown": {}, "failed": []})
	lv.frame_ready.connect(func(info): got.shown = info)
	lv.load_failed.connect(func(reason, _info): got.failed.append(reason))
	return lv

func _load(lv: LiveView, spec: Dictionary) -> int:
	await lv.load_scene(spec.merged({"force_reload": true}))
	await _until(lv, func(): return not lv.is_loading())
	return int(lv._proc.get("pid", -1))

func _until(lv: LiveView, done: Callable) -> void:
	var until := Time.get_ticks_msec() + 30000
	while not done.call() and Time.get_ticks_msec() < until:
		lv.poll(0.016)
		OS.delay_msec(5)
		await process_frame

func _names(got: Dictionary) -> Array:
	return got.shown.items.map(func(it): return it.name)

func _gone(pid: int) -> bool:
	return not DirAccess.dir_exists_absolute("/proc/%d" % pid)

func test_reload_in_place(host: Node, project: String) -> void:
	var dirs: Dictionary = FreeMake.init_project(project).dirs
	var got := {}
	var lv := _view(host, got)
	# A roof over a floor, under a light from straight above: the floor's middle is in shadow.
	var room := "[sub_resource type=\"BoxMesh\" id=\"3\"]\nsize = Vector3(20, 0.2, 20)\n"
	var write := func(files: Dictionary) -> void:
		for file in files: BoxIO.write_regular_text(dirs.game, file, files[file])
	var world := func(size: float, kid: String, extra := "") -> void:
		var files := _game(size, kid, "transform = Transform3D(1, 0, 0, 0, 1, 0, 0, 0, 1, 0, 3, 0)\n[node name=\"Floor\" type=\"MeshInstance3D\" parent=\".\"]\nmesh = SubResource(\"3\")\n" + extra)
		files["main.tscn"] = files["main.tscn"].replace("[node name=\"Main\"", room + "[node name=\"Main\"").replace("shadow_enabled = true", "shadow_enabled = true\ntransform = Transform3D(1, 0, 0, 0, 0, 1, 0, -1, 0, 0, 9, 0)")
		files["main.gd"] = files["main.gd"].replace("\tadd_child(crate)\n", "\tcrate.position.x = 6\n\tadd_child(crate)\n\tname = \"_\".join(says().map(func(word): return str(word).replace(\".\", \"\")))\n")
		write.call(files)
	BoxIO.write_regular_text(dirs.game, "project.godot", PROJECT)
	BoxIO.write_regular_bytes(dirs.game, "a.png", Image.create(4, 4, false, Image.FORMAT_RGB8).save_png_to_buffer())
	world.call(4, "old")
	await FreeMake.sync_game_imports(host, project)
	var spec := {"game_dir": dirs.game, "godot_cache_dir": dirs.godot_cache, "home_dir": dirs.root.path_join("views/latest"), "keep_camera": true, "cam_pos": [0, 1.5, 9], "yaw": 0.0, "pitch": 10.0, "dist": 9.0}
	var pid := await _load(lv, spec)
	_check(got.failed.is_empty() and lv.is_running() and "Crate" not in _names(got) and "Madeold" in _names(got), "The game loads (%s, %s)" % [got.failed, _names(got)])
	# The middle of the floor, seen from the same spot while moving and at rest.
	var floor_light := func() -> float:
		var img: Image = got.shown.image
		var spot := Vector2(img.get_size()) * Vector2(0.5, 0.478)
		return img.get_pixelv(Vector2i(spot)).get_luminance()
	var still: float = floor_light.call()
	lv.set_camera(Vector3(0, 1.5, 9), 0.0, 10.0, 9.0)
	await _until(lv, func(): return not got.shown.is_crisp)
	var moving: float = floor_light.call()
	await _until(lv, func(): return got.shown.is_crisp)
	_check(moving > still + 0.05, "The shadow is gone while the camera moves (%.2f, then %.2f)" % [still, moving])
	_check(absf(floor_light.call() - still) < 0.02, "The shadow is back when the camera stops (%.2f, first %.2f)" % [floor_light.call(), still])

	world.call(3, "new", "[node name=\"Barrel\" type=\"Node3D\" parent=\".\"]\n")
	var t0 := Time.get_ticks_msec()
	var next := await _load(lv, spec)
	var in_place_ms := Time.get_ticks_msec() - t0
	_check(next == pid and got.failed.is_empty(), "Changed scripts and scenes load in the same process (%s)" % [got.failed])
	_check("Barrel" in _names(got) and "Madenew" in _names(got) and "Madeold" not in _names(got) and got.shown.was_loading and got.shown.is_crisp, "The new items arrive with the first picture (got %s)" % [_names(got)])
	world.call(5, "last")
	next = await _load(lv, spec)
	_check(next == pid and "Barrel" not in _names(got) and "Madelast" in _names(got), "A second reload works too (got %s)" % [_names(got)])
	var sel := []
	lv.selection_ready.connect(func(id, rect, _picked): sel.append([id, rect.size()]))
	lv.set_highlight("Placed")
	await _until(lv, func(): return not sel.is_empty())
	_check(sel == [["Placed", 4]], "Items of the new world can be outlined (got %s)" % [sel])

	write.call({"base.gd": "class_name Base\nextends Node3D\nfunc says(: return 1\n"})
	next = await _load(lv, spec)
	_check(got.failed.size() == 1 and next == -1 and _gone(pid), "A broken script fails once, after a try in a new process (%s)" % [got.failed])
	world.call(4, "fixed")
	pid = await _load(lv, spec)
	_check(got.failed.size() == 1 and "Madefixed" in _names(got), "The repaired game loads")
	for change in [["project settings", "project.godot", (PROJECT + "[input]\n").to_utf8_buffer()], ["a picture", "a.png", Image.create(8, 8, false, Image.FORMAT_RGB8).save_png_to_buffer()]]:
		BoxIO.write_regular_bytes(dirs.game, change[1], change[2])
		t0 = Time.get_ticks_msec()
		next = await _load(lv, spec)
		_check(next > 0 and next != pid and _gone(pid) and "Madefixed" in _names(got), "Changing %s starts a new process and ends the old one" % change[0])
		pid = next
	print("  in place %d ms, new process %d ms" % [in_place_ms, Time.get_ticks_msec() - t0])
	write.call({"extra.gd": "extends Node\n"})
	next = await _load(lv, spec)
	_check(next == pid, "A new script loads in the same process")
	DirAccess.remove_absolute(dirs.game.path_join("extra.gd"))
	next = await _load(lv, spec)
	_check(next > 0 and next != pid and _gone(pid), "Deleting a script starts a new process")
	pid = next
	lv._proc.reloads = LiveView.MAX_RELOADS
	next = await _load(lv, spec)
	_check(next > 0 and next != pid and _gone(pid), "The view starts fresh after its last allowed reload")
	lv.dispose()
	_check(_gone(next), "Closing the view ends its process")

func test_unapplied_changes(host: Node, project: String) -> void:
	var ov := FreeMake.open_overlay(project)
	var got := {}
	var lv := _view(host, got)
	var write := func(files: Dictionary) -> void:
		for file in files: BoxIO.write_regular_text(ov.upper, file, files[file])
	write.call(_game(1, "old").merged({"project.godot": PROJECT}))
	await FreeMake.verify_project(host, project, ov)
	var spec := {"game_dir": ov.dirs.game, "overlay_upper": ov.upper, "godot_cache_dir": ov.dirs.godot_cache, "home_dir": ov.dirs.root.path_join("views/latest")}
	var pid := await _load(lv, spec)
	var first := lv._last_good_owned_snap
	write.call(_game(2, "new"))
	var next := await _load(lv, spec)
	_check(pid > 0 and next == pid and "Madenew" in _names(got), "Unapplied changes load in the same process (%s, %s)" % [got.failed, _names(got)])
	var good := lv._last_good_owned_snap
	_check(good != first and not DirAccess.dir_exists_absolute(first) and FileAccess.get_file_as_string(good.path_join("kid.gd")).contains("new"), "Only the shown snapshot is kept")
	_check(DirAccess.get_files_at(ov.dirs.game).is_empty(), "The game's own folder stays as it was")
	write.call({"main.gd": "extends Node3D\nfunc broken(\n"})
	await _load(lv, spec)
	_check(got.failed.size() == 1 and lv._last_good_owned_snap == good and FileAccess.get_file_as_string(good.path_join("main.gd")).contains("Madenew"), "A broken change keeps the last good files")
	lv.resume(Vector3(0, 2, 8), 0.0, 10.0, 8.0)
	await _until(lv, func(): return lv.is_running() and not lv.is_loading())
	_check(lv.is_running() and "Madenew" in _names(got), "The last good world comes back")
	lv.dispose()
	_check(not DirAccess.dir_exists_absolute(good), "Closing the view removes its snapshot")
	unapplied_done = true
