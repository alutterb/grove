extends SceneTree
## This file doubles as a probe launched outside the authoring project. In
## that process all res:// reads go to the exported pack. No author paths or
## preloaded editor scripts are required for its runtime checks.
const Tile=preload("res://runtime/texture_tile.gd")
const Jobs=preload("res://runtime/texture_jobs.gd")
const ROOT="res://grove-tiles"
const BASE={"pattern":"copper","seed":31,"resolution":256}
const ALT={"pattern":"slate","seed":31,"resolution":64}
const REMOTE={"pattern":"oak","resolution":128}
var checks=0
var failed=0

func check(ok:bool,label:String)->bool:
	checks+=1
	if not ok:
		failed+=1
		printerr("FAILED: ",label)
	return ok

func _init(): run.call_deferred()

func run():
	var args=OS.get_cmdline_user_args()
	if args.size()==2 and args[0]=="--tile-bake":
		await probe(args[1])
		print("PACKED_TILES ",args[1]," · ",checks," checks, ",failed," failures")
	else:
		exercise()
		print("Texture bake · ",checks," checks, ",failed," failures")
	quit(int(failed>0))

func exercise():
	var Store=load("res://addons/grove/workspace.gd")
	var Pack=load("res://addons/grove/pack.gd")
	var Bake=load("res://addons/grove/texture_bake.gd")
	var w=Store.blank()
	w.zones.annex={"name":"Annex","style":"empty"}
	var first=BASE.duplicate(true)
	first.when={"flag":"cool","value":true,"finish":ALT}
	var second=BASE.merged({"rotation":40,"mapping":"triplanar","tiles":2,"relief":0.6})
	second.when={"flag":"same","value":true,"finish":BASE.merged({"tiles":3})}
	w.props={
		"a":{"kind":"box","name":"West","zone":"main","pos":[-2,1],"finish":first},
		"b":{"kind":"box","name":"East","zone":"main","pos":[2,1],"finish":second},
		"c":{"kind":"box","name":"Panel","zone":"annex","pos":[0,0],"finish":REMOTE},
		"d":{"kind":"box","name":"Blank","zone":"main","pos":[0,-3]}}
	var before=w.duplicate(true)
	var tiles=Bake.inventory(w)
	var base=Tile.key(BASE,128)
	var alt=Tile.key(ALT,64)
	var remote=Tile.key(REMOTE,128)
	if not check(tiles.size()==3 and tiles.has_all([base,alt,remote]),"opt-out inventory uses defaults"):return
	check(tiles[base].users==["a","b"] and tiles[base].spec==BASE,"dedup UV edits and same-object aliases")
	check(tiles[alt].users==["a"] and tiles[alt].size==64,"alternate keeps its authored resolution")
	check(tiles[remote].users==["c"],"include remote tiles")
	tiles[base].spec.seed=1
	check(before==w,"inventory detached from original")
	var peak=w.duplicate(true)
	peak.textures={"size":32}
	for tile in Bake.inventory(peak).values(): check(tile.size==32,"project cap")
	var invalid=peak.duplicate(true)
	invalid.props.c.finish={"pattern":"unknown"}
	check(not Bake.inventory(invalid) and "props.c" in Bake.add_to_pack(invalid,PCKPacker.new()),"reject invalid recipes before writing")
	check(Bake.add_to_pack(w,null)=="","no pack work when disabled")
	check(Bake.add_to_pack(peak,null)!="","reject missing destination")
	var folder=ProjectSettings.globalize_path("user://bake-%d-%d"%[OS.get_process_id(),Time.get_ticks_usec()])
	if not check(DirAccess.make_dir_recursive_absolute(folder)==OK,"temporary directory"): return
	for codec in ["off","raw","zstd"]:
		var world=w.duplicate(true)
		if codec!="off": world.textures={"compression":codec}
		if codec=="zstd": world.partition={}
		var file=folder.path_join(codec+".pck")
		var problem=Pack.build(world,file)
		if not check(not problem,"build "+codec+". "+problem): continue
		var log=[]
		var arg=["--headless","--no-header","--fixed-fps","60","--path",folder,
			"--main-pack",file,"--script",ProjectSettings.globalize_path("res://tests/texture_bake_test.gd"),
			"--","--tile-bake",codec]
		var code=OS.execute(OS.get_executable_path(),arg,log,true)
		var text="".join(log).strip_edges()
		print(text)
		check(code==0 and ("PACKED_TILES "+codec) in text and not "ERROR:" in text and not "leaked at exit" in text,"fresh process "+codec)
		DirAccess.remove_absolute(file)
	DirAccess.remove_absolute(folder)
	check(w==before,"export left input untouched")

func wait_for_tiles(game,count:int):
	for i in 500:
		await process_frame
		var stats=game.texture_stats()
		if stats.bound==2 and stats.jobs.jobs_delivered>=count: return true
		if i%4==0: OS.delay_msec(1)
	return false

func probe(codec:String):
	check(not FileAccess.file_exists("res://addons/grove/texture_bake.gd"),"no editor baker in pack")
	var files=DirAccess.get_files_at(ROOT) if DirAccess.dir_exists_absolute(ROOT) else PackedStringArray()
	check(files.size()==(0 if codec=="off" else 3),"distinct packed files")
	if codec!="off":
		for pair in [[BASE,128],[ALT,64],[REMOTE,128]]:
			var key=Tile.key(pair[0],pair[1])
			var path=Jobs.path(ROOT,key,codec)
			if not check(path.get_file() in files,"resolved tile path"): continue
			var blob=FileAccess.get_file_as_bytes(path)
			check(Tile.decode(blob,key,pair[1],codec).has("color"),"decode packed tile")
			if codec=="raw": check(blob.size()==Tile.bytes(pair[1])+80,"raw payload")
			else: check(blob.size()<Tile.bytes(pair[1]),"zstd payload")
	var game=load("res://main.tscn").instantiate()
	game.save_prefix="user://tilepack-%d-"%Time.get_ticks_usec()
	root.add_child(game)
	if check(game._active,"boot packed game"):
		if codec=="off":
			check(not game.texture_stats().enabled and game.props.a.has_meta("grove_finish_spec"),"legacy material untouched")
		else:
			check(await wait_for_tiles(game,1),"load initial tile")
			var jobs=game.texture_stats().jobs
			check(jobs.jobs_baked==1 and jobs.jobs_generated==0,"both props share one baked tile")
			game.state.data.flags={"cool":true}
			check(await wait_for_tiles(game,2),"switch material")
			var status=game.texture_stream.status("a")
			check(status.get("key")==Tile.key(ALT,64),"alternate bound from pack")
			check(game.texture_stream.status("b").get("key")==Tile.key(BASE,128),"other prop preserved")
			jobs=game.texture_stats().jobs
			check(jobs.jobs_baked==2 and jobs.jobs_generated==0 and jobs.jobs_corrupt==0 and jobs.jobs_failed==0,"both jobs read from pack")
	game.free()
	await process_frame
