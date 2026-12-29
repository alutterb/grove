@tool
extends Control
## Studio overlay for whole-game free-making.
## Shows tracked items (from pure-text + sandboxed scene inspection), a safe
## sandbox-rendered 3D view with click-picking and one-click "Send view",
## persistent back-and-forth chat, separated Selected vs Other file diffs,
## Apply/Discard/Undo/Redo, sandboxed Play with piped StreamPeerUDS audio,
## an explicit inspection gate before sharing Play logs/saves with a model,
## and a confirmed Export dialog warning about unsandboxed player execution.

const GamesPage = preload("res://addons/grove/games_page.gd")
const BoxIO = preload("res://addons/grove/box_io.gd")
const Sandbox = preload("res://addons/grove/sandbox.gd")
const Fetch = preload("res://addons/grove/free_fetch.gd")
const Index = preload("res://addons/grove/free_index.gd")
const FreeMake = preload("res://addons/grove/free_make.gd")
const FreeWatch = preload("res://addons/grove/free_watch.gd")
const LiveView = preload("res://addons/grove/live_view.gd")
const CleanMap = preload("res://addons/grove/clean_map.gd")
const ModelJobs = preload("res://addons/grove/model_jobs.gd")
const FreeStream = preload("res://addons/grove/free_stream.gd")
const SAVE_NOTICE_MS := 10000
const WORK_SLEEP_USEC := 6900 # Godot's own frame sleep for an editor window in front

class WatchOverlay extends Control:
	var highlight_rect := []
	var badge_label := ""
	var quiet_note := ""
	var controls_hint := ""
	var view_focused := false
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

	func set_controls_hint(hint: String, focused: bool) -> void:
		if controls_hint == hint and view_focused == focused:
			return
		controls_hint = hint
		view_focused = focused
		queue_redraw()

	func _draw() -> void:
		if not is_visible_in_tree(): return
		var font := ThemeDB.fallback_font
		var tex: Texture2D = view_rect.texture if view_rect != null else null
		if view_focused:
			draw_rect(Rect2(Vector2(1.0, 1.0), Vector2(maxf(0.0, size.x - 2.0), maxf(0.0, size.y - 2.0))), Color(accent_color.r, accent_color.g, accent_color.b, 0.55), false, 2.0)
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
				if rw > 0.0 and rh > 0.0:
					mapped = Rect2(rx, ry, rw, rh).intersection(Rect2(Vector2.ZERO, rect_sz))
					has_box = mapped.has_area()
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
		var bottom_y := size.y - 8.0
		if not controls_hint.is_empty() and font != null and size.x >= 120.0:
			var fsz_h := 11
			var max_w := maxf(40.0, size.x - 36.0)
			var hsz := font.get_string_size(controls_hint, HORIZONTAL_ALIGNMENT_LEFT, -1, fsz_h)
			var pad_h := Vector2(8, 3)
			var bar_w := minf(hsz.x + pad_h.x * 2.0, size.x - 20.0)
			var bar_h := hsz.y + pad_h.y * 2.0
			var hpos := Vector2(10.0, maxf(8.0, bottom_y - bar_h))
			draw_rect(Rect2(hpos, Vector2(bar_w, bar_h)), Color(bg_color.r, bg_color.g, bg_color.b, 0.72), true)
			draw_string(font, hpos + Vector2(pad_h.x, pad_h.y + font.get_ascent(fsz_h)), controls_hint, HORIZONTAL_ALIGNMENT_LEFT, max_w, fsz_h, text_color if view_focused else soft_color)
			bottom_y = hpos.y - 4.0
		if not quiet_note.is_empty() and font != null:
			var fsz2 := 12
			var nsz := font.get_string_size(quiet_note, HORIZONTAL_ALIGNMENT_LEFT, -1, fsz2)
			var pad2 := Vector2(9, 4)
			var bar_sz := Vector2(minf(nsz.x + pad2.x * 2.0, size.x - 20.0), nsz.y + pad2.y * 2.0)
			var npos := Vector2(10.0, maxf(8.0, bottom_y - bar_sz.y))
			draw_rect(Rect2(npos, bar_sz), bg_color, true)
			draw_string(font, npos + Vector2(pad2.x, pad2.y + font.get_ascent(fsz2)), quiet_note, HORIZONTAL_ALIGNMENT_LEFT, maxf(40.0, size.x - 36.0), fsz2, soft_color)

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
var _idle_sleep_usec := 0 # the editor's frame sleep while _keep_pace replaces it, or 0
var _active_call := {}
var ask_override: Callable # Optional test hook replacing host.model.ask_free
var ask_tools_override: Callable # Optional test hook replacing host.model.ask_free_tools
var clean_map_naming_override: Callable # Optional stand-in for CleanMap Pass-2 naming

var _play_handle := {}
var _last_play_outputs := {"log": "", "save_files": [], "runtime_items": [], "visited_levels": []}
var _audio_player: AudioStreamPlayer
var _audio_pb: AudioStreamGeneratorPlayback
var _watch: FreeWatch
var _live_view: LiveView
var _watch_audio_player: AudioStreamPlayer
var _clean_map: CleanMap
var _selected_level_id := ""
var _manual_orbit := false

var _cam_pos := Vector3.ZERO
var _screen_id := "" # The screen item the view shows, or empty for the world.
var _pick_waiting := false # A picked screen, or the way back to the world, still has to load.
var _loaded_plan := {}
var _world_cam := {}
const PLAY_NOTE := "This screen appears during play; Play will show it."
var _cam_look := Vector3.ZERO
var _cam_ready := false
var _cam_speed := 8.0
var _cam_speed_custom := false
var _cam_scene_radius := 12.0
var _move_keys := {}
var _rmb_look := false
var _orbit_wait_seq := -1
var _live_refresh_waiting := false
var _live_refresh_done := false
var _live_refresh_ok := false
var _live_refresh_err := ""
var _live_refresh_level_err := ""
var _live_reload_needed := false
var _live_fail_reason := ""
var _last_pick_pos := Vector2.INF
var _last_pick_camera := {}
var _view_ids := {} # item -> the ID the loaded world gave it when it was clicked
var _live_world_rev := 0
var _was_visible := true

var _drag_active := false
var _drag_moved := false
var _drag_start := Vector2.ZERO
var _drag_last := Vector2.ZERO
var _wheel_pending_ms := 0
var _view_is_picture := false
var _stream: FreeStream = FreeStream.new()
var _chat_rows := []
var _step_changes := {}
var _pick_batch := {}
var _pick_map := {} # the map object _pick_batch was made for
var _pick_workers := 0
var _index_workers := 0
var _refresh_id := 0 # Only the newest item list may be shown.
var _chat_dirty := false
var _chat_last_render_ms := 0
var _chat_last_tick_sec := -1
var _chat_stick_to_bottom := true
var _chat_updating_scroll := false
var _chat_scroll_gen := 0

var _title_lbl: Label
var _ai_btn: Button
var _status_lbl: Label
var _last_status := ["", Color.TRANSPARENT]
var _notice_until_ms := 0
var _usage_lbl: Label
var _left_card: Control
var _right_card: Control
var _view_card: Control
var _chat_card: Control
var _item_tree: Tree
var _view_stage: Control
var _view_rect: TextureRect
var _watch_overlay: WatchOverlay
var _games: GamesPage
var _workspace: Control
var _drafts := {}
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
var _level_pick: OptionButton
var _view_hint: Label
var _loading: Label
var _retry_btn: Button
var _send_view_btn: Button
var _chat_log: RichTextLabel
var _target_lbl: Label
var _whole_btn: Button
var _prompt_edit: TextEdit
var _send_btn: Button
var _stop_btn: Button
var _attach_lbl: Label
var _details_lbl: RichTextLabel
var _rename_btn: Button
var _name_items_btn: Button
var _apply_btn: Button
var _discard_btn: Button
var _undo_btn: Button
var _redo_btn: Button
var _play_btn: Button
var _inspect_play_btn: Button
var _export_btn: Button

func open(editor, dir_path: String = "") -> void:
	host = editor
	mouse_filter = MOUSE_FILTER_STOP
	_workspace = host._card(self, host.INK, 10, true, true)
	_workspace.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	var page = host._box(_workspace, true, true, true, 6)

	var top = host._box(host._card(page, host.PANEL, 8, true, false), false, true, false, 6)
	host._label(top, "GROVE", host.MINT, 15)
	host._button(top, "Games", _request_games)
	_title_lbl = host._label(top, "", host.TEXT, 15, true)
	_ai_btn = host._button(top, "AI setup", _open_ai_setup, false, "Switch AI provider or model mid-build without losing unapplied changes")
	_undo_btn = host._button(top, "Undo", _on_undo)
	_redo_btn = host._button(top, "Redo", _on_redo)
	_play_btn = host._button(top, "▶ Play", _toggle_play, true, "Play inside Linux bubblewrap sandbox with piped audio")
	_export_btn = host._button(top, "Export...", _open_export_confirm)
	host.add_panels_button(top)

	var body = host._add(page, HSplitContainer.new(), true, true)
	# Left: tracked item list
	_left_card = host._card(body, host.PANEL, 8, false, true)
	_left_card.custom_minimum_size.x = 220
	var left = host._box(_left_card, true, true, true, 6)
	var ibar = host._box(left, false, true, false, 6)
	host._label(ibar, "ITEMS", host.MINT, 12, true)
	_name_items_btn = host._button(ibar, "Name items", func(): _request_names(_naming_ai(), true))
	_item_tree = host._add(left, Tree.new(), true, true)
	_item_tree.hide_root = true
	_item_tree.allow_reselect = true
	_item_tree.add_theme_color_override("font_color", host.TEXT)
	_item_tree.add_theme_color_override("font_selected_color", host.MINT)
	_item_tree.item_selected.connect(_on_tree_selected)
	# The tree refuses new rows while it handles the click that opens one.
	_item_tree.item_collapsed.connect(func(row): if not row.collapsed and _unfilled.has(row): _open_row.call_deferred(row))

	# Center: safe 3D view + back-and-forth chat (resizable split)
	var center = host._add(body, VSplitContainer.new(), true, true)
	_view_card = host._card(center, host.PANEL, 6, true, true)
	var view_box = host._box(_view_card, true, true, true, 4)
	var vbar = host._add(view_box, HFlowContainer.new(), true, false)
	vbar.add_theme_constant_override("h_separation", 5)
	host._label(vbar, "SAFE 3D VIEW", host.MINT, 12, true)
	_level_pick = host._add(vbar, OptionButton.new(), false, false)
	_level_pick.custom_minimum_size.x = 148
	_level_pick.tooltip_text = "Choose which level of the game to inspect in the closed 3D view"
	_level_pick.item_selected.connect(func(idx): select_level_by_id(str(_level_pick.get_item_metadata(idx))))
	_level_pick.hide()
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
	_view_stage.custom_minimum_size = Vector2(320, 180)
	_view_rect = TextureRect.new()
	_view_stage.add_child(_view_rect)
	_view_rect.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	_view_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_view_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_view_rect.clip_contents = true
	_view_rect.mouse_filter = Control.MOUSE_FILTER_STOP
	_view_rect.focus_mode = Control.FOCUS_CLICK
	_view_rect.gui_input.connect(_on_view_click)
	_view_rect.focus_entered.connect(_on_view_focus_changed)
	_view_rect.focus_exited.connect(_on_view_focus_changed)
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

	_loading = host._label(_view_stage, "", host.MINT, 16)
	_loading.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	_loading.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_loading.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_loading.hide()
	var hint_row = host._box(view_box, false, true)
	_view_hint = host._label(hint_row, "Click any item to select, drag to orbit camera, or chat below to build a game.", host.SOFT, 12, true)

	_retry_btn = host._button(hint_row, "Try again", _on_refresh, true)
	_retry_btn.hide()

	_chat_card = host._card(center, host.PANEL, 8, true, true)
	var chat_box = host._box(_chat_card, true, true, true, 6)
	var chat_head = host._box(chat_box, false, true, false, 6)
	host._label(chat_head, "CHAT", host.MINT, 12)
	_target_lbl = host._label(chat_head, "", host.TEXT, 12, true)
	_whole_btn = host._button(chat_head, "← Whole game", _chat_whole_game, false, "Chat about the whole game instead of the picked item")
	_whole_btn.hide()
	_chat_log = host._add(chat_box, RichTextLabel.new(), true, true)
	_chat_log.custom_minimum_size.y = 120
	_chat_log.bbcode_enabled = false
	_chat_log.selection_enabled = true
	# Godot 4.8 otherwise reuses the last drawn paragraph on resize after clear().
	_chat_log.scroll_following = true
	_chat_log.add_theme_color_override("default_color", host.TEXT)
	_chat_log.meta_clicked.connect(_on_chat_meta_clicked)
	_chat_log.gui_input.connect(_on_chat_gui_input)
	var chat_vsb := _chat_log.get_v_scroll_bar()
	if chat_vsb != null:
		chat_vsb.value_changed.connect(_on_chat_scroll_changed)
	_prompt_edit = host._add(chat_box, TextEdit.new(), true, false)
	host._entry(_prompt_edit)
	_prompt_edit.custom_minimum_size.y = 66
	_prompt_edit.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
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
	_rename_btn = host._button(dbar, "Rename", _on_rename_item, false, "Rename the selected item (your name always wins)")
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

	_live_view = LiveView.new()
	_live_view.attach(self)
	_live_view.selection_ready.connect(_on_selection_ready)
	_live_view.frame_ready.connect(_on_live_view_frame)
	_live_view.load_failed.connect(_on_live_view_failed)

	_watch = FreeWatch.new()
	_watch.set_live_view(_live_view)
	_watch.state_changed.connect(_sync_watch_ui)
	_was_visible = is_visible_in_tree()
	visibility_changed.connect(_on_board_visibility_changed)

	_clean_map = CleanMap.new()
	_clean_map.map_updated.connect(_on_clean_map_updated)
	_clean_map.save_notice.connect(_show_save_notice)

	_apply_watch_layout()
	_games = GamesPage.new()
	add_child(_games)
	_games.setup(host, self)
	_games.open_requested.connect(_open_folder)
	_games.new_requested.connect(_new_game)
	if dir_path.is_empty():
		_show_games()
	else:
		await _switch_project_dir(dir_path)

