extends SceneTree
## Exercise the same Studio actions in a throwaway project and in a recorded GL run.
const Studio=preload("res://addons/grove/studio.gd")
const Store=preload("res://addons/grove/workspace.gd")
const Atelier=preload("res://runtime/atelier.gd")
var screen
var folder="user://atelier-%d-%d"%[OS.get_process_id(),Time.get_ticks_usec()]
var path=folder+"/game.json"
var checks=0
var failures=0
var capture="--capture" in OS.get_cmdline_user_args()
var events={}
var data={}

func _init():run.call_deferred()

func check(ok:bool,label:String)->bool:
	checks+=1
	if not ok:
		failures+=1
		push_error(label)
	return ok

func hold(label:String,n:int=30):
	events[label]=Engine.get_frames_drawn()
	if capture:print(label," at ",events[label])
	for i in n if capture else 2:await process_frame

func run():
	var original=FileAccess.get_sha256(Store.WORLD)
	if not check(DirAccess.make_dir_absolute(folder)==OK,"Private test directory"):
		quit(1)
		return
	if check(Store.export_world(Store.blank(),path)=="","Empty sky"):
		screen=Studio.new()
		screen.db=Store.new(path)
		root.add_child(screen)
		screen.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		await exercise()
		screen.free()
		for i in 6:await process_frame
	for suffix in ["",".bak",".tmp"]:
		if FileAccess.file_exists(path+suffix):DirAccess.remove_absolute(path+suffix)
	preload("res://tests/recovery_cleanup.gd").remove(path)
	check(DirAccess.remove_absolute(folder)==OK,"Cleanup")
	check(original==FileAccess.get_sha256(Store.WORLD),"Never writes to the author’s game")
	data.merge({"checks":checks,"failures":failures,"events":events,"draws":Engine.get_frames_drawn()})
	print("ATELIER_UI ",JSON.stringify(data))
	print("Asset library · %d checks, %d failures"%[checks,failures])
	quit(int(failures>0))

