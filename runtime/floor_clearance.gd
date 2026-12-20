@tool
extends RefCounted
## Offscreen obstacle sweeps for floor routes. A route is a list of straight
## segments. Test against continuous prisms without loading meshes or terrain
## colliders. The caller separately proves support beneath each segment.
const Levels=preload("res://runtime/levels.gd")
const Architecture=preload("res://runtime/architecture.gd")
const Terrain=preload("res://runtime/terrain.gd")
const Settings=preload("res://runtime/settings.gd")
const Fitted=preload("res://runtime/fitted.gd")
const Forge=preload("res://runtime/forge.gd")
const HEAD=Fitted.HEADROOM
const EPS=0.002
const PAD=0.03
const CELL=Vector3(8,4,8)
const HEIGHTS={"console":1.62,"house":3.48,"tower":3.5,"tree":2.89,"cactus":2.45,
	"crate":1.01,"barrel":1.17,"rock":0.87,"sign":2.33,"fence":1.17,"wall":2.8,
	"antenna":4,"lantern":2.54,"sphere":0.94,"box":1.0}

class Prism:
	var center:Vector2
	var right:Vector2
	var front:Vector2
	var half:Vector2
	var low:float
	var high:float
	var slope:float
	var floor_piece:bool
	var crown:float=0.0
	var lock:Dictionary
	var fitted:Dictionary
	var scale:float
	var stamp:int=-1

	# The actor's feet have an affine height over the swept segment.
	# Subtract the local incline to make sloped rails and slabs horizontal.
	# Both horizontal and vertical intervals must overlap at the same time.
	func intersects(a:Vector2,ay:float,b:Vector2,by:float)->bool:
		var d=a-center
		var delta=b-a
		var x=d.dot(right)
		var z=d.dot(front)
		var dx=delta.dot(right)
		var dz=delta.dot(front)
		var enter=0.0
		var leave=1.0
		if absf(dx)<0.000001:
			if absf(x)>half.x:return false
		else:
			var t=(-half.x-x)/dx
			var u=(half.x-x)/dx
			enter=maxf(enter,minf(t,u))
			leave=minf(leave,maxf(t,u))
			if leave<enter:return false
		if absf(dz)<0.000001:
			if absf(z)>half.y:return false
		else:
			var t=(-half.y-z)/dz
			var u=(half.y-z)/dz
			enter=maxf(enter,minf(t,u))
			leave=minf(leave,maxf(t,u))
			if leave<enter:return false
		var y0=ay-z*slope
		var dy=(by-ay)-dz*slope
		var start_y=y0+enter*dy
		var end_y=y0+leave*dy
		if minf(start_y,end_y)>=high-EPS:return false
		if maxf(start_y,end_y)+HEAD<=low:return false
		if crown>0 and maxf(start_y,end_y)>high-crown:
			# A roofless wall can end flush with an upper landing. The
			# centerline must still clear the actual wall. Taper only the
			# added horizontal margin at the crown so that descending
			# from the landing does not hit the support underneath it.
			for signum in [-1,1]:
				for face in [0,1]:
					var pos=x if face==0 else z
					var dpos=dx if face==0 else dz
					var loss=signum*pos+y0-(half[face]-crown+high)
					var rate=signum*dpos+dy
					if absf(rate)<0.000001:
						if loss>EPS:return false
					elif rate>0:
						leave=minf(leave,-loss/rate)
					else:
						enter=maxf(enter,-loss/rate)
					if leave<enter:return false
			if minf(y0+enter*dy,y0+leave*dy)>=high-EPS:return false
		return true

	func around(out:Array,padding:float):
		var radius=half+Vector2.ONE*(PAD+padding)
		for x in [-1,1]:
			for z in [-1,1]:
				out.append(center+right*(x*radius.x)+front*(z*radius.y))
		if slope!=0 and floor_piece:
			# The lower join sits between two rails. When walking back out,
			# first leave the expanded ends of both rails, then turn.
			out.append(center+front*radius.y)
			out.append(center-front*radius.y)

var _state
var _margin:float
var _extent:float
var _cells:Dictionary={}
var _stamp=0
var _zones:Dictionary={}

