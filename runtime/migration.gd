@tool
extends RefCounted
## An approved migration is a forward data conversion, never executable code.
## Each link binds two exact world revisions. A subsequent unauthorised edit
## breaks this chain until the author reviews and approves that edit too.

const Exchange = preload("res://runtime/exchange.gd")
const Tactics = preload("res://runtime/tactics.gd")
const Settings = preload("res://runtime/settings.gd")
const Terrain = preload("res://runtime/terrain.gd")
const Altitude = preload("res://runtime/altitude.gd")
const Levels = preload("res://runtime/levels.gd")
const Architecture = preload("res://runtime/architecture.gd")
const ScriptParse = preload("res://runtime/script_parse.gd")
const Playable = preload("res://runtime/playable.gd")
const MAX_LINKS = 32
const TABLES = ["zones", "props", "actors", "items", "factions", "enemies", "quests", "dialogue", "goals"]
const EVENT_TABLE = {"talk":"actors", "enter":"zones", "collect":"props", "interact":"props", "defeat":"enemies"}
const MAP_FIELDS = {"inventory":"items", "rep":"factions", "quests":"quests", "taken":"props",
	"dead":"enemies", "enemy_hp":"enemies", "goals":"goals"}
const LINK_FIELDS = ["source", "target", "remaps", "add_enemies", "add_factions", "add_goals"]
const MISMATCH = "This save belongs to another revision of the world. Approve a compatible migration or restore its original world."
const INVALID = "The save cannot be mapped to this revision without losing data."

static func actor_state(definition: Dictionary, world: Dictionary = {}) -> Dictionary:
	var actor = {"zone":definition.zone, "pos":definition.pos.duplicate(),
		"activity":"", "reacting":false, "patrol":0, "wait":0.0, "pending":0.0}
	if definition.has("elevation"):
		actor.elevation = float(definition.elevation)
	elif world and Altitude.vertical(definition):
		actor.elevation = Altitude.ground(world, definition.zone, Vector2(actor.pos[0], actor.pos[1]))
	return actor

static func fingerprint(w: Dictionary, packed: bool = false) -> String:
	var source = w.duplicate()
	# Keep the digest independent of the approval chain itself. Without
	# migration records this is identical to CP01's original fingerprint.
	source.erase("migrations")
	# Changing the page layout or read-ahead policy leaves gameplay intact.
	source.erase("partition")
	source.erase("textures")
	source.erase("memory")
	# Component examples are author tests. Changing one must not orphan a
	# save or make an approved link invalid in the game-only export.
	if source.get("components") is Dictionary:
		source.components = source.components.duplicate()
		for key in source.components:
			var definition = source.components[key]
			if definition is Dictionary and definition.has("tests"):
				source.components[key] = definition.duplicate()
				source.components[key].erase("tests")
	if packed:
		source.erase("lore")
		source.theme = source.theme.duplicate()
		source.theme.erase("notes")
		source.theme.erase("voice")
	var normalized = JSON.parse_string(JSON.stringify(source, "", true, true))
	return JSON.stringify(normalized, "", true, true).sha256_text()

## An approved revision shares its predecessor's numbered slots. A broken
## chain uses the current revision's own family, leaving previous files alone.
static func save_family(w: Dictionary, current_hash: String) -> String:
	var chain = w.get("migrations", [])
	if not chain.is_empty() and errors(w).is_empty():
		var lane = chain.back().target.find(current_hash)
		if lane != -1: return chain.front().source[lane]
	return current_hash

static func _pair(w: Dictionary) -> Array:
	var full = fingerprint(w)
	var stripped = w.has("lore") or w.theme.has("notes") or w.theme.has("voice")
	return [full, fingerprint(w, true) if stripped else full]

static func _hash_pair(p) -> bool:
	if not p is Array or p.size() != 2:
		return false
	for h in p:
		if not h is String or h.length() != 64 or not h.is_valid_hex_number(false) or h != h.to_lower() or h.begins_with("-") or h.begins_with("+"):
			return false
	return true

