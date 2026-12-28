extends SceneTree
## Watch mode tests for whole-game free-making:
## - Pure step diffing, read-only look detection, item mapping, audio decode, snapshots
## - Pre-boot pictures and single 3D models before project.godot exists
## - Smooth sandboxed 3D camera flights with highlight rects and short labels
## - Broken step resilience (keeps last good view quietly, build goes on untouched)
## - Non-spatial captions keep the world on screen
## - Manual camera drag stops following; Follow button resumes it
## - Model gets the same prompts, turns and tools with Watch on or off; Watch switch off, hidden panel, and idle draw nothing

const BoxIO = preload("res://addons/grove/box_io.gd")
const Sandbox = preload("res://addons/grove/sandbox.gd")
const Index = preload("res://addons/grove/free_index.gd")
const FreeMake = preload("res://addons/grove/free_make.gd")
const FreeWatch = preload("res://addons/grove/free_watch.gd")
const Studio = preload("res://addons/grove/studio.gd")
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

func _run() -> void:
	var host := Node.new()
	root.add_child(host)
	var tmp := OS.get_temp_dir().path_join("grove-watch-test-%d" % OS.get_process_id())
	Sandbox.remove_tree(tmp)
	DirAccess.make_dir_recursive_absolute(tmp)

	test_unit_classification_and_safety(tmp)
	if not Needs.skip("free_watch_test sandbox tests"):
		await test_model_traffic_same_with_watch_off(tmp)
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
	var c1 := FreeWatch.classify_step(proj, ov.upper, d1, [], idx1, after1, false)
	_check(c1.kind == "image" and "concept.png" in c1.label, "Pre-boot picture classified as image preview")

	# Pre-boot standalone 3D model
	BoxIO.write_regular_text(ov.upper, "models/obelisk.obj", "v 0 0 0\nv 1 0 0\nv 0 2 0\nf 1 2 3\n")
	var after2 := FreeWatch.scan_workspace_mtimes(dirs.game, ov.upper)
	var d2 := FreeWatch.diff_mtimes(after1, after2)
	var c2 := FreeWatch.classify_step(proj, ov.upper, d2, [], idx1, after2, false)
	_check(c2.kind == "model" and c2.model_file == "res://models/obelisk.obj", "Pre-boot .obj classified as standalone 3D model")

	# World with tracked items
	BoxIO.write_regular_text(ov.upper, "project.godot", "config_version=5\n[application]\nconfig/name=\"Unit World\"\nrun/main_scene=\"res://scenes/main.tscn\"\n")
	BoxIO.write_regular_text(ov.upper, "items/beacon/beacon.tscn", "[gd_scene format=3]\n[node name=\"Beacon\" type=\"Node3D\"]\nmetadata/grove_id = \"beacon\"\n")
	BoxIO.write_regular_text(ov.upper, "scenes/main.tscn", "[gd_scene load_steps=2 format=3]\n[ext_resource type=\"PackedScene\" path=\"res://items/beacon/beacon.tscn\" id=\"1\"]\n[node name=\"Main\" type=\"Node3D\"]\n[node name=\"Beacon\" parent=\".\" instance=ExtResource(\"1\")]\nposition = Vector3(5, 0, -3)\n")
	var after3 := FreeWatch.scan_workspace_mtimes(dirs.game, ov.upper)
	var d3 := FreeWatch.diff_mtimes(after2, after3)
	var idx3 := Index.index_project(dirs.game, ov.upper)
	var c3 := FreeWatch.classify_step(proj, ov.upper, d3, [], idx3, after3, false)
	_check(c3.kind == "world" and c3.target_id == "beacon" and c3.target_pos is Array, "World step maps changed item file to tracked item + 3D pos (got: %s)" % JSON.stringify(c3))

	var reads := [{"name": "run", "arguments": {"argv": ["cat", "items/beacon/beacon.tscn"]}}, {"name": "view_images", "arguments": {"paths": ["concept.png"]}}]
	var reading := FreeWatch.classify_step(proj, ov.upper, {}, reads, idx3, after3, true)
	_check(reading.kind == "none", "Looking at a picture leaves the camera where it is")
	var placed := [
		{"id": "beacon", "name": "Beacon", "path": "Beacon", "scene": "res://items/beacon/beacon.tscn", "has_bounds": true},
		{"id": "Old Mill", "name": "Old Mill", "path": "Old Mill", "scene": "", "has_bounds": true},
		{"id": "Palm", "name": "Palm", "path": "Palm", "scene": "res://items/palm/palm.tscn", "has_bounds": true},
		{"id": "Palm2", "name": "Palm2", "path": "Palm2", "scene": "res://items/palm/palm.tscn", "has_bounds": true}]
	var look := func(command: String) -> Dictionary:
		return FreeWatch.classify_step(proj, ov.upper, {}, [{"name": "run", "arguments": {"argv": ["bash", "-lc", command]}}], idx3, after3, true, false, [], placed)
	for c in [["cat items/beacon/beacon.tscn", "Beacon"], ["grep -n 'Old Mill' scenes/main.tscn", "Old Mill"]]:
		var seen: Dictionary = look.call(c[0])
		_check(seen.kind == "world" and seen.label == "Looking at " + c[1] and seen.target_items == [c[1]], "Reading about one placed item looks at it (got %s)" % JSON.stringify(seen))
	for command in ["cat scenes/main.tscn", "cat items/palm/palm.tscn", "grep -E 'Beacon|Palm' scenes/main.tscn", "grep Beaconing scenes/main.tscn", "cat items/beacon/beacon.gd", "grep -rn Beacon --include=*.gd .", "file art/Beacon.png", "file Beacon.wav", "ls"]:
		_check(look.call(command).kind == "none", "The view stays for: " + command)

	# Non-spatial story & sound (including >16 KB scripts and non-spatial scripts inside items/game/)
	BoxIO.write_regular_text(ov.upper, "items/game/combat.gd", "extends RefCounted\nconst HP = 100\nfunc damage(): return 10\n")
	var big_story := "extends RefCounted\nconst INTRO = \"The island wakes.\"\n" + ("# lore line\n".repeat(1600))
	BoxIO.write_regular_text(ov.upper, "items/story/story.gd", big_story)
	var after4 := FreeWatch.scan_workspace_mtimes(dirs.game, ov.upper)
	var c4_combat := FreeWatch.classify_step(proj, ov.upper, {"added": ["items/game/combat.gd"], "modified": [], "deleted": []}, [], idx3, after4, true)
	_check(c4_combat.kind == "text" and c4_combat.label == "Rules · Combat", "Non-spatial items/game/combat.gd classified as Rules · Combat (got %s)" % str(c4_combat.label))
	var c4 := FreeWatch.classify_step(proj, ov.upper, {"added": ["items/story/story.gd"], "modified": [], "deleted": []}, [], idx3, after4, true)
	_check(c4.kind == "text" and c4.label == "Story", "Non-spatial >16KB story script classified as Story (got %s)" % str(c4.label))
	BoxIO.write_regular_text(ov.upper, "station_builder.gd", "extends RefCounted\nconst Kit = preload(\"res://kit.gd\")\n")
	BoxIO.write_regular_text(ov.upper, "sound_player.gd", "extends AudioStreamPlayer\n")
	var after_mix := FreeWatch.scan_workspace_mtimes(dirs.game, ov.upper)
	for other in ["README.md", "data/layout.json", "items/game/combat.gd", "items/sound/chime.wav", "sound_player.gd"]:
		var mixed := FreeWatch.classify_step(proj, ov.upper, {"added": [other, "station_builder.gd"], "modified": [], "deleted": []}, [], idx3, after_mix, true)
		_check(mixed.kind == "world" and mixed.target_script == "res://station_builder.gd", "A builder written with %s still refreshes the world (got %s)" % [other, JSON.stringify(mixed)])
	# Any tracked item can be the focus, whatever it is called.
	BoxIO.write_regular_text(ov.upper, "items/lagoon/lagoon.tscn", "[gd_scene format=3]\n[node name=\"Lagoon\" type=\"Node3D\"]\nmetadata/grove_id = \"lagoon\"\n")
	BoxIO.write_regular_text(ov.upper, "items/lagoon/main.gd", "extends Node3D\n")
	var after4b := FreeWatch.scan_workspace_mtimes(dirs.game, ov.upper)
	var idx4 := Index.index_project(dirs.game, ov.upper)
	var c4_lagoon := FreeWatch.classify_step(proj, ov.upper, {"added": [], "modified": ["items/lagoon/lagoon.tscn"], "deleted": []}, [], idx4, after4b, true)
	_check(c4_lagoon.target_id == "lagoon" and c4_lagoon.label == "Editing · Lagoon", "Item named Lagoon is focused and labelled (got %s)" % JSON.stringify(c4_lagoon))
	var c4_main := FreeWatch.classify_step(proj, ov.upper, {"added": [], "modified": ["items/lagoon/main.gd"], "deleted": []}, [], idx4, after4b, true)
	_check(c4_main.target_id == "lagoon", "A script called main.gd still belongs to its own item (got %s)" % JSON.stringify(c4_main))
	var made_by_one_script := {"items": {
		"palm": {"id": "palm", "name": "Palm", "kind": "Node3D", "creator": "res://isle.gd:4", "files": ["isle.gd"], "pos": [1, 0, 0]},
		"hut": {"id": "hut", "name": "Hut", "kind": "Node3D", "creator": "res://isle.gd:9", "files": ["isle.gd"], "pos": [9, 0, 0]}
	}}
	_check(FreeWatch.map_file_to_item(made_by_one_script, "isle.gd").is_empty(), "A script that makes several items is not mistaken for one of them")

	# Nodes placed straight into the main scene become the focus; an unrelated edit keeps the whole view.
	var main_before := BoxIO.read_regular_text(ov.upper, "scenes/main.tscn")
	var market_node := "[node name=\"Market\" type=\"MeshInstance3D\" parent=\".\"]\nposition = Vector3(8, 0, 5)\n"
	var focus_after := func(old_idx: Dictionary, main_text: String) -> Dictionary:
		BoxIO.write_regular_text(ov.upper, "scenes/main.tscn", main_text)
		var new_idx := Index.index_project(dirs.game, ov.upper)
		var plan := FreeWatch.classify_step(proj, ov.upper, {"added": [], "modified": ["scenes/main.tscn"], "deleted": []}, [], new_idx, after4b, true, false, FreeWatch.changed_main_items(old_idx, new_idx))
		plan.idx = new_idx
		return plan
	var c_market: Dictionary = focus_after.call(idx4, str(main_before.text) + market_node)
	_check(c_market.target_id == "market" and c_market.target_items == ["Market"] and c_market.label == "Editing · Market", "Market added to the main scene is the focus (got %s)" % c_market.label)
	var c_same: Dictionary = focus_after.call(c_market.idx, str(main_before.text) + market_node + "\n")
	_check(c_same.target_id.is_empty() and c_same.target_items.is_empty() and c_same.label == "Editing · Unit World", "Main scene edit that changes no item keeps the whole view (got %s)" % c_same.label)
	var c_moved: Dictionary = focus_after.call(c_same.idx, str(main_before.text).replace("Vector3(5, 0, -3)", "Vector3(6, 0, -3)") + market_node.replace("8, 0, 5", "9, 0, 5"))
	_check(c_moved.target_id == "beacon" and c_moved.target_items == ["Beacon", "Market"] and c_moved.label == "Editing · Beacon", "Several moved items are framed together and the first is named (got %s)" % str(c_moved.target_items))
	BoxIO.write_regular_text(ov.upper, "scenes/main.tscn", str(main_before.text))

	var before5 := FreeWatch.scan_workspace_mtimes(dirs.game, ov.upper)
	BoxIO.write_regular_bytes(ov.upper, "items/sound/chime.wav", wav)
	var after5 := FreeWatch.scan_workspace_mtimes(dirs.game, ov.upper)
	var c5 := FreeWatch.classify_step(proj, ov.upper, FreeWatch.diff_mtimes(before5, after5), [], idx3, after5, true)
	_check(c5.kind == "audio" and "chime.wav" in c5.label, "Audio file classified as Sound preview with Play button")

	# Read-only snapshot refuses symlinks and keeps regular files intact.
	OS.execute("/usr/bin/ln", ["-s", "/etc/passwd", ov.upper.path_join("evil_link")])
	var snap_dir := tmp.path_join("unit_snap")
	var sr := FreeWatch.make_readonly_snapshot(dirs.game, ov.upper, dirs.godot_cache, snap_dir)
	_check(sr.ok and FileAccess.file_exists(snap_dir.path_join("project.godot")), "make_readonly_snapshot creates readable copy")
	_check(not FileAccess.file_exists(snap_dir.path_join("evil_link")) and not BoxIO.is_symlink(snap_dir.path_join("evil_link")), "make_readonly_snapshot skips symlinks")
	FreeMake.discard_overlay(ov)

	# Hardlinked snapshots never change the project's own files.
	var big := PackedByteArray()
	big.resize(100000)
	BoxIO.write_regular_bytes(dirs.game, "art/big.bin", big)
	var big_abs: String = str(dirs.game).path_join("art/big.bin")
	FileAccess.set_unix_permissions(big_abs, 0x124)
	FreeWatch.make_readonly_snapshot(dirs.game, "", dirs.godot_cache, snap_dir)
	FreeWatch.remove_snapshot(snap_dir)
	_check(not DirAccess.dir_exists_absolute(snap_dir) and FileAccess.get_file_as_bytes(big_abs).size() == 100000 and FileAccess.get_unix_permissions(big_abs) == 0x124, "Removing a snapshot keeps project files and their permissions")

	# Deleting an already applied file or folder is noticed (overlay whiteouts).
	BoxIO.write_regular_text(dirs.game, "items/tower/tower.gd", "extends Node3D\n")
	BoxIO.write_regular_text(dirs.game, "items/shed/shed.gd", "extends Node3D\n")
	var ov2 := FreeMake.open_overlay(proj, "unit_ov_del")
	var before_del := FreeWatch.scan_workspace_mtimes(dirs.game, ov2.upper)
	DirAccess.make_dir_recursive_absolute(str(ov2.upper).path_join("items/tower"))
	OS.execute("/usr/bin/mknod", [str(ov2.upper).path_join("items/tower/tower.gd"), "c", "0", "0"])
	OS.execute("/usr/bin/mknod", [str(ov2.upper).path_join("items/shed"), "c", "0", "0"])
	var d_del := FreeWatch.diff_mtimes(before_del, FreeWatch.scan_workspace_mtimes(dirs.game, ov2.upper))
	_check(d_del.deleted == ["items/shed/shed.gd", "items/tower/tower.gd"], "Deleted applied files are reported (got %s)" % JSON.stringify(d_del))
	FreeMake.discard_overlay(ov2)

