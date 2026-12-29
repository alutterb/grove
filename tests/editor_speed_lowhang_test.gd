extends SceneTree
## The faster lookups in the item list, file index, game check and 3D view must
## give the answers the slow ones gave. Needs no sandbox, display or graphics card:
## the helper scripts run here directly, on small games this test writes itself.

const BoxIO = preload("res://addons/grove/box_io.gd")
const Sandbox = preload("res://addons/grove/sandbox.gd")
const Index = preload("res://addons/grove/free_index.gd")
const FreeMake = preload("res://addons/grove/free_make.gd")
const CleanMap = preload("res://addons/grove/clean_map.gd")
const LiveView = preload("res://addons/grove/live_view.gd")
const FreeBoard = preload("res://addons/grove/free_board.gd")
const GamesPage = preload("res://addons/grove/games_page.gd")

var checks := 0
var failures := 0

func _check(cond: bool, msg: String) -> void:
	checks += 1
	if not cond:
		failures += 1
		printerr("FAILED: ", msg)

func _initialize() -> void:
	var tmp := OS.get_temp_dir().path_join("grove-speed-lowhang-test-%d" % OS.get_process_id())
	for dir in ["index", "check", "view", "map_copy", "live/proj", "live/old_game"]:
		DirAccess.make_dir_recursive_absolute(tmp.path_join(dir))
	test_free_disk_space(tmp)
	test_made_up_names()
	test_counts()
	test_matching_moved_items()
	test_index_folders(tmp.path_join("index"))
	test_game_check(tmp.path_join("check"))
	test_view_items(tmp.path_join("view"))
	test_view_lists_and_picture(tmp.path_join("live"))
	test_map_copy_removed(tmp.path_join("map_copy"))
	test_pace_while_working()
	Sandbox.remove_tree(tmp)
	if failures == 0:
		print("PASS editor_speed_lowhang_test: %d checks, 0 failures" % checks)
		quit(0)
	else:
		printerr("FAILED editor_speed_lowhang_test: %d checks, %d failures" % [checks, failures])
		quit(1)

func test_free_disk_space(tmp: String) -> void:
	var avail := Sandbox.free_disk_bytes(tmp)
	_check(avail > 0, "free disk space is reported")
	if OS.get_name() == "Linux":
		var df := BoxIO.exec_capture("/usr/bin/df", ["-B1", "--output=avail", tmp])
		var expected := int(str(df.output).strip_edges().get_slice("\n", 1))
		_check(df.ok and absi(avail - expected) < 1 << 30, "free disk space is what df says (%d, df %d)" % [avail, expected])
	_check(Sandbox.free_disk_bytes(tmp.path_join("not/there/yet")) > 0, "a missing folder uses the disk it would be on")

func _old_is_made_up_name(raw: String) -> bool:
	if CleanMap._is_engine_name(raw.strip_edges()): return true
	var low := raw.strip_edges().to_lower()
	if low.is_empty() or low in ["unknown", "unnamed", "n/a", "null", "none", "item", "object", "prop", "mesh", "node"]: return true
	if RegEx.create_from_string("^(box|ball|sphere|cyl|cylinder|cone|tube|post|quad|plane|ring|rock|capsule|mesh|node|csg|mm|part|piece|item|prop|obj|object)[_\\- ]+(?:(?=[a-f]*[0-9])[0-9a-f]{4,8}|[0-9]+|mat[0-9]*|part[0-9]*|seg[0-9]*|inst[0-9]*)$").search(low) != null: return true
	if RegEx.create_from_string("^(node|node2d|node3d|meshinstance3d|multimeshinstance3d|staticbody3d|characterbody3d|rigidbody3d|area3d|collisionshape3d|csgbox3d|csgsphere3d|csgcylinder3d|mesh|box|cube|sphere|cylinder|prop|item|obj|object|part|group|cluster)[_\\- ]*[0-9]*$").search(low) != null: return true
	return RegEx.create_from_string("^[a-z]+_(?=[a-f]*[0-9])[0-9a-f]{6}$").search(low) != null

