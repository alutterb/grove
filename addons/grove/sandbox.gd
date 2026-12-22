@tool
extends RefCounted
## Linux bubblewrap (bwrap) sandbox for whole-game free-making and safe Play.
## Never runs model code unsandboxed: if Linux bwrap is unavailable, refuses
## cleanly. Uses --unshare-all --unshare-user --disable-userns --die-with-parent
## --new-session --clearenv, ONE shared systemd user slice (grove-sandbox.slice)
## holding the 50%-RAM ceiling across all concurrent jobs, --overlay for
## zero-copy per-job edits (handling opaque recreated dirs and dir whiteouts),
## ONLY /dev/dri/renderD128 + the GPU's own single PCI sysfs folder (never card1,
## never /sys/devices/pci0000:00), host-owned read-only /work/.grove_logs,
## streaming bounded-RAM log capture, private mutter --headless Wayland usable
## by any model program, and zero sound daemon sockets (piped Master audio via
## StreamPeerUDS for Play).

const BoxIO = preload("res://addons/grove/box_io.gd")

const BWRAP := "/usr/bin/bwrap"
const SYSTEMD_RUN := "/usr/bin/systemd-run"
const SYSTEMCTL := "/usr/bin/systemctl"
const MUTTER := "/usr/bin/mutter"
const DBUS_RUN := "/usr/bin/dbus-run-session"
const NICE := "/usr/bin/nice"
const PYTHON := "/usr/bin/python3"
const RENDER_NODE := "/dev/dri/renderD128"
const HELPERS_RES := "res://addons/grove/sandbox_helpers"
const SLICE_NAME := "grove-sandbox.slice"
const IGNORED_TOP := [".godot", ".grove_logs"]
const MIN_MEMORY_BYTES := 2 * 1024 * 1024 * 1024 # 2 GiB floor
const MEMORY_SHARE := 0.50
const MIN_FREE_DISK_BYTES := 2 * 1024 * 1024 * 1024 # 2 GiB free-disk floor
const HEAD_KEEP_BYTES := 4096
const TAIL_KEEP_BYTES := 12288
const MAX_LOG_FILE_BYTES := 64 * 1024 * 1024 # 64 MiB disk cap per command log
const MAX_PLAY_LOG_BYTES := 16 * 1024 * 1024 # 16 MiB disk cap for Play log

static var _avail_cache := {}
static var _cgroup_checked := false
static var _cgroup_ok := false
static var _gpu_sysfs_checked := false
static var _gpu_sysfs := {}
static var _active_play_pids := {} # save_dir -> pid

static func is_play_active(save_dir: String) -> bool:
	var key := save_dir.simplify_path()
	if not _active_play_pids.has(key): return false
	var pid := int(_active_play_pids[key])
	if pid > 0 and OS.is_process_running(pid):
		return true
	_active_play_pids.erase(key)
	return false

# Query available bytes on the filesystem containing abs_path (no shell).
static func free_disk_bytes(abs_path: String) -> int:
	var cur := abs_path.simplify_path()
	while not cur.is_empty() and not DirAccess.dir_exists_absolute(cur):
		var parent := cur.get_base_dir()
		if parent == cur: break
		cur = parent
	if cur.is_empty(): cur = "/tmp"
	var r := BoxIO.exec_capture("/usr/bin/df", PackedStringArray(["-B1", "--output=avail", cur]), 512)
	if not r.ok: return -1
	var lines := str(r.output).strip_edges().split("\n", false)
	if lines.size() < 2: return -1
	var s := lines[-1].strip_edges()
	return int(s) if s.is_valid_int() else -1

static func helpers_dir() -> String:
	return ProjectSettings.globalize_path(HELPERS_RES).simplify_path()

static func godot_binary() -> String:
	var exe := OS.get_executable_path()
	if not exe.is_empty() and FileAccess.file_exists(exe):
		return exe.simplify_path()
	return "/usr/bin/godot"

static func memory_limit_bytes() -> int:
	var f := FileAccess.open("/proc/meminfo", FileAccess.READ)
	if f == null:
		return MIN_MEMORY_BYTES
	var text := f.get_as_text()
	f.close()
	for line in text.split("\n"):
		if line.begins_with("MemTotal:"):
			var parts := line.strip_edges().split(" ", false)
			if parts.size() >= 2 and parts[1].is_valid_int():
				var total_bytes := int(parts[1]) * 1024
				return maxi(MIN_MEMORY_BYTES, int(float(total_bytes) * MEMORY_SHARE))
	return MIN_MEMORY_BYTES

static func _fmt_gib(bytes: int) -> String:
	return "%.1f GiB" % (float(bytes) / 1073741824.0)

static func available(bwrap_bin: String = BWRAP) -> Dictionary:
	if _avail_cache.has(bwrap_bin):
		return _avail_cache[bwrap_bin]
	var res := _probe_available(bwrap_bin)
	_avail_cache[bwrap_bin] = res
	return res

static func _probe_available(bwrap_bin: String) -> Dictionary:
	if OS.get_name() != "Linux":
		return {"ok": false, "error": "Cannot run model programs on %s: only Linux bubblewrap (bwrap) isolation is supported." % OS.get_name()}
	if bwrap_bin.is_empty() or not FileAccess.file_exists(bwrap_bin):
		return {"ok": false, "error": "Cannot run model programs here: bubblewrap (%s) is not installed." % bwrap_bin}
	var r := BoxIO.exec_capture(bwrap_bin, PackedStringArray([
		"--unshare-all", "--unshare-user", "--disable-userns", "--die-with-parent",
		"--new-session", "--clearenv",
		"--ro-bind", "/usr", "/usr",
		"--symlink", "usr/bin", "/bin",
		"--symlink", "usr/lib", "/lib",
		"--symlink", "usr/lib64", "/lib64",
		"--proc", "/proc", "--dev", "/dev",
		"--", "/usr/bin/true"
	]), 4096)
	if not r.ok:
		var msg := str(r.output).strip_edges() if not str(r.output).is_empty() else ("exit %d" % int(r.exit_code))
		return {"ok": false, "error": "Cannot run model programs here: bubblewrap self-test failed (%s)." % msg}
	return {"ok": true, "bwrap": bwrap_bin}

# Configure ONE shared systemd user slice (grove-sandbox.slice) with the 50%-RAM
# ceiling so concurrent sandbox jobs cannot sum above half of host memory.
static func has_cgroup_memory() -> bool:
	if _cgroup_checked:
		return _cgroup_ok
	_cgroup_checked = true
	if OS.get_name() != "Linux" or not FileAccess.file_exists(SYSTEMD_RUN):
		_cgroup_ok = false
		return false
	var shared_limit := memory_limit_bytes()
	var r := BoxIO.exec_capture(SYSTEMD_RUN, PackedStringArray([
		"--user", "--scope", "--quiet",
		"--slice=" + SLICE_NAME,
		"-p", "MemoryMax=%d" % shared_limit,
		"-p", "MemorySwapMax=0",
		"--", "/usr/bin/true"
	]), 4096)
	if r.ok and FileAccess.file_exists(SYSTEMCTL):
		OS.execute(SYSTEMCTL, ["--user", "set-property", SLICE_NAME, "MemoryMax=%d" % shared_limit, "MemorySwapMax=0"])
	_cgroup_ok = r.ok
	return _cgroup_ok

