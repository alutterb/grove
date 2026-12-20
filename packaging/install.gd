extends SceneTree
## Runs once in a headless copy of the bundled editor, then launches the
## self-contained user installation. Never import or change the template.
const EXECUTABLE=493 # Unix mode 0755
const TITLE="Grove Studio CP10"
const MARKER=".grove-studio-cp10"
const LINUX="Engine/Godot_v4.8-stable_linux.x86_64"
const MAC="Engine/Godot.app/Contents/MacOS/Godot"
const WINDOWS="Engine/Godot_v4.8-stable_win64.exe"
var system=OS.get_name()
var source:String
var directory:String
var engine:String
var project:String
var stage:String
var manifest:Dictionary

func _init():
	source=ProjectSettings.globalize_path("res://project.godot").get_base_dir().get_base_dir()
	directory=OS.get_data_dir().path_join("Grove Studio/CP10")
	engine={ "Linux":LINUX, "macOS":MAC, "Windows":WINDOWS }.get(system,"")
	project=directory.path_join("Project")
	var err=prepare()
	if err:
		printerr("Grove Studio could not start.\n",err)
		if stage:printerr("Incomplete copy at ",stage)
		quit(1)
		return
	print("Grove project  ",project)
	shortcuts()
	if OS.get_cmdline_user_args().has("--install-only"):
		quit()
		return
	var pid=OS.create_process(directory.path_join(engine),PackedStringArray(["--path",project,"res://studio.tscn"]))
	if pid<=0:
		printerr("Could not start the editor. See the installation guide.")
		quit(1)
		return
	print("Grove Studio started  ",pid)
	quit()

func occupied(path:String)->bool:
	var parent=DirAccess.open(path.get_base_dir())
	return FileAccess.file_exists(path) or DirAccess.dir_exists_absolute(path) or (parent and parent.is_link(path.get_file()))

func prepare()->String:
	if not engine or not directory.is_absolute_path() or "\n" in directory or "\r" in directory:
		return "Use a supported desktop system and a valid user data directory."
	var info=JSON.parse_string(FileAccess.get_file_as_string(source.path_join("manifest.json")))
	if not info is Dictionary or info.get("platform")!=system or info.get("editor")!=engine or not info.get("files") is Dictionary:
		return "Extract the complete Grove Studio archive for your operating system."
	manifest=info
	if occupied(directory):
		var marker=directory.path_join(MARKER)
		if not FileAccess.file_exists(marker) or FileAccess.get_file_as_string(marker)!=TITLE:
			return "Existing folder left untouched. Move it to a safe location before installing.\n"+directory
		for path in ["Project/project.godot","Project/studio.tscn",engine]:
			if not FileAccess.file_exists(directory.path_join(path)):
				return "Existing installation is incomplete. Back it up before reinstalling.\n"+directory
		print("Existing project preserved.")
	else:
		var issue=install()
		if issue:return issue
	if FileAccess.get_sha256(directory.path_join(engine))!=manifest.files.get(engine):
		return "Installed editor differs from the bundled version. Back up your project and reinstall."
	return ""

func install()->String:
	var parent=directory.get_base_dir()
	if DirAccess.make_dir_recursive_absolute(parent)!=OK:
		return "Cannot create "+parent
	stage=parent.path_join(".install-"+Crypto.new().generate_random_bytes(10).hex_encode())
	if DirAccess.make_dir_absolute(stage)!=OK:
		return "Cannot create a temporary folder in "+parent
	print("Preparing your personal copy of Grove Studio…")
	if system=="macOS":
		# Keep the official signed bundle intact, including its metadata.
		var app="Engine/Godot.app"
		if DirAccess.make_dir_absolute(stage.path_join("Engine"))!=OK or OS.execute("/usr/bin/ditto",[source.path_join(app),stage.path_join(app)])!=0:
			return "Could not copy Godot.app."
	for name in manifest.files:
		if not name is String or name.is_absolute_path() or ":" in name or "\\" in name or ".." in name.split("/") or name.simplify_path()!=name:
			return "Invalid path in manifest."
		var dest=stage.path_join(name)
		if not (system=="macOS" and name.begins_with("Engine/Godot.app/")):
			if DirAccess.make_dir_recursive_absolute(dest.get_base_dir())!=OK or DirAccess.copy_absolute(source.path_join(name),dest)!=OK:
				return "Could not copy "+name+". Check the available disk space."
		if FileAccess.get_sha256(dest)!=manifest.files[name]:
			return "File checksum failed. Extract a fresh copy of the archive.\n"+name
		if system!="Windows" and (name==LINUX or name.begins_with("Templates/")):
			if FileAccess.set_unix_permissions(dest,EXECUTABLE)!=OK:return "Cannot set executable permissions for "+name
	var marker=FileAccess.open(stage.path_join(MARKER),FileAccess.WRITE)
	if not marker:return "Cannot finish installation."
	marker.store_string(TITLE)
	marker.close()
	if occupied(directory) or DirAccess.rename_absolute(stage,directory)!=OK:
		return "Installation destination is in use. No existing project was replaced."
	stage=""
	return ""

