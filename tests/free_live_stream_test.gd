extends SceneTree
## Tests for the Games button, recent games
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
const Needs = preload("res://tests/sandbox_needs.gd")
const ModelJobs = preload("res://addons/grove/model_jobs.gd")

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
	await test_compaction_keeps_steps_in_order(studio, tmp)
	await test_finished_turn_keeps_step_anchors(studio, tmp)
	await test_local_tools_listed_once(studio, tmp)
	test_chatgpt_large_file_line_count()
	test_large_output_and_literal_bbcode()
	test_streaming_work()
	test_chat_font_keeps_letters_intact()

	studio.free()
	Sandbox.remove_tree(tmp)
	print("Free live stream · %d checks, %d failures" % [checks, failures])
	quit(int(failures > 0))

func test_menu_and_start_screen(studio: Control, tmp: String) -> void:
	var menu: PopupMenu = studio.file_menu.get_popup()
	_check(studio.free_board == null, "A studio that is not the main scene stays on the built-in world")
	_check(studio.games_btn.visible and studio.games_btn.text.contains("Games"), "The built-in world has a visible way back to Games")
	var all_labels := []
	for i in menu.get_item_count():
		all_labels.append(menu.get_item_text(i))
	_check("Draft game from prompt..." not in all_labels, "Old 'Draft game from prompt...' entry is removed from menu")
	_check("Free-made game..." not in all_labels, "Duplicate 'Free-made game...' entry is removed from menu")
	_check("Games..." not in all_labels, "Games moved from the Project menu to its own button")

	var legacy := tmp.path_join("grove-free-game")
	var game: String = FreeMake.init_project(legacy).dirs.game
	BoxIO.write_regular_text(game, "project.godot", "config_version=5\n[application]\nconfig/name=\"Harbor\"\n")
	studio.games_btn.pressed.emit()
	var fb = studio.free_board
	var games = fb._games
	games.data_dir = tmp
	games.refresh()
	_check(games.visible and not fb._workspace.visible and fb.project_dir.is_empty(), "Games button opens Games without loading a project")
	# Like the Godot editor, a tab bar takes focus right after its screen is shown.
	var tab := Button.new()
	root.add_child(tab)
	studio.hide()
	await process_frame
	studio.show()
	tab.grab_focus()
	await process_frame
	_check(games.prompt.has_focus(), "Returning to the Grove tab leaves the game prompt ready to type in")
	tab.free()
	if studio._configured_provider().is_empty():
		var no_ai := "A small racing game"
		games.prompt.text = no_ai
		fb._new_game(no_ai)
		var setup := studio.get_node_or_null("LaunchTools")
		_check(setup != null and games.visible and games.prompt.text == no_ai and fb.project_dir.is_empty() and "AI setup" in games.message.text, "Without AI, building keeps the text and opens AI setup")
		if setup != null: setup.close()
		games.prompt.clear()
	var world_menu: PopupMenu = games.find_children("*", "MenuButton", true, false)[0].get_popup()
	_check(world_menu.get_item_text(0) == "Built-in world and tools", "The Games menu leads to the built-in world")
	_check(games._recent.size() == 1 and games._recent[0].title == "Harbor", "Existing default game appears by name")
	var first := tmp.path_join("first")
	var other := tmp.path_join("other")
	var first_game: String = FreeMake.init_project(first).dirs.game
	BoxIO.write_regular_text(first_game, "crate.tscn", '[gd_scene format=3]\n[node name="Crate" type="Node3D"]\nmetadata/grove_id = "crate"\n')
	FreeMake.save_chat(first, [{"role": "user", "text": "Add a crate.\n".repeat(60)}])
	FreeMake.init_project(other)
	games.prompt.text = "A new game"
	fb._open_folder(first)
	while fb._view_busy: await process_frame
	fb._item_tree.get_root().get_child(1).select(0)
	# Draw the scrolled chat before switching to a game with no messages.
	for i in 3: await process_frame
	var chat: RichTextLabel = fb._chat_log
	_check(fb.selected_item == "crate" and chat.get_v_scroll_bar().value > chat.get_paragraph_offset(2), "The first game has a picked item and a scrolled chat")
	fb.busy = true
	fb._request_games()
	var confirm = fb.find_children("*", "ConfirmationDialog", false, false).back()
	_check(confirm.visible and fb.busy and not games.visible, "Games asks before interrupting a build")
	confirm.hide()
	fb.busy = false
	fb._prompt_edit.text = "Keep my edits"
	fb.pending_attachments = ["ref.png"]
	var ov := FreeMake.open_overlay(first)
	fb.overlay = ov
	fb._request_games()
	_check(games.visible and games.prompt.text == "A new game", "New game prompt survives opening a game")
	fb._open_folder(other)
	while fb._view_busy: await process_frame
	# Force the layout change that hiding the Whole game button can cause.
	chat.size.x += 1
	await process_frame
	_check(fb.selected_item.is_empty() and "No messages yet" in chat.get_parsed_text(), "Opening another game clears the selected item and shows its own chat")
	_check(fb._prompt_edit.text.is_empty() and fb.pending_attachments.is_empty() and fb.overlay.is_empty(), "Drafts and changes never cross folders")
	_check(not fb._workspace.find_children("*", "Button", true, false).any(func(b): return b.text == "Close"), "An open game only leads back to Games")
	_check(fb._target_lbl.text.contains("Whole game") and not fb._whole_btn.visible, "With nothing picked the chat targets the whole game")
	fb.selected_item = "crate_1"
	fb._update_controls()
	_check(fb._target_lbl.text.contains("crate_1") and fb._prompt_edit.placeholder_text.contains("crate_1") and fb._whole_btn.visible, "A picked item is named in the chat")
	fb._whole_btn.pressed.emit()
	_check(fb.selected_item.is_empty() and fb._target_lbl.text.contains("Whole game") and not fb._whole_btn.visible, "One click returns the chat to the whole game")
	fb._request_games()
	games._rows.get_child(1).get_child(0).pressed.emit()
	_check(fb.project_dir == first and fb.overlay.id == ov.id and fb._prompt_edit.text == "Keep my edits" and fb.pending_attachments == ["ref.png"], "One click resumes draft, attachments and unapplied changes")
	while fb._view_busy: await process_frame
	fb._request_games()
	_check(games._recent.size() == 3 and games._recent[0].path == first and games._recent[0].opened != "", "History is deduplicated, dated and most recent first")
	var moved := tmp.path_join("moved")
	DirAccess.rename_absolute(other, moved)
	games.refresh()
	var row = games._rows.get_child(1)
	_check(row.get_child(0).disabled and "Missing" in row.get_child(0).text, "Missing game stays listed")
	row.get_child(1).pressed.emit()
	games.refresh()
	_check(games._recent.size() == 2 and DirAccess.dir_exists_absolute(moved) and not DirAccess.dir_exists_absolute(other), "Remove only changes the list")
	var parent := tmp.path_join("games")
	var taken := parent.path_join("Taken")
	DirAccess.make_dir_recursive_absolute(taken)
	BoxIO.write_regular_text(taken, ".keep", "original")
	var blank = games.find_children("*", "Button", true, false).filter(func(b): return b.text == "Blank project").front()
	_check(blank.visible and blank.get_parent() == games._build.get_parent(), "Blank project sits beside Build game")
	blank.pressed.emit()
	var title: LineEdit = games.find_child("BlankProjectName", true, false)
	var folder: Label = games.find_child("BlankProjectParent", true, false)
	_check(folder.text == parent, "Blank projects default to the usual games folder")
	title.text = "Unfinished name"
	folder.text = tmp
	games.find_children("*", "Button", true, false).filter(func(b): return b.text == "Open folder...").front().pressed.emit()
	var picker: FileDialog = fb.find_children("*", "FileDialog", false, false).back()
	picker.dir_selected.emit(taken)
	picker.hide()
	_check(games.message.is_visible_in_tree() and "game subfolder" in games.message.text, "A folder without a game is explained while the blank form is open")
	_check(title.is_visible_in_tree() and title.text == "Unfinished name" and folder.text == tmp and games.prompt.text == "A new game" and not games.prompt.has_focus(), "A rejected folder keeps the blank form and the hidden game prompt untouched")
	folder.text = parent
	title.text = "Taken"
	title.text_submitted.emit(title.text)
	_check(games.visible and title.visible and DirAccess.get_directories_at(taken).is_empty() and BoxIO.read_regular_text(taken, ".keep").text == "original", "Even hidden files keep a folder off limits")
	await process_frame
	await process_frame
	var reason: Label = games.find_children("*", "Label", true, false).filter(func(l): return l.is_visible_in_tree() and "Choose another name or folder" in l.text).front()
	_check(reason != null and reason.size.y >= reason.get_line_height(), "A taken folder is explained with text tall enough to read")
	_check(not FreeMake.create_blank(parent, "../Outside").ok, "A name cannot leave the chosen folder")
	var meadow := parent.path_join("Quiet Meadow")
	DirAccess.make_dir_absolute(meadow)
	title.text = "Quiet Meadow"
	title.text_submitted.emit(title.text)
	while fb._view_busy:
		await process_frame
	_check(fb._workspace.visible and fb.project_dir == meadow and fb.overlay.is_empty() and FreeMake.load_chat(meadow).is_empty(), "Retry opens an empty folder without a model turn")
	_check(fb.index_data.main_scene == "res://world.tscn" and fb.index_data.files.size() == 2 and "one thing" in fb._prompt_edit.placeholder_text and "whole game" in fb._prompt_edit.placeholder_text, "One scene and a chat for either size of request")
	# The Godot editor moves Grove's screen in the tree when its layout changes.
	studio.remove_child(fb)
	studio.add_child(fb)
	if not Needs.skip("free_live_stream_test 3D view check"):
		fb.last_view = {}
		await fb._refresh_view()
		_check(fb.last_view.get("ok", false) and fb._view_rect.texture != null, "The 3D view still loads after the board moves in the tree")
	for i in 30:
		FreeMake.append_chat(meadow, {"role": "user", "text": "Request %d" % i})
	fb._reload_chat_rows()
	fb._render_chat(true)
	for i in 3: await process_frame
	fb._request_games()
	studio.size.x -= 200
	_check(fb._create_blank(parent, "After Chat").is_empty(), "A blank project can follow a long chat")
	while fb._view_busy:
		await process_frame
	for i in 3: await process_frame
	_check(fb._workspace.visible and fb.project_dir == parent.path_join("After Chat") and "No messages yet" in fb._chat_log.get_parsed_text(), "Grove stays open and shows the empty chat")
	studio.size.x += 200
	fb._switch_project_dir(meadow)
	while fb._view_busy:
		await process_frame
	fb._request_games()
	_check(games._recent.front().title == "Quiet Meadow" and games.prompt.text == "A new game", "Blank project is recent and preserves the game draft")
	fb.ask_override = func(_s, _p, _i): return {"raw": "Ready."}
	fb._new_game("A new game")
	var created: String = fb.project_dir
	while fb._view_busy or fb.busy: await process_frame
	_check(created.get_base_dir() == tmp.path_join("games") and DirAccess.dir_exists_absolute(created) and games.prompt.text.is_empty(), "New game gets its own folder and submits the prompt")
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
	fb._flush_chat_render()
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
	fb._flush_chat_render()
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
	fb._flush_chat_render()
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
	fb._flush_chat_render()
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
	fb._flush_chat_render()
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
	fb._flush_chat_render()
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
	var dl := Time.get_ticks_msec() + 30000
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
	fb._flush_chat_render()
	var wait_txt: String = str(fb._chat_log.get_parsed_text())
	_check("Waiting for ChatGPT · 14 s" in wait_txt and "14 s" in fb._status_lbl.text, "Quiet start shows elapsed time and provider being waited for (got: %s)" % wait_txt)

	# Stream thinking + text + partial write_file -> quiet notice clears, live line count appears
	fb._on_stream_thinking("Deep thinking about the harbor lantern.")
	fb._on_stream_text("Writing the lantern script.")
	fb._on_stream_tool({"phase": "start", "id": "t1", "name": "write_file"})
	fb._on_stream_tool({"phase": "delta", "id": "t1", "name": "write_file", "delta": '{"path":"items/world/bar.gd","content":"l1\\nl2\\nl3'})
	fb._flush_chat_render()
	var live_txt: String = str(fb._chat_log.get_parsed_text())
	_check("Waiting for ChatGPT" not in live_txt, "Receiving deltas clears quiet wait message")
	_check("Writing items/world/bar.gd, 3 lines so far" in live_txt, "Streaming write_file shows live line count (got: %s)" % live_txt)

	# Quiet mid-step after receiving tokens
	fake_ms[0] = 31000
	fb._process(1.0)
	fb._flush_chat_render()
	_check("quiet for 7 s" in fb._chat_log.get_parsed_text(), "Quiet gap mid-step reports quiet seconds and total step time")

	# Finish tool check phase -> shows "Running a check"
	fb._on_live_event({"kind": "tool_exec_start", "id": "t2", "name": "finish", "arguments": {"summary": "Done"}})
	fb._flush_chat_render()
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
	fb._flush_chat_render()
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
		fb._on_stream_thinking("Paragraph line %d about dungeon geometry and lighting.\n" % i)
	fb._flush_chat_render()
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
			fb._on_stream_thinking("More incoming thinking delta %d.\n" % j)
			fb._flush_chat_render()
			await process_frame
		_check(vsb.value < 5.0, "Scrolling up is NOT pulled back down by new streaming deltas (scroll=%s, max=%s)" % [str(vsb.value), str(vsb.max_value - vsb.page)])
		# Scrolling part of the way up holds too, by wheel or by scrollbar, while
		# every redraw lays the text out again.
		for how in ["wheel", "scrollbar"]:
			vsb.value = vsb.max_value - vsb.page
			for f in 3:
				await process_frame
			var bottom: float = vsb.value
			if how == "wheel":
				for notch in 3:
					var wheel := InputEventMouseButton.new()
					wheel.button_index = MOUSE_BUTTON_WHEEL_UP
					wheel.pressed = true
					wheel.factor = 1.0
					wheel.position = fb._chat_log.get_global_rect().get_center()
					wheel.global_position = wheel.position
					fb._chat_log.get_viewport().push_input(wheel, true)
			else:
				vsb.value -= vsb.page * 0.5
			var held: float = vsb.value
			_check(held > 20.0 and held < bottom - 20.0, "The %s case starts part of the way up (at %s of %s)" % [how, held, bottom])
			var worst := 0.0
			for j in 15:
				fb._on_stream_thinking("Partway %s delta %d.\n" % [how, j])
				fb._flush_chat_render()
				for f in 3:
					await process_frame
					worst = maxf(worst, absf(vsb.value - held))
			_check(worst < 2.0, "Scrolling part way up by %s holds while text streams (moved %s from %s, bottom %s)" % [how, worst, held, vsb.max_value - vsb.page])
		# Scroll back to bottom -> resumes auto-follow
		vsb.value = vsb.max_value - vsb.page
		await process_frame
		_check(fb._chat_stick_to_bottom, "Scrolling back to bottom re-engages stick-to-bottom")
		for k in 8:
			fb._on_stream_thinking("Follow bottom delta %d.\n" % k)
		fb._flush_chat_render()
		await process_frame
		_check(vsb.value >= (vsb.max_value - vsb.page) - 20.0, "Auto-follows again once back at bottom")
		# Past the size cap, the lines being read stay in view until the reader returns.
		var limits := {"thinking": FreeStream.MAX_THINKING_CHARS, "text": FreeStream.MAX_TEXT_CHARS}
		for part in limits:
			var feed: Callable = fb._on_stream_thinking if part == "thinking" else fb._on_stream_text
			for i in 300:
				feed.call("Long %s line %d about the harbor walls.\n" % [part, i])
			fb._flush_chat_render()
			for f in 3:
				await process_frame
			vsb.value -= vsb.page * 1.5
			await process_frame
			var top_before := _top_chat_line(fb._chat_log)
			_check(("Long %s line" % part) in top_before, "The long %s case starts inside the streamed lines (got: %s)" % [part, top_before])
			for j in 150:
				feed.call("Later %s line %d about the harbor walls.\n" % [part, j])
				if j % 10 == 9:
					fb._flush_chat_render()
					await process_frame
			var top_after := _top_chat_line(fb._chat_log)
			_check(top_after == top_before, "Scrolled-up %s past the cap keeps the same top line (%s -> %s)" % [part, top_before, top_after])
			vsb.value = vsb.max_value - vsb.page
			await process_frame
			feed.call("Back at the newest %s line.\n" % part)
			fb._flush_chat_render()
			await process_frame
			_check(str(fb._stream.active_step()[part]).length() <= limits[part], "Returning to the bottom trims long %s again" % part)
			_check(vsb.value >= (vsb.max_value - vsb.page) - 20.0, "Long %s follows the newest line again" % part)
		# A step that ends while the reader is scrolled up is trimmed as it folds.
		vsb.value -= vsb.page
		await process_frame
		for j in 150:
			fb._on_stream_thinking("Last thinking line %d about the harbor walls.\n" % j)
		var ending: Dictionary = fb._stream.active_step()
		fb._on_live_event({"kind": "step_end", "step": 2, "finished": true, "interrupted": false})
		_check(str(ending.thinking).length() <= FreeStream.MAX_THINKING_CHARS, "A finished step keeps only a bounded tail (len=%d)" % str(ending.thinking).length())

	fb.busy = false
	fb._on_live_event({"kind": "step_end", "step": 2, "finished": true, "interrupted": false})
	fb.close_board()
	while studio.free_board != null:
		await process_frame

