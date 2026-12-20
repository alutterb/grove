extends SceneTree
## Exercises file failures at the editor boundary. Everything lives inside a
## unique disposable user directory, even when run from an active project.
const Store=preload("res://addons/grove/workspace.gd")
const Parts=preload("res://runtime/partitions.gd")
const Pack=preload("res://addons/grove/pack.gd")
var folder=ProjectSettings.globalize_path("user://parts-%d-%d"%[OS.get_process_id(),Time.get_ticks_usec()])
var path=folder.path_join("Studio.json")
var checks=0
var errors=0

func check(ok:bool,label:String)->bool:
	checks+=1
	if not ok:
		errors+=1
		printerr("FAILED: ",label)
	return ok

func write(file:String,raw:String):
	var handle=FileAccess.open(file,FileAccess.WRITE)
	if check(handle!=null,"Write fixture "+file):
		check(handle.store_string(raw),"Write fixture bytes")
		handle.close()

func read(file:String)->String:
	return FileAccess.get_file_as_string(file)

func clean(location:String):
	var dir=DirAccess.open(location)
	if not dir: return
	dir.include_hidden=true
	for file in dir.get_files(): dir.remove(file)
	for child in dir.get_directories(): clean(location.path_join(child))
	DirAccess.remove_absolute(location)

func gallery()->Dictionary:
	var w=Store.blank()
	w.title="A gallery"
	w.theme.notes="EDITOR ONLY · 401"
	w.theme.voice="poetic"
	w.partition={"size":16,"cache":2,"page_kib":64,"prefetch":1}
	w.zones.atrium={"name":"Rotunda","style":"oasis"}
	w.props.card={"name":"Card","kind":"sign","zone":"main","pos":[-20,3],"text":"A private draft, still waiting."}
	w.props.tulip={"name":"Tulip","kind":"lantern","zone":"main","pos":[20,2],"color":"#af3984"}
	w.props.display={"name":"Display","kind":"box","zone":"atrium","pos":[-1,2],"mesh":preload("res://runtime/forge.gd").recipe("bottle"),"lod":{"near":10,"far":32}}
	w.props.gate={"name":"Gate","kind":"portal","zone":"main","pos":[-2,0],"to":"atrium"}
	w.props.frame={"name":"Frame","kind":"sign","zone":"atrium","pos":[0,-2],"text":"陽光｜同一件作品"}
	return Store.parse(Store.encode(w))

