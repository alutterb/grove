extends SceneTree
## Tests profile parsing and measurement arithmetic on known values. The
## separate display run is the only source of rendering evidence.
const Profile=preload("res://tools/profile.gd")
const Brief=preload("res://addons/grove/brief.gd")
const Store=preload("res://addons/grove/workspace.gd")
var checks=0
var failures=0

func check(ok:bool,label:String):
	checks+=1
	if not ok:
		printerr("FAILED ",label)
		failures+=1

func _init():
	var raw="""Measure 180 frames. Warm up for 18 frames. Sprint.
Keep p95 frame time at most 16.67 ms. Keep p95 CPU render time at most 12 ms.
Keep p95 GPU render time at most 12 ms. Keep peak static memory under 256 MiB.
Keep peak resident memory under 1024 MiB. Keep peak render memory under 256 MiB.
Keep peak mounts per frame at most 4. Allow 0 stalls. Require 8 cell crossings.
Require 70 meters traveled. Require 24 prefetch hits."""
	var spec=Profile.request(raw)
	check(spec.get("frames")==180 and spec.get("warmup")==18 and spec.get("motion")=="sprint","Recognize route controls")
	check(spec.get("gates",[]).size()==11,"All requested gates")
	check(spec.gates[0]=={"metric":"frame_ms.p95","op":"<=","limit":16.67},"Decimal and percentile")
	check(spec.gates[2].metric=="gpu_render_ms.p95","CPU/GPU distinction")
	for s in ["Measure 1 frames","Measure 9000 frames","Warm up for 2 frames","Allow -1 stalls","Require 2.5 cell crossings","Keep p70 frame time under 16 ms","Keep p99 frame time under NaN ms","Keep peak resident memory under 23","Keep peak nodes under 5 MiB","Keep peak memory under 500 MB","Measure 50 frames. Measure 90 frames.","Walk. Stand still.","Require 12 goats","Skip missing GPU values.", "Allow 0 stalls. Allow 3 stalls."]:
		check(Profile.request(s).has("error"),"Refuse "+s)
	for s in ["Walk","Stand still","Keep p99 software render time under 200 ms","Keep max frame time at most 10 ms","Keep peak mounted models under 15","Keep peak pending models under 3","Keep peak draw calls at most 220","Keep peak nodes under 800","Require 8 evictions"]:
		check(not Profile.request(s).has("error"),"Parse "+s)
	var baseline={"frame_ms":0.0,"rendered":20,"physics":80,"x":0,"z":0,"cell_x":0,"cell_z":0,"stalls":1,"worker_jobs":2,"loads":10,"evictions":4,"hits":1}
	var rows=[]
	for i in range(1,101):
		var row=baseline.duplicate()
		row.frame_ms=i
		row.rendered+=i
		row.physics+=i*4
		row.x=i*3
		row.z=i*4
		row.cell_x=floori(i/10.0)
		row.loads+=i
		row.hits+=i
		row.evictions+=i
		row.static_mib=100+i
		row.gpu_render_ms=null
		row.software_render_ms=i*0.5
		row.cpu_render_ms=null if i==20 else 1
		rows.append(row)
	var m=Profile.summary(rows,baseline)
	check(m.frame_ms.p50==50 and m.frame_ms.p95==95 and m.frame_ms.p99==99 and m.frame_ms.max==100,"Nearest rank")
	check(is_equal_approx(m.frame_ms.mean,50.5) and is_equal_approx(m.elapsed_ms,5050),"Elapsed time and mean")
	check(m.consecutive_draws and m.physics_steps==400 and m.frames==100,"Physics and draws counted independently")
	check(is_equal_approx(m.distance_m,500.0) and m.crossings==10,"Path distance and crossings")
	check(m.hits==100 and m.evictions==100 and m.loads==100 and m.stalls==0,"Ignore pre-measurement totals")
	check(m.cpu_render_ms.samples==99 and m.gpu_render_ms==null,"Missing measurement remains unknown")
	var pass_spec=Profile.request("Keep p95 frame time at most 95 ms. Keep peak memory under 201 MiB. Require 10 cell crossings. Allow 0 stalls. Require 500 meters traveled.")
	var good=Profile.evaluate(m,pass_spec.gates)
	check(good.passed and good.checks.size()==5,"Inclusive bounds permit equality")
	var miss_spec=Profile.request("Keep p95 frame time under 95 ms. Keep p95 GPU render time under 800 ms. Keep p95 CPU render time under 800 ms. Keep p95 software render time under 800 ms.")
	var bad=Profile.evaluate(m,miss_spec.gates)
	check(bad.passed==false and bad.checks[0].status=="miss","Strict bound")
	check(bad.checks[1].status=="unavailable" and bad.checks[1].value==null,"No fake GPU pass")
	check(bad.checks[2].status=="unavailable" and bad.checks[3].status=="pass","Partial timer coverage cannot pass")
	check(Profile.evaluate(m,[]).passed==null,"No thresholds means ungraded")
	rows[33].rendered+=1
	check(not Profile.summary(rows,baseline).consecutive_draws,"Dropped sample invalidates capture")
	for name in ["llvmpipe (LLVM 19.1.7)", "SwiftShader","Mesa lavapipe","Microsoft Basic Render Driver","softpipe"]:
		check(Profile.adapter(name,RenderingDevice.DEVICE_TYPE_OTHER,"X11")=="software","Recognize "+name)
	check(Profile.adapter("Mock",RenderingDevice.DEVICE_TYPE_DISCRETE_GPU,"headless")=="unavailable","Headless never qualifies")
	check(Profile.adapter("Mock",RenderingDevice.DEVICE_TYPE_INTEGRATED_GPU,"X11")=="hardware","Positive hardware ID")
	check(Profile.adapter("Mock",RenderingDevice.DEVICE_TYPE_VIRTUAL_GPU,"X11")=="virtual","Virtual device is distinct")
	check(Profile.adapter("Mock",RenderingDevice.DEVICE_TYPE_OTHER,"X11")=="unclassified","Unknown driver cannot qualify as hardware")
	var source=Brief.compile(Profile.avenue(),Store.blank())
	check(source.has("world"),"Route compiles. "+source.get("error",""))
	if source.has("world"):
		check(source.world.props.size()==54 and source.world.actors.size()==1,"Known workload")
		check(source.world.simulation.streaming.enabled and source.world.simulation.streaming.budget==4,"Streamed frame budget")
		check(true not in source.world.modules.values(),"No RPG dependency")
		check(not Store.verify(source.world).has("error"),"Valid world")
	_audit_capture()
	print("Profile math and controls · %d checks, %d failures · no headless timing claims"%[checks,failures])
	quit(int(failures>0))

