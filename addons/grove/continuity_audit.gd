@tool
extends RefCounted
## Optimistic, monotone approximation of what a fresh player can activate.
## A gate consumes ALL its prerequisites. Different sources for its output
## are alternatives. Facts only accumulate, even across conflicting branches.
const Graph=preload("res://addons/grove/graph.gd")
const Lore=preload("res://runtime/lore.gd")
const Goals=preload("res://runtime/goals.gd")
const Residents=preload("res://runtime/residents.gd")
const Diplomacy=preload("res://runtime/diplomacy.gd")
const Modules=preload("res://runtime/modules.gd")

var rules=[]
var waiting={}
var producers={}
var reached={}
var queue=[]
var checks=[]
var rows=[]
var total=0
var limit=100
var totals={}
var implicit=0
var ignored_numbers=0
var lore_capped=false

static func review(w:Dictionary,limit:int=100)->Dictionary:
	if limit<1 or limit>4096:return {"error":"Choose 1 to 4,096 results."}
	var errors=Graph.errors(w)
	if errors:return {"error":errors[0]}
	var job=new()
	job.limit=limit
	return job._run(w)

func _seed(token:String):
	if not reached.has(token):
		reached[token]=true
		queue.append(token)

func _rule(output:String,needs:Array,path:String):
	var index=rules.size()
	rules.append({"output":output,"needs":needs,"missing":needs.size(),"path":path})
	producers.get_or_add(output,[]).append(index)
	for token in needs:waiting.get_or_add(token,[]).append(index)
	if needs.is_empty():_seed(output)

func _solve():
	# All rules are registered before processing the initial facts. Every
	# token wakes up its dependents once, including initial and cyclic edges.
	var head=0
	while head<queue.size():
		var token=queue[head]
		head+=1
		for idx in waiting.get(token,[]):
			var r=rules[idx]
			r.missing-=1
			if r.missing==0:_seed(r.output)

func _requires(req:Dictionary,fx:Dictionary={})->Array:
	var needs=[]
	for id in req.get("flags",{}):
		# Empty save starts with absent ordinary flags read as false.
		# False can survive in the union even if a later choice sets true.
		if req.flags[id]:needs.append("flags."+id)
	for id in req.get("quests",{}):
		if req.quests[id]!="none":needs.append("stages."+id+"."+req.quests[id])
	for id in req.get("items",{}):needs.append("items."+id)
	for id in fx.get("items",{}):
		if fx.items[id]<0 and not req.get("items",{}).has(id):needs.append("items."+id)
	ignored_numbers+=req.get("rep",{}).size()+req.get("skills",{}).size()
	return needs

func _effects(source:String,fx:Dictionary):
	for id in fx.get("flags",{}):
		if fx.flags[id]:_rule("flags."+id,[source],source+".effects.flags."+id)
	for id in fx.get("quests",{}):
		if fx.quests[id]!="none":_rule("stages."+id+"."+fx.quests[id],[source],source+".effects.quests."+id)
	for id in fx.get("items",{}):
		if fx.items[id]>0:_rule("items."+id,[source],source+".effects.items."+id)

func _condition(key:String,kind:String,root:String,path:String,needs:Array):
	# A missing root gets one upstream diagnostic, not one per child.
	_rule(path,[root]+needs,path)
	if needs:checks.append({"key":key,"kind":kind,"root":root,"path":path,"needs":needs})

