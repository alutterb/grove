@tool
extends Control
## Studio overlay for whole-game free-making.
## Shows tracked items (from pure-text + sandboxed scene inspection), a safe
## sandbox-rendered 3D view with click-picking and one-click "Send view",
## persistent back-and-forth chat, separated Selected vs Other file diffs,
## Apply/Discard/Undo/Redo, sandboxed Play with piped StreamPeerUDS audio,
## an explicit inspection gate before sharing Play logs/saves with a model,
## and a confirmed Export dialog warning about unsandboxed player execution.

const BoxIO = preload("res://addons/grove/box_io.gd")
const Sandbox = preload("res://addons/grove/sandbox.gd")
const Fetch = preload("res://addons/grove/free_fetch.gd")
const Index = preload("res://addons/grove/free_index.gd")
const FreeMake = preload("res://addons/grove/free_make.gd")
const FreeWatch = preload("res://addons/grove/free_watch.gd")
const ModelJobs = preload("res://addons/grove/model_jobs.gd")

class WatchOverlay extends Control:
	var highlight_rect := []
	var badge_label := ""
	var quiet_note := ""
	var accent_color := Color("87e4c2")
	var bg_color := Color(0.05, 0.08, 0.10, 0.84)
	var text_color := Color("edf3f1")
	var soft_color := Color("a2b5be")
	var view_rect: TextureRect

	func update_overlay(rect_arr: Array, lbl: String, note: String) -> void:
		if highlight_rect == rect_arr and badge_label == lbl and quiet_note == note:
			return
		highlight_rect = rect_arr.duplicate()
		badge_label = lbl
		quiet_note = note
		queue_redraw()

	func _draw() -> void:
		if not is_visible_in_tree(): return
		var font := ThemeDB.fallback_font
		var tex: Texture2D = view_rect.texture if view_rect != null else null
		var mapped := Rect2()
		var has_box := false
		if tex != null and highlight_rect.size() >= 4:
			var tex_sz := tex.get_size()
			var rect_sz := size
			if tex_sz.x > 0 and tex_sz.y > 0 and rect_sz.x > 0 and rect_sz.y > 0:
				var covered := view_rect != null and view_rect.stretch_mode == TextureRect.STRETCH_KEEP_ASPECT_COVERED
				var sc := maxf(rect_sz.x / tex_sz.x, rect_sz.y / tex_sz.y) if covered else minf(rect_sz.x / tex_sz.x, rect_sz.y / tex_sz.y)
				var drawn := tex_sz * sc
				var off := (rect_sz - drawn) * 0.5
				var rx := off.x + float(highlight_rect[0]) * sc
				var ry := off.y + float(highlight_rect[1]) * sc
				var rw := float(highlight_rect[2]) * sc
				var rh := float(highlight_rect[3]) * sc
				if rw >= 6.0 and rh >= 6.0:
					mapped = Rect2(rx, ry, rw, rh).intersection(Rect2(Vector2.ZERO, rect_sz))
					has_box = mapped.size.x >= 6.0 and mapped.size.y >= 6.0
		if has_box:
			var fill_c := Color(accent_color.r, accent_color.g, accent_color.b, 0.08)
			draw_rect(mapped, fill_c, true)
			draw_rect(mapped, Color(accent_color.r, accent_color.g, accent_color.b, 0.72), false, 2.0)
			var cl := minf(14.0, minf(mapped.size.x, mapped.size.y) * 0.35)
			var p0 := mapped.position
			var p1 := mapped.end
			draw_line(p0, p0 + Vector2(cl, 0), accent_color, 3.0)
			draw_line(p0, p0 + Vector2(0, cl), accent_color, 3.0)
			draw_line(Vector2(p1.x, p0.y), Vector2(p1.x - cl, p0.y), accent_color, 3.0)
			draw_line(Vector2(p1.x, p0.y), Vector2(p1.x, p0.y + cl), accent_color, 3.0)
			draw_line(Vector2(p0.x, p1.y), Vector2(p0.x + cl, p1.y), accent_color, 3.0)
			draw_line(Vector2(p0.x, p1.y), Vector2(p0.x, p1.y - cl), accent_color, 3.0)
			draw_line(p1, p1 - Vector2(cl, 0), accent_color, 3.0)
			draw_line(p1, p1 - Vector2(0, cl), accent_color, 3.0)
		if not badge_label.is_empty() and font != null:
			var fsz := 13
			var tsz := font.get_string_size(badge_label, HORIZONTAL_ALIGNMENT_LEFT, -1, fsz)
			var pad := Vector2(10, 5)
			var pill_sz := tsz + pad * 2.0
			var pos := Vector2(10.0, 10.0)
			if has_box:
				pos = Vector2(clampf(mapped.position.x, 8.0, maxf(8.0, size.x - pill_sz.x - 8.0)), maxf(8.0, mapped.position.y - pill_sz.y - 6.0))
			var pill := Rect2(pos, pill_sz)
			draw_rect(pill, bg_color, true)
			draw_rect(pill, Color(accent_color.r, accent_color.g, accent_color.b, 0.65), false, 1.0)
			draw_string(font, pos + Vector2(pad.x, pad.y + font.get_ascent(fsz)), badge_label, HORIZONTAL_ALIGNMENT_LEFT, -1, fsz, text_color)
		if not quiet_note.is_empty() and font != null:
			var fsz2 := 12
			var nsz := font.get_string_size(quiet_note, HORIZONTAL_ALIGNMENT_LEFT, -1, fsz2)
			var pad2 := Vector2(9, 4)
			var bar_sz := nsz + pad2 * 2.0
			var npos := Vector2(10.0, maxf(8.0, size.y - bar_sz.y - 8.0))
			draw_rect(Rect2(npos, bar_sz), bg_color, true)
			draw_string(font, npos + Vector2(pad2.x, pad2.y + font.get_ascent(fsz2)), quiet_note, HORIZONTAL_ALIGNMENT_LEFT, -1, fsz2, soft_color)

var host
var project_dir := ""
var overlay := {}
var index_data := {}
var selected_item := ""
var view_yaw := 24.0
var view_pitch := 18.0
var view_dist := 0.0
var last_view := {}
var pending_attachments := [] # Array[String] host image paths
var attach_view_next := false
var busy := false
var _view_busy := false
var _importing := false
var _imports_dirty: bool:
	get: return FileAccess.file_exists(FreeMake.layout(project_dir).imports_dirty)
var _play_waiting := false
var _play_wait_id := 0
var cancel_requested := false
var _closing := false
var _active_call := {}
var ask_override: Callable # Optional test hook replacing host.model.ask_free
var ask_tools_override: Callable # Optional test hook replacing host.model.ask_free_tools

var _play_handle := {}
var _last_play_outputs := {"log": "", "save_files": [], "runtime_items": []}
var _audio_player: AudioStreamPlayer
var _audio_pb: AudioStreamGeneratorPlayback
var _watch: FreeWatch
var _watch_audio_player: AudioStreamPlayer

var _drag_active := false
var _drag_moved := false
var _drag_start := Vector2.ZERO
var _drag_last := Vector2.ZERO
var _wheel_pending_ms := 0

