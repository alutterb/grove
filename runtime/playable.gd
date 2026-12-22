@tool
extends RefCounted
## Read a private copy for rendering and simulation. Never save this copy or
## use it as the base of an edit. Unknown fields stay on the original records.
const Forge=preload("res://runtime/forge.gd")
const Rig=preload("res://runtime/rig.gd")
const Finish=preload("res://runtime/finish.gd")
const Levels=preload("res://runtime/levels.gd")
const Goals=preload("res://runtime/goals.gd")
const Terrain=preload("res://runtime/terrain.gd")
const Settings=preload("res://runtime/settings.gd")
const Navigation=preload("res://runtime/navigation.gd")

const LIMIT = 1_000_000_000
const SKILLS = {"speech": 1, "combat": 1, "repair": 1}
const COLORS = {"blue":"#277dff","red":"#ff4943","teal":"#35e9dc","gold":"#ffb632","green":"#61bd67","violet":"#a783fb","white":"#faffff","yellow":"#ffe067","orange":"#ff8429","purple":"#923ada","pink":"#ff7fa5"}

static func _number(n)->bool:
	return (n is int or n is float) and is_finite(n)

static func numbers(v, size:int)->bool:
	return v is Array and v.size()==size and v.all(_number)

static func is_id(s)->bool:
	# Godot replaces these characters in node names. A dot also separates table and ID.
	return (s is String or s is StringName) and not String(s).is_empty() and String(s).validate_node_name()==String(s)

static func whole(n, low:float=-LIMIT, high:float=LIMIT)->bool:
	return _number(n) and n>=low and n<=high and floor(n)==n

static func entry(w:Dictionary, group:String, id, value)->bool:
	if not (id is String or id is StringName): return false
	match group:
		"items": return w.items.has(id) and whole(value)
		"skills": return SKILLS.has(id) and whole(value)
		"rep": return w.factions.has(id) and whole(value)
		"flags": return is_id(id) and value is bool
		"quests":
			if not w.quests.has(id) or not value is String: return false
			var stages=w.quests[id].get("stages")
			return value=="none" or (stages is Dictionary and stages.has(value))
	return false

static func _numeric(o:Dictionary,fields:Array):
	for key in fields:
		if o.has(key) and not _number(o[key]): o.erase(key)

static func _count(o:Dictionary,key:String):
	if o.has(key): o[key]=int(o[key]) if o[key]>=0 and o[key]<=LIMIT else LIMIT

static func _inside(w:Dictionary,pos:Array):
	var extent=Settings.extent(w)
	for i in 2:
		if absf(pos[i])>extent: pos[i]=clampf(pos[i],-extent,extent)

static func _transform(o:Dictionary):
	_numeric(o,["yaw","scale"])
	if o.get("scale",1)<=0: o.erase("scale")

static func _links(w:Dictionary,o:Dictionary):
	if o.has("dialogue") and not w.dialogue.has(o.dialogue): o.erase("dialogue")
	if o.has("faction") and not w.factions.has(o.faction): o.erase("faction")
	if o.has("room_id") and not Levels.is_room(w.props.get(o.room_id)): o.erase("room_id")

static func _effects(w:Dictionary,o:Dictionary):
	for field in ["requires","effects","failure","retry"]:
		var values=o.get(field)
		if not values is Dictionary:
			o.erase(field)
			continue
		for group in values.keys():
			if group in ["xp","heal"] and field!="requires":
				if not whole(values[group]): values.erase(group)
				continue
			if group not in ["flags","items","skills","rep","quests"] or not values[group] is Dictionary:
				values.erase(group)
				continue
			var entries=values[group]
			for id in entries.keys():
				if not entry(w,group,id,entries[id]): entries.erase(id)

# Copies for readers of an authored mesh or rig. Fields left out take defaults.
static func mesh_defaults(mesh:Dictionary)->Dictionary:
	mesh=mesh.duplicate(true)
	var profile=mesh.get("profile")
	if profile=="custom" or Forge.PROFILES.has(profile): mesh.merge(Forge.recipe(profile))
	if profile=="atelier" and mesh.get("kind") is String:
		var defaults=Forge.Atelier.recipe(mesh.kind,int(mesh.seed) if _number(mesh.get("seed")) else 0,"lagoon")
		mesh.merge(defaults)
		if defaults.has("design") and mesh.design is Dictionary: mesh.design.merge(defaults.design)
	return mesh

