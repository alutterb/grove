extends RefCounted
## Draws what scripts did to objects, characters and enemies in the running
## game. Scripts never reach this file. It reads the session's records
## (script_objects.gd) after an event has finished.

const Objects = preload("res://runtime/script_objects.gd")
const Simulation = preload("res://runtime/simulation.gd")

# The IDs in the player's zone as this session has them.
static func local(game) -> Dictionary:
	var state = game.state
	var ids = game._zone_index[state.data.zone].duplicate(true)
	for key in state.data.get("objects", {}):
		var table = key.get_slice(".", 0)
		var id = key.get_slice(".", 1)
		ids[table].erase(id)
		if state.world[table][id].zone == state.data.zone: ids[table].append(id)
	return ids

# Whether a change puts something somewhere else, or brings or takes it away.
static func _moves(fields:Dictionary) -> bool:
	return fields.has("zone") or fields.has("pos") or fields.has("yaw") or fields.has("hidden")

# Follow what scripts changed since the last call. A zone being rebuilt is
# drawn from the session anyway, so only navigation has to hear of it.
static func sync(game, rebuilding := false) -> void:
	var state = game.state
	var touched = state.scripts.touched
	state.scripts.touched = {}
	var solids = []
	for key in touched:
		var table = key.get_slice(".", 0)
		var id = key.get_slice(".", 1)
		if not rebuilding: _draw(game, table, id, touched[key])
		if table == "props" and _moves(touched[key]): solids.append(id)
	if solids and game.sim: game.sim.nav.update(solids)
	if solids and game.tactics.nav: game.tactics.nav.update(solids)
	# Compass and journal point at things by zone.
	if not rebuilding and touched.values().any(func(fields): return fields.has("zone") or fields.has("hidden")): game._update_header()

static func _draw(game, table:String, id:String, fields:Dictionary) -> void:
	var state = game.state
	var node = game.get(table).get(id)
	if node and table == "enemies" and state.data.dead.has(id):
		game._defeated(id)
		return
	var here = Objects.zone_of(state, table, id) == state.data.zone
	var old = {}
	if node and (not here or fields.has("color")):
		old = {"transform":node.transform}
		for name in ["cooldown", "stun", "patrol_index", "pause"]:
			if node.has_meta(name): old[name] = node.get_meta(name)
		game._unmount(table, id)
		node = null
	if not here: return
	if not node:
		# Not loaded because it is far away. It streams in as it is by then.
		if not old and not _moves(fields): return
		game._mount(table, id)
		node = game.get(table).get(id)
		if not node: return
		for name in old:
			if name != "transform": node.set_meta(name, old[name])
		if old: node.transform = old.transform
		else: node.position = _spot(game, table, id)
	# Characters walk to their new place in _life.
	if table == "actors": return
	if fields.has("pos"):
		node.position = _spot(game, table, id)
		if table == "props" and game.texture_stream: game.texture_stream.move(id)
	if fields.has("yaw"): node.rotation.y = deg_to_rad(state.world[table][id].yaw)

static func _spot(game, table:String, id:String) -> Vector3:
	var state = game.state
	var at = game._surface(Objects.place(state, table, id).slice(1))
	var record = state.data.sim.actors[id] if table == "actors" and game.sim else state.world[table][id]
	if record.has("elevation") and (table == "props" or game.sim): at.y = record.elevation
	return at

# Someone a script placed walks a short way and jumps a long one. They stop
# beside the player, as simulated people do, since their body would shove the
# player along. Standing still, they face a player close by.
static func walk(game, id:String, model:Node3D, gap:Vector3, dt:float) -> bool:
	var to = _spot(game, "actors", id)
	var player = game.player.position
	var side = Vector2(model.position.x - player.x, model.position.z - player.z)
	var room = minf(Simulation.PLAYER_GAP, side.length())
	if absf(to.y - player.y) < Simulation.BODY_HEIGHT and Vector2(to.x - player.x, to.z - player.z).length() < room:
		side = side.normalized() * room
		to = Vector3(player.x + side.x, to.y, player.z + side.y)
	var step = to - model.position
	var far = step.length()
	model.position += step * (1.0 if far > 1.5 else minf(1, dt * 12))
	if far > 0.02 and far <= 1.5:
		game._face(model, step, dt)
		return true
	if gap.length() < 4.7: game._face(model, gap, dt)
	return false
