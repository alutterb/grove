extends SceneTree
## Run by partition_scale_test in a fresh Godot process with --main-pack.
## No preloaded editor code, world source JSON or author-side fixtures.
var checks = 0
var failures = 0

func _initialize():
	call_deferred("_run")

func _expect(ok:bool,label:String)->bool:
	checks += 1
	if not ok:
		failures += 1
		push_error("Weather Archive pack · "+label)
	return ok

func _run():
	var slot = "user://weather-probe-%d-%d.json"%[OS.get_process_id(),Time.get_ticks_usec()]
	var game = load("res://main.tscn").instantiate()
	game.save_prefix = slot+"-"
	root.add_child(game)
	if not _expect(game._active,"Boot world from PCK"):
		game.free()
		quit(1)
		return
	_expect(not FileAccess.file_exists("res://grove.agents.json") and not FileAccess.file_exists("res://addons/grove/english.gd"),"Editor stays out of pack")
	var w = game.state.world
	_expect(w.title=="Weather Archive" and not w.theme.has("notes"),"Correct edition without author notes")
	_expect(w.zones.size()==96 and w.props.size()==6241 and w.partition.cache==4,"All 96 station directories in pack")
	_expect(game.partition_stats().reads==2 and not w.props.gauge_095_00.has("text"),"On-demand pack startup")
	var largest = 0
	var crossed = 0
	var longest = 0
	for i in 96:
		for frame in 4: await physics_frame
		var id = "gauge_%03d_00"%i
		var zone = "main" if i==0 else "station_%03d"%i
		if not _expect(game.state.data.zone==zone and game.props.has(id),"Arrive at "+zone): break
		var stats = game.partition_stats()
		largest = maxi(largest,stats.pinned)
		_expect(stats.pinned==game.props.size() and stats.pinned<=6,"Current zone pins only")
		_expect(stats.peak<=4 and stats.resident<=4 and stats.pending==0,"Page limit applies during travel")
		_expect(not w.props["gauge_%03d_00"%posmod(i-1,96)].has("text"),"No stale chart in the runtime directory")
		if i==47: _expect(w.props[id].get("color")=="#238f88","One scoped edit reached the packed game")
		game.interact_id(id,"props")
		var head = "Station %03d / Gauge 00"%i
		if not _expect(game.panel=="note" and game._log_entry.begins_with(head) and "Day 40" in game._log_entry,"Read "+head): break
		game.open_panel("")
		if i==47:
			_expect(game.state.data.goals.get("survey")==2 and game.quicksave(slot)=="","Preserve the two-chart objective")
		if i==95: _expect(game.state.data.flags.get("recorded",false),"All three target stations surveyed")
		var old = game.props[id]
		var start = Time.get_ticks_usec()
		game.interact_id("gate_%03d"%i,"props")
		longest = maxi(longest,Time.get_ticks_usec()-start)
		if not _expect(not game.partition_error and not is_instance_valid(old),"Release old scene after travel"): break
		crossed += 1
	for frame in 4: await physics_frame
	_expect(crossed==96 and game.state.data.zone=="main" and w.props.meridian.mesh.has("data"),"Circle back to the imported geometry")
	var counts = game.partition_stats()
	_expect(counts.evictions>90 and counts.peak==4,"Continuous cache eviction at capacity")
	_expect(game.quickload(slot)=="" and game.state.data.zone=="station_047","Recover the saved region from the pack")
	_expect(game.state.data.goals.get("survey")==2 and not game.state.data.flags.get("recorded",false),"Recover the partial survey")
	_expect(w.props.gauge_047_00.get("color")=="#238f88" and not w.props.meridian.mesh.has("data"),"Restore the revised chart, release the mesh")
	game.free()
	for frame in 6: await process_frame
	for suffix in ["",".tmp",".bak",".bak.tmp"]:
		if FileAccess.file_exists(slot+suffix): DirAccess.remove_absolute(slot+suffix)
	var result = {"checks":checks,"failures":failures,"portals":crossed,"longest_portal_us":longest,
		"peak_pinned":largest,"peak_pages":counts.peak,"peak_page_bytes":counts.peak_bytes,
		"reads":counts.reads,"evictions":counts.evictions,"bytes_read":counts.bytes_read}
	print("PACKED_ARCHIVE ",JSON.stringify(result))
	quit(int(failures>0))