# Resolve ONLY the graphics card's own PCI sysfs device folder and renderD128
# char symlink (never exposing /sys/devices/pci0000:00 or other hardware).
static func _gpu_sysfs_info() -> Dictionary:
	if _gpu_sysfs_checked:
		return _gpu_sysfs
	_gpu_sysfs_checked = true
	var dev_file := "/sys/class/drm/renderD128/dev"
	if not FileAccess.file_exists(dev_file):
		return {}
	var majmin := FileAccess.get_file_as_string(dev_file).strip_edges()
	if majmin.is_empty():
		return {}
	var rl := BoxIO.exec_capture("/usr/bin/readlink", PackedStringArray(["/sys/dev/char/" + majmin]), 1024)
	var rp := BoxIO.exec_capture("/usr/bin/realpath", PackedStringArray(["/sys/class/drm/renderD128/device"]), 1024)
	if not rl.ok or not rp.ok:
		return {}
	var link_tgt := str(rl.output).strip_edges()
	var pci_dev := str(rp.output).strip_edges()
	if link_tgt.is_empty() or not pci_dev.begins_with("/sys/devices/"):
		return {}
	_gpu_sysfs = {"majmin": majmin, "link_tgt": link_tgt, "pci_dev": pci_dev}
	return _gpu_sysfs

# Delegate strict host path/file helpers to the single BoxIO boundary.
static func safe_rel_path(root_abs: String, rel: String) -> Dictionary:
	return BoxIO.safe_rel_path(root_abs, rel)

static func write_text_safe(root_abs: String, rel: String, content: String) -> Dictionary:
	return BoxIO.write_regular_text(root_abs, rel, content)

static func read_bytes_safe(root_abs: String, rel: String) -> Dictionary:
	return BoxIO.read_regular_bytes(root_abs, rel)

static func _base_bwrap_args(opts: Dictionary) -> PackedStringArray:
	var args := PackedStringArray([
		"--unshare-all", "--unshare-user", "--disable-userns",
		"--die-with-parent", "--new-session", "--clearenv",
		"--proc", "/proc", "--dev", "/dev", "--tmpfs", "/tmp",
		"--ro-bind", "/usr", "/usr",
		"--symlink", "usr/bin", "/bin",
		"--symlink", "usr/lib", "/lib",
		"--symlink", "usr/lib64", "/lib64",
		"--ro-bind-try", "/etc/alternatives", "/etc/alternatives",
		"--ro-bind-try", "/etc/ld.so.cache", "/etc/ld.so.cache",
		"--ro-bind-try", "/etc/fonts", "/etc/fonts",
		"--ro-bind-try", "/etc/glvnd", "/etc/glvnd",
		"--ro-bind", godot_binary(), "/opt/grove/godot",
		"--ro-bind", helpers_dir(), "/opt/grove/helpers"
	])
	var tools_py := str(opts.get("tools_py_dir", ""))
	if not tools_py.is_empty() and DirAccess.dir_exists_absolute(tools_py):
		args.append_array(["--ro-bind", tools_py, "/opt/grove/py"])
	for pair in opts.get("extra_ro_binds", []):
		if pair is Array and pair.size() == 2:
			args.append_array(["--ro-bind", str(pair[0]), str(pair[1])])
	var wayland_sock := str(opts.get("wayland_socket", ""))
	var want_gpu := bool(opts.get("gpu", false)) or not wayland_sock.is_empty()
	if want_gpu:
		# Bind ONLY renderD128 and the GPU's own single PCI device folder (never card1,
		# never /sys/devices/pci0000:00 or /sys/dev/char directory).
		args.append_array([
			"--dir", "/dev/dri",
			"--dev-bind-try", RENDER_NODE, RENDER_NODE
		])
		var gsys := _gpu_sysfs_info()
		if not gsys.is_empty():
			args.append_array([
				"--dir", "/sys/dev/char",
				"--symlink", str(gsys.link_tgt), "/sys/dev/char/" + str(gsys.majmin),
				"--ro-bind-try", str(gsys.pci_dev), str(gsys.pci_dev)
			])
	var mount_target := str(opts.get("mount_at", "/work"))
	if opts.has("base_dir") and opts.has("overlay_upper") and opts.has("overlay_work"):
		DirAccess.make_dir_recursive_absolute(str(opts.overlay_upper))
		DirAccess.make_dir_recursive_absolute(str(opts.overlay_work))
		args.append_array([
			"--overlay-src", str(opts.base_dir),
			"--overlay", str(opts.overlay_upper), str(opts.overlay_work), mount_target
		])
	elif opts.has("game_ro_dir"):
		args.append_array(["--ro-bind", str(opts.game_ro_dir), mount_target])
		var gcache := str(opts.get("godot_cache_dir", ""))
		if not gcache.is_empty():
			DirAccess.make_dir_recursive_absolute(gcache)
			var mp := str(opts.game_ro_dir).path_join(".godot")
			if DirAccess.dir_exists_absolute(mp):
				args.append_array(["--bind" if opts.get("godot_cache_rw", false) else "--ro-bind", gcache, mount_target + "/.godot"])
	elif opts.has("work_dir"):
		args.append_array(["--bind", str(opts.work_dir), mount_target])
	# Mount host-owned command logs READ-ONLY at /work/.grove_logs so sandboxed
	# code can read full logs but can never plant a symlink or alter them.
	var logs_ro := str(opts.get("logs_ro_dir", ""))
	if not logs_ro.is_empty():
		DirAccess.make_dir_recursive_absolute(logs_ro)
		var upper_mp := str(opts.get("overlay_upper", opts.get("work_dir", "")))
		if not upper_mp.is_empty() and not BoxIO.is_symlink(upper_mp.path_join(".grove_logs")):
			DirAccess.make_dir_recursive_absolute(upper_mp.path_join(".grove_logs"))
		args.append_array(["--ro-bind", logs_ro, mount_target + "/.grove_logs"])
	var home_mount := str(opts.get("home_mount", "/home/sandbox"))
	var home_bind := str(opts.get("home_dir", ""))
	if not home_bind.is_empty():
		DirAccess.make_dir_recursive_absolute(home_bind)
		args.append_array(["--bind", home_bind, home_mount])
	else:
		args.append_array(["--tmpfs", home_mount])
	if not wayland_sock.is_empty():
		args.append_array([
			"--dir", "/run/user/1000",
			"--ro-bind", wayland_sock, "/run/user/1000/wayland-0",
			"--setenv", "XDG_RUNTIME_DIR", "/run/user/1000",
			"--setenv", "WAYLAND_DISPLAY", "wayland-0"
		])
		if bool(opts.get("headless_display", false)) or bool(opts.get("private_display", false)):
			args.append_array(["--setenv", "LIBDECOR_PLUGIN_DIR", "/nonexistent"])
	var audio_sock := str(opts.get("audio_socket", ""))
	if not audio_sock.is_empty():
		args.append_array([
			"--dir", "/run/grove",
			"--bind", audio_sock, "/run/grove/audio.sock"
		])
	var chdir := str(opts.get("chdir", mount_target))
	args.append_array([
		"--chdir", chdir,
		"--setenv", "PATH", "/opt/grove:/usr/bin:/bin",
		"--setenv", "HOME", home_mount,
		"--setenv", "XDG_DATA_HOME", home_mount + "/.data",
		"--setenv", "XDG_CONFIG_HOME", home_mount + "/.config",
		"--setenv", "XDG_CACHE_HOME", home_mount + "/.cache",
		"--setenv", "PYTHONDONTWRITEBYTECODE", "1",
		"--setenv", "SDL_AUDIODRIVER", "dummy"
	])
	if not tools_py.is_empty() and DirAccess.dir_exists_absolute(tools_py):
		args.append_array(["--setenv", "PYTHONPATH", "/opt/grove/py"])
	return args

