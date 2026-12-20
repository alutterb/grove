extends SceneTree
const Store=preload("res://addons/grove/workspace.gd")
const Kit=preload("res://addons/grove/component_export.gd")

func _init():
	export_all.call_deferred()

func export_all():
	var args=OS.get_cmdline_user_args()
	if args.size()<1 or args.size()>2:
		return finish({"error":"Supply the path of a new .zip, optionally followed by a Grove world file."})
	var db=Store.new(args[1] if args.size()==2 else Store.WORLD)
	var problem=db.open()
	if problem:return finish({"error":problem})
	finish(Kit.archive(db.world,args[0]))

func finish(row):
	print(JSON.stringify(row))
	quit(int(row.has("error")))
