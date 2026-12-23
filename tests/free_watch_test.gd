extends SceneTree
## Watch mode tests for whole-game free-making:
## - Pure step diffing, read-only look detection, item mapping, audio decode, snapshots
## - Pre-boot pictures and single 3D models before project.godot exists
## - Smooth sandboxed 3D camera flights with highlight rects and short labels
## - Broken step resilience (keeps last good view quietly, build goes on untouched)
## - Non-spatial previews (story/rules text via BoxIO plain text, sound Play button)
## - Manual camera drag stops following; Follow button resumes it
## - Zero prompt/tool changes to model; Watch switch off, hidden panel, and idle draw nothing

const BoxIO = preload("res://addons/grove/box_io.gd")
const Sandbox = preload("res://addons/grove/sandbox.gd")
const Index = preload("res://addons/grove/free_index.gd")
const FreeMake = preload("res://addons/grove/free_make.gd")
const FreeWatch = preload("res://addons/grove/free_watch.gd")
const Studio = preload("res://addons/grove/studio.gd")

var checks := 0
var failures := 0

func _check(cond: bool, msg: String) -> void:
	checks += 1
	if not cond:
		failures += 1
		printerr("FAILED: ", msg)

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	var host := Node.new()
	root.add_child(host)
	var tmp := OS.get_temp_dir().path_join("grove-watch-test-%d" % OS.get_process_id())
	Sandbox.remove_tree(tmp)
	DirAccess.make_dir_recursive_absolute(tmp)

	test_unit_classification_and_safety(tmp)
	await test_end_to_end_watch_board(host, tmp)

	Sandbox.remove_tree(tmp)
	host.queue_free()
	await process_frame
	if failures == 0:
		print("PASS free_watch_test: %d checks, 0 failures" % checks)
		quit(0)
	else:
		printerr("FAILED free_watch_test: %d checks, %d failures" % [checks, failures])
		quit(1)

func _make_tiny_wav() -> PackedByteArray:
	# 0.1s 440 Hz 16-bit mono PCM WAV at 22050 Hz
	var rate := 22050
	var samples := 2205
	var data_sz := samples * 2
	var b := PackedByteArray()
	b.resize(44 + data_sz)
	var hdr := "RIFF".to_ascii_buffer()
	for i in 4: b[i] = hdr[i]
	b.encode_u32(4, 36 + data_sz)
	var wave := "WAVEfmt ".to_ascii_buffer()
	for i in 8: b[8 + i] = wave[i]
	b.encode_u32(16, 16) # PCM chunk size
	b.encode_u16(20, 1)  # PCM format
	b.encode_u16(22, 1)  # mono
	b.encode_u32(24, rate)
	b.encode_u32(28, rate * 2)
	b.encode_u16(32, 2)
	b.encode_u16(34, 16)
	var data_tag := "data".to_ascii_buffer()
	for i in 4: b[36 + i] = data_tag[i]
	b.encode_u32(40, data_sz)
	for i in samples:
		var s := int(clampf(sin(float(i) * TAU * 440.0 / float(rate)) * 12000.0, -32767.0, 32767.0))
		b.encode_s16(44 + i * 2, s)
	return b

func _make_tiny_png(col: Color) -> PackedByteArray:
	var img := Image.create(32, 24, false, Image.FORMAT_RGBA8)
	img.fill(col)
	return img.save_png_to_buffer()

