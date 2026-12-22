@tool
extends RefCounted
## Sparse navigation for grounded actors on an (x,z) heightfield. Expand each collision
## footprint by the configured actor radius. A ray tests the complete swept
## segment in local coordinates, so a coarse tick cannot cut through a wall.
## The only data indexed here are authored geometry and rules, never live nodes.
const Settings = preload("res://runtime/settings.gd")
const Levels = preload("res://runtime/levels.gd")
const Architecture = preload("res://runtime/architecture.gd")
const Terrain = preload("res://runtime/terrain.gd")
const Fitted=preload("res://runtime/fitted.gd")
const CELL = 8.0
const TILE_LIMIT = 768
const DEFAULT_SLOPE = 40.0
const PAD = 0.025
const MAX_EXPANSIONS = 256
const MAX_QUERIES = 4096
const MAX_BOX_TESTS = 20000
const MAX_GATES = 256
const CACHE_LIMIT = 256
# These are the X,Z lengths of art.gd's collision boxes, checked against
# the mesh factory by navigation_test.gd. Pickups have no physical blocker.
const SIZE = {
	"console":Vector2(1.19,0.89), "house":Vector2(6.06,4.13),
	"tower":Vector2(2.95,2.95), "tree":Vector2(0.38,0.38),
	"cactus":Vector2(0.56,0.39), "crate":Vector2(1.12,1.12),
	"barrel":Vector2(0.83,0.83), "rock":Vector2(1.32,1.23),
	"sign":Vector2(0.29,0.24), "fence":Vector2(3.43,0.24),
	"wall":Vector2(4.0,0.33), "antenna":Vector2(0.6,0.6),
	"lantern":Vector2(0.21,0.21), "sphere":Vector2(0.87,0.87),
	"box":Vector2.ONE
}

class Box:
	var center:Vector2
	var axis:Vector2
	var normal:Vector2
	var half:Vector2
	var gate:String
	var stamp:int = -1
	var fitted:Variant
	var fragments:Variant

	func corner(i:int)->Vector2:
		return center + axis*((half.x+PAD) if (i & 1) else -(half.x+PAD)) + normal*((half.y+PAD) if (i & 2) else -(half.y+PAD))

	func hit(origin:Vector2,delta:Vector2)->float:
		# Intersection interval along the finite segment, including contacts.
		var local = origin-center
		var enter := 0.0
		var leave := 1.0
		for i in 2:
			var direction = axis if i==0 else normal
			var p = local.dot(direction)
			var d = delta.dot(direction)
			var h = half[i]
			if absf(d)<0.000001:
				if absf(p)>h: return INF
			else:
				var t0 = (-h-p)/d
				var t1 = (h-p)/d
				enter=maxf(enter,minf(t0,t1))
				leave=minf(leave,maxf(t0,t1))
				if enter>leave: return INF
		return enter

class Surface:
	var index:int
	var pitch:float
	var bound:int
	var squared_rise:float
	var features:Array[Dictionary] = []
	var centers:Array[Vector2] = []
	var squared_radii:Array[float] = []
	var area:Rect2i

	func _init(zone:Dictionary,extent:float,ordinal:int,margin:float):
		index=ordinal
		pitch=Terrain.spacing(zone,extent)
		bound=Terrain.half_cells(extent)
		var limit = tan(deg_to_rad(zone.terrain.get("slope",DEFAULT_SLOPE))) * pitch
		squared_rise=limit*limit+1e-8
		for feature in zone.terrain.get("features",[]):
			if feature.kind=="paint": continue
			var radius = Terrain.influence_radius(feature)
			var center = Vector2(feature.pos[0],feature.pos[1])
			# One changed vertex may affect all four adjacent quads.
			var pad = Vector2.ONE*(radius+pitch+margin+0.001)
			var lo = Vector2i(((center-pad)/CELL).floor())
			var hi = Vector2i(((center+pad)/CELL).floor())
			var rect = Rect2i(lo,hi-lo+Vector2i.ONE)
			area=rect if features.is_empty() else area.merge(rect)
			features.append(feature)
			centers.append(center)
			squared_radii.append(radius*radius)

	func affecting(lo:Vector2,hi:Vector2)->Array:
		var result = []
		for i in features.size():
			var center = centers[i]
			if center.distance_squared_to(center.clamp(lo,hi))<=squared_radii[i]:
				result.append(features[i])
		return result