func _audit_capture():
	var path="res://docs/measurements/avenue-llvmpipe.json"
	var raw=FileAccess.get_file_as_string(path)
	var record=JSON.parse_string(raw)
	check(record is Dictionary and record.get("version")==1,"Recorded graphical trial is present")
	if not record is Dictionary: return
	var route=record.get("route",{})
	# Retain the exact profiler used by this earlier measurement. The current
	# profiler also handles partitioned worlds and must reproduce its summaries.
	check(route.get("profiler_sha256")==FileAccess.get_sha256("res://docs/history/CP05C/profile.gd.txt"),"Capture matches archived profiler")
	check(route.get("source_sha256")==Profile.avenue().sha256_text(),"Capture uses shipped route")
	var cfg=Profile.request(record.request)
	check("error" not in cfg and cfg.frames==180 and cfg.warmup==18 and cfg.motion=="sprint","Replay recorded request")
	check(record.trace is Array and record.trace.size()==cfg.frames,"Trace length agrees with the request")
	check(Profile.adapter(record.environment.device,record.environment.adapter_type,record.environment.display)=="software" and record.environment.adapter=="software","Software trial accurately classified")
	var last=record.baseline
	for row in record.trace:
		var ok=row.rendered==last.rendered+1 and row.physics==last.physics+4
		ok=ok and row.frame_ms>0 and row.gpu_render_ms==null and row.cpu_render_ms>0 and row.software_render_ms>0
		ok=ok and row.visible_draws>0 and row.draw_calls>0 and row.primitives>0 and row.static_mib>0 and row.rss_mib>0
		ok=ok and row.mounts==row.loads-last.loads and row.mounts<=route.streaming.budget and row.mounts>=0
		ok=ok and row.mounted==last.mounted+row.mounts-(row.evictions-last.evictions)
		for key in Profile.TOTALS:
			ok=ok and row[key]>=last[key]
		if not ok:
			check(false,"Trace counters diverged at draw "+str(row.rendered))
			return
		last=row
	check(true,"All 180 raw frame rows consistent")
	var actual=Profile.summary(record.trace,record.baseline)
	var same=true
	for k in actual:
		var observed=actual[k]
		if observed is Dictionary:
			for metric in observed:
				if not is_equal_approx(observed[metric],record.summary[k][metric]): same=false
		elif observed is float or observed is int:
			if not is_equal_approx(observed,record.summary[k]): same=false
		elif observed!=record.summary[k]: same=false
	check(same and actual.size()==record.summary.size(),"Recompute all timing, memory and streaming summaries")
	var result=Profile.evaluate(actual,cfg.gates)
	check(result.checks.size()==11 and result.checks.size()==record.gates.checks.size(),"All recorded gates")
	var counts={"pass":0,"miss":0,"unavailable":0}
	var consistent=true
	for i in result.checks.size():
		var a=result.checks[i]
		var b=record.gates.checks[i]
		counts[a.status]+=1
		if a.metric!=b.metric or a.op!=b.op or a.limit!=b.limit or a.status!=b.status: consistent=false
		if a.value==null:
			if b.value!=null: consistent=false
		elif not is_equal_approx(a.value,b.value): consistent=false
	check(consistent and result.passed==record.gates.passed,"Gate scores match the measurements")
	check(counts["pass"]==8 and counts.miss==2 and counts.unavailable==1 and not result.passed,"Preserve failed timing targets and unavailable GPU")
	check(actual.distance_m>70 and actual.crossings==9 and actual.hits==27 and actual.stalls==0,"Streamed route satisfied continuity gates")
	print("Audited %d rendered frames · software rendering · p95 %.3f ms · 8 passed, 2 missed, 1 unavailable"%[actual.frames,actual.frame_ms.p95])
