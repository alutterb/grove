extends SceneTree
## Tests Stage 2 (part 1): bounded index + find/read with retention across turns,
## saved drafts with crash/disconnect/changed-world recovery, raised project
## decision limits, and focused editing for actors and enemies.
const Studio = preload("res://addons/grove/studio.gd")
const Store = Studio.Store
const Model = Studio.Model
const Draft = preload("res://addons/grove/game_draft.gd")
const Lookup = preload("res://addons/grove/world_lookup.gd")
const DraftStore = preload("res://addons/grove/draft_store.gd")
const FocusPlan = preload("res://addons/grove/focus_plan.gd")
const FocusStore = preload("res://addons/grove/focus_store.gd")
const FocusSession = preload("res://addons/grove/focus_session.gd")
const English = preload("res://addons/grove/english.gd")
const Graph = preload("res://addons/grove/graph.gd")
const Memory = preload("res://addons/grove/memory_english.gd")
const Parts = preload("res://runtime/partitions.gd")
const Pack = preload("res://addons/grove/pack.gd")
const Recovery = preload("res://addons/grove/recovery.gd")

class MockModel extends "res://addons/grove/model.gd":
	var queue := []
	var prompts := []
	func _ask(_cfg:Dictionary, _id:String, query:String) -> Dictionary:
		prompts.append(query)
		if queue.is_empty(): return {"error":"Unexpected request"}
		var next = queue.pop_front()
		if next is Dictionary and next.has("__error"): return {"error":str(next.__error)}
		return {"raw":next if next is String else JSON.stringify(next)}

class MockTransport extends "res://addons/grove/model_http.gd":
	var calls := []
	var queue := []
	func play(items:Array):
		queue = items.duplicate()
	func request(node:Node, url:String, _headers:PackedStringArray, payload:String, _timeout:int, _limit:int, reader=null) -> Array:
		_cancelled = false
		var body = Store.parse(payload) if payload else {}
		calls.append({"url":url, "body":body})
		var next = queue.pop_front() if not queue.is_empty() else {"ops":[]}
		if next is Dictionary and next.has("__error"):
			return [HTTPRequest.RESULT_SUCCESS, 502, PackedStringArray(), JSON.stringify({"error":str(next.__error)}).to_utf8_buffer()]
		var raw:String = next if next is String else JSON.stringify(next)
		if reader != null:
			reader.line(JSON.stringify({"delta":raw}))
			await node.get_tree().process_frame
			if _cancelled: return [HTTPRequest.RESULT_CONNECTION_ERROR]
			reader.line(JSON.stringify({"raw":raw}))
			return [HTTPRequest.RESULT_SUCCESS, 200, PackedStringArray(), PackedByteArray()]
		await node.get_tree().process_frame
		return [HTTPRequest.RESULT_SUCCESS, 200, PackedStringArray(), JSON.stringify({"raw":raw}).to_utf8_buffer()]

var checks := 0
var failures := 0
var folder := ProjectSettings.globalize_path("user://big-room-test-%d-%d" % [OS.get_process_id(), Time.get_ticks_usec()])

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

func make_big_world(zones_count:int=60, props_per_zone:int=12) -> Dictionary:
	var w = Store.blank()
	w.title = "Big Frontier"
	w.zones.main = {"name":"Central Plaza","style":"oasis","description":"Starting hub."}
	for z in range(1, zones_count):
		var zid = "sector_%02d" % z
		w.zones[zid] = {"name":"Sector %02d" % z,"style":"industrial" if z % 2 == 0 else "desert","description":"Outpost sector %02d with long notes. %s" % [z, "Detail ".repeat(14)]}
		for p in props_per_zone:
			var pid = "crate_%02d_%02d" % [z, p]
			w.props[pid] = {"name":"Cargo %02d-%02d" % [z, p],"zone":zid,"kind":"crate" if p % 2 == 0 else "sign","pos":[p * 3.0, z * 1.5],"text":"Manifest entry for sector %02d slot %02d. %s" % [z, p, "Item ".repeat(18)]}
	# Add a secret binary payload on a mesh to verify public_record stripping on read/find.
	w.props.secret_mesh = {"name":"Relic","zone":"sector_55","kind":"box","pos":[2,2],
		"mesh":{"profile":"glb","size":[1,1,1],"data":"SUPER_SECRET_GLB_BYTES_DO_NOT_LEAK"}}
	w.actors.mara_far = {"name":"Mara Vance","zone":"sector_55","pos":[10,-4],"role":"Archivist","color":"#446688","dialogue":"mara_line"}
	w.dialogue.mara_line = {"speaker":"mara_far","text":"The lower sluice is rising.","choices":[]}
	w.enemies.drone_far = {"name":"Sluice Drone","zone":"sector_55","pos":[14,-2],"hp":45,"damage":8,"range":6}
	w.scripts = {"long_script":{"name":"Long Script","source":"on start:\n" + "    say(\"line\")\n".repeat(400)}}
	w.memory = {
		"vault_tone":{"text":"Keep vault warnings understated and calm. " + "Note. ".repeat(400),"watch":{"actors.mara_far":Memory._hash(w.actors.mara_far)}},
		"plaza_light":{"text":"Bright afternoon sun in central plaza.","watch":{"zones.main":Memory._hash(w.zones.main)}}
	}
	return w