# Only spawn data belongs in a conversion. The actor's current schedule and
# movement rules always come from the revised world. A start of -1 means the
# previous revision already tracked game time and actors.
static func _sim_defaults(sim: Variant) -> bool:
	if not sim is Dictionary or sim.size() != 2 + int(sim.has("promote")) or not sim.get("added") is Dictionary:
		return false
	if sim.has("promote"):
		if not sim.promote is Array or sim.promote.is_empty(): return false
		var seen = {}
		for id in sim.promote:
			if not Playable.is_id(id) or seen.has(id) or sim.added.has(id): return false
			seen[id] = true
	var start = sim.get("start")
	if not (start is int or start is float) or not is_finite(start) or floor(start) != start or start < -1 or start > 1439:
		return false
	for key in sim.added:
		var actor = sim.added[key]
		if not Playable.is_id(key) or not actor is Dictionary or actor.size() != 2 + int(actor.has("elevation")) or not Playable.is_id(actor.get("zone")):
			return false
		if actor.has("elevation"):
			var y = actor.elevation
			if not (y is float or y is int) or not is_finite(y):
				return false
		if not actor.get("pos") is Array or actor.pos.size() != 2:
			return false
		for n in actor.pos:
			if not (n is int or n is float) or not is_finite(n):
				return false
	return true

static func _remap_error(remaps) -> String:
	if not remaps is Dictionary:
		return "Use a dictionary of ID remaps grouped by table."
	for table in remaps:
		if table not in TABLES or not remaps[table] is Dictionary:
			return "Invalid remap table " + str(table) + "."
		var seen = {}
		for source in remaps[table]:
			var target = remaps[table][source]
			if not Playable.is_id(source) or not Playable.is_id(target) or source == target:
				return "Invalid %s rename. Supply distinct stable IDs." % table
			if seen.has(target) or remaps[table].has(target):
				return "Overlapping or duplicate target %s.%s." % [table, target]
			seen[target] = true
	return ""

static func errors(w: Dictionary) -> PackedStringArray:
	var out = PackedStringArray()
	if not w.has("migrations"):
		return out
	var links = w.migrations
	if not links is Array or links.size() > MAX_LINKS:
		out.append("migrations must contain at most %d approved revisions." % MAX_LINKS)
		return out
	var previous = []
	for index in links.size():
		var link = links[index]
		var path = "migrations[%d] " % index
		if not link is Dictionary or not link.has_all(LINK_FIELDS) or link.size() != LINK_FIELDS.size() + int(link.has("sim")):
			out.append(path + "must be a complete migration record.")
			break
		if link.has("sim") and not _sim_defaults(link.sim):
			out.append(path + "has invalid clock or actor defaults.")
			break
		if not _hash_pair(link.source) or not _hash_pair(link.target) or link.source == link.target:
			out.append(path + "needs distinct source and target fingerprint pairs.")
			break
		if index > 0 and previous != link.source:
			out.append(path + "does not follow the preceding revision.")
			break
		previous = link.target
		var issue = _remap_error(link.remaps)
		if issue != "":
			out.append(path + issue)
			break
		if not link.add_enemies is Dictionary or not link.add_factions is Array or not link.add_goals is bool:
			out.append(path + "has invalid defaults.")
			break
		var seen = {}
		for key in link.add_factions:
			if not Playable.is_id(key) or seen.has(key):
				out.append(path + "has an invalid or repeated faction ID.")
				break
			seen[key] = true
		for key in link.add_enemies:
			var hp = link.add_enemies[key]
			if not Playable.is_id(key) or not Playable.whole(hp,0):
				out.append(path + "has an invalid enemy or health value.")
				break
		if not out.is_empty():
			break
	return out

static func _to(remaps: Dictionary, table: String, id: String) -> String:
	return remaps.get(table, {}).get(id, id)

# A save retains X and Z, plus altitude in raised zones. Rebuilding the ground or enclosing a position with
# new walls can strand a player or an actor even in a currently unloaded zone.
# Container equality distinguishes 1 from 1.0. A JSON round trip can change
# these types, so normalize numbers before comparing authored geometry.
static func _site_position(point: Array) -> Array:
	return [float(point[0]), float(point[1])]

static func _ground(zone: Dictionary, extent: float) -> Array:
	if not zone.has("terrain"): return []
	var shape = [Terrain.spacing(zone, extent), float(zone.terrain.get("slope", 40))]
	for feature in zone.terrain.get("features", []):
		if feature.kind != "paint":
			# Pad order matters where two foundations overlap. Labels do not.
			shape.append([feature.kind, _site_position(feature.pos), float(feature.radius), float(feature.height)])
	return shape

