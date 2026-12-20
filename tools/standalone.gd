extends SceneTree
## godot --headless --script tools/standalone.gd -- /absolute/output [/absolute/world.json]
const Store=preload("res://addons/grove/workspace.gd")
const Standalone=preload("res://addons/grove/standalone.gd")

func _init():
	var args=OS.get_cmdline_user_args()
	if args.size() not in [1,2] or not args[0].is_absolute_path() or (args.size()==2 and not args[1].is_absolute_path()):
		printerr("Supply an absolute parent folder and optionally a saved Grove JSON file after --.")
		quit(1)
		return
	var world=Store.read_world(args[1] if args.size()==2 else Store.WORLD)
	var result=world if world.has("error") else Standalone.build(world.world,args[0])
	if result.has("error"):
		printerr(result.error)
		quit(1)
		return
	print(JSON.stringify(result))
	quit()
