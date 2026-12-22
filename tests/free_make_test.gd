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

# Scan /proc directly in GDScript (never invoking /bin/sh or matching pgrep itself).
func _proc_exists_with_tag(tag: String) -> bool:
	var my_pid := str(OS.get_process_id())
	var d := DirAccess.open("/proc")
	if d == null: return false
	for entry in d.get_directories():
		if not entry.is_valid_int() or entry == my_pid: continue
		var cmd_path := "/proc/%s/cmdline" % entry
		if not FileAccess.file_exists(cmd_path): continue
		var raw := FileAccess.get_file_as_bytes(cmd_path)
		if raw.is_empty(): continue
		var s := raw.get_string_from_utf8()
		if tag in s:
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
	await test_fetch_and_wheels(host, tmp)
	test_parse_and_safe_decode()
	await test_model_memory_summary_scripts_and_play(host, tmp)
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
host_file, repo_dir = sys.argv[1], sys.argv[2]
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
print(json.dumps({
    'host_file_visible': os.path.exists(host_file),
    'repo_visible': os.path.exists(repo_dir),
    'secret_env': os.environ.get('GROVE_HOST_SECRET_ENV', ''),
    'net_ext': net_ext,
    'net_lo': net_lo,
    'card1_present': os.path.exists('/dev/dri/card1'),
    'cwd': os.getcwd()
}))
"""
	var iso := await Sandbox.run_command(host, {
		"argv": [Sandbox.PYTHON, "-c", py_iso, host_secret_file, ProjectSettings.globalize_path("res://")],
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
{"run":[["/bin/ln","-sfn","%s","/work/leak_show.png"]],"shot":{"scene":"main.tscn","frames":4},"show":["leak_show.png"]}
=== END ACTIONS ===
""" % [secret_path, secret_path]}
		return {"raw": "Done checking."}

	var res := await FreeMake.run_turn(host, proj, ov, "render and show", {
		"ask": ask_atk2,
		"skip_default_python": true,
		"tools_summary": "godot (4.8)"
	})
	_check(res.ok, "attack 2 run_turn completed")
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

# Attack C: 400 MB sparse file amplification blocked before Apply + disk-space floor stops box.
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
	_check(not app.ok and "oversized" in str(app.error).to_lower(), "attack C: apply_overlay refused 400 MB sparse file before writing anything")
	_check(not FileAccess.file_exists(str(dirs.game).path_join("claims.bin")), "attack C: 0 bytes written to game/ on refused sparse Apply")
	FreeMake.discard_overlay(ov)

	# Disk-space floor stops a running box immediately when free space is below the floor.
	var avail_now := Sandbox.free_disk_bytes(tmp)
	_check(avail_now > 0, "attack C: free_disk_bytes reported available host disk space")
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

# Attack 5 & Point 7b/7c: GPU-only PCI sysfs (no MAC/other serials) + real GPU + screen from a shell script!
func test_attack_sysfs_hardware_leak_and_real_gpu(host: Node, tmp: String) -> void:
	var work := tmp.path_join("atk5_work")
	DirAccess.make_dir_recursive_absolute(work)
	var py_sys := """
import json, os
pci_dirs = sorted(os.listdir('/sys/devices/pci0000:00')) if os.path.isdir('/sys/devices/pci0000:00') else []
char_devs = sorted(os.listdir('/sys/dev/char')) if os.path.isdir('/sys/dev/char') else []
print(json.dumps({
    'pci_dirs': pci_dirs,
    'char_devs': char_devs,
    'net_class': os.path.exists('/sys/class/net'),
    'card1': os.path.exists('/dev/dri/card1')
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

	# Point 7b & 7c: Run a non-godot shell script inside run_turn; verify WAYLAND_DISPLAY is set AND real GPU renders (not llvmpipe)!
	if not Sandbox._gpu_sysfs_info().is_empty():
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
renderer/rendering_method="gl_compatibility"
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
/opt/grove/godot --path /work --script /work/probe_gpu.gd --display-driver wayland --accessibility-driver dummy --rendering-driver opengl3 --max-fps 30 --audio-driver Dummy --quit-after 4
=== END FILE ===
=== ACTIONS ===
{"run":[["/bin/sh","go_gpu.sh"]]}
=== END ACTIONS ===
"""}
			for line in prompt.split("\n"):
				if "WL_ENV=wayland-0" in line: gpu_out.saw_wayland = true
				if "ADAPTER_LINE=" in line: gpu_out.adapter = line.get_slice("ADAPTER_LINE=", 1).strip_edges()
			return {"raw": "Checked GPU from shell script."}
		var gr := await FreeMake.run_turn(host, gproj, gov, "check gpu via shell script", {
			"ask": ask_gpu, "skip_default_python": true, "tools_summary": "godot (4.8)"
		})
		_check(gr.ok and gpu_out.saw_wayland, "point 7c: non-godot shell script received private WAYLAND_DISPLAY")
		_check(not gpu_out.adapter.is_empty() and not ("llvmpipe" in gpu_out.adapter.to_lower()), "point 7b: private screen uses real hardware GPU, not llvmpipe (got %s)" % gpu_out.adapter)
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