static func _shell(prop: Dictionary) -> Array:
	var cfg = Architecture.DEFAULTS.duplicate()
	cfg.merge(prop.building, true)
	for cosmetic in ["style", "occlusion"] + Architecture.TINTS:
		cfg.erase(cosmetic)
	for key in ["width", "depth", "height", "door_width"]:
		cfg[key] = float(cfg[key])
	cfg.doors = cfg.doors.duplicate()
	cfg.doors.sort()
	var elevation = prop.get("elevation")
	if elevation != null: elevation = float(elevation)
	return [_site_position(prop.pos), float(prop.get("yaw", 0)), elevation, cfg]

static func _level_shape(prop: Dictionary) -> Array:
	var spec = Levels.DEFAULTS.merged(prop.level, true)
	var key = [_site_position(prop.pos), float(prop.get("yaw", 0)), float(prop.elevation),
		spec.shape, float(spec.width), float(spec.depth)]
	if spec.shape in Levels.SLOPES or spec.shape in Levels.ENCLOSED:
		key.append(float(spec.rise))
	if spec.shape in Levels.ENCLOSED:
		key.append(spec.roof)
		key.append(spec.windows)
		if spec.shape == "room":
			var doors = spec.doors.duplicate()
			doors.sort()
			key.append(doors)
	else:
		key.append(spec.rails)
	return key

static func _site_error(old: Dictionary, next: Dictionary, remaps: Dictionary) -> String:
	var existing_zones = {}
	for id in old.zones:
		var zone = _to(remaps, "zones", id)
		existing_zones[zone] = true
		if _ground(old.zones[id], Settings.extent(old)) != _ground(next.zones[zone], Settings.extent(next)):
			return "Changing terrain geometry, sampling or walking slope in zones.%s requires a new run." % zone
	var previous = {}
	for id in old.props:
		if old.props[id].kind in ["building", "level"]:
			previous[_to(remaps, "props", id)] = old.props[id]
	for id in next.props:
		var prop = next.props[id]
		if prop.kind == "level" or previous.get(id, {}).get("kind") == "level":
			if not previous.has(id) and not existing_zones.has(prop.zone): continue
			var prior_level = previous.get(id, {})
			if prior_level.get("kind") != "level" or prop.kind != "level" or _to(remaps, "zones", prior_level.zone) != prop.zone or _level_shape(prior_level) != _level_shape(prop):
				return "Adding or changing a walkable level at props.%s in an existing zone requires a new run." % id
			continue
		if not existing_zones.has(prop.zone): continue
		if not previous.has(id):
			if prop.kind == "building":
				return "Adding building props.%s in existing zone %s requires a new run." % [id, prop.zone]
			continue
		var prior = previous[id]
		if prop.kind != "building" or _to(remaps, "zones", prior.zone) != prop.zone or _shell(prior) != _shell(prop):
			return "Changing the placement or collision geometry of building props.%s requires a new run." % id
	for id in previous:
		if previous[id].kind == "level" and not next.props.has(id):
			return "Removing the walkable level at props.%s requires a new run." % id
	return ""

static func _incompatible(table: String, prior: Dictionary, now: Dictionary, remaps: Dictionary) -> String:
	match table:
		"items":
			if prior.kind != now.kind:
				return "item kind changed."
		"enemies":
			if now.get("hp", 40) < prior.get("hp", 40):
				return "health capacity was reduced."
		"props":
			if prior.kind == "pickup" and (now.kind != "pickup" or _to(remaps, "items", prior.item) != now.item):
				return "the collected object no longer grants the same item."
		"quests":
			for stage in prior.stages:
				if not now.stages.has(stage) or (stage in prior.end) != (stage in now.end):
					return "stage %s was removed or changed terminal status." % stage
		"goals":
			if prior.steps.size() != now.steps.size():
				return "the number of objective steps changed."
			for i in prior.steps.size():
				var previous = prior.steps[i]
				var current = now.steps[i]
				var table_name = EVENT_TABLE.get(previous.on, "")
				if previous.on != current.on or table_name == "" or _to(remaps, table_name, previous.target) != current.target:
					return "event or target changed for step %d." % (i + 1)
	return ""

