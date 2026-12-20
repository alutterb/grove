extends "res://tools/walkthrough.gd"
## Drive a repeating route in one continuing game, with actual save and reload.
## A duration is measured from the host clock. A lap count has no duration claim.
const HELP='Try "For 3 laps repeat talk to Pia, choose 1, use main_to_summit, use Beacon, use summit_to_main. Reload every 2 actions."'
var restores=0

static func parse_route(w:Dictionary,request:String)->Dictionary:
	var pattern=r"(?i)^for ([0-9]{1,5}) (laps?|hours?|minutes?) repeat (.+?)\. reload every ([0-9]{1,3}) actions?\.?$"
	var m=RegEx.create_from_string(pattern).search(request.strip_edges())
	if not m: return {"error":HELP}
	var n=int(m.get_string(1))
	var units=m.get_string(2).to_lower()
	var cycle=int(m.get_string(4))
	var laps=n if units.begins_with("lap") else 0
	var duration=0 if laps else n*(3600 if units.begins_with("hour") else 60)
	if not n or laps>10000 or duration>86400 or cycle<1: return {"error":"Use 1–10,000 laps or up to 24 hours. Specify a positive reload interval."}
	var actions=[]
	for phrase in m.get_string(3).split(","):
		var s=phrase.strip_edges().to_lower()
		if s.begins_with("choose "):
			var label=s.trim_prefix("choose ")
			if not label.is_valid_int() or int(label) not in range(1,10): return {"error":"Choose a visible number from 1 through 9."}
			actions.append({"kind":"choice","id":int(label)})
			continue
		if not (s.begins_with("use ") or s.begins_with("talk to ")): return {"error":HELP}
		var table="props" if s.begins_with("use ") else "actors"
		var id=s.trim_prefix("use ") if table=="props" else s.trim_prefix("talk to ")
		var matches=[]
		for key in w[table]:
			if key==id or w[table][key].name.to_lower()==id: matches.append(key)
		if matches.size()!=1: return {"error":"Use one unique name or ID for "+id+"."}
		var obj=w[table][matches[0]]
		if table=="props" and obj.kind=="pickup": return {"error":"A collected pickup cannot repeat."}
		actions.append({"kind":"prop" if table=="props" else "talk_to","id":matches[0]})
	if actions.size()>64 or not actions: return {"error":"Choose 1–64 actions per lap."}
	return {"actions":actions,"laps":laps,"seconds":duration,"interval":cycle}

func _restore():
	var path=scratch+"/check.json"
	var err=game.quicksave(path)
	if err: failure=err;return
	var expected=game.state.data.duplicate(true)
	err=game.quickload(path)
	if err: failure=err;return
	# Mutable gameplay values must survive each restore. Compare coordinates as
	# Godot vectors because the JSON parser may promote ints to floats.
	var actual=game.state.data.duplicate(true)
	for point in [expected,actual]: point.pos=Vector2(point.pos[0],point.pos[1])
	if expected.has("sim"):
		for id in expected.sim.actors:
			if not actual.sim.actors.has(id): failure="Lost actor "+id;return
			for state in [expected,actual]:
				var a=state.sim.actors[id]
				a.pos=Vector2(a.pos[0],a.pos[1])
	# Compare numeric timers within JSON roundoff.
	if not _matches(expected,actual):
		failure="State mismatch on reload"
		return
	restores+=1
	for i in 4: await _tick()

func _matches(a,b)->bool:
	if a is Dictionary:
		if not b is Dictionary or a.size()!=b.size(): return false
		for key in a:
			if not b.has(key) or not _matches(a[key],b[key]): return false
		return true
	if a is Array:
		if not b is Array or a.size()!=b.size(): return false
		for i in a.size():
			if not _matches(a[i],b[i]): return false
		return true
	if (a is int or a is float) and (b is int or b is float): return absf(float(a)-float(b))<1e-8
	if typeof(a)!=typeof(b): return false
	return a==b

