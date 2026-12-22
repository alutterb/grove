@tool
extends RefCounted
## Concurrent model job queue, O(k) clash detection,
## and plain Jobs strip UI shared by Studio and Focused Editor.
const Store = preload("res://addons/grove/workspace.gd")
const RoomGroup = preload("res://addons/grove/room_group.gd")
const Production = preload("res://addons/grove/production.gd")
const LiveStream = preload("res://addons/grove/live_stream.gd")

const DEFAULT_CONCURRENCY := 3
const PREFS := "user://grove_jobs.cfg"

signal changed

class DoneSignal extends RefCounted:
	signal finished(job:Dictionary)
	var over := false
	func _init(): finished.connect(_mark)
	func _mark(_job:Dictionary): over = true
	# A job refused before any request finishes before its caller can wait.
	func wait():
		if not over: await finished

var prefs_path := PREFS
var max_concurrent := DEFAULT_CONCURRENCY
var jobs:Array = []
var watched_id := 0
var _next_id := 1
var _runner:Callable
var _provider_fn:Callable

static func load_concurrency(path:String=PREFS) -> int:
	var cfg := ConfigFile.new()
	if cfg.load(path) != OK: return DEFAULT_CONCURRENCY
	var raw = cfg.get_value("jobs", "max_concurrent", DEFAULT_CONCURRENCY)
	if raw is int or raw is float: return maxi(1, int(raw))
	return DEFAULT_CONCURRENCY

static func save_concurrency(count:int, path:String=PREFS) -> String:
	var cfg := ConfigFile.new()
	if FileAccess.file_exists(path): cfg.load(path)
	cfg.set_value("jobs", "max_concurrent", maxi(1, count))
	return "" if cfg.save(path) == OK else "Could not save concurrency preference."

static func is_gguf(provider:String, model_name:String="") -> bool:
	return provider == "gguf" or model_name.strip_edges().to_lower().ends_with(".gguf")

static func clear_call(job:Dictionary) -> void:
	var ctx = job.get("call_ctx")
	if ctx is Dictionary: ctx.clear()
	job.call_ctx = {}

func dispose() -> void:
	for job in jobs:
		clear_call(job)
	jobs.clear()
	_runner = Callable()
	_provider_fn = Callable()

static func make_call(on_delta:=Callable(), on_thinking:=Callable(), on_correction:=Callable(), on_waiting:=Callable(), on_visual:=Callable()) -> Dictionary:
	return {
		"cancelled": false,
		"http_handle": {"cancelled": false, "buffered": null},
		"on_delta": on_delta,
		"on_thinking": on_thinking,
		"on_correction": on_correction,
		"on_waiting": on_waiting,
		"on_visual": on_visual
	}

# ---- Fast O(k) clash detection ----

static func touched_keys(ops:Array, base_world:Dictionary={}) -> Dictionary:
	var keys := {}
	for op in ops:
		if not op is Dictionary: continue
		var kind := str(op.get("op", ""))
		if kind == "project":
			var val = op.get("value")
			if val is Dictionary:
				for field in val: keys["World." + str(field)] = true
			continue
		var table := str(op.get("table", ""))
		var id := str(op.get("id", ""))
		if table.is_empty() or id.is_empty(): continue
		keys[table + "." + id] = true
		if table == "props" and not base_world.is_empty():
			var existing = base_world.get("props", {}).get(id)
			if existing is Dictionary:
				if kind == "patch" and op.get("value") is Dictionary:
					for child in RoomGroup.children(base_world, id, op.value):
						keys["props." + str(child.id)] = true
				elif kind == "remove" and RoomGroup.is_room(existing):
					for member in RoomGroup.members(base_world, id):
						keys["props." + str(member)] = true
	return keys

static func _diff_fields(before, after) -> PackedStringArray:
	var out := PackedStringArray()
	if not before is Dictionary or not after is Dictionary:
		return out
	var seen := {}
	for k in before: seen[str(k)] = true
	for k in after: seen[str(k)] = true
	var names := seen.keys()
	names.sort()
	for k in names:
		if before.has(k) != after.has(k) or before.get(k) != after.get(k):
			out.append(str(k))
	return out

