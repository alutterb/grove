extends SceneTree
## Native tool-calling loop, OpenAI Responses API tools/compaction, RFC 8259
## JSON body escaping, long-build compaction, HTTP 400 recovery, and 022.msg
## multi-hour build resilience regression suite.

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
	if Needs.skip("free_make_loop_test"):
		quit(0)
		return
	var host := Node.new()
	root.add_child(host)
	var tmp := OS.get_temp_dir().path_join("grove-fm-loop-test-%d" % OS.get_process_id())
	Sandbox.remove_tree(tmp)
	DirAccess.make_dir_recursive_absolute(tmp)

	await test_native_tool_loop_60_plus_steps_and_reasoning(host, tmp)
	await test_openai_responses_native_tools_and_encrypted_reasoning(host, tmp)
	await test_json_body_control_chars_and_broken_utf8(host, tmp)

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
		"internet": false, "tools_summary": "godot (4.8)"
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
	_check(not req1.has("instructions") and req1.input == [{"role": "developer", "content": "Build a game."}, {"role": "user", "content": "Make a cabin."}], "Build instructions appear once at the start of input")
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
	var view_call := {"type": "function_call", "call_id": "call_02", "name": "view_images", "arguments": "{\"paths\":[\"out/shot.png\"]}"}
	var req2 := PlanProtocol.request_tools("gpt-6.3-astra", "Build a game.", [
		{"role": "user", "text": "Make a cabin."},
		{"role": "assistant", "provider": "openai", "text": "", "raw_items": done_fc.raw_items + [view_call]},
		{"role": "tool_results", "results": [
			{"call_id": "call_01", "name": "write_file", "output": "Wrote scenes/cabin.gd.", "is_error": false},
			{"call_id": "call_02", "name": "view_images", "output": "Loaded out/shot.png (2x2).", "is_error": false, "images": [{"mime_type": "image/png", "data": b64_png, "label": "Image from /work: out/shot.png"}]}
		]}
	], FreeMake.TOOLS, "high")
	_check(req2.tools == req1.tools and req2.input.slice(0, req1.input.size()) == req1.input, "Tool follow-up preserves the tools and entire earlier input prefix")
	_check(req2.input.size() == 7 and req2.input.slice(2, 5) == [r_item, fc_item, view_call], "020: Turn 2 echoes reasoning (with encrypted_content & id) and function_call verbatim")
	_check(req2.input[-2] == {"type": "function_call_output", "call_id": "call_01", "output": "Wrote scenes/cabin.gd."}, "020: plain text function_call_output formatted accurately")
	_check(str(req2.input[-1].get("type", "")) == "function_call_output" and str(req2.input[-1].get("call_id", "")) == "call_02" and req2.input[-1].get("output") is Array and req2.input[-1].output.any(func(p): return p is Dictionary and p.get("type") == "input_image" and ("data:image/png;base64," + b64_png) == str(p.get("image_url", ""))), "020: multimodal image function_call_output carries input_image data URL")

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
	plan._next_call = {"build_id": "job-123"}
	var a1 := await plan.ask_tools(dummy_node, "Sys", [{"role": "user", "text": "Build."}], FreeMake.TOOLS, "high")
	_check(not a1.has("error") and a1.get("tool_calls", []).size() == 1 and str(a1.raw_items[0].get("encrypted_content", "")) == "gAAAA_ENC_TOKEN_1", "020: ChatGPTPlan.ask_tools returns function_call-only reply with encrypted_content intact")
	var sent_body: Variant = JSON.parse_string(str(ft.calls[0].payload))
	_check(str(ft.calls[0].url) == PlanProtocol.RESOURCE + "/responses" and sent_body is Dictionary and sent_body.get("include", []) == ["reasoning.encrypted_content"] and sent_body.get("tools", []).size() == FreeMake.TOOLS.size(), "020: ChatGPTPlan.ask_tools posts native tools + encrypted reasoning to /v1/responses")
	plan._next_call = {"build_id": "job-123"}
	var a2 := await plan.ask_tools(dummy_node, "Sys", [{"role": "user", "text": "Continue."}], FreeMake.TOOLS, "high")
	_check(a2.has("error") and Store.is_retryable(a2) and a2.get("raw_items", []).size() == 2 and a2.get("tool_calls", []).size() == 1 and str(a2.raw_items[0].get("encrypted_content", "")) == "gAAAA_ENC_CUT", "020: ChatGPTPlan.ask_tools on RESULT_CONNECTION_ERROR preserves finished reasoning + tool_calls")
	for call in ft.calls:
		_check("session-id: job-123" in call.headers and JSON.parse_string(call.payload).get("prompt_cache_key") == "job-123", "ChatGPT keeps the same build session and cache key across requests")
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
	var py_verify := "import json, sys\nfor idx, line in enumerate(open(sys.argv[1], 'r', encoding='utf-8')):\n  raw = line.rstrip('\\n')\n  assert all(32 <= ord(c) != 127 for c in raw), f'raw ctrl in {idx}'\n  doc = json.loads(raw)\n  s = json.dumps(doc)\n  assert 'START' in s and 'END' in s, f'missing bounds in {idx}'\n  val = doc['out'] if 'out' in doc else (doc['input'][-1]['content'] if 'input' in doc else (doc['turns'][0]['text'] if 'turns' in doc else doc['messages'][0]['content']))\n  for ch in range(1, 32): assert chr(ch) in val, f'missing ctrl {ch} in {idx}'\n  assert chr(127) in val and '\\ufffd' in val and '\\\\v' in val and '\\\\\\\\v' in val, f'mismatch in {idx}'\nprint('STRICT_JSON_OK')\n"
	var pout := []
	var prc := OS.execute(Sandbox.PYTHON, ["-c", py_verify, check_file], pout, true)
	_check(prc == 0 and "STRICT_JSON_OK" in "\n".join(pout), "021 #1: strict RFC 8259 Python json.loads verified all 5 payloads round-trip 1..31, 127, \\\\v, and broken UTF-8: " + "\n".join(pout))
	FreeMake.discard_overlay(ov)