## Component values belong to the bound prop. Never infer a conversion
## from a coincidental match between two unrelated component layouts.
static func _component_error(old: Dictionary, next: Dictionary) -> String:
	var previous = old.get("bindings", {})
	var current = next.get("bindings", {})
	if previous.size() != current.size() or not current.has_all(previous.keys()):
		return "Adding, removing or renaming a component binding requires a new run."
	for id in previous:
		var kind = previous[id].component
		if kind != current[id].component:
			return "Changing the component on props.%s requires a new run." % id
		var saved = old.components[kind].get("state", {})
		var updated = next.components[kind].get("state", {})
		if saved.size() != updated.size() or not updated.has_all(saved.keys()):
			return "Changing the saved variable names of component %s requires a new run." % kind
	return ""

## Saves hold each script's variables by name.
static func _script_vars(w: Dictionary) -> Dictionary:
	var names = {}
	for id in w.get("scripts", {}):
		names[id] = ScriptParse.parse(w.scripts[id].get("source")).get("vars", []).map(func(entry): return entry.name)
		names[id].sort()
	return names

## Call only on two structurally valid worlds after reviewing the editor diff.
## Existing approvals are inherited from the source, never from the proposal.
static func prepare(old: Dictionary, new_world: Dictionary, remaps: Dictionary = {}) -> Dictionary:
	var bad = errors(old)
	if not bad.is_empty():
		return {"error":bad[0]}
	var issue = _remap_error(remaps)
	if issue != "":
		return {"error":issue}
	for w in [old, new_world]:
		if not w.get("theme") is Dictionary or not w.get("zones") is Dictionary or w.zones.is_empty():
			return {"error":"A migration needs two valid worlds."}
	var authored = [old, new_world]
	old = Playable.world(old)
	new_world = Playable.world(new_world)
	issue = _component_error(old, new_world)
	if issue:
		return {"error":issue}
	if _script_vars(old) != _script_vars(new_world):
		return {"error":"Adding or removing a script, or changing its variable names, would reinterpret saved progress. Start a new run."}
	# XP and the selected point allocation are saved. Perk effects are
	# derived from the new revision, never added to the old skill counters.
	if old.has("builds") != new_world.has("builds"):
		return {"error":"Adding or removing player builds requires a new run."}
	if old.has("builds"):
		if new_world.builds.budget < old.builds.budget or not new_world.builds.profiles.has_all(old.builds.profiles.keys()):
			return {"error":"Keep existing build IDs and the budget for saved point allocations."}
	if Tactics.initial_ammo(old) != Tactics.initial_ammo(new_world):
		return {"error":"Changing ammunition capacities or ranged weapon IDs requires a new run."}
	if not Exchange.compatible(old,new_world,remaps):
		return {"error":"Changing stored markets, currency or reducing inventory limits requires a new run."}
	if old.get("diplomacy") != new_world.get("diplomacy") or (old.has("diplomacy") and (remaps.has("factions") or Settings.resolve(old).factions != Settings.resolve(new_world).factions)):
		return {"error":"Changing diplomatic rules or their faction IDs requires a new run."}
	for pair in [["actors","mind"],["goals","timer"]]:
		var table = pair[0]
		var field = pair[1]
		var previous = {}
		var current = {}
		for id in old.get(table,{}):
			if old[table][id].has(field): previous[id] = old[table][id][field]
		for id in new_world.get(table,{}):
			if new_world[table][id].has(field): current[id] = new_world[table][id][field]
		if previous != current:
			return {"error":"Changing %s definitions or IDs would reinterpret saved progress. Start a new run." % field}
	var promoted = []
	var tracked = old.has("simulation")
	if tracked and not new_world.has("simulation"):
		return {"error":"Removing simulation would discard saved clock and actor state."}
	if Settings.extent(new_world) < Settings.extent(old):
		return {"error":"Reducing the world bounds could strand saved positions outside the playable area."}
	for table in TABLES:
		var prior = old.get(table, {})
		var now = new_world.get(table, {})
		for key in remaps.get(table, {}):
			var replacement = remaps[table][key]
			if not prior.has(key) or not now.has(replacement):
				return {"error":"Unknown source or destination in %s.%s → %s." % [table, key, replacement]}
			if prior.has(replacement) or now.has(key):
				return {"error":"%s.%s → %s would reuse a live ID." % [table, key, replacement]}
		for key in prior:
			var replacement = _to(remaps, table, key)
			if not now.has(replacement):
				# Untracked scenery and static actors have no data in a save. Their
				# objective bindings, if any, are checked under goals below.
				if (table == "actors" and not tracked) or (table == "props" and prior[key].kind != "pickup"):
					continue
				return {"error":"Missing %s.%s. Restore it or approve an explicit ID remap." % [table, key]}
			if table == "actors" and tracked:
				var was_vertical = Altitude.vertical(prior[key])
				var now_vertical = Altitude.vertical(now[replacement])
				if was_vertical and not now_vertical:
					return {"error":"Removing the last height from actors.%s could lose a saved floor. Keep a height or start a new run." % key}
				if now_vertical and not was_vertical: promoted.append(replacement)
				var capacity = maxi(1, now[replacement].get("patrol", []).size())
				if prior[key].get("patrol", []).size() > capacity:
					return {"error":"Shortening the patrol for actors.%s could invalidate a saved waypoint." % key}
			var reason = _incompatible(table, prior[key], now[replacement], remaps)
			if reason != "":
				return {"error":"Cannot carry saves for %s.%s because %s" % [table, key, reason]}
	issue = _site_error(old, new_world, remaps)
	if issue != "":
		return {"error":issue}
	var source = _pair(authored[0])
	var target = _pair(authored[1])
	var history = authored[0].get("migrations", []).duplicate(true)
	var result = authored[1].duplicate(true)
	result.erase("migrations")
	if not history.is_empty() and history.back().target != source:
		# A prior edit was intentionally left unapproved. Do not bridge it.
		history.clear()
	if source != target:
		if history.size() >= MAX_LINKS:
			return {"error":"The 32-revision save chain is full. Archive the project before starting a new chain."}
		var link = {"source":source, "target":target, "remaps":remaps.duplicate(true),
			"add_enemies":{}, "add_factions":[],
			"add_goals":old.get("goals", {}).is_empty() and not new_world.get("goals", {}).is_empty()}
		if new_world.has("simulation"):
			link.sim = {"start":-1 if tracked else posmod(int(Settings.resolve(new_world).start),1440), "added":{}}
			if promoted: link.sim.promote = promoted
			var actor_targets = remaps.get("actors", {}).values()
			for id in new_world.actors:
				if tracked and (old.actors.has(id) or id in actor_targets):
					continue
				var actor = new_world.actors[id]
				var spawn = {"zone":actor.zone, "pos":actor.pos.duplicate()}
				if Altitude.vertical(actor): spawn.elevation = actor_state(actor, new_world).elevation
				link.sim.added[str(id)] = spawn
		for table in ["enemies", "factions"]:
			var renamed = remaps.get(table, {}).values()
			for key in new_world[table]:
				if not old[table].has(key) and key not in renamed:
					if table == "enemies":
						link.add_enemies[str(key)] = int(new_world.enemies[key].get("hp", 40))
					else:
						link.add_factions.append(str(key))
		history.append(link)
	if not history.is_empty():
		result.migrations = history
	return {"world":result}

