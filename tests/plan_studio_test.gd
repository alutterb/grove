extends SceneTree
## Traverse Studio itself. Only a private project is ever written.
const Studio=preload("res://addons/grove/studio.gd")
const Store=preload("res://addons/grove/workspace.gd")
var checks=0
var failures=0
var path="user://plan-%d-%d.json"%[OS.get_process_id(),Time.get_ticks_usec()]
var capture="--capture" in OS.get_cmdline_user_args()
var screen
var events={}
var data={}

func _init():run.call_deferred()
func check(ok:bool,label:String)->bool:
	checks+=1
	if not ok:
		failures+=1
		push_error("Plan board · "+label+" · "+screen.note.text)
	return ok

func hold(label:String,n:int):
	events[label]=Engine.get_frames_drawn()
	print(label," at ",events[label])
	for i in n if capture else 2:await process_frame

func run():
	Store.export_world(Store.blank(),path)
	screen=Studio.new()
	screen.db=Store.new(path)
	root.add_child(screen)
	screen.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	await hold("sky",24)
	await exercise()
	screen.free()
	for i in 8:await process_frame
	for ext in ["",".bak"]:
		if FileAccess.file_exists(path+ext):DirAccess.remove_absolute(path+ext)
	data.merge({"events":events,"draws":Engine.get_frames_drawn(),"checks":checks,"failures":failures})
	print("PLAN_UI ",JSON.stringify(data))
	print("Studio plan · %d checks, %d failures"%[checks,failures])
	quit(int(failures>0))

func exercise():
	var initial=screen.db.revision
	var original=Store.encode(screen.db.world)
	screen._file_command(39)
	var text=screen.input.text
	check(screen._input_mode=="plan" and text.begins_with("To complete") and not screen.pending,"Open the English request")
	await hold("brief",66)
	await screen._submit()
	if not check(screen.plan_board!=null,"Open verified board"):return
	var board=screen.plan_board
	var plan=screen.pending.summary.planning
	check(not plan.blocked and not board.apply_button.disabled,"Ready for review")
	check(screen.db.revision==initial and not Store.read_world(path).world.props,"Still on blank revision")
	check(plan.trials[0].limit==60 and plan.trials[0].events.size()==6,"Speech punctuation and test budget")
	data.trial=plan.trials[0]
	data.steps=plan.steps
	data.notes=plan.notes
	data.repairs=screen.pending.summary.repairs
	await hold("steps",52)
	board.select_step(6)
	check(board.selected==6 and plan.steps[6].number==1,"Goal can be selected by execution order")
	await hold("goal",52)
	board.select_step(7)
	await hold("repair",52)
	board.show_tests()
	check(board.tab==1 and plan.trials[0].passed,"Actual run")
	await hold("played",74)
	board.show_changes()
	check(board.tab==2 and screen.pending.diff.size()>=10,"Inspect every change")
	await hold("changes",40)
	board.dismiss()
	screen._select("zones","grove")
	screen.stage.pivot=Vector3(0,1.2,0)
	screen.stage.radius=10
	screen.stage._pose()
	check(not screen.plan_board and not screen.pending.is_empty(),"Return to 3D keeps review")
	await hold("draft",50)
	screen._follow("plan_board")
	screen.plan_board.revise()
	check(screen.db.revision==initial and not screen.pending and screen.input.text==text,"Revise retains paragraph")
	screen.input.text=text.replace("60 seconds","1 second")
	await screen._submit()
	if not check(screen.plan_board!=null,"Inspect failed draft"):return
	var blocked=screen.pending.summary.planning
	check(screen.plan_board.apply_button.disabled and screen.apply_btn.disabled and blocked.blocked,"Apply disabled")
	check(blocked.trials[0].ticks==60 and "budget" in blocked.trials[0].reason,"One second timeout")
	data.timeout=blocked.trials[0]
	screen._accept()
	check(not screen.db.world.props and screen.db.revision==initial,"Cannot commit a failed test")
	await hold("blocked",55)
	screen.plan_board.revise()
	screen.input.text=text
	await hold("revise",32)
	await screen._submit()
	if not check(screen.plan_board!=null,"Reopen passing proposal"):return
	check(screen.pending.summary.planning.world_hash==plan.world_hash,"Same tested world")
	screen.plan_board.show_tests()
	await hold("rerun",48)
	screen.plan_board.apply_button.emit_signal("pressed")
	check(screen.db.revision!=initial and not screen.plan_board and not screen.pending,"Committed once")
	check(screen.db.history.size()==1 and screen.db.world.zones.size()==3,"One history entry")
	screen._select("zones","pier")
	await hold("saved",40)
	screen._history(true)
	check(Store.encode(screen.db.world)==original and not screen.db.world.props and not screen.db.history,"Undo all")
	await hold("undo",30)
	screen._history(false)
	screen._select("zones","grove")
	check(screen.db.world.goals.has("return_signal") and screen.db.world.props.post.text=='Follow the light. Bring the signal home.',"Redo")
	await hold("redo",38)
	await hold("end",2)
	screen.input.text="Color Post red. Test Return Signal."
	screen._submit()
	check(screen.planning_active,"Cancellable")
	screen.cancel_plan.pressed.emit()
	for i in 1000:
		if not screen.busy:break
		await process_frame
		OS.delay_msec(2)
	check(not screen.busy and not screen.pending and not screen.db.world.props.post.has("color"),"Cancelled without changing Post")

