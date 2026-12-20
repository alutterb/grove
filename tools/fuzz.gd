extends SceneTree
## Headless stochastic sessions. Use the same action executor for generation,
## failure minimization and standalone replay. No game saves or scenes touched.
const Graph=preload("res://addons/grove/graph.gd")
const Walkthrough=preload("res://tools/walkthrough.gd")
const GameState=preload("res://runtime/state.gd")
const Clock=preload("res://runtime/simulation.gd")
const Builds=preload("res://runtime/builds.gd")
const Modules=preload("res://runtime/modules.gd")
const Goals=preload("res://runtime/goals.gd")
const USAGE="Use --input WORLD.json|DESIGN.brief.txt --text 'Fuzz 16 sessions of 64 steps with seed 42' [--report NEW.json], or --replay REPORT.json."
const MAX_SESSIONS=256
const MAX_STEPS=512
const MAX_OPS=16384
const MAX_BYTES=32*1024*1024

class Session:
	var state=GameState.new()
	var clock=Clock.new()
	var freq={}
	var zones={}
	var actions=[]
	var rejected=0
	var issue=""
	var builds=[]
	var inventory=false
	var combat=false

	func _init(w:Dictionary):
		state.reset(w)
		if state.data.has("sim"):clock.setup(state)
		zones[state.data.zone]=true
		builds=Builds.ids(w)
		inventory=Modules.enabled(w,"inventory")
		combat=Modules.enabled(w,"combat")
		if not state._valid_data(state.data):issue="Invalid initial state."

	func options()->Array:
		var d=state.data
		var w=state.world
		var ops=[]
		if d.hp<=0:return ops
		if builds and not d.build.id:
			for id in builds:ops.append(["build",str(id)])
			return ops
		if d.talk:
			var choices=w.dialogue[d.talk].choices
			for i in choices.size():
				if state.meets(choices[i].get("requires",{})):ops.append(["choose",i])
			ops.append(["leave",""])
			return ops
		var locations=d.sim.actors if d.has("sim") else w.actors
		for id in locations:
			if locations[id].zone==d.zone and (w.actors[id].has("dialogue") or Goals.targets(w,"talk",id)):
				ops.append(["talk",str(id)])
		for id in w.props:
			var p=w.props[id]
			if p.zone!=d.zone or d.taken.has(id) or not state.meets(p.get("requires",{})):continue
			if p.kind in ["portal","pickup"] or p.has("dialogue") or p.has("text") or Goals.targets(w,"interact",id):
				ops.append(["use",str(id)])
		if combat:
			for id in w.enemies:
				if w.enemies[id].zone==d.zone and not d.dead.has(id):ops.append(["hit",str(id)])
		if inventory:
			for id in d.inventory:
				var kind=w.items[id].kind
				if kind in ["weapon","armor"] or (kind=="heal" and d.hp<100):ops.append(["item",str(id)])
		if d.has("sim"):
			ops.append(["wait",1])
			ops.append(["wait",4])
			ops.append(["wait",12])
		return ops

	func _apply(op:Array)->String:
		var id=op[1]
		match op[0]:
			"build":return state.select_build(id)
			"talk":return state.talk_to(id)
			"choose":return state.choose(int(id))
			"leave":return state.begin("")
			"use":return state.interact(id)
			"hit":return state.attack(id)
			"item":return state.use_item(id)
			"wait":
				for n in int(id):
					var d=state.data
					var near={}
					for actor in d.sim.actors:
						if d.sim.actors[actor].zone==d.zone:near[actor]=true
					clock.tick(0.25,near,Vector2(d.pos[0],d.pos[1]))
				return ""
		return "Unsupported action."

	func _invariant(before:Dictionary)->String:
		var d=state.data
		if not state._valid_data(d):return "State violates runtime save validation."
		if not d.dead.has_all(before.dead.keys()):return "A defeated enemy returned."
		if not d.taken.has_all(before.taken.keys()):return "A collected pickup returned."
		if d.xp<before.xp:return "Experience regressed."
		if d.has("sim") and d.sim.minute<before.sim.minute:return "Clock moved backwards."
		for id in d.get("goals",{}):
			var delta=d.goals[id]-before.goals.get(id,0)
			if delta<0 or delta>1:return "Ordered goal skipped a step or regressed."
		for id in before.get("goals",{}):
			if not d.goals.has(id):return "Ordered goal lost progress."
		return ""

	func attempt(op:Array)->bool:
		var before=state.data.duplicate(true)
		var reason=_apply(op)
		if reason:
			if state.data==before:
				rejected+=1
				return false
			issue="Rejected action changed game state."
		else:issue=_invariant(before)
		actions.append(op)
		zones[state.data.zone]=true
		return true

	func sample(rng:RandomNumberGenerator,count:int):
		# Favor less-used actions in each area, breaking ties by random
		# draw. Include the dialogue ID so choice indices stay local.
		for index in count:
			if issue:break
			var ops=options()
			var context=state.data.zone+"|"+state.data.talk+"|"
			while ops:
				var least=1<<30
				var best=[]
				for i in ops.size():
					var score=freq.get(context+str(ops[i]),0)
					if score<least:
						least=score
						best.clear()
					if score==least:best.append(i)
				var op=ops.pop_at(best[rng.randi_range(0,best.size()-1)])
				var key=context+str(op)
				freq[key]=freq.get(key,0)+1
				if attempt(op):break

	func digest()->String:
		return JSON.stringify(state.data,"",true,true).sha256_text()

