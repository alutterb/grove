extends SceneTree
## Never points the writer at the bundled project. Exercise independently
## damaged roots, pages and checks in disposable, process-private folders.
const Store=preload("res://addons/grove/workspace.gd")
const R=Store.Recovery
const Parts=Store.Parts
const Focus=preload("res://addons/grove/focus_store.gd")
const DEMO="res://docs/measurements/09-demo/Lantern-Exchange.json"
var folder=ProjectSettings.globalize_path("user://recovery-%d-%d"%[OS.get_process_id(),Time.get_ticks_usec()])
var checks=0
var failed=0

func check(ok:bool,label:String)->bool:
	checks+=1
	if not ok:
		failed+=1
		printerr("FAILED ",label)
	return ok

func remove_tree(path:String):
	var dir=DirAccess.open(path)
	if not dir:return
	dir.include_hidden=true
	for item in dir.get_files():dir.remove(item)
	for item in dir.get_directories():
		if dir.is_link(item):dir.remove(item)
		else:remove_tree(path.path_join(item))
	DirAccess.remove_absolute(path)

func put(path:String,text:String):
	var file=FileAccess.open(path,FileAccess.WRITE)
	if not file:
		check(false,"Create scratch file "+path)
		return
	file.store_string(text)
	file.close()

func get_text(path:String)->String:return FileAccess.get_file_as_string(path)

func fixture(name:String):
	var dir=folder.path_join(name)
	check(DirAccess.make_dir_absolute(dir)==OK,"Create private fixture")
	var db=Store.new(dir.path_join("game.json"))
	check(Store.export_world(Store.blank(),db.path)=="","New world")
	check(db.open()=="","Open initial world")
	return db

func rename(db,title:String):
	var next=db.world.duplicate(true)
	next.title=title
	var result=db.commit(next,db.revision)
	check(result=="","Commit "+title+" "+result)

func restore(db,row=0):
	var status=db.recovery_status()
	if not check(status.backups.size()>row,"A snapshot is available"):return
	var result=db.restore_snapshot(status.backups[row].id,status.token)
	check(result=="","Restore "+str(row)+" "+result)

func _rolling():
	var db=fixture("rolling")
	var path=db.path
	var suite=R.checks_path(path)
	var fresh=db.recovery_status()
	check("CP09" in fresh.migration and "No project conversion" in fresh.migration,"Explicit upgrade status")
	check(not fresh.backups and not FileAccess.file_exists(path+".bak") and not DirAccess.dir_exists_absolute(R.folder(path)),"Read-only inspection")
	for i in 8:
		put(suite,"Check the world.\n# %d · 初\r\n"%i)
		rename(db,"World %d"%i)
	var report=db.recovery_status()
	if not check(report.backups.size()==5,"Five retained snapshots"):return
	for i in 5:
		var row=report.backups[i]
		check(not row.error and row.checks and row.title=="World %d"%(6-i),"Backup metadata and order")
	check(db.restore_snapshot("../game.json",report.token)!="","No arbitrary restore filenames")
	var current=db.revision
	put(suite,"# external\n")
	check(db.restore_snapshot(report.backups.back().id,report.token)!="" and current==db.revision and get_text(suite)=="# external\n","Checks changed since review")
	restore(db,4)
	check(db.world.title=="World 2" and get_text(suite)=="Check the world.\n# 3 · 初\r\n","Oldest restore with byte exact checks")
	check(db.history.is_empty() and db.future.is_empty() and db.check_disk()=="","Restore clears old history")
	restore(db)
	check(db.revision==current and db.world.title=="World 7" and get_text(suite)=="# external\n","Can undo restore with a second restore")
	report=db.recovery_status()
	var broken=R.folder(path).path_join(report.backups[0].id)
	put(broken,"truncated")
	check(db.restore_snapshot(report.backups[0].id,report.token)!="" and db.revision==current,"Damaged snapshot blocked")
	check(db.recovery_status().backups[0].error!="","Bad snapshot flagged")
	restore(db,2)
	check(db.check_disk()=="","Older valid snapshot still works")
	var before=R.token(path)
	var bad=db.world.duplicate(true)
	bad.version=50
	check(db.commit(bad,db.revision)!="" and R.token(path)==before,"Invalid project never rotates a backup")
	var stale=Store.new(path)
	check(stale.open()=="","Open from another editor")
	report=db.recovery_status()
	rename(stale,"Concurrent")
	check(db.restore_snapshot(report.backups[0].id,report.token)!="" and FileAccess.get_sha256(path)==stale.revision,"Stale world revision cannot clobber the other editor")