var _state
var floors
var _extent:float
var _margin:float
var _enabled:bool
var _bins := {}
var _surfaces := {}
var _tiles := {}
var _fifo:Array[Vector3i] = []
var _tile_builds := 0
var _tile_hits := 0
var _tile_evictions := 0
var _remaining_tiles := 0
var _doors := {}
var _conditional := {}
var _blocked_doors := {}
var _spots := {} # prop ID -> its boxes and the cells they are in
var _owner := "" # the prop being indexed
var _cache := {}
var _serial := 0
var _boxes := 0
var _searching := false
var _limited := false
var _remaining_tests := 0
var _remaining_rays := 0
var _remaining_nodes := 0
var _remaining_gates := 0
var _calls := 0
var _failures := 0
var _limits := 0
var _hits := 0
var _tested := 0
var _expanded := 0
var _fitted_builds := 0

static func _pt(p:Array)->Vector2:
	return Vector2(p[0],p[1])

static func _cell(p:Vector2)->Vector2i:
	return Vector2i(floori(p.x/CELL), floori(p.y/CELL))

static func _mesh_size(p:Dictionary)->Vector2:
	var factory = preload("res://runtime/forge.gd")
	var dims:Vector3 = factory.size_of(p.mesh)
	return Vector2(dims.x,dims.z)

static func kit_size(p:Dictionary)->Vector2:
	if p.has("box_size"): return Vector2(p.box_size[0],p.box_size[2])
	match p.get("kind"):
		"bridge": return Vector2(3.01,6)
		"portal": return Vector2(3.23,0.98)
	return SIZE.get(p.get("kind",""),Vector2.ZERO)

## Conservative, orientation-independent blocker radius for streaming.
static func radius(p:Dictionary)->float:
	var kind = p.get("kind","")
	var size:Vector2 = kit_size(p)
	match kind:
		"level": return Levels.radius(p)
		"building": return Architecture.radius(p)
	if p.has("mesh"): size=_mesh_size(p)
	return maxf(1.0,0.5*size.length())*p.get("scale",1.0)

func conditional(zone:String)->bool:
	return _conditional.has(zone)

func setup(state)->void:
	floors=null
	_state = state
	var cfg = Settings.resolve(state.world)
	_extent = Settings.extent(state.world)
	_margin = cfg.clearance
	_enabled = cfg.navigation
	_cache.clear()
	_bins.clear()
	_surfaces.clear()
	_tiles.clear()
	_fifo.clear()
	_tile_builds=0
	_tile_hits=0
	_tile_evictions=0
	_doors.clear()
	_conditional.clear()
	_blocked_doors.clear()
	_boxes = 0
	_calls = 0
	_failures = 0
	_limits = 0
	_hits = 0
	_tested = 0
	_expanded = 0
	_fitted_builds = 0
	_serial = 0
	for zone in state.world.zones:
		_bins[zone] = {}
		_doors[zone] = []
		var region = state.world.zones[zone]
		if _enabled and region.has("terrain"):
			var ground = Surface.new(region,_extent,_surfaces.size(),_margin)
			if ground.features: _surfaces[zone]=ground
	_spots.clear()
	var ids = state.world.props.keys()
	ids.sort()
	_index(ids)

