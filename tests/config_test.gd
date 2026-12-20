extends SceneTree
const Model = preload("res://addons/grove/model.gd")
const Store = preload("res://addons/grove/workspace.gd")
const Brief = preload("res://addons/grove/brief.gd")
const Graph = preload("res://addons/grove/graph.gd")
const FOCUS = {"table":"actors","id":"ada"}
var checks = 0
var failures = 0
func _init(): call_deferred("run")
func expect(ok:bool,label:String):
	checks+=1
	if not ok:
		printerr("FAILED ",label)
		failures+=1

func run():
	var w = Store.blank()
	w.actors.ada={"name":"Ada","pos":[1,2],"zone":"main"}
	w.simulation={"daylight":false,"streaming":{"enabled":true,"budget":9,"extent":100}}
	var before = w.duplicate(true)
	for s in ["Tune the clock","Share reputation","Adjust navigation","Speed up the schedule","Change offscreen updates","Increase streaming distance"]:
		expect(Model.role_for(s)=="simulation",s)
	var plan = Model._sim_plan({"rate":3,"streaming":{"size":12}},w,{})
	expect(not Model.authorize(plan,"simulation"),"specialist is enabled")
	expect(Model.authorize(plan,"lighting")!="","lighting may not change time")
	var result = Store.apply(w,plan)
	expect(result.world.simulation.streaming=={"enabled":true,"budget":9,"extent":100,"size":12} and not result.world.simulation.daylight,"nested merge")
	expect(Model.check_scope(plan,FOCUS,w,"simulation")!="","no global writes via actor scope")
	for k in ["title","modules","theme"]:
		expect(Model.authorize({"ops":[{"op":"project","value":{k:{}}}]},"simulation")!="","permission "+k)
	for bad in [{"start":1440},{"start":0.5},{"clearance":0},{"step":"0"},{"streaming":{"enabled":1}},{"streaming":{"size":2}},{"streaming":{"radius":3,"prefetch":2}},{"streaming":{"extent":9999}},{"daylight":null},{"navigation":1},{"rate":61},{"clock":1},{"streaming":{"unknown":2}}]:
		expect(Store.apply(w,Model._sim_plan(bad,w,{})).has("error"),"invalid "+str(bad))
	var focus = Model._target(w,FOCUS,"simulation")
	for changes in [{"pos":[1,1]},{"name":"Someone else"},{"faction":"guild"}]:
		expect(Model.authorize(Model._sim_plan(changes,w,focus),"simulation")!="","actor permission")
	var task={"zone":"main","at":45,"pos":[4,3],"activity":"test"}
	for bad in [{"speed":-1},{"schedule":[]},{"schedule":[task,task]},{"schedule":[1]},{"reaction":task},{"reaction":[]},{"schedule":[{"zone":"missing","at":0,"pos":[1,1],"activity":"x"}]}]:
		expect(Store.apply(w,Model._sim_plan(bad,w,focus)).has("error"),"invalid actor "+str(bad))
	var work = Brief.new()
	work._start(w,{})
	var grant={"table":"project"}
	var world_edit=work._check_worker(plan,grant,"simulation",true)
	expect("world" in world_edit,"explicit simulation worker")
	work.draft=world_edit.world
	expect(work._check_worker(Model._sim_plan({"rate":1},work.draft,{}),grant,"simulation",true).has("error"),"conflicting clock changes")
	expect(work._check_worker(Model._sim_plan({"daylight":true},work.draft,{}),grant,"simulation",true).has("world"),"independent change")
	var trip=w.duplicate(true)
	trip.zones.roof={"name":"Roof"}
	trip.props.up={"kind":"portal","name":"Lift","zone":"main","pos":[3,3],"to":"roof"}
	trip.actors.ada.reaction={"flag":"rain","value":true,"activity":"Watch","pos":[2,3],"zone":"roof"}
	expect("cannot get from roof to main" in "\n".join(Graph.warnings(trip)),"return path warning")
	expect(Graph.references(trip,"zones","roof").size()>=2,"reverse references include reactions")
	var args = OS.get_cmdline_user_args()
	if args.size()>1 and args[0]=="--live":
		var m = Model.new()
		root.add_child(m)
		var r = await Brief.team("@simulation world: Make each second advance the clock by four game minutes.\n@simulation actors.ada: Give this character a walking speed of 2.5 meters per second.",w,{},m,args[1])
		print("Local model · ",r.get("error",r.get("plan",{})))
		expect(not r.has("error"),"simulation team")
		if "world" in r:
			expect(r.world.simulation.get("rate")==4,"local clock")
			expect(r.world.simulation.streaming==w.simulation.streaming and not r.world.simulation.daylight,"local settings preserved")
			expect(r.world.actors.ada.get("speed")==2.5,"local actor")
			expect(r.world.actors.ada.pos==[1,2],"actor retained")
		m.queue_free()
		await process_frame
	expect(w==before,"original unmodified")
	print("Simulation configuration checks %d, failures %d"%[checks,failures])
	quit(1 if failures else 0)
