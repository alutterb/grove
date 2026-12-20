@tool
extends RefCounted
## Static GLB 2.0 geometry reader. Only bytes from one bounded file are
## consumed. No import plugins, scenes, scripts, images or external resources.
## read_scene pins a checked, visual-only Godot scene instead.
const Forge=preload("res://runtime/forge.gd")
const SceneArt=preload("res://runtime/scene_art.gd")
const Recovery=preload("res://addons/grove/recovery.gd")
const MAX_BYTES=8*1024*1024
const MAX_JSON=1024*1024
const MAX_VERTS=24576

static func _error(message:String)->Dictionary:
	return {"error":message}

static func _uint(value:Variant, upper:int, lower:=0)->bool:
	return Forge._number(value,lower,upper,true)

static func _finite(a:Variant,n:int,limit:=10000.0)->bool:
	if not a is Array or a.size()!=n: return false
	for k in a:
		if not Forge._number(k,-limit,limit): return false
	return true

static func _local(value:Variant,depth:=0)->bool:
	if depth>32: return false
	if value is Dictionary:
		for key in value:
			if key in ["uri","extensions","extensionsUsed","extensionsRequired","script"]: return false
			if not _local(value[key],depth+1): return false
	elif value is Array:
		for sub in value:
			if not _local(sub,depth+1): return false
	return true

static func _transform(node:Dictionary)->Variant:
	if "matrix" in node:
		for k in ["translation","rotation","scale"]:
			if k in node: return null
		var m=node.matrix
		if not _finite(m,16) or m[3]!=0 or m[7]!=0 or m[11]!=0 or m[15]!=1: return null
		return Transform3D(Vector3(m[0],m[1],m[2]),Vector3(m[4],m[5],m[6]),Vector3(m[8],m[9],m[10]),Vector3(m[12],m[13],m[14]))
	var s=node.get("scale",[1,1,1])
	var t=node.get("translation",[0,0,0])
	var q=node.get("rotation",[0,0,0,1])
	if not _finite(s,3) or not _finite(t,3) or not _finite(q,4,1.0): return null
	var quat=Quaternion(q[0],q[1],q[2],q[3])
	if absf(quat.length()-1.0)>0.0001: return null
	return Transform3D(Basis(quat.normalized())*Basis.from_scale(Vector3(s[0],s[1],s[2])),Vector3(t[0],t[1],t[2]))

static func _access(doc:Dictionary,key:Variant,kind:String)->Dictionary:
	if not _uint(key,doc.accessors.size()-1): return {}
	var a=doc.accessors[int(key)]
	if not a is Dictionary or not a.get("type") is String or a.type!=kind or "sparse" in a or not a.get("normalized",false) is bool or a.get("normalized",false): return {}
	if not _uint(a.get("count"),MAX_VERTS,1) or not _uint(a.get("bufferView"),doc.bufferViews.size()-1): return {}
	var view=doc.bufferViews[int(a.bufferView)]
	if not view is Dictionary or not _uint(view.get("buffer"),0): return {}
	var code=a.get("componentType")
	if not _uint(code,5126): return {}
	var unit:int={5121:1,5123:2,5125:4,5126:4}.get(int(code),0)
	if not unit or (kind=="SCALAR")==(code==5126): return {}
	var width=unit*int({"VEC3":3,"VEC2":2,"SCALAR":1}[kind])
	var stride=view.get("byteStride",width)
	if not _uint(stride,252,width) or int(stride)%unit!=0: return {}
	var first=view.get("byteOffset",0)
	var offset=a.get("byteOffset",0)
	var length=view.get("byteLength")
	if not _uint(first,MAX_BYTES) or not _uint(offset,MAX_BYTES) or not _uint(length,MAX_BYTES,1): return {}
	if int(first+offset)%unit!=0 or first+length>doc.buffers[0].byteLength or offset+(a.count-1)*stride+width>length: return {}
	return {"start":int(first+offset),"stride":int(stride),"count":int(a.count),"unit":unit}

