@tool
extends RefCounted
## Parametric radial profiles and a deliberately small runtime format for
## imported solids. The runtime never opens a source path. It loads only the
## checked, pinned copy of a Godot scene (scene_art.gd).
const Atelier=preload("res://runtime/atelier.gd")
const SceneArt=preload("res://runtime/scene_art.gd")
const Fitted=preload("res://runtime/fitted.gd")
const MAX_TRIANGLES = 8192
const STRIDE = 20 # Packed little-endian float32 XYZ, UV, one corner at a time.
const PROFILES = {
	"vase":[[0.46,0],[0.52,0.04],[0.46,0.08],[0.69,0.16],[0.93,0.32],[1,0.45],[0.91,0.58],[0.54,0.74],[0.37,0.85],[0.39,0.94],[0.55,0.97],[0.56,1]],
	"urn":[[0.55,0],[0.59,0.05],[0.36,0.1],[0.33,0.2],[0.66,0.27],[0.91,0.43],[0.98,0.61],[1,0.66],[0.97,0.7],[0.73,0.78],[0.54,0.82],[0.5,0.91],[0.74,0.95],[0.72,1]],
	"bowl":[[0.38,0],[0.41,0.1],[0.4,0.17],[0.67,0.27],[0.89,0.53],[1,0.91],[0.98,1]],
	"beacon":[[1,0],[1,0.07],[0.89,0.1],[0.86,0.18],[0.61,0.22],[0.44,0.63],[0.82,0.68],[0.83,0.71],[0.59,0.74],[0.59,0.88],[0.81,0.9],[0.13,1]],
	"column":[[1,0],[0.98,0.05],[0.84,0.065],[0.84,0.09],[0.63,0.12],[0.57,0.85],[0.81,0.9],[0.81,0.92],[1,0.95],[1,1]],
	"spire":[[1,0],[1,0.075],[0.82,0.1],[0.77,0.2],[0.94,0.23],[0.89,0.27],[0.38,0.63],[0.25,0.8],[0.03,1]],
	"crystal":[[0.61,0],[0.93,0.1],[1,0.7],[0.7,0.86],[0.03,1]],
	"bell":[[1,0],[1,0.08],[0.84,0.13],[0.7,0.36],[0.58,0.71],[0.51,0.8],[0.2,0.87],[0.18,0.93],[0.21,0.96],[0.16,1]],
	"bottle":[[0.89,0],[1,0.04],[1,0.57],[0.91,0.64],[0.48,0.72],[0.36,0.78],[0.35,0.93],[0.45,0.945],[0.45,0.99],[0.39,1]],
	"lantern":[[0.79,0],[0.86,0.08],[0.54,0.16],[0.79,0.28],[0.79,0.66],[0.55,0.74],[1,0.76],[0.4,0.88],[0.22,0.93],[0.18,1]],
	"pawn":[[0.91,0],[1,0.04],[1,0.1],[0.84,0.14],[0.75,0.21],[0.82,0.25],[0.72,0.29],[0.42,0.39],[0.33,0.56],[0.6,0.59],[0.6,0.64],[0.36,0.67],[0.64,0.73],[0.73,0.82],[0.62,0.91],[0.44,0.967],[0.19,1]]
}

static func recipe(profile:String) -> Dictionary:
	var size = {"spire":[1.45,3.7,1.45],"column":[1.2,3.6,1.2],"crystal":[1.3,2.35,1.3],
		"bowl":[1.35,0.7,1.35],"bell":[1.3,1.4,1.3],"beacon":[1.55,3.5,1.55],
		"bottle":[0.62,1.25,0.62]}.get(profile,[1.1,1.8,1.1])
	return {"profile":profile,"size":size.duplicate(),"sides":7 if profile=="crystal" else 32,"twist":0,"flutes":0}

static func size_of(spec:Dictionary) -> Vector3:
	var s=spec.size
	return Vector3(s[0],s[1],s[2])

