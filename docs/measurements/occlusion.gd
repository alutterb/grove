extends SceneTree
## Run in a real drawing viewport. These are submitted objects and triangles,
## independent of GPU depth rejection. See docs/ARCHITECTURE.md.
const A = preload("res://runtime/architecture.gd")
var checks=0
var failures=0

func check(ok:bool,why:String):
	checks+=1
	if not ok:
		failures+=1
		push_error(why)

func _init(): call_deferred("_run")

func _run():
	await _render()
	print("Renderer · ",RenderingServer.get_video_adapter_name())
	print("Occlusion · %d checks, %d failures"%[checks,failures])
	quit(int(failures>0))

func _stats(expect_hidden:bool=false)->Vector2i:
	# Native occluders are built asynchronously. Wait for the scene to
	# settle and allow a bounded number of frames for the first build.
	for i in 16: await RenderingServer.frame_post_draw
	if expect_hidden:
		for i in 90:
			if root.get_render_info(Viewport.RENDER_INFO_TYPE_VISIBLE,Viewport.RENDER_INFO_OBJECTS_IN_FRAME)<35: break
			await RenderingServer.frame_post_draw
	return Vector2i(root.get_render_info(Viewport.RENDER_INFO_TYPE_VISIBLE,Viewport.RENDER_INFO_OBJECTS_IN_FRAME),root.get_render_info(Viewport.RENDER_INFO_TYPE_VISIBLE,Viewport.RENDER_INFO_PRIMITIVES_IN_FRAME))

func _render():
	if DisplayServer.get_name()=="headless":
		check(false,"This check requires a drawing viewport")
		return
	var scene = Node3D.new()
	root.add_child(scene)
	var cam = Camera3D.new()
	cam.position = Vector3(0,1.42,8)
	cam.fov = 54
	scene.add_child(cam)
	cam.current = true
	var mesh = BoxMesh.new()
	mesh.size = Vector3.ONE*0.22
	# A single layer of 35 separate meshes within the camera frustum.
	for x in range(-3,4):
		for y in range(-2,3):
			var probe = MeshInstance3D.new()
			probe.mesh = mesh
			probe.position = Vector3(x*0.32,1.42+y*0.32,0)
			scene.add_child(probe)
	var initial = root.use_occlusion_culling
	for side in ["back","front"]:
		var shell = A.model({"building":{"windows":false,"doors":[side]}})
		scene.add_child(shell)
		root.use_occlusion_culling = false
		var before = await _stats()
		root.use_occlusion_culling = true
		var after = await _stats(side=="back")
		root.use_occlusion_culling = false
		var restored = await _stats()
		print("Door on ",side," · (objects, triangles) off ",before," on ",after," off ",restored)
		check(before.x>=35 and before==restored,"Toggling culling restores submitted geometry")
		if side=="back":
			check(before.x-after.x>=35 and before.y-after.y>=420,"Closed near wall culls the probes")
		else:
			check(before==after,"Open entrance keeps the probes visible")
		shell.free()
	root.use_occlusion_culling = initial
	scene.free()
