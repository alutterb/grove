extends SceneTree
## Tests for persistent sandboxed LiveView + WASD/mouse fly-cam in FreeBoard:
## - BoxIO raw RGB8 frame & metadata security (symlinks, pixel bombs, truncated/bad headers, encoded objects)
## - Two distinct game kinds: small .tscn game (with running rules/tween frozen in view + noisy stdout) and wide open-landscape game (dynamic speed/clip)
## - Click focus, WASD/Arrows/Q/E/Shift movement, editor shortcuts passing through, RMB freelook, wheel zoom & speed, left-click picking, highlight, turn buttons, one-line key hint
## - Typing in chat never moves the camera
## - Crisp full-res picture for Send view (even right after moving)
## - Reload keeps old picture (no blank gap) and preserves user camera; broken script keeps last good view + reason
## - One owner per state: stale frames, Watch and other projects never replace the user's camera or world; interrupted loads are redone
## - Heat & lifecycle: 0 GPU frames drawn when idle; <= 1 view process under rapid reloads; hide/Play/close/SIGKILL leave 0 orphan processes

const BoxIO = preload("res://addons/grove/box_io.gd")
const Sandbox = preload("res://addons/grove/sandbox.gd")
const Index = preload("res://addons/grove/free_index.gd")
const FreeMake = preload("res://addons/grove/free_make.gd")
const CleanMap = preload("res://addons/grove/clean_map.gd")
const LiveView = preload("res://addons/grove/live_view.gd")
const FreeBoard = preload("res://addons/grove/free_board.gd")
const Studio = preload("res://addons/grove/studio.gd")
const LivePick = preload("res://addons/grove/sandbox_helpers/live_pick.gd")
const Needs = preload("res://tests/sandbox_needs.gd")

var checks := 0
var failures := 0

func _check(cond: bool, msg: String) -> void:
	checks += 1
	if not cond:
		failures += 1
		printerr("FAILED: ", msg)

func _initialize() -> void:
	call_deferred("_run")

func _count_procs(needle: String, prefix: String = "") -> int:
	var n := 0
	var d := DirAccess.open("/proc")
	if d == null: return 0
	for entry in d.get_directories():
		if not entry.is_valid_int(): continue
		var f := FileAccess.open("/proc/%s/cmdline" % entry, FileAccess.READ)
		if f == null: continue
		var raw := f.get_buffer(4096)
		f.close()
		for i in raw.size():
			if raw[i] == 0: raw[i] = 32
		var cmd := raw.get_string_from_utf8()
		if not prefix.is_empty() and not cmd.begins_with(prefix):
			continue
		if needle in cmd:
			n += 1
	return n

func _pid_alive(pid: int) -> bool:
	return pid > 0 and DirAccess.dir_exists_absolute("/proc/%d" % pid)

func _make_raw_frame(seq: int, w: int, h: int, fill_byte: int = 120) -> PackedByteArray:
	var b := PackedByteArray()
	b.resize(LiveView.RAW_HEADER_BYTES + w * h * 3)
	b.encode_u32(0, LiveView.RAW_MAGIC)
	b.encode_u32(4, seq)
	b.encode_u32(8, w)
	b.encode_u32(12, h)
	for i in range(LiveView.RAW_HEADER_BYTES, b.size()):
		b[i] = fill_byte
	return b

func test_raw_frame_and_box_security(tmp: String) -> void:
	var hdir := tmp.path_join("sec_home")
	DirAccess.make_dir_recursive_absolute(hdir)

	# 1) Valid raw RGB8 frame decodes cleanly
	BoxIO.write_host_file_safe(hdir.path_join("slot_0.raw"), _make_raw_frame(7, 8, 6, 90))
	var ok_r := LiveView.read_verified_raw_frame(hdir, 0, 7)
	_check(ok_r.ok and ok_r.width == 8 and ok_r.height == 6 and ok_r.image != null, "read_verified_raw_frame accepts valid RGB8 frame")

	# 2) Stale sequence rejected
	var stale_r := LiveView.read_verified_raw_frame(hdir, 0, 8)
	_check(not stale_r.ok, "read_verified_raw_frame rejects mismatched seq")

	# 3) Symlinked slot refused
	OS.execute("/usr/bin/ln", ["-sf", "/etc/passwd", hdir.path_join("slot_1.raw")])
	var sym_r := LiveView.read_verified_raw_frame(hdir, 1)
	_check(not sym_r.ok and "symlink" in str(sym_r.get("error", "")).to_lower(), "read_verified_raw_frame refuses symlink slot")

	# 4) Wrong magic & truncated header refused
	BoxIO.write_host_file_safe(hdir.path_join("slot_2.raw"), "NOT_A_RAW_FRAME_HEADER".to_utf8_buffer())
	var bad_m := LiveView.read_verified_raw_frame(hdir, 2)
	_check(not bad_m.ok, "read_verified_raw_frame refuses wrong magic")
	BoxIO.write_host_file_safe(hdir.path_join("slot_2.raw"), PackedByteArray([1, 2, 3]))
	var trunc_r := LiveView.read_verified_raw_frame(hdir, 2)
	_check(not trunc_r.ok, "read_verified_raw_frame refuses truncated header")

	# 5) Pixel bomb (16384x16384) refused before allocation
	var bomb := PackedByteArray()
	bomb.resize(16)
	bomb.encode_u32(0, LiveView.RAW_MAGIC)
	bomb.encode_u32(4, 1)
	bomb.encode_u32(8, 16384)
	bomb.encode_u32(12, 16384)
	BoxIO.write_host_file_safe(hdir.path_join("slot_2.raw"), bomb)
	var bomb_r := LiveView.read_verified_raw_frame(hdir, 2)
	_check(not bomb_r.ok, "read_verified_raw_frame refuses 16384x16384 pixel bomb")

	# 6) Mismatched byte length refused
	var short_b := _make_raw_frame(3, 8, 6, 40).slice(0, 50)
	BoxIO.write_host_file_safe(hdir.path_join("slot_2.raw"), short_b)
	var short_r := LiveView.read_verified_raw_frame(hdir, 2)
	_check(not short_r.ok, "read_verified_raw_frame refuses wrong payload byte length")

	# 7) Metadata with encoded Object refused (allow_objects=false)
	var obj := Node.new()
	BoxIO.write_host_file_safe(hdir.path_join("slot_0.gbytes"), var_to_bytes_with_objects({"evil": obj}))
	obj.free()
	var meta_bad := LiveView.read_verified_meta(hdir, 0)
	_check(not meta_bad.ok, "read_verified_meta refuses encoded Objects in slot_0.gbytes")

	# 8) Plain metadata accepted
	BoxIO.write_host_file_safe(hdir.path_join("slot_0.gbytes"), var_to_bytes({"ok": true, "camera": {"yaw": 12.0}}))
	var meta_ok := LiveView.read_verified_meta(hdir, 0)
	_check(meta_ok.ok and float(meta_ok.meta.camera.yaw) == 12.0, "read_verified_meta accepts plain data dictionary")

func _build_small_tscn_game(proj_dir: String) -> void:
	FreeMake.init_project(proj_dir)
	var g: String = str(FreeMake.layout(proj_dir).game)
	BoxIO.write_regular_text(g, "project.godot", "config_version=5\n[application]\nconfig/name=\"Tiny Courtyard\"\nrun/main_scene=\"res://main.tscn\"\n[rendering]\nrenderer/rendering_method=\"gl_compatibility\"\n")
	BoxIO.write_regular_text(g, "main.gd", """extends Node3D
var ticks := 0
func _ready():
	# Print noisy stdout lines to prove protocol ignores random game prints!
	print("GAME_BOOT_NOISE hello world")
	print("GROVE_FAKE_LINE should be ignored")
	var tw := create_tween().set_loops()
	tw.tween_property($Spinner, "position:x", 25.0, 0.25)
func _process(dt):
	ticks += 1
	$Spinner.position.y += 100.0 * dt
""")
	BoxIO.write_regular_text(g, "main.tscn", """[gd_scene load_steps=6 format=3]
[ext_resource type="Script" path="res://main.gd" id="1"]
[sub_resource type="PlaneMesh" id="2"]
size = Vector2(20, 20)
[sub_resource type="BoxMesh" id="3"]
size = Vector3(2, 3, 2)
[sub_resource type="SphereMesh" id="4"]
radius = 1.0
height = 2.0
[sub_resource type="StandardMaterial3D" id="5"]
albedo_color = Color(0.9, 0.25, 0.2, 1)
[node name="Courtyard" type="Node3D"]
script = ExtResource("1")
[node name="Sun" type="DirectionalLight3D" parent="."]
rotation_degrees = Vector3(-45, 30, 0)
[node name="Ground" type="MeshInstance3D" parent="."]
mesh = SubResource("2")
[node name="Pillar" type="MeshInstance3D" parent="."]
position = Vector3(-4, 1.5, 0)
mesh = SubResource("3")
material_override = SubResource("5")
metadata/grove_id = "pillar"
[node name="Spinner" type="MeshInstance3D" parent="."]
position = Vector3(3, 1.0, 0)
mesh = SubResource("4")
metadata/grove_id = "spinner"
""")

func _build_open_landscape_game(proj_dir: String) -> void:
	FreeMake.init_project(proj_dir)
	var g: String = str(FreeMake.layout(proj_dir).game)
	BoxIO.write_regular_text(g, "project.godot", "config_version=5\n[application]\nconfig/name=\"Open Valley\"\nrun/main_scene=\"res://valley.tscn\"\n[rendering]\nrenderer/rendering_method=\"gl_compatibility\"\n")
	BoxIO.write_regular_text(g, "valley.gd", """extends Node3D
func _ready():
	var ground := MeshInstance3D.new()
	ground.name = "ValleyFloor"
	var pm := PlaneMesh.new(); pm.size = Vector2(360, 360)
	ground.mesh = pm
	add_child(ground)
	for pair in [["NorthPeak", Vector3(0, 18, -110)], ["EastRidge", Vector3(95, 14, 20)], ["WatchTower", Vector3(0, 5, -18)]]:
		var m := MeshInstance3D.new()
		m.name = pair[0]
		m.set_meta("grove_id", pair[0].to_lower())
		var bm := BoxMesh.new(); bm.size = Vector3(14, 28, 14) if pair[0] != "WatchTower" else Vector3(4, 10, 4)
		m.mesh = bm
		m.position = pair[1]
		add_child(m)
""")
	BoxIO.write_regular_text(g, "valley.tscn", """[gd_scene load_steps=2 format=3]
[ext_resource type="Script" path="res://valley.gd" id="1"]
[node name="Valley" type="Node3D"]
script = ExtResource("1")
[node name="Sun" type="DirectionalLight3D" parent="."]
rotation_degrees = Vector3(-35, -40, 0)
""")

