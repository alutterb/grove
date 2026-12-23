extends SceneTree
## Prove the growing retry wait, countdown messages, reset on usable replies,
## no round cap, and immediate Cancel during a wait using a fake clock.
const Model = preload("res://addons/grove/model.gd")
const Store = Model.Store
const Draft = preload("res://addons/grove/game_draft.gd")
const Brief = preload("res://addons/grove/brief.gd")
const Component = preload("res://addons/grove/component_model.gd")
const ITEM = {"op":"put","table":"items","id":"leaf","value":{"name":"Leaf"}}
const SECOND = {"op":"put","table":"items","id":"moss","value":{"name":"Moss"}}
const SIGN = {"table":"props","id":"sign"}

class FakeClockBot extends Model:
	var answers = []
	var prompts = []
	var now_ms := 1000
	var waits = []
	var ticks = []
	var cancel_after_ticks := 0
	var _wait_ms := 0

	func _init():
		clock = func(): return now_ms
		advance_wait = _step

	func reset_clock():
		now_ms = 1000
		waits.clear()
		ticks.clear()
		prompts.clear()
		cancel_after_ticks = 0
		_wait_ms = 0

	func _step(left_ms:int):
		var step = mini(1000, left_ms)
		_wait_ms += step
		now_ms += step
		ticks.append(step)
		if cancel_after_ticks > 0 and ticks.size() >= cancel_after_ticks:
			cancel_request()
			waits.append(_wait_ms)
			_wait_ms = 0
			return
		if left_ms <= step:
			waits.append(_wait_ms)
			_wait_ms = 0

	func _ask(_cfg:Dictionary,_id:String,query:String) -> Dictionary:
		prompts.append(query)
		if not answers: return {"error":"Unexpected request"}
		var answer = answers.pop_front()
		if answer is Dictionary and answer.has("error"): return answer
		return {"raw":answer if answer is String else JSON.stringify(answer)}

var bot = FakeClockBot.new()
var notices = []
var checks = 0
var failures = 0

func check(ok:bool,label:String):
	checks += 1
	if not ok:
		failures += 1
		printerr("FAILED: ",label)

func _init(): run.call_deferred()

func run():
	root.add_child(bot)
	bot.waiting.connect(func(msg,secs): notices.append([msg,secs]))
	await repeated_empty_replies()
	await usable_reply_resets_wait()
	await temporary_provider_trouble()
	await cancel_during_wait()
	await cancel_during_worker_wait()
	await single_mode_and_no_cap()
	bot.free()
	print("Feedback backoff · %d checks, %d failures"%[checks,failures])
	quit(int(failures>0))

func repeated_empty_replies():
	bot.reset_clock()
	notices.clear()
	# 9 unusable replies in a row -> waits [2, 4, 8, 16, 32, 60, 60, 60] seconds (1st retries immediately).
	bot.answers = ["","","","","","","","","",{"ops":[ITEM]}]
	var res = await Draft.extend("A forest",Store.blank(),{},bot,"",{})
	check(res.get("plan",{}).get("ops")==[ITEM],"Succeed after 9 repeated empty replies")
	check(bot.waits == [2000,4000,8000,16000,32000,60000,60000,60000],"Growing wait capped at 60s · "+str(bot.waits))
	check(notices.any(func(n): return "2 replies in a row" in n[0] and "Next try in 2 s." in n[0]),"Show reason and initial countdown")
	check(notices.any(func(n): return "Next try in 1 s." in n[0]),"Countdown ticks down per second")
	check(notices.any(func(n): return "Next try in 60 s." in n[0]),"Cap countdown at 60 s")
	check(notices.back() == ["",0],"Clear wait notice after recovery")

func usable_reply_resets_wait():
	bot.reset_clock()
	notices.clear()
	# 4 unusable -> waits 2s, 4s, 8s; then usable reply with next resets streak; then 3 unusable -> waits 2s, 4s.
	bot.answers = ["","","","",{"ops":[ITEM],"next":"Add moss"},"","","",{"ops":[SECOND]}]
	var res = await Draft.extend("Plant",Store.blank(),{},bot,"",{})
	check(res.get("plan",{}).get("ops")==[ITEM,SECOND],"Keep both usable replies")
	check(bot.waits == [2000,4000,8000,2000,4000],"Usable reply resets the growing wait · "+str(bot.waits))
	# Repeated {"ops":[],"next":"..."} with no edits also backs off.
	bot.reset_clock()
	bot.answers = [{"ops":[],"next":"More"},{"ops":[],"next":"More"},{"ops":[],"next":"More"},{"ops":[ITEM]}]
	res = await Draft.extend("Plant",Store.blank(),{},bot,"",{})
	check(res.get("plan",{}).get("ops")==[ITEM] and bot.waits == [2000,4000],"Empty ops with next also backs off · "+str(bot.waits))