func test_made_up_names() -> void:
	for raw in ["", "  ", "Box_12", "box 143541", "box_facade", "wall_2a9b0c", "wall_facade", "Rock-mat3", "rock_seg", "Cube7", "cluster", "Group 4",
			"MeshInstance3D2", "Mesh Instance 3D", "@Node3D@4", "Item", "N/A", "Watchman", "Old Mill", "Box Office", "Part Timer", "Ring of Fire", "Level 2", "Café", "node_x"]:
		_check(CleanMap.is_made_up_name(raw) == _old_is_made_up_name(raw), "'%s' is judged as before" % raw)
	for raw in ["Box_12", "wall_2a9b0c", "Cube7", "Unnamed"]:
		_check(CleanMap.is_made_up_name(raw), "'%s' is a made-up name" % raw)
	for raw in ["Watchman", "wall_facade", "Box Office"]:
		_check(not CleanMap.is_made_up_name(raw), "'%s' is a real name" % raw)

func test_counts() -> void:
	var map := {"levels": [{}, {}], "items": {
		"a": {"name": "Watchman", "category": "character"},
		"b": {"name": "Box_12", "category": "prop", "unclear": true},
		"c": {"name": "Cube7", "category": "prop"},
		"d": {"name": "Box_13", "category": "prop", "status": "gone"},
		"e": {"name": "Part 1", "category": "prop", "parent_id": "b"}
	}}
	var plain := {"levels": 2, "present": 3, "gone": 1, "unclear": 1, "by_category": {"character": 1, "prop": 2}}
	_check(CleanMap.summarize_counts(map) == plain, "the board's counts leave out made-up names: %s" % CleanMap.summarize_counts(map))
	_check(CleanMap.summarize_counts(map, true) == plain.merged({"made_up": 2}), "made-up names are counted on request: %s" % CleanMap.summarize_counts(map, true))

# _pair_items as it was, testing every old item against every new one.
func _old_pair_items(prev_items: Dictionary, items: Dictionary) -> Dictionary:
	var by_key := {}
	var pairs := {}
	var claimed := {}
	var fids: Array = items.keys()
	fids.sort()
	for pid in prev_items:
		var side := "row|" if CleanMap._is_row(prev_items[pid]) else ""
		for mk in prev_items[pid].get("match_keys", []):
			var known := str(by_key.get(side + str(mk), ""))
			if known.is_empty() or (str(prev_items[known].get("status", "")) == "gone" and str(prev_items[pid].get("status", "")) != "gone"): by_key[side + str(mk)] = str(pid)
	var can_resemble := func(pid: String, fit: Dictionary) -> bool:
		var pit: Dictionary = prev_items[pid]
		if fit.has("surfaces") or pit.has("surfaces"): return false
		return str(pit.get("category", "")) == str(fit.get("category", "")) and CleanMap._is_row(pit) == CleanMap._is_row(fit) and not fit.has("members") and not pit.has("members")
	for step in 4:
		for fid in fids:
			if pairs.has(fid): continue
			var side := "row|" if CleanMap._is_row(items[fid]) else ""
			for mk in items[fid].get("match_keys", []):
				var c := str(by_key.get(side + str(mk), ""))
				if CleanMap._match_pass(str(mk)) == step and not c.is_empty() and not claimed.has(c):
					claimed[c] = true
					pairs[fid] = c
					break
		if step != 2: continue
		var near := []
		for fid in fids:
			if pairs.has(fid): continue
			var fit: Dictionary = items[fid]
			for pid in prev_items:
				if claimed.has(pid): continue
				var pit: Dictionary = prev_items[pid]
				var d := CleanMap._vec3_dist(fit.get("pos"), pit.get("pos"))
				if d > CleanMap.RECONCILE_DIST or str(pit.get("level_id", "")) != str(fit.get("level_id", "")) or not can_resemble.call(str(pid), fit): continue
				var sk := str(pit.get("kind", "")) == str(fit.get("kind", ""))
				var ss := (not str(fit.get("scene", "")).is_empty()) and str(pit.get("scene", "")) == str(fit.get("scene", ""))
				var sh := (not str(fit.get("shape_sig", "")).is_empty()) and str(pit.get("shape_sig", "")) == str(fit.get("shape_sig", ""))
				if (str(pit.get("status", "")) == "gone" and not (sk or ss or sh)) or (not sk and not ss and not sh and d > 0.75): continue
				near.append([d - (0.8 if ss else 0.0) - (0.6 if sh else 0.0) - (0.3 if sk else 0.0), str(fid), str(pid)])
		near.sort()
		for hit in near:
			if not pairs.has(hit[1]) and not claimed.has(hit[2]):
				claimed[hit[2]] = true
				pairs[hit[1]] = hit[2]
	for fid in fids:
		if not pairs.has(fid) and prev_items.has(fid) and not claimed.has(fid) and can_resemble.call(str(fid), items[fid]):
			claimed[fid] = true
			pairs[fid] = str(fid)
	return pairs

