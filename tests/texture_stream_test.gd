extends SceneTree
## Exercise the real worker, allocator and materials with a fixed camera route.
const Stream=preload("res://runtime/texture_stream.gd")
const Tile=preload("res://runtime/texture_tile.gd")
var _checks=0
var _failures=0
var _models={}
var _origin=Vector3.ZERO

func _init(): run.call_deferred()

func expect(ok:bool,why:String):
	_checks+=1
	if ok:return
	_failures+=1
	printerr("FAILED: ",why)

func mount(stream,id:String,x:float,spec:Dictionary,y:=0.0,z:=0.0):
	var model=MeshInstance3D.new()
	model.mesh=BoxMesh.new()
	model.position=Vector3(x,y,z)
	root.add_child(model)
	_models[id]=model
	stream.mount(id,model,spec)
	return model

func material(id:String):
	return _models[id].get_surface_override_material(0)

func release(stream):
	stream.close()
	stream.close()
	var s=stream.stats()
	expect(not s.enabled and s.resident_bytes==0 and s.pages==0 and s.bound==0 and s.jobs.jobs_pending==0,"close releases atlas, bindings and workers")
	for id in _models:
		expect(not material(id) and not _models[id].has_meta("grove_finish_spec"),"original surface after close "+id)
		_models[id].free()
	_models.clear()

func settle(stream,at:Vector3,flags:Dictionary,rate:int):
	var before=stream.stats().uploads
	var bounded=true
	var due=Time.get_ticks_msec()+15000
	while Time.get_ticks_msec()<due:
		await process_frame
		# Multiple calls in a single frame share the upload cap.
		for i in 3:stream.tick(at,flags)
		var s=stream.stats()
		bounded=bounded and s.uploads-before<=rate and s.peak_uploads<=rate and s.peak_bytes<=s.budget_bytes and s.jobs.jobs_peak<=s.jobs.jobs_capacity
		before=s.uploads
		if s.pending==0 and s.jobs.jobs_pending==0:
			expect(bounded and s.errors==0,"upload, queue and byte ceilings "+s.last_error)
			return true
		OS.delay_msec(1)
	expect(false,"stream timeout "+str(stream.stats()))
	return false

func sharing():
	var stream=Stream.new({"size":64,"layers":8,"budget_kib":130,"radius":8,"uploads":1})
	var condition={"flag":"warm","value":true,"finish":{"pattern":"brass","roughness":0.8}}
	mount(stream,"focus",0,{"pattern":"slate","when":condition})
	mount(stream,"cloth",1,{"pattern":"linen"})
	mount(stream,"drape",2,{"pattern":"linen","mapping":"triplanar","rotation":45})
	mount(stream,"wall",3,{"pattern":"ceramic"},999)
	mount(stream,"extra",4,{"pattern":"oak"})
	mount(stream,"distant",0,{"pattern":"linen"},1,20)
	var flags={}
	if not await settle(stream,_origin,flags,1):
		release(stream)
		return
	var s=stream.stats()
	expect(s.capacity==3 and s.pages==1 and s.resident_bytes==3*Tile.bytes(64),"partial final allocation")
	expect(s.wanted==3 and s.bound==4 and s.denied==1 and s.in_range==5,"nearest distinct recipes inside horizontal radius")
	expect(not material("extra") and not material("distant"),"out-of-budget and out-of-radius fallback")
	expect(stream.status("cloth")==stream.status("drape") and material("cloth")!=material("drape"),"shared layers have independent uniforms")
	expect(material("cloth").get_shader_parameter("color_bank")==material("wall").get_shader_parameter("color_bank"),"same atlas bank")
	expect(material("drape").get_shader_parameter("triplanar") and not material("cloth").get_shader_parameter("triplanar"),"projection controls remain per prop")
	var before=stream.status("focus")
	var old_other=material("cloth")
	var other_pixels=stream.read("cloth").data.get_data()
	var old_pixels=stream.read("focus").color.get_data()
	for i in 60:stream.tick(_origin,flags)
	expect(stream.stats().plans==s.plans,"no stationary replanning")
	flags.warm=true
	stream.tick(_origin,flags)
	expect(not material("focus") and not stream.status("focus"),"obsolete finish removed immediately")
	await settle(stream,_origin,flags,1)
	var after=stream.status("focus")
	expect(after.slot==before.slot and after.page==before.page and after.key!=before.key,"same-size swap reuses vacated layer")
	expect(old_pixels!=stream.read("focus").color.get_data(),"changed texels")
	expect(material("cloth")==old_other and stream.read("cloth").data.get_data()==other_pixels,"other shader and pixels preserved on swap")
	expect(stream.stats().uploads==4 and stream.stats().evictions==1,"only one tile replaced")
	stream.unmount("cloth")
	expect(not material("cloth") and material("drape")!=null,"unmount one user of shared layer")
	await settle(stream,Vector3(5,0,0),flags,1)
	expect(not material("focus") and material("extra")!=null,"nearer recipe displaces farther one")
	await settle(stream,Vector3(18,0,0),flags,1)
	expect(stream.stats().resident_bytes==0 and stream.stats().resident==0 and stream.stats().bound==0,"empty radius releases every atlas")
	await settle(stream,_origin,flags,1)
	expect(stream.read("focus").color.get_data()!=old_pixels and stream.status("focus").key==after.key,"fresh mount respects current flag")
	print("Shared recipes · ",stream.stats().peak_bytes," peak bytes · 3 layers in an 8-layer maximum · ",stream.stats().uploads," total uploads")
	release(stream)

