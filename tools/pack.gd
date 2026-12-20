extends SceneTree
const Store = preload("res://addons/grove/workspace.gd")
const Pack = preload("res://addons/grove/pack.gd")

func _init():
	var args = OS.get_cmdline_user_args()
	if args.size() != 1 or not args[0].is_absolute_path() or FileAccess.file_exists(args[0]):
		printerr("Pass a new absolute path for the game pack after --")
		quit(1)
		return
	var workspace = Store.new()
	var err = workspace.open()
	if err.is_empty(): err = Pack.build(workspace.world,args[0])
	if err:
		printerr(err)
		quit(1)
		return
	print("Created game pack for ",workspace.world.title)
	quit()
