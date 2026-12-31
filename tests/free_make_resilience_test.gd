extends SceneTree
## Long-build compaction, HTTP 400 recovery, policy refusal pausing,
## mid-build Astra/Venice provider switching, and 022.msg resilience suite.

const BoxIO = preload("res://addons/grove/box_io.gd")
const Sandbox = preload("res://addons/grove/sandbox.gd")
const Needs = preload("res://tests/sandbox_needs.gd")
const Index = preload("res://addons/grove/free_index.gd")
const FreeMake = preload("res://addons/grove/free_make.gd")
const Model = preload("res://addons/grove/model.gd")
const Store = preload("res://addons/grove/workspace.gd")
const ChatGPTPlan = preload("res://addons/grove/chatgpt_plan.gd")
const PlanProtocol = preload("res://addons/grove/plan_protocol.gd")
const ModelHTTP = preload("res://addons/grove/model_http.gd")

var checks := 0
var failures := 0

func _check(cond: bool, msg: String) -> void:
	checks += 1
	if not cond:
		failures += 1
		printerr("FAILED: ", msg)

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	if Needs.skip("free_make_resilience_test"):
		quit(0)
		return
	var host := Node.new()
	root.add_child(host)
	var tmp := OS.get_temp_dir().path_join("grove-fm-res-test-%d" % OS.get_process_id())
	Sandbox.remove_tree(tmp)
	DirAccess.make_dir_recursive_absolute(tmp)

	await test_long_build_compaction_and_400_recovery(host, tmp)
	await test_024_policy_refusal_pauses_verbatim(host, tmp)
	await test_025_venice_and_astra_mid_build_switching(host, tmp)
	await test_022_long_build_resilience(host, tmp)
	await test_stop_answers_every_tool_call(host, tmp)
	await test_hanging_project_never_blocks_index(host, tmp)
	await test_missing_pictures_are_reported(host, tmp)
	test_active_overlay_survives_reopen(tmp)
	await test_early_stop_keeps_message(host, tmp)
	await test_sent_views_stay_separate(host, tmp)
	await test_standalone_scene_view(host, tmp)
	await test_view_is_current_when_display_stops_drawing(host, tmp)
	await test_frozen_vulkan_game_is_stopped(host, tmp)

	Sandbox.remove_tree(tmp)
	host.queue_free()
	await process_frame
	if failures == 0:
		print("PASS free_make_resilience_test: %d checks, 0 failures" % checks)
		quit(0)
	else:
		printerr("FAILED free_make_resilience_test: %d checks, %d failures" % [checks, failures])
		quit(1)

