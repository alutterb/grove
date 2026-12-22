extends SceneTree
## Tests Stage 2 part 2 (row 5): concurrent model jobs, out-of-order completion,
## fast O(k) clash detection & redo, 2-clash stop with both versions named,
## per-job cancel & lost connection, rate-limit concurrency step-down, GGUF
## serialization, ChatGPT serialized OAuth renew, AI setup setting, and Focused Editor jobs.
const Studio = preload("res://addons/grove/studio.gd")
const Store = Studio.Store
const ModelJobs = preload("res://addons/grove/model_jobs.gd")
const P = preload("res://addons/grove/plan_protocol.gd")
const Parts = preload("res://runtime/partitions.gd")

class Gate extends RefCounted:
	signal opened
	var is_open := false
	func open():
		if is_open: return
		is_open = true
		opened.emit()
	func wait():
		if not is_open: await opened

# Controllable concurrent transport: holds each request on a Gate so tests can
# verify peak concurrency, cancel one handle without touching siblings, and
# release replies in any order!
class ConcurrentTransport extends "res://addons/grove/model_http.gd":
	var entries := []   # [{id, url, body, handle, reader, gate, reply, error, status, rate_limited, chunk}]
	var active := 0
	var peak := 0
	var token_calls := 0
	var responder:Callable

	func request(node:Node, url:String, _headers:PackedStringArray, payload:String, _timeout:int, _limit:int, reader=null) -> Array:
		var handle := _next_handle
		_next_handle = {}
		if handle.is_empty():
			handle = {"cancelled": false, "buffered": null, "shared": true}
		_inflight.append(handle)
		var body = Store.parse(payload) if payload and payload.begins_with("{") else {}
		if url == P.TOKEN:
			token_calls += 1
			await node.get_tree().process_frame
			await node.get_tree().process_frame
			_inflight.erase(handle)
			var tok := JSON.stringify({"access_token":"fresh-access","refresh_token":"fresh-refresh","scope":P.SCOPES,"expires_in":3600,"token_type":"Bearer"})
			return [HTTPRequest.RESULT_SUCCESS, 200, PackedStringArray(), tok.to_utf8_buffer()]
		if url.ends_with("/api/tags"):
			_inflight.erase(handle)
			return [HTTPRequest.RESULT_SUCCESS, 200, PackedStringArray(), '{"models":[{"name":"mock:latest"}]}'.to_utf8_buffer()]
		active += 1
		peak = maxi(peak, active)
		var entry := {
			"url": url, "body": body, "handle": handle, "reader": reader,
			"gate": Gate.new(), "reply": {"ops": []}, "error": "", "status": 200,
			"retryable": false, "rate_limited": false, "chunk": ""
		}
		entries.append(entry)
		if responder.is_valid(): responder.call(entry)
		if reader != null and not str(entry.chunk).is_empty():
			_emit_delta(url, reader, str(entry.chunk))
		while not entry.gate.is_open and not handle.get("cancelled", false):
			await node.get_tree().process_frame
		active -= 1
		_inflight.erase(handle)
		if handle.get("cancelled", false):
			return [HTTPRequest.RESULT_CONNECTION_ERROR]
		if not str(entry.error).is_empty():
			var err_doc := {"error": str(entry.error)}
			if entry.retryable: err_doc.retryable = true
			if entry.rate_limited: err_doc.rate_limited = true
			var code := int(entry.status) if int(entry.status) != 200 else 502
			return [HTTPRequest.RESULT_SUCCESS, code, PackedStringArray(), JSON.stringify(err_doc).to_utf8_buffer()]
		var raw:String = entry.reply if entry.reply is String else JSON.stringify(entry.reply)
		if reader != null:
			_emit_delta(url, reader, raw)
			_emit_done(url, reader, raw)
			return [HTTPRequest.RESULT_SUCCESS, 200, PackedStringArray(), PackedByteArray()]
		return [HTTPRequest.RESULT_SUCCESS, 200, PackedStringArray(), JSON.stringify({"raw": raw}).to_utf8_buffer()]

	func _emit_delta(url:String, reader, text:String):
		if url.ends_with("/responses"):
			reader.line("data: " + JSON.stringify({"type": "response.output_text.delta", "delta": text}))
			reader.line("")
		elif url.ends_with("/api/chat"):
			reader.line(JSON.stringify({"message": {"content": text}, "done": false}))
		else:
			reader.line(JSON.stringify({"delta": text}))

	func _emit_done(url:String, reader, raw:String):
		if url.ends_with("/responses"):
			reader.line('data: {"type":"response.completed","response":{"status":"completed"}}')
			reader.line("")
		elif url.ends_with("/api/chat"):
			reader.line('{"done":true}')
		else:
			reader.line(JSON.stringify({"raw": raw}))

