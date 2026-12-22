@tool
extends RefCounted
## A simulation with no dependency on a scene tree or a specific adventure.
## Spatial checks and time belong to the controller. All state edits return
## an empty string on success, or a player-facing reason for refusal.

const Builds = preload("res://runtime/builds.gd")
const Tactics = preload("res://runtime/tactics.gd")
const Exchange = preload("res://runtime/exchange.gd")
const Diplomacy = preload("res://runtime/diplomacy.gd")
const Deadlines = preload("res://runtime/deadlines.gd")
const Residents = preload("res://runtime/residents.gd")
const Goals = preload("res://runtime/goals.gd")
const Modules = preload("res://runtime/modules.gd")
const Terrain = preload("res://runtime/terrain.gd")
const Altitude = preload("res://runtime/altitude.gd")
const Levels = preload("res://runtime/levels.gd")
const Migration = preload("res://runtime/migration.gd")
const Settings = preload("res://runtime/settings.gd")
const Components = preload("res://runtime/components.gd")
const Scripts = preload("res://runtime/script_run.gd")
const Objects = preload("res://runtime/script_objects.gd")
const Playable = preload("res://runtime/playable.gd")
const COMPONENT_STEP := 1.0 / 20.0
const SAVE_VERSION = 1
const MAX_FILE = 16 * 1024 * 1024
const LIMIT = Playable.LIMIT
const INITIAL_SKILLS = Playable.SKILLS
const GROUPS = ["items", "skills", "rep", "flags", "quests"]

var components = Components.new()
var component_error := ""
var scripts = Scripts.new()
var script_error := ""
# The world as given, and this session's view of it with what scripts changed.
var authored: Dictionary
var world: Dictionary
var data: Dictionary:
	set(value):
		var before = data.get("objects", {})
		data = value
		# A new game has no list yet. It starts from the authored world.
		if data.has("objects"): Objects.show(self, before)
# Where the game's own movement took enemies and patrols, "table.id" to [x, z].
var live := {}
# In a world of pages, the full record of each loaded prop. The rest have a
# compact routing record.
var pinned := {}
var _world_hash: String
var _save_stamp := 0
var _state_keys: Array
var _raised := {}
var _supports := {}
var _extent: float
var _factions: bool

func reset(w: Dictionary, fingerprint_override: String = "") -> void:
	authored = w
	world = Objects.played(w, {})
	live.clear()
	# A disk-backed world has compact prop records for unloaded areas.
	# Its save identity must include the original full authored content.
	_world_hash = fingerprint_override if fingerprint_override else Migration.fingerprint(world)
	_extent = Settings.extent(world)
	_factions = false
	data = {
		"zone": world.start, "pos": world.spawn.duplicate(), "yaw": 0.0,
		"hp": 100, "xp": 0, "inventory": {}, "skills": INITIAL_SKILLS.duplicate(),
		"rep": {}, "flags": {}, "quests": {}, "taken": {}, "dead": {},
		"equipped": {"weapon": "", "armor": ""}, "talk": "", "enemy_hp": {}
	}
	component_error = components.setup(world)
	if component_error.is_empty() and not w.get("bindings", {}).is_empty():
		data.components = Components.initial(w)
		# Save the substep too, so a reload never advances or skips a beat.
		data.component_phase = 0.0
	if not world.get("goals", {}).is_empty():
		data.goals = {}
	if world.has("simulation"):
		var cfg = Settings.resolve(world)
		_factions = cfg.factions
		data.sim = {"minute":float(cfg.start), "actors":{}}
		for id in world.actors:
			data.sim.actors[id] = Migration.actor_state(world.actors[id], world)
	if world.has("builds"):
		data.build = {"id":"", "points":{}}
	var ammo = Tactics.initial_ammo(world)
	if not ammo.is_empty():
		data.ammo = ammo
	var clocks = Deadlines.initial(world)
	if not clocks.is_empty(): data.timers = clocks
	var markets = Exchange.initial(world)
	if not markets.is_empty(): data.markets = markets
	var memories = Residents.initial(world)
	if not memories.is_empty(): data.memories = memories
	Residents.sync(self)
	script_error = scripts.setup(w)
	if not w.get("scripts", {}).is_empty():
		data.scripts = {}
		data.script_status = ""
		data.objects = {}
	_state_keys = data.keys()
	_index_levels()
	_arrive(data, w.get("spawn_elevation"))
	for faction in world.factions:
		data.rep[faction] = 0
	Diplomacy.sync(world,data)
	for enemy in world.enemies:
		data.enemy_hp[enemy] = int(world.enemies[enemy].get("hp", 40))
	if data.has("scripts") and not script_error:
		script_error = scripts.begin(self)

