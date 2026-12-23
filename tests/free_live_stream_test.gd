extends SceneTree
## Tests for the unified "Build game from prompt..." menu entry, empty-folder
## start screen, and live streaming in FreeBoard across every provider format
## (ChatGPT, Claude, Gemini, Venice, Ollama, GGUF) using slow chunked stand-ins.

const Studio = preload("res://addons/grove/studio.gd")
const Store = Studio.Store
const FreeBoard = preload("res://addons/grove/free_board.gd")
const FreeMake = preload("res://addons/grove/free_make.gd")
const FreeStream = preload("res://addons/grove/free_stream.gd")
const BoxIO = preload("res://addons/grove/box_io.gd")
const Sandbox = preload("res://addons/grove/sandbox.gd")
const PlanProtocol = preload("res://addons/grove/plan_protocol.gd")
const Model = preload("res://addons/grove/model.gd")
const ModelJobs = preload("res://addons/grove/model_jobs.gd")
const GameDraft = preload("res://addons/grove/game_draft.gd")

var checks := 0
var failures := 0

func _check(ok: bool, msg: String) -> bool:
	checks += 1
	if not ok:
		failures += 1
		printerr("FAILED: ", msg)
	return ok

class ChunkedTransport extends "res://addons/grove/model_http.gd":
	var calls := []
	var queue := [] # Array[Dictionary] {lines: Array[String], json_body: String}
	func request(node: Node, url: String, headers: PackedStringArray, payload: String, _timeout: int, _limit: int, reader = null) -> Array:
		calls.append({"url": url, "headers": headers, "payload": payload, "body": Store.parse(payload)})
		if url.ends_with("/api/tags"):
			return [HTTPRequest.RESULT_SUCCESS, 200, PackedStringArray(), '{"models":[{"name":"qwen-local"}]}'.to_utf8_buffer()]
		var spec: Dictionary = queue.pop_front() if not queue.is_empty() else {}
		if reader != null and spec.get("lines") is Array:
			for ln in spec.lines:
				reader.line(str(ln))
				if spec.get("step_frames", false):
					await node.get_tree().process_frame
			return [HTTPRequest.RESULT_SUCCESS, 200, PackedStringArray(), PackedByteArray()]
		return [HTTPRequest.RESULT_SUCCESS, 200, PackedStringArray(), str(spec.get("json_body", "{}")).to_utf8_buffer()]

func _init() -> void:
	call_deferred("_run")

func _run() -> void:
	var tmp := OS.get_temp_dir().path_join("grove-free-live-test-%d" % OS.get_process_id())
	Sandbox.remove_tree(tmp)
	DirAccess.make_dir_recursive_absolute(tmp)

	var path := tmp.path_join("studio_world.json")
	Store.export_world(Store.blank(), path)
	var studio := Studio.new()
	studio.db = Store.new(path)
	studio.size = Vector2(1280, 800)
	root.add_child(studio)
	await process_frame

	await test_menu_and_start_screen(studio, tmp)
	await test_all_five_provider_streams(studio, tmp)
	await test_folding_scroll_lock_quiet_wait_and_usability(studio, tmp)
	test_large_output_and_secret_scrubbing()

	studio.free()
	Sandbox.remove_tree(tmp)
	print("Free live stream · %d checks, %d failures" % [checks, failures])
	quit(int(failures > 0))

