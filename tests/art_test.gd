extends SceneTree
## Headless model, rig and material smoke tests. Rendering is checked separately.
const Art = preload("res://runtime/art.gd")
const KINDS = "box crate rock tree lantern tower portal house fence sign console pickup sphere barrel bridge antenna cactus wall"
const MATERIALS = "wood stone brick metal rust cloth marble moss"

var checks = 0
var failures = 0
var art = Art.new()

func _check(result: bool, note: String) -> void:
	checks += 1
	if not result:
		push_error(note)
		failures += 1

func _initialize() -> void:
	_run.call_deferred()

func _has_geo(n: Node3D) -> bool:
	for part in n.find_children("*","MeshInstance3D",true,false):
		if part.mesh is ArrayMesh and part.mesh.get_surface_count()>0 and part.mesh.get_aabb().size.y > 0:
			return true
	return false

func _run() -> void:
	for style in ["empty","desert","industrial","oasis"]:
		var zone = Node3D.new()
		art.environment(zone,style,{"mood":"noir"})
		root.add_child(zone)
		_check(zone.find_children("*","WorldEnvironment",true,false).size()==1, style+" sky")
		_check(zone.find_children("*","StaticBody3D",true,false).size()==1, style+" ground collider")
		_check(_has_geo(zone)==(style!="empty"), style+" landscape visibility")
		zone.free()
	for kind in KINDS.split(" "):
		var node = art.prop({"kind":kind,"pos":[4,7],"yaw":10.0,"scale":3.0})
		_check(node.transform.is_equal_approx(Transform3D.IDENTITY),kind+" origin")
		_check(_has_geo(node),kind+" visible mesh")
		var solid = not node.find_children("*","StaticBody3D",true,false).is_empty()
		_check(solid==(kind not in ["portal","pickup"]),kind+" collision policy")
		node.free()
	var surfaces = {}
	for tex in MATERIALS.split(" "):
		var node = art.prop({"kind":"box","texture":tex})
		var body = node.find_children("*","MeshInstance3D",true,false).filter(func(o): return o.mesh is ArrayMesh)[0]
		var material = body.mesh.surface_get_material(0)
		_check(material.albedo_texture!=null and material.albedo_texture.get_width()==96,tex+" pattern")
		surfaces[material.albedo_texture.get_instance_id()] = tex
		node.free()
	_check(surfaces.size()==8,"Independent patterns")
	for kind in ["weapon","armor","heal","key","misc"]:
		var obj = art.prop({"kind":"pickup"},{"kind":kind})
		_check(_has_geo(obj),kind+" item geometry")
		obj.free()
	for actor in ["Mara Vale","Ivo Reed","Kora","Pearl","Lin"]:
		var model = art.actor({"name":actor})
		var head = model.get_node("Body/Head")
		var mouth = head.get_node("Mouth")
		art.animate(model,0.1,true,true)
		var speaking = mouth.scale.y
		var pose = model.get_node("LegR").rotation.x
		art.animate(model,1.274,false,false)
		_check(_has_geo(model) and speaking!=mouth.scale.y,actor+" speech pose")
		_check(pose!=model.get_node("LegR").rotation.x,actor+" gait")
		model.free()
	var drone = art.drone({})
	art.animate(drone,0.244,true,false)
	_check(_has_geo(drone) and drone.get_node("Rotorcraft/Fan1").rotation.y!=0.0,"Hover and rotor animation")
	drone.free()
	print("Art kit: %s checks, %s failed"%[checks,failures])
	quit(1 if failures else 0)
