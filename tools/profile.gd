extends SceneTree
## Record real display intervals and Godot viewport timers along a streamed path.
## Invoke without --headless. See docs/PROFILE.md for capture and gate syntax.
const Game=preload("res://runtime/game.gd")
const Store=preload("res://addons/grove/workspace.gd")
const Brief=preload("res://addons/grove/brief.gd")
const Walkthrough=preload("res://tools/walkthrough.gd")
const TIMERS={
	"frame time":"frame_ms","cpu render time":"cpu_render_ms",
	"gpu render time":"gpu_render_ms","software render time":"software_render_ms"
}
const PEAKS={
	"memory":"static_mib","static memory":"static_mib","resident memory":"rss_mib",
	"render memory":"render_mib","mounted models":"mounted","pending models":"pending",
	"draw calls":"draw_calls","mounts per frame":"mounts","nodes":"nodes",
	"resident pages":"resident_pages","pinned props":"pinned_props","page cache":"page_cache_mib"
}
const MINIMUMS={
	"cell crossings":"crossings","meters traveled":"distance_m","meters travelled":"distance_m",
	"prefetch hits":"hits","evictions":"evictions","page hits":"page_hits",
	"page evictions":"page_evictions","page prefetch hits":"page_prefetch_hits"
}
const TOTALS=["hits","evictions","loads","stalls","worker_jobs"]
const PAGE_TOTALS=["page_reads","page_hits","page_evictions","page_prefetch_hits","page_worker_jobs","page_waits","page_demand_reads","page_prefetch_errors"]
const INT_PATTERN="([0-9]{1,8})"
const NUMBER="([0-9]{1,8}(?:\\.[0-9]{1,6})?)"
const MIB=1048576.0

static func _match(expr:String,text:String):
	return RegEx.create_from_string("^"+expr+"$").search(text)

static func request(text:String)->Dictionary:
	var config={"frames":180,"warmup":18,"gates":[],"motion":"sprint"}
	var seen={}
	if text.length()>4096: return {"error":"Keep the profile request under 4,096 characters."}
	for raw in text.to_lower().replace(". ","\n").split("\n"):
		var s=raw.strip_edges().trim_suffix(".")
		if not s: continue
		var key=""
		var gate={}
		var m=_match("measure "+INT_PATTERN+" frames",s)
		if m:
			key="frames"
			config.frames=int(m.get_string(1))
			if config.frames<30 or config.frames>7200: return {"error":"Measure between 30 and 7,200 frames."}
		if not key:
			m=_match("warm up for "+INT_PATTERN+" frames",s)
			if m:
				key="warmup"
				config.warmup=int(m.get_string(1))
				if config.warmup<12 or config.warmup>600: return {"error":"Warm up for 12 to 600 frames."}
		if not key and s in ["walk","sprint","stand still"]:
			key="motion"
			config.motion=s
		if not key:
			m=_match("keep (p50|p95|p99|max) ("+"|".join(TIMERS.keys())+") (under|at most) "+NUMBER+" ms",s)
			if m:
				key=TIMERS[m.get_string(2)]+"."+m.get_string(1)
				gate={"metric":key,"op":"<" if m.get_string(3)=="under" else "<=","limit":float(m.get_string(4))}
		if not key:
			m=_match("keep peak ("+"|".join(PEAKS.keys())+") (under|at most) "+NUMBER+"( mib)?",s)
			if m:
				var field:String=PEAKS[m.get_string(1)]
				if field.ends_with("_mib")!=(m.get_string(4)!=""): return {"error":"Use MiB for memory and no unit for counts."}
				key=field+".max"
				gate={"metric":key,"op":"<" if m.get_string(2)=="under" else "<=","limit":float(m.get_string(3))}
		if not key:
			m=_match("require "+INT_PATTERN+" ("+"|".join(MINIMUMS.keys())+")",s)
			if m:
				key=MINIMUMS[m.get_string(2)]
				gate={"metric":key,"op":">=","limit":int(m.get_string(1))}
		if not key:
			m=_match("require 1 (page hit|page eviction|page prefetch hit)",s)
			if m:
				key=MINIMUMS[m.get_string(1)+"s"]
				gate={"metric":key,"op":">=","limit":1}
		if not key:
			m=_match("allow "+INT_PATTERN+" (stalls|page reads|page waits|page prefetch errors)",s)
			if m:
				key=m.get_string(2).replace(" ","_")
				gate={"metric":key,"op":"<=","limit":int(m.get_string(1))}
		if not key: return {"error":"Unrecognized profile instruction “"+s+"”. See docs/PROFILE.md."}
		if seen.has(key): return {"error":"Duplicate setting for "+key+"."}
		seen[key]=true
		if gate: config.gates.append(gate)
	return config

