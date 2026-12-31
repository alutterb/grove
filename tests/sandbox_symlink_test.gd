extends SceneTree
## Exercise the host boundary even on Linux builders without user namespaces.

const BoxIO = preload("res://addons/grove/box_io.gd")
const FreeMake = preload("res://addons/grove/free_make.gd")
const Sandbox = preload("res://addons/grove/sandbox.gd")
const Index = preload("res://addons/grove/free_index.gd")
const JOB := "job-1-0123abcd"
const OVERLAY := "overlays/" + JOB

var checks := 0
var failures := 0
var tmp: String
var probe: String

func _check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		printerr("FAILED: ", message)

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	if OS.get_name() != "Linux":
		print("SKIPPED sandbox_symlink_test: 0 checks, Linux only")
		quit()
		return
	tmp = OS.get_temp_dir().path_join("grove-links-%d-%d" % [OS.get_process_id(), Time.get_ticks_usec()])
	_check(DirAccess.make_dir_absolute(tmp) == OK, "create disposable folder")
	# Even the bubblewrap availability probe must be unreachable on refusal.
	probe = tmp.path_join("probe")
	_check(BoxIO.write_regular_text(tmp, "probe", "#!/bin/sh\n: > \"$0.called\"\nexit 1\n").ok, "write probe")
	_check(FileAccess.set_unix_permissions(probe, FileAccess.UNIX_READ_OWNER | FileAccess.UNIX_EXECUTE_OWNER) == OK, "make probe executable")
	for rel in ["", "game", "game/.godot", "game/.grove_ref", "game/.grove_logs",
			"active_overlay.json", ".godot", "overlays", "home_dir", "chat", "chat/ref", "chat/views",
			"logs", "saves", "shader_cache", "godot_cache", "views/watch", "views/latest"]:
		await _linked_project(rel)
	for rel in ["", "/upper", "/work", "/home_dir", "/out", "/logs", "/upper/.godot",
			"/upper/.grove_logs", "/upper/.grove_ref", "/importer", "/importer/shared",
			"/importer/shared/home", "/importer/shared/project"]:
		await _linked_project(OVERLAY + rel)
	await _other_mounts()
	await _linked_parent()
	_linked_temp()
	await _normal_overlay()
	_check(not FileAccess.file_exists(probe + ".called"), "no unsafe request reached bubblewrap")
	Sandbox.remove_tree(tmp)
	_check(not DirAccess.dir_exists_absolute(tmp), "removed disposable folder")
	print("%s sandbox_symlink_test: %d checks, %d failures" % ["PASS" if failures == 0 else "FAILED", checks, failures])
	quit(0 if failures == 0 else 1)

func _refused(opts: Dictionary, label: String) -> void:
	opts.bwrap_bin = probe
	opts.argv = ["true"]
	var result := await Sandbox.run_command(null, opts)
	_check(not result.ok and result.exit_code == -1 and "symlink" in str(result.error).to_lower(),
			"refuse command before launch for " + label)
	_check(not FileAccess.file_exists(probe + ".called"), "no launch for " + label)

func _linked_project(rel: String) -> void:
	var parent := tmp.path_join("case-%d" % checks)
	var project := parent.path_join("project")
	var ov := FreeMake.open_overlay(project, JOB)
	_check(ov.ok, "created game copy")
	_check(BoxIO.write_regular_text(project, "active_overlay.json", JSON.stringify({"id": JOB})).ok, "recorded overlay")
	# Leave a missing mount point so premature directory creation is visible.
	DirAccess.remove_absolute(str(ov.upper).path_join(".grove_logs"))
	var path := project if rel.is_empty() else project.path_join(rel)
	if rel != "active_overlay.json":
		_check(DirAccess.make_dir_recursive_absolute(path) == OK, "prepare " + rel)
	var outside := parent.path_join("outside")
	_check(DirAccess.rename_absolute(path, outside) == OK, "move fixture " + rel)
	var depth := 0 if rel.is_empty() else rel.count("/") + 1
	_check(DirAccess.open(path.get_base_dir()).create_link("../".repeat(depth) + "outside", path.get_file()) == OK,
			"link " + rel)
	var before := _contents(outside)
	_check(FreeMake.resume_overlay(project).is_empty(), "refuse resume for " + rel)
	_check(not FreeMake.open_overlay(project).ok, "refuse opening unsafe state for " + rel)
	_check(not FreeMake.open_overlay(project, JOB).ok, "refuse explicit overlay for " + rel)
	await _refused({"base_dir": ov.dirs.game, "overlay_upper": ov.upper, "overlay_work": ov.work,
			"home_dir": project.path_join("home_dir"), "logs_ro_dir": ov.logs, "ref_ro_dir": ov.dirs.chat_ref}, rel)
	_check(_contents(outside) == before, "outside unchanged for " + rel)

