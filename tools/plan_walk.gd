extends "res://tools/walkthrough.gd"
## Child process for a single in-memory candidate. No designer-supplied
## paths or program arguments. All movement is inherited keyboard input.
var folder=""

func _run():
	var args=OS.get_cmdline_user_args()
	if args.size()!=1 or not RegEx.create_from_string("^[0-9a-f]{32}$").search(args[0]):
		quit(2)
		return
	var nonce=args[0]
	folder="user://grove-play-"+nonce
	if DirAccess.open("user://").is_link(folder.get_file()) or FileAccess.file_exists(folder+"/report.bin"):
		quit(2)
		return
	var request=FileAccess.open(folder+"/request.bin",FileAccess.READ)
	if not request or request.get_length()>512*1024*1024:
		quit(2)
		return
	var packet=request.get_var(false)
	request.close()
	if not packet is Dictionary or not packet.get("world") is Dictionary or not packet.get("objective") is String or not packet.get("seconds") is int:
		quit(2)
		return
	var result
	if packet.get("route",[]):result=await _walk_levels(packet.world,packet.route,packet.seconds)
	else:result=await exercise(packet.world,"Complete %s within %d seconds"%[packet.objective,packet.seconds])
	result.nonce=nonce
	var f=FileAccess.open(folder+"/report.bin",FileAccess.WRITE)
	if not f or not f.store_var(result,false):
		quit(2)
		return
	f.close()
	quit(0 if result.get("passed",false) else 1)

func _spawn(w:Dictionary)->String:
	# Keep all temporary pages and saves inside the caller's folder so that
	# cancellation can reclaim them even when the child exits abruptly.
	var path=folder+"/world.json"
	var issue=Store.export_world(w,path)
	if issue: return issue
	game=Game.new()
	game._world_path=path
	game.save_prefix=folder+"/save_"
	root.add_child(game)
	if not game._active or not game.player: return "Could not boot the draft."
	query=PhysicsShapeQueryParameters3D.new()
	var capsule=CapsuleShape3D.new()
	capsule.radius=0.43
	capsule.height=1.78
	query.shape=capsule
	query.exclude=[game.player.get_rid()]
	space=game.get_world_3d().direct_space_state
	return ""

func _pose()->Dictionary:
	var pose=_record()
	pose.y=snappedf(game.player.position.y,0.001)
	pose.floor=game.player.is_on_floor()
	return pose

func _walk_levels(w:Dictionary,stops:Array,seconds:int)->Dictionary:
	var check=Store.verify(w)
	if check.has("error"):return check
	if Engine.physics_ticks_per_second!=HZ:return {"error":"Use 60 physics ticks per second."}
	var result={"format":1,"engine":Engine.get_version_info().string,"world_hash":Store.encode(w).sha256_text(),"instruction":"walk","objective":"walk","actions":stops}
	budget=seconds*HZ
	failure=_spawn(w)
	for frame in 12:await _tick()
	for stop in stops:
		if failure:break
		var event={"action":stop,"start":_pose()}
		var aim=Vector2(stop.x,stop.z)
		var last=_feet()
		var stagnant=0
		if aim.distance_to(last)>0.2:
			await _turn(aim,Game.EYE+stop.y-game.ground(aim))
			_key(KEY_UP,true)
			while not failure and stagnant<45:
				var gap=aim-_feet()
				if gap.length()<0.21:break
				var turn=angle_difference(game._heading,atan2(-gap.x,-gap.y))
				_key(KEY_LEFT,turn>0.019)
				_key(KEY_RIGHT,turn< -0.019)
				await _tick()
				stagnant=stagnant+1 if last.distance_to(_feet())<0.004 else 0
				last=_feet()
			_release()
		for i in 12:await _tick()
		event.end=_pose()
		events.append(event)
		if not failure and (event.end.zone!=w.start or not preload("res://addons/grove/level_walk.gd").reached(stop,event.end)):
			failure="Stopped short or reached the wrong floor at %s. Expected %.2f m, reached (%.2f, %.2f) at %.2f m."%[stop.name,stop.y,event.end.x,event.end.z,event.end.y]
		if not failure:legs+=1
	_shutdown()
	await process_frame
	result.merge({"passed":failure=="","reason":failure,"events":events,"ticks":ticks,"meters":snappedf(meters,0.001),"shape_queries":0,"legs":legs,"turn_ticks":turns,"inputs":trace})
	result.signature=JSON.stringify([result.passed,failure,events,trace]).sha256_text()
	return result
