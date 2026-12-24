@tool
extends RefCounted
## Persistent sandboxed 3D editor view for whole-game free-making.
## Keeps at most ONE closed bwrap Godot process + ONE private headless Wayland
## display alive per FreeBoard. Commands go in over execute_with_pipe stdin;
## raw RGB8 frames + var_to_bytes(false) metadata come out via the existing
## sandbox home_dir (/home/sandbox), validated strictly through BoxIO.
## Draws 0 GPU frames while idle; stops both bwrap and private display when
## hidden, during Play, or on close/predelete.

signal frame_ready(info: Dictionary)
signal crisp_png_ready(bytes: PackedByteArray)
signal load_failed(reason: String, info: Dictionary)

const BoxIO = preload("res://addons/grove/box_io.gd")
const Sandbox = preload("res://addons/grove/sandbox.gd")
const Index = preload("res://addons/grove/free_index.gd")
const FreeWatch = preload("res://addons/grove/free_watch.gd")

const RAW_MAGIC := 0x47525646 # "GRVF"
const RAW_HEADER_BYTES := 16
const CRISP_W := 1280
const CRISP_H := 720
const MOVE_W := 896
const MOVE_H := 504
const FAST_W := 640
const FAST_H := 360
const MAX_MOVE_IN_FLIGHT := 2
const SHARPEN_DELAY_MS := 120
const WARM_STARTUP_TIMEOUT_MS := 25000
const COLD_STARTUP_TIMEOUT_MS := 40000
const FRAME_RESPONSE_TIMEOUT_MS := 10000
const MAX_LINE_BYTES := 16384
const MAX_TAIL_BYTES := 16384

var _host: Node
var _disp := {}
var _starting_display := false
var _proc := {}
var _reload_gen := 0
var _loading := false
var _load_started_ms := 0
var _load_timeout_ms := WARM_STARTUP_TIMEOUT_MS
var _current_spec := {}
var _last_good_spec := {}
var _active_owned_snap := ""
var _last_good_owned_snap := ""
var _suspended := false
var _disposed := false

var _seq := 0
var _in_flight_seq := -1
var _in_flight_sent_ms := 0
var _in_flight_times := {} # seq -> sent_ms (up to MAX_MOVE_IN_FLIGHT while moving)
var _in_flight_is_crisp := false
var _last_move_rx_ms := 0
var _flight_active := false
var _flight_seq := -1
var _camera_dirty := false
var _needs_sharpen := false
var _last_move_ms := 0
var _desired_pose := {}
var _move_size := Vector2i(MOVE_W, MOVE_H)
var _slow_streak := 0
var _fast_streak := 0

var _texture: ImageTexture
var _last_crisp_image: Image
var _cached_crisp_png := PackedByteArray()
var _png_thread: Thread
var _png_mutex := Mutex.new()
var _png_done := false
var _png_result := PackedByteArray()
var _png_gen := 0
var _png_result_gen := 0

var last_frame_ms := 0.0
var last_e2e_ms := 0.0
var last_fps := 0.0
var last_crisp := false
var last_meta := {}
var last_items := []
var last_runtime_items := []
var stats := {"loads": 0, "frames": 0, "failures": 0}

func attach(host_node: Node) -> void:
	_host = host_node
	_disposed = false

func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE and not _disposed:
		_disposed = true
		if not _proc.is_empty():
			var pid := int(_proc.get("pid", -1))
			var su := str(_proc.get("scope_unit", ""))
			if pid > 0 and OS.is_process_running(pid):
				if not su.is_empty() and FileAccess.file_exists(Sandbox.SYSTEMCTL):
					OS.execute(Sandbox.SYSTEMCTL, ["--user", "kill", "-s", "KILL", su])
				Sandbox._kill_proc_tree(pid)
			var rx = _proc.get("rx")
			if rx is Dictionary and rx.has("mutex"):
				rx.mutex.lock(); rx.stop = true; rx.mutex.unlock()
			for t in _proc.get("threads", []):
				if t is Thread and t.is_started(): t.wait_to_finish()
			if _proc.get("stdio") is FileAccess and _proc.stdio.is_open(): _proc.stdio.close()
			if _proc.get("stderr") is FileAccess and _proc.stderr.is_open(): _proc.stderr.close()
			_proc = {}
		if not _disp.is_empty():
			Sandbox.stop_private_display(_disp)
			_disp = {}
		if _png_thread != null:
			_png_thread.wait_to_finish()
			_png_thread = null
		if not _active_owned_snap.is_empty():
			Sandbox.remove_tree(_active_owned_snap)
		if not _last_good_owned_snap.is_empty() and _last_good_owned_snap != _active_owned_snap:
			Sandbox.remove_tree(_last_good_owned_snap)