static func _normalize_argv(raw_argv: Array, has_display: bool) -> PackedStringArray:
	var out := PackedStringArray()
	if raw_argv.is_empty(): return out
	var prog := str(raw_argv[0])
	if prog == "godot" or prog == "godot4":
		out.append("/opt/grove/godot")
		var eng := PackedStringArray()
		var user := PackedStringArray()
		var after_sep := false
		for i in range(1, raw_argv.size()):
			var tok := str(raw_argv[i])
			if not after_sep and tok == "--":
				after_sep = true
				continue
			if after_sep: user.append(tok)
			else: eng.append(tok)
		if has_display and not ("--headless" in eng):
			if not ("--display-driver" in eng): eng.append_array(["--display-driver", "wayland"])
			if not ("--accessibility-driver" in eng): eng.append_array(["--accessibility-driver", "dummy"])
			if not ("--rendering-driver" in eng): eng.append_array(["--rendering-driver", "opengl3"])
			if not ("--max-fps" in eng): eng.append_array(["--max-fps", "30"])
		if not ("--audio-driver" in eng): eng.append_array(["--audio-driver", "Dummy"])
		out.append_array(eng)
		if after_sep:
			out.append("--")
			out.append_array(user)
		return out
	for a in raw_argv:
		out.append(str(a))
	return out

static func _wrap_exec(bwrap_bin: String, bwrap_args: PackedStringArray, mem_bytes: int, use_cgroup: bool, unit_name: String = "") -> Dictionary:
	var exe := bwrap_bin
	var args := bwrap_args
	if FileAccess.file_exists(NICE):
		var n_args := PackedStringArray(["-n", "10", exe])
		n_args.append_array(args)
		exe = NICE
		args = n_args
	var scope_unit := ""
	if use_cgroup and mem_bytes > 0 and has_cgroup_memory():
		scope_unit = unit_name if not unit_name.is_empty() else ("grove-sb-%d-%d.scope" % [OS.get_process_id(), Time.get_ticks_usec()])
		var s_args := PackedStringArray([
			"--user", "--scope", "--quiet",
			"--slice=" + SLICE_NAME,
			"--unit=" + scope_unit,
			"-p", "MemoryMax=%d" % mem_bytes,
			"-p", "MemorySwapMax=0",
			"--", exe
		])
		s_args.append_array(args)
		exe = SYSTEMD_RUN
		args = s_args
	return {"exe": exe, "args": args, "scope_unit": scope_unit}

static func _prepare_private_display(tmp_dir: String) -> Dictionary:
	var rt := tmp_dir.path_join("rt")
	var mh := tmp_dir.path_join("mh")
	for d in [rt, mh, tmp_dir.path_join("md"), tmp_dir.path_join("mc"), tmp_dir.path_join("mk")]:
		DirAccess.make_dir_recursive_absolute(d)
	var wd := "w-%d-%d" % [OS.get_process_id(), Time.get_ticks_usec() % 100000]
	var bus := tmp_dir.path_join("bus.conf")
	var bus_xml := "<!DOCTYPE busconfig PUBLIC \"-//freedesktop//DTD D-Bus Bus Configuration 1.0//EN\"\n" + \
		" \"http://www.freedesktop.org/standards/dbus/1.0/busconfig.dtd\">\n" + \
		"<busconfig>\n  <type>session</type>\n  <listen>unix:tmpdir=/tmp</listen>\n" + \
		"  <policy context=\"default\">\n    <allow send_destination=\"*\" eavesdrop=\"true\"/>\n" + \
		"    <allow eavesdrop=\"true\"/>\n    <allow own=\"*\"/>\n  </policy>\n</busconfig>\n"
	var bf := BoxIO.write_host_file_safe(bus, bus_xml.to_utf8_buffer())
	if not bf.ok:
		return {"error": "Could not write private D-Bus config."}
	var launcher := tmp_dir.path_join("run_display.sh")
	var script := "#!/usr/bin/env bash\n" + \
		"set -u\n" + \
		"base=\"$1\"; wd=\"$2\"; bus=\"$3\"; shift 3\n" + \
		"chmod 700 \"$base/rt\"\n" + \
		"exec env -i PATH=\"/usr/bin:/bin\" HOME=\"$base/mh\" XDG_DATA_HOME=\"$base/md\" " + \
		"XDG_CONFIG_HOME=\"$base/mc\" XDG_CACHE_HOME=\"$base/mk\" XDG_RUNTIME_DIR=\"$base/rt\" " + \
		"GSETTINGS_BACKEND=memory " + \
		"dbus-run-session --config-file=\"$bus\" -- " + \
		"mutter --headless --wayland --no-x11 --virtual-monitor 1280x720 --wayland-display=\"$wd\" -- \"$@\"\n"
	var lf := BoxIO.write_host_file_safe(launcher, script.to_utf8_buffer())
	if not lf.ok:
		return {"error": "Could not stage private display launcher."}
	OS.execute("/usr/bin/chmod", ["+x", launcher])
	return {"launcher": launcher, "wd": wd, "bus": bus, "wayland_socket": rt.path_join(wd), "tmp_dir": tmp_dir}

