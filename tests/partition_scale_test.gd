extends SceneTree
## Build a fresh, playable survey larger than 16 MiB. The optional
## --example NAME argument writes a portable copy in a new project subdirectory.
const Game = preload("res://runtime/game.gd")
const Store = preload("res://addons/grove/workspace.gd")
const English = preload("res://addons/grove/english.gd")
const Pack = preload("res://addons/grove/pack.gd")
const Parts = preload("res://runtime/partitions.gd")
const STATIONS = 96
const GAUGES = 64
const EDITED = "gauge_047_00"
const MIB = 1024 * 1024
const CONFIG = """Call the game "Weather Archive"
Disable combat, inventory, journal and progression
Enable navigation and streaming
Set cell size to 8 meters
Set active radius to 1 cell
Prefetch 1 ring
Load 6 models per frame
Set world extent to 96 meters
Freeze time
Start in Main at (0, 2)
Add an armillary named Meridian at (-5, 5)
Set the theme notes to "Author notes stay in the editable project."
Enable world partitioning
Set partition size to 32 meters
Cache 4 world pages
Prefetch 0 partition rings
Set the page budget to 256 KiB"""
const ROUTE = """Add a goal named Survey: use props.gauge_000_00 then use props.gauge_047_00 then use props.gauge_095_00
When Survey is complete set recorded true"""
var checks = 0
var failures = 0
var stats = {}
var sandbox = ""
var output_folder = ""
var fixture = ""
var pack_path = ""

func _initialize():
	call_deferred("_run")

func _expect(ok:bool, detail:String)->bool:
	checks += 1
	if not ok:
		failures += 1
		push_error("Partition scale · " + detail)
	return ok

func _english(w:Dictionary,commands:String,selection:Dictionary={})->Dictionary:
	var plan = English.plan(commands,w,selection)
	if not _expect(not plan.has("error"),str(plan.get("error",""))): return {}
	var result = Store.apply(w,plan)
	if not _expect(not result.has("error"),str(result.get("error",""))): return {}
	return result.world

func _station(i:int)->String:
	return "main" if i==0 else "station_%03d"%i

func _chart(station:int,gauge:int)->String:
	# Each note is player-visible, with a separate deterministic weather series.
	# No whitespace padding, hidden fields or oversized individual objects.
	var rng = RandomNumberGenerator.new()
	rng.seed = 17077 + station * GAUGES + gauge
	var lines = PackedStringArray(["Station %03d / Gauge %02d\nDaily conditions · simulated observations"%[station,gauge]])
	var temperature = rng.randi_range(12,29)
	for day in range(1,41):
		temperature = clampi(temperature+rng.randi_range(-3,3),8,35)
		lines.append("Day %02d   air %02d C   dew %02d C   wind %03d deg %02d kt   sky %02d %%   pressure %04d hPa"%[
			day,temperature,temperature-rng.randi_range(0,8),rng.randi_range(0,359),rng.randi_range(0,24),
			rng.randi_range(0,99),rng.randi_range(975,1034)])
	return "\n".join(lines)

func _design()->Dictionary:
	var w = _english(Store.blank(),CONFIG)
	if w.is_empty(): return {}
	if not _expect(Parts.config(w)=={"size":32,"cache":4,"prefetch":0,"page_kib":256},"Exact English page settings"): return {}
	for i in STATIONS:
		var zone = _station(i)
		w.zones[zone] = {"name":"Station %03d"%i,"style":"empty"}
		w.props["gate_%03d"%i] = {"kind":"portal","name":"Next station","zone":zone,
			"pos":[0,0],"arrival":[0,2],"to":_station((i+1)%STATIONS)}
		for j in GAUGES:
			w.props["gauge_%03d_%02d"%[i,j]] = {
				"name":"Gauge %03d/%02d"%[i,j],"kind":"console","zone":zone,
				"pos":[2+(j%8)*8,2+(j>>3)*8],"text":_chart(i,j)}
	stats["zones"] = STATIONS
	stats["observations"] = STATIONS * GAUGES * 40
	stats["charts"] = STATIONS * GAUGES
	stats["props"] = w.props.size()
	return _english(w,ROUTE)

