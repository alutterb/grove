@tool
extends RefCounted
## One native desktop player, a game-only pack and human-readable notices.
## Neither the prompt nor the project file gets to pick executable code.
const Pack = preload("res://addons/grove/pack.gd")
const NOTICES = ["LICENSE", "THIRD_PARTY_NOTICES.txt"]
# Official Godot 4.8-stable, Godot_v4.8-stable_export_templates.tpz.
# Digest the copied file before publishing it (before local signing on macOS).
const PLAYERS = {
	"linux_release.x86_64":"b82e14a8372e07ac58abf333459175bbe2c156e2c66258390dcc7adb4900a535",
	"linux_release.arm64":"db7d7d06119746bfc039cf647f54cf751326271d172c1a9c668e74eaac99d15b",
	"windows_release_x86_64.exe":"582330ed96d4981bc408e6db5cf2c46033c5e46c43254f229a6ab1ee1711f9eb",
	"windows_release_arm64.exe":"e5a08c5ad5b1c604f32c2d346d81c09166fca5808f2eadfe3b60c6cda0565582",
	"godot_macos_release.arm64":"6daf29e72ac0d77c2125573208bbf5e65692dcad419b9f6293208bb897f9d782",
	"godot_macos_release.x86_64":"ed7a129d338004cfd5e1a30ad3e062c88ed546ee59595a394d596d827362d406"
}

static func matches(s:String)->bool:
	var re = RegEx.create_from_string("^(build|export|make|package|create) (a |an |the |my |this )?(standalone|stand-alone|desktop) (game|build|app|player)[.!]?$")
	return re.search(s.to_lower().strip_edges()) != null

static func choose(host)->void:
	if host.pending or host.busy or host.request_context:
		host._notify("Finish reviewing the current edit before building.",host.AMBER)
		return
	if host.focused:
		host._notify("Return to the full editor before building the game.",host.AMBER)
		return
	if not host.db.world or host.db.failure:
		host._failure("Load a saved game first.")
		return
	var picker=FileDialog.new()
	picker.name="GroveGameDestination"
	picker.access=FileDialog.ACCESS_FILESYSTEM
	picker.file_mode=FileDialog.FILE_MODE_OPEN_DIR
	picker.title="Choose a parent folder for the standalone "+OS.get_name()+" game"
	var documents=OS.get_system_dir(OS.SYSTEM_DIR_DOCUMENTS)
	if DirAccess.dir_exists_absolute(documents): picker.current_dir=documents
	host.add_child(picker)
	picker.dir_selected.connect(_export.bind(host,host.db.revision))
	picker.canceled.connect(picker.queue_free)
	picker.dir_selected.connect(func(_path): picker.queue_free())
	picker.popup_centered_ratio(0.76)

static func _export(parent:String,host,revision:String)->void:
	if host.pending or host.busy or host.request_context or host.focused or revision!=host.db.revision:
		host._notify("The project changed. Choose Build standalone game again.",host.AMBER)
		return
	var problem=host.db.check_disk()
	if problem:
		host._failure(problem)
		return
	var result=build(host.db.world,parent)
	if result.has("error"):
		host._failure(result.error)
		return
	host._open_right("STANDALONE GAME")
	host._text("Your "+result.platform+" build is ready.",host.MINT,17,2)
	host._text(result.path,host.TEXT,14,2)
	host._text("Launch "+result.launcher.get_file()+". Share the entire folder, including its game data and notices. Players do not need Grove, Godot or a model.",host.SOFT,13,2)
	host._text("Review asset credits before sharing. Public distribution may also require signing or notarization.",host.AMBER,13,2)
	host._link("Back to details","details")
	host._notify("Built "+result.launcher.get_file(),host.MINT)

static func _player(platform:String,arch:String)->String:
	match platform:
		"Linux": return "linux_release."+arch
		"Windows": return "windows_release_"+arch+".exe"
		"macOS": return "godot_macos_release."+arch
	return ""

