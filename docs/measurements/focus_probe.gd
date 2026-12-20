extends SceneTree
## Invoked only by tools/focus_benchmark.py in a separate, disposable project.
## Every measured process loads the same scripts before taking its baseline.
const Store = preload("res://addons/grove/workspace.gd")
const English = preload("res://addons/grove/english.gd")
const FocusStore = preload("res://addons/grove/focus_store.gd")
const FocusPlan = preload("res://addons/grove/focus_plan.gd")
const Parts = preload("res://runtime/partitions.gd")
const TARGET = "gauge_047_00"
const COMMAND = "Color it red."
const CAPACITY = 4
var phases = {}

func _init():
	call_deferred("_run")

func _memory()->Dictionary:
	var values={"static_bytes":OS.get_static_memory_usage(),"peak_static_bytes":OS.get_static_memory_peak_usage(),
		"rss_bytes":null,"peak_rss_bytes":null}
	# procfs reports KiB although its unit label is kB. Its files may have
	# zero apparent length, so consume lines instead of get_as_text().
	if OS.get_name()=="Linux":
		var f=FileAccess.open("/proc/self/status",FileAccess.READ)
		if f:
			for i in 120:
				var line=f.get_line()
				for key in ["VmRSS","VmHWM"]:
					if line.begins_with(key+":") and line.ends_with(" kB"):
						var n=line.get_slice(":",1).strip_edges().get_slice(" ",0).to_int()
						values["rss_bytes" if key=="VmRSS" else "peak_rss_bytes"]=n*1024
				if f.eof_reached():break
			f.close()
	return values

func _measure(label:String,since:int,source=null):
	var elapsed=Time.get_ticks_usec()-since
	var row=_memory()
	row.ms=elapsed/1000.0
	if source!=null:row.cache=source.lens.stats().duplicate(true)
	phases[label]=row

func _fail(reason:String)->Dictionary:
	return {"error":reason}

func _fingerprint(path:String)->String:
	var data=Parts._root(path)
	return data.get("head",{}).get("fingerprint","")

func _edit(mode:String)->Dictionary:
	var path="res://"+mode+"/Weather-Archive.json"
	var focused=mode=="focused"
	var db
	_measure("baseline",Time.get_ticks_usec())
	var start=Time.get_ticks_usec()
	db=FocusStore.new() if focused else Store.new(path)
	var err=db.open(path,CAPACITY) if focused else db.open()
	if err:return _fail(err)
	_measure("open",start,db if focused else null)
	if focused and phases.open.cache.reads!=0:return _fail("Unexpected eager payload reads")
	var original=db.revision
	start=Time.get_ticks_usec()
	var record=db.lens.fetch(TARGET).get("record",{}) if focused else db.world.props[TARGET]
	if record.get("color")!="#238f88" or not record.get("text","").begins_with("Station 047 / Gauge 00"):
		return _fail("Expected the shipped teal gauge and its full chart")
	_measure("select",start,db if focused else null)
	start=Time.get_ticks_usec()
	var proposal
	var diff
	if focused:
		proposal=FocusPlan.english(db.lens,TARGET,COMMAND)
		if proposal.has("error"):return proposal
		diff=proposal.diff
	else:
		var plan=English.plan(COMMAND,db.world,{"table":"props","id":TARGET})
		proposal=Store.apply(db.world,plan)
		if proposal.has("error"):return proposal
		diff=Store.compare(db.world,proposal.world)
	_measure("preview",start,db if focused else null)
	if diff.size()!=1 or diff[0].record!="props."+TARGET or diff[0].field!="color" or diff[0].after!="#cd4135":
		return _fail("Expected one red color edit on the selected gauge")
	if focused and (phases.preview.cache.reads!=1 or phases.preview.cache.peak!=1):
		return _fail("Selecting and previewing one object should use one page")
	start=Time.get_ticks_usec()
	err=db.commit(proposal.edits if focused else proposal.world,original)
	if err:return _fail(err)
	_measure("apply",start,db if focused else null)
	var result={"mode":mode,"phases":phases,"request":COMMAND,"target":TARGET,
		"source_revision":original,"revision":db.revision}
	if focused:result.write=db.last_write.duplicate(true)
	if db.revision==original:return _fail("Revision did not change")
	db=null
	proposal=null
	record=null
	diff=null
	start=Time.get_ticks_usec()
	db=FocusStore.new() if focused else Store.new(path)
	err=db.open(path,CAPACITY) if focused else db.open()
	if err:return _fail(err)
	var saved=db.lens.fetch(TARGET).get("record",{}) if focused else db.world.props[TARGET]
	if db.revision!=result.revision or saved.get("color")!="#cd4135":
		return _fail("Could not reopen edited target")
	_measure("reopen",start,db if focused else null)
	result.fingerprint=_fingerprint(path)
	return result

func _browse()->Dictionary:
	var db=FocusStore.new()
	var err=db.open("res://original/Weather-Archive.json",CAPACITY)
	if err:return _fail(err)
	var start=Time.get_ticks_usec()
	for i in 96:
		var zone="main" if i==0 else "station_%03d"%i
		var target="gauge_%03d_00"%i
		if db.lens.search(target,zone).get("ids",[])!=[target]:return _fail("Search mismatch "+target)
		if not target in db.lens.nearby(zone,Vector2(2,2),2,2):return _fail("Nearby mismatch "+target)
	if db.lens.stats().reads!=0:return _fail("Index-only searches loaded object pages")
	_measure("search",start,db)
	start=Time.get_ticks_usec()
	for i in 96:
		for j in [0,1]:
			var id="gauge_%03d_%02d"%[i,j]
			var data=db.lens.fetch(id)
			if not data.get("record",{}).get("text","").begins_with("Station %03d / Gauge %02d"%[i,j]):
				return _fail("Chart mismatch "+id)
	_measure("browse",start,db)
	var cache=phases.browse.cache
	if cache.peak!=CAPACITY or cache.reads!=96 or cache.hits!=96 or cache.evictions!=96-CAPACITY:
		return _fail("Unexpected cache behavior "+str(cache))
	return {"visits":96,"objects":192,"cache":cache,"phases":phases}

func _verify()->Dictionary:
	# This process is isolated so its full-world read cannot inflate either
	# treatment's memory high-water mark. Parts.read verifies the digest.
	var original=Parts.read("res://original/Weather-Archive.json")
	if original.has("error"):return original
	var fingerprint=""
	var expected=original.world
	expected.props[TARGET].color="#cd4135"
	for mode in ["full","focused"]:
		var loaded=Parts.read("res://"+mode+"/Weather-Archive.json")
		if loaded.has("error"):return loaded
		if loaded.world!=expected:return _fail("Unexpected field or object changed in "+mode)
		if fingerprint!="" and fingerprint!=loaded.fingerprint:return _fail("Gameplay fingerprints differ")
		if original.fingerprint==loaded.fingerprint:return _fail("Edited fingerprint was unchanged")
		fingerprint=loaded.fingerprint
	return {"verified":true,"fingerprint":fingerprint}

func _run():
	var args=OS.get_cmdline_user_args()
	if not FileAccess.file_exists("res://.focus-benchmark") or args.size()!=1 or args[0] not in ["full","focused","browse","verify"]:
		push_error("Use tools/focus_benchmark.py in a disposable project.")
		quit(1)
		return
	var result
	match args[0]:
		"verify":result=_verify()
		"browse":result=_browse()
		_:result=_edit(args[0])
	if result.has("error"):
		push_error(result.error)
		quit(1)
		return
	print("FOCUS_MEASURE ",JSON.stringify(result,"",true,true))
	quit(0)
