extends SceneTree
const Export=preload("res://addons/grove/asset_export.gd")
const Atelier=preload("res://runtime/atelier.gd")
var checks=0
var failed=0
var path="user://atelier-export-%s.zip"%Time.get_ticks_usec()

func expect(ok:bool,why:String):
	checks+=1
	if not ok:
		failed+=1
		printerr("FAILED: "+why)

func _prop(id:String,kind:String,seed:int,slot:int)->Dictionary:
	var spec=Atelier.recipe(kind,seed,"lagoon")
	if slot:
		spec.slot=slot
		spec.collection="Echo"
	return {"name":id,"kind":"box","mesh":spec,"zone":"main","pos":[seed,2],"yaw":45,"scale":1.25}

func _commands(w):
	expect(Export.parse("Add a radio.",w).is_empty(),"ignore unrelated instructions")
	expect(Export.parse("Export the Echo collection as GLB.",w)=={"ids":["a","b"],"levels":[2]},"choose collection")
	expect(Export.parse("Export Echo 2 as GLB",w)=={"ids":["b"],"levels":[2]},"choose member")
	expect(Export.parse("Export props.c as GLB",w).get("ids")==["c"],"choose exact path")
	expect(Export.parse("Export it as GLB",w,{"table":"props","id":"c"}).get("ids")==["c"],"selected prop")
	expect(Export.parse("Export it as GLB",w,{"table":"actors","id":"c"}).has("error"),"no actor substitution")
	expect(Export.parse("Export all assets as GLB with all detail levels",w)=={"ids":["a","b","c","d"],"levels":[2,1,0]},"only Atelier assets")
	for bad in ["Export all assets as GLB to /outside.zip","Export unknown as GLB","Export stone as GLB","Export it as GLB","Export No family as GLB","Export all assets as GLB\nClear all"]:
		expect(Export.parse(bad,w).has("error"),"reject "+bad)
	var broken=w.duplicate(true)
	broken.props.c.name="Echo 1"
	expect(Export.parse("Export Echo 1 as GLB",broken).has("error"),"ambiguous name")
	broken.props.a.finish={"pattern":"basalt"}
	expect("finish" in Export.parse("Export all assets as GLB",broken).get("error",""),"explicit finish refusal")
	broken=w.duplicate(true)
	broken.props.a.mesh.kind="../../hidden"
	expect(Export.parse("Export all assets as GLB",broken).has("error"),"no user paths in filenames")
	for bad in [{},{"ids":["missing"],"levels":[2]},{"ids":[],"levels":[2]},{"ids":["a","a"],"levels":[2]},{"ids":["a"],"levels":[3]}]:
		expect(Export.write(w,bad,path).has("error"),"invalid request")
	expect(not FileAccess.file_exists(path),"failure leaves no output")

func _inspect(bytes:PackedByteArray,file:Dictionary,source:Dictionary):
	var hash=HashingContext.new()
	hash.start(HashingContext.HASH_SHA256)
	hash.update(bytes)
	expect(bytes.size()==file.bytes and hash.finish().hex_encode()==file.sha256,"asset digest")
	expect(bytes.decode_u32(0)==0x46546c67 and bytes.decode_u32(4)==2 and bytes.decode_u32(8)==bytes.size(),"GLB header")
	var stop=20+bytes.decode_u32(12)
	var doc=JSON.parse_string(bytes.slice(20,stop).get_string_from_utf8())
	var payload=bytes.slice(stop+8)
	expect(doc.buffers[0].byteLength==payload.size() and not doc.buffers[0].has("uri"),"embedded data")
	var arrays=[]
	for view in doc.bufferViews:
		arrays.append(payload.slice(view.byteOffset,view.byteOffset+view.byteLength))
	var mesh=Atelier.mesh(source.mesh,int(file.level),Color(source.get("color","#ffffff")))
	var arr=mesh.surface_get_arrays(0)
	expect(arrays[0]==arr[Mesh.ARRAY_VERTEX].to_byte_array() and arrays[1]==arr[Mesh.ARRAY_NORMAL].to_byte_array(),"exact positions and normals")
	expect(arrays[2]==arr[Mesh.ARRAY_TEX_UV].to_byte_array() and arrays[3]==arr[Mesh.ARRAY_COLOR].to_byte_array(),"exact UVs and vertex colors")
	var ids=arrays[4].to_int32_array()
	var positions=arr[Mesh.ARRAY_VERTEX]
	var normals=arr[Mesh.ARRAY_NORMAL]
	var wound=true
	for i in range(0,ids.size(),3):
		var a=positions[ids[i]]
		var cross=(positions[ids[i+1]]-a).cross(positions[ids[i+2]]-a)
		if cross.dot(normals[ids[i]])<=0.0:wound=false
	expect(wound and ids.size()==file.triangles*3,"counterclockwise faces")
	expect(Export._readback(bytes,file),"independent glTF import")
	bytes[23]=bytes[23]^1
	expect(not Export._readback(bytes,file),"detect corruption")