func _index_levels() -> void:
	# Maintain the legacy payload for every zone with only ground objects.
	# The compact routing records hold the same physical information as pages.
	_raised.clear()
	_supports.clear()
	if world.has("spawn_elevation"): _raised[world.start] = []
	for prop in world.props.values():
		if prop.has("arrival_elevation"): _raised.get_or_add(prop.to, [])
		if prop.has("elevation"):
			var shapes = _raised.get_or_add(prop.zone, [])
			if prop.kind == "level": shapes.append(prop)

func _floor_at(d: Dictionary) -> float:
	return Terrain.height(world.zones[d.zone], Vector2(d.pos[0], d.pos[1]), _extent)

func _arrive(d: Dictionary, height) -> void:
	if not _raised.has(d.zone):
		d.erase("elevation")
		return
	var ground = _floor_at(d)
	d.elevation = ground if height == null else maxf(ground, height)

func _intersects_slab(y: float, top: float) -> bool:
	# Compare the capsule's center line with the slab. Slight overlap at
	# contact is normal during a physics step. Falling in open air is valid.
	return y < top - 0.03 and y + 1.82 > top - Levels.SLAB + 0.03

func _valid_elevation(d: Dictionary) -> bool:
	if not _raised.has(d.zone): return not d.has("elevation")
	var y = d.get("elevation")
	if not (y is float or y is int) or not is_finite(y) or y < _floor_at(d) - 0.31 or y > 512:
		return false
	var at = Vector2(d.pos[0], d.pos[1])
	for prop in _raised[d.zone]:
		var top = Levels.height_at(prop, at)
		if not is_finite(top): continue
		if _intersects_slab(y, top): return false
		if prop.level.shape in Levels.ENCLOSED and prop.level.get("roof", true) and _intersects_slab(y, top + prop.level.rise):
			return false
	return true

func _amount(n: Variant, low: int = -LIMIT, high: int = LIMIT) -> bool:
	return Playable.whole(n, low, high)

func _valid_entry(group: String, id: Variant, value: Variant) -> bool:
	return Playable.entry(world, group, id, value)

func select_build(id:String, allocation:Dictionary={}) -> String:
	return Builds.select(self,id,allocation)

func level() -> int:
	return Builds.level(world,data.xp)

func skill(id:String) -> int:
	if id not in INITIAL_SKILLS: return 0
	return int(data.skills[id]) + Builds.bonus(world,data,id)

func meets(req: Dictionary) -> bool:
	return explain(req).is_empty()

func explain(req: Dictionary) -> String:
	var unmet = PackedStringArray()
	for group in req:
		if group not in GROUPS or not req[group] is Dictionary:
			return "Unknown requirement."
		for id in req[group]:
			var need = req[group][id]
			if not _valid_entry(group, id, need):
				return "Unknown requirement for %s." % str(id)
			match group:
				"flags":
					if data.flags.get(id, false) != need:
						unmet.append(id.capitalize() + (" required" if need else " already set"))
				"quests":
					if data.quests.get(id, "none") != need:
						var quest = world.quests[id]
						var step = "not started" if need == "none" else quest.stages[need]
						unmet.append("%s • %s" % [quest.name, step])
				_:
					var current = data.inventory.get(id, 0) if group == "items" else data[group].get(id, 0)
					if group == "skills":
						current = skill(id)
					if current < need:
						var label = id.capitalize()
						if group == "items":
							label = world.items[id].name
						if group == "rep":
							label = world.factions[id].name + " reputation"
						unmet.append("%s %d (have %d)" % [label, need, current])
	return " · ".join(unmet)

