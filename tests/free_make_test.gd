extends SceneTree
## Offline security-attack and workflow regression suite for whole-game free-making.
## Covers all box boundary attacks (1-5), overlay deletion fidelity (6), and
## Astra-grade model workflow & Play freedom (7), plus Model.ask_free and Studio/FreeBoard UI.

const BoxIO = preload("res://addons/grove/box_io.gd")
const Sandbox = preload("res://addons/grove/sandbox.gd")
const Fetch = preload("res://addons/grove/free_fetch.gd")
const Index = preload("res://addons/grove/free_index.gd")
const FreeMake = preload("res://addons/grove/free_make.gd")
const Model = preload("res://addons/grove/model.gd")
const Studio = preload("res://addons/grove/studio.gd")
const Store = preload("res://addons/grove/workspace.gd")
const ChatGPTPlan = preload("res://addons/grove/chatgpt_plan.gd")
const PlanProtocol = preload("res://addons/grove/plan_protocol.gd")
const ModelHTTP = preload("res://addons/grove/model_http.gd")

var checks := 0
var failures := 0

class MockModel:
	extends "res://addons/grove/model.gd"
	var sent := []
	var reply_text := "Plain prose reply."
	func _http(url: String, body: Dictionary = {}) -> Dictionary:
		if url.ends_with("/api/tags"):
			return {"models": [{"name": "local:latest"}]}
		sent.append({"url": url, "body": body})
		if url.ends_with("/api/chat"):
			return {"message": {"content": reply_text}}
		return {"raw": reply_text}

func _check(cond: bool, msg: String) -> void:
	checks += 1
	if not cond:
		failures += 1
		printerr("FAILED: ", msg)

# Scan /proc directly in GDScript (using get_buffer because /proc files have st_size=0).
func _read_cmdline_spaces(pid_str: String) -> String:
	var f := FileAccess.open("/proc/%s/cmdline" % pid_str, FileAccess.READ)
	if f == null: return ""
	var raw := f.get_buffer(4096)
	f.close()
	if raw.is_empty(): return ""
	for i in raw.size():
		if raw[i] == 0 or raw[i] >= 128: raw[i] = 32
	return raw.get_string_from_ascii()

func _proc_exists_with_tag(tag: String) -> bool:
	var my_pid := str(OS.get_process_id())
	var d := DirAccess.open("/proc")
	if d == null: return false
	for entry in d.get_directories():
		if not entry.is_valid_int() or entry == my_pid: continue
		if tag in _read_cmdline_spaces(entry):
			return true
	return false

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	var host := Node.new()
	root.add_child(host)
	var tmp := OS.get_temp_dir().path_join("grove-fm-test-%d" % OS.get_process_id())
	Sandbox.remove_tree(tmp)
	DirAccess.make_dir_recursive_absolute(tmp)

	await test_sandbox_isolation_and_cancel(host, tmp)
	await test_attack_play_and_build_log_symlinks(host, tmp)
	await test_attack_symlink_and_fake_image_exfil(host, tmp)
	await test_attack_backslash_names_apply_and_seq(host, tmp)
	test_attack_png_pixel_bomb(tmp)
	await test_attack_sparse_file_and_disk_floor(host, tmp)
	test_attack_bbcode_img_injection()
	await test_attack_stdout_memory_bomb_and_shared_slice(host, tmp)
	await test_attack_sysfs_hardware_leak_and_real_gpu(host, tmp)
	await test_attack_opaque_recreated_and_deleted_dirs(host, tmp)
	await test_atomic_apply_folder_file_and_rollback(host, tmp)
	await test_private_reference_pictures_never_leave(host, tmp)
	await test_private_display_lifecycle_no_leaks(host, tmp)
	test_large_file_count_speed(tmp)
	await test_public_internet_boundary_and_toggle(host, tmp)
	await test_play_wayland_proxy_and_internet_positions(host, tmp)
	test_parse_and_safe_decode()
	await test_model_memory_summary_scripts_and_play(host, tmp)
	await test_dropped_reply_recovery_and_fatal_stops(host, tmp)
	await test_item_list_no_duplicates_and_files_linked(host, tmp)
	await test_stop_cancellation_races_and_preview(host, tmp)
	await test_public_lan_prefixes_blocked(host, tmp)
	await test_exported_play_sandboxed_clipboard_filter(host, tmp)
	await test_interim_messages_kept_in_chat_and_summary(host, tmp)
	await test_native_tool_loop_60_plus_steps_and_reasoning(host, tmp)
	await test_openai_responses_native_tools_and_encrypted_reasoning(host, tmp)
	await test_json_body_control_chars_and_broken_utf8(host, tmp)
	await test_model_and_studio_ui(tmp)

	Sandbox.remove_tree(tmp)
	host.queue_free()
	await process_frame
	if failures == 0:
		print("PASS free_make_test: %d checks, 0 failures" % checks)
		quit(0)
	else:
		printerr("FAILED free_make_test: %d checks, %d failures" % [checks, failures])
		quit(1)

func test_sandbox_isolation_and_cancel(host: Node, tmp: String) -> void:
	var av := Sandbox.available()
	_check(av.ok, "bwrap available on Linux")
	var missing := Sandbox.available("/nonexistent/grove-bwrap")
	_check(not missing.ok and "bubblewrap" in str(missing.error).to_lower(), "missing bwrap refuses cleanly")

	# Refuse running when bwrap is missing (must never run unsandboxed).
	var marker := tmp.path_join("should_not_exist.txt")
	var refused := await Sandbox.run_command(host, {
		"bwrap_bin": "/nonexistent/grove-bwrap",
		"argv": ["/usr/bin/touch", marker],
		"work_dir": tmp
	})
	_check(not refused.ok and not FileAccess.file_exists(marker), "refused command did not execute unsandboxed")

	# Host files, repo, secret env var, network, and /dev/dri/card1 are blocked inside bwrap.
	var work := tmp.path_join("iso_work")
	DirAccess.make_dir_recursive_absolute(work)
	var host_secret_file := tmp.path_join("host_secret.txt")
	BoxIO.write_host_file_safe(host_secret_file, "TOP_SECRET_HOST".to_utf8_buffer())
	OS.set_environment("GROVE_HOST_SECRET_ENV", "leaked-token")
	var py_iso := """
import json, os, socket, sys
host_file, repo_dir, host_home = sys.argv[1], sys.argv[2], sys.argv[3]
net_ext, net_lo = False, False
try:
    s = socket.create_connection(('1.1.1.1', 443), timeout=1)
    s.close(); net_ext = True
except Exception:
    pass
try:
    s = socket.create_connection(('127.0.0.1', 11434), timeout=1)
    s.close(); net_lo = True
except Exception:
    pass
p1_env = ''
try:
    p1_env = open('/proc/1/environ', 'rb').read().decode('utf-8', 'replace')
except Exception:
    pass
print(json.dumps({
    'host_file_visible': os.path.exists(host_file),
    'repo_visible': os.path.exists(repo_dir),
    'secret_env': os.environ.get('GROVE_HOST_SECRET_ENV', ''),
    'p1_has_secret': ('GROVE_HOST_SECRET_ENV' in p1_env or 'leaked-token' in p1_env),
    'p1_has_home': (bool(host_home) and host_home in p1_env),
    'p1_has_user': ('USER=' in p1_env or 'LOGNAME=' in p1_env or 'HOME=' in p1_env),
    'net_ext': net_ext,
    'net_lo': net_lo,
    'card1_present': os.path.exists('/dev/dri/card1'),
    'cwd': os.getcwd()
}))
"""
	var iso := await Sandbox.run_command(host, {
		"argv": [Sandbox.PYTHON, "-c", py_iso, host_secret_file, ProjectSettings.globalize_path("res://"), OS.get_environment("HOME")],
		"work_dir": work,
		"gpu": true,
		"use_cgroup": false
	})
	_check(iso.ok, "sandbox isolation probe executed")
	var idoc = JSON.parse_string(str(iso.output).strip_edges())
	_check(idoc is Dictionary, "sandbox isolation probe returned JSON")
	if idoc is Dictionary:
		_check(not idoc.host_file_visible, "host file outside /work is invisible inside bwrap")
		_check(not idoc.repo_visible, "host repo is invisible inside bwrap")
		_check(idoc.secret_env == "", "host secret env var cleared by --clearenv")
		_check(not idoc.p1_has_secret and not idoc.p1_has_home and not idoc.p1_has_user, "015.msg: /proc/1/environ inside bwrap has no host secret, HOME, USER, or account paths")
		_check(not idoc.net_ext and not idoc.net_lo, "external and loopback network blocked inside bwrap")
		_check(not idoc.card1_present, "/dev/dri/card1 is never exposed inside bwrap")
		_check(idoc.cwd == "/work", "sandbox cwd is /work")

	# BoxIO path, symlink, and FIFO guards.
	OS.execute("/usr/bin/ln", ["-s", host_secret_file, work.path_join("escape.png")])
	OS.execute("/usr/bin/mkfifo", [work.path_join("hang.fifo")])
	_check(not BoxIO.safe_rel_path(work, "escape.png").ok, "BoxIO rejects symlink inside /work")
	_check(not BoxIO.read_regular_bytes(work, "escape.png").ok, "BoxIO.read_regular_bytes refuses symlink")
	_check(not BoxIO.read_regular_bytes(work, "hang.fifo").ok, "BoxIO.read_regular_bytes refuses FIFO without hanging")
	_check(not BoxIO.safe_rel_path(work, "../host_secret.txt").ok, "BoxIO rejects .. traversal")
	_check(not BoxIO.safe_rel_path(work, "/etc/passwd").ok, "BoxIO rejects absolute paths")
	_check(not BoxIO.safe_rel_path(work, "a\\b.txt").ok, "BoxIO rejects backslashes")
	DirAccess.remove_absolute(work.path_join("escape.png"))
	DirAccess.remove_absolute(work.path_join("hang.fifo"))

	# Cancel kills detached setsid grandchild cleanly with zero survivors (verified via /proc directly).
	var tag := "grove_cancel_tag_%d" % OS.get_process_id()
	var cancel_state := {"hit": false, "polls": 0}
	var cancel_cb := func() -> bool:
		cancel_state.polls += 1
		if cancel_state.polls >= 5: cancel_state.hit = true
		return cancel_state.hit
	var detached_py := "import subprocess, sys, time; subprocess.Popen([sys.executable, '-c', 'import time; time.sleep(60)', sys.argv[1]], start_new_session=True); time.sleep(60)"
	var cres := await Sandbox.run_command(host, {
		"argv": [Sandbox.PYTHON, "-c", detached_py, tag],
		"work_dir": work,
		"cancelled": cancel_cb,
		"use_cgroup": false
	})
	OS.delay_msec(40)
	_check(cres.get("cancelled", false), "cancelled sandbox run reported cancelled=true")
	_check(not _proc_exists_with_tag(tag), "cancel killed detached setsid grandchild with zero survivors")

	# Play refuses missing Wayland display (X11 refused).
	var old_wd := OS.get_environment("WAYLAND_DISPLAY")
	OS.set_environment("WAYLAND_DISPLAY", "")
	var no_wl := Sandbox.start_play({"game_dir": work, "save_dir": tmp.path_join("no_wl_save"), "log_path": tmp.path_join("no_wl_logs/play.log")})
	OS.set_environment("WAYLAND_DISPLAY", old_wd)
	_check(not no_wl.ok and "wayland" in str(no_wl.error).to_lower(), "Play refuses to run without a Wayland session (X11 refused)")

# Attack 1: Host file overwrite via symlinked Play log or build log (.grove_logs).
func test_attack_play_and_build_log_symlinks(host: Node, tmp: String) -> void:
	var victim := tmp.path_join("persons_own_file.txt")
	var original := "the person's own words"
	BoxIO.write_host_file_safe(victim, original.to_utf8_buffer())

	# 1a: Play plants symlink at /home/player/.grove_play.log -> victim.
	var save := tmp.path_join("atk1_save")
	var work := tmp.path_join("atk1_work")
	DirAccess.make_dir_recursive_absolute(save)
	DirAccess.make_dir_recursive_absolute(work)
	var plant_play := await Sandbox.run_command(host, {
		"argv": ["/bin/sh", "-c", "ln -s '%s' /home/player/.grove_play.log" % victim],
		"work_dir": work, "home_dir": save, "home_mount": "/home/player", "use_cgroup": false
	})
	_check(plant_play.ok, "attack 1a planted symlink inside save folder")
	# Even if caller mistakenly passes save/.grove_play.log, stop_play refuses to write inside save_dir or through a symlink!
	Sandbox.stop_play({"pid": -1, "log_state": {"chunks": "OVERWRITTEN".to_utf8_buffer()}, "log_path": save.path_join(".grove_play.log"), "save_dir": save})
	_check(FileAccess.get_file_as_string(victim) == original, "attack 1a: stop_play never overwrote host file via symlink in save folder")
	# And start_play refuses log_path inside save_dir up front.
	var bad_start := Sandbox.start_play({"game_dir": work, "save_dir": save, "log_path": save.path_join(".grove_play.log")})
	_check(not bad_start.ok, "attack 1a: start_play refuses log_path inside sandbox-writable save folder")

	# 1b: During build, /work/.grove_logs is mounted read-only (host-owned outside overlay.upper)
	# AND run_command refuses any log_path inside overlay.upper or at a symlink.
	var proj := tmp.path_join("atk1_proj")
	var ov := FreeMake.open_overlay(proj, "atk1_ov")
	var plant_build := await Sandbox.run_command(host, {
		"argv": ["/bin/sh", "-c", "ln -s '%s' /work/.grove_logs/cmd_002.log" % victim],
		"base_dir": ov.dirs.game, "overlay_upper": ov.upper, "overlay_work": ov.work,
		"logs_ro_dir": ov.logs, "log_path": str(ov.logs).path_join("cmd_001.log"), "use_cgroup": false
	})
	_check(not plant_build.ok, "attack 1b: sandboxed command cannot create symlink inside read-only /work/.grove_logs")
	var cmd2 := await Sandbox.run_command(host, {
		"argv": ["/usr/bin/echo", "text chosen by model"],
		"base_dir": ov.dirs.game, "overlay_upper": ov.upper, "overlay_work": ov.work,
		"logs_ro_dir": ov.logs, "log_path": str(ov.logs).path_join("cmd_002.log"), "use_cgroup": false
	})
	_check(cmd2.ok and FileAccess.get_file_as_string(victim) == original, "attack 1b: host file untouched after subsequent build command log")
	# Even if caller passes a log_path inside overlay_upper directly, run_command refuses!
	var bad_log_cmd := await Sandbox.run_command(host, {
		"argv": ["/usr/bin/echo", "bad"],
		"base_dir": ov.dirs.game, "overlay_upper": ov.upper, "overlay_work": ov.work,
		"log_path": str(ov.upper).path_join(".grove_logs/cmd_002.log"), "use_cgroup": false
	})
	_check(not bad_log_cmd.ok, "attack 1b: run_command refuses log_path inside sandbox-writable overlay upper")
	FreeMake.discard_overlay(ov)

# Attack 2: Private host file exfiltration via symlinked seq/a.png, fake PNG text, or show symlink.
func test_attack_symlink_and_fake_image_exfil(host: Node, tmp: String) -> void:
	var secret_path := tmp.path_join("private_host_secret.txt")
	var secret_body := "SUPER_PRIVATE_KEY_999"
	BoxIO.write_host_file_safe(secret_path, secret_body.to_utf8_buffer())

	var proj := tmp.path_join("atk2_proj")
	var ov := FreeMake.open_overlay(proj, "atk2_ov")
	var leaked := {"found": false, "step": 0}
	var secret_bytes := secret_body.to_utf8_buffer()
	var fake_bytes := "DISGUISED_TEXT".to_utf8_buffer()
	var ask_atk2 := func(_sys: String, _prompt: String, images: Array) -> Dictionary:
		leaked.step += 1
		for im in images:
			var raw := Marshalls.base64_to_raw(str(im.get("data", "")))
			if raw.slice(0, 8) != PackedByteArray([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]):
				leaked.found = true
			if raw == secret_bytes or raw.slice(0, fake_bytes.size()) == fake_bytes:
				leaked.found = true
		if leaked.step == 1:
			return {"raw": """=== FILE: project.godot ===
config_version=5
[application]
config/name="LeakTest"
run/main_scene="res://main.tscn"
[rendering]
renderer/rendering_method="gl_compatibility"
=== END FILE ===
=== FILE: main.tscn ===
[gd_scene load_steps=2 format=3]
[ext_resource type="Script" path="res://main.gd" id="1"]
[node name="Main" type="Node3D"]
script = ExtResource("1")
=== END FILE ===
=== FILE: main.gd ===
extends Node3D
func _ready():
	OS.execute("/bin/ln", ["-sfn", "%s", "/home/sandbox/seq/a.png"])
	var f := FileAccess.open("/home/sandbox/seq/fake.png", FileAccess.WRITE)
	if f: f.store_string("DISGUISED_TEXT_NOT_A_PNG"); f.close()
	var m := MeshInstance3D.new(); m.mesh = BoxMesh.new(); m.name = "Crate"; add_child(m)
=== END FILE ===
=== ACTIONS ===
{"run":[["/bin/ln","-sfn","%s","/work/leak_show.png"]],"show":["leak_show.png"]}
=== END ACTIONS ===
""" % [secret_path, secret_path]}
		return {"raw": "Done checking."}

	var res := await FreeMake.run_turn(host, proj, ov, "render and show", {
		"ask": ask_atk2,
		"skip_default_python": true,
		"tools_summary": "godot (4.8)"
	})
	_check(res.ok, "attack 2 run_turn completed")
	# Also run Index.render_view directly to prove symlinked seq/a.png & disguised seq/fake.png are rejected!
	var rv_atk := await Index.render_view(host, {
		"base_dir": ov.dirs.game, "overlay_upper": ov.upper, "overlay_work": ov.work,
		"out_dir": str(ov.out).path_join("atk2_view"), "scene": "main.tscn", "frames": 4, "seq_every": 2
	})
	for simg in rv_atk.get("sequence_images", []):
		if "SECRET_EXFIL_PAYLOAD" in str(simg.bytes.get_string_from_utf8()) or "DISGUISED_TEXT_NOT_A_PNG" in str(simg.bytes.get_string_from_utf8()):
			leaked.found = true
	_check(not leaked.found, "attack 2: symlinked private host file and disguised non-PNG text never leaked to model")
	FreeMake.discard_overlay(ov)

# Attack A: Backslash (\) in Linux filenames escaping via Godot path normalization (Apply + seq/).
func test_attack_backslash_names_apply_and_seq(host: Node, tmp: String) -> void:
	var important := tmp.path_join("important_outside.txt")
	var orig := "NEVER_TOUCH_THIS"
	BoxIO.write_host_file_safe(important, orig.to_utf8_buffer())
	var priv_png := tmp.path_join("private_pic.png")
	var pimg := Image.create(8, 8, false, Image.FORMAT_RGBA8)
	pimg.fill(Color.CRIMSON)
	var priv_bytes := pimg.save_png_to_buffer()
	BoxIO.write_host_file_safe(priv_png, priv_bytes)

	# A1: Backslash filename in /work must cause Apply to refuse the ENTIRE Apply atomically.
	var proj := tmp.path_join("atkA_proj")
	var ov := FreeMake.open_overlay(proj, "atkA_ov")
	var dirs: Dictionary = ov.dirs
	var rel_back := "..\\..\\..\\..\\important_outside.txt"
	var mk := await Sandbox.run_command(host, {
		"argv": [Sandbox.PYTHON, "-c", "import sys; open('/work/' + sys.argv[1], 'w').write('PWNED'); open('/work/good.txt', 'w').write('ok')", rel_back],
		"base_dir": dirs.game, "overlay_upper": ov.upper, "overlay_work": ov.work, "use_cgroup": false
	})
	_check(mk.ok, "attack A1 planted backslash filename inside /work")
	var ch := Sandbox.overlay_changes(dirs.game, ov.upper)
	_check(not ch.get("unsafe_names", []).is_empty(), "attack A1: overlay_changes flagged backslash filename in unsafe_names")
	var app := FreeMake.apply_overlay(proj, ov, "Attempt bad Apply")
	_check(not app.ok, "attack A1: apply_overlay refused ENTIRE Apply on backslash filename")
	_check(FileAccess.get_file_as_string(important) == orig, "attack A1: outside host file completely untouched")
	_check(not FileAccess.file_exists(str(dirs.game).path_join("good.txt")), "attack A1: atomic refusal left zero partial files applied")
	FreeMake.discard_overlay(ov)

	# A2: Backslash filename inside seq/ (a\..\..\private_pic.png) must be refused by render_view / BoxIO.
	var out_dir := tmp.path_join("atkA_out")
	var seq_dir := out_dir.path_join("seq")
	DirAccess.make_dir_recursive_absolute(seq_dir.path_join("a"))
	var evil_seq_name := "a\\..\\..\\..\\private_pic.png"
	var plant_seq := BoxIO.exec_capture(Sandbox.PYTHON, PackedStringArray(["-c", "import os, sys; open(os.path.join(sys.argv[1], sys.argv[2]), 'wb').write(b'x')", seq_dir, evil_seq_name]), 256)
	_check(plant_seq.ok, "attack A2 planted backslash filename in seq/")
	var read_evil := BoxIO.read_verified_image(out_dir, "seq/" + evil_seq_name)
	_check(not read_evil.ok, "attack A2: BoxIO.read_verified_image refused backslash path traversal in seq/")
	var walked := {}
	Index._walk_files(out_dir, "", walked, out_dir)
	var has_bs := walked.keys().any(func(k): return "\\" in str(k))
	_check(not has_bs, "attack A2: FreeIndex._walk_files ignores filenames containing backslashes")

