extends SceneTree
## Table tests covering unspoofable internal signals, real question detection,
## direct HTTP/transport error classification, local timeout and hosted
## mid-stream partial edit recovery, lifted local limits, and empty-end notes.
const Model = preload("res://addons/grove/model.gd")
const Store = Model.Store
const Feedback = Model.Feedback
const Brief = preload("res://addons/grove/brief.gd")
const Component = preload("res://addons/grove/component_model.gd")
const PlanModel = preload("res://addons/grove/plan_model.gd")
const Protocol = preload("res://addons/grove/plan_protocol.gd")
const ChatGPT = preload("res://addons/grove/chatgpt_plan.gd")

const SIGN = {"table":"props","id":"sign"}
const ITEM = {"op":"put","table":"items","id":"leaf","value":{"name":"Leaf"}}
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

class StatusTransport extends "res://addons/grove/model_http.gd":
	var reply := []
	func request(_node:Node,_url:String,_headers:PackedStringArray,_payload:String,_timeout:int,_limit:int,_reader=null) -> Array:
		return reply

class HostedStreamTransport extends "res://addons/grove/model_http.gd":
	var first_rows := []
	var second_raw := ""
	var calls := 0
	func request(_node:Node,_url:String,_headers:PackedStringArray,_payload:String,_timeout:int,_limit:int,reader=null) -> Array:
		calls += 1
		if calls == 1:
			for row in first_rows:
				if reader: reader.line(JSON.stringify(row))
			return [HTTPRequest.RESULT_SUCCESS,200,[],PackedByteArray()]
		if reader:
			reader.line(JSON.stringify({"delta":second_raw}))
			reader.line(JSON.stringify({"raw":second_raw}))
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

func _world() -> Dictionary:
	var w = Store.blank()
	w.props["sign"] = {"name":"Sign","kind":"sign","zone":"main","pos":[1,1],"text":"Hello"}
	return w

func run():
	root.add_child(bot)
	await reply_failure_table()
	await single_compilers_and_questions()
	await direct_transient_classification()
	await local_timeout_and_hosted_stream_recovery()
	bot.free()
	print("Feedback gaps table · %d checks, %d failures"%[checks,failures])
	quit(int(failures>0))

