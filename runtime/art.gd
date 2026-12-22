@tool
extends RefCounted

# Grove • original, data-driven mesh kit. Each rigid section is baked
# into one mesh with a surface per material. No PrimitiveMesh nodes per detail.
const LOD = preload("res://runtime/lod.gd")
const Playable = preload("res://runtime/playable.gd")
const Terrain = preload("res://runtime/terrain.gd")
const Levels=preload("res://runtime/levels.gd")
const Architecture = preload("res://runtime/architecture.gd")
var forge = preload("res://runtime/forge.gd")
var finish = preload("res://runtime/finish.gd")
var rig = preload("res://runtime/rig.gd")
const SKY = preload("res://runtime/art_sky.gdshader")
const SOIL = preload("res://runtime/art_soil.gdshader")
const SKY_COLORS = ["horizon","high_air","zenith","cloud","disk"]
# Horizon, middle sky, zenith, clouds, solar disk, ambient, sunlight, fog.
const MIDNIGHT = [Color("3f4b80"), Color("111b46"), Color("060923"), Color("293863"), Color("ffdfc4"), Color("849ee2"), Color("e28e7b"), Color("2f3c6f")]
const DAWN = [Color("ffaf77"), Color("857bbc"), Color("302e66"), Color("ffbeb3"), Color("ffe497"), Color("d3badd"), Color("ffab73"), Color("eb927e")]
const DUSK = [Color("ff8660"), Color("8f5896"), Color("292b68"), Color("fc947f"), Color("ffda82"), Color("ce9ccc"), Color("ff8b56"), Color("d77772")]
const INK = Color("242737")
const COAL = Color("353849")
const IRON = Color("495063")
const MINT = Color("73dbca")
const TEAL = Color("267875")
const RUST = Color("ae4d30")
const GOLD = Color("efa93d")
const LIGHT = Color("ffdf8b")
const FLAME = Color("ff6444")
const CREAM = Color("f5ddae")
const WOOD = Color("935037")
const BRASS = Color("d6803c")
const ICE = Color("99b3bd")
const UP = Vector3.UP
const X = Vector3.RIGHT
const Z = Vector3.BACK

var _batches: Dictionary = {}
var _materials: Dictionary = {}
var _shade_material: StandardMaterial3D

# Soft baked contact occlusion survives low shadow-map resolutions.
func _contact(parent: Node3D, width: float, depth: float) -> void:
	if _shade_material==null:
		var gradient = Gradient.new()
		gradient.offsets = PackedFloat32Array([0.0,0.42,0.7,1.0])
		gradient.colors = PackedColorArray([Color(0.093,0.051,0.098,0.62),Color(0.093,0.051,0.098,0.4),Color(0.093,0.051,0.098,0.12),Color(0.093,0.051,0.098,0.0)])
		var texture = GradientTexture2D.new()
		texture.gradient = gradient
		texture.fill = GradientTexture2D.FILL_RADIAL
		texture.fill_from = Vector2(0.5,0.5)
		texture.fill_to = Vector2(0.5,1.0)
		_shade_material = StandardMaterial3D.new()
		_shade_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_shade_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_shade_material.albedo_texture = texture
	var disc = PlaneMesh.new()
	disc.size = Vector2(width,depth)
	disc.material = _shade_material
	var shadow = _mesh(parent,disc)
	shadow.position.y = 0.007
	shadow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

func _part(parent: Node, label: String, center: Vector3 = Vector3.ZERO) -> Node3D:
	var node = Node3D.new()
	node.name = label
	parent.add_child(node)
	node.position = center
	return node

func _mesh(parent: Node, mesh: Mesh) -> MeshInstance3D:
	var instance = MeshInstance3D.new()
	instance.mesh = mesh
	parent.add_child(instance)
	return instance

func _solid(root: Node3D, pos: Vector3, size: Vector3) -> void:
	var body = StaticBody3D.new()
	var shape = CollisionShape3D.new()
	var box = BoxShape3D.new()
	box.size = size
	shape.shape = box
	shape.position = pos
	body.add_child(shape)
	root.add_child(body)

func _pattern(style: String) -> Texture2D:
	var im = Image.create(96,96,false,Image.FORMAT_RGB8)
	var dice = RandomNumberGenerator.new()
	dice.seed = hash(style)
	for y in 96:
		for x in 96:
			var u = x * TAU / 96.0
			var v = y * TAU / 96.0
			var g = dice.randf()
			var wave = sin(u*2+sin(3*v)) + cos(v*3+sin(4*u)) + 0.6*cos(5*u-4*v)
			var c = Color.WHITE
			match style:
				"metal":
					c = Color("adb9c0").lerp(Color.WHITE,0.51+0.2*g+0.2*sin(v*28))
					if x<2 or y<2: c *= 0.55
					if (x%80-8)**2+(y%80-8)**2 < 9: c *= 0.45
				"wood":
					var vein = sin(v*14+wave*1.3)
					c = Color("93512c").lerp(Color("ffeabd"),0.58+vein*0.22+sin(v*33+wave)*0.1)
					if y%24<2: c *= 0.48
				"rust":
					c = Color("fbdbac").lerp(Color("813524"),smoothstep(-0.3,1.3,wave+g*0.75))
					if g>0.96: c *= 0.6
				"brick":
					var col = (x+int(y/16.0)%2*16)%32
					c = Color("ab402d").lerp(Color("f2956d"),0.5+wave*0.15)
					if col<2 or y%16<2: c = Color("d9c0a7")
				"cloth":
					c = Color.WHITE*(0.68+0.1*(x%2)+0.07*(y%2)+0.05*sin(u+v*5))
				"stone":
					c = Color("7e7976").lerp(Color("dddcd0"),0.4+0.2*wave)
					if abs(wave*0.76+g*0.09)<0.075: c *= 0.58
				"marble":
					c = Color("686979").lerp(Color("fff3e4"),smoothstep(0.0,0.26,abs(sin(2*u+v+wave))))
				"moss":
					c = Color("364537").lerp(Color("b7cd5e"),smoothstep(-1.3,1.4,wave+g))
			c *= 0.91+g*0.09
			im.set_pixel(x,y,c)
	im.generate_mipmaps()
	return ImageTexture.create_from_image(im)

func _paint(style: String) -> StandardMaterial3D:
	if _materials.has(style):
		return _materials[style]
	var mat = StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.vertex_color_is_srgb = true
	mat.roughness = 0.92
	match style:
		"light":
			mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		"plain", "":
			pass
		_:
			mat.albedo_texture = _pattern(style)
			if style == "metal":
				mat.metallic = 0.31
				mat.roughness = 0.49
			if style == "marble":
				mat.roughness = 0.36
	_materials[style] = mat
	return mat

# Project in the room's local space so seams continue across window bays
# and courses of masonry stay aligned when the whole room is rotated.
func _room_paint(style:String) -> StandardMaterial3D:
	var key="room:"+style
	if not _materials.has(key):
		var mat:StandardMaterial3D=_paint(style).duplicate()
		mat.uv1_triplanar=true
		mat.uv1_scale=Vector3.ONE*0.75
		_materials[key]=mat
	return _materials[key]

func _batch(n: Node3D, style: String) -> SurfaceTool:
	if not _batches.has(n):
		_batches[n] = {}
	if not _batches[n].has(style):
		var batch = SurfaceTool.new()
		batch.begin(Mesh.PRIMITIVE_TRIANGLES)
		batch.set_material(_paint(style))
		_batches[n][style] = batch
	return _batches[n][style]

func _finish(root: Node3D) -> Node3D:
	for part in _batches:
		var mesh = ArrayMesh.new()
		for style in _batches[part]:
			var batch: SurfaceTool = _batches[part][style]
			batch.index()
			batch.commit(mesh)
		_mesh(part,mesh)
	_batches.clear()
	return root

func _vertex(batch: SurfaceTool, p: Vector3, x: float, y: float) -> void:
	batch.set_uv(Vector2(x,y))
	batch.add_vertex(p)

func _quad(n: Node3D, a: Vector3, b: Vector3, c: Vector3, d: Vector3, color: Color, style: String = "") -> void:
	var batch = _batch(n,style)
	var normal = (d-b).cross(c-a).normalized()
	var w = maxf((a.distance_to(d)+b.distance_to(c))*0.5,0.1)
	var h = maxf(a.distance_to(b),0.1)
	batch.set_normal(normal)
	batch.set_color(color)
	if not a.is_equal_approx(b) and not b.is_equal_approx(c):
		_vertex(batch,a,0,h)
		_vertex(batch,b,0,0)
		_vertex(batch,c,w,0)
	if not a.is_equal_approx(d) and not c.is_equal_approx(d):
		_vertex(batch,a,0,h)
		_vertex(batch,c,w,0)
		_vertex(batch,d,w,h)

func _box(n: Node3D, center: Vector3, size: Vector3, color: Color, style: String = "", frame: Basis = Basis.IDENTITY) -> void:
	var x = frame.x*size.x*0.5
	var y = frame.y*size.y*0.5
	var z = frame.z*size.z*0.5
	_quad(n,center-x-y+z,center-x+y+z,center+x+y+z,center+x-y+z,color,style)
	_quad(n,center+x-y-z,center+x+y-z,center-x+y-z,center-x-y-z,color,style)
	_quad(n,center+x-y+z,center+x+y+z,center+x+y-z,center+x-y-z,color,style)
	_quad(n,center-x-y-z,center-x+y-z,center-x+y+z,center-x-y+z,color,style)
	_quad(n,center-x+y+z,center-x+y-z,center+x+y-z,center+x+y+z,color,style)
	_quad(n,center+x-y+z,center+x-y-z,center-x-y-z,center-x-y+z,color,style)

