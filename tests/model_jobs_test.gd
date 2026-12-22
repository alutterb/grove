extends SceneTree
## Tests Stage 2 part 2 (row 5): concurrent model jobs, out-of-order completion,
## fast O(k) clash detection & redo, 2-clash stop with both versions named,
## per-job cancel & lost connection, rate-limit waits, GGUF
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
	var entries := []   # [{id, url, body, handle, reader, gate, reply, error, status, chunk}]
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
			"retryable": false, "chunk": ""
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
	await test_cancel_isolated_by_transport()
	await test_renewal_survives_exclusive_cancel()
	await test_review_keeps_other_work()
	await test_live_preview_leaves_stage()
	await test_focused_review_create_and_preview()
	await test_focused_pictures_ignore_browsing()
	await test_strip_clicks_survive_updates()
	await test_review_shows_while_jobs_run()
	await test_focused_refusal_returns()
	await test_sole_failure_keeps_prompt()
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

	# 1) A transient rate limit makes only that job wait; its sibling and the chosen concurrency are untouched.
	screen.model.advance_wait = Callable()
	screen._select("props", "lantern")
	screen.input.text = "Rate limited edit."
	screen._submit()
	screen._select("props", "crate")
	screen.input.text = "Sibling edit."
	screen._submit()
	check(await wait_entries(transport, 2), "Rate-limit test jobs started")
	var limited := int(screen.jobs.jobs[0].id)
	var sibling := int(screen.jobs.jobs[1].id)
	transport.entries[0].error = "Rate limited"
	transport.entries[0].status = 502
	transport.entries[0].retryable = true
	transport.entries[0].gate.open()
	for _i in 60:
		if "Next try" in str(screen.jobs.find(limited).detail): break
		await process_frame
	check(screen.jobs.find(limited).status == "running" and strip_text(screen).contains("Rate limited. Next try in"), "Rate-limited job shows its wait reason on its own Jobs line")
	transport.entries[1].reply = {"ops": [{"op": "patch", "table": "props", "id": "crate", "value": {"color": "#667788"}}]}
	transport.entries[1].gate.open()
	check(await wait_job_status(screen.jobs, sibling, ["ready"]), "Sibling job finishes while the rate-limited job waits")
	check(transport.entries.size() == 2 and screen.jobs.effective_limit() == 3, "Rate limit leaves the chosen concurrency alone")
	fake_now[0] += 60000
	check(await wait_entries(transport, 3), "Rate-limited job retried by itself")
	transport.entries[2].reply = {"ops": [{"op": "patch", "table": "props", "id": "lantern", "value": {"color": "#778899"}}]}
	transport.entries[2].gate.open()
	check(await wait_job_status(screen.jobs, limited, ["ready"]), "Rate-limited job succeeded after its wait")
	screen._discard_job(limited)
	screen._discard_job(sibling)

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

func strip_text(host) -> String:
	var out := PackedStringArray()
	for node in host.jobs_box.find_children("*", "Label", true, false): out.append(node.text)
	return "\n".join(out)

func open_screen(tag:String, w:Dictionary, pictures:=false) -> Array:
	var path := folder.path_join(tag + ".json")
	Store.export_world(w, path)
	var transport := ConcurrentTransport.new()
	var screen := Studio.new()
	screen.db = Store.new(path)
	screen.model._transport = transport
	root.add_child(screen)
	await process_frame
	screen.jobs.prefs_path = folder.path_join(tag + ".cfg")
	screen.jobs.set_concurrency(3)
	screen._set_ai("claude", "claude-opus-5-5", "medium", true, pictures)
	screen.model.visual_review = pictures
	if pictures:
		screen.model.eyes_capture = func(_w:Dictionary, shots:Array) -> Dictionary:
			return {"images": shots.map(func(s): return {"mime_type": "image/jpeg", "data": "AQIDBA==", "width": s.width, "height": s.height}), "errors": []}
	return [screen, transport]

func submit(host, text:String) -> int:
	host.input.text = text
	host._submit()
	return int(host.jobs.jobs[-1].id)

