extends SceneTree
## Tests Stage 3 (Eyes): visual change detection, shot planning, provider image
## payloads, look-and-fix loops, checkpoints, repeat-state stops, graceful
## fallback on unsupported/refused images, cancel, AI setup toggle, and side-pane reporting.
const Studio = preload("res://addons/grove/studio.gd")
const Store = Studio.Store
const Model = Studio.Model
const Eyes = preload("res://addons/grove/model_eyes.gd")
const P = preload("res://addons/grove/plan_protocol.gd")
const Draft = preload("res://addons/grove/game_draft.gd")

const FAKE_JPG_B64 := "AQIDBA=="

class MockTransport extends "res://addons/grove/model_http.gd":
	var calls := []
	var queue := []
	var ollama_caps := ["completion", "vision"]
	var claude_vision := true

	func play(items:Array):
		queue = items.duplicate()

	func request(node:Node, url:String, _headers:PackedStringArray, payload:String, _timeout:int, _limit:int, reader=null) -> Array:
		var body = Store.parse(payload) if payload else {}
		if url.ends_with("/api/tags"):
			return [HTTPRequest.RESULT_SUCCESS, 200, PackedStringArray(), '{"models":[{"name":"llava:latest"},{"name":"textonly:latest"}]}'.to_utf8_buffer()]
		if url.ends_with("/api/show"):
			var caps = ollama_caps if str(body.get("model", "")).begins_with("llava") else ["completion"]
			return [HTTPRequest.RESULT_SUCCESS, 200, PackedStringArray(), JSON.stringify({"capabilities": caps}).to_utf8_buffer()]
		if url.ends_with("/api/claude/models"):
			return [HTTPRequest.RESULT_SUCCESS, 200, PackedStringArray(), JSON.stringify({"models": [
				{"id": "claude-opus-5-5", "efforts": ["medium", "high"], "effort": "medium", "vision": claude_vision},
				{"id": "claude-text-only", "efforts": [], "effort": "high", "vision": false}
			]}).to_utf8_buffer()]
		_cancelled = false
		calls.append({"url": url, "body": body})
		var next = queue.pop_front() if not queue.is_empty() else {"ops": []}
		if next is Dictionary and next.has("__error"):
			var status := int(next.get("__status", 400))
			var err_payload := {"error": str(next.__error)}
			if next.get("__refused", false): err_payload.refused = true
			return [HTTPRequest.RESULT_SUCCESS, status, PackedStringArray(), JSON.stringify(err_payload).to_utf8_buffer()]
		var raw:String = next if next is String else JSON.stringify(next)
		var cloud := url.ends_with("/responses")
		var ollama := url.ends_with("/api/chat")
		if reader != null:
			if cloud:
				reader.line("data: " + JSON.stringify({"type": "response.output_text.delta", "delta": raw}))
				reader.line("")
			elif ollama:
				reader.line(JSON.stringify({"message": {"content": raw}, "done": false}))
			else:
				reader.line(JSON.stringify({"delta": raw}))
			await node.get_tree().process_frame
			if _cancelled:
				return [HTTPRequest.RESULT_CONNECTION_ERROR]
			if cloud:
				reader.line('data: {"type":"response.completed","response":{"status":"completed"}}')
				reader.line("")
			elif ollama:
				reader.line('{"done":true}')
			else:
				reader.line(JSON.stringify({"raw": raw}))
			return [HTTPRequest.RESULT_SUCCESS, 200, PackedStringArray(), PackedByteArray()]
		await node.get_tree().process_frame
		if _cancelled:
			return [HTTPRequest.RESULT_CONNECTION_ERROR]
		if ollama:
			return [HTTPRequest.RESULT_SUCCESS, 200, PackedStringArray(), JSON.stringify({"message": {"content": raw}, "done": true}).to_utf8_buffer()]
		return [HTTPRequest.RESULT_SUCCESS, 200, PackedStringArray(), JSON.stringify({"raw": raw}).to_utf8_buffer()]

var checks := 0
var failures := 0
var path := "user://model-eyes-test-%s.json" % Time.get_ticks_usec()
var prefs_path := "user://model-eyes-prefs-%s.cfg" % Time.get_ticks_usec()
var screen:Studio
var transport := MockTransport.new()
var captured_batches := []

func _init(): run.call_deferred()

func check(ok:bool, label:String) -> bool:
	checks += 1
	if not ok:
		failures += 1
		printerr("FAILED: ", label)
	return ok