var checks := 0
var failures := 0
var folder := ProjectSettings.globalize_path("user://model-jobs-test-%d-%d" % [OS.get_process_id(), Time.get_ticks_usec()])

func _init(): run.call_deferred()

func check(ok:bool, label:String) -> bool:
	checks += 1
	if not ok:
		failures += 1
		printerr("FAILED: ", label)
	return ok

func cleanup(dir_path:String):
	var d = DirAccess.open(dir_path)
	if not d: return
	d.include_hidden = true
	for f in d.get_files(): d.remove(f)
	for sub in d.get_directories():
		if d.is_link(sub): d.remove(sub)
		else: cleanup(dir_path.path_join(sub))
	DirAccess.remove_absolute(dir_path)

func make_world() -> Dictionary:
	var w := Store.blank()
	w.title = "Frontier Hub"
	w.zones.harbor = {"name": "Harbor", "style": "industrial"}
	w.zones.ridge = {"name": "Ridge", "style": "desert"}
	w.props.lantern = {"name": "Lantern", "zone": "main", "kind": "lantern", "pos": [2, 2], "color": "#aaaaaa", "text": "Old lamp."}
	w.props.crate = {"name": "Crate", "zone": "harbor", "kind": "crate", "pos": [4, -2], "color": "#886644"}
	w.actors.mara = {"name": "Mara", "zone": "ridge", "pos": [-3, 1], "role": "Scout", "color": "#446688"}
	return w

func wait_entries(t:ConcurrentTransport, count:int, max_frames:int=120) -> bool:
	for _i in max_frames:
		if t.entries.size() >= count: return true
		await process_frame
	return t.entries.size() >= count

func wait_job_status(q, id:int, wanted:Array, max_frames:int=180) -> bool:
	for _i in max_frames:
		var j:Dictionary = q.find(id)
		if j.is_empty(): return "removed" in wanted
		if j.status in wanted: return true
		await process_frame
	return false

func run():
	DirAccess.make_dir_recursive_absolute(folder)
	await test_prefs_and_ai_setup()
	await test_three_out_of_order_and_typing_guard()
	await test_clash_redo_and_two_clash_stop()
	await test_cancel_and_lost_connection()
	await test_rate_limit_and_gguf_and_chatgpt_renew()
	await test_focused_concurrent_and_clash()
	cleanup(folder)
	print("Model jobs · %d checks, %d failures" % [checks, failures])
	quit(int(failures > 0))

func test_prefs_and_ai_setup():
	var prefs := folder.path_join("jobs.cfg")
	check(ModelJobs.load_concurrency(prefs) == 3, "Default concurrency is 3")
	check(ModelJobs.save_concurrency(25, prefs) == "" and ModelJobs.load_concurrency(prefs) == 25, "Accepts any positive concurrency with no artificial cap")
	var path := folder.path_join("setup_world.json")
	Store.export_world(make_world(), path)
	var screen := Studio.new()
	screen.db = Store.new(path)
	root.add_child(screen)
	await process_frame
	screen.jobs.prefs_path = prefs
	screen.jobs.reload_prefs()
	screen._ai_setup()
	await process_frame
	var board = screen.get_node_or_null("LaunchTools")
	check(board != null and board.jobs_spin != null and int(board.jobs_spin.value) == 25 and board.jobs_spin.allow_greater, "AI setup exposes uncapped concurrency SpinBox")
	board.jobs_spin.value = 4
	check(screen.jobs.max_concurrent == 4 and ModelJobs.load_concurrency(prefs) == 4, "Changing AI setup setting updates queue and persists")
	board.close()
	screen.free()
	await process_frame

