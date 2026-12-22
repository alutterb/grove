extends SceneTree
## Table test over every way a model reply can go wrong (what the model is told,
## what the person sees, what is kept, and whether the build continues), plus
## envelope retention, focused director, planner policy, local timeout, revision
## integrity, and UI wording fixes.
const Studio = preload("res://addons/grove/studio.gd")
const Model = preload("res://addons/grove/model.gd")
const Store = Model.Store
const Draft = preload("res://addons/grove/game_draft.gd")
const Brief = preload("res://addons/grove/brief.gd")
const Planner = preload("res://addons/grove/planner.gd")
const FocusPlan = preload("res://addons/grove/focus_plan.gd")
const English = preload("res://addons/grove/english.gd")
const Atelier = preload("res://runtime/atelier.gd")
const AssemblyModel = preload("res://addons/grove/assembly_model.gd")
const ChatGPT = preload("res://addons/grove/chatgpt_plan.gd")

const SIGN = {"table":"props","id":"sign"}
const ITEM = {"op":"put","table":"items","id":"leaf","value":{"name":"Leaf"}}
const SECOND = {"op":"put","table":"items","id":"moss","value":{"name":"Moss"}}
const FIX = {"op":"patch","table":"items","id":"leaf","value":{"name":"Fern"}}
const TITLE = {"op":"project","value":{"title":"River"}}
const BAD_SCRIPT = {"op":"put","table":"scripts","id":"run","value":{"source":"on start:\n  OS.execute()"}}

class Bot extends Model:
	var answers = []
	var prompts = []
	var now_ms := 1000

	func _init():
		clock = func(): return now_ms
		advance_wait = func(ms): now_ms += ms

	func _ask(_cfg:Dictionary,_id:String,query:String) -> Dictionary:
		prompts.append(query)
		if not answers: return {"error":"Unexpected request"}
		var answer = answers.pop_front()
		if answer is Dictionary and (answer.has("error") or Store.is_retryable(answer) or Store.is_person(answer)):
			return answer
		return {"raw":answer if answer is String else JSON.stringify(answer)}

class TimeoutTransport extends "res://addons/grove/model_http.gd":
	var streamed_text := ""
	var reply_on_second := ""
	var calls := 0
	var last_bounds := []
	var last_body := {}
	func request(_node:Node,url:String,_headers:PackedStringArray,payload:String,timeout:int,limit:int,reader=null) -> Array:
		if url.ends_with("/api/tags"):
			return [HTTPRequest.RESULT_SUCCESS,200,[],'{"models":[{"name":"local:latest"}]}'.to_utf8_buffer()]
		calls += 1
		last_bounds = [timeout,limit]
		last_body = Store.parse(payload)
		if calls == 1:
			if reader:
				reader.line(JSON.stringify({"message":{"content":streamed_text},"done":false}))
			return [HTTPRequest.RESULT_TIMEOUT,200]
		if reader:
			reader.line(JSON.stringify({"message":{"content":reply_on_second},"done":false}))
			reader.line('{"done":true}')
		return [HTTPRequest.RESULT_SUCCESS,200,[],PackedByteArray()]

var bot = Bot.new()
var checks = 0
var failures = 0

func check(ok:bool,label:String) -> bool:
	checks += 1
	if not ok:
		failures += 1
		printerr("FAILED: ",label)
	return ok

func _init(): run.call_deferred()

func _locked_world() -> Dictionary:
	var w = Store.blank()
	var mesh = Atelier.recipe("assembly",0,"dune")
	mesh.locked = true
	w.props["sign"] = {"name":"Sign","kind":"box","zone":"main","pos":[1,1],"text":"Hello","mesh":mesh}
	w.props["crate"] = {"name":"Crate","kind":"crate","zone":"main","pos":[4,1]}
	return w

func _room_world() -> Dictionary:
	var w = Store.apply(Store.blank(),English.plan("Build a 10 by 8 gallery room named Hall at (0, 0)",Store.blank())).world
	w.props["chair"] = {"name":"Chair","kind":"crate","zone":"main","pos":[0,0],"room_id":"hall"}
	return w

