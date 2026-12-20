@tool
extends "res://addons/grove/plugin.gd"
## Headless editor test of the Godot zone view (zone_view.gd and its plugin
## hooks). tools/verify.py runs it in a disposable project copy by pointing
## plugin.cfg here:  godot --headless --no-header --editor
## It replaces world/game.json with its own fixture.
const Store = preload("res://addons/grove/workspace.gd")
var checks = 0
var failures = 0

func _enter_tree():
	var w = Store.blank()
	w.zones.yard = {"name":"Yard","style":"empty","terrain":{"biome":"meadow","features":[{"id":"hill","kind":"hill","pos":[0,0],"radius":14,"height":4}]}}
	w.props.beacon = {"name":"Beacon","kind":"lantern","zone":"main","pos":[2,2],"yaw":390}
	w.props.crate = {"name":"Crate","kind":"crate","zone":"main","pos":[-3,1]}
	w.props.plinth = {"name":"Plinth","kind":"box","zone":"main","pos":[5,-4],"elevation":1}
	w.props.hut = {"name":"Hut","kind":"building","zone":"main","pos":[-14,-14],"building":{}}
	w.props.shell = {"name":"Hall","kind":"level","zone":"main","pos":[12,10],"elevation":0,"level":{"shape":"room","width":10,"depth":8,"rise":4}}
	w.props.lamp = {"name":"Lamp","kind":"sphere","zone":"main","pos":[10,10],"elevation":0,"room_id":"shell"}
	w.props.chair = {"name":"Chair","kind":"box","zone":"main","pos":[14,10],"elevation":0,"room_id":"shell"}
	w.props.stone = {"name":"Stone","kind":"rock","zone":"yard","pos":[3,0]}
	w.actors.ada = {"name":"Ada","zone":"main","pos":[0,4]}
	w.enemies.drone1 = {"name":"Drone","zone":"main","pos":[-6,6],"hp":3,"damage":1,"range":4}
	var f = FileAccess.open(Store.WORLD, FileAccess.WRITE)
	f.store_string(Store.encode(w))
	f.close()
	_setup_screen()
	_run.call_deferred()

func check(ok: bool, label: String) -> bool:
	checks += 1
	if not ok:
		failures += 1
		print("FAILED: ", label)
	return ok

func world() -> Dictionary:
	return screen.db.world

func handle(key: String) -> Node3D:
	return view.known[key]

func godot_history() -> UndoRedo:
	return get_undo_redo().get_history_undo_redo(view.history)

func unsaved() -> bool:
	return VIEW_PATH in EditorInterface.get_unsaved_scenes()

# Change a handle the way Godot's gizmo or Inspector does: one undoable action.
func edit(key: String, xf: Transform3D):
	var node = handle(key)
	var ur = get_undo_redo()
	ur.create_action("Move " + key)
	ur.add_do_property(node, "transform", xf)
	ur.add_undo_property(node, "transform", node.transform)
	ur.commit_action()

func moved(key: String, by: Vector3) -> Transform3D:
	return handle(key).transform.translated(by)

func go(screen_name: String):
	EditorInterface.set_main_screen_editor(screen_name)
	await get_tree().process_frame

# A Grove-side commit, as Studio's Apply does it after a preview.
func grove_edit(ops: Array):
	screen._propose({"ops":ops})
	screen._accept()

func patch(table: String, id: String, value: Dictionary) -> Dictionary:
	return {"op":"patch","table":table,"id":id,"value":value}

func notes() -> String:
	return screen.note.tooltip_text

func ctrl_z():
	for pressed in [true, false]:
		var key = InputEventKey.new()
		key.keycode = KEY_Z
		key.ctrl_pressed = true
		key.command_or_control_autoremap = true
		key.pressed = pressed
		Input.parse_input_event(key)
		await get_tree().process_frame

func _run():
	# A fresh project opens its main scene once the first file scan is done.
	while EditorInterface.get_resource_filesystem().is_scanning() or EditorInterface.get_edited_scene_root() == null:
		await get_tree().process_frame
	await go("2D")
	check(screen.godot_btn.text == "Open in Godot" and not screen.godot_btn.disabled, "Studio offers Open in Godot")
	await test_open()
	await test_commit()
	await test_refusals()
	await test_grove_changes()
	await test_conflict()
	await test_undo()
	await test_native_nodes()
	await test_rooms()
	await test_terrain()
	await test_partitioned()
	await test_held()
	await test_boundaries()
	test_placement_rules()
	test_button_states()
	print("Zone view · %d checks, %d failures" % [checks, failures])
	if failures == 0: print("PASS zone_view_test")
	get_tree().quit(int(failures > 0))