static func _number(x:Variant, lo:float, hi:float, whole:=false) -> bool:
	return (x is int or x is float) and is_finite(x) and x>=lo and x<=hi and (not whole or x==floor(x))

static func _steps(spec:Dictionary,delta:float) -> int:
	return maxi(1,ceili(absf(spec.twist)*delta / 12.0))

static func _points(spec:Dictionary)->Array:
	return PROFILES.get(spec.profile,spec.get("points",[]))

static func triangles(spec:Dictionary)->int:
	if spec.profile=="atelier":return Atelier.count(spec)
	if spec.profile=="glb": return int(spec.data.length()/80.0)
	if spec.profile=="scene": return int(spec.triangles)
	var rings=1
	var points=_points(spec)
	for i in range(1,points.size()):
		rings+=_steps(spec,points[i][1]-points[i-1][1])
	return int(spec.sides)*rings*2

static func validate(value:Variant) -> String:
	if not value is Dictionary or not value.get("profile") is String:
		return "Choose a mesh profile."
	if not value.get("size") is Array or value.size.size()!=3:
		return "Provide width, height and depth."
	for n in value.size:
		if not _number(n,0.1,12): return "Use mesh dimensions from 0.1 to 12 meters."
	if value.profile=="atelier":return Atelier.validate(value)
	if value.profile=="glb": return _validate_glb(value)
	if value.profile=="scene":
		var issue=SceneArt.validate(value)
		if not issue and value.triangles>MAX_TRIANGLES: issue="Mesh exceeds the triangle budget."
		return issue
	if value.profile=="custom":
		if not value.get("points") is Array or value.points.size()<2 or value.points.size()>24:
			return "Give 2 to 24 profile points."
		var last=-1.0
		for p in value.points:
			if not p is Array or p.size()!=2 or not _number(p[0],0.03,1) or not _number(p[1],0,1) or p[1]<=last:
				return "Use (radius, height) pairs with radii 0.03–1 and strictly increasing heights from 0 to 1."
			last=p[1]
		if value.points[0][1]!=0 or last!=1: return "Begin at height 0 and end at 1."
	elif not PROFILES.has(value.profile):
		return "Unsupported mesh profile."
	if not _number(value.get("sides"),3,64,true) or not _number(value.get("twist"),-360,360):
		return "Use 3–64 sides and a twist from −360 to 360 degrees."
	if not _number(value.get("flutes"),0,16,true) or value.sides<value.flutes*3:
		return "Use 0–16 flutes and at least three sides per flute."
	if value.size()!=(6 if value.profile=="custom" else 5): return "Unexpected mesh field."
	if triangles(value)>MAX_TRIANGLES: return "Mesh exceeds the triangle budget."
	return ""

static func credit_ok(credit:String)->bool:
	if credit.length()>240 or credit.strip_edges().length()<3: return false
	for i in credit.length():
		if credit.unicode_at(i)<32 or credit.unicode_at(i)==127: return false
	return true

static func signature(spec:Dictionary)->String:
	# Independently resized instances retain their source and geometry receipt.
	var swatches=""
	for run in spec.palette: swatches+="%d:%s/"%[run[0],run[1]]
	return ("grove/static/1\n"+spec.source_sha256+"\n"+spec.credit+"\n"+swatches+"\n"+spec.data).sha256_text()

static func _xyz(buf:PackedByteArray,i:int)->Vector3:
	return Vector3(buf.decode_float(i),buf.decode_float(i+4),buf.decode_float(i+8))

static func _hex(v:Variant,n:int)->bool:
	if not v is String or v.length()!=n: return false
	for c in v:
		if c not in "0123456789abcdef": return false
	return true