func answer(entry:Dictionary, table:String, id:String, value:Dictionary, op:="patch"):
	entry.reply = {"ops": [{"op": op, "table": table, "id": id, "value": value}]}
	entry.gate.open()

class Lines extends RefCounted:
	var seen := []
	func line(value:String): seen.append(value)

# The real transport against a loopback server: cancelling the exclusive request
# must leave a running job, and every later job, connected.
func test_cancel_isolated_by_transport():
	var server := TCPServer.new()
	server.listen(0, "127.0.0.1")
	var url := "http://127.0.0.1:%d/plan" % server.get_local_port()
	var http = preload("res://addons/grove/model_http.gd").new()
	var node := Node.new()
	root.add_child(node)
	var replies := {}
	var start := func(name:String, handle:Dictionary, stream:bool):
		http._next_handle = handle
		replies[name] = await http.request(node, url, PackedStringArray(), "{}", 10, -1, Lines.new() if stream else null)
	var peers := []
	var accept := func(count:int):
		for _i in 300:
			if server.is_connection_available(): peers.append(server.take_connection())
			if peers.size() >= count: break
			await process_frame
		for _i in 5: await process_frame
	var respond := func():
		for peer in peers:
			peer.poll()
			if peer.get_status() == StreamPeerTCP.STATUS_CONNECTED:
				peer.put_data("HTTP/1.1 200 OK\r\nContent-Length: 3\r\nConnection: close\r\n\r\n{}\n".to_utf8_buffer())
	for stream in [true, false]:
		replies.clear()
		peers.clear()
		var job:Dictionary = ModelJobs.make_call()
		start.call("job", job.http_handle, stream)
		start.call("exclusive", {}, stream)
		await accept.call(2)
		check(peers.size() == 2 and replies.is_empty(), "Exclusive request and job both connected")
		http.cancel_request()
		for _i in 5: await process_frame
		check(replies.has("exclusive") and replies.exclusive[0] == HTTPRequest.RESULT_CONNECTION_ERROR, "Cancel ends the exclusive request")
		check(not replies.has("job") and not job.http_handle.cancelled, "Cancel leaves the running job connected")
		start.call("later", ModelJobs.make_call().http_handle, stream)
		await accept.call(3)
		respond.call()
		for _i in 300:
			if replies.size() == 3: break
			await process_frame
		for name in ["job", "later"]:
			check(replies.has(name) and replies[name][0] == HTTPRequest.RESULT_SUCCESS and replies[name][1] == 200, "The %s request completes after an exclusive cancel" % name)
	server.stop()
	node.free()

func test_renewal_survives_exclusive_cancel():
	var opened:Array = await open_screen("renewal", make_world())
	var screen = opened[0]
	var transport:ConcurrentTransport = opened[1]
	var plan = screen.model.plan_account
	plan._transport = transport
	plan.identity = "test"
	plan._client = "test"
	plan._access = "old-access"
	plan._refresh = "rot-refresh"
	plan._scope = P.SCOPES
	plan._until = 0
	plan.selected = "gpt-6.3-astra"
	plan.catalog = [{"slug": "gpt-6.3-astra"}]
	plan.enabled = true
	screen.model.cancelled = false
	var exclusive := []
	var ask := func(): exclusive.append(await plan.ask(screen.model, "system", "exclusive"))
	ask.call()
	screen._select("props", "lantern")
	var id := submit(screen, "Paint lantern jade.")
	screen.model.cancel_request()
	check(await wait_entries(transport, 1), "Job reaches ChatGPT after the exclusive request is cancelled during renewal")
	for _i in 5: await process_frame
	check(transport.token_calls == 1 and transport.entries.size() == 1 and exclusive.size() == 1 and exclusive[0].has("error"), "Cancelled exclusive request never sends its prompt")
	answer(transport.entries[0], "props", "lantern", {"color": "#00aa77"})
	check(not screen.jobs.find(id).is_empty() and await wait_job_status(screen.jobs, id, ["ready"]), "Job finishes after the shared renewal")
	plan.enabled = false
	screen.free()
	await process_frame