# Strictly validate and decode a raw RGB8 slot file produced inside /home/sandbox.
# Refuses symlinks, non-regular files, bad headers, oversized pixel bombs, and wrong lengths.
static func read_verified_raw_frame(home_dir: String, slot: int, expected_seq: int = -1) -> Dictionary:
	if slot < 0 or slot > 15:
		return {"ok": false, "error": "Invalid frame slot."}
	var max_bytes := RAW_HEADER_BYTES + BoxIO.MAX_IMAGE_PIXELS * 3
	var rr := BoxIO.read_regular_bytes(home_dir, "slot_%d.raw" % slot, max_bytes)
	if not rr.ok:
		return rr
	var raw: PackedByteArray = rr.bytes
	if raw.size() < RAW_HEADER_BYTES:
		return {"ok": false, "error": "Truncated raw frame header."}
	if raw.decode_u32(0) != RAW_MAGIC:
		return {"ok": false, "error": "Invalid raw frame signature."}
	var seq := int(raw.decode_u32(4))
	var w := int(raw.decode_u32(8))
	var h := int(raw.decode_u32(12))
	if w <= 0 or h <= 0 or w > BoxIO.MAX_IMAGE_DIM or h > BoxIO.MAX_IMAGE_DIM or w * h > BoxIO.MAX_IMAGE_PIXELS:
		return {"ok": false, "error": "Frame dimensions %dx%d exceed safe limit." % [w, h]}
	var need_bytes := RAW_HEADER_BYTES + w * h * 3
	if raw.size() != need_bytes:
		return {"ok": false, "error": "Frame byte length mismatch (%d vs %d)." % [raw.size(), need_bytes]}
	if expected_seq >= 0 and seq != expected_seq:
		return {"ok": false, "error": "Stale frame sequence (%d vs %d)." % [seq, expected_seq]}
	var img := Image.create_from_data(w, h, false, Image.FORMAT_RGB8, raw.slice(RAW_HEADER_BYTES))
	if img == null or img.is_empty():
		return {"ok": false, "error": "Could not construct frame image."}
	return {"ok": true, "seq": seq, "width": w, "height": h, "image": img}

static func read_verified_meta(home_dir: String, slot: int) -> Dictionary:
	if slot < 0 or slot > 15:
		return {"ok": false, "error": "Invalid metadata slot."}
	var gb := BoxIO.read_regular_bytes(home_dir, "slot_%d.gbytes" % slot, BoxIO.DEFAULT_MAX_JSON_BYTES)
	if not gb.ok:
		return gb
	var dec := Index.decode_plain_bytes(gb.bytes)
	if not dec.ok or not (dec.data is Dictionary):
		return {"ok": false, "error": str(dec.get("error", "Invalid metadata payload."))}
	return {"ok": true, "meta": dec.data}

static func has_script_error(output: String) -> bool:
	if output.is_empty(): return false
	for pat in [
		"SCRIPT ERROR", "Parse Error", "GROVE_VIEW_ERROR",
		"Failed to load script", "Could not preload", "Cannot load resource",
		"Error parsing", "Parser Error"
	]:
		if pat in output:
			return true
	return false

func is_running() -> bool:
	if _proc.is_empty(): return false
	var pid := int(_proc.get("pid", -1))
	return pid > 0 and OS.is_process_running(pid)

func is_loading() -> bool:
	return _loading

func is_flight_active() -> bool:
	return _flight_active

func is_busy() -> bool:
	return _loading or _flight_active

func is_idle() -> bool:
	return is_running() and not _loading and not _flight_active and _in_flight_times.is_empty() and not _camera_dirty and not _needs_sharpen

func _mark_sent(seq: int) -> void:
	var now_ms := Time.get_ticks_msec()
	_in_flight_times[seq] = now_ms
	_in_flight_seq = seq
	_in_flight_sent_ms = now_ms

func _clear_in_flight_up_to(seq: int) -> int:
	var sent_ms := int(_in_flight_times.get(seq, 0))
	var to_del := []
	for k in _in_flight_times:
		if int(k) <= seq:
			to_del.append(k)
	for k in to_del:
		_in_flight_times.erase(k)
	if _in_flight_times.is_empty():
		_in_flight_seq = -1
		_in_flight_sent_ms = 0
	else:
		var max_k := -1
		for k in _in_flight_times:
			if int(k) > max_k: max_k = int(k)
		_in_flight_seq = max_k
		_in_flight_sent_ms = int(_in_flight_times[max_k])
	return sent_ms

func _clear_all_in_flight() -> void:
	_in_flight_times.clear()
	_in_flight_seq = -1
	_in_flight_sent_ms = 0

func _oldest_in_flight_ms() -> int:
	var oldest := 0
	for v in _in_flight_times.values():
		var ms := int(v)
		if oldest == 0 or ms < oldest:
			oldest = ms
	return oldest

func current_texture() -> Texture2D:
	return _texture

func current_spec() -> Dictionary:
	return _current_spec

func last_good_spec() -> Dictionary:
	return _last_good_spec

func same_world(spec: Dictionary) -> bool:
	if not is_running() or _loading or _current_spec.is_empty():
		return false
	for k in ["source_key", "game_dir", "scene", "level_call", "model_file", "hide_ui", "rendering_method"]:
		if str(_current_spec.get(k, "")) != str(spec.get(k, "")):
			return false
	return true

func _clear_slots(home_dir: String) -> void:
	if home_dir.is_empty() or not DirAccess.dir_exists_absolute(home_dir) or BoxIO.is_symlink(home_dir):
		return
	for i in 3:
		for fn in ["slot_%d.raw" % i, "slot_%d.gbytes" % i, ".tmp_slot_%d.raw" % i, ".tmp_slot_%d.gbytes" % i]:
			var fp := home_dir.path_join(fn)
			if FileAccess.file_exists(fp) and not BoxIO.is_symlink(fp):
				DirAccess.remove_absolute(fp)
	var ptf := home_dir.path_join("pick_targets.json")
	if FileAccess.file_exists(ptf) and not BoxIO.is_symlink(ptf):
		DirAccess.remove_absolute(ptf)