func _rod(n: Node3D, a: Vector3, b: Vector3, width: float, color: Color, style: String = "") -> void:
	if a.is_equal_approx(b): return
	var frame = Basis(Quaternion(UP,(b-a).normalized()))
	_box(n,(a+b)*0.5,Vector3(width,a.distance_to(b),width),color,style,frame)

# A loft of elliptical rings. Each profile is Vector4(height, x radius, z radius, forward shift).
func _loft(n: Node3D, center: Vector3, rings: Array, color: Color, sides: int = 9, style: String = "", frame: Basis = Basis.IDENTITY) -> void:
	var prev = []
	for j in rings.size():
		var r: Vector4 = rings[j]
		var pts = []
		for i in sides:
			var a = (i-0.5)*TAU/sides
			pts.append(center+frame*Vector3(r.y*sin(a),r.x,r.z*cos(a)+r.w))
		for i in sides:
			var k = (i+1)%sides
			if j>0: _quad(n,prev[i],pts[i],pts[k],prev[k],color,style)
			if j==0 or j==rings.size()-1:
				var p = center+frame*Vector3(0,r.x,r.w)
				if j==0: _quad(n,p,pts[i],pts[k],p,color,style)
				else: _quad(n,p,pts[k],pts[i],p,color,style)
		prev = pts

func _tube(n: Node3D, p: Vector3, r: float, height: float, color: Color, sides: int = 10, end: float = -1.0, style: String = "", frame: Basis = Basis.IDENTITY) -> void:
	if end<0: end = r
	_loft(n,p,[Vector4(-height*0.5,r,r,0),Vector4(height*0.5,end,end,0)],color,sides,style,frame)

func _blob(n: Node3D, p: Vector3, size: Vector3, color: Color, sides: int = 8, frame: Basis = Basis.IDENTITY, style: String = "") -> void:
	_loft(n,p,[Vector4(-0.5*size.y,size.x*0.19,size.z*0.19,0),Vector4(-0.22*size.y,size.x*0.47,size.z*0.47,0),Vector4(0.15*size.y,size.x*0.5,size.z*0.5,0),Vector4(0.48*size.y,size.x*0.24,size.z*0.24,0)],color,sides,style,frame)

func _bulb(n: Node3D, p: Vector3, c: Color, radius: float, energy: float = 1.3) -> void:
	var light = OmniLight3D.new()
	light.light_color = c
	light.light_energy = energy
	light.omni_range = radius
	light.position = p
	n.add_child(light)

func _wire(n: Node3D, start: Vector3, end: Vector3, sag: float, width: float, tint: Color) -> void:
	var a = start
	for i in range(1,15):
		var t = i/14.0
		var b = start.lerp(end,t)-UP*(t*(1.0-t)*sag*4.0)
		_rod(n,a,b,width,tint)
		a = b


func _atmosphere(parent: Node3D, style: String, mood: String) -> void:
	# Horizon, middle sky, zenith, clouds, sun, ambient fill, key, distant dust.
	var palette = ["f5a76a","69a5b5","26456c","ffdbac","fff5cb","cbc7de","ffd299","ffb684"]
	if style=="industrial": palette = ["c6d5da","5a839e","253053","e3f3ef","ffd48a","c3d8e4","ffd99f","94afc2"]
	if style=="oasis": palette = ["c4f6df","59c7ee","244f9c","fff8dc","fffae7","c5dfed","ffedc6","91d4cd"]
	if style=="empty" and mood in ["neutral","desert"]: palette = ["ccdcec","79a9cf","537499","edf0f5","fff8de","c8daea","ffeacc","c0d4e7"]
	match mood:
		"horror": palette = ["977b77","466277","17273c","867b84","e7ddbb","7c9eb4","e4b88e","98a6ac"]
		"noir": palette = ["acb2bc","53617c","1b2239","888797","ffefcf","8b9ab5","e3c8a8","a09fab"]
		"dreamlike": palette = ["ffa2a0","9c86c5","373167","fedddf","f7deb9","c3b5e3","febc98","e9a9bf"]
		"cozy": palette = ["ffab74","82b8b2","4774a1","ffe3bc","ffeb9f","edd9d6","ffca8a","f2ad80"]
	# Keep a hint of the biome's local atmosphere when shifting moods.
	if style=="oasis" and mood=="dreamlike":
		palette = ["ffdcc8","7abfd6","664995","fff8e4","fff8c7","badbe8","ffe1be","a7d4d3"]
	if style=="industrial" and mood=="dreamlike":
		palette = ["ebb7bb","797cbb","38386a","e2e2f5","ffe9b0","bbb6da","e7c3ac","9e98be"]
	var dark = mood in ["horror","noir"]
	var air = WorldEnvironment.new()
	air.name = "Atmosphere"
	var daylight = PackedColorArray()
	for shade in palette:
		daylight.append(Color(shade))
	air.set_meta("daylight",daylight)
	air.set_meta("dark",dark)
	var env = Environment.new()
	var sky = Sky.new()
	var sm = ShaderMaterial.new()
	sm.shader = SKY
	for i in SKY_COLORS.size():
		sm.set_shader_parameter(SKY_COLORS[i],daylight[i])
	sm.set_shader_parameter("meadow",style=="oasis")
	sm.set_shader_parameter("night",1.0 if dark else 0.0)
	sky.sky_material = sm
	sky.radiance_size = Sky.RADIANCE_SIZE_64
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(palette[5])
	env.ambient_light_energy = 0.53 if dark else 0.78
	env.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED
	env.fog_enabled = true
	env.fog_mode = Environment.FOG_MODE_DEPTH
	env.fog_light_color = Color(palette[7])
	env.fog_sky_affect = 0
	env.fog_density = 0.88
	env.fog_depth_begin = 3.5
	env.fog_depth_end = 66 if dark else 150
	env.fog_depth_curve = 1.12
	air.environment = env
	parent.add_child(air)
	var sun = DirectionalLight3D.new()
	sun.name = "Sun"
	sun.light_color = Color(palette[6])
	sun.light_energy = 1.22 if dark else 1.95
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 55
	sun.directional_shadow_blend_splits = true
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
	sun.shadow_normal_bias = 0.65
	sun.shadow_bias = 0.035
	sun.basis = Basis.looking_at(Vector3(-0.62,-0.47,0.95),UP)
	parent.add_child(sun)
	var bounce = DirectionalLight3D.new()
	bounce.name = "Fill"
	bounce.basis = Basis.looking_at(Vector3(0.48,-0.49,-0.7),UP)
	bounce.light_color = Color("ffcb99") if not dark else Color("81abb9")
	bounce.light_energy = 0.52 if not dark else 0.35
	parent.add_child(bounce)

# Evaluate from absolute game minutes so a pause, load, or zone change always
# yields the same sky. Worlds without a clock keep the original palette.
func set_time(region: Node3D, minute: float) -> void:
	var air: WorldEnvironment = region.get_node("Landscape/Atmosphere")
	var phase = fposmod(minute,1440.0)
	if phase==air.get_meta("minute",-1.0): return
	air.set_meta("minute",phase)
	var env = air.environment
	var sm: ShaderMaterial = env.sky.sky_material
	var sun: DirectionalLight3D = region.get_node("Landscape/Sun")
	var fill: DirectionalLight3D = region.get_node("Landscape/Fill")
	var dark: bool = air.get_meta("dark")
	var palette: PackedColorArray = air.get_meta("daylight").duplicate()

	# One tilted circle, rising at 06:00 and setting at 18:00. The moon is
	# opposite. The tilt keeps the shadow basis stable through solar noon.
	var angle = TAU*(phase-360.0)/1440.0
	var arc = Vector3(0,sin(angle),-cos(angle)).rotated(Z,0.49).rotated(UP,-0.39)
	var daylight = smoothstep(-0.04,0.50,arc.y)
	var night = 1.0-smoothstep(-0.39,0.02,arc.y)
	var dawn = smoothstep(-0.3,0.3,cos(angle))
	var sunlight = smoothstep(-0.03,0.36,arc.y)
	var tint = lerpf(0.12-0.08*night,1.0,daylight)
	for i in palette.size():
		var twilight = DUSK[i].lerp(DAWN[i],dawn)
		var shade = twilight.lerp(MIDNIGHT[i],night)
		palette[i] = shade.lerp(palette[i],tint)
	for i in SKY_COLORS.size():
		sm.set_shader_parameter(SKY_COLORS[i],palette[i])
	sm.set_shader_parameter("clocked",true)
	sm.set_shader_parameter("sun_direction",arc)
	sm.set_shader_parameter("night",night)
	env.fog_light_color = palette[7]
	env.ambient_light_color = palette[5]
	env.ambient_light_energy = lerpf(0.49-0.055*night,0.67,daylight)*(0.68 if dark else 1.0)
	sun.basis = Basis.looking_at(-arc,UP)
	sun.light_color = palette[6]
	# Ease high-angle light to preserve the detail of brightly painted ground.
	sun.light_energy = (1.22 if dark else 1.95)*sunlight*(1.0-0.48*maxf(arc.y,0.0))
	# The second light follows the moon at night and fills shadows by day.
	# Keep enough ambient light to read an unlit prop against the ground.
	fill.basis = Basis.looking_at(Vector3(arc.x,-maxf(0.32,-arc.y),arc.z),UP)
	fill.light_color = Color("a5cdff").lerp(Color("81abb9") if dark else Color("ffcb99"),daylight)
	fill.light_energy = lerpf(0.58-0.1*night,0.42,daylight)*(0.68 if dark else 1.0)

