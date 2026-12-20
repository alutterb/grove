@tool
extends RefCounted
## A versioned collection of original, parametric solids. Geometry never reads
## the active scene, camera, filesystem, model service or global RNG.
const Coating=preload("res://runtime/coating.gd")
const Assembly=preload("res://runtime/assembly.gd")
const FAMILIES={
	"cabinets":preload("res://runtime/atelier_cabinets.gd"),
	"radios":preload("res://runtime/atelier_radios.gd"),
	"plants":preload("res://runtime/atelier_plants.gd")
}
const PALETTES={
	"lagoon":["257e81","965439","f6bc5d","152c39","fff0c9"],
	"ember":["bd4b32","65413a","f6bd67","302339","ffe9ba"],
	"dune":["d5b181","915d42","b65735","332e32","fff1d8"],
	"orchid":["785898","703f55","ffab81","282140","fadddf"],
	"glacier":["93bbd2","375171","98f4de","172c45","f1fcff"],
	"forest":["477353","85563f","e4bc67","1c2c2b","f4ebc6"]
}
const CHANNELS=["body","trim","accent","dark","light"]
const MAX_COUNT_KEYS=4096
const MAX_SHARED=512
static var _costs={}
static var _shared={}

static func recipe(kind:String,asset_seed:int,palette:String)->Dictionary:
	if kind=="assembly":
		return {"profile":"atelier","kind":kind,"seed":asset_seed,"palette":palette,"size":[1.0,1.0,1.0],
			"collection":"","slot":0,"locked":false,"design":{"title":"Assembly","parts":[]}}
	if not FAMILIES.has(kind):return {}
	return {"profile":"atelier","kind":kind,"seed":asset_seed,"palette":palette,
		"size":FAMILIES[kind].size_for(posmod(asset_seed,4)).duplicate(),"collection":"","slot":0,"locked":false}

static func title(spec:Dictionary)->String:
	if spec.kind=="assembly":return spec.design.title
	return FAMILIES[spec.kind].title(int(spec.seed)%4)

static func _number(n,lo,hi,whole:=false)->bool:
	return (n is int or n is float) and is_finite(n) and n>=lo and n<=hi and (not whole or int(n)==n)

static func validate(s:Dictionary)->String:
	if s.has("inks"):
		if not s.inks is Dictionary or s.inks.is_empty() or s.inks.size()>5:return "Use one to five palette colors."
		for channel in s.inks:
			var ink=s.inks[channel]
			if channel not in CHANNELS or not ink is String or ink.length()!=7 or not ink.begins_with("#") or not ink.substr(1).is_valid_html_color():
				return "Use a six-digit hex code for each palette color."
	var custom=s.get("kind")=="assembly"
	if s.size()!=8+int(s.has("inks"))+int(custom)+int(s.has("surfaces"))+int(s.has("collision")) or s.get("profile")!="atelier" or not s.get("kind") is String or (not custom and not FAMILIES.has(s.kind)):
		return "Choose a cabinet, radio, potted plant or a named design."
	if custom:
		var problem=Assembly.validate(s.get("design"),CHANNELS)
		if problem:return problem
	if not s.get("palette") is String or not PALETTES.has(s.palette):
		return "Choose lagoon, ember, dune, orchid, glacier or forest."
	if not _number(s.get("seed"),0,65535,true):return "Use a whole asset seed from 0 to 65535."
	if not s.get("size") is Array or s.size.size()!=3:return "Provide width, height and depth."
	for n in s.size:
		if not _number(n,0.1,12):return "Use mesh dimensions from 0.1 to 12 meters."
	if not s.get("locked") is bool or not s.get("collection") is String or s.collection.length()>40 or s.collection.strip_edges()!=s.collection:
		return "Give the collection a short name and a valid design lock."
	for i in s.collection.length():
		if s.collection.unicode_at(i)<32:return "Use printable collection names."
	if not _number(s.get("slot"),0,64,true) or (s.slot==0)!=s.collection.is_empty():
		return "Use slots 1 to 64 in a collection, or 0 for a standalone asset."
	if count(s)>8192:return "This asset exceeds the 8192 triangle limit."
	if not s.has("surfaces") and not s.has("collision"):return ""
	var names={}
	if custom:
		for part in s.design.parts:names[part.name.to_lower()]=int(part.get("detail",0))
	if s.has("surfaces"):
		var layers=s.surfaces
		if not layers is Dictionary or layers.is_empty() or layers.size()>16:return "Apply between 1 and 16 material assignments."
		for key in layers:
			if not key is String or not (key=="all" or (custom and (key in CHANNELS or (key.begins_with("part:") and names.has(key.substr(5)))))):
				return "Choose all, a design channel or an existing named part."
			var problem=Coating.validate(layers[key])
			if problem:return "Material "+key+" · "+problem
	if s.has("collision"):
		var fit=s.collision
		if not fit is Dictionary or fit.size()!=2+int(fit.has("exclude")) or fit.get("mode")!="fitted" or not _number(fit.get("level"),0,2,true):
			return "Choose fitted collision at near, mid or far detail."
		if fit.has("exclude"):
			if not custom or not fit.exclude is Array or fit.exclude.is_empty() or fit.exclude.size()>64:
				return "Only exclude named parts of an assembly."
			for name in fit.exclude:
				if not name is String or not names.has(name):return "Exclude an existing part, once."
				names.erase(name)
			var visible=false
			for band in names.values():
				if band<=fit.level:visible=true
			if not visible:return "Leave at least one collision part at this detail level."
	return ""