# Read only the direct deltas so reciprocal links never feed back. Round each
# directed edge independently, then combine all incoming and direct changes.
func _rep_deltas(direct: Dictionary) -> Dictionary:
	if world.has("diplomacy"): return Diplomacy.spread(world,direct)
	var net = direct.duplicate()
	for source in direct:
		var links = world.factions[source].get("links", {})
		for target in links:
			var share = roundi(int(direct[source]) * int(links[target]) / 100.0)
			net[target] = int(net.get(target, 0)) + share
	return net

func drift_hours(hours: int) -> void:
	if not _factions or hours <= 0:
		return
	var direct = {}
	for id in world.factions:
		var amount = int(world.factions[id].get("drift", 0))
		if amount != 0:
			direct[id] = amount
	# Rounding applies once per game hour, even when a tick spans many hours.
	var net = _rep_deltas(direct)
	for id in net:
		data.rep[id] = clampi(int(data.rep[id]) + int(net[id]) * hours, -LIMIT, LIMIT)
	Diplomacy.sync(world,data)

func apply_effects(fx: Dictionary) -> String:
	# Stage just the affected tables. E.g. a missing quest item must leave
	# both the journal and the player's standing with a faction unchanged.
	var edits = {}
	for group in fx:
		if group in ["heal", "xp"]:
			if not _amount(fx[group]):
				return "Invalid %s change." % str(group)
			if group == "heal":
				edits.hp = clampi(data.hp + int(fx.heal), 0, 100)
			else:
				edits.xp = data.xp + int(fx.xp)
				if not _amount(edits.xp, 0):
					return "Invalid experience total."
			continue
		if group not in GROUPS or not fx[group] is Dictionary:
			return "Unknown effect."
		var field = "inventory" if group == "items" else group
		var changed = data[field].duplicate()
		var changes = fx[group]
		for id in changes:
			if not _valid_entry(group, id, changes[id]):
				return "Invalid %s change for %s." % [str(group), str(id)]
		if group == "rep" and _factions:
			changes = _rep_deltas(changes)
		for id in changes:
			var value = changes[id]
			if group == "flags":
				changed[id] = value
			elif group == "quests":
				if value == "none":
					changed.erase(id)
				else:
					changed[id] = value
			else:
				var total = changed.get(id, 0) + int(value)
				if group == "items" and total < 0:
					return "Not enough %s." % world.items[id].name
				if not _amount(total, -LIMIT if group == "rep" else 0):
					return "Invalid %s total." % str(id)
				if group == "items" and total == 0:
					changed.erase(id)
				else:
					changed[id] = total
		edits[field] = changed
	if edits.has("inventory"):
		var reason = Exchange.capacity_error(world,edits.inventory)
		if reason: return reason
	data.merge(edits, true)
	if edits.has("flags"): Residents.sync(self)
	if edits.has("flags") or edits.has("rep"): Diplomacy.sync(world,data)
	for slot in data.equipped:
		if not data.inventory.has(data.equipped[slot]):
			data.equipped[slot] = ""
	return ""

# Keep interaction, event progress and payout in one transaction. Effects
# already replace changed tables. Isolate only the maps changed in place.
func _stage_event(mutable: Array = [], force: bool = false) -> Dictionary:
	if not force and not data.has("goals") and not data.has("memories"):
		return {}
	var before = data
	data = before.duplicate()
	data.equipped = before.equipped.duplicate()
	for field in mutable:
		data[field] = before[field].duplicate()
	return before

func _dispatch(before: Dictionary, events: Array, position: Array = []) -> String:
	if not before.is_empty():
		var error = progress(events, before.zone, before.pos, position)
		if not error.is_empty():
			data = before
			return error
	run_scripts(events)
	return ""

## Goal steps and the residents who witness these events.
func progress(events: Array, zone: String, pos: Array, position: Array = []) -> String:
	var error = Goals.fire_many(self, events)
	if error.is_empty() and data.has("memories"):
		Residents.observe(self,events,zone,pos,position)
		Diplomacy.sync(world,data)
	return error

## Script handlers for these events. A failing script stops only itself;
## script_error keeps the latest error while other scripts keep running.
func run_scripts(events: Array, dt: float = 0.0) -> String:
	if not data.has("scripts") or (script_error and scripts.failed.is_empty()):
		return script_error
	var error = scripts.fire(self, events, dt)
	if error: script_error = error
	return error

