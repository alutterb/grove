extends SceneTree
## Rebuild all 48 catalog plates from Grove language and the shipped runtime.
## godot --audio-driver Dummy --resolution 832x624 --script docs/measurements/tower_catalog.gd
## Append -- gallery 8 to regenerate a single plate.
const English=preload("res://addons/grove/english.gd")
const Store=preload("res://addons/grove/workspace.gd")
const Art=preload("res://runtime/art.gd")
const Architecture=preload("res://runtime/architecture.gd")
const FOLDER="res://docs/measurements/08-towers"
const SIZE=Vector2i(832,624)
const BG=Color("0d3037")
const GRID="""
shader_type spatial;
render_mode ambient_light_disabled, specular_disabled;
uniform vec3 backdrop : source_color;
uniform vec3 glow : source_color;
uniform vec3 grid_color : source_color;
varying vec2 at;
void vertex(){
	at = (MODEL_MATRIX * vec4(VERTEX,1.0)).xz;
}
float lines(vec2 coord){
	vec2 d = abs(fract(coord-0.5)-0.5) / max(fwidth(coord),vec2(0.000001));
	return 1.0-smoothstep(0.0,1.6,min(d.x,d.y));
}
void fragment(){
	vec2 screen = abs(SCREEN_UV-0.5)*2.0;
	float fade = 1.0 - smoothstep(0.64,1.0,length(screen*screen));
	float halo = (1.0-smoothstep(0.0,0.63,length(SCREEN_UV-vec2(0.5,0.53)))) * fade;
	float minor = lines(at*0.5);
	float major = lines(at*0.125);
	vec3 color = mix(backdrop,glow,halo);
	color = mix(color,grid_color,fade*(0.049*minor+0.074*major));
	ALBEDO = color*0.27*fade;
	EMISSION = color-ALBEDO;
}
void light(){
	DIFFUSE_LIGHT += vec3(ATTENUATION*PI);
}
"""
var view=SubViewport.new()
var camera=Camera3D.new()
var art=Art.new()

func _init():
	call_deferred("_run")

func _sun(color:Color,energy:float,angles:Vector3,shadow:bool=false):
	var light=DirectionalLight3D.new()
	light.light_color=color
	light.light_energy=energy
	light.rotation_degrees=angles
	light.light_specular=0.08
	light.light_cull_mask=3 if shadow else 1
	if shadow:
		light.shadow_enabled=true
		light.directional_shadow_mode=DirectionalLight3D.SHADOW_ORTHOGONAL
		light.directional_shadow_max_distance=190.0
		light.shadow_bias=0.023
		light.shadow_normal_bias=0.4
	view.add_child(light)

func _studio():
	view.size=SIZE*2
	view.render_target_update_mode=SubViewport.UPDATE_DISABLED
	view.world_3d=World3D.new()
	view.msaa_3d=Viewport.MSAA_4X
	root.add_child(view)
	camera.projection=Camera3D.PROJECTION_ORTHOGONAL
	camera.far=350
	var env=Environment.new()
	env.background_mode=Environment.BG_COLOR
	env.background_color=BG
	env.ambient_light_source=Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color=Color("b6d2e5")
	env.ambient_light_energy=0.41
	env.reflected_light_source=Environment.REFLECTION_SOURCE_DISABLED
	camera.environment=env
	view.add_child(camera)
	_sun(Color("ffdfb2"),1.00,Vector3(-49,-8,0),true)
	_sun(Color("8ed9ff"),0.395,Vector3(-21,96,0))
	_sun(Color("80ffe5"),0.65,Vector3(-19,153,0))
	var plane=MeshInstance3D.new()
	plane.layers=2
	plane.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	plane.mesh=PlaneMesh.new()
	plane.mesh.size=Vector2(900,900)
	plane.position.y=-0.191
	var material=ShaderMaterial.new()
	material.shader=Shader.new()
	material.shader.code=GRID
	material.set_shader_parameter("backdrop",Color("113138"))
	material.set_shader_parameter("glow",Color("1d4851"))
	material.set_shader_parameter("grid_color",Color("72b5be"))
	plane.material_override=material
	view.add_child(plane)

func _frame(tower:Node3D,count:int):
	var tilt=deg_to_rad(15.5+8*exp(-0.29*(count-1)))
	var yaw=deg_to_rad(29.5)
	var basis=Basis(Vector3.UP,yaw)*Basis(Vector3.RIGHT,-tilt)
	var bounds=Rect2()
	for p in tower.get_children():
		for part in p.find_children("*","MeshInstance3D",true,false):
			var transform=basis.inverse()*part.global_transform.basis
			var origin=basis.inverse()*part.global_position
			var box=part.get_aabb()
			for i in 8:
				var corner=origin+transform*box.get_endpoint(i)
				bounds=bounds.expand(Vector2(corner.x,corner.y))
	camera.size=maxf(bounds.size.y,bounds.size.x*SIZE.y/SIZE.x)*1.135
	var pt=bounds.get_center()
	camera.transform=Transform3D(basis,basis*Vector3(pt.x,pt.y,105))

func _plate(style:String,count:int)->bool:
	var brief="Build a %d-story %s building named Ray at (0, 0).\nStart in Main at (0, 2)."%[count,style]
	var seed=Store.blank()
	var result=Store.apply(seed,English.plan(brief,seed))
	if not result.has("world"):
		push_error(brief+" "+str(result.get("error","No world")))
		return false
	var w=result.world
	if w.props.size()!=count*5-3:
		push_error("Unexpected number of tower pieces.")
		return false
	var tower=Node3D.new()
	view.add_child(tower)
	for p in w.props.values():
		var piece=art.prop(p)
		piece.position=Vector3(p.pos[0],p.elevation,p.pos[1])
		piece.rotation_degrees.y=p.yaw
		tower.add_child(piece)
	_frame(tower,count)
	view.render_target_update_mode=SubViewport.UPDATE_ONCE
	await RenderingServer.frame_post_draw
	var image=view.get_texture().get_image()
	tower.free()
	if not image or image.is_empty():
		push_error("Run with the compatibility renderer and a display.")
		return false
	image.convert(Image.FORMAT_RGB8)
	image.resize(SIZE.x,SIZE.y,Image.INTERPOLATE_LANCZOS)
	var path=FOLDER.path_join("%s-%d.webp"%[style,count])
	var status=image.save_webp(path,true,0.955)
	if status!=OK:
		push_error(error_string(status))
		return false
	print(path,"  ",w.props.size()," pieces")
	return true

func _run():
	var args=OS.get_cmdline_user_args()
	if args.size() and (args.size()!=2 or args[0] not in Architecture.STYLES or int(args[1])<1 or int(args[1])>12):
		push_error("Optional arguments: style stories")
		quit(1)
		return
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(FOLDER))
	_studio()
	var ok=true
	for style in Architecture.STYLES:
		if args.size() and args[0]!=style: continue
		for n in range(1,13):
			if args.size() and int(args[1])!=n: continue
			if not await _plate(style,n):
				ok=false
				break
		if not ok: break
	view.free()
	quit(int(not ok))
