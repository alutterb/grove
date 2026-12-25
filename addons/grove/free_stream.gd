@tool
extends RefCounted
## Live model stream tracker and chat renderer for free-made game builds.
## Reuses LiveStream's palette, thinking trimmer, and partial JSON scanner so
## streaming thinking, prose, and tool arguments appear in plain words as they
## arrive, fold into one clickable line per finished step, keep bounded tails
## for large live outputs, and never parse BBCode tags.

const LiveStream = preload("res://addons/grove/live_stream.gd")

const COLOR_SOFT := LiveStream.COLOR_SOFT
const COLOR_MINT := LiveStream.COLOR_MINT
const COLOR_TEXT := LiveStream.COLOR_TEXT
const COLOR_AMBER := "#efbf7d"
const COLOR_RED := "#f58a8a"

const MAX_THINKING_CHARS := 8192
const MAX_TEXT_CHARS := 8192
const MAX_ARG_PREFIX_CHARS := 8192
const MAX_TOOLS_VISIBLE := 40
const MAX_COMPLETED_STEPS := 60
const QUIET_AFTER_SEC := 3

var clock: Callable = Time.get_ticks_msec
var steps: Array = [] # Array[Dictionary]
var hold_head := false # Reader is scrolled up: keep the start of the live step so its lines do not move
var _next_uid := 1
var _active_step_idx := -1
var _wait_banner := "" # Pre-step wait (e.g. workspace inspection)

static var _re_file_start: RegEx
static var _re_file_end: RegEx
static var _re_actions_start: RegEx
static var _re_actions_end: RegEx
static var _re_path_tail: RegEx

static func _init_regexes() -> void:
	if _re_file_start != null:
		return
	_re_file_start = RegEx.create_from_string("^===\\s*FILE:\\s*(.+?)\\s*===\\s*$")
	_re_file_end = RegEx.create_from_string("^===\\s*END\\s+FILE\\s*===\\s*$")
	_re_actions_start = RegEx.create_from_string("^===\\s*ACTIONS\\s*===\\s*$")
	_re_actions_end = RegEx.create_from_string("^===\\s*END\\s+ACTIONS\\s*===\\s*$")
	_re_path_tail = RegEx.create_from_string('"path"\\s*:\\s*"([^"\\\\]{1,260})"')

static func _tail(text: String, limit: int) -> String:
	return "…" + text.right(limit - 1) if text.length() > limit else text

func _tail_append(existing: String, delta: String, limit: int) -> String:
	if delta.is_empty():
		return existing
	var combined := existing + delta
	return combined if hold_head else _tail(combined, limit)

func _now_ms() -> int:
	return int(clock.call()) if clock.is_valid() else Time.get_ticks_msec()

func clear() -> void:
	steps.clear()
	_label = null
	_rows = []
	_active_step_idx = -1
	_wait_banner = ""

func has_active_step() -> bool:
	return _active_step_idx >= 0 and _active_step_idx < steps.size() and not bool(steps[_active_step_idx].done)

func active_step() -> Dictionary:
	if has_active_step():
		return steps[_active_step_idx]
	return {}

func begin_turn() -> void:
	_active_step_idx = -1
	_wait_banner = ""
	_prune_old_steps()

func set_pre_wait(msg: String) -> void:
	_wait_banner = msg.strip_edges()

func begin_step(step_num: int, provider_label: String, native_tools: bool, after_row_idx: int) -> Dictionary:
	_wait_banner = ""
	if has_active_step():
		finish_step(false)
	var now := _now_ms()
	var uid := _next_uid
	_next_uid += 1
	var step := {
		"uid": uid,
		"after_row": after_row_idx,
		"assistant_row": -1,
		"step_num": step_num,
		"provider": provider_label if not provider_label.is_empty() else "model",
		"native_tools": native_tools,
		"started_msec": now,
		"finished_msec": 0,
		"last_event_msec": now,
		"phase": "model",
		"wait_detail": "",
		"thinking": "",
		"text": "",
		"tools": [],
		"done": false,
		"expanded": true,
		"interrupted": false,
		"keep_assistant_row": false,
		"_pt_state": "prose",
		"_pt_line_buf": "",
		"_pt_file_tool_idx": -1,
		"_pt_actions_buf": ""
	}
	steps.append(step)
	_active_step_idx = steps.size() - 1
	_prune_old_steps()
	return step

func _prune_old_steps() -> void:
	var completed := 0
	for s in steps:
		if bool(s.done):
			completed += 1
	while completed > MAX_COMPLETED_STEPS and steps.size() > 1:
		var removed := false
		for i in steps.size():
			if bool(steps[i].done):
				steps.remove_at(i)
				_label = null
				if _active_step_idx > i:
					_active_step_idx -= 1
				elif _active_step_idx == i:
					_active_step_idx = -1
				completed -= 1
				removed = true
				break
		if not removed:
			break