func talk_to(actor_id: String) -> String:
	if not world.actors.has(actor_id) or Objects.zone_of(self, "actors", actor_id) != data.zone:
		return "That person is somewhere else."
	if data.hp <= 0:
		return "You have fallen."
	var before = _stage_event()
	var error = begin(world.actors[actor_id].get("dialogue", ""))
	if not error.is_empty():
		return error
	return _dispatch(before, [["talk", actor_id]])

func begin(id: String) -> String:
	if id != "" and not world.dialogue.has(id):
		return "No conversation found."
	if id != "" and data.hp <= 0:
		return "You have fallen."
	data.talk = id
	return ""

func choose(index: int) -> String:
	if data.hp <= 0:
		return "You have fallen."
	if not world.dialogue.has(data.talk):
		return "No conversation is active."
	# The caller passes an original choice index, never a filtered list index.
	var choices = world.dialogue[data.talk].choices
	if index < 0 or index >= choices.size():
		return "That response is unavailable."
	var choice = choices[index]
	var locked = explain(choice.get("requires", {}))
	if not locked.is_empty():
		return locked
	var next = choice.get("next", "")
	if next != "" and not world.dialogue.has(next):
		return "The next line is missing."
	var error = apply_effects(choice.get("effects", {}))
	if error.is_empty():
		data.talk = next
	return error

## Called once per fixed component step of active play. Unlike interaction,
## general game time belongs to the controller, not a logical rehearsal.
func tick_components() -> String:
	if component_error or not data.has("components"):
		return component_error
	component_error = components.tick(data, COMPONENT_STEP)
	if component_error.is_empty():
		Residents.sync(self)
		Diplomacy.sync(world, data)
	return component_error

func interact(prop_id: String) -> String:
	if data.hp <= 0:
		return "You have fallen."
	if not world.props.has(prop_id) or world.props[prop_id].zone != data.zone:
		return "That object is somewhere else."
	var prop = world.props[prop_id]
	var locked = explain(prop.get("requires", {}))
	if not locked.is_empty():
		return locked
	var talk = prop.get("dialogue", "")
	if talk != "" and not world.dialogue.has(talk):
		return "Conversation unavailable."
	var events = [["interact", prop_id]]
	var bound = world.get("bindings", {}).has(prop_id)
	if bound and component_error: return component_error
	var before = _stage_event(["taken"] if prop.kind == "pickup" else [], bound)
	if bound:
		# Other props are read-only. Share those records until a write. The
		# interaction and any objective it completes must commit together.
		data.components = before.components.duplicate()
		data.components[prop_id] = before.components[prop_id].duplicate(true)
		data.flags = before.flags.duplicate()
		var reason = components.use(data, prop_id)
		if reason:
			data = before
			return reason
		Residents.sync(self)
		Diplomacy.sync(world, data)
	match prop.kind:
		"pickup":
			if data.taken.has(prop_id):
				return "Already collected."
			var count = prop.get("count", 1)
			if not _amount(count, 1):
				return "Invalid pickup count."
			var error = apply_effects({"items": {prop.item: count}})
			if not error.is_empty():
				return error
			data.taken[prop_id] = true
			events.append(["collect", prop_id])
		"portal":
			var arrival = prop.get("arrival", [0, 0])
			if not world.zones.has(prop.get("to", "")) or not _valid_point(arrival):
				return "Destination unavailable."
			data.zone = prop.to
			if data.has("components"): data.component_phase = 0.0
			data.pos = arrival.duplicate()
			_arrive(data, prop.get("arrival_elevation"))
			data.yaw = 0.0
			events.append(["enter", prop.to])
		_:
			if not bound and talk.is_empty() and prop.get("text", "").is_empty() and not Goals.targets(world, "interact", prop_id) and not Exchange.has_station(world,"props",prop_id) and not Residents.targets(world,prop_id) and not scripts.used.has(prop_id):
				return "Nothing to interact with."
	data.talk = talk
	return _dispatch(before, events)

func use_item(id: String) -> String:
	if data.hp <= 0:
		return "You have fallen."
	if not data.inventory.has(id) or not world.items.has(id):
		return "Item unavailable."
	var item = world.items[id]
	match item.kind:
		"armor", "weapon":
			data.equipped[item.kind] = "" if data.equipped[item.kind] == id else id
		"heal":
			if data.hp >= 100:
				return "Already at full health."
			return apply_effects({"heal": int(item.get("value", 25)), "items": {id: -1}})
		_:
			return "Keep this item for later."
	return ""

