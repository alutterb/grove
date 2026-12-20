@tool
extends RefCounted

const Diplomacy = preload("res://runtime/diplomacy.gd")

static func _spec(c) -> Dictionary:
	var spec = c.draft.get("diplomacy",{}).duplicate(true)
	if not spec.has("pacts"): spec.pacts = {}
	return spec

static func _write(c, spec: Dictionary) -> bool:
	if not c.issue.is_empty(): return true
	var problem = Diplomacy.validate(spec)
	if not problem.is_empty():
		c._fail(problem)
		return true
	if not c.draft.get("simulation",{}).has("factions"):
		c._set_sim("factions",true)
	c._project({"diplomacy":spec})
	return true

static func _change(c, name: String, key: String, value = null) -> bool:
	var spec = _spec(c)
	var id = c._key(name)
	if not spec.pacts.has(id):
		c._fail("Track relations for %s first." % id)
		return true
	if key.is_empty():
		spec.pacts.erase(id)
	elif value == null:
		spec.pacts[id].erase(key)
	else:
		spec.pacts[id][key] = value
	return _write(c,spec)

static func parse(c, s: String) -> bool:
	if c._match("(?:clear|reset|remove) diplomacy",s):
		c._project({"diplomacy":null})
		return true
	var m = c._match("(?:propagate reputation (?:up to |for )?|set reputation propagation to )([0-9]+) hops?",s)
	if m:
		var spec = _spec(c)
		spec.hops = int(m.get_string(1))
		return _write(c,spec)
	m = c._match("track (?:relations|diplomacy) between (.+?) and (.+?) as (.+)",s)
	if m:
		var spec = _spec(c)
		var id = c._key(m.get_string(3))
		if spec.pacts.has(id):
			c._fail("Pact %s already exists. Edit its thresholds or remove it first." % id)
			return true
		spec.pacts[id] = {"a":c._id("factions",m.get_string(1)),"b":c._id("factions",m.get_string(2)),"conflict":10,"alliance":5}
		return _write(c,spec)
	m = c._match("set (.+?)['’]s (conflict|alliance) threshold to ([0-9]+)",s)
	if m: return _change(c,m.get_string(1),m.get_string(2).to_lower(),int(m.get_string(3)))
	m = c._match("use (.+?) as (?:the )?ceasefire flag for (.+)",s)
	if m: return _change(c,m.get_string(2),"truce",c._key(m.get_string(1)))
	m = c._match("(?:clear|remove) (?:the )?ceasefire flag (?:for|from) (.+)",s)
	if m: return _change(c,m.get_string(1),"truce")
	m = c._match("(?:remove pact|stop tracking relations for) (.+)",s)
	if m: return _change(c,m.get_string(1),"")
	return false