func run():
	DirAccess.make_dir_recursive_absolute(folder)
	await test_big_context_and_lookup()
	await test_lookup_retention_eviction_and_chunking()
	await test_specialist_and_permissions()
	await test_decisions_raised_limits()
	await test_saved_draft_and_changed_world()
	await test_focused_actors_and_enemies()
	cleanup(folder)
	print("Big room · %d checks, %d failures" % [checks, failures])
	quit(int(failures > 0))

func test_big_context_and_lookup():
	var w1 = make_big_world(80, 15)
	var w2 = make_big_world(160, 15)
	check(JSON.stringify(w1).length() > Lookup.WHOLE_LIMIT, "Big fixture exceeds WHOLE_LIMIT")
	var ctx1 = Lookup.context("Check nearby.", w1, {"game":"Build.","game_reply":1}, {}, Model.OMITTED)
	var ctx2 = Lookup.context("Check nearby.", w2, {"game":"Build.","game_reply":1}, {}, Model.OMITTED)
	check(ctx1.length() < 80000 and ctx2.length() < 80000, "Big-world context stays bounded well below whole-world size (%d, %d)" % [ctx1.length(), ctx2.length()])
	check(absi(ctx2.length() - ctx1.length()) < 2000, "Doubling big world keeps context size essentially flat (%d vs %d)" % [ctx1.length(), ctx2.length()])
	var parsed = Store.parse(ctx1.get_slice("\n", 0))
	check(parsed.has("index") and parsed.index.counts.zones == 80 and parsed.index.counts.decisions == 2, "Compact index reports exact table and decision counts")
	check(parsed.index.places.size() == Lookup.INDEX_PLACES_LIMIT and parsed.index.places_omitted == 32, "Places list caps cleanly and reports places_omitted")
	check(parsed.index.omitted_records > 1000 and parsed.index.other_ids_omitted > 900, "Omitted record counts are explicit, never silent")
	check(parsed.project.memory.get("omitted", false) == true, "Large-world memory dictionary is omitted from raw project settings")

	# End-to-end find -> read -> edit on distant actor & decision.
	var bot = MockModel.new()
	root.add_child(bot)
	bot.queue = [
		{"find":[{"query":"Mara Vance","table":"actors"},{"query":"understated","table":"decisions"}]},
		{"read":["actors.mara_far","decisions.vault_tone","props.secret_mesh"]},
		{"read":"dialogue.mara_line","ops":[{"op":"patch","table":"actors","id":"mara_far","value":{"role":"Vault Archivist"}}]},
		{"ops":[{"op":"patch","table":"dialogue","id":"mara_line","value":{"text":"Keep your lamp low near the sluice."}}]}
	]
	var res = await Draft.extend("Update Mara Vance's warning to match the vault decision.", w1, {"table":"zones","id":"main"}, bot, "", {})
	check(res.has("world") and bot.prompts.size() == 4, "Multi-turn find, read, and edit completes in 4 turns")
	check(res.world.actors.mara_far.role == "Vault Archivist", "Edited distant actor")
	check(res.world.dialogue.mara_line.text == "Keep your lamp low near the sluice.", "Edited distant actor dialogue")
	check("SUPER_SECRET_GLB_BYTES_DO_NOT_LEAK" not in bot.prompts[2], "read strips binary mesh.data via public_record")
	# Retained reads: prompt 3 (after editing mara_far) STILL includes decisions.vault_tone AND shows mara_far in its updated edited form!
	check("Vault Archivist" in bot.prompts[3] and "Keep vault warnings understated" in bot.prompts[3] and "lower sluice is rising" in bot.prompts[3],
		"Retained reads keep earlier decision AND refresh edited actor to latest state")
	# Zone filter & pagination on find.
	var st = Lookup.new_state()
	var page1 = Lookup.apply_turn(st, w1, {"table":"props","zone":"Sector 55","kind":"crate","limit":5,"offset":0}, null, false)
	check('"total":8' in page1.prompt and '"shown":5' in page1.prompt and '"remaining":3' in page1.prompt and '"next_offset":5' in page1.prompt,
		"Zone and kind filters with pagination report total, shown, remaining, next_offset")
	var unknown = Lookup.apply_turn(Lookup.new_state(), w1, {"place":"Sector 55","colour":"red"}, {"ref":"actors.mara_far","depth":2}, false)
	var told = Store.parse(unknown.prompt.split("\n")[-1])
	check(told.errors.size() == 2 and "place" in told.errors[0] and "colour" in told.errors[0] and "depth" in told.errors[1] and not told.has("find"), "Every unknown lookup field is reported")
	# A copied request cannot look records up, so it says what is missing instead.
	var linked = w1.duplicate(true)
	linked.localization = {"notes":"x".repeat(9000)}
	var pasted = Model.prompt("Tidy the plaza.", linked, {"table":"zones","id":"main"}, "general")
	check("Use find" not in pasted and "use find" not in pasted and '"read":' not in pasted, "External request offers no lookup")
	check("This request leaves out" in pasted and "localization settings" in pasted and "project decision" in pasted.to_lower(), "External request names what it leaves out")
	# A match deep in a long text is shown, in whichever field holds it.
	var deep = Store.blank()
	deep.props.log = {"name":"Log","zone":"main","kind":"sign","pos":[1,1],"text":"Quiet day. ".repeat(60),"description":"Dry page. ".repeat(60) + "The brass key opens the sluice." + " Dry page.".repeat(60)}
	deep.memory = {"rule":{"text":"Padding words. ".repeat(60) + "Never flood the brass vault.","watch":{}}}
	var seen = Store.parse(Lookup.apply_turn(Lookup.new_state(), deep, {"query":"brass"}, null, false).prompt.split("\n")[-1]).find[0].matches
	check(seen.size() == 2 and seen.all(func(row): return "brass" in row.snippet and row.snippet.length() <= 161), "Find snippets show the text around the matched words")
	var dec_zone = Lookup.apply_turn(Lookup.new_state(), w1, {"table":"decisions","zone":"sector_55"}, null, false)
	check("decisions.vault_tone" in dec_zone.prompt and "decisions.plaza_light" not in dec_zone.prompt, "Decision find filters by watched record zone")
	# Nearby unselected big mesh is outlined on large worlds so it doesn't crowd out other nearby records.
	var big_sculpt = w1.duplicate(true)
	var parts_map = {}
	for i in 60: parts_map["piece_%02d" % i] = {"shape":"loft","points":[[0,0,0],[1,1,1],[2,2,2],[3,3,3]]}
	big_sculpt.props.giant_statue = {"name":"Colossus","zone":"main","kind":"box","pos":[1,1],"mesh":{"profile":"sculpt","parts":parts_map}}
	var sc_ctx = Lookup.context("Check nearby.", big_sculpt, {"game":"Build.","game_reply":0}, {}, Model.OMITTED)
	check('"omitted":true' in sc_ctx and '"piece_00"' in sc_ctx and '"read":"props.giant_statue"' in sc_ctx,
		"Unselected nearby large mesh is outlined with part names and read ref on big worlds")
	var named_ctx = Lookup.context("Modify Colossus.", big_sculpt, {"game":"Build.","game_reply":0}, {}, Model.OMITTED)
	check('"points":[[0,0,0]' in named_ctx, "Explicitly named large mesh still goes whole")
	bot.free()