static func parse(request:String)->Dictionary:
	var m=RegEx.create_from_string("(?i)^fuzz ([0-9]{1,3}) sessions? of ([0-9]{1,3}) steps? with seed ([0-9]{1,9})\\.?$").search(request.strip_edges())
	if not m:return {"error":USAGE}
	var sessions=int(m.get_string(1))
	var steps=int(m.get_string(2))
	if sessions<1 or sessions>MAX_SESSIONS or steps<1 or steps>MAX_STEPS or sessions*steps>MAX_OPS:
		return {"error":"Use 1–256 sessions, 1–512 steps, at most 16,384 total."}
	return {"sessions":sessions,"steps":steps,"seed":int(m.get_string(3))}

static func _play(w:Dictionary,ops:Array)->Dictionary:
	var game=Session.new(w)
	for raw in ops:
		if not raw is Array or raw.size()!=2 or not raw[0] is String:return {"error":"Malformed action."}
		var op=raw.duplicate()
		if op[0] in ["choose","wait"]:
			if not (op[1] is float or op[1] is int) or not is_finite(op[1]) or op[1]<0 or op[1]>63 or int(op[1])!=op[1]:return {"error":"Invalid index."}
			op[1]=int(op[1])
		elif not op[1] is String:return {"error":"Expected record ID."}
		if game.issue or op not in game.options() or not game.attempt(op):
			return {"error":"Unavailable action at step "+str(game.actions.size()+1)+"."}
	return {"issue":game.issue,"digest":game.digest()}

static func _shrink(w:Dictionary,ops:Array,issue:String)->Array:
	# Preserve the precise failure and require every remaining action
	# to be legal from spawn. Stop after 48 deletion trials.
	var shorter=ops.duplicate()
	var width=shorter.size()>>1
	var at=0
	for attempt in 48:
		if width<1:break
		var trial=shorter.slice(0,at)+shorter.slice(at+width)
		if _play(w,trial).get("issue","")==issue:
			shorter=trial
		else:at+=width
		if at+width>shorter.size():
			width=width>>1
			at=0
	return shorter

static func _canonical(w:Dictionary)->Dictionary:
	# Keep record order intact, including the simulation's update order.
	return JSON.parse_string(JSON.stringify(w,"",false,true))

