extends SceneTree
## Boot the actual pack with --main-pack and watch one round trip from the spawn.
var record={"checks":0,"errors":[],"legs":[],"on_screen":0,"away":0,"peak_error":0.0,"saved":false,"returned":false}
func _initialize():_run.call_deferred()
func check(ok:bool,why:String)->bool:
	record.checks+=1
	if not ok:
		record.errors.append(why)
		printerr(why)
	return ok
func _run():
	var args=OS.get_cmdline_user_args()
	if args.size()!=1 or not args[0].is_absolute_path() or not ProjectSettings.get_setting("application/config/custom_user_dir_name","").begins_with("GroveGames/"):
		printerr("Supply Morning-Shift.pck and an absolute report path")
		quit(2)
		return
	var game=load("res://main.tscn").instantiate()
	root.add_child(game)
	var file="user://test-%d-%d.json"%[OS.get_process_id(),Time.get_ticks_usec()]
	var expected=[[4,4,60],[4,4,-60],[4,0,-74],[4,4,-60],[4,4,60],[4,0,74]]
	var leg=0
	var clock=Engine.get_physics_frames()
	if check(game._active and game.state.world.title=="Morning Shift" and game.stream and game.partition_stats().enabled and Engine.physics_ticks_per_second==60,"Boot partitioned district"):
		record.engine=Engine.get_version_info().string
		record.props=game.state.world.props.size()
		record.actors=game.state.world.actors.size()
		record.manifest=FileAccess.get_sha256("res://world/game.json")
		for i in 9000:
			await physics_frame
			var a=game.state.data.sim.actors.sol
			var y=a.elevation
			var xyz=Vector3(a.pos[0],y,a.pos[1])
			if game.actors.has("sol"):
				var diff=absf(game.actors.sol.position.y-y)
				record.peak_error=maxf(diff,record.peak_error)
				record.on_screen+=1
				if not check(diff<0.003,"Incorrect mounted height"):break
				if leg>=4 and y>3.9 and record.away>100:record.returned=true
			else:record.away+=1
			if a.patrol!=leg:
				var dest=expected[leg]
				if not check(xyz.distance_to(Vector3(dest[0],dest[1],dest[2]))<0.01 and a.patrol==(leg+1)%6,"Missed endpoint "+str(xyz)):break
				leg+=1
				record.legs.append([Engine.get_physics_frames()-clock,xyz.x,xyz.y,xyz.z])
				print(leg," · ",xyz)
				if leg==6:break
			if not record.saved and y>1.5 and y<2.5 and leg==0:
				if not check(game.quicksave(file)=="","Mid-stair save"):break
				for t in 18:await physics_frame
				if not check(game.state.data.sim.actors.sol.elevation>y,"Advance before reload"):break
				if not check(game.quickload(file)=="","Reload"):break
				record.saved=check(absf(game.state.data.sim.actors.sol.elevation-y)<0.001,"Height restored")
				record.restored_height=y
		record.ticks=Engine.get_physics_frames()-clock
		record.partition=game.partition_stats()
		check(record.returned and record.saved and leg==6 and not game.partition_error,"Complete round trip")
	record.passed=record.errors.is_empty()
	for suffix in ["",".bak",".tmp"]:
		if FileAccess.file_exists(file+suffix):DirAccess.remove_absolute(file+suffix)
	var out=FileAccess.open(args[0],FileAccess.WRITE)
	out.store_string(JSON.stringify(record,"\t",true,true))
	out.close()
	print("District · ",record.checks," checks · ",record.errors)
	game.free()
	quit(int(not record.passed))