func _bundle(w):
	var before=w.duplicate(true)
	var request=Export.parse("Export all assets as GLB with all detail levels.",w)
	expect(Export.write(w,request,path+".txt").has("error"),"ZIP only")
	var result=Export.write(w,request,path)
	expect(result=={"files":9,"instances":4},"three meshes shared across four placements "+str(result))
	if result.has("error"):return
	expect(before==w,"no world edits")
	var digest=FileAccess.get_sha256(path)
	expect(Export.write(w,request,path).has("error") and FileAccess.get_sha256(path)==digest,"no clobber")
	var reader=ZIPReader.new()
	expect(reader.open(path)==OK,"open archive")
	var manifest=JSON.parse_string(reader.read_file("manifest.json").get_string_from_utf8())
	expect(manifest.format=="grove.atelier/1" and manifest.files.size()==9,"schema")
	expect(manifest.instances[0].files==manifest.instances[1].files,"lock and placement do not duplicate meshes")
	for instance in manifest.instances:
		# JSON numbers load as floats, including originally integral coordinates.
		var original=JSON.parse_string(JSON.stringify(w.props[instance.id],"",true,true))
		expect(instance.pos==original.pos and instance.yaw==original.yaw and instance.scale==original.scale and instance.zone==original.zone,"placement retained")
		expect(instance.record==original and instance.files.size()==3,"exact source record and all bands")
	for f in manifest.files:
		expect(f.path.begins_with("meshes/") and not f.path.contains(".."),"controlled mesh path")
		var found=manifest.instances.filter(func(entry):return f.path in entry.files)
		expect(not found.is_empty(),"a placement references every GLB")
		_inspect(reader.read_file(f.path),f,w.props[found[0].id])
	reader.close()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))

func _limit():
	var w={"props":{}}
	for i in Export.MAX_INSTANCES:
		w.props["test_"+str(i)]=_prop("Instance "+str(i),"plants",3,0)
		w.props["test_"+str(i)].pos=[i%16,floori(i/16.0)]
	var result=Export.write(w,Export.parse("Export all assets as GLB",w),path)
	expect(result=={"files":1,"instances":256},"256 placements share one GLB")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	w.props.extra=_prop("Too many","plants",0,0)
	expect(Export.parse("Export all assets as GLB",w).has("error"),"refuse oversized selection")

func _init():
	var w={"props":{"a":_prop("Echo 1","radios",42,1),"b":_prop("Echo 2","radios",42,2),
		"c":_prop("Planter","plants",3,0),"d":_prop("Chest","cabinets",15,0),"rock":{"name":"Stone"}}}
	w.props.b.pos=[1.5,-3.0]
	w.props.b.scale=0.55
	w.props.b.mesh.locked=true
	w.props.c.color="#79b5fa"
	w.props.d.mesh.inks={"accent":"#ee82cb"}
	_commands(w)
	_bundle(w)
	_limit()
	print("Atelier export · %d checks, %d failures"%[checks,failed])
	quit(int(failed>0))