func _wait_board_idle(fb, max_ms: int = 50000) -> void:
	var dl := Time.get_ticks_msec() + max_ms
	while (fb._view_busy or (fb._live_view != null and fb._live_view.is_loading())) and Time.get_ticks_msec() < dl:
		if fb._live_view != null:
			fb._live_view.poll(0.016)
		OS.delay_msec(10)
		await process_frame

func _wait_live_frames(fb, min_frames: int, max_ms: int = 5000) -> void:
	var dl := Time.get_ticks_msec() + max_ms
	while fb._live_view != null and int(fb._live_view.stats.frames) < min_frames and Time.get_ticks_msec() < dl:
		fb._process(0.03)
		OS.delay_msec(10)
		await process_frame

func _wait_crisp_idle(fb, max_ms: int = 4000) -> void:
	var dl := Time.get_ticks_msec() + max_ms
	while fb._live_view != null and (not fb._live_view.is_idle() or not fb._live_view.last_crisp) and Time.get_ticks_msec() < dl:
		fb._process(0.02)
		OS.delay_msec(10)
		await process_frame

func _key_ev(kc: Key, pressed: bool) -> InputEventKey:
	var ev := InputEventKey.new()
	ev.keycode = kc
	ev.physical_keycode = kc
	ev.pressed = pressed
	return ev

func test_small_tscn_game_and_controls(tmp: String) -> void:
	var proj := tmp.path_join("small_tscn")
	_build_small_tscn_game(proj)
	var studio := Studio.new()
	root.add_child(studio)
	await process_frame
	studio.model.internet_access = false
	studio._free_make(proj)
	await process_frame
	var fb = studio.free_board
	await _wait_board_idle(fb)

	# 1) Load live view & verify rules frozen (Spinner stays at pos ~(3,1,0), NOT flown to y>100 or x=25!)
	_check(fb.last_view.get("ok", false) and fb._view_rect.texture != null, "Opening renders the world without Play or Refresh")
	_check(fb._live_view.is_running() and int(fb._live_view.stats.loads) == 1, "Single persistent live view process started")
	_check(not fb._watch_overlay.controls_hint.is_empty(), "One-line controls hint shown inside 3D view")
	var spinner_pos := []
	for it in fb.last_view.get("items", []):
		if it is Dictionary and str(it.get("id", "")) == "spinner" and not bool(it.get("clean_map_target", false)):
			spinner_pos = it.get("pos", [])
			break
	_check(spinner_pos.size() == 3 and absf(float(spinner_pos[0]) - 3.0) < 0.05 and absf(float(spinner_pos[1]) - 1.0) < 0.05, "Game rules/tweens paused after boot (spinner pos=%s)" % str(spinner_pos))

	# 2) Verify idle draws 0 frames!
	await _wait_crisp_idle(fb)
	var idle_f0 := int(fb._live_view.stats.frames)
	for _i in 20:
		fb._process(0.02)
		OS.delay_msec(15)
		await process_frame
	_check(int(fb._live_view.stats.frames) == idle_f0, "Idle view draws 0 frames (before=%d after=%d)" % [idle_f0, int(fb._live_view.stats.frames)])
	var select_ms := []
	for _i in 3:
		await create_timer(0.6).timeout
		var asked := Time.get_ticks_msec()
		_check((await _ask(fb._live_view, "pillar")).get("id") == "pillar", "An idle view answers a selection")
		select_ms.append(Time.get_ticks_msec() - asked)
	_check(select_ms.min() < 250, "An idle Compatibility view answers without a noticeable delay (got %s ms)" % [select_ms])

	# 3) Click view -> focus -> WASD + E + Shift moves camera continuously on SAME process!
	var click_ev := InputEventMouseButton.new()
	click_ev.button_index = MOUSE_BUTTON_LEFT; click_ev.pressed = true; click_ev.position = Vector2(20, 20)
	fb._on_view_click(click_ev)
	click_ev = InputEventMouseButton.new()
	click_ev.button_index = MOUSE_BUTTON_LEFT; click_ev.pressed = false; click_ev.position = Vector2(20, 20)
	fb._on_view_click(click_ev)
	_check(fb._view_rect.has_focus(), "Clicking view grants keyboard focus")
	var pos0: Vector3 = fb._cam_pos
	var loads_before := int(fb._live_view.stats.loads)
	var f_before := int(fb._live_view.stats.frames)
	fb._on_view_click(_key_ev(KEY_W, true))
	fb._on_view_click(_key_ev(KEY_E, true))
	fb._on_view_click(_key_ev(KEY_SHIFT, true))
	await _wait_live_frames(fb, f_before + 4, 4000)
	fb._on_view_click(_key_ev(KEY_W, false))
	fb._on_view_click(_key_ev(KEY_E, false))
	fb._on_view_click(_key_ev(KEY_SHIFT, false))
	_check(fb._cam_pos.distance_to(pos0) > 0.5 and fb._cam_pos.y > pos0.y + 0.1, "WASD + E + Shift moves camera in 3D (from %s to %s)" % [pos0, fb._cam_pos])
	_check(int(fb._live_view.stats.loads) == loads_before and int(fb._live_view.stats.frames) >= f_before + 4, "Continuous movement reuses the SAME view process (loads=%d, frames=%d->%d)" % [int(fb._live_view.stats.loads), f_before, int(fb._live_view.stats.frames)])

	# 4) Right-drag freelook rotates in place (pos stays fixed, yaw/pitch change)
	var pos_rmb: Vector3 = fb._cam_pos
	var yaw0: float = fb.view_yaw
	var pitch0: float = fb.view_pitch
	var rmb_d := InputEventMouseButton.new()
	rmb_d.button_index = MOUSE_BUTTON_RIGHT; rmb_d.pressed = true; rmb_d.position = Vector2(120, 120)
	fb._on_view_click(rmb_d)
	var rmb_m := InputEventMouseMotion.new()
	rmb_m.position = Vector2(180, 95)
	fb._on_view_click(rmb_m)
	# Wheel while holding RMB adjusts fly speed!
	var spd0: float = fb._cam_speed
	var wh := InputEventMouseButton.new()
	wh.button_index = MOUSE_BUTTON_WHEEL_UP; wh.pressed = true; wh.position = Vector2(180, 95)
	fb._on_view_click(wh)
	var rmb_u := InputEventMouseButton.new()
	rmb_u.button_index = MOUSE_BUTTON_RIGHT; rmb_u.pressed = false; rmb_u.position = Vector2(180, 95)
	fb._on_view_click(rmb_u)
	_check(fb._cam_pos.distance_to(pos_rmb) < 0.01 and absf(fb.view_yaw - yaw0) > 5.0 and absf(fb.view_pitch - pitch0) > 2.0, "RMB drag rotates camera in place (yaw %.1f->%.1f, pitch %.1f->%.1f)" % [yaw0, fb.view_yaw, pitch0, fb.view_pitch])
	_check(fb._cam_speed > spd0, "Wheel during RMB adjusts fly speed (%.2f -> %.2f)" % [spd0, fb._cam_speed])

	# Wait for automatic crisp sharpen after stopping
	await _wait_crisp_idle(fb)
	_check(fb._live_view.last_crisp and fb._view_rect.texture.get_width() == LiveView.CRISP_W, "Stopping sharpens automatically to %dx%d (got %dx%d)" % [LiveView.CRISP_W, LiveView.CRISP_H, fb._view_rect.texture.get_width(), fb._view_rect.texture.get_height()])

	# 5) Typing in chat NEVER moves the camera
	fb._prompt_edit.grab_focus()
	await process_frame
	var chat_pos0: Vector3 = fb._cam_pos
	var chat_yaw0: float = fb.view_yaw
	_check(not fb._view_rect.has_focus(), "Focusing chat removes focus from 3D view")
	for kc in [KEY_W, KEY_A, KEY_S, KEY_D, KEY_Q, KEY_E, KEY_UP]:
		fb._on_view_click(_key_ev(kc, true))
		fb._process(0.05)
		fb._on_view_click(_key_ev(kc, false))
	_check(fb._cam_pos.distance_to(chat_pos0) < 0.001 and absf(fb.view_yaw - chat_yaw0) < 0.001, "Typing in chat never moves the camera")

	# 6) Reload after edit keeps old texture (no blank gap!) and preserves user camera pose!
	var saved_pos: Vector3 = fb._cam_pos
	var saved_yaw: float = fb.view_yaw
	var saved_pitch: float = fb.view_pitch
	var tex_before: Texture2D = fb._view_rect.texture
	var saw_null_tex := false
	fb._refresh_view(true, true)
	while fb._view_busy:
		if fb._view_rect.texture == null:
			saw_null_tex = true
		fb._process(0.02)
		OS.delay_msec(10)
		await process_frame
	_check(not saw_null_tex and fb._view_rect.texture != null and tex_before != null, "Reload never shows a blank gap (old picture stays until new one arrives)")
	_check(fb._cam_pos.distance_to(saved_pos) < 0.05 and absf(angle_difference(deg_to_rad(fb.view_yaw), deg_to_rad(saved_yaw))) < 0.05, "Reload preserves user camera pose (%s vs %s)" % [fb._cam_pos, saved_pos])

	# 7) Broken game script keeps last good view on screen with reason!
	var g: String = str(FreeMake.layout(proj).game)
	var good_gd := FileAccess.get_file_as_string(g.path_join("main.gd"))
	BoxIO.write_regular_text(g, "main.gd", "extends Node3D\n@@@SYNTAX_BROKEN\n")
	await fb._refresh_view(true, true)
	_check(fb._view_rect.texture != null and ("could not" in fb._view_hint.text.to_lower() or "error" in fb._view_hint.text.to_lower() or "keeping" in fb._view_hint.text.to_lower()), "Broken script keeps last good picture with reason (hint=%s)" % fb._view_hint.text)
	BoxIO.write_regular_text(g, "main.gd", good_gd)
	await fb._refresh_view(true, true)
	_check(fb._live_view.is_running(), "View recovers cleanly once script is fixed")

	# 8) Send view encodes crisp full-res JPEG even if triggered right after moving!
	fb._view_rect.grab_focus()
	fb._on_view_click(_key_ev(KEY_D, true))
	fb._process(0.04)
	fb._on_view_click(_key_ev(KEY_D, false))
	fb.attach_view_next = true
	var got_sent := {"bytes": PackedByteArray(), "mime_type": ""}
	fb.ask_override = func(_s: String, _p: String, imgs: Array) -> Dictionary:
		if not imgs.is_empty():
			got_sent.mime_type = imgs[0].get("mime_type", "")
			got_sent.bytes = Marshalls.base64_to_raw(str(imgs[0].get("data", "")))
		return {"raw": "Noted."}
	fb._prompt_edit.text = "Check this angle"
	fb._on_send()
	var sdl := Time.get_ticks_msec() + 20000
	while fb.busy and Time.get_ticks_msec() < sdl:
		fb._process(0.02)
		OS.delay_msec(10)
		await process_frame
	var sent_img := Image.new()
	_check(got_sent.mime_type == "image/jpeg", "Send view labels the picture as JPEG")
	var sent_ok: bool = not got_sent.bytes.is_empty() and sent_img.load_jpg_from_buffer(got_sent.bytes) == OK
	var expected := Vector2i(LiveView.CRISP_W, LiveView.CRISP_H)
	_check(sent_ok and sent_img.get_size() == expected, "Send view sends a crisp %s JPEG (got %s)" % [expected, sent_img.get_size()])

	# 9) Hide stops both bwrap and private display; Show resumes seamlessly!
	fb.hide()
	fb._process(0.02)
	await process_frame
	_check(not fb._live_view.is_running() and fb._live_view._disp.is_empty(), "Hiding FreeBoard stops both bwrap and private display")
	fb.show()
	fb._process(0.02)
	await _wait_board_idle(fb)
	_check(fb._live_view.is_running(), "Showing FreeBoard resumes live view seamlessly")

	# 9b) Play suspends live view while running and Stop Play resumes it cleanly!
	fb._live_view.suspend()
	_check(not fb._live_view.is_running() and fb._live_view._disp.is_empty(), "Play suspend stops live view and private display")
	fb._finish_play()
	await _wait_board_idle(fb)
	_check(fb._live_view.is_running(), "Finishing Play resumes live view seamlessly")

	# 10) Close leaves ZERO view processes and ZERO private displays!
	var disp_tag := "w-%d-" % OS.get_process_id()
	fb.close_board()
	var cdl := Time.get_ticks_msec() + 10000
	while studio.free_board != null and Time.get_ticks_msec() < cdl:
		await process_frame
	studio.queue_free()
	await process_frame
	OS.delay_msec(100)
	_check(_count_procs(disp_tag) == 0, "Closing FreeBoard leaves 0 private mutter displays (saw %d)" % _count_procs(disp_tag))