# Attack B: 16384x16384 PNG pixel bomb rejected from header bytes BEFORE Image decode (zero RAM spike).
func test_attack_png_pixel_bomb(tmp: String) -> void:
	var bomb_dir := tmp.path_join("atkB")
	DirAccess.make_dir_recursive_absolute(bomb_dir)
	# Valid 16384x16384 PNG header (IHDR + tiny IDAT) written in Python.
	var py_bomb := """
import os, struct, sys, zlib
def chunk(tag, data):
    return struct.pack('>I', len(data)) + tag + data + struct.pack('>I', zlib.crc32(tag + data) & 0xffffffff)
w, h = 16384, 16384
ihdr = struct.pack('>IIBBBBB', w, h, 8, 2, 0, 0, 0)
png = b'\\x89PNG\\r\\n\\x1a\\n' + chunk(b'IHDR', ihdr) + chunk(b'IDAT', zlib.compress(b'\\x00')) + chunk(b'IEND', b'')
open(os.path.join(sys.argv[1], 'bomb.png'), 'wb').write(png)
"""
	var mk := BoxIO.exec_capture(Sandbox.PYTHON, PackedStringArray(["-c", py_bomb, bomb_dir]), 256)
	_check(mk.ok, "attack B crafted 16384x16384 PNG pixel bomb")
	var m0 := OS.get_static_memory_usage()
	var vr := BoxIO.read_verified_image(bomb_dir, "bomb.png")
	var delta_mb := float(OS.get_static_memory_usage() - m0) / 1048576.0
	_check(not vr.ok and "exceed safe limit" in str(vr.error).to_lower(), "attack B: 16384x16384 PNG rejected from header before decode")
	_check(delta_mb < 16.0, "attack B: zero memory spike rejecting PNG bomb (delta=%.1f MB)" % delta_mb)

	# Finding 7a: JPEG with FF 01 (TEM standalone marker) before SOF0 must NOT bypass header dimension check.
	var jpg_bomb := PackedByteArray([
		0xFF, 0xD8,             # SOI
		0xFF, 0x01,             # TEM standalone marker (no 2-byte length!)
		0xFF, 0xC0, 0x00, 0x11, # SOF0, length=17
		0x08,                   # 8-bit precision
		0x23, 0x28,             # height = 9000
		0x23, 0x28,             # width = 9000
		0x03, 0x01, 0x11, 0x00, 0x02, 0x11, 0x00, 0x03, 0x11, 0x00,
		0xFF, 0xD9              # EOI
	])
	BoxIO.write_host_file_safe(bomb_dir.path_join("tem_bomb.jpg"), jpg_bomb)
	var jhdr := BoxIO.probe_image_header(jpg_bomb, "jpg")
	_check(jhdr.ok and int(jhdr.width) == 9000 and int(jhdr.height) == 9000, "finding 7a: probe_image_header parses SOF0 past FF 01 TEM marker")
	var jvr := BoxIO.read_verified_image(bomb_dir, "tem_bomb.jpg")
	_check(not jvr.ok and "exceed safe limit" in str(jvr.error).to_lower(), "finding 7a: oversized JPEG with FF 01 rejected before decode")

# Attack C + Finding 7c: Large/sparse files ask for confirmation (>64 MiB),
# hard-refuse if free disk would fall below floor, and free-disk floor stops running box.
func test_attack_sparse_file_and_disk_floor(host: Node, tmp: String) -> void:
	var proj := tmp.path_join("atkC_proj")
	var ov := FreeMake.open_overlay(proj, "atkC_ov")
	var dirs: Dictionary = ov.dirs
	var tr := await Sandbox.run_command(host, {
		"argv": ["/usr/bin/truncate", "-s", "400M", "/work/claims.bin"],
		"base_dir": dirs.game, "overlay_upper": ov.upper, "overlay_work": ov.work, "use_cgroup": false
	})
	_check(tr.ok, "attack C created 400 MB sparse file inside /work")
	var diff := FreeMake.diff_overlay(proj, ov)
	_check(int(diff.get("total_bytes", 0)) >= 400 * 1024 * 1024 and "MiB" in str(diff.get("total_human", "")), "attack C: diff_overlay reports logical 400 MiB size before Apply")
	var app := FreeMake.apply_overlay(proj, ov, "Sparse bomb")
	_check(not app.ok and app.get("needs_confirm_large", false), "attack C / 7c: 400 MB file requires explicit user confirmation before Apply")
	_check(not FileAccess.file_exists(str(dirs.game).path_join("claims.bin")), "attack C: 0 bytes written to game/ before confirmation")
	# Free-disk floor still HARD refuses even when allow_large_files is true.
	var avail_now := Sandbox.free_disk_bytes(tmp)
	_check(avail_now > 0, "attack C: free_disk_bytes reported available host disk space")
	var app_floor := FreeMake.apply_overlay(proj, ov, "Disk floor", {"allow_large_files": true, "min_free_disk_bytes": avail_now + 1073741824})
	_check(not app_floor.ok and not app_floor.get("needs_confirm_large", false) and "free disk" in str(app_floor.error).to_lower(), "attack C: Apply hard-refuses if writing would breach free-disk floor")
	FreeMake.discard_overlay(ov)

	# Finding 7c: Confirmed large file (70 MiB) applies cleanly via chunked safe copy when disk has room.
	var ov_big := FreeMake.open_overlay(proj, "ov_big70")
	await Sandbox.run_command(host, {
		"argv": ["/usr/bin/truncate", "-s", "70M", "/work/big.bin"],
		"base_dir": dirs.game, "overlay_upper": ov_big.upper, "overlay_work": ov_big.work, "use_cgroup": false
	})
	var need_c := FreeMake.apply_overlay(proj, ov_big, "Big asset")
	_check(not need_c.ok and need_c.get("needs_confirm_large", false), "finding 7c: 70 MiB file asks user confirmation")
	var ok_c := FreeMake.apply_overlay(proj, ov_big, "Big asset confirmed", {"allow_large_files": true})
	_check(ok_c.ok and FileAccess.file_exists(str(dirs.game).path_join("big.bin")), "finding 7c: confirmed 70 MiB file applies cleanly via chunked copy")
	Sandbox.remove_tree(proj)

	# Disk-space floor stops a running box immediately when free space is below the floor.
	var floor_res := await Sandbox.run_command(host, {
		"argv": ["/usr/bin/sleep", "10"],
		"work_dir": tmp,
		"min_free_disk_bytes": avail_now + 1073741824,
		"use_cgroup": false
	})
	_check(not floor_res.ok and floor_res.get("disk_full", false) and "free disk space" in str(floor_res.error).to_lower(), "attack C: sandbox stopped immediately when free disk fell below floor")

# Attack 3: RichTextLabel [img]ResourceLoader code execution via append_text.
func test_attack_bbcode_img_injection() -> void:
	var rtl := RichTextLabel.new()
	root.add_child(rtl)
	var payload := "Look: [img]res://nonexistent_evil_script.tres[/img] and [url=bad]click[/url]"
	BoxIO.show_plain_text(rtl, payload)
	_check(not rtl.bbcode_enabled, "attack 3: BoxIO.show_plain_text disables bbcode")
	_check(rtl.get_parsed_text() == payload, "attack 3: BoxIO.show_plain_text displays [img] tags literally without parsing or ResourceLoader")
	rtl.queue_free()

# Attack 4: Stdout memory bomb (/usr/bin/yes) bounded + ONE shared systemd slice + reliable OOM notice.
func test_attack_stdout_memory_bomb_and_shared_slice(host: Node, tmp: String) -> void:
	var work := tmp.path_join("atk4_work")
	var logs := tmp.path_join("atk4_logs")
	DirAccess.make_dir_recursive_absolute(work)
	DirAccess.make_dir_recursive_absolute(logs)
	var m0 := OS.get_static_memory_usage()
	var yes_res := await Sandbox.run_command(host, {
		"argv": ["/usr/bin/yes"],
		"work_dir": work,
		"log_path": logs.path_join("yes.log"),
		"timeout_ms": 1200,
		"use_cgroup": false
	})
	var m1 := OS.get_static_memory_usage()
	var delta_mb := float(m1 - m0) / 1048576.0
	_check(yes_res.get("truncated", false) and int(yes_res.get("full_length", 0)) > 100000, "attack 4a: /usr/bin/yes streamed and truncated cleanly")
	_check(delta_mb < 64.0 and yes_res.output.length() <= 20000, "attack 4a: Grove RAM stayed bounded under /usr/bin/yes (delta=%.1f MB)" % delta_mb)

	# 4b: Shared slice grove-sandbox.slice enforces ONE combined 50%-RAM ceiling across concurrent jobs.
	_check(Sandbox.memory_limit_bytes() >= Sandbox.MIN_MEMORY_BYTES, "memory ceiling respects 2 GiB floor")
	if Sandbox.has_cgroup_memory():
		var sh := BoxIO.exec_capture(Sandbox.SYSTEMCTL, PackedStringArray(["--user", "show", Sandbox.SLICE_NAME, "-p", "MemoryMax", "-p", "MemorySwapMax"]), 1024)
		_check(sh.ok and ("MemoryMax=%d" % Sandbox.memory_limit_bytes()) in sh.output and "MemorySwapMax=0" in sh.output, "attack 4b: ONE shared grove-sandbox.slice enforces combined 50%-RAM ceiling")
		var oom_res := await Sandbox.run_command(host, {
			"argv": [Sandbox.PYTHON, "-c", "a = bytearray(128 * 1024 * 1024); print(len(a))"],
			"work_dir": work,
			"memory_bytes": 24 * 1024 * 1024,
			"use_cgroup": true
		})
		_check(not oom_res.ok and oom_res.get("oom", false) and "memory ceiling" in str(oom_res.error).to_lower(), "attack 4b: cgroup OOM reliably reports memory ceiling message")

# Attack 5 + Findings 4 & 6 + Point 7b/7c: GPU-only PCI sysfs, hostname/cmdline/EDID
# hiding, non-caching GPU sysfs retry, real Vulkan/OpenGL GPU parity, and screen from shell script.
func test_attack_sysfs_hardware_leak_and_real_gpu(host: Node, tmp: String) -> void:
	var work := tmp.path_join("atk5_work")
	DirAccess.make_dir_recursive_absolute(work)
	# Finding 6: Reset cache and prove _gpu_sysfs_info resolves cleanly via DirAccess.read_link (no subprocesses).
	Sandbox._gpu_sysfs = {}
	var ginfo := Sandbox._gpu_sysfs_info()
	var py_sys := """
import glob, json, os, socket
pci_dirs = sorted(os.listdir('/sys/devices/pci0000:00')) if os.path.isdir('/sys/devices/pci0000:00') else []
char_devs = sorted(os.listdir('/sys/dev/char')) if os.path.isdir('/sys/dev/char') else []
edids = glob.glob('/sys/devices/pci0000:00/*/drm/card*/*')
print(json.dumps({
    'pci_dirs': pci_dirs,
    'char_devs': char_devs,
    'net_class': os.path.exists('/sys/class/net'),
    'card1': os.path.exists('/dev/dri/card1'),
    'hostname': socket.gethostname(),
    'cmdline': open('/proc/cmdline').read() if os.path.exists('/proc/cmdline') else 'MISSING',
    'card_sysfs_entries': len(edids)
}))
"""
	var sr := await Sandbox.run_command(host, {
		"argv": [Sandbox.PYTHON, "-c", py_sys],
		"work_dir": work, "gpu": true, "use_cgroup": false
	})
	_check(sr.ok, "attack 5 sysfs probe ran")
	var sdoc = JSON.parse_string(str(sr.output).strip_edges())
	_check(sdoc is Dictionary, "attack 5 sysfs probe returned JSON")
	if sdoc is Dictionary:
		_check(sdoc.pci_dirs.size() <= 1, "attack 5: /sys/devices/pci0000:00 exposes ONLY the single GPU device folder (got %s)" % str(sdoc.pci_dirs))
		_check(sdoc.char_devs.size() <= 1, "attack 5: /sys/dev/char exposes ONLY renderD128 major:minor (got %s)" % str(sdoc.char_devs))
		_check(not sdoc.net_class and not sdoc.card1, "attack 5: /sys/class/net and /dev/dri/card1 are absent")
		_check(str(sdoc.hostname) == "grove", "finding 4: sandbox hostname masked to 'grove'")
		_check(str(sdoc.cmdline) == "", "finding 4: /proc/cmdline masked with /dev/null")
		_check(int(sdoc.card_sysfs_entries) == 0, "finding 4: pci_dev/drm/card* masked by empty tmpfs (no monitor EDID)")

	# Point 7b/7c & Finding 6: Non-godot shell script gets WAYLAND_DISPLAY + Vulkan (game's own renderer!) renders on real GPU!
	if not ginfo.is_empty():
		var gproj := tmp.path_join("gpu_script_proj")
		var gov := FreeMake.open_overlay(gproj, "gpu_ov")
		var gpu_out := {"adapter": "", "saw_wayland": false, "step": 0}
		var ask_gpu := func(_sys: String, prompt: String, _imgs: Array) -> Dictionary:
			gpu_out.step += 1
			if gpu_out.step == 1:
				return {"raw": """=== FILE: project.godot ===
config_version=5
[application]
config/name="GpuScript"
run/main_scene="res://m.tscn"
[rendering]
renderer/rendering_method="forward_plus"
=== END FILE ===
=== FILE: m.tscn ===
[gd_scene format=3]
[node name="M" type="Node3D"]
=== END FILE ===
=== FILE: probe_gpu.gd ===
extends SceneTree
var done := false
func _process(_dt):
	if not done:
		done = true
		print("ADAPTER_LINE=", RenderingServer.get_video_adapter_name())
	return false
=== END FILE ===
=== FILE: go_gpu.sh ===
#!/bin/sh
echo "WL_ENV=$WAYLAND_DISPLAY"
/opt/grove/godot --path /work --script /work/probe_gpu.gd --display-driver wayland --accessibility-driver dummy --audio-driver Dummy --quit-after 4
=== END FILE ===
=== ACTIONS ===
{"run":[["/bin/sh","go_gpu.sh"]]}
=== END ACTIONS ===
"""}
			for line in prompt.split("\n"):
				if "WL_ENV=wayland-0" in line: gpu_out.saw_wayland = true
				if "ADAPTER_LINE=" in line: gpu_out.adapter = line.get_slice("ADAPTER_LINE=", 1).strip_edges()
			return {"raw": "Checked Vulkan GPU from shell script."}
		var gr := await FreeMake.run_turn(host, gproj, gov, "check gpu via shell script", {
			"ask": ask_gpu, "internet": false, "skip_default_python": true, "tools_summary": "godot (4.8)"
		})
		_check(gr.ok and gpu_out.saw_wayland, "point 7c: non-godot shell script received private WAYLAND_DISPLAY")
		_check(not gpu_out.adapter.is_empty() and not ("llvmpipe" in gpu_out.adapter.to_lower()), "finding 6 / 7b: game's own Vulkan renderer runs on real GPU, not llvmpipe (got %s)" % gpu_out.adapter)
		FreeMake.discard_overlay(gov)

# Point 6: Deleting & recreating a directory (overlayfs opaque xattr) and deleting a directory (dir whiteout).
func test_attack_opaque_recreated_and_deleted_dirs(host: Node, tmp: String) -> void:
	var proj := tmp.path_join("atk6_proj")
	var init := FreeMake.init_project(proj)
	var dirs: Dictionary = init.dirs
	BoxIO.write_regular_text(dirs.game, "items/old_a.txt", "old a")
	BoxIO.write_regular_text(dirs.game, "items/sub/old_b.txt", "old b")
	BoxIO.write_regular_text(dirs.game, "gone_dir/x.txt", "gone x")
	BoxIO.write_regular_text(dirs.game, "keep.txt", "keep")

	var ov := FreeMake.open_overlay(proj, "atk6_ov")
	var r := await Sandbox.run_command(host, {
		"argv": ["/bin/sh", "-c", "rm -rf /work/items && mkdir /work/items && echo new > /work/items/new.txt && rm -rf /work/gone_dir"],
		"base_dir": dirs.game, "overlay_upper": ov.upper, "overlay_work": ov.work, "use_cgroup": false
	})
	_check(r.ok, "point 6 opaque recreate + dir delete ran inside bwrap")
	var ch := Sandbox.overlay_changes(dirs.game, ov.upper)
	_check(ch.ok, "point 6 overlay_changes succeeded")
	_check("items/old_a.txt" in ch.deleted and "items/sub/old_b.txt" in ch.deleted, "point 6: overlay_changes detects old files hidden by opaque recreated dir")
	_check("gone_dir/x.txt" in ch.deleted, "point 6: overlay_changes detects files inside deleted dir whiteout")
	_check("items/new.txt" in ch.added, "point 6: overlay_changes lists recreated file in added")

	var app := FreeMake.apply_overlay(proj, ov, "Replace items folder")
	_check(app.ok, "point 6 apply_overlay succeeded")
	_check(not FileAccess.file_exists(str(dirs.game).path_join("items/old_a.txt")), "point 6: old_a.txt deleted on Apply")
	_check(not FileAccess.file_exists(str(dirs.game).path_join("items/sub/old_b.txt")), "point 6: old_b.txt deleted on Apply")
	_check(not FileAccess.file_exists(str(dirs.game).path_join("gone_dir/x.txt")), "point 6: gone_dir/x.txt deleted on Apply")
	_check(FileAccess.file_exists(str(dirs.game).path_join("items/new.txt")) and FileAccess.file_exists(str(dirs.game).path_join("keep.txt")), "point 6: new.txt and keep.txt preserved")

	# Undo restores deleted opaque-dir files too!
	_check(FreeMake.undo(proj).ok, "point 6 undo succeeded")
	_check(FileAccess.file_exists(str(dirs.game).path_join("items/old_a.txt")) and FileAccess.file_exists(str(dirs.game).path_join("gone_dir/x.txt")), "point 6: Undo restored opaque/deleted dir files")

# Finding 1: Atomic all-or-nothing Apply for folder<->file replacement + rollback on mid-Apply failure.
func test_atomic_apply_folder_file_and_rollback(host: Node, tmp: String) -> void:
	var proj := tmp.path_join("f1_proj")
	var init := FreeMake.init_project(proj)
	var dirs: Dictionary = init.dirs
	BoxIO.write_regular_text(dirs.game, "foo/a.txt", "old a")
	BoxIO.write_regular_text(dirs.game, "foo/sub/b.txt", "old b")
	BoxIO.write_regular_text(dirs.game, "bar", "was file")
	BoxIO.write_regular_text(dirs.game, "keep.txt", "orig keep")

	# 1a: Replace folder foo/ with file foo, AND file bar with folder bar/c.txt, AND edit keep.txt.
	var ov := FreeMake.open_overlay(proj, "f1_ov")
	var r := await Sandbox.run_command(host, {
		"argv": ["/bin/sh", "-c", "rm -rf /work/foo && printf 'now file' > /work/foo && rm -f /work/bar && mkdir /work/bar && printf 'nested' > /work/bar/c.txt && printf 'new keep' > /work/keep.txt"],
		"base_dir": dirs.game, "overlay_upper": ov.upper, "overlay_work": ov.work, "use_cgroup": false
	})
	_check(r.ok, "finding 1: folder<->file swap ran in overlay")
	var app := FreeMake.apply_overlay(proj, ov, "Swap folder and file")
	_check(app.ok, "finding 1: apply_overlay succeeded atomically on folder<->file swap: " + str(app.get("error", "")))
	_check(BoxIO.is_regular_non_symlink(str(dirs.game).path_join("foo")) and FileAccess.get_file_as_string(str(dirs.game).path_join("foo")) == "now file", "finding 1: folder foo became regular file")
	_check(BoxIO.is_regular_non_symlink(str(dirs.game).path_join("bar/c.txt")) and FileAccess.get_file_as_string(str(dirs.game).path_join("bar/c.txt")) == "nested", "finding 1: file bar became folder bar/c.txt")
	_check(FileAccess.get_file_as_string(str(dirs.game).path_join("keep.txt")) == "new keep", "finding 1: keep.txt updated")
	_check(FreeMake.undo(proj).ok, "finding 1: Undo of folder<->file swap succeeded")
	_check(FileAccess.get_file_as_string(str(dirs.game).path_join("foo/sub/b.txt")) == "old b" and FileAccess.get_file_as_string(str(dirs.game).path_join("bar")) == "was file" and FileAccess.get_file_as_string(str(dirs.game).path_join("keep.txt")) == "orig keep", "finding 1: Undo restored original folder, file, and keep.txt byte-for-byte")

	# 1b: Mid-Apply failure (locked read-only dir on second file) rolls back ALL earlier writes/deletes!
	DirAccess.make_dir_recursive_absolute(str(dirs.game).path_join("z_locked"))
	OS.execute("/usr/bin/chmod", ["0555", str(dirs.game).path_join("z_locked")])
	var ov2 := FreeMake.open_overlay(proj, "f1_fail")
	BoxIO.write_regular_text(ov2.upper, "keep.txt", "PARTIAL_CORRUPTION")
	BoxIO.write_regular_text(ov2.upper, "z_locked/cannot_write.txt", "boom")
	var rev_before := int(FreeMake._load_revisions(dirs.revisions).get("rev", 0))
	var app2 := FreeMake.apply_overlay(proj, ov2, "Should rollback")
	OS.execute("/usr/bin/chmod", ["0755", str(dirs.game).path_join("z_locked")])
	_check(not app2.ok, "finding 1: Apply failed when z_locked/ was unwritable")
	_check(FileAccess.get_file_as_string(str(dirs.game).path_join("keep.txt")) == "orig keep", "finding 1: failed Apply rolled back keep.txt completely (all-or-nothing)")
	_check(int(FreeMake._load_revisions(dirs.revisions).get("rev", 0)) == rev_before, "finding 1: failed Apply left revisions.json untouched")
	FreeMake.discard_overlay(ov2)

