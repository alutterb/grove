extends SceneTree
## Exercise the editor with a disposable game. Append -- --capture in movie mode.
const Studio=preload("res://addons/grove/studio.gd")
const Store=preload("res://addons/grove/workspace.gd")
const STORY="""Call the game "Solar Current".
Disable combat, inventory, journal and progression.
Set the style of Main to oasis.
Add a blue sphere named Sol at (-1.4, 0).
Add a sphere named Luna at (1.4, 0).
Add a console named Beacon at (0, -3).
Color Beacon amber."""
const TUNE="""Attach Prism to props.luna.
Tune goal on props.luna to 5."""
const PROMPT="Give this sphere rings of blue light that drift toward the sky. Keep the charge mechanic and its tests."
const REPLY="""{"id":"prism","look":{"red":"0.18 + 0.17*sin(y*30-time*4)","green":"0.5+0.48*sin(y*30-time*4)","blue":"0.95","glow":"0.25 + count / goal"}}"""
class MockLocal:
	extends Node
	var _busy=false
	var requested=""
	var model_name=""
	func _ask(_cfg,model_id,query):
		requested=query
		model_name=model_id
		await get_tree().process_frame
		return {"raw":'{"id":"prism","look":{"green":"0.45"}}'}

var screen
var folder="user://lab-%d-%d"%[OS.get_process_id(),Time.get_ticks_usec()]
var file=folder+"/game.json"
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

func hold(label:String,n:int=37):
	events[label]=Engine.get_frames_drawn()
	if capture:print(label," at ",events[label])
	for i in n if capture else 3:await process_frame
	if screen.component_board:
		var panel=screen.component_board
		check(panel.size.x<=screen.size.x+1 and panel.size.y<=screen.size.y+1,"Window bounds "+label)
		check(panel.frame.size.x<=screen.size.x and panel.frame.size.y<=screen.size.y,"Panel bounds "+label+" "+str(panel.frame.size))

func run():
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
		for i in 8:await process_frame
	for suffix in ["",".bak",".tmp"]:
		if FileAccess.file_exists(file+suffix):DirAccess.remove_absolute(file+suffix)
	preload("res://tests/recovery_cleanup.gd").remove(file)
	check(DirAccess.remove_absolute(folder)==OK,"Cleaned project")
	check(original==FileAccess.get_sha256(Store.WORLD),"Original project unchanged")
	data.merge({"checks":checks,"failures":failures,"events":events,"draws":Engine.get_frames_drawn(),"passed":failures==0})
	print("COMPONENT_UI ",JSON.stringify(data))
	print("Component Studio · %d checks, %d failures"%[checks,failures])
	quit(int(failures>0))

func send(text):
	screen.input.text=text
	await screen._submit()
	return screen.component_board

