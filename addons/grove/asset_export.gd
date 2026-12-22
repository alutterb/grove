@tool
extends RefCounted
## Export an explicit selection of Atelier props. This never follows paths in a
## game record. The host chooses the ZIP destination independently of English.
const Atelier=preload("res://runtime/atelier.gd")
const Graph=preload("res://addons/grove/graph.gd")
const Playable=preload("res://runtime/playable.gd")
const MAX_INSTANCES=256
const MAX_GLB=16*1024*1024
const MAX_ARCHIVE=512*1024*1024
const MAX_MANIFEST=16*1024*1024
const BANDS=["low","mid","high"]
const HELP="Try Export the Echo collection as GLB with all detail levels."
const FORMAT="grove.atelier/1"

static func _error(reason:String)->Dictionary:
	return {"error":reason}

static func _atelier(prop:Variant)->bool:
	return prop is Dictionary and prop.get("mesh") is Dictionary and prop.mesh.get("profile")=="atelier"

static func _complete(prop:Dictionary)->Dictionary:
	return prop.merged({"mesh":Playable.mesh_defaults(prop.mesh)},true)

static func _unquote(label:String)->String:
	if label.length()>=2 and label.begins_with('"') and label.ends_with('"'):
		return label.substr(1,label.length()-2)
	return label

static func parse(text:String,world:Dictionary,focus:Dictionary={}) -> Dictionary:
	var s=text.strip_edges().trim_suffix(".").strip_edges()
	var lower=s.to_lower()
	if not lower.begins_with("export ") or not lower.contains("glb"):return {}
	if s.contains("\n") or s.contains("\r"):return _error("Export one selection at a time. "+HELP)
	var m=RegEx.create_from_string("(?i)^export +(.+?) +as +glb( +with +all +detail +levels)?$").search(s)
	if not m:return _error(HELP)
	var levels=[2,1,0] if m.get_string(2) else [2]
	var props=world.get("props",{})
	var label=m.get_string(1).strip_edges()
	var group=RegEx.create_from_string("(?i)^(?:the +)?(.+?) +(?:collection|family)$").search(label)
	var ids=[]
	if label.to_lower()=="all assets":
		for id in props:
			if _atelier(props[id]):ids.append(id)
	elif group:
		var name=_unquote(group.get_string(1).strip_edges()).to_lower()
		for id in props:
			if _atelier(props[id]) and name and props[id].mesh.get("collection","").to_lower()==name:
				ids.append(id)
	elif label.to_lower() in ["it","the selection","the selected asset","this asset"]:
		if focus.get("table")!="props" or not props.has(focus.get("id")):
			return _error("Select a generated cabinet, radio or plant first.")
		ids.append(focus.id)
	elif label.to_lower().begins_with("props."):
		var hit=Graph.match_id(props,label.substr(6))
		if hit.has("ambiguous"):return _error("Several props match this ID. Use the exact props.id.")
		if hit.has("id"):ids.append(hit.id)
	else:
		var name=_unquote(label).to_lower()
		for id in props:
			if props[id].get("name","").to_lower()==name:ids.append(id)
		if ids.size()>1:return _error("Several props share this name. Use the exact props.id.")
	ids.sort()
	var request={"ids":ids,"levels":levels}
	var problem=_validate(world,request)
	return _error(problem) if problem else request

static func _validate(world:Dictionary,request:Dictionary)->String:
	if request.has("error"):return str(request.error)
	if request.get("levels") not in [[2],[2,1,0]]:return HELP
	if not request.get("ids") is Array or request.ids.is_empty():
		return "No matching generated assets. "+HELP
	if request.ids.size()>MAX_INSTANCES:return "Export up to 256 instances at a time. Try one collection."
	var seen={}
	for id in request.ids:
		if not id is String or seen.has(id):return "Select each generated asset only once."
		seen[id]=true
		var p=world.get("props",{}).get(id)
		if not _atelier(p):return "Choose a generated cabinet, radio or plant. Check props."+id+"."
		p=_complete(p)
		var why=Atelier.validate(p.mesh)
		if why:return "props."+id+" · "+why
		if p.has("finish"):return "GLB cannot preserve the Grove finish shader on props."+id+". Export a copy with its finish cleared."
		if not p.has_all(["zone","name","pos"]) or not p.pos is Array or p.pos.size()!=2:
			return "Incomplete prop placement for "+id+"."
		if not p.get("color","#ffffff") is String or not p.get("color","#ffffff").is_valid_html_color():
			return "Invalid asset tint for "+id+"."
	return ""

