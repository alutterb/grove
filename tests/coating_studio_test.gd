extends SceneTree
## Exercise the editor against a private project. Capture uses the same gestures.
const Studio=preload("res://addons/grove/studio.gd")
const Store=preload("res://addons/grove/workspace.gd")
const Atelier=preload("res://runtime/atelier.gd")
var screen
var folder="user://material-%d-%d"%[OS.get_process_id(),Time.get_ticks_usec()]
var path=folder+"/game.json"
var checks=0
var failures=0
var capture="--capture" in OS.get_cmdline_user_args()
var events={}
var data={"commands":{},"collision":{}}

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
		for i in 8:await process_frame
	for suffix in ["",".bak",".tmp"]:
		if FileAccess.file_exists(path+suffix):DirAccess.remove_absolute(path+suffix)
	preload("res://tests/recovery_cleanup.gd").remove(path)
	check(DirAccess.remove_absolute(folder)==OK,"Cleaned project")
	check(original==FileAccess.get_sha256(Store.WORLD),"Original project unchanged")
	data.merge({"checks":checks,"failures":failures,"events":events,"draws":Engine.get_frames_drawn()})
	print("COATING_UI ",JSON.stringify(data))
	print("Surfaces and collision · %d checks, %d failures"%[checks,failures])
	quit(int(failures>0))

func choose(menu,index:int):
	menu.select(index)
	menu.item_selected.emit(index)

func turn(board,label,direction,light,zoom,duration):
	events[label]=Engine.get_frames_drawn()
	if capture:print(label," at ",events[label])
	var yaw=board.yaw
	var angle=board.coat_sweep.value
	var start=board.magnification
	var count=duration if capture else 1
	for i in count:
		var t=smoothstep(0,1,float(i+1)/count)
		board.yaw=lerpf(yaw,direction,t)
		board.magnification=lerpf(start,zoom,t)
		board.coat_sweep.value=lerpf(angle,light,t)
		board._pose(board.coat_view)
		await process_frame

func pick(menu,label):
	for i in menu.item_count:
		if menu.get_item_text(i)==label or str(menu.get_item_metadata(i))==label:
			choose(menu,i)
			return true
	return false

func show_command(text):
	screen.input.text=text
	await screen._submit()
	return screen.atelier_board

func draft(board,action):
	if not check(pick(board.coat_action,action),"Locate "+action):return false
	board.coat_try.emit_signal("pressed")
	if not check(not board.coat_trial.is_empty(),"Local trial "+action+" · "+board.notice.text):return false
	data.commands[action]=board.coat_text.text
	return true

