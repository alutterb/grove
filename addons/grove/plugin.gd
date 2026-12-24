@tool
extends EditorPlugin
const Studio = preload("res://addons/grove/studio.gd")
const ZoneView = preload("res://addons/grove/zone_view.gd")
const SceneSync = preload("res://addons/grove/scene_sync.gd")
const VIEW_PATH = "res://world/grove_view.tscn"
var screen
var _prior_distraction_free = null
# The zone view's state (see zone_view.gd), empty while the view is closed.
var view = {}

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
	scene_changed.connect(_on_scene_changed)
	screen.godot_view_pressed.connect(_on_godot_view_pressed)
	screen.panels_requested.connect(_toggle_panels)
	# In Godot 4.8 the main-screen dock can change visibility independently
	# of _make_visible. Let the editor finish switching layouts first.
	screen.visibility_changed.connect(_sync_panels, CONNECT_DEFERRED)
	var settings = EditorInterface.get_editor_settings()
	screen.panels_hidden = settings.get_project_metadata("grove", "hide_panels", true)
	screen.update_panels_button()
	if not settings.get_project_metadata("grove", "started", false):
		settings.set_project_metadata("grove", "started", true)
		if not FileAccess.file_exists("res://.godot/editor/editor_layout.cfg"):
			_maximize_first_window.call_deferred()

func _maximize_first_window():
	var window = EditorInterface.get_base_control().get_window()
	if window.mode == Window.MODE_WINDOWED:
		window.mode = Window.MODE_MAXIMIZED

func _toggle_panels():
	screen.panels_hidden = not EditorInterface.distraction_free_mode
	EditorInterface.distraction_free_mode = screen.panels_hidden
	EditorInterface.get_editor_settings().set_project_metadata("grove", "hide_panels", screen.panels_hidden)
	screen.update_panels_button()

func _sync_panels():
	if is_instance_valid(screen):
		_grove_visible(screen.is_visible_in_tree())

func _grove_visible(value: bool):
	if value and _prior_distraction_free == null:
		_prior_distraction_free = EditorInterface.distraction_free_mode
		EditorInterface.distraction_free_mode = screen.panels_hidden
	elif not value and _prior_distraction_free != null:
		EditorInterface.distraction_free_mode = _prior_distraction_free
		_prior_distraction_free = null

func _on_main_screen_changed(screen_name: String):
	if not is_instance_valid(screen): return
	if screen_name == _get_plugin_name():
		screen.check_disk()
		SceneSync.boundary(screen)
		_reconcile()
	# Entering 3D only brings Grove's own changes into the view, so a visit
	# to the Script or 2D screen keeps Godot's undo history for the view.
	elif screen_name == "3D":
		SceneSync.boundary(screen)
		if _view_open() and (not is_same(screen.db.world, view.base) or screen.zone != view.zone):
			_reconcile()

func _on_scene_changed(scene_root):
	if not is_instance_valid(screen): return
	if scene_root and scene_root.scene_file_path == VIEW_PATH and not (_view_open() and view.root == scene_root):
		view = ZoneView.adopt(scene_root, screen.zone, get_undo_redo().get_object_history_id(scene_root))
	SceneSync.boundary(screen)
	_reconcile()

# Godot calls this before it saves a scene (Ctrl+S, and the save before F5).
# Edited art scenes are re-pinned first, so the rebuilt view shows them.
func _apply_changes():
	SceneSync.boundary(screen)
	_reconcile()

# Godot calls this before it runs the game. Returning false stops the run.
func _build():
	var reasons = []
	var art = SceneSync.boundary(screen)
	if art: reasons.append(art)
	if _reconcile().get("held", false): reasons.append("Your Godot edits are not saved in Grove yet.")
	if reasons.is_empty(): return true
	EditorInterface.get_editor_toaster().push_toast("Grove stopped the run. " + " ".join(reasons), EditorToaster.SEVERITY_ERROR)
	return false

func _on_godot_view_pressed():
	if _view_open():
		_reconcile()
		return
	if not FileAccess.file_exists(VIEW_PATH):
		var root = Node3D.new()
		root.name = "GroveView"
		var scene = PackedScene.new()
		scene.pack(root)
		root.free()
		ResourceSaver.save(scene, VIEW_PATH)
	EditorInterface.open_scene_from_path(VIEW_PATH)
	EditorInterface.set_main_screen_editor("3D")

func _view_open() -> bool:
	return not view.is_empty() and is_instance_valid(view.root)

# One editor boundary: commit the view's edits to Grove, rebuild the view and
# tell the designer about anything Grove refused.
func _reconcile() -> Dictionary:
	if not is_instance_valid(screen): return {}
	if not _view_open():
		view = {}
		screen.godot_btn.text = "Open in Godot"
		return {}
	screen.godot_btn.text = "Sync Godot"
	var idle = not (screen.busy or screen.pending or screen.focused or screen.db.failure)
	var r = ZoneView.reconcile(view, screen.db, screen.stage.art, idle, screen.zone)
	if r.committed or r.rebuilt:
		get_undo_redo().clear_history(view.history, r.has_native_only)
	if r.committed:
		screen._refresh(true)
	if r.notes:
		var text = " ".join(r.notes)
		screen._notify(("Saved Godot edits · " if r.committed else "") + text, screen.AMBER)
		EditorInterface.get_editor_toaster().push_toast("Grove: " + text, EditorToaster.SEVERITY_WARNING)
	elif r.committed:
		screen._saved("Saved Godot edits", "%d object%s" % [r.ops.size(), "" if r.ops.size() == 1 else "s"])
	return r

func _exit_tree():
	_grove_visible(false)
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