static func _digest(bytes:PackedByteArray)->String:
	var ctx=HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	ctx.update(bytes)
	return ctx.finish().hex_encode()

# One mesh, one primitive, one embedded buffer. All sections are naturally
# aligned. glTF uses counterclockwise faces whereas Godot uses clockwise.
static func _encode(mesh:ArrayMesh)->PackedByteArray:
	var arr=mesh.surface_get_arrays(0)
	var indices:PackedInt32Array=arr[Mesh.ARRAY_INDEX]
	for i in range(0,indices.size(),3):
		var index=indices[i+1]
		indices[i+1]=indices[i+2]
		indices[i+2]=index
	var views=[]
	var accessors=[]
	var buffer=PackedByteArray()
	var attrs=[arr[Mesh.ARRAY_VERTEX],arr[Mesh.ARRAY_NORMAL],arr[Mesh.ARRAY_TEX_UV],arr[Mesh.ARRAY_COLOR],indices]
	for i in attrs.size():
		var bytes:PackedByteArray=attrs[i].to_byte_array()
		views.append({"buffer":0,"byteOffset":buffer.size(),"byteLength":bytes.size(),"target":34963 if i==4 else 34962})
		accessors.append({"bufferView":i,"componentType":5125 if i==4 else 5126,"count":attrs[i].size(),"type":["VEC3","VEC3","VEC2","VEC4","SCALAR"][i]})
		buffer.append_array(bytes)
	var lo=Vector3(INF,INF,INF)
	var hi=Vector3(-INF,-INF,-INF)
	for v in attrs[0]:
		lo=lo.min(v)
		hi=hi.max(v)
	accessors[0].min=[lo.x,lo.y,lo.z]
	accessors[0].max=[hi.x,hi.y,hi.z]
	var material=mesh.surface_get_material(0)
	var doc={"asset":{"version":"2.0","generator":"Grove Atelier"},"scene":0,
		"scenes":[{"nodes":[0]}],"nodes":[{"mesh":0,"name":"Solid"}],
		"meshes":[{"primitives":[{"attributes":{"POSITION":0,"NORMAL":1,"TEXCOORD_0":2,"COLOR_0":3},"indices":4,"material":0}]}],
		"materials":[{"pbrMetallicRoughness":{"metallicFactor":material.metallic,"roughnessFactor":material.roughness}}],
		"buffers":[{"byteLength":buffer.size()}],"bufferViews":views,"accessors":accessors}
	return _container(doc,buffer)

static func _container(doc:Dictionary,buffer:PackedByteArray)->PackedByteArray:
	var header=JSON.stringify(doc,"",true,true).to_utf8_buffer()
	while header.size()%4:header.append(32)
	var glb=PackedByteArray()
	glb.resize(20)
	glb.encode_u32(0,0x46546c67)
	glb.encode_u32(4,2)
	glb.encode_u32(8,28+header.size()+buffer.size())
	glb.encode_u32(12,header.size())
	glb.encode_u32(16,0x4e4f534a)
	glb.append_array(header)
	var offset=glb.size()
	glb.resize(offset+8)
	glb.encode_u32(offset,buffer.size())
	glb.encode_u32(offset+4,0x004e4942)
	glb.append_array(buffer)
	return glb