static func _validate_glb(v:Dictionary)->String:
	if v.size()!=7 or not v.get("credit") is String or not credit_ok(v.credit):
		return "Imported mesh needs attribution and a usage basis."
	if not _hex(v.get("source_sha256"),64):
		return "Missing GLB source hash."
	if not v.get("data") is String or v.data.length()<80 or v.data.length()>MAX_TRIANGLES*80 or v.data.length()%80!=0:
		return "Malformed or oversized triangle data."
	if not v.get("palette") is Array or v.palette.is_empty() or v.palette.size()>64: return "Expected solid color runs."
	var total=0
	for run in v.palette:
		if not run is Array or run.size()!=2 or not _number(run[0],1,MAX_TRIANGLES,true) or not _hex(run[1],6):
			return "Malformed material run."
		total+=int(run[0])
	if total!=triangles(v): return "Material count does not match geometry."
	if not v.get("digest") is String or v.digest!=signature(v):
		return "Changed source, geometry or credit. Reimport the original GLB."
	if RegEx.create_from_string("[^A-Za-z0-9+/]").search(v.data): return "Invalid packed geometry encoding."
	var buf=Marshalls.base64_to_raw(v.data)
	if buf.size()!=triangles(v)*3*STRIDE or Marshalls.raw_to_base64(buf)!=v.data:
		return "Expected canonical packed triangles."
	var lo=Vector3.ONE
	var hi=Vector3.ZERO
	for i in range(0,buf.size(),STRIDE):
		var pt=_xyz(buf,i)
		if not pt.is_finite() or pt[pt.min_axis_index()]<0.0 or pt[pt.max_axis_index()]>1.0:
			return "Vertex outside normalized mesh bounds."
		lo=lo.min(pt)
		hi=hi.max(pt)
		for j in [12,16]:
			if not _number(buf.decode_float(i+j),-1024,1024): return "Bad UV coordinate."
		if i%(STRIDE*3)==0 and (_xyz(buf,i+STRIDE)-pt).cross(_xyz(buf,i+2*STRIDE)-pt).length_squared()<1e-20:
			return "Degenerate triangle in imported geometry."
	if lo!=Vector3.ZERO or hi!=Vector3.ONE: return "Imported geometry does not match its collision bounds."
	return ""

static func _tri(st:SurfaceTool,a:Vector3,b:Vector3,c:Vector3,u:Vector2,v:Vector2,w:Vector2,color:Color):
	st.set_normal((c-a).cross(b-a).normalized())
	st.set_color(color)
	st.set_uv(u)
	st.add_vertex(a)
	st.set_uv(v)
	st.add_vertex(b)
	st.set_uv(w)
	st.add_vertex(c)

static func _imported(st:SurfaceTool,spec:Dictionary,size:Vector3,color:Color):
	var buf=Marshalls.base64_to_raw(spec.data)
	var offset=Vector3(-0.5,0,-0.5)
	var group=0
	var end=0
	var tint=color
	for base in range(0,buf.size(),STRIDE*3):
		if base>=end:
			var run=spec.palette[group]
			tint=color*Color.from_string("#"+run[1],Color.WHITE)
			end+=int(run[0])*STRIDE*3
			group+=1
		var pts=PackedVector3Array()
		var uv=PackedVector2Array()
		for i in range(base,base+STRIDE*3,STRIDE):
			pts.append((_xyz(buf,i)+offset)*size)
			uv.append(Vector2(buf.decode_float(i+12),buf.decode_float(i+16)))
		_tri(st,pts[0],pts[1],pts[2],uv[0],uv[1],uv[2],tint)

