extends SceneTree
## Load beside --main-pack. No editor dependencies, direct gameplay state
## writes or player teleports. Use real-time rendering only with --render.
const WARMUP=20
const SAMPLES=120
var game
var ticks=0
var report={"passed":false,"errors":[],"events":[]}
var output=""

func _initialize():run.call_deferred()

func run():
	var args=OS.get_cmdline_user_args()
	if args.is_empty() or not args[0].is_absolute_path() or FileAccess.file_exists(args[0]):
		printerr("Choose a fresh absolute JSON report path.")
		quit(2)
		return
	output=args[0]
	report.mode="frames" if "--render" in args else "keyboard"
	report.godot=Engine.get_version_info().string
	if str(ProjectSettings.get_setting("application/config/custom_user_dir_name","")).begins_with("GroveGames/"):
		game=load("res://main.tscn").instantiate()
		root.add_child(game)
		if expect(game._active and Engine.physics_ticks_per_second==60,"Start the exported game at 60 Hz."):
			report.game=game.state.world.title
			if "--render" in args:await measure()
			else:await play("--sky" in args)
		game.free()
	else:report.errors.append("Requires a Grove export. Use --main-pack.")
	report.passed=report.errors.is_empty() and report.has("result")
	var file=FileAccess.open(output,FileAccess.WRITE)
	if not file:
		quit(2)
		return
	file.store_string(JSON.stringify(report,"  ")+"\n")
	file.close()
	print("FIRST_GAMES_PILOT ",report.get("game","")," ",report.mode," ",report.get("result","")," ",report.errors)
	quit(int(not report.passed))

func expect(ok:bool,msg:String)->bool:
	if not ok:report.errors.append(msg)
	return ok

func key(code:Key,down:bool):
	var event=InputEventKey.new()
	event.physical_keycode=code
	event.keycode=code
	event.pressed=down
	Input.parse_input_event(event)
	Input.flush_buffered_events()

func wait(n:int):
	for i in n:
		await physics_frame
		ticks+=1

func tap(code:Key):
	key(code,true)
	await wait(1)
	key(code,false)
	await wait(2)

func turn(heading:float,pitch:=0.0):
	var dx=roundi(angle_difference(game._heading,heading)*30)
	var dy=roundi((pitch-game._pitch)*48)
	var horizontal=KEY_LEFT if dx>0 else KEY_RIGHT
	var vertical=KEY_PAGEUP if dy>0 else KEY_PAGEDOWN
	if dx:key(horizontal,true)
	if dy:key(vertical,true)
	for i in maxi(absi(dx),absi(dy)):
		await wait(1)
		if i+1==absi(dx):key(horizontal,false)
		if i+1==absi(dy):key(vertical,false)
	await wait(1)

func mark(label:String):
	var p:Vector3=game.player.position
	report.events.append({"event":label,"tick":ticks,"xyz":[p.x,p.y,p.z],"target":game.target_id,"panel":game.panel})

func walk(axis:int,where:float)->bool:
	var delta=where-game.player.position[axis]
	var direction=signf(delta)
	await turn((-PI/2.0 if direction>0 else PI/2.0) if axis==0 else (PI if direction>0 else 0.0))
	key(KEY_W,true)
	for i in 480:
		if (where-game.player.position[axis])*direction<0.19:break
		await wait(1)
	key(KEY_W,false)
	await wait(10)
	return expect(absf(where-game.player.position[axis])<0.22,"Stopped short at "+str(game.player.position))

func use(id:String,actor:=false)->bool:
	var record=game.state.world.props.get(id,{})
	var model=game.actors.get(id) if actor else game.props.get(id)
	if not expect(is_instance_valid(model),"Missing "+id):return false
	var height=1.35 if actor else game._prop_aim(record)
	var ray:Vector3=model.global_position+Vector3.UP*height-game.camera.global_position
	await turn(atan2(-ray.x,-ray.z),atan2(ray.y,Vector2(ray.x,ray.z).length()))
	mark(id)
	if not expect(game.target_id==id,"Could not target "+id+" at "+str(game.player.position)):return false
	await tap(KEY_E)
	return true