func test_unit_classification_and_safety(tmp: String) -> void:
	# 1) Never change model tools or add watch/camera instructions to model prompts.
	var tool_names: Array = FreeMake.TOOLS.map(func(t): return str(t.name))
	_check(tool_names == ["run", "write_file", "view_images", "ask_user", "finish"], "FreeMake.TOOLS unchanged by Watch mode")
	_check("watch" not in FreeMake.TOOLS_SYSTEM_TEMPLATE.to_lower() and "camera" not in FreeMake.TOOLS_SYSTEM_TEMPLATE.to_lower(), "Model system prompt has no watch/camera instructions")

	# 2) Pure-buffer WAV decoding & disguised audio rejection.
	var wav := _make_tiny_wav()
	var dec_ok := FreeWatch.decode_audio_bytes(wav, "wav")
	_check(dec_ok.ok and dec_ok.stream != null and float(dec_ok.length) > 0.05, "decode_audio_bytes decodes valid WAV without ResourceLoader")
	var dec_bad := FreeWatch.decode_audio_bytes("not really ogg".to_utf8_buffer(), "ogg")
	_check(not dec_bad.ok, "decode_audio_bytes rejects disguised non-Ogg bytes")
	var dec_bad2 := FreeWatch.decode_audio_bytes("not really wav".to_utf8_buffer(), "wav")
	_check(not dec_bad2.ok, "decode_audio_bytes rejects disguised non-WAV bytes")

	# 3) Mtime scanning, diffing, looked-path extraction, and classification.
	var proj := tmp.path_join("unit_proj")
	var ov := FreeMake.open_overlay(proj, "unit_ov")
	var dirs: Dictionary = ov.dirs
	var before := FreeWatch.scan_workspace_mtimes(dirs.game, ov.upper)

	# Pre-boot picture
	BoxIO.write_regular_bytes(ov.upper, "art/concept.png", _make_tiny_png(Color.CORNFLOWER_BLUE))
	BoxIO.write_regular_text(ov.upper, "art/concept.png.import", "ignored=1\n")
	var after1 := FreeWatch.scan_workspace_mtimes(dirs.game, ov.upper)
	var d1 := FreeWatch.diff_mtimes(before, after1)
	_check(d1.added == ["art/concept.png"], "diff_mtimes picks up real image and skips .import noise")
	var idx1 := Index.index_project(dirs.game, ov.upper)
	var c1 := FreeWatch.classify_step(proj, ov.upper, d1, [], idx1, after1, false, "")
	_check(c1.kind == "image" and "concept.png" in c1.label, "Pre-boot picture classified as image preview")

	# Pre-boot standalone 3D model
	BoxIO.write_regular_text(ov.upper, "models/obelisk.obj", "v 0 0 0\nv 1 0 0\nv 0 2 0\nf 1 2 3\n")
	var after2 := FreeWatch.scan_workspace_mtimes(dirs.game, ov.upper)
	var d2 := FreeWatch.diff_mtimes(after1, after2)
	var c2 := FreeWatch.classify_step(proj, ov.upper, d2, [], idx1, after2, false, "")
	_check(c2.kind == "model" and c2.model_file == "res://models/obelisk.obj", "Pre-boot .obj classified as standalone 3D model")

	# World with tracked items
	BoxIO.write_regular_text(ov.upper, "project.godot", "config_version=5\n[application]\nconfig/name=\"Unit World\"\nrun/main_scene=\"res://scenes/main.tscn\"\n")
	BoxIO.write_regular_text(ov.upper, "items/beacon/beacon.tscn", "[gd_scene format=3]\n[node name=\"Beacon\" type=\"Node3D\"]\nmetadata/grove_id = \"beacon\"\n")
	BoxIO.write_regular_text(ov.upper, "scenes/main.tscn", "[gd_scene load_steps=2 format=3]\n[ext_resource type=\"PackedScene\" path=\"res://items/beacon/beacon.tscn\" id=\"1\"]\n[node name=\"Main\" type=\"Node3D\"]\n[node name=\"Beacon\" parent=\".\" instance=ExtResource(\"1\")]\nposition = Vector3(5, 0, -3)\n")
	var after3 := FreeWatch.scan_workspace_mtimes(dirs.game, ov.upper)
	var d3 := FreeWatch.diff_mtimes(after2, after3)
	var idx3 := Index.index_project(dirs.game, ov.upper)
	var c3 := FreeWatch.classify_step(proj, ov.upper, d3, [], idx3, after3, false, "")
	_check(c3.kind == "world" and c3.target_id == "beacon" and c3.target_pos is Array, "World step maps changed item file to tracked item + 3D pos (got: %s)" % JSON.stringify(c3))

	# Read-only step looking at a 3D item glides camera there; looking at SAME item is skipped.
	var looked_calls := [{"name": "run", "arguments": {"argv": ["bash", "-lc", "cat items/beacon/beacon.tscn"]}}]
	var d_empty := {"added": [], "modified": [], "deleted": []}
	var c_look_new := FreeWatch.classify_step(proj, ov.upper, d_empty, looked_calls, idx3, after3, true, "other_item")
	_check(c_look_new.kind == "world" and not c_look_new.visible_changed and c_look_new.target_id == "beacon", "Read-only look step targets beacon without forcing snapshot rebuild")
	var c_look_same := FreeWatch.classify_step(proj, ov.upper, d_empty, looked_calls, idx3, after3, true, "beacon")
	_check(c_look_same.kind == "none", "Read-only look at already-focused item skips redundant render")

	# Non-spatial story & sound (including >16 KB scripts and non-spatial scripts inside items/game/)
	BoxIO.write_regular_text(ov.upper, "items/game/combat.gd", "extends RefCounted\nconst HP = 100\nfunc flash(g): var fx = OmniLight3D.new()\n")
	var big_story := "extends RefCounted\nconst INTRO = \"The island wakes.\"\n" + ("# lore line\n".repeat(1600))
	BoxIO.write_regular_text(ov.upper, "items/story/story.gd", big_story)
	var after4 := FreeWatch.scan_workspace_mtimes(dirs.game, ov.upper)
	var c4_combat := FreeWatch.classify_step(proj, ov.upper, {"added": ["items/game/combat.gd"], "modified": [], "deleted": []}, [], idx3, after4, true, "beacon")
	_check(c4_combat.kind == "text" and c4_combat.label == "Rules · Combat", "Non-spatial items/game/combat.gd classified as Rules · Combat text preview (got %s)" % str(c4_combat.label))
	var c4 := FreeWatch.classify_step(proj, ov.upper, {"added": ["items/story/story.gd"], "modified": [], "deleted": []}, [], idx3, after4, true, "beacon")
	_check(c4.kind == "text" and c4.label == "Story", "Non-spatial >16KB story script classified as Story text preview (got %s)" % str(c4.label))
	# Human-readable labels from script TITLE / TITLES constants (skipping empty leading slots)
	BoxIO.write_regular_text(ov.upper, "items/world/resort.gd", "extends Node3D\nconst TITLE = \"Honeymoon Cay\"\n")
	BoxIO.write_regular_text(ov.upper, "items/world/below.gd", "extends Node3D\nconst TITLES = ['', 'INTAKE   /   01', 'GRAFT   /   02']\n")
	var after4b := FreeWatch.scan_workspace_mtimes(dirs.game, ov.upper)
	var c4_title := FreeWatch.classify_step(proj, ov.upper, {"added": ["items/world/resort.gd"], "modified": [], "deleted": []}, [], idx3, after4b, true, "beacon")
	_check(c4_title.kind == "world" and "Honeymoon Cay" in c4_title.label and ".gd" not in c4_title.label, "Whole-world script uses TITLE name instead of filename (got %s)" % str(c4_title.label))
	var c4_titles := FreeWatch.classify_step(proj, ov.upper, {"added": ["items/world/below.gd"], "modified": [], "deleted": []}, [], idx3, after4b, true, "beacon")
	_check(c4_titles.kind == "world" and "Intake / 01" in c4_titles.label, "Whole-world script uses first non-empty TITLES entry (got %s)" % str(c4_titles.label))

	BoxIO.write_regular_bytes(ov.upper, "items/sound/chime.wav", wav)
	var after5 := FreeWatch.scan_workspace_mtimes(dirs.game, ov.upper)
	var c5 := FreeWatch.classify_step(proj, ov.upper, FreeWatch.diff_mtimes(after4b, after5), [], idx3, after5, true, "beacon")
	_check(c5.kind == "audio" and "chime.wav" in c5.label, "Audio file classified as Sound preview with Play button")

	# Read-only snapshot refuses symlinks and keeps regular files intact.
	OS.execute("/usr/bin/ln", ["-s", "/etc/passwd", ov.upper.path_join("evil_link")])
	var snap_dir := tmp.path_join("unit_snap")
	var sr := FreeWatch.make_readonly_snapshot(dirs.game, ov.upper, dirs.godot_cache, snap_dir, false)
	_check(sr.ok and FileAccess.file_exists(snap_dir.path_join("project.godot")), "make_readonly_snapshot creates readable copy")
	_check(not FileAccess.file_exists(snap_dir.path_join("evil_link")) and not BoxIO.is_symlink(snap_dir.path_join("evil_link")), "make_readonly_snapshot skips symlinks")
	FreeMake.discard_overlay(ov)