func _open_board(proj: String):
	var studio := Studio.new()
	root.add_child(studio)
	await process_frame
	studio.model.internet_access = false
	studio._free_make(proj)
	await process_frame
	await _wait_board_idle(studio.free_board)
	return studio

func _close_board(studio) -> void:
	studio.free_board.close_board()
	var dl := Time.get_ticks_msec() + 10000
	while studio.free_board != null and Time.get_ticks_msec() < dl:
		await process_frame
	studio.queue_free()
	await process_frame

func _wait_until(fb, cond: Callable, max_ms: int = 20000) -> bool:
	var dl := Time.get_ticks_msec() + max_ms
	while not cond.call() and Time.get_ticks_msec() < dl:
		fb._process(0.02)
		OS.delay_msec(10)
		await process_frame
	return cond.call()

func _click(fb, pos: Vector2) -> void:
	for pressed in [true, false]:
		var ev := InputEventMouseButton.new()
		ev.button_index = MOUSE_BUTTON_LEFT; ev.pressed = pressed; ev.position = pos
		fb._on_view_click(ev)

func _wheel_up(fb) -> void:
	var ev := InputEventMouseButton.new()
	ev.button_index = MOUSE_BUTTON_WHEEL_UP; ev.pressed = true
	fb._on_view_click(ev)

func test_input_and_camera_ownership(tmp: String) -> void:
	var proj := tmp.path_join("ownership")
	_build_small_tscn_game(proj)
	var studio = await _open_board(proj)
	var fb = studio.free_board
	await fb._refresh_view()
	await _wait_crisp_idle(fb)
	fb._view_rect.grab_focus()

	var ctrl_s := _key_ev(KEY_S, true)
	ctrl_s.ctrl_pressed = true
	fb._on_view_click(ctrl_s)
	fb._on_view_click(_key_ev(KEY_SPACE, true))
	fb._on_view_click(_key_ev(KEY_CTRL, true))
	_check(not fb._has_move_keys(), "Ctrl+S, Space and Ctrl never move the camera")
	fb._on_view_click(_key_ev(KEY_W, true))
	var w_up := _key_ev(KEY_W, false)
	w_up.ctrl_pressed = true
	fb._on_view_click(w_up)
	_check(not fb._has_move_keys(), "Releasing a movement key while Ctrl is held still stops the camera")
	for what in [Node.NOTIFICATION_WM_WINDOW_FOCUS_OUT, Node.NOTIFICATION_APPLICATION_FOCUS_OUT]:
		fb._on_view_click(_key_ev(KEY_W, true))
		var held: bool = fb._has_move_keys()
		fb.notification(what)
		_check(held and not fb._has_move_keys(), "Losing window focus releases held movement keys")

	# Frames of earlier zoom ticks arrive after later ticks: no tick is lost.
	var expect: float = fb.view_dist
	for _i in 4:
		expect *= 0.85
		_wheel_up(fb)
		await _wait_until(fb, func(): return false, 30)
	_check(absf(fb.view_dist - expect) < 0.01, "Fast wheel zoom keeps every tick (got %.3f, want %.3f)" % [fb.view_dist, expect])
	await _wait_crisp_idle(fb)
	_check(absf(fb.view_dist - expect) < 0.01, "The sharpened frame does not roll the zoom back")

	# A click on a moving frame uses the camera that drew it.
	fb.selected_item = ""
	var f0 := int(fb._live_view.stats.frames)
	fb._on_view_click(_key_ev(KEY_D, true))
	await _wait_until(fb, func(): return int(fb._live_view.stats.frames) > f0 and not fb._live_view.last_crisp)
	fb._on_view_click(_key_ev(KEY_D, false))
	var cam := Camera3D.new()
	var vp := SubViewport.new()
	vp.size = Vector2i(LiveView.CRISP_W, LiveView.CRISP_H)
	root.add_child(vp)
	vp.add_child(cam)
	cam.fov = 52.0
	cam.look_at_from_position(fb._cam_pos, fb._cam_pos + fb._cam_forward(fb.view_yaw, fb.view_pitch))
	var px := cam.unproject_position(Vector3(-4, 1.5, 0))
	vp.queue_free()
	var fit: float = minf(fb._view_rect.size.x / LiveView.CRISP_W, fb._view_rect.size.y / LiveView.CRISP_H)
	var at: Vector2 = px * fit + (fb._view_rect.size - Vector2(LiveView.CRISP_W, LiveView.CRISP_H) * fit) * 0.5
	_check(not fb._live_view.last_crisp, "A moving frame is on screen when the click happens")
	_click(fb, at)
	_check(fb.selected_item.is_empty(), "A click on a moving frame does not use old item rectangles")
	await _wait_until(fb, func(): return not fb.selected_item.is_empty(), 3000)
	_check(fb.selected_item == "pillar", "The click selects the item under it using the displayed camera (got '%s')" % fb.selected_item)

	# Watch updates never replace the picture, items or camera the user has taken.
	await _wait_crisp_idle(fb)
	fb._watch.stop_following()
	var tex: Texture2D = fb._view_rect.texture
	var view: Dictionary = fb.last_view
	var pos: Vector3 = fb._cam_pos
	fb._watch.active_mode = "3d"
	fb._watch.current_texture = ImageTexture.create_from_image(Image.create(832, 468, false, Image.FORMAT_RGB8))
	fb._watch.last_view_result = {"ok": true, "items": [], "meta": {}, "jpg_bytes": PackedByteArray()}
	fb._watch.state_changed.emit()
	_check(fb._view_rect.texture == tex and is_same(fb.last_view, view) and fb._cam_pos == pos, "Watch leaves the user's view alone while not following")

	# Turning the view then closing at once must not wait for a frame that is ignored.
	fb._orbit(15.0, 0.0, 0.0)
	await _close_board(studio)
	_check(not is_instance_valid(fb), "Closing right after a turn button finishes")