func exercise():
	var revision=screen.db.revision
	screen.input.text="Show asset library."
	await hold("blank",32)
	await screen._submit()
	var board=screen.atelier_board
	if not check(board!=null,"Open the catalog from English"):return
	await hold("starter",48)
	check(board.starters and board.rows.size()==6 and board.cards.size()==6,"Six separate starter designs")
	check(board.portrait.frame.size.x>0 and board.portrait.frame.size.y>=135,"Detail viewport laid out")
	check(board.cards.all(func(c):return c.photo.model.mesh is ArrayMesh),"Each thumbnail contains generated geometry")
	check(not screen.db.world.props and screen.db.revision==revision,"Starter gallery is read only")
	board.cards[1].button.emit_signal("pressed")
	await hold("cabinet")
	check(board.chosen.obj.mesh.kind=="cabinets","Select furniture")
	board.cards[2].button.emit_signal("pressed")
	await hold("plant",34)
	check(board.chosen.obj.mesh.kind=="plants","Select a plant")
	board.cards[0].button.emit_signal("pressed")
	board.protect.emit_signal("pressed")
	check(screen.full_screen.visible and not screen.atelier_board and not screen.pending,"Draft closes the panel and leaves world alone")
	data["batch"]=screen.input.text
	await hold("batch",46)
	await screen._submit()
	if not check(not screen.pending.is_empty() and screen.pending.world.props.size()==12,"Twelve-object proposal"):return
	check(not screen.db.world.props and FileAccess.get_file_as_string(path).sha256_text()==revision,"No disk changes before Apply")
	screen.stage.pitch=0.51
	screen.stage.radius=9.0
	screen.stage.yaw=0.13
	screen.stage.pivot=Vector3(-0.25,0.72,-1.5)
	screen.stage._pose()
	await hold("proposal",36)
	screen._follow("asset_library")
	board=screen.atelier_board
	if not check(board!=null and board.matches.size()==12,"Review the pending assets"):return
	check(not board.kind.visible and not board.protect.visible,"No editing through a pending preview")
	await hold("preview",38)
	check(board.start==6 and board.chosen.id=="echo_12","Follow the last generated record to page two")
	board.dismiss()
	screen._accept()
	await hold("scene",32)
	check(screen.db.history.size()==1 and screen.db.world.props.size()==12,"One atomic commit")
	screen._file_command(41)
	board=screen.atelier_board
	if not check(board!=null and not board.starters,"Project menu opens the saved designs"):return
	board.back.emit_signal("pressed")
	check(board.cards.size()==6 and board.start==0 and board.chosen.id=="echo_1","Previous page and bounded views")
	await hold("library",42)
	var counts=[]
	for i in [1,2,0]:
		board.level.select(i)
		board.level.emit_signal("item_selected",i)
		var actual=board.portrait.model.mesh.get_faces().size()/3
		counts.append(actual)
		check(actual==Atelier.count(board.chosen.obj.mesh,2-i) and str(actual) in board.budget.text,"Visible triangle count matches the actual mesh")
		await hold(["near","mid","far"][i],28)
	data["detail"]={"near":counts[2],"mid":counts[0],"far":counts[1]}
	check(counts[2]>counts[0] and counts[0]>counts[1],"Distinct detail levels")
	var direction=board.portrait.camera.position
	var frames=60 if capture else 3
	await hold("orbit",3)
	for i in frames:
		var t=float(i+1)/frames
		board.yaw=0.48-1.15*sin(t*PI)
		board.magnification=1.0+0.34*sin(t*PI)
		board._pose(board.portrait)
		await process_frame
		if i==0:check(board.portrait.camera.position!=direction,"Orbit changes view")
	board._reset()
	board.hue.select(board.PALETTES.find("ember"))
	board.preset.emit_signal("pressed")
	check(screen.input.text=="Give props.echo_1 the ember palette.","Specific object ID in English")
	await hold("hue",35)
	await screen._submit()
	if not check(screen.pending.get("diff",[]).size()==1,"One targeted edit"):return
	screen._accept()
	check(screen.db.world.props.echo_1.mesh.palette=="ember" and screen.db.world.props.echo_2.mesh.palette=="lagoon","Local edit retained siblings")
	await hold("selected",42)
	screen.input.text="Inspect the asset library for Echo."
	await screen._submit()
	board=screen.atelier_board
	if not check(board!=null and board.chosen.id=="echo_1" and board.matches.size()==12,"Open at active object with filter"):return
	await hold("accent",34)
	board.protect.emit_signal("pressed")
	check(screen.input.text=="Lock the design of props.echo_1.","Draft a lock via English")
	await hold("lock",34)
	await screen._submit()
	if not check(not screen.pending.is_empty(),"Lock proposed"):return
	screen._accept()
	var locked=screen.db.world.props.echo_1.duplicate(true)
	check(locked.mesh.locked,"Design now locked")
	screen.input.text="Give the Echo collection the forest palette."
	await hold("collection",36)
	await screen._submit()
	if not check(screen.pending.get("diff",[]).size()==12,"All twelve radios receive the change"):return
	screen._accept()
	var recolored=screen.db.revision
	check(screen.db.world.props.echo_1.mesh.palette=="forest","Recolor locked design")
	check(screen.db.world.props.echo_2.mesh.palette=="forest","Unlocked members recolored")
	screen._file_command(41)
	board=screen.atelier_board
	board.back.emit_signal("pressed")
	await hold("protected",44)
	check(board.chosen.id=="echo_1" and board.protect.text=="Draft unlock" and not board.kind.visible,"Display the lock and hide palette changes")
	board.dismiss()
	screen._history(true)
	screen._file_command(41)
	board=screen.atelier_board
	board.back.emit_signal("pressed")
	await hold("undo",30)
	check(screen.db.world.props.echo_2.mesh.palette=="lagoon" and screen.db.world.props.echo_1==locked,"Undo restores only the collection revision")
	board.dismiss()
	screen._history(false)
	screen._file_command(41)
	board=screen.atelier_board
	board.back.emit_signal("pressed")
	await hold("redo",28)
	check(screen.db.revision==recolored,"Redo restores exact saved world")
	board._search("locked")
	check(board.matches.size()==1 and board.chosen.id=="echo_1","Find locked designs")
	board._search("no such asset")
	check(not board.matches and not board.chosen and not board.scroll.visible,"Empty result clears the inspector")
	board.dismiss()
	screen.input.text="Show asset library for Echo 2 at far detail."
	await screen._submit()
	board=screen.atelier_board
	if not check(board!=null and board.chosen.id=="echo_2" and board.level.selected==2,"Search and choose detail from English"):return
	board.edit.emit_signal("pressed")
	check(screen.focus.id=="echo_2" and not screen.atelier_board,"Find in scene")
	screen.input.clear()
	await hold("end",30)
	var fresh=Store.new(path)
	check(fresh.open()=="" and fresh.revision==recolored and fresh.world.props.echo_1.mesh.palette=="forest" and fresh.world.props.echo_2.mesh.palette=="forest","Reopen the saved game with selected and collection changes")
