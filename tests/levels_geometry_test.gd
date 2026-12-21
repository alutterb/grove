extends SceneTree
const Store=preload("res://addons/grove/workspace.gd")

func accepted(value)->bool:
	var w=Store.blank()
	w.props.sample={"level":value}
	return Store.verify(w).has("world")

## Check measured mesh budgets, aperture rays, analytical surface heights
## and a capsule crossing the actual collider seams in both directions.
## godot --headless --fixed-fps 60 --script tests/levels_geometry_test.gd
const Levels=preload("res://runtime/levels.gd")
const Art=preload("res://runtime/art.gd")
const Geometry=preload("res://addons/grove/geometry.gd")
const Architecture=preload("res://runtime/architecture.gd")
var art=Art.new()
var checks=0
var failures=0
var scene:Node3D

func check(ok:bool,why:String):
	checks+=1
	if not ok:
		failures+=1
		push_error(why)

func _piece(shape:String,x:float=0,z:float=0,y:float=0,yaw:float=0)->Dictionary:
	return {"kind":"level","zone":"a","pos":[x,z],"elevation":y,"yaw":yaw,
		"level":{"shape":shape,"width":10,"depth":8,"rise":4}}

func _contracts():
	var spec=_piece("room").level
	check(accepted(spec),"Sufficient dimensions")
	for bad in [null,{},false,"room"]:
		check(accepted(bad),"Keep spec "+str(bad))
	for field in spec:
		var sparse=spec.duplicate()
		sparse.erase(field)
		check(accepted(sparse),"Optional field "+field)
	for change in [{"shape":"stairs","depth":6.15},{"shape":"ramp","depth":6.15},
			{"shape":"box"},{"shape":false},{"width":3.99},{"shape":"tunnel","depth":3.99},
			{"shape":"bridge","width":1.99},{"shape":"deck","depth":1.99},{"depth":64.01},
			{"width":"10"},{"width":NAN},{"depth":INF},{"rise":2.59},{"rise":12.1},
			{"style":"pirate"},{"roof":"false"},{"rails":1},{"windows":null},{"window":false},
			{"doors":["front","front"]},{"doors":["north"]},{"doors":true}]:
		check(accepted(spec.merged(change,true)),"Keep option "+str(change))
	for valid in [{"doors":[]},{"doors":Levels.SIDES},{"shape":"ramp","depth":4,"rise":2.6},
			{"shape":"stairs","depth":20,"rise":12},{"shape":"deck","width":2,"depth":2}]:
		check(accepted(spec.merged(valid,true)),"Legal option "+str(valid))
	for shape in Levels.SHAPES:
		var p=_piece(shape,6,-3,-7,90)
		check(Levels.height_at(p,Vector2(10,-3))==-7,"Front datum "+shape)
		check(is_equal_approx(Levels.height_at(p,Vector2(2,-3)),-3 if shape in Levels.SLOPES else -7),"Rotated end "+shape)
		check(Levels.height_at(p,Vector2(6,2.1))==INF,"Rotated footprint "+shape)
		check(Levels.height_at(p,Vector2(10.1,-3))==INF,"Beyond end "+shape)
		check(Art.footprint(p)==Vector3(6,-3,Levels.radius(p)),"Landscape clearance "+shape)

func _models():
	var world={"zones":{"a":{}},"props":{}}
	var total=0
	for shape in Levels.SHAPES:
		for style in Architecture.STYLES:
			var p=_piece(shape)
			p.level.style=style
			p.level.doors=["right","back"]
			world.props[shape+style]=p
			var model=art.prop(p)
			var parts=model.find_children("*","MeshInstance3D",true,false)
			var bodies=model.find_children("*","StaticBody3D",true,false)
			check(parts.size()<=3 and parts.size()>=2,"Batches "+shape)
			check(bodies.size()==1 and bodies[0].get_meta("grove_level",false),"One body "+shape)
			check(bodies[0].get_meta("grove_slope",false)==(shape in Levels.SLOPES),"Slope metadata "+shape)
			var cost=0
			var radius=0.0
			for part in parts:
				var faces=part.mesh.get_faces()
				cost+=floori(faces.size()/3.0)
				for v in faces: radius=maxf(radius,Vector2(v.x,v.z).length())
				check(part.get_meta("skip_finish",false)==(part.name!="Surface"),"Preserve trim "+shape)
			check(radius<=Levels.radius(p),"All decorations in footprint "+shape)
			check(cost==Geometry.triangles("props",p,world),"Measured triangle cost "+shape+" "+style)
			total+=cost
			var cut=art.prop(p,{},true)
			var sides={}
			for part in cut.find_children("*","MeshInstance3D",true,false):
				if part.has_meta("face"): sides[part.get_meta("face")]=true
			check(sides.size()==(4 if shape=="room" else (2 if shape=="tunnel" else 0)),"Preview wall batches "+shape)
			var shapes=model.find_children("*","CollisionShape3D",true,false)
			var delta=shapes.size()-cut.find_children("*","CollisionShape3D",true,false).size()
			check(delta==(1 if shape in Levels.ENCLOSED else 0),"Preview omits overhead slab only "+shape)
			model.free()
			cut.free()
	var before=world.duplicate(true)
	var budget=Geometry.summary(world)
	check(total==budget.total and total==budget.zones.a,"Measured full roofs in zone cost")
	check(world==before,"Cost and models leave source alone")

