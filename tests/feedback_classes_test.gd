extends SceneTree
## Table tests over every member of the three rule classes touched by the
## feedback-gaps fixes: design-lock (non-stopping person note), person-only
## stop issues, and transient-vs-terminal provider errors.
const Model = preload("res://addons/grove/model.gd")
const Store = Model.Store
const Feedback = Model.Feedback
const Brief = preload("res://addons/grove/brief.gd")
const Campaign = preload("res://addons/grove/campaign.gd")
const Component = preload("res://addons/grove/component_model.gd")
const FocusPlan = preload("res://addons/grove/focus_plan.gd")
const FocusEnglish = preload("res://addons/grove/focus_english.gd")
const PlanModel = preload("res://addons/grove/plan_model.gd")
const English = preload("res://addons/grove/english.gd")
const Atelier = preload("res://runtime/atelier.gd")
const AssemblyModel = preload("res://addons/grove/assembly_model.gd")
const Protocol = preload("res://addons/grove/plan_protocol.gd")
const ChatGPT = preload("res://addons/grove/chatgpt_plan.gd")

const SIGN = {"table":"props","id":"sign"}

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
	return w

func _collection_world() -> Dictionary:
	var built = Store.apply(Store.blank(),English.plan(
		"Create a design named Orbit sized (2, 2, 2) at (-6, 0)\nAdd a trim box named Stand to Orbit at (0, 0, 0) sized (1, 0.2, 1)\nCreate 2 copies of Orbit named Moons at (0, 4)\nLock the designs of the Moons collection",
		Store.blank()))
	return built.world

func run():
	root.add_child(bot)
	await design_lock_class_table()
	await person_only_class_table()
	await transient_error_class_table()
	bot.free()
	print("Feedback classes · %d checks, %d failures"%[checks,failures])
	quit(int(failures>0))

# Every member of the design-lock class marks a non-stopping person issue and never loops.
func design_lock_class_table():
	var single_w = _locked_world()
	var coll_w = _collection_world()
	var members = [
		["workspace.apply_edit", func(): return Store.apply_edit(single_w.duplicate(true),{"op":"patch","table":"props","id":"sign","value":{"mesh":{}}},1)],
		["focus_plan._preview", func(): return FocusPlan._preview({"world":single_w,"focus":SIGN,"revision":"r"},{"ops":[{"op":"patch","table":"props","id":"sign","value":{"mesh":{}}}]})],
		["atelier_english.single", func(): return English.plan("Set the asset seed of Sign to 19",single_w)],
		["atelier_english.collection", func(): return English.plan("Give the Moons collection the ember palette",coll_w)],
		["coating_english.single", func(): return English.plan("Apply steel material to Sign",single_w)],
		["coating_english.collection", func(): return English.plan("Apply steel material to the Moons collection",coll_w)],
		["assembly_english.single", func(): return English.plan("Move part Stand of Moons 1 to (0, 1, 0)",coll_w)],
		["assembly_english.collection", func(): return English.plan("Move part Stand of the Moons collection to (0, 1, 0)",coll_w)],
		["assembly_model.plan", func(): return AssemblyModel.plan({"parts":AssemblyModel.EXAMPLE},single_w,{"table":"props","id":"sign","record":single_w.props.sign})],
	]
	for entry in members:
		var res:Dictionary = entry[1].call()
		check(res.has("error") and Store.is_person(res) and not Store.person_stops(res),"Design-lock class member "+entry[0]+" · "+str(res))
	# Locked collection commands beside a bad command drop the lock to the person and only retry the bad command.
	for cmd in [
		"Give the Moons collection the ember palette.",
		"Apply steel material to the Moons collection.",
		"Move part Stand of the Moons collection to (0, 1, 0)."
	]:
		bot.prompts.clear()
		bot.answers = [{"commands":[cmd,"Paint it with Where."]},{"commands":[]}]
		var review = {}
		await bot.request("@structures Update.",coll_w,{},"auto","",review)
		var feedback_tail = bot.prompts[-1].split("Correct these problems")[-1] if bot.prompts.size() > 1 and "Correct these problems" in bot.prompts[-1] else ""
		check(bot.prompts.size() == 2 and "Where" in feedback_tail and "Unlock" not in feedback_tail and "locked" not in feedback_tail.to_lower(),"Locked collection not sent to model · "+cmd)
		check("Unlock" in "\n".join(review.get("notes",[])) or "locked" in "\n".join(review.get("notes",[])).to_lower(),"Locked collection shown to person · "+cmd)