func _top_chat_line(label: RichTextLabel) -> String:
	var top := label.get_v_scroll_bar().value
	var line := 0
	while line + 1 < label.get_line_count() and label.get_line_offset(line + 1) <= top + 1.0:
		line += 1
	var span := label.get_line_range(line)
	return label.get_parsed_text().substr(span.x, span.y - span.x).strip_edges()

func test_compaction_keeps_steps_in_order(studio: Control, tmp: String) -> void:
	var proj := tmp.path_join("compaction_proj")
	studio._free_make(proj)
	await process_frame
	var fb = studio.free_board
	FreeMake.append_chat(proj, {"role": "user", "text": "Build a harbor.", "display_text": "Build a harbor."})
	for i in range(1, 9):
		fb._on_live_event({"kind": "step_start", "step": i, "native_tools": true})
		fb._on_live_event({"kind": "model_done", "text": "Reply %d" % i, "tool_calls": []})
		FreeMake.append_chat(proj, {"role": "assistant", "step": i, "text": "Reply %d" % i, "display_text": "Reply %d" % i})
		fb._on_live_event({"kind": "assistant_appended"})
		FreeMake.append_chat(proj, {"role": "tool_results", "step": i, "results": []})
		fb._on_live_event({"kind": "step_end"})

	# The real compactor rewrites thread.jsonl; the board reloads through its usual callback.
	var overlay: Dictionary = FreeMake.open_overlay(proj)
	var ctx := {
		"dirs": FreeMake.layout(proj), "overlay": overlay, "selected_item": "", "notify": Callable(), "cancelled": Callable(),
		"on_chat": func(): fb._reload_chat_rows()
	}
	var before: int = fb._chat_rows.size()
	var summarize := func(_sys: String, _turns: Array, _tools: Array) -> Dictionary: return {"messages": ["Harbor plan so far."]}
	var compacted: bool = await FreeMake._compact_native_chat(proj, summarize, Callable(), "Sys", ctx)
	_check(compacted and fb._chat_rows.size() < before, "Compaction shortens the saved chat")

	fb._on_live_event({"kind": "step_start", "step": 9, "native_tools": true})
	FreeMake.append_chat(proj, {"role": "assistant", "step": 9, "text": "Reply 9", "display_text": "Reply 9"})
	fb._on_live_event({"kind": "assistant_appended"})
	fb._on_live_event({"kind": "step_end"})
	fb._on_live_event({"kind": "step_start", "step": 10, "native_tools": true})
	fb._on_stream_thinking("Live thought.")
	fb._flush_chat_render()
	var shown: String = fb._chat_log.get_parsed_text()
	var last_pos := -1
	var ordered := true
	for i in range(1, 11):
		var at := shown.find("Step %d ·" % i)
		ordered = ordered and at > last_pos
		last_pos = at
	_check(ordered and shown.find("Live thought.") > last_pos, "Steps stay in order with the live step last after compaction (got: %s)" % shown)
	_check(shown.count("Reply 8") == 1, "A step kept by compaction still covers its own reply (got: %s)" % shown)
	fb._on_live_event({"kind": "step_end"})

	for i in 20:
		FreeMake.append_chat(proj, {"role": "status" if i % 2 else "user", "text": "Later row %02d" % i, "display_text": "Later row %02d" % i})
	fb._reload_chat_rows()
	fb._flush_chat_render()
	shown = fb._chat_log.get_parsed_text()
	var missing := range(20).filter(func(i): return "Later row %02d" % i not in shown)
	_check(missing.is_empty(), "No later message is hidden by a step from before compaction (missing: %s)" % str(missing))

	# A rewrite that leaves the row count unchanged still releases replaced rows.
	var rows := FreeMake.load_chat(proj)
	for i in rows.size() - 1:
		rows[i] = {"role": "user", "text": "Fresh row %02d" % i, "display_text": "Fresh row %02d" % i}
	FreeMake.save_chat(proj, rows)
	fb._reload_chat_rows()
	fb._flush_chat_render()
	shown = fb._chat_log.get_parsed_text()
	missing = range(rows.size() - 1).filter(func(i): return "Fresh row %02d" % i not in shown)
	_check(missing.is_empty(), "A same-length rewrite hides no rows (missing: %s)" % str(missing))
	fb.close_board()
	while studio.free_board != null:
		await process_frame