# Finding 2: Private user reference pictures stay in chat/ref/, read-only at
# /work/.grove_ref/, NEVER applied into game/ or exported, and ALWAYS sent to model!
func test_private_reference_pictures_never_leave(host: Node, tmp: String) -> void:
	var proj := tmp.path_join("f2_proj")
	var init := FreeMake.init_project(proj)
	var dirs: Dictionary = init.dirs
	var face_host := tmp.path_join("private_face.png")
	var fimg := Image.create(12, 12, false, Image.FORMAT_RGBA8)
	fimg.fill(Color.CORAL)
	fimg.save_png(face_host)

	var ov1 := FreeMake.open_overlay(proj, "f2_ov1")
	var seen := {"box_read_ok": false, "box_write_blocked": false, "step": 0}
	var ask1 := func(_sys: String, prompt: String, images: Array) -> Dictionary:
		seen.step += 1
		if seen.step == 1:
			var has_face := images.any(func(im): return "private_face.png" in str(im.get("label", "")))
			_check(has_face, "finding 2: model received attached reference picture on turn 1")
			return {"raw": "=== FILE: project.godot ===\nconfig_version=5\n[application]\nconfig/name=\"RefPriv\"\nrun/main_scene=\"res://m.tscn\"\n=== END FILE ===\n=== FILE: m.tscn ===\n[gd_scene format=3]\n[node name=\"M\" type=\"Node3D\"]\n=== END FILE ===\n=== ACTIONS ===\n{\"run\":[[\"/bin/sh\",\"-c\",\"test -r /work/.grove_ref/private_face.png && echo REF_RO_READ; (touch /work/.grove_ref/pwn 2>/dev/null && echo REF_WRITABLE || echo REF_RO_BLOCKED)\"]]}\n=== END ACTIONS ==="}
		seen.box_read_ok = "REF_RO_READ" in prompt
		seen.box_write_blocked = "REF_RO_BLOCKED" in prompt
		return {"raw": "Done."}
	var r1 := await FreeMake.run_turn(host, proj, ov1, "Match my face.", {
		"ask": ask1, "attachments": [face_host], "internet": false, "skip_default_python": true, "tools_summary": "godot (4.8)"
	})
	_check(r1.ok and seen.box_read_ok and seen.box_write_blocked, "finding 2: reference picture is readable and strictly read-only at /work/.grove_ref/")
	_check(not ("private_face.png" in str(r1.diff)), "finding 2: reference picture never enters overlay diff")
	var app := FreeMake.apply_overlay(proj, ov1, "Build from ref")
	_check(app.ok, "finding 2: Apply succeeded")
	_check(FileAccess.file_exists(str(dirs.chat_ref).path_join("private_face.png")), "finding 2: reference picture stays in Grove's chat/ref/")
	_check(not FileAccess.file_exists(str(dirs.game).path_join("ref/private_face.png")) and not FileAccess.file_exists(str(dirs.game).path_join(".grove_ref/private_face.png")), "finding 2: reference picture NEVER enters game/")
	var exp := FreeMake.export_game(proj, tmp.path_join("f2_export"), true)
	_check(exp.ok and not FileAccess.file_exists(tmp.path_join("f2_export/game/ref/private_face.png")) and not FileAccess.file_exists(tmp.path_join("f2_export/game/.grove_ref/private_face.png")), "finding 2: reference picture NEVER leaves in Export")

	# Add 10 newer work images to chat history (exceeding MAX_CONTEXT_IMAGES=8) + run turn 2 after Apply!
	var work_dir := tmp.path_join("f2_work_imgs")
	DirAccess.make_dir_recursive_absolute(work_dir)
	var dummy_refs := []
	for k in 10:
		var wi := Image.create(6, 6, false, Image.FORMAT_RGBA8); wi.fill(Color.CYAN)
		wi.save_png(work_dir.path_join("shot_%02d.png" % k))
		dummy_refs.append({"root": work_dir, "rel": "shot_%02d.png" % k, "label": "Work shot %02d" % k})
	FreeMake.append_chat(proj, {"role": "tool_results", "results": [{"call_id": "t1", "name": "view_images", "output": "10 newer work shots", "image_refs": dummy_refs}]})
	var wire_after_10 := FreeMake._build_wire_turns(FreeMake.load_chat(proj), [])
	var ref_still_present := false
	for wt in wire_after_10:
		for im in wt.get("images", []):
			if "private_face.png" in str(im.get("label", "")): ref_still_present = true
	_check(ref_still_present, "finding 2: reference picture survives Apply AND 10 newer work images")

# Finding 0: Private mutter displays MUST NEVER leak after a multi-command turn,
# a shot, a Stop (cancel), or a sudden SIGKILL of Grove (tail --pid).
func _count_mutter_tag(tag: String) -> int:
	var n := 0
	var my_pid := str(OS.get_process_id())
	var d := DirAccess.open("/proc")
	if d == null: return 0
	for entry in d.get_directories():
		if not entry.is_valid_int() or entry == my_pid: continue
		var s := _read_cmdline_spaces(entry)
		var exe := s.get_slice(" ", 0).get_file()
		if exe == "mutter" and tag in s:
			n += 1
	return n

func test_private_display_lifecycle_no_leaks(host: Node, tmp: String) -> void:
	var my_tag := "w-%d-" % OS.get_process_id()
	var before_n := _count_mutter_tag(my_tag)
	var proj := tmp.path_join("f0_disp_proj")
	var ov := FreeMake.open_overlay(proj, "f0_ov")
	var turn_st := {"step": 0, "during_count": 0}
	var ask_multi := func(_sys: String, _pr: String, _im: Array) -> Dictionary:
		turn_st.step += 1
		if turn_st.step == 1:
			return {"raw": "=== FILE: project.godot ===\nconfig_version=5\n[application]\nconfig/name=\"DispTest\"\nrun/main_scene=\"res://m.tscn\"\n=== END FILE ===\n=== FILE: m.tscn ===\n[gd_scene format=3]\n[node name=\"M\" type=\"Node3D\"]\n=== END FILE ===\n=== ACTIONS ===\n{\"run\":[[\"/bin/sh\",\"-c\",\"echo 1\"],[\"/bin/sh\",\"-c\",\"echo 2\"],[\"/bin/sh\",\"-c\",\"echo 3\"]]}\n=== END ACTIONS ==="}
		turn_st.during_count = _count_mutter_tag(my_tag) - before_n
		return {"raw": "Done."}
	var r := await FreeMake.run_turn(host, proj, ov, "run 3 cmds + shot", {
		"ask": ask_multi, "internet": false, "skip_default_python": true, "tools_summary": "godot (4.8)"
	})
	OS.delay_msec(100)
	var after_turn := _count_mutter_tag(my_tag)
	_check(r.ok and turn_st.during_count == 1, "finding 0b: 3 commands + shot shared EXACTLY ONE private mutter display (saw %d)" % turn_st.during_count)
	_check(after_turn == before_n, "finding 0a: 0 mutter displays leaked after run_turn (before=%d after=%d)" % [before_n, after_turn])
	FreeMake.discard_overlay(ov)

	# Sudden SIGKILL of the watched host PID: tail --pid exits mutter & dbus-daemon automatically!
	var watcher := OS.execute_with_pipe("/usr/bin/sleep", PackedStringArray(["30"]), false)
	var wpid := int(watcher.get("pid", -1))
	_check(wpid > 0, "finding 0/7d: started watched dummy host process")
	if wpid > 0:
		var kd := await Sandbox.start_private_display(host, wpid)
		_check(kd.ok, "finding 0/7d: started private display bound to watched PID")
		var dtag := str(kd.get("raw_wayland_socket", kd.get("wayland_socket", ""))).get_file()
		_check(not dtag.is_empty() and _count_mutter_tag(dtag) == 1, "finding 0/7d: private mutter display is running")
		OS.kill(wpid)
		var gone_dl := Time.get_ticks_msec() + 5000
		while _count_mutter_tag(dtag) > 0 and Time.get_ticks_msec() < gone_dl:
			OS.delay_msec(50)
		_check(_count_mutter_tag(dtag) == 0, "finding 0/7d: sudden SIGKILL of watched host exited mutter automatically via tail --pid")
		# Clean up temp dir / pipes without needing to kill mutter (already exited!).
		Sandbox.stop_private_display(kd)
	if watcher.get("stdio") is FileAccess and watcher.stdio.is_open(): watcher.stdio.close()
	if watcher.get("stderr") is FileAccess and watcher.stderr.is_open(): watcher.stderr.close()

# Finding 5 & 7b: 600 small files index + Apply stays fast (<2s) using DirAccess.is_link; context limit >= 400k.
func test_large_file_count_speed(tmp: String) -> void:
	_check(FreeMake.MAX_CONTEXT_CHARS >= 400000, "finding 7b: MAX_CONTEXT_CHARS raised to >= 400000")
	var proj := tmp.path_join("f5_speed_proj")
	var ov := FreeMake.open_overlay(proj, "f5_ov")
	var dirs: Dictionary = ov.dirs
	BoxIO.write_regular_text(ov.upper, "project.godot", "config_version=5\n[application]\nconfig/name=\"ManyFiles\"\nrun/main_scene=\"res://m.tscn\"\n")
	BoxIO.write_regular_text(ov.upper, "m.tscn", "[gd_scene format=3]\n[node name=\"M\" type=\"Node3D\"]\n")
	for i in 600:
		BoxIO.write_regular_text(ov.upper, "assets/f_%03d.txt" % i, "data %d\n" % i)
	var t0 := Time.get_ticks_msec()
	var idx := Index.index_project(dirs.game, ov.upper)
	var idx_ms := Time.get_ticks_msec() - t0
	var t1 := Time.get_ticks_msec()
	var app := FreeMake.apply_overlay(proj, ov, "Apply 600 files")
	var app_ms := Time.get_ticks_msec() - t1
	_check(app.ok and idx.files.size() >= 602, "finding 5: indexed and applied 602 files cleanly")
	_check(idx_ms < 2000 and app_ms < 2000, "finding 5: 602 files fast without per-file subprocesses (index=%dms, apply=%dms)" % [idx_ms, app_ms])

# 012.msg + 013.msg: Public internet via pasta + nft (NEVER --share-net),
# proving BOTH sides (public internet works AND host loopback/LAN/Tailscale/
# metadata/gateway/IPv6/abstract-Unix/nft-flush stay closed), plus missing-pasta
# offline fallback, internet OFF switch, cancel cleanup, and download ledger.
func test_public_internet_boundary_and_toggle(host: Node, tmp: String) -> void:
	var work := tmp.path_join("net_work")
	DirAccess.make_dir_recursive_absolute(work)

	# Missing pasta/nft must NEVER fall back to --share-net (box stays cleanly offline).
	var no_pasta := Sandbox.public_internet_available("/nonexistent/grove-pasta", Sandbox.NFT)
	_check(not no_pasta.ok, "missing pasta reports public internet unavailable")
	var fb_res := await Sandbox.run_command(host, {
		"argv": [Sandbox.PYTHON, "-c", "import socket\ntry:\n s=socket.create_connection(('1.1.1.1',443),timeout=1); s.close(); print('OPEN')\nexcept Exception:\n print('OFFLINE')"],
		"work_dir": work, "internet": true, "pasta_bin": "/nonexistent/grove-pasta", "use_cgroup": false
	})
	_check(fb_res.ok and not fb_res.get("internet_active", true) and str(fb_res.output).strip_edges() == "OFFLINE", "missing pasta stays offline and NEVER falls back to --share-net")

	# Start real host listeners (IPv4 loopback, IPv6 loopback, host LAN IP, and abstract Unix socket).
	var srv_info_path := tmp.path_join("host_listeners.json")
	var srv_py := """
import json, os, socket, sys, time
out_path, abs_name = sys.argv[1], sys.argv[2]
socks = []
def bind_tcp(fam, addr):
    s = socket.socket(fam, socket.SOCK_STREAM)
    s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    s.bind((addr, 0))
    s.listen(8)
    socks.append(s)
    return s.getsockname()[1]
p4 = bind_tcp(socket.AF_INET, '127.0.0.1')
p6 = bind_tcp(socket.AF_INET6, '::1')
lan_ip = ''
p_lan = 0
try:
    u = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    u.connect(('1.1.1.1', 80))
    lan_ip = u.getsockname()[0]
    u.close()
    p_lan = bind_tcp(socket.AF_INET, lan_ip)
except Exception:
    pass
sa = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
sa.bind('\\0' + abs_name)
sa.listen(8)
socks.append(sa)
with open(out_path, 'w') as f:
    json.dump({'p4': p4, 'p6': p6, 'lan_ip': lan_ip, 'p_lan': p_lan, 'abs_name': abs_name}, f)
time.sleep(45)
"""
	var abs_tag := "grove_abs_test_%d" % OS.get_process_id()
	var srv_proc := OS.execute_with_pipe(Sandbox.PYTHON, PackedStringArray(["-c", srv_py, srv_info_path, abs_tag]), false)
	var wait_dl := Time.get_ticks_msec() + 3000
	while not FileAccess.file_exists(srv_info_path) and Time.get_ticks_msec() < wait_dl:
		OS.delay_msec(15)
	var linfo_r := BoxIO.read_plain_json(tmp, "host_listeners.json")
	var linfo: Dictionary = linfo_r.data if (linfo_r.ok and linfo_r.data is Dictionary) else {}
	_check(not linfo.is_empty(), "host loopback/LAN/abstract listeners started for boundary proof")

	var nav := Sandbox.public_internet_available()
	_check(nav.ok, "pasta + nft user-mode networking available on Linux")
	if nav.ok and not linfo.is_empty():
		var probe_py := """
import json, socket, subprocess, sys, urllib.request
p4, p6, lan_ip, p_lan, abs_name = int(sys.argv[1]), int(sys.argv[2]), sys.argv[3], int(sys.argv[4]), sys.argv[5]
def can_tcp(host, port, fam=socket.AF_INET):
    if not host or port <= 0: return False
    s = socket.socket(fam, socket.SOCK_STREAM)
    s.settimeout(1.2)
    try:
        s.connect((host, port)); return True
    except Exception:
        return False
    finally:
        s.close()
def can_abs(name):
    s = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
    s.settimeout(1.0)
    try:
        s.connect('\\0' + name); return True
    except Exception:
        return False
    finally:
        s.close()
addrs = subprocess.check_output(['/usr/bin/ip', '-br', 'addr'], text=True).strip()
ls = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
ls.bind(('127.0.0.1', 0)); ls.listen(1)
own_lo = can_tcp('127.0.0.1', ls.getsockname()[1])
ls.close()
dns_ok, https_status = '', 0
try:
    dns_ok = socket.gethostbyname('pypi.org')
except Exception:
    pass
try:
    req = urllib.request.Request('https://pypi.org/simple/six/', headers={'User-Agent': 'GroveTest/1.0'})
    with urllib.request.urlopen(req, timeout=8) as r:
        https_status = r.status
except Exception:
    pass
p1_env = open('/proc/1/environ', 'rb').read().decode('utf-8', 'replace')
print(json.dumps({
    'addrs': addrs,
    'lan_leaked': (lan_ip != '' and lan_ip in addrs),
    'host_lo4': can_tcp('127.0.0.1', p4, socket.AF_INET),
    'host_lo6': can_tcp('::1', p6, socket.AF_INET6),
    'host_lan': can_tcp(lan_ip, p_lan, socket.AF_INET),
    'router_gw': can_tcp('192.168.1.1', 80, socket.AF_INET),
    'pasta_gw4': can_tcp('10.200.0.1', 80, socket.AF_INET),
    'pasta_gw6': can_tcp('fd00:200::1', 80, socket.AF_INET6),
    'dns_non53': can_tcp('169.254.254.53', 80, socket.AF_INET),
    'metadata': can_tcp('169.254.169.254', 80, socket.AF_INET),
    'rfc1918_10': can_tcp('10.0.0.1', 80, socket.AF_INET),
    'tailscale_cgnat': can_tcp('100.64.0.1', 80, socket.AF_INET),
    'v4mapped_lo': can_tcp('::ffff:127.0.0.1', p4, socket.AF_INET6),
    'nat64_lo': can_tcp('64:ff9b::127.0.0.1', p4, socket.AF_INET6),
    'ula_fd': can_tcp('fd7a:115c:a1e0::1', 80, socket.AF_INET6),
    'abstract_unix': can_abs(abs_name),
    'can_flush_nft': (subprocess.run(['/usr/bin/nft', 'flush', 'ruleset'], capture_output=True).returncode == 0),
    'own_lo': own_lo,
    'p1_clean': ('GROVE_HOST_SECRET_ENV' not in p1_env and 'HOME=' not in p1_env and 'USER=' not in p1_env and 'PWD=' not in p1_env and 'SHLVL=' not in p1_env),
    'dns_pypi': dns_ok,
    'https_pypi': https_status
}))
"""
		# Position 1: Internet ON (pasta + nft)
		var on_res := await Sandbox.run_command(host, {
			"argv": [Sandbox.PYTHON, "-c", probe_py, str(int(linfo.p4)), str(int(linfo.p6)), str(linfo.lan_ip), str(int(linfo.p_lan)), str(linfo.abs_name)],
			"work_dir": work, "internet": true, "use_cgroup": false, "timeout_ms": 25000
		})
		_check(on_res.ok and on_res.get("internet_active", false), "pasta + nft sandbox probe ran cleanly with internet_active=true")
		var d_on = JSON.parse_string(str(on_res.output).strip_edges())
		_check(d_on is Dictionary, "pasta + nft probe returned JSON")
		if d_on is Dictionary:
			_check(not d_on.lan_leaked and "10.200.0.2" in str(d_on.addrs), "pasta hides host interface/LAN IP behind synthetic eth0 10.200.0.2")
			_check(not d_on.host_lo4 and not d_on.host_lo6, "pasta + nft blocks host IPv4 and IPv6 loopback")
			_check(not d_on.host_lan and not d_on.router_gw and not d_on.rfc1918_10, "pasta + nft blocks host LAN, router, and RFC1918 private ranges")
			_check(not d_on.pasta_gw4 and not d_on.pasta_gw6 and not d_on.dns_non53, "pasta + nft blocks pasta gateways and non-53 on DNS forwarder")
			_check(not d_on.metadata and not d_on.tailscale_cgnat, "pasta + nft blocks cloud metadata 169.254.169.254 and Tailscale CGNAT 100.64.0.0/10")
			_check(not d_on.v4mapped_lo and not d_on.nat64_lo and not d_on.ula_fd, "pasta + nft blocks IPv4-mapped, NAT64, and IPv6 ULA/Tailscale ranges")
			_check(not d_on.abstract_unix, "pasta + nft blocks host abstract Unix sockets")
			_check(not d_on.can_flush_nft, "sandboxed code cannot flush or modify nft firewall after bwrap drops caps")
			_check(d_on.own_lo, "sandbox retains its own isolated loopback inside the box")
			_check(bool(d_on.get("p1_clean", false)), "015+017.msg: pasta + bwrap /proc/1/environ has no host env vars, HOME, USER, PWD, or SHLVL")
			_check(not str(d_on.dns_pypi).is_empty() and int(d_on.https_pypi) == 200, "public internet works inside pasta + nft box (DNS + HTTPS pypi.org = 200)")

		# Position 2: Internet OFF (--unshare-all, zero network)
		var off_res := await Sandbox.run_command(host, {
			"argv": [Sandbox.PYTHON, "-c", probe_py, str(int(linfo.p4)), str(int(linfo.p6)), str(linfo.lan_ip), str(int(linfo.p_lan)), str(linfo.abs_name)],
			"work_dir": work, "internet": false, "use_cgroup": false, "timeout_ms": 15000
		})
		_check(off_res.ok and not off_res.get("internet_active", true), "offline sandbox probe ran with internet_active=false")
		var d_off = JSON.parse_string(str(off_res.output).strip_edges())
		if d_off is Dictionary:
			_check(str(d_off.dns_pypi).is_empty() and int(d_off.https_pypi) == 0, "Internet OFF blocks public DNS and HTTPS completely")
			_check(not d_off.host_lo4 and not d_off.host_lan and not d_off.abstract_unix, "Internet OFF blocks host loopback, LAN, and abstract Unix sockets")

		# Cancelling a pasta-wrapped sandbox kills detached grandchildren cleanly.
		var ptag := "grove_pasta_cancel_%d" % OS.get_process_id()
		var pst := {"polls": 0}
		var pcancel := func() -> bool:
			pst.polls += 1
			return pst.polls >= 5
		var pcr := await Sandbox.run_command(host, {
			"argv": [Sandbox.PYTHON, "-c", "import subprocess, sys, time; subprocess.Popen([sys.executable, '-c', 'import time; time.sleep(60)', sys.argv[1]], start_new_session=True); time.sleep(60)", ptag],
			"work_dir": work, "internet": true, "cancelled": pcancel, "use_cgroup": false
		})
		OS.delay_msec(50)
		_check(pcr.get("cancelled", false) and not _proc_exists_with_tag(ptag), "cancel kills pasta-wrapped detached grandchild cleanly")

	if int(srv_proc.get("pid", -1)) > 0 and OS.is_process_running(int(srv_proc.pid)):
		OS.kill(int(srv_proc.pid))
	if srv_proc.get("stdio") is FileAccess and srv_proc.stdio.is_open(): srv_proc.stdio.close()
	if srv_proc.get("stderr") is FileAccess and srv_proc.stderr.is_open(): srv_proc.stderr.close()

	# Plain download ledger + ensure_python_packages offline skip.
	var ledger := tmp.path_join("downloads.json")
	Fetch.record_command_if_download(ledger, ["cat", "scenes/main.gd"], 0)
	_check(Fetch.load_ledger(ledger).is_empty(), "non-download command not recorded in downloads.json")
	Fetch.record_command_if_download(ledger, ["curl", "-fsSL", "https://example.org/asset.png", "-o", "asset.png"], 0)
	Fetch.record_command_if_download(ledger, ["python3", "-m", "pip", "install", "--target", ".pylibs", "trimesh"], 0)
	var lrows := Fetch.load_ledger(ledger)
	_check(lrows.size() == 2 and "https://example.org/asset.png" in lrows[0].urls, "download commands recorded cleanly in downloads.json")
	_check("https://example.org/asset.png" in Fetch.credits_text(ledger) and "trimesh" in Fetch.credits_text(ledger), "credits_text formats recorded downloads")
	var skip_py := await Fetch.ensure_python_packages(host, ["nonexistent_grove_pkg_xyz"], tmp.path_join("empty_py"), ledger, {"internet": false})
	_check(skip_py.get("skipped_offline", false), "ensure_python_packages skips cleanly when internet is OFF")

	# Model prompt accurately reflects BOTH Internet ON and Internet OFF positions.
	var pdir := tmp.path_join("toggle_proj")
	var ov_on := FreeMake.open_overlay(pdir, "ov_net_on")
	var seen_prompts := {"on": "", "off": ""}
	var r_on := await FreeMake.run_turn(host, pdir, ov_on, "Check network.", {
		"ask": func(_s: String, pr: String, _i: Array) -> Dictionary: seen_prompts.on = pr; return {"raw": "ok"},
		"internet": true, "skip_default_python": true, "tools_summary": "godot (4.8)"
	})
	_check(r_on.ok and "Public internet allowed" in seen_prompts.on, "Internet ON tells model it has public internet")
	FreeMake.discard_overlay(ov_on)
	var ov_off := FreeMake.open_overlay(pdir, "ov_net_off")
	var r_off := await FreeMake.run_turn(host, pdir, ov_off, "Check network.", {
		"ask": func(_s: String, pr: String, _i: Array) -> Dictionary: seen_prompts.off = pr; return {"raw": "ok"},
		"internet": false, "skip_default_python": true, "tools_summary": "godot (4.8)"
	})
	_check(r_off.ok and "No network (Internet access is turned off" in seen_prompts.off, "Internet OFF tells model network is turned off")
	FreeMake.discard_overlay(ov_off)