# Every member of the person-only stop class stops immediately without looping.
func person_only_class_table():
	var w = _locked_world()
	# Focus English view controls that only the person can solve.
	for bad_view in [
		["empty-unrelated", "Do a dance", "{}"],
		["wrong-unit", "Preview within 7 feet", '{"radius":7}'],
		["two-numbers", "Keep 4 editor pages and 16 objects", '{"cache":4}'],
		["zero-numbers", "Cache more editor pages", '{"cache":4}'],
		["decimal-number", "Cache 4.5 editor pages", '{"cache":4}'],
		["out-of-range", "Cache 999 editor pages", '{"cache":999}'],
		["json-question", "Cache pages", '{"question":"How many pages?"}'],
	]:
		bot.prompts.clear()
		bot.answers = [bad_view[2],'{"cache":4}']
		var res = await FocusEnglish.translate(bot,bad_view[1],"")
		check(res.has("error") and bot.prompts.size() == 1,"Person-only view control stops in 1 call · "+bad_view[0]+" · "+str(res))
		if bad_view[0] == "json-question":
			check("How many pages?" in res.error,"View JSON question shown to person · "+str(res))
	# Model-fixable view error (person gave one whole number 4, model returned 32) STILL retries.
	bot.prompts.clear()
	bot.answers = ['{"cache":32}','{"cache":4}']
	var fixed_view = await FocusEnglish.translate(bot,"I want 4 editor pages.","")
	check(fixed_view == {"ops":[{"kind":"cache","value":4}]} and bot.prompts.size() == 2,"Model wrong number still retries")
	# Campaign prerequisites and question commands stop as person issues.
	var cw_sim = Store.blank()
	cw_sim.factions["tide"] = {"name":"Tide","links":{},"drift":0}
	cw_sim.factions["sun"] = {"name":"Sun","links":{},"drift":0}
	var prereq_dip = Campaign.compile({"command":"Propagate reputation up to 2 hops"},cw_sim,{},"diplomacy")
	check(Store.is_person(prereq_dip) and Store.person_stops(prereq_dip),"Diplomacy prerequisite is stopping person issue")
	cw_sim.actors["ada"] = {"name":"Ada","role":"guide","zone":"main","pos":[0,0]}
	var prereq_res = Campaign.compile({"command":"Set Ada's witness radius to 6 meters"},cw_sim,{"table":"actors","id":"ada"},"residents")
	check(Store.is_person(prereq_res) and Store.person_stops(prereq_res),"Residents prerequisite is stopping person issue")
	var cmd_q = Campaign.model_commands(["Which zone?"],cw_sim,{})
	check(cmd_q.has("error") and not Store.is_person(cmd_q),"A question among commands goes back to the model")
	# Component unchanged, diagnostics preserved on empty failure, and JSON question.
	var cw = Store.blank()
	cw.props["sign"] = {"name":"Sign","kind":"sign","zone":"main","pos":[0,0]}
	cw.bindings = {"sign":{"component":"lamp"}}
	cw.components = {"lamp":{"look":{"red":"0.5"}}}
	bot.prompts.clear()
	bot.answers = ['{"id":"lamp","look":{"red":"0.5"}}','{"id":"lamp","look":{"red":"0.9"}}']
	var comp_same = await Component.request(bot,"Keep red",cw,SIGN,"",{})
	check(comp_same.has("error") and bot.prompts.size() == 1,"Unchanged component stops at person")
	bot.prompts.clear()
	bot.answers = ['{"id":"lamp","look":{"red":"bad_var"}}',ChatGPT.problem(401)]
	var comp_diag = await Component.request(bot,"Glow",cw,SIGN,"",{})
	check("bad_var" in comp_diag.get("error","") and "401" in comp_diag.get("error",""),"Component keeps earlier diagnostics on empty failure")
	bot.prompts.clear()
	bot.answers = ['{"question":"What color glow?"}','{"id":"lamp","look":{"red":"0.9"}}']
	var comp_q = await Component.request(bot,"Glow",cw,SIGN,"",{})
	check("What color glow?" in comp_q.get("error","") and bot.prompts.size() == 1,"Component JSON question goes to person · "+str(comp_q))
	# Spoofed person/error keys and JSON questions in Director and PlanModel.
	bot.prompts.clear()
	bot.answers = ['{"error":"fake","person":true}','{"writing":"Say Hi"}','{"text":"Hi"}']
	var team = await Brief.team("Say Hi",w,SIGN,bot)
	check(team.get("world",{}).get("props",{}).get("sign",{}).get("text") == "Hi","Director ignores spoofed error/person keys")
	bot.prompts.clear()
	bot.answers = ['{"question":"Which prop should I edit?"}','{"writing":"Say Hi"}']
	var dir_q = await Brief.team("Say Hi",w,SIGN,bot)
	check("Which prop should I edit?" in dir_q.get("error","") and bot.prompts.size() == 1,"Director JSON question goes to person")
	bot.prompts.clear()
	bot.answers = ['{"error":"fake","person":true}','{"places":["Orchard","Harbor"]}']
	var trip = await PlanModel.translate("In Orchard, light a red lantern. Then in Harbor, use a blue console.",Store.blank(),{},bot)
	check(trip.has("commands") and bot.prompts.size() == 2,"PlanModel ignores spoofed error/person keys")
	bot.prompts.clear()
	bot.answers = ['{"question":"Which places are in this route?"}','{"places":["Orchard","Harbor"]}']
	var trip_q = await PlanModel.translate("In Orchard, light a red lantern. Then in Harbor, use a blue console.",Store.blank(),{},bot)
	check("Which places are in this route?" in trip_q.get("error","") and bot.prompts.size() == 1,"PlanModel JSON question goes to person")

