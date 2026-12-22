@tool
extends RefCounted
const Residents = preload("res://runtime/residents.gd")
const Settings = preload("res://runtime/settings.gd")
const Graph = preload("res://addons/grove/graph.gd")

static func _key(c, table:Dictionary, raw:String, create:bool=false) -> String:
	var hit = Graph.match_id(table, raw)
	if hit.has("ambiguous"):
		c._fail("Several entries match “%s”. Use the exact ID, such as %s." % [raw, hit.ambiguous[0]])
		return ""
	if hit.has("id"): return hit.id
	return raw.to_lower() if create else raw

static func _apply(c, ref:Dictionary, mind:Dictionary) -> bool:
	if not ref or c.issue: return true
	if mind.is_empty():
		c._patch(ref,{"mind":null})
		return true
	c._enable_sim()
	c._patch(ref,{"mind":mind})
	return true

static func _read(c, ref:Dictionary) -> Dictionary:
	return c._get_record(ref).get("mind",{}).duplicate(true)

static func parse(c, s:String) -> bool:
	var m = c._match("set (.+?)['’]s (witness radius|(?:starting )?trust) to ("+c.NUMBER+")(?: (met(?:er|re)s?|m))?",s)
	if m:
		var ref = c._find(["actors"],m.get_string(1))
		var mind = _read(c,ref)
		var radius = m.get_string(2).to_lower()=="witness radius"
		if not radius and m.get_string(4): c._fail("Trust has no distance unit.")
		mind["radius" if radius else "trust"] = m.get_string(3).to_float()
		return _apply(c,ref,mind)
	m = c._match("when (.+?) (?:sees|witnesses) me (.+?),? remember ("+c.ID+")(?: and (add|gain|lose|subtract) ("+c.NUMBER+") trust)?",s)
	if m:
		var ref = c._find(["actors"],m.get_string(1))
		var mind = _read(c,ref)
		var steps = c._steps(m.get_string(2))
		if steps.size()!=1:
			c._fail("Describe one event per memory.")
			return true
		var id = _key(c, mind.get("witnesses",{}), m.get_string(3), true)
		if not id: return true
		var change = c._number(m.get_string(5)) if m.get_string(5) else 0
		if m.get_string(4).to_lower() in ["lose","subtract"]: change = -change
		if not mind.has("witnesses"): mind.witnesses = {}
		var rule = mind.witnesses.get(id,{})
		rule.merge({"on":steps[0].on,"target":steps[0].target,"change":change},true)
		mind.witnesses[id] = rule
		return _apply(c,ref,mind)
	m = c._match("when (.+?) remembers ("+c.ID+"),? set (?:flag )?("+c.ID+") true",s)
	if m:
		var ref = c._find(["actors"],m.get_string(1))
		var mind = _read(c,ref)
		var id = _key(c, mind.get("witnesses",{}), m.get_string(2), true)
		if not id: return true
		mind.get_or_add("witnesses",{}).get_or_add(id,{}).flag = m.get_string(3).to_lower()
		return _apply(c,ref,mind)
	m = c._match("when (.+?) trusts me at least (-?[0-9]+),? set (?:flag )?("+c.ID+") true",s)
	if m:
		var ref = c._find(["actors"],m.get_string(1))
		var mind = _read(c,ref)
		mind.bond = {"minimum":c._number(m.get_string(2)),"flag":m.get_string(3).to_lower()}
		return _apply(c,ref,mind)
	m = c._match("give (.+?) (?:a )?goal "+c.NAMED+"("+c.ID+") with priority ("+c.NUMBER+") when (.+?) "+c.DEST,s)
	if m:
		var ref = c._find(["actors"],m.get_string(1))
		var mind = _read(c,ref)
		var goal = c._destination(ref,m,5)
		goal.priority = c._number(m.get_string(3))
		for condition in c._regex(r"(?i)\s+and\s+").sub(m.get_string(4),"\n",true).split("\n"):
			var memory = c._match("remembering ("+c.ID+")(?: for ("+c.NUMBER+") (?:game )?minutes?)?",condition)
			var trust = c._match("trust is at (least|most) (-?[0-9]+)",condition)
			var flag = c._match("(?:flag )?("+c.ID+") is (true|false)",condition)
			if memory and not goal.has("memory"):
				var mid = _key(c, mind.get("witnesses",{}), memory.get_string(1), true)
				if not mid: return true
				goal.memory = mid
				if memory.get_string(2): goal.minutes = c._number(memory.get_string(2))
			elif trust and not goal.has("minimum" if trust.get_string(1).to_lower()=="least" else "maximum"):
				goal["minimum" if trust.get_string(1).to_lower()=="least" else "maximum"] = c._number(trust.get_string(2))
			elif flag and not goal.has("flag"):
				goal.flag = flag.get_string(1).to_lower()
				goal.value = flag.get_string(2).to_lower()=="true"
			else: c._fail("Use distinct conditions such as remembering alarm for 60 minutes and trust is at least 3.")
		if not mind.has("goals"): mind.goals = {}
		var gid = _key(c, mind.get("goals",{}), m.get_string(2), true)
		if not gid: return true
		mind.goals[gid] = goal
		return _apply(c,ref,mind)
	m = c._match(c.CLEAR+"(.+?)['’]s (goal|memory|memory flag for) ("+c.ID+")",s)
	if m:
		var ref = c._find(["actors"],m.get_string(1))
		var mind = _read(c,ref)
		var group = "goals" if m.get_string(2).to_lower()=="goal" else "witnesses"
		var id = _key(c, mind.get(group,{}), m.get_string(3), false)
		if not id: return true
		if m.get_string(2).to_lower()=="memory flag for":
			if not mind.get(group,{}).get(id,{}).erase("flag"): c._fail("No such memory flag on that actor.")
		elif not mind.get(group,{}).erase(id): c._fail("No such rule on that actor.")
		elif mind[group].is_empty(): mind.erase(group)
		return _apply(c,ref,mind)
	m = c._match(c.CLEAR+"(.+?)['’]s (mind|trust flag|witness radius|starting trust)",s)
	if m:
		var ref = c._find(["actors"],m.get_string(1))
		var mind = _read(c,ref)
		var field = m.get_string(2).to_lower()
		if field=="mind": mind.clear()
		else: mind.erase({"trust flag":"bond","witness radius":"radius","starting trust":"trust"}[field])
		return _apply(c,ref,mind)
	return false