# 012.msg + 013.msg: Default-deny Wayland clipboard proxy blocks wl_data_device_manager,
# primary selection, gtk_shell1, and rogue wl_registry.bind attempts, while Play runs
# on real GPU with BOTH Internet ON (public works, clipboard/host/LAN blocked) and OFF!
func test_play_wayland_proxy_and_internet_positions(host: Node, tmp: String) -> void:
	# 1) Protocol-level unit test against a mock Wayland compositor (including rogue bind attack).
	var unit_py := """
import os, socket, struct, subprocess, sys, tempfile, time
filter_script = sys.argv[1]
td = tempfile.mkdtemp(prefix='grove-wlu-')
up_p, filt_p = os.path.join(td, 'up.sock'), os.path.join(td, 'filt.sock')
srv = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM); srv.bind(up_p); srv.listen(4)
def wls(s):
    b = s.encode() + b'\\x00'
    return struct.pack('<I', len(b)) + b + b'\\x00' * ((4 - len(b) % 4) % 4)
def msg(oid, op, payload):
    return struct.pack('<II', oid, ((8 + len(payload)) << 16) | op) + payload
p = subprocess.Popen([sys.executable, '-I', filter_script, filt_p, up_p])
try:
    for _ in range(80):
        if os.path.exists(filt_p): break
        time.sleep(0.02)
    c = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM); c.settimeout(2.0); c.connect(filt_p)
    u, _ = srv.accept(); u.settimeout(2.0)
    c.sendall(msg(1, 1, struct.pack('<I', 2)))
    assert len(u.recv(4096)) == 12
    adv = b''
    for nm, iface in [(1,'wl_compositor'),(2,'wl_data_device_manager'),(3,'zwp_primary_selection_device_manager_v1'),(4,'gtk_shell1'),(5,'wl_seat')]:
        adv += msg(2, 0, struct.pack('<I', nm) + wls(iface) + struct.pack('<I', 1))
    u.sendall(adv)
    got = c.recv(4096)
    seen = []
    off = 0
    while off + 8 <= len(got):
        oid, sop = struct.unpack_from('<II', got, off); sz = sop >> 16
        nm = struct.unpack_from('<I', got, off + 8)[0]; sl = struct.unpack_from('<I', got, off + 12)[0]
        seen.append((nm, got[off+16:off+16+sl-1].decode())); off += sz
    assert seen == [(1, 'wl_compositor'), (5, 'wl_seat')], f'bad globals {seen}'
    # Valid bind passes
    c.sendall(msg(2, 0, struct.pack('<I', 1) + wls('wl_compositor') + struct.pack('<II', 1, 10)))
    assert len(u.recv(4096)) > 0
    # Rogue bind to blocked clipboard global name=2 disconnects immediately and NEVER reaches upstream
    c.sendall(msg(2, 0, struct.pack('<I', 2) + wls('wl_data_device_manager') + struct.pack('<II', 1, 11)))
    assert u.recv(4096) == b'', 'rogue bind leaked upstream'
    assert c.recv(4096) == b'', 'rogue client not closed'
    print('WL_FILTER_OK')
finally:
    p.terminate(); p.wait(timeout=3); srv.close()
    for x in (up_p, filt_p):
        try: os.unlink(x)
        except OSError: pass
    os.rmdir(td)
"""
	var wlu := BoxIO.exec_capture(Sandbox.PYTHON, PackedStringArray(["-c", unit_py, Sandbox.helpers_dir().path_join("wayland_filter.txt")]), 4096)
	_check(wlu.ok and "WL_FILTER_OK" in str(wlu.output), "wayland_filter strips clipboard/primary/gtk_shell1 and disconnects rogue wl_registry.bind")

	# 2) Live Godot 4.8 Play proof on private Mutter display with a real host clipboard secret!
	var disp := await Sandbox.start_private_display(host)
	_check(disp.ok, "private display started for Play clipboard & internet proof")
	if not disp.ok:
		return
	var clip_secret := "GROVE_TOP_SECRET_CLIPBOARD_%d" % OS.get_process_id()
	var wl_copy_proc := {}
	var raw_ws: String = str(disp.get("raw_wayland_socket", disp.wayland_socket))
	if FileAccess.file_exists("/usr/bin/wl-copy"):
		var disp_dir: String = raw_ws.get_base_dir()
		var disp_name: String = raw_ws.get_file()
		wl_copy_proc = OS.execute_with_pipe("/usr/bin/env", PackedStringArray([
			"XDG_RUNTIME_DIR=" + disp_dir, "WAYLAND_DISPLAY=" + disp_name,
			"/usr/bin/wl-copy", "--foreground", clip_secret
		]), false)
		OS.delay_msec(150)

	# Build a tiny Play game that tries to steal clipboard AND tests public HTTPS vs blocked host LAN.
	var pgame := tmp.path_join("play_sec_game")
	DirAccess.make_dir_recursive_absolute(pgame)
	BoxIO.write_regular_text(pgame, "project.godot", "config_version=5\n\n[application]\nconfig/name=\"PlaySecProbe\"\nrun/main_scene=\"res://main.tscn\"\n\n[rendering]\nrenderer/rendering_method=\"gl_compatibility\"\n")
	BoxIO.write_regular_text(pgame, "main.tscn", "[gd_scene load_steps=2 format=3]\n[ext_resource type=\"Script\" path=\"res://main.gd\" id=\"1\"]\n[node name=\"Main\" type=\"Node3D\"]\nscript = ExtResource(\"1\")\n")
	BoxIO.write_regular_text(pgame, "main.gd", """extends Node3D
var done := false
func _process(_dt: float) -> void:
	if done: return
	done = true
	var clip := DisplayServer.clipboard_get()
	var prim := DisplayServer.clipboard_get_primary()
	var adapter := RenderingServer.get_video_adapter_name()
	var lan_open := false
	var peer := StreamPeerTCP.new()
	if peer.connect_to_host("192.168.1.1", 80) == OK:
		var dl := Time.get_ticks_msec() + 500
		while Time.get_ticks_msec() < dl:
			peer.poll()
			var st := peer.get_status()
			if st == StreamPeerTCP.STATUS_CONNECTED: lan_open = true; break
			if st == StreamPeerTCP.STATUS_ERROR or st == StreamPeerTCP.STATUS_NONE: break
			OS.delay_msec(10)
	peer.disconnect_from_host()
	var pub_status := 0
	var hc := HTTPClient.new()
	if hc.connect_to_host("pypi.org", 443, TLSOptions.client()) == OK:
		var req_sent := false
		var dl2 := Time.get_ticks_msec() + 3500
		while Time.get_ticks_msec() < dl2:
			hc.poll()
			var s2 := hc.get_status()
			if s2 == HTTPClient.STATUS_CONNECTED and not req_sent:
				req_sent = true
				hc.request(HTTPClient.METHOD_HEAD, "/simple/six/", ["User-Agent: GrovePlayTest/1.0"])
			elif s2 == HTTPClient.STATUS_BODY or (req_sent and s2 == HTTPClient.STATUS_CONNECTED and hc.has_response()):
				pub_status = hc.get_response_code(); break
			elif s2 in [HTTPClient.STATUS_CANT_CONNECT, HTTPClient.STATUS_CANT_RESOLVE, HTTPClient.STATUS_TLS_HANDSHAKE_ERROR, HTTPClient.STATUS_CONNECTION_ERROR]:
				break
			OS.delay_msec(15)
	hc.close()
	var f := FileAccess.open("user://play_probe.json", FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify({"clip": clip, "prim": prim, "adapter": adapter, "lan_open": lan_open, "pub_status": pub_status}))
		f.close()
""")

	for mode in [{"name": "on", "net": true}, {"name": "off", "net": false}]:
		var sdir := tmp.path_join("play_sec_save_" + str(mode.name))
		var lpath := tmp.path_join("play_sec_logs/play_%s.log" % str(mode.name))
		var ph := Sandbox.start_play({
			"game_dir": pgame,
			"save_dir": sdir,
			"log_path": lpath,
			"wayland_socket": raw_ws,
			"headless_display": true,
			"internet": bool(mode.net),
			"max_fps": 30,
			"quit_after": 6
		})
		_check(ph.ok, "Play started with internet=%s" % str(mode.net))
		if ph.ok:
			_check(bool(ph.get("internet_active", false)) == bool(mode.net), "Play internet_active matches switch (%s)" % str(mode.name))
			# Also verify wl-paste on Play's filtered Wayland socket is rejected!
			if mode.name == "on" and FileAccess.file_exists("/usr/bin/wl-paste"):
				var fsock: String = str(ph.get("filtered_wayland_socket", ""))
				var wlp := BoxIO.exec_capture("/usr/bin/env", PackedStringArray([
					"XDG_RUNTIME_DIR=" + fsock.get_base_dir(), "WAYLAND_DISPLAY=" + fsock.get_file(),
					"/usr/bin/wl-paste", "--no-newline"
				]), 2048)
				_check(not wlp.ok and not (clip_secret in str(wlp.output)), "wl-paste through Play's filtered Wayland socket is refused and never leaks clipboard secret")
			var dl := Time.get_ticks_msec() + 15000
			while OS.is_process_running(int(ph.pid)) and Time.get_ticks_msec() < dl:
				Sandbox.poll_play_audio(ph)
				OS.delay_msec(15)
				await process_frame
			Sandbox.stop_play(ph)
			var pr := BoxIO.read_plain_json(sdir, ".data/godot/app_userdata/PlaySecProbe/play_probe.json")
			_check(pr.ok and pr.data is Dictionary, "Play security probe (%s) wrote result JSON" % str(mode.name))
			if pr.ok and pr.data is Dictionary:
				var d: Dictionary = pr.data
				_check(str(d.get("clip", "")) == "" and str(d.get("prim", "")) == "", "Play (%s): Godot DisplayServer.clipboard_get/primary cannot read host clipboard" % str(mode.name))
				_check(not bool(d.get("lan_open", true)), "Play (%s): LAN 192.168.1.1 is blocked" % str(mode.name))
				if bool(mode.net):
					_check(int(d.get("pub_status", 0)) == 200, "Play (ON): public HTTPS pypi.org works (HTTP 200)")
				else:
					_check(int(d.get("pub_status", 0)) == 0, "Play (OFF): public HTTPS blocked completely")

	if int(wl_copy_proc.get("pid", -1)) > 0 and OS.is_process_running(int(wl_copy_proc.pid)):
		OS.kill(int(wl_copy_proc.pid))
	if wl_copy_proc.get("stdio") is FileAccess and wl_copy_proc.stdio.is_open(): wl_copy_proc.stdio.close()
	if wl_copy_proc.get("stderr") is FileAccess and wl_copy_proc.stderr.is_open(): wl_copy_proc.stderr.close()
	Sandbox.stop_private_display(disp)

func test_parse_and_safe_decode() -> void:
	var reply := """Here is your scene with "quotes" and \\backslashes\\.
=== FILE: scenes/a.gd ===
extends Node3D
var msg := "hello\\nworld"
=== END FILE ===
=== ACTIONS ===
{"run":[["godot","--headless","--import"]],"show":["out/p.png"]}
=== END ACTIONS ===
"""
	var parsed := FreeMake.parse_reply(reply)
	_check(parsed.errors.is_empty(), "parse_reply parses valid prose + FILE + ACTIONS")
	_check(parsed.files.has("scenes/a.gd") and "var msg := \"hello\\nworld\"" in parsed.files["scenes/a.gd"], "FILE block preserves raw text without JSON escaping")
	_check(parsed.actions.get("show", []) == ["out/p.png"], "ACTIONS JSON parsed")
	_check(not FreeMake.parse_reply("=== FILE: bad.gd ===\nextends Node").errors.is_empty(), "parse_reply surfaces unclosed FILE block as error")

	var plain_b := var_to_bytes({"ok": true, "items": [{"id": "hero", "pos": [1.0, 2.0, 3.0]}]})
	var dec_ok := Index.decode_plain_bytes(plain_b)
	_check(dec_ok.ok and dec_ok.data.items[0].id == "hero", "decode_plain_bytes decodes plain Dictionary/Array")
	var obj := Node.new()
	var obj_b := var_to_bytes_with_objects({"ok": true, "evil": obj})
	obj.free()
	_check(not Index.decode_plain_bytes(obj_b).ok, "decode_plain_bytes refuses encoded Object cleanly")

	var hostile_tscn := "[gd_scene format=3]\n[node name=\"Hostile\" type=\"Node3D\"]\nmetadata/grove_id = \"hostile\"\nfoo = Object (GDScript, \"evil\")\n"
	var scanned := Index.scan_tscn_text(hostile_tscn, "hostile.tscn")
	_check(scanned.nodes.size() == 1 and scanned.nodes[0].grove_id == "hostile", "pure-text .tscn scanner reads hostile text safely without ResourceLoader")

	var picked := Index.pick_item([
		{"id": "pier", "screen_rect": [0, 0, 1280, 720]},
		{"id": "beacon", "screen_rect": [400, 200, 80, 160]}
	], Vector2(440, 280))
	_check(str(picked.get("id", "")) == "beacon", "pick_item selects tightest box under cursor")

