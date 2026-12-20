extends SceneTree
## Export only the requested generated designs. Never execute English as a path.
const Store=preload("res://addons/grove/workspace.gd")
const Exporter=preload("res://addons/grove/asset_export.gd")
const HELP='Use -- "/path/to/game.json" "/new/archive.zip" "Export all assets as GLB with all detail levels."'

func _initialize():call_deferred("_run")

func stop_with(issue:String):
	printerr(issue)
	quit(1)

func _run():
	var args=OS.get_cmdline_user_args()
	if args.size()!=3:return stop_with(HELP)
	var db=Store.new(args[0])
	var error=db.open()
	if error:return stop_with(error)
	var q=Exporter.parse(args[2],db.world)
	if not q:return stop_with(HELP)
	if q.has("error"):return stop_with(q.error)
	var result=Exporter.write(db.world,q,args[1])
	if result.has("error"):return stop_with(result.error)
	print("ASSET_EXPORT ",JSON.stringify(result))
	quit()