func test_menu_and_start_screen(studio: Control, tmp: String) -> void:
	var menu: PopupMenu = studio.file_menu.get_popup()
	_check(menu.get_item_count() > 0 and menu.get_item_text(0) == "Build game from prompt...", "Top of Project menu is 'Build game from prompt...' (got: %s)" % menu.get_item_text(0))
	_check(menu.get_item_id(0) == 63, "Top entry uses free-made menu id 63")
	var all_labels := []
	for i in menu.get_item_count():
		all_labels.append(menu.get_item_text(i))
	_check("Draft game from prompt..." not in all_labels, "Old 'Draft game from prompt...' entry is removed from menu")
	_check("Free-made game..." not in all_labels, "Duplicate 'Free-made game...' entry is removed from menu")
	_check(not studio.has_method("_draft_game"), "Studio._draft_game is removed")
	var gd_script: Script = GameDraft
	var gd_methods := gd_script.get_script_method_list().map(func(m): return str(m.name))
	_check("prepare" not in gd_methods, "GameDraft.prepare is removed")
	_check("extend" in gd_methods and "resume" in gd_methods, "Shared GameDraft.extend and resume stay for normal edits and old saved drafts")

	var empty_proj := tmp.path_join("fresh_empty_proj")
	studio._free_make(empty_proj)
	await process_frame
	var fb = studio.free_board
	_check(fb != null and is_instance_valid(fb), "FreeBoard opens cleanly")
	_check(fb.is_start_screen_visible(), "Opening an empty folder shows the clear Start screen")
	_check(fb._start_choose_btn != null and fb._start_new_btn != null, "Start screen offers Choose folder... and New folder...")
	_check(empty_proj in fb._start_dir_lbl.text, "Start screen displays the current folder path")
	_check("Build game from prompt" in fb._title_lbl.text, "Window title uses 'Build game from prompt' before a game exists")

	var bad_mkdir: Dictionary = fb.create_project_folder(tmp, "../escape")
	_check(not bad_mkdir.ok, "New folder rejects unsafe traversal names")
	var good_mkdir: Dictionary = fb.create_project_folder(tmp, "harbor-tavern")
	_check(good_mkdir.ok and fb.project_dir == tmp.path_join("harbor-tavern"), "New folder creates and switches to the new folder")
	_check(fb.is_start_screen_visible() and "harbor-tavern" in fb._start_dir_lbl.text, "Start screen updates to the new folder")
	var dup_mkdir: Dictionary = fb.create_project_folder(tmp, "harbor-tavern")
	_check(not dup_mkdir.ok, "New folder refuses clobbering an existing folder")

	# Folder with an existing project.godot hides the Start screen immediately.
	var existing_proj := tmp.path_join("existing_proj")
	var edirs: Dictionary = FreeMake.init_project(existing_proj).dirs
	BoxIO.write_regular_text(edirs.game, "project.godot", "config_version=5\n[application]\nconfig/name=\"Existing\"\n")
	fb._switch_project_dir(existing_proj)
	await process_frame
	_check(not fb.is_start_screen_visible(), "Opening an existing game folder hides the Start screen")
	fb.close_board()
	while studio.free_board != null:
		await process_frame

