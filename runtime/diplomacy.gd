@tool
extends RefCounted
## Optional multi-hop standing and derived relations. No additional save tables.
const MODES = ["conflict", "allied", "ceasefire", "neutral"]
const MAX_HOPS = 6
const MAX_PACTS = 64

static func _integer(n: Variant, high: int) -> bool:
	return (n is int or n is float) and is_finite(n) and floor(n) == n and n >= 1 and n <= high

static func _id(v: Variant, limit: int = 48) -> bool:
	if not (v is String or v is StringName): return false
	var s = str(v)
	return s.length() <= limit and s.is_valid_ascii_identifier() and s == s.to_lower() and not s.begins_with("_")

static func validate(spec: Variant) -> String:
	if not spec is Dictionary or spec.is_empty():
		return "Supply reputation hops or a table of pacts."
	for k in spec:
		if k not in ["hops","pacts"]: return "Unknown diplomacy field %s." % str(k)
	if not _integer(spec.get("hops",1), MAX_HOPS):
		return "Reputation propagation needs 1 to %d hops." % MAX_HOPS
	var pacts = spec.get("pacts",{})
	if not pacts is Dictionary or pacts.size() > MAX_PACTS:
		return "Supply at most %d named pacts." % MAX_PACTS
	var pairs = {}
	for id in pacts:
		if not _id(id,38): return "Use a pact ID of up to 38 lowercase letters, digits or underscores, beginning with a letter."
		var p = pacts[id]
		if not p is Dictionary or not _id(p.get("a")) or not _id(p.get("b")) or p.a == p.b:
			return "Choose two distinct factions for %s." % id
		for k in p:
			if k not in ["a","b","conflict","alliance","truce"]: return "Unknown field %s on pact %s." % [str(k),id]
		var pair = [str(p.a),str(p.b)]
		pair.sort()
		var key = "/".join(pair)
		if pairs.has(key): return "Track each pair of factions once. %s is already tracked." % key
		pairs[key] = true
		for field in ["conflict","alliance"]:
			if not _integer(p.get(field),1000000): return "Set the %s threshold on %s from 1 to 1000000." % [field,id]
		if p.has("truce") and not _id(p.truce): return "Supply a valid ceasefire flag for %s." % id
	for p in pacts.values():
		if p.has("truce") and reserved(spec,p.truce):
			return "Use a separate ceasefire flag. %s is computed by diplomacy." % p.truce
	return ""

static func reserved(spec: Dictionary, flag: String) -> bool:
	for mode in MODES:
		if flag.ends_with("_"+mode) and spec.get("pacts",{}).has(flag.trim_suffix("_"+mode)):
			return true
	return false

static func edges(spec: Dictionary) -> Array:
	var result = []
	for id in spec.get("pacts",{}):
		for side in ["a","b"]:
			result.append({"table":"factions","id":spec.pacts[id][side],"path":"diplomacy.pacts.%s.%s" % [id,side]})
	return result

static func spread(world: Dictionary, direct: Dictionary) -> Dictionary:
	# Visit once per origin, combining all arrivals at the same depth before
	# advancing. A diamond cannot amplify its source and a cycle cannot echo.
	var net = direct.duplicate()
	for source in direct:
		var cap = absi(int(direct[source]))
		if cap == 0: continue
		var visited = {source:true}
		var frontier = {source:int(direct[source])}
		for depth in int(world.diplomacy.get("hops",1)):
			var arrivals = {}
			for via in frontier:
				var links = world.factions[via].get("links",{})
				for target in links:
					if visited.has(target): continue
					var share = roundi(frontier[via] * int(links[target]) / 100.0)
					if share != 0:
						arrivals[target] = arrivals.get(target,0) + share
			if arrivals.is_empty(): break
			frontier = {}
			for target in arrivals:
				visited[target] = true
				var amount = clampi(arrivals[target], -cap, cap)
				if amount == 0: continue
				net[target] = net.get(target,0) + amount
				frontier[target] = amount
	return net

static func _mode(world: Dictionary, data: Dictionary, p: Dictionary) -> String:
	if not world.get("simulation",{}).get("factions",false): return "neutral"
	if p.has("truce") and data.flags.get(p.truce,false): return "ceasefire"
	var a = int(data.rep[p.a])
	var b = int(data.rep[p.b])
	if absi(a-b) >= int(p.conflict): return "conflict"
	if mini(a,b) >= int(p.alliance): return "allied"
	return "neutral"

static func sync(world: Dictionary, data: Dictionary) -> void:
	var pacts = world.get("diplomacy",{}).get("pacts",{})
	if pacts.is_empty(): return
	# Staged events may still share the flags table with their rollback snapshot.
	var flags = data.flags.duplicate()
	for id in pacts:
		var active = _mode(world,data,pacts[id])
		for mode in MODES:
			flags[id+"_"+mode] = active == mode
	data.flags = flags

static func valid(world: Dictionary, data: Dictionary) -> bool:
	var pacts = world.get("diplomacy",{}).get("pacts",{})
	for id in pacts:
		var active = _mode(world,data,pacts[id])
		for mode in MODES:
			var key = id+"_"+mode
			if not data.flags.has(key) or data.flags[key] != (mode == active): return false
	return true

static func lines(world: Dictionary, data: Dictionary) -> Array[String]:
	var result: Array[String] = []
	if not world.get("simulation",{}).get("factions",false): return result
	var pacts = world.get("diplomacy",{}).get("pacts",{})
	var ids = pacts.keys()
	ids.sort()
	for id in ids:
		var p = pacts[id]
		result.append("%s / %s · %s" % [world.factions[p.a].name,world.factions[p.b].name,_mode(world,data,p).capitalize()])
	return result
