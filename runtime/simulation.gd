@tool
extends RefCounted
## Clock and actor simulation for any world that opts in. The save contains
## coordinates, activity, route index and timers. Paths are transient and can
## always be rebuilt from the current position, even in an unloaded zone.
const Altitude = preload("res://runtime/altitude.gd")
const Residents = preload("res://runtime/residents.gd")
const Settings = preload("res://runtime/settings.gd")
const Nav = preload("res://runtime/navigation.gd")
const Objects = preload("res://runtime/script_objects.gd")
const DAY = 1440.0
const PLAYER_GAP = 0.85
const BODY_HEIGHT = 1.82
const PATROL_PAUSE = 1.5
const EPS = 1e-8
# Bounded catch-up, including long frame stalls. The clock always advances,
# but only the last ten seconds of motion can queue per actor. A round-robin
# start lets crowds share the route budget. Stationary actors cost no updates.
const MAX_PENDING = 10.0
const MAX_ROUTES = 64
const MAX_FLOOR_ROUTES = 8
const MAX_SEGMENTS = 128
const MAX_FAR_UPDATES = 512

class Mover:
	var id: String
	var actor: Dictionary
	var home: Dictionary
	var speed: float
	var elevated: bool
	var portals: Array[int] = []
	var patrol: Array = []
	var schedule: Array = []
	var reaction: Dictionary = {}
	var reacting := false
	var options: Dictionary = {}
	var choice := ""
	var expires := INF
	var goal: Dictionary = {}
	var path: Array = []
	var cursor := 0
	var retry := 0.0

var nav = Nav.new()
var moved: Dictionary = {} # Actor ids with position or zone changes this tick.
var transferred := false # Refresh goal bearings after a zone change.
var _state
var _cfg: Dictionary
var _movers: Array[Mover] = []
var _player: Vector2
var _player_y
var _floor_routes_left := 0
var _first := 0
var _routes_left := 0
var _stats: Dictionary = {}

static func _point(pair: Array) -> Vector2:
	return Vector2(pair[0], pair[1])

func _goal(m: Mover, zone: String, pos: Array, label: String, y = null) -> Dictionary:
	var goal = {"zone":zone, "point":_point(pos), "activity":label}
	if m.elevated:
		goal.elevation = Altitude.y(_state.world, zone, goal.point, y)
	return goal

func setup(state) -> void:
	_state = state
	_cfg = Settings.resolve(state.world)
	nav.setup(state)
	moved.clear()
	transferred = false
	_movers.clear()
	_first = 0
	_stats = {"ticks":0, "active":0, "inactive":0, "near_updates":0, "far_updates":0,
		"routes":0, "blocked":0, "deferred":0, "transfers":0, "travel":0.0, "limited":0}
	if not state.data.has("sim"):
		return
	var sim = state.data.sim
	for id in sim.actors:
		# The authored home, also while a script hides this person.
		var spec = state.authored.actors.get(id, state.world.actors[id])
		var actor = sim.actors[id]
		var options = spec.get("mind",{}).get("goals",{})
		if not options and not spec.has("reaction") and not spec.get("schedule", []) and not spec.get("patrol", []):
			actor.activity = "Idle"
			actor.reacting = false
			continue
		var m = Mover.new()
		m.id = id
		m.actor = actor
		m.speed = float(spec.get("speed", 1.12))
		m.elevated = actor.has("elevation")
		m.home = _goal(m, spec.zone, spec.pos, "Idle", spec.get("elevation"))
		for pos in spec.get("patrol", []):
			var stop = _goal(m, spec.zone, pos, "Patrol", pos[2] if pos.size() == 3 else null)
			stop.patrol = true
			m.patrol.append(stop)
		for slot in spec.get("schedule", []):
			var stop = _goal(m, slot.zone, slot.pos, slot.activity, slot.get("elevation"))
			stop.at = int(slot.at)
			m.schedule.append(stop)
		# A saved offscreen actor can be mid-interval, even across midnight.
		var start = sim.minute - actor.pending * _cfg.rate
		if spec.has("reaction"):
			var r = spec.reaction
			m.reaction = _goal(m, r.zone, r.pos, r.activity, r.get("elevation"))
			m.reaction.flag = r.flag
			m.reaction.value = r.value
			# The flag may have changed immediately before a save. The pending
			# interval belongs to the old goal even when both labels are equal.
			m.reacting = actor.reacting if actor.pending>0 else _triggered(m)
		if options:
			for key in options:
				var g = options[key]
				m.options[key] = _goal(m, g.zone, g.pos, g.activity, g.get("elevation"))
			# An event just before a save cannot redirect time already owed.
			_choose(m, state.data.memories[id].choice if actor.pending>0 else Residents.decide(state,id,start))
		_movers.append(m)
		_select(m, start)