func add_thinking(delta: String) -> void:
	if delta.is_empty() or not has_active_step():
		return
	var step: Dictionary = steps[_active_step_idx]
	step.last_event_msec = _now_ms()
	if step.phase != "tool_run":
		step.phase = "model"
		step.wait_detail = ""
	step.thinking = _tail_append(str(step.thinking), delta, MAX_THINKING_CHARS)

func add_text(delta: String) -> void:
	if delta.is_empty() or not has_active_step():
		return
	var step: Dictionary = steps[_active_step_idx]
	step.last_event_msec = _now_ms()
	if step.phase != "tool_run":
		step.phase = "model"
		step.wait_detail = ""
	if bool(step.native_tools):
		step.text = _tail_append(str(step.text), delta, MAX_TEXT_CHARS)
	else:
		_feed_local_text(step, delta)

func add_tool_event(ev: Dictionary) -> void:
	if ev.is_empty() or not has_active_step():
		return
	var step: Dictionary = steps[_active_step_idx]
	step.last_event_msec = _now_ms()
	if step.phase != "tool_run":
		step.phase = "model"
		step.wait_detail = ""
	var phase := str(ev.get("phase", "start"))
	var tid := str(ev.get("id", ""))
	var tname := str(ev.get("name", ""))
	var tool := _find_or_add_tool(step, tid, tname, phase == "start")
	if not tname.is_empty() and str(tool.name).is_empty():
		tool.name = tname
	if phase == "start":
		if ev.has("arguments"):
			_apply_tool_final_args(tool, ev.arguments, false)
	elif phase == "delta":
		var chunk := str(ev.get("delta", ""))
		if not chunk.is_empty():
			_append_tool_arg_delta(tool, chunk)
	elif phase == "done":
		if ev.has("arguments"):
			_apply_tool_final_args(tool, ev.arguments, true)
		tool.stream_done = true
		if str(tool.exec_state) == "streaming":
			tool.exec_state = "queued"

func on_model_done(tool_calls: Array, visible_text: String = "", has_error: bool = false) -> void:
	if not has_active_step():
		return
	var step: Dictionary = steps[_active_step_idx]
	step.last_event_msec = _now_ms()
	if not bool(step.native_tools):
		_flush_local_text(step)
		step.tools.clear()
		step._pt_file_tool_idx = -1
		step._pt_state = "prose"
	if str(step.text).strip_edges().is_empty() and not visible_text.strip_edges().is_empty():
		step.text = _tail_append("", visible_text.strip_edges(), MAX_TEXT_CHARS)
	for t in step.tools:
		t.stream_done = true
		if str(t.exec_state) == "streaming":
			t.exec_state = "queued"
	for tc in tool_calls:
		if not tc is Dictionary:
			continue
		var tname := str(tc.get("name", ""))
		if tname == "_format_error":
			continue
		var tid := str(tc.get("id", ""))
		var tool := _find_or_add_tool(step, tid, tname, false)
		if tc.get("arguments") is Dictionary:
			_apply_tool_final_args(tool, tc.arguments, true)
		tool.stream_done = true
		if str(tool.exec_state) == "streaming":
			tool.exec_state = "queued"
	if has_error:
		step.interrupted = true

func on_tool_exec_start(cid: String, tname: String, args: Dictionary) -> void:
	if not has_active_step():
		return
	var step: Dictionary = steps[_active_step_idx]
	step.last_event_msec = _now_ms()
	step.phase = "tool_run"
	var tool := _find_or_add_tool(step, cid, tname, false)
	if not args.is_empty():
		_apply_tool_final_args(tool, args, true)
	tool.stream_done = true
	tool.exec_state = "running"
	step.wait_detail = _wait_label_for_tool(tool)

func on_tool_exec_done(cid: String, tname: String, is_error: bool, detail: String = "") -> void:
	if not has_active_step():
		return
	var step: Dictionary = steps[_active_step_idx]
	step.last_event_msec = _now_ms()
	var tool := _find_or_add_tool(step, cid, tname, false)
	tool.stream_done = true
	tool.exec_state = "error" if is_error else "done"
	tool.exec_detail = detail

func set_step_wait(phase: String, detail: String) -> void:
	if not has_active_step():
		_wait_banner = detail
		return
	var step: Dictionary = steps[_active_step_idx]
	step.phase = phase
	step.wait_detail = detail
	step.last_event_msec = _now_ms()

func link_assistant_row(row_idx: int) -> void:
	if has_active_step() and row_idx >= 0:
		steps[_active_step_idx].assistant_row = row_idx