func _exit_tree() -> void:
	_clear_move_input()
	_keep_pace(false)

# Behind another window the Godot editor sleeps 100 ms every frame, and Grove's
# waits take a frame per step. Work keeps the normal pace.
func _keep_pace(working: bool) -> void:
	if working and OS.low_processor_usage_mode_sleep_usec > WORK_SLEEP_USEC:
		_idle_sleep_usec = OS.low_processor_usage_mode_sleep_usec
		OS.low_processor_usage_mode_sleep_usec = WORK_SLEEP_USEC
	elif not working and _idle_sleep_usec > 0:
		OS.low_processor_usage_mode_sleep_usec = _idle_sleep_usec
		_idle_sleep_usec = 0

func _clear_move_input() -> void:
	_move_keys.clear()
	_rmb_look = false
	_drag_active = false
	_drag_moved = false

func _notification(what: int) -> void:
	# Not on tree exit: the Godot editor also moves this board to another dock.
	if what == NOTIFICATION_PREDELETE:
		if _watch != null: _watch.dispose()
		if _live_view != null: _live_view.dispose()
		if _clean_map != null: _clean_map.dispose()
	if what == NOTIFICATION_APPLICATION_FOCUS_IN:
		_idle_sleep_usec = 0 # the editor sets its own sleep again
	if what in [NOTIFICATION_WM_WINDOW_FOCUS_OUT, NOTIFICATION_APPLICATION_FOCUS_OUT]:
		_clear_move_input()

func _on_board_visibility_changed() -> void:
	var vis := is_visible_in_tree()
	if vis == _was_visible:
		return
	_was_visible = vis
	if vis:
		_resume_live_view()
		# The Godot editor focuses its own tab bar right after showing this screen.
		if _games != null: _games.focus_prompt.call_deferred()
	else:
		_pause_live_view()
	_sync_controls_hint()

func _pause_live_view() -> void:
	_clear_move_input()
	_end_orbit_wait()
	_last_pick_camera = {}
	if _watch != null:
		_watch.set_panel_visible(false)
	if _live_view != null:
		_live_view.suspend()

func _world_visible() -> bool:
	# visibility_changed reaches the board before its children inherit visibility.
	return is_visible_in_tree() and _workspace.visible

func _resume_live_view() -> void:
	if _closing or _live_view == null or not _world_visible() or not _play_handle.is_empty():
		return
	if _watch != null:
		_watch.set_panel_visible(true)
	if _live_refresh_waiting:
		return
	if _live_reload_needed and not busy and not _view_busy:
		_refresh_view(true, _manual_orbit and _cam_ready)
		return
	if _view_is_picture or not _view_rect.visible or (_watch != null and _watch.is_render_busy()):
		return
	_live_view.resume(_cam_pos, view_yaw, view_pitch, view_dist, _cam_ready)

func _end_orbit_wait() -> void:
	if _orbit_wait_seq < 0:
		return
	_orbit_wait_seq = -1
	_view_busy = false
	_update_controls()

func _user_has_camera() -> bool:
	return _manual_orbit and _cam_ready and (_watch == null or not _watch.enabled or not _watch.following)

func _take_camera() -> void:
	if _live_view != null and _live_view.is_flight_active() and not _live_view.is_loading():
		_sync_cam_from_meta(_live_view.last_meta, true)
	if _watch != null and _watch.enabled:
		_watch.stop_following()
		if _watch.is_render_busy():
			_watch.cancel_pending()
			if _live_view != null and _live_view.is_loading():
				_live_view.stop(true)
				_live_view.resume(_cam_pos, view_yaw, view_pitch, view_dist, _cam_ready)

func _orbit_cam_pos() -> Vector3:
	return _cam_look - _cam_forward(view_yaw, view_pitch) * _cam_dist()

func _cam_dist() -> float:
	return view_dist if view_dist > 0.5 else maxf(_cam_pos.distance_to(_cam_look), 4.0)

func _on_view_focus_changed() -> void:
	if _view_rect == null or not _view_rect.has_focus():
		_clear_move_input()
	_sync_controls_hint()

func _can_fly_camera() -> bool:
	if _view_rect == null or not _view_rect.has_focus() or not _view_rect.visible:
		return false
	if _view_is_picture or not _play_handle.is_empty():
		return false
	if _text_preview_box != null and _text_preview_box.visible:
		return false
	if _audio_preview_box != null and _audio_preview_box.visible:
		return false
	return true

func _sync_controls_hint() -> void:
	if _watch_overlay == null: return
	var showing_3d := _view_rect != null and _view_rect.visible and _view_rect.texture != null and not _view_is_picture and (_text_preview_box == null or not _text_preview_box.visible) and (_audio_preview_box == null or not _audio_preview_box.visible)
	if not showing_3d:
		_watch_overlay.set_controls_hint("", false)
		return
	var focused := _view_rect.has_focus()
	var prefix := "Flying" if focused else "Click view"
	_watch_overlay.set_controls_hint("%s · WASD/Arrows move · Q/E down/up · Right-drag look · Wheel zoom/speed · Shift fast · Left-click pick" % prefix, focused)

func _cam_forward(yaw_deg: float, pitch_deg: float) -> Vector3:
	var yr := deg_to_rad(yaw_deg)
	var pr := deg_to_rad(clampf(pitch_deg, -85.0, 85.0))
	return Vector3(-sin(yr) * cos(pr), -sin(pr), -cos(yr) * cos(pr)).normalized()

func _key_down(kc: Key) -> bool:
	return bool(_move_keys.get(kc, false))

func _has_move_keys() -> bool:
	for k in [KEY_W, KEY_A, KEY_S, KEY_D, KEY_UP, KEY_DOWN, KEY_LEFT, KEY_RIGHT, KEY_Q, KEY_E]:
		if _key_down(k):
			return true
	return false

func _current_highlight_id() -> String:
	if _view_ids.has(selected_item): return _view_ids[selected_item]
	if not selected_item.is_empty():
		return selected_item if _has_clean_map() else Index.view_target(index_data, selected_item)
	return ""

func _push_live_camera() -> void:
	if _live_view == null or _live_view.is_loading(): return
	if _live_view.is_running():
		_live_view.set_camera(_cam_pos, view_yaw, view_pitch, _cam_dist(), _current_highlight_id())
	elif not _live_fail_reason.is_empty():
		return
	elif not _live_view.last_good_spec().is_empty():
		_resume_live_view()
	elif not busy and not _view_busy and _has_project_files():
		_refresh_view(true, _cam_ready)

func _process(dt: float) -> void:
	if Engine.is_editor_hint(): _keep_pace(busy or _view_busy)
	var vis := is_visible_in_tree()
	if vis != _was_visible:
		_on_board_visibility_changed()
	if _notice_until_ms > 0 and Time.get_ticks_msec() >= _notice_until_ms:
		_notice_until_ms = 0
		_paint_status(_last_status[0], _last_status[1])
	if _live_view != null:
		_live_view.poll(dt)
	if _pick_waiting and not _closing: _load_pick()
	if vis and _can_fly_camera() and _has_move_keys():
		_take_camera()
		if _cam_ready and _live_view != null and _live_view.is_running() and not _live_view.is_loading():
			var fwd := _cam_forward(view_yaw, view_pitch)
			var yr := deg_to_rad(view_yaw)
			var right := Vector3(cos(yr), 0.0, -sin(yr))
			var fwd_in := float(int(_key_down(KEY_W) or _key_down(KEY_UP)) - int(_key_down(KEY_S) or _key_down(KEY_DOWN)))
			var side_in := float(int(_key_down(KEY_D) or _key_down(KEY_RIGHT)) - int(_key_down(KEY_A) or _key_down(KEY_LEFT)))
			var up_in := float(int(_key_down(KEY_E)) - int(_key_down(KEY_Q)))
			var dir := fwd * fwd_in + right * side_in + Vector3.UP * up_in
			if dir.length_squared() > 0.0001:
				var mult := 2.5 if _key_down(KEY_SHIFT) else 1.0
				var step_vec := dir.normalized() * (_cam_speed * mult * clampf(dt, 0.001, 0.08))
				_cam_pos += step_vec
				_cam_look += step_vec
				_manual_orbit = true
				_push_live_camera()
		else:
			_push_live_camera()
	if _watch != null:
		if vis and _watch.enabled:
			_watch.tick(dt)
		if _wheel_pending_ms > 0 and Time.get_ticks_msec() >= _wheel_pending_ms:
			_wheel_pending_ms = 0
			_render_moved_camera()
	if busy and _stream.has_active_step():
		var now_ms := _stream._now_ms()
		var active_s := _stream.active_step()
		var elapsed_s := FreeStream.elapsed_seconds(active_s, now_ms)
		if elapsed_s != _chat_last_tick_sec:
			_chat_last_tick_sec = elapsed_s
			_chat_dirty = true
			_sync_live_status(active_s, now_ms)
	if _chat_dirty and (Time.get_ticks_msec() - _chat_last_render_ms >= 75):
		_flush_chat_render()
	if _play_handle.is_empty(): return
	var pid := int(_play_handle.get("pid", -1))
	Sandbox.poll_play_audio(_play_handle, _audio_pb)
	if pid <= 0 or not OS.is_process_running(pid):
		_finish_play()

func close_board() -> void:
	if _closing: return
	_closing = true
	_clear_move_input()
	if busy or _view_busy or _play_waiting:
		_on_stop()
		_set_status("Stopping before closing. Unapplied changes are kept.", host.AMBER)
	if _clean_map != null: _clean_map.cancel()
	while busy or _view_busy or _play_waiting or _pick_workers > 0 or _index_workers > 0:
		await get_tree().process_frame
	_stop_watch_audio()
	_save_picture()
	if _watch != null:
		_watch.dispose()
	if _live_view != null:
		_live_view.dispose()
	if _clean_map != null:
		_clean_map.dispose()
	if not _play_handle.is_empty():
		_finish_play()
	if host and host.get("free_board") == self:
		host.free_board = null
	queue_free()

func _apply_watch_layout() -> void:
	var watch_on := _watch != null and _watch.enabled
	if _left_card:
		_left_card.custom_minimum_size.x = 176 if watch_on else 220
	if _right_card:
		_right_card.custom_minimum_size.x = 196 if watch_on else 270
	if _view_card:
		_view_card.size_flags_stretch_ratio = 2.15 if watch_on else 1.0
	if _chat_card:
		_chat_card.size_flags_stretch_ratio = 1.45 if watch_on else 1.0
	if _chat_log:
		_chat_log.custom_minimum_size.y = 110 if watch_on else 120
	if _prompt_edit:
		_prompt_edit.custom_minimum_size.y = 38 if watch_on else 66
	if _view_rect and not watch_on:
		_view_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED

func _toggle_watch() -> void:
	if _watch == null: return
	_watch.set_enabled(not _watch.enabled)
	if not _watch.enabled:
		_show_plain_view()
	_apply_watch_layout()
	_sync_watch_ui()

func _show_plain_view() -> void:
	_stop_watch_audio()
	_watch_overlay.update_overlay([], "", "")
	_text_preview_box.hide()
	_audio_preview_box.hide()
	_view_rect.show()

func _on_follow() -> void:
	if _watch == null: return
	_manual_orbit = false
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
	if not _watch.following:
		_watch_overlay.update_overlay(_watch_overlay.highlight_rect, _watch_overlay.badge_label, _watch.quiet_notice)
		var pending_lbl := str(_watch.latest_focus.get("label", ""))
		_view_hint.text = _watch.quiet_notice if not _watch.quiet_notice.is_empty() else "Camera paused (click Follow to resume)%s" % ((" · Model: " + pending_lbl) if not pending_lbl.is_empty() else "")
		return
	if not _watch.last_view_result.is_empty():
		last_view = _watch.last_view_result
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
			_view_is_picture = mode == "image"
		if _watch_overlay:
			_watch_overlay.update_overlay(_watch.current_highlight_rect, _watch.current_label, _watch.quiet_notice)
		_sync_controls_hint()
		if not _watch.quiet_notice.is_empty():
			_view_hint.text = _watch.quiet_notice
		elif not _watch.current_label.is_empty():
			_view_hint.text = "Watching · %s · click view to fly" % _watch.current_label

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

func _set_status(msg: String, color: Color = Color.TRANSPARENT, routine := false) -> void:
	_last_status = [msg, color]
	if _notice_until_ms > 0 and (routine or color not in [host.AMBER, host.RED]): return
	_notice_until_ms = 0
	_paint_status(msg, color)

func _show_save_notice(msg: String) -> void:
	_notice_until_ms = Time.get_ticks_msec() + SAVE_NOTICE_MS
	_paint_status(msg, host.AMBER)

