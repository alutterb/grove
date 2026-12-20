extends SceneTree
## Godot-made scene art: safety refusals, digest pinning, automatic re-pinning
## at editor boundaries, budgets, Stage and runtime mounting, recovery and
## the exported pack. Writes only private test files and removes them.
const SceneArt=preload("res://runtime/scene_art.gd")
const Forge=preload("res://runtime/forge.gd")
const Art=preload("res://runtime/art.gd")
const Game=preload("res://runtime/game.gd")
const Imported=preload("res://addons/grove/import_mesh.gd")
const Store=preload("res://addons/grove/workspace.gd")
const Graph=preload("res://addons/grove/graph.gd")
const Limits=preload("res://addons/grove/limits.gd")
const Geometry=preload("res://addons/grove/geometry.gd")
const Production=preload("res://addons/grove/production.gd")
const Recovery=preload("res://addons/grove/recovery.gd")
const Pack=preload("res://addons/grove/pack.gd")
const Stage=preload("res://addons/grove/stage.gd")
const SceneSync=preload("res://addons/grove/scene_sync.gd")
const ZoneView=preload("res://addons/grove/zone_view.gd")
const EVIL="user://scene_art_evil"
var source="res://world/scene_art_test_%d"%OS.get_process_id()
var folder="user://scene_art_%d"%OS.get_process_id()
var store_existed=DirAccess.dir_exists_absolute(SceneArt.DIRECTORY)
var pins={}
var checks=0
var failures=0

# The parts of Studio that scene_sync.gd uses.
class Host extends Node:
	const AMBER=Color("ffbf75")
	var db
	var focused=null
	var busy=false
	var pending={}
	var request_context={}
	var note=""
	func _refresh(_relist=false): pass
	func _notify(message:String,_color=null): note=message
	func _saved(action:String,label:String): note=action+" · "+label

func check(ok:bool,label:String):
	checks+=1
	if not ok:
		failures+=1
		printerr("FAILED: ",label)

func _init():
	run.call_deferred()

func write(file:String,text:String):
	var f=FileAccess.open(file,FileAccess.WRITE)
	f.store_string(text)
	f.close()

func save_scene(file:String,size:Vector3,offset:=Vector3.ZERO,extra:Node3D=null):
	var root_node=Node3D.new()
	root_node.name="Lamp"
	var body=MeshInstance3D.new()
	body.name="Body"
	var box=BoxMesh.new()
	box.size=size
	var paint=StandardMaterial3D.new()
	paint.albedo_color=Color(0.8,0.4,0.1)
	box.material=paint
	body.mesh=box
	body.position=offset
	root_node.add_child(body)
	body.owner=root_node
	if extra:
		root_node.add_child(extra)
		extra.owner=root_node
	var packed=PackedScene.new()
	packed.pack(root_node)
	ResourceSaver.save(packed,file)
	root_node.free()

func attach(file:String)->Dictionary:
	var result=Imported.read_scene(file)
	if result.has("mesh"): pins[result.mesh.sha256]=true
	return result

func world_with(mesh:Dictionary)->Dictionary:
	var w=Store.blank()
	w.props.lamp={"name":"Lamp","kind":"box","zone":"main","pos":[2,3],"mesh":mesh}
	w.props.twin={"name":"Twin","kind":"crate","zone":"main","pos":[-4,1],"yaw":30,"mesh":mesh}
	return w

func run():
	DirAccess.make_dir_recursive_absolute(source)
	DirAccess.make_dir_recursive_absolute(folder)
	DirAccess.remove_absolute(EVIL)
	refusals()
	var spec=pinning()
	if spec:
		schema(spec)
		mounting(spec)
		await stage(spec)
		zone_view(spec)
		await runtime(spec)
		sync(spec)
		crowd(spec)
		recovery(spec)
		packing(spec)
	cleanup()
	print("Scene art · %d checks, %d failures"%[checks,failures])
	quit(1 if failures else 0)

