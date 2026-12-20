extends SceneTree
## The standard suite uses the headless layer mirror. Run with a desktop
## display to read back real arrays and test rendered layer isolation.
const Atlas=preload("res://runtime/texture_atlas.gd")
const Tile=preload("res://runtime/texture_tile.gd")
const Art=preload("res://runtime/art.gd")
const Forge=preload("res://runtime/forge.gd")
var checks:=0
var failures:=0

func check(ok:bool,label:String)->bool:
	checks+=1
	if not ok:
		failures+=1
		printerr("FAILED: ",label)
	return ok

func _init():
	run.call_deferred()

func run():
	check(Atlas.new(63,4).error!="","Invalid dimensions")
	for n in [-1,0,257]:
		check(Atlas.new(32,n).error!="","Invalid layer count")
	for edge in Tile.SIZES:
		var a=Atlas.new(edge,3)
		if not check(a.error.is_empty(),a.error): continue
		check(a.bytes==Tile.bytes(edge)*3,"Both banks and all mips")
		for bank in [a.color,a.data]:
			check(bank is Texture2DArray and bank.has_mipmaps() and bank.get_format()==Image.FORMAT_RGBA8,"GPU-ready RGBA8 array")
			check(bank.get_layers()==3 and bank.get_width()==edge and bank.get_height()==edge,"Bounded array dimensions")
		check(a.read(0).is_empty(),"Empty layer invisible")
		var model=Node3D.new()
		check(a.bind(model,{},1)==null,"Never bind a missing layer")
		model.free()
		var first=solid(edge,Color.RED)
		var second=solid(edge,Color.BLUE)
		check(a.write(0,first)=="" and a.write(2,second)=="","Fill two layers")
		var saved=second.color.get_data()
		second.color.fill(Color.BLACK)
		check(a.read(2).color.get_data()==saved,"Caller can reuse upload image")
		check(a.write(0,solid(edge,Color.GREEN))=="","Replace one layer")
		check(a.read(2).color.get_data()==saved,"Untouched neighbor")
		check(a.read(0).color.get_pixel(0,0)==Color.GREEN,"Current layer")
		var readback=a.read(0)
		readback.color.fill(Color.BLACK)
		check(a.read(0).color.get_pixel(0,0)==Color.GREEN,"Detached readback")
		check(a.write(-1,first)!="" and a.write(3,first)!="","Bounds")
		for bad in [{},{"color":first.color},{"data":first.data},{"color":first.color,"data":Image.create(edge,edge,false,Image.FORMAT_RGBA8)},{"color":first.color,"data":Image.create(edge,edge,true,Image.FORMAT_RGB8)},solid(16,Color.RED)]:
			check(a.write(0,bad)!="","Refuse malformed pair")
		check(a.read(0).color.get_pixel(0,0)==Color.GREEN,"Invalid second bank leaves first bank alone")
	test_models()
	if DisplayServer.get_name()!="headless": await rendered()
	print("Texture atlas · %d checks, %d failures · %s"%[checks,failures,DisplayServer.get_name()])
	quit(int(failures>0))

func solid(edge:int,tint:Color)->Dictionary:
	var color=Image.create(edge,edge,false,Image.FORMAT_RGBA8)
	color.fill(tint)
	color.generate_mipmaps()
	var data=Image.create(edge,edge,false,Image.FORMAT_RGBA8)
	data.fill(Color(0.5,0.5,1,0))
	data.generate_mipmaps()
	return {"color":color,"data":data}

