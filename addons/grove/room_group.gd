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