static func evaluate(summary:Dictionary,gates:Array)->Dictionary:
	var verdicts=[]
	var passed=true
	for gate in gates:
		var path=gate.metric.split(".")
		var value=summary.get(path[0])
		if path.size()==2:
			value=value.get(path[1]) if value is Dictionary and value.get("samples",0)==summary.frames else null
		var status="unavailable"
		if value is int or value is float:
			var ok:bool
			match gate.op:
				"<": ok=value<gate.limit
				"<=": ok=value<=gate.limit
				">=": ok=value>=gate.limit
			status="pass" if ok else "miss"
		passed=passed and status=="pass"
		verdicts.append(gate.merged({"value":value,"status":status}))
	return {"checks":verdicts,"passed":passed if gates else null}

static func _percentile(sorted:Array,q:float):
	return sorted[maxi(0,ceili(sorted.size()*q)-1)]

static func summary(rows:Array,baseline:Dictionary)->Dictionary:
	var result={"frames":rows.size(),"crossings":0,"distance_m":0.0}
	if not rows: return result
	var last=baseline
	var sequence=true
	var elapsed_ms=0.0
	for row in rows:
		if row.cell_x!=last.cell_x or row.cell_z!=last.cell_z:
			result.crossings+=1
		result.distance_m+=Vector2(row.x,row.z).distance_to(Vector2(last.x,last.z))
		if row.rendered!=last.rendered+1: sequence=false
		elapsed_ms+=row.frame_ms
		last=row
	result.distance_m=snappedf(result.distance_m,0.001)
	result.consecutive_draws=sequence
	result.elapsed_ms=snappedf(elapsed_ms,0.001)
	result.physics_steps=last.physics-baseline.physics
	for key in TOTALS: result[key]=last[key]-baseline[key]
	for key in PAGE_TOTALS:
		if baseline.has(key) and last.has(key): result[key]=last[key]-baseline[key]
	for key in TIMERS.values()+PEAKS.values()+["unclassified_render_ms","visible_draws","primitives","textures_mib","buffers_mib","active_cells","prefetched"]:
		if key in result: continue
		if key in ["resident_pages","pinned_props","page_cache_mib"] and not baseline.has(key): continue
		var values=[]
		for row in rows:
			var value=row.get(key)
			if value!=null: values.append(value)
		values.sort()
		result[key]=null if values.is_empty() else {
			"samples":values.size(),"min":values.front(),"p50":_percentile(values,0.5),
			"p95":_percentile(values,0.95),"p99":_percentile(values,0.99),"max":values.back(),
			"mean":snappedf(float(values.reduce(func(a,b): return a+b,0.0))/values.size(),0.0001)}
	return result

# One reproducible streamed avenue. The brief goes through normal authoring,
# validation, collision, day lighting and prefetch code. No user file edits.
static func avenue()->String:
	var lines=PackedStringArray([
		'Call the game "Profile Avenue". Disable combat, inventory, journal and progression.',
		'Set the style of Main to oasis. Start in Main at (1, 4). Start the clock at 07:15.',
		'Enable streaming, daylight and navigation. Set cell size to 8 meters. Set world extent to 128 meters.',
		'Set active radius to 1 cell. Prefetch 3 rings. Load 4 models per frame.',
		'Add an actor named Guide at (-2, 0). Set Guide\'s speed to 2 meters per second.',
		'At 07:00 send Guide to Main at (-2, -80) to follow the lights.'
	])
	for i in 23:
		var z=10-i*4
		lines.append("Add a %s named Left %d at (-4, %d)." % [["tree","blue lantern","rock","tree"][i%4],i,z])
		lines.append("Add a %s named Right %d at (5, %d)." % [["gold lantern","tree","crate","blue lantern"][i%4],i,z])
		if i%3==0:
			lines.append("Add a fluted column named Post %d at (7, %d). Finish Post %d with %s."%[i,z-1,i,["weathered copper","jade marble","brass"][int(i/3.0)%3]])
	return "\n".join(lines)

static func adapter(name:String,kind:int,display:String)->String:
	if display=="headless" or name.is_empty(): return "unavailable"
	var lower=name.to_lower()
	for label in ["llvmpipe","softpipe","swrast","software","swiftshader","lavapipe","basic render"]:
		if lower.contains(label): return "software"
	if kind==RenderingDevice.DEVICE_TYPE_CPU: return "software"
	if kind==RenderingDevice.DEVICE_TYPE_VIRTUAL_GPU: return "virtual"
	if kind in [RenderingDevice.DEVICE_TYPE_INTEGRATED_GPU,RenderingDevice.DEVICE_TYPE_DISCRETE_GPU]: return "hardware"
	return "unclassified"

func _initialize(): call_deferred("_run")