func _paint_status(msg: String, color: Color) -> void:
	if _status_lbl == null: return
	_status_lbl.text = msg
	host._font(_status_lbl, 12, host.SOFT if color == Color.TRANSPARENT else color)

func _has_project_files() -> bool:
	var dirs := FreeMake.layout(project_dir)
	var upper := str(overlay.get("upper", ""))
	if FileAccess.file_exists(str(dirs.game).path_join("project.godot")):
		return true
	if not upper.is_empty() and FileAccess.file_exists(upper.path_join("project.godot")):
		return true
	return false

func _confirm_leave(action: Callable, closing: bool) -> void:
	var warnings := PackedStringArray()
	if busy: warnings.append("Stop the running build?")
	if not _play_handle.is_empty() or _play_waiting: warnings.append("End Play?")
	if closing and (not _drafts.is_empty() or _games.prompt.text):
		warnings.append("Discard unsent prompts and attachments?")
	if warnings.is_empty():
		action.call()
		return
	var dialog := ConfirmationDialog.new()
	dialog.title = "Built-in world" if closing else "Return to Games"
	dialog.dialog_text = "\n".join(warnings) + "\nUnapplied changes stay in their game folders."
	dialog.ok_button_text = "Go to built-in world" if closing else "Return to Games"
	dialog.confirmed.connect(action)
	dialog.visibility_changed.connect(func(): if not dialog.visible: dialog.queue_free())
	add_child(dialog)
	dialog.popup_centered()

func _request_close() -> void:
	_confirm_leave(close_board, true)

func _request_games() -> void:
	_confirm_leave(_show_games, false)

func _show_games() -> void:
	if busy or _view_busy or _play_waiting:
		_on_stop()
		while busy or _view_busy or _play_waiting:
			await get_tree().process_frame
	if _closing: return
	_workspace.hide()
	_pause_live_view()
	_stop_watch_audio()
	if not _play_handle.is_empty(): _finish_play()
	if not project_dir.is_empty():
		_save_picture()
		if _prompt_edit.text or pending_attachments or attach_view_next:
			_drafts[project_dir] = {"text": _prompt_edit.text, "pictures": pending_attachments, "view": attach_view_next}
		_prompt_edit.clear()
		pending_attachments = []
		attach_view_next = false
	_games.show()
	_games.refresh()

func _open_folder(path: String) -> void:
	if not DirAccess.dir_exists_absolute(path.path_join("game")):
		_games.refresh()
		_games.message.text = "Choose a Grove folder containing a game subfolder."
		return
	_switch_project_dir(path)

func _create_blank(parent: String, title: String) -> String:
	var result := FreeMake.create_blank(parent, title)
	if not result.ok: return result.error
	_open_folder(result.path)
	return ""

func _new_game(text: String) -> void:
	if text.is_empty() or not _games.visible: return
	if _needs_ai_setup():
		_games.message.text = "Choose a model in AI setup to build your game."
		_open_ai_setup()
		return
	var root := _games.data_dir.path_join("games")
	var path := root.path_join("game-" + Crypto.new().generate_random_bytes(6).hex_encode())
	if DirAccess.make_dir_recursive_absolute(root) != OK or DirAccess.make_dir_absolute(path) != OK:
		_games.message.text = "Could not create a game folder in " + root
		return
	await _switch_project_dir(path)
	if project_dir != path or cancel_requested or _closing: return
	_prompt_edit.text = text
	_games.prompt.clear()
	_on_send()

func _needs_ai_setup() -> bool:
	return not ask_override.is_valid() and not ask_tools_override.is_valid() and host != null and host.has_method("_configured_provider") and str(host._configured_provider()).is_empty()

func _save_picture() -> void:
	if _live_view == null or not str(_live_view.last_good_spec().get("model_file", "")).is_empty(): return
	_games.save_picture(project_dir, _live_view.ensure_crisp_jpg())

func _forget_live_world(keep_display: bool) -> void:
	_end_orbit_wait()
	_last_pick_camera = {}
	_view_ids = {}
	_live_reload_needed = false
	_live_fail_reason = ""
	if _live_view != null:
		_live_view.forget_world(keep_display)

func _switch_project_dir(p: String) -> void:
	if busy or _view_busy or _play_waiting or not _play_handle.is_empty() or _closing: return
	var init := FreeMake.init_project(p)
	if not init.ok:
		_games.message.text = init.error
		_games.show()
		_workspace.hide()
		return
	_games.hide()
	_workspace.show()
	_loading.hide()
	_retry_btn.hide()
	_show_plain_view()
	_clear_move_input()
	_forget_live_world(false)
	_cam_ready = false
	_cam_speed_custom = false
	view_yaw = 24.0
	view_pitch = 18.0
	view_dist = 0.0
	_view_is_picture = false
	_wheel_pending_ms = 0
	_level_pick.clear()
	_pick_batch = {}
	_tree_rows.clear()
	_unfilled.clear()
	_item_tree.clear()
	project_dir = p.simplify_path()
	var draft: Dictionary = _drafts.get(project_dir, {})
	_drafts.erase(project_dir)
	_prompt_edit.text = draft.get("text", "")
	pending_attachments = draft.get("pictures", [])
	attach_view_next = draft.get("view", false)
	host._style_button(_send_view_btn, attach_view_next)
	_update_attach_label()
	_notice_until_ms = 0
	_set_status("")
	_view_hint.text = "Describe your game in chat to begin."
	_view_hint.tooltip_text = ""
	overlay = FreeMake.resume_overlay(project_dir)
	_last_play_outputs = FreeMake.inspect_play_outputs(project_dir)
	index_data = {}
	selected_item = ""
	_selected_level_id = ""
	_screen_id = ""
	_pick_waiting = false
	_world_cam = {}
	_manual_orbit = false
	last_view = {}
	_stream.clear()
	_chat_rows = []
	_chat_stick_to_bottom = true
	if _view_rect: _view_rect.texture = null
	_watch.reset_project()
	_watch.set_panel_visible(is_visible_in_tree())
	_sync_controls_hint()
	# Nothing of the previous game stays on screen while this one is read.
	_title_lbl.text = "/ " + project_dir.get_file()
	_chat_log.clear()
	_details_lbl.clear()
	_view_busy = true
	cancel_requested = false
	_update_controls()
	if _clean_map != null:
		await _clean_map.attach(self, project_dir, overlay, _last_play_outputs)
	await _refresh_all()
	_view_busy = false
	_update_controls()
	if _closing: return
	var title := str(index_data.get("title", "Untitled game")) if _has_project_files() else project_dir.get_file()
	if not _games.remember(project_dir, title):
		_set_status("Could not update recent games.", host.AMBER)
	if cancel_requested:
		_view_message("Loading stopped.", true)
	elif _has_project_files():
		await _on_refresh(false)
	elif _prompt_edit != null:
		_prompt_edit.grab_focus()

func _choose_project_dir() -> void:
	if busy or _view_busy: return
	var d := FileDialog.new()
	d.access = FileDialog.ACCESS_FILESYSTEM
	d.file_mode = FileDialog.FILE_MODE_OPEN_DIR
	d.title = "Open Grove game folder"
	add_child(d)
	d.dir_selected.connect(_open_folder)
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
	if attach_view_next and _live_view != null and _live_view.is_running() and not _live_view.is_loading() and (not _live_view.last_crisp or _live_view._needs_sharpen or _live_view._camera_dirty):
		_live_view.request_crisp_now()

func _update_attach_label() -> void:
	var parts := PackedStringArray()
	if attach_view_next: parts.append("Current 3D view attached")
	if not pending_attachments.is_empty():
		parts.append("%d reference picture(s)" % pending_attachments.size())
	_attach_lbl.text = " · ".join(parts)

func _refresh_all(sandbox_index: Dictionary = {}, turn: Dictionary = {}) -> void:
	if turn.is_empty():
		_step_changes = {}
		_pick_batch = {}
	_refresh_id += 1
	var dirs := FreeMake.layout(project_dir)
	var upper := str(overlay.get("upper", ""))
	if not sandbox_index.is_empty():
		index_data = sandbox_index
	else:
		# Without a new probe, keep the items the last one saw the game create in code.
		var rt := Index.merge_runtime_snapshots(index_data.get("runtime_items", []), _last_play_outputs.get("runtime_items", []))
		var refresh_id := _refresh_id
		var shown_project := project_dir
		_index_workers += 1
		var found: Dictionary = await BoxIO.in_background(self, Index.index_project.bind(dirs.game, upper, rt, index_data.get("sandbox_scenes", {})))
		_index_workers -= 1
		if refresh_id != _refresh_id or shown_project != project_dir or _closing: return
		index_data = found
	var title_str := str(index_data.get("title", "Untitled game")) if _has_project_files() else "New game"
	_title_lbl.text = "/ %s (%s)" % [title_str, project_dir.get_file()]
	# Once mapped, the item list changes only on map publication.
	if turn.is_empty() or not _has_clean_map():
		_sync_level_picker()
		_populate_tree()
	if turn.has("rows"):
		_set_chat_rows(turn.rows)
	else:
		_reload_chat_rows()
	_render_chat(true)
	_render_details(turn.get("diff", {}) if turn.get("selected_item") == selected_item else {})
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
	await _refresh_all({} if cancel_requested else idx)
	_view_busy = false
	_update_controls()
	if cancel_requested:
		_set_status("Stopped.", host.AMBER)

func _view_message(message: String, retry := false) -> void:
	_view_hint.text = message
	_view_hint.tooltip_text = message
	_loading.text = message.left(300)
	_loading.visible = _view_rect.visible and _view_rect.texture == null
	_retry_btn.visible = retry

func _on_refresh(force_map := true) -> void:
	if busy or _view_busy or _closing: return
	cancel_requested = false
	var sandbox := Sandbox.available()
	if not sandbox.ok:
		_view_message(sandbox.error, true)
		_set_status(sandbox.error, host.RED)
		return
	if not force_map:
		# Opening a game: show it first, then boot it again to find every item.
		await _refresh_view(false)
		if cancel_requested or _closing or not is_inside_tree(): return
		var view_status := _last_status
		await _reindex()
		if not cancel_requested: _set_status(view_status[0], view_status[1])
		return
	_view_message("Finding items in the game…")
	if _clean_map != null: _clean_map.request_refresh(true, _last_play_outputs)
	await _reindex()
	if not is_instance_valid(self) or _closing or not is_inside_tree(): return
	if cancel_requested:
		_view_message("Loading stopped.", true)
		return
	await _refresh_view(false)

func _clean_map_data() -> Dictionary:
	return _clean_map.current_map if (_clean_map != null and _clean_map.current_map is Dictionary) else {}

func _has_clean_map() -> bool:
	var cm := _clean_map_data()
	return (not cm.is_empty()) and (cm.get("items") is Dictionary) and (not cm.items.is_empty())

func _naming_ai() -> Array:
	return [str(host._configured_provider()), str(host.ai_model)] if (host and host.has_method("_configured_provider")) else ["", ""]

func _can_name_items() -> bool:
	return clean_map_naming_override.is_valid() or not str(_naming_ai()[0]).is_empty()

func _request_names(ai: Array, force: bool) -> void:
	if not _can_name_items():
		_clean_map.request_refresh(force)
		return
	var ask := clean_map_naming_override if clean_map_naming_override.is_valid() else CleanMap.naming_ask(host)
	_clean_map.request_names(ask, func(): return not busy and _naming_ai() == ai, force)

func _selected_item_context() -> Dictionary:
	if selected_item.is_empty() or not _has_clean_map():
		return {}
	return CleanMap.item_chat_context(_clean_map_data(), selected_item)

func _selected_level() -> Dictionary:
	var cm := _clean_map_data()
	var levels: Array = cm.get("levels", []) if cm.get("levels") is Array else []
	if levels.is_empty(): return {}
	for lv in levels:
		if lv is Dictionary and str(lv.get("id", "")) == _selected_level_id:
			return lv
	return levels[0] if levels[0] is Dictionary else {}

func _on_clean_map_updated(_map_data: Dictionary) -> void:
	if not is_instance_valid(self) or not is_inside_tree(): return
	_pick_batch = {}
	_sync_level_picker()
	_populate_tree()
	if not _screen_id.is_empty() and _screen_plan() != _loaded_plan: _load_pick()
	_render_details()
	_update_controls()
	if str(_map_data.get("model_status", "")).begins_with("fallback_"):
		_set_status("The model could not name the items. Click Name items to try again.", host.AMBER)
	if _live_view != null and not _live_view.is_loading():
		_sync_pick_targets()

func _sync_level_picker() -> void:
	if _level_pick == null: return
	var cm := _clean_map_data()
	var levels: Array = cm.get("levels", []) if cm.get("levels") is Array else []
	if levels.is_empty():
		_level_pick.clear()
		_level_pick.hide()
		_selected_level_id = ""
		return
	var sel_idx := 0
	var same := _level_pick.item_count == levels.size()
	for i in levels.size():
		var lv: Dictionary = levels[i]
		if str(lv.get("id", "")) == _selected_level_id:
			sel_idx = i
		var lbl := str(lv.get("name", "Level %d" % (i + 1)))
		if same and _level_pick.get_item_text(i) != lbl:
			same = false
	if not same:
		_level_pick.clear()
		for i in levels.size():
			var lv: Dictionary = levels[i]
			var lbl := str(lv.get("name", "Level %d" % (i + 1)))
			_level_pick.add_item(lbl, i)
			_level_pick.set_item_metadata(i, str(lv.get("id", "")))
	_selected_level_id = str(levels[sel_idx].get("id", ""))
	if _level_pick.selected != sel_idx:
		_level_pick.select(sel_idx)
	_level_pick.show()

