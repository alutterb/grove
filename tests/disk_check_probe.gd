@tool
extends "res://addons/grove/plugin.gd"

func _enter_tree():
	screen = Studio.new()
	screen.name = "Grove"
	screen.visible = false
	EditorInterface.get_editor_main_screen().add_child(screen)
	screen.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	screen.size_flags_vertical = Control.SIZE_EXPAND_FILL
	screen.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	main_screen_changed.connect(_on_main_screen_changed)
	_run.call_deferred()

func _run():
	EditorInterface.set_main_screen_editor("2D")
	await get_tree().process_frame
	if "File changed on disk." in screen.note.text:
		print("FAILED: unexpected disk notice before file change")
		get_tree().quit(1)
		return
	var original = FileAccess.get_file_as_string(screen.db.path)
	var f = FileAccess.open(screen.db.path, FileAccess.WRITE)
	f.store_string(original + "\n")
	f.close()
	EditorInterface.set_main_screen_editor("Grove")
	await get_tree().process_frame
	if "File changed on disk. Open Project -> Reload from disk." not in screen.note.text:
		print("FAILED: missing disk notice after returning to Grove; note.text=", screen.note.text)
		get_tree().quit(1)
		return
	print("PASS disk_check: 1 checks")
	get_tree().quit(0)
