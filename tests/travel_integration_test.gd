extends SceneTree
## English → world commit → private streaming game → physical actor & save.
const Store=preload("res://addons/grove/workspace.gd")
const Graph=preload("res://addons/grove/graph.gd")
const English=preload("res://addons/grove/english.gd")
const State=preload("res://runtime/state.gd")
const Game=preload("res://runtime/game.gd")
const Navigation=preload("res://runtime/navigation.gd")
const Landings=preload("res://runtime/landings.gd")
const SOURCE="""Enable streaming.
Set cell size to 8 meters.
Set active radius to 1 cell.
Set prefetch radius to 2 cells.
Enable world partitioning.
Set partition size to 8 meters.
Cache 3 world pages.
Start in Main at (7, 8).
Build a 4 by 8 staircase named Steps in Main at (4, 12) from elevation 0 to 4 facing north.
Build a 4 by 8 footbridge named Span at (4, 4) at elevation 4.
Build an 8 by 8 room named Gallery at (4, -4) at elevation 4.
Build a 4 by 8 ramp named Return at (4, -12) from elevation 0 to 4 facing south.
Add an actor named Jo at (4, 18).
Set Jo's speed to 4 meters per second.
Have Jo patrol Span then Gallery then (4, -22) at elevation 0 then Gallery then Span then (4, 18) at elevation 0.
Add an actor named Pia at (4, -4).
Place Pia on Gallery at (6, -4).
Set Pia's witness radius to 2 meters.
Add a console named Bell in Main at (6, -3).
When Pia sees me use Bell remember alarm and add 4 trust
When Pia remembers alarm set warned true"""
var count=0
var failures=[]
var prefix="user://vertical-%s-%s"%[OS.get_process_id(),Time.get_ticks_usec()]

func _initialize():_run.call_deferred()

func check(ok:bool,why:String)->bool:
	count+=1
	if not ok and failures.size()<12:
		failures.append(why)
		printerr("FAILED: ",why)
	return ok

func _schema(w:Dictionary):
	check(Landings.warnings(w).is_empty(),"Starts are supported")
	var b=w.duplicate(true)
	b.actors.pia.elevation=5.5
	check("Pia start" in str(Landings.warnings(b)),"Warn on unsupported spawn by name")
	for value in [false,[],null,INF,NAN,-135,269,"4"]:
		b.actors.pia.elevation=value
		check(not Graph.errors(b).is_empty(),"Reject bad actor Y")
		var broken=w.duplicate(true)
		broken.actors.jo.patrol[0]=[4,4,value]
		check(not Graph.errors(broken).is_empty(),"Reject bad goal Y")
	var off=w.duplicate(true)
	off.erase("simulation")
	check(not Graph.errors(off).is_empty(),"Keep simulation for elevation-aware motion")
	for same in [false,true]:
		var copy=w.duplicate(true)
		if same:copy.props.bell.elevation=4
		var state=State.new()
		state.reset(copy)
		check(state.interact("bell")=="","Event dispatch")
		check(state.data.flags.get("warned",false)==same,"Witness radius includes height")
	var s=State.new()
	s.reset(w)
	var nav=Navigation.new()
	nav.setup(s)
	check(nav.route3("main",Vector2.ZERO,0,"main",Vector2.ZERO,INF).is_empty(),"Reject nonfinite queries")
	check(nav.route3("absent",Vector2.ZERO,0,"main",Vector2.ZERO,0).is_empty(),"Reject missing zone")
	var open=nav.route3("main",Vector2(4,18),0,"main",Vector2(4,-4),4)
	check(not open.is_empty(),"Connect ground to gallery")
	var edited=Store.apply(w,English.plan("Remove the front door from Gallery.\nRemove the back door from Gallery.",w,{}))
	if check(edited.has("world"),edited.get("error","close doors")):
		s.reset(edited.world)
		nav.setup(s)
		check(nav.route3("main",Vector2(4,18),0,"main",Vector2(4,-4),4).is_empty(),"Old route invalidated by closed doors")
		s.reset(w)
		nav.setup(s)
		check(nav.route3("main",Vector2(4,18),0,"main",Vector2(4,-4),4)==open,"Undo restores route")

func _play(w:Dictionary):
	var path=prefix+".json"
	var error=Store.export_world(w,path)
	if not check(not error,error):return
	var game=Game.new()
	game._world_path=path
	game.save_prefix=prefix+"-save"
	root.add_child(game)
	var saved=false
	var saw_top=false
	var left=false
	var far=false
	var back=false
	var compass=false
	var observations=0
	var peak=0.0
	var last_y=0.0
	var deadline=2350
	if check(game._active and game.stream!=null,"Start streamed game"):
		for tick in deadline:
			await physics_frame
			var jo=game.state.data.sim.actors.jo
			if not check(jo.has("elevation"),"Live actor height"):break
			var y=jo.elevation
			var z=jo.pos[1]
			if game.actors.has("jo"):
				var body=game.actors.jo.position
				peak=maxf(peak,absf(body.y-y))
				observations+=1
				if absf(body.y-y)>0.01:break
				if left and far and y>3.9:back=true
				if back and z>16.75:break
			elif saw_top and z< -9:
				left=true
				if not compass and y>0.2:
					game._waypoint={"table":"actors","id":"jo"}
					game._target()
					var actual=game.player.position.distance_to(Vector3(jo.pos[0],y,z))
					compass=check(absf(game.hud.waypoint.get("distance",-1)-actual)<0.001,"Offscreen HUD uses live actor elevation")
					game._waypoint={}
			if z< -21.8 and y<0.02:far=true
			if y>3.98 and z<7:saw_top=true
			if not saved and y>1 and y<2.5 and game.actors.has("jo"):
				if not check(game.quicksave(prefix+".slot")=="","Save mid-ascent"):break
				for i in 12:await physics_frame
				check(game.state.data.sim.actors.jo.elevation>y,"Actor advances after saving")
				if not check(game.quickload(prefix+".slot")=="","Restore mid-ascent"):break
				check(absf(game.state.data.sim.actors.jo.elevation-y)<0.001,"Exact persisted height")
				saved=true
			last_y=y
		check(saved and saw_top and left and far and back,"Walk both ways, unload, remount · "+str([saved,saw_top,left,far,back,last_y]))
		check(game.state.data.sim.actors.jo.pos[1]>16.75,"Return down the stairs")
		check(compass,"Saw elevated destination outside mounted cells")
		check(observations>100 and peak<0.01,"Rendered Y follows simulation")
		check(game.partition_stats().peak<=3 and not game.partition_error,"Three-page cache")
		print("Observed ",observations," mounted ticks · maximum height disagreement ",peak," m")
	game.free()
	for suffix in [".slot",".slot.bak",".json",".json.bak"]:
		if FileAccess.file_exists(prefix+suffix):DirAccess.remove_absolute(prefix+suffix)
	var parts=Store.Parts.directory(path)
	if DirAccess.dir_exists_absolute(parts):
		for name in DirAccess.get_files_at(parts):DirAccess.remove_absolute(parts.path_join(name))
		DirAccess.remove_absolute(parts)

func _run():
	var base=Store.blank()
	var result=Store.apply(base,English.plan(SOURCE,base,{}))
	if check(result.has("world"),result.get("error","Build world")):
		_schema(result.world)
		if not failures:await _play(result.world)
	print("Travel integration · %d checks, %d failures"%[count,failures.size()])
	quit(int(not failures.is_empty()))