# Point 7a/7d + full end-to-end build, memory across steps, model-written summary,
# binary .scn + runtime creator scripts, Play in bwrap + piped audio, sent_view
# before/after replay, concurrent overlays, Undo/Redo, and Export gate.
func test_model_memory_summary_scripts_and_play(host: Node, tmp: String) -> void:
	var proj := tmp.path_join("free_game")
	var init_res := FreeMake.init_project(proj)
	_check(init_res.ok, "FreeMake.init_project succeeded")
	var dirs: Dictionary = init_res.dirs
	_check(FileAccess.file_exists(str(dirs.root).path_join(".gdignore")), ".gdignore hides free-made game from host editor scanner")

	# 1) Multi-step build proving step 3 STILL knows PLAN-ONE, RESULT-ONE, and rendered pictures!
	var ov1 := FreeMake.open_overlay(proj, "ov1")
	var st := {"n": 0, "step3_saw_plan": false, "step3_saw_result": false, "step3_saw_img": false}
	var mock_build := func(_sys: String, prompt: String, images: Array) -> Dictionary:
		st.n += 1
		if st.n == 1:
			return {"raw": _fixture_game_reply()}
		if st.n == 2:
			return {"raw": "PLAN-TWO: saving a preview shot with our own script and inspecting it.\n=== FILE: out/make_shot.gd ===\nextends SceneTree\nfunc _init() -> void:\n\tvar img := Image.create(16, 16, false, Image.FORMAT_RGBA8)\n\timg.fill(Color(0.2, 0.5, 0.8))\n\timg.save_png(\"res://out/preview.png\")\n\tquit(0)\n=== END FILE ===\n=== ACTIONS ===\n{\"run\":[[\"godot\",\"--headless\",\"--path\",\"/work\",\"--script\",\"out/make_shot.gd\"]],\"show\":[\"out/preview.png\"]}\n=== END ACTIONS ==="}
		st.step3_saw_plan = "PLAN-ONE" in prompt
		st.step3_saw_result = "RESULT-ONE" in prompt
		st.step3_saw_img = not images.is_empty()
		return {"raw": "Built tiny test harbor with baked binary Hero.scn (idle/greet), procedural Terrace from RoomBuilder.gd, beacon, and audio."}

	var r1 := await FreeMake.run_turn(host, proj, ov1, "Build a tiny 3D test game.", {
		"ask": mock_build,
		"skip_default_python": true,
		"tools_summary": "godot (4.8), python3 (stdlib)"
	})
	_check(r1.ok, "initial multi-step run_turn succeeded: " + str(r1.get("error", "")))
	_check(st.step3_saw_plan and st.step3_saw_result and st.step3_saw_img, "point 7a: step 3 still sees step 1 plan (PLAN-ONE), step 1 result (RESULT-ONE), and pictures")
	_check(FileAccess.file_exists(str(ov1.upper).path_join("items/hero/Hero.scn")), "Bake.gd baked compressed binary Hero.scn inside bwrap")
	_check(not FileAccess.file_exists(str(dirs.game).path_join("revisions.json")) and not DirAccess.dir_exists_absolute(str(dirs.game).path_join("history")), "history/revisions/chat/logs live strictly outside game/")

	var app1 := FreeMake.apply_overlay(proj, ov1, "Initial game")
	_check(app1.ok and int(app1.rev) == 1, "apply_overlay rev 1 succeeded")
	_check((await FreeMake.sync_game_imports(host, proj)).ok, "sync_game_imports updated read-only cache outside game/")

	# 1b) Context compaction asks the model itself to write a summary instead of silently dropping turns!
	var compact_called := {"ok": false}
	var compact_ask := func(_sys: String, prompt: String, _imgs: Array) -> Dictionary:
		if "working summary" in prompt.to_lower():
			compact_called.ok = true
			return {"raw": "MODEL_SUMMARY: Kept PLAN-ONE, Hero.scn, Terrace, and beacon."}
		return {"raw": "Answered after summary."}
	var ov_sum := FreeMake.open_overlay(proj, "ov_sum")
	var r_sum := await FreeMake.run_turn(host, proj, ov_sum, "Quick question: what did we build?", {
		"ask": compact_ask, "skip_default_python": true, "tools_summary": "godot (4.8)", "max_context_chars": 200
	})
	_check(r_sum.ok and compact_called.ok, "point 7a: long conversation triggers model-written summary instead of silent drop")
	var after_chat := FreeMake.load_chat(proj)
	_check(not after_chat.is_empty() and bool(after_chat[0].get("summary", false)) and "MODEL_SUMMARY" in str(after_chat[0].get("text", "")), "point 7a: model-written summary persisted at head of thread.json")
	FreeMake.discard_overlay(ov_sum)

	# 2) Run-first sandboxed indexer discovers binary Hero.scn (animations + sibling sculpt.py) AND procedural Terrace (creator RoomBuilder.gd)!
	var idx := await Index.index_project_sandboxed(host, dirs.game, "", [], {"godot_cache_dir": dirs.godot_cache})
	_check(idx.items.has("hero_actor"), "sandboxed indexer discovered binary Hero.scn via character_id")
	if idx.items.has("hero_actor"):
		var hi: Dictionary = idx.items["hero_actor"]
		_check("idle" in hi.get("animations", []) and "greet" in hi.get("animations", []), "binary .scn animations indexed without host ResourceLoader")
		_check("items/hero/sculpt.py" in hi.files and "items/hero/Bake.gd" in hi.files and "items/hero/Hero.scn" in hi.files, "hero build scripts stay tracked with binary Hero.scn")
	_check(idx.items.has("terrace"), "run-first boot probe discovered runtime-created Terrace node")
	if idx.items.has("terrace"):
		var ti: Dictionary = idx.items["terrace"]
		_check("RoomBuilder.gd" in str(ti.get("creator", "")) and "RoomBuilder.gd" in ti.files, "runtime-created node records creator script RoomBuilder.gd in files")

	# 3) Play in closed bwrap box with piped StreamPeerUDS audio, Play log outside saves/, and game-chosen renderer/FPS!
	var disp := await Sandbox.start_private_display(host)
	_check(disp.ok, "reusable private display started for Play test")
	var play_h := Sandbox.start_play({
		"game_dir": dirs.game,
		"godot_cache_dir": dirs.godot_cache,
		"save_dir": dirs.saves,
		"log_path": str(dirs.logs).path_join("play.log"),
		"wayland_socket": disp.wayland_socket,
		"headless_display": true,
		"max_fps": 30,
		"quit_after": 28,
		"user_args": ["--max-frames", "24"]
	})
	_check(play_h.ok, "Sandbox.start_play launched in bwrap with game's own renderer")
	if play_h.ok:
		# Attack D: While Play is actively running, Apply/Undo/Inspect refuse to read saves/.
		_check(Sandbox.is_play_active(dirs.saves), "attack D: Sandbox tracks Play as active")
		_check(FreeMake.inspect_play_outputs(proj).get("play_active", false), "attack D: inspect_play_outputs refuses to read saves/ while Play runs")
		var ov_during := FreeMake.open_overlay(proj, "ov_during_play")
		BoxIO.write_regular_text(ov_during.upper, "note.txt", "hi")
		_check(not FreeMake.apply_overlay(proj, ov_during, "Blocked during Play").ok, "attack D: apply_overlay refuses while Play is running")
		_check(not FreeMake.undo(proj).ok, "attack D: undo refuses while Play is running")
		FreeMake.discard_overlay(ov_during)
		var pd := Time.get_ticks_msec() + 20000
		while OS.is_process_running(int(play_h.pid)) and Time.get_ticks_msec() < pd:
			Sandbox.poll_play_audio(play_h)
			OS.delay_msec(15)
			await process_frame
		Sandbox.poll_play_audio(play_h)
		var pend := Sandbox.stop_play(play_h)
		_check(not Sandbox.is_play_active(dirs.saves), "attack D: Play cleared after stop_play")
		_check(pend.exit_code == 0, "sandboxed Play exited cleanly (0)")
		_check(pend.audio_rx_bytes > 0 and pend.audio_peak > 0.01, "real non-silent PCM crossed StreamPeerUDS with zero sound socket")
		_check(FileAccess.file_exists(str(dirs.logs).path_join("play.log")) and not FileAccess.file_exists(str(dirs.saves).path_join(".grove_play.log")), "Play log lives strictly outside saves/")
		var pout := FreeMake.inspect_play_outputs(proj)
		var rt_ids: Array = pout.runtime_items.map(func(x): return str(x.get("grove_id", x.get("name", ""))))
		_check("runtime_orb" in rt_ids, "Play probe captured runtime-spawned runtime_orb")
	Sandbox.stop_private_display(disp)

	# 4) Back-and-forth chat edit with sent_view + diff separation + concurrent overlays + Undo/Redo + Export gate!
	var before_beacon := FileAccess.get_file_as_string(str(dirs.game).path_join("items/beacon/beacon.tscn"))
	var ov_a := FreeMake.open_overlay(proj, "ov_a")
	var ov_b := FreeMake.open_overlay(proj, "ov_b")
	var ov_clash := FreeMake.open_overlay(proj, "ov_clash")

	var saw_view := {"n": 0, "ok": false}
	var edit_beacon := func(_sys: String, prompt: String, images: Array) -> Dictionary:
		saw_view.n += 1
		for im in images:
			if "editor view" in str(im.get("label", "")).to_lower(): saw_view.ok = true
		_check("beacon" in prompt, "prompt includes selected item context")
		return {"raw": "Updated beacon height.\n=== FILE: items/beacon/beacon.tscn ===\n" + before_beacon.replace("height = 1.4", "height = 2.6") + "=== END FILE ===\n"}

	var tiny_img := Image.create(4, 4, false, Image.FORMAT_RGBA8)
	tiny_img.fill(Color.CORNFLOWER_BLUE)
	var r2 := await FreeMake.run_turn(host, proj, ov_a, "Make the beacon taller.", {
		"ask": edit_beacon,
		"selected_item": "beacon",
		"skip_default_python": true,
		"tools_summary": "godot (4.8)",
		"sent_view": {"png_bytes": tiny_img.save_png_to_buffer(), "scene": "res://scenes/main.tscn", "frame": 6, "camera": {"yaw": 20, "pitch": 15, "target": "beacon"}}
	})
	_check(r2.ok and saw_view.ok, "sent_view chat edit succeeded and model received current view")
	_check(r2.diff.selected_changed == ["items/beacon/beacon.tscn"] and r2.diff.other_changed.is_empty(), "overlay diff proves rest of game untouched")

	BoxIO.write_regular_text(ov_b.upper, "items/hero/sculpt.py", "# tweaked chin\n")
	await Sandbox.run_command(host, {
		"argv": ["godot", "--headless", "--path", "/work", "--import"],
		"base_dir": dirs.game, "overlay_upper": ov_b.upper, "overlay_work": ov_b.work, "use_cgroup": false
	})
	BoxIO.write_regular_text(ov_clash.upper, "items/beacon/beacon.tscn", before_beacon.replace("height = 1.4", "height = 3.5"))

	_check(FreeMake.apply_overlay(proj, ov_a, "Taller beacon").ok, "ov_a applied cleanly")
	_check(FreeMake.apply_overlay(proj, ov_b, "Sculpt tweak").ok, "concurrent ov_b on different file applied cleanly with zero .godot/.uid clash")
	var app_c := FreeMake.apply_overlay(proj, ov_clash, "Clashing beacon")
	_check(not app_c.ok and app_c.get("clash", false) and "items/beacon/beacon.tscn" in app_c.get("clashes", []), "concurrent ov_clash on same file detected clash cleanly")
	FreeMake.discard_overlay(ov_clash)

	_check(FreeMake.undo(proj).ok, "Undo rev 3 (sculpt tweak) succeeded")
	_check(FreeMake.undo(proj).ok, "Undo rev 2 (taller beacon) succeeded")
	_check(FileAccess.get_file_as_string(str(dirs.game).path_join("items/beacon/beacon.tscn")) == before_beacon, "Undo restored beacon.tscn byte-for-byte")
	_check(FreeMake.redo(proj).ok, "Redo rev 2 succeeded")
	_check("height = 2.6" in FileAccess.get_file_as_string(str(dirs.game).path_join("items/beacon/beacon.tscn")), "Redo re-applied taller beacon")

	var exp_gate := FreeMake.export_game(proj, tmp.path_join("exported_game"), false)
	_check(exp_gate.get("needs_confirm", false) and exp_gate.scripts.size() >= 3 and "bubblewrap" in str(exp_gate.warning).to_lower(), "export refuses without confirmation and lists scripts + warning")
	var exp_ok := FreeMake.export_game(proj, tmp.path_join("exported_game"), true)
	_check(exp_ok.ok and FileAccess.file_exists(tmp.path_join("exported_game/ASSET_CREDITS.txt")) and FileAccess.file_exists(tmp.path_join("exported_game/Play-Sandboxed.sh")), "confirmed export writes game, ASSET_CREDITS.txt, and Play-Sandboxed.sh")

# 014.msg #1: Automatic recovery from dropped/cut replies (keeping finished files),
# temporary rate limits (429 retryable), and 5xx server errors; fatal stop on
# used-up plan, refused sign-in, or Stop while keeping everything built so far.
func test_dropped_reply_recovery_and_fatal_stops(host: Node, tmp: String) -> void:
	# 1a) Cut reply (2 finished files + 1 half-cut file) -> 429 rate limit -> 503 server error -> recovery!
	var proj := tmp.path_join("drop_rec_proj")
	var ov := FreeMake.open_overlay(proj, "drop_ov")
	var st := {"n": 0, "waits": [], "step4_saw_kept": false, "step4_saw_unclosed": false, "chat_events": 0}
	var ask_drop := func(_sys: String, prompt: String, _imgs: Array) -> Dictionary:
		st.n += 1
		if st.n == 1:
			var cut := """Starting the horror game now.
=== FILE: project.godot ===
config_version=5
[application]
config/name="HorrorRecover"
run/main_scene="res://scenes/main.tscn"
=== END FILE ===
=== FILE: scenes/main.tscn ===
[gd_scene load_steps=2 format=3]
[ext_resource type="Script" path="res://scenes/world.gd" id="1"]
[node name="Main" type="Node3D"]
script = ExtResource("1")
=== END FILE ===
=== FILE: scenes/world.gd ===
extends Node3D
func _ready():
	# cut mid-stream before END FILE!
"""
			return Store.retry_issue("The connection to ChatGPT dropped before the reply finished.", {"partial": cut})
		if st.n == 2:
			return ChatGPTPlan._rate_limit("rate_limit_exceeded: slow down")
		if st.n == 3:
			return ChatGPTPlan.problem(503)
		st.step4_saw_kept = ("project.godot" in prompt and "scenes/main.tscn" in prompt and "Kept 2 finished item(s)" in prompt)
		st.step4_saw_unclosed = ("Unclosed FILE block for scenes/world.gd" in prompt)
		return {"raw": "Finished world.gd right where we left off.\n=== FILE: scenes/world.gd ===\nextends Node3D\nfunc _ready() -> void:\n\tpass\n=== END FILE ===\n=== ACTIONS ===\n{\"run\":[[\"/usr/bin/echo\",\"recovered\"]]}\n=== END ACTIONS ==="} if st.n == 4 else {"raw": "All set and verified."}

	var wait_cb := func(secs: int, _why: String) -> bool:
		st.waits.append(secs)
		return true

	var r := await FreeMake.run_turn(host, proj, ov, "Build a horror game.", {
		"ask": ask_drop,
		"internet": false,
		"skip_default_python": true,
		"tools_summary": "godot (4.8)",
		"wait_fn": wait_cb,
		"on_chat": func(): st.chat_events += 1
	})
	_check(r.ok, "014 #1: recovered automatically across cut reply, 429 rate limit, and 503 server error: " + str(r.get("error", "")))
	_check(st.waits == [2, 4, 8], "014 #1: waited with exponential backoff across 3 transient errors (got %s)" % str(st.waits))
	_check(st.step4_saw_kept and st.step4_saw_unclosed, "014 #1: continuation prompt saw salvaged files and cut-file notice")
	_check(FileAccess.file_exists(str(ov.upper).path_join("project.godot")) and FileAccess.file_exists(str(ov.upper).path_join("scenes/world.gd")), "014 #1: all finished + resumed files exist in overlay")
	_check(st.chat_events >= 4, "014 #1: live on_chat fired during retries and recovery")
	var chat_rows := FreeMake.load_chat(proj)
	var status_rows := chat_rows.filter(func(x): return x is Dictionary and str(x.get("role", "")) == "status")
	_check(status_rows.size() == 3 and "Kept 2 finished item(s)" in str(status_rows[0].display_text), "014 #1: chat explains salvaged files and automatic retry to the user")
	var asst_with_act := chat_rows.filter(func(x): return x is Dictionary and str(x.get("role", "")) == "assistant" and x.get("tool_calls") is Array and not x.tool_calls.is_empty())
	_check(not asst_with_act.is_empty() and not ("ACTIONS" in str(asst_with_act[0].get("display_text", ""))) and not ("=== FILE:" in str(asst_with_act[0].get("display_text", ""))), "014 small: assistant display_text hides raw ACTIONS/FILE syntax from human chat")
	FreeMake.discard_overlay(ov)

	# 1b) Used-up plan (429 quota) and refused sign-in (401) stop immediately while keeping built files!
	for fatal_case in [
		{"name": "used_up_plan", "reply": ChatGPTPlan._rate_limit("insufficient_quota: usage limit reached")},
		{"name": "refused_signin", "reply": ChatGPTPlan.problem(401)}
	]:
		var fproj := tmp.path_join("fatal_" + str(fatal_case.name))
		var fov := FreeMake.open_overlay(fproj, "f_ov")
		var fst := {"n": 0, "waits": 0}
		var ask_fatal := func(_s: String, _p: String, _i: Array) -> Dictionary:
			fst.n += 1
			if fst.n == 1:
				return {"raw": "Built step 1.\n=== FILE: scenes/kept.gd ===\nextends Node\n=== END FILE ===\n=== ACTIONS ===\n{\"run\":[[\"/usr/bin/echo\",\"ok\"]]}\n=== END ACTIONS ==="}
			return fatal_case.reply
		var fr := await FreeMake.run_turn(host, fproj, fov, "Build.", {
			"ask": ask_fatal, "internet": false, "skip_default_python": true, "tools_summary": "godot (4.8)",
			"wait_fn": func(_sec: int, _w: String) -> bool: fst.waits += 1; return true
		})
		_check(not fr.ok and not fr.get("cancelled", false) and fst.waits == 0, "014 #1 (%s): non-retryable fatal error stops immediately with 0 retries" % str(fatal_case.name))
		_check(FileAccess.file_exists(str(fov.upper).path_join("scenes/kept.gd")) and "scenes/kept.gd" in fr.diff.added, "014 #1 (%s): everything built before fatal stop is kept in overlay" % str(fatal_case.name))
		FreeMake.discard_overlay(fov)

	# 1c) Stop during retry wait ends cleanly while keeping salvaged files from cut reply!
	var cproj := tmp.path_join("stop_wait_proj")
	var cov := FreeMake.open_overlay(cproj, "c_ov")
	var cst := {"stop": false}
	var ask_stop := func(_s: String, _p: String, _i: Array) -> Dictionary:
		return Store.retry_issue("Dropped.", {"partial": "=== FILE: scenes/saved_before_stop.gd ===\nextends Node\n=== END FILE ===\n=== FILE: scenes/half.gd ===\npartial"})
	var cr := await FreeMake.run_turn(host, cproj, cov, "Build.", {
		"ask": ask_stop,
		"internet": false, "skip_default_python": true, "tools_summary": "godot (4.8)",
		"cancelled": func(): return cst.stop,
		"wait_fn": func(_sec: int, _w: String) -> bool: cst.stop = true; return false
	})
	_check(not cr.ok and cr.get("cancelled", false), "014 #1: Stop during retry wait cancels cleanly")
	_check(FileAccess.file_exists(str(cov.upper).path_join("scenes/saved_before_stop.gd")) and not FileAccess.file_exists(str(cov.upper).path_join("scenes/half.gd")), "014 #1: Stop keeps finished files from cut reply and never writes unclosed half-file")
	FreeMake.discard_overlay(cov)

# 014.msg #2: One line per real item, never duplicated across checks/shots/boot probes,
# exact instance count for multi-placed items (6 posts -> x6, never x12/x18), and every
# item linked to the files that make it.
func test_item_list_no_duplicates_and_files_linked(host: Node, tmp: String) -> void:
	var proj := tmp.path_join("dedup_proj")
	var ov := FreeMake.open_overlay(proj, "dedup_ov")
	var step := {"n": 0}
	var ask_scene := func(_s: String, _p: String, _i: Array) -> Dictionary:
		step.n += 1
		if step.n == 1:
			return {"raw": """Created horror yard with Ground, Player, and 6 Posts.
=== FILE: project.godot ===
config_version=5
[application]
config/name="DedupYard"
run/main_scene="res://scenes/main.tscn"
[rendering]
renderer/rendering_method="gl_compatibility"
=== END FILE ===
=== FILE: items/post/post.tscn ===
[gd_scene load_steps=2 format=3]
[sub_resource type="CylinderMesh" id="1"]
height = 2.0
[node name="Post" type="StaticBody3D"]
[node name="Mesh" type="MeshInstance3D" parent="."]
mesh = SubResource("1")
=== END FILE ===
=== FILE: scenes/main.tscn ===
[gd_scene load_steps=4 format=3]
[ext_resource type="PackedScene" path="res://items/post/post.tscn" id="1"]
[sub_resource type="BoxMesh" id="2"]
[sub_resource type="CapsuleMesh" id="3"]
[node name="Main" type="Node3D"]
[node name="Ground" type="StaticBody3D" parent="."]
[node name="FloorMesh" type="MeshInstance3D" parent="Ground"]
mesh = SubResource("2")
[node name="Player" type="CharacterBody3D" parent="."]
[node name="BodyMesh" type="MeshInstance3D" parent="Player"]
mesh = SubResource("3")
[node name="Post1" parent="." instance=ExtResource("1")]
transform = Transform3D(1,0,0,0,1,0,0,0,1, -3,0,0)
[node name="Post2" parent="." instance=ExtResource("1")]
transform = Transform3D(1,0,0,0,1,0,0,0,1, -2,0,0)
[node name="Post3" parent="." instance=ExtResource("1")]
transform = Transform3D(1,0,0,0,1,0,0,0,1, -1,0,0)
[node name="Post4" parent="." instance=ExtResource("1")]
transform = Transform3D(1,0,0,0,1,0,0,0,1, 1,0,0)
[node name="Post5" parent="." instance=ExtResource("1")]
transform = Transform3D(1,0,0,0,1,0,0,0,1, 2,0,0)
[node name="Post6" parent="." instance=ExtResource("1")]
transform = Transform3D(1,0,0,0,1,0,0,0,1, 3,0,0)
=== END FILE ===
=== ACTIONS ===
{"run":[["godot","--headless","--path","/work","--import"]]}
=== END ACTIONS ===
"""}
		if step.n == 2:
			return {"raw": "Second check.\n=== ACTIONS ===\n{\"run\":[[\"/usr/bin/echo\",\"ok\"]]}\n=== END ACTIONS ==="}
		return {"raw": "Yard ready."}

	var r := await FreeMake.run_turn(host, proj, ov, "Build a yard with ground, player, and 6 posts.", {
		"ask": ask_scene, "internet": false, "skip_default_python": true, "tools_summary": "godot (4.8)"
	})
	_check(r.ok, "014 #2: dedup yard run_turn succeeded: " + str(r.get("error", "")))
	# Also render the view twice and re-index to prove counts never grow across repeated views/boot probes!
	var rv1 := await Index.render_view(host, {"base_dir": ov.dirs.game, "overlay_upper": ov.upper, "overlay_work": ov.work, "out_dir": str(ov.out).path_join("v1"), "scene": "scenes/main.tscn", "frames": 4})
	var rv2 := await Index.render_view(host, {"base_dir": ov.dirs.game, "overlay_upper": ov.upper, "overlay_work": ov.work, "out_dir": str(ov.out).path_join("v2"), "scene": "scenes/main.tscn", "frames": 4, "yaw": 90.0})
	var merged_idx := await Index.index_project_sandboxed(host, ov.dirs.game, ov.upper, rv1.get("runtime_items", []) + rv2.get("runtime_items", []), {"overlay_work": ov.work})
	var items: Dictionary = merged_idx.items
	var ground_matches := items.keys().filter(func(k): return "ground" in str(k))
	var player_matches := items.keys().filter(func(k): return "player" in str(k))
	var post_matches := items.keys().filter(func(k): return "post" in str(k))
	_check(ground_matches.size() == 1, "014 #2: Ground listed EXACTLY ONCE after 2 shots + verify + boot probe (got %s)" % str(ground_matches))
	_check(player_matches.size() == 1, "014 #2: Player listed EXACTLY ONCE after 2 shots + verify + boot probe (got %s)" % str(player_matches))
	_check(post_matches.size() == 1, "014 #2: 6 instanced Posts collapsed to ONE Post item (got %s)" % str(post_matches))
	_check(not items.has("floormesh") and not items.has("bodymesh"), "014 #2: static child sub-meshes (FloorMesh/BodyMesh) not promoted to top-level items")
	if ground_matches.size() == 1:
		var g: Dictionary = items[ground_matches[0]]
		_check(int(g.get("runtime_count", 0)) == 0 and "scenes/main.tscn" in g.files, "014 #2: Ground has runtime_count=0 and links to scenes/main.tscn")
	if post_matches.size() == 1:
		var p: Dictionary = items[post_matches[0]]
		_check(int(p.get("runtime_count", 0)) == 6, "014 #2: 6 posts show as x6, NEVER x12/x18 after 2 shots + check (got %d)" % int(p.get("runtime_count", 0)))
		_check("items/post/post.tscn" in p.files, "014 #2: Post links to items/post/post.tscn")
	var empty_files_ids := []
	for id in items:
		if items[id].files.is_empty(): empty_files_ids.append(id)
	_check(empty_files_ids.is_empty(), "014 #2: EVERY item links to at least one source file (empty=%s)" % str(empty_files_ids))
	FreeMake.discard_overlay(ov)