func _build_launch_uargs(spec: Dictionary, home_dir: String) -> PackedStringArray:
	var cw := clampi(int(spec.get("crisp_w", CRISP_W)), 64, 1920)
	var ch := clampi(int(spec.get("crisp_h", CRISP_H)), 64, 1080)
	var mw := clampi(int(spec.get("move_w", _move_size.x)), 64, 1920)
	var mh := clampi(int(spec.get("move_h", _move_size.y)), 64, 1080)
	var uargs := PackedStringArray([
		"--live",
		"--live-w", str(cw),
		"--live-h", str(ch),
		"--flight-w", str(mw),
		"--flight-h", str(mh),
		"--yaw", str(float(spec.get("yaw", 24.0))),
		"--pitch", str(float(spec.get("pitch", 18.0))),
		"--dist", str(float(spec.get("dist", 0.0)))
	])
	if not str(spec.get("scene", "")).is_empty():
		uargs.append_array(["--scene", str(spec.scene)])
	if not str(spec.get("level_call", "")).is_empty():
		uargs.append_array(["--level-call", str(spec.level_call)])
	if bool(spec.get("hide_ui", false)):
		uargs.append("--hide-ui")
	if spec.get("pick_targets") is Array and not spec.pick_targets.is_empty():
		var wr := BoxIO.write_host_file_safe(home_dir.path_join("pick_targets.json"), JSON.stringify(spec.pick_targets).to_utf8_buffer())
		if wr.ok:
			uargs.append_array(["--pick-targets", "/home/sandbox/pick_targets.json"])
	if not str(spec.get("model_file", "")).is_empty():
		uargs.append_array(["--model-file", str(spec.model_file)])
	if not str(spec.get("target", "")).is_empty():
		uargs.append_array(["--target", str(spec.target)])
	for ti in spec.get("target_items", []):
		uargs.append_array(["--target-item", str(ti)])
	for ts in spec.get("target_scenes", []):
		uargs.append_array(["--target-scene", str(ts)])
	if not str(spec.get("target_script", "")).is_empty():
		uargs.append_array(["--target-script", str(spec.target_script)])
	if not str(spec.get("highlight_id", "")).is_empty():
		uargs.append_array(["--highlight-id", str(spec.highlight_id)])
	if spec.get("target_pos") is Array and spec.target_pos.size() >= 3:
		uargs.append_array(["--target-pos", "%s,%s,%s" % [str(spec.target_pos[0]), str(spec.target_pos[1]), str(spec.target_pos[2])]])
	if spec.get("from_pos") is Array and spec.from_pos.size() >= 3:
		uargs.append_array(["--from-pos", "%s,%s,%s" % [str(spec.from_pos[0]), str(spec.from_pos[1]), str(spec.from_pos[2])]])
	if spec.get("from_look") is Array and spec.from_look.size() >= 3:
		uargs.append_array(["--from-look", "%s,%s,%s" % [str(spec.from_look[0]), str(spec.from_look[1]), str(spec.from_look[2])]])
	if int(spec.get("flight_frames", 0)) >= 2:
		uargs.append_array(["--flight-frames", str(int(spec.flight_frames))])
	if bool(spec.get("manual_orbit", false)):
		uargs.append("--manual-orbit")
	if bool(spec.get("game_camera", false)):
		uargs.append("--game-camera")
	if bool(spec.get("keep_camera", false)) and spec.get("cam_pos") is Array and spec.cam_pos.size() >= 3:
		uargs.append("--keep-camera")
		uargs.append_array(["--cam-pos", "%s,%s,%s" % [str(spec.cam_pos[0]), str(spec.cam_pos[1]), str(spec.cam_pos[2])]])
	return uargs