static func count(spec:Dictionary,level:int=2)->int:
	if spec.kind=="assembly":
		var measure=Builder.new(spec,level,true)
		Assembly.build(measure,spec)
		return measure.total
	var key=(int(spec.seed)*4+level)*4+FAMILIES.keys().find(spec.kind)
	if not _costs.has(key):
		var b=Builder.new(spec,level,true)
		FAMILIES[spec.kind].build(b)
		if _costs.size()>=MAX_COUNT_KEYS:_costs.erase(_costs.keys().front())
		_costs[key]=b.total
	return _costs[key]

static func mesh(spec:Dictionary,level:int=2,tint:Color=Color.WHITE)->ArrayMesh:
	# Lock, name, slot and position do not change the actual object.
	var key=JSON.stringify([spec.kind,int(spec.seed),spec.palette,spec.get("inks",{}),spec.size,level,tint.to_html(),spec.get("design"),spec.get("surfaces")],"",true,true).sha256_text()
	if _shared.has(key):
		var resident=_shared[key].get_ref()
		if resident!=null:return resident
	var b=Builder.new(spec,level,false)
	if spec.kind=="assembly":Assembly.build(b,spec)
	else:FAMILIES[spec.kind].build(b)
	var dimensions=Vector3(spec.size[0],spec.size[1],spec.size[2])
	var m=b.layered(dimensions,tint,spec.surfaces) if spec.has("surfaces") else b.commit(dimensions,tint)
	if _shared.size()>=MAX_SHARED:_shared.erase(_shared.keys().front())
	_shared[key]=weakref(m)
	m.resource_name=title(spec)+" · "+str(int(spec.seed))+" / "+str(level)
	return m

# A stable, explicitly chosen physics mesh. Compute normalization before
# removing decorative faces, so exclusions never enlarge the remaining parts.
static func collision_faces(spec:Dictionary)->PackedVector3Array:
	var out=PackedVector3Array()
	if not spec.has("collision"):return out
	var fit=spec.collision
	var b=Builder.new(spec,int(fit.level),false)
	if spec.kind=="assembly":Assembly.build(b,spec)
	else:FAMILIES[spec.kind].build(b)
	var size=Vector3(spec.size[0],spec.size[1],spec.size[2])
	var mul=size/(b.hi-b.lo)
	var offset=Vector3(-size.x*0.5,0,-size.z*0.5)
	var omit=fit.get("exclude",[])
	for group in b.runs():
		if group.name in omit:continue
		for i in range(group.first*3,group.last*3):
			out.append((b.pts[i]-b.lo)*mul+offset)
	return out