func _wait_watch_idle(fb, max_ms: int = 35000) -> void:
	var dl := Time.get_ticks_msec() + max_ms
	while (fb._watch.is_render_busy() or fb._watch._pump_queued) and Time.get_ticks_msec() < dl:
		OS.delay_msec(15)
		await process_frame

func test_end_to_end_watch_board(host: Node, tmp: String) -> void:
	var av := Sandbox.available()
	if not av.ok:
		print("SKIP end-to-end watch test (no bwrap): ", av.error)
		return

	var proj := tmp.path_join("e2e_watch_proj")
	var studio := Studio.new()
	root.add_child(studio)
	await process_frame
	studio.model.internet_access = false
	studio._free_make(proj)
	await process_frame
	var fb = studio.free_board
	var od_dl := Time.get_ticks_msec() + 30000
	while fb != null and fb._view_busy and Time.get_ticks_msec() < od_dl:
		await process_frame
	_check(fb != null and fb._watch != null and fb._watch.enabled, "FreeBoard opens with Watch enabled by default")
	_check(fb._watch_btn != null and fb._watch_btn.text == "Watch: On", "Watch switch visible and On by default")
	_check(fb._follow_btn != null and not fb._follow_btn.visible, "Follow button hidden while actively following")

	var wav_b64 := Marshalls.raw_to_base64(_make_tiny_wav())
	var png_b64 := Marshalls.raw_to_base64(_make_tiny_png(Color.ORANGE))

	var step_state := {"n": 0, "saw_preboot_img": false, "saw_preboot_model": false, "saw_world1": false, "saw_world2_market": false, "saw_broken_kept": false, "saw_story": false, "saw_audio": false, "kept_tex": null}

	var main_tscn_v1 := """[gd_scene load_steps=5 format=3]
[ext_resource type="Script" path="res://scenes/main.gd" id="1"]
[sub_resource type="BoxMesh" id="2"]
size = Vector3(2, 4, 2)
[sub_resource type="SphereMesh" id="3"]
radius = 1.2
height = 2.4
[sub_resource type="PlaneMesh" id="4"]
size = Vector2(36, 36)
[node name="World" type="Node3D"]
script = ExtResource("1")
[node name="Ground" type="MeshInstance3D" parent="."]
mesh = SubResource("4")
[node name="Sun" type="DirectionalLight3D" parent="."]
rotation_degrees = Vector3(-42, 32, 0)
[node name="Tower" type="MeshInstance3D" parent="."]
position = Vector3(-7, 2, -5)
mesh = SubResource("2")
metadata/grove_id = "tower"
[node name="Fountain" type="MeshInstance3D" parent="."]
position = Vector3(0, 1.2, 0)
mesh = SubResource("3")
metadata/grove_id = "fountain"
"""

	var main_tscn_v2 := main_tscn_v1 + """[node name="Market" type="MeshInstance3D" parent="."]
position = Vector3(8, 1.5, 5)
mesh = SubResource("2")
metadata/grove_id = "market"
"""

	fb.ask_tools_override = func(_sys: String, _turns: Array, _tools: Array) -> Dictionary:
		step_state.n += 1
		var n: int = step_state.n
		if n == 1:
			# Step 1 (pre-boot picture created by run command + viewed)
			return {
				"provider": "mock", "raw_items": [], "messages": ["Sketching concept picture."],
				"tool_calls": [
					{"id": "c1", "name": "run", "arguments": {"argv": ["python3", "-c", "import base64,os; os.makedirs('.build',exist_ok=True); open('.build/concept.png','wb').write(base64.b64decode('%s'))" % png_b64]}},
					{"id": "c1b", "name": "view_images", "arguments": {"paths": [".build/concept.png"]}}
				]
			}
		if n == 2:
			# Assert step 1 showed pre-boot picture!
			step_state.saw_preboot_img = (fb._watch.active_mode == "image" and fb._view_rect.texture != null and "concept.png" in fb._watch.current_label)
			# Step 2 (pre-boot standalone 3D model before project.godot exists)
			var obj := "v -1 0 -1\nv 1 0 -1\nv 1 0 1\nv -1 0 1\nv 0 2.2 0\nf 1 2 5\nf 2 3 5\nf 3 4 5\nf 4 1 5\n"
			return {
				"provider": "mock", "raw_items": [], "messages": ["Sculpting standalone shrine model."],
				"tool_calls": [{"id": "c2", "name": "write_file", "arguments": {"path": "models/shrine.obj", "content": obj}}]
			}
		if n == 3:
			await _wait_watch_idle(fb)
			step_state.saw_preboot_model = (fb._watch.active_mode == "3d" and fb._watch.last_good_view.get("model_file", "") == "res://models/shrine.obj" and fb._watch._flight_textures.size() >= 4)
			# Step 3 (first world load with Tower + Fountain)
			return {
				"provider": "mock", "raw_items": [], "messages": ["Building world with Tower and Fountain."],
				"tool_calls": [
					{"id": "c3a", "name": "write_file", "arguments": {"path": "project.godot", "content": "config_version=5\n[application]\nconfig/name=\"Watch Demo\"\nrun/main_scene=\"res://scenes/main.tscn\"\n[rendering]\nrenderer/rendering_method=\"gl_compatibility\"\n"}},
					{"id": "c3b", "name": "write_file", "arguments": {"path": "scenes/main.gd", "content": "extends Node3D\nfunc _ready():\n\tpass\n"}},
					{"id": "c3c", "name": "write_file", "arguments": {"path": "scenes/main.tscn", "content": main_tscn_v1}}
				]
			}
		if n == 4:
			await _wait_watch_idle(fb)
			step_state.saw_world1 = (fb._watch.active_mode == "3d" and fb._watch.stats.renders_ok >= 2 and fb._watch._flight_textures.size() >= 4)
			# Step 4 (add Market via run command so we prove run-command file diffing + smooth camera glide!)
			var v2_b64 := Marshalls.raw_to_base64(main_tscn_v2.to_utf8_buffer())
			return {
				"provider": "mock", "raw_items": [], "messages": ["Adding Market to the east plaza."],
				"tool_calls": [
					{"id": "c4a", "name": "run", "arguments": {"argv": ["python3", "-c", "import base64; open('scenes/main.tscn','wb').write(base64.b64decode('%s'))" % v2_b64]}},
					{"id": "c4b", "name": "write_file", "arguments": {"path": "items/market/market.gd", "content": "extends Node3D\n"}}
				]
			}
		if n == 5:
			await _wait_watch_idle(fb)
			var ids: Array = fb._watch.last_good_view.get("items", []).map(func(it): return str(it.get("id", "")))
			step_state.saw_world2_market = ("market" in ids and fb._watch.current_texture != null)
			step_state.kept_tex = fb._watch.last_good_view.get("texture")
			# Step 5 (intentionally broken GDScript syntax -> Watch must keep last good view quietly!)
			return {
				"provider": "mock", "raw_items": [], "messages": ["Drafting broken experiment."],
				"tool_calls": [{"id": "c5", "name": "write_file", "arguments": {"path": "scenes/main.gd", "content": "extends Node3D\nfunc _ready():\n\t@@@BROKEN_SYNTAX\n"}}]
			}
		if n == 6:
			await _wait_watch_idle(fb)
			step_state.saw_broken_kept = (fb._watch.stats.renders_broken >= 1 and not fb._watch.quiet_notice.is_empty() and fb._watch.last_good_view.get("texture") == step_state.kept_tex)
			# Step 6 (write >16 KB non-spatial story text with BBCode injection attempt)
			var long_story := "extends RefCounted\nconst LINE = \"[img]res://evil.png[/img] Welcome to the harbor.\"\n" + ("# chapter note\n".repeat(1200))
			return {
				"provider": "mock", "raw_items": [], "messages": ["Writing story dialogue."],
				"tool_calls": [
					{"id": "c6a", "name": "write_file", "arguments": {"path": "items/story/story.gd", "content": long_story}}
				]
			}
		if n == 7:
			step_state.saw_story = (fb._watch.active_mode == "text" and fb._text_preview_box.visible and not fb._text_preview_lbl.bbcode_enabled and "Welcome to the harbor." in fb._watch.preview_text)
			# Step 7 (non-spatial sound file via run command)
			return {
				"provider": "mock", "raw_items": [], "messages": ["Composing harbor chime."],
				"tool_calls": [{"id": "c7", "name": "run", "arguments": {"argv": ["python3", "-c", "import base64,os; os.makedirs('items/sound',exist_ok=True); open('items/sound/chime.wav','wb').write(base64.b64decode('%s'))" % wav_b64]}}]
			}
		if n == 8:
			step_state.saw_audio = (fb._watch.active_mode == "audio" and fb._audio_preview_box.visible and fb._audio_track_pick.item_count == 1)
			# Test clicking the audio Play button safely
			fb._toggle_watch_audio()
			_check(fb._watch_audio_player.playing and fb._audio_play_btn.text == "■ Stop", "Audio preview Play button plays decoded WAV safely")
			fb._toggle_watch_audio()
			_check(not fb._watch_audio_player.playing, "Audio preview Stop button stops playback")
			# Fix main.gd so finish verifies cleanly
			return {
				"provider": "mock", "raw_items": [], "messages": ["Fixing main script and finishing."],
				"tool_calls": [
					{"id": "c8a", "name": "write_file", "arguments": {"path": "scenes/main.gd", "content": "extends Node3D\nfunc _ready():\n\tpass\n"}},
					{"id": "c8b", "name": "finish", "arguments": {"summary": "Built Watch Demo."}}
				]
			}
		return {"provider": "mock", "raw_items": [], "messages": ["Done"], "tool_calls": [{"id": "cx", "name": "finish", "arguments": {"summary": "Done"}}]}

	fb._prompt_edit.text = "Build Watch Demo"
	fb._on_send()
	var dl := Time.get_ticks_msec() + 180000
	while fb.busy and Time.get_ticks_msec() < dl:
		OS.delay_msec(15)
		await process_frame
	await _wait_watch_idle(fb)

	_check(step_state.saw_preboot_img, "Step 1: pre-boot picture shown before game loads")
	_check(step_state.saw_preboot_model, "Step 2: pre-boot standalone 3D model rendered via bwrap flight")
	_check(step_state.saw_world1, "Step 3: initial 3D world rendered as smooth multi-frame flight")
	_check(step_state.saw_world2_market, "Step 4: newly added item (Market) appeared in 3D view")
	_check(step_state.saw_broken_kept, "Step 5: broken step kept last good view with quiet notice and build continued")
	_check(step_state.saw_story, "Step 6: story script shown as plain text preview (BBCode disabled)")
	_check(step_state.saw_audio, "Step 7: sound file shown with Play button")

	# Playback advances smoothly and stops drawing when idle (0 draws once flight ends).
	var guard_ticks := 0
	while fb._watch.is_flight_playing() and guard_ticks < 60:
		fb._watch.tick(0.05)
		guard_ticks += 1
	_check(not fb._watch.is_flight_playing(), "Flight playback completes cleanly")
	var drawn_before := int(fb._watch.stats.frames_drawn)
	var ticked_idle: bool = bool(fb._watch.tick(0.1))
	_check(not ticked_idle and int(fb._watch.stats.frames_drawn) == drawn_before, "Idle Watch draws nothing (0 frames when unchanged)")

	# Dragging camera stops following and reveals Follow button; Follow button resumes it.
	var ev_down := InputEventMouseButton.new()
	ev_down.button_index = MOUSE_BUTTON_LEFT; ev_down.pressed = true; ev_down.position = Vector2(100, 100)
	fb._on_view_click(ev_down)
	var ev_move := InputEventMouseMotion.new()
	ev_move.position = Vector2(140, 110)
	fb._on_view_click(ev_move)
	_check(not fb._watch.following and fb._follow_btn.visible, "Dragging camera stops following and shows Follow button")
	var ev_up := InputEventMouseButton.new()
	ev_up.button_index = MOUSE_BUTTON_LEFT; ev_up.pressed = false; ev_up.position = Vector2(140, 110)
	fb._on_view_click(ev_up)
	await _wait_watch_idle(fb)
	_check(not fb._watch.following, "Manual orbit keeps following paused")

	# Clicking Follow resumes following and hides Follow button.
	fb._on_follow()
	_check(fb._watch.following and not fb._follow_btn.visible, "Follow button resumes following")
	await _wait_watch_idle(fb)

	# Panel hidden skips Watch renders.
	var skip_before := int(fb._watch.stats.renders_skipped)
	fb._watch.set_panel_visible(false)
	fb._watch.on_step({"step": 99, "tool_calls": [], "project_dir": proj, "overlay": fb.overlay})
	_check(int(fb._watch.stats.renders_skipped) == skip_before + 1 and not fb._watch.is_render_busy(), "Hidden panel skips Watch rendering")
	fb._watch.set_panel_visible(true)

	# Switching Watch off disables renders, updates switch label, and restores original layout.
	_check(fb._view_card.size_flags_stretch_ratio > 2.0 and fb._right_card.custom_minimum_size.x < 220, "Watch On gives world view most of the window and narrows side panels")
	fb._toggle_watch()
	_check(not fb._watch.enabled and fb._watch_btn.text == "Watch: Off", "Watch switch turns Watch mode off")
	_check(fb._view_card.size_flags_stretch_ratio == 1.0 and fb._right_card.custom_minimum_size.x == 270 and fb._left_card.custom_minimum_size.x == 220, "Switching Watch off restores original board layout")
	var skip_off := int(fb._watch.stats.renders_skipped)
	fb._watch.on_step({"step": 100, "tool_calls": [], "project_dir": proj, "overlay": fb.overlay})
	_check(int(fb._watch.stats.renders_skipped) == skip_off + 1 and not fb._watch.is_render_busy(), "Switched-off Watch performs zero renders")

	# Reopening Watch on an existing unapplied overlay attaches and previews it cleanly.
	var reopen_proj := tmp.path_join("reopen_ov_proj")
	var reopen_ov := FreeMake.open_overlay(reopen_proj, "kept_unapplied")
	BoxIO.write_regular_bytes(reopen_ov.upper, "art/kept_preview.png", _make_tiny_png(Color.TEAL))
	var w_reopen := FreeWatch.new()
	w_reopen.attach_workspace(host, reopen_proj, reopen_ov, true)
	_check(w_reopen.active_mode == "image" and "kept_preview.png" in w_reopen.current_label and w_reopen.current_texture != null, "attach_workspace reopens Watch cleanly on kept unapplied overlay files")
	w_reopen.dispose()
	FreeMake.discard_overlay(reopen_ov)

	var work_root: String = fb._watch._work_root
	fb.close_board()
	var cl_dl := Time.get_ticks_msec() + 15000
	while studio.free_board != null and Time.get_ticks_msec() < cl_dl:
		await process_frame
	_check(work_root.is_empty() or not DirAccess.dir_exists_absolute(work_root), "Closing FreeBoard cleans up Watch temp directory")
	studio.queue_free()
	await process_frame