func test_three_out_of_order_and_typing_guard():
	var path := folder.path_join("three.json")
	var prefs := folder.path_join("three.cfg")
	Store.export_world(make_world(), path)
	var transport := ConcurrentTransport.new()
	var screen := Studio.new()
	screen.db = Store.new(path)
	screen.model._transport = transport
	root.add_child(screen)
	await process_frame
	screen.jobs.prefs_path = prefs
	screen.jobs.set_concurrency(3)
	screen._set_ai("claude", "claude-opus-5-5", "medium", true, false)

	# First verify overseer point #1: a single job finishing while user is typing does NOT steal focus!
	screen._select("props", "lantern")
	screen.input.text = "Rename lantern."
	screen._submit()
	check(await wait_entries(transport, 1), "Single job dispatched")
	screen.input.text = "Typing my next prompt..."
	transport.entries[0].reply = {"ops": [{"op": "patch", "table": "props", "id": "lantern", "value": {"name": "Beacon"}}]}
	transport.entries[0].gate.open()
	var first_id := int(screen.jobs.jobs[0].id)
	check(await wait_job_status(screen.jobs, first_id, ["ready"]), "Single job reaches Ready")
	check(screen.pending.is_empty() and screen.input.text == "Typing my next prompt...", "Single job waits in strip when user is typing instead of hijacking input")
	screen._open_job_review(screen.jobs.find(first_id))
	check(not screen.pending.is_empty() and screen.pending.world.props.lantern.name == "Beacon", "Opening Ready job shows its preview")
	screen._discard()
	screen.input.clear()

	# Now launch 3 jobs at once on 3 different records, finishing in reverse order: 3 -> 1 -> 2!
	transport.entries.clear()
	transport.peak = 0
	transport.responder = func(e):
		var p := str(e.body.get("prompt", ""))
		if "Lantern gold" in p:
			e.chunk = '{"ops":[{"op":"patch","table":"props","id":"lantern","value":{"color":"#ddaa22"}}'
			e.reply = {"ops": [{"op": "patch", "table": "props", "id": "lantern", "value": {"color": "#ddaa22"}}]}
		elif "Crate steel" in p:
			e.chunk = '{"ops":[{"op":"patch","table":"props","id":"crate","value":{"color":"#667788"}}'
			e.reply = {"ops": [{"op": "patch", "table": "props", "id": "crate", "value": {"color": "#667788"}}]}
		elif "Mara captain" in p:
			e.chunk = '{"ops":[{"op":"patch","table":"actors","id":"mara","value":{"role":"Captain"}}'
			e.reply = {"ops": [{"op": "patch", "table": "actors", "id": "mara", "value": {"role": "Captain"}}]}
	screen._select("props", "lantern")
	screen.input.text = "Lantern gold."
	screen._submit()
	screen._select("props", "crate")
	screen.input.text = "Crate steel."
	screen._submit()
	screen._select("actors", "mara")
	screen.input.text = "Mara captain."
	screen._submit()
	check(await wait_entries(transport, 3), "All 3 jobs in flight simultaneously")
	check(transport.peak == 3 and screen.jobs.running_count() == 3, "Peak concurrency reached 3")
	check(screen.jobs_card.visible, "Jobs strip visible with 3 running jobs")

	var id1 := int(screen.jobs.jobs[0].id)
	var id2 := int(screen.jobs.jobs[1].id)
	var id3 := int(screen.jobs.jobs[2].id)
	# Switch Watch between running jobs without losing streams!
	screen.jobs.watch(id1, screen.live_reply)
	check("Lantern" in screen.live_reply.get_parsed_text(), "Watching job 1 shows job 1 live stream")
	screen.jobs.watch(id2, screen.live_reply)
	check("Crate" in screen.live_reply.get_parsed_text(), "Switching Watch to job 2 shows job 2 live stream")

	# Finish Job 3 FIRST!
	transport.entries[2].gate.open()
	check(await wait_job_status(screen.jobs, id3, ["ready"]), "Job 3 finished first")
	check(screen.pending.is_empty() and screen.jobs.running_count() == 2, "Job 3 waits in strip while Jobs 1 and 2 keep running")
	# Review and Apply Job 3 WHILE Jobs 1 and 2 are STILL RUNNING!
	screen._open_job_review(screen.jobs.find(id3))
	check(screen.pending.world.actors.mara.role == "Captain" and not screen.apply_btn.disabled, "Can review and apply Job 3 while Jobs 1 and 2 run")
	screen._accept()
	check(screen.db.world.actors.mara.role == "Captain", "Job 3 committed while Jobs 1 and 2 still active")

	# Finish Job 1 SECOND!
	transport.entries[0].gate.open()
	check(await wait_job_status(screen.jobs, id1, ["ready"]), "Job 1 finished second")
	# Finish Job 2 THIRD!
	transport.entries[1].gate.open()
	check(await wait_job_status(screen.jobs, id2, ["ready"]), "Job 2 finished third")
	check(screen.jobs.ready_count() == 2, "Jobs 1 and 2 both Ready in strip")
	# Apply Job 1 (rebased cleanly onto post-Job-3 world!), then Job 2!
	screen._open_job_review(screen.jobs.find(id1))
	screen._accept()
	screen._open_job_review(screen.jobs.find(id2))
	screen._accept()
	check(screen.db.world.actors.mara.role == "Captain" and screen.db.world.props.lantern.color == "#ddaa22" and screen.db.world.props.crate.color == "#667788",
		"All 3 out-of-order edits preserved with zero overwrites")
	check(screen.jobs.jobs.is_empty() and not screen.jobs_card.visible, "Jobs strip hides when all jobs finished")
	screen.free()
	await process_frame

