extends SceneTree
## Independent player probe for texture_scale.gd. No editor dependencies.
var checks=0
var failures=0
var peak=0
var baked=0
var bound=0
var deferred=0
var peak_uploads=0
var visited={}

func check(ok:bool,message:String)->bool:
	checks+=1
	if not ok:
		failures+=1
		push_error(message)
	return ok

func _initialize(): run.call_deferred()

func run():
	var game=load("res://main.tscn").instantiate()
	var Tile=load("res://runtime/texture_tile.gd")
	game.save_prefix="user://tour-%d-"%OS.get_process_id()
	root.add_child(game)
	if not check(game._active and game.state.world.props.size()==6241,"load packed game"):
		game.free()
		quit(1)
		return
	for i in 96:
		for frame in 6: await physics_frame
		for frame in 1200:
			if game.texture_stats().pending==0:break
			OS.delay_msec(1)
			await process_frame
		var s=game.texture_stats()
		if not check(s.errors==0 and s.pending==0 and s.resident==3 and s.bound==3 and s.denied==1,"demand at %d "%i+str(s)):break
		check(s.jobs.jobs_baked==3 and s.jobs.jobs_generated==0 and s.jobs.jobs_corrupt==0,"pack tiles only")
		check(s.peak_bytes==131064 and s.budget_bytes==133120 and s.peak_uploads==1,"frame limits")
		peak=maxi(peak,s.peak_bytes)
		peak_uploads=maxi(peak_uploads,s.peak_uploads)
		deferred+=s.denied
		baked+=s.jobs.jobs_baked
		bound+=s.bound
		for j in [0,1,8,9]:
			var id="gauge_%03d_%02d"%[i,j]
			var use_now=game.texture_stream.status(id)
			if j==9:
				check(use_now.is_empty(),"furthest due to budget")
			else:
				var spec=game.state.world.props[id].finish
				check(spec.seed==i and use_now.get("key")==Tile.key(spec,64),"zone-specific finish at "+id)
				visited[use_now.key]=true
		check(game.partition_stats().peak<=4 and not game.partition_error,"page cache bound")
		var service=game.texture_stream
		game.interact_id("gate_%03d"%i,"props")
		check(not service.stats().enabled and service.stats().resident_bytes==0,"release previous atlas")
	check(game.state.data.zone=="main" and visited.size()==288,"unique textures on complete return")
	var stats={"props":6241,"finished":6144,"tiles":384,"bound":bound,"deferred":deferred,"visited":visited.size(),
		"jobs_baked":baked,"peak_bytes":peak,"budget_bytes":133120,"peak_uploads":peak_uploads,"page_peak":game.partition_stats().peak,
		"checks":checks,"failures":failures}
	game.free()
	await process_frame
	print("TEXTURE_TOUR ",JSON.stringify(stats))
	quit(int(failures>0))
