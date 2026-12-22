@tool
extends RefCounted
## Whole-game free-making orchestrator: plain text file blocks (no JSON
## escaping), full persisted multi-step conversation with results and pictures
## (compacted by the model's own summary when too long, never dropped silently),
## GPU-backed private Wayland display available to any program the model runs,
## host-owned read-only /work/.grove_logs, BoxIO-verified file/image I/O,
## overlay diff/Apply/Discard/Undo/Redo, and confirmed export.
## All Grove metadata (logs, overlays, history, chat, saves, downloads.json)
## lives strictly OUTSIDE the game/ folder so sandboxed code cannot alter it.

const BoxIO = preload("res://addons/grove/box_io.gd")
const Sandbox = preload("res://addons/grove/sandbox.gd")
const Fetch = preload("res://addons/grove/free_fetch.gd")
const Index = preload("res://addons/grove/free_index.gd")
const Store = preload("res://addons/grove/workspace.gd")
const Feedback = preload("res://addons/grove/model_feedback.gd")

const MAX_CONTEXT_CHARS := 400000
const MAX_CONTEXT_IMAGES := 8
const KEEP_RECENT_TURNS := 4
const MAX_APPLY_TOTAL_BYTES := 256 * 1024 * 1024 # 256 MiB soft confirm cap per Apply

static func _fmt_bytes(n: int) -> String:
	if n >= 1048576: return "%.1f MiB" % (float(n) / 1048576.0)
	if n >= 1024: return "%.1f KiB" % (float(n) / 1024.0)
	return "%d B" % n

const SYSTEM_PROMPT := "You are building or editing an ordinary Godot 4.8 project inside an isolated /work folder. Reply with plain prose, === FILE: path === blocks, and optional === ACTIONS === JSON. Never rely on Grove kits or schemas."
const GUIDE_TEMPLATE := """/work is an ordinary Godot 4.8 project (cwd is /work). Build the whole game (or edit the selected item) however you know best — any scenes, scripts, shaders, animations, face shapes, combat, audio, UI, and menus. No Grove kits or fixed node/animation names.
Available in /work: %s.
Network: %s. Programs see only /work and get a GPU-backed private Wayland screen (WAYLAND_DISPLAY is set for any script or tool you run, not only godot). Attached reference pictures are read-only in .grove_ref/ (private to chat, never applied or exported).
Reply in plain prose to the user (to explain, answer, or ask a question), write files as plain text blocks (no JSON escaping), and optionally include an ACTIONS block:
=== FILE: path/to/file ===
<contents>
=== END FILE ===
=== ACTIONS ===
{"run":[["godot","--headless","--import"],["cat","scenes/main.gd"]],"shot":{"scene":"scenes/main.tscn","target":"id","yaw":20,"pitch":15,"dist":4,"anim":"greet","time_sec":1.5,"use_game_cam":false,"frames":15,"seq_every":5,"inputs":["W:2:10"]},"show":["out/f1.png"],"delete":["old.gd"]}
=== END ACTIONS ===
All ACTIONS keys are optional; read existing files with run (e.g. cat) before editing. Full command logs are available read-only under .grove_logs/; Stop is the only run limit. Any error comes back to you to fix. Omit ACTIONS (or send only show + prose) to hand the turn back to the user in chat; pair show with run/shot to view /work images yourself on the next step.
Tracking: give meaningful scene or runtime-spawned nodes clear names (or metadata/grove_id). Grove discovers items from a boot run plus both .tscn and binary .scn scenes, tracking each procedural node's creator script and transforms automatically. Put only what scenes/code cannot say in grove.relations.json: {"items":{"<id>":{"kind":"<any words>","relations":{...},"files":[...]}}}. Keep each item's scenes AND generator scripts (such as .py or Bake.gd) together under items/<id>/ so future chat edits can rebuild it cleanly; shared files are fine when an edit needs them, and the user sees every changed file."""

static func layout(project_dir: String) -> Dictionary:
	var root := ProjectSettings.globalize_path(project_dir).simplify_path()
	return {
		"root": root,
		"game": root.path_join("game"),
		"godot_cache": root.path_join("godot_cache"),
		"logs": root.path_join("logs"),
		"overlays": root.path_join("overlays"),
		"history": root.path_join("history"),
		"chat": root.path_join("chat"),
		"chat_ref": root.path_join("chat/ref"),
		"saves": root.path_join("saves"),
		"downloads": root.path_join("downloads.json"),
		"revisions": root.path_join("revisions.json"),
		"tools_py": OS.get_user_data_dir().path_join("grove-tools/py")
	}

static func init_project(project_dir: String) -> Dictionary:
	var dirs := layout(project_dir)
	for key in ["root", "game", "godot_cache", "logs", "overlays", "history", "chat", "chat_ref", "saves", "tools_py"]:
		if DirAccess.make_dir_recursive_absolute(dirs[key]) != OK:
			return {"ok": false, "error": "Could not create project folder %s." % dirs[key]}
	DirAccess.make_dir_recursive_absolute(str(dirs.game).path_join(".godot"))
	# Hide the whole free-made project from Godot's host editor scanner!
	var ig: String = str(dirs.root).path_join(".gdignore")
	if not FileAccess.file_exists(ig):
		BoxIO.write_host_file_safe(ig, PackedByteArray())
	if not FileAccess.file_exists(dirs.revisions):
		_save_revisions(dirs.revisions, {"rev": 0, "files": {}, "undo": [], "redo": []})
	return {"ok": true, "dirs": dirs}

static func _load_revisions(path: String) -> Dictionary:
	var r := BoxIO.read_plain_json(path.get_base_dir(), path.get_file())
	if r.ok and r.data is Dictionary: return r.data
	return {"rev": 0, "files": {}, "undo": [], "redo": []}

static func _save_revisions(path: String, data: Dictionary) -> void:
	BoxIO.write_host_file_safe(path, (JSON.stringify(data, "  ") + "\n").to_utf8_buffer())

static func open_overlay(project_dir: String, job_id: String = "") -> Dictionary:
	var init := init_project(project_dir)
	if not init.ok: return init
	var dirs: Dictionary = init.dirs
	var oid := job_id if not job_id.is_empty() else ("job-%d-%s" % [Time.get_unix_time_from_system(), Crypto.new().generate_random_bytes(4).hex_encode()])
	var odir: String = str(dirs.overlays).path_join(oid)
	var upper := odir.path_join("upper")
	var work := odir.path_join("work")
	var out_dir := odir.path_join("out")
	var logs_dir := odir.path_join("logs") # Host-owned, outside upper, mounted RO at /work/.grove_logs!
	for d in [upper, work, out_dir, logs_dir, upper.path_join(".grove_logs")]:
		DirAccess.make_dir_recursive_absolute(d)
	var rev_doc := _load_revisions(dirs.revisions)
	return {
		"ok": true,
		"id": oid,
		"dir": odir,
		"upper": upper,
		"work": work,
		"out": out_dir,
		"logs": logs_dir,
		"start_rev": int(rev_doc.get("rev", 0)),
		"dirs": dirs
	}

static func discard_overlay(overlay: Dictionary) -> void:
	if overlay.has("dir"):
		Sandbox.remove_tree(str(overlay.dir))

# Copy host reference pictures strictly into Grove's private chat/ref/ folder
# (verified via BoxIO, shown read-only in the box at /work/.grove_ref/, never
# applied into game/, never exported, and always sent with every model call).
static func attach_reference_pictures(project_dir: String, host_paths: Array) -> Dictionary:
	var dirs := layout(project_dir)
	DirAccess.make_dir_recursive_absolute(dirs.chat_ref)
	var attached := [] # [{"kind": "reference", "rel": String, "root": String, "label": String, "image": Dictionary}]
	var errors := []
	for raw in host_paths:
		var p := str(raw).strip_edges()
		if p.is_empty():
			continue
		var vr := BoxIO.read_verified_image(p.get_base_dir(), p.get_file())
		if not vr.ok:
			errors.append(str(vr.error))
			continue
		var ext := p.get_extension().to_lower()
		var stem := Index.slugify(p.get_file().get_basename())
		var safe_name := stem + "." + ext
		var idx := 2
		while FileAccess.file_exists(str(dirs.chat_ref).path_join(safe_name)):
			var existing := BoxIO.read_regular_bytes(dirs.chat_ref, safe_name)
			if existing.ok and existing.bytes == vr.bytes:
				break
			safe_name = "%s_%d.%s" % [stem, idx, ext]
			idx += 1
		var wr := BoxIO.write_regular_bytes(dirs.chat_ref, safe_name, vr.bytes)
		if not wr.ok:
			errors.append(str(wr.error))
			continue
		attached.append({
			"kind": "reference",
			"rel": wr.rel,
			"root": str(dirs.chat_ref),
			"label": "Reference picture: .grove_ref/" + wr.rel,
			"image": {"mime_type": vr.mime_type, "data": Marshalls.raw_to_base64(vr.bytes), "label": "Reference picture: .grove_ref/" + wr.rel}
		})
	return {"ok": errors.is_empty(), "attached": attached, "errors": errors}

