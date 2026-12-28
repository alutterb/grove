extends SceneTree
## End-to-end free-making workflow, memory/summary, retry/fatal-stop,
## item deduplication, Stop cancellation races, interim commentary, and Studio/FreeBoard UI tests.

const BoxIO = preload("res://addons/grove/box_io.gd")
const Sandbox = preload("res://addons/grove/sandbox.gd")
const Needs = preload("res://tests/sandbox_needs.gd")
const Fetch = preload("res://addons/grove/free_fetch.gd")
const Index = preload("res://addons/grove/free_index.gd")
const FreeMake = preload("res://addons/grove/free_make.gd")
const Model = preload("res://addons/grove/model.gd")
const Studio = preload("res://addons/grove/studio.gd")
const Store = preload("res://addons/grove/workspace.gd")
const ChatGPTPlan = preload("res://addons/grove/chatgpt_plan.gd")
const PlanProtocol = preload("res://addons/grove/plan_protocol.gd")

var checks := 0
var failures := 0

class MockModel:
	extends "res://addons/grove/model.gd"
	var sent := []
	var reply_text := "Plain prose reply."
	func _http(url: String, body: Dictionary = {}) -> Dictionary:
		if url.ends_with("/api/tags"):
			return {"models": [{"name": "local:latest"}]}
		sent.append({"url": url, "body": body})
		if url.ends_with("/api/chat"):
			return {"message": {"content": reply_text}}
		return {"raw": reply_text}

func _check(cond: bool, msg: String) -> void:
	checks += 1
	if not cond:
		failures += 1
		printerr("FAILED: ", msg)

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	if Needs.skip("free_make_workflow_test"):
		quit(0)
		return
	var host := Node.new()
	root.add_child(host)
	var tmp := OS.get_temp_dir().path_join("grove-fm-wf-test-%d" % OS.get_process_id())
	Sandbox.remove_tree(tmp)
	DirAccess.make_dir_recursive_absolute(tmp)

	test_parse_and_safe_decode()
	await test_model_memory_summary_scripts_and_play(host, tmp)
	await test_dropped_reply_recovery_and_fatal_stops(host, tmp)
	await test_item_list_no_duplicates_and_files_linked(host, tmp)
	await test_stop_cancellation_races_and_preview(host, tmp)
	await test_interim_messages_kept_in_chat_and_summary(host, tmp)
	await test_model_and_studio_ui(tmp)
	await test_board_selection_and_kept_changes(tmp)
	await test_board_keeps_code_spawned_items(tmp)
	await test_board_play_waits_for_import(tmp)

	Sandbox.remove_tree(tmp)
	host.queue_free()
	await process_frame
	if failures == 0:
		print("PASS free_make_workflow_test: %d checks, 0 failures" % checks)
		quit(0)
	else:
		printerr("FAILED free_make_workflow_test: %d checks, %d failures" % [checks, failures])
		quit(1)

func test_parse_and_safe_decode() -> void:
	var reply := """Here is your scene with "quotes" and \\backslashes\\.
=== FILE: scenes/a.gd ===
extends Node3D
var msg := "hello\\nworld"
=== END FILE ===
=== ACTIONS ===
{"run":[["godot","--headless","--import"]],"show":["out/p.png"]}
=== END ACTIONS ===
"""
	var parsed := FreeMake.parse_reply(reply)
	_check(parsed.errors.is_empty(), "parse_reply parses valid prose + FILE + ACTIONS")
	_check(parsed.files.has("scenes/a.gd") and "var msg := \"hello\\nworld\"" in parsed.files["scenes/a.gd"], "FILE block preserves raw text without JSON escaping")
	_check(parsed.actions.get("show", []) == ["out/p.png"], "ACTIONS JSON parsed")
	_check(not FreeMake.parse_reply("=== FILE: bad.gd ===\nextends Node").errors.is_empty(), "parse_reply surfaces unclosed FILE block as error")

	var plain_b := var_to_bytes({"ok": true, "items": [{"id": "hero", "pos": [1.0, 2.0, 3.0]}]})
	var dec_ok := Index.decode_plain_bytes(plain_b)
	_check(dec_ok.ok and dec_ok.data.items[0].id == "hero", "decode_plain_bytes decodes plain Dictionary/Array")
	var obj := Node.new()
	var obj_b := var_to_bytes_with_objects({"ok": true, "evil": obj})
	obj.free()
	_check(not Index.decode_plain_bytes(obj_b).ok, "decode_plain_bytes refuses encoded Object cleanly")

	var hostile_tscn := "[gd_scene format=3]\n[node name=\"Hostile\" type=\"Node3D\"]\nmetadata/grove_id = \"hostile\"\nfoo = Object (GDScript, \"evil\")\n"
	var scanned := Index.scan_tscn_text(hostile_tscn, "hostile.tscn")
	_check(scanned.nodes.size() == 1 and scanned.nodes[0].grove_id == "hostile", "pure-text .tscn scanner reads hostile text safely without ResourceLoader")

	var picked := Index.pick_item([
		{"id": "pier", "screen_rect": [0, 0, 1280, 720]},
		{"id": "beacon", "screen_rect": [400, 200, 80, 160]}
	], Vector2(440, 280))
	_check(str(picked.get("id", "")) == "beacon", "pick_item selects tightest box under cursor")