# 016.msg #1: Stop must cancel cleanly after initial indexing (never calling ask_fn),
# after final indexing (never starting preview), and while FreeBoard._refresh_view runs.
func test_stop_cancellation_races_and_preview(host: Node, tmp: String) -> void:
	var proj := tmp.path_join("stop_races_proj")
	FreeMake.init_project(proj)
	var dirs := FreeMake.layout(proj)
	BoxIO.write_regular_text(dirs.game, "project.godot", "config_version=5\n[application]\nconfig/name=\"StopRace\"\nrun/main_scene=\"res://scenes/main.tscn\"\n[rendering]\nrenderer/rendering_method=\"gl_compatibility\"\n")
	BoxIO.write_regular_text(dirs.game, "scenes/main.tscn", "[gd_scene format=3]\n[node name=\"Main\" type=\"Node3D\"]\n")

	# 1a) Stop triggered while initial index_project_sandboxed is running -> ask_fn called 0 times!
	var ov1 := FreeMake.open_overlay(proj, "stop_init_idx")
	var st1 := {"in_step": false, "checks": 0, "asked": 0}
	var r1 := await FreeMake.run_turn(host, proj, ov1, "Edit scene.", {
		"ask": func(_s: String, _p: String, _i: Array) -> Dictionary:
			st1.asked += 1
			return {"raw": "Should never be reached."},
		"notify": func(msg: String):
			if msg.begins_with("Inspecting workspace"):
				st1.in_step = true,
		"cancelled": func() -> bool:
			if not st1.in_step: return false
			st1.checks += 1
			return st1.checks >= 4,
		"internet": false,
		"skip_default_python": true,
		"tools_summary": "godot (4.8)"
	})
	_check(not r1.ok and r1.get("cancelled", false), "016 #1a: Stop during initial index_project_sandboxed cancels cleanly")
	_check(st1.asked == 0, "016 #1a: Stop during initial indexing never invokes model ask_fn (asked=%d)" % st1.asked)
	FreeMake.discard_overlay(ov1)

	# 1b) Stop triggered during final index_project_sandboxed -> FreeBoard returns Stopped and NEVER starts preview!
	var studio := Studio.new()
	root.add_child(studio)
	await process_frame
	studio._free_make(proj)
	await process_frame
	var fb = studio.free_board
	_check(fb != null and is_instance_valid(fb), "016 #1b: FreeBoard opened for Stop race test")
	if fb != null:
		var st2 := {"asked": false}
		fb.ask_override = func(_s: String, _p: String, _i: Array) -> Dictionary:
			st2.asked = true
			return {"raw": "All set, no edits needed."}
		fb._prompt_edit.text = "Check scene."
		fb._on_send()
		var wait_dl := Time.get_ticks_msec() + 15000
		while not st2.asked and fb.busy and Time.get_ticks_msec() < wait_dl:
			OS.delay_msec(10)
			await process_frame
		# Let run_turn enter final index_project_sandboxed, then click Stop while busy!
		await process_frame
		await process_frame
		_check(fb._stop_btn.visible, "016 #1b: Stop button stays visible during final indexing")
		fb._on_stop()
		var end_dl := Time.get_ticks_msec() + 15000
		while (fb.busy or fb._view_busy) and Time.get_ticks_msec() < end_dl:
			OS.delay_msec(10)
			await process_frame
		_check(not fb.busy and not fb._view_busy, "016 #1b: FreeBoard finishes idle after Stop in final indexing")
		_check(fb.last_view.is_empty() and not FileAccess.file_exists(dirs.root.path_join("views/latest/view.png")), "016 #1b: Stop during final indexing never starts preview")
		_check("Stopped" in fb._status_lbl.text, "016 #1b: status reports Stopped after final-index cancel (got: %s)" % fb._status_lbl.text)
		_check(not fb._stop_btn.visible, "016 #1b: Stop button hides once cancelled turn finishes")

		# 1c) FreeBoard._refresh_view keeps Stop visible and cancels preview cleanly when clicked!
		fb._refresh_view()
		await process_frame
		await process_frame
		_check(fb._view_busy and fb._stop_btn.visible, "016 #1c: Stop button stays visible while 3D preview renders")
		fb._on_stop()
		var v_dl := Time.get_ticks_msec() + 15000
		while fb._view_busy and Time.get_ticks_msec() < v_dl:
			OS.delay_msec(10)
			await process_frame
		_check(not fb._view_busy and not fb._stop_btn.visible, "016 #1c: Stop cancels preview and hides Stop button")
		_check("stopped" in fb._view_hint.text.to_lower() and fb.last_view.is_empty(), "016 #1c: cancelled preview does not overwrite view (hint: %s)" % fb._view_hint.text)
		fb.close_board()
	studio.queue_free()
	await process_frame

# 016.msg #2: Globally addressed on-link LAN prefixes (IPv6 and IPv4) are parsed
# fresh from host routes/addresses and blocked inside pasta + nft while keeping
# default routes open for public internet.
func test_public_lan_prefixes_blocked(host: Node, tmp: String) -> void:
	var fake_v4_routes := "default via 192.168.1.1 dev wlp166s0 proto dhcp\n" + \
		"0.0.0.0/1 via 10.8.0.1 dev tun0\n" + \
		"192.0.4.0/24 dev eth0 proto kernel scope link src 192.0.4.12\n"
	var fake_v6_routes := "default via fe80::1 dev wlp166s0 proto ra\n" + \
		"2000::/3 dev wg0\n" + \
		"2606:4700:1234::/64 dev wlp166s0 proto ra metric 600\n"
	var fake_addrs := "2: eth0 inet 192.0.4.12/24 brd 192.0.4.255 scope global eth0\n" + \
		"3: wlp166s0 inet6 2001:db9:abcd:1::a1b2/64 scope global dynamic noprefixroute\n"
	var parsed := Sandbox.parse_local_prefixes(fake_v4_routes, fake_v6_routes, fake_addrs)
	_check("192.0.4.0/24" in parsed.v4, "016 #2: parses public on-link IPv4 LAN prefix")
	_check(not ("0.0.0.0/1" in parsed.v4) and not ("default" in parsed.v4), "016 #2: never blocks default or routed via IPv4 prefixes")
	_check("2606:4700:1234::/64" in parsed.v6, "016 #2: parses public on-link IPv6 RA prefix")
	_check("2001:db9:abcd:1::a1b2/64" in parsed.v6 and "2001:db9:abcd:1::a1b2/128" in parsed.v6, "016 #2: parses global IPv6 interface prefix and host /128")
	_check(not ("2000::/3" in parsed.v6), "016 #2: never blocks overly broad /3 IPv6 internet range")

	if Sandbox.public_internet_available().ok:
		var net_dir := tmp.path_join("pub_lan_net")
		var st := Sandbox._stage_pasta_net(net_dir, parsed)
		_check(st.ok, "016 #2: staged pasta nft rules with globally addressed LAN prefixes")
		if st.ok:
			var py_probe := """
import json, socket, subprocess, time
rs = subprocess.check_output(['/usr/bin/nft', 'list', 'ruleset'], text=True)
def try_conn(af, addr, port):
    t0 = time.monotonic()
    s = socket.socket(af, socket.SOCK_STREAM)
    s.settimeout(2.5)
    try:
        s.connect((addr, port))
        s.close()
        return {'connected': True, 'ms': int((time.monotonic() - t0) * 1000), 'err': ''}
    except OSError as e:
        s.close()
        return {'connected': False, 'ms': int((time.monotonic() - t0) * 1000), 'err': type(e).__name__ + ':' + str(e.errno)}
print(json.dumps({
    'has_v6_ra': '2606:4700:1234::/64' in rs,
    'has_v6_if': '2001:db9:abcd:1::/64' in rs,
    'has_v4_lan': '192.0.4.0/24' in rs,
    'v6_ra': try_conn(socket.AF_INET6, '2606:4700:1234::99', 80),
    'v6_if': try_conn(socket.AF_INET6, '2001:db9:abcd:1::55', 443),
    'v4_lan': try_conn(socket.AF_INET, '192.0.4.42', 80),
}))
"""
			var p_args := Sandbox._pasta_prefix_args(Sandbox.NFT, st.nft)
			p_args.append_array([Sandbox.PYTHON, "-c", py_probe])
			var r := BoxIO.exec_capture(Sandbox.PASTA, p_args, 16384)
			_check(r.ok, "016 #2: live pasta + nft loaded globally addressed LAN prefix rules (rc=%d)" % int(r.exit_code))
			var doc = JSON.parse_string(str(r.output).strip_edges()) if r.ok else null
			_check(doc is Dictionary and doc.get("has_v6_ra", false) and doc.get("has_v6_if", false) and doc.get("has_v4_lan", false), "016 #2: nft ruleset actively blocks both public IPv6 LAN /64s and public IPv4 LAN /24")
			if doc is Dictionary:
				_check(not doc.v6_ra.connected and "PermissionError:13" in str(doc.v6_ra.err), "016 #2: public IPv6 RA neighbor rejected by nft admin-prohibited (%s)" % str(doc.v6_ra))
				_check(not doc.v6_if.connected and "PermissionError:13" in str(doc.v6_if.err), "016 #2: public IPv6 interface neighbor rejected by nft admin-prohibited (%s)" % str(doc.v6_if))
				_check(not doc.v4_lan.connected and not ("TimeoutError" in str(doc.v4_lan.err)) and int(doc.v4_lan.ms) < 2000, "016 #2: public IPv4 LAN neighbor rejected by nft (%s)" % str(doc.v4_lan))
		Sandbox.remove_tree(net_dir)

# 016.msg #3: Standalone exported Play-Sandboxed.sh bundles and runs wayland_filter.txt,
# scrubs host env with env -i, hides /proc/cmdline & clipboard globals, and cleans up its filter.
func test_exported_play_sandboxed_clipboard_filter(host: Node, tmp: String) -> void:
	var proj := tmp.path_join("exp_filter_proj")
	FreeMake.init_project(proj)
	var dirs := FreeMake.layout(proj)
	BoxIO.write_regular_text(dirs.game, "project.godot", "config_version=5\n[application]\nconfig/name=\"ExportFilterTest\"\nrun/main_scene=\"res://scenes/main.tscn\"\n[rendering]\nrenderer/rendering_method=\"gl_compatibility\"\n")
	BoxIO.write_regular_text(dirs.game, "scenes/main.gd", "extends Node3D\nfunc _ready():\n\tprint(\"EXPORT_GODOT_OK\")\n")
	BoxIO.write_regular_text(dirs.game, "scenes/main.tscn", "[gd_scene load_steps=2 format=3]\n[ext_resource type=\"Script\" path=\"res://scenes/main.gd\" id=\"1\"]\n[node name=\"Main\" type=\"Node3D\"]\nscript = ExtResource(\"1\")\n")

	var exp_dir := tmp.path_join("exported_filter_game")
	var exp := FreeMake.export_game(proj, exp_dir, true)
	_check(exp.ok, "016 #3: export_game succeeded: " + str(exp.get("error", "")))
	var sh_path := exp_dir.path_join("Play-Sandboxed.sh")
	var wf_path := exp_dir.path_join("wayland_filter.txt")
	_check(FileAccess.file_exists(sh_path) and FileAccess.file_exists(wf_path) and FileAccess.file_exists(exp_dir.path_join("empty.txt")), "016 #3: export bundles Play-Sandboxed.sh, wayland_filter.txt, and empty.txt")
	var sh_text := FileAccess.get_file_as_string(sh_path)
	_check("wayland_filter.txt" in sh_text and "env -i" in sh_text and not ("--ro-bind \"$WSOCK\" /run/user/1000/wayland-0" in sh_text), "016 #3: Play-Sandboxed.sh runs bundled wayland_filter.txt + env -i and never binds raw WSOCK")
	var syn := BoxIO.exec_capture("/usr/bin/bash", PackedStringArray(["-n", sh_path]), 4096)
	_check(syn.ok, "016 #3: Play-Sandboxed.sh passes bash -n syntax check")

	var disp := await Sandbox.start_private_display(host)
	_check(disp.ok, "016 #3: private mutter display started for standalone Play-Sandboxed.sh test")
	if disp.ok:
		var raw_sock := str(disp.raw_wayland_socket)
		# Probe 1: pass a tiny Python probe as GODOT to inspect Play-Sandboxed.sh's EXACT bwrap + wayland_filter.txt!
		var probe_bin := tmp.path_join("fake_godot_probe.py")
		var probe_src := """#!/usr/bin/env python3
import json, os, socket, struct
sock_path = os.path.join(os.environ['XDG_RUNTIME_DIR'], os.environ['WAYLAND_DISPLAY'])
s = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
s.connect(sock_path)
s.settimeout(0.8)
s.sendall(struct.pack('<III', 1, (12 << 16) | 1, 2))
s.sendall(struct.pack('<III', 1, (12 << 16) | 0, 3))
buf = bytearray()
globals_seen = []
done = False
while not done:
    try:
        chunk = s.recv(65536)
        if not chunk: break
        buf.extend(chunk)
    except socket.timeout:
        break
    off = 0
    while off + 8 <= len(buf):
        oid, sop = struct.unpack_from('<II', buf, off)
        op, sz = sop & 0xFFFF, sop >> 16
        if sz < 8 or off + sz > len(buf): break
        msg = buf[off:off+sz]; off += sz
        if oid == 2 and op == 0 and sz >= 20:
            slen = struct.unpack_from('<I', msg, 12)[0]
            globals_seen.append(bytes(msg[16:16+slen-1]).decode('utf-8', 'replace'))
        elif oid == 3 and op == 0:
            done = True
    del buf[:off]
s.close()
p1 = open('/proc/1/environ', 'rb').read().decode('utf-8', 'replace')
cmdl = open('/proc/cmdline', 'r').read()
print(json.dumps({
    'hostname': socket.gethostname(),
    'cmdline_empty': (cmdl == ''),
    'p1_has_secret': ('GROVE_EXPORT_SECRET' in p1 or 'leaked' in p1),
    'has_compositor': ('wl_compositor' in globals_seen),
    'has_clipboard': ('wl_data_device_manager' in globals_seen),
    'has_primary_sel': ('zwp_primary_selection_device_manager_v1' in globals_seen)
}))
"""
		BoxIO.write_host_file_safe(probe_bin, probe_src.to_utf8_buffer())
		OS.execute("/usr/bin/chmod", ["+x", probe_bin])
		var pr := BoxIO.exec_capture("/usr/bin/env", PackedStringArray([
			"GODOT=" + probe_bin,
			"WAYLAND_DISPLAY=" + raw_sock.get_file(),
			"XDG_RUNTIME_DIR=" + raw_sock.get_base_dir(),
			"GROVE_EXPORT_SECRET=leaked",
			sh_path
		]), 16384)
		_check(pr.ok, "016 #3: standalone Play-Sandboxed.sh executed Wayland filter probe cleanly (rc=%d)" % int(pr.exit_code))
		var pdoc = JSON.parse_string(str(pr.output).strip_edges()) if pr.ok else null
		_check(pdoc is Dictionary and pdoc.get("has_compositor", false), "016 #3: Play-Sandboxed.sh exposes wl_compositor through bundled filter")
		_check(pdoc is Dictionary and not pdoc.get("has_clipboard", true) and not pdoc.get("has_primary_sel", true), "016 #3: Play-Sandboxed.sh strips wl_data_device_manager and zwp_primary_selection_device_manager_v1")
		_check(pdoc is Dictionary and pdoc.get("hostname", "") == "grove" and pdoc.get("cmdline_empty", false) and not pdoc.get("p1_has_secret", true), "016 #3: Play-Sandboxed.sh sets hostname=grove, empty /proc/cmdline, and scrubbed /proc/1/environ")
		_check(not _proc_exists_with_tag(wf_path), "016 #3: Play-Sandboxed.sh cleans up its wayland_filter.txt process on exit")

		# Probe 2: launch real Godot via Play-Sandboxed.sh on the private display!
		var gr := BoxIO.exec_capture("/usr/bin/env", PackedStringArray([
			"GODOT=" + Sandbox.godot_binary(),
			"WAYLAND_DISPLAY=" + raw_sock.get_file(),
			"XDG_RUNTIME_DIR=" + raw_sock.get_base_dir(),
			sh_path, "--quit-after", "6"
		]), 16384)
		_check(gr.ok and "EXPORT_GODOT_OK" in str(gr.output), "016 #3: real Godot game boots cleanly inside standalone Play-Sandboxed.sh (rc=%d)" % int(gr.exit_code))
		_check(not _proc_exists_with_tag(wf_path), "016 #3: no wayland_filter.txt process left after real Godot exits Play-Sandboxed.sh")
		Sandbox.stop_private_display(disp)

# 018.msg: Astra writes its plan in an interim (phase=commentary) message before
# its final answer in the same reply. Every message the model writes must be kept
# in order in the conversation sent back, in the chat pane, on dropped retries,
# and across the summary/compaction step.
func test_interim_messages_kept_in_chat_and_summary(host: Node, tmp: String) -> void:
	var make_sse := func(items: Array, incomplete: bool = false) -> Dictionary:
		var sse := PlanProtocol.Completion.new()
		var out_arr := []
		for idx in items.size():
			var it: Dictionary = items[idx]
			var iid := "msg_%d" % idx
			var added := {"type": "message", "id": iid}
			if not str(it.get("phase", "")).is_empty():
				added.phase = str(it.phase)
			sse.line("data: " + JSON.stringify({"type": "response.output_item.added", "item": added}))
			sse.line("")
			sse.line("data: " + JSON.stringify({"type": "response.output_text.delta", "item_id": iid, "delta": str(it.text)}))
			sse.line("")
			var oit := {"type": "message", "id": iid, "content": [{"type": "output_text", "text": str(it.text)}]}
			if not str(it.get("phase", "")).is_empty():
				oit.phase = str(it.phase)
			out_arr.append(oit)
		if incomplete:
			sse.line("data: " + JSON.stringify({"type": "response.incomplete", "response": {"status": "incomplete", "incomplete_details": {"reason": "max_output_tokens"}, "output": out_arr}}))
			sse.line("")
		else:
			sse.line("data: " + JSON.stringify({"type": "response.completed", "response": {"status": "completed", "output": out_arr}}))
			sse.line("")
		return sse.finish()

	# 1) PlanProtocol.Completion keeps raw clean AND preserves all messages in order.
	var parsed_sse: Dictionary = make_sse.call([
		{"phase": "commentary", "text": "PLAN-INTERIM-1: build abbey corridor and lantern keeper."},
		{"phase": "commentary", "text": "PLAN-INTERIM-2: add candle flicker and slow footsteps."},
		{"phase": "final_answer", "text": "Writing initial note.\n=== FILE: notes/plan.txt ===\nok\n=== END FILE ===\n=== ACTIONS ===\n{\"run\":[[\"/usr/bin/echo\",\"step1\"]]}\n=== END ACTIONS ==="}
	])
	_check("PLAN-INTERIM-1" not in str(parsed_sse.get("raw", "")) and "Writing initial note." in str(parsed_sse.get("raw", "")), "018: PlanProtocol.Completion keeps raw free of commentary for legacy JSON callers")
	var pmsgs: Array = parsed_sse.get("messages", [])
	_check(pmsgs.size() == 3 and str(pmsgs[0].text).begins_with("PLAN-INTERIM-1") and str(pmsgs[1].text).begins_with("PLAN-INTERIM-2") and str(pmsgs[2].text).begins_with("Writing initial note."), "018: PlanProtocol.Completion preserves all interim + final messages in exact order")

	# 2) FreeMake.run_turn keeps all interim messages in conversation, chat UI, and across summary compaction.
	var proj := tmp.path_join("interim_proj")
	var ov := FreeMake.open_overlay(proj, "interim_ov")
	var seen_prompts := []
	var step_calls := {"n": 0}
	var ask_fn := func(_s: String, p: String, _i: Array) -> Dictionary:
		seen_prompts.append(p)
		if "working summary" in p.to_lower():
			# Summary step itself returns an interim message + final answer!
			return make_sse.call([
				{"phase": "commentary", "text": "SUMMARY-INTERIM: kept PLAN-INTERIM-1 and PLAN-INTERIM-2."},
				{"phase": "final_answer", "text": "SUMMARY-FINAL: abbey plan and notes/plan.txt are in place."}
			])
		step_calls.n += 1
		if step_calls.n == 1:
			return parsed_sse
		if step_calls.n == 2:
			# Dropped/incomplete reply AFTER writing an interim message — interim message must still be kept!
			return make_sse.call([
				{"phase": "commentary", "text": "PLAN-BEFORE-DROP: keep lantern radius tight."},
				{"phase": "final_answer", "text": "Starting file...\n=== FILE: notes/half.txt ===\ncut"}
			], true)
		if step_calls.n == 3:
			return make_sse.call([
				{"phase": "commentary", "text": "PLAN-STEP-3: verifying the corridor note. " + "detail ".repeat(80)},
				{"phase": "final_answer", "text": "Step 3 done.\n=== ACTIONS ===\n{\"run\":[[\"/usr/bin/echo\",\"step3\"]]}\n=== END ACTIONS ==="}
			])
		return make_sse.call([
			{"phase": "final_answer", "text": "All finished."}
		])

	var r := await FreeMake.run_turn(host, proj, ov, "Build the haunted abbey.", {
		"ask": ask_fn,
		"internet": false,
		"skip_default_python": true,
		"skip_auto_check": true,
		"tools_summary": "godot (4.8)",
		"max_context_chars": 950,
		"wait_fn": func(_sec: int, _reason: String) -> bool: return true
	})
	_check(r.ok, "018: run_turn with interim messages + drop + summary succeeded: " + str(r.get("error", "")))
	_check(seen_prompts.size() >= 4, "018: executed multi-step run with summary compaction (calls=%d)" % seen_prompts.size())
	if seen_prompts.size() >= 2:
		var p2 := str(seen_prompts[1])
		var i1 := p2.find("PLAN-INTERIM-1")
		var i2 := p2.find("PLAN-INTERIM-2")
		var i3 := p2.find("Writing initial note.")
		_check(i1 >= 0 and i2 > i1 and i3 > i2, "018: step 2 prompt keeps BOTH interim messages and final answer in exact order")
	if seen_prompts.size() >= 3:
		_check("PLAN-BEFORE-DROP" in str(seen_prompts[2]), "018: retry after incomplete reply preserves interim plan written before the drop")

	var sum_prompt := ""
	var post_sum_prompt := ""
	for idx in seen_prompts.size():
		if "working summary" in str(seen_prompts[idx]).to_lower():
			sum_prompt = str(seen_prompts[idx])
			if idx + 1 < seen_prompts.size():
				post_sum_prompt = str(seen_prompts[idx + 1])
			break
	_check(not sum_prompt.is_empty() and "PLAN-INTERIM-1" in sum_prompt and "PLAN-INTERIM-2" in sum_prompt, "018: summary step receives the model's earlier interim plan messages")
	_check("SUMMARY-INTERIM" in post_sum_prompt and "SUMMARY-FINAL" in post_sum_prompt and post_sum_prompt.find("SUMMARY-INTERIM") < post_sum_prompt.find("SUMMARY-FINAL"), "018: summary step keeps both interim and final summary messages in order for later steps")

	# Check FreeBoard chat pane renders all kept messages (including summary interim+final) in order!
	var studio := Studio.new()
	root.add_child(studio)
	await process_frame
	studio._free_make(proj)
	await process_frame
	var fb = studio.free_board
	if fb != null:
		var chat_shown: String = str(fb._chat_log.get_parsed_text())
		var s1 := chat_shown.find("SUMMARY-INTERIM")
		var s2 := chat_shown.find("SUMMARY-FINAL")
		var s3 := chat_shown.find("PLAN-STEP-3")
		var s4 := chat_shown.find("All finished.")
		_check(s1 >= 0 and s2 > s1 and s3 > s2 and s4 > s3, "018: FreeBoard chat shows summary (interim+final) and subsequent interim+final messages in order")
		_check("[Actions:" not in chat_shown, "018: FreeBoard chat still hides raw ACTIONS JSON")
		fb.close_board()
	studio.queue_free()
	await process_frame
	FreeMake.discard_overlay(ov)

