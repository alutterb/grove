extends SceneTree
## Run as an external script against 05M-Arcade.pck. Movement is keyboard
## input from the packed spawn. No teleports, geometry edits or editor tools.
const Nav=preload("res://runtime/navigation.gd")
const State=preload("res://runtime/state.gd")
const PIER_X=2.08
const STRIDE=3.65/60.0
const FAST=6.25/60.0
var game
var player:CharacterBody3D
var arcade:Node3D
var ticks=0
var meters=0.0
var max_step=0.0
var airborne=0
var problems=[]
var report={"checks":0,"segments":[],"engine":Engine.get_version_info().string}

func _initialize():call_deferred("_run")

func _check(value:bool,label:String)->bool:
	report.checks+=1
	if not value:problems.append(label)
	return value

func _finish():
	report.passed=problems.is_empty()
	report.failures=problems.size()
	report.errors=problems
	report.ticks=ticks
	report.seconds=snappedf(ticks/60.0,0.001)
	report.meters=snappedf(meters,0.001)
	report.max_step_m=snappedf(max_step,0.0001)
	report.airborne_ticks=airborne
	if is_instance_valid(game):game.free()
	print("ARCADE_WALK ",JSON.stringify(report))
	quit(int(not report.passed))

func _key(code:Key,down:bool):
	var event=InputEventKey.new()
	event.keycode=code
	event.physical_keycode=code
	event.pressed=down
	Input.parse_input_event(event)
	Input.flush_buffered_events()

func _xz()->Array:
	return [snappedf(player.position.x,0.001),snappedf(player.position.z,0.001)]

func _move(label:String,code:Key,count:int,fast:bool=false)->Dictionary:
	# Allow enough coasting ticks to return to rest at either walking speed.
	var row={"label":label,"key":OS.get_keycode_string(code),"held":count,"start":_xz(),"sprint":fast,"contact_ticks":0,"stopped_ticks":0}
	var before=meters
	if fast:_key(KEY_SHIFT,true)
	for i in count+(14 if fast else 8):
		if i==0:_key(code,true)
		if i==count:
			_key(code,false)
			if fast:_key(KEY_SHIFT,false)
		var from=player.position
		await physics_frame
		ticks+=1
		var distance=player.position.distance_to(from)
		# Physics can keep the capsule at contact without a fresh slide
		# collision on every tick. Measure a continuous stop under input.
		if i<count:
			if distance<0.003:row.stopped_ticks+=1
			else:row.stopped_ticks=0
		meters+=distance
		max_step=maxf(max_step,distance)
		if not player.is_on_floor():airborne+=1
		for j in player.get_slide_collision_count():
			var body=player.get_slide_collision(j).get_collider()
			if body is Node and arcade.is_ancestor_of(body):
				row.contact_ticks+=1
				break
	row.end=_xz()
	row.end_tick=ticks
	row.meters=snappedf(meters-before,0.001)
	report.segments.append(row)
	return row

func _jam(x:float,label:String):
	var delta=x-player.position.x
	await _move("Align "+label,KEY_A if delta<0 else KEY_D,roundi(absf(delta)/FAST),true)
	_check(absf(player.position.x-x)<0.01,"Line up with "+label)
	var row=await _move("Press against "+label,KEY_W,80)
	_check(row.contact_ticks>0,label+" reports physical contact")
	_check(row.stopped_ticks>=20,label+" blocks sustained movement")
	_check(absf(player.position.x-x)<0.08 and player.position.z>0.70 and player.position.z<1.0,label+" stops the player in front of the base")
	report[label+"_stop_z"]=row.end[1]
	await _move("Back away from "+label,KEY_S,35)

func _navigation():
	var nav=Nav.new()
	nav.setup(game.state)
	var a=Vector2(0,3)
	var zone=game.state.data.zone
	var path=nav.route(zone,a,zone,-a)
	_check(path.size()==1 and path[0].pos==-a,"Actor takes the direct route through the center")
	for x in [-PIER_X,PIER_X]:
		var offset=Vector2(x,0)
		_check(not nav.clear(zone,offset+a,offset-a),"Actor sees a pillar at "+str(x))
	# Compare the same world with the original box policy in a private copy.
	var copy=game.state.world.duplicate(true)
	copy.props.arcade.mesh.erase("collision")
	var other=State.new()
	other.reset(copy)
	var control=Nav.new()
	control.setup(other)
	var detour=control.route(zone,a,zone,-a)
	_check(not control.clear(zone,a,-a) and detour.size()>1,"The box forces a detour in the independent control")
	report.nav={"fitted_steps":path.size(),"box_steps":detour.size(),"projections":nav.stats().fitted_builds}

func _run():
	if not _check(str(ProjectSettings.get_setting("application/config/custom_user_dir_name","")).begins_with("GroveGames/"),"Run this script against the standalone Arcade pack"):
		return _finish()
	game=load("res://main.tscn").instantiate()
	game.save_prefix="user://arcade-probe-%d-"%Time.get_ticks_usec()
	root.add_child(game)
	for i in 12:await physics_frame
	if not _check(game._active and game.props.has("arcade") and game.panel=="","Arcade mounted and player ready"):
		return _finish()
	player=game.player
	arcade=game.props.arcade
	report.world_sha256=FileAccess.get_sha256("res://world/game.json")
	report.spawn=_xz()
	_check(Engine.physics_ticks_per_second==60,"Expected 60 physics ticks per second")
	_check(absf(player.position.x)<0.04 and player.position.z>2.0 and player.position.z<12.0,"Spawn faces the opening")
	var shapes=arcade.find_children("*","CollisionShape3D",true,false)
	if not _check(shapes.size()==1 and shapes[0].shape is ConcavePolygonShape3D,"Single fitted surface mounted"):
		return _finish()
	report.collision_triangles=shapes[0].shape.get_faces().size()/3
	var mesh=arcade.get_node("Solid").mesh
	report.visual_surfaces=mesh.get_surface_count()
	report.inlay_pixels=0
	for i in report.visual_surfaces:
		if mesh.surface_get_name(i)!="part:inlays":continue
		var material=mesh.surface_get_material(i)
		var maps=material.get_meta("grove_maps",{})
		if maps.has_all(["albedo","normal","orm"]):
			report.inlay_pixels=maps.albedo.get_width()
	_check(report.visual_surfaces==6 and report.inlay_pixels==256,"Five palette surfaces and a 256 px material on the inlays")
	_check(report.collision_triangles==mesh.get_faces().size()/3,"Near collision retains the Arcade geometry")

	var capsule=player.find_children("*","CollisionShape3D",true,false)[0].shape
	_check(capsule is CapsuleShape3D and is_equal_approx(capsule.height,1.82) and is_equal_approx(capsule.radius,0.29),"Stock Grove controller capsule")
	_navigation()
	var through=await _move("Cross the opening",KEY_W,roundi((player.position.z+3.0)/STRIDE))
	_check(player.position.z< -2.8 and absf(player.position.x)<0.04 and through.contact_ticks==0,"Forward crossing")
	report.center_end_z=through.end[1]
	var reverse=await _move("Return through the opening",KEY_S,99)
	_check(player.position.z>2.8 and reverse.contact_ticks==0,"Reverse crossing")
	report.return_end_z=reverse.end[1]
	await _jam(-PIER_X,"west")
	await _jam(PIER_X,"east")
	_check(max_step<0.107,"No movement discontinuities")
	_check(airborne==0,"Grounded throughout")
	_check(game.partition_error.is_empty() and game.panel=="" and game._active,"Runtime healthy at the finish")
	_finish()
