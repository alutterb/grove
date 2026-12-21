@tool
extends RefCounted
## Optional per-actor event memory, derived trust and declarative decisions.
## Nothing in this layer depends on a loaded scene, a renderer or an RPG module.
const Altitude=preload("res://runtime/altitude.gd")
const Goals = preload("res://runtime/goals.gd")
const Settings = preload("res://runtime/settings.gd")
const MAX_EPISODES = 16
const LIMIT = 1e9
static func _number(n:Variant, low:float, high:float, whole:bool=false) -> bool:
	return (n is int or n is float) and is_finite(n) and low <= n and n <= high and (not whole or floor(n) == n)

static func _point(p:Variant, extent:float) -> bool:
	return p is Array and p.size()==2 and _number(p[0],-extent,extent) and _number(p[1],-extent,extent)

static func edges(mind:Dictionary) -> Array:
	var result = []
	for id in mind.get("witnesses",{}):
		var rule = mind.witnesses[id]
		result.append({"table":Goals.TARGETS[rule.on], "id":rule.target, "path":"witnesses.%s.target"%id, "pickup":rule.on=="collect"})
	for id in mind.get("goals",{}):
		result.append({"table":"zones","id":mind.goals[id].zone,"path":"goals.%s.zone"%id})
	return result

static func outputs(mind:Dictionary) -> Array:
	var result = []
	if mind.has("bond"): result.append(mind.bond.flag)
	for r in mind.get("witnesses",{}).values():
		if r.has("flag"): result.append(r.flag)
	return result

static func interactions(w:Dictionary) -> Array:
	var result = {}
	for actor in w.actors.values():
		for rule in actor.get("mind",{}).get("witnesses",{}).values():
			if rule.on=="interact": result[rule.target] = true
	return result.keys()

static func targets(w:Dictionary, prop_id:String) -> bool:
	return prop_id in interactions(w)

static func initial(w:Dictionary) -> Dictionary:
	var records = {}
	for id in w.actors:
		if w.actors[id].has("mind"):
			records[id] = {"trust":int(w.actors[id].mind.get("trust",0)),"episodes":[],"seen":{},"choice":""}
	return records

# An observation pays out only once, even after it falls out of the log.
# Sum before clamping so simultaneous events never depend on iteration order.
static func _trust(mind:Dictionary, seen:Dictionary) -> int:
	var score = int(mind.get("trust",0))
	for id in seen:
		score += int(mind.witnesses[id].get("change",0))
	return clampi(score,-100,100)

static func valid(w:Dictionary, records:Variant, minute:float=LIMIT) -> bool:
	if not records is Dictionary: return false
	var count = 0
	var extent = Settings.extent(w)+0.001
	for id in w.actors:
		if not w.actors[id].has("mind"): continue
		count += 1
		var mind = w.actors[id].mind
		var rec = records.get(id)
		if not rec is Dictionary or rec.size()!=4 or not rec.get("seen") is Dictionary or not rec.get("episodes") is Array or rec.episodes.size()>MAX_EPISODES:
			return false
		if not rec.get("choice") is String or (rec.choice!="" and not mind.get("goals",{}).has(rec.choice)):
			return false
		for key in rec.seen:
			if not mind.get("witnesses",{}).has(key) or not _number(rec.seen[key],0,minute): return false
		if not _number(rec.get("trust"),-100,100,true) or rec.trust!=_trust(mind,rec.seen): return false
		var previous = -1.0
		var logged = {}
		for e in rec.episodes:
			if not e is Dictionary or e.size()!=4 or not rec.seen.has(e.get("id")) or not w.zones.has(e.get("zone")) or not _point(e.get("pos"),extent):
				return false
			if not _number(e.get("minute"),maxf(0,previous),rec.seen[e.id]): return false
			var rule = mind.witnesses[e.id]
			if rule.on=="enter" and e.zone!=rule.target: return false
			previous = e.minute
			logged[e.id] = previous
		for key in rec.seen:
			if logged.get(key,-1)!=rec.seen[key] and (logged.has(key) or rec.episodes.size()<MAX_EPISODES or rec.seen[key]>rec.episodes.front().minute):
				return false
	return count==records.size()

# Publish named facts through the ordinary game condition system.
static func sync(state) -> void:
	if not state.data.has("memories"): return
	var flags = state.data.flags.duplicate()
	for id in state.data.memories:
		var mind = state.world.actors[id].mind
		var rec = state.data.memories[id]
		if mind.has("bond"): flags[mind.bond.flag] = rec.trust >= mind.bond.minimum
		for key in mind.get("witnesses",{}):
			var r = mind.witnesses[key]
			if r.has("flag"): flags[r.flag] = rec.seen.has(key)
	state.data.flags = flags