func _wait_watch_idle(fb, max_ms: int = 35000) -> void:
	var dl := Time.get_ticks_msec() + max_ms
	while (fb._watch.is_render_busy() or fb._watch._pump_queued) and Time.get_ticks_msec() < dl:
		OS.delay_msec(15)
		await process_frame

func _open_board(proj: String):
	var studio := Studio.new()
	root.add_child(studio)
	await process_frame
	studio.model.internet_access = false
	studio._free_make(proj)
	await process_frame
	var dl := Time.get_ticks_msec() + 30000
	while studio.free_board._view_busy and Time.get_ticks_msec() < dl:
		await process_frame
	return studio

func _close_board(studio) -> void:
	studio.free_board.close_board()
	var dl := Time.get_ticks_msec() + 15000
	while studio.free_board != null and Time.get_ticks_msec() < dl:
		await process_frame
	studio.queue_free()
	await process_frame

func test_model_traffic_same_with_watch_off(tmp: String) -> void:
	var sent := {}
	for watch_on in [true, false]:
		var studio = await _open_board(tmp.path_join("traffic_%s/same_proj" % ("a" if watch_on else "b")))
		var fb = studio.free_board
		if not watch_on: fb._toggle_watch()
		var calls := []
		fb.ask_tools_override = func(sys: String, turns: Array, tools: Array) -> Dictionary:
			calls.append(JSON.stringify([sys, turns, tools]).replace("traffic_a", "traffic").replace("traffic_b", "traffic"))
			if calls.size() == 1:
				return {"provider": "mock", "raw_items": [], "messages": ["Writing."], "tool_calls": [
					{"id": "t1", "name": "write_file", "arguments": {"path": "project.godot", "content": "config_version=5\n[application]\nconfig/name=\"Traffic\"\nrun/main_scene=\"res://main.tscn\"\n[rendering]\nrenderer/rendering_method=\"gl_compatibility\"\n"}},
					{"id": "t2", "name": "write_file", "arguments": {"path": "main.tscn", "content": "[gd_scene load_steps=2 format=3]\n[sub_resource type=\"BoxMesh\" id=\"1\"]\n[node name=\"Main\" type=\"Node3D\"]\n[node name=\"Crate\" type=\"MeshInstance3D\" parent=\".\"]\nmesh = SubResource(\"1\")\n"}}
				]}
			if calls.size() >= 5: fb._on_stop()
			return {"provider": "mock", "raw_items": [], "messages": ["Done."], "tool_calls": [{"id": "t3", "name": "finish", "arguments": {"summary": "Done."}}]}
		fb._prompt_edit.text = "Make a crate"
		await fb._on_send()
		await _wait_watch_idle(fb)
		_check((int(fb._watch.stats.renders_ok) > 0) == watch_on, "Watch %s during the traffic check" % ("shows the step" if watch_on else "stays off"))
		sent[watch_on] = calls
		await _close_board(studio)
	_check(sent[true].size() >= 2 and sent[true] == sent[false], "Model gets identical prompts, turns and tools with Watch on and off")

