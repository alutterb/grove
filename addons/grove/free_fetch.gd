@tool
extends RefCounted
## Plain download/package ledger.
## Programs inside the sandbox reach the public internet directly through
## pasta + nftables (host & local network closed); Grove keeps no host-side
## URL allowlist or host HTTP downloader, only a plain record of downloads
## and packages installed where easy.

const BoxIO = preload("res://addons/grove/box_io.gd")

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
		lines.append("")
	return "\n".join(lines) + "\n"
