extends SceneTree
## Exercise generated collision through the actual SceneTree and physics world.
## Godot --headless --fixed-fps 60 --script tests/fitted_test.gd
const Atelier=preload("res://runtime/atelier.gd")
const Forge=preload("res://runtime/forge.gd")
const Fitted=preload("res://runtime/fitted.gd")
const Art=preload("res://runtime/art.gd")
const Nav=preload("res://runtime/navigation.gd")
const State=preload("res://runtime/state.gd")
const Store=preload("res://addons/grove/workspace.gd")
const Parts=preload("res://runtime/partitions.gd")
var checks=0
var failures=0

func _initialize():call_deferred("_run")

func _check(ok:bool,note:String):
	checks+=1
	if not ok:
		failures+=1
		push_error(note)

func _arch()->Dictionary:
	var mesh=Atelier.recipe("assembly",0,"lagoon")
	mesh.size=[2.6,2.5,0.5]
	mesh.design.title="Threshold"
	mesh.design.parts=[
		{"name":"Pier","shape":"box","channel":"body","at":[-1.1,1.25,0],"size":[0.4,2.5,0.5],"copies":2,"step":[2.2,0,0]},
		{"name":"Lintel","shape":"box","channel":"accent","at":[0,2.3,0],"size":[2.6,0.4,0.5]},
		{"name":"Curtain","shape":"box","channel":"trim","at":[0,0.93,0],"size":[1.87,1.86,0.09]}
	]
	mesh.collision={"mode":"fitted","level":2,"exclude":["curtain"]}
	return mesh

func _hoop()->Dictionary:
	var mesh=Atelier.recipe("assembly",4,"ember")
	mesh.size=[2.7,2.7,0.26]
	mesh.design.parts=[{"shape":"ring","channel":"body","name":"Rim","axis":"z","at":[0,0,0],"radius":1.22,"tube":0.13}]
	mesh.collision={"mode":"fitted","level":2}
	return mesh

func _prop(mesh:Dictionary,yaw=0.0,scale=1.0)->Dictionary:
	return {"name":"Study","kind":"box","zone":"main","pos":[0,0],"mesh":mesh,"yaw":yaw,"scale":scale}

func _model(mesh:Dictionary)->Node3D:
	return Forge.make(_prop(mesh))

func _collider(model:Node3D)->CollisionShape3D:
	return model.find_children("*","CollisionShape3D",true,false)[0]

func _contract():
	var spec=_arch()
	_check(Forge.validate(spec)=="","Named part exclusion passes verification")
	var model=_model(spec)
	var collision=_collider(model)
	_check(collision.get_parent() is StaticBody3D and collision.position==Vector3.ZERO,"One static collider, floor-centered")
	_check(model.get_node("Solid").mesh.get_faces().size()==144,"Visual includes the curtain")
	var shape=collision.shape
	_check(shape is ConcavePolygonShape3D and shape.backface_collision,"Double-sided static surface")
	_check(shape.get_faces().size()==108 and shape.get_faces()==Atelier.collision_faces(spec),"Physics uses exactly the three structural boxes")
	var other=spec.duplicate(true)
	other.palette="orchid"
	other.inks={"accent":"#62ebc8"}
	other.locked=true
	other.collection="Other"
	other.slot=2
	var second=_model(other)
	_check(_collider(second).shape==shape,"Appearance and slot edits reuse the resident shape")
	other.collision.erase("exclude")
	_check(Fitted.shape(other)!=shape and Fitted.shape(other).get_faces().size()==144,"Changing exclusions creates a new shape")
	other=spec.duplicate(true)
	other.size[0]=4.0
	_check(Fitted.shape(other)!=shape and Fitted.shape(other).get_debug_mesh().get_aabb().size.x>3.9,"Resizing changes the actual surface")
	other=spec.duplicate(true)
	other.collision.exclude=["pier","lintel","curtain"]
	_check(Forge.validate(other)!="","Cannot drop every collision part")
	other.collision.exclude=["no_such_part"]
	_check(Forge.validate(other)!="","Unknown part rejected")
	other.collision={"mode":"fitted","level":3}
	_check(Forge.validate(other)!="","Bad collision detail rejected")
	other.erase("collision")
	var original=_model(other)
	var legacy=_collider(original)
	_check(legacy.shape is BoxShape3D and legacy.shape.size.is_equal_approx(Forge.size_of(other)) and legacy.position==Vector3(0,1.25,0),"Old assembly defaults to its centered box")
	_check(original.get_node("Solid").mesh==model.get_node("Solid").mesh,"Enabling collision leaves the visual mesh shared")
	original.free()
	second.free()
	model.free()
	var generated=Atelier.recipe("radios",7,"lagoon")
	generated.collision={"mode":"fitted","level":2}
	for level in [2,1,0]:
		generated.collision.level=level
		var prop=_prop(generated)
		prop.lod={"near":3.0,"far":8.0}
		var m=Art.new().prop(prop)
		var c=_collider(m)
		_check(m.get_node_or_null("SolidFar")!=null and m.find_children("*","CollisionShape3D",true,false).size()==1,"Three visual levels, one fixed collision mesh")
		_check(c.shape.get_faces().size()==Atelier.count(generated,level)*3,"Explicit detail matches the procedural geometry")
		_check(c.shape.get_faces()==Atelier.collision_faces(generated),"Family collision matches local vertices")
		m.free()

