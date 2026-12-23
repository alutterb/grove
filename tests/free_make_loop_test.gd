extends SceneTree
## Native tool-calling loop, OpenAI Responses API tools/compaction, RFC 8259
## JSON body escaping, long-build compaction, HTTP 400 recovery, and 022.msg
## multi-hour build resilience regression suite.

const BoxIO = preload("res://addons/grove/box_io.gd")
const Sandbox = preload("res://addons/grove/sandbox.gd")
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
	var host := Node.new()
	root.add_child(host)
	var tmp := OS.get_temp_dir().path_join("grove-fm-loop-test-%d" % OS.get_process_id())
	Sandbox.remove_tree(tmp)
	DirAccess.make_dir_recursive_absolute(tmp)

	await test_native_tool_loop_60_plus_steps_and_reasoning(host, tmp)
	await test_openai_responses_native_tools_and_encrypted_reasoning(host, tmp)
	await test_json_body_control_chars_and_broken_utf8(host, tmp)
	await test_long_build_compaction_and_400_recovery(host, tmp)
	await test_024_policy_refusal_pauses_verbatim(host, tmp)
	await test_025_venice_and_astra_mid_build_switching(host, tmp)
	await test_022_long_build_resilience(host, tmp)

	Sandbox.remove_tree(tmp)
	host.queue_free()
	await process_frame
	if failures == 0:
		print("PASS free_make_loop_test: %d checks, 0 failures" % checks)
		quit(0)
	else:
		printerr("FAILED free_make_loop_test: %d checks, %d failures" % [checks, failures])
		quit(1)

