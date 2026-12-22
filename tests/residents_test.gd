extends SceneTree
const English = preload("res://addons/grove/english.gd")
const Store = preload("res://addons/grove/workspace.gd")
const Graph = preload("res://addons/grove/graph.gd")
const Residents = preload("res://runtime/residents.gd")
const State = preload("res://runtime/state.gd")
const Simulation = preload("res://runtime/simulation.gd")
const AWAY = Vector2(30,30)
const HERE = {"pia":true}

# A noncombat performance space. These are also the instructions in the guide.
const EXAMPLE = """Disable combat, inventory, journal and progression
Set clock to 08:00
Set clock rate to 10 minutes per second
Update offscreen actors every 2 seconds
Add a zone named Loft
Start in Main at (0, 7)
Add a portal named Lift at (8, 6) to Loft at (0, 4)
Add a portal named Stairs in Loft at (0, 7) to Main at (8, 4)
Add a console named Bell at (0, 3)
Add a console named Cancel at (0, -2)
Add an actor named Pia at (3, 0)
Set Pia's speed to 2 meters per second
At 08:00 send Pia to Main at (3, 0) to open the studio
At 09:00 send Pia to Main at (-4, 0) to rehearse
At 18:00 send Pia to Main at (4, 0) to rest
Set Pia's witness radius to 6 meters
When Pia sees me use Bell remember alarm and add 4 trust
When Pia sees me use Cancel remember cancellation and lose 5 trust
When Pia remembers alarm set warned true
When Pia trusts me at least 3 set friend true
Give Pia a goal named Watch with priority 80 when remembering alarm for 60 minutes in Main at (3, -2) to watch the signal
Give Pia a goal named Help with priority 20 when trust is at least 3 in Main at (0, 1) to help
Add dialogue welcome for Pia: "What should we do next?"
Add choice "Work together." to welcome if friend is true and warned is true then set partners true
Add choice "Later." to welcome"""

var checks = 0
var failures = 0
var slot = "user://residents_%d.json"%OS.get_process_id()
var state = State.new()
var sim = Simulation.new()

func check(ok:bool, reason:String):
	checks += 1
	if not ok:
		failures += 1
		printerr("FAILED ",reason)

func compile_text(w:Dictionary, text:String) -> Dictionary:
	var initial = w.duplicate(true)
	var result = Store.apply(w,English.plan(text,w))
	check(initial==w,"preview does not mutate the supplied world")
	check(not result.has("error"),result.get("error",""))
	return result.get("world",{})

func _initialize():
	var w = compile_text(Store.blank(),EXAMPLE)
	if w:
		_authoring(w)
		state.reset(w)
		if state.data.has("memories"):
			_day(w)
			_range(w)
			_saves(w)
			_precedence(w)
			_motion(w)
		else: check(false,"no resident state")
	for suffix in ["",".bak",".tmp"]:
		if FileAccess.file_exists(slot+suffix): DirAccess.remove_absolute(slot+suffix)
	print("Residents: %d checks, %d failures"%[checks,failures])
	quit(1 if failures else 0)

func _authoring(w:Dictionary):
	check(w.actors.pia.mind.goals.watch.minutes==60 and w.actors.pia.mind.goals.watch.pos==[3.0,-2.0],"parse timed goal")
	check(w.actors.pia.mind.goals.help.minimum==3 and w.actors.pia.mind.bond.flag=="friend","trust gate")
	check(w.actors.pia.mind.witnesses.cancellation.change==-5,"negative trust")
	check(Residents.interactions(w).size()==2 and Residents.targets(w,"bell"),"witness-only prop interactions")
	check("actors.pia.mind.witnesses.alarm.target" in Graph.references(w,"props","bell"),"graph tracks event target")
	check("actors.pia.mind.goals.watch.zone" in Graph.references(w,"zones","main"),"graph tracks goal destination")
	for bad in ["Set Pia's witness radius to -2 meters", "Set Pia's trust to 3.4", "Remove Pia's memory alarm", "When Pia sees me collect Bell remember noise", "When Pia sees me use Missing remember noise", "Give Pia a goal named Go with priority 1 when remembering lost in Main at (0, 0) to leave", "Give Pia a goal named Go with priority 1 when remembering alarm for 0 minutes in Main at (0, 0) to leave", "Give Pia a goal named Go with priority 20 when trust is at most 500 in Main at (0, 0) to leave", "Give Pia a goal named Go with priority 0 when flag open is true in Main at (0, 0) to leave"]:
		check(English.plan(bad,w).has("ops"),"Keep "+bad)
	var revised = compile_text(w,"Remove Pia's goal Watch\nRemove Pia's memory alarm")
	check(revised and not revised.actors.pia.mind.witnesses.has("alarm"),"remove rule after dependent goal")
	var private_mind = compile_text(w,"Clear Pia's memory flag for alarm")
	check(private_mind and not private_mind.actors.pia.mind.witnesses.alarm.has("flag"),"unpublish memory")
	var unbound = compile_text(w,"Clear Pia's mind")
	check(unbound and not unbound.actors.pia.has("mind"),"remove all resident settings")
	var minimal = compile_text(Store.blank(),"Add an actor named Kai at (2, 2)\nSet Kai's starting trust to 5\nWhen Kai trusts me at least 4 set ready true")
	if minimal:
		state.reset(minimal)
		check(minimal.has("simulation") and state.data.flags.get("ready",false),"automatically enable simulation and publish starting trust")
	var mixed = compile_text(w,"When Pia remembers alarm set Pia_Warned true\nWhen Pia trusts me at least 0 set Pia_Ally true\nGive Pia a goal named Rally with priority 90 when Pia_Ally is true in Main at (2, 2) to rally\nWhen Pia_Ally is true send Pia to Main at (3, 1) to wait")
	if mixed:
		var pia = mixed.actors.pia
		check(pia.mind.witnesses.alarm.flag=="pia_warned" and pia.mind.goals.rally.flag=="pia_ally" and pia.reaction.flag=="pia_ally","flag names ignore capitals")
		state.reset(mixed)
		check(state.data.flags.get(pia.reaction.flag,false),"a trust flag triggers the reaction that names it")
	state.reset(Store.blank())
	check(not state.data.has("memories"),"legacy save shape unchanged")