func _navigation():
	var nav=Nav.new()
	var world=Store.blank()
	var state=State.new()
	var prop=_prop(_arch())
	world.props.study=prop
	world.simulation={"clearance":0.45}
	for yaw in [0,39,90,-139]:
		for scale in [0.75,0.85,1.0,1.5]:
			prop.scale=scale
			prop.yaw=yaw
			prop.pos=[-8,8]
			var center=Vector2(-8,8)
			var side=Vector2.RIGHT.rotated(-deg_to_rad(yaw))
			var along=side.orthogonal()*3
			var end=center+along
			var start=center-along
			state.reset(world)
			nav.setup(state)
			var fits=scale*2.1>Fitted.HEADROOM
			_check(nav.clear("main",start,end)==fits,"NPC clearance follows scaled lintel and local orientation")
			var path=nav.route("main",start,"main",end)
			_check(path.size()==1 if fits else path.size()>1,"Through a tall opening, around a low lintel")
			var at=start
			for step in path:
				_check(nav.clear("main",at,step.pos),"Each returned segment is open")
				at=step.pos
			_check(at==end,"Route reaches the target")
			var post=side*scale*1.1
			_check(not nav.clear("main",start+post,end+post),"Ground contact on the side post")
			var edge=side*(scale*0.9-0.44)
			_check(not nav.clear("main",start+edge,end+edge),"Clearance margin prevents shaving an edge")
			world.props.study=Parts.project_prop(prop)
			state.reset(world)
			nav.setup(state)
			_check(nav.clear("main",start,end)==fits,"Unloaded partition retains the same passage")
			world.props.study=prop
	prop.scale=1
	prop.yaw=0
	prop.pos=[0,0]
	var a=Vector2(0,3)
	var b=-a
	var hill={"kind":"hill","id":"rise","pos":[0,1],"height":0.6,"radius":1.0}
	world.zones.main.terrain={"biome":"meadow","features":[hill]}
	state.reset(world)
	nav.setup(state)
	_check(not nav.clear("main",a,b),"Nearby raised ground reduces available overhead clearance")
	hill.pos=[14,12]
	nav.setup(state)
	_check(nav.clear("main",a,b),"A distant hill does not close the passage")
	prop.mesh.collision.erase("exclude")
	nav.setup(state)
	_check(not nav.clear("main",a,b),"Restored curtain blocks the route")
	prop.mesh=_arch()
	prop.mesh.erase("collision")
	nav.setup(state)
	_check(not nav.clear("main",a,b),"Default box closes the opening")
	world.simulation.navigation=false
	nav.setup(state)
	_check(nav.clear("main",a,b),"Explicitly disabled navigation unchanged")

func _sweep(player:CharacterBody3D,origin:Vector3,delta:Vector3)->bool:
	var pose=Transform3D(Basis.IDENTITY,origin)
	return player.test_move(pose,delta)

func _ray(scene:Node3D,a:Vector3,b:Vector3)->bool:
	var ray=PhysicsRayQueryParameters3D.create(a,b)
	return not scene.get_world_3d().direct_space_state.intersect_ray(ray).is_empty()