func reanchor(old_rows: Array, new_rows: Array) -> void:
	var anchors := {-1: -1}
	var kept := {-1: -1}
	var last := -1
	for i in old_rows.size():
		var at := new_rows.find(old_rows[i], last + 1)
		if at >= 0:
			last = at
		kept[i] = at
		anchors[i] = last
	for s in steps:
		if anchors[int(s.after_row)] != s.after_row or kept[int(s.assistant_row)] != s.assistant_row:
			_label = null
		s.after_row = anchors[int(s.after_row)]
		s.assistant_row = kept[int(s.assistant_row)]

func finish_step(interrupted: bool = false, keep_assistant_row: bool = false) -> void:
	if not has_active_step():
		return
	var step: Dictionary = steps[_active_step_idx]
	if not bool(step.native_tools):
		_flush_local_text(step)
	step.thinking = _tail(str(step.thinking), MAX_THINKING_CHARS)
	step.text = _tail(str(step.text), MAX_TEXT_CHARS)
	var now := _now_ms()
	step.done = true
	step.expanded = false
	step.phase = "done"
	step.wait_detail = ""
	step.finished_msec = now
	if interrupted:
		step.interrupted = true
	if keep_assistant_row:
		step.keep_assistant_row = true
	for t in step.tools:
		t.stream_done = true
		if str(t.exec_state) in ["streaming", "queued", "running"]:
			t.exec_state = "error" if interrupted else "done"
	_active_step_idx = -1

func toggle_step(uid: int) -> bool:
	for s in steps:
		if int(s.uid) == uid:
			s.expanded = not bool(s.expanded)
			if s.done:
				_label = null
			return true
	return false

# --- Incremental O(delta) tool argument tracking ---

static func _new_tool(tid: String, tname: String) -> Dictionary:
	return {
		"id": tid,
		"name": tname,
		"arg_prefix": "",
		"arg_tail": "",
		"prefix_newlines": 0,
		"extra_newlines": 0,
		"has_content": false,
		"ends_nl": false,
		"in_content_str": false,
		"pending_bs": false,
		"path": "",
		"lines": 0,
		"argv": [],
		"paths": [],
		"stream_done": false,
		"exec_state": "streaming",
		"exec_detail": ""
	}

static func _find_or_add_tool(step: Dictionary, tid: String, tname: String, force_new_if_no_id: bool) -> Dictionary:
	var tools: Array = step.tools
	if not tid.is_empty():
		for i in range(tools.size() - 1, -1, -1):
			if str(tools[i].id) == tid:
				return tools[i]
	if not force_new_if_no_id and not tname.is_empty():
		for i in range(tools.size() - 1, -1, -1):
			var cur: Dictionary = tools[i]
			if str(cur.name) == tname and (tid.is_empty() or str(cur.id).is_empty()) and (not bool(cur.stream_done) or str(cur.exec_state) in ["streaming", "queued", "running"]):
				if not tid.is_empty() and str(cur.id).is_empty():
					cur.id = tid
				return cur
	var created := _new_tool(tid, tname)
	tools.append(created)
	return created

static func _count_trailing_bs(s: String) -> int:
	var n := 0
	var i := s.length() - 1
	while i >= 0 and s.unicode_at(i) == 92:
		n += 1
		i -= 1
	return n

static func _append_tool_arg_delta(tool: Dictionary, chunk: String) -> void:
	var prefix: String = str(tool.arg_prefix)
	if prefix.length() < MAX_ARG_PREFIX_CHARS:
		var room := MAX_ARG_PREFIX_CHARS - prefix.length()
		var take := chunk.left(room)
		var overflow := chunk.substr(room) if chunk.length() > room else ""
		tool.arg_prefix = prefix + take
		_sync_tool_from_prefix(tool)
		if not overflow.is_empty():
			# Transition cleanly from bounded prefix scan to O(delta) overflow line counting.
			tool.pending_bs = (_count_trailing_bs(str(tool.arg_prefix)) % 2) == 1
			tool.in_content_str = str(tool.name) == "write_file" and str(tool.arg_prefix).contains('"content"')
			_scan_overflow_chunk(tool, overflow)
	else:
		_scan_overflow_chunk(tool, chunk)

static func _sync_tool_from_prefix(tool: Dictionary) -> void:
	var parsed := LiveStream.scan_partial(str(tool.arg_prefix))
	var doc: Dictionary = parsed.get("doc", {})
	if doc.is_empty():
		return
	_apply_tool_dict(tool, doc, false)