func test_open():
	screen.godot_view_pressed.emit()
	await get_tree().process_frame
	if not check(_view_open() and EditorInterface.get_edited_scene_root() == view.root, "Open in Godot opens the view scene"):
		return
	check(screen.godot_btn.text == "Sync Godot", "Button turns into Sync Godot")
	check(view.known.size() == 9 and view.zone == "main" and is_same(view.base, world()), "One handle per placed record in the zone")
	var beacon = handle("props.beacon")
	check(is_equal_approx(rad_to_deg(beacon.rotation.y), 30.0) and beacon.position == Vector3(2, 0, 2), "Handle transform matches Stage")
	check(handle("props.plinth").position.y == 1.0, "Stored elevation sets height")
	var visual = 0
	var clutter = 0
	for node in beacon.find_children("*", "", true, false):
		if node is MeshInstance3D and not node.mesh is PlaneMesh:
			visual += 1
			check(node.owner == beacon, "Visual mesh is owned by its handle")
		elif node.owner != null:
			clutter += 1
	check(visual > 0 and clutter == 0, "Only visual meshes are owned (%d visual, %d other owned)" % [visual, clutter])
	check(beacon.find_children("*", "CollisionShape3D", true, false).size() > 0 and beacon.find_children("*", "OmniLight3D", true, false).size() > 0, "Lantern has a collider and light that stay unowned")
	var packed = PackedScene.new()
	packed.pack(view.root)
	check(packed.get_state().get_node_count() == 10, "Saved view holds the root and handles only")
	check(not unsaved(), "A fresh view is not marked unsaved")

func test_commit():
	var before = world()
	var undo_count = screen.db.history.size()
	edit("props.beacon", moved("props.beacon", Vector3(1.5, 0, 0)))
	edit("props.crate", handle("props.crate").transform.rotated_local(Vector3.UP, deg_to_rad(45)))
	edit("props.plinth", moved("props.plinth", Vector3(0, 1, 0)))
	edit("actors.ada", moved("actors.ada", Vector3(0, 0, -2)))
	check(godot_history().has_undo() and unsaved(), "Godot records native edits")
	await go("Grove")
	var fields = []
	for change in Store.compare(before, world()):
		fields.append(change.record + "." + change.field)
	fields.sort()
	check(fields == ["actors.ada.pos", "props.beacon.pos", "props.crate.yaw", "props.plinth.elevation"], "Exact changed fields: %s" % [fields])
	check(screen.db.history.size() == undo_count + 1, "Four edits make one Grove history entry")
	check(world().props.beacon.yaw == 390 and not world().props.beacon.has("elevation"), "Untouched yaw and absent elevation stay as stored")
	check(is_equal_approx(world().props.crate.yaw, 45.0) and world().props.plinth.elevation == 2.0, "Turn and lift translate")
	check(screen.db.check_disk() == "" and FileAccess.file_exists(screen.db.path + ".bak"), "Disk audit clean and backup written")
	check(not godot_history().has_undo() and not unsaved(), "Commit clears Godot history and keeps the view clean")
	check(notes().begins_with("Saved Godot edits"), "Studio says the edits were saved")

