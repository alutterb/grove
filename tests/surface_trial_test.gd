extends "res://tests/walk_test.gd"
##   godot --headless --fixed-fps 60 --script tests/surface_trial_test.gd
## Echo Kiln, a sculpture studio activated with the normal look and use
## controls. No direct writes to game flags, player positions or shader state.
const Store=preload("res://addons/grove/workspace.gd")
const English=preload("res://addons/grove/english.gd")
const Brief=preload("res://addons/grove/brief.gd")
const Finish=preload("res://runtime/finish.gd")
const Tile=preload("res://runtime/texture_tile.gd")
const Atlas=preload("res://runtime/texture_atlas.gd")

const PROJECT="""Call the game "Echo Kiln".
Disable combat, inventory, journal and progression.
Enable world partitioning. Set partition size to 8 meters. Cache 3 world pages.
Enable streaming. Set cell size to 8 meters. Set active radius to 1 cell.
Start in Main at (0, 5).
Add a console named Fire at (-1.8, 3.2).
Add a console named Cool at (1.8, 3.2).
Add a fluted vase named Reed at (-1.5, 0).
Finish Reed with weathered copper. Set Reed's finish seed to 17.
When fired is true finish Reed with glazed jade ceramic.
When fired is true set Reed's UV scale to 3.
Add a bell named Chime at (1.5, 0).
Finish Chime with weathered copper. Set Chime's finish seed to 18.
Add a fluted urn named Drum at (3.5, 0).
Finish Drum with weathered copper. Set Drum's finish seed to 18.
Use triplanar mapping on Drum. Rotate Drum's UVs by 30 degrees.
Add a column named Pipe at (-3.5, 0).
Finish Pipe with weathered copper. Set Pipe's finish seed to 19.
Add a bowl named Gong at (5.5, 2).
Finish Gong with weathered copper. Set Gong's finish seed to 20.
Add a spire named Coda at (-5.5, 10).
Finish Coda with brushed brass.
Add a goal named Ignite: use Fire. When Ignite is complete set fired true.
Add a goal named Quench: use Cool. When Quench is complete set fired false.
Add an empty zone named Loft.
Add a portal named Stair in Main at (0, -22) to Loft at (0, 4).
Add a portal named Return in Loft at (-1.8, 1) to Main at (0, 5).
Add a column named Recorder in Loft at (1.8, 1).
Finish Recorder with walnut oak."""
const SETTINGS="""Enable texture streaming.
Set texture resolution to 64 pixels.
Use 4 layers per atlas.
Set the texture budget to 176 KiB.
Stream textures within 8 meters.
Upload 1 texture per frame.
Set texture compression to Zstd.
Hide texture stats."""
const FAMILY=["reed","chime","drum","pipe","gong"]
const MAX_BYTES=176*1024
const ALLOCATED=4*(4096+1024+256+64+16+4+1)*8
var scratch=slot+"-trial"
var path=scratch.path_join("kiln.json")

var samples={}
var encoded_bytes=0
var raw_bytes=0
var normal_error=0.0
var atlas_peak=0
var upload_peak=0
var stats_error=""
var observed_frames=0
var preflight=0
var readbacks=0
var dummy=false

func _purge(folder:String):
	for file in DirAccess.get_files_at(folder): DirAccess.remove_absolute(folder.path_join(file))
	for child in DirAccess.get_directories_at(folder): _purge(folder.path_join(child))
	DirAccess.remove_absolute(folder)

func _require(ok:bool,label:String)->bool:
	if not ok:
		failed=true
		push_error("Echo Kiln · "+label)
		quit(1)
		return false
	preflight+=1
	return true

func _continuous(image:Image)->bool:
	var bytes=image.get_data()
	for level in range(0,7):
		var n=64>>level
		var start=image.get_mipmap_offset(level)
		for p in n:
			var left=start+4*p*n
			var top=start+4*p
			if bytes.decode_u32(left)!=bytes.decode_u32(left+4*(n-1)):return false
			if bytes.decode_u32(top)!=bytes.decode_u32(top+4*n*(n-1)):return false
	return true