func play(sky:bool):
	await wait(12)
	mark("start")
	match report.game:
		"Tin Orchard":
			if not await walk(2,6.3):return
			if not await use("drizzle"):return
			if not await use("noon"):return
			var inv=game.state.data.inventory
			if not expect(inv.get("rain")==1 and inv.get("sun")==1,"Collect both ingredients"):return
			if not await walk(2,2.5):return
			if not await use("press"):return
			if not expect(game.panel=="exchange","Open recipe"):return
			await tap(KEY_1)
			mark("craft")
			inv=game.state.data.inventory
			if not expect(inv.get("pear")==1 and not inv.get("rain",0) and not inv.get("sun",0),"Craft one Pear"):return
			await tap(KEY_ESCAPE)
			if not await walk(2,-1.3):return
			if not await use("heart"):return
			if not expect(game.state.data.flags.get("singing",false) and game.panel=="note","Harvest completed"):return
			report.result="singing"
		"Paper Moon":
			if not await walk(2,4.0):return
			if not await use("orla",true):return
			if not expect(game.panel=="dialogue" and game.hud.choice_indices.size()==2,"Two open choices"):return
			await tap(KEY_2 if sky else KEY_1)
			var branch="sky" if sky else "home"
			if not expect(game.state.data.quests.get("post")==branch and game.state.data.talk==("stars" if sky else "window"),"Choose "+branch):return
			mark(branch)
			await tap(KEY_E)
			if not await use("orla",true):return
			if not expect(game.hud.choice_indices.size()==1,"Original choice stays final"):return
			await tap(KEY_1)
			if not expect(game.state.data.talk==("stars" if sky else "window"),"Follow-up remembers "+branch):return
			report.result=branch
		"Bell Sprint":
			if not await use("go"):return
			if not expect(game.state.data.timers.ring.phase=="active","Clock started"):return
			await wait(850)
			mark("expired")
			if not expect(game.state.data.flags.get("late",false),"Clock expired"):return
			if not await use("retry"):return
			if not expect(game.state.data.timers.ring.phase=="active" and not game.state.data.flags.late,"Restart resets late flag"):return
			var start=ticks
			if not await walk(2,-3):return
			mark("turn")
			if not expect(absf(game.player.position.y-4)<0.1,"Climb to deck"):return
			if not await walk(0,14.5):return
			if not await use("bell"):return
			report.retry_seconds=(ticks-start)/60.0
			if not expect(game.state.data.flags.get("winner",false) and game.panel=="note" and game.state.data.timers.ring.phase=="complete","Finish before deadline"):return
			report.result="winner"
		_:report.errors.append("Choose one of the three first games.")
	mark("finish")

func percentile(ordered:Array,fraction:float)->float:
	return ordered[ceili(fraction*ordered.size())-1]/1000.0

func measure():
	if not expect(DisplayServer.get_name()!="headless","Use a desktop display for frame samples."):return
	report.gpu=RenderingServer.get_video_adapter_name()
	report.renderer=RenderingServer.get_current_rendering_method()
	report.viewport=[root.size.x,root.size.y]
	report.warmup_frames=WARMUP
	report.samples=SAMPLES
	for i in WARMUP:await RenderingServer.frame_post_draw
	var times=[]
	var start=Time.get_ticks_usec()
	var last=start
	var frames=Engine.get_frames_drawn()
	for i in SAMPLES:
		# Gentle left/right sweep. Physics input stays live with variable frame time.
		if i%30==0:key(KEY_LEFT,true)
		if i%30==4:key(KEY_LEFT,false)
		if i%30==15:key(KEY_RIGHT,true)
		if i%30==19:key(KEY_RIGHT,false)
		await RenderingServer.frame_post_draw
		var now=Time.get_ticks_usec()
		times.append(now-last)
		last=now
	report.draws=Engine.get_frames_drawn()-frames
	report.frame_us=times.duplicate()
	report.fps=SAMPLES*1000000.0/(last-start)
	times.sort()
	report.p50_ms=percentile(times,0.50)
	report.p95_ms=percentile(times,0.95)
	report.p99_ms=percentile(times,0.99)
	report.max_ms=times.back()/1000.0
	report.godot_static_peak_bytes=OS.get_static_memory_peak_usage()
	report.godot_static_bytes=OS.get_static_memory_usage()
	if FileAccess.file_exists("/proc/self/status"):
		var status=FileAccess.open("/proc/self/status",FileAccess.READ)
		if status:
			while not status.eof_reached():
				var line=status.get_line().replace("\t"," ")
				if line.begins_with("VmRSS:"):report.linux_rss_kib=int(line.split(" ",false)[1])
				if line.begins_with("VmHWM:"):report.linux_peak_rss_kib=int(line.split(" ",false)[1])
			status.close()
	if not expect(report.draws>=SAMPLES and game._active,"Rendered frames with a live player"):return
	report.result="sampled"
	if "--capture" in OS.get_cmdline_user_args():
		var image_path=output.get_basename()+".png"
		if not expect(not FileAccess.file_exists(image_path),"Choose a fresh screenshot path."):return
		expect(root.get_texture().get_image().save_png(image_path)==OK,"Save the final frame")