func attack_damage() -> int:
	var item = world.items.get(data.equipped.weapon, {})
	return maxi(1, int(item.get("value", 10)) + 2 * (skill("combat") - 1) + Builds.bonus(world,data,"damage"))

func armor_rating() -> int:
	return maxi(0, int(world.items.get(data.equipped.armor, {}).get("value", 0)) + Builds.bonus(world,data,"armor"))

func attack(id: String, damage_override: int = -1, position: Array = []) -> String:
	# The encounter controller can supply a resolved shot including bonuses.
	if damage_override < -1: return "Invalid damage."
	if position and not _valid_point(position): return "Invalid target position."
	if not Modules.enabled(world, "combat"):
		return "Combat is disabled."
	if data.hp <= 0:
		return "You have fallen."
	if not world.enemies.has(id) or world.enemies[id].zone != data.zone or data.dead.has(id):
		return "No target."
	var remaining = maxi(0, data.enemy_hp[id] - (attack_damage() if damage_override == -1 else damage_override))
	if remaining == 0:
		var before = _stage_event(["enemy_hp", "dead"])
		var error = apply_effects({"items": world.enemies[id].get("drops", {})})
		if not error.is_empty():
			return error
		data.dead[id] = true
		data.enemy_hp[id] = 0
		return _dispatch(before, [["defeat", id]], position)
	data.enemy_hp[id] = remaining
	return ""

## Returns the damage dealt, before any on fall handler changes health.
func hurt(amount: int) -> int:
	if amount <= 0 or not Modules.enabled(world, "combat"):
		return 0
	var dealt = mini(data.hp, maxi(1, amount - armor_rating()))
	data.hp -= dealt
	if data.hp == 0:
		data.talk = ""
		run_scripts([["fall"]])
	return dealt

func _valid_point(point: Variant) -> bool:
	if not point is Array or point.size() != 2:
		return false
	for n in point:
		if not (n is int or n is float) or not is_finite(n) or absf(n) > _extent + 0.001:
			return false
	return true

func _elapsed(value: Variant, maximum: float) -> bool:
	return (value is int or value is float) and is_finite(value) and value >= 0 and value <= maximum

# A player can save mid-fall. Residents always stand on a named surface
# or the terrain. Cache an 8 m tile only when a vertical save needs it.
func _resident_supported(actor: Dictionary) -> bool:
	var y = actor.get("elevation")
	if not (y is int or y is float) or not is_finite(y) or y < -128 or y > 268: return false
	var ground = _floor_at(actor)
	if y < ground - 0.08: return false
	var ok = absf(y - ground) <= 0.08
	var at = Vector2(actor.pos[0], actor.pos[1])
	if not _raised.has(actor.zone): return ok
	var bins = _supports.get_or_add(actor.zone, {})
	var tile = Vector2i((at / 8.0).floor())
	if not bins.has(tile):
		var center = Vector2(tile) * 8.0 + Vector2(4, 4)
		var local = []
		for prop in _raised[actor.zone]:
			if center.distance_to(Vector2(prop.pos[0], prop.pos[1])) <= Levels.radius(prop) + 5.66:
				local.append(prop)
		bins[tile] = local
	for prop in bins[tile]:
		var top = Levels.height_at(prop, at)
		if not is_finite(top): continue
		if absf(y - top) <= 0.08: ok = true
		elif _intersects_slab(y, top): return false
		if prop.level.shape in Levels.ENCLOSED and prop.level.get("roof", true):
			top += prop.level.rise
			if absf(y - top) <= 0.08: ok = true
			elif _intersects_slab(y, top): return false
	return ok