func test_lookup_retention_eviction_and_chunking():
	var w = Store.blank()
	w.scripts = {}
	# Create 10 big records (~35k chars each = 350k > 200k LOOKUP_LIMIT) plus one huge 260k script for single-record chunking.
	for i in 10:
		w.scripts["big_%d" % i] = {"name":"Big %d" % i,"source":"on start:\n" + ("    say(\"pad_%d_\" + \"x\".repeat(10))\n" % i).repeat(950)}
	w.scripts.giant = {"name":"Giant","source":"on start:\n" + "    say(\"0123456789abcdefghij\")\n".repeat(7500)}

	var st = Lookup.new_state()
	for i in 8:
		Lookup.apply_turn(st, w, null, "scripts.big_%d" % i, false)
	check(not st.dropped_reads.is_empty() and "scripts.big_0" in st.dropped_reads, "Exceeding LOOKUP_LIMIT drops oldest read and names it in dropped_reads")
	check(st.last_rendered.length() <= Lookup.LOOKUP_LIMIT + 1500, "Rendered lookup stays within LOOKUP_LIMIT")
	# Re-reading a dropped ref reloads it cleanly with repeated == false!
	var reread = Lookup.apply_turn(st, w, null, "scripts.big_0", false)
	check(not reread.repeated and "scripts.big_0" not in st.dropped_reads and "pad_0_" in reread.prompt, "Re-reading a dropped ref reloads it without repeat penalty")
	# Repeating the exact same already-retained read with no edits triggers repeated == true.
	var dup = Lookup.apply_turn(st, w, null, "scripts.big_0", false)
	check(dup.repeated and "already have this exact lookup result" in dup.prompt, "Repeating an already-shown read with no edits notifies the model")

	# Single record larger than LOOKUP_LIMIT chunks with offset/remaining_chars/next_offset.
	var cst = Lookup.new_state()
	var c1 = Lookup.apply_turn(cst, w, null, "scripts.giant", false)
	check('"remaining_chars":' in c1.prompt and '"next_offset":' in c1.prompt and '"chunk":' in c1.prompt, "Oversized single record chunks with remaining_chars and next_offset")
	var json_line = c1.prompt.split("\n")[-1]
	var data = Store.parse(json_line)
	var next_off = int(data.read[0].next_offset)
	var c2 = Lookup.apply_turn(cst, w, null, {"ref":"scripts.giant","offset":next_off}, false)
	check('"offset":%d' % next_off in c2.prompt and '"remaining_chars":0' in c2.prompt, "Second chunk reads the rest of the oversized record cleanly")