func _soil(root: Node3D, style: String, extent: float) -> void:
	var width = extent*2.0
	_solid(root,Vector3(0,-0.2,0),Vector3(width+76,0.4,width+76))
	if style=="empty":
		return
	var plane = PlaneMesh.new()
	plane.size = Vector2.ONE*(width+230)
	var mat = ShaderMaterial.new()
	mat.shader = SOIL
	var colors = ["d99d69","b76f4b","ffd69d"]
	if style=="industrial": colors = ["85838a","4e5764","dbad86"]
	if style=="oasis": colors = ["a3c569","37846a","f1dd94"]
	mat.set_shader_parameter("ground",Color(colors[0]))
	mat.set_shader_parameter("verge",Color(colors[1]))
	mat.set_shader_parameter("gravel",Color(colors[2]))
	mat.set_shader_parameter("paving",style=="industrial")
	mat.set_shader_parameter("meadow",style=="oasis")
	plane.material = mat
	_mesh(root,plane).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

func _mesa(n: Node3D, center: Vector3, r: float, h: float, c: Color, dice: RandomNumberGenerator) -> void:
	var sides = dice.randi_range(7,10)
	var squash = dice.randf_range(0.62,1.1)
	var tilt = dice.randf_range(-0.13,0.13)
	var edges = []
	for i in sides:
		var a = (i+0.5)*TAU/sides
		edges.append(Vector3(sin(a),0,squash*cos(a))*r*dice.randf_range(0.81,1.26))
	var prev = []
	for strip in [[-0.045,1.38,1.0],[0.23,0.97,1.14],[0.28,0.84,0.87],[0.34,0.81,1.24],[0.66,0.69,1.05],[0.68,0.67,1.23],[0.9,0.64,0.83],[0.92,0.69,0.84],[0.99,0.69,1.14],[1.0,0.60,1.25]]:
		var now = []
		var tint = c*float(strip[2])
		for ray in edges:
			var p = ray * float(strip[1])
			p.y = float(strip[0])*h+p.x*tilt+0.04*p.z
			now.append(center+p)
		for i in sides:
			var k = (i+1)%sides
			if not prev.is_empty():
				_quad(n,prev[i],now[i],now[k],prev[k],tint)
			if strip[0]==1.0:
				_quad(n,center+UP*h,now[k],now[i],center+UP*h,tint)
		prev = now

func _utility(n: Node3D, p: Vector3, h: float, count: int, steel: bool) -> void:
	var last = Vector3.ZERO
	for i in count:
		var origin = p+X*i*15
		var top = origin+UP*h
		_tube(n,origin+UP*h*0.5,0.19,h,IRON if steel else WOOD,7,0.115)
		for j in 2:
			_box(n,top-UP*(0.3+j*0.72),Vector3(3.2-j*0.9,0.14,0.17),COAL)
		for sign_x in [-1,1]:
			var start = top+X*1.3*sign_x
			_tube(n,start-UP*0.11,0.1,0.27,TEAL)
			_rod(n,top-UP*1.22,top+X*1.07*sign_x-UP*0.3,0.055,COAL)
			if i: _wire(n,last+X*1.3*sign_x,start,1.35,0.036,INK)
		if i: _wire(n,last-UP*0.65,top-UP*0.65,2.3,0.047,INK)
		last = top

func _grass(n: Node3D, origin: Vector3, h: float, color: Color, dice: RandomNumberGenerator) -> void:
	for j in 9:
		var a = dice.randf()*TAU
		var width = Vector3(cos(a),0,sin(a))*h*0.055
		var length = dice.randf_range(0.35,1.0)
		var tip = origin+Vector3(-sin(a)*0.9*(1.1-length),length,cos(a)*0.9*(1.1-length))*h
		_quad(n,origin-width,tip+width*0.01,tip+width*0.1,origin+width,color)
		_quad(n,origin+width,tip+width*0.1,tip+width*0.01,origin-width,color)

func _tank(n: Node3D, p: Vector3, r: float, h: float, c: Color) -> void:
	_tube(n,p+UP*h*0.5,r,h,c,16)
	_tube(n,p+UP*h*1.04,r*1.03,h*0.08,IRON,16,r*0.21)
	for band in [0.1,0.72,0.76,0.97]:
		_tube(n,p+UP*h*band,r*1.016,0.24,RUST if band<0.9 else COAL,16)
	_box(n,p+UP*0.68*h+Z*r,Vector3(r*0.62,1.35,0.07),INK)
	for x in 5:
		_box(n,p+UP*0.68*h+Z*(r+0.08)+X*(x-2)*r*0.11,Vector3(r*0.077,0.79,0.06),LIGHT,"light")
	_tube(n,p+UP*(h+1.3),0.14,2.6,IRON)
	_tube(n,p+UP*(h+2.7),0.17,0.25,FLAME,6,-1.0,"light")

# Extra distance to the edge of a larger square along a unit ray. Translate
# scenery rather than stretching the meshes or increasing the object count.
func _rim_offset(ray: Vector3, extra: float) -> float:
	return extra/maxf(absf(ray.x),absf(ray.z))

func _ridge_point(a: float, band: int, extent: float) -> Vector3:
	var ray = Vector3(sin(a),0,-cos(a))
	var rim = _rim_offset(ray,46.0)
	var r = [rim, rim+11.0, 80.0, 110.0, 143.0][band]
	var height = [0.0, 3.8, 9.0, 18.0, 37.0][band]
	var ridges = 1.0+0.31*sin(a*7.0+band*1.8)+0.19*cos(a*13.0-band*0.3)+0.09*sin(a*17.0)
	return ray*(r+_rim_offset(ray,extent-45.0)) + UP*(height*ridges-.13)

func _canopy(n:Node3D, p:Vector3, h:float, accent:Color, dice:RandomNumberGenerator) -> void:
	var bark = Color("48384a")
	var axis = Vector3(dice.randf_range(-0.12,0.12),0.46,dice.randf_range(-0.12,0.12))
	var fork = p+axis*h
	_rod(n,p,fork,0.065*h,bark)
	# Spiral placement produces overlapping layers of foliage.
	var offset = dice.randf()*TAU
	for j in 5:
		var a = offset+j*2.4
		var branch = Vector3(cos(a),0,sin(a))
		var elbow = fork + (branch*(.12-.017*j)+UP*(.025+j*.056))*h
		var tip = elbow + (branch*(.2-.04*j)+UP*.17)*h
		_rod(n,fork,elbow,h*.037,bark)
		_rod(n,elbow,tip,h*.024,bark)
		_rod(n,elbow.lerp(tip,.5),tip-UP*.04*h+X*.08*h,h*.012,bark)
		var tint = accent.lerp(Color("d7f28a"),.06*j)
		var width = h*dice.randf_range(.38,.55)
		_blob(n,tip,Vector3(width,h*.25,width*.86),tint,6)
		_blob(n,tip+UP*.09*h-branch*.05*h,Vector3(width*.65,h*.20,width*.72),tint.lightened(.12),5)

func _meadow(root:Node3D, dice:RandomNumberGenerator, extent:float) -> void:
	var hills = _part(root,"Uplands")
	var canopy = _part(root,"Canopy")
	var field = _part(root,"Wildflowers")
	var tints = [Color("518c65"),Color("317b67"),Color("295868"),Color("39466d")]
	for band in 4:
		for i in 96:
			var a = i*TAU/96
			var b = (i+1)*TAU/96
			var color:Color = tints[band].lightened(dice.randf_range(.0,.07))
			_quad(hills,_ridge_point(a,band,extent),_ridge_point(a,band+1,extent),_ridge_point(b,band+1,extent),_ridge_point(b,band,extent),color)
	for i in 116:
		var a = (i+dice.randf()*0.65)*TAU/116
		var p = _ridge_point(a,2,extent)-UP*1.2
		var h = dice.randf_range(3.6,10.6)
		var c = Color("124646").lerp(Color("327975"),dice.randf())
		_tube(canopy,p+UP*h*.5,h*.24,h,c,6,.07)
		_tube(canopy,p+UP*h*.76,h*.185,h*.93,c.lightened(.06),6,.04)
	for i in 29:
		var a = (i+dice.randf()*0.6)*TAU/29
		var h = dice.randf_range(6.2,14.2)
		if absf(sin(a))<.25: h*=.53
		var c = Color("176a5a").lerp(Color("62a763"),dice.randf())
		if i%7==4: c=Color("eb8a81")
		_canopy(canopy,_ridge_point(a,1,extent)-UP*1.3,h,c,dice)
	var treeline = -extent-12.0 if extent>45 else -47.0
	_canopy(canopy,Vector3(-25,0,treeline),20.0,Color("188074"),dice)
	_canopy(canopy,Vector3(36,0,treeline),16.0,Color("dd827a"),dice)
	for i in 280:
		var side = -1 if i%2 else 1
		var p = Vector3(side*dice.randf_range(2.2,23.0),0,dice.randf_range(-24,23))
		if i<96:
			p=Vector3(side*dice.randf_range(2.5,6.5),0,dice.randf_range(-15,12))
		var h = dice.randf_range(.13,.39)
		_grass(field,p,h,Color("2c8166").lerp(Color("e1ed79"),dice.randf()),dice)
		if i%3==2: continue
		var c = [Color("f7b745"),Color("fff5d2"),Color("ffa899"),Color("f7e370")][i%4]
		for j in 3:
			var tip = p+Vector3(dice.randf_range(-.2,.2),h*dice.randf_range(.5,.88),dice.randf_range(-.14,.14))
			_rod(field,tip*Vector3(1,0,1),tip,.011,Color("487844"))
			_tube(field,tip,.055,.049,c,5,.078)