func select_level_by_id(level_id: String) -> Dictionary:
	if busy or _view_busy or _play_waiting: return {"ok": false, "error": "Wait for the current work to finish."}
	var cm := _clean_map_data()
	var levels: Array = cm.get("levels", []) if cm.get("levels") is Array else []
	for i in levels.size():
		if str(levels[i].get("id", "")) == level_id:
			_selected_level_id = level_id
			if _level_pick and i < _level_pick.item_count:
				_level_pick.select(i)
			if _watch != null and _watch.enabled:
				_watch.stop_following()
			_leave_screen(false)
			view_dist = 0.0
			_manual_orbit = false
			await _refresh_view()
			return {"ok": bool(last_view.get("ok", false)), "level": levels[i], "view": last_view}
	return {"ok": false, "error": "Level '%s' not found." % level_id}

func _show_level_unavailable(level_name: String, reason: String) -> void:
	_stop_watch_audio()
	_audio_preview_box.hide()
	_view_rect.hide()
	_text_preview_box.show()
	_text_preview_hdr.text = "Level: %s (cannot be shown)" % level_name
	BoxIO.show_plain_text(_text_preview_lbl, reason)
	_view_message("%s · %s" % [level_name, reason], true)
	_set_status(reason, host.AMBER)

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
	if _name_items_btn:
		var provider := str({"chatgpt": "ChatGPT", "claude": "Claude", "gemini": "Gemini", "venice": "Venice"}.get(active, "your local model"))
		_name_items_btn.tooltip_text = "Name items with AI. Parts of the code and a picture go to %s." % provider if not active.is_empty() else "Choose a model in AI setup to name items."
		_update_controls()
	if _usage_lbl:
		var vu := FreeMake.summarize_venice_usage(_chat_rows)
		var show_venice := active == "venice" or bool(vu.get("has_venice", false))
		_usage_lbl.visible = show_venice
		if show_venice:
			_usage_lbl.text = FreeMake.format_venice_usage(vu)

# Reconcile siblings by identity. Reusing the TreeItem keeps selection,
# scrolling and the reader's fold choices even when a label or order changes.
var _tree_rows := {}
var _old_rows := {}
var _last_child := {}
var _unfilled := {} # Folded row whose rows are not made yet -> {"ids": items directly in it, "fill": makes them}
var _line := {} # The selected item and everything that holds it.
var _selected_row: TreeItem

func _tree_row(parent: TreeItem, meta: Variant, label: String, folded := false, part := -1) -> TreeItem:
	var key := [parent, meta, part]
	var row: TreeItem = _old_rows.get(key)
	if row == null:
		row = _item_tree.create_item(parent)
		row.set_metadata(0, meta)
		row.collapsed = folded
	else:
		_old_rows.erase(key)
	var prev: TreeItem = _last_child.get(parent)
	if row.get_prev() != prev:
		if prev: row.move_after(prev)
		else: row.move_before(parent.get_first_child())
	if row.get_text(0) != label: row.set_text(0, label)
	_last_child[parent] = row
	_tree_rows[key] = row
	return row

func _item_line(id: String) -> Dictionary:
	var items: Dictionary = _clean_map_data().items
	var line := {}
	while items.has(id):
		line[id] = true
		id = str(items[id].get("parent_id", items[id].get("kind_id", items[id].get("holder_id", ""))))
	return line

# Fills a folded row only when it holds the selection or is opened. A row that was
# filled once stays so, which keeps the reader's folds inside it.
func _fill_row(row: TreeItem, ids: Array, fill: Callable) -> void:
	if ids.is_empty(): return
	var empty := row.get_first_child() == null or _old_rows.has([row, null, -1])
	if row.collapsed and empty and not ids.any(func(id): return _line.has(id)):
		_unfilled[row] = {"ids": ids, "fill": fill}
		_tree_row(row, null, "").set_selectable(0, false) # Shows the fold arrow.
	else:
		fill.call()

func _open_row(row) -> void:
	if not is_instance_valid(row) or not _unfilled.has(row): return
	var fill: Callable = _unfilled[row].fill
	_unfilled.erase(row)
	_tree_rows[[row, null, -1]].free()
	_tree_rows.erase([row, null, -1])
	_line = _item_line(selected_item)
	fill.call()
	_last_child.clear()

# Makes sure the selected item has a row, also inside folded ones.
func _open_rows_to_selection() -> void:
	_line = _item_line(selected_item)
	for row in _unfilled.keys():
		if _unfilled[row].ids.any(func(id): return _line.has(id)): _open_row(row)

func _add_map_item_row(parent: TreeItem, it: Dictionary) -> TreeItem:
	var id := str(it.get("id", ""))
	var lbl := str(it.get("name", id))
	var parts: Array = it.get("parts", []) if it.get("parts") is Array else []
	var members: Array = it.get("members", [])
	var items: Dictionary = _clean_map_data().items
	var holds_selection: bool = _line.has(id) and id != selected_item
	if it.get("unclear", false) and str(lbl).begins_with("Unnamed kind "):
		var sample: Dictionary = items.get(members[0], it) if not members.is_empty() else it
		var shapes := PackedStringArray()
		for piece in sample.get("parts", []):
			var shape := str(piece.name).trim_suffix("Mesh")
			if shape not in shapes: shapes.append(shape)
		if not shapes.is_empty(): lbl += " · " + ", ".join(shapes)
	if not members.is_empty():
		if items.get(members[0], {}).get("kind_id") == id: lbl += " ×%d" % members.size()
	elif it.has("kind_id") and it.get("pos") is Array:
		lbl += "  (%.2f, %.2f, %.2f)" % it.pos
	var row := _tree_row(parent, id, lbl, not holds_selection)
	if holds_selection: row.collapsed = false
	if not members.is_empty():
		var present := members.filter(func(mid): return items.has(mid) and items[mid].get("status") == "present")
		_fill_row(row, present, func():
			for mid in present: _add_map_item_row(row, items[mid]))
	elif not parts.is_empty() and (not it.has("copies") or parts[0].has("id")):
		_fill_row(row, parts.map(func(pt): return pt.get("id", "") if pt is Dictionary else ""), _add_part_rows.bind(row, id, parts))
	if id == selected_item: _selected_row = row
	return row

func _add_part_rows(row: TreeItem, id: String, parts: Array) -> void:
	var items: Dictionary = _clean_map_data().items
	for i in parts.size():
		var pt = parts[i]
		if not (pt is Dictionary): continue
		if pt.has("id") and items.has(pt.id):
			_add_map_item_row(row, items[pt.id])
			continue
		var pnm := str(pt.get("name", ""))
		var ptp := str(pt.get("type", ""))
		var prow := _tree_row(row, id, "%s (%s)" % [pnm, ptp] if not ptp.is_empty() else pnm, false, i)
		prow.set_custom_color(0, host.SOFT)

# Shows the selection in a rebuilt list, which is not a new pick.
func _mark_row(row: TreeItem) -> void:
	if row.is_selected(0): return
	_item_tree.set_block_signals(true)
	row.select(0)
	_item_tree.set_block_signals(false)
	_sync_selected_highlight()

func _populate_tree() -> void:
	_old_rows = _tree_rows
	_tree_rows = {}
	_unfilled = {}
	_selected_row = null
	_fill_tree()
	if _selected_row != null: _mark_row(_selected_row)
	# Freeing a removed parent also frees its descendants.
	for row in _old_rows.values():
		if is_instance_valid(row): row.free()
	_old_rows.clear()
	_last_child.clear()

func _fill_tree() -> void:
	var cmap_items := {}
	if _has_clean_map():
		var saved_items: Dictionary = _clean_map_data().items
		for iid in saved_items:
			if str(saved_items[iid].get("status", "present")) != "gone":
				cmap_items[iid] = saved_items[iid]
		if saved_items.has(selected_item) and not cmap_items.has(selected_item):
			selected_item = ""
			_sync_selected_highlight()
		if not _screen_id.is_empty() and str(cmap_items.get(_screen_id, {}).get("category", "")) != "screen":
			_leave_screen()
	var root_it := _item_tree.get_root()
	if not root_it: root_it = _item_tree.create_item()
	var whole := _tree_row(root_it, "", "Whole game")
	if selected_item.is_empty(): _mark_row(whole)

	if _has_clean_map():
		_line = _item_line(selected_item)
		var cm := _clean_map_data()
		var levels: Array = cm.get("levels", []) if cm.get("levels") is Array else []
		var by_category := {} # Items that are not listed under another item.
		var placeable := []
		for it in cmap_items.values():
			if it.has("kind_id") or it.has("holder_id"): continue
			var category := str(it.get("category", ""))
			by_category.get_or_add(category, []).append(it)
			if category in ["prop", "character"]: placeable.append(it)
		# 1) Level > Place > Thing hierarchy
		if not levels.is_empty():
			var lv_sec := _tree_row(root_it, {"kind": "section"}, "Levels (%d)" % levels.size())
			lv_sec.set_custom_color(0, host.MINT)
			for lv in levels:
				if not (lv is Dictionary): continue
				var lid := str(lv.get("id", ""))
				var lv_lbl := str(lv.get("name", lid))
				var lv_probed := bool(lv.get("probed", true))
				var lv_row := _tree_row(lv_sec, {"kind": "level", "id": lid}, lv_lbl, lid != _selected_level_id)
				var here := placeable.filter(func(it): return CleanMap.shown_in(it, lid))
				_fill_row(lv_row, here.map(func(it): return str(it.id)), _fill_level.bind(lv_row, lv, here))
				if not lv_probed and here.is_empty():
					lv_row.set_text(0, "%s (not opened yet)" % lv_lbl)
					var note_row := _tree_row(lv_row, {"kind": "level", "id": lid}, "not opened yet")
					note_row.set_custom_color(0, host.SOFT)
		# 2) Category sections (Characters, Fights, Conversations, Screens, Sounds, Rules & Code)
		for cat in CleanMap.CATEGORY_ORDER:
			var cat_items: Array = by_category.get(cat, [])
			if cat_items.is_empty(): continue
			cat_items.sort_custom(func(a, b):
				return str(a.get("name", "")).naturalnocasecmp_to(str(b.get("name", ""))) < 0
			)
			var caption := "%s (%d)" % [str(CleanMap.CATEGORY_LABELS.get(cat, cat.capitalize())), cat_items.size()]
			var sec := _tree_row(root_it, {"kind": "section", "category": cat}, caption, cat == "rule")
			sec.set_custom_color(0, host.MINT)
			if cat_items.any(func(it): return str(it.id) == selected_item): sec.collapsed = false
			_fill_row(sec, cat_items.map(func(it): return str(it.id)), _fill_section.bind(sec, cat, cat_items))
		return

	var items: Dictionary = index_data.get("items", {})
	var ids: Array = items.keys()
	ids.sort()
	for id in ids:
		var it: Dictionary = items[id]
		var lbl := str(it.get("name", id))
		if int(it.get("runtime_count", 0)) > 1:
			lbl += " ×%d" % int(it.runtime_count)
		if it.get("auto_id", false):
			lbl += " [auto]"
		var row := _tree_row(root_it, id, lbl)
		if id == selected_item: _mark_row(row)

func _fill_level(lv_row: TreeItem, lv: Dictionary, here: Array) -> void:
	var by_name := func(a, b): return str(a.get("name", "")).naturalnocasecmp_to(str(b.get("name", ""))) < 0
	var lid := str(lv.get("id", ""))
	var placed_here := {}
	for pl in (lv.places if lv.get("places") is Array else []):
		if not (pl is Dictionary): continue
		var pid := str(pl.get("id", ""))
		var p_items := here.filter(func(it): return str(it.get("level_id", "")) == lid and str(it.get("place_id", "")) == pid)
		if p_items.is_empty(): continue
		p_items.sort_custom(by_name)
		var pl_row := _tree_row(lv_row, {"kind": "place", "id": pid, "level_id": lid}, "%s (%d)" % [str(pl.get("name", pid)), p_items.size()])
		pl_row.set_custom_color(0, host.SOFT)
		for it in p_items:
			placed_here[it.id] = true
			_add_map_item_row(pl_row, it)
	# Any spatial items in this level not assigned to a place
	var loose_lv := here.filter(func(it): return not placed_here.has(it.id))
	loose_lv.sort_custom(by_name)
	for it in loose_lv:
		_add_map_item_row(lv_row, it)

func _fill_section(sec: TreeItem, cat: String, cat_items: Array) -> void:
	var groups := {}
	for it in cat_items:
		var g := str(it.get("group", "")).strip_edges()
		if not groups.has(g): groups[g] = []
		groups[g].append(it)
	var fold_by_group: bool = cat == "rule" or groups.size() > 1 or (groups.size() == 1 and not str(groups.keys()[0]).is_empty() and cat_items.size() > 8)
	if not fold_by_group:
		for it in cat_items: _add_map_item_row(sec, it)
		return
	var gkeys: Array = groups.keys(); gkeys.sort()
	for gk in gkeys:
		var glist: Array = groups[gk]
		if str(gk).is_empty():
			for it in glist: _add_map_item_row(sec, it)
			continue
		var gparent := _tree_row(sec, {"kind": "group", "name": str(gk)}, "%s (%d)" % [str(gk), glist.size()], true)
		gparent.set_custom_color(0, host.SOFT)
		if glist.any(func(it): return str(it.id) == selected_item): gparent.collapsed = false
		_fill_row(gparent, glist.map(func(it): return str(it.id)), func():
			for it in glist: _add_map_item_row(gparent, it))