func mixed():
	var stream=Stream.new({"size":128,"layers":4,"budget_kib":214,"radius":6,"uploads":2,"compression":"raw"})
	for i in 4:mount(stream,"small"+str(i),-i,{"pattern":"ceramic","resolution":64,"seed":i})
	mount(stream,"large",9,{"pattern":"marble","resolution":256})
	await settle(stream,_origin,{},2)
	var s=stream.stats()
	expect(s.capacity==4 and s.pages==1 and s.resident_bytes==4*Tile.bytes(64),"four smaller layers")
	await settle(stream,Vector3(5,0,0),{},2)
	s=stream.stats()
	expect(s.pages==2 and s.capacity==2 and s.resident_bytes==Tile.bytes(128)+Tile.bytes(64),"mixed sizes compact partially occupied pages before publication")
	expect(stream.status("large").size==128 and stream.status("small0").size==64 and not stream.status("small1"),"size cap and priorities")
	expect(s.compactions==1 and s.peak_bytes==218448,"hidden layer overhead charged")
	await settle(stream,_origin,{},2)
	expect(stream.stats().resident==4 and not material("large"),"restore small layers")
	print("Mixed sizes · ",s.peak_bytes," / ",s.budget_bytes," bytes including empty slots and every mip")
	release(stream)

func priority():
	var stream=Stream.new({"size":32,"layers":3,"radius":9,"uploads":1,"budget_kib":140})
	for n in 24:
		var i=23-n
		mount(stream,"item%02d"%i,4,{"pattern":"slate","seed":i})
	for i in 24:
		mount(stream,"far%02d"%i,-80,{"pattern":"linen","seed":i})
	# Reprioritize immediately while a previous wave of jobs may still be active.
	for i in 10:
		stream.tick(Vector3(-80 if i%2==0 else 0,0,0),{})
		await process_frame
	if not await settle(stream,_origin,{},1):
		release(stream)
		return
	var s=stream.stats()
	expect(s.pages==5 and s.capacity==13 and s.bound==13 and s.denied==11,"13 nearest keys on 5 pages")
	for i in 24:
		var id="item%02d"%i
		expect((material(id)!=null)==(i<13) and not material("far%02d"%i),"stable ID break for tie "+id)
		if i<13:expect(stream.status(id).key==Tile.key({"pattern":"slate","seed":i},32),"no stale worker results")
	var old=_models.item00
	stream.mount("item00",old,{"pattern":"marble","when":{"flag":"side","value":true,"finish":{"pattern":"marble","tiles":3}}})
	await settle(stream,_origin,{},1)
	var expected=stream.stats().uploads
	var slot=stream.status("item00")
	await settle(stream,_origin,{"side":true},1)
	expect(stream.stats().uploads==expected and slot==stream.status("item00") and material("item00").get_shader_parameter("tiles")==3.0,"uniform-only flag change needs no upload")
	stream.tick(Vector3(-80,0,0),{})
	expect(not material("item00"),"immediate detachment before travel")
	print("Rapid reversal · ",s.jobs.jobs_peak," / ",s.jobs.jobs_capacity," staged jobs · ",s.peak_uploads," upload per frame")
	release(stream)

func run():
	await sharing()
	await mixed()
	await priority()
	print("Texture streaming · %d checks, %d failures"%[_checks,_failures])
	quit(int(_failures>0))
