@tool
extends RefCounted
## Optional height assignments. A missing assignment follows the terrain.
const Settings=preload("res://runtime/settings.gd")
const Terrain=preload("res://runtime/terrain.gd")

static func vertical(spec:Dictionary)->bool:
	if spec.has("elevation") or spec.get("reaction",{}).has("elevation"):return true
	for stop in spec.get("patrol",[]):
		if stop.size()==3:return true
	for stop in spec.get("schedule",[]):
		if stop.has("elevation"):return true
	for goal in spec.get("mind",{}).get("goals",{}).values():
		if goal.has("elevation"):return true
	return false

static func ground(w:Dictionary,zone:String,point:Vector2)->float:
	return Terrain.height(w.zones.get(zone,{}),point,Settings.extent(w))

static func y(w:Dictionary,zone:String,point:Vector2,elevation=null)->float:
	if elevation!=null:return float(elevation)
	return ground(w,zone,point)