func test_models():
	var atlas=Atlas.new(64,4)
	var spec={"pattern":"oak","mapping":"triplanar","tiles":3,"rotation":90,"relief":0.42}
	var encoded=Tile.encode(spec,64,"zstd")
	var tile=Tile.decode(encoded,Tile.key(spec,64),64,"zstd")
	if not check(atlas.write(2,tile)=="","Upload an actual Grove finish"): return
	var saved=atlas.read(2)
	for channel in ["color","data"]:
		# GL readback regenerates lower levels on CPU. Compare uploaded
		# base pixels there and sample actual custom mips via shader below.
		var count=tile[channel].get_data_size() if atlas._dummy else 64*64*4
		check(saved[channel].get_data().slice(0,count)==tile[channel].get_data().slice(0,count),"Packed pixels in "+channel)
	var next=solid(64,Color.CYAN)
	check(atlas.write(1,next)=="","Second finish")
	var art=Art.new()
	var record={"kind":"box","mesh":Forge.recipe("vase"),"lod":{"near":5,"far":13}}
	var prop=art.prop(record)
	var other=art.prop(record)
	var first=atlas.bind(prop,spec,2)
	var neighbor=atlas.bind(other,spec,2)
	check(first!=neighbor and first.shader==Atlas.SURFACE,"Independent instance materials")
	check(first.get_shader_parameter("layer")==2 and first.get_shader_parameter("color_bank")==atlas.color and first.get_shader_parameter("data_bank")==atlas.data,"Both arrays bound to layer 2")
	check(first.get_shader_parameter("tiles")==3 and first.get_shader_parameter("triplanar") and is_equal_approx(first.get_shader_parameter("rotation"),PI/2) and is_equal_approx(first.get_shader_parameter("relief"),0.42),"Mapping settings")
	var second=atlas.bind(prop,{"pattern":"ceramic"},1)
	check(prop.get_meta("grove_atlas_slot")==1 and prop.get_meta("grove_finish_spec").pattern=="ceramic","Instance metadata")
	check(not second.get_shader_parameter("triplanar"),"UV mapping")
	for name in ["Solid","SolidMid","SolidFar"]:
		check(prop.get_node(name).get_active_material(0)==second and other.get_node(name).get_active_material(0)==neighbor,"Swap isolates LOD "+name)
	for part in prop.find_children("*","MeshInstance3D",true,false):
		if part.mesh is PlaneMesh:
			check(part.get_active_material(0) is StandardMaterial3D,"Contact shadow untouched")
	Atlas.unbind(prop)
	check(not prop.has_meta("grove_atlas_slot") and not prop.has_meta("grove_finish_spec"),"Detach metadata")
	for name in ["Solid","SolidMid","SolidFar"]:
		check(prop.get_node(name).get_surface_override_material(0)==null and other.get_node(name).get_active_material(0)==neighbor,"Release just the bound model")
	prop.free()
	other.free()
	var subject=MeshInstance3D.new()
	subject.mesh=BoxMesh.new()
	var original=StandardMaterial3D.new()
	subject.set_surface_override_material(0,original)
	# A user-provided opaque override is restored even after a second assignment.
	atlas.bind(subject,spec,2)
	atlas.bind(subject,spec,1)
	Atlas.unbind(subject)
	check(subject.get_active_material(0)==original,"Restore overwritten material")
	atlas.bind(subject,spec,2)
	var external=StandardMaterial3D.new()
	subject.set_surface_override_material(0,external)
	Atlas.unbind(subject)
	check(subject.get_active_material(0)==external,"Retain later external override")
	for mode in ["clear","unlit","other","skip"]:
		var protected:Material=StandardMaterial3D.new()
		match mode:
			"clear": protected.transparency=BaseMaterial3D.TRANSPARENCY_ALPHA
			"unlit": protected.shading_mode=BaseMaterial3D.SHADING_MODE_UNSHADED
			"other": protected=ShaderMaterial.new()
			"skip": subject.set_meta("skip_finish",true)
		subject.set_surface_override_material(0,protected)
		atlas.bind(subject,spec,2)
		check(subject.get_active_material(0)==protected,"Protected material "+mode)
		Atlas.unbind(subject)
	subject.free()

func capture(vp:SubViewport)->Image:
	for i in 4: await process_frame
	await RenderingServer.frame_post_draw
	return vp.get_texture().get_image()

