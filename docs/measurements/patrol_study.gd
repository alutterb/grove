extends SceneTree
## Regenerate all four styles at heights 1–12 in a single simulation, then
## author a new patrol in the CP08 district and check it after page export.
const Store=preload("res://addons/grove/workspace.gd")
const English=preload("res://addons/grove/english.gd")
const Pack=preload("res://addons/grove/pack.gd")
const State=preload("res://runtime/state.gd")
const Sim=preload("res://runtime/simulation.gd")
const Levels=preload("res://runtime/levels.gd")
const STYLES=["studio","gallery","lodge","workshop"]
const DT=0.1
const DISTRICT="""Name the game Morning Shift.
Start in Main at (7, 74).
Add a cyan actor named Sol at (4, 74).
Set Sol's speed to 4 meters per second.
Have Sol patrol Span0 then Span15 then (4, -74) at elevation 0 then Span15 then Span0 then (4, 74) at elevation 0."""
var output:String
var checks=0
var errors=[]
var start=Time.get_ticks_msec()
func test(value:bool,why:String)->bool:
	checks+=1
	if not value and errors.size()<12:
		errors.append(why)
		printerr("FAILED: ",why)
	return value
func design(w:Dictionary,request:String)->Dictionary:
	var plan=English.plan(request,w,{})
	if not test(not plan.has("error"),plan.get("error","English proposal")):return {}
	var result=Store.apply(w,plan)
	if not test(result.has("world"),result.get("error","Apply")):return {}
	return result.world
func write(name:String,payload):
	var f=FileAccess.open(output.path_join(name),FileAccess.WRITE)
	f.store_string(payload if payload is String else JSON.stringify(payload,"\t")+"\n")
	f.close()
func supported(parts:Array,xyz:Vector3)->bool:
	if absf(xyz.y)<0.002:return true
	for p in parts:
		var h=Levels.height_at(p,Vector2(xyz.x,xyz.z))
		if absf(h-xyz.y)<0.002:return true
		if p.level.shape in Levels.ENCLOSED and p.level.get("roof",true) and absf(h+p.level.rise-xyz.y)<0.002:return true
	return false
func point(a:Dictionary)->Vector3:
	return Vector3(a.pos[0],a.elevation,a.pos[1])
func sample(t:int,xyz:Vector3)->Array:
	return [t,snappedf(xyz.x,0.001),snappedf(xyz.y,0.001),snappedf(xyz.z,0.001)]
func towers()->Dictionary:
	var w=Store.blank()
	var rows={}
	var batches=[]
	for i in 4:
		var style=STYLES[i]
		var text="Enable simulation.\nSet the clock rate to 1 minute per second.\n" if i==0 else ""
		for n in range(1,13):
			var suffix=str(i*12+n)
			var zone="Block"+suffix
			var name="Ray"+suffix
			var actor="Guide"+suffix
			var part="""Add an empty zone named %s.
Build a %d-story %s building named %s in %s at (0, 0).
Add an actor named %s in %s at (0, 2).
Set the speed of %s to 4 meters per second.
Have %s patrol %s %d then (0, 2) at elevation 0.
"""%[zone,n,style,name,zone,actor,zone,actor,actor,name,n]
			text+=part
			rows[actor.to_lower()]={"zone":zone.to_lower(),"style":style,"floors":n,"prompt":part,"trace":[],"meters":0.0,"top":0,"returned":0,"max_step":0.0}
		w=design(w,text)
		if not w:return {}
		batches.append(text)
		print(style," compiled · ",w.props.size()," parts")
	var by_zone={}
	for p in w.props.values():
		by_zone.get_or_add(p.zone,[]).append(p)
	var state=State.new()
	state.reset(w)
	var sim=Sim.new()
	sim.setup(state)
	var last={}
	for id in rows:
		last[id]=point(state.data.sim.actors[id])
		rows[id].trace.append(sample(0,last[id]))
	var settled=0
	var ticks=0
	for t in range(1,1801):
		ticks=t
		sim.tick(DT,rows,Vector2(34,28),0)
		for id in rows:
			var r=rows[id]
			if r.returned:continue
			var a=state.data.sim.actors[id]
			var xyz=point(a)
			var d=last[id].distance_to(xyz)
			last[id]=xyz
			r.meters+=d
			r.max_step=maxf(r.max_step,d)
			if not test(supported(by_zone[r.zone],xyz),"No support at %s tick %d"%[id,t]):return {}
			test(a.zone==r.zone,"Unexpected level transfer")
			var event=false
			if not r.top and a.patrol==1:
				if not test(xyz.distance_to(Vector3(0,(r.floors-1)*4,0))<0.002,"Missed top "+id):return {}
				r.top=t
				event=true
			if r.top and a.patrol==0:
				if not test(xyz.distance_to(Vector3(0,0,2))<0.002,"Missed return "+id):return {}
				r.returned=t
				settled+=1
				event=true
			if t%5==0 or event:r.trace.append(sample(t,xyz))
		if t%300==0:print(t," ticks · ",settled," returned · ",sim.stats().blocked," rejected")
		if settled==48:break
	var total=0.0
	for id in rows:
		var r=rows[id]
		if not r.returned:print("unsettled ",id," at ",last[id]," leg ",state.data.sim.actors[id].patrol)
		total+=r.meters
		r.meters=snappedf(r.meters,0.001)
	test(settled==48 and sim.stats().blocked==0,"All styles and stories completed")
	return {"prompts":batches,"props":w.props.size(),"actors":rows,"ticks":ticks,"dt":DT,"returned":settled,"meters":total,"stats":sim.stats(),"sha256":Store.encode(w).sha256_text()}