static func rig_defaults(rig:Dictionary)->Dictionary:
	rig=rig.duplicate(true)
	if rig.get("motion") is Dictionary:
		rig.motion.merge(Rig.Retarget.create(rig,""))
		if rig.motion.source is Dictionary: rig.motion.source.merge(Rig.Retarget.create(rig.motion.source,"").source)
	return rig

static func _mesh(mesh)->bool:
	if not mesh is Dictionary: return false
	if Forge.validate(mesh): return false
	if mesh.profile=="atelier" and mesh.kind=="assembly" and Forge.triangles(mesh)==0: return false
	return true

static func prop(w:Dictionary,id:String,p:Dictionary)->Dictionary:
	p=p.duplicate(true)
	p.name=str(p.get("name",id))
	if not numbers(p.get("pos"),2): p.pos=[0,0]
	if not p.has("zone"): p.zone=w.start
	if not p.get("kind") is String: p.kind=""
	_numeric(p,["arrival_elevation","elevation"])
	if p.has("arrival_elevation"): p.arrival_elevation=minf(p.arrival_elevation,512)
	if p.has("count") and not whole(p.count,1): p.erase("count")
	_transform(p)
	_links(w,p)
	_effects(w,p)
	if not numbers(p.get("arrival"),2): p.erase("arrival")
	else: _inside(w,p.arrival)
	if p.kind=="portal" and not w.zones.has(p.get("to")): p.kind=""
	if p.kind=="pickup" and not w.items.has(p.get("item")): p.kind=""
	_prop_art(p)
	return p

static func _prop_art(p:Dictionary):
	if not numbers(p.get("box_size"),3) or p.box_size.any(func(v):return v<=0): p.erase("box_size")
	if p.get("mesh") is Dictionary: p.mesh=mesh_defaults(p.mesh)
	if not _mesh(p.get("mesh")):
		p.erase("mesh")
		p.erase("lod")
	if p.has("finish") and Finish.validate(p.finish): p.erase("finish")
	var lod=p.get("lod")
	if not lod is Dictionary or not _number(lod.get("near")) or not _number(lod.get("far")) or p.get("mesh",{}).get("profile") in ["glb","scene"]:
		p.erase("lod")
	if p.get("color") is String and COLORS.has(p.color): p.color=COLORS[p.color]
	if p.has("color") and (not p.color is String or not Color.html_is_valid(p.color)): p.erase("color")
	var kind=p.get("kind","")
	if kind=="level":
		if not p.get("level") is Dictionary or p.level.get("shape") not in Levels.SHAPES:
			p.kind=""
			kind=""
		else:
			p.merge({"elevation":0})
			_numeric(p.level,["width","depth","rise"])
			p.level.merge({"width":10,"depth":8,"rise":4})
			if p.level.width<=0 or p.level.depth<=0 or p.level.rise<=0:
				p.kind=""
				kind=""
			if not p.level.get("doors") is Array: p.level.erase("doors")
			for field in ["floor_finish","wall_finish"]:
				if not Levels.Kit.TINTS.has(p.level.get(field)): p.level.erase(field)
	if kind!="level": p.erase("level")
	if kind=="building" and not p.get("building") is Dictionary:
		p.kind=""
		kind=""
	if kind!="building": p.erase("building")
	else:
		_numeric(p.building,["width","depth","height","door_width"])
		if not p.building.get("doors") is Array: p.building.erase("doors")
	for field in ["building","level"]:
		if not p.has(field): continue
		var spec=p[field]
		if spec.get("style") not in Levels.Architecture.STYLES: spec.erase("style")
		# Wall trim, decking and stairs emit repeated geometry per metre.
		for axis in ["width","depth","height","rise"]:
			if spec.get(axis,0)>Forge.MAX_TRIANGLES:
				p.erase(field)
				p.kind=""
				kind=""
				break
	var modeled=p.has("mesh") and kind not in ["level","building"]
	if modeled or (kind!="box" and (Navigation.SIZE.has(kind) or kind in ["portal","pickup","bridge","level","building"])): p.erase("box_size")
	if not modeled: p.erase("solid")

