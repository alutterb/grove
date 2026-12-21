extends SceneTree
## Measure skinned joint positions independently of the IK solver.
const Rig=preload("res://runtime/rig.gd")
const Art=preload("res://runtime/art.gd")
const Game=preload("res://runtime/game.gd")
const Stage=preload("res://addons/grove/stage.gd")
const Brief=preload("res://addons/grove/brief.gd")
const Store=preload("res://addons/grove/workspace.gd")
const English=preload("res://addons/grove/english.gd")
const Graph=preload("res://addons/grove/graph.gd")
const SOURCE="""Disable combat, journal, progression and inventory.
Start in Main at (-3, 1.8).
Add a console named Dial at (0, 0.92).
Add a box named Step at (0.105, 0).
Scale Step to 0.18.
Add an actor named Ada at (0, 0).
Add a line named Hello for Ada: "The needle shows the current pressure."
Add a choice "Thanks" to Hello.
Rig Ada as a regular traveler.
Give Ada a lively gesture.
Enable foot placement for Ada.
Have Ada reach for Dial with the right hand at 1.15 meters."""
var checks=0
var failures=0
var max_tip:=0.0
var max_sole:=0.0

func _init(): call_deferred("run")

func check(ok:bool,what:String):
	checks+=1
	if not ok:
		printerr("FAILED ",what)
		failures+=1

func authoring()->Dictionary:
	var blank=Store.blank()
	var result=Brief.compile(SOURCE,blank)
	check(result.has("world"),result.get("error","Brief compiled"))
	if not result.has("world"): return {}
	var world=result.world
	var rig=world.actors.ada.rig
	check(Store.apply(blank,English.plan(SOURCE,blank)).get("world")==world,"Identical English and brief")
	check(not true in world.modules.values() and blank==Store.blank(),"Module-free, source intact")
	check(rig.reach=={"hand":"right","height":1.15,"prop":"dial"} and rig.feet and rig.gesture=="lively","Preserve neighboring rig fields")
	check(Graph.references(world,"props","dial").has("actors.ada.rig.reach.prop"),"Reference to the specific prop")
	check(Store.apply(world,English.plan("Delete Dial",world)).has("world"),"Remove a referenced target")
	var focus={"table":"actors","id":"ada"}
	var left=English.plan("Make it touch Dial with its left hand at 1.1 m",world,focus)
	var modified=Store.apply(world,left)
	check(modified.has("world") and modified.world.actors.ada.rig.reach.hand=="left","Selected actor and left hand "+str(modified.get("error","")))
	var clear=Store.apply(world,English.plan("Stop Ada reaching.\nDisable foot placement for Ada.",world))
	check(clear.has("world") and not clear.world.actors.ada.rig.has("reach") and not clear.world.actors.ada.rig.feet,"Remove reach and disable feet")
	var off=Store.apply(world,English.plan("Remove Ada's rig.\nDisable foot placement for Ada.\nStop Ada reaching.",world))
	check(off.has("world") and not off.world.actors.ada.has("rig"),"Disabling contacts preserves unrigged characters")
	var remove=Store.apply(world,English.plan("Clear their reach.\nDelete Dial.",world,focus))
	check(remove.has("world") and not remove.world.props.has("dial"),"Release and delete in the same batch")
	var defaults=Store.apply(world,English.plan("Have Ada reach for Dial",world))
	check(defaults.has("world") and defaults.world.actors.ada.rig==rig,"Default hand and contact height")
	for text in ["Have Ada reach for Dial with the right hand at 4 meters"]:
		check(Store.apply(world,English.plan(text,world)).has("world"),"Keep "+text)
	for text in ["Have Ada reach for Missing"]:
		check(Store.apply(world,English.plan(text,world)).has("world"),"Keep "+text)
	for text in ["Enable foot placement for Dial"]:
		check(Store.apply(world,English.plan(text,world)).has("error"),"Reject "+text)
	for invalid in [{"feet":"no"},{"reach":true},{"reach":{}},{"reach":{"hand":"third","prop":"dial","height":1.1}},
			{"reach":{"hand":"left","prop":"dial","height":NAN}},{"reach":{"hand":"left","prop":"missing","height":1}},
			{"reach":{"hand":"left","prop":"dial","height":"1"}},{"reach":{"hand":"left","prop":"dial","height":1,"code":"x"}}]:
		var copy=world.duplicate(true)
		copy.actors.ada.rig=invalid
		check(Store.verify(copy).has("world"),"Keep rig "+str(invalid))
	return world

func pose(body:Node3D,joint:String)->Transform3D:
	var s:Skeleton3D=body.get_node("Skeleton3D")
	return s.global_transform*s.get_bone_global_pose(s.find_bone(joint))