func _key(code:Key,down:bool):
	var ev=InputEventKey.new()
	ev.keycode=code
	ev.physical_keycode=code
	ev.pressed=down
	Input.parse_input_event(ev)
	Input.flush_buffered_events()

func _motion(mode:String,down:bool):
	if mode=="sprint": _key(KEY_SHIFT,down)
	if mode!="stand still": _key(KEY_UP,down)

func _mib(count:int):
	return snappedf(count/MIB,0.001) if count>0 else null

func _rss():
	if OS.get_name()!="Linux": return null
	var f=FileAccess.open("/proc/self/status",FileAccess.READ)
	if not f: return null
	for i in 64:
		var line=f.get_line()
		if line.begins_with("VmRSS:"):
			return _mib(int(line.get_slice(":",1).strip_edges().get_slice(" ",0))*1024)
		if f.eof_reached(): break
	return null

func _sample(game,mode:String,wall_us:int)->Dictionary:
	var rid=root.get_viewport_rid()
	var row:Dictionary=game.stream_stats()
	var pages=game.partition_stats()
	if pages.enabled:
		row.resident_pages=pages.resident
		row.pinned_props=pages.pinned
		row.page_cache_mib=float(pages.bytes)/MIB
		row.page_cache_bytes=pages.bytes
		row.page_peak=pages.peak
		row.page_count=pages.pages
		for key in PAGE_TOTALS: row[key]=pages[key.trim_prefix("page_")]
	var cpu=RenderingServer.viewport_get_measured_render_time_cpu(rid)
	var pipeline=RenderingServer.viewport_get_measured_render_time_gpu(rid)
	row.merge({
		"frame_ms":wall_us/1000.0,"rendered":Engine.get_frames_drawn(),"physics":Engine.get_physics_frames(),
		"cpu_render_ms":snappedf(cpu,0.001) if cpu>0 else null,
		"gpu_render_ms":snappedf(pipeline,0.001) if pipeline>0 and mode=="hardware" else null,
		"software_render_ms":snappedf(pipeline,0.001) if pipeline>0 and mode=="software" else null,
		"unclassified_render_ms":snappedf(pipeline,0.001) if pipeline>0 and mode in ["virtual","unclassified"] else null,
		"static_mib":_mib(OS.get_static_memory_usage()),"rss_mib":_rss(),
		"render_mib":_mib(RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_VIDEO_MEM_USED)),
		"textures_mib":_mib(RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TEXTURE_MEM_USED)),
		"buffers_mib":_mib(RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_BUFFER_MEM_USED)),
		"draw_calls":RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME),
		"visible_draws":RenderingServer.viewport_get_render_info(rid,RenderingServer.VIEWPORT_RENDER_INFO_TYPE_VISIBLE,RenderingServer.VIEWPORT_RENDER_INFO_DRAW_CALLS_IN_FRAME),
		"primitives":RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME),
		"nodes":get_node_count(),"x":game.player.position.x,"z":game.player.position.z})
	return row

func _reject(reason:String):
	printerr("Profile stopped. "+reason)
	quit(2)