# Point 7a/7d + full end-to-end build, memory across steps, model-written summary,
# binary .scn + runtime creator scripts, Play in bwrap + piped audio, sent_view
# before/after replay, concurrent overlays, Undo/Redo, and Export gate.
func test_model_memory_summary_scripts_and_play(host: Node, tmp: String) -> void:
	var proj := tmp.path_join("free_game")
	var init_res := FreeMake.init_project(proj)
	_check(init_res.ok, "FreeMake.init_project succeeded")
	var dirs: Dictionary = init_res.dirs
	_check(FileAccess.file_exists(str(dirs.root).path_join(".gdignore")), ".gdignore hides free-made game from host editor scanner")

	# 1) Multi-step build proving step 3 STILL knows PLAN-ONE, RESULT-ONE, and rendered pictures!
	var ov1 := FreeMake.open_overlay(proj, "ov1")
	var st := {"n": 0, "step3_saw_plan": false, "step3_saw_result": false, "step3_saw_img": false}
	var mock_build := func(_sys: String, prompt: String, images: Array) -> Dictionary:
		st.n += 1
		if st.n == 1:
			return {"raw": _fixture_game_reply()}
		if st.n == 2:
			return {"raw": "PLAN-TWO: saving a preview shot with our own script and inspecting it.\n=== FILE: out/make_shot.gd ===\nextends SceneTree\nfunc _init() -> void:\n\tvar img := Image.create(16, 16, false, Image.FORMAT_RGBA8)\n\timg.fill(Color(0.2, 0.5, 0.8))\n\timg.save_png(\"res://out/preview.png\")\n\tquit(0)\n=== END FILE ===\n=== ACTIONS ===\n{\"run\":[[\"godot\",\"--headless\",\"--path\",\"/work\",\"--script\",\"out/make_shot.gd\"]],\"show\":[\"out/preview.png\"]}\n=== END ACTIONS ==="}
		st.step3_saw_plan = "PLAN-ONE" in prompt
		st.step3_saw_result = "RESULT-ONE" in prompt
		st.step3_saw_img = not images.is_empty()
		return {"raw": "Built tiny test harbor with baked binary Hero.scn (idle/greet), procedural Terrace from RoomBuilder.gd, beacon, and audio."}

	var r1 := await FreeMake.run_turn(host, proj, ov1, "Build a tiny 3D test game.", {
		"ask": mock_build,
		"tools_summary": "godot (4.8), python3 (stdlib)"
	})
	_check(r1.ok, "initial multi-step run_turn succeeded: " + str(r1.get("error", "")))
	_check(st.step3_saw_plan and st.step3_saw_result and st.step3_saw_img, "point 7a: step 3 still sees step 1 plan (PLAN-ONE), step 1 result (RESULT-ONE), and pictures")
	_check(FileAccess.file_exists(str(ov1.upper).path_join("items/hero/Hero.scn")), "Bake.gd baked compressed binary Hero.scn inside bwrap")
	_check(not FileAccess.file_exists(str(dirs.game).path_join("revisions.json")) and not DirAccess.dir_exists_absolute(str(dirs.game).path_join("history")), "history/revisions/chat/logs live strictly outside game/")

	var app1 := FreeMake.apply_overlay(proj, ov1, "Initial game")
	_check(app1.ok and int(app1.rev) == 1, "apply_overlay rev 1 succeeded")
	_check((await FreeMake.sync_game_imports(host, proj)).ok, "sync_game_imports updated read-only cache outside game/")

	# 1b) Context compaction asks the model itself to write a summary instead of silently dropping turns!
	var compact_called := {"ok": false}
	var compact_ask := func(_sys: String, prompt: String, _imgs: Array) -> Dictionary:
		if "working summary" in prompt.to_lower():
			compact_called.ok = true
			return {"raw": "MODEL_SUMMARY: Kept PLAN-ONE, Hero.scn, Terrace, and beacon."}
		return {"raw": "Answered after summary."}
	var ov_sum := FreeMake.open_overlay(proj, "ov_sum")
	var r_sum := await FreeMake.run_turn(host, proj, ov_sum, "Quick question: what did we build?", {
		"ask": compact_ask, "tools_summary": "godot (4.8)", "max_context_chars": 200
	})
	_check(r_sum.ok and compact_called.ok, "point 7a: long conversation triggers model-written summary instead of silent drop")
	var after_chat := FreeMake.load_chat(proj)
	_check(not after_chat.is_empty() and bool(after_chat[0].get("summary", false)) and "MODEL_SUMMARY" in str(after_chat[0].get("text", "")), "point 7a: model-written summary persisted at head of thread.jsonl")
	FreeMake.discard_overlay(ov_sum)

	# 2) Run-first sandboxed indexer discovers binary Hero.scn (animations + sibling sculpt.py) AND procedural Terrace (creator RoomBuilder.gd)!
	var idx := await Index.index_project_sandboxed(host, dirs.game, "", [], {"godot_cache_dir": dirs.godot_cache})
	_check(idx.items.has("hero_actor"), "sandboxed indexer discovered binary Hero.scn via character_id")
	if idx.items.has("hero_actor"):
		var hi: Dictionary = idx.items["hero_actor"]
		_check("idle" in hi.get("animations", []) and "greet" in hi.get("animations", []), "binary .scn animations indexed without host ResourceLoader")
		_check("items/hero/sculpt.py" in hi.files and "items/hero/Bake.gd" in hi.files and "items/hero/Hero.scn" in hi.files, "hero build scripts stay tracked with binary Hero.scn")
	_check(idx.items.has("terrace"), "run-first boot probe discovered runtime-created Terrace node")
	if idx.items.has("terrace"):
		var ti: Dictionary = idx.items["terrace"]
		_check("RoomBuilder.gd" in str(ti.get("creator", "")) and "RoomBuilder.gd" in ti.files, "runtime-created node records creator script RoomBuilder.gd in files")

	# 3) Play in closed bwrap box with piped StreamPeerUDS audio, Play log outside saves/, and game-chosen renderer/FPS!
	var disp := await Sandbox.start_private_display(host)
	_check(disp.ok, "reusable private display started for Play test")
	var play_h := Sandbox.start_play({
		"game_dir": dirs.game,
		"godot_cache_dir": dirs.godot_cache,
		"save_dir": dirs.saves,
		"log_path": str(dirs.logs).path_join("play.log"),
		"wayland_socket": disp.wayland_socket,
		"headless_display": true,
		"max_fps": 30,
		"quit_after": 28,
		"user_args": ["--max-frames", "24"]
	})
	_check(play_h.ok, "Sandbox.start_play launched in bwrap with game's own renderer")
	if play_h.ok:
		# Attack D: While Play is actively running, Apply/Undo/Inspect refuse to read saves/.
		_check(Sandbox.is_play_active(dirs.saves), "attack D: Sandbox tracks Play as active")
		_check(FreeMake.inspect_play_outputs(proj).get("play_active", false), "attack D: inspect_play_outputs refuses to read saves/ while Play runs")
		var ov_during := FreeMake.open_overlay(proj, "ov_during_play")
		BoxIO.write_regular_text(ov_during.upper, "note.txt", "hi")
		_check(not FreeMake.apply_overlay(proj, ov_during, "Blocked during Play").ok, "attack D: apply_overlay refuses while Play is running")
		_check(not FreeMake.undo(proj).ok, "attack D: undo refuses while Play is running")
		FreeMake.discard_overlay(ov_during)
		var pd := Time.get_ticks_msec() + 20000
		while OS.is_process_running(int(play_h.pid)) and Time.get_ticks_msec() < pd:
			Sandbox.poll_play_audio(play_h)
			OS.delay_msec(15)
			await process_frame
		Sandbox.poll_play_audio(play_h)
		var pend := Sandbox.stop_play(play_h)
		_check(not Sandbox.is_play_active(dirs.saves), "attack D: Play cleared after stop_play")
		_check(pend.exit_code == 0, "sandboxed Play exited cleanly (0)")
		_check(pend.audio_rx_bytes > 0 and pend.audio_peak > 0.01, "real non-silent PCM crossed StreamPeerUDS with zero sound socket")
		_check(FileAccess.file_exists(str(dirs.logs).path_join("play.log")) and not FileAccess.file_exists(str(dirs.saves).path_join(".grove_play.log")), "Play log lives strictly outside saves/")
		var pout := FreeMake.inspect_play_outputs(proj)
		var rt_ids: Array = pout.runtime_items.map(func(x): return str(x.get("grove_id", x.get("name", ""))))
		_check("runtime_orb" in rt_ids, "Play probe captured runtime-spawned runtime_orb")
	Sandbox.stop_private_display(disp)

	# 4) Back-and-forth chat edit with sent_view + diff separation + concurrent overlays + Undo/Redo + Export gate!
	var before_beacon := FileAccess.get_file_as_string(str(dirs.game).path_join("items/beacon/beacon.tscn"))
	var ov_a := FreeMake.open_overlay(proj, "ov_a")
	var ov_b := FreeMake.open_overlay(proj, "ov_b")
	var ov_clash := FreeMake.open_overlay(proj, "ov_clash")

	var saw_view := {"n": 0, "ok": false}
	var edit_beacon := func(_sys: String, prompt: String, images: Array) -> Dictionary:
		saw_view.n += 1
		for im in images:
			if "editor view" in str(im.get("label", "")).to_lower(): saw_view.ok = true
		_check("beacon" in prompt, "prompt includes selected item context")
		return {"raw": "Updated beacon height.\n=== FILE: items/beacon/beacon.tscn ===\n" + before_beacon.replace("height = 1.4", "height = 2.6") + "=== END FILE ===\n"}

	var tiny_img := Image.create(4, 4, false, Image.FORMAT_RGBA8)
	tiny_img.fill(Color.CORNFLOWER_BLUE)
	var r2 := await FreeMake.run_turn(host, proj, ov_a, "Make the beacon taller.", {
		"ask": edit_beacon,
		"selected_item": "beacon",
		"tools_summary": "godot (4.8)",
		"sent_view": {"jpg_bytes": tiny_img.save_jpg_to_buffer(), "scene": "res://scenes/main.tscn", "frame": 6, "camera": {"yaw": 20, "pitch": 15, "target": "beacon"}}
	})
	_check(r2.ok and saw_view.ok, "sent_view chat edit succeeded and model received current view")
	_check(r2.diff.selected_changed == ["items/beacon/beacon.tscn"] and r2.diff.other_changed.is_empty(), "overlay diff proves rest of game untouched")

	BoxIO.write_regular_text(ov_b.upper, "items/hero/sculpt.py", "# tweaked chin\n")
	await Sandbox.run_command(host, {
		"argv": ["godot", "--headless", "--path", "/work", "--import"],
		"base_dir": dirs.game, "overlay_upper": ov_b.upper, "overlay_work": ov_b.work, "use_cgroup": false
	})
	BoxIO.write_regular_text(ov_clash.upper, "items/beacon/beacon.tscn", before_beacon.replace("height = 1.4", "height = 3.5"))

	_check(FreeMake.apply_overlay(proj, ov_a, "Taller beacon").ok, "ov_a applied cleanly")
	_check(FreeMake.apply_overlay(proj, ov_b, "Sculpt tweak").ok, "concurrent ov_b on different file applied cleanly with zero .godot/.uid clash")
	var app_c := FreeMake.apply_overlay(proj, ov_clash, "Clashing beacon")
	_check(not app_c.ok and app_c.get("clash", false) and "items/beacon/beacon.tscn" in app_c.get("clashes", []), "concurrent ov_clash on same file detected clash cleanly")
	FreeMake.discard_overlay(ov_clash)

	_check(FreeMake.undo(proj).ok, "Undo rev 3 (sculpt tweak) succeeded")
	_check(FreeMake.undo(proj).ok, "Undo rev 2 (taller beacon) succeeded")
	_check(FileAccess.get_file_as_string(str(dirs.game).path_join("items/beacon/beacon.tscn")) == before_beacon, "Undo restored beacon.tscn byte-for-byte")
	_check(FreeMake.redo(proj).ok, "Redo rev 2 succeeded")
	_check("height = 2.6" in FileAccess.get_file_as_string(str(dirs.game).path_join("items/beacon/beacon.tscn")), "Redo re-applied taller beacon")

	var exp_gate := FreeMake.export_game(proj, tmp.path_join("exported_game"), false)
	_check(exp_gate.get("needs_confirm", false) and exp_gate.scripts.size() >= 3 and "bubblewrap" in str(exp_gate.warning).to_lower(), "export refuses without confirmation and lists scripts + warning")
	var exp_ok := FreeMake.export_game(proj, tmp.path_join("exported_game"), true)
	var exp_files := Array(DirAccess.get_files_at(tmp.path_join("exported_game")))
	exp_files.sort()
	_check(exp_ok.ok and exp_files == ["ASSET_CREDITS.txt", "PLAY_NOTICE.txt"] and FileAccess.file_exists(tmp.path_join("exported_game/game/project.godot")), "confirmed export writes an ordinary Godot project with credits and notice only (got %s)" % str(exp_files))

