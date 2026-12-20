extends "res://docs/measurements/assembly_gallery.gd"
const Import=preload("res://addons/grove/portable.gd")
const Fit=preload("res://runtime/fitted.gd")
const ORDER=["arcade","lens","lyra","haven","orbit","tide"]
const DIR="res://docs/measurements/"
const TRANSFER="Import material from Filigree onto part Inlays of Arcade."
const RETILE="Set the material tiles of part Inlays of Arcade to 1.5."
const EXPORT="Export all assets as GLB with all detail levels."
const RESTORE="Import designs from Studio.zip."

static func design()->String:
	var lines='Call the game "Arcade".\nDisable combat, inventory, journal and progression.\nStart in Main at (0, 7).\n'
	for id in ORDER:
		var path=DIR+"arcade.txt" if id=="arcade" else (DIR+"05L-"+id+"-first.txt" if id in ["lens","lyra"] else PATH+id+".txt")
		var body=FileAccess.get_file_as_string(path).strip_edges()
		var first=body.get_slice("\n",0)
		if id in ["lens","lyra"]:first=first.replace("at (0, 0)","at (6, 2.5)" if id=="lens" else "at (-5, 2.5)")
		if id=="tide":first=first.replace("at (3, 3)","at (6, -4)")
		lines+=first+body.substr(body.find("\n"))+"\n"
	return lines+FileAccess.get_file_as_string(DIR+"finishes.txt")

var plane:MeshInstance3D
var bounce:DirectionalLight3D

func _run():
	var args=OS.get_cmdline_user_args()
	if args.is_empty():return failed("Provide a new empty output folder.")
	folder=args[0]
	if not DirAccess.dir_exists_absolute(folder) or not DirAccess.get_files_at(folder).is_empty():return failed("Choose an empty output folder.")
	var source=design()
	var blank=Store.blank()
	var w=blank
	for line in [source,TRANSFER,RETILE]:
		var plan=Import.plan(line,w)
		if not plan:plan=English.plan(line,w)
		var result=Store.apply(w,plan)
		if "error" in result:return failed(result.error)
		w=result.world
	var issue=Store.export_world(w,folder.path_join("Arcade.json"))
	if issue:return failed(issue)
	issue=Pack.build(w,folder.path_join("Arcade.pck"))
	if issue:return failed(issue)
	var archive=folder.path_join("Studio.zip")
	var report=Import.Export.write(w,Import.Export.parse(EXPORT,w),archive)
	if report.has("error"):return failed(report.error)
	var readback=Store.apply(blank,Import.plan(RESTORE,blank,{},folder))
	if readback.has("error"):return failed(readback.error)
	var read=readback.world
	var edited=Store.apply(read,English.plan("Apply leather material to the trim of Arcade with seed 18 and tiles 3.",read))
	if edited.has("error"):return failed(edited.error)
	info.brief_sha256=source.sha256_text()
	info.archive_sha256=FileAccess.get_sha256(archive)
	info.pack_sha256=FileAccess.get_sha256(folder.path_join("Arcade.pck"))
	info.world_sha256=FileAccess.get_sha256(folder.path_join("Arcade.json"))
	info.files=report.files
	info.imported=read.props.size()
	var render="--render" in args
	if render:light_table()
	for id in ORDER:
		var phi={"arcade":-0.28,"lens":-0.57,"lyra":-0.33,"haven":-0.39,"tide":0.62,"orbit":-0.49}[id]
		var prop=read.props[id]
		var spec=prop.mesh
		var count_faces=Fit.shape(spec).get_faces()
		if count_faces!=Atelier.collision_faces(w.props[id].mesh):return failed("Physics changed on import.")
		var counts=[]
		var groups=[]
		for level in [2,1,0]:
			counts.append(Atelier.count(spec,level))
			groups.append(Atelier.mesh(spec,level).get_surface_count())
		if render:
			for view in ["plain","pbr","shell","detail"]:
				if not await snapshot(id,prop,phi,view):return failed("Capture failed.")
		info.items.append({"id":id,"parts":spec.design.parts.size(),"counts":counts,"surfaces":groups,"faces":count_faces.size()/3,"level":int(spec.collision.level)})
	info.passed=true
	print("PORTABLE_GALLERY ",JSON.stringify(info))
	if base:base.free()
	quit()


