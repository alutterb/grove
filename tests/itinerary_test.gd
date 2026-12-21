extends SceneTree
## End-to-end grammar tests. Every sentence sees the prior draft and must
## still survive the regular Brief route search and validated operation replay.
const I=preload("res://addons/grove/itinerary.gd")
const Brief=preload("res://addons/grove/brief.gd")
const Store=preload("res://addons/grove/workspace.gd")
const Explorer=preload("res://addons/grove/explorer.gd")
var checks=0
var failures=0

func check(ok:bool,why:String)->bool:
	checks+=1
	if not ok:
		push_error(why)
		failures+=1
	return ok

func plan(text:String,base:Dictionary)->Dictionary:
	var work=Brief.new()
	var before=base.duplicate(true)
	work._start(base,{})
	var commands=[]
	var notes=[]
	for clause in Brief._parts(text):
		var entry=I.expand(clause,work.draft)
		if entry.has("error"):return entry
		var expanded=entry.get("commands",[clause])
		commands.append_array(expanded)
		notes.append_array(entry.get("notes",[]))
		var err=work._offline("\n".join(expanded))
		if err:return {"error":err}
	var result=work._finish()
	check(before==base,"Preserve source throughout planning")
	if not result.has("error"):
		check(Store.apply(before,result.plan).get("world")==result.world,"Replay yields identical draft")
		result.normalized=commands
		result.notes=notes
	return result

func route():
	var base=Store.blank()
	var one="Build a one-way route from Main through Orchard (oasis) to Jetty (industrial). Place a blue lantern called Dawn in Orchard. Put a red console called Bell in Jetty. To complete First Light, light Dawn, activate Bell and return to Main."
	var result=plan(one,base)
	if not check(result.has("world"),str(result.get("error","First Light"))):return
	print("Itinerary · ",result.normalized)
	var w=result.world
	check(w.zones.size()==3 and w.zones.orchard.style=="oasis" and w.zones.jetty.style=="industrial","Three stops and two explicit styles")
	check(w.props.dawn.zone=="orchard" and w.props.dawn.kind=="lantern" and w.props.dawn.color=="#3077cc","Dawn placed and colored")
	check(w.props.bell.zone=="jetty" and w.props.bell.kind=="console" and w.props.bell.color=="#cd4135","Bell placed and colored")
	check("interacting" in result.notes.back(),"Explain the use alias")
	check(w.goals.first_light.steps.map(func(step):return step.target)==["dawn","bell","main"],"Exact requested order")
	check(not w.props.has("jetty_to_orchard") and not w.props.has("orchard_to_main"),"Respect one-way passages")
	check(not result.routes.has("goal.first_light"),"Report the unavailable return route")


	check(w.actors.is_empty() and w.items.is_empty() and w.quests.is_empty() and w.enemies.is_empty(),"No implied genre-specific content")
	var equivalent=one.replace("To complete First Light, light Dawn, activate Bell and return to Main","Have the player light Dawn, then activate Bell, then return to Main to complete First Light")
	check(plan(equivalent,base).get("world")==w,"Alternate phrasing reaches same ordered goal")
	for i in 3:
		check(plan(one,base).get("world")==w,"Stable repeated build "+str(i))
	var alternate=one.replace("through Orchard (oasis) to Jetty (industrial)","to Jetty (industrial) via Orchard (oasis)")
	check(plan(alternate,base).get("world")==w,"Trailing via means the intermediate stop comes first")
	var two=plan(one.replace("one-way","two-way"),base)
	check(two.has("world") and two.routes.has("goal.first_light"),"Explicit two-way route reaches the goal")
	var forward=plan(one.replace(" and return to Main",""),base)
	check(forward.has("world") and forward.repairs.is_empty() and not forward.world.props.has("jetty_to_orchard"),"Forward-only stays forward without a return step")