func _skyline(root:Node3D, dice:RandomNumberGenerator, extent:float) -> void:
	var blocks = _part(root,"Foundry")
	for i in 46:
		var a = i*TAU/46
		var outward = Vector3(sin(a),0,-cos(a))
		var frame = Basis(UP,-a)
		var p = outward*(dice.randf_range(81,100)+_rim_offset(outward,extent-45.0))
		var h = dice.randf_range(11,38)
		if i<5: h*=.61
		var width = dice.randf_range(10,20)
		var c = Color("263149").lerp(Color("4d6373"),dice.randf())
		_box(blocks,p+UP*h*.5,Vector3(width,h,13),c,"",frame)
		_box(blocks,p+UP*h,Vector3(width+1,.73,14),COAL,"",frame)
		for j in 5:
			var window = p-outward*6.6+UP*(h-2.2)+frame.x*(j-2)*width*.17
			_box(blocks,window,Vector3(width*.14,1.25,.12),LIGHT if (i+j)%4 else ICE,"light",frame)
		if i%3: continue
		for j in 2:
			var high = dice.randf_range(8,18)
			var chimney = p+UP*h+frame.x*(j-.5)*5
			_tube(blocks,chimney+UP*high*.5,1.3,high,COAL,8,.72)
			for k in [0.72,.86,.98]:
				_tube(blocks,chimney+UP*high*k,1.04,.74,RUST if k<.94 else FLAME,8)

static func footprint(obj:Dictionary)->Vector3:
	return Vector3(obj.pos[0],obj.pos[1],Levels.radius(obj) if obj.get("kind")=="level" else Architecture.radius(obj))

func environment(parent: Node3D, style: String, theme: Dictionary, extent: float = 45.0, zone:Dictionary={}, buildings:Array=[]) -> void:
	var root = _part(parent,"Landscape")
	if zone.has("terrain"):
		var biome = zone.terrain.get("biome","meadow")
		_atmosphere(root,"desert" if biome in ["canyon","dune"] else "oasis",str(theme.get("mood","neutral")))
		Terrain.build(root,zone,extent,buildings)
		return
	_atmosphere(root,style,str(theme.get("mood","neutral")))
	_soil(root,style,extent)
	if style=="empty":
		return
	var dice = RandomNumberGenerator.new()
	dice.seed = hash(style)
	var industrial = style=="industrial"
	if style=="oasis":
		_meadow(root,dice,extent)
		_finish(root)
		return
	if industrial:
		_skyline(root,dice,extent)
	else:
		var bg = _part(root,"Escarpments")
		for i in 46:
			var angle = (i+dice.randf()*0.6)*TAU/46
			var ray = Vector3(sin(angle),0,-cos(angle))
			var p = ray*dice.randf_range(78,125)
			if extent>45: p += ray*_rim_offset(ray,extent-45+32)
			var h = dice.randf_range(12.5,36.5)
			if angle<0.60: h*=0.47
			var cliff = Color("81534e").lerp(Color("683d49"),dice.randf())
			_mesa(bg,p,dice.randf_range(8,21),h,cliff,dice)
		# A notch through the canyon opens towards the sun.
		for mesa in [[-34,-54,13.0,18.0],[-26,-58,4.6,21.0],[-19,-58,5.5,15.0],[12,-56,7.5,12.0],[41,-56,10.5,21.0],[47,-48,9.3,24.0],[54,-39,7.7,17.3]]:
			var center = Vector3(mesa[0],0,mesa[1])
			if extent>45: center += Z*(-extent+45-20)
			_mesa(bg,center,mesa[2],mesa[3],Color("9e5440"),dice)
	var rim = _part(root,"Hinterland")
	_utility(rim,Vector3(-45,0,-extent-3 if extent>45 else -28.0),6.8,7,industrial)
	_utility(rim,Vector3(-30,0,extent+4 if extent>45 else 33.0),5.4,5,industrial)
	for i in 48:
		var a = i*TAU/48
		var ray = Vector3(sin(a),0,cos(a))
		var pos = ray*dice.randf_range(42,52)
		if extent>45: pos += ray*_rim_offset(ray,extent-20)
		if industrial:
			if i%3:
				_tank(rim,pos,dice.randf_range(1.4,3.6),dice.randf_range(4,15),[RUST,IRON,ICE][i%3])
			else:
				var high = dice.randf_range(5,22)
				_tube(rim,pos+UP*high*0.5,1.0,high,COAL,10,0.61)
				for band in [0.75,0.85,0.95]:
					_tube(rim,pos+UP*high*band,0.83,0.72,RUST,10)
		elif i%6==0:
			_tree(rim,pos,dice.randf_range(0.95,2.2),Color("556756"))
		elif i%5==1:
			_cactus(rim,pos,dice.randf_range(0.7,1.82),Color("507d6c"))
		if i%13==5:
			_tank(rim,pos-2.8*Z,2.8,6.5,ICE)
	# Tiny tufts and scree have no gameplay footprint.
	var ground = _part(root,"Scree")
	for i in 196:
		var p = Vector3(dice.randf_range(-28,28),0,dice.randf_range(-28,28))
		if abs(p.x)<2.1: continue
		var h = dice.randf_range(0.08,0.34)
		if i%3==1:
			_grass(ground,p,h,Color("d99c51"),dice)
		else:
			_blob(ground,p,Vector3(h,0.45*h,h*1.4),Color("cb8f62") if not industrial else IRON,5)
	for j in range(-18,20):
		for side in [-1,1]:
			var p = Vector3(side*(2.44+dice.randf_range(-0.2,1.8)),0,j+0.42*dice.randf())
			if j%3:
				_grass(ground,p,dice.randf_range(0.1,0.36),Color("f6c46b"),dice)
			for k in 4:
				var pos = p+X*dice.randf_range(-0.6,0.7)+Z*dice.randf_range(-0.5,0.5)
				_blob(ground,pos,Vector3(0.25,0.15,0.21)*dice.randf_range(0.32,1.12),Color("b47457") if not industrial else IRON,5)
	_finish(root)


func _tree(n: Node3D, p: Vector3, h: float, tint: Color, tex: String = "") -> void:
	_tube(n,p+UP*h*1.4,0.24*h,h*2.8,WOOD,7,h*0.12)
	for i in 6:
		var theta = i*2.4
		var tip = p+Vector3(cos(theta)*0.84,2.34+(i%3)*0.42,sin(theta)*0.84)*h
		_rod(n,p+UP*h*1.53,tip,0.16*h,WOOD)
		_blob(n,tip,Vector3(1.73,1.35,1.84)*h,tint.lightened((i%3)*0.085),7,Basis.IDENTITY,tex)

func _cactus(n: Node3D, p: Vector3, h: float, c: Color, tex: String = "") -> void:
	_tube(n,p+UP*h*1.2,h*0.19,h*2.4,c,8,h*0.17,tex)
	_blob(n,p+UP*h*2.4,Vector3(0.35,0.35,0.35)*h,c,8)
	for side in [-1,1]:
		var elbow = p+Vector3(side*0.48,0.98+side*0.24,0)*h
		_rod(n,elbow-X*0.46*side*h,elbow,0.21*h,c)
		_tube(n,elbow+UP*0.32*h,0.14*h,0.84*h,c,8,-1,tex)
		_blob(n,elbow+UP*0.71*h,Vector3(0.28,0.28,0.28)*h,c)
		_blob(n,elbow+UP*0.86*h,Vector3(0.1,0.1,0.1)*h,FLAME)
	for i in 5:
		_tube(n,p+Vector3(0.08*cos(1.28*i),2.55,0.08*sin(1.28*i))*h,0.03*h,h*0.14,FLAME,5,0.069*h)