func test_refusals():
	await go("3D")
	var undo_count = screen.db.history.size()
	var beacon = world().props.beacon.duplicate(true)
	edit("props.beacon", handle("props.beacon").transform.rotated_local(Vector3.RIGHT, 0.3))
	edit("props.plinth", Transform3D(Basis(Vector3(1, 0, 0), Vector3(0, 1, 0), Vector3(0.5, 0, 0.866)), handle("props.plinth").position))
	edit("props.chair", handle("props.chair").transform.scaled_local(Vector3(2, 1, 1)))
	edit("actors.ada", handle("actors.ada").transform.rotated_local(Vector3.UP, 1.0))
	edit("enemies.drone1", moved("enemies.drone1", Vector3(0, 2, 0)))
	edit("props.hut", handle("props.hut").transform.scaled_local(Vector3.ONE * 2))
	edit("props.crate", moved("props.crate", Vector3(0, 0, 1)))
	await go("Grove")
	check(screen.db.history.size() == undo_count + 1 and world().props.crate.pos == [-3.0, 2.0], "The valid move still commits")
	check(world().props.beacon == beacon, "Refused tilt leaves the record alone")
	for words in ["Beacon (props.beacon) was tilted", "Plinth (props.plinth) was tilted", "Chair (props.chair) was tilted", "Ada (actors.ada) was turned", "Drone (enemies.drone1) was lifted", "props.hut.scale"]:
		check(words in notes(), "Note: " + words)
	check(handle("props.beacon").transform.is_equal_approx(ZoneView.placed(world(), "props", "beacon")), "Refused handle snaps back")
	check(handle("props.hut").transform.is_equal_approx(ZoneView.placed(world(), "props", "hut")), "Building scale refused by Grove's own rule snaps back")

func test_grove_changes():
	var beacon_model = ZoneView._model(handle("props.beacon"))
	grove_edit([patch("props", "crate", {"pos":[-4, 3]}), patch("props", "beacon", {"color":"#ff3300"}),
		{"op":"put","table":"props","id":"barrel1","value":{"name":"Barrel","kind":"barrel","zone":"main","pos":[0,-6]}},
		{"op":"remove","table":"props","id":"plinth"}])
	check(not world().props.has("plinth") and world().props.has("barrel1"), "Grove applied its change")
	await go("3D")
	check(view.known.has("props.barrel1") and not view.known.has("props.plinth"), "Added and removed records show in Godot")
	check(view.root.find_children("props_plinth", "", false, false).is_empty(), "Removed handle is gone from the scene")
	check(handle("props.crate").position == Vector3(-4, 0, 3), "Grove move shows in Godot")
	check(ZoneView._model(handle("props.beacon")) != beacon_model, "Recolored model was rebuilt")
	check(not unsaved() and not godot_history().has_undo(), "Pulling Grove changes leaves the view clean")

func test_conflict():
	edit("props.crate", moved("props.crate", Vector3(1, 0, 0)))
	edit("props.barrel1", moved("props.barrel1", Vector3(0, 0, 2)))
	# Grove moves the crate too, for example from an AI request in progress.
	var r = Store.apply(world(), {"ops":[patch("props", "crate", {"pos":[-8, 3]})]})
	screen.db.commit(r.world, screen.db.revision)
	await go("Grove")
	check(world().props.crate.pos == [-8, 3] and "Crate (props.crate) was also moved in Grove" in notes(), "Grove wins a placement both sides changed")
	check(world().props.barrel1.pos == [0.0, -4.0], "A disjoint Godot edit lands")
	check(handle("props.crate").position == Vector3(-8, 0, 3), "View shows Grove's placement")

func test_undo():
	await go("3D")
	var undo_count = screen.db.history.size()
	var start = handle("props.crate").transform
	edit("props.crate", moved("props.crate", Vector3(2, 0, 0)))
	await ctrl_z()
	check(handle("props.crate").transform.is_equal_approx(start), "Ctrl+Z undoes a native move before switching")
	await go("Grove")
	check(screen.db.history.size() == undo_count, "An undone move commits nothing")
	await go("3D")
	edit("props.crate", moved("props.crate", Vector3(2, 0, 0)))
	await go("Script")
	await go("2D")
	await go("3D")
	check(godot_history().has_undo() and screen.db.history.size() == undo_count, "Visiting Script and 2D keeps Godot's undo history")
	await go("Grove")
	check(screen.db.history.size() == undo_count + 1 and world().props.crate.pos == [-6.0, 3.0], "Switching to Grove commits")
	await ctrl_z()
	check(world().props.crate.pos == [-6.0, 3.0] and handle("props.crate").position == Vector3(-6, 0, 3), "Ctrl+Z after the switch has nothing to undo")
	screen._history(true)
	check(world().props.crate.pos == [-8, 3], "Grove Undo reverts the batch")
	await go("3D")
	check(handle("props.crate").position == Vector3(-8, 0, 3), "The view follows Grove Undo")