static func _lathe(st:SurfaceTool,spec:Dictionary,size:Vector3,color:Color):
	var control=_points(spec)
	var points=[Vector2(control[0][0],0)]
	for k in range(1,control.size()):
		var a=points.back()
		var b=Vector2(control[k][0],control[k][1])
		var steps=_steps(spec,control[k][1]-control[k-1][1])
		for i in steps:
			points.append(a.lerp(b,(i+1.0)/steps))
	var n=int(spec.sides)
	var lo=Vector3.ONE
	var hi=-Vector3.ONE
	var verts=PackedVector3Array()
	for p in points:
		for i in n:
			var angle=TAU*i/n
			var r=p.x*(0.91+0.09*cos(angle*spec.flutes))
			var phi=angle+deg_to_rad(spec.twist)*p.y
			var pt=Vector3(r*cos(phi),p.y,r*sin(phi))
			verts.append(pt)
			lo=lo.min(pt)
			hi=hi.max(pt)
	var factor=size/(hi-lo)
	var center=Vector3(-0.5,0,-0.5)*size
	var axis=center-lo*factor
	for j in verts.size(): verts[j]=(verts[j]-lo)*factor+center
	for j in points.size()-1:
		var y0=1.0-points[j].y
		var y1=1.0-points[j+1].y
		# Small raised ridges catch a brass edge. Longer spans inherit the tint.
		var tint=color.lerp(Color("eabc6a"),0.62) if y0-y1<=0.049 and absf(points[j+1].x-points[j].x)>0.05 else color
		for i in n:
			var a=j*n+i
			var b=j*n+(i+1)%n
			var x0=float(i)/n
			var x1=float(i+1)/n
			_tri(st,verts[a],verts[b],verts[b+n],Vector2(x0,y0),Vector2(x1,y0),Vector2(x1,y1),tint)
			_tri(st,verts[a],verts[b+n],verts[a+n],Vector2(x0,y0),Vector2(x1,y1),Vector2(x0,y1),tint)
	# Planar UVs on the caps avoid singular tangents at the axis.
	for top in [false,true]:
		var row=(points.size()-1)*n if top else 0
		var mid=Vector3(axis.x,size.y if top else 0.0,axis.z)
		var cap=color.darkened(0.55) if top and spec.profile in ["vase","urn","bowl","bottle"] else color
		for i in n:
			var a=verts[row+(i if top else (i+1)%n)]
			var b=verts[row+((i+1)%n if top else i)]
			var u=Vector2((a.x-mid.x)/size.x,(a.z-mid.z)/size.z)+Vector2(0.5,0.5)
			var v=Vector2((b.x-mid.x)/size.x,(b.z-mid.z)/size.z)+Vector2(0.5,0.5)
			_tri(st,mid,a,b,Vector2(0.5,0.5),u,v,cap)

static func solid_mesh(def:Dictionary) -> ArrayMesh:
	var spec=def.mesh
	var size=size_of(spec)
	if spec.profile=="atelier":return Atelier.mesh(spec,2,Color.from_string(def.get("color",""),Color.WHITE))
	var color=Color.from_string(def.get("color",""), Color("61a6a2") if spec.profile!="glb" else Color.WHITE)
	var st=SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	if spec.profile=="glb": _imported(st,spec,size,color)
	else: _lathe(st,spec,size,color)
	var mat=StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo=true
	mat.roughness=0.46
	mat.metallic=0.13
	st.set_material(mat)
	st.generate_tangents()
	st.index()
	return st.commit()

static func make(def:Dictionary) -> Node3D:
	var root=Node3D.new()
	var size=size_of(def.mesh)
	if def.mesh.profile=="scene":
		var art=SceneArt.instance(def.mesh)
		if art.has("error"): push_warning(art.error)
		else: root.add_child(art.node)
	else:
		var instance=MeshInstance3D.new()
		instance.name="Solid"
		instance.mesh=solid_mesh(def)
		root.add_child(instance)
	if not def.get("solid",true):return root
	var body=StaticBody3D.new()
	var shape=CollisionShape3D.new()
	if Fitted.enabled(def.mesh):
		# Fitted vertices already use the floor-centered local visual frame.
		# Yaw and uniform scale are inherited once from the model root.
		shape.shape=Fitted.shape(def.mesh)
	if shape.shape==null:
		shape.shape=BoxShape3D.new()
		shape.shape.size=size
		shape.position=Vector3.UP*size.y*0.5
	body.add_child(shape)
	root.add_child(body)
	return root