# Start a reusable private headless Wayland display so any program a model runs
# (godot, ./go, bash, python3) can open GPU-accelerated windows without touching
# the person's desktop. Uses a short /tmp path (< 108-byte Wayland socket limit).
static func start_private_display(host: Node = null) -> Dictionary:
	if not FileAccess.file_exists(MUTTER) or not FileAccess.file_exists(DBUS_RUN):
		return {"ok": false, "error": "Private headless display requires mutter and dbus-run-session."}
	var tmp_disp := "/tmp/gd-%d-%d" % [OS.get_process_id(), Time.get_ticks_usec() % 1000000]
	DirAccess.make_dir_recursive_absolute(tmp_disp)
	var disp := _prepare_private_display(tmp_disp)
	if disp.has("error"):
		remove_tree(tmp_disp)
		return {"ok": false, "error": disp.error}
	var spawn_exe := "/usr/bin/setsid" if FileAccess.file_exists("/usr/bin/setsid") else "/usr/bin/bash"
	var spawn_args := PackedStringArray()
	if spawn_exe == "/usr/bin/setsid":
		spawn_args.append_array(["--wait", "/usr/bin/bash"])
	spawn_args.append_array([disp.launcher, tmp_disp, disp.wd, disp.bus, "/usr/bin/sleep", "86400"])
	var proc := OS.execute_with_pipe(spawn_exe, spawn_args, false)
	if proc.is_empty() or int(proc.get("pid", -1)) <= 0:
		remove_tree(tmp_disp)
		return {"ok": false, "error": "Could not start private headless Wayland display."}
	var pid := int(proc.pid)
	var deadline := Time.get_ticks_msec() + 5000
	while Time.get_ticks_msec() < deadline:
		if OS.execute("/usr/bin/test", ["-S", disp.wayland_socket]) == 0:
			break
		if not OS.is_process_running(pid):
			break
		if host and host.is_inside_tree():
			if DisplayServer.get_name() == "headless": OS.delay_msec(10)
			await host.get_tree().process_frame
		else:
			OS.delay_msec(10)
	if OS.execute("/usr/bin/test", ["-S", disp.wayland_socket]) != 0:
		if OS.is_process_running(pid):
			OS.execute("/usr/bin/kill", ["-9", "--", "-%d" % pid])
			OS.kill(pid)
		if proc.get("stdio") is FileAccess and proc.stdio.is_open(): proc.stdio.close()
		if proc.get("stderr") is FileAccess and proc.stderr.is_open(): proc.stderr.close()
		remove_tree(tmp_disp)
		return {"ok": false, "error": "Private headless Wayland display socket did not appear."}
	return {
		"ok": true,
		"pid": pid,
		"stdio": proc.stdio,
		"stderr": proc.stderr,
		"wayland_socket": disp.wayland_socket,
		"tmp_dir": tmp_disp
	}

static func stop_private_display(disp: Dictionary) -> void:
	if disp.is_empty(): return
	var pid := int(disp.get("pid", -1))
	if pid > 0:
		OS.execute("/usr/bin/kill", ["-9", "--", "-%d" % pid])
		if OS.is_process_running(pid):
			OS.kill(pid)
	if disp.get("stdio") is FileAccess and disp.stdio.is_open(): disp.stdio.close()
	if disp.get("stderr") is FileAccess and disp.stderr.is_open(): disp.stderr.close()
	var tmp_dir := str(disp.get("tmp_dir", ""))
	if not tmp_dir.is_empty():
		remove_tree(tmp_dir)

# Non-blocking sandbox command runner. Streams stdout+stderr straight to a host
# log file outside /work (bounded ~16 KiB RAM even under /usr/bin/yes), polls
# cancelled() every frame, and kills the entire PID namespace / cgroup on Stop.
static func run_command(host: Node, opts: Dictionary) -> Dictionary:
	var bwrap_bin := str(opts.get("bwrap_bin", BWRAP))
	var av := available(bwrap_bin)
	if not av.ok:
		return {"ok": false, "exit_code": -1, "error": av.error, "output": "", "truncated": false, "log_path": ""}
	var raw_argv: Array = opts.get("argv", [])
	if raw_argv.is_empty():
		return {"ok": false, "exit_code": -1, "error": "Empty command.", "output": "", "truncated": false, "log_path": ""}

	# Refuse writing logs into a box-writable folder or through a symlink!
	var log_path := str(opts.get("log_path", "")).simplify_path()
	if not log_path.is_empty():
		if BoxIO.is_symlink(log_path) or BoxIO.is_symlink(log_path.get_base_dir()):
			return {"ok": false, "exit_code": -1, "error": "Refused symlink log path: %s" % log_path, "output": "", "truncated": false, "log_path": ""}
		for box_rw in [str(opts.get("overlay_upper", "")), str(opts.get("work_dir", "")), str(opts.get("home_dir", ""))]:
			var rw_s := str(box_rw)
			if not rw_s.is_empty():
				var root_s: String = rw_s.simplify_path()
				if log_path == root_s or log_path.begins_with(root_s + "/"):
					return {"ok": false, "exit_code": -1, "error": "Refused writing host log inside sandbox-writable folder.", "output": "", "truncated": false, "log_path": ""}

	var own_disp := {}
	var run_opts := opts.duplicate()
	var has_display := not str(opts.get("wayland_socket", "")).is_empty()
	if bool(opts.get("private_display", false)) and not has_display:
		own_disp = await start_private_display(host)
		if not own_disp.ok:
			return {"ok": false, "exit_code": -1, "error": own_disp.error, "output": "", "truncated": false, "log_path": ""}
		run_opts.wayland_socket = own_disp.wayland_socket
		run_opts.headless_display = true
		run_opts.gpu = true
		has_display = true
	elif has_display:
		run_opts.headless_display = true
		run_opts.gpu = true

	var b_args := _base_bwrap_args(run_opts)
	b_args.append("--")
	b_args.append_array(_normalize_argv(raw_argv, has_display))
	var mem_bytes := int(opts.get("memory_bytes", memory_limit_bytes()))
	var wrapped := _wrap_exec(bwrap_bin, b_args, mem_bytes, bool(opts.get("use_cgroup", true)))
	var kopts := run_opts.duplicate()
	var spawn_exe: String = wrapped.exe
	var spawn_args: PackedStringArray = wrapped.args
	if not wrapped.scope_unit.is_empty():
		kopts.scope_unit = wrapped.scope_unit
	elif FileAccess.file_exists("/usr/bin/setsid"):
		var sg := PackedStringArray(["--wait", spawn_exe])
		sg.append_array(spawn_args)
		spawn_exe = "/usr/bin/setsid"
		spawn_args = sg
		kopts.kill_pgrp = true
	var res := await _spawn_and_drain(host, spawn_exe, spawn_args, kopts, mem_bytes)
	if not own_disp.is_empty():
		stop_private_display(own_disp)
	return res

