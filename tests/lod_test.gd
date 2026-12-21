extends SceneTree
## The headless suite checks real mesh arrays, physics, authoring and material
## binding. --render additionally requires an actual non-headless viewport.
const Forge=preload("res://runtime/forge.gd")
const LOD=preload("res://runtime/lod.gd")
const Finish=preload("res://runtime/finish.gd")
const Art=preload("res://runtime/art.gd")
const Store=preload("res://addons/grove/workspace.gd")
const English=preload("res://addons/grove/english.gd")
const Brief=preload("res://addons/grove/brief.gd")
const Graph=preload("res://addons/grove/graph.gd")
const SOURCE="""Add a fluted urn named Vessel at (0, 0).
Give Vessel 64 sides. Give Vessel 12 flutes. Twist Vessel by 75 degrees.
Finish Vessel with weathered copper.
When restored is true finish Vessel with polished jade marble.
Give Vessel detail distances of 8 and 24 meters.
Add a goal named Restore: use Vessel. When Restore is complete set restored true."""
const NAMES=["Solid","SolidMid","SolidFar"]
const COUNTS=[1920,960,480]
var checks=0
var failures=0

func expect(ok:bool,label:String):
	checks+=1
	if not ok:
		failures+=1
		printerr("FAILED: "+label)

func _init(): call_deferred("_run")

func edit(w:Dictionary,instruction:String,scope:Dictionary={}) -> Dictionary:
	var plan=English.plan(instruction,w,scope)
	return plan if plan.has("error") else Store.apply(w,plan)

func _authoring(w:Dictionary):
	var before=w.duplicate(true)
	var selected={"table":"props","id":"vessel"}
	var edited=edit(w,"Set the LOD distances of it to 12.5 and 30 meters",selected)
	expect(edited.get("world",{}).get("props",{}).get("vessel",{}).get("lod")=={"near":12.5,"far":30.0},"targeted threshold edit")
	edited=edit(w,"Reduce detail on Vessel at 5 m and 17 m")
	var limit=edit(w,"Reduce detail on Vessel at 1.12 m and 1.13 m")
	expect(edited.has("world") and edited.world.props.vessel.lod.near==5 and limit.has("world"),"natural distances including a one-centimeter gap")
	var clear=edit(w,"Disable LOD for Vessel")
	expect(clear.has("world") and not clear.world.props.vessel.has("lod"),"drop only the opt-in flag")
	if clear.has("world"):
		var copy=w.duplicate(true)
		copy.props.vessel.erase("lod")
		expect(clear.world==copy,"geometry, finish, goal and reference retained")
		var enabled=edit(copy,"Enable levels of detail for Vessel")
		expect(enabled.has("world") and enabled.world.props.vessel.lod==LOD.DEFAULT,"default thresholds")
		var plain=Art.new().prop(copy.props.vessel)
		expect(not plain.has_node("SolidMid") and not plain.has_meta("grove_lod") and plain.get_node("Solid").visibility_range_end==0,"legacy object unchanged")
		plain.free()
	for bad in ["Give Vessel detail distances of -1 and 3 meters", "Give Vessel detail distances of 2 and 2 meters", "Give Vessel detail distances of 2 and 1 meters", "Give Vessel detail distances of 1 and 2049 meters", "Give Vessel detail distances of 1 and 1.001 meters", "Clear mesh of Vessel", "Add a console named Screen at (2, 1)\nEnable LOD for Screen"]:
		expect(edit(w,bad).has("world"),"Keep "+bad)
	for bad in ["Enable LOD for Missing"]:
		expect(edit(w,bad).has("error"),"reject invalid edit "+bad)
	for cfg in [null,{"near":1},{"near":false,"far":20},{"near":1,"far":"2"},{"near":NAN,"far":50},{"near":INF,"far":INF},{"near":2,"far":20,"extra":1}]:
		var broken=w.duplicate(true)
		broken.props.vessel.lod=cfg
		expect(Graph.errors(broken).is_empty(),"graph keeps "+str(cfg))
	for mesh in [null,{},{"profile":"glb"},Forge.recipe("crystal")]:
		var doc=Store.blank()
		doc.props.custom={"mesh":mesh,"lod":LOD.DEFAULT}
		expect(Store.verify(doc).has("world"),"Keep LOD settings")
	expect(w==before,"edits never mutate author data")

