extends SceneTree
## godot --headless --script tests/furniture_test.gd
const Furniture=preload("res://addons/grove/furniture.gd")
const Atelier=preload("res://runtime/atelier.gd")
const Forge=preload("res://runtime/forge.gd")
const Art=preload("res://runtime/art.gd")
const W=preload("res://addons/grove/workspace.gd")
const English=preload("res://addons/grove/english.gd")
var checks=0
var failures=0

func check(ok:bool,label:String)->bool:
	checks+=1
	if not ok:
		failures+=1
		printerr("FAILED: ",label)
	return ok

func catalogue()->Dictionary:
	var w=W.blank()
	var art=Art.new()
	var i=0
	for kind in Furniture.SIZES:
		var p=Furniture.make(kind)
		var err=Atelier.validate(p.mesh)
		if not check(err.is_empty(),kind+" · "+err):continue
		p.merge({"zone":"main","name":kind.capitalize(),"pos":[(i%5-2)*3,floori(i/5.0)*3-4]})
		i+=1
		w.props[kind]=p
		check(p.mesh.design.parts.size()>1 and not p.mesh.locked,kind+" editable parts")
		check(p.mesh.inks.has_all(Atelier.CHANNELS),kind+" palette")
		var cost=0
		for level in 3:
			var mesh=Atelier.mesh(p.mesh,level)
			var bounds=mesh.get_aabb()
			var faces=mesh.get_faces().size()
			check((bounds.size*p.get("scale",1)).is_equal_approx(Furniture.SIZES[kind]),kind+" physical size")
			check(is_zero_approx(bounds.position.y),kind+" grounded")
			check(mesh.get_surface_count()==1 and faces==Atelier.count(p.mesh,level)*3,kind+" budget")
			check(faces>=cost,kind+" progressive detail")
			cost=faces
		var node=art.prop(p)
		var shapes=node.find_children("*","CollisionShape3D",true,false)
		if kind=="rug":
			check(shapes.is_empty() and not p.solid,"Nonblocking rug")
		else:
			check(shapes.size()==1 and shapes[0].shape is ConcavePolygonShape3D,kind+" fitted collider")
			check(Atelier.collision_faces(p.mesh).size()==Atelier.count(p.mesh,0)*3,kind+" stable collision detail")
		node.free()
	w.props.second=Furniture.make("chair")
	w.props.second.merge({"zone":"main","name":"Second chair","pos":[0,-8]})
	w.props.scope=Furniture.custom("Microscope",Vector3(.3,.5,.4))
	w.props.scope.merge({"zone":"main","name":"Microscope","pos":[3,-8]})
	check(w.props.scope.mesh.design.title=="Microscope (placeholder)","Unmodeled items stay explicit")
	var reopened=W.parse(W.encode(w))
	var result=W.verify(reopened)
	check(result.has("world"),"Round trip · "+result.get("error",""))
	return result.get("world",{})

func selected_edits(w:Dictionary):
	var scope={"table":"props","id":"chair","single_object":true}
	var before=W.encode(w)
	var paint=W.apply(w,English.plan("Color it teal.",w,scope))
	if check(paint.has("world"),"Recolor selected item · "+paint.get("error","")):
		var original=Forge.solid_mesh(w.props.chair)
		var recolored=Forge.solid_mesh(paint.world.props.chair)
		check(original.surface_get_arrays(0)[Mesh.ARRAY_COLOR]!=recolored.surface_get_arrays(0)[Mesh.ARRAY_COLOR],"Visible color change")
		check(paint.world.props.second==w.props.second,"Recolor one instance")
	var request="""Set the trim color of it to #124578.
Apply oak material to the body of it.
Apply leather material to part Cushion of it.
Move part Cushion of it by (0, 0.01, 0)."""
	var result=W.apply(w,English.plan(request,w,scope))
	if not check(result.has("world"),"Edit selected item · "+result.get("error","")):return
	var changed=result.world.props.chair.mesh
	check(changed.design.parts[1].name=="Cushion" and is_equal_approx(changed.design.parts[1].at[1],.488),"Move one part")
	check(changed.inks.trim=="#124578","Palette edit")
	check(changed.surfaces.has_all(["body","part:cushion"]),"Channel and part coatings")
	check(Atelier.mesh(changed).get_surface_count()==3,"Palette, oak and leather share one assembled object")
	check(result.world.props.second==w.props.second and W.encode(w)==before,"Sibling and source unchanged")
	check(W.verify(W.parse(W.encode(result.world))).has("world"),"Reopen material and part changes")

func custom_edit(w:Dictionary):
	var scope={"table":"props","id":"scope","single_object":true}
	var request="Add a trim rod named Lens to it from (0, 0.4, 0) to (0, 0.7, 0.3) with radius 0.08."
	var result=W.apply(w,English.plan(request,w,scope))
	if not check(result.has("world"),"Extend a custom item · "+result.get("error","")):return
	var edited=result.world.props.scope
	check(edited.name==w.props.scope.name and edited.mesh.design.parts.size()==2,"Preserve custom item as geometry changes")

func _initialize():
	check(Furniture.make("unknown").is_empty(),"Unknown furniture has no implicit model")
	check(Furniture.custom("").is_empty() and Furniture.custom("Zero",Vector3.ZERO).is_empty(),"Invalid placeholders")
	var w=catalogue()
	if not w.is_empty():
		selected_edits(w)
		custom_edit(w)
	print("Furniture · %d checks, %d failures"%[checks,failures])
	quit(int(failures>0))