# Parse a free-making reply: plain prose + === FILE: path === blocks + optional
# === ACTIONS === JSON block. Zero JSON escaping required for source files.
static func parse_reply(raw: String) -> Dictionary:
	var files := {} # rel_path -> text
	var actions := {}
	var prose_lines := PackedStringArray()
	var errors := []
	var lines := raw.replace("\r\n", "\n").split("\n")
	var i := 0
	var re_file := RegEx.create_from_string("^===\\s*FILE:\\s*(.+?)\\s*===\\s*$")
	var re_end_file := RegEx.create_from_string("^===\\s*END\\s+FILE\\s*===\\s*$")
	var re_actions := RegEx.create_from_string("^===\\s*ACTIONS\\s*===\\s*$")
	var re_end_actions := RegEx.create_from_string("^===\\s*END\\s+ACTIONS\\s*===\\s*$")
	while i < lines.size():
		var line := lines[i]
		var mf := re_file.search(line)
		if mf:
			var path := mf.get_string(1).strip_edges()
			i += 1
			var body := PackedStringArray()
			var closed := false
			while i < lines.size():
				if re_end_file.search(lines[i]):
					closed = true
					i += 1
					break
				body.append(lines[i])
				i += 1
			if not closed:
				errors.append("Unclosed FILE block for %s (missing === END FILE ===)." % path)
			else:
				files[path] = "\n".join(body) + ("\n" if not body.is_empty() else "")
			continue
		if re_actions.search(line):
			i += 1
			var body := PackedStringArray()
			var closed := false
			while i < lines.size():
				if re_end_actions.search(lines[i]):
					closed = true
					i += 1
					break
				body.append(lines[i])
				i += 1
			if not closed:
				errors.append("Unclosed ACTIONS block (missing === END ACTIONS ===).")
			else:
				var json_str := "\n".join(body).strip_edges()
				if json_str.begins_with("```"):
					json_str = json_str.trim_prefix("```json").trim_prefix("```").trim_suffix("```").strip_edges()
				if not json_str.is_empty():
					var j := JSON.new()
					if j.parse(json_str) != OK or not j.data is Dictionary:
						errors.append("Invalid JSON in ACTIONS block at line %d: %s" % [j.get_error_line(), j.get_error_message()])
					else:
						actions = j.data
			continue
		prose_lines.append(line)
		i += 1
	return {
		"message": "\n".join(prose_lines).strip_edges(),
		"files": files,
		"actions": actions,
		"errors": errors
	}

# Full conversation history stored strictly outside game/ in <project_dir>/chat/thread.json.
static func load_chat(project_dir: String) -> Array:
	var dirs := layout(project_dir)
	var r := BoxIO.read_plain_json(dirs.chat, "thread.json")
	return r.data if (r.ok and r.data is Array) else []

static func save_chat(project_dir: String, rows: Array) -> void:
	var dirs := layout(project_dir)
	DirAccess.make_dir_recursive_absolute(dirs.chat)
	BoxIO.write_host_file_safe(str(dirs.chat).path_join("thread.json"), (JSON.stringify(rows, "  ") + "\n").to_utf8_buffer())

static func append_chat(project_dir: String, entry: Dictionary) -> void:
	var rows := load_chat(project_dir)
	var clean := entry.duplicate(true)
	clean.at = Time.get_datetime_string_from_system(true, true) + "Z"
	rows.append(clean)
	save_chat(project_dir, rows)

static func _format_transcript(rows: Array) -> String:
	if rows.is_empty(): return ""
	var lines := PackedStringArray(["Conversation and working history:"])
	for row in rows:
		if not row is Dictionary: continue
		var role := str(row.get("role", "user"))
		var who := "Summary (written by model)" if bool(row.get("summary", false)) else (
			"User" if role == "user" else ("Assistant" if role == "assistant" else ("Grove" if role == "status" else "Work result")))
		var tag := (" [on " + str(row.item) + "]") if not str(row.get("item", "")).is_empty() else ""
		lines.append("[%s%s]\n%s" % [who, tag, str(row.get("text", ""))])
	return "\n\n".join(lines)

static func _is_cancelled(cb: Callable) -> bool:
	return cb.is_valid() and bool(cb.call())

# Extract every non-empty message the model wrote in exact chronological order
# (interim commentary messages + final answer) so multi-message replies never
# drop the model's plan or earlier prose.
static func _reply_messages(reply: Dictionary) -> Array:
	var out := []
	var has_final := false
	if reply.get("messages") is Array:
		for m in reply.messages:
			if m is Dictionary:
				var txt := str(m.get("text", "")).strip_edges()
				if txt.is_empty(): continue
				var phase := str(m.get("phase", ""))
				if phase != "commentary": has_final = true
				out.append({"phase": phase, "text": txt})
			elif m is String and not m.strip_edges().is_empty():
				has_final = true
				out.append({"phase": "", "text": m.strip_edges()})
	var raw := str(reply.get("raw", "")).strip_edges()
	if not raw.is_empty() and not has_final:
		out.append({"phase": "", "text": raw})
	return out

# When the conversation exceeds max_chars, ask the model itself to write its own
# working summary of older entries while keeping the newest entries verbatim.
# Nothing is ever silently dropped.
static func _maybe_compact_chat(project_dir: String, ask_fn: Callable, max_chars: int, notify: Callable = Callable(), cancelled: Callable = Callable()) -> Array:
	var rows := load_chat(project_dir)
	if _is_cancelled(cancelled) or rows.size() <= KEEP_RECENT_TURNS + 1:
		return rows
	var full := _format_transcript(rows)
	if full.length() <= max_chars:
		return rows
	var split_at := rows.size() - KEEP_RECENT_TURNS
	# Keep a multi-message assistant reply (interim plan + final answer) together.
	while split_at > 1 and str(rows[split_at].get("role", "")) == "assistant" and str(rows[split_at - 1].get("role", "")) == "assistant" and int(rows[split_at].get("step", 0)) > 0 and int(rows[split_at].get("step", 0)) == int(rows[split_at - 1].get("step", -1)):
		split_at -= 1
	var older := rows.slice(0, split_at)
	var recent := rows.slice(split_at)
	if notify.is_valid(): notify.call("Conversation is long; asking model to write a working summary of earlier steps...")
	var sum_prompt := "The working conversation has grown long (%d chars). Write a clear, concise working summary of everything in the earlier turns below: your plan, files created or modified, technical findings, user preferences, and open issues. This summary will replace those older turns while keeping the latest %d turns verbatim.\n\n%s" % [
		full.length(), recent.size(), _format_transcript(older)
	]
	var reply: Dictionary = await ask_fn.call(SYSTEM_PROMPT, sum_prompt, [])
	if _is_cancelled(cancelled) or reply.has("error"):
		return rows
	var sum_parts := PackedStringArray()
	for m in _reply_messages(reply):
		sum_parts.append(str(m.text))
	var sum_text := "\n\n".join(sum_parts).strip_edges()
	if sum_text.is_empty():
		return rows
	var carried_refs := []
	for row in older:
		if not row is Dictionary: continue
		for ref in row.get("image_refs", []):
			if ref is Dictionary and str(ref.get("kind", "")) == "reference":
				carried_refs.append(ref)
	var summary_entry := {
		"role": "assistant",
		"summary": true,
		"text": sum_text,
		"display_text": sum_text,
		"summarized_count": older.size(),
		"image_refs": carried_refs,
		"at": Time.get_datetime_string_from_system(true, true) + "Z"
	}
	var compacted := [summary_entry]
	compacted.append_array(recent)
	save_chat(project_dir, compacted)
	return compacted

# Collect verified images referenced in the conversation history strictly via
# BoxIO.read_verified_image. User reference pictures (kind="reference" in
# chat/ref/) are ALWAYS preserved and sent on every call regardless of how many
# newer render shots follow.
static func _collect_chat_images(rows: Array, extra_images: Array) -> Array:
	var ref_out := []
	var work_out := []
	var seen := {}
	var ref_list := []
	var work_list := []
	for row in rows:
		if not row is Dictionary: continue
		for ref in row.get("image_refs", []):
			if not (ref is Dictionary and ref.has("root") and ref.has("rel")): continue
			if str(ref.get("kind", "")) == "reference":
				ref_list.append(ref)
			else:
				work_list.append(ref)
	for ref in ref_list:
		var key := str(ref.root) + "::" + str(ref.rel)
		if seen.has(key): continue
		var vr := BoxIO.read_verified_image(str(ref.root), str(ref.rel))
		if vr.ok:
			seen[key] = true
			ref_out.append({"mime_type": vr.mime_type, "data": Marshalls.raw_to_base64(vr.bytes), "label": str(ref.get("label", ref.rel))})
	var keep_work := work_list.slice(maxi(0, work_list.size() - MAX_CONTEXT_IMAGES))
	for ref in keep_work:
		var key := str(ref.root) + "::" + str(ref.rel)
		if seen.has(key): continue
		var vr := BoxIO.read_verified_image(str(ref.root), str(ref.rel))
		if vr.ok:
			seen[key] = true
			work_out.append({"mime_type": vr.mime_type, "data": Marshalls.raw_to_base64(vr.bytes), "label": str(ref.get("label", ref.rel))})
	for im in extra_images:
		if im is Dictionary and im.has("data"):
			work_out.append(im)
	if work_out.size() > MAX_CONTEXT_IMAGES:
		work_out = work_out.slice(work_out.size() - MAX_CONTEXT_IMAGES)
	var out := []
	out.append_array(ref_out)
	out.append_array(work_out)
	return out

static func build_prompt(project_dir: String, overlay: Dictionary, tools_summary: String, user_text: String, selected_item: String = "", idx_override: Dictionary = {}, chat_override: Array = [], internet_note: String = "") -> String:
	var dirs := layout(project_dir)
	var idx := idx_override if not idx_override.is_empty() else Index.index_project(dirs.game, overlay.upper)
	var net_str := internet_note if not internet_note.is_empty() else "No network"
	var parts := PackedStringArray([GUIDE_TEMPLATE % [tools_summary, net_str]])
	parts.append("\nProject files (%d): %s" % [idx.files.size(), ", ".join(idx.files.slice(0, 120))])
	if idx.files.size() > 120:
		parts.append("(+%d more files in /work)" % (idx.files.size() - 120))
	if not idx.items.is_empty():
		var summary_rows := []
		var ids: Array = idx.items.keys()
		ids.sort()
		for id in ids.slice(0, 80):
			var it: Dictionary = idx.items[id]
			summary_rows.append({"id": id, "name": it.name, "kind": it.kind, "files": it.files, "relations": it.relations})
		parts.append("Tracked items: " + JSON.stringify(summary_rows))
	if not selected_item.is_empty() and idx.items.has(selected_item):
		var sel: Dictionary = idx.items[selected_item]
		var extra_sel := ""
		if not str(sel.get("creator", "")).is_empty():
			extra_sel += " Created by: %s." % str(sel.creator)
		var anims: Array = sel.get("animations", []) if sel.get("animations") is Array else []
		if not anims.is_empty():
			extra_sel += " Animations: %s." % ", ".join(anims)
		parts.append("Selected item to focus on: %s (%s).%s Its files: %s. Relations: %s." % [sel.id, sel.name, extra_sel, JSON.stringify(sel.files), JSON.stringify(sel.relations)])
	var chat := chat_override if not chat_override.is_empty() else load_chat(project_dir)
	if not chat.is_empty():
		parts.append(_format_transcript(chat))
	elif not user_text.is_empty():
		parts.append("User: " + user_text)
	return "\n".join(parts)