# 019.msg: Native tool-calling stand-in over 64 steps proving:
# 1) Real tools (run, write_file, view_images, ask_user, finish) with unmodified provider reasoning/signatures.
# 2) Bare reply without tool call never ends the turn ("You have not called finish; go on.").
# 3) finish ALWAYS imports and starts the game in bwrap (even when files were written by model run commands!).
# 4) 15-minute connection cut preserves every finished item (reasoning + finished tool calls) and continues.
# 5) Working folders (.tools/, .pylibs/) collapse into working_summary instead of listing file by file.
# 6) A file >64 MiB does not block Apply without a clear confirm path, and exports cleanly via streaming copy.
func test_native_tool_loop_60_plus_steps_and_reasoning(host: Node, tmp: String) -> void:
	var proj := tmp.path_join("native_64_proj")
	var ov := FreeMake.open_overlay(proj, "native_64_ov")
	var dirs: Dictionary = ov.dirs
	var ref_pic := tmp.path_join("native_ref.png")
	var rimg := Image.create(8, 8, false, Image.FORMAT_RGBA8)
	rimg.fill(Color.GOLD)
	BoxIO.write_host_file_safe(ref_pic, rimg.save_png_to_buffer())

	var st := {
		"n": 0,
		"reasoning_preserved_all": true,
		"saw_nudge_count": 0,
		"saw_finish_reject_missing": false,
		"saw_finish_reject_broken_run": false,
		"saw_cut_kept": false,
		"saw_log_file_ref": false,
		"saw_view_image_bytes": false,
		"saw_ref_image_last": false,
		"max_tool_images_seen": 0,
		"expected_sigs": []
	}

	var valid_gd := "extends Node3D\nfunc _ready():\n\tvar b := MeshInstance3D.new()\n\tb.name = \"Lantern\"\n\tb.mesh = BoxMesh.new()\n\tadd_child(b)\n"
	var valid_tscn := "[gd_scene load_steps=2 format=3]\n[ext_resource type=\"Script\" path=\"res://scenes/main.gd\" id=\"1\"]\n[node name=\"Main\" type=\"Node3D\"]\nscript = ExtResource(\"1\")\n"

	var ask_tools := func(_sys: String, wire_turns: Array, tools: Array) -> Dictionary:
		st.n += 1
		if st.n == 1:
			var tnames: Array = tools.map(func(t): return str(t.name))
			_check("run" in tnames and "write_file" in tnames and "view_images" in tnames and "ask_user" in tnames and "finish" in tnames, "019: all 5 native tools declared to provider")
		# Verify EVERY prior reasoning signature came back 100% UNCHANGED in raw_items!
		var seen_sigs := {}
		var tool_imgs_this_call := 0
		for wt in wire_turns:
			if str(wt.get("role", "")) == "assistant" and wt.get("raw_items") is Array:
				for item in wt.raw_items:
					if item is Dictionary and item.has("signature"):
						seen_sigs[str(item.signature)] = true
					elif item is Dictionary and item.has("encrypted_content"):
						seen_sigs[str(item.encrypted_content)] = true
			elif str(wt.get("role", "")) == "user":
				for im in wt.get("images", []):
					if "reference picture" in str(im.get("label", "")).to_lower():
						st.saw_ref_image_last = true
			elif str(wt.get("role", "")) == "tool_results":
				for tr in wt.get("results", []):
					tool_imgs_this_call += tr.get("images", []).size()
		st.max_tool_images_seen = maxi(int(st.max_tool_images_seen), tool_imgs_this_call)
		for esig in st.expected_sigs:
			if not seen_sigs.has(esig):
				st.reasoning_preserved_all = false

		var last_turn: Dictionary = wire_turns[-1] if not wire_turns.is_empty() else {}
		if str(last_turn.get("role", "")) == "user" and "not called finish" in str(last_turn.get("text", "")).to_lower():
			st.saw_nudge_count += 1
		if str(last_turn.get("role", "")) == "tool_results":
			for tr in last_turn.get("results", []):
				var out_s := str(tr.get("output", ""))
				if str(tr.get("name", "")) == "finish" and bool(tr.get("is_error", false)):
					if "main.tscn" in out_s or "could not load" in out_s.to_lower() or "boot" in out_s.to_lower() or "no application/run/main_scene" in out_s.to_lower():
						if st.n <= 6: st.saw_finish_reject_missing = true
						else: st.saw_finish_reject_broken_run = true
				if ".grove_logs/cmd_" in out_s:
					st.saw_log_file_ref = true
				if str(tr.get("name", "")) == "view_images" and tr.get("images") is Array and not tr.images.is_empty():
					st.saw_view_image_bytes = true

		var sig := "sig_step_%d" % st.n
		var reason_item := {"type": "thinking", "thinking": "Plan for step %d" % st.n, "signature": sig}

		if st.n == 1:
			st.expected_sigs.append(sig)
			var calls := [
				{"id": "c1a", "name": "write_file", "arguments": {"path": "project.godot", "content": "config_version=5\n[application]\nconfig/name=\"Native64\"\nrun/main_scene=\"res://scenes/main.tscn\"\n[rendering]\nrenderer/rendering_method=\"gl_compatibility\"\n"}},
				{"id": "c1b", "name": "run", "arguments": {"argv": ["/usr/bin/python3", "-c", "import os; os.makedirs('.tools', exist_ok=True); os.makedirs('.pylibs', exist_ok=True); open('.tools/helper.py','w').write('# tool\\n'); open('.pylibs/lib.py','w').write('# lib\\n'); print('created working dirs')"]}}
			]
			return {"provider": "mock", "raw_items": [reason_item, {"type": "text", "text": "Setting up project."}], "messages": ["Setting up project."], "tool_calls": calls}

		if st.n == 2:
			# Bare text reply with NO tool call — must NOT end the turn!
			var enc := "enc_step_2"
			st.expected_sigs.append(enc)
			return {"provider": "mock", "raw_items": [{"type": "reasoning", "id": "rs_2", "encrypted_content": enc}, {"type": "message", "text": "Still working, not done yet."}], "messages": ["Still working, not done yet."], "tool_calls": []}

		if st.n == 3:
			# Premature finish BEFORE main.tscn exists -> Grove MUST reject finish!
			st.expected_sigs.append(sig)
			return {"provider": "mock", "raw_items": [reason_item], "messages": [], "tool_calls": [{"id": "c3", "name": "finish", "arguments": {"summary": "Too early."}}]}

		if st.n == 4:
			# Simulated 15-minute connection cut AFTER finishing reasoning + one write_file!
			st.expected_sigs.append(sig)
			return {
				"error": "Connection dropped after 15 minutes.",
				"retryable": true,
				"incomplete": true,
				"provider": "mock",
				"raw_items": [reason_item, {"type": "text", "text": "Started before cut."}],
				"messages": ["Started before cut."],
				"tool_calls": [{"id": "c4", "name": "write_file", "arguments": {"path": "scenes/kept_before_cut.gd", "content": "extends Node\n"}}]
			}

		if st.n == 5:
			st.saw_cut_kept = seen_sigs.has("sig_step_4") and FileAccess.file_exists(str(ov.upper).path_join("scenes/kept_before_cut.gd"))
			st.expected_sigs.append(sig)
			# Write main.tscn + main.gd + a real PNG via a model `run` command AND print >25 KiB output!
			var py_build := "import os, struct, zlib\nos.makedirs('scenes', exist_ok=True); os.makedirs('out', exist_ok=True)\n" + \
				"open('scenes/main.gd','w').write(%s)\nopen('scenes/main.tscn','w').write(%s)\n" % [JSON.stringify(valid_gd), JSON.stringify(valid_tscn)] + \
				"def png_chunk(t, d): return struct.pack('>I', len(d)) + t + d + struct.pack('>I', zlib.crc32(t + d) & 0xffffffff)\n" + \
				"raw = b'\\x00' + b'\\xff\\x00\\x00\\xff' * 4\n" + \
				"ihdr = struct.pack('>IIBBBBB', 4, 1, 8, 6, 0, 0, 0)\n" + \
				"data = b'\\x89PNG\\r\\n\\x1a\\n' + png_chunk(b'IHDR', ihdr) + png_chunk(b'IDAT', zlib.compress(raw)) + png_chunk(b'IEND', b'')\n" + \
				"for k in range(10): open(f'out/shot_{k:02d}.png', 'wb').write(data)\n" + \
				"print('LOG_LINE_' + 'x' * 30000)\n"
			return {"provider": "mock", "raw_items": [reason_item], "messages": [], "tool_calls": [{"id": "c5", "name": "run", "arguments": {"argv": ["/usr/bin/python3", "-c", py_build]}}]}

		if st.n == 6:
			st.expected_sigs.append(sig)
			return {"provider": "mock", "raw_items": [reason_item], "messages": [], "tool_calls": [{"id": "c6", "name": "view_images", "arguments": {"paths": ["out/shot_00.png", "out/shot_01.png"]}}]}

		if st.n >= 7 and st.n <= 61:
			st.expected_sigs.append(sig)
			if st.n == 30:
				# Second bare prose reply mid-run!
				return {"provider": "mock", "raw_items": [reason_item], "messages": ["Halfway checkpoint, continuing."], "tool_calls": []}
			if st.n >= 10 and st.n <= 18:
				# Inspect 9 more images so total > MAX_CONTEXT_IMAGES (8), testing image cap!
				return {"provider": "mock", "raw_items": [reason_item], "messages": [], "tool_calls": [{"id": "cv_%d" % st.n, "name": "view_images", "arguments": {"paths": ["out/shot_%02d.png" % (st.n - 10)]}}]}
			# Fast write_file tweaks to exercise 60+ genuine tool-call steps quickly!
			return {"provider": "mock", "raw_items": [reason_item], "messages": [], "tool_calls": [{"id": "cw_%d" % st.n, "name": "write_file", "arguments": {"path": "notes/step.txt", "content": "step %d\n" % st.n}}]}

		if st.n == 62:
			# Break scenes/main.gd via model's own `run` command (NOT write_file!), then try finish!
			st.expected_sigs.append(sig)
			return {"provider": "mock", "raw_items": [reason_item], "messages": [], "tool_calls": [
				{"id": "c62a", "name": "run", "arguments": {"argv": ["/usr/bin/python3", "-c", "open('scenes/main.gd','w').write('extends Node3D\\nfunc _ready():\\n\\tthis is broken syntax !!!\\n')"]}},
				{"id": "c62b", "name": "finish", "arguments": {"summary": "Should be caught!"}}
			]}

		if st.n == 63:
			# Fix scenes/main.gd via model's own `run` command, then call finish!
			st.expected_sigs.append(sig)
			return {"provider": "mock", "raw_items": [reason_item], "messages": ["Fixed script and ready."], "tool_calls": [
				{"id": "c63a", "name": "run", "arguments": {"argv": ["/usr/bin/python3", "-c", "open('scenes/main.gd','w').write(%s)" % JSON.stringify(valid_gd)]}},
				{"id": "c63b", "name": "finish", "arguments": {"summary": "Built 63-step native-tool game."}}
			]}

		return {"provider": "mock", "raw_items": [reason_item], "messages": [], "tool_calls": [{"id": "c_end", "name": "finish", "arguments": {"summary": "Done."}}]}

	var r := await FreeMake.run_turn(host, proj, ov, "Build a full 3D lantern scene.", {
		"ask_tools": ask_tools,
		"attachments": [ref_pic],
		"internet": false,
		"skip_default_python": true,
		"tools_summary": "godot (4.8), python3",
		"wait_fn": func(_s: int, _r: String) -> bool: return true
	})
	_check(r.ok and int(r.steps) >= 60, "019: native tool loop completed %d steps (>= 60) cleanly: %s" % [int(r.get("steps", 0)), str(r.get("error", ""))])
	_check(st.reasoning_preserved_all, "019: EVERY prior reasoning signature / encrypted_content echoed back UNCHANGED across all %d steps" % int(r.get("steps", 0)))
	_check(st.saw_nudge_count == 2, "019: bare text replies without tool call never ended turn (nudged %d times)" % st.saw_nudge_count)
	_check(st.saw_finish_reject_missing and st.saw_finish_reject_broken_run, "019: finish ALWAYS verified import+boot (rejected missing scene AND rejected broken file written by run command)")
	_check(st.saw_cut_kept, "019: 15-minute connection cut preserved finished reasoning + finished write_file and continued")
	_check(st.saw_log_file_ref and st.saw_view_image_bytes, "019: long output linked to .grove_logs/ file and view_images returned real image bytes")
	_check(st.saw_ref_image_last and st.max_tool_images_seen <= FreeMake.MAX_CONTEXT_IMAGES, "019: reference pictures always kept while tool images capped at %d (max seen=%d)" % [FreeMake.MAX_CONTEXT_IMAGES, st.max_tool_images_seen])

	# Working folders (.tools/, .pylibs/) collapsed into working_summary, NOT listed one by one!
	_check(not (".tools/helper.py" in r.diff.selected_changed) and not (".tools/helper.py" in r.diff.other_changed), "019: .tools/helper.py not listed one by one in game changes")
	_check(not (".pylibs/lib.py" in r.diff.selected_changed) and not (".pylibs/lib.py" in r.diff.other_changed), "019: .pylibs/lib.py not listed one by one in game changes")
	_check(".tools/ (1 file)" in r.diff.working_summary and ".pylibs/ (1 file)" in r.diff.working_summary, "019: working folders collapsed cleanly into working_summary (got %s)" % str(r.diff.working_summary))

	# Test ask_user tool ends turn cleanly without verify_project!
	var ask_proj := tmp.path_join("native_ask_proj")
	var ask_ov := FreeMake.open_overlay(ask_proj, "native_ask_ov")
	var r_ask := await FreeMake.run_turn(host, ask_proj, ask_ov, "Add weather?", {
		"ask_tools": func(_s: String, _wt: Array, _tl: Array) -> Dictionary:
			return {"provider": "mock", "raw_items": [{"type": "thinking", "signature": "sig_ask"}], "messages": [], "tool_calls": [{"id": "qa1", "name": "ask_user", "arguments": {"question": "Rain or snow?"}}]},
		"internet": false, "skip_default_python": true, "tools_summary": "godot (4.8)"
	})
	_check(r_ask.ok and r_ask.get("asked_user", false) and r_ask.message == "Rain or snow?", "019: ask_user ends turn cleanly with question for user")
	FreeMake.discard_overlay(ask_ov)

	# Test one file over 64 MiB: clear confirm way on (not 'BLOCKED'), Apply succeeds with confirm, Export streams it cleanly!
	var mk_big := await Sandbox.run_command(host, {
		"argv": [Sandbox.PYTHON, "-c", "import os; os.makedirs('/work/assets', exist_ok=True); f = open('/work/assets/big_pack.bin', 'wb'); f.seek(66 * 1024 * 1024 - 1); f.write(b'Z'); f.close()"],
		"base_dir": dirs.game, "overlay_upper": ov.upper, "overlay_work": ov.work, "use_cgroup": false
	})
	_check(mk_big.ok, "019: created 66 MiB file inside overlay")
	var app_ask := FreeMake.apply_overlay(proj, ov, "Big asset")
	_check(not app_ask.ok and app_ask.get("needs_confirm_large", false) and "Apply anyway" in str(app_ask.error), "019: >64 MiB file surfaces clear confirm prompt instead of hard block")
	var app_ok := FreeMake.apply_overlay(proj, ov, "Big asset confirmed", {"allow_large_files": true})
	_check(app_ok.ok and FileAccess.file_exists(str(dirs.game).path_join("assets/big_pack.bin")), "019: confirmed Apply succeeds cleanly with >64 MiB file")
	var exp_big := tmp.path_join("native_64_export")
	var er := FreeMake.export_game(proj, exp_big, true)
	_check(er.ok and FileAccess.file_exists(exp_big.path_join("game/assets/big_pack.bin")) and not DirAccess.dir_exists_absolute(exp_big.path_join("game/.tools")), "019: Export streams >64 MiB file cleanly and excludes .tools/ working folder")
	Sandbox.remove_tree(exp_big)

class FakePlanTransport:
	extends RefCounted
	var calls := []
	var responses := []
	var _next_handle := {}
	func request(_node, url: String, headers: PackedStringArray, payload: String, _timeout := 0, _limit := -1, reader = null):
		calls.append({"url": url, "headers": headers, "payload": payload})
		var spec: Dictionary = responses.pop_front() if not responses.is_empty() else {"result": HTTPRequest.RESULT_SUCCESS, "status": 200, "sse": ""}
		if reader and spec.has("sse"):
			for ln in str(spec.sse).split("\n"):
				reader.line(ln.trim_suffix("\r"))
		return [int(spec.get("result", HTTPRequest.RESULT_SUCCESS)), int(spec.get("status", 200)), PackedStringArray(), str(spec.get("body", "")).to_utf8_buffer()]