# 014.msg #1: Automatic recovery from dropped/cut replies (keeping finished files),
# temporary rate limits (429 retryable), and 5xx server errors; fatal stop on
# used-up plan, refused sign-in, or Stop while keeping everything built so far.
func test_dropped_reply_recovery_and_fatal_stops(host: Node, tmp: String) -> void:
	# 1a) Cut reply (2 finished files + 1 half-cut file) -> 429 rate limit -> 503 server error -> recovery!
	var proj := tmp.path_join("drop_rec_proj")
	var ov := FreeMake.open_overlay(proj, "drop_ov")
	var st := {"n": 0, "waits": [], "step4_saw_kept": false, "step4_saw_unclosed": false, "chat_events": 0}
	var ask_drop := func(_sys: String, prompt: String, _imgs: Array) -> Dictionary:
		st.n += 1
		if st.n == 1:
			var cut := """Starting the horror game now.
=== FILE: project.godot ===
config_version=5
[application]
config/name="HorrorRecover"
run/main_scene="res://scenes/main.tscn"
=== END FILE ===
=== FILE: scenes/main.tscn ===
[gd_scene load_steps=2 format=3]
[ext_resource type="Script" path="res://scenes/world.gd" id="1"]
[node name="Main" type="Node3D"]
script = ExtResource("1")
=== END FILE ===
=== FILE: scenes/world.gd ===
extends Node3D
func _ready():
	# cut mid-stream before END FILE!
"""
			return Store.retry_issue("The connection to ChatGPT dropped before the reply finished.", {"partial": cut})
		if st.n == 2:
			return ChatGPTPlan._rate_limit("rate_limit_exceeded: slow down")
		if st.n == 3:
			return ChatGPTPlan.problem(503)
		st.step4_saw_kept = ("project.godot" in prompt and "scenes/main.tscn" in prompt and "Kept 2 finished item(s)" in prompt)
		st.step4_saw_unclosed = ("Unclosed FILE block for scenes/world.gd" in prompt)
		return {"raw": "Finished world.gd right where we left off.\n=== FILE: scenes/world.gd ===\nextends Node3D\nfunc _ready() -> void:\n\tpass\n=== END FILE ===\n=== ACTIONS ===\n{\"run\":[[\"/usr/bin/echo\",\"recovered\"]]}\n=== END ACTIONS ==="} if st.n == 4 else {"raw": "All set and verified."}

	var wait_cb := func(secs: int, _why: String) -> bool:
		st.waits.append(secs)
		return true

	var r := await FreeMake.run_turn(host, proj, ov, "Build a horror game.", {
		"ask": ask_drop,
		"internet": false,
		"tools_summary": "godot (4.8)",
		"wait_fn": wait_cb,
		"on_chat": func(): st.chat_events += 1
	})
	_check(r.ok, "014 #1: recovered automatically across cut reply, 429 rate limit, and 503 server error: " + str(r.get("error", "")))
	_check(st.waits == [2, 4, 8], "014 #1: waited with exponential backoff across 3 transient errors (got %s)" % str(st.waits))
	_check(st.step4_saw_kept and st.step4_saw_unclosed, "014 #1: continuation prompt saw salvaged files and cut-file notice")
	_check(FileAccess.file_exists(str(ov.upper).path_join("project.godot")) and FileAccess.file_exists(str(ov.upper).path_join("scenes/world.gd")), "014 #1: all finished + resumed files exist in overlay")
	_check(st.chat_events >= 4, "014 #1: live on_chat fired during retries and recovery")
	var chat_rows := FreeMake.load_chat(proj)
	var status_rows := chat_rows.filter(func(x): return x is Dictionary and str(x.get("role", "")) == "status")
	_check(status_rows.size() == 3 and "Kept 2 finished item(s)" in str(status_rows[0].display_text), "014 #1: chat explains salvaged files and automatic retry to the user")
	var asst_with_act := chat_rows.filter(func(x): return x is Dictionary and str(x.get("role", "")) == "assistant" and x.get("tool_calls") is Array and not x.tool_calls.is_empty())
	_check(not asst_with_act.is_empty() and not ("ACTIONS" in str(asst_with_act[0].get("display_text", ""))) and not ("=== FILE:" in str(asst_with_act[0].get("display_text", ""))), "014 small: assistant display_text hides raw ACTIONS/FILE syntax from human chat")
	FreeMake.discard_overlay(ov)

	# 1b) Used-up plan (429 quota) and refused sign-in (401) stop immediately while keeping built files!
	for fatal_case in [
		{"name": "used_up_plan", "reply": ChatGPTPlan._rate_limit("insufficient_quota: usage limit reached")},
		{"name": "refused_signin", "reply": ChatGPTPlan.problem(401)}
	]:
		var fproj := tmp.path_join("fatal_" + str(fatal_case.name))
		var fov := FreeMake.open_overlay(fproj, "f_ov")
		var fst := {"n": 0, "waits": 0}
		var ask_fatal := func(_s: String, _p: String, _i: Array) -> Dictionary:
			fst.n += 1
			if fst.n == 1:
				return {"raw": "Built step 1.\n=== FILE: scenes/kept.gd ===\nextends Node\n=== END FILE ===\n=== ACTIONS ===\n{\"run\":[[\"/usr/bin/echo\",\"ok\"]]}\n=== END ACTIONS ==="}
			return fatal_case.reply
		var fr := await FreeMake.run_turn(host, fproj, fov, "Build.", {
			"ask": ask_fatal, "internet": false, "tools_summary": "godot (4.8)",
			"wait_fn": func(_sec: int, _w: String) -> bool: fst.waits += 1; return true
		})
		_check(not fr.ok and not fr.get("cancelled", false) and fst.waits == 0, "014 #1 (%s): non-retryable fatal error stops immediately with 0 retries" % str(fatal_case.name))
		_check(FileAccess.file_exists(str(fov.upper).path_join("scenes/kept.gd")) and "scenes/kept.gd" in fr.diff.added, "014 #1 (%s): everything built before fatal stop is kept in overlay" % str(fatal_case.name))
		FreeMake.discard_overlay(fov)

	# 1c) Stop during retry wait ends cleanly while keeping salvaged files from cut reply!
	var cproj := tmp.path_join("stop_wait_proj")
	var cov := FreeMake.open_overlay(cproj, "c_ov")
	var cst := {"stop": false}
	var ask_stop := func(_s: String, _p: String, _i: Array) -> Dictionary:
		return Store.retry_issue("Dropped.", {"partial": "=== FILE: scenes/saved_before_stop.gd ===\nextends Node\n=== END FILE ===\n=== FILE: scenes/half.gd ===\npartial"})
	var cr := await FreeMake.run_turn(host, cproj, cov, "Build.", {
		"ask": ask_stop,
		"internet": false, "tools_summary": "godot (4.8)",
		"cancelled": func(): return cst.stop,
		"wait_fn": func(_sec: int, _w: String) -> bool: cst.stop = true; return false
	})
	_check(not cr.ok and cr.get("cancelled", false), "014 #1: Stop during retry wait cancels cleanly")
	_check(FileAccess.file_exists(str(cov.upper).path_join("scenes/saved_before_stop.gd")) and not FileAccess.file_exists(str(cov.upper).path_join("scenes/half.gd")), "014 #1: Stop keeps finished files from cut reply and never writes unclosed half-file")
	FreeMake.discard_overlay(cov)