static func _load_image_from_overlay(base_dir: String, upper_dir: String, rel: String) -> Dictionary:
	# Strictly through BoxIO.read_verified_image: refuses symlinks, FIFOs, and non-images!
	var check_up := BoxIO.safe_rel_path(upper_dir, rel)
	if not check_up.ok: return check_up
	if BoxIO.is_symlink(str(check_up.abs)):
		return {"ok": false, "error": "Refused symlink picture in /work: %s" % rel}
	if BoxIO.is_regular_non_symlink(str(check_up.abs)):
		var vr := BoxIO.read_verified_image(upper_dir, rel)
		if not vr.ok: return vr
		return {"ok": true, "root": upper_dir, "rel": vr.rel, "abs": vr.abs, "image": {"mime_type": vr.mime_type, "data": Marshalls.raw_to_base64(vr.bytes), "label": "Image from /work: " + vr.rel}}
	var check_base := BoxIO.safe_rel_path(base_dir, rel)
	if not check_base.ok: return check_base
	if BoxIO.is_regular_non_symlink(str(check_base.abs)):
		var vr2 := BoxIO.read_verified_image(base_dir, rel)
		if not vr2.ok: return vr2
		return {"ok": true, "root": base_dir, "rel": vr2.rel, "abs": vr2.abs, "image": {"mime_type": vr2.mime_type, "data": Marshalls.raw_to_base64(vr2.bytes), "label": "Image from /work: " + vr2.rel}}
	return {"ok": false, "error": "Picture not found or not a regular image in /work: %s" % rel}

static func _summarize_assistant_step(parsed: Dictionary) -> String:
	var lines := PackedStringArray()
	if not str(parsed.message).is_empty():
		lines.append(str(parsed.message))
	if not parsed.files.is_empty():
		var fnames: Array = parsed.files.keys()
		fnames.sort()
		lines.append("[Wrote files: %s]" % ", ".join(fnames))
	if not parsed.actions.is_empty():
		lines.append("[Actions: %s]" % JSON.stringify(parsed.actions))
	return "\n".join(lines)

# Plain human-facing summary for the chat pane (never dumps raw ACTIONS JSON).
static func _display_assistant_step(parsed: Dictionary) -> String:
	var msg := str(parsed.message).strip_edges()
	if not msg.is_empty():
		return msg
	if not parsed.files.is_empty():
		var fnames: Array = parsed.files.keys()
		fnames.sort()
		return "Updated %d file(s): %s" % [fnames.size(), ", ".join(fnames.slice(0, 6)) + ("..." if fnames.size() > 6 else "")]
	return ""

# Classify transient provider/stream errors that free-making should wait out
# and retry automatically (dropped connection, cut/partial reply, rate limit,
# server 5xx/timeout). Used-up plan limits and refused sign-in stay non-retryable.
static func is_retryable_reply(reply: Dictionary) -> bool:
	if not reply is Dictionary or not reply.has("error"):
		return false
	if Store.is_retryable(reply) or reply.get("retryable") == true:
		return true
	if reply.has("partial"):
		return true
	return false

static func _wait_for_retry(host: Node, seconds: int, reason: String, cancelled: Callable, notify: Callable, wait_fn: Callable = Callable()) -> bool:
	if cancelled.is_valid() and cancelled.call():
		return false
	if wait_fn.is_valid():
		return bool(await wait_fn.call(seconds, reason))
	if seconds <= 0:
		if host and host.is_inside_tree():
			await host.get_tree().process_frame
		return not (cancelled.is_valid() and cancelled.call())
	var deadline := Time.get_ticks_msec() + seconds * 1000
	var shown := -1
	while true:
		if cancelled.is_valid() and cancelled.call():
			return false
		var left_ms := deadline - Time.get_ticks_msec()
		if left_ms <= 0:
			break
		var left_s := ceili(float(left_ms) / 1000.0)
		if left_s != shown:
			shown = left_s
			if notify.is_valid():
				notify.call("%s Retrying in %d s..." % [reason, left_s])
		if host and host.is_inside_tree():
			if DisplayServer.get_name() == "headless":
				OS.delay_msec(20)
			await host.get_tree().process_frame
		else:
			OS.delay_msec(20)
	return not (cancelled.is_valid() and cancelled.call())

static func _finish_early(project_dir: String, dirs: Dictionary, overlay: Dictionary, selected_item: String, runtime_items: Array, shown_for_user: Array, before_after: Dictionary, last_message: String, step_count: int, on_chat: Callable, was_cancelled: bool, err_text: String) -> Dictionary:
	var end_idx := Index.index_project(dirs.game, overlay.upper, runtime_items)
	var end_diff := diff_overlay(project_dir, overlay, selected_item, end_idx)
	var notice := ("Stopped by user. Everything built so far is kept in unapplied changes." if was_cancelled else ("Stopped: %s Everything built so far is kept in unapplied changes." % err_text))
	append_chat(project_dir, {"role": "status", "step": step_count, "item": selected_item, "text": notice, "display_text": notice})
	if on_chat.is_valid(): on_chat.call()
	return {
		"ok": false,
		"cancelled": was_cancelled,
		"error": err_text,
		"message": last_message,
		"images": shown_for_user,
		"before_after": before_after,
		"diff": end_diff,
		"index": end_idx,
		"downloads": Fetch.load_ledger(dirs.downloads),
		"steps": step_count
	}

