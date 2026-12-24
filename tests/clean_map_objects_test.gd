extends "res://tests/clean_map_test.gd"

func _run_group(host: Node, tmp: String) -> void:
	await test_kinds_and_batches(host, tmp)
	await test_unnamed_things_and_holders(host, tmp)
	await test_a_new_holder_is_never_an_old_one(host, tmp)
	await test_numbered_things_keep_their_renames(host, tmp)
	await test_a_holder_keeps_its_rename_with_or_without_a_script(host, tmp)
	await test_unnamed_copies_keep_their_renames_in_place(host, tmp)
	await test_a_click_selects_the_whole_thing(tmp)
	await test_clicks_work_right_after_a_watched_build(tmp)
	await test_things_on_a_floor_stay_apart(host, tmp)
	await test_named_batches(host, tmp)
	await test_a_batch_name_needs_one_level(host, tmp)
	await test_unclaimed_pieces_keep_their_owner(host, tmp)
	await test_a_copy_of_a_merged_piece_can_be_named(host, tmp)
	await test_surface_colours_make_kinds(host, tmp)
	await test_a_shared_actor_is_clicked_in_every_area(tmp)
	await test_a_bare_verb_is_no_name(host, tmp)
	await test_the_editor_stays_smooth_while_names_are_pending(tmp)

func test_unnamed_things_and_holders(host: Node, tmp: String) -> void:
	var project := tmp.path_join("camp")
	FreeMake.init_project(project)
	var game := project.path_join("game")
	_write_text(game.path_join("project.godot"), "config_version=5\n[application]\nconfig/name=\"Camp\"\nrun/main_scene=\"res://main.tscn\"\n")
	_write_text(game.path_join("main.tscn"), """[gd_scene format=3]
[ext_resource type="Script" path="res://main.gd" id="1"]
[sub_resource type="BoxMesh" id="2"]
size = Vector3(3, 1, 3)
[node name="Camp" type="Node3D"]
script=ExtResource("1")
[node name="StaticBody3D" type="StaticBody3D" parent="."]
transform = Transform3D(1,0,0, 0,1,0, 0,0,1, 0,0,-30)
[node name="MeshInstance3D" type="MeshInstance3D" parent="StaticBody3D"]
mesh = SubResource("2")
[node name="CharacterBody3D" type="CharacterBody3D" parent="."]
transform = Transform3D(1,0,0, 0,1,0, 0,0,1, 10,0,-30)
[node name="Body" type="MeshInstance3D" parent="CharacterBody3D"]
mesh = SubResource("2")
""")
	_write_text(game.path_join("coin.gd"), "extends Area3D\n")
	_write_text(game.path_join("main.gd"), """extends Node3D
func _ready():
	_group("Campfire", [Vector3(20, 0, 0), Vector3(20.9, 0, 0), Vector3(21.8, 0.5, 0), Vector3(23, 0.5, 0)])
	_group("Props", [Vector3(0, 0, 0), Vector3(2, 0, 0), Vector3(0, 0, 2)])
	var stock := _group("Stock", [Vector3(0, 0, 40)])
	_piece(stock, Vector3(9, 0, 40), Vector3(1, 3, 1))
	var room := _group("Room", [])
	_piece(room, Vector3(0, -0.1, 60), Vector3(10, 0.2, 10))
	_piece(room, Vector3(10, -0.1, 60), Vector3(10, 0.2, 10))
	for x in [-5.1, 15.1]: _piece(room, Vector3(x, 1.5, 60), Vector3(0.2, 3, 10))
	for x in [-3, 3]: _piece(room, Vector3(x, 0.5, 60), Vector3.ONE)
	_group("Walls", [Vector3(0, 0, 100), Vector3(3, 0, 100)])
	_group("Platforms", [Vector3(0, 0, 110), Vector3(3, 0, 110)])
	for title in ["城", "塔"]: _group(title, [Vector3(0, 0, 120), Vector3(3, 0, 120)])
	var table := _group("Table", [Vector3(-0.5, 0, 130), Vector3(1.5, 0, 130)])
	_piece(table, Vector3(0, 1, 130), Vector3(3, 0.1, 1))
	table.get_child(2).name = "Top"
	table.add_child(OmniLight3D.new())
	_piece(table, Vector3(0, 0, 130), Vector3.ONE)
	var shelf := Node3D.new()
	shelf.name = "Shelf"
	add_child(shelf)
	for x in [0, 2]:
		var box := Node3D.new()
		shelf.add_child(box)
		_piece(box, Vector3(x, 0, 80), Vector3.ONE)
	for z in [-10, -14]:
		var wall := StaticBody3D.new()
		add_child(wall)
		wall.position.z = z
		_piece(wall, Vector3.ZERO, Vector3(4, 2, 0.3))
	var coin := Area3D.new()
	coin.set_script(load("res://coin.gd"))
	add_child(coin)
	_piece(coin, Vector3(30, 0, 30), Vector3(0.2, 0.2, 0.1))
	var post := CSGBox3D.new()
	post.position = Vector3(-30, 0, 0)
	add_child(post)
func _group(title: String, spots: Array) -> Node3D:
	var group := Node3D.new()
	group.name = title
	add_child(group)
	for spot in spots: _piece(group, spot, Vector3.ONE)
	return group
func _piece(parent: Node3D, spot: Vector3, size: Vector3):
	var piece := MeshInstance3D.new()
	piece.mesh = BoxMesh.new()
	piece.mesh.size = size
	piece.position = spot
	parent.add_child(piece)
""")
	var result := await CleanMap.build_clean_map(host, project)
	var props: Array = result.map.items.values().filter(func(it): return it.category in ["prop", "character"])
	var engine := RegEx.create_from_string("@|[23] ?D\\b")
	_check(result.map.items.values().all(func(it): return engine.search(it.name) == null), "No engine name is listed (got %s)" % str(result.map.items.values().map(func(it): return it.name)))
	var items: Dictionary = result.map.items
	var rows := func(start: String) -> Array:
		var out: Array = props.filter(func(it): return it.name.begins_with(start) and not it.has("kind_id") and not it.has("holder_id")).map(func(it): return [it.name, it.get("members", []).map(func(id): return [items[id].name, items[id].get("members", []).size()])])
		for row in out: row[1].sort()
		return out
	_check(rows.call("Campfire") == [["Campfire", [["Campfire", 4]]]], "The holder is a row around its pieces, which carry its name (got %s)" % str(rows.call("Campfire")))
	_check(rows.call("Props") == [["Props", [["Props", 3]]]], "Pieces fold under their holder's name (got %s)" % str(rows.call("Props")))
	_check(rows.call("Stock") == [["Stock", [["Stock 1", 0], ["Stock 2", 0]]]], "Different pieces are numbered under their holder's name (got %s)" % str(rows.call("Stock")))
	_check(rows.call("Room") == [["Room", [["Room 1", 2], ["Room 2", 2], ["Room 3", 2]]]], "Slabs, walls beyond their edge and crates stay separate (got %s)" % str(rows.call("Room")))
	_check(rows.call("Shelf") == [["Shelf", [["Shelf", 2]]]], "Pieces inside unnamed nodes follow the same rule (got %s)" % str(rows.call("Shelf")))
	_check(rows.call("Table") == [["Table", [["Table", 3], ["Top", 0]]]], "Unnamed pieces beside a named one and a light are listed too (got %s)" % str(rows.call("Table")))
	_check(rows.call("城") == [["城", [["城", 2]]]] and rows.call("塔") == [["塔", [["塔", 2]]]], "Holders with other scripts stay apart")
	var holders := {}
	for it in props:
		if it.kind == "holder": holders[it.name] = it
	var picks := CleanMap.level_pick_targets(result.map, result.map.levels[0].id)
	_check(holders.size() == 10 and not picks.any(func(t): return holders.values().any(func(it): return it.id == t.id)), "A click never returns a holder")
	for i in 7: _check(picks.any(func(t): return "Room/@MeshInstance3D#%d" % i in t.nodes) == (i < 6), "Each room piece has its own click target (%d)" % i)
	var chat := CleanMap.item_chat_context(result.map, holders.Room.id)
	_check(chat.nodes == ["Room"] and chat.members.size() == 3 and "main.gd" in chat.files, "The whole holder can be taken into chat")
	_check(rows.call("Coin") == [["Coin", []]], "An unnamed scripted node is named after its script")
	var walls: Array = props.filter(func(it): return it.has("members") and it.nodes.any(func(n): return n.begins_with("@StaticBody3D")))
	_check(walls.size() == 1 and walls[0].unclear and walls[0].members.size() == 2 and walls[0].name.begins_with("Unnamed kind "), "Unnamed bodies fold into one unnamed kind")
	if walls.size() != 1: return
	var asked := {}
	var named := await CleanMap.build_clean_map(host, project, "", {"ask_fn": func(_sys, prompt, images):
		var sent: Array = JSON.parse_string(prompt.get_slice("Pass-1 items: ", 1).get_slice("\nCode:", 0))
		var names := {}
		for row in sent:
			if row.unclear: asked[row.id] = row; names[row.id] = "%s Block" % row.name
		names[walls[0].id] = "Garden Wall"
		_check(images.size() == 1, "Unnamed kinds are sent as one picture sheet")
		return {"raw": JSON.stringify({"names": names})}
	})
	_check(asked.has(walls[0].id) and asked[walls[0].id].has("picture"), "Unnamed bodies reach the naming question with a picture")
	var unnamed: Array = named.map.items.values().filter(func(it): return it.unclear)
	_check(unnamed.is_empty(), "One question names every unnamed kind (left %s)" % str(unnamed.map(func(it): return it.id)))
	_check(not holders.values().any(func(it): return asked.has(it.id)), "The game's own holder names are not up for naming")
	for title in ["Walls", "Platforms", "Campfire", "城", "塔"]:
		var kind: Dictionary = named.map.items[holders[title].members[0]]
		_check(named.map.items[holders[title].id].name == title and kind.name == title + " Block" and kind.members.all(func(id): return named.map.items[id].name == title + " Block"), "%s gets its own answer and keeps its row (got %s)" % [title, kind.name])
	var again := await CleanMap.build_clean_map(host, project)
	_check(walls[0].members.all(func(id): return again.map.items[id].name == "Garden Wall") and again.map.items[walls[0].id].name == "Garden Wall", "The model's name for unnamed bodies is accepted and kept")
	_check(again.map.items.keys().size() == result.map.items.size() and result.map.items.keys().all(func(id): return again.map.items.has(id) and again.map.items[id].status == "present"), "Every item keeps its ID")

	CleanMap.apply_user_rename(result.map, holders.Room.id, "Cellar")
	CleanMap.save_map(project, result.map)
	var renamed := await CleanMap.build_clean_map(host, project)
	var inside: Array = renamed.map.items[holders.Room.id].members.map(func(id): return renamed.map.items[id].name)
	inside.sort()
	_check(renamed.map.items[holders.Room.id].name == "Cellar" and inside == ["Cellar 1", "Cellar 2", "Cellar 3"], "Renaming a holder renames what is called after it (got %s)" % str(inside))

	var studio = Studio.new(); root.add_child(studio)
	var board = FreeBoard.new(); root.add_child(board)
	await board.open(studio, project)
	while board._clean_map.is_busy() or board._view_busy: await process_frame
	var crate: String = board._clean_map_data().items[holders.Room.members[0]].members[0]
	board.selected_item = crate
	board._populate_tree()
	var row: TreeItem = board._item_tree.get_selected()
	_check(row != null and row.get_metadata(0) == crate and not row.get_parent().collapsed and row.get_parent().get_parent().get_metadata(0) == holders.Room.id and not row.get_parent().get_parent().collapsed and row.get_parent().get_parent().get_text(0) == "Cellar", "The tree opens the holder and kind around a selected piece")
	board._clean_map.cancel(); board.close_board(); studio.queue_free()
	await process_frame

