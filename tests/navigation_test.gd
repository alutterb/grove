extends SceneTree
## Run with godot --headless --script tests/navigation_test.gd
const Nav = preload("res://runtime/navigation.gd")
const State = preload("res://runtime/state.gd")
const Store = preload("res://addons/grove/workspace.gd")
const Art = preload("res://runtime/art.gd")

var nav = Nav.new()
var state = State.new()
var checks = 0
var failures = 0

func _check(ok:bool, note:String)->void:
	checks+=1
	if not ok:
		failures+=1
		push_error(note)

func _setup(props:Dictionary, options:Dictionary={})->void:
	var w = Store.blank()
	w.zones.middle = {"name":"Middle","style":"empty"}
	w.zones.end = {"name":"End","style":"empty"}
	w.props = props
	w.simulation = options
	state.reset(w)
	nav.setup(state)

func _prop(kind:String,x:float,z:float,zone:String="main")->Dictionary:
	return {"zone":zone,"kind":kind,"pos":[x,z],"name":kind.capitalize()}

func _door(x:float,z:float,zone:String,dest:String,arrival:Array)->Dictionary:
	var door = _prop("portal",x,z,zone)
	door.to = dest
	door.arrival = arrival
	return door

func _route(a:Vector2,b:Vector2,to:String="main")->Array:
	var steps = nav.route("main",a,to,b)
	var zone = "main"
	var point = a
	for step in steps:
		_check(step.zone==zone and nav.clear(zone,point,step.pos),"All route segments and corners clear")
		point = step.pos
		if step.portal!="":
			var door = state.world.props[step.portal]
			_check(nav.open(step.portal) and point==Vector2(door.pos[0],door.pos[1]),"Cross only at usable portal")
			zone=door.to
			var arrival = door.get("arrival",[0,0])
			point=Vector2(arrival[0],arrival[1])
	_check(not steps.is_empty() and zone==to and point==b,"Reach exact scheduled point")
	return steps

func _geometry():
	var art = Art.new()
	for kind in Nav.SIZE.keys()+["bridge"]:
		var model = art.prop({"kind":kind})
		var colliders = model.find_children("*","CollisionShape3D",true,false)
		_check(colliders.size()==(2 if kind=="bridge" else 1),kind+" collider count")
		for shape in colliders:
			var dims = Vector2(shape.shape.size.x,shape.shape.size.z)
			var pos = Vector2(shape.position.x,shape.position.z).abs()
			if kind=="bridge":
				_check(pos.is_equal_approx(Vector2(1.44,0)) and dims.is_equal_approx(Vector2(0.13,6)),"Rail geometry")
			else:
				_check(pos==Vector2.ZERO and dims.is_equal_approx(Nav.SIZE[kind]),kind+" navigation footprint agrees with physics")
			_check(Nav.radius({"kind":kind,"scale":2})+0.00001 >= (pos+dims*0.5).length()*2,kind+" streaming radius")
		model.free()