func test_fetch_and_wheels(host: Node, tmp: String) -> void:
	for bad_url in [
		"http://example.com/a.png", "file:///etc/passwd",
		"https://user:pass@example.com/a.png", "https://example.com:8443/a.png",
		"https://localhost/a.png", "https://printer.local/a.png"
	]:
		_check(not Fetch.parse_https_url(bad_url).ok, "parse_https_url rejects " + bad_url)
	for priv_ip in [
		"127.0.0.1", "10.0.0.1", "172.16.5.1", "192.168.1.20", "169.254.169.254",
		"0.0.0.0", "100.64.0.1", "::1", "::", "fc00::1", "fe80::1", "::ffff:127.0.0.1"
	]:
		_check(not Fetch.is_public_ip(priv_ip), "is_public_ip rejects " + priv_ip)
	_check(Fetch.is_public_ip("93.184.216.34") and Fetch.is_public_ip("2606:2800:220:1::1"), "is_public_ip accepts public IPv4/IPv6")

	var mock_resolver := func(h: String) -> Array:
		if h == "bad.example": return ["127.0.0.1"]
		return ["93.184.216.34"]
	var mock_transport := func(parsed: Dictionary, _ip: String) -> Dictionary:
		if parsed.host == "redir-safe.example":
			return {"ok": true, "status": 302, "location": "https://cdn.example/final.txt", "content_type": "", "bytes": PackedByteArray()}
		if parsed.host == "redir-ssrf.example":
			return {"ok": true, "status": 302, "location": "https://127.0.0.1/secret", "content_type": "", "bytes": PackedByteArray()}
		if parsed.host == "redir-http.example":
			return {"ok": true, "status": 302, "location": "http://cdn.example/plain", "content_type": "", "bytes": PackedByteArray()}
		return {"ok": true, "status": 200, "location": "", "content_type": "text/plain", "bytes": "asset-payload".to_utf8_buffer()}

	var dl_work := tmp.path_join("dl_work")
	DirAccess.make_dir_recursive_absolute(dl_work)
	var ledger := tmp.path_join("downloads.json")
	var ok_dl := await Fetch.fetch_to_work(host, dl_work, {"url": "https://redir-safe.example/start", "as": "sample.txt", "license": "CC0 1.0"}, ledger, {"resolver": mock_resolver, "transport": mock_transport})
	_check(ok_dl.ok and ok_dl.entry.final_url == "https://cdn.example/final.txt", "safe HTTPS redirect fetched and recorded final_url")
	_check(ok_dl.entry.license_verified == false and "CC0 1.0" in ok_dl.entry.license, "download license marked unverified")
	_check("unverified" in Fetch.credits_text(ledger).to_lower(), "credits_text marks licenses unverified")
	_check(not (await Fetch.fetch_to_work(host, dl_work, {"url": "https://redir-ssrf.example/a", "as": "x.txt"}, ledger, {"resolver": mock_resolver, "transport": mock_transport})).ok, "redirect to 127.0.0.1 blocked")
	_check(not (await Fetch.fetch_to_work(host, dl_work, {"url": "https://redir-http.example/a", "as": "y.txt"}, ledger, {"resolver": mock_resolver, "transport": mock_transport})).ok, "redirect downgrade to http:// blocked")
	_check(not (await Fetch.fetch_to_work(host, dl_work, {"url": "https://bad.example/a", "as": "z.txt"}, ledger, {"resolver": mock_resolver, "transport": mock_transport})).ok, "hostname resolving to 127.0.0.1 blocked")

	var fake_urls := [
		{"packagetype": "sdist", "filename": "demo-1.0.tar.gz", "url": "https://pypi.example/sdist"},
		{"packagetype": "bdist_wheel", "filename": "demo-1.0-cp314-cp314-macosx_14_0_x86_64.whl", "url": "https://pypi.example/mac"},
		{"packagetype": "bdist_wheel", "filename": "demo-1.0-cp314-cp314-win_amd64.whl", "url": "https://pypi.example/win"},
		{"packagetype": "bdist_wheel", "filename": "demo-1.0-cp314-cp314-musllinux_1_2_x86_64.whl", "url": "https://pypi.example/musl"},
		{"packagetype": "bdist_wheel", "filename": "demo-1.0-cp314-cp314-manylinux_2_27_x86_64.whl", "url": "https://pypi.example/linux-gil"},
		{"packagetype": "bdist_wheel", "filename": "demo-1.0-cp314-cp314t-manylinux_2_27_x86_64.whl", "url": "https://pypi.example/linux-ft"}
	]
	var picked := Fetch._pick_wheel(fake_urls, "cp314", "cp314", "x86_64")
	_check(str(picked.get("url", "")) == "https://pypi.example/linux-gil", "_pick_wheel selects exact cp314-cp314 manylinux wheel over cp314t/mac/win/sdist")
	_check(Fetch._pick_wheel([{"packagetype": "sdist", "filename": "x-1.0.tar.gz"}], "cp314", "cp314", "x86_64").is_empty(), "_pick_wheel refuses sdist-only packages")

	var tools_py := tmp.path_join("tools_py")
	var good_whl := tmp.path_join("good.whl")
	var slip_whl := tmp.path_join("slip.whl")
	var zp := ZIPPacker.new(); zp.open(good_whl); zp.start_file("grove_demo_pkg/__init__.py"); zp.write_file("VALUE = 42\n".to_utf8_buffer()); zp.close_file(); zp.close()
	var unpack_ok := Fetch.unpack_wheel_bytes(FileAccess.get_file_as_bytes(good_whl), tools_py)
	_check(unpack_ok.ok and unpack_ok.files == 1, "unpack_wheel_bytes extracted valid wheel")
	var py_imp := await Sandbox.run_command(host, {
		"argv": [Sandbox.PYTHON, "-c", "import grove_demo_pkg; print(grove_demo_pkg.VALUE)"],
		"work_dir": dl_work, "tools_py_dir": tools_py, "use_cgroup": false
	})
	_check(py_imp.ok and str(py_imp.output).strip_edges() == "42", "unpacked wheel imports cleanly inside bwrap via /opt/grove/py without $HOME")

	var zp2 := ZIPPacker.new(); zp2.open(slip_whl); zp2.start_file("../escape_wheel.py"); zp2.write_file("pwn = True\n".to_utf8_buffer()); zp2.close_file(); zp2.close()
	var unpack_bad := Fetch.unpack_wheel_bytes(FileAccess.get_file_as_bytes(slip_whl), tools_py)
	_check(not unpack_bad.ok and not FileAccess.file_exists(tmp.path_join("escape_wheel.py")), "unpack_wheel_bytes rejects zip-slip ../ entries")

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
	var st := {"n": 0, "step3_saw_plan": false, "step3_saw_result": false, "step3_saw_img": false, "saw_perf": false}
	var mock_build := func(_sys: String, prompt: String, images: Array) -> Dictionary:
		st.n += 1
		if st.n == 1:
			return {"raw": _fixture_game_reply()}
		if st.n == 2:
			return {"raw": "PLAN-TWO: taking a preview shot now.\n=== ACTIONS ===\n{\"shot\":{\"scene\":\"scenes/main.tscn\",\"frames\":6}}\n=== END ACTIONS ==="}
		st.step3_saw_plan = "PLAN-ONE" in prompt
		st.step3_saw_result = "RESULT-ONE" in prompt
		st.step3_saw_img = not images.is_empty()
		st.saw_perf = ("FPS" in prompt and "triangles" in prompt)
		return {"raw": "Built tiny test harbor with baked binary Hero.scn (idle/greet), procedural Terrace from RoomBuilder.gd, beacon, and audio."}

	var r1 := await FreeMake.run_turn(host, proj, ov1, "Build a tiny 3D test game.", {
		"ask": mock_build,
		"skip_default_python": true,
		"tools_summary": "godot (4.8), python3 (stdlib)"
	})
	_check(r1.ok, "initial multi-step run_turn succeeded: " + str(r1.get("error", "")))
	_check(st.step3_saw_plan and st.step3_saw_result and st.step3_saw_img, "point 7a: step 3 still sees step 1 plan (PLAN-ONE), step 1 result (RESULT-ONE), and pictures")
	_check(st.saw_perf, "model received FPS and triangle count after shot")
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

	# 4) Back-and-forth chat edit with sent_view (auto before/after replay) + diff separation + concurrent overlays + Undo/Redo + Export gate!
	var before_beacon := FileAccess.get_file_as_string(str(dirs.game).path_join("items/beacon/beacon.tscn"))
	var ov_a := FreeMake.open_overlay(proj, "ov_a")
	var ov_b := FreeMake.open_overlay(proj, "ov_b")
	var ov_clash := FreeMake.open_overlay(proj, "ov_clash")

	var saw_view := {"n": 0, "ok": false, "saw_before_after": false}
	var edit_beacon := func(_sys: String, prompt: String, images: Array) -> Dictionary:
		saw_view.n += 1
		if saw_view.n == 1:
			for im in images:
				if "editor view" in str(im.get("label", "")).to_lower(): saw_view.ok = true
			_check("beacon" in prompt, "prompt includes selected item context")
			return {"raw": "Updated beacon height.\n=== FILE: items/beacon/beacon.tscn ===\n" + before_beacon.replace("height = 1.4", "height = 2.6") + "=== END FILE ===\n"}
		var has_b := false
		var has_a := false
		for im in images:
			var l := str(im.get("label", "")).to_lower()
			if l.begins_with("before"): has_b = true
			if l.begins_with("after"): has_a = true
		saw_view.saw_before_after = has_b and has_a and ("FPS" in prompt and "triangles" in prompt)
		return {"raw": "Verified before vs after from your exact angle — beacon is now taller."}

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
	_check(saw_view.saw_before_after and not r2.get("before_after", {}).is_empty(), "sent_view automatically replayed exact camera/moment and gave before+after + FPS/tris to model and user")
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

func test_model_and_studio_ui(tmp: String) -> void:
	var mm := MockModel.new()
	root.add_child(mm)
	var free_res := await mm.ask_free(FreeMake.SYSTEM_PROMPT, "Make a 3D game.")
	_check(str(free_res.get("raw", "")) == "Plain prose reply.", "Model.ask_free returns raw text")
	_check(not mm.sent.is_empty() and not mm.sent[0].body.has("format") and FreeMake.SYSTEM_PROMPT in str(mm.sent[0].body.messages[0].content), "Model.ask_free omits Ollama JSON format and legacy no-code system prompt")
	mm.queue_free()

	var studio := Studio.new()
	root.add_child(studio)
	await process_frame
	studio._free_make(tmp.path_join("ui_proj"))
	await process_frame
	_check(studio.free_board != null and is_instance_valid(studio.free_board), "Studio._free_make opens FreeBoard overlay")
	if studio.free_board:
		studio.free_board.close_board()
	await process_frame
	_check(studio.free_board == null, "FreeBoard closes cleanly")
	studio.queue_free()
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
