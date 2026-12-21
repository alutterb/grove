extends SceneTree
## CPU-only packing, bounded decode, map fidelity, mip borders, cache keys
## and concurrent synthesis from the same immutable project records.
const Tile=preload("res://runtime/texture_tile.gd")
const Finish=preload("res://runtime/finish.gd")
var checks:=0
var failed:=0
var texels:=0
var levels:=0
var raw_size:=0
var zstd_size:=0
var max_z_error:=0.0

func check(ok:bool,label:String)->bool:
	checks+=1
	if not ok:
		failed+=1
		printerr("FAILED: ",label)
	return ok

func _keys():
	var spec={"pattern":"oak"}
	var base=Tile.key(spec,64)
	check(base.length()==64,"sha256 length")
	var variant={"pattern":"oak","seed":41.0,"tint":"#C48952","rotation":112,"tiles":0.5,"resolution":256,
		"mapping":"triplanar","relief":1.7,"when":{"flag":"fresh","value":true,"finish":{"pattern":"linen"}}}
	check(Tile.key(variant,64)==base,"UV, conditional, default values and resolution override")
	check(Tile.key(Finish.resolve(variant,{"fresh":true}),64)!=base,"resolve alternate before keying")
	for edit in [{"seed":42},{"roughness":0},{"metallic":1},{"tint":"#c48852"},{"pattern":"brass"}]:
		var changed=spec.merged(edit,true)
		check(Tile.key(changed,64)!=base,"distinct "+str(edit))
		check(Tile.key(changed,64)==Tile.key(JSON.parse_string(JSON.stringify(changed)),64),"stable JSON identity")
	for bad in [0,1,15,33,127,257,10000000,-1]:
		check(Tile.bytes(bad)==0 and Tile.max_encoded_bytes(bad)==0 and Tile.key(spec,bad)=="" and Tile.encode(spec,bad,"raw").is_empty(),"reject side "+str(bad))
	check(Tile.key({"pattern":"oak","seed":-1},64)!="","negative seed")
	for bad in [{},{"pattern":"unavailable"},{"pattern":"slate","roughness":NAN}]:
		check(Tile.key(bad,64)=="" and not Tile.encode(bad,64,"zstd"),"reject invalid spec")
	check(not Tile.encode(spec,64,"lossy"),"reject unsupported compression")

func _seams(image:Image,n:int,label:String):
	check(image.get_format()==Image.FORMAT_RGBA8 and image.get_size()==Vector2i(n,n) and image.has_mipmaps(),"layout "+label)
	var raw=image.get_data()
	for level in image.get_mipmap_count()+1:
		levels+=1
		var side=n>>level
		var base=image.get_mipmap_offset(level)
		var seamless=true
		for j in side:
			var a=base+j*4
			var b=base+j*side*4
			if raw.decode_u32(a)!=raw.decode_u32(a+4*side*(side-1)) or raw.decode_u32(b)!=raw.decode_u32(b+4*(side-1)):
				seamless=false
		check(seamless,label+" mip "+str(level))
	check(n>>image.get_mipmap_count()==1,"through final texel")

func _material(spec:Dictionary,n:int):
	var name=Tile.key(spec,n)
	var before=spec.duplicate(true)
	var raw=Tile.encode(spec,n,"raw")
	var zstd=Tile.encode(spec,n,"zstd")
	check(before==spec,"no source mutation")
	check(raw.size()==Tile.bytes(n)+80 and zstd.size()<raw.size() and raw.size()<=Tile.max_encoded_bytes(n),"storage sizes")
	var plain=Tile.decode(raw,name,n,"raw")
	var restored=Tile.decode(zstd,name,n,"zstd")
	if not check(plain.has("color") and restored.has("color"),"decode "+str(spec)): return
	var memory=0
	for field in ["color","data"]:
		var im:Image=restored[field]
		check(plain[field].get_data()==im.get_data(),"exact compressed round trip "+field)
		memory+=im.get_data_size()
		_seams(im,n,spec.pattern+" "+field)
	check(memory==Tile.bytes(n),"all mip bytes counted")
	var src=Finish.images(spec,n)
	var rgb=src.albedo.get_data()
	var normal=src.normal.get_data()
	var rough=src.roughness.get_data()
	var metal=src.metallic.get_data()
	var ao=src.ao.get_data()
	var color=restored.color.get_data()
	var data=restored.data.get_data()
	var exact=true
	for i in n*n:
		var j=i*4
		var k=i*3
		if color[j]!=rgb[k] or color[j+1]!=rgb[k+1] or color[j+2]!=rgb[k+2] or color[j+3]!=ao[i]:
			exact=false
		if data[j]!=normal[k] or data[j+1]!=normal[k+1] or data[j+2]!=rough[i] or data[j+3]!=metal[i]:
			exact=false
		var x=data[j]/127.5-1
		var y=data[j+1]/127.5-1
		var z=sqrt(maxf(0,1-x*x-y*y))
		max_z_error=maxf(max_z_error,absf(normal[k+2]/127.5-1-z))
	check(exact,"all five source maps packed correctly")
	texels+=n*n
	raw_size+=raw.size()
	zstd_size+=zstd.size()

