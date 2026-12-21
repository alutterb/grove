extends SceneTree
## No sample or project file is touched. Exercise actual writes, validation,
## locks and damaged pages in a fresh subdirectory of the test's user folder.
const Store=preload("res://addons/grove/workspace.gd")
const Focus=preload("res://addons/grove/focus_store.gd")
const Parts=preload("res://runtime/partitions.gd")
var folder=ProjectSettings.globalize_path("user://focus-history-%d-%d"%[OS.get_process_id(),Time.get_ticks_usec()])
var source=folder.path_join("Seasons.json")
var current=folder.path_join("Active.json")
var exported=folder.path_join("Milestone.json")
var checks=0
var failures=0

func expect(ok:bool,reason:String)->bool:
	checks+=1
	if not ok:
		failures+=1
		printerr("FAILED: "+reason)
	return ok

func read(path:String)->String:
	return FileAccess.get_file_as_string(path)

func put(path:String,data:String):
	var file=FileAccess.open(path,FileAccess.WRITE)
	if expect(file!=null and file.store_string(data),"Write fixture "+path):file.close()

func cleanup(where:String):
	var dir=DirAccess.open(where)
	if not dir:return
	dir.include_hidden=true
	for item in dir.get_files():dir.remove(item)
	for item in dir.get_directories():
		if dir.is_link(item):dir.remove(item)
		else:cleanup(where.path_join(item))
	DirAccess.remove_absolute(where)

func design()->Dictionary:
	var w=Store.blank()
	w.title="Seasons"
	w.partition={"size":8,"cache":12,"page_kib":64,"prefetch":0}
	w.zones.winter={"name":"Winter","style":"oasis"}
	w.props.spring={"kind":"sign","name":"Spring","pos":[-8,1],"zone":"main","text":"Waiting for a season"}
	w.props.summer={"kind":"tree","name":"Summer","pos":[8,1],"zone":"main","color":"#abb011"}
	w.props.fall={"kind":"portal","name":"Fall","pos":[18,1],"zone":"main","to":"winter"}
	w.props.snow={"kind":"box","name":"Ice","pos":[-16,4],"zone":"winter","text":"雪花","mesh":preload("res://runtime/forge.gd").recipe("bottle"),"lod":{"near":8,"far":15}}
	return Store.parse(Store.encode(w))