func _valid_sim(snapshot: Variant, changed: bool) -> bool:
	if not snapshot is Dictionary or snapshot.size() != 2 or not _elapsed(snapshot.get("minute"), LIMIT):
		return false
	if not snapshot.get("actors") is Dictionary or snapshot.actors.size() != world.actors.size():
		return false
	for id in world.actors:
		var actor = snapshot.actors.get(id)
		var vertical = Altitude.vertical(world.actors[id])
		if not actor is Dictionary or actor.size() != 7 + int(vertical) or not actor.get("reacting") is bool or actor.has("elevation") != vertical:
			return false
		if not actor.get("zone") is String or not Playable.numbers(actor.get("pos"), 2):
			return false
		var home = Migration.actor_state(world.actors[id], world)
		if actor.zone != home.zone or Vector2(actor.pos[0], actor.pos[1]) != Vector2(home.pos[0], home.pos[1]) or not is_same(actor.get("elevation"), home.get("elevation")):
			if not world.zones.has(actor.zone) or not _valid_point(actor.pos): return false
			# Scripts may have moved this person, or the floor under them.
			if vertical and not changed and not _resident_supported(actor): return false
		if not actor.get("activity") is String:
			return false
		var last = maxi(0, world.actors[id].get("patrol", []).size() - 1)
		if not _amount(actor.get("patrol"), 0, last):
			return false
		if not _elapsed(actor.get("wait"), 1.5) or not _elapsed(actor.get("pending"), 10.0):
			return false
	return true

func _valid_data(candidate: Variant) -> bool:
	if not candidate is Dictionary or candidate.size() != _state_keys.size() + int(candidate.has("elevation")) or not candidate.has_all(_state_keys):
		return false
	if component_error: return false
	if not candidate.has("objects"): return _valid_fields(candidate)
	if not Objects.valid(self, candidate.objects): return false
	# Check the rest against the world as that session left it, where a copy
	# is a record like any other.
	var current = world
	world = Objects.played(authored, candidate.objects)
	_index_levels()
	var sound = _valid_fields(candidate)
	world = current
	_index_levels()
	return sound

func _valid_fields(candidate: Dictionary) -> bool:
	if candidate.has("components"):
		if not candidate.components is Dictionary or not Components.valid(world, candidate.components):
			return false
		var phase = candidate.component_phase
		if not (phase is float or phase is int) or not is_finite(phase) or phase < 0 or phase >= COMPONENT_STEP:
			return false
	if candidate.has("scripts"):
		if (script_error and scripts.failed.is_empty()) or not scripts.valid(candidate.scripts): return false
		if not candidate.script_status is String or candidate.script_status.length() > scripts.Parse.MAX_TEXT: return false
	if candidate.has("build") and not Builds.valid_selection(world,candidate.build):
		return false
	if candidate.has("ammo") and not Tactics.valid_ammo(world,candidate.ammo):
		return false
	if candidate.has("sim") and not _valid_sim(candidate.sim, not candidate.get("objects", {}).is_empty()):
		return false
	if candidate.has("goals"):
		if not candidate.goals is Dictionary:
			return false
		for id in candidate.goals:
			if not world.goals.has(id) or not _amount(candidate.goals[id], 1, world.goals[id].steps.size()):
				return false
	if candidate.has("timers") and not Deadlines.valid(world,candidate.timers,candidate.goals): return false
	if candidate.has("markets") and not Exchange.valid(world,candidate.markets): return false
	if candidate.has("memories") and not Residents.valid(world,candidate.memories,candidate.sim.minute): return false
	if not candidate.zone is String or not world.zones.has(candidate.zone):
		return false
	if not _valid_point(candidate.pos) or not (candidate.yaw is int or candidate.yaw is float) or not is_finite(candidate.yaw):
		return false
	if not _valid_elevation(candidate): return false
	if not _amount(candidate.hp, 0, 100) or not _amount(candidate.xp, 0):
		return false
	if not candidate.talk is String or (candidate.talk != "" and not world.dialogue.has(candidate.talk)):
		return false
	for group in GROUPS:
		var values = candidate.inventory if group == "items" else candidate[group]
		if not values is Dictionary:
			return false
		for id in values:
			if not _valid_entry(group, id, values[id]):
				return false
			if (group == "items" and values[id] <= 0) or (group == "skills" and values[id] < 0):
				return false
	if not candidate.skills.has_all(INITIAL_SKILLS.keys()) or not candidate.rep.has_all(world.factions.keys()):
		return false
	if Exchange.capacity_error(world,candidate.inventory) or not Diplomacy.valid(world,candidate): return false
	if candidate.has("memories"):
		var trial = {"world": world, "data": candidate.duplicate()}
		Residents.sync(trial)
		if trial.data.flags != candidate.flags: return false
	if not candidate.equipped is Dictionary or candidate.equipped.size() != 2:
		return false
	for slot in ["weapon", "armor"]:
		var id = candidate.equipped.get(slot)
		if not id is String or (id != "" and (not candidate.inventory.has(id) or world.items[id].kind != slot)):
			return false
	if not candidate.taken is Dictionary or not candidate.dead is Dictionary or not candidate.enemy_hp is Dictionary:
		return false
	for id in candidate.taken:
		if not world.props.has(id) or world.props[id].kind != "pickup" or not candidate.taken[id] is bool or not candidate.taken[id]:
			return false
	if not candidate.enemy_hp.has_all(world.enemies.keys()) or candidate.enemy_hp.size() != world.enemies.size():
		return false
	for id in candidate.dead:
		if not world.enemies.has(id) or not candidate.dead[id] is bool or not candidate.dead[id]:
			return false
	for id in candidate.enemy_hp:
		if not _amount(candidate.enemy_hp[id], 0, int(world.enemies[id].get("hp", 40))):
			return false
		if candidate.dead.has(id) != (candidate.enemy_hp[id] == 0):
			return false
	return true