func rendered():
	var vp=SubViewport.new()
	vp.size=Vector2i(512,256)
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
	env.ambient_light_source=Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color=Color.WHITE
	env.ambient_light_energy=1
	camera.environment=env
	vp.add_child(camera)
	var atlas=Atlas.new(256,2)
	check(not atlas._dummy,"GPU readback")
	atlas.write(0,solid(256,Color.RED))
	atlas.write(1,solid(256,Color.BLUE))
	var quad=QuadMesh.new()
	quad.size=Vector2(2,2)
	for i in 2:
		var part=MeshInstance3D.new()
		part.mesh=quad
		part.position.x=2*i-1
		vp.add_child(part)
		atlas.bind(part,{"mapping":"triplanar" if i else "uv","tiles":16,"rotation":37},i)
	var before=await capture(vp)
	atlas.write(0,solid(256,Color.GREEN))
	var after=await capture(vp)
	var unchanged=0
	var correct=0
	var samples=0
	for y in range(2,254,3):
		for x in range(2,254,3):
			samples+=1
			var left=before.get_pixel(x,y)
			var right=before.get_pixel(x+256,y)
			var edited=after.get_pixel(x,y)
			if right==after.get_pixel(x+256,y): unchanged+=1
			if left.r>0.6 and left.b<0.1 and right.b>0.6 and right.r<0.1 and edited.g>0.6 and edited.r<0.1: correct+=1
	print("Rendered · %d/%d correct colors · %d/%d unrelated pixels unchanged · %s"%[correct,samples,unchanged,samples,RenderingServer.get_video_adapter_name()])
	check(correct==samples,"Repeated rotated UV and triplanar atlas colors")
	check(unchanged==samples,"Rendered neighbor unchanged")
	for node in vp.get_children():
		if node is MeshInstance3D: node.free()
	await rendered_mips(vp)
	vp.free()

# Give every level distinct solid texels. A driver which generated its own
# mip chain from the base layer would return the same swatch in every column.
func rendered_mips(vp:SubViewport):
	var page=Atlas.new(64,2)
	var sentinel=Image.create(64,64,true,Image.FORMAT_RGBA8)
	var buf=sentinel.get_data()
	var levels=sentinel.get_mipmap_count()+1
	for m in levels:
		var start=sentinel.get_mipmap_offset(m)
		var end=sentinel.get_mipmap_offset(m+1) if m+1<levels else buf.size()
		for i in range(start,end,4):
			buf[i]=m*30+40
			buf[i+1]=216-m*25
			buf[i+2]=60+m*24
			buf[i+3]=255
	sentinel=Image.create_from_data(64,64,true,Image.FORMAT_RGBA8,buf)
	check(page.write(1,{"data":sentinel,"color":sentinel})=="","Upload custom mip sentinels")
	check(page.write(0,solid(64,Color.BLUE))=="","Update neighboring layer")
	var quad=MeshInstance3D.new()
	quad.mesh=QuadMesh.new()
	quad.mesh.size=Vector2(4,2)
	vp.add_child(quad)
	var mat=ShaderMaterial.new()
	var shader=Shader.new()
	shader.code="""shader_type spatial;
	render_mode unshaded;
	uniform sampler2DArray bank : repeat_enable,filter_linear_mipmap_anisotropic;
	void fragment() {
		float level=floor(UV.x*7.0);
		ALBEDO=textureLod(bank,vec3(0.5,0.5,1.0),level).rgb;
	}
	"""
	mat.shader=shader
	quad.set_surface_override_material(0,mat)
	var error_max=0
	for bank in [page.color,page.data]:
		mat.set_shader_parameter("bank",bank)
		var image=await capture(vp)
		for m in levels:
			var x=int((m+0.5)*image.get_width()/levels)
			var c=image.get_pixel(x,image.get_height()>>1)
			var index=sentinel.get_mipmap_offset(m)
			var diff=maxi(absi(buf[index]-c.r8),maxi(absi(buf[index+1]-c.g8),absi(buf[index+2]-c.b8)))
			error_max=maxi(error_max,diff)
			check(diff<=5,"Rendered sentinel mip "+str(m))
	print("Mips · %d levels per bank · %d maximum channel error out of 255"%[levels,error_max])
