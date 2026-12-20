extends SceneTree
const Brief = preload("res://addons/grove/brief.gd")
const Store = preload("res://addons/grove/workspace.gd")
const Pack = preload("res://addons/grove/pack.gd")
func _init():
	var args = OS.get_cmdline_user_args()
	if args.size()!=1:
		printerr("Pass an output directory after --")
		quit(1)
		return
	var folder = ProjectSettings.globalize_path(args[0])
	if DirAccess.make_dir_recursive_absolute(folder)!=OK:
		printerr("Cannot create output directory")
		quit(1)
		return
	for name in ["sky_post","ridge_house","prism_garden","signal_atlas","sun_archive","relay_arena","tidewatch","crosswinds","glass_choir","salt_line","last_relay","first_light","glaze_study","night_signal"]:
		var world = {}
		if name=="last_relay":
			world = Store.parse(FileAccess.get_file_as_string("res://examples/last_relay.json"))
		else:
			var res=Brief.compile(FileAccess.get_file_as_string("res://examples/"+name+".brief.txt"),Store.blank())
			if "error" in res: printerr(res.error);quit(1);return
			world = res.world
		var out = folder.path_join(world.title.replace(" ","-")+".pck")
		var reason = Pack.build(world,out)
		if reason: printerr(reason); quit(1);return
		print("Packed ",world.title)
	quit()
