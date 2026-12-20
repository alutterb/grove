extends SceneTree
## godot --headless --script tests/nav_tiles_test.gd
const Architecture = preload("res://runtime/architecture.gd")
const English = preload("res://addons/grove/english.gd")
const Nav = preload("res://runtime/navigation.gd")
const Simulation = preload("res://runtime/simulation.gd")
const State = preload("res://runtime/state.gd")
const Store = preload("res://addons/grove/workspace.gd")
const Terrain = preload("res://runtime/terrain.gd")

var state = State.new()
var nav = Nav.new()
var checks = 0
var failures = 0

func _check(ok:bool,note:String):
	checks+=1
	if not ok:
		failures+=1
		push_error(note)

func _setup(w:Dictionary):
	state.reset(w)
	nav.setup(state)

func _world(features:Array,extent:float=45.0)->Dictionary:
	var w = Store.blank()
	w.zones.main.terrain={"biome":"meadow","features":features}
	w.simulation={"streaming":{"enabled":true,"extent":extent}}
	return w

func _passage(start:Vector2,target:Vector2,note:String)->Array:
	var route = nav.route("main",start,"main",target)
	var at = start
	for step in route:
		_check(nav.clear("main",at,step.pos),note+" · swept segment")
		at=step.pos
	_check(at==target,note+" · arrived")
	return route

func _english():
	var w = Store.blank()
	var text = """Enable navigation
Set clearance to 0.5 meters
Raise a hill named Ridge in Main at (0, -8) by 3 meters with radius 9
Set the walking slope of Main to 16 degrees
Add an actor named Ren at (-16, -8)
Set Ren's walking speed to 3 meters per second
Schedule Ren at 08:00 to (16, -8) for Survey"""
	var result = Store.apply(w,English.plan(text,w))
	_check(result.has("world"),result.get("error","English navigation plan"))
	if not result.has("world"): return
	w=result.world
	_setup(w)
	var a = Vector2(-16,-8)
	var b = Vector2(16,-8)
	_check(nav.stats().tiles==0,"Terrain is lazy")
	_check(not nav.clear("main",a,b),"Low grade budget closes the ridge")
	var cold = _passage(a,b,"Detour across negative tile seams")
	_check(cold.size()>1 and nav.stats().tile_hits>0,"Tiles reused on detour")
	_check(nav.route("main",a,"main",b)==cold and nav.stats().cache_hits==1,"Stable route served from cache")
	nav.setup(state)
	_check(nav.stats().tiles==0 and nav.route("main",a,"main",b)==cold,"Deterministic rebuild")
	var sim = Simulation.new()
	sim.setup(state)
	var safe = true
	for tick in 300:
		sim.tick(0.05,{"ren":true},Vector2(30,30))
		var xz = state.data.sim.actors.ren.pos
		if Terrain.normal(w.zones.main,Vector2(xz[0],xz[1])).y<cos(deg_to_rad(16))-0.00001: safe=false
	_check(safe and sim.stats().travel>32.1,"Schedule respects both mesh triangles")
	_check(state.data.sim.actors.ren.pos==[16.0,-8.0] and sim.stats().blocked==0,"Scheduled walker reaches the other side")
	result=Store.apply(w,English.plan("Set the maximum slope of Main to 35 degrees",w))
	_check(result.has("world"),result.get("error","English slope revision"))
	if not result.has("world"): return
	_setup(result.world)
	_check(_passage(a,b,"Easier grade").size()==1,"Higher limit reopens the straight path")
	w.simulation.navigation=false
	_setup(w)
	_check(nav.clear("main",a,b) and nav.stats().tiles==0,"Explicit opt-out")

func _rooms():
	for yaw in [0,38,90,-127]:
		var w = Store.blank()
		var p = {"zone":"main","kind":"building","name":"Studio","pos":[8,0],"yaw":yaw,
			"building":{"doors":["front"],"partition":"across","door_width":2.4}}
		w.props.studio=p
		w.simulation={"clearance":0.45}
		if yaw!=0:
			w.zones.main.terrain={"biome":"snow","features":[{"kind":"pad","id":"site","pos":[8,0],"radius":10,"height":2}]}
		_setup(w)
		var angle = -deg_to_rad(yaw)
		var middle = Vector2(8,0)
		var back = middle+Vector2(0,-9).rotated(angle)
		var front = middle+Vector2(0,9).rotated(angle)
		var inside = middle+Vector2(0,-2).rotated(angle)
		_check(Nav.radius(p)==Architecture.radius(p),"Streaming includes the full footprint")
		_check(not nav.clear("main",back,inside),"Back wall stops movement")
		_check(nav.clear("main",front,inside),"Front door and centered opening are passable")
		var route = _passage(back,inside,"Enter from rear via front at %d degrees"%yaw)
		_check(route.any(func(s):return (s.pos-middle).rotated(-angle).y>4.45),"Detour reaches open side")
		p.building.doors.append("back")
		_setup(w)
		_check(nav.clear("main",back,front),"Back door edit opens through route")
		w.simulation.clearance=1.3
		_setup(w)
		_check(nav.route("main",back,"main",inside).is_empty(),"Insufficient clearance seals both doors")
		p.building.door_width=3
		_setup(w)
		_check(nav.clear("main",back,front),"Doorway widened to fit")