static func _spawn_and_drain(host: Node, exe: String, args: PackedStringArray, opts: Dictionary, mem_bytes: int) -> Dictionary:
	var log_path := str(opts.get("log_path", "")).simplify_path()
	var log_file: FileAccess = null
	if not log_path.is_empty():
		DirAccess.make_dir_recursive_absolute(log_path.get_base_dir())
		if not BoxIO.is_symlink(log_path):
			log_file = FileAccess.open(log_path, FileAccess.WRITE)

	var info := OS.execute_with_pipe(exe, args, true)
	if info.is_empty() or int(info.get("pid", -1)) <= 0:
		if log_file: log_file.close()
		return {"ok": false, "exit_code": -1, "error": "Could not launch sandboxed process.", "output": "", "truncated": false, "log_path": log_path}
	var pid: int = int(info.pid)
	var stdio: FileAccess = info.stdio
	var stderr_f: FileAccess = info.stderr

	# Bounded memory capture: stream straight to disk (capped at MAX_LOG_FILE_BYTES)
	# and keep only HEAD_KEEP_BYTES + rolling TAIL_KEEP_BYTES in RAM.
	var max_inline := int(opts.get("max_inline_chars", HEAD_KEEP_BYTES + TAIL_KEEP_BYTES))
	var head_cap := mini(HEAD_KEEP_BYTES, max_inline) if max_inline > 0 else HEAD_KEEP_BYTES
	var tail_cap := maxi(4096, max_inline - head_cap) if max_inline > 0 else TAIL_KEEP_BYTES
	var state := {
		"head": PackedByteArray(),
		"tail": PackedByteArray(),
		"total_bytes": 0,
		"disk_bytes": 0,
		"disk_capped": false,
		"mutex": Mutex.new()
	}
	var drain_fn := func(fa: FileAccess):
		if fa == null: return
		while fa.is_open():
			var buf := fa.get_buffer(4096)
			if buf.is_empty(): break
			state.mutex.lock()
			var n := buf.size()
			state.total_bytes = int(state.total_bytes) + n
			if log_file != null and not bool(state.disk_capped):
				var rem: int = MAX_LOG_FILE_BYTES - int(state.disk_bytes)
				if rem > 0:
					if n <= rem:
						log_file.store_buffer(buf)
						state.disk_bytes = int(state.disk_bytes) + n
					else:
						log_file.store_buffer(buf.slice(0, rem))
						state.disk_bytes = MAX_LOG_FILE_BYTES
						state.disk_capped = true
				else:
					state.disk_capped = true
			var head_sz: int = state.head.size()
			if head_sz < head_cap:
				var take_h := mini(n, head_cap - head_sz)
				if take_h == n:
					state.head.append_array(buf)
				else:
					state.head.append_array(buf.slice(0, take_h))
					var rest := buf.slice(take_h)
					state.tail.append_array(rest)
					if state.tail.size() > tail_cap:
						state.tail = state.tail.slice(state.tail.size() - tail_cap)
			else:
				if n >= tail_cap:
					state.tail = buf.slice(n - tail_cap)
				else:
					state.tail.append_array(buf)
					if state.tail.size() > tail_cap:
						state.tail = state.tail.slice(state.tail.size() - tail_cap)
			state.mutex.unlock()

	var t_out := Thread.new()
	var t_err := Thread.new()
	t_out.start(drain_fn.bind(stdio))
	t_err.start(drain_fn.bind(stderr_f))
	var cancelled: Callable = opts.get("cancelled", Callable())
	var timeout_ms := int(opts.get("timeout_ms", 0)) # 0 = no timeout (Stop is the limit!)
	var started_ms := Time.get_ticks_msec()
	var was_cancelled := false
	var timed_out := false
	var disk_full := false
	var kill_pgrp := bool(opts.get("kill_pgrp", false))
	var scope_unit := str(opts.get("scope_unit", ""))
	var min_free_disk := int(opts.get("min_free_disk_bytes", MIN_FREE_DISK_BYTES))
	var disk_check_dir := str(opts.get("overlay_upper", opts.get("work_dir", opts.get("home_dir", "/tmp"))))
	var last_disk_check := 0
	while OS.is_process_running(pid):
		if cancelled.is_valid() and cancelled.call():
			was_cancelled = true
			if not scope_unit.is_empty(): OS.execute(SYSTEMCTL, ["--user", "kill", "-s", "KILL", scope_unit])
			if kill_pgrp: OS.execute("/usr/bin/kill", ["-9", "--", "-%d" % pid])
			OS.kill(pid)
			break
		if timeout_ms > 0 and Time.get_ticks_msec() - started_ms >= timeout_ms:
			timed_out = true
			if not scope_unit.is_empty(): OS.execute(SYSTEMCTL, ["--user", "kill", "-s", "KILL", scope_unit])
			if kill_pgrp: OS.execute("/usr/bin/kill", ["-9", "--", "-%d" % pid])
			OS.kill(pid)
			break
		var now_ms := Time.get_ticks_msec()
		if min_free_disk > 0 and (last_disk_check == 0 or now_ms - last_disk_check >= 250):
			last_disk_check = now_ms
			var avail_b := free_disk_bytes(disk_check_dir)
			if avail_b >= 0 and avail_b < min_free_disk:
				disk_full = true
				if not scope_unit.is_empty(): OS.execute(SYSTEMCTL, ["--user", "kill", "-s", "KILL", scope_unit])
				if kill_pgrp: OS.execute("/usr/bin/kill", ["-9", "--", "-%d" % pid])
				OS.kill(pid)
				break
		if host and host.is_inside_tree():
			if DisplayServer.get_name() == "headless":
				OS.delay_msec(10)
			await host.get_tree().process_frame
		else:
			OS.delay_msec(10)
	t_out.wait_to_finish()
	t_err.wait_to_finish()
	if stdio and stdio.is_open(): stdio.close()
	if stderr_f and stderr_f.is_open(): stderr_f.close()
	if log_file != null:
		if bool(state.disk_capped):
			log_file.store_string("\n[Log capped on disk at %d MiB; total output was %d bytes.]\n" % [MAX_LOG_FILE_BYTES / 1048576, int(state.total_bytes)])
		log_file.flush()
		log_file.close()
	var exit_code := -1 if (was_cancelled or timed_out or disk_full) else OS.get_process_exit_code(pid)

	var head_str: String = state.head.get_string_from_utf8()
	var tail_str: String = state.tail.get_string_from_utf8()
	var total_bytes: int = int(state.total_bytes)
	var truncated: bool = total_bytes > (state.head.size() + state.tail.size())
	var shown := ""
	if not truncated:
		shown = head_str + tail_str
	else:
		var note := "\n... [Output truncated: showing first %d + last %d of %d bytes." % [state.head.size(), state.tail.size(), total_bytes]
		if not log_path.is_empty():
			note += " Full log saved at %s.] ...\n" % str(opts.get("log_rel", log_path))
		else:
			note += "] ...\n"
		shown = head_str + note + tail_str

	var oom := false
	if not was_cancelled and not timed_out and not disk_full and exit_code != 0:
		if exit_code == 137 or exit_code == 9 or "MemoryError" in shown or "Cannot allocate memory" in shown:
			oom = true
		if not scope_unit.is_empty() and FileAccess.file_exists(SYSTEMCTL):
			var sh := BoxIO.exec_capture(SYSTEMCTL, PackedStringArray(["--user", "show", scope_unit, "-p", "Result", "-p", "MemoryPeak"]), 512)
			if sh.ok:
				if "Result=oom-kill" in sh.output:
					oom = true
				elif exit_code == 143:
					for ln in str(sh.output).split("\n"):
						if ln.begins_with("MemoryPeak="):
							var pk := int(ln.substr(11).strip_edges())
							if pk > 0 and mem_bytes > 0 and pk >= int(float(mem_bytes) * 0.90):
								oom = true
			OS.execute(SYSTEMCTL, ["--user", "reset-failed", scope_unit])
	var err_msg := ""
	if was_cancelled: err_msg = "Stopped by user."
	elif disk_full: err_msg = "Process stopped: free disk space fell below the %s safety floor." % _fmt_gib(min_free_disk)
	elif timed_out: err_msg = "Command timed out."
	elif oom: err_msg = "Process stopped: hit the sandbox memory ceiling (%s)." % _fmt_gib(mem_bytes)
	elif exit_code != 0: err_msg = "Exited with code %d." % exit_code
	return {
		"ok": exit_code == 0 and not was_cancelled and not timed_out and not disk_full,
		"exit_code": exit_code,
		"cancelled": was_cancelled,
		"disk_full": disk_full,
		"oom": oom,
		"error": err_msg,
		"output": shown,
		"full_length": total_bytes,
		"truncated": truncated,
		"log_path": log_path
	}

