@tool
extends RefCounted
## Visibility graph on the walkable surface of each authored solid.
## Only an explicit portal may change zone. Only a continuous support or
## a join between two supports may advance a pedestrian within a zone.
const Levels=preload("res://runtime/levels.gd")
const Terrain=preload("res://runtime/terrain.gd")
const Settings=preload("res://runtime/settings.gd")
const Clearance=preload("res://runtime/floor_clearance.gd")
const BIN=8.0
const EPS=0.0004
const MAX_EXPANDED=2048
const MAX_SWEEPS=16000
const MAX_RELAX=8192
const MAX_BENDS=32
const MAX_CACHE=128
const GROUND=-1

class Surface:
	var zone:String
	var center:Vector2
	var side:Vector2
	var front:Vector2
	var half:Vector2
	var y:float
	var grade:float
	var links:Array=[]
	func height(p:Vector2)->float:
		return y-(p-center).dot(front)*grade
	func contains(p:Vector2)->bool:
		var v=p-center
		return absf(side.dot(v))<=half.x+EPS and absf(front.dot(v))<=half.y+EPS

class Site:
	var zone:String
	var pos:Vector2
	var y:float
	var supports:Array=[]
	var gates:Dictionary={}
	func distance(other:Site)->float:
		return sqrt(pos.distance_squared_to(other.pos)+(y-other.y)*(y-other.y))

var clearance=Clearance.new()
var _nav:WeakRef
var _world:Dictionary
var _extent:float
var _pitch:float
var _margin:float
var _bins:Dictionary={}
var _floors:Array[Surface]=[]
var _sites:Array[Site]=[]
var _ids:Dictionary={}
var _ground_exits:Dictionary={}
var _cache:Dictionary={}
var _conditional=false
var _portal_count=0
var _stats:Dictionary
var _sweeps:int
var _attempts:int
var _limited:bool

static func _point(p:Array)->Vector2:
	return Vector2(p[0],p[1])

static func _key(at:Vector2,y:float)->Vector3i:
	return Vector3i(floori(at.x/BIN),floori(y/BIN),floori(at.y/BIN))

func _ground(zone:String,p:Vector2)->float:
	return Terrain.height(_world.zones[zone],p,_extent)

func setup(state,nav):
	_nav=weakref(nav)
	_world=state.world
	_extent=Settings.extent(_world)
	_pitch=Terrain.step(_extent)
	_margin=Settings.resolve(_world).clearance
	_bins.clear()
	_floors.clear()
	_sites.clear()
	_ids.clear()
	_ground_exits.clear()
	_cache.clear()
	_conditional=false
	_portal_count=0
	_stats={"queries":0,"hits":0,"limited":0,"expanded":0,"sweeps":0,"blocked":0}
	clearance.setup(state,nav)
	for zone in _world.zones:
		_bins[zone]={}
		_ground_exits[zone]={}
	var ids=_world.props.keys()
	ids.sort()
	var gates=[]
	for id in ids:
		var p=_world.props[id]
		if p.kind=="level":
			_add_floor(p,false)
			if p.level.shape in Levels.ENCLOSED and p.level.get("roof",true):_add_floor(p,true)
		elif p.kind=="portal":
			gates.append(id)
			_conditional=_conditional or not p.get("requires",{}).is_empty()
	# Index all supports before computing joins, independent of creation order.
	for f in _floors:
		for signum in [-1,1]:
			_join(f,f.front*(signum*f.half.y))
			if f.grade==0:_join(f,f.side*(signum*f.half.x))
	for id in gates:
		var p=_world.props[id]
		var at=_point(p.pos)
		var entry=_point(p.get("arrival",[0,0]))
		var door=_site(p.zone,at,p.get("elevation",_ground(p.zone,at)))
		var exit=_site(p.to,entry,p.get("arrival_elevation",_ground(p.to,entry)))
		if door.supports and exit.supports:
			var source=_register(door,true)
			var dest=_register(exit,true)
			_sites[source].gates[id]=dest
			_portal_count+=1
	_ids.clear()

func stats()->Dictionary:
	var d=_stats.duplicate()
	d.faces=_floors.size()
	d.anchors=_sites.size()
	d.gates=_portal_count
	d.cache=_cache.size()
	return d

func _add_floor(p:Dictionary,roof:bool):
	var f=Surface.new()
	f.zone=p.zone
	f.center=_point(p.pos)
	f.side=Vector2.from_angle(-deg_to_rad(p.get("yaw",0)))
	f.front=Vector2(-f.side.y,f.side.x)
	f.half=Vector2(p.level.width,p.level.depth)*0.5
	var climb=p.level.rise if p.level.shape in Levels.SLOPES else 0.0
	f.grade=climb/float(p.level.depth)
	f.y=p.elevation+climb*0.5+(p.level.rise if roof else 0.0)
	var span=f.side.abs()*f.half.x+f.front.abs()*f.half.y+Vector2.ONE*EPS
	var lo=_key(f.center-span,f.y-0.5*climb-EPS)
	var hi=_key(f.center+span,f.y+0.5*climb+EPS)
	var bins=_bins[f.zone]
	for x in range(lo.x,hi.x+1):
		for y in range(lo.y,hi.y+1):
			for z in range(lo.z,hi.z+1):
				var key=Vector3i(x,y,z)
				if not bins.has(key):bins[key]=[]
				bins[key].append(_floors.size())
	_floors.append(f)

