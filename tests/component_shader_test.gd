extends SceneTree
## The regular test exercises build, mount, update and rollback. With a
## display the same test additionally compares pixels from rendered frames.
const Style=preload("res://runtime/component_shader.gd")
const BEACON={
	"params":{"target":3,"unused":2},
	"state":{"counter":0},
	"look":{"red":"counter < target","green":"counter >= target","blue":"0",
		"glow":"1","roughness":"0.9","metallic":"0.2","lift":"choose(counter >= target,0.5,0)"}
}
const MOTION={
	"params":{"density":4},
	"look":{
		"red":"clamp(sin(time + tau * u) + cos(x) + 1.2, 0.2, 0.8)",
		"green":"min(1, max(0, sqrt(abs(v - 0.5))))",
		"blue":"saturate(mix(0.3, 1, smoothstep(0, 1, length2(x, z))))",
		"roughness":"mod(floor(density * v), ceil(density)) / density",
		"metallic":"step(0.25, fract(u * density))",
		"glow":"1 + pow(abs(y), 2) + abs(sign(round(x)))",
		"lift":"choose(not (y < 0) and (u >= 0 || x > 2), sin(time + pi * v) * 0.1, 0)"
	}
}
var checks=0
var failures=0
var render_result={}

func check(good:bool,label:String):
	checks+=1
	if not good:
		failures+=1
		printerr("FAILED: ",label)

func _init():
	run.call_deferred()

func run():
	var source=build()
	if source!="":
		mount_test(source)
		if DisplayServer.get_name()!="headless":
			await render_test(source)
	if not render_result.is_empty():
		print("COMPONENT_RENDER ",JSON.stringify(render_result))
	print("Component shaders · %d checks, %d failures · %s"%[checks,failures,DisplayServer.get_name()])
	quit(int(failures>0))

func build()->String:
	for val in [{},{"look":{}},{"state":{"c":0},"use":{"c":"c+1"}}]:
		check(Style.build(val)=={"source":""},"No appearance is a no-op")
	check(Style.build({"look":{"shade":"2","red":"1"}}).has("source"),"Ignore unknown channels")
	for value in [null,1,"",[],{"glow":true},{"red":1},{"red":""},{"blue":"secret"},{"blue":"1.0; discard;"},{"lift":"x.x"},{"glow":"texture(image,u)"},{"red":"slot_0"},{"green":"ALBEDO.r"},{"red":"0 #include test"}]:
		check(Style.build({"look":value}).has("error"),"Reject malformed channel "+str(value))
	for key in ["x","v","time","a\nB","h;{}","a//","_time","abc\n","π",1,"field".repeat(15)]:
		check(Style.build({"look":{"lift":"1"},"params":{key:1}}).has("error"),"Reject invalid name")
	var too_many={}
	for i in 65:too_many["var"+str(i)]=0
	check(Style.build({"look":{"lift":"1"},"state":too_many}).has("source"),"Keep more than 64 inputs")
	check(Style.build({"look":{"blue":"amount"},"params":{"amount":2},"state":{"amount":1}}).has("error"),"Ambiguous input")
	check(Style.build({"look":{"blue":"1"},"params":[]}).has("error"),"Invalid params")
	var out=Style.build(BEACON)
	check(out.has("source"),"Build beacon. "+out.get("error",""))
	if out.has("error"):return ""
	var src=out.source
	check(src.begins_with("shader_type spatial;") and "void vertex()" in src and "void fragment()" in src,"Spatial shader")
	check(src.count("uniform float")==2 and "grove_slot_2" not in src,"Only used inputs")
	check("counter" not in src and "target" not in src,"No project-defined names in source")
	check(Style.build(JSON.parse_string(JSON.stringify(BEACON)))==out,"Round trip")
	var copy=BEACON.duplicate(true)
	copy.state.counter=1
	copy.params={"unused":33,"target":4}
	check(Style.build(copy).source==src,"Value and ordering changes preserve shader")
	var motion=Style.build(MOTION)
	check(motion.has("source"),"Build all operations. "+motion.get("error",""))
	if motion.has("source"):
		check("TIME" in motion.source and "UV" in motion.source and "VERTEX" in motion.source,"Builtins remapped")
	for c in Style.DEFAULTS:
		var single=Style.build({"look":{c:"1"}})
		check(single.has("source") and ("VERTEX.y +=" in single.source)==(c=="lift"),"Individual channel "+c)
	return src

func part(mesh:Mesh)->MeshInstance3D:
	var n=MeshInstance3D.new()
	n.mesh=mesh
	return n

