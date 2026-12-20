extends SceneTree
## Verify an abstract Grove objective in the actual player controller.
## Game state is observed only. Every move, look and action is keyboard input.
const Game=preload("res://runtime/game.gd")
const Store=preload("res://addons/grove/workspace.gd")
const Brief=preload("res://addons/grove/brief.gd")
const Explorer=preload("res://addons/grove/explorer.gd")
const Builds=preload("res://runtime/builds.gd")
const Settings=preload("res://runtime/settings.gd")
const Terrain=preload("res://runtime/terrain.gd")
const GRID=0.5
const MAX_NODES=12000
const MAX_LEGS=160
const MAX_ACTIONS=80
const HZ=60
const STEPS=[Vector2i.UP,Vector2i.LEFT,Vector2i.RIGHT,Vector2i.DOWN]
const USAGE='Use WORLD.json|DESIGN.brief.txt or --seed N, then "Complete Finish within 60 seconds" and optional --report NEW.json. Replay with --replay RESULT.json [WORLD].'
var game
var scratch=""
var ticks=0
var budget=0
var failure=""
var pressed={}
var trace=[]
var events=[]
var meters=0.0
var searches=0
var probes=0
var legs=0
var turns=0
var extent=45.0
var query:PhysicsShapeQueryParameters3D
var space:PhysicsDirectSpaceState3D

func _initialize(): call_deferred("_run")

# The navigator has no knowledge of the layout generator. It reads only
# the intended target and what the running game's physics world exposes.
static func generate(number:int)->Dictionary:
	var rng=RandomNumberGenerator.new()
	rng.seed=number
	var w=Store.blank()
	w.title="Survey "+str(number)
	w.spawn=[rng.randi_range(-2,2),10]
	w.modules={"inventory":false,"progression":false,"journal":false,"combat":false}
	for n in 3:
		var x=rng.randi_range(-2,2)
		var z=5-6*n
		var yaw=rng.randi_range(-18,18)
		var scale_factor=rng.randf_range(1.55,2.55)
		w.props["divider_"+str(n)]={"name":"Partition "+str(n),"kind":"wall","zone":"main","pos":[x,z],"scale":scale_factor,"yaw":yaw}
		for side in [-1,1]:
			var id="crate_%d_%s"%[n,"west" if side<0 else "east"]
			w.props[id]={"name":id.capitalize(),"kind":"crate","zone":"main","pos":[x+side*rng.randi_range(4,7),z+2.5],"yaw":rng.randi_range(-70,70)}
	w.props.beacon={"name":"Beacon","kind":"console","zone":"main","pos":[rng.randi_range(-2,2),-13]}
	w.goals={"finish":{"name":"Finish","steps":[{"on":"interact","target":"beacon","label":"Activate the beacon"}]}}
	return w

static func parse_instruction(w:Dictionary,instruction:String)->Dictionary:
	var m=RegEx.create_from_string("(?i)^(?:complete|test|reach|play through) (?:the )?(?:goal |stage )?(.+?)(?: within ([0-9]+) seconds?)?\\.?$").search(instruction.strip_edges())
	if not m: return {"error":USAGE}
	var key=m.get_string(1).to_lower().strip_edges()
	var n=int(m.get_string(2)) if m.get_string(2) else 60
	if n<1 or n>120: return {"error":"Choose a duration from 1 to 120 seconds."}
	var matches=[]
	for id in w.get("goals",{}):
		if key in [id,"goal."+id,w.goals[id].name.to_lower()]: matches.append("goal."+id)
	for id in w.quests:
		for stage in w.quests[id].stages:
			if key==id+"."+stage: matches.append(key)
	if matches.size()!=1: return {"error":"Name a unique goal, goal.ID or QUEST.STAGE."}
	return {"objective":matches[0],"seconds":n}

func _feet()->Vector2:
	return Vector2(game.player.position.x,game.player.position.z)

func _key(code:Key,down:bool):
	if pressed.has(code)==down or (down and failure): return
	if down: pressed[code]=true
	else: pressed.erase(code)
	trace.append([ticks,int(code),int(down)])
	var ev=InputEventKey.new()
	ev.keycode=code
	ev.physical_keycode=code
	ev.pressed=down
	Input.parse_input_event(ev)
	Input.flush_buffered_events()

func _release():
	for key in pressed.keys(): _key(key,false)