func test_finished_turn_keeps_step_anchors(studio: Control, tmp: String) -> void:
	if Needs.skip("free_live_stream_test finished turn check"):
		return
	var proj := tmp.path_join("anchors_proj")
	studio._free_make(proj)
	await process_frame
	var fb = studio.free_board
	while fb._view_busy: await process_frame
	var state := {"n": 0}
	fb.ask_tools_override = func(_sys: String, _turns: Array, _tools: Array) -> Dictionary:
		state.n += 1
		var id := "call_%d" % state.n
		var reply := {"provider": "openai", "raw_items": [], "messages": ["Reply %d" % state.n], "usage": {"input_tokens": 50, "output_tokens": 25}}
		if state.n % 2:
			reply.tool_calls = [{"id": id, "name": "write_file", "arguments": {"path": "notes.txt", "content": "Plan %d" % state.n}}]
		else:
			reply.tool_calls = [{"id": id, "name": "finish", "arguments": {"summary": "Summary %d" % state.n, "_skip_verify": true}}]
		return reply
	for turn in [1, 2]:
		fb._prompt_edit.text = "Prompt %d" % turn
		await fb._on_send()
		fb._flush_chat_render()
		_check(state.n == turn * 2 and fb._chat_rows == FreeMake.load_chat(proj), "Turn %d leaves the chat equal to the saved conversation" % turn)
		var anchors := []
		for step in fb._stream.steps:
			anchors.append([fb._chat_rows[step.after_row].role, fb._chat_rows[step.assistant_row].get("text", "") if step.assistant_row >= 0 else ""])
		var expected := []
		for i in turn:
			expected.append_array([["user", "Reply %d" % (i * 2 + 1)], ["tool_results", "Reply %d" % (i * 2 + 2)]])
		_check(anchors == expected, "Steps stay beside their own replies after turn %d (got: %s)" % [turn, str(anchors)])
	fb.close_board()
	while studio.free_board != null:
		await process_frame