func _physics():
	var scene=Node3D.new()
	root.add_child(scene)
	var floor_body=StaticBody3D.new()
	var floor_shape=CollisionShape3D.new()
	floor_shape.shape=BoxShape3D.new()
	floor_shape.shape.size=Vector3(80,0.2,80)
	floor_shape.position.y=-0.1
	floor_body.add_child(floor_shape)
	scene.add_child(floor_body)
	var player=CharacterBody3D.new()
	var capsule=CollisionShape3D.new()
	capsule.shape=CapsuleShape3D.new()
	capsule.shape.height=1.82
	capsule.shape.radius=0.29
	capsule.position.y=0.91
	player.add_child(capsule)
	player.position=Vector3(0,0.02,3)
	player.floor_snap_length=0.12
	scene.add_child(player)
	var pieces=[]
	for i in 6:
		var spec=_hoop() if i==4 else _arch()
		if i==2:spec.collision.erase("exclude")
		if i==3:spec.erase("collision")
		var model=_model(spec)
		model.position=Vector3(i*6,0,0)
		model.rotation_degrees.y=[0,41,0,0,0,-28][i]
		model.scale=Vector3.ONE*[1.0,1.5,1.0,1.0,1.0,0.85][i]
		scene.add_child(model)
		pieces.append(model)
	await physics_frame
	await physics_frame
	for i in 6:
		var piece=pieces[i]
		var normal=piece.basis.z.normalized()
		var center=piece.position
		var along=normal*2
		var eye=center+Vector3.UP*1.3
		_check(_ray(scene,eye+along,eye-along)==(i==2 or i==3),"Eye-height ray through an opening or against an obstruction %d"%i)
		if i==4:
			_check(not _sweep(player,center+along+Vector3.UP*0.44,-2*along),"A player-sized capsule clears the ring at center height")
			_check(_sweep(player,center+along+Vector3.UP*0.03,-2*along),"The lower rim catches the same capsule at ground level")
		else:
			var feet=center+Vector3.UP*0.012
			_check(_sweep(player,feet+along,-2*along)==(i>=2),"Capsule distinguishes openings, blocked panels and low headroom %d"%i)
			var post=feet+piece.basis.x*1.1
			_check(_sweep(player,post+along,-2*along),"Capsule hits the rotated side post")
			_check(_sweep(player,post-along,2*along),"The post also blocks reverse travel")
			var lintel=center+piece.basis.y*2.31
			_check(_ray(scene,lintel+along,lintel-along),"Scaled overhead beam has a surface")
	for n in 72:
		player.velocity=Vector3(0,-0.4,-5)
		player.move_and_slide()
		await physics_frame
	_check(player.position.z< -2.8 and player.is_on_floor(),"A real grounded player walks through the excluded curtain")
	player.position=Vector3(1.1,0.015,3)
	for n in 56:
		player.velocity=Vector3(0,-0.4,-5)
		player.move_and_slide()
		await physics_frame
	_check(player.position.z>0.50 and player.position.z<0.60 and player.is_on_floor(),"The jamb stops a real player at contact")
	scene.free()

func _authored():
	var brief=preload("res://addons/grove/brief.gd")
	var text="""Create a design named Threshold sized (2.6, 2.5, 0.5) at (0, 0).
Add a body box named Pier to Threshold at (-1.1, 1.25, 0) sized (0.4, 2.5, 0.5) repeat 2 times by (2.2, 0, 0).
Add an accent box named Lintel to Threshold at (0, 2.3, 0) sized (2.6, 0.4, 0.5).
Add a trim box named Curtain to Threshold at (0, 0.93, 0) sized (1.87, 1.86, 0.09).
Use fitted collision for Threshold at near detail.
Exclude part Curtain from collision on Threshold."""
	var built=brief.compile(text,Store.blank())
	_check(built.has("world"),built.get("error","Build the arch in English"))
	if not built.has("world"):return
	var arch=Store.parse(Store.encode(built.world)).props.threshold.mesh
	_check(Atelier.collision_faces(arch)==Atelier.collision_faces(_arch()),"Serialized English recipe gives the same physical geometry")
	var restored=brief.compile(text+"\nInclude part Curtain in collision on Threshold.",Store.blank())
	_check(restored.has("world") and Atelier.collision_faces(restored.world.props.threshold.mesh).size()==144,"Restore the physical panel in English")
	var legacy=brief.compile(text+"\nUse box collision for Threshold.",Store.blank())
	_check(legacy.has("world") and not legacy.world.props.threshold.mesh.has("collision"),"Restore the former box in English")