func _fake_capture(world:Dictionary, shots:Array) -> Dictionary:
	captured_batches.append({"world": world.duplicate(true), "shots": shots.duplicate(true)})
	var images := []
	for s in shots:
		images.append({
			"mime_type": "image/jpeg",
			"data": FAKE_JPG_B64,
			"width": s.width,
			"height": s.height
		})
	return {"images": images, "errors": []}

func run():
	var base := Store.blank()
	base.props.lamp = {"name": "Lamp", "kind": "lantern", "zone": "main", "pos": [2, -2], "color": "#cc9944"}
	base.actors.hana = {"name": "Dr. Hana Seo", "zone": "main", "pos": [-1, -2], "role": "Surgeon", "color": "#6688aa", "rig": {"style": "traveler"}, "dialogue": "hana_hi"}
	base.dialogue.hana_hi = {"speaker": "hana", "text": "Look closely.", "choices": []}
	if not check(not Store.export_world(base, path), "Create disposable world"):
		quit(1)
		return

	test_planning_and_wire_formats(base)

	screen = Studio.new()
	screen.db = Store.new(path)
	screen.model.eyes_prefs_path = prefs_path
	screen.model._transport = transport
	screen.model.plan_account._transport = transport
	screen.model.eyes_capture = _fake_capture
	root.add_child(screen)
	await process_frame

	await test_ai_setup_toggle()
	await test_single_edit_look_and_fix()
	await test_followup_context_stays_focused()
	await test_model_look_request()
	await test_repeat_state_and_non_visual()
	await test_specialist_and_acting()
	await test_whole_game_checkpoints()
	await test_providers_and_graceful_fallback()
	await test_cancel_keeps_last_good_preview()

	screen.free()
	for suffix in ["", ".bak", ".grove-tmp"]:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(path + suffix))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(prefs_path))
	print("Model eyes · %d checks, %d failures" % [checks, failures])
	quit(int(failures > 0))