# 019.msg: Native tool-calling stand-in over 64 steps proving:
# 1) Real tools (run, write_file, view_images, ask_user, finish) with unmodified provider reasoning/signatures.
# 2) Bare reply without tool call never ends the turn ("You have not called finish; go on.").
# 3) finish ALWAYS imports and starts the game in bwrap (even when files were written by model run commands!).
# 4) 15-minute connection cut preserves every finished item (reasoning + finished tool calls) and continues.
# 5) Working folders (.tools/, .pylibs/) collapse into working_summary instead of listing file by file.
# 6) A file >64 MiB does not block Apply without a clear confirm path, and exports cleanly via streaming copy.
func test_native_tool_loop_60_plus_steps_and_reasoning(host: Node, tmp: String) -> void:
	var proj := tmp.path_join("native_64_proj")
	var ov := FreeMake.open_overlay(proj, "native_64_ov")
	var dirs: Dictionary = ov.dirs
	var ref_pic := tmp.path_join("native_ref.png")
	var rimg := Image.create(8, 8, false, Image.FORMAT_RGBA8)
	rimg.fill(Color.GOLD)
	BoxIO.write_host_file_safe(ref_pic, rimg.save_png_to_buffer())

	var st := {
		"n": 0,
		"reasoning_preserved_all": true,
		"saw_nudge_count": 0,
		"saw_finish_reject_missing": false,
		"saw_finish_reject_broken_run": false,
		"saw_cut_kept": false,
		"saw_log_file_ref": false,
		"saw_view_image_bytes": false,
		"saw_ref_image_last": false,
		"max_tool_images_seen": 0,
		"expected_sigs": []
	}

	var valid_gd := "extends Node3D\nfunc _ready():\n\tvar b := MeshInstance3D.new()\n\tb.name = \"Lantern\"\n\tb.mesh = BoxMesh.new()\n\tadd_child(b)\n"
	var valid_tscn := "[gd_scene load_steps=2 format=3]\n[ext_resource type=\"Script\" path=\"res://scenes/main.gd\" id=\"1\"]\n[node name=\"Main\" type=\"Node3D\"]\nscript = ExtResource(\"1\")\n"

	var ask_tools := func(_sys: String, wire_turns: Array, tools: Array) -> Dictionary:
		st.n += 1
		if st.n == 1:
			var tnames: Array = tools.map(func(t): return str(t.name))
			_check("run" in tnames and "write_file" in tnames and "view_images" in tnames and "ask_user" in tnames and "finish" in tnames, "019: all 5 native tools declared to provider")
		# Verify EVERY prior reasoning signature came back 100% UNCHANGED in raw_items!
		var seen_sigs := {}
		var tool_imgs_this_call := 0
		for wt in wire_turns:
			if str(wt.get("role", "")) == "assistant" and wt.get("raw_items") is Array:
				for item in wt.raw_items:
					if item is Dictionary and item.has("signature"):
						seen_sigs[str(item.signature)] = true
					elif item is Dictionary and item.has("encrypted_content"):
						seen_sigs[str(item.encrypted_content)] = true
			elif str(wt.get("role", "")) == "user":
				for im in wt.get("images", []):
					if "reference picture" in str(im.get("label", "")).to_lower():
						st.saw_ref_image_last = true
			elif str(wt.get("role", "")) == "tool_results":
				for tr in wt.get("results", []):
					tool_imgs_this_call += tr.get("images", []).size()
		st.max_tool_images_seen = maxi(int(st.max_tool_images_seen), tool_imgs_this_call)
		for esig in st.expected_sigs:
			if not seen_sigs.has(esig):
				st.reasoning_preserved_all = false

		var last_turn: Dictionary = wire_turns[-1] if not wire_turns.is_empty() else {}
		if str(last_turn.get("role", "")) == "user" and "not called finish" in str(last_turn.get("text", "")).to_lower():
			st.saw_nudge_count += 1
		if str(last_turn.get("role", "")) == "tool_results":
			for tr in last_turn.get("results", []):
				var out_s := str(tr.get("output", ""))
				if str(tr.get("name", "")) == "finish" and bool(tr.get("is_error", false)):
					if "main.tscn" in out_s or "could not load" in out_s.to_lower() or "boot" in out_s.to_lower() or "no application/run/main_scene" in out_s.to_lower():
						if st.n <= 6: st.saw_finish_reject_missing = true
						else: st.saw_finish_reject_broken_run = true
				if ".grove_logs/cmd_" in out_s:
					st.saw_log_file_ref = true
				if str(tr.get("name", "")) == "view_images" and tr.get("images") is Array and not tr.images.is_empty():
					st.saw_view_image_bytes = true

		var sig := "sig_step_%d" % st.n
		var reason_item := {"type": "thinking", "thinking": "Plan for step %d" % st.n, "signature": sig}

		if st.n == 1:
			st.expected_sigs.append(sig)
			var calls := [
				{"id": "c1a", "name": "write_file", "arguments": {"path": "project.godot", "content": "config_version=5\n[application]\nconfig/name=\"Native64\"\nrun/main_scene=\"res://scenes/main.tscn\"\n[rendering]\nrenderer/rendering_method=\"gl_compatibility\"\n"}},
				{"id": "c1b", "name": "run", "arguments": {"argv": ["/usr/bin/python3", "-c", "import os; os.makedirs('.tools', exist_ok=True); os.makedirs('.pylibs', exist_ok=True); open('.tools/helper.py','w').write('# tool\\n'); open('.pylibs/lib.py','w').write('# lib\\n'); print('created working dirs')"]}}
			]
			return {"provider": "mock", "raw_items": [reason_item, {"type": "text", "text": "Setting up project."}], "messages": ["Setting up project."], "tool_calls": calls}

		if st.n == 2:
			# Bare text reply with NO tool call — must NOT end the turn!
			var enc := "enc_step_2"
			st.expected_sigs.append(enc)
			return {"provider": "mock", "raw_items": [{"type": "reasoning", "id": "rs_2", "encrypted_content": enc}, {"type": "message", "text": "Still working, not done yet."}], "messages": ["Still working, not done yet."], "tool_calls": []}

		if st.n == 3:
			# Premature finish BEFORE main.tscn exists -> Grove MUST reject finish!
			st.expected_sigs.append(sig)
			return {"provider": "mock", "raw_items": [reason_item], "messages": [], "tool_calls": [{"id": "c3", "name": "finish", "arguments": {"summary": "Too early."}}]}

		if st.n == 4:
			# Simulated 15-minute connection cut AFTER finishing reasoning + one write_file!
			st.expected_sigs.append(sig)
			return {
				"error": "Connection dropped after 15 minutes.",
				"retryable": true,
				"incomplete": true,
				"provider": "mock",
				"raw_items": [reason_item, {"type": "text", "text": "Started before cut."}],
				"messages": ["Started before cut."],
				"tool_calls": [{"id": "c4", "name": "write_file", "arguments": {"path": "scenes/kept_before_cut.gd", "content": "extends Node\n"}}]
			}

		if st.n == 5:
			st.saw_cut_kept = seen_sigs.has("sig_step_4") and FileAccess.file_exists(str(ov.upper).path_join("scenes/kept_before_cut.gd"))
			st.expected_sigs.append(sig)
			# Write main.tscn + main.gd + a real PNG via a model `run` command AND print >25 KiB output!
			var py_build := "import os, struct, zlib\nos.makedirs('scenes', exist_ok=True); os.makedirs('out', exist_ok=True)\n" + \
				"open('scenes/main.gd','w').write(%s)\nopen('scenes/main.tscn','w').write(%s)\n" % [JSON.stringify(valid_gd), JSON.stringify(valid_tscn)] + \
				"def png_chunk(t, d): return struct.pack('>I', len(d)) + t + d + struct.pack('>I', zlib.crc32(t + d) & 0xffffffff)\n" + \
				"raw = b'\\x00' + b'\\xff\\x00\\x00\\xff' * 4\n" + \
				"ihdr = struct.pack('>IIBBBBB', 4, 1, 8, 6, 0, 0, 0)\n" + \
				"data = b'\\x89PNG\\r\\n\\x1a\\n' + png_chunk(b'IHDR', ihdr) + png_chunk(b'IDAT', zlib.compress(raw)) + png_chunk(b'IEND', b'')\n" + \
				"for k in range(10): open(f'out/shot_{k:02d}.png', 'wb').write(data)\n" + \
				"print('LOG_LINE_' + 'x' * 30000)\n"
			return {"provider": "mock", "raw_items": [reason_item], "messages": [], "tool_calls": [{"id": "c5", "name": "run", "arguments": {"argv": ["/usr/bin/python3", "-c", py_build]}}]}

		if st.n == 6:
			st.expected_sigs.append(sig)
			return {"provider": "mock", "raw_items": [reason_item], "messages": [], "tool_calls": [{"id": "c6", "name": "view_images", "arguments": {"paths": ["out/shot_00.png", "out/shot_01.png"]}}]}

		if st.n >= 7 and st.n <= 61:
			st.expected_sigs.append(sig)
			if st.n == 30:
				# Second bare prose reply mid-run!
				return {"provider": "mock", "raw_items": [reason_item], "messages": ["Halfway checkpoint, continuing."], "tool_calls": []}
			if st.n >= 10 and st.n <= 18:
				# Inspect 9 more images so total > MAX_CONTEXT_IMAGES (8), testing image cap!
				return {"provider": "mock", "raw_items": [reason_item], "messages": [], "tool_calls": [{"id": "cv_%d" % st.n, "name": "view_images", "arguments": {"paths": ["out/shot_%02d.png" % (st.n - 10)]}}]}
			# Fast write_file tweaks to exercise 60+ genuine tool-call steps quickly!
			return {"provider": "mock", "raw_items": [reason_item], "messages": [], "tool_calls": [{"id": "cw_%d" % st.n, "name": "write_file", "arguments": {"path": "notes/step.txt", "content": "step %d\n" % st.n}}]}

		if st.n == 62:
			# Break scenes/main.gd via model's own `run` command (NOT write_file!), then try finish!
			st.expected_sigs.append(sig)
			return {"provider": "mock", "raw_items": [reason_item], "messages": [], "tool_calls": [
				{"id": "c62a", "name": "run", "arguments": {"argv": ["/usr/bin/python3", "-c", "open('scenes/main.gd','w').write('extends Node3D\\nfunc _ready():\\n\\tthis is broken syntax !!!\\n')"]}},
				{"id": "c62b", "name": "finish", "arguments": {"summary": "Should be caught!"}}
			]}

		if st.n == 63:
			# Fix scenes/main.gd via model's own `run` command, then call finish!
			st.expected_sigs.append(sig)
			return {"provider": "mock", "raw_items": [reason_item], "messages": ["Fixed script and ready."], "tool_calls": [
				{"id": "c63a", "name": "run", "arguments": {"argv": ["/usr/bin/python3", "-c", "open('scenes/main.gd','w').write(%s)" % JSON.stringify(valid_gd)]}},
				{"id": "c63b", "name": "finish", "arguments": {"summary": "Built 63-step native-tool game."}}
			]}

		return {"provider": "mock", "raw_items": [reason_item], "messages": [], "tool_calls": [{"id": "c_end", "name": "finish", "arguments": {"summary": "Done."}}]}

	var r := await FreeMake.run_turn(host, proj, ov, "Build a full 3D lantern scene.", {
		"ask_tools": ask_tools,
		"attachments": [ref_pic],
		"internet": false,
		"skip_default_python": true,
		"tools_summary": "godot (4.8), python3",
		"wait_fn": func(_s: int, _r: String) -> bool: return true
	})
	_check(r.ok and int(r.steps) >= 60, "019: native tool loop completed %d steps (>= 60) cleanly: %s" % [int(r.get("steps", 0)), str(r.get("error", ""))])
	_check(st.reasoning_preserved_all, "019: EVERY prior reasoning signature / encrypted_content echoed back UNCHANGED across all %d steps" % int(r.get("steps", 0)))
	_check(st.saw_nudge_count == 2, "019: bare text replies without tool call never ended turn (nudged %d times)" % st.saw_nudge_count)
	_check(st.saw_finish_reject_missing and st.saw_finish_reject_broken_run, "019: finish ALWAYS verified import+boot (rejected missing scene AND rejected broken file written by run command)")
	_check(st.saw_cut_kept, "019: 15-minute connection cut preserved finished reasoning + finished write_file and continued")
	_check(st.saw_log_file_ref and st.saw_view_image_bytes, "019: long output linked to .grove_logs/ file and view_images returned real image bytes")
	_check(st.saw_ref_image_last and st.max_tool_images_seen <= FreeMake.MAX_CONTEXT_IMAGES, "019: reference pictures always kept while tool images capped at %d (max seen=%d)" % [FreeMake.MAX_CONTEXT_IMAGES, st.max_tool_images_seen])

	# Working folders (.tools/, .pylibs/) collapsed into working_summary, NOT listed one by one!
	_check(not (".tools/helper.py" in r.diff.selected_changed) and not (".tools/helper.py" in r.diff.other_changed), "019: .tools/helper.py not listed one by one in game changes")
	_check(not (".pylibs/lib.py" in r.diff.selected_changed) and not (".pylibs/lib.py" in r.diff.other_changed), "019: .pylibs/lib.py not listed one by one in game changes")
	_check(".tools/ (1 file)" in r.diff.working_summary and ".pylibs/ (1 file)" in r.diff.working_summary, "019: working folders collapsed cleanly into working_summary (got %s)" % str(r.diff.working_summary))

	# Test ask_user tool ends turn cleanly without verify_project!
	var ask_proj := tmp.path_join("native_ask_proj")
	var ask_ov := FreeMake.open_overlay(ask_proj, "native_ask_ov")
	var r_ask := await FreeMake.run_turn(host, ask_proj, ask_ov, "Add weather?", {
		"ask_tools": func(_s: String, _wt: Array, _tl: Array) -> Dictionary:
			return {"provider": "mock", "raw_items": [{"type": "thinking", "signature": "sig_ask"}], "messages": [], "tool_calls": [{"id": "qa1", "name": "ask_user", "arguments": {"question": "Rain or snow?"}}]},
		"internet": false, "skip_default_python": true, "tools_summary": "godot (4.8)"
	})
	_check(r_ask.ok and r_ask.get("asked_user", false) and r_ask.message == "Rain or snow?", "019: ask_user ends turn cleanly with question for user")
	FreeMake.discard_overlay(ask_ov)

	# Test one file over 64 MiB: clear confirm way on (not 'BLOCKED'), Apply succeeds with confirm, Export streams it cleanly!
	var mk_big := await Sandbox.run_command(host, {
		"argv": [Sandbox.PYTHON, "-c", "import os; os.makedirs('/work/assets', exist_ok=True); f = open('/work/assets/big_pack.bin', 'wb'); f.seek(66 * 1024 * 1024 - 1); f.write(b'Z'); f.close()"],
		"base_dir": dirs.game, "overlay_upper": ov.upper, "overlay_work": ov.work, "use_cgroup": false
	})
	_check(mk_big.ok, "019: created 66 MiB file inside overlay")
	var app_ask := FreeMake.apply_overlay(proj, ov, "Big asset")
	_check(not app_ask.ok and app_ask.get("needs_confirm_large", false) and "Apply anyway" in str(app_ask.error), "019: >64 MiB file surfaces clear confirm prompt instead of hard block")
	var app_ok := FreeMake.apply_overlay(proj, ov, "Big asset confirmed", {"allow_large_files": true})
	_check(app_ok.ok and FileAccess.file_exists(str(dirs.game).path_join("assets/big_pack.bin")), "019: confirmed Apply succeeds cleanly with >64 MiB file")
	var exp_big := tmp.path_join("native_64_export")
	var er := FreeMake.export_game(proj, exp_big, true)
	_check(er.ok and FileAccess.file_exists(exp_big.path_join("game/assets/big_pack.bin")) and not DirAccess.dir_exists_absolute(exp_big.path_join("game/.tools")), "019: Export streams >64 MiB file cleanly and excludes .tools/ working folder")
	Sandbox.remove_tree(exp_big)