static func _public_value(val):
	if val is Dictionary: return Production.public_record(val)
	return val

static func _short_value(val, limit:int=220) -> String:
	if val == null: return "(removed)"
	var text := JSON.stringify(_public_value(val), "", true, true)
	return text.left(limit - 1) + "…" if text.length() > limit else text

static func _proposed_for_key(ops:Array, key:String):
	var parts := key.split(".", true, 1)
	var table := parts[0]
	var id := parts[1] if parts.size() > 1 else ""
	var matched := []
	for op in ops:
		if not op is Dictionary: continue
		if table == "World" and op.get("op") == "project" and op.get("value") is Dictionary and op.value.has(id):
			matched.append(op.value[id])
		elif str(op.get("table", "")) == table and str(op.get("id", "")) == id:
			matched.append("(remove)" if op.get("op") == "remove" else op.get("value"))
	if matched.is_empty(): return null
	return matched[-1]

# O(k) over only the records ops touches. Never diffs or copies the whole world.
static func find_clashes(ops:Array, base_world:Dictionary, current_world:Dictionary) -> Array:
	var clashes := []
	var keys := touched_keys(ops, base_world)
	var sorted := keys.keys()
	sorted.sort()
	for key in sorted:
		var parts := str(key).split(".", true, 1)
		var table := parts[0]
		var id := parts[1] if parts.size() > 1 else ""
		var before
		var now
		if table == "World":
			before = base_world.get(id)
			now = current_world.get(id)
		else:
			before = base_world.get(table, {}).get(id)
			now = current_world.get(table, {}).get(id)
		if before == now: continue
		var fields := _diff_fields(before, now)
		clashes.append({
			"key": key,
			"table": table,
			"id": id,
			"fields": Array(fields),
			"before": before,
			"saved": now,
			"proposed": _proposed_for_key(ops, key)
		})
	return clashes

# O(1) check for Focused Editor: fetches only the single edited record from lens.
static func find_focused_clash(ops:Array, base_record, lens) -> Array:
	if ops.is_empty() or lens == null: return []
	var first = ops[0]
	if not first is Dictionary: return []
	var table := str(first.get("table", ""))
	var id := str(first.get("id", ""))
	if table.is_empty() or id.is_empty(): return []
	var before = null if first.get("op") == "put" else base_record
	var now = null
	if table == "props":
		if lens.world.get("props", {}).has(id):
			var fetched:Dictionary = lens.fetch(id)
			if not fetched.has("error"): now = fetched.record
	else:
		now = lens.world.get(table, {}).get(id)
	if now == before: return []
	var key := table + "." + id
	return [{
		"key": key,
		"table": table,
		"id": id,
		"fields": Array(_diff_fields(before, now)),
		"before": before,
		"saved": now,
		"proposed": _proposed_for_key(ops, key)
	}]

static func clash_keys(clashes:Array) -> PackedStringArray:
	var out := PackedStringArray()
	for c in clashes: out.append(str(c.key))
	return out

static func format_clash_prompt(previous_ops:Array, clashes:Array, _current_world:Dictionary={}, replay_error:String="") -> String:
	var lines := PackedStringArray([
		"Clash notice: another accepted change updated records while you were working."
	])
	for c in clashes:
		var fields:Array = c.get("fields", [])
		var changed := (" (%s changed)" % ", ".join(fields)) if not fields.is_empty() else " (added or removed)"
		var summary := "removed"
		if c.saved is Dictionary and not fields.is_empty():
			var pub:Dictionary = _public_value(c.saved)
			var delta := {}
			for f in fields:
				delta[f] = pub.get(f, null)
			summary = JSON.stringify(delta, "", true, true)
		elif c.saved != null:
			summary = JSON.stringify(_public_value(c.saved), "", true, true)
		lines.append("- %s%s. Current saved values: %s" % [c.key, changed, summary])
	if not replay_error.is_empty():
		lines.append("Replaying your earlier edits against the current project failed: " + replay_error)
	lines.append("Your previous proposed edits were: " + JSON.stringify({"ops": previous_ops}, "", true, true))
	lines.append("Redo your edits against the current project state above so both changes work together without overwriting the accepted change unless the user's request specifically overrides it. Return the complete JSON in the requested format.")
	return "\n".join(lines)

