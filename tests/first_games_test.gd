extends SceneTree
## Exercise Studio in three private projects. Optionally retain the playable
## packs, design JSON and checks via -- --first-games-out /new/path.
const Studio=preload("res://addons/grove/studio.gd")
const Store=preload("res://addons/grove/workspace.gd")
const GAMES={"tin_orchard":"Tin Orchard","paper_moon":"Paper Moon","bell_sprint":"Bell Sprint"}
const EXAMPLES="res://examples/first_games/"
var checks=0
var failures=0
var keep=false
var out="user://first-games-%s-%s"%[OS.get_process_id(),Time.get_ticks_usec()]
var results=[]
var ui
var started:int

func _init():run.call_deferred()

func check(ok:bool,label:String)->bool:
	checks+=1
	if not ok:
		failures+=1
		push_error(label)
	return ok

func run():
	var args=OS.get_cmdline_user_args()
	var slot=args.find("--first-games-out")
	if slot>=0:
		if slot+1>=args.size() or not args[slot+1].is_absolute_path():
			printerr("Pass a new absolute directory after --first-games-out.")
			quit(2)
			return
		out=args[slot+1].simplify_path()
		keep=true
	if not check(DirAccess.make_dir_absolute(out)==OK,"Choose a new output folder with an existing parent."):
		quit(1)
		return
	var original=FileAccess.get_sha256(Store.WORLD)
	for key in GAMES:
		var folder=out.path_join(key)
		var path=folder.path_join("game.json")
		if not check(DirAccess.make_dir_absolute(folder)==OK,"Create isolated project"):break
		if not check(Store.export_world(Store.blank(),path)=="","Start empty"):break
		started=Time.get_ticks_msec()
		await open_studio(path)
		await exercise(key,folder,path)
		await close_studio()
		if not keep:
			for name in DirAccess.get_files_at(folder):DirAccess.remove_absolute(folder.path_join(name))
			preload("res://tests/recovery_cleanup.gd").remove(path)
			check(DirAccess.remove_absolute(folder)==OK,"Remove scratch files")
	check(FileAccess.get_sha256(Store.WORLD)==original,"Main project unchanged")
	check(results.size()==GAMES.size(),"Finished all three games")
	if keep:
		var file=FileAccess.open(out.path_join("studio.json"),FileAccess.WRITE)
		if check(file!=null,"Open results file"):
			file.store_string(JSON.stringify({"godot":Engine.get_version_info().string,"games":results,"passed":failures==0},"  ")+"\n")
			file.close()
	else:check(DirAccess.remove_absolute(out)==OK,"Remove scratch directory")
	print("First games · %d checks, %d failures"%[checks,failures])
	quit(int(failures>0))

func open_studio(path:String):
	ui=Studio.new()
	ui.db=Store.new(path)
	root.add_child(ui)
	ui.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for i in 2:await process_frame
	ui.provider.select(0)
	ui._mode(0)

func close_studio():
	ui.free()
	ui=null
	for i in 3:await process_frame

func exercise(key:String,folder:String,path:String):
	print("FIRST_GAME ",key)
	var prompt=FileAccess.get_file_as_string(EXAMPLES+key+".txt").strip_edges()
	var suite=FileAccess.get_file_as_string(EXAMPLES+key+".checks.txt").strip_edges()
	var saved=folder.path_join("checks.txt")
	var base=FileAccess.get_sha256(path)
	check(not ui.db.world.props and ui.db.world.zones.main.style=="empty","Empty sky in "+key)
	if not check(prompt!="" and suite!="","Read "+key+" example and checks"):return
	ui.input.text=prompt
	await ui._submit()
	if not check(ui.pending.has("world"),key+" preview · "+ui.note.text):return
	var reviewed=Store.encode(ui.pending.world)
	var draft=Store.parse(reviewed) # Disk JSON normalizes nested integer arrays.
	var changes=ui.pending.diff.size()
	check(draft.title==GAMES[key] and changes>0 and not ui.pending.replace,"English edits the blank design")
	ui._follow("changes")
	check(ui.heading.text.begins_with("REVIEW") and ui.apply_btn.visible and not ui.apply_btn.disabled,"Review available")
	check(ui.db.history.is_empty() and FileAccess.get_sha256(path)==base,"Preview has no project writes")
	ui.apply_btn.pressed.emit()
	if not check(ui.pending.is_empty() and ui.db.history.size()==1 and ui.db.revision!=base,"Apply and save · "+ui.note.text):return
	var revision=ui.db.revision
	check(FileAccess.get_file_as_string(path)==reviewed,"Saved bytes match the exact review")
	await close_studio()
	await open_studio(path)
	if not check(ui.db.revision==revision and Store.compare(draft,ui.db.world).is_empty(),"Fresh Studio reads the reviewed revision"):return

	# Confirm that an edit to the selected object is reversible after reopening.
	var target={"tin_orchard":"press","paper_moon":"ink","bell_sprint":"go"}[key]
	ui._select("props",target)
	ui.input.text="Color it purple."
	await ui._submit()
	if not check(ui.pending.has("world") and ui.pending.diff.size()==1,"Object-only second proposal · "+ui.note.text):return
	ui.dismiss_btn.pressed.emit()
	check(not ui.pending and ui.db.revision==revision and FileAccess.get_sha256(path)==revision,"Discard leaves the applied game intact")

	ui.input.text="Open game checks."
	await ui._submit()
	var board=ui.checks_board
	if not check(board!=null,"Open checks in English"):return
	board.edit.text=suite
	await process_frame
	await board.run_checks()
	if not check(board.report.get("passed",false),key+" checks · "+board.note.text+" "+str(board.report.get("results",[])).left(800)):return
	var rows=[]
	for line in board.report.results:
		rows.append(line.detail)
	check(rows.size()==suite.split("\n").size(),"All instructions ran")
	check(not FileAccess.file_exists(saved) and not board.save_button.disabled,"Passing suite can be saved")
	board.save_button.pressed.emit()
	check(FileAccess.get_file_as_string(saved)==suite+"\n","Checks saved next to design")
	board.dismiss()
	if not check(not ui.checks_board,"Return to scene"):return
	ui._file_command(40)
	check(ui.checks_board.edit.text==suite,"Reopened checks match")
	ui.checks_board.dismiss()
	check(FileAccess.get_sha256(path)==revision,"Checks preserve design")

	var exported=folder.path_join(key+".json")
	ui._export(exported)
	var copy=Store.read_world(exported)
	check(copy.has("world") and Store.compare(draft,copy.world).is_empty(),"Exported JSON round-trips")
	var pack=folder.path_join(key+".pck")
	ui._pack_game(pack)
	if not check(FileAccess.file_exists(pack) and ui.heading.text=="GAME EXPORTED","Pack playable game · "+ui.note.text):return
	var handle=FileAccess.open(pack,FileAccess.READ)
	check(handle.get_buffer(4).get_string_from_ascii()=="GDPC","Godot pack header")
	var bytes=handle.get_length()
	handle.close()
	var report={"id":key,"title":draft.title,"changes":changes,"rows":rows,"bytes":bytes,"elapsed_ms":Time.get_ticks_msec()-started,"world_revision":revision,"pack_sha256":FileAccess.get_sha256(pack)}
	results.append(report)
	print("FIRST_GAME_STUDIO ",JSON.stringify(report))