func setup(state,nav):
	_state=state
	_extent=Settings.extent(state.world)
	_margin=Settings.resolve(state.world).clearance
	_cells.clear()
	_zones.clear()
	for key in state.world.zones:
		_cells[key]={}
		var zone=state.world.zones[key]
		if zone.get("terrain",{}).get("features",[]):_zones[key]=zone
	var ids=state.world.props.keys()
	ids.sort()
	for id in ids:
		var p=state.world.props[id]
		if not p.get("solid",true): continue
		var zone:String=p.zone
		var pos=Vector2(p.pos[0],p.pos[1])
		var base:float=p.elevation if p.has("elevation") else Terrain.height(state.world.zones[zone],pos,_extent)
		var axis=Vector2.from_angle(-deg_to_rad(p.get("yaw",0)))
		var scale=float(p.get("scale",1.0))
		match p.kind:
			"level":
				_level(zone,pos,axis,base,p)
			"building":
				var c=Architecture.DEFAULTS.merged(p.building,true)
				for wall in Architecture.walls(p):_wall(zone,wall,base,base+c.height)
				for run in Architecture._runs(c):
					if run.gap:
						var dir=axis.rotated(-deg_to_rad(run.yaw))
						_insert(zone,pos+Vector2(-dir.y,dir.x)*run.offset,dir,Vector2(run.gap,Architecture.THICK),base+Architecture.PASSAGE,base+c.height).crown=_margin
				if c.roof:_insert(zone,pos,axis,Vector2(c.width+0.48,c.depth+0.48),base+c.height,base+c.height+0.09)
			"portal":
				for side in [-1,1]:
					_insert(zone,pos+axis*(1.29*scale*side),axis,Vector2(0.65,0.98)*scale,base,base+3.44*scale)
				_insert(zone,pos,axis,Vector2(3.39,0.89)*scale,base+3.22*scale,base+3.735*scale)
				if p.get("requires",{}):
					var gate=_insert(zone,pos,axis,Vector2(1.94,0.84)*scale,base,base+3.22*scale)
					gate.lock=p.requires
			"bridge":
				for side in [-1,1]:
					_insert(zone,pos+axis*(1.44*scale*side),axis,Vector2(0.13,6)*scale,base,base+scale)
			_:
				if p.has("mesh"):
					var size=Forge.size_of(p.mesh)*scale
					var bound=_insert(zone,pos,axis,Vector2(size.x,size.z),base,base+size.y)
					if Fitted.enabled(p.mesh):
						bound.fitted=p.mesh
						bound.scale=scale
				elif HEIGHTS.has(p.kind):
					var height=p.box_size[1] if p.has("box_size") else HEIGHTS[p.kind]
					_insert(zone,pos,axis,nav.kit_size(p)*scale,base,base+height*scale)

func _wall(zone:String,wall:Dictionary,base:float,top:float):
	var dir=Vector2.from_angle(-deg_to_rad(wall.yaw))
	var shape=_insert(zone,Vector2(wall.pos[0],wall.pos[1]),dir,Vector2(wall.size[0],wall.size[1]),base,top)
	shape.crown=_margin

func _level(zone:String,pos:Vector2,axis:Vector2,base:float,p:Dictionary):
	var s:Dictionary=p.level
	var dims=Vector2(s.width,s.depth)
	var climb:float=s.rise if s.shape in Levels.SLOPES else 0.0
	var h=base+climb*0.5
	_insert(zone,pos,axis,dims,h-Levels.SLAB,h,-climb/dims.y,true)
	if s.shape in Levels.ENCLOSED:
		var roof=s.get("roof",true)
		var top=base+s.rise
		if roof:
			_insert(zone,pos,axis,dims,top-Levels.SLAB,top,0,true)
			top-=Levels.SLAB
		for wall in Levels.walls(p):_wall(zone,wall,base,top)
		for face in Levels._faces(s):
			if face.door:
				var dir=axis.rotated(-deg_to_rad(face.yaw))
				var head=base+minf(2.55,s.rise-0.34)
				_insert(zone,pos+Vector2(-dir.y,dir.x)*face.offset,dir,Vector2(Levels.DOOR,Levels.WALL),head,top).crown=_margin
	elif s.get("rails",true):
		for side in [-1,1]:
			var rail=pos+axis*((s.width-Levels.RAIL)*side*0.5)
			_insert(zone,rail,axis,Vector2(Levels.RAIL,dims.y),h,h+Levels.GUARD,-climb/dims.y)

func _make(pos:Vector2,axis:Vector2,dims:Vector2,base:float,top:float,slope:float,floor_piece:bool)->Prism:
	var shape=Prism.new()
	shape.center=pos
	shape.right=axis
	shape.front=Vector2(-axis.y,axis.x)
	# Include clearance on uprights. Inflating walkable panels across their
	# end caps would seal every seam where a ramp meets a flat landing.
	shape.half=dims*0.5+Vector2.ONE*(0.0001 if floor_piece else _margin)
	shape.low=base
	shape.high=top
	shape.slope=slope
	shape.floor_piece=floor_piece
	return shape