static func format_clash_versions(clashes:Array, replay_error:String="") -> Array:
	var out := []
	if not replay_error.is_empty():
		out.append("Replay issue on current state: " + replay_error)
	for c in clashes:
		var fields:Array = c.get("fields", [])
		var detail := (" (%s)" % ", ".join(fields)) if not fields.is_empty() else ""
		out.append("Clash on %s%s:\n  Saved now: %s\n  This job proposed: %s" % [
			c.key, detail, _short_value(c.saved), _short_value(c.proposed)
		])
	return out

static func make_label(prompt:String, target_name:String="") -> String:
	var clean := " ".join(prompt.strip_edges().split("\n", false))
	var snippet := clean.left(44) + ("…" if clean.length() > 44 else "")
	return (target_name + " — " + snippet) if not target_name.is_empty() else snippet

# ---- Queue & slot scheduler ----

func setup(runner:Callable, provider_fn:Callable, path:String=PREFS) -> void:
	_runner = runner
	_provider_fn = provider_fn
	prefs_path = path
	reload_prefs()

func reload_prefs() -> void:
	max_concurrent = load_concurrency(prefs_path)

func set_concurrency(count:int) -> String:
	max_concurrent = maxi(1, count)
	var err := save_concurrency(max_concurrent, prefs_path)
	pump()
	changed.emit()
	return err

func effective_limit() -> int:
	if _provider_fn.is_valid():
		var info = _provider_fn.call()
		if info is Array and info.size() >= 2 and is_gguf(str(info[0]), str(info[1])):
			return 1
	return max_concurrent

func find(id:int) -> Dictionary:
	for job in jobs:
		if int(job.id) == id: return job
	return {}

func running_count() -> int:
	var n := 0
	for job in jobs:
		if job.status == "running": n += 1
	return n

func active_count() -> int:
	var n := 0
	for job in jobs:
		if job.status in ["queued", "running"]: n += 1
	return n

func ready_count() -> int:
	var n := 0
	for job in jobs:
		if job.status == "ready": n += 1
	return n

func has_active() -> bool:
	return active_count() > 0

func revising_for(current_pending:Dictionary) -> Dictionary:
	if current_pending.is_empty(): return {}
	for job in jobs:
		if job.status in ["queued", "running"] and is_same(job.previous_pending, current_pending): return job
	return {}

func watched_job() -> Dictionary:
	var job := find(watched_id)
	if not job.is_empty(): return job
	for item in jobs:
		if item.status == "running": return item
	return {}

func watch(id:int, live_reply:RichTextLabel) -> void:
	var old := find(watched_id)
	if not old.is_empty(): old.live.detach_label()
	watched_id = id
	var next := find(id)
	if not next.is_empty() and is_instance_valid(live_reply):
		next.live.bind_label(live_reply)
	elif is_instance_valid(live_reply):
		live_reply.text = ""
		live_reply.hide()
	changed.emit()