func test_clash_redo_and_two_clash_stop():
	var path := folder.path_join("clash.json")
	var prefs := folder.path_join("clash.cfg")
	Store.export_world(make_world(), path)
	var transport := ConcurrentTransport.new()
	var screen := Studio.new()
	screen.db = Store.new(path)
	screen.model._transport = transport
	root.add_child(screen)
	await process_frame
	screen.jobs.prefs_path = prefs
	screen.jobs.set_concurrency(3)
	screen._set_ai("claude", "claude-opus-5-5", "medium", true, false)

	# 1) One clash -> auto-redo on current state preserves BOTH edits!
	screen._select("props", "lantern")
	screen.input.text = "Paint lantern amber."
	screen._submit()
	screen.input.text = "Change lantern text to Harbor Light."
	screen._submit()
	check(await wait_entries(transport, 2), "Both lantern jobs in flight")
	var id_a := int(screen.jobs.jobs[0].id)
	var id_b := int(screen.jobs.jobs[1].id)
	transport.entries[0].reply = {"ops": [{"op": "patch", "table": "props", "id": "lantern", "value": {"color": "#ffaa00"}}]}
	transport.entries[1].reply = {"ops": [{"op": "patch", "table": "props", "id": "lantern", "value": {"text": "Harbor Light."}}]}
	transport.entries[0].gate.open()
	check(await wait_job_status(screen.jobs, id_a, ["ready"]), "Job A ready")
	screen._open_job_review(screen.jobs.find(id_a))
	screen._accept()
	check(screen.db.world.props.lantern.color == "#ffaa00", "Job A applied amber lantern")
	# Now Job B finishes on stale base -> O(k) clash check detects props.lantern changed and re-queues Job B!
	transport.entries[1].gate.open()
	check(await wait_entries(transport, 3), "Clash sent Job B back to model to redo on current state")
	var redo_prompt := str(transport.entries[2].body.get("prompt", ""))
	check("Clash notice" in redo_prompt and "props.lantern" in redo_prompt and "#ffaa00" in redo_prompt, "Redo prompt names clash, current saved state, and prior proposal")
	transport.entries[2].reply = {"ops": [{"op": "patch", "table": "props", "id": "lantern", "value": {"text": "Harbor Light."}}]}
	transport.entries[2].gate.open()
	check(await wait_job_status(screen.jobs, id_b, ["ready"]), "Redone Job B ready")
	screen._open_job_review(screen.jobs.find(id_b))
	check("Redone on current state" in screen.info.get_parsed_text(), "Review notes explain clash redo")
	screen._accept()
	check(screen.db.world.props.lantern.color == "#ffaa00" and screen.db.world.props.lantern.text == "Harbor Light.", "Both Job A color and Job B text preserved after clash redo")

	# 2) Two clashes in a row -> stops redoing and becomes Ready with BOTH versions named!
	transport.entries.clear()
	screen.input.text = "Set lantern color crimson."
	screen._submit()
	screen.input.text = "Set lantern color cobalt."
	screen._submit()
	check(await wait_entries(transport, 2), "Two competing color jobs in flight")
	var id_1 := int(screen.jobs.jobs[0].id)
	var id_2 := int(screen.jobs.jobs[1].id)
	transport.entries[0].reply = {"ops": [{"op": "patch", "table": "props", "id": "lantern", "value": {"color": "#cc2233"}}]}
	transport.entries[1].reply = {"ops": [{"op": "patch", "table": "props", "id": "lantern", "value": {"color": "#2244cc"}}]}
	transport.entries[0].gate.open()
	check(await wait_job_status(screen.jobs, id_1, ["ready"]), "First color job ready")
	screen._open_job_review(screen.jobs.find(id_1))
	screen._accept()
	# Release Job 2 -> clash #1 triggers redo #1 (transport.entries[2]).
	transport.entries[1].gate.open()
	check(await wait_entries(transport, 3), "Clash #1 triggers redo #1")
	# While redo #1 runs, commit ANOTHER change to props.lantern!
	var edited:Dictionary = screen.db.world.duplicate(true)
	edited.props.lantern.color = "#22aa55"
	check(screen.db.commit(edited, screen.db.revision) == "", "Committed second competing change during redo #1")
	# Release redo #1 -> clash #2 in a row MUST STOP redoing and become Ready with both versions named!
	transport.entries[2].reply = {"ops": [{"op": "patch", "table": "props", "id": "lantern", "value": {"color": "#2244cc"}}]}
	transport.entries[2].gate.open()
	check(await wait_job_status(screen.jobs, id_2, ["ready"]), "Clash #2 stops redoing and becomes Ready")
	for _i in 6: await process_frame
	check(transport.entries.size() == 3, "Never fires a 3rd request after two consecutive clashes")
	var stopped_job := screen.jobs.find(id_2)
	var joined := "\n".join(stopped_job.clash_versions)
	check("Saved now:" in joined and "#22aa55" in joined and "This job proposed:" in joined and "#2244cc" in joined, "Second clash names both saved and proposed versions for the person")
	screen._open_job_review(stopped_job)
	check("Saved now:" in screen.info.get_parsed_text() and "This job proposed:" in screen.info.get_parsed_text(), "Review displays both versions clearly")
	screen._discard()
	screen.free()
	await process_frame