var _title_lbl: Label
var _ai_btn: Button
var _status_lbl: Label
var _usage_lbl: Label
var _left_card: Control
var _right_card: Control
var _view_card: Control
var _chat_card: Control
var _item_tree: Tree
var _view_stage: Control
var _view_rect: TextureRect
var _watch_overlay: WatchOverlay
var _text_preview_box: Control
var _text_preview_hdr: Label
var _text_preview_lbl: RichTextLabel
var _audio_preview_box: Control
var _audio_preview_hdr: Label
var _audio_track_pick: OptionButton
var _audio_play_btn: Button
var _audio_status_lbl: Label
var _watch_btn: Button
var _follow_btn: Button
var _view_hint: Label
var _send_view_btn: Button
var _chat_log: RichTextLabel
var _prompt_edit: TextEdit
var _send_btn: Button
var _stop_btn: Button
var _attach_lbl: Label
var _details_lbl: RichTextLabel
var _apply_btn: Button
var _discard_btn: Button
var _undo_btn: Button
var _redo_btn: Button
var _play_btn: Button
var _inspect_play_btn: Button
var _export_btn: Button

func open(editor, dir_path: String = "") -> void:
	host = editor
	project_dir = dir_path if not dir_path.is_empty() else OS.get_user_data_dir().path_join("grove-free-game")
	mouse_filter = MOUSE_FILTER_STOP
	var sheet = host._card(self, host.INK, 10, true, true)
	sheet.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	var page = host._box(sheet, true, true, true, 6)

	var top = host._box(host._card(page, host.PANEL, 8, true, false), false, true, false, 6)
	host._label(top, "GROVE", host.MINT, 15)
	_title_lbl = host._label(top, "/ Free-made game", host.TEXT, 15, true)
	_ai_btn = host._button(top, "AI setup", _open_ai_setup, false, "Switch AI provider or model mid-build without losing unapplied changes")
	host._button(top, "Folder...", _choose_project_dir)
	_undo_btn = host._button(top, "Undo", _on_undo)
	_redo_btn = host._button(top, "Redo", _on_redo)
	_play_btn = host._button(top, "▶ Play", _toggle_play, true, "Play inside Linux bubblewrap sandbox with piped audio")
	_export_btn = host._button(top, "Export...", _open_export_confirm)
	host._button(top, "Close", close_board)

	var body = host._add(page, HSplitContainer.new(), true, true)
	# Left: tracked item list
	_left_card = host._card(body, host.PANEL, 8, false, true)
	_left_card.custom_minimum_size.x = 220
	var left = host._box(_left_card, true, true, true, 6)
	host._label(left, "ITEMS", host.MINT, 12, true)
	_item_tree = host._add(left, Tree.new(), true, true)
	_item_tree.hide_root = true
	_item_tree.allow_reselect = true
	_item_tree.add_theme_color_override("font_color", host.TEXT)
	_item_tree.add_theme_color_override("font_selected_color", host.MINT)
	_item_tree.item_selected.connect(_on_tree_selected)

	# Center: safe 3D view + back-and-forth chat
	var center = host._box(body, true, true, true, 6)
	_view_card = host._card(center, host.PANEL, 6, true, true)
	var view_box = host._box(_view_card, true, true, true, 4)
	var vbar = host._box(view_box, false, true, false, 5)
	host._label(vbar, "SAFE 3D VIEW", host.MINT, 12, true)
	_watch_btn = host._button(vbar, "Watch: On", _toggle_watch, true, "Watch the model build in real time (switch off to pause GPU work)")
	_follow_btn = host._button(vbar, "Follow", _on_follow, true, "Resume following where the model is working")
	_follow_btn.hide()
	host._button(vbar, "⟲", func(): _orbit(-30.0, 0.0, 0.0))
	host._button(vbar, "⟳", func(): _orbit(30.0, 0.0, 0.0))
	host._button(vbar, "↑", func(): _orbit(0.0, 10.0, 0.0))
	host._button(vbar, "↓", func(): _orbit(0.0, -10.0, 0.0))
	host._button(vbar, "Refresh", _on_refresh)
	_send_view_btn = host._button(vbar, "Send view", _toggle_send_view, false, "Include the exact 3D view you are looking at in your next chat message")
	_view_stage = host._add(view_box, Control.new(), true, true)
	_view_stage.custom_minimum_size = Vector2(320, 210)
	_view_rect = TextureRect.new()
	_view_stage.add_child(_view_rect)
	_view_rect.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	_view_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_view_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_view_rect.clip_contents = true
	_view_rect.mouse_filter = Control.MOUSE_FILTER_STOP
	_view_rect.gui_input.connect(_on_view_click)
	_watch_overlay = WatchOverlay.new()
	_watch_overlay.view_rect = _view_rect
	_watch_overlay.accent_color = host.MINT
	_watch_overlay.text_color = host.TEXT
	_watch_overlay.soft_color = host.SOFT
	_watch_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_view_rect.add_child(_watch_overlay)
	_watch_overlay.set_anchors_and_offsets_preset(PRESET_FULL_RECT)

	_text_preview_box = host._card(_view_stage, host.INK, 8, true, true)
	_text_preview_box.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	var tpb_in = host._box(_text_preview_box, true, true, true, 5)
	_text_preview_hdr = host._label(tpb_in, "", host.MINT, 12, true)
	_text_preview_lbl = host._add(tpb_in, RichTextLabel.new(), true, true)
	_text_preview_lbl.bbcode_enabled = false
	_text_preview_lbl.selection_enabled = true
	_text_preview_lbl.add_theme_color_override("default_color", host.TEXT)
	_text_preview_box.hide()

	_audio_preview_box = host._card(_view_stage, host.INK, 12, true, true)
	_audio_preview_box.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	var apb_in = host._box(_audio_preview_box, true, true, true, 8)
	_audio_preview_hdr = host._label(apb_in, "", host.MINT, 13, true)
	var arow = host._box(apb_in, false, true, false, 6)
	_audio_track_pick = host._add(arow, OptionButton.new(), true, false)
	_audio_track_pick.item_selected.connect(func(_i): _stop_watch_audio())
	_audio_play_btn = host._button(arow, "▶ Play", _toggle_watch_audio, true, "Preview audio file created by the model")
	_audio_status_lbl = host._label(apb_in, "", host.SOFT, 12, true)
	_audio_preview_box.hide()

	_view_hint = host._label(view_box, "Click any item to select, drag to orbit camera, or chat below to build a game.", host.SOFT, 12, true)

	_chat_card = host._card(center, host.PANEL, 8, true, true)
	var chat_box = host._box(_chat_card, true, true, true, 6)
	host._label(chat_box, "CHAT", host.MINT, 12, true)
	_chat_log = host._add(chat_box, RichTextLabel.new(), true, true)
	_chat_log.custom_minimum_size.y = 120
	_chat_log.bbcode_enabled = false
	_chat_log.selection_enabled = true
	_chat_log.scroll_following = true
	_chat_log.add_theme_color_override("default_color", host.TEXT)
	_prompt_edit = host._add(chat_box, TextEdit.new(), true, false)
	host._entry(_prompt_edit)
	_prompt_edit.custom_minimum_size.y = 66
	_prompt_edit.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	_prompt_edit.placeholder_text = "Describe the whole game to build, or chat about the selected item..."
	var cbar = host._box(chat_box, false, true, false, 6)
	host._button(cbar, "Attach picture...", _choose_attachment)
	_attach_lbl = host._label(cbar, "", host.SOFT, 12, true)
	_stop_btn = host._button(cbar, "Stop", _on_stop)
	_stop_btn.hide()
	_send_btn = host._button(cbar, "Send", _on_send, true)

	# Right: item details, overlay diff, Play outputs & downloads
	_right_card = host._card(body, host.PANEL, 8, false, true)
	_right_card.custom_minimum_size.x = 270
	var right = host._box(_right_card, true, true, true, 6)
	host._label(right, "DETAILS & CHANGES", host.MINT, 12, true)
	_details_lbl = host._add(right, RichTextLabel.new(), true, true)
	_details_lbl.bbcode_enabled = false
	_details_lbl.selection_enabled = true
	_details_lbl.add_theme_color_override("default_color", host.TEXT)
	var dbar = host._box(right, false, true, false, 6)
	_discard_btn = host._button(dbar, "Discard", _on_discard)
	_apply_btn = host._button(dbar, "Apply", _on_apply, true)
	var pbar = host._add(right, HFlowContainer.new(), true, false)
	pbar.add_theme_constant_override("h_separation", 6)
	pbar.add_theme_constant_override("v_separation", 4)
	_inspect_play_btn = host._button(pbar, "Inspect Play log/saves", _inspect_play_modal)
	host._button(pbar, "Downloads", _show_downloads_modal)

	var foot = host._box(host._card(page, host.PANEL, 5, true, false), false, true, false, 6)
	_status_lbl = host._label(foot, "", host.SOFT, 12, true)
	_usage_lbl = host._label(foot, "", host.MINT, 12, false)
	_usage_lbl.hide()

	_audio_player = AudioStreamPlayer.new()
	var gen := AudioStreamGenerator.new()
	gen.mix_rate = 44100.0
	gen.buffer_length = 0.25
	_audio_player.stream = gen
	add_child(_audio_player)

	_watch_audio_player = AudioStreamPlayer.new()
	_watch_audio_player.finished.connect(_on_watch_audio_finished)
	add_child(_watch_audio_player)

	_watch = FreeWatch.new()
	_watch.state_changed.connect(_sync_watch_ui)
	visibility_changed.connect(func(): if _watch: _watch.set_panel_visible(is_visible_in_tree()))

	var init_res := FreeMake.init_project(project_dir)
	var ready := false
	if not init_res.ok:
		_set_status(str(init_res.error), host.RED)
	else:
		_last_play_outputs = FreeMake.inspect_play_outputs(project_dir)
		overlay = FreeMake.resume_overlay(project_dir)
		var av := Sandbox.available()
		if not av.ok:
			_set_status(av.error, host.RED)
		else:
			ready = true
	_refresh_all()
	_apply_watch_layout()
	if _watch != null:
		_watch.attach_workspace(self, project_dir, overlay, false)
	if ready:
		await _reindex()
		if not is_instance_valid(self) or not is_inside_tree() or _closing:
			return
		if not cancel_requested:
			_set_status("Ready in closed Linux bubblewrap box (%s)." % project_dir)
			if _watch != null and not overlay.is_empty():
				_watch.attach_workspace(self, project_dir, overlay, true)

