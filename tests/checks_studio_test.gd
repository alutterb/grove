extends SceneTree
## Drive the editor against a saved project in a fresh private directory.
const Studio=preload("res://addons/grove/studio.gd")
const Store=preload("res://addons/grove/workspace.gd")
const Planner=preload("res://addons/grove/planner.gd")
const DEFAULT="Check the world."
const GOOD=DEFAULT+"\nExpect a lantern named Sol in Grove.\nKeep at most 12 props.\nComplete Return Signal within 60 seconds."
const BAD=DEFAULT+"\nExpect a lantern named Sol in Grove.\nKeep at most 12 props.\nComplete Return Signal within 1 second."
var failures=0
var checks=0
var capture="--capture" in OS.get_cmdline_user_args()
var screen
var events={}
var data={}
var folder="user://game-checks-%d-%d"%[OS.get_process_id(),Time.get_ticks_usec()]
var path=folder+"/game.json"
var saved=folder+"/checks.txt"

func _init():run.call_deferred()

func check(ok:bool,label:String)->bool:
	checks+=1
	if not ok:
		failures+=1
		push_error(label)
	return ok

func hold(label:String,n:int):
	events[label]=Engine.get_frames_drawn()
	print(label," at ",events[label])
	for i in n if capture else 2:await process_frame

func replace(text):
	var file=FileAccess.open(saved,FileAccess.WRITE)
	file.store_string(text)
	file.close()

func run():
	if not check(DirAccess.make_dir_absolute(folder)==OK,"Private directory"):
		quit(1)
		return
	var source=FileAccess.get_sha256(Store.WORLD)
	var paragraph=FileAccess.get_file_as_string("res://examples/return_signal.plan.txt")
	var world=await Planner.prepare(paragraph,Store.parse(Store.encode(Store.blank())),{},null,"",Callable(),root)
	if check(world.has("world"),"Compile a route from English"):
		check(Store.export_world(world.world,path)=="","Save the fixture")
		var revision=FileAccess.get_sha256(path)
		screen=Studio.new()
		screen.db=Store.new(path)
		root.add_child(screen)
		screen.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		await exercise()
		check(screen.db.revision==revision and FileAccess.get_sha256(path)==revision and screen.db.history.is_empty(),"No changes to game or history")
		screen.free()
		for i in 8:await process_frame
	await blank_world()
	for item in [path,saved,path+".bak"]:
		if FileAccess.file_exists(item):DirAccess.remove_absolute(item)
	preload("res://tests/recovery_cleanup.gd").remove(path)
	check(DirAccess.remove_absolute(folder)==OK,"Removed only our scratch files")
	check(source==FileAccess.get_sha256(Store.WORLD),"Main project unaffected")
	data.merge({"events":events,"checks":checks,"failures":failures,"draws":Engine.get_frames_drawn()})
	print("CHECKS_UI ",JSON.stringify(data))
	print("Game checks Studio · %d checks, %d failures"%[checks,failures])
	quit(int(failures>0))