func _tower(n: Node3D, c: Color, tex: String) -> void:
	var legs = [Vector3(-1,0,-1),Vector3(1,0,-1),Vector3(1,0,1),Vector3(-1,0,1)]
	for i in 4:
		var foot: Vector3 = legs[i]
		var next: Vector3 = legs[(i+1)%4]
		_box(n,foot*1.42+UP*0.28,Vector3(0.66,0.56,0.66),IRON)
		for j in 7:
			var wide = 1.45-j*0.16
			var band = c if j%3 else CREAM
			var a = foot*wide+UP*j*1.8
			var b = next*wide+UP*j*1.8
			var top_a = foot*(wide-0.16)+UP*(j+1)*1.8
			var top_b = next*(wide-0.16)+UP*(j+1)*1.8
			_rod(n,a,top_a,0.16,band,tex)
			_rod(n,a,b,0.12,band,tex)
			_rod(n,a,top_b,0.081,band)
			_rod(n,b,top_a,0.081,band)
		_rod(n,foot*0.91+UP*5.8,foot*2.8,0.027,INK)
	# Maintenance ladder, platforms, hazard lights and microwave link.
	for x in [-0.21,0.21]:
		_rod(n,Vector3(x,0,1.57),Vector3(x,12.65,0.45),0.041,IRON)
	for j in 39:
		_box(n,Vector3(0,0.25+j*0.32,1.57-j*0.028),Vector3(0.46,0.032,0.043),IRON)
	for h in [5.3,10.7,12.6]:
		var w = 2.72-h*0.091
		_box(n,UP*h,Vector3(w,0.13,w),COAL)
		for i in 4:
			var a: Vector3 = legs[i]*w*0.5+UP*h
			var b: Vector3 = legs[(i+1)%4]*w*0.5+UP*h
			_rod(n,a,a+UP*0.73,0.05,IRON)
			_rod(n,a+UP*0.73,b+UP*0.73,0.043,GOLD)
	for i in 2:
		var basis = Basis(UP,0.6-i*1.5)*Basis(X,1.27)
		var p = Vector3(1.23-i*2.7,6.8+i*1.9,0.65)
		_tube(n,p,0.26,0.35,CREAM,16,0.79,tex,basis)
		_tube(n,p+basis.y*0.188,0.71,0.033,ICE,16,-1.0,"",basis)
		_rod(n,p,p+basis.y*0.68,0.065,COAL)
		_blob(n,p+basis.y*0.67,Vector3.ONE*0.16,c)
	_tube(n,UP*14.1,0.089,3.2,CREAM)
	_tube(n,UP*15.82,0.14,0.32,FLAME,8,-1,"light")
	_windsock(n,UP*14.89)

func _windsock(n: Node3D, anchor: Vector3) -> void:
	var rot = Basis(Z,-1.35)
	for i in 6:
		var mid = anchor+rot.y*(i*0.29+0.16)
		_tube(n,mid,0.24-0.023*i,0.29,CREAM if i%2 else Color("ed5325"),10,0.24-0.023*(i+1),"",rot)

func _house(n: Node3D, c: Color, tex: String) -> void:
	_box(n,UP*0.21,Vector3(6.22,0.42,4.23),IRON)
	_box(n,UP*1.79,Vector3(6.0,2.99,4.0),c,tex)
	_box(n,UP*0.74,Vector3(6.05,0.39,4.05),TEAL)
	_box(n,UP*3.39,Vector3(6.54,0.26,4.53),COAL)
	_box(n,UP*3.56,Vector3(6.41,0.12,4.42),RUST)
	for side in [-1,1]:
		for rear in [-1,1]:
			_box(n,Vector3(3.0*side,1.79,rear*2.0),Vector3(0.19,3.16,0.19),IRON)
		for i in 3:
			_box(n,Vector3(3*side,1.9,i*0.69-0.7),Vector3(0.28,0.95,0.65),INK)
			_box(n,Vector3(3.13*side,1.9,i*0.69-0.7),Vector3(0.07,0.75,0.53),LIGHT,"light")
	var door = Vector3(1.39,1.27,2.04)
	_box(n,door,Vector3(1.29,2.56,0.22),INK)
	_box(n,door+Z*0.12,Vector3(1.12,2.39,0.096),TEAL,"metal")
	_box(n,door+Vector3(0,0.64,0.18),Vector3(0.79,0.26,0.05),LIGHT,"light")
	_box(n,door+Vector3(-0.35,-0.06,0.22),Vector3(0.11,0.41,0.12),GOLD)
	for i in 4:
		var origin = Vector3(-2.26+i*0.69,1.84,2.04)
		_box(n,origin,Vector3(0.69,1.21,0.21),INK)
		_box(n,origin+Z*0.1,Vector3(0.58,1.01,0.065),Color("ffd394") if i%2 else LIGHT,"light")
	_box(n,Vector3(-1.26,1.93,2.19),Vector3(2.86,0.061,0.05),IRON)
	_box(n,Vector3(-1.26,1.19,2.24),Vector3(2.92,0.09,0.57),WOOD)
	_box(n,Vector3(0,2.78,2.63),Vector3(5.63,0.12,1.42),RUST,"",Basis(X,0.18))
	for i in 19:
		_box(n,Vector3((i-9)*0.30,2.858,2.63),Vector3(0.045,0.061,1.44),BRASS,"",Basis(X,0.18))
	for side in [-1,1]:
		_rod(n,Vector3(side*2.66,1.82,2.04),Vector3(side*2.66,2.66,3.24),0.081,COAL)
	_box(n,Vector3(-1.25,4.03,0),Vector3(1.91,0.84,1.3),IRON)
	for i in 6:
		_box(n,Vector3(-1.25,3.81+i*0.093,0.67),Vector3(1.57,0.044,0.07),INK)
	_tube(n,Vector3(2,4.22,-0.9),0.27,1.3,COAL)
	_tube(n,Vector3(2,4.89,-0.9),0.43,0.31,RUST,9,0.11)
	_tube(n,Vector3(-2.32,4.95,0.8),0.045,2.95,IRON)
	_wire(n,Vector3(-2.32,5.39,0.8),Vector3(2,4.51,-0.9),1.03,0.031,COAL)
	_bulb(n,Vector3(-1.26,1.86,2.58),LIGHT,4.2,1.7)

func _gate(n: Node3D, c: Color, tex: String) -> void:
	# An open, traversable tram lock. Warm edge stripes and a turquoise beacon.
	for side in [-1,1]:
		var foot = X*side*1.29
		_box(n,foot+UP*1.72,Vector3(0.48,3.44,0.84),COAL,tex)
		for h in [0.42,2.68]:
			_box(n,foot+UP*h,Vector3(0.65,0.8,0.98),c,tex)
		for z in [-1,1]:
			_box(n,foot+UP*1.51+Z*0.43*z,Vector3(0.12,1.32,0.095),MINT,"light")
			for i in 3:
				_box(n,foot+UP*(0.24+0.18*i)+Z*0.51*z,Vector3(0.47,0.079,0.05),INK,"",Basis(Z,side*0.23))
			_rod(n,foot+UP*2.48+Z*0.31*z,foot*0.4+UP*3.41+Z*0.31*z,0.21,c)
	_box(n,UP*3.48,Vector3(3.39,0.51,0.89),c,tex)
	_box(n,UP*3.53,Vector3(1.7,0.41,1.02),INK)
	for i in 3:
		_box(n,Vector3((i-1)*0.36,3.52,0),Vector3(0.18,0.26,1.061),MINT,"light")
	for i in 4:
		_box(n,Vector3(0,0.022,i*0.43-0.63),Vector3(2.32,0.05,0.37),IRON)
	_bulb(n,UP*2.5,MINT,3.8,2.9)

func _terminal(n: Node3D, c: Color, tex: String) -> void:
	_box(n,UP*0.095,Vector3(1.13,0.19,0.84),INK)
	_box(n,UP*0.54,Vector3(0.82,0.96,0.64),c,tex)
	for i in 5:
		_box(n,Vector3(0,0.32+i*0.089,0.35),Vector3(0.49,0.045,0.049),COAL)
	_box(n,UP*0.96,Vector3(1.24,0.14,0.98),IRON)
	_box(n,Vector3(0,1.34,-0.14),Vector3(1.19,0.68,0.73),c,tex)
	_box(n,Vector3(-0.093,1.34,0.235),Vector3(0.81,0.57,0.065),INK)
	_box(n,Vector3(-0.093,1.34,0.27),Vector3(0.72,0.46,0.031),Color("194244"),"light")
	for i in 6:
		_box(n,Vector3(-0.32+i%3*0.055,1.51-i*0.061,0.29),Vector3(0.18+i%3*0.11,0.018,0.01),MINT,"light")
	for j in 3:
		_tube(n,Vector3(0.44,1.152+j*0.179,0.26),0.059,0.14,FLAME if j==0 else LIGHT,8,-1,"light",Basis(X,PI*0.5))
		for i in 9: _box(n,Vector3(-0.36+i*0.092,1.04,0.31+j*0.062),Vector3(0.07,0.052,0.043),CREAM if j<2 else COAL)
	_tube(n,Vector3(-0.52,1.87,-0.36),0.021,0.58,IRON)
	_bulb(n,Vector3(-0.1,1.45,0.46),MINT,1.7)


func prop(def: Dictionary, item: Dictionary = {}, preview:bool=false, stream_finishes:bool=false) -> Node3D:
	var model: Node3D
	if def.get("kind")=="level":
		model=Levels.model(def,preview,_room_paint)
		if not stream_finishes and def.has("finish"): finish.apply(model,def.finish)
	elif def.get("kind")=="building":
		model=Architecture.model(def,preview)
		if not stream_finishes and def.has("finish"): finish.apply(model,def.finish)
	elif def.has("mesh"):
		model=forge.make(def)
		var bounds:Vector3=forge.size_of(def.mesh)
		if not stream_finishes and def.has("finish"): finish.apply(model,def.finish)
		_contact(model,bounds.x*1.52+0.35,bounds.z*1.52+0.35)
		if def.has("lod"): LOD.apply(model,def)
	else:
		model=_kit_prop(def,item)
		if not stream_finishes and def.has("finish"): finish.apply(model,def.finish)
	return model

