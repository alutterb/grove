extends SceneTree
## Build Workshop Eight from English. No access to the creator's working world.
## With --render capture real frames of each level using a fixed tabletop rig.
const Store=preload("res://addons/grove/workspace.gd")
const Pack=preload("res://addons/grove/pack.gd")
const Atelier=preload("res://runtime/atelier.gd")
const Forge=preload("res://runtime/forge.gd")
const Art=preload("res://runtime/art.gd")
const PATH="res://addons/grove/patterns/"
const PIECES=["orbit","brass","bloom","haven","vector","tide","lens","lyra"]
const English=preload("res://addons/grove/english.gd")

static func commands()->String:
	var source='Call the game "Workshop Eight".\nDisable combat, inventory, journal and progression.\nStart in Main at (0, 7).\n'
	for id in PIECES:
		var path="res://docs/measurements/05L-"+id+"-first.txt" if id in ["lens","lyra"] else PATH+id+".txt"
		var lines=FileAccess.get_file_as_string(path).strip_edges()
		# Retain every local part coordinate. Only the world origin changes.
		if id in ["lens","lyra"]:
			var first=lines.get_slice("\n",0)
			lines=first.replace("at (0, 0)","at (9, -3)" if id=="lens" else "at (9, 3)")+lines.substr(first.length())
		source+=lines+"\n"
	return source
var camera:Camera3D
var piece:MeshInstance3D
var base:Node3D
var info={"items":[],"frames":0}
var folder:String
func _initialize():call_deferred("_run")

func failed(reason):
	printerr("FAILED: ",reason)
	quit(1)

func setup():
	root.msaa_3d=Viewport.MSAA_4X
	base=Node3D.new()
	root.add_child(base)
	camera=Camera3D.new()
	camera.projection=Camera3D.PROJECTION_ORTHOGONAL
	camera.size=3.33
	camera.near=0.1
	camera.far=55.0
	base.add_child(camera)
	var env=Environment.new()
	env.background_mode=Environment.BG_COLOR
	env.background_color=Color("c4cec8")
	env.ambient_light_source=Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color=Color("eff6ff")
	env.ambient_light_energy=0.47
	camera.environment=env
	for settings in [[-46,-32,"fff0dc",0.63],[-32,143,"b8eaff",0.52],[-15,53,"c7e3f7",0.15]]:
		var lamp=DirectionalLight3D.new()
		base.add_child(lamp)
		lamp.rotation_degrees=Vector3(settings[0],settings[1],0.0)
		lamp.light_color=Color(settings[2])
		lamp.light_energy=settings[3]
		if settings[1]==-32:
			lamp.shadow_enabled=true
			lamp.directional_shadow_max_distance=18.0
			lamp.shadow_blur=2.0
			lamp.shadow_bias=0.018
			lamp.shadow_normal_bias=0.6
	var floor_mesh=MeshInstance3D.new()
	floor_mesh.mesh=PlaneMesh.new()
	floor_mesh.mesh.size=Vector2(60,60)
	var mat=StandardMaterial3D.new()
	mat.albedo_color=Color("687981")
	mat.roughness=0.99
	floor_mesh.material_override=mat
	base.add_child(floor_mesh)
	piece=MeshInstance3D.new()
	base.add_child(piece)

func capture(id:String,prop:Dictionary,level:int,phi:float,tag:String):
	var spec=prop.mesh
	piece.mesh=Atelier.mesh(spec,level,Color(prop.color))
	piece.rotation.y=phi
	var size=Forge.size_of(spec)
	var h=size.y*0.5
	var target=Vector3(0,h,0)
	camera.position=target+Vector3(0,2.4,8)
	camera.look_at(target)
	var width=size.x*absf(cos(phi))+size.z*absf(sin(phi))
	camera.size=1.235*maxf(width,0.96*size.y+0.3*maxf(size.x,size.z))
	await process_frame
	await RenderingServer.frame_post_draw
	var img=root.get_texture().get_image()
	var filename=id+"-"+tag+".webp"
	if img.save_webp(folder.path_join(filename),true,0.95)!=OK:return false
	info.frames+=1
	return true

func _run():
	var args=OS.get_cmdline_user_args()
	if args.is_empty():return failed("Pass an empty output directory and optionally --render.")
	folder=args[0]
	if not DirAccess.dir_exists_absolute(folder):return failed("Create a new output directory.")
	if not DirAccess.get_files_at(folder).is_empty():return failed("Choose an empty output directory.")
	var source=commands()
	var w0=Store.blank()
	var result=Store.apply(w0,English.plan(source,w0))
	if result.has("error"):return failed(result.error)
	var w=result.world
	if w.props.size()!=8:return failed("Expected eight authored pieces.")
	var issue=Store.export_world(w,folder.path_join("Workshop-Eight.json"))
	if issue:return failed(issue)
	issue=Pack.build(w,folder.path_join("Workshop-Eight.pck"))
	if issue:return failed(issue)
	info.brief_sha256=source.sha256_text()
	info.pack_sha256=FileAccess.get_sha256(folder.path_join("Workshop-Eight.pck"))
	info.world_sha256=FileAccess.get_sha256(folder.path_join("Workshop-Eight.json"))
	var render="--render" in args
	if render:setup()
	for id in PIECES:
		var phi={"tide":0.61,"haven":-0.19,"vector":-0.60,"brass":-0.57,"orbit":-0.34}.get(id,-0.38)
		var prop=w.props[id]
		var spec=prop.mesh
		var counts=[]
		for level in [2,1,0]:
			counts.append(Atelier.count(spec,level))
			if render and not await capture(id,prop,level,phi,str(level)):return failed("Could not capture "+id)
		if render and not await capture(id,prop,2,2.55,"back"):return failed("Could not capture reverse")
		info.items.append({"id":id,"title":Atelier.title(spec),"record":prop,"counts":counts})
	info.passed=true
	print("ASSEMBLY_GALLERY ",JSON.stringify(info))
	if base:base.free()
	quit()