func _site(zone:String,pos:Vector2,y:float)->Site:
	var s=Site.new()
	s.zone=zone
	s.pos=pos
	s.y=y
	if not pos.is_finite() or not is_finite(y):return s
	if maxf(absf(pos.x),absf(pos.y))>_extent+EPS or not _bins.has(zone):return s
	for fid in _bins[zone].get(_key(pos,y),[]):
		var f=_floors[fid]
		if f.contains(pos) and absf(f.height(pos)-y)<=EPS:s.supports.append(fid)
	if absf(_ground(zone,pos)-y)<=EPS:s.supports.append(GROUND)
	return s

func _join(f:Surface,offset:Vector2):
	var pos=f.center+offset
	var s=_site(f.zone,pos,f.height(pos))
	if s.supports.size()<2:return
	# Edge midpoints can be used for staggered joins as well. Reject corner
	# contact, which cannot support a finite-width actor.
	for fid in s.supports.duplicate():
		if fid==GROUND:continue
		var other=_floors[fid]
		var delta=s.pos-other.center
		if other.half.x-absf(other.side.dot(delta))<_margin-EPS and other.half.y-absf(other.front.dot(delta))<_margin-EPS:
			s.supports.erase(fid)
	if s.supports.size()<2:return
	var exit=f.grade!=0 or absf(f.y-_ground(f.zone,f.center))>EPS
	_register(s,exit)
	# Guardrails project into the actor clearance circle just beyond a ramp.
	# A short straight approach lets the actor turn clear of both posts.
	if f.grade!=0 and GROUND in s.supports:
		var out=pos+offset.normalized()*(_margin+0.12)
		var approach=_site(f.zone,out,_ground(f.zone,out))
		if approach.supports:_register(approach,true)

func _register(s:Site,ground_exit:bool)->int:
	var key=[s.zone,s.pos,s.y]
	var id=_ids.get(key,_sites.size())
	if id==_sites.size():
		_ids[key]=id
		_sites.append(s)
		for fid in s.supports:
			if fid!=GROUND:_floors[fid].links.append(id)
	if ground_exit and GROUND in s.supports:
		_ground_exits[s.zone][id]=true
	return id

func _height(fid:int,zone:String,p:Vector2)->float:
	if fid==GROUND:return _ground(zone,p)
	return _floors[fid].height(p)

func _clear(zone:String,a:Vector2,ay:float,b:Vector2,by:float)->bool:
	_sweeps+=1
	if _sweeps>MAX_SWEEPS:
		_limited=true
		return false
	return clearance.clear(zone,a,ay,b,by)

func _split(zone:String,a:Vector2,b:Vector2)->Array:
	if not _world.zones[zone].get("terrain",{}).get("features",[]):return [b]
	# Split on the same X, Z and NW–SE diagonal boundaries as terrain.gd.
	var cuts=[]
	for axis in [Vector2.RIGHT,Vector2.DOWN,Vector2(1,-1)]:
		var begin=a.dot(axis)/_pitch
		var finish=b.dot(axis)/_pitch
		for k in range(floori(minf(begin,finish))+1,ceili(maxf(begin,finish))):
			cuts.append((k-begin)/(finish-begin))
	cuts.sort()
	var last=a
	var pieces=[]
	for t in cuts:
		var point=a.lerp(b,t)
		if last.distance_to(point)<0.0001 or point.distance_to(b)<0.0001:continue
		pieces.append(point)
		last=point
	pieces.append(b)
	return pieces

func _sweep(fid:int,zone:String,a:Vector2,b:Vector2)->bool:
	var ay=_height(fid,zone,a)
	var by=_height(fid,zone,b)
	var region=_world.zones[zone]
	if fid!=GROUND or not region.get("terrain",{}).get("features",[]):
		return _clear(zone,a,ay,b,by)
	var last=a
	var min_y=cos(deg_to_rad(region.terrain.get("slope",40.0)))
	for point in _split(zone,a,b):
		if _limited or Terrain.normal(region,(last+point)*0.5,_extent).y<min_y-EPS:return false
		var y=_ground(zone,point)
		if not _clear(zone,last,ay,point,y):return false
		last=point
		ay=y
	return true

static func _cheapest(front:Array,scores:Dictionary):
	var best=0
	for i in range(1,front.size()):
		if scores[front[i]]<scores[front[best]]:best=i
	return front.pop_at(best)