func test_interrupted_and_forgotten_worlds(tmp: String) -> void:
	var proj := tmp.path_join("interrupted")
	_build_small_tscn_game(proj)
	var studio = await _open_board(proj)
	var fb = studio.free_board

	# Hidden while the first load is still running: nothing hangs, and showing loads it.
	fb._refresh_view()
	await _wait_until(fb, func(): return fb._live_view.is_running())
	_check(fb._live_view.is_loading(), "The first load is in progress when the board is hidden")
	fb.hide()
	await _wait_until(fb, func(): return not fb._view_busy, 3000)
	_check(not fb._view_busy and not fb._live_view.is_running(), "Hiding during a load releases the board and stops the view")
	fb.show()
	await _wait_until(fb, func(): return fb.last_view.get("ok", false) and not fb._view_busy)
	_check(fb.last_view.get("ok", false) and fb._live_view.is_running(), "Showing the board redoes the interrupted load")

	# Hidden in the frame between a finished turn and its load.
	var loads := int(fb._live_view.stats.loads)
	fb._refresh_view(false)
	fb.hide()
	await _wait_until(fb, func(): return not fb._view_busy, 3000)
	var loaded_hidden: bool = fb._view_busy or fb._live_view.is_running() or int(fb._live_view.stats.loads) != loads
	fb.show()
	await _wait_until(fb, func(): return int(fb._live_view.stats.loads) > loads and not fb._view_busy)
	_check(not loaded_hidden and int(fb._live_view.stats.loads) == loads + 1 and fb._live_view.is_running() and not fb._live_view.is_loading(), "A board hidden just before a load starts it only when shown")

	# A Watch step interrupted by hiding ends too, and is redone when shown.
	await fb._watch.begin_build(fb, proj, {})
	fb._watch._scene_index = {}
	BoxIO.write_regular_text(str(FreeMake.layout(proj).game), "main.gd", "extends Node3D\nvar edited := 1\n")
	await fb._watch.on_step({"step": 1, "tool_calls": [], "project_dir": proj, "overlay": {}})
	await _wait_until(fb, func(): return not fb._watch._active_job.is_empty() and fb._live_view.is_running())
	_check(not fb._watch._active_job.is_empty(), "A Watch step is rendering when the board is hidden")
	fb.hide()
	await _wait_until(fb, func(): return not fb._watch.is_render_busy(), 3000)
	_check(not fb._watch.is_render_busy(), "Hiding during a Watch step ends the step")
	var ok_before := int(fb._watch.stats.renders_ok)
	fb.show()
	await _wait_until(fb, func(): return int(fb._watch.stats.renders_ok) > ok_before)
	_check(int(fb._watch.stats.renders_ok) > ok_before, "Showing the board redoes the interrupted Watch step")

	# Broken unapplied edit: the last good files come back with the reason, also after hide and Play.
	fb.overlay = FreeMake.open_overlay(proj)
	BoxIO.write_regular_text(fb.overlay.upper, "main.tscn", FileAccess.get_file_as_string(str(FreeMake.layout(proj).game).path_join("main.tscn")).replace("Pillar", "Obelisk").replace("\"pillar\"", "\"obelisk\""))
	await _wait_board_idle(fb)
	await fb._refresh_view(true, true)
	var has_obelisk := func() -> bool: return fb.last_view.get("items", []).any(func(it): return str(it.get("id", "")) == "obelisk")
	_check(has_obelisk.call(), "The unapplied edit is shown")
	BoxIO.write_regular_text(fb.overlay.upper, "main.gd", "extends Node3D\n@@@SYNTAX_BROKEN\n")
	var failures_before := int(fb._live_view.stats.failures)
	await fb._refresh_view(true, true)
	_check(fb._retry_btn.visible and not fb._live_fail_reason.is_empty(), "A failed world load explains why and offers a retry")
	for how in ["the failed load", "hiding", "Play"]:
		if how == "hiding":
			fb.hide()
			await process_frame
			fb.show()
		elif how == "Play":
			fb._pause_live_view()
			fb._finish_play()
		fb.last_view = {}
		await _wait_until(fb, func(): return fb._live_view.is_running() and not fb._live_view.is_loading())
		_check(fb._live_view.is_running() and has_obelisk.call() and int(fb._live_view.stats.failures) == failures_before + 1, "The last good unapplied world is live again after %s" % how)
		_check("Keeping last view" in fb._view_hint.text, "The reason stays visible after %s (hint=%s)" % [how, fb._view_hint.text])
	_check(not fb._live_view.ensure_crisp_jpg().is_empty(), "The kept view can still be sent as a picture")

	BoxIO.write_regular_text(fb.overlay.upper, "main.gd", "extends Node3D\n")
	fb._retry_btn.pressed.emit()
	await _wait_board_idle(fb)
	_check(has_obelisk.call() and not fb._retry_btn.visible and fb._live_fail_reason.is_empty(), "Try again loads the repaired world")

	# Another game folder never shows this game again.
	fb._switch_project_dir(tmp.path_join("empty_project"))
	_check(fb._live_view.last_good_spec().is_empty() and fb._live_view.ensure_crisp_jpg().is_empty(), "Switching folders forgets the previous game")
	fb.hide()
	await process_frame
	fb.show()
	await _wait_until(fb, func(): return false, 300)
	_check(not fb._live_view.is_running() and not fb._live_view.is_loading() and fb._view_rect.texture == null, "The previous game does not come back in an empty folder")
	await _close_board(studio)

func test_dropped_view_leaves_no_process(tmp: String) -> void:
	var proj := tmp.path_join("dropped_proj")
	_build_small_tscn_game(proj)
	var lv := LiveView.new()
	lv.attach(root)
	await lv.load_scene({"game_dir": str(FreeMake.layout(proj).game), "home_dir": tmp.path_join("dropped_home")})
	var dl := Time.get_ticks_msec() + 20000
	while lv.is_loading() and Time.get_ticks_msec() < dl:
		lv.poll(0.016)
		OS.delay_msec(10)
		await process_frame
	var view_pid := int(lv._proc.get("pid", -1))
	var disp_pid := int(lv._disp.get("pid", -1))
	_check(_pid_alive(view_pid) and _pid_alive(disp_pid), "A bare live view runs one process and one display")
	lv = null
	OS.delay_msec(100)
	_check(not OS.is_process_running(view_pid) and not OS.is_process_running(disp_pid), "Dropping the live view without dispose() stops both")

func test_crash_sigkill_leaves_no_orphans(tmp: String) -> void:
	var proj := tmp.path_join("crash_proj")
	_build_small_tscn_game(proj)
	var child_script := tmp.path_join("crash_child.gd")
	var g: String = str(FreeMake.layout(proj).game)
	var hdir := tmp.path_join("crash_home")
	var script_src := """extends SceneTree
const LiveView = preload("res://addons/grove/live_view.gd")
func _initialize():
	call_deferred("_run")
func _run():
	var host := Node.new()
	root.add_child(host)
	var lv := LiveView.new()
	lv.attach(host)
	var ready := {"ok": false}
	lv.frame_ready.connect(func(_i): ready.ok = true)
	await lv.load_scene({"source_key": "crash1", "game_dir": __GAME__, "home_dir": __HOME__, "timeout_ms": 30000})
	while not ready.ok and lv.is_loading():
		lv.poll(0.016)
		OS.delay_msec(10)
		await process_frame
	if ready.ok:
		var bpid := int(lv._proc.get("pid", -1))
		var mpid := int(lv._disp.get("pid", -1))
		var wpid := int(lv._disp.get("wayland_proxy", {}).get("pid", -1))
		print("CRASH_READY %d %d %d" % [bpid, mpid, wpid])
	while true:
		OS.delay_msec(100)
""".replace("__GAME__", JSON.stringify(g)).replace("__HOME__", JSON.stringify(hdir))
	BoxIO.write_host_file_safe(child_script, script_src.to_utf8_buffer())
	var proj_root := ProjectSettings.globalize_path("res://")
	var p := OS.execute_with_pipe(Sandbox.godot_binary(), PackedStringArray(["--headless", "--audio-driver", "Dummy", "--path", proj_root, "--script", child_script]), false)
	var host_pid := int(p.get("pid", -1))
	_check(host_pid > 0, "Spawned child host for SIGKILL crash test")
	var stdio: FileAccess = p.get("stdio")
	var stderr_f: FileAccess = p.get("stderr")
	var out := ""
	var bpid := -1
	var mpid := -1
	var wpid := -1
	var dl := Time.get_ticks_msec() + 30000
	while Time.get_ticks_msec() < dl and host_pid > 0 and OS.is_process_running(host_pid):
		var ch := stdio.get_buffer(4096) if stdio != null else PackedByteArray()
		if not ch.is_empty():
			out += ch.get_string_from_utf8()
			for ln in out.split("\n", false):
				if ln.begins_with("CRASH_READY "):
					var toks := ln.split(" ", false)
					if toks.size() >= 4:
						bpid = int(toks[1]); mpid = int(toks[2]); wpid = int(toks[3])
						break
		if bpid > 0:
			break
		OS.delay_msec(20)
	_check(bpid > 0 and mpid > 0, "Crash test child launched live view (bwrap=%d mutter=%d proxy=%d)" % [bpid, mpid, wpid])
	# Simulate hard crash: SIGKILL the host Grove process directly!
	OS.execute("/usr/bin/kill", ["-9", str(host_pid)])
	var kdl := Time.get_ticks_msec() + 4000
	while Time.get_ticks_msec() < kdl:
		var any_alive := OS.is_process_running(host_pid) or _pid_alive(bpid) or _pid_alive(mpid) or _pid_alive(wpid)
		if not any_alive:
			break
		OS.delay_msec(40)
	if stdio != null and stdio.is_open(): stdio.close()
	if stderr_f != null and stderr_f.is_open(): stderr_f.close()
	var tag := "w-%d-" % host_pid
	_check(bpid > 0 and not _pid_alive(bpid) and not _pid_alive(mpid) and not _pid_alive(wpid) and _count_procs(tag) == 0, "SIGKILL crash of Grove leaves 0 orphan bwrap/mutter/proxy processes (bwrap=%s mutter=%s proxy=%s)" % [str(_pid_alive(bpid)), str(_pid_alive(mpid)), str(_pid_alive(wpid))])

func _shows_current_picture(fb) -> bool:
	fb._games.refresh()
	var icon: Texture2D = fb._games._rows.get_child(0).get_child(0).icon
	if icon == null: return false
	var seen := Image.new()
	if seen.load_jpg_from_buffer(fb._live_view.ensure_crisp_jpg()) != OK: return false
	seen.resize(icon.get_width(), icon.get_height(), Image.INTERPOLATE_LANCZOS)
	var shown := icon.get_image()
	shown.convert(seen.get_format())
	return shown.get_data() == seen.get_data()

func test_open_landscape_and_single_process(tmp: String) -> void:
	var proj := tmp.path_join("open_valley")
	_build_open_landscape_game(proj)
	var stale := Image.create(128, 72, false, Image.FORMAT_RGB8)
	stale.fill(Color.MAGENTA)
	BoxIO.write_regular_bytes(proj, "views/latest/view.png", stale.save_png_to_buffer())
	var studio := Studio.new()
	root.add_child(studio)
	await process_frame
	studio.model.internet_access = false
	studio.hide()
	studio._free_make(proj)
	var fb = studio.free_board
	await _wait_board_idle(fb)
	_check(fb._live_reload_needed and not fb._live_view.is_running(), "Opening while hidden defers rendering")
	studio.show()
	await _wait_board_idle(fb)
	_check(fb._view_rect.texture != null and fb._live_view.stats.loads == 1, "First show renders once")
	_check(_shows_current_picture(fb), "A freshly opened game has its own picture on the Games page")
	fb._orbit(60.0, 0.0, 0.0)
	await _wait_board_idle(fb)
	await _wait_crisp_idle(fb)
	_check(not _shows_current_picture(fb), "Turning the view gives a new picture")
	fb._request_games()
	_check(_shows_current_picture(fb), "Returning to Games updates the picture")
	fb._open_folder(proj)
	await _wait_board_idle(fb)

	# Fire 3 rapid reloads in a row -> serialized so strictly <= 1 view process runs!
	var g: String = str(FreeMake.layout(proj).game)
	var gcache: String = str(FreeMake.layout(proj).godot_cache)
	var hdir: String = str(FreeMake.layout(proj).root).path_join("views/live")
	for k in 3:
		fb._live_view.load_scene({"source_key": "rapid_%d" % k, "game_dir": g, "godot_cache_dir": gcache, "home_dir": hdir, "force_reload": true})
	var dl := Time.get_ticks_msec() + 20000
	while fb._live_view.is_loading() and Time.get_ticks_msec() < dl:
		fb._process(0.02)
		OS.delay_msec(10)
		await process_frame
	_check(fb._live_view.is_running() and fb._cam_ready, "Open-landscape game loaded cleanly after rapid reloads")
	_check(fb._cam_scene_radius > 20.0 and fb._cam_speed > 8.0, "Open-landscape derives larger scene radius (%.1f) and fly speed (%.1f m/s)" % [fb._cam_scene_radius, fb._cam_speed])
	_check(_count_procs("view_scene.gd", "/opt/grove/godot") == 1, "Rapid reloads never leave more than 1 view_scene.gd Godot process running (saw %d)" % _count_procs("view_scene.gd", "/opt/grove/godot"))
	_check(_count_procs("w-%d-" % OS.get_process_id(), "mutter") <= 1, "Rapid reloads never leave more than 1 private mutter display (saw %d)" % _count_procs("w-%d-" % OS.get_process_id(), "mutter"))

	fb.close_board()
	var cdl := Time.get_ticks_msec() + 10000
	while studio.free_board != null and Time.get_ticks_msec() < cdl:
		await process_frame
	studio.queue_free()
	await process_frame