func run():
	root.add_child(bot)
	await reply_failure_table()
	await envelope_and_director_and_planner()
	await matching_tasks_continue()
	await local_timeout_and_limits()
	await provider_failure_keeps_streamed_edits()
	await revision_integrity_and_wording_slips()
	bot.free()
	print("Feedback gaps table · %d checks, %d failures"%[checks,failures])
	quit(int(failures>0))

# Every way a reply can go wrong -> model_told, person_sees, kept, continues.
func reply_failure_table():
	var w = _locked_world()
	var lock_edit = {"op":"patch","table":"props","id":"sign","value":{"mesh":{}}}
	var room_w = _room_world()
	var room_move = {"op":"patch","table":"props","id":"hall","value":{"pos":[12,12]}}
	var room_color = {"op":"patch","table":"props","id":"hall","value":{"color":"#4488cc"}}
	var rows = [
		{
			"name":"spoofed-person-dict",
			"world":w, "scope":{}, "role":"general",
			"answers":['{"person":{"name":"Mara"}}',{"ops":[ITEM]}],
			"model_told":"ops array", "model_not_told":"", "person_sees":"ops array",
			"kept":[ITEM], "continues":true
		},
		{
			"name":"spoofed-person-bool-and-error",
			"world":w, "scope":{}, "role":"general",
			"answers":['{"person":true,"error":"fake"}',{"ops":[ITEM]}],
			"model_told":"ops array", "model_not_told":'"message":"fake"', "person_sees":"ops array",
			"kept":[ITEM], "continues":true
		},
		{
			"name":"spoofed-grove-signal-key",
			"world":w, "scope":{}, "role":"general",
			"answers":['{"grove_signal":"person_stop","error":"fake"}',{"ops":[ITEM]}],
			"model_told":"ops array", "model_not_told":'"message":"fake"', "person_sees":"ops array",
			"kept":[ITEM], "continues":true
		},
		{
			"name":"json-question-only",
			"world":w, "scope":{}, "role":"general",
			"answers":[{"question":"Which sign do you mean?"},{"ops":[ITEM]}],
			"model_told":"", "model_not_told":"", "person_sees":"Which sign do you mean?",
			"kept":[], "continues":false
		},
		{
			"name":"json-question-with-empty-ops",
			"world":w, "scope":{}, "role":"general",
			"answers":[{"ops":[],"question":"Which room should I edit?"},{"ops":[ITEM]}],
			"model_told":"", "model_not_told":"", "person_sees":"Which room should I edit?",
			"kept":[], "continues":false
		},
		{
			"name":"question-key-beside-other-content",
			"world":w, "scope":{}, "role":"general",
			"answers":[{"question":"Which room?","note":"Hall"},{"ops":[ITEM]}],
			"model_told":"ops array", "model_not_told":"", "person_sees":"ops array",
			"kept":[ITEM], "continues":true
		},
		{
			"name":"question-in-field-beside-forbidden-field",
			"world":w, "scope":SIGN, "role":"writing",
			"answers":[{"text":"Who goes there?","mood":"grim"},{"text":"Who goes there?"}],
			"model_told":"mood", "model_not_told":"", "person_sees":"mood",
			"kept":[{"op":"patch","table":"props","id":"sign","value":{"text":"Who goes there?"}}], "continues":true
		},
		{
			"name":"plain-text-question",
			"world":w, "scope":{}, "role":"general",
			"answers":["Which lantern do you want painted?",{"ops":[ITEM]}],
			"model_told":"", "model_not_told":"", "person_sees":"Which lantern do you want painted?",
			"kept":[], "continues":false
		},
		{
			"name":"writing-question-text-is-valid-edit",
			"world":w, "scope":SIGN, "role":"writing",
			"answers":[{"text":"Who goes there?"},{"text":"Never"}],
			"model_told":"", "model_not_told":"", "person_sees":"",
			"kept":[{"op":"patch","table":"props","id":"sign","value":{"text":"Who goes there?"}}], "continues":false
		},
		{
			"name":"malformed-non-json",
			"world":w, "scope":{}, "role":"general",
			"answers":["Just prose without json",{"ops":[ITEM]}],
			"model_told":"instead of JSON", "model_not_told":"", "person_sees":"instead of JSON",
			"kept":[ITEM], "continues":true
		},
		{
			"name":"empty-reply-text",
			"world":w, "scope":{}, "role":"general",
			"answers":["",{"ops":[ITEM]}],
			"model_told":"Expected a JSON object", "model_not_told":"", "person_sees":"Expected a JSON object",
			"kept":[ITEM], "continues":true
		},
		{
			"name":"mixed-good-and-bad-script",
			"world":w, "scope":{}, "role":"general",
			"answers":[{"ops":[ITEM,BAD_SCRIPT,TITLE]},{"ops":[FIX]}],
			"model_told":"scripts.run.source", "model_not_told":"", "person_sees":"scripts.run.source",
			"kept":[ITEM,TITLE,FIX], "continues":true
		},
		{
			"name":"locked-design-beside-bad-script-continues",
			"world":w, "scope":{}, "role":"general",
			"answers":[{"ops":[ITEM,lock_edit,BAD_SCRIPT]},{"ops":[FIX]}],
			"model_told":"scripts.run.source", "model_not_told":"Unlock", "person_sees":"Unlock the design of Sign",
			"kept":[ITEM,FIX], "continues":true
		},
		{
			"name":"locked-design-only-stops-at-person",
			"world":w, "scope":{}, "role":"general",
			"answers":[{"ops":[lock_edit]},{"ops":[ITEM]}],
			"model_told":"", "model_not_told":"", "person_sees":"Unlock the design of Sign",
			"kept":[], "continues":false
		},
		{
			"name":"focused-furnished-room-move-only-stops",
			"world":room_w, "scope":{"table":"props","id":"hall"}, "role":"general", "focused":true,
			"answers":[{"ops":[room_move]},{"ops":[room_color]}],
			"model_told":"", "model_not_told":"", "person_sees":"Switch to full editing to move a room with its contents.",
			"kept":[], "continues":false
		},
		{
			"name":"focused-furnished-room-move-beside-bad-continues",
			"world":room_w, "scope":{"table":"props","id":"hall"}, "role":"general", "focused":true,
			"answers":[{"ops":[room_color,room_move,BAD_SCRIPT]},{"ops":[]}],
			"model_told":"Focused editing changes one object", "model_not_told":"Switch to full editing", "person_sees":"Switch to full editing to move a room with its contents.",
			"kept":[room_color], "continues":true
		},
		{
			"name":"diagnostics-kept-when-run-ends-empty-after-401",
			"world":w, "scope":{}, "role":"general",
			"answers":[{"ops":[BAD_SCRIPT]},ChatGPT.problem(401),{"ops":[ITEM]}],
			"model_told":"scripts.run.source", "model_not_told":"", "person_sees":"scripts.run.source",
			"person_sees_2":"401", "kept":[], "continues":true
		},
		{
			"name":"diagnostics-kept-when-run-ends-with-question",
			"world":w, "scope":{}, "role":"general",
			"answers":[{"ops":[BAD_SCRIPT]},{"question":"Which way?"},{"ops":[ITEM]}],
			"model_told":"scripts.run.source", "model_not_told":"", "person_sees":"scripts.run.source",
			"person_sees_2":"Which way?", "kept":[], "continues":true
		},
		{
			"name":"diagnostics-kept-when-run-ends-on-empty-ops",
			"world":w, "scope":{}, "role":"general",
			"answers":[{"ops":[BAD_SCRIPT]},{"ops":[]}],
			"model_told":"scripts.run.source", "model_not_told":"", "person_sees":"scripts.run.source",
			"kept":[], "continues":true
		},
		{
			"name":"temporary-503-retries-and-recovers",
			"world":w, "scope":{}, "role":"general",
			"answers":[ChatGPT.problem(503),{"ops":[ITEM]}],
			"model_told":"", "model_not_told":"503", "person_sees":"503",
			"kept":[ITEM], "continues":true
		},
		{
			"name":"temporary-429-rate-limit-retries-and-recovers",
			"world":w, "scope":{}, "role":"general",
			"answers":[Store.retry_issue("ChatGPT rate limit reached. Retrying... (HTTP 429)",{"http_status":429}),{"ops":[ITEM]}],
			"model_told":"", "model_not_told":"429", "person_sees":"429",
			"kept":[ITEM], "continues":true
		},
		{
			"name":"terminal-429-usage-limit-stops-and-keeps",
			"world":w, "scope":{}, "role":"general",
			"answers":[{"ops":[ITEM,BAD_SCRIPT]},ChatGPT.problem(429),{"ops":[FIX]}],
			"model_told":"scripts.run.source", "model_not_told":"", "person_sees":"Usage limit",
			"kept":[ITEM], "continues":true, "leftover":1
		},
		{
			"name":"terminal-refusal-stops-and-keeps",
			"world":w, "scope":{}, "role":"general",
			"answers":[{"ops":[ITEM,BAD_SCRIPT]},{"error":"Claude declined this request. Nothing changed."},{"ops":[FIX]}],
			"model_told":"scripts.run.source", "model_not_told":"", "person_sees":"declined",
			"kept":[ITEM], "continues":true, "leftover":1
		},
	]
	for row in rows:
		bot.prompts.clear()
		bot.answers = row.answers.duplicate(true)
		var review = {}
		var scope = row.scope.duplicate(true)
		if row.get("focused",false):
			var ctx = {"world":row.world,"focus":scope,"revision":"r"}
			review.preview = func(edit): return FocusPlan._preview(ctx,edit)
			scope.single_object = true
		var plan = await bot.request("Edit this.",row.world,scope,row.role,"",review)
		var calls = bot.prompts.size()
		var expected_continues:bool = row.continues
		check((calls > 1) == expected_continues,row.name+" · continues ("+str(calls)+" calls)")
		if row.has("leftover"):
			check(bot.answers.size() == row.leftover,row.name+" · stopped before later answers")
		if row.model_told:
			check(calls > 1 and row.model_told in bot.prompts[-1],row.name+" · model told "+row.model_told)
		if row.model_not_told and calls > 1:
			var tail = bot.prompts[-1].split("Correct these problems")[-1] if "Correct these problems" in bot.prompts[-1] else bot.prompts[-1]
			check(row.model_not_told not in tail,row.name+" · model not told "+row.model_not_told)
		var person_text = str(plan.get("error","")) + "\n" + "\n".join(review.get("notes",[]))
		if row.person_sees:
			check(row.person_sees in person_text,row.name+" · person sees "+row.person_sees+" (got: "+person_text.left(240)+")")
		if row.has("person_sees_2"):
			check(row.person_sees_2 in person_text,row.name+" · person also sees "+row.person_sees_2)
		var actual_kept = plan.get("ops",[])
		check(actual_kept == row.kept,row.name+" · kept edits match (got: "+str(actual_kept).left(200)+")")
		if row.name == "locked-design-beside-bad-script-continues":
			check(w.props.sign.mesh.locked == true,"Lock itself stays intact")

