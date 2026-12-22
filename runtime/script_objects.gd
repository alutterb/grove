@tool
extends RefCounted
## The functions that let a Grove script act on one object, character or enemy
## by its ID, and the play session's record of what they changed. A script
## holds only IDs and plain values. data.objects keeps the changes under
## "table.id", and state.world shows each authored record with its changes, so
## the rest of the game reads one record. The authored world never changes.

const Game = preload("res://runtime/script_game.gd")
const Settings = preload("res://runtime/settings.gd")
const TABLES = ["actors", "enemies", "props"]
# A copy of a character stands where it is put. The routine, memories and
# floor of the original stay with the original.
const ROUTINE = ["patrol", "schedule", "reaction", "mind", "elevation"]

# One function called by the running script r (script_run.gd).
static func run(r, name:String, args:Array, line:int):
	var state = r._state
	if name == "where" and args[0] is String and args[0] == "player":
		return [state.data.zone, float(state.data.pos[0]), float(state.data.pos[1])]
	var nothing = {"where":["", 0.0, 0.0], "health":0.0, "spawn":""}.get(name)
	var found = _find(r, args[0], line)
	if found.is_empty(): return nothing
	var table = found[0]
	var id = found[1]
	match name:
		"where": return place(state, table, id)
		"health": return float(_health(state, table, id))
		"move", "spawn":
			if not state.world.zones.has(args[1]):
				r._report(line, "No zone has the ID %s." % r._shown(args[1]))
				return nothing
			if Game.whole(r, args[2], -r.LIMIT, r.LIMIT, line, false) and Game.whole(r, args[3], -r.LIMIT, r.LIMIT, line, false):
				var edge = Settings.extent(state.world)
				var spot = {"zone":args[1], "pos":[clampf(args[2], -edge, edge), clampf(args[3], -edge, edge)]}
				if name == "spawn": return _spawn(r, table, id, spot)
				_put(r, table, id, spot)
		"turn":
			if Game.whole(r, args[1], -r.LIMIT, r.LIMIT, line, false): _change(r, table, id, {"yaw":float(args[1])})
		"show", "hide":
			if edit(state, table, id).get("hidden", false) != (name == "hide"): _change(r, table, id, {"hidden":name == "hide"})
		"set_color":
			var color = state.Playable.COLORS.get(args[1], args[1])
			if not state.Playable.is_color(color):
				r._fail(line, "Use a color such as \"#c0392b\", not %s." % r._shown(args[1]))
				return null
			color = "#" + Color.from_string(color, Color.WHITE).to_html(false)
			if state.world[table][id].get("color") != color: _change(r, table, id, {"color":color})
		"damage", "heal":
			if Game.whole(r, args[1], 0, r.LIMIT, line, false):
				var n = roundi(args[1]) if name == "heal" else -roundi(args[1])
				var left = clampi(_health(state, table, id) + n, 0, _full(state, table, state.world[table][id]))
				if table == "enemies": _wound(r, id, left, line)
				else: _change(r, table, id, {"health":left})
	return null

# The table and ID a script names. An ID in two tables needs its table.
static func _find(r, name, line:int) -> Array:
	var found = []
	for table in TABLES:
		if name is String and r._state.world[table].has(name.trim_prefix(table + ".")): found.append([table, name.trim_prefix(table + ".")])
	if found.size() == 1: return found[0]
	if found.is_empty(): r._report(line, "No object, character or enemy has the ID %s." % r._shown(name))
	else: r._report(line, "%s is the ID of more than one thing. Write %s." % [r._shown(name), " or ".join(found.map(func(ref): return ".".join(ref)))])
	return []

# What scripts changed about one thing in this session.
static func edit(state, table:String, id:String) -> Dictionary:
	return state.data.get("objects", {}).get(table + "." + id, {})

# A copy's original, or the ID itself.
static func source(state, table:String, id:String) -> String:
	return edit(state, table, id).get("copy", id)

# Where something is now, as [zone, x, z]. The game's own movement is in
# state.live and, for simulated characters, in data.sim.
static func place(state, table:String, id:String) -> Array:
	var spot = state.authored[table].get(id, {}).merged(edit(state, table, id), true)
	if table == "actors" and state.data.has("sim"): spot = state.data.sim.actors[id]
	var pos = state.live.get(table + "." + id, spot.pos)
	return [spot.zone, float(pos[0]), float(pos[1])]

# The zone where something can be met. A hidden thing is in none.
static func zone_of(state, table:String, id:String) -> String:
	var zone = state.world[table][id].zone
	return state.data.sim.actors[id].zone if zone and table == "actors" and state.data.has("sim") else zone

# Full health: the record's hp, else 40 for an enemy and 100 for the rest.
static func _full(state, table:String, record:Dictionary) -> int:
	var hp = record.get("hp")
	if not state.Playable._number(hp): return 40 if table == "enemies" else 100
	return int(clampf(hp, 1, state.LIMIT))

static func _health(state, table:String, id:String) -> int:
	if table == "enemies": return int(state.data.enemy_hp[id])
	var full = _full(state, table, state.world[table][id])
	return mini(edit(state, table, id).get("health", full), full)

