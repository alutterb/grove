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
	screen.godot_view_pressed.emit()
	await get_tree().process_frame
	var selection = EditorInterface.get_selection()
	selection.clear()
	selection.add_node(view.known["props.house"])
	for row in [
		{"screen": "Grove", "shift": false, "stage": true},
		{"screen": "Grove", "shift": true, "stage": true},
		{"screen": "3D", "shift": false, "stage": false},
	]:
		EditorInterface.set_main_screen_editor(row.screen)
		await get_tree().process_frame
		if row.stage:
			screen.stage.picked.emit("props", "bucket")
			screen.stage.grab_focus()
			await get_tree().process_frame
		var label = row.screen + (" Shift+Delete" if row.shift else " Delete")
		check(screen.stage.has_focus() == row.stage, label + " delivers to the expected focus")
		await press_delete(row.shift)
		var dialog = delete_dialog()
		check((dialog == null) == row.stage, label + " opens confirmation only in Godot")
		if dialog:
			dialog.hide()
		check(screen.db.world.props.has("bucket") != row.stage, label + " deletes the bucket only in Grove")
		check(view.known["props.house"].get_parent() == view.root, label + " keeps the native house")
		if row.stage:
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
