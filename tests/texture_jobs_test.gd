extends SceneTree
## Verify real worker reads and generation using private files. Every tile
## comparison includes both RGBA surfaces and every mip level.
const Jobs=preload("res://runtime/texture_jobs.gd")
const Tile=preload("res://runtime/texture_tile.gd")
var folder="user://texture-jobs-%s-%s"%[OS.get_process_id(),Time.get_ticks_usec()]
var checks:=0
var failures:=0
var comparisons:=0

func check(ok:bool,why:String)->bool:
	checks+=1
	if not ok:
		failures+=1
		push_error("Texture jobs #%d · "%checks+why)
	return ok

func _init():
	run.call_deferred()

func _wait(jobs)->bool:
	# No fixed completion-frame assumption on shared CI machines.
	var deadline=Time.get_ticks_msec()+20000
	while Time.get_ticks_msec()<deadline:
		var stats=jobs.stats()
		if not stats.jobs_active and not stats.jobs_queued: return true
		OS.delay_usec(500)
	return check(false,"Asynchronous tile preparation did not drain.")

func _write(file:String,blob:PackedByteArray):
	var f=FileAccess.open(file,FileAccess.WRITE)
	if not check(f!=null,"Create tile fixture"): return
	if blob: f.store_buffer(blob)
	f.close()

func _same(result:Dictionary,reference:Dictionary):
	if not check(result.has_all(["color","data"]),result.get("error","Finished tile")): return
	for surface in ["color","data"]:
		check(result[surface].get_data()==reference[surface].get_data(),surface+" with mips")
		check(result[surface].has_mipmaps() and result[surface].get_format()==Image.FORMAT_RGBA8,"RGBA mip chain")
	comparisons+=1

func _storage(codec:String):
	var jobs=Jobs.new({"uploads":1,"compression":codec},folder)
	var spec={"pattern":"ceramic","tint":"#76adce","seed":17}
	var key=Tile.key(spec,64)
	var file=Jobs.path(folder,key,codec)
	var blob=Tile.encode(spec,64,codec)
	var reference=Tile.decode(blob,key,64,codec)
	if not check(reference.has("data"),"Build independent reference"): return
	check(file!="" and file.get_base_dir()==folder,"Derived tile path")
	check(not jobs.request(key,{"pattern":"slate"},64),"Wrong recipe")
	check(not jobs.request(key,spec,128),"Wrong size")
	check(not jobs.request("",spec,64),"Absent key")
	check(not jobs.request(key,spec,96),"Unsupported size")
	_write(file,blob)
	check(jobs.request(key,spec,64),"Queue baked tile")
	var mapped=spec.merged({"rotation":45,"mapping":"triplanar"})
	check(jobs.request(key,mapped,64),"Share tile across projections")
	if not _wait(jobs): return
	var s=jobs.stats()
	check(s.jobs_pending==1 and s.jobs_ready==1 and s.jobs_baked==1 and not s.jobs_generated,"One bake hit")
	check(s.jobs_ready_bytes==Tile.bytes(64) and s.jobs_decoded_bytes==Tile.bytes(64),"Decoded byte count")
	check(s.jobs_encoded_bytes==blob.size(),"File byte count")
	check(jobs.take("not-requested").is_empty(),"Unrelated key does not consume result")
	_same(jobs.take(key),reference)
	check(jobs.take(key).is_empty() and jobs.stats().jobs_ready_bytes==0,"Consume exactly once")
	# A file name never proves that the contents belong to this request.
	var altered=blob.duplicate()
	altered[altered.size()-1]^=1
	var huge=PackedByteArray()
	huge.resize(Tile.max_encoded_bytes(64)+1)
	for fixture in [altered,Tile.encode({"pattern":"linen"},64,codec),blob.slice(0,19),huge,PackedByteArray()]:
		_write(file,fixture)
		check(jobs.request(key,spec,64),"Rebuild a bad bake")
		if not _wait(jobs):return
		_same(jobs.take(key),reference)
		var f=FileAccess.open(file,FileAccess.READ)
		check(f.get_length()==fixture.size() and (fixture.is_empty() or f.get_buffer(f.get_length())==fixture),"Fallback leaves files untouched")
		f.close()
	DirAccess.remove_absolute(file)
	var private_recipe=spec.duplicate(true)
	check(jobs.request(key,private_recipe,64),"Missing bake")
	private_recipe.seed=180
	private_recipe.pattern="basalt"
	if not _wait(jobs):return
	_same(jobs.take(key),reference)
	s=jobs.stats()
	check(not FileAccess.file_exists(file),"Generation did not write to pack path")
	check(s.jobs_generated==6 and s.jobs_baked==1 and s.jobs_corrupt==5,"Repair counters distinguish missing and corrupt")
	check(s.jobs_delivered==7 and not s.jobs_failed and s.jobs_decoded_bytes==7*Tile.bytes(64),"All accepted results accounted for")
	check(s.jobs_started==7 and s.jobs_peak_ready_bytes==Tile.bytes(64),"One request at a time")
	jobs.close()