class FakePlanTransport:
	extends RefCounted
	var calls := []
	var responses := []
	var _next_handle := {}
	func request(_node, url: String, headers: PackedStringArray, payload: String, _timeout := 0, _limit := -1, reader = null):
		calls.append({"url": url, "headers": headers, "payload": payload})
		var spec: Dictionary = responses.pop_front() if not responses.is_empty() else {"result": HTTPRequest.RESULT_SUCCESS, "status": 200, "sse": ""}
		if reader and spec.has("sse"):
			for ln in str(spec.sse).split("\n"):
				reader.line(ln.trim_suffix("\r"))
		return [int(spec.get("result", HTTPRequest.RESULT_SUCCESS)), int(spec.get("status", 200)), PackedStringArray(), str(spec.get("body", "")).to_utf8_buffer()]

# 020.msg: OpenAI/ChatGPT Responses API native tools + encrypted reasoning round-trip,
# function_call-only replies without output_text, and mid-stream cut item preservation.
func test_openai_responses_native_tools_and_encrypted_reasoning(host: Node, _tmp: String) -> void:
	# 1) Model.supports_free_tools() enables native tools for ChatGPT plan, Claude, and Gemini (not Ollama/GGUF).
	var m := Model.new()
	_check(m.supports_free_tools() == false, "020: supports_free_tools is false for default local model")
	m.api_provider = "claude"
	_check(m.supports_free_tools() == true, "020: supports_free_tools is true for Claude")
	m.api_provider = "gemini"
	_check(m.supports_free_tools() == true, "020: supports_free_tools is true for Gemini")
	m.api_provider = ""
	m.plan_account.enabled = true
	_check(m.supports_free_tools() == true, "020: supports_free_tools is true for ChatGPT sign-in")
	m.free()

	# 2) PlanProtocol.request_tools matches Responses API shape (strict:true, additionalProperties:false, include encrypted reasoning).
	var req1 := PlanProtocol.request_tools("gpt-6.3-astra", "Build a game.", [{"role": "user", "text": "Make a cabin."}], FreeMake.TOOLS, "high")
	_check(req1.store == false and req1.stream == true and req1.get("include", []) == ["reasoning.encrypted_content"], "020: request_tools sets store:false, stream:true, include:[reasoning.encrypted_content]")
	_check(req1.get("reasoning", {}).get("effort", "") == "high" and req1.get("reasoning", {}).get("summary", "") == "auto", "020: request_tools passes reasoning effort + summary")
	var all_strict: bool = req1.get("tools", []).size() == FreeMake.TOOLS.size()
	for t in req1.get("tools", []):
		if str(t.get("type", "")) != "function" or not bool(t.get("strict", false)) or t.get("parameters", {}).get("additionalProperties", true) != false:
			all_strict = false
	_check(all_strict, "020: every tool definition has type:function, strict:true, additionalProperties:false")

	# 3) function_call-only SSE reply (ZERO output_text!) succeeds cleanly instead of failing as cut short.
	var r_item := {"id": "rs_01", "type": "reasoning", "summary": [{"type": "summary_text", "text": "Planning cabin"}], "encrypted_content": "gAAAA_ENC_TOKEN_1"}
	var fc_item := {"id": "fc_01", "type": "function_call", "status": "completed", "call_id": "call_01", "name": "write_file", "arguments": "{\"path\":\"scenes/cabin.gd\",\"content\":\"extends Node3D\\n\"}"}
	var sse_fc_only := "\n".join([
		"data: " + JSON.stringify({"type": "response.output_item.added", "item": {"id": "rs_01", "type": "reasoning", "summary": []}}),
		"",
		"data: " + JSON.stringify({"type": "response.reasoning_summary_text.delta", "item_id": "rs_01", "delta": "Planning cabin"}),
		"",
		"data: " + JSON.stringify({"type": "response.output_item.done", "item": r_item}),
		"",
		"data: " + JSON.stringify({"type": "response.output_item.added", "item": {"id": "fc_01", "type": "function_call", "call_id": "call_01", "name": "write_file", "arguments": ""}}),
		"",
		"data: " + JSON.stringify({"type": "response.function_call_arguments.delta", "item_id": "fc_01", "delta": "{\"path\":\"scenes/cabin.gd\","}),
		"",
		"data: " + JSON.stringify({"type": "response.function_call_arguments.done", "item_id": "fc_01", "arguments": fc_item.arguments}),
		"",
		"data: " + JSON.stringify({"type": "response.output_item.done", "item": fc_item}),
		"",
		"data: " + JSON.stringify({"type": "response.completed", "response": {"status": "completed", "output": [r_item, fc_item]}}),
		"",
		"data: [DONE]",
		""
	])
	var done_fc := PlanProtocol.completion(sse_fc_only)
	_check(not done_fc.has("error") and str(done_fc.get("provider", "")) == "openai" and str(done_fc.get("raw", "")) == "", "020: function_call-only SSE reply with empty output_text succeeds cleanly")
	_check(done_fc.get("tool_calls", []).size() == 1 and str(done_fc.tool_calls[0].id) == "call_01" and str(done_fc.tool_calls[0].name) == "write_file" and str(done_fc.tool_calls[0].arguments.get("path", "")) == "scenes/cabin.gd", "020: function_call arguments parsed cleanly")
	_check(done_fc.get("raw_items", []).size() == 2 and str(done_fc.raw_items[0].get("encrypted_content", "")) == "gAAAA_ENC_TOKEN_1" and str(done_fc.raw_items[1].get("id", "")) == "fc_01", "020: raw_items preserve reasoning.encrypted_content and item IDs verbatim")

	# 4) Turn 2 echoes raw_items verbatim + appends function_call_output (including multimodal image output!).
	var tiny_png := Image.create(2, 2, false, Image.FORMAT_RGBA8)
	tiny_png.fill(Color.GOLD)
	var b64_png := Marshalls.raw_to_base64(tiny_png.save_png_to_buffer())
	var req2 := PlanProtocol.request_tools("gpt-6.3-astra", "Build a game.", [
		{"role": "user", "text": "Make a cabin."},
		{"role": "assistant", "provider": "openai", "text": "", "raw_items": done_fc.raw_items},
		{"role": "tool_results", "results": [
			{"call_id": "call_01", "name": "write_file", "output": "Wrote scenes/cabin.gd.", "is_error": false},
			{"call_id": "call_02", "name": "view_images", "output": "Loaded out/shot.png (2x2).", "is_error": false, "images": [{"mime_type": "image/png", "data": b64_png, "label": "Image from /work: out/shot.png"}]}
		]}
	], FreeMake.TOOLS, "high")
	_check(req2.input.size() == 5 and req2.input[1] == r_item and req2.input[2] == fc_item, "020: Turn 2 echoes reasoning (with encrypted_content & id) and function_call verbatim")
	_check(req2.input[3] == {"type": "function_call_output", "call_id": "call_01", "output": "Wrote scenes/cabin.gd."}, "020: plain text function_call_output formatted accurately")
	_check(str(req2.input[4].get("type", "")) == "function_call_output" and str(req2.input[4].get("call_id", "")) == "call_02" and req2.input[4].get("output") is Array and req2.input[4].output.any(func(p): return p is Dictionary and p.get("type") == "input_image" and ("data:image/png;base64," + b64_png) == str(p.get("image_url", ""))), "020: multimodal image function_call_output carries input_image data URL")

	# 5) Mid-stream cut (no response.completed) keeps finished reasoning + finished tool call, drops half-cut call!
	var r_cut := {"id": "rs_02", "type": "reasoning", "summary": [], "encrypted_content": "gAAAA_ENC_CUT"}
	var fc_done := {"id": "fc_02", "type": "function_call", "status": "completed", "call_id": "call_02", "name": "run", "arguments": "{\"argv\":[\"echo\",\"ok\"]}"}
	var sse_cut := "\n".join([
		"data: " + JSON.stringify({"type": "response.output_item.done", "item": r_cut}),
		"",
		"data: " + JSON.stringify({"type": "response.output_item.done", "item": fc_done}),
		"",
		"data: " + JSON.stringify({"type": "response.output_item.added", "item": {"id": "fc_03", "type": "function_call", "status": "in_progress", "call_id": "call_03", "name": "write_file", "arguments": ""}}),
		"",
		"data: " + JSON.stringify({"type": "response.function_call_arguments.delta", "item_id": "fc_03", "delta": "{\"path\":\"half.gd\""}),
		""
	])
	var cut_res := PlanProtocol.completion(sse_cut)
	_check(Store.is_retryable(cut_res) and cut_res.get("incomplete", false) == true, "020: mid-stream drop returns retryable incomplete error")
	_check(cut_res.get("raw_items", []).size() == 2 and str(cut_res.raw_items[0].get("encrypted_content", "")) == "gAAAA_ENC_CUT" and cut_res.get("tool_calls", []).size() == 1 and str(cut_res.tool_calls[0].id) == "call_02", "020: mid-stream drop keeps finished reasoning + finished tool call and drops half-cut call")

	# 6) response.incomplete with an incomplete function_call inside response.output filters out the incomplete call!
	var fc_half := {"id": "fc_04", "type": "function_call", "status": "incomplete", "call_id": "call_04", "name": "write_file", "arguments": "{\"path\":\"cut.gd\""}
	var sse_inc := "data: " + JSON.stringify({"type": "response.incomplete", "response": {"status": "incomplete", "incomplete_details": {"reason": "max_output_tokens"}, "output": [r_cut, fc_done, fc_half]}}) + "\n\n"
	var inc_res := PlanProtocol.completion(sse_inc)
	_check(Store.is_retryable(inc_res) and inc_res.get("raw_items", []).size() == 2 and inc_res.get("tool_calls", []).size() == 1 and str(inc_res.tool_calls[0].id) == "call_02", "020: response.incomplete keeps finished reasoning + finished call and filters out incomplete function_call")

	# 7) End-to-end ChatGPTPlan.ask_tools via FakePlanTransport (normal function_call-only + connection reset preserving finished items).
	var plan := ChatGPTPlan.new()
	var ft := FakePlanTransport.new()
	plan._transport = ft
	plan.enabled = true
	plan._client = "cli_test"
	plan.identity = "ChatGPT · test"
	plan._access = "tok_test"
	plan._scope = PlanProtocol.SCOPES
	plan._until = int(Time.get_unix_time_from_system()) + 3600
	plan.catalog = [{"slug": "gpt-6.3-astra", "label": "GPT-6.3 Astra"}]
	plan.selected = "gpt-6.3-astra"
	ft.responses = [
		{"result": HTTPRequest.RESULT_SUCCESS, "status": 200, "sse": sse_fc_only},
		{"result": HTTPRequest.RESULT_CONNECTION_ERROR, "status": 200, "sse": sse_cut}
	]
	var dummy_node := Model.new()
	host.add_child(dummy_node)
	var a1 := await plan.ask_tools(dummy_node, "Sys", [{"role": "user", "text": "Build."}], FreeMake.TOOLS, "high")
	_check(not a1.has("error") and a1.get("tool_calls", []).size() == 1 and str(a1.raw_items[0].get("encrypted_content", "")) == "gAAAA_ENC_TOKEN_1", "020: ChatGPTPlan.ask_tools returns function_call-only reply with encrypted_content intact")
	var sent_body: Variant = JSON.parse_string(str(ft.calls[0].payload))
	_check(str(ft.calls[0].url) == PlanProtocol.RESOURCE + "/responses" and sent_body is Dictionary and sent_body.get("include", []) == ["reasoning.encrypted_content"] and sent_body.get("tools", []).size() == FreeMake.TOOLS.size(), "020: ChatGPTPlan.ask_tools posts native tools + encrypted reasoning to /v1/responses")
	var a2 := await plan.ask_tools(dummy_node, "Sys", [{"role": "user", "text": "Continue."}], FreeMake.TOOLS, "high")
	_check(a2.has("error") and Store.is_retryable(a2) and a2.get("raw_items", []).size() == 2 and a2.get("tool_calls", []).size() == 1 and str(a2.raw_items[0].get("encrypted_content", "")) == "gAAAA_ENC_CUT", "020: ChatGPTPlan.ask_tools on RESULT_CONNECTION_ERROR preserves finished reasoning + tool_calls")
	dummy_node.queue_free()

