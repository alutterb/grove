@tool
extends RefCounted

# Keep ordinary world-space prop records so existing selection, streaming,
# physics and dialogue references work equally for loose and grouped objects.
const Levels=preload("res://runtime/levels.gd")

static func is_room(obj:Variant)->bool:
	return Levels.is_room(obj)

static func members(world:Dictionary,id:String)->Array:
	var result=[]
	for key in world.get("props",{}):
		var item=world.props[key]
		if item is Dictionary and item.get("room_id")==id: result.append(key)
	return result

static func _finite(n:Variant)->bool:
	return (n is float or n is int) and is_finite(n)

static func _placeable(obj:Dictionary)->bool:
	var pos=obj.get("pos")
	return pos is Array and pos.size()==2 and _finite(pos[0]) and _finite(pos[1]) and _finite(obj.get("yaw",0)) and _finite(obj.get("elevation",0))

static func children(world:Dictionary,id:String,patch:Dictionary)->Array:
	var before=world.get("props",{}).get(id)
	if not is_room(before) or not ["pos","yaw","elevation","level","zone"].any(func(key):return patch.has(key)): return []
	var after=before.merged(patch,true)
	if not is_room(after) or not _placeable(before) or not _placeable(after): return []
	for obj in [before,after]:
		for dim in ["width","depth"]:
			if not _finite(obj.level.get(dim)) or obj.level[dim]<=0:return []
	var turn=after.get("yaw",0)-before.get("yaw",0)
	var lift=after.get("elevation",0)-before.get("elevation",0)
	var resize=after.level.width!=before.level.width or after.level.depth!=before.level.depth
	var move=before.pos!=after.pos
	var rezone=before.get("zone")!=after.get("zone")
	if not move and not resize and turn==0 and lift==0 and not rezone:return []
	var ops=[]
	for key in members(world,id):
		var child=world.props[key]
		if key==id or not _placeable(child): continue
		var edit={}
		if move or resize or turn!=0:
			var x=child.pos[0]-before.pos[0]
			var z=child.pos[1]-before.pos[1]
			if resize or turn!=0:
				# Apply the inverse old rotation, resize the spacing between
				# centers (not the furniture), then apply the new rotation.
				var old=deg_to_rad(before.get("yaw",0))
				var next=deg_to_rad(after.get("yaw",0))
				var u=(x*cos(old)-z*sin(old))*after.level.width/before.level.width
				var v=(x*sin(old)+z*cos(old))*after.level.depth/before.level.depth
				x=u*cos(next)+v*sin(next)
				z=v*cos(next)-u*sin(next)
			edit.pos=[after.pos[0]+x,after.pos[1]+z]
		if turn!=0:
			var angle=child.get("yaw",0)+turn
			edit.yaw=fmod(angle,360.0) if absf(angle)>3600 else angle
		if lift!=0: edit.elevation=child.get("elevation",0)+lift
		if rezone: edit.zone=after.get("zone")
		ops.append({"op":"patch","table":"props","id":key,"value":edit})
	return ops