func _local():
	var a = Vector2(0,4)
	var b = -a
	_setup({"loot":_prop("pickup",0,0)})
	_check(_route(a,b).size()==1 and _route(b,b).size()==1,"Pickups are transparent and idle positions valid")
	_check(nav.route("main",a,"main",Vector2(46,0)).is_empty(),"Map edge respected")
	_check(nav.route("main",a,"absent",b).is_empty() and not nav.clear("main",a,Vector2.INF),"Invalid queries fail closed")
	for yaw in [0,30,90,-143]:
		var wall = _prop("wall",8,8)
		wall.yaw=yaw
		wall.scale=2.0
		_setup({"panel":wall},{"clearance":0.6})
		var angle = deg_to_rad(yaw)
		var center = Vector2(8,8)
		var start = center+a.rotated(-angle)
		var goal = center+b.rotated(-angle)
		var edge = center+Vector2(4.55,0).rotated(-angle)
		_check(not nav.clear("main",edge,edge),"Yaw, scale and clearance transform in local axes")
		_check(nav.route("main",start,"main",edge).is_empty(),"Embedded destination rejected")
		_check(nav.route("main",edge,"main",goal).is_empty(),"No escape through a wall")
		var steps = _route(start,goal)
		_check(steps.size()>=3,"Detour past both corners of rotated wall")
		# Independently test every returned segment against the physical box.
		var origin = start
		var safe = true
		for step in steps:
			for i in 251:
				var pt = (origin.lerp(step.pos,i/250.0)-center).rotated(angle).abs()
				if pt.x<=4.6 and pt.y<=0.93: safe=false
			origin=step.pos
		_check(safe,"Swept radius never intersects rotated box")
		nav.setup(state)
		_check(steps==nav.route("main",start,"main",goal),"Equal-cost ties deterministic after rebuild")
	var line = {}
	for i in 5:
		line["wall%d"%i]=_prop("wall",(i-2)*4,0)
	_setup(line)
	var around = _route(a,b)
	_check(around.any(func(s):return absf(s.pos.x)>10.45),"Touching wall run blocks all internal corners")
	_setup({"bridge":_prop("bridge",0,0)})
	_check(_route(a,b).size()==1,"Bridge deck open lengthwise")
	var across = _route(Vector2(-4,0),Vector2(4,0))
	_check(across.any(func(s):return absf(s.pos.y)>3.45),"Crosswise traffic goes around the rails")
	_setup(line,{"navigation":false})
	_check(_route(a,b).size()==1,"Prop avoidance switched off explicitly")

func _enclosures():
	# Leaving this bay requires first walking away from the target.
	var bay = {"bottom":_prop("wall",0,0)}
	for x in [-2,2]:
		var rail = _prop("wall",x,2)
		rail.yaw=90
		bay["side%s"%str(x+3)]=rail
	_setup(bay)
	var steps = _route(Vector2(0,2),Vector2(0,-3))
	_check(steps.any(func(s):return s.pos.y>4.45),"Backtrack out of a U-shaped bay")
	bay.top=_prop("wall",0,4)
	_setup(bay)
	_check(nav.route("main",Vector2(0,2),"main",Vector2(0,-3)).is_empty(),"Fully enclosed bay has no escaping diagonal")
	var divider = {}
	for i in 5:
		var slab = _prop("wall",(i-2)*20,0,"middle")
		slab.scale=5
		divider["panel%d"%i]=slab
	divider.first=_door(0,5,"main","middle",[0,6])
	_setup(divider)
	var start = Vector2(0,8)
	var goal = Vector2(0,-6)
	_check(nav.route("main",start,"middle",goal).is_empty(),"No out-of-bounds shortcut around a sealed divider")
	divider.second=_door(10,5,"main","middle",[0,-2])
	_setup(divider)
	steps = _route(start,goal,"middle")
	_check(steps.any(func(s):return s.portal=="second"),"Try another entrance when first arrival cannot reach the target")

func _doors():
	var gate = _door(0,0,"main","middle",[0,5])
	gate.requires={"flags":{"pass":true}}
	var exit_door = _door(0,-5,"middle","end",[2,2])
	var props = {"first":gate,"second":exit_door,"wall":_prop("wall",0,0,"middle")}
	var a = Vector2(0,4)
	var b = Vector2(0,-4)
	for enabled in [true,false]:
		_setup(props,{"navigation":enabled})
		_check(nav.conditional("main") and not nav.conditional("middle"),"Track dynamic gates per zone")
		_check(not nav.open("first") and not nav.clear("main",a,b),"Gate blocks the entire central lane")
		_check(nav.route("main",a,"end",b).is_empty(),"Locked travel denied")
		state.data.flags.pass=true
		_check(nav.open("first") and nav.clear("main",a,b),"Gate unlocks without rebuilding")
		var steps = _route(a,b,"end")
		_check(steps.filter(func(s):return s.portal!="").map(func(s):return s.portal)==["first","second"],"Multi-hop journey")
		_check(steps.size()>3 if enabled else steps.size()==3,"Detour between transfers")
		state.data.flags.pass=false
		_check(not nav.open("first") and nav.route("main",a,"end",b).is_empty(),"No stale route through relocked gate")
	gate.erase("requires")
	gate.scale=0.5
	_setup(props)
	_check(not nav.open("first"),"Reject undersized opening")
	gate.scale=1
	gate.arrival=[0,0]
	_setup(props)
	_check(not nav.open("first"),"Reject blocked arrival")
	props["alternate"]=_door(-6,0,"main","middle",[0,-4])
	exit_door.erase("arrival")
	_setup(props)
	var alt = _route(a,b,"end")
	_check(alt.any(func(s):return s.portal=="alternate"),"Fallback door with valid arrival")
	_check(not nav.open("missing") and not nav.open("wall"),"Non-door IDs denied")