# Half-metre positions, so many candidates are equally far away and ids decide.
func _random_items(rng: RandomNumberGenerator, prefix: String) -> Dictionary:
	var items := {}
	for i in 300:
		var it := {
			"level_id": "level_%d" % rng.randi_range(0, 1), "category": ["prop", "character"][rng.randi_range(0, 1)],
			"kind": ["box", "ball"][rng.randi_range(0, 1)], "scene": ["", "res://crate.tscn"][rng.randi_range(0, 1)],
			"shape_sig": ["", "s1", "s2"][rng.randi_range(0, 2)], "status": ["present", "present", "gone"][rng.randi_range(0, 2)],
			"pos": [rng.randi_range(-24, 24) * 0.5, rng.randi_range(-2, 2) * 0.5, rng.randi_range(-24, 24) * 0.5]
		}
		if i % 20 == 0: it.pos = null
		if i % 25 == 0: it.members = []
		if i % 10 == 0: it.match_keys = ["path|%d" % i]
		items["same_%d" % i if i % 7 == 0 else "%s_%d" % [prefix, i]] = it
	return items

func test_matching_moved_items() -> void:
	var rng := RandomNumberGenerator.new()
	for s in 5:
		rng.seed = s
		var prev := _random_items(rng, "old")
		var fresh := _random_items(rng, "new")
		var pairs := CleanMap._pair_items(prev, fresh)
		_check(pairs.size() > 100, "moved items are matched (%d)" % pairs.size())
		_check(pairs == _old_pair_items(prev, fresh), "matching gives the same pairs as testing every pair (seed %d)" % s)
	var crate := {"level_id": "a", "category": "prop", "kind": "box"}
	for step in [[-0.01, 2.58, true], [0.0, 2.7, false], [-2.59, 0.0, true], [2.99, 3.01, true]]:
		var paired := CleanMap._pair_items({"old": crate.merged({"pos": [step[0], 0.0, 0.0]})}, {"new": crate.merged({"pos": [step[1], 0.0, 0.0]})})
		_check(paired == ({"new": "old"} if step[2] else {}), "an item moved from %s to %s is %s" % [step[0], step[1], "kept" if step[2] else "new"])
	var row := func(at: Array) -> Dictionary: return crate.merged({"pos": at})
	var tie := CleanMap._pair_items({"p2": row.call([1.0, 0.0, 0.0]), "p1": row.call([-1.0, 0.0, 0.0])}, {"new": row.call([0.0, 0.0, 0.0])})
	_check(tie == {"new": "p1"}, "equally near items are decided by id: %s" % tie)

