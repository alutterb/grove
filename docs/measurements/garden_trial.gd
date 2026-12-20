extends SceneTree
## Build a private game from its English source or drive it from the packed runtime.
## The player follows real keyboard input, with no edits to position or game state.
var game
var report={"errors":[],"checks":0,"events":{}}
var ticks=0
func _initialize():start.call_deferred()
func check(ok:bool,msg:String)->bool:
	report.checks+=1
	if not ok:report.errors.append(msg)
	return ok
func start():
	var args=OS.get_cmdline_user_args()
	if "--build" in args:
		if check(args.size()==2 and args[1].is_absolute_path() and DirAccess.dir_exists_absolute(args[1]),"Supply --build and an absolute path to an empty directory."):
			build(args[1])
	else:await play()
	if is_instance_valid(game):game.free()
	report.passed=report.errors.is_empty()
	print("GARDEN ",JSON.stringify(report))
	quit(int(not report.passed))
func build(folder):
	var English=load("res://addons/grove/english.gd")
	var Store=load("res://addons/grove/workspace.gd")
	var Pack=load("res://addons/grove/pack.gd")
	var path="res://examples/components/garden.txt"
	for name in ["Borrowed-Sun.json","Borrowed-Sun.pck"]:
		if not check(not FileAccess.file_exists(folder.path_join(name)),"Choose a new folder before building."):return
	report.probe_sha256=FileAccess.get_sha256("res://docs/measurements/garden_trial.gd")
	var w=Store.blank()
	var plan=English.plan(FileAccess.get_file_as_string(path),w,{})
	if not check(not plan.has("error"),plan.get("error","")):return
	var done=Store.apply(w,plan)
	if not check(done.has("world"),done.get("error","")):return
	w=done.world
	report.props=w.props.size()
	report.flowers=w.bindings.size()
	report.ops=plan.ops.size()
	check(w.components.size()==1 and w.bindings.size()==7,"One definition, seven flowers")
	var program=load("res://runtime/components.gd").compile_component(w.components.daydream)
	if not check(not program.has("error"),program.get("error","")):return
	report.script_sha256=program.source.sha256_text()
	report.shader_sha256=program.shader.sha256_text()
	var proof=load("res://runtime/components.gd").test_component(w.components.daydream,program)
	report.tests=proof.checks
	check(proof.passed and proof.checks==6,"All six English expectations pass")
	var changed=English.plan("Tune rate on Peony to 0.15.",w,{})
	var proposal=Store.apply(w,changed)
	if not check(proposal.has("world"),proposal.get("error","")):return
	var expected=w.duplicate(true)
	expected.bindings.peony.params.rate=0.15
	check(proposal.world==expected and w.bindings.peony.params.rate==0.77,"Tuning one instance changes only that flower")
	var bad=English.plan("For Daydream set tick bloom = 0.",w,{})
	var rejected=Store.apply(w,bad)
	check(rejected.has("error"),"Reject a regression against the saved tests")
	report.regression=rejected.get("error","")
	var json=folder+"/Borrowed-Sun.json"
	var pack=folder+"/Borrowed-Sun.pck"
	var err=Store.export_world(w,json)
	if not check(err=="",err):return
	var read=Store.read_world(json)
	if not check(read.has("world"),read.get("error","Reopen")):return
	if not check(read.world==Store.parse(Store.encode(w)),"Reopened records match the serialized design"):return
	err=Pack.build(read.world,pack)
	if not check(err=="",err):return
	report.source_sha256=FileAccess.get_sha256(path)
	report.json_sha256=FileAccess.get_sha256(json)
	report.pack_sha256=FileAccess.get_sha256(pack)

func mark(label:String):
	var d=game.state.data
	var blooms={}
	for id in d.components:blooms[id]=snappedf(d.components[id].values.bloom,0.001)
	report.events[label]={"draw":Engine.get_frames_drawn(),"tick":ticks,"target":game.target_id,"flags":d.flags.duplicate(),"position":d.pos.duplicate(),"bloom":blooms,"moon":snappedf(d.components.honey.values.moon,0.001)}
	print("MARK ",label," ",Engine.get_frames_drawn()," ",game.target_id," ",blooms," ",d.flags)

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
func hold(code:Key,n:int,delay:int):
	key(code,true)
	await wait(n)
	key(code,false)
	await wait(delay)
func play():
	if not check(str(ProjectSettings.get_setting("application/config/custom_user_dir_name","")).begins_with("GroveGames/"),"Run the standalone pack."):return
	game=load("res://main.tscn").instantiate()
	game.save_prefix="user://garden-trial-%d-"%Time.get_ticks_usec()
	root.add_child(game)
	await wait(10)
	if not check(game._active and game.state.world.title=="Borrowed Sun" and game.props.has("honey"),"Borrowed Sun launch"):return
	report.world=game.state._world_hash
	mark("arrival")
	await wait(45)
	await hold(KEY_W,69,10)
	mark("approach")
	await wait(99)
	mark("bloom")
	await hold(KEY_E,3,45)
	mark("pollinate")
	await hold(KEY_S,36,42)
	mark("unfold")
	await wait(117)
	mark("full")
	await hold(KEY_W,38,9)
	await hold(KEY_D,35,16)
	mark("neighbor")
	await hold(KEY_E,3,63)
	mark("sun")
	await hold(KEY_A,35,5)
	await hold(KEY_S,52,42)
	mark("finish")
	report.ticks=ticks
	report.frames=Engine.get_frames_drawn()
	var e=report.events
	check(e.arrival.bloom.values().max()==0.0,"Start dormant")
	check(e.approach.bloom.honey>0.0 and e.approach.bloom.honey<1.0,"Proximity grows the nearest flower")
	check(e.bloom.bloom.honey==1.0 and e.bloom.target=="honey","First bloom at the keyboard target")
	for id in e.bloom.bloom:
		if id!="honey":check(e.bloom.bloom[id]==0.0,"Still dormant "+id)
	check(e.pollinate.flags.get("moonlight")==true and e.pollinate.flags.get("pollinated")==true,"Full bloom shares pollen")
	check(e.pollinate.bloom.peony>e.pollinate.bloom.larkspur and e.pollinate.bloom.larkspur>0 and e.pollinate.bloom.papaya==0,"Per-flower delay")
	check(e.unfold.position[1]>3.55 and e.unfold.bloom.papaya>0.0,"Pollen reaches a distant flower")
	check(e.full.bloom.values().min()==1.0 and e.full.moon>0.99,"Entire garden awake")
	check(e.neighbor.target=="larkspur","Choose a different plant")
	check(e.sun.flags.get("moonlight")==false and e.sun.moon<0.05,"Larkspur changes the light on Honey")
	check(e.finish.flags.get("pollinated")==true and e.finish.bloom.values().min()==1.0,"Shared pollen remains after changing the light")
	check(game.state.data.components.honey.uses==1 and game.state.data.components.larkspur.uses==1,"Two separate visits")
	check(game.panel=="" and game.state.component_error=="" and game.partition_error=="","No runtime errors")
	for id in game.state.data.components:
		check(game.props[id].has_meta("grove_component_material"),"Live material on "+id)