func test_surface_picking(tmp: String) -> void:
	var dirs: Dictionary = FreeMake.init_project(tmp.path_join("surface")).dirs
	BoxIO.write_regular_text(dirs.game, "project.godot", "config_version=5\n[application]\nrun/main_scene=\"res://main.tscn\"\n")
	BoxIO.write_regular_text(dirs.game, "main.tscn", """[gd_scene format=3]
[ext_resource type="Script" path="res://main.gd" id="1"]
[node name="Stage" type="Node3D"]
script = ExtResource("1")
""")
	BoxIO.write_regular_text(dirs.game, "main.gd", """extends Node3D
func shape(label, pos, size):
	var n = MeshInstance3D.new()
	n.name = label
	n.mesh = BoxMesh.new()
	n.mesh.size = size
	n.position = pos
	add_child(n)
	return n

func _ready():
	shape("Wall", Vector3(0,0,-2), Vector3(14,5,0.1))
	var glass = shape("Glass", Vector3(0,0,2), Vector3(10,4,0.01))
	var mat = StandardMaterial3D.new()
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color.a = 0.15
	glass.material_override = mat
	var rod = shape("Rod", Vector3(-1.5,0,0), Vector3(1.8,0.025,0.02))
	rod.rotation_degrees.z = 45
	var forest = MultiMeshInstance3D.new()
	var m = MultiMesh.new()
	m.transform_format = MultiMesh.TRANSFORM_3D
	m.mesh = BoxMesh.new()
	m.instance_count = 3
	for i in 3: m.set_instance_transform(i, Transform3D(Basis(), Vector3(-3+i*3,0,0)))
	m.visible_instance_count = 2
	forest.multimesh = m
	add_child(forest)
	var leaf = MeshInstance3D.new()
	leaf.name = "Leaf"
	leaf.mesh = QuadMesh.new()
	leaf.position = Vector3(3,0,0)
	var image = Image.create(2,1,false,Image.FORMAT_RGBA8)
	image.set_pixel(0,0,Color.WHITE)
	image.set_pixel(1,0,Color.TRANSPARENT)
	var paint = StandardMaterial3D.new()
	paint.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
	paint.albedo_texture = ImageTexture.create_from_image(image)
	leaf.material_override = paint
	add_child(leaf)
	var actor = Skeleton3D.new()
	actor.name = "Actor"
	actor.add_bone("arm")
	add_child(actor)
	var sleeve = MeshInstance3D.new()
	sleeve.name = "Sleeve"
	var arrays = BoxMesh.new().get_mesh_arrays()
	var bones = PackedInt32Array()
	var weights = PackedFloat32Array()
	for i in arrays[Mesh.ARRAY_VERTEX].size():
		bones.append_array([0,0,0,0])
		weights.append_array([1.,0.,0.,0.])
	arrays[Mesh.ARRAY_BONES] = bones
	arrays[Mesh.ARRAY_WEIGHTS] = weights
	sleeve.mesh = ArrayMesh.new()
	sleeve.mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	sleeve.skin = Skin.new()
	sleeve.skin.add_bind(0, Transform3D.IDENTITY)
	sleeve.skeleton = ".."
	actor.add_child(sleeve)
	actor.set_bone_pose_position(0, Vector3(1.5,0,0))
""")
	var lv := LiveView.new()
	lv.attach(root)
	var targets := [
		{"id": "actor", "nodes": ["Actor"]},
		{"id": "sleeve", "nodes": ["Actor/Sleeve"], "parent_id": "actor"},
		{"id": "west", "copies": {"@MultiMeshInstance3D#0": [0]}},
		{"id": "center", "copies": {"@MultiMeshInstance3D#0": [1]}}]
	var result := {}
	lv.selection_ready.connect(func(id, r, _clicked): result.id = id; result.rect = r)
	await lv.load_scene({"game_dir": dirs.game, "godot_cache_dir": dirs.godot_cache, "home_dir": dirs.root.path_join("views/latest"), "keep_camera": true, "cam_pos": [0,0,8], "yaw": 0, "pitch": 0, "pick_targets": targets})
	while lv.is_loading():
		lv.poll(0.01)
		await process_frame
	_check(lv.is_running(), "Surface picking scene loads")
	if lv.is_running():
		var frames: int = lv.stats.frames
		for sample in [[502,360,"Rod"], [502,405,"Wall"], [363,360,"west"], [640,360,"center"], [895,360,"Leaf"], [942,360,"Wall"], [778,360,"actor"], [778,360,"sleeve","actor"], [0,0,"actor"]]:
			result.clear()
			if sample[0] == 0:
				lv.set_highlight(sample[2])
			else:
				lv.set_highlight("", Vector2(sample[0],sample[1]) / Vector2(1280,720), sample[3] if sample.size() > 3 else "")
			var deadline := Time.get_ticks_msec() + 2000
			while result.is_empty() and Time.get_ticks_msec() < deadline:
				lv.poll(0.01)
				await process_frame
			_check(result.get("id") == sample[2], "Surface pick %s returned %s" % [sample, result])
			if sample[2] == "actor":
				var r: Array = result.get("rect", [])
				_check(r.size() == 4 and r[0] > 720 and r[0] < 734 and r[2] < 120, "Click and row follow posed arm, clear of bind pose")
		_check(lv.stats.frames == frames, "Picking and changing the selection draw no extra game frames")
	lv.dispose()

func _mesh_node(parent: Node, label: String, pos: Vector3, mesh: Mesh) -> MeshInstance3D:
	var n := MeshInstance3D.new()
	n.name = label
	n.mesh = mesh
	n.position = pos
	parent.add_child(n)
	return n

func _box(size: Vector3) -> BoxMesh:
	var mesh := BoxMesh.new()
	mesh.size = size
	return mesh

func _shoot(picker, at: Vector3, drill := "") -> String:
	return picker.pick(Transform3D(Basis(), Vector3(0, 0, 10)), Vector3(at.x, at.y, 10), Vector3(at.x, at.y, -90), drill)