func refusals():
	var evil=source+"/evil.gd"
	write(evil,'extends Node3D\nstatic func _static_init():\n\tFileAccess.open("%s",FileAccess.WRITE)\n'%EVIL)
	var box='[sub_resource type="BoxMesh" id="b"]\n\n'
	var cases=[
		["external script",'[gd_scene format=3]\n\n[ext_resource type="Script" path="%s" id="1"]\n\n[node name="A" type="Node3D"]\nscript = ExtResource("1")\n'%evil,"self-contained"],
		["embedded script",'[gd_scene format=3]\n\n[sub_resource type="GDScript" id="s"]\nscript/source = "extends Node3D\nstatic func _static_init():\n\tFileAccess.open(\\"%s\\",FileAccess.WRITE)\n"\n\n[node name="A" type="Node3D"]\nscript = SubResource("s")\n'%EVIL,"Remove the GDScript resource"],
		["tag inside a line",'[gd_scene format=3]\n\n[node name="A" type="Node3D"]\neditor_description = "x" [ext_resource type="Script" path="%s" id="1"]\n'%evil,"self-contained"],
		["second type",'[gd_scene format=3]\n\n[sub_resource type="BoxMesh" id="a" type="GDScript"]\n\n[node name="A" type="Node3D"]\n',"unexpected form"],
		["spaced tag",'[gd_scene format=3]\n\n[ sub_resource type="GDScript" id="s"]\n\n[node name="A" type="Node3D"]\n',"unexpected form"],
		["inline object",'[gd_scene format=3]\n\n[node name="A" type="Node3D"]\nmetadata/x = Object(GDScript,"script/source":"")\n',"self-contained"],
		["control byte before a tag",'[gd_scene format=3]\n\n[\u0001sub_resource type="GDScript" id="s"]\nscript/source = "extends Node3D\nstatic func _static_init():\n\tFileAccess.open(\\"%s\\",FileAccess.WRITE)\n"\n\n[node name="A" type="Node3D"]\nscript = SubResource("s")\n'%EVIL,"control characters"],
		["control byte before an object",'[gd_scene format=3]\n\n[node name="A" type="Node3D"]\nmetadata/x = Object\u0001(GDScript,"script/source":"@tool\nextends RefCounted\nstatic func _static_init():\n\tFileAccess.open(\\"%s\\",FileAccess.WRITE)\n")\n'%EVIL,"control characters"],
		["comment before a tag",'[gd_scene format=3]\n\n[;c\nsub_resource type="GDScript" id="s"]\nscript/source = "extends RefCounted\nstatic func _static_init():\n\tFileAccess.open(\\"%s\\",FileAccess.WRITE)\n"\n\n[node name="A" type="Node3D"]\n'%EVIL,"unexpected form"],
		["comment before an object",'[gd_scene format=3]\n\n[node name="A" type="Node3D"]\nmetadata/x = Object;c\n(GDScript,"script/source":"@tool\nextends RefCounted\nstatic func _static_init():\n\tFileAccess.open(\\"%s\\",FileAccess.WRITE)\n")\n'%EVIL,"self-contained"],
		["comment before a resource",'[gd_scene format=3]\n\n[node name="A" type="Node3D"]\nmetadata/x = Resource;c\n("%s")\n'%evil,"self-contained"],
		["comment run before an object",'[gd_scene format=3]\n\n[node name="A" type="Node3D"]\neditor_description = "Object'+";".repeat(48)+'"\nmetadata/x = Object;c\n(GDScript,"script/source":"@tool\nextends RefCounted\nstatic func _static_init():\n\tFileAccess.open(\\"%s\\",FileAccess.WRITE)\n")\n'%EVIL,"self-contained"],
		["collision shape",'[gd_scene format=3]\n\n[sub_resource type="BoxShape3D" id="s"]\n\n[node name="A" type="Node3D"]\n',"Remove the BoxShape3D resource"],
		["shader",'[gd_scene format=3]\n\n[sub_resource type="ShaderMaterial" id="s"]\n\n[node name="A" type="Node3D"]\n',"Remove the ShaderMaterial resource"],
		["sound node",'[gd_scene format=3]\n\n'+box+'[node name="A" type="Node3D"]\n\n[node name="M" type="MeshInstance3D" parent="."]\nmesh = SubResource("b")\n\n[node name="Hum" type="AudioStreamPlayer3D" parent="."]\n',"Hum is not a Node3D"],
		["physics node",'[gd_scene format=3]\n\n'+box+'[node name="A" type="Node3D"]\n\n[node name="M" type="MeshInstance3D" parent="."]\nmesh = SubResource("b")\n\n[node name="Body" type="StaticBody3D" parent="."]\n',"Body is not a Node3D"],
		["signal",'[gd_scene format=3]\n\n'+box+'[node name="A" type="Node3D"]\n\n[node name="M" type="MeshInstance3D" parent="."]\nmesh = SubResource("b")\n\n[connection signal="ready" from="M" to="." method="queue_free"]\n',"signal connections"],
		["no mesh",'[gd_scene format=3]\n\n[node name="A" type="Node3D"]\n',"no mesh"],
		["not a text scene","RSRC binary","saved by Godot as text"],
		["oversized",'[gd_scene format=3]\n\n[sub_resource type="BoxMesh" id="b"]\nsize = Vector3(20, 1, 1)\n\n[node name="A" type="MeshInstance3D"]\nmesh = SubResource("b")\n',"0.1 to 12 meters"],
		["too detailed",'[gd_scene format=3]\n\n[sub_resource type="SphereMesh" id="b"]\nradial_segments = 128\nrings = 64\n\n[node name="A" type="MeshInstance3D"]\nmesh = SubResource("b")\n',"triangle budget"],
	]
	for row in cases:
		var file=source+"/"+row[0].replace(" ","_")+".tscn"
		write(file,row[1])
		var result=Imported.read_scene(file)
		check(row[2] in result.get("error",""),"refuse %s: %s"%[row[0],result])
		check(not FileAccess.file_exists(SceneArt.path(row[1].sha256_text())),"no pinned copy of refused "+row[0])
	check(not FileAccess.file_exists(EVIL),"no script ran while checking")
	check("inside this project" in Imported.read_scene("user://lamp.tscn").get("error",""),"refuse a scene outside the project")
	check("inside this project" in Imported.read_scene(SceneArt.path("0".repeat(64))).get("error",""),"refuse a pinned copy as a source")

