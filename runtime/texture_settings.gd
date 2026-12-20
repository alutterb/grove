@tool
extends RefCounted
## An absent textures key selects the original per-prop finish renderer.
## An empty dictionary opts in with the defaults below.
const DEFAULTS={"size":128,"layers":4,"budget_kib":2048,"radius":40.0,"uploads":2,"compression":"zstd","monitor":false}
const Tile=preload("res://runtime/texture_tile.gd")
const SIZES=Tile.SIZES
const RANGES={"layers":[1,16],"budget_kib":[16,65536],"radius":[1,8192],"uploads":[1,16]}

static func config(w:Dictionary)->Dictionary:
	var cfg=DEFAULTS.duplicate()
	cfg.merge(w.get("textures",{}),true)
	# JSON numbers load as floats. Normalize counts once at the boundary.
	for key in ["size","layers","budget_kib","uploads"]: cfg[key]=int(cfg[key])
	cfg.radius=float(cfg.radius)
	return cfg

static func minimum_kib(size:int)->int:
	# Two RGBA8 surfaces per layer, including every mip down to 1x1.
	return ceili(Tile.bytes(size)/1024.0)

static func validate(value:Variant,check_fit:=true)->String:
	if not value is Dictionary: return "Supply texture streaming settings as an object."
	for key in value:
		var field=value[key]
		if not key is String or not DEFAULTS.has(key): return "Unknown texture setting "+str(key)+"."
		if key=="monitor":
			if not field is bool: return "Show or hide texture stats with a Boolean."
		elif key=="compression":
			if not field is String or field not in ["zstd","raw"]: return "Choose zstd or raw texture storage."
		elif key=="size":
			if not (field is int or field is float) or not is_finite(field) or field<32 or field>256 or field!=floorf(field) or int(field) not in SIZES:
				return "Choose a texture resolution of 32, 64, 128 or 256 pixels."
		else:
			var limits=RANGES[key]
			if not (field is int or field is float) or not is_finite(field) or field<limits[0] or field>limits[1] or (key!="radius" and field!=floorf(field)):
				match key:
					"layers":return "Choose 1 to 16 whole layers per texture atlas."
					"budget_kib":return "Choose a whole texture budget from 16 to 65,536 KiB."
					"uploads":return "Upload 1 to 16 whole textures per frame."
					"radius":return "Stream textures within 1 to 8,192 meters."
	var size=int(value.get("size",DEFAULTS.size))
	var need=minimum_kib(size)
	if check_fit and value.get("budget_kib",DEFAULTS.budget_kib)<need:
		return "A %d-pixel layer needs %d KiB including mipmaps. Increase the texture budget or lower the texture resolution."%[size,need]
	return ""