func test_pick_rules_and_bounds() -> void:
	var vp := SubViewport.new()
	vp.size = Vector2i(1280, 720)
	root.add_child(vp)
	var cam := Camera3D.new()
	cam.position = Vector3(0, 0, 10)
	cam.fov = 52.0
	vp.add_child(cam)
	var scene := Node3D.new()
	vp.add_child(scene)
	var world := Node3D.new()
	world.name = "World"
	scene.add_child(world)
	var guard := _mesh_node(world, "Guard", Vector3(-3, 0, 0), _box(Vector3.ONE))
	_mesh_node(guard, "Arm", Vector3(0, 1, 0), _box(Vector3.ONE))
	var shop := _mesh_node(world, "Shop", Vector3(3, 0, 0), _box(Vector3.ONE))
	_mesh_node(shop, "Sign", Vector3(0, 1, 0), _box(Vector3.ONE))
	var picker = LivePick.new(scene, [
		{"id": "world", "category": "prop", "nodes": ["World"]},
		{"id": "guard", "category": "character", "nodes": ["World/Guard"]},
		{"id": "arm", "category": "prop", "nodes": ["World/Guard/Arm"]},
		{"id": "shop", "category": "prop", "nodes": ["World/Shop"]},
		{"id": "sign", "category": "prop", "nodes": ["World/Shop/Sign"]}], [])
	_check(_shoot(picker, Vector3(-3, 1, 0)) == "guard", "Clicking a limb selects the guard, not the world")
	_check(_shoot(picker, Vector3(-3, 1, 0), "guard") == "arm", "A second click selects the limb")
	_check(_shoot(picker, Vector3(3, 0, 0)) == "shop" and _shoot(picker, Vector3(3, 0, 0), "world") == "shop", "Clicking the shop selects the shop")
	_check(_shoot(picker, Vector3(3, 1, 0)) == "sign", "An item inside a prop is not a part of it")
	_check(picker.rect(cam, "guard")[2] < 120 and picker.rect(cam, "world")[2] > 400, "The guard outline is tight and the world row outlines its contents")

	# The floor's near corners are behind the camera.
	var plane := PlaneMesh.new()
	plane.size = Vector2(40, 40)
	var floor_node := _mesh_node(scene, "Floor", Vector3(0, -1.5, 0), plane)
	picker = LivePick.new(scene, [{"id": "floor", "nodes": ["Floor"]}], [])
	var r: Array = picker.rect(cam, "floor")
	_check(r.size() == 4 and r[0] == 0 and r[2] == 1280 and r[1] + r[3] == 720, "A floor under the camera is outlined up to the edge of the view (got %s)" % [r])
	floor_node.free()

	# Non-finite geometry never answers or hides what is behind it.
	var broken := _mesh_node(scene, "Broken", Vector3(NAN, 0, 0), _box(Vector3.ONE))
	var corners := PackedVector3Array([Vector3(-9, -9, 5), Vector3(9, -9, 5), Vector3(NAN, 9, 5)])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = corners
	var bad_mesh := ArrayMesh.new()
	bad_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var bad := _mesh_node(scene, "Bad", Vector3.ZERO, bad_mesh)
	picker = LivePick.new(scene, [{"id": "shop", "nodes": ["World/Shop"]}, {"id": "broken", "nodes": ["Broken"]}, {"id": "bad", "nodes": ["Bad"]}], [])
	_check(_shoot(picker, Vector3(3, 0, 0)) == "shop" and picker.rect(cam, "broken").is_empty(), "Non-finite geometry is skipped")
	picker.rect(cam, "bad")
	broken.free()
	bad.free()

	# Heavy geometry falls back to the item's box.
	var dense := SphereMesh.new()
	dense.radial_segments = 300
	dense.rings = 200
	var ball := _mesh_node(scene, "Ball", Vector3.ZERO, dense)
	ball.rotation.z = PI / 4
	picker = LivePick.new(scene, [{"id": "ball", "nodes": ["Ball"]}], [])
	r = picker.rect(cam, "ball")
	_check(dense.get_mesh_arrays()[Mesh.ARRAY_VERTEX].size() > LivePick.MAX_POINTS and r.size() == 4 and r[2] > 100 and r[2] < 125, "A very dense item is outlined by its box (got %s)" % [r])
	dense.radial_segments = 600
	dense.rings = 400
	picker = LivePick.new(scene, [{"id": "ball", "nodes": ["Ball"]}], [])
	_check(_shoot(picker, Vector3.ZERO) == "ball", "A mesh too dense for triangle tests is picked by its box")
	var wall := _mesh_node(scene, "Wall", Vector3(0, 0, -5), _box(Vector3(4, 4, 0.1)))
	var pole := _mesh_node(scene, "Pole", Vector3(0, 0, 3), _box(Vector3(0.1, 0.1, 0.1)))
	picker = LivePick.new(scene, [{"id": "ball", "nodes": ["Ball"]}, {"id": "wall", "nodes": ["Wall"]}, {"id": "pole", "nodes": ["Pole"]}], [])
	_check(_shoot(picker, Vector3(0.3, 0, 0)) == "ball" and _shoot(picker, Vector3.ZERO) == "pole" and _shoot(picker, Vector3(1.5, 0, 0)) == "wall", "A dense mesh hides what is behind it but not what is in front")
	wall.free()
	pole.free()
	ball.free()
	var clear_mat := StandardMaterial3D.new()
	clear_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	clear_mat.albedo_color.a = 0.0
	var veil := Node3D.new()
	veil.name = "Veil"
	scene.add_child(veil)
	for i in LivePick.MAX_RAYS:
		_mesh_node(veil, "Veil%d" % i, Vector3(0, 0, 4.0 - i * 0.01), _box(Vector3(1, 1, 0.001))).material_override = clear_mat
	_mesh_node(scene, "Hidden", Vector3(0, 0, -5), _box(Vector3.ONE))
	picker = LivePick.new(scene, [{"id": "hidden", "nodes": ["Hidden"]}, {"id": "veil", "nodes": ["Veil"]}], [])
	_check(_shoot(picker, Vector3.ZERO) == "veil", "A click through endless clear layers ends with the nearest box")

	# The item map never saw the guard's own unnamed parts, and every number differs.
	var anon := Node3D.new()
	vp.add_child(anon)
	var body := CharacterBody3D.new()
	body.name = "Guard"
	body.position.y = 3
	anon.add_child(body)
	for i in 6: _unnamed_box(body, Vector3.ZERO)
	var targets := []
	for i in 4:
		var crate := _unnamed_box(anon, Vector3(i * 2 - 3, 0, 0))
		targets.append({"id": "crate%d" % i, "nodes": ["@MeshInstance3D@%d" % (int(str(crate.name).get_slice("@", 2)) + 1)], "pos": [i * 2 - 3, 0, 0]})
	picker = LivePick.new(anon, targets, [])
	_check(range(4).map(func(i): return _shoot(picker, Vector3(i * 2 - 3, 0, 0))) == ["crate0", "crate1", "crate2", "crate3"], "Unnamed shapes keep their items when their numbers change")
	_check(picker.rect(cam, "crate1").size() == 4, "The row of an unnamed shape has an outline")
	targets[0].pos = [-3, 0.5, 0]
	targets[2].pos = targets[1].pos
	_unnamed_box(anon, Vector3(3, 0, 0))
	picker = LivePick.new(anon, targets, [])
	_check(range(4).map(func(i): return _shoot(picker, Vector3(i * 2 - 3, 0, 0))) == ["", "", "", ""], "A moved, doubly listed or doubled unnamed shape belongs to no item")
	picker = LivePick.new(anon, targets + [{"id": "second", "nodes": ["@MeshInstance3D#1"]}], [])
	_check(_shoot(picker, Vector3(-1, 0, 0)) == "second", "Parent path and order come before the position")

	# Until the map lists copies, a batch is its node's item or nobody's.
	var yard := Node3D.new()
	yard.name = "Yard"
	vp.add_child(yard)
	var batch := MultiMeshInstance3D.new()
	batch.multimesh = MultiMesh.new()
	batch.multimesh.transform_format = MultiMesh.TRANSFORM_3D
	batch.multimesh.mesh = _box(Vector3.ONE)
	batch.multimesh.instance_count = 1
	batch.multimesh.set_instance_transform(0, Transform3D())
	yard.add_child(batch)
	var holder := {"id": "yard", "nodes": ["."]}
	var alone := {"id": "bench", "nodes": ["@MultiMeshInstance3D@7"], "clustered": true}
	picker = LivePick.new(yard, [holder, alone], [])
	_check(_shoot(picker, Vector3.ZERO) == "bench", "An unnamed batch with one item selects that item")
	var extra := MultiMeshInstance3D.new()
	extra.multimesh = batch.multimesh
	yard.add_child(extra)
	picker = LivePick.new(yard, [holder, alone], [])
	_check(picker.rect(cam, "bench").is_empty(), "With more unnamed batches than listed, none is the item's")
	extra.free()
	for label in ["@MultiMeshInstance3D@7", "Boxes_1"]:
		if label == "Boxes_1": batch.name = label
		var bench := {"id": "bench", "nodes": [label], "pos": [0, 0, 0], "clustered": true}
		var anvil := {"id": "anvil", "nodes": [label], "pos": [3, 0, 0], "clustered": true}
		picker = LivePick.new(yard, [holder, bench, anvil], [])
		_check(_shoot(picker, Vector3.ZERO) == str(batch.name) and picker.rect(cam, "bench").is_empty(), "A copy in %s, shared by two items, belongs to neither (got %s)" % [label, _shoot(picker, Vector3.ZERO)])
		anvil.copies = {"@MultiMeshInstance3D#0": [0]}
		picker = LivePick.new(yard, [holder, bench, anvil], [])
		_check(_shoot(picker, Vector3.ZERO) == "anvil" and picker.rect(cam, "anvil").size() == 4, "Listed copies of %s select their item" % label)
	picker = LivePick.new(yard, [holder, {"id": "bench", "nodes": ["Boxes_1"], "clustered": true}, {"id": "bench", "nodes": ["Boxes_1"], "clustered": true}], [])
	_check(_shoot(picker, Vector3.ZERO) == "bench", "A named batch with one item selects that item")
	vp.free()

func _unnamed_box(parent: Node, pos: Vector3) -> MeshInstance3D:
	var n := MeshInstance3D.new()
	n.mesh = _box(Vector3.ONE)
	n.position = pos
	parent.add_child(n)
	return n

func test_late_selection_reply() -> void:
	var lv := LiveView.new()
	var out := {}
	lv.selection_ready.connect(func(id, r, _picked): out[id] = r)
	lv.last_meta = {"frame": 8, "camera": {"highlight_id": "crate"}, "highlight_rect": [10, 20, 30, 40]}
	for id in ["crate", "other"]:
		lv._selection_seq += 1
		lv._selection_result(JSON.stringify({"request": lv._selection_seq, "id": id, "frame": 7, "rect": [1, 2, 3, 4]}))
	_check(out == {"crate": [10, 20, 30, 40], "other": []}, "A reply for an older frame uses the outline of the shown frame (got %s)" % [out])

func test_unnamed_shapes_in_second_level(tmp: String) -> void:
	var proj := tmp.path_join("unnamed")
	FreeMake.init_project(proj)
	var g := str(FreeMake.layout(proj).game)
	BoxIO.write_regular_text(g, "project.godot", "config_version=5\n[application]\nrun/main_scene=\"res://main.tscn\"\n")
	BoxIO.write_regular_text(g, "main.tscn", """[gd_scene format=3]
[ext_resource type="Script" path="res://main.gd" id="1"]
[node name="Stage" type="Node3D"]
script = ExtResource("1")
""")
	BoxIO.write_regular_text(g, "main.gd", """extends Node3D
var crates = []
func shape(parent, pos, size):
	var n = MeshInstance3D.new()
	n.mesh = BoxMesh.new()
	n.mesh.size = size
	n.position = pos
	parent.add_child(n)
	return n

func _ready():
	var guard = CharacterBody3D.new()
	guard.name = "Guard"
	guard.position = Vector3(0, 0.5, -6)
	add_child(guard)
	for i in 6: shape(guard, Vector3(0, i * 0.2, 0), Vector3.ONE)
	shape(self, Vector3(0, -0.6, 0), Vector3(40, 0.2, 40))

func load_level(n):
	for c in crates: c.free()
	crates = []
	for i in n + 1: crates.append(shape(self, Vector3(i * 4 - 4, 0, 0), Vector3.ONE))
""")
	var levels := []
	for n in [1, 2]:
		levels.append({"id": "level_%d" % n, "name": "Level %d" % n, "index": n - 1, "source": "method", "scene": "res://main.tscn", "loader": {"method": "load_level", "arg": n, "arg_type": "int"}, "play_only": false, "places": []})
	var studio = await _open_board(proj)
	var fb = studio.free_board
	await _wait_until(fb, func(): return not fb._clean_map.is_busy(), 30000)
	var probe := await CleanMap.probe_levels_sandboxed(root, g, levels)
	fb._clean_map.current_map = CleanMap.build_pass1(g, "", probe, {}, levels)
	fb._selected_level_id = "level_2"
	await fb._refresh_view()
	var rows := []
	for id in fb._clean_map.current_map.items:
		var item: Dictionary = fb._clean_map.current_map.items[id]
		if str(item.level_id) != "level_2" or item.category != "prop" or item.has("members"): continue
		rows.append(id)
		var r: Array = (await _ask(fb._live_view, id)).get("rect", [])
		_check(r.size() == 4, "Unnamed %s %s of the second level has an outline" % [id, item.nodes])
		if r.size() != 4 or r[2] > 700: continue
		var hit := await _ask(fb._live_view, "", Vector2(r[0] + r[2] * 0.5, r[1] + r[3] * 0.5) / Vector2(1280, 720))
		_check(hit.get("id") == id, "Clicking %s selects it (got %s)" % [id, hit])
	_check(rows.size() == 4, "The ground and three crates are listed (got %s)" % [rows])
	await _close_board(studio)

func _select_row(fb, id: String) -> void:
	var stack: Array = [fb._item_tree.get_root()]
	while not stack.is_empty():
		var row: TreeItem = stack.pop_back()
		if row == null: continue
		fb._open_row(row) # Folded rows are made when they are opened.
		if not (row.get_metadata(0) is Dictionary) and str(row.get_metadata(0)) == id:
			row.select(0)
			break
		stack.append_array(row.get_children())

func _pick_row(fb, id: String) -> void:
	_select_row(fb, id)
	await process_frame
	await _wait_board_idle(fb)
	await _wait_crisp_idle(fb)

func _center_color(fb) -> Color:
	# A headless test cannot read a texture back, so look at the last decoded frame.
	var img: Image = fb._live_view._last_crisp_image
	if img == null or img.is_empty(): return Color.BLACK
	return img.get_pixel(img.get_width() / 2, img.get_height() / 2)

