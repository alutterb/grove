extends SceneTree
## Independent geometric checks sample the route, including intermediate
## positions on each segment. Exact endpoints matter when floors overlap.
const Nav=preload("res://runtime/navigation.gd")
const State=preload("res://runtime/state.gd")
const Store=preload("res://addons/grove/workspace.gd")
const English=preload("res://addons/grove/english.gd")
const Levels=preload("res://runtime/levels.gd")
const Terrain=preload("res://runtime/terrain.gd")
const Settings=preload("res://runtime/settings.gd")
var checks=0
var failures=0
var samples=0
var nav=Nav.new()
var state=State.new()

func check(ok:bool,label:String)->bool:
	checks+=1
	if not ok:
		failures+=1
		push_error(label)
	return ok

func setup(w:Dictionary):
	state.reset(w)
	nav.setup(state)
	check(nav.floors==null,"Ground-only projects allocate no extra graph")

func build(text:String)->bool:
	var base=Store.blank()
	var plan=English.plan(text,base,{})
	if not check(not plan.has("error"),plan.get("error","parse")):return false
	var w=Store.apply(base,plan)
	if not check(w.has("world"),w.get("error","apply")):return false
	setup(w.world)
	return true

func supported(zone:String,q:Vector2,y:float)->bool:
	samples+=1
	var w=state.world
	if absf(Terrain.height(w.zones[zone],q,Settings.extent(w))-y)<0.001:return true
	for p in w.props.values():
		if p.zone!=zone or p.kind!="level":continue
		var h=Levels.height_at(p,q)
		if absf(h-y)<0.001:return true
		if p.level.shape in Levels.ENCLOSED and p.level.get("roof",true) and absf(h+p.level.rise-y)<0.001:return true
	return false

func trip(a:Vector2,ay:float,b:Vector2,by:float,label:String,zone:String="main",to:String="main")->Array:
	var steps=nav.route3(zone,a,ay,to,b,by)
	if not check(not steps.is_empty(),label+" · available"):return []
	for leg in steps:
		check(zone==leg.zone,label+" · walk stays in zone")
		check(nav.floors.clearance.clear(zone,a,ay,leg.pos,leg.elevation),label+" · unobstructed")
		var n=maxi(1,ceili(a.distance_to(leg.pos)/0.23))
		for i in n+1:
			var t=float(i)/n
			var point=a.lerp(leg.pos,t)
			var y=lerpf(ay,leg.elevation,t)
			if not check(supported(zone,point,y),label+" · no unsupported steps at "+str(point)+" y="+str(y)):break
		a=leg.pos
		ay=leg.elevation
		if leg.portal:
			var gate=state.world.props[leg.portal]
			check(nav.open3(leg.portal) and gate.zone==zone and a==Vector2(gate.pos[0],gate.pos[1]) and is_equal_approx(ay,gate.get("elevation",0)),label+" · enter through portal")
			zone=gate.to
			a=Vector2(gate.arrival[0],gate.arrival[1])
			ay=gate.get("arrival_elevation",0)
	check(zone==to and a==b and absf(ay-by)<0.001,label+" · exact endpoint")
	check(nav.floors.stats().limited==0,label+" · bounded search")
	return steps

func tower():
	if not build("Build a 12-story gallery building named Ray at (0, 0)."):return
	var origin=Vector2.ZERO
	var plan=trip(origin,0,origin,44,"Up twelve stories")
	if not plan:return
	var saved=plan.duplicate(true)
	plan[0].pos=Vector2.INF
	check(nav.route3("main",origin,0,"main",origin,44)==saved,"Cached routes are independent")
	check(nav.floors.stats().hits==1,"Repeated route hit")
	trip(origin,44,origin,0,"Descend to start")
	trip(Vector2(6,12),2,origin,44,"Saved halfway up the stairs")
	trip(Vector2(-3,12),0,Vector2(6,12),2,"Stop on the first stairs")
	check(nav.route3("main",origin,0,"main",origin,44.1).is_empty(),"Reject a point suspended above the floor")
	check(nav.route3("main",origin,0,"main",origin,48).is_empty(),"No stairs to the roof")
	var w=state.world.duplicate(true)
	w.props.ray_12.level.doors=[]
	setup(w)
	check(nav.route3("main",origin,0,"main",origin,44).is_empty(),"An edit that removes the only opening blocks ascent")
	w=state.world.duplicate(true)
	w.props.ray_12.level.doors=["left"]
	w.props.erase("ray_bridge_3")
	setup(w)
	check(nav.route3("main",origin,0,"main",origin,44).is_empty(),"No walking across empty space")