func test_planning_and_wire_formats(base:Dictionary):
	# Non-visual change produces no shots.
	var text_edit := base.duplicate(true)
	text_edit.dialogue.hana_hi.text = "Updated line only."
	var non_vis := Eyes.analyze_changes(base, text_edit, [{"op": "patch", "table": "dialogue", "id": "hana_hi", "value": {"text": "Updated line only."}}])
	check(not non_vis.has_visual, "Dialogue text edit is non-visual")

	# Dialogue expression change targets speaker actor with expression_line.
	var expr_edit := base.duplicate(true)
	expr_edit.dialogue.hana_hi.expression = {"mood": "worried", "intensity": 0.9}
	var expr_vis := Eyes.analyze_changes(base, expr_edit, [{"op": "patch", "table": "dialogue", "id": "hana_hi", "value": {"expression": {"mood": "worried", "intensity": 0.9}}}])
	check(expr_vis.has_visual and expr_vis.actors == ["hana"] and expr_vis.expression_lines.get("hana") == "hana_hi", "Dialogue expression targets speaker actor")
	var expr_shots:Array = Eyes.plan_shots(expr_edit, expr_vis).shots
	check(expr_shots.size() == 3 and expr_shots[0].angle == "face" and expr_shots[0].lighting == "neutral" and expr_shots[2].angle == "surroundings" and expr_shots[2].lighting == "scene", "Expression-only change plans face + close-up + in-scene surroundings")

	# Ordinary prop gets 3 neutrally lit close-ups + 1 in-scene surroundings.
	var prop_edit := base.duplicate(true)
	prop_edit.props.lamp.scale = 1.6
	var prop_vis := Eyes.analyze_changes(base, prop_edit, [{"op": "patch", "table": "props", "id": "lamp", "value": {"scale": 1.6}}])
	var prop_shots:Array = Eyes.plan_shots(prop_edit, prop_vis).shots
	check(prop_shots.size() == 4, "Changed prop plans 4 shots")
	check(prop_shots[0].lighting == "neutral" and prop_shots[1].lighting == "neutral" and prop_shots[2].lighting == "neutral" and prop_shots[3].lighting == "scene" and prop_shots[3].angle == "surroundings", "Prop gets 3 neutral close-ups + 1 in-scene surroundings")
	check(prop_shots[0].width == 512 and prop_shots[0].height == 512 and prop_shots[3].width == 512 and prop_shots[3].height == 384, "Close-ups 512x512, surroundings 512x384")

	# Talking + moving actor gets front 3/4, back 3/4, face, pose, surroundings (5 shots).
	var actor_edit := base.duplicate(true)
	actor_edit.actors.hana.color = "#446688"
	var actor_vis := Eyes.analyze_changes(base, actor_edit, [{"op": "patch", "table": "actors", "id": "hana", "value": {"color": "#446688"}}])
	var actor_shots:Array = Eyes.plan_shots(actor_edit, actor_vis).shots
	var angles := actor_shots.map(func(s): return str(s.angle))
	check(actor_shots.size() == 5 and "face" in angles and "pose" in angles and "surroundings" in angles, "Talking/moving actor plans close-ups + face + pose + surroundings")

	# Whole place gets arrival + overview in scene lighting.
	var zone_edit := base.duplicate(true)
	zone_edit.zones.main.style = "industrial"
	var zone_vis := Eyes.analyze_changes(base, zone_edit, [{"op": "patch", "table": "zones", "id": "main", "value": {"style": "industrial"}}])
	var zone_shots:Array = Eyes.plan_shots(zone_edit, zone_vis).shots
	check(zone_shots.size() == 2 and zone_shots[0].angle == "arrival" and zone_shots[1].angle == "overview" and zone_shots[0].lighting == "scene" and zone_shots[1].lighting == "scene", "Zone change plans in-scene arrival + overview")

	# Whole-record comparison detects arbitrary future fields (e.g. Stage 1 sculpt/skeleton fields) without a field list.
	var stage1_edit := base.duplicate(true)
	stage1_edit.props.lamp.sculpt = {"parts": [{"shape": "dome"}]}
	var stage1_vis := Eyes.analyze_changes(base, stage1_edit, [{"op": "patch", "table": "props", "id": "lamp", "value": {"sculpt": {"parts": [{"shape": "dome"}]}}}])
	check(stage1_vis.has_visual and stage1_vis.props == ["lamp"], "Unknown/Stage-1 prop field triggers visual review via whole-record diff")
	check(Eyes.visual_fingerprint(base) != Eyes.visual_fingerprint(stage1_edit), "Whole-record visual fingerprint reflects Stage-1 fields")

	# On-start hidden actors (such as a player avatar hidden by script) are detected for arrival capture.
	var scripted := base.duplicate(true)
	scripted.scripts = {"intro": {"name": "Intro", "source": "on start:\n    hide(\"hana\")\n"}}
	var start_objs := Eyes._start_objects(Eyes.Playable.world(scripted))
	check(start_objs.get("actors.hana", {}).get("hidden", false) == true, "Arrival helper detects objects hidden by on-start scripts")

	# Look parser handles named angles, custom [yaw, pitch], zone angles, invalid targets, and 4-view cap.
	var parsed_one := Eyes.parse_look_request({"target": "props.lamp", "angle": [45, 25]}, base)
	check(parsed_one.shots.size() == 1 and parsed_one.shots[0].angle == [45.0, 25.0] and parsed_one.errors.is_empty(), "Single custom [yaw, pitch] look request")
	var parsed_many := Eyes.parse_look_request([
		{"target": "actors.hana", "angle": "face"},
		{"target": "zones.main", "angle": "arrival"},
		{"target": "props.lamp", "angle": "left"},
		{"target": "props.lamp", "angle": "top"},
		{"target": "props.lamp", "angle": "back"}
	], base)
	check(parsed_many.shots.size() == 4 and parsed_many.shots[1].lighting == "scene" and parsed_many.errors.size() == 1, "Look caps at 4 views per turn")
	var parsed_bad := Eyes.parse_look_request({"target": "props.missing", "angle": "front"}, base)
	check(parsed_bad.shots.is_empty() and not parsed_bad.errors.is_empty(), "Unknown look target reported cleanly")

	# OpenAI Responses API format (text-only unchanged; with images uses input_text + input_image data URL).
	var req_text := P.request("gpt-5.4", "Sys", "Hello", "medium")
	check(req_text.input[0].content is String and req_text.input[0].content == "Hello", "OpenAI text-only stays plain string")
	var req_img := P.request("gpt-5.4", "Sys", "Inspect", "medium", [{"label": "Picture 1", "mime_type": "image/jpeg", "data": FAKE_JPG_B64}])
	check(req_img.input[0].content is Array and req_img.input[0].content.size() == 3, "OpenAI multimodal uses content array")
	check(req_img.input[0].content[0] == {"type": "input_text", "text": "Inspect"}, "OpenAI input_text block")
	check(req_img.input[0].content[2] == {"type": "input_image", "image_url": "data:image/jpeg;base64," + FAKE_JPG_B64, "detail": "auto"}, "OpenAI input_image data URL")

	# Ollama chat message format uses raw base64 images array without data URI prefix.
	var ollama_msg := Model._ollama_user_message("Check lamp", [{"label": "Picture 1 (neutral)", "mime_type": "image/jpeg", "data": FAKE_JPG_B64}])
	check(ollama_msg.get("images") == [FAKE_JPG_B64] and "Picture 1 (neutral)" in ollama_msg.content, "Ollama /api/chat uses raw base64 images array and captions")