func test_index_folders(game: String) -> void:
	for rel in ["items/hana/sculpt.py", "items/hana/deep/notes.txt", "items/hana-old/a.py", "items/hana.txt", "items/hanae/b.py", "items/twins/c.py", "art/b/c.txt", "art/a.txt", "artful/d.txt", "zoo.txt"]:
		BoxIO.write_regular_text(game, rel, "x")
	BoxIO.write_regular_text(game, "project.godot", "config_version=5\n")
	BoxIO.write_regular_text(game, "grove.relations.json", JSON.stringify({"items": {
		"hana": {"scene": "res://items/hana/Hana.scn", "files": ["res://items/hana/sculpt.py"]},
		"paint": {"files": ["art/", "res://art/b/", "nothing/"]},
		"twin_a": {"scene": "res://items/twins/A.scn"}, "twin_b": {"scene": "res://items/twins/B.scn"}
	}}))
	var idx := Index.index_project(game)
	_check(idx.items.hana.files == ["items/hana/deep/notes.txt", "items/hana/sculpt.py"], "an item owns every file in its folder, once: %s" % [idx.items.hana.files])
	_check(idx.items.paint.files == ["art/a.txt", "art/b/c.txt"], "a declared folder lists its files: %s" % [idx.items.paint.files])
	_check(idx.items.twin_a.files.is_empty() and idx.items.twin_b.files.is_empty(), "a shared folder belongs to neither item")
	var rels := PackedStringArray(idx.files)
	rels.sort()
	for prefix in ["items/hana/", "items/", "art/", "artful/", "a/", "zzz/", "items/hana/deep/"]:
		var scanned := Array(rels).filter(func(rel): return str(rel).begins_with(prefix))
		_check(Array(Index._paths_under(rels, prefix)) == scanned, "%s finds the files a full scan finds" % prefix)

func _run_godot(game: String, script: String, args: Array = []) -> Dictionary:
	return BoxIO.exec_capture(OS.get_executable_path(), PackedStringArray(["--headless", "--no-header", "--path", game, "--script", script, "--"] + args))

func test_game_check(game: String) -> void:
	BoxIO.write_regular_text(game, "project.godot", "config_version=5\n[application]\nrun/main_scene=\"res://main.tscn\"\n")
	BoxIO.write_regular_text(game, "main.tscn", "[gd_scene format=3]\n[ext_resource type=\"Script\" path=\"res://main.gd\" id=\"1\"]\n[node name=\"Main\" type=\"Node3D\"]\nscript = ExtResource(\"1\")\n")
	BoxIO.write_regular_text(game, "main.gd", """extends Node3D
func add(under: Node, called: String, at: Vector3) -> Node3D:
	var node := Node3D.new()
	node.name = called
	under.add_child(node)
	node.position = at
	return node

func _ready() -> void:
	for side in 2:
		add(add(self, "Row%d" % side, Vector3(100 * side, 0, 0)), "Lamp", Vector3(side + 1, 0, 0))
	var door := add(self, "Door", Vector3(0, 3, 0))
	var library := AnimationLibrary.new()
	library.add_animation("open", Animation.new())
	var player := AnimationPlayer.new()
	player.add_animation_library("", library)
	door.add_child(player)
	for i in 2500: add(self, "Crate_%d" % i, Vector3(i, 0, 0))
""")
	var helper := ProjectSettings.globalize_path("res://addons/grove/sandbox_helpers/check_project.gd")
	var out := game.path_join("check.json")
	var ran := _run_godot(game, helper, ["--out", out])
	_check(ran.ok, "the game check runs: " + str(ran.output).right(2000))
	_check(not "GROVE_CHECK_JSON" in ran.output and "GROVE_CHECK_QUIT" in ran.output, "with a file to write, the item list stays out of the output")
	_check(FileAccess.get_file_as_string(out).length() > FreeMake.VERIFY_OUTPUT_CHARS, "the item list is longer than the output Grove keeps")
	var report := BoxIO.read_plain_json(game, "check.json")
	if not report.ok:
		_check(false, "the item list is whole: " + str(report.error))
		return
	var items: Array = report.data.runtime_items
	_check(report.data.ok and items.filter(func(it): return it.node_name.begins_with("Crate_")).size() == 2500, "every object is listed (%d)" % items.size())
	var named := func(called: String) -> Array: return items.filter(func(it): return it.node_name == called)
	_check(named.call("Crate_2499")[0].pos == [2499.0, 0.0, 0.0], "an object moved after it was added has its last position")
	_check(named.call("Door")[0].pos == [0.0, 3.0, 0.0] and named.call("Door")[0].animations == ["open"], "animations added later are listed")
	# As before the change: the first record follows the last object with that name and type.
	var lamps: Array = named.call("Lamp").map(func(it): return it.pos)
	_check(lamps == [[102.0, 0.0, 0.0], [0.0, 0.0, 0.0]], "objects that share a name and type are listed as before: %s" % [lamps])