func _layout(path:String)->Dictionary:
	var lazy = Parts.read(path,true)
	if not _expect(lazy.has("pages"),str(lazy.get("error","Missing payload index"))): return {}
	if not _expect(lazy.pages.size()==stats.props,"Every prop indexed"): return {}
	var hashes = {}
	for id in lazy.pages:
		var entry = lazy.pages[id]
		hashes[entry.sha] = int(entry.bytes)
	var bytes = 0
	for n in hashes.values(): bytes += n
	var head = FileAccess.open(path,FileAccess.READ)
	var root_bytes = head.get_length()
	var manifest = JSON.parse_string(head.get_as_text())
	head.close()
	var catalog = {}
	var index_bytes = 0
	for entry in manifest.catalog:
		catalog[entry.sha] = entry.table
		index_bytes += int(entry.bytes)
	var max_file = root_bytes
	var files = DirAccess.get_files_at(Parts.directory(path))
	for file in files:
		if not file.ends_with(".json"): continue
		var f = FileAccess.open(Parts.directory(path).path_join(file),FileAccess.READ)
		max_file = maxi(max_file,f.get_length())
		f.close()
	_expect(root_bytes < MIB and max_file<=16*MIB,"Small manifest and bounded individual files")
	_expect(hashes.size()>=STATIONS*4 and bytes>16*MIB,"Full readable chart payloads exceed 16 MiB")
	_expect(not lazy.world.props[EDITED].has("text") and not lazy.world.props.meridian.mesh.has("data"),"Directory opens without note or GLB payloads")
	return {"hashes":hashes,"pages":lazy.pages,"bytes":bytes,"manifest":root_bytes,"largest":max_file,"disk_files":files.size(),
		"catalog":catalog,"catalog_bytes":index_bytes}

func _author()->bool:
	var w = _design()
	if w.is_empty(): return false
	var flat = w.duplicate()
	flat.erase("partition")
	stats["flat_compact_bytes"] = JSON.stringify(flat,"",true,true).to_utf8_buffer().size()
	if not _expect(stats.flat_compact_bytes>16*MIB and Store.verify(flat).has("world"),"Large single-file draft"): return false
	var db = Store.new(fixture)
	var err = Store.export_world(flat,fixture)
	if not _expect(not err,err): return false
	err = db.open()
	if not _expect(not err,err): return false
	if not _expect(db.world.props.size()==flat.props.size() and db.world.props[EDITED].text==_chart(47,0),"Reopen a large single-file draft"): return false
	flat = {}
	err = db.commit(Store.blank(),db.revision)
	if not _expect(not err,err): return false
	err = db.travel(true)
	if not _expect(not err and db.world.props.has(EDITED),"Undo a replacement of the large game. "+err): return false
	err = db.travel(false)
	if not _expect(not err,err): return false
	var start = Time.get_ticks_msec()
	err = db.commit(w,db.revision)
	if not _expect(err.is_empty(),err): return false
	stats["initial_commit_ms"] = Time.get_ticks_msec()-start
	var before = _layout(fixture)
	if before.is_empty(): return false
	w = {}
	start = Time.get_ticks_msec()
	err = db.open()
	if not _expect(err.is_empty(),err): return false
	stats["editor_reopen_ms"] = Time.get_ticks_msec()-start
	_expect(db.world.props[EDITED].text==_chart(47,0),"Original chart survives reload")
	var target = {"table":"props","id":EDITED}
	var next = _english(db.world,"Color it teal",target)
	if next.is_empty(): return false
	var diff = Store.compare(db.world,next)
	_expect(diff.size()==1 and diff[0].record=="props."+EDITED and diff[0].field=="color","English edit is isolated")
	start = Time.get_ticks_msec()
	err = db.commit(next,db.revision)
	if not _expect(err.is_empty(),err): return false
	stats["edit_commit_ms"] = Time.get_ticks_msec()-start
	next = {}
	var after = _layout(fixture)
	if after.is_empty(): return false
	var reused = 0
	for sha in before.hashes:
		if after.hashes.has(sha): reused += 1
	var changed = before.pages[EDITED].sha
	var isolated = true
	for id in before.pages:
		if (before.pages[id].sha==changed) != (before.pages[id].sha!=after.pages[id].sha): isolated=false
	_expect(isolated and reused+1==before.hashes.size() and reused+1==after.hashes.size(),"Only the selected cell's payload changed")
	stats["payload_pages"] = after.hashes.size()
	stats["reused_payload_pages"] = reused
	stats["new_part_files"] = after.disk_files-before.disk_files
	stats["catalog_pages"] = after.catalog.size()
	stats["catalog_bytes"] = after.catalog_bytes
	var changed_tables = []
	for sha in after.catalog:
		if not before.catalog.has(sha): changed_tables.append(after.catalog[sha])
	_expect(not changed_tables.is_empty() and changed_tables.all(func(key): return key=="index"),"Unrelated shared tables retain their hashes after reopening")
	stats["new_catalog_pages"] = changed_tables
	stats["current_revision_bytes"] = after.manifest+after.catalog_bytes+after.bytes
	stats["payload_bytes"] = after.bytes
	stats["manifest_bytes"] = after.manifest
	stats["largest_part_or_manifest"] = after.largest
	var portable = output_folder.path_join("Weather-Archive.json")
	err = Store.export_world(db.world,portable)
	if not _expect(err.is_empty(),err): return false
	var exported = Store.read_world(portable)
	if not _expect(exported.has("world"),str(exported.get("error","Invalid portable design"))): return false
	_expect(exported.world==db.world and exported.world.props[EDITED].color=="#238f88","Independent exported world round trip")
	exported = {}
	start = Time.get_ticks_msec()
	err = Pack.build(db.world,pack_path)
	if not _expect(err.is_empty(),err): return false
	stats["pack_build_ms"] = Time.get_ticks_msec()-start
	var pck = FileAccess.open(pack_path,FileAccess.READ)
	stats["packed_bytes"] = pck.get_length()
	pck.close()
	return failures==0