func test_native_nodes():
	var light = OmniLight3D.new()
	light.name = "Glow"
	var ur = get_undo_redo()
	ur.create_action("Add Glow")
	ur.add_do_method(view.root, "add_child", light)
	ur.add_do_property(light, "owner", view.root)
	ur.add_undo_method(view.root, "remove_child", light)
	ur.commit_action()
	var crate = handle("props.crate")
	var copy = crate.duplicate()
	view.root.add_child(copy)
	copy.owner = view.root
	view.root.move_child(copy, 0)
	copy.position += Vector3(5, 0, 0)
	edit("props.crate", moved("props.crate", Vector3(0, 0, 1)))
	var spot = [crate.position.x, crate.position.z]
	screen.godot_view_pressed.emit() # Sync Godot
	check(world().props.crate.pos == spot and handle("props.crate") == crate, "A copy above its original cannot take over the ID")
	check("Glow exists only in Godot" in notes() and "is a copy" in notes(), "Copies and added nodes get notes")
	check(is_instance_valid(light) and light.get_parent() == view.root, "Native-only nodes survive a rebuild")
	check(unsaved() and not godot_history().has_undo(), "With native-only nodes the view stays unsaved and Godot history is cleared")
	light.free()
	copy.free()
	view.root.remove_child(crate)
	screen.godot_view_pressed.emit()
	check(world().props.has("crate") and "Crate (props.crate) was deleted in Godot and put back" in notes(), "A deleted handle keeps its record")
	check(handle("props.crate") != crate and handle("props.crate").get_parent() == view.root, "The deleted handle is rebuilt")
	crate.free()
	var lamp = handle("props.lamp")
	lamp.reparent(handle("props.beacon"))
	screen.godot_view_pressed.emit()
	check(lamp.get_parent() == view.root and world().props.lamp.pos == [10.0, 10.0], "A reparented handle returns to the root unmoved")

func test_rooms():
	edit("props.shell", handle("props.shell").transform.rotated_local(Vector3.UP, deg_to_rad(90)))
	edit("props.lamp", moved("props.lamp", Vector3(0, 0, 1)))
	edit("props.crate", Transform3D(Basis(), Vector3(12, 0, 12)))
	await go("Grove")
	var p = world().props
	check(p.shell.yaw == 90.0 and p.lamp.pos == [10.0, 11.0] and p.lamp.yaw == 0 and p.lamp.elevation == 0, "A co-edited member lands where Godot showed it")
	check(is_equal_approx(p.chair.yaw, 90.0) and Vector2(p.chair.pos[0], p.chair.pos[1]).is_equal_approx(Vector2(12, 8)), "An untouched member follows the room")
	check("Crate overlaps room Hall." in notes(), "Room overlap warning")

func test_terrain():
	screen._select("zones", "yard")
	await go("3D")
	check(view.zone == "yard" and view.known.keys() == ["props.stone"], "The view follows Grove's zone")
	var stone = handle("props.stone")
	var on_hill = stone.position.y
	check(on_hill > 1.0, "The stone sits on the hill")
	edit("props.stone", moved("props.stone", Vector3(12, 0, 0)))
	await go("Grove")
	check(world().props.stone.pos == [15.0, 0.0] and not world().props.stone.has("elevation"), "A level drag off the hill keeps following the ground")
	check(stone.position.y < on_hill, "The rebuilt stone drops onto the terrain")
	await go("3D")
	edit("props.stone", moved("props.stone", Vector3(0, 3, 0)))
	await go("Grove")
	check(is_equal_approx(world().props.stone.elevation, stone.position.y), "Lifting above the ground stores elevation")
	screen._select("zones", "main")
	await go("3D")
	check(view.zone == "main", "The view returns to main")

func test_partitioned():
	grove_edit([{"op":"project","value":{"partition":{"size":8,"cache":2,"page_kib":64,"prefetch":1}}}])
	check(world().has("partition"), "World is partitioned")
	await go("3D")
	edit("props.barrel1", Transform3D(Basis(), Vector3(7, 0, -4)))
	edit("actors.ada", moved("actors.ada", Vector3(0, 1, 0)))
	await go("Grove")
	check("actors.ada enable simulation for multilevel actors." in notes() and not world().actors.ada.has("elevation"), "Actor lift without simulation is refused")
	check(world().props.barrel1.pos == [7.0, -4.0], "A valid move in the same batch still commits")
	var revision = screen.db.revision
	await go("3D")
	edit("props.barrel1", Transform3D(Basis(), Vector3(9, 0, -4)))
	await go("Grove")
	check(world().props.barrel1.pos == [9.0, -4.0] and screen.db.check_disk() == "", "A cross-cell move commits to the page store")
	screen._history(true)
	check(screen.db.revision == revision and world().props.barrel1.pos == [7.0, -4.0] and screen.db.check_disk() == "", "Grove Undo restores the earlier revision")