func light_table():
	setup()
	var env=camera.environment
	var sky=Sky.new()
	var sky_material=ProceduralSkyMaterial.new()
	sky_material.sky_top_color=Color("6c87a4")
	sky_material.sky_horizon_color=Color("bec8d6")
	sky_material.ground_horizon_color=Color("928986")
	sky_material.ground_bottom_color=Color("374b62")
	sky.sky_material=sky_material
	env.sky=sky
	env.reflected_light_source=Environment.REFLECTION_SOURCE_SKY
	env.ambient_light_color=Color("e8f2ff")
	env.ambient_light_energy=0.265
	env.background_color=Color("142535")
	plane=base.get_child(4)
	plane.mesh.size=Vector2(180,180)
	var gradient=Gradient.new()
	gradient.colors=PackedColorArray([Color("40576a"),Color("253a48"),Color("142535")])
	gradient.offsets=PackedFloat32Array([0.,0.32,1.])
	var floor_image=GradientTexture2D.new()
	floor_image.fill=GradientTexture2D.FILL_RADIAL
	floor_image.fill_from=Vector2(0.5,0.5)
	floor_image.fill_to=Vector2(0.61,0.5)
	floor_image.gradient=gradient
	floor_image.width=2048
	floor_image.height=2048
	plane.material_override.albedo_color=Color.WHITE
	plane.material_override.albedo_texture=floor_image
	plane.material_override.metallic_specular=0.08
	var key=base.get_child(1)
	key.light_energy=0.56
	key.rotation_degrees=Vector3(-43,-36,0)
	key.light_color=Color("fff0de")
	bounce=base.get_child(2)
	bounce.light_energy=0.48
	bounce.rotation_degrees=Vector3(-21,136,0)
	base.get_child(3).light_energy=0.13

func fit_geometry(spec:Dictionary,view:String):
	piece.material_override=null
	if view=="shell":
		var arrays=[]
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX]=Fit.shape(spec).get_faces()
		var mesh=ArrayMesh.new()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays)
		var shader=Shader.new()
		shader.code=preload("res://addons/grove/atelier_board.gd").GUIDE_SHADER
		var mat=ShaderMaterial.new()
		mat.shader=shader
		piece.mesh=mesh
		piece.material_override=mat
		return
	if view=="plain":
		spec=spec.duplicate(true)
		spec.erase("surfaces")
	piece.mesh=Atelier.mesh(spec,2)

func compose(id:String,spec:Dictionary,phi:float,view:String):
	var dims=Forge.size_of(spec)
	var target=Vector3.UP*dims.y*0.5
	var view_dir=Vector3(0,0.29,1)
	if id=="arcade":view_dir.y=0.155
	piece.rotation.y=phi
	var width=dims.x*absf(cos(phi))+dims.z*absf(sin(phi))
	camera.size=1.11*maxf(width/float(root.size.x)*root.size.y,dims.y+view_dir.y*dims.z)
	if view=="detail":
		var focus={
			"arcade":[Vector3(0.0,3.91,0.55),1.76,-0.39],
			"lens":[Vector3(0,1.10,0.75),1.56,0.38],
			"lyra":[Vector3(-0.41,1.96,0.05),1.10,-0.56],
			"haven":[Vector3(0,1.39,1.0),1.59,0.32],
			"orbit":[Vector3(0,1.64,0.19),1.4,0.66],
			"tide":[Vector3(0.29,1.57,0.5),1.48,-0.27]
		}[id]
		piece.rotation.y=focus[2]
		target=piece.transform*focus[0]
		camera.size=focus[1]
	camera.position=target+view_dir*10
	camera.look_at(target)

func snapshot(id:String,prop:Dictionary,phi:float,view:String):
	fit_geometry(prop.mesh,view)
	compose(id,prop.mesh,phi,view)
	await process_frame
	await RenderingServer.frame_post_draw
	var img=root.get_texture().get_image()
	if img.save_webp(folder.path_join(id+"-"+view+".webp"),true,0.96)!=OK:return false
	info.frames+=1
	return true
