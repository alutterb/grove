@tool
extends RefCounted
## Studio placement and review use the same oriented footprints.
const Nav=preload("res://runtime/navigation.gd")
const Forge=preload("res://runtime/forge.gd")
const Altitude=preload("res://runtime/altitude.gd")
const Rooms=preload("res://addons/grove/room_group.gd")
const SPATIAL=["Add","pos","zone","yaw","elevation","kind","level","box_size","mesh","scale","building"]

class Footprint:
	var center:Vector2
	var axis:Vector2
	var normal:Vector2
	var half:Vector2
	var height:float

	func _init(obj:Dictionary):
		center=Vector2(obj.pos[0],obj.pos[1])
		axis=Vector2.from_angle(-deg_to_rad(obj.get("yaw",0)))
		normal=axis.orthogonal()
		var span=Nav.kit_size(obj)
		height=1.0
		if obj.has("level"):
			span=Vector2(obj.level.width,obj.level.depth)
			height=obj.level.rise
		elif obj.has("building"):
			var cfg=Nav.Architecture.DEFAULTS.merged(obj.building,true)
			span=Vector2(cfg.width,cfg.depth)+Vector2.ONE*Nav.Architecture.THICK
			height=cfg.height
		elif obj.has("mesh"):
			var dims=Forge.size_of(obj.mesh)
			span=Vector2(dims.x,dims.z)
			height=dims.y
		elif obj.has("box_size"):height=obj.box_size[1]
		elif obj.kind=="bridge":span=Vector2(3.01,6)
		elif obj.kind=="portal":span=Vector2(3.23,0.98)
		elif span==Vector2.ZERO:span=Vector2.ONE
		half=span*0.5*obj.get("scale",1)
		height*=obj.get("scale",1)

	func radius_on(direction:Vector2)->float:
		return absf(axis.dot(direction))*half.x+absf(normal.dot(direction))*half.y

	func overlaps(other:Footprint,margin:=0.0)->bool:
		var delta=other.center-center
		if absf(delta.x)>half.x+half.y+other.half.x+other.half.y+margin:return false
		# A shared edge is fine. Test both rectangles' axes to allow rotated corners.
		for direction in [axis,normal,other.axis,other.normal]:
			if absf(delta.dot(direction))>=radius_on(direction)+other.radius_on(direction)+margin-0.0001:return false
		return true

static func free_spot(world:Dictionary,zone:String,origin:Vector2,extent:float)->Vector2:
	var occupied=[]
	for table in ["props","actors","enemies"]:
		for obj in world[table].values():
			if obj.zone!=zone:continue
			occupied.append(Footprint.new(obj if table=="props" else {"kind":"box","pos":obj.pos}))
	var cube=Footprint.new({"kind":"box","pos":[0,0]})
	var edge=Vector2.ONE*(extent-1)
	origin=origin.clamp(-edge,edge)
	# Search far enough to leave even a 64 m room, starting at the camera pivot.
	for i in 4096:
		var point=(origin+Vector2.from_angle(i*2.4)*sqrt(float(i))*0.84).snapped(Vector2(.1,.1))
		if maxf(absf(point.x),absf(point.y))>extent-1:continue
		cube.center=point
		if not occupied.any(func(box):return box.overlaps(cube,0.25)):return point
	return Vector2.INF

static func warnings(world:Dictionary,diff:Array)->Array:
	var changed={}
	for change in diff:
		if change.record.begins_with("props.") and change.field in SPATIAL:
			changed[change.record.get_slice(".",1)]=true
	if changed.is_empty():return []
	var rooms={}
	for id in world.props:
		if Rooms.is_room(world.props[id]):rooms[id]=Footprint.new(world.props[id])
	if rooms.is_empty():return []
	var alerts=[]
	for id in changed:
		var obj=world.props.get(id)
		if not obj:continue
		var box=Footprint.new(obj)
		var y=Altitude.y(world,obj.zone,box.center,obj.get("elevation"))
		for key in rooms:
			if key==id or key==obj.get("room_id"):continue
			if rooms.has(id) and changed.has(key) and str(key)<id:continue
			var room=world.props[key]
			if room.zone!=obj.zone or y>=room.elevation+room.level.rise or y+box.height<=room.elevation:continue
			if box.overlaps(rooms[key]):
				var owner=obj.get("room_id","")
				if changed.has(owner) and rooms.has(owner) and rooms[owner].overlaps(rooms[key]):continue
				alerts.append("%s overlaps room %s."%[obj.name,room.name])
	return alerts