func _mouse(fb, pressed: bool, pos: Vector2) -> void:
	var ev := InputEventMouseButton.new()
	ev.button_index = MOUSE_BUTTON_LEFT
	ev.pressed = pressed
	ev.position = pos
	fb._on_view_click(ev)

func _item_view_pos(fb, id: String) -> Vector2:
	fb._live_view.set_highlight(id)
	var result: Array = await fb._live_view.selection_ready
	var r: Array = result[1]
	if not r.is_empty():
		var tex: Vector2 = fb._view_rect.texture.get_size()
		var fit: Vector2 = fb._view_rect.size / tex
		var sc := maxf(fit.x, fit.y) if fb._view_rect.stretch_mode == TextureRect.STRETCH_KEEP_ASPECT_COVERED else minf(fit.x, fit.y)
		return Vector2(r[0] + r[2] * 0.5, r[1] + r[3] * 0.5) * sc + (fb._view_rect.size - tex * sc) * 0.5
	return Vector2(-1, -1)

func _edit(fb, proj: String, step: int, rel: String, text: String, calls: Array = []) -> void:
	if not rel.is_empty(): BoxIO.write_regular_text(fb.overlay.upper, rel, text)
	await fb._watch.on_step({"step": step, "tool_calls": calls, "project_dir": proj, "overlay": fb.overlay})