func test_all_five_provider_streams(studio: Control, tmp: String) -> void:
	var proj := tmp.path_join("providers_proj")
	studio._free_make(proj)
	await process_frame
	var fb = studio.free_board
	fb.size = Vector2(1280, 800)
	var transport := ChunkedTransport.new()
	studio.model._transport = transport
	var plan = studio.model.plan_account
	plan._transport = transport
	plan.identity = "test"
	plan._client = "test"
	plan._access = "fixture"
	plan._scope = PlanProtocol.SCOPES
	plan._until = int(Time.get_unix_time_from_system()) + 600
	plan.selected = "gpt-6.3-astra"
	plan.catalog = [{"slug": "gpt-6.3-astra", "context_limit": 200000}]

	var bar_lines := []
	for i in 12:
		bar_lines.append("var line_%d := %d" % [i, i])
	var bar_content := "\n".join(bar_lines) + "\n"
	var bar_args_json := JSON.stringify({"path": "items/world/bar.gd", "content": bar_content})

	# 1) ChatGPT Responses API (real P.Completion SSE reader)
	plan.enabled = true
	studio._set_ai("chatgpt", "gpt-6.3-astra", "high")
	fb._on_live_event({"kind": "step_start", "step": 1, "native_tools": true})
	var expected_req := PlanProtocol.request_tools("gpt-6.3-astra", "Sys", [{"role": "user", "text": "Build bar."}], FreeMake.TOOLS, "high")
	expected_req.prompt_cache_key = "ov_test_1"
	var call_ctx := ModelJobs.make_call(fb._on_stream_text, fb._on_stream_thinking, Callable(), Callable(), Callable(), fb._on_stream_tool)
	call_ctx.build_id = "ov_test_1"
	var c1 := bar_args_json.left(30)
	var c2 := bar_args_json.substr(30, 80)
	var c3 := bar_args_json.substr(110)
	transport.queue = [{
		"step_frames": true,
		"lines": [
			"data: " + JSON.stringify({"type": "response.reasoning_summary_text.delta", "delta": "Planning the harbor bar."}),
			"",
			"data: " + JSON.stringify({"type": "response.output_text.delta", "delta": "I will write the bar script first."}),
			"",
			"data: " + JSON.stringify({"type": "response.output_item.added", "item": {"type": "function_call", "id": "fc_1", "call_id": "call_1", "name": "write_file", "arguments": ""}}),
			"",
			"data: " + JSON.stringify({"type": "response.function_call_arguments.delta", "item_id": "fc_1", "delta": c1}),
			"",
			"data: " + JSON.stringify({"type": "response.function_call_arguments.delta", "item_id": "fc_1", "delta": c2}),
			"",
			"data: " + JSON.stringify({"type": "response.function_call_arguments.delta", "item_id": "fc_1", "delta": c3}),
			"",
			"data: " + JSON.stringify({"type": "response.function_call_arguments.done", "item_id": "fc_1", "arguments": bar_args_json}),
			"",
			"data: " + JSON.stringify({"type": "response.output_item.done", "item": {"type": "function_call", "id": "fc_1", "call_id": "call_1", "name": "write_file", "arguments": bar_args_json, "status": "completed"}}),
			"",
			"data: " + JSON.stringify({"type": "response.completed", "response": {"status": "completed", "output": [
				{"type": "message", "content": [{"type": "output_text", "text": "I will write the bar script first."}]},
				{"type": "function_call", "id": "fc_1", "call_id": "call_1", "name": "write_file", "arguments": bar_args_json, "status": "completed"}
			], "usage": {"input_tokens": 50, "output_tokens": 25}}}),
			""
		]
	}]
	var cg_res: Dictionary = await studio.model.ask_free_tools("Sys", [{"role": "user", "text": "Build bar."}], FreeMake.TOOLS, "gpt-6.3-astra", call_ctx)
	fb.flush_live_chat()
	var cg_shown: String = str(fb._chat_log.get_parsed_text())
	_check(transport.calls[-1].payload == preload("res://addons/grove/model_http.gd").json_body(expected_req), "ChatGPT wire request body is byte-for-byte unchanged")
	_check(cg_res.get("provider") == "openai" and cg_res.get("tool_calls", []).size() == 1 and cg_res.tool_calls[0].arguments.path == "items/world/bar.gd", "ChatGPT final turn result is unchanged")
	_check("Planning the harbor bar." in cg_shown and "I will write the bar script first." in cg_shown, "ChatGPT live view shows thinking summary and text")
	_check("Wrote items/world/bar.gd (12 lines)" in cg_shown, "ChatGPT live view formats streamed write_file path and line count (got: %s)" % cg_shown)
	fb._on_live_event({"kind": "step_end", "step": 1, "finished": false, "interrupted": false})
	plan.enabled = false

	# 2) Claude through bridge NDJSON (real Model.LocalReply)
	studio._set_ai("claude", "claude-opus-5-5", "medium")
	fb._on_live_event({"kind": "step_start", "step": 2, "native_tools": true})
	var cl_ctx := ModelJobs.make_call(fb._on_stream_text, fb._on_stream_thinking, Callable(), Callable(), Callable(), fb._on_stream_tool)
	transport.queue = [{
		"step_frames": true,
		"lines": [
			JSON.stringify({"thinking": "Checking tavern lighting."}),
			JSON.stringify({"delta": "Updating the tavern lamp."}),
			JSON.stringify({"tool": {"phase": "start", "id": "tu_1", "name": "write_file"}}),
			JSON.stringify({"tool": {"phase": "delta", "id": "tu_1", "name": "write_file", "delta": '{"path":"items/world/lamp.gd","content":"a\\nb\\nc\\n'}}),
			JSON.stringify({"tool": {"phase": "delta", "id": "tu_1", "name": "write_file", "delta": 'd\\ne\\n"}'}}),
			JSON.stringify({"tool": {"phase": "done", "id": "tu_1", "name": "write_file", "arguments": {"path": "items/world/lamp.gd", "content": "a\nb\nc\nd\ne\n"}}}),
			JSON.stringify({"turn": {"provider": "claude", "raw_items": [], "messages": ["Updating the tavern lamp."], "tool_calls": [{"id": "tu_1", "name": "write_file", "arguments": {"path": "items/world/lamp.gd", "content": "a\nb\nc\nd\ne\n"}}]}})
		]
	}]
	var cl_res: Dictionary = await studio.model.ask_free_tools("Sys", [{"role": "user", "text": "Lamp."}], FreeMake.TOOLS, "claude-opus-5-5", cl_ctx)
	fb.flush_live_chat()
	var cl_shown: String = str(fb._chat_log.get_parsed_text())
	_check(cl_res.get("provider") == "claude" and cl_res.tool_calls[0].id == "tu_1", "Claude final turn result unchanged")
	_check("Checking tavern lighting." in cl_shown and "Updating the tavern lamp." in cl_shown and "Wrote items/world/lamp.gd (5 lines)" in cl_shown, "Claude streams thinking, text, and tool args live")
	fb._on_live_event({"kind": "step_end", "step": 2, "finished": false, "interrupted": false})

	# 3) Gemini through bridge NDJSON (both streamed arguments_delta AND full args on start)
	studio._set_ai("gemini", "gemini-helium", "high")
	fb._on_live_event({"kind": "step_start", "step": 3, "native_tools": true})
	var gm_ctx := ModelJobs.make_call(fb._on_stream_text, fb._on_stream_thinking, Callable(), Callable(), Callable(), fb._on_stream_tool)
	transport.queue = [{
		"step_frames": true,
		"lines": [
			JSON.stringify({"thinking": "Inspecting harbor dock renders."}),
			JSON.stringify({"delta": "Checking the dock preview."}),
			JSON.stringify({"tool": {"phase": "start", "id": "fc_g1", "name": "view_images", "arguments": {"paths": ["out/dock.png"]}}}),
			JSON.stringify({"tool": {"phase": "done", "id": "fc_g1", "name": "view_images", "arguments": {"paths": ["out/dock.png"]}}}),
			JSON.stringify({"tool": {"phase": "start", "id": "fc_g2", "name": "run"}}),
			JSON.stringify({"tool": {"phase": "delta", "id": "fc_g2", "name": "run", "delta": '{"argv":["godot","--headless","--import"]}'}}),
			JSON.stringify({"tool": {"phase": "done", "id": "fc_g2", "name": "run", "arguments": {"argv": ["godot", "--headless", "--import"]}}}),
			JSON.stringify({"turn": {"provider": "gemini", "raw_items": [{"type": "thought", "signature": "OPAQUE_GEMINI_SIG_XYZ"}], "messages": ["Checking the dock preview."], "tool_calls": [{"id": "fc_g1", "name": "view_images", "arguments": {"paths": ["out/dock.png"]}}, {"id": "fc_g2", "name": "run", "arguments": {"argv": ["godot", "--headless", "--import"]}}]}})
		]
	}]
	var gm_res: Dictionary = await studio.model.ask_free_tools("Sys", [{"role": "user", "text": "Check dock."}], FreeMake.TOOLS, "gemini-helium", gm_ctx)
	fb.flush_live_chat()
	var gm_shown: String = str(fb._chat_log.get_parsed_text())
	_check(gm_res.get("provider") == "gemini" and gm_res.raw_items[0].signature == "OPAQUE_GEMINI_SIG_XYZ", "Gemini final turn preserves thought signature")
	_check("Inspecting harbor dock renders." in gm_shown and "Looked at out/dock.png" in gm_shown and "a Godot import check" in gm_shown, "Gemini live view shows thought summary, view_images, and run command")
	_check("OPAQUE_GEMINI_SIG_XYZ" not in gm_shown, "Gemini thought signature never leaks into live view")
	fb._on_live_event({"kind": "step_end", "step": 3, "finished": false, "interrupted": false})

	# 4) Venice through bridge NDJSON
	studio._set_ai("venice", "deepseek-v4-1-flash-uncensored", "high")
	fb._on_live_event({"kind": "step_start", "step": 4, "native_tools": true})
	var vn_ctx := ModelJobs.make_call(fb._on_stream_text, fb._on_stream_thinking, Callable(), Callable(), Callable(), fb._on_stream_tool)
	transport.queue = [{
		"step_frames": true,
		"lines": [
			JSON.stringify({"thinking": "Composing sea shanty audio."}),
			JSON.stringify({"delta": "Writing sound script."}),
			JSON.stringify({"tool": {"phase": "start", "id": "vc_1", "name": "write_file"}}),
			JSON.stringify({"tool": {"phase": "delta", "id": "vc_1", "name": "write_file", "delta": '{"path":"audio/sea.gd","content":"extends Node\\nfunc play(): pass\\n"}'}}),
			JSON.stringify({"tool": {"phase": "done", "id": "vc_1", "name": "write_file", "arguments": {"path": "audio/sea.gd", "content": "extends Node\nfunc play(): pass\n"}}}),
			JSON.stringify({"turn": {"provider": "venice", "raw_items": [], "messages": ["Writing sound script."], "tool_calls": [{"id": "vc_1", "name": "write_file", "arguments": {"path": "audio/sea.gd", "content": "extends Node\nfunc play(): pass\n"}}]}})
		]
	}]
	var vn_res: Dictionary = await studio.model.ask_free_tools("Sys", [{"role": "user", "text": "Sound."}], FreeMake.TOOLS, "deepseek-v4-1-flash-uncensored", vn_ctx)
	fb.flush_live_chat()
	var vn_shown: String = str(fb._chat_log.get_parsed_text())
	_check(vn_res.get("provider") == "venice" and vn_res.tool_calls[0].id == "vc_1", "Venice final turn unchanged")
	_check("Composing sea shanty audio." in vn_shown and "Wrote audio/sea.gd (2 lines)" in vn_shown, "Venice streams reasoning and tool call live")
	fb._on_live_event({"kind": "step_end", "step": 4, "finished": false, "interrupted": false})

	# 5a) Local Ollama NDJSON (thinking + plain-text === FILE: === and === ACTIONS ===)
	studio._set_ai("ollama", "qwen-local", "")
	fb._on_live_event({"kind": "step_start", "step": 5, "native_tools": false})
	var ol_ctx := ModelJobs.make_call(fb._on_stream_text, fb._on_stream_thinking, Callable(), Callable(), Callable(), fb._on_stream_tool)
	transport.queue = [{
		"step_frames": true,
		"lines": [
			JSON.stringify({"message": {"role": "assistant", "thinking": "Local model planning dock."}, "done": false}),
			JSON.stringify({"message": {"role": "assistant", "content": "Building the dock script.\n=== FILE: items/world/dock.gd ===\nextends Node3D\nvar planks := 6\n"}, "done": false}),
			JSON.stringify({"message": {"role": "assistant", "content": "func _ready(): pass\n=== END FILE ===\n=== ACTIONS ===\n{\"run\":[[\"godot\",\"--headless\",\"--import\"]]}\n=== END ACTIONS ===\n"}, "done": false}),
			JSON.stringify({"message": {"role": "assistant", "content": ""}, "done": true})
		]
	}]
	var ol_res: Dictionary = await studio.model.ask_free(FreeMake.SYSTEM_PROMPT, "Build dock.", [], "qwen-local", {}, ol_ctx)
	fb.flush_live_chat()
	var ol_shown: String = str(fb._chat_log.get_parsed_text())
	_check("=== FILE: items/world/dock.gd ===" in str(ol_res.get("raw", "")), "Ollama final raw reply is completely unchanged")
	_check("Local model planning dock." in ol_shown and "Building the dock script." in ol_shown, "Ollama streams thinking and prose live")
	_check("Wrote items/world/dock.gd (3 lines)" in ol_shown and "a Godot import check" in ol_shown, "Ollama local FILE and ACTIONS blocks appear in plain words live")
	_check("var planks := 6" not in ol_shown and "=== ACTIONS ===" not in ol_shown, "Ollama live view hides raw FILE body and raw ACTIONS JSON")
	fb._on_live_event({"kind": "step_end", "step": 5, "finished": false, "interrupted": false})

	# 5b) Local GGUF bridge NDJSON (streams text deltas only)
	studio._set_ai("gguf", "local.gguf", "")
	fb._on_live_event({"kind": "step_start", "step": 6, "native_tools": false})
	var gg_ctx := ModelJobs.make_call(fb._on_stream_text, fb._on_stream_thinking, Callable(), Callable(), Callable(), fb._on_stream_tool)
	transport.queue = [{
		"step_frames": true,
		"lines": [
			JSON.stringify({"delta": "GGUF prose "}),
			JSON.stringify({"delta": "streaming live."}),
			JSON.stringify({"raw": "GGUF prose streaming live."})
		]
	}]
	var gg_res: Dictionary = await studio.model.ask_free(FreeMake.SYSTEM_PROMPT, "Hi.", [], "local.gguf", {}, gg_ctx)
	fb.flush_live_chat()
	_check(str(gg_res.get("raw", "")) == "GGUF prose streaming live." and "GGUF prose streaming live." in fb._chat_log.get_parsed_text(), "GGUF local bridge streams text deltas and keeps final raw unchanged")
	fb._on_live_event({"kind": "step_end", "step": 6, "finished": false, "interrupted": false})

	fb.close_board()
	while studio.free_board != null:
		await process_frame

