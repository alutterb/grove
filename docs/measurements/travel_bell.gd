extends SceneTree
## Play the street-level objective using ordinary keys in the exported game.
var game
var ticks=0
var report={"events":{},"keys":[],"checks":0,"errors":[],"airborne_ticks":0}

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
	report.passed=report.errors.is_empty() and report.events.has("finish")
	var f=FileAccess.open(args[0],FileAccess.WRITE)
	if not f:
		quit(2)
		return
	f.store_string(JSON.stringify(report,"  ")+"\n")
	f.close()
	print("TRAVEL_BELL ",report)
	quit(int(not report.passed))

func key(code:Key,down:bool):
	var e=InputEventKey.new()
	e.physical_keycode=code
	e.keycode=code
	e.pressed=down
	Input.parse_input_event(e)
	Input.flush_buffered_events()
	report.keys.append([ticks,OS.get_keycode_string(code),down])

func wait(n:int):
	for i in n:
		await physics_frame
		ticks+=1
		if ticks>12 and not game.player.is_on_floor():report.airborne_ticks+=1

func walk(code:Key,axis:int,destination:float):
	var direction=signf(destination-game.player.position[axis])
	key(code,true)
	for i in 480:
		if (destination-game.player.position[axis])*direction<0.19:break
		await wait(1)
	key(code,false)
	await wait(10)
	check(absf(destination-game.player.position[axis])<0.18,"Walk to %.2f, stopped at %s"%[destination,game.player.position])

func mark(label:String):
	var p:Vector3=game.player.position
	report.events[label]={"tick":ticks,"panel":game.panel,"target":game.target_id,"goals":game.state.data.goals.duplicate(),"xyz":[p.x,p.y,p.z]}

func exercise():
	if not check(str(ProjectSettings.get_setting("application/config/custom_user_dir_name","")).begins_with("GroveGames/"),"Launch with --main-pack."):return
	game=load("res://main.tscn").instantiate()
	root.add_child(game)
	await wait(12)
	if not check(game._active and Engine.physics_ticks_per_second==60,"60 Hz game"):return
	report.title=game.state.world.title
	if not check(report.title=="Lantern Exchange" and game.sim!=null,"Lantern Exchange simulation"):return
	mark("start")
	await walk(KEY_D,0,1.1)
	await walk(KEY_W,2,0)
	mark("underpass")
	await walk(KEY_W,2,-10)
	await walk(KEY_A,0,0)
	mark("bell")
	if not check(game.target_id=="bell" and game.target_table=="props","Gold vase in reach"):return
	key(KEY_E,true)
	await wait(3)
	key(KEY_E,false)
	await wait(9)
	mark("finish")
	check(report.airborne_ticks==0,"Continuous floor contact")
	check(game.state.data.goals.values()==[1],"Bell objective complete")
	check(game._active and not game.partition_error and game.panel=="note" and game._log_entry=="Two lights crossed without ever meeting.","Bell displays the ending")