# Scripts moved, turned, hid, showed or copied these props. They may do so
# again, so whoever walks there checks the way at every step from now on.
func update(ids:Array)->void:
	for id in ids:
		for spot in _spots.get(id,[]):
			for x in range(spot.lo.x,spot.hi.x+1):
				for z in range(spot.lo.y,spot.hi.y+1): _bins[spot.zone][Vector2i(x,z)].erase(spot.shape)
			_boxes-=1
		_spots.erase(id)
		_blocked_doors.erase(id)
		for doors in _doors.values(): doors.erase(id)
		_conditional[_state.world.props[id].zone]=true
	_cache.clear()
	_tiles.clear()
	_fifo.clear()
	floors=null
	_index(ids)

func _index(ids:Array)->void:
	var state=_state
	for id in ids:
		_owner=id
		var p = state.world.props[id]
		if not _bins.has(p.zone) or not p.get("solid",true): continue
		var k = p.kind
		var scale = float(p.get("scale",1.0))
		if p.has("elevation"):
			var site=Terrain.height(state.world.zones[p.zone],_pt(p.pos),_extent)
			var rise=p.elevation-site
			# A sized block can sit entirely below a flat ground plane.
			# Uneven terrain may expose an edge, so retain it conservatively.
			if p.has("box_size") and not _surfaces.has(p.zone) and rise+p.box_size[1]*scale<=0: continue
			if rise>=2.05:
				if k=="portal":_blocked_doors[id]=true
				continue
			if _enabled and k=="level" and rise>0.12:
				_insert(p,Vector2(p.level.width,p.level.depth))
				continue
			if k=="portal" and absf(rise)>0.12:
				_blocked_doors[id]=true
				continue
		if k=="portal":
			var grounded=true
			if p.has("arrival_elevation"):
				var landing=Terrain.height(state.world.zones[p.to],_pt(p.get("arrival",[0,0])),_extent)
				grounded=absf(p.arrival_elevation-landing)<=0.12
			if grounded: _doors[p.zone].append(id)
			else: _blocked_doors[id]=true
			if _enabled:
				# The gate's decorative posts are open in the player physics
				# scene. Explicitly avoid them and reject undersized arches.
				for side in [-1,1]:
					_insert(p,Vector2(0.65,0.98),1.29*side)
				if 0.965*scale<=_margin or 3.22*scale<=1.74:
					_blocked_doors[id] = true
			if p.get("requires",{}) or _blocked_doors.has(id):
				_conditional[p.zone] = true
				_insert(p,Vector2(1.94,0.84),0.0,id)
		elif _enabled and k=="bridge":
			for side in [-1,1]:
				_insert(p,Vector2(0.13,6),1.44*side)
		elif _enabled and k=="level":
			for wall in Levels.walls(p):
				_insert({"zone":p.zone,"pos":wall.pos,"yaw":wall.yaw},_pt(wall.size))
		elif _enabled and k=="building":
			# Architecture returns the actual wall segments in world space.
			# Preserve the door gaps, including those in interior partitions.
			for wall in Architecture.walls(p):
				_insert({"zone":p.zone,"pos":wall.pos,"yaw":wall.yaw},_pt(wall.size))
		elif _enabled and p.has("mesh"):
			var bounds=_insert(p,_mesh_size(p))
			if Fitted.enabled(p.mesh):bounds.fitted=p
		elif _enabled and SIZE.has(k):
			_insert(p,kit_size(p))

# On terrain the actor's ground level may rise above the prop base. Bound
# this rise with the highest vertex of every overlapping terrain triangle.
func _head_plane(p:Dictionary,ground:Surface)->float:
	if not ground:return Fitted.HEADROOM
	var center=_pt(p.pos)
	var reach=Vector2.ONE*(radius(p)+_margin)
	var lo=((center-reach)/ground.pitch).floor()
	var hi=((center+reach)/ground.pitch).ceil()
	var features=ground.affecting(lo*ground.pitch,hi*ground.pitch)
	if not features:return Fitted.HEADROOM
	# Large footprints on rough land use the entire height conservatively.
	if (1+hi.x-lo.x)*(1+hi.y-lo.y)>1024:return INF
	var zone={"terrain":{"features":features}}
	var floor_y=Terrain.height(zone,center,_extent)
	var high=floor_y
	for z in range(int(lo.y),int(hi.y)+1):
		for x in range(int(lo.x),int(hi.x)+1):
			high=maxf(high,Terrain.vertex(zone,Vector2(x,z)*ground.pitch))
	return Fitted.HEADROOM+high-floor_y