func test_a_new_holder_is_never_an_old_one(host: Node, tmp: String) -> void:
	var project := tmp.path_join("swap")
	FreeMake.init_project(project)
	var game := project.path_join("game")
	_write_text(game.path_join("project.godot"), "config_version=5\n[application]\nconfig/name=\"Swap\"\nrun/main_scene=\"res://main.tscn\"\n")
	_write_text(game.path_join("main.tscn"), "[gd_scene format=3]\n[ext_resource type=\"Script\" path=\"res://main.gd\" id=\"1\"]\n[node name=\"Swap\" type=\"Node3D\"]\nscript=ExtResource(\"1\")\n")
	_write_text(game.path_join("group.gd"), "extends Node3D\n")
	var build := func(paths: Array) -> Dictionary:
		_write_text(game.path_join("main.gd"), """extends Node3D
func _ready():
	for path in %s:
		var parent: Node3D = self
		for title in path.split("/"):
			var node := parent.get_node_or_null(title)
			if node == null:
				node = Node3D.new()
				node.name = title
				if title in ["Forest", "Thicket"]: node.set_script(load("res://group.gd"))
				parent.add_child(node)
			parent = node
		for x in [0, 4]:
			var piece := MeshInstance3D.new()
			piece.mesh = BoxMesh.new()
			piece.position = Vector3(x, 0, 0)
			parent.add_child(piece)
""" % JSON.stringify(paths))
		return (await CleanMap.build_clean_map(host, project)).map
	var row := func(map: Dictionary, path: String) -> Dictionary:
		var found: Array = map.items.values().filter(func(it): return it.nodes == [path] and it.has("members") and it.status == "present")
		return found[0] if found.size() == 1 else {}
	var old := ["Walls", "城", "Forest", "East/Props"]
	var new := ["Fences", "塔", "Thicket", "West/Props"]
	var first: Dictionary = await build.call(old)
	var ids: Array = old.map(func(path): return row.call(first, path).get("id", ""))
	_check("" not in ids, "Every holder has a row (got %s)" % str(ids))
	if "" in ids: return
	for i in 4: CleanMap.apply_user_rename(first, ids[i], "Mine %d" % i)
	CleanMap.save_map(project, first)
	var swapped: Dictionary = await build.call(new)
	for i in 4:
		var now: Dictionary = row.call(swapped, new[i])
		var gone: Dictionary = swapped.items[ids[i]]
		_check(not now.is_empty() and now.id != ids[i] and now.name == new[i].get_file() and now.members.all(func(id): return not swapped.items[id].name.begins_with("Mine")), "%s is a new row with its own name (got %s)" % [new[i], str([now.get("id"), now.get("name")])])
		_check(gone.status == "gone" and gone.name == "Mine %d" % i, "%s is kept as gone with its rename" % old[i])
	var back: Dictionary = await build.call(old)
	_check(range(4).all(func(i): return row.call(back, old[i]).get("id") == ids[i] and back.items[ids[i]].name == "Mine %d" % i), "A returning holder gets its ID and rename back")

func test_numbered_things_keep_their_renames(host: Node, tmp: String) -> void:
	for case in ["Crate", "Tower"]:
		var project := tmp.path_join("numbered_" + case)
		FreeMake.init_project(project)
		var game := project.path_join("game")
		_write_text(game.path_join("project.godot"), "config_version=5\n[application]\nconfig/name=\"Yard\"\nrun/main_scene=\"res://main.tscn\"\n")
		_write_text(game.path_join("main.tscn"), "[gd_scene format=3]\n[ext_resource type=\"Script\" path=\"res://main.gd\" id=\"1\"]\n[node name=\"Yard\" type=\"Node3D\"]\nscript=ExtResource(\"1\")\n")
		_write_text(game.path_join("tower.gd"), "extends Node3D\n")
		var build := func(numbers: Array) -> Dictionary:
			_write_text(game.path_join("main.gd"), """extends Node3D
func _ready():
	for i in %s:
		if "%s" == "Crate":
			_piece(self, Vector3(i * 5, 0, 0)).name = "Crate%%d" %% i
			continue
		var tower := Node3D.new()
		tower.set_script(load("res://tower.gd"))
		tower.name = "Tower%%d" %% i
		add_child(tower)
		for y in [0, 4]: _piece(tower, Vector3(i * 5, y, 0))
func _piece(parent: Node3D, spot: Vector3) -> MeshInstance3D:
	var piece := MeshInstance3D.new()
	piece.mesh = BoxMesh.new()
	piece.position = spot
	parent.add_child(piece)
	return piece
""" % [JSON.stringify(numbers), case])
			return (await CleanMap.build_clean_map(host, project)).map
		var thing := func(map: Dictionary, number: int) -> Dictionary:
			var found: Array = map.items.values().filter(func(it): return it.nodes == [case + str(number)] and it.status == "present")
			return found[0] if found.size() == 1 else {}
		for kept in [1, 2]:
			CleanMap.save_map(project, CleanMap.empty_map("", ""))
			var pair: Dictionary = await build.call([1, 2])
			var id: String = thing.call(pair, kept).get("id", "")
			_check(pair.items.values().any(func(it): return it.nodes == [case + "1", case + "2"] and it.members.has(id)), "%s1 and %s2 share a row" % [case, case])
			if id.is_empty(): continue
			CleanMap.apply_user_rename(pair, id, "Treasure")
			CleanMap.save_map(project, pair)
			var alone: Dictionary = await build.call([kept])
			var left: Dictionary = thing.call(alone, kept)
			_check(left.get("id") == id and left.get("name") == "Treasure", "%s%d keeps its ID and rename when the other one goes (got %s)" % [case, kept, str([left.get("id"), left.get("name")])])
			var grown: Dictionary = await build.call([1, 2, 3])
			var names := {}
			for i in [1, 2, 3]: names[i] = thing.call(grown, i).get("name")
			_check(thing.call(grown, kept).get("id") == id and names[kept] == "Treasure" and names.values().count("Treasure") == 1, "Only %s%d is renamed when more arrive (got %s)" % [case, kept, str(names)])
			_check(grown.items.values().filter(func(it): return it.nodes == [case + "1", case + "2", case + "3"] and it.status == "present").map(func(it): return it.name) == [case], "The rename does not reach the row")
		CleanMap.save_map(project, CleanMap.empty_map("", ""))
		var single: Dictionary = await build.call([1])
		var one: String = thing.call(single, 1).get("id", "")
		CleanMap.apply_user_rename(single, one, "Treasure")
		CleanMap.save_map(project, single)
		var two: Dictionary = await build.call([1, 2])
		_check(thing.call(two, 1).get("id") == one and thing.call(two, 1).get("name") == "Treasure" and thing.call(two, 2).get("name") == case + "2", "A second %s does not take the first one's rename (got %s)" % [case, str([thing.call(two, 1).get("name"), thing.call(two, 2).get("name")])])