func _process(dt: float) -> void:
	if _watch != null:
		var vis := is_visible_in_tree()
		if _watch.panel_visible != vis:
			_watch.set_panel_visible(vis)
		if vis and _watch.enabled:
			_watch.tick(dt)
		if _wheel_pending_ms > 0 and Time.get_ticks_msec() >= _wheel_pending_ms:
			_wheel_pending_ms = 0
			if _watch.enabled:
				var vt := Index.view_target(index_data, selected_item) if not selected_item.is_empty() else ""
				_watch.request_manual_orbit(view_yaw, view_pitch, view_dist, vt)
			elif not busy and not _view_busy:
				_refresh_view()
	if _play_handle.is_empty(): return
	var pid := int(_play_handle.get("pid", -1))
	Sandbox.poll_play_audio(_play_handle, _audio_pb)
	if pid <= 0 or not OS.is_process_running(pid):
		_finish_play()

func close_board() -> void:
	if _closing: return
	_closing = true
	if busy or _view_busy or _play_waiting:
		_on_stop()
		_set_status("Stopping before closing. Unapplied changes are kept.", host.AMBER)
	while busy or _view_busy or _play_waiting:
		await get_tree().process_frame
	_stop_watch_audio()
	if _watch != null:
		_watch.dispose()
	if not _play_handle.is_empty():
		_finish_play()
	if host and host.get("free_board") == self:
		host.free_board = null
	queue_free()

func _apply_watch_layout() -> void:
	var watch_on := _watch != null and _watch.enabled
	if _left_card:
		_left_card.custom_minimum_size.x = 132 if watch_on else 220
	if _right_card:
		_right_card.custom_minimum_size.x = 176 if watch_on else 270
	if _view_card:
		_view_card.size_flags_stretch_ratio = 5.0 if watch_on else 1.0
	if _chat_card:
		_chat_card.size_flags_stretch_ratio = 1.0
	if _chat_log:
		_chat_log.custom_minimum_size.y = 38 if watch_on else 120
	if _prompt_edit:
		_prompt_edit.custom_minimum_size.y = 30 if watch_on else 66
	if _view_rect and not watch_on:
		_view_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED

func _toggle_watch() -> void:
	if _watch == null: return
	_watch.set_enabled(not _watch.enabled)
	if not _watch.enabled:
		_stop_watch_audio()
		if _watch_overlay: _watch_overlay.update_overlay([], "", "")
		_text_preview_box.hide()
		_audio_preview_box.hide()
		_view_rect.show()
	_apply_watch_layout()
	_sync_watch_ui()

func _on_follow() -> void:
	if _watch == null: return
	_watch.resume_following()

func _sync_watch_ui() -> void:
	if _watch == null: return
	if _watch_btn:
		_watch_btn.text = "Watch: On" if _watch.enabled else "Watch: Off"
		host._style_button(_watch_btn, _watch.enabled)
	if _follow_btn:
		_follow_btn.visible = _watch.enabled and not _watch.following
	if not _watch.enabled:
		return
	if not _watch.last_view_result.is_empty():
		last_view = _watch.last_view_result
	view_yaw = _watch.view_yaw
	view_pitch = _watch.view_pitch
	if _watch.view_dist > 0.0:
		view_dist = _watch.view_dist
	var mode := _watch.active_mode
	if mode == "text":
		_stop_watch_audio()
		_view_rect.hide()
		_audio_preview_box.hide()
		_text_preview_box.show()
		_text_preview_hdr.text = "%s  (%s)" % [_watch.current_label, _watch.preview_file]
		BoxIO.show_plain_text(_text_preview_lbl, _watch.preview_text)
		_view_hint.text = "Watching · %s" % _watch.current_label
	elif mode == "audio":
		_view_rect.hide()
		_text_preview_box.hide()
		_audio_preview_box.show()
		_audio_preview_hdr.text = _watch.current_label
		_sync_audio_tracks()
		_view_hint.text = "Watching · %s" % _watch.current_label
	else:
		_stop_watch_audio()
		_text_preview_box.hide()
		_audio_preview_box.hide()
		_view_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED if mode == "3d" else TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		_view_rect.show()
		if _watch.current_texture != null:
			_view_rect.texture = _watch.current_texture
		if _watch_overlay:
			_watch_overlay.update_overlay(_watch.current_highlight_rect, _watch.current_label, _watch.quiet_notice)
		if not _watch.quiet_notice.is_empty():
			_view_hint.text = _watch.quiet_notice
		elif not _watch.following:
			var pending_lbl := str(_watch.latest_focus.get("label", ""))
			_view_hint.text = "Camera paused (click Follow to resume)%s" % ((" · Model: " + pending_lbl) if not pending_lbl.is_empty() else "")
		elif not _watch.current_label.is_empty():
			_view_hint.text = "Watching · %s · drag to take camera" % _watch.current_label

