@tool
extends RefCounted
## Studio placement and review use the same oriented footprints.
const Nav=preload("res://runtime/navigation.gd")
const Clearance=preload("res://runtime/floor_clearance.gd")
const Altitude=preload("res://runtime/altitude.gd")
const Rooms=preload("res://addons/grove/room_group.gd")
const SPATIAL=["Add","pos","zone","yaw","elevation","kind","level","box_size","mesh","scale","building"]

static func _bounds(obj:Dictionary)->Clearance.Prism:
	var shape=Clearance.Prism.new()
	shape.center=Vector2(obj.pos[0],obj.pos[1])
	shape.right=Vector2.from_angle(-deg_to_rad(obj.get("yaw",0)))
	shape.front=shape.right.orthogonal()
	var span=Nav.kit_size(obj)
	var height=Clearance.HEIGHTS.get(obj.kind,1.0)
	if obj.has("level"):
		span=Vector2(obj.level.width,obj.level.depth)
		height=obj.level.rise
	elif obj.has("building"):
		var cfg=Nav.Architecture.DEFAULTS.merged(obj.building,true)
		span=Vector2(cfg.width,cfg.depth)+Vector2.ONE*Nav.Architecture.THICK
		height=cfg.height
	elif obj.has("mesh"):
		var dims=Clearance.Forge.size_of(obj.mesh)
		span=Vector2(dims.x,dims.z)
		height=dims.y
	elif obj.has("box_size"):
		height=obj.box_size[1]
	elif span==Vector2.ZERO:
		span=Vector2.ONE
	var scale=obj.get("scale",1)
	shape.half=span*0.5*scale
	shape.low=obj.get("elevation",0.0)
	shape.high=shape.low+height*scale
	return shape

# A shared edge is fine. Test both rectangles' axes to allow rotated corners.
static func _overlap(a:Clearance.Prism,b:Clearance.Prism)->bool:
	var delta=b.center-a.center
	for axis in [a.right,a.front,b.right,b.front]:
		var reach_a=absf(a.right.dot(axis))*a.half.x+absf(a.front.dot(axis))*a.half.y
		var reach_b=absf(b.right.dot(axis))*b.half.x+absf(b.front.dot(axis))*b.half.y
		if absf(delta.dot(axis))>=reach_a+reach_b-0.0001:
			return false
	return true

static func free_spot(world:Dictionary,zone:String,origin:Vector2,extent:float)->Vector2:
	var occupied=[]
	for table in ["props","actors","enemies"]:
		for obj in world[table].values():
			if obj.get("zone")!=zone or not preload("res://runtime/playable.gd").numbers(obj.get("pos"),2):continue
			occupied.append(_bounds(preload("res://runtime/playable.gd").prop(world,"",obj) if table=="props" else {"kind":"box","pos":obj.pos}))
	var cube=_bounds({"kind":"box","pos":[0,0]})
	cube.half+=Vector2.ONE*0.25
	var edge=Vector2.ONE*(extent-1)
	origin=origin.clamp(-edge,edge)
	# Search far enough to leave even a 64 m room, starting at the camera pivot.
	for i in 4096:
		var point=(origin+Vector2.from_angle(i*2.4)*sqrt(float(i))*0.84).snapped(Vector2(.1,.1))
		if maxf(absf(point.x),absf(point.y))>extent-1:continue
		cube.center=point
		if not occupied.any(func(box):return _overlap(box,cube)):
			return point
	return Vector2.INF

static func warnings(world:Dictionary,diff:Array)->Array:
	var changed={}
	for change in diff:
		if change.record.begins_with("props.") and change.field in SPATIAL:
			changed[change.record.get_slice(".",1)]=true
	if changed.is_empty():return []
	world=preload("res://runtime/playable.gd").world(world)
	var rooms={}
	for id in world.props:
		if Rooms.is_room(world.props[id]):rooms[id]=_bounds(world.props[id])
	if rooms.is_empty():return []
	var alerts=[]
	for id in changed:
		if not world.props.has(id): continue
		var obj=world.props[id]
		if not world.zones.has(obj.zone): continue
		var box=_bounds(obj)
		if not obj.has("elevation"):
			box.low=Altitude.ground(world,obj.zone,box.center)
			box.high+=box.low
		var owner=obj.get("room_id","")
		for key in rooms:
			if key==id or key==owner:continue
			if rooms.has(id) and changed.has(key) and str(key)<id:continue
			var room=world.props[key]
			var bounds=rooms[key]
			if room.zone!=obj.zone or box.low>=bounds.high or box.high<=bounds.low:
				continue
			if not _overlap(box,bounds):
				continue
			# One warning for a moved room also covers its contents.
			if changed.has(owner) and rooms.has(owner) and _overlap(rooms[owner],bounds):
				continue
			alerts.append("%s overlaps room %s."%[obj.name,room.name])
	return alerts

static func usable(world:Dictionary,zone:String,p:Array) -> bool:
	for table in ["props","actors","enemies"]:
		for rec in world[table].values():
			if rec.get("zone")==zone and preload("res://runtime/playable.gd").numbers(rec.get("pos"),2) and Vector2(rec.pos[0]-p[0],rec.pos[1]-p[1]).length()<1.9: return false
	return true

static func passage(draft:Dictionary,a:String,b:String,reverse:bool) -> Dictionary:
	for r in draft.props.values():
		if r.get("zone")==a and r.get("kind")=="portal" and r.get("to")==b: return {}
	var id = a+"_to_"+b
	if id.length()>48: id = id.left(38)+"_"+id.sha256_text().left(9)
	if draft.props.has(id): return {"error":"Choose a different ID for props."+id}
	var point = []
	var arrival = []
	for x in [0,4,-4,8,-8,12,-12,16,-16]:
		var p = [x,10 if reverse else -6]
		if point.is_empty() and usable(draft,a,p): point=p
		var dest = [x,-3 if reverse else 6]
		if arrival.is_empty() and usable(draft,b,dest): arrival=dest
	if point.is_empty() or arrival.is_empty(): return {"error":"Place a portal manually between %s and %s."%[a,b]}
	return {"op":"put","table":"props","id":id,"value":{
		"name":"To "+str(draft.zones[b].get("name",b)),"kind":"portal","zone":a,"pos":point,"to":b,"arrival":arrival}}