func test_local_tools_listed_once(studio: Control, tmp: String) -> void:
	var proj := tmp.path_join("local_tools_proj")
	studio._free_make(proj)
	await process_frame
	var fb = studio.free_board
	var overlay: Dictionary = FreeMake.open_overlay(proj)
	var raw := "Working.\n=== FILE: a.gd ===\nextends Node\n=== END FILE ===\n=== ACTIONS ===\n{\"run\":[[\"python3\",\"make.py\"]],\"delete\":[\"old.gd\"]}\n=== END ACTIONS ===\n"
	var ask := func(_sys: String, _prompt: String, _imgs: Array) -> Dictionary:
		fb._on_stream_text(raw)
		return {"raw": raw}
	var adapter: Callable = FreeMake._make_text_adapter(proj, ask, {
		"dirs": FreeMake.layout(proj), "overlay": overlay, "selected_item": "", "notify": Callable(), "cancelled": Callable(),
		"max_ctx": 400000, "tools_summary": "", "internet_note": "", "skip_auto_check": true
	})
	fb._on_live_event({"kind": "step_start", "step": 1, "native_tools": false})
	var reply: Dictionary = await adapter.call("", [], [])
	fb._flush_chat_render()
	_check("Wrote a.gd" in fb._chat_log.get_parsed_text(), "Local tools show while the reply streams")
	fb._on_live_event({"kind": "model_done", "text": "Working.", "tool_calls": reply.tool_calls})
	for tc in reply.tool_calls:
		fb._on_live_event({"kind": "tool_exec_start", "id": tc.id, "name": tc.name, "arguments": tc.arguments})
		fb._on_live_event({"kind": "tool_exec_done", "id": tc.id, "name": tc.name, "is_error": tc.arguments.get("argv", [""])[0] == "python3"})
	fb._flush_chat_render()
	var shown: String = fb._chat_log.get_parsed_text()
	_check(shown.count("•") == 3 and shown.count("• Wrote a.gd") == 1 and shown.count("• Command failed: python3 make.py") == 1 and shown.count("old.gd") == 1, "Each local tool is listed once (got: %s)" % shown)
	fb._on_live_event({"kind": "step_end"})
	_check(fb._chat_log.get_parsed_text().count("a.gd") == 1, "The folded local step names the file once")
	fb.close_board()
	while studio.free_board != null:
		await process_frame