static func _scan_overflow_chunk(tool: Dictionary, chunk: String) -> void:
	# Keep a short rolling tail in case "path" appears after a large "content" field.
	if str(tool.name) == "write_file" and str(tool.path).is_empty():
		var tail: String = str(tool.arg_tail) + chunk
		if tail.length() > 384:
			tail = tail.right(384)
		tool.arg_tail = tail
		_init_regexes()
		var m := _re_path_tail.search(tail)
		if m != null:
			tool.path = m.get_string(1).strip_edges()
	if not bool(tool.in_content_str):
		return
	var bs := bool(tool.pending_bs)
	var extra := int(tool.extra_newlines)
	var has_c := bool(tool.has_content)
	var ends_nl := bool(tool.ends_nl)
	var in_c := true
	for i in chunk.length():
		var code := chunk.unicode_at(i)
		if bs:
			bs = false
			has_c = true
			if code == 110: # 'n'
				extra += 1
				ends_nl = true
			else:
				ends_nl = false
		elif code == 92: # '\\'
			bs = true
		elif code == 34: # '"'
			in_c = false
			break
		else:
			has_c = true
			ends_nl = false
	tool.pending_bs = bs
	tool.extra_newlines = extra
	tool.has_content = has_c
	tool.ends_nl = ends_nl
	tool.in_content_str = in_c
	tool.lines = 0 if not has_c else (int(tool.prefix_newlines) + extra + (0 if ends_nl else 1))

static func _apply_tool_final_args(tool: Dictionary, raw_args: Variant, clear_prefix: bool) -> void:
	var doc := {}
	if raw_args is Dictionary:
		doc = raw_args
	elif raw_args is String and not raw_args.strip_edges().is_empty():
		var j := JSON.new()
		if j.parse(raw_args) == OK and j.data is Dictionary:
			doc = j.data
	if not doc.is_empty():
		_apply_tool_dict(tool, doc, true)
	if clear_prefix:
		tool.arg_prefix = ""
		tool.arg_tail = ""

static func _apply_tool_dict(tool: Dictionary, doc: Dictionary, is_final: bool) -> void:
	var tname := str(tool.name)
	if tname == "write_file":
		if doc.get("path") is String and not str(doc.path).strip_edges().is_empty():
			tool.path = str(doc.path).strip_edges()
		if doc.get("content") is String:
			var c: String = str(doc.content)
			var nls := c.count("\n")
			var has_c := not c.is_empty()
			var ends_nl := c.ends_with("\n")
			if is_final:
				tool.lines = 0 if not has_c else (nls + (0 if ends_nl else 1))
			else:
				tool.prefix_newlines = nls
				tool.has_content = has_c
				tool.ends_nl = ends_nl
				tool.lines = 0 if not has_c else (nls + int(tool.extra_newlines) + (0 if ends_nl else 1))
	elif tname == "run":
		if doc.get("argv") is Array and not doc.argv.is_empty():
			var arr := []
			for tok in doc.argv:
				arr.append(str(tok))
			tool.argv = arr
	elif tname == "view_images":
		var p = doc.get("paths")
		if p is String and not p.strip_edges().is_empty():
			tool.paths = [p.strip_edges()]
		elif p is Array and not p.is_empty():
			var out := []
			for item in p:
				if not str(item).strip_edges().is_empty():
					out.append(str(item).strip_edges())
			tool.paths = out

# --- Local plain-text streaming parser (=== FILE: === / === ACTIONS ===) ---

func _feed_local_text(step: Dictionary, delta: String) -> void:
	_init_regexes()
	var buf: String = str(step._pt_line_buf) + delta.replace("\r\n", "\n").replace("\r", "\n")
	var nl := buf.find("\n")
	while nl >= 0:
		var line := buf.left(nl)
		buf = buf.substr(nl + 1)
		_consume_local_line(step, line, true)
		nl = buf.find("\n")
	step._pt_line_buf = buf
	# Stream partial prose immediately unless the line might be starting a === delimiter.
	if str(step._pt_state) == "prose" and not buf.is_empty() and not _could_be_marker_prefix(buf):
		step.text = _tail_append(str(step.text), buf, MAX_TEXT_CHARS)
		step._pt_line_buf = ""

func _flush_local_text(step: Dictionary) -> void:
	var rem := str(step._pt_line_buf)
	step._pt_line_buf = ""
	if not rem.is_empty():
		_consume_local_line(step, rem, false)

static func _could_be_marker_prefix(s: String) -> bool:
	if s.begins_with("==="):
		return true
	return s == "=" or s == "=="