func test_a_holder_keeps_its_rename_with_or_without_a_script(host: Node, tmp: String) -> void:
	var project := tmp.path_join("scripted")
	FreeMake.init_project(project)
	var game := project.path_join("game")
	_write_text(game.path_join("project.godot"), "config_version=5\n[application]\nconfig/name=\"Fort\"\nrun/main_scene=\"res://main.tscn\"\n")
	_write_text(game.path_join("main.tscn"), "[gd_scene format=3]\n[ext_resource type=\"Script\" path=\"res://main.gd\" id=\"1\"]\n[node name=\"Fort\" type=\"Node3D\"]\nscript=ExtResource(\"1\")\n")
	_write_text(game.path_join("walls.gd"), "extends Node3D\n")
	var build := func(scripted: bool) -> Dictionary:
		_write_text(game.path_join("main.gd"), """extends Node3D
func _ready():
	var walls := Node3D.new()
	walls.name = "Walls"
	if %s: walls.set_script(load("res://walls.gd"))
	add_child(walls)
	for x in [0, 4]:
		var piece := MeshInstance3D.new()
		piece.mesh = BoxMesh.new()
		piece.position = Vector3(x, 0, 0)
		walls.add_child(piece)
""" % str(scripted))
		return (await CleanMap.build_clean_map(host, project)).map
	var walls := func(map: Dictionary) -> Array:
		return map.items.values().filter(func(it): return it.nodes == ["Walls"] and it.status == "present")
	for before in [false, true]:
		CleanMap.save_map(project, CleanMap.empty_map("", ""))
		var map: Dictionary = await build.call(before)
		var rows: Array = walls.call(map)
		_check(rows.size() == 1, "The holder is listed once (scripted %s)" % before)
		if rows.size() != 1: continue
		var id: String = rows[0].id
		CleanMap.apply_user_rename(map, id, "Castle wall")
		CleanMap.save_map(project, map)
		for scripted in [not before, before]:
			map = await build.call(scripted)
			rows = walls.call(map)
			_check(rows.size() == 1 and rows[0].id == id and rows[0].name == "Castle wall", "A holder keeps its ID and rename (scripted %s to %s, got %s)" % [before, scripted, str(rows.map(func(it): return [it.id, it.name]))])
			_check(rows.size() == 1 and rows[0].members.all(func(member): return map.items[member].name == "Castle wall") and not map.items.values().any(func(it): return it.status == "gone" and it.category == "prop"), "Its pieces keep following it and nothing is gone")

func test_unnamed_copies_keep_their_renames_in_place(host: Node, tmp: String) -> void:
	for case in ["scene", "script", "body", "actor"]:
		var project := tmp.path_join("coins_" + case)
		FreeMake.init_project(project)
		var game := project.path_join("game")
		_write_text(game.path_join("project.godot"), "config_version=5\n[application]\nconfig/name=\"Vault\"\nrun/main_scene=\"res://main.tscn\"\n")
		_write_text(game.path_join("main.tscn"), "[gd_scene format=3]\n[ext_resource type=\"Script\" path=\"res://main.gd\" id=\"1\"]\n[node name=\"Vault\" type=\"Node3D\"]\nscript=ExtResource(\"1\")\n")
		_write_text(game.path_join("coin.gd"), "extends Area3D\n")
		_write_text(game.path_join("coin.tscn"), """[gd_scene format=3]
[sub_resource type="BoxMesh" id="1"]
[node name="Coin" type="%s"]
[node name="Disc" type="MeshInstance3D" parent="."]
mesh = SubResource("1")
""" % ("CharacterBody3D" if case == "actor" else "Area3D"))
		var build := func(spots: Array) -> Dictionary:
			_write_text(game.path_join("main.gd"), """extends Node3D
func _ready():
	for x in %s:
		var coin: Node3D
		if "%s" in ["scene", "actor"]: coin = load("res://coin.tscn").instantiate()
		else:
			coin = Area3D.new() if "%s" == "script" else StaticBody3D.new()
			if "%s" == "script": coin.set_script(load("res://coin.gd"))
			var disc := MeshInstance3D.new()
			disc.mesh = BoxMesh.new()
			coin.add_child(disc)
		coin.position = Vector3(x, 0, 0)
		add_child(coin)
""" % [JSON.stringify(spots), case, case, case])
			return (await CleanMap.build_clean_map(host, project)).map
		var at := func(map: Dictionary, x: int) -> Dictionary:
			var found: Array = map.items.values().filter(func(it): return it.status == "present" and it.nodes.size() == 1 and it.category in ["prop", "character"] and not it.has("members") and it.pos is Array and is_equal_approx(it.pos[0], x))
			return found[0] if found.size() == 1 else {}
		for renamed in [2, 4]:
			CleanMap.save_map(project, CleanMap.empty_map("", ""))
			var map: Dictionary = await build.call([0, 2, 4])
			var ids := {}
			for x in [0, 2, 4]: ids[x] = at.call(map, x).get("id", "")
			_check("" not in ids.values(), "Three unnamed copies are listed (%s, got %s)" % [case, str(ids)])
			if "" in ids.values(): continue
			CleanMap.apply_user_rename(map, ids[renamed], "Golden coin")
			CleanMap.save_map(project, map)
			for spots in [[2, 4], [-2, 2, 4], [renamed], [-2, 0, 2, 4]]:
				map = await build.call(spots)
				var golden: Array = spots.filter(func(x): return at.call(map, x).get("name") == "Golden coin")
				_check(golden == [renamed], "Only the renamed copy keeps the rename (%s, %d in %s, got %s)" % [case, renamed, str(spots), str(golden)])
				_check([2, 4].all(func(x): return x not in spots or at.call(map, x).get("id") == ids[x]), "Copies that stay keep their IDs (%s, %d in %s)" % [case, renamed, str(spots)])

func test_kinds_and_batches(host: Node, tmp: String) -> void:
	var project := tmp.path_join("patrol")
	FreeMake.init_project(project)
	var game := project.path_join("game")
	_write_text(game.path_join("project.godot"), "config_version=5\n[application]\nconfig/name=\"Patrol\"\nrun/main_scene=\"res://main.tscn\"\n")
	_write_text(game.path_join("main.tscn"), "[gd_scene format=3]\n[ext_resource type=\"Script\" path=\"res://main.gd\" id=\"1\"]\n[node name=\"Patrol\" type=\"Node3D\"]\nscript=ExtResource(\"1\")\n")
	_write_text(game.path_join("main.gd"), """extends Node3D
var team := Node3D.new()
func _ready():
	add_child(team)
	for i in 3:
		var guard := CharacterBody3D.new()
		team.add_child(guard)
		guard.position.x = 3.0 * (i - 1)
		var body := MeshInstance3D.new()
		body.name = "Body"
		body.mesh = CapsuleMesh.new()
		guard.add_child(body)
	var mesh := BoxMesh.new()
	for x in [0, 1]:
		var tile := MeshInstance3D.new()
		tile.mesh = mesh
		tile.position = Vector3(x, 0, 5)
		add_child(tile)
	var batch := MultiMeshInstance3D.new()
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mesh
	mm.instance_count = 3
	mm.visible_instance_count = 2
	for i in 3: mm.set_instance_transform(i, Transform3D(Basis(), Vector3(3 - i, 0, 5)))
	batch.multimesh = mm
	add_child(batch)
func _process(dt):
	for guard in team.get_children(): guard.position.z += dt
""")
	var asked := []
	var answer := func(_sys, prompt, images):
		var rows: Array = JSON.parse_string(prompt.get_slice("Pass-1 items: ", 1).get_slice("\nCode:", 0))
		var kinds := rows.filter(func(row): return row.has("picture"))
		asked.append(kinds.size())
		_check(images.size() == 1 and kinds.size() == 1, "One representative for four touching tiles, including the two visible copies")
		if images.is_empty() or kinds.is_empty(): return {"raw": "{}"}
		var image := Image.new()
		_check(image.load_png_from_buffer(Marshalls.base64_to_raw(images[0].data)) == OK and image.get_pixel(48, 48) != image.get_pixel(2, 2), "The representative contains the tile")
		return {"raw": JSON.stringify({"names": {kinds[0].id: "Paving tile"}})}
	var result := await CleanMap.build_clean_map(host, project, "", {"ask_fn": answer})
	var map: Dictionary = result.map
	var fresh := map.duplicate(true)
	var kinds: Array = map.items.values().filter(func(it): return it.has("members"))
	_check(asked == [1] and kinds.size() == 1 and kinds[0].members.size() == 4, "Unbatched and batched shapes fold together without joining along the edge")
	if kinds.is_empty(): return
	var kind: Dictionary = kinds[0]
	var targets := CleanMap.level_pick_targets(map, map.levels[0].id)
	for i in 3:
		var path := "@Node3D#0/@CharacterBody3D#%d" % i
		var actors := targets.filter(func(t): return path in t.nodes)
		_check(actors.size() == 1 and actors[0].category == "character" and actors[0].pos[0] == 3 * (i - 1), "A walking guard resolves by sibling order at " + path)
		_check(targets.any(func(t): return path + "/Body" in t.nodes and t.get("parent_id") == actors[0].id), "The guard owns its body")
	var all := CleanMap.item_chat_context(map, kind.id)
	_check(all.nodes.size() == 2 and all.copies["@MultiMeshInstance3D#0"].size() == 2 and all.members.size() == 4, "The kind carries all four targets into chat")
	var picked := ""
	for id in kind.members:
		var one := CleanMap.item_chat_context(map, id)
		_check(one.name == "Paving tile" and one.members.is_empty() and one.nodes.size() + one.copies.size() == 1, "The model name reaches each individual target")
		if one.pos[0] == 3:
			_check(one.copies["@MultiMeshInstance3D#0"] == [0], "The rightmost tile is the first batch index")
			picked = id
	CleanMap.apply_user_rename(map, picked, "Trapdoor")
	CleanMap.apply_user_rename(map, kind.id, "Panels")
	var refreshed := CleanMap.reconcile(map, fresh)
	_check(refreshed.items[picked].name == "Trapdoor" and refreshed.items[kind.id].name == "Panels", "Member and kind have separate durable names")
	_check(kind.members.all(func(id): return id == picked or refreshed.items[id].name == "Panels"), "A kind rename leaves individual renames alone")