func write_link(path:String,content:String):
	if occupied(path):return
	var temp=path+"."+Crypto.new().generate_random_bytes(8).hex_encode()
	var file=FileAccess.open(temp,FileAccess.WRITE)
	if not file:
		printerr("Shortcut unavailable. You can still use the original launcher.")
		return
	file.store_string(content)
	file.close()
	if system!="Windows":FileAccess.set_unix_permissions(temp,EXECUTABLE)
	if occupied(path) or DirAccess.rename_absolute(temp,path)!=OK:
		DirAccess.remove_absolute(temp)

func shell_word(value:String)->String:
	return "'"+value.replace("'","'\\''")+"'"

func desktop_arg(value:String)->String:
	# Escape once for Exec field codes and quoting, then for desktop file syntax.
	var arg=value.replace("%","%%").replace("\\","\\\\").replace("\"","\\\"").replace("$","\\$").replace("`","\\`")
	return "\""+arg.replace("\\","\\\\")+"\""

func shortcuts():
	var desktop=OS.get_system_dir(OS.SYSTEM_DIR_DESKTOP)
	if system=="Linux" and (not desktop.is_absolute_path() or desktop==OS.get_environment("HOME")):
		desktop=OS.get_environment("HOME").path_join("Desktop")
	var available=desktop.is_absolute_path() and DirAccess.dir_exists_absolute(desktop)
	var exe=directory.path_join(engine)
	if system=="Linux":
		var filename=TITLE+".desktop"
		var link="[Desktop Entry]\nType=Application\nVersion=1.0\nName="+TITLE+"\nComment=Open your Grove game project\n"
		link+="Exec="+desktop_arg(exe)+" --path "+desktop_arg(project)+" res://studio.tscn\n"
		link+="Icon="+directory.path_join("grove.png").replace("\\","\\\\")+"\nTerminal=false\nCategories=Development;IDE;\n"
		var apps=OS.get_data_dir().path_join("applications")
		if DirAccess.make_dir_recursive_absolute(apps)==OK:write_link(apps.path_join("grove-studio-cp10.desktop"),link)
		if available:write_link(desktop.path_join(filename),link)
	elif system=="macOS":
		var link="#!/bin/sh\nexec "+shell_word(exe)+" --path "+shell_word(project)+" res://studio.tscn\n"
		write_link(directory.path_join(TITLE+".command"),link)
		if available:write_link(desktop.path_join(TITLE+".command"),link)
	elif system=="Windows" and available:
		var target=desktop.path_join(TITLE+".lnk")
		if occupied(target):return
		# Pass filenames as environment values, never as PowerShell source.
		var pwsh=OS.get_environment("SystemRoot").path_join("System32/WindowsPowerShell/v1.0/powershell.exe")
		OS.set_environment("GROVE_EDITOR_PATH",exe.replace("/","\\"))
		OS.set_environment("GROVE_PROJECT_PATH",project.replace("/","\\"))
		OS.set_environment("GROVE_LINK_PATH",target.replace("/","\\"))
		var script="""$ErrorActionPreference='Stop'
if (-not (Test-Path -LiteralPath $env:GROVE_LINK_PATH)) {
  $shortcut=(New-Object -ComObject WScript.Shell).CreateShortcut($env:GROVE_LINK_PATH)
  $shortcut.TargetPath=$env:GROVE_EDITOR_PATH
  $shortcut.WorkingDirectory=$env:GROVE_PROJECT_PATH
  $shortcut.Arguments='--path '+[char]34+$env:GROVE_PROJECT_PATH+[char]34+' res://studio.tscn'
  $shortcut.Save()
}"""
		if OS.execute(pwsh,["-NoLogo","-NonInteractive","-NoProfile","-Command",script])!=0:
			printerr("Desktop shortcut unavailable. You can still use the original launcher.")
		for key in ["GROVE_EDITOR_PATH","GROVE_PROJECT_PATH","GROVE_LINK_PATH"]:OS.unset_environment(key)