func _run():
	var args=OS.get_cmdline_user_args()
	var options={}
	for i in range(0,args.size(),2):
		if args[i] not in ["--request","--input","--report"] or i+1>=args.size() or options.has(args[i]):
			_reject("Choose --request, --input or --report with a value for each.")
			return
		options[args[i]]=args[i+1]
	var description=options.get("--request","Measure 180 frames. Warm up for 18 frames. Sprint.")
	var config=request(description)
	if config.has("error"):
		_reject(config.error)
		return
	var report_path=options.get("--report","")
	if options.has("--report") and (not report_path.ends_with(".json") or FileAccess.file_exists(report_path)):
		_reject("Choose a new JSON report path in an existing folder.")
		return
	var display=DisplayServer.get_name()
	var device=RenderingServer.get_video_adapter_name()
	var device_type=RenderingServer.get_video_adapter_type()
	var mode=adapter(device,device_type,display)
	if mode=="unavailable":
		_reject("A rendered viewport is required. Omit --headless and use a graphical display.")
		return
	var input=options.get("--input","")
	var body=avenue()
	if options.has("--input"):
		var source=FileAccess.open(input,FileAccess.READ)
		if not source or source.get_length()>16*1024*1024 or not (input.ends_with(".json") or input.ends_with(".brief.txt")):
			_reject("Choose a readable .json or .brief.txt design under 16 MiB.")
			return
		body=source.get_as_text()
	var design=Store.read_world(input) if input.ends_with(".json") else Brief.compile(body,Store.blank())
	if "error" in design:
		_reject(design.error)
		return
	if input.ends_with(".json") and design.revision!=body.sha256_text():
		_reject("Input changed between validation and capture.")
		return
	var world=design.world
	if not world.get("simulation",{}).get("streaming",{}).get("enabled",false):
		_reject("Enable streaming in this design.")
		return
	var staged=Walkthrough.stage_design(world)
	if staged.has("error"):
		_reject(staged.error)
		return
	var world_hash=Store.encode(world).sha256_text()
	var design_props=world.props.size()
	var design_actors=world.actors.size()
	var design_start=world.start
	var streaming=world.simulation.streaming
	var partition=world.get("partition",{})
	# Keep the planner's expanded copy out of the measured runtime.
	world={}
	design={}
	var game=Game.new()
	game._world_path=staged.path
	game.save_prefix=staged.folder+"/save_"
	RenderingServer.viewport_set_measure_render_time(root.get_viewport_rid(),true)
	var start_utc=Time.get_datetime_string_from_system(true)+"Z"
	var boot_us=Time.get_ticks_usec()
	root.add_child(game)
	if not game._active or game.panel!="":
		game.free()
		Walkthrough.release_design(staged.folder)
		_reject("Choose a ready-to-walk scene with no startup menu.")
		return
	var first_draw=0.0
	for frame in config.warmup:
		await RenderingServer.frame_post_draw
		if frame==0: first_draw=(Time.get_ticks_usec()-boot_us)*0.001
	var last=Time.get_ticks_usec()
	var baseline=_sample(game,mode,0)
	var rows=[]
	var counts=baseline.loads
	var controlled=true
	_motion(config.motion,true)
	for i in config.frames:
		await RenderingServer.frame_post_draw
		var now=Time.get_ticks_usec()
		var row=_sample(game,mode,now-last)
		row.mounts=row.loads-counts
		counts=row.loads
		rows.append(row)
		if game.panel!="" or game.state.data.zone!=design_start or game.partition_error: controlled=false
		last=now
	_motion(config.motion,false)
	await process_frame
	var metrics=summary(rows,baseline)
	var verdict=evaluate(metrics,config.gates)
	var report={
		"version":1,"start_utc":start_utc,"request":description,"config":config,
		"environment":{"engine":Engine.get_version_info().string,"platform":OS.get_name(),"processor":OS.get_processor_name(),
			"display":display,"device":device,"vendor":RenderingServer.get_video_adapter_vendor(),"adapter":mode,
			"adapter_type":device_type,"api":RenderingServer.get_video_adapter_api_version(),
			"driver":RenderingServer.get_current_rendering_driver_name(),"method":RenderingServer.get_current_rendering_method(),
			"viewport_px":[root.size.x,root.size.y],"scale_3d":root.scaling_3d_scale,"msaa":root.msaa_3d,
			"vsync":DisplayServer.window_get_vsync_mode(),"ticks_per_second":Engine.physics_ticks_per_second},
		"route":{"input":input.get_file() if input else "Profile Avenue","source_sha256":body.sha256_text(),
			"world_sha256":world_hash,"profiler_sha256":FileAccess.get_sha256("res://tools/profile.gd"),"props":design_props,"actors":design_actors,
			"streaming":streaming,"boot_to_first_draw_ms":first_draw},
		"summary":metrics,"gates":verdict,"baseline":baseline,"trace":rows}
	if baseline.has("resident_pages"): report.route.partition=partition
	var valid=metrics.consecutive_draws and metrics.draw_calls.min>0 and metrics.primitives.min>0 and metrics.visible_draws.min>0 and controlled
	# Let mixer voices detach after the last footstep. Fixed-FPS mode can
	# otherwise tear down a scene before a single audio buffer has elapsed.
	for player in game.find_children("*","AudioStreamPlayer",true,false): player.stop()
	game.free()
	RenderingServer.viewport_set_measure_render_time(root.get_viewport_rid(),false)
	for i in 12:
		OS.delay_msec(10)
		await process_frame
	if not Walkthrough.release_design(staged.folder):
		_reject("Could not remove the private test folder.")
		return
	if not valid:
		_reject("Capture lost consecutive draws, visible geometry or player control.")
		return
	var data=JSON.stringify(report,"  ",true,false)
	if report_path:
		var out=FileAccess.open(report_path,FileAccess.WRITE)
		if not out:
			_reject("Could not create report.")
			return
		out.store_line(data)
		out.flush()
		if out.get_error()!=OK:
			_reject("Could not finish report.")
			return
		out.close()
		print("Profile · ",mode," · ",metrics.frames," frames · p95 ",metrics.frame_ms.p95," ms · ",metrics.distance_m," meters · ",metrics.crossings," crossings")
		print(JSON.stringify(verdict))
	else:
		print(data)
	quit(1 if verdict.passed==false else 0)