func exercise():
	await send(STORY)
	if not check(not screen.pending.is_empty(),"English setup "+screen.info.get_parsed_text().left(120)):return
	screen._accept()
	if not check("sol" in screen.db.world.props,"Saved starting scene"):return
	var saved=screen.db.revision
	screen._select("props","sol")
	screen.stage.frame_selected()
	await hold("scene",32)
	var board=await send("Inspect components.")
	if not check(board and not screen.full_screen.visible,"Open with English"):return
	check(board.target=="sol" and not board.selected,"Scope to the selected object")
	board.starter.emit_signal("pressed")
	if not check("Attach Prism to props.sol." in board.entry.text,"Starter binds to Sol"):return
	await hold("sample",49)
	await board.submit()
	if not check(not screen.pending.is_empty(),"Sample preview "+board.notice.text):return
	if not check(board.result.get("checks")==6 and board.result.passed,"Three saved tests with six assertions"):return
	check(board.pages.Rules.contains("flag_ready") and board.indicator.text=="ATTACHED","Rules and attachment")
	check(not board.editor.visible and not screen.db.world.has("bindings"),"Draft board is read-only")
	await hold("initial",35)
	for i in 3:
		board.use_button.emit_signal("pressed")
		check(board.data.components.trial.values.count==i+1,"Use "+str(i+1))
		check(board.data.flags.get("ready")== (i==2),"Signal "+str(i+1))
		await hold("use"+str(i+1),37 if i==2 else 19)
	data["charged"]=board.data.duplicate(true)
	board.use_button.emit_signal("pressed")
	check(board.data.components.trial.values.count==0 and not board.data.flags.ready,"Wrapped on fourth use")
	await hold("wrap",20)
	board.tabs.Tests.emit_signal("pressed")
	check("PASS" in board.source.text and "FAIL" not in board.source.text,"Cases visible")
	data["assertions"]=board.result.checks
	await hold("tests",42)
	board.tabs.GDScript.emit_signal("pressed")
	check(board.source.text==board.compiled.source and "on_use" in board.source.text,"Generated script")
	data["script"]=board.source.text.sha256_text()
	await hold("script",38)
	board.tabs.Shader.emit_signal("pressed")
	check(board.source.text==board.compiled.shader and "ALBEDO" in board.source.text,"Generated shader")
	data["shader"]=board.source.text.sha256_text()
	await hold("shader",38)
	board.reset_button.emit_signal("pressed")
	board.distance_slider.value=4.0
	board.run_button.emit_signal("pressed")
	check(is_equal_approx(board.data.components.trial.time,1.0) and board.data.pos[0]==4.0 and board.data.flags.is_empty(),"Time, distance and reset")
	board.dismiss()
	check(screen.pending and screen.full_screen.visible,"Draft survives board close")
	check(screen.db.revision==saved and FileAccess.get_sha256(file)==saved,"Trial never changes the saved world")
	await hold("pending",28)
	screen._accept()
	var first=screen.db.revision
	if not check(saved!=first and screen.db.world.bindings.sol.component=="prism","Apply through normal editor"):return
	screen._select("props","luna")
	await send(TUNE)
	if not check(not screen.pending.is_empty(),"Attach second copy "+screen.info.get_parsed_text().left(120)):return
	screen._follow("components")
	board=screen.component_board
	if not check(board and board.selected=="prism" and board.target=="luna","Review from hyperlink"):return
	board.tabs.Changes.emit_signal("pressed")
	check("bindings.luna" in board.source.text,"Attachment diff")
	for i in 3:board.use_button.emit_signal("pressed")
	check(not board.data.flags.ready,"Uses tuned threshold")
	await hold("tune",44)
	for i in 2:board.use_button.emit_signal("pressed")
	check(board.data.flags.ready and board.data.components.trial.values.count==5,"Five uses to charge")
	data["tuned"]=board.data.duplicate(true)
	board.tabs.Rules.emit_signal("pressed")
	await hold("fifth",36)
	board.dismiss()
	screen._accept()
	var second=screen.db.revision
	check(first!=second and screen.db.world.bindings.luna.params.goal==5,"Saved tuning")
	screen._file_command(46)
	board=screen.component_board
	if not check(board and board.target=="luna","Open Project menu"):return
	board.provider.select(2)
	board.provider.item_selected.emit(2)
	board.entry.text=PROMPT
	await hold("describe",43)
	await board.submit()
	if not check(board.pending_prompt and board.target_picker.disabled and not board.shared.visible,"Prepare model prompt"):return
	check("goal" in board.source.text and PROMPT in board.source.text and board.source.text==board.pending_prompt,"Prompt contains request and definition")
	await hold("request",47)
	board.entry.text='{"id":"prism","use":{"count":"0"}}'
	await board.submit()
	if not check(screen.pending.is_empty() and screen.db.revision==second and board.notice.text.to_lower().contains("expected"),"Rejected failed test "+board.notice.text):return
	data["rejected"]=board.notice.text
	await hold("failed",50)
	board.entry.text=REPLY
	await hold("reply",38)
	await board.submit()
	if not check(not screen.pending.is_empty(),"External proposal "+board.notice.text):return
	if not check(board.selected=="prism_copy" and board.target=="luna","Model fork on shared definition"):return
	check(screen.pending.world.bindings.sol.component=="prism","Other attachment unaffected")
	check(screen.pending.world.bindings.luna.params.goal==5,"Existing tuning carried into copy")
	check(board.result.passed and board.result.checks==6,"Retain tests")
	board.tabs.Changes.emit_signal("pressed")
	await hold("rings",51)
	board.dismiss()
	screen._accept()
	var third=screen.db.revision
	if not check(third!=second and screen.db.world.bindings.luna.component=="prism_copy","Accepted fork"):return
	screen._history(true)
	board=await send("Open component lab.")
	if not check(board and board.selected=="prism" and screen.db.world.components.size()==1,"Undo kept original attachment"):return
	await hold("undo",35)
	board.dismiss()
	screen._history(false)
	if not check(screen.db.world.components.size()==2 and screen.db.world.bindings.luna.component=="prism_copy","Redo restores fork"):return
	check(not screen.db.open(),"Reopen")
	screen._refresh(true)
	board=await send("Show components.")
	if not check(board and board.selected=="prism_copy","Reopen attachment"):return
	board.tabs.Tests.emit_signal("pressed")
	await hold("redo",50)
	if capture:return
	await additional(board)

