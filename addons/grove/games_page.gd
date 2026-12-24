@tool
extends Control
## The library only reads game metadata. Opening a game is FreeBoard's job.
const BoxIO = preload("res://addons/grove/box_io.gd")
const Index = preload("res://addons/grove/free_index.gd")
const LIST := "grove-games.json"
const PICTURE := "views/latest/view.png"
const PICTURE_SIZE := Vector2i(128, 72)

signal open_requested(path: String)
signal new_requested(prompt: String)

var data_dir := OS.get_user_data_dir()
var prompt: TextEdit
var message: Label
var _host
var _rows: VBoxContainer
var _build: Button
var _recent: Array = []

func setup(host, board) -> void:
	_host = host
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	var sheet = host._card(self, host.INK, 10)
	sheet.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	var page = host._box(sheet, true, true, true, 16)
	var top = host._box(host._card(page, host.PANEL, 8), false, true)
	host._label(top, "GROVE", host.MINT, 15)
	host._label(top, "/ Games", host.TEXT, 15, true)
	host._button(top, "AI setup", board._open_ai_setup)
	host.add_panels_button(top)
	var menu: MenuButton = host._add(top, MenuButton.new())
	menu.text = "Project ▾"
	host._style_button(menu)
	menu.get_popup().add_item("Built-in world and tools")
	menu.get_popup().id_pressed.connect(func(_id): board._request_close())
	var band = host._box(page, false, true, true)
	host._add(band, Control.new(), true)
	var content = host._box(band, true, true, true, 14)
	content.custom_minimum_size.x = 540
	content.size_flags_stretch_ratio = 2
	host._add(band, Control.new(), true)
	var start = host._box(host._card(content, host.PANEL, 18), true, true, false, 10)
	host._label(start, "Make a game", host.TEXT, 21)
	prompt = host._add(start, TextEdit.new(), true)
	host._entry(prompt)
	prompt.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	prompt.placeholder_text = "Describe any game and Grove builds the whole thing. Every item it makes stays listed so you can change it later."
	prompt.custom_minimum_size.y = 96
	var actions = host._box(start, false, true)
	actions.alignment = BoxContainer.ALIGNMENT_END
	host._button(actions, "Blank project", _show_blank.bind(start, board))
	_build = host._button(actions, "Build game", func(): new_requested.emit(prompt.text.strip_edges()), true)
	_build.disabled = true
	prompt.text_changed.connect(func(): _build.disabled = prompt.text.strip_edges().is_empty())
	message = host._label(content, "", host.AMBER, 13, true)
	var recent_bar = host._box(content, false, true)
	host._label(recent_bar, "Recent games", host.TEXT, 19, true)
	host._button(recent_bar, "Open folder...", board._choose_project_dir)
	var scroll = host._add(content, ScrollContainer.new(), true, true)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_rows = host._box(scroll, true, true, false, 8)

func _show_blank(start: Control, board) -> void:
	var blank = _host._box(start.get_parent(), true, true, false, 10)
	start.hide()
	_host._label(blank, "Blank project", _host.TEXT, 21)
	_host._label(blank, "Project name", _host.SOFT)
	var title: LineEdit = _host._add(blank, LineEdit.new(), true)
	title.name = "BlankProjectName"
	_host._entry(title)
	_host._label(blank, "Create a folder with this name in", _host.SOFT)
	var location = _host._box(blank, false, true)
	var folder: Label = _host._label(location, "", _host.TEXT, 14, true)
	folder.name = "BlankProjectParent"
	folder.text = data_dir.path_join("games")
	_host._button(location, "Browse...", _choose_parent.bind(folder))
	var buttons = _host._box(blank, false, true)
	var problem: Label = _host._label(buttons, "", _host.AMBER, 13, true)
	problem.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	problem.text_overrun_behavior = TextServer.OVERRUN_NO_TRIMMING
	var back := func():
		blank.queue_free()
		start.show()
		focus_prompt()
	_host._button(buttons, "Cancel", back)
	var create := func():
		problem.text = board._create_blank(folder.text, title.text.strip_edges())
		if problem.text.is_empty(): back.call()
	_host._button(buttons, "Create", create, true)
	title.text_submitted.connect(func(_text): create.call())
	title.grab_focus()