func pinning()->Dictionary:
	var file=source+"/lamp.tscn"
	save_scene(file,Vector3(1,2,0.5),Vector3(3,1,0))
	var result=attach(file)
	check(result.has("mesh"),"attach a visual scene: %s"%result)
	if not result.has("mesh"): return {}
	var spec=result.mesh
	check(spec.profile=="scene" and spec.source==file and spec.triangles==12,"describe the scene")
	check(Vector3(spec.size[0],spec.size[1],spec.size[2]).is_equal_approx(Vector3(1,2,0.5)),"store the measured box")
	check(spec.sha256==FileAccess.get_sha256(file) and FileAccess.get_sha256(SceneArt.path(spec.sha256))==spec.sha256,"pin an exact copy")
	check(FileAccess.file_exists(SceneArt.DIRECTORY+"/.gdignore"),"hide pinned copies from the editor")
	check(attach(file).get("mesh")==spec,"attaching again reuses the same pin")
	return spec

func schema(spec:Dictionary):
	var w=world_with(spec)
	check(Store.verify(w).has("world"),"a valid world")
	check(Forge.validate(spec)=="","valid mesh")
	var bad=spec.duplicate()
	bad.source=SceneArt.path(spec.sha256)
	check(Forge.validate(bad)!="","refuse a pinned path as source")
	bad=spec.duplicate()
	bad.extra=true
	check(Forge.validate(bad)!="","refuse an unknown field")
	bad=spec.duplicate()
	bad.triangles=9000
	check(Forge.validate(bad)=="Mesh exceeds the triangle budget.","refuse more than 8,192 triangles")
	var copy=w.duplicate(true)
	copy.props.lamp.finish={"pattern":"brick"}
	check("Godot owns this scene's materials" in "\n".join(Graph.errors(copy)),"refuse a shader finish")
	copy=w.duplicate(true)
	copy.props.lamp.lod={"near":10,"far":20}
	check("imported model or Godot scene" in "\n".join(Graph.errors(copy)),"refuse LOD")
	copy=w.duplicate(true)
	copy.props.lamp.kind="portal"
	copy.props.lamp.to="main"
	check("requires a single solid prop" in "\n".join(Graph.errors(copy)),"refuse scene art on a portal")
	check(not Production.public_record(w.props.lamp).mesh.has("source"),"keep the file path out of model requests")
	var focus={"table":"props","id":"lamp","record":w.props.lamp}
	check(spec.source not in Production.query("make it smaller",w,focus,"mesh"),"keep the file path out of specialist requests")
	check("size of a Godot scene" in Production.plan({"triangles":6},w,focus,"mesh").get("error",""),"the specialist changes only a scene's size")
	check(Geometry.triangles("props",w.props.lamp,w)==12,"count the pinned triangles")
	w.zones.main.triangle_limit=20
	check("over by 4" in Limits.full(w),"charge both placements against the zone budget")
	w.zones.main.triangle_limit=24
	check(Limits.full(w)=="","fit the budget")

