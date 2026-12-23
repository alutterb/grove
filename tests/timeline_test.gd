extends SceneTree
const Store = preload("res://addons/grove/workspace.gd")
const Studio = preload("res://addons/grove/studio.gd")
const Brief = preload("res://addons/grove/brief.gd")
var checks=0
var failures=0
func _init(): call_deferred("run")

func expect(ok:bool,desc:String):
	checks+=1
	if not ok:
		printerr("FAILED ",desc)
		failures+=1

func run():
	var path="user://timeline-%s.json"%Time.get_ticks_usec()
	var f=FileAccess.open(path,FileAccess.WRITE)
	f.store_string(Store.encode(Store.blank()))
	f.close()
	var s=Studio.new()
	s.db=Store.new(path)
	root.add_child(s)
	s.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	await process_frame
	s._file_command(14)
	expect("Clock stopped" in s.info.get_parsed_text(),"blank sky")
	var tides=Brief.compile(FileAccess.get_file_as_string("res://examples/tidewatch.brief.txt"),Store.blank())
	s._preview(tides.world,{},[],true)
	expect(s.pending.world.title=="Tidewatch" and s.pending.world.simulation.streaming.enabled,"compiled sample")
	var pose=s.stage.handles["actors.lio"].node.position
	var rev=s.db.revision
	var proposed=s.pending.world.duplicate(true)
	s._follow("time")
	expect("05:30" in s.info.get_parsed_text(),"clock")
	s._follow("skip:5")
	expect("06:00" in s.info.get_parsed_text() and s.rehearsal.data.sim.minute==360,"advance")
	expect(s.stage.handles["actors.lio"].node.position!=pose,"viewport updated")
	s._follow("skip:30")
	expect("open the station" in s.info.get_parsed_text(),"schedule changed")
	expect(s.seconds_shown==35 and s.rehearsal.data.sim.minute==540,"skips add up")
	expect(s.db.revision==rev and s.pending.world==proposed,"simulation isolated")
	s._follow("time")
	expect(s.seconds_shown==0 and s.stage.handles["actors.lio"].node.position==pose,"reset")
	s._follow("changes")
	expect(s.rehearsal==null,"preview released")
	s._accept()
	s._select("actors","lio")
	expect("06:30" in s.info.get_parsed_text() and "guide the boats" in s.info.get_parsed_text(),"inspect schedule and flag")
	s._file_command(14)
	s._follow("skip:5")
	s._follow("details")
	expect(s.stage.handles["actors.lio"].node.position==pose and s.db.world.actors.lio.pos==[4.0,0.0],"return to original pose")
	s.input.text="Set clock rate to 3 minutes per second."
	s._submit()
	expect(s.pending.world.simulation.rate==3 and s.pending.world.simulation.streaming.enabled,"one-field proposal")
	s._accept()
	s._history(true)
	expect(s.db.world.simulation.rate==6,"undo restores clock")
	var winds=Brief.compile(FileAccess.get_file_as_string("res://examples/crosswinds.brief.txt"),Store.blank())
	s._preview(winds.world,{},[],true)
	s._follow("time")
	s._follow("skip:30")
	expect(s.rehearsal.data.rep.get("leeward")==3 and "Leeward" in s.info.get_parsed_text(),"hourly drift")
	s._discard()
	expect(s.db.world.title=="Tidewatch" and s.rehearsal==null,"discard releases preview")
	s.free()
	for suffix in ["",".bak"]:
		if FileAccess.file_exists(path+suffix): DirAccess.remove_absolute(path+suffix)
	print("Timeline %d checks, %d failures"%[checks,failures])
	quit(int(failures>0))
