extends SceneTree
const A = preload("res://runtime/architecture.gd")
const Store = preload("res://addons/grove/workspace.gd")
const English = preload("res://addons/grove/english.gd")
const Brief = preload("res://addons/grove/brief.gd")
const DESIGN = """Build a lodge named Haven at (0, -10).
Resize Haven to 12 by 10 meters.
Give Haven front and back doors.
Add a partition across Haven.
Set the doorway width of Haven to 3 meters.
Set the wall height of Haven to 4.5 meters.
Paint Haven teal.
Disable occlusion for Haven."""
var checks=0
var failures=0

func check(ok:bool,why:String):
	checks+=1
	if not ok:
		failures+=1
		push_error(why)

func _init(): call_deferred("_run")

func _edit(w:Dictionary,s:String,selection:Dictionary={})->Dictionary:
	return Store.apply(w,English.plan(s,w,selection))

func _author():
	var blank = Store.blank()
	var before = blank.duplicate(true)
	var result = _edit(blank,DESIGN)
	check(result.has("world"),str(result.get("error","Design accepted")))
	check(blank==before and blank.props.is_empty(),"A proposal doesn't fill the blank scene")
	if not result.has("world"): return
	var w = result.world
	var p = w.props.haven
	check(w.props.size()==1 and p.kind=="building" and p.zone=="main","One editable building record")
	check(p.building=={"width":12.0,"depth":10.0,"style":"lodge","doors":["front","back"],"partition":"across","door_width":3.0,"height":4.5,"occlusion":false},"Authoring keeps every dimension")
	check(p.pos==[0.0,-10.0] and p.color=="#238f88","Spatial and material commands compose")
	var brief = Brief.compile(DESIGN,blank)
	check(brief.get("world")==w,str(brief.get("error","Brief builds the same structure")))
	var changed = _edit(w,"""Set the building style of it to workshop.
Add a left door to it.
Remove the back door from it.
Paint the trim of it gray.
Paint the roof of it teal.
Paint the floor of it #aacc44.
Disable windows for it.
Remove the roof from it.
Enable occlusion for it.
Remove the partition from it.
Rotate it to 90 degrees.""",{"table":"props","id":"haven"})
	check(changed.has("world"),str(changed.get("error","Scoped revision accepted")))
	if changed.has("world"):
		var updated = changed.world.props.haven
		check(updated.yaw==90 and updated.color==p.color and updated.building.width==12,"Scoped revision preserves location-independent fields")
		check(updated.building.doors==["front","left"] and updated.building.style=="workshop" and updated.building.partition=="none","Selected entrances change independently")
		check(updated.building.trim_color=="#91979d" and updated.building.roof_color=="#238f88" and updated.building.floor_color.to_lower()=="#aacc44","Per-part color controls")
		check(updated.building.occlusion and not updated.building.windows and not updated.building.roof,"Independent visibility options")
		check(p.building.style=="lodge","Revisions preserve source data")
	var extras = _edit(blank,"Create a 10 by 8 red gallery at (0, 12).\nBuild a gallery at (0, -12).")
	check(extras.get("world",{}).get("props",{}).has("gallery_2"),str(extras.get("error","Distinct derived names")))
	for line in ["Resize Haven to 3 by 6 meters","Remove the back door from Haven.\nRemove the front door from Haven.","Scale Haven to 3","Move Haven to (44, 0)","Give Haven front and front doors"]:
		check(_edit(w,line).has("error"),"Reject invalid edit "+line)
	var hill = "Set the biome of Main to meadow.\nRaise a hill named Ridge in Main at (0, -10) by 4 meters with radius 15.\n"
	var uneven = _edit(blank,hill+DESIGN)
	check("Flatten a pad" in uneven.get("error",""),str(uneven.get("error","Uneven ground accepted")))
	var flat = _edit(blank,hill+"Flatten a pad named Site in Main at (0, -10) to 4 meters with radius 11.\n"+DESIGN)
	check(flat.has("world"),str(flat.get("error","Level pad accepted")))