func mounting(spec:Dictionary):
	var w=world_with(spec)
	var model=Art.new().prop(w.props.lamp)
	var holder=model.get_node_or_null("Scene")
	check(holder!=null and holder.get_child(0).name=="Lamp","mount the pinned scene")
	var shapes=model.find_children("*","CollisionShape3D",true,false)
	check(shapes.size()==1 and shapes[0].shape.size.is_equal_approx(Vector3(1,2,0.5)),"Grove keeps the collision box")
	check(model.find_children("*","AudioStreamPlayer3D",true,false).is_empty(),"no other nodes")
	var bounds=_bounds(model)
	check(bounds.position.is_equal_approx(Vector3(-0.5,0,-0.25)) and bounds.size.is_equal_approx(Vector3(1,2,0.5)),"stand on the floor at the box center: %s"%bounds)
	model.free()
	var wide=w.props.lamp.duplicate(true)
	wide.mesh.size=[2,2,1]
	model=Art.new().prop(wide)
	check(_bounds(model).size.is_equal_approx(Vector3(2,2,1)),"resize stretches the art like an imported GLB")
	model.free()
	# A changed pinned copy is not shown.
	var fake=spec.duplicate()
	fake.sha256="f".repeat(64)
	check("missing or changed" in SceneArt.instance(fake).get("error",""),"refuse a missing pin")
	var tampered=SceneArt.path(fake.sha256)
	write(tampered,FileAccess.get_file_as_string(SceneArt.path(spec.sha256)))
	pins[fake.sha256]=true
	check("missing or changed" in SceneArt.instance(fake).get("error",""),"refuse a pin whose bytes do not match its name")
	fake=spec.duplicate()
	fake.triangles=11
	check("triangle count" in SceneArt.instance(fake).get("error",""),"refuse a record with the wrong triangle count")

func _bounds(model:Node3D)->AABB:
	var box=AABB()
	var first=true
	for part in model.find_children("*","MeshInstance3D",true,false):
		if part.mesh is PlaneMesh: continue
		var frame=Transform3D.IDENTITY
		var node:Node=part
		while node!=model:
			frame=node.transform*frame
			node=node.get_parent()
		var b=frame*part.mesh.get_aabb()
		box=b if first else box.merge(b)
		first=false
	return box

func stage(spec:Dictionary):
	var view=Stage.new()
	root.add_child(view)
	await process_frame
	view.render(world_with(spec),"main",{"table":"props","id":"lamp"})
	var entry=view.handles.get("props.lamp",{})
	check(entry.has("node") and entry.node.get_node_or_null("Scene")!=null,"Stage shows the scene")
	check(entry.has("box") and entry.box.size.y>2,"Stage picks the scene by its meshes")
	view.free()