func _sync_audio_tracks() -> void:
	if _audio_track_pick == null or _watch == null: return
	var tracks: Array = _watch.preview_audio_files
	var same := _audio_track_pick.item_count == tracks.size()
	if same:
		for i in tracks.size():
			if _audio_track_pick.get_item_text(i) != str(tracks[i].name):
				same = false
				break
	if not same:
		_stop_watch_audio()
		_audio_track_pick.clear()
		for tr in tracks:
			_audio_track_pick.add_item(str(tr.name))
		if tracks.size() > 0:
			_audio_track_pick.select(0)
			_audio_status_lbl.text = "%d sound file(s) ready (%s). Press Play to listen." % [tracks.size(), str(tracks[0].full)]

func _toggle_watch_audio() -> void:
	if _watch_audio_player == null or _watch == null: return
	if _watch_audio_player.playing:
		_stop_watch_audio()
		return
	var idx := maxi(0, _audio_track_pick.selected) if _audio_track_pick else 0
	var dec := _watch.load_audio_track(idx)
	if not dec.get("ok", false):
		_audio_status_lbl.text = str(dec.get("error", "Could not decode audio."))
		return
	_watch_audio_player.stream = dec.stream
	_watch_audio_player.play()
	_audio_play_btn.text = "■ Stop"
	_audio_status_lbl.text = "Playing %s (%.1fs)" % [_audio_track_pick.get_item_text(idx), float(dec.get("length", 0.0))]

func _stop_watch_audio() -> void:
	if _watch_audio_player and _watch_audio_player.playing:
		_watch_audio_player.stop()
	if _audio_play_btn:
		_audio_play_btn.text = "▶ Play"

func _on_watch_audio_finished() -> void:
	if _audio_play_btn:
		_audio_play_btn.text = "▶ Play"

func _set_status(msg: String, color: Color = Color.TRANSPARENT) -> void:
	if _status_lbl == null: return
	_status_lbl.text = msg
	host._font(_status_lbl, 12, host.SOFT if color == Color.TRANSPARENT else color)

func _choose_project_dir() -> void:
	if busy or _view_busy: return
	var d := FileDialog.new()
	d.access = FileDialog.ACCESS_FILESYSTEM
	d.file_mode = FileDialog.FILE_MODE_OPEN_DIR
	d.title = "Choose free-made game folder"
	add_child(d)
	d.dir_selected.connect(func(p):
		project_dir = p
		FreeMake.init_project(project_dir)
		overlay = FreeMake.resume_overlay(project_dir)
		_last_play_outputs = FreeMake.inspect_play_outputs(project_dir)
		index_data = {}
		selected_item = ""
		last_view = {}
		if _watch != null: _watch.reset_project()
		_refresh_all()
		if _watch != null:
			_watch.attach_workspace(self, project_dir, overlay, false)
		_on_refresh()
	)
	d.visibility_changed.connect(func(): if not d.visible: d.queue_free())
	d.popup_centered_ratio(0.7)

func _choose_attachment() -> void:
	var d := FileDialog.new()
	d.access = FileDialog.ACCESS_FILESYSTEM
	d.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	d.filters = PackedStringArray(["*.png,*.jpg,*.jpeg,*.webp ; Reference pictures"])
	d.title = "Attach reference picture"
	add_child(d)
	d.file_selected.connect(func(p):
		pending_attachments.append(p)
		_update_attach_label()
	)
	d.visibility_changed.connect(func(): if not d.visible: d.queue_free())
	d.popup_centered_ratio(0.7)

func _toggle_send_view() -> void:
	if last_view.is_empty() or not last_view.get("ok", false):
		_set_status("Refresh the 3D view first before attaching it.", host.AMBER)
		return
	attach_view_next = not attach_view_next
	host._style_button(_send_view_btn, attach_view_next)
	_update_attach_label()

func _update_attach_label() -> void:
	var parts := PackedStringArray()
	if attach_view_next: parts.append("Current 3D view attached")
	if not pending_attachments.is_empty():
		parts.append("%d reference picture(s)" % pending_attachments.size())
	_attach_lbl.text = " · ".join(parts)

func _refresh_all(sandbox_index: Dictionary = {}) -> void:
	var dirs := FreeMake.layout(project_dir)
	var upper := str(overlay.get("upper", ""))
	if not sandbox_index.is_empty():
		index_data = sandbox_index
	else:
		# Without a new probe, keep the items the last one saw the game create in code.
		var rt := Index.merge_runtime_snapshots(index_data.get("runtime_items", []), _last_play_outputs.get("runtime_items", []))
		index_data = Index.index_project(dirs.game, upper, rt, index_data.get("sandbox_scenes", {}))
	_title_lbl.text = "/ %s (%s)" % [str(index_data.get("title", "Free-made game")), project_dir.get_file()]
	_populate_tree()
	_render_chat()
	_render_details()
	_refresh_ai_header()
	_update_controls()

# Boot the game in the sandbox so items it creates in code stay tracked.
func _reindex() -> void:
	_view_busy = true
	_update_controls()
	_set_status("Finding every item in the game...")
	var dirs := FreeMake.layout(project_dir)
	var opts := {"cancelled": func(): return cancel_requested}
	if overlay.is_empty():
		opts.godot_cache_dir = dirs.godot_cache
	else:
		opts.overlay_work = overlay.work
	var idx := await Index.index_project_sandboxed(self, dirs.game, str(overlay.get("upper", "")), _last_play_outputs.get("runtime_items", []), opts)
	_view_busy = false
	_refresh_all({} if cancel_requested else idx)
	if cancel_requested:
		_set_status("Stopped.", host.AMBER)

func _on_refresh() -> void:
	if busy or _view_busy: return
	cancel_requested = false
	await _reindex()
	await _refresh_view(false)

func _open_ai_setup() -> void:
	if busy or _view_busy or host == null: return
	if host.has_method("_ai_setup"): host._ai_setup()