func temporary_provider_trouble():
	bot.reset_clock()
	notices.clear()
	var err503 = Store.retry_issue("OpenAI is temporarily unavailable. (HTTP 503)",{"http_status":503})
	var err429 = Store.retry_issue("ChatGPT rate limit reached. Retrying... (HTTP 429)",{"http_status":429})
	var errConn = Store.retry_issue("Service temporarily overloaded")
	bot.answers = [err429,err503,errConn,err503,err503,err503,err503,{"ops":[ITEM]}]
	var res = await Draft.extend("Plant",Store.blank(),{},bot,"",{})
	check(res.get("plan",{}).get("ops")==[ITEM],"Recover after 7 consecutive temporary provider errors")
	check(bot.waits == [2000,4000,8000,16000,32000,60000,60000],"Temporary errors back off from first failure up to 60s · "+str(bot.waits))
	check(bot.prompts.size() == 8 and "503" not in bot.prompts[-1] and "429" not in bot.prompts[-1],"Do not inject provider transport errors as model edit mistakes")
	check(notices.any(func(n): return "HTTP 429" in n[0] and "Next try in 2 s." in n[0]),"Show 429 rate-limit wait to person")
	check(notices.any(func(n): return "HTTP 503" in n[0] and "Next try in 4 s." in n[0]),"Show 503 wait to person")
	check(notices.any(func(n): return "Service temporarily overloaded. Next try in 8 s." in n[0]),"Punctuate wait reason before countdown")

func cancel_during_wait():
	# Cancel mid-wait with no kept edits stops immediately after 1 tick of a 60s wait.
	bot.reset_clock()
	notices.clear()
	var err503 = Store.retry_issue("OpenAI is temporarily unavailable. (HTTP 503)",{"http_status":503})
	bot.answers = [err503,err503,err503,err503,err503,err503,{"ops":[ITEM]}]
	# 2+4+8+16+32 = 62 ticks for first 5 waits, then cancel on tick 64 (2s into the 60s wait).
	bot.cancel_after_ticks = 64
	var res = await bot.request("Plant",Store.blank(),{})
	check("Cancelled." in res.get("error","") and bot.answers.size() == 1,"Cancel stops during wait before next request")
	check(bot.waits == [2000,4000,8000,16000,32000,2000],"Cancel exits 60s wait immediately · "+str(bot.waits))
	check(notices.back() == ["",0],"Clear wait notice on cancel")
	# Cancel during a wait after keeping earlier edits keeps those edits.
	bot.reset_clock()
	bot.answers = [{"ops":[ITEM,{"op":"put","table":"scripts","id":"bad","value":{"source":"OS.execute()"}}]},err503,{"ops":[SECOND]}]
	bot.cancel_after_ticks = 1
	var kept = await bot.request("Plant",Store.blank(),{})
	check(kept.get("ops") == [ITEM] and bot.answers.size() == 1,"Cancel during wait keeps finished edits")

func _two_props() -> Dictionary:
	var w = Store.blank()
	w.props["sign"] = {"name":"Sign","kind":"sign","zone":"main","pos":[1,1]}
	w.props["birch"] = {"name":"Birch","kind":"box","zone":"main","pos":[4,1]}
	return w

func cancel_during_worker_wait():
	# Team: Cancel during a second specialist's retry wait keeps the finished first task.
	var err503 = Store.retry_issue("OpenAI is temporarily unavailable. (HTTP 503)",{"http_status":503})
	bot.reset_clock()
	bot.answers = [{"texture":"rust"},err503,{"texture":"stone"}]
	bot.cancel_after_ticks = 1
	var team = await Brief.team("@textures props.birch: Make it rust.\n@textures props.sign: Make it stone.",_two_props(),{},bot)
	check(team.has("world") and team.world.props.birch.get("texture") == "rust","Cancel in a Team specialist wait keeps the finished task · "+str(team.get("error","")))
	check(team.get("repairs",[]).count("Cancelled.") == 1 and bot.answers.size() == 1,"Team reports specialist cancel once and asks nothing more · "+str(team.get("repairs",[])))
	# Team: Cancel during the director's retry wait keeps the finished first task.
	var good = {"role":"gameplay","target":"new","request":"Create a leaf."}
	var bad1 = {"role":"textures","target":"props.missing1","request":"Make it stone."}
	var bad2 = {"role":"textures","target":"props.missing2","request":"Make it stone."}
	bot.reset_clock()
	bot.answers = [{"tasks":[good,bad1]},{"ops":[ITEM]},{"tasks":[bad2]},{"tasks":[good]}]
	bot.cancel_after_ticks = 1
	var dteam = await Brief.team("Create a leaf and make Sign stone.",_two_props(),{},bot)
	check(dteam.has("world") and dteam.world.items.has("leaf"),"Cancel in a Director wait keeps the finished task · "+str(dteam.get("error","")))
	check(dteam.get("repairs",[]).count("Cancelled.") == 1 and bot.answers.size() == 1,"Team reports director cancel once and asks nothing more · "+str(dteam.get("repairs",[])))

func single_mode_and_no_cap():
	# Single-reply compiler (Component) also backs off on repeated bad replies and has no round cap (15 rounds).
	bot.reset_clock()
	var w = Store.blank()
	w.props.sign = {"name":"Sign","kind":"sign","zone":"main","pos":[0,0]}
	var bad_replies = []
	for i in 14: bad_replies.append('{"id":"lamp","look":{"red":"unknown_%d"}}'%i)
	bad_replies.append('{"id":"lamp","look":{"red":"0.5"}}')
	bot.answers = bad_replies
	var review = {}
	var res = await Component.request(bot,"Red glow",w,SIGN,"",review)
	check(res.has("ops") and bot.prompts.size() == 15 and bot.waits.size() == 13,"No cap on correction rounds (15 rounds) with 13 waits · "+str(bot.waits.size()))
	check(bot.waits.slice(0,6) == [2000,4000,8000,16000,32000,60000] and bot.waits[-1] == 60000,"Single mode waits grow to 60s and stay capped")