# 014.msg #2: One line per real item, never duplicated across checks/shots/boot probes,
# exact instance count for multi-placed items (6 posts -> x6, never x12/x18), and every
# item linked to the files that make it.
func test_item_list_no_duplicates_and_files_linked(host: Node, tmp: String) -> void:
	var proj := tmp.path_join("dedup_proj")
	var ov := FreeMake.open_overlay(proj, "dedup_ov")
	var step := {"n": 0}
	var ask_scene := func(_s: String, _p: String, _i: Array) -> Dictionary:
		step.n += 1
		if step.n == 1:
			return {"raw": """Created horror yard with Ground, Player, and 6 Posts.
=== FILE: project.godot ===
config_version=5
[application]
config/name="DedupYard"
run/main_scene="res://scenes/main.tscn"
[rendering]
renderer/rendering_method="gl_compatibility"
=== END FILE ===
=== FILE: items/post/post.tscn ===
[gd_scene load_steps=2 format=3]
[sub_resource type="CylinderMesh" id="1"]
height = 2.0
[node name="Post" type="StaticBody3D"]
[node name="Mesh" type="MeshInstance3D" parent="."]
mesh = SubResource("1")
=== END FILE ===
=== FILE: scenes/main.tscn ===
[gd_scene load_steps=4 format=3]
[ext_resource type="PackedScene" path="res://items/post/post.tscn" id="1"]
[sub_resource type="BoxMesh" id="2"]
[sub_resource type="CapsuleMesh" id="3"]
[node name="Main" type="Node3D"]
[node name="Ground" type="StaticBody3D" parent="."]
[node name="FloorMesh" type="MeshInstance3D" parent="Ground"]
mesh = SubResource("2")
[node name="Player" type="CharacterBody3D" parent="."]
[node name="BodyMesh" type="MeshInstance3D" parent="Player"]
mesh = SubResource("3")
[node name="Post1" parent="." instance=ExtResource("1")]
transform = Transform3D(1,0,0,0,1,0,0,0,1, -3,0,0)
[node name="Post2" parent="." instance=ExtResource("1")]
transform = Transform3D(1,0,0,0,1,0,0,0,1, -2,0,0)
[node name="Post3" parent="." instance=ExtResource("1")]
transform = Transform3D(1,0,0,0,1,0,0,0,1, -1,0,0)
[node name="Post4" parent="." instance=ExtResource("1")]
transform = Transform3D(1,0,0,0,1,0,0,0,1, 1,0,0)
[node name="Post5" parent="." instance=ExtResource("1")]
transform = Transform3D(1,0,0,0,1,0,0,0,1, 2,0,0)
[node name="Post6" parent="." instance=ExtResource("1")]
transform = Transform3D(1,0,0,0,1,0,0,0,1, 3,0,0)
=== END FILE ===
=== ACTIONS ===
{"run":[["godot","--headless","--path","/work","--import"]]}
=== END ACTIONS ===
"""}
		if step.n == 2:
			return {"raw": "Second check.\n=== ACTIONS ===\n{\"run\":[[\"/usr/bin/echo\",\"ok\"]]}\n=== END ACTIONS ==="}
		return {"raw": "Yard ready."}

	var r := await FreeMake.run_turn(host, proj, ov, "Build a yard with ground, player, and 6 posts.", {
		"ask": ask_scene, "internet": false, "tools_summary": "godot (4.8)"
	})
	_check(r.ok, "014 #2: dedup yard run_turn succeeded: " + str(r.get("error", "")))
	# Also render the view twice and re-index to prove counts never grow across repeated views/boot probes!
	var rv1 := await Index.render_view(host, {"base_dir": ov.dirs.game, "overlay_upper": ov.upper, "overlay_work": ov.work, "out_dir": str(ov.out).path_join("v1"), "frames": 4})
	var rv2 := await Index.render_view(host, {"base_dir": ov.dirs.game, "overlay_upper": ov.upper, "overlay_work": ov.work, "out_dir": str(ov.out).path_join("v2"), "frames": 4, "yaw": 90.0})
	var merged_idx := await Index.index_project_sandboxed(host, ov.dirs.game, ov.upper, rv1.get("runtime_items", []) + rv2.get("runtime_items", []), {"overlay_work": ov.work})
	var items: Dictionary = merged_idx.items
	var ground_matches := items.keys().filter(func(k): return "ground" in str(k))
	var player_matches := items.keys().filter(func(k): return "player" in str(k))
	var post_matches := items.keys().filter(func(k): return "post" in str(k))
	_check(ground_matches.size() == 1, "014 #2: Ground listed EXACTLY ONCE after 2 shots + verify + boot probe (got %s)" % str(ground_matches))
	_check(player_matches.size() == 1, "014 #2: Player listed EXACTLY ONCE after 2 shots + verify + boot probe (got %s)" % str(player_matches))
	_check(post_matches.size() == 1, "014 #2: 6 instanced Posts collapsed to ONE Post item (got %s)" % str(post_matches))
	_check(not items.has("floormesh") and not items.has("bodymesh"), "014 #2: static child sub-meshes (FloorMesh/BodyMesh) not promoted to top-level items")
	if ground_matches.size() == 1:
		var g: Dictionary = items[ground_matches[0]]
		_check(int(g.get("runtime_count", 0)) == 0 and "scenes/main.tscn" in g.files, "014 #2: Ground has runtime_count=0 and links to scenes/main.tscn")
	if post_matches.size() == 1:
		var p: Dictionary = items[post_matches[0]]
		_check(int(p.get("runtime_count", 0)) == 6, "014 #2: 6 posts show as x6, NEVER x12/x18 after 2 shots + check (got %d)" % int(p.get("runtime_count", 0)))
		_check("items/post/post.tscn" in p.files, "014 #2: Post links to items/post/post.tscn")
	var empty_files_ids := []
	for id in items:
		if items[id].files.is_empty(): empty_files_ids.append(id)
	_check(empty_files_ids.is_empty(), "014 #2: EVERY item links to at least one source file (empty=%s)" % str(empty_files_ids))
	FreeMake.discard_overlay(ov)

# 016.msg #1: Stop must cancel cleanly after initial indexing (never calling ask_fn),
# after final indexing (never starting preview), and while FreeBoard._refresh_view runs.
func test_stop_cancellation_races_and_preview(host: Node, tmp: String) -> void:
	var proj := tmp.path_join("stop_races_proj")
	FreeMake.init_project(proj)
	var dirs := FreeMake.layout(proj)
	BoxIO.write_regular_text(dirs.game, "project.godot", "config_version=5\n[application]\nconfig/name=\"StopRace\"\nrun/main_scene=\"res://scenes/main.tscn\"\n[rendering]\nrenderer/rendering_method=\"gl_compatibility\"\n")
	BoxIO.write_regular_text(dirs.game, "scenes/main.tscn", "[gd_scene format=3]\n[node name=\"Main\" type=\"Node3D\"]\n")

	# 1a) Stop triggered while initial index_project_sandboxed is running -> ask_fn called 0 times!
	var ov1 := FreeMake.open_overlay(proj, "stop_init_idx")
	var st1 := {"in_step": false, "checks": 0, "asked": 0}
	var r1 := await FreeMake.run_turn(host, proj, ov1, "Edit scene.", {
		"ask": func(_s: String, _p: String, _i: Array) -> Dictionary:
			st1.asked += 1
			return {"raw": "Should never be reached."},
		"notify": func(msg: String):
			if msg.begins_with("Inspecting workspace"):
				st1.in_step = true,
		"cancelled": func() -> bool:
			if not st1.in_step: return false
			st1.checks += 1
			return st1.checks >= 4,
		"internet": false,
		"tools_summary": "godot (4.8)"
	})
	_check(not r1.ok and r1.get("cancelled", false), "016 #1a: Stop during initial index_project_sandboxed cancels cleanly")
	_check(st1.asked == 0, "016 #1a: Stop during initial indexing never invokes model ask_fn (asked=%d)" % st1.asked)
	FreeMake.discard_overlay(ov1)

	# 1b) Stop triggered during final index_project_sandboxed -> FreeBoard returns Stopped and NEVER starts preview!
	var studio := Studio.new()
	root.add_child(studio)
	await process_frame
	studio._free_make(proj)
	await process_frame
	var fb = studio.free_board
	_check(fb != null and is_instance_valid(fb), "016 #1b: FreeBoard opened for Stop race test")
	if fb != null:
		await _wait_idle(fb)
		var loaded := int(fb._live_view.stats.loads)
		var first_view: Dictionary = fb.last_view
		var st2 := {"asked": false}
		fb.ask_override = func(_s: String, _p: String, _i: Array) -> Dictionary:
			st2.asked = true
			return {"raw": "All set, no edits needed."}
		fb._prompt_edit.text = "Check scene."
		fb._on_send()
		var wait_dl := Time.get_ticks_msec() + 15000
		while not st2.asked and fb.busy and Time.get_ticks_msec() < wait_dl:
			OS.delay_msec(10)
			await process_frame
		# Let run_turn enter final index_project_sandboxed, then click Stop while busy!
		await process_frame
		await process_frame
		_check(fb._stop_btn.visible, "016 #1b: Stop button stays visible during final indexing")
		fb._on_stop()
		var end_dl := Time.get_ticks_msec() + 15000
		while (fb.busy or fb._view_busy) and Time.get_ticks_msec() < end_dl:
			OS.delay_msec(10)
			await process_frame
		_check(not fb.busy and not fb._view_busy, "016 #1b: FreeBoard finishes idle after Stop in final indexing")
		_check(int(fb._live_view.stats.loads) == loaded, "016 #1b: Stop during final indexing never starts preview")
		_check("Stopped" in fb._status_lbl.text, "016 #1b: status reports Stopped after final-index cancel (got: %s)" % fb._status_lbl.text)
		_check(not fb._stop_btn.visible, "016 #1b: Stop button hides once cancelled turn finishes")

		# 1c) FreeBoard._refresh_view keeps Stop visible and cancels preview cleanly when clicked!
		fb._refresh_view()
		await process_frame
		await process_frame
		_check(fb._view_busy and fb._stop_btn.visible, "016 #1c: Stop button stays visible while 3D preview renders")
		fb._on_stop()
		var v_dl := Time.get_ticks_msec() + 15000
		while fb._view_busy and Time.get_ticks_msec() < v_dl:
			OS.delay_msec(10)
			await process_frame
		_check(not fb._view_busy and not fb._stop_btn.visible, "016 #1c: Stop cancels preview and hides Stop button")
		_check("stopped" in fb._view_hint.text.to_lower() and is_same(first_view, fb.last_view), "016 #1c: cancelled preview does not overwrite view (hint: %s)" % fb._view_hint.text)
		fb.close_board()
	studio.queue_free()
	await process_frame


