extends SceneTree
## External player probe. No model, editor, writes to player data or teleports.
## Use --main-pack Rain-Organ.pck --script /absolute/long_walk.gd -- /saves
const Locales=preload("res://runtime/locales.gd")
const SPEED=3.65
var game
var ticks=0
var meters=0.0
var folder:String
var report={"checks":0,"errors":[],"events":{},"segments":[],"restored":[],"visited":[],"readings":[]}

func _initialize():_run.call_deferred()

func check(ok:bool,what:String)->bool:
	report.checks+=1
	if not ok:
		report.errors.append(what)
	return ok

func mark(label:String):
	report.events[label]={"tick":ticks,"draw":Engine.get_frames_drawn(),"zone":game.state.data.zone}
	if game.state.data.zone not in report.visited:report.visited.append(game.state.data.zone)

func key(code:Key,down:bool):
	var e=InputEventKey.new()
	e.keycode=code
	e.physical_keycode=code
	e.pressed=down
	Input.parse_input_event(e)
	Input.flush_buffered_events()

func wait(n:int):
	for i in n:
		await physics_frame
		ticks+=1

func press(code:Key):
	key(code,true)
	await wait(2)
	key(code,false)
	await wait(3)

func interact(id:String)->bool:
	if not check(game.target_id==id,"Expected "+id+" but facing "+game.target_id+" from "+str(game.player.position)):return false
	await press(KEY_E)
	return check(game.partition_error=="","World pages mounted after "+id)

func move(code:Key,meters_requested:float)->bool:
	var from=game.player.position
	var count=roundi(meters_requested*60.0/SPEED)
	key(code,true)
	await wait(count)
	key(code,false)
	await wait(10)
	var distance=game.player.position.distance_to(from)
	meters+=distance
	report.segments.append({"key":OS.get_keycode_string(code),"zone":game.state.data.zone,"tick":ticks,"m":snappedf(distance,0.001)})
	return check(absf(meters_requested-distance)<0.12,"Unexpected obstacle walking "+OS.get_keycode_string(code)+" from "+str(from)+" to "+str(game.player.position))

func dialogue(id:String,variant:String="")->bool:
	if not check(game.panel=="dialogue" and game.state.data.talk==id,"Expected an open conversation at "+id):return false
	var shown=Locales.resolve(game.state.world,id,game.state)
	report.readings.append({"line":id,"variant":shown.get("variant_id","base"),"text":shown.text})
	return check(shown.get("variant_id","")==variant,"Correct variant at "+id)

func opening()->bool:
	mark("spawn")
	if not await move(KEY_W,6.9):return false
	if not await interact("begin"):return false
	mark("reed1")
	if not await interact("keeper1") or not dialogue("note1"):return false
	mark("decision")
	await wait(84)
	await press(KEY_2)
	if not check(game.state.data.flags.get("high1")==true and game.panel=="","High first note"):return false
	mark("advance")
	if not await move(KEY_D,1.32) or not await move(KEY_W,6.2) or not await move(KEY_A,1.32):return false
	if not await interact("onward1"):return false
	if not check(game.state.data.zone=="reed2","First gate unlocked."):return false
	if not await interact("keeper2") or not dialogue("note2","echo"):return false
	mark("echo")
	await wait(96)
	await press(KEY_1)
	return check(game.state.data.flags.get("high2")==false and game.state.data.flags.high1,"The low response preserves the first high note.")

func restore(branch:String)->bool:
	var high=branch=="Glass"
	var zone=branch.to_lower()
	var file=folder.path_join("Before-"+branch+".json")
	var digest=FileAccess.get_sha256(file)
	var old=JSON.parse_string(FileAccess.get_file_as_string(file))
	if not check(old is Dictionary and old.get("world")!=game.state._world_hash and old.get("world")==game.state.world.migrations[0].source[1],"Old game fingerprint for "+branch):return false
	var err=game.quickload(file)
	if not check(err=="","Recover old "+branch+" game. "+err):return false
	await wait(5)
	var d=game.state.data
	if not check(d.zone=="reed240" and d.flags.size()==478 and d.flags.high1==high and not d.flags.has("played240"),"Resume before last decision."):return false
	if not dialogue("note240","first" if high else ""):return false
	mark(zone+"_restore")
	await wait(92)
	await press(KEY_1)
	if not check(game.panel=="" and game.state.data.flags.get("high240")==false and game.state.data.flags.high1==high,"Same final choice for "+branch):return false
	mark(zone+"_walk")
	var side=KEY_D if high else KEY_A
	if not await move(side,1.45) or not await move(KEY_W,6.7) or not await move(side,1.55):return false
	if not await interact(zone+"gate"):return false
	if not check(game.state.data.zone==zone,"Enter expected ending "+zone):return false
	mark(zone+"_arrival")
	await wait(20)
	var id="chime" if high else "downpour"
	if not await interact(id):return false
	mark(zone+"_ending")
	if not check(game.panel=="note" and game._log_entry==game.state.world.props[id].text and game._log_entry!="","Read ending "+zone):return false
	report.restored.append({"slot":file.get_file(),"sha256":digest,"zone":zone,"first_high":high,"last_high":game.state.data.flags.high240,"coda":game._log_entry})
	await wait(90)
	await press(KEY_ESCAPE)
	return check(game.panel=="" and digest==FileAccess.get_sha256(file),"Original save remains unchanged.")

func _run():
	var args=OS.get_cmdline_user_args()
	if not check(args.size()==1 and args[0].is_absolute_path(),"Provide the absolute test save directory."):return finish()
	folder=args[0]
	if not check(str(ProjectSettings.get_setting("application/config/custom_user_dir_name","")).begins_with("GroveGames/"),"Launch the standalone pack."):return finish()
	game=load("res://main.tscn").instantiate()
	game.save_prefix="user://organ-trial-%d-"%Time.get_ticks_usec()
	root.add_child(game)
	await wait(12)
	if not check(game._active and game.panel=="" and game.props.has("begin") and game.state.world.get("migrations",[]).size()==1,"Run this test with the revised Rain Organ pack."):return finish()
	report.world=game.state._world_hash
	if not check(not game.state.world.has("lore") and not game.state.world.theme.has("notes") and not game.state.world.theme.has("voice"),"Editor metadata excluded."):return finish()
	if not check(Engine.physics_ticks_per_second==60,"Expected 60 Hz physics."):return finish()
	if not await opening():return finish()
	for branch in ["Rain","Glass"]:
		if not await restore(branch):return finish()
	var stats=game.partition_stats()
	report.pages=stats
	check(stats.peak<=stats.capacity and stats.evictions>0 and game.partition_error.is_empty(),"Bounded page cache and successful evictions.")
	mark("complete")
	await wait(12)
	finish()

func finish():
	report.meters=snappedf(meters,0.001)
	report.ticks=ticks
	report.draws=Engine.get_frames_drawn()
	report.passed=report.errors.is_empty() and report.has("pages")
	if is_instance_valid(game):game.free()
	print("LONG_WALK ",JSON.stringify(report))
	quit(int(not report.passed))