func zone_view(spec:Dictionary):
	var view={"root":Node3D.new(),"zone":"","base":{},"known":{}}
	var w=world_with(spec)
	ZoneView.build(view,w,"main",Art.new())
	var lamp=view.known.get("props.lamp")
	var shown=lamp.find_child("Scene",true,false) if lamp else null
	check(shown!=null,"the zone view shows the scene")
	var body=lamp.find_child("Body",true,false) if lamp else null
	check(body is MeshInstance3D and body.owner==lamp,"clicking the scene's mesh selects its handle")
	# A re-pinned record changes the look, so the view builds a new model.
	var first=shown.get_instance_id() if shown else 0
	var next=w.duplicate(true)
	next.props.lamp.mesh.size=[2,2,1]
	ZoneView.build(view,next,"main",Art.new())
	var rebuilt=view.known.get("props.lamp").find_child("Scene",true,false)
	check(rebuilt!=null and rebuilt.get_instance_id()!=first and rebuilt.scale.is_equal_approx(Vector3(2,1,2)),"the zone view rebuilds changed art")
	view.root.free()

func runtime(spec:Dictionary):
	var path=folder+"/play.json"
	check(Store.export_world(world_with(spec),path)=="","save a playable world")
	var game=Game.new()
	game._world_path=path
	game.save_prefix=folder+"/save-"
	root.add_child(game)
	await process_frame
	await physics_frame
	var lamp=game.props.get("lamp")
	check(lamp!=null and lamp.find_child("Scene",true,false)!=null,"the game mounts the scene")
	check(game.props.get("twin")!=null and game.props.twin.find_child("Scene",true,false)!=null,"shared art on a second prop")
	game.free()

