@tool
extends RefCounted
## Read-only campaign analysis. Runtime transitions generate the graph, and
## every concrete warning is replayed from spawn with full logical attacks.
const Explorer=preload("res://addons/grove/explorer.gd")
const Graph=preload("res://addons/grove/graph.gd")
const Goals=preload("res://runtime/goals.gd")
const MAX_ROWS=8192
const MAX_FINDINGS=48
const MAX_TARGETS=256
const MAX_REPLAYS=128
const MAX_CYCLE=32
const GUIDE="Try Audit campaign, Audit dependencies, Audit rewards, Audit deadlocks, Audit goal Finish or Audit quest Water. Optionally append with 2500 states."

var world:Dictionary
var cfg:Dictionary
var engine=Explorer.new()
var rows=[]
var ids={}
var parents=[]
var attempts=0
var replays=0
var bounds=[]
var findings=[]
var regions={}
var stages={}
var targets={}
var deps={"needs":{},"providers":{},"zones":{}}
var dep_count=0
var blocked={}
var allowed={}
var earned={}
var seen_findings={}
var summary:Array[String]=[]
var clipped=false

static func recognizes(text:String)->bool:
	return RegEx.create_from_string("(?i)^(?:please )?audit\\b").search(text.strip_edges())!=null

static func _error(message:String)->Dictionary:
	var lines:Array[String]=[message]
	return {"error":message,"lines":lines,"visited":0,"truncated":true,"findings":[],"dependencies":{}}

static func parse(w:Dictionary,text:String)->Dictionary:
	var request=text.strip_edges().trim_suffix(".").strip_edges()
	if request.length()>256: return _error(GUIDE)
	var limit=1500
	var n=RegEx.create_from_string("(?i) (?:with|up to) ([0-9]+) states?$").search(request)
	if n:
		limit=n.get_string(1).to_int()
		if limit<1 or limit>Explorer.MAX_STATES: return _error("Use a limit of 1–10000 states.")
		request=request.left(n.get_start())
	var m=RegEx.create_from_string("(?i)^(?:please )?audit(?: (?:the )?(campaign|deadlocks|rewards|dependencies|quest|goal)(?: (.+))?)?$").search(request)
	if not m: return _error(GUIDE)
	var scope=m.get_string(1).to_lower()
	if not scope: scope="campaign"
	var label=m.get_string(2).strip_edges().trim_prefix('"').trim_suffix('"').strip_edges()
	var target=""
	if scope in ["quest","goal"]:
		var records=w.get(scope+"s",{})
		if not label:return _error(GUIDE)
		var typed=label.to_lower().begins_with(scope+"s.")
		var query=label.substr(scope.length()+2) if typed else label
		var hit=Graph.match_id(records,query,not typed)
		if hit.has("ambiguous"):return _error("Ambiguous name. Use the stable record ID.")
		if not hit.has("id"):return _error("Unknown "+scope+" “"+label+"”. Use its name or ID.")
		target=scope+"."+hit.id
	elif label: return _error(GUIDE)
	return {"scope":scope,"limit":limit,"target":target}

static func run(w:Dictionary,request:String="Audit campaign")->Dictionary:
	var problems=Graph.errors(w)
	if problems:return _error(problems[0])
	var play=Graph.Playable.world(w)
	var options=parse(play,request)
	if options.has("error"):return options
	var job=new()
	job.world=play
	job.cfg=options
	return job._run()

func _limit(reason:String):
	if reason not in bounds: bounds.append(reason)

func _ref(group:String,key:String,value)->String:
	if group=="quests":return "quest."+key+"."+str(value)
	if group=="flags":return "flag."+key+"="+str(value)
	return group+"."+key

func _dep(table:String,key:String,value:String):
	if dep_count>=MAX_ROWS:
		_limit("dependency row limit")
		return
	deps[table].get_or_add(key,[]).append(value)
	dep_count+=1

func _rule(name:String,record:Dictionary):
	for part in ["requires","effects"]:
		for group in record.get(part,{}):
			var entries=record[part][group]
			if not entries is Dictionary:continue
			for key in entries:
				var value=entries[key]
				var ref=_ref(group,key,value)
				if part=="requires":
					_dep("needs",name,ref+(" ≥ "+str(value) if group in ["rep","skills","items"] else ""))
				elif group in ["flags","quests"] or value>0:
					_dep("providers",ref,name)
				elif value<0:
					_dep("needs",name,ref+" cost "+str(-value))