func test_chatgpt_large_file_line_count() -> void:
	var st := FreeStream.new()
	st.begin_step(1, "ChatGPT", true, -1)
	var args := JSON.stringify({"path": "big.gd", "content": "var value := 12345678901234567890\n".repeat(500)})
	_check(args.length() > FreeStream.MAX_ARG_PREFIX_CHARS, "Fixture is larger than the bounded prefix")
	var item := {"type": "function_call", "id": "fc_1", "call_id": "call_1", "name": "write_file", "arguments": ""}
	var reader := PlanProtocol.Completion.new()
	reader._on_tool = st.add_tool_event
	var send := func(ev: Dictionary) -> void:
		reader.line("data: " + JSON.stringify(ev))
		reader.line("")
	send.call({"type": "response.output_item.added", "item": item})
	for i in range(0, args.length(), 1000):
		send.call({"type": "response.function_call_arguments.delta", "item_id": "fc_1", "delta": args.substr(i, 1000)})
	var tool: Dictionary = st.active_step().tools[0]
	_check(FreeStream.describe_tool(tool) == "Writing big.gd, 500 lines so far", "ChatGPT counts every streamed line (got: %s)" % FreeStream.describe_tool(tool))
	send.call({"type": "response.function_call_arguments.done", "item_id": "fc_1", "arguments": args})
	_check(FreeStream.describe_tool(tool) == "Wrote big.gd (500 lines)", "Finished arguments keep the full count (got: %s)" % FreeStream.describe_tool(tool))
	item.arguments = args
	item.status = "completed"
	send.call({"type": "response.output_item.done", "item": item})
	_check(FreeStream.describe_tool(tool) == "Wrote big.gd (500 lines)", "Finished item keeps the full count (got: %s)" % FreeStream.describe_tool(tool))

