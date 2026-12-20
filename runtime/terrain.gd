@tool
extends RefCounted
## An editable, origin-aligned triangular heightfield. Geometry, object placement,
## and slope checks use the same NW–SE diagonal in every cell.
const BIOMES = ["meadow","snow","canyon","heath","dune"]
const MAX_FEATURES = 64
const TILE = 32
const MAX_HALF_CELLS = 128

static func spacing(_zone:Dictionary,extent:float=45.0)->float:
	return maxf(1.0,ceilf(extent/MAX_HALF_CELLS))

static func step(extent:float)->float:
	return spacing({},extent)

static func half_cells(extent:float)->int:
	return ceili(extent/step(extent))+1

static func influence_radius(feature:Dictionary)->float:
	var radius:float=feature.radius
	return radius+maxf(2.0,radius*.55) if feature.kind=="pad" else radius

static func _number(v:Variant,low:float,high:float)->bool:
	return (v is float or v is int) and is_finite(v) and v>=low and v<=high

static func _id(value:Variant)->bool:
	if not (value is String or value is StringName): return false
	var id = str(value)
	return id.length()<=48 and id.is_valid_ascii_identifier() and id==id.to_lower() and not id.begins_with("_")

static func validate(cfg:Variant,extent:float)->String:
	if not cfg is Dictionary or not cfg.get("biome") in BIOMES:
		return "Choose meadow, snow, canyon, heath or dune as the biome."
	for field in cfg:
		if field not in ["biome","features","slope"]: return "Unknown terrain option %s."%str(field)
	if not _number(cfg.get("slope",40),5,45): return "Choose a walking slope between 5 and 45 degrees."
	var features = cfg.get("features",[])
	if not features is Array or features.size()>MAX_FEATURES:
		return "Use up to %d named terrain features per zone."%MAX_FEATURES
	var seen = {}
	var pitch = spacing({},extent)
	for feature in features:
		if not feature is Dictionary or not _id(feature.get("id")) or seen.has(feature.id):
			return "Give each terrain feature a unique ID beginning with a lowercase letter."
		seen[feature.id]=true
		var where = "Terrain feature %s · "%feature.id
		if feature.get("kind") not in ["hill","basin","pad","paint"]:
			return where+"Choose a hill, basin, pad or biome patch."
		var point = feature.get("pos")
		if not point is Array or point.size()!=2 or not _number(point[0],-extent,extent) or not _number(point[1],-extent,extent):
			return where+"Put its center inside the zone."
		if not _number(feature.get("radius"),pitch,extent*2.0):
			return where+"Radius must be between %d and %d meters." % [pitch,extent*2.0]
		if feature.kind=="paint":
			if feature.get("biome") not in BIOMES: return where+"Choose a supported biome."
		elif not _number(feature.get("height"),-64 if feature.kind=="pad" else 0,64):
			return where+"Use a height or depth up to 64 meters. Only pads can have negative height."
		if feature.size()!=5: return where+"Unexpected fields."
	return ""

static func vertex(zone:Dictionary,p:Vector2)->float:
	if not zone.has("terrain"): return 0.0
	var features = zone.terrain.get("features",[])
	var h = 0.0
	var has_pads = false
	for f in features:
		if f.kind=="paint": continue
		if f.kind=="pad":
			has_pads=true
			continue
		var d2=p.distance_squared_to(Vector2(f.pos[0],f.pos[1]))
		var r:float=f.radius
		if d2<r*r:
			h += (f.height if f.kind=="hill" else -f.height)*(1.0-smoothstep(0.0,r,sqrt(d2)))
	# Regrading a hill keeps the building's pad level. A later pad wins
	# when the author has deliberately overlapped two foundations.
	if has_pads:
		for f in features:
			if f.kind!="pad": continue
			var distance=p.distance_to(Vector2(f.pos[0],f.pos[1]))
			var r:float=f.radius
			var end = influence_radius(f)
			if distance<end: h=lerpf(f.height,h,smoothstep(r,end,distance))
	return clampf(h,-64.0,64.0)

