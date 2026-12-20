@tool
extends RefCounted
const Terrain = preload("res://runtime/terrain.gd")
const Settings = preload("res://runtime/settings.gd")
const TYPES = "(meadow|snow|canyon|heath|dune)"
const ZONE = "(?: in (.+?))?"
const RADIUS = " (?:with |and )?(?:a )?radius (?:of )?"

static func _zone(c,label:String)->Dictionary:
	if label.to_lower() in ["","this zone","this scene","the current zone","the current scene"]:
		return {"table":"zones","id":c.zone}
	return c._find(["zones"],label)

static func _apply(c,place:String,patch:Dictionary,feature:String="",remove:bool=false,add:bool=false,kind:String="")->bool:
	var ref=_zone(c,place)
	if ref.is_empty() or not c.issue.is_empty(): return true
	var spec=c._get_record(ref).get("terrain",{"biome":"meadow"}).duplicate(true)
	if feature=="":
		if remove:
			c._patch(ref,{"terrain":null})
			return true
		spec.merge(patch,true)
	else:
		var id=c._key(feature)
		if not c.issue.is_empty(): return true
		var pieces=spec.get("features",[])
		var index=-1
		for i in pieces.size():
			if pieces[i].id==id:
				index=i
				break
		if add:
			if index>=0:
				c._fail("Terrain feature "+id+" already exists. Edit it or use another name.")
				return true
			patch.id=id
			pieces.append(patch)
		elif index<0:
			c._fail("No terrain feature "+id+" in "+ref.id+".")
			return true
		elif kind!="" and kind!="terrain feature" and pieces[index].kind!=("paint" if kind=="patch" else kind):
			c._fail("Terrain feature "+id+" is not a "+kind+".")
			return true
		elif remove:
			pieces.remove_at(index)
		else:
			pieces[index].merge(patch,true)
		spec.features=pieces
	var problem=Terrain.validate(spec,Settings.extent(c.draft))
	if problem: c._fail(problem)
	else: c._patch(ref,{"terrain":spec})
	return true

static func parse(c,s:String)->bool:
	var m=c._match(c.SET+"biome (?:of )?(?:patch |terrain feature )(.+?)"+ZONE+" to "+TYPES,s)
	if m: return _apply(c,m.get_string(2),{"biome":m.get_string(3).to_lower()},m.get_string(1),false,false,"patch")
	m=c._match(c.SET+"(?:(.+?)['’]s biome|biome(?: (?:in|of|for) (.+?))?) to "+TYPES,s)
	if m: return _apply(c,m.get_string(1)+m.get_string(2),{"biome":m.get_string(3).to_lower()})
	m=c._match(c.SET+"(?:maximum |walking )?slope(?: (?:in|of|for) (.+?))? to ("+c.NUMBER+") ?(?:degrees?|°)",s)
	if m: return _apply(c,m.get_string(1),{"slope":float(m.get_string(2))})
	m=c._match(c.CLEAR+"terrain(?: (?:in|from|of) (.+))?",s)
	if m: return _apply(c,m.get_string(1),{},"",true)
	var feature="(terrain feature|hill|basin|pad|patch) "
	m=c._match(c.CLEAR+feature+"(.+?)(?: (?:in|from) (.+))?",s)
	if m: return _apply(c,m.get_string(3),{},m.get_string(2),true,false,m.get_string(1).to_lower())
	var number="("+c.NUMBER+")"+c.LENGTH
	m=c._match(c.SET+"(height|depth|elevation|radius) of (?:terrain feature )?(.+?)"+ZONE+" to "+number,s)
	if m:
		var field="radius" if m.get_string(1).to_lower()=="radius" else "height"
		var kind="basin" if m.get_string(1).to_lower()=="depth" else ""
		return _apply(c,m.get_string(3),{field:float(m.get_string(4))},m.get_string(2),false,false,kind)
	m=c._match("move "+feature+"(.+?)"+ZONE+" to "+c.COORDS,s)
	if m: return _apply(c,m.get_string(3),{"pos":c._xy(m,4)},m.get_string(2),false,false,m.get_string(1).to_lower())
	m=c._match("(?:paint|add|create) (?:a )?"+TYPES+" patch "+c.NAMED+"(.+?)"+ZONE+" at "+c.COORDS+RADIUS+number,s)
	if m:
		return _apply(c,m.get_string(3),{"kind":"paint","biome":m.get_string(1).to_lower(),"pos":c._xy(m,4),"radius":float(m.get_string(6))},m.get_string(2),false,true)
	m=c._match("(?:(?:raise|add|create|build|dig|carve|flatten|place) (?:a )?)(hill|basin|pad) "+c.NAMED+"(.+?)"+ZONE+" at "+c.COORDS+" (?:by |to |at )?"+number+"(?: high| deep)?"+RADIUS+number,s)
	if m:
		return _apply(c,m.get_string(3),{"kind":m.get_string(1).to_lower(),"pos":c._xy(m,4),"height":float(m.get_string(6)),"radius":float(m.get_string(7))},m.get_string(2),false,true)
	return false