func fingers(body:Node3D,end:String)->Vector3:
	return pose(body,"Hand"+end)*(Vector3.DOWN*0.143*body.get_meta("grove_rig").legs)

func rigid_links(body:Node3D)->bool:
	var s:Skeleton3D=body.get_node("Skeleton3D")
	for i in s.get_bone_count():
		var p=s.get_bone_global_pose(i)
		if not p.is_finite(): return false
		var parent=s.get_bone_parent(i)
		if parent<0: continue
		var span=p.origin.distance_to(s.get_bone_global_pose(parent).origin)
		if absf(span-s.get_bone_rest(i).origin.length())>0.00001: return false
	return true

func integrated(w:Dictionary):
	var stage=Stage.new()
	root.add_child(stage)
	stage.render(w,"main",{"table":"actors","id":"ada"})
	stage.preview_clip="Talk"
	for i in 3: await process_frame
	var preview=fingers(stage.handles["actors.ada"].node,"R")
	check(absf(preview.z-0.475)<0.001 and absf(preview.y-1.15)<0.001,"Stage preview "+str(preview))
	check(absf(pose(stage.handles["actors.ada"].node,"FootR").origin.y-0.285)<0.001,"Preview of authored step")
	stage.free()
	var path="user://grove_ik_%s_%s.json"%[OS.get_process_id(),Time.get_ticks_usec()]
	var file=FileAccess.open(path,FileAccess.WRITE)
	file.store_string(Store.encode(w))
	file.close()
	var game=Game.new()
	game._world_path=path
	root.add_child(game)
	DirAccess.remove_absolute(path)
	for i in 4: await physics_frame
	check(game.actors.has("ada"),"Load serialized actor into game")
	if game.actors.has("ada"):
		var body=game.actors.ada
		# Console collision box is 0.89 m deep with its center at z=0.92.
		var tip=fingers(body,"R")
		check(absf(tip.z-0.475)<0.001 and absf(tip.y-1.15)<0.001,"In-game contact "+str(tip))
		check(absf(pose(body,"FootR").origin.y-0.285)<0.001,"Runtime placement on authored step")
		game.interact_id("ada")
		check(game.panel=="dialogue" and game._line_speaker=="ada","Live conversation")
		for i in 22: await physics_frame
		tip=fingers(body,"R")
		check(body.get_meta("grove_rig").speech_weight>0.9 and absf(tip.z-0.475)<0.001 and absf(tip.y-1.15)<0.001,"Dialogue contact "+str(tip))
	game.free()

func solid(size:Vector3,where:Vector3,rotation:Basis=Basis.IDENTITY)->StaticBody3D:
	var obstacle=StaticBody3D.new()
	var hit=CollisionShape3D.new()
	hit.shape=BoxShape3D.new()
	hit.shape.size=size
	obstacle.transform=Transform3D(rotation,where)
	obstacle.add_child(hit)
	root.add_child(obstacle)
	return obstacle

func arms():
	var art=Art.new()
	for fit in ["regular","tall","compact"]:
		var hand="left" if fit=="compact" else "right"
		var side="L" if hand=="left" else "R"
		var reach={"hand":hand,"height":1.15,"prop":"dial"}
		var body=art.actor({"rig":{"body":fit,"reach":reach}})
		root.add_child(body)
		body.position=Vector3(-2,0,4)
		body.rotation.y=0.71
		body.scale=Vector3.ONE*0.95
		var prop=art.prop({"kind":"console"})
		root.add_child(prop)
		prop.rotation.y=0.71
		prop.scale=Vector3.ONE*1.2
		prop.position=body.to_global(Vector3.BACK*0.46)+prop.global_basis.z*0.445
		await physics_frame
		await physics_frame
		var other="R" if side=="L" else "L"
		var ok=true
		for t in 48:
			art.animate(body,t/60.0,false,t>15)
			Rig.speak(body,0.8)
			var other_pose=pose(body,"Hand"+other)
			var mouth=pose(body,"Mouth")
			var skeleton:Skeleton3D=body.get_node("Skeleton3D")
			var reference=skeleton.get_bone_global_rest(skeleton.find_bone("Arm"+side)).origin
			var goal:Vector3=prop.to_local(body.to_global(reference))
			goal.z=-0.445
			goal=prop.to_global(goal)
			goal.y=reach.height
			if t==0: Rig.contacts(body,{"props.dial":{"node":prop}},true)
			else: Rig.contacts(body,{"dial":prop})
			var err=fingers(body,side).distance_to(goal)
			max_tip=maxf(max_tip,err)
			ok=ok and rigid_links(body) and err<0.001 and other_pose==pose(body,"Hand"+other) and mouth==pose(body,"Mouth")
		check(ok,"Rotated, scaled "+fit+" talks and touches the target, worst error "+str(max_tip))
		var wall=solid(Vector3(1.2,2,0.05),body.to_global(Vector3(0,1,0.22)),body.global_basis.orthonormalized())
		await physics_frame
		await physics_frame
		art.animate(body,1,false,false)
		var natural=pose(body,"Hand"+side)
		Rig.contacts(body,{"dial":prop})
		check(natural==pose(body,"Hand"+side),"Occluding wall "+fit)
		wall.free()
		prop.position+=body.basis.z*0.05
		await physics_frame
		art.animate(body,1.1,false,false)
		Rig.contacts(body,{"dial":prop})
		check(absf(prop.to_local(fingers(body,side)).z+0.445)<0.001,"Track changed prop transform "+fit)
		prop.hide()
		art.animate(body,1.2,false,false)
		natural=pose(body,"Hand"+side)
		Rig.contacts(body,{"dial":prop})
		check(natural==pose(body,"Hand"+side),"Hidden target "+fit)
		prop.show()
		for offset in [Vector3.BACK*12,Vector3.FORWARD*1.1]:
			prop.position=body.to_global(offset)
			Rig.contacts(body,{"dial":prop})
			check(natural==pose(body,"Hand"+side),"No distant or backwards reach "+fit)
		prop.free()
		Rig.contacts(body,{})
		check(natural==pose(body,"Hand"+side),"Streamed out target "+fit)
		body.free()