func _partitioned():
	var db=fixture("district")
	var source=Store.read_world(DEMO)
	if not check(source.has("world"),"Original CP09 Lantern Exchange opens"):return
	var path=db.path
	var first=db.revision
	var checks_path=R.checks_path(path)
	var issue=Focus.copy_world(DEMO,path,first)
	if not check(not issue and db.open()=="" and db.world==source.world,"Import CP09 exact pages "+issue):return
	var report=db.recovery_status()
	check(report.backups[0].reason=="Import" and report.backups[0].revision==first,"Import protected the old world")
	put(checks_path,"Check Ari's patrol.\n")
	var original=get_text(path)
	rename(db,"After the crossing")
	var old=db.recovery_status().backups[0]
	check(old.title=="Lantern Exchange" and old.revision==source.revision,"Actual partition title and exact manifest")
	var page=Parts.blob_path(path,Parts._root(path).head.payloads[0].sha)
	put(page,"broken")
	check(db.open()!="" and Store.read_world(path+".bak").has("error"),"Corrupt shared page breaks both live and legacy manifests")
	restore(db)
	check(db.world==source.world and db.revision==source.revision and get_text(path)==original,"Independent backup repairs shared page")
	rename(db,"Another revision")
	remove_tree(Parts.directory(path))
	check(db.open()!="","Missing page tree")
	restore(db)
	check(db.world==source.world and Store.read_world(path).get("world")==source.world,"All pages reconstructed from snapshot")
	rename(db,"Lost root")
	DirAccess.remove_absolute(path)
	check(db.open()!="" and db.revision=="missing","Missing root")
	restore(db)
	check(db.world==source.world,"Missing root restored")
	var invalid=folder.path_join("invalid.json")
	put(invalid,original)
	var initial=R.token(path)
	check(Focus.copy_world(invalid,path,db.revision)!="" and R.token(path)==initial,"Damaged partition import changes nothing")
	check(Store.export_world(db.world,invalid)=="","Complete an identical orphan manifest")
	check(Focus.copy_world(invalid,path,"wrong")!="" and R.token(path)==initial,"Unreviewed import cannot replace current files")
	var changed=db.world.duplicate(true)
	changed.title="Morning"
	var plan=Parts.Migration.prepare(db.world,changed)
	if check(plan.has("world"),"Prepare save migration"):
		check(db.commit(plan.world,db.revision)=="","Commit save link")
		check("1 approved" in db.recovery_status().migration,"Link status")
		rename(db,"No link")
		check("no longer" in db.recovery_status().migration,"Broken chain status")
		restore(db)
		check("1 approved" in db.recovery_status().migration,"Restore predecessor's migration chain")

func _check_only():
	var db=fixture("checks")
	var path=db.path
	var suite=R.checks_path(path)
	var revision=db.revision
	for i in 2:
		check(R.reserve(path)=="" and R.capture(path,db.revision,"Checks edit")=="","Checks backup")
		var ids=R._entries(path)
		check(R.capture(path,db.revision,"Checks edit")=="" and R._entries(path)==ids,"Retry never evicts older recovery records")
		put(suite,"Record "+str(i))
		R.release(path)
	restore(db)
	check(db.revision==revision and get_text(suite)=="Record 0","Restore checks alone with same world revision")
	restore(db,2)
	check(db.revision==revision and not FileAccess.file_exists(suite),"Distinguish absent checks from empty file")
	put(suite,"z".repeat(16385))
	var next=db.world.duplicate(true)
	next.title="Invalid checks"
	check(db.commit(next,db.revision)!="" and db.revision==revision,"Unsafe checks file stops overwrite")
	DirAccess.remove_absolute(suite)
	put(suite,"")
	rename(db,"Empty checks")
	put(suite,"Later")
	restore(db)
	check(FileAccess.file_exists(suite) and FileAccess.get_file_as_bytes(suite).is_empty(),"Empty file restored")

