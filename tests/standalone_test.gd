extends SceneTree
## No engine download. If a matching release template is present, exercise the
## real player build as well as the packaging and failure paths.
const Export=preload("res://addons/grove/standalone.gd")
const Store=preload("res://addons/grove/workspace.gd")
var checks=0
var errors=0
var folder=ProjectSettings.globalize_path("user://game builds "+Crypto.new().generate_random_bytes(8).hex_encode())

func check(ok:bool,what:String)->bool:
	checks+=1
	if not ok:
		errors+=1
		printerr("FAILED: ",what)
	return ok

func _init(): startup.call_deferred()

func startup():
	if check(DirAccess.make_dir_absolute(folder)==OK,"Create a new fixture directory"):
		await studio()
		run()
		clean(folder)
	print("Standalone game export  %d checks, %d failures"%[checks,errors])
	quit(int(errors>0))

func studio():
	var game=folder.path_join("sample.json")
	var parent=folder.path_join("Studio")
	if not check(Store.export_world(Store.blank(),game)=="" and DirAccess.make_dir_absolute(parent)==OK,"Private Studio fixture"): return
	var screen=preload("res://addons/grove/studio.gd").new()
	screen.db=Store.new(game)
	root.add_child(screen)
	await process_frame
	screen.input.text="Build a standalone game."
	screen._submit()
	await process_frame
	var picker=screen.get_node_or_null("GroveGameDestination")
	if check(picker is FileDialog and picker.visible and picker.file_mode==FileDialog.FILE_MODE_OPEN_DIR,"English asks for a parent folder"):
		screen.busy=true
		picker.dir_selected.emit(parent)
		screen.busy=false
		await process_frame
		check(DirAccess.get_directories_at(parent).is_empty() and screen.note.text.contains("changed"),"Reject if an edit began during folder selection")
	screen._file_command(57)
	await process_frame
	picker=screen.get_node_or_null("GroveGameDestination")
	if check(picker is FileDialog and picker.visible,"Project menu opens the same dialog"):
		var source=Export._player(OS.get_name(),Engine.get_architecture_name())
		if source in Export.PLAYERS and FileAccess.file_exists(Export._templates().path_join(source)):
			picker.dir_selected.emit(parent)
			await process_frame
			check(screen.heading.text=="STANDALONE GAME" and screen.info.get_parsed_text().contains("Launch Game"),"Build from the editor. "+screen.note.text)
			check(DirAccess.get_directories_at(parent).size()==1 and screen.db.check_disk()=="","One build, world intact")
		else:
			picker.canceled.emit()
			await process_frame
			check(DirAccess.get_directories_at(parent).is_empty(),"Cancellation leaves no files")
	screen.free()
	await process_frame
	clean(parent)

func clean(dir:String):
	var handle=DirAccess.open(dir)
	if not handle: return
	handle.include_hidden=true
	for name in handle.get_files(): handle.remove(name)
	for name in handle.get_directories():
		if handle.is_link(name): handle.remove(name)
		else: clean(dir.path_join(name))
	DirAccess.remove_absolute(dir)