func enqueue(spec:Dictionary, live_reply:RichTextLabel=null) -> Dictionary:
	var id := _next_id
	_next_id += 1
	var live := LiveStream.new()
	var job := {
		"id": id,
		"prompt": str(spec.get("prompt", "")),
		"label": str(spec.get("label", make_label(str(spec.get("prompt", ""))))),
		"target": spec.get("target", {}),
		"zone": str(spec.get("zone", "")),
		"staged": {},
		"selected_ref": str(spec.get("selected_ref", "")),
		"role": str(spec.get("role", "auto")),
		"request": spec.get("request", {"text": str(spec.get("prompt", ""))}),
		"status": "queued",
		"detail": "Queued",
		"started_msec": 0,
		"base_revision": str(spec.get("base_revision", "")),
		"base_world": spec.get("base_world", {}),
		"base_record": spec.get("base_record"),
		"ops": [],
		"world": {},
		"proposal": {},
		"notes": [],
		"visual_review": {},
		"continued": false,
		"draft_id": "",
		"room_warnings": [],
		"clash_redos": 0,
		"clash_prompt": "",
		"clash_notes": [],
		"clash_versions": [],
		"clash_error": "",
		"error": "",
		"empty_finish": false,
		"revising": bool(spec.get("revising", false)),
		"revises": int(spec.get("revises", 0)),
		"input_before": str(spec.get("input_before", "")),
		"previous_pending": spec.get("previous_pending", {}),
		"live": live,
		"call_ctx": {},
		"done": DoneSignal.new()
	}
	jobs.append(job)
	var current_watched := find(watched_id)
	if current_watched.is_empty() or current_watched.status != "running":
		watch(id, live_reply)
	pump()
	changed.emit()
	return job

func requeue_clash(job:Dictionary, clashes:Array, current_world:Dictionary, current_revision:String, current_record=null, replay_error:String="") -> bool:
	var names := clash_keys(clashes)
	if int(job.clash_redos) >= 1:
		job.clash_versions = format_clash_versions(clashes, replay_error)
		job.clash_error = replay_error
		job.detail = "Clashed twice — review both versions"
		job.status = "ready"
		changed.emit()
		return false
	job.clash_redos = int(job.clash_redos) + 1
	var label := ", ".join(names) if not names.is_empty() else "current state"
	var msg := "Clash on %s — redoing on current state." % label
	job.clash_prompt = format_clash_prompt(job.ops, clashes, current_world, replay_error)
	job.clash_notes.append("Redone on current state after %s changed." % label)
	job.base_world = current_world
	job.base_revision = current_revision
	job.base_record = current_record
	job.ops = []
	job.world = {}
	job.proposal = {}
	if not job.revising and job.request is Dictionary: job.request.erase("proposal")
	job.clash_versions = []
	job.clash_error = ""
	job.error = ""
	job.status = "queued"
	job.detail = "Clash on %s — redoing" % label
	job.live.correction([msg])
	pump()
	changed.emit()
	return true

func retry_failed(id:int, current_world:Dictionary, current_revision:String, current_record=null, live_reply:RichTextLabel=null) -> void:
	var job := find(id)
	if job.is_empty() or job.status != "failed": return
	job.base_world = current_world
	job.base_revision = current_revision
	job.base_record = current_record
	job.error = ""
	job.detail = "Queued"
	job.ops = []
	job.world = {}
	job.proposal = {}
	if not job.revising and job.request is Dictionary: job.request.erase("proposal")
	job.clash_redos = 0
	job.clash_prompt = ""
	job.clash_versions = []
	job.clash_error = ""
	job.status = "queued"
	job.live.clear()
	watch(id, live_reply)
	pump()
	changed.emit()

func cancel(id:int, model, live_reply:RichTextLabel=null) -> bool:
	var job := find(id)
	if job.is_empty(): return false
	if job.status == "queued":
		job.call_ctx = {"cancelled": true}
		job.error = "Cancelled."
		job.status = "cancelled"
		remove(id, live_reply)
		job.done.finished.emit(job)
		pump()
		return true
	if job.status == "running":
		if job.call_ctx.is_empty(): job.call_ctx = {"cancelled": true}
		model.cancel_call(job.call_ctx)
		job.detail = "Stopping..."
		changed.emit()
		return true
	return false

func remove(id:int, live_reply:RichTextLabel=null) -> void:
	var idx := -1
	for i in jobs.size():
		if int(jobs[i].id) == id:
			idx = i
			break
	if idx < 0: return
	var job:Dictionary = jobs[idx]
	job.live.detach_label()
	clear_call(job)
	jobs.remove_at(idx)
	if watched_id == id:
		watched_id = 0
		var next := watched_job()
		if not next.is_empty(): watch(int(next.id), live_reply)
		elif is_instance_valid(live_reply):
			live_reply.text = ""
			live_reply.hide()
	changed.emit()