func high_line(source:String)->Dictionary:
	var old=Store.read_world(source)
	if not test(old.has("world"),old.get("error","Open original")):return {}
	var w=design(old.world,DISTRICT)
	if not w:return {}
	test(w.props==old.world.props and w.actors.size()==81,"Keep every prop in the original district")
	var path=output.path_join("Morning-Shift.json")
	var pck=output.path_join("Morning-Shift.pck")
	if not test(Store.export_world(w,path)=="","Partition export"):return {}
	if not test(Pack.build(w,pck)=="","Pack export"):return {}
	var copy=Store.read_world(path)
	if not test(copy.has("world") and copy.world==w,"Reopen all pages"):return {}
	var state=State.new()
	state.reset(copy.world)
	var sim=Sim.new()
	sim.setup(state)
	var last=point(state.data.sim.actors.sol)
	var trace=[sample(0,last)]
	var stops=[]
	var distance=0.0
	var ids={}
	var mounted={}
	for t in range(1,1301):
		var a=state.data.sim.actors.sol
		var before=a.patrol
		if absf(last.z-74)<16:mounted.sol=true
		else:mounted.erase("sol")
		sim.tick(DT,mounted,Vector2(7,74),0.0)
		var v=point(a)
		if t%3==0 or before!=a.patrol:trace.append(sample(t,v))
		distance+=v.distance_to(last)
		last=v
		if before!=a.patrol:
			stops.append(sample(t,v))
			print("Morning Shift · leg ",stops.size()," · ",v)
			if stops.size()==6:break
	test(stops.size()==6 and distance>296 and last.distance_to(Vector3(4,0,74))<0.05,"Complete streamed route")
	return {"source":DISTRICT,"world":FileAccess.get_sha256(path),"pack":FileAccess.get_sha256(pck),"props":w.props.size(),"actors":w.actors.size(),"meters":distance,"trace":trace,"stops":stops,"dt":DT,"stats":sim.stats()}
func _init():
	var args=OS.get_cmdline_user_args()
	if args.size()!=2:
		printerr("Supply an empty output directory and High-Line.json, or '-' to test just the towers.")
		quit(2)
		return
	output=args[0]
	if FileAccess.file_exists(output.path_join("study.json")) or FileAccess.file_exists(output.path_join("Morning-Shift.json")):
		quit(2)
		return
	DirAccess.make_dir_recursive_absolute(output)
	var report={"engine":Engine.get_version_info().string,"towers":towers()}
	if not errors and args[1]!="-":report.district=high_line(args[1])
	report.passed=not errors
	report.checks=checks
	report.errors=errors
	report.elapsed_ms=Time.get_ticks_msec()-start
	write("study.json",report)
	print(checks," checks · ",report.elapsed_ms," ms · ",errors)
	quit(int(not errors.is_empty()))
