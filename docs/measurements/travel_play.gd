extends SceneTree
## Read-only observer for the exported Lantern Exchange game.
## Feed Godot --main-pack ... --script /path/to/travel_play.gd -- /new/report.json.
## The scene uses normal AI and wall-clock-independent 60 Hz physics.
var game
var lens:Camera3D
var report={"checks":0,"errors":[],"trace":[],"events":{},"max_step_m":0.0,"max_support_error_m":0.0,"min_horizontal_gap_m":INF,"vertical_gap_m":0.0,"missed_rays":0,"max_model_drift_m":0.0,"distance":{"ari":0.0,"neri":0.0}}
var ticks=0
var previous={}
var closest=INF
var unsupported=0
var rejected=0
var exclude:Array[RID]=[]

func _initialize():run.call_deferred()

func check(ok:bool,reason:String)->bool:
	report.checks+=1
	if not ok:report.errors.append(reason)
	return ok

func run():
	var args=OS.get_cmdline_user_args()
	if args.size()!=1 or not args[0].is_absolute_path() or FileAccess.file_exists(args[0]):
		printerr("Choose a new absolute report path.")
		quit(2)
		return
	await exercise()
	if is_instance_valid(game):game.free()
	report.passed=report.errors.is_empty() and report.events.has("complete")
	var f=FileAccess.open(args[0],FileAccess.WRITE)
	if not f:
		quit(2)
		return
	f.store_string(JSON.stringify(report,"  ")+"\n")
	f.close()
	report.erase("trace")
	report.erase("events")
	print("TRAVEL_PLAY ",report)
	quit(int(not report.passed))

func xyz(p:Vector3)->Array:
	return [snappedf(p.x,0.001),snappedf(p.y,0.001),snappedf(p.z,0.001)]

func at(id:String)->Vector3:
	var a=game.state.data.sim.actors[id]
	return Vector3(a.pos[0],a.elevation,a.pos[1])

func sample()->Dictionary:
	return {"tick":ticks,"draw":Engine.get_frames_drawn(),"ari":xyz(at("ari")),"neri":xyz(at("neri"))}

func mark(label:String):
	if report.events.has(label):return
	report.events[label]=sample()
	print("MARK ",label," ",report.events[label])

func track(id:String):
	var live=at(id)
	if previous.has(id):
		var delta=live.distance_to(previous[id])
		report.distance[id]+=delta
		report.max_step_m=maxf(delta,report.max_step_m)
		if delta>game.state.world.actors[id].speed/60.0+0.0005:rejected+=1
	previous[id]=live
	var body:Node3D=game.actors[id]
	report.max_model_drift_m=maxf(report.max_model_drift_m,body.position.distance_to(live))
	# Test contact with the very collision surface that supports the player,
	# never with the actor's own moving capsule or a stored nominal height.
	var query=PhysicsRayQueryParameters3D.create(live+0.35*Vector3.UP,live-0.45*Vector3.UP)
	query.exclude=exclude
	var hit=game.get_world_3d().direct_space_state.intersect_ray(query)
	if not hit:
		report.missed_rays+=1
		return
	var drift=absf(live.y-hit.position.y)
	if drift>0.04:unsupported+=1
	report.max_support_error_m=maxf(drift,report.max_support_error_m)