func _key(code:Key,down:bool):
	var event = InputEventKey.new()
	event.keycode = code
	event.physical_keycode = code
	event.pressed = down
	Input.parse_input_event(event)
	Input.flush_buffered_events()

func _play(game):
	game._world_path = fixture
	game.save_prefix = sandbox.path_join("play-")
	var start = Time.get_ticks_msec()
	root.add_child(game)
	stats["boot_ms"] = Time.get_ticks_msec()-start
	if not _expect(game._active,"Start from an on-disk partitioned world. "+game.partition_error): return
	for i in 8: await physics_frame
	var initial = game.partition_stats()
	stats["boot_payload_reads"] = initial.reads
	stats["boot_payload_bytes"] = initial.bytes_read
	stats["boot_props"] = initial.pinned
	stats["initial_design_bytes"] = stats.manifest_bytes+stats.catalog_bytes+initial.bytes_read
	_expect(stats.initial_design_bytes<stats.current_revision_bytes/10,"Manifest, shared tables, index and initial prop pages below a tenth of all design bytes")
	_expect(initial.reads==2 and initial.pinned==6 and initial.pending==0,"Read only the origin cell and the armillary cell")
	_expect(initial.bytes_read<stats.payload_bytes/20,"Read a small fraction of the prop payload")
	_expect(game.state.world.props.meridian.mesh.has("data"),"Real imported mesh materialized at spawn")
	_expect(not game.state.world.props.gauge_095_00.has("text"),"Distant chart contents not materialized")
	var slot = sandbox.path_join("seam.json")
	_expect(game.quicksave(slot)=="","Save before the crossing")
	_key(KEY_SHIFT,true)
	_key(KEY_DOWN,true)
	var origin = game.region
	for frame in 660:
		await physics_frame
		if game.player.position.z>57.4 or game.partition_error: break
	_key(KEY_DOWN,false)
	_key(KEY_SHIFT,false)
	for i in 20: await physics_frame
	stats["walk_m"] = snappedf(game.player.position.z-2,0.01)
	stats["cell_crossings"] = game.stream_stats().cell_z
	_expect(is_instance_valid(origin) and origin==game.region and game.player.is_on_floor(),"Continuous same-scene crossing")
	_expect(game.partition_error=="" and game.stream_stats().stalls==0 and stats.walk_m>55,"Walk beyond the next disk cell")
	_expect(not game.state.world.props.gauge_000_00.has("text") and not game.state.world.props.meridian.mesh.has("data"),"Evicted charts and geometry return to compact records")
	game.interact_id("gauge_000_56","props")
	_expect(game.panel=="note" and game._log_entry==_chart(0,56),"Read the expected 40-day series in the distant cell")
	game.open_panel("")
	_expect(game.quickload(slot)=="" and game.props.has("meridian"),"Reload at spawn")
	for i in 5: await physics_frame
	game.interact_id("gate_000","props")
	for i in 5: await physics_frame
	_expect(game.state.data.zone=="station_001" and game.props.has("gauge_001_00"),"New station mounted")
	_expect(not game.state.world.props.meridian.mesh.has("data"),"Imported geometry retired on travel")
	_expect(game.quickload(slot)=="" and game.state.data.zone=="main","Save returns across zones")
	for i in 5: await physics_frame
	_expect(game.state.world.props.meridian.mesh.has("data") and not game.state.world.props.gauge_001_00.has("text"),"Restored records match the saved cell")