func _prepare(w:Dictionary):
	_seed("zones."+w.start)
	for pact in w.get("diplomacy",{}).get("pacts",{}):
		for mode in Diplomacy.MODES:
			_seed("flags."+pact+"_"+mode)
			implicit+=1
	for id in w.actors:
		var actor=w.actors[id]
		var key="actors."+id
		for flag in Residents.outputs(actor.get("mind",{})):
			_seed("flags."+flag)
			implicit+=1
		# A moving actor may be met along a path between stops.
		if w.has("simulation") and (actor.has("schedule") or actor.has("reaction") or actor.get("mind",{}).has("goals")):
			_seed(key)
		else:_rule(key,["zones."+actor.zone],key+".zone")
		if actor.get("dialogue",""):_rule("dialogue."+actor.dialogue,[key],key+".dialogue")
	for id in w.props:
		var p=w.props[id]
		# Decorative objects have no outgoing trigger. Goal steps and craft
		# stations may still consume their interaction token.
		var key="props."+id
		_condition(key,"gate","zones."+p.zone,key,_requires(p.get("requires",{})))
		# A use event requires an accessible prop. A ticking component
		# can emit a signal anywhere in the active scene, even if locked.
		if w.get("bindings",{}).has(id):
			var name=w.bindings[id].component
			for event in ["use","tick"]:
				for output in w.components[name].get(event,{}):
					if output.begins_with("flag_"):
						var source=key if event=="use" else "zones."+p.zone
						_rule("flags."+output.substr(5),[source],"components."+name+"."+event+"."+output)
		if p.kind=="portal":
			_rule("zones."+p.to,[key],key+".to")
			_rule("enter."+p.to,[key],key+".to")
		if p.kind=="pickup":_rule("items."+p.item,[key],key+".item")
		if p.get("dialogue",""):_rule("dialogue."+p.dialogue,[key],key+".dialogue")
	if Modules.enabled(w,"combat"):
		for id in w.enemies:
			var e=w.enemies[id]
			var key="enemies."+id
			_rule(key,["zones."+e.zone],key+".zone")
			for item in e.get("drops",{}):
				if e.drops[item]>0:_rule("items."+item,[key],key+".drops."+item)
	for id in w.dialogue:
		var line=w.dialogue[id]
		var key="dialogue."+id
		for i in line.choices.size():
			var path=key+".choices[%d]"%i
			var choice=line.choices[i]
			var fx=choice.get("effects",{})
			_condition(key,"choice",key,path,_requires(choice.get("requires",{}),fx))
			if choice.get("next",""):_rule("dialogue."+choice.next,[path],path+".next")
			_effects(path,fx)
		for i in line.get("variants",[]).size():
			_condition(key,"variant",key,key+".variants[%d]"%i,_requires(line.variants[i].requires))
	for id in w.get("goals",{}):
		var goal=w.goals[id]
		var key="goals."+id
		var timer=goal.get("timer",{})
		var needs=_requires(goal.get("requires",{}),goal.get("effects",{}))
		if timer.has("start"):needs.append("props."+timer.start)
		for step in goal.steps:
			var source="enter" if step.on=="enter" else Goals.TARGETS[step.on]
			needs.append(source+"."+step.target)
		_rule(key,needs,key+".steps")
		checks.append({"key":key,"kind":"goal","root":"","path":key,"needs":needs})
		_effects(key,goal.get("effects",{}))
		for field in ["failure","retry"]:
			if not timer.has(field):continue
			var marker=key+".timer."+field
			var controls=[]
			if timer.has("start"):controls.append("props."+timer.start)
			if field=="retry" and timer.has("restart"):controls.append("props."+timer.restart)
			_rule(marker,controls,marker)
			_effects(marker,timer[field])
	if Modules.enabled(w,"inventory"):
		var exchange=w.get("exchange",{})
		for key in exchange.get("stations",{}):
			var station=exchange.stations[key]
			for group in ["offers","recipes"]:
				for id in station.get(group,{}):
					var source=station[group][id]
					var path="exchange.stations."+key+"."+group+"."+id
					var needs=_requires(source.get("requires",{}))
					if group=="offers":
						if source.has("buyback"):
							_rule("items."+exchange.currency,[key,"items."+id]+needs,path+".buyback")
						needs.append("items."+exchange.currency)
					else:
						for item in source.ingredients:needs.append("items."+item)
					_condition(key,"exchange",key,path,needs)
					_rule("items."+id,[path],path)

func _add(kind:String,key:String,path:String,via:String,reason:String):
	total+=1
	totals[kind]=totals.get(kind,0)+1
	if rows.size()<limit:rows.append({"key":key,"kind":kind,"path":path,"depth":0,"via":via,"reason":reason})

func _explain(path:Array,tail:String)->String:
	var labels=PackedStringArray()
	for token in path:
		var count=producers.get(token,[]).size()
		labels.append(token+(" (%d blocked providers)"%count if count>1 else ""))
	return " → ".join(labels)+tail