# Load (or reload) a read-only game/level/model into the single persistent view process.
# Serialized via _reload_gen so rapid changes can never leave 2 processes running.
func load_scene(spec: Dictionary) -> void:
	if _disposed: return
	_suspended = false
	if spec.has("overlay_upper") and not str(spec.get("overlay_upper", "")).is_empty() and not str(spec.get("level_call", "")).is_empty() and not bool(spec.get("make_snapshot", true)):
		stats.failures = int(stats.failures) + 1
		load_failed.emit("Refused writable overlay mount with --level-call; use a read-only snapshot.", {"level_error": "Refused writable overlay mount with --level-call."})
		return

	var av := Sandbox.available()
	if not av.ok:
		stats.failures = int(stats.failures) + 1
		load_failed.emit(str(av.error), {})
		return

	# Fast path: same loaded world already running -> re-frame/flight over stdin without restarting!
	if not bool(spec.get("force_reload", false)) and same_world(spec):
		request_frame(spec)
		return

	_reload_gen += 1
	var my_gen := _reload_gen
	_loading = true
	_flight_active = false
	_clear_all_in_flight()
	_last_move_rx_ms = 0
	_camera_dirty = false
	_needs_sharpen = false
	_load_started_ms = Time.get_ticks_msec()

	# Always stop the previous bwrap view process BEFORE starting the new one (strictly <= 1 process).
	_stop_proc()

	# Prepare read-only snapshot on a background thread if an unapplied overlay is present.
	var game_ro := str(spec.get("game_dir", ""))
	var gcache := str(spec.get("godot_cache_dir", ""))
	var owned_snap := ""
	var overlay_upper := str(spec.get("overlay_upper", ""))
	if not overlay_upper.is_empty():
		owned_snap = OS.get_temp_dir().path_join("grove-lv-snap-%d-%d" % [OS.get_process_id(), Time.get_ticks_usec() % 1000000])
		var snap_out := {"done": false, "res": {}}
		var st := Thread.new()
		st.start(func():
			snap_out.res = FreeWatch.make_readonly_snapshot(game_ro, overlay_upper, gcache, owned_snap)
			snap_out.done = true
		)
		while not bool(snap_out.done):
			if _host != null and is_instance_valid(_host) and _host.is_inside_tree():
				await _host.get_tree().process_frame
			else:
				OS.delay_msec(5)
		st.wait_to_finish()
		if my_gen != _reload_gen or _disposed:
			Sandbox.remove_tree(owned_snap)
			return
		var sr: Dictionary = snap_out.res if snap_out.res is Dictionary else {"ok": false, "error": "Snapshot failed."}
		if not sr.get("ok", false):
			Sandbox.remove_tree(owned_snap)
			_loading = false
			stats.failures = int(stats.failures) + 1
			load_failed.emit(str(sr.get("error", "Could not snapshot workspace.")), {})
			return
		game_ro = owned_snap
		gcache = ""

	if game_ro.is_empty() or not DirAccess.dir_exists_absolute(game_ro):
		if not owned_snap.is_empty(): Sandbox.remove_tree(owned_snap)
		_loading = false
		stats.failures = int(stats.failures) + 1
		load_failed.emit("Missing game folder for 3D view.", {})
		return

	# Ensure our single private headless Wayland display is alive (serialized so at most 1 starts).
	while _starting_display:
		if my_gen != _reload_gen or _disposed:
			if not owned_snap.is_empty(): Sandbox.remove_tree(owned_snap)
			return
		if _host != null and is_instance_valid(_host) and _host.is_inside_tree():
			await _host.get_tree().process_frame
		else:
			OS.delay_msec(10)
	if my_gen != _reload_gen or _disposed:
		if not owned_snap.is_empty(): Sandbox.remove_tree(owned_snap)
		return
	if _disp.is_empty() or not Sandbox.is_display_alive(_disp):
		if not _disp.is_empty():
			Sandbox.stop_private_display(_disp)
			_disp = {}
		_starting_display = true
		var started := await Sandbox.start_private_display(_host, 0, func(): return my_gen != _reload_gen or _disposed)
		_starting_display = false
		if my_gen != _reload_gen or _disposed:
			if not started.is_empty(): Sandbox.stop_private_display(started)
			if not owned_snap.is_empty(): Sandbox.remove_tree(owned_snap)
			return
		if not started.get("ok", false):
			if not owned_snap.is_empty(): Sandbox.remove_tree(owned_snap)
			_loading = false
			stats.failures = int(stats.failures) + 1
			load_failed.emit(str(started.get("error", "Could not start private display.")), {})
			return
		_disp = started

	var home_dir := str(spec.get("home_dir", ""))
	if home_dir.is_empty():
		home_dir = OS.get_temp_dir().path_join("grove-lv-home-%d" % OS.get_process_id())
	DirAccess.make_dir_recursive_absolute(home_dir)
	_clear_slots(home_dir)
	var has_cache := DirAccess.dir_exists_absolute(home_dir.path_join(".cache"))
	_load_timeout_ms = int(spec.get("timeout_ms", WARM_STARTUP_TIMEOUT_MS if has_cache else COLD_STARTUP_TIMEOUT_MS))

	var uargs := _build_launch_uargs(spec, home_dir)
	var raw_argv := ["godot", "--path", "/work"]
	var ren := str(spec.get("rendering_method", "")).strip_edges()
	if not ren.is_empty():
		raw_argv.append_array(["--rendering-method", ren])
	raw_argv.append_array(["--windowed", "--resolution", "64x64", "--script", "/opt/grove/helpers/view_scene.gd", "--"])
	for a in uargs:
		raw_argv.append(a)

	var b_opts := {
		"game_ro_dir": game_ro,
		"godot_cache_dir": gcache,
		"home_dir": home_dir,
		"wayland_socket": str(_disp.wayland_socket),
		"headless_display": true,
		"gpu": true
	}
	var b_args := Sandbox._base_bwrap_args(b_opts)
	b_args.append("--")
	b_args.append_array(Sandbox._normalize_argv(raw_argv, true))
	var mem_bytes := int(spec.get("memory_bytes", Sandbox.memory_limit_bytes()))
	var nice_lvl := int(spec.get("nice_level", 10))
	var wrapped := Sandbox._wrap_exec(Sandbox.BWRAP, b_args, mem_bytes, true, "", nice_lvl)

	var info := OS.execute_with_pipe(wrapped.exe, wrapped.args, false)
	if info.is_empty() or int(info.get("pid", -1)) <= 0:
		if not owned_snap.is_empty(): Sandbox.remove_tree(owned_snap)
		_loading = false
		stats.failures = int(stats.failures) + 1
		load_failed.emit("Could not launch sandboxed editor view.", {})
		return

	if not _active_owned_snap.is_empty() and _active_owned_snap != _last_good_owned_snap:
		Sandbox.remove_tree(_active_owned_snap)
	_active_owned_snap = owned_snap

	var pid := int(info.pid)
	var stdio: FileAccess = info.stdio
	var stderr_f: FileAccess = info.stderr
	var rx := {
		"mutex": Mutex.new(),
		"stop": false,
		"frames": [],
		"error_line": "",
		"out_tail": PackedByteArray(),
		"err_tail": PackedByteArray()
	}
	var t_out := Thread.new()
	t_out.start(func():
		var line_buf := ""
		while stdio != null and stdio.is_open():
			var chunk := stdio.get_buffer(4096)
			if chunk.is_empty():
				rx.mutex.lock()
				var should_stop := bool(rx.stop)
				rx.mutex.unlock()
				if should_stop: break
				OS.delay_msec(1)
				continue
			rx.mutex.lock()
			var ot: PackedByteArray = rx.out_tail
			ot.append_array(chunk)
			if ot.size() > MAX_TAIL_BYTES:
				ot = ot.slice(ot.size() - MAX_TAIL_BYTES)
			rx.out_tail = ot
			rx.mutex.unlock()
			line_buf += chunk.get_string_from_utf8()
			if line_buf.length() > MAX_LINE_BYTES:
				var last_nl := line_buf.rfind("\n")
				line_buf = line_buf.substr(last_nl + 1) if last_nl >= 0 else ""
			var nl := line_buf.find("\n")
			while nl >= 0:
				var ln := line_buf.left(nl).strip_edges()
				line_buf = line_buf.substr(nl + 1)
				if ln.begins_with("GROVE_LIVE_FRAME "):
					var toks := ln.split(" ", false)
					if toks.size() >= 8:
						var ev := {
							"seq": int(toks[1]),
							"slot": int(toks[2]),
							"w": int(toks[3]),
							"h": int(toks[4]),
							"has_items": int(toks[5]) != 0,
							"flight_step": int(toks[6]),
							"flight_total": int(toks[7]),
							"rx_ms": Time.get_ticks_msec()
						}
						rx.mutex.lock()
						if rx.frames.size() >= 32:
							rx.frames.pop_front()
						rx.frames.append(ev)
						rx.mutex.unlock()
				elif ln.begins_with("GROVE_LIVE_ERROR "):
					rx.mutex.lock()
					rx.error_line = ln.substr(17).strip_edges()
					rx.mutex.unlock()
				nl = line_buf.find("\n")
	)
	var t_err := Thread.new()
	t_err.start(func():
		while stderr_f != null and stderr_f.is_open():
			var chunk := stderr_f.get_buffer(4096)
			if chunk.is_empty():
				rx.mutex.lock()
				var should_stop := bool(rx.stop)
				rx.mutex.unlock()
				if should_stop: break
				OS.delay_msec(5)
				continue
			rx.mutex.lock()
			var et: PackedByteArray = rx.err_tail
			et.append_array(chunk)
			if et.size() > MAX_TAIL_BYTES:
				et = et.slice(et.size() - MAX_TAIL_BYTES)
			rx.err_tail = et
			rx.mutex.unlock()
	)

	var launched_spec := spec.duplicate(true)
	launched_spec.home_dir = home_dir
	launched_spec.resolved_game_ro = game_ro
	launched_spec.resolved_gcache = gcache
	_current_spec = launched_spec
	_proc = {
		"pid": pid,
		"scope_unit": str(wrapped.scope_unit),
		"stdio": stdio,
		"stderr": stderr_f,
		"threads": [t_out, t_err],
		"rx": rx,
		"home_dir": home_dir,
		"gen": my_gen
	}
	_load_started_ms = Time.get_ticks_msec()
	_flight_active = int(spec.get("flight_frames", 0)) >= 2
	_flight_seq = 0 if _flight_active else -1
	_seq = 0
	stats.loads = int(stats.loads) + 1