func _visit():
	var w = Store.blank()
	var text = """Enable navigation
Disable combat, inventory, journal and progression
Set the biome of Main to meadow
Flatten a pad named Site in Main at (0, -12) to 2 meters with radius 10
Add a gallery named Atrium at (0, -12)
Add a partition across Atrium
Add an actor named Isa at (0, -30)
Set Isa's speed to 2 m/s
Schedule Isa at 08:00 to (0, -14) for Sketch"""
	var result = Store.apply(w,English.plan(text,w))
	_check(result.has("world"),result.get("error","Gallery plan"))
	if not result.has("world"): return
	_setup(result.world)
	var sim = Simulation.new()
	sim.setup(state)
	var slot = "user://nav_tiles_%s.json"%OS.get_process_id()
	for i in 4: sim.tick(1.0,{},Vector2(0,7))
	var pos = state.data.sim.actors.isa.pos
	_check(pos[1]>-30 and pos[1]<-16 and sim.stats().far_updates>0,"Actor advances before the room is mounted")
	_check(state.save_game(slot)=="","Save while approaching the rear wall")
	state.reset(result.world)
	var error = state.load_game(slot)
	var loaded = state.data.sim.actors.isa.pos
	_check(error=="" and Vector2(loaded[0],loaded[1])==Vector2(pos[0],pos[1]),"Resume at the same navigation point "+error)
	for suffix in ["",".bak",".tmp"]:
		if FileAccess.file_exists(slot+suffix): DirAccess.remove_absolute(slot+suffix)
	sim.setup(state)
	var through_front = false
	var through_partition = false
	var safe = true
	for tick in 400:
		sim.tick(0.05,{"isa":true},Vector2(0,7))
		pos=state.data.sim.actors.isa.pos
		if absf(pos[0])<0.75 and absf(pos[1]+8)<0.1: through_front=true
		if absf(pos[0])<0.75 and absf(pos[1]+12)<0.1: through_partition=true
		if not nav.clear("main",Vector2(pos[0],pos[1]),Vector2(pos[0],pos[1])): safe=false
	_check(through_front and through_partition and safe,"Actor enters the gallery through both openings")
	_check(pos==[0.0,-14.0] and sim.stats().blocked==0,"Finish the indoor task after reload")
	var doors = Store.apply(result.world,English.plan("Give Atrium front and back doors",result.world))
	_check(doors.has("world"),doors.get("error","Gallery door edit"))
	if not doors.has("world"): return
	_setup(doors.world)
	_check(nav.clear("main",Vector2(0,-30),Vector2(0,-14)),"Revised rear door gives a straight approach")

func _portals():
	var w = _world([{"kind":"hill","id":"mound","pos":[4,3],"radius":9,"height":1}])
	w.zones.remote={"name":"Remote","style":"empty","terrain":{"biome":"heath","features":[
		{"kind":"basin","id":"hollow","pos":[0,0],"radius":8,"height":10}]}}
	w.props.gate={"name":"Gate","kind":"portal","zone":"main","pos":[0,0],"to":"remote",
		"arrival":[-4,0],"requires":{"flags":{"open":true}}}
	_setup(w)
	state.data.flags.open=true
	_check(not nav.open("gate"),"Portal refuses a steep arrival")
	w.props.gate.arrival=[-12,0]
	_setup(w)
	var a = Vector2(0,2)
	var b = Vector2(12,0)
	_check(not nav.clear("main",a,-a),"Closed gate blocks a terrain tile")
	state.data.flags.open=true
	_check(nav.clear("main",a,-a),"The same cached tile admits passage after unlock")
	var path = nav.route("main",a,"remote",b)
	_check(path.size()>2 and path.front().portal=="gate" and path.back().pos==b,"Detour continues after a zone transfer")
	state.data.flags.open=false
	_check(nav.route("main",a,"remote",b).is_empty(),"Relocking supersedes cached routes")