# 018.msg: Astra writes its plan in an interim (phase=commentary) message before
# its final answer in the same reply. Every message the model writes must be kept
# in order in the conversation sent back, in the chat pane, on dropped retries,
# and across the summary/compaction step.
func test_interim_messages_kept_in_chat_and_summary(host: Node, tmp: String) -> void:
	var make_sse := func(items: Array, incomplete: bool = false) -> Dictionary:
		var sse := PlanProtocol.Completion.new()
		var out_arr := []
		for idx in items.size():
			var it: Dictionary = items[idx]
			var iid := "msg_%d" % idx
			var added := {"type": "message", "id": iid}
			if not str(it.get("phase", "")).is_empty():
				added.phase = str(it.phase)
			sse.line("data: " + JSON.stringify({"type": "response.output_item.added", "item": added}))
			sse.line("")
			sse.line("data: " + JSON.stringify({"type": "response.output_text.delta", "item_id": iid, "delta": str(it.text)}))
			sse.line("")
			var oit := {"type": "message", "id": iid, "content": [{"type": "output_text", "text": str(it.text)}]}
			if not str(it.get("phase", "")).is_empty():
				oit.phase = str(it.phase)
			out_arr.append(oit)
		if incomplete:
			sse.line("data: " + JSON.stringify({"type": "response.incomplete", "response": {"status": "incomplete", "incomplete_details": {"reason": "max_output_tokens"}, "output": out_arr}}))
			sse.line("")
		else:
			sse.line("data: " + JSON.stringify({"type": "response.completed", "response": {"status": "completed", "output": out_arr}}))
			sse.line("")
		return sse.finish()

	# 1) PlanProtocol.Completion keeps raw clean AND preserves all messages in order.
	var parsed_sse: Dictionary = make_sse.call([
		{"phase": "commentary", "text": "PLAN-INTERIM-1: build abbey corridor and lantern keeper."},
		{"phase": "commentary", "text": "PLAN-INTERIM-2: add candle flicker and slow footsteps."},
		{"phase": "final_answer", "text": "Writing initial note.\n=== FILE: notes/plan.txt ===\nok\n=== END FILE ===\n=== ACTIONS ===\n{\"run\":[[\"/usr/bin/echo\",\"step1\"]]}\n=== END ACTIONS ==="}
	])
	_check("PLAN-INTERIM-1" not in str(parsed_sse.get("raw", "")) and "Writing initial note." in str(parsed_sse.get("raw", "")), "018: PlanProtocol.Completion keeps raw free of commentary for legacy JSON callers")
	var pmsgs: Array = parsed_sse.get("messages", [])
	_check(pmsgs.size() == 3 and str(pmsgs[0].text).begins_with("PLAN-INTERIM-1") and str(pmsgs[1].text).begins_with("PLAN-INTERIM-2") and str(pmsgs[2].text).begins_with("Writing initial note."), "018: PlanProtocol.Completion preserves all interim + final messages in exact order")

	# 2) FreeMake.run_turn keeps all interim messages in conversation, chat UI, and across summary compaction.
	var proj := tmp.path_join("interim_proj")
	var ov := FreeMake.open_overlay(proj, "interim_ov")
	var seen_prompts := []
	var step_calls := {"n": 0}
	var ask_fn := func(_s: String, p: String, _i: Array) -> Dictionary:
		seen_prompts.append(p)
		if "working summary" in p.to_lower():
			# Summary step itself returns an interim message + final answer!
			return make_sse.call([
				{"phase": "commentary", "text": "SUMMARY-INTERIM: kept PLAN-INTERIM-1 and PLAN-INTERIM-2."},
				{"phase": "final_answer", "text": "SUMMARY-FINAL: abbey plan and notes/plan.txt are in place."}
			])
		step_calls.n += 1
		if step_calls.n == 1:
			return parsed_sse
		if step_calls.n == 2:
			# Dropped/incomplete reply AFTER writing an interim message — interim message must still be kept!
			return make_sse.call([
				{"phase": "commentary", "text": "PLAN-BEFORE-DROP: keep lantern radius tight."},
				{"phase": "final_answer", "text": "Starting file...\n=== FILE: notes/half.txt ===\ncut"}
			], true)
		if step_calls.n == 3:
			return make_sse.call([
				{"phase": "commentary", "text": "PLAN-STEP-3: verifying the corridor note. " + "detail ".repeat(80)},
				{"phase": "final_answer", "text": "Step 3 done.\n=== ACTIONS ===\n{\"run\":[[\"/usr/bin/echo\",\"step3\"]]}\n=== END ACTIONS ==="}
			])
		return make_sse.call([
			{"phase": "final_answer", "text": "All finished."}
		])

	var r := await FreeMake.run_turn(host, proj, ov, "Build the haunted abbey.", {
		"ask": ask_fn,
		"internet": false,
		"skip_auto_check": true,
		"tools_summary": "godot (4.8)",
		"max_context_chars": 950,
		"wait_fn": func(_sec: int, _reason: String) -> bool: return true
	})
	_check(r.ok, "018: run_turn with interim messages + drop + summary succeeded: " + str(r.get("error", "")))
	_check(seen_prompts.size() >= 4, "018: executed multi-step run with summary compaction (calls=%d)" % seen_prompts.size())
	if seen_prompts.size() >= 2:
		var p2 := str(seen_prompts[1])
		var i1 := p2.find("PLAN-INTERIM-1")
		var i2 := p2.find("PLAN-INTERIM-2")
		var i3 := p2.find("Writing initial note.")
		_check(i1 >= 0 and i2 > i1 and i3 > i2, "018: step 2 prompt keeps BOTH interim messages and final answer in exact order")
	if seen_prompts.size() >= 3:
		_check("PLAN-BEFORE-DROP" in str(seen_prompts[2]), "018: retry after incomplete reply preserves interim plan written before the drop")

	var sum_prompt := ""
	var post_sum_prompt := ""
	for idx in seen_prompts.size():
		if "working summary" in str(seen_prompts[idx]).to_lower():
			sum_prompt = str(seen_prompts[idx])
			if idx + 1 < seen_prompts.size():
				post_sum_prompt = str(seen_prompts[idx + 1])
			break
	_check(not sum_prompt.is_empty() and "PLAN-INTERIM-1" in sum_prompt and "PLAN-INTERIM-2" in sum_prompt, "018: summary step receives the model's earlier interim plan messages")
	_check("SUMMARY-INTERIM" in post_sum_prompt and "SUMMARY-FINAL" in post_sum_prompt and post_sum_prompt.find("SUMMARY-INTERIM") < post_sum_prompt.find("SUMMARY-FINAL"), "018: summary step keeps both interim and final summary messages in order for later steps")

	# Check FreeBoard chat pane renders all kept messages (including summary interim+final) in order!
	var studio := Studio.new()
	root.add_child(studio)
	await process_frame
	studio._free_make(proj)
	await process_frame
	var fb = studio.free_board
	if fb != null:
		await _wait_idle(fb)
		var chat_shown: String = str(fb._chat_log.get_parsed_text())
		var s1 := chat_shown.find("SUMMARY-INTERIM")
		var s2 := chat_shown.find("SUMMARY-FINAL")
		var s3 := chat_shown.find("PLAN-STEP-3")
		var s4 := chat_shown.find("All finished.")
		_check(s1 >= 0 and s2 > s1 and s3 > s2 and s4 > s3, "018: FreeBoard chat shows summary (interim+final) and subsequent interim+final messages in order")
		_check("[Actions:" not in chat_shown, "018: FreeBoard chat still hides raw ACTIONS JSON")
		fb.close_board()
	studio.queue_free()
	await process_frame
	FreeMake.discard_overlay(ov)