static func _plane(zone:Dictionary,p:Vector2,pitch:float)->Vector3:
	var tile=(p/pitch).floor()*pitch
	var delta=p-tile
	var nw=vertex(zone,tile)
	var se=vertex(zone,tile+Vector2(pitch,pitch))
	if delta.x>=delta.y:
		var ne=vertex(zone,tile+Vector2(pitch,0))
		return Vector3((ne-nw)/pitch,nw,(se-ne)/pitch)
	var sw=vertex(zone,tile+Vector2(0,pitch))
	return Vector3((se-sw)/pitch,nw,(sw-nw)/pitch)

static func height(zone:Dictionary,p:Vector2,extent:float=45.0)->float:
	if not zone.has("terrain"): return 0.0
	var pitch=spacing(zone,extent)
	var delta=p-(p/pitch).floor()*pitch
	if delta==Vector2.ZERO: return vertex(zone,p)
	var plane=_plane(zone,p,pitch)
	return plane.y+plane.x*delta.x+plane.z*delta.y

static func normal(zone:Dictionary,p:Vector2,extent:float=45.0)->Vector3:
	if not zone.has("terrain"): return Vector3.UP
	var plane=_plane(zone,p,spacing(zone,extent))
	return Vector3(-plane.x,1.0,-plane.z).normalized()

const SURFACE = preload("res://runtime/terrain.gdshader")
const PAINT = {
	"meadow":Vector4(1,0,0,0),"snow":Vector4(0,1,0,0),"canyon":Vector4(0,0,1,0),
	"heath":Vector4(0,0,0,1),"dune":Vector4(0,0,0,0)
}

static func weights(zone:Dictionary,p:Vector2)->Vector4:
	var w:Vector4=PAINT[zone.terrain.biome]
	for f in zone.terrain.get("features",[]):
		if f.kind!="paint": continue
		var d=p.distance_to(Vector2(f.pos[0],f.pos[1]))
		if d<f.radius: w=w.lerp(PAINT[f.biome],1.0-smoothstep(f.radius*.65,f.radius,d))
	return w

static func _mesh(points:PackedVector3Array,normals:PackedVector3Array,paints:PackedVector4Array,faces:PackedInt32Array,material:Material)->ArrayMesh:
	var arrays=[]
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX]=points
	arrays[Mesh.ARRAY_NORMAL]=normals
	arrays[Mesh.ARRAY_INDEX]=faces
	var green=PackedVector2Array()
	var arid=PackedVector2Array()
	green.resize(paints.size())
	arid.resize(paints.size())
	for i in paints.size():
		green[i]=Vector2(paints[i].x,paints[i].y)
		arid[i]=Vector2(paints[i].z,paints[i].w)
	arrays[Mesh.ARRAY_TEX_UV]=green
	arrays[Mesh.ARRAY_TEX_UV2]=arid
	var mesh=ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays)
	mesh.surface_set_material(0,material)
	return mesh

static func _tile(holder:Node3D,origin:Vector2i,side:int,pitch:float,heights:PackedFloat32Array,colors:PackedVector4Array,material:Material)->void:
	var stride=side+3 # one extra sample on every side for seamless normals
	var width=mini(side-origin.x,TILE)
	var depth=mini(side-origin.y,TILE)
	var points=PackedVector3Array()
	var normals=PackedVector3Array()
	var paints=PackedVector4Array()
	var faces=PackedInt32Array()
	for row in depth+1:
		var z=origin.y+row
		for col in width+1:
			var x=origin.x+col
			var i=(z+1)*stride+x+1
			var a=points.size()
			points.append(Vector3(x-side*.5,0,z-side*.5)*pitch+Vector3.UP*heights[i])
			normals.append(Vector3(heights[i-1]-heights[i+1],pitch*2.0,heights[i-stride]-heights[i+stride]).normalized())
			paints.append(colors[i])
			if col==width or row==depth: continue
			var b=a+width+1
			faces.append(a)
			faces.append(a+1)
			faces.append(b+1)
			faces.append(a)
			faces.append(b+1)
			faces.append(b)
	var tile=MeshInstance3D.new()
	tile.name="Tile_%d_%d"%[origin.x,origin.y]
	tile.mesh=_mesh(points,normals,paints,faces,material)
	# A single-sided surface with shallow sun angles aliases badly in a
	# cascaded shadow map. Receive prop shadows and shade slopes by normal.
	tile.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var body=StaticBody3D.new()
	var collider=CollisionShape3D.new()
	collider.shape=tile.mesh.create_trimesh_shape()
	body.add_child(collider)
	tile.add_child(body)
	holder.add_child(tile)