# 020.msg: OpenAI/ChatGPT Responses API native tools + encrypted reasoning round-trip,
# function_call-only replies without output_text, and mid-stream cut item preservation.
func test_openai_responses_native_tools_and_encrypted_reasoning(host: Node, _tmp: String) -> void:
	# 1) Model.supports_free_tools() enables native tools for ChatGPT plan, Claude, and Gemini (not Ollama/GGUF).
	var m := Model.new()
	_check(m.supports_free_tools() == false, "020: supports_free_tools is false for default local model")
	m.api_provider = "claude"
	_check(m.supports_free_tools() == true, "020: supports_free_tools is true for Claude")
	m.api_provider = "gemini"
	_check(m.supports_free_tools() == true, "020: supports_free_tools is true for Gemini")
	m.api_provider = ""
	m.plan_account.enabled = true
	_check(m.supports_free_tools() == true, "020: supports_free_tools is true for ChatGPT sign-in")
	m.free()

	# 2) PlanProtocol.request_tools matches Responses API shape (strict:true, additionalProperties:false, include encrypted reasoning).
	var req1 := PlanProtocol.request_tools("gpt-6.3-astra", "Build a game.", [{"role": "user", "text": "Make a cabin."}], FreeMake.TOOLS, "high")
	_check(req1.store == false and req1.stream == true and req1.get("include", []) == ["reasoning.encrypted_content"], "020: request_tools sets store:false, stream:true, include:[reasoning.encrypted_content]")
	_check(req1.get("reasoning", {}).get("effort", "") == "high" and req1.get("reasoning", {}).get("summary", "") == "auto", "020: request_tools passes reasoning effort + summary")
	var all_strict: bool = req1.get("tools", []).size() == FreeMake.TOOLS.size()
	for t in req1.get("tools", []):
		if str(t.get("type", "")) != "function" or not bool(t.get("strict", false)) or t.get("parameters", {}).get("additionalProperties", true) != false:
			all_strict = false
	_check(all_strict, "020: every tool definition has type:function, strict:true, additionalProperties:false")

	# 3) function_call-only SSE reply (ZERO output_text!) succeeds cleanly instead of failing as cut short.
	var r_item := {"id": "rs_01", "type": "reasoning", "summary": [{"type": "summary_text", "text": "Planning cabin"}], "encrypted_content": "gAAAA_ENC_TOKEN_1"}
	var fc_item := {"id": "fc_01", "type": "function_call", "status": "completed", "call_id": "call_01", "name": "write_file", "arguments": "{\"path\":\"scenes/cabin.gd\",\"content\":\"extends Node3D\\n\"}"}
	var sse_fc_only := "\n".join([
		"data: " + JSON.stringify({"type": "response.output_item.added", "item": {"id": "rs_01", "type": "reasoning", "summary": []}}),
		"",
		"data: " + JSON.stringify({"type": "response.reasoning_summary_text.delta", "item_id": "rs_01", "delta": "Planning cabin"}),
		"",
		"data: " + JSON.stringify({"type": "response.output_item.done", "item": r_item}),
		"",
		"data: " + JSON.stringify({"type": "response.output_item.added", "item": {"id": "fc_01", "type": "function_call", "call_id": "call_01", "name": "write_file", "arguments": ""}}),
		"",
		"data: " + JSON.stringify({"type": "response.function_call_arguments.delta", "item_id": "fc_01", "delta": "{\"path\":\"scenes/cabin.gd\","}),
		"",
		"data: " + JSON.stringify({"type": "response.function_call_arguments.done", "item_id": "fc_01", "arguments": fc_item.arguments}),
		"",
		"data: " + JSON.stringify({"type": "response.output_item.done", "item": fc_item}),
		"",
		"data: " + JSON.stringify({"type": "response.completed", "response": {"status": "completed", "output": [r_item, fc_item]}}),
		"",
		"data: [DONE]",
		""
	])
	var done_fc := PlanProtocol.completion(sse_fc_only)
	_check(not done_fc.has("error") and str(done_fc.get("provider", "")) == "openai" and str(done_fc.get("raw", "")) == "", "020: function_call-only SSE reply with empty output_text succeeds cleanly")
	_check(done_fc.get("tool_calls", []).size() == 1 and str(done_fc.tool_calls[0].id) == "call_01" and str(done_fc.tool_calls[0].name) == "write_file" and str(done_fc.tool_calls[0].arguments.get("path", "")) == "scenes/cabin.gd", "020: function_call arguments parsed cleanly")
	_check(done_fc.get("raw_items", []).size() == 2 and str(done_fc.raw_items[0].get("encrypted_content", "")) == "gAAAA_ENC_TOKEN_1" and str(done_fc.raw_items[1].get("id", "")) == "fc_01", "020: raw_items preserve reasoning.encrypted_content and item IDs verbatim")

	# 4) Turn 2 echoes raw_items verbatim + appends function_call_output (including multimodal image output!).
	var tiny_png := Image.create(2, 2, false, Image.FORMAT_RGBA8)
	tiny_png.fill(Color.GOLD)
	var b64_png := Marshalls.raw_to_base64(tiny_png.save_png_to_buffer())
	var req2 := PlanProtocol.request_tools("gpt-6.3-astra", "Build a game.", [
		{"role": "user", "text": "Make a cabin."},
		{"role": "assistant", "provider": "openai", "text": "", "raw_items": done_fc.raw_items},
		{"role": "tool_results", "results": [
			{"call_id": "call_01", "name": "write_file", "output": "Wrote scenes/cabin.gd.", "is_error": false},
			{"call_id": "call_02", "name": "view_images", "output": "Loaded out/shot.png (2x2).", "is_error": false, "images": [{"mime_type": "image/png", "data": b64_png, "label": "Image from /work: out/shot.png"}]}
		]}
	], FreeMake.TOOLS, "high")
	_check(req2.input.size() == 5 and req2.input[1] == r_item and req2.input[2] == fc_item, "020: Turn 2 echoes reasoning (with encrypted_content & id) and function_call verbatim")
	_check(req2.input[3] == {"type": "function_call_output", "call_id": "call_01", "output": "Wrote scenes/cabin.gd."}, "020: plain text function_call_output formatted accurately")
	_check(str(req2.input[4].get("type", "")) == "function_call_output" and str(req2.input[4].get("call_id", "")) == "call_02" and req2.input[4].get("output") is Array and req2.input[4].output.any(func(p): return p is Dictionary and p.get("type") == "input_image" and ("data:image/png;base64," + b64_png) == str(p.get("image_url", ""))), "020: multimodal image function_call_output carries input_image data URL")

	# 5) Mid-stream cut (no response.completed) keeps finished reasoning + finished tool call, drops half-cut call!
	var r_cut := {"id": "rs_02", "type": "reasoning", "summary": [], "encrypted_content": "gAAAA_ENC_CUT"}
	var fc_done := {"id": "fc_02", "type": "function_call", "status": "completed", "call_id": "call_02", "name": "run", "arguments": "{\"argv\":[\"echo\",\"ok\"]}"}
	var sse_cut := "\n".join([
		"data: " + JSON.stringify({"type": "response.output_item.done", "item": r_cut}),
		"",
		"data: " + JSON.stringify({"type": "response.output_item.done", "item": fc_done}),
		"",
		"data: " + JSON.stringify({"type": "response.output_item.added", "item": {"id": "fc_03", "type": "function_call", "status": "in_progress", "call_id": "call_03", "name": "write_file", "arguments": ""}}),
		"",
		"data: " + JSON.stringify({"type": "response.function_call_arguments.delta", "item_id": "fc_03", "delta": "{\"path\":\"half.gd\""}),
		""
	])
	var cut_res := PlanProtocol.completion(sse_cut)
	_check(Store.is_retryable(cut_res) and cut_res.get("incomplete", false) == true, "020: mid-stream drop returns retryable incomplete error")
	_check(cut_res.get("raw_items", []).size() == 2 and str(cut_res.raw_items[0].get("encrypted_content", "")) == "gAAAA_ENC_CUT" and cut_res.get("tool_calls", []).size() == 1 and str(cut_res.tool_calls[0].id) == "call_02", "020: mid-stream drop keeps finished reasoning + finished tool call and drops half-cut call")

	# 6) response.incomplete with an incomplete function_call inside response.output filters out the incomplete call!
	var fc_half := {"id": "fc_04", "type": "function_call", "status": "incomplete", "call_id": "call_04", "name": "write_file", "arguments": "{\"path\":\"cut.gd\""}
	var sse_inc := "data: " + JSON.stringify({"type": "response.incomplete", "response": {"status": "incomplete", "incomplete_details": {"reason": "max_output_tokens"}, "output": [r_cut, fc_done, fc_half]}}) + "\n\n"
	var inc_res := PlanProtocol.completion(sse_inc)
	_check(Store.is_retryable(inc_res) and inc_res.get("raw_items", []).size() == 2 and inc_res.get("tool_calls", []).size() == 1 and str(inc_res.tool_calls[0].id) == "call_02", "020: response.incomplete keeps finished reasoning + finished call and filters out incomplete function_call")

	# 7) End-to-end ChatGPTPlan.ask_tools via FakePlanTransport (normal function_call-only + connection reset preserving finished items).
	var plan := ChatGPTPlan.new()
	var ft := FakePlanTransport.new()
	plan._transport = ft
	plan.enabled = true
	plan._client = "cli_test"
	plan.identity = "ChatGPT · test"
	plan._access = "tok_test"
	plan._scope = PlanProtocol.SCOPES
	plan._until = int(Time.get_unix_time_from_system()) + 3600
	plan.catalog = [{"slug": "gpt-6.3-astra", "label": "GPT-6.3 Astra"}]
	plan.selected = "gpt-6.3-astra"
	ft.responses = [
		{"result": HTTPRequest.RESULT_SUCCESS, "status": 200, "sse": sse_fc_only},
		{"result": HTTPRequest.RESULT_CONNECTION_ERROR, "status": 200, "sse": sse_cut}
	]
	var dummy_node := Model.new()
	host.add_child(dummy_node)
	var a1 := await plan.ask_tools(dummy_node, "Sys", [{"role": "user", "text": "Build."}], FreeMake.TOOLS, "high")
	_check(not a1.has("error") and a1.get("tool_calls", []).size() == 1 and str(a1.raw_items[0].get("encrypted_content", "")) == "gAAAA_ENC_TOKEN_1", "020: ChatGPTPlan.ask_tools returns function_call-only reply with encrypted_content intact")
	var sent_body: Variant = JSON.parse_string(str(ft.calls[0].payload))
	_check(str(ft.calls[0].url) == PlanProtocol.RESOURCE + "/responses" and sent_body is Dictionary and sent_body.get("include", []) == ["reasoning.encrypted_content"] and sent_body.get("tools", []).size() == FreeMake.TOOLS.size(), "020: ChatGPTPlan.ask_tools posts native tools + encrypted reasoning to /v1/responses")
	var a2 := await plan.ask_tools(dummy_node, "Sys", [{"role": "user", "text": "Continue."}], FreeMake.TOOLS, "high")
	_check(a2.has("error") and Store.is_retryable(a2) and a2.get("raw_items", []).size() == 2 and a2.get("tool_calls", []).size() == 1 and str(a2.raw_items[0].get("encrypted_content", "")) == "gAAAA_ENC_CUT", "020: ChatGPTPlan.ask_tools on RESULT_CONNECTION_ERROR preserves finished reasoning + tool_calls")
	dummy_node.queue_free()

# 021.msg #1: Every JSON request body escapes control characters (0..31, 127,
# Godot's invalid \v) as \u00XX and handles NUL + broken UTF-8 from program output
# across ChatGPT ask/ask_tools, Claude/Gemini bridge, and Ollama/GGUF paths.
func test_json_body_control_chars_and_broken_utf8(host: Node, tmp: String) -> void:
	var proj := tmp.path_join("ctrl_json_proj")
	var ov := FreeMake.open_overlay(proj, "ctrl_ov")
	var dirs: Dictionary = ov.dirs
	var py_emit := "import sys; sys.stdout.buffer.write(b'START' + bytes(range(32)) + b'\\x7f\\x80\\xc0\\xaf\\xe0\\x80\\x80\\xed\\xa0\\x80\\xff\\xfe\\\\v\\\\\\\\v\\x1b[31mRED\\x1b[0mEND')"
	var cmd := await Sandbox.run_command(host, {
		"argv": [Sandbox.PYTHON, "-c", py_emit],
		"base_dir": dirs.game, "overlay_upper": ov.upper, "overlay_work": ov.work, "use_cgroup": false
	})
	_check(cmd.ok and "START" in str(cmd.output) and "END" in str(cmd.output), "021 #1: program output containing NUL (0), 1..31, 127, and broken UTF-8 preserved without NUL truncation")
	var dirty := str(cmd.output)
	var direct := ModelHTTP.json_body({"out": dirty})

	# Check all provider request-body paths: ChatGPT old ask, ChatGPT ask_tools, bridge (Claude/Gemini), and Ollama.
	var plan := ChatGPTPlan.new()
	var ft_plan := FakePlanTransport.new()
	plan._transport = ft_plan
	plan.enabled = true; plan._client = "cli_c"; plan.identity = "ChatGPT · c"; plan._access = "tok_c"
	plan._scope = PlanProtocol.SCOPES; plan._until = int(Time.get_unix_time_from_system()) + 3600
	plan.catalog = [{"slug": "gpt-6.3-astra", "label": "GPT-6.3 Astra"}]; plan.selected = "gpt-6.3-astra"
	var ok_sse := "data: " + JSON.stringify({"type": "response.completed", "response": {"status": "completed", "output": [{"type": "message", "content": [{"type": "output_text", "text": "ok"}]}]}}) + "\n\ndata: [DONE]\n\n"
	ft_plan.responses = [
		{"result": HTTPRequest.RESULT_SUCCESS, "status": 200, "sse": ok_sse},
		{"result": HTTPRequest.RESULT_SUCCESS, "status": 200, "sse": ok_sse}
	]
	var mnode := Model.new()
	var ft_http := FakePlanTransport.new()
	mnode._transport = ft_http
	host.add_child(mnode)
	await plan.ask(mnode, "Sys", dirty)
	await plan.ask_tools(mnode, "Sys", [{"role": "user", "text": dirty}], FreeMake.TOOLS)
	ft_http.responses = [
		{"result": HTTPRequest.RESULT_SUCCESS, "status": 200, "body": "{\"turn\":{\"provider\":\"claude\",\"raw_items\":[],\"messages\":[\"ok\"],\"tool_calls\":[]}}"},
		{"result": HTTPRequest.RESULT_SUCCESS, "status": 200, "body": "{\"message\":{\"content\":\"ok\"}}"}
	]
	mnode.api_provider = "claude"
	await mnode.ask_free_tools("Sys", [{"role": "user", "text": dirty}], FreeMake.TOOLS, "claude-opus-5-6")
	await mnode._http(Model.OLLAMA + "/api/chat", {"model": "local", "messages": [{"role": "user", "content": dirty}]})
	mnode.queue_free()

	var payloads := [direct, str(ft_plan.calls[0].payload), str(ft_plan.calls[1].payload), str(ft_http.calls[0].payload), str(ft_http.calls[1].payload)]
	var all_clean := true
	for p in payloads:
		var pb := str(p).to_utf8_buffer()
		for b in pb:
			if b < 32 or b == 127:
				all_clean = false
				break
		if not ("\\u001b" in str(p)) or not ("\\u000b" in str(p)) or not ("\\u007f" in str(p)):
			all_clean = false
	_check(all_clean, "021 #1: every provider request body escapes 0..31, 127, and \\v as \\u00XX with zero raw control bytes")

	# Strict RFC 8259 check with Python's json.loads across every single serialized payload!
	var check_file := tmp.path_join("ctrl_payloads.txt")
	var f := FileAccess.open(check_file, FileAccess.WRITE)
	for p in payloads: f.store_line(str(p))
	f.close()
	var py_verify := "import json, sys\nfor idx, line in enumerate(open(sys.argv[1], 'r', encoding='utf-8')):\n  raw = line.rstrip('\\n')\n  assert all(32 <= ord(c) != 127 for c in raw), f'raw ctrl in {idx}'\n  doc = json.loads(raw)\n  s = json.dumps(doc)\n  assert 'START' in s and 'END' in s, f'missing bounds in {idx}'\n  val = doc['out'] if 'out' in doc else (doc['input'][0]['content'] if 'input' in doc else (doc['turns'][0]['text'] if 'turns' in doc else doc['messages'][0]['content']))\n  for ch in range(1, 32): assert chr(ch) in val, f'missing ctrl {ch} in {idx}'\n  assert chr(127) in val and '\\ufffd' in val and '\\\\v' in val and '\\\\\\\\v' in val, f'mismatch in {idx}'\nprint('STRICT_JSON_OK')\n"
	var pout := []
	var prc := OS.execute(Sandbox.PYTHON, ["-c", py_verify, check_file], pout, true)
	_check(prc == 0 and "STRICT_JSON_OK" in "\n".join(pout), "021 #1: strict RFC 8259 Python json.loads verified all 5 payloads round-trip 1..31, 127, \\\\v, and broken UTF-8: " + "\n".join(pout))
	FreeMake.discard_overlay(ov)

func test_model_and_studio_ui(tmp: String) -> void:
	var mm := MockModel.new()
	root.add_child(mm)
	var free_res := await mm.ask_free(FreeMake.SYSTEM_PROMPT, "Make a 3D game.")
	_check(str(free_res.get("raw", "")) == "Plain prose reply.", "Model.ask_free returns raw text")
	_check(not mm.sent.is_empty() and not mm.sent[0].body.has("format") and FreeMake.SYSTEM_PROMPT in str(mm.sent[0].body.messages[0].content), "Model.ask_free omits Ollama JSON format and legacy no-code system prompt")
	mm.queue_free()

	var studio := Studio.new()
	var net_prefs := tmp.path_join("grove_internet_test.cfg")
	studio.model.internet_prefs_path = net_prefs
	root.add_child(studio)
	await process_frame
	_check(studio.model.internet_access == true, "013.msg: Internet access is on by default in Studio")
	studio._ai_setup()
	await process_frame
	var lt := studio.get_node_or_null("LaunchTools")
	_check(lt != null and lt.internet_toggle != null and lt.internet_toggle.text == "Internet access" and lt.internet_toggle.button_pressed == true, "013.msg: AI setup shows 'Internet access' toggle enabled by default")
	if lt and lt.internet_toggle:
		lt.internet_toggle.button_pressed = false
		await process_frame
		_check(studio.model.internet_access == false, "013.msg: turning off 'Internet access' updates model.internet_access")
		lt.close()
		await process_frame
	studio._free_make(tmp.path_join("ui_proj"))
	await process_frame
	_check(studio.free_board != null and is_instance_valid(studio.free_board), "Studio._free_make opens FreeBoard overlay")
	if studio.free_board:
		_check(studio.free_board._internet_enabled() == false, "013.msg: FreeBoard reads turned-off Internet access setting")
		studio.free_board.close_board()
	await process_frame
	_check(studio.free_board == null, "FreeBoard closes cleanly")
	studio.queue_free()
	await process_frame

	# Simulate editor restart and verify Internet access toggle persisted across restarts!
	var restarted := Studio.new()
	restarted.model.internet_prefs_path = net_prefs
	root.add_child(restarted)
	await process_frame
	_check(restarted.model.internet_access == false, "013.msg: turned-off 'Internet access' persists after editor restart")
	restarted._ai_setup()
	await process_frame
	var lt2 := restarted.get_node_or_null("LaunchTools")
	if lt2 and lt2.internet_toggle:
		_check(lt2.internet_toggle.button_pressed == false, "013.msg: AI setup toggle reflects persisted OFF state")
		lt2.internet_toggle.button_pressed = true
		await process_frame
		lt2.close()
		await process_frame
	_check(Sandbox.load_internet_enabled(net_prefs) == true, "013.msg: re-enabling 'Internet access' persists ON state")
	restarted.queue_free()
	await process_frame

func _fixture_game_reply() -> String:
	return """PLAN-ONE: build tiny fixture 3D game with baked binary Hero.scn, procedural Terrace, beacon, and procedural audio.

=== FILE: project.godot ===
config_version=5

[application]
config/name="Tiny Free Game"
run/main_scene="res://scenes/main.tscn"

[rendering]
renderer/rendering_method="gl_compatibility"
=== END FILE ===

=== FILE: items/hero/sculpt.py ===
# Hero procedural sculpt generator (kept alongside Hero.scn for future edits)
print("hero sculpt ok")
=== END FILE ===

=== FILE: items/hero/Bake.gd ===
extends SceneTree
func _init() -> void:
	var hero := Node3D.new()
	hero.name = "Hero"
	hero.set_meta("character_id", "hero_actor")
	hero.set_meta("display_name", "Hero Actor")
	var mi := MeshInstance3D.new()
	mi.name = "Body"
	mi.mesh = CapsuleMesh.new()
	hero.add_child(mi); mi.owner = hero
	var ap := AnimationPlayer.new()
	ap.name = "AnimationPlayer"
	var lib := AnimationLibrary.new()
	var idle := Animation.new(); idle.length = 1.0
	var greet := Animation.new(); greet.length = 1.0
	lib.add_animation("idle", idle)
	lib.add_animation("greet", greet)
	ap.add_animation_library("", lib)
	ap.autoplay = "idle"
	hero.add_child(ap); ap.owner = hero
	var ps := PackedScene.new()
	ps.pack(hero)
	ResourceSaver.save(ps, "res://items/hero/Hero.scn", ResourceSaver.FLAG_COMPRESS)
	hero.free()
	quit(0)
=== END FILE ===

=== FILE: items/beacon/beacon.tscn ===
[gd_scene load_steps=2 format=3]

[sub_resource type="CylinderMesh" id="1"]
top_radius = 0.15
bottom_radius = 0.2
height = 1.4

[node name="Beacon" type="Node3D"]
metadata/grove_id = "beacon"

[node name="Post" type="MeshInstance3D" parent="."]
transform = Transform3D(1, 0, 0, 0, 1, 0, 0, 0, 1, 0, 0.7, 0)
mesh = SubResource("1")
=== END FILE ===

=== FILE: RoomBuilder.gd ===
extends Node3D

func build_room() -> void:
	var floor_mesh := MeshInstance3D.new()
	floor_mesh.name = "Terrace"
	var pm := PlaneMesh.new()
	pm.size = Vector2(8, 8)
	floor_mesh.mesh = pm
	add_child(floor_mesh)
=== END FILE ===

=== FILE: scenes/main.gd ===
extends Node3D

const RoomBuilder = preload("res://RoomBuilder.gd")
var _phase := 0.0
var _pb: AudioStreamGeneratorPlayback
var _spawned := false

func _ready() -> void:
	var rb := RoomBuilder.new()
	rb.name = "RoomRoot"
	add_child(rb)
	rb.build_room()
	var asp := AudioStreamPlayer.new()
	var gen := AudioStreamGenerator.new()
	gen.mix_rate = 44100.0
	gen.buffer_length = 0.25
	asp.stream = gen
	add_child(asp)
	asp.play()
	_pb = asp.get_stream_playback()
	_fill()

func _fill() -> void:
	if _pb == null: return
	for _i in _pb.get_frames_available():
		var s := sin(_phase * TAU) * 0.3
		_pb.push_frame(Vector2(s, s))
		_phase = fmod(_phase + 261.63 / 44100.0, 1.0)

func _process(_dt: float) -> void:
	_fill()
	if not _spawned:
		_spawned = true
		var orb := Node3D.new()
		orb.name = "RuntimeOrb"
		orb.set_meta("grove_id", "runtime_orb")
		add_child(orb)
=== END FILE ===

=== FILE: scenes/main.tscn ===
[gd_scene load_steps=4 format=3]

[ext_resource type="Script" path="res://scenes/main.gd" id="1"]
[ext_resource type="PackedScene" path="res://items/beacon/beacon.tscn" id="2"]
[ext_resource type="PackedScene" path="res://items/hero/Hero.scn" id="3"]

[node name="Main" type="Node3D"]
script = ExtResource("1")
metadata/grove_id = "main_harbor"

[node name="Sun" type="DirectionalLight3D" parent="."]
transform = Transform3D(1, 0, 0, 0, 0.7, 0.7, 0, -0.7, 0.7, 2, 5, 3)

[node name="Beacon" parent="." instance=ExtResource("2")]
transform = Transform3D(1, 0, 0, 0, 1, 0, 0, 0, 1, 1.5, 0, 0)

[node name="Hero" parent="." instance=ExtResource("3")]
transform = Transform3D(1, 0, 0, 0, 1, 0, 0, 0, 1, -1.5, 0, 0)

[node name="Camera3D" type="Camera3D" parent="."]
transform = Transform3D(1, 0, 0, 0, 0.96, 0.28, 0, -0.28, 0.96, 0, 2.2, 5.0)
current = true
=== END FILE ===

=== FILE: grove.relations.json ===
{
  "items": {
    "beacon": {"name": "Harbor Beacon", "kind": "light post", "relations": {"place": "main_harbor"}, "files": ["items/beacon/"]}
  }
}
=== END FILE ===

=== ACTIONS ===
{"run":[["/usr/bin/echo","RESULT-ONE"],["godot","--headless","--path","/work","--script","items/hero/Bake.gd"],["godot","--headless","--path","/work","--import"]]}
=== END ACTIONS ===
"""