func _filtering():
	# A 50/50 black-white checker should minify to sRGB 188, not 128.
	# The alpha channel carries a linear mask at every level.
	var texels8=PackedByteArray()
	texels8.resize(32*32*4)
	for i in 32*32:
		var value=255 if i%2==0 else 0
		texels8.encode_u32(i*4,0xffffffff if value else 0)
	var chain=Tile._color_mips(texels8,32)
	for pixel in [32*32*4,chain.size()-4]:
		check(absi(chain[pixel]-188)<=1,"sRGB area average")
		check(absi(chain[pixel+3]-128)<=1,"independent linear mask")
	check(Tile.bytes(32)==10920 and Tile.bytes(64)==43688 and Tile.bytes(128)==174760 and Tile.bytes(256)==699048,"resident byte totals")

func _corruption():
	var spec={"pattern":"linen"}
	var name=Tile.key(spec,32)
	for codec in Tile.CODECS:
		var blob=Tile.encode(spec,32,codec)
		for i in [0,4,5,6,8,12,16,47,48,60,blob.size()-33,blob.size()-1]:
			var bad=blob.duplicate()
			bad[i]^=1
			check(Tile.decode(bad,name,32,codec).has("error"),"mutation "+str(i))
		for n in [0,1,4,47,48,80,81,blob.size()-1,blob.size()+1,Tile.max_encoded_bytes(32)+1]:
			var bad=blob.duplicate()
			bad.resize(n)
			check(Tile.decode(bad,name,32,codec).has("error"),"length "+str(n))
		check(Tile.decode(blob,name,64,codec).has("error"),"wrong side")
		check(Tile.decode(blob,name,1000000000,codec).has("error"),"bounded allocation")
		check(Tile.decode(blob,name,32,"raw" if codec=="zstd" else "zstd").has("error"),"wrong codec")
		check(Tile.decode(blob,Tile.key({"pattern":"oak"},32),32,codec).has("error"),"wrong recipe")

func _thread_job(spec:Dictionary)->Dictionary:
	var payload=Tile.encode(spec,64,"zstd")
	return Tile.decode(payload,Tile.key(spec,64),64,"zstd")

func _parallel():
	var common={"pattern":"marble","tint":"#85BFAE","roughness":0.24,"metallic":0.35}
	common.make_read_only()
	var threads=[]
	for i in 4:
		var thread=Thread.new()
		if check(thread.start(_thread_job.bind(common))==OK,"worker starts"):
			threads.append(thread)
	var baseline=_thread_job(common)
	for thread in threads:
		var got=thread.wait_to_finish()
		if not check(got is Dictionary and got.has("color"),"worker decode"): continue
		for field in ["color","data"]:
			check(got[field]!=baseline[field] and got[field].get_data()==baseline[field].get_data(),"independent equal result")

func _init():
	_keys()
	_corruption()
	_filtering()
	_parallel()
	for pattern in Finish.PALETTE:
		_material({"pattern":pattern,"seed":304},64)
	for n in [32,128,256]:
		_material({"pattern":"copper","roughness":0.68,"metallic":0.24,"tint":"#D03FDA"},n)
	check(max_z_error<0.04,"positive hemisphere normal reconstruction")
	check(Finish._cache.is_empty() and Finish._pixels==0,"no legacy GPU texture cache touched")
	print("Texture codec · %d checks, %d failures · %d base texels, %d mip levels, max normal Z error %.6f, raw %d B, zstd %d B, %.2f%% saved"%[checks,failed,texels,levels,max_z_error,raw_size,zstd_size,100.0*(1.0-zstd_size/float(raw_size))])
	quit(int(failed>0))