static func _templates()->String:
	if OS.has_environment("GROVE_TEMPLATES"):
		return OS.get_environment("GROVE_TEMPLATES").replace("\\","/")
	var adjacent=ProjectSettings.globalize_path("res://../Templates").simplify_path()
	if DirAccess.dir_exists_absolute(adjacent): return adjacent
	return OS.get_data_dir().path_join("Grove Studio/CP10/Templates")

static func build(world:Dictionary,parent:String)->Dictionary:
	return _build(world,parent,OS.get_name(),Engine.get_architecture_name(),_templates())

static func _slug(title:String)->String:
	var slug=RegEx.create_from_string("[^A-Za-z0-9]+").sub(title,"-",true)
	slug=slug.trim_prefix("-").left(54).trim_suffix("-")
	return slug if slug else "Game"

static func _build(world:Dictionary,parent:String,platform:String,arch:String,templates:String)->Dictionary:
	var player=_player(platform,arch)
	if not PLAYERS.has(player):
		return {"error":"No desktop player for "+platform+" "+arch+"."}
	if not templates.is_absolute_path() or not FileAccess.file_exists(templates.path_join(player)):
		return {"error":"Missing Godot 4.8 release player "+player+". Check the Templates folder and docs/STANDALONE.md."}
	if parent.is_empty() or not parent.is_absolute_path():
		return {"error":"Choose an existing parent folder."}
	var directory=DirAccess.open(ProjectSettings.globalize_path(parent))
	if not directory: return {"error":"Could not open the destination folder."}
	var base=directory.get_current_dir().simplify_path()
	var source=ProjectSettings.globalize_path("res://").simplify_path().trim_suffix("/")
	if (base+"/").to_lower().begins_with((source+"/").to_lower()):
		return {"error":"Choose a folder outside the Grove project."}
	var title=world.get("title")
	if not title is String or title.length()>100: return {"error":"Choose a valid game title."}
	var name=_slug(title)+"-"+platform+"-"+arch
	var path=base.path_join(name)
	if directory.dir_exists(name) or directory.file_exists(name) or directory.is_link(name):
		return {"error":"A build named "+name+" already exists. Choose another parent folder or move that build first."}
	# Never stage files in an existing folder, even after an interrupted build.
	var stage=base.path_join(".grove-"+Crypto.new().generate_random_bytes(12).hex_encode())
	if DirAccess.make_dir_absolute(stage)!=OK: return {"error":"Cannot create the game folder. Choose a writable location."}
	var layout=_layout(platform)
	var issue=_write(world,stage,layout,templates.path_join(player),player)
	if not issue and platform=="macOS":
		var output=[]
		if OS.get_name()!="macOS" or OS.execute("/usr/bin/codesign",["--force","--sign","-","--timestamp=none",stage.path_join(layout.launcher)],output,true)!=0:
			issue="Local signing failed. Build on a Mac with codesign installed."
	if not issue and (directory.dir_exists(name) or directory.file_exists(name) or directory.is_link(name) or DirAccess.rename_absolute(stage,path)!=OK):
		issue="Cannot publish the game folder. Check available space and choose a different destination."
	if issue:
		_cleanup(stage,layout)
		return {"error":issue}
	return {"path":path,"platform":platform+" "+arch,"launcher":path.path_join(layout.launcher),"pack":path.path_join(layout.pack)}

static func _layout(platform:String)->Dictionary:
	if platform=="macOS":
		return {"launcher":"Game.app","binary":"Game.app/Contents/MacOS/Game","pack":"Game.app/Contents/Resources/Game.pck"}
	var binary="Game.exe" if platform=="Windows" else "Game"
	return {"launcher":binary,"binary":binary,"pack":"Game.pck"}

