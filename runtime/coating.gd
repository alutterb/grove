@tool
extends RefCounted
## Object material layers use portable glTF channels. Texture coordinates are
## transformed by the assembly builder and are independent of map synthesis.
const Finish=preload("res://runtime/finish.gd")
const PALETTE={
	"copper":Color("c77a45"),"brass":Color("dbad5d"),
	"marble":Color("e1e4db"),"slate":Color("4f6273"),
	"ceramic":Color("318e89"),"oak":Color("c48952"),
	"linen":Color("dbc79d"),"basalt":Color("454552"),
	"steel":Color("97a9b7"),"enamel":Color("228c8a"),
	"leather":Color("994f2f"),"concrete":Color("aaa79c")
}
const MAPS=["albedo","normal","orm"]
const RESOLUTIONS=[64,128,256,512]
const CACHE_PIXELS=4*512*512
static var _cache={}
static var _pixels=0
static var _crc_table=PackedInt64Array()

static func _fields(value:Variant)->String:
	if not value is Dictionary or not value.get("pattern") is String:return "Choose a coating pattern."
	var source:bool=value.pattern=="source"
	if not source and value.pattern not in PALETTE:return "Unknown coating pattern."
	var dimension=value.get("resolution",0 if source else 128)
	if not (dimension is int or dimension is float) or not is_finite(dimension) or dimension<64 or dimension>512 or dimension!=int(dimension) or int(dimension) not in RESOLUTIONS:
		return "Use a square coating of 64, 128, 256 or 512 pixels."
	# Delegate shared numerical ranges and tint rules. Finish deliberately keeps
	# its separate 256-pixel authoring cap and conditional mapping vocabulary.
	var shared={"pattern":"oak"}
	for key in value:
		if key in ["pattern","resolution"]:continue
		if source and key in ["source","credit"]:continue
		if key not in ["tiles","rotation","relief"] and (source or key not in ["seed","tint","roughness","metallic"]):
			return "Unexpected coating field "+str(key)+"."
		shared[key]=value[key]
	var problem=Finish.validate(shared)
	if problem or not source:return problem
	if not value.get("credit") is String or value.credit.strip_edges().is_empty() or value.credit.length()>160:
		return "Include the source and usage basis in 1 to 160 characters."
	for i in value.credit.length():
		if value.credit.unicode_at(i)<32:return "Use printable characters for the source credit."
	if not value.get("source") is Dictionary or value.source.size()!=3 or not value.source.has_all(MAPS):
		return "Provide albedo, normal and ORM PNGs."
	var n=int(value.resolution)
	for key in MAPS:
		var text=value.source[key]
		if not text is String or text.length()<76 or text.length()%4!=0 or text.length()>floori(_cap(n)*4.0/3.0)+4:
			return "Invalid or oversized "+key+" map."
	return ""

static func _cap(n:int)->int:
	# Room for RGBA, a filter byte per row and incompressible PNG overhead.
	return n*n*4+n+32768

static func _u32(data:PackedByteArray,i:int)->int:
	return (data[i]<<24)|(data[i+1]<<16)|(data[i+2]<<8)|data[i+3]

static func _crc(data:PackedByteArray,start:int,end:int)->bool:
	if _crc_table.is_empty():
		for i in 256:
			var x=i
			for j in 8:x=(x>>1)^(0xedb88320 if x&1 else 0)
			_crc_table.append(x)
	var crc=0xffffffff
	for i in range(start,end):
		crc=_crc_table[(crc^data[i])&255]^(crc>>8)
	return (crc^0xffffffff)==_u32(data,end)