func _look(fb) -> Vector3:
	var l: Array = fb._watch.last_good_view.camera.look
	return Vector3(l[0], l[1], l[2])

func _check_focus_on_changed_items(fb, proj: String, main_tscn: String) -> void:
	var w = fb._watch
	# Editing an untagged item's own scene goes to the placed item, not to a named part inside it.
	var palm := "[gd_scene format=3]\n[sub_resource type=\"BoxMesh\" id=\"1\"]\nsize = Vector3(1, %s, 1)\n[node name=\"Palm\" type=\"Node3D\"]\n[node name=\"Trunk\" type=\"MeshInstance3D\" parent=\".\"]\nposition = Vector3(0, 2, 0)\nmesh = SubResource(\"1\")\n[node name=\"Leaves\" type=\"MeshInstance3D\" parent=\".\"]\nposition = Vector3(0, 4, 0)\nmesh = SubResource(\"1\")\n"
	var with_palm := main_tscn.replace("[sub_resource type=\"BoxMesh\"", "[ext_resource type=\"PackedScene\" path=\"res://items/palm/palm.tscn\" id=\"9\"]\n[sub_resource type=\"BoxMesh\"") + "[node name=\"Palm\" parent=\".\" instance=ExtResource(\"9\")]\nposition = Vector3(-12, 0, 6)\n"
	BoxIO.write_regular_text(fb.overlay.upper, "items/palm/palm.tscn", palm % "2")
	await _edit(fb, proj, 9, "scenes/main.tscn", with_palm)
	await _wait_watch_idle(fb)
	_check(w.current_label == "Editing · Palm" or w.current_label == "Added · Palm", "New untagged item is named, not its inner part (got %s)" % w.current_label)
	await _edit(fb, proj, 10, "items/palm/palm.tscn", palm % "3")
	_check(w.latest_focus.target_pos == [-12.0, 0.0, 6.0], "Target position is the placed item's (got %s)" % str(w.latest_focus.target_pos))
	await _wait_watch_idle(fb)
	_check(w.current_label == "Editing · Palm" and _look(fb).distance_to(Vector3(-12, 3, 6)) < 1.5 and w._flight_frames_meta[-1].highlight_rect.size() == 4, "Editing an untagged item scene focuses and highlights that item (got %s at %s)" % [w.current_label, _look(fb)])

	# An untagged item inside another item's scene is focused at its real place, also after a drag.
	var hut := "[gd_scene format=3]\n[sub_resource type=\"BoxMesh\" id=\"1\"]\nsize = Vector3(2, %s, 2)\n[node name=\"Hut\" type=\"Node3D\"]\n[node name=\"Walls\" type=\"MeshInstance3D\" parent=\".\"]\nposition = Vector3(0, 1, 0)\nmesh = SubResource(\"1\")\n"
	var village := "[gd_scene format=3]\n[ext_resource type=\"PackedScene\" path=\"res://items/hut/hut.tscn\" id=\"1\"]\n[sub_resource type=\"BoxMesh\" id=\"2\"]\n[node name=\"Village\" type=\"Node3D\"]\n[node name=\"Hut\" parent=\".\" instance=ExtResource(\"1\")]\nposition = Vector3(5, 0, 0)\n[node name=\"Well\" type=\"MeshInstance3D\" parent=\".\"]\nposition = Vector3(-5, 0.5, 0)\nmesh = SubResource(\"2\")\n"
	BoxIO.write_regular_text(fb.overlay.upper, "items/hut/hut.tscn", hut % "2")
	BoxIO.write_regular_text(fb.overlay.upper, "items/village/village.tscn", village)
	await _edit(fb, proj, 11, "scenes/main.tscn", with_palm.replace("[sub_resource type=\"BoxMesh\"", "[ext_resource type=\"PackedScene\" path=\"res://items/village/village.tscn\" id=\"10\"]\n[sub_resource type=\"BoxMesh\"") + "[node name=\"Village\" parent=\".\" instance=ExtResource(\"10\")]\nposition = Vector3(14, 0, -14)\n")
	await _wait_watch_idle(fb)
	await _edit(fb, proj, 12, "items/hut/hut.tscn", hut % "2.5")
	await _wait_watch_idle(fb)
	var hut_at := Vector3(19, 1, -14)
	_check(w.current_label == "Editing · Hut" and _look(fb).distance_to(hut_at) < 1.0 and w._flight_frames_meta[-1].highlight_rect.size() == 4, "Editing an untagged item nested in another item's scene focuses and highlights it (got %s at %s)" % [w.current_label, _look(fb)])
	w.request_manual_orbit(70.0, 25.0, 0.0)
	await _wait_watch_idle(fb)
	_check(_look(fb).distance_to(hut_at) < 1.0 and w._flight_frames_meta[-1].highlight_rect.size() == 4, "Turning the view keeps the nested item in focus (got %s)" % _look(fb))
	w.resume_following()
	await _wait_watch_idle(fb)
	# A nested script whose node shows nothing falls back to the placed item that contains it.
	BoxIO.write_regular_text(fb.overlay.upper, "items/village/village.tscn", village.replace("[sub_resource", "[ext_resource type=\"Script\" path=\"res://items/bell/bell.gd\" id=\"3\"]\n[sub_resource") + "[node name=\"Bell\" type=\"Node3D\" parent=\".\"]\nscript = ExtResource(\"3\")\n")
	await _edit(fb, proj, 13, "items/bell/bell.gd", "extends Node3D\n")
	await _wait_watch_idle(fb)
	await _edit(fb, proj, 14, "items/bell/bell.gd", "extends Node3D\nvar rings := 3\n")
	await _wait_watch_idle(fb)
	_check(w.current_label == "Editing · Bell" and _look(fb).distance_to(Vector3(14.5, 1, -14)) < 1.5 and w._flight_frames_meta[-1].highlight_rect.size() == 4, "Editing a nested part that shows nothing shows the item around it (got %s at %s)" % [w.current_label, _look(fb)])

	# Script-only edits inside a zone too wide to frame go to the node that runs the script, also after a drag.
	var farm := "extends Node3D\nfunc _ready():\n\tfor i in 2:\n\t\tvar barn := MeshInstance3D.new()\n\t\tbarn.name = \"Barn%%d\" %% i\n\t\tbarn.mesh = BoxMesh.new()\n\t\tbarn.position = Vector3(i * 3 - 1.5, %s, 0)\n\t\tadd_child(barn)\n"
	BoxIO.write_regular_text(fb.overlay.upper, "items/farm/farm.gd", farm % "0.5")
	BoxIO.write_regular_text(fb.overlay.upper, "items/farm/farm.tscn", "[gd_scene format=3]\n[ext_resource type=\"Script\" path=\"res://items/farm/farm.gd\" id=\"1\"]\n[node name=\"Farm\" type=\"Node3D\"]\nscript = ExtResource(\"1\")\n")
	BoxIO.write_regular_text(fb.overlay.upper, "items/shrine/shrine.gd", "extends MeshInstance3D\n")
	BoxIO.write_regular_text(fb.overlay.upper, "zones/yard.tscn", "[gd_scene format=3]\n[ext_resource type=\"PackedScene\" path=\"res://items/farm/farm.tscn\" id=\"1\"]\n[ext_resource type=\"Script\" path=\"res://items/shrine/shrine.gd\" id=\"2\"]\n[sub_resource type=\"PlaneMesh\" id=\"3\"]\nsize = Vector2(40, 40)\n[sub_resource type=\"BoxMesh\" id=\"4\"]\n[node name=\"Yard\" type=\"Node3D\"]\n[node name=\"Floor\" type=\"MeshInstance3D\" parent=\".\"]\nmesh = SubResource(\"3\")\n[node name=\"Farm\" parent=\".\" instance=ExtResource(\"1\")]\nposition = Vector3(-10, 0, 0)\n[node name=\"Shrine\" type=\"MeshInstance3D\" parent=\".\"]\nposition = Vector3(12, 0.5, 0)\nmesh = SubResource(\"4\")\nscript = ExtResource(\"2\")\n")
	await _edit(fb, proj, 15, "scenes/main.tscn", with_palm.replace("[sub_resource type=\"BoxMesh\"", "[ext_resource type=\"PackedScene\" path=\"res://zones/yard.tscn\" id=\"10\"]\n[sub_resource type=\"BoxMesh\"") + "[node name=\"Yard\" parent=\".\" instance=ExtResource(\"10\")]\nposition = Vector3(0, 0, -10)\n")
	await _wait_watch_idle(fb)
	for c in [[16, "Farm", "items/farm/farm.gd", farm % "0.6", Vector3(-10, 0.6, -10)], [17, "Shrine", "items/shrine/shrine.gd", "extends MeshInstance3D\nvar glow := 2\n", Vector3(12, 0.5, -10)]]:
		await _edit(fb, proj, c[0], c[2], c[3])
		await _wait_watch_idle(fb)
		_check(w.current_label == "Editing · " + c[1] and _look(fb).distance_to(c[4]) < 0.5 and w._flight_frames_meta[-1].highlight_rect.size() == 4, "Editing only the script of a nested %s focuses and highlights it (got %s at %s)" % [c[1], w.current_label, _look(fb)])
		w.request_manual_orbit(70.0, 25.0, 0.0)
		await _wait_watch_idle(fb)
		_check(_look(fb).distance_to(c[4]) < 0.5 and w._flight_frames_meta[-1].highlight_rect.size() == 4, "Turning the view keeps the nested %s in focus and highlighted (got %s)" % [c[1], _look(fb)])
		w.resume_following()
		await _wait_watch_idle(fb)

	# Several new items: framed together when they fit, otherwise the first named one is shown.
	var gates := func(at: float) -> String:
		var out := with_palm
		for g in [["NorthGate", -at], ["SouthGate", at]]:
			out += "[node name=\"%s\" type=\"MeshInstance3D\" parent=\".\"]\nposition = Vector3(%s, 1.2, %s)\nmesh = SubResource(\"2\")\n" % [g[0], g[1], g[1]]
		return out
	await _edit(fb, proj, 18, "scenes/main.tscn", gates.call(4.5))
	await _wait_watch_idle(fb)
	var shown := {}
	for it in w.last_good_view.items:
		if it.has("screen_rect"): shown[str(it.id)] = it.screen_rect
	var inside := func(r: Array) -> bool: return r.size() == 4 and r[0] > 0 and r[1] > 0 and r[0] + r[2] < 832 and r[1] + r[3] < 468
	_check(inside.call(shown.get("NorthGate", [])) and inside.call(shown.get("SouthGate", [])), "Two items about 13 m apart are both fully in the picture (got %s, %s)" % [shown.get("NorthGate"), shown.get("SouthGate")])
	await _edit(fb, proj, 19, "scenes/main.tscn", gates.call(16.0))
	await _wait_watch_idle(fb)
	var rect: Array = w._flight_frames_meta[-1].highlight_rect
	_check(w.current_label == "Editing · NorthGate" and _look(fb).distance_to(Vector3(-16, 1.2, -16)) < 1.0 and inside.call(rect), "Items too far apart to frame show and highlight the first named one (got %s at %s, highlight %s)" % [w.current_label, _look(fb), rect])

