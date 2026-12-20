@tool
extends RefCounted
## Only renderer-visible geometry varies. Physics, selection, surface rules and
## the interaction target belong to one prop at every viewing distance.
const Forge = preload("res://runtime/forge.gd")
const DEFAULT = {"near":10.0,"far":30.0}
const MIN_SIDES = 12
const CACHE_LIMIT = 128
static var _cache:Dictionary = {}

static func validate(p:Dictionary)->String:
	if not p.has("lod"): return ""
	var bands_spec = p.lod
	if not bands_spec is Dictionary or bands_spec.size()!=2 or not bands_spec.has_all(["near","far"]):
		return "Set near and far distances for mesh detail."
	for key in ["near","far"]:
		var d = bands_spec[key]
		if not (d is int or d is float) or not is_finite(d) or d<1 or d>2048:
			return "Use finite detail distances from 1 to 2048 meters."
	# Decimal hundredths such as 1.12 and 1.13 round independently.
	if bands_spec.far-bands_spec.near < 0.01-1e-12:
		return "Separate the two distances by at least 0.01 meters, nearest first."
	if not p.get("mesh") is Dictionary or p.mesh.get("profile") in ["glb","scene"] or Forge.validate(p.mesh)!="":
		return "Use a valid procedural mesh for distance detail. Disable LOD before switching to an imported model or Godot scene."
	if p.mesh.profile=="atelier":return ""
	if p.mesh.sides<MIN_SIDES:
		return "Give this mesh at least %d sides or disable LOD."%MIN_SIDES
	return ""

# Use the original rings and dimension normalization. Sparse sampling of fine
# flutes would alias a different pattern, so remove unresolved corrugation.
static func _variant(mesh:Dictionary,divisor:int)->Dictionary:
	var spec=mesh.duplicate()
	spec.sides=maxi(4,ceili(float(mesh.sides)/divisor))
	if spec.flutes*3>spec.sides: spec.flutes=0
	return spec

static func budget(p:Dictionary)->Array:
	if not p.has("lod") or validate(p)!="": return []
	if p.mesh.profile=="atelier":return [Forge.Atelier.count(p.mesh),Forge.Atelier.count(p.mesh,1),Forge.Atelier.count(p.mesh,0)]
	return [Forge.triangles(p.mesh),Forge.triangles(_variant(p.mesh,2)),Forge.triangles(_variant(p.mesh,4))]

static func _geometry(p:Dictionary,divisor:int)->ArrayMesh:
	if p.mesh.profile=="atelier":
		return Forge.Atelier.mesh(p.mesh,1 if divisor==2 else 0,Color.from_string(p.get("color",""),Color.WHITE))
	var variant=p.duplicate()
	variant.mesh=_variant(p.mesh,divisor)
	# Share identical geometry between mounted props. Weak references let a
	# streamed cell release GPU assets immediately when its last user leaves.
	var key=JSON.stringify([variant.mesh,variant.get("color","")],"",true,true)
	if _cache.has(key):
		var previous=_cache[key].get_ref()
		if previous!=null: return previous
	var geometry=Forge.solid_mesh(variant)
	if _cache.size()>=CACHE_LIMIT: _cache.erase(_cache.keys().front())
	_cache[key]=weakref(geometry)
	return geometry

# Both Godot distance endpoints are inclusive. Start the next band one
# representable float later to avoid drawing both meshes at the boundary.
static func _next_distance(distance:float)->float:
	var bits=PackedByteArray()
	bits.resize(4)
	bits.encode_float(0,distance)
	bits.encode_u32(0,bits.decode_u32(0)+1)
	return bits.decode_float(0)

static func bands(layers:Array,near:float,far:float)->void:
	# Native per-camera range culling. With matching centers and zero margins
	# the three ranges abut without drawing an extra blended copy.
	var starts=[0.0,_next_distance(near),_next_distance(far)]
	for i in 3:
		var layer:MeshInstance3D=layers[i]
		layer.visibility_range_fade_mode=GeometryInstance3D.VISIBILITY_RANGE_FADE_DISABLED
		layer.visibility_range_begin_margin=0
		layer.visibility_range_end_margin=0
		layer.visibility_range_begin=starts[i]
		layer.visibility_range_end=[near,far,0.0][i]

static func apply(model:Node3D,p:Dictionary)->void:
	if not p.has("lod") or validate(p)!="" or model.has_meta("grove_lod"): return
	var high=model.get_node_or_null("Solid") as MeshInstance3D
	if not high: return
	var layers=[high]
	for divisor in [2,4]:
		var instance=MeshInstance3D.new()
		instance.name="SolidMid" if divisor==2 else "SolidFar"
		instance.mesh=_geometry(p,divisor)
		instance.transform=high.transform
		# Range tests use the AABB center. Preserve it even if the generated
		# vertices differ by floating-point rounding at a profile extremum.
		instance.custom_aabb=high.mesh.get_aabb()
		var mat=high.get_surface_override_material(0)
		if mat: instance.set_surface_override_material(0,mat)
		model.add_child(instance)
		layers.append(instance)
	bands(layers,p.lod.near,p.lod.far)
	model.set_meta("grove_lod",budget(p))