func _outline(board, id: String) -> Array:
	board._live_view.set_highlight(id)
	var result: Array = await board._live_view.selection_ready
	_check(result[1].size() == 4, "The live view outlines %s" % id)
	return result[1]

func _center(box: Array) -> Vector2:
	return Vector2(box[0] + box[2] * 0.5, box[1] + box[3] * 0.5) if box.size() == 4 else Vector2.ZERO

func _click(board, point: Vector2) -> void:
	board.pick_view_pixel(point)
	await board._live_view.selection_ready

func test_a_click_selects_the_whole_thing(tmp: String) -> void:
	var project := tmp.path_join("harbor_clicks")
	FreeMake.init_project(project)
	var game := project.path_join("game")
	_write_text(game.path_join("project.godot"), "config_version=5\n[application]\nconfig/name=\"Harbor\"\nrun/main_scene=\"res://main.tscn\"\n")
	_write_text(game.path_join("stall.gd"), "extends Node3D\n")
	_write_text(game.path_join("main.tscn"), "[gd_scene format=3]\n[ext_resource type=\"Script\" path=\"res://main.gd\" id=\"1\"]\n[node name=\"Harbor\" type=\"Node3D\"]\nscript=ExtResource(\"1\")\n")
	_write_text(game.path_join("main.gd"), """extends Node3D
func _ready():
	var captain := CharacterBody3D.new()
	captain.name = "Captain"
	add_child(captain)
	_piece(captain, "Legs", Vector3(0, 0.4, 0), Vector3(0.5, 0.8, 0.4))
	_piece(captain, "Spine2", Vector3(0, 1.2, 0), Vector3(0.6, 0.8, 0.4))
	_piece(captain, "Head", Vector3(0, 1.8, 0), Vector3(0.4, 0.4, 0.4))
	var stall := Node3D.new()
	stall.name = "FishStall"
	stall.set_script(load("res://stall.gd"))
	stall.position.x = 4
	add_child(stall)
	_piece(stall, "Counter", Vector3(0, 0.5, 0), Vector3(2, 1, 1))
	_piece(stall, "Canopy", Vector3(0, 2, 0), Vector3(2.4, 0.2, 1.4))
	for x in [-3, -5, -7]: _piece(self, "", Vector3(x, 0.5, 0), Vector3.ONE)
	for x in [-4, -6]:
		var bin := StaticBody3D.new()
		bin.position = Vector3(x, 0, 3)
		add_child(bin)
		_piece(bin, "Can", Vector3(0, 0.4, 0), Vector3(0.6, 0.8, 0.6))
		_piece(bin, "Lid", Vector3(0, 0.9, 0), Vector3(0.8, 0.2, 0.8))
	var fire := Node3D.new()
	fire.name = "Campfire"
	add_child(fire)
	for x in [-1, 1]: _piece(fire, "", Vector3(x, 0.1, 5), Vector3(0.5, 0.2, 0.5))
	_piece(fire, "", Vector3(3, 0.3, 5), Vector3(0.6, 0.6, 0.6))
	var grate := Node3D.new()
	grate.name = "Grate"
	fire.add_child(grate)
	_piece(grate, "", Vector3(5, 0.2, 5), Vector3(0.7, 0.4, 0.7))
	_piece(grate, "", Vector3(6.5, 0.4, 5), Vector3(0.3, 0.8, 0.3))
func _piece(parent: Node3D, title: String, spot: Vector3, size: Vector3):
	var piece := MeshInstance3D.new()
	if title: piece.name = title
	piece.mesh = BoxMesh.new()
	piece.mesh.size = size
	piece.position = spot
	parent.add_child(piece)
""")
	var studio = Studio.new(); root.add_child(studio)
	var board = FreeBoard.new(); root.add_child(board)
	await board.open(studio, project)
	while board._clean_map.is_busy() or board._view_busy: await process_frame
	var items: Dictionary = board._clean_map_data().items
	var shown: Dictionary = await board.select_level_by_id(str(board._clean_map_data().levels[0].id))
	_check(shown.ok, "The harbor renders (%s)" % str(board.last_view.get("error", "")))
	var rows: Array = items.values().filter(func(it): return it.has("members"))
	var names: Array = rows.filter(func(it): return it.kind == "holder").map(func(it): return it.name)
	names.sort()
	_check(rows.size() == 5 and names == ["Campfire", "Grate"], "Three kinds and two holders are listed (got %d rows, holders %s)" % [rows.size(), names])
	for kind in rows:
		var all := Rect2()
		var leaves: Array = kind.members.duplicate()
		while leaves.any(func(id): return items[id].has("members")):
			var inner := []
			for id in leaves: inner.append_array(items[id].get("members", [id]))
			leaves = inner
		_check(kind.name != "Campfire" or leaves.size() == 5, "The campfire holds its logs, its pot and its grate (got %d)" % leaves.size())
		for id in leaves:
			var box := await _outline(board, id)
			var one := Rect2(box[0], box[1], box[2], box[3]) if box.size() == 4 else Rect2()
			all = one if all.size == Vector2.ZERO else all.merge(one)
		board.selected_item = kind.id
		var shown_box := await _outline(board, kind.id)
		_check(shown_box == [int(all.position.x), int(all.position.y), int(all.size.x), int(all.size.y)] and board._watch_overlay.highlight_rect == shown_box, "Selecting %s outlines all its members (got %s, wanted %s)" % [kind.name, shown_box, all])
	board.selected_item = ""
	var clicked := {}
	var crates := 0
	var bins := 0
	for target in CleanMap.level_pick_targets(board._clean_map_data(), board._selected_level().id):
		var item: Dictionary = items[target.id]
		if not item.has("parent_id") and not item.has("kind_id"): continue
		var point := _center(await _outline(board, item.id))
		if item.has("kind_id"):
			if item.nodes[0].begins_with("@StaticBody3D"): continue
			crates += 1
			await _click(board, point)
			_check(board.selected_item == item.id, "A click on one crate selects that crate (got %s)" % board.selected_item)
			continue
		var owner_box := await _outline(board, item.parent_id)
		await _click(board, point)
		if items[item.parent_id].has("kind_id"): bins += 1
		else: clicked[item.name] = items.get(board.selected_item, {}).get("name")
		_check(board.selected_item == item.parent_id and board._watch_overlay.highlight_rect == owner_box, "A click on %s selects and outlines its owner (got %s)" % [item.name, board.selected_item])
		await _click(board, point)
		_check(board.selected_item == item.id, "A second click on %s selects the part (got %s)" % [item.name, board.selected_item])
	_check(crates == 5 and bins == 4 and clicked == {"Legs": "Captain", "Spine 2": "Captain", "Head": "Captain", "Counter": "Fish Stall", "Canopy": "Fish Stall"}, "Every part was clicked (got %d crates, %d bin parts, %s)" % [crates, bins, clicked])
	board.close_board(); studio.queue_free()
	await process_frame