func _refresh_ai_header() -> void:
	var active: String = host._configured_provider() if (host and host.has_method("_configured_provider")) else ""
	if _ai_btn:
		if active == "chatgpt":
			var slug := str(host.model.plan_account.selected)
			_ai_btn.text = "AI: ChatGPT · " + slug if slug else "AI: ChatGPT"
		elif active == "venice":
			_ai_btn.text = "AI: Venice · " + str(host.ai_model)
		elif active == "claude":
			_ai_btn.text = "AI: Claude · " + str(host.ai_model)
		elif active == "gemini":
			_ai_btn.text = "AI: Gemini · " + str(host.ai_model)
		elif active in ["ollama", "gguf", "local"]:
			_ai_btn.text = "AI: " + (str(host.ai_model) if not str(host.ai_model).is_empty() else active)
		else:
			_ai_btn.text = "AI setup"
	if _usage_lbl:
		var vu := FreeMake.summarize_venice_usage(FreeMake.load_chat(project_dir))
		var show_venice := active == "venice" or bool(vu.get("has_venice", false))
		_usage_lbl.visible = show_venice
		if show_venice:
			_usage_lbl.text = FreeMake.format_venice_usage(vu)

func _populate_tree() -> void:
	_item_tree.clear()
	var root_it := _item_tree.create_item()
	var whole := _item_tree.create_item(root_it)
	whole.set_text(0, "Whole game")
	whole.set_metadata(0, "")
	if selected_item.is_empty(): whole.select(0)
	var items: Dictionary = index_data.get("items", {})
	var ids: Array = items.keys()
	ids.sort()
	for id in ids:
		var it: Dictionary = items[id]
		var row := _item_tree.create_item(root_it)
		var lbl := str(it.get("name", id))
		if int(it.get("runtime_count", 0)) > 1:
			lbl += " ×%d" % int(it.runtime_count)
		if it.get("auto_id", false):
			lbl += " [auto]"
		row.set_text(0, lbl)
		row.set_metadata(0, id)
		if id == selected_item: row.select(0)

func _on_tree_selected() -> void:
	var sel := _item_tree.get_selected()
	if sel == null: return
	selected_item = str(sel.get_metadata(0))
	_render_details()

func _render_chat() -> void:
	var rows := FreeMake.load_chat(project_dir)
	if rows.is_empty():
		BoxIO.show_plain_text(_chat_log, "No messages yet. Describe the game you want to build, or attach reference pictures.\n")
		return
	var chunks := PackedStringArray()
	for row in rows:
		var role := str(row.get("role", ""))
		if role == "tool_results": continue
		var shown := str(row.get("display_text", row.get("text", ""))).strip_edges()
		if shown.is_empty(): continue
		var who := "Summary" if bool(row.get("summary", false)) else ("You" if role == "user" else ("Grove" if role == "status" else "Model"))
		var tag := (" [" + str(row.item) + "]") if not str(row.get("item", "")).is_empty() else ""
		chunks.append("%s%s:\n%s\n\n" % [who, tag, shown])
	BoxIO.show_plain_text(_chat_log, "".join(chunks))

func _render_details() -> void:
	var lines := PackedStringArray()
	var items: Dictionary = index_data.get("items", {})
	if selected_item.is_empty() or not items.has(selected_item):
		lines.append("Scope: Whole game\nMain scene: %s\nFiles: %d\nItems: %d\n" % [
			str(index_data.get("main_scene", "(none yet)")),
			index_data.get("files", []).size(),
			items.size()
		])
	else:
		var it: Dictionary = items[selected_item]
		lines.append("Item: %s (%s)\nKind: %s\nScene: %s\n" % [
			str(it.get("name", selected_item)), selected_item, str(it.get("kind", "")), str(it.get("scene", ""))
		])
		var anims: Array = it.get("animations", [])
		if not anims.is_empty():
			lines.append("Animations: %s\n" % ", ".join(anims))
		if not str(it.get("creator", "")).is_empty():
			lines.append("Created by: %s\n" % str(it.creator))
		if it.get("relations") is Dictionary and not it.relations.is_empty():
			lines.append("Relations: %s\n" % JSON.stringify(it.relations))
		lines.append("Files (%d):\n  %s\n" % [it.files.size(), "\n  ".join(it.files)])
	if not overlay.is_empty():
		var d := FreeMake.diff_overlay(project_dir, overlay, selected_item, index_data)
		lines.append("\n--- UNAPPLIED CHANGES (%s) ---\n" % str(d.get("total_human", "0 B")))
		if not d.get("unsafe_names", []).is_empty():
			lines.append("BLOCKED unsafe filenames: %s\n" % ", ".join(d.unsafe_names))
		if not d.get("oversized", []).is_empty():
			var lnames := PackedStringArray()
			for ov_item in d.oversized.slice(0, 5):
				if ov_item is Dictionary:
					lnames.append("%s (%s)" % [str(ov_item.rel), FreeMake._fmt_bytes(int(ov_item.bytes))])
			lines.append("Large files (>64 MiB — Apply will ask to confirm): %s\n" % ", ".join(lnames))
		lines.append("In scope (%d): %s\n" % [d.selected_changed.size(), ", ".join(d.selected_changed) if not d.selected_changed.is_empty() else "(none)"])
		if not d.other_changed.is_empty():
			lines.append("OTHER FILES CHANGED (%d): %s\n" % [d.other_changed.size(), ", ".join(d.other_changed)])
		if not d.get("working_summary", []).is_empty():
			lines.append("Working folders: %s\n" % ", ".join(d.working_summary))
		if not d.deleted.is_empty():
			lines.append("Deleted (%d): %s\n" % [d.deleted.size(), ", ".join(d.deleted)])
	var vu := FreeMake.summarize_venice_usage(FreeMake.load_chat(project_dir))
	if bool(vu.get("has_venice", false)):
		lines.append("\n%s\n" % FreeMake.format_venice_usage(vu))
	BoxIO.show_plain_text(_details_lbl, "".join(lines))

func _update_controls() -> void:
	var has_ov := not overlay.is_empty()
	var playing := not _play_handle.is_empty()
	var active := busy or _view_busy or _play_waiting
	if _ai_btn: _ai_btn.disabled = active
	_send_btn.disabled = active
	_stop_btn.visible = active
	_apply_btn.disabled = active or playing or not has_ov
	_discard_btn.disabled = active or not has_ov
	_undo_btn.disabled = active or playing or has_ov
	_redo_btn.disabled = active or playing or has_ov
	_export_btn.disabled = active or playing
	if _inspect_play_btn: _inspect_play_btn.disabled = playing
	_play_btn.text = "■ Stop Play" if playing else ("■ Cancel Play" if _play_waiting else "▶ Play")

func _orbit(dyaw: float, dpitch: float, ddist: float) -> void:
	view_yaw = fmod(view_yaw + dyaw + 360.0, 360.0)
	view_pitch = clampf(view_pitch + dpitch, -55.0, 80.0)
	if ddist != 0.0: view_dist = maxf(0.0, view_dist + ddist)
	if _watch != null and _watch.enabled and (busy or not _watch.last_good_view.is_empty()):
		var vt := Index.view_target(index_data, selected_item) if not selected_item.is_empty() else ""
		_watch.request_manual_orbit(view_yaw, view_pitch, view_dist, vt)
		return
	if busy or _view_busy: return
	_refresh_view()

