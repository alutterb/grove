@tool
extends RefCounted
## Plain download/package ledger and sandboxed Python wheel pre-seeder.
## Programs inside the sandbox reach the public internet directly through
## pasta + nftables (host & local network closed); Grove keeps no host-side
## URL allowlist or host HTTP downloader, only a plain record of downloads
## and packages installed where easy.

const BoxIO = preload("res://addons/grove/box_io.gd")
const Sandbox = preload("res://addons/grove/sandbox.gd")

const DEFAULT_PYTHON_PACKAGES := ["numpy", "scipy"]

static func load_ledger(ledger_path: String) -> Array:
	if ledger_path.is_empty(): return []
	var r := BoxIO.read_plain_json(ledger_path.get_base_dir(), ledger_path.get_file())
	return r.data if (r.ok and r.data is Array) else []

static func record_download(ledger_path: String, entry: Dictionary) -> void:
	if ledger_path.is_empty(): return
	var rows := load_ledger(ledger_path)
	rows.append(entry)
	BoxIO.write_host_file_safe(ledger_path, (JSON.stringify(rows, "  ") + "\n").to_utf8_buffer())

# Record plain provenance when a model command invokes curl/wget/git/pip.
static func record_command_if_download(ledger_path: String, raw_cmd: Array, exit_code: int) -> void:
	if ledger_path.is_empty() or raw_cmd.is_empty(): return
	var prog := str(raw_cmd[0]).get_file().to_lower()
	var joined := " ".join(raw_cmd)
	var is_dl := prog in ["curl", "wget", "pip", "pip3"]
	if prog == "git" and raw_cmd.size() >= 2 and str(raw_cmd[1]) in ["clone", "fetch", "pull", "ls-remote"]:
		is_dl = true
	if (prog in ["python", "python3"]) and ("-m pip" in joined):
		is_dl = true
	if not is_dl:
		return
	var urls := []
	for tok in raw_cmd:
		var s := str(tok)
		if "://" in s:
			urls.append(s)
	record_download(ledger_path, {
		"kind": "command",
		"command": joined.left(400),
		"urls": urls,
		"exit_code": exit_code,
		"at": Time.get_datetime_string_from_system(true, true) + "Z"
	})

# Pre-install default scientific Python wheels (e.g. numpy, scipy) inside the
# pasta + nft + bwrap box into Grove's shared read-only /opt/grove/py folder.
# Skips cleanly when internet access is turned off or pasta/nft is absent.
static func ensure_python_packages(host_node: Node, packages: Array, tools_py_dir: String, ledger_path: String, opts: Dictionary = {}) -> Dictionary:
	if packages.is_empty():
		return {"ok": true, "installed": [], "missing_before": [], "errors": []}
	var tmp := OS.get_temp_dir().path_join("grove-pychk-%d-%d" % [OS.get_process_id(), Time.get_ticks_usec()])
	DirAccess.make_dir_recursive_absolute(tmp)
	var check_code := "import importlib.util, json, sys\nprint(json.dumps([m for m in sys.argv[1:] if not importlib.util.find_spec(m)]))\n"
	var argv := [Sandbox.PYTHON, "-c", check_code]
	for p in packages: argv.append(str(p))
	var cancelled: Callable = opts.get("cancelled", Callable())
	if cancelled.is_valid() and cancelled.call():
		Sandbox.remove_tree(tmp)
		return {"ok": false, "cancelled": true, "installed": [], "missing_before": packages, "errors": ["Stopped by user."]}
	var chk := await Sandbox.run_command(host_node, {
		"argv": argv,
		"work_dir": tmp,
		"tools_py_dir": tools_py_dir,
		"internet": false,
		"cancelled": cancelled,
		"use_cgroup": false,
		"timeout_ms": 15000
	})
	if chk.get("cancelled", false) or (cancelled.is_valid() and cancelled.call()):
		Sandbox.remove_tree(tmp)
		return {"ok": false, "cancelled": true, "installed": [], "missing_before": packages, "errors": ["Stopped by user."]}
	var out_s := str(chk.get("output", "")).strip_edges()
	var parsed = JSON.parse_string(out_s) if not out_s.is_empty() else null
	var missing: Array = parsed if parsed is Array else packages
	if missing.is_empty():
		Sandbox.remove_tree(tmp)
		return {"ok": true, "installed": [], "missing_before": [], "errors": []}
	if not bool(opts.get("internet", true)):
		Sandbox.remove_tree(tmp)
		return {"ok": false, "skipped_offline": true, "installed": [], "missing_before": missing, "errors": ["Internet access is turned off."]}
	var pasta_bin := str(opts.get("pasta_bin", Sandbox.PASTA))
	var nft_bin := str(opts.get("nft_bin", Sandbox.NFT))
	var nav := Sandbox.public_internet_available(pasta_bin, nft_bin)
	if not nav.ok:
		Sandbox.remove_tree(tmp)
		return {"ok": false, "skipped_offline": true, "installed": [], "missing_before": missing, "errors": [str(nav.error)]}
	DirAccess.make_dir_recursive_absolute(tools_py_dir)
	var pip_argv := [
		Sandbox.PYTHON, "-m", "pip", "install",
		"--only-binary=:all:", "--no-input", "--no-cache-dir", "--root-user-action=ignore",
		"--target", "/opt/grove/py_rw"
	]
	for pkg in missing:
		pip_argv.append(str(pkg))
	var inst := await Sandbox.run_command(host_node, {
		"argv": pip_argv,
		"work_dir": tmp,
		"extra_rw_binds": [[tools_py_dir, "/opt/grove/py_rw"]],
		"internet": true,
		"pasta_bin": pasta_bin,
		"nft_bin": nft_bin,
		"cancelled": opts.get("cancelled", Callable()),
		"use_cgroup": false
	})
	Sandbox.remove_tree(tmp)
	if not inst.ok:
		return {"ok": false, "installed": [], "missing_before": missing, "errors": [str(inst.error) + "\n" + str(inst.output).right(800)]}
	record_download(ledger_path, {
		"kind": "python_packages",
		"packages": missing,
		"command": " ".join(pip_argv),
		"exit_code": int(inst.exit_code),
		"at": Time.get_datetime_string_from_system(true, true) + "Z"
	})
	return {"ok": true, "installed": missing, "missing_before": missing, "errors": []}

static func credits_text(ledger_path: String) -> String:
	var rows := load_ledger(ledger_path)
	var lines := PackedStringArray([
		"Recorded sandbox downloads and package installs (check licenses before distributing)",
		""
	])
	if rows.is_empty():
		lines.append("No recorded downloads.")
		return "\n".join(lines) + "\n"
	for r in rows:
		if not r is Dictionary: continue
		var kind := str(r.get("kind", "download"))
		lines.append("[%s] %s" % [kind, str(r.get("at", ""))])
		if not str(r.get("command", "")).is_empty():
			lines.append("  Command: %s (exit %d)" % [str(r.command), int(r.get("exit_code", 0))])
		if r.get("urls") is Array and not r.urls.is_empty():
			lines.append("  URLs:    %s" % ", ".join(r.urls))
		if r.get("packages") is Array and not r.packages.is_empty():
			lines.append("  Packages: %s" % ", ".join(r.packages))
		lines.append("")
	return "\n".join(lines) + "\n"