func test_model_and_studio_ui(tmp: String) -> void:
	var mm := MockModel.new()
	root.add_child(mm)
	var free_res := await mm.ask_free(FreeMake.SYSTEM_PROMPT, "Make a 3D game.")
	_check(str(free_res.get("raw", "")) == "Plain prose reply.", "Model.ask_free returns raw text")
	_check(not mm.sent.is_empty() and not mm.sent[0].body.has("format") and FreeMake.SYSTEM_PROMPT in str(mm.sent[0].body.messages[0].content), "Model.ask_free omits Ollama JSON format and legacy no-code system prompt")
	mm.queue_free()

	var studio := Studio.new()
	var net_prefs := tmp.path_join("grove_internet_test.cfg")
	studio.model.internet_prefs_path = net_prefs
	root.add_child(studio)
	await process_frame
	_check(studio.model.internet_access == true, "013.msg: Internet access is on by default in Studio")
	studio._ai_setup()
	await process_frame
	var lt := studio.get_node_or_null("LaunchTools")
	_check(lt != null and lt.internet_toggle != null and lt.internet_toggle.text == "Internet access" and lt.internet_toggle.button_pressed == true, "013.msg: AI setup shows 'Internet access' toggle enabled by default")
	if lt and lt.internet_toggle:
		lt.internet_toggle.button_pressed = false
		await process_frame
		_check(studio.model.internet_access == false, "013.msg: turning off 'Internet access' updates model.internet_access")
		lt.close()
		await process_frame
	studio._free_make(tmp.path_join("ui_proj"))
	await process_frame
	_check(studio.free_board != null and is_instance_valid(studio.free_board), "Studio._free_make opens FreeBoard overlay")
	if studio.free_board:
		_check(studio.free_board._internet_enabled() == false, "013.msg: FreeBoard reads turned-off Internet access setting")
		studio.free_board.close_board()
	var close_dl := Time.get_ticks_msec() + 5000
	while studio.free_board != null and Time.get_ticks_msec() < close_dl:
		await process_frame
	_check(studio.free_board == null, "FreeBoard closes cleanly")
	studio.queue_free()
	await process_frame

	# Simulate editor restart and verify Internet access toggle persisted across restarts!
	var restarted := Studio.new()
	restarted.model.internet_prefs_path = net_prefs
	root.add_child(restarted)
	await process_frame
	_check(restarted.model.internet_access == false, "013.msg: turned-off 'Internet access' persists after editor restart")
	restarted._ai_setup()
	await process_frame
	var lt2 := restarted.get_node_or_null("LaunchTools")
	if lt2 and lt2.internet_toggle:
		_check(lt2.internet_toggle.button_pressed == false, "013.msg: AI setup toggle reflects persisted OFF state")
		lt2.internet_toggle.button_pressed = true
		await process_frame
		lt2.close()
		await process_frame
	_check(Sandbox.load_internet_enabled(net_prefs) == true, "013.msg: re-enabling 'Internet access' persists ON state")
	restarted.queue_free()
	await process_frame

func _wait_idle(fb) -> void:
	var dl := Time.get_ticks_msec() + 60000
	while is_instance_valid(fb) and (fb.busy or fb._view_busy) and Time.get_ticks_msec() < dl:
		await process_frame

func _click_item(fb, item_id: String) -> void:
	fb._live_view.set_highlight(item_id if fb._has_clean_map() else Index.view_target(fb.index_data, item_id))
	var result: Array = await fb._live_view.selection_ready
	var r: Array = result[1]
	if r.is_empty(): return
	var tex: Vector2 = fb._view_rect.texture.get_size()
	var scale := minf(fb._view_rect.size.x / tex.x, fb._view_rect.size.y / tex.y)
	var ev := InputEventMouseButton.new()
	ev.button_index = MOUSE_BUTTON_LEFT
	ev.pressed = true
	ev.position = Vector2(r[0] + r[2] * 0.5, r[1] + r[3] * 0.5) * scale + (fb._view_rect.size - tex * scale) * 0.5
	fb._on_view_click(ev)
	ev.pressed = false
	fb._on_view_click(ev)
	await fb._live_view.selection_ready

# Clicking a plain named node selects its indexed item, and unapplied work
# survives Close (even mid-build) until Discard is confirmed.
func test_board_selection_and_kept_changes(tmp: String) -> void:
	var proj := tmp.path_join("board_keep_proj")
	var dirs: Dictionary = FreeMake.init_project(proj).dirs
	BoxIO.write_regular_text(dirs.game, "project.godot", "config_version=5\n[application]\nconfig/name=\"Lamps\"\nrun/main_scene=\"res://main.tscn\"\n[rendering]\nrenderer/rendering_method=\"gl_compatibility\"\n")
	BoxIO.write_regular_text(dirs.game, "main.tscn", "[gd_scene load_steps=2 format=3]\n[sub_resource type=\"BoxMesh\" id=\"1\"]\n[node name=\"Main\" type=\"Node3D\"]\n[node name=\"RedLamp\" type=\"MeshInstance3D\" parent=\".\"]\nmesh = SubResource(\"1\")\ntransform = Transform3D(1,0,0,0,1,0,0,0,1,-3,0,0)\n[node name=\"Redlamp\" type=\"MeshInstance3D\" parent=\".\"]\nmesh = SubResource(\"1\")\ntransform = Transform3D(1,0,0,0,1,0,0,0,1,3,0,0)\n")
	var studio := Studio.new()
	root.add_child(studio)
	await process_frame
	studio._free_make(proj)
	await process_frame
	var fb = studio.free_board
	await _wait_idle(fb)
	fb._refresh_view()
	await _wait_idle(fb)
	_check(fb.last_view.get("ok", false), "board: 3D view rendered: " + str(fb.last_view.get("error", "")))
	for pair in [["RedLamp", "redlamp"], ["Redlamp", "redlamp_2"]]:
		await _click_item(fb, pair[1])
		_check(fb.selected_item == pair[1] and fb.index_data.items.has(pair[1]), "board: clicking %s selects indexed item %s (got %s)" % [pair[0], pair[1], fb.selected_item])
		var row: TreeItem = fb._item_tree.get_selected()
		_check(row != null and str(row.get_metadata(0)) == pair[1], "board: tree row highlighted for %s" % pair[1])
		_check(("(%s)" % pair[1]) in fb._details_lbl.get_parsed_text(), "board: Details shows %s" % pair[1])
		_check(("Selected item to focus on: %s " % pair[1]) in FreeMake._workspace_snapshot(fb.index_data, fb.selected_item), "board: model is told %s is selected" % pair[1])
	var wide: Array = fb._watch_overlay.highlight_rect
	fb._refresh_view()
	await _wait_idle(fb)
	var close: Array = fb.last_view.meta.highlight_rect
	_check(wide.size() == 4 and close.size() == 4 and close[2] > wide[2], "board: refreshing with a selected item frames that item")

	# Close mid-build: stops first, then frees; the overlay and its files stay.
	var st := {"n": 0}
	fb.ask_override = func(_s: String, _p: String, _i: Array) -> Dictionary:
		st.n += 1
		if st.n == 1: return {"raw": "=== FILE: notes/kept.txt ===\nkept\n=== END FILE ===\n=== ACTIONS ===\n{\"run\":[[\"/usr/bin/sleep\",\"60\"]]}\n=== END ACTIONS ==="}
		return {"raw": "unexpected"}
	fb._prompt_edit.text = "Build."
	fb._on_send()
	var kept_path: String = str(fb.overlay.upper).path_join("notes/kept.txt")
	var oid: String = fb.overlay.id
	var dl := Time.get_ticks_msec() + 60000
	while not FileAccess.file_exists(kept_path) and Time.get_ticks_msec() < dl:
		await process_frame
	fb.close_board()
	_check(is_instance_valid(fb) and fb.busy, "board: Close waits for the running build to stop")
	dl = Time.get_ticks_msec() + 20000
	while studio.free_board != null and Time.get_ticks_msec() < dl:
		await process_frame
	_check(studio.free_board == null and st.n == 1, "board: Close finished after stopping the build")
	_check(FileAccess.file_exists(kept_path), "board: Close mid-build keeps unapplied files")

	studio._free_make(proj)
	await process_frame
	fb = studio.free_board
	await _wait_idle(fb)
	_check(fb.overlay.get("id", "") == oid and "notes/kept.txt" in fb._details_lbl.get_parsed_text() and not fb._apply_btn.disabled, "board: reopening shows the same unapplied changes")
	fb._on_discard()
	_check(FileAccess.file_exists(kept_path) and not fb.overlay.is_empty(), "board: Discard asks before deleting")
	for child in fb.get_children():
		if child is ConfirmationDialog: child.confirmed.emit()
	_check(not DirAccess.dir_exists_absolute(kept_path.get_base_dir()) and fb.overlay.is_empty() and FreeMake.resume_overlay(proj).is_empty(), "board: confirmed Discard deletes unapplied changes")
	await _wait_idle(fb)

	# A message that cannot be saved goes back into the prompt box with its pictures.
	var thread := str(dirs.chat).path_join("thread.jsonl")
	DirAccess.rename_absolute(thread, thread + ".real")
	OS.execute("/usr/bin/ln", ["-s", thread + ".real", thread])
	fb.ask_override = func(_s: String, _p: String, _i: Array) -> Dictionary: return {"raw": "unexpected"}
	fb._prompt_edit.text = "Do not lose this."
	fb.pending_attachments = ["/tmp/face.png"]
	await fb._on_send()
	_check(fb._prompt_edit.text == "Do not lose this." and fb.pending_attachments == ["/tmp/face.png"] and not fb.busy, "board: unsaved message and pictures return to the prompt box")
	fb.close_board()
	studio.queue_free()
	await process_frame