func _read_slot(path: String) -> Dictionary:
	var file = FileAccess.open(path, FileAccess.READ)
	if not file:
		return {"error": "No save found."}
	if file.get_length() > MAX_FILE:
		return {"error": "Save exceeds 16 MiB."}
	var raw = file.get_as_text()
	file.close()
	var parser = JSON.new()
	var envelope = parser.data if parser.parse(raw) == OK else null
	if not envelope is Dictionary or not _amount(envelope.get("version"), SAVE_VERSION, SAVE_VERSION):
		return {"error": "Damaged or unsupported save format."}
	if not envelope.get("world") is String:
		return {"error": Migration.MISMATCH}
	# Legacy saves have only a payload checksum. New saves also bind the
	# world and ordering key so damaged metadata cannot reorder the ring.
	var stamp = int(FileAccess.get_modified_time(path)) * 1000
	if envelope.has("stamp") or envelope.has("header"):
		if not _amount(envelope.get("stamp"), 1, 253402300799999):
			return {"error":"Invalid save timestamp."}
		stamp = int(envelope.stamp)
		if envelope.get("header") != (envelope.world + ":" + str(stamp)).sha256_text():
			return {"error":"Save header checksum failed."}
	var payload = envelope.get("payload")
	if not payload is String or not envelope.get("sha256") is String or payload.sha256_text() != envelope.sha256:
		return {"error": "Save checksum failed."}
	var candidate = parser.data if parser.parse(payload) == OK else null
	if envelope.world != _world_hash:
		var migrated = Migration.upgrade(world, _world_hash, envelope.world, candidate)
		if migrated.has("error"):
			return migrated
		candidate = migrated.data
		# An approved change can switch a single-surface zone to explicit
		# heights (for example a hanging sign). Never guess a stacked floor.
		if _valid_point(candidate.get("pos")) and world.zones.has(candidate.get("zone")):
			if _raised.has(candidate.zone) and _raised[candidate.zone].is_empty() and not candidate.has("elevation"):
				_arrive(candidate, null)
			elif not _raised.has(candidate.zone) and (candidate.get("elevation") is float or candidate.get("elevation") is int):
				if absf(candidate.elevation - _floor_at(candidate)) <= 0.31:
					candidate.erase("elevation")
	# Saves from before scripts could change objects have no list of changes.
	if candidate is Dictionary and _state_keys.has("objects") and not candidate.has("objects"): candidate.objects = {}
	if not _valid_data(candidate):
		return {"error": "The save contains invalid game data."}
	# Godot JSON.parse_string yields floats. Preserve the integer counter API.
	candidate.hp = int(candidate.hp)
	candidate.xp = int(candidate.xp)
	if candidate.has("components"):
		candidate.component_phase = float(candidate.component_phase)
		for rec in candidate.components.values():
			rec.uses = int(rec.uses)
	if candidate.has("build"):
		for key in candidate.build.points:
			candidate.build.points[key] = int(candidate.build.points[key])
	for made in candidate.get("objects",{}).values():
		if made.has("health"): made.health = int(made.health)
	for market in candidate.get("markets",{}).values():
		market.till = int(market.till)
		for id in market.stock: market.stock[id] = int(market.stock[id])
	for record in candidate.get("memories",{}).values():
		record.trust = int(record.trust)
	for entry in candidate.get("ammo",{}).values():
		entry.loaded = int(entry.loaded)
		entry.reserve = int(entry.reserve)
	if candidate.has("sim"):
		candidate.sim.minute = float(candidate.sim.minute)
		for actor in candidate.sim.actors.values():
			actor.patrol = int(actor.patrol)
			actor.wait = float(actor.wait)
			actor.pending = float(actor.pending)
			if actor.has("elevation"): actor.elevation = float(actor.elevation)
	for field in ["inventory", "skills", "rep", "enemy_hp", "goals"]:
		for id in candidate.get(field, {}):
			candidate[field][id] = int(candidate[field][id])
	return {"error": "", "data": candidate, "stamp":stamp}