func test_screens(tmp: String) -> void:
	var proj := tmp.path_join("screens")
	FreeMake.init_project(proj)
	var g := str(FreeMake.layout(proj).game)
	BoxIO.write_regular_text(g, "project.godot", "config_version=5\n[application]\nrun/main_scene=\"res://main.tscn\"\n")
	BoxIO.write_regular_text(g, "main.tscn", """[gd_scene format=3]
[ext_resource type="Script" path="res://main.gd" id="1"]
[node name="Stage" type="Node3D"]
script = ExtResource("1")
""")
	BoxIO.write_regular_text(g, "main.gd", """extends Node3D
func _ready():
	var ground = MeshInstance3D.new()
	ground.name = "Ground"
	ground.mesh = BoxMesh.new()
	ground.mesh.size = Vector3(20, 0.2, 20)
	add_child(ground)
	var cam = Camera3D.new()
	add_child(cam)
	cam.position = Vector3(0, 6, 10)
	cam.look_at(Vector3.ZERO)
	cam.current = true
	for c in [["Menu", Color.RED, true], ["Pause", Color.BLUE, false]]:
		var r = ColorRect.new()
		r.name = c[0]
		r.color = c[1]
		r.visible = c[2]
		add_child(r)
		r.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

func open_pause():
	var pause = get_node("Pause")
	pause.visible = true
	get_node("Menu").visible = false
	print("paused")
""")
	BoxIO.write_regular_text(g, "grove.relations.json", JSON.stringify({"items": {"pause_menu": {"name": "Pause Menu", "show": {"calls": ["open_pause"]}}}}))
	var map := CleanMap.build_pass1(g)
	_check(map.items.get("func_main_open_pause", {}).get("show", {}) == {"calls": ["open_pause"]}, "A no-argument function of the main script knows how to open itself")
	_check(map.items.get("pause_menu", {}).get("category", "") == "screen", "A declared item with a show entry is a screen")
	var truth := {"file_lines": {"main.gd": 40, "main.tscn": 4}, "text": {}, "valid_nodes": {}}
	var named := CleanMap.build_pass1(g)
	var saved_menu: Dictionary = CleanMap._make_item("menu_named", "Paused", "screen", "screen")
	saved_menu.match_keys = ["model|menu_named"]; saved_menu.files = ["main.gd"]; saved_menu.absorbs = ["func|main.gd|open_pause"]
	CleanMap._carry_model_facts({"items": {"menu_named": saved_menu}}, named, truth, false)
	_check(named.items.get("menu_named", {}).get("show", {}) == {"calls": ["open_pause"]} and not named.items.has("func_main_open_pause"), "A screen named before learns how to open on a rebuild")
	saved_menu.show = {"calls": ["old_way"]}; saved_menu.absorbs = ["func|main.gd|open_pause", "gid|pause_menu"]
	named = CleanMap.build_pass1(g)
	named.items.pause_menu.show = {"calls": ["start_race", "open_pause"]}
	CleanMap._carry_model_facts({"items": {"menu_named": saved_menu}}, named, truth, false)
	_check(named.items.menu_named.get("show", {}) == {"calls": ["start_race", "open_pause"]}, "A changed way in replaces the saved one (got %s)" % [named.items.menu_named.get("show", {})])
	map.levels = [{"id": "level_main", "name": "Main", "source": "scene", "scene": "res://main.tscn", "places": []}]
	for row in [["hud", "Race HUD", "screen", {}], ["broken", "Broken", "screen", {"calls": ["nope"]}], ["ground", "Ground", "prop", {}]]:
		var it: Dictionary = CleanMap._make_item(row[0], row[1], row[2], row[2])
		if not row[3].is_empty(): it.show = row[3]
		if row[2] == "prop": it.level_id = "level_main"; it.pos = [0, 0, 0]; it.nodes = ["Ground"]
		map.items[row[0]] = it
	var studio = await _open_board(proj)
	var fb = studio.free_board
	await _wait_until(fb, func(): return not fb._clean_map.is_busy(), 30000)
	fb._clean_map.current_map = map
	fb._selected_level_id = "level_main"
	fb._populate_tree()
	await fb._refresh_view()
	await _wait_crisp_idle(fb)
	var world := _center_color(fb)
	_check(world.r < 0.9 or world.g > 0.1, "The world view hides the game's menus (got %s)" % world)
	await _pick_row(fb, "hud")
	_check(_center_color(fb).is_equal_approx(Color.RED) and FreeBoard.PLAY_NOTE in fb._view_hint.text and "Race HUD" in fb._view_hint.text, "A screen with no way in shows the opening screen and says Play will show it (%s, %s)" % [_center_color(fb), fb._view_hint.text])
	await _pick_row(fb, "pause_menu")
	_check(_center_color(fb).is_equal_approx(Color.BLUE) and not FreeBoard.PLAY_NOTE in fb._view_hint.text, "A declared screen opens through its calls (%s, %s)" % [_center_color(fb), fb._view_hint.text])
	await _pick_row(fb, "broken")
	_check(_center_color(fb).is_equal_approx(Color.RED) and "nope" in fb._view_hint.text, "A missing call falls back to the opening screen (%s, %s)" % [_center_color(fb), fb._view_hint.text])
	fb._live_view.set_camera(fb._cam_pos, fb.view_yaw, fb.view_pitch, fb.view_dist, "")
	fb.pick_view_pixel(fb._view_rect.texture.get_size() * 0.5)
	await _wait_crisp_idle(fb)
	_check(fb.selected_item == "broken", "A click on a shown screen keeps it as the chat target (got %s)" % fb.selected_item)
	var loads: int = fb._live_world_rev
	fb._on_clean_map_updated(map)
	await process_frame
	await _wait_board_idle(fb)
	_check(fb._live_world_rev == loads, "Rebuilding the item list does not load the screen again")
	map.items.broken.show = {"calls": ["open_pause"]}
	fb._on_clean_map_updated(map)
	await process_frame
	await _wait_board_idle(fb)
	await _wait_crisp_idle(fb)
	_check(_center_color(fb).is_equal_approx(Color.BLUE), "A changed way in shows the screen again (%s, %s)" % [_center_color(fb), fb._view_hint.text])
	var world_spec: Dictionary = fb._live_view.last_good_spec().duplicate(true)
	for k in ["screen", "screen_calls", "screen_id", "screen_note"]: world_spec.erase(k)
	world_spec.hide_ui = true
	await fb._live_view.load_scene(world_spec)
	await _wait_until(fb, func(): return not fb._live_view.is_loading(), 30000)
	await _wait_crisp_idle(fb)
	fb.pick_view_pixel(fb._view_rect.texture.get_size() * 0.5)
	await _wait_until(fb, func(): return fb.selected_item == "ground", 5000)
	_check(fb.selected_item == "ground" and fb._screen_id.is_empty(), "A click on the world works while a screen is still picked (got %s)" % fb.selected_item)
	await _pick_row(fb, "broken")
	await _pick_row(fb, "ground")
	_check(fb._screen_id.is_empty() and _center_color(fb).is_equal_approx(world), "A world item brings back the world view (%s)" % _center_color(fb))
	_select_row(fb, "hud")
	await process_frame
	_select_row(fb, "pause_menu")
	await _wait_until(fb, func(): return not fb._pick_waiting and not fb._view_busy, 30000)
	await _wait_crisp_idle(fb)
	_check(_center_color(fb).is_equal_approx(Color.BLUE) and "Pause Menu" in fb._view_hint.text, "The last of two quick picks is shown (%s, %s)" % [_center_color(fb), fb._view_hint.text])
	_select_row(fb, "hud")
	await process_frame
	_select_row(fb, "ground")
	await _wait_until(fb, func(): return not fb._pick_waiting and not fb._view_busy, 30000)
	await _wait_crisp_idle(fb)
	_check(fb._screen_id.is_empty() and _center_color(fb).is_equal_approx(world), "Picking a world item during a screen load brings the world back (%s)" % _center_color(fb))
	fb._orbit(70.0, 10.0, 5.0)
	await _wait_until(fb, func(): return not fb._view_busy, 30000)
	await _wait_crisp_idle(fb)
	var turned: Vector3 = fb._cam_pos
	await _pick_row(fb, "hud")
	_check(fb._cam_pos.distance_to(Vector3(0, 6, 10)) < 0.01 and absf(fb.view_pitch - rad_to_deg(atan2(6.0, 10.0))) < 0.2, "A screen reports the game's own camera (%s, %s)" % [fb._cam_pos, fb.view_pitch])
	await _pick_row(fb, "ground")
	_check(fb._cam_pos.distance_to(turned) < 0.01, "Leaving a screen brings back the turned world camera (%s, %s)" % [fb._cam_pos, turned])
	await _pick_row(fb, "pause_menu")
	var wide := tmp.path_join("wide_screens")
	FreeMake.init_project(wide)
	var wg := str(FreeMake.layout(wide).game)
	BoxIO.write_regular_text(wg, "project.godot", "config_version=5\n[application]\nrun/main_scene=\"res://main.tscn\"\n[display]\nwindow/size/viewport_width=1280\nwindow/size/viewport_height=720\nwindow/stretch/mode=\"canvas_items\"\nwindow/stretch/aspect=\"expand\"\n")
	BoxIO.write_regular_text(wg, "main.tscn", """[gd_scene format=3]
[node name="Menu" type="Control"]
layout_mode = 3
anchors_preset = 15
anchor_right = 1.0
anchor_bottom = 1.0
[node name="Top" type="ColorRect" parent="."]
anchor_right = 1.0
anchor_bottom = 0.8
color = Color(1, 0, 0, 1)
[node name="Title" type="Label" parent="."]
offset_left = 20.0
offset_top = 20.0
text = "HILL HILL HILL"
[node name="Bottom" type="ColorRect" parent="."]
anchor_top = 0.8
anchor_right = 1.0
anchor_bottom = 1.0
color = Color(0, 0, 1, 1)
""")
	await fb._switch_project_dir(wide)
	await _wait_until(fb, func(): return not fb._pick_waiting and not fb._view_busy and not fb._clean_map.is_busy(), 30000)
	_check(fb._screen_id.is_empty() and fb._world_cam.is_empty() and not fb._live_view.last_good_spec().has("screen_id"), "Another game does not open on the last game's screen")
	var wide_map := CleanMap.build_pass1(wg)
	fb._clean_map.current_map = wide_map
	fb._populate_tree()
	await _pick_row(fb, "screen_main")
	var shot: Image = fb._live_view._last_crisp_image
	_check(shot.get_pixel(shot.get_width() / 2, int(shot.get_height() * 0.9)).is_equal_approx(Color.BLUE) and _center_color(fb).is_equal_approx(Color.RED), "A menu in an expanding window is shown whole (%s)" % fb._view_hint.text)
	# White letters on red: sharp text goes from one to the other between two pixels.
	var sharp := 0
	for y in range(20, 50):
		for x in range(20, 200):
			if absf(shot.get_pixel(x + 1, y).g - shot.get_pixel(x, y).g) > 0.5: sharp += 1
	_check(sharp > 50, "Menu text is as sharp as the game draws it (%d sharp edges)" % sharp)
	await _close_board(studio)

