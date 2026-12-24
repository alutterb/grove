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
	for x in [-3, 3]: _piece(room, Vector3(x, 0.6, 60), Vector3.ONE)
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
	var clicked := {}
	var crates := 0
	for target in CleanMap.level_pick_targets(board._clean_map_data(), board._selected_level().id):
		var item: Dictionary = items[target.id]
		if not item.has("parent_id") and not item.has("kind_id"): continue
		var point := _center(await _outline(board, item.id))
		if item.has("kind_id"):
			crates += 1
			await _click(board, point)
			_check(board.selected_item == item.id, "A click on one crate selects that crate (got %s)" % board.selected_item)
			continue
		var owner_box := await _outline(board, item.parent_id)
		await _click(board, point)
		clicked[item.name] = items.get(board.selected_item, {}).get("name")
		_check(board.selected_item == item.parent_id and board._watch_overlay.highlight_rect == owner_box, "A click on %s selects and outlines its owner (got %s)" % [item.name, clicked[item.name]])
		await _click(board, point)
		_check(board.selected_item == item.id, "A second click on %s selects the part (got %s)" % [item.name, board.selected_item])
	_check(crates == 3 and clicked == {"Legs": "Captain", "Spine 2": "Captain", "Head": "Captain", "Counter": "Fish Stall", "Canopy": "Fish Stall"}, "Every part was clicked (got %d crates, %s)" % [crates, clicked])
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
	var rects := {}
	for it in board.last_view.get("items", []):
		if it.get("screen_rect") is Array: rects[str(it.id)] = it.screen_rect
	var seen := {"house": 0, "captain": 0, "crate": 0}
	for id in items:
		var item: Dictionary = items[id]
		if item.status != "present" or item.has("members") or not (item.has("parent_id") or item.has("kind_id")): continue
		var what := "crate" if item.has("kind_id") else ("captain" if items[item.parent_id].name == "Captain" else "house")
		seen[what] += 1
		_check(rects.has(id), "%s can be clicked right after the build" % item.name)
		if not rects.has(id): continue
		var r: Array = rects[id]
		board.pick_view_pixel(Vector2(r[0] + r[2] * 0.5, r[1] + r[3] * 0.5))
		var want: String = id if what == "crate" else item.parent_id
		_check(board.selected_item == want and board._watch_overlay.highlight_rect == rects.get(want), "Clicking %s selects and outlines %s (got %s)" % [item.name, items[want].name, board.selected_item])
	_check(seen == {"house": 2, "captain": 2, "crate": 3}, "Every part and crate was clicked (got %s)" % seen)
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