func test_clicks_work_right_after_a_watched_build(tmp: String) -> void:
	var files := {
		"project.godot": "config_version=5\n[application]\nconfig/name=\"Harbor\"\nrun/main_scene=\"res://main.tscn\"\n[rendering]\nrenderer/rendering_method=\"gl_compatibility\"\n",
		"main.tscn": "[gd_scene format=3]\n[ext_resource type=\"Script\" path=\"res://main.gd\" id=\"1\"]\n[node name=\"Harbor\" type=\"Node3D\"]\nscript=ExtResource(\"1\")\n",
		"main.gd": """extends Node3D
func _ready():
	_piece(self, Vector3(-6, 1, 0), Vector3(3, 2, 3), Color.WHITE)
	_piece(self, Vector3(-6, 2.4, 0), Vector3(3.4, 0.8, 3.4), Color.RED)
	var captain := CharacterBody3D.new()
	captain.name = "Captain"
	add_child(captain)
	_piece(captain, Vector3(0, 0.4, 0), Vector3(0.5, 0.8, 0.4), Color.BLUE).name = "Legs"
	_piece(captain, Vector3(0, 1.2, 0), Vector3(0.6, 0.8, 0.4), Color.BLUE).name = "Spine2"
	var crates := MultiMeshInstance3D.new()
	crates.name = "Crates"
	crates.multimesh = MultiMesh.new()
	crates.multimesh.transform_format = MultiMesh.TRANSFORM_3D
	crates.multimesh.mesh = BoxMesh.new()
	crates.multimesh.instance_count = 3
	for i in 3: crates.multimesh.set_instance_transform(i, Transform3D(Basis.IDENTITY, Vector3(4 + i * 2, 0.5, 0)))
	add_child(crates)
func _piece(parent: Node3D, spot: Vector3, size: Vector3, tint: Color) -> MeshInstance3D:
	var piece := MeshInstance3D.new()
	piece.mesh = BoxMesh.new()
	piece.mesh.size = size
	piece.mesh.material = StandardMaterial3D.new()
	piece.mesh.material.albedo_color = tint
	piece.position = spot
	parent.add_child(piece)
	return piece
"""}
	var studio = Studio.new(); root.add_child(studio)
	var board = FreeBoard.new(); root.add_child(board)
	await board.open(studio, tmp.path_join("harbor_build"))
	var turns := [0]
	board.ask_tools_override = func(_sys: String, _turns: Array, _tools: Array) -> Dictionary:
		turns[0] += 1
		var calls := [{"id": "end%d" % turns[0], "name": "finish", "arguments": {"summary": "Built the harbor."}}]
		if turns[0] == 1:
			calls = files.keys().map(func(rel): return {"id": rel, "name": "write_file", "arguments": {"path": rel, "content": files[rel]}})
		return {"provider": "mock", "raw_items": [], "messages": ["Building."], "tool_calls": calls}
	board._prompt_edit.text = "Build a harbor"
	await board._on_send()
	_check(board._watch.enabled and board._watch.following, "Watch follows the build")
	# Settled means nothing is running for half a second; no Refresh is pressed.
	var limit := Time.get_ticks_msec() + 90000
	var quiet_since := Time.get_ticks_msec()
	while Time.get_ticks_msec() < limit and Time.get_ticks_msec() - quiet_since < 500:
		if board._view_busy or board._clean_map.is_busy() or board._watch.is_render_busy(): quiet_since = Time.get_ticks_msec()
		await process_frame
	_check(int(board._watch.stats.renders_ok) > 0, "Watch showed the build")
	_check(board._status_lbl.text.begins_with("Model finished"), "The finished message stays (got %s)" % board._status_lbl.text)
	var items: Dictionary = board._clean_map_data().items
	var seen := {"house": 0, "captain": 0, "crate": 0}
	for id in items:
		var item: Dictionary = items[id]
		if item.status != "present" or item.has("members") or not (item.has("parent_id") or item.has("kind_id")): continue
		var what := "crate" if item.has("kind_id") else ("captain" if items[item.parent_id].name == "Captain" else "house")
		seen[what] += 1
		var want: String = id if what == "crate" else item.parent_id
		var want_box := await _outline(board, want)
		var point := _center(await _outline(board, id))
		await _click(board, point)
		_check(board.selected_item == want and board._watch_overlay.highlight_rect == want_box, "Clicking %s selects and outlines %s (got %s)" % [item.name, items[want].name, board.selected_item])
	_check(seen == {"house": 2, "captain": 2, "crate": 3}, "Every part and crate was clicked (got %s)" % seen)
	board.close_board(); studio.queue_free()
	await process_frame

func _new_game(project: String, code: String) -> void:
	FreeMake.init_project(project)
	var game := project.path_join("game")
	_write_text(game.path_join("project.godot"), "config_version=5\n[application]\nconfig/name=\"World\"\nrun/main_scene=\"res://main.tscn\"\n")
	_write_text(game.path_join("main.tscn"), "[gd_scene format=3]\n[ext_resource type=\"Script\" path=\"res://main.gd\" id=\"1\"]\n[node name=\"World\" type=\"Node3D\"]\nscript=ExtResource(\"1\")\n")
	_write_text(game.path_join("main.gd"), code)

func test_things_on_a_floor_stay_apart(host: Node, tmp: String) -> void:
	var box := """
func _box(spot: Vector3, size: Vector3):
	var piece := MeshInstance3D.new()
	piece.mesh = BoxMesh.new()
	piece.mesh.size = size
	piece.position = spot
	add_child(piece)
"""
	var table := """	_box(at + Vector3(0, 0.75, 0), Vector3(1.6, 0.1, 0.9))
	_box(at + Vector3(-0.7, 0.35, 0), Vector3(0.1, 0.7, 0.8))
	_box(at + Vector3(0.7, 0.35, 0), Vector3(0.12, 0.7, 0.8))
"""
	var stove := "	_box(Vector3(4, 0.45, 0), Vector3(0.8, 0.9, 0.7))\n"
	var chest := "	_box(Vector3(0, 0.3, 4), Vector3(1, 0.6, 0.6))\n"
	var crates := "	for x in [-4, -6]: _box(Vector3(x, 0.5, -4), Vector3.ONE)\n"
	var floor_line := "	_box(Vector3(0, -0.1, 0), Vector3(20, 0.2, 20))\n"
	var games := {
		"bottle": ["""extends Node3D
func _ready():
	_box(Vector3(0, 0.15, 0), Vector3(0.1, 0.3, 0.1))
	_box(Vector3(0, 0.35, 0), Vector3(0.04, 0.1, 0.04))
""" + box, [2]],
		"counter": ["""extends Node3D
func _ready():
	_box(Vector3(0, 0.45, 0), Vector3(3, 0.9, 0.6))
	_box(Vector3(0.5, 1.05, 0), Vector3(0.3, 0.3, 0.3))
""" + box, [1, 1]],
		"room": ["extends Node3D\nfunc _ready():\n	var at := Vector3(-3, 0, 3)\n" + floor_line + stove + chest + table + crates + box, [1, 1, 1, 1, 1, 3]],
		"helper": ["extends Node3D\nfunc _ready():\n	for one in [[0, -0.1, 0, 20, 0.2, 20], [-3, 0.4, 3, 1.6, 0.8, 0.9], [4, 0.45, 0, 0.8, 0.9, 0.7], [0, 0.3, 4, 1, 0.6, 0.6], [-4, 0.5, -4, 1, 1, 1], [-6, 0.5, -4, 1, 1, 1]]: _box(Vector3(one[0], one[1], one[2]), Vector3(one[3], one[4], one[5]))\n" + box, [1, 1, 1, 1, 1, 1]],
		"loungers": ["""extends Node3D
func _ready():
	for x in 4: lounger(Vector3(x * 3, 0, 0))
	for x in 3: planter(Vector3(x * 3, 0, 6))
func lounger(at: Vector3):
	_box(at + Vector3(0, 0.15, 0), Vector3(0.8, 0.3, 2))
	_box(at + Vector3(0, 0.35, 0), Vector3(0.7, 0.1, 1.8))
	_box(at + Vector3(0, 0.45, -0.7), Vector3(0.5, 0.1, 0.3))
func planter(at: Vector3):
	_box(at + Vector3(0, 0.25, 0), Vector3(1, 0.5, 1))
	_box(at + Vector3(0, 0.75, 0), Vector3(0.1, 0.5, 0.1))
	_box(at + Vector3(0, 1.3, 0), Vector3(0.9, 0.6, 0.9))
""" + box, [3, 3, 3, 3, 3, 3, 3]],
		"huts": ["""extends Node3D
func _ready():
	for x in 2: hut(Vector3(x * 10, 0, 0))
func hut(at: Vector3):
	_box(at + Vector3(0, -0.1, 0), Vector3(6, 0.2, 6))
	_box(at + Vector3(-2.9, 1.5, 0), Vector3(0.2, 3, 6))
	_box(at + Vector3(2.9, 1.5, 0), Vector3(0.2, 3, 6))
	_box(at + Vector3(0, 3.1, 0), Vector3(6.4, 0.2, 6.4))
	_box(at + Vector3(0, 0.25, 0), Vector3(0.5, 0.5, 0.5))
""" + box, [5, 5], ["Hut", "Hut"]],
		"lamps": ["""extends Node3D
func _ready():
	for x in 3: street_lamp(Vector3(x * 4, 0, 0))
func street_lamp(at: Vector3):
	_box(at + Vector3(0, 0.05, 0), Vector3(0.6, 0.1, 0.6))
	_box(at + Vector3(0, 1.6, 0), Vector3(0.1, 3, 0.1))
	_box(at + Vector3(0, 3.2, 0), Vector3(0.25, 0.2, 0.25))
""" + box, [3, 3, 3], ["Street Lamp", "Street Lamp", "Street Lamp"]],
	}
	for key in games:
		var project := tmp.path_join("floor_" + key)
		_new_game(project, games[key][0])
		var map: Dictionary = (await CleanMap.build_clean_map(host, project)).map
		var things: Array = map.items.values().filter(func(it): return it.category == "prop" and not it.has("members"))
		var sizes: Array = things.map(func(it): return it.nodes.size())
		sizes.sort()
		_check(sizes == games[key][1], "%s: things on a floor are items and built things stay whole (got %s)" % [key, sizes])
		if games[key].size() > 2:
			var names: Array = things.map(func(it): return it.name)
			_check(names == games[key][2], "%s: what a builder made keeps its name (got %s)" % [key, names])

