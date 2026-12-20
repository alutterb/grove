@tool
extends RefCounted
const Residents = preload("res://runtime/residents.gd")
const Settings = preload("res://runtime/settings.gd")

static func _apply(c, ref:Dictionary, mind:Dictionary) -> bool:
	if not ref or c.issue: return true
	if mind.is_empty():
		c._patch(ref,{"mind":null})
		return true
	var error = Residents.validate(mind, Settings.extent(c.draft))
	if error: c._fail(error)
	else:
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
	m = c._match("when (.+?) (?:sees|witnesses) me (.+?),? remember ("+c.ID+")(?: and (add|gain|lose|subtract) ([0-9]+) trust)?",s)
	if m:
		var ref = c._find(["actors"],m.get_string(1))
		var mind = _read(c,ref)
		var steps = c._steps(m.get_string(2))
		if steps.size()!=1:
			c._fail("Describe one event per memory.")
			return true
		var id = m.get_string(3).to_lower()
		var change = int(m.get_string(5)) if m.get_string(5) else 0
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
		var id = m.get_string(2).to_lower()
		if not mind.get("witnesses",{}).has(id): c._fail("Create the memory first.")
		else: mind.witnesses[id].flag = m.get_string(3).to_lower()
		return _apply(c,ref,mind)
	m = c._match("when (.+?) trusts me at least (-?[0-9]+),? set (?:flag )?("+c.ID+") true",s)
	if m:
		var ref = c._find(["actors"],m.get_string(1))
		var mind = _read(c,ref)
		mind.bond = {"minimum":int(m.get_string(2)),"flag":m.get_string(3).to_lower()}
		return _apply(c,ref,mind)
	m = c._match("give (.+?) (?:a )?goal "+c.NAMED+"("+c.ID+") with priority ([0-9]+) when (.+?) "+c.DEST,s)
	if m:
		var ref = c._find(["actors"],m.get_string(1))
		var mind = _read(c,ref)
		var goal = c._destination(ref,m,5)
		goal.priority = int(m.get_string(3))
		for condition in m.get_string(4).to_lower().split(" and "):
			var memory = c._match("remembering ("+c.ID+")(?: for ([0-9]+) (?:game )?minutes?)?",condition)
			var trust = c._match("trust is at (least|most) (-?[0-9]+)",condition)
			var flag = c._match("(?:flag )?("+c.ID+") is (true|false)",condition)
			if memory and not goal.has("memory"):
				goal.memory = memory.get_string(1)
				if memory.get_string(2): goal.minutes = int(memory.get_string(2))
			elif trust and not goal.has("minimum" if trust.get_string(1)=="least" else "maximum"):
				goal["minimum" if trust.get_string(1)=="least" else "maximum"] = int(trust.get_string(2))
			elif flag and not goal.has("flag"):
				goal.flag = flag.get_string(1)
				goal.value = flag.get_string(2)=="true"
			else: c._fail("Use distinct conditions such as remembering alarm for 60 minutes and trust is at least 3.")
		if not mind.has("goals"): mind.goals = {}
		mind.goals[m.get_string(2).to_lower()] = goal
		return _apply(c,ref,mind)
	m = c._match(c.CLEAR+"(.+?)['’]s (goal|memory|memory flag for) ("+c.ID+")",s)
	if m:
		var ref = c._find(["actors"],m.get_string(1))
		var mind = _read(c,ref)
		var group = "goals" if m.get_string(2).to_lower()=="goal" else "witnesses"
		if m.get_string(2).to_lower()=="memory flag for":
			var id = m.get_string(3).to_lower()
			if not mind.get(group,{}).get(id,{}).erase("flag"): c._fail("No such memory flag on that actor.")
		elif not mind.get(group,{}).erase(m.get_string(3).to_lower()): c._fail("No such rule on that actor.")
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