func stats() -> Dictionary:
	var result = _stats.duplicate()
	result.navigation = nav.stats()
	return result

func _triggered(m: Mover) -> bool:
	return _state.data.flags.get(m.reaction.flag, false) == m.reaction.value

func _choose(m: Mover, choice: String) -> void:
	m.choice = choice
	m.expires = Residents.expiry(_state,m.id,choice)
	_state.data.memories[m.id].choice = choice

# Choose the most recent daily entry. Before the first, yesterday's final
# entry still applies. Return minutes until the next possible schedule change.
func _select(m: Mover, minute: float) -> float:
	var goal = m.home
	var duration = INF
	if m.options and minute + EPS >= m.expires:
		_choose(m, Residents.decide(_state,m.id,minute))
	if m.reacting:
		goal = m.reaction
	elif m.choice:
		goal = m.options[m.choice]
		duration = m.expires - minute
	elif m.schedule:
		var now = fposmod(minute, DAY)
		goal = m.schedule.back()
		duration = DAY + m.schedule[0].at - now
		for entry in m.schedule:
			if entry.at > now:
				duration = entry.at - now
				break
			goal = entry
	elif m.patrol:
		goal = m.patrol[m.actor.patrol]
	if not is_same(m.goal, goal):
		m.goal = goal
		m.actor.activity = goal.activity
		m.actor.reacting = m.reacting
		m.path = []
		m.cursor = 0
		m.retry = 0.0
		if not goal.has("patrol"):
			m.actor.wait = 0.0
	return duration

func tick(dt: float, near: Dictionary, player: Vector2, player_y = null) -> void:
	moved.clear()
	transferred = false
	if not _state or not _state.data.has("sim") or not is_finite(dt) or dt <= 0:
		return
	_player = player
	_player_y = player_y
	_floor_routes_left = MAX_FLOOR_ROUTES
	_routes_left = MAX_ROUTES
	var sim = _state.data.sim
	var before: float = sim.minute
	var now = minf(1e9, before + dt * _cfg.rate)
	# A steady sequence of 1/60 s frames should hit an hour on time.
	if roundf(now) > before and absf(roundf(now) - now) < EPS:
		now = roundf(now)
	sim.minute = now
	var hours = floori(now / 60.0) - floori(before / 60.0)
	if hours > 0 and _cfg.factions:
		_state.drift_hours(hours)
	_stats.ticks += 1
	_stats.active = near.size()
	_stats.inactive = sim.actors.size() - near.size()
	var next := -1
	var far_left := MAX_FAR_UPDATES
	for i in _movers.size():
		var index = (_first + i) % _movers.size()
		var m = _movers[index]
		# Someone a script placed stays there.
		if Objects.edit(_state, "actors", m.id).has("pos"): continue
		var active = near.has(m.id)
		var actor = m.actor
		var triggered = m.reaction and _triggered(m)
		var choice = Residents.decide(_state,m.id,before) if m.options else ""
		if triggered != m.reacting or choice != m.choice:
			# Finish the previous inactive interval under its original goal.
			if actor.pending > 0:
				if _advance(m, actor.pending, before) > 0:
					_stats.limited += 1
				actor.pending = 0.0
			m.reacting = triggered
			if m.options: _choose(m,choice)
			_select(m, before)
		elif m.choice:
			# Re-observation refreshes the deadline without restarting a path.
			m.expires = Residents.expiry(_state,m.id,m.choice)
		actor.pending += dt
		if not active and actor.pending + EPS < minf(_cfg.step, MAX_PENDING) and now + EPS < m.expires:
			continue
		if actor.pending > MAX_PENDING + EPS:
			_stats.limited += 1
		actor.pending = minf(actor.pending, MAX_PENDING)
		if active:
			_stats.near_updates += 1
		elif far_left > 0:
			_stats.far_updates += 1
			far_left -= 1
		else:
			if next < 0:
				next = index
			_stats.deferred += 1
			continue
		actor.pending = _advance(m, actor.pending, now)
		if actor.pending > 0 and next < 0:
			next = index
	if next >= 0:
		_first = next