# Execute one back-and-forth chat turn with the model. Loops automatically while
# the model runs tools/renders or fixes technical errors, keeping the ENTIRE
# multi-step conversation (plans, results, and verified pictures) across steps,
# giving EVERY non-headless command a shared GPU-backed private Wayland display,
# and handing control back to the person in chat when done.
static func run_turn(host: Node, project_dir: String, overlay: Dictionary, user_text: String, opts: Dictionary = {}) -> Dictionary:
	var av := Sandbox.available(str(opts.get("bwrap_bin", Sandbox.BWRAP)))
	if not av.ok:
		return {"ok": false, "error": av.error}
	var dirs := layout(project_dir)
	var logs_dir: String = str(overlay.get("logs", str(overlay.dir).path_join("logs")))
	DirAccess.make_dir_recursive_absolute(logs_dir)
	var selected_item := str(opts.get("selected_item", ""))
	var ask_fn: Callable = opts.get("ask", Callable())
	if not ask_fn.is_valid():
		return {"ok": false, "error": "Missing model ask callable."}
	var cancelled: Callable = opts.get("cancelled", Callable())
	var notify: Callable = opts.get("notify", Callable())
	var on_chat: Callable = opts.get("on_chat", Callable())
	var wait_fn: Callable = opts.get("wait_fn", Callable())
	var max_ctx := int(opts.get("max_context_chars", MAX_CONTEXT_CHARS))
	var want_internet := bool(opts.get("internet", Sandbox.load_internet_enabled()))
	var pasta_bin := str(opts.get("pasta_bin", Sandbox.PASTA))
	var nft_bin := str(opts.get("nft_bin", Sandbox.NFT))
	var internet_note := "No network (Internet access is turned off in AI setup)"
	if want_internet:
		var nav := Sandbox.public_internet_available(pasta_bin, nft_bin)
		if nav.ok:
			internet_note = "Public internet allowed (pip, git, curl, web downloads, Godot HTTP work directly; host and local network are blocked; for extra Python packages use e.g. python3 -m pip install --target /work/.pylibs <pkg>)"
		else:
			internet_note = "No network (user-mode networking tools pasta/nftables are not installed; box stays offline)"
	var tools_summary := str(opts.get("tools_summary", ""))
	if _is_cancelled(cancelled):
		return _finish_early(project_dir, dirs, overlay, selected_item, [], [], {}, "", 0, on_chat, true, "Stopped by user.")
	if tools_summary.is_empty():
		if want_internet and not opts.get("skip_default_python", false):
			if notify.is_valid(): notify.call("Checking Python scientific tools (numpy, scipy)...")
			var fopts: Dictionary = opts.get("fetch_opts", {}).duplicate()
			fopts.internet = want_internet
			fopts.pasta_bin = pasta_bin
			fopts.nft_bin = nft_bin
			fopts.cancelled = cancelled
			await Fetch.ensure_python_packages(host, Fetch.DEFAULT_PYTHON_PACKAGES, dirs.tools_py, dirs.downloads, fopts)
			if _is_cancelled(cancelled):
				return _finish_early(project_dir, dirs, overlay, selected_item, [], [], {}, "", 0, on_chat, true, "Stopped by user.")
		var probed := await Sandbox.probe_tools(host, dirs.tools_py, want_internet, pasta_bin, nft_bin, cancelled)
		if probed.get("cancelled", false) or _is_cancelled(cancelled):
			return _finish_early(project_dir, dirs, overlay, selected_item, [], [], {}, "", 0, on_chat, true, "Stopped by user.")
		tools_summary = str(probed.get("summary", "godot, python3"))

	var initial_img_refs := []
	var initial_extra_images := []
	var extra_notes := PackedStringArray()
	var ref_paths: Array = opts.get("attachments", [])
	if not ref_paths.is_empty():
		var att := attach_reference_pictures(project_dir, ref_paths)
		for a in att.attached:
			initial_img_refs.append({"kind": "reference", "root": a.root, "rel": a.rel, "label": a.label})
			extra_notes.append("Attached reference picture available read-only at .grove_ref/%s." % a.rel)
		for err in att.errors:
			extra_notes.append("Attachment note: " + err)
	if opts.has("sent_view") and opts.sent_view is Dictionary:
		var sv: Dictionary = opts.sent_view
		if sv.get("png_bytes") is PackedByteArray and not sv.png_bytes.is_empty():
			var cam: Dictionary = sv.get("camera", {})
			var lbl := "User's current editor view (scene=%s, frame=%s, yaw=%s, pitch=%s, target=%s)" % [
				str(sv.get("scene", "")), str(sv.get("frame", "")), str(cam.get("yaw", "")), str(cam.get("pitch", "")), str(cam.get("target", ""))]
			var sv_rel := "sent_view_input.png"
			var wr_sv := BoxIO.write_regular_bytes(str(overlay.out), sv_rel, sv.png_bytes)
			if wr_sv.ok:
				initial_img_refs.append({"root": str(overlay.out), "rel": sv_rel, "label": lbl})
			else:
				initial_extra_images.append({"mime_type": "image/png", "data": Marshalls.raw_to_base64(sv.png_bytes), "label": lbl})
			extra_notes.append("User sent the editor view they are looking at: " + lbl)

	append_chat(project_dir, {
		"role": "user",
		"text": user_text + (("\n" + "\n".join(extra_notes)) if not extra_notes.is_empty() else ""),
		"item": selected_item,
		"image_refs": initial_img_refs
	})

	var shown_for_user := []
	var runtime_items := []
	var last_message := ""
	var cmd_seq := 0
	var auto_checked := false
	var replayed_sent_view := false
	var before_after := {}
	var step_count := 0
	var retry_streak := 0
	# Keep the active private display inside a mutable Dictionary box so GDScript
	# lambdas share and mutate the exact same handle across all steps and cleanup.
	var disp_box := {"active": {}}

	var ensure_display := func() -> String:
		if _is_cancelled(cancelled):
			return ""
		var cur: Dictionary = disp_box["active"]
		if not cur.is_empty() and cur.get("ok", false):
			return str(cur.wayland_socket)
		var started := await Sandbox.start_private_display(host, 0, cancelled)
		if _is_cancelled(cancelled):
			if not started.is_empty():
				Sandbox.stop_private_display(started)
			return ""
		disp_box["active"] = started
		return str(started.wayland_socket) if started.get("ok", false) else ""

	var stop_display := func() -> void:
		var cur: Dictionary = disp_box["active"]
		if not cur.is_empty():
			Sandbox.stop_private_display(cur)
			disp_box["active"] = {}

	while true:
		if _is_cancelled(cancelled):
			stop_display.call()
			return _finish_early(project_dir, dirs, overlay, selected_item, runtime_items, shown_for_user, before_after, last_message, step_count, on_chat, true, "Stopped by user.")
		step_count += 1
		if notify.is_valid(): notify.call("Model step %d..." % step_count)
		var chat_rows := await _maybe_compact_chat(project_dir, ask_fn, max_ctx, notify, cancelled)
		if _is_cancelled(cancelled):
			stop_display.call()
			return _finish_early(project_dir, dirs, overlay, selected_item, runtime_items, shown_for_user, before_after, last_message, step_count, on_chat, true, "Stopped by user.")
		var cur_idx := await Index.index_project_sandboxed(host, dirs.game, overlay.upper, runtime_items, {"overlay_work": overlay.work, "cancelled": cancelled, "bwrap_bin": str(opts.get("bwrap_bin", Sandbox.BWRAP))})
		if cur_idx.get("cancelled", false) or _is_cancelled(cancelled):
			stop_display.call()
			return _finish_early(project_dir, dirs, overlay, selected_item, runtime_items, shown_for_user, before_after, last_message, step_count, on_chat, true, "Stopped by user.")
		var prompt := build_prompt(project_dir, overlay, tools_summary, user_text, selected_item, cur_idx, chat_rows, internet_note)
		var call_images := _collect_chat_images(chat_rows, initial_extra_images)
		var reply: Dictionary = await ask_fn.call(SYSTEM_PROMPT, prompt, call_images)
		if _is_cancelled(cancelled):
			stop_display.call()
			return _finish_early(project_dir, dirs, overlay, selected_item, runtime_items, shown_for_user, before_after, last_message, step_count, on_chat, true, "Stopped by user.")
		if reply.has("error"):
			var err_text := str(reply.error).strip_edges()
			if is_retryable_reply(reply):
				var kept_interim := 0
				if reply.get("messages") is Array:
					for m in reply.messages:
						if m is Dictionary and str(m.get("phase", "")) == "commentary":
							var ct := str(m.get("text", "")).strip_edges()
							if not ct.is_empty():
								kept_interim += 1
								if last_message.is_empty(): last_message = ct
								append_chat(project_dir, {
									"role": "assistant",
									"step": step_count,
									"item": selected_item,
									"phase": "commentary",
									"text": ct,
									"display_text": ct
								})
				var partial := str(reply.get("partial", ""))
				var kept_files := []
				var cut_notes := PackedStringArray()
				if not partial.is_empty():
					var pp := parse_reply(partial)
					if not str(pp.message).is_empty():
						last_message = pp.message
					var pkeys: Array = pp.files.keys()
					pkeys.sort()
					for rel in pkeys:
						var top := str(rel).get_slice("/", 0)
						if top in Sandbox.IGNORED_TOP: continue
						var wr := BoxIO.write_regular_text(overlay.upper, rel, pp.files[rel])
						if wr.ok:
							auto_checked = false
							kept_files.append(wr.rel)
						else:
							cut_notes.append("Write failed for %s: %s" % [rel, wr.error])
					for pe in pp.errors:
						cut_notes.append(str(pe))
				if not kept_files.is_empty() or kept_interim > 0:
					retry_streak = 1
				else:
					retry_streak += 1
				var wait_s := Feedback.retry_delay(retry_streak)
				var notice := ""
				if not kept_files.is_empty():
					notice = "Reply interrupted (%s). Kept %d finished file(s): %s." % [err_text, kept_files.size(), ", ".join(kept_files)]
					if not cut_notes.is_empty():
						notice += " " + " ".join(cut_notes)
					notice += " Waiting %d s and asking the model to continue from where it stopped." % wait_s
				else:
					notice = "Temporary model issue (%s). Waiting %d s and trying again automatically." % [err_text, wait_s]
					if not cut_notes.is_empty():
						notice += " (" + " ".join(cut_notes) + ")"
				append_chat(project_dir, {
					"role": "status",
					"step": step_count,
					"item": selected_item,
					"text": notice,
					"display_text": notice
				})
				if on_chat.is_valid(): on_chat.call()
				var ok_wait := await _wait_for_retry(host, wait_s, err_text, cancelled, notify, wait_fn)
				if not ok_wait or (cancelled.is_valid() and cancelled.call()):
					stop_display.call()
					return _finish_early(project_dir, dirs, overlay, selected_item, runtime_items, shown_for_user, before_after, last_message, step_count, on_chat, true, "Stopped by user.")
				continue
			stop_display.call()
			return _finish_early(project_dir, dirs, overlay, selected_item, runtime_items, shown_for_user, before_after, last_message, step_count, on_chat, false, err_text)
		retry_streak = 0
		var raw := str(reply.get("raw", ""))
		var parsed := parse_reply(raw)
		var reply_msgs := _reply_messages(reply)
		var final_msg_count := 0
		for rm in reply_msgs:
			if str(rm.phase) != "commentary":
				final_msg_count += 1
		# Record EVERY message the model wrote in exact order (interim commentary
		# plans + final answer) in both the model conversation and user chat.
		if reply_msgs.is_empty():
			append_chat(project_dir, {
				"role": "assistant",
				"step": step_count,
				"item": selected_item,
				"text": _summarize_assistant_step(parsed),
				"display_text": _display_assistant_step(parsed)
			})
		else:
			for rm in reply_msgs:
				if str(rm.phase) == "commentary":
					if parsed.message.is_empty():
						last_message = str(rm.text)
					append_chat(project_dir, {
						"role": "assistant",
						"step": step_count,
						"item": selected_item,
						"phase": "commentary",
						"text": str(rm.text),
						"display_text": str(rm.text)
					})
				else:
					var mp := parsed if final_msg_count == 1 else parse_reply(str(rm.text))
					if not mp.message.is_empty():
						last_message = mp.message
					append_chat(project_dir, {
						"role": "assistant",
						"step": step_count,
						"item": selected_item,
						"text": _summarize_assistant_step(mp),
						"display_text": _display_assistant_step(mp)
					})
		if not parsed.message.is_empty():
			last_message = parsed.message
		if on_chat.is_valid(): on_chat.call()

		var fb_lines := PackedStringArray()
		var step_img_refs := []
		for err in parsed.errors:
			fb_lines.append("Format error: " + err)

		# 1) Write plain-text FILE blocks into overlay/upper via BoxIO.
		for rel in parsed.files:
			var top := str(rel).get_slice("/", 0)
			if top in Sandbox.IGNORED_TOP:
				fb_lines.append("Skipped %s: Grove manages %s/." % [rel, top])
				continue
			var wr := BoxIO.write_regular_text(overlay.upper, rel, parsed.files[rel])
			if wr.ok:
				auto_checked = false
				fb_lines.append("Wrote %s (%d bytes)." % [wr.rel, wr.bytes])
			else:
				fb_lines.append("Write failed for %s: %s" % [rel, wr.error])

		var act: Dictionary = parsed.actions
		# 2) Handle explicit deletes.
		if act.get("delete") is Array:
			for rel in act.delete:
				if _is_cancelled(cancelled):
					stop_display.call()
					return _finish_early(project_dir, dirs, overlay, selected_item, runtime_items, shown_for_user, before_after, last_message, step_count, on_chat, true, "Stopped by user.")
				var sc := BoxIO.safe_rel_path(overlay.upper, str(rel))
				if sc.ok:
					var rm_res := await Sandbox.run_command(host, {
						"argv": ["/usr/bin/rm", "-f", "/work/" + sc.rel],
						"base_dir": dirs.game, "overlay_upper": overlay.upper, "overlay_work": overlay.work,
						"logs_ro_dir": logs_dir, "use_cgroup": false, "cancelled": cancelled
					})
					if rm_res.get("cancelled", false) or _is_cancelled(cancelled):
						stop_display.call()
						return _finish_early(project_dir, dirs, overlay, selected_item, runtime_items, shown_for_user, before_after, last_message, step_count, on_chat, true, "Stopped by user.")
					if rm_res.ok:
						auto_checked = false
						fb_lines.append("Deleted %s." % sc.rel)
					else:
						fb_lines.append("Delete failed for %s: %s" % [sc.rel, rm_res.error])
				else:
					fb_lines.append("Delete refused: " + sc.error)

		# 3) Handle sandboxed commands: ANY non-headless command gets the shared GPU Wayland screen!
		#    Public internet (via pasta + nft, host & LAN closed) is enabled when AI setup allows it.
		#    Logs are written to host-owned overlay.logs (outside upper) and bound RO at /work/.grove_logs.
		var did_action := false
		if act.get("run") is Array:
			for raw_cmd in act.run:
				if _is_cancelled(cancelled):
					stop_display.call()
					return _finish_early(project_dir, dirs, overlay, selected_item, runtime_items, shown_for_user, before_after, last_message, step_count, on_chat, true, "Stopped by user.")
				if not raw_cmd is Array or raw_cmd.is_empty(): continue
				did_action = true
				cmd_seq += 1
				var prog := str(raw_cmd[0])
				var is_headless_godot: bool = (prog in ["godot", "godot4"]) and ("--headless" in raw_cmd)
				var is_pure_read: bool = prog in ["cat", "ls", "head", "tail", "grep", "find", "wc", "stat", "echo", "/bin/echo", "/usr/bin/echo"]
				var wsock := ""
				if not is_headless_godot and not is_pure_read:
					wsock = await ensure_display.call()
					if _is_cancelled(cancelled):
						stop_display.call()
						return _finish_early(project_dir, dirs, overlay, selected_item, runtime_items, shown_for_user, before_after, last_message, step_count, on_chat, true, "Stopped by user.")
				var log_name := "cmd_%03d.log" % cmd_seq
				var log_rel := ".grove_logs/" + log_name
				var log_abs := logs_dir.path_join(log_name)
				if notify.is_valid(): notify.call("Running %s..." % " ".join(raw_cmd.slice(0, 4)))
				var rr := await Sandbox.run_command(host, {
					"argv": raw_cmd,
					"base_dir": dirs.game,
					"overlay_upper": overlay.upper,
					"overlay_work": overlay.work,
					"logs_ro_dir": logs_dir,
					"ref_ro_dir": dirs.chat_ref,
					"tools_py_dir": dirs.tools_py,
					"wayland_socket": wsock,
					"gpu": not wsock.is_empty(),
					"internet": want_internet,
					"pasta_bin": pasta_bin,
					"nft_bin": nft_bin,
					"log_path": log_abs,
					"log_rel": log_rel,
					"cancelled": cancelled,
					"bwrap_bin": str(opts.get("bwrap_bin", Sandbox.BWRAP))
				})
				if rr.get("cancelled", false) or _is_cancelled(cancelled):
					stop_display.call()
					return _finish_early(project_dir, dirs, overlay, selected_item, runtime_items, shown_for_user, before_after, last_message, step_count, on_chat, true, "Stopped by user.")
				Fetch.record_command_if_download(dirs.downloads, raw_cmd, int(rr.exit_code))
				fb_lines.append("$ %s -> exit %d%s" % [" ".join(raw_cmd), rr.exit_code, (" (" + rr.error + ")") if not rr.ok else ""])
				if not rr.output.strip_edges().is_empty():
					fb_lines.append(rr.output.strip_edges())

		# 4) Handle shot (private GPU 3D playtest + optional scripted input & frame sequence).
		if act.get("shot") is Dictionary:
			if _is_cancelled(cancelled):
				stop_display.call()
				return _finish_early(project_dir, dirs, overlay, selected_item, runtime_items, shown_for_user, before_after, last_message, step_count, on_chat, true, "Stopped by user.")
			did_action = true
			var sh: Dictionary = act.shot
			if notify.is_valid(): notify.call("Rendering game preview...")
			var shot_ws := await ensure_display.call()
			if _is_cancelled(cancelled):
				stop_display.call()
				return _finish_early(project_dir, dirs, overlay, selected_item, runtime_items, shown_for_user, before_after, last_message, step_count, on_chat, true, "Stopped by user.")
			var shot_out: String = str(overlay.out).path_join("shot_%03d" % step_count)
			var vr := await Index.render_view(host, {
				"base_dir": dirs.game,
				"overlay_upper": overlay.upper,
				"overlay_work": overlay.work,
				"out_dir": shot_out,
				"wayland_socket": shot_ws,
				"scene": str(sh.get("scene", "")),
				"target": str(sh.get("target", "")),
				"anim": str(sh.get("anim", "")),
				"time_sec": float(sh.get("time_sec", -1.0)),
				"yaw": float(sh.get("yaw", 32.0)),
				"pitch": float(sh.get("pitch", 22.0)),
				"dist": float(sh.get("dist", 0.0)),
				"frames": int(sh.get("frames", 10)),
				"seq_every": int(sh.get("seq_every", 0)),
				"use_game_cam": bool(sh.get("use_game_cam", false)),
				"inputs": sh.get("inputs", []),
				"cancelled": cancelled
			})
			if vr.get("cancelled", false) or _is_cancelled(cancelled):
				stop_display.call()
				return _finish_early(project_dir, dirs, overlay, selected_item, runtime_items, shown_for_user, before_after, last_message, step_count, on_chat, true, "Stopped by user.")
			if vr.ok and vr.get("runtime_items") is Array and not vr.runtime_items.is_empty():
				var sh_sc := str(sh.get("scene", "")).trim_prefix("res://")
				var main_sc := str(cur_idx.get("main_scene", "")).trim_prefix("res://")
				if sh_sc.is_empty() or sh_sc == main_sc:
					runtime_items = vr.runtime_items.duplicate()
			if vr.ok:
				var lbl := "Rendered view (%s)" % str(sh.get("scene", "main_scene"))
				step_img_refs.append({"root": shot_out, "rel": "view.png", "label": lbl})
				shown_for_user.append({"path": vr.png_path, "label": lbl})
				for simg in vr.get("sequence_images", []):
					var slbl := "Sequence frame: " + str(simg.rel).get_file()
					step_img_refs.append({"root": shot_out, "rel": str(simg.rel), "label": slbl})
					shown_for_user.append({"path": str(simg.abs), "label": slbl})
				var perf: Dictionary = vr.meta.get("perf", {}) if vr.get("meta") is Dictionary else {}
				var perf_str := ", %.1f FPS, %d triangles, %d draw calls" % [float(perf.get("fps", 0.0)), int(perf.get("triangles", 0)), int(perf.get("draw_calls", 0))] if not perf.is_empty() else ""
				if bool(perf.get("software_renderer", false)):
					perf_str += " [software renderer: %s — GPU card not used]" % str(perf.get("adapter", "unknown"))
				fb_lines.append("Rendered %s (%d items visible, %d sequence frames%s)." % [vr.png_path.get_file(), vr.items.size(), vr.get("sequence_images", []).size(), perf_str])
			else:
				fb_lines.append("Render failed: %s\n%s" % [vr.error, vr.output.right(2000)])

		# 5) Handle show (BoxIO-verified real images written by model in /work).
		if act.get("show") is Array:
			for rel in act.show:
				var im := _load_image_from_overlay(dirs.game, overlay.upper, str(rel))
				if im.ok:
					step_img_refs.append({"root": str(im.root), "rel": str(im.rel), "label": str(im.image.label)})
					shown_for_user.append({"path": str(im.abs), "label": str(im.image.label)})
				else:
					fb_lines.append("Show failed: " + str(im.error))

		if did_action or not parsed.errors.is_empty():
			append_chat(project_dir, {
				"role": "tool",
				"step": step_count,
				"item": selected_item,
				"text": "\n".join(fb_lines),
				"image_refs": step_img_refs
			})
			continue

		# Before handing back to the user after file edits, run sandboxed import + boot check.
		var ov_diff := diff_overlay(project_dir, overlay, selected_item)
		var has_changes: bool = not ov_diff.selected_changed.is_empty() or not ov_diff.other_changed.is_empty() or not ov_diff.deleted.is_empty()
		if has_changes and not auto_checked and not opts.get("skip_auto_check", false):
			if _is_cancelled(cancelled):
				stop_display.call()
				return _finish_early(project_dir, dirs, overlay, selected_item, runtime_items, shown_for_user, before_after, last_message, step_count, on_chat, true, "Stopped by user.")
			auto_checked = true
			var chk := await verify_project(host, project_dir, overlay, cancelled)
			if chk.get("cancelled", false) or _is_cancelled(cancelled):
				stop_display.call()
				return _finish_early(project_dir, dirs, overlay, selected_item, runtime_items, shown_for_user, before_after, last_message, step_count, on_chat, true, "Stopped by user.")
			if chk.get("runtime_items") is Array and not chk.runtime_items.is_empty():
				runtime_items = chk.runtime_items.duplicate()
			if not chk.ok:
				fb_lines.append("Project check found errors to fix before showing the user:\n" + "\n".join(chk.errors))
				append_chat(project_dir, {"role": "tool", "step": step_count, "item": selected_item, "text": "\n".join(fb_lines), "image_refs": step_img_refs})
				continue
			if not chk.missing.is_empty() and opts.get("report_missing", true):
				fb_lines.append("Tracking notes (non-blocking): " + "; ".join(chk.missing))
			# Replay the user's exact sent_view camera & moment so both model and user see before vs after.
			if not replayed_sent_view and opts.has("sent_view") and opts.sent_view is Dictionary and not opts.get("skip_sent_view_replay", false):
				var sv: Dictionary = opts.sent_view
				if sv.get("png_bytes") is PackedByteArray and not sv.png_bytes.is_empty():
					if _is_cancelled(cancelled):
						stop_display.call()
						return _finish_early(project_dir, dirs, overlay, selected_item, runtime_items, shown_for_user, before_after, last_message, step_count, on_chat, true, "Stopped by user.")
					replayed_sent_view = true
					var cam: Dictionary = sv.get("camera", {})
					if notify.is_valid(): notify.call("Replaying user's camera and moment (before vs after)...")
					var ba_ws := await ensure_display.call()
					if _is_cancelled(cancelled):
						stop_display.call()
						return _finish_early(project_dir, dirs, overlay, selected_item, runtime_items, shown_for_user, before_after, last_message, step_count, on_chat, true, "Stopped by user.")
					var ba_out: String = str(overlay.out).path_join("sent_view_after")
					var after_vr := await Index.render_view(host, {
						"base_dir": dirs.game,
						"overlay_upper": overlay.upper,
						"overlay_work": overlay.work,
						"out_dir": ba_out,
						"wayland_socket": ba_ws,
						"scene": str(sv.get("scene", "")),
						"target": str(cam.get("target", selected_item)),
						"yaw": float(cam.get("yaw", 32.0)),
						"pitch": float(cam.get("pitch", 22.0)),
						"dist": float(cam.get("dist", 0.0)),
						"anim": str(cam.get("anim", "")),
						"time_sec": float(cam.get("time_sec", -1.0)),
						"use_game_cam": bool(cam.get("use_game_cam", false)),
						"frames": maxi(4, int(sv.get("frame", 10))),
						"cancelled": cancelled
					})
					if after_vr.get("cancelled", false) or _is_cancelled(cancelled):
						stop_display.call()
						return _finish_early(project_dir, dirs, overlay, selected_item, runtime_items, shown_for_user, before_after, last_message, step_count, on_chat, true, "Stopped by user.")
					if after_vr.ok:
						var before_wr := BoxIO.write_regular_bytes(str(overlay.out), "sent_view_before.png", sv.png_bytes)
						var before_path: String = str(before_wr.abs) if before_wr.ok else ""
						var perf: Dictionary = after_vr.meta.get("perf", {}) if after_vr.get("meta") is Dictionary else {}
						before_after = {"before_path": before_path, "after_path": after_vr.png_path, "before_bytes": sv.png_bytes, "after_bytes": after_vr.png_bytes, "perf": perf}
						var ba_refs := [
							{"root": str(overlay.out), "rel": "sent_view_before.png", "label": "Before (user's exact sent view)"},
							{"root": ba_out, "rel": "view.png", "label": "After (replayed exact camera and moment)"}
						]
						shown_for_user.append({"path": before_path, "label": "Before (user's sent view)"})
						shown_for_user.append({"path": after_vr.png_path, "label": "After (replayed exact view)"})
						var perf_str := " (%.1f FPS, %d triangles, %d draw calls)" % [float(perf.get("fps", 0.0)), int(perf.get("triangles", 0)), int(perf.get("draw_calls", 0))] if not perf.is_empty() else ""
						fb_lines.append("Replayed the user's exact camera and moment after your change%s. Before and after images are attached; confirm in prose or adjust." % perf_str)
						append_chat(project_dir, {"role": "tool", "step": step_count, "item": selected_item, "text": "\n".join(fb_lines), "image_refs": ba_refs})
						continue
		break

	stop_display.call()
	if _is_cancelled(cancelled):
		return _finish_early(project_dir, dirs, overlay, selected_item, runtime_items, shown_for_user, before_after, last_message, step_count, on_chat, true, "Stopped by user.")
	var final_index := await Index.index_project_sandboxed(host, dirs.game, overlay.upper, runtime_items, {"overlay_work": overlay.work, "cancelled": cancelled, "bwrap_bin": str(opts.get("bwrap_bin", Sandbox.BWRAP))})
	if final_index.get("cancelled", false) or _is_cancelled(cancelled):
		return _finish_early(project_dir, dirs, overlay, selected_item, runtime_items, shown_for_user, before_after, last_message, step_count, on_chat, true, "Stopped by user.")
	var final_diff := diff_overlay(project_dir, overlay, selected_item, final_index)
	return {
		"ok": true,
		"message": last_message,
		"images": shown_for_user,
		"before_after": before_after,
		"diff": final_diff,
		"index": final_index,
		"downloads": Fetch.load_ledger(dirs.downloads),
		"steps": step_count
	}

