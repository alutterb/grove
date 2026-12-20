extends SceneTree
## Reproducible CPU-only comparison. No models, rendering, or cell mounting.
## Each walker reverses direction at 08:01, inside a deferred update for many
## off-screen actors. Compare against ticking every walker every frame.
const Store = preload("res://addons/grove/workspace.gd")
const State = preload("res://runtime/state.gd")
const Simulation = preload("res://runtime/simulation.gd")
const COUNT = 2048
const ACTIVE = 64
const FRAMES = 180
const DT = 1.0 / 60.0
const SPEED = 3.75 # exact 1/16 m displacement per frame
const PLAYER = Vector2(-2, -40)
const MIB = 1048576.0

var checks = 0
var failures = 0

func _check(ok:bool, message:String):
	checks+=1
	if not ok:
		failures+=1
		push_error(message)

func _world()->Dictionary:
	var w = Store.blank()
	w.simulation={"start":479,"rate":1,"step":1,"streaming":{"enabled":true,"extent":1024}}
	w.spawn=[PLAYER.x,PLAYER.y]
	for i in COUNT:
		var x = floori(i/64.0)*32
		var z = i%64-31.5
		w.actors["walker_%d"%i]={"zone":"main","name":"Walker %d"%i,"pos":[x,z],"speed":SPEED,
			"schedule":[{"at":0,"zone":"main","pos":[x+12,z],"activity":"Outbound"},
				{"at":481,"zone":"main","pos":[x-12,z],"activity":"Return"}]}
	return w

func _run(w:Dictionary,active:int)->Dictionary:
	var near = {}
	var all = {}
	for id in w.actors:
		all[id]=true
		if near.size()<active: near[id]=true
	var baseline = OS.get_static_memory_usage()
	var start = Time.get_ticks_usec()
	var state = State.new()
	state.reset(w)
	var sim = Simulation.new()
	sim.setup(state)
	var setup = Time.get_ticks_usec()-start
	var samples = PackedInt64Array()
	var elapsed = 0
	var previous = 0
	var max_requests = 0
	var previous_far = 0
	var max_far = 0
	for frame in FRAMES:
		start=Time.get_ticks_usec()
		sim.tick(DT,near,PLAYER)
		var duration = Time.get_ticks_usec()-start
		samples.append(duration)
		elapsed+=duration
		var report = sim.stats()
		max_requests=maxi(max_requests,report.routes-previous)
		previous=report.routes
		max_far=maxi(max_far,report.far_updates-previous_far)
		previous_far=report.far_updates
		if frame==58 and active<COUNT:
			_check(report.far_updates==0,"No off-screen movement before a full coarse interval")
			_check(state.data.sim.actors.walker_64.pos==w.actors.walker_64.pos,"Off-screen position unchanged before first update")
			_check(state.data.sim.actors.walker_0.pos[0]>3.5,"Mounted actor moves immediately")
	var stats = sim.stats()
	samples.sort()
	var memory = OS.get_static_memory_usage()-baseline
	_check(stats.active==active and stats.inactive==COUNT-active,"Active and off-screen counts")
	_check(stats.ticks==FRAMES and stats.near_updates==FRAMES*active,"Per-frame accounting")
	_check(stats.navigation.queries==stats.routes and stats.routes<=2*COUNT,"At most two routes per actor in total")
	_check(max_requests<=Simulation.MAX_ROUTES and stats.deferred>0,"Bursts bounded per frame")
	_check(max_far<=Simulation.MAX_FAR_UPDATES,"Bounded regular off-screen updates per frame")
	_check(stats.blocked==0 and stats.limited==0 and stats.navigation.limited==0,"No failed requests or lost catch-up")
	_check(state.data.sim.minute==482,"Three game minutes elapsed")
	var pending = 0
	var delayed = 0
	for actor in state.data.sim.actors.values():
		if actor.pending>0: pending+=1
		if actor.pending>1.000001 or actor.activity!="Return": delayed+=1
	_check(delayed==0,"Every actor reverses on schedule with at most one coarse interval pending")
	_check(pending==0 if active==COUNT else pending>0,"Only off-screen actors retain elapsed time after the burst")
	# Mount everybody simultaneously. A single tick must consume the exact
	# unspent time, regardless of how many route requests were deferred.
	sim.tick(DT,all,PLAYER)
	_check(sim.stats().routes==2*COUNT,"Both routes planned for all actors after mounting")
	var errors = 0
	var expected = SPEED*(1.0-DT)
	for id in w.actors:
		var actor = state.data.sim.actors[id]
		var original = w.actors[id].pos
		if actor.pending!=0 or actor.pos[1]!=original[1] or absf(actor.pos[0]-original[0]-expected)>0.0005:
			errors+=1
	_check(errors==0,"All walkers reconcile to the analytic position, %d mismatches"%errors)
	_check(absf(sim.stats().travel-COUNT*SPEED*(3+DT))<0.01,"No elapsed motion dropped or duplicated")
	print("  %d active, %d coarse | setup %.1f ms, runtime +%.2f MiB | tick mean %.3f, p95 %.3f, max %.3f ms | near/far updates %d/%d, routes %d, deferred attempts %d, pending %d"%[
		active,COUNT-active,setup/1000.0,memory/MIB,elapsed/1000.0/FRAMES,samples[ceili(FRAMES*0.95)-1]/1000.0,
		samples[-1]/1000.0,stats.near_updates,stats.far_updates,stats.routes,stats.deferred,pending])
	return stats

func _initialize():
	var start = OS.get_static_memory_usage()
	var w = _world()
	var bytes = OS.get_static_memory_usage()-start
	_check(Store.Graph.errors(w).is_empty(),"Benchmark uses a valid world")
	print("Living benchmark | %d actors, %d ticks at 1/60 s, 1 s coarse step, straight paths, simulation only | Godot static memory, world +%.2f MiB"%[COUNT,FRAMES,bytes/MIB])
	var mixed = _run(w,ACTIVE)
	var full = _run(w,COUNT)
	_check(full.far_updates==0 and mixed.far_updates>0,"Inactive updates only in mixed run")
	_check(mixed.near_updates+mixed.far_updates<full.near_updates/3.0,"Coarse scheduling saves over two thirds of update attempts")
	print("Living benchmark: %d checks, %d failed"%[checks,failures])
	quit(1 if failures else 0)