func test_review_keeps_other_work():
	var opened:Array = await open_screen("revision", make_world())
	var screen = opened[0]
	var transport:ConcurrentTransport = opened[1]
	screen._select("props", "lantern")
	var a := submit(screen, "Paint lantern red.")
	screen._select("props", "crate")
	var b := submit(screen, "Paint crate blue.")
	check(await wait_entries(transport, 2), "Jobs A and B in flight")
	answer(transport.entries[0], "props", "lantern", {"color": "#cc0000"})
	answer(transport.entries[1], "props", "crate", {"color": "#0000cc"})
	check(await wait_job_status(screen.jobs, a, ["ready"]) and await wait_job_status(screen.jobs, b, ["ready"]), "Jobs A and B Ready")
	screen._open_job_review(screen.jobs.find(a))
	screen._model_preview(screen.pending.model_request.merged({"note": "Darker."}, true))
	var a2 := int(screen.jobs.jobs[-1].id)
	check(a2 != b and await wait_entries(transport, 3), "Revision A2 in flight")
	check(screen.jobs.find(a2).target == {"table": "props", "id": "lantern"}, "Revision keeps the record its source job edited")
	check(screen.apply_btn.disabled and screen.dismiss_btn.disabled, "A stays locked while its own revision runs")
	screen._open_job_review(screen.jobs.find(b))
	check(not screen.apply_btn.disabled and not screen.dismiss_btn.disabled, "B can be applied or discarded while A's revision runs")
	answer(transport.entries[2], "props", "lantern", {"color": "#880000"})
	check(await wait_job_status(screen.jobs, a2, ["ready"]), "A2 waits while B is under review")
	screen._open_job_review(screen.jobs.find(a2))
	check(screen.pending.world.props.lantern.color == "#880000" and screen.jobs.find(a).is_empty(), "Opening A2 replaces the A it revised")
	check(screen.jobs.find(b).get("status", "") == "ready", "Opening A2 keeps unapplied job B")
	screen._accept()
	screen._propose({"ops": [{"op": "patch", "table": "actors", "id": "mara", "value": {"role": "Pilot"}}]})
	var open_preview = screen.pending
	screen._open_job_review(screen.jobs.find(b))
	check(is_same(screen.pending, open_preview) and screen.jobs.find(b).status == "ready", "Review keeps a preview that no job owns")
	screen._accept()
	screen._open_job_review(screen.jobs.find(b))
	screen._accept()
	check(screen.db.world.props.lantern.color == "#880000" and screen.db.world.props.crate.color == "#0000cc" and screen.db.world.actors.mara.role == "Pilot", "All three results applied")
	screen.free()
	await process_frame

func test_live_preview_leaves_stage():
	var opened:Array = await open_screen("stage", make_world(), true)
	var screen = opened[0]
	var transport:ConcurrentTransport = opened[1]
	for ending in ["ready", "failed", "stopped"]:
		transport.entries.clear()
		screen._select("props", "lantern")
		var id := submit(screen, "Paint lantern %s." % ending)
		screen.input.text = "Next prompt"
		check(await wait_entries(transport, 1), "Picture job in flight")
		answer(transport.entries[0], "props", "lantern", {"color": "#ff00ff"})
		check(await wait_entries(transport, 2), "Preview pictures sent")
		check(screen.stage.preview_world.props.lantern.color == "#ff00ff", "Watched job shows its draft on the stage")
		if ending == "stopped": screen._stop_job(id)
		elif ending == "failed":
			var saved := FileAccess.get_file_as_string(screen.db.path)
			var f := FileAccess.open(screen.db.path, FileAccess.WRITE)
			f.store_string(saved + "\n")
			f.close()
			transport.entries[1].gate.open()
			await wait_job_status(screen.jobs, id, ["failed", "removed"])
			f = FileAccess.open(screen.db.path, FileAccess.WRITE)
			f.store_string(saved)
			f.close()
		else: transport.entries[1].gate.open()
		check(await wait_job_status(screen.jobs, id, ["ready", "failed", "removed"]), "Picture job ends (%s)" % ending)
		check(screen.pending.is_empty() and is_same(screen.stage.preview_world, screen.db.world), "Stage returns to the saved world (%s)" % ending)
		if not screen.jobs.find(id).is_empty(): screen._discard_job(id)
	screen._transform_object("props", "lantern", {"color": "#121212"})
	check(screen.db.world.props.lantern.color == "#121212", "Hand edits work after the job ends")
	transport.entries.clear()
	var id := submit(screen, "Paint lantern while I browse.")
	check(await wait_entries(transport, 1), "Browsing job in flight")
	screen._select("props", "crate")
	answer(transport.entries[0], "props", "lantern", {"color": "#00ffff"})
	check(await wait_entries(transport, 2), "Browsing job sent pictures")
	check(screen.stage.zone == "harbor" and is_same(screen.stage.preview_world, screen.db.world), "Job preview does not pull the person away from another object")
	transport.entries[1].gate.open()
	for _i in 60:
		if not screen.jobs.has_active(): break
		await process_frame
	check(not screen.jobs.find(id).is_empty(), "Browsing job result kept")
	screen.free()
	await process_frame