func _refresh_view(reset_cancel: bool = true) -> void:
	if busy or _view_busy: return
	if not reset_cancel and cancel_requested: return
	var dirs := FreeMake.layout(project_dir)
	var upper := str(overlay.get("upper", ""))
	if not FileAccess.file_exists(dirs.game.path_join("project.godot")) and (upper.is_empty() or not FileAccess.file_exists(upper.path_join("project.godot"))):
		_view_hint.text = "No Godot project yet. Send a prompt below to build one."
		return
	_view_busy = true
	if reset_cancel:
		cancel_requested = false
	_update_controls()
	_set_status("Rendering safe 3D view inside bwrap...")
	var ropts := {
		"out_dir": dirs.root.path_join("views/latest"),
		"target": Index.view_target(index_data, selected_item),
		"yaw": view_yaw,
		"pitch": view_pitch,
		"dist": view_dist,
		"frames": 10,
		"godot_cache_dir": dirs.godot_cache,
		"cancelled": func(): return cancel_requested
	}
	if not overlay.is_empty():
		ropts.base_dir = dirs.game
		ropts.overlay_upper = overlay.upper
		ropts.overlay_work = overlay.work
	else:
		ropts.game_dir = dirs.game
	var res := await Index.render_view(self, ropts)
	_view_busy = false
	_update_controls()
	if res.get("cancelled", false) or cancel_requested:
		_view_hint.text = "3D view stopped."
		_set_status("Stopped.", host.AMBER)
		return
	last_view = res
	if res.ok and not res.png_bytes.is_empty():
		var img := Image.new()
		if img.load_png_from_buffer(res.png_bytes) == OK:
			_view_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
			_view_rect.texture = ImageTexture.create_from_image(img)
		var perf: Dictionary = res.meta.get("perf", {}) if res.get("meta") is Dictionary else {}
		var pstr := (" · %.1f FPS · %d tris" % [float(perf.get("fps", 0.0)), int(perf.get("triangles", 0))]) if not perf.is_empty() else ""
		var sw := bool(perf.get("software_renderer", false))
		if sw:
			pstr += " · software renderer"
		_view_hint.text = "Safe 3D view · %d items clickable · yaw %d° pitch %d°%s" % [res.items.size(), roundi(view_yaw), roundi(view_pitch), pstr]
		if sw:
			_set_status("View updated using software renderer (%s) — graphics card was not used." % str(perf.get("adapter", "unknown")), host.AMBER)
		else:
			_set_status("View updated.")
	else:
		_view_hint.text = "Could not render view: " + str(res.get("error", ""))
		_set_status(str(res.get("error", "View failed.")), host.AMBER)

func _pick_view_item(click_pos: Vector2) -> void:
	if last_view.is_empty() or not last_view.get("ok", false) or _view_rect.texture == null:
		return
	var tex_sz := _view_rect.texture.get_size()
	var rect_sz := _view_rect.size
	if tex_sz.x <= 0 or tex_sz.y <= 0 or rect_sz.x <= 0 or rect_sz.y <= 0: return
	var covered := _view_rect.stretch_mode == TextureRect.STRETCH_KEEP_ASPECT_COVERED
	var sc := maxf(rect_sz.x / tex_sz.x, rect_sz.y / tex_sz.y) if covered else minf(rect_sz.x / tex_sz.x, rect_sz.y / tex_sz.y)
	var drawn := tex_sz * sc
	var off := (rect_sz - drawn) * 0.5
	var local: Vector2 = (click_pos - off) / sc
	if local.x < 0 or local.y < 0 or local.x > tex_sz.x or local.y > tex_sz.y: return
	var picked := Index.pick_item(last_view.get("items", []), local)
	if not picked.is_empty():
		var item_id := Index.resolve_view_item(index_data, picked)
		if item_id.is_empty():
			_set_status("%s is not a tracked item yet." % str(picked.get("name", "")), host.AMBER)
			return
		selected_item = item_id
		_populate_tree()
		_render_details()
		_set_status("Selected %s (%s)." % [str(picked.get("name", selected_item)), selected_item], host.MINT)