func _contents(path: String) -> Dictionary:
	if FileAccess.file_exists(path): return {"file": FileAccess.get_sha256(path)}
	var tree := {}
	var dir := DirAccess.open(path)
	dir.include_hidden = true
	for name in dir.get_files() + dir.get_directories():
		tree[name] = _contents(path.path_join(name))
	return tree

func _other_mounts() -> void:
	var work := tmp.path_join("plain")
	DirAccess.make_dir_absolute(work)
	var dir := DirAccess.open(tmp)
	_check(dir.create_link("plain", "alias") == OK, "in-tree link")
	_check(dir.create_link("absent", "dangling") == OK, "dangling link")
	var alias := tmp.path_join("alias")
	_check(not FreeMake.init_project(alias + "/../plain").ok, "validate raw project path")
	_check(dir.create_link("plain", ".data") == OK, "linked shader target parent")
	await _refused({"work_dir": work, "home_dir": tmp, "game_title": "Demo",
			"shader_cache_dir": work}, "shader target")
	await _refused({"work_dir": work, "pasta_net": {"resolv": alias.path_join("dns"),
			"hosts": tmp.path_join("hosts"), "nft": tmp.path_join("rules")}}, "network staging")
	for key in ["work_dir", "game_ro_dir", "godot_cache_dir", "shader_cache_dir", "logs_ro_dir",
			"ref_ro_dir", "home_dir", "log_path", "import_dir"]:
		var opts := {"work_dir": work}
		opts[key] = alias.path_join("child/leaf")
		await _refused(opts, key)
	await _refused({"work_dir": work, "home_dir": tmp.path_join("dangling")}, "dangling link")
	await _refused({"work_dir": alias + "/../plain"}, "unnormalized input")
	_check(not DirAccess.dir_exists_absolute(work.path_join("child")), "no directories created through alias")
	var view := await Index.render_view(null, {"game_dir": work, "out_dir": alias.path_join("render")})
	_check(not view.ok and "symlink" in str(view.error), "refuse linked render parent")
	_check(not DirAccess.dir_exists_absolute(work.path_join("render")), "no preview through alias")
	var play := Sandbox.start_play({"game_dir": work, "save_dir": alias.path_join("saves"), "bwrap_bin": probe})
	_check(not play.ok and "symlink" in str(play.error).to_lower(), "Play rejects linked save parent")
	_check(not DirAccess.dir_exists_absolute(work.path_join("saves")), "Play created no saves through alias")