# Probe what tools and Python packages actually work inside the closed box.
static func probe_tools(host: Node, tools_py_dir: String = "") -> Dictionary:
	var av := available()
	if not av.ok:
		return {"ok": false, "error": av.error, "summary": av.error}
	var tmp := OS.get_temp_dir().path_join("grove-probe-%d-%d" % [OS.get_process_id(), Time.get_ticks_usec()])
	DirAccess.make_dir_recursive_absolute(tmp)
	var py_code := "import importlib.util, json, shutil, sys\n" + \
		"mods = [m for m in ['numpy','scipy','PIL','cairo','trimesh','pygltflib','matplotlib'] if importlib.util.find_spec(m)]\n" + \
		"bins = [b for b in ['ffmpeg','magick','convert','blender','gcc'] if shutil.which(b)]\n" + \
		"print(json.dumps({'python': sys.version.split()[0], 'modules': mods, 'bins': bins}))\n"
	var py_res := await run_command(host, {
		"argv": [PYTHON, "-c", py_code],
		"work_dir": tmp,
		"tools_py_dir": tools_py_dir,
		"use_cgroup": false,
		"timeout_ms": 15000
	})
	var gd_res := await run_command(host, {
		"argv": ["godot", "--headless", "--version"],
		"work_dir": tmp,
		"use_cgroup": false,
		"timeout_ms": 15000
	})
	remove_tree(tmp)
	var py_out := str(py_res.get("output", "")).strip_edges()
	var parsed = JSON.parse_string(py_out) if not py_out.is_empty() else null
	var py_info: Dictionary = parsed if parsed is Dictionary else {}
	var godot_ver := str(gd_res.get("output", "")).strip_edges().get_slice("\n", 0)
	var parts := PackedStringArray(["godot (%s, headless or GPU Wayland display)" % (godot_ver if godot_ver else "4.8")])
	if py_info.has("python"):
		var mods: Array = py_info.get("modules", [])
		var mod_str := "stdlib" + ((", " + ", ".join(mods)) if not mods.is_empty() else "")
		parts.append("python3 %s (%s)" % [str(py_info.python), mod_str])
	for b in py_info.get("bins", []):
		parts.append(str(b))
	return {
		"ok": true,
		"godot": godot_ver,
		"python": str(py_info.get("python", "")),
		"modules": py_info.get("modules", []),
		"bins": py_info.get("bins", []),
		"summary": ", ".join(parts)
	}

# Start Play inside the closed box with ONLY the captain-approved openings:
# - game_dir bound read-only at /game
# - private save_dir bound at /home/player
# - /dev/dri/renderD128 + GPU's own single PCI folder only (never card1)
# - native Wayland socket only (refuses X11)
# - zero host sound socket: Master audio piped over private StreamPeerUDS
# - Play log lives strictly OUTSIDE save_dir so the game cannot symlink-overwrite host files
# - Uses whatever renderer and frame rate the game itself asks for (no hardcoded OpenGL3/30 FPS)
static func start_play(opts: Dictionary) -> Dictionary:
	var bwrap_bin := str(opts.get("bwrap_bin", BWRAP))
	var av := available(bwrap_bin)
	if not av.ok: return {"ok": false, "error": av.error}
	var game_dir := str(opts.get("game_dir", "")).simplify_path()
	var save_dir := str(opts.get("save_dir", "")).simplify_path()
	if game_dir.is_empty() or not DirAccess.dir_exists_absolute(game_dir):
		return {"ok": false, "error": "Missing game folder for Play."}
	if save_dir.is_empty():
		return {"ok": false, "error": "Missing private save folder for Play."}
	DirAccess.make_dir_recursive_absolute(save_dir)
	var log_path := str(opts.get("log_path", "")).simplify_path()
	if log_path.is_empty():
		log_path = save_dir.get_base_dir().path_join("logs/play.log")
	if log_path == save_dir or log_path.begins_with(save_dir + "/") or BoxIO.is_symlink(log_path) or BoxIO.is_symlink(log_path.get_base_dir()):
		return {"ok": false, "error": "Play log must live outside the sandbox-writable save folder and never be a symlink."}

	var wayland_sock := str(opts.get("wayland_socket", ""))
	if wayland_sock.is_empty():
		var wd := OS.get_environment("WAYLAND_DISPLAY")
		var rt := OS.get_environment("XDG_RUNTIME_DIR")
		if wd.is_empty() or rt.is_empty():
			return {"ok": false, "error": "Sandboxed Play requires a Wayland session (X11 is refused because X11 windows can read keystrokes from other apps)."}
		wayland_sock = wd if wd.begins_with("/") else rt.path_join(wd)
	if not FileAccess.file_exists(wayland_sock) and OS.execute("/usr/bin/test", ["-S", wayland_sock]) != 0:
		return {"ok": false, "error": "Wayland socket not found: %s" % wayland_sock}
	var sock_dir := OS.get_temp_dir().path_join("grove-play-aud-%d-%d" % [OS.get_process_id(), Time.get_ticks_usec()])
	DirAccess.make_dir_recursive_absolute(sock_dir)
	var audio_sock := sock_dir.path_join("audio.sock")
	var uds := UDSServer.new()
	var listen_err := uds.listen(audio_sock)
	if listen_err != OK:
		remove_tree(sock_dir)
		return {"ok": false, "error": "Could not open private Play audio pipe (err %d)." % listen_err}
	var b_args := _base_bwrap_args({
		"game_ro_dir": game_dir,
		"godot_cache_dir": str(opts.get("godot_cache_dir", "")),
		"mount_at": "/game",
		"chdir": "/game",
		"home_dir": save_dir,
		"home_mount": "/home/player",
		"gpu": true,
		"wayland_socket": wayland_sock,
		"headless_display": bool(opts.get("headless_display", false)),
		"audio_socket": audio_sock
	})
	var godot_args := PackedStringArray([
		"/opt/grove/godot", "--path", "/game",
		"--display-driver", "wayland",
		"--accessibility-driver", "dummy",
		"--audio-driver", "Dummy",
		"--script", "/opt/grove/helpers/play_boot.gd"
	])
	# Respect whatever renderer and FPS the game asks for; apply overrides only when explicitly requested.
	var rdrv := str(opts.get("rendering_driver", "")).strip_edges()
	if not rdrv.is_empty():
		godot_args.append_array(["--rendering-driver", rdrv])
	if int(opts.get("max_fps", 0)) > 0:
		godot_args.append_array(["--max-fps", str(int(opts.max_fps))])
	if int(opts.get("quit_after", 0)) > 0:
		godot_args.append_array(["--quit-after", str(int(opts.quit_after))])
	var extra_user: Array = opts.get("user_args", [])
	if not extra_user.is_empty():
		godot_args.append("--")
		for u in extra_user: godot_args.append(str(u))
	b_args.append("--")
	b_args.append_array(godot_args)
	var mem_bytes := int(opts.get("memory_bytes", memory_limit_bytes()))
	var wrapped := _wrap_exec(bwrap_bin, b_args, mem_bytes, bool(opts.get("use_cgroup", true)))

	DirAccess.make_dir_recursive_absolute(log_path.get_base_dir())
	var log_file := FileAccess.open(log_path, FileAccess.WRITE)
	var proc := OS.execute_with_pipe(wrapped.exe, wrapped.args, true)
	if proc.is_empty() or int(proc.get("pid", -1)) <= 0:
		if log_file: log_file.close()
		uds.stop()
		remove_tree(sock_dir)
		return {"ok": false, "error": "Could not launch sandboxed Play."}
	var pid: int = int(proc.pid)
	var state := {"tail": PackedByteArray(), "disk_bytes": 0, "mutex": Mutex.new()}
	var drain := func(fa: FileAccess):
		if fa == null: return
		while fa.is_open():
			var buf := fa.get_buffer(4096)
			if buf.is_empty(): break
			state.mutex.lock()
			if log_file != null and int(state.disk_bytes) < MAX_PLAY_LOG_BYTES:
				var take := mini(buf.size(), MAX_PLAY_LOG_BYTES - int(state.disk_bytes))
				log_file.store_buffer(buf if take == buf.size() else buf.slice(0, take))
				state.disk_bytes = int(state.disk_bytes) + take
			state.tail.append_array(buf)
			if state.tail.size() > 16384:
				state.tail = state.tail.slice(state.tail.size() - 16384)
			state.mutex.unlock()
	var t1 := Thread.new(); t1.start(drain.bind(proc.stdio))
	var t2 := Thread.new(); t2.start(drain.bind(proc.stderr))
	_active_play_pids[save_dir] = pid
	return {
		"ok": true,
		"pid": pid,
		"scope_unit": wrapped.scope_unit,
		"stdio": proc.stdio,
		"stderr": proc.stderr,
		"threads": [t1, t2],
		"log_file": log_file,
		"log_state": state,
		"log_path": log_path,
		"save_dir": save_dir,
		"sock_dir": sock_dir,
		"audio_server": uds,
		"audio_peer": null,
		"audio_header_read": false,
		"audio_mix_rate": 44100,
		"audio_rx_bytes": 0,
		"audio_peak": 0.0
	}