func _kit_prop(def: Dictionary, item: Dictionary) -> Node3D:
	var n = Node3D.new()
	var kind = str(def.get("kind","box"))
	var defaults = {"box":ICE,"sphere":ICE,"pickup":GOLD,"portal":GOLD,"console":GOLD,"lantern":IRON,"tree":TEAL,"rock":Color("a26754"),"cactus":Color("539676"),"crate":Color("cd8146"),"fence":WOOD,"tower":Color("ca4930"),"barrel":TEAL,"house":Color("e3c396"),"antenna":RUST,"sign":GOLD,"bridge":WOOD,"wall":Color("ba8971")}
	var c = Color.from_string(str(def.get("color","")),defaults.get(kind,ICE))
	var tex = str(def.get("texture","plain"))
	if tex=="plain": tex=""
	var size = Vector3.ZERO
	match kind:
		"portal":
			_gate(n,c,tex)
		"console":
			_terminal(n,c,tex)
			size = Vector3(1.19,1.62,0.89)
		"house":
			_house(n,c,tex)
			size = Vector3(6.06,3.48,4.13)
		"tower":
			_tower(n,c,tex)
			size = Vector3(2.95,3.5,2.95)
		"cactus":
			_cactus(n,Vector3.ZERO,1.0,c,tex)
			size = Vector3(0.56,2.45,0.39)
		"tree":
			_tree(n,Vector3.ZERO,1.0,c,tex)
			size = Vector3(0.38,2.89,0.38)
		"pickup":
			_tube(n,UP*0.19,0.31,0.38,COAL,7,0.24)
			_tube(n,UP*0.37,0.27,0.048,c,7,-1,"light")
			var center = UP*0.789
			match item.get("kind","key"):
				"weapon":
					var turn = Basis(Z,0.45)
					var gun = _part(n,"Carbine",center)
					gun.basis = turn
					_box(gun,Vector3.ZERO,Vector3(0.41,0.14,0.13),IRON,tex)
					_box(gun,-X*0.29-UP*0.041,Vector3(0.21,0.11,0.11),BRASS)
					_box(gun,-X*0.139-UP*0.106,Vector3(0.061,0.15,0.086),WOOD,"",Basis(Z,-0.23))
					_box(gun,X*0.043-UP*0.116,Vector3(0.083,0.16,0.071),COAL)
					_box(gun,X*0.332,Vector3(0.34,0.059,0.08),INK)
					_box(gun,X*0.456,Vector3(0.097,0.087,0.1),IRON)
					_box(gun,UP*0.1,Vector3(0.24,0.065,0.061),INK)
					for i in 5:
						_box(gun,X*(0.19+0.038*i),Vector3(0.018,0.096,0.111),MINT,"light")
					_box(gun,Z*0.063,Vector3(0.31,0.072,0.021),c)
					_box(gun,-Z*0.063,Vector3(0.31,0.072,0.021),c)
				"armor":
					_box(n,center,Vector3(0.388,0.33,0.19),COAL,tex)
					for side in [-1,1]:
						_box(n,center+X*0.156*side+UP*0.186,Vector3(0.104,0.154,0.194),IRON)
						_box(n,center+X*0.156*side+UP*0.216,Vector3(0.114,0.025,0.206),c)
					for i in 3:
						_box(n,center+UP*(0.109-i*0.108),Vector3(0.479-i*0.045,0.088,0.247),BRASS,tex)
					_box(n,center+UP*0.098,Vector3(0.092,0.052,0.26),c,"light")
				"heal":
					_box(n,center,Vector3(0.45,0.35,0.212),CREAM,tex)
					_box(n,center+UP*0.172,Vector3(0.47,0.031,0.224),TEAL)
					_box(n,center+UP*0.201,Vector3(0.178,0.049,0.051),IRON)
					_box(n,center,Vector3(0.27,0.072,0.232),TEAL)
					_box(n,center,Vector3(0.072,0.247,0.238),TEAL)
				"misc":
					_box(n,center,Vector3.ONE*0.32,c,tex,Basis(Z,PI*0.25))
					_tube(n,center,0.085,0.34,CREAM,7,-1,"light",Basis(X,PI*0.5))
				_:
					var turn = Basis(Z,-0.44)
					_tube(n,center,0.124,0.45,c,8,-1,tex,turn)
					for side in [-1,1]:
						_tube(n,center+turn.y*0.193*side,0.152,0.11,IRON,8,-1,"",turn)
						_tube(n,center+turn.y*0.133*side,0.146,0.042,LIGHT,8,-1,"light",turn)
			_rod(n,UP*1.3-X*0.13,UP*1.18,0.037,LIGHT,"light")
			_rod(n,UP*1.3+X*0.13,UP*1.18,0.037,LIGHT,"light")
			_bulb(n,UP*0.75,c,2.1)
		"crate":
			_box(n,UP*0.5,Vector3(1.02,0.94,1.02),c,tex)
			for side in [-1,1]:
				for s in [-1,1]:
					_box(n,Vector3(0,0.5+0.44*side,0.49*s),Vector3(1.14,0.12,0.13),BRASS)
					_box(n,Vector3(0.49*side,0.5,0.49*s),Vector3(0.14,1.025,0.14),WOOD)
					_box(n,Vector3(0.49*side,0.5+0.44*s,0),Vector3(0.11,0.125,1.12),WOOD)
				_rod(n,Vector3(-0.43,0.1,side*0.53),Vector3(0.43,0.91,side*0.53),0.096,WOOD)
			size = Vector3(1.12,1.01,1.12)
		"barrel":
			_tube(n,UP*0.585,0.435,1.17,c,14,-1,tex)
			for h in [0.053,0.36,0.81,1.15]:
				_tube(n,UP*h,0.46,0.058,COAL,14)
			_tube(n,Vector3(0.23,1.198,0),0.086,0.043,IRON)
			size = Vector3(0.83,1.17,0.83)
		"rock":
			_blob(n,UP*0.39,Vector3(1.64,1.15,1.36),c,7,Basis(Z,0.14),tex)
			_blob(n,Vector3(-0.68,0.17,0.35),Vector3(0.61,0.5,0.61),c.darkened(0.13),6,Basis(X,0.2),tex)
			size = Vector3(1.32,0.87,1.23)
		"sign":
			_box(n,UP*1.17,Vector3(0.16,2.33,0.16),WOOD)
			_box(n,UP*1.85,Vector3(1.85,0.74,0.18),COAL)
			for side in [-1,1]:
				var front = Z*side*0.104+UP*1.85
				_box(n,front,Vector3(1.77,0.66,0.066),c,tex)
				_box(n,front+Z*side*0.05,Vector3(0.97,0.092,0.044),INK)
				for dy in [-1,1]:
					_rod(n,front+Z*side*0.05+Vector3(0.28,dy*0.21,0),front+Z*side*0.05+X*0.51,0.089,INK)
			size = Vector3(0.29,2.33,0.24)
		"fence":
			for i in 3:
				_box(n,Vector3(1.62*(i-1),0.61,0),Vector3(0.15,1.22,0.16),c,tex)
			for y in [0.45,0.95]:
				_box(n,Vector3(0,y,0.081),Vector3(3.48,0.21,0.12),c.lightened(0.07),tex)
			size = Vector3(3.43,1.17,0.24)
		"wall":
			_box(n,UP*1.4,Vector3(4,2.8,0.28),c,tex)
			for s in [-1,1]:
				_box(n,UP*1.4+X*1.94*s,Vector3(0.21,2.86,0.37),IRON)
			_box(n,UP*2.79,Vector3(4.16,0.15,0.41),COAL)
			size = Vector3(4,2.8,0.33)
		"antenna":
			_tube(n,UP*0.33,0.5,0.66,IRON,6,0.31)
			_tube(n,UP*3.0,0.14,6.0,c,8,0.078,tex)
			for i in 6:
				_rod(n,UP*(4.0+0.29*i)-X*0.76,UP*(4.0+0.29*i)+X*0.76,0.047,COAL)
			_tube(n,UP*6.1,0.13,0.26,FLAME,8,-1,"light")
			_windsock(n,UP*3.81)
			size = Vector3(0.6,4.0,0.6)
		"bridge":
			for i in 21:
				_box(n,Vector3(0,0.027,(i-10)*0.281),Vector3(3,0.055,0.27),c.lightened((i%3)*0.03),tex)
			for side in [-1,1]:
				_solid(n,X*1.44*side+UP*0.5,Vector3(0.13,1,6))
				for i in 5:
					_box(n,Vector3(side*1.44,0.51,(i-2)*1.46),Vector3(0.14,1.02,0.15),WOOD)
				_box(n,Vector3(side*1.44,0.97,0),Vector3(0.154,0.14,6),c,tex)
		"lantern":
			_tube(n,UP*0.12,0.26,0.24,COAL)
			_tube(n,UP*1.03,0.064,1.98,c,8,-1,tex)
			_tube(n,UP*1.78,0.27,0.13,c,6,0.205)
			_tube(n,UP*2.11,0.205,0.56,LIGHT,6,0.27,"light")
			_tube(n,UP*2.45,0.39,0.22,c,6,0.14,tex)
			for i in 6:
				var radial = Vector3(sin(i*TAU/6.0),0,cos(i*TAU/6.0))
				_rod(n,UP*1.78+radial*0.19,UP*2.43+radial*0.248,0.024,COAL)
			_bulb(n,UP*2.04,LIGHT,4.1,2.9)
			size = Vector3(0.21,2.54,0.21)
		"sphere":
			_blob(n,UP*0.53,Vector3.ONE*1.08,c,14,Basis.IDENTITY,tex)
			size = Vector3(0.87,0.94,0.87)
		_:
			var dims=def.get("box_size",[1,1,1])
			size = Vector3(dims[0],dims[1],dims[2])
			_box(n,UP*size.y*0.5,size,c,tex)
	if size!=Vector3.ZERO:
		_solid(n,UP*size.y*0.5,size)
		_contact(n,size.x*1.52+0.35,size.z*1.52+0.35)
	elif kind=="pickup":
		_contact(n,1.05,1.05)
	elif kind=="portal":
		_contact(n,4.22,1.74)
	return _finish(n)