func test_a_copy_of_a_merged_piece_can_be_named(host: Node, tmp: String) -> void:
	var project := tmp.path_join("signs")
	var code := """extends Node3D
func _ready():
	_body(Vector3(0, 1, 0), CylinderMesh.new())
	for x in %s: _body(Vector3(x, 1, 0), BoxMesh.new())
func _body(spot: Vector3, mesh: Mesh):
	var body := StaticBody3D.new()
	body.position = spot
	add_child(body)
	var piece := MeshInstance3D.new()
	piece.mesh = mesh
	body.add_child(piece)
"""
	_new_game(project, code % "[3]")
	var sent := func(prompt: String) -> Array:
		return JSON.parse_string(prompt.get_slice("Pass-1 items: ", 1).get_slice("\nCode:", 0)).filter(func(row): return row.unclear)
	var first := await CleanMap.build_clean_map(host, project, "", {"ask_fn": func(_sys, prompt, _images):
		return {"raw": JSON.stringify({"merges": [{"ids": sent.call(prompt).map(func(row): return row.id), "name": "Signpost"}]})}
	})
	var post: Array = first.map.items.values().filter(func(it): return it.name == "Signpost")
	_check(post.size() == 1 and post[0].nodes.size() == 2, "The two pieces are merged")
	if post.size() != 1: return
	_new_game(project, code % "[3, 8]")
	var asked := []
	var second := await CleanMap.build_clean_map(host, project, "", {"ask_fn": func(_sys, prompt, images):
		asked.append_array(sent.call(prompt))
		_check(images.size() == 1, "The new copy is pictured")
		return {"raw": JSON.stringify({"names": {asked[0].id: "Notice"} if not asked.is_empty() else {}})}
	})
	_check(asked.size() == 1 and asked[0].has("picture") and asked[0].nodes.size() == 1, "Only the new copy is up for naming (got %s)" % str(asked))
	var items: Dictionary = second.map.items
	_check(items[post[0].id].name == "Signpost" and items[post[0].id].nodes.size() == 2, "The merged piece stays merged")
	var fresh: Array = items.values().filter(func(it): return it.status == "present" and it.pos is Array and it.pos[0] == 8)
	_check(fresh.size() == 1 and fresh[0].name == "Notice" and items[fresh[0].kind_id].members == [fresh[0].id] and items[fresh[0].kind_id].nodes == fresh[0].nodes, "The new copy is listed under its name")

func test_surface_colours_make_kinds(host: Node, tmp: String) -> void:
	var project := tmp.path_join("colours")
	_new_game(project, """extends Node3D
func _ready():
	var mesh := BoxMesh.new()
	var two := ArrayMesh.new()
	for i in 2: two.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, mesh.get_mesh_arrays())
	var paints := [Color.RED, Color.GREEN].map(func(tint):
		var paint := StandardMaterial3D.new()
		paint.albedo_color = tint
		return paint)
	for i in 4:
		_piece(self, mesh, Vector3(i * 3, 0, 0)).set_surface_override_material(0, paints[i % 2])
		_piece(self, two, Vector3(i * 3, 0, 20)).set_surface_override_material(1, paints[i % 2])
		var body := StaticBody3D.new()
		body.position = Vector3(i * 3, 0, 10)
		add_child(body)
		_piece(body, mesh, Vector3.ZERO).set_surface_override_material(0, paints[i % 2])
func _piece(parent: Node3D, mesh: Mesh, spot: Vector3) -> MeshInstance3D:
	var piece := MeshInstance3D.new()
	piece.mesh = mesh
	piece.position = spot
	parent.add_child(piece)
	return piece
""")
	var tints := []
	var result := await CleanMap.build_clean_map(host, project, "", {"ask_fn": func(_sys, prompt, images):
		var rows: Array = JSON.parse_string(prompt.get_slice("Pass-1 items: ", 1).get_slice("\nCode:", 0)).filter(func(row): return row.has("picture"))
		var sheet := Image.new()
		sheet.load_png_from_buffer(Marshalls.base64_to_raw(images[0].data))
		for i in rows.size():
			var tint := sheet.get_pixel(i % 8 * 96 + 48, i / 8 * 96 + 48)
			tints.append("red" if tint.r > 0.9 and tint.g < 0.1 else ("green" if tint.g > 0.9 and tint.r < 0.1 else "other"))
		return {"raw": "{}"}
	})
	var kinds: Array = result.map.items.values().filter(func(it): return it.has("members")).map(func(it): return it.members.size())
	_check(kinds == [2, 2, 2, 2, 2, 2], "Red and green things are separate kinds (got %s)" % str(kinds))
	_check(tints.size() == 6 and tints.count("red") >= 2 and tints.count("green") >= 2, "The pictures show the drawn colours (got %s)" % str(tints))

func test_a_shared_actor_is_clicked_in_every_area(tmp: String) -> void:
	var project := tmp.path_join("four_areas")
	_new_game(project, """extends Node3D
const AREAS := ["Harbor", "Market", "Cellar", "Tower"]
var area: Node3D
func _ready() -> void:
	open_area(0)
func open_area(idx: int) -> void:
	if area: remove_child(area); area.queue_free()
	area = Node3D.new()
	area.name = AREAS[idx]
	add_child(area)
	var captain := CharacterBody3D.new()
	captain.name = "Captain"
	captain.set_script(load("res://captain.gd"))
	captain.position.x = idx * 5
	area.add_child(captain)
	_piece(captain, "Legs", Vector3(0, 0.4, 0), Vector3(0.5, 0.8, 0.4))
	_piece(captain, "Body", Vector3(0, 1.2 + idx * 0.1, 0), Vector3(0.6, 0.8, 0.4))
	if idx %% 2 == 0: _piece(captain, "Hat", Vector3(0, 2, 0), Vector3(0.4, 0.3, 0.4))
func _piece(parent: Node3D, title: String, spot: Vector3, size: Vector3) -> void:
	var piece := MeshInstance3D.new()
	piece.name = title
	piece.mesh = BoxMesh.new()
	piece.mesh.size = size
	piece.position = spot
	parent.add_child(piece)
""".replace("%%", "%"))
	_write_text(project.path_join("game/captain.gd"), "extends CharacterBody3D\n")
	var studio = Studio.new(); root.add_child(studio)
	var board = FreeBoard.new(); root.add_child(board)
	await board.open(studio, project)
	while board._clean_map.is_busy() or board._view_busy: await process_frame
	var map: Dictionary = board._clean_map_data()
	var items: Dictionary = map.items
	var captains: Array = items.values().filter(func(it): return it.category == "character")
	_check(map.levels.size() == 4 and captains.size() == 1, "One captain is listed for four areas (got %d areas, %d captains)" % [map.levels.size(), captains.size()])
	if captains.size() == 1:
		for i in map.levels.size():
			var lid := str(map.levels[i].id)
			var shown: Dictionary = await board.select_level_by_id(lid)
			_check(shown.ok, "%s renders" % map.levels[i].name)
			var parts: Array = CleanMap.level_pick_targets(map, lid).filter(func(t): return t.get("parent_id") == captains[0].id)
			var titles: Array = parts.map(func(t): return t.name)
			titles.sort()
			_check(titles == (["Body", "Hat", "Legs"] if i % 2 == 0 else ["Body", "Legs"]), "%s offers the parts that exist there (got %s)" % [map.levels[i].name, titles])
			for part in parts:
				_check(absf(part.pos[0] - i * 5) < 0.01, "%s has its place in %s" % [part.name, map.levels[i].name])
				var point := _center(await _outline(board, part.id))
				await _click(board, point)
				_check(board.selected_item == captains[0].id, "A click on %s in %s selects the captain (got %s)" % [part.name, map.levels[i].name, board.selected_item])
				await _click(board, point)
				_check(board.selected_item == part.id, "A second click on %s in %s selects it (got %s)" % [part.name, map.levels[i].name, board.selected_item])
	board.close_board(); studio.queue_free()
	await process_frame