func _why(start:String)->String:
	# Show one short causal witness. Search only unsatisfied prerequisites.
	# Prefer a missing producer or a cycle back to the gate's own condition.
	# Limit the search independently of the full fixed-point calculation.
	var seen={start:true}
	var paths=[[start]]
	var head=0
	var visited=0
	var cycle=""
	while head<paths.size():
		var path=paths[head]
		head+=1
		var token=path.back()
		var options=producers.get(token,[])
		if not options:
			return _explain(path," (no provider"+(" for true" if token.begins_with("flags.") else "")+")")
		if path.size()>=9:break
		for idx in options:
			var unmet=""
			for candidate in rules[idx].needs:
				if not reached.has(candidate):
					unmet=candidate
					break
			if not unmet:continue
			if unmet==start:return _explain(path+[unmet]," (circular dependency)")
			if not cycle and unmet in path:cycle=_explain(path+[unmet]," (circular dependency)")
			if not seen.has(unmet):
				seen[unmet]=true
				paths.append(path+[unmet])
			visited+=1
			if visited>=64:break
		if visited>=64:break
	return cycle if cycle else _explain(paths.back()," → …")

func _unmet(kind:String,key:String,path:String,need:String):
	var reason=""
	var via=need
	if rows.size()<limit:
		var cause=_why(need)
		if cause.ends_with("…"):cause=cause.trim_suffix("…")+"further dependencies"
		reason=path+" requires "+cause+"."
		if kind=="zone":reason="No reachable entrance. "+cause+"."
		if kind=="line":reason="No reachable conversation source. "+cause+"."
		if kind=="stage":reason="This stage cannot be set. "+cause+"."
		if via==key:
			via=""
			if producers.has(need):
				var first=rules[producers[need][0]]
				if first.needs:
					var link=str(first.needs[0])
					via=link.get_slice(".",0)+"."+link.get_slice(".",1)
					if via==key:via=""
	_add(kind,key,path,via,reason)

func _run(w:Dictionary)->Dictionary:
	_prepare(w)
	_solve()
	# Report immediately actionable blockers before downstream losses.
	for c in checks:
		if reached.has(c.path) or (c.root and not reached.has(c.root)):continue
		for need in c.needs:
			if not reached.has(need):_unmet(c.kind,c.key,c.path,need)
	var protected_count=0
	var exceptions=0
	var facts=w.get("lore",{}).get("facts",{})
	for f in facts.values():
		if f.exception:exceptions+=1
		for use in f.uses:
			if use.exception:protected_count+=1
	for warning in Lore.warnings(w):
		if not warning.contains(" · "):
			lore_capped=true
			continue
		var id=warning.get_slice(" · ",1).get_slice(" ",0)
		if facts.has(id):_add("lore","facts."+id,facts[id].source,facts[id].subject,warning)
	for zone in w.zones:
		var key="zones."+zone
		if not reached.has(key):_unmet("zone",key,key,key)
	var choices=0
	var live_choices=0
	for id in w.dialogue:
		var key="dialogue."+id
		if not reached.has(key):_unmet("line",key,key,key)
		for i in w.dialogue[id].choices.size():
			choices+=1
			if reached.has(key+".choices[%d]"%i):live_choices+=1
	var goal_count=0
	for id in w.get("goals",{}):
		if reached.has("goals."+id):goal_count+=1
	for id in w.quests:
		for stage in w.quests[id].stages:
			var token="stages."+id+"."+stage
			if not reached.has(token):_unmet("stage","quests."+id,"quests."+id+".stages."+stage,token)
	var zones=w.zones.size()-totals.get("zone",0)
	var lines=w.dialogue.size()-totals.get("line",0)
	var info="%d %s · %d/%d zones, %d/%d lines, %d/%d choices potentially reachable."%[total,"finding" if total==1 else "findings",zones,w.zones.size(),lines,w.dialogue.size(),live_choices,choices]
	if lore_capped:info+=" Lore limited to the first 100 issues."
	return {"rows":rows,"total":total,"truncated":total>rows.size() or lore_capped,"summary":info,
		"reachable_zones":zones,"unreachable_zones":w.zones.size()-zones,"reachable_dialogue":lines,
		"reachable_choices":live_choices,"reachable_goals":goal_count,"total_choices":choices,"by_kind":totals,
		"exceptions":exceptions,"protected":protected_count,"lore_capped":lore_capped,"implicit_flags":implicit,
		"optimistic_thresholds":ignored_numbers,"rules":rules.size(),"tokens":reached.size()}