static func _write(world:Dictionary,stage:String,layout:Dictionary,source:String,player:String)->String:
	var binary=stage.path_join(layout.binary)
	var pack=stage.path_join(layout.pack)
	if layout.launcher=="Game.app":
		if DirAccess.make_dir_recursive_absolute(binary.get_base_dir())!=OK or DirAccess.make_dir_recursive_absolute(pack.get_base_dir())!=OK:
			return "Cannot prepare the macOS app."
		if not _save(stage.path_join("Game.app/Contents/Info.plist"),_plist(world.title)):
			return "Cannot write the macOS app settings."
	var issue=Pack.build(world,pack)
	if issue: return issue
	for notice in NOTICES:
		if DirAccess.copy_absolute("res://"+notice,stage.path_join(notice))!=OK:
			return "Cannot copy "+notice+"."
	var instructions="Open "+layout.launcher+" to play. Keep the entire folder together.\nUse Esc for the game menu.\n\nEngine and runtime licenses are in LICENSE and THIRD_PARTY_NOTICES.txt.\n"
	if not _save(stage.path_join("PLAY.txt"),instructions) or not _save(stage.path_join("ASSET_CREDITS.txt"),_credits(world)):
		return "Cannot save game instructions and credits."
	# 0755 on POSIX. Do not copy the editor or recurse into an installation.
	if DirAccess.copy_absolute(source,binary,-1 if player.ends_with(".exe") else 493)!=OK:
		return "Cannot copy the desktop player. Check folder permissions and available space."
	if FileAccess.get_sha256(binary)!=PLAYERS[player]:
		return "Unexpected player checksum. Replace "+player+" with the official Godot 4.8 release template."
	return ""

static func _save(path:String,message:String)->bool:
	var file=FileAccess.open(path,FileAccess.WRITE)
	if not file: return false
	file.store_string(message)
	file.flush()
	return file.get_error()==OK and file.get_length()==message.to_utf8_buffer().size()

static func _credits(world:Dictionary)->String:
	var lines=PackedStringArray(["Credits supplied with imported meshes and materials",""])
	for id in world.props:
		var mesh=world.props[id].get("mesh",{})
		if not mesh is Dictionary: continue
		if mesh.has("credit"): lines.append(id+" — "+mesh.credit)
		for channel in mesh.get("surfaces",{}):
			var surface=mesh.surfaces[channel]
			if surface.has("credit"): lines.append(id+" ("+channel+") — "+surface.credit)
	if lines.size()==2: lines.append("No imported mesh or material credits recorded.")
	return "\n".join(lines)+"\n"

static func _plist(title:String)->String:
	return """<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>Game</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleName</key><string>Game</string>
<key>CFBundleDisplayName</key><string>%s</string>
<key>CFBundleIdentifier</key><string>org.grove.game.g%s</string>
<key>CFBundleInfoDictionaryVersion</key><string>6.0</string>
<key>CFBundleVersion</key><string>1</string>
<key>CFBundleShortVersionString</key><string>1.0</string>
<key>NSPrincipalClass</key><string>NSApplication</string>
<key>NSHighResolutionCapable</key><true/>
</dict></plist>
"""%[_slug(title),title.sha256_text().left(16)]

static func _cleanup(stage:String,layout:Dictionary)->void:
	# Only files this build wrote. Leave any unrelated files alone.
	for path in [layout.binary,layout.pack,layout.pack+".grove-tmp","LICENSE","THIRD_PARTY_NOTICES.txt","PLAY.txt","ASSET_CREDITS.txt","Game.app/Contents/Info.plist","Game.app/Contents/_CodeSignature/CodeResources"]:
		var file=stage.path_join(path)
		if FileAccess.file_exists(file): DirAccess.remove_absolute(file)
	for path in ["Game.app/Contents/_CodeSignature","Game.app/Contents/MacOS","Game.app/Contents/Resources","Game.app/Contents","Game.app"]:
		if DirAccess.dir_exists_absolute(stage.path_join(path)): DirAccess.remove_absolute(stage.path_join(path))
	DirAccess.remove_absolute(stage)