# Refresh Godot's .godot import cache outside game/ (mounting game/ read-only)
# so read-only Play and Editor View load imported textures/models cleanly without
# ever putting .godot/ into diffs, clash checks, Apply, or Undo.
static func sync_game_imports(host: Node, project_dir: String, cancelled: Callable = Callable()) -> Dictionary:
	if _is_cancelled(cancelled):
		return {"ok": false, "cancelled": true, "error": "Stopped by user."}
	var dirs := layout(project_dir)
	if not FileAccess.file_exists(str(dirs.game).path_join("project.godot")):
		return {"ok": true}
	DirAccess.make_dir_recursive_absolute(str(dirs.game).path_join(".godot"))
	DirAccess.make_dir_recursive_absolute(str(dirs.godot_cache))
	return await Sandbox.run_command(host, {
		"argv": ["godot", "--headless", "--path", "/work", "--import"],
		"game_ro_dir": dirs.game,
		"godot_cache_dir": dirs.godot_cache,
		"godot_cache_rw": true,
		"tools_py_dir": dirs.tools_py,
		"cancelled": cancelled
	})

# Run godot --headless --import (reusing .godot/ in overlay) + boot check inside bwrap.
static func verify_project(host: Node, project_dir: String, overlay: Dictionary, cancelled: Callable = Callable()) -> Dictionary:
	var dirs := layout(project_dir)
	var idx := Index.index_project(dirs.game, overlay.upper)
	var errors := []
	if _is_cancelled(cancelled):
		return {"ok": false, "cancelled": true, "errors": ["Stopped by user."], "missing": idx.missing, "runtime_items": []}
	if not FileAccess.file_exists(str(overlay.upper).path_join("project.godot")) and not FileAccess.file_exists(str(dirs.game).path_join("project.godot")):
		return {"ok": false, "errors": ["Missing project.godot."], "missing": idx.missing, "runtime_items": []}
	var logs_dir: String = str(overlay.get("logs", str(overlay.dir).path_join("logs")))
	var imp := await Sandbox.run_command(host, {
		"argv": ["godot", "--headless", "--path", "/work", "--import"],
		"base_dir": dirs.game, "overlay_upper": overlay.upper, "overlay_work": overlay.work,
		"logs_ro_dir": logs_dir, "tools_py_dir": dirs.tools_py, "cancelled": cancelled
	})
	if imp.get("cancelled", false) or _is_cancelled(cancelled):
		return {"ok": false, "cancelled": true, "errors": ["Stopped by user."], "missing": idx.missing, "runtime_items": []}
	if not imp.ok:
		errors.append("Godot import failed (exit %d):\n%s" % [imp.exit_code, imp.output.right(4000)])
	var boot := await Sandbox.run_command(host, {
		"argv": ["godot", "--headless", "--path", "/work", "--script", "/opt/grove/helpers/check_project.gd"],
		"base_dir": dirs.game, "overlay_upper": overlay.upper, "overlay_work": overlay.work,
		"logs_ro_dir": logs_dir, "tools_py_dir": dirs.tools_py, "cancelled": cancelled
	})
	if boot.get("cancelled", false) or _is_cancelled(cancelled):
		return {"ok": false, "cancelled": true, "errors": ["Stopped by user."], "missing": idx.missing, "runtime_items": []}
	var rt := []
	var check_re := RegEx.create_from_string("SCRIPT ERROR|(?:^|\\n)ERROR:")
	for line in boot.output.split("\n"):
		if line.begins_with("GROVE_CHECK_JSON "):
			var parsed = JSON.parse_string(line.substr(17))
			if parsed is Dictionary:
				if not parsed.get("ok", false):
					errors.append(str(parsed.get("error", "Boot check failed.")))
				rt = parsed.get("runtime_items", [])
	if not boot.ok or check_re.search(boot.output) != null:
		errors.append("Project boot errors (exit %d):\n%s" % [boot.exit_code, boot.output.right(4000)])
	return {"ok": errors.is_empty(), "errors": errors, "missing": idx.missing, "runtime_items": rt}

