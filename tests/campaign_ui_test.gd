extends "res://tests/walk_test.gd"
const Studio=preload("res://addons/grove/studio.gd")
const Store=preload("res://addons/grove/workspace.gd")
const Brief=preload("res://addons/grove/brief.gd")
var failures=0
var editor_checks=0
func expect(good:bool,why:String):
	editor_checks+=1
	if not good:
		failures+=1
		push_error(why)

func _run():
	var path=slot+".tmp"
	var f=FileAccess.open(path,FileAccess.WRITE)
	f.store_string(Store.encode(Store.blank()))
	f.close()
	var s=Studio.new()
	s.db=Store.new(path)
	root.add_child(s)
	s.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	await process_frame
	var compiled=Brief.compile(FileAccess.get_file_as_string("res://examples/signal_atlas.brief.txt"),Store.blank())
	s._preview(compiled.world,{},[],true)
	expect(s.pending.get("world",{}).get("title")=="Signal Atlas","load from menu")
	s._follow("campaign")
	expect("Before departure" in s.info.get_parsed_text() and "en, es" in s.info.get_parsed_text(),"inspect pending slots and locales")
	s._follow("facts")
	expect("Stillwater" in s.info.get_parsed_text() and "props.log.text" in s.info.get_parsed_text(),"cited fact")
	s._follow("audit")
	expect("error" not in s.audit_report and s.audit_report.regions.size()==2 and s.audit_report.findings.is_empty(),"audit proposed regions")
	s._accept()
	var old=s.db.revision
	for query in ["Find facts about harbor","Audit campaign with 400 states","Audit dependencies","Audit deadlocks","Audit rewards"]:
		s.input.text=query
		await s._submit()
		expect(not s.pending and s.db.revision==old,"inspect without mutation")
		if query.begins_with("Find"): expect("Stillwater" in s.info.get_parsed_text(),"inspect using English")
		else: expect(not "error" in s.audit_report and "Campaign audit" in s.info.get_parsed_text(),"show "+query)
	s.input.text='Set the text of Log to "The tide has turned."'
	await s._submit()
	expect(s.pending and "Stale source" in str(s.pending.warnings),"preview shows source drift")
	s.free()
	await process_frame
	game=Game.new()
	game._world_path=path
	game.save_prefix=slot+"-cp5-"
	root.add_child(game)
	await _wait(9)
	await _tap(KEY_ESCAPE)
	game._on_command("language",null)
	_check(game.hud.language=="es","toggle Spanish")
	game._on_command("slots",null)
	_check(game.panel=="slots" and game.hud.allow_write,"slots visible")
	game._on_command("save_named",0)
	var stored=game.hud.slot_rows[0].path
	_check(game.hud.slot_rows[0].valid and FileAccess.file_exists(stored),"first named save")
	await _tap(KEY_ESCAPE)
	_check(game.panel=="pause","back to pause")
	await _tap(KEY_ESCAPE)
	await _use("actors","pia",1.4)
	await _choose(1,"")
	_check(game.state.data.flags.promised,"localized choice")
	await _tap(KEY_ESCAPE)
	game._on_command("slots",null)
	game._on_command("save_named",0)
	_check(game.hud.slot_rows[0].backup,"replace leaves backup")
	f=FileAccess.open(stored,FileAccess.WRITE)
	f.store_string("{")
	f.close()
	game.open_panel("slots")
	_check(not game.hud.slot_rows[0].valid and game.hud.slot_rows[0].backup,"damaged latest save")
	game._on_command("restore_previous",0)
	_check(game.panel=="" and not game.state.data.flags.get("promised",false),"recover earlier state through menu")
	game.saves.due(119.99)
	await _wait(3)
	var rows=game.saves.rows(game.state)
	_check(rows[2].valid and not rows[3].valid,"timer triggers exactly once")
	for row in rows:
		for suffix in ["",".bak",".tmp",".bak.tmp"]:
			if FileAccess.file_exists(row.path+suffix): DirAccess.remove_absolute(row.path+suffix)
	game.free()
	for i in 10:
		OS.delay_msec(10)
		await process_frame
	_cleanup()
	if FileAccess.file_exists(path+".bak"): DirAccess.remove_absolute(path+".bak")
	print("Campaign editor and player · %d checks, %d failures"%[editor_checks+checks,failures+int(failed)])
	quit(int(failures>0 or failed))