func test_ai_setup_toggle():
	check(screen.model.visual_review == true, "Visual review is on by default")
	screen._ai_setup()
	var board = screen.get_node("LaunchTools")
	check(board.visual_toggle != null and board.visual_toggle.button_pressed == true, "AI setup shows plain on/off visual review toggle, on by default")
	board.visual_toggle.button_pressed = false
	check(screen.model.visual_review == false, "Turning off AI setup toggle disables visual review")
	# Off toggle persists across an editor restart (fresh Studio reading the same prefs file).
	board.close()
	await process_frame
	var restarted := Studio.new()
	restarted.db = Store.new(path)
	restarted.model.eyes_prefs_path = prefs_path
	root.add_child(restarted)
	await process_frame
	check(restarted.model.visual_review == false, "Disabled visual review toggle persists after editor restart")
	restarted._ai_setup()
	var board2 = restarted.get_node("LaunchTools")
	check(board2.visual_toggle.button_pressed == false, "Reopened AI setup after restart shows saved off state")
	board2.visual_toggle.button_pressed = true
	board2.close()
	await process_frame
	restarted.free()
	check(Eyes.load_enabled(prefs_path) == true, "Re-enabling visual review toggle persists to disk")
	screen.model.visual_review = false
	# Off toggle skips all pictures on a visual edit.
	screen._set_ai("claude", "claude-opus-5-5", "medium", true, true)
	transport.calls.clear()
	captured_batches.clear()
	transport.play([{"ops": [{"op": "patch", "table": "props", "id": "lamp", "value": {"scale": 1.5}}]}])
	screen._select("props", "lamp")
	screen.input.text = "Make the lamp taller."
	await screen._submit()
	check(captured_batches.is_empty() and transport.calls.size() == 1, "Toggle off sends zero pictures")
	screen._discard()
	screen.model.visual_review = true
	Eyes.save_enabled(true, prefs_path)


func test_single_edit_look_and_fix():
	screen._set_ai("claude", "claude-opus-5-5", "medium", true, true)
	transport.calls.clear()
	captured_batches.clear()
	var live_events := []
	var record_event := func(ev:Dictionary): live_events.append(ev)
	screen.model.visual_review_event.connect(record_event)
	# Reply 1 builds edit; Reply 2 sees 4 pictures and fixes color; Reply 3 sees updated pictures and says done.
	transport.play([
		{"ops": [{"op": "patch", "table": "props", "id": "lamp", "value": {"scale": 1.8}}]},
		{"ops": [{"op": "patch", "table": "props", "id": "lamp", "value": {"color": "#ffdd88"}}]},
		{"ops": []}
	])
	screen._select("props", "lamp")
	screen.input.text = "Make the lamp taller and warmly lit."
	await screen._submit()
	screen.model.visual_review_event.disconnect(record_event)
	check(transport.calls.size() == 3, "Edit -> visual fix -> visual done takes 3 calls")
	check(captured_batches.size() == 2, "Captured pictures after initial edit and after fix")
	check(not transport.calls[0].body.has("images"), "Initial call is text-only")
	check(transport.calls[1].body.get("images", []).size() == 4, "Second call sends 4 pictures to Claude bridge")
	check("Fix ONLY mistakes related to the user's request" in transport.calls[1].body.prompt, "Visual prompt tells model not to restyle unrelated parts")
	check("neutrally lit close-up" in transport.calls[1].body.prompt and "in-scene lighting and fog" in transport.calls[1].body.prompt, "Visual prompt distinguishes neutral close-ups from in-scene views")
	check(screen.pending.world.props.lamp.scale == 1.8 and screen.pending.world.props.lamp.color == "#ffdd88", "Preview contains initial edit plus visual fix")
	var review_text := screen.info.get_parsed_text()
	check("VISUAL REVIEW" in review_text and "Sent 8 pictures across 2 passes" in review_text, "Side pane review shows total picture count and passes")
	check("Color Lamp #ffdd88" in review_text, "Side pane review shows what the model changed because of pictures")
	check(live_events.any(func(e): return e.get("kind") == "sent") and live_events.any(func(e): return e.get("kind") == "changed"), "Live stream received sent and changed visual events")
	check(screen.revision.button.visible, "Revise remains available on single edit after visual review")
	screen._discard()