func test_cancel_and_lost_connection():
	var path := folder.path_join("cancel_drop.json")
	var prefs := folder.path_join("cancel_drop.cfg")
	Store.export_world(make_world(), path)
	var transport := ConcurrentTransport.new()
	var screen := Studio.new()
	screen.db = Store.new(path)
	screen.model._transport = transport
	root.add_child(screen)
	await process_frame
	screen.jobs.prefs_path = prefs
	screen.jobs.set_concurrency(3)
	screen._set_ai("claude", "claude-opus-5-5", "medium", true, false)

	screen._select("props", "lantern")
	screen.input.text = "Keep job 1."
	screen._submit()
	screen._select("props", "crate")
	screen.input.text = "Cancel job 2."
	screen._submit()
	screen._select("actors", "mara")
	screen.input.text = "Drop job 3."
	screen._submit()
	check(await wait_entries(transport, 3), "3 jobs running for cancel + drop test")
	var id1 := int(screen.jobs.jobs[0].id)
	var id2 := int(screen.jobs.jobs[1].id)
	var id3 := int(screen.jobs.jobs[2].id)

	# Cancel ONLY Job 2!
	screen._stop_job(id2)
	check(await wait_job_status(screen.jobs, id2, ["removed"]), "Cancelled Job 2 removed cleanly")
	check(not transport.entries[0].handle.cancelled and transport.entries[1].handle.cancelled and not transport.entries[2].handle.cancelled, "Only Job 2 handle cancelled")

	# Fail Job 3 with terminal connection/provider error!
	transport.entries[2].error = "Provider auth lost."
	transport.entries[2].status = 401
	transport.entries[2].retryable = false
	transport.entries[2].gate.open()
	check(await wait_job_status(screen.jobs, id3, ["failed"]), "Lost Job 3 marked failed in strip")

	# Complete Job 1 cleanly!
	transport.entries[0].reply = {"ops": [{"op": "patch", "table": "props", "id": "lantern", "value": {"color": "#3399aa"}}]}
	transport.entries[0].gate.open()
	check(await wait_job_status(screen.jobs, id1, ["ready"]), "Job 1 finished cleanly despite sibling cancel & failure")

	# Retry failed Job 3!
	screen._retry_job(id3)
	check(await wait_entries(transport, 4), "Retried Job 3 dispatched")
	transport.entries[3].reply = {"ops": [{"op": "patch", "table": "actors", "id": "mara", "value": {"role": "Navigator"}}]}
	transport.entries[3].gate.open()
	check(await wait_job_status(screen.jobs, id3, ["ready"]), "Retried Job 3 succeeded")
	screen._open_job_review(screen.jobs.find(id1))
	screen._accept()
	screen._open_job_review(screen.jobs.find(id3))
	screen._accept()
	check(screen.db.world.props.lantern.color == "#3399aa" and screen.db.world.actors.mara.role == "Navigator", "Surviving and retried jobs both applied")
	screen.free()
	await process_frame