func test_folding_scroll_lock_quiet_wait_and_usability(studio: Control, tmp: String) -> void:
	var proj := tmp.path_join("ui_behavior_proj")
	var dirs: Dictionary = FreeMake.init_project(proj).dirs
	BoxIO.write_regular_text(dirs.game, "project.godot", "config_version=5\n[application]\nconfig/name=\"Harbor\"\nrun/main_scene=\"res://main.tscn\"\n")
	BoxIO.write_regular_text(dirs.game, "main.tscn", "[gd_scene load_steps=2 format=3]\n[sub_resource type=\"BoxMesh\" id=\"1\"]\n[node name=\"Main\" type=\"Node3D\"]\n[node name=\"Lantern\" type=\"MeshInstance3D\" parent=\".\"]\nmesh = SubResource(\"1\")\n")
	studio.model.plan_account.enabled = true
	studio._set_ai("chatgpt", "gpt-6.3-astra", "high")
	studio._free_make(proj)
	await process_frame
	var fb = studio.free_board
	fb.size = Vector2(1280, 800)
	var dl := Time.get_ticks_msec() + 10000
	while fb._view_busy and Time.get_ticks_msec() < dl:
		await process_frame
	await process_frame

	var fake_ms := [10000]
	fb._stream.clock = func(): return fake_ms[0]
	fb.busy = true
	fb._update_controls()

	# Step 1: quiet wait before first token -> elapsed time + waiting message
	fb._on_live_event({"kind": "step_start", "step": 1, "native_tools": true})
	var step1_uid: int = int(fb._stream.active_step().uid)
	fake_ms[0] = 24000
	fb._process(1.0)
	fb.flush_live_chat()
	var wait_txt: String = str(fb._chat_log.get_parsed_text())
	_check("Waiting for ChatGPT · 14 s" in wait_txt and "14 s" in fb._status_lbl.text, "Quiet start shows elapsed time and provider being waited for (got: %s)" % wait_txt)

	# Stream thinking + text + partial write_file -> quiet notice clears, live line count appears
	fb.stream_thinking("Deep thinking about the harbor lantern.")
	fb.stream_text("Writing the lantern script.")
	fb.stream_tool({"phase": "start", "id": "t1", "name": "write_file"})
	fb.stream_tool({"phase": "delta", "id": "t1", "name": "write_file", "delta": '{"path":"items/world/bar.gd","content":"l1\\nl2\\nl3'})
	fb.flush_live_chat()
	var live_txt: String = str(fb._chat_log.get_parsed_text())
	_check("Waiting for ChatGPT" not in live_txt, "Receiving deltas clears quiet wait message")
	_check("Writing items/world/bar.gd, 3 lines so far" in live_txt, "Streaming write_file shows live line count (got: %s)" % live_txt)

	# Quiet mid-step after receiving tokens
	fake_ms[0] = 31000
	fb._process(1.0)
	fb.flush_live_chat()
	_check("quiet for 7 s" in fb._chat_log.get_parsed_text(), "Quiet gap mid-step reports quiet seconds and total step time")

	# Finish tool check phase -> shows "Running a check"
	fb._on_live_event({"kind": "tool_exec_start", "id": "t2", "name": "finish", "arguments": {"summary": "Done"}})
	fb.flush_live_chat()
	_check("Running a check" in fb._chat_log.get_parsed_text(), "Finish verification shows 'Running a check'")

	# Picture, items, and chat stay usable while busy!
	var root_it: TreeItem = fb._item_tree.get_root()
	var found := [null]
	var scan := func(it: TreeItem, self_fn: Callable) -> void:
		if it == null or found[0] != null: return
		var m = it.get_metadata(0)
		if m is String and not m.is_empty() and ("lantern" in m.to_lower() or "lantern" in it.get_text(0).to_lower()):
			found[0] = it
			return
		var ch := it.get_first_child()
		while ch != null:
			self_fn.call(ch, self_fn)
			ch = ch.get_next()
	scan.call(root_it, scan)
	var found_item: TreeItem = found[0]
	if _check(found_item != null, "Items tree populated with Lantern while busy (keys=%s)" % str(fb.index_data.get("items", {}).keys())):
		found_item.select(0)
		fb._on_tree_selected()
		_check(fb.selected_item == str(found_item.get_metadata(0)) and "Lantern" in fb._details_lbl.get_parsed_text(), "Selecting an item in ITEMS works while a step runs")
	var yaw_before: float = fb.view_yaw
	fb._orbit(30.0, 0.0, 0.0)
	_check(absf(fb.view_yaw - fmod(yaw_before + 30.0, 360.0)) < 0.01, "3D camera orbit stays usable while a step runs")

	# Finish step 1 -> folds into one clickable line, can be reopened and folded again
	fake_ms[0] = 34000
	fb._on_live_event({"kind": "step_end", "step": 1, "finished": false, "interrupted": false})
	fb.flush_live_chat()
	var folded: String = str(fb._chat_log.get_parsed_text())
	_check("▸ Step 1 · 24 s" in folded and "Deep thinking about the harbor lantern." not in folded, "Finished step folds into one summary line (got: %s)" % folded)
	fb._on_chat_meta_clicked("step:%d" % step1_uid)
	var reopened: String = str(fb._chat_log.get_parsed_text())
	_check("▾ Step 1 · 24 s" in reopened and "Deep thinking about the harbor lantern." in reopened and "items/world/bar.gd" in reopened, "Clicking folded step reopens its thinking, text, and tools")
	fb._on_chat_meta_clicked("step:%d" % step1_uid)
	_check("▸ Step 1 · 24 s" in fb._chat_log.get_parsed_text() and "Deep thinking about the harbor lantern." not in fb._chat_log.get_parsed_text(), "Clicking again folds step back to one line")

	# Scroll preservation: scrolling up is NOT pulled back down when new deltas arrive
	fb._on_live_event({"kind": "step_start", "step": 2, "native_tools": true})
	for i in 35:
		fb.stream_thinking("Paragraph line %d about dungeon geometry and lighting.\n" % i)
	fb.flush_live_chat()
	await process_frame
	await process_frame
	var vsb: VScrollBar = fb._chat_log.get_v_scroll_bar()
	var scrollable: bool = vsb != null and (vsb.max_value - vsb.page) > 20.0
	_check(scrollable, "Chat log becomes scrollable with multi-line live thinking (max=%s page=%s)" % [str(vsb.max_value), str(vsb.page)])
	if scrollable:
		# Simulate user scrolling up to top
		vsb.value = 0.0
		await process_frame
		_check(not fb._chat_stick_to_bottom, "Scrolling up disengages stick-to-bottom")
		for j in 15:
			fb.stream_thinking("More incoming thinking delta %d.\n" % j)
			fb.flush_live_chat()
			await process_frame
		_check(vsb.value < 5.0, "Scrolling up is NOT pulled back down by new streaming deltas (scroll=%s, max=%s)" % [str(vsb.value), str(vsb.max_value - vsb.page)])
		# Scroll back to bottom -> resumes auto-follow
		vsb.value = vsb.max_value - vsb.page
		await process_frame
		_check(fb._chat_stick_to_bottom, "Scrolling back to bottom re-engages stick-to-bottom")
		for k in 8:
			fb.stream_thinking("Follow bottom delta %d.\n" % k)
		fb.flush_live_chat()
		await process_frame
		_check(vsb.value >= (vsb.max_value - vsb.page) - 20.0, "Auto-follows again once back at bottom")

	fb.busy = false
	fb._on_live_event({"kind": "step_end", "step": 2, "finished": true, "interrupted": false})
	fb.close_board()
	while studio.free_board != null:
		await process_frame

