@tool
extends RefCounted
## One project field carries all build rules. Never mutate earlier operations.
const ATTR = "(speech|repair|combat|damage|armor|armour)"
const Graph = preload("res://addons/grove/graph.gd")

static func _lookup(c,cfg:Dictionary,raw:String)->String:
	var v=c._text(raw).strip_edges()
	var bracketed=v.begins_with("[") and v.ends_with("]")
	var key=v.substr(1,v.length()-2) if bracketed else v
	var hit=Graph.match_id(cfg.profiles,key,not bracketed)
	if hit.has("id"): return hit.id
	c._fail("Choose one existing build by name or [id].")
	return ""

static func _allocation(c,raw:String)->Dictionary:
	var points={}
	if raw.to_lower() in ["no points","none"]:return points
	var clean=c._regex("\\s*(?:,\\s*(?:and\\s+)?|\\s+and\\s+)").sub(raw,",",true)
	for text in clean.split(","):
		var p=c._match("([0-9]{1,3}) (speech|combat|repair)(?: points?)?",text.strip_edges())
		if not p:
			c._fail("Try 2 speech and 2 repair.")
			return {}
		var stat=p.get_string(2).to_lower()
		if points.has(stat):c._fail("Assign points to "+stat+" just once.")
		points[stat]=int(p.get_string(1))
	return points

static func parse(c,s:String)->bool:
	var lower=s.to_lower()
	if "build" not in lower and "perk" not in lower and "level" not in lower and "allocate" not in lower:
		return false
	if c._match("(?:clear|remove|reset) (?:all )?(?:player )?builds",s):
		c._project({"builds":null})
		c.draft.erase("builds")
		return true
	var cfg=c.draft.get("builds",{"budget":4,"step":50,"profiles":{}}).duplicate(true)
	var m=c._match("set (?:the )?(?:player )?build (?:point )?budget to ([0-9]{1,5})(?: points?)?",s)
	if m:
		cfg.budget=int(m.get_string(1))
		c._project({"builds":cfg})
		return true
	m=c._match("set (?:each level|xp per level|level cost) to ([0-9]{1,9})(?: xp)?",s)
	if m:
		cfg.step=int(m.get_string(1))
		c._project({"builds":cfg})
		return true
	m=c._match("(?:add|create) (?:a )?(?:player )?build (?:named |called )?(.+?) with (.+)",s)
	if m:
		var label=c._name(m.get_string(1))
		if cfg.profiles.has(label.id): c._fail("Build already exists. Use Allocate to change its starting points.")
		cfg.profiles[label.id]={"name":label.name,"skills":_allocation(c,m.get_string(2))}
		c._project({"builds":cfg})
		return true
	m=c._match("allocate (.+?) to (?:the )?build (.+)",s)
	if m:
		var id=_lookup(c,cfg,m.get_string(2))
		if id!="": cfg.profiles[id].skills=_allocation(c,m.get_string(1))
		c._project({"builds":cfg})
		return true
	m=c._match("at level ([0-9]{1,4}),? give (?:the build )?(.+?) (?:a )?perk (?:named |called )?(.+?) for ([0-9]{1,4}) "+ATTR,s)
	if m:
		var id=_lookup(c,cfg,m.get_string(2))
		if id!="":
			var p=cfg.profiles[id]
			var perks=p.get("perks",[])
			var name=c._text(m.get_string(3))
			var next={"level":int(m.get_string(1)),"name":name,"stat":m.get_string(5).to_lower().replace("armour","armor"),"amount":int(m.get_string(4))}
			var found=false
			for i in perks.size():
				if perks[i].name.to_lower()==name.to_lower():
					perks[i]=next
					found=true
			if not found: perks.append(next)
			p.perks=perks
		c._project({"builds":cfg})
		return true
	m=c._match("remove (?:the )?perk (.+?) from (?:the build )?(.+)",s)
	if m:
		var id=_lookup(c,cfg,m.get_string(2))
		if id!="":
			var p=cfg.profiles[id]
			var perks=p.get("perks",[])
			var before=perks.size()
			var name=c._text(m.get_string(1))
			for i in perks.size():
				if perks[i].name.to_lower()==name.to_lower():
					perks.remove_at(i)
					break
			if perks.size()==before: c._fail("No matching perk on "+p.name+".")
			if perks.is_empty(): p.erase("perks")
		c._project({"builds":cfg})
		return true
	m=c._match("(?:delete|remove) (?:the )?(?:player )?build (.+)",s)
	if m:
		var id=_lookup(c,cfg,m.get_string(1))
		if id!="": cfg.profiles.erase(id)
		c._project({"builds":cfg})
		return true
	return false