func test_specialist_and_permissions():
	var w = make_big_world(4, 4)
	w.props.sign_main = {"name":"Plaza Sign","zone":"main","kind":"sign","pos":[1,1],"text":"Old sign."}
	var bot = MockModel.new()
	root.add_child(bot)
	# @writing on props.sign_main finds & reads distant Mara Vance, then edits sign_main ONLY.
	bot.queue = [
		{"find":{"query":"Mara","table":"actors"}},
		{"read":"actors.mara_far"},
		{"text":"Ask Archivist Mara Vance in Sector 55."}
	]
	var review = {}
	var plan = await bot.request("@writing Mention the archivist on this sign.", w, {"table":"props","id":"sign_main"}, "auto", "", review)
	check(plan == {"ops":[{"op":"patch","table":"props","id":"sign_main","value":{"text":"Ask Archivist Mara Vance in Sector 55."}}]} and review.calls == 3,
		"Specialist @writing uses find and read before editing its permitted target")
	# A read-only turn keeps the correction and the kept edit, for specialists and builds alike.
	var good = {"op":"patch","table":"props","id":"sign_main","value":{"color":"#224466"}}
	var bad = {"op":"patch","table":"props","id":"missing_sign","value":{"color":"#112233"}}
	for role in ["@level Recolor both signs.", ""]:
		bot.prompts.clear()
		bot.queue = [{"ops":[good,bad]}, {"read":"props.sign_main"}, {"read":"actors.mara_far"}, {"ops":[]}]
		if role:
			var level_good = {"op":"patch","table":"props","id":"sign_main","value":{"pos":[2,2]}}
			bot.queue[0] = {"ops":[level_good,bad]}
			await bot.request(role, w, {}, "auto", "", {})
		else:
			await Draft.extend("Recolor both signs.", w, {}, bot, "", {})
		check(bot.prompts.size() == 4 and "Correct these problems" in bot.prompts[2] and "missing_sign" in bot.prompts[2] and "missing_sign" in bot.prompts[3] and "sign_main" in bot.prompts[3],
			"Lookup turns keep corrections and kept edits · " + str(bot.prompts.size()))
	# Permissions still hold: @textures cannot edit actors.mara_far's dialogue even after reading it.
	bot.queue = [
		{"read":"actors.mara_far"},
		{"ops":[{"op":"patch","table":"dialogue","id":"mara_line","value":{"text":"Hacked"}}]},
		{"color":"#224466"}
	]
	review = {}
	plan = await bot.request("@textures Match Mara's coat color.", w, {"table":"props","id":"sign_main"}, "auto", "", review)
	check(plan == {"ops":[{"op":"patch","table":"props","id":"sign_main","value":{"color":"#224466"}}]},
		"Permissions and scope checks still reject out-of-scope edits after read")
	# @structures combines find with commands cleanly (structure_plan expects single key after stripping find).
	bot.queue = [
		{"find":{"table":"zones","query":"Plaza"}},
		{"commands":["Build a 10 by 8 gallery room named Hall at (0, -8)."]}
	]
	review = {}
	plan = await bot.request("@structures Build a hall.", w, {}, "auto", "", review)
	check(plan.has("ops") and not plan.ops.is_empty() and review.calls == 2, "@structures works with find before commands")
	bot.free()

