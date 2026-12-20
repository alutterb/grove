extends SceneTree
## Material study. Three component definitions arrive through the ordinary
## English parser. The turntable uses dense reference spheres and studio lights.
const Style=preload("res://runtime/component_shader.gd")
const Components=preload("res://runtime/components.gd")
const English=preload("res://addons/grove/english.gd")
const Store=preload("res://addons/grove/workspace.gd")
const NAMES=["Tide","Flare","Prism"]
const COLORS=["70dfcf","ffb273","d2a5ff"]
const FRAMES=200
var stage=Node3D.new()
var script_inputs={}
var sources={}
var orbs=[]
var hoops=[]
var hud=CanvasLayer.new()
var line
var checks=0
var errors=[]

func _init():
	run.call_deferred()

func check(ok:bool,label:String)->bool:
	checks+=1
	if not ok:errors.append(label)
	return ok

func surface(parent:Node3D,shape:Mesh,at:Vector3,col:String,metal:float=0.0,energy:float=0.0)->MeshInstance3D:
	var mat=StandardMaterial3D.new()
	mat.albedo_color=Color(col)
	mat.roughness=0.34
	mat.metallic=metal
	if energy>0:
		mat.emission_enabled=true
		mat.emission=Color(col)
		mat.emission_energy_multiplier=energy
	shape.material=mat
	var target=MeshInstance3D.new()
	target.mesh=shape
	target.position=at
	parent.add_child(target)
	return target

func ring(base:Node3D,r:float,y:float,w:float,tint:String,shine:float=0.0):
	var torus=TorusMesh.new()
	torus.rings=140
	torus.ring_segments=8
	torus.inner_radius=r-w
	torus.outer_radius=r+w
	return surface(base,torus,Vector3.UP*y,tint,0.6,shine)

func lathe(base:Node3D,top:float,bottom:float,y:float,h:float,tint:String):
	var disk=CylinderMesh.new()
	disk.radial_segments=112
	disk.top_radius=top
	disk.bottom_radius=bottom
	disk.height=h
	return surface(base,disk,Vector3.UP*y,tint,0.65)

func light(col:String,power:float,angles:Vector3):
	var sun=DirectionalLight3D.new()
	stage.add_child(sun)
	sun.rotation_degrees=angles
	sun.light_color=Color(col)
	sun.light_energy=power
	sun.light_angular_distance=8
	sun.light_specular=0.045 if power>1 else 0.0

func title(txt:String,at:Vector2,width:int,size:int,col:String,center:bool=false,weight:int=500,face:String="Inter"):
	var lbl=Label.new()
	var font=SystemFont.new()
	font.font_names=PackedStringArray([face])
	font.font_weight=weight
	lbl.add_theme_font_override("font",font)
	lbl.add_theme_font_size_override("font_size",size)
	lbl.add_theme_color_override("font_color",Color(col))
	lbl.position=at
	lbl.size.x=width
	lbl.text=txt
	lbl.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER if center else HORIZONTAL_ALIGNMENT_LEFT
	hud.add_child(lbl)
	return lbl

func bar(x:float,y:float,width:float,height:float,col:String)->ColorRect:
	var rect=ColorRect.new()
	rect.position=Vector2(x,y)
	rect.size=Vector2(width,height)
	rect.color=Color(col)
	hud.add_child(rect)
	return rect

func room():
	root.content_scale_size=Vector2i(1280,800)
	root.msaa_3d=Viewport.MSAA_4X
	root.add_child(stage)
	root.add_child(hud)
	var eye=Camera3D.new()
	stage.add_child(eye)
	eye.projection=Camera3D.PROJECTION_ORTHOGONAL
	eye.size=5.1
	eye.position=Vector3(0,1.43,8)
	eye.look_at(Vector3(0,0.02,0))
	var env=Environment.new()
	env.background_mode=Environment.BG_COLOR
	env.background_color=Color("10191e")
	env.ambient_light_source=Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color=Color("d3e5ff")
	env.ambient_light_energy=0.48
	eye.environment=env
	light("fff4df",1.4,Vector3(-43,-34,0))
	light("9dd7ff",1.8,Vector3(-28,142,0))
	light("f0cfde",0.45,Vector3(12,-72,0))
	bar(59,111,1162,1,"34464c")
	title("Shader studies",Vector2(58,25),680,48,"eef8f6",false,630)
	title("G R O V E    /    C O M P O N E N T S      0 7",Vector2(709,57),554,16,"9fbabc",true,500,"DM Mono")
	line=bar(59,110,1,2,"8edac9")

func aura(base:Node3D,accent:String):
	var ramp=Gradient.new()
	var c=Color(accent)
	ramp.offsets=PackedFloat32Array([0.0,0.5,0.72,1.0])
	ramp.colors=PackedColorArray([Color(c,0.22),Color(c,0.13),Color(c,0.032),Color(c,0.0)])
	var paint=GradientTexture2D.new()
	paint.gradient=ramp
	paint.width=512
	paint.height=512
	paint.fill=GradientTexture2D.FILL_RADIAL
	paint.fill_from=Vector2(0.5,0.5)
	paint.fill_to=Vector2(0.5,1.0)
	var plane=QuadMesh.new()
	plane.size=Vector2(3.0,3.0)
	var disc=surface(base,plane,Vector3(0,-0.18,-3),"ffffff")
	var mat=plane.material
	mat.shading_mode=BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency=BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_texture=paint
	disc.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