func _tick():
	if failure: return
	if ticks>=budget:
		failure="Time budget exhausted"
		return
	var before=_feet()
	var zone=game.state.data.zone
	await physics_frame
	ticks+=1
	if game.partition_error:
		failure=game.partition_error
		return
	if game.panel=="death":
		failure="Player defeated"
	if game.state.data.zone==zone:
		var d=before.distance_to(_feet())
		meters+=d
		if d>0.09 and not pressed.has(KEY_E) and not failure: failure="Unexpected movement discontinuity"

func _tap(k:Key):
	_key(k,true)
	await _tick()
	_key(k,false)
	await _tick()

func _turn(point:Vector2,aim_height:float):
	if failure: return
	var ray=point-_feet()
	var heading=atan2(-ray.x,-ray.y)
	var pitch=atan2(aim_height+game.ground(point)-game.camera.global_position.y,maxf(0.01,ray.length()))
	var dx=roundi(angle_difference(game._heading,heading)*30.0)
	var dy=roundi((clampf(pitch,-1.29,1.29)-game._pitch)*48.0)
	var horizontal=KEY_LEFT if dx>0 else KEY_RIGHT
	var vertical=KEY_PAGEUP if dy>0 else KEY_PAGEDOWN
	if dx: _key(horizontal,true)
	if dy: _key(vertical,true)
	turns+=absi(dx)
	for i in maxi(absi(dx),absi(dy)):
		await _tick()
		if failure: break
		if i+1==absi(dx): _key(horizontal,false)
		if i+1==absi(dy): _key(vertical,false)
	_release()
	await _tick()

func _drive(point:Vector2):
	await _turn(point,Game.EYE)
	if failure: return
	_key(KEY_UP,true)
	var stagnant=0
	var previous=_feet()
	for frame in 170:
		var gap=point-_feet()
		if gap.length()<0.21 or failure or stagnant>12: break
		# Correct keyboard quantization on long approaches.
		var delta=angle_difference(game._heading,atan2(-gap.x,-gap.y))
		_key(KEY_LEFT,delta>0.019)
		_key(KEY_RIGHT,delta< -0.019)
		await _tick()
		stagnant=stagnant+1 if previous.distance_to(_feet())<0.004 else 0
		previous=_feet()
	_release()
	for i in 9: await _tick()
	if not failure and not game.player.is_on_floor(): failure="Lost ground contact"

func _point(p:Vector2,y:float)->Vector3:
	return Vector3(p.x,y+game.ground(p),p.y)

# Lift the capsule just enough to clear the tangent plane on an incline.
# A horizontal sweep above a single endpoint would cut through a crest.
func _probe_center(p:Vector2)->Vector3:
	if not game._landscape.has("terrain"): return _point(p,0.935)
	var normal=Terrain.normal(game._landscape,p,extent)
	if normal.y+0.0001<cos(game.player.floor_max_angle): return Vector3.INF
	return _point(p,0.955+0.43*(1.0/normal.y-1.0))

func _clear(p:Vector2)->bool:
	if maxf(absf(p.x),absf(p.y))>extent-0.34: return false
	probes+=1
	var center=_probe_center(p)
	if not center.is_finite(): return false
	query.transform=Transform3D(Basis.IDENTITY,center)
	query.motion=Vector3.ZERO
	return space.intersect_shape(query,1).is_empty()

func _sweep(a:Vector2,b:Vector2)->bool:
	var steps=maxi(1,ceili(a.distance_to(b)/0.35)) if game._landscape.has("terrain") else 1
	var previous=_probe_center(a)
	if not previous.is_finite(): return false
	for i in range(1,steps+1):
		var next=_probe_center(a.lerp(b,float(i)/steps))
		if not next.is_finite(): return false
		query.transform=Transform3D(Basis.IDENTITY,previous)
		query.motion=next-previous
		probes+=1
		var free=space.cast_motion(query)
		if free.size()!=2 or free[0]<=0.9999: return false
		previous=next
	return true

func _visible(p:Vector2,target:Vector2,model,aim:float)->bool:
	# Reserve margin under the game's reach threshold for braking and bob.
	var distance=p.distance_to(target)
	if distance<0.72 or distance>3.42 or _point(p,0).distance_to(_point(target,0))>3.42: return false
	if not model: return true # Aim for the unloaded location, then replan.
	var eye=_point(p,Game.EYE)
	return game._sight(eye,_point(target,aim),model) and game._sight(eye,_point(target,1.1),model)

