extends SceneTree
## Optional UI check and movie route. The two source worlds remain untouched.
const Studio=preload("res://addons/grove/studio.gd")
const Store=preload("res://addons/grove/workspace.gd")
const Parts=preload("res://runtime/partitions.gd")
const SOURCE="res://weather-trial/Weather-Archive.json"
var scratch="user://focus-route-%d-%d"%[OS.get_process_id(),Time.get_ticks_usec()]
var dest=scratch+"/active.json"
var capture="--capture" in OS.get_cmdline_user_args()
var desk
var f
var frame=0
var checks=0
var failures=0
var visits=0
var events={}
var stats={}

func _init():
	start.call_deferred()

func wait_frames(n:int):
	for i in (n if capture else 3):
		await process_frame
		frame+=1

func mark(name:String):
	events[name]=frame
	print("Frame %d · %s"%[frame,name])

func check(ok:bool,why:String):
	checks+=1
	if not ok:
		failures+=1
		push_error(why+"   "+(f.error if f else desk.note.text))
	return ok

func remove_folder(path:String):
	for file in DirAccess.get_files_at(path):DirAccess.remove_absolute(path.path_join(file))
	for sub in DirAccess.get_directories_at(path):remove_folder(path.path_join(sub))
	DirAccess.remove_absolute(path)

func open_studio():
	desk=Studio.new()
	desk.db=Store.new(dest)
	root.add_child(desk)
	desk.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	await wait_frames(4)
	f=desk.focused

func finish():
	await wait_frames(5)
	desk.free()
	await wait_frames(4)
	remove_folder(scratch)
	print("FOCUS_UI ",JSON.stringify({"checks":checks,"failures":failures,"events":events,"observed":stats,"draws":Engine.get_frames_drawn()}))
	quit(int(failures>0))

func prompt(words:String,frames:int=30):
	f.input.text=words
	await wait_frames(frames)
	await f._submit()
	if f.error:check(false,"English request failed")
	await wait_frames(2)

func start():
	DirAccess.make_dir_recursive_absolute(scratch)
	Store.export_world(Store.blank(),dest)
	await open_studio()
	var original=desk.db.revision
	var source_rev=FileAccess.get_sha256(SOURCE)
	desk._file_command(32)
	f=desk.focused
	if not check(f!=null and f.source==SOURCE,"Preview large sample"):return await finish()
	mark("atlas")
	check(f.lens.stats().reads==0 and f.atlas.cards.size()==96,"List 96 zones without payloads")
	check(f.lens.stats().objects==6241 and f.lens.stats().total_pages==385,"Complete index")
	await wait_frames(54)
	check(FileAccess.get_sha256(dest)==original,"No writes during preview")
	await f._accept()
	if not check(not f.source and f.lens.revision==source_rev and desk.db.world.is_empty(),"Reviewed copy with full world released"):return await finish()
	mark("copy")
	await wait_frames(28)
	f._zone("main")
	check(f.grid.visible and f.lens.stats().reads==0,"Cell display uses only index")
	await wait_frames(46)
	mark("search")
	await prompt("Find gauge 047 00.",26)
	check(f.lens.stats().reads==0 and f.tree.get_root().get_child_count()==1,"Search across zones without opening pages")
	await wait_frames(22)
	mark("limits")
	await prompt("Cache 3 editor pages.\nSet preview radius to 16 meters.\nPreview up to 12 objects.\nFocus on props.gauge_047_00.",64)
	if not check(f.session.selected=="gauge_047_00" and f.session.zone=="station_047","Distant selection"):return await finish()
	mark("station")
	var initial=f.lens.stats()
	stats["selection"]=initial
	check(initial.reads==1 and initial.resident==1 and initial.capacity==3,"Load only the near page")
	check(f.session.mounted.size()<=12 and f.stage.handles.has("props.gauge_047_00"),"Real 3D window")
	var prior=f.session.mounted.gauge_047_00
	await wait_frames(52)
	mark("describe")
	await prompt("Make it a gold lantern named Northlight.",50)
	if not check(f.session.pending and f.session.pending.edits.gauge_047_00.kind=="lantern","Real proposed local mesh"):return await finish()
	mark("preview")
	check(f.session.pending.edits.gauge_047_00.text==prior.text,"Chart survived")
	check(f.lens.stats().reads==initial.reads and FileAccess.get_sha256(dest)==source_rev,"Preview used the existing page and saved nothing")
	await wait_frames(66)
	await f._accept()
	var revised=FileAccess.get_sha256(dest)
	if not check(revised!=source_rev and f.session.store.last_write.get("reused_payload_pages")==384,"Apply publishes a local change"):return await finish()
	mark("saved")
	stats["write"]=f.session.store.last_write
	check(f.session.store.last_write.written_payload_pages==1,"Only one new object page")
	await wait_frames(50)
	f.stage.frame_near(f.session.origin,22)
	await wait_frames(48)
	mark("undo")
	f._travel(true)
	check(FileAccess.get_sha256(dest)==source_rev and f.session.mounted.gauge_047_00==prior,"Undo identical original")
	await wait_frames(42)
	mark("redo")
	f._travel(false)
	check(FileAccess.get_sha256(dest)==revised,"Exact redo")
	await wait_frames(40)
	mark("tour")
	for station in [1,27,63,95]:
		f._choose("gauge_%03d_00"%station)
		check(f.session.zone=="station_%03d"%station and f.lens.stats().resident<=3,"Jump between stations")
		f.stage.frame_near(f.session.origin,26)
		await wait_frames(18)
	stats["tour"]=f.lens.stats()
	check(f.lens.stats().evictions>=2,"Evict old pages")
	mark("return")
	f._choose("gauge_047_00")
	check(f.session.mounted.gauge_047_00.name=="Northlight","Restored after eviction")
	await wait_frames(48)
	desk.free()
	await open_studio()
	if not check(f!=null and f.lens.stats().reads==0 and f.session.options.cache==3,"Cold editor reopens to index"):return await finish()
	f._choose("gauge_047_00")
	check(f.session.mounted.gauge_047_00.kind=="lantern" and f.session.mounted.gauge_047_00.text==prior.text,"Saved edit after cold reopen")
	check(Parts.audit(SOURCE,source_rev)=="" and Parts.audit(dest,revised)=="","Both worlds verify on disk")
	mark("reopen")
	await wait_frames(34)
	await finish()