func _contracts():
	check(A.validate({}).is_empty(),"Minimal default specification")
	for bad in [false,[],{"style":42},{"floor_color":"abc"},{"trim_color":"#00f00Z"},{"roof_color":null},{"depth":NAN},{"width":INF},{"height":"3"},{"door_width":1.2},{"doors":[]},{"doors":["back","back"]},{"doors":"rear"},{"partition":"side"},{"windows":0},{"occlusion":"off"},{"roof":null},{"random":2},{"doors":["right"],"partition":"across","door_width":4,"width":6}]:
		check(not A.validate(bad).is_empty(),"Reject "+str(bad))
	var rotated = {"pos":[41,0],"yaw":45,"building":{"width":6,"depth":6}}
	check(not A.site_error(rotated,{},45).is_empty(),"Rotated footprint checks actual corners")
	rotated.yaw = 0
	check(A.site_error(rotated,{},45).is_empty(),"Same center fits unrotated")
	var variants = {}
	for style in A.STYLES:
		var prop = {"building":{"style":style}}
		var shell = A.model(prop)
		check(shell.find_children("*","MeshInstance3D",true,false).size()==3,"Three draw batches for "+style)
		var trim = shell.get_node("Trim")
		var count = trim.mesh.surface_get_array_len(0)
		variants[count] = true
		check(trim.get_meta("skip_finish",false) and not shell.get_node("Walls").has_meta("skip_finish"),"Wall finishes preserve trim")
		var sources = shell.find_children("*","OccluderInstance3D",true,false)
		check(sources.size()==1 and sources[0].occluder is ArrayOccluder3D and sources[0].occluder.get_vertices().size()>16,"Native wall occluder")
		var cut = A.model(prop,true)
		check(cut.get_node("Trim").get_aabb().end.y<=4.01 and trim.get_aabb().end.y>4.01,"Editor cutaway for "+style)
		check(cut.find_children("*","OccluderInstance3D",true,false).is_empty(),"No editor occluder")
		cut.free()
		shell.free()
	check(variants.size()==4,"Each style changes geometry")
	var disabled = A.model({"building":{"occlusion":false}})
	check(disabled.find_children("*","OccluderInstance3D",true,false).is_empty(),"Explicit occlusion opt-out")
	disabled.free()

func _hit(scene:Node3D,a:Vector3,b:Vector3)->bool:
	var query = PhysicsRayQueryParameters3D.create(a,b)
	return not scene.get_world_3d().direct_space_state.intersect_ray(query).is_empty()

func _physical():
	var scene = Node3D.new()
	root.add_child(scene)
	var surface = StaticBody3D.new()
	var slab = CollisionShape3D.new()
	var plane = BoxShape3D.new()
	plane.size = Vector3(100,0.2,100)
	slab.shape = plane
	slab.position.y = -0.1
	surface.add_child(slab)
	scene.add_child(surface)
	var prop = {"pos":[0,0],"building":{"partition":"across","doors":["front","back"]}}
	var shell = A.model(prop)
	scene.add_child(shell)
	var rotated = {"pos":[20,-2],"yaw":37,"building":{"partition":"along","doors":["left","front","right"]}}
	var second = A.model(rotated)
	second.position = Vector3(20,0,-2)
	second.rotation_degrees.y = 37
	scene.add_child(second)
	var player = CharacterBody3D.new()
	var shape = CollisionShape3D.new()
	var capsule = CapsuleShape3D.new()
	capsule.height = 1.82
	capsule.radius = 0.29
	shape.shape = capsule
	shape.position.y = 0.91
	player.add_child(shape)
	player.floor_snap_length = 0.12
	player.position = Vector3(0,0.03,6)
	scene.add_child(player)
	await physics_frame
	await physics_frame
	check(not _hit(scene,Vector3(0,1.7,6),Vector3(0,1.7,-6)),"Two entrances and an interior opening line up")
	check(_hit(scene,Vector3(0,2.9,6),Vector3(0,2.9,2)),"Visible lintel has collision")
	check(_hit(scene,Vector3(1.5,0.25,1),Vector3(1.5,0.25,-1)),"Partition has collision")
	check(_hit(scene,Vector3(0,1.5,2),Vector3(0,5,2)),"Ceiling has collision")
	check(not _hit(scene,Vector3(3.16,1.7,6),Vector3(3.16,1.7,2)),"Ray through actual window opening")
	check(_hit(scene,Vector3(3.16,0.75,6),Vector3(3.16,0.75,2)),"Sill is solid")
	for wall in A.walls(rotated):
		var center = Vector3(wall.pos[0],0.7,wall.pos[1])
		var normal = Vector3.BACK.rotated(Vector3.UP,deg_to_rad(wall.yaw))
		check(_hit(scene,center+normal*0.25,center-normal*0.25),"Rotated physics wall matches world navigation run")
	for tick in 140:
		player.velocity = Vector3(0,-0.35,-6)
		player.move_and_slide()
		await physics_frame
	check(player.position.z < -5.5 and player.is_on_floor(),"Player walks all the way through the building at "+str(player.position))
	player.position = Vector3(3.16,0.03,6)
	for tick in 45:
		player.velocity = Vector3(0,-0.35,-6)
		player.move_and_slide()
		await physics_frame
	check(player.position.z>4.3 and player.position.z<4.6,"Identical player cannot walk through a window")
	scene.free()

func _run():
	_contracts()
	_author()
	await _physical()
	print("Architecture · %d checks, %d failures"%[checks,failures])
	quit(int(failures>0))
