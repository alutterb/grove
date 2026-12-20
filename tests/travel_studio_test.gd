extends SceneTree
## Disposable studio. Append -- --capture /absolute/directory with a real GL display.
const Studio=preload("res://addons/grove/studio.gd")
const Store=preload("res://addons/grove/workspace.gd")
var folder="user://paths-%d-%d"%[OS.get_process_id(),Time.get_ticks_usec()]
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
	var panel=screen.travel_board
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
	print("Actor routes · %d checks, %d failures"%[checks,failures])
	quit(1 if failures else 0)

func submit(text:String):
	screen.input.text=text
	screen._submit()

func exercise():
	await process_frame
	var Checks=preload("res://addons/grove/game_checks.gd")
	var Travel=Studio.TravelCheck
	submit("Inspect routes.")
	if not check(screen.travel_board!=null,"Empty routes"):return
	check(screen.travel_board.play.disabled,"Empty board disabled")
	screen.travel_board.dismiss()
	await process_frame
	submit("Open the Lantern Exchange example.")
	if not check(not screen.pending.is_empty(),"Sample preview "+screen.note.text):return
	var before=Store.encode(screen.pending.world)
	screen.route_button.pressed.emit()
	var b=screen.travel_board
	if not check(b!=null,"Open proposed routes"):return
	if not check(b.report.get("passed",false),"Ari patrol "+b.report.get("error","")):return
	check(b.actor=="ari" and b.report.completed==5,"Complete return circuit")
	check(b.report.ascent>=11.9 and b.report.distance>80,"Three ascents")
	b.run_check()
	check(b.check_result.text.begins_with("Passed"),b.check_result.text)
	b.seek(5.5)
	await hold("climb")
	check(b.pos.y>1 and b.pos.y<3,"Climbing")
	b.select_stop(1)
	check(absf(b.pos.y-4)<0.01,"Elevated stop")
	check(b.stage.handles["actors.ari"].node.position==b.pos,"3D actor position")
	await hold("bridge")
	b.toggle_follow()
	b.stage.yaw=0.5
	b.stage._pose()
	await hold("close")
	b.toggle()
	b._process(0.1)
	check(b.distance>b.report.goals[0].d,"Preview advances")
	b.view(true)
	check(b.stage.plan_view and not b.follow,"Plan view")
	b.submit("Inspect Neri’s route.")
	check(b.actor=="neri" and b.report.get("passed",false),"Switch patrol")
	b.seek(9.0)
	check(absf(b.pos.y)<0.01 and absf(b.pos.x)<0.01,"Beneath crossing")
	await hold("below")
	b.submit("Check Ari's route to Crossing.")
	check(b.report.get("passed",false) and b.report.goals.size()==1,"Single named target")
	check(b.check_result.text.begins_with("Passed"),"Direct test")
	b.view(false)
	b.seek(10)
	await hold("target")
	b.submit("Inspect Nobody's patrol.")
	check(b.report.is_empty() and b.verify.disabled,"Unknown actor")
	b.submit("Inspect Ari's patrol.")
	check(Store.encode(screen.pending.world)==before,"Preview stayed intact")
	b.dismiss()
	screen._accept()
	if not check("ari" in screen.db.world.actors,"Accept example"):return
	submit("Inspect Ari's patrol.")
	b=screen.travel_board
	if not check(b!=null,"Saved patrol"):return
	b.reveal()
	check(screen.focus.get("id")=="ari" and screen.travel_board==null,"Reveal in scene")
	var checks="Check Ari's patrol.\nCheck Neri's patrol.\nCheck Ari's route to Crossing."
	var outcome=await Checks.run(root,screen.db.world,checks)
	if check(outcome.passed,"Saved checks "+str(outcome).left(180)):
		check(outcome.results[0].simulated_seconds>20 and outcome.results[1].simulated_seconds>30,"Two simulated circuits")
		check(outcome.results[2].legs==1,"Named route")
	var duplicate=screen.db.world.duplicate(true)
	duplicate.actors.neri.name="Ari"
	check(not Travel.resolve(duplicate,"actors","Ari") and Travel.resolve(duplicate,"actors","actors.ari")=="ari","Ambiguous names")
	submit("Set the elevation of Crossing to 7.")
	if not check(not screen.pending.is_empty(),"Break the bridge "+screen.note.text):return
	screen._travel({"actor":"ari","mode":"patrol"})
	b=screen.travel_board
	check(b!=null and b.report.has("error") and b.report.get("completed")==0,"Disconnected bridge")
	b.run_check()
	check(not b.check_result.text.begins_with("Passed"),"Blocked check")
	await hold("blocked")
	b.dismiss()
	var failed=await Checks.run(root,screen.pending.world,checks)
	check(not failed.passed and not failed.results[0].passed and failed.results[1].passed,"Ground route still clear")
	screen._discard()
	check(screen.db.world.props.crossing.elevation==4,"Discard")
	screen._simulate(0)
	screen._simulate(5)
	check(screen.rehearsal.data.sim.actors.ari.elevation>3.5,"Simulation inspector changes height")
	check(screen.stage.handles["actors.ari"].node.position.y>3.5,"Scene shows simulated height")
	submit("Schedule Ari at 08:00 to Crossing for Carry.\nSchedule Ari at 18:00 to East for Rest.")
	if not check(not screen.pending.is_empty(),"Schedule preview "+screen.note.text):return
	screen._travel({"actor":"ari","mode":"schedule"})
	b=screen.travel_board
	if not check(b!=null and b.report.get("passed",false),"Scheduled route"):return
	b.select_stop(2)
	b.run_check()
	check(b.check_result.text.begins_with("Passed") and b.report.completed==3,"Test schedule")
	await hold("schedule")
	b.dismiss()
	var interrupted=await Checks.run(root,screen.pending.world,"Check Ari's patrol.")
	check(not interrupted.passed and "priority" in interrupted.results[0].reason,"Overrides")
	screen._discard()
	check(not screen.db.world.actors.ari.has("schedule"),"Proposal did not change saved route")