func test_large_output_and_secret_scrubbing() -> void:
	var st := FreeStream.new()
	var fake_ms := [1000]
	st.clock = func(): return fake_ms[0]
	st.begin_step(1, "Claude", true, -1)

	# Large output: 60 KiB thinking + 300-line (>25 KiB) write_file across hundreds of chunks
	var t0 := Time.get_ticks_msec()
	for i in 300:
		st.add_thinking("Thinking block %04d: %s\n" % [i, "x".repeat(180)])
	st.add_tool_event({"phase": "start", "id": "big_w", "name": "write_file"})
	st.add_tool_event({"phase": "delta", "id": "big_w", "name": "write_file", "delta": '{"path":"items/world/bar.gd","content":"'})
	for i in 300:
		var line_chunk := "var row_%03d := %s\\n" % [i, "a".repeat(70)]
		st.add_tool_event({"phase": "delta", "id": "big_w", "name": "write_file", "delta": line_chunk})
	var elapsed_ms := Time.get_ticks_msec() - t0
	var active := st.active_step()
	_check(str(active.thinking).length() <= FreeStream.MAX_THINKING_CHARS and str(active.thinking).begins_with("…"), "Large thinking keeps bounded tail (len=%d)" % str(active.thinking).length())
	_check(int(active.tools[0].lines) == 300, "O(delta) line counter tracks 300 lines past 8 KiB prefix cap (got %d)" % int(active.tools[0].lines))
	_check(FreeStream.describe_tool(active.tools[0], false) == "Writing items/world/bar.gd, 300 lines so far", "Large streaming write_file shows exact plain-English count")
	_check(elapsed_ms < 2500, "Large streaming output stays fast (%d ms)" % elapsed_ms)

	# Content-before-path ordering still counts lines live and adopts the path when it arrives
	st.add_tool_event({"phase": "start", "id": "cbp", "name": "write_file"})
	st.add_tool_event({"phase": "delta", "id": "cbp", "name": "write_file", "delta": '{"content":"line1\\nline2\\nline3\\n"'})
	_check(FreeStream.describe_tool(active.tools[1], false) == "Writing a file, 3 lines so far", "Content-before-path still shows live line count")
	st.add_tool_event({"phase": "delta", "id": "cbp", "name": "write_file", "delta": ',"path":"scripts/late.gd"}'})
	_check(FreeStream.describe_tool(active.tools[1], false) == "Writing scripts/late.gd, 3 lines so far", "Late path updates plain-English write label")

	# Secret / token scrubbing (including keys split across chunks) and literal BBCode safety
	var st2 := FreeStream.new()
	st2.begin_step(1, "Venice", true, -1)
	st2.add_thinking("Bearer eyJhbGciOiJIUzI1NiJ9.")
	st2.add_thinking("eyJzdWIiOiIxMjM0NTY3ODkwIn0.SflKxwRJSMeKKF2QT4fwpMeJf36POk6yJV_adQssw5c ")
	st2.add_thinking("sk-ant-api03-SUPERSECRETKEY1234567890 AIzaSyD1234567890abcdefghijk ")
	st2.add_text("VENICE_API_KEY=venice_secret_999 [url=http://evil]click[/url]")
	st2.add_tool_event({"phase": "start", "id": "r1", "name": "run", "arguments": {"argv": ["bash", "-lc", "curl -H 'Authorization: Bearer tok_secret_abcdef1234567890' https://example.com"]}})
	var lbl := RichTextLabel.new()
	lbl.bbcode_enabled = false
	st2.render_into(lbl, [], 2000)
	var out := lbl.get_parsed_text()
	_check("SUPERSECRETKEY" not in out and "AIzaSyD" not in out and "venice_secret_999" not in out and "tok_secret_abcdef" not in out and "SflKxwRJSMe" not in out, "No API keys, Bearer tokens, or JWTs appear in the view (got: %s)" % out)
	_check("[url=http://evil]click[/url]" in out, "BBCode tags render as literal text without parsing")
	lbl.free()