func _consume_local_line(step: Dictionary, line: String, had_nl: bool) -> void:
	var st := str(step._pt_state)
	if st == "prose":
		var mf := _re_file_start.search(line)
		if mf != null:
			var fpath := mf.get_string(1).strip_edges()
			var tool := _new_tool("pt_file_%d" % (step.tools.size() + 1), "write_file")
			tool.path = fpath
			step.tools.append(tool)
			step._pt_file_tool_idx = step.tools.size() - 1
			step._pt_state = "file"
			return
		if _re_actions_start.search(line) != null:
			step._pt_state = "actions"
			step._pt_actions_buf = ""
			return
		step.text = _tail_append(str(step.text), line + ("\n" if had_nl else ""), MAX_TEXT_CHARS)
	elif st == "file":
		var idx := int(step._pt_file_tool_idx)
		if _re_file_end.search(line) != null:
			if idx >= 0 and idx < step.tools.size():
				step.tools[idx].stream_done = true
				step.tools[idx].exec_state = "queued"
			step._pt_file_tool_idx = -1
			step._pt_state = "prose"
			return
		if idx >= 0 and idx < step.tools.size():
			step.tools[idx].lines = int(step.tools[idx].lines) + 1
	elif st == "actions":
		if _re_actions_end.search(line) != null:
			_sync_local_actions(step, true)
			step._pt_state = "prose"
			step._pt_actions_buf = ""
			return
		var abuf := str(step._pt_actions_buf)
		if abuf.length() < MAX_ARG_PREFIX_CHARS:
			step._pt_actions_buf = (abuf + line + "\n").left(MAX_ARG_PREFIX_CHARS)
			_sync_local_actions(step, false)

func _sync_local_actions(step: Dictionary, finished: bool) -> void:
	var parsed := LiveStream.scan_partial(str(step._pt_actions_buf))
	var act: Dictionary = parsed.get("doc", {})
	if act.is_empty():
		return
	if act.get("run") is Array:
		for i in act.run.size():
			var cmd = act.run[i]
			if cmd is Array and not cmd.is_empty():
				var tool := _find_or_add_tool(step, "pt_run_%d" % i, "run", false)
				_apply_tool_dict(tool, {"argv": cmd}, finished)
				if finished:
					tool.stream_done = true
					if str(tool.exec_state) == "streaming": tool.exec_state = "queued"
	if act.get("show") is Array and not act.show.is_empty():
		var tool := _find_or_add_tool(step, "pt_show", "view_images", false)
		_apply_tool_dict(tool, {"paths": act.show}, finished)
		if finished:
			tool.stream_done = true
			if str(tool.exec_state) == "streaming": tool.exec_state = "queued"
	if act.get("delete") is Array:
		for i in act.delete.size():
			var rel := str(act.delete[i]).strip_edges()
			if not rel.is_empty():
				var tool := _find_or_add_tool(step, "pt_del_%d" % i, "delete", false)
				tool.path = rel
				if finished:
					tool.stream_done = true
					if str(tool.exec_state) == "streaming": tool.exec_state = "queued"

# --- Plain-English descriptions, elapsed time, and folding summaries ---

static func elapsed_seconds(step: Dictionary, now_ms: int) -> int:
	var end_ms := int(step.finished_msec) if (bool(step.done) and int(step.finished_msec) > 0) else now_ms
	return maxi(0, floori((end_ms - int(step.started_msec)) / 1000.0))

static func _clean_path(raw: String) -> String:
	return raw.strip_edges().trim_prefix("/work/").trim_prefix("./")

static func _short_cmd(raw: String, limit: int = 72) -> String:
	var single := " ".join(raw.replace("\r", " ").replace("\n", " ").split(" ", false))
	return single.left(limit - 1) + "…" if single.length() > limit else single

static func _describe_argv(argv: Array) -> String:
	if argv.is_empty():
		return ""
	var prog := str(argv[0]).get_file()
	if prog in ["godot", "godot4"]:
		if "--import" in argv:
			return "a Godot import check"
		for tok in argv:
			if "check_project" in str(tok):
				return "a check"
		if "--headless" in argv:
			return "a Godot check"
		return "Godot"
	if prog in ["bash", "sh", "/bin/bash", "/bin/sh"] and argv.size() >= 3 and str(argv[1]) in ["-c", "-lc"]:
		return _short_cmd(str(argv[2]))
	var shown := PackedStringArray()
	shown.append(prog)
	for i in range(1, mini(argv.size(), 5)):
		shown.append(str(argv[i]))
	return _short_cmd(" ".join(shown))

static func _wait_label_for_tool(tool: Dictionary) -> String:
	var tname := str(tool.name)
	if tname == "finish":
		return "check (importing and starting the game)"
	if tname == "run":
		var desc := _describe_argv(tool.argv)
		return desc if not desc.is_empty() else "command"
	if tname == "write_file":
		var p := _clean_path(str(tool.path))
		return ("writing " + p) if not p.is_empty() else "writing a file"
	if tname == "view_images":
		return "loading pictures"
	return tname.replace("_", " ")