func _bounds():
	var props = {"wall":_prop("wall",0,0)}
	for i in 1000:
		props["crate%d"%i]=_prop("crate",float(i-500)*2,250)
	var a = Vector2(-1024,0)
	var b = Vector2(1024,0)
	_setup(props,{"streaming":{"enabled":true,"extent":1024}})
	var start = Time.get_ticks_usec()
	var steps = nav.route("main",a,"main",b)
	var cold = Time.get_ticks_usec()-start
	var initial = nav.stats()
	_check(steps.size()>1 and initial.shapes==1001 and initial.box_tests<100,"Sparse long-distance detour ignores remote geometry")
	start = Time.get_ticks_usec()
	var same = true
	for i in 1000:
		if nav.route("main",a,"main",b)!=steps: same=false
	var elapsed = Time.get_ticks_usec()-start
	_check(same and nav.stats().cache_hits==1000 and nav.stats().rays==initial.rays,"Static leg reuse")
	print("Navigation 2048 m, 1001 props, %d box tests, cold %d us, 1000 cached %d us"%[initial.box_tests,cold,elapsed])
	props={}
	for i in Nav.MAX_GATES+1:
		var door = _door(0,0,"main","middle",[0,0])
		door.requires={"flags":{"locked":true}}
		props["gate%d"%i]=door
	_setup(props)
	_check(nav.route("main",Vector2(5,5),"middle",Vector2.ZERO).is_empty() and nav.stats().limited==1,"Gate search has a hard budget")
	_check(nav.clear("main",Vector2(5,5),Vector2(6,6)),"Budget exhaustion does not poison future queries")

func _sweep():
	# Compare the sparse traversal against Godot's own box intersection on
	# every solid, including rays across bucket corners and negative cells.
	var rng = RandomNumberGenerator.new()
	rng.seed=4385
	var props = {}
	var colliders = []
	var kinds = Nav.SIZE.keys()
	for i in 96:
		var k = kinds[i%kinds.size()]
		var p = _prop(k,rng.randf_range(-44,44),rng.randf_range(-44,44))
		p.scale=rng.randf_range(0.15,5.0)
		p.yaw=rng.randf_range(-360,360)
		props["block%d"%i]=p
		var half = Nav.SIZE[k]*p.scale*0.5+Vector2.ONE*0.45
		var corner = Vector3(half.x,1,half.y)
		var frame = Transform3D(Basis(Vector3.UP,deg_to_rad(p.yaw)),Vector3(p.pos[0],0,p.pos[1]))
		colliders.append({"box":AABB(-corner,corner*2),"inverse":frame.inverse()})
	_setup(props)
	for i in 400:
		var a = Vector2(rng.randf_range(-45,45),rng.randf_range(-45,45))
		var b = Vector2(rng.randf_range(-45,45),rng.randf_range(-45,45))
		match i%8:
			0: b=a
			1: b.y=a.y
			2: b.x=a.x
			3:
				a=a.snapped(Vector2(8,8)).clamp(Vector2(-40,-40),Vector2(40,40))
				b=-a
		var clear = true
		for c in colliders:
			var start = c.inverse*Vector3(a.x,0,a.y)
			var end = c.inverse*Vector3(b.x,0,b.y)
			if c.box.has_point(start) or c.box.intersects_segment(start,end)!=null:
				clear=false
				break
		_check(nav.clear("main",a,b)==clear,"Sparse sweep disagrees with physics from %s to %s"%[a,b])

func _initialize():
	_geometry()
	_local()
	_enclosures()
	_doors()
	_bounds()
	_sweep()
	print("Navigation: %d checks, %d failed"%[checks,failures])
	quit(1 if failures else 0)