static func _decode(text:String,n:int)->Image:
	if RegEx.create_from_string("[^A-Za-z0-9+/=]").search(text):return null
	if text.trim_suffix("==").trim_suffix("=").contains("=") or text.ends_with("==="):return null
	var data=Marshalls.base64_to_raw(text)
	if data.size()<57 or data.size()>_cap(n) or Marshalls.raw_to_base64(data)!=text:return null
	if data.slice(0,8).hex_encode()!="89504e470d0a1a0a":return null
	# Bound the decoded area and bytes per pixel BEFORE invoking the PNG reader.
	# Accept plain 8-bit RGB or RGBA without interlacing, profiles, compressed
	# comments, animation or secondary headers. Godot writes an sRGB intent.
	if _u32(data,8)!=13 or _u32(data,12)!=0x49484452 or _u32(data,16)!=n or _u32(data,20)!=n:return null
	if data[24]!=8 or data[25] not in [2,6] or data[26]|data[27]|data[28]:return null
	if not _crc(data,12,29):return null
	var offset=33
	var blocks=0
	var done=false
	while offset+12<=data.size():
		var length=_u32(data,offset)
		var end=offset+8+length
		if end+4>data.size() or not _crc(data,offset+4,end):return null
		match _u32(data,offset+4):
			0x73524742:
				if offset!=33 or length!=1 or data[offset+8]>3:return null
			0x49444154:
				blocks+=1
				if blocks>512:return null
			0x49454e44:
				if blocks==0 or length!=0 or end+4!=data.size():return null
				done=true
			_:return null
		offset=end+4
	if not done:return null
	var image=Image.new()
	if image.load_png_from_buffer(data)!=OK or image.get_size()!=Vector2i(n,n):return null
	image.convert(Image.FORMAT_RGB8)
	return image

static func _key(spec:Dictionary,n:int)->String:
	if spec.pattern=="source":
		return "png/%d/%s/%s/%s"%[n,spec.source.albedo.sha256_text(),spec.source.normal.sha256_text(),spec.source.orm.sha256_text()]
	return JSON.stringify([spec.pattern,n,int(spec.get("seed",41)),spec.get("tint",""),spec.get("roughness"),spec.get("metallic")],"",true,true)

static func _entry(spec:Dictionary)->Dictionary:
	var n=int(spec.get("resolution",128))
	var key=_key(spec,n)
	if _cache.has(key):
		var saved=_cache[key]
		_cache.erase(key)
		_cache[key]=saved
		return saved
	var maps={}
	if spec.pattern=="source":
		for name in MAPS:
			var im=_decode(spec.source[name],n)
			if im==null:return {}
			maps[name]=im
	elif Finish.PALETTE.has(spec.pattern):
		var old=spec.duplicate()
		old.erase("resolution")
		var layers=Finish.images(old,n)
		if layers.is_empty():return {}
		var r=layers.ao.get_data()
		var g=layers.roughness.get_data()
		var b=layers.metallic.get_data()
		var packed=PackedByteArray()
		packed.resize(n*n*3)
		for i in n*n:
			packed[i*3]=r[i]
			packed[i*3+1]=g[i]
			packed[i*3+2]=b[i]
		maps={"albedo":layers.albedo,"normal":layers.normal,"orm":Image.create_from_data(n,n,false,Image.FORMAT_RGB8,packed)}
	else:maps=_synthesize(spec,n)
	maps.make_read_only()
	while _pixels+n*n>CACHE_PIXELS:
		var stale=_cache.keys()[0]
		_pixels-=_cache[stale].pixels
		_cache.erase(stale)
	_pixels+=n*n
	_cache[key]={"pixels":n*n,"maps":maps,"textures":{}}
	return _cache[key]

static func validate(value:Variant)->String:
	var error=_fields(value)
	if error:return error
	if value.pattern=="source" and _entry(value).is_empty():return "Use matching 8-bit RGB PNG maps at the specified size."
	return ""

static func images(spec:Dictionary)->Dictionary:
	if _fields(spec):return {}
	var entry=_entry(spec)
	if entry.is_empty():return {}
	var maps={}
	for key in MAPS:maps[key]=entry.maps[key].duplicate()
	return maps