static func describe_tool(tool: Dictionary, step_done: bool = false) -> String:
	var tname := str(tool.name)
	var done := bool(tool.stream_done) or step_done
	var st := str(tool.exec_state)
	if tname == "write_file":
		var p := _clean_path(str(tool.path))
		var lines := int(tool.lines)
		var lword := "line" if lines == 1 else "lines"
		if not done:
			if not p.is_empty() and lines > 0:
				return "Writing %s, %d %s so far" % [p, lines, lword]
			if not p.is_empty():
				return "Writing %s..." % p
			if lines > 0:
				return "Writing a file, %d %s so far" % [lines, lword]
			return "Writing a file..."
		if st == "error":
			return "Write failed: %s" % (p if not p.is_empty() else "file")
		if not p.is_empty() and lines > 0:
			return "Wrote %s (%d %s)" % [p, lines, lword]
		if not p.is_empty():
			return "Wrote %s" % p
		return "Wrote a file"
	if tname == "run":
		var desc := _describe_argv(tool.argv)
		if not done and st == "streaming":
			return ("Preparing to run %s..." % desc) if not desc.is_empty() else "Preparing a command..."
		if st == "running":
			return ("Running %s..." % desc) if not desc.is_empty() else "Running a command..."
		if st == "error":
			var d := (" · " + str(tool.exec_detail)) if not str(tool.exec_detail).is_empty() else ""
			return ("Command failed: %s%s" % [desc, d]) if not desc.is_empty() else ("Command failed%s" % d)
		if st == "done" or step_done:
			return ("Ran %s" % desc) if not desc.is_empty() else "Ran a command"
		return ("Running %s" % desc) if not desc.is_empty() else "Running a command"
	if tname == "view_images":
		var ps: Array = tool.paths if tool.paths is Array else []
		var shown := PackedStringArray()
		for p in ps.slice(0, 3):
			shown.append(_clean_path(str(p)))
		var extra := (" (+%d more)" % (ps.size() - 3)) if ps.size() > 3 else ""
		var joined := ", ".join(shown) + extra
		if not done or st == "running":
			return ("Looking at %s..." % joined) if not shown.is_empty() else "Looking at pictures..."
		return ("Looked at %s" % joined) if not shown.is_empty() else "Looked at pictures"
	if tname == "ask_user":
		return "Asking a question"
	if tname == "finish":
		if st == "running":
			return "Running a check (importing and starting the game)..."
		if st == "error":
			return "Ran a check (found issues to fix)"
		if st == "done" or step_done:
			return "Ran a check · ready"
		return "Finishing up..."
	if tname == "delete":
		var p := _clean_path(str(tool.path))
		return ("Deleted %s" % p) if (done or st == "done") else ("Deleting %s..." % p)
	var nice := tname.replace("_", " ").capitalize()
	return nice if not nice.is_empty() else "Tool call"

static func quiet_notice(step: Dictionary, now_ms: int) -> String:
	if bool(step.done):
		return ""
	var elapsed := elapsed_seconds(step, now_ms)
	var quiet := maxi(0, floori((now_ms - int(step.last_event_msec)) / 1000.0))
	var phase := str(step.phase)
	var detail := str(step.wait_detail)
	if phase == "retry":
		return detail if not detail.is_empty() else ("Waiting to retry · %d s" % elapsed)
	if phase == "compact":
		return "Compacting earlier steps · %d s" % elapsed
	if phase == "inspect":
		return "Inspecting workspace · %d s" % elapsed
	if phase == "tool_run":
		var what := detail if not detail.is_empty() else "command"
		return "Waiting for %s · %d s" % [what, elapsed]
	if phase == "model":
		var has_any: bool = not str(step.thinking).is_empty() or not str(step.text).is_empty() or not step.tools.is_empty()
		if not has_any:
			return "Waiting for %s · %d s" % [str(step.provider), elapsed]
		if quiet >= QUIET_AFTER_SEC:
			return "Waiting for %s (quiet for %d s · %d s elapsed)" % [str(step.provider), quiet, elapsed]
	return ""