# Compare every unpacked base channel with the source images. The shader
# reconstructs normal Z, so track its error separately from exact bytes.
func _decode(spec:Dictionary)->bool:
	var key=Tile.key(spec,64)
	if samples.has(key):return true
	var blob=Tile.encode(spec,64,"zstd")
	var tile=Tile.decode(blob,key,64,"zstd")
	if not _require(tile.has_all(["color","data"]),tile.get("error","Two packed images")):return false
	encoded_bytes+=blob.size()
	raw_bytes+=Tile.encode(spec,64,"raw").size()
	for bank in ["color","data"]:
		var image=tile[bank]
		if not _require(image.get_width()==64 and image.get_height()==64 and image.get_format()==Image.FORMAT_RGBA8 and image.get_mipmap_count()==6,"Full 64 px RGBA8 chain"):return false
		if not _require(_continuous(image),"Opposite edges agree at every mip of "+bank):return false
	var source=Finish.images(spec,64)
	var color:PackedByteArray=tile.color.get_data()
	var data:PackedByteArray=tile.data.get_data()
	var albedo=source.albedo.get_data()
	var ao=source.ao.get_data()
	var normal=source.normal.get_data()
	var rough=source.roughness.get_data()
	var metal=source.metallic.get_data()
	var matches=true
	var forward=true
	for i in 4096:
		var j=i*4
		var k=i*3
		for c in 3:
			if color[j+c]!=albedo[k+c]:matches=false
		if color[j+3]!=ao[i] or data[j+2]!=rough[i] or data[j+3]!=metal[i]:matches=false
		if data[j]!=normal[k] or data[j+1]!=normal[k+1]:matches=false
		var xy=Vector2(data[j],data[j+1])/127.5-Vector2.ONE
		var z=sqrt(maxf(0,1.0-xy.length_squared()))
		if z<=0.0:forward=false
		normal_error=maxf(normal_error,absf(z-(normal[k+2]/127.5-1.0)))
	if not _require(matches,"Packed albedo, AO, normal XY, roughness and metallic preserve exact base texels"):return false
	if not _require(forward and normal_error<0.02,"Reconstructed normal Z agrees with source"):return false
	samples[key]={"color":color,"data":data}
	return true

func _prepare()->bool:
	var words=PROJECT+"\n"+SETTINGS
	var plan=Brief.compile(words,Store.blank())
	if not _require(plan.has("world"),"Brief · "+plan.get("error","")):return false
	var direct=Store.apply(Store.blank(),English.plan("\n".join(Brief._parts(words)),Store.blank()))
	if not _require(direct.get("world")==plan.world,"English and Brief agree · "+direct.get("error","")):return false
	var w=plan.world
	var distinct={}
	for id in FAMILY:
		var finish=w.props[id].finish
		if not _require(finish.pattern=="copper" and finish.relief==1.25,"Consistent weathered copper on "+id):return false
		distinct[Tile.key(finish,64)]=true
	if not _require(distinct.size()==4,"Four seeded recipes for five shapes"):return false
	for obj in w.props.values():
		if not obj.has("finish"):continue
		if not _decode(obj.finish):return false
		if obj.finish.has("when") and not _decode(obj.finish.when.finish):return false
	if not _require(samples.size()==7 and encoded_bytes<raw_bytes,"Seven recipes compress below their raw storage"):return false
	var source=Finish.images(w.props.reed.finish,64)
	var alternate=Finish.images(w.props.reed.finish.when.finish,64)
	for key in Finish.MAPS:
		if not _require(source[key].get_data()!=alternate[key].get_data(),"The alternate changes "+key):return false
	DirAccess.make_dir_absolute(scratch)
	var error=Store.export_world(w,path)
	return _require(error=="","Export partitioned project · "+error)

