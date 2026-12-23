extends SceneTree
## Studio review and play against a disposable partitioned project.
## Pass -- --capture when using --write-movie with --fixed-fps 20.
const Studio=preload("res://addons/grove/studio.gd")
const Store=preload("res://addons/grove/workspace.gd")
const Brief=preload("res://addons/grove/brief.gd")
const Game=preload("res://runtime/game.gd")
var scratch="user://glaze-%d-%d"%[OS.get_process_id(),Time.get_ticks_usec()]
var path=scratch.path_join("game.json")
var desk
var game
var frames=0
var capture="--capture" in OS.get_cmdline_user_args()
var checks=0
var failures=0
var events={}
var meter={}

func check(ok:bool,why:String)->bool:
	checks+=1
	if not ok:
		failures+=1
		push_error(why+(" · "+desk.note.text if is_instance_valid(desk) else ""))
	return ok

func mark(tag:String):
	events[tag]=frames
	print(tag," at ",frames)

func tick(n:int):
	for i in (n if capture else mini(3,n)):
		await process_frame
		frames+=1

func settle(service,tag:String):
	await tick(3)
	for i in 1800:
		if service.stats().pending==0: break
		OS.delay_msec(2)
		await tick(1)
	var stat=service.stats()
	check(stat.errors==0 and stat.pending==0 and stat.peak_bytes<=stat.budget_bytes and stat.peak_uploads<=1,tag+" · stage ready within limits")
	meter[tag]=[stat.bound,stat.resident,stat.denied,stat.resident_bytes,stat.budget_bytes]

func purge(folder:String):
	for file in DirAccess.get_files_at(folder): DirAccess.remove_absolute(folder.path_join(file))
	for child in DirAccess.get_directories_at(folder): purge(folder.path_join(child))
	DirAccess.remove_absolute(folder)

func _init(): run.call_deferred()

func run():
	DirAccess.make_dir_recursive_absolute(scratch)
	Store.export_world(Store.blank(),path)
	desk=Studio.new()
	desk.db=Store.new(path)
	root.add_child(desk)
	desk.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	await tick(4)
	await trial()
	if is_instance_valid(desk):desk.free()
	if is_instance_valid(game):game.free()
	await process_frame
	purge(scratch)
	print("TEXTURE_UI ",JSON.stringify({"checks":checks,"failures":failures,"events":events,"draws":Engine.get_frames_drawn(),"meter":meter}))
	print("Texture studio · %d checks, %d failures"%[checks,failures])
	quit(int(failures>0))

func say(words:String,before:=34):
	desk.input.text=words
	desk.input.emit_signal("text_changed")
	await tick(before)
	desk._submit()
	await tick(3)

func pose(angle:float):
	desk.stage.pivot=Vector3(0,1.13,0)
	desk.stage.radius=5.25
	desk.stage.yaw=angle
	desk.stage.pitch=0.105
	desk.stage._pose()

func orbit(begin:float,end:float,n:int):
	for i in (n if capture else 2):
		pose(lerpf(begin,end,smoothstep(0,1,i/float(n-1 if capture else 1))))
		await tick(1)

func trial():
	desk._file_command(36)
	check("Streaming off" in desk.info.get_parsed_text() and not desk.texture_meter.visible,"sky remains empty")
	mark("review")
	var compiled=Brief.compile(FileAccess.get_file_as_string("res://examples/glaze_study.brief.txt"),Store.blank())
	desk._preview(compiled.world,{},[],true)
	if not check(desk.pending.get("world",{}).get("title")=="Glaze Study" and desk.db.world.props.is_empty(),"review sample before applying"):return
	pose(-0.31)
	await settle(desk.stage.textures,"review")
	await orbit(-0.31,0,50)
	desk._accept()
	if not check(desk.db.world.has("textures"),"apply sample"):return
	var first=desk.db.revision
	mark("inspect")
	await say("Show texture atlas.")
	await settle(desk.stage.textures,"initial")
	var panel=desk.texture_meter
	panel.refresh()
	check(panel.visible and desk.heading.text=="TEXTURE ATLAS" and "5 unique tiles" in desk.info.get_parsed_text(),"read-only project inventory")
	check(first==desk.db.revision and not desk.pending and meter.initial.slice(0,3)==[9,4,0],"shared initial layers")
	check(panel.bar.value==meter.initial[3] and not panel.pressure.visible,"live meter")
	await orbit(0,0.26,57)
	mark("limit")
	await say("Set the texture budget to 384 KiB.",42)
	if not check(desk.pending.get("world",{}).get("textures",{}).get("budget_kib")==384,"preview tighter limit"):return
	check("keep existing saves" in desk.info.get_parsed_text(),"storage-only revision")
	desk._follow("texture_atlas")
	await settle(desk.stage.textures,"limited")
	panel.refresh()
	check(panel.pressure.visible and meter.limited[1]==2 and meter.limited[2]==2,"nearest two recipes fit")
	check(desk.db.revision==first,"pending settings isolated")
	mark("defer")
	await orbit(0.26,0,50)
	desk._accept()
	mark("reduce")
	await say("Set texture resolution to 64 pixels.",40)
	desk._follow("texture_atlas")
	await settle(desk.stage.textures,"reduced")
	panel.refresh()
	check(not panel.pressure.visible and meter.reduced.slice(0,3)==[9,4,0] and meter.reduced[3]<meter.limited[3],"smaller tiles fit all visible props")
	mark("fit")
	await orbit(0,-0.20,56)
	desk._accept()
	desk._history(true)
	check(desk.db.world.textures.size==128 and desk.db.world.textures.budget_kib==384,"undo only size")
	desk._history(false)
	check(desk.db.world.textures.size==64,"redo size")
	mark("restore")
	await say("Set the texture budget to 1 MiB.\nSet texture resolution to 128 pixels.",38)
	if not check(not desk.pending.is_empty(),"paired edit"):return
	desk._accept()
	desk._file_command(36)
	await settle(desk.stage.textures,"restored")
	check(meter.restored.slice(0,3)==[9,4,0],"restored resolution")
	await orbit(-0.20,0,44)
	desk.free()
	mark("play")
	game=Game.new()
	game._world_path=path
	game.save_prefix=scratch.path_join("game-")
	root.add_child(game)
	await tick(8)
	if not check(game._active and game.texture_stream!=null,"boot a partitioned world"):return
	await settle(game.texture_stream,"blue")
	var blue=game.texture_stream.status("bloom")
	check(blue and blue==game.texture_stream.status("echo"),"bottle and vase share a slot")
	check(game.hud.texture_status.get("enabled",false),"runtime monitor")
	mark("blue")
	await tick(86)
	if not check(game.target_id=="bloom","vase in reach"):return
	for pressed in [true,false]:
		var e=InputEventKey.new()
		e.keycode=KEY_E
		e.physical_keycode=KEY_E
		e.pressed=pressed
		Input.parse_input_event(e)
		Input.flush_buffered_events()
		await physics_frame
		await tick(1)
	await settle(game.texture_stream,"brass")
	check(game.state.data.flags.get("fired",false) and game.texture_stream.status("bloom").get("key")==Game.TextureStream.Tile.key(game.state.world.props.bloom.finish.when.finish,128),"vase changes to brass")
	check(game.texture_stream.status("echo")==blue and meter.brass.slice(0,3)==[9,5,0],"bottle retains old layer")
	mark("brass")
	await tick(100)
