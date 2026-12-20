@tool
extends RefCounted
## Shared static triangle surfaces and conservative actor footprints. Only the
## renderer and editor instantiate physics bodies. Offscreen routes use data.
const Atelier=preload("res://runtime/atelier.gd")
const SHAPE_LIMIT=512
const FOOTPRINT_LIMIT=128
const FACE_LIMIT=32
const GRID=48
const HEADROOM=1.745  # The standard 1.74 m NPC capsule plus 5 mm.
static var _shapes={}
static var _triangles={}
static var _footprints={}

static func enabled(spec:Dictionary)->bool:
	var fit=spec.get("collision")
	return spec.get("profile")=="atelier" and fit is Dictionary and fit.get("mode")=="fitted"

static func _key(spec:Dictionary)->String:
	# Size, variation and the complete recipe determine the local positions.
	# Instance transforms, display palette, images and locks are independent.
	return JSON.stringify([spec.kind,int(spec.seed),spec.size,spec.get("design"),spec.collision],"",true,true).sha256_text()

static func _faces(spec:Dictionary,key:String)->PackedVector3Array:
	if not _triangles.has(key):
		if _triangles.size()>=FACE_LIMIT:_triangles.erase(_triangles.keys().front())
		_triangles[key]=Atelier.collision_faces(spec)
	return _triangles[key]

static func shape(spec:Dictionary)->ConcavePolygonShape3D:
	var key=_key(spec)
	if _shapes.has(key):
		var existing=_shapes[key].get_ref()
		if existing!=null:return existing
	var faces=_faces(spec,key)
	if faces.is_empty():return null
	var surface=ConcavePolygonShape3D.new()
	surface.backface_collision=true
	surface.set_faces(faces)
	if _shapes.size()>=SHAPE_LIMIT:_shapes.erase(_shapes.keys().front())
	_shapes[key]=weakref(surface)
	return surface

static func _cell(v:float,length:float)->int:
	return clampi(floori((v/length+0.5)*GRID),0,GRID-1)

# Return conservative local rectangles under the vertical head limit. A single
# tall prop may contain several independent posts, through-holes and lintels.
# A row bitmask bounds the work even when the mesh has thousands of triangles.
static func _project(faces:PackedVector3Array,width:float,depth:float,ceiling:float)->Array:
	var rows=PackedInt64Array()
	rows.resize(GRID)
	var left=PackedFloat32Array()
	left.resize(GRID)
	left.fill(INF)
	var right=PackedFloat32Array()
	right.resize(GRID)
	right.fill(-INF)
	var front=left.duplicate()
	var back=right.duplicate()
	for i in range(0,faces.size(),3):
		var a=faces[i]
		var b=faces[i+1]
		var c=faces[i+2]
		if minf(a.y,minf(b.y,c.y))>ceiling:continue
		var lo=a.min(b).min(c)
		var hi=a.max(b).max(c)
		if hi.y>ceiling:
			# Clip the projected bounds to the actor's head plane. Keep the
			# low vertices and each crossing of that plane by an edge.
			lo=Vector3.INF
			hi=-Vector3.INF
			var prev=c
			for point in [a,b,c]:
				if point.y<=ceiling:
					lo=lo.min(point)
					hi=hi.max(point)
				if (point.y<=ceiling)!=(prev.y<=ceiling):
					var hit=prev.lerp(point,(ceiling-prev.y)/(point.y-prev.y))
					lo=lo.min(hit)
					hi=hi.max(hit)
				prev=point
		var x0=_cell(lo.x,width)
		var x1=_cell(hi.x,width)
		var z0=_cell(lo.z,depth)
		var z1=_cell(hi.z,depth)
		# Store the actual outer edge for each bin. Clearances should stay
		# exact for ordinary axis-aligned doorposts, even on a coarse grid.
		left[x0]=minf(left[x0],lo.x)
		right[x1]=maxf(right[x1],hi.x)
		front[z0]=minf(front[z0],lo.z)
		back[z1]=maxf(back[z1],hi.z)
		var mask=((1<<(x1-x0+1))-1)<<x0
		for z in range(z0,z1+1):rows[z]|=mask
	var result=[]
	var row=0
	while row<GRID:
		var end=row
		while end+1<GRID and rows[end+1]==rows[row]:end+=1
		if rows[row]:
			# Outer strips keep exact boundaries. Between two overlapping
			# masks geometry may continue across their common grid line.
			var start_z=front[row]
			var end_z=back[end]
			if row>0 and (rows[row-1]&rows[row])!=0:
				start_z=depth*(float(row)/GRID-0.5)
			if end+1<GRID and (rows[end+1]&rows[end])!=0:
				end_z=depth*(float(end+1)/GRID-0.5)
			var bits=rows[row]
			var x=0
			while bits!=0:
				while (bits&1)==0:
					x+=1
					bits>>=1
				var first=x
				while (bits&1)!=0:
					x+=1
					bits>>=1
				var corner=Vector2(left[first],start_z)
				result.append(Rect2(corner,Vector2(right[x-1],end_z)-corner))
		row=end+1
	return result

static func footprints(spec:Dictionary,head_limit:float)->Array:
	var height=minf(spec.size[1],head_limit)
	var key=[_key(spec),height]
	if _footprints.has(key):return _footprints[key]
	var faces=_faces(spec,key[0])
	if faces.is_empty():
		var size=Vector2(spec.size[0],spec.size[2])
		return [Rect2(size*-0.5,size)]
	var result=_project(faces,spec.size[0],spec.size[2],height)
	if _footprints.size()>=FOOTPRINT_LIMIT:_footprints.erase(_footprints.keys().front())
	_footprints[key]=result
	return result