func test_large_output_and_literal_bbcode() -> void:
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

	# Literal BBCode safety
	var st2 := FreeStream.new()
	st2.begin_step(1, "Venice", true, -1)
	st2.add_text("ACCESS_TOKEN = $Token [url=http://evil]click[/url]")
	var lbl := RichTextLabel.new()
	lbl.bbcode_enabled = false
	st2.render_into(lbl, [], 2000)
	_check("ACCESS_TOKEN = $Token [url=http://evil]click[/url]" in lbl.get_parsed_text(), "Model text and BBCode tags render literally")
	lbl.free()

class CountingStream extends FreeStream:
	var rows_drawn := 0
	var finished_drawn := 0

	func _render_step(lines: Array, step: Dictionary, now_ms: int) -> void:
		if step.done:
			finished_drawn += 1
		super._render_step(lines, step, now_ms)

	func _render_chat_row(lines: Array, row: Dictionary) -> void:
		rows_drawn += 1
		super._render_chat_row(lines, row)

func test_streaming_work() -> void:
	var stream := CountingStream.new()
	var label := RichTextLabel.new()
	label.scroll_following = true
	label.size = Vector2(540, 240)
	root.add_child(label)
	var rows := []
	for i in 200:
		rows.append({"role": "user", "text": "Walkway %d → height ≈ 4 m" % i})
	stream.begin_step(1, "Model", true, rows.size() - 1)
	stream.finish_step()
	stream.begin_step(2, "Model", true, rows.size() - 1)
	stream.render_into(label, rows)
	label.get_content_height()
	_check(stream.rows_drawn == rows.size() and stream.finished_drawn == 1, "Initial render includes the entire chat")
	stream.rows_drawn = 0
	for i in 10:
		stream.add_text("Post %d — steady.\n" % i)
		stream.render_into(label, rows)
		label.get_content_height()
	var shown := label.get_parsed_text()
	_check(stream.rows_drawn == 0 and stream.finished_drawn == 1 and shown.count("Walkway") == 200 and shown.count("Step 1") == 1 and shown.count("Post ") == 10, "Streaming adds all text without laying out finished rows again")
	var answer := "Beginning → " + "walkway ".repeat(2000) + "end"
	stream.add_text(answer)
	rows.append({"role": "assistant", "text": answer})
	stream.link_assistant_row(rows.size() - 1)
	var uid := int(stream.active_step().uid)
	stream.finish_step()
	stream.render_into(label, rows)
	stream.toggle_step(uid)
	stream.render_into(label, rows)
	_check(label.get_parsed_text().count(answer) == 1, "Expanding the step shows its entire saved reply once")
	label.free()

