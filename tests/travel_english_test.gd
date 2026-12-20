extends SceneTree
const English=preload("res://addons/grove/english.gd")
const Brief=preload("res://addons/grove/brief.gd")
const Model=preload("res://addons/grove/model.gd")
const Store=preload("res://addons/grove/workspace.gd")
const DESIGN="""Build a five-story lodge building named Ray at (0, 0).
Add an actor named Ari at (0, 0).
Place Ari on Ray 1.
Have Ari patrol Ray 3 then Ray 5 then (1, 2) at elevation 4 then Ray 1.
Set the walking speed of Ari to 3."""
const TASKS="""Schedule Ari at 08:00 to Ray 3 for Display.
Schedule Ari at 17:00 to Main at (0, 9) at elevation 4 for Repair.
When alert is true send Ari to Ray 1 for Respond.
Give Ari a goal named Sound with priority 5 when alert is true to Ray 3 for Observe."""
const FOCUS={"table":"actors","id":"ari"}
var failures=0
var checks=0

class Stub:
	extends "res://addons/grove/model.gd"
	var reply={}
	var queue=[]
	var query=""
	func _ask(_cfg:Dictionary,_model:String,text:String)->Dictionary:
		query=text
		return {"raw":JSON.stringify(queue.pop_front() if queue else reply)}

func _init():call_deferred("_run")

func check(ok:bool,label:String):
	checks+=1
	if not ok:
		failures+=1
		printerr("FAILED ",label)

func edit(w:Dictionary,s:String,scope:Dictionary={})->Dictionary:
	var plan=English.plan(s,w,scope)
	return plan if plan.has("error") else Store.apply(w,plan)

func world(w:Dictionary,s:String,scope:Dictionary={})->Dictionary:
	var out=edit(w,s,scope)
	check(out.has("world"),str(out.get("error","Compiled "+s.left(64))))
	return out.get("world",w)

func _author(w):
	var before=w.duplicate(true)
	check(w.has("simulation") and w.actors.ari.elevation==0,"Explicit ground-floor placement enables simulation")
	check(w.actors.ari.patrol==[[0.0,0.0,8.0],[0.0,0.0,16.0],[1.0,2.0,4.0],[0.0,0.0,0.0]],"Preserve order, heights and identical XZ")
	var scheduled=world(w,TASKS)
	var a=scheduled.actors.ari
	check(a.schedule[0].elevation==8 and a.schedule[0].at==480 and a.schedule[1].elevation==4,"Named and coordinate destinations")
	check(a.reaction.elevation==0 and a.reaction.activity=="Respond","Reaction at literal altitude zero")
	check(a.mind.goals.sound.elevation==8 and a.mind.goals.sound.priority==5,"Goal on floor by name")
	var brief=Brief.compile(DESIGN+"\n"+TASKS,Store.blank())
	check(brief.get("world")==scheduled,"Brief and English agree")
	var roles=[]
	for task in brief.get("tasks",[]):roles.append(task.role)
	for role in ["structures","level","gameplay","animation","simulation","residents"]:
		check(role in roles,"Brief credits "+role)
	var moved=world(w,"Move it onto Ray 2 at (1, -1).",FOCUS)
	check(moved.actors.ari.elevation==4 and moved.actors.ari.pos==[1.0,-1.0],"Selected actor, offset on named surface")
	var cleared=world(moved,"Reset the elevation of Ari.")
	check(not cleared.actors.ari.has("elevation") and cleared.actors.ari.patrol==a.patrol,"Remove only the starting height")
	var below=world(w,"Set the elevation of Ari to -3.")
	check(below.actors.ari.elevation==-3,"Negative absolute height")
	var explicit=world(Store.blank(),"Add a character named Kai at (1,1) at elevation 3.")
	check(explicit.has("simulation") and explicit.actors.kai.elevation==3,"Actor creation with elevation")
	var ramp=world(w,"""Build a 4 by 12 ramp named Up at (20, 5) from elevation 4 to 8 facing east.
Add an actor named Pax on Up.
Schedule Pax at 08:00 to Up at (23, 5) for Film.
Have Pax patrol Up then Up at (23, 5) then (18, 6).""")
	var pax=ramp.actors.get("pax",{})
	check(pax.get("elevation")==6 and pax.schedule[0].elevation==7,"Spawn and schedule sample the correct part of a slope")
	check(pax.get("patrol")==[[20.0,5.0,6.0],[23.0,5.0,7.0],[18.0,6.0]],"Mixed stops allow implicit terrain")
	var leg=world(Store.blank(),"Add an actor named Ari at (0, 0).\nHave Ari patrol (0,1), (1,2) and (2,3).")
	check(not leg.has("simulation") and leg.actors.ari.patrol==[[0.0,1.0],[1.0,2.0],[2.0,3.0]],"Legacy route keeps terrain semantics")
	var hybrid=world(leg,"Have Ari patrol (1, 2) at elevation 0 then (-3, -2) at elevation -1.")
	check(hybrid.has("simulation") and hybrid.actors.ari.patrol==[[1.0,2.0,0.0],[-3.0,-2.0,-1.0]],"Numeric route enables simulation even at zero")
	var remote=world(w,"Add a desert zone named Elsewhere.\nBuild a 6 by 6 deck named Next in Elsewhere at (0, 0) at elevation 4.")
	check(edit(remote,"Have Ari patrol Ray 1 then Next.").has("error"),"Patrol stays in home zone")
	var trip=world(remote,"At 11:00 send Ari to Next for Visit.")
	check(trip.actors.ari.get("schedule",[{}])[0].get("zone")=="elsewhere","Schedule may cross zones")
	for bad in ["Place Ari on Ray 3 at (30, 2).","Place Ari on Ari.","Have Ari patrol Ray 3 then Nowhere.","Set the elevation of Ari to 9999.","Have Ari patrol (2, 3) at elevation 999 then Ray 3.","When alert is true send Ari to Ray 2 at (30, 2) for Repair."]:
		check(edit(w,bad).has("error"),"Reject "+bad)
	check(before==w,"All proposals preserve input")