func test_focused_review_create_and_preview():
	var w := make_world()
	w.partition = {"size": 16, "cache": 4, "page_kib": 64, "prefetch": 0}
	var opened:Array = await open_screen("focus_review", w)
	var screen = opened[0]
	var transport:ConcurrentTransport = opened[1]
	screen._file_command(33)
	await process_frame
	var f = screen.focused
	if not check(f != null, "Entered focused editor for review test"):
		screen.free()
		return
	f.jobs.set_concurrency(3)

	# Creating a record never clashes with an edit applied elsewhere.
	f._choose("props.lantern")
	var made := submit(f, "Add a stool beside it.")
	f._choose("actors.mara")
	var other := submit(f, "Make Mara a pilot.")
	check(await wait_entries(transport, 2), "Focused create and edit in flight")
	answer(transport.entries[1], "actors", "mara", {"role": "Pilot"})
	check(await wait_job_status(f.jobs, other, ["ready"]), "Focused edit Ready first")
	f._open_job_review(f.jobs.find(other))
	await f._accept()
	f.input.text = "Typing"
	answer(transport.entries[0], "props", "stool", {"name": "Stool", "zone": "main", "kind": "box", "pos": [3, 3]}, "put")
	check(await wait_job_status(f.jobs, made, ["ready"]), "Focused create Ready")
	check(transport.entries.size() == 2 and f.jobs.find(made).clash_redos == 0, "Creating a record is not reported as a clash")

	# A box added by hand has no job, so Review must not replace it.
	f._create()
	var box = f.session.pending
	f._open_job_review(f.jobs.find(made))
	check(not box.is_empty() and is_same(f.session.pending, box) and f.jobs.find(made).status == "ready", "Focused Review keeps a + Object preview")
	f._discard()
	f._open_job_review(f.jobs.find(made))
	await f._accept()
	check(f.lens.world.props.has("stool"), "Focused create applied")

	# Opening a revision keeps an unrelated Ready job.
	transport.entries.clear()
	f._choose("props.lantern")
	var a := submit(f, "Paint lantern red.")
	f._choose("props.crate")
	var b := submit(f, "Paint crate blue.")
	check(await wait_entries(transport, 2), "Focused A and B in flight")
	answer(transport.entries[0], "props", "lantern", {"color": "#cc0000"})
	answer(transport.entries[1], "props", "crate", {"color": "#0000cc"})
	check(await wait_job_status(f.jobs, a, ["ready"]) and await wait_job_status(f.jobs, b, ["ready"]), "Focused A and B Ready")
	f._open_job_review(f.jobs.find(a))
	var request:Dictionary = f.session.pending.model_request.merged({"note": "Darker."}, true)
	f._run(request.text, 1, request)
	var a2 := int(f.jobs.jobs[-1].id)
	check(a2 != b and await wait_entries(transport, 3), "Focused revision in flight")
	f._open_job_review(f.jobs.find(b))
	answer(transport.entries[2], "props", "lantern", {"color": "#880000"})
	check(await wait_job_status(f.jobs, a2, ["ready"]), "Focused revision waits")
	f._open_job_review(f.jobs.find(a2))
	check(f.jobs.find(a).is_empty() and f.jobs.find(b).get("status", "") == "ready", "Focused revision replaces only the job it revised")

	# Discard stops only the revision of the preview on screen.
	request = f.session.pending.model_request.merged({"note": "Darker still."}, true)
	f._run(request.text, 1, request)
	var a3 := int(f.jobs.jobs[-1].id)
	check(await wait_entries(transport, 4) and f.commit.disabled, "Focused preview locks while its own revision runs")
	f._open_job_review(f.jobs.find(b))
	check(not f.commit.disabled, "Focused B can be applied while another revision runs")
	f._discard_job(b)
	check(f.session.pending.is_empty() and f.jobs.find(b).is_empty(), "Discard removes the preview on screen")
	check(f.jobs.find(a3).get("status", "") == "running" and not transport.entries[3].handle.cancelled, "Discarding B leaves A's revision running")
	f.input.text = "Typing"
	answer(transport.entries[3], "props", "lantern", {"color": "#440000"})
	check(await wait_job_status(f.jobs, a3, ["ready"]), "A's revision finishes after B is discarded")
	f._open_job_review(f.jobs.find(a3))
	request = f.session.pending.model_request.merged({"note": "Lighter."}, true)
	f._run(request.text, 1, request)
	var a4 := int(f.jobs.jobs[-1].id)
	check(await wait_entries(transport, 5), "Second focused revision in flight")
	var shown = f.session.pending
	f._discard()
	check(await wait_job_status(f.jobs, a4, ["removed"]) and is_same(f.session.pending, shown), "Discard stops the preview's own revision and keeps the preview")
	f._discard()

	# Live previews stay off other views and leave the stage when the job ends.
	screen._set_ai("claude", "claude-opus-5-5", "medium", true, true)
	screen.model.visual_review = true
	screen.model.eyes_capture = func(_w:Dictionary, shots:Array) -> Dictionary:
		return {"images": shots.map(func(s): return {"mime_type": "image/jpeg", "data": "AQIDBA==", "width": s.width, "height": s.height}), "errors": []}
	for view in [2, 1]:
		transport.entries.clear()
		f.input.text = ""
		f._choose("props.lantern")
		f._view(view)
		var id := submit(f, "Paint lantern pink.")
		f.input.text = "Next prompt"
		check(await wait_entries(transport, 1), "Focused picture job in flight")
		answer(transport.entries[0], "props", "lantern", {"color": "#ff00ff"})
		check(await wait_entries(transport, 2), "Focused preview pictures sent")
		check(f.tab == view, "Focused preview keeps the open view")
		check((f.stage.preview_world.props.lantern.color == "#ff00ff") == (view == 2), "Focused draft shows only in the 3D view")
		transport.entries[1].gate.open()
		check(await wait_job_status(f.jobs, id, ["ready"]), "Focused picture job Ready")
		check(f.stage.preview_world.props.lantern.color != "#ff00ff", "Focused stage returns to the saved record")
		f._discard_job(id)
	screen.free()
	await process_frame