# One inexpensive broad-phase bound per prop. Only a candidate sweep can
# request its local blockers, keeping initial setup independent of detail.
func _pieces(bounds:Box)->Array:
	if bounds.fragments!=null:return bounds.fragments
	var p:Dictionary=bounds.fitted
	var scale=float(p.get("scale",1.0))
	var ceiling=_head_plane(p,_surfaces.get(p.zone))/scale
	var fragments=[]
	for rect:Rect2 in Fitted.footprints(p.mesh,ceiling):
		var piece=Box.new()
		var offset=rect.get_center()*scale
		piece.center=bounds.center+bounds.axis*offset.x+bounds.normal*offset.y
		piece.axis=bounds.axis
		piece.normal=bounds.normal
		piece.half=rect.size*(0.5*scale)+Vector2.ONE*_margin
		fragments.append(piece)
	bounds.fragments=fragments
	_fitted_builds+=1
	return fragments

func _insert(p:Dictionary,size:Vector2,offset:float=0.0,gate:String="")->Box:
	var scale = float(p.get("scale",1.0))
	var shape = Box.new()
	shape.gate = gate
	# Positive Godot Y rotation turns the local X axis toward negative Z.
	shape.axis = Vector2.from_angle(-deg_to_rad(p.get("yaw",0)))
	shape.normal = Vector2(-shape.axis.y,shape.axis.x)
	shape.center = _pt(p.pos)+shape.axis*(scale*offset)
	shape.half = size*(scale*0.5)+Vector2.ONE*_margin
	var span = shape.axis.abs()*shape.half.x + shape.normal.abs()*shape.half.y + Vector2.ONE*0.001
	var lo = _cell(shape.center-span)
	var hi = _cell(shape.center+span)
	var bins = _bins[p.zone]
	if (1.0+hi.x-lo.x)*(1.0+hi.y-lo.y)>65536: return shape
	for x in range(lo.x,hi.x+1):
		for z in range(lo.y,hi.y+1):
			var key = Vector2i(x,z)
			if not bins.has(key): bins[key]=[]
			bins[key].append(shape)
	_spots.get_or_add(_owner,[]).append({"zone":p.zone,"lo":lo,"hi":hi,"shape":shape})
	_boxes+=1
	return shape

func stats()->Dictionary:
	var info={"queries":_calls,"blocked":_failures,"limited":_limits,"cache_hits":_hits,
		"shapes":_boxes,"fitted_builds":_fitted_builds,"rays":_serial,"box_tests":_tested,"expanded":_expanded,
		"tiles":_tiles.size(),"tile_builds":_tile_builds,"tile_hits":_tile_hits,
		"tile_evictions":_tile_evictions}
	if floors!=null:info.floors=floors.stats()
	return info

# Build only the 8 m bins actually crossed by a sweep. Adjacent bins overlap
# by the clearance radius, so an actor just inside a boundary cannot clip a
# steep cell just outside it. No renderer, collider or loaded region needed.
func _terrain_tile(ground:Surface,cell:Vector2i,solids:Array)->Array:
	var key = Vector3i(cell.x,cell.y,ground.index)
	if _tiles.has(key):
		_tile_hits+=1
		return _tiles[key]
	if _searching:
		_remaining_tiles-=1
		if _remaining_tiles<0:
			_limited=true
			return []
	var blockers = _sample_tile(ground,cell,solids)
	if _fifo.size()==TILE_LIMIT:
		var slot = _tile_evictions % TILE_LIMIT
		_tiles.erase(_fifo[slot])
		_fifo[slot]=key
		_tile_evictions+=1
	else:
		_fifo.append(key)
	_tiles[key]=blockers
	_tile_builds+=1
	return blockers

