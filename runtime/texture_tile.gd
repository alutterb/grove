@tool
extends RefCounted
## One material layer. The serialized layout is a fixed-size GTIL header,
## two complete RGBA8 mip chains (optionally Zstandard), then SHA-256 of
## header and payload. All buffers belong to the calling thread.
const Finish=preload("res://runtime/finish.gd")
const VERSION=2
const SIZES=[32,64,128,256]
const CODECS=["raw","zstd"]
const HEADER=48
const DIGEST=32

static func bytes(size:int)->int:
	if size not in SIZES: return 0
	# Sum of both RGBA8 chains including the final 1x1 texels.
	return 8*int((4*size*size-1)/3.0)

static func max_encoded_bytes(size:int)->int:
	# Use raw storage when zstd does not reduce the payload.
	return bytes(size)+1024 if size in SIZES else 0

static func key(spec:Dictionary,size:int)->String:
	if size not in SIZES or Finish.validate(spec): return ""
	# Only fields affecting the actual pixels. Normalize JSON floats and
	# omitted defaults. The caller resolves conditional changes beforehand.
	var tint:Color=Color.from_string(spec.get("tint",""),Finish.PALETTE[spec.pattern])
	var canonical=[VERSION,size,spec.pattern,int(spec.get("seed",41)),tint.to_html(false)]
	for field in ["roughness","metallic"]:
		if spec.has(field):canonical.append(float(spec[field]))
		else:canonical.append(null)
	return JSON.stringify(canonical,"",true,true).sha256_text()

static func _hash(buffer:PackedByteArray)->PackedByteArray:
	var context=HashingContext.new()
	context.start(HashingContext.HASH_SHA256)
	context.update(buffer)
	return context.finish()

static func encode(spec:Dictionary,size:int,compression:String)->PackedByteArray:
	var name=key(spec,size)
	if not name or compression not in CODECS: return PackedByteArray()
	var source=Finish.images(spec,size)
	if not source: return PackedByteArray()
	var raw=_pack(source,size)
	var payload=raw
	if compression=="zstd":
		var compressed=raw.compress(FileAccess.COMPRESSION_ZSTD)
		if compressed.is_empty(): return PackedByteArray()
		if compressed.size()<raw.size(): payload=compressed
	var blob="GTIL".to_ascii_buffer()
	blob.resize(16)
	blob[4]=VERSION
	blob[5]=CODECS.find(compression)
	blob.encode_u16(6,size)
	blob.encode_u32(8,raw.size())
	blob.encode_u32(12,payload.size())
	blob.append_array(name.hex_decode())
	blob.append_array(payload)
	blob.append_array(_hash(blob))
	return blob

static func decode(blob:PackedByteArray,expected:String,size:int,compression:String)->Dictionary:
	var count=bytes(size)
	if count==0 or compression not in CODECS or expected.length()!=64:
		return {"error":"Invalid tile request."}
	if blob.size()<=HEADER+DIGEST or blob.size()>count+HEADER+DIGEST:
		return {"error":"Invalid tile length."}
	if blob.slice(0,4)!="GTIL".to_ascii_buffer() or blob[4]!=VERSION:
		return {"error":"Unknown tile format."}
	if blob[5]!=CODECS.find(compression) or blob.decode_u16(6)!=size or blob.decode_u32(8)!=count:
		return {"error":"Tile settings do not match."}
	if blob.decode_u32(12)!=blob.size()-HEADER-DIGEST or blob.slice(16,HEADER).hex_encode()!=expected:
		return {"error":"Unexpected tile recipe or length."}
	if _hash(blob.slice(0,blob.size()-DIGEST))!=blob.slice(blob.size()-DIGEST):
		return {"error":"Damaged tile payload."}
	var raw=blob.slice(HEADER,blob.size()-DIGEST)
	if raw.size()<count and compression=="zstd":
		# Only the trusted size argument determines the output allocation.
		raw=raw.decompress(count,FileAccess.COMPRESSION_ZSTD)
	if raw.size()!=count: return {"error":"Invalid tile image size."}
	var half=count>>1
	return {
		"color":Image.create_from_data(size,size,true,Image.FORMAT_RGBA8,raw.slice(0,half)),
		"data":Image.create_from_data(size,size,true,Image.FORMAT_RGBA8,raw.slice(half))
	}