func _choose_parent(folder: Label) -> void:
	var picker := FileDialog.new()
	picker.title = "Choose a parent folder"
	picker.access = FileDialog.ACCESS_FILESYSTEM
	picker.file_mode = FileDialog.FILE_MODE_OPEN_DIR
	picker.current_dir = folder.text if DirAccess.dir_exists_absolute(folder.text) else data_dir
	add_child(picker)
	picker.dir_selected.connect(folder.set_text)
	picker.visibility_changed.connect(func(): if not picker.visible: picker.queue_free())
	picker.popup_centered_ratio(0.7)

func _read() -> void:
	_recent.clear()
	var saved := BoxIO.read_plain_json(data_dir, LIST)
	if saved.ok and saved.data is Array:
		for item in saved.data:
			if item is Dictionary and item.get("path") is String and item.path.is_absolute_path():
				_recent.append(item)
	var legacy := data_dir.path_join("grove-free-game")
	if DirAccess.dir_exists_absolute(legacy.path_join("game")) and not _recent.any(func(item): return item.path == legacy):
		_recent.append({"path": legacy, "title": _title(legacy), "opened": ""})
		_save()

func _save() -> bool:
	return BoxIO.write_regular_text(data_dir, LIST, JSON.stringify(_recent) + "\n").ok

func remember(path: String, title: String) -> bool:
	_read()
	_recent = _recent.filter(func(item): return item.path != path)
	_recent.push_front({"path": path, "title": title, "opened": Time.get_datetime_string_from_system(false, true)})
	return _save()

func _remove(item: Dictionary) -> void:
	_recent.erase(item)
	if not _save():
		message.text = "Could not update the list of games."
	_draw_rows()

func _title(path: String) -> String:
	var active := BoxIO.read_plain_json(path, "active_overlay.json")
	if active.ok and active.data is Dictionary:
		var id := str(active.data.get("id", ""))
		if BoxIO.is_safe_name_segment(id):
			var pending := BoxIO.read_regular_text(path, "overlays/%s/upper/project.godot" % id)
			if pending.ok: return Index._parse_project_godot(pending.text).title
	var file := BoxIO.read_regular_text(path, "game/project.godot")
	return Index._parse_project_godot(file.text).title if file.ok else path.get_file()

func save_picture(path: String, png: PackedByteArray) -> void:
	var image := Image.new()
	if png.is_empty() or image.load_png_from_buffer(png) != OK: return
	image.resize(PICTURE_SIZE.x, PICTURE_SIZE.y, Image.INTERPOLATE_LANCZOS)
	BoxIO.write_regular_bytes(path, PICTURE, image.save_png_to_buffer())

func _picture(path: String) -> Texture2D:
	var file := BoxIO.read_regular_bytes(path, PICTURE, BoxIO.DEFAULT_MAX_IMAGE_BYTES)
	if not file.ok: return null
	var header := BoxIO.probe_image_header(file.bytes, "png")
	if not header.ok or header.width > BoxIO.MAX_IMAGE_DIM or header.height > BoxIO.MAX_IMAGE_DIM or header.width * header.height > BoxIO.MAX_IMAGE_PIXELS:
		return null
	var image := Image.new()
	if image.load_png_from_buffer(file.bytes) != OK: return null
	image.resize(PICTURE_SIZE.x, PICTURE_SIZE.y, Image.INTERPOLATE_BILINEAR)
	return ImageTexture.create_from_image(image)

func refresh() -> void:
	message.text = ""
	_read()
	_draw_rows()
	focus_prompt()

func focus_prompt() -> void:
	if prompt.is_visible_in_tree(): prompt.grab_focus()

func _draw_rows() -> void:
	for child in _rows.get_children():
		_rows.remove_child(child)
		child.queue_free()
	if _recent.is_empty():
		_host._label(_rows, "Games you open or build will appear here.", _host.SOFT, 14)
	for item in _recent:
		var path: String = item.path
		var missing := not DirAccess.dir_exists_absolute(path.path_join("game"))
		var title := str(item.get("title", path.get_file())) if missing else _title(path)
		var opened := str(item.get("opened", "")).left(16)
		var stamp := "Last opened " + opened if opened else "Previous game"
		var row = _host._box(_rows, false, true)
		var button = _host._button(row, "%s\n%s  ·  %s" % [title, "Missing" if missing else stamp, path], func(): open_requested.emit(path), false, path)
		button.size_flags_horizontal = SIZE_EXPAND_FILL
		button.alignment = HORIZONTAL_ALIGNMENT_LEFT
		button.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		button.custom_minimum_size.y = 88
		button.add_theme_constant_override("h_separation", 16)
		button.disabled = missing
		if missing:
			_host._button(row, "Remove from list", _remove.bind(item))
		else:
			button.icon = _picture(path)