func additional(board):
	board.search.text="Sol"
	board.search.text_changed.emit("Sol")
	check(board.target_picker.item_count==3,"Standalone, current, matching object")
	board.target_picker.select(2)
	board.target_picker.item_selected.emit(2)
	check(board.target=="sol" and board.selected=="prism","Retarget")
	board.attach.emit_signal("pressed")
	check(board.entry.text=="Detach prism from props.sol.","Detach request")
	await board.submit()
	check(screen.pending and not screen.pending.world.bindings.has("sol"),"Detached in draft")
	board.dismiss()
	screen._discard()
	check("sol" in screen.db.world.bindings,"Discard keeps attachment")
	await send("Detach prism_copy from props.luna.\nAttach Prism to props.luna with goal=5.")
	if not check(not screen.pending.is_empty(),"Prepare shared editing"):return
	screen._accept()
	screen.focus={}
	board=await send("Inspect components.")
	if not check(board and not board.target,"Unbound trial"):return
	board.provider.select(2)
	board.provider.item_selected.emit(2)
	board.entry.text="Create a reusable moving surface."
	await board.submit()
	board.entry.text='{"id":"drift","look":{"lift":"0.2 * sin(time)"}}'
	await board.submit()
	check(screen.pending and "drift" in screen.pending.world.components and screen.pending.world.bindings==screen.db.world.bindings,"Unbound creation")
	board.dismiss()
	screen._discard()
	screen._select("props","luna")
	board=await send("Inspect components.")
	board.provider.select(2)
	board.provider.item_selected.emit(2)
	board.shared.button_pressed=true
	board.entry.text=PROMPT
	await board.submit()
	board.entry.text=REPLY
	await board.submit()
	check(screen.pending and screen.pending.world.bindings.luna.component=="prism" and screen.pending.world.components.prism.look.blue=="0.95","Shared edit in place")
	board.dismiss()
	screen._discard()


	var model=screen.model
	var fake=MockLocal.new()
	screen.add_child(fake)
	screen.model=fake
	board=await send("Inspect components.")
	board.provider.select(1)
	board.provider.item_selected.emit(1)
	board.model_id.text="trial.gguf"
	board.entry.text="Reduce green to 0.45."
	await board.submit()
	check("Reduce green to 0.45." in fake.requested and fake.model_name=="trial.gguf","Local model interaction")
	check(screen.pending and screen.pending.world.bindings.luna.component!="prism" and screen.pending.world.components[screen.pending.world.bindings.luna.component].look.green=="0.45","Preview isolated local proposal")
	board.dismiss()
	screen._discard()
	screen.model=model
	fake.free()
	var saved=screen.db.revision
	for ev in [[47,"The Orrery","Open the Orrery example."],[48,"Borrowed Sun","Open the Garden example."]]:
		screen._file_command(ev[0])
		if not check(not screen.pending.is_empty(),"Example preview "+ev[1]+" "+screen.info.get_parsed_text().left(110)):return
		check(screen.pending.replace and screen.pending.world.title==ev[1] and screen.pending.world.has("bindings"),"Replacement "+ev[1])
		var draft=Store.encode(screen.pending.world)
		screen._discard()
		await send(ev[2])
		check(screen.pending and Store.encode(screen.pending.world)==draft,"English example "+ev[1])
		screen._discard()
		check(screen.db.revision==saved and FileAccess.get_sha256(file)==saved,"Keep user world")