# Extend the exact perimeter vertices into a purely visual, polygonal mountain
# belt. The inner edge reuses the sampled field, even where a hill crosses it.
static func _horizon(holder:Node3D,zone:Dictionary,side:int,pitch:float,heights:PackedFloat32Array,colors:PackedVector4Array)->void:
	var s=SurfaceTool.new()
	s.begin(Mesh.PRIMITIVE_TRIANGLES)
	s.set_smooth_group(-1)
	var rim=[]
	var paints=PackedVector4Array()
	var belt=[0.0,10.0,18.0,28.0,45.0,60.0,84.0,116.0]
	var peaks=[0.0,-.5,2.0,6.0,5.0,14.0,7.0,23.0]
	var variance=[0.0,1.0,2.0,3.7,2.7,9.0,4.0,16.0]
	var terrain=zone.terrain
	var stride=side+3
	for k in 4*side:
		var n=k%side
		var point=[Vector2i(n,0),Vector2i(side,n),Vector2i(side-n,side),Vector2i(0,side-n)][floori(float(k)/side)]
		var index=(point.y+1)*stride+point.x+1
		var base=(Vector2(point)-Vector2.ONE*side*.5)*pitch
		paints.append(colors[index])
		var span=PackedVector3Array()
		for ring in belt.size():
			var q=base*(1.+belt[ring]/(side*.5*pitch))
			var variation=sin(q.x*.059+q.y*.082+ring*1.7)*.47+cos(q.y*.042-q.x*.115)*.43+sin(q.y*.159+q.x*.18)*.22
			var h=peaks[ring]+variation*variance[ring]
			if terrain.biome=="canyon" and ring>2:
				h=peaks[ring]+variance[ring]*(smoothstep(-.15,.23,variation)*1.3-.62+.15*variation)
			elif terrain.biome=="dune":
				h*=.67
			var y=lerpf(heights[index],h,smoothstep(0,3,ring))
			span.append(Vector3(q.x,y,q.y))
		rim.append(span)
	for i in rim.size():
		var j=(i+1)%rim.size()
		for ring in belt.size()-1:
			# Looking out from centre, right is clockwise along the belt.
			for pair in [[i,ring],[i,ring+1],[j,ring+1],[i,ring],[j,ring+1],[j,ring]]:
				var c=paints[pair[0]]
				s.set_uv(Vector2(c.x,c.y))
				s.set_uv2(Vector2(c.z,c.w))
				s.add_vertex(rim[pair[0]][pair[1]])
	s.generate_normals()
	var horizon=MeshInstance3D.new()
	horizon.name="Horizon"
	horizon.mesh=s.commit()
	var mat=ShaderMaterial.new()
	mat.shader=SURFACE
	mat.set_shader_parameter("skyline",true)
	horizon.material_override=mat
	horizon.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	holder.add_child(horizon)

# Two small, non-colliding instanced meshes for the entire landscape. Fixed
# sample positions mean painting one patch never moves a distant flower.
static func _tuft(flower:bool)->ArrayMesh:
	var s=SurfaceTool.new()
	s.begin(Mesh.PRIMITIVE_TRIANGLES)
	var mat=StandardMaterial3D.new()
	mat.cull_mode=BaseMaterial3D.CULL_DISABLED
	mat.vertex_color_use_as_albedo=true
	mat.vertex_color_is_srgb=true
	s.set_material(mat)
	for i in 8:
		var axis=Vector3(cos(i*2.4),0,sin(i*2.4))
		var root=axis*.045-Vector3.UP*.035
		var width=axis.cross(Vector3.UP)*.032
		s.set_color(Color("20544b"))
		s.add_vertex(root-width)
		s.add_vertex(root+width)
		s.set_color(Color("d5ec6a") if i%2 else Color("78cd79"))
		s.add_vertex(root+axis*(.24-.023*i)+Vector3.UP*(.16+.028*i))
	if flower:
		var tip=Vector3(.045,.33,0)
		var petal=Vector3.RIGHT*.075
		for i in 5:
			s.set_color(Color("fda15f"))
			s.add_vertex(tip-Vector3.UP*.08)
			s.set_color(Color("fff1be"))
			s.add_vertex(tip+petal)
			petal=petal.rotated(Vector3.UP,TAU/5.)
			s.add_vertex(tip+petal)
	s.generate_normals()
	return s.commit()

