extends SceneTree
## Exercise disk reads, cache reuse and generation changes independently of
## rendering. Every page comes from a real, temporary partitioned world.
const Cache = preload("res://runtime/page_cache.gd")
const Parts = preload("res://runtime/partitions.gd")
var path := "user://page-cache-%d-%d.json" % [OS.get_process_id(), Time.get_ticks_usec()]
var checks := 0
var failures := 0
var pages := {}
var cache := Cache.new()

func _initialize() -> void:
	call_deferred("_run")

func check(ok: bool, label: String) -> bool:
	checks += 1
	if not ok:
		failures += 1
		push_error("World page cache #%d / %s" % [checks, label])
	return ok

func _world() -> Dictionary:
	var w := {"title":"Field survey", "version":1, "spawn":[1,1], "start":"main", "theme":{},
		"zones":{"main":{"name":"Main"}, "annex":{"name":"Annex"}},
		"actors":{}, "enemies":{}, "items":{}, "quests":{}, "factions":{}, "dialogue":{}, "props":{},
		"partition":{"size":8, "cache":2, "prefetch":1, "page_kib":64}}
	for pair in [["center",1],["near",2],["west",-1],["east",9],["far",40],["annex",1]]:
		w.props[pair[0]] = {"name":pair[0].capitalize(), "kind":"lantern", "pos":[pair[1], 1],
			"zone":"annex" if pair[0]=="annex" else "main", "text":"Study "+pair[0], "color":"#fe8120"}
	# A single dense cell should split across several pages.
	for i in 42:
		w.props["specimen_%02d"%i] = {"name":"Specimen %d"%i, "kind":"box", "pos":[25+i%6, 25+floori(i/6.0)],
			"zone":"main", "text":("Log %d " % i)+"x".repeat(3700)}
	return w

func _prepare() -> bool:
	var built := Parts.prepare(_world())
	if not check(not built.has("error"), "Prepare pages "+str(built.get("error",""))): return false
	var issue := Parts.publish(path, built.blobs)
	if not check(issue.is_empty(), "Publish pages "+issue): return false
	var f := FileAccess.open(path, FileAccess.WRITE)
	if not check(f != null, "Temporary manifest writable"): return false
	f.store_string(built.raw)
	f.close()
	var opened := Parts.read(path, true)
	if not check(opened.has("pages"), "Lazy index "+str(opened.get("error",""))): return false
	pages = opened.pages
	return check(pages.size()==48 and pages.center.sha==pages.near.sha and pages.center.sha!=pages.west.sha,
		"Shared page plus negative neighbor")

func _reset(rings: int, count: int = 2) -> void:
	cache.setup(path, pages, {"size":8, "cache":count, "prefetch":rings, "page_kib":64})
	check(cache.failure.is_empty() and cache.stats().reads==0 and cache.stats().resident==0, "Fresh cache without payload reads")

func _drain(zone: String, pos: Vector2) -> void:
	for i in 1000:
		cache.tick(zone,pos)
		if cache.stats().pending==0: return
		# A headless fixed-step loop can otherwise outrun actual disk I/O.
		OS.delay_usec(300)
		await process_frame
	check(false, "Timed out joining background page reads")

func _demand() -> void:
	cache.setup(path,pages,{"size":0})
	check(cache.failure!="" and cache.stats().reads==0,"Invalid settings cannot schedule reads")
	_reset(0)
	cache.tick("main",Vector2(-0.1,-0.1))
	check(cache.stats().cell_x==-1 and cache.stats().cell_z==-1, "Negative coordinates use floor")
	check(cache.stats().pending==0 and cache.stats().worker_jobs==0, "Zero rings disables prefetch")
	var center := cache.fetch("center")
	if not check(center.get("text")=="Study center", "Hydrate the exact full object "+cache.failure): return
	check(center.is_read_only() and center.pos.is_read_only(), "Read-only values include nested arrays")
	check(cache.fetch("near").get("text")=="Study near" and cache.stats().reads==1,"Two objects share one verified I/O")
	cache.fetch("east")
	check(is_same(center, cache.fetch("center")), "A hit reuses the object and refreshes its age")
	cache.fetch("west")
	var s := cache.stats()
	check(s.evictions==1 and s.resident==2 and s.peak==2, "Only least recent page evicted")
	check(s.bytes==int(pages.center.bytes)+int(pages.west.bytes), "Encoded byte count after eviction")
	check(is_same(center,cache.fetch("center")) and cache.stats().reads==3, "Recently used page stays")
	cache.fetch("east")
	check(cache.stats().reads==4 and cache.stats().demand_reads==4, "Earlier page must be reread")
	cache.fetch("far")
	check(center.text=="Study center" and not is_same(center, cache.fetch("center")), "External mounted reference survives eviction")
	check(cache.fetch("missing").is_empty() and "missing" in cache.failure, "Unknown object is a demand failure")
	check(cache.fetch("center").is_empty(),"Demand errors are sticky until setup")