static func run(w:Dictionary,request:String)->Dictionary:
	var cfg=parse(request)
	if cfg.has("error"):return cfg
	var errors=Graph.errors(w)
	if errors:return {"error":errors[0]}
	var world=_canonical(w)
	var report={"format":"grove-fuzz-1","request":request,"world":world,"sessions":[],"regions":[],
		"counts":{},"steps":0,"rejections":0,"issue":"","replayed":0}
	var seen={}
	var rng=RandomNumberGenerator.new()
	for index in cfg.sessions:
		rng.seed=cfg.seed+index
		var game=Session.new(world)
		game.sample(rng,cfg.steps)
		var row={"seed":cfg.seed+index,"actions":game.actions,"digest":game.digest(),"issue":game.issue}
		report.sessions.append(row)
		seen.merge(game.zones)
		report.rejections+=game.rejected
		for op in game.actions:
			report.counts[op[0]]=report.counts.get(op[0],0)+1
			report.steps+=1
		var verify=_play(world,row.actions)
		if verify.has("error") or verify.digest!=row.digest or verify.issue!=game.issue:
			report.issue="Replay divergence in session "+str(index+1)+"."
			break
		report.replayed+=1
		if game.issue:
			report.issue=game.issue
			report.reduced=_shrink(world,game.actions,game.issue)
			break
	report.regions=seen.keys()
	return report

static func replay(report:Dictionary)->Dictionary:
	if report.get("format")!="grove-fuzz-1" or not report.get("world") is Dictionary or not report.get("sessions") is Array or report.sessions.is_empty() or report.sessions.size()>MAX_SESSIONS:
		return {"error":"Invalid replay document."}
	var errors=Graph.errors(report.world)
	if errors:return {"error":errors[0]}
	var world=_canonical(report.world)
	var count=0
	var steps=0
	var issue=""
	for row in report.sessions:
		if not row is Dictionary or not row.get("actions") is Array or row.actions.size()>MAX_STEPS or steps+row.actions.size()>MAX_OPS:
			return {"error":"Invalid replay length."}
		var result=_play(world,row.actions)
		if result.has("error"):return result
		if result.digest!=row.get("digest") or result.issue!=row.get("issue"):
			return {"error":"Replay divergence in session "+str(count+1)+"."}
		steps+=row.actions.size()
		count+=1
		if result.issue:issue=result.issue
	if report.has("reduced"):
		if not issue or not report.reduced is Array or report.reduced.size()>MAX_STEPS or _play(world,report.reduced).get("issue")!=issue:
			return {"error":"Reduced failure did not reproduce."}
	return {"replayed":count,"steps":steps,"issue":issue}


static func load_world(path:String)->Dictionary:
	return Walkthrough.load_design(path)

func _execute()->Dictionary:
	var args=OS.get_cmdline_user_args()
	var opts={}
	for i in range(0,args.size(),2):
		if i+1>=args.size() or args[i] not in ["--input","--replay","--report","--text"] or opts.has(args[i]):
			return {"error":USAGE}
		opts[args[i]]=args[i+1]
	if opts.has("--replay"):
		if opts.size()!=1:return {"error":USAGE}
		var source=FileAccess.open(opts["--replay"],FileAccess.READ)
		if not source or source.get_length()>MAX_BYTES:return {"error":"Expected a readable report up to 32 MiB."}
		var doc=JSON.new()
		if doc.parse(source.get_as_text())!=OK or not doc.data is Dictionary:return {"error":"Expected a JSON object."}
		return replay(doc.data)
	var path=opts.get("--report","")
	if opts.has("--report") and (not path.ends_with(".json") or FileAccess.file_exists(path)):
		return {"error":"Choose a new .json report filename."}
	var source=load_world(opts.get("--input","res://world/game.json"))
	if source.has("error"):return source
	var result=run(source.world,opts.get("--text","Fuzz 16 sessions of 64 steps with seed 42"))
	if result.has("error"):return result
	if path:
		var text=JSON.stringify(result,"",false,true)
		if text.to_utf8_buffer().size()>MAX_BYTES:return {"error":"Report exceeds 32 MiB."}
		if FileAccess.file_exists(path):return {"error":"Report already exists."}
		var file=FileAccess.open(path,FileAccess.WRITE)
		if not file:return {"error":"Cannot open report path."}
		file.store_string(text)
		file.flush()
		if file.get_error()!=OK:return {"error":"Could not write report."}
		result.report=path
	result.erase("world")
	result.sessions=result.sessions.size()
	return result

func _init():
	var result=_execute()
	print(JSON.stringify(result))
	quit(1 if result.has("error") or result.get("issue","") else 0)