func _head(n: Node3D, variation: int, skin: Color, hair: Color, c: Color) -> void:
	var shade = skin.darkened(0.18)
	var eye = _part(n,"Eyes")
	var mouth = _part(n,"Mouth",Vector3(0,-0.067,0.119))
	var face = [
		Vector4(-0.127,0.056,0.057,0.039),
		Vector4(-0.113,0.085,0.093,0.021),
		Vector4(-0.058,0.113,0.112,0.009),
		Vector4(-0.014,0.129,0.124,0),
		Vector4(0.053,0.128,0.121,0),
		Vector4(0.111,0.112,0.104,-0.005),
		Vector4(0.142,0.069,0.079,-0.012)]
	_loft(n,Vector3.ZERO,face,skin,12)
	_loft(n,Vector3(0,0,0.109),[
		Vector4(-0.044,0.019,0.013,0.01),
		Vector4(-0.032,0.021,0.023,0.017),
		Vector4(0.024,0.009,0.009,0.001)
	],skin.darkened(0.043),7)
	_blob(mouth,Vector3(0,-0.002,0),Vector3(0.076,0.008,0.017),Color("532d32"),8)
	_blob(n,Vector3(0,-0.075,0.117),Vector3(0.051,0.009,0.015),Color("ae594b"))
	for s in [-1,1]:
		_blob(n,Vector3(0.12*s,-0.02,-0.009),Vector3(0.036,0.07,0.052),shade)
		_blob(n,Vector3(0.121*s,-0.055,0.008),Vector3(0.017,0.018,0.013),GOLD)
		var center = Vector3(0.054*s,0.002,0.11)
		var frame = Basis(UP,s*0.39)
		_blob(eye,center,Vector3(0.061,0.03,0.02),Color("f2debf"),9,frame)
		_blob(eye,center+Z*0.009,Vector3(0.026,0.03,0.012),Color("362b2c"),9,frame)
		_blob(eye,center+Vector3(0.005,0.004,0.016),Vector3.ONE*0.006,Color("fff8ec"),6,frame,"light")
		_blob(n,center+UP*0.034,Vector3(0.076,0.014,0.023),hair,7,frame*Basis(Z,s*0.14))
		_blob(n,center+UP*0.013,Vector3(0.071,0.006,0.026),hair,7,frame)
		_blob(n,Vector3(0.011*s,-0.041,0.136),Vector3(0.01,0.004,0.004),shade.darkened(0.25))
		for j in 4:
			var x0 = 0.054+j*0.007
			_blob(n,Vector3(s*x0,-0.031+0.009*sin(j*10),0.12-0.58*(x0-0.043)),Vector3.ONE*0.0045,shade.darkened(0.09),5)
	_loft(n,Vector3.ZERO,[
		Vector4(0.065,0.137,0.13,0),
		Vector4(0.113,0.144,0.135,-0.01),
		Vector4(0.156,0.119,0.105,-0.017),
		Vector4(0.175,0.064,0.066,-0.016)
	],hair,11)
	_blob(n,Vector3(0,0.021,-0.092),Vector3(0.26,0.24,0.135),hair)
	for s in [-1,1]:
		_blob(n,Vector3(0.116*s,0.05,0.01),Vector3(0.049,0.129,0.136),hair)
	match variation:
		0:
			_tube(n,Vector3(0,0.082,0),0.244,0.021,WOOD,14)
			_tube(n,Vector3(0,0.139,0),0.161,0.13,WOOD,12,0.131)
			_tube(n,Vector3(0,0.105,0),0.164,0.027,c,12,0.157)
			_box(n,Vector3(0,0.108,0.16),Vector3(0.047,0.032,0.02),GOLD)
		1:
			for j in 8:
				var angle = j*TAU/8
				_blob(n,Vector3(cos(angle)*0.103,0.133,sin(angle)*0.093),Vector3(0.14,0.12,0.13),hair.lightened(j%3*0.031))
		2:
			# High bun, cheek-length forelocks and work goggles pushed into the hair.
			_blob(n,Vector3(0.036,0.147,-0.117),Vector3(0.22,0.185,0.221),hair)
			for s in [-1,1]:
				_blob(n,Vector3(0.111*s,0.012,0.068),Vector3(0.045,0.172,0.068),hair,8,Basis(Z,-0.13*s))
				var rot = Basis(UP,s*0.34)*Basis(X,1.26)
				var g = Vector3(0.061*s,0.107,0.133)
				_tube(n,g,0.059,0.049,COAL,10,-1,"",rot)
				_tube(n,g+rot.y*0.024,0.052,0.013,BRASS,10,-1,"",rot)
				_tube(n,g+rot.y*0.031,0.044,0.009,TEAL,10,-1,"",rot)
				_rod(n,g+rot.y*0.038-X*0.017,g+rot.y*0.038+UP*0.023+X*0.013,0.005,MINT,"light")
				_box(n,Vector3(s*0.132,0.09,0),Vector3(0.032,0.034,0.145),WOOD)
			_box(n,Vector3(0,0.115,0.14),Vector3(0.026,0.02,0.03),WOOD)
		_:
			_tube(n,Vector3(0,0.108,0),0.153,0.087,c,14,0.137)
			_blob(n,Vector3(0,0.14,0),Vector3(0.296,0.128,0.302),c)
			_blob(n,Vector3(0,0.071,0.125),Vector3(0.289,0.026,0.18),c.darkened(0.14))
			_box(n,Vector3(0,0.119,0.146),Vector3(0.068,0.041,0.013),LIGHT)
			_blob(n,Vector3(0,-0.108,0.103),Vector3(0.12,0.058,0.047),hair)
			for s in [-1,1]:
				_rod(n,Vector3(s*0.049,-0.103,0.115),Vector3(s*0.106,-0.057,0.065),0.027,hair)