func test_held():
	await go("3D")
	screen._propose({"ops":[patch("props", "crate", {"color":"#2255aa"})]})
	check(not screen.pending.is_empty(), "A Grove preview is pending")
	edit("props.crate", moved("props.crate", Vector3(0, 0, 2)))
	var held_z = handle("props.crate").position.z
	var undo_count = screen.db.history.size()
	await go("Grove")
	check(screen.db.history.size() == undo_count and "Grove kept your Godot edits" in notes(), "A pending preview holds Godot edits")
	check(not _build(), "F5 stops while edits are held")
	screen._accept()
	screen.godot_view_pressed.emit()
	check(world().props.crate.color == "#2255aa" and world().props.crate.pos[1] == held_z, "After Apply both the preview and the held edit land")
	await go("3D")
	var other = Store.new(screen.db.path)
	other.open()
	other.commit(Store.apply(other.world, {"ops":[patch("props", "beacon", {"name":"Signal"})]}).world, other.revision)
	edit("props.crate", moved("props.crate", Vector3(0, 0, 1)))
	var z = handle("props.crate").position.z
	_apply_changes()
	check("Grove could not save your Godot edits" in notes() and handle("props.crate").position.z == z, "Another editor's commit holds Godot edits")
	check(not _build(), "F5 stops when Grove cannot save")
	screen._file_command(4) # Reload from disk
	screen._select("zones", "main")
	_apply_changes()
	check(world().props.beacon.name == "Signal" and world().props.crate.pos[1] == z, "After reload both changes are in the world")

func test_boundaries():
	await go("3D")
	edit("props.crate", moved("props.crate", Vector3(1, 0, 0)))
	var x = handle("props.crate").position.x
	check(_build() and world().props.crate.pos[0] == x, "F5 commits Godot edits before running")
	edit("props.crate", moved("props.crate", Vector3(1, 0, 0)))
	_apply_changes()
	check(world().props.crate.pos[0] == x + 1, "Ctrl+S commits Godot edits")
	edit("props.crate", moved("props.crate", Vector3(1, 0, 0)))
	EditorInterface.open_scene_from_path("res://main.tscn")
	await get_tree().process_frame
	check(world().props.crate.pos[0] == x + 2, "Leaving the view scene commits Godot edits")
	EditorInterface.open_scene_from_path(VIEW_PATH)
	await get_tree().process_frame
	check(EditorInterface.get_edited_scene_root() == view.root, "Returning to the view tab keeps the same view")

func test_placement_rules():
	var at = Transform3D(Basis(), Vector3(1, 0, 1))
	var obj = {"pos":[1, 1]}
	var mirrored = Transform3D(Basis().scaled(Vector3(-1, 1, 1)), at.origin)
	check(ZoneView.placement("props", obj, at, mirrored, 0.0).has("error"), "Mirror refused")
	var nan = Transform3D(Basis(), Vector3(NAN, 0, 1))
	check(ZoneView.placement("props", obj, at, nan, 0.0).has("error"), "Invalid transform refused")
	var turned = Transform3D(Basis(Vector3.UP, deg_to_rad(200)).scaled(Vector3.ONE * 1.5), at.origin)
	check(ZoneView.placement("props", obj, at, turned, 0.0).value == {"yaw":-160.0, "scale":1.5}, "Yaw wraps and uniform scale translates")
	check(ZoneView.placement("actors", obj, at, turned, 0.0).has("error"), "Actors cannot turn")

func test_button_states():
	screen.db.failure = "Could not open."
	screen._controls()
	check(screen.godot_btn.disabled, "Button is disabled after a failed load")
	screen.db.failure = ""
	screen.focused = Node.new()
	screen._controls()
	check(screen.godot_btn.disabled, "Button is disabled in focused mode")
	screen.focused.free()
	screen.focused = null
	screen._controls()
	check(not screen.godot_btn.disabled, "Button is enabled again")