func _run_pack():
	# A separate process resolves every res:// path inside the PCK. Launch
	# without a project in its working directory and no editor files in the pack.
	var report = []
	var cmd = ["--headless","--no-header","--fixed-fps","60","--path",sandbox,
		"--main-pack",pack_path,"--script",ProjectSettings.globalize_path("res://tests/partition_pack_probe.gd")]
	var code = OS.execute(OS.get_executable_path(),cmd,report,true)
	var log = "".join(report).strip_edges()
	print(log)
	_expect(code==0 and "PACKED_ARCHIVE " in log and "ERROR:" not in log and "leaked at exit" not in log,"Independent game pack completed every station")

func _erase_temporary(path:String):
	var folder = DirAccess.open(path)
	if not folder: return
	folder.include_hidden = true
	for name in folder.get_files(): folder.remove(name)
	for name in folder.get_directories():
		if not folder.is_link(name): _erase_temporary(path.path_join(name))
		else: folder.remove(name)
	DirAccess.remove_absolute(path)

func _run():
	var args = OS.get_cmdline_user_args()
	if args:
		if args.size()!=2 or args[0]!="--example" or not RegEx.create_from_string("^[a-zA-Z0-9][a-zA-Z0-9_-]{0,63}\\z").search(args[1]):
			printerr("Use --example NAME with a new subfolder name.")
			quit(1)
			return
		output_folder = ProjectSettings.globalize_path("res://"+args[1])
		if DirAccess.make_dir_absolute(output_folder)!=OK:
			printerr("Choose a new subfolder. Existing folders are left intact.")
			quit(1)
			return
	sandbox = ProjectSettings.globalize_path("user://partition-scale-%d-%d"%[OS.get_process_id(),Time.get_ticks_usec()])
	if DirAccess.make_dir_absolute(sandbox)!=OK:
		printerr("Unable to create the temporary project.")
		quit(1)
		return
	if not output_folder:
		output_folder = sandbox.path_join("export")
		_expect(DirAccess.make_dir_absolute(output_folder)==OK,"Reserve portable export location")
	fixture = sandbox.path_join("test.json")
	pack_path = output_folder.path_join("Weather-Archive.pck")
	if failures==0 and _author():
		var game = Game.new()
		await _play(game)
		game.free()
		for i in 6: await process_frame
		if failures==0: _run_pack()
	_erase_temporary(sandbox)
	_expect(not DirAccess.dir_exists_absolute(sandbox),"Temporary project and sidecars removed")
	print("PARTITION_SCALE ",JSON.stringify(stats))
	if args and failures==0: print("Exported Weather Archive to ",output_folder)
	print("Partition scale · %d checks, %d failures"%[checks,failures])
	quit(int(failures>0))