func envelope_and_director_and_planner():
	var w = Store.blank()
	w.props["sign"] = {"name":"Sign","kind":"sign","zone":"main","pos":[1,1],"text":"Old"}
	w.props["other"] = {"name":"Other","kind":"sign","zone":"main","pos":[4,1],"text":"Keep"}
	# envelope-drops-field-replies: field + empty ops keeps field; field + non-empty ops keeps BOTH.
	bot.answers = [{"text":"Hello","ops":[]}]
	var p1 = await bot.request("@writing Say hello.",w,SIGN)
	check(p1.get("ops") == [{"op":"patch","table":"props","id":"sign","value":{"text":"Hello"}}],"Keep writing field beside empty ops")
	bot.answers = [{"scale":2,"ops":[{"op":"patch","table":"props","id":"sign","value":{"texture":"stone"}}]}]
	var p2 = await bot.request("@modeling Scale and stone.",w,SIGN)
	check(p2.get("ops",[]).size() == 2 and Store.apply(w,p2).world.props.sign.scale == 2 and Store.apply(w,p2).world.props.sign.texture == "stone","Keep both modeling field and ops")
	bot.answers = [{"commands":["Build a 10 by 8 gallery room named Hall at (0, -8)."],"ops":[{"op":"patch","table":"props","id":"sign","value":{"elevation":4}}]}]
	var p3 = await bot.request("@structures Build Hall and lift sign.",w,{})
	var w3 = Store.apply(w,p3).get("world",{})
	check(w3.get("props",{}).has("hall") and w3.get("props",{}).get("sign",{}).get("elevation") == 4,"Keep both structures commands and ops")
	bot.answers = [{"command":"Keep 3 autosaves","ops":[]}]
	var p4 = await bot.request("@continuity Keep 3 autosaves.",w,{})
	check(p4.get("ops",[]).size() == 1,"Keep campaign command beside empty ops")
	bot.answers = [{"pattern":"brass","ops":[]}]
	var p5 = await bot.request("@surfaces Brass.",w,SIGN)
	check(p5.get("ops",[]).size() == 1 and Store.apply(w,p5).world.props.sign.finish.pattern == "brass","Keep production field beside empty ops")
	bot.answers = [{"rate":3,"ops":[]}]
	var p6 = await bot.request("@simulation Clock rate 3.",w,{})
	check(p6.get("ops",[]).size() == 1 and Store.apply(w,p6).world.simulation.rate == 3,"Keep simulation field beside empty ops")
	# focused-director-drops-task-silently: mistyped role goes back to director instead of being dropped.
	bot.prompts.clear()
	bot.answers = [
		'{"writing":"Say Hello","texturs":"Make it stone"}',
		'{"writing":"Say Hello","textures":"Make it stone"}',
		{"text":"Hello"},
		{"texture":"stone"}
	]
	var team = await Brief.team("Say hello and make it stone.",w,SIGN,bot)
	check(team.has("world") and team.world.props.sign.text == "Hello" and team.world.props.sign.texture == "stone","Focused director retries mistyped role and runs both tasks · "+str(team.get("error","")))
	check("texturs" in bot.prompts[1],"Director is told which role was mistyped")
	# A question inside sign text is content, so the mistyped role beside it still goes back.
	bot.prompts.clear()
	bot.answers = [
		'{"writing":"Say \\"Who goes there?\\"","texturs":"Make it stone"}',
		'{"writing":"Say \\"Who goes there?\\"","textures":"Make it stone"}',
		{"text":"Who goes there?"},
		{"texture":"stone"}
	]
	var guard = await Brief.team('Set the text to "Who goes there?" and make it stone.',w,SIGN,bot)
	check(guard.has("world") and guard.world.props.sign.text == "Who goes there?" and guard.world.props.sign.texture == "stone","Sign text with a question does not end the Team run · "+str(guard.get("error","")))
	check(bot.prompts.size() == 4 and "texturs" in bot.prompts[1],"Director corrects a mistyped role beside a question in sign text")
	# Locked design in one Team task does not abandon remaining tasks.
	var lw = _locked_world()
	bot.answers = [{"parts":AssemblyModel.EXAMPLE},{"texture":"rust"}]
	var team_lock = await Brief.team("@sculpting props.sign: Rebuild the assembly parts.\n@textures props.crate: Make it rust.",lw,{},bot)
	check(team_lock.has("world") and team_lock.world.props.crate.texture == "rust" and team_lock.world.props.sign == lw.props.sign,"Remaining Team task runs after locked design · "+str(team_lock.get("error","")))
	check("Unlock the design of Sign" in str(team_lock.get("repairs",[])),"Locked Team task reported to person")
	# plan-policy-rejection-discards-plan: specialist extra conflicting edit goes back to specialist.
	bot.prompts.clear()
	bot.answers = [{"scale":2,"color":"#3077cc"},{"scale":2}]
	var planned = await Planner.prepare("Color Sign red. For Sign, ask modeling to scale it to 2.",w,{},bot)
	check(planned.has("world") and planned.world.props.sign.scale == 2 and planned.world.props.sign.color != "#3077cc","Specialist corrects policy-conflicting extra edit without discarding plan")
	check(bot.prompts.size() == 2 and "both change props.sign.color" in bot.prompts[-1],"Specialist receives the plan policy conflict message")
	# Conflict between the person's own sentences still goes to the person without looping.
	bot.prompts.clear()
	bot.answers = [{"text":"Two"}]
	var person_conflict = await Planner.prepare('Set the text of Sign to "One". For Sign, ask writing to say "Two".',w,{},bot)
	check(person_conflict.has("error") and "both change props.sign.text" in person_conflict.error and bot.prompts.is_empty(),"Person's own conflicting sentences stop at person without calling specialist")

