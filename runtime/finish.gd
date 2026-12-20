@tool
extends RefCounted
## Deterministic, tileable material synthesis from a small, validated recipe.
## The world stores parameters. It never embeds texture pixels or file paths.
const SURFACE = preload("res://runtime/finish.gdshader")
const PALETTE = {
	"copper":Color("c77a45"), "brass":Color("dbad5d"),
	"marble":Color("e1e4db"), "slate":Color("4f6273"),
	"ceramic":Color("318e89"), "oak":Color("c48952"),
	"linen":Color("dbc79d"), "basalt":Color("454552")
}
const RANGES = {
	"seed":[0,65535], "tiles":[0.1,16], "rotation":[-360,360],
	"relief":[0,2], "roughness":[0,1], "metallic":[0,1]
}
const MAPS = ["albedo","normal","roughness","metallic","ao"]
const CACHE_PIXELS = 8 * 256 * 256
static var _cache: Dictionary = {}
static var _pixels := 0

static func validate(value:Variant) -> String:
	if not value is Dictionary or not value.get("pattern") is String or not PALETTE.has(value.pattern):
		return "Choose copper, brass, marble, slate, ceramic, oak, linen or basalt."
	for key in value:
		var v = value[key]
		match key:
			"pattern": pass
			"when":
				if not v is Dictionary or v.size()!=3 or not v.get("value") is bool or not v.get("flag") is String:
					return "A conditional finish requires a flag, Boolean value and alternate finish."
				if not RegEx.create_from_string("^[a-z][a-z0-9_]{0,47}\\z").search(v.flag):
					return "Use a valid flag ID for the conditional finish."
				if not v.get("finish") is Dictionary or v.finish.has("when"):
					return "Choose one alternate finish without nested conditions."
				var problem := validate(v.finish)
				if problem: return "Alternate finish. "+problem
			"tint":
				if not v is String or v.length()!=7 or not v.begins_with("#") or not Color.html_is_valid(v):
					return "Use a six-digit hex finish tint such as #ffc899."
			"mapping":
				if not v is String or not v in ["uv","triplanar"]:
					return "Use uv or triplanar mapping."
			"resolution":
				if not (v is int or v is float) or not (v == 64 or v == 128 or v == 256):
					return "Choose a resolution of 64, 128 or 256 pixels."
			_:
				if not RANGES.has(key): return "Unknown finish field %s." % str(key)
				var limits = RANGES[key]
				if not (v is int or v is float) or not is_finite(v) or v < limits[0] or v > limits[1] or (key=="seed" and floorf(v)!=v):
					return "Use a %s between %s and %s%s." % [key,limits[0],limits[1]," (whole number)" if key=="seed" else ""]
	return ""