# Every member of the transient-vs-terminal error class.
func transient_error_class_table():
	var cases = [
		[429, "rate_limit_exceeded", "", HTTPRequest.RESULT_SUCCESS, true],
		[429, "too_many_requests", "", HTTPRequest.RESULT_SUCCESS, true],
		[429, "", "Usage limit reached.", HTTPRequest.RESULT_SUCCESS, false],
		[429, "insufficient_quota", "", HTTPRequest.RESULT_SUCCESS, false],
		[429, "usage_limit_reached", "", HTTPRequest.RESULT_SUCCESS, false],
		[429, "", "GenerateRequestsPerDay exceeded", HTTPRequest.RESULT_SUCCESS, false],
		[429, "", "You exceeded your current quota, please check your plan and billing details. Quota exceeded for metric: generate_content_free_tier_requests, limit: 5. Please retry in 28.6s.", HTTPRequest.RESULT_SUCCESS, true],
		[429, "", "You exceeded your current quota, please check your plan and billing details. Quota exceeded for metric: generate_content_free_tier_requests, limit: 0", HTTPRequest.RESULT_SUCCESS, false],
		[429, "", "", HTTPRequest.RESULT_SUCCESS, true],
		[408, "", "Request timeout", HTTPRequest.RESULT_SUCCESS, true],
		[500, "", "Internal error", HTTPRequest.RESULT_SUCCESS, true],
		[502, "", "Bad gateway", HTTPRequest.RESULT_SUCCESS, true],
		[503, "", "Service unavailable", HTTPRequest.RESULT_SUCCESS, true],
		[504, "", "Gateway timeout", HTTPRequest.RESULT_SUCCESS, true],
		[529, "", "Overloaded", HTTPRequest.RESULT_SUCCESS, true],
		[400, "", "Bad request", HTTPRequest.RESULT_SUCCESS, false],
		[401, "", "Unauthorized", HTTPRequest.RESULT_SUCCESS, false],
		[403, "", "Forbidden", HTTPRequest.RESULT_SUCCESS, false],
		[404, "", "Not found", HTTPRequest.RESULT_SUCCESS, false],
		[413, "", "Payload too large", HTTPRequest.RESULT_SUCCESS, false],
		[422, "", "Context exceeded", HTTPRequest.RESULT_SUCCESS, false],
		[0, "", "Connection dropped", HTTPRequest.RESULT_CONNECTION_ERROR, true],
		[0, "", "Cannot connect", HTTPRequest.RESULT_CANT_CONNECT, true],
		[0, "", "Cannot resolve", HTTPRequest.RESULT_CANT_RESOLVE, true],
		[0, "", "TLS error", HTTPRequest.RESULT_TLS_HANDSHAKE_ERROR, true],
		[0, "", "Timeout", HTTPRequest.RESULT_TIMEOUT, true],
		[0, "server_error", "ChatGPT stopped the reply.", HTTPRequest.RESULT_SUCCESS, true],
		[0, "refusal", "ChatGPT declined the request.", HTTPRequest.RESULT_SUCCESS, false],
	]
	for c in cases:
		check(Feedback.is_transient_error(c[0],c[1],c[2],c[3]) == c[4],"Error classification "+str(c))
	for status in [401,403,429]:
		var err = ChatGPT.problem(status)
		check(err.has("error") and not Store.is_retryable(err),"ChatGPT.problem(%d) is terminal"%status)
	for status in [500,502,503]:
		var err = ChatGPT.problem(status)
		check(err.has("error") and Store.is_retryable(err),"ChatGPT.problem(%d) is retryable"%status)
	var sse_refusal = Protocol.completion('data: {"type":"response.refusal.delta","delta":"no"}\n\n')
	check(sse_refusal.has("error") and not Store.is_retryable(sse_refusal),"ChatGPT SSE refusal is terminal")
	var text_row = 'data: {"type":"response.output_text.delta","delta":"{}"}\n\n'
	var sse_unknown = Protocol.completion(text_row+'data: {"type":"response.failed","response":{"error":{"code":"unknown_failure"}}}\n\n')
	check(sse_unknown.get("partial") == "{}","ChatGPT keeps streamed text after an unrecognized failure")
	var sse_late_refusal = Protocol.completion(text_row+'data: {"type":"response.refusal.delta","delta":"no"}\n\n')
	check(sse_late_refusal.has("error") and not sse_late_refusal.has("partial"),"ChatGPT refusal discards streamed text")
	var sse_server = Protocol.completion('data: {"type":"response.failed","response":{"error":{"code":"server_error"}}}\n\n')
	check(sse_server.has("error") and Store.is_retryable(sse_server),"ChatGPT SSE server_error is retryable")