# The original encoder stays byte-identical for earlier art and manifests.
# Rich models use one primitive per material surface, declared in mesh order.
# PNGs are sourced from procedural images before any renderer-side conversion.
class Portable:
	var views=[]
	var accessors=[]
	var images=[]
	var textures=[]
	var materials=[]
	var image_keys={}
	var buffer=PackedByteArray()

	func view(bytes:PackedByteArray,target:=0)->int:
		var item={"buffer":0,"byteOffset":buffer.size(),"byteLength":bytes.size()}
		if target:item.target=target
		views.append(item)
		buffer.append_array(bytes)
		while buffer.size()%4:buffer.append(0)
		return views.size()-1

	func attribute(values,kind:String,items:int)->int:
		var index=kind=="SCALAR"
		var handle=view(values.to_byte_array(),34963 if index else 34962)
		accessors.append({"bufferView":handle,"componentType":5125 if index else 5126,"count":items,"type":kind})
		return accessors.size()-1

	func texture(image:Image,role:String)->int:
		# Use content, not a texture instance ID. Cache eviction must never
		# change the regenerated GLB used for an archive transfer.
		var hash=HashingContext.new()
		hash.start(HashingContext.HASH_SHA256)
		hash.update(image.get_data())
		var identity=role+hash.finish().hex_encode()
		if image_keys.has(identity):return image_keys[identity]
		var png=image.save_png_to_buffer()
		if png.is_empty():return -1
		var idx=images.size()
		images.append({"bufferView":view(png),"mimeType":"image/png","name":role+"_"+str(idx)})
		textures.append({"source":idx})
		image_keys[identity]=idx
		return idx

	func surface(mesh:ArrayMesh,k:int)->Dictionary:
		var arr=mesh.surface_get_arrays(k)
		var vertices:PackedVector3Array=arr[Mesh.ARRAY_VERTEX]
		var indices:PackedInt32Array=arr[Mesh.ARRAY_INDEX]
		var normals:PackedVector3Array=arr[Mesh.ARRAY_NORMAL]
		var tangents:PackedFloat32Array=arr[Mesh.ARRAY_TANGENT]
		var n=vertices.size()
		if n==0 or indices.is_empty() or tangents.size()!=4*n:return {}
		var lo=Vector3(INF,INF,INF)
		var hi=Vector3(-INF,-INF,-INF)
		for i in n:
			var v=vertices[i]
			lo=lo.min(v)
			hi=hi.max(v)
			# SurfaceTool derives tangents after UV rotation and tiling. Keep
			# its OpenGL +Y sign as used by Blender and Godot, orthogonalize
			# xyz again after Godot's normal/tangent attribute quantization.
			var j=i*4
			var t=Vector3(tangents[j],tangents[j+1],tangents[j+2])
			t=t.slide(normals[i]).normalized()
			if not t.is_normalized():return {}
			tangents[j]=t.x
			tangents[j+1]=t.y
			tangents[j+2]=t.z
			if absf(tangents[j+3])!=1.0:return {}
		for i in range(0,indices.size(),3):
			var old=indices[i+1]
			indices[i+1]=indices[i+2]
			indices[i+2]=old
		var position=attribute(vertices,"VEC3",n)
		accessors[position].min=[lo.x,lo.y,lo.z]
		accessors[position].max=[hi.x,hi.y,hi.z]
		var attrs={"POSITION":position,"NORMAL":attribute(normals,"VEC3",n),
			"TEXCOORD_0":attribute(arr[Mesh.ARRAY_TEX_UV],"VEC2",n),
			"COLOR_0":attribute(arr[Mesh.ARRAY_COLOR],"VEC4",n),
			"TANGENT":attribute(tangents,"VEC4",n)}
		var mat=mesh.surface_get_material(k)
		var factors={"metallicFactor":mat.metallic,"roughnessFactor":mat.roughness}
		var record={"name":"Grove "+str(k)+" "+mesh.surface_get_name(k),"pbrMetallicRoughness":factors}
		if mat.albedo_texture:
			var maps=mat.get_meta("grove_maps",{})
			if not maps.has_all(["albedo","normal","orm"]):return {}
			var color=texture(maps.albedo,"Albedo")
			var normal=texture(maps.normal,"Normal")
			var orm=texture(maps.orm,"ORM")
			if mini(color,mini(normal,orm))<0:return {}
			factors.baseColorTexture={"index":color}
			factors.metallicRoughnessTexture={"index":orm}
			record.occlusionTexture={"index":orm}
			record.normalTexture={"index":normal,"scale":mat.normal_scale}
		materials.append(record)
		return {"attributes":attrs,"indices":attribute(indices,"SCALAR",indices.size()),"material":k}

	func document(mesh:ArrayMesh,faces:PackedVector3Array,level:int)->Dictionary:
		var primitives=[]
		for k in mesh.get_surface_count():
			var part=surface(mesh,k)
			if part.is_empty():return {}
			primitives.append(part)
		var node={"mesh":0,"name":"Solid"}
		if faces.size():
			var shared={}
			var points=PackedVector3Array()
			var index=PackedInt32Array()
			for i in range(0,faces.size(),3):
				for j in [0,2,1]:
					var p=faces[i+j]
					if not shared.has(p):
						shared[p]=points.size()
						points.append(p)
					index.append(shared[p])
			# Keep the physical shell accessible to tools without adding a
			# second visible mesh or changing render bounds and triangle counts.
			node.extras={"grove_collision":{"version":1,"mode":"fitted","level":level,"winding":"CCW",
				"positions":points.to_byte_array().to_float32_array(),"indices":index}}
		var doc={"asset":{"version":"2.0","generator":"Grove Atelier"},"scene":0,
			"scenes":[{"nodes":[0]}],"nodes":[node],"meshes":[{"primitives":primitives}],
			"materials":materials,"buffers":[{"byteLength":buffer.size()}],"bufferViews":views,"accessors":accessors}
		if images.size():
			doc.images=images
			doc.textures=textures
		return doc

