extends SceneTree
## Exercise the editor against a private project. Capture uses the same gestures.
const Studio=preload("res://addons/grove/studio.gd")
const Store=preload("res://addons/grove/workspace.gd")
const Atelier=preload("res://runtime/atelier.gd")
var screen
var folder="user://assembly-%d-%d"%[OS.get_process_id(),Time.get_ticks_usec()]
var path=folder+"/game.json"
var checks=0
var failures=0
var capture="--capture" in OS.get_cmdline_user_args()
var events={}
var data={"designs":{},"detail":{}}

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
	print("ASSEMBLY_UI ",JSON.stringify(data))
	print("Design workshop · %d checks, %d failures"%[checks,failures])
	quit(int(failures>0))

func choose(menu,index:int):
	menu.select(index)
	menu.item_selected.emit(index)

func action(board,label):
	for i in board.part_action.item_count:
		if board.part_action.get_item_text(i)==label:
			choose(board.part_action,i)
			return true
	return false

func select_part(board,label):
	for item in board.part_list.get_root().get_children():
		if item.get_text(0)==label:
			item.select(0)
			board.part_list.scroll_to_item(item,true)
			return true
	return false

func exercise():
	var revision=screen.db.revision
	screen.input.text="Open the design workshop."
	await hold("blank",34)
	await screen._submit()
	var board=screen.atelier_board
	if not check(board!=null and board.workshop.visible and board.sample_menu.item_count==7,"Open seven starter designs"):return
	for i in board.sample_menu.item_count:
		choose(board.sample_menu,i)
		var name=board.sample_menu.get_item_metadata(i)
		var mesh=board.chosen.obj.mesh
		var parts=mesh.design.parts
		var pieces=0
		for part in parts:pieces+=int(part.get("copies",1))
		check(mesh.design.title.to_lower()==("token" if name=="simple" else name),"Correct design "+name)
		check(board.part_list.get_root().get_child_count()==parts.size(),"Named parts in "+name)
		check(board.portrait.model.mesh.get_faces().size()==Atelier.count(mesh)*3,"Triangle count in "+name)
		data.designs[name]={"parts":parts.size(),"pieces":pieces,"triangles":Atelier.count(mesh),"source":board.command_base.sha256_text()}
		await hold(name,38 if i==0 else 28)
	check(screen.db.revision==revision and not screen.db.world.props and not screen.pending,"Browsing is private")
	choose(board.sample_menu,0)
	board.part_send.emit_signal("pressed")
	check(not screen.atelier_board and screen.provider.selected==0 and screen.input.text.sha256_text()==data.designs.orbit.source,"All recipe lines drafted in English")
	await hold("instructions",44)
	await screen._submit()
	if not check(screen.pending.get("world",{}).get("props",{}).has("orbit"),"Orbit preview available"):return
	check(FileAccess.get_sha256(path)==revision,"Preview has no side effects on disk")
	await hold("preview",38)
	screen._follow("part_workshop")
	board=screen.atelier_board
	if not check(board!=null and board.workshop.visible and not board.part_guide.visible,"Read-only inspection of pending proposal"):return
	board.dismiss()
	screen._accept()
	if not check(screen.db.world.props.size()==1 and screen.db.history.size()==1,"One commit creates the design"):return
	var first=screen.db.world.props.orbit.duplicate(true)
	screen.input.text="Show parts of Orbit."
	await hold("saved",34)
	await screen._submit()
	board=screen.atelier_board
	if not check(board!=null and board.chosen.id=="orbit","The name resolves to an existing object"):return
	if not check(select_part(board,"Blades") and board.current_part.channel=="body","Blade array selected"):return
	check(board.current_part.copies==4,"All four blades share a named part")
	await hold("parts",33)
	board.highlight.button_pressed=true
	board.highlight.emit_signal("pressed")
	var highlighted=board.portrait.model.mesh
	check(highlighted!=Atelier.mesh(first.mesh),"Highlight uses a separate mesh")
	check(screen.db.world.props.orbit==first,"No inspection color leaked into the source")
	await hold("highlight",44)
	if not check(action(board,"Change channel"),"Create a part-specific draft"):return
	board.part_send.emit_signal("pressed")
	data["edit"]=screen.input.text
	check("Blades" in data.edit and "accent" in data.edit,"Channel instruction names the blades")
	await hold("change",39)
	await screen._submit()
	if not check(screen.pending.get("diff",[]).size()==1,"Single mesh revision"):return
	screen._accept()
	var expected=first.duplicate(true)
	for part in expected.mesh.design.parts:
		if part.name=="Blades":part.channel="accent"
	check(screen.db.world.props.orbit==expected,"Only blade channel changed")
	await hold("edited",39)
	screen._file_command(42)
	board=screen.atelier_board
	if not check(board!=null and board.chosen.id=="orbit" and action(board,"Make copies"),"Use selection from the Project menu"):return
	board.part_send.emit_signal("pressed")
	data["copies"]=screen.input.text
	await hold("copies",40)
	await screen._submit()
	if not check(screen.pending.get("diff",[]).size()==12,"Copy into twelve slots"):return
	await hold("layout",42)
	screen._accept()
	if not check(screen.db.world.props.size()==13 and screen.db.world.props.orbit==expected,"Original retained beside twelve copies"):return
	screen.input.text="Show asset library for Moons."
	await screen._submit()
	board=screen.atelier_board
	if not check(board!=null and board.matches.size()==12,"Find only the copied collection"):return
	board.back.emit_signal("pressed")
	check(board.chosen.id=="moons_1" and board.parts_button.visible,"Each copy exposes named parts")
	for i in [0,1,2]:
		choose(board.level,i)
		var tris=Atelier.count(board.chosen.obj.mesh,2-i)
		var label=["near","mid","far"][i]
		check(board.portrait.model.mesh.get_faces().size()==3*tris and str(tris) in board.budget.text,"Measured "+label+" mesh")
		data.detail[label]=tris
		await hold(label,30)
	check(data.detail.near>data.detail.mid and data.detail.mid>data.detail.far,"Progressive detail")
	choose(board.level,0)
	board.parts_button.emit_signal("pressed")
	if not check(board.workshop.visible and board.chosen.id=="moons_1" and action(board,"Try a palette"),"Inspect a copy from the library"):return
	board.part_send.emit_signal("pressed")
	data["palette"]=screen.input.text
	await hold("palette",34)
	await screen._submit()
	if not check(screen.pending.get("diff",[]).size()==1,"Targeted palette edit"):return
	screen._accept()
	var changed=screen.db.revision
	check(screen.db.world.props.moons_1.mesh.palette=="ember" and screen.db.world.props.moons_2.mesh.palette=="lagoon","Only the chosen palette changed")
	screen._file_command(41)
	board=screen.atelier_board
	await hold("custom",42)
	board.dismiss()
	screen._history(true)
	screen._file_command(41)
	board=screen.atelier_board
	check(screen.db.world.props.moons_1.mesh.palette=="lagoon","Undo restores the palette")
	await hold("undo",27)
	board.dismiss()
	screen._history(false)
	screen._file_command(41)
	board=screen.atelier_board
	check(screen.db.revision==changed,"Exact redo")
	await hold("redo",27)
	board.edit.emit_signal("pressed")
	var fresh=Store.new(path)
	check(fresh.open()=="" and fresh.revision==changed and fresh.world.props.orbit==Store.parse(Store.encode(expected)),"Reopen verified")
	await hold("finish",32)