func test_a_bare_verb_is_no_name(host: Node, tmp: String) -> void:
	var project := tmp.path_join("town")
	FreeMake.init_project(project)
	var game := project.path_join("game")
	_write_text(game.path_join("project.godot"), "config_version=5\n[application]\nconfig/name=\"Town\"\nrun/main_scene=\"res://main.tscn\"\n")
	_write_text(game.path_join("main.tscn"), "[gd_scene format=3]\n[ext_resource type=\"Script\" path=\"res://main.gd\" id=\"1\"]\n[node name=\"Town\" type=\"Node3D\"]\nscript=ExtResource(\"1\")\n")
	_write_text(game.path_join("main.gd"), "extends Node3D\nfunc _ready():\n\tload(\"res://town.gd\").build(self)\n\tload(\"res://town.gd\").lamp_post(get_node(\"Walls\"))\n")
	_write_text(game.path_join("kit.gd"), """extends RefCounted
static func piece(parent: Node3D, mesh: Mesh, spot: Vector3) -> void:
	var node := MeshInstance3D.new()
	node.mesh = mesh
	node.position = spot
	parent.add_child(node)
""")
	_write_text(game.path_join("town.gd"), """extends RefCounted
const Kit = preload("res://kit.gd")
static func build(world: Node3D) -> void:
	var walls := Node3D.new()
	walls.name = "Walls"
	world.add_child(walls)
	for i in 5: Kit.piece(walls, BoxMesh.new(), Vector3(i * 4, 0, 0))
static func lamp_post(parent: Node3D) -> void:
	Kit.piece(parent, CylinderMesh.new(), Vector3(0, 0, 20))
""")
	var listed := func(map: Dictionary) -> Array:
		var out: Array = map.items.values().filter(func(it): return it.category == "prop" and not it.has("kind_id")).map(func(it): return [it.name, it.get("members", []).size()])
		out.sort()
		return out
	var result := await CleanMap.build_clean_map(host, project)
	_check(listed.call(result.map) == [["Lamp Post", 0], ["Walls", 2], ["Walls", 5]], "Pieces made by build() carry their holder's name, a telling builder name stays (got %s)" % str(listed.call(result.map)))
	var named := await CleanMap.build_clean_map(host, project, "", {"ask_fn": func(_sys, prompt, _images):
		var names := {}
		for row in JSON.parse_string(prompt.get_slice("Pass-1 items: ", 1).get_slice("\nCode:", 0)):
			if row.unclear: names[row.id] = "Harbor Wall"
		return {"raw": JSON.stringify({"names": names})}
	})
	_check(listed.call(named.map) == [["Harbor Wall", 5], ["Lamp Post", 0], ["Walls", 2]], "The model can name them (got %s)" % str(listed.call(named.map)))

func test_the_editor_stays_smooth_while_names_are_pending(tmp: String) -> void:
	var files := {
		"project.godot": "config_version=5\n[application]\nconfig/name=\"Field\"\nrun/main_scene=\"res://main.tscn\"\n[rendering]\nrenderer/rendering_method=\"gl_compatibility\"\n",
		"main.tscn": "[gd_scene format=3]\n[ext_resource type=\"Script\" path=\"res://main.gd\" id=\"1\"]\n[node name=\"Field\" type=\"Node3D\"]\nscript=ExtResource(\"1\")\n",
		"main.gd": """extends Node3D
func _ready():
	var crates := MultiMeshInstance3D.new()
	crates.name = "Crates"
	crates.multimesh = MultiMesh.new()
	crates.multimesh.transform_format = MultiMesh.TRANSFORM_3D
	crates.multimesh.mesh = BoxMesh.new()
	crates.multimesh.instance_count = 1200
	for i in 1200: crates.multimesh.set_instance_transform(i, Transform3D(Basis.IDENTITY, Vector3(i % 40 * 2, 0.5, i / 40 * 2)))
	add_child(crates)
"""}
	var studio = Studio.new(); root.add_child(studio)
	var board = FreeBoard.new(); root.add_child(board)
	await board.open(studio, tmp.path_join("field_build"))
	var turns := [0]
	board.ask_tools_override = func(_sys: String, _turns: Array, _tools: Array) -> Dictionary:
		turns[0] += 1
		var calls := [{"id": "end%d" % turns[0], "name": "finish", "arguments": {"summary": "Built the field."}}]
		if turns[0] == 1:
			calls = files.keys().map(func(rel): return {"id": rel, "name": "write_file", "arguments": {"path": rel, "content": files[rel]}})
		return {"provider": "mock", "raw_items": [], "messages": ["Building."], "tool_calls": calls}
	var naming := {"asked": false, "answer": false}
	board.clean_map_naming_override = func(_sys: String, _prompt: String, _imgs: Array) -> Dictionary:
		naming.asked = true
		while not naming.answer: await process_frame
		return {"raw": JSON.stringify({"names": {}})}
	board._prompt_edit.text = "Build a field"
	await board._on_send()
	var level := func() -> String: return str(board._selected_level().get("id", ""))
	var targets := func() -> Array: return CleanMap.level_pick_targets(board._clean_map_data(), level.call())
	var loaded := func() -> bool: return board._live_view.last_good_spec().get("pick_targets", []).size() >= 1200
	var limit := Time.get_ticks_msec() + 90000
	while Time.get_ticks_msec() < limit and not (naming.asked and loaded.call() and not board._view_busy and not board._watch.is_render_busy()): await process_frame
	_check(naming.asked and board._clean_map.is_busy() and loaded.call(), "The targets are loaded while the names are pending")
	var started := Time.get_ticks_usec()
	targets.call()
	var one_pass := Time.get_ticks_usec() - started
	for i in 30: await process_frame
	var frames := []
	var cap := Engine.max_fps
	Engine.max_fps = 0
	for i in 60:
		started = Time.get_ticks_usec()
		await process_frame
		frames.append(Time.get_ticks_usec() - started)
	Engine.max_fps = cap
	frames.sort()
	print("While names are pending: median frame %d us, one target pass %d us" % [frames[30], one_pass])
	_check(frames[30] < one_pass, "Waiting for names does not compute the targets every frame (median frame %d us, one pass %d us)" % [frames[30], one_pass])
	naming.answer = true
	while board._clean_map.is_busy() and Time.get_ticks_msec() < limit: await process_frame
	_check(not board._clean_map.is_busy(), "The names arrive")
	board.close_board(); studio.queue_free()
	await process_frame

func test_named_batches(host: Node, tmp: String) -> void:
	var project := tmp.path_join("batches")
	_new_game(project, """extends Node3D
func _ready():
	var boxes := MultiMeshInstance3D.new()
	boxes.name = "Boxes"
	boxes.multimesh = MultiMesh.new()
	boxes.multimesh.transform_format = MultiMesh.TRANSFORM_3D
	boxes.multimesh.mesh = BoxMesh.new()
	boxes.multimesh.instance_count = 4
	for i in 4: boxes.multimesh.set_instance_transform(i, Transform3D(Basis.IDENTITY, Vector3(i, 0, 0)))
	add_child(boxes)
	var details := MeshInstance3D.new()
	details.name = "Details"
	details.mesh = ArrayMesh.new()
	for x in [0, 2, 4]:
		var arrays := BoxMesh.new().surface_get_arrays(0)
		arrays[Mesh.ARRAY_VERTEX] = Transform3D(Basis.IDENTITY, Vector3(x, 1, 0)) * arrays[Mesh.ARRAY_VERTEX]
		details.mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	add_child(details)
""")
	var declarations := {
		"stove": {"name": "Iron stove", "copies": {"Boxes": [0, 1]}, "surfaces": {"Details": [0]}},
		"pot": {"name": "Copper pot", "surfaces": {"Details": [1]}},
		"stale": {"name": "Missing", "copies": {"Boxes": [2, 4]}},
		"bad": {"name": "Invalid", "surfaces": {"Details": [2.5]}},
		"first": {"name": "First", "copies": {"Boxes": [3]}},
		"second": {"name": "Second", "copies": {"Boxes": [3]}}
	}
	_write_text(project.path_join("game/grove.relations.json"), JSON.stringify({"items": declarations}))
	var result := await CleanMap.build_clean_map(host, project)
	var map: Dictionary = result.map
	_check(map.items.has("stove") and map.items.has("pot"), "Named things have their own IDs")
	if not map.items.has("stove") or not map.items.has("pot"): return
	var stove: Dictionary = map.items.stove
	_check(stove.name == "Iron stove" and stove.aabb_min == [-0.5, -0.5, -0.5] and stove.aabb_max == [1.5, 1.5, 0.5], "Only the declared pieces contribute to the measured bounds")
	var targets := CleanMap.level_pick_targets(map, stove.level_id)
	var copies := []
	for t in targets: copies.append_array(t.copies.get("Boxes", []))
	copies.sort()
	_check(copies == [0, 1, 2, 3], "Every copy is selectable exactly once")
	_check(["stale", "bad", "first", "second"].all(func(id): return not map.items.has(id)), "Invalid or conflicting declarations leave no phantom rules")
	var context := CleanMap.item_chat_context(map, "stove")
	var prompt := FreeMake._workspace_snapshot({"files": [], "items": {}}, "stove", context)
	_check('"Boxes":[0,1]' in prompt and '"Details":[0]' in prompt, "Chat receives exact indices")
	CleanMap.apply_user_rename(map, "stove", "Range")
	var fresh := CleanMap.build_pass1(project.path_join("game"), "", result.probe)
	_check(CleanMap.reconcile(map, fresh).items.stove.name == "Range", "The declared ID keeps a user rename")
	var scene := Node3D.new(); host.add_child(scene)
	var details := MeshInstance3D.new()
	details.name = "Details"; details.mesh = ArrayMesh.new(); scene.add_child(details)
	for x in [0, 2, 4]:
		var arrays := BoxMesh.new().surface_get_arrays(0)
		arrays[Mesh.ARRAY_VERTEX] = Transform3D(Basis.IDENTITY, Vector3(x, 1, 0)) * arrays[Mesh.ARRAY_VERTEX]
		details.mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var picker = preload("res://addons/grove/sandbox_helpers/live_pick.gd").new(scene, targets, [])
	var rest: Array = targets.filter(func(t): return t.name == "Details").map(func(t): return t.id)
	_check(rest.size() == 1, "The unclaimed surface keeps the mesh's name")
	var owners := {0: "stove", 2: "pot", 4: "" if rest.is_empty() else rest[0]}
	for x in owners:
		var hit = picker.pick(Transform3D.IDENTITY, Vector3(x, 1, 5), Vector3(x, 1, -5), "")
		_check(hit == owners[x], "A surface click selects only its item (got %s)" % hit)
	scene.free()