func matching_tasks_continue():
	var w = Store.blank()
	w.props["a"] = {"name":"Ash","kind":"box","zone":"main","pos":[1,1],"texture":"stone","scale":2}
	w.props["b"] = {"name":"Birch","kind":"box","zone":"main","pos":[4,1]}
	bot.answers = [{"texture":"stone"},{"texture":"rust"}]
	var team = await Brief.team("@textures props.a: Make it stone.\n@textures props.b: Make it rust.",w,{},bot)
	check(team.has("world") and team.world.props.b.texture == "rust" and team.world.props.a == w.props.a,"Team carries on after a task that already matched · "+str(team.get("error","")))
	check("props.a already matched" in str(team.get("repairs",[])),"Team notes the task that already matched")
	bot.answers = [{"texture":"stone"},{"texture":"rust"},{"texture":"rust"}]
	team = await Brief.team("Keep the first proposal for props.a.texture.\n@textures props.a: Make it stone.\n@textures props.a: Make it rust.\n@textures props.b: Make it rust.",w,{},bot)
	check(bot.answers.is_empty() and "Kept the first proposal for props.a.texture" in str(team),"A matching task still counts as the first proposal · "+str(team).left(300))
	for reply in [{"scale":2},{},{"ops":[]}]:
		bot.answers = [reply,{"texture":"rust"}]
		var plan = await Planner.prepare("Color Birch red. For Ash, ask modeling to scale it to 2. For Birch, ask textures to use rust.",w,{},bot)
		check(plan.has("world") and plan.world.props.b.texture == "rust" and not plan.planning.blocked and not plan.planning.has("stopped"),"Plan carries on after a sentence without changes "+str(reply)+" · "+str(plan.get("error","")))
		check("Sentence 2 made no changes." in plan.get("planning",{}).get("notes",[]) and plan.get("planning",{}).get("steps",[]).any(func(step): return step.number == 2),"Plan shows the sentence without changes "+str(reply))
	bot.answers = [{}]
	var idle = await Planner.prepare("For Ash, ask modeling to scale it to 3.",w,{},bot)
	check("Sentence 1 made no changes." in idle.get("error",""),"A plan without any changes names the sentence · "+str(idle))