func _route(target:Vector2,model,aim:float)->Array:
	# Breadth-first search on an egocentric half-meter lattice. Clearance is
	# tested against live physics bodies, including rotated solids and actors.
	# A second, continuous capsule sweep shortens the path to one safe stride.
	searches+=1
	var origin=_feet()
	var low=Vector2(minf(origin.x,target.x),minf(origin.y,target.y))-Vector2.ONE*13.0
	var high=Vector2(maxf(origin.x,target.x),maxf(origin.y,target.y))+Vector2.ONE*13.0
	var queue=[Vector2i.ZERO]
	var links={Vector2i.ZERO:Vector2i.ZERO}
	var seen={Vector2i.ZERO:true}
	var head=0
	while head<queue.size() and head<MAX_NODES:
		var cursor:Vector2i=queue[head]
		head+=1
		var pos=origin+Vector2(cursor)*GRID
		if _visible(pos,target,model,aim):
			if cursor==Vector2i.ZERO: return []
			while cursor!=Vector2i.ZERO:
				var endpoint=origin+Vector2(cursor)*GRID
				if origin.distance_to(endpoint)<=7.0 and _sweep(origin,endpoint):
					return [endpoint]
				cursor=links[cursor]
			failure="No safe first segment"
			return []
		for step in STEPS:
			var next:Vector2i=cursor+step
			if seen.has(next): continue
			seen[next]=true
			var p=origin+Vector2(next)*GRID
			if p.x<low.x or p.x>high.x or p.y<low.y or p.y>high.y or not _clear(p): continue
			# A clear point beyond a corner may still require another approach.
			if not _sweep(pos,p):
				seen.erase(next)
				continue
			queue.append(next)
			links[next]=cursor
	failure="Search budget exhausted" if head>=MAX_NODES else "No physical route to a visible interaction point"
	return []

func _approach(table:String,id:String):
	var def=game.state.world[table][id]
	var aim=1.35 if table=="actors" else game._prop_aim(def)
	var retries=0
	var stalls=0
	while not failure:
		if game.panel!="":
			failure="A panel prevents movement"
			return
		var zone=game.state.data.zone
		var record=game.state.data.sim.actors[id] if table=="actors" and game.state.data.has("sim") else def
		if record.zone!=zone:
			failure="Target moved to another zone"
			return
		var node=game.get(table).get(id)
		var target=Vector2(record.pos[0],record.pos[1])
		if node: target=Vector2(node.position.x,node.position.z)
		var plan=_route(target,node,aim)
		if failure: return
		if plan.is_empty():
			if not node:
				retries+=1
				if retries>=12: failure="Target did not stream in"
				await _tick()
				continue
			await _turn(target,aim)
			if failure: return
			if game.target_id==id and game.target_table==table:
				await _tap(KEY_E)
				return
			retries+=1
			if retries>=4: failure="Could not isolate visible target"
			continue
		if legs>=MAX_LEGS:
			failure="Movement segment budget exhausted"
			return
		var start=_feet()
		legs+=1
		await _drive(plan[0])
		stalls=stalls+1 if start.distance_to(_feet())<0.1 else 0
		if stalls>=3 and not failure: failure="Repeatedly obstructed while moving"

func _act(action:Dictionary):
	if game.panel in ["note","exchange"]: await _tap(KEY_ESCAPE)
	if failure: return
	var id=action.id
	match action.kind:
		"deal":
			var deal = id.split("|")
			var ref = deal[0].split(".")
			await _approach(ref[0],ref[1])
			if failure: return
			if game.panel=="dialogue": await _tap(KEY_T)
			if game.panel=="exchange":
				for index in mini(9,game.hud.deals.size()):
					var row = game.hud.deals[index]
					if row.action==deal[1]:
						if row.reason: failure=row.reason
						else: await _tap(KEY_1+index)
						return
			failure="Transaction unavailable via keyboard"
		"wait":
			var nearest = ""
			for name in game.state.data.get("timers",{}):
				var clock = game.state.data.timers[name]
				if clock.phase=="active" and (not nearest or clock.remaining<game.state.data.timers[nearest].remaining):
					nearest=name
			if nearest:
				while not failure and game.state.data.timers[nearest].phase=="active": await _tick()
		"prop","talk_to":
			await _approach("actors" if action.kind=="talk_to" else "props",id)
		"build","choose":
			var index=-1
			if action.kind=="build" and game.panel=="build":
				index=Builds.ids(game.state.world).find(id)
			if action.kind=="choose" and game.panel=="dialogue":
				index=game.hud.choice_indices.find(int(id))
			if index<0 or index>8:
				failure="Requested choice is unavailable via the keyboard"
				return
			await _tap(KEY_1+index)
		"begin":
			if game.panel!="dialogue": failure="Expected a conversation"
			else: await _tap(KEY_ESCAPE)
		_:
			failure="Unsupported action "+action.kind