func actor(def: Dictionary) -> Node3D:
	if def.has("rig"):
		var model:Node3D = rig.make(def)
		_contact(model,1.27,0.81)
		return model
	var n = Node3D.new()
	var seed_value = hash(str(def.get("name","Resident")))
	var variation = seed_value%4
	var skin: Color = [Color("ba7354"),Color("8e533f"),Color("e6a477"),Color("a65d42")][variation]
	var hair: Color = [Color("664341"),Color("352e39"),Color("542e29"),Color("36252a")][variation]
	var c = Color.from_string(str(def.get("color","")),TEAL)
	var textile = c.darkened(0.22)
	var accent = MINT if c.r>c.g else GOLD
	n.set_meta("phase",float(seed_value%100)*0.071)
	_contact(n,1.27,0.81)
	var body = _part(n,"Body",UP*0.9)
	_loft(body,Vector3.ZERO,[
		Vector4(-0.115,0.188,0.141,0),
		Vector4(0.065,0.179,0.138,0),
		Vector4(0.183,0.157,0.129,0),
		Vector4(0.4,0.221,0.154,0),
		Vector4(0.502,0.226,0.128,-0.017),
		Vector4(0.55,0.116,0.091,0)
	],c,9,"cloth")
	_box(body,Vector3(0,0.31,0.139),Vector3(0.034,0.397,0.033),COAL)
	_loft(body,Vector3.ZERO,[Vector4(0.051,0.19,0.153,0),Vector4(0.131,0.176,0.15,0)],WOOD)
	_box(body,Vector3(0,0.086,0.149),Vector3(0.107,0.061,0.026),GOLD)
	_box(body,Vector3(0,0.086,0.164),Vector3(0.07,0.034,0.012),IRON)
	_box(body,Vector3(-0.102,0.094,0.143),Vector3(0.096,0.129,0.061),WOOD)
	_box(body,Vector3(-0.102,0.131,0.179),Vector3(0.101,0.065,0.019),BRASS)
	_box(body,Vector3(-0.102,0.125,0.19),Vector3(0.019,0.021,0.007),GOLD)
	_box(body,Vector3(0,0.311,-0.186),Vector3(0.31,0.42,0.17),IRON)
	_box(body,Vector3(0,0.423,-0.214),Vector3(0.32,0.153,0.16),textile)
	_box(body,Vector3(0,0.198,-0.231),Vector3(0.26,0.163,0.156),WOOD)
	_tube(body,UP*0.564,0.073,0.22,skin,9)
	_tube(body,UP*0.53,0.148,0.113,TEAL if variation==2 else COAL,10,0.119)
	_tube(body,UP*0.544,0.143,0.019,accent)
	var scarf = TEAL if variation==2 else COAL
	_box(body,Vector3(-0.017,0.493,0.121),Vector3(0.237,0.077,0.057),scarf,"",Basis(Z,-0.19))
	_box(body,Vector3(0.031,0.477,0.127),Vector3(0.185,0.053,0.066),scarf.lightened(0.068),"",Basis(Z,0.17))
	if variation==2:
		_box(body,Vector3(-0.147,0.429,0.108),Vector3(0.076,0.268,0.037),scarf,"",Basis(Z,-0.229))
		_box(body,Vector3(-0.167,0.352,0.131),Vector3(0.081,0.026,0.014),MINT,"",Basis(Z,-0.229))
		_rod(body,Vector3(-0.22,0.098,0.033),Vector3(-0.079,0.043,0.136),0.031,BRASS)
		_rod(body,Vector3(0.19,0.31,-0.127),Vector3(0.159,0.702,-0.172),0.017,IRON)
		_blob(body,Vector3(0.159,0.702,-0.172),Vector3.ONE*0.026,FLAME)
	else:
		_box(body,Vector3(0,0.286,0.154),Vector3(0.364,0.043,0.036),WOOD,"",Basis(Z,0.736))
		_box(body,Vector3(0.132,0.123,0.158),Vector3(0.147,0.131,0.052),IRON)
		_box(body,Vector3(0.135,0.158,0.187),Vector3(0.144,0.046,0.018),CREAM)
	_box(body,Vector3(0.082,0.386,0.151),Vector3(0.086,0.057,0.019),INK)
	_box(body,Vector3(0.082,0.386,0.163),Vector3(0.06,0.023,0.009),accent,"light")
	for side in [-1,1]:
		var suffix = "L" if side<0 else "R"
		_rod(body,Vector3(0.112*side,0.512,0.098),Vector3(0.115*side,0.297,0.14),0.047,INK)
		_box(body,Vector3(0.115*side,0.305,0.143),Vector3(0.061,0.049,0.054),BRASS)
		var arm = _part(body,"Arm"+suffix,Vector3(side*0.235,0.448,0))
		_loft(arm,Vector3.ZERO,[Vector4(-0.337,0.068,0.067,-0.026),Vector4(-0.232,0.076,0.079,-0.016),Vector4(-0.018,0.095,0.107,0),Vector4(0.047,0.066,0.089,0)],c,8)
		_tube(arm,-UP*0.144-Z*0.009,0.094,0.049,CREAM,8)
		_tube(arm,-UP*0.195-Z*0.017,0.087,0.018,textile,8)
		var wrist = _part(arm,"Forearm",Vector3(0,-0.307,-0.026))
		wrist.rotation.x = -0.29
		_tube(wrist,-UP*0.131,0.05,0.28,skin,8,0.068)
		_tube(wrist,-UP*0.064,0.086,0.11,textile,9,0.082)
		_tube(wrist,-UP*0.238,0.058,0.072,WOOD,8,0.064)
		_blob(wrist,Vector3(0,-0.324,0.014),Vector3(0.081,0.149,0.104),COAL)
		for finger in 4:
			_box(wrist,Vector3(-0.007*side,-0.379,finger*0.021-0.016),Vector3(0.045,0.059,0.018),IRON)
		_blob(wrist,Vector3(-side*0.028,-0.331,0.053),Vector3(0.043,0.083,0.054),IRON)
		var leg = _part(n,"Leg"+suffix,Vector3(side*0.102,0.855,0))
		leg.rotation.z = side*0.054
		leg.rotation.y = side*0.119
		_tube(leg,-UP*0.207,0.084,0.442,COAL,9,0.104)
		_box(leg,Vector3(0.075*side,-0.232,0.018),Vector3(0.065,0.154,0.126),IRON)
		var shin = _part(leg,"Shin",Vector3(0,-0.389,0))
		_tube(shin,-UP*0.171,0.059,0.342,COAL,9,0.081)
		_blob(shin,Vector3(0,-0.026,0.066),Vector3(0.132,0.142,0.075),IRON)
		_tube(shin,-UP*0.284,0.082,0.22,WOOD.darkened(0.41),9,0.093)
		_tube(shin,-UP*0.188,0.098,0.036,WOOD,9)
		_box(shin,Vector3(0,-0.39,0.036),Vector3(0.156,0.128,0.257),WOOD.darkened(0.4))
		_box(shin,Vector3(0,-0.438,0.042),Vector3(0.165,0.055,0.27),INK)
		_box(shin,Vector3(0,-0.371,0.137),Vector3(0.154,0.085,0.071),IRON)
	var head = _part(body,"Head",UP*0.751)
	_head(head,variation,skin,hair,c)
	animate(n,0.0,false,false)
	return _finish(n)

func enemy(def:Dictionary,items:Dictionary,preview:=false)->Node3D:
	match Playable.enemy_body(def):
		"actors": return actor(def)
		"enemies": return drone(def)
	var model=prop(def,items.get(def.get("item",""),{}),preview)
	# Scenery colliders would block the enemy's own sight and shots.
	for body in model.find_children("*","StaticBody3D",true,false):
		body.free()
	return model

static func local_box(node:Node3D) -> AABB:
	var bounds = AABB()
	var first = true
	for child in node.find_children("*","MeshInstance3D",true,false):
		# Transparent contact shadows extend beyond the pickable geometry.
		if child.mesh and not (child.mesh is PlaneMesh and child.get_parent()==node):
			var frame = Transform3D.IDENTITY
			var at:Node = child
			while at != null and at != node:
				if at is Node3D: frame = at.transform * frame
				at = at.get_parent()
			var b = frame * child.get_aabb()
			bounds = b if first else bounds.merge(b)
			first = false
	if first: return AABB(Vector3(-0.4,0.2,-0.4),Vector3(0.8,1.4,0.8))
	return bounds.grow(0.055)

func drone(def: Dictionary) -> Node3D:
	var n = Node3D.new()
	var c = Color.from_string(str(def.get("color","")),RUST)
	_contact(n,1.55,0.99)
	var hull = _part(n,"Rotorcraft",UP*1.22)
	_blob(hull,Vector3.ZERO,Vector3(0.67,0.51,0.64),COAL)
	_tube(hull,UP*0.138,0.355,0.196,c,9,0.223,"metal")
	_tube(hull,UP*0.238,0.142,0.019,INK)
	for i in 2:
		var side = i*2-1
		var pos = Vector3(side*0.52,0.045,0)
		_rod(hull,Vector3.ZERO,pos,0.117,IRON)
		_tube(hull,pos-UP*0.03,0.22,0.238,IRON,9,0.243)
		_tube(hull,pos+UP*0.055,0.26,0.108,c,10)
		_tube(hull,pos-UP*0.144,0.159,0.076,LIGHT,10,-1,"light")
		var rotor = _part(hull,"Fan"+str(i),pos+UP*0.153)
		_tube(rotor,UP*0.01,0.046,0.091,INK,8)
		for j in 2:
			_box(rotor,Vector3.ZERO,Vector3(0.631,0.029,0.046),COAL,"",Basis(UP,j*PI*0.5))
		_rod(hull,Vector3(0.152*side,-0.12,-0.075),Vector3(0.254*side,-0.356,-0.045),0.061,COAL)
		_box(hull,Vector3(0.254*side,-0.356,0.015),Vector3(0.061,0.07,0.41),IRON)
	var lens = Basis(X,PI*0.5)
	_tube(hull,Z*0.294,0.188,0.17,INK,10,0.154,"",lens)
	_tube(hull,Z*0.38,0.13,0.036,FLAME,10,-1,"light",lens)
	_tube(hull,Z*0.399,0.069,0.025,LIGHT,10,-1,"light",lens)
	_rod(hull,Vector3(-0.12,0.07,-0.16),Vector3(-0.19,0.48,-0.27),0.022,INK)
	_blob(hull,Vector3(-0.19,0.48,-0.27),Vector3.ONE*0.07,FLAME,7,Basis.IDENTITY,"light")
	return _finish(n)

func animate(model: Node3D, t: float, moving: bool, talking: bool) -> void:
	if model.has_meta("grove_rig"):
		rig.animate(model,t,moving,talking)
		return
	var hull = model.get_node_or_null("Rotorcraft")
	if hull:
		hull.position.y = 1.22+sin(t*2.97)*0.084
		hull.rotation.x = 0.15 if moving else sin(t*2.6)*0.032
		hull.rotation.z = sin(t*2.14)*0.054
		for i in 2:
			hull.get_node("Fan"+str(i)).rotation.y = t*(2*i-1)*30.0
		return
	var body = model.get_node_or_null("Body")
	if not body: return
	t += float(model.get_meta("phase",0.0))
	var stride = sin(t*8.3) if moving else 0.0
	var breath = sin(t*2.4)
	body.position.y = 0.90+breath*0.006+absf(stride)*0.02
	body.rotation.y = stride*0.095
	var head = body.get_node("Head")
	head.rotation.x = (0.047*sin(7*t)+0.028) if talking else 0.023*breath
	head.rotation.y = sin(1.4*t)*0.047
	head.get_node("Eyes").scale.y = 0.029 if fmod(t,3.49)<0.116 else 1.0
	head.get_node("Mouth").scale.y = 1.1+3.2*absf(sin(t*12.7)) if talking else 1.0
	for side in [-1,1]:
		var suffix = "L" if side<0 else "R"
		var leg = model.get_node("Leg"+suffix)
		leg.rotation.x = side*stride*0.45
		leg.get_node("Shin").rotation.x = maxf(0.0,side*stride)*0.48
		var arm = body.get_node("Arm"+suffix)
		arm.rotation.z = side*(0.113+breath*0.014)
		arm.get_node("Forearm").rotation.z = -side*0.21
		arm.rotation.x = side*stride*-0.34+0.044
		arm.get_node("Forearm").rotation.x = (-0.91+0.34*sin(t*4.8)) if talking and side==1 else -0.37+breath*0.06