func sample(i:int,source:String):
	var label=NAMES[i]
	var accent=COLORS[i]
	var base=Node3D.new()
	stage.add_child(base)
	base.position.x=2.48*(i-1)
	aura(base,accent)
	var shadow=lathe(base,1.03,1.05,-1.158,0.03,"10191d")
	shadow.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	lathe(base,0.96,1.0,-1.111,0.07,"304351")
	lathe(base,0.90,0.96,-1.032,0.11,"1a2633")
	lathe(base,0.90,0.90,-0.962,0.04,"344855")
	lathe(base,0.86,0.86,-0.935,0.016,"121820")
	ring(base,0.93,-1.084,0.010,accent,0.68)
	ring(base,0.876,-0.943,0.008,"abc5cc",0.15)
	ring(base,0.74,-0.928,0.006,accent,0.8)
	ring(base,0.57,-0.926,0.008,accent,0.35)
	var glow=OmniLight3D.new()
	glow.light_color=Color(accent)
	glow.omni_range=1.56
	glow.light_energy=1.1
	glow.light_specular=0.18
	glow.position.y=-0.74
	base.add_child(glow)
	var model=MeshInstance3D.new()
	var ball=SphereMesh.new()
	ball.radius=0.54
	ball.height=1.08
	ball.radial_segments=108
	ball.rings=60
	# Match the ordinary Grove sphere's object-space position and diameter.
	var dense=ArrayMesh.new()
	var arr=ball.get_mesh_arrays()
	var points=arr[Mesh.ARRAY_VERTEX]
	for j in points.size():points[j].y+=0.53
	arr[Mesh.ARRAY_VERTEX]=points
	dense.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arr)
	model.mesh=dense
	base.add_child(model)
	model.scale=Vector3.ONE*1.57
	model.position.y=0.35-0.53*1.57
	model.name=label
	Style.mount(model,source,{"rate":1,"contrast":1})
	check(model.material_override.shader.code==source,"Renderer received "+label+" shader")
	orbs.append(model)
	var hoop=ring(base,1.036,0.35,0.007,accent,0.34)
	hoops.append(hoop)
	var center=640.0+base.position.x/5.1*800
	bar(center-13,632,26,2,accent)
	title(label,Vector2(center-165,647),330,32,"e9efed",true,580)
	title(["S I N E    F L O W","R A D I A L    W A V E","L A T T I C E"][i],Vector2(center-165,701),330,15,accent,true,500,"DM Mono")

func finish():
	var report={"checks":checks,"passed":not errors,"errors":errors,"inputs":script_inputs,"programs":sources,"draws":Engine.get_frames_drawn(),"adapter":RenderingServer.get_video_adapter_name()}
	print("SHADER_STUDY ",JSON.stringify(report))
	# Leave mounted nodes through the final draw. SceneTree releases them on exit.
	if not stage.is_inside_tree():stage.free()
	if not hud.is_inside_tree():hud.free()
	quit(int(not errors.is_empty()))

func run():
	var world=Store.blank()
	var shaders=[]
	for label in NAMES:
		var path="res://docs/measurements/07-"+label+".txt"
		var request=FileAccess.get_file_as_string(path)
		script_inputs[label]=FileAccess.get_sha256(path)
		var result=Store.apply(world,English.plan(request,world))
		if not check(result.has("world"),label+". "+result.get("error","Apply")):return finish()
		world=result.world
		var name=label.to_lower()
		if not check(world.bindings.get(name+"orb",{}).get("component")==name,"Binding "+name):return finish()
		var program=Components.compile_component(world.components[name])
		if not check(program.has("shader"),program.get("error","Compile "+name)):return finish()
		sources[label]=program.shader.sha256_text()
		shaders.append(program.shader)
	check(world.props.size()==3 and world.components.size()==3,"Three distinct components")
	if DisplayServer.get_name()=="headless":return finish()
	room()
	for i in NAMES.size():sample(i,shaders[i])
	var args=OS.get_cmdline_user_args()
	var frames=10 if "--still" in args else FRAMES
	for f in frames:
		var t=f/float(FRAMES)*TAU
		line.size.x=1162*(f+1.0)/FRAMES
		for i in orbs.size():
			var phase=t+i*2.09
			orbs[i].rotation.y=sin(phase)*0.34
			orbs[i].position.y=0.35-0.53*1.57+0.036*sin(phase*2)
			hoops[i].rotation.z=0.42*cos(phase)+0.16
			hoops[i].rotation.x=0.16*sin(phase)+0.1
			hoops[i].position.y=0.35+0.036*sin(phase*2)
		await process_frame
	if "--still" in args and args.size()>1:
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png(args[1])
	finish()