func _background() -> void:
	_reset(1)
	var here := Vector2(1,1)
	cache.tick("main",here)
	check(cache.stats().worker_jobs==1 and cache.stats().pending==2, "At most one worker and a bounded queue")
	check(cache.fetch("center").get("text")=="Study center" and cache.stats().reads==1, "Demand joins an in-flight matching read")
	await _drain("main",here)
	check(cache.fetch("west").get("text")=="Study west" and cache.stats().prefetch_hits==2, "Closest cell and deterministic tie break")
	check(cache.stats().demand_reads==0 and cache.stats().resident==2,"Both reads served by prefetch")
	for i in 50: cache.tick("main",Vector2(7.99,0.01))
	check(cache.stats().worker_jobs==2, "Still in this cell, no background churn")
	await _drain("main",Vector2(9,1))
	check(cache.fetch("east").get("text")=="Study east" and cache.stats().reads==3,"Entering row keeps the shared page")
	check(cache.fetch("near").get("text")=="Study near" and cache.stats().reads==3,"Prefetch preserves nearer resident pages")
	_reset(1)
	await _drain("main",Vector2(7.9,1))
	check(cache.fetch("east").get("text")=="Study east" and cache.stats().demand_reads==0,"Closest cell edge takes priority over alphabetical direction")
	_reset(1)
	cache.tick("main",here)
	await _drain("annex",here)
	var s := cache.stats()
	check(s.discarded==1 and s.worker_jobs==2 and s.resident==1, "Late results and queued reads cannot cross zones")
	check(cache.fetch("annex").get("text")=="Study annex" and cache.stats().prefetch_hits==1,"Destination accepts only its own jobs")
	_reset(1,1)
	cache.tick("main",here)
	await _drain("main",Vector2(40,1))
	check(cache.stats().discarded==1 and cache.stats().reads==2 and cache.stats().peak==1, "Same-zone jump rejects stale completion")
	check(cache.fetch("far").get("text")=="Study far" and cache.stats().demand_reads==0, "Far cell won the race")
	_reset(1,1)
	for i in 64:
		cache.tick("main" if i%2 else "annex",here)
		check(cache.stats().pending<=2 and cache.stats().peak<=1, "One speculative worker at rapid crossing %d"%i)
	cache.close()
	cache.close()
	check(cache.stats().pending==0 and cache.stats().bytes==0 and cache.stats().resident==0, "Repeated close joins once and releases the cache")
	_reset(1)
	cache.tick("main",here)
	_reset(1)
	check(cache.stats().worker_jobs==0 and cache.stats().pending==0,"Replacing a revision joins the prior owner's work")

func _dense() -> void:
	_reset(1,2)
	var pos := Vector2(26,26)
	var distinct := {}
	for i in 42: distinct[pages["specimen_%02d"%i].sha] = true
	check(distinct.size()>=3,"Dense cell actually split")
	await _drain("main",pos)
	check(cache.stats().reads==2,"Dense cell warms only as many pages as fit")
	for i in 42:
		var record := cache.fetch("specimen_%02d"%i)
		check(record.get("text","").begins_with("Log %d "%i), "Exact payload %d across subpages"%i)
	var s := cache.stats()
	check(s.peak==2 and s.peak_bytes<=2*65536 and s.evictions>0, "Encoded pressure never exceeds the configured two-page limit")
	for i in 20: cache.tick("main",pos)
	check(cache.stats().worker_jobs==2,"The dense cell never queues an endless loop")
	print("Dense cell · %d pages, %d resident at peak, %d peak encoded bytes" % [distinct.size(),s.peak,s.peak_bytes])

func _failures() -> void:
	_reset(1)
	var file := Parts.blob_path(path,pages.west.sha)
	var original := FileAccess.get_file_as_bytes(file)
	if not check(DirAccess.remove_absolute(file)==OK, "Remove a single temporary payload"): return
	await _drain("main",Vector2(1,1))
	check(not cache.failure and cache.stats().prefetch_errors==1 and cache.stats().last_prefetch_error!="", "Missing neighbor is diagnostic only")
	check(cache.fetch("center").get("name")=="Center", "Healthy cell still available")
	var f := FileAccess.open(file,FileAccess.WRITE)
	f.store_buffer(original)
	f.close()
	check(cache.fetch("west").get("text")=="Study west", "Restored neighbor retries successfully on demand")
	_reset(0)
	var corrupt := original.duplicate()
	corrupt[0] = 32
	f = FileAccess.open(file,FileAccess.WRITE)
	f.store_buffer(corrupt)
	f.close()
	check(cache.fetch("west").is_empty() and "west" in cache.failure and pages.west.sha in cache.failure, "Damaged bytes never reach the caller")
	check(cache.stats().resident==0 and cache.stats().bytes==0,"Failed reads occupy no cache slots")
	f = FileAccess.open(file,FileAccess.WRITE)
	f.store_buffer(original)
	f.close()
	var swapped := pages.duplicate()
	swapped.east = pages.west
	swapped.west = pages.east
	cache.setup(path,swapped,{"size":8,"cache":2,"prefetch":0})
	check(cache.fetch("west").is_empty() and "does not belong" in cache.failure,"Reject a valid payload mapped to a different ID")
	var incomplete := pages.duplicate()
	incomplete.erase("near")
	cache.setup(path,incomplete,{"size":8,"cache":2,"prefetch":0})
	check(not cache.failure.is_empty() and cache.stats().reads==0,"Detect incomplete membership before opening a page")

func _run() -> void:
	if _prepare():
		_demand()
		await _background()
		await _dense()
		await _failures()
	cache.close()
	var directory := Parts.directory(path)
	if DirAccess.dir_exists_absolute(directory):
		for name in DirAccess.get_files_at(directory): DirAccess.remove_absolute(directory.path_join(name))
		DirAccess.remove_absolute(directory)
	if FileAccess.file_exists(path): DirAccess.remove_absolute(path)
	print("Page cache · %d checks, %d failures" % [checks,failures])
	quit(int(failures>0))