# Games may live on another disk reached through a link. Only links above the
# project folder are followed.
func _linked_parent() -> void:
	var disk := tmp.path_join("disk")
	DirAccess.make_dir_absolute(disk)
	var dir := DirAccess.open(tmp)
	_check(dir.create_link("disk", "hop") == OK and dir.create_link(tmp.path_join("hop"), "Games") == OK, "chained parent links")
	var games := tmp.path_join("Games")
	var made := FreeMake.create_blank(games, "Demo")
	_check(made.ok, "create a game under a linked parent")
	var project := games.path_join("Demo")
	var ov := FreeMake.open_overlay(project)
	_check(ov.ok and ov.dir.begins_with(BoxIO.real_path(disk).path_join("Demo") + "/"), "build uses the resolved project folder")
	_check(FreeMake.resume_overlay(project).get("id") == ov.id, "resume under a linked parent")
	_check(Sandbox.Paths.build_error(project, ov).is_empty(), "build under a linked parent is accepted")
	_check(FreeMake.append_chat(project, {"role": "user", "text": "hi"}).ok and FreeMake.load_chat(project).size() == 1, "chat under a linked parent")
	if Sandbox.available().ok:
		var result := await Sandbox.run_command(null, {
			"base_dir": ov.dirs.game, "overlay_upper": ov.upper, "overlay_work": ov.work,
			"home_dir": ov.out, "argv": ["/bin/sh", "-c", "echo ok > /work/test.txt"], "use_cgroup": false
		})
		_check(result.ok and FileAccess.file_exists(ov.upper.path_join("test.txt")), "command runs under a linked parent")
	_check("taken" not in str(FreeMake.create_blank(games, "Demo").error), "a used folder is not called a taken name")
	_check(DirAccess.open(disk).create_link("Demo", "Linked") == OK, "linked project folder")
	_check("symlink" in str(FreeMake.create_blank(games, "Linked").error), "name the link when creating a game")
	_check(not FreeMake.init_project(games.path_join("Linked")).ok, "refuse a linked project folder under a linked parent")
	_check(BoxIO.write_regular_text(disk, "File", "x").ok and "taken" in str(FreeMake.create_blank(games, "File").error), "a file takes the name")
	DirAccess.rename_absolute(ov.dirs.overlays, disk.path_join("outside"))
	DirAccess.open(disk.path_join("Demo")).create_link("../outside", "overlays")
	_check(FreeMake.resume_overlay(project).is_empty() and not FreeMake.open_overlay(project).ok, "refuse linked overlays under a linked parent")
	FreeMake.discard_overlay(ov)
	_check(DirAccess.dir_exists_absolute(disk.path_join("outside").path_join(ov.id)), "discard does not follow linked overlays")

# Repeat every check where /tmp itself is a link to another folder.
func _linked_temp() -> void:
	if BoxIO.is_symlink("/tmp") or not Sandbox.available().ok: return
	var temp := tmp.path_join("temp")
	DirAccess.make_dir_absolute(temp)
	var args := PackedStringArray(["--die-with-parent"])
	var root := DirAccess.open("/")
	for name in root.get_directories():
		if name == "tmp": continue
		if root.is_link(name): args.append_array(["--symlink", root.read_link(name), "/" + name])
		else: args.append_array(["--dev-bind", "/" + name, "/" + name])
	args.append_array(["--bind", temp, "/scratch", "--symlink", "scratch", "/tmp",
			OS.get_executable_path(), "--headless", "--path", ProjectSettings.globalize_path("res://"),
			"--script", "res://tests/sandbox_symlink_test.gd"])
	var run := BoxIO.exec_capture(Sandbox.BWRAP, args)
	_check(run.ok and "PASS sandbox_symlink_test" in run.output, "all checks pass when /tmp is a link: " + str(run.output).right(2000))
	_check(DirAccess.get_files_at(temp).is_empty() and DirAccess.get_directories_at(temp).is_empty(), "nothing left in the linked temporary folder")

func _normal_overlay() -> void:
	var project := tmp.path_join("normal project")
	var ov := FreeMake.open_overlay(project)
	_check(ov.ok and FreeMake.resume_overlay(project).get("id") == ov.id, "resume ordinary overlay")
	_check(not FreeMake.open_overlay(project, "../other").ok, "explicit id must be a single component")
	if Sandbox.available().ok:
		var changed := project.path_join("late_home")
		var late := await Sandbox.run_command(null, {
			"work_dir": ov.dirs.game, "home_dir": changed, "argv": ["true"],
			"cancelled": func():
				DirAccess.open(project).create_link("saves", "late_home")
				return false
		})
		_check(not late.ok and late.exit_code == -1 and BoxIO.is_symlink(changed), "recheck after command setup")
		var result := await Sandbox.run_command(null, {
			"base_dir": ov.dirs.game, "overlay_upper": ov.upper, "overlay_work": ov.work,
			"logs_ro_dir": ov.logs, "ref_ro_dir": ov.dirs.chat_ref, "home_dir": ov.out,
			"argv": ["/bin/sh", "-c", "echo ok > /work/test.txt && echo done"], "use_cgroup": false
		})
		_check(result.ok and "done" in result.output, "ordinary command runs")
		_check(BoxIO.read_regular_text(ov.upper, "test.txt").get("text") == "ok\n", "ordinary overlay receives writes")
	FreeMake.discard_overlay(ov)