func _send_cmd(cmd: Dictionary) -> bool:
	if not is_running(): return false
	var stdio: FileAccess = _proc.get("stdio")
	if stdio == null or not stdio.is_open(): return false
	stdio.store_string(JSON.stringify(cmd) + "\n")
	stdio.flush()
	return stdio.get_error() == OK

func request_frame(spec: Dictionary) -> void:
	if not is_running() or _loading:
		return
	_seq += 1
	var my_seq := _seq
	var ff := maxi(0, int(spec.get("flight_frames", 0)))
	var cmd := {
		"op": "frame",
		"seq": my_seq,
		"target": str(spec.get("target", "")),
		"target_items": spec.get("target_items", []),
		"target_scenes": spec.get("target_scenes", []),
		"target_script": str(spec.get("target_script", "")),
		"highlight_id": str(spec.get("highlight_id", "")),
		"dist": float(spec.get("dist", 0.0)),
		"manual_orbit": bool(spec.get("manual_orbit", false)),
		"game_camera": bool(spec.get("game_camera", false)),
		"flight_frames": ff,
		"move_w": _move_size.x,
		"move_h": _move_size.y,
		"crisp_w": int(spec.get("crisp_w", CRISP_W)),
		"crisp_h": int(spec.get("crisp_h", CRISP_H))
	}
	if spec.has("yaw"): cmd.yaw = float(spec.yaw)
	if spec.has("pitch"): cmd.pitch = float(spec.pitch)
	if spec.get("target_pos") is Array and spec.target_pos.size() >= 3:
		cmd.target_pos = spec.target_pos
	if spec.get("from_pos") is Array and spec.from_pos.size() >= 3:
		cmd.from_pos = spec.from_pos
	if spec.get("from_look") is Array and spec.from_look.size() >= 3:
		cmd.from_look = spec.from_look
	if _send_cmd(cmd):
		_camera_dirty = false
		_needs_sharpen = false
		_mark_sent(my_seq)
		_in_flight_is_crisp = ff < 2
		_flight_active = ff >= 2
		_flight_seq = my_seq if _flight_active else -1

