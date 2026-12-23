extends SceneTree
## Use a clean Studio file and drive the actual menu, prompts and review.
## For a rendered replay use --fixed-fps 20 --write-movie <file>.avi
## --script tests/lineup_test.gd -- --capture
const Studio=preload("res://addons/grove/studio.gd")
const Store=preload("res://addons/grove/workspace.gd")
const Brief=preload("res://addons/grove/brief.gd")
const Geometry=preload("res://addons/grove/geometry.gd")
const Lineup=preload("res://addons/grove/lineup.gd")
var checks=0
var failures=0
var desk
var path="user://cast-%d-%d.json"%[OS.get_process_id(),Time.get_ticks_usec()]
var capture="--capture" in OS.get_cmdline_user_args()
var frames=0
var events={}
var numbers={}

func check(ok:bool,why:String)->bool:
	checks+=1
	if not ok:
		failures+=1
		push_error(why+"   "+desk.note.text)
	return ok

func tick(n:int):
	for i in (n if capture else 3):
		await process_frame
		frames+=1

func mark(tag:String):
	events[tag]=frames
	print(tag," at ",frames)

func _init(): run.call_deferred()

func run():
	Store.export_world(Store.blank(),path)
	desk=Studio.new()
	desk.db=Store.new(path)
	root.add_child(desk)
	desk.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	await tick(4)
	await trial()
	desk.free()
	await process_frame
	for suffix in ["",".bak"]:
		if FileAccess.file_exists(path+suffix): DirAccess.remove_absolute(path+suffix)
	print("MOTION_UI ",JSON.stringify({"checks":checks,"failures":failures,"events":events,"draws":Engine.get_frames_drawn(),"geometry":numbers}))
	print("Motion review · %d checks, %d failures"%[checks,failures])
	quit(int(failures>0))

func say(words:String,before:=30):
	desk.input.text=words
	desk.input.emit_signal("text_changed")
	await tick(before)
	desk._submit()
	await tick(3)

func trial():
	mark("brief")
	var compiled=Brief.compile(FileAccess.get_file_as_string("res://examples/first_light.brief.txt"),Store.blank())
	desk._preview(compiled.world,{},[],true)
	if not check(desk.pending.get("world",{}).get("title")=="First Light","First Light from English"):return
	check(not desk.db.world.actors,"No autosave")
	desk.stage.pivot=Vector3.UP
	desk.stage.radius=4.65
	desk.stage.pitch=0.07
	desk.stage._pose()
	await tick(40)
	desk._accept()
	if not check(desk.db.world.actors.size()==3,"Applied example"):return
	var w=desk.db.world
	var original=desk.db.revision
	var report=Geometry.report(w)
	numbers.before=report.total
	numbers.full=report.objects["actors.ivo"]
	print("Initial ",report)
	check(w.actors.ada.rig.motion==w.actors.ivo.rig.motion and w.actors.sol.rig.motion.hand=="left","independent mirrored copy")
	for phrase in ["Compare Ivo with Ivo.","Compare Ada and Luna.","Compare Ada, Ivo, Sol and Ada."]:
		check(Lineup.parse(phrase,w,{}).has("error"),"reject "+phrase)
	mark("compare")
	await say("Compare Ada, Ivo and Sol.")
	var cast=desk.lineup
	if not check(cast!=null and cast.models.size()==3,"show three stages"):return
	check(cast.total==report.total-report.objects["props.receiver"],"actor count excludes vase")
	check(cast.cameras[0].get_world_3d()!=cast.cameras[1].get_world_3d(),"independent spaces")
	cast.restart()
	await tick(92)
	cast.pause()
	var at=cast.clock
	await tick(8)
	check(at>0 and cast.clock==at,"pause")
	cast.restart()
	check(cast.clock==0,"restart")
	cast.pause()
	mark("orbit")
	cast.set_view("Orbit")
	cast._speed(0.5)
	await tick(154)
	check(cast.angle>0 and cast.rate==0.5,"orbit and slow motion")
	cast.dismiss()
	await tick(3)
	check(not desk.lineup and not desk.pending and desk.db.revision==original,"no write")
	mark("limit")
	await say("Set the triangle budget for Main to 13,000.")
	check(not desk.pending.is_empty() and desk.db.revision==original,"Review overage")
	desk._discard()
	await tick(42)
	mark("refit")
	await say("Set Ivo’s leg length to 105%.\nGive Ivo simple detail.\nSet the triangle budget for Main to 13,000.",48)
	if not check(not desk.pending.is_empty(),"review simplified actor"):return
	desk._follow("geometry")
	var summary=desk.info.get_parsed_text()
	var revised=Geometry.report(desk.pending.world)
	numbers.after=revised.total
	numbers.simple=revised.objects["actors.ivo"]
	print("Revised ",revised)
	check(revised.total<13000 and revised.total==report.total-numbers.full+numbers.simple,"only one cost changed")
	check("%d / 13000"%revised.total in summary and "LARGEST MODELS" in summary,"budget inspector")
	desk.stage.frame_near(Vector2.ZERO,6)
	await tick(48)
	desk._accept()
	mark("transfer")
	await say("Have Ada salute.\nRetarget Ada’s motion to Ivo.\nRetarget Ada’s motion to Sol.",40)
	if not check(not desk.pending.is_empty(),"review transfer"):return
	desk._accept()
	desk._select("actors","ivo")
	desk.stage.frame_selected()
	check("Salute" in desk.info.get_parsed_text() and "simple detail" in desk.info.get_parsed_text(),"inspector")
	await tick(24)
	await say("Compare Ada and Ivo.",23)
	if not check(desk.lineup!=null and desk.lineup.models.size()==2,"pair"):return
	mark("salute")
	desk.lineup.restart()
	await tick(98)
	desk.lineup.set_view("Side")
	await tick(53)
	desk.lineup.dismiss()
	await tick(3)
	desk._history(true)
	check(desk.db.world.actors.ivo.rig.motion.clip=="wave" and desk.db.world.actors.ivo.rig.detail=="simple","undo transfer only")
	mark("undo")
	await say("Compare Ada, Ivo and Sol.",8)
	if not check(desk.lineup!=null and desk.lineup.models.size()==3,"full cast after undo"):return
	desk.lineup.restart()
	await tick(82)
	desk.lineup.dismiss()
	await tick(3)
	desk._history(false)
	check(desk.db.world.actors.ivo.rig.motion.clip=="salute","redo transfer")
	desk._select("actors","ivo")
	desk._follow("lineup")
	check(desk.lineup!=null and desk.lineup.models.size()==1,"inspector shortcut")
	if desk.lineup: desk.lineup.dismiss()
	desk.input.text="Show triangle budgets."
	desk._submit()
	check(desk.heading.text=="GEOMETRY BUDGETS","English report")
	await tick(3)