# Called only with validated recipes by export and by the archive importer.
static func encode_asset(spec:Dictionary,level:int=2,tint:Color=Color.WHITE)->PackedByteArray:
	var mesh=Atelier.mesh(spec,level,tint)
	if not spec.has("surfaces") and not spec.has("collision"):return _encode(mesh)
	var writer=Portable.new()
	var faces=PackedVector3Array()
	var collision_level=0
	if spec.has("collision"):
		faces=Atelier.collision_faces(spec)
		if faces.is_empty() or faces.size()%3:return PackedByteArray()
		collision_level=int(spec.collision.level)
	var doc=writer.document(mesh,faces,collision_level)
	if not doc:return PackedByteArray()
	var bytes=_container(doc,writer.buffer)
	return bytes if bytes.size()<=MAX_GLB else PackedByteArray()

static func _inspect_maps(material,encoded:Dictionary,doc:Dictionary,payload:PackedByteArray)->bool:
	var pbr=encoded.pbrMetallicRoughness
	if not pbr.has("baseColorTexture"):return not material.albedo_texture
	if not encoded.has_all(["normalTexture","occlusionTexture"]) or not pbr.has("metallicRoughnessTexture"):return false
	var orm=int(encoded.occlusionTexture.index)
	if orm!=pbr.metallicRoughnessTexture.index or not material.ao_enabled or not material.normal_enabled:return false
	if not is_equal_approx(material.normal_scale,encoded.normalTexture.scale):return false
	if not material.roughness_texture or not material.metallic_texture:return false
	var slots=[int(pbr.baseColorTexture.index),int(encoded.normalTexture.index),orm]
	var imported=[material.albedo_texture,material.normal_texture,material.ao_texture]
	for j in 3:
		var entry=doc.images[doc.textures[slots[j]].source]
		if entry.mimeType!="image/png" or not imported[j]:return false
		var view=doc.bufferViews[entry.bufferView]
		var image=Image.new()
		if image.load_png_from_buffer(payload.slice(view.byteOffset,view.byteOffset+view.byteLength))!=OK:return false
		if image.get_size()!=Vector2i(imported[j].get_size()):return false
	if material.roughness_texture!=imported[2] or material.metallic_texture!=imported[2]:return false
	return material.ao_texture_channel==BaseMaterial3D.TEXTURE_CHANNEL_RED and material.roughness_texture_channel==BaseMaterial3D.TEXTURE_CHANNEL_GREEN and material.metallic_texture_channel==BaseMaterial3D.TEXTURE_CHANNEL_BLUE