func _check_view_controls(fb, proj: String, main_tscn: String) -> void:
	var w = fb._watch
	var good_gd := "extends Node3D\nfunc _ready():\n\tpass\n"
	var ids := func() -> Array: return w.last_good_view.get("items", []).map(func(it): return str(it.get("id", "")))

	# An edit made while the camera is paused shows up later, even if a read-only step came after it.
	w.stop_following()
	await _edit(fb, proj, 20, "scenes/main.tscn", main_tscn + "[node name=\"Kiosk\" type=\"MeshInstance3D\" parent=\".\"]\nposition = Vector3(4, 1.5, -6)\nmesh = SubResource(\"2\")\nmetadata/grove_id = \"kiosk\"\n")
	await _edit(fb, proj, 21, "", "", [{"name": "run", "arguments": {"argv": ["grep", "Fountain", "scenes/main.tscn"]}}])
	_check(w.latest_focus.step == 20, "Reading does not replace a paused edit")
	fb._on_follow()
	await _wait_watch_idle(fb)
	_check("kiosk" in ids.call(), "Edit skipped while paused appears after Follow (got %s)" % str(ids.call()))

	# Moving a paused camera uses the last good world, not a half-written one that was never shown.
	w.stop_following()
	await _edit(fb, proj, 29, "scenes/main.gd", "extends Node3D\n@@@HALF WRITTEN\n")
	var paused_ok := int(w.stats.renders_ok)
	var paused_broken := int(w.stats.renders_broken)
	fb._orbit(15.0, 0.0, 0.0)
	await _wait_watch_idle(fb)
	_check(int(w.stats.renders_ok) == paused_ok + 1 and int(w.stats.renders_broken) == paused_broken and w.quiet_notice.is_empty(), "Paused camera still moves after an unshown broken edit (notice: %s)" % w.quiet_notice)
	w.following = true

	# Two broken steps in a row keep the last good view usable.
	for n in 2:
		await _edit(fb, proj, 22 + n, "scenes/main.gd", "extends Node3D\n@@@BROKEN%s\n" % "!".repeat(n))
		await _wait_watch_idle(fb)
	var broken_before := int(w.stats.renders_broken)
	var ok_before := int(w.stats.renders_ok)
	fb._orbit(20.0, 0.0, 0.0)
	await _wait_watch_idle(fb)
	_check(int(w.stats.renders_ok) == ok_before + 1 and int(w.stats.renders_broken) == broken_before and "kiosk" in ids.call(), "Camera still moves around the last good view after two broken steps")
	_check(not w.quiet_notice.is_empty(), "The broken-step notice stays while the old view is shown")

	# A slow broken render never replaces a newer story preview.
	fb._on_follow()
	await _wait_watch_idle(fb)
	await _edit(fb, proj, 24, "scenes/main.gd", "extends Node3D\n@@@BROKEN again\n")
	await _edit(fb, proj, 25, "items/story/story.gd", "extends RefCounted\n# newer story\n")
	await _wait_watch_idle(fb)
	_check(int(w.stats.renders_broken) > broken_before and w.active_mode == "3d" and fb._view_rect.visible and w.current_label == "Story", "A broken render keeps the world and the newer caption")

	# Refresh clears the story caption and reports the real distance.
	await _edit(fb, proj, 26, "scenes/main.gd", good_gd)
	await _wait_watch_idle(fb)
	await _edit(fb, proj, 27, "items/story/story.gd", "extends RefCounted\n# newest story text\n")
	fb.selected_item = ""
	fb.view_dist = 0.0
	await fb._refresh_view()
	_check(fb._view_rect.visible and not fb._text_preview_box.visible and fb._watch_overlay.highlight_rect.is_empty(), "Refresh keeps the world on screen")
	var cam: Dictionary = fb.last_view.get("meta", {}).get("camera", {})
	var pos := Vector3(cam.pos[0], cam.pos[1], cam.pos[2])
	var look := Vector3(cam.look[0], cam.look[1], cam.look[2])
	_check(absf(float(cam.dist) - pos.distance_to(look)) < 0.1, "Refresh reports the real camera distance (got %s, real %s)" % [cam.dist, pos.distance_to(look)])

	# Click selects, drag does not, and a state change never undoes a drag in progress.
	var at := await _item_view_pos(fb, "tower")
	_mouse(fb, true, at)
	var mv := InputEventMouseMotion.new()
	mv.position = at + Vector2(60, 0)
	fb._on_view_click(mv)
	var dragged_yaw: float = fb.view_yaw
	w.state_changed.emit()
	_check(fb._view_rect.visible and not fb._text_preview_box.visible, "Refreshed view stays on screen while it is dragged")
	_check(fb.view_yaw == dragged_yaw, "Watch updates keep the camera angle of a drag in progress")
	_mouse(fb, false, mv.position)
	_check(fb.selected_item.is_empty(), "Dragging does not select an item (got %s)" % fb.selected_item)
	await _wait_watch_idle(fb)
	at = await _item_view_pos(fb, "tower")
	_mouse(fb, true, at)
	_mouse(fb, false, at)
	await fb._live_view.selection_ready
	_check(fb.selected_item == "tower", "Clicking an item selects it (got %s)" % fb.selected_item)

	# A UI image can be named without replacing the last good world.
	fb.selected_item = ""
	BoxIO.write_regular_bytes(fb.overlay.upper, "ui/logo.png", _make_tiny_png(Color.TEAL))
	w.following = true
	await _edit(fb, proj, 28, "", "")
	_check(w.active_mode == "3d" and "logo.png" in w.current_label, "A UI image leaves the world on screen")

	# Scripts can add a batch, then move just one item without editing the scene.
	var builder := """extends RefCounted
static func build(world):
	for x in [-9, %d]:
		var mesh := MeshInstance3D.new()
		mesh.name = "East" if x > 0 else "West"
		mesh.mesh = BoxMesh.new()
		mesh.position = Vector3(x, 1, 3)
		world.add_child(mesh)
"""
	# A temporary screenshot script may quit on a timer during the flight.
	BoxIO.write_regular_text(fb.overlay.upper, "scenes/main.gd", """extends Node3D
func _ready():
	load("res://town.gd").build(self)
	OS.delay_msec(600) # a big world takes a while to build
	await get_tree().create_timer(0.2).timeout
	get_tree().quit()
""")
	await _edit(fb, proj, 29, "town.gd", builder % 6)
	await _wait_watch_idle(fb)
	_check(w.last_good_view.target_items.size() == 2 and fb._live_view.is_running(), "The live view frames the batch without advancing the exit timer")
	await _edit(fb, proj, 30, "town.gd", builder % 12)
	await _wait_watch_idle(fb)
	_check(w.current_label == "Editing · East" and _look(fb).distance_to(Vector3(12, 1, 3)) < 0.1 and w._flight_textures.size() >= 4, "RefCounted builder flies to the moved item and names it")
	await _edit(fb, proj, 30, "town.gd", (builder % 12).replace("extends RefCounted", "extends RefCounted\n# new paint"))
	await _wait_watch_idle(fb)
	_check(w._flight_textures.size() >= 4 and _look(fb).distance_to(Vector3(1.5, 1, 3)) < 0.1 and w.current_label == "Editing · Town", "An edit that moves nothing still frames what the script built (got %s at %s)" % [w.current_label, _look(fb)])

	# Unnamed nodes get other numbers on every load.
	var unnamed := builder.replace("\t\tmesh.name = \"East\" if x > 0 else \"West\"\n", "")
	await _edit(fb, proj, 30, "town.gd", unnamed % 12)
	await _wait_watch_idle(fb)
	await _edit(fb, proj, 30, "town.gd", (unnamed % 12).replace("[-9, 12]", "[4, -9, 12]"))
	await _wait_watch_idle(fb)
	_check(w.last_good_view.target_items.size() == 1 and _look(fb).distance_to(Vector3(4, 1, 3)) < 0.1 and w.current_label == "Editing · Town", "Only the new unnamed item is framed, without its generated name (got %s at %s, %s)" % [w.current_label, _look(fb), w.last_good_view.target_items])
	var still := _look(fb)
	await _edit(fb, proj, 30, "score_keeper.gd", "extends RefCounted\nvar total := 0\n")
	await _wait_watch_idle(fb)
	_check(_look(fb).distance_to(still) < 0.1 and w._flight_textures.size() == 1, "A script that shows nothing leaves the camera still")

	# Reading about one item glides there in the running world; a change always goes first.
	var read_tower := [{"name": "run", "arguments": {"argv": ["grep", "Tower", "scenes/main.tscn"]}}]
	var loads := int(fb._live_view.load_gen())
	await _edit(fb, proj, 30, "", "", read_tower)
	await _wait_watch_idle(fb)
	_check(w.current_label == "Looking at Tower" and _look(fb).distance_to(Vector3(-7, 2, -5)) < 0.1 and w.active_mode == "3d" and fb._live_view.load_gen() == loads, "Reading about the tower glides to it (got %s at %s)" % [w.current_label, _look(fb)])
	var held = w.current_texture
	await _edit(fb, proj, 30, "", "", [{"name": "run", "arguments": {"argv": ["grep", "Ground", "scenes/main.tscn"]}}])
	_check(not w.is_render_busy() and w.current_texture == held and w.current_label == "Looking at Tower", "Reading about ground too wide to frame changes nothing (got %s)" % w.current_label)
	w.set_panel_visible(false)
	await _edit(fb, proj, 30, "town.gd", unnamed % 14)
	w.set_panel_visible(true)
	await _wait_watch_idle(fb)
	_check(w.last_good_view.items.any(func(it): return it.pos == [14.0, 1.0, 3.0]), "Edits made while the panel was hidden are in the world when it returns")
	await _edit(fb, proj, 30, "town.gd", unnamed % 10)
	await _edit(fb, proj, 30, "", "", read_tower)
	await _wait_watch_idle(fb)
	_check(w.latest_focus.action == "Editing" and _look(fb).distance_to(Vector3(10, 1, 3)) < 0.1, "Reading does not replace a change that is still loading (got %s)" % _look(fb))
	held = w.current_texture
	await _edit(fb, proj, 31, "rules.gd", "extends RefCounted\nconst SCORE = 10\n")
	_check(w.active_mode == "3d" and w.current_texture == held and w.current_label == "Rules", "Rules only change the caption")
	fb._view_rect.grab_focus()
	var key := InputEventKey.new()
	key.keycode = KEY_W
	key.pressed = true
	fb._on_view_click(key)
	_check(not w.following and fb._follow_btn.visible, "A movement key takes control immediately")
	key.pressed = false
	fb._on_view_click(key)