func _sample_tile(ground:Surface,cell:Vector2i,solids:Array)->Array:
	var pitch = ground.pitch
	var border = Vector2.ONE*(_margin+0.001)
	var lo = ((Vector2(cell)*CELL-border)/pitch).floor().maxf(-ground.bound)
	var hi = ((Vector2(cell+Vector2i.ONE)*CELL+border)/pitch).ceil().minf(ground.bound)
	var width = int(hi.x-lo.x)
	var depth = int(hi.y-lo.y)
	if width<=0 or depth<=0: return solids
	var features = ground.affecting(lo*pitch,hi*pitch)
	if not features: return solids
	var zone = {"terrain":{"features":features}}
	var heights = PackedFloat32Array()
	var stride = width+1
	heights.resize(stride*(depth+1))
	for z in depth+1:
		for x in stride:
			heights[z*stride+x]=Terrain.vertex(zone,(lo+Vector2(x,z))*pitch)
	# Test BOTH triangles across the same NW-SE diagonal used for physics.
	# One over-steep triangle closes its whole quad. Coalesce equal blocked
	# runs on successive rows into a single rectangle for visibility search.
	var blockers = solids.duplicate()
	var previous = {}
	for z in depth:
		var row = {}
		var left = -1
		for x in stride:
			if x<width:
				var at = z*stride+x
				var nw = heights[at]
				var ne = heights[at+1]
				var sw = heights[at+stride]
				var se = heights[at+stride+1]
				if Vector2(ne-nw,se-ne).length_squared()>ground.squared_rise or Vector2(se-sw,sw-nw).length_squared()>ground.squared_rise:
					if left<0: left=x
					continue
			if left<0: continue
			var span = Vector2i(left,x)
			var wall:Box = previous.get(span)
			if wall:
				wall.center.y+=pitch*0.5
				wall.half.y+=pitch*0.5
			else:
				wall=Box.new()
				wall.axis=Vector2.RIGHT
				wall.normal=Vector2.DOWN
				wall.center=(lo+Vector2((x+left)*0.5,z+0.5))*pitch
				wall.half=Vector2(x-left,1.0)*(pitch*0.5)+Vector2.ONE*_margin
				blockers.append(wall)
			row[span]=wall
			left=-1
		previous=row
	return blockers

func _inside(p:Vector2)->bool:
	return p.is_finite() and maxf(absf(p.x),absf(p.y))<=_extent

func _allowed(id:String)->bool:
	var p = _state.world.props[id]
	return not _blocked_doors.has(id) and _state.meets(p.get("requires",{}))

func open(id:String)->bool:
	var p = _state.world.props.get(id)
	if not p or p.kind!="portal" or not _allowed(id): return false
	var center = _pt(p.pos)
	var arrival = _pt(p.get("arrival",[0,0]))
	return clear(p.zone,center,center) and clear(p.to,arrival,arrival)

func clear(zone:String,start:Vector2,end:Vector2)->bool:
	if not _bins.has(zone) or not _inside(start) or not _inside(end): return false
	var box = _first(zone,start,end)
	return box==null and not (_searching and _limited)