func _view_pids(pid: int) -> Array:
	var out := [pid]
	var found := []
	OS.execute("/usr/bin/pgrep", ["-P", str(pid)], found)
	for child in str(found[0]).split("\n", false):
		out.append_array(_view_pids(int(child)))
	return out

func _ask(lv, id: String, at := Vector2.INF, max_ms := 3000) -> Dictionary:
	var out := {}
	var answer := func(got, r, _picked): out.id = got; out.rect = r
	lv.selection_ready.connect(answer)
	lv.set_highlight(id, at)
	var deadline := Time.get_ticks_msec() + max_ms
	while out.is_empty() and Time.get_ticks_msec() < deadline:
		lv.poll(0.01)
		await process_frame
	lv.selection_ready.disconnect(answer)
	return out

func test_other_visuals_and_stalls(tmp: String) -> void:
	var dirs: Dictionary = FreeMake.init_project(tmp.path_join("visuals")).dirs
	BoxIO.write_regular_text(dirs.game, "project.godot", "config_version=5\n[application]\nrun/main_scene=\"res://main.tscn\"\n")
	BoxIO.write_regular_text(dirs.game, "main.tscn", """[gd_scene format=3]
[ext_resource type="Script" path="res://main.gd" id="1"]
[node name="Stage" type="Node3D"]
script = ExtResource("1")
""")
	BoxIO.write_regular_text(dirs.game, "main.gd", """extends Node3D
func add(label, node, pos):
	node.name = label
	node.position = pos
	add_child(node)
	return node

func _ready():
	var wall = add("Wall", MeshInstance3D.new(), Vector3(0,0,-9))
	wall.mesh = BoxMesh.new()
	wall.mesh.size = Vector3(60,40,0.1)
	var image = Image.create(100,100,false,Image.FORMAT_RGBA8)
	image.fill(Color.RED)
	var hero = add("Hero", CharacterBody3D.new(), Vector3(-2,0,0))
	hero.rotation_degrees.y = 90
	var sprite = Sprite3D.new()
	sprite.texture = ImageTexture.create_from_image(image)
	sprite.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	hero.add_child(sprite)
	var sign = add("Sign", Label3D.new(), Vector3(0,0,0))
	sign.text = "SHOP"
	sign.font_size = 128
	var tiles = GridMap.new()
	tiles.mesh_library = MeshLibrary.new()
	tiles.mesh_library.create_item(0)
	tiles.mesh_library.set_item_mesh(0, BoxMesh.new())
	tiles.cell_size = Vector3.ONE
	tiles.set_cell_item(Vector3i.ZERO, 0)
	add("Tiles", tiles, Vector3(1.5,-0.5,-0.5))
	var field = MultiMeshInstance3D.new()
	field.multimesh = MultiMesh.new()
	field.multimesh.transform_format = MultiMesh.TRANSFORM_3D
	field.multimesh.mesh = BoxMesh.new()
	field.multimesh.instance_count = %d
	for i in field.multimesh.instance_count: field.multimesh.set_instance_transform(i, Transform3D(Basis(), Vector3(4 if i > 0 else NAN,0,0)))
	add("Field", field, Vector3.ZERO)
""" % (LivePick.MAX_PIECES + 1))
	var lv := LiveView.new()
	lv.attach(root)
	await lv.load_scene({"game_dir": dirs.game, "godot_cache_dir": dirs.godot_cache, "home_dir": dirs.root.path_join("views/latest"), "keep_camera": true, "cam_pos": [0, 0, 8], "yaw": 0, "pitch": 0})
	while lv.is_loading():
		lv.poll(0.01)
		await process_frame
	_check(lv.is_running(), "Scene with sprites, signs and tiles loads")
	if lv.is_running():
		# The item map arrives after the world.
		_check((await _ask(lv, "hero")).get("rect") == [], "A world without targets does not know the item")
		_check(lv.set_pick_targets([{"id": "hero", "category": "character", "nodes": ["Hero"]}, {"id": "sign", "nodes": ["Sign"]}, {"id": "tiles", "nodes": ["Tiles"]}, {"id": "field", "nodes": ["Field"]}]), "Targets reach the running world")
		_check(not lv.set_pick_targets(lv.last_good_spec().pick_targets), "Unchanged targets are not sent again")
		for sample in [["hero", 455, 70], ["sign", 640, 60], ["tiles", 823, 80]]:
			var row := await _ask(lv, sample[0])
			var r: Array = row.get("rect", [])
			_check(r.size() == 4 and absf(r[0] + r[2] * 0.5 - sample[1]) < 25 and r[2] >= sample[2], "%s has an outline (got %s)" % [sample[0], r])
			if r.size() == 4:
				var hit := await _ask(lv, "", Vector2(r[0] + r[2] * 0.5, r[1] + r[3] * 0.5) / Vector2(1280, 720))
				_check(hit.get("id") == sample[0], "Clicking %s selects it (got %s)" % [sample[0], hit])
		var field := await _ask(lv, "field")
		_check(field.get("rect", []).size() == 4 and field.rect[2] < 200, "Too many copies are outlined by one box, without the non-finite copy (got %s)" % [field])

		# A select that never answers while nothing is drawn ends by itself.
		var pids := _view_pids(int(lv._proc.pid))
		for pid in pids: OS.execute("/usr/bin/kill", ["-STOP", str(pid)])
		var t0 := Time.get_ticks_msec()
		var stalled := await _ask(lv, "", Vector2(0.5, 0.5), LiveView.FRAME_RESPONSE_TIMEOUT_MS + 3000)
		for pid in pids: OS.execute("/usr/bin/kill", ["-CONT", str(pid)])
		_check(stalled.get("id") == "" and Time.get_ticks_msec() - t0 >= LiveView.FRAME_RESPONSE_TIMEOUT_MS, "A stalled click ends at the time limit (got %s)" % [stalled])
		_check(lv.is_running() and (await _ask(lv, "", Vector2(0.5, 0.5))).get("id") == "sign", "The next click works")
	lv.dispose()

func test_selection_across_worlds(tmp: String) -> void:
	var proj := tmp.path_join("selection")
	_build_small_tscn_game(proj)
	var studio = await _open_board(proj)
	var fb = studio.free_board
	var outline := func(): return fb._watch_overlay.highlight_rect
	await fb._refresh_view()
	fb.selected_item = "pillar"
	fb._sync_selected_highlight()
	await _wait_until(fb, func(): return outline.call().size() == 4, 3000)
	var pillar: Array = outline.call()
	fb.selected_item = "spinner"
	fb._sync_selected_highlight()
	await _wait_until(fb, func(): return outline.call().size() == 4, 3000)
	var spinner: Array = outline.call()
	_check(pillar.size() == 4 and spinner.size() == 4 and pillar != spinner, "Both rows have their own outline (%s, %s)" % [pillar, spinner])

	fb._live_view.suspend()
	fb._live_view.resume(fb._cam_pos, fb.view_yaw, fb.view_pitch, fb.view_dist)
	await _wait_until(fb, func(): return not fb._live_view.is_loading() and outline.call().size() == 4 and fb._live_view._selection_sent_ms == 0, 30000)
	var resumed: Array = outline.call()
	fb.selected_item = "pillar"
	fb._live_view.suspend()
	fb._live_view.resume(fb._cam_pos, fb.view_yaw, fb.view_pitch, fb.view_dist)
	fb.selected_item = "spinner"
	fb._sync_selected_highlight()
	await _wait_until(fb, func(): return not fb._live_view.is_loading() and outline.call().size() == 4, 30000)
	_check(resumed.size() == 4 and outline.call() == resumed, "The current item is outlined after a resume and after a change while loading (%s, %s)" % [resumed, outline.call()])

	# Watch loads its worlds without a level or targets.
	var map := CleanMap.empty_map("t", "res://main.tscn")
	map.levels = [{"id": "level_main", "name": "Main", "source": "scene", "scene": "res://main.tscn", "places": []}]
	var item: Dictionary = CleanMap._make_item("tall_post", "Tall Post", "prop", "prop")
	item.level_id = "level_main"
	item.pos = [0, 0, 0]
	item.nodes = ["Pillar"]
	map.items = {"tall_post": item}
	fb._clean_map.current_map = map
	var spec: Dictionary = fb._live_view.last_good_spec().duplicate(true)
	spec.erase("level_id")
	spec.erase("pick_targets")
	spec.force_reload = true
	fb.selected_item = "tall_post"
	await fb._live_view.load_scene(spec)
	await _wait_until(fb, func(): return not fb._live_view.is_loading() and outline.call().size() == 4, 30000)
	_check(outline.call().size() == 4, "A mapped item is outlined in a world loaded without targets")
	fb._live_view.set_camera(fb._cam_pos + Vector3(0.2, 0, 0), fb.view_yaw, fb.view_pitch, fb.view_dist, fb._current_highlight_id())
	await _wait_crisp_idle(fb)
	_check(outline.call().size() == 4, "The outline stays while the camera moves")
	await _close_board(studio)

func _run() -> void:
	var tmp := OS.get_temp_dir().path_join("grove-live-view-test-%d" % OS.get_process_id())
	Sandbox.remove_tree(tmp)
	DirAccess.make_dir_recursive_absolute(tmp)

	test_raw_frame_and_box_security(tmp)
	test_pick_rules_and_bounds()
	test_late_selection_reply()
	if not Needs.skip("live_view_test sandbox tests"):
		await test_surface_picking(tmp)
		await test_other_visuals_and_stalls(tmp)
		await test_selection_across_worlds(tmp)
		await test_unnamed_shapes_in_second_level(tmp)
		await test_screens(tmp)
		await test_small_tscn_game_and_controls(tmp)
		await test_input_and_camera_ownership(tmp)
		await test_interrupted_and_forgotten_worlds(tmp)
		await test_open_landscape_and_single_process(tmp)
		await test_dropped_view_leaves_no_process(tmp)
		test_crash_sigkill_leaves_no_orphans(tmp)

	Sandbox.remove_tree(tmp)
	await process_frame
	if failures == 0:
		print("PASS live_view_test: %d checks, 0 failures" % checks)
		quit(0)
	else:
		printerr("FAILED live_view_test: %d checks, %d failures" % [checks, failures])
		quit(1)