func test_followup_context_stays_focused():
	# Populate a distant zone with many records; a focused visual follow-up without "next"
	# must keep the same compact record set as the initial edit instead of dumping the whole game.
	var big:Dictionary = screen.db.world.duplicate(true)
	big.zones.far = {"name": "Far Harbor", "style": "industrial"}
	for i in 25:
		big.props["far_crate_%d" % i] = {"name": "Far Crate %d" % i, "kind": "crate", "zone": "far", "pos": [i * 2, -4], "text": "Distant cargo payload %d." % i}
		big.dialogue["far_line_%d" % i] = {"speaker": "hana", "text": "Distant line number %d with extra narrative details." % i, "choices": []}
	var saved_world:Dictionary = screen.db.world.duplicate(true)
	screen.db.world = big
	screen._set_ai("claude", "claude-opus-5-5", "medium", true, true)
	transport.calls.clear()
	captured_batches.clear()
	transport.play([
		{"ops": [{"op": "patch", "table": "zones", "id": "main", "value": {"style": "industrial"}}]},
		{"ops": []}
	])
	screen._select("zones", "main")
	screen.input.text = "Switch main to industrial style."
	await screen._submit()
	check(transport.calls.size() == 2, "Focused zone edit sends 1 edit reply + 1 visual follow-up")
	var p0 := str(transport.calls[0].body.get("prompt", ""))
	var p1 := str(transport.calls[1].body.get("prompt", ""))
	var ctx0 := Store.parse(p0.get_slice("Project data (relevant_records are [table,id,value]): ", 1).get_slice("\n", 0))
	var ctx1 := Store.parse(p1.get_slice("Project data (relevant_records are [table,id,value]): ", 1).get_slice("\n", 0))
	check(not ctx0.get("other_ids", []).is_empty() and not ctx1.get("other_ids", []).is_empty(), "Visual follow-up keeps distant records in other_ids instead of expanding full_records")
	check(ctx1.get("relevant_records", []).size() == ctx0.get("relevant_records", []).size(), "Visual follow-up carries the same small record count as the focused edit")
	check("Distant cargo payload 0." not in p1 and "Distant line number 0" not in p1, "Visual follow-up omits unrelated distant zone records")
	check(p1.length() < p0.length() + 4000, "Visual follow-up prompt stays compact instead of growing to whole-game size")
	screen._discard()
	screen.db.world = saved_world


func test_model_look_request():
	screen._set_ai("gemini", "gemini-helium", "high", true, true)
	transport.calls.clear()
	captured_batches.clear()
	transport.play([
		{"ops": [{"op": "patch", "table": "props", "id": "lamp", "value": {"yaw": 90}}]},
		{"ops": [], "look": {"target": "props.lamp", "angle": "back"}},
		{"ops": [{"op": "patch", "table": "props", "id": "lamp", "value": {"yaw": 180}}]},
		{"ops": []}
	])
	screen._select("props", "lamp")
	screen.input.text = "Turn the lamp around."
	await screen._submit()
	check(transport.calls.size() == 4 and captured_batches.size() == 3, "Model look request fetches extra angle before fixing")
	check(transport.calls[2].url.ends_with("/api/gemini/plan") and transport.calls[2].body.get("images", []).size() == 1, "Gemini receives single requested look picture")
	check("back" in transport.calls[2].body.images[0].label, "Requested angle label matches back view")
	check(screen.pending.world.props.lamp.yaw == 180, "Model fix after requested view kept in preview")
	screen._discard()

	# A mistyped target goes back to the model, with pictures of any fix beside it.
	transport.calls.clear()
	captured_batches.clear()
	transport.play([
		{"ops": [{"op": "patch", "table": "props", "id": "lamp", "value": {"yaw": 90}}]},
		{"ops": [{"op": "patch", "table": "props", "id": "lamp", "value": {"yaw": 45}}], "look": {"target": "props.lampp"}},
		{"look": {"target": "props.lampp"}},
		{}
	])
	screen._select("props", "lamp")
	screen.input.text = "Turn the lamp around."
	await screen._submit()
	check(transport.calls.size() == 4 and captured_batches.size() == 2, "A bad look request neither ends the review nor skips the changed preview")
	check("props.lampp" in transport.calls[2].body.prompt and transport.calls[2].body.get("images", []).size() == 4, "Look error accompanies pictures of the fix")
	check("props.lampp" in transport.calls[3].body.prompt and not transport.calls[3].body.has("images"), "Look error alone goes back to the model")
	screen._discard()