static func mind(spec:Dictionary):
	_numeric(spec,["trust","radius"])
	var bond=spec.get("bond")
	if not bond is Dictionary or not is_id(bond.get("flag")) or not _number(bond.get("minimum")):
		spec.erase("bond")
	if not spec.get("witnesses") is Dictionary: spec.erase("witnesses")
	for id in spec.get("witnesses",{}).keys():
		var r=spec.witnesses[id]
		if not r is Dictionary or not Goals.TARGETS.has(r.get("on")) or not r.get("target") is String:
			spec.witnesses.erase(id)
			continue
		_numeric(r,["change"])
		if not is_id(r.get("flag")): r.erase("flag")
	if not spec.get("goals") is Dictionary: spec.erase("goals")
	for id in spec.get("goals",{}).keys():
		var g=spec.goals[id]
		if not g is Dictionary or not g.get("zone") is String or not numbers(g.get("pos"),2):
			spec.goals.erase(id)
			continue
		_numeric(g,["minimum","maximum","priority","minutes","elevation"])
		g.merge({"priority":0,"value":true})
		g.activity=str(g.get("activity",""))
		if not g.get("flag") is String: g.erase("flag")
		if not g.get("memory") is String: g.erase("minutes")

static func diplomacy(w:Dictionary,spec:Dictionary):
	_numeric(spec,["hops"])
	if not spec.get("pacts") is Dictionary: spec.erase("pacts")
	for id in spec.get("pacts",{}).keys():
		var p=spec.pacts[id]
		if not is_id(id) or not p is Dictionary or not w.factions.has(p.get("a")) or not w.factions.has(p.get("b")):
			spec.pacts.erase(id)
		elif not _number(p.get("conflict")) or not _number(p.get("alliance")):
			spec.pacts.erase(id)

static func exchange(w:Dictionary,cfg:Dictionary):
	if not w.items.has(cfg.get("currency")): cfg.erase("currency")
	if cfg.get("caps") is Dictionary:
		_numeric(cfg.caps,cfg.caps.keys())
		for id in cfg.caps.keys():
			if cfg.caps[id]<0: cfg.caps.erase(id)
	else: cfg.erase("caps")
	if not cfg.get("stations") is Dictionary: cfg.erase("stations")
	for key in cfg.get("stations",{}).keys():
		var ref=str(key).split(".")
		var station=cfg.stations[key]
		if ref.size()!=2 or ref[0] not in ["actors","props"] or not w[ref[0]].has(ref[1]) or not station is Dictionary:
			cfg.stations.erase(key)
			continue
		_numeric(station,["till"])
		if station.has("till"): station.till=int(clampf(station.till,0,LIMIT))
		for group in ["recipes","offers"]:
			if not station.get(group) is Dictionary: station.erase(group)
			for item in station.get(group,{}).keys():
				var entry=station[group][item]
				if not entry is Dictionary or not w.items.has(item):
					station[group].erase(item)
					continue
				_effects(w,entry)
				_numeric(entry,["price","stock","count","buyback"])
				if group=="offers":
					if not cfg.has("currency") or not entry.has("price"): station.offers.erase(item)
					else:
						entry.merge({"stock":0})
						_count(entry,"stock")
				elif not entry.get("ingredients") is Dictionary:
					station.recipes.erase(item)
				else:
					entry.merge({"count":1})
					for input in entry.ingredients:
						if not w.items.has(input) or not _number(entry.ingredients[input]):
							station.recipes.erase(item)
							break

static func _actor(w:Dictionary,a:Dictionary):
	if a.get("patrol") is Array:
		a.patrol=a.patrol.filter(func(pt):return numbers(pt,2) or numbers(pt,3))
	else: a.erase("patrol")
	if a.get("schedule") is Array:
		a.schedule=a.schedule.filter(func(s):return s is Dictionary and w.zones.has(s.get("zone")) and numbers(s.get("pos"),2) and (s.get("at") is int or s.get("at") is float))
		for stop in a.schedule: stop.activity=str(stop.get("activity",""))
		if not a.schedule: a.erase("schedule")
	else: a.erase("schedule")
	var r=a.get("reaction")
	if r is Dictionary and r.has_all(["flag","value"]) and w.zones.has(r.get("zone")) and numbers(r.get("pos"),2):
		r.activity=str(r.get("activity",""))
	else: a.erase("reaction")
	if a.get("mind") is Dictionary:
		mind(a.mind)
		for id in a.mind.get("goals",{}).keys():
			if not w.zones.has(a.mind.goals[id].zone): a.mind.goals.erase(id)
	else: a.erase("mind")
	_expression(a)
	if not a.get("voice") is Dictionary: a.erase("voice")
	_rig(w,a)