func test_decisions_raised_limits():
	var w = Store.blank()
	var long_text = "Design rule: " + "a".repeat(5000)
	var watches = {}
	for i in 50:
		var pid = "p_%d" % i
		w.props[pid] = {"name":"Prop %d" % i,"zone":"main","kind":"box","pos":[i,0]}
		watches["props." + pid] = Memory._hash(w.props[pid])
	w.memory = {"big_rule":{"text":long_text,"watch":watches}}
	check(Graph.validate_memory(w.memory) == "", "Accept >1200-char decision and >32 watches (row 9 raised limits)")
	var too_long = {"bad":{"text":"x".repeat(16001),"watch":{}}}
	check(Graph.validate_memory(too_long) != "", "Reject >16,000-char decision")
	var ctx = Memory.context(w, "big_rule", {"table":"props","id":"p_0"})
	check("big_rule" in ctx and '"total_chars":5013' in ctx and '"total_watches":50' in ctx,
		"Decisions.context notes truncated text length and total watches instead of silent truncation")

func test_saved_draft_and_changed_world():
	var path = folder.path_join("draft_proj.json")
	var base = Store.blank()
	base.title = "Base World"
	check(Store.export_world(base, path) == "", "Write base project for draft recovery test")
	var transport = MockTransport.new()
	var screen = Studio.new()
	screen.db = Store.new(path)
	screen.model._transport = transport
	root.add_child(screen)
	await process_frame
	screen._set_ai("gguf", "local.gguf")
	screen.input.text = "Build a two-reply mystery."
	# Reply 1 succeeds with next; Reply 2 drops connection (provider error)!
	var r1 = {"next":"Add the detective.","ops":[
		{"op":"project","value":{"title":"Harbor Mystery"}},
		{"op":"put","table":"zones","id":"dock","value":{"name":"Dock","style":"industrial"}}
	]}
	var r2 = {"ops":[
		{"op":"put","table":"actors","id":"detective","value":{"name":"Cole","zone":"dock","pos":[2,2],"role":"Detective"}}
	]}
	transport.play([r1, {"__error":"Connection lost."}])
	await screen._submit()
	check(DraftStore.exists(path), "Draft file saved to disk after reply 1 even when reply 2 lost connection")
	var saved = DraftStore.load_draft(path)
	check(saved.get("replies") == 1 and saved.get("note") == "Add the detective." and saved.get("draft", {}).get("title") == "Harbor Mystery",
		"Saved draft holds reply 1 world, note, and reply count")
	# Simulate closing Godot completely without clicking Apply or Discard!
	screen.free()
	await process_frame

	# Reopen a fresh Studio: it detects the saved draft and lets the user continue!
	var reopened = Studio.new()
	reopened.db = Store.new(path)
	reopened.model._transport = transport
	root.add_child(reopened)
	await process_frame
	reopened._set_ai("gguf", "local.gguf")
	check("SAVED DRAFT" in reopened.heading.text and "Harbor Mystery" in reopened.info.get_parsed_text(),
		"Reopening Studio surfaces the unfinished saved draft")
	transport.play([r2])
	await reopened._continue_saved_draft()
	check(reopened.pending.has("world") and reopened.pending.world.actors.has("detective") and reopened.pending.world.zones.has("dock"),
		"Continuing saved draft resumes from reply 2 and produces complete preview · " + reopened.info.get_parsed_text().left(240))
	check(reopened.db.world.title == "Base World", "Resuming opens preview without auto-applying")
	reopened._accept()
	check(not DraftStore.exists(path) and reopened.db.world.title == "Harbor Mystery", "Apply removes saved draft file")
	reopened.free()
	await process_frame

	# Now test: saved draft whose world on disk changed since the draft was saved!
	var stale_draft = {"id":"earlier","kind":"extend","base_revision":"0".repeat(64),"prompt":"Old edit.","active":{},
		"draft":base.merged({"title":"Stale Edit"}, true),"operations":[{"op":"project","value":{"title":"Stale Edit"}}],
		"note":"More edits.","replies":1,"repairs":[],"missing":[],"logbook":[],"lookup_reads":[]}
	check(DraftStore.save(path, stale_draft) == "", "Write draft from an older project revision")
	var s2 = Studio.new()
	s2.db = Store.new(path)
	root.add_child(s2)
	await process_frame
	check("project changed since this draft was saved" in s2.info.get_parsed_text().to_lower(),
		"Changed-world draft warns the person clearly on reopen")
	check(s2.db.world.title == "Harbor Mystery", "Changed-world draft never overwrites newer work automatically")
	# Unrelated work leaves the saved draft alone, whether applied, discarded or built by the model.
	s2.model._transport = transport
	s2._set_ai("gguf", "local.gguf")
	var saved_bytes = FileAccess.get_file_as_string(DraftStore.path_for(path))
	s2._propose({"ops":[{"op":"patch","table":"zones","id":"dock","value":{"name":"Old Dock"}}]})
	check("Continue building saved draft" not in s2.info.get_parsed_text(), "Unrelated review does not offer the saved draft")
	s2._discard()
	s2._propose({"ops":[{"op":"patch","table":"zones","id":"dock","value":{"name":"Old Dock"}}]})
	s2._accept()
	transport.play([{"ops":[{"op":"patch","table":"zones","id":"dock","value":{"name":"New Dock"}}]}])
	await s2._model_preview({"text":"Rename the dock."})
	check(s2.pending.has("world") and "earlier saved draft" in str(s2.pending.warnings).to_lower(), "A request that cannot be saved says so")
	s2._accept()
	check(s2.db.world.zones.dock.name == "New Dock" and FileAccess.get_file_as_string(DraftStore.path_for(path)) == saved_bytes, "Unrelated proposals leave the saved draft untouched")
	s2._review_saved_draft()
	check(s2.pending.has("world") and "changed since this draft was saved" in str(s2.pending.warnings).to_lower(),
		"Reviewing changed-world draft keeps warning visible before Apply")
	# Draft files are rejected as direct world targets and excluded from exports, packs, and backups.
	var draft_file = DraftStore.path_for(path)
	check(not Store._valid_destination(draft_file) and Store.export_world(base, draft_file) != "", "Export refuses .grove-draft.json destination")
	var pck_path = folder.path_join("export_check.pck")
	check(Pack.build(base, pck_path) == "", "Build pack beside an active saved draft")
	check(not FileAccess.get_file_as_bytes(pck_path).hex_encode().contains("Stale Edit".to_utf8_buffer().hex_encode()), "Pack omits .grove-draft.json")
	check(Recovery.capture(path, FileAccess.get_sha256(path), "World edit") == "", "Backup capture succeeds beside an active saved draft")
	var snaps = DirAccess.get_files_at(Recovery.folder(path))
	var snap_has_draft = false
	for snap in snaps:
		if FileAccess.get_file_as_bytes(Recovery.folder(path).path_join(snap)).hex_encode().contains("Stale Edit".to_utf8_buffer().hex_encode()):
			snap_has_draft = true
	check(not snap_has_draft, "Backup snapshot omits .grove-draft.json")
	s2._discard()
	check(not DraftStore.exists(path) and s2.db.world.title == "Harbor Mystery", "Discarding removes stale draft and preserves newer work")
	# Old saved whole-game drafts (kind=new) already on disk are NEVER deleted on reopen and remain reviewable.
	var old_new_draft = {"id":"legacy-new","kind":"new","base_revision":"0".repeat(64),"prompt":"Old game prompt.","active":{},
		"draft":base.merged({"title":"Legacy Saved Draft"}, true),"operations":[{"op":"project","value":{"title":"Legacy Saved Draft"}}],
		"note":"Finish roof.","replies":1,"repairs":[],"missing":[],"logbook":[],"lookup_reads":[]}
	check(DraftStore.save(path, old_new_draft) == "", "Write legacy kind=new saved draft on disk")
	var s3 = Studio.new()
	s3.db = Store.new(path)
	root.add_child(s3)
	await process_frame
	check(DraftStore.exists(path) and "SAVED DRAFT" in s3.heading.text and "Legacy Saved Draft" in s3.info.get_parsed_text(),
		"Old saved kind=new draft on disk is preserved and surfaced on reopen")
	s3._review_saved_draft()
	check(s3.pending.has("world") and s3.pending.world.title == "Legacy Saved Draft", "Old saved kind=new draft can still be reviewed")
	s3._discard()
	s3.free()
	await process_frame
	transport.play([{"read":"zones.dock"}, {}])
	await s2._model_preview({"text":"Check the dock name."})
	check(not DraftStore.exists(path) and "MODEL FINISHED" in s2.heading.text, "A finished request without edits leaves no draft")
	transport.play([{"next":"Rename the dock.","ops":[]}, {}])
	await s2._model_preview({"text":"Plan the dock."})
	check(not DraftStore.exists(path), "A draft goes once its only note is done")
	# Lookups alone never leave a draft, however the request ends.
	transport.play([{"read":"zones.dock"}, {"__error":"Connection lost."}])
	await s2._model_preview({"text":"Rename the dock."})
	check(not DraftStore.exists(path) and s2.pending.is_empty(), "A lookup followed by a lost connection leaves no draft")
	transport.play([{"read":"zones.dock"}, {"read":"zones.main"}])
	var before_cancel = transport.calls.size()
	s2._model_preview({"text":"Rename the dock."})
	while transport.calls.size() < before_cancel + 2: await process_frame
	s2.cancel_plan.pressed.emit()
	while s2.busy: await process_frame
	check(not DraftStore.exists(path) and s2.pending.is_empty(), "Cancelling after a lookup leaves no draft")
	# Earlier find results come back when a draft continues.
	transport.play([{"next":"Rename the dock.","find":{"query":"dock","table":"zones"}}, {"read":"zones.main"}, {"__error":"Connection lost."}])
	await s2._model_preview({"text":"Rename the dock."})
	check(DraftStore.exists(path), "A note keeps the draft")
	transport.play([{}])
	await s2._continue_saved_draft()
	var resumed:String = transport.calls[-1].body.prompt
	check('"matches":[' in resumed and "zones.dock" in resumed.split("Lookup results")[-1] and not DraftStore.exists(path), "Continuing a draft restores its earlier find results")
	# Revising a proposal replaces the draft that proposal came from.
	transport.play([{"ops":[{"op":"patch","table":"zones","id":"dock","value":{"name":"Pier"}}]}])
	await s2._model_preview({"text":"Rename the dock."})
	transport.play([{"read":"zones.dock"}, {"ops":[{"op":"patch","table":"zones","id":"dock","value":{"name":"Quay"}}]}])
	await s2._model_preview(s2.pending.model_request.merged({"note":"Call it Quay."}, true))
	check(DraftStore.load_draft(path).get("draft", {}).get("zones", {}).get("dock", {}).get("name") == "Quay" and s2.pending.world.zones.dock.name == "Quay", "Revise updates its own draft")
	s2._discard()
	check(not DraftStore.exists(path), "Discarding a proposal removes its own draft")
	# An interrupted build remembers the correction it still owes.
	transport.play([{"ops":[{"op":"patch","table":"zones","id":"dock","value":{"name":"Pier"}},{"op":"patch","table":"zones","id":"nowhere","value":{"name":"X"}}],"read":"zones.dock"}, {"__error":"Connection lost."}])
	await s2._model_preview({"text":"Rename both docks."})
	s2.pending = {}
	transport.play([{"ops":[]}])
	await s2._continue_saved_draft()
	check("nowhere" in JSON.stringify(transport.calls[-1].body), "Continuing a draft resends the outstanding correction")
	s2._discard()
	s2.free()