class BrokenStream extends "res://addons/grove/model_http.gd":
	var failure := {}
	var bodies := []
	func request(_node:Node,_url:String,_headers:PackedStringArray,payload:String,_timeout:int,_limit:int,reader=null) -> Array:
		bodies.append(Store.parse(payload))
		if bodies.size() == 1:
			reader.line(JSON.stringify({"delta":'{"ops":['+JSON.stringify(ITEM)+',{"op":"put"'}))
			reader.line(JSON.stringify(failure))
		elif bodies.size() == 2:
			reader.line(JSON.stringify({"raw":JSON.stringify({"ops":[TITLE]})}))
		return [HTTPRequest.RESULT_SUCCESS,200,[],PackedByteArray()]

func provider_failure_keeps_streamed_edits():
	for provider in ["claude","gemini",""]:
		for failure in [{"error":"Overloaded","retryable":true},{"error":"Internal failure"},{"error":"Dropped","partial":""}]:
			var hosted = Model.new()
			var transport = BrokenStream.new()
			transport.failure = failure
			hosted._transport = transport
			hosted.api_provider = provider
			hosted.clock = func(): return 1000
			hosted.advance_wait = func(_ms): pass
			root.add_child(hosted)
			hosted.text_delta.connect(func(_t): pass)
			var res = await hosted.request("Build a leaf",Store.blank(),{},"general","demo.gguf",{})
			check(res.get("ops") == [ITEM,TITLE] and transport.bodies.size() == 2,"Keep edits streamed before a failure · "+provider+" "+str(failure)+" · "+str(res))
			check('"kept":[{' in transport.bodies[-1].prompt and "Leaf" in transport.bodies[-1].prompt,"Next request carries on from the kept edits · "+provider)
			hosted.free()
	var refused = Model.new()
	var transport = BrokenStream.new()
	transport.failure = {"error":"Claude declined this request. Nothing changed.","refused":true}
	refused._transport = transport
	refused.api_provider = "claude"
	root.add_child(refused)
	refused.text_delta.connect(func(_t): pass)
	var res = await refused.request("Build a leaf",Store.blank(),{},"general","demo",{})
	check("declined" in res.get("error","") and transport.bodies.size() == 1,"A refusal after streamed text still stops")
	refused.free()