func _sweep():
	# Independent reference: sample normals strictly inside both rendered
	# triangles. Compare each sweep against ALL unsafe, unmerged quads.
	var rng = RandomNumberGenerator.new()
	rng.seed=650743
	for extent in [45,210,350]:
		var w = _world([
			{"kind":"hill","id":"bank","pos":[-8,8],"radius":12,"height":13},
			{"kind":"basin","id":"hollow","pos":[4,12],"radius":7,"height":6},
			{"kind":"pad","id":"site","pos":[-4,0],"radius":5,"height":-2},
			{"kind":"paint","id":"patch","pos":[0,0],"radius":11,"biome":"snow"}
		],extent)
		w.zones.main.terrain.slope=35
		w.simulation.clearance=0.65
		_setup(w)
		var zone = w.zones.main
		var pitch = Terrain.spacing(zone,extent)
		var colliders:Array[AABB] = []
		for x in range(-24,24):
			for z in range(-24,24):
				var origin = Vector2(x,z)*pitch
				for uv in [Vector2(0.75,0.25),Vector2(0.25,0.75)]:
					if Terrain.normal(zone,origin+uv*pitch,extent).y<cos(deg_to_rad(35)):
						colliders.append(AABB(Vector3(origin.x-0.65,-1,origin.y-0.65),Vector3(pitch+1.3,2,pitch+1.3)))
						break
		_check(not colliders.is_empty(),"Reference obstacle field at pitch %s"%pitch)
		for i in 250:
			var a = Vector2(rng.randf_range(-30,30),rng.randf_range(-30,30))
			var b = Vector2(rng.randf_range(-30,30),rng.randf_range(-30,30))
			match i%6:
				0: b=a
				1: b.y=a.y
				2: b.x=a.x
				3:
					a=a.snapped(Vector2(8,8))
					b=-a
			var from = Vector3(a.x,0,a.y)
			var to = Vector3(b.x,0,b.y)
			var clear = true
			for box in colliders:
				if box.has_point(from) or box.intersects_segment(from,to)!=null:
					clear=false
					break
			_check(nav.clear("main",a,b)==clear,"Sweep at pitch %s, %s to %s"%[pitch,a,b])

func _cache():
	var w = _world([{"kind":"hill","id":"ridge","pos":[0,0],"radius":32,"height":58},
		{"kind":"hill","id":"plateau","pos":[0,0],"radius":1600,"height":1}],1024)
	w.zones.remote={"name":"Remote","style":"empty","terrain":{"biome":"heath","features":[
		{"kind":"hill","id":"meadow","pos":[0,0],"radius":32,"height":1}]}}
	_setup(w)
	var a = Vector2(-48,0)
	var b = Vector2(48,0)
	_check(not nav.clear("main",a,b) and nav.clear("remote",a,b),"Same cell index is isolated per zone")
	_check(not nav.clear("main",Vector2(16,0),Vector2(16,0)),"Reject a destination on an unsafe face")
	for row in [-900,-750,-600,-450]:
		_check(nav.clear("main",Vector2(-1024,row),Vector2(1024,row)),"Long sweep in an unloaded area")
	var stats = nav.stats()
	_check(stats.tiles==Nav.TILE_LIMIT and stats.tile_evictions>0,"Tile cache remains bounded")
	_check(not nav.clear("main",a,b) and nav.stats().tile_builds>stats.tile_builds,"Rebuilt obstacle after eviction")
	w.zones.main.terrain.features=[{"kind":"paint","id":"color","pos":[0,0],"radius":32,"biome":"snow"}]
	_setup(w)
	_check(nav.clear("main",a,b) and nav.stats().tile_builds==0,"Paint alone adds no navigation work")

func _wide():
	for extent in [45,128,210,350,1024]:
		var radius = minf(extent*0.6,48)
		for kind in ["hill","basin","pad"]:
			var w = _world([{"kind":kind,"id":"ridge","pos":[0,0],"radius":radius,"height":55}],extent)
			_setup(w)
			var a = Vector2(extent-1,0)
			var b = -a
			var note = "Large detour around %s in %s"%[kind,extent]
			var path = _passage(a,b,note)
			_check(path.size()>1 and nav.stats().limited==0,note)

func _initialize():
	_english()
	_rooms()
	_visit()
	_portals()
	_sweep()
	_cache()
	_wide()
	print("Navigation tiles: %d checks, %d failed"%[checks,failures])
	quit(1 if failures else 0)