func test_repeat_state_and_non_visual():
	screen._set_ai("claude", "claude-opus-5-5", "medium", true, true)
	# Non-visual edit triggers zero pictures.
	transport.calls.clear()
	captured_batches.clear()
	transport.play([{"ops": [{"op": "patch", "table": "dialogue", "id": "hana_hi", "value": {"text": "Stay quiet."}}]}])
	screen._select("dialogue", "hana_hi")
	screen.input.text = "Change Hana's line."
	await screen._submit()
	check(transport.calls.size() == 1 and captured_batches.is_empty(), "Non-visual dialogue text edit skips pictures")
	screen._discard()

	# Cycling A -> B -> A stops cleanly on repeat visual state (no infinite loop, no fixed round cap).
	transport.calls.clear()
	captured_batches.clear()
	transport.play([
		{"ops": [{"op": "patch", "table": "props", "id": "lamp", "value": {"color": "#112233"}}]},
		{"ops": [{"op": "patch", "table": "props", "id": "lamp", "value": {"color": "#445566"}}]},
		{"ops": [{"op": "patch", "table": "props", "id": "lamp", "value": {"color": "#112233"}}]},
		{"ops": [{"op": "patch", "table": "props", "id": "lamp", "value": {"color": "#999999"}}]}
	])
	screen._select("props", "lamp")
	screen.input.text = "Tune the lamp tint."
	await screen._submit()
	check(transport.calls.size() == 3 and captured_batches.size() == 2, "Repeating an earlier visual state ends the loop cleanly")
	check("returned to an earlier state" in screen.info.get_parsed_text(), "Repeat-state stop explained in review")
	screen._discard()


func test_specialist_and_acting():
	screen._set_ai("claude", "claude-opus-5-5", "medium", true, true)
	# Visual specialist (@textures) inspects and refines.
	transport.calls.clear()
	captured_batches.clear()
	transport.play([{"texture": "rust"}, {"color": "#b4653c"}, {}])
	screen._select("props", "lamp")
	screen.input.text = "@textures Make it rusty bronze."
	await screen._submit()
	check(transport.calls.size() == 3 and captured_batches.size() == 2, "Visual specialist runs look-fix-done loop")
	check(screen.pending.world.props.lamp.texture == "rust" and screen.pending.world.props.lamp.color == "#b4653c", "Specialist visual fix merged into preview")
	var proposal := Store.parse(screen.pending.model_request.proposal)
	check(Store.apply(screen.db.world, proposal).world.props.lamp == screen.pending.world.props.lamp, "Revise starts from every edit in the preview")
	screen._discard()

	# An empty object ends the picture review for a role that otherwise needs ops.
	transport.calls.clear()
	captured_batches.clear()
	transport.play([{"ops": [{"op": "patch", "table": "props", "id": "lamp", "value": {"scale": 1.4}}]}, {}])
	screen._select("props", "lamp")
	screen.input.text = "@level Make it bigger."
	await screen._submit()
	check(transport.calls.size() == 2 and not "Expected a JSON object" in screen.info.get_parsed_text(), "{} means the preview looks right for @level")
	check("No further changes needed" in screen.info.get_parsed_text(), "Side pane reports a finished review without changes")
	screen._discard()

	# Revise after a picture fix accepts the room's saved ops proposal.
	var saved_world:Dictionary = screen.db.world
	screen.db.world = saved_world.duplicate(true)
	screen.db.world.props.cube = {"name": "Cube", "kind": "box", "zone": "main", "pos": [12, 12]}
	transport.calls.clear()
	transport.play([
		{"room": {"type": "workshop", "name": "Print shop", "doors": ["front"], "items": [{"kind": "chair", "name": "Stool", "pos": [0, 0]}]}},
		{"ops": [{"op": "patch", "table": "props", "id": "cube", "value": {"color": "#887766"}}]},
		{}
	])
	screen._select("props", "cube")
	screen.input.text = "@structures Turn this cube into a print shop."
	await screen._submit()
	if check(transport.calls.size() == 3 and screen.pending and screen.pending.world.props.cube.get("color") == "#887766", "Room is built, pictured and fixed"):
		var room_ops:Array = Store.parse(screen.pending.model_request.proposal).ops
		room_ops.append({"op": "patch", "table": "props", "id": "cube", "value": {"color": "#332211"}})
		var expected:Dictionary = Store.apply(screen.db.world, {"ops": room_ops}).world
		transport.calls.clear()
		transport.play([{"ops": room_ops}, {}])
		screen.revision.button.pressed.emit()
		screen.revision.text = "Make it darker."
		screen.revision.text_submitted.emit(screen.revision.text)
		while screen.busy: await process_frame
		check(transport.calls.size() == 2 and screen.pending.world.props.cube == expected.props.cube and screen.pending.world.props.keys() == expected.props.keys(), "Revised room ops are accepted without a correction")
	screen._discard()
	screen.db.world = saved_world

	# Non-visual specialist (@writing) skips pictures.
	transport.calls.clear()
	captured_batches.clear()
	transport.play([{"text": "Watch the stairs."}])
	screen._select("dialogue", "hana_hi")
	screen.input.text = "@writing Make it briefer."
	await screen._submit()
	check(transport.calls.size() == 1 and captured_batches.is_empty(), "Non-visual @writing specialist skips pictures")
	screen._discard()


