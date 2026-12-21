@tool
extends "res://addons/grove/plugin.gd"
## Editor shortcut regression. The verifier runs this in a disposable project.
const Store = preload("res://addons/grove/workspace.gd")
var failures = 0
var checks = 0

func _enter_tree():
	var world = Store.blank()
	world.props.house = {"name": "Ice House", "kind": "building", "building": {}, "zone": "main", "pos": [-4, 0]}
	world.props.bucket = {"name": "Ice Bucket", "kind": "box", "zone": "main", "pos": [2, 0]}
	var file = FileAccess.open(Store.WORLD, FileAccess.WRITE)
	file.store_string(Store.encode(world))
	file.close()
	_setup_screen()
	_run.call_deferred()

func _run():
	while EditorInterface.get_resource_filesystem().is_scanning() or EditorInterface.get_edited_scene_root() == null:
		await get_tree().process_frame
	get_window().size = Vector2i(1920, 1080)
	screen.godot_view_pressed.emit()
	await get_tree().process_frame
	var selection = EditorInterface.get_selection()
	selection.clear()
	selection.add_node(view.known["props.house"])
	var native_tree = EditorInterface.get_base_control().find_children("*", "SceneTreeEditor", true, false).filter(func(node): return node.is_visible_in_tree())[0].find_children("*", "Tree", true, false)[0]
	for row in [
		{"name": "Stage", "screen": "Grove", "shift": false, "focus": screen.stage, "owner": "grove"},
		{"name": "Stage", "screen": "Grove", "shift": true, "focus": screen.stage, "owner": "grove"},
		{"name": "World tree", "screen": "Grove", "shift": false, "focus": screen.tree, "owner": "grove"},
		{"name": "World tree", "screen": "Grove", "shift": true, "focus": screen.tree, "owner": "grove"},
		{"name": "Text entry", "screen": "Grove", "shift": false, "focus": screen.filter, "owner": "text"},
		{"name": "Godot scene tree beside Grove", "screen": "Grove", "shift": false, "focus": native_tree, "owner": "godot"},
		{"name": "Godot 3D view", "screen": "3D", "shift": false, "focus": null, "owner": "godot"},
	]:
		var label = row.name + (" Shift+Delete" if row.shift else " Delete")
		EditorInterface.set_main_screen_editor(row.screen)
		await get_tree().process_frame
		if row.owner == "text":
			screen.filter.text = "Ice"
			screen.filter.edit()
			screen.filter.caret_column = 0
		elif row.focus:
			row.focus.grab_focus()
		if row.focus == screen.tree:
			screen._select("props", "house")
			screen.row_index["props.bucket"].select(0)
		elif row.screen == "Grove":
			screen.stage.picked.emit("props", "bucket")
		await get_tree().process_frame
		await get_tree().process_frame
		check(row.focus == null or (row.focus.has_focus() and row.focus.is_visible_in_tree()), label + " delivers to the expected focus")
		if row.screen == "Grove":
			check(screen.focus == {"table": "props", "id": "bucket"}, label + " starts with the bucket picked in Grove")
		await press_delete(row.shift)
		var dialog = delete_dialog()
		check((dialog != null) == (row.owner == "godot"), label + " opens confirmation only in Godot")
		if dialog:
			dialog.hide()
			await get_tree().process_frame
		check(screen.db.world.props.has("bucket") == (row.owner != "grove"), label + " deletes the bucket only from Grove's object pickers")
		check(screen.db.world.props.has("house"), label + " keeps the house record")
		check(view.known["props.house"].get_parent() == view.root, label + " keeps the native house")
		if row.owner == "text":
			check(screen.filter.text == "ce", label + " removes the next character")
			screen.filter.text = ""
		if row.owner == "grove":
			screen.history_buttons[0].pressed.emit()
			check(screen.db.world.props.has("bucket"), label + " can be undone in Grove")
	print("Stage Delete · %d checks, %d failures" % [checks, failures])
	if failures == 0:
		print("PASS stage_delete_test")
	get_tree().quit(int(failures > 0))

func press_delete(shift: bool):
	for pressed in [true, false]:
		var key = InputEventKey.new()
		key.keycode = KEY_DELETE
		key.physical_keycode = KEY_DELETE
		key.shift_pressed = shift
		key.pressed = pressed
		Input.parse_input_event(key)
		await get_tree().process_frame

func delete_dialog() -> ConfirmationDialog:
	for dialog in EditorInterface.get_base_control().find_children("*", "ConfirmationDialog", true, false):
		if not dialog.visible:
			continue
		for label in dialog.find_children("*", "Label", true, false):
			if "props_house" in label.text:
				print("Godot confirmation: ", label.text)
				return dialog
	return null

func check(ok: bool, label: String):
	checks += 1
	if not ok:
		failures += 1
		print("FAILED: ", label)