static func material(spec:Dictionary)->StandardMaterial3D:
	if _fields(spec):return null
	var entry=_entry(spec)
	if entry.is_empty():return null
	var tex=entry.textures
	if tex.is_empty():
		for name in MAPS:
			var im:Image=entry.maps[name].duplicate()
			im.generate_mipmaps(name=="normal")
			tex[name]=ImageTexture.create_from_image(im)
	var mat=StandardMaterial3D.new()
	mat.resource_name="Grove "+spec.pattern
	mat.vertex_color_use_as_albedo=false
	mat.albedo_texture=tex.albedo
	mat.normal_enabled=true
	mat.normal_texture=tex.normal
	mat.normal_scale=spec.get("relief",1.0)
	mat.ao_enabled=true
	mat.ao_light_affect=0.45
	mat.ao_texture=tex.orm
	mat.ao_texture_channel=BaseMaterial3D.TEXTURE_CHANNEL_RED
	mat.roughness=1
	mat.roughness_texture=tex.orm
	mat.roughness_texture_channel=BaseMaterial3D.TEXTURE_CHANNEL_GREEN
	mat.metallic=1
	mat.metallic_texture=tex.orm
	mat.metallic_texture_channel=BaseMaterial3D.TEXTURE_CHANNEL_BLUE
	# Immutable by convention. Exporters read the pre-upload RGB8 data directly.
	mat.set_meta("grove_maps",entry.maps)
	return mat