func trial(w:Dictionary,request:String,output=null)->Dictionary:
	var task=parse_route(w,request)
	if task.has("error"): return task
	var validation=Store.verify(w)
	if validation.has("error"): return validation
	if Builds.enabled(w): return {"error":"For repeating journeys choose a world without a build picker."}
	extent=Settings.extent(w)
	budget=7200
	ticks=0
	meters=0.0
	restores=0
	failure=_spawn(w)
	var start=Time.get_ticks_usec()
	var laps=0
	var count=0
	var peak=0
	var regions={}
	var recent=[]
	var elapsed=0.0
	var frames=Engine.get_frames_drawn()
	for i in 6: await _tick()
	while not failure:
		legs=0
		trace.clear()
		recent=[]
		for action in task.actions:
			budget=ticks+7200
			if game.panel=="note": await _tap(KEY_ESCAPE)
			var from=game.state.data.zone
			regions[from]=true
			var record={"action":action,"before":_record()}
			if action.kind=="choice":
				if game.panel!="dialogue" or game.hud.choice_indices.size()<action.id: failure="No visible response "+str(action.id)
				else:
					var expected=game.hud.choice_indices[action.id-1]
					await _act({"kind":"choose","id":expected})
			else: await _act(action)
			record.after=_record()
			recent.append(record)
			if failure: break
			if action.kind=="prop" and w.props[action.id].kind=="portal" and game.state.data.zone!=w.props[action.id].to:
				failure="Failed passage via "+action.id
				break
			count+=1
			if count%task.interval==0: await _restore()
			if failure: break
		elapsed=(Time.get_ticks_usec()-start)/1000000.0
		if failure: break
		laps+=1
		peak=maxi(peak,OS.get_static_memory_usage())
		if output:
			output.store_line(JSON.stringify({"lap":laps,"seconds":elapsed,"reloads":restores,"steps":count,"ticks":ticks,"meters":meters,"static_bytes":OS.get_static_memory_usage(),"frames":Engine.get_frames_drawn()-frames}))
			output.flush()
			if output.get_error()!=OK: failure="Could not update report.";break
		if laps>=task.laps and elapsed>=task.seconds: break
	var pages=game.partition_stats() if game and w.has("partition") else {}
	_shutdown()
	for i in 12:
		OS.delay_msec(10)
		await process_frame
	var result={"passed":not failure,"reason":failure,"request":request,"laps":laps,"actions":count,"reloads":restores,"meters":meters,"ticks":ticks,"regions":regions.keys(),"wall_seconds":elapsed,"static_peak_bytes":peak,"drawn_frames":Engine.get_frames_drawn()-frames,"device":RenderingServer.get_video_adapter_name(),"last_lap":recent,"last_inputs":trace if failure else [],"hash":Store.encode(w).sha256_text()}
	if pages: result.partition=pages
	return result

func _run():
	var args=OS.get_cmdline_user_args()
	if args.size()!=3 or not args[2].ends_with(".jsonl") or FileAccess.file_exists(args[2]):
		printerr("Pass a world, a quoted route and a new .jsonl report path. "+HELP)
		quit(1)
		return
	var source=_read(args[0])
	if "error" in source: printerr(source.error);quit(1);return
	var spec=parse_route(source.world,args[1])
	if spec.has("error"): printerr(spec.error);quit(1);return
	var f=FileAccess.open(args[2],FileAccess.WRITE)
	if not f: printerr("Unable to create report.");quit(1);return
	f.store_line(JSON.stringify({"engine":Engine.get_version_info().string,"request":args[1],"world":Store.encode(source.world).sha256_text(),"display":DisplayServer.get_name()}))
	f.flush()
	var result=await trial(source.world,args[1],f)
	f.store_line(JSON.stringify(result))
	f.close()
	print(JSON.stringify(result))
	quit(0 if result.get("passed",false) else 1)