func set_camera(pos: Vector3, yaw_deg: float, pitch_deg: float, dist: float, highlight_id: String = "", crisp_immediately: bool = false) -> void:
	_desired_pose = {
		"pos": [pos.x, pos.y, pos.z],
		"yaw": yaw_deg,
		"pitch": pitch_deg,
		"dist": dist,
		"highlight_id": highlight_id
	}
	_last_move_ms = Time.get_ticks_msec()
	_flight_active = false
	if crisp_immediately and is_running() and not _loading:
		_send_pose(CRISP_W, CRISP_H, true)
	else:
		_camera_dirty = true
		_needs_sharpen = true
		if is_running() and not _loading and _in_flight_times.size() < MAX_MOVE_IN_FLIGHT:
			_send_pose(_move_size.x, _move_size.y, false)

func set_highlight(highlight_id: String) -> void:
	if not _desired_pose.is_empty():
		_desired_pose.highlight_id = highlight_id
	if is_running() and not _loading:
		_send_cmd({"op": "highlight", "highlight_id": highlight_id})

func request_crisp_now() -> bool:
	if not is_running() or _loading:
		return false
	if _desired_pose.is_empty():
		_seq += 1
		var my_seq := _seq
		if _send_cmd({"op": "pick", "seq": my_seq, "w": CRISP_W, "h": CRISP_H}):
			_mark_sent(my_seq)
			_in_flight_is_crisp = true
			_needs_sharpen = false
			_camera_dirty = false
			return true
		return false
	return _send_pose(CRISP_W, CRISP_H, true)

func _send_pose(w: int, h: int, want_items: bool) -> bool:
	if not is_running() or _loading or _desired_pose.is_empty():
		return false
	_seq += 1
	var my_seq := _seq
	var cmd := {
		"op": "pose",
		"seq": my_seq,
		"pos": _desired_pose.pos,
		"yaw": float(_desired_pose.yaw),
		"pitch": float(_desired_pose.pitch),
		"dist": float(_desired_pose.dist),
		"highlight_id": str(_desired_pose.get("highlight_id", "")),
		"w": w,
		"h": h,
		"want_items": want_items
	}
	if not _send_cmd(cmd):
		return false
	_camera_dirty = false
	_mark_sent(my_seq)
	_in_flight_is_crisp = want_items
	if want_items:
		_needs_sharpen = false
	return true

func _start_png_encode(img: Image) -> void:
	if img == null or img.is_empty(): return
	_join_png_thread()
	_png_gen += 1
	var my_gen := _png_gen
	var copy_img: Image = img.duplicate() as Image
	_png_mutex.lock()
	_png_done = false
	_png_result = PackedByteArray()
	_png_mutex.unlock()
	_png_thread = Thread.new()
	_png_thread.start(func():
		var bytes := copy_img.save_png_to_buffer()
		_png_mutex.lock()
		_png_result = bytes
		_png_result_gen = my_gen
		_png_done = true
		_png_mutex.unlock()
	)

func _poll_png_thread() -> void:
	if _png_thread == null: return
	_png_mutex.lock()
	var done := _png_done
	var res := _png_result
	var rgen := _png_result_gen
	_png_mutex.unlock()
	if done:
		_png_thread.wait_to_finish()
		_png_thread = null
		if rgen == _png_gen and not res.is_empty():
			_cached_crisp_png = res
			crisp_png_ready.emit(res)

func _join_png_thread() -> void:
	if _png_thread == null: return
	_png_thread.wait_to_finish()
	_png_thread = null
	_png_mutex.lock()
	var res := _png_result
	var rgen := _png_result_gen
	_png_mutex.unlock()
	if rgen == _png_gen and not res.is_empty():
		_cached_crisp_png = res

func ensure_crisp_png() -> PackedByteArray:
	_join_png_thread()
	if _cached_crisp_png.is_empty() and _last_crisp_image != null and not _last_crisp_image.is_empty():
		_cached_crisp_png = _last_crisp_image.save_png_to_buffer()
	return _cached_crisp_png

func _combined_output() -> String:
	if _proc.is_empty() or not (_proc.get("rx") is Dictionary):
		return ""
	var rx: Dictionary = _proc.rx
	rx.mutex.lock()
	var out_s := Sandbox._decode_output_bytes(rx.out_tail)
	var err_s := Sandbox._decode_output_bytes(rx.err_tail)
	rx.mutex.unlock()
	return out_s + "\n" + err_s