func delivery():
	var text="""Please plan a two way path from Main via North Port (factory) to Amber Bay (sandy).
Station an actor called Nova in Main at (1, 2). Make Nova say "Supply run?".
Add a key named Sea Glass. Leave 2 Sea Glass in a pickup called Cache in Amber Bay.
For the quest Refill, bring 2 Sea Glass to Nova for 12 XP.
Have the player enter North Port, then pick up Cache and report to Nova to complete Delivery."""
	var result=plan(text,Store.blank())
	if not check(result.has("world"),str(result.get("error","Delivery"))):return
	var w=result.world
	print("Delivery · ",result.normalized)
	check(result.routes.has_all(["refill.find","refill.done","goal.delivery"]),"Actual hand-in and goal both reachable")
	check(w.zones.north_port.style=="industrial" and w.zones.amber_bay.style=="desert","Two style aliases")
	check(w.actors.nova.pos==[1.0,2.0] and w.actors.nova.zone=="main","Explicit actor placement")
	check(w.props.cache.item=="sea_glass" and w.props.cache.count==2 and w.props.cache.zone=="amber_bay","Exact requested quantity and reference")
	var greeting=w.dialogue[w.actors.nova.dialogue]
	check(greeting.text=="Supply run?" and greeting.choices.size()==2,"Preserve greeting text")
	check(greeting.choices[1].effects.xp==12 and greeting.choices[1].effects.items.sea_glass==-2,"Exact payout and hand-in")
	check(w.goals.delivery.steps.map(func(step):return step.on)==["enter","collect","talk"],"Visit, collect, report")
	check(result.repairs.is_empty(),"No implicit returns")
	check("0 xp" in I.expand("For quest Water, deliver Sea Glass to Nova",w).commands[0],"No implicit reward")

func extensions():
	var world=Brief.compile('Rename zones.main to Piazza. Add a sign named Placard in Main at (-4, 2). Set the text of Placard to "Do not change me.".',Store.blank())
	if not check(world.has("world"),str(world.get("error","Origin"))):return
	var text="""Create a route from Piazza through North Hall (lush) to South Hall (blank).
In North Hall, place a small teal metal sphere called Orb at (-2.5, 1).
In South Hall, put a character named Mira.
Complete Visit by touching Orb and talking to Mira."""
	var result=plan(text,world.world)
	check(result.get("world")==plan(text.replace("touching","touch").replace("talking","talk"),world.world).get("world"),"Gerunds after by have the same meaning")
	if not check(result.has("world"),str(result.get("error","Extend"))):return
	var w=result.world
	check(w.props.placard==world.world.props.placard and w.zones.main==world.world.zones.main,"Old display names, fields and style preserved")
	check(w.props.orb.pos==[-2.5,1.0] and is_equal_approx(w.props.orb.scale,0.7) and w.props.orb.texture=="metal","Retain coordinates and all modifiers")
	check(w.actors.mira.zone=="south_hall" and w.zones.south_hall.style=="empty","Location-first actor")
	check(w.props.north_hall_to_south_hall.to=="south_hall" and result.routes.has("goal.visit"),"Link created by display name")
	check(I.expand("Goal Show: inspect props.orb then travel to zones.main",w).get("commands")==["Add a goal named Show: use props.orb then enter zones.main"],"Explicit references supported")
	var ambiguous=w.duplicate(true)
	ambiguous.props.placard.name="Orb"
	check(I.expand("Goal Survey: inspect Orb",ambiguous).has("error"),"Ambiguity requires exact target")
	check(I.expand("Goal Survey: inspect props.orb",ambiguous).has("commands"),"Resolve ambiguity by qualified ID")
	var original=w.duplicate(true)
	for request in [
		"Build a route from Wrong to Door","Build a route from Main directly to Hall",
		"Build a route from Main through Main to Dock",
		"Build a route from Main to Port (ice)",
		"Place a green sphere called Star in Missing",
		"Leave 2 Unknown in a pickup called Bundle in Main",
		"Goal Show: collect Orb",
		"To complete Finish, enter North Hall then use Missing",
		"To complete Test, talk to Orb",
		"For quest Restore, bring 1 Missing to Mira",
	]:
		check(I.expand(request,w).has("commands"),"Keep "+request)
	for bad in [
		"Build a route from Main to Plaza without a return",
		"Build a route from Main to Yard and add a tower","Build a route from Main to Pier. Remove Orb",
		"Build a path from Main to North-Hall",
		"Build a route from Main to Dock then add a tower", "Build a route from Main to Dock to remove Orb",
		"Put an unknown lantern called Amber in Main",
		"To finish Visit, use Orb","To complete Inspect, inspect Orb and delete Mira",
		"Goal Show: use Orb then ",
		"Goal Test: dance with Mira",
		"Goal A: use Orb\nDelete Orb"
	]:
		check(I.expand(bad,w).has("error"),"Reject "+bad)
	check(w==original,"Validation never mutates the draft")
	for native in ['Make Mira say "Build a one-way route from Main to Dock."',"Set the theme to horror","Set texture resolution to 64 pixels","Link Main to Port","Add a goal named Entry: enter North Hall","Add a key named Salt","Rename Orb to Globe","Color Orb amber"]:
		check(I.expand(native,w).is_empty(),"Leave native command alone "+native)

func _init():
	route()
	delivery()
	extensions()
	print("Itinerary · %d checks, %d failures"%[checks,failures])
	quit(int(failures>0))