static func _rig(w:Dictionary,a:Dictionary):
	var rig=a.get("rig")
	if not rig is Dictionary:
		a.erase("rig")
		return
	_numeric(rig,["width","leg_ratio","height"])
	for k in Rig.ENUM:
		if rig.has(k) and rig[k] not in Rig.ENUM[k]: rig.erase(k)
	for field in ["skin","hair"]:
		if rig.has(field) and (not rig[field] is String or not Color.html_is_valid(rig[field])): rig.erase(field)
	var reach=rig.get("reach")
	if not reach is Dictionary or not w.get("props",{}).has(reach.get("prop")) or not reach.has("hand") or not _number(reach.get("height")): rig.erase("reach")
	var accessory=rig.get("accessory")
	if not accessory is Dictionary or not Rig.SOCKETS.has(accessory.get("socket")) or not Rig.SLOTS.has(accessory.get("item")) or not accessory.get("color") is String or not Color.html_is_valid(accessory.color): rig.erase("accessory")
	rig=rig_defaults(rig)
	a.rig=rig
	if rig.has("motion") and Rig.Retarget.validate(rig.motion): rig.erase("motion")

# Drawing, triangle accounting and play cleanup share this choice. A mesh
# replaces the visible body, just as it replaces a prop's kit mesh.
static func enemy_body(def:Dictionary)->String:
	if def.has("mesh"): return "props"
	if def.has("rig") or def.get("kind")=="actor": return "actors"
	if def.has("box_size"): return "props"
	var kind=def.get("kind","")
	if kind=="" or kind=="drone": return "enemies"
	return "props"

# Enemy art has no prop interactions, patrols or schedules.
static func enemy_art(w:Dictionary,o:Dictionary):
	_rig(w,o)
	_expression(o)
	if o.has("kind") and not o.kind is String: o.erase("kind")
	if o.has("kind") or o.has("mesh") or o.has("box_size") or o.has("finish") or o.has("lod") or o.has("level") or o.has("building"):
		_prop_art(o)
	if o.get("color") is String and COLORS.has(o.color): o.color=COLORS[o.color]
	if o.has("color") and (not o.color is String or not Color.html_is_valid(o.color)): o.erase("color")
	var body=enemy_body(o)
	if body!="props":
		for field in ["finish","lod","box_size","solid","building","level"]: o.erase(field)
	if body!="actors":
		o.erase("rig")
		o.erase("expression")
	o.erase("elevation")

static func _expression(o:Dictionary):
	if not o.get("expression") is Dictionary:
		o.erase("expression")
		return
	_numeric(o.expression,["intensity"])
	if not o.expression.get("mood") is String: o.expression.erase("mood")

static func _line(o:Dictionary):
	_expression(o)
	if not o.get("speaker") is String: o.erase("speaker")
	if not o.get("text") is String: o.erase("text")
	if not o.get("translations") is Dictionary:
		o.erase("translations")
		return
	for tag in o.translations.keys():
		var entry=o.translations[tag]
		if not entry is Dictionary:
			o.translations.erase(tag)
			continue
		if not entry.get("choices") is Dictionary: entry.erase("choices")
		for field in ["text","name"]:
			if not entry.get(field) is String: entry.erase(field)

static func dialogue(node:Dictionary):
	node.text=str(node.get("text",""))
	if not node.get("choices") is Array: node.choices=[]
	node.choices=node.choices.filter(func(c):return c is Dictionary)
	for c in node.choices: c.merge({"label":""})
	_line(node)
	if node.get("variants") is Array:
		node.variants=node.variants.filter(func(v):return v is Dictionary)
		for variant in node.variants: _line(variant)
	else: node.erase("variants")

