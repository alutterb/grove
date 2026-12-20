extends SceneTree
## godot --headless --script tests/box_size_test.gd
const Art=preload("res://runtime/art.gd")
const Levels=preload("res://runtime/levels.gd")
const Forge=preload("res://runtime/forge.gd")
const Nav=preload("res://runtime/navigation.gd")
const Sweep=preload("res://runtime/floor_clearance.gd")
const Parts=preload("res://runtime/partitions.gd")
const State=preload("res://runtime/state.gd")
const Store=preload("res://addons/grove/workspace.gd")
const Geometry=preload("res://addons/grove/geometry.gd")
var art=Art.new()
var state=State.new()
var nav=Nav.new()
var sweep=Sweep.new()
var checks=0
var failures=0

func check(ok:bool,label:String):
	checks+=1
	if not ok:
		failures+=1
		push_error(label)

func prepare(p:Dictionary):
	var w=Store.blank()
	w.props.sample=Parts.project_prop(p)
	state.reset(w)
	nav.setup(state)
	sweep.setup(state,nav)

func dimensions():
	var p={"kind":"box","zone":"main","name":"Block","pos":[0,0]}
	for dims in [[],[0.15,0.15,0.15],[64,12,64],[8,3,0.5]]:
		if dims: p.box_size=dims
		var size=Vector3(dims[0],dims[1],dims[2]) if dims else Vector3.ONE
		for preview in [false,true]:
			var model=art.prop(p,{},preview)
			var collider=model.find_children("*","CollisionShape3D",true,false)[0]
			check(collider.shape.size==size and collider.position==Vector3.UP*size.y*0.5,"Floor-centered collision")
			var count=0
			for part in model.find_children("*","MeshInstance3D",true,false):
				if part.mesh is PlaneMesh: continue # Contact decal.
				var bounds=part.mesh.get_aabb()
				check(bounds.size.is_equal_approx(size) and bounds.get_center().is_equal_approx(collider.position),"Visible box matches collider")
				count+=part.mesh.get_faces().size()
			check(count==36 and Geometry.triangles("props",p,{})==12,"Box triangle budget is independent of size")
			model.free()
	p.yaw=90
	p.scale=2
	prepare(p)
	check(is_equal_approx(Nav.radius(p),Vector2(8,0.5).length()),"Scaled box remains resident across cell boundaries")
	var a=Vector2(-3,7)
	var b=Vector2(3,7)
	check(not nav.clear("main",a,b) and nav.clear("main",b,-a),"Ground routes respect rotation, width and depth")
	check(not sweep.clear("main",a,5.9,b,5.9) and sweep.clear("main",a,6.1,b,6.1),"Upper routes respect scaled height")
	p.elevation=4
	prepare(p)
	check(nav.clear("main",a,b) and sweep.clear("main",a,0,b,0),"Foot traffic below raised geometry")
	check(not sweep.clear("main",a,9.9,b,9.9),"Raised box blocks at its absolute height")
	p.elevation=-6
	prepare(p)
	check(nav.clear("main",a,b) and sweep.clear("main",a,0,b,0),"Fully buried box leaves flat ground open")
	p.elevation=-5.9
	prepare(p)
	check(not nav.clear("main",a,b) and not sweep.clear("main",a,0,b,0),"Low exposed edges remain solid")

func decorations():
	var p={"kind":"box","zone":"main","name":"Display","pos":[0,0],"mesh":Forge.recipe("column")}
	for solid in [true,false]:
		if not solid: p.solid=false
		var model=art.prop(p)
		check(model.has_node("Solid") and model.get_node("Solid").mesh!=null,"Decorative geometry remains visible")
		check(model.find_children("*","StaticBody3D",true,false).size()==int(solid),"Only solids allocate physics bodies")
		model.free()
		prepare(p)
		var a=Vector2(-3,0)
		check(nav.clear("main",a,-a)!=solid and sweep.clear("main",a,0,-a,0)!=solid,"Cold route blockers agree with physics")

func finishes():
	var p={"kind":"level","zone":"main","pos":[0,0],"elevation":0,"level":{"shape":"room","width":12,"depth":8,"rise":4}}
	for invalid in [{"wall_finish":"unknown"},{"floor_finish":null},{"wall_finish":1},{"shape":"deck","floor_finish":"metal"}]:
		check(Levels.validate(p.level.merged(invalid,true))!="","Reject invalid surface setting "+str(invalid))
	var base=art.prop(p)
	var shapes=base.find_children("*","CollisionShape3D",true,false).size()
	check(base.has_node("Surface") and not base.has_node("Floor"),"Unspecified surfaces retain the original batch")
	base.free()
	for i in Levels.FINISHES.size():
		p.level.floor_finish=Levels.FINISHES[i]
		p.level.wall_finish=Levels.FINISHES[(i+1)%Levels.FINISHES.size()]
		check(Levels.validate(p.level)=="","Room finishes validate")
		var model=art.prop(p)
		var floor_mat=model.get_node("Floor").get_active_material(0)
		var wall_mat=model.get_node("Wall").get_active_material(0)
		var surface=model.get_node("Floor").get_aabb().end.y
		check(surface>0 and surface<0.007,"Finished surface stays between ground and contact shadows")
		check(floor_mat!=wall_mat and floor_mat.uv1_triplanar and wall_mat.uv1_triplanar,"Separate local-space materials")
		check((floor_mat.albedo_texture==null)==(p.level.floor_finish=="plain"),"Floor texture "+p.level.floor_finish)
		check((wall_mat.albedo_texture==null)==(p.level.wall_finish=="plain"),"Wall texture "+p.level.wall_finish)
		var vertices=0
		for part in model.find_children("*","MeshInstance3D",true,false): vertices+=part.mesh.get_faces().size()
		check(Geometry.triangles("props",p,{})*3==vertices,"Finished surfaces respect geometry budgets")
		check(model.find_children("*","CollisionShape3D",true,false).size()==shapes,"Finishes preserve physical walls and openings")
		var preview=art.prop(p,{},true)
		check(preview.get_node("Floor").get_active_material(0)==floor_mat,"Preview reuses the game material")
		for side in Levels.SIDES:
			var wall=preview.get_node("Wall_"+side)
			check(wall.get_meta("face")==side and wall.get_active_material(0)==wall_mat,"Cutaway wall "+side)
		preview.free()
		model.free()

func _initialize():
	dimensions()
	decorations()
	finishes()
	print("Box sizes and room finishes · %d checks, %d failures"%[checks,failures])
	quit(1 if failures else 0)
