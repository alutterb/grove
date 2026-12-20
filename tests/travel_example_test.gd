extends SceneTree
## A scene authored without combat, inventory, journal or progression.
const English=preload("res://addons/grove/english.gd")
const Brief=preload("res://addons/grove/brief.gd")
const Store=preload("res://addons/grove/workspace.gd")
const Modules=preload("res://runtime/modules.gd")
const State=preload("res://runtime/state.gd")
const Checks=preload("res://addons/grove/game_checks.gd")
const SOURCE="res://examples/travel/lantern_exchange"
var checks=0
var failures=0

func check(ok:bool,reason:String)->bool:
	checks+=1
	if not ok:
		failures+=1
		printerr("FAILED: ",reason)
	return ok

func _init(): run.call_deferred()

func run():
	var text=FileAccess.get_file_as_string(SOURCE+".txt")
	var original=Store.blank()
	var plan=English.plan(text,original,{})
	if check(not plan.has("error"),plan.get("error","proposal")):
		var change=Store.apply(original,plan)
		if check(change.has("world"),change.get("error","apply")):
			await exercise(text,original,change.world)
	print("Lantern Exchange · %d checks, %d failures"%[checks,failures])
	quit(int(failures>0))

func exercise(text:String,original:Dictionary,w:Dictionary):
	var brief=Brief.compile(text,original)
	if check(brief.has("world"),brief.get("error","brief")):
		check(brief.world==w and not brief.repairs,"Two editors agree on the authored world")
		check(Store.apply(original,brief.plan).get("world")==w,"Brief is replayable")
	check(Brief.is_blank(original),"Preview leaves the current world alone")
	check(w.title=="Lantern Exchange" and w.actors.size()==2,"Actor pair")
	check(w.has("partition") and w.simulation.streaming.enabled,"Partitioned and streamed")
	check(not true in Modules.resolve(w).values(),"Independent of RPG modules")
	check(w.quests.is_empty() and w.enemies.is_empty(),"Independent of quest and enemy data")
	check(w.actors.ari.patrol==[[0.0,0.0,4.0],[16.5,0.0,0.0],[0.0,0.0,4.0],[-16.5,0.0,0.0]],"Named and positional targets preserve elevation")
	check(w.actors.neri.patrol==[[0.0,9.0,0.0],[0.0,-9.0,0.0]],"Ground patrol remains at grade")
	check(w.props.crossing.elevation==4 and w.props.crossing.pos==[0.0,0.0],"Bridge above the street")
	check(w.props.steps.level.rise==4 and w.props.slope.level.rise==4,"Both connections meet the bridge")
	check(w.props.tea.elevation==0 and w.props.tea.pos==w.props.west.pos and not w.props.tea.level.roof,"Tea room underneath west deck")
	check(w.props.spice.elevation==0 and w.props.spice.pos==w.props.east.pos and not w.props.spice.level.roof,"Spice room underneath east deck")
	check(w.actors.ari.rig.accessory.item=="lantern" and w.actors.neri.rig.accessory.item=="lantern","Handheld lanterns")
	var s=State.new()
	s.reset(w)
	check(s.interact("bell")=="" and s.data.goals.values()==[1],"The player can use the bell")
	var edit=English.plan("Set the walking speed of Ari to 1.8.",w,{})
	var expected=w.duplicate(true)
	expected.actors.ari.speed=1.8
	check(Store.apply(w,edit).get("world")==expected,"A speed change leaves Neri and the rest of the game unchanged")
	var suite=FileAccess.get_file_as_string(SOURCE+".checks.txt")
	var result=await Checks.run(root,w,suite)
	if check(result.passed,result.get("error",str(result.results))):
		check(result.results.size()==5,"Five saved checks")
		for r in result.results:
			check(r.passed,r.request)
			if r.kind=="travel":print(r.detail)
