extends SceneTree
## Lighting and backdrop regression checks for all four environment presets.
const Art = preload("res://runtime/art.gd")
var checks = 0
var failed = 0

func verify(test:bool, label:String):
	checks += 1
	if not test:
		failed += 1
		push_error(label)

func _initialize():
	call_deferred("run")

func run():
	var art = Art.new()
	var parts = ["Escarpments","Foundry","Uplands","Canopy","Wildflowers","Hinterland","Scree"]
	var styles = {
		"empty":[],
		"oasis":["Uplands","Canopy","Wildflowers"],
		"industrial":["Foundry","Hinterland","Scree"],
		"desert":["Escarpments","Hinterland","Scree"]
	}
	for style in styles:
		var zone = Node3D.new()
		art.environment(zone,style,{"mood":"dreamlike"})
		root.add_child(zone)
		var backdrop = zone.get_node("Landscape")
		for label in parts:
			verify(backdrop.has_node(label)==(label in styles[style]),style+" scenery "+label)
		var colliders = zone.find_children("*","CollisionShape3D",true,false)
		verify(colliders.size()==1,style+" must keep a single flat floor")
		var ground = colliders[0]
		verify(ground.shape is BoxShape3D and ground.shape.size==Vector3(166,.4,166) and is_zero_approx(ground.position.y+.2),style+" unchanged floor height")
		var light = zone.find_children("*","WorldEnvironment",true,false)[0]
		verify(light.environment.sky.sky_material.get_shader_parameter("meadow")== (style=="oasis"),style+" sky")
		var planes = zone.find_children("*","MeshInstance3D",true,false).filter(func(n): return n.mesh is PlaneMesh)
		verify(planes.size()==(0 if style=="empty" else 1),style+" floor visibility")
		if style!="empty":
			var ground_shader = planes[0].mesh.material
			verify(ground_shader.get_shader_parameter("paving")== (style=="industrial"),style+" paving")
			verify(ground_shader.get_shader_parameter("meadow")== (style=="oasis"),style+" footpath")
		for tag in ["Uplands","Foundry"]:
			if not backdrop.has_node(tag): continue
			var mesh = backdrop.get_node(tag).get_child(0).mesh
			var vertices = mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
			var outside = vertices.size()>0
			for v in vertices:
				if maxf(absf(v.x),absf(v.z)) < 45.0: outside=false
			verify(outside,tag+" scenery stays outside the playable square")
		zone.free()
	print("Landscape • %d checks across 4 styles, %d failures" % [checks,failed])
	quit(1 if failed else 0)