func test_whole_game_checkpoints():
	screen._set_ai("claude", "claude-opus-5-5", "medium", true, true)
	transport.calls.clear()
	captured_batches.clear()
	# Reply 1 builds main (with next); Reply 2 adds more to main (with next, still same zone -> NO picture yet!);
	# Reply 3 starts harbor (with next -> zone handoff triggers checkpoint for main!);
	# Reply 4 finishes quests (no next -> end-of-build checkpoint for harbor!); Reply 5 says done.
	transport.play([
		{"next": "Furnish main.", "ops": [
			{"op": "project", "value": {"title": "Dockside"}},
			{"op": "put", "table": "props", "id": "pier_lamp", "value": {"name": "Pier Lamp", "zone": "main", "kind": "lantern", "pos": [0, -3]}}
		]},
		{"next": "Build harbor.", "ops": [
			{"op": "put", "table": "props", "id": "pier_crate", "value": {"name": "Crate", "zone": "main", "kind": "crate", "pos": [2, -3]}}
		]},
		{"next": "Add goal.", "ops": [
			{"op": "put", "table": "zones", "id": "harbor", "value": {"name": "Harbor", "style": "industrial"}},
			{"op": "put", "table": "props", "id": "crane", "value": {"name": "Crane", "zone": "harbor", "kind": "tower", "pos": [0, -6]}}
		]},
		{"ops": [
			{"op": "put", "table": "goals", "id": "dock", "value": {"name": "Inspect pier", "steps": [{"on": "interact", "target": "pier_lamp", "label": "Check lamp"}]}}
		]},
		{"ops": []}
	])
	screen._file_command(61)
	screen.input.text = "A small harbor town."
	await screen._submit()
	check(transport.calls.size() == 5, "Whole-game build completes with checkpoints and final check")
	check(not transport.calls[0].body.has("images") and not transport.calls[1].body.has("images") and not transport.calls[2].body.has("images"), "No premature pictures while still building the same zone")
	check(transport.calls[3].body.get("images", []).size() == 2 and "zones.main" in transport.calls[3].body.images[0].label, "Zone handoff sends main arrival + overview checkpoint")
	check(transport.calls[4].body.get("images", []).size() == 2 and "zones.harbor" in transport.calls[4].body.images[0].label, "End of build sends remaining unreviewed harbor arrival + overview")
	check("VISUAL REVIEW" in screen.info.get_parsed_text() and "Sent 4 pictures across 2 passes" in screen.info.get_parsed_text(), "Whole-game review reports checkpoint pictures")
	screen._discard()

	# A view of one object leaves the unpictured zone pending, and {} at a checkpoint keeps building.
	transport.calls.clear()
	captured_batches.clear()
	transport.play([
		{"next": "Build harbor.", "ops": [
			{"op": "put", "table": "props", "id": "pier_lamp", "value": {"name": "Pier Lamp", "zone": "main", "kind": "lantern", "pos": [0, -3]}}
		]},
		{"next": "Finish harbor.", "ops": [
			{"op": "put", "table": "zones", "id": "harbor", "value": {"name": "Harbor", "style": "industrial"}}
		]},
		{"next": "Finish harbor.", "look": {"target": "props.pier_lamp"}, "ops": [
			{"op": "put", "table": "props", "id": "crane", "value": {"name": "Crane", "zone": "harbor", "kind": "tower", "pos": [0, -6]}}
		]},
		{},
		{"ops": []},
		{}
	])
	screen.input.text = "A small harbor town."
	await screen._submit()
	check(transport.calls.size() == 6 and "Finish harbor." in str(transport.calls[4].body.get("prompt", "")), "{} at a checkpoint keeps the note on what is left")
	check(transport.calls.size() == 6 and transport.calls[5].body.get("images", []).size() == 2 and "zones.harbor" in transport.calls[5].body.images[0].label, "End of build still pictures harbor after a view of main")
	screen._discard()
	screen._reset_input_mode()