func pump() -> void:
	if not _runner.is_valid(): return
	var limit := effective_limit()
	for job in jobs:
		if running_count() >= limit: break
		if job.status != "queued": continue
		job.status = "running"
		job.started_msec = Time.get_ticks_msec()
		if job.detail == "Queued": job.detail = "Working"
		changed.emit()
		_launch(job)

func _launch(job:Dictionary) -> void:
	await _runner.call(job)
	pump()
	changed.emit()

# ---- Plain Jobs strip UI ----

# Rows and buttons are updated in place: replacing a button between mouse press and
# release would lose the click.
static func render_strip(host, box:VBoxContainer, queue, open_review_id:int, callbacks:Dictionary) -> void:
	if not is_instance_valid(box): return
	var card:Control = box.get_parent()
	var hide_single:bool = queue.jobs.size() == 1 and int(queue.jobs[0].id) == open_review_id
	var shown:Array = [] if hide_single else queue.jobs
	if is_instance_valid(card): card.visible = not shown.is_empty()
	var rows := {}   # job id -> row; 0 is the Ready note
	for child in box.get_children():
		var id := int(child.get_meta("job_id"))
		if (id == 0 and not shown.is_empty() and queue.ready_count() > 0) or shown.any(func(j): return int(j.id) == id):
			rows[id] = child
		else:
			box.remove_child(child)
			child.queue_free()
	if shown.is_empty(): return
	if queue.ready_count() > 0 and not rows.has(0):
		var note = host._label(box, "Ready jobs stay in memory until applied — review before closing.", host.SOFT, 12, true)
		note.set_meta("job_id", 0)
		box.move_child(note, 0)
	var active_total:int = queue.active_count()
	var now := Time.get_ticks_msec()
	for job in shown:
		var id := int(job.id)
		var tint:Color = host.SOFT
		var text := ""
		var buttons := []   # [text, action, accent]
		match str(job.status):
			"queued":
				text = "Queued · %s" % job.label
				buttons = [["Stop", callbacks.stop, false]]
			"running":
				tint = host.AMBER
				var elapsed := maxi(0, floori((now - int(job.started_msec)) / 1000.0))
				var detail := str(job.detail)
				text = "● %s · %s · %d s" % [job.label, detail, elapsed] if not detail.is_empty() else "● %s · %d s" % [job.label, elapsed]
				if active_total > 1: buttons.append(["Watch", callbacks.watch, id == queue.watched_id])
				buttons.append(["Stop", callbacks.stop, false])
			"ready":
				var clashed:bool = not job.clash_versions.is_empty()
				tint = host.AMBER if clashed else host.MINT
				var prefix := "⚠ Clash · " if clashed else ("Reviewing · " if id == open_review_id else "✓ Ready · ")
				text = prefix + job.label
				if id != open_review_id: buttons.append(["Review", callbacks.review, true])
				buttons.append(["Discard", callbacks.discard, false])
			"failed":
				tint = host.RED
				text = "! %s · %s" % [job.label, str(job.error).get_slice("\n", 0).left(80)]
				buttons = [["Retry", callbacks.retry, false], ["Dismiss", callbacks.dismiss, false]]
		if not rows.has(id):
			rows[id] = host._box(box, false, true, false, 6)
			rows[id].set_meta("job_id", id)
			host._label(rows[id], "", tint, 12, true)
		var row:HBoxContainer = rows[id]
		var lbl:Label = row.get_child(0)
		lbl.text = text
		lbl.tooltip_text = str(job.prompt)
		host._font(lbl, 12, tint)
		var kept := {}
		for b in row.get_children().slice(1):
			if buttons.any(func(spec): return spec[0] == b.text): kept[b.text] = b
			else:
				row.remove_child(b)
				b.queue_free()
		for i in buttons.size():
			var spec:Array = buttons[i]
			if kept.has(spec[0]): host._style_button(kept[spec[0]], spec[2])
			else: row.move_child(host._button(row, spec[0], spec[1].bind(id), spec[2]), i + 1)