static func _convert_sim(d: Dictionary, link: Dictionary) -> bool:
	if not link.has("sim"):
		return not d.has("sim")
	var actors = {}
	if link.sim.start >= 0:
		if d.has("sim"):
			return false
		d.sim = {"minute":float(link.sim.start), "actors":{}}
	else:
		if not d.get("sim") is Dictionary or not d.sim.get("actors") is Dictionary:
			return false
		if not d.sim.actors.has_all(link.remaps.get("actors", {}).keys()):
			return false
		var new_zone_ids = {}
		for value in link.remaps.get("zones", {}).values():
			new_zone_ids[value] = true
		for key in d.sim.actors:
			var record = d.sim.actors[key]
			if not key is String or not record is Dictionary or not record.get("zone") is String:
				return false
			var destination = _to(link.remaps, "actors", key)
			if actors.has(destination) or new_zone_ids.has(record.zone):
				return false
			record.zone = _to(link.remaps, "zones", record.zone)
			actors[destination] = record
	for key in link.sim.added:
		if actors.has(key):
			return false
		actors[key] = actor_state(link.sim.added[key])
	d.sim.actors = actors
	return true

static func _convert(d: Dictionary, link: Dictionary) -> bool:
	var m = link.remaps
	if not d.get("zone") is String or not d.get("talk") is String or not d.get("equipped") is Dictionary:
		return false
	if d.zone in m.get("zones", {}).values():
		return false
	d.zone = _to(m, "zones", d.zone)
	if d.has("memories") and m.has("zones"):
		if not d.memories is Dictionary: return false
		for actor in d.memories.values():
			if not actor is Dictionary or not actor.get("episodes") is Array: return false
			for episode in actor.episodes:
				if not episode is Dictionary or not episode.get("zone") is String or episode.zone in m.zones.values(): return false
				episode.zone = _to(m,"zones",episode.zone)
	d.talk = _to(m, "dialogue", d.talk)
	for slot in d.equipped:
		if not d.equipped[slot] is String:
			return false
		d.equipped[slot] = _to(m, "items", d.equipped[slot])
	if link.add_goals:
		if d.has("goals"):
			return false
		d.goals = {}
	for field in MAP_FIELDS:
		if field == "goals" and not d.has("goals"):
			continue
		if not d.get(field) is Dictionary:
			return false
		var updated = {}
		for key in d[field]:
			if not key is String:
				return false
			var destination = _to(m, MAP_FIELDS[field], key)
			if updated.has(destination):
				return false
			updated[destination] = d[field][key]
		d[field] = updated
	if d.has("objects"):
		if not d.objects is Dictionary: return false
		var changed = {}
		for key in d.objects:
			var made = d.objects[key]
			if not key is String or not made is Dictionary: return false
			var table = key.get_slice(".", 0)
			if made.get("zone") is String: made.zone = _to(m, "zones", made.zone)
			if made.get("copy") is String: made.copy = _to(m, table, made.copy)
			changed[table + "." + _to(m, table, key.get_slice(".", 1))] = made
		d.objects = changed
	for key in link.add_enemies:
		if d.enemy_hp.has(key) or d.dead.has(key):
			return false
		d.enemy_hp[key] = link.add_enemies[key]
		if d.enemy_hp[key] == 0: d.dead[key] = true
	for key in link.add_factions:
		if d.rep.has(key):
			return false
		d.rep[key] = 0
	return _convert_sim(d, link)

