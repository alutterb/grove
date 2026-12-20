extends SceneTree
## Clock changes must be deterministic across paused frames, saves and zone changes.
const Art = preload("res://runtime/art.gd")
var art = Art.new()
var checks = 0
var failures = 0

func verify(result: bool, message: String) -> void:
	checks += 1
	if not result:
		failures += 1
		push_error(message)

func _initialize() -> void:
	run.call_deferred()

func check_clock(region: Node3D, style: String) -> void:
	var env: Environment = region.get_node("Landscape/Atmosphere").environment
	var sm: ShaderMaterial = env.sky.sky_material
	var sun: DirectionalLight3D = region.get_node("Landscape/Sun")
	var fill: DirectionalLight3D = region.get_node("Landscape/Fill")
	var original = sm.get_shader_parameter("horizon")
	verify(not sm.get_shader_parameter("clocked"),style+" defaults to stationary sun")
	art.set_time(region,720.0)
	var noon = sun.basis
	var day_ambient = env.ambient_light_energy
	var day_fog = env.fog_light_color
	verify(sm.get_shader_parameter("clocked"),style+" clock enabled")
	verify(sm.get_shader_parameter("horizon").is_equal_approx(original),style+" keeps theme at noon")
	verify(sun.basis.z.y>0.8 and sun.light_energy>0 and sm.get_shader_parameter("night")==0.0,style+" midday")
	art.set_time(region,0.0)
	var midnight = sun.basis
	var deep_sky = sm.get_shader_parameter("zenith")
	verify(noon.z.is_equal_approx(-midnight.z),style+" midnight sky")
	verify(sm.get_shader_parameter("night")==1.0 and is_zero_approx(sun.light_energy),style+" night stars and no sunlight")
	verify(fill.basis.z.y>0.8 and fill.light_energy>0 and env.ambient_light_energy>0,style+" moonlit objects remain visible")
	verify(env.ambient_light_energy<day_ambient and env.fog_light_color!=day_fog,style+" ambient and fog")
	art.set_time(region,1439.99)
	verify(sun.basis.z.distance_to(midnight.z)<0.0001,style+" midnight continuity")
	art.set_time(region,360.0)
	var dawn = sm.get_shader_parameter("horizon")
	verify(absf(sun.basis.z.y)<0.0001 and sun.basis.z.z<0,style+" eastern sunrise")
	art.set_time(region,1080.0)
	verify(absf(sun.basis.z.y)<0.0001 and sun.basis.z.z>0,style+" western sunset")
	verify(sm.get_shader_parameter("horizon")!=dawn,style+" dusk palette")
	art.set_time(region,1440.0*21)
	verify(midnight.is_equal_approx(sun.basis) and sm.get_shader_parameter("zenith")==deep_sky,style+" day wraparound")
	art.set_time(region,719.5)
	verify(not noon.is_equal_approx(sun.basis) and noon.z.distance_to(sun.basis.z)<0.003,style+" sub-minute updates")
	verify(sun.basis.z.is_equal_approx(sm.get_shader_parameter("sun_direction")),style+" sky and light alignment")
	art.set_time(region,720.0)
	verify(noon.is_equal_approx(sun.basis) and env.fog_light_color==day_fog,style+" restore noon")
	verify(sm.get_shader_parameter("horizon").is_equal_approx(original),style+" no cumulative palette drift")

func check_extent(region: Node3D, style: String, extent: float) -> void:
	var floors = region.find_children("*","CollisionShape3D",true,false)
	var width = extent*2
	verify(floors.size()==1 and floors[0].shape.size.x>width and floors[0].shape.size.z>width,style+" enlarged floor collision")
	var visual = region.find_children("*","MeshInstance3D",true,false).filter(func(node):return node.mesh is PlaneMesh)
	if style=="empty":
		verify(visual.is_empty(),style+" no visible ground")
	else:
		verify(visual.size()==1 and visual[0].mesh.size.x>width and visual[0].mesh.size.y>width,style+" enlarged visible ground")
	for label in ["Escarpments","Foundry","Hinterland","Canopy","Uplands"]:
		var part = region.get_node_or_null("Landscape/"+label)
		if not part: continue
		var mesh = part.get_child(0).mesh
		var closest = INF
		for index in mesh.get_surface_count():
			for vertex in mesh.surface_get_arrays(index)[Mesh.ARRAY_VERTEX]:
				closest = minf(closest,maxf(absf(vertex.x),absf(vertex.z)))
		verify(closest>=extent and is_finite(closest),"%s %s artwork must stay beyond %.1fm, nearest was %.2fm"%[style,label,extent,closest])

func run() -> void:
	for style in ["empty","desert","industrial","oasis"]:
		for extent in [46.0,1024.0]:
			var region = Node3D.new()
			art.environment(region,style,{"mood":"horror" if extent==46.0 else "dreamlike"},extent)
			root.add_child(region)
			check_extent(region,style,extent)
			check_clock(region,style)
			region.free()
	print("Daylight • %d checks, %d failures"%[checks,failures])
	quit(1 if failures else 0)