func fixtures():
	if build(FileAccess.get_file_as_string("res://examples/levels/tides.txt")):
		trip(Vector2(0,11),0,Vector2(-11,0),4,"Reach the observatory")
		trip(Vector2.ZERO,0,Vector2.ZERO,4,"Walk over the tunnel")
		trip(Vector2.ZERO,4,Vector2.ZERO,0,"Return underneath the crossing")
	if build(FileAccess.get_file_as_string("res://examples/levels/kiln.txt")):
		trip(Vector2(0,14),0,Vector2(0,-7),0,"Elevated portal and two slopes","main","foundry")
		trip(Vector2(0,-7),0,Vector2(0,14),0,"Ground portal arriving on deck","foundry","main")
		var w=state.world.duplicate(true)
		w.props.forge.requires={"flags":{"allowed":true}}
		setup(w)
		for permitted in [false,true,false,true]:
			state.data.flags.allowed=permitted
			check(nav.route3("main",Vector2(0,14),0,"foundry",Vector2(0,-7),0).is_empty()!=permitted,"Gate responds to changes in world state")
		w=state.world.duplicate(true)
		w.props.forge.arrival_elevation=7
		w.props.forge.erase("requires")
		setup(w)
		check(nav.route3("main",Vector2(0,14),0,"foundry",Vector2(0,-7),0).is_empty(),"A portal cannot land in air")

func piece(kind:String,pos:Vector2,y:float,yaw:float=0.0)->Dictionary:
	return {"name":kind,"zone":"main","kind":"level","elevation":y,"yaw":yaw,"pos":[pos.x,pos.y],
		"level":{"shape":kind,"width":4.0,"depth":8.0,"rise":4.0,"rails":false}}

func irregular():
	var w=Store.blank()
	var along=Vector2.UP.rotated(-deg_to_rad(31))
	w.props.steps=piece("stairs",Vector2.ZERO,0,31)
	w.props.platform=piece("deck",along*8,4,31)
	setup(w)
	trip(along*-6,0,along*10,4,"Rotated access")
	trip(along*10,4,along*-6,0,"Rotated return")
	w=Store.blank()
	w.props.lower=piece("deck",Vector2(0,0),3)
	w.props.upper=piece("deck",Vector2(0,-8.1),3)
	setup(w)
	check(nav.route3("main",Vector2.ZERO,3,"main",Vector2(0,-8.1),3).is_empty(),"Reject a 10 cm gap")
	w=Store.blank()
	w.props.room=piece("room",Vector2.ZERO,0)
	w.props.step=piece("ramp",Vector2(0,8),0,0)
	w.props.crate={"name":"Crate","zone":"main","kind":"crate","pos":[0,0],"elevation":4}
	setup(w)
	var around=trip(Vector2(0,14),0,Vector2(0,-2),4,"Walk around a crate on a roof")
	check(around.size()>=4,"Obstacle led to a detour")
	w=Store.blank()
	w.zones.main.terrain={"biome":"meadow","features":[{"id":"hill","kind":"hill","height":2.1,"radius":6,"pos":[0,0]}]}
	setup(w)
	var hill=trip(Vector2(-7,-4),0,Vector2(7,4),0,"Follow each terrain triangle")
	check(hill.size()>14,"Diagonal terrain edges were not skipped")

func _init():
	tower()
	fixtures()
	irregular()
	print("Floor routing · %d support samples · %d checks, %d failures"%[samples,checks,failures])
	quit(int(failures>0))