# Probe every tick, including transient page allocations during travel.
func _observe():
	var s=game.texture_stats()
	observed_frames+=1
	if not s.enabled:
		stats_error="Texture streaming disabled"
		return
	atlas_peak=maxi(atlas_peak,s.peak_bytes)
	upload_peak=maxi(upload_peak,s.peak_uploads)
	if s.errors or s.failed or s.jobs.jobs_failed or s.budget_bytes!=MAX_BYTES or s.resident_bytes>MAX_BYTES or s.peak_bytes>MAX_BYTES or s.peak_uploads>1 or s.frame_uploads>1:
		stats_error=JSON.stringify(s)

func _resolved(id:String)->Dictionary:
	return Finish.resolve(game.state.world.props[id].finish,game.state.data.flags)

# Yield to the live game loop and worker queue. Never force a texture upload.
func _settle(ids:Array):
	var deadline=Time.get_ticks_msec()+5000
	await physics_frame
	while Time.get_ticks_msec()<deadline:
		var ready=game.texture_stats().pending==0
		for id in ids:
			if not game.props.has(id) or game.texture_stream.status(id).get("key","")!=Tile.key(_resolved(id),64):
				ready=false
				break
		if ready:return
		OS.delay_msec(1)
		await physics_frame
	_check(false,"Timed out binding %s · %s"%[ids,game.texture_stats()])

func _inspect(id:String)->Dictionary:
	var spec=_resolved(id)
	var entry=game.texture_stream.status(id)
	var solid=game.props[id].get_node("Solid")
	var mat=solid.get_active_material(0)
	_check(mat is ShaderMaterial and mat.shader==Atlas.SURFACE,"Live atlas shader on "+id)
	if failed:return {}
	var color=mat.get_shader_parameter("color_bank")
	var data=mat.get_shader_parameter("data_bank")
	_check(color is Texture2DArray and data is Texture2DArray and mat.get_shader_parameter("layer")==entry.slot,"Array textures and layer on "+id)
	_check(mat.get_shader_parameter("triplanar")==(spec.get("mapping","uv")=="triplanar") and is_equal_approx(mat.get_shader_parameter("rotation"),deg_to_rad(spec.get("rotation",0))),"Projection and rotation on "+id)
	_check(is_equal_approx(mat.get_shader_parameter("tiles"),spec.get("tiles",1.0)) and is_equal_approx(mat.get_shader_parameter("relief"),spec.get("relief",1.0)),"Scale and relief on "+id)
	# Read the textures assigned to this mesh. Godot GL regenerates lower
	# mips during readback. The headless server mirrors full uploads on CPU.
	var pair=game.texture_stream.read(id) if dummy else {
		"color":color.get_layer_data(entry.slot),"data":data.get_layer_data(entry.slot)}
	for bank in ["color","data"]:
		var expected:PackedByteArray=samples[entry.key][bank]
		var n=expected.size() if dummy else 64*64*4
		_check(pair.get(bank) is Image and pair[bank].get_data().slice(0,n)==expected.slice(0,n),"Exact "+bank+" texels on "+id)
		readbacks+=1
	# Keep only instance IDs, so the test cannot keep evicted pages alive.
	return {"entry":entry,"mesh":solid.mesh.get_instance_id(),"material":mat.get_instance_id(),
		"banks":[color.get_instance_id(),data.get_instance_id()]}

func _family()->Dictionary:
	await _settle(FAMILY)
	var state={}
	for id in FAMILY:
		if failed:return {}
		state[id]=_inspect(id)
	return state