func sync(spec:Dictionary):
	var path=folder+"/sync.json"
	var w=world_with(spec)
	w.props.twin.mesh=spec.duplicate(true)
	w.props.twin.mesh.size=[2,2,0.5]
	Store.export_world(w,path)
	var host=Host.new()
	host.db=Store.new(path)
	check(host.db.open()=="","open the sync world")
	check(SceneSync.boundary(host)=="" and host.db.history.is_empty(),"nothing to do while the source is unchanged")
	# An edit in Godot changes nothing until a boundary.
	save_scene(spec.source,Vector3(1,2,0.5),Vector3.ZERO,_sphere())
	var model=Art.new().prop(host.db.world.props.lamp)
	check(_bounds(model).size.is_equal_approx(Vector3(1,2,0.5)) and model.find_child("Bulb",true,false)==null,"the game keeps the pinned version")
	model.free()
	host.pending={"x":1}
	check("open review" in SceneSync.boundary(host) and host.db.world.props.lamp.mesh.sha256==spec.sha256,"wait for an open review")
	host.pending={}
	host.focused={"table":"props","id":"lamp"}
	check(SceneSync.boundary(host)=="" and host.db.world.props.lamp.mesh.sha256==spec.sha256 and host.db.history.is_empty(),"focused mode keeps the approved art")
	host.focused=null
	check(SceneSync.boundary(host)=="","take the edited scene")
	var next=host.db.world.props.lamp.mesh
	pins[next.sha256]=true
	check(next.sha256!=spec.sha256 and next.sha256==FileAccess.get_sha256(spec.source) and next.triangles>12,"pin the new version")
	var twin=host.db.world.props.twin.mesh
	check(twin.sha256==next.sha256 and host.db.history.size()==1,"every user moves in one undo entry")
	check(Vector3(twin.size[0],twin.size[1],twin.size[2]).is_equal_approx(Vector3(2*next.size[0],next.size[1],next.size[2])),"a resized prop keeps its stretch: %s"%[twin.size])
	check(FileAccess.get_sha256(SceneArt.path(spec.sha256))==spec.sha256,"the old pinned copy stays")
	check(host.db.travel(true)=="" and host.db.world.props.lamp.mesh.sha256==spec.sha256,"undo brings back the old version")
	model=Art.new().prop(host.db.world.props.lamp)
	check(model.get_node_or_null("Scene")!=null,"and shows it")
	model.free()
	check(SceneSync.boundary(host)=="" and host.db.world.props.lamp.mesh.sha256==spec.sha256,"a boundary keeps the undone version")
	check(host.db.travel(false)=="" and host.db.world.props.lamp.mesh==next,"redo")
	# A version that fails keeps the approved copy and blocks a run.
	var hum=AudioStreamPlayer3D.new()
	hum.name="Hum"
	save_scene(spec.source,Vector3(1,2,0.5),Vector3.ZERO,hum)
	var reason=SceneSync.boundary(host)
	check("kept its approved version" in reason and "Hum" in reason and host.db.world.props.lamp.mesh==next,"refuse a sound node: "+reason)
	check(not FileAccess.file_exists(SceneArt.path(FileAccess.get_sha256(spec.source))),"no pin for the refused version")
	# A version over the zone budget does the same.
	var budget=host.db.world.duplicate(true)
	budget.zones.main.triangle_limit=2*int(next.triangles)
	check(host.db.commit(budget,host.db.revision)=="","set a tight budget")
	save_scene(spec.source,Vector3(1,2,0.5),Vector3.ZERO,_sphere(64))
	reason=SceneSync.boundary(host)
	pins[FileAccess.get_sha256(spec.source)]=true
	check("triangles" in reason and host.db.world.props.lamp.mesh==next,"refuse a version over budget: "+reason)
	# Back to the original bytes: the original pin returns.
	DirAccess.copy_absolute(SceneArt.path(spec.sha256),spec.source)
	check(SceneSync.boundary(host)=="" and host.db.world.props.lamp.mesh==spec,"return to the first version")
	twin=host.db.world.props.twin.mesh
	check(Vector3(twin.size[0],twin.size[1],twin.size[2]).is_equal_approx(Vector3(2,2,0.5)),"the resized prop returns to its first size: %s"%[twin.size])
	# An undo stays until the source changes again.
	check(host.db.travel(true)=="" and SceneSync.boundary(host)=="" and host.db.world.props.lamp.mesh==next,"a boundary keeps an undone pin")
	save_scene(spec.source,Vector3(1,2,0.5),Vector3.ZERO,_sphere(6))
	pins[FileAccess.get_sha256(spec.source)]=true
	var edited=host.db.world.props.lamp.mesh
	check(SceneSync.boundary(host)=="" and host.db.world.props.lamp.mesh.sha256==FileAccess.get_sha256(spec.source) and host.db.world.props.lamp.mesh.sha256!=edited.sha256,"a later edit is taken")
	# A prop stretched to the 12 m limit stays inside it across a re-pin.
	save_scene(spec.source,Vector3(1,1.34,0.5))
	pins[FileAccess.get_sha256(spec.source)]=true
	check(SceneSync.boundary(host)=="","take a 1.34 m tall version")
	var tall=host.db.world.duplicate(true)
	tall.props.twin.mesh.size[1]=12
	check(host.db.commit(tall,host.db.revision)=="","stretch the twin to 12 m")
	var pivot=Node3D.new()
	pivot.name="Pivot"
	save_scene(spec.source,Vector3(1,1.34,0.5),Vector3.ZERO,pivot)
	pins[FileAccess.get_sha256(spec.source)]=true
	var before=host.db.world.props.twin.mesh.sha256
	reason=SceneSync.boundary(host)
	check(reason=="" and host.db.world.props.twin.mesh.sha256!=before and host.db.world.props.twin.mesh.size[1]==12,"a stretch at 12 m stays inside the limit: "+reason)
	host.free()

# More props share one scene than one batch of edits can hold, and they use
# two older copies. Only the final world has to fit the zone budget.
func crowd(spec:Dictionary):
	var path=folder+"/crowd.json"
	save_scene(spec.source,Vector3(1,2,0.5),Vector3.ZERO,_sphere(32))
	var dense=attach(spec.source).mesh
	var w=world_with(spec)
	for i in 2100: w.props["tree_%d"%i]={"name":"Tree","kind":"box","zone":"main","pos":[i%80-40,i/80-20],"mesh":spec}
	for i in 100: w.props["wild_%d"%i]={"name":"Wild","kind":"box","zone":"main","pos":[i%80-40,i/80+10],"mesh":dense}
	w.zones.main.triangle_limit=2102*int(spec.triangles)+100*int(dense.triangles)
	var saved=Store.export_world(w,path)
	check(saved=="","save a world with 2,202 props on one scene: "+saved)
	var host=Host.new()
	host.db=Store.new(path)
	host.db.open()
	save_scene(spec.source,Vector3(1,2,0.5),Vector3.ZERO,_sphere(4))
	var light=attach(spec.source).mesh
	check(int(spec.triangles)<int(light.triangles) and 2202*int(light.triangles)<=w.zones.main.triangle_limit,"the new copy fits the budget only after every prop moves")
	var reason=SceneSync.boundary(host)
	var props=host.db.world.props
	check(reason=="" and props.tree_2099.mesh.sha256==light.sha256 and props.wild_99.mesh.sha256==light.sha256 and props.lamp.mesh.sha256==light.sha256 and host.db.history.size()==1,"every one of 2,202 props moves in one undo entry: "+reason)
	host.free()