func mount_test(src:String):
	var shape=BoxMesh.new()
	var base=StandardMaterial3D.new()
	var old=StandardMaterial3D.new()
	shape.material=base
	var model=part(shape)
	var child=part(shape)
	var reserved=part(shape)
	reserved.set_meta("skip_finish",true)
	child.material_override=old
	var shadow=part(PlaneMesh.new())
	shadow.mesh.material=StandardMaterial3D.new()
	shadow.mesh.material.transparency=BaseMaterial3D.TRANSPARENCY_ALPHA
	var holder=Node3D.new()
	holder.add_child(shadow)
	holder.add_child(child)
	holder.add_child(reserved)
	holder.add_child(MeshInstance3D.new())
	model.add_child(holder)
	var other=part(shape)
	model.extra_cull_margin=0.25
	var inputs={"counter":1,"target":2,"unused":9}
	Style.mount(model,src,inputs)
	Style.mount(other,src,{"target":6,"counter":4})
	var mat=model.material_override
	var mat2=other.material_override
	check(mat is ShaderMaterial and mat.shader.code==src,"Shader assigned")
	check(child.material_override==mat and reserved.material_override==null,"Nested mesh and opt out")
	check(shadow.material_override==null and shadow.extra_cull_margin==0.0,"Transparent shadow intact")
	check(child.extra_cull_margin==2.0 and model.extra_cull_margin==2.0,"Lift expands culling")
	check(mat2!=mat and mat2.shader==mat.shader,"Shared program, private uniforms")
	check(mat.get_shader_parameter("grove_slot_0")==1.0 and mat.get_shader_parameter("grove_slot_1")==2.0,"Initial inputs")
	inputs.counter=7
	check(mat.get_shader_parameter("grove_slot_0")==1.0,"Input snapshot")
	Style.update(model,inputs)
	check(mat.get_shader_parameter("grove_slot_0")==7.0 and mat2.get_shader_parameter("grove_slot_0")==4.0,"Isolated updated input")
	Style.update(model,{"counter":NAN})
	check(mat.get_shader_parameter("grove_slot_0")==0.0,"Discard nonfinite inputs")
	check(mat.get_shader_parameter("grove_slot_1")==2.0,"Partial updates")
	Style.mount(model,src,inputs)
	Style.clear(model)
	check(model.material_override==null and child.material_override==old,"Remount and clear")
	check(model.extra_cull_margin==0.25 and child.extra_cull_margin==0.0,"Restore culling")
	check(model.get_active_material(0)==base and shape.material==base,"Base material intact")
	Style.mount(model,src,inputs)
	var by_editor=StandardMaterial3D.new()
	child.material_override=by_editor
	child.extra_cull_margin=4.0
	Style.mount(model,"",{})
	check(child.material_override==by_editor and child.extra_cull_margin==4.0,"Respect later editor changes")
	Style.mount(model,src,inputs)
	child.free()
	Style.clear(model)
	Style.clear(model)
	Style.update(model,inputs)
	check(not model.has_meta(Style.KEY),"Clearing twice and freed children")
	var weak=weakref(mat2.shader)
	mat=null
	mat2=null
	model.free()
	other.free()
	check(weak.get_ref()==null,"No retained shader after last model")
	if DisplayServer.get_name()=="headless":
		for i in Style.CACHE_LIMIT+2:
			var next=Style.build({"look":{"red":str(i)}})
			var temp=part(shape)
			Style.mount(temp,next.source,{})
			temp.free()
		check(Style._cache.size()<=Style.CACHE_LIMIT,"Bounded program table")

func snapshot(vp:SubViewport)->Image:
	for i in 4:await process_frame
	await RenderingServer.frame_post_draw
	return vp.get_texture().get_image()

func render_test(src:String):
	var vp=SubViewport.new()
	vp.size=Vector2i(384,192)
	vp.own_world_3d=true
	vp.render_target_update_mode=SubViewport.UPDATE_ALWAYS
	root.add_child(vp)
	var camera=Camera3D.new()
	camera.projection=Camera3D.PROJECTION_ORTHOGONAL
	camera.size=2
	camera.position.z=3
	var env=Environment.new()
	env.background_mode=Environment.BG_COLOR
	env.background_color=Color.BLACK
	env.ambient_light_source=Environment.AMBIENT_SOURCE_DISABLED
	camera.environment=env
	vp.add_child(camera)
	var quad=QuadMesh.new()
	quad.size=Vector2(1,0.7)
	var a=part(quad)
	var b=part(quad)
	a.position.x=-1
	b.position.x=1
	vp.add_child(a)
	vp.add_child(b)
	Style.mount(a,src,{"counter":0,"target":3})
	Style.mount(b,src,{"counter":0,"target":3})
	var before=await snapshot(vp)
	var old_instance=a.material_override
	Style.update(a,{"counter":3})
	var after=await snapshot(vp)
	check(a.material_override==old_instance and old_instance.shader==b.material_override.shader,"No rebuild on update")
	var rendered=0
	var fixed=0
	var raised=0
	for j in 42:
		for i in 70:
			var xx=61+i
			var yy=75+j
			if before.get_pixel(xx,yy).r>0.9 and before.get_pixel(xx,yy).g<0.1:rendered+=1
			if after.get_pixel(xx,yy-48).g>0.9 and after.get_pixel(xx,yy-48).r<0.1:raised+=1
			if before.get_pixel(xx+192,yy).r>0.9 and before.get_pixel(xx+192,yy)==after.get_pixel(xx+192,yy):fixed+=1
	check(rendered==2940,"Red before "+str(rendered))
	check(raised==2940,"Green and lifted after "+str(raised))
	check(fixed==2940,"Other instance unchanged "+str(fixed))
	check(after.get_pixel(96,106).r<0.1 and after.get_pixel(96,106).g<0.1,"Vacated lower pixels")
	var motion=Style.build(MOTION)
	if motion.has("source"):
		Style.mount(a,motion.source,{"density":4})
		var first=await snapshot(vp)
		var later=await snapshot(vp)
		check(first.get_pixel(95,95).b>0.2,"Animated formula reaches pixels")
		check(first.get_data()!=later.get_data(),"Time changes the draw")
	Style.clear(b)
	var final=await snapshot(vp)
	check(final.get_pixel(288,96).r<0.1,"Base material restored")
	render_result={"passed":failures==0,"checks":checks,"samples":2940,"initial_red":rendered,"raised_green":raised,"stable_neighbor":fixed,"shader_sha256":src.sha256_text(),"adapter":RenderingServer.get_video_adapter_name()}
	vp.free()