func camera(t:float,a:Vector3):
	# Only the observer moves. These cuts frame the real characters.
	var eye:Vector3
	var to:Vector3
	var head=a+Vector3.UP
	lens.fov=46
	if t<4.7:
		eye=head+Vector3(-3+1.3*t,2.15,6.4)
		to=head+Vector3(0.7,0.3,0)
	elif t<9.0:
		var u=(t-4.7)/4.3
		eye=Vector3(2.5-5*u,3.35,11.5-1.45*u)
		to=Vector3(0,2.92,0)
	elif t<14.6:
		eye=head+Vector3(3.75-0.5*(t-9),2.0,6.2)
		to=head+Vector3(0.2,0.1,0)
	elif t<18.8:
		eye=Vector3(15-1.8*(t-14.6),10,19)
		to=Vector3(6,2.8,0)
	elif t<23.3:
		eye=Vector3(1.8-0.25*(t-18.8),2.5,-10.5)
		to=Vector3(0,2.85,0)
	elif t<27:
		eye=head+Vector3(-3.4,2.3,5.5)
		to=head+Vector3(-0.4,0,0)
	else:
		var u=t-27
		eye=Vector3(-7+1.65*u,9+0.95*u,21+1.4*u)
		to=Vector3(-4+0.8*u,2.7,0)
	lens.position=eye
	lens.look_at(to)

func exercise():
	if not check(str(ProjectSettings.get_setting("application/config/custom_user_dir_name","")).begins_with("GroveGames/"),"Use --main-pack with the Lantern Exchange export"):return
	game=load("res://main.tscn").instantiate()
	root.add_child(game)
	if not check(game._active and Engine.physics_ticks_per_second==60,"60 Hz game"):return
	report.title=game.state.world.title
	if not check(report.title=="Lantern Exchange" and game.sim!=null,"Lantern Exchange simulation"):return
	if not check(game.actors.has("ari") and game.actors.has("neri"),"Both actors mounted"):return
	exclude.append(game.player.get_rid())
	for body in game.actors.values():
		for child in body.get_children():
			if child is PhysicsBody3D:exclude.append(child.get_rid())
	var original:Vector3=game.player.position
	game.hud.visible=false
	lens=Camera3D.new()
	game.add_child(lens)
	lens.current=true
	lens.far=160
	camera(0,at("ari"))
	mark("start")
	previous={"ari":at("ari"),"neri":at("neri")}
	for i in 1860:
		await physics_frame
		ticks+=1
		if not game._active or game.partition_error:
			check(false,"Player or partition failure")
			return
		var a=at("ari")
		var n=at("neri")
		track("ari")
		track("neri")
		if ticks%4==0:report.trace.append([ticks,Engine.get_frames_drawn()]+xyz(a)+xyz(n))
		if a.y>1.8:mark("stairs")
		if a.y>3.99:mark("top")
		if a.x>7.1 and a.y<2.2:mark("ramp")
		if a.x>16.49:mark("east")
		if report.events.has("east") and a.x<0.05:mark("return")
		if report.events.has("return") and a.x< -16.49:mark("west")
		var gap=Vector2(a.x-n.x,a.z-n.z).length()
		if ticks<720 and gap<closest:
			closest=gap
			report.min_horizontal_gap_m=snappedf(closest,0.0001)
			report.vertical_gap_m=snappedf(a.y-n.y,0.0001)
			report.events.crossing=sample()
		camera(ticks/60.0,a)
	mark("complete")
	report.ticks=ticks
	report.draws=Engine.get_frames_drawn()
	report.meters=snappedf(report.distance.ari+report.distance.neri,0.001)
	report.pages=game.partition_stats()
	report.navigation=game.sim.stats().navigation
	check(report.pages.enabled and report.pages.peak<=report.pages.capacity,"Bounded partition pages")
	check(report.missed_rays==0 and not unsupported,"Continuous physical support for both models")
	check(report.max_model_drift_m<0.002,"Visible models follow saved actor locations")
	check(rejected==0,"Speed bounds across every step")
	check(closest<0.05 and absf(report.vertical_gap_m-4)<0.005,"Simultaneous pass on separate levels")
	check(report.distance.ari>69 and report.distance.neri>35,"Both actors complete a round trip")
	check(game.panel=="" and game.state.component_error=="","Uninterrupted gameplay")
	check(Vector2(original.x,original.z).distance_to(Vector2(game.player.position.x,game.player.position.z))<0.001,"Observer never drives the player")
	for label in ["start","stairs","top","crossing","ramp","east","return","west","complete"]:
		check(report.events.has(label),"Missing "+label)