func test_rate_limit_and_gguf_and_chatgpt_renew():
	var path := folder.path_join("providers.json")
	var prefs := folder.path_join("providers.cfg")
	Store.export_world(make_world(), path)
	var transport := ConcurrentTransport.new()
	var screen := Studio.new()
	screen.db = Store.new(path)
	screen.model._transport = transport
	screen.model.plan_account._transport = transport
	var fake_now := [1000]
	screen.model.clock = func(): return fake_now[0]
	screen.model.advance_wait = func(ms): fake_now[0] += ms
	root.add_child(screen)
	await process_frame
	screen.jobs.prefs_path = prefs
	screen.jobs.set_concurrency(3)
	screen._set_ai("claude", "claude-opus-5-5", "medium", true, false)

	# 1) Provider transient rate limit lowers active_limit calmly instead of failing jobs!
	screen._select("props", "lantern")
	screen.input.text = "Rate limited edit."
	screen._submit()
	check(await wait_entries(transport, 1), "Rate-limit test job started")
	transport.entries[0].error = "Rate limited"
	transport.entries[0].status = 502
	transport.entries[0].retryable = true
	transport.entries[0].rate_limited = true
	transport.entries[0].gate.open()
	check(await wait_entries(transport, 2), "Rate-limited job retried automatically")
	check(screen.jobs.active_limit == 2 and "lowered to 2" in screen.jobs.rate_limit_note, "Transient rate limit lowered concurrency from 3 to 2 with calm notice")
	transport.entries[1].reply = {"ops": [{"op": "patch", "table": "props", "id": "lantern", "value": {"color": "#778899"}}]}
	transport.entries[1].gate.open()
	for _i in 60:
		if not screen.pending.is_empty(): break
		await process_frame
	check(not screen.pending.is_empty() and screen.pending.world.props.lantern.color == "#778899", "Rate-limited job succeeded after backoff without failing")
	check(screen.jobs.active_limit == 2, "Rate-limited job completion does not immediately bump active_limit back up")
	screen._discard()

	# A clean job finishing without a rate limit raises active_limit back up by 1 and clears notice!
	screen._select("props", "crate")
	screen.input.text = "Clean edit after limit."
	screen._submit()
	check(await wait_entries(transport, 3), "Clean recovery job started")
	transport.entries[2].reply = {"ops": [{"op": "patch", "table": "props", "id": "crate", "value": {"color": "#667788"}}]}
	transport.entries[2].gate.open()
	for _i in 60:
		if not screen.pending.is_empty(): break
		await process_frame
	check(screen.jobs.active_limit == 3 and screen.jobs.rate_limit_note.is_empty(), "Clean job completion recovers active_limit 2 -> 3 and clears strip note")
	screen._discard()

	# 2) Local GGUF caps active in-flight calls to 1 and queues extras cleanly!
	screen.jobs.set_concurrency(3)
	screen._set_ai("gguf", "local.gguf")
	transport.entries.clear()
	transport.peak = 0
	screen._select("props", "lantern")
	screen.input.text = "GGUF 1."
	screen._submit()
	screen._select("props", "crate")
	screen.input.text = "GGUF 2."
	screen._submit()
	check(await wait_entries(transport, 1), "GGUF job 1 started")
	for _i in 5: await process_frame
	check(transport.entries.size() == 1 and transport.peak == 1 and screen.jobs.jobs[1].status == "queued", "GGUF caps active calls to 1 and queues job 2")
	var gid1 := int(screen.jobs.jobs[0].id)
	var gid2 := int(screen.jobs.jobs[1].id)
	transport.entries[0].reply = {"ops": [{"op": "patch", "table": "props", "id": "lantern", "value": {"color": "#112233"}}]}
	transport.entries[0].gate.open()
	check(await wait_entries(transport, 2), "GGUF job 2 starts once job 1 finishes")
	transport.entries[1].reply = {"ops": [{"op": "patch", "table": "props", "id": "crate", "value": {"color": "#445566"}}]}
	transport.entries[1].gate.open()
	check(await wait_job_status(screen.jobs, gid2, ["ready"]), "GGUF job 2 completes")
	screen._discard_job(gid1)
	screen._discard_job(gid2)

	# 3) ChatGPT concurrent requests serialize OAuth _renew() so refresh_token only fires once!
	var plan = screen.model.plan_account
	plan.identity = "test"
	plan._client = "test"
	plan._access = "old-access"
	plan._refresh = "rot-refresh"
	plan._scope = P.SCOPES
	plan._until = 0
	plan.selected = "gpt-6.3-astra"
	plan.catalog = [{"slug": "gpt-6.3-astra"}]
	plan.enabled = true
	screen._set_ai("chatgpt", "gpt-6.3-astra", "medium", true, false)
	transport.entries.clear()
	transport.peak = 0
	transport.token_calls = 0
	screen._select("props", "lantern")
	screen.input.text = "GPT job 1."
	screen._submit()
	screen._select("props", "crate")
	screen.input.text = "GPT job 2."
	screen._submit()
	check(await wait_entries(transport, 2), "Both ChatGPT jobs reached /responses concurrently")
	check(transport.token_calls == 1 and transport.peak == 2, "OAuth token refreshed once while 2 ChatGPT requests ran concurrently")
	for e in transport.entries:
		e.reply = {"ops": [{"op": "patch", "table": "props", "id": "lantern" if "GPT job 1" in str(e.body) else "crate", "value": {"color": "#abcdef"}}]}
		e.gate.open()
	for _i in 60:
		if not screen.jobs.has_active(): break
		await process_frame
	check(screen.jobs.ready_count() == 2, "Both concurrent ChatGPT jobs finished Ready")
	plan.enabled = false
	screen.free()
	await process_frame