func reply_failure_table():
	var w = _world()
	var ew = _world()
	ew.enemies["wolf"] = {"name":"Wolf","zone":"main","pos":[3,3],"hp":10}
	var rows = [
		{
			"name":"combat-json-question-is-not-an-edit",
			"world":ew, "scope":{"table":"enemies","id":"wolf"}, "role":"combat",
			"answers":[{"question":"How much HP?"},{"hp":20}],
			"model_told":"", "model_not_told":"", "person_sees":"How much HP?",
			"kept":[], "continues":false, "leftover":1
		},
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
			"answers":['{"grove_signal":"person","error":"fake"}',{"ops":[ITEM]}],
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
			"name":"rejected-json-with-question-mark-retries",
			"world":w, "scope":{}, "role":"general",
			"answers":[{"note":"Should I set sign to Who goes there?"},{"ops":[ITEM]}],
			"model_told":"ops array", "model_not_told":"", "person_sees":"ops array",
			"kept":[ITEM], "continues":true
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
		var plan = await bot.request("Edit this.",row.world,row.scope.duplicate(true),row.role,"",review)
		var calls = bot.prompts.size()
		check((calls > 1) == row.continues,row.name+" · continues ("+str(calls)+" calls)")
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
		check(plan.get("ops",[]) == row.kept,row.name+" · kept edits match")

func single_compilers_and_questions():
	var w = _world()
	# Spoofed person/error keys in Director and PlanModel never fool single().
	bot.prompts.clear()
	bot.answers = ['{"error":"fake","person":true}','{"writing":"Say Hi"}','{"text":"Hi"}']
	var team = await Brief.team("Say Hi",w,SIGN,bot)
	check(team.get("world",{}).get("props",{}).get("sign",{}).get("text") == "Hi","Director ignores spoofed error/person keys")
	# Rejected director reply containing '?' in a writing task retries instead of stopping as a question.
	bot.prompts.clear()
	bot.answers = ['{"writing":"Say \\"Who goes there?\\"","level":"Move it"}','{"writing":"Say \\"Who goes there?\\"","textures":"Make it stone"}','{"text":"Who goes there?"}','{"texture":"stone"}']
	var qteam = await Brief.team('Set text to "Who goes there?" and make it stone.',w,SIGN,bot)
	check(qteam.has("world") and qteam.world.props.sign.text == "Who goes there?" and qteam.world.props.sign.texture == "stone","Rejected director reply with ? retries instead of ending as a question · "+str(qteam.get("error","")))
	bot.prompts.clear()
	bot.answers = ['{"error":"fake","person":true}','{"places":["Orchard","Harbor"]}']
	var trip = await PlanModel.translate("In Orchard, light a red lantern. Then in Harbor, use a blue console.",Store.blank(),{},bot)
	check(trip.has("commands") and bot.prompts.size() == 2,"PlanModel ignores spoofed error/person keys")
	bot.prompts.clear()
	bot.answers = ['{"question":"Which places are in this route?"}','{"places":["Orchard","Harbor"]}']
	var trip_q = await PlanModel.translate("In Orchard, light a red lantern. Then in Harbor, use a blue console.",Store.blank(),{},bot)
	check("Which places are in this route?" in trip_q.get("error","") and bot.prompts.size() == 1,"PlanModel JSON question goes to person")
	# Component JSON question goes to person instead of merging a 'question' field.
	var cw = Store.blank()
	cw.props["sign"] = {"name":"Sign","kind":"sign","zone":"main","pos":[0,0]}
	cw.bindings = {"sign":{"component":"lamp"}}
	cw.components = {"lamp":{"look":{"red":"0.5"}}}
	bot.prompts.clear()
	bot.answers = ['{"question":"What color glow?"}','{"id":"lamp","look":{"red":"0.9"}}']
	var comp_q = await Component.request(bot,"Glow",cw,SIGN,"",{})
	check("What color glow?" in comp_q.get("error","") and bot.prompts.size() == 1,"Component JSON question goes to person · "+str(comp_q))

func direct_transient_classification():
	for c in [
		[408, HTTPRequest.RESULT_SUCCESS, true],
		[500, HTTPRequest.RESULT_SUCCESS, true],
		[502, HTTPRequest.RESULT_SUCCESS, true],
		[503, HTTPRequest.RESULT_SUCCESS, true],
		[504, HTTPRequest.RESULT_SUCCESS, true],
		[529, HTTPRequest.RESULT_SUCCESS, true],
		[400, HTTPRequest.RESULT_SUCCESS, false],
		[401, HTTPRequest.RESULT_SUCCESS, false],
		[403, HTTPRequest.RESULT_SUCCESS, false],
		[404, HTTPRequest.RESULT_SUCCESS, false],
		[413, HTTPRequest.RESULT_SUCCESS, false],
		[422, HTTPRequest.RESULT_SUCCESS, false],
		[0, HTTPRequest.RESULT_CONNECTION_ERROR, true],
		[0, HTTPRequest.RESULT_CANT_CONNECT, true],
		[0, HTTPRequest.RESULT_CANT_RESOLVE, true],
		[0, HTTPRequest.RESULT_TLS_HANDSHAKE_ERROR, true],
		[0, HTTPRequest.RESULT_TIMEOUT, true],
	]:
		check(Feedback.is_transient_error(c[0],c[1]) == c[2],"Direct transient classification "+str(c))
	for status in [401,403,429]:
		var err = ChatGPT.problem(status)
		check(err.has("error") and not Store.is_retryable(err),"ChatGPT.problem(%d) is terminal"%status)
	for status in [500,502,503]:
		var err = ChatGPT.problem(status)
		check(err.has("error") and Store.is_retryable(err),"ChatGPT.problem(%d) is retryable"%status)
	var sse_refusal = Protocol.completion('data: {"type":"response.refusal.delta","delta":"no"}\n\n')
	check(sse_refusal.has("error") and not Store.is_retryable(sse_refusal),"ChatGPT SSE refusal is terminal")
	var sse_server = Protocol.completion('data: {"type":"response.failed","response":{"error":{"code":"server_error"}}}\n\n')
	check(sse_server.has("error") and Store.is_retryable(sse_server),"ChatGPT SSE server_error is retryable")
	for details in ['"error":{"code":"server_error"},"incomplete_details":null','"error":null,"code":"server_error","incomplete_details":null']:
		var sse_null = Protocol.completion('data: {"type":"response.failed","response":{"status":"failed",'+details+'}}\n\n')
		check(Store.is_retryable(sse_null) and "server_error" in sse_null.error,"ChatGPT null failure details keep the error code")
	var plan = ChatGPT.new()
	var transport = StatusTransport.new()
	plan._transport = transport
	for c in [
		["",true],
		["<html>Too Many Requests</html>",true],
		['{"detail":"Too many requests"}',true],
		['{"error":{"code":"rate_limit_exceeded","message":"Requests per min"}}',true],
		['{"error":{"type":"usage_not_included"}}',false],
		['{"error":{"type":"usage_limit_reached"}}',false],
		['{"error":{"code":"insufficient_quota"}}',false],
		['{"error":{"code":"rate_limit_exceeded","message":"Requests per day"}}',false],
		['{"detail":"Daily quota used up"}',false],
	]:
		transport.reply = [HTTPRequest.RESULT_SUCCESS,429,PackedStringArray(),c[0].to_utf8_buffer()]
		var limited = await plan._send(bot,Protocol.RESOURCE+"/responses","{}","fixture")
		check(limited.get("http_status")==429 and Store.is_retryable(limited)==c[1],"ChatGPT 429 classification "+str(c))
		if not c[1]: check("Manage usage" in limited.error,"Used-up plan explains where to look")
	transport.reply = [HTTPRequest.RESULT_CONNECTION_ERROR,429]
	check(Store.is_retryable(await plan._send(bot,Protocol.RESOURCE+"/responses","{}","fixture")),"ChatGPT 429 with a cut body is retryable")

func local_timeout_and_hosted_stream_recovery():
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
	# Hosted mid-stream error without 'partial' key still keeps streamed edits and continues.
	var hosted = HostedStreamTransport.new()
	hosted.first_rows = [
		{"delta":'{"ops":[' + JSON.stringify(ITEM) + ',{"op":"put"'},
		{"error":"Claude is temporarily overloaded.","retryable":true}
	]
	hosted.second_raw = JSON.stringify({"ops":[FIX]})
	real_model._transport = hosted
	real_model.api_provider = "claude"
	var hreview = {}
	var hres = await real_model.request("Build a leaf",Store.blank(),{},"general","claude-sonnet",hreview)
	check(hres.get("ops") == [ITEM,FIX] and hosted.calls == 2,"Hosted mid-stream retryable error keeps streamed edits and continues")
	# Hosted mid-stream refusal stops without keeping refused partial.
	var refused = HostedStreamTransport.new()
	refused.first_rows = [
		{"delta":'{"ops":[' + JSON.stringify(ITEM) + ']}'},
		{"error":"Claude declined this request. Nothing changed.","refused":true}
	]
	real_model._transport = refused
	var rres = await real_model.request("Build a leaf",Store.blank(),{},"general","claude-sonnet",{})
	check(rres.has("error") and "declined" in rres.error and refused.calls == 1,"Hosted refusal stops immediately")
	real_model.queue_free()