# A glTF viewer ignores unknown extras. A Godot project can opt in explicitly
# when loading a trusted exported model via GLTFDocument.
static func _physical_faces(record:Variant)->PackedVector3Array:
	var empty=PackedVector3Array()
	if not record is Dictionary or record.get("version")!=1 or record.get("winding")!="CCW" or record.get("mode")!="fitted":return empty
	if not Atelier.fitted_level(record.get("level")) or not record.get("positions") is Array or not record.get("indices") is Array:return empty
	var points=record.positions
	var ids=record.indices
	if points.is_empty() or points.size()%3 or points.size()>73728:return empty
	if ids.is_empty() or ids.size()%3 or ids.size()>24576:return empty
	for n in points:
		if not (n is float or n is int) or not is_finite(n):return empty
	var out=PackedVector3Array()
	out.resize(ids.size())
	for i in ids.size():
		var k=ids[i]
		if not (k is float or k is int) or not is_finite(k) or k<0 or k*3>=points.size() or k!=int(k):return empty
		var at=int(k)*3
		var godot_index=i if i%3==0 else (i+1 if i%3==1 else i-1)
		out[godot_index]=Vector3(points[at],points[at+1],points[at+2])
	return out

static func fitted_shape(solid:MeshInstance3D)->ConcavePolygonShape3D:
	if not solid or not solid.has_meta("extras"):return null
	var extras=solid.get_meta("extras")
	if not extras is Dictionary:return null
	var faces=_physical_faces(extras.get("grove_collision"))
	if faces.is_empty():return null
	var shape=ConcavePolygonShape3D.new()
	shape.set_faces(faces)
	return shape

static func _inspect_collision(doc:Dictionary,recipe:Dictionary)->bool:
	var record=doc.nodes[0].get("extras",{}).get("grove_collision")
	if not recipe.has("collision"):return record==null
	var faces=_physical_faces(record)
	return not faces.is_empty() and record.level==recipe.collision.level and faces==Atelier.collision_faces(recipe)

static func _inspect_mesh(mesh:Mesh,entry:Dictionary,doc:Dictionary,payload:PackedByteArray)->bool:
	if not mesh or mesh.get_surface_count()!=doc.meshes[0].primitives.size():return false
	var dims=entry.recipe.size
	if mesh.get_faces().size()!=entry.triangles*3 or not mesh.get_aabb().size.is_equal_approx(Vector3(dims[0],dims[1],dims[2])):return false
	if not _inspect_collision(doc,entry.recipe):return false
	for k in mesh.get_surface_count():
		var arr=mesh.surface_get_arrays(k)
		var n=arr[Mesh.ARRAY_VERTEX].size()
		var p=doc.meshes[0].primitives[k]
		if not n or arr[Mesh.ARRAY_INDEX].size()!=doc.accessors[p.indices].count:return false
		for idx in [Mesh.ARRAY_NORMAL,Mesh.ARRAY_TEX_UV,Mesh.ARRAY_COLOR]:
			if arr[idx]==null or arr[idx].size()!=n:return false
		if p.attributes.has("TANGENT") and (arr[Mesh.ARRAY_TANGENT]==null or arr[Mesh.ARRAY_TANGENT].size()!=n*4):return false
		if not _inspect_maps(mesh.surface_get_material(k),doc.materials[p.material],doc,payload):return false
	return true

# Read back only self-generated data from a private working file. Never feed
# an arbitrary external asset or path to an importer through this routine.
static func _readback(bytes:PackedByteArray,entry:Dictionary)->bool:
	if bytes.size()!=entry.bytes or _digest(bytes)!=entry.sha256:return false
	var reader=GLTFDocument.new()
	var state=GLTFState.new()
	if reader.append_from_buffer(bytes,"",state)!=OK:return false
	var root=reader.generate_scene(state)
	if not root:return false
	var solid=root if root is MeshInstance3D else root.find_child("*",true,false)
	var ok=false
	if solid is MeshInstance3D:
		var doc=state.json
		ok=_inspect_mesh(solid.mesh,entry,doc,bytes.slice(28+bytes.decode_u32(12)))
	root.free()
	return ok

static func _add(pack:ZIPPacker,name:String,data:PackedByteArray)->bool:
	if pack.start_file(name)!=OK:return false
	var result=pack.write_file(data)
	return pack.close_file()==OK and result==OK