func legs():
	var tilted=Basis(Vector3.BACK,0.29)
	var normal=tilted.y
	var plane=Vector3.UP*0.06
	var ramp=solid(Vector3(6,0.2,6),plane-normal*0.1,tilted)
	for fit in ["regular","tall","compact"]:
		var body=Rig.make({"rig":{"body":fit,"feet":true}})
		root.add_child(body)
		var rig=body.get_meta("grove_rig")
		await physics_frame
		await physics_frame
		var swing=0.0
		var drift=Vector2(INF,-INF)
		var stable=true
		for frame in range(65):
			body.position.z=2*Rig.STEP*rig.legs*frame/32.0
			Rig.animate(body,frame/60.0,frame>0,false)
			Rig.contacts(body,{})
			stable=stable and rigid_links(body)
			for side in ["L","R"]:
				var foot=pose(body,"Foot"+side)
				var sole=foot*(Vector3.DOWN*rig.legs*0.105)
				var gap=normal.dot(sole-plane)
				if frame==0 or (side=="R" and frame>=32 and frame<=48):
					max_sole=maxf(max_sole,absf(gap))
					stable=stable and normal.dot(foot.basis.y)>0.9999 and absf(gap)<0.001
					if frame>0:
						drift.x=minf(drift.x,sole.z)
						drift.y=maxf(drift.y,sole.z)
				if side=="R" and frame>48: swing=maxf(swing,gap)
		check(stable,"Slope normal, clearance and rigid limbs "+fit+" error "+str(max_sole))
		check(drift.y-drift.x<0.001 and swing>0.08,"Stance and swing "+fit+" "+str([drift,swing]))
		var plant=pose(body,"FootR")
		var swivel=0.0
		for frame in range(65,81):
			body.rotation.y+=0.021
			body.position+=body.basis.z*2*Rig.STEP*rig.legs/32.0
			Rig.animate(body,frame/60.0,true,false)
			Rig.contacts(body,{})
			var planted=pose(body,"FootR")
			swivel=maxf(swivel,planted.origin.distance_to(plant.origin))
			swivel=maxf(swivel,planted.basis.z.distance_to(plant.basis.z))
		check(swivel<0.001,"Curved stance "+fit+" "+str(swivel))
		body.free()
	ramp.free()
	var step=solid(Vector3(0.2,0.22,1),Vector3(0.12,0.01,0))
	var floor_body=solid(Vector3(2,0.2,2),Vector3(0,-0.1,0))
	var actor=Rig.make({"rig":{"feet":true}})
	root.add_child(actor)
	await physics_frame
	await physics_frame
	Rig.animate(actor,0,false,false)
	Rig.contacts(actor,{})
	check(absf(pose(actor,"FootL").origin.y-0.105)<0.001 and absf(pose(actor,"FootR").origin.y-0.225)<0.001,"Independent 12 cm step")
	actor.position.x=4
	Rig.animate(actor,0.1,false,false)
	var previous=pose(actor,"FootR")
	Rig.contacts(actor,{})
	check(previous==pose(actor,"FootR"),"No ground leaves pose intact")
	actor.free()
	step.free()
	floor_body.free()

func run():
	var world=authoring()
	if world: await integrated(world)
	await arms()
	await legs()
	print("IK · %d checks, %d failures · max hand error %.4f mm, planted sole error %.4f mm"%[checks,failures,1000*max_tip,1000*max_sole])
	quit(1 if failures else 0)