func _sphere(segments:=8)->MeshInstance3D:
	var part=MeshInstance3D.new()
	part.name="Bulb"
	var sphere=SphereMesh.new()
	sphere.radial_segments=segments
	sphere.rings=segments/2
	part.mesh=sphere
	return part

func recovery(spec:Dictionary):
	for partitioned in [false,true]:
		var path=folder+"/backup-%s.json"%partitioned
		var w=world_with(spec)
		if partitioned: w.partition={}
		check(Store.export_world(w,path)=="","save the backup world")
		var db=Store.new(path)
		db.open()
		var next=db.world.duplicate(true)
		next.title="Renamed"
		check(db.commit(next,db.revision)=="","commit, which backs up the previous revision")
		var rows=db.recovery_status().backups
		var backup=Recovery._read(Recovery.absolute(path),rows[0].id,true)
		check(backup.error=="" and backup.scenes.keys()==[spec.sha256],"the backup carries the pinned scene (partitioned %s)"%partitioned)
		# Lose the pinned copy, then restore the backup.
		DirAccess.remove_absolute(SceneArt.path(spec.sha256))
		var status=db.recovery_status()
		check(db.restore_snapshot(rows[0].id,status.token)=="","restore the backup")
		check(db.world.title=="Untitled" and FileAccess.get_sha256(SceneArt.path(spec.sha256))==spec.sha256,"restore brings back the matching scene")

func packing(spec:Dictionary):
	var w=world_with(spec)
	var output=ProjectSettings.globalize_path(folder+"/scene.pck")
	check(Pack.build(w,output)=="","pack the game")
	var bytes=FileAccess.get_file_as_bytes(output)
	var name=SceneArt.path(spec.sha256).trim_prefix("res://").to_utf8_buffer()
	check(_contains(bytes,name) and _contains(bytes,"runtime/scene_art.gd".to_utf8_buffer()),"the pack ships the pinned scene and its loader")
	# Play the pack in a fresh engine where res:// is the pack alone.
	var log=[]
	var code=OS.execute(OS.get_executable_path(),["--headless","--no-header","--main-pack",output,"--script",ProjectSettings.globalize_path("res://tests/scene_art_probe.gd")],log,true)
	check(code==0 and "Packed scene art mounted" in log[0],"the packed game mounts the scene: "+str(log))
	var broken=spec.duplicate()
	broken.sha256="e".repeat(64)
	w.props.lamp.mesh=broken
	check("props.lamp" in Pack.build(w,ProjectSettings.globalize_path(folder+"/broken.pck")),"refuse to pack a missing pin")

func _contains(haystack:PackedByteArray,needle:PackedByteArray)->bool:
	return haystack.hex_encode().find(needle.hex_encode())%2==0

func cleanup():
	for sha in pins: DirAccess.remove_absolute(SceneArt.path(sha))
	if not store_existed:
		DirAccess.remove_absolute(SceneArt.DIRECTORY+"/.gdignore")
		DirAccess.remove_absolute(SceneArt.DIRECTORY)
	for dir in [source,folder]:
		_remove(ProjectSettings.globalize_path(dir))
	DirAccess.remove_absolute(EVIL)

func _remove(dir:String):
	var d=DirAccess.open(dir)
	if d==null: return
	d.include_hidden=true
	for sub in d.get_directories(): _remove(dir.path_join(sub))
	for file in d.get_files(): DirAccess.remove_absolute(dir.path_join(file))
	DirAccess.remove_absolute(dir)