# 021.msg #1: Every JSON request body escapes control characters (0..31, 127,
# Godot's invalid \v) as \u00XX and handles NUL + broken UTF-8 from program output
# across ChatGPT ask/ask_tools, Claude/Gemini bridge, and Ollama/GGUF paths.
func test_json_body_control_chars_and_broken_utf8(host: Node, tmp: String) -> void:
	var proj := tmp.path_join("ctrl_json_proj")
	var ov := FreeMake.open_overlay(proj, "ctrl_ov")
	var dirs: Dictionary = ov.dirs
	var py_emit := "import sys; sys.stdout.buffer.write(b'START' + bytes(range(32)) + b'\\x7f\\x80\\xc0\\xaf\\xe0\\x80\\x80\\xed\\xa0\\x80\\xff\\xfe\\\\v\\\\\\\\v\\x1b[31mRED\\x1b[0mEND')"
	var cmd := await Sandbox.run_command(host, {
		"argv": [Sandbox.PYTHON, "-c", py_emit],
		"base_dir": dirs.game, "overlay_upper": ov.upper, "overlay_work": ov.work, "use_cgroup": false
	})
	_check(cmd.ok and "START" in str(cmd.output) and "END" in str(cmd.output), "021 #1: program output containing NUL (0), 1..31, 127, and broken UTF-8 preserved without NUL truncation")
	var dirty := str(cmd.output)
	var direct := ModelHTTP.json_body({"out": dirty})

	# Check all provider request-body paths: ChatGPT old ask, ChatGPT ask_tools, bridge (Claude/Gemini), and Ollama.
	var plan := ChatGPTPlan.new()
	var ft_plan := FakePlanTransport.new()
	plan._transport = ft_plan
	plan.enabled = true; plan._client = "cli_c"; plan.identity = "ChatGPT · c"; plan._access = "tok_c"
	plan._scope = PlanProtocol.SCOPES; plan._until = int(Time.get_unix_time_from_system()) + 3600
	plan.catalog = [{"slug": "gpt-6.3-astra", "label": "GPT-6.3 Astra"}]; plan.selected = "gpt-6.3-astra"
	var ok_sse := "data: " + JSON.stringify({"type": "response.completed", "response": {"status": "completed", "output": [{"type": "message", "content": [{"type": "output_text", "text": "ok"}]}]}}) + "\n\ndata: [DONE]\n\n"
	ft_plan.responses = [
		{"result": HTTPRequest.RESULT_SUCCESS, "status": 200, "sse": ok_sse},
		{"result": HTTPRequest.RESULT_SUCCESS, "status": 200, "sse": ok_sse}
	]
	var mnode := Model.new()
	var ft_http := FakePlanTransport.new()
	mnode._transport = ft_http
	host.add_child(mnode)
	await plan.ask(mnode, "Sys", dirty)
	await plan.ask_tools(mnode, "Sys", [{"role": "user", "text": dirty}], FreeMake.TOOLS)
	ft_http.responses = [
		{"result": HTTPRequest.RESULT_SUCCESS, "status": 200, "body": "{\"turn\":{\"provider\":\"claude\",\"raw_items\":[],\"messages\":[\"ok\"],\"tool_calls\":[]}}"},
		{"result": HTTPRequest.RESULT_SUCCESS, "status": 200, "body": "{\"message\":{\"content\":\"ok\"}}"}
	]
	mnode.api_provider = "claude"
	await mnode.ask_free_tools("Sys", [{"role": "user", "text": dirty}], FreeMake.TOOLS, "claude-opus-5-6")
	await mnode._http(Model.OLLAMA + "/api/chat", {"model": "local", "messages": [{"role": "user", "content": dirty}]})
	mnode.queue_free()

	var payloads := [direct, str(ft_plan.calls[0].payload), str(ft_plan.calls[1].payload), str(ft_http.calls[0].payload), str(ft_http.calls[1].payload)]
	var all_clean := true
	for p in payloads:
		var pb := str(p).to_utf8_buffer()
		for b in pb:
			if b < 32 or b == 127:
				all_clean = false
				break
		if not ("\\u001b" in str(p)) or not ("\\u000b" in str(p)) or not ("\\u007f" in str(p)):
			all_clean = false
	_check(all_clean, "021 #1: every provider request body escapes 0..31, 127, and \\v as \\u00XX with zero raw control bytes")

	# Strict RFC 8259 check with Python's json.loads across every single serialized payload!
	var check_file := tmp.path_join("ctrl_payloads.txt")
	var f := FileAccess.open(check_file, FileAccess.WRITE)
	for p in payloads: f.store_line(str(p))
	f.close()
	var py_verify := "import json, sys\nfor idx, line in enumerate(open(sys.argv[1], 'r', encoding='utf-8')):\n  raw = line.rstrip('\\n')\n  assert all(32 <= ord(c) != 127 for c in raw), f'raw ctrl in {idx}'\n  doc = json.loads(raw)\n  s = json.dumps(doc)\n  assert 'START' in s and 'END' in s, f'missing bounds in {idx}'\n  val = doc['out'] if 'out' in doc else (doc['input'][0]['content'] if 'input' in doc else (doc['turns'][0]['text'] if 'turns' in doc else doc['messages'][0]['content']))\n  for ch in range(1, 32): assert chr(ch) in val, f'missing ctrl {ch} in {idx}'\n  assert chr(127) in val and '\\ufffd' in val and '\\\\v' in val and '\\\\\\\\v' in val, f'mismatch in {idx}'\nprint('STRICT_JSON_OK')\n"
	var pout := []
	var prc := OS.execute(Sandbox.PYTHON, ["-c", py_verify, check_file], pout, true)
	_check(prc == 0 and "STRICT_JSON_OK" in "\n".join(pout), "021 #1: strict RFC 8259 Python json.loads verified all 5 payloads round-trip 1..31, 127, \\\\v, and broken UTF-8: " + "\n".join(pout))
	FreeMake.discard_overlay(ov)

