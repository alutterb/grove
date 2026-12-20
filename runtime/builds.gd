@tool
extends RefCounted
## Character presets do not alter the counters used by earned-skill effects.
## All modifiers are derived at read time, including immediately after loading.
const SKILLS = ["speech","repair","combat"]
const STATS = ["speech","repair","combat","damage","armor"]
const MAX_LEVEL = 100
const MAX_PROFILES = 12
const MAX_PERKS = 24

static func _integer(n:Variant, low:int, high:int)->bool:
	return (n is int or n is float) and is_finite(n) and floor(n)==n and low<=n and n<=high

static func _name(n:Variant)->bool:
	return n is String and not n.strip_edges().is_empty() and n.length()<=48 and not n.contains("\n") and not n.contains("\r")

static func valid_points(points:Variant,budget:int)->bool:
	if not points is Dictionary or points.size()>SKILLS.size(): return false
	var used = 0
	for k in points:
		if k not in SKILLS or not _integer(points[k],0,budget): return false
		used += int(points[k])
	return used<=budget

static func validate(value:Variant)->String:
	if not value is Dictionary or value.size()!=3 or not value.has_all(["budget","step","profiles"]):
		return "Expected a build point budget, XP step and profiles."
	if not _integer(value.budget,1,30): return "Set the build budget to 1–30 whole points."
	if not _integer(value.step,1,100000): return "Set each level to 1–100000 XP."
	if not value.profiles is Dictionary or value.profiles.size()>MAX_PROFILES:
		return "Use a dictionary with at most %d player builds."%MAX_PROFILES
	var pattern = RegEx.create_from_string("^[a-z][a-z0-9_]{0,47}\\z")
	for id in value.profiles:
		if not (id is String or id is StringName) or pattern.search(id)==null:
			return "Invalid build ID."
		var p = value.profiles[id]
		if not p is Dictionary or not p.has_all(["name","skills"]) or p.size()!=2+int(p.has("perks")) or not _name(p.name):
			return "Build %s needs a name up to 48 characters, skills and optional perks."%id
		if not valid_points(p.skills,int(value.budget)):
			return "Build %s needs nonnegative whole speech, combat and repair points within the %d-point budget."%[id,value.budget]
		var perks = p.get("perks",[])
		if not perks is Array or perks.size()>MAX_PERKS:
			return "Use up to %d perks for %s."%[MAX_PERKS,id]
		var names = {}
		for perk in perks:
			if not perk is Dictionary or perk.size()!=4 or not perk.has_all(["name","level","stat","amount"]) or not _name(perk.name):
				return "Build %s needs each perk to have a name up to 48 characters, level, stat and amount."%id
			if not _integer(perk.level,1,MAX_LEVEL) or not _integer(perk.amount,1,100) or perk.stat not in STATS:
				return "For %s, choose a level from 1 to 100 and a bonus of 1–100 speech, repair, combat, damage or armor."%perk.name
			if names.has(perk.name.to_lower()): return "Repeated perk name %s in build %s."%[perk.name,id]
			names[perk.name.to_lower()]=true
	return ""

static func enabled(w:Dictionary)->bool:
	return w.has("builds") and w.get("modules",{}).get("progression",true) and not w.builds.profiles.is_empty()

static func ids(w:Dictionary)->Array:
	if not enabled(w): return []
	var keys=w.builds.profiles.keys()
	keys.sort()
	return keys

static func valid_selection(w:Dictionary,build:Variant)->bool:
	if not build is Dictionary or build.size()!=2 or not build.get("id") is String or not build.get("points") is Dictionary:
		return false
	if build.id=="": return build.points.is_empty()
	return w.builds.profiles.has(build.id) and valid_points(build.points,int(w.builds.budget))

static func select(state,id:String,allocation:Dictionary={})->String:
	var w=state.world
	if not enabled(w): return "Player builds are disabled."
	if state.data.build.id!="": return "A build is already selected for this run."
	if not w.builds.profiles.has(id): return "Unknown player build."
	if state.data.hp<=0 or state.data.talk!="": return "Choose a build while alive and outside dialogue."
	var points = w.builds.profiles[id].skills if allocation.is_empty() else allocation
	if not valid_points(points,int(w.builds.budget)):
		return "Allocate at most %d whole points across speech, combat and repair."%w.builds.budget
	var selected = {}
	for k in points: selected[k]=int(points[k])
	state.data.build={"id":id,"points":selected}
	return ""

static func level(w:Dictionary,xp:int)->int:
	if not enabled(w): return 1
	return clampi(1+floori(float(xp)/w.builds.step),1,MAX_LEVEL)

static func bonus(w:Dictionary,data:Dictionary,stat:String)->int:
	if not enabled(w) or data.build.id=="": return 0
	var amount=int(data.build.points.get(stat,0))
	var current=level(w,data.xp)
	for perk in w.builds.profiles[data.build.id].get("perks",[]):
		if perk.stat==stat and current>=perk.level: amount+=int(perk.amount)
	return amount

static func describe(w:Dictionary,id:String)->String:
	if not enabled(w) or not w.builds.profiles.has(id): return ""
	var p=w.builds.profiles[id]
	var lines=PackedStringArray()
	for k in SKILLS:
		if p.skills.get(k,0)>0: lines.append("+%d %s"%[p.skills[k],k])
	var description="   ".join(lines) if not lines.is_empty() else "No starting bonuses"
	for perk in p.get("perks",[]):
		description+="\nLv %d · %s   +%d %s"%[perk.level,perk.name,perk.amount,perk.stat]
	return description

static func summary(state)->String:
	if not enabled(state.world) or state.data.build.id=="": return ""
	var cfg=state.world.builds
	var p=cfg.profiles[state.data.build.id]
	var current=state.level()
	var result="%s   ·   Lv %d"%[p.name,current]
	if current<MAX_LEVEL: result+="   ·   %d XP to next"%[current*cfg.step-state.data.xp]
	var unlocked=PackedStringArray()
	for perk in p.get("perks",[]):
		if perk.level<=current: unlocked.append(perk.name)
	if not unlocked.is_empty():result+="\n"+"   ·   ".join(unlocked)
	return result