func _walk(fid:int,a:Site,b:Site)->Array:
	var zone=a.zone
	if _sweep(fid,zone,a.pos,b.pos):return [b.pos]
	if _limited or not _clear(zone,b.pos,b.y,b.pos,b.y):return []
	var costs={a.pos:0.0}
	var scores={a.pos:a.distance(b)}
	var front=[a.pos]
	var parent={}
	var closed={}
	while front and closed.size()<MAX_BENDS and not _limited:
		var here:Vector2=_cheapest(front,scores)
		closed[here]=true
		if here!=a.pos and _sweep(fid,zone,here,b.pos):
			var path=[b.pos]
			while here!=a.pos:
				path.push_front(here)
				here=parent[here]
			return path
		var y=_height(fid,zone,here)
		var corners=clearance.corners(zone,here,y,b.pos,b.y)
		for candidate:Vector2 in corners:
			if _limited:break
			if closed.has(candidate) or maxf(absf(candidate.x),absf(candidate.y))>_extent:continue
			if fid!=GROUND and not _floors[fid].contains(candidate):continue
			var d=costs[here]+here.distance_to(candidate)
			if d>=costs.get(candidate,INF) or not _sweep(fid,zone,here,candidate):continue
			if not costs.has(candidate):front.append(candidate)
			costs[candidate]=d
			scores[candidate]=d+candidate.distance_to(b.pos)
			parent[candidate]=here
	return []

func _solve(source:Site,goal:Site)->Array:
	if not source.supports or not goal.supports:return []
	if not _clear(source.zone,source.pos,source.y,source.pos,source.y):return []
	if not _clear(goal.zone,goal.pos,goal.y,goal.pos,goal.y):return []
	var start=_sites.size()
	var end=start+1
	_sites.append(source)
	_sites.append(goal)
	var front=[start]
	var costs={start:0.0}
	var score={start:0.0}
	var parent={}
	var closed={}
	var path=[]
	var navigator=_nav.get_ref()
	while front and not _limited:
		if closed.size()>=MAX_EXPANDED:
			_limited=true
			break
		var here:int=_cheapest(front,score)
		if here==end:
			while here!=start:
				var link=parent[here]
				for i in range(link.steps.size()-1,-1,-1):path.push_front(link.steps[i])
				here=link.from
			break
		var site=_sites[here]
		closed[here]=true
		for gate in site.gates:
			var id=site.gates[gate]
			if closed.has(id) or costs.get(id,INF)<=costs[here] or not navigator.open3(gate):continue
			var destination=_sites[id]
			if not _clear(destination.zone,destination.pos,destination.y,destination.pos,destination.y):continue
			var portal={"zone":site.zone,"pos":site.pos,"elevation":site.y,"portal":gate}
			if not costs.has(id):front.append(id)
			costs[id]=costs[here]
			score[id]=costs[id]
			parent[id]={"from":here,"steps":[portal]}
		for fid in site.supports:
			var links=_ground_exits[site.zone].keys() if fid==GROUND else _floors[fid].links
			var direct=site.zone==goal.zone and fid in goal.supports
			for i in range(-1 if direct else 0,links.size()):
				if _limited:break
				var next=end if i<0 else links[i]
				if closed.has(next):continue
				var dest=_sites[next]
				var estimate=costs[here]+site.distance(dest)
				if estimate>=costs.get(next,INF)-0.000001 or estimate>=costs.get(end,INF)-0.000001:continue
				_attempts+=1
				if _attempts>MAX_RELAX:
					_limited=true
					break
				var points=_walk(fid,site,dest)
				if not points:continue
				var prev=site.pos
				var y=site.y
				var d=costs[here]
				var steps=[]
				if fid==GROUND and _world.zones[site.zone].get("terrain",{}).get("features",[]):
					var split=[]
					for p in points:
						split.append_array(_split(site.zone,prev,p))
						prev=p
					points=split
					prev=site.pos
				for p in points:
					var h=_height(fid,site.zone,p)
					var step={"pos":p,"elevation":h,"zone":site.zone,"portal":""}
					if fid==GROUND:step.ground=true
					d+=sqrt(prev.distance_squared_to(p)+(h-y)*(h-y))
					steps.append(step)
					prev=p
					y=h
				if d>=costs.get(next,INF):continue
				if not costs.has(next):front.append(next)
				costs[next]=d
				score[next]=d+(0.0 if _portal_count else dest.distance(goal))
				parent[next]={"from":here,"steps":steps}
	_stats.expanded+=closed.size()
	_sites.resize(start)
	return path

func route(from_zone:String,start:Vector2,start_y:float,to_zone:String,target:Vector2,target_y:float)->Array:
	_stats.queries+=1
	var key=[from_zone,start,start_y,to_zone,target,target_y]
	if not _conditional and _cache.has(key):
		_stats.hits+=1
		return _cache[key].duplicate(true)
	_limited=false
	_attempts=0
	_sweeps=0
	var path=_solve(_site(from_zone,start,start_y),_site(to_zone,target,target_y))
	_stats.sweeps+=_sweeps
	if _limited:_stats.limited+=1
	if not path:_stats.blocked+=1
	if not _conditional and not _limited:
		if _cache.size()>=MAX_CACHE:_cache.erase(_cache.keys()[0])
		_cache[key]=path.duplicate(true)
	return path
