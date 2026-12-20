extends "res://tools/plan_walk.gd"
## Reproduce every configuration offered by the tracker with the same player
## controller and keyboard walker as the editor. Use a disposable HOME.
const Natural=preload("res://addons/grove/english.gd")
const Checks=preload("res://addons/grove/game_checks.gd")

func _run():
	var args=OS.get_cmdline_user_args()
	if args.size()!=1 or FileAccess.file_exists(args[0]) or Engine.physics_ticks_per_second!=60:
		printerr("Supply a new JSON report path and run with --fixed-fps 60.")
		quit(2)
		return
	var report={"engine":Engine.get_version_info().string,"results":{},"passed":false}
	folder="user://towers-"+Crypto.new().generate_random_bytes(12).hex_encode()
	if DirAccess.make_dir_recursive_absolute(folder)!=OK:
		quit(2)
		return
	for n in range(1,13):
		for style in ["studio","lodge","gallery","workshop"]:
			var source="Build a %d-story %s building named Ray at (0, 0).\nStart in Main at (0, 2)."%[n,style]
			var base=Store.blank()
			var built=Store.apply(base,Natural.plan(source,base,{}))
			if not built.has("world"):
				printerr(built)
				quit(2)
				return
			var w=built.world
			var names=[]
			for j in range(1,n+1):
				names.append("Ray landing %d"%j)
				if j<n:names.append("Ray corner %d"%j)
			names.append("Ray %d"%n)
			var suite="Check the landings.\nWalk to "+" then ".join(names)+" within 120 seconds."
			var spec=Checks.parse(suite)
			var stops=Checks.LevelWalk.resolve(w,spec.checks[1].stops)
			trace=[]
			events=[]
			ticks=0
			meters=0.0
			turns=0
			legs=0
			failure=""
			var trip=await _walk_levels(w,stops.steps,120)
			var key=style+"-"+str(n)
			if not trip.get("passed") or trip.legs!=n*2 or absf(trip.events[-1].end.y-(n-1)*4)>0.1 or Checks.Landings.warnings(w):
				printerr("FAILED ",key," · ",trip.get("reason",trip.get("error","landing or height")))
				quit(1)
				return
			var row={"source":source,"suite":suite,"height":trip.events[-1].end.y,"props":w.props.size(),"route":[]}
			for k in ["world_hash","meters","ticks","legs","passed","signature"]:row[k]=trip[k]
			for event in trip.events:
				row.route.append([event.action.name,event.end.tick,event.end.x,event.end.y,event.end.z])
			report.results[key]=row
			print(key," · ",row.ticks," ticks, ",row.meters," m")
	report.passed=true
	var f=FileAccess.open(args[0],FileAccess.WRITE)
	f.store_string(JSON.stringify(report,"\t"))
	f.close()
	quit(0)