# CPU-only synthesis. Each call owns its noise source, scratch buffer and
# images. The streaming worker never touches the legacy texture cache.
static func images(spec: Dictionary, size: int) -> Dictionary:
	if size not in [32,64,128,256,512] or validate(spec): return {}
	var span := size-1
	var pattern:String = spec.pattern
	var body := Color.from_string(spec.get("tint",""),PALETTE[pattern])
	var noise := FastNoiseLite.new()
	noise.seed = int(spec.get("seed",41))
	noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	noise.fractal_type = FastNoiseLite.FRACTAL_FBM
	noise.fractal_octaves = 3
	noise.frequency = 1.0
	var tint := Image.create(size,size,false,Image.FORMAT_RGB8)
	var normal := Image.create(size,size,false,Image.FORMAT_RGB8)
	var rough := Image.create(size,size,false,Image.FORMAT_L8)
	var metal := Image.create(size,size,false,Image.FORMAT_L8)
	var ao := Image.create(size,size,false,Image.FORMAT_L8)
	var height := PackedFloat32Array()
	height.resize(span*span)
	for y in span:
		var v := TAU*y/span
		var r := 1.45+0.7*cos(v)
		var z := 0.7*sin(v)
		for x in span:
			var u := TAU*x/span
			# A torus samples continuous 3D noise along two periodic dimensions.
			var p := Vector3(r*cos(u), r*sin(u), z)
			var mass := noise.get_noise_3dv(p)
			var detail := noise.get_noise_3dv(4.2*p + Vector3(9,17,1))
			var grit := noise.get_noise_3dv(14.5*p + Vector3(7,2,11))
			var col := body
			var h := 0.5
			var gloss := 0.6
			var m := 0.0
			match pattern:
				"copper":
					var corrosion := mass + 0.34*detail + 0.19*grit
					var oxide := smoothstep(-0.09,0.04,corrosion)
					var patina := Color("214b4b").lerp(Color("61e5c5"),smoothstep(-0.05,0.53,corrosion))
					col *= 1.08+0.21*detail+0.12*grit
					col = col.lerp(patina,oxide)
					m = 0.91-0.86*oxide
					gloss = 0.3+0.52*oxide+grit*0.19
					h += oxide*(0.14+detail*0.08)-0.38*smoothstep(0.45,0.69,grit)
				"brass":
					var brush := sin(v*35.0+mass*0.94+sin(u)*0.7)
					var scratch := smoothstep(0.5,0.95,sin(v*48.0+0.4*detail)) * smoothstep(0.05,0.36,mass)
					col *= 0.99+0.06*brush+0.16*mass+0.06*grit-0.35*scratch
					m = 0.9-0.31*scratch+0.05*grit
					gloss = 0.31+0.14*brush+0.09*detail
					h += 0.027*brush-0.17*scratch
				"marble":
					var f := u + v + 2.85*mass + detail*0.36 + 0.85*sin(v*2+u)
					var vein := 1.0-smoothstep(0.01,0.21,abs(sin(f)))
					var halo := 1.0-smoothstep(0.01,0.87,abs(sin(f)))
					var thread := 1.0-smoothstep(0.002,0.078,abs(sin(2.0*f+0.78*mass)))
					col *= 1.02+0.19*mass+0.065*detail-0.13*halo
					var mineral := Color("f3deb0") if body.get_luminance()<0.47 else Color("4d5163")
					col = col.lerp(mineral,0.55*vein+0.31*thread)
					h += 0.037*mass-0.045*vein
					gloss = 0.21+0.15*halo+0.065*grit
				"ceramic":
					var border := minf(absf(sin(2.0*u)),absf(sin(2.0*v)))
					var tile := smoothstep(0.075,0.22,border)
					var edge := 1.0 - smoothstep(0.22,0.52,border)
					var kiln := noise.get_noise_2d(floorf(4.0*x/span),floorf(4.0*y/span))
					col *= 1.17+0.48*kiln+0.18*mass+0.07*detail-0.26*edge
					col = Color("c6bda6").lerp(col,tile)
					gloss = 0.82-0.62*tile+0.08*grit
					h = 0.5*tile+0.09*(1.0-edge)+0.048*detail
				"oak":
					var warp := 0.07*sin(u+sin(4*v))+0.045*sin(u*3-v)+0.026*mass
					var rings := v+warp
					var fiber := sin(rings*23+1.9*sin(rings*6)+0.18*detail)
					var stain := smoothstep(0.55,0.99,fiber)
					var knot := exp(-10.0*(2.0-cos(u)-cos(2*v+1.1)))
					var ripple := knot*sin(21.0*knot)
					col *= 0.98+0.16*sin(7*rings)-0.27*stain+0.14*mass+0.07*grit -0.47*knot+0.29*ripple
					gloss = 0.6+0.12*stain+0.18*detail
					h -= 0.07*stain+0.18*knot-0.07*ripple
				"slate":
					var split := v*2+u+1.42*mass+0.19*detail
					var fracture := 1.0-smoothstep(0.01,0.16,absf(sin(split)))
					var shelf := floorf(sin(split)*3.9+detail*0.55)/4
					col *= 1.03+0.19*shelf+0.41*detail+0.17*grit-0.64*fracture
					h += 0.17*shelf-0.3*fracture+0.07*detail
					gloss = 0.7+0.16*detail-0.16*shelf
				"linen":
					var strand_u := pow(absf(cos(u*13+0.21*mass)),1.6)
					var strand_v := pow(absf(cos(v*13+0.18*detail)),1.6)
					var over := 0.5+0.5*cos(13*u)*cos(13*v)
					var thread := lerpf(strand_u,strand_v,over)
					col *= 0.69+0.32*thread+0.125*grit+0.18*mass+0.09*strand_u
					h = 0.26*thread+0.034*grit
					gloss = 0.83+0.08*thread
				"basalt":
					var pit := smoothstep(0.14,0.43,detail+0.41*grit)
					var mica := smoothstep(0.38,0.6,-grit)
					col *= 1.08+0.44*mass+0.16*grit-0.62*pit
					col = col.lerp(Color("c2b89b"),mica*0.61)
					h -= 0.37*pit+0.17*mass-0.06*mica
					gloss = 0.73+0.16*pit-0.32*mica
					m = 0.24*mica
			height[y*span+x] = h
			tint.set_pixel(x,y,col)
			rough.set_pixel(x,y,Color(clampf(spec.get("roughness",gloss),0,1),0,0))
			metal.set_pixel(x,y,Color(clampf(spec.get("metallic",m),0,1),0,0))
	# Central differences wrap across the tile. The AO signal compares the
	# local surface with two rings of neighbours, picking out crevices.
	var slope := span * 0.012
	var ring := maxi(2,roundi(span/32.0))
	for y in span:
		var row := y*span
		var above := posmod(y-1,span)*span
		var below := (y+1)%span*span
		var far_up := posmod(y-ring,span)*span
		var far_down := (y+ring)%span*span
		for x in span:
			var i := row+x
			var l := height[row+posmod(x-1,span)]
			var r := height[row+(x+1)%span]
			var t := height[above+x]
			var b := height[below+x]
			var n := Vector3((l-r)*slope,(b-t)*slope,1).normalized()
			normal.set_pixel(x,y,Color(n.x*0.5+0.5,n.y*0.5+0.5,n.z*0.5+0.5))
			var far := height[far_up+x]+height[far_down+x]+height[row+posmod(x-ring,span)]+height[row+(x+ring)%span]
			var cavity := maxf(0,0.25*(l+r+t+b)-height[i])+0.53*maxf(0,0.25*far-height[i])
			ao.set_pixel(x,y,Color(clampf(1.0-1.65*cavity,0.34,1.0),0,0))
	var channels := {"albedo":tint,"normal":normal,"roughness":rough,"metallic":metal,"ao":ao}
	for key in MAPS:
		var im:Image = channels[key]
		im.blit_rect(im,Rect2i(0,0,1,span),Vector2i(span,0))
		im.blit_rect(im,Rect2i(0,0,size,1),Vector2i(0,span))
	return channels