func exercise():
	screen._file_command(8)
	var ledger=Store.parse(FileAccess.get_file_as_string("res://docs/checkpoints.json"))
	check(ledger.has("release") and screen.heading.text=="CHECKPOINT "+str(ledger.release)+"   /   PROGRESS","Tracker heading follows the current ledger")
	screen._select("zones","grove")
	screen.stage.pivot=Vector3(0,1.2,0)
	screen.stage.radius=10
	screen.stage._pose()
	screen.input.text="Review game checks."
	await hold("scene",54)
	await screen._submit()
	if not check(screen.checks_board!=null,"English opens persistent checks"):return
	var board=screen.checks_board
	check(board.edit.text==DEFAULT and board.save_button.disabled and not FileAccess.file_exists(saved),"No file created on open")
	check(not board.add_button.disabled,"Goal picker populated")
	await hold("start",52)
	board.edit.text=GOOD.get_slice("Complete",0).strip_edges()
	await process_frame
	board.add_button.emit_signal("pressed")
	await hold("added",45)
	check(board.edit.text==GOOD,"Add goal shortcut")
	board.edit.text=BAD
	await hold("deadline",38)
	await board.run_checks()
	if not check(board.report.get("results",[]).size()==4,"Inspect all four outcomes"):return
	check(not board.report.passed and board.report.results[3].ticks==60 and "budget" in board.report.results[3].reason,"Detect impossible deadline")
	check(board.heading.text=="3 of 4 passed" and board.list.get_child_count()==4,"Failure displayed")
	check(not FileAccess.file_exists(saved),"Failed check left no file")
	data.failure=board.report
	await hold("failed",76)
	check(board.edit.get_line_background_color(3).a>0,"Failed line highlighted")
	board.examples.emit_signal("pressed")
	check(board.examples.text=="Results","Can inspect syntax after test")
	board.examples.emit_signal("pressed")
	check(board.heading.text=="3 of 4 passed","Return to review without a new run")
	board._line(4)
	check(board.edit.get_selected_text()==BAD.get_slice("\n",3),"Jump to failing check")
	await hold("selected",30)
	board.edit.text=GOOD
	await hold("revised",40)
	check(board.report.is_empty() and board.save_button.disabled,"Revised text invalidates evidence")
	check(board.edit.get_line_background_color(3).a==0,"Edited text clears previous highlights")
	await board.run_checks()
	if not check(board.report.get("passed",false),"Longer deadline works"):return
	data.success=board.report
	check(board.report.results[3].events.size()==6 and board.report.results[3].ticks==949,"Six player interactions")
	check(board.heading.text=="4 of 4 passed" and not board.save_button.disabled and not FileAccess.file_exists(saved),"Passing preview remains private")
	await hold("passed",80)
	board.save_button.emit_signal("pressed")
	check(FileAccess.get_file_as_string(saved)==GOOD+"\n" and board.save_button.disabled,"Only explicit save publishes checks")
	await hold("saved",46)
	board.dismiss()
	check(not screen.checks_board and screen.full_screen.visible,"Scene restored")
	screen.input.text="Run game checks."
	await hold("run",38)
	await screen._submit()
	board=screen.checks_board
	if not check(board!=null and board.report.get("passed",false),"English reruns saved suite"):return
	check(board.edit.text==GOOD and board.report==data.success,"Reopened results reproduce exactly")
	await hold("reopened",52)
	board.dismiss()
	await hold("end",8)
	screen._file_command(40)
	board=screen.checks_board
	if not check(board!=null,"Menu opens the same checks"):return
	board.edit.text="Drop the world."
	await process_frame
	await board.run_checks()
	check(board.report.is_empty() and board.save_button.disabled and "Line 1" in board.note.text,"Invalid English is held")
	board.edit.text="Keep exactly 0 props."
	await process_frame
	await board.run_checks()
	board.save()
	check(board.confirm=="save" and FileAccess.get_file_as_string(saved)==GOOD+"\n","Saving a failed test requires confirmation")
	board.save()
	check(FileAccess.get_file_as_string(saved)=="Keep exactly 0 props.\n","Explicitly preserve a failing regression")
	board.edit.text=DEFAULT
	await process_frame
	await board.run_checks()
	replace("Keep at least 1 prop.\n")
	board.save()
	check(board.save_button.disabled and FileAccess.get_file_as_string(saved)=="Keep at least 1 prop.\n","Other writer wins")
	board.dismiss()
	check(screen.checks_board!=null,"Unsaved edits require confirmation to discard")
	board.dismiss()
	screen._file_command(40)
	board=screen.checks_board
	board.edit.text=GOOD
	await process_frame
	board.run_checks()
	check(board.running and not board.edit.editable and board.save_button.disabled,"Pending run locks edits")
	board.run_checks()
	for i in 1000:
		if not board.running:break
		await process_frame
		OS.delay_msec(2)
	check(not board.running and board.report.is_empty() and board.save_button.disabled,"Stop cancels the run")
	board.dismiss()
	board.dismiss()

func blank_world():
	DirAccess.remove_absolute(saved)
	check(Store.export_world(Store.blank(),path)=="","Independent empty sky")
	screen=Studio.new()
	screen.db=Store.new(path)
	root.add_child(screen)
	screen.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	screen._file_command(40)
	var board=screen.checks_board
	check(board.add_button.disabled,"No goal suggested in a fresh project")
	var first=DEFAULT+"\n#"
	board.edit.text=first+"a".repeat(16384-first.length())
	await process_frame
	await board.run_checks()
	board.save()
	check(FileAccess.get_file_as_bytes(saved).size()==16384,"Save the maximum size without appending an extra byte")
	board.edit.text="Keep exactly 0 props."
	await process_frame
	await board.run_checks()
	check(board.report.get("passed",false) and not board.save_button.disabled,"Preview a valid change")
	var other=Store.blank()
	other.title="Changed elsewhere"
	check(Store.export_world(other,path)=="","A different editor published a revision")
	board.save()
	check(board.save_button.disabled and "World changed" in board.note.text and FileAccess.get_file_as_bytes(saved).size()==16384,"Prevent stale save against new world revision")
	board.dismiss()
	board.dismiss()
	screen.free()
	await process_frame