func _interruption():
	var db=fixture("interrupted")
	var path=db.path
	var suite=R.checks_path(path)
	var lock=path+".grove-write"
	var before=R.token(path)
	check(R.reserve(path)=="","Acquire writer")
	var report=db.recovery_status()
	check(report.busy and not report.interrupted and db.recover_interrupted(report.token)!="","Active lock cannot be broken")
	R.release(path)
	check(R.token(path)==before,"Lock removal")
	DirAccess.make_dir_absolute(lock)
	report=db.recovery_status()
	check(report.interrupted,"Detect an ownerless CP09 lock")
	put(lock.path_join("owner"),"0 stale")
	check(db.recover_interrupted(report.token)!="" and DirAccess.dir_exists_absolute(lock),"Recheck lock identity")
	check(db.recover_interrupted(db.recovery_status().token)=="" and not DirAccess.dir_exists_absolute(lock),"Explicit CP09 lock recovery")
	for stale_lock in [true,false]:
		if stale_lock:DirAccess.make_dir_absolute(lock)
		put(path+".grove-tmp","unfinished candidate")
		put(path+".bak.grove-tmp","unfinished backup")
		report=db.recovery_status()
		check(report.interrupted and db.recover_interrupted(report.token)=="","Recover interrupted staging")
		check(not FileAccess.file_exists(path+".grove-tmp") and db.check_disk()=="","Keep the committed root")
		var rescued=[]
		for name in DirAccess.get_files_at(R.folder(path)):
			if name.ends_with(".raw"):rescued.append(get_text(R.folder(path).path_join(name)))
		check("unfinished candidate" in rescued and "unfinished backup" in rescued,"Preserve both unfinished drafts separately")
	put(suite,"old checks")
	var old=db.revision
	var next=db.world.duplicate(true)
	next.title="After interruption"
	var raw=Store.encode(next)
	for committed in [false,true]:
		check(DirAccess.make_dir_absolute(lock)==OK,"Simulate interrupted writer")
		check(R._begin(path,old,raw.sha256_text(),"old checks","new checks")=="","Verified durable restore journal")
		if committed:put(path,raw)
		report=db.recovery_status()
		check(db.recover_interrupted(report.token)=="","Resume after root publication = "+str(committed))
		check(get_text(suite)==("new checks" if committed else "old checks"),"World and checks stay paired")
		check(db.revision==(raw.sha256_text() if committed else old),"Matching world in memory")
	check(DirAccess.make_dir_absolute(lock)==OK,"Recreate interruption")
	check(R._begin(path,old,raw.sha256_text(),"old checks","new checks")=="","Additional journal")
	put(suite,"manual revision")
	check(db.recover_interrupted(db.recovery_status().token)!="" and get_text(suite)=="manual revision","Keep divergent manual checks")
	put(suite,"new checks")
	check(db.recover_interrupted(db.recovery_status().token)=="","Finish when consistent")
	var guard=fixture("blocked")
	put(R.folder(guard.path),"unrelated")
	var initial=R.token(guard.path)
	check(guard.commit(next,guard.revision)!="" and initial==R.token(guard.path),"Unavailable backup directory blocks write")
	check(get_text(R.folder(guard.path))=="unrelated","Unrelated file remains intact")

func _legacy():
	var db=fixture("legacy")
	var saved=db.world.duplicate(true)
	saved.title="CP09"
	put(db.path+".bak",Store.encode(saved))
	put(db.path,"incomplete")
	put(R.checks_path(db.path),"Keep")
	check(db.open()!="","Simulate bad CP09 root")
	var report=db.recovery_status()
	if check(report.backups.size()==1 and report.backups[0].id=="legacy","Offer previous CP09 .bak"):
		restore(db)
		check(db.world.title=="CP09" and get_text(R.checks_path(db.path))=="Keep","Legacy backup preserves current checks")
	var unrelated=folder.path_join("notes.json")
	put(unrelated,"{\"notes\":true}")
	check(Store.export_world(saved,unrelated)!="" and get_text(unrelated)=="{\"notes\":true}","Do not replace an unrelated file")
	check(Store.export_world(saved,R.folder(db.path).path_join("other.json"))!="","Reserved destination")

func _init():
	var original=FileAccess.get_sha256(Store.WORLD)
	if not check(DirAccess.make_dir_absolute(folder)==OK,"Create a scratch folder"):
		quit(1)
		return
	_rolling()
	_partitioned()
	_check_only()
	_interruption()
	_legacy()
	check(FileAccess.get_sha256(Store.WORLD)==original,"Bundled project unchanged")
	remove_tree(folder)
	print("Recovery · %d checks, %d failures"%[checks,failed])
	quit(int(failed>0))
