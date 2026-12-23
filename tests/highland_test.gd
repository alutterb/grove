extends "res://tests/walk_test.gd"
## Save a landscape assembled by the actual studio and finish it using keys.
## --capture holds the views for a Godot Movie Maker recording.
const Studio=preload("res://addons/grove/studio.gd")
const Store=preload("res://addons/grove/workspace.gd")
const Brief=preload("res://addons/grove/brief.gd")
var capture="--capture" in OS.get_cmdline_user_args()
var path=slot+".design"

func _hold(frames:int):
	await _wait(frames if capture else 3)

func _run() -> void:
	var f=FileAccess.open(path,FileAccess.WRITE)
	f.store_string(Store.encode(Store.blank()))
	f.close()
	var desk=Studio.new()
	desk.db=Store.new(path)
	root.add_child(desk)
	desk.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	await _hold(68)
	var compiled=Brief.compile(FileAccess.get_file_as_string("res://examples/ridge_house.brief.txt"),Store.blank())
	desk._preview(compiled.world,{},[],true)
	if not desk.pending:
		push_error(desk.info.get_parsed_text())
		quit(1)
		return
	desk.stage.home()
	await _hold(102)
	desk._follow("sites")
	var original=desk.info.get_parsed_text()
	await _hold(136)
	desk._accept()
	desk._select("props","haven")
	desk.stage.frame_selected()
	desk.input.text="Set the doorway width of Haven to 3.6 meters.\nSet the biome of Main to snow."
	await _hold(135)
	await desk._submit()
	if not desk.pending:
		push_error(desk.info.get_parsed_text())
		quit(1)
		return
	desk._follow("sites")
	var edited=desk.info.get_parsed_text()
	await _hold(100)
	desk.stage.home()
	await _hold(96)
	desk._accept()
	desk.hide()
	desk.stage.vp.render_target_update_mode=SubViewport.UPDATE_DISABLED
	game=Game.new()
	game._world_path=path
	game.save_prefix=slot+"-ridge-"
	root.add_child(game)
	await _wait(15)
	_check("Meadow" in original and "Snow" in edited and "3.6 m doorways" in edited,"Inspect the pending site edit")
	_check("Haven" in original and "triangles" in original and "ground 4.00 m" in original,"Inspect foundation and mesh costs")
	var w=game.state.world
	_check(w.zones.main.terrain.biome=="snow" and w.props.haven.building.door_width==3.6,"Apply and load a two-line edit")
	_check(w.enemies.is_empty(),"Combat-free sample")
	_check(game.props.vessel.get_meta("grove_lod",[]).size()==3,"Detail variants mounted")
	_check(absf(game.props.haven.position.y-4)<0.01 and is_equal_approx(game.actors.reed.position.y,4),"Lodge and keeper grounded")
	_check(game.player.is_on_floor() and game.player.position.y<1,"Spawn at the foot of the hill")
	await _turn(0,0.13)
	await _hold(90)
	await _use("props","signal",1.12)
	_check(game.panel=="dialogue","Read the hint")
	await _hold(148)
	await _tap(KEY_ESCAPE)
	await _walk(0,3.8)
	var before=game.player.position
	_check(before.y>1 and before.y<3.9,"Climb beyond a meter")
	_check(game.quicksave(slot)=="","Save on an incline")
	await _hold(52)
	await _walk(0,-4.75)
	_check(absf(game.player.position.y-4)<0.1,"Reach the pad")
	await _hold(68)
	await _walk(0,-7.65)
	await _turn(-0.96,-0.04)
	await _hold(58)
	await _turn(0,0)
	await _walk(0,-10.15)
	_check(game.player.is_on_floor() and absf(game.player.position.y-4)<0.1,"Enter through both openings")
	await _focus("props","vessel",1.35)
	await _hold(82)
	await _tap(KEY_E)
	_check(game.state.data.flags.get("restored",false) and game.panel=="dialogue","Complete the trail")
	await _hold(130)
	await _tap(KEY_ESCAPE)
	await _hold(78)
	var reached=game.actors.reed.position
	for i in 450:
		if reached.z < -11.4: break
		await physics_frame
		reached=game.actors.reed.position
	_check(reached.z < -11.4 and absf(reached.y-4.0)<0.1,"Keeper navigates the partition in response")
	await _turn(-1.0,-0.04)
	await _hold(79)
	_check(game.quickload(slot)=="","Reload on the hill")
	await _wait(20)
	_check(game.player.is_on_floor() and game.player.position.distance_to(before)<0.09,"Regain ground at the saved position")
	_check(not game.state.data.flags.get("restored",false),"Restore the unfinished objective")
	await _turn(0,0.11)
	await _hold(82)
	print("Ridge House · %d checks, %d failures · %.1f m · English, cutaway, slope, doors, reaction and restore"%[checks,int(failed),distance])
	desk.free()
	game.free()
	_cleanup()
	for suffix in ["",".bak",".grove-tmp"]:
		if FileAccess.file_exists(path+suffix): DirAccess.remove_absolute(path+suffix)
	await _wait(18)
	await process_frame
	quit(int(failed))