func _on_tree_selected() -> void:
	var sel := _item_tree.get_selected()
	if sel == null: return
	var meta = sel.get_metadata(0)
	if meta is Dictionary:
		if str(meta.get("kind", "")) == "level":
			var lid := str(meta.get("id", ""))
			if not lid.is_empty() and lid != _selected_level_id:
				select_level_by_id(lid)
			else:
				_leave_screen()
		return
	selected_item = str(meta)
	_render_details()
	_update_controls()
	_sync_selected_highlight()
	if not _screen_item(selected_item).is_empty():
		if _screen_id.is_empty():
			_world_cam = {"pos": _cam_pos, "yaw": view_yaw, "pitch": view_pitch, "dist": view_dist, "manual": _manual_orbit, "ready": _cam_ready}
		_screen_id = selected_item
		_load_pick()
	else:
		_leave_screen()

func _screen_item(id: String) -> Dictionary:
	if id.is_empty() or not _has_clean_map(): return {}
	var it = _clean_map_data().items.get(id)
	return it if it is Dictionary and str(it.get("category", "")) == "screen" else {}

# Back to the world view and camera from before the first screen was picked.
func _leave_screen(refresh := true) -> void:
	if _screen_id.is_empty(): return
	_screen_id = ""
	_restore_world_cam()
	if refresh: _load_pick()

func _restore_world_cam() -> void:
	if not _world_cam.is_empty():
		_cam_pos = _world_cam.pos; view_yaw = _world_cam.yaw; view_pitch = _world_cam.pitch
		view_dist = _world_cam.dist; _manual_orbit = _world_cam.manual; _cam_ready = _world_cam.ready

# Loads the picked screen or the world, once any current work has finished.
func _load_pick() -> void:
	_pick_waiting = busy or _view_busy
	if _pick_waiting: return
	if _screen_id.is_empty():
		_restore_world_cam()
		_refresh_view(true, _cam_ready)
	else:
		_refresh_view()

# The game's own entry, the item's scene, or its no-argument main function; else the opening screen.
func _screen_plan() -> Dictionary:
	var it := _screen_item(_screen_id)
	if it.is_empty(): return {}
	var show: Dictionary = it.show if it.get("show") is Dictionary else {}
	var calls := []
	if show.get("calls") is Array:
		calls = show.calls.map(func(c): return str(c))
	return {"scene": str(show.get("scene", "")), "calls": calls, "note": "" if show.has("calls") or show.has("scene") else PLAY_NOTE}

func _screen_caption() -> String:
	var world := _live_view.last_good_spec()
	var id := str(world.get("screen_id", ""))
	var meta: Dictionary = last_view.get("meta", {}) if last_view.get("meta") is Dictionary else {}
	var note := str(world.get("screen_note", "")) if str(meta.get("screen_error", "")).is_empty() else "%s %s" % [meta.screen_error, PLAY_NOTE]
	return "Screen · %s%s" % [str(_screen_item(id).get("name", id)), (" · " + note) if not note.is_empty() else ""]

func _sync_selected_highlight() -> void:
	_last_pick_camera = {}
	if _live_view != null:
		_live_view.set_highlight(_current_highlight_id())
	if _watch_overlay != null:
		_watch_overlay.update_overlay([], "", "")

func _selection_name() -> String:
	var label := selected_item
	if _has_clean_map() and _clean_map_data().items.has(selected_item):
		label = str(_clean_map_data().items[selected_item].name)
	elif index_data.get("items", {}).has(selected_item):
		label = str(index_data.items[selected_item].name)
	return label

func _show_selection(rect: Array) -> void:
	if _watch_overlay != null:
		_watch_overlay.update_overlay(rect, _selection_name() if not rect.is_empty() else "", "")

# A frame can still outline an earlier selection.
func _show_frame_selection(meta: Dictionary) -> bool:
	var matches := str(meta.get("camera", {}).get("highlight_id", "")) == _current_highlight_id()
	_show_selection(meta.get("highlight_rect", []) if matches and not selected_item.is_empty() else [])
	return matches

func _on_rename_item() -> void:
	if selected_item.is_empty() or not _has_clean_map(): return
	var cm := _clean_map_data()
	if not cm.items.has(selected_item): return
	var cur_name := str(cm.items[selected_item].get("name", selected_item))
	var dlg := ConfirmationDialog.new()
	dlg.title = "Rename item"
	dlg.ok_button_text = "Save name"
	var box := VBoxContainer.new()
	var lbl := Label.new()
	lbl.text = "New name for %s (your name always wins on future refreshes):" % cur_name
	box.add_child(lbl)
	var edit := LineEdit.new()
	edit.text = cur_name
	edit.select_all_on_focus = true
	box.add_child(edit)
	dlg.add_child(box)
	add_child(dlg)
	dlg.confirmed.connect(func():
		var r: Dictionary = await _clean_map.rename_item(selected_item, edit.text)
		if not str(r.get("notice", "")).is_empty(): _show_save_notice(r.notice)
		elif r.ok: _set_status("Renamed to %s." % str(r.name), host.MINT)
		else: _set_status(str(r.get("error", "Rename failed.")), host.AMBER)
	)
	dlg.visibility_changed.connect(func(): if not dlg.visible: dlg.queue_free())
	dlg.popup_centered(Vector2i(420, 140))
	edit.grab_focus()

func _provider_display_name() -> String:
	var active: String = host._configured_provider() if (host and host.has_method("_configured_provider")) else ""
	return str({"chatgpt": "ChatGPT", "claude": "Claude", "gemini": "Gemini", "venice": "Venice", "ollama": "Ollama", "gguf": "local model", "local": "local model"}.get(active, "model"))

func _reload_chat_rows() -> void:
	_set_chat_rows(FreeMake.load_chat(project_dir))

func _set_chat_rows(rows: Array) -> void:
	if is_same(_chat_rows, rows): return
	_stream.reanchor(_chat_rows, rows)
	_chat_rows = rows

func _is_chat_at_bottom() -> bool:
	if _chat_log == null:
		return true
	var vsb := _chat_log.get_v_scroll_bar()
	if vsb == null:
		return true
	var max_top := maxf(0.0, vsb.max_value - vsb.page)
	if max_top <= 1.0:
		return true
	return vsb.value >= max_top - 18.0

func _on_chat_scroll_changed(_val: float) -> void:
	if _chat_updating_scroll:
		return
	_chat_stick_to_bottom = _is_chat_at_bottom()

func _on_chat_gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_WHEEL_UP:
			var vsb := _chat_log.get_v_scroll_bar()
			if vsb != null and vsb.max_value > vsb.page + 1.0:
				_chat_stick_to_bottom = false
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			call_deferred("_recheck_chat_bottom")

func _recheck_chat_bottom() -> void:
	if not _chat_updating_scroll:
		_chat_stick_to_bottom = _is_chat_at_bottom()

func _on_chat_meta_clicked(meta: Variant) -> void:
	var tag := str(meta)
	if tag.begins_with("step:"):
		var uid := tag.substr(5).to_int()
		if _stream.toggle_step(uid):
			_flush_chat_render(false)

func _render_chat(immediate: bool = false) -> void:
	if immediate or (Time.get_ticks_msec() - _chat_last_render_ms >= 75):
		_flush_chat_render()
	else:
		_chat_dirty = true

func _flush_chat_render(allow_follow: bool = true) -> void:
	if _chat_log == null or not is_instance_valid(_chat_log):
		return
	_chat_dirty = false
	_chat_last_render_ms = Time.get_ticks_msec()
	var vsb := _chat_log.get_v_scroll_bar()
	var stick := _chat_stick_to_bottom and allow_follow
	var saved_scroll := vsb.value if vsb != null else 0.0
	_chat_updating_scroll = true
	_chat_scroll_gen += 1
	var gen := _chat_scroll_gen
	_stream.render_into(_chat_log, _chat_rows)
	# Lay the text out now, while scroll signals are ignored. Left to the next draw,
	# the bar regrows line by line and each signal looks like a return to the bottom.
	_chat_log.get_content_height()
	_apply_chat_scroll(gen, stick, saved_scroll)
	call_deferred("_apply_chat_scroll", gen, stick, saved_scroll)

func _apply_chat_scroll(gen: int, stick: bool, saved_scroll: float) -> void:
	if gen != _chat_scroll_gen or not is_instance_valid(_chat_log):
		return
	var vsb := _chat_log.get_v_scroll_bar()
	if vsb != null:
		var max_top := maxf(0.0, vsb.max_value - vsb.page)
		vsb.value = max_top if stick else clampf(saved_scroll, 0.0, max_top)
	_chat_updating_scroll = false

func _sync_live_status(step: Dictionary, now_ms: int) -> void:
	if step.is_empty():
		return
	var notice := FreeStream.quiet_notice(step, now_ms)
	if not notice.is_empty():
		_set_status("Step %d · %s" % [int(step.step_num), notice], host.AMBER, true)
	else:
		var secs := FreeStream.elapsed_seconds(step, now_ms)
		_set_status("Step %d · %s · %d s" % [int(step.step_num), str(step.provider), secs], host.AMBER, true)

func _on_stream_thinking(delta: String) -> void:
	if cancel_requested or not is_instance_valid(self):
		return
	_stream.hold_head = not _chat_stick_to_bottom
	_stream.add_thinking(delta)
	_render_chat(false)

func _on_stream_text(delta: String) -> void:
	if cancel_requested or not is_instance_valid(self):
		return
	_stream.hold_head = not _chat_stick_to_bottom
	_stream.add_text(delta)
	_render_chat(false)

func _on_stream_tool(ev: Dictionary) -> void:
	if cancel_requested or not is_instance_valid(self):
		return
	var phase := str(ev.get("phase", ""))
	_stream.add_tool_event(ev)
	_render_chat(phase == "start" or phase == "done")

func _on_live_event(ev: Dictionary) -> void:
	if not is_instance_valid(self):
		return
	var kind := str(ev.get("kind", ""))
	match kind:
		"wait":
			var ph := str(ev.get("phase", "model"))
			var det := str(ev.get("detail", ""))
			if _stream.has_active_step():
				_stream.set_step_wait(ph, det)
			else:
				_stream.set_pre_wait(det)
			_render_chat(true)
		"step_start":
			if ev.has("rows"):
				_set_chat_rows(ev.rows)
			else:
				_reload_chat_rows()
			var step_num := int(ev.get("step", 1))
			var native := bool(ev.get("native_tools", true))
			_stream.begin_step(step_num, _provider_display_name(), native, _chat_rows.size() - 1)
			_chat_last_tick_sec = 0
			_sync_live_status(_stream.active_step(), _stream._now_ms())
			_render_chat(true)
		"model_done":
			_stream.on_model_done(ev.get("tool_calls", []), str(ev.get("text", "")), bool(ev.get("has_error", false)))
			_render_chat(true)
		"assistant_appended":
			if ev.has("rows"):
				_set_chat_rows(ev.rows)
			else:
				_reload_chat_rows()
			_stream.link_assistant_row(_chat_rows.size() - 1)
			_render_chat(true)
		"tool_exec_start":
			_stream.on_tool_exec_start(str(ev.get("id", "")), str(ev.get("name", "")), ev.get("arguments", {}) if ev.get("arguments") is Dictionary else {})
			if _stream.has_active_step():
				_sync_live_status(_stream.active_step(), _stream._now_ms())
			_render_chat(true)
		"tool_exec_done":
			_stream.on_tool_exec_done(str(ev.get("id", "")), str(ev.get("name", "")), bool(ev.get("is_error", false)))
			_render_chat(true)
		"step_end":
			_stream.finish_step(bool(ev.get("interrupted", false)), bool(ev.get("keep_assistant_row", false)))
			_chat_last_tick_sec = -1
			_render_chat(true)