func _coverage():
	# Verify that the merged strips cover arbitrary tilted surfaces below
	# the head plane, including thin triangles and overlapping grid rows.
	var rng=RandomNumberGenerator.new()
	rng.seed=177
	var covered=true
	var probes=0
	for i in 60:
		var faces=PackedVector3Array()
		for k in 5:
			var center=Vector3(rng.randf_range(-2,2),rng.randf_range(0.5,2.0),rng.randf_range(-2,2))
			for j in 3:
				faces.append(center+Vector3(rng.randf_range(-0.55,0.55),rng.randf_range(-0.5,0.5),rng.randf_range(-0.55,0.55)))
		var parts=Fitted._project(faces,5.1,5.1,Fitted.HEADROOM)
		for r:Rect2 in parts:
			if not r.is_finite() or r.size.x<0 or r.size.y<0:covered=false
		for k in range(0,faces.size(),3):
			for j in 20:
				var point=faces[k+j] if j<3 else faces[k].lerp(faces[k+1],rng.randf()).lerp(faces[k+2],rng.randf())
				if point.y>Fitted.HEADROOM:continue
				var found=false
				for r:Rect2 in parts:
					if r.grow(0.00001).has_point(Vector2(point.x,point.z)):
						found=true
						break
				covered=covered and found
				probes+=1
	_check(probes>3500 and covered,"Every sampled contact below head height lies within a projected blocker")
	var high=PackedVector3Array([Vector3(-1,2,0),Vector3(0,2,1),Vector3(1,2,0)])
	_check(Fitted._project(high,2,2,Fitted.HEADROOM).is_empty(),"Skip geometry above the capsule")
	high[0]=Vector3(-1,0,0)
	var clipped=Fitted._project(high,2,2,1.0)
	_check(clipped.size()==1 and clipped[0].end.x<=0.00001,"Clip an overhang at the head plane before projecting it")

func _scale():
	var world=Store.blank()
	var nav=Nav.new()
	var state=State.new()
	for i in 384:
		var spec=Atelier.recipe("radios",i,"lagoon")
		spec.collision={"mode":"fitted","level":2}
		var prop=_prop(spec)
		prop.pos=[-36+3*(i%24),-24+3*floori(i/24.0)]
		world.props["meter_"+str(i)]=prop
	state.reset(world)
	var before=Time.get_ticks_usec()
	nav.setup(state)
	var boot=Time.get_ticks_usec()-before
	_check(nav.stats().shapes==384 and nav.stats().fitted_builds==0,"No generated triangle projections at navigation startup")
	_check(nav.clear("main",Vector2(-44,-30),Vector2(44,-30)) and nav.stats().fitted_builds==0,"A distant route needs no projections")
	var start=Vector2(0,1.1)
	var end=-start
	before=Time.get_ticks_usec()
	_check(not nav.clear("main",start,end) and nav.stats().fitted_builds==1,"One intersected prop resolves one fitted footprint")
	var cold=Time.get_ticks_usec()-before
	before=Time.get_ticks_usec()
	for i in 1000:nav.clear("main",start,end)
	var hot=Time.get_ticks_usec()-before
	_check(nav.stats().fitted_builds==1,"One thousand additional sweeps reuse the same blockers")
	print("Fitted navigation · 384 generated props · setup %d µs · first sweep %d µs · 1000 repeated sweeps %d µs"%[boot,cold,hot])
	var spec=_arch()
	var held=Fitted.shape(spec)
	var surfaces=held.get_faces()
	for i in Fitted.SHAPE_LIMIT+5:
		spec.seed=i+1
		Fitted.shape(spec)
		Fitted.footprints(spec,Fitted.HEADROOM)
	_check(Fitted._triangles.size()<=Fitted.FACE_LIMIT and Fitted._shapes.size()<=Fitted.SHAPE_LIMIT and Fitted._footprints.size()<=Fitted.FOOTPRINT_LIMIT,"Independent cache caps hold under eviction")
	_check(held.get_faces()==surfaces and Fitted.shape(_arch()).get_faces()==surfaces,"Eviction cannot invalidate a live body or a rebuilt copy")


func _run():
	_authored()
	_coverage()
	_scale()
	_contract()
	_navigation()
	await _physics()
	print("Fitted collision · %d checks, %d failures"%[checks,failures])
	quit(int(failures>0))