func run():
	for s in ["Build a standalone game.","  export my desktop build! ","Make a stand-alone player"]:
		check(Export.matches(s),"Recognize "+s)
	for s in ["build a house","Export all assets as GLB.","Build a standalone game in /tmp","export desktop game\nthen open it"]:
		check(not Export.matches(s),"Avoid accidental export on "+s)
	var world=Store.blank()
	world.title="../A & B | new?"
	world.theme.notes="DO NOT SHIP THE BRIEF"
	world.partition={"size":16,"cache":2,"page_kib":64,"prefetch":1}
	world.props.sign={"name":"Signal","kind":"sign","zone":"main","pos":[-20,3],"text":"This is game content."}
	var original=world.duplicate(true)
	check(Export._slug(world.title)=="A-B-new" and Export._slug("🌎")=="Game","Output stays under parent even for unsafe titles")
	check(Export._layout("Windows").binary=="Game.exe","Windows game launcher")
	check(Export._layout("macOS").pack=="Game.app/Contents/Resources/Game.pck","Mac resource inside bundle")
	check(Export._plist(world.title).contains("org.grove.game.g") and not Export._plist(world.title).contains("../"),"Generated XML uses a safe identifier")
	var credits=Export._credits({"props":{"cup":{"mesh":{"credit":"Artist A"}},"pot":{"mesh":{"surfaces":{"all":{"credit":"Artist B"}}}}}})
	check(credits.contains("Artist A") and credits.contains("Artist B"),"Both mesh and material credits")
	check(Export._build(world,folder,"Web","x86_64",folder).has("error"),"Refuse unsupported target")
	check(Export._build(world,folder,"Linux","x86_64",folder).has("error"),"Refuse absent runtime")
	var spoof=folder.path_join("linux_release.x86_64")
	check(Export._save(spoof,"Not an engine."),"Prepare corrupt template")
	for path in ["relative","res://",folder.path_join("missing")]:
		check(Export._build(world,path,"Linux","x86_64",folder).has("error"),"Refuse output parent "+path)
	var result=Export._build(world,folder,"Linux","x86_64",folder)
	check(result.get("error","").contains("checksum"),"Fail closed on modified template")
	var dir=DirAccess.open(folder)
	dir.include_hidden=true
	check(dir.get_directories().is_empty(),"Failed stage removed")
	var existing="A-B-new-Linux-x86_64"
	check(dir.make_dir(existing)==OK,"Create an existing build")
	var sentinel=folder.path_join(existing+"/mine")
	check(Export._save(sentinel,"private"),"Seed existing build")
	check(Export._build(world,folder,"Linux","x86_64",folder).get("error","").contains("already exists") and FileAccess.get_file_as_string(sentinel)=="private","Never replace existing files")
	clean(folder.path_join(existing))
	if OS.get_name()=="Linux":
		check(dir.create_link(spoof,existing)==OK,"Create a symbolic link")
		check(Export._build(world,folder,"Linux","x86_64",folder).get("error","").contains("already exists"),"Refuse symbolic link as destination")
		dir.remove(existing)
	var pack=folder.path_join("verify.pck")
	var source=Export._player(OS.get_name(),Engine.get_architecture_name())
	if source in Export.PLAYERS and FileAccess.file_exists(Export._templates().path_join(source)):
		result=Export.build(world,folder)
		if not check(not result.has("error"),"Build native game. "+result.get("error","")): return
		pack=result.pack
		check(result.path.get_base_dir()==folder,"Published inside selected parent")
		check(FileAccess.file_exists(result.launcher) or DirAccess.dir_exists_absolute(result.launcher),"Native game exists")
		for name in Export.NOTICES:
			check(FileAccess.get_sha256(result.path.path_join(name))==FileAccess.get_sha256("res://"+name),"Notice "+name)
		for name in ["PLAY.txt","ASSET_CREDITS.txt"]:
			check(FileAccess.file_exists(result.path.path_join(name)),"Ship "+name)
		check(not FileAccess.file_exists(result.path.path_join("grove.agents.json")),"No model settings beside player")
		if OS.get_name()=="Linux":
			var output=[]
			var status=OS.execute(result.launcher,["--headless","--verbose","--fixed-fps","60","--quit-after","4"],output,true)
			var log="\n".join(output)
			check(status==0 and log.contains("res://runtime/game.gd") and not log.contains("ERROR:"),"Run native release player without --main-pack. "+log.left(300))
			check(FileAccess.get_sha256(result.launcher)==Export.PLAYERS[source],"Verified engine in final folder")
		print("Verified standalone build ",result.platform)
	else:
		print("No installed desktop template. Checking the runtime pack separately.")
		if not check(Export.Pack.build(world,pack)=="","Create the underlying game pack"): return
	check(world==original,"The build leaves authoring data intact")
	if not check(ProjectSettings.load_resource_pack(pack,true),"Mount standalone game snapshot"): return
	check(FileAccess.file_exists("res://.godot/global_script_class_cache.cfg"),"Release player has a generated class map")
	var loaded=Store.read_world(Store.WORLD)
	if not check(not loaded.has("error"),"Read the packed game"): return
	check(not loaded.world.theme.has("notes") and not loaded.world.theme.has("voice"),"Private authoring theme fields stripped")
	check(loaded.world.props.sign.text=="This is game content.","Gameplay pages retained")
