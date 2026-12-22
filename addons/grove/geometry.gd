@tool
extends RefCounted
## Full-detail authored geometry, charged once per instance in its starting
## zone. Includes roofs, fitted clothing and carried items. Excludes alternate
## LODs, shadow decals, environment, effects, physics and occluder resources.
## Use validated, expanded records. Partition routing stubs change mesh profiles.
const Art=preload("res://runtime/art.gd")
const Playable=preload("res://runtime/playable.gd")
const Levels=preload("res://runtime/levels.gd")
const Architecture=preload("res://runtime/architecture.gd")
const Forge=preload("res://runtime/forge.gd")
const Rig=preload("res://runtime/rig.gd")
const BUILDING_CACHE_LIMIT=128
static var _buildings:Dictionary={}
static var _kits:Dictionary={}

# Reuse the runtime's bays, apertures, trims and roof rules. Count emitted
# blocks and gable triangles in place of allocating the mesh and physics.
class ShellCount extends Architecture.Shell:
	var count:=0

	func _block(_center:Vector3,_size:Vector3,_color:Color,_group:String="Trim",_axes:Basis=Basis.IDENTITY):
		count+=12

	func _quad(a:Vector3,_b:Vector3,_d:Vector3,e:Vector3,_tint:Color,_group:String):
		count+=1 if a==e else 2

	func _collider(_center:Vector3,_size:Vector3,_axes:Basis):
		pass

static func _building(spec:Dictionary)->int:
	var config=Architecture.DEFAULTS.duplicate()
	config.merge(spec,true)
	config.occlusion=false
	for color in Architecture.TINTS: config.erase(color)
	var key=JSON.stringify(config,"",true,true)
	if _buildings.has(key): return _buildings[key]
	var shell=ShellCount.new()
	shell.assemble(Architecture._runs(config),config,"",false).free()
	return _remember(key,shell.count)

static func _remember(key:String,cost:int)->int:
	if _buildings.size()>=BUILDING_CACHE_LIMIT: _buildings.erase(_buildings.keys().front())
	_buildings[key]=cost
	return cost

static func _level(p:Dictionary)->int:
	# Many floors reuse the same geometry. Elevation, yaw and color leave
	# that cost unchanged. Share the bounded cache with single-story shells.
	var key="level:"+JSON.stringify(p.level,"",true,true)
	if _buildings.has(key): return _buildings[key]
	return _remember(key,Levels.triangles(p))

# Only a finite set of kit topologies exists. Measure each one once, with
# plain materials in place of runtime textures. Retain only integer counts.
class KitCount extends Art:
	func _paint(_style:String)->StandardMaterial3D:
		return super._paint("")

	func _contact(_parent:Node3D,_width:float,_depth:float)->void:
		pass

static func triangles(table:String,record:Dictionary,w:Dictionary)->int:
	if table=="enemies":
		record=record.duplicate(true)
		Playable.enemy_art(w,record)
		table=Playable.enemy_body(record)
	var key=table
	var item={}
	match table:
		"props":
			if record.get("kind")=="level": return _level(record)
			if record.get("kind")=="building": return _building(record.building)
			if record.has("mesh"): return Forge.triangles(record.mesh)
			var kind:String=record.get("kind","box")
			key+="."+kind
			if kind=="pickup":
				item=w.get("items",{}).get(record.get("item",""),{})
				key+="."+item.get("kind","key")
		"actors":
			if record.has("rig"): return Rig.triangles(record)
			key+="."+str(hash(str(record.get("name","Resident")))%4)
		"enemies": pass
		_: return 0
	if _kits.has(key): return _kits[key]
	var kit=KitCount.new()
	var model:Node3D
	match table:
		"props": model=kit.prop({"kind":record.get("kind","box")},item)
		"actors": model=kit.actor(record)
		"enemies": model=kit.drone(record)
	var cost=0
	for part in model.find_children("*","MeshInstance3D",true,false):
		var mesh:ArrayMesh=part.mesh
		for i in mesh.get_surface_count():
			var count=mesh.surface_get_array_index_len(i)
			if count<=0: count=mesh.surface_get_array_len(i)
			cost+=floori(count/3.0)
	model.free()
	_kits[key]=cost
	return cost

static func report(w:Dictionary,include_objects:=true)->Dictionary:
	var result={"total":0,"zones":{},"objects":{},"largest":""}
	for id in w.get("zones",{}): result.zones[id]=0
	var peak=-1
	for table in ["props","actors","enemies"]:
		for id in w.get(table,{}):
			var record:Dictionary=w[table][id]
			var cost=triangles(table,record,w)
			result.total+=cost
			result.zones[record.zone]=result.zones.get(record.zone,0)+cost
			if include_objects or cost>=peak:
				var path=table+"."+id
				if include_objects: result.objects[path]=cost
				if cost>peak or (cost==peak and path<result.largest):
					result.largest=path
					peak=cost
	return result

static func summary(w:Dictionary)->Dictionary:
	return report(w,false)