# Pictures show the record the job edited, wherever the person browses meanwhile.
func test_focused_pictures_ignore_browsing():
	var w := make_world()
	w.partition = {"size": 16, "cache": 4, "page_kib": 64, "prefetch": 0}
	w.props.bench = {"name": "Bench", "zone": "main", "kind": "box", "pos": [4, 2]}
	w.props.sign = {"name": "Sign", "zone": "main", "kind": "box", "pos": [40, 40]}
	var opened:Array = await open_screen("focus_pictures", w, true)
	var screen = opened[0]
	var transport:ConcurrentTransport = opened[1]
	var shown := {}
	screen.model.eyes_capture = func(world:Dictionary, shots:Array) -> Dictionary:
		for s in shots: shown[s.target] = world
		return {"images": shots.map(func(s): return {"mime_type": "image/jpeg", "data": "AQIDBA==", "width": s.width, "height": s.height}), "errors": []}
	screen._file_command(33)
	await process_frame
	var f = screen.focused
	if not check(f != null, "Entered focused editor for picture test"):
		screen.free()
		return
	# [edited record, record browsed to, op, table, id, value, expected picture target]
	for c in [
		["props.lantern", "props.lantern", "patch", "props", "lantern", {"color": "#ff00ff"}, "props.lantern"],
		["props.lantern", "props.crate", "patch", "props", "lantern", {"color": "#ff00ff"}, "props.lantern"],
		["props.lantern", "props.sign", "patch", "props", "lantern", {"color": "#ff00ff"}, "props.lantern"],
		["actors.mara", "props.crate", "patch", "actors", "mara", {"color": "#ff00ff"}, "actors.mara"],
		["props.lantern", "props.lantern", "patch", "props", "lantern", {"pos": [38.0, 38.0]}, "props.lantern"],
		["props.lantern", "props.crate", "put", "props", "stool", {"name": "Stool", "zone": "main", "kind": "box", "pos": [3.0, 3.0]}, "props.stool"],
		["props.lantern", "props.crate", "remove", "props", "lantern", {}, "zones.main"],
	]:
		var label := "%s %s.%s while viewing %s" % [c[2], c[3], c[4], c[1]]
		transport.entries.clear()
		shown.clear()
		f._choose(c[0])
		var id := submit(f, "Change it.")
		f.input.text = "Next prompt"
		check(await wait_entries(transport, 1), "Picture job in flight: " + label)
		f._choose(c[1])
		var op := {"op": c[2], "table": c[3], "id": c[4]}
		if c[2] != "remove": op.value = c[5]
		transport.entries[0].reply = {"ops": [op]}
		transport.entries[0].gate.open()
		check(await wait_entries(transport, 2), "Pictures sent: " + label)
		check(shown.keys() == [c[6]], "Pictures show only %s: %s (got %s)" % [c[6], label, shown.keys()])
		if c[2] != "remove" and shown.has(c[6]):
			var drawn:Dictionary = shown[c[6]].get(c[3], {}).get(c[4], {})
			check(c[5].keys().all(func(k): return drawn.get(k) == c[5][k]), "Pictures include the edit: " + label)
		if transport.entries.size() > 1: transport.entries[1].gate.open()
		check(await wait_job_status(f.jobs, id, ["ready"]), "Picture job Ready: " + label)
		f._discard_job(id)
	screen.free()
	await process_frame