# Split overlay changes into Selected item files vs Other changed files so the
# person immediately sees everything touched outside the chosen item.
static func diff_overlay(project_dir: String, overlay: Dictionary, selected_item: String = "", idx_override: Dictionary = {}) -> Dictionary:
	var dirs := layout(project_dir)
	var ov := Sandbox.overlay_changes(dirs.game, overlay.upper)
	if not ov.get("ok", false):
		return {"ok": false, "error": ov.get("error", ""), "selected_changed": [], "other_changed": [], "deleted": [], "symlinks": [], "unsafe_names": [], "oversized": [], "total_bytes": 0, "total_human": "0 B"}
	var idx := idx_override if not idx_override.is_empty() else Index.index_project(dirs.game, overlay.upper)
	var owned := []
	if not selected_item.is_empty() and idx.items.has(selected_item):
		owned = idx.items[selected_item].files
	var sel_changed := []
	var other_changed := []
	for rel in ov.added + ov.modified:
		if _belongs_to(rel, owned, selected_item):
			sel_changed.append(rel)
		else:
			other_changed.append(rel)
	sel_changed.sort()
	other_changed.sort()
	var tbytes := int(ov.get("total_bytes", 0))
	return {
		"ok": true,
		"added": ov.added,
		"modified": ov.modified,
		"deleted": ov.deleted,
		"symlinks": ov.symlinks,
		"unsafe_names": ov.get("unsafe_names", []),
		"oversized": ov.get("oversized", []),
		"total_bytes": tbytes,
		"total_human": _fmt_bytes(tbytes),
		"selected_changed": sel_changed,
		"other_changed": other_changed
	}

static func _belongs_to(rel: String, owned: Array, selected_item: String) -> bool:
	if selected_item.is_empty(): return true
	if rel.begins_with("items/" + selected_item + "/"): return true
	for fp in owned:
		var clean := str(fp).trim_prefix("res://").trim_suffix("/")
		if rel == clean or rel.begins_with(clean + "/"): return true
	return false