func test_view_items(game: String) -> void:
	BoxIO.write_regular_text(game, "project.godot", "config_version=5\n")
	for file in ["view_scene.gd", "live_pick.gd", "script_order.gd"]:
		BoxIO.write_regular_text(game, file, FileAccess.get_file_as_string("res://addons/grove/sandbox_helpers/" + file))
	BoxIO.write_regular_text(game, "probe.gd", """extends "view_scene.gd"
var scans := 0

func _has_skeleton_child(node: Node) -> bool:
	if node.name == "Street": scans += 1
	return super(node)

func add(under: Node, node: Node, called: String) -> Node:
	node.name = called
	under.add_child(node)
	return node

func _process(_dt: float) -> bool:
	var world := add(root, Node.new(), "World")
	var street := add(world, Node3D.new(), "Street")
	for i in 300: add(street, Node3D.new(), "Lamp%d" % i)
	add(add(street, Node3D.new(), "Cart"), Node3D.new(), "Wheel")
	add(street, Camera3D.new(), "Lens")
	var hero := add(world, Node3D.new(), "Hero")
	add(hero, Skeleton3D.new(), "Bones")
	add(hero, Node3D.new(), "Hat")
	var names := _collect_items(world).map(func(it): return it.name)
	_live_items = [{"id": "lamp"}]
	_runtime_items = [{"name": "spark"}]
	var lists := []
	for ask in [[false, 0], [true, 12], [true, 0], [true, 0], [false, 0], [true, 12]]:
		lists.append(_item_lists(ask[0], ask[1]))
	var out := FileAccess.open("res://out.json", FileAccess.WRITE)
	out.store_string(JSON.stringify({"names": names, "scans": scans, "lists": lists}))
	out.close()
	return true
""")
	var ran := _run_godot(game, "res://probe.gd")
	var report := BoxIO.read_plain_json(game, "out.json")
	if not report.ok:
		_check(false, "the view helper runs: " + str(ran.output).right(2000))
		return
	var expected := ["Cart", "Hero"]
	for i in 300: expected.append("Lamp%d" % i)
	expected.sort()
	var names: Array = report.data.names
	names.sort()
	_check(names == expected, "a group's direct children are items; a figure's parts, cameras and deeper parts are not (%d names)" % names.size())
	_check(report.data.scans <= 2, "a group's children are not scanned again for each child (%d scans)" % report.data.scans)
	var none := {"items_same": false, "items": [], "runtime_items": []}
	var full := {"items_same": false, "items": [{"id": "lamp"}], "runtime_items": [{"name": "spark"}]}
	var same := {"items_same": true, "items": [], "runtime_items": []}
	_check(report.data.lists == [none, full, full, same, none, full], "the item lists are sent at the first camera stop and with every flight: %s" % [report.data.lists])

func _frame(lv: LiveView, home: String, seq: int, picture: Image, lists: Dictionary) -> void:
	var raw := PackedByteArray()
	raw.resize(LiveView.RAW_HEADER_BYTES)
	raw.encode_u32(0, LiveView.RAW_MAGIC)
	raw.encode_u32(4, seq)
	raw.encode_u32(8, picture.get_width())
	raw.encode_u32(12, picture.get_height())
	raw.append_array(picture.get_data())
	BoxIO.write_host_file_safe(home.path_join("slot_0.raw"), raw)
	BoxIO.write_host_file_safe(home.path_join("slot_0.gbytes"), var_to_bytes({"has_items": true}.merged(lists)))
	lv._handle_frame_event({"seq": seq, "slot": 0, "has_items": true, "flight_step": 0, "flight_total": 0})