func _record()->Dictionary:
	return {"tick":ticks,"zone":game.state.data.zone,"x":snappedf(_feet().x,0.01),"z":snappedf(_feet().y,0.01),"panel":game.panel,"target":game.target_id}

func _reached(objective:String)->bool:
	var split=objective.split(".",true,1)
	var d=game.state.data
	if split[0]=="goal":
		return d.get("goals",{}).get(split[1],0)==game.state.world.goals[split[1]].steps.size()
	return d.quests.get(split[0],"")==split[1]

static func load_design(path:String)->Dictionary:
	# Only the author supplies the input path. Reports never resolve design files.
	if not path.ends_with(".brief.txt"): return Store.read_world(path)
	var f=FileAccess.open(path,FileAccess.READ)
	if not f or f.get_length()>Store.MAX_BYTES: return {"error":"Select a readable design brief up to 16 MiB."}
	return Brief.compile(f.get_as_text(),Store.blank())

static func stage_design(w:Dictionary)->Dictionary:
	# Bind the run to the exact world checked by the planner. A private folder
	# also isolates named saves, autosaves and the content-addressed pages.
	var temp="user://grove-walk-%d-%d"%[OS.get_process_id(),Time.get_ticks_usec()]
	if DirAccess.make_dir_absolute(temp)!=OK: return {"error":"Could not create a private test folder."}
	var path=temp+"/world.json"
	var problem=Store.export_world(w,path)
	if problem:
		release_design(temp)
		return {"error":"Could not stage a temporary world. "+problem}
	return {"folder":temp,"path":path}

static func release_design(folder:String)->bool:
	# The only possible child folder is the parts directory we staged.
	# Never recurse into arbitrary paths or follow a link.
	if not RegEx.create_from_string("^user://grove-walk-[0-9]+-[0-9]+$").search(folder): return false
	var user=DirAccess.open("user://")
	if not user or user.is_link(folder.get_file()): return false
	var work=DirAccess.open(folder)
	if not work: return false
	if work.is_link("world.json.parts"): return false
	var pages=folder.path_join("world.json.parts")
	if DirAccess.dir_exists_absolute(pages):
		var dir=DirAccess.open(pages)
		if not dir: return false
		dir.include_hidden=true
		for file in dir.get_files(): dir.remove(file)
		dir=null
		if DirAccess.remove_absolute(pages)!=OK: return false
	work.include_hidden=true
	for file in work.get_files(): work.remove(file)
	work=null
	return DirAccess.remove_absolute(folder)==OK

func _spawn(w:Dictionary)->String:
	var staged=stage_design(w)
	if staged.has("error"): return staged.error
	scratch=staged.folder
	game=Game.new()
	game._world_path=staged.path
	game.save_prefix=scratch+"/save_"
	root.add_child(game)
	if not game._active or not game.player: return "Could not boot the world"
	query=PhysicsShapeQueryParameters3D.new()
	var capsule=CapsuleShape3D.new()
	capsule.radius=0.43
	capsule.height=1.78
	query.shape=capsule
	query.exclude=[game.player.get_rid()]
	space=game.get_world_3d().direct_space_state
	return ""

func _shutdown():
	_release()
	space=null
	query=null
	# Free the game before deleting a page its prefetch worker may still read.
	if game: game.free()
	game=null
	if scratch:
		if not release_design(scratch) and not failure: failure="Could not remove the private test folder."
		scratch=""

func exercise(w:Dictionary,instruction:String)->Dictionary:
	var check=Store.verify(w)
	if check.has("error"): return check
	if Engine.physics_ticks_per_second!=HZ: return {"error":"Run the 60 Hz project without a physics rate override."}
	var task=parse_instruction(w,instruction)
	if task.has("error"): return task
	var plan=Explorer.explore(w)
	var objective=task.objective
	var actions=plan.actions.get(objective,[])
	failure=""
	events=[]
	trace=[]
	ticks=0
	meters=0.0
	searches=0
	probes=0
	legs=0
	turns=0
	extent=Settings.extent(w)
	budget=task.seconds*HZ
	var result={"format":1,"engine":Engine.get_version_info().string,"world_hash":Store.encode(w).sha256_text(),"instruction":instruction,"objective":objective,"actions":actions}
	if not plan.actions.has(objective):
		failure="No logical route was found"
	elif actions.size()>MAX_ACTIONS:
		failure="Logical action budget exhausted"
	else:
		failure=_spawn(w)
		for frame in 5: await _tick()
		for action in actions:
			if failure: break
			var event={"action":action,"start":_record()}
			await _act(action)
			event.end=_record()
			events.append(event)
		if not failure and not _reached(objective): failure="Goal did not complete after interaction"
		if game and w.has("partition"): result.partition=game.partition_stats()
		# A talk objective can finish on the tick that starts the recording.
		# Stop it before freeing the world, then let the mixer release queued
		# playback before this isolated player exits. No simulation time is added.
		var voiced:bool=game!=null and is_instance_valid(game.speech) and game.speech.playing()
		if voiced:game.speech.stop_line()
		_shutdown()
		await process_frame
		if voiced:
			var drain_until=Time.get_ticks_msec()+150
			while Time.get_ticks_msec()<drain_until:
				OS.delay_msec(2)
				await process_frame
	result.merge({"passed":failure=="","reason":failure,"events":events,"ticks":ticks,"meters":snappedf(meters,0.001),"searches":searches,"shape_queries":probes,"legs":legs,"turn_ticks":turns,"inputs":trace})
	result.signature=JSON.stringify([result.passed,failure,events,trace]).sha256_text()
	return result