static func step_summary_line(step: Dictionary, now_ms: int) -> String:
	var secs := elapsed_seconds(step, now_ms)
	var num := int(step.step_num)
	if not bool(step.done):
		var head := "▾" if bool(step.expanded) else "▸"
		var phase_lbl := str(step.provider)
		if str(step.phase) == "tool_run" and not str(step.wait_detail).is_empty():
			phase_lbl = "Running " + str(step.wait_detail)
		elif str(step.phase) == "retry":
			phase_lbl = "Waiting to retry"
		return "%s Step %d · %s · %d s" % [head, num, phase_lbl, secs]
	var arrow := "▾" if bool(step.expanded) else "▸"
	var bits := PackedStringArray()
	var wrote_paths := PackedStringArray()
	var ran_count := 0
	var ran_first := ""
	var viewed := 0
	var checked := false
	var asked := false
	for t in step.tools:
		var tn := str(t.name)
		if tn == "write_file":
			var p := _clean_path(str(t.path))
			if not p.is_empty():
				wrote_paths.append(p)
		elif tn == "run":
			ran_count += 1
			if ran_first.is_empty():
				ran_first = _describe_argv(t.argv)
		elif tn == "view_images":
			viewed += maxi(1, t.paths.size())
		elif tn == "finish":
			checked = true
		elif tn == "ask_user":
			asked = true
	if wrote_paths.size() == 1:
		bits.append("Wrote " + wrote_paths[0])
	elif wrote_paths.size() == 2:
		bits.append("Wrote %s, %s" % [wrote_paths[0], wrote_paths[1]])
	elif wrote_paths.size() > 2:
		bits.append("Wrote %d files" % wrote_paths.size())
	if ran_count == 1:
		bits.append("Ran " + (ran_first if not ran_first.is_empty() else "command"))
	elif ran_count > 1:
		bits.append("Ran %d commands" % ran_count)
	if viewed > 0:
		bits.append("Looked at %d %s" % [viewed, "picture" if viewed == 1 else "pictures"])
	if checked:
		bits.append("Ran check")
	if asked:
		bits.append("Asked a question")
	if bits.is_empty():
		if bool(step.interrupted):
			bits.append("Interrupted")
		elif not str(step.text).strip_edges().is_empty():
			var preview := str(step.text).strip_edges().get_slice("\n", 0)
			bits.append(preview.left(56) + ("…" if preview.length() > 56 else ""))
		elif not str(step.thinking).strip_edges().is_empty():
			bits.append("Thought")
		else:
			bits.append("Finished")
	var joined := ", ".join(bits)
	if joined.length() > 92:
		joined = joined.left(91) + "…"
	return "%s Step %d · %d s · %s" % [arrow, num, secs, joined]

# --- RichTextLabel renderer (stack API only: never parses BBCode on model/user text) ---

# Rows and finished steps form an immutable prefix. Resume at its end, even
# when the assistant row for the current step has just been written to disk.
var _label: RichTextLabel
var _rows: Array = []
var _next_row := 0
var _next_step := 0
var _live_lines := []
var _font: FontVariation
var _checked := {}
var _fonts := {}
var _non_ascii := RegEx.create_from_string("[^\\x00-\\x7f]")

# Ask the OS once for a missing character. Keep the editor's font untouched
# and never change a font already used to shape earlier paragraphs. A variation
# shares the editor font's glyphs. Duplicating the font file itself makes both
# copies draw new letters over the same glyph picture.
func _font_for(label: RichTextLabel, text: String) -> Font:
	if _font == null:
		_font = FontVariation.new()
		_font.base_font = label.get_theme_font("normal_font")
		_font.fallbacks = _font.base_font.fallbacks
	for match_ in _non_ascii.search_all(text):
		var ch: String = match_.get_string()
		if _checked.has(ch):
			continue
		_checked[ch] = true
		var code := ch.unicode_at(0)
		if _font.has_char(code) or _font.fallbacks.any(func(f): return f.has_char(code)):
			continue
		var family := "emoji" if code >= 0x1f000 and code <= 0x1faff else _font.get_font_name()
		for path in OS.get_system_font_path_for_text(family, ch):
			if not _fonts.has(path):
				var file := FontFile.new()
				file.allow_system_fallback = false
				if file.load_dynamic_font(path) != OK:
					continue
				_fonts[path] = file
			if _fonts[path].has_char(code):
				_font = _font.duplicate()
				var fallbacks := _font.fallbacks
				fallbacks.append(_fonts[path])
				_font.fallbacks = fallbacks
				break
	return _font

# The workspace snapshot changes the sent text of the newest user row,
# while display_text (what the reader sees) stays the same.
func _same_history(rows: Array) -> bool:
	if rows.size() < _next_row:
		return false
	if is_same(rows, _rows):
		return true
	for i in _next_row:
		if rows[i] == _rows[i]:
			continue
		if not rows[i] is Dictionary or not _rows[i] is Dictionary:
			return false
		if not rows[i].has("display_text") or not _rows[i].has("display_text"):
			return false
		for key in ["role", "item", "summary", "display_text"]:
			if rows[i].get(key) != _rows[i].get(key):
				return false
	return true