func _index():
	# Source records are structural candidates. Existence alone does not
	# prove the provider is reachable, or grants a sufficient amount.
	for id in world.props:
		var p=world.props[id]
		var ref="props."+id
		_rule(ref,p)
		if p.kind=="pickup":_dep("providers","items."+p.item,ref)
		if p.kind=="portal":_dep("zones",p.zone,ref+" → "+p.to)
	for id in world.enemies:
		for key in world.enemies[id].get("drops",{}):
			_dep("providers","items."+key,"enemies."+id)
	for id in world.dialogue:
		var menu=world.dialogue[id].choices
		for i in menu.size():
			_rule("dialogue.%s.choices[%d]"%[id,i],menu[i])
	for id in world.get("goals",{}):
		var g=world.goals[id]
		_rule("goal."+id,g)
		for step in g.steps:
			_dep("needs","goal."+id,step.on+" "+Goals.TARGETS[step.on]+"."+step.target)
	for id in world.get("scripts",{}):
		if not world.scripts[id].has("source"): continue
		var parsed=Graph.ScriptParse.parse(world.scripts[id].source)
		for f in parsed.get("flags",{}): _dep("providers","flag.*=true" if f=="" else "flag."+f+"=true","scripts."+id)
		for item in parsed.get("items",{}): _dep("providers","items.*" if item=="" else "items."+item,"scripts."+id)
	for table in ["quests","goals"]:
		for id in world.get(table,{}):
			var key=table.trim_suffix("s")+"."+id
			if cfg.target!="" and cfg.target!=key:continue
			if targets.size()>=MAX_TARGETS:
				_limit("target limit")
				break
			targets[key]={"status":"unknown","steps":[],"actions":[],"replayed":false}

func _control(d:Dictionary)->String:
	# A loop must restore every one-shot, quest, flag, build, scene and
	# conversation. Changes to resources are compared separately.
	return JSON.stringify([d.zone,d.talk,d.quests,d.flags,d.taken,d.dead,d.get("goals",{}),d.get("build",{}),d.get("markets",{}),d.get("timers",{})],"",true)

func _identity(d:Dictionary)->String:
	# Track even flags that currently have no explicit downstream gate.
	return engine._signature(d)+JSON.stringify(d.flags,"",true)

func _visit(data:Dictionary,key:String,parent:int,label:String,action:Dictionary):
	var i=rows.size()
	ids[key]=i
	parents.append([])
	rows.append({"d":data,"parent":parent,"label":label,"action":action,"control":_control(data)})
	if not regions.has(data.zone): regions[data.zone]=i
	for id in data.quests:
		var stage="quest."+id+"."+data.quests[id]
		if not stages.has(stage):stages[stage]=i

func _route(i:int)->Dictionary:
	var actions=[]
	var labels=[]
	while i>0:
		var entry=rows[i]
		actions.append(entry.action)
		labels.append(entry.label)
		i=entry.parent
	actions.reverse()
	labels.reverse()
	return {"actions":actions,"steps":labels}

func _verified(actions:Array)->Dictionary:
	if replays>=MAX_REPLAYS:
		_limit("witness limit")
		return {}
	replays+=1
	var fresh=Explorer._replay_validated(world,actions)
	if fresh.error!="":
		_limit("witness replay limit or divergence")
		return {}
	return fresh.data

func _add(kind:String,target:String,message:String,trace:Dictionary={},extra:Dictionary={}):
	var unique=kind+" "+target
	if seen_findings.has(unique):return
	if findings.size()>=MAX_FINDINGS:
		clipped=true
		return
	seen_findings[unique]=true
	var result={"kind":kind,"target":target,"message":message,"steps":trace.get("steps",[]),
		"actions":trace.get("actions",[]),"replayed":not trace.is_empty()}
	result.merge(extra,true)
	findings.append(result)

func _gains(a:Dictionary,b:Dictionary)->Dictionary:
	# Require a Pareto improvement, so spending a token to buy a reward
	# or trading standing between rivals is not mislabeled as a free gain.
	if b.xp<a.xp or b.hp<a.hp:return {}
	var net={}
	if b.xp>a.xp:net.xp=b.xp-a.xp
	for field in ["inventory","skills","rep"]:
		for id in a[field]:
			if b[field].get(id,0)<a[field][id]:return {}
		for id in b[field]:
			var delta=b[field][id]-a[field].get(id,0)
			if delta>0:net[field+"."+id]=delta
	return net