# Pump piped PCM frames from the sandboxed Play process into a host
# AudioStreamGeneratorPlayback (or measure/count them if playback is null).
static func poll_play_audio(handle: Dictionary, playback: AudioStreamGeneratorPlayback = null) -> int:
	# Guard free disk floor while Play is running so a save loop cannot fill host disk.
	var now_ms := Time.get_ticks_msec()
	if now_ms - int(handle.get("last_disk_check", 0)) >= 500:
		handle.last_disk_check = now_ms
		var sdir := str(handle.get("save_dir", ""))
		var min_d := int(handle.get("min_free_disk_bytes", MIN_FREE_DISK_BYTES))
		if not sdir.is_empty() and min_d > 0:
			var av_b := free_disk_bytes(sdir)
			if av_b >= 0 and av_b < min_d:
				handle.disk_full = true
				var p := int(handle.get("pid", -1))
				if p > 0 and OS.is_process_running(p):
					var su := str(handle.get("scope_unit", ""))
					if not su.is_empty(): OS.execute(SYSTEMCTL, ["--user", "kill", "-s", "KILL", su])
					OS.kill(p)
				return 0
	var uds: UDSServer = handle.get("audio_server")
	if uds == null: return 0
	if handle.audio_peer == null and uds.is_connection_available():
		handle.audio_peer = uds.take_connection()
	var peer: StreamPeerUDS = handle.audio_peer
	if peer == null: return 0
	peer.poll()
	if peer.get_status() != StreamPeerSocket.STATUS_CONNECTED: return 0
	var avail := peer.get_available_bytes()
	if not handle.audio_header_read:
		if avail < 8: return 0
		var h := peer.get_data(8)
		if h[0] == OK and h[1].size() == 8 and h[1].decode_u32(0) == 0x47525641:
			handle.audio_mix_rate = int(h[1].decode_u32(4))
			handle.audio_header_read = true
			avail -= 8
		else:
			return 0
	var frame_bytes := int(avail / 8) * 8
	if frame_bytes <= 0: return 0
	var got := peer.get_data(frame_bytes)
	if got[0] != OK: return 0
	var raw: PackedByteArray = got[1]
	handle.audio_rx_bytes = int(handle.audio_rx_bytes) + raw.size()
	var frames := int(raw.size() / 8)
	var peak := float(handle.get("audio_peak", 0.0))
	for i in mini(frames, 128):
		var off := i * 8
		peak = maxf(peak, maxf(absf(raw.decode_float(off)), absf(raw.decode_float(off + 4))))
	handle.audio_peak = peak
	if playback != null and frames > 0:
		var push_n := mini(frames, playback.get_frames_available())
		if push_n > 0:
			var vecs := PackedVector2Array()
			vecs.resize(push_n)
			for i in push_n:
				var off := i * 8
				vecs[i] = Vector2(raw.decode_float(off), raw.decode_float(off + 4))
			playback.push_buffer(vecs)
	return frames