func exercise():
	var board=await show_command("Inspect surfaces.")
	if not check(board and board.coat_page.visible and board.coat_target.item_count==1,"Empty project offers a whole-object draft"):return
	if not draft(board,"Apply material"):return
	check(board.coat_trial.mesh.surfaces.all.pattern=="oak","Starter draft contains the selected material")
	board.coat_try.emit_signal("pressed")
	check(board.coat_trial.is_empty() and screen.db.world.props.is_empty(),"Dismiss local trial without adding anything")
	board.new_button.emit_signal("pressed")
	check(board.catalog.is_visible_in_tree(),"Return to asset library")
	board.dismiss()
	# Use the built-in design unchanged. Its four repeated blades share a name.
	screen.input.text=FileAccess.get_file_as_string("res://addons/grove/patterns/orbit.txt").strip_edges()
	await screen._submit()
	if not check(not screen.pending.is_empty(),"Create Orbit preview"):return
	screen._accept()
	var first=screen.db.world.props.orbit.duplicate(true)
	var imported=first.duplicate(true)
	imported.mesh.surfaces={"all":{"pattern":"source","credit":"Studio test","source":{"albedo":"PNG_PAYLOAD"}}}
	for record in [imported,imported.mesh]:
		var summary=screen._short_value(record)
		check("PNG_PAYLOAD" not in summary and "Studio test" in summary,"Preview omits image bytes and retains source credit")
	check(imported.mesh.surfaces.all.has("source"),"Preview redaction leaves original maps intact")
	var revision=screen.db.revision
	screen.input.text="Inspect surfaces of Orbit."
	await hold("start",38)
	await screen._submit()
	board=screen.atelier_board
	if not check(board and board.coat_page.visible and board.coat_item.id=="orbit","Inspect by name"):return
	check(board.coat_target.item_count==6+first.mesh.design.parts.size(),"All palette channels and parts")
	await hold("palette",32)
	choose(board.coat_display,1)
	check(board.coat_faces.size()==36 and board.coat_edges.visible,"12 display triangles for a box")
	await hold("box",33)
	choose(board.coat_display,0)
	if not check(pick(board.coat_target,"part:blades"),"Blades available"):return
	if not draft(board,"Layer materials"):return
	check(board.coat_trial.mesh.surfaces.size()==4,"Four layered rules")
	check(board.coat_view.model.mesh.get_surface_count()==4,"Four draw surfaces")
	check(board.coat_maps.all(func(tile):return tile.texture and tile.texture.get_width()==128),"Three generated maps")
	check(board.coat_summary.text.contains("Steel"),"Part-specific recipe")
	check(first==screen.db.world.props.orbit and screen.db.revision==revision and screen.pending.is_empty(),"Trial kept separate")
	await hold("layers",44)
	await turn(board,"light",-0.35,72,1.4,48)
	await hold("grazing",34)
	board.coat_send.emit_signal("pressed")
	if not check(screen.input.text==data.commands["Layer materials"] and not screen.atelier_board,"Send to English"):return
	await hold("commands",42)
	await screen._submit()
	if not check(screen.pending and screen.pending.diff.size()==1 and FileAccess.get_sha256(path)==revision,"Review before saving"):return
	screen._follow("surface_view")
	board=screen.atelier_board
	if not check(board and board.coat_page.visible and not board.coat_draft.visible,"Read-only review"):return
	check(board.coat_summary.text.contains("Oak"),"Whole object material")
	check(board.coat_layers.get_root().get_child_count()==4,"Four named assignments")
	await hold("oak",32)
	board.coat_layers.get_root().get_child(1).select(0)
	check(board.coat_summary.text.contains("Enamel"),"Body channel material")
	await hold("enamel",31)
	pick(board.coat_target,"part:neck")
	check(board.coat_summary.text.contains("Brass"),"Named part inherits trim channel")
	await hold("brass",31)
	pick(board.coat_target,"part:blades")
	check(board.coat_summary.text.contains("Steel"),"Explicit part wins")
	await hold("steel",31)
	choose(board.coat_display,3)
	check(board.coat_view.model.mesh.get_surface_count()==1,"Bypass materials without editing them")
	await hold("base",28)
	board.dismiss()
	screen._accept()
	var coated=screen.db.world.props.orbit.duplicate(true)
	check(coated.mesh.surfaces.size()==4 and coated.mesh.design==first.mesh.design,"Saved materials preserve all geometry")
	board=await show_command("Show collision of Orbit.")
	if not check(board and board.coat_edges.visible,"Open the collision overlay directly"):return
	if not draft(board,"Fit collision  /  Near"):return
	var fit=board.coat_trial.mesh
	var faces=Atelier.collision_faces(fit)
	data.collision.near=faces.size()/3
	check(board.coat_faces==faces and board.coat_edges.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]==faces,"Exact near collision overlay")
	await hold("overlay",40)
	choose(board.coat_display,2)
	check(board.coat_shell.visible and not board.coat_view.model.visible,"Isolate collision geometry")
	await hold("shell",31)
	await turn(board,"rotate",-0.48,-30,1.0,35)
	choose(board.coat_distance,2)
	check(board.coat_view.model.mesh.get_faces().size()<faces.size() and board.coat_faces==faces,"Visual detail independent of collision")
	choose(board.coat_distance,0)
	if not draft(board,"Fit collision  /  Far"):return
	choose(board.coat_display,2)
	data.collision.far=board.coat_faces.size()/3
	check(data.collision.far<data.collision.near,"Choose a lower physical cost")
	await hold("far",36)
	if not draft(board,"Fit collision  /  Near"):return
	board.coat_send.emit_signal("pressed")
	await screen._submit()
	if not check(screen.pending and screen.pending.world.props.orbit.mesh.collision.level==2,"Fitted collision proposal"):return
	screen._accept()
	screen._asset_library("",0,{"target":"","surface":true})
	board=screen.atelier_board
	if not check(board and pick(board.coat_target,"part:blades"),"Open from Project menu"):return
	if not draft(board,"Exclude part"):return
	choose(board.coat_display,2)
	data.collision.excluded=board.coat_faces.size()/3
	check(data.collision.excluded<data.collision.near and board.coat_faces==Atelier.collision_faces(board.coat_trial.mesh),"Remove only the named physical part")
	await hold("excluded",32)
	await turn(board,"opening",-0.3,-30,1.12,34)
	board.coat_send.emit_signal("pressed")
	await hold("exclude",32)
	await screen._submit()
	if not check(screen.pending and not screen.db.world.props.orbit.mesh.collision.has("exclude"),"Pending exclusion"):return
	screen._accept()
	var accepted=screen.db.revision
	check(screen.db.world.props.orbit.mesh.collision.exclude==["blades"],"Saved exclusion")
	screen._history(true)
	check(not screen.db.world.props.orbit.mesh.collision.has("exclude"),"Undo restores collision")
	screen._history(false)
	check(screen.db.revision==accepted,"Redo exact collision")
	board=await show_command("Inspect collision of props.orbit.")
	if not check(board and board.coat_faces.size()/3==data.collision.excluded,"Saved collision overlay"):return
	await hold("saved",34)
	pick(board.coat_target,"part:blades")
	if not draft(board,"Include part"):return
	check(board.coat_faces==faces,"Restore omitted triangles")
	if not draft(board,"Box collision"):return
	check(board.coat_faces.size()==36,"Return to box")
	choose(board.coat_display,0)
	pick(board.coat_kind,"Brass")
	if not draft(board,"Custom material"):return
	check(board.coat_trial.mesh.surfaces["part:blades"].tint=="#6688cc","Editable advanced draft")
	await hold("tuning",39)
	board.coat_try.emit_signal("pressed")
	check(board.coat_summary.text.contains("Steel"),"Return to saved materials")
	if not draft(board,"Change roughness"):return
	check(board.coat_trial.mesh.surfaces["part:blades"]=={"pattern":"steel","roughness":0.3},"Selective roughness retains original steel")
	if not draft(board,"Clear material"):return
	check(board.coat_summary.text.contains("Enamel") and not board.coat_trial.mesh.surfaces.has("part:blades"),"Clearing a part reveals its channel")
	board.coat_try.emit_signal("pressed")
	await hold("finish",37)
	board.dismiss()
	var fresh=Store.new(path)
	check(fresh.open()=="" and fresh.revision==accepted and fresh.world.props.orbit.mesh.surfaces==coated.mesh.surfaces,"Reopen with all layers")