static func _pack(source:Dictionary,size:int)->PackedByteArray:
	var rgb:PackedByteArray=source.albedo.get_data()
	var normal:PackedByteArray=source.normal.get_data()
	var ao:PackedByteArray=source.ao.get_data()
	var rough:PackedByteArray=source.roughness.get_data()
	var metal:PackedByteArray=source.metallic.get_data()
	var color=PackedByteArray()
	var data=PackedByteArray()
	color.resize(size*size*4)
	data.resize(size*size*4)
	for i in size*size:
		var j=i*4
		var k=i*3
		color[j]=rgb[k]
		color[j+1]=rgb[k+1]
		color[j+2]=rgb[k+2]
		color[j+3]=ao[i]
		# Normal Z is positive and reconstructed from XY in the shader.
		data[j]=normal[k]
		data[j+1]=normal[k+1]
		data[j+2]=rough[i]
		data[j+3]=metal[i]
	var result=_color_mips(color,size)
	result.append_array(_chain(data,size))
	return result

# An isolated texture-array layer avoids cross-material bleed. The first and
# last texels also match *within* each level. Average the opposing border
# pairs instead of propagating only one side. The second pass joins corners.
static func _join(pixels:Variant,a:int,b:int):
	for i in 4:
		var mean:float=(pixels[a+i]+pixels[b+i])*0.5
		if pixels is PackedByteArray: mean=roundf(mean)
		pixels[a+i]=mean
		pixels[b+i]=mean

static func _seal(pixels:Variant,image:Image):
	var stride=4 if pixels is PackedFloat32Array else 1
	for level in range(1,image.get_mipmap_count()):
		var n=image.get_width()>>level
		var start=int(image.get_mipmap_offset(level)/float(stride))
		for x in n:
			var top=start+x*4
			_join(pixels,top,top+(n-1)*n*4)
		for y in n:
			var left=start+y*n*4
			_join(pixels,left,left+(n-1)*4)

# Filter RGB in linear light. The fourth component is ambient occlusion
# and needs the same linear (unweighted) filter as the packed data maps.
# Only scratch storage uses floating point. Keep original eight-bit bytes
# at level zero, and round each lower level only once after filtering.
static func _color_mips(raw:PackedByteArray,size:int)->PackedByteArray:
	var table=PackedFloat32Array()
	table.resize(256)
	for i in 256:
		table[i]=Color(i/255.0,0,0).srgb_to_linear().r
	var pixels=PackedFloat32Array()
	pixels.resize(raw.size())
	for i in range(0,raw.size(),4):
		pixels[i]=table[raw[i]]
		pixels[i+1]=table[raw[i+1]]
		pixels[i+2]=table[raw[i+2]]
		pixels[i+3]=raw[i+3]/255.0
	var image=Image.create_from_data(size,size,false,Image.FORMAT_RGBAF,pixels.to_byte_array())
	image.generate_mipmaps()
	pixels=image.get_data().to_float32_array()
	_seal(pixels,image)
	var base=raw.size()
	raw.resize(pixels.size())
	for i in range(base,pixels.size(),4):
		var c=Color(pixels[i],pixels[i+1],pixels[i+2],pixels[i+3]).linear_to_srgb()
		raw[i]=c.r8
		raw[i+1]=c.g8
		raw[i+2]=c.b8
		raw[i+3]=c.a8
	return raw

static func _chain(raw:PackedByteArray,size:int)->PackedByteArray:
	var image=Image.create_from_data(size,size,false,Image.FORMAT_RGBA8,raw)
	image.generate_mipmaps()
	var result=image.get_data()
	_seal(result,image)
	return result