# A character the game spawns in code stays listed and clickable after Undo,
# Redo, reopening, Discard, Play and a stopped or failed turn.
func test_board_keeps_code_spawned_items(tmp: String) -> void:
	var proj := tmp.path_join("board_spawn_proj")
	var game := str(FreeMake.init_project(proj).dirs.game)
	BoxIO.write_regular_text(game, "project.godot", "config_version=5\n[application]\nconfig/name=\"Spawn\"\nrun/main_scene=\"res://main.tscn\"\n[rendering]\nrenderer/rendering_method=\"gl_compatibility\"\n")
	BoxIO.write_regular_text(game, "main.tscn", "[gd_scene load_steps=2 format=3]\n[ext_resource type=\"Script\" path=\"res://world.gd\" id=\"1\"]\n[node name=\"Main\" type=\"Node3D\"]\nscript = ExtResource(\"1\")\n")
	BoxIO.write_regular_text(game, "world.gd", "extends Node3D\nfunc _ready() -> void:\n\tvar pip := MeshInstance3D.new()\n\tpip.name = \"Pip\"\n\tpip.mesh = BoxMesh.new()\n\tpip.set_meta(\"grove_id\", \"pip\")\n\tadd_child(pip)\n")
	var studio := Studio.new()
	root.add_child(studio)
	await process_frame
	studio._free_make(proj)
	var fb = studio.free_board
	await _wait_idle(fb)
	_check(fb.index_data.items.has("pip"), "spawn: opening the board lists the code-spawned character")

	fb.overlay = FreeMake.open_overlay(proj)
	BoxIO.write_regular_text(fb.overlay.upper, "note.txt", "hi")
	await fb._on_apply()
	_check(fb.index_data.items.has("pip"), "spawn: listed after Apply")
	await fb._on_undo()
	_check(fb.index_data.items.has("pip"), "spawn: listed after Undo")
	await fb._on_redo()
	_check(fb.index_data.items.has("pip"), "spawn: listed after Redo")
	await _click_item(fb, "pip")
	_check(fb.selected_item == "pip" and "Item: Pip (pip)" in fb._details_lbl.get_parsed_text(), "spawn: clicking the character selects it (got '%s')" % fb.selected_item)

	var dirs := FreeMake.layout(proj)
	var disp := await Sandbox.start_private_display(studio)
	fb._play_handle = Sandbox.start_play({
		"game_dir": dirs.game, "godot_cache_dir": dirs.godot_cache, "save_dir": dirs.saves,
		"log_path": str(dirs.logs).path_join("play.log"), "wayland_socket": disp.get("wayland_socket", ""),
		"headless_display": true, "max_fps": 30, "internet": false
	})
	_check(fb._play_handle.get("ok", false), "spawn: Play started: " + str(fb._play_handle.get("error", "")))
	fb._finish_play()
	Sandbox.stop_private_display(disp)
	_check(fb.index_data.items.has("pip"), "spawn: listed after Play ends")

	fb.ask_override = func(_s: String, _p: String, _i: Array) -> Dictionary: return {"error": "Declined.", "refused": true}
	fb._prompt_edit.text = "Edit Pip."
	await fb._on_send()
	_check(fb.index_data.items.has("pip"), "spawn: listed after a failed turn")
	fb._prompt_edit.text = "Edit Pip again."
	fb._on_send()
	fb._on_stop()
	await _wait_idle(fb)
	_check(fb.index_data.items.has("pip"), "spawn: listed after a stopped turn")
	fb._discard_confirmed()
	await _wait_idle(fb)
	_check(fb.overlay.is_empty() and fb.index_data.items.has("pip"), "spawn: listed after Discard")

	fb.close_board()
	await process_frame
	studio._free_make(proj)
	fb = studio.free_board
	await _wait_idle(fb)
	_check(fb.index_data.items.has("pip"), "spawn: listed after reopening the board")
	fb.close_board()
	studio.queue_free()
	await process_frame

# Play pressed right after Apply waits for game files to finish importing and
# says so instead of starting without pictures; Stop still cancels the wait.
func test_board_play_waits_for_import(tmp: String) -> void:
	var proj := tmp.path_join("board_play_import_proj")
	var init_res := FreeMake.init_project(proj)
	var dirs: Dictionary = init_res.dirs
	var studio := Studio.new()
	root.add_child(studio)
	await process_frame

	var ov := FreeMake.open_overlay(proj)
	var img := Image.create(32, 32, false, Image.FORMAT_RGBA8)
	img.fill(Color(0.2, 0.7, 0.4, 1.0))
	DirAccess.make_dir_recursive_absolute(str(ov.upper).path_join("art"))
	img.save_png(str(ov.upper).path_join("art/badge.png"))
	BoxIO.write_regular_text(ov.upper, "project.godot", "config_version=5\n[application]\nconfig/name=\"PictureGame\"\nrun/main_scene=\"res://main.tscn\"\n[rendering]\nrenderer/rendering_method=\"gl_compatibility\"\n")
	BoxIO.write_regular_text(ov.upper, "main.tscn", "[gd_scene load_steps=2 format=3]\n[ext_resource type=\"Script\" path=\"res://main.gd\" id=\"1\"]\n[node name=\"Main\" type=\"Control\"]\nscript = ExtResource(\"1\")\n")
	BoxIO.write_regular_text(ov.upper, "main.gd", "extends Control\nvar _frames := 0\nfunc _ready() -> void:\n\tvar tex = load(\"res://art/badge.png\")\n\tif tex is Texture2D and tex.get_size() == Vector2(32, 32):\n\t\tvar tr := TextureRect.new()\n\t\ttr.texture = tex\n\t\tadd_child(tr)\n\t\tprint(\"PLAY_PICTURE_OK 32x32\")\n\telse:\n\t\tprinterr(\"PLAY_PICTURE_MISSING\")\nfunc _process(_dt: float) -> void:\n\t_frames += 1\n\tif _frames >= 5:\n\t\tget_tree().quit(0)\n")
	var pre_imp := await Sandbox.run_command(studio, {
		"argv": ["godot", "--headless", "--path", "/work", "--import"],
		"base_dir": dirs.game, "overlay_upper": ov.upper, "overlay_work": ov.work, "use_cgroup": false
	})
	_check(pre_imp.ok and FileAccess.file_exists(str(ov.upper).path_join("art/badge.png.import")), "play-import: fixture game imported in overlay")

	var disp := await Sandbox.start_private_display(studio)
	_check(disp.ok, "play-import: private display started")
	var old_wd := OS.get_environment("WAYLAND_DISPLAY")
	var old_xdg := OS.get_environment("XDG_RUNTIME_DIR")
	OS.set_environment("WAYLAND_DISPLAY", str(disp.get("wayland_socket", "")))
	if old_xdg.is_empty():
		OS.set_environment("XDG_RUNTIME_DIR", str(disp.get("wayland_socket", "")).get_base_dir())

	studio._free_make(proj)
	var fb = studio.free_board
	await _wait_idle(fb)

	# 1) Apply then immediately Play: waits for import, says so, then launches with the picture.
	fb._on_apply()
	_check(fb._importing, "play-import: Apply starts importing game files")
	fb._toggle_play()
	_check(fb._play_waiting and fb._play_handle.is_empty(), "play-import: Play waits while import is running instead of starting early")
	_check("import" in fb._status_lbl.text.to_lower() and fb._stop_btn.visible, "play-import: status says Play is waiting for import and Stop is shown: " + fb._status_lbl.text)
	var dl := Time.get_ticks_msec() + 60000
	while fb._play_handle.is_empty() and Time.get_ticks_msec() < dl:
		await process_frame
	_check(not fb._play_handle.is_empty() and not fb._importing and not fb._imports_dirty, "play-import: Play starts once import finishes")
	dl = Time.get_ticks_msec() + 30000
	while not fb._play_handle.is_empty() and Time.get_ticks_msec() < dl:
		await process_frame
	await _wait_idle(fb)
	var pout := FreeMake.inspect_play_outputs(proj)
	_check("PLAY_PICTURE_OK 32x32" in pout.log and not ("PLAY_PICTURE_MISSING" in pout.log), "play-import: Play loaded the imported picture cleanly: " + pout.log.right(400))

	# 2) Apply then Play then Stop during the wait: cancels both without launching Play,
	#    and a later Play imports the missed files before launching.
	var ov2 := FreeMake.open_overlay(proj)
	var img2 := Image.create(32, 32, false, Image.FORMAT_RGBA8)
	img2.fill(Color(0.8, 0.3, 0.2, 1.0))
	DirAccess.make_dir_recursive_absolute(str(ov2.upper).path_join("art"))
	img2.save_png(str(ov2.upper).path_join("art/badge2.png"))
	BoxIO.write_regular_text(ov2.upper, "main.gd", "extends Control\nvar _frames := 0\nfunc _ready() -> void:\n\tvar tex = load(\"res://art/badge2.png\")\n\tif tex is Texture2D and tex.get_size() == Vector2(32, 32):\n\t\tprint(\"PLAY_PICTURE2_OK 32x32\")\n\telse:\n\t\tprinterr(\"PLAY_PICTURE2_MISSING\")\nfunc _process(_dt: float) -> void:\n\t_frames += 1\n\tif _frames >= 5:\n\t\tget_tree().quit(0)\n")
	await Sandbox.run_command(studio, {
		"argv": ["godot", "--headless", "--path", "/work", "--import"],
		"base_dir": dirs.game, "overlay_upper": ov2.upper, "overlay_work": ov2.work, "use_cgroup": false
	})
	fb.overlay = ov2
	fb._on_apply()
	fb._toggle_play()
	_check(fb._play_waiting and fb._stop_btn.visible, "play-import: second Play waits during Apply import")
	fb._on_stop()
	dl = Time.get_ticks_msec() + 20000
	while (fb._importing or fb._view_busy or fb._play_waiting) and Time.get_ticks_msec() < dl:
		await process_frame
	_check(fb._play_handle.is_empty() and fb._imports_dirty, "play-import: Stop during the wait cancels Play without starting it")

	# 3) The skipped import is still known after switching folders and after reopening the board.
	for step in [[tmp.path_join("board_play_other_proj"), false], [proj, true]]:
		FreeMake.init_project(step[0])
		fb._request_games()
		fb._choose_project_dir()
		var picker: FileDialog = fb.find_children("*", "FileDialog", false, false).back()
		picker.dir_selected.emit(step[0])
		picker.hide()
		await _wait_idle(fb)
		_check(fb._imports_dirty == step[1], "play-import: skipped import belongs to its own folder: %s" % step[0])
	fb.close_board()
	await process_frame
	studio._free_make(proj)
	fb = studio.free_board
	await _wait_idle(fb)

	fb._toggle_play()
	_check(fb._play_waiting and fb._importing, "play-import: next Play imports the skipped files before starting")
	dl = Time.get_ticks_msec() + 60000
	while fb._play_handle.is_empty() and Time.get_ticks_msec() < dl:
		await process_frame
	_check(not fb._play_handle.is_empty() and not fb._imports_dirty, "play-import: Play started after catching up on import")
	dl = Time.get_ticks_msec() + 30000
	while not fb._play_handle.is_empty() and Time.get_ticks_msec() < dl:
		await process_frame
	var pout2 := FreeMake.inspect_play_outputs(proj)
	_check("PLAY_PICTURE2_OK 32x32" in pout2.log and not ("PLAY_PICTURE2_MISSING" in pout2.log), "play-import: caught-up Play loaded the new picture cleanly: " + pout2.log.right(400))

	OS.set_environment("WAYLAND_DISPLAY", old_wd)
	OS.set_environment("XDG_RUNTIME_DIR", old_xdg)
	Sandbox.stop_private_display(disp)
	fb.close_board()
	studio.queue_free()
	await process_frame