func _profile_cases():
	for profile in Forge.PROFILES.keys()+["custom"]:
		var spec=Forge.recipe(profile)
		if profile=="custom": spec.points=[[0.75,0],[1.0,0.25],[0.4,0.7],[0.5,1]]
		spec.twist=-150
		spec.size=[1.3,2.14,0.6]
		for sides in [12,29,64]:
			spec.sides=sides
			spec.flutes=mini(16,floori(float(sides)/3))
			var p={"mesh":spec,"lod":{"near":3.5,"far":50.0}}
			var model=Forge.make(p)
			LOD.apply(model,p)
			var counts=LOD.budget(p)
			expect(counts.size()==3 and counts[0]>counts[1] and counts[1]>counts[2],"monotone budget "+profile)
			var valid=true
			for i in 3:
				var mesh=model.get_node(NAMES[i]).mesh
				var faces=mesh.get_faces()
				valid=valid and faces.size()==counts[i]*3 and mesh.get_aabb().size.is_equal_approx(Forge.size_of(spec))
				for t in range(0,faces.size(),3):
					var n=(faces[t+1]-faces[t]).cross(faces[t+2]-faces[t])
					if not n.is_finite() or n.length_squared()<1e-20: valid=false
				for t in mesh.surface_get_arrays(0)[Mesh.ARRAY_TANGENT]:
					if not is_finite(t): valid=false
			expect(valid,"actual render triangles, sizes and tangents "+profile)
			model.free()

func _physics_and_surfaces(p:Dictionary):
	var art=Art.new()
	var model=art.prop(p)
	var twin=art.prop(p)
	root.add_child(model)
	await physics_frame
	await physics_frame
	expect(model.get_meta("grove_lod",[])==COUNTS,"art integration")
	if not model.has_node("SolidFar"):
		model.free()
		twin.free()
		return
	var bodies=model.find_children("*","CollisionShape3D",true,false)
	expect(bodies.size()==1 and bodies[0].shape.size==Forge.size_of(p.mesh),"one unchanged collider")
	var hit=model.get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(Vector3(0,0.5,6),Vector3(0,0.5,-6)))
	expect(not hit.is_empty() and hit.collider==bodies[0].get_parent(),"one target for physics")
	var first=model.get_node("Solid").get_surface_override_material(0)
	var count=model.get_child_count()
	LOD.apply(model,p)
	expect(model.get_child_count()==count,"mount is idempotent")
	for i in 3:
		var node=model.get_node(NAMES[i])
		expect(first!=null and node.get_surface_override_material(0)==first,"material shared inside one instance")
		if i>0: expect(node.mesh==twin.get_node(NAMES[i]).mesh,"geometry shared for identical props")
		expect(node.visibility_range_end==[8.0,24.0,0.0][i] and node.visibility_range_begin==[0.0,LOD._next_distance(8),LOD._next_distance(24)][i],"native camera bands")
	Finish.apply(model,p.finish,{"restored":true})
	var updated=model.get_node("Solid").get_surface_override_material(0)
	expect(updated!=first and model.get_meta("grove_finish_spec").pattern=="marble","flag changes the near material")
	for name in NAMES:
		expect(model.get_node(name).get_surface_override_material(0)==updated,"conditional finish on "+name)
		expect(twin.get_node(name).get_surface_override_material(0)!=updated,"unrelated prop preserved")
	var again=model.get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(Vector3(0,0.5,6),Vector3(0,0.5,-6)))
	expect(not again.is_empty() and hit.collider==again.collider and hit.position.is_equal_approx(again.position),"same hit after finish swap")
	model.free()
	twin.free()
	await process_frame

func _render(p:Dictionary):
	if DisplayServer.get_name()=="headless":
		expect(false,"--render requires a drawing viewport")
		return
	var model=Forge.make(p)
	Finish.apply(model,p.finish)
	LOD.apply(model,p)
	root.add_child(model)
	var camera=Camera3D.new()
	root.add_child(camera)
	camera.current=true
	var center=model.get_node("Solid").mesh.get_aabb().get_center()
	for step in [[3.0,0],[8.0,0],[LOD._next_distance(8),1],[16.0,1],[24.0,1],[LOD._next_distance(24),2],[36.0,2],[23.0,1],[5.0,0]]:
		if step[0]==36.0: Finish.apply(model,p.finish,{"restored":true})
		camera.position=center+Vector3.BACK*step[0]
		for i in 6: await RenderingServer.frame_post_draw
		var objects=root.get_render_info(Viewport.RENDER_INFO_TYPE_VISIBLE,Viewport.RENDER_INFO_OBJECTS_IN_FRAME)
		var triangles=root.get_render_info(Viewport.RENDER_INFO_TYPE_VISIBLE,Viewport.RENDER_INFO_PRIMITIVES_IN_FRAME)
		print("Distance ",step[0]," m · ",objects," visible · ",triangles," triangles")
		expect(objects==1 and triangles==COUNTS[step[1]],"rendered one correct layer at "+str(step[0]))
	print("Renderer · ",RenderingServer.get_video_adapter_name())
	camera.free()
	model.free()
	for i in 12: await process_frame

func _run():
	var result=Brief.compile(SOURCE,Store.blank())
	expect(result.has("world"),result.get("error","brief"))
	if result.has("world"):
		var w=result.world
		var p=w.props.vessel
		expect(LOD.budget(p)==COUNTS,"measured triangle budget")
		_authoring(w)
		_profile_cases()
		await _physics_and_surfaces(p)
		if "--render" in OS.get_cmdline_user_args(): await _render(p)
	print("Mesh LOD · %d checks, %d failures · authored urn 1920 / 960 / 480 triangles" % [checks,failures])
	quit(int(failures>0))