class Builder:
	@warning_ignore("shadowed_global_identifier") # Shared field used by the geometry builders.
	var seed:int
	var form:int
	var detail:int
	var body:Color
	var trim:Color
	var accent:Color
	var dark:Color
	var light:Color
	var rng=RandomNumberGenerator.new()
	var measuring:bool
	var total:int=0
	var spans=[]
	var capture_parts=false
	var pts=PackedVector3Array()
	var inks=PackedColorArray()
	var lo=Vector3(INF,INF,INF)
	var hi=Vector3(-INF,-INF,-INF)
	func _init(spec:Dictionary,level:int,dry:bool):
		seed=int(spec.seed)
		form=seed%4
		detail=level
		rng.seed=seed+18263
		measuring=dry
		capture_parts=not dry and (spec.has("surfaces") or spec.has("collision"))
		var p=PALETTES[spec.palette].duplicate()
		for channel in spec.get("inks",{}):p[CHANNELS.find(channel)]=spec.inks[channel]
		body=Color(p[0])
		trim=Color(p[1])
		accent=Color(p[2])
		dark=Color(p[3])
		light=Color(p[4])
	func tri(a:Vector3,b:Vector3,c:Vector3,color:Color):
		total+=1
		if measuring:return
		lo=lo.min(a).min(b).min(c)
		hi=hi.max(a).max(b).max(c)
		pts.append(a)
		pts.append(c)
		pts.append(b)
		inks.append(color)
	func quad(a:Vector3,b:Vector3,c:Vector3,d:Vector3,color:Color):
		if measuring:
			total+=2
			return
		tri(a,b,c,color)
		tri(a,c,d,color)
	func _face(a:Vector3,b:Vector3,c:Vector3,d:Vector3,n:Vector3,col:Color):
		if (b-a).cross(c-a).dot(n)>0.0:quad(a,b,c,d,col)
		else:quad(d,c,b,a,col)
	func box(center:Vector3,size:Vector3,color:Color,bevel:float=0.0,basis:Basis=Basis.IDENTITY):
		if measuring:
			total+=44 if bevel>0.0 else 12
			return
		var r=0.5*size
		var e=minf(bevel,0.85*r[r.min_axis_index()])
		var q=r-Vector3.ONE*e
		for i in 3:
			var j=(i+1)%3
			var k=(i+2)%3
			var u=basis[j]*q[j]
			var v=basis[k]*q[k]
			for a in [-1,1]:
				var axis=basis[i]*a
				var t=center+axis*r[i]
				_face(t-u-v,t+u-v,t+u+v,t-u+v,axis,color)
				if e<=0.0:continue
				for sign_y in [-1,1]:
					var face=basis[j]*sign_y
					var p=center+axis*q[i]+face*q[j]
					var h=p+axis*e
					var l=p+face*e
					_face(h-v,h+v,l+v,l-v,axis+face,color)
					if i!=0:continue
					for sign_z in [-1,1]:
						var w=basis[k]*sign_z
						var corner=p+w*q[k]
						if a*sign_y*sign_z>0:tri(corner+axis*e,corner+face*e,corner+w*e,color)
						else:tri(corner+axis*e,corner+w*e,corner+face*e,color)
	func _axis(n:Vector3)->Vector3:
		return n.cross(Vector3.UP if absf(n.y)<0.95 else Vector3.RIGHT).normalized()
	func rod(a:Vector3,z:Vector3,radius:float,color:Color,sides:int=8,end_radius:float=-1.0):
		if measuring:
			total+=4*sides
			return
		var n=(z-a).normalized()
		var u=_axis(n)
		var v=n.cross(u)
		var end=radius if end_radius<0 else end_radius
		var prev=u
		for i in sides:
			var angle=TAU*(i+1)/sides
			var d=u*cos(angle)+v*sin(angle) if i+1<sides else u
			var p=a+prev*radius
			var q=a+d*radius
			var r=z+d*end
			var s=z+prev*end
			quad(p,q,r,s,color)
			tri(a,q,p,color)
			tri(z,s,r,color)
			prev=d
	func ball(center:Vector3,size:Vector3,color:Color,sides:int=8,rings:int=5,basis:Basis=Basis.IDENTITY):
		if measuring:
			total+=2*sides*(rings-1)
			return
		var r=size*0.5
		var last=[]
		for i in rings+1:
			var row=[]
			var angle=PI*i/rings
			for j in sides:
				var phi=TAU*j/sides
				row.append(center+basis*(r*Vector3(sin(angle)*cos(phi),cos(angle),sin(angle)*sin(phi))))
			if i>0:
				for j in sides:
					var k=(j+1)%sides
					if i==1:tri(last[j],row[k],row[j],color)
					elif i==rings:tri(last[j],last[k],row[j],color)
					else:quad(last[j],last[k],row[k],row[j],color)
			last=row
	func ring(center:Vector3,axis:Vector3,major:float,tube:float,color:Color,sides:int=16,steps:int=5):
		if measuring:
			total+=2*steps*sides
			return
		var n=axis.normalized()
		var u=_axis(n)
		var v=n.cross(u)
		var last=[]
		for i in sides+1:
			var row=[]
			var angle=TAU*(i%sides)/sides
			var radial=u*cos(angle)+v*sin(angle)
			for j in steps:
				var phi=TAU*j/steps
				row.append(center+radial*(major+tube*cos(phi))+n*tube*sin(phi))
			if i>0:
				for j in steps:
					var k=(j+1)%steps
					quad(last[j],row[j],row[k],last[k],color)
			last=row
	func mark_part(p:Dictionary):
		spans.append({"first":total,"name":p.name.to_lower(),"channel":p.channel})

	func runs()->Array:
		if spans.is_empty():spans.append({"first":0,"name":"","channel":""})
		for i in spans.size():
			spans[i].last=total if i==spans.size()-1 else spans[i+1].first
		return spans

	func layered(size:Vector3,tint:Color,layers:Dictionary)->ArrayMesh:
		# Preserve part identity even if two palette swatches happen to match.
		# Coalesce all ranges assigned to a single slot into one draw surface.
		var groups={}
		for span in runs():
			var slot="part:"+span.name
			if not layers.has(slot):slot=span.channel
			if not layers.has(slot):slot="all" if layers.has("all") else "palette"
			if not groups.has(slot):groups[slot]=[]
			groups[slot].append(span)
		var mul=size/(hi-lo)
		var offset=Vector3(-size.x*0.5,0,-size.z*0.5)
		var output=ArrayMesh.new()
		for slot in groups:
			var colored=slot=="palette"
			var spec=layers.get(slot,{})
			var st=SurfaceTool.new()
			st.begin(Mesh.PRIMITIVE_TRIANGLES)
			var angle=deg_to_rad(float(spec.get("rotation",0)))
			var scale_uv=float(spec.get("tiles",1.0))
			var rotation=Transform2D(angle,Vector2.ZERO)
			for span in groups[slot]:
				for f in range(span.first,span.last):
					var i=f*3
					var a=(pts[i]-lo)*mul+offset
					var b=(pts[i+1]-lo)*mul+offset
					var c=(pts[i+2]-lo)*mul+offset
					var normal=(c-a).cross(b-a).normalized()
					var dominant=normal.abs().max_axis_index()
					var u=(dominant+1)%3
					var v=(u+1)%3
					st.set_normal(normal)
					st.set_color(inks[f]*tint if colored else Color.WHITE)
					for p in [a,b,c]:
						st.set_uv(rotation*(Vector2(p[u],-p[v])*scale_uv))
						st.add_vertex(p)
			if colored:
				var base=StandardMaterial3D.new()
				base.vertex_color_use_as_albedo=true
				base.roughness=0.55
				base.metallic=0.08
				st.set_material(base)
			else:st.set_material(Coating.material(spec))
			st.generate_tangents()
			st.index()
			st.commit(output)
			output.surface_set_name(output.get_surface_count()-1,slot)
		return output

	func commit(size:Vector3,tint:Color)->ArrayMesh:
		var st=SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		var multiplier=size/(hi-lo)
		var offset=Vector3(-size.x*0.5,0,-size.z*0.5)
		for f in inks.size():
			var i=3*f
			var a=(pts[i]-lo)*multiplier+offset
			var b=(pts[i+1]-lo)*multiplier+offset
			var c=(pts[i+2]-lo)*multiplier+offset
			var normal=(c-a).cross(b-a).normalized()
			# Object-space planar charts share a constant texel density, including bevels.
			var dominant=normal.abs().max_axis_index()
			var u=(dominant+1)%3
			var v=(u+1)%3
			st.set_normal(normal)
			st.set_color(inks[f]*tint)
			for p in [a,b,c]:
				st.set_uv(Vector2(p[u],-p[v]))
				st.add_vertex(p)
		var mat=StandardMaterial3D.new()
		mat.vertex_color_use_as_albedo=true
		mat.roughness=0.55
		mat.metallic=0.08
		st.set_material(mat)
		st.generate_tangents()
		st.index()
		return st.commit()