static func _cleared(p:Vector2,disks:Array)->bool:
	for disk in disks:
		if p.distance_squared_to(Vector2(disk.x,disk.y))<=(disk.z+.4)*(disk.z+.4): return true
	return false

static func _foliage(holder:Node3D,zone:Dictionary,side:int,pitch:float,heights:PackedFloat32Array,colors:PackedVector4Array,buildings:Array)->void:
	var rng=RandomNumberGenerator.new()
	rng.seed=941346
	var batches=[[],[]]
	var stride=side+3
	var disks=[]
	disks.append_array(buildings)
	for f in zone.terrain.get("features",[]):
		if f.kind=="pad": disks.append(Vector3(f.pos[0],f.pos[1],f.radius))
	for i in 760:
		var col=rng.randi_range(1,side-1)
		var row=rng.randi_range(1,side-1)
		var idx=(row+1)*stride+col+1
		var scale_by=rng.randf_range(.48,1.14)
		var rotation=rng.randf_range(0,TAU)
		if colors[idx].x+colors[idx].w<.85: continue
		if maxf(absf(heights[idx+1]-heights[idx-1]),absf(heights[idx+stride]-heights[idx-stride]))>pitch*.85: continue
		var p=Vector2(col-side*.5,row-side*.5)*pitch
		if _cleared(p,disks): continue
		var basis=Basis(Vector3.UP,rotation).scaled(Vector3.ONE*scale_by)
		batches[int(i%4==0)].append(Transform3D(basis,Vector3(p.x,heights[idx],p.y)))
	for b in batches.size():
		if batches[b].is_empty(): continue
		var group=MultiMeshInstance3D.new()
		group.name="Flowers" if b else "Grasses"
		var mesh=MultiMesh.new()
		mesh.transform_format=MultiMesh.TRANSFORM_3D
		mesh.mesh=_tuft(b==1)
		mesh.instance_count=batches[b].size()
		for i in mesh.instance_count: mesh.set_instance_transform(i,batches[b][i])
		group.multimesh=mesh
		group.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		holder.add_child(group)

# Each optional disk is (horizontal X, horizontal Z, footprint radius).
static func build(parent:Node3D,zone:Dictionary,extent:float,buildings:Array=[])->void:
	if not zone.has("terrain"): return
	var holder=Node3D.new()
	holder.name="Terrain"
	parent.add_child(holder)
	var pitch=spacing(zone,extent)
	var half=half_cells(extent)
	var side=2*half
	var stride=side+3
	var heights=PackedFloat32Array()
	var colors=PackedVector4Array()
	heights.resize(stride*stride)
	colors.resize(stride*stride)
	colors.fill(PAINT[zone.terrain.biome])
	var filtered={"terrain":{"biome":zone.terrain.biome,"features":[]}}
	for row in stride:
		var z=(row-half-1)*pitch
		var brushes=filtered.terrain.features
		brushes.clear()
		for f in zone.terrain.get("features",[]):
			if absf(z-f.pos[1])<=influence_radius(f): brushes.append(f)
		if brushes.is_empty(): continue
		for col in stride:
			var p=Vector2((col-half-1)*pitch,z)
			heights[row*stride+col]=vertex(filtered,p)
			colors[row*stride+col]=weights(filtered,p)
	var material=ShaderMaterial.new()
	material.shader=SURFACE
	for z in range(0,side,TILE):
		for x in range(0,side,TILE):
			_tile(holder,Vector2i(x,z),side,pitch,heights,colors,material)
	_horizon(holder,zone,side,pitch,heights,colors)
	_foliage(holder,zone,side,pitch,heights,colors,buildings)
	holder.set_meta("pitch",pitch)
	holder.set_meta("triangles",2*side*side)