func _queue():
	var jobs=Jobs.new({"compression":"zstd","uploads":2})
	var specs=[]
	var keys=[]
	for i in 5:
		var spec={"pattern":"oak","seed":i+10}
		specs.append(spec)
		keys.append(Tile.key(spec,256 if i==0 else 32))
	for i in 4:
		check(jobs.request(keys[i],specs[i],256 if i==0 else 32),"Accept up to capacity")
	check(not jobs.request(keys[4],specs[4],32),"Refuse over capacity")
	var s=jobs.stats()
	check(s.jobs_capacity==4 and s.jobs_peak==4 and s.jobs_pending==4,"Capacity includes every stage")
	check(s.jobs_active<=1 and s.jobs_ready+s.jobs_queued+s.jobs_active==4,"One active worker")
	# Reordering applies only to work that hasn't started. Already complete
	# entries can be delivered immediately if still wanted.
	jobs.retain({keys[3]:true,keys[2]:true,keys[0]:true})
	var rank=4
	var order_ok=true
	for key in jobs._queued:
		var i=keys.find(key)
		order_ok=order_ok and i<rank and i!=1
		rank=i
	check(order_ok,"Reordered in distance order")
	if not _wait(jobs):return
	check(jobs.stats().jobs_cancelled==1 and jobs.take(keys[1]).is_empty(),"Drop obsolete job")
	check(jobs.stats().jobs_ready_bytes==Tile.bytes(256)+Tile.bytes(32)*2,"CPU staging cost for mixed sizes")
	check(jobs.request(keys[4],specs[4],32),"Reuse capacity")
	if not _wait(jobs):return
	check(jobs.stats().jobs_ready==4,"Ready results also use slots")
	jobs.retain({keys[4]:true})
	check(jobs.stats().jobs_ready_bytes==Tile.bytes(32) and jobs.stats().jobs_cancelled==4,"Free unclaimed CPU images")
	check(jobs.take(keys[4]).has("color") and jobs.stats().jobs_pending==0,"Retained result survives")
	# Cancel before polling any completion. Even a fast worker's result
	# cannot be delivered to a newly selected layer.
	check(jobs.request(keys[0],specs[0],256),"Schedule before camera jump")
	jobs.retain({})
	jobs.poll()
	check(jobs.request(keys[1],specs[1],32),"Enqueue next location")
	if not _wait(jobs):return
	check(jobs.take(keys[0]).is_empty() and jobs.stats().jobs_stale==1,"Finished stale result discarded")
	_same(jobs.take(keys[1]),Tile.decode(Tile.encode(specs[1],32,"zstd"),keys[1],32,"zstd"))
	check(jobs.request(keys[0],specs[0],256),"Queue before close")
	check(jobs.request(keys[1],specs[1],32),"Leave additional job behind worker")
	jobs.close()
	jobs.close()
	s=jobs.stats()
	check(s.jobs_pending==0 and s.jobs_ready_bytes==0,"Idempotent close releases staging")
	check(not jobs.request(keys[2],specs[2],32) and jobs.take(keys[0]).is_empty(),"Closed stream rejects new work")
	check(s.jobs_started==s.jobs_baked+s.jobs_generated+s.jobs_failed,"Every started task harvested")
	check(s.jobs_cancelled+s.jobs_delivered==9,"All requests accounted for through close")

func _abandoned():
	var temp=Jobs.new({"uploads":16})
	var spec={"pattern":"slate"}
	check(temp.stats().jobs_capacity==32,"Largest queue bound")
	check(temp.request(Tile.key(spec,32),spec,32),"Schedule before unexpected teardown")
	# Scope exit exercises the fallback when the caller omits close().

func run():
	if not check(DirAccess.make_dir_absolute(folder)==OK,"Reserve isolated scratch directory"):
		quit(1)
		return
	for key in ["", "a".repeat(63), "A".repeat(64), "../"+"a".repeat(61),"-"+"a".repeat(63)]:
		check(Jobs.path(folder,key,"zstd")=="","Ignore malformed derived key")
	check(Jobs.path(folder,"f".repeat(64),"../raw")=="","Reject path via codec")
	check(Jobs.path("","f".repeat(64),"raw")=="","No reads in dynamic mode")
	for codec in ["zstd","raw"]: _storage(codec)
	_queue()
	_abandoned()
	for file in DirAccess.get_files_at(folder):
		DirAccess.remove_absolute(folder.path_join(file))
	check(DirAccess.remove_absolute(folder)==OK,"Release temporary directory")
	print("Texture workers · %d checks, %d failures · %d exact image-pair comparisons, raw and Zstd, queue pressure, invalidation and shutdown"%[checks,failures,comparisons])
	quit(int(failures>0))