func strip_button(host, id:int, text:String) -> Button:
	var idx:int = host.jobs.jobs.find_custom(func(j): return int(j.id) == id)
	var rows:Array = host.jobs_box.get_children().filter(func(n): return n is HBoxContainer)
	for b in rows[idx].find_children("*", "Button", true, false):
		if b.text == text: return b
	return null

# A real mouse click on a strip button, with `during` run while it is held down.
func click_strip(host, id:int, text:String, during:Callable):
	for _i in 3: await process_frame
	var button := strip_button(host, id, text)
	if not check(button != null, "Strip offers " + text): return
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_LEFT
	event.position = button.get_global_rect().get_center()
	event.global_position = event.position
	event.pressed = true
	root.push_input(event, true)
	during.call()
	for _i in 2: await process_frame
	event = event.duplicate()
	event.pressed = false
	root.push_input(event, true)
	await process_frame

# The strip updates every second and on every job change. A click that spans an
# update must still reach its button.
func test_strip_clicks_survive_updates():
	root.size = Vector2i(1280, 800)
	for focused in [false, true]:
		var w := make_world()
		if focused: w.partition = {"size": 16, "cache": 4, "page_kib": 64, "prefetch": 0}
		var opened:Array = await open_screen("strip_%s" % focused, w)
		var screen = opened[0]
		var transport:ConcurrentTransport = opened[1]
		var host = screen
		var editor := "Focused" if focused else "Studio"
		if focused:
			screen._file_command(33)
			await process_frame
			host = screen.focused
			host.jobs.set_concurrency(3)
		var ids := []
		for c in [["props", "lantern"], ["props", "crate"], ["actors", "mara"]]:
			if focused: host._choose(".".join(c))
			else: host._select(c[0], c[1])
			ids.append(submit(host, "Change %s." % c[1]))
		check(await wait_entries(transport, 3), editor + " strip jobs in flight")
		host.input.text = "Next prompt"

		var other:int = ids[1] if host.jobs.watched_id == ids[0] else ids[0]
		await click_strip(host, other, "Watch", host._sync_jobs)
		check(host.jobs.watched_id == other, editor + " Watch click survives a clock tick")
		host.jobs.find(ids[0]).started_msec = Time.get_ticks_msec() - 65000
		host._sync_jobs()
		check(strip_text(host).contains("65 s") or strip_text(host).contains("66 s"), editor + " strip still shows elapsed time")

		# A sibling finishing changes the strip while Stop is held.
		await click_strip(host, ids[2], "Stop", func(): answer(transport.entries[0], "props", "lantern", {"color": "#cc0000"}))
		check(await wait_job_status(host.jobs, ids[0], ["ready"]), editor + " sibling finishes")
		check(await wait_job_status(host.jobs, ids[2], ["removed"]), editor + " Stop click survives a sibling finishing")

		await click_strip(host, ids[0], "Review", host._sync_jobs)
		check(host._active_job_id == ids[0], editor + " Review click survives a clock tick")
		await click_strip(host, ids[0], "Discard", host._sync_jobs)
		check(host.jobs.find(ids[0]).is_empty(), editor + " Discard click survives a clock tick")
		await click_strip(host, ids[1], "Stop", host._sync_jobs)
		check(await wait_job_status(host.jobs, ids[1], ["removed"]), editor + " last Stop click survives a clock tick")
		check(not host.jobs_card.visible, editor + " strip hides when empty")
		screen.free()
		await process_frame