func _first(zone:String,start:Vector2,end:Vector2)->Box:
	if _searching:
		_remaining_rays-=1
		if _remaining_rays<0 or _limited:
			_limited = true
			return null
	_serial+=1
	var bins = _bins[zone]
	var ground:Surface = _surfaces.get(zone)
	if bins.is_empty() and not ground: return null
	var delta = end-start
	var cell = _cell(start)
	var last = _cell(end)
	var dx = signi(last.x-cell.x)
	var dz = signi(last.y-cell.y)
	var sx = absf(CELL/delta.x) if dx else INF
	var sz = absf(CELL/delta.y) if dz else INF
	var tx = ((cell.x+int(dx>0))*CELL-start.x)/delta.x if dx else INF
	var tz = ((cell.y+int(dz>0))*CELL-start.y)/delta.y if dz else INF
	var first:Box = null
	var best = INF
	# Scan only buckets crossed by this ray. Stop at a hit in the current
	# bucket. A shape that spans several buckets is intersected only once.
	while true:
		var on_ground = ground!=null and ground.area.has_point(cell)
		if on_ground or bins.has(cell):
			var blockers:Array = _terrain_tile(ground,cell,bins.get(cell,[])) if on_ground else bins[cell]
			if _searching and _limited: return null
			for shape:Box in blockers:
				if shape.stamp==_serial: continue
				shape.stamp=_serial
				if _searching:
					_remaining_tests-=1
					if _remaining_tests<0:
						_limited=true
						return null
				_tested+=1
				if shape.gate!="" and _allowed(shape.gate): continue
				var at = shape.hit(start,delta)
				if at>=best:continue
				if shape.fitted==null:
					best=at
					first=shape
					continue
				# Return the actual blocker, so detour corners belong to a
				# post or wall rather than the whole visual bounding box.
				for piece:Box in _pieces(shape):
					if _searching:
						_remaining_tests-=1
						if _remaining_tests<0:
							_limited=true
							return null
					_tested+=1
					var hit=piece.hit(start,delta)
					if hit<best:
						best=hit
						first=piece
		if cell==last or best<=minf(tx,tz): break
		if cell.y==last.y or (cell.x!=last.x and tx<tz):
			tx+=sx
			cell.x+=dx
		else:
			tz+=sz
			cell.y+=dz
	return first

func _walk(zone:String,start:Vector2,end:Vector2)->Array:
	var key = [zone,start,end]
	if _cache.has(key):
		_hits+=1
		return _cache[key]
	var result = _detour(zone,start,end)
	# A route may become invalid if a door in this zone closes. Other
	# obstacles are immutable for the duration of a world revision.
	if not _limited and not _conditional.has(zone):
		if _cache.size()>=CACHE_LIMIT: _cache.erase(_cache.keys()[0])
		_cache[key]=result
	return result

# Lazy visibility search. From each frontier point, cast to the goal. If
# blocked, consider the four outside corners of the blocking box. If another
# box hides a corner, include its corners too. This handles runs of overlapping
# fence segments without rasterizing a potentially 2048x2048 metre map.
func _detour(zone:String,start:Vector2,end:Vector2)->Array:
	if not _inside(start) or not _inside(end): return []
	if clear(zone,start,end): return [end]
	if not clear(zone,end,end) or not clear(zone,start,start): return []
	var front = [start]
	var costs = {start:0.0}
	var scores = {start:start.distance_to(end)}
	var parents = {}
	var closed = {}
	while not front.is_empty() and not _limited:
		_remaining_nodes-=1
		if _remaining_nodes<0:
			_limited=true
			break
		_expanded+=1
		var index = 0
		for i in range(1,front.size()):
			if scores[front[i]]<scores[front[index]]: index=i
		var at:Vector2 = front.pop_at(index)
		closed[at]=true
		var barrier = _first(zone,at,end)
		if _limited: break
		if barrier==null:
			var waypoints = [end]
			while at!=start:
				waypoints.append(at)
				at=parents[at]
			waypoints.reverse()
			return waypoints
		var consider = [barrier]
		var seen = {barrier:true}
		while consider and not _limited:
			var shape:Box = consider.pop_back()
			for i in 4:
				var point = shape.corner(i)
				if not _inside(point) or closed.has(point): continue
				var cost = costs[at] + at.distance_to(point)
				if costs.get(point,INF)<=cost: continue
				var obstruction = _first(zone,at,point)
				if _limited: break
				if obstruction!=null:
					if not seen.has(obstruction):
						seen[obstruction]=true
						consider.append(obstruction)
					continue
				if not costs.has(point): front.append(point)
				parents[point]=at
				costs[point]=cost
				scores[point]=cost+point.distance_to(end)
	return []