func _read(path:String)->Dictionary:
	return load_design(path)

func _save(report:Dictionary,path:String)->String:
	if not path.ends_with(".json") or FileAccess.file_exists(path):
		return "Use a new report filename ending in .json."
	var out=FileAccess.open(path,FileAccess.WRITE)
	if not out: return "Cannot create the report."
	var ok=out.store_string(JSON.stringify(report,"  ",true,true)+"\n")
	out.close()
	return "" if ok else "Could not write the full report."

func _source(args:Array)->Dictionary:
	if args.size()>=2 and args[0]=="--seed":
		if not args[1].is_valid_int() or int(args[1])<0 or int(args[1])>2147483647:
			return {"error":"Choose a seed from 0 to 2147483647."}
		return {"world":generate(int(args[1])),"seed":int(args[1])}
	if args.size()!=1 or not (args[0].ends_with(".json") or args[0].ends_with(".brief.txt")): return {"error":USAGE}
	return _read(args[0])

func replay(record:Dictionary,explicit_source:String="")->Dictionary:
	if record.get("format")!=1 or not record.get("instruction") is String or not record.get("signature") is String or not record.has_all(["world_hash","engine"]):
		return {"error":"Invalid walkthrough report."}
	if record.engine!=Engine.get_version_info().string: return {"error":"Use the Godot version recorded in this report."}
	# Never take a path, a command or a key code from a report.
	var source:Dictionary
	if record.has("seed"):
		if explicit_source!="": return {"error":"Generated runs replay from their seed alone."}
		if not (record.seed is int or record.seed is float) or record.seed!=int(record.seed): return {"error":"Invalid seed."}
		source=_source(["--seed",str(int(record.seed))])
	elif explicit_source=="": return {"error":"Supply the original world path after the report."}
	else: source=_source([explicit_source])
	if source.has("error"): return source
	if Store.encode(source.world).sha256_text()!=record.world_hash: return {"error":"The original world changed."}
	var current=await exercise(source.world,record.instruction)
	if current.has("error"): return current
	current.matched=current.signature==record.signature
	if source.has("seed"): current.seed=source.seed
	return current

func command(args:Array)->Dictionary:
	if args.size()<2: return {"error":USAGE}
	if args[0]=="--replay":
		if args.size()>3 or not args[1].ends_with(".json"): return {"error":USAGE}
		var f=FileAccess.open(args[1],FileAccess.READ)
		if not f or f.get_length()>Store.MAX_BYTES: return {"error":"Select a readable report up to 16 MiB."}
		var old=Store.parse(f.get_as_text())
		if old.has("error"): return old
		return await replay(old,args[2] if args.size()==3 else "")
	var out=""
	if args.size()>=4 and args[-2]=="--report":
		out=args.pop_back()
		args.pop_back()
		if not out.ends_with(".json") or FileAccess.file_exists(out):
			return {"error":"Use a new report filename ending in .json."}
	var instruction=args.pop_back()
	if args.size()>2: return {"error":USAGE}
	var source=_source(args)
	if source.has("error"): return source
	var result=await exercise(source.world,instruction)
	if result.has("error"): return result
	if source.has("seed"): result.seed=source.seed
	if out:
		var problem=_save(result,out)
		if problem: return {"error":problem}
	return result

func _run():
	var result=await command(Array(OS.get_cmdline_user_args()))
	print(JSON.stringify(result,"",true))
	if result.has("error") or not result.get("matched",true): quit(2)
	else: quit(0 if result.passed else 1)