func test_end_to_end_watch_board(host: Node, tmp: String) -> void:
	var proj := tmp.path_join("e2e_watch_proj")
	var studio = await _open_board(proj)
	var fb = studio.free_board
	_check(fb != null and fb._watch != null and fb._watch.enabled, "FreeBoard opens with Watch enabled by default")
	_check(fb._watch_btn != null and fb._watch_btn.text == "Watch: On", "Watch switch visible and On by default")
	_check(fb._follow_btn != null and not fb._follow_btn.visible, "Follow button hidden while actively following")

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
			# Write binary fixtures directly. A Python tool call opens a second display.
			BoxIO.write_regular_bytes(fb.overlay.upper, ".build/concept.png", _make_tiny_png(Color.ORANGE))
			return {
				"provider": "mock", "raw_items": [], "messages": ["Sketching concept picture."],
				"tool_calls": [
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
			# Step 4 (add Market through a scene edit)
			return {
				"provider": "mock", "raw_items": [], "messages": ["Adding Market to the east plaza."],
				"tool_calls": [
					{"id": "c4a", "name": "write_file", "arguments": {"path": "scenes/main.tscn", "content": main_tscn_v2}}
				]
			}
		if n == 5:
			await _wait_watch_idle(fb)
			var ids: Array = fb._watch.last_good_view.get("items", []).map(func(it): return str(it.get("id", "")))
			step_state.saw_world2_market = ("market" in ids and fb._watch.current_texture != null)
			_check(fb._watch.current_label == "Editing · Market" and fb._watch._flight_frames_meta[-1].highlight_rect.size() == 4, "Market added only to the main scene is labelled and highlighted (got %s)" % fb._watch.current_label)
			var market_look: Array = fb._watch.last_good_view.camera.look
			_check(Vector3(market_look[0], market_look[1], market_look[2]).distance_to(Vector3(8, 1.5, 5)) < 1.0, "Camera goes to the new Market (got %s)" % str(market_look))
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
			step_state.saw_story = (fb._watch.active_mode == "3d" and not fb._text_preview_box.visible and fb._watch.current_label == "Story")
			BoxIO.write_regular_bytes(fb.overlay.upper, "items/sound/chime.wav", _make_tiny_wav())
			return {
				"provider": "mock", "raw_items": [], "messages": ["Composing harbor chime."],
				"tool_calls": [{"id": "c7", "name": "run", "arguments": {"argv": ["stat", "items/sound/chime.wav"]}}]
			}
		if n == 8:
			step_state.saw_audio = (fb._watch.active_mode == "3d" and not fb._audio_preview_box.visible and "chime.wav" in fb._watch.current_label)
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
	_check(step_state.saw_story, "Step 6: story caption keeps the world visible")
	_check(step_state.saw_audio, "Step 7: sound caption keeps the world visible")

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

	await _check_focus_on_changed_items(fb, proj, main_tscn_v2)
	await _check_view_controls(fb, proj, main_tscn_v2)

	# Panel hidden skips Watch renders.
	var skip_before := int(fb._watch.stats.renders_skipped)
	fb._watch.set_panel_visible(false)
	await fb._watch.on_step({"step": 99, "tool_calls": [], "project_dir": proj, "overlay": fb.overlay})
	_check(int(fb._watch.stats.renders_skipped) == skip_before + 1 and not fb._watch.is_render_busy(), "Hidden panel skips Watch rendering")
	fb._watch.set_panel_visible(true)

	# Switching Watch off disables renders, updates switch label, and restores original layout.
	_check(fb._view_card.size_flags_stretch_ratio > 2.0 and fb._right_card.custom_minimum_size.x < 220, "Watch On gives world view most of the window and narrows side panels")
	fb._toggle_watch()
	_check(not fb._watch.enabled and fb._watch_btn.text == "Watch: Off", "Watch switch turns Watch mode off")
	_check(fb._view_card.size_flags_stretch_ratio == 1.0 and fb._right_card.custom_minimum_size.x == 270 and fb._left_card.custom_minimum_size.x == 220, "Switching Watch off restores original board layout")
	var skip_off := int(fb._watch.stats.renders_skipped)
	await fb._watch.on_step({"step": 100, "tool_calls": [], "project_dir": proj, "overlay": fb.overlay})
	_check(int(fb._watch.stats.renders_skipped) == skip_off + 1 and not fb._watch.is_render_busy(), "Switched-off Watch performs zero renders")

	var work_root: String = fb._watch._work_root
	await _close_board(studio)
	_check(work_root.begins_with(proj) and not DirAccess.dir_exists_absolute(work_root), "Closing FreeBoard cleans up the snapshots kept beside the project")