class FakePlanTransport:
	extends RefCounted
	var calls := []
	var responses := []
	var _next_handle := {}
	func request(_node, url: String, headers: PackedStringArray, payload: String, _timeout := 0, _limit := -1, reader = null):
		calls.append({"url": url, "headers": headers, "payload": payload})
		var spec: Dictionary = responses.pop_front() if not responses.is_empty() else {"result": HTTPRequest.RESULT_SUCCESS, "status": 200, "sse": ""}
		if reader and spec.has("sse"):
			for ln in str(spec.sse).split("
"):
				reader.line(ln.trim_suffix("
"))
		return [int(spec.get("result", HTTPRequest.RESULT_SUCCESS)), int(spec.get("status", 200)), PackedStringArray(), str(spec.get("body", "")).to_utf8_buffer()]

# 021.msg #2: Long-build compaction (provider-native OpenAI /responses/compact +
# model-written summary fallback) triggered by real token usage AND length
# refusals over 60+ steps without ever cutting between a tool call and its result,
# plus HTTP 400 recovery that replaces the newest tool result without poisoning thread.jsonl.
func test_long_build_compaction_and_400_recovery(host: Node, tmp: String) -> void:
	var valid_gd := "extends Node3D\nfunc _ready() -> void:\n\tpass\n"
	var valid_tscn := "[gd_scene load_steps=2 format=3]\n[ext_resource type=\"Script\" path=\"res://scenes/main.gd\" id=\"1\"]\n[node name=\"Main\" type=\"Node3D\"]\nscript = ExtResource(\"1\")\n"
	var ref_pic := tmp.path_join("ref_compact.png")
	var ri := Image.create(4, 4, false, Image.FORMAT_RGBA8)
	ri.fill(Color.TOMATO)
	ri.save_png(ref_pic)

	# Helper verifying NO wire_turns request EVER cuts between a tool call and its result!
	var check_pairs := func(wire_turns: Array) -> bool:
		for i in wire_turns.size():
			var t: Dictionary = wire_turns[i]
			var role := str(t.get("role", ""))
			if role == "tool_results":
				if i == 0 or str(wire_turns[i - 1].get("role", "")) != "assistant":
					return false
				var prev_raw: Array = wire_turns[i - 1].get("raw_items", [])
				var want_ids := {}
				for it in prev_raw:
					if it is Dictionary and str(it.get("type", "")) == "function_call":
						want_ids[str(it.get("call_id", ""))] = true
				for res in t.get("results", []):
					if not want_ids.has(str(res.get("call_id", ""))):
						return false
			elif role == "assistant":
				var has_call := false
				for it in t.get("raw_items", []):
					if it is Dictionary and str(it.get("type", "")) == "function_call":
						has_call = true
				if has_call:
					if i + 1 >= wire_turns.size() or str(wire_turns[i + 1].get("role", "")) != "tool_results":
						return false
		return true

	# A) 62-step build with small pretend token limit (1000 tokens -> compacts at 750)
	#    using model-written summary fallback + proactive token trigger + reactive length-refusal trigger!
	var proj_a := tmp.path_join("compact_62_proj")
	var ov_a := FreeMake.open_overlay(proj_a, "compact_62_ov")
	var sta := {
		"step": 0, "summary_calls": 0, "reactive_fired": false,
		"pairs_always_intact": true, "prompt_always_kept": true, "ref_always_kept": true,
		"max_turns_seen": 0, "saw_summary_after_compact": false
	}
	var ask_62 := func(_sys: String, wire_turns: Array, tools: Array) -> Dictionary:
		if not bool(check_pairs.call(wire_turns)):
			sta.pairs_always_intact = false
		if tools.is_empty():
			# Model-written summary request!
			sta.summary_calls += 1
			return {"provider": "mock", "raw_items": [{"type": "text", "text": "WORKING_SUMMARY_%d: built steps so far." % sta.summary_calls}], "messages": ["WORKING_SUMMARY_%d: built steps so far." % sta.summary_calls], "tool_calls": []}

		sta.max_turns_seen = maxi(sta.max_turns_seen, wire_turns.size())
		var saw_orig_prompt := false
		var saw_ref_pic := false
		for t in wire_turns:
			if str(t.get("role", "")) == "user":
				if "Build a 62-step lighthouse game." in str(t.get("text", "")):
					saw_orig_prompt = true
				for im in t.get("images", []):
					if "ref_compact.png" in str(im.get("label", "")):
						saw_ref_pic = true
			if str(t.get("role", "")) == "assistant" and "WORKING_SUMMARY_" in str(t.get("text", "")):
				sta.saw_summary_after_compact = true
		if not saw_orig_prompt: sta.prompt_always_kept = false
		if not saw_ref_pic: sta.ref_always_kept = false

		# Reactive length refusal at step 35!
		if sta.step == 35 and not sta.reactive_fired:
			sta.reactive_fired = true
			return {"error": "context_length_exceeded: maximum context length reached", "http_status": 400, "context_too_long": true}

		sta.step += 1
		var tok_in := wire_turns.size() * 90 # crosses 750 around 9 wire turns (~4 tool steps)
		var cid := "call_l_%d" % sta.step
		if sta.step == 1:
			var calls := [
				{"id": cid + "a", "name": "write_file", "arguments": {"path": "project.godot", "content": "config_version=5\n[application]\nconfig/name=\"Compact62\"\nrun/main_scene=\"res://scenes/main.tscn\"\n[rendering]\nrenderer/rendering_method=\"gl_compatibility\"\n"}},
				{"id": cid + "b", "name": "write_file", "arguments": {"path": "scenes/main.gd", "content": valid_gd}},
				{"id": cid + "c", "name": "write_file", "arguments": {"path": "scenes/main.tscn", "content": valid_tscn}}
			]
			var raws := [
				{"type": "function_call", "call_id": cid + "a", "name": "write_file", "arguments": "{}"},
				{"type": "function_call", "call_id": cid + "b", "name": "write_file", "arguments": "{}"},
				{"type": "function_call", "call_id": cid + "c", "name": "write_file", "arguments": "{}"}
			]
			return {"provider": "openai", "raw_items": raws, "messages": [], "tool_calls": calls, "usage": {"input_tokens": tok_in, "output_tokens": 20}}
		if sta.step <= 61:
			return {
				"provider": "openai",
				"raw_items": [{"type": "function_call", "call_id": cid, "name": "write_file", "arguments": "{}"}],
				"messages": [],
				"tool_calls": [{"id": cid, "name": "write_file", "arguments": {"path": "notes/log.txt", "content": "step %d\n" % sta.step}}],
				"usage": {"input_tokens": tok_in, "output_tokens": 15}
			}
		return {
			"provider": "openai",
			"raw_items": [{"type": "function_call", "call_id": cid, "name": "finish", "arguments": "{}"}],
			"messages": ["Finished 62-step compacted build."],
			"tool_calls": [{"id": cid, "name": "finish", "arguments": {"summary": "Built 62-step game across compactions."}}],
			"usage": {"input_tokens": tok_in, "output_tokens": 15}
		}

	var ra := await FreeMake.run_turn(host, proj_a, ov_a, "Build a 62-step lighthouse game.", {
		"ask_tools": ask_62,
		"attachments": [ref_pic],
		"max_context_tokens": 1000,
		"internet": false, "tools_summary": "godot (4.8)"
	})
	_check(ra.ok and sta.step == 62, "021 #2A: 62-step build completed cleanly under 1000-token limit (steps=%d, err=%s)" % [sta.step, str(ra.get("error", ""))])
	_check(sta.summary_calls >= 5 and sta.reactive_fired and sta.saw_summary_after_compact, "021 #2A: compaction triggered proactively on real token usage AND reactively on length refusal (compactions=%d)" % sta.summary_calls)
	_check(sta.pairs_always_intact, "021 #2A: compaction NEVER cut between a tool call and its result across all 62 steps")
	_check(sta.prompt_always_kept and sta.ref_always_kept, "021 #2A: original user prompt AND reference picture survived every compaction through step 62")
	_check(sta.max_turns_seen <= 16, "021 #2A: wire_turns stayed bounded across 62 steps (max=%d)" % sta.max_turns_seen)
	FreeMake.discard_overlay(ov_a)

	# B) ChatGPT plan skips /v1/responses/compact (023.msg) without losing sign-in,
	#    while PlanProtocol captures usage.input_tokens + echoes compaction items and
	#    run_turn handles both provider compaction and a 401 compact refusal cleanly!
	var sse_with_usage := "data: " + JSON.stringify({"type": "response.completed", "response": {"status": "completed", "output": [{"id": "fc_u", "type": "function_call", "status": "completed", "call_id": "call_u", "name": "write_file", "arguments": "{\"path\":\"a.txt\",\"content\":\"x\"}"}], "usage": {"input_tokens": 160000, "output_tokens": 300, "total_tokens": 160300}}}) + "\n\ndata: [DONE]\n\n"
	var comp_u := PlanProtocol.completion(sse_with_usage)
	_check(int(comp_u.get("usage", {}).get("input_tokens", 0)) == 160000, "021 #2B: PlanProtocol.completion captures real usage.input_tokens")
	var dummy_m := Model.new()
	var ft := FakePlanTransport.new()
	dummy_m.plan_account._transport = ft
	dummy_m.plan_account.enabled = true; dummy_m.plan_account._client = "cli_cmp"; dummy_m.plan_account.identity = "ChatGPT · cmp"
	dummy_m.plan_account._access = "tok_cmp"; dummy_m.plan_account._refresh = "ref_cmp"
	dummy_m.plan_account._scope = PlanProtocol.SCOPES; dummy_m.plan_account._until = int(Time.get_unix_time_from_system()) + 3600
	dummy_m.plan_account.catalog = [{"slug": "gpt-6.3-astra", "label": "GPT-6.3 Astra", "context_limit": 200000}]; dummy_m.plan_account.selected = "gpt-6.3-astra"
	host.add_child(dummy_m)
	var ct := await dummy_m.compact_free_tools("Sys", [{"role": "user", "text": "Build."}], FreeMake.TOOLS)
	_check(not ct.get("ok", true) and ct.get("unsupported", false) and ft.calls.is_empty() and dummy_m.plan_account.enabled and dummy_m.plan_account.allowed(), "023: compact_free_tools skips /v1/responses/compact on ChatGPT plan (0 network calls, sign-in stays active)")
	# Verify an operation-level 401 (hardened_oauth_rule_missing) never counts as a lost sign-in or triggers a wasted refresh!
	ft.responses = [{"result": HTTPRequest.RESULT_SUCCESS, "status": 401, "body": "{\"error\":{\"code\":\"hardened_oauth_rule_missing\",\"message\":\"This ChatPass credential is not authorized for the requested operation\"}}"}]
	var op401 := await dummy_m.plan_account.ask_tools(dummy_m, "Sys", [{"role": "user", "text": "Test."}], FreeMake.TOOLS)
	_check(op401.get("operation_unauthorized", false) and ft.calls.size() == 1 and dummy_m.plan_account.enabled and dummy_m.plan_account.allowed() and not ("sign in again" in str(op401.get("error", "")).to_lower()), "023: hardened_oauth_rule_missing 401 never counts as a lost sign-in or clears session")
	var cmp_out := [{"id": "cmp_01", "type": "compaction", "encrypted_content": "gAAAA_CMP_STATE_1"}]
	var req_after_cmp := PlanProtocol.request_tools("gpt-6.3-astra", "Sys", [
		{"role": "compaction", "provider": "openai", "raw_items": cmp_out},
		{"role": "user", "text": "Build."}
	], FreeMake.TOOLS)
	_check(req_after_cmp.input.size() == 3 and req_after_cmp.input[1] == cmp_out[0], "021 #2B: PlanProtocol.request_tools echoes encrypted compaction item back verbatim")
	dummy_m.queue_free()

	# Also test FreeMake.run_turn invoking opts.compact_tools cleanly (e.g. Claude) AND falling back to model summary if compact_tools returns 401!
	var proj_b := tmp.path_join("compact_native_proj")
	var ov_b := FreeMake.open_overlay(proj_b, "compact_native_ov")
	var stb := {"n": 0, "native_compacted": 0, "saw_encrypted_cmp": false, "summary_fallback": false}
	var rb := await FreeMake.run_turn(host, proj_b, ov_b, "Native compact test.", {
		"ask_tools": func(_s: String, wt: Array, tl: Array) -> Dictionary:
			if tl.is_empty():
				stb.summary_fallback = true
				return {"provider": "openai", "raw_items": [{"type": "text", "text": "MODEL_SUMMARY_AFTER_401"}], "messages": ["MODEL_SUMMARY_AFTER_401"], "tool_calls": []}
			stb.n += 1
			for t in wt:
				if str(t.get("role", "")) == "compaction":
					for ri_item in t.get("raw_items", []):
						if ri_item is Dictionary and str(ri_item.get("encrypted_content", "")) == "gAAAA_CMP_STATE_1":
							stb.saw_encrypted_cmp = true
			if stb.n <= 8:
				var c := "nc_%d" % stb.n
				return {"provider": "openai", "raw_items": [{"type": "function_call", "call_id": c, "name": "write_file", "arguments": "{}"}], "messages": [], "tool_calls": [{"id": c, "name": "write_file", "arguments": {"path": "n.txt", "content": str(stb.n)}}], "usage": {"input_tokens": 900 if stb.n in [4, 7] else 300, "output_tokens": 10}}
			return {"provider": "openai", "raw_items": [{"type": "function_call", "call_id": "nc_end", "name": "ask_user", "arguments": "{}"}], "messages": [], "tool_calls": [{"id": "nc_end", "name": "ask_user", "arguments": {"question": "Compacted ok?"}}], "usage": {"input_tokens": 300, "output_tokens": 10}},
		"compact_tools": func(_s: String, _older: Array, _tl: Array) -> Dictionary:
			stb.native_compacted += 1
			if stb.native_compacted == 1:
				return {"ok": false, "http_status": 401, "operation_unauthorized": true, "error": "This ChatPass credential is not authorized for the requested operation"}
			return {"ok": true, "provider": "openai", "raw_items": cmp_out, "summary": "Compacted via provider."},
		"max_context_tokens": 1000, "internet": false, "tools_summary": "godot (4.8)"
	})
	_check(rb.ok and stb.summary_fallback and stb.native_compacted >= 2 and stb.saw_encrypted_cmp, "023 + 021 #2B: 401 from compact_tools falls back to model summary without ending build, and supported compact_tools echoes compaction item")
	FreeMake.discard_overlay(ov_b)

	# C) HTTP 400 refusal recovery: keeps everything, tells model what was refused,
	#    replaces newest tool result with 'Output could not be sent, see file' (preserving log file),
	#    retries once, and never poisons thread.jsonl!
	var proj_c := tmp.path_join("recover_400_proj")
	var ov_c := FreeMake.open_overlay(proj_c, "recover_400_ov")
	var stc := {"n": 0, "saw_400_note": false, "saw_log_path": false}
	var ask_400 := func(_s: String, wt: Array, _tl: Array) -> Dictionary:
		stc.n += 1
		if stc.n == 1:
			var calls := [
				{"id": "r1a", "name": "write_file", "arguments": {"path": "project.godot", "content": "config_version=5\n[application]\nconfig/name=\"Rec400\"\nrun/main_scene=\"res://scenes/main.tscn\"\n[rendering]\nrenderer/rendering_method=\"gl_compatibility\"\n"}},
				{"id": "r1b", "name": "write_file", "arguments": {"path": "scenes/main.gd", "content": valid_gd}},
				{"id": "r1c", "name": "write_file", "arguments": {"path": "scenes/main.tscn", "content": valid_tscn}},
				{"id": "r1d", "name": "run", "arguments": {"argv": ["/usr/bin/python3", "-c", "print('POISON_' + 'x' * 30000)"]}}
			]
			return {"provider": "mock", "raw_items": [], "messages": [], "tool_calls": calls}
		if stc.n == 2:
			return {"error": "ChatGPT rejected this request. (HTTP 400)", "http_status": 400, "detail": "Invalid tool output payload"}
		var last: Dictionary = wt[-1] if not wt.is_empty() else {}
		for tr in last.get("results", []):
			var o := str(tr.get("output", ""))
			if "Output could not be sent, see file" in o and "Invalid tool output payload" in o:
				stc.saw_400_note = true
			if ".grove_logs/cmd_" in o:
				stc.saw_log_path = true
		return {"provider": "mock", "raw_items": [], "messages": ["Adjusted and finished."], "tool_calls": [{"id": "r3", "name": "finish", "arguments": {"summary": "Recovered from 400."}}]}
	var rc := await FreeMake.run_turn(host, proj_c, ov_c, "Build with 400 recovery.", {
		"ask_tools": ask_400,
		"internet": false, "tools_summary": "godot (4.8), python3"
	})
	_check(rc.ok and stc.saw_400_note and stc.saw_log_path, "021 #2C: HTTP 400 replaced newest tool result with 'Output could not be sent, see file (.grove_logs/...)' + refusal reason and recovered on retry")
	FreeMake.discard_overlay(ov_c)

	# C2) Double HTTP 400: tries ONCE with replaced tool result, then stops keeping overlay files AND un-poisoned thread.jsonl!
	var proj_c2 := tmp.path_join("double_400_proj")
	var ov_c2 := FreeMake.open_overlay(proj_c2, "double_400_ov")
	var stc2 := {"n": 0}
	var ask_d400 := func(_s: String, _wt: Array, _tl: Array) -> Dictionary:
		stc2.n += 1
		if stc2.n == 1:
			return {"provider": "mock", "raw_items": [], "messages": [], "tool_calls": [{"id": "d1", "name": "write_file", "arguments": {"path": "kept_400.gd", "content": "extends Node\n"}}]}
		return {"error": "Bad Request (HTTP 400)", "http_status": 400, "detail": "Still refused"}
	var rc2 := await FreeMake.run_turn(host, proj_c2, ov_c2, "Trigger double 400.", {
		"ask_tools": ask_d400,
		"internet": false, "tools_summary": "godot (4.8)"
	})
	_check(not rc2.ok and stc2.n == 3 and FileAccess.file_exists(str(ov_c2.upper).path_join("kept_400.gd")), "021 #2C2: double HTTP 400 retries exactly once (3 calls total) and keeps all overlay files")
	var ask_d400_next := func(_s: String, wt: Array, _tl: Array) -> Dictionary:
		var has_replaced := false
		for t in wt:
			for tr in t.get("results", []):
				if "Output could not be sent, see file" in str(tr.get("output", "")): has_replaced = true
		_check(has_replaced, "021 #2C2: thread.jsonl kept the un-poisoned replacement note across turns")
		return {"provider": "mock", "raw_items": [], "messages": [], "tool_calls": [{"id": "d_ok", "name": "ask_user", "arguments": {"question": "Back on track?"}}]}
	var rc2_next := await FreeMake.run_turn(host, proj_c2, ov_c2, "Continue after 400.", {
		"ask_tools": ask_d400_next,
		"internet": false, "tools_summary": "godot (4.8)"
	})
	_check(rc2_next.ok and rc2_next.get("asked_user", false), "021 #2C2: follow-up turn on same project succeeds without being poisoned by prior 400")
	FreeMake.discard_overlay(ov_c2)

# 024.msg: Policy / safety refusal from any provider (OpenAI invalid_prompt,
# Claude refusal / content policy, Gemini safety) is NEVER resent automatically
# and NEVER reworded: keeps everything, pauses build, and shows provider's exact message in chat.
func test_024_policy_refusal_pauses_verbatim(host: Node, tmp: String) -> void:
	var exact_msg := "Invalid prompt: your prompt was flagged as potentially violating our usage policy."
	# 1) ChatGPTPlan._send preserves provider's own message verbatim with refused/policy_refusal flags.
	var m := Model.new()
	var ft := FakePlanTransport.new()
	m.plan_account._transport = ft
	m.plan_account.enabled = true; m.plan_account._client = "cli_p"; m.plan_account.identity = "ChatGPT · p"
	m.plan_account._access = "tok_p"; m.plan_account._refresh = "ref_p"
	m.plan_account._scope = PlanProtocol.SCOPES; m.plan_account._until = int(Time.get_unix_time_from_system()) + 3600
	m.plan_account.catalog = [{"slug": "gpt-6.3-astra", "label": "GPT-6.3 Astra"}]; m.plan_account.selected = "gpt-6.3-astra"
	ft.responses = [{
		"result": HTTPRequest.RESULT_SUCCESS, "status": 400,
		"body": JSON.stringify({"error": {"code": "invalid_prompt", "type": "invalid_request_error", "message": exact_msg}})
	}]
	host.add_child(m)
	var r_http := await m.plan_account.ask_tools(m, "Sys", [{"role": "user", "text": "Build."}], FreeMake.TOOLS)
	_check(r_http.get("error", "") == exact_msg and r_http.get("policy_refusal", false) and r_http.get("refused", false) and not Store.is_retryable(r_http), "024: ChatGPTPlan HTTP 400 invalid_prompt preserves provider message verbatim without rewording")
	m.queue_free()

	# 2) PlanProtocol.completion preserves SSE refusal & invalid_prompt messages verbatim without retry.
	var r_sse := PlanProtocol.completion("data: " + JSON.stringify({"type": "response.refusal.done", "refusal": "I cannot assist with that request."}) + "\n\n")
	_check(r_sse.get("error", "") == "I cannot assist with that request." and r_sse.get("policy_refusal", false) and not Store.is_retryable(r_sse), "024: PlanProtocol.completion preserves response.refusal.done verbatim")
	var r_fail := PlanProtocol.completion("data: " + JSON.stringify({"type": "response.failed", "response": {"error": {"code": "invalid_prompt", "message": exact_msg}}}) + "\n\n")
	_check(r_fail.get("error", "") == exact_msg and r_fail.get("policy_refusal", false) and not Store.is_retryable(r_fail), "024: PlanProtocol.completion preserves response.failed invalid_prompt verbatim")

	# 3) FreeMake.run_turn: NEVER resends automatically, NEVER rewords, keeps files & history, pauses build, shows verbatim message in chat, and lets user continue!
	var proj := tmp.path_join("refusal_024_proj")
	var ov := FreeMake.open_overlay(proj, "refusal_024_ov")
	var st := {"calls": 0, "waits": 0}
	var ask_refusal := func(_s: String, _wt: Array, _tl: Array) -> Dictionary:
		st.calls += 1
		if st.calls == 1:
			return {"provider": "openai", "raw_items": [], "messages": [], "tool_calls": [
				{"id": "ref_w1", "name": "write_file", "arguments": {"path": "kept_scene.gd", "content": "extends Node3D\n"}}
			]}
		return r_http
	var res := await FreeMake.run_turn(host, proj, ov, "Build dark horror scene.", {
		"ask_tools": ask_refusal,
		"wait_fn": func(_sec: int, _why: String) -> bool: st.waits += 1; return true,
		"internet": false, "tools_summary": "godot (4.8)"
	})
	_check(not res.ok and res.get("paused_refusal", false) and not res.get("cancelled", false), "024: run_turn pauses cleanly with paused_refusal=true")
	_check(st.calls == 2 and st.waits == 0, "024: policy refusal is NEVER resent automatically (calls=%d, waits=%d)" % [st.calls, st.waits])
	_check(str(res.get("error", "")) == exact_msg, "024: returned error is provider's own message verbatim (got: %s)" % str(res.get("error", "")))
	_check(FileAccess.file_exists(str(ov.upper).path_join("kept_scene.gd")), "024: overlay files built before refusal are kept")
	var chat := FreeMake.load_chat(proj)
	var last_row: Dictionary = chat[-1] if not chat.is_empty() else {}
	_check(str(last_row.get("display_text", "")) == exact_msg and bool(last_row.get("refusal", false)), "024: chat displays provider's exact message verbatim without rewording")
	# Ensure step 1's tool_results was NOT replaced by 400-recovery!
	var tr_rows := chat.filter(func(x): return x is Dictionary and str(x.get("role", "")) == "tool_results")
	_check(tr_rows.size() == 1 and "Wrote kept_scene.gd" in str(tr_rows[0].results[0].output), "024: policy refusal did not trigger 400 tool-result replacement")
	# Person changes prompt and goes on cleanly on the same project!
	var res2 := await FreeMake.run_turn(host, proj, ov, "Make it a cozy foggy lighthouse instead.", {
		"ask_tools": func(_s: String, _wt: Array, _tl: Array) -> Dictionary:
			return {"provider": "openai", "raw_items": [], "messages": [], "tool_calls": [{"id": "go1", "name": "ask_user", "arguments": {"question": "Warm lantern glow?"}}]},
		"internet": false, "tools_summary": "godot (4.8)"
	})
	_check(res2.ok and res2.get("asked_user", false), "024: user can adjust prompt and continue cleanly after paused refusal")
	FreeMake.discard_overlay(ov)

# 025.msg: Mid-build provider switching (Astra -> Venice -> Astra) on the same project
# and same chat: provider-private items (encrypted_content, reasoning_content) stay in
# thread.jsonl and go ONLY to their own provider; the other provider gets plain messages,
# tool calls, and results. Also verifies Venice cumulative token + USD cost reporting
# and preservation across compaction.
func test_025_venice_and_astra_mid_build_switching(host: Node, tmp: String) -> void:
	var proj := tmp.path_join("switch_025_proj")
	var ov := FreeMake.open_overlay(proj, "switch_025_ov")

	# 1) Turn 1 with Astra (OpenAI Responses): writes hall.gd with encrypted_content reasoning.
	var astra_raw_1 := [
		{"id": "rs_astra_1", "type": "reasoning", "encrypted_content": "ENC_ASTRA_SECRET_1", "summary": [{"type": "summary_text", "text": "Plan hall"}]},
		{"id": "fc_a1", "type": "function_call", "status": "completed", "call_id": "call_astra_1", "name": "write_file", "arguments": "{\"path\":\"scenes/hall.gd\",\"content\":\"extends Node3D\\n\"}"}
	]
	var st1 := {"n": 0}
	var r1 := await FreeMake.run_turn(host, proj, ov, "Start a haunted manor hallway.", {
		"ask_tools": func(_s: String, _wt: Array, _tl: Array) -> Dictionary:
			st1.n += 1
			if st1.n == 1:
				return {
					"provider": "openai", "model": "gpt-6.3-astra",
					"raw_items": astra_raw_1, "messages": ["Astra built the manor hallway."],
					"tool_calls": [{"id": "call_astra_1", "name": "write_file", "arguments": {"path": "scenes/hall.gd", "content": "extends Node3D\n"}}],
					"usage": {"input_tokens": 500, "output_tokens": 60}
				}
			return {
				"provider": "openai", "model": "gpt-6.3-astra",
				"raw_items": [{"id": "fc_a2", "type": "function_call", "status": "completed", "call_id": "call_astra_2", "name": "finish", "arguments": "{\"summary\":\"Hall ready.\"}"}],
				"messages": ["Hallway is ready."],
				"tool_calls": [{"id": "call_astra_2", "name": "finish", "arguments": {"summary": "Hall ready.", "_skip_verify": true}}]
			},
		"internet": false, "tools_summary": "godot (4.8)"
	})
	_check(r1.ok and FileAccess.file_exists(str(ov.upper).path_join("scenes/hall.gd")), "025: Turn 1 (Astra) wrote scenes/hall.gd on the shared project")

	# 2) Turn 2 with Venice on the SAME project & SAME chat:
	#    Venice sees Astra's plain message, write_file tool call, and result,
	#    writes horror_entity.gd with its own reasoning_content + usage + cost!
	var st2 := {"n": 0, "saw_astra_plain": false, "saw_astra_call": false, "saw_astra_result": false, "saw_own_reasoning": false}
	var venice_raw_1 := [{
		"role": "assistant", "content": "Venice sculpted the horror entity.",
		"reasoning_content": "VENICE_PRIVATE_CHAIN_1",
		"tool_calls": [{"id": "call_venice_1", "type": "function", "function": {"name": "write_file", "arguments": "{\"path\":\"scenes/horror_entity.gd\",\"content\":\"extends CharacterBody3D\\n\"}"}}]
	}]
	var r2 := await FreeMake.run_turn(host, proj, ov, "Now let Venice sculpt the dark horror entity in the hall.", {
		"ask_tools": func(_s: String, wt: Array, _tl: Array) -> Dictionary:
			st2.n += 1
			for t in wt:
				if str(t.get("role", "")) == "assistant" and str(t.get("provider", "")) == "openai":
					if "Astra built the manor hallway." in str(t.get("text", "")): st2.saw_astra_plain = true
					for tc in t.get("tool_calls", []):
						if str(tc.get("name", "")) == "write_file" and str(tc.get("arguments", {}).get("path", "")) == "scenes/hall.gd":
							st2.saw_astra_call = true
				if str(t.get("role", "")) == "tool_results":
					for tr in t.get("results", []):
						if "Wrote scenes/hall.gd" in str(tr.get("output", "")): st2.saw_astra_result = true
				if st2.n == 2 and str(t.get("role", "")) == "assistant" and str(t.get("provider", "")) == "venice":
					for ri in t.get("raw_items", []):
						if ri is Dictionary and str(ri.get("reasoning_content", "")) == "VENICE_PRIVATE_CHAIN_1":
							st2.saw_own_reasoning = true
			if st2.n == 1:
				return {
					"provider": "venice", "model": "deepseek-v4-1-flash-uncensored",
					"raw_items": venice_raw_1, "messages": ["Venice sculpted the horror entity."],
					"tool_calls": [{"id": "call_venice_1", "name": "write_file", "arguments": {"path": "scenes/horror_entity.gd", "content": "extends CharacterBody3D\n"}}],
					"usage": {"input_tokens": 12000, "cached_input_tokens": 8000, "output_tokens": 2500},
					"cost": {"usd": 0.00234, "diem": 0.0, "total_usd": 0.00234, "estimated": false},
					"context_limit": 1000000
				}
			return {
				"provider": "venice", "model": "deepseek-v4-1-flash-uncensored",
				"raw_items": [{"role": "assistant", "content": "Entity finished.", "reasoning_content": "VENICE_PRIVATE_CHAIN_2", "tool_calls": [{"id": "call_venice_2", "type": "function", "function": {"name": "finish", "arguments": "{\"summary\":\"Entity done.\"}"}}]}],
				"messages": ["Entity finished."],
				"tool_calls": [{"id": "call_venice_2", "name": "finish", "arguments": {"summary": "Entity done.", "_skip_verify": true}}],
				"usage": {"input_tokens": 14000, "cached_input_tokens": 12000, "output_tokens": 500},
				"cost": {"usd": 0.00071, "diem": 0.0, "total_usd": 0.00071, "estimated": false},
				"context_limit": 1000000
			},
		"internet": false, "tools_summary": "godot (4.8)"
	})
	_check(r2.ok and FileAccess.file_exists(str(ov.upper).path_join("scenes/horror_entity.gd")), "025: Turn 2 (Venice) wrote scenes/horror_entity.gd on the same project")
	_check(st2.saw_astra_plain and st2.saw_astra_call and st2.saw_astra_result, "025: Venice received Astra's plain message, write_file tool call, and tool result")
	_check(st2.saw_own_reasoning, "025: Venice received its own reasoning_content back on step 2")
	var vu: Dictionary = r2.get("venice_usage", {})
	_check(bool(vu.get("has_venice", false)) and int(vu.get("input_tokens", 0)) == 26000 and int(vu.get("cached_input_tokens", 0)) == 20000 and int(vu.get("output_tokens", 0)) == 3000 and absf(float(vu.get("cost_usd", 0.0)) - 0.00305) < 0.00001, "025: Venice cumulative token usage and USD cost tracked accurately")
	var vfmt := FreeMake.format_venice_usage(vu)
	_check("29,000 tok" in vfmt and "20,000 cached" in vfmt and "$0.0031" in vfmt, "025: formatted Venice usage readout shows tokens, cache, and cost (%s)" % vfmt)

	# 3) Turn 3 BACK to Astra on the SAME project & SAME chat:
	#    Serialize wire_turns through PlanProtocol.request_tools (real OpenAI wire format!)
	#    and verify:
	#    - Astra's own encrypted_content (ENC_ASTRA_SECRET_1) IS preserved in thread.jsonl AND sent back to Astra
	#    - Venice's reasoning_content (VENICE_PRIVATE_CHAIN_1/2) IS preserved in thread.jsonl AND NEVER sent to Astra
	#    - Astra sees Venice's plain message, Venice's write_file tool call (function_call), AND its function_call_output!
	var st3 := {"saw_own_encrypted": false, "leaked_venice_reasoning": false, "saw_venice_msg": false, "saw_venice_fc": false, "saw_venice_out": false}
	var r3 := await FreeMake.run_turn(host, proj, ov, "Back to Astra: wire up lighting around the horror entity.", {
		"ask_tools": func(sys: String, wt: Array, tl: Array) -> Dictionary:
			var req := PlanProtocol.request_tools("gpt-6.3-astra", sys, wt, tl, "high")
			var wire_json := JSON.stringify(req.input)
			if "ENC_ASTRA_SECRET_1" in wire_json: st3.saw_own_encrypted = true
			if "VENICE_PRIVATE_CHAIN_" in wire_json or "reasoning_content" in wire_json: st3.leaked_venice_reasoning = true
			for item in req.input:
				if not item is Dictionary: continue
				if str(item.get("role", "")) == "assistant" and "Venice sculpted the horror entity." in str(item.get("content", "")):
					st3.saw_venice_msg = true
				if str(item.get("type", "")) == "function_call" and str(item.get("call_id", "")) == "call_venice_1" and "scenes/horror_entity.gd" in str(item.get("arguments", "")):
					st3.saw_venice_fc = true
				if str(item.get("type", "")) == "function_call_output" and str(item.get("call_id", "")) == "call_venice_1" and "Wrote scenes/horror_entity.gd" in str(item.get("output", "")):
					st3.saw_venice_out = true
			return {
				"provider": "openai", "model": "gpt-6.3-astra",
				"raw_items": [{"id": "fc_a3", "type": "function_call", "status": "completed", "call_id": "call_astra_3", "name": "finish", "arguments": "{\"summary\":\"Lighting wired.\"}"}],
				"messages": ["Lighting wired around the horror entity."],
				"tool_calls": [{"id": "call_astra_3", "name": "finish", "arguments": {"summary": "Lighting wired.", "_skip_verify": true}}]
			},
		"internet": false, "tools_summary": "godot (4.8)"
	})
	_check(r3.ok and st3.saw_own_encrypted and not st3.leaked_venice_reasoning, "025: Turn 3 (back to Astra) echoes Astra's own encrypted reasoning and sends ZERO Venice reasoning_content")
	_check(st3.saw_venice_msg and st3.saw_venice_fc and st3.saw_venice_out, "025: Turn 3 (back to Astra) receives Venice's plain message, tool call, and tool result cleanly")

	# Verify both providers' private items remain stored in chat/thread.jsonl AND prior_venice_usage survives compaction!
	var disk_text := FileAccess.get_file_as_string(str(ov.dirs.chat).path_join("thread.jsonl"))
	_check("ENC_ASTRA_SECRET_1" in disk_text and "VENICE_PRIVATE_CHAIN_1" in disk_text, "025: both providers' private reasoning items remain intact in chat/thread.jsonl")
	var fake_compacted := [
		{"role": "assistant", "summary": true, "text": "Summary.", "prior_venice_usage": vu},
		{"role": "assistant", "provider": "venice", "usage": {"input_tokens": 1000, "output_tokens": 500}, "cost": {"total_usd": 0.0005}}
	]
	var after_cmp := FreeMake.summarize_venice_usage(fake_compacted)
	_check(int(after_cmp.total_tokens) == 30500 and absf(float(after_cmp.cost_usd) - 0.00355) < 0.00001, "025: cumulative Venice token and USD cost totals carry over across compaction")
	FreeMake.discard_overlay(ov)

# 022.msg: All 8 multi-hour build resilience faults reproduced and verified:
# 1/6/7) Append-only chat/thread.jsonl (>17 MiB, truncated last line skipped, unreadable never empty, write_host_file_safe).
# 2) Silent HTTP stream idle timeout returns retryable connection error instead of hanging forever.
# 3) Transient ChatGPT stream errors (server_is_overloaded, no code), HTTP 409, and 401 forced token renewal once.
# 4) Optional timeout_s on run + timeout on finish boot check (infinite loop in _ready caught and returned to model).
# 5) Viewed pictures snapshotted into chat/views/ so later repaint/delete never mutates earlier history.
# 8) Dead private display detected via Sandbox.is_display_alive and restarted automatically.
func test_022_long_build_resilience(host: Node, tmp: String) -> void:
	# 1 + 6 + 7) Append-only JSONL >17 MiB (above old 16 MiB cap), bad truncated last line, unreadable file refusal.
	var p1 := tmp.path_join("jsonl_big_proj")
	FreeMake.init_project(p1)
	var dirs1 := FreeMake.layout(p1)
	var big_chunk := "R".repeat(65536) # 64 KiB per entry x 280 = ~18 MiB!
	var jpath := str(dirs1.chat).path_join("thread.jsonl")
	var jf := FileAccess.open(jpath, FileAccess.WRITE)
	for k in 280:
		jf.store_line(ModelHTTP.json_body({"role": "assistant", "step": k, "text": big_chunk}))
	# Simulate half-written truncated final line from a full disk or sudden crash!
	jf.store_string("{\"role\":\"assistant\",\"step\":280,\"text\":\"half_cut_no_closing")
	jf.close()
	var sz1 := FileAccess.get_file_as_bytes(jpath).size()
	var loaded := FreeMake.load_chat_result(p1)
	_check(sz1 > 17 * 1024 * 1024 and loaded.ok and loaded.rows.size() == 280 and int(loaded.get("dropped_bad_lines", 0)) == 1, "022 #1/6/7: >17 MiB append-only thread.jsonl loads all 280 entries and drops only truncated last line (size=%d, rows=%d)" % [sz1, loaded.rows.size()])
	var t0 := Time.get_ticks_msec()
	var ap := FreeMake.append_chat(p1, {"role": "user", "text": "Append fast!"})
	var append_ms := Time.get_ticks_msec() - t0
	_check(ap.ok and append_ms < 250, "022 #7: O(1) append_chat on >17 MiB thread.jsonl finished in %d ms" % append_ms)
	_check(FreeMake.load_chat(p1).size() == 281, "022 #7: appended entry readable immediately after >17 MiB append")

	# Unreadable existing thread.jsonl must NEVER be treated as empty or overwritten!
	var p_bad := tmp.path_join("jsonl_bad_proj")
	var ov_bad := FreeMake.open_overlay(p_bad, "ov_bad")
	BoxIO.write_host_file_safe(str(ov_bad.dirs.chat).path_join("thread.jsonl"), "{corrupt only line\n".to_utf8_buffer())
	var bad_chk := FreeMake.load_chat_result(p_bad)
	_check(not bad_chk.ok, "022 #1/6: unreadable thread.jsonl returns ok=false instead of silent empty []")
	var r_bad := await FreeMake.run_turn(host, p_bad, ov_bad, "Should not wipe.", {
		"ask_tools": func(_s: String, _wt: Array, _tl: Array) -> Dictionary: return {"provider": "mock", "raw_items": [], "messages": [], "tool_calls": []},
		"internet": false, "tools_summary": "godot (4.8)"
	})
	_check(not r_bad.ok and "corrupted" in str(r_bad.get("error", "")).to_lower(), "022 #1/6: run_turn refuses to wipe unreadable conversation")
	FreeMake.discard_overlay(ov_bad)

	# 2) Silent HTTP connection idle timeout in ModelHTTP._stream!
	var srv := TCPServer.new()
	_check(srv.listen(0, "127.0.0.1") == OK, "022 #2: started local silent TCPServer")
	var port := srv.get_local_port()
	var mh := ModelHTTP.new()
	mh._next_handle = {"cancelled": false, "buffered": null, "idle_timeout_ms": 250}
	var reader := PlanProtocol.Completion.new()
	var req_t0 := Time.get_ticks_msec()
	var peer_box := {"p": null}
	# Accept on next frames while request is in flight (server keeps socket open and sends ZERO bytes!)
	var accept_fn := func():
		var dl := Time.get_ticks_msec() + 1000
		while Time.get_ticks_msec() < dl and peer_box.p == null:
			if srv.is_connection_available():
				peer_box.p = srv.take_connection()
				break
			await process_frame
	accept_fn.call()
	var silent_res: Array = await mh.request(host, "http://127.0.0.1:%d/silent" % port, PackedStringArray(["Content-Type: application/json"]), "{}", 0, -1, reader)
	var req_ms := Time.get_ticks_msec() - req_t0
	if peer_box.p != null: peer_box.p.disconnect_from_host()
	srv.stop()
	_check(peer_box.p != null and silent_res[0] == HTTPRequest.RESULT_CONNECTION_ERROR and req_ms >= 200 and req_ms < 5000, "022 #2: silent stream timed out cleanly via idle limit in %d ms (got result=%d)" % [req_ms, int(silent_res[0])])

	# 3) ChatGPT transient stream errors (server_is_overloaded, no code), HTTP 409, and 401 forced token renewal once!
	var ovl := PlanProtocol.completion("data: " + JSON.stringify({"type": "response.failed", "response": {"error": {"code": "server_is_overloaded"}}}) + "\n\n")
	var nocode := PlanProtocol.completion("data: " + JSON.stringify({"type": "response.failed", "response": {}}) + "\n\n")
	_check(Store.is_retryable(ovl) and Store.is_retryable(nocode), "022 #3: response.failed with server_is_overloaded and with no code are both retryable")
	_check(Store.is_retryable(ChatGPTPlan.problem(409)), "022 #3: HTTP 409 is retryable")
	var plan401 := ChatGPTPlan.new()
	var ft401 := FakePlanTransport.new()
	plan401._transport = ft401
	plan401.enabled = true; plan401._client = "cli_401"; plan401.identity = "ChatGPT · 401"
	plan401._access = "stale_access"; plan401._refresh = "good_refresh"
	plan401._scope = PlanProtocol.SCOPES
	plan401._until = int(Time.get_unix_time_from_system()) + 3600 # clock still thinks it's fresh!
	plan401.catalog = [{"slug": "gpt-6.3-astra", "label": "GPT-6.3 Astra"}]; plan401.selected = "gpt-6.3-astra"
	var ok_sse401 := "data: " + JSON.stringify({"type": "response.completed", "response": {"status": "completed", "output": [{"id": "fc_r", "type": "function_call", "status": "completed", "call_id": "call_r", "name": "finish", "arguments": "{\"summary\":\"ok\"}"}]}}) + "\n\ndata: [DONE]\n\n"
	ft401.responses = [
		{"result": HTTPRequest.RESULT_SUCCESS, "status": 401, "body": "{\"error\":{\"code\":\"invalid_token\"}}"},
		{"result": HTTPRequest.RESULT_SUCCESS, "status": 200, "body": JSON.stringify({"access_token": "fresh_access", "refresh_token": "fresh_refresh", "token_type": "Bearer", "expires_in": 3600, "scope": PlanProtocol.SCOPES})},
		{"result": HTTPRequest.RESULT_SUCCESS, "status": 200, "sse": ok_sse401}
	]
	var m401 := Model.new()
	host.add_child(m401)
	var res401 := await plan401.ask_tools(m401, "Sys", [{"role": "user", "text": "Go."}], FreeMake.TOOLS)
	_check(not res401.has("error") and ft401.calls.size() == 3 and str(ft401.calls[1].url) == PlanProtocol.TOKEN and plan401._access == "fresh_access", "022 #3: HTTP 401 with valid refresh token forces renewal once and resends successfully")
	m401.queue_free()

	# 4) Optional timeout_s on run + timeout on finish boot check (infinite loop in _ready caught & fixed!)
	var p4 := tmp.path_join("timeout_run_proj")
	var ov4 := FreeMake.open_overlay(p4, "ov_t4")
	var st4 := {"n": 0, "saw_run_timeout": false, "saw_boot_timeout": false}
	var valid_gd := "extends Node3D\nfunc _ready() -> void:\n\tpass\n"
	var hang_gd := "extends Node3D\nfunc _ready() -> void:\n\twhile true:\n\t\tOS.delay_msec(50)\n"
	var valid_tscn := "[gd_scene load_steps=2 format=3]\n[ext_resource type=\"Script\" path=\"res://scenes/main.gd\" id=\"1\"]\n[node name=\"Main\" type=\"Node3D\"]\nscript = ExtResource(\"1\")\n"
	var ask_t4 := func(_s: String, wt: Array, _tl: Array) -> Dictionary:
		st4.n += 1
		if st4.n == 1:
			return {"provider": "mock", "raw_items": [], "messages": [], "tool_calls": [
				{"id": "t1a", "name": "run", "arguments": {"argv": ["/usr/bin/sleep", "30"], "timeout_s": 1}}
			]}
		var last: Dictionary = wt[-1] if not wt.is_empty() else {}
		for tr in last.get("results", []):
			var o := str(tr.get("output", "")).to_lower()
			if str(tr.get("name", "")) == "run" and "timed out" in o:
				st4.saw_run_timeout = true
			if str(tr.get("name", "")) == "finish" and "timed out" in o:
				st4.saw_boot_timeout = true
		if st4.n == 2:
			return {"provider": "mock", "raw_items": [], "messages": [], "tool_calls": [
				{"id": "t2a", "name": "write_file", "arguments": {"path": "project.godot", "content": "config_version=5\n[application]\nconfig/name=\"TimeoutTest\"\nrun/main_scene=\"res://scenes/main.tscn\"\n[rendering]\nrenderer/rendering_method=\"gl_compatibility\"\n"}},
				{"id": "t2b", "name": "write_file", "arguments": {"path": "scenes/main.gd", "content": hang_gd}},
				{"id": "t2c", "name": "write_file", "arguments": {"path": "scenes/main.tscn", "content": valid_tscn}},
				{"id": "t2d", "name": "finish", "arguments": {"summary": "Will hang in _ready."}}
			]}
		return {"provider": "mock", "raw_items": [], "messages": [], "tool_calls": [
			{"id": "t3a", "name": "write_file", "arguments": {"path": "scenes/main.gd", "content": valid_gd}},
			{"id": "t3b", "name": "finish", "arguments": {"summary": "Fixed infinite loop."}}
		]}
	var r4 := await FreeMake.run_turn(host, p4, ov4, "Test timeouts.", {
		"ask_tools": ask_t4,
		"verify_boot_timeout_ms": 2000,
		"internet": false, "tools_summary": "godot (4.8)"
	})
	_check(r4.ok and st4.saw_run_timeout and st4.saw_boot_timeout, "022 #4: run timeout_s killed sleep 30 AND finish boot timeout caught infinite _ready() loop and let model fix it")
	FreeMake.discard_overlay(ov4)

	# 5) Viewed pictures copied into chat/views/ so repainting or deleting out/pic.png never alters step 1's picture!
	var p5 := tmp.path_join("freeze_views_proj")
	var ov5 := FreeMake.open_overlay(p5, "ov_v5")
	var img_red := Image.create(4, 4, false, Image.FORMAT_RGBA8); img_red.fill(Color(1.0, 0.0, 0.0, 1.0))
	var img_blue := Image.create(4, 4, false, Image.FORMAT_RGBA8); img_blue.fill(Color(0.0, 0.0, 1.0, 1.0))
	# The snapshots keep the original PNGs. Opaque pictures travel to the model as JPEGs.
	var b64_red := Marshalls.raw_to_base64(img_red.save_jpg_to_buffer(0.9))
	var b64_blue := Marshalls.raw_to_base64(img_blue.save_jpg_to_buffer(0.9))
	BoxIO.write_regular_bytes(ov5.upper, "out/pic.png", img_red.save_png_to_buffer())
	var st5 := {"n": 0, "step1_still_red_after_repaint_and_delete": false, "step2_is_blue": false}
	var ask_v5 := func(_s: String, wt: Array, _tl: Array) -> Dictionary:
		st5.n += 1
		if st5.n == 1:
			return {"provider": "mock", "raw_items": [], "messages": [], "tool_calls": [{"id": "v1", "name": "view_images", "arguments": {"paths": ["out/pic.png"]}}]}
		if st5.n == 2:
			# Repaint out/pic.png to BLUE and view again!
			BoxIO.write_regular_bytes(ov5.upper, "out/pic.png", img_blue.save_png_to_buffer())
			return {"provider": "mock", "raw_items": [], "messages": [], "tool_calls": [{"id": "v2", "name": "view_images", "arguments": {"paths": ["out/pic.png"]}}]}
		if st5.n == 3:
			# Delete out/pic.png completely before the next request builds wire_turns!
			DirAccess.remove_absolute(str(ov5.upper).path_join("out/pic.png"))
			return {"provider": "mock", "raw_items": [], "messages": [], "tool_calls": [{"id": "v3", "name": "write_file", "arguments": {"path": "note.txt", "content": "deleted pic\n"}}]}
		# Inspect wire_turns at step 4: step 1 MUST still be RED, step 2 MUST still be BLUE!
		var seen_imgs := []
		for t in wt:
			if str(t.get("role", "")) == "tool_results":
				for tr in t.get("results", []):
					for im in tr.get("images", []):
						seen_imgs.append(str(im.get("data", "")))
		if seen_imgs.size() == 2:
			st5.step1_still_red_after_repaint_and_delete = (seen_imgs[0] == b64_red)
			st5.step2_is_blue = (seen_imgs[1] == b64_blue)
		return {"provider": "mock", "raw_items": [], "messages": [], "tool_calls": [{"id": "v4", "name": "ask_user", "arguments": {"question": "Compare red vs blue?"}}]}
	var r5 := await FreeMake.run_turn(host, p5, ov5, "Compare before and after.", {
		"ask_tools": ask_v5, "internet": false, "tools_summary": "godot (4.8)"
	})
	_check(r5.ok and st5.step1_still_red_after_repaint_and_delete and st5.step2_is_blue, "022 #5: viewed pictures frozen in chat/views/ stay immutable across repaint and deletion")
	_check(r5.images.size() == 2
		and FileAccess.get_file_as_bytes(r5.images[0].path) == img_red.save_png_to_buffer()
		and FileAccess.get_file_as_bytes(r5.images[1].path) == img_blue.save_png_to_buffer(),
		"Both original PNGs survive repaint and deletion in chat/views/")
	FreeMake.discard_overlay(ov5)

	# 8) Dead private display detected via Sandbox.is_display_alive!
	var disp := await Sandbox.start_private_display(host)
	_check(disp.ok and Sandbox.is_display_alive(disp), "022 #8: live private display reports is_display_alive=true")
	if disp.ok:
		var kill_pid := int(disp.pid)
		OS.execute("/usr/bin/kill", ["-9", str(kill_pid)])
		var lp_file := str(disp.tmp_dir).path_join("leader.pid")
		if FileAccess.file_exists(lp_file):
			var lpid := FileAccess.get_file_as_string(lp_file).strip_edges()
			if lpid.is_valid_int(): OS.execute("/usr/bin/kill", ["-9", "--", "-" + lpid])
		var dl := Time.get_ticks_msec() + 1500
		while Sandbox.is_display_alive(disp) and Time.get_ticks_msec() < dl:
			OS.delay_msec(20)
			await process_frame
		_check(not Sandbox.is_display_alive(disp), "022 #8: killed private display reports is_display_alive=false so ensure_display restarts it")
		Sandbox.stop_private_display(disp)

func _unanswered(rows: Array) -> Array:
	var open_ids := {}
	for item in PlanProtocol._build_input_items(FreeMake._build_wire_turns(rows)):
		if item.get("type") == "function_call": open_ids[item.call_id] = true
		elif item.get("type") == "function_call_output": open_ids.erase(item.call_id)
	return open_ids.keys()

# Stop during a tool call saves a result for every call, and a chat cut off by a
# crash before results were written is still sent with every call answered.
func test_stop_answers_every_tool_call(host: Node, tmp: String) -> void:
	var proj := tmp.path_join("stop_calls_proj")
	var ov := FreeMake.open_overlay(proj, "stop_calls")
	var argvs := [["/usr/bin/echo", "first done"], ["/usr/bin/sleep", "60"], ["/usr/bin/echo", "never"]]
	var stop := {"at": 0}
	var ask := func(_s: String, _t: Array, _tl: Array) -> Dictionary:
		var raw := []
		var calls := []
		for i in argvs.size():
			raw.append({"type": "function_call", "call_id": "c%d" % i, "name": "run", "arguments": JSON.stringify({"argv": argvs[i]})})
			calls.append({"id": "c%d" % i, "name": "run", "arguments": {"argv": argvs[i]}})
		return {"provider": "openai", "raw_items": raw, "messages": [], "tool_calls": calls}
	var r := await FreeMake.run_turn(host, proj, ov, "Go.", {
		"ask_tools": ask, "internet": false, "tools_summary": "godot (4.8)",
		"notify": func(m: String): if "sleep" in m: stop.at = Time.get_ticks_msec() + 500,
		"cancelled": func() -> bool: return stop.at > 0 and Time.get_ticks_msec() > stop.at
	})
	_check(r.get("cancelled", false), "stop calls: turn stopped")
	var rows := FreeMake.load_chat(proj)
	var res_rows := rows.filter(func(x): return x.role == "tool_results")
	_check(res_rows.size() == 1 and res_rows[0].results.map(func(x): return x.call_id) == ["c0", "c1", "c2"], "stop calls: saved one result per call")
	if res_rows.size() == 1 and res_rows[0].results.size() == 3:
		var saved: Array = res_rows[0].results
		_check("first done" in saved[0].output and not saved[0].is_error, "stop calls: completed output kept")
		_check("Stopped by user" in saved[1].output and "Cancelled by user before execution" in saved[2].output, "stop calls: interrupted and skipped calls are marked")
	rows.append({"role": "user", "text": "continue"})
	_check(_unanswered(rows).is_empty(), "stop calls: next request answers every call")
	_check(_unanswered(rows.filter(func(x): return x.role != "tool_results")).is_empty(), "stop calls: chat with lost results is still answered")
	FreeMake.discard_overlay(ov)

func test_hanging_project_never_blocks_index(host: Node, tmp: String) -> void:
	var game := tmp.path_join("hang_game")
	DirAccess.make_dir_recursive_absolute(game)
	BoxIO.write_regular_text(game, "project.godot", "config_version=5\n[application]\nrun/main_scene=\"res://main.tscn\"\n")
	BoxIO.write_regular_text(game, "main.gd", "extends Node3D\nfunc _ready():\n\twhile true: pass\n")
	BoxIO.write_regular_text(game, "main.tscn", "[gd_scene load_steps=2 format=3]\n[ext_resource type=\"Script\" path=\"res://main.gd\" id=\"1\"]\n[node name=\"Main\" type=\"Node3D\"]\nscript = ExtResource(\"1\")\n[node name=\"Lamp\" type=\"Node3D\" parent=\".\"]\n")
	var t0 := Time.get_ticks_msec()
	var idx := await Index.index_project_sandboxed(host, game, "", [], {"timeout_ms": 3000})
	var took := Time.get_ticks_msec() - t0
	_check(took >= 3000 and took < 20000 and not idx.cancelled and idx.items.has("lamp"), "index: endless _ready() times out and still lists scene items")

# Rejected reference pictures and tool pictures over the limit are named, never dropped silently.
func test_missing_pictures_are_reported(host: Node, tmp: String) -> void:
	var proj := tmp.path_join("pics_proj")
	var ov := FreeMake.open_overlay(proj, "pics")
	var bad := tmp.path_join("fake_face.jpg")
	BoxIO.write_host_file_safe(bad, "not a jpeg".to_utf8_buffer())
	var img := Image.create(4, 4, false, Image.FORMAT_RGBA8)
	var paths := []
	for i in 12:
		paths.append("walk_%02d.png" % i)
		BoxIO.write_regular_bytes(ov.upper, paths[i], img.save_png_to_buffer())
	var st := {"turns": [], "status": []}
	var ask := func(_s: String, turns: Array, _tl: Array) -> Dictionary:
		st.turns.append(turns)
		if st.turns.size() == 1: return {"provider": "mock", "tool_calls": [{"id": "v", "name": "view_images", "arguments": {"paths": paths}}]}
		return {"provider": "mock", "tool_calls": [{"id": "q", "name": "ask_user", "arguments": {"question": "ok?"}}]}
	var opts := {
		"ask_tools": ask, "attachments": [bad], "internet": false, "tools_summary": "godot (4.8)",
		"notify": func(m: String): st.status.append(m)
	}
	_check((await FreeMake.run_turn(host, proj, ov, "Match this face.", opts)).ok, "pictures: turn finished")
	var shown := str(FreeMake.load_chat(proj)[0].display_text)
	_check("fake_face.jpg" in shown and "rejected" in shown, "pictures: chat names the rejected reference picture")
	_check(st.status.any(func(m): return "fake_face.jpg" in m), "pictures: status names the rejected reference picture")
	_check("fake_face.jpg" in str(st.turns[0][-1].text), "pictures: model is told about the rejected reference picture")
	var res: Dictionary = st.turns[1][-1].results[0]
	_check(res.images.size() == FreeMake.MAX_CONTEXT_IMAGES, "pictures: newest pictures sent")
	for i in 12:
		_check((("Picture not sent: Image from /work: " + paths[i]) in str(res.output)) == (i < 4), "pictures: %s reported correctly" % paths[i])
	var prompts := []
	await FreeMake.run_turn(host, proj, ov, "Again.", {
		"ask": func(_s: String, p: String, _i: Array) -> Dictionary: prompts.append(p); return {"raw": "ok"},
		"skip_auto_check": true, "internet": false, "tools_summary": "godot (4.8)"
	})
	_check("Picture not sent: Image from /work: walk_00.png" in str(prompts[0]), "pictures: text-only models get the same note")
	FreeMake.discard_overlay(ov)

func test_active_overlay_survives_reopen(tmp: String) -> void:
	var proj := tmp.path_join("resume_proj")
	_check(FreeMake.resume_overlay(proj).is_empty(), "resume: nothing to resume in a new project")
	var ov := FreeMake.open_overlay(proj)
	BoxIO.write_regular_text(ov.upper, "a.txt", "mine")
	var other := FreeMake.open_overlay(proj, "other")
	BoxIO.write_regular_text(other.upper, "a.txt", "theirs")
	_check(FreeMake.apply_overlay(proj, other, "Other").ok and FreeMake.resume_overlay(proj).get("id", "") == ov.id, "resume: applying another overlay keeps the active one")
	var again := FreeMake.open_overlay(proj)
	_check(again.id == ov.id and FileAccess.get_file_as_string(str(again.upper).path_join("a.txt")) == "mine", "resume: same unapplied files after reopening")
	_check(FreeMake.apply_overlay(proj, again, "Mine").get("clash", false), "resume: clash detection keeps the original starting revision")
	FreeMake.discard_overlay(again)
	_check(FreeMake.resume_overlay(proj).is_empty() and not DirAccess.dir_exists_absolute(ov.dir), "resume: discard clears the active overlay")

func _png(color: Color) -> PackedByteArray:
	var img := Image.create(4, 4, false, Image.FORMAT_RGBA8)
	img.fill(color)
	return img.save_png_to_buffer()

# Stop during tool probing or "Inspecting workspace..." keeps the typed text and pictures in the chat.
func test_early_stop_keeps_message(host: Node, tmp: String) -> void:
	var face := tmp.path_join("face.png")
	BoxIO.write_host_file_safe(face, _png(Color.RED))
	for phase in ["probe", "inspect"]:
		var proj := tmp.path_join("early_stop_" + phase)
		var ov := FreeMake.open_overlay(proj, "early")
		var st := {"stop": false, "asked": 0, "turns": []}
		var ask := func(_s: String, turns: Array, _tl: Array) -> Dictionary:
			st.asked += 1
			st.turns = turns
			return {"provider": "mock", "tool_calls": [{"id": "q", "name": "ask_user", "arguments": {"question": "ok?"}}]}
		var opts := {
			"ask_tools": ask, "attachments": [face], "internet": false,
			"cancelled": func() -> bool: return st.stop
		}
		if phase == "probe":
			opts.on_chat = func(): st.stop = true
		else:
			opts.tools_summary = "godot (4.8)"
			opts.notify = func(m: String): if m.begins_with("Inspecting"): st.stop = true
		var r := await FreeMake.run_turn(host, proj, ov, "A long careful request.", opts)
		_check(r.get("cancelled", false) and st.asked == 0, "early stop (%s): stopped before the model was asked" % phase)
		var users := FreeMake.load_chat(proj).filter(func(x): return x.role == "user")
		_check(users.size() == 1 and str(users[0].display_text).begins_with("A long careful request."), "early stop (%s): typed message is in the chat" % phase)
		st.stop = false
		await FreeMake.run_turn(host, proj, ov, "continue", {"ask_tools": ask, "internet": false, "tools_summary": "godot (4.8)"})
		var sent: Array = st.turns.filter(func(x): return x.role == "user")
		_check(sent.size() == 2 and "A long careful request." in str(sent[0].text) and sent[0].get("images", []).size() == 1, "early stop (%s): next request still carries the message and its picture" % phase)
		_check(sent.size() == 2 and "continue" in str(sent[1].text) and "Workspace state:" in str(sent[1].text), "early stop (%s): next request has the workspace state" % phase)
		FreeMake.discard_overlay(ov)

# Every sent view keeps its own picture, also after the overlay is gone.
func test_sent_views_stay_separate(host: Node, tmp: String) -> void:
	var proj := tmp.path_join("sent_views")
	var views := []
	for color in [Color.RED, Color.BLUE]:
		var img := Image.create(4, 4, false, Image.FORMAT_RGB8)
		img.fill(color)
		views.append(img.save_jpg_to_buffer())
	var st := {"turns": []}
	var ask := func(_s: String, turns: Array, _tl: Array) -> Dictionary:
		st.turns = turns
		return {"provider": "mock", "tool_calls": [{"id": "q%d" % turns.size(), "name": "ask_user", "arguments": {"question": "ok?"}}]}
	for i in 3:
		var ov := FreeMake.open_overlay(proj)
		var opts := {"ask_tools": ask, "internet": false, "tools_summary": "godot (4.8)"}
		if i < 2: opts.sent_view = {"jpg_bytes": views[i], "camera": {"yaw": i * 90}}
		await FreeMake.run_turn(host, proj, ov, "Look %d" % i, opts)
		if i > 0: FreeMake.discard_overlay(ov)
	var sent: Array = st.turns.filter(func(x): return x.role == "user")
	_check(sent.size() == 3, "sent views: three user turns")
	for i in 2:
		var imgs: Array = sent[i].get("images", [])
		_check(imgs.size() == 1 and imgs[0].data == Marshalls.raw_to_base64(views[i]) and ("yaw=%d," % (i * 90)) in str(imgs[0].label), "sent views: turn %d keeps its own picture and angle after Discard" % i)

func test_standalone_scene_view(host: Node, tmp: String) -> void:
	var game := tmp.path_join("standalone_game")
	DirAccess.make_dir_recursive_absolute(game)
	BoxIO.write_regular_text(game, "project.godot", "config_version=5\n[rendering]\nrenderer/rendering_method=\"gl_compatibility\"\n")
	BoxIO.write_regular_text(game, "hero.tscn", "[gd_scene load_steps=2 format=3]\n[sub_resource type=\"BoxMesh\" id=\"1\"]\n[node name=\"Hero\" type=\"MeshInstance3D\"]\nmesh = SubResource(\"1\")\n")
	var rv := await Index.render_view(host, {"game_dir": game, "out_dir": tmp.path_join("standalone_view"), "scene": "res://hero.tscn", "frames": 6, "seq_every": 2})
	_check(rv.ok and rv.meta.get("scene", "") == "res://hero.tscn" and rv.items.any(func(it): return it.name == "Hero"), "scene view: one scene renders before the project has a main scene: " + str(rv.error))
	_check(rv.sequence.size() == 2 and rv.sequence_images.size() == 2, "scene view: picture sequence is returned")

# On a busy computer the display may accept only the first frame, drawn from the
# game's own camera. The picture must still show the requested angle.
func test_view_is_current_when_display_stops_drawing(host: Node, tmp: String) -> void:
	var game := tmp.path_join("stale_game")
	DirAccess.make_dir_recursive_absolute(game)
	BoxIO.write_regular_text(game, "project.godot", "config_version=5\n[application]\nrun/main_scene=\"res://main.tscn\"\n[rendering]\nrenderer/rendering_method=\"gl_compatibility\"\n")
	BoxIO.write_regular_text(game, "main.tscn", "[gd_scene load_steps=2 format=3]\n[ext_resource type=\"Script\" path=\"res://main.gd\" id=\"1\"]\n[node name=\"Main\" type=\"Node3D\"]\nscript = ExtResource(\"1\")\n")
	BoxIO.write_regular_text(game, "main.gd", """extends Node3D
func _ready():
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = Color.RED
	var hero := MeshInstance3D.new()
	hero.name = "Hero"
	hero.mesh = BoxMesh.new()
	hero.material_override = mat
	add_child(hero)
	var cam := Camera3D.new()
	cam.position = Vector3(0, 0, 50)
	cam.rotation_degrees.y = 180 # looks away from Hero
	add_child(cam)
	cam.current = true
	await RenderingServer.frame_post_draw
	RenderingServer.render_loop_enabled = false
""")
	var rv := await Index.render_view(host, {"game_dir": game, "out_dir": tmp.path_join("stale_view"), "frames": 6, "seq_every": 2})
	var heroes: Array = rv.items.filter(func(it): return it.name == "Hero" and it.has("screen_rect"))
	_check(rv.ok and heroes.size() == 1 and rv.sequence_images.size() == 2, "stale view: rendered with Hero's click box: " + str(rv.error))
	if heroes.size() != 1: return
	var r: Array = heroes[0].screen_rect
	for bytes in [rv.png_bytes] + rv.sequence_images.map(func(x): return x.bytes):
		var img := Image.new()
		img.load_png_from_buffer(bytes)
		var c := img.get_pixel(r[0] + r[2] / 2, r[1] + r[3] / 2)
		_check(c.r > 0.8 and c.g < 0.2 and c.b < 0.2, "stale view: Hero is drawn inside its click box, got %s" % c)

# A program named godot stuck in a graphics driver wait is stopped alone; one that
# only sleeps for longer, and the rest of the command, keep running.
func test_frozen_vulkan_game_is_stopped(host: Node, tmp: String) -> void:
	if not DirAccess.dir_exists_absolute("/dev/dri") or not Sandbox.has_cgroup_memory(): return
	var game := tmp.path_join("freeze_game")
	DirAccess.make_dir_recursive_absolute(game)
	BoxIO.write_regular_text(game, "wait.py", """
import array, fcntl, glob, struct, sys, time
open('/proc/self/comm', 'w').write('godot')
if sys.argv[1] == 'sleep':
    time.sleep(38)
    print('SLEEPER_DONE', flush=True)
    sys.exit()
dev = open(sorted(glob.glob('/dev/dri/renderD*'))[0], 'rb+', buffering=0)
made = bytearray(8)
fcntl.ioctl(dev, 0xC00864BF, made)
handles = array.array('I', [struct.unpack('II', made)[0]])
print('GAME_STARTED', flush=True)
fcntl.ioctl(dev, 0xC02064C3, bytearray(struct.pack('QqIIII', handles.buffer_info()[0], 2**62, 1, 2, 0, 0)))
print('GAME_ENDED', flush=True)
""")
	var r := await Sandbox.run_command(host, {
		"argv": ["bash", "-c", "python3 wait.py sleep & python3 wait.py freeze; echo COMMAND_WENT_ON; wait"],
		"game_ro_dir": game, "gpu": true, "timeout_ms": 60000
	})
	var out := str(r.output)
	_check(r.get("froze", false) and not r.ok and not r.oom and r.error == "froze: no processor time for 30 s; stopped", "freeze: reported as a freeze, got: %s %s" % [str(r.error), out.right(400)])
	_check("GAME_STARTED" in out and not "GAME_ENDED" in out and "--rendering-method gl_compatibility avoids this freeze." in out, "freeze: output so far is kept and says how to avoid it")
	_check("COMMAND_WENT_ON" in out and "SLEEPER_DONE" in out, "freeze: only the frozen program is stopped")
