@tool
extends EditorPlugin
const Studio = preload("res://addons/grove/studio.gd")
const SceneSync = preload("res://addons/grove/scene_sync.gd")
var screen

func _enter_tree():
	# A headless import has no main screen or usable viewport.
	if DisplayServer.get_name() == "headless": return
	_setup_screen()

func _setup_screen():
	screen = Studio.new()
	screen.name = "Grove"
	screen.visible = false
	EditorInterface.get_editor_main_screen().add_child(screen)
	screen.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	screen.size_flags_vertical = Control.SIZE_EXPAND_FILL
	screen.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	main_screen_changed.connect(_on_main_screen_changed)

func _on_main_screen_changed(screen_name: String):
	if is_instance_valid(screen) and screen_name == _get_plugin_name():
		screen.check_disk()
	SceneSync.on_screen(screen, screen_name)

# Runs before Godot writes a saved scene. Check after the save, so a
# Ctrl+S on the art scene itself is seen.
func _apply_changes():
	SceneSync.boundary.call_deferred(screen)

func _build():
	return SceneSync.boundary(screen) == ""

func _exit_tree():
	if not is_instance_valid(screen): return
	# Godot 4.8's legacy main screen proxy can detach its dedicated
	# EditorDock before unloading the plugin. Release that wrapper only
	# if it is orphaned and still contains just this plugin's control.
	var wrapper = screen.get_parent()
	if wrapper is EditorDock and wrapper.get_parent()==null and not wrapper.is_inside_tree() and wrapper.get_child_count()==1 and wrapper.owner==null:
		wrapper.queue_free()
	else:
		screen.queue_free()
	screen = null

func _has_main_screen():
	return true

func _make_visible(value):
	if is_instance_valid(screen):
		screen.visible = value
		if value: screen.check_disk()

func _get_plugin_name():
	return "Grove"

func _get_plugin_icon():
	return EditorInterface.get_base_control().get_theme_icon("World3D","EditorIcons")