static func _make(spec: Dictionary) -> Dictionary:
	var source := images(spec,int(spec.get("resolution",128)))
	var textures := {}
	for key in MAPS:
		var im:Image = source[key]
		im.generate_mipmaps()
		textures[key] = ImageTexture.create_from_image(im)
	textures.make_read_only()
	return textures

static func maps(spec:Dictionary) -> Dictionary:
	if validate(spec): return {}
	var n := int(spec.get("resolution",128))
	var key := JSON.stringify([spec.pattern,int(spec.get("seed",41)),spec.get("tint",""),spec.get("roughness"),spec.get("metallic"),n])
	if _cache.has(key):
		var cached = _cache[key]
		_cache.erase(key)
		_cache[key]=cached
		return cached
	while _pixels+n*n>CACHE_PIXELS:
		var stale = _cache.keys()[0]
		var dim = _cache[stale].albedo.get_width()
		_pixels-=dim*dim
		_cache.erase(stale)
	var result := _make(spec)
	_cache[key] = result
	_pixels+=n*n
	return result

# Effects commit new flag dictionaries. Each game owns its own last snapshot.
# On mount, apply() handles a newly resident prop even if flags did not change.
static func sync(game) -> void:
	var flags:Dictionary=game.state.data.flags
	if game.has_meta("grove_finish_flags") and is_same(game.get_meta("grove_finish_flags"),flags): return
	game.set_meta("grove_finish_flags",flags)
	for id in game.props:
		var source:Dictionary=game.state.world.props[id]
		if source.has("finish") and source.finish.has("when"):
			apply(game.props[id],source.finish,flags)

static func resolve(spec:Dictionary, flags:Dictionary) -> Dictionary:
	if spec.has("when") and flags.get(spec.when.flag,false)==spec.when.value: return spec.when.finish
	return spec

static func apply(model:Node3D, spec:Dictionary, flags:Dictionary={}) -> void:
	if validate(spec): return
	spec=resolve(spec,flags)
	if model.has_meta("grove_finish_spec") and model.get_meta("grove_finish_spec")==spec: return
	model.set_meta("grove_finish_spec",spec.duplicate(true))
	var textures := maps(spec)
	if textures.is_empty(): return
	var mat := ShaderMaterial.new()
	mat.shader = SURFACE
	for key in MAPS:
		mat.set_shader_parameter(key+"_map",textures[key])
	mat.set_shader_parameter("tiles",float(spec.get("tiles",1.0)))
	mat.set_shader_parameter("rotation",deg_to_rad(float(spec.get("rotation",0))))
	mat.set_shader_parameter("triplanar",spec.get("mapping","uv")=="triplanar")
	mat.set_shader_parameter("relief",float(spec.get("relief",1.0)))
	var targets := model.find_children("*","MeshInstance3D",true,false)
	if model is MeshInstance3D: targets.append(model)
	for target in targets:
		if target.get_meta("skip_finish",false) or target.mesh==null: continue
		for i in target.mesh.get_surface_count():
			var old = target.get_active_material(i)
			if old is BaseMaterial3D and (old.shading_mode==BaseMaterial3D.SHADING_MODE_UNSHADED or old.transparency!=BaseMaterial3D.TRANSPARENCY_DISABLED):
				continue
			if old is ShaderMaterial and old.shader!=SURFACE: continue
			target.set_surface_override_material(i,mat)