func _insert(zone:String,pos:Vector2,axis:Vector2,dims:Vector2,base:float,top:float,slope=0.0,floor_piece=false)->Prism:
	var shape=_make(pos,axis,dims,base,top,slope,floor_piece)
	var span=shape.right.abs()*shape.half.x+shape.front.abs()*shape.half.y+Vector2.ONE*EPS
	var dy=absf(slope)*shape.half.y+EPS
	var lo=Vector3i((Vector3(pos.x-span.x,base-dy-HEAD,pos.y-span.y)/CELL).floor())
	var hi=Vector3i((Vector3(pos.x+span.x,top+dy,pos.y+span.y)/CELL).floor())
	var cells=_cells[zone]
	for x in range(lo.x,hi.x+1):
		for y in range(lo.y,hi.y+1):
			for z in range(lo.z,hi.z+1):
				var key=Vector3i(x,y,z)
				if not cells.has(key):cells[key]=[]
				cells[key].append(shape)
	return shape

# Every linear terrain triangle uses x, z and x-z as grid lines. The
# difference between ground and the travel segment peaks at a boundary.
func _terrain_clear(zone:String,a:Vector2,ay:float,b:Vector2,by:float)->bool:
	if not _zones.has(zone):return minf(ay,by)>=-EPS
	var site:Dictionary=_zones[zone]
	if Terrain.height(site,a,_extent)>ay+EPS or Terrain.height(site,b,_extent)>by+EPS:return false
	var pitch=Terrain.spacing(site,_extent)
	for axis in [Vector2.RIGHT,Vector2.DOWN,Vector2(1,-1)]:
		var start=a.dot(axis)/pitch
		var end=b.dot(axis)/pitch
		for line in range(floori(minf(start,end))+1,ceili(maxf(start,end))):
			var t=(line-start)/(end-start)
			if Terrain.height(site,a.lerp(b,t),_extent)>lerpf(ay,by,t)+EPS:return false
	return true

func _hit(shape:Prism,a:Vector2,ay:float,b:Vector2,by:float,out:Variant)->bool:
	if not shape.intersects(a,ay,b,by):return false
	if shape.lock and _state.meets(shape.lock):return false
	if shape.fitted:
		var head=(maxf(ay,by)+HEAD-shape.low)/shape.scale
		for rect:Rect2 in Fitted.footprints(shape.fitted,head):
			var delta=rect.get_center()*shape.scale
			var center=shape.center+shape.right*delta.x+shape.front*delta.y
			var fragment=_make(center,shape.right,rect.size*shape.scale,shape.low,shape.high,0.0,false)
			if fragment.intersects(a,ay,b,by):
				if out!=null:fragment.around(out,0.0)
				return true
		return false
	if out!=null:shape.around(out,_margin if shape.floor_piece else 0.0)
	return true

# Traverse only bins crossed by the foot trajectory. Every intersected bin
# contains the complete obstacle reference, even on empty streaming pages.
func _sweep(zone:String,a:Vector2,ay:float,b:Vector2,by:float,out:Variant=null)->bool:
	if not _cells.has(zone) or not a.is_finite() or not b.is_finite() or not is_finite(ay) or not is_finite(by):return false
	if maxf(absf(a.x),absf(a.y))>_extent or maxf(absf(b.x),absf(b.y))>_extent:return false
	if minf(ay,by)<-128.001 or maxf(ay,by)>268.001:return false
	if out==null and not _terrain_clear(zone,a,ay,b,by):return false
	var cells:Dictionary=_cells[zone]
	if not cells:return true
	var origin=Vector3(a.x,ay,a.y)/CELL
	var end=Vector3(b.x,by,b.y)/CELL
	var delta=end-origin
	var cell=Vector3i(origin.floor())
	var target=Vector3i(end.floor())
	var move=Vector3i(delta.sign())
	var step=Vector3.INF
	var edge=Vector3.INF
	for k in 3:
		if move[k]:
			step[k]=absf(1.0/delta[k])
			edge[k]=(cell[k]+(1 if move[k]>0 else 0)-origin[k])/delta[k]
	_stamp+=1
	var remaining=(target-cell).abs()
	var budget=remaining.x+remaining.y+remaining.z+1
	var blocked=false
	for i in budget:
		if cells.has(cell):
			for shape:Prism in cells[cell]:
				if shape.stamp==_stamp:continue
				shape.stamp=_stamp
				if _hit(shape,a,ay,b,by,out):
					if out==null or out.size()>=64:return false
					blocked=true
		if cell==target:return not blocked
		for k in 3:
			if cell[k]==target[k]:edge[k]=INF
		var next=edge.min_axis_index()
		cell[next]+=move[next]
		edge[next]+=step[next]
	return false

func clear(zone:String,a:Vector2,ay:float,b:Vector2,by:float)->bool:
	return _sweep(zone,a,ay,b,by)

func corners(zone:String,a:Vector2,ay:float,b:Vector2,by:float)->Array:
	var out=[]
	_sweep(zone,a,ay,b,by,out)
	if out.size()>64:out.resize(64)
	return out