func _render_details(diff: Dictionary = {}) -> void:
	var lines := PackedStringArray()
	var items: Dictionary = index_data.get("items", {})
	var sel_ctx := _selected_item_context()
	if not sel_ctx.is_empty():
		var cm_it: Dictionary = _clean_map_data().items[selected_item]
		lines.append("Item: %s (%s)\nCategory: %s (%s)\n" % [
			str(sel_ctx.name), str(sel_ctx.id), str(sel_ctx.category), str(sel_ctx.kind)
		])
		if not str(sel_ctx.get("level", "")).is_empty():
			var pl_s := (" · " + str(sel_ctx.place)) if not str(sel_ctx.get("place", "")).is_empty() else ""
			lines.append("Location: %s%s\n" % [str(sel_ctx.level), pl_s])
		if not str(sel_ctx.get("scene", "")).is_empty():
			lines.append("Scene: %s\n" % str(sel_ctx.scene))
		var lspans: Array = sel_ctx.get("lines", []) if sel_ctx.get("lines") is Array else []
		if not lspans.is_empty():
			var ls := PackedStringArray()
			for sp in lspans:
				if sp is Dictionary:
					var s_ln := int(sp.get("start", 0)); var e_ln := int(sp.get("end", s_ln))
					ls.append("%s:%d-%d" % [str(sp.file), s_ln, e_ln] if e_ln > s_ln else "%s:%d" % [str(sp.file), s_ln])
			lines.append("Lines:\n  %s\n" % "\n  ".join(ls))
		var nodes: Array = sel_ctx.get("nodes", []) if sel_ctx.get("nodes") is Array else []
		if not nodes.is_empty():
			lines.append("Nodes (%d): %s\n" % [nodes.size(), ", ".join(nodes.slice(0, 8))])
		if sel_ctx.get("pos") is Array: lines.append("Position: %s\n" % str(sel_ctx.pos))
		if not sel_ctx.get("members", []).is_empty(): lines.append("Items: %d\n" % sel_ctx.members.size())
		var parts: Array = cm_it.get("parts", []) if cm_it.get("parts") is Array else []
		if not parts.is_empty():
			var pnames := PackedStringArray()
			for p in parts.slice(0, 10):
				if p is Dictionary: pnames.append(str(p.get("name", "")))
			lines.append("Parts (%d): %s\n" % [parts.size(), ", ".join(pnames)])
		if sel_ctx.get("relations") is Dictionary and not sel_ctx.relations.is_empty():
			lines.append("Relations: %s\n" % JSON.stringify(sel_ctx.relations))
		var cfiles: Array = sel_ctx.get("files", []) if sel_ctx.get("files") is Array else []
		if not cfiles.is_empty():
			lines.append("Files (%d):\n  %s\n" % [cfiles.size(), "\n  ".join(cfiles)])
	elif selected_item.is_empty() or not items.has(selected_item):
		var cm := _clean_map_data()
		var cm_note := ""
		if _has_clean_map():
			var sc := CleanMap.summarize_counts(cm)
			cm_note = "\nClean map: %d levels · %d items%s" % [int(sc.levels), int(sc.present), (" · %d gone" % int(sc.gone)) if int(sc.gone) > 0 else ""]
		lines.append("Scope: Whole game\nMain scene: %s\nFiles: %d\nItems: %d%s\n" % [
			str(index_data.get("main_scene", "(none yet)")),
			index_data.get("files", []).size(),
			items.size(),
			cm_note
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
		var d := diff if not diff.is_empty() else FreeMake.diff_overlay(project_dir, overlay, selected_item, index_data, sel_ctx, _step_changes)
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
	var vu := FreeMake.summarize_venice_usage(_chat_rows)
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
	if _level_pick: _level_pick.disabled = active
	if _name_items_btn: _name_items_btn.disabled = active or not _has_clean_map() or not _can_name_items()
	if _rename_btn: _rename_btn.disabled = active or selected_item.is_empty() or not _has_clean_map() or not _clean_map_data().items.has(selected_item)
	_play_btn.text = "■ Stop Play" if playing else ("■ Cancel Play" if _play_waiting else "▶ Play")
	_sync_chat_target()

# The chat always shows what a message will change: the whole game or the picked item.
func _sync_chat_target() -> void:
	if _target_lbl == null: return
	var picked := not selected_item.is_empty()
	var item_name := _selection_name() if picked else ""
	_target_lbl.text = "·  Changing " + item_name if picked else "·  Whole game"
	_target_lbl.tooltip_text = selected_item
	_whole_btn.visible = picked
	_prompt_edit.placeholder_text = "Describe a change to %s..." % item_name if picked else "Add one thing, or describe a whole game..."

func _chat_whole_game() -> void:
	var root := _item_tree.get_root()
	var whole := root.get_first_child() if root != null else null
	if whole != null:
		whole.select(0)
		return
	selected_item = ""
	_render_details()
	_update_controls()
	_sync_selected_highlight()

func _sync_cam_from_meta(meta: Dictionary, adopt_pose: bool) -> void:
	var cam: Dictionary = meta.get("camera", {}) if meta.get("camera") is Dictionary else {}
	if cam.is_empty(): return
	var sr := float(cam.get("scene_radius", 0.0))
	if sr > 0.0:
		var changed_scale := absf(sr - _cam_scene_radius) > maxf(2.0, _cam_scene_radius * 0.35)
		_cam_scene_radius = sr
		if not _cam_speed_custom or changed_scale:
			_cam_speed = clampf(sr * 0.45, 2.5, 45.0)
	if not adopt_pose:
		return
	var pos_a = cam.get("pos")
	var look_a = cam.get("look")
	if pos_a is Array and pos_a.size() >= 3:
		_cam_pos = Vector3(float(pos_a[0]), float(pos_a[1]), float(pos_a[2]))
	if look_a is Array and look_a.size() >= 3:
		_cam_look = Vector3(float(look_a[0]), float(look_a[1]), float(look_a[2]))
	if cam.has("yaw"):
		view_yaw = fposmod(float(cam.yaw), 360.0)
	if cam.has("pitch"):
		view_pitch = clampf(float(cam.pitch), -85.0, 85.0)
	if cam.has("dist") and float(cam.dist) > 0.0:
		view_dist = float(cam.dist)
	elif pos_a is Array and look_a is Array and pos_a.size() >= 3 and look_a.size() >= 3:
		view_dist = maxf(0.5, _cam_pos.distance_to(_cam_look))
	_cam_ready = true

func _on_live_view_frame(info: Dictionary) -> void:
	if not is_instance_valid(self) or _closing:
		return
	var meta: Dictionary = info.get("meta", {}) if info.get("meta") is Dictionary else {}
	var was_loading := bool(info.get("was_loading", false))
	var fseq := int(info.get("seq", -1))
	var flight_ended := bool(info.get("flight_done", false)) and (_watch == null or not _watch.has_pending_render())
	_sync_cam_from_meta(meta, was_loading or flight_ended or not _cam_ready)
	if was_loading or fseq >= _orbit_wait_seq:
		_end_orbit_wait()
	if was_loading: _sync_pick_targets()

	# While Watch follows the build, FreeWatch updates UI via state_changed.
	if _watch != null and _watch.following and not _watch._active_job.is_empty():
		if was_loading:
			_live_reload_needed = false
			_live_fail_reason = ""
		return

	var tex: Texture2D = info.get("texture")
	if tex != null and _view_rect != null:
		_loading.hide()
		_retry_btn.visible = not _live_fail_reason.is_empty()
		_view_hint.tooltip_text = _live_fail_reason
		_stop_watch_audio()
		_text_preview_box.hide()
		_audio_preview_box.hide()
		_view_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		_view_rect.texture = tex
		_view_rect.show()
		_view_is_picture = false

	var world := _live_view.last_good_spec()
	var lv_id := str(world.get("level_id", ""))
	var lv_name := str(world.get("level_name", ""))
	var items_arr: Array = info.get("items", []) if info.get("items") is Array else []
	last_view = {
		"ok": true,
		"level_id": lv_id,
		"meta": meta,
		"items": items_arr,
		"runtime_items": meta.get("runtime_items", []) if meta.get("runtime_items") is Array else [],
		"jpg_bytes": PackedByteArray()
	}
	if _watch != null and was_loading and _live_refresh_waiting:
		_watch.show_refreshed_view(last_view, tex)

	if _watch_overlay != null:
		var matches := _show_frame_selection(meta)
		if was_loading and not matches: _live_view.set_highlight(_current_highlight_id())
		if not _live_fail_reason.is_empty():
			_watch_overlay.update_overlay(_watch_overlay.highlight_rect, _watch_overlay.badge_label, "Could not load view: " + _live_fail_reason)
	_sync_controls_hint()

	var perf: Dictionary = meta.get("perf", {}) if meta.get("perf") is Dictionary else {}
	var fps_val := float(info.get("fps", perf.get("fps", 0.0)))
	var tris := int(perf.get("triangles", 0))
	var sw := bool(perf.get("software_renderer", false))
	var iw := int(info.get("width", 0))
	var ih := int(info.get("height", 0))
	var pstr := (" · %.0f FPS · %dx%d · %d tris" % [fps_val, iw, ih, tris]) if not perf.is_empty() else ""
	if sw: pstr += " · software renderer"
	var lv_tag := (lv_name + " · ") if not lv_name.is_empty() else ""
	_view_hint.text = "%s%d items clickable · yaw %d° pitch %d°%s" % [lv_tag, items_arr.size(), roundi(view_yaw), roundi(view_pitch), pstr]
	if not _live_fail_reason.is_empty():
		_view_hint.text = "Keeping last view · " + _live_fail_reason
	elif world.has("screen_id"):
		_view_hint.text = _screen_caption()
	elif was_loading:
		if sw:
			_set_status("View updated using software renderer (%s) — graphics card was not used." % str(perf.get("adapter", "unknown")), host.AMBER, true)
		else:
			_set_status("View updated%s." % ((" (" + lv_name + ")") if not lv_name.is_empty() else ""))

	if _live_refresh_waiting and was_loading:
		_live_refresh_ok = true
		_live_refresh_err = ""
		_live_refresh_level_err = ""
		_live_refresh_done = true

func _on_live_view_failed(reason: String, info: Dictionary) -> void:
	if not is_instance_valid(self) or _closing:
		return
	_end_orbit_wait()
	_last_pick_camera = {}
	var lv_err := str(info.get("level_error", "")).strip_edges()
	if _live_refresh_waiting:
		_live_refresh_ok = false
		_live_refresh_err = reason
		_live_refresh_level_err = lv_err
		_live_refresh_done = true
		return
	if _watch != null and not _watch._active_job.is_empty():
		return
	# Keep last good view on screen with the reason.
	if not lv_err.is_empty():
		var lv := _selected_level()
		_show_level_unavailable(str(lv.get("name", "")), lv_err)
	else:
		if _watch_overlay != null and _view_rect != null and _view_rect.texture != null:
			_watch_overlay.update_overlay(_watch_overlay.highlight_rect, _watch_overlay.badge_label, "View error: " + reason)
		_view_message("View error · " + reason, true)
		_set_status(reason, host.AMBER)

func _orbit(dyaw: float, dpitch: float, ddist: float) -> void:
	view_yaw = fposmod(view_yaw + dyaw, 360.0)
	view_pitch = clampf(view_pitch + dpitch, -55.0, 80.0)
	if ddist != 0.0: view_dist = maxf(0.5, view_dist + ddist)
	var watch_turns := _watch_drives_view() and (not _user_has_camera() or _watch.is_render_busy())
	_manual_orbit = true
	if _cam_ready:
		_cam_pos = _orbit_cam_pos()
	if watch_turns:
		var vt := Index.view_target(index_data, selected_item) if not selected_item.is_empty() else ""
		_watch.request_manual_orbit(view_yaw, view_pitch, view_dist, vt)
		return
	if _live_view != null and _live_view.is_running() and not _live_view.is_loading() and _cam_ready:
		var sent := _live_view.set_camera(_cam_pos, view_yaw, view_pitch, _cam_dist(), _current_highlight_id(), true)
		if sent and (not _view_busy or _orbit_wait_seq >= 0):
			_orbit_wait_seq = _live_view._seq
			_view_busy = true
			_update_controls()
		return
	if busy or _view_busy: return
	_refresh_view()

func _watch_drives_view() -> bool:
	if _watch == null or not _watch.enabled:
		return false
	if busy:
		return true
	if not _screen_id.is_empty():
		return false
	if _watch.last_good_view.is_empty():
		return false
	var lv := _selected_level()
	if not lv.is_empty():
		if not CleanMap.level_call_arg(lv).is_empty():
			return false
		var lv_sc := str(lv.get("scene", ""))
		var main_sc := str(index_data.get("main_scene", ""))
		if not lv_sc.is_empty() and not main_sc.is_empty() and lv_sc != main_sc:
			return false
	return true

func _render_moved_camera() -> void:
	_manual_orbit = true
	if _watch_drives_view():
		var vt := Index.view_target(index_data, selected_item) if not selected_item.is_empty() else ""
		_watch.request_manual_orbit(view_yaw, view_pitch, view_dist, vt)
		return
	if _live_view != null and _live_view.is_running() and not _live_view.is_loading() and _cam_ready:
		_push_live_camera()
		return
	if busy or _view_busy: return
	_refresh_view()

static func _level_targets(data: Dictionary, level_id: String) -> Array:
	var targets := CleanMap.level_pick_targets(data, level_id)
	for target in targets:
		var item: Dictionary = data.items[target.id]
		if not target.has("nodes"):
			target.nodes = item.get("nodes", [])
		var parts: Array = item.get("parts", [])
		var nodes := parts.filter(func(part): return str(part.get("type", "")) != "MultiMeshCluster")
		target.clustered = nodes.size() < parts.size()
		target.places = nodes.map(func(part): return part.get("pos")).filter(func(pos): return pos is Array)
	return targets

# Loaded worlds and later map notifications use the same batch. A replacement
# map or game invalidates it, including any preparation still in flight.
func _prepare_targets(level_id: String, scene: String) -> Dictionary:
	var map := _clean_map_data()
	if not is_same(map, _pick_map):
		_pick_map = map
		_pick_batch = {}
	var batch := _pick_batch
	var key := level_id if not level_id.is_empty() else "scene:" + scene
	if batch.has(key): return batch[key]
	var levels := []
	for lv in map.get("levels", []):
		if (str(lv.id) == level_id) if not level_id.is_empty() else (str(lv.get("scene", "")) == scene):
			levels.append(str(lv.id))
	if levels.is_empty(): return {}
	# A rename mutates item fields. Geometry is immutable once published.
	var snapshot := {"items": {}}
	for id in map.items:
		snapshot.items[id] = map.items[id].duplicate()
	_pick_workers += 1
	var prepared: Dictionary = await BoxIO.in_background(self, func() -> Dictionary:
		var targets := []
		for id in levels:
			targets.append_array(_level_targets(snapshot, id))
		return {"targets": targets, "bytes": JSON.stringify(targets).to_utf8_buffer()}
	)
	_pick_workers -= 1
	if _closing or not is_same(batch, _pick_batch) or not is_same(map, _clean_map_data()): return {}
	batch[key] = prepared
	return prepared

# Watch loads worlds without a level, and the map can arrive after any world.
func _sync_pick_targets() -> void:
	if _live_view == null or not _has_clean_map(): return
	var world := _live_view.last_good_spec()
	if world.is_empty() or world.has("screen_id") or not str(world.get("model_file", "")).is_empty(): return
	var scene := str(world.get("scene", ""))
	if scene.is_empty(): scene = str(index_data.get("main_scene", ""))
	var batch := await _prepare_targets(str(world.get("level_id", "")), scene)
	if batch.is_empty() or batch.targets.is_empty() or not is_same(world, _live_view.last_good_spec()): return
	if not _live_view.set_pick_targets(batch.targets, batch.bytes): return
	_view_ids = {}
	# A click still waiting for its answer brings its own outline.
	if _live_view._picking and _live_view._selection_sent_ms > 0: return
	# Between Watch jobs the user's selection still needs its outline.
	if _watch == null or not _watch.enabled or not _watch.following or (_watch._active_job.is_empty() and not selected_item.is_empty()):
		_live_view.set_highlight(_current_highlight_id())

func _refresh_view(reset_cancel: bool = true, preserve_camera: bool = false) -> void:
	if busy or _view_busy or _live_view == null: return
	if not reset_cancel and cancel_requested: return
	var dirs := FreeMake.layout(project_dir)
	var upper := str(overlay.get("upper", ""))
	if not FileAccess.file_exists(dirs.game.path_join("project.godot")) and (upper.is_empty() or not FileAccess.file_exists(upper.path_join("project.godot"))):
		_view_message("No Godot project yet. Send a prompt below to build one.")
		return
	if not _world_visible() or not _play_handle.is_empty():
		_live_reload_needed = true
		if not _play_handle.is_empty():
			_view_hint.text = "The 3D view updates when Play ends."
		return
	var lv := _selected_level()
	_view_busy = true
	_pick_waiting = false
	_view_ids = {}
	_live_reload_needed = false
	_live_fail_reason = ""
	if reset_cancel:
		cancel_requested = false
	_update_controls()
	if not reset_cancel:
		# Give the completed chat and item updates a frame before view setup.
		await get_tree().process_frame
		if cancel_requested or _closing:
			_view_busy = false
			_update_controls()
			return
		if not _world_visible() or not _play_handle.is_empty():
			_view_busy = false
			_live_reload_needed = true
			_update_controls()
			return
	var lv_name := str(lv.get("name", ""))
	_view_message("Loading the world…")
	_set_status("Loading live 3D view%s inside bwrap..." % ((" (" + lv_name + ")") if not lv_name.is_empty() else ""))
	var lv_call := CleanMap.level_call_arg(lv) if not lv.is_empty() else ""
	var lv_scene := str(lv.get("scene", "")) if not lv.is_empty() else ""
	_live_world_rev += 1
	var spec := {
		"level_id": str(lv.get("id", "")),
		"level_name": lv_name,
		"source_key": "board|%s|%s|%d" % [project_dir, upper, _live_world_rev],
		"game_dir": str(dirs.game),
		"godot_cache_dir": str(dirs.godot_cache),
		"home_dir": dirs.root.path_join("views/latest"),
		"target": Index.view_target(index_data, selected_item) if lv_call.is_empty() else "",
		"highlight_id": _current_highlight_id(),
		"yaw": view_yaw,
		"pitch": view_pitch,
		"dist": view_dist if (_manual_orbit or preserve_camera) else 0.0,
		"game_camera": not _manual_orbit,
		"manual_orbit": _manual_orbit,
		"files_rev": _watch._files_rev if _watch != null else 0,
		"force_reload": true,
		"timeout_ms": 45000
	}
	if not upper.is_empty():
		spec.overlay_upper = upper
	if not lv_scene.is_empty():
		spec.scene = lv_scene
	if not lv_call.is_empty():
		spec.level_call = lv_call
	if not lv.is_empty():
		spec.hide_ui = true
	var shown := _screen_plan()
	_loaded_plan = shown
	if not shown.is_empty():
		for k in ["level_call", "hide_ui", "scene"]:
			spec.erase(k)
		spec.screen = true
		spec.screen_calls = shown.calls
		spec.screen_id = _screen_id
		spec.screen_note = shown.note
		spec.target = ""
		if not str(shown.scene).is_empty():
			spec.scene = shown.scene
	if preserve_camera and _cam_ready:
		spec.keep_camera = true
		spec.cam_pos = [_cam_pos.x, _cam_pos.y, _cam_pos.z]
		spec.yaw = view_yaw
		spec.pitch = view_pitch
		spec.dist = view_dist

	if _watch != null and _watch.is_render_busy():
		_watch.cancel_pending()
	_live_refresh_waiting = true
	_live_refresh_done = false
	_live_refresh_ok = false
	_live_refresh_err = ""
	_live_refresh_level_err = ""
	var gen: int = await _live_view.load_scene(spec)
	# The world is ready once its click targets are too.
	while (not _live_refresh_done or _pick_workers > 0) and _live_view.load_gen() == gen:
		if cancel_requested or _closing or not is_inside_tree():
			_live_view.stop(true)
			break
		if DisplayServer.get_name() == "headless":
			_live_view.poll(0.016)
			OS.delay_msec(10)
		await get_tree().process_frame
	_live_refresh_waiting = false
	_view_busy = false
	_update_controls()
	if cancel_requested or _closing or not is_instance_valid(self):
		_view_message("3D view stopped.", true)
		_set_status("Stopped.", host.AMBER)
		return
	if not _live_refresh_done or _live_view.load_gen() != gen:
		_view_hint.text = "3D view loading was interrupted."
		_live_reload_needed = _watch == null or not _watch.is_render_busy()
		_resume_live_view()
		return
	if not _live_refresh_level_err.is_empty():
		last_view = {"ok": false, "level_id": str(lv.get("id", "")), "level_error": _live_refresh_level_err, "items": [], "meta": {}, "jpg_bytes": PackedByteArray()}
		_show_level_unavailable(lv_name, _live_refresh_level_err)
		return
	if _live_refresh_ok:
		last_view.jpg_bytes = _live_view.ensure_crisp_jpg()
		_save_picture()
		_show_plain_view()
		_last_pick_camera = {}
		_show_frame_selection(last_view.meta)
		_sync_controls_hint()
		if not shown.is_empty():
			_view_hint.text = _screen_caption()
			_set_status(_view_hint.text, host.MINT)
	else:
		# Keep the last good picture on screen with the failure reason, and restore last good world if any.
		var err_s := _live_refresh_err if not _live_refresh_err.is_empty() else "Could not load 3D view."
		if _watch_overlay != null and _view_rect != null and _view_rect.texture != null:
			_watch_overlay.update_overlay(_watch_overlay.highlight_rect, _watch_overlay.badge_label, "Could not load view: " + err_s)
		_view_message("Could not render view: " + err_s, true)
		_set_status(err_s, host.AMBER)
		_live_fail_reason = err_s
		if not _live_view.has_last_good_snapshot() or str(_live_view.last_good_spec().get("level_id", "")) != str(lv.get("id", "")):
			_live_reload_needed = true
		else:
			_live_view.resume(_cam_pos, view_yaw, view_pitch, view_dist, _cam_ready)

func _pick_view_item(click_pos: Vector2) -> void:
	if last_view.is_empty() or not last_view.get("ok", false) or _view_rect.texture == null or _view_is_picture:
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
	pick_view_pixel(local)

func _clean_item_for_pick(picked: Dictionary) -> String:
	var cm_items: Dictionary = _clean_map_data().items
	var lid := str(last_view.get("level_id", "")); var raw_id := str(picked.get("id", ""))
	if not _clean_map_data().levels.any(func(lv): return str(lv.id) == lid): lid = ""
	if "@" in str(picked.get("path", raw_id)) and not picked.get("explicit_id", false): return ""
	var fits := func(cid) -> bool:
		return cm_items.has(cid) and str(cm_items[cid].get("status", "")) == "present" and (lid.is_empty() or CleanMap.shown_in(cm_items[cid], lid))
	for cid in [raw_id, Index.resolve_view_item(index_data, picked)]:
		if fits.call(cid): return cid
	var owners := cm_items.keys().filter(func(cid):
		var nodes: Array = cm_items[cid].get("nodes", [])
		return fits.call(cid) and (str(picked.get("path", raw_id)) in nodes or raw_id in nodes))
	if owners.size() > 1 and owners.slice(1).any(func(cid): return cm_items[cid].get("level_id") == cm_items[owners[0]].get("level_id")): return ""
	if not owners.is_empty(): return owners[0]
	var pslug := Index.slugify(str(picked.get("name", raw_id)))
	for cid in cm_items:
		if fits.call(cid) and Index.slugify(str(cm_items[cid].get("name", ""))) == pslug: return cid
	return ""

func pick_view_pixel(local_px: Vector2) -> void:
	if _live_view == null or _view_rect.texture == null or _live_view.last_good_spec().has("screen_id"): return
	var camera: Dictionary = last_view.get("meta", {}).get("camera", {})
	var uv := local_px / _view_rect.texture.get_size()
	# Sharpening changes frame number and resolution without changing the view.
	var repeat: bool = camera.get("pos") == _last_pick_camera.get("pos") and camera.get("look") == _last_pick_camera.get("look")
	repeat = repeat and ((uv - _last_pick_pos) * _view_rect.size).length() <= 3.0
	_last_pick_pos = uv
	_last_pick_camera = camera
	_live_view.set_highlight("", uv, _current_highlight_id() if repeat else "")

func _on_selection_ready(id: String, rect: Array, picked: bool) -> void:
	if picked:
		if _live_view.last_good_spec().has("screen_id"): return
		if id.is_empty():
			_last_pick_camera = {}
			return
		var hit := {"id": id, "path": id}
		for item in last_view.get("items", []):
			if item.get("path") == id or item.get("id") == id:
				hit = item
				break
		var pid := _clean_item_for_pick(hit) if _has_clean_map() else Index.resolve_view_item(index_data, hit)
		if pid.is_empty():
			_set_status("%s is not a tracked item yet." % id, host.AMBER)
			return
		_view_ids[pid] = id
		_screen_id = ""
		_pick_waiting = false
		if selected_item != pid:
			selected_item = pid
			if _has_clean_map(): _open_rows_to_selection()
			var row := _item_tree.get_root()
			while row != null:
				if row.get_metadata(0) is String and row.get_metadata(0) == pid:
					_open_row(row)
					_item_tree.set_block_signals(true)
					row.uncollapse_tree()
					row.select(0)
					_item_tree.set_block_signals(false)
					_item_tree.scroll_to_item(row)
					break
				row = row.get_next_in_tree()
			_render_details()
			_update_controls()
		_show_selection(rect)
		_set_status("Selected %s (%s)." % [_selection_name(), selected_item], host.MINT)
	elif id == _current_highlight_id():
		_show_selection(rect)

func _on_view_click(event: InputEvent) -> void:
	if event is InputEventKey:
		var kc: Key = event.keycode
		if not event.pressed:
			_move_keys.erase(kc)
		if event.ctrl_pressed or event.alt_pressed or event.meta_pressed or not _can_fly_camera():
			return
		if kc == KEY_ESCAPE and event.pressed:
			_clear_move_input()
			_view_rect.release_focus()
			_view_rect.accept_event()
			return
		if kc in [KEY_W, KEY_A, KEY_S, KEY_D, KEY_UP, KEY_DOWN, KEY_LEFT, KEY_RIGHT, KEY_Q, KEY_E, KEY_SHIFT]:
			if event.pressed and not event.echo:
				_move_keys[kc] = true
				if kc != KEY_SHIFT:
					_take_camera()
			_view_rect.accept_event()
		return
	if event is InputEventMouseButton:
		if event.pressed and _view_rect != null:
			_view_rect.grab_focus()
		if event.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN] and event.pressed:
			var up: bool = event.button_index == MOUSE_BUTTON_WHEEL_UP
			if _rmb_look or _has_move_keys():
				var max_spd := maxf(60.0, _cam_scene_radius * 4.0)
				_cam_speed = clampf(_cam_speed * (1.2 if up else (1.0 / 1.2)), 0.5, max_spd)
				_cam_speed_custom = true
				_view_hint.text = "Fly speed · %.1f m/s" % _cam_speed
				_view_rect.accept_event()
				return
			_take_camera()
			var cur_d := view_dist if view_dist > 0.0 else float(last_view.get("meta", {}).get("camera", {}).get("dist", 8.0))
			var max_d := maxf(120.0, _cam_scene_radius * 8.0)
			if _cam_ready:
				var fwd := _cam_forward(view_yaw, view_pitch)
				if up and cur_d <= 0.85:
					var glide := maxf(0.4, _cam_speed * 0.12)
					_cam_pos += fwd * glide
					_cam_look += fwd * glide
				else:
					view_dist = clampf(cur_d * (0.85 if up else 1.18), 0.8, max_d)
					_cam_pos = _cam_look - fwd * view_dist
				_manual_orbit = true
				_push_live_camera()
			else:
				view_dist = clampf(cur_d * (0.85 if up else 1.18), 1.5, max_d)
				_wheel_pending_ms = Time.get_ticks_msec() + 140
				_view_hint.text = "Manual camera · zoom %.1f" % view_dist
			_view_rect.accept_event()
			return
		if event.button_index == MOUSE_BUTTON_RIGHT:
			if event.pressed:
				_rmb_look = true
				_drag_active = false
				_drag_moved = false
				_drag_start = event.position
				_drag_last = event.position
			else:
				_rmb_look = false
			return
		if event.button_index == MOUSE_BUTTON_LEFT:
			if event.pressed:
				_drag_active = true
				_drag_moved = false
				_drag_start = event.position
				_drag_last = event.position
			else:
				var was_drag := _drag_moved
				_drag_active = false
				_drag_moved = false
				if was_drag:
					if not _cam_ready:
						_render_moved_camera()
				else:
					_pick_view_item(event.position)
	elif event is InputEventMouseMotion:
		if _rmb_look:
			var delta: Vector2 = event.position - _drag_last
			_drag_last = event.position
			_take_camera()
			view_yaw = fposmod(view_yaw - delta.x * 0.28, 360.0)
			view_pitch = clampf(view_pitch + delta.y * 0.25, -82.0, 82.0)
			_manual_orbit = true
			if _cam_ready:
				_cam_look = _cam_pos + _cam_forward(view_yaw, view_pitch) * _cam_dist()
				_push_live_camera()
			else:
				_view_hint.text = "Manual camera · yaw %d° pitch %d°" % [roundi(view_yaw), roundi(view_pitch)]
			return
		if _drag_active:
			var delta: Vector2 = event.position - _drag_last
			_drag_last = event.position
			if not _drag_moved and event.position.distance_to(_drag_start) >= 6.0:
				_drag_moved = true
				_take_camera()
			if _drag_moved:
				view_yaw = fposmod(view_yaw - delta.x * 0.42, 360.0)
				view_pitch = clampf(view_pitch + delta.y * 0.34, -55.0, 80.0)
				_manual_orbit = true
				if _cam_ready:
					_cam_pos = _orbit_cam_pos()
					_push_live_camera()
				else:
					_view_hint.text = "Manual camera · yaw %d° pitch %d° (release to render)" % [roundi(view_yaw), roundi(view_pitch)]

func _internet_enabled() -> bool:
	return bool(host.model.internet_access) if (host and host.get("model")) else Sandbox.load_internet_enabled()

func _on_send() -> void:
	if busy or _view_busy: return
	var text := _prompt_edit.text.strip_edges()
	if text.is_empty(): return
	if _needs_ai_setup():
		_set_status("Choose a model in AI setup to send this.", host.AMBER)
		_open_ai_setup()
		return
	if overlay.is_empty():
		var ov := FreeMake.open_overlay(project_dir)
		if not ov.ok:
			_set_status(str(ov.error), host.RED)
			return
		overlay = ov
		if _clean_map != null: _clean_map.set_overlay(overlay)
	_loading.hide()
	_retry_btn.hide()
	busy = true
	cancel_requested = false
	_chat_stick_to_bottom = true
	_chat_last_tick_sec = -1
	_step_changes = {}
	_stream.begin_turn()
	_prompt_edit.clear()
	_update_controls()
	var turn_ai := _naming_ai()
	var sel_ctx := _selected_item_context()
	var turn_opts := {
		"selected_item": selected_item,
		"known_index": index_data,
		"attachments": pending_attachments.duplicate(),
		"internet": _internet_enabled(),
		"provider_context_limit": int(host.model.context_limit) if (host and host.get("model") and int(host.model.get("context_limit")) > 0) else 0,
		"cancelled": func(): return cancel_requested,
		"notify": func(m):
			var msg := str(m)
			_set_status(msg, host.AMBER)
			if "Retrying in" in msg:
				_stream.set_step_wait("retry", msg)
				_render_chat(true),
		"on_chat": func():
			# assistant_appended just loaded and linked this row.
			if int(_stream.active_step().get("assistant_row", -1)) < 0:
				_reload_chat_rows()
				_render_chat(true)
			_render_details()
			_refresh_ai_header(),
		"on_live": _on_live_event,
		"on_step": func(ev):
			# The preview, Watch and the index all need the same overlay scan.
			var scan := Sandbox.overlay_changes.bind(FreeMake.layout(project_dir).game, overlay.upper)
			var changes: Dictionary = await BoxIO.in_background(self, scan)
			if cancel_requested: return
			_step_changes = changes
			ev.changes = _step_changes
			if _clean_map != null: _clean_map.on_step(ev)
			if _watch != null: await _watch.on_step(ev)
	}
	if not selected_item.is_empty() and not sel_ctx.is_empty():
		turn_opts.selected_context = sel_ctx
	if ask_tools_override.is_valid():
		turn_opts.ask_tools = ask_tools_override
	elif not ask_override.is_valid() and host and host.get("model") and host.model.supports_free_tools():
		turn_opts.ask_tools = func(sys: String, turns: Array, tools: Array) -> Dictionary:
			_active_call = ModelJobs.make_call(_on_stream_text, _on_stream_thinking, Callable(), Callable(), Callable(), _on_stream_tool)
			_active_call.build_id = overlay.id
			var res: Dictionary = await host.model.ask_free_tools(sys, turns, tools, host.ai_model, _active_call)
			_active_call = {}
			return res
		turn_opts.compact_tools = func(sys: String, turns: Array, tools: Array) -> Dictionary:
			_active_call = ModelJobs.make_call(_on_stream_text, _on_stream_thinking, Callable(), Callable(), Callable(), _on_stream_tool)
			var res: Dictionary = await host.model.compact_free_tools(sys, turns, tools, host.ai_model, _active_call)
			_active_call = {}
			return res
	else:
		turn_opts.ask = ask_override if ask_override.is_valid() else func(sys: String, prompt: String, imgs: Array) -> Dictionary:
			_active_call = ModelJobs.make_call(_on_stream_text, _on_stream_thinking, Callable(), Callable(), Callable(), _on_stream_tool)
			var res: Dictionary = await host.model.ask_free(sys, prompt, imgs, host.ai_model, {}, _active_call)
			_active_call = {}
			return res
	if attach_view_next and last_view.get("ok", false):
		if _live_view != null and _live_view.is_running() and not _live_view.is_loading() and (not _live_view.last_crisp or _live_view._needs_sharpen or _live_view._camera_dirty):
			_live_view.request_crisp_now()
			var cdl := Time.get_ticks_msec() + 2000
			while _live_view.is_running() and (_live_view.is_awaiting_frame() or not _live_view.last_crisp) and Time.get_ticks_msec() < cdl and not cancel_requested:
				if DisplayServer.get_name() == "headless":
					_live_view.poll(0.016)
					OS.delay_msec(10)
				await get_tree().process_frame
		last_view.jpg_bytes = _live_view.ensure_crisp_jpg()
		turn_opts.sent_view = {
			"jpg_bytes": last_view.jpg_bytes,
			"scene": str(last_view.get("meta", {}).get("scene", "")),
			"frame": int(last_view.get("meta", {}).get("frame", 0)),
			"camera": {"yaw": view_yaw, "pitch": view_pitch, "dist": view_dist, "target": selected_item}
		}
	var sent_view_next := attach_view_next
	pending_attachments.clear()
	attach_view_next = false
	host._style_button(_send_view_btn, false)
	_update_attach_label()

	# Watch compares the first step with the files as they are now.
	if _watch != null: await _watch.begin_build(self, project_dir, overlay)
	var res := await FreeMake.run_turn(self, project_dir, overlay, text, turn_opts)
	if not is_instance_valid(self) or not is_inside_tree():
		return
	# Publish the completed turn separately from the final index and view.
	await get_tree().process_frame
	busy = false
	_update_controls()
	_stream.set_pre_wait("")
	var stopped: bool = bool(res.get("cancelled", false)) or cancel_requested
	if _stream.has_active_step():
		_stream.finish_step(stopped or not res.get("ok", false))
	if res.get("unsent", false):
		_prompt_edit.text = text
		pending_attachments = turn_opts.attachments
		attach_view_next = sent_view_next
		host._style_button(_send_view_btn, attach_view_next)
		_update_attach_label()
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
		# An unfinished step may have changed files the 3D view has not seen.
		if _watch != null: _watch._files_rev += 1
	await _refresh_all(idx, res if res.ok and not stopped else {})
	if _closing: return
	if _clean_map != null:
		if not stopped and res.get("ok", false): _request_names(turn_ai, false)
		else: _clean_map.request_refresh(false)
	if not stopped and res.get("ok", false) and not res.get("asked_user", false):
		var watch_handled := _screen_id.is_empty() and _watch != null and _watch.enabled and _watch.following and _watch.panel_visible and (_watch.is_render_busy() or not _watch.last_good_view.is_empty())
		if not watch_handled:
			await _refresh_view(false, _manual_orbit and _cam_ready)

func _on_stop() -> void:
	cancel_requested = true
	_pick_batch = {}
	if not busy: _pick_waiting = false
	_end_orbit_wait()
	if _watch != null:
		_watch.cancel_pending()
	if _live_view != null and _live_view.is_loading():
		_live_view.stop(true)
	if _clean_map != null:
		_clean_map.cancel()
		if not _closing: _clean_map.request_refresh(false)
	if host and host.get("model"):
		if not _active_call.is_empty() and host.model.has_method("cancel_call"):
			host.model.cancel_call(_active_call)
		host.model.cancel_request()

func _on_apply(allow_large: bool = false) -> void:
	if busy or _view_busy or overlay.is_empty(): return
	_view_busy = true
	_importing = true # Play waits until the files and their imports are in place.
	cancel_requested = false
	_update_controls()
	_set_status("Applying changes...")
	var res: Dictionary = await BoxIO.in_background(self, _apply_files.bind(project_dir, overlay, "Edit " + (selected_item if selected_item else "game"), allow_large, str(index_data.get("files_key", ""))))
	if not res.ok:
		_importing = false
		_view_busy = false
		_update_controls()
		if _closing: return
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
	if _clean_map != null: _clean_map.set_overlay(overlay)
	if _imports_dirty:
		_set_status("Applied revision %d. Updating read-only import cache..." % int(res.rev), host.MINT)
		await _sync_imports()
	_importing = false
	if res.has("files_key"):
		index_data.files_key = res.files_key
		await _refresh_all(index_data)
		_view_busy = false
		_update_controls()
	else:
		await _reindex()
	if _clean_map != null:
		_clean_map.request_refresh(true, _last_play_outputs)
	if not cancel_requested and _play_handle.is_empty():
		if not _view_shows_current_files():
			await _refresh_view(false, _manual_orbit and _cam_ready)
		_set_status("Saved revision %d." % int(res.rev), host.MINT)
	elif cancel_requested:
		_set_status("Saved revision %d (preview stopped)." % int(res.rev), host.AMBER)

# Runs in the background. When index_key still describes the build's files, the
# result carries the key of the same files in the game, so the item list stays valid.
static func _apply_files(project: String, applied: Dictionary, label: String, allow_large: bool, index_key: String) -> Dictionary:
	var game: String = FreeMake.layout(project).game
	var index_is_current := index_key == Index.files_key(Index.effective_files(game, applied.upper))
	var res := FreeMake.apply_overlay(project, applied, label, {"allow_large_files": allow_large})
	if res.ok and index_is_current: res.files_key = Index.files_key(Index.effective_files(game))
	return res

func _view_shows_current_files() -> bool:
	if _watch == null or _watch.is_render_busy() or _live_view == null: return false
	if not _live_view.is_running() or _live_view.is_loading() or _live_reload_needed or not _live_fail_reason.is_empty(): return false
	var world := _live_view.last_good_spec()
	return str(world.get("model_file", "")).is_empty() and int(world.get("files_rev", -1)) == _watch._files_rev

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
	_forget_live_world(true)
	_view_busy = true
	cancel_requested = false
	_update_controls()
	if _clean_map != null:
		await _clean_map.attach(self, project_dir, overlay, _last_play_outputs)
	await _refresh_all()
	_view_busy = false
	_update_controls()
	if _closing or cancel_requested: return
	_on_refresh()
	_set_status("Discarded unapplied overlay changes.")

func _on_undo() -> void:
	await _undo_or_redo(true)

func _on_redo() -> void:
	await _undo_or_redo(false)

func _undo_or_redo(is_undo: bool) -> void:
	if busy or _view_busy: return
	_view_busy = true
	_importing = true
	cancel_requested = false
	_update_controls()
	var travel: Callable = FreeMake.undo if is_undo else FreeMake.redo
	var res: Dictionary = await BoxIO.in_background(self, travel.bind(project_dir))
	if not res.ok:
		_importing = false
		_view_busy = false
		_update_controls()
		_set_status(str(res.error), host.AMBER)
		return
	if _imports_dirty: await _sync_imports()
	_importing = false
	await _reindex()
	if _clean_map != null:
		_clean_map.request_refresh(true, _last_play_outputs)
	if not cancel_requested and _play_handle.is_empty():
		await _refresh_view(false, _manual_orbit and _cam_ready)
	if _play_handle.is_empty():
		_set_status("%s revision %d." % ["Undid" if is_undo else "Redid", int(res.rev)], host.MINT)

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
	_pause_live_view()
	var dirs := FreeMake.layout(project_dir)
	var res := Sandbox.start_play({
		"game_dir": dirs.game,
		"godot_cache_dir": dirs.godot_cache,
		"save_dir": dirs.saves,
		"log_path": str(dirs.logs).path_join("play.log"),
		"internet": _internet_enabled()
	})
	if not res.ok:
		_resume_live_view()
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
	if _clean_map != null:
		_clean_map.request_refresh(true, _last_play_outputs)
	_update_controls()
	if not _closing: _refresh_all()
	_resume_live_view()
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