func _handle_frame_event(ev: Dictionary) -> void:
	if _proc.is_empty(): return
	var home_dir := str(_proc.get("home_dir", ""))
	var slot := int(ev.get("slot", 0))
	var fseq := int(ev.get("seq", 0))
	var fstep := int(ev.get("flight_step", 0))
	var ftotal := int(ev.get("flight_total", 0))
	var is_flight := ftotal >= 2
	var flight_done := is_flight and fstep >= ftotal

	# On the initial frame of a load, reject broken scripts cleanly (keeping last good view).
	var was_loading := _loading
	if was_loading:
		var out_txt := _combined_output()
		if has_script_error(out_txt):
			_fail_and_stop("Scene had script or load errors.", {"output": out_txt, "script_error": true})
			return

	var fr := read_verified_raw_frame(home_dir, slot, fseq)
	if not fr.ok:
		if was_loading:
			_fail_and_stop(str(fr.get("error", "Invalid frame from editor view.")), {})
		return
	var mr := read_verified_meta(home_dir, slot)
	var meta: Dictionary = mr.meta if mr.ok else {}
	var lv_err := str(meta.get("level_error", "")).strip_edges()
	if not lv_err.is_empty():
		_fail_and_stop(lv_err, {"level_error": lv_err, "meta": meta})
		return

	var img: Image = fr.image
	var iw := int(fr.width)
	var ih := int(fr.height)
	if _texture == null or _texture.get_width() != iw or _texture.get_height() != ih:
		_texture = ImageTexture.create_from_image(img)
	else:
		_texture.update(img)

	var is_crisp := bool(ev.get("has_items", false)) or (iw >= CRISP_W and ih >= CRISP_H)
	if was_loading:
		_loading = false
		_last_good_spec = _current_spec.duplicate(true)
		if not _last_good_owned_snap.is_empty() and _last_good_owned_snap != _active_owned_snap:
			Sandbox.remove_tree(_last_good_owned_snap)
		_last_good_owned_snap = _active_owned_snap

	var sent_ms := 0
	if is_flight:
		if flight_done:
			_flight_active = false
			sent_ms = _clear_in_flight_up_to(fseq)
		elif _flight_active and fseq == _flight_seq:
			_mark_sent(fseq)
			_send_cmd({"op": "flight_next", "seq": fseq})
	else:
		sent_ms = _clear_in_flight_up_to(fseq)

	var perf: Dictionary = meta.get("perf", {}) if meta.get("perf") is Dictionary else {}
	last_frame_ms = float(perf.get("frame_ms", 0.0))
	var now_ms := Time.get_ticks_msec()
	if sent_ms > 0 and not was_loading and not is_flight:
		last_e2e_ms = float(maxi(1, now_ms - sent_ms))
		if not is_crisp:
			var dt_ms := (now_ms - _last_move_rx_ms) if _last_move_rx_ms > 0 else int(last_e2e_ms)
			_last_move_rx_ms = now_ms
			if dt_ms > 0 and dt_ms < 250:
				last_fps = snappedf(1000.0 / maxf(float(dt_ms), 1.0), 0.1)
				# Adaptive moving resolution based on actual throughput interval (stay >= 30 FPS).
				if dt_ms > 34:
					_slow_streak += 1
					_fast_streak = 0
					if _slow_streak >= 4 and _move_size.x > FAST_W:
						_move_size = Vector2i(FAST_W, FAST_H)
						_slow_streak = 0
				elif dt_ms < 22:
					_fast_streak += 1
					_slow_streak = 0
					if _fast_streak >= 10 and _move_size.x < MOVE_W:
						_move_size = Vector2i(MOVE_W, MOVE_H)
						_fast_streak = 0
				else:
					_slow_streak = 0
					_fast_streak = 0
			else:
				last_fps = snappedf(1000.0 / maxf(last_e2e_ms, 1.0), 0.1)
		else:
			_last_move_rx_ms = 0
			last_fps = snappedf(1000.0 / maxf(last_e2e_ms, 1.0), 0.1)
	else:
		if is_crisp:
			_last_move_rx_ms = 0
		last_fps = float(perf.get("fps", 0.0))

	last_crisp = is_crisp
	last_meta = meta
	var has_items := bool(meta.get("has_items", false))
	if has_items:
		last_items = meta.get("items", []) if meta.get("items") is Array else []
		var rt: Array = meta.get("runtime_items", []) if meta.get("runtime_items") is Array else []
		if not rt.is_empty():
			last_runtime_items = rt
	if is_crisp:
		_last_crisp_image = img
		_cached_crisp_png = PackedByteArray()
		_start_png_encode(img)

	stats.frames = int(stats.frames) + 1
	var hrect: Array = meta.get("highlight_rect", []) if meta.get("highlight_rect") is Array else []
	var view_res := {
		"ok": true,
		"meta": meta,
		"items": last_items,
		"runtime_items": last_runtime_items,
		"png_bytes": _cached_crisp_png
	}
	frame_ready.emit({
		"texture": _texture,
		"image": img,
		"meta": meta,
		"items": last_items,
		"has_items": has_items,
		"highlight_rect": hrect,
		"is_crisp": is_crisp,
		"is_flight": is_flight,
		"flight_step": fstep,
		"flight_total": ftotal,
		"flight_done": flight_done,
		"was_loading": was_loading,
		"seq": fseq,
		"frame_ms": last_frame_ms,
		"e2e_ms": last_e2e_ms,
		"fps": last_fps,
		"width": iw,
		"height": ih,
		"view_result": view_res
	})

func _fail_and_stop(reason: String, extra: Dictionary) -> void:
	var out_txt := str(extra.get("output", _combined_output()))
	var failed_snap := _active_owned_snap
	_loading = false
	_flight_active = false
	_clear_all_in_flight()
	_last_move_rx_ms = 0
	_camera_dirty = false
	_needs_sharpen = false
	_stop_proc()
	if not failed_snap.is_empty() and failed_snap != _last_good_owned_snap:
		Sandbox.remove_tree(failed_snap)
		_active_owned_snap = _last_good_owned_snap
	stats.failures = int(stats.failures) + 1
	var info := extra.duplicate()
	info.output = out_txt
	load_failed.emit(reason, info)