# Split a coarse tick at each schedule boundary, including across midnight.
# Retain unspent time on navigation budget exhaustion for the next tick.
func _advance(m: Mover, seconds: float, end: float) -> float:
	var rate: float = _cfg.rate if end < 1e9 else 0.0
	var actor = m.actor
	for n in MAX_SEGMENTS:
		var minute = end - seconds * rate
		if absf(roundf(minute) - minute) < EPS:
			minute = roundf(minute)
		var duration = _select(m, minute)
		if seconds <= EPS:
			return 0.0
		var same_goal = rate == 0 or duration > seconds * rate + EPS
		var span = seconds if same_goal else minf(seconds, duration / rate)
		if actor.wait > 0:
			var waiting = minf(span, actor.wait)
			actor.wait -= waiting
			seconds -= waiting
			continue
		var origin = _point(actor.pos)
		if actor.zone == m.goal.zone and origin == m.goal.point and (not m.elevated or absf(actor.elevation - m.goal.elevation) < 0.001):
			if m.goal.has("patrol"):
				actor.patrol = (actor.patrol + 1) % m.patrol.size()
				actor.wait = PATROL_PAUSE
			elif same_goal:
				return 0.0
			else:
				seconds -= span
			continue
		if m.retry > 0:
			m.retry = maxf(0, m.retry - span)
			# Retry once a coarse tick comes due, or after a short local pause.
			if m.retry > 0:
				seconds -= span
				continue
		if m.cursor >= m.path.size():
			if _routes_left <= 0 or (m.elevated and _floor_routes_left <= 0):
				_stats.deferred += 1
				return seconds
			_routes_left -= 1
			_stats.routes += 1
			if m.elevated:
				_floor_routes_left -= 1
				_plan_floors(m, origin)
			else:
				m.path = nav.route(actor.zone, origin, m.goal.zone, m.goal.point)
			m.cursor = 0
			if m.path.is_empty():
				_block(m)
				seconds -= span
				continue
		var step = m.path[m.cursor]
		var target: Vector2 = step.pos
		var portal: String = step.portal
		# A flag, inventory or standing change can invalidate a cached door.
		var obstructed: bool
		if m.elevated:
			obstructed = not _gates_open(m)
		else:
			obstructed = (portal and not nav.open(portal)) or (nav.conditional(actor.zone) and not nav.clear(actor.zone, origin, target))
		if obstructed:
			_block(m)
			seconds -= span
			continue
		var horizontal = origin.distance_to(target)
		var rise = float(step.elevation) - actor.elevation if m.elevated else 0.0
		var distance = sqrt(horizontal * horizontal + rise * rise) if rise else horizontal
		var wanted = minf(distance, m.speed * span)
		var travel = wanted
		if actor.zone == _state.data.zone and distance > 0 and _player.is_finite():
			if m.elevated:
				travel = _avoid_volume(origin, actor.elevation, target, rise, distance, wanted)
			else:
				travel = _avoid_player(origin, (target - origin) / distance, wanted)
				if travel < wanted and _player_y != null:
					var contact = origin.move_toward(target, travel)
					if absf(_player_y - Altitude.ground(_state.world, actor.zone, contact)) >= BODY_HEIGHT:
						travel = wanted
		if travel > 0:
			var point = target
			if travel < distance:
				point = origin.lerp(target, travel / distance) if m.elevated else origin.move_toward(target, travel)
			if m.elevated:
				if travel >= distance:
					actor.elevation = float(step.elevation)
				elif step.get("ground", false):
					actor.elevation = Altitude.ground(_state.world, actor.zone, point)
				elif rise:
					# Keep altitude aligned with the actual rounded XZ point, even
					# for very slow movement at the edge of a wide world.
					var line = target - origin
					var portion = (point - origin).dot(line) / line.length_squared() if horizontal else travel / distance
					actor.elevation += rise * portion
			actor.pos = [point.x, point.y]
			moved[m.id] = true
			_stats.travel += travel
		if travel < distance:
			if same_goal:
				return 0.0
			seconds -= span
			continue
		if portal:
			var gate = _state.world.props[portal]
			var arrival = _point(gate.get("arrival", [0, 0]))
			var destination_y = Altitude.y(_state.world, gate.to, arrival, gate.get("arrival_elevation"))
			if gate.to == _state.data.zone and arrival.distance_to(_player) < PLAYER_GAP:
				if absf(destination_y - _player_height()) < BODY_HEIGHT:
					seconds -= span
					continue
			if m.elevated: actor.elevation = destination_y
			actor.zone = gate.to
			actor.pos = [arrival.x, arrival.y]
			moved[m.id] = true
			transferred = true
			_stats.transfers += 1
		m.cursor += 1
		seconds -= distance / m.speed
	_stats.limited += 1
	_select(m, end)
	return 0.0