func test_focused_concurrent_and_clash():
	var path := folder.path_join("focused_jobs.json")
	var prefs := folder.path_join("focused_jobs.cfg")
	var w := make_world()
	w.partition = {"size": 16, "cache": 4, "page_kib": 64, "prefetch": 0}
	Store.export_world(w, path)
	var transport := ConcurrentTransport.new()
	var screen := Studio.new()
	screen.db = Store.new(path)
	screen.model._transport = transport
	root.add_child(screen)
	await process_frame
	screen.jobs.prefs_path = prefs
	screen.jobs.set_concurrency(3)
	screen._set_ai("claude", "claude-opus-5-5", "medium", true, false)
	screen._file_command(33)
	await process_frame
	var f = screen.focused
	if not check(f != null, "Entered focused editor for concurrent test"):
		screen.free()
		return
	f.jobs.prefs_path = prefs
	f.jobs.set_concurrency(3)
	# Two concurrent focused edits on different records (props.lantern + actors.mara) finishing out of order!
	f._choose("props.lantern")
	f.input.text = "Paint lantern gold."
	f._submit()
	f._choose("actors.mara")
	f.input.text = "Make Mara the Watch."
	f._submit()
	check(await wait_entries(transport, 2), "Both focused jobs in flight")
	# Verify Focused Editor prompt permissions match single-record scope without listing project settings/zones.
	var focused_prompt := str(transport.entries[0].body.get("prompt", ""))
	check("Permissions: Change only props/lantern, or create one new prop, actor or enemy." in focused_prompt and "project settings, zones records" not in focused_prompt, "Focused editor permissions match single-record scope")
	# While focused jobs run, Play and + Object stay unlocked; only menu and AI setup lock.
	check(not f.play_btn.disabled and not f.add_btn.disabled and f.menu.disabled and f.ai_btn.disabled, "Focused editor keeps Play and Add unlocked while jobs run")
	var fid1 := int(f.jobs.jobs[0].id)
	var fid2 := int(f.jobs.jobs[1].id)
	# Finish actor Mara FIRST and Apply!
	transport.entries[1].reply = {"ops": [{"op": "patch", "table": "actors", "id": "mara", "value": {"role": "Watch"}}]}
	transport.entries[1].gate.open()
	check(await wait_job_status(f.jobs, fid2, ["ready"]), "Focused actor job finished first")
	# Switching to Full editor while a Ready job waits is refused instead of silently dropping the job!
	f._file(0)
	check(screen.focused == f and f.jobs.ready_count() == 1 and "Review or discard waiting jobs" in f.error, "Focused editor refuses Full editor switch while Ready jobs wait")
	f._open_job_review(f.jobs.find(fid2))
	await f._accept()
	# Now finish lantern SECOND while typing keeps Review closed -> rebases cleanly on new lens.revision without clash!
	f.input.text = "Still typing..."
	transport.entries[0].reply = {"ops": [{"op": "patch", "table": "props", "id": "lantern", "value": {"color": "#eecc33"}}]}
	transport.entries[0].gate.open()
	check(await wait_job_status(f.jobs, fid1, ["ready"]), "Focused prop job finished second")
	# Switching to Full editor when ONLY a Ready job waits (menu unlocked, Review not open!) is refused instead of silently dropping it!
	check(not f.menu.disabled and f.session.pending.is_empty(), "Focused menu unlocks once no jobs are running")
	f._file(0)
	check(screen.focused == f and f.jobs.ready_count() == 1 and "Review or discard waiting jobs" in f.error, "Focused editor refuses Full editor switch while Ready-only job waits")
	f.input.text = ""
	f._open_job_review(f.jobs.find(fid1))
	await f._accept()
	var reloaded:Dictionary = Parts.read(path).world
	check(reloaded.actors.mara.role == "Watch" and reloaded.props.lantern.color == "#eecc33", "Both out-of-order focused edits saved without overwriting")

	# Two concurrent focused edits on the SAME record -> O(1) clash redo!
	transport.entries.clear()
	f._choose("props.lantern")
	f.input.text = "Paint lantern teal."
	f._submit()
	f.input.text = "Describe lantern as updated lamp."
	f._submit()
	check(await wait_entries(transport, 2), "Two focused jobs on props.lantern in flight")
	check(not f.undo.disabled, "Focused editor keeps Undo unlocked while jobs run")
	var cid1 := int(f.jobs.jobs[0].id)
	var cid2 := int(f.jobs.jobs[1].id)
	transport.entries[0].reply = {"ops": [{"op": "patch", "table": "props", "id": "lantern", "value": {"color": "#22aa88"}}]}
	transport.entries[1].reply = {"ops": [{"op": "patch", "table": "props", "id": "lantern", "value": {"text": "Updated lamp."}}]}
	transport.entries[0].gate.open()
	check(await wait_job_status(f.jobs, cid1, ["ready"]), "Focused clash A ready")
	f._open_job_review(f.jobs.find(cid1))
	await f._accept()
	transport.entries[1].gate.open()
	check(await wait_entries(transport, 3), "Focused clash B sent back to redo on fresh lens")
	check("Clash notice" in str(transport.entries[2].body.get("prompt", "")) and "#22aa88" in str(transport.entries[2].body.get("prompt", "")), "Focused clash redo includes fresh lantern color")
	transport.entries[2].reply = {"ops": [{"op": "patch", "table": "props", "id": "lantern", "value": {"text": "Updated lamp."}}]}
	transport.entries[2].gate.open()
	check(await wait_job_status(f.jobs, cid2, ["ready"]), "Focused redone job B ready")
	f._open_job_review(f.jobs.find(cid2))
	await f._accept()
	reloaded = Parts.read(path).world
	check(reloaded.props.lantern.color == "#22aa88" and reloaded.props.lantern.text == "Updated lamp.", "Focused clash redo kept both changes")
	screen.free()
	await process_frame

	# Studio: hand edits, Add, Play, and Undo stay unlocked during running jobs; hand edit & Undo recheck Ready clashes; project switch blocked while Ready jobs wait!
	var spath := folder.path_join("unlock_guard.json")
	var other := folder.path_join("other_world.json")
	Store.export_world(make_world(), spath)
	var other_w := make_world()
	other_w.title = "Other World"
	Store.export_world(other_w, other)
	var st := ConcurrentTransport.new()
	var s := Studio.new()
	s.db = Store.new(spath)
	s.model._transport = st
	root.add_child(s)
	await process_frame
	s.jobs.prefs_path = folder.path_join("unlock_guard.cfg")
	s.jobs.set_concurrency(3)
	s._set_ai("claude", "claude-opus-5-5", "medium", true, false)
	s._select("props", "lantern")
	s.input.text = "Paint lantern silver."
	s._submit()
	s._select("props", "crate")
	s.input.text = "Paint crate green."
	s._submit()
	check(await wait_entries(st, 2), "Two Studio jobs running for unlock/guard test")
	check(s.stage.editing_enabled and not s.play_btn.disabled and s.file_menu.disabled and s.ai_button.disabled, "Studio unlocks hand edits and Play while locking only Project menu and AI setup")
	# Hand edit on props.lantern while Job 1 is Ready triggers clash redo!
	var sid1 := int(s.jobs.jobs[0].id)
	var sid2 := int(s.jobs.jobs[1].id)
	st.entries[0].reply = {"ops": [{"op": "patch", "table": "props", "id": "lantern", "value": {"color": "#cccccc"}}]}
	st.entries[0].gate.open()
	check(await wait_job_status(s.jobs, sid1, ["ready"]), "Studio Job 1 Ready while Job 2 runs")
	# Opening another project while a Ready job waits is refused!
	st.entries[1].reply = {"ops": [{"op": "patch", "table": "props", "id": "crate", "value": {"color": "#228844"}}]}
	st.entries[1].gate.open()
	check(await wait_job_status(s.jobs, sid2, ["ready"]), "Studio Job 2 Ready")
	s._load_file(other)
	check(s.pending.is_empty() and s.db.world.title == "Frontier Hub" and "Review or discard waiting jobs" in s.info.get_parsed_text(), "Studio refuses opening another project while Ready jobs wait")
	# Hand edit on props.lantern triggers clash redo on Ready Job 1!
	s._select("props", "lantern")
	s._transform_object("props", "lantern", {"color": "#994422"})
	check(s.db.world.props.lantern.color == "#994422", "Hand edit commits while Ready jobs wait")
	check(await wait_entries(st, 3), "Hand edit on props.lantern triggered clash redo on waiting Ready job")
	st.entries[2].reply = {"ops": [{"op": "patch", "table": "props", "id": "lantern", "value": {"text": "Silver finish"}}]}
	st.entries[2].gate.open()
	check(await wait_job_status(s.jobs, sid1, ["ready"]), "Job 1 finished after hand-edit clash redo")
	# Undo triggers clash redo (2nd clash -> Ready with both versions named)!
	check(not s.history_buttons[0].disabled, "Undo enabled with history")
	s._history(true)
	check(s.db.world.props.lantern.color == "#aaaaaa" and not s.jobs.find(sid1).clash_versions.is_empty(), "Undo rechecked Ready job and surfaced 2nd clash with both versions")
	s.free()
	await process_frame