func poll(_dt: float) -> void:
	_poll_png_thread()
	if _proc.is_empty():
		return
	var rx: Dictionary = _proc.rx
	var events := []
	var err_line := ""
	rx.mutex.lock()
	if not rx.frames.is_empty():
		events = rx.frames.duplicate()
		rx.frames.clear()
	err_line = str(rx.error_line)
	rx.error_line = ""
	rx.mutex.unlock()

	if not err_line.is_empty():
		var lv_err := err_line.substr(6).strip_edges() if err_line.begins_with("LEVEL:") else ""
		_fail_and_stop(lv_err if not lv_err.is_empty() else err_line, {"level_error": lv_err})
		return

	if not events.is_empty():
		# Process every flight frame cleanly, and coalesce stale non-flight frames.
		var latest_non_flight := {}
		for ev in events:
			if int(ev.get("flight_total", 0)) >= 2:
				_handle_frame_event(ev)
				if _proc.is_empty(): return
			else:
				latest_non_flight = ev
		if not latest_non_flight.is_empty():
			_handle_frame_event(latest_non_flight)
			if _proc.is_empty(): return

	var now_ms := Time.get_ticks_msec()
	if _loading and now_ms - _load_started_ms >= _load_timeout_ms:
		_fail_and_stop("Editor view timed out.", {"timed_out": true})
		return
	var oldest_ms := _oldest_in_flight_ms()
	if not _loading and oldest_ms > 0 and now_ms - oldest_ms >= FRAME_RESPONSE_TIMEOUT_MS:
		_fail_and_stop("Editor view stopped responding.", {"timed_out": true})
		return

	var pid := int(_proc.get("pid", -1))
	if pid <= 0 or not OS.is_process_running(pid):
		var was_busy := _loading or not _in_flight_times.is_empty() or _flight_active
		var out_txt := _combined_output()
		_stop_proc()
		_loading = false
		_flight_active = false
		_clear_all_in_flight()
		if was_busy:
			stats.failures = int(stats.failures) + 1
			load_failed.emit("Editor view exited unexpectedly.", {"output": out_txt})
		return

	if not _loading and not _flight_active:
		if _camera_dirty and _in_flight_times.size() < MAX_MOVE_IN_FLIGHT:
			_send_pose(_move_size.x, _move_size.y, false)
		elif _needs_sharpen and _in_flight_times.is_empty() and now_ms - _last_move_ms >= SHARPEN_DELAY_MS:
			_send_pose(CRISP_W, CRISP_H, true)

func _stop_proc() -> void:
	if _proc.is_empty(): return
	var p := _proc
	_proc = {}
	var pid := int(p.get("pid", -1))
	var scope_unit := str(p.get("scope_unit", ""))
	var stdio: FileAccess = p.get("stdio")
	var stderr_f: FileAccess = p.get("stderr")
	var rx: Dictionary = p.get("rx", {})
	if stdio != null and stdio.is_open() and pid > 0 and OS.is_process_running(pid):
		stdio.store_string("{\"op\":\"quit\"}\n")
		stdio.flush()
		var dl := Time.get_ticks_msec() + 180
		while OS.is_process_running(pid) and Time.get_ticks_msec() < dl:
			OS.delay_msec(10)
	if pid > 0 and OS.is_process_running(pid):
		if not scope_unit.is_empty() and FileAccess.file_exists(Sandbox.SYSTEMCTL):
			OS.execute(Sandbox.SYSTEMCTL, ["--user", "kill", "-s", "KILL", scope_unit])
		Sandbox._kill_proc_tree(pid)
	if not scope_unit.is_empty() and FileAccess.file_exists(Sandbox.SYSTEMCTL):
		OS.execute(Sandbox.SYSTEMCTL, ["--user", "reset-failed", scope_unit])
	if rx is Dictionary and rx.has("mutex"):
		rx.mutex.lock()
		rx.stop = true
		rx.mutex.unlock()
	for t in p.get("threads", []):
		if t is Thread and t.is_started():
			t.wait_to_finish()
	if stdio != null and stdio.is_open(): stdio.close()
	if stderr_f != null and stderr_f.is_open(): stderr_f.close()
	_clear_slots(str(p.get("home_dir", "")))

func stop(keep_display: bool = false) -> void:
	_reload_gen += 1
	_loading = false
	_flight_active = false
	_clear_all_in_flight()
	_last_move_rx_ms = 0
	_camera_dirty = false
	_needs_sharpen = false
	_stop_proc()
	if not keep_display and not _disp.is_empty():
		Sandbox.stop_private_display(_disp)
		_disp = {}

# Pause/stop view process + private display when hidden or Play runs, keeping
# last texture and camera pose so resume() comes back without a blank gap.
func suspend() -> void:
	_suspended = true
	stop(false)

func resume(cam_pos: Vector3, yaw_deg: float, pitch_deg: float, dist: float, has_cam: bool = true) -> void:
	if _disposed: return
	_suspended = false
	if is_running() or _loading:
		return
	var spec := _last_good_spec if not _last_good_spec.is_empty() else _current_spec
	if spec.is_empty():
		return
	var restart := spec.duplicate(true)
	restart.force_reload = true
	restart.flight_frames = 0
	if has_cam:
		restart.keep_camera = true
		restart.cam_pos = [cam_pos.x, cam_pos.y, cam_pos.z]
		restart.yaw = yaw_deg
		restart.pitch = pitch_deg
		restart.dist = dist
	load_scene(restart)

func dispose() -> void:
	_disposed = true
	stop(false)
	_join_png_thread()
	if not _active_owned_snap.is_empty():
		Sandbox.remove_tree(_active_owned_snap)
		_active_owned_snap = ""
	if not _last_good_owned_snap.is_empty():
		Sandbox.remove_tree(_last_good_owned_snap)
		_last_good_owned_snap = ""
	_current_spec = {}
	_last_good_spec = {}