func exercise():
	var w=design()
	if not expect(Store.export_world(w,source)=="","Create new source"):return
	var original=read(source)
	var first=original.sha256_text()
	var empty=Store.blank()
	if not expect(Store.export_world(empty,current)=="","Create flat destination"):return
	var flat=read(current)
	var flat_revision=flat.sha256_text()
	var db=Focus.new()
	expect(db.open(current)!="" and db.revision=="","Flat worlds stay with the ordinary editor")
	expect(Focus.copy_world(current,exported)!="" and not FileAccess.file_exists(exported),"Flat input refused")
	expect(Focus.copy_world(source,source,first)!="","No copying over the source")
	expect(Focus.copy_world(source,folder.path_join("./Seasons.json"),first)!="","Path normalization")
	expect(Focus.copy_world(source,source+".bak")!="","Never shadow a backup")
	expect(Focus.copy_world(source,Parts.directory(source).path_join("file.json"))!="","Never shadow a page")
	expect(Focus.copy_world(source,folder.path_join("run.gd"))!="","World files only")
	expect(Focus.copy_world(source,current)!="" and read(current)==flat,"Existing file requires explicit revision")
	expect(Focus.copy_world(source,exported,first)!="","Missing destination cannot replace a known revision")
	expect(Focus.copy_world(source,current,first)!="" and read(current)==flat,"Reject stale destination")
	var surprise=folder.path_join("other.json")
	put(surprise,'{"label":"keep"}')
	expect(Focus.copy_world(source,surprise,read(surprise).sha256_text())!="" and read(surprise)=='{"label":"keep"}',"Reject unrelated destination")
	for suffix in [".bak",".grove-tmp",".bak.grove-tmp"]:
		put(exported+suffix,"unrelated")
		expect(Focus.copy_world(source,exported)!="" and read(exported+suffix)=="unrelated","Do not shadow "+suffix)
		DirAccess.remove_absolute(exported+suffix)
	for suffix in [".parts",".grove-write",".grove-tmp",".bak"]:
		if not expect(DirAccess.make_dir_absolute(exported+suffix)==OK,"Create "+suffix):return
		expect(Focus.copy_world(source,exported)!="" and not FileAccess.file_exists(exported),"Respect existing "+suffix)
		DirAccess.remove_absolute(exported+suffix)
	if OS.get_name()=="Linux":
		var dir=DirAccess.open(folder)
		var alias=folder.path_join("alias")
		if dir.create_link(Parts.directory(source),alias)==OK:
			expect(Focus.copy_world(source,alias.path_join("Bad.json"))!="","Linked page folder stays isolated")
			expect(not FileAccess.file_exists(Parts.directory(source).path_join("Bad.json")),"No file shadow in linked folder")
			DirAccess.remove_absolute(alias)
		if dir.create_link(folder,alias)==OK:
			expect(Focus.copy_world(source,alias.path_join("Seasons.json"),first)!="","Alias cannot overwrite source")
			DirAccess.remove_absolute(alias)
		if dir.create_link(source,alias+".json")==OK:
			expect(Focus.copy_world(source,alias+".json",first)!="","Refuse linked root")
			DirAccess.remove_absolute(alias+".json")
		if dir.create_link(Parts.directory(source),current+".parts")==OK:
			expect(Focus.copy_world(source,current,flat_revision)!="" and read(current)==flat,"No copy to linked sibling directory")
			DirAccess.remove_absolute(current+".parts")
	var unrelated='{"props":{}}'
	put(current+".bak",unrelated)
	expect(Focus.copy_world(source,current,flat_revision)!="" and read(current+".bak")==unrelated,"Do not replace an unrelated backup")
	DirAccess.remove_absolute(current+".bak")
	put(Parts.directory(source).path_join("spare.json"),"retired")
	var issue=Focus.copy_world(source,current,flat_revision)
	if not expect(issue=="" and read(current)==original,"Copy to reviewed destination. "+issue):return
	expect(read(current+".bak")==flat,"Preserve previous flat world")
	expect(not FileAccess.file_exists(Parts.directory(current).path_join("spare.json")),"Omit unreferenced data")
	if not expect(db.open(current,1)=="" and db.revision==first,"Open focused copy"):return
	expect(db.lens.stats().reads==0 and db.lens.stats().capacity==1,"No boot payload read")
	var other=Focus.new()
	if not expect(other.open(current)=="","Open a second editor"):return
	var result=db.lens.fetch("snow")
	if not expect(result.get("record")==w.props.snow,"Hydrate selected record"):return
	var old_page=Parts.blob_path(current,db.lens.pages.snow.sha)
	var old_data=read(old_page)
	var remote=Parts.blob_path(current,db.lens.pages.spring.sha)
	var remote_data=read(remote)
	var entry=result.record
	expect(db.commit({},first)!="" and db.commit({"snow":entry},first)!="","Reject empty and unchanged proposals")
	entry.text="The last crystal · 冬天"
	var edits={"snow":entry}
	expect(db.commit(edits,"stale")!="" and db.history.is_empty(),"Reject stale proposal before publication")
	expect(preload("res://addons/grove/page_writer.gd").compile(current,first,{"snow":{"name":"Lost fields"}}).has("raw") and read(current)==original,"Preview sparse record")
	put(remote,remote_data.replace("Waiting","Sitting"))
	expect(db.commit(edits,first)!="" and read(current)==original and read(current+".bak")==flat,"A damaged unselected page blocks publication")
	expect(Focus.copy_world(current,exported)!="" and not FileAccess.file_exists(exported),"A damaged remote page blocks a copy")
	put(remote,remote_data)
	for suffix in [".grove-write",".grove-tmp",".bak.grove-tmp"]:
		if not expect(DirAccess.make_dir_absolute(current+suffix)==OK,"Block "+suffix):return
		expect(db.commit(edits,first)!="" and read(current)==original and read(current+".bak")==flat,"A blocked save preserves both roots")
		expect(db.history.is_empty() and db.future.is_empty() and db.revision==first,"No failed history entry")
		DirAccess.remove_absolute(current+suffix)
	issue=db.commit(edits,first)
	if not expect(issue=="","Publish reviewed edit. "+issue):return
	var second=read(current)
	var revised=db.revision
	expect(second.sha256_text()==revised and revised!=first and read(current+".bak")==original,"Commit rotates only the root")
	expect(db.history==[original] and not "Waiting" in db.history[0],"History only stores the manifest")
	expect(db.lens.stats().capacity==1 and db.lens.stats().reads==0 and not db.lens.world.props.snow.has("text"),"Preserve editor budget without retaining old pages")
	expect(db.last_write.peak_pages==1 and db.last_write.written_payload_pages==1 and db.last_write.reused_payload_pages==3,"One object page replaced")
	var saved=w.duplicate(true)
	saved.props.snow=entry.duplicate(true)
	entry.text="Caller edited a detached record"
	expect(db.lens.fetch("snow").record==saved.props.snow and Store.read_world(current).world==saved,"Reopened record retains the geometry, text and color data")
	expect(Store.read_world(current+".bak").world==w,"Previous full revision remains readable")
	expect(other.commit(edits,first)!="" and other.revision==first and other.history.is_empty(),"Second editor must reload")
	expect(Focus.copy_world(current,exported)=="" and read(exported)==second and Store.read_world(exported).world==saved,"Export the current revision independently")
	expect(not FileAccess.file_exists(Parts.blob_path(exported,old_data.sha256_text())),"No retired pages in export")
	DirAccess.remove_absolute(old_page)
	expect(db.travel(true)!="" and db.history==[original] and db.future.is_empty() and read(current)==second,"Missing historical body leaves history and revision in place")
	put(old_page,old_data)
	var next_page=Parts.blob_path(current,db.lens.pages.snow.sha)
	var next_data=read(next_page)
	put(next_page,"")
	expect(db.travel(true)!="" and read(current)==second and db.revision==revised,"Cannot bypass corruption in the current revision by undo")
	put(next_page,next_data)
	if not expect(db.travel(true)=="" and read(current)==original and db.revision==first,"Exact undo"):return
	expect(db.history.is_empty() and db.future==[second] and db.lens.stats().capacity==1,"Undo moves one manifest")
	expect(db.travel(true)!="" and db.future==[second],"Cannot move past first entry")
	expect(db.travel(false)=="" and read(current)==second and db.revision==revised,"Exact redo")
	expect(db.future.is_empty() and db.history==[original] and db.lens.stats().capacity==1,"Redo moves one manifest")
	if not expect(db.travel(true)=="","Return to the first revision"):return
	var v=w.props.summer.duplicate(true)
	v.color="#1866ac"
	expect(db.commit({"summer":v},db.revision)=="" and db.future.is_empty() and db.travel(false)!="","A new edit replaces the redo branch")
	var latest=read(current)
	for i in Store.LIMIT+2:
		v.pos=[-15+(i%16),2]
		if not expect(db.commit({"summer":v},db.revision)=="","Commit "+str(i)):return
	expect(db.history.size()==Store.LIMIT and db.history.all(func(h):return h is String and h.length()<6000),"Bounded manifest history")
	for i in Store.LIMIT:
		if not expect(db.travel(true)=="","Restore "+str(i)):return
	expect(db.future.size()==Store.LIMIT and db.history.is_empty() and db.travel(true)!="" and read(current)!=latest,"Only the most recent 24 edits retained")
	var before=read(current)
	expect(Focus.copy_world(exported,current,db.revision)=="" and read(current)==second and read(current+".bak")==before,"Reviewed partition replacement preserves backup")
	expect(db.travel(false)!="" and db.future.size()==Store.LIMIT and read(current)==second,"External replacement invalidates open history")
	db.close()
	expect(db.revision=="" and db.lens.world.is_empty() and db.history.is_empty() and db.future.is_empty(),"Release memory on close")
	expect(read(source)==original and Store.read_world(source).world==w,"Source unchanged throughout")

func _init():
	if expect(DirAccess.make_dir_recursive_absolute(folder)==OK,"Create temporary project"):
		exercise()
		cleanup(folder)
	print("Focused history · %d checks, %d failures"%[checks,failures])
	quit(int(failures>0))
