extends SceneTree
## Real player controls against an exported PCK. No state writes or teleports.
var game
var ticks=0
var meters=0.0
var report={"checks":0,"errors":[],"events":{},"walk":[]}

func _initialize():
	_run.call_deferred()

func check(ok:bool,reason:String)->bool:
	report.checks+=1
	if not ok:report.errors.append(reason)
	return ok

func mark(label:String):
	var d=game.state.data
	report.events[label]={"tick":ticks,"draw":Engine.get_frames_drawn(),"zone":d.zone,"uses":d.components.sun.uses,
		"energy":snappedf(d.components.sun.values.charge,0.0001),"open":d.flags.get("aligned",false)}
	print(label," · ",ticks," · ",Engine.get_frames_drawn())

func key(code:Key,down:bool):
	var e=InputEventKey.new()
	e.keycode=code
	e.physical_keycode=code
	e.pressed=down
	Input.parse_input_event(e)
	Input.flush_buffered_events()

func wait(n:int):
	for i in n:
		await physics_frame
		ticks+=1

func use(id:String)->bool:
	if not check(game.target_id==id,"Facing "+game.target_id+" instead of "+id+" at "+str(game.player.position)):return false
	key(KEY_E,true)
	await wait(2)
	key(KEY_E,false)
	await wait(4)
	return check(game._active and not game.partition_error and game.panel=="","Use "+id+" in the playable world.")

func move(code:Key,length_m:float)->bool:
	var start=game.player.position
	key(code,true)
	await wait(roundi(length_m/3.65*60))
	key(code,false)
	await wait(10)
	var dist=game.player.position.distance_to(start)
	meters+=dist
	report.walk.append({"zone":game.state.data.zone,"key":OS.get_keycode_string(code),"meters":snappedf(dist,0.001)})
	return check(absf(dist-length_m)<0.12,"Walk "+str(length_m)+" m from "+str(start)+" to "+str(game.player.position))

func play()->bool:
	var s=game.state
	if not check(s.world.title=="The Orrery" and s.world.components.size()==2 and s.world.bindings.size()==7 and s.world.has("partition"),"Use the Orrery pack."):return false
	if not check(not s.world.components.orrery.has("tests"),"Player excludes editor tests"):return false
	if not check(not s.meets(s.world.props.daybreak.requires),"Daybreak starts locked"):return false
	mark("start")
	await wait(36)
	if not await move(KEY_W,3.5):return false
	mark("approach")
	await wait(45)
	if not await use("sun"):return false
	mark("first")
	if not check(s.data.components.sun.uses==1 and s.data.components.sun.values.charge>0.39 and not s.data.flags.aligned,"Build up the first charge"):return false
	await wait(61)
	mark("decay")
	if not check(s.data.components.sun.values.charge<0.35 and s.data.components.sun.values.charge>0.30,"Unattended charge decays"):return false
	if not await use("sun"):return false
	mark("second")
	if not check(s.data.components.sun.uses==2 and not s.data.flags.aligned and not s.meets(s.world.props.daybreak.requires),"Keep Daybreak closed after two presses"):return false
	await wait(57)
	if not await use("sun"):return false
	if not check(s.data.components.sun.uses==3 and s.data.flags.aligned and s.meets(s.world.props.daybreak.requires),"Open Daybreak on third press"):return false
	mark("aligned")
	for id in ["io","europa","amalthea"]:
		if not check(s.data.components[id].values.lit==1 and game.props[id].get_meta("grove_component_material").last.lit==1,"Signal reaches "+id+" and its instance material"):return false
	if not check(s.data.components.star.values.charge==0,"Other zone remains asleep."):return false
	await wait(68)
	mark("sidestep")
	if not await move(KEY_D,2.7):return false
	if not await move(KEY_W,6.25):return false
	mark("cross")
	await wait(32)
	if not await use("daybreak"):return false
	if not check(s.data.zone=="dawn" and s.data.goals.values()==[4],"Reach Dawn and complete the goal."):return false
	mark("dawn")
	if not check(s.data.components.star.values.charge==1 and s.data.components.star.uses==0,"Remote component wakes on arrival"):return false
	if not check(game.props.star.get_meta("grove_component_material").last.charge==1,"Destination shader uses the new state"):return false
	var origin_clock=s.data.components.sun.time
	if not await move(KEY_W,3.1):return false
	mark("arrival")
	if not check(s.data.components.sun.time==origin_clock,"Only the current zone advances"):return false
	await wait(122)
	mark("complete")
	report.pages=game.partition_stats()
	return check(report.pages.peak<=report.pages.capacity and not game.partition_error,"Resident page budget")

func _run():
	if check(str(ProjectSettings.get_setting("application/config/custom_user_dir_name","")).begins_with("GroveGames/"),"Launch with --main-pack."):
		game=load("res://main.tscn").instantiate()
		root.add_child(game)
		await wait(12)
		if check(game._active and Engine.physics_ticks_per_second==60,"60 Hz player startup"):
			await play()
	report.ticks=ticks
	report.draws=Engine.get_frames_drawn()
	report.meters=snappedf(meters,0.001)
	report.passed=report.errors.is_empty() and report.events.has("complete")
	if is_instance_valid(game):game.free()
	print("COMPONENT_WALK ",JSON.stringify(report))
	quit(int(not report.passed))
