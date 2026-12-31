@tool
extends RefCounted
## Keeps one Godot editor open during a build turn, in its own sandbox with its
## own copy of that build's files, so an import takes milliseconds instead of
## starting an editor each time. In the build's commands a stand-in for godot
## passes imports of /work to it (sandbox_helpers/warm_import.txt) and starts the
## real Godot for everything else, or when this editor is missing or fails.
## importer is {} while no editor is open.

const BoxIO = preload("res://addons/grove/box_io.gd")
const Sandbox = preload("res://addons/grove/sandbox.gd")

const HELPER := "/opt/grove/helpers/warm_import.txt"
const STAND_IN := """#!/bin/sh
import=
[ "$PWD" = /work ] || exec /opt/grove/engine/godot "$@"
for arg; do case "$arg" in
	--import) import=1 ;;
	--headless|--path|/work|.|--quit|--audio-driver|Dummy) ;;
	*) exec /opt/grove/engine/godot "$@" ;;
esac; done
[ "$import" ] || exec /opt/grove/engine/godot "$@"
exec /usr/bin/python3 -I %s "$@"
""" % HELPER
# flock keeps the lock until the editor ends, which is how the helper sees that it runs.
const EDITOR := "exec /usr/bin/flock -F /home/sandbox/open /opt/grove/godot --headless --audio-driver Dummy --log-file /home/sandbox/log --editor --path /work --script /opt/grove/helpers/warm_importer.gd >/dev/null 2>&1"

static func is_open(importer: Dictionary) -> bool:
	return importer.has("pid") and OS.is_process_running(importer.pid)

# Open the editor, or a new one if this one would run old code or got stuck in an import.
static func open(host: Node, importer: Dictionary, dirs: Dictionary, overlay: Dictionary, cancelled: Callable) -> void:
	var dir := str(overlay.dir).path_join("importer")
	var home := dir.path_join("shared/home")
	if not Sandbox.Paths.overlay_error(overlay.dir).is_empty(): return
	if is_open(importer) and not FileAccess.file_exists(home.path_join("stale")) and not FileAccess.file_exists(home.path_join("request")): return
	close(importer)
	Sandbox.remove_tree(dir)
	DirAccess.make_dir_recursive_absolute(home)
	DirAccess.make_dir_recursive_absolute(dir.path_join("shared/project"))
	BoxIO.write_host_file_safe(dir.path_join("godot"), STAND_IN.to_utf8_buffer())
	BoxIO.exec_capture("/usr/bin/chmod", ["+x", dir.path_join("godot")])
	importer.dir = dir
	var copied := await Sandbox.run_command(host, {
		"argv": [Sandbox.PYTHON, "-I", HELPER, "copy"], "import_dir": dir, "cancelled": cancelled,
		"base_dir": dirs.game, "overlay_upper": overlay.upper, "overlay_work": overlay.work
	})
	if not copied.ok:
		close(importer)
		return
	var args := Sandbox._base_bwrap_args({"work_dir": dir.path_join("shared/project"), "home_dir": home})
	if args.is_empty():
		close(importer)
		return
	args.append_array(["--", "/bin/sh", "-c", EDITOR])
	var wrapped := Sandbox._wrap_exec(Sandbox.BWRAP, args, Sandbox.memory_limit_bytes(), true)
	importer.merge(OS.execute_with_pipe(wrapped.exe, wrapped.args, false))
	importer.scope_unit = wrapped.scope_unit

static func close(importer: Dictionary) -> void:
	if importer.has("pid"):
		var scope_unit := str(importer.scope_unit)
		if not scope_unit.is_empty(): BoxIO.exec_capture(Sandbox.SYSTEMCTL, ["--user", "kill", "-s", "KILL", scope_unit])
		Sandbox._kill_proc_tree(importer.pid)
		while OS.is_process_running(importer.pid): OS.delay_msec(5)
		if not scope_unit.is_empty(): BoxIO.exec_capture(Sandbox.SYSTEMCTL, ["--user", "reset-failed", scope_unit])
		importer.stdio.close()
		importer.stderr.close()
	Sandbox.remove_tree(str(importer.get("dir", "")))
	importer.clear()
