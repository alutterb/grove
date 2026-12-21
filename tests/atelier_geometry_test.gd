extends SceneTree
## Directly exercise the standard prop path used by both Editor and Game.
const Art=preload("res://runtime/art.gd")
const LOD=preload("res://runtime/lod.gd")
const Forge=preload("res://runtime/forge.gd")
const Atelier=preload("res://runtime/atelier.gd")
const Geometry=preload("res://addons/grove/geometry.gd")
const Store=preload("res://addons/grove/workspace.gd")
const English=preload("res://addons/grove/english.gd")
const Pack=preload("res://addons/grove/pack.gd")
var checks=0
var failures=0

func check(ok:bool,message:String):
	checks+=1
	if not ok:
		failures+=1
		printerr("FAILED: ",message)

func _initialize():call_deferred("_run")

func _run():
	var art=Art.new()
	for family in Atelier.FAMILIES:
		for seed_value in [0,1,2,3,4,5,6,7,65535]:
			var spec=Atelier.recipe(family,seed_value,"lagoon")
			var label="%s / %s"%[family,seed_value]
			var p={"kind":"box","mesh":spec,"lod":{"near":4,"far":16},"color":"#ffffff"}
			check(Forge.validate(spec)=="",label+" valid")
			var model=art.prop(p)
			var detail=LOD.budget(p)
			check(detail.size()==3 and 8192>=detail[0] and detail[0]>detail[1] and detail[1]>detail[2],label+" count and tiers")
			check(detail[0]==Geometry.triangles("props",p,{}),label+" high budget")
			var bodies=model.find_children("*","CollisionShape3D",true,false)
			check(bodies.size()==1 and bodies.front().shape.size.is_equal_approx(Forge.size_of(spec)),label+" one collision shape")
			var layers=["Solid","SolidMid","SolidFar"]
			for i in layers.size():
				var instance=model.get_node(layers[i])
				var mesh=instance.mesh
				check(mesh.get_faces().size()==detail[i]*3 and mesh.get_aabb().size.is_equal_approx(Forge.size_of(spec)),label+" actual geometry")
				check(mesh==Atelier.mesh(spec,2-i),label+" shared reference")
				if i>0:check(instance.visibility_range_begin>model.get_node(layers[i-1]).visibility_range_end,label+" no distance overlap")
			model.free()
	var recipe=Atelier.recipe("radios",11,"glacier")
	for key in ["size","profile","palette","seed","kind"]:
		var bad=recipe.duplicate(true)
		bad.erase(key)
		check(Forge.validate(bad)!="","Reject missing "+key)
	for edit in [{"seed":-1},{"seed":0.25},{"seed":65536},{"slot":-1},{"collection":"Nobody"},{"locked":2},{"inks":{"face":"#ffaaff"}},{"inks":{}}]:
		check(not Forge.validate(recipe.merged(edit,true)),"Custom asset "+str(edit))
	for edit in [{"kind":"a"},{"inks":{"light":"#zzzzzz"}},{"palette":null},{"palette":[]},{"size":[2,NAN,2]}]:
		check(Forge.validate(recipe.merged(edit,true))!="","Reject "+str(edit))
	var result=Store.apply(Store.blank(),English.plan("Create a radio named Echo at (0, 0) with seed 40\nLock the design of Echo",Store.blank()))
	if result.has("world"):
		var w=result.world
		var m=w.props.echo.mesh
		var hi=Atelier.mesh(m)
		var colored=m.merged({"inks":{"body":"#e41a4b"}},true)
		var other=Atelier.mesh(colored)
		check(hi!=other and hi.get_faces()==other.get_faces(),"Channel edits keep geometry and split resources")
		check(hi.surface_get_arrays(0)[Mesh.ARRAY_COLOR]!=other.surface_get_arrays(0)[Mesh.ARRAY_COLOR],"Channel colors reach the renderer")
		for op in [null,recipe,Forge.recipe("urn"),colored,m.merged({"locked":false,"seed":1},true)]:
			var attempt=Store.apply(w,{"ops":[{"op":"patch","table":"props","id":"echo","value":{"mesh":op}}]})
			check(attempt.get("error","").contains("Unlock"),"Protect locked design across raw patches")
		var packed="user://design-%s.pck"%Time.get_ticks_usec()
		var reason=Pack.build(w,packed)
		check(reason=="" and FileAccess.file_exists(packed),"Pack a standalone generated model "+reason)
		if FileAccess.file_exists(packed):DirAccess.remove_absolute(packed)
	else:check(false,result.error)
	print("Generated geometry · %d checks, %d failures"%[checks,failures])
	quit(int(failures>0))