# Apply must never be offered while another job's stream covers the review.
func test_review_shows_while_jobs_run():
	for width in [1280, 892]:
		root.size = Vector2i(width, 800)
		var opened:Array = await open_screen("review_%d" % width, make_world())
		var screen = opened[0]
		screen.size = root.size
		var transport:ConcurrentTransport = opened[1]
		transport.responder = func(entry): entry.chunk = JSON.stringify({"ops": [{"op": "patch", "table": "props", "id": "lantern", "value": {"text": "Streaming"}}]})
		screen._select("props", "lantern")
		var slow := submit(screen, "Rename lantern.")
		screen._select("props", "crate")
		var done := submit(screen, "Paint crate blue.")
		screen.input.text = "Next prompt"
		check(await wait_entries(transport, 2), "Review jobs in flight at %d" % width)
		answer(transport.entries[1], "props", "crate", {"color": "#0000cc"})
		check(await wait_job_status(screen.jobs, done, ["ready"]), "One job Ready at %d" % width)
		screen.jobs.watch(slow, screen.live_reply)
		check(screen.size.x == width and screen.live_reply.visible and not screen.details.visible, "Stream shows before Review at %d" % width)

		await click_strip(screen, done, "Review", screen._sync_jobs)
		check(screen.details.is_visible_in_tree() and not screen.live_reply.visible and "Crate" in screen.info.get_parsed_text(), "Review shows its changes at %d" % width)
		screen.jobs.find(slow).live.add_thinking("Still working.")
		check(screen.details.visible and not screen.live_reply.visible, "New stream text leaves the review open at %d" % width)
		screen._toggle_inspector()
		check(not screen.details.visible and screen.live_reply.visible, "Details switches to the stream at %d" % width)
		screen._toggle_inspector()
		check(screen.details.visible and not screen.live_reply.visible, "Details switches back to the review at %d" % width)
		screen._watch_job(slow)
		check(not screen.details.visible and screen.live_reply.visible, "Watch still shows the stream during a review at %d" % width)

		screen._select("props", "lantern")
		screen._accept()
		check(screen.db.world.props.crate.color == "#0000cc" and screen.live_reply.visible and "Still working." in screen.live_reply.get_parsed_text(), "Stream returns after Apply at %d" % width)
		screen._stop_job(slow)
		check(await wait_job_status(screen.jobs, slow, ["removed"]), "Slow job stopped at %d" % width)
		check(not screen.live_reply.visible, "Stream closes with its job at %d" % width)
		screen.free()
		await process_frame