func _place(p:Dictionary)->Node3D:
	var model=art.prop(p)
	model.position=Vector3(p.pos[0],p.elevation,p.pos[1])
	model.rotation_degrees.y=p.yaw
	scene.add_child(model)
	return model

func _ray(a:Vector3,b:Vector3)->Dictionary:
	return scene.get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(a,b))

func _cross(node:Node3D,a:Vector3,b:Vector3)->bool:
	return not _ray(node.to_global(a),node.to_global(b)).is_empty()

func _physics():
	var p=_piece("room",12,9,-3,37)
	var room=_place(p)
	var tunnel=_piece("tunnel",0,0,5)
	tunnel.level.merge({"roof":false,"windows":false})
	var arch=_place(tunnel)
	var bridge=_place(_piece("bridge",-14,0,9))
	var naked=_piece("deck",-14,12,-5)
	naked.level.rails=false
	var deck=_place(naked)
	await physics_frame
	await physics_frame
	check(not _cross(room,Vector3(1.15,1.6,5),Vector3(1.15,1.6,-5)),"2.4m door clearance")
	check(_cross(room,Vector3(1.26,1.6,5),Vector3(1.26,1.6,-5)),"Door jamb")
	check(_cross(room,Vector3(0,2.85,5),Vector3(0,2.85,3)),"Door lintel")
	check(not _cross(room,Vector3(3.1,1.6,5),Vector3(3.1,1.6,3)),"Window")
	check(_cross(room,Vector3(3.1,0.8,5),Vector3(3.1,0.8,3)),"Sill")
	var roof=_ray(room.to_global(Vector3(0,5,0)),room.to_global(Vector3(0,3,0)))
	check(roof.has("position") and absf(roof.position.y-1)<0.001,"Walkable roof")
	check(_cross(room,Vector3.ZERO+Vector3.UP,Vector3.DOWN),"Walkable slab")
	for wall in Levels.walls(p):
		var center=Vector3(wall.pos[0],p.elevation+0.5,wall.pos[1])
		var normal=Vector3.BACK.rotated(Vector3.UP,deg_to_rad(wall.yaw))
		check(not _ray(center+normal,center-normal).is_empty(),"Ground navigation walls align after rotation")
	check(not _cross(arch,Vector3(3.1,1.6,5),Vector3(3.1,1.6,-5)),"Wide tunnel opening")
	check(_cross(arch,Vector3(4,1.6,0),Vector3(6,1.6,0)),"Windowless tunnel")
	check(not _cross(arch,Vector3.UP,5*Vector3.UP),"Roof omission")
	check(_cross(bridge,Vector3(4,0.5,0),Vector3(6,0.5,0)),"Side guard")
	check(not _cross(bridge,Vector3(4,1.2,0),Vector3(6,1.2,0)),"Sight over guard")
	check(not _cross(bridge,Vector3(0,0.5,5),Vector3(0,0.5,-5)),"Open ends")
	check(not _cross(deck,Vector3(4,0.5,0),Vector3(6,0.5,0)) and Levels.walls(naked).is_empty(),"Unguarded edge")
	for node in [room,arch,bridge,deck]: node.free()

func _walk(shape:String,yaw:float):
	var p=_piece(shape,-6,7,-2,yaw)
	p.level.rise=5.2
	var ramp=_place(p)
	var front=ramp.basis.z
	for end in [1,-1]:
		var center=ramp.global_position+front*8*end
		_place(_piece("deck",center.x,center.z,p.elevation+(5.2 if end<0 else 0.0),yaw))
	await physics_frame
	await physics_frame
	for z in [3.96,2.3,0.0,-2.3,-3.96]:
		var origin=ramp.to_global(Vector3(0,7,z))
		var hit=_ray(origin,origin-Vector3.UP*10)
		var y=Levels.height_at(p,Vector2(origin.x,origin.z))
		check(hit.has("position") and absf(hit.position.y-y)<0.004,shape+" smooth hit at "+str(z))
		var h=y-p.elevation+0.5
		check(_cross(ramp,Vector3(4,h,z),Vector3(6,h,z)),shape+" sloping guard at "+str(z))
	var player=CharacterBody3D.new()
	var shape_node=CollisionShape3D.new()
	var capsule=CapsuleShape3D.new()
	capsule.height=1.82
	capsule.radius=0.29
	shape_node.shape=capsule
	shape_node.position.y=0.91
	player.add_child(shape_node)
	player.floor_snap_length=0.15
	player.position=ramp.to_global(Vector3(0,0.025,7))
	scene.add_child(player)
	for direction in [-1,1]:
		var reached=false
		for tick in 220:
			player.velocity=front*direction*6-Vector3.UP*0.35
			player.move_and_slide()
			await physics_frame
			var at=ramp.to_local(player.position)
			if at.z*direction>6.5:
				reached=player.is_on_floor() and absf(at.y-(5.2 if direction<0 else 0.0))<0.02
				break
		check(reached,shape+" seam crossing "+str(direction)+" ended at "+str(ramp.to_local(player.position)))
	for node in scene.get_children(): node.free()

func _init():
	call_deferred("_run")

func _run():
	_contracts()
	_models()
	scene=Node3D.new()
	root.add_child(scene)
	await _physics()
	await _walk("stairs",37)
	await _walk("ramp",90)
	scene.free()
	print("Level geometry · %d checks, %d failures"%[checks,failures])
	quit(1 if failures else 0)