static func read_glb(path:String,credit:String)->Dictionary:
	credit=credit.strip_edges()
	if not Forge.credit_ok(credit): return _error("Give the creator and usage basis in 3–240 characters.")
	if path.get_extension().to_lower()!="glb": return _error("Choose a .glb mesh.")
	var f=FileAccess.open(path,FileAccess.READ)
	if not f: return _error("Could not read the selected file.")
	var n=f.get_length()
	if n<32 or n>MAX_BYTES: return _error("Choose a GLB up to 8 MiB.")
	var raw=f.get_buffer(n)
	f.close()
	if raw.size()!=n or raw.decode_u32(0)!=0x46546c67 or raw.decode_u32(4)!=2 or raw.decode_u32(8)!=n:
		return _error("Expected a complete GLB 2.0 file.")
	var j=raw.decode_u32(12)
	if j<4 or j>MAX_JSON or j%4 or j+28>=n or raw.decode_u32(16)!=0x4e4f534a:
		return _error("Invalid GLB JSON chunk or manifest exceeds 1 MiB.")
	var b=raw.decode_u32(20+j)
	if b%4 or j+28+b!=n or raw.decode_u32(24+j)!=0x004e4942:
		return _error("Expected a single embedded binary chunk.")
	var reader=JSON.new()
	if reader.parse(raw.slice(20,20+j).get_string_from_utf8())!=OK or not reader.data is Dictionary:
		return _error("Invalid GLB manifest.")
	var doc=reader.data
	if not doc.get("asset") is Dictionary or not doc.asset.get("version") is String or doc.asset.version!="2.0" or not _local(doc):
		return _error("Use local GLB 2.0 geometry without URIs or extensions.")
	for k in ["skins","animations","cameras"]:
		if doc.has(k): return _error("Export an unrigged static object without animation or cameras.")
	for k in ["scenes","nodes","meshes","buffers"]:
		if not doc.get(k) is Array or doc[k].size()!=1 or not doc[k][0] is Dictionary:
			return _error("Export one scene with one root mesh, joined as a single object.")
	if not _uint(doc.get("scene",0),0) or not doc.scenes[0].get("nodes") is Array or doc.scenes[0].nodes.size()!=1 or not _uint(doc.scenes[0].nodes[0],0):
		return _error("Expected a single root mesh in the scene.")
	for k in ["bufferViews","accessors"]:
		if not doc.get(k) is Array or doc[k].is_empty() or doc[k].size()>512: return _error("Check the mesh data tables.")
	if not _uint(doc.buffers[0].get("byteLength"),b,maxi(b-3,1)): return _error("Embedded buffer length mismatch.")
	var node=doc.nodes[0]
	if not _uint(node.get("mesh"),0) or node.has("children") or node.has("skin") or node.has("weights") or doc.meshes[0].has("weights"):
		return _error("Use one mesh with no children, skins or morphs.")
	var frame=_transform(node)
	if frame==null or absf(frame.basis.determinant())<1.0e-12: return _error("Invalid or collapsed mesh transform.")
	var prims=doc.meshes[0].get("primitives")
	if not prims is Array or prims.size()<1 or prims.size()>64:
		return _error("Expected 1–64 triangle primitives.")
	var bin=raw.slice(28+j)
	var corners=PackedVector3Array()
	var coords=PackedVector2Array()
	var total_verts=0
	var palette=[]
	for p in prims:
		if not p is Dictionary or not _uint(p.get("mode",4),4,4) or not p.get("attributes") is Dictionary or p.has("targets"):
			return _error("Use triangle lists without morphs.")
		var a=p.attributes
		var pos=_access(doc,a.get("POSITION"),"VEC3")
		if pos.is_empty(): return _error("Check POSITION. Use complete float32 VEC3 data.")
		total_verts+=pos.count
		if total_verts>MAX_VERTS: return _error("More than 24,576 source vertices.")
		var uv={}
		if a.has("TEXCOORD_0"):
			uv=_access(doc,a.TEXCOORD_0,"VEC2")
			if uv.is_empty() or uv.count!=pos.count: return _error("Check TEXCOORD_0. Use float32 VEC2 for each vertex.")
		var indices={}
		if p.has("indices"):
			indices=_access(doc,p.indices,"SCALAR")
			if indices.is_empty(): return _error("Expected an unsigned 8, 16 or 32 bit index buffer.")
		var count=indices.get("count",pos.count)
		if count%3!=0 or count+corners.size()>Forge.MAX_TRIANGLES*3: return _error("Use complete triangles, up to 8,192 total.")
		var tint=Color.WHITE
		if p.has("material"):
			if not doc.get("materials") is Array or not _uint(p.material,doc.materials.size()-1):
				return _error("Missing material.")
			var mat=doc.materials[int(p.material)]
			if not mat is Dictionary or not mat.get("pbrMetallicRoughness",{}) is Dictionary: return _error("Bad material.")
			var factor=mat.get("pbrMetallicRoughness",{}).get("baseColorFactor",[1,1,1,1])
			if not _finite(factor,4,1.0) or factor.min()<0: return _error("Invalid base color factor.")
			tint=Color(factor[0],factor[1],factor[2]).linear_to_srgb()
		palette.append([int(count/3.0),tint.to_html(false)])
		# Convert glTF counterclockwise fronts to Godot clockwise fronts.
		var order=[0,2,1] if frame.basis.determinant()>0 else [0,1,2]
		for base in range(0,count,3):
			for off in order:
				var idx=base+off
				if indices:
					var k=indices.start+idx*indices.stride
					match indices.unit:
						1: idx=bin[k]
						2: idx=bin.decode_u16(k)
						4: idx=bin.decode_u32(k)
				if idx>=pos.count: return _error("An index is outside the vertex list.")
				var point=Forge._xyz(bin,pos.start+idx*pos.stride)
				if not point.is_finite() or point.abs().length()>100000.0: return _error("Unusable position data.")
				corners.append(frame*point)
				if uv:
					var at=uv.start+idx*uv.stride
					coords.append(Vector2(bin.decode_float(at),bin.decode_float(at+4)))
				else:
					coords.append([Vector2.ZERO,Vector2.RIGHT,Vector2.DOWN][off])
	var lo=corners[0]
	var hi=lo
	for v in corners:
		lo=lo.min(v)
		hi=hi.max(v)
	var size=hi-lo
	if not size.is_finite() or size[size.min_axis_index()]<0.00001:
		return _error("The collision box needs nonzero width, height and depth.")
	var factor=1.0
	if size[size.max_axis_index()]>12: factor=11.999/size[size.max_axis_index()]
	elif size[size.min_axis_index()]<0.1: factor=0.10001/size[size.min_axis_index()]
	var dims=size*factor
	var buf=PackedByteArray()
	buf.resize(Forge.STRIDE*corners.size())
	for i in corners.size():
		var pt=(corners[i]-lo)/size
		var at=i*Forge.STRIDE
		for axis in 3: buf.encode_float(at+4*axis,pt[axis])
		buf.encode_float(at+12,coords[i].x)
		buf.encode_float(at+16,coords[i].y)
	var hash=HashingContext.new()
	hash.start(HashingContext.HASH_SHA256)
	hash.update(raw)
	var spec={"profile":"glb","palette":palette,"credit":credit,"source_sha256":hash.finish().hex_encode(),
		"data":Marshalls.raw_to_base64(buf),"size":[dims.x,dims.y,dims.z]}
	spec.digest=Forge.signature(spec)
	var err=Forge.validate(spec)
	if err: return _error(err)
	return {"mesh":spec}

# Check a Godot scene in this project, pin an exact copy and describe it.
# Godot parses only the pinned copy, after its text has passed the check.
static func read_scene(source:String)->Dictionary:
	if not source.begins_with("res://") or source.get_extension()!="tscn" or source.begins_with(SceneArt.DIRECTORY+"/"):
		return _error("Choose a .tscn scene inside this project.")
	var file=SceneArt.read(source)
	if file.has("error"): return file
	var target=SceneArt.path(file.sha256)
	var existed=FileAccess.file_exists(target)
	var issue=Recovery.pin(file.bytes,file.sha256)
	if issue: return _error(issue)
	var art=SceneArt.open(target)
	var spec={}
	if not art.has("error"):
		var size=SceneArt.measured(art.bounds)
		art.scene.free()
		spec={"profile":"scene","source":source,"sha256":file.sha256,"triangles":art.triangles,"size":[size.x,size.y,size.z]}
		issue=Forge.validate(spec)
	if art.has("error") or issue:
		# Only a scene that passed is ever referenced. Drop a copy made just now.
		if not existed: DirAccess.remove_absolute(target)
		return _error(art.get("error",issue))
	return {"mesh":spec}
