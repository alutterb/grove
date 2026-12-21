extends SceneTree
## Disposable studio. Append -- --capture /absolute/directory with a real GL display.
const Studio=preload("res://addons/grove/studio.gd")
const Store=preload("res://addons/grove/workspace.gd")
var folder="user://floor-%d-%d"%[OS.get_process_id(),Time.get_ticks_usec()]
var file=folder+"/game.json"
var screen
var checks=0
var failures=0
var capture=""

func _init():run.call_deferred()

func check(ok:bool,label:String)->bool:
	checks+=1
	if not ok:
		failures+=1
		push_error(label)
	return ok

func hold(label:String):
	for i in 6 if capture else 3:await process_frame
	var panel=screen.level_board
	if panel:
		check(panel.frame.size.x<=screen.size.x and panel.frame.size.y<=screen.size.y,"Panel bounds "+label+" "+str(panel.frame.size))
	if capture:
		await RenderingServer.frame_post_draw
		check(root.get_texture().get_image().save_png(capture.path_join(label+".png"))==OK,"Save image "+label)
		print("Captured ",label)

func run():
	var args=OS.get_cmdline_user_args()
	if "--capture" in args:capture=args[args.find("--capture")+1]
	var original=FileAccess.get_sha256(Store.WORLD)
	if not check(DirAccess.make_dir_absolute(folder)==OK,"Private directory"):
		quit(1)
		return
	if check(Store.export_world(Store.blank(),file)=="","Start empty"):
		screen=Studio.new()
		screen.db=Store.new(file)
		root.add_child(screen)
		screen.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		await exercise()
		screen.free()
		Studio.Finish._cache.clear()
		Studio.Finish._pixels=0
		for i in 8:await process_frame
	for part in DirAccess.get_files_at(file+".parts"):DirAccess.remove_absolute((file+".parts").path_join(part))
	if DirAccess.dir_exists_absolute(file+".parts"):DirAccess.remove_absolute(file+".parts")
	for part in DirAccess.get_files_at(folder):DirAccess.remove_absolute(folder.path_join(part))
	preload("res://tests/recovery_cleanup.gd").remove(file)
	check(DirAccess.remove_absolute(folder)==OK,"Cleaned project")
	check(original==FileAccess.get_sha256(Store.WORLD),"Original project unchanged")
	print("Floor inspector · %d checks, %d failures"%[checks,failures])
	quit(1 if failures else 0)

func submit(text:String):
	screen.input.text=text
	screen._submit()

func exercise():
	await process_frame
	submit("Inspect floors.")
	if not check(screen.level_board!=null,"Open an empty floor inspector"):return
	check(screen.level_board.entries.is_empty(),"Blank scene")
	screen.level_board.dismiss()
	submit("Open the Tides example.")
	if not check(not screen.pending.is_empty(),"Tides draft "+screen.info.get_parsed_text().left(200)):return
	screen.floors_button.pressed.emit()
	var b=screen.level_board
	if not check(b!=null,"Floor preview"):return
	check(not b.edit.get_parent().visible,"Read-only proposal")
	check(b.stage.limited,"Respect preview window")
	check(b.stage.handles["props.pearl"].node.position.y==4,"Elevated object")
	check(b.stage.handles["props.archive"].node.position.y==0,"Ground structure")
	check(b.stage.handles["props.observatory"].node.position.y==4,"Stacked structure")
	check(b.heights==[0.0,4.0],"Floor heights")
	b.select("crossing")
	await hold("tides")
	b.select("steps")
	b.frame_selected()
	check(b.support.text.contains("Sunrise"),"Stairs end at Sunrise · "+b.support.text)
	await hold("steps")
	b.dismiss()
	screen._accept()
	if not check(screen.db.world.title=="Tides","Accept sample"):return
	submit("Show floor plan at 4 meters.")
	b=screen.level_board
	if not check(b!=null and b.stage.plan_view and b.slice_y==4,"Natural-language plan and height"):return
	b.select("observatory")
	check(not b.stage.handles["props.archive"].node.visible,"Lower room hidden")
	check(b.stage.handles["props.steps"].node.visible,"Connected stair visible")
	check(b.stage.camera.projection==Camera3D.PROJECTION_ORTHOGONAL,"Orthographic plan")
	await hold("upper")
	b.isolate(0)
	b.set_plan(false)
	b.select("archive")
	b.frame_selected()
	check(not b.stage.handles["props.observatory"].node.visible,"Upper room hidden")
	check(b.faces.any(func(face):return not face[0].visible),"Cutaway")
	b._toggle_faces()
	check(b.faces.all(func(face):return face[0].visible),"Restore walls")
	b._toggle_faces()
	await hold("archive")
	b.edit.text="Resize it to 2 by 2."
	b.preview()
	check(screen.pending.world.props.archive.level.width==2,"Preview small room")
	screen._discard()
	b.suggest()
	b.preview()
	if not check(not screen.pending.is_empty(),"English edit · "+b.hint.text):return
	check(screen.pending.world.props.archive.level.style=="lodge" and screen.db.world.props.archive.level.style!="lodge","Staged only")
	b.frame_selected()
	await hold("lodge")
	b.dismiss()
	screen._discard()
	check(screen.db.world.props.archive.level.style=="studio","Discarded edit")
	screen._file_command(49)
	b=screen.level_board
	b.select("pearl")
	b.edit.text="Set the elevation of it to 5."
	b.preview()
	if not check(not screen.pending.is_empty(),"Set a prop elevation"):return
	check(b.stage.handles["props.pearl"].node.position.y==5,"Updated elevation")
	b.reveal()
	check(screen.focus.id=="pearl","Select in scene")
	screen._discard()
	submit("Open the Kiln example.")
	if not check(not screen.pending.is_empty(),"Kiln draft"):return
	screen._floors()
	b=screen.level_board
	b.select("ramp")
	b.swap_axis()
	await hold("kiln")
	b.switch_zone("foundry")
	b.select("slide")
	check("ramp" not in b.entries and "slide" in b.entries,"Scene switching")
	await hold("foundry")
	b.dismiss()
	screen._discard()
	screen._file_command(0)
	screen._accept()
	submit('Call the game "Beacon".\nBuild a five-story lodge building named Beacon at (0, 0).')
	if not check(not screen.pending.is_empty(),"Five-story building"):return
	screen._floors()
	b=screen.level_board
	b.select("beacon_3")
	check(b.heights.size()==5,"Five story heights")
	await hold("tower")
	b._toggle_faces()
	b.stage.yaw=0.82
	b.stage.pitch=0.36
	b.stage._pose()
	await hold("orbit")
	b.dismiss()
	screen._discard()
