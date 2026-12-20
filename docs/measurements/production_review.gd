extends SceneTree
## Exercise the bundled sample and its saved checks through a disposable Studio.
## The rehearsals run game logic. They do not test locomotion or rendering.
const Studio=preload("res://addons/grove/studio.gd")
const Store=preload("res://addons/grove/workspace.gd")
const GameChecks=preload("res://addons/grove/game_checks.gd")
const SAMPLE="res://examples/production/rain_organ.json"
const SUITE="res://examples/production/rain_organ.checks.txt"
const DECISION='Remember decision first_note about dialogue.note1, props.raingate, props.glassgate: "Only the first note decides which city wakes.".'
var folder="user://production-review-%d-%d"%[OS.get_process_id(),Time.get_ticks_usec()]
var file=folder+"/game.json"
var screen
var data={"errors":[],"checks":0,"failures":0}
var completed=false

func _init():run.call_deferred()

func check(ok:bool,label:String)->bool:
	data.checks+=1
	if not ok:
		data.failures+=1
		data.errors.append(label)
	return ok

func run():
	var original={}
	for path in [Store.WORLD,SAMPLE,SUITE]:original[path]=FileAccess.get_sha256(path)
	if check(DirAccess.make_dir_absolute(folder)==OK,"Private project"):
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
		check(DirAccess.remove_absolute(folder)==OK,"Cleaned project")
	for path in original:check(original[path]==FileAccess.get_sha256(path),"Unchanged "+path)
	check(completed,"Completed scenario")
	data.passed=data.failures==0
	print("PRODUCTION_REVIEW ",JSON.stringify(data))
	quit(int(not data.passed))

func send(text):
	screen.input.text=text
	await screen._submit()
	return screen.continuity_board

func commit(text):
	var before=screen.db.revision
	await send(text)
	if not check(screen.pending and before==screen.db.revision,"Preview "+text):return false
	screen._accept()
	var saved=screen.db.revision
	if not check(not screen.pending and before!=saved,"Accepted "+text):return false
	screen._file_command(4)
	return check(not screen.db.failure and screen.db.revision==saved and saved==FileAccess.get_sha256(file),"Reopened "+text)

func trace():
	var board=await send("Trace impact of flags.high1.")
	if not check(board and board.report.get("kind")=="impact","Trace flag in Studio"):return
	data.routes=[]
	for door in ["props.glassgate","props.raingate"]:
		var found=false
		for i in board.report.rows.size():
			if board.report.rows[i].key!=door:continue
			if not check(board.buttons_by_id.has(i),"Visible "+door):break
			board.buttons_by_id[i].emit_signal("pressed")
			check(board.selected==i and board.path==["flags.high1",door],"Route to "+door)
			data.routes.append(board.path.duplicate())
			found=true
			break
		check(found,"Found "+door)
	board.dismiss()

func review(stage:String):
	var broken=stage=="broken"
	var saved=screen.db.revision
	var board=await send("Review continuity.")
	if not check(board and board.report.get("kind")=="audit","Open audit "+stage):return
	var report=board.report
	var stats={"findings":report.total,"reachable_zones":report.reachable_zones,
		"unreachable_zones":report.unreachable_zones,"reachable_lines":report.reachable_dialogue,
		"unreachable_lines":screen.db.world.dialogue.size()-report.reachable_dialogue,
		"reachable_choices":report.reachable_choices,"protected":report.protected}
	data[stage]=stats
	check(stats.findings==(243 if broken else 0),"Findings "+stage)
	check(stats.reachable_zones==(121 if broken else 243),"Reachable zones "+stage)
	check(stats.unreachable_zones==(122 if broken else 0),"Lost zones "+stage)
	check(stats.reachable_lines==(120 if broken else 240),"Reachable lines "+stage)
	check(stats.unreachable_lines==(120 if broken else 0),"Lost lines "+stage)
	check(stats.reachable_choices==(240 if broken else 480),"Choices "+stage)
	check(stats.protected==24,"Protected texts "+stage)
	if broken and check(not report.rows.is_empty(),"Gate diagnosis"):
		stats.first=report.rows[0].key
		stats.reason=report.rows[0].reason
		check(stats.first=="props.onward120" and "circular dependency" in stats.reason,"Identify self-lock")
	board.dismiss()

	var result=await GameChecks.run(root,screen.db.world,FileAccess.get_file_as_string(SUITE))
	if not check(not result.has("error") and result.results.size()==8,"Read saved checks "+stage+" "+result.get("error","")):return
	stats.game_checks=result.results.size()
	stats.failed=[]
	stats.steps=[]
	stats.scenes=[]
	for row in result.results:
		if not row.passed:stats.failed.append(row.kind)
		if row.kind=="rehearsal":
			stats.steps.append(row.steps)
			stats.scenes.append(row.zone)
			check(row.passed!=broken,"Rehearsal result "+stage)
	check(result.passed!=broken,"Saved suite "+stage)
	check(stats.failed==(["continuity","rehearsal","rehearsal"] if broken else []),"Exact failures "+stage)
	check(stats.steps==([361,361] if broken else [729,728]),"Rehearsal steps "+stage)
	check(stats.scenes==(["reed120","reed120"] if broken else ["glass","rain"]),"Final scenes "+stage)
	check(saved==screen.db.revision and saved==FileAccess.get_sha256(file) and not screen.pending,"Read-only review "+stage)

func exercise():
	await process_frame
	if not await commit("Open the Rain Organ example."):return
	var original=screen.db.revision
	check(screen.db.world.zones.size()==243 and screen.db.world.actors.size()==240,"Opened full sample")
	await trace()
	await review("healthy")
	if not await commit("Require played121 is true for props.onward120."):return
	check(screen.db.world.props.onward120.requires.flags=={"played121":true},"Future flag saved")
	await review("broken")
	if not await commit("Require played120 is true for props.onward120."):return
	check(screen.db.world.props.onward120.requires.flags=={"played120":true},"Local flag restored")
	await review("repaired")
	data.restored=screen.db.revision==original
	check(data.restored,"Exact restoration")
	if not await commit(DECISION):return
	var board=await send("Recall project memory.")
	if not check(board and board.report.get("total")==1 and screen.db.world.get("memory",{}).has("first_note"),"Recall decision"):return
	data.decision=board.report.rows[0].kind
	data.watched=screen.db.world.memory.first_note.watch.size()
	check(data.decision=="current" and data.watched==3,"Three watched records")
	board.dismiss()
	completed=true