func _model(w):
	var phrases={"animation":"Have Ari patrol Ray 3 then (0, 0) at elevation 4.","level":"Place Ari on the upper deck.","simulation":"Schedule Ari at 08:00 to the observation deck for Display.","residents":"Give Ari a goal named Sound with priority 5 when alert is true to Ray 3 for Observe."}
	for role in phrases:
		check(Model.role_for(phrases[role],FOCUS,w)==role,"Route "+role+" request")
	var bot=Stub.new()
	root.add_child(bot)
	var request="Have Ari patrol Ray 1 then Ray 3."
	bot.reply={"patrol":[[0,0,0],[0,0,8]]}
	var plan=await bot.request(request,w,FOCUS)
	check(not plan.has("error") and bot.query.contains(JSON.stringify([[0.0,0.0,0.0],[0.0,0.0,8.0]])),"Exact model patrol includes resolved elevations")
	bot.reply={"patrol":[[0,0],[0,0]]}
	check((await bot.request(request,w,FOCUS)).has("error"),"Model must preserve named waypoint heights")
	check((await bot.request("Patrol (0,0) at elevation 0 to (0,0) at elevation 8.",w,FOCUS)).has("error"),"Free-form numeric heights preserved")
	bot.reply={"schedule":[{"zone":"main","pos":[0,0],"at":480,"activity":"Display","elevation":8}]}
	plan=await bot.request("Schedule Ari at 08:00 to Ray 3 for Display.",w,FOCUS)
	check(not plan.has("error") and bot.query.contains("Ray 3") and Store.apply(w,plan).has("world"),"Simulation model sees floors")
	bot.reply={"command":"Give Ari a goal named Sound with priority 5 when alert is true to Ray 3 for Observe"}
	plan=await bot.request(bot.reply.command,w,FOCUS)
	check(not plan.has("error") and bot.query.contains("Ray 3") and Store.apply(w,plan).has("world"),"Resident model creates elevated goal")
	bot.reply={"ops":[{"op":"patch","table":"actors","id":"ari","value":{"zone":"main","pos":[0,0],"elevation":8}}]}
	plan=await bot.request("Place Ari on Ray 3.",w,FOCUS)
	check(not plan.has("error") and bot.query.contains("Walkable centers") and Store.apply(w,plan).has("world"),"Level specialist can place actors")
	check(Model.authorize(bot.reply,"animation")!="","Animation cannot change start position")
	# Exercise the same specialists through the team dispatcher in one edit.
	bot.queue=[bot.reply,{"patrol":[[0,0,8],[0,0,16]]},{"reaction":{"flag":"alert","value":true,"pos":[0,0],"zone":"main","elevation":0,"activity":"Respond"}},{"command":"Give Ari a goal named Sound with priority 5 when alert is true to Ray 3 for Observe"}]
	var combined=await Brief.team("""@level actors.ari: Place Ari on Ray 3.
@animation actors.ari: Have Ari patrol Ray 3 then Ray 5.
@simulation actors.ari: When alert is true send Ari to Ray 1 for Respond.
@residents actors.ari: Give Ari a goal named Sound with priority 5 when alert is true to Ray 3 for Observe.""",w,FOCUS,bot)
	check(combined.has("world"),combined.get("error","Team proposal"))
	if combined.has("world"):
		var a=combined.world.actors.ari
		check(a.elevation==8 and a.patrol[1][2]==16 and a.reaction.elevation==0 and a.mind.goals.sound.elevation==8,"Team merges floor-aware edits")
	bot.free()

func _run():
	var w=world(Store.blank(),DESIGN)
	if w.actors.has("ari"):
		_author(w)
		await _model(w)
	print("Multilevel English · %d checks, %d failures"%[checks,failures])
	quit(int(failures>0))

