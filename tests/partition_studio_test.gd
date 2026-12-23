extends "res://tests/walk_test.gd"
## The release recording follows this exact route. Only camera and keyboard
## inputs drive movement, interaction and travel. Save paths are disposable.
const Studio=preload("res://addons/grove/studio.gd")
const Store=preload("res://addons/grove/workspace.gd")
const Brief=preload("res://addons/grove/brief.gd")
const Parts=preload("res://runtime/partitions.gd")
var capture="--capture" in OS.get_cmdline_user_args()
var folder=slot+"-world"
var path=folder+"/Sky.json"
var desk

func _hold(frames:int):
	await _wait(frames if capture else 4)

func _verify(ok:bool,label:String)->bool:
	checks+=1
	if not ok:
		push_error(label+" · "+desk.info.get_parsed_text().left(230))
		failed=true
		quit(1)
	return ok

func _purge(dir:String):
	for file in DirAccess.get_files_at(dir):DirAccess.remove_absolute(dir.path_join(file))
	for subfolder in DirAccess.get_directories_at(dir):_purge(dir.path_join(subfolder))
	DirAccess.remove_absolute(dir)

func _run():
	DirAccess.make_dir_absolute(folder)
	Store.export_world(Store.blank(),path)
	desk=Studio.new()
	desk.db=Store.new(path)
	root.add_child(desk)
	desk.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	await _hold(62)
	var compiled=Brief.compile(FileAccess.get_file_as_string("res://examples/sky_post.brief.txt"),Store.blank())
	desk._preview(compiled.world,{},[],true)
	if not _verify(not desk.pending.is_empty(),"Compile travel brief"):return
	desk.stage.home()
	await _hold(105)
	desk._follow("pages")
	if not _verify(desk.page_map.visible and "16 m cells" in desk.info.get_parsed_text(),"Page map and initial cell size"):return
	var before=desk.page_map.cells.size()
	await _hold(135)
	desk._accept()
	if not _verify(desk.db.check_disk()=="" and desk.stage.limited,"On-disk project and bounded editor preview"):return
	var first=desk.db.revision
	desk.input.text="Set partition size to 8 meters.\nCache 5 world pages."
	await _hold(128)
	await desk._submit()
	if not _verify(desk.pending.get("world",{}).get("partition",{}).get("size")==8 and desk.db.world.partition.size==16,"Preview before publication"):return
	desk._follow("pages")
	await _hold(119)
	var widget=desk.page_map
	if not _verify(widget.cells.size()>before and "5 pages" in desk.info.get_parsed_text(),"Finer map and cache settings"):return
	var key=Vector2i(-1,1)
	var click=InputEventMouseButton.new()
	click.pressed=true
	click.button_index=MOUSE_BUTTON_LEFT
	# Headless dummy rendering does not call draw().
	if widget.step<=0:widget.step=30
	click.position=widget.origin+(Vector2(key-widget.low)+Vector2(.5,.5))*widget.step
	widget._gui_input(click)
	if not _verify(not widget.visible and "Dispatch" in desk.info.get_parsed_text(),"Cell click selects a local list"):return
	await _hold(68)
	desk._accept()
	if not _verify(desk.db.revision!=first and desk.db.world.partition.cache==5,"Accept new page settings"):return
	desk._select("props","depot")
	if not _verify(desk.stage.handles.has("props.depot") and not desk.stage.handles.has("props.dispatch"),"Selecting a remote cell moves the preview window"):return
	# Render each selection before replacing the sky or disabling its viewport.
	await _hold(60)
	desk._reset_camera()
	if not _verify(desk.stage.handles.has("props.dispatch") and not desk.stage.handles.has("props.depot"),"Reset restores the spawn window"):return
	await _hold(28)
	desk.hide()
	desk.stage.vp.render_target_update_mode=SubViewport.UPDATE_DISABLED
	game=Game.new()
	game._world_path=path
	game.save_prefix=slot+"-sky-"
	root.add_child(game)
	await _wait(16)
	_check(game.partition_stats().enabled and game.hud.page_status.capacity==5,"Live page counters")
	_check(not game.state.world.props.bell.has("finish"),"The summit payload is deferred")
	_check(game.player.is_on_floor(),"Grounded at spawn")
	await _hold(88)
	await _use("props","dispatch",1.12)
	_check(game.panel=="dialogue" and game.state.data.flags.get("posted",false),"Accept the dispatch")
	await _hold(131)
	await _tap(KEY_ESCAPE)
	await _walk(0,1.4)
	_check(game.quicksave(slot)=="","Save before the pass")
	var point=game.player.position
	await _hold(46)
	await _walk(0,-18.75)
	_check(game.player.position.y>4.5 and game.partition_stats().cell_z<0,"Ascend across partition boundaries")
	await _hold(59)
	await _use("props","arch",1.45)
	await _wait(18)
	_check(game.state.data.zone=="summit" and game.state.world.props.bell.has("finish"),"Load the destination")
	_check(not game.state.world.props.dispatch.has("color"),"Release the starting record")
	await _hold(85)
	await _walk(0,-0.44)
	await _focus("props","bell",1.35)
	await _hold(56)
	await _tap(KEY_E)
	_check(game.state.data.flags.get("delivered",false) and game.panel=="dialogue","Finish through the real controller")
	await _hold(114)
	await _tap(KEY_ESCAPE)
	await _hold(64)
	var metrics=game.partition_stats()
	_check(metrics.peak<=5 and metrics.evictions>0 and metrics.reads>5,"Real cache turnover")
	_check(game.quickload(slot)=="","Restore before the crossing")
	await _wait(18)
	_check(game.state.data.zone=="main" and game.player.position.distance_to(point)<0.1 and not game.state.data.flags.get("delivered",false),"Restore exact zone, position and progress")
	await _hold(76)
	game.free()
	if not capture: desk.show()
	desk.stage.vp.render_target_update_mode=SubViewport.UPDATE_ALWAYS
	desk._history(true)
	if not _verify(desk.db.world.partition.size==16 and desk.db.revision==first,"Undo recovers the same manifest"):return
	desk._history(false)
	if not _verify(desk.db.world.partition.cache==5,"Redo recovers edited manifest"):return
	var target=folder+"/copy.json"
	desk._export(target)
	if not _verify(Parts.read(target).has("world") and Parts.audit(target,desk.db.revision)=="","Verify export from the editor"):return
	desk._file_command(0)
	desk._accept()
	desk._load_file(target)
	if not _verify(desk.pending.get("world",{}).get("title")=="Sky Post","Import a partitioned copy"):return
	desk._discard()
	var bad=FileAccess.open(path,FileAccess.WRITE)
	bad.store_string("{")
	bad.close()
	desk._file_command(4)
	desk._load_file(path+".bak")
	if not _verify(desk.pending.has("backup"),"Require a reviewed backup on recovery"):return
	desk._accept()
	if not _verify(not desk.db.failure and desk.db.world.title=="Sky Post","Recover the reviewed revision"):return
	# Exercise a multi-page proposal without changing the accepted project.
	if not capture:
		var many=desk.db.world.duplicate(true)
		for index in 166:
			many.props["notice_%d"%index]={"name":"Notice %d"%index,"kind":"box","zone":"main","pos":[index%16-8,index/16+52]}
		desk._preview(many,{},[],true)
		if not _verify("Changes 1–80 of 166" in desk.info.get_parsed_text(),"Large proposal first page"):return
		desk._follow({"review_offset":80})
		if not _verify("Changes 81–160 of 166" in desk.info.get_parsed_text(),"Large proposal second page"):return
		desk._follow({"review_offset":160})
		if not _verify("Changes 161–166 of 166" in desk.info.get_parsed_text(),"Large proposal last page"):return
		desk._discard()
		if not _verify(not desk.db.world.props.has("notice_0"),"Discard covers every page"):return
	# Let the last restored sky finish rendering before releasing the viewport.
	await _wait(12)
	desk.free()
	_cleanup()
	_purge(folder)
	await _wait(20)
	await process_frame
	print("Sky Post · %d checks, %d failures · %.1f m · %d pages peak · editor, travel, save, reimport, recovery"%[checks,int(failed),distance,metrics.peak])
	quit(int(failed))