func _append(path_steps:Array,zone:String,points:Array,door:String=""):
	for i in points.size():
		path_steps.append({"zone":zone,"pos":points[i],"portal":door if i==points.size()-1 else ""})

func _plan(from_zone:String,start:Vector2,to_zone:String,target:Vector2)->Array:
	if not _bins.has(from_zone) or not _bins.has(to_zone): return []
	if not _inside(start) or not _inside(target): return []
	if from_zone==to_zone:
		var local = _walk(from_zone,start,target)
		if local:
			var steps = []
			_append(steps,from_zone,local)
			return steps
	if _doors[from_zone].is_empty(): return []
	if not clear(from_zone,start,start) or not clear(to_zone,target,target): return []
	var queue = [{"zone":from_zone,"pos":start,"steps":[]}]
	var seen = {}
	var index = 0
	# Each portal leads to a fixed arrival. Visiting by door (not by zone)
	# allows alternate entrances when a wall separates two districts.
	while index<queue.size() and not _limited:
		var item = queue[index]
		index+=1
		for door in _doors[item.zone]:
			if seen.has(door): continue
			_remaining_gates-=1
			if _remaining_gates<0 or _limited:
				_limited=true
				return []
			if not open(door):
				seen[door]=true
				continue
			var p = _state.world.props[door]
			var approach = _walk(item.zone,item.pos,_pt(p.pos))
			if not approach: continue
			seen[door]=true
			var continuation = item.steps.duplicate()
			_append(continuation,item.zone,approach,door)
			var arrival = _pt(p.get("arrival",[0,0]))
			if p.to==to_zone:
				# Finish before inspecting unrelated exits in this zone.
				var final = _walk(to_zone,arrival,target)
				if final:
					_append(continuation,to_zone,final)
					return continuation
			queue.append({"zone":p.to,"pos":arrival,"steps":continuation})
	return []

func route(from_zone:String,start:Vector2,to_zone:String,target:Vector2)->Array:
	_calls+=1
	_searching=true
	_limited=false
	_remaining_nodes=MAX_EXPANSIONS
	_remaining_rays=MAX_QUERIES
	_remaining_tests=MAX_BOX_TESTS
	_remaining_gates=MAX_GATES
	_remaining_tiles=TILE_LIMIT
	var result = _plan(from_zone,start,to_zone,target)
	_searching=false
	if _limited:
		_limits+=1
		result=[]
	if result.is_empty(): _failures+=1
	return result

func path(from_zone:String,start:Vector2,to_zone:String,target:Vector2)->Array:
	return route(from_zone,start,to_zone,target)

# Ground navigation marks elevated portals as unavailable. The multilevel
# search instead checks support and headroom on both sides of each portal.
func open3(id:String)->bool:
	var p=_state.world.props.get(id)
	if not p or p.kind!="portal":return false
	var scale=float(p.get("scale",1))
	return 0.965*scale>_margin and 3.22*scale>1.74 and _state.meets(p.get("requires",{}))

func route3(from_zone:String,start:Vector2,start_y:float,to_zone:String,target:Vector2,target_y:float)->Array:
	if not _bins.has(from_zone) or not _bins.has(to_zone):return []
	if not _inside(start) or not _inside(target) or not is_finite(start_y) or not is_finite(target_y):return []
	if floors==null:
		floors=preload("res://runtime/floor_routes.gd").new()
		floors.setup(_state,self)
	_calls+=1
	var steps=floors.route(from_zone,start,start_y,to_zone,target,target_y)
	if steps.is_empty():_failures+=1
	return steps