## No disk writes. The caller validates the converted candidate against the
## destination world's full save schema before replacing the current session.
static func upgrade(w: Dictionary, current_hash: String, from_hash: String, candidate) -> Dictionary:
	if not candidate is Dictionary or not errors(w).is_empty():
		return {"error":INVALID}
	var chain = w.get("migrations", [])
	if chain.is_empty():
		return {"error":MISMATCH}
	var lane = chain.back().target.find(current_hash)
	if lane == -1:
		return {"error":MISMATCH}
	var start = -1
	for i in chain.size():
		if chain[i].source[lane] == from_hash:
			start = i
	if start < 0:
		return {"error":MISMATCH}
	var d = candidate.duplicate(true)
	# A newly multilevel resident starts at its saved ground location.
	# Resolve terrain after all actor and zone ID remaps have completed.
	var promoted = []
	for i in range(start, chain.size()):
		if not _convert(d, chain[i]):
			return {"error":INVALID}
		for j in promoted.size():
			promoted[j] = _to(chain[i].remaps, "actors", promoted[j])
		promoted.append_array(chain[i].get("sim", {}).get("promote", []))
	# What scripts did to something this revision removed goes with it.
	for key in d.get("objects", {}).keys():
		if not w.get(key.get_slice(".", 0), {}).has(d.objects[key].get("copy", key.get_slice(".", 1))): d.objects.erase(key)
	for id in promoted:
		var actor = d.sim.actors.get(id)
		if not actor is Dictionary or actor.has("elevation") or not w.zones.has(actor.zone):
			return {"error":INVALID}
		if not actor.get("pos") is Array or actor.pos.size() != 2: return {"error":INVALID}
		for n in actor.pos:
			if not (n is int or n is float) or not is_finite(n): return {"error":INVALID}
		actor.elevation = Altitude.ground(w, actor.zone, Vector2(actor.pos[0], actor.pos[1]))
	return {"data":d}