# The runner has copied every table written here, so a script that fails leaves
# the session as it was. Each entry is replaced, never edited.
static func _change(r, table:String, id:String, fields:Dictionary) -> void:
	var key = table + "." + id
	var state = r._state
	var old = state.world[table].get(id, {})
	var changed = r.touched.get(key, {}).duplicate()
	for field in fields:
		if old.get(field) != fields[field]: changed[field] = true
	r.touched[key] = changed
	var objects = state.data.objects
	objects[key] = objects.get(key, {}).merged(fields, true)
	if not refresh(state, key): return
	state._index_levels()
	# The player's zone gained its first raised floor or lost its last one.
	if state._raised.has(state.data.zone) != state.data.has("elevation"): state._arrive(state.data, null)

static func _put(r, table:String, id:String, spot:Dictionary) -> void:
	var state = r._state
	_change(r, table, id, spot)
	state.live.erase(table + "." + id)
	if table != "actors" or not state.data.has("sim"): return
	var actor = state.Migration.actor_state(state.world.actors[id].merged(spot, true), state.world)
	actor.activity = "Idle"
	if actor.has("elevation"): actor.elevation = state._floor_at(actor)
	state.data.sim.actors[id] = actor

static func _spawn(r, table:String, id:String, spot:Dictionary) -> String:
	var state = r._state
	var made = edit(state, table, id)
	spot.copy = made.get("copy", id)
	for field in ["yaw", "color"]:
		if made.has(field): spot[field] = made[field]
	var n = state.data.objects.size() + 1
	while TABLES.any(func(name): return state.world[name].has("%s#%d" % [spot.copy, n])): n += 1
	var copy = "%s#%d" % [spot.copy, n]
	_put(r, table, copy, spot)
	if table == "enemies": state.data.enemy_hp[copy] = _full(state, table, state.world.enemies[copy])
	return copy

# At 0 an enemy is defeated the way the player's final blow does it.
static func _wound(r, id:String, left:int, line:int) -> void:
	var state = r._state
	if state.data.dead.has(id): return
	if left == 0:
		var full_pack = state.apply_effects({"items":state.world.enemies[id].get("drops", {})})
		if full_pack:
			r._messages.append(full_pack)
			return
		state.data.dead[id] = true
		r.touched["enemies." + id] = r.touched.get("enemies." + id, {})
	state.data.enemy_hp[id] = left
	if left > 0: return
	var at = place(state, "enemies", id)
	var issue = state.progress([["defeat", id]], at[0], at.slice(1), at.slice(1))
	if issue: r._fail(line, issue)
	r._queue.append(["defeat", source(state, "enemies", id)])

# One record as a session has it: the authored one, or a copy's original, with
# what scripts changed. A loaded prop of a world of pages has its full record.
static func _record(authored:Dictionary, objects:Dictionary, key:String, pinned := {}) -> Dictionary:
	var table = key.get_slice(".", 0)
	var id = key.get_slice(".", 1)
	var made = objects.get(key, {})
	var record = authored[table].get(made.get("copy", id), {})
	if record.is_empty(): return record
	if table == "props": record = pinned.get(id, record)
	if made.is_empty(): return record
	record = record.merged(made, true)
	if made.has("copy") and table == "actors":
		for field in ROUTINE: record.erase(field)
	if made.get("hidden", false): record.zone = ""
	if made.has("color") and record.has("finish"): record.finish = record.finish.merged({"tint":made.color}, true)
	return record

# The authored world with a session's changes, in tables of its own.
static func played(authored:Dictionary, objects:Dictionary) -> Dictionary:
	var w = authored.duplicate()
	for table in TABLES: w[table] = authored[table].duplicate()
	for key in objects: w[key.get_slice(".", 0)][key.get_slice(".", 1)] = _record(authored, objects, key)
	return w

# Show one thing as the session has it. True if a raised floor may have changed.
static func refresh(state, key:String) -> bool:
	var records = state.world[key.get_slice(".", 0)]
	var id = key.get_slice(".", 1)
	var old = records.get(id, {})
	var record = _record(state.authored, state.data.get("objects", {}), key, state.pinned)
	if record.is_empty(): records.erase(id)
	else: records[id] = record
	if state.scripts.used.has(record.get("copy")): state.scripts.used[id] = true
	return key.begins_with("props.") and (old.has("elevation") or record.has("elevation"))

# Undo, loading and the route explorer put another session in place.
static func show(state, before:Dictionary) -> void:
	var now = state.data.objects
	var floors = false
	for key in before.merged(now):
		if not is_same(before.get(key), now.get(key)) and refresh(state, key): floors = true
	if floors: state._index_levels()

# Saved changes: things this world has, plain values in range, nothing else.
static func valid(state, objects) -> bool:
	if not objects is Dictionary: return false
	for key in objects:
		var table = key.get_slice(".", 0)
		var made = objects[key]
		if key.count(".") != 1 or table not in TABLES or not made is Dictionary: return false
		var id = key.get_slice(".", 1)
		if not state.authored[table].has(made.get("copy", id)) or (made.has("copy") and not made.has_all(["zone", "pos"])): return false
		for field in made:
			var value = made[field]
			var ok = false
			match field:
				"copy": ok = state.Playable.is_id(id) and not state.authored[table].has(id)
				"zone": ok = value is String and state.world.zones.has(value)
				"pos": ok = state._valid_point(value)
				"yaw": ok = state.Playable._number(value)
				"color": ok = value is String and Color.html_is_valid(value)
				"hidden": ok = value is bool
				"health": ok = state.Playable.whole(value, 0)
			if not ok: return false
	return true