# All noise fields trace the same closed torus. Cell boundaries, chipped areas
# and pores feed pigment, reflectance and relief together, in object space.
static func _synthesize(spec:Dictionary,n:int)->Dictionary:
	var pattern:String=spec.pattern
	var seed_value:int=int(spec.get("seed",41))
	var body:Color=Color.from_string(spec.get("tint",""),PALETTE[pattern])
	var noise=FastNoiseLite.new()
	noise.seed=seed_value
	noise.noise_type=FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	noise.frequency=1
	noise.fractal_type=FastNoiseLite.FRACTAL_FBM
	noise.fractal_octaves=3
	var cell=FastNoiseLite.new()
	cell.seed=seed_value+371
	cell.noise_type=FastNoiseLite.TYPE_CELLULAR
	cell.fractal_type=FastNoiseLite.FRACTAL_NONE
	cell.cellular_distance_function=FastNoiseLite.DISTANCE_EUCLIDEAN
	cell.cellular_return_type=FastNoiseLite.RETURN_DISTANCE2_SUB
	cell.frequency=1
	var albedo=Image.create(n,n,false,Image.FORMAT_RGB8)
	var orm=Image.create(n,n,false,Image.FORMAT_RGB8)
	var normal=Image.create(n,n,false,Image.FORMAT_RGB8)
	var span=n-1
	var relief=PackedFloat32Array()
	relief.resize(span*span)
	for y in span:
		var v=TAU*y/span
		var r=1.38+0.69*cos(v)
		var z=0.69*sin(v)
		for x in span:
			var u=TAU*x/span
			var uv=Vector3(r*cos(u),r*sin(u),z)
			var mass=noise.get_noise_3dv(uv)
			var soft=noise.get_noise_3dv(3.8*uv+Vector3(21,5,12))
			var fine=noise.get_noise_3dv(14.6*uv+Vector3(4,37,23))
			var col=body
			var h=0.0
			var rough=0.54
			var metal=0.0
			match pattern:
				"steel":
					# Compress the horizontal coordinate for grain along the mill direction.
					var ripple=0.18*mass+0.12*soft
					var polish=noise.get_noise_3d(0.63*cos(u),14.5*sin(v)+ripple,14.5*cos(v)+0.6*sin(u))
					var drag=0.5+0.5*sin(53.0*v+0.81*mass+0.34*sin(2.0*u))
					var scratch=smoothstep(0.8,0.995,drag)*smoothstep(0.08,0.45,soft)
					var tarnish=smoothstep(0.16,0.47,0.84*mass+soft*0.55+fine*0.39)
					var pit=smoothstep(0.34,0.52,fine+0.26*soft+0.15*tarnish)
					col*=1.02+0.2*polish+0.09*soft-0.24*scratch
					col=col.lerp(Color("9b512d").lerp(Color("622f26"),pit),0.68*tarnish)
					col*=1.0-0.52*pit
					rough=0.34+0.29*polish+0.42*tarnish+0.18*pit-0.1*scratch
					metal=0.94-0.76*tarnish-0.21*pit
					h=0.067*polish-0.079*scratch-0.173*pit+0.047*tarnish
				"enamel":
					# A thin coat pools at the edge of a flake. Chipped spots expose
					# the dark substrate and a narrow rim of bare metal.
					var distance=1.0+cell.get_noise_3dv(1.72*uv+Vector3(soft,fine,mass)*0.085)
					var crack=(1.0-smoothstep(0.002,0.024,distance))*smoothstep(-0.31,0.25,mass+0.13*fine)
					var wear=soft+0.18*mass+0.27*fine+0.13*crack
					var border=smoothstep(0.374,0.446,wear)
					var chip=smoothstep(0.451,0.507,wear)
					col*=1.04+0.16*mass+0.084*soft+0.046*fine-0.39*crack
					col=col.lerp(Color("d0bb91"),0.76*border)
					col=col.lerp(Color("313243"),chip)
					rough=0.215+0.084*soft+0.064*fine+0.17*crack+0.43*border
					metal=0.78*border-0.31*chip
					h=0.02*mass+0.014*fine-0.041*crack+0.046*border-0.205*chip
				"leather":
					var crease=1.0+cell.get_noise_3dv(4.85*uv+Vector3(soft,mass,fine)*0.23)
					var grain=smoothstep(0.01,0.162,crease)
					var wrinkle=1.0-smoothstep(0.01,0.19,absf(sin(3*u+2*v+1.53*mass+0.12*soft)))
					var pores=smoothstep(0.24,0.46,fine)
					col*=0.82+0.26*grain+0.24*mass+0.16*soft-0.31*pores-0.14*wrinkle
					rough=0.69-0.24*grain+0.16*pores+0.14*soft+0.067*wrinkle
					h=0.133*grain+0.092*soft-0.086*pores-0.079*wrinkle
				"concrete":
					var fleck=noise.get_noise_3dv(29.0*uv)
					var holes=smoothstep(0.275,0.468,0.79*fine+soft*0.31+fleck*0.44)
					var quartz=smoothstep(0.23,0.42,-fine+0.28*fleck)
					var wash=smoothstep(-0.52,0.29,mass+0.41*soft)
					col*=0.876+0.226*wash+0.13*soft+0.22*fleck-0.49*holes
					col=col.lerp(Color("e0d8c5"),0.49*quartz)
					rough=0.81+0.18*holes+0.115*soft-0.22*quartz
					h=0.064*mass+0.057*soft+0.079*fleck-0.243*holes+0.072*quartz
			relief[y*span+x]=h
			albedo.set_pixel(x,y,col)
			orm.set_pixel(x,y,Color(1,clampf(spec.get("roughness",rough),0,1),clampf(spec.get("metallic",metal),0,1)))
	# Wrap central differences along both axes, with a second, wider sample for
	# ambient occlusion. Normal strength remains a separate material parameter.
	var slope=span*0.014
	var reach=maxi(2,roundi(span/42.0))
	for y in span:
		var row=y*span
		var up=posmod(y-1,span)*span
		var down=(y+1)%span*span
		var far_up=posmod(y-reach,span)*span
		var far_down=(y+reach)%span*span
		for x in span:
			var l=relief[row+posmod(x-1,span)]
			var r=relief[row+(x+1)%span]
			var t=relief[up+x]
			var b=relief[down+x]
			var direction=Vector3((l-r)*slope,(b-t)*slope,1.0).normalized()
			normal.set_pixel(x,y,Color(0.5+0.5*direction.x,0.5+0.5*direction.y,0.5+0.5*direction.z))
			var h=relief[row+x]
			var far=relief[row+posmod(x-reach,span)]+relief[row+(x+reach)%span]+relief[far_up+x]+relief[far_down+x]
			var occlusion=1.93*maxf(0,0.25*(l+r+t+b)-h)+1.16*maxf(0,far*0.25-h)
			var channels=orm.get_pixel(x,y)
			channels.r=clampf(1.0-occlusion,0.24,1.0)
			orm.set_pixel(x,y,channels)
	for image in [albedo,normal,orm]:
		image.blit_rect(image,Rect2i(0,0,1,span),Vector2i(span,0))
		image.blit_rect(image,Rect2i(0,0,n,1),Vector2i(0,span))
	return {"albedo":albedo,"normal":normal,"orm":orm}