func test_a_batch_name_needs_one_level(host: Node, tmp: String) -> void:
	var project := tmp.path_join("batch_levels")
	_new_game(project, """extends Node3D
func _ready():
	var props := MultiMeshInstance3D.new()
	props.name = "Props"
	props.multimesh = MultiMesh.new()
	props.multimesh.transform_format = MultiMesh.TRANSFORM_3D
	props.multimesh.mesh = BoxMesh.new()
	props.multimesh.instance_count = 4
	for i in 4: props.multimesh.set_instance_transform(i, Transform3D(Basis.IDENTITY, Vector3(i * 3, 0, 0)))
	add_child(props)
""")
	var game := project.path_join("game")
	_write_text(game.path_join("levels/level_two.tscn"), "[gd_scene format=3]\n[ext_resource type=\"Script\" path=\"res://main.gd\" id=\"1\"]\n[node name=\"LevelTwo\" type=\"Node3D\"]\nscript=ExtResource(\"1\")\n")
	var declare := func(stove: Dictionary) -> void:
		_write_text(game.path_join("grove.relations.json"), JSON.stringify({"items": {"stove": stove}}))
	var stove := {"name": "Stove", "copies": {"Props": [2, 3]}}
	declare.call(stove)
	var result := await CleanMap.build_clean_map(host, project)
	var map: Dictionary = result.map
	_check(map.levels.size() == 2 and map.levels.all(func(lv): return lv.probed), "Both levels are read")
	_check(not map.items.values().any(func(it): return it.name == "Stove"), "A path in two levels names nothing without its scene")
	for lv in map.levels:
		var copies := []
		for t in CleanMap.level_pick_targets(map, lv.id): copies.append_array(t.copies.get("Props", []))
		copies.sort()
		_check(copies.is_empty() or copies == [0, 1, 2, 3], "%s keeps its normal grouping (got %s)" % [lv.name, copies])
	for lv in map.levels:
		stove.scene = lv.scene
		declare.call(stove)
		var named := CleanMap.build_pass1(game, "", result.probe)
		_check(named.items.has("stove") and named.items.stove.level_id == lv.id and named.items.stove.copies == {"Props": [2, 3]}, "The scene picks %s" % lv.name)

func test_unclaimed_pieces_keep_their_owner(host: Node, tmp: String) -> void:
	var project := tmp.path_join("partial_claims")
	var code := """extends Node3D
func _ready():
	_batch(self, "Pines", 0)
	_batch(self, "Oaks", 3).set_meta("grove_id", "oak_forest")
	var house := $House
	_batch(house, "Bricks", 6)
	var shell := MeshInstance3D.new()
	shell.name = "Shell"
	shell.mesh = ArrayMesh.new()
	for x in 2:
		var arrays := BoxMesh.new().surface_get_arrays(0)
		arrays[Mesh.ARRAY_VERTEX] = Transform3D(Basis.IDENTITY, Vector3(x * 3, 9, 0)) * arrays[Mesh.ARRAY_VERTEX]
		shell.mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	house.add_child(shell)
func _batch(parent: Node, title: String, y: float) -> MultiMeshInstance3D:
	var batch := MultiMeshInstance3D.new()
	batch.name = title
	batch.multimesh = MultiMesh.new()
	batch.multimesh.transform_format = MultiMesh.TRANSFORM_3D
	batch.multimesh.mesh = BoxMesh.new()
	batch.multimesh.instance_count = 2
	for i in 2: batch.multimesh.set_instance_transform(i, Transform3D(Basis.IDENTITY, Vector3(i * 3, y, 0)))
	parent.add_child(batch)
	return batch
"""
	_new_game(project, code)
	var game := project.path_join("game")
	_write_text(game.path_join("house.tscn"), "[gd_scene format=3]\n[node name=\"House\" type=\"Node3D\"]\n")
	_write_text(game.path_join("main.tscn"), "[gd_scene format=3]\n[ext_resource type=\"Script\" path=\"res://main.gd\" id=\"1\"]\n[ext_resource type=\"PackedScene\" path=\"res://house.tscn\" id=\"2\"]\n[node name=\"World\" type=\"Node3D\"]\nscript=ExtResource(\"1\")\n[node name=\"House\" parent=\".\" instance=ExtResource(\"2\")]\n")
	var claims := {
		"giant_pine": {"name": "Giant Pine", "copies": {"Pines": [0]}},
		"old_oak": {"name": "Old Oak", "copies": {"Oaks": [0]}},
		"lamp": {"name": "Lamp", "copies": {"House/Bricks": [0]}},
		"door": {"name": "Door", "surfaces": {"House/Shell": [0]}}
	}
	_write_text(game.path_join("grove.relations.json"), JSON.stringify({"items": claims}))
	var result := await CleanMap.build_clean_map(host, project)
	var map: Dictionary = result.map
	_check(map.items.has_all(claims.keys()), "Every claim is listed")
	DirAccess.remove_absolute(game.path_join("grove.relations.json"))
	var plain: Dictionary = CleanMap.build_pass1(game, "", result.probe).items
	var added: Array = map.items.keys().filter(func(id): return not plain.has(id) and not claims.has(id))
	_check(added.is_empty(), "A claim adds no other item (got %s)" % str(added))
	var lost: Array = plain.values().filter(func(it): return not map.items.has(it.id))
	_check(lost.size() == 2 and lost.all(func(it): return it.kind == "instance"), "Only the claimed copies leave their batch (got %s)" % str(lost.map(func(it): return it.id)))
	for id in plain:
		if map.items.has(id): _check(map.items[id].name == plain[id].name and map.items[id].get("parent_id") == plain[id].get("parent_id"), "%s keeps its name and owner" % id)

	_write_text(game.path_join("grove.relations.json"), JSON.stringify({"items": claims}))
	var studio = Studio.new(); root.add_child(studio)
	var board = FreeBoard.new(); root.add_child(board)
	await board.open(studio, project)
	while board._clean_map.is_busy() or board._view_busy: await process_frame
	var items: Dictionary = board._clean_map_data().items
	var shown: Dictionary = await board.select_level_by_id(items.door.level_id)
	_check(shown.ok, "The batches render (%s)" % str(board.last_view.get("error", "")))
	var owners := {}
	for target in CleanMap.level_pick_targets(board._clean_map_data(), items.door.level_id):
		if target.name == "House": continue
		var point := _center(await _outline(board, target.id))
		await _click(board, point)
		owners[target.name] = items.get(board.selected_item, {}).get("name")
		if not target.has("parent_id"):
			_check(board.selected_item == target.id, "A click on %s selects it (got %s)" % [target.name, board.selected_item])
			continue
		var house := await _outline(board, target.parent_id)
		for id in ["lamp", "door"]:
			var own := await _outline(board, id)
			_check(own.size() == 4 and house.size() == 4 and not Rect2i(own[0], own[1], own[2], own[3]).intersects(Rect2i(house[0], house[1], house[2], house[3])), "%s is outlined apart from its house (got %s and %s)" % [id, own, house])
		await _click(board, point)
		_check(board.selected_item == target.id, "A second click on %s selects the part (got %s)" % [target.name, board.selected_item])
	_check(owners == {"Giant Pine": "Giant Pine", "Old Oak": "Old Oak", "Lamp": "Lamp", "Door": "Door", "Pines": "Pines", "Oaks": "Oaks", "Bricks": "House", "Shell": "House"}, "Claimed and unclaimed pieces select their own item (got %s)" % str(owners))
	board.close_board(); studio.queue_free()
	await process_frame