# Use the source object's location. Enter events instead use the arrival
# coordinates, so both sides of a portal can have distinct witnesses.
static func observe(state, events:Array, origin_zone:String, origin_pos:Array, position:Array=[]) -> void:
	if not state.data.has("memories"): return
	var records = state.data.memories
	var sim = state.data.sim
	var changed = {}
	for event in events:
		var zone = origin_zone
		var pos = origin_pos
		match event[0]:
			"enter":
				zone = state.data.zone
				pos = state.data.pos
			"interact","collect": pos = state.world.props[event[1]].pos
			"talk": pos = sim.actors[event[1]].pos
			"defeat": pos = position if position.size()==2 else state.world.enemies[event[1]].pos
		var point = Vector2(pos[0],pos[1])
		var event_y=null
		match event[0]:
			"enter":event_y=state.data.get("elevation")
			"interact","collect":event_y=state.world.props[event[1]].get("elevation")
			"talk":event_y=sim.actors[event[1]].get("elevation")
		for id in records:
			var actor = sim.actors[id]
			if actor.zone!=zone: continue
			var mind = state.world.actors[id].mind
			var here=Vector2(actor.pos[0],actor.pos[1])
			var dist2=point.distance_squared_to(here)
			var radius=float(mind.get("radius",8))
			if dist2>radius*radius:continue
			if actor.has("elevation") or event_y!=null:
				var gap=Altitude.y(state.world,zone,point,event_y)-Altitude.y(state.world,zone,here,actor.get("elevation"))
				if dist2+gap*gap>radius*radius:continue
			for key in mind.get("witnesses",{}):
				var rule = mind.witnesses[key]
				if rule.on!=event[0] or rule.target!=event[1]: continue
				if not changed.has(id): changed[id] = records[id].duplicate(true)
				var rec = changed[id]
				rec.seen[key] = sim.minute
				rec.trust = _trust(mind,rec.seen)
				rec.episodes.append({"id":key,"minute":sim.minute,"zone":zone,"pos":pos.duplicate()})
				if rec.episodes.size()>MAX_EPISODES: rec.episodes.pop_front()
	if changed:
		state.data.memories = records.duplicate()
		state.data.memories.merge(changed,true)
		sync(state)

# Higher priority wins. Ties are stable after JSON sorting and reloading.
static func decide(state, id:String, minute:float) -> String:
	var rec = state.data.memories[id]
	var goals = state.world.actors[id].mind.goals
	var best = ""
	var priority = 0
	for key in goals:
		var g = goals[key]
		if g.priority<priority or (g.priority==priority and key>=best): continue
		if rec.trust<g.get("minimum",-100) or rec.trust>g.get("maximum",100): continue
		if g.has("flag") and state.data.flags.get(g.flag,false)!=g.value: continue
		if g.has("memory"):
			if not rec.seen.has(g.memory): continue
			var age = minute-rec.seen[g.memory]
			if age < -1e-8 or (g.has("minutes") and age+1e-8>=g.minutes): continue
		best = key
		priority = g.priority
	return best

static func expiry(state, id:String, choice:String) -> float:
	if choice=="": return INF
	var g = state.world.actors[id].mind.goals[choice]
	if not g.has("minutes"): return INF
	return state.data.memories[id].seen.get(g.memory,-LIMIT)+g.minutes

static func summary(state, id:String) -> String:
	var rec = state.data.get("memories",{}).get(id)
	if not rec: return ""
	var spec = state.world.actors[id]
	var text = "%s · Trust %+d"%[spec.name,int(rec.trust)]
	if state.data.sim.actors[id].reacting and spec.has("reaction"):
		text += " · Responding to "+spec.reaction.flag.replace("_"," ")
	elif rec.choice:
		var goal = spec.mind.goals[rec.choice]
		var reasons = []
		if goal.has("memory"): reasons.append(goal.memory.replace("_"," "))
		if goal.has("minimum"): reasons.append("trust ≥ %d"%goal.minimum)
		if goal.has("maximum"): reasons.append("trust ≤ %d"%goal.maximum)
		if goal.has("flag"): reasons.append("%s %s"%[goal.flag.replace("_"," "),goal.value])
		text += " · Goal %s (%s)"%[rec.choice.replace("_"," "),", ".join(reasons)]
	if rec.episodes:
		var e = rec.episodes.back()
		text += " · Remembers %s (day %d, %s)"%[e.id.replace("_"," "),1+floori(e.minute/1440.0),Settings.time_text(e.minute)]
	return text