static func _build(pack:ZIPPacker,world:Dictionary,request:Dictionary,manifest:Dictionary)->String:
	var keys={}
	var content={}
	var total=0
	for id in request.ids:
		var prop=_complete(world.props[id])
		var spec=prop.mesh
		var tint=Color.from_string(prop.get("color",""),Color.WHITE)
		var recipe=spec.duplicate(true)
		for field in ["locked","slot","collection"]:recipe.erase(field)
		var instance={"id":id,"name":prop.name,"zone":prop.zone,"pos":prop.pos,"scale":prop.get("scale",1),
			"yaw":prop.get("yaw",0),"record":prop,"files":[]}
		for level in request.levels:
			var key=JSON.stringify([recipe,tint.to_html(),level],"",true,true)
			if not keys.has(key):
				var glb=encode_asset(spec,level,tint)
				if glb.is_empty() or glb.size()>MAX_GLB:return "Cannot encode "+id+". Check the model and keep each GLB below 16 MiB."
				var sha=_digest(glb)
				if not content.has(sha):
					total+=glb.size()
					if total>MAX_ARCHIVE:return "Export fewer models. This package exceeds 512 MiB uncompressed."
					var file="meshes/%s-%05d-%s-%s.glb"%[spec.kind,int(spec.seed),sha.left(20),BANDS[level]]
					if not _add(pack,file,glb):return "Cannot write "+file+"."
					manifest.files.append({"path":file,"sha256":sha,"bytes":glb.size(),"triangles":Atelier.count(spec,level),
						"level":level,"kind":spec.kind,"form":Atelier.title(spec),"recipe":recipe,"tint":"#"+tint.to_html(false)})
					content[sha]=file
				keys[key]=content[sha]
			instance.files.append(keys[key])
		manifest.instances.append(instance)
	return ""

static func _verify(path:String,manifest:Dictionary,header:PackedByteArray)->String:
	var reader=ZIPReader.new()
	if reader.open(path)!=OK:return "Cannot reopen the ZIP."
	var problem=""
	var paths=reader.get_files()
	if paths.size()!=manifest.files.size()+1+int("meshes/" in paths) or reader.read_file("manifest.json")!=header:
		problem="The archive manifest did not verify."
	else:
		for file in manifest.files:
			if not _readback(reader.read_file(file.path),file):
				problem="Godot could not verify "+file.path+"."
				break
	reader.close()
	return problem

static func _taken(path:String)->bool:
	var dir=DirAccess.open(path.get_base_dir())
	return not dir or dir.file_exists(path.get_file()) or dir.dir_exists(path.get_file()) or dir.is_link(path.get_file())

static func write(world:Dictionary,request:Dictionary,path:String)->Dictionary:
	var issue=_validate(world,request)
	if issue:return _error(issue)
	if path.get_extension().to_lower()!="zip" or path.get_file().to_lower()==".zip":
		return _error("Choose a new .zip filename.")
	var dest=ProjectSettings.globalize_path(path)
	if not dest.is_absolute_path():dest=DirAccess.open(".").get_current_dir().path_join(dest)
	if _taken(dest):return _error("Choose a new ZIP in an existing folder. No existing file will be replaced.")
	var tmp=dest+".grove-"+str(Time.get_ticks_usec())+".tmp"
	if _taken(tmp):return _error("Temporary path unavailable.")
	var writer=ZIPPacker.new()
	if writer.open(tmp)!=OK:return _error("Cannot open a temporary ZIP in this folder.")
	var manifest={"format":FORMAT,"levels":request.levels,"units":"meters","up":"Y","files":[],"instances":[]}
	issue=_build(writer,world,request,manifest)
	var header=JSON.stringify(manifest,"  ",true,true).to_utf8_buffer()
	if not issue:
		var total=header.size()
		for file in manifest.files:total+=file.bytes
		if total>MAX_ARCHIVE or header.size()>MAX_MANIFEST:issue="Split the selection. Limit the manifest to 16 MiB and the archive to 512 MiB uncompressed."
	if not issue and not _add(writer,"manifest.json",header):issue="Cannot write the manifest."
	if writer.close()!=OK and not issue:issue="Cannot finish the ZIP."
	if not issue:issue=_verify(tmp,manifest,header)
	if not issue and (_taken(dest) or DirAccess.rename_absolute(tmp,dest)!=OK):
		issue="Could not publish a new ZIP at this location."
	if issue:
		DirAccess.remove_absolute(tmp)
		return _error(issue)
	return {"files":manifest.files.size(),"instances":manifest.instances.size()}