# Refused before any request, so the job is over before its caller waits.
func test_focused_refusal_returns():
	var w := make_world()
	w.partition = {"size": 16, "cache": 4, "page_kib": 64, "prefetch": 0}
	var opened:Array = await open_screen("refusal", w)
	var screen = opened[0]
	screen._file_command(33)
	await process_frame
	var desk = screen.focused
	desk._choose("props.lantern")
	var returned := [false]
	var ask := func():
		await desk._run("@lorekeeper Record the island.", 1)
		returned[0] = true
	ask.call()
	for _i in 10: await process_frame
	check(returned[0] and opened[1].entries.is_empty() and not desk.jobs.has_active(), "An unknown specialist is refused without hanging")
	check("no specialist named @lorekeeper" in desk.status.text, "The refusal stays on screen (got: %s)" % desk.status.text)
	screen.free()
	await process_frame

# A failed sole job goes back to an empty prompt box, or stays in the strip with
# Retry when the person is already typing the next prompt.
func test_sole_failure_keeps_prompt():
	for focused in [false, true]:
		for stale in [false, true]:
			var tag := "%s, %s" % ["Focused editor" if focused else "Studio", "disk changed" if stale else "provider error"]
			var w := make_world()
			if focused: w.partition = {"size": 16, "cache": 4, "page_kib": 64, "prefetch": 0}
			var opened:Array = await open_screen("sole_%s_%s" % [focused, stale], w)
			var screen = opened[0]
			var transport:ConcurrentTransport = opened[1]
			var host = screen
			if focused:
				screen._file_command(33)
				await process_frame
				host = screen.focused
				host._choose("props.lantern")
			else: screen._select("props", "lantern")
			var saved := FileAccess.get_file_as_string(screen.db.path)
			for typing in ["Typing my next prompt", ""]:
				transport.entries.clear()
				var id := submit(host, "Paint lantern gold.")
				check(await wait_entries(transport, 1), "Sole job in flight (%s)" % tag)
				host.input.text = typing
				if stale:
					var file := FileAccess.open(screen.db.path, FileAccess.WRITE)
					file.store_string(saved + "\n")
					file.close()
				else:
					transport.entries[0].error = "Login expired."
					transport.entries[0].status = 401
				answer(transport.entries[0], "props", "lantern", {"color": "#ddaa22"})
				check(await wait_job_status(host.jobs, id, ["failed", "removed"]), "Sole job ends (%s)" % tag)
				if typing.is_empty():
					check(host.jobs.jobs.is_empty() and host.input.text == "Paint lantern gold.", "Failed prompt returns to the empty box (%s)" % tag)
					continue
				check(host.input.text == typing and host.jobs.find(id).get("prompt", "") == "Paint lantern gold.", "Both prompts survive (%s)" % tag)
				if stale:
					var file := FileAccess.open(screen.db.path, FileAccess.WRITE)
					file.store_string(saved)
					file.close()
				var retry := strip_button(host, id, "Retry") if not host.jobs.find(id).is_empty() else null
				if not check(retry != null, "Strip offers Retry (%s)" % tag): continue
				retry.pressed.emit()
				check(await wait_entries(transport, 2), "Retry sends the prompt again (%s)" % tag)
				answer(transport.entries[1], "props", "lantern", {"color": "#ddaa22"})
				check(await wait_job_status(host.jobs, id, ["ready"]), "Retried job is Ready (%s)" % tag)
				host._discard_job(id)
			screen.free()
			await process_frame