func exercise():
	var source=Store.parse(Store.encode(Store.blank()))
	var twins=source.duplicate(true)
	twins.partition={}
	twins.zones.main={"name":"Lobby"}
	twins.factions.main={"name":"Lobby"}
	var shared=folder.path_join("Twins.json")
	check(Store.export_world(twins,shared)=="","Identical catalog pages are valid")
	var reopened=Store.read_world(shared)
	check(reopened.get("world")==twins,"Equal bytes in distinct tables remain readable. "+str(reopened.get("error","")))
	var db=Store.new(path)
	var setup=Store.export_world(source,path)
	if not check(setup=="" and db.open()=="","Create the initial file "+setup): return
	var original=read(path)
	var first=gallery()
	var attempt=db.commit(first,db.revision)
	if not check(attempt=="","Partition from a previously flat file. "+attempt): return
	var first_root=read(path)
	check(read(path+".bak")==original,"Backup retained the flat root")
	check(db.check_disk()=="" and db.revision==first_root.sha256_text(),"Manifest revision")
	var full=Store.read_world(path)
	if not check(full.get("world")==first,"Geometry, references and Unicode survived. "+str(full.get("error",""))): return
	check(Store.read_world(path+".bak").get("world")==source,"Flat backup remains readable")
	var stale=Store.new(path)
	if not check(stale.open()=="","Second editor opens manifest"): return
	var second=first.duplicate(true)
	second.props.card.text="Final gallery note"
	var result=db.commit(second,db.revision)
	if not check(result=="","Revise a single object. "+result): return
	var second_root=read(path)
	check(first_root!=second_root and read(path+".bak")==first_root,"Rotate one manifest")
	check(db.history.back() is String and db.history.back()==first_root,"Only a manifest remains in undo history")
	check(not "private draft" in db.history.back(),"Undo history omits the record payload")
	check(Store.read_world(path+".bak").get("world")==first,"Backup resolves sibling pages")
	check(stale.commit(source,stale.revision)!="" and read(path)==second_root,"Refuse stale editor")
	check(db.travel(true)=="" and read(path)==first_root and db.world==first,"Undo exactly")
	check(db.future.back() is String and db.future.back()==second_root,"Only a manifest remains in redo history")
	check(db.travel(false)=="" and read(path)==second_root and db.world==second,"Redo exactly")
	var disable=Store.apply(db.world,{"ops":[{"op":"project","value":{"partition":null}}]})
	if not check(disable.has("world") and not disable.world.has("partition"),"Disable partitioning"): return
	check(db.commit(disable.world,db.revision)=="" and Store.parse(read(path))==disable.world,"Flat storage again")
	check(Store.read_world(path+".bak").get("world")==second,"Manifest backup after flattening")
	check(db.travel(true)=="" and db.world==second and read(path)==second_root,"Undo a layout change")
	check(db.travel(true)=="" and db.travel(false)=="" and read(path+".bak")==first_root,"Restore a previous save pair")
	var before_failure=db.history.size()
	var candidate=second.duplicate(true)
	candidate.props.card.text="Proposed note"
	for blocker in [".grove-write",".grove-tmp",".bak.grove-tmp"]:
		check(DirAccess.make_dir_absolute(path+blocker)==OK,"Simulate unavailable "+blocker)
		check(db.commit(candidate,db.revision)!="","Reject interrupted commit at "+blocker)
		check(read(path)==second_root and read(path+".bak")==first_root,"Both manifests preserved")
		check(db.history.size()==before_failure and db.world==second,"Failed commit leaves history intact")
		check(DirAccess.remove_absolute(path+blocker)==OK,"Release fixture blocker")
	var broken=second.duplicate(true)
	broken.props.gate.to="missing"
	check(db.commit(broken,db.revision)!="" and read(path)==second_root,"Cross-zone integrity before writes")
	var copy=folder.path_join("Copy.json")
	write(copy,second_root)
	check(Store.read_world(copy).has("error"),"Orphan manifest refused")
	if not check(Store.export_world(second,copy)=="","Export independent design"): return
	check(Store.read_world(copy).get("world")==second and read(path)==second_root,"Logical round trip")
	check(Store.export_world(source,path+".bak")!="" and read(path+".bak")==first_root,"Export cannot replace a backup")
	check(Store.export_world(source,Parts.directory(path).path_join("test.json"))!="","Export cannot write into page directory")
	var old=Store.bundle(first)
	var current=Store.bundle(second)
	var changed=""
	var retired=""
	for digest in old.blobs:
		if not current.blobs.has(digest) and "private draft" in old.blobs[digest].get_string_from_utf8(): retired=digest
	for digest in current.blobs:
		if not old.blobs.has(digest) and "Final gallery note" in current.blobs[digest].get_string_from_utf8(): changed=digest
	if not check(changed!="" and retired!="","Separate payload revisions"): return
	var old_page=Parts.blob_path(path,retired)
	DirAccess.remove_absolute(old_page)
	check(db.check_disk()=="","A missing retired record leaves the current root valid")
	check(db.travel(true)!="" and db.history.size()==before_failure,"A failed undo preserves the history pointer")
	check(db.world==second and read(path)==second_root,"A missing history page cannot damage the active revision")
	write(old_page,old.blobs[retired].get_string_from_utf8())
	var page=Parts.blob_path(path,changed)
	var payload=read(page)
	check(payload.sha256_text()==changed,"The page name binds its content")
	for altered in [payload.replace("Final gallery note","Other gallery note"),payload.left(3),""]:
		if altered=="": DirAccess.remove_absolute(page)
		else: write(page,altered)
		check(db.check_disk()!="","Check the actual page bytes, including unchanged-size mutations")
		check(Store.read_world(path).has("error"),"Reject a damaged page on editor open")
		check(db.commit(candidate,db.revision)!="" and db.travel(true)!="","Never bypass page integrity by dropping the reference")
		check(read(path)==second_root and read(path+".bak")==first_root,"Both roots stay put after page damage")
		check(db.world==second and db.history.size()==before_failure,"Stale parts do not change memory")
		check(Store.read_world(copy).get("world")==second,"Export is independent of source pages")
		write(page,payload)
	check(db.check_disk()=="","The original page restores the same revision")
	check(db.restore_backup(db.revision)!="","Recovery cannot replace a readable world")
	DirAccess.remove_absolute(page)
	if not check(db.open()!="" and db.failure!="","Explicit reload reports missing data"): return
	var backup=Store.read_world(path+".bak")
	if not check(backup.has("world") and backup.world==first,"The prior revision is still intact"): return
	check(db.restore_backup(db.revision,"stale")!="" and read(path)==second_root,"Require the reviewed backup")
	write(page,payload)
	check(db.restore_backup(db.revision,backup.revision)!="" and read(path)==second_root,"Respect a repaired current root")
	DirAccess.remove_absolute(page)
	check(db.restore_backup(db.revision,backup.revision)=="" and db.world==first,"Recovery after loss of one page")
	check(db.failure=="" and db.history.is_empty() and db.future.is_empty(),"Recovery clears stale edits")
	check(read(path+".bak")==first_root and read(path)==first_root,"Keep the good backup")
	write(path,"{")
	check(db.open()!="","Truncated manifest refused")
	var expected=db.revision
	write(path,"{{")
	check(db.restore_backup(expected,backup.revision)!="" and read(path)=="{{","Changed damage invalidates review")
	check(db.open()!="" and db.restore_backup(db.revision,backup.revision)=="","Recover a truncated root")
	DirAccess.remove_absolute(path)
	check(db.open()!="" and db.restore_backup(db.revision,backup.revision)=="" and db.world==first,"Recover a missing root")
	# Mount into this disposable test process only. Check the actual packed
	# virtual paths, including what must be absent in an exported game.
	var packed=folder.path_join("gallery.pck")
	var problem=Pack.build(second,packed)
	if not check(problem=="","Build a review-free playable snapshot. "+problem): return
	if not check(ProjectSettings.load_resource_pack(packed,true),"Read the game pack with Godot"): return
	var shipped=Store.read_world(Store.WORLD)
	var expected_game=second.duplicate(true)
	expected_game.theme.erase("notes")
	expected_game.theme.erase("voice")
	check(shipped.get("world")==expected_game,"Packed game retains all gameplay and strips briefing data")
	check(not FileAccess.file_exists(Parts.blob_path(Store.WORLD,retired)),"Retired note absent from game pack")
	check(FileAccess.file_exists(Parts.blob_path(Store.WORLD,changed)),"Published note inside game pack")

func _init():
	if check(DirAccess.make_dir_recursive_absolute(folder)==OK,"Create test directory"):
		exercise()
		clean(folder)
	print("Partition store · %d checks, %d failures"%[checks,errors])
	quit(int(errors>0))
