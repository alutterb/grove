extends SceneTree
const Exporter=preload("res://addons/grove/asset_export.gd")
const Atelier=preload("res://runtime/atelier.gd")
const English=preload("res://addons/grove/english.gd")
const Store=preload("res://addons/grove/workspace.gd")
const SOURCE="""Create a design named Portal sized (3, 3, 0.5) at (0, -3).
Add a body box named Piers to Portal at (-1.25, 1.25, 0) sized (0.5, 2.5, 0.5) repeat 2 times by (2.5, 0, 0).
Add a trim box named Lintel to Portal at (0, 2.75, 0) sized (3, 0.5, 0.5).
Add an accent ball named Seal to Portal at (0, 1.5, 0) sized (0.5, 0.5, 0.5).
Apply oak material to Portal with resolution 64 and tiles 3 and rotation 43.
Apply brass material to the trim of Portal with resolution 64 and metallic 0.7 and relief 0.65.
Apply steel material to part Seal of Portal with seed 15 and resolution 64 and roughness 0.5.
Use fitted collision for Portal at mid detail.
Exclude part Seal from collision on Portal."""
var checks=0
var failed=0

func expect(ok:bool,why:String):
	checks+=1
	if not ok:
		failed+=1
		printerr("FAILED: ",why)

func _initialize():
	call_deferred("run")

func _check_bytes(data:PackedByteArray,entry:Dictionary,spec:Dictionary):
	var level=int(entry.level)
	var mesh=Atelier.mesh(spec,level)
	var stop=20+data.decode_u32(12)
	var doc=JSON.parse_string(data.slice(20,stop).get_string_from_utf8())
	var payload=data.slice(stop+8)
	expect(data==Exporter.encode_asset(spec,level),"stable encoding after archive reload")
	expect(doc.meshes[0].primitives.size()==3 and doc.materials.size()==3,"all material slots")
	expect(Exporter._inspect_collision(doc,spec),"same physical shell in each visual mesh")
	for i in 3:
		var p=doc.meshes[0].primitives[i]
		var mat=doc.materials[p.material]
		var src=mesh.surface_get_material(i)
		var arr=mesh.surface_get_arrays(i)
		var pbr=mat.pbrMetallicRoughness
		expect(mat.occlusionTexture.index==pbr.metallicRoughnessTexture.index,"occlusion and metallic-roughness share a map")
		expect(is_equal_approx(mat.normalTexture.scale,src.normal_scale),"normal scale")
		var ids=[pbr.baseColorTexture.index,mat.normalTexture.index,mat.occlusionTexture.index]
		for j in 3:
			var image=doc.images[doc.textures[ids[j]].source]
			var view=doc.bufferViews[image.bufferView]
			var png=payload.slice(view.byteOffset,view.byteOffset+view.byteLength)
			var raw=src.get_meta("grove_maps")[["albedo","normal","orm"][j]]
			expect(not image.has("uri") and image.mimeType=="image/png" and png==raw.save_png_to_buffer(),"exact embedded map")
		var uv_view=doc.bufferViews[doc.accessors[p.attributes.TEXCOORD_0].bufferView]
		expect(payload.slice(uv_view.byteOffset,uv_view.byteOffset+uv_view.byteLength)==arr[Mesh.ARRAY_TEX_UV].to_byte_array(),"transformed UVs")
		var view=doc.bufferViews[doc.accessors[p.attributes.TANGENT].bufferView]
		var frame=payload.slice(view.byteOffset,view.byteOffset+view.byteLength).to_float32_array()
		var ok=frame.size()==arr[Mesh.ARRAY_NORMAL].size()*4
		for k in arr[Mesh.ARRAY_NORMAL].size():
			var offset=4*k
			var tangent=Vector3(frame[offset],frame[offset+1],frame[offset+2])
			if not tangent.is_normalized() or absf(tangent.dot(arr[Mesh.ARRAY_NORMAL][k]))>0.0001 or frame[offset+3]!=arr[Mesh.ARRAY_TANGENT][offset+3]:
				ok=false
		expect(ok,"orthonormal frame with original +Y sign")
	var reader=GLTFDocument.new()
	var state=GLTFState.new()
	expect(reader.append_from_buffer(data,"",state)==OK,"fresh import")
	var scene=reader.generate_scene(state)
	var solid=scene.find_child("Solid",true,false)
	expect(solid and solid.mesh.get_surface_count()==3,"imported geometry and three surfaces")
	if solid:
		var shape=Exporter.fitted_shape(solid)
		expect(shape!=null and shape.get_faces()==Atelier.collision_faces(spec),"extras restore a Godot concave collider")
		if level==0 and shape:await _physics(scene,solid,shape)
		var edited=solid.get_meta("extras").duplicate(true)
		edited.grove_collision.indices[0]=-1
		solid.set_meta("extras",edited)
		expect(not Exporter.fitted_shape(solid),"reject malformed collision reference")
	scene.free()

func _physics(scene,solid,shape):
	var body=StaticBody3D.new()
	var collider=CollisionShape3D.new()
	collider.shape=shape
	body.add_child(collider)
	solid.add_child(body)
	root.add_child(scene)
	await physics_frame
	await physics_frame
	var space=solid.get_world_3d().direct_space_state
	for x in [0.0,-1.25,1.25]:
		var ray=PhysicsRayQueryParameters3D.create(Vector3(x,1.5,2),Vector3(x,1.5,-2))
		var hit=space.intersect_ray(ray)
		expect(hit.is_empty() if x==0.0 else hit.get("collider")==body,"clear center, solid piers")
	root.remove_child(scene)

func run():
	var w=Store.blank()
	var proposal=Store.apply(w,English.plan(SOURCE,w))
	expect(proposal.has("world"),"English assembly "+proposal.get("error",""))
	if proposal.has("world"):
		w=proposal.world
		var spec=w.props.portal.mesh
		var path="user://portable-%s.zip"%Time.get_ticks_usec()
		var request=Exporter.parse("Export Portal as GLB with all detail levels.",w)
		var result=Exporter.write(w,request,path)
		expect(result=={"files":3,"instances":1},"three verified files "+str(result))
		if result.has("files"):
			var zip=ZIPReader.new()
			expect(zip.open(path)==OK,"open published archive")
			var manifest=JSON.parse_string(zip.read_file("manifest.json").get_string_from_utf8())
			expect(manifest.instances[0].record.mesh.collision.exclude==["seal"],"exclusions retained in manifest")
			for entry in manifest.files:
				await _check_bytes(zip.read_file(entry.path),entry,spec)
			zip.close()
			DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
		var plain=spec.duplicate(true)
		plain.erase("surfaces")
		plain.erase("collision")
		expect(Exporter.encode_asset(plain)==Exporter._encode(Atelier.mesh(plain)),"legacy assembly encoder")
		var old=Atelier.recipe("plants",5,"ember")
		expect(Exporter.encode_asset(old)==Exporter._encode(Atelier.mesh(old)),"legacy high plant byte identity")
		for key in ["surfaces","collision"]:
			var single=spec.duplicate(true)
			single.erase(key)
			if key=="collision": single.surfaces.erase("all")
			var bytes=Exporter.encode_asset(single)
			var entry={"bytes":bytes.size(),"sha256":Exporter._digest(bytes),"triangles":Atelier.count(single),"recipe":single}
			expect(Exporter._readback(bytes,entry),"readback without "+key)
	print("Portable export · %d checks, %d failures"%[checks,failed])
	quit(int(failed>0))