func _at(actor:Dictionary,x:float,z:float) -> bool:
	return Vector2(actor.pos[0],actor.pos[1]).is_equal_approx(Vector2(x,z))

func _day(w:Dictionary):
	state.reset(w)
	sim.setup(state)
	var pia = state.data.sim.actors.pia
	check(pia.activity=="open the studio","daily routine starts at 08:00")
	check(state.talk_to("pia")=="" and state.choose(0)!="" and state.choose(1)=="","locked before witnessing")
	var previous = state.data
	check(state.interact("bell")=="","witness alone enables interaction")
	check(previous.memories.pia.episodes.is_empty() and not previous.flags.friend,"old snapshot untouched")
	check(state.data.memories.pia.trust==4 and state.data.flags.friend and state.data.flags.warned,"publish both facts")
	check(state.talk_to("pia")=="" and state.choose(0)=="" and state.data.flags.partners,"actual choice unlocked")
	sim.tick(1,HERE,AWAY)
	check(pia.activity=="watch the signal" and _at(pia,3,-2),"higher-priority memory interrupts schedule and trust")
	check(Residents.summary(state,"pia").contains("alarm") and Residents.summary(state,"pia").contains("Trust +4"),"resident HUD")
	check(state.interact("lift")=="" and state.data.zone=="loft","leave resident behind")
	sim.tick(1,{},AWAY)
	check(pia.pending==1,"inactive interval queued")
	check(state.save_game(slot)=="","save while away")
	sim.tick(8,{},AWAY)
	check(state.load_game(slot)=="","reload actual file")
	sim.setup(state)
	pia = state.data.sim.actors.pia
	check(state.data.zone=="loft" and state.data.sim.minute==500 and pia.pending==1 and pia.activity=="watch the signal","interruption restored before catch-up")
	sim.tick(6,{},AWAY)
	check(pia.activity=="help" and state.data.memories.pia.choice=="help","expired memory yields to lower priority at 09:00")
	check(Vector2(pia.pos[0],pia.pos[1]).distance_to(Vector2(3,-2))>3.99,"split coarse motion at the deadline")
	check(state.interact("stairs")=="" and state.data.zone=="main" and state.talk_to("pia")=="" and state.choose(0)=="","trust and choices persist on return")
	check(state.interact("cancel")=="" and state.data.memories.pia.trust==-1 and not state.data.flags.friend,"harm revokes trust")
	check(state.talk_to("pia")=="" and state.choose(0)!="" and state.choose(1)=="","choice gated again")
	sim.tick(4,HERE,AWAY)
	check(pia.activity=="rehearse" and _at(pia,-4,0),"return to current schedule slot")
	for i in 8: sim.tick(6,HERE,AWAY)
	check(state.data.sim.minute==1080 and pia.activity=="rest","evening slot starts on time")
	for i in 6: sim.tick(6,HERE,AWAY)
	check(state.data.sim.minute==1440 and _at(pia,4,0) and pia.activity=="rest","continue through midnight")
	for i in 8: sim.tick(6,HERE,AWAY)
	check(state.data.sim.minute==1920 and pia.activity=="open the studio","full 24-hour schedule resumes")
	check(state.data.memories.pia.episodes.size()==2 and state.data.flags.warned,"episodes survive clock wrap")
	check(state.interact("bell")=="" and state.data.memories.pia.trust==-1,"no farming trust on repeat")
	sim.tick(1,HERE,AWAY)
	check(pia.activity=="watch the signal","a repeat refreshes recency and movement")

