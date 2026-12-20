extends SceneTree
const Fuzz=preload("res://tools/fuzz.gd")
const Store=preload("res://addons/grove/workspace.gd")
var checks=0
var failures=0
var sessions=0
var steps=0
var kinds={}
var seen_regions=0

func check(ok:bool,reason:String):
	checks+=1
	if not ok:
		failures+=1
		push_error(reason)

func exercise(name:String)->Dictionary:
	var source=Fuzz.load_world("res://examples/"+name)
	check(not source.has("error"),str(source.get("error","")))
	if not source.has("world"):return {}
	var before=source.world.duplicate(true)
	var request="Fuzz 12 sessions of 64 steps with seed 101"
	var result=Fuzz.run(source.world,request)
	check(before==source.world,"Source untouched")
	check(not result.has("error") and result.issue=="" and result.replayed==12,"Immediate deterministic replay "+name)
	if result.has("error"):return {}
	var report=JSON.parse_string(JSON.stringify(result,"",false,true))
	var replay=Fuzz.replay(report)
	check(not replay.has("error") and replay.issue=="" and replay.steps==result.steps and replay.replayed==12,"Replay serialized fixture "+name)
	sessions+=result.sessions.size()
	steps+=result.steps
	seen_regions+=result.regions.size()
	kinds.merge(result.counts)
	print("  ",name," · ",result.steps," actions · ",result.regions," · ",result.counts)
	return result

func _init():
	for text in ["Fuzz -2 sessions of 10 steps with seed 1","Fuzz 257 sessions of 1 step with seed 0","Fuzz 256 sessions of 512 steps with seed 10","Fuzz 1 session of 0 steps with seed 1"]:
		check(Fuzz.parse(text).has("error"),"Reject "+text)
	check(not Fuzz.parse("Fuzz 1 session of 1 step with seed 0.").has("error"),"Singular request")
	check(Fuzz.replay({}).has("error"),"Reject malformed replay")
	var report=exercise("last_relay.json")
	check(report.regions.size()==2,"Crossed a portal")
	var again=Fuzz.run(report.world,"Fuzz 1 session of 64 steps with seed 101")
	check(again.sessions[0]==report.sessions[0],"Seed reproduces the trace")
	var tampered=again.duplicate(true)
	tampered.sessions[0].digest="forged"
	check(Fuzz.replay(tampered).has("error"),"Reject wrong final state")
	tampered.sessions[0].actions[0]=["talk","unknown"]
	check(Fuzz.replay(tampered).get("error","").begins_with("Unavailable"),"Reject invalid target")
	tampered.sessions[0].actions[0]=["choose",0.5]
	check(Fuzz.replay(tampered).get("error","").begins_with("Invalid index"),"Reject fractional choice index")
	tampered.sessions[0].actions[0]=["wait",100000]
	check(Fuzz.replay(tampered).has("error"),"Reject excessive wait")
	tampered.sessions[0].actions.resize(513)
	check(Fuzz.replay(tampered).has("error"),"Reject oversized trace")
	check(exercise("glass_choir.brief.txt").regions.size()==3,"Entire puzzle chain")
	check(exercise("relay_arena.brief.txt").counts.build==12,"Each arena session selects one build")
	check(exercise("tidewatch.brief.txt").counts.wait>0,"Advance moving actors")
	check(exercise("crosswinds.brief.txt").counts.wait>0,"Advance clocks and faction standing")
	check(kinds.has_all(["talk","choose","leave","build","wait","use","item","hit"]),"All action classes")
	var w=Store.blank()
	w.actors["host"]={"name":"Host","zone":"main","pos":[1,2],"dialogue":"pay"}
	w.items["coin"]={"name":"Coin","kind":"key"}
	w.dialogue["pay"]={"text":"Pay now?","choices":[{"label":"Pay","effects":{"items":{"coin":-1}}}]}
	var rejected=Fuzz.run(w,"Fuzz 3 sessions of 16 steps with seed 7")
	check(rejected.rejections>0 and not rejected.issue and not rejected.counts.has("choose"),"Unpayable cost changes no state and stays out of the legal trace")
	var game=Fuzz.Session.new(w)
	var state=game.state.data.duplicate(true)
	game.state.data.hp=120
	check(game._invariant(state)=="State violates runtime save validation.","Reject corrupt save state")
	print("fuzz · %d sessions, %d accepted steps, %d regions across 5 games · %d checks, %d failures"%[sessions,steps,seen_regions,checks,failures])
	quit(1 if failures else 0)
