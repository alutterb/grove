extends SceneTree
const Audit=preload("res://addons/grove/audit.gd")
const Walkthrough=preload("res://tools/walkthrough.gd")

func _init():
	var args=OS.get_cmdline_user_args()
	var file="res://world/game.json"
	var request="Audit campaign"
	while not args.is_empty():
		var flag=args[0]
		if args.size()<2 or flag not in ["--input","--text"]:
			_fail("Use --input path.json --text 'Audit campaign'.")
			return
		if flag=="--input":file=args[1]
		else:request=args[1]
		args=args.slice(2)
	var design=Walkthrough.load_design(file)
	if design.has("error"):
		_fail(design.error)
		return
	var report=Audit.run(design.world,request)
	print(JSON.stringify(report))
	quit(1 if report.has("error") else 0)

func _fail(message:String):
	print(JSON.stringify({"error":message}))
	quit(1)