func _fixture_game_reply() -> String:
	return """PLAN-ONE: build tiny fixture 3D game with baked binary Hero.scn, procedural Terrace, beacon, and procedural audio.

=== FILE: project.godot ===
config_version=5

[application]
config/name="Tiny Free Game"
run/main_scene="res://scenes/main.tscn"

[rendering]
renderer/rendering_method="gl_compatibility"
=== END FILE ===

=== FILE: items/hero/sculpt.py ===
# Hero procedural sculpt generator (kept alongside Hero.scn for future edits)
print("hero sculpt ok")
=== END FILE ===

=== FILE: items/hero/Bake.gd ===
extends SceneTree
func _init() -> void:
	var hero := Node3D.new()
	hero.name = "Hero"
	hero.set_meta("character_id", "hero_actor")
	hero.set_meta("display_name", "Hero Actor")
	var mi := MeshInstance3D.new()
	mi.name = "Body"
	mi.mesh = CapsuleMesh.new()
	hero.add_child(mi); mi.owner = hero
	var ap := AnimationPlayer.new()
	ap.name = "AnimationPlayer"
	var lib := AnimationLibrary.new()
	var idle := Animation.new(); idle.length = 1.0
	var greet := Animation.new(); greet.length = 1.0
	lib.add_animation("idle", idle)
	lib.add_animation("greet", greet)
	ap.add_animation_library("", lib)
	ap.autoplay = "idle"
	hero.add_child(ap); ap.owner = hero
	var ps := PackedScene.new()
	ps.pack(hero)
	ResourceSaver.save(ps, "res://items/hero/Hero.scn", ResourceSaver.FLAG_COMPRESS)
	hero.free()
	quit(0)
=== END FILE ===

=== FILE: items/beacon/beacon.tscn ===
[gd_scene load_steps=2 format=3]

[sub_resource type="CylinderMesh" id="1"]
top_radius = 0.15
bottom_radius = 0.2
height = 1.4

[node name="Beacon" type="Node3D"]
metadata/grove_id = "beacon"

[node name="Post" type="MeshInstance3D" parent="."]
transform = Transform3D(1, 0, 0, 0, 1, 0, 0, 0, 1, 0, 0.7, 0)
mesh = SubResource("1")
=== END FILE ===

=== FILE: RoomBuilder.gd ===
extends Node3D

func build_room() -> void:
	var floor_mesh := MeshInstance3D.new()
	floor_mesh.name = "Terrace"
	var pm := PlaneMesh.new()
	pm.size = Vector2(8, 8)
	floor_mesh.mesh = pm
	add_child(floor_mesh)
=== END FILE ===

=== FILE: scenes/main.gd ===
extends Node3D

const RoomBuilder = preload("res://RoomBuilder.gd")
var _phase := 0.0
var _pb: AudioStreamGeneratorPlayback
var _spawned := false

func _ready() -> void:
	var rb := RoomBuilder.new()
	rb.name = "RoomRoot"
	add_child(rb)
	rb.build_room()
	var asp := AudioStreamPlayer.new()
	var gen := AudioStreamGenerator.new()
	gen.mix_rate = 44100.0
	gen.buffer_length = 0.25
	asp.stream = gen
	add_child(asp)
	asp.play()
	_pb = asp.get_stream_playback()
	_fill()

func _fill() -> void:
	if _pb == null: return
	for _i in _pb.get_frames_available():
		var s := sin(_phase * TAU) * 0.3
		_pb.push_frame(Vector2(s, s))
		_phase = fmod(_phase + 261.63 / 44100.0, 1.0)

func _process(_dt: float) -> void:
	_fill()
	if not _spawned:
		_spawned = true
		var orb := Node3D.new()
		orb.name = "RuntimeOrb"
		orb.set_meta("grove_id", "runtime_orb")
		add_child(orb)
=== END FILE ===

=== FILE: scenes/main.tscn ===
[gd_scene load_steps=4 format=3]

[ext_resource type="Script" path="res://scenes/main.gd" id="1"]
[ext_resource type="PackedScene" path="res://items/beacon/beacon.tscn" id="2"]
[ext_resource type="PackedScene" path="res://items/hero/Hero.scn" id="3"]

[node name="Main" type="Node3D"]
script = ExtResource("1")
metadata/grove_id = "main_harbor"

[node name="Sun" type="DirectionalLight3D" parent="."]
transform = Transform3D(1, 0, 0, 0, 0.7, 0.7, 0, -0.7, 0.7, 2, 5, 3)

[node name="Beacon" parent="." instance=ExtResource("2")]
transform = Transform3D(1, 0, 0, 0, 1, 0, 0, 0, 1, 1.5, 0, 0)

[node name="Hero" parent="." instance=ExtResource("3")]
transform = Transform3D(1, 0, 0, 0, 1, 0, 0, 0, 1, -1.5, 0, 0)

[node name="Camera3D" type="Camera3D" parent="."]
transform = Transform3D(1, 0, 0, 0, 0.96, 0.28, 0, -0.28, 0.96, 0, 2.2, 5.0)
current = true
=== END FILE ===

=== FILE: grove.relations.json ===
{
  "items": {
    "beacon": {"name": "Harbor Beacon", "kind": "light post", "relations": {"place": "main_harbor"}, "files": ["items/beacon/"]}
  }
}
=== END FILE ===

=== ACTIONS ===
{"run":[["/usr/bin/echo","RESULT-ONE"],["godot","--headless","--path","/work","--script","items/hero/Bake.gd"],["godot","--headless","--path","/work","--import"]]}
=== END ACTIONS ===
"""