# The picture of one letter, as the text server will draw it.
func _letter(font: FontFile, ch: String) -> PackedByteArray:
	var size := Vector2i(16, 0)
	var glyph := font.get_glyph_index(size.x, ch.unicode_at(0), 0)
	font.render_glyph(0, size, glyph)
	var image := font.get_texture_image(0, size, font.get_glyph_texture_idx(0, size, glyph))
	return image.get_region(Rect2i(font.get_glyph_uv_rect(0, size, glyph))).get_data()

func test_chat_font_keeps_letters_intact() -> void:
	var editor_font := FontFile.new()
	editor_font.data = ThemeDB.fallback_font.data
	var clean := FontFile.new()
	clean.data = editor_font.data
	for ch in "abcdef":
		_letter(editor_font, ch) # The editor has already drawn some text.
	var label := RichTextLabel.new()
	label.add_theme_font_override("normal_font", editor_font)
	root.add_child(label)
	var stream := FreeStream.new()
	stream.render_into(label, [{"role": "user", "text": "Tower → 漢 😀"}])
	# The chat and the rest of the editor now draw new letters in turn.
	var chat_font: Font = stream._font
	while chat_font is FontVariation:
		chat_font = chat_font.base_font
	var chat_letters := "wTpm0123456789"
	var editor_letters := "XYZKLMNOPQRSUV"
	for i in chat_letters.length():
		_letter(editor_font, editor_letters[i])
		_letter(chat_font, chat_letters[i])
	var garbled := ""
	for ch in chat_letters + editor_letters:
		if _letter(editor_font, ch) != _letter(clean, ch) or _letter(chat_font, ch) != _letter(clean, ch):
			garbled += ch
	_check(garbled.is_empty(), "Chat and editor letters are drawn without overlap (garbled: %s)" % garbled)
	label.free()