# Apply ONLY the overlay's changed files (excluding .godot/, .grove_logs/,
# .grove_ref/, *.uid) strictly through BoxIO (never following symlinks),
# atomically (delete first, write second, full rollback if any step fails),
# asking the person before applying files over 64 MiB while keeping the
# free-disk floor as a hard safety guard.
static func apply_overlay(project_dir: String, overlay: Dictionary, label: String = "Edit", opts: Dictionary = {}) -> Dictionary:
	var dirs := layout(project_dir)
	if Sandbox.is_play_active(dirs.saves):
		return {"ok": false, "error": "Stop Play before applying changes."}
	var ov := Sandbox.overlay_changes(dirs.game, overlay.upper)
	if not ov.get("ok", false): return {"ok": false, "error": ov.get("error", "Could not inspect changes.")}
	if not ov.get("unsafe_names", []).is_empty():
		return {"ok": false, "error": "Refused unsafe filename(s) created in /work (backslash, traversal, or control characters): %s" % ", ".join(ov.unsafe_names)}
	if not ov.symlinks.is_empty():
		return {"ok": false, "error": "Refused symlinks or special files created in /work: %s" % ", ".join(ov.symlinks)}
	var total_bytes := int(ov.get("total_bytes", 0))
	var min_free := int(opts.get("min_free_disk_bytes", Sandbox.MIN_FREE_DISK_BYTES))
	var free_b := Sandbox.free_disk_bytes(dirs.root)
	# Hard safety guard: never let Apply (x2 with Undo history) drop host free disk below floor.
	if free_b >= 0 and (free_b - total_bytes * 2) < min_free:
		return {"ok": false, "error": "Refused Apply: writing %s (x2 with Undo history) would drop free disk space below %s." % [_fmt_bytes(total_bytes), _fmt_bytes(min_free)]}
	var oversized: Array = ov.get("oversized", [])
	var max_total := int(opts.get("max_apply_bytes", MAX_APPLY_TOTAL_BYTES))
	if (not oversized.is_empty() or total_bytes > max_total) and not bool(opts.get("allow_large_files", false)):
		var msg := ""
		if not oversized.is_empty():
			var first: Dictionary = oversized[0]
			msg = "Change includes large file %s (%s exceeds %s). Confirm to apply." % [str(first.rel), _fmt_bytes(int(first.bytes)), _fmt_bytes(BoxIO.DEFAULT_MAX_READ_BYTES)]
		else:
			msg = "Change size %s exceeds %s. Confirm to apply." % [_fmt_bytes(total_bytes), _fmt_bytes(max_total)]
		return {"ok": false, "needs_confirm_large": true, "oversized": oversized, "total_bytes": total_bytes, "error": msg}

	var deleted_list: Array = ov.deleted.duplicate()
	var write_list := []
	write_list.append_array(ov.added)
	write_list.append_array(ov.modified)
	var touched := []
	touched.append_array(deleted_list)
	touched.append_array(write_list)
	if touched.is_empty():
		return {"ok": false, "error": "No file changes to apply."}

	# Validate EVERY path upfront via BoxIO.safe_rel_path: one bad name refuses the WHOLE Apply atomically!
	for raw_rel in touched:
		var rel := str(raw_rel)
		var gchk := BoxIO.safe_rel_path(dirs.game, rel)
		if not gchk.ok:
			return {"ok": false, "error": "Refused Apply due to unsafe path '%s': %s" % [rel, gchk.error]}
	for raw_rel in write_list:
		var rel := str(raw_rel)
		var uchk := BoxIO.safe_rel_path(overlay.upper, rel)
		if not uchk.ok:
			return {"ok": false, "error": "Refused Apply due to unsafe overlay path '%s': %s" % [rel, uchk.error]}
		if not BoxIO.is_regular_non_symlink(str(uchk.abs)):
			return {"ok": false, "error": "Refused unsafe overlay file %s: not a regular file." % rel}

	var revs := _load_revisions(dirs.revisions)
	var start_rev := int(overlay.get("start_rev", 0))
	var clashes := []
	for rel in touched:
		if int(revs.files.get(rel, 0)) > start_rev:
			clashes.append(rel)
	if not clashes.is_empty():
		return {"ok": false, "clash": true, "clashes": clashes, "error": "Files changed by another applied edit since this job started: %s" % ", ".join(clashes)}

	var next_rev := int(revs.rev) + 1
	var snap_dir: String = str(dirs.history).path_join("rev_%06d" % next_rev)
	var before_dir: String = snap_dir.path_join("before")
	var after_dir: String = snap_dir.path_join("after")
	DirAccess.make_dir_recursive_absolute(before_dir)
	DirAccess.make_dir_recursive_absolute(after_dir)

	# 1) Snapshot ALL affected originals BEFORE mutating dirs.game so rollback is lossless.
	var had_before_map := {} # rel -> bool
	var unique_all := {}
	for raw_rel in touched:
		var rel := str(raw_rel)
		if unique_all.has(rel): continue
		unique_all[rel] = true
		var dst: String = str(dirs.game).path_join(rel)
		var existed := BoxIO.is_regular_non_symlink(dst)
		had_before_map[rel] = existed
		if existed:
			var cp := BoxIO.copy_regular_file(dirs.game, rel, before_dir, rel)
			if not cp.ok:
				Sandbox.remove_tree(snap_dir)
				return {"ok": false, "error": "Could not snapshot original %s before Apply: %s" % [rel, cp.error]}

	# Also stage after_dir BEFORE mutating dirs.game (catches unreadable overlay files early!).
	for raw_rel in write_list:
		var rel := str(raw_rel)
		var cpa := BoxIO.copy_regular_file(overlay.upper, rel, after_dir, rel)
		if not cpa.ok:
			Sandbox.remove_tree(snap_dir)
			return {"ok": false, "error": "Refused unsafe overlay file %s: %s" % [rel, cpa.error]}

	# 2) Mutate dirs.game: DELETES FIRST (frees folder->file & file->folder collisions), then WRITES SECOND.
	var deleted_done := []
	var written_done := []
	var fail_err := ""
	for raw_rel in deleted_list:
		var rel := str(raw_rel)
		var dst: String = str(dirs.game).path_join(rel)
		if BoxIO.is_regular_non_symlink(dst):
			if DirAccess.remove_absolute(dst) != OK:
				fail_err = "Could not delete %s." % rel
				break
			deleted_done.append(rel)
			_prune_empty_parents(dirs.game, dst.get_base_dir())
	if fail_err.is_empty():
		for raw_rel in write_list:
			var rel := str(raw_rel)
			var dst: String = str(dirs.game).path_join(rel)
			# If an empty/ignored directory still sits at dst (folder -> file replacement), remove it safely.
			if DirAccess.dir_exists_absolute(dst) and not BoxIO.is_symlink(dst):
				Sandbox.remove_tree(dst)
			var dst_w := BoxIO.copy_regular_file(after_dir, rel, dirs.game, rel)
			if not dst_w.ok:
				fail_err = "Could not apply %s: %s" % [rel, dst_w.error]
				break
			written_done.append(rel)

	if not fail_err.is_empty():
		# All-or-nothing rollback: undo every write, restore every original from before_dir, drop snap_dir!
		for rel in written_done:
			var dst: String = str(dirs.game).path_join(rel)
			if BoxIO.is_regular_non_symlink(dst):
				DirAccess.remove_absolute(dst)
				_prune_empty_parents(dirs.game, dst.get_base_dir())
		var restore_set := {}
		for rel in deleted_done: restore_set[rel] = true
		for rel in written_done: restore_set[rel] = true
		for rel in restore_set:
			if bool(had_before_map.get(rel, false)):
				BoxIO.copy_regular_file(before_dir, rel, dirs.game, rel)
		Sandbox.remove_tree(snap_dir)
		return {"ok": false, "error": fail_err}

	var write_set := {}
	for raw_rel in write_list: write_set[str(raw_rel)] = true
	var manifest := {"rev": next_rev, "label": label, "at": Time.get_datetime_string_from_system(true, true) + "Z", "files": []}
	for rel in unique_all:
		var has_after: bool = write_set.has(rel)
		manifest.files.append({"rel": rel, "had_before": bool(had_before_map.get(rel, false)), "has_after": has_after})
		revs.files[rel] = next_rev

	BoxIO.write_host_file_safe(snap_dir.path_join("manifest.json"), (JSON.stringify(manifest, "  ") + "\n").to_utf8_buffer())
	revs.rev = next_rev
	revs.undo.append(next_rev)
	revs.redo.clear()
	_save_revisions(dirs.revisions, revs)
	discard_overlay(overlay)
	return {"ok": true, "rev": next_rev, "changed": unique_all.keys()}

static func _prune_empty_parents(root_abs: String, dir_abs: String) -> void:
	var root_s := root_abs.simplify_path()
	var cur := dir_abs.simplify_path()
	while cur != root_s and cur.begins_with(root_s + "/"):
		var d := DirAccess.open(cur)
		if d == null or not d.get_files().is_empty() or not d.get_directories().is_empty():
			break
		DirAccess.remove_absolute(cur)
		cur = cur.get_base_dir()

static func undo(project_dir: String) -> Dictionary:
	return _travel(project_dir, true)

static func redo(project_dir: String) -> Dictionary:
	return _travel(project_dir, false)

static func _travel(project_dir: String, is_undo: bool) -> Dictionary:
	var dirs := layout(project_dir)
	if Sandbox.is_play_active(dirs.saves):
		return {"ok": false, "error": "Stop Play before undoing or redoing changes."}
	var revs := _load_revisions(dirs.revisions)
	var src_stack: Array = revs.undo if is_undo else revs.redo
	var dst_stack: Array = revs.redo if is_undo else revs.undo
	if src_stack.is_empty():
		return {"ok": false, "error": "Nothing to %s." % ("undo" if is_undo else "redo")}
	var rev_id := int(src_stack.back())
	var snap_dir: String = str(dirs.history).path_join("rev_%06d" % rev_id)
	var mr := BoxIO.read_plain_json(snap_dir, "manifest.json")
	if not mr.ok or not mr.data is Dictionary:
		return {"ok": false, "error": "Missing or damaged history manifest for revision %d." % rev_id}
	var manifest: Dictionary = mr.data
	var next_rev := int(revs.rev) + 1
	var restored := []
	var src_root := snap_dir.path_join("before" if is_undo else "after")
	var items_list: Array = manifest.get("files", [])
	# Deletes FIRST, then restores SECOND so folder<->file replacements undo/redo cleanly!
	for item in items_list:
		var rel := str(item.rel)
		var want_exists := bool(item.had_before) if is_undo else bool(item.has_after)
		if not want_exists:
			var dst: String = str(dirs.game).path_join(rel)
			if BoxIO.is_regular_non_symlink(dst):
				DirAccess.remove_absolute(dst)
				_prune_empty_parents(dirs.game, dst.get_base_dir())
			revs.files[rel] = next_rev
			restored.append(rel)
	for item in items_list:
		var rel := str(item.rel)
		var want_exists := bool(item.had_before) if is_undo else bool(item.has_after)
		if want_exists:
			var dst: String = str(dirs.game).path_join(rel)
			if DirAccess.dir_exists_absolute(dst) and not BoxIO.is_symlink(dst):
				Sandbox.remove_tree(dst)
			BoxIO.copy_regular_file(src_root, rel, dirs.game, rel)
			revs.files[rel] = next_rev
			restored.append(rel)
	src_stack.pop_back()
	dst_stack.append(rev_id)
	revs.rev = next_rev
	_save_revisions(dirs.revisions, revs)
	return {"ok": true, "rev": rev_id, "restored": restored}