func test_focused_actors_and_enemies():
	var path = folder.path_join("focus_placed.json")
	var w = Store.blank()
	w.title = "Placed Focus"
	w.partition = {"size":16,"cache":4,"page_kib":64,"prefetch":0}
	w.zones.yard = {"name":"Yard","style":"desert"}
	# Deliberately use the same ID "scout" across ALL THREE placed tables to verify zero cross-table collision!
	w.props.scout = {"name":"Scout Sign","zone":"main","kind":"sign","pos":[2,2],"text":"Keep moving."}
	w.actors.scout = {"name":"Scout Mara","zone":"main","pos":[4,2],"role":"Guide","color":"#336699"}
	w.enemies.scout = {"name":"Scout Drone","zone":"main","pos":[5,2],"hp":25,"damage":5,"range":4,"color":"#cc5533"}
	w.enemies.stalker = {"name":"Rust Stalker","zone":"yard","pos":[6,-3],"hp":40,"damage":9,"range":5,"color":"#aa3322"}
	check(Store.export_world(w, path) == "", "Write partitioned world with props, actors, enemies")
	# Draft file beside partitioned world does not travel in FocusStore.copy_world.
	DraftStore.save(path, {"kind":"extend","base_revision":"","prompt":"Ignore","active":{},"draft":w,"operations":[],"note":"x","replies":1,"repairs":[],"missing":[],"logbook":[],"lookup_reads":[]})
	var copied_focus = folder.path_join("focus_copy.json")
	check(FocusStore.copy_world(path, copied_focus) == "" and not DraftStore.exists(copied_focus), "FocusStore.copy_world omits .grove-draft.json")
	DraftStore.clear(path)

	var session = FocusSession.new()
	check(session.open(path) == "", "Open focused session")
	check(session.lens.stats().reads == 0, "Opening reads zero prop payload pages")
	# Unqualified "scout" reports ambiguity across props/actors/enemies instead of colliding.
	var ambig = session.commands([{"kind":"focus","value":"scout"}])
	check(ambig.has("error") and "Several records match" in ambig.error, "Unqualified shared ID across tables reports ambiguity cleanly")
	# Select and edit actor via FocusPlan + FocusStore (0 prop payload pages written!).
	check(session.choose("actors.scout") == "" and session.selected == "actors.scout", "Choose actor by qualified ref")
	var view = session.preview()
	check(not view.has("error") and view.world.actors.has("scout") and view.focus == {"table":"actors","id":"scout"},
		"Focused preview mounts nearby actors and sets actor focus")
	var prop_reads_before = session.lens.stats().reads
	var actor_plan = FocusPlan.propose(session.lens, "actors.scout", {"ops":[{"op":"patch","table":"actors","id":"scout","value":{"role":"Lead Guide","color":"#22aa88"}}]})
	check(not actor_plan.has("error") and actor_plan.selected == "actors.scout" and actor_plan.edits.has("actors.scout"),
		"FocusPlan previews actor patch cleanly")
	session.pending = actor_plan
	check(session.publish() == "", "Publish focused actor edit")
	check(session.store.last_write.written_payload_pages == 0, "Actor edit rewrites zero spatial prop payload pages")
	var reloaded = Parts.read(path).world
	check(reloaded.actors.scout.role == "Lead Guide" and reloaded.props.scout.text == "Keep moving." and reloaded.enemies.scout.hp == 25,
		"Actor edit persisted without touching same-ID prop or enemy")

	# Edit enemy in another zone via English command + FocusSession, then create & remove an enemy, then Undo!
	var res = session.commands([{"kind":"focus","value":"enemies.stalker"},{"kind":"edit","value":"Color it blue."}])
	check(not res.has("error") and session.selected == "enemies.stalker" and session.pending.edits.has("enemies.stalker"),
		"Focused commands select and edit an enemy across zones")
	var enemy_view = session.preview()
	check(enemy_view.zone == "yard" and enemy_view.world.enemies.has("stalker"), "Enemy preview mounts the enemy in its zone")
	check(session.publish() == "", "Publish enemy edit")
	check(Parts.read(path).world.enemies.stalker.color != "#aa3322", "Enemy color saved to partitioned world")
	check(session.travel(true) == "" and Parts.read(path).world.enemies.stalker.color == "#aa3322", "Undo restores previous enemy state")
	check(session.travel(false) == "" and Parts.read(path).world.enemies.stalker.color != "#aa3322", "Redo reapplies enemy state")

	# Read in the focused editor loads the full page, follows kept edits, and admits when it cannot.
	var bot = MockModel.new()
	root.add_child(bot)
	var ctx = FocusPlan.context(session.lens, "enemies.scout")
	bot.queue = [
		{"read":["props.scout","enemies.scout"],"ops":[{"op":"patch","table":"enemies","id":"scout","value":{"hp":77}}]},
		{"ops":[]}
	]
	var review = {"preview":func(plan): return FocusPlan._preview(ctx, plan),
		"fetch":func(table, id, kept): return FocusPlan.full_record(table, id, kept, ctx)}
	await bot.request("Match the sign.", ctx.world, ctx.focus.merged({"single_object":true}), "general", "", review)
	check(not ctx.world.props.scout.has("text") and bot.prompts.size() == 2 and "Keep moving." in bot.prompts[1] and '"hp":77' in bot.prompts[1].split("Lookup results")[-1].split("Grove kept")[0], "Focused read returns the full, current record")
	var partial = Lookup.apply_turn(Lookup.new_state(), ctx.world, null, "props.scout", false, func(_table, _id): return {"error":"Page missing."})
	var shown = Store.parse(partial.prompt.split("\n")[-1]).read[0]
	check(shown.has("outline") and not shown.has("record") and "Page missing." in shown.notice, "An outline is never presented as the full record")
	bot.free()

	# Create a new actor in focused editing and delete it cleanly.
	var add_actor = FocusPlan.propose(session.lens, "", {"ops":[{"op":"put","table":"actors","id":"new_npc","value":{"name":"Nora","zone":"main","pos":[1,-1],"role":"Medic"}}]})
	check(not add_actor.has("error") and add_actor.selected == "actors.new_npc", "FocusPlan allows creating a new actor")
	session.pending = add_actor
	check(session.publish() == "" and Parts.read(path).world.actors.has("new_npc"), "New actor published in focused editing")
	var rm_actor = FocusPlan.propose(session.lens, "actors.new_npc", {"ops":[{"op":"remove","table":"actors","id":"new_npc"}]})
	check(not rm_actor.has("error") and rm_actor.selected == "", "FocusPlan allows removing selected actor")
	session.pending = rm_actor
	check(session.publish() == "" and not Parts.read(path).world.actors.has("new_npc"), "Removed actor published cleanly")
	check(prop_reads_before >= 0 and session.lens.stats().reads == 0, "Reopened focused session keeps zero prop reads")