func render_into(label: RichTextLabel, rows: Array, now_ms: int = -1) -> void:
	if not is_instance_valid(label):
		return
	if _label != label or not _same_history(rows):
		label.clear()
		_label = label
		_next_row = 0
		_next_step = 0
		_live_lines.clear()
	_rows = rows

	var ts := now_ms if now_ms >= 0 else _now_ms()
	var lines := []
	var covered := {}
	for i in range(_next_step, steps.size()):
		var step: Dictionary = steps[i]
		if not step.done or not step.keep_assistant_row:
			covered[int(step.assistant_row)] = true

	var step_idx := _next_step
	var stable := 0
	for idx in range(_next_row - 1, rows.size()):
		if idx >= _next_row and rows[idx] is Dictionary and not covered.has(idx):
			_render_chat_row(lines, rows[idx])
		while step_idx < steps.size() and steps[step_idx].after_row == idx:
			var step: Dictionary = steps[step_idx]
			if not step.done:
				stable = lines.size()
				_next_row = idx + 1
				_next_step = step_idx
			_render_step(lines, step, ts)
			step_idx += 1

	if not has_active_step():
		stable = lines.size()
		_next_row = rows.size()
		_next_step = steps.size()
		if not _wait_banner.is_empty():
			lines.append([_wait_banner + "\n\n", COLOR_AMBER])
		elif rows.is_empty() and steps.is_empty():
			lines.append(["No messages yet. Describe the game you want to build, or attach reference pictures.\n", COLOR_SOFT])

	# All runs end on a paragraph boundary. Keep unchanged lines of the live
	# step too. Removing from the back leaves the final empty paragraph ready
	# for add_text, without invalidating layout above the edit.
	var same := 0
	while same < mini(lines.size(), _live_lines.size()) and lines[same] == _live_lines[same]:
		same += 1
	for i in range(same, _live_lines.size()):
		for j in _live_lines[i][0].count("\n"):
			label.remove_paragraph(label.get_paragraph_count() - 2, true)
	for i in range(same, lines.size()):
		var line: Array = lines[i]
		if line.size() == 3:
			label.push_meta(line[2])
		label.push_font(_font_for(label, line[0]))
		label.push_color(Color(line[1]))
		label.add_text(line[0])
		label.pop()
		label.pop()
		if line.size() == 3:
			label.pop()
	_live_lines = lines.slice(stable)

func _render_chat_row(lines: Array, row: Dictionary) -> void:
	var role := str(row.get("role", ""))
	if role == "tool_results":
		return
	var shown := str(row.get("display_text", row.get("text", ""))).strip_edges()
	if shown.is_empty():
		return
	var is_summary := bool(row.get("summary", false))
	var who := "Summary" if is_summary else ("You" if role == "user" else ("Grove" if role == "status" else "Model"))
	var tag := (" [" + str(row.item) + "]") if not str(row.get("item", "")).is_empty() else ""
	var hdr_col := COLOR_MINT if role == "user" else (COLOR_AMBER if role == "status" else COLOR_SOFT)
	lines.append(["%s%s:\n" % [who, tag], hdr_col])
	lines.append([shown + "\n\n", COLOR_TEXT])

func _render_step(lines: Array, step: Dictionary, now_ms: int) -> void:
	var hdr_col := COLOR_MINT if not bool(step.done) else COLOR_SOFT
	lines.append([step_summary_line(step, now_ms) + "\n", hdr_col, "step:%d" % int(step.uid)])
	if not bool(step.expanded):
		lines.append(["\n", COLOR_TEXT])
		return

	var wait_msg := quiet_notice(step, now_ms)
	if not wait_msg.is_empty():
		lines.append(["  " + wait_msg + "\n", COLOR_AMBER])

	var thought := LiveStream._trim_thinking(str(step.thinking))
	if not thought.is_empty():
		lines.append(["  Thinking\n", COLOR_SOFT])
		for line in thought.split("\n"):
			lines.append(["  " + line + "\n", COLOR_SOFT])

	var body := str(step.text).strip_edges()
	# The live preview has a bounded tail. Expanding a saved native reply
	# should show the whole answer, even when it spans many pages.
	var row_idx := int(step.assistant_row)
	if step.done and step.native_tools and not step.keep_assistant_row and row_idx >= 0 and row_idx < _rows.size():
		var row: Dictionary = _rows[row_idx]
		var saved := str(row.get("display_text", row.get("text", ""))).strip_edges()
		if saved.length() > body.length():
			body = saved
	if not body.is_empty():
		lines.append(["  Text\n", COLOR_MINT])
		for line in body.split("\n"):
			lines.append(["  " + line + "\n", COLOR_TEXT])

	var tools: Array = step.tools if step.tools is Array else []
	if not tools.is_empty():
		lines.append(["  Tools\n", COLOR_MINT])
		var hidden := maxi(0, tools.size() - MAX_TOOLS_VISIBLE)
		if hidden > 0:
			lines.append(["  (+%d earlier tool %s)\n" % [hidden, "call" if hidden == 1 else "calls"], COLOR_SOFT])
		for t in tools.slice(hidden):
			var st := str(t.exec_state)
			var tcol := COLOR_RED if st == "error" else (COLOR_AMBER if st == "running" else COLOR_TEXT)
			lines.append(["  • " + describe_tool(t, bool(step.done)) + "\n", tcol])

	lines.append(["\n", COLOR_TEXT])