## Read-only inventory of compatible saves. Loading still rechecks the file.
func inspect_save(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {"valid":false,"summary":"Empty"}
	var result = _read_slot(path)
	if result.error:
		var foreign = result.error == Migration.MISMATCH
		return {"valid":false,"foreign":foreign,"summary":"Other revision" if foreign else "Damaged"}
	_save_stamp = maxi(_save_stamp, result.stamp)
	var d = result.data
	var date = Time.get_datetime_string_from_unix_time(floori(result.stamp / 1000.0), true)
	var place = world.zones[d.zone].name.left(24)
	if d.has("elevation"): place += " · %.1f m" % d.elevation
	var summary = "%s  ·  %s UTC" % [place, date]
	return {"valid":true,"summary":summary,"stamp":result.stamp}

func _preserve(path: String) -> String:
	# Stage the previous snapshot separately. A failed copy cannot truncate
	# the last good backup. No rename occurs until the staged bytes validate.
	var prior = path + ".bak.tmp"
	if DirAccess.copy_absolute(path, prior) != OK or _read_slot(prior).error:
		return "Cannot verify the previous save."
	if DirAccess.rename_absolute(prior, path + ".bak") != OK:
		return "Cannot preserve the previous save."
	return ""


func save_game(path: String = "user://grove_slot.json") -> String:
	if not _valid_data(data):
		return "Cannot save invalid player state."
	var stamp = maxi(_save_stamp + 1, floori(Time.get_unix_time_from_system() * 1000.0))
	var payload = JSON.stringify(data, "", true, true)
	var envelope = JSON.stringify({
		"version": SAVE_VERSION, "world": _world_hash,
		"stamp":stamp, "header":(_world_hash + ":" + str(stamp)).sha256_text(),
		"payload": payload, "sha256": payload.sha256_text()
	})
	if envelope.to_utf8_buffer().size() > MAX_FILE:
		return "Save exceeds 16 MiB."
	var temp = path + ".tmp"
	# Protect the only recoverable copy after interruption of a first save.
	if FileAccess.file_exists(temp) and _read_slot(temp).error.is_empty() and _read_slot(path).error and _read_slot(path+".bak").error:
		if DirAccess.rename_absolute(temp, path+".bak") != OK:
			return "Cannot preserve the interrupted save."
	var file = FileAccess.open(temp, FileAccess.WRITE)
	if not file:
		return "Cannot open the save folder."
	file.store_string(envelope)
	file.close()
	if not _read_slot(temp).error.is_empty():
		DirAccess.remove_absolute(temp)
		return "Cannot verify the new save."
	# Preserve the latest *valid* backup even if the primary slot is corrupt.
	if FileAccess.file_exists(path) and _read_slot(path).error.is_empty():
		var err = _preserve(path)
		if err:
			DirAccess.remove_absolute(temp)
			return err
	if DirAccess.rename_absolute(temp, path) != OK:
		return "Cannot replace the save."
	_save_stamp = stamp
	return ""

func load_game(path: String = "user://grove_slot.json") -> String:
	var result = _read_slot(path)
	if result.error.is_empty():
		data = result.data
		_save_stamp = maxi(_save_stamp, result.stamp)
		if not scripts.failed.is_empty():
			script_error = ""
			scripts.failed.clear()
		scripts.reports.clear()
		scripts.touched = {}
		scripts.take_errors()
	return result.error
