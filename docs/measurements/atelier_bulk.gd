extends SceneTree
const Exporter=preload("res://addons/grove/asset_export.gd")
const English=preload("res://addons/grove/english.gd")
const Store=preload("res://addons/grove/workspace.gd")
func _initialize():call_deferred("_run")
func _run():
	var args=OS.get_cmdline_user_args()
	if args.size()!=1:
		printerr("Use -- followed by a new ZIP path for the trial archive.")
		quit(2)
		return
	var w=Store.blank()
	var commands=[]
	var kinds=["plants","radios","cabinets","plants"]
	for i in 4:
		var cmd="Create 64 %s named Study%d in 8 columns at (%d, %d) spaced 2 meters apart with seed %d and lagoon palette."%[kinds[i],i,-24+25*(i%2),-24+25*floori(i/2.0),i*64]
		commands.append(cmd)
		var r=Store.apply(w,English.plan(cmd,w))
		if r.has("error"):
			printerr(r.error)
			quit(1)
			return
		w=r.world
	commands.append("Export all assets as GLB with all detail levels.")
	var result=Exporter.write(w,Exporter.parse(commands[-1],w),args[0])
	result.commands=commands
	result.passed=not result.has("error") and result.get("instances")==256
	print("ATELIER_BULK ",JSON.stringify(result))
	quit(int(not result.passed))