func test_providers_and_graceful_fallback():
	# 1. ChatGPT plan receives input_image data URLs.
	var account = screen.model.plan_account
	account.identity = "test"
	account._client = "test"
	account._access = "fixture"
	account._scope = P.SCOPES
	account._until = int(Time.get_unix_time_from_system()) + 600
	account.selected = "gpt-5.4"
	account.catalog = [{"slug": "gpt-5.4"}]
	account.enabled = true
	screen._set_ai("chatgpt", "gpt-5.4", "medium", false, true)
	transport.calls.clear()
	captured_batches.clear()
	transport.play([
		{"ops": [{"op": "patch", "table": "props", "id": "lamp", "value": {"scale": 1.3}}]},
		{"ops": []}
	])
	screen._select("props", "lamp")
	screen.input.text = "Scale up the lamp."
	await screen._submit()
	check(transport.calls.size() == 2 and transport.calls[1].url.ends_with("/responses"), "ChatGPT sends visual follow-up to Responses API")
	var content = transport.calls[1].body.input[0].content
	check(content is Array and content.any(func(p): return p is Dictionary and p.get("type") == "input_image"), "ChatGPT payload includes input_image blocks")
	screen._discard()
	account.enabled = false

	# 2. Ollama vision model receives raw base64 images; non-vision Ollama notes once and carries on.
	screen._set_ai("ollama", "llava:latest", "", false, true)
	transport.calls.clear()
	captured_batches.clear()
	transport.play([
		{"ops": [{"op": "patch", "table": "props", "id": "lamp", "value": {"scale": 1.2}}]},
		{"ops": []}
	])
	screen.input.text = "Slightly taller lamp."
	await screen._submit()
	check(transport.calls.size() == 2 and transport.calls[1].body.messages[1].get("images", []).size() == 4, "Ollama vision model receives raw base64 images")
	screen._discard()

	screen._set_ai("ollama", "textonly:latest", "", false, true)
	transport.calls.clear()
	captured_batches.clear()
	transport.play([{"ops": [{"op": "patch", "table": "props", "id": "lamp", "value": {"scale": 1.25}}]}])
	await screen._submit()
	check(transport.calls.size() == 1 and captured_batches.is_empty(), "Non-vision Ollama model skips pictures")
	check("does not report vision support" in screen.info.get_parsed_text(), "Non-vision Ollama says so once in review")
	screen._discard()

	# 3. GGUF skips pictures and says so once.
	screen._set_ai("gguf", "local.gguf", "", true, false)
	transport.calls.clear()
	captured_batches.clear()
	transport.play([{"ops": [{"op": "patch", "table": "props", "id": "lamp", "value": {"scale": 1.15}}]}])
	await screen._submit()
	check(transport.calls.size() == 1 and captured_batches.is_empty(), "GGUF skips pictures")
	check("GGUF models do not accept pictures" in screen.info.get_parsed_text(), "GGUF notes text-only once")
	screen._discard()

	# 4. Refused or failed image send NEVER fails the run and keeps the built preview.
	screen._set_ai("claude", "claude-opus-5-5", "medium", true, true)
	transport.calls.clear()
	captured_batches.clear()
	transport.play([
		{"ops": [{"op": "patch", "table": "props", "id": "lamp", "value": {"scale": 1.7}}]},
		{"__error": "Claude declined this request.", "__status": 502, "__refused": true}
	])
	await screen._submit()
	check(screen.pending and screen.pending.world.props.lamp.scale == 1.7, "Refused image review never fails run and keeps built preview")
	check("Visual review skipped" in screen.info.get_parsed_text(), "Refused image review explained cleanly")
	check(not "No further changes needed" in screen.info.get_parsed_text(), "Refused pictures are not reported as inspected")
	screen._discard()


func test_cancel_keeps_last_good_preview():
	screen._set_ai("claude", "claude-opus-5-5", "medium", true, true)
	transport.calls.clear()
	captured_batches.clear()
	transport.play([
		{"ops": [{"op": "patch", "table": "props", "id": "lamp", "value": {"scale": 1.9}}]},
		{"ops": [{"op": "patch", "table": "props", "id": "lamp", "value": {"scale": 2.5}}]}
	])
	var cancel_on_pic := func(ev:Dictionary):
		if ev.get("kind") == "sent":
			screen.cancel_plan.pressed.emit()
	screen.model.visual_review_event.connect(cancel_on_pic)
	screen._select("props", "lamp")
	screen.input.text = "Resize the lamp."
	await screen._submit()
	screen.model.visual_review_event.disconnect(cancel_on_pic)
	check(screen.pending and screen.pending.world.props.lamp.scale == 1.9, "Cancel during visual review keeps the last good preview")
	check(not "No further changes needed" in screen.info.get_parsed_text(), "A cancelled review is not reported as inspected")
	screen._discard()