static func stop_play(handle: Dictionary) -> Dictionary:
	if handle.is_empty(): return {}
	var pid: int = int(handle.get("pid", -1))
	var scope_unit := str(handle.get("scope_unit", ""))
	var killed := false
	if pid > 0 and OS.is_process_running(pid):
		if not scope_unit.is_empty():
			OS.execute(SYSTEMCTL, ["--user", "kill", "-s", "KILL", scope_unit])
		OS.kill(pid)
		killed = true
	for t in handle.get("threads", []):
		if t is Thread and t.is_started(): t.wait_to_finish()
	if handle.get("stdio") is FileAccess and handle.stdio.is_open(): handle.stdio.close()
	if handle.get("stderr") is FileAccess and handle.stderr.is_open(): handle.stderr.close()
	if handle.get("log_file") is FileAccess and handle.log_file.is_open():
		handle.log_file.flush()
		handle.log_file.close()
	if handle.get("audio_peer") is StreamPeerUDS: handle.audio_peer.disconnect_from_host()
	if handle.get("audio_server") is UDSServer: handle.audio_server.stop()
	var sock_dir := str(handle.get("sock_dir", ""))
	if not sock_dir.is_empty(): remove_tree(sock_dir)
	var text := ""
	var lp := str(handle.get("log_path", "")).simplify_path()
	var save_dir := str(handle.get("save_dir", "")).simplify_path()
	if not save_dir.is_empty():
		_active_play_pids.erase(save_dir)
	if handle.has("log_state"):
		var raw_bytes: PackedByteArray = handle.log_state.get("tail", handle.log_state.get("chunks", PackedByteArray()))
		text = raw_bytes.get_string_from_utf8()
		# Never write to a log_path inside save_dir or through any symlink!
		var unsafe_lp := lp.is_empty() or BoxIO.is_symlink(lp) or (not save_dir.is_empty() and (lp == save_dir or lp.begins_with(save_dir + "/")))
		if not unsafe_lp and handle.get("log_file") == null:
			BoxIO.write_host_file_safe(lp, raw_bytes)
	return {
		"exit_code": -1 if killed else (OS.get_process_exit_code(pid) if pid > 0 else 0),
		"log": text,
		"log_path": lp,
		"audio_rx_bytes": int(handle.get("audio_rx_bytes", 0)),
		"audio_peak": float(handle.get("audio_peak", 0.0)),
		"audio_mix_rate": int(handle.get("audio_mix_rate", 44100))
	}

# Inspect an overlay upper directory accurately without invoking /bin/sh:
# - Handles overlayfs 0,0 char whiteouts (both files AND deleted directories!)
# - Handles opaque directories (user.overlay.opaque / trusted.overlay.opaque = "y")
#   created when a folder is deleted and recreated inside the box!
# - Ignores .godot/, .grove_logs/, *.uid, and untouched *.import cache churn
# - Flags any symlink or non-regular special file (FIFO/socket/device) as refused.
static func overlay_changes(base_dir: String, upper_dir: String) -> Dictionary:
	if not DirAccess.dir_exists_absolute(upper_dir):
		return {"ok": true, "added": [], "modified": [], "deleted": [], "symlinks": [], "unsafe_names": [], "oversized": [], "total_bytes": 0, "disk_bytes": 0}
	var py := """
import json, os, stat, sys
base, upper = sys.argv[1], sys.argv[2]
max_file = int(sys.argv[3])
ignored = {'.godot', '.grove_logs'}
added, modified, deleted_set, symlinks, unsafe_names, oversized = [], [], set(), [], [], []
upper_files = set()
total_bytes = 0
disk_bytes = 0

def bad_name(rel_p):
    if '\\\\' in rel_p:
        return True
    for ch in rel_p:
        o = ord(ch)
        if o < 32 or o == 127:
            return True
    for seg in rel_p.split('/'):
        if seg in ('', '.', '..'):
            return True
    return False

def walk_base_files(rel_dir):
    out = []
    bdir = os.path.join(base, rel_dir) if rel_dir else base
    if not os.path.isdir(bdir) or os.path.islink(bdir):
        return out
    for r, ds, fs in os.walk(bdir):
        rr = os.path.relpath(r, base)
        if rr == '.':
            ds[:] = [d for d in ds if d not in ignored]
        for fn in fs:
            rel = fn if rr == '.' else os.path.join(rr, fn)
            rel_p = rel.replace(os.sep, '/')
            top = rel_p.split('/')[0]
            if top in ignored or rel_p.endswith('.uid'):
                continue
            out.append(rel_p)
    return out

def is_opaque_dir(path):
    try:
        for attr in os.listxattr(path):
            if attr in ('user.overlay.opaque', 'trusted.overlay.opaque'):
                if os.getxattr(path, attr) == b'y':
                    return True
    except OSError:
        pass
    return False

opaque_dirs = []
for root, dirs, files in os.walk(upper):
    rel_root = os.path.relpath(root, upper)
    if rel_root == '.':
        dirs[:] = [d for d in dirs if d not in ignored]
    else:
        rr_posix = rel_root.replace(os.sep, '/')
        if bad_name(rr_posix):
            unsafe_names.append(rr_posix)
        if is_opaque_dir(root):
            opaque_dirs.append(rr_posix)
    for name in sorted(files + dirs):
        p = os.path.join(root, name)
        rel = name if rel_root == '.' else os.path.join(rel_root, name)
        rel_posix = rel.replace(os.sep, '/')
        top = rel_posix.split('/')[0]
        if top in ignored or rel_posix.endswith('.uid'):
            continue
        if bad_name(rel_posix):
            unsafe_names.append(rel_posix)
            continue
        st = os.lstat(p)
        if stat.S_ISLNK(st.st_mode):
            symlinks.append(rel_posix)
        elif stat.S_ISCHR(st.st_mode) and st.st_rdev == 0:
            bp = os.path.join(base, rel)
            if os.path.isdir(bp) and not os.path.islink(bp):
                for bf in walk_base_files(rel):
                    deleted_set.add(bf)
            else:
                deleted_set.add(rel_posix)
        elif stat.S_ISREG(st.st_mode):
            upper_files.add(rel_posix)
            total_bytes += st.st_size
            disk_bytes += getattr(st, 'st_blocks', 0) * 512
            if st.st_size > max_file:
                oversized.append({'rel': rel_posix, 'bytes': st.st_size})
            if os.path.exists(os.path.join(base, rel)):
                modified.append(rel_posix)
            else:
                added.append(rel_posix)
        elif not stat.S_ISDIR(st.st_mode):
            symlinks.append(rel_posix)

for odir in opaque_dirs:
    for bf in walk_base_files(odir):
        if bf not in upper_files:
            deleted_set.add(bf)

touched_assets = set(added) | set(modified)
modified = [r for r in modified if not (r.endswith('.import') and r[:-7] not in touched_assets)]
print(json.dumps({
    'ok': True,
    'added': sorted(added),
    'modified': sorted(modified),
    'deleted': sorted(deleted_set),
    'symlinks': sorted(symlinks),
    'unsafe_names': sorted(set(unsafe_names)),
    'oversized': oversized,
    'total_bytes': total_bytes,
    'disk_bytes': disk_bytes
}))
"""
	var r := BoxIO.exec_capture(PYTHON, PackedStringArray(["-c", py, base_dir, upper_dir, str(BoxIO.DEFAULT_MAX_READ_BYTES)]), 8 * 1024 * 1024)
	if not r.ok or str(r.output).strip_edges().is_empty():
		return {"ok": false, "error": "Could not scan overlay changes."}
	var parsed = JSON.parse_string(str(r.output).strip_edges())
	if not parsed is Dictionary:
		return {"ok": false, "error": "Invalid overlay scan output."}
	return parsed

# Remove a directory tree cleanly, fixing overlayfs mode-000 work/work dirs first.
static func remove_tree(abs_dir: String) -> void:
	if abs_dir.is_empty() or not DirAccess.dir_exists_absolute(abs_dir):
		return
	OS.execute("/usr/bin/chmod", ["-R", "u+rwx", abs_dir])
	OS.execute("/usr/bin/rm", ["-rf", abs_dir])