func test_view_lists_and_picture(dir: String) -> void:
	var home := dir.path_join("home")
	var picture := Image.create(128, 72, false, Image.FORMAT_RGB8)
	picture.fill(Color.ORANGE)
	var items := [{"id": "lamp", "path": "Street/Lamp"}, {"id": "cart", "path": "Street/Cart"}]
	var made := [{"name": "Spark", "creator": "res://main.gd:4"}]
	var lv := LiveView.new()
	lv._proc = {"home_dir": home}
	var shown := []
	lv.frame_ready.connect(func(info): shown.append(info))
	_frame(lv, home, 1, picture, {"items_same": false, "items": items, "runtime_items": made})
	_frame(lv, home, 2, picture, {"items_same": true, "items": [], "runtime_items": []})
	_check(shown.size() == 2 and shown[0].items == items and shown[1].items == items and lv.last_items == items, "a frame marked same keeps the item list")
	_check(shown.size() == 2 and shown[1].meta.items == items and shown[1].meta.runtime_items == made, "Watch and the board still find both lists in the frame's details")
	_frame(lv, home, 3, picture, {"items_same": false, "items": [], "runtime_items": []})
	_check(lv.last_items.is_empty() and lv.last_runtime_items.is_empty(), "a new world without items replaces both lists")

	var jpg := lv.ensure_crisp_jpg()
	var header := BoxIO.probe_image_header(jpg, "jpg")
	_check(header.ok and header.width == 128 and header.height == 72, "the still picture is a JPEG of the same size")
	lv._proc = {}
	var page := GamesPage.new()
	var proj := dir.path_join("proj")
	page.save_picture(proj, jpg)
	var saved := BoxIO.read_verified_image(proj, GamesPage.PICTURE)
	_check(saved.ok and page._picture(proj) != null, "the Games page keeps and shows the JPEG still")
	if saved.ok:
		var c: Color = saved.image.get_pixel(64, 36)
		_check(absf(c.r - 1.0) < 0.05 and absf(c.g - 0.647) < 0.05 and c.b < 0.05, "the still keeps its colours (%s)" % c)
	var old_game := dir.path_join("old_game")
	BoxIO.write_regular_bytes(old_game, "views/latest/view.png", picture.save_png_to_buffer())
	_check(page._picture(old_game) != null, "a PNG still saved by an older Grove is shown")
	page.free()

func test_map_copy_removed(copy: String) -> void:
	for refreshing in [false, true]:
		DirAccess.make_dir_recursive_absolute(copy)
		_check(BoxIO.write_regular_text(copy, "snap_1/project.godot", "x").ok, "the item list's copy is written")
		var board := FreeBoard.new()
		board._clean_map = CleanMap.new()
		board._clean_map._work_root = copy
		board._clean_map._running = refreshing
		board.free()
		_check(not DirAccess.dir_exists_absolute(copy), "quitting removes the item list's copy of the game (refreshing: %s)" % refreshing)

func test_pace_while_working() -> void:
	var before := OS.low_processor_usage_mode_sleep_usec
	var board := FreeBoard.new()
	OS.low_processor_usage_mode_sleep_usec = 100000
	board._keep_pace(false)
	_check(OS.low_processor_usage_mode_sleep_usec == 100000, "an idle board leaves the editor's sleep alone")
	board._keep_pace(true)
	board._keep_pace(true)
	_check(OS.low_processor_usage_mode_sleep_usec == FreeBoard.WORK_SLEEP_USEC, "work behind another window keeps the normal pace")
	board._keep_pace(false)
	_check(OS.low_processor_usage_mode_sleep_usec == 100000, "the editor's sleep returns after the work")
	board._keep_pace(true)
	OS.low_processor_usage_mode_sleep_usec = 5000 # the editor does this when its window comes to the front
	board.notification(Node.NOTIFICATION_APPLICATION_FOCUS_IN)
	board._keep_pace(false)
	_check(OS.low_processor_usage_mode_sleep_usec == 5000, "work that ends in front does not bring the slow pace back")
	board.free()
	OS.low_processor_usage_mode_sleep_usec = before