func _run():
	if not _prepare():return
	game=Game.new()
	game._world_path=path
	game.save_prefix=scratch.path_join("play-")
	root.add_child(game)
	dummy=DisplayServer.get_name()=="headless" and RenderingServer.get_video_adapter_name().is_empty()
	physics_frame.connect(_observe)
	await _wait(6)
	_check(game._active and game.props.has_all(FAMILY) and game.props.has("coda"),"Family mounted")

	_check(game.hud.modules.size()==4 and true not in game.hud.modules.values(),"All RPG modules disabled")
	var initial=await _family()
	if failed:return
	var s=game.texture_stats()
	_check(s.pages==1 and s.capacity==4 and s.resident==4 and s.resident_bytes==ALLOCATED,"Four layers in one 64 px atlas")
	_check(s.in_range==6 and s.denied==1 and s.bound==5 and game.texture_stream.status("coda").is_empty(),"Farthest distinct recipe initially deferred")
	_check(game.props.coda.get_node("Solid").get_active_material(0) is BaseMaterial3D,"Coda keeps a usable fallback material")
	_check(initial.chime.entry==initial.drum.entry and initial.chime.banks==initial.drum.banks and initial.chime.material!=initial.drum.material,"UV and triplanar users share pixels but keep separate uniforms")
	await _use("props","fire",1.1)
	_check(game.state.data.flags.get("fired",false),"Reed fired")
	var fired=await _family()
	if failed:return
	_check(initial.reed.entry.key!=fired.reed.entry.key and initial.reed.mesh==fired.reed.mesh and initial.reed.banks==fired.reed.banks,"Only Reed's finish changes in place")
	_check(game.texture_stats().uploads==s.uploads+1 and game.texture_stats().evictions==s.evictions+1,"One tile replacement under pressure")
	for id in FAMILY:
		if id!="reed":_check(initial[id]==fired[id],"Unaffected mesh, material, arrays and layer for "+id)
	_check(game.quicksave(slot)=="","Save fired glaze")
	await _walk(-4,8)
	await _settle(["coda"])
	if failed:return
	_inspect("coda")
	_check(game.texture_stream.status("gong").is_empty(),"Approaching Coda retires distant Gong")
	await _walk(0,5)
	await _walk(0,-19)
	_check(not game.props.has("reed") and game.props.has("stair"),"Retire initial instruments")
	_check(game.texture_stats().bound==0 and game.texture_stats().resident_bytes==0,"Release the atlas on leaving the family")
	await _use("props","stair",1.45)
	_check(game.state.data.zone=="loft" and game.props.has("recorder"),"Loft arrival")
	await _settle(["recorder"])
	if failed:return
	_inspect("recorder")
	await _use("props","return",1.45)
	_check(game.state.data.zone=="main" and game.props.has_all(FAMILY),"Return to kiln")
	var returned=await _family()
	if failed:return
	_check(returned.reed.entry.key==fired.reed.entry.key,"Glaze survives portal travel")
	await _use("props","cool",1.1)
	_check(game.state.data.flags.get("fired",true)==false,"Quenched")
	var cooled=await _family()
	if failed:return
	_check(cooled.reed.entry.key==initial.reed.entry.key,"Cool restores original copper")
	_check(game.quickload(slot)=="" and game.state.data.flags.get("fired",false),"Restore glaze")
	var reloaded=await _family()
	if failed:return
	for id in FAMILY:_check(reloaded[id].entry.key==fired[id].entry.key,"Saved recipe for "+id)
	physics_frame.disconnect(_observe)
	_check(stats_error=="","All observed frames respected texture limits · "+stats_error)
	_check(atlas_peak==ALLOCATED and upload_peak==1,"Reached the four-layer limit at one upload per frame")
	game.free()
	await process_frame
	_cleanup()
	_purge(scratch)
	print("SURFACE_TRIAL ",JSON.stringify({"scene":"Echo Kiln","checks":preflight+checks,"failures":int(failed),"recipes":samples.size(),
		"encoded_bytes":encoded_bytes,"raw_bytes":raw_bytes,"normal_z_max_error":normal_error,"distance_m":distance,"targets":hits,
		"atlas_peak_bytes":atlas_peak,"budget_bytes":MAX_BYTES,"peak_frame_uploads":upload_peak,"observed_frames":observed_frames,
		"readbacks":readbacks,"readback":"headless mirror, all mips" if dummy else "GPU, base level"}))
	print("Echo Kiln · %d checks, %d failures · %.2f m walked"%[preflight+checks,int(failed),distance])
	quit(int(failed))
