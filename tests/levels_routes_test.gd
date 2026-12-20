extends SceneTree
const Store=preload("res://addons/grove/workspace.gd")
const English=preload("res://addons/grove/english.gd")
const Checks=preload("res://addons/grove/game_checks.gd")
const Landings=preload("res://runtime/landings.gd")
const Graph=preload("res://addons/grove/graph.gd")
var checks=0
var failures=0
var observations={}

func check(ok:bool,why:String)->bool:
	checks+=1
	if not ok:
		failures+=1
		printerr("FAILED: ",why)
	return ok

func _init():call_deferred("_run")

func design(s:String,base=Store.blank())->Dictionary:
	var plan=English.plan(s,base,{})
	if not check(not plan.has("error"),plan.get("error","proposal")):return {}
	var made=Store.apply(base,plan)
	if not check(made.has("world"),made.get("error","commit")):return {}
	return made.world

func trial(w:Dictionary,text:String,id:String,expected=true)->Dictionary:
	var before=Store.encode(w)
	var result=await Checks.run(root,w,text)
	check(Store.encode(w)==before,"The walk changed the design")
	var row=result.results.back() if result.results else {}
	check(result.passed==expected and row.has("signature"),id+" · "+result.get("error",row.get("reason","no evidence")))
	print(id," · ",row.get("detail",""),row.get("reason",""))
	observations[id]=result
	return row

func _run():
	for name in ["tides","kiln"]:
		var path="res://examples/levels/"+name
		var w=design(FileAccess.get_file_as_string(path+".txt"))
		if not w:continue
		var suite=FileAccess.get_file_as_string(path+".checks.txt")
		var row=await trial(w,suite,name)
		if name=="tides":
			if row.get("legs")==8:
				var a=row.events[0].end
				var b=row.events[6].end
				check(Vector2(a.x-b.x,a.z-b.z).length()<0.4 and absf(b.y-a.y-4)<0.1,"Same crossing, different floors")
			else:check(false,"Tides must finish eight legs")
			var closed=design("Remove the right door from Observatory.",w)
			if closed:
				var blocked=await trial(closed,suite,"closed",false)
				check(blocked.get("legs")==7 and "Stopped short" in blocked.reason,"Door edit blocked the final leg")
			var wrong=await trial(w,"Walk to Crossing within 10 seconds.","wrong_floor",false)
			check(wrong.get("legs")==0 and "wrong floor" in wrong.reason,"Do not count walking beneath the bridge")
			w.spawn_elevation=12
			check(not Landings.warnings(w).is_empty(),"No support")
			w.spawn=[-13,0]
			w.spawn_elevation=3.1
			check("headroom" in str(Landings.warnings(w)),"Overhead slab")
			w.spawn=[-8,1.9]
			w.spawn_elevation=4
			check("wall" in str(Landings.warnings(w)),"Wall overlap")
			w.spawn_elevation=8
			check(Landings.warnings(w).is_empty(),"Roof supported")
			w.spawn_elevation=-3
			check("below" in str(Landings.warnings(w)),"Underground spawn")
			w.spawn_elevation=INF
			check(not Graph.errors(w).is_empty(),"Non-finite spawn")
			w.erase("spawn_elevation")
			w.props.crossing.pos=[44,0]
			check(not Graph.errors(w).is_empty(),"Rotated bounds")
		else:
			w.props.forge.arrival_elevation=50
			check("Forge" in str(Landings.warnings(w)),"Portal arrival needs a surface")
	var source="Build a 12-story gallery building named Ray at (0, 0).\nStart in Main at (0, 2)."
	var ray=design(source)
	if ray:
		var stops=[]
		for n in range(1,13):
			stops.append("Ray landing %d"%n)
			if n<12:stops.append("Ray corner %d"%n)
		stops.append("Ray 12")
		var suite="Check the landings.\nWalk to "+" then ".join(stops)+" within 120 seconds."
		var climb=await trial(ray,suite,"climb")
		observations.tower={"source":source,"suite":suite}
		check(climb.get("legs")==24 and absf(climb.events.back().end.y-44)<0.1,"Twelfth story on foot")
		check(Checks.parse(suite.replace("Ray 12 within","Ray 12 then Ray 12 within")).has("error"),"Too many legs")
	for line in ["Walk to (2, 3) within 5 seconds.","Walk to Step within 121 seconds.","Walk to Step within 0 seconds."]:
		check(Checks.parse(line).has("error"),line)
	var args=OS.get_cmdline_user_args()
	if args.size()==1 and not FileAccess.file_exists(args[0]):
		var report=FileAccess.open(args[0],FileAccess.WRITE)
		report.store_string(JSON.stringify(observations,"\t"))
		report.close()
	print("Levels route tests · %d checks, %d failures"%[checks,failures])
	quit(int(failures>0))