func _plan_floors(m: Mover, from: Vector2) -> void:
	m.path = nav.route3(m.actor.zone, from, m.actor.elevation, m.goal.zone, m.goal.point, m.goal.elevation)
	m.portals.clear()
	for i in m.path.size():
		if m.path[i].portal: m.portals.append(i)

func _gates_open(m: Mover) -> bool:
	for index in m.portals:
		if index >= m.cursor and not nav.open3(m.path[index].portal): return false
	return true

func _player_height() -> float:
	if _player_y == null: _player_y = Altitude.ground(_state.world, _state.data.zone, _player)
	return _player_y

# Intersect the horizontal contact interval with vertical body overlap.
# This also clips a coarse update moving up a ramp past the player's feet.
func _avoid_volume(origin: Vector2, y: float, target: Vector2, rise: float, distance: float, wanted: float) -> float:
	var gap = _player - origin
	if gap.length_squared() > (wanted + PLAYER_GAP) * (wanted + PLAYER_GAP): return wanted
	var run = origin.distance_to(target)
	if run < EPS: return wanted
	var direction = (target - origin) / run
	var lateral = gap.cross(direction)
	if absf(lateral) >= PLAYER_GAP: return wanted
	var forward = gap.dot(direction)
	var chord = sqrt(maxf(0, PLAYER_GAP * PLAYER_GAP - lateral * lateral))
	var entry = (forward - chord) * distance / run
	var exit = (forward + chord) * distance / run
	var dy = _player_height() - y
	if absf(rise) < EPS:
		if absf(dy) >= BODY_HEIGHT: return wanted
	else:
		var a = (dy - BODY_HEIGHT) * distance / rise
		var b = (dy + BODY_HEIGHT) * distance / rise
		entry = maxf(entry, minf(a, b))
		exit = minf(exit, maxf(a, b))
	if exit <= maxf(0, entry) or (entry < 0 and forward <= 0): return wanted
	return clampf(entry, 0, wanted)

func _block(m: Mover) -> void:
	_stats.blocked += 1
	m.path = []
	m.retry = 0.5

# Clip the swept movement against the player's circle. An actor that already
# overlaps the player may still walk away. Works even on a long inactive tick.
func _avoid_player(origin: Vector2, direction: Vector2, wanted: float) -> float:
	var gap = _player - origin
	var forward = gap.dot(direction)
	if forward <= 0.0 or forward > wanted + PLAYER_GAP:
		return wanted
	var lateral = gap.cross(direction)
	if absf(lateral) >= PLAYER_GAP:
		return wanted
	return clampf(forward - sqrt(PLAYER_GAP * PLAYER_GAP - lateral * lateral), 0.0, wanted)