func local_timeout_and_limits():
	var real_model = Model.new()
	var transport = TimeoutTransport.new()
	transport.streamed_text = '{"ops":[' + JSON.stringify(ITEM) + ',' + JSON.stringify(TITLE) + ',{"op":"put","table":"props"'
	transport.reply_on_second = JSON.stringify({"ops":[FIX]})
	real_model._transport = transport
	real_model.clock = func(): return 1000
	real_model.advance_wait = func(_ms): pass
	root.add_child(real_model)
	real_model.text_delta.connect(func(_t): pass)
	var review = {}
	var res = await real_model.request("Build a leaf",Store.blank(),{},"general","",review)
	check(res.get("ops") == [ITEM,TITLE,FIX],"Local timeout with streamed text keeps finished edits and continues")
	check(transport.last_bounds == [0,-1],"Local Ollama inference has no 180s timeout or 2 MiB body cap")
	check(not transport.last_body.get("options",{}).has("num_predict"),"Local Ollama omits 4096 num_predict limit")
	check("timed out" in str(review.get("notes",[])),"Timeout is reported to the person")
	real_model.queue_free()

func revision_integrity_and_wording_slips():
	# revision-proposal-dropped-midway: partial general revision keeps original proposal in follow-up.
	var w = Store.blank()
	var req = {"text":"Plant","proposal":JSON.stringify({"ops":[ITEM]}),"note":"Rename to Moss and add a script"}
	bot.prompts.clear()
	bot.answers = [{"ops":[SECOND,BAD_SCRIPT]},{"ops":[]}]
	var rev = await Draft.extend("Plant",w,{},bot,"",req)
	check(rev.plan.ops == [SECOND] and bot.prompts.size() == 2,"Partial general revision runs follow-up")
	check('"name":"Leaf"' in bot.prompts[-1] and "Rename to Moss" in bot.prompts[-1],"Follow-up keeps original proposal and revision note")
	# stale-revision-proposal in Studio: Revise works from preview on screen even after Cancel/429.
	var path = "user://feedback-gaps-studio-%d.json"%Time.get_ticks_usec()
	var sw = Store.blank()
	sw.props["sign"] = {"name":"Sign","kind":"sign","zone":"main","pos":[0,0],"text":"Start"}
	check(not Store.export_world(sw,path),"Export Studio test world")
	var screen = Studio.new()
	var sbot = Bot.new()
	screen.model.free()
	screen.model = sbot
	screen.db = Store.new(path)
	root.add_child(screen)
	await process_frame
	screen._set_ai("gguf","demo.gguf")
	# Preview 1 (stops on 429 after keeping ITEM -> Revise must use ITEM, without stale stopped key).
	sbot.answers = [{"ops":[ITEM,BAD_SCRIPT]},ChatGPT.problem(429)]
	screen.input.text = "Add a leaf"
	await screen._submit()
	check(screen.pending and screen.pending.has("model_request") and not screen.pending.model_request.has("stopped"),"Preview after 429 has clean model_request")
	# Revise Preview 1 -> keeps SECOND, stops on 429 -> Preview 2 on screen has SECOND.
	sbot.prompts.clear()
	sbot.answers = [{"ops":[SECOND,BAD_SCRIPT]},ChatGPT.problem(429)]
	screen.revision.button.pressed.emit()
	screen.revision.text = "Use moss instead"
	screen.revision.text_submitted.emit(screen.revision.text)
	for _f in 20:
		await process_frame
		if not screen.busy: break
	check(screen.pending.world.items.has("moss") and not screen.pending.world.items.has("leaf"),"Preview 2 shows moss")
	# Revise Preview 2 -> must send Moss (on screen), NOT Leaf (older proposal).
	sbot.prompts.clear()
	sbot.answers = [{"ops":[SECOND.merged({"value":{"name":"Glow Moss"}},true)]}]
	screen.revision.button.pressed.emit()
	screen.revision.text = "Call it Glow Moss"
	screen.revision.text_submitted.emit(screen.revision.text)
	for _f in 20:
		await process_frame
		if not screen.busy: break
	check('"name":"Moss"' in sbot.prompts[0] and '"name":"Leaf"' not in sbot.prompts[0],"Studio Revise always sends the proposal on screen")
	# Wording slip 1: Component lab close button says "Back to review" when a draft is open.
	screen._components()
	check(screen.component_board.close_button.text == "Back to review","Component lab close button says Back to review with draft open · got: "+screen.component_board.close_button.text)
	screen.component_board.dismiss()
	screen._discard()
	screen._components()
	check(screen.component_board.close_button.text == "Back","Component lab close button says Back when saved")
	screen.component_board.dismiss()
	# Wording slip 2: Plan & test stopped by usage limit does not say "Playtest failed".
	sbot.answers = [{"text":"First"},ChatGPT.problem(429)]
	screen._input_mode = "plan"
	screen.input.text = "For Sign, ask writing to say First. For Sign, ask textures to use stone."
	await screen._submit()
	if screen.plan_board: screen.plan_board.dismiss()
	var review_text = screen.info.get_parsed_text()
	check("Playtest failed" not in review_text and "Usage limit" in review_text and "before playtesting" in review_text,"Stopped Plan does not say Playtest failed · "+review_text.left(240))
	screen._discard()
	# stale-revision-proposal in Focused editor.
	screen._request_focus()
	screen._accept()
	var desk = screen.focused
	desk._choose("sign")
	sbot.answers = [{"ops":[{"op":"patch","table":"props","id":"sign","value":{"text":"First"}},BAD_SCRIPT]},ChatGPT.problem(429)]
	desk.input.text = "Write First"
	await desk._submit()
	check(desk.session.pending.edits.sign.text == "First" and not desk.session.pending.model_request.has("stopped"),"Focused preview after 429 has clean model_request")
	sbot.prompts.clear()
	sbot.answers = [{"ops":[{"op":"patch","table":"props","id":"sign","value":{"text":"Second"}},BAD_SCRIPT]},ChatGPT.problem(429)]
	desk.revision.button.pressed.emit()
	desk.revision.text = "Change to Second"
	desk.revision.text_submitted.emit(desk.revision.text)
	for _f in 20:
		await process_frame
		if not desk.locked: break
	check(desk.session.pending.edits.sign.text == "Second","Focused preview updated to Second")
	sbot.prompts.clear()
	sbot.answers = [{"ops":[{"op":"patch","table":"props","id":"sign","value":{"text":"Third"}}]}]
	desk.revision.button.pressed.emit()
	desk.revision.text = "Change to Third"
	desk.revision.text_submitted.emit(desk.revision.text)
	for _f in 20:
		await process_frame
		if not desk.locked: break
	check('"text":"Second"' in sbot.prompts[0] and '"text":"First"' not in sbot.prompts[0],"Focused Revise sends the proposal on screen")
	screen.free()
	await process_frame
	preload("res://tests/recovery_cleanup.gd").remove(path)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