static func world(source:Dictionary)->Dictionary:
	var w=source.duplicate(true)
	if not w.get("start") is String: w.start="main"
	if not w.zones.has(w.start): w.zones[w.start]={"name":w.start}
	if not numbers(w.get("spawn"),2): w.spawn=[0,7]
	w.title=str(w.get("title",""))
	_inside(w,w.spawn)
	_numeric(w,["spawn_elevation"])
	if w.has("spawn_elevation"): w.spawn_elevation=minf(w.spawn_elevation,512)
	for key in ["simulation","modules","builds","textures","bindings","components","exchange","saves","lore","diplomacy","localization","memory"]:
		if not w.get(key) is Dictionary: w.erase(key)
	if not w.get("theme") is Dictionary: w.theme={}
	if w.has("simulation"):
		if _number(w.simulation.get("start")): w.simulation.start=fposmod(w.simulation.start,1440)
		if _number(w.simulation.get("rate")) and w.simulation.rate<0: w.simulation.erase("rate")
	if w.has("saves"):
		_numeric(w.saves,["autosaves","interval"])
		if w.saves.get("slots") is Array: w.saves.slots=w.saves.slots.filter(func(label):return label is String)
		else: w.saves.erase("slots")
	if w.has("lore") and preload("res://runtime/lore.gd").validate(w.lore): w.erase("lore")
	for table in ["actors","props","items","enemies","zones","factions","quests","goals","dialogue","scripts"]:
		for id in w.get(table,{}):
			var o=w[table][id]
			if table!="dialogue": o.name=str(o.get("name",id))
			if table in ["actors","props","enemies"]:
				o.merge({"pos":[0,0],"zone":w.start})
				if not numbers(o.pos,2): o.pos=[0,0]
				_links(w,o)
				_transform(o)
			_numeric(o,["speed","elevation","range","hp","damage","value","drift"])
			match table:
				"actors": _actor(w,o)
				"props": w.props[id]=prop(w,id,o)
				"zones":
					var t=o.get("terrain")
					if not t is Dictionary or t.get("biome") not in Terrain.BIOMES: o.erase("terrain")
					elif t.has("features"):
						_numeric(t,["slope"])
						if not t.features is Array: t.erase("features")
						else: t.features=t.features.filter(func(f):return f is Dictionary and numbers(f.get("pos"),2) and _number(f.get("radius")) and f.radius>0 and (f.get("kind") in ["hill","basin","pad"] and _number(f.get("height")) or f.get("kind")=="paint" and f.get("biome") in Terrain.BIOMES))
				"factions":
					if o.get("links") is Dictionary:
						_numeric(o.links,o.links.keys())
						for target in o.links.keys():
							if not w.factions.has(target): o.links.erase(target)
					else: o.erase("links")
				"items":
					o.merge({"kind":""})
					if o.get("weapon") is Dictionary:
						_numeric(o.weapon,["magazine","reserve","reload","range","speed","gravity","critical","cooldown","stun"])
						for key in ["magazine","reserve"]: _count(o.weapon,key)
				"enemies":
					enemy_art(w,o)
					if o.has("hp"): o.hp=clampf(o.hp,1,LIMIT)
					if o.get("tactics") is Dictionary: _numeric(o.tactics,["speed","fov","reach","memory","interval"])
					if o.get("drops") is Dictionary:
						for item in o.drops.keys():
							if not entry(w,"items",item,o.drops[item]) or o.drops[item]<=0: o.drops.erase(item)
					else: o.erase("drops")
				"quests":
					if not o.get("stages") is Dictionary: o.stages={}
					if not o.get("end") is Array: o.end=[]
				"goals":
					if not o.get("steps") is Array: o.steps=[]
					o.steps=o.steps.filter(func(s):return s is Dictionary and Goals.TARGETS.has(s.get("on")) and s.get("target") is String)
					for step in o.steps: step.merge({"label":step.target})
					_effects(w,o)
					if o.steps and o.get("timer") is Dictionary and _number(o.timer.get("seconds")) and o.timer.seconds>0:
						_effects(w,o.timer)
						for action in Goals.Deadlines.CONTROLS:
							if not w.props.has(o.timer.get(action)): o.timer.erase(action)
					else: o.erase("timer")
				"dialogue":
					dialogue(o)
					for c in o.choices:
						if not w.dialogue.has(c.get("next")): c.erase("next")
						_effects(w,c)
					for variant in o.get("variants",[]): _effects(w,variant)
	if w.has("builds"):
		_numeric(w.builds,["budget","step"])
		w.builds.merge({"budget":0,"step":100})
		if not w.builds.get("profiles") is Dictionary: w.builds.profiles={}
		for id in w.builds.profiles.keys():
			var profile=w.builds.profiles[id]
			if not profile is Dictionary:
				w.builds.profiles.erase(id)
				continue
			profile.merge({"name":id})
			if not profile.get("skills") is Dictionary: profile.skills={}
			_numeric(profile.skills,profile.skills.keys())
			if not profile.get("perks") is Array: profile.erase("perks")
			else: profile.perks=profile.perks.filter(func(p):return p is Dictionary and p.has_all(["name","stat"]) and _number(p.get("level")) and _number(p.get("amount")))
	for id in w.get("bindings",{}).keys():
		var b=w.bindings[id]
		if not b is Dictionary or not w.get("components",{}).has(b.get("component")) or not w.props.has(id) or w.props[id].kind in ["portal","pickup"]:
			w.bindings.erase(id)
		elif b.get("params") is Dictionary: _numeric(b.params,b.params.keys())
		else: b.erase("params")
	if w.has("exchange"): exchange(w,w.exchange)
	if w.has("diplomacy"): diplomacy(w,w.diplomacy)
	if w.has("textures") and preload("res://runtime/texture_settings.gd").validate(w.textures): w.erase("textures")
	return w