# 021.msg #2: Long-build compaction (provider-native OpenAI /responses/compact +
# model-written summary fallback) triggered by real token usage AND length
# refusals over 60+ steps without ever cutting between a tool call and its result,
# plus HTTP 400 recovery that replaces the newest tool result without poisoning thread.json.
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
		"internet": false, "skip_default_python": true, "tools_summary": "godot (4.8)"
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
	_check(req_after_cmp.input.size() == 2 and req_after_cmp.input[0] == cmp_out[0], "021 #2B: PlanProtocol.request_tools echoes encrypted compaction item back verbatim")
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
		"max_context_tokens": 1000, "internet": false, "skip_default_python": true, "tools_summary": "godot (4.8)"
	})
	_check(rb.ok and stb.summary_fallback and stb.native_compacted >= 2 and stb.saw_encrypted_cmp, "023 + 021 #2B: 401 from compact_tools falls back to model summary without ending build, and supported compact_tools echoes compaction item")
	FreeMake.discard_overlay(ov_b)

	# C) HTTP 400 refusal recovery: keeps everything, tells model what was refused,
	#    replaces newest tool result with 'Output could not be sent, see file' (preserving log file),
	#    retries once, and never poisons thread.json!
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
		"internet": false, "skip_default_python": true, "tools_summary": "godot (4.8), python3"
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
		"internet": false, "skip_default_python": true, "tools_summary": "godot (4.8)"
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
		"internet": false, "skip_default_python": true, "tools_summary": "godot (4.8)"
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
		"internet": false, "skip_default_python": true, "tools_summary": "godot (4.8)"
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
		"internet": false, "skip_default_python": true, "tools_summary": "godot (4.8)"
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
		"internet": false, "skip_default_python": true, "tools_summary": "godot (4.8)"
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
		"internet": false, "skip_default_python": true, "tools_summary": "godot (4.8)"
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
		"internet": false, "skip_default_python": true, "tools_summary": "godot (4.8)"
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
		"internet": false, "skip_default_python": true, "tools_summary": "godot (4.8)"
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
		"internet": false, "skip_default_python": true, "tools_summary": "godot (4.8)"
	})
	_check(r4.ok and st4.saw_run_timeout and st4.saw_boot_timeout, "022 #4: run timeout_s killed sleep 30 AND finish boot timeout caught infinite _ready() loop and let model fix it")
	FreeMake.discard_overlay(ov4)

	# 5) Viewed pictures copied into chat/views/ so repainting or deleting out/pic.png never alters step 1's picture!
	var p5 := tmp.path_join("freeze_views_proj")
	var ov5 := FreeMake.open_overlay(p5, "ov_v5")
	var img_red := Image.create(4, 4, false, Image.FORMAT_RGBA8); img_red.fill(Color(1.0, 0.0, 0.0, 1.0))
	var img_blue := Image.create(4, 4, false, Image.FORMAT_RGBA8); img_blue.fill(Color(0.0, 0.0, 1.0, 1.0))
	var b64_red := Marshalls.raw_to_base64(img_red.save_png_to_buffer())
	var b64_blue := Marshalls.raw_to_base64(img_blue.save_png_to_buffer())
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
		if seen_imgs.size() >= 2:
			st5.step1_still_red_after_repaint_and_delete = (seen_imgs[0] == b64_red)
			st5.step2_is_blue = (seen_imgs[1] == b64_blue)
		return {"provider": "mock", "raw_items": [], "messages": [], "tool_calls": [{"id": "v4", "name": "ask_user", "arguments": {"question": "Compare red vs blue?"}}]}
	var r5 := await FreeMake.run_turn(host, p5, ov5, "Compare before and after.", {
		"ask_tools": ask_v5, "internet": false, "skip_default_python": true, "tools_summary": "godot (4.8)"
	})
	_check(r5.ok and st5.step1_still_red_after_repaint_and_delete and st5.step2_is_blue, "022 #5: viewed pictures frozen in chat/views/ stay immutable across repaint and deletion")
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