# Export a free-made game with an explicit confirmation gate warning the person
# that outside Grove the bwrap box is not around the player's process.
static func export_game(project_dir: String, dest_dir: String, confirmed: bool = false) -> Dictionary:
	var dirs := layout(project_dir)
	var files := Index.effective_files(dirs.game)
	var scripts := []
	for e in files:
		if str(e.rel).ends_with(".gd"): scripts.append(e.rel)
	var downloads := Fetch.load_ledger(dirs.downloads)
	var warning := "An exported game runs outside Grove's bubblewrap sandbox: players execute the model's GDScript (%d scripts) with normal OS permissions (files and network). Review the script list and downloaded assets (%d items) before sharing. On Linux, Play-Sandboxed.sh is included to run with bwrap; Windows and macOS players do not get bwrap automatically." % [scripts.size(), downloads.size()]
	if not confirmed:
		return {"ok": false, "needs_confirm": true, "warning": warning, "scripts": scripts, "downloads": downloads}
	var out := ProjectSettings.globalize_path(dest_dir).simplify_path()
	if out.is_empty() or DirAccess.dir_exists_absolute(out):
		return {"ok": false, "error": "Choose a new destination folder that does not already exist."}
	var game_out := out.path_join("game")
	DirAccess.make_dir_recursive_absolute(game_out)
	for e in files:
		var fr := BoxIO.read_regular_bytes(str(e.root), str(e.rel))
		if fr.ok:
			BoxIO.write_regular_bytes(game_out, str(e.rel), fr.bytes)
	BoxIO.write_host_file_safe(out.path_join("ASSET_CREDITS.txt"), Fetch.credits_text(dirs.downloads).to_utf8_buffer())
	var notice := warning + "\n\nScripts included:\n" + ("\n".join(scripts) if not scripts.is_empty() else "(none)") + "\n"
	BoxIO.write_host_file_safe(out.path_join("PLAY_NOTICE.txt"), notice.to_utf8_buffer())
	var wf := BoxIO.read_regular_bytes(Sandbox.helpers_dir(), "wayland_filter.txt")
	if not wf.ok:
		Sandbox.remove_tree(out)
		return {"ok": false, "error": "Could not bundle Wayland clipboard filter: " + str(wf.error)}
	BoxIO.write_host_file_safe(out.path_join("wayland_filter.txt"), wf.bytes)
	BoxIO.write_host_file_safe(out.path_join("empty.txt"), PackedByteArray())
	var sh_path := out.path_join("Play-Sandboxed.sh")
	var sh := """#!/usr/bin/env bash
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
GODOT="${GODOT:-$(command -v godot || true)}"
BWRAP_BIN="$(command -v bwrap || true)"
PY_BIN="$(command -v python3 || true)"
if [ -z "$GODOT" ] || [ ! -x "$GODOT" ]; then
  echo "Godot binary not found (set GODOT=/path/to/godot)." >&2
  exit 1
fi
if [ -z "$BWRAP_BIN" ] || [ ! -x "$BWRAP_BIN" ]; then
  echo "bubblewrap (bwrap) is required for sandboxed play." >&2
  exit 1
fi
if [ -z "$PY_BIN" ] || [ ! -x "$PY_BIN" ] || [ ! -f "$HERE/wayland_filter.txt" ]; then
  echo "python3 and bundled wayland_filter.txt are required for sandboxed play." >&2
  exit 1
fi
SAVE="$HERE/saves"
mkdir -p "$SAVE"
if [ -z "${WAYLAND_DISPLAY:-}" ] || [ -z "${XDG_RUNTIME_DIR:-}" ]; then
  echo "Wayland session required for sandboxed play (refusing X11)." >&2
  exit 1
fi
WSOCK="$WAYLAND_DISPLAY"; [[ "$WSOCK" == /* ]] || WSOCK="$XDG_RUNTIME_DIR/$WSOCK"
if [ ! -S "$WSOCK" ]; then
  echo "Wayland socket not found: $WSOCK" >&2
  exit 1
fi
SOCK_DIR="$(mktemp -d "${TMPDIR:-/tmp}/grove-play-XXXXXX")"
chmod 700 "$SOCK_DIR"
WL_PID=""
cleanup() {
  if [ -n "$WL_PID" ] && kill -0 "$WL_PID" 2>/dev/null; then
    kill -TERM "$WL_PID" 2>/dev/null || true
    wait "$WL_PID" 2>/dev/null || true
  fi
  rm -rf "$SOCK_DIR"
}
trap cleanup EXIT INT TERM
env -i PATH=/usr/bin:/bin "$PY_BIN" -I "$HERE/wayland_filter.txt" "$SOCK_DIR/wl.sock" "$WSOCK" &
WL_PID=$!
for _ in $(seq 1 300); do
  [ -S "$SOCK_DIR/wl.sock" ] && break
  kill -0 "$WL_PID" 2>/dev/null || break
  sleep 0.01
done
if [ ! -S "$SOCK_DIR/wl.sock" ]; then
  echo "Wayland clipboard filter failed to start." >&2
  exit 1
fi
GPU_ARGS=()
RNODE=""
for cand in /dev/dri/renderD128 /dev/dri/renderD*; do
  if [ -e "$cand" ] && [ -r "/sys/class/drm/$(basename "$cand")/dev" ]; then
    RNODE="$cand"
    break
  fi
done
if [ -n "$RNODE" ]; then
  RNAME="$(basename "$RNODE")"
  MAJMIN="$(cat "/sys/class/drm/$RNAME/dev")"
  LINK_TGT="$(readlink "/sys/dev/char/$MAJMIN")"
  PCI_DEV="$(realpath "/sys/class/drm/$RNAME/device")"
  GPU_ARGS+=(--dir /dev/dri --dev-bind "$RNODE" "$RNODE" --dir /sys/dev/char --symlink "$LINK_TGT" "/sys/dev/char/$MAJMIN" --ro-bind "$PCI_DEV" "$PCI_DEV")
  for cdir in "$PCI_DEV"/drm/card*; do
    [ -d "$cdir" ] && GPU_ARGS+=(--tmpfs "$cdir")
  done
fi
EMPTY_ARGS=()
[ -f "$HERE/empty.txt" ] && EMPTY_ARGS=(--ro-bind "$HERE/empty.txt" /proc/cmdline)
# Runs offline (--unshare-all) with Grove's bundled default-deny Wayland clipboard filter.
rc=0
env -i PATH=/usr/bin:/bin "$BWRAP_BIN" --unshare-all --unshare-user --disable-userns \\
  --hostname grove --die-with-parent --new-session --clearenv \\
  --proc /proc --dev /dev --tmpfs /tmp \\
  "${EMPTY_ARGS[@]}" \\
  --ro-bind /usr /usr --symlink usr/bin /bin --symlink usr/lib /lib --symlink usr/lib64 /lib64 \\
  --ro-bind-try /etc/alternatives /etc/alternatives --ro-bind-try /etc/ld.so.cache /etc/ld.so.cache \\
  --ro-bind-try /etc/fonts /etc/fonts --ro-bind-try /etc/glvnd /etc/glvnd --ro-bind-try /etc/vulkan /etc/vulkan \\
  "${GPU_ARGS[@]}" \\
  --ro-bind "$GODOT" /opt/grove/godot --ro-bind "$HERE/game" /game --bind "$SAVE" /home/player \\
  --dir /run/user/1000 --ro-bind "$SOCK_DIR/wl.sock" /run/user/1000/wayland-0 \\
  --chdir /game --setenv PATH /opt/grove:/usr/bin:/bin --setenv HOME /home/player \\
  --setenv XDG_RUNTIME_DIR /run/user/1000 --setenv WAYLAND_DISPLAY wayland-0 \\
  -- /opt/grove/godot --path /game --display-driver wayland --accessibility-driver dummy --audio-driver Dummy "$@" || rc=$?
exit "$rc"
"""
	BoxIO.write_host_file_safe(sh_path, sh.to_utf8_buffer())
	OS.execute("/usr/bin/chmod", ["+x", sh_path])
	return {"ok": true, "path": out, "scripts": scripts, "downloads": downloads}

# Read Play's log (stored strictly outside saves/) and save file listing through
# BoxIO AFTER Play has stopped (never reading saves/ while Play is still running!).
static func inspect_play_outputs(project_dir: String) -> Dictionary:
	var dirs := layout(project_dir)
	if Sandbox.is_play_active(dirs.saves):
		return {"play_active": true, "log": "", "save_files": [], "runtime_items": []}
	var log_r := BoxIO.read_regular_text(dirs.logs, "play.log")
	var log_text := str(log_r.text) if log_r.ok else ""
	var save_files := []
	if DirAccess.dir_exists_absolute(dirs.saves) and not BoxIO.is_symlink(dirs.saves):
		var found := {}
		Index._walk_files(dirs.saves, "", found, dirs.saves)
		for k in found:
			var ks := str(k)
			if ks in [".grove_play.log", ".grove_runtime_items.jsonl"]: continue
			if ks.begins_with(".cache/") or ks.begins_with(".config/"): continue
			save_files.append(ks)
		save_files.sort()
	var rt_items := []
	var rt_r := BoxIO.read_regular_text(dirs.saves, ".grove_runtime_items.jsonl")
	if rt_r.ok:
		for line in str(rt_r.text).split("\n", false):
			var j := JSON.new()
			if j.parse(line) == OK and j.data is Dictionary:
				rt_items.append(j.data)
	return {"log": log_text, "save_files": save_files, "runtime_items": rt_items}
