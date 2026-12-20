extends SceneTree
const Studio=preload("res://addons/grove/studio.gd")
const Store=Studio.Store
var folder="user://recovery-board-%s-%s"%[OS.get_process_id(),Time.get_ticks_usec()]
var path=folder+"/game.json"
var checks=0
var failed=0

func check(ok:bool,why:String)->bool:
	checks+=1
	if not ok:
		failed+=1
		printerr("FAILED ",why)
	return ok

func _init():run.call_deferred()

func run():
	var original=FileAccess.get_sha256(Store.WORLD)
	if not check(DirAccess.make_dir_absolute(folder)==OK and Store.export_world(Store.blank(),path)=="","Private world"):
		quit(1)
		return
	var db=Store.new(path)
	check(db.open()=="","Open fixture")
	var suite=FileAccess.open(Store.Recovery.checks_path(path),FileAccess.WRITE)
	suite.store_string("Check the world.\n")
	suite.close()
	for name in ["Rooftop Café","Station Square","Last Train","October Lights","Clock Tower"]:
		var w=db.world.duplicate(true)
		w.title=name
		for j in 4:
			var i=w.props.size()
			w.props["light%d"%i]={"name":"Light %d"%i,"kind":"lantern","zone":"main","pos":[i*1.5,0]}
		for j in 2:
			var i=w.actors.size()
			w.actors["traveler%d"%i]={"name":"Traveler %d"%i,"zone":"main","pos":[i*2,4]}
		check(db.commit(w,db.revision)=="","Create "+name)
	var screen=Studio.new()
	screen.db=db
	root.add_child(screen)
	screen.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	screen._file_command(56)
	await process_frame
	var board=screen.get_node_or_null("GroveRecovery")
	if check(board!=null and board.report.backups.size()==5 and not screen.full_screen.visible,"Project menu opens five versions"):
		board._review(board.report.backups[2])
		check(board.action.visible and db.world.title=="Clock Tower","Review alone never restores")
		board.cancel.pressed.emit()
		check(not board.action.visible and db.world.title=="Clock Tower","Cancel keeps the same world")
		board._review(board.report.backups[1])
		for i in 5:await process_frame
		var args=OS.get_cmdline_user_args()
		if "--capture" in args and DisplayServer.get_name()!="headless":
			await RenderingServer.frame_post_draw
			root.get_texture().get_image().save_png(args[args.find("--capture")+1])
		board.action.pressed.emit()
		await process_frame
		check(screen.full_screen.visible and db.world.title=="Last Train" and screen.zone=="main","Confirmation refreshes the scene")
		check(db.history.is_empty() and screen.get_node_or_null("GroveRecovery")==null,"Undo and panel cleared")
	screen.free()
	await process_frame
	var corrupted=FileAccess.open(path,FileAccess.WRITE)
	corrupted.store_string("broken")
	corrupted.close()
	screen=Studio.new()
	screen.db=Store.new(path)
	root.add_child(screen)
	screen.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	check(not screen.db.failure.is_empty(),"Startup sees damaged root")
	screen._recovery()
	await process_frame
	board=screen.get_node_or_null("GroveRecovery")
	if check(board!=null and not board.report.backups.is_empty(),"Earlier versions remain available"):
		board._review(board.report.backups[0])
		board._commit()
		check(screen.db.world.title=="Clock Tower" and not screen.db.failure and screen.full_screen.visible,"Recovery after startup failure")
	screen.free()
	for i in 4:await process_frame
	preload("res://tests/recovery_cleanup.gd").remove(path)
	for part in DirAccess.get_files_at(folder):DirAccess.remove_absolute(folder.path_join(part))
	check(DirAccess.remove_absolute(folder)==OK,"Private world removed")
	check(FileAccess.get_sha256(Store.WORLD)==original,"Bundled world unchanged")
	print("Recovery Studio · %d checks, %d failures"%[checks,failed])
	quit(int(failed>0))