func _cycle(head:int,action:Dictionary,label:String,next:Dictionary,source:String):
	if earned.has(source):return
	if findings.size()>=MAX_FINDINGS:
		clipped=true
		return
	var key=_control(next)
	var start=head
	for n in MAX_CYCLE:
		if start<0:break
		var here=rows[start]
		if here.control==key:
			var gain=_gains(here.d,next)
			if not gain:return
			var trace=_route(head)
			trace.actions.append(action)
			trace.steps.append(label)
			var cut=trace.actions.size()-n-1
			var one=_verified(trace.actions)
			if not one or _control(one)!=key or _gains(here.d,one)!=gain:return
			trace.actions.append_array(trace.actions.slice(cut))
			trace.steps.append_array(trace.steps.slice(cut))
			var two=_verified(trace.actions)
			if not two or _control(two)!=key or _gains(one,two)!=gain:return
			earned[source]=true
			var changes=PackedStringArray()
			for k in gain:changes.append("+%d %s"%[gain[k],k])
			_add("repeat_reward",source,"Replayed two cycles, each granting "+", ".join(changes)+". If this reward should be unique, gate it with a flag or a one-shot goal.",trace,{"loop_start":cut,"gain":gain})
			return
		start=here.parent

func _rewards(head:int,action:Dictionary,label:String,next:Dictionary,source:String):
	var previous=rows[head].d
	if action.kind!="choose" or not _gains(previous,next):return
	_cycle(head,action,label,next,source)
	# A payout can lead to a thank-you line. Escape explicitly and test
	# whether a second visit pays again without giving anything up.
	if next.talk!="" and not earned.has(source):
		rows.append({"d":next,"parent":head,"action":action,"label":label,"control":_control(next)})
		var after=next.duplicate()
		after.talk=""
		_cycle(rows.size()-1,{"kind":"begin","id":""},"Leave dialogue (Esc)",after,source)
		rows.pop_back()

func _scan():
	engine.prepare_audit(world)
	var initial=engine._state.data
	_visit(initial,_identity(initial),-1,"",{})
	var head=0
	var deadline=Time.get_ticks_usec()+1200000
	while head<rows.size():
		var current=rows[head].d
		var visible=0
		for op in engine.audit_options(current,head==0):
			if attempts>=Explorer.MAX_ACTIONS:
				_limit("action limit")
				return
			if attempts%16==0 and Time.get_ticks_usec()>deadline:
				_limit("time limit")
				return
			attempts+=1
			var label=op.label
			var source="props."+str(op.id) if op.kind=="prop" else ""
			if op.kind=="choose":
				source="dialogue.%s.choices[%d]"%[current.talk,op.id]
				engine._state.data=current
				var hidden=engine._state.explain(op.plot)
				if hidden:
					blocked[source]=hidden
					continue
				visible+=1
				label="Choose %d · “%s”"%[visible,op.label]
				if op.leave_only:
					var locked=engine._state.explain(world.dialogue[current.talk].choices[op.id].get("requires",{}))
					if locked:blocked[source]=locked
					else:allowed[source]=true
					continue
			var err=engine.audit_step(current,op)
			if err:
				if source:blocked[source]=err
				continue
			if source:allowed[source]=true
			var after=engine._state.data
			var action={"kind":op.kind,"id":op.id if op.kind=="choose" else str(op.id)}
			if cfg.scope in ["campaign","rewards"]:_rewards(head,action,label,after,source)
			var key=_identity(after)
			if not ids.has(key):
				if rows.size()>=cfg.limit:
					_limit("state limit")
					return
				_visit(after,key,head,label,action)
			parents[ids[key]].append(head)
		head+=1

# A fork is safe if ANY terminal stage is still possible. Start from every
# terminal node, then traverse incoming edges once for this target.
func _progress(key:String,d:Dictionary)->int:
	var id=key.get_slice(".",1)
	if key.begins_with("quest."):
		if not d.quests.has(id):return 0
		return 2 if d.quests[id] in world.quests[id].end else 1
	var count=d.get("goals",{}).get(id,0)
	return 2 if count>=world.goals[id].steps.size() else (1 if count>0 else 0)

