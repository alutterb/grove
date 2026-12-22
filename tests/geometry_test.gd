extends SceneTree
## Compare authoring costs against triangles on actual runtime models.
const Geometry=preload("res://addons/grove/geometry.gd")
const Graph=preload("res://addons/grove/graph.gd")
const Reader=preload("res://addons/grove/import_mesh.gd")
const Art=preload("res://runtime/art.gd")
const Levels=preload("res://runtime/levels.gd")
const Architecture=preload("res://runtime/architecture.gd")
const Forge=preload("res://runtime/forge.gd")
const Rig=preload("res://runtime/rig.gd")
var art=Art.new()
var checks=0
var failures=0

func expect(ok:bool,reason:String):
	checks+=1
	if not ok:
		failures+=1
		printerr("FAILED: "+reason)

func _actual(table:String,obj:Dictionary,w:Dictionary)->int:
	var model:Node3D
	match table:
		"actors": model=art.actor(obj)
		"props": model=art.prop(obj,w.get("items",{}).get(obj.get("item",""),{}))
		"enemies": model=art.enemy(obj,w.get("items",{}))
	var total=0
	for node in model.find_children("*","MeshInstance3D",true,false):
		if node.mesh is PlaneMesh or node.visibility_range_begin>0: continue
		total+=node.mesh.get_faces().size()
	model.free()
	return floori(total/3.0)

func _compare(table:String,obj:Dictionary,w:Dictionary={}):
	var expected=_actual(table,obj,w)
	var cost=Geometry.triangles(table,obj,w)
	expect(expected>0 and cost==expected,"%s %s costs %d, mesh has %d"%[table,str(obj).left(130),cost,expected])

func _props():
	for kind in Graph.KINDS:
		if kind in ["building","pickup","level"]: continue
		_compare("props",{"kind":kind,"texture":"stone","scale":1.5})
	for kind in Graph.ITEM_KINDS:
		_compare("props",{"kind":"pickup","item":"test"},{"items":{"test":{"kind":kind}}})
	var file=Reader.read_glb("res://examples/assets/Armillary.glb","Grove · included original Armillary")
	expect(file.has("mesh"),"load original static GLB")
	if file.has("mesh"): _compare("props",{"kind":"box","mesh":file.mesh})
	for kind in Forge.PROFILES:
		var spec=Forge.recipe(kind)
		spec.twist=157
		spec.sides=41
		_compare("props",{"kind":"box","mesh":spec,"lod":{"near":5,"far":20}})
	for style in Architecture.STYLES:
		for shape in Levels.SHAPES:
			for full in [true,false]:
				var cfg={"shape":shape,"width":11.9,"depth":15.3,"rise":5.7,"style":style,
					"doors":["right","back","left"],"windows":full,"roof":full,"rails":full}
				_compare("props",{"kind":"level","level":cfg,"elevation":-1})
		for roof in [true,false]:
			for partition in ["none","along","across"]:
				var cfg={"style":style,"width":15.97,"depth":18.45,"height":5.1,"windows":partition!="along",
					"doors":["back","right"],"partition":partition,"roof":roof}
				_compare("props",{"kind":"building","building":cfg})
	for i in Geometry.BUILDING_CACHE_LIMIT+4:
		Geometry.triangles("props",{"kind":"building","building":{"width":7+i*0.1}},{})
	expect(Geometry._buildings.size()<=Geometry.BUILDING_CACHE_LIMIT,"bounded building cache")
	_compare("props",{"kind":"building","building":{}})

func _figures():
	_compare("enemies",{"color":"#ff4422"})
	_compare("enemies",{"kind":"actor","name":"Guard"})
	_compare("enemies",{"name":"Stalker","rig":{"body":"tall","style":"pilot","detail":"simple"}})
	_compare("enemies",{"kind":"crate","texture":"rust"})
	_compare("enemies",{"mesh":Forge.recipe("vase")})
	for actor_name in ["A","B","C","D","E"]:
		_compare("actors",{"name":actor_name})
	for style in Rig.ENUM.style:
		for detail in Rig.ENUM.detail:
			var cfg={"style":style,"detail":detail}
			_compare("actors",{"name":"Test","rig":cfg})
			for item in Rig.SLOTS:
				for socket in Rig.SLOTS[item]:
					cfg.accessory={"item":item,"socket":socket,"color":"#22ff88"}
					_compare("actors",{"name":"Test","rig":cfg})
					var revised=cfg.duplicate(true)
					revised.merge({"body":"compact","width":1.23,"leg_ratio":0.93,"height":1.7})
					_compare("actors",{"name":"Edited","rig":revised})

func _totals():
	var w={"zones":{"north":{},"south":{},"empty":{}},"props":{},"actors":{},"enemies":{}}
	expect(Geometry.report(w)=={"total":0,"zones":{"north":0,"south":0,"empty":0},"objects":{},"largest":""},"empty sky")
	w.props={"y":{"zone":"north","kind":"box"},"x":{"zone":"north","kind":"box"}}
	var r=Geometry.report(w)
	expect(r.total==24 and r.largest=="props.x" and r.zones.north==24,"per-instance costs and stable tie by ID")
	w.props.y.mesh=Forge.recipe("column")
	w.props.y.zone="south"
	w.actors.x={"zone":"north","name":"X","rig":{"style":"pilot","detail":"simple"}}
	w.enemies.x={"zone":"north","name":"X"}
	var before=w.duplicate(true)
	r=Geometry.report(w)
	var north=12+_actual("actors",w.actors.x,w)+_actual("enemies",w.enemies.x,w)
	var south=_actual("props",w.props.y,w)
	expect(r.total==north+south and r.zones=={"north":north,"south":south,"empty":0},"revised mixed-zone totals")
	expect(r.objects.size()==4 and r.objects["props.x"]==12 and r.objects["props.y"]==south,"table-qualified keys")
	expect(r.objects[r.largest]==r.objects.values().max(),"largest instance")
	r.objects.clear()
	expect(Geometry.summary(w)==r and w==before,"summary agrees and doesn't edit the world")
	var many={"props":{},"zones":{"a":{}}}
	for i in 20000:
		many.props["p"+str(i)]={"zone":"a","kind":"box","name":"Piece "+str(i)}
	var sum=Geometry.summary(many)
	expect(sum.total==240000 and sum.zones.a==240000 and sum.objects.is_empty(),"20,000 instances without per-object report")

func _init():
	_props()
	_figures()
	_totals()
	print("Geometry: %d checks, %d failures"%[checks,failures])
	quit(1 if failures else 0)