func _range(w:Dictionary):
	var more = compile_text(w,"""Add an actor named Lou at (0, 9)
Add an actor named Mo at (0, 10)
Add an actor named Lee in Loft at (0, 3)
Set Lou's witness radius to 6
Set Mo's witness radius to 6
When Lou sees me use Bell remember alarm and lose 3 trust
When Mo sees me use Bell remember alarm and add 5 trust
When Lee sees me use Bell remember alarm and add 10 trust
When Lee sees me enter Loft remember arrival
When Pia sees me use Lift remember departure
Set Pia's witness radius to 12 meters
When Lou sees me talk to Pia remember greeting""")
	if not more: return
	state.reset(more)
	sim.setup(state)
	check(state.interact("bell")=="","use bell with several observers")
	var records = state.data.memories
	check(records.lou.trust==-3 and records.pia.trust==4,"different reactions at inclusive boundary")
	check(records.mo.episodes.is_empty() and records.lee.episodes.is_empty(),"out-of-range and different-zone observers ignore")
	check(state.talk_to("pia")=="" and state.choose(1)=="" and state.data.memories.lou.episodes.size()==1,"talk uses moving actor position")
	check(state.interact("lift")=="","portal interaction succeeds")
	records = state.data.memories
	check(records.pia.seen.has("departure") and records.lee.seen.has("arrival"),"both sides of transition observed")
	check(records.pia.episodes.back().zone=="main" and records.lee.episodes.back().zone=="loft","episode stores origin or arrival zone")
	var rejected = w.duplicate(true)
	rejected.goals = {"blocked":{"name":"Blocked","steps":[{"on":"interact","target":"bell"}],"effects":{"xp":-1}}}
	state.reset(rejected)
	check(state.interact("bell")!="" and state.data.memories.pia.episodes.is_empty() and not state.data.flags.friend,"failed transaction makes no memory")

func _saves(w:Dictionary):
	state.reset(w)
	sim.setup(state)
	for i in 19:
		state.interact("bell")
		sim.tick(0.05,HERE,AWAY)
	var rec = state.data.memories.pia
	check(rec.episodes.size()==Residents.MAX_EPISODES and rec.trust==4,"bounded recent log with one trust award")
	check(state.save_game(slot)=="" and state.load_game(slot)=="","roundtrip full episode log")
	var corrupt = state.data.duplicate(true)
	corrupt.flags.friend = false
	check(not state._valid_data(corrupt),"reject inconsistent trust flag")
	corrupt = state.data.duplicate(true)
	corrupt.memories.pia.trust = 9
	check(not state._valid_data(corrupt),"reject forged trust")
	corrupt = state.data.duplicate(true)
	corrupt.memories.pia.seen.alarm = corrupt.sim.minute+1
	check(not state._valid_data(corrupt),"reject future memory")
	corrupt = state.data.duplicate(true)
	corrupt.memories.pia.episodes[0].pos = [1,INF]
	check(not state._valid_data(corrupt),"reject invalid episode")
	corrupt = state.data.duplicate(true)
	corrupt.memories.pia.choice = "unknown"
	check(not state._valid_data(corrupt),"reject invalid actor goal")
	# A new event does not own the offscreen time preceding the save.
	state.reset(w)
	sim.setup(state)
	sim.tick(1,{},AWAY)
	check(state.interact("bell")=="" and state.save_game(slot)=="" and state.load_game(slot)=="","save pending schedule immediately after observation")
	sim.setup(state)
	sim.tick(0.5,HERE,AWAY)
	check(_at(state.data.sim.actors.pia,3,-1),"spend only new time walking to the interruption")

func _precedence(w:Dictionary):
	var more = compile_text(w,"""Give Pia a goal named Alert with priority 80 when remembering alarm for 10 minutes and trust is at least 3 and warned is true in Main at (1, 1) to alert others
When emergency is true send Pia to Main at (1, 0) to evacuate""")
	if not more: return
	state.reset(more)
	sim.setup(state)
	state.interact("bell")
	sim.tick(0.25,HERE,AWAY)
	var pia = state.data.sim.actors.pia
	check(pia.activity=="alert others","all conditions pass and alphabetical tie break is stable")
	state.apply_effects({"flags":{"emergency":true}})
	sim.tick(1,HERE,AWAY)
	check(pia.activity=="evacuate" and pia.reacting,"existing explicit reaction wins")
	state.apply_effects({"flags":{"emergency":false}})
	sim.tick(1,HERE,AWAY)
	check(pia.activity=="watch the signal" and not pia.reacting,"expired goal skipped after emergency")

func _motion(w:Dictionary):
	var more = compile_text(w,"""Enable combat
Add a drone named Scout at (-30, -30)
When Pia sees me defeat Scout remember success and gain 2 trust""")
	if not more: return
	state.reset(more)
	check(state.attack("scout",80,[INF,0])!="" and not state.data.dead.has("scout"),"reject invalid target location")
	check(state.attack("scout",10,[3,0])=="" and not state.data.memories.pia.episodes,"nonfatal attack is not a defeat")
	check(state.attack("scout",80,[3,1])=="" and state.data.memories.pia.trust==2,"moving enemy witnessed at current position")
	check(state.data.memories.pia.episodes.back().pos==[3,1],"moving enemy episode location")
	state.reset(more)
	check(state.attack("scout",80)=="" and state.data.memories.pia.trust==0,"logic-only defeat defaults to authored position")