func _on_view_click(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_WHEEL_UP and event.pressed:
			if _watch != null and _watch.enabled: _watch.stop_following()
			var cur_d := view_dist if view_dist > 0.0 else float(last_view.get("meta", {}).get("camera", {}).get("dist", 8.0))
			view_dist = maxf(1.5, cur_d * 0.85)
			_wheel_pending_ms = Time.get_ticks_msec() + 140
			_view_hint.text = "Manual camera · zoom %.1f" % view_dist
			return
		if event.button_index == MOUSE_BUTTON_WHEEL_DOWN and event.pressed:
			if _watch != null and _watch.enabled: _watch.stop_following()
			var cur_d := view_dist if view_dist > 0.0 else float(last_view.get("meta", {}).get("camera", {}).get("dist", 8.0))
			view_dist = clampf(cur_d * 1.18, 1.5, 80.0)
			_wheel_pending_ms = Time.get_ticks_msec() + 140
			_view_hint.text = "Manual camera · zoom %.1f" % view_dist
			return
		if event.button_index in [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT]:
			if event.pressed:
				_drag_active = true
				_drag_moved = false
				_drag_start = event.position
				_drag_last = event.position
				if event.button_index == MOUSE_BUTTON_LEFT:
					_pick_view_item(event.position)
				return
			else:
				var was_drag := _drag_moved
				_drag_active = false
				_drag_moved = false
				if was_drag:
					if _watch != null and _watch.enabled:
						var vt := Index.view_target(index_data, selected_item) if not selected_item.is_empty() else ""
						_watch.request_manual_orbit(view_yaw, view_pitch, view_dist, vt)
					elif not busy and not _view_busy:
						_refresh_view()
					return
	elif event is InputEventMouseMotion and _drag_active:
		var delta: Vector2 = event.position - _drag_last
		_drag_last = event.position
		if not _drag_moved and event.position.distance_to(_drag_start) >= 6.0:
			_drag_moved = true
			if _watch != null and _watch.enabled:
				_watch.stop_following()
		if _drag_moved:
			view_yaw = fmod(view_yaw - delta.x * 0.45 + 360.0, 360.0)
			view_pitch = clampf(view_pitch + delta.y * 0.35, -55.0, 80.0)
			_view_hint.text = "Manual camera · yaw %d° pitch %d° (release to render)" % [roundi(view_yaw), roundi(view_pitch)]

func _internet_enabled() -> bool:
	return bool(host.model.internet_access) if (host and host.get("model")) else Sandbox.load_internet_enabled()

func _on_send() -> void:
	if busy or _view_busy: return
	var text := _prompt_edit.text.strip_edges()
	if text.is_empty(): return
	if overlay.is_empty():
		var ov := FreeMake.open_overlay(project_dir)
		if not ov.ok:
			_set_status(str(ov.error), host.RED)
			return
		overlay = ov
	busy = true
	cancel_requested = false
	_prompt_edit.clear()
	_update_controls()
	if _watch != null:
		_watch.begin_build(self, project_dir, overlay)
	var turn_opts := {
		"selected_item": selected_item,
		"attachments": pending_attachments.duplicate(),
		"internet": _internet_enabled(),
		"provider_context_limit": int(host.model.context_limit) if (host and host.get("model") and int(host.model.get("context_limit")) > 0) else 0,
		"cancelled": func(): return cancel_requested,
		"notify": func(m): _set_status(m, host.AMBER),
		"on_chat": func(): _render_chat(); _render_details(); _refresh_ai_header(),
		"on_step": func(ev): if _watch != null: _watch.on_step(ev)
	}
	if ask_tools_override.is_valid():
		turn_opts.ask_tools = ask_tools_override
	elif not ask_override.is_valid() and host and host.get("model") and host.model.supports_free_tools():
		turn_opts.ask_tools = func(sys: String, turns: Array, tools: Array) -> Dictionary:
			_active_call = ModelJobs.make_call(host.model.text_delta.emit, host.model.thinking_delta.emit)
			_active_call.build_id = overlay.id
			var res: Dictionary = await host.model.ask_free_tools(sys, turns, tools, host.ai_model, _active_call)
			_active_call = {}
			return res
		turn_opts.compact_tools = func(sys: String, turns: Array, tools: Array) -> Dictionary:
			_active_call = ModelJobs.make_call(host.model.text_delta.emit, host.model.thinking_delta.emit)
			var res: Dictionary = await host.model.compact_free_tools(sys, turns, tools, host.ai_model, _active_call)
			_active_call = {}
			return res
	else:
		turn_opts.ask = ask_override if ask_override.is_valid() else func(sys: String, prompt: String, imgs: Array) -> Dictionary:
			_active_call = ModelJobs.make_call(host.model.text_delta.emit, host.model.thinking_delta.emit)
			var res: Dictionary = await host.model.ask_free(sys, prompt, imgs, host.ai_model, {}, _active_call)
			_active_call = {}
			return res
	if attach_view_next and last_view.get("ok", false):
		turn_opts.sent_view = {
			"png_bytes": last_view.png_bytes,
			"scene": str(last_view.get("meta", {}).get("scene", "")),
			"frame": int(last_view.get("meta", {}).get("frame", 0)),
			"camera": {"yaw": view_yaw, "pitch": view_pitch, "dist": view_dist, "target": selected_item}
		}
	var sent_view_next := attach_view_next
	pending_attachments.clear()
	attach_view_next = false
	host._style_button(_send_view_btn, false)
	_update_attach_label()

	var res := await FreeMake.run_turn(self, project_dir, overlay, text, turn_opts)
	if not is_instance_valid(self) or not is_inside_tree():
		return
	busy = false
	if res.get("unsent", false):
		_prompt_edit.text = text
		pending_attachments = turn_opts.attachments
		attach_view_next = sent_view_next
		host._style_button(_send_view_btn, attach_view_next)
		_update_attach_label()
	var stopped: bool = bool(res.get("cancelled", false)) or cancel_requested
	if stopped:
		_set_status("Stopped.", host.AMBER)
	elif res.get("paused_refusal", false):
		_set_status("Build paused — see the provider's message in chat to adjust what you ask or continue.", host.AMBER)
	elif not res.get("ok", false):
		_set_status(str(res.get("error", "Model turn failed.")), host.RED)
	elif res.get("asked_user", false):
		_set_status("Model asked a question in chat. Reply below to continue.", host.MINT)
	else:
		_set_status("Model finished (%d step(s)). Review changes on the right, keep chatting, or click Apply." % int(res.get("steps", 1)), host.MINT)
	var idx: Dictionary = res.get("index", {})
	if not res.get("ok", false):
		# A stopped or failed turn has no full probe; keep the known code-made items.
		if not idx.get("runtime_items", []).is_empty():
			index_data.runtime_items = idx.runtime_items
		idx = {}
	_refresh_all(idx)
	if not stopped and res.get("ok", false) and not res.get("asked_user", false):
		var watch_handled := _watch != null and _watch.enabled and (_watch.is_render_busy() or not _watch.last_good_view.is_empty())
		if not watch_handled:
			await _refresh_view(false)

func _on_stop() -> void:
	cancel_requested = true
	if _watch != null:
		_watch.cancel_pending()
	if host and host.get("model"):
		if not _active_call.is_empty() and host.model.has_method("cancel_call"):
			host.model.cancel_call(_active_call)
		host.model.cancel_request()

func _on_apply(allow_large: bool = false) -> void:
	if busy or _view_busy or overlay.is_empty(): return
	var res := FreeMake.apply_overlay(project_dir, overlay, "Edit " + (selected_item if selected_item else "game"), {"allow_large_files": allow_large})
	if res.get("needs_confirm_large", false):
		var dlg := ConfirmationDialog.new()
		dlg.title = "Confirm large files"
		dlg.ok_button_text = "Apply anyway"
		var lines := PackedStringArray([str(res.error), ""])
		for ov_item in res.get("oversized", []):
			if ov_item is Dictionary:
				lines.append("  %s (%s)" % [str(ov_item.rel), FreeMake._fmt_bytes(int(ov_item.bytes))])
		dlg.dialog_text = "\n".join(lines)
		add_child(dlg)
		dlg.confirmed.connect(func(): _on_apply(true))
		dlg.visibility_changed.connect(func(): if not dlg.visible: dlg.queue_free())
		dlg.popup_centered(Vector2i(520, 220))
		return
	if not res.ok:
		_set_status(str(res.error), host.RED)
		return
	overlay = {}
	_view_busy = true
	cancel_requested = false
	_update_controls()
	_set_status("Applied revision %d. Updating read-only import cache..." % int(res.rev), host.MINT)
	await _sync_imports()
	await _reindex()
	if not cancel_requested and _play_handle.is_empty():
		await _refresh_view(false)
		_set_status("Saved revision %d." % int(res.rev), host.MINT)
	elif cancel_requested:
		_set_status("Saved revision %d (preview stopped)." % int(res.rev), host.AMBER)

func _sync_imports() -> Dictionary:
	_importing = true
	var res := await FreeMake.sync_game_imports(self, project_dir, func(): return cancel_requested)
	_importing = false
	return res

func _on_discard() -> void:
	if busy or _view_busy or overlay.is_empty(): return
	var dlg := ConfirmationDialog.new()
	dlg.title = "Discard unapplied changes?"
	dlg.ok_button_text = "Discard changes"
	dlg.dialog_text = "This permanently deletes every unapplied change to this game. Your applied game and chat stay."
	add_child(dlg)
	dlg.confirmed.connect(_discard_confirmed)
	dlg.visibility_changed.connect(func(): if not dlg.visible: dlg.queue_free())
	dlg.popup_centered(Vector2i(460, 160))

func _discard_confirmed() -> void:
	if busy or _view_busy or overlay.is_empty(): return
	FreeMake.discard_overlay(overlay)
	overlay = {}
	if _watch != null: _watch.reset_project()
	_refresh_all()
	_on_refresh()
	_set_status("Discarded unapplied overlay changes.")

func _on_undo() -> void:
	if busy or _view_busy: return
	var res := FreeMake.undo(project_dir)
	if not res.ok:
		_set_status(str(res.error), host.AMBER)
		return
	_view_busy = true
	cancel_requested = false
	_update_controls()
	await _sync_imports()
	await _reindex()
	if not cancel_requested and _play_handle.is_empty():
		await _refresh_view(false)
	if _play_handle.is_empty():
		_set_status("Undid revision %d." % int(res.rev), host.MINT)

func _on_redo() -> void:
	if busy or _view_busy: return
	var res := FreeMake.redo(project_dir)
	if not res.ok:
		_set_status(str(res.error), host.AMBER)
		return
	_view_busy = true
	cancel_requested = false
	_update_controls()
	await _sync_imports()
	await _reindex()
	if not cancel_requested and _play_handle.is_empty():
		await _refresh_view(false)
	if _play_handle.is_empty():
		_set_status("Redid revision %d." % int(res.rev), host.MINT)

func _toggle_play() -> void:
	if not _play_handle.is_empty():
		_finish_play()
		return
	if _play_waiting:
		_play_waiting = false
		_play_wait_id += 1
		_update_controls()
		_set_status("Play cancelled.", host.AMBER)
		return
	if _importing or _imports_dirty:
		_play_wait_id += 1
		var my_wait := _play_wait_id
		_play_waiting = true
		_update_controls()
		_set_status("Waiting for game files to finish importing before starting Play...", host.AMBER)
		if _importing:
			while _importing and _play_waiting and _play_wait_id == my_wait and not cancel_requested and not _closing:
				await get_tree().process_frame
		else:
			var own_busy := not _view_busy
			if own_busy:
				_view_busy = true
				if not busy: cancel_requested = false
				_update_controls()
			await _sync_imports()
			if own_busy: _view_busy = false
		var still_mine := _play_waiting and _play_wait_id == my_wait and not cancel_requested and not _closing and not _imports_dirty
		if _play_wait_id == my_wait:
			_play_waiting = false
		_update_controls()
		if not still_mine:
			if _play_wait_id == my_wait and not _closing:
				_set_status("Stopped." if cancel_requested else "Play cancelled.", host.AMBER)
			return
	var dirs := FreeMake.layout(project_dir)
	var res := Sandbox.start_play({
		"game_dir": dirs.game,
		"godot_cache_dir": dirs.godot_cache,
		"save_dir": dirs.saves,
		"log_path": str(dirs.logs).path_join("play.log"),
		"internet": _internet_enabled()
	})
	if not res.ok:
		_set_status(str(res.error), host.RED)
		return
	_play_handle = res
	_audio_player.play()
	_audio_pb = _audio_player.get_stream_playback()
	_update_controls()
	var net_lbl := "public internet only" if bool(res.get("internet_active", false)) else "offline"
	_set_status("Playing in closed Linux bubblewrap box (read-only game, piped audio, clipboard blocked, %s)." % net_lbl, host.MINT)

func _finish_play() -> void:
	var end_info := Sandbox.stop_play(_play_handle)
	_play_handle = {}
	_audio_player.stop()
	_audio_pb = null
	# Read Play's outputs ONCE strictly AFTER the Play box has stopped.
	_last_play_outputs = FreeMake.inspect_play_outputs(project_dir)
	_update_controls()
	_refresh_all()
	_set_status("Play ended (exit %d). Use 'Inspect Play log/saves' before sharing any play output with a model." % int(end_info.get("exit_code", 0)))

func _inspect_play_modal() -> void:
	if not _play_handle.is_empty():
		_set_status("Stop Play before inspecting Play logs or saves.", host.AMBER)
		return
	var info := FreeMake.inspect_play_outputs(project_dir)
	_last_play_outputs = info
	var dlg := ConfirmationDialog.new()
	dlg.title = "Inspect Play log & saves (review before sharing with model)"
	dlg.ok_button_text = "Insert log into chat draft"
	dlg.cancel_button_text = "Close"
	var box := VBoxContainer.new()
	var warn := Label.new()
	warn.text = "Review before sharing: Play's clipboard is blocked, and nothing from Play logs or saves is sent to a model unless you click 'Insert log into chat draft'."
	warn.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(warn)
	var txt := TextEdit.new()
	txt.editable = false
	txt.custom_minimum_size = Vector2(560, 260)
	txt.text = "Save files: %s\nRuntime items captured: %d\n\n--- Play log ---\n%s" % [
		", ".join(info.save_files) if not info.save_files.is_empty() else "(none)",
		info.runtime_items.size(),
		info.log if not info.log.is_empty() else "(empty)"
	]
	box.add_child(txt)
	dlg.add_child(box)
	add_child(dlg)
	dlg.confirmed.connect(func():
		_prompt_edit.text += ("\n" if not _prompt_edit.text.is_empty() else "") + "Play log I reviewed:\n" + info.log.right(4000)
	)
	dlg.visibility_changed.connect(func(): if not dlg.visible: dlg.queue_free())
	dlg.popup_centered(Vector2i(620, 380))

func _show_downloads_modal() -> void:
	var dirs := FreeMake.layout(project_dir)
	var dlg := AcceptDialog.new()
	dlg.title = "Downloads & unverified licenses"
	dlg.dialog_text = Fetch.credits_text(dirs.downloads)
	add_child(dlg)
	dlg.visibility_changed.connect(func(): if not dlg.visible: dlg.queue_free())
	dlg.popup_centered(Vector2i(600, 360))

func _open_export_confirm() -> void:
	var gate := FreeMake.export_game(project_dir, "", false)
	var dlg := ConfirmationDialog.new()
	dlg.title = "Confirm export (leaves Grove's sandbox)"
	dlg.ok_button_text = "Choose export folder..."
	var txt := str(gate.get("warning", "")) + "\n\nModel scripts (%d):\n" % gate.scripts.size()
	txt += ("\n".join(gate.scripts.slice(0, 30)) if not gate.scripts.is_empty() else "(none)")
	if gate.scripts.size() > 30: txt += "\n(+%d more)" % (gate.scripts.size() - 30)
	txt += "\n\nDownloaded files/packages: %d (check ASSET_CREDITS.txt before sharing)." % gate.downloads.size()
	dlg.dialog_text = txt
	add_child(dlg)
	dlg.confirmed.connect(func():
		var fd := FileDialog.new()
		fd.access = FileDialog.ACCESS_FILESYSTEM
		fd.file_mode = FileDialog.FILE_MODE_OPEN_DIR
		fd.title = "Choose parent folder for exported game"
		add_child(fd)
		fd.dir_selected.connect(func(parent_dir):
			var dest: String = parent_dir.path_join(Index.slugify(str(index_data.get("title", "grove_game"))) + "_export")
			var exp := FreeMake.export_game(project_dir, dest, true)
			if exp.ok: _set_status("Exported to %s (with ASSET_CREDITS.txt and PLAY_NOTICE.txt)." % exp.path, host.MINT)
			else: _set_status(str(exp.error), host.RED)
		)
		fd.visibility_changed.connect(func(): if not fd.visible: fd.queue_free())
		fd.popup_centered_ratio(0.7)
	)
	dlg.visibility_changed.connect(func(): if not dlg.visible: dlg.queue_free())
	dlg.popup_centered(Vector2i(620, 380))