func _analyze(key:String):
	var goal=targets[key]
	var can={}
	var queue=[]
	var pending=[]
	for i in rows.size():
		match _progress(key,rows[i].d):
			2:
				queue.append(i)
				can[i]=true
			1:pending.append(i)
	var id=key.get_slice(".",1)
	if queue:
		var trace=_route(queue[0])
		var replay=_verified(trace.actions)
		if replay and _progress(key,replay)==2:
			goal.status="reached"
			goal.merge(trace,true)
			goal.replayed=true
		else:
			_limit("target verification limit")
	elif bounds.is_empty():
		goal.status="unreachable"
		var reason="No terminal stage reached. Check stage writers and their entry conditions."
		if key.begins_with("quest.") and not world.quests[id].end:
			reason="No terminal stage is defined. Choose at least one stage as an ending."
		if key.begins_with("goal."):
			var count=0
			for i in pending:count=maxi(count,rows[i].d.goals[id])
			if count<world.goals[id].steps.size():
				var step=world.goals[id].steps[count]
				reason="First uncompleted step %d requires %s %s. Check its conditions and event order."%[count+1,step.on,step.target]
		_add("unreachable",key,reason)
	if bounds or cfg.scope=="dependencies":return
	while queue:
		var node=queue.pop_back()
		for p in parents[node]:
			if can.has(p):continue
			can[p]=true
			queue.append(p)
	for i in pending:
		if can.has(i):continue
		var trace=_route(i)
		var replay=_verified(trace.actions)
		if replay and _identity(replay)==_identity(rows[i].d):
			var position="stage "+str(replay.quests[id]) if key.begins_with("quest.") else "step "+str(replay.goals[id])
			_add("deadlock",key,"At %s in %s no route remains to any completion in the logic model. Check return paths and consumed prerequisites."%[position,replay.zone],trace)
		else:_limit("deadlock verification limit")
		break

func _dependencies():
	for record in deps.needs:
		for req in deps.needs[record]:
			var ref=req.split(" ≥ ")[0].split(" cost ")[0]
			if deps.providers.has(ref):continue
			if ref.ends_with("=true") and deps.providers.has("flag.*=true"):continue
			if ref.begins_with("items.") and deps.providers.has("items.*"):continue
			if ref.ends_with("=true") or (ref.begins_with("quest.") and not ref.ends_with(".none")) or ref.begins_with("items."):
				_add("missing_source",record+" → "+ref,"No declared source for "+req+". Add a provider or relax this prerequisite.")
	if bounds:return
	for id in world.zones:
		if not regions.has(id):
			_add("unreachable_region","zones."+id,"No route from "+world.start+". Check incoming portals and their requirements.")
	for record in blocked:
		if not allowed.has(record) and deps.needs.has(record):
			_add("blocked_gate",record,"Never passed this gate. Example blocker: "+str(blocked[record]))

func _run()->Dictionary:
	_index()
	_scan()
	if cfg.scope!="rewards":
		for key in targets:_analyze(key)
		if not bounds and cfg.scope not in ["dependencies","deadlocks"]:
			for id in world.quests:
				if not targets.has("quest."+id):continue
				for stage in world.quests[id].stages:
					var ref="quest."+id+"."+stage
					if not stages.has(ref):
						_add("unreachable_stage",ref,"Check the stage's incoming transitions and their conditions.")
	if cfg.scope in ["campaign","dependencies"] and "dependency row limit" not in bounds:_dependencies()
	summary.append("Campaign audit · %d states, %d regions, %d findings"%[rows.size(),regions.size(),findings.size()])
	if bounds:summary.append("Incomplete · "+", ".join(bounds)+". Unseen routes are unknown.")
	if clipped:summary.append("Only the first %d findings are shown."%MAX_FINDINGS)
	summary.append(Explorer.ASSUMPTIONS)
	if world.has("builds"):summary.append("Builds use preset allocations. Custom starting points are untested.")
	for f in findings:
		if summary.size()>=30:break
		summary.append(f.kind.capitalize()+" · "+f.target+" · "+f.message)
		if f.replayed:summary.append(" → ".join(f.steps.slice(0,16))+(" …" if f.steps.size()>16 else ""))
	if cfg.scope!="rewards":
		for key in targets:
			if summary.size()>=30:break
			summary.append(key+" · "+targets[key].status)
	if cfg.scope=="dependencies":
		for record in deps.needs:
			if summary.size()>=30:break
			summary.append(record+" needs "+", ".join(deps.needs[record]))
	return {"lines":summary,"scope":cfg.scope,"visited":rows.size(),"attempts":attempts,"replays":replays,
		"truncated":not bounds.is_empty(),"limits":bounds,"findings":findings,"findings_clipped":clipped,
		"targets":targets if cfg.scope!="rewards" else {},"dependencies":deps,"regions":regions.keys(),"stages":stages.keys()}
