extends SceneTree
## Data-only behavior must work without rendering, mounted cells or RPG modules.
const State = preload("res://runtime/state.gd")
const Simulation = preload("res://runtime/simulation.gd")
const Store = preload("res://addons/grove/workspace.gd")
const Settings = preload("res://runtime/settings.gd")
const AWAY = Vector2(30, 30)
var checks = 0
var failures = 0
var state = State.new()
var sim = Simulation.new()
var slot = "user://life_%d.json" % OS.get_process_id()

func check(ok: bool, reason: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(reason)

func _at(pos: Array, x: float, z: float) -> bool:
	return Vector2(pos[0], pos[1]).is_equal_approx(Vector2(x, z))

func _initialize() -> void:
	_clock()
	_reaction()
	_patrol()
	_proximity()
	_detour()
	_travel()
	_crowd()
	for suffix in ["", ".bak", ".tmp"]:
		if FileAccess.file_exists(slot + suffix):
			DirAccess.remove_absolute(slot + suffix)
	print("Simulation: %d checks, %d failures" % [checks, failures])
	quit(1 if failures else 0)

func _world() -> Dictionary:
	var w = Store.blank()
	w.modules = {"combat":false, "progression":false, "journal":false, "inventory":false}
	w.simulation = {"rate":0, "step":1.0}
	w.zones.studio = {"name":"Studio", "style":"empty"}
	w.actors.artist = {"name":"Artist", "zone":"studio", "pos":[0, 0], "speed":2.0}
	return w

func _start(w: Dictionary) -> Dictionary:
	state.reset(w)
	sim.setup(state)
	return state.data.sim.actors.artist

func _stop(at: int, x: int, label: String) -> Dictionary:
	return {"at":at, "zone":"studio", "pos":[x, 0], "activity":label}

func _clock() -> void:
	var legacy = Store.blank()
	state.reset(legacy)
	sim.setup(state)
	sim.tick(3, {}, AWAY)
	check(not state.data.has("sim"), "Legacy worlds remain unchanged")
	var w = _world()
	w.factions.club = {"name":"Club", "drift":2}
	w.simulation = {"start":1439, "rate":1.0, "step":4.0, "factions":true}
	w.actors.artist.schedule = [_stop(1, -8, "Paint"), _stop(720, 8, "Sketch")]
	var actor = _start(w)
	check(actor.activity == "Sketch", "Initially choose the most recent daily goal")
	sim.tick(1, {}, AWAY)
	check(state.data.sim.minute == 1440 and Settings.time_text(state.data.sim.minute) == "00:00", "Wrap the display at midnight")
	check(state.data.rep.club == 2, "Count exactly one hour boundary at midnight")
	check(_at(actor.pos, 0, 0) and actor.pending == 1, "Coarse updates accumulate elapsed time")
	sim.tick(2, {}, AWAY)
	check(state.save_game(slot) == "" and state.load_game(slot) == "", "Save a coarse interval across midnight")
	sim.setup(state)
	actor = state.data.sim.actors.artist
	check(actor.pending == 3 and actor.activity == "Sketch", "Restore the goal at the start of the pending interval")
	sim.tick(1, {}, AWAY)
	check(actor.activity == "Paint" and _at(actor.pos, 0, 0), "Spend two seconds on each side of the schedule boundary")
	check(sim.stats().travel == 8, "Preserve motion within the same inactive update")
	w.simulation.start = 0
	w.simulation.rate = 60
	actor = _start(w)
	check(actor.activity == "Sketch", "Choose yesterday's final entry before the first of today")
	for i in 60:
		sim.tick(1.0 / 60.0, {"artist":true}, AWAY)
	check(state.data.sim.minute == 60 and state.data.rep.club == 2, "Fractional ticks reach the hour")
	sim.tick(24, {}, AWAY)
	check(state.data.sim.minute == 1500 and state.data.rep.club == 50, "Count all elapsed hours on long stalls")
	check(sim.stats().limited == 1 and actor.pending == 0, "Limit elapsed movement on a long stall")
	w.simulation.factions = false
	_start(w)
	sim.tick(5, {}, AWAY)
	check(state.data.rep.club == 0, "Factions can be disabled independently")
	w.simulation.rate = 0.0000001
	_start(w)
	sim.tick(1.0 / 60.0, {}, AWAY)
	check(state.data.sim.minute > 0, "Small positive clock rates are distinct from a frozen clock")

func _reaction() -> void:
	var w = _world()
	w.actors.artist.schedule = [_stop(0, 10, "Paint")]
	w.actors.artist.reaction = {"flag":"rain", "value":true, "pos":[-10, 0], "zone":"studio", "activity":"Shelter"}
	w.props.sprinkler = {"name":"Sprinkler", "kind":"console", "zone":"main", "pos":[0, 5]}
	w.goals = {"test":{"name":"Test the sprinklers", "steps":[{"on":"interact", "target":"sprinkler", "label":"Run the system"}],
		"effects":{"flags":{"rain":true}}}}
	check(Store.Graph.errors(w).is_empty(), "The reaction fixture is a valid game without any RPG modules")
	var actor = _start(w)
	sim.tick(0.75, {}, AWAY)
	check(_at(actor.pos, 0, 0), "An inactive zone does not update every frame")
	check(state.interact("sprinkler") == "" and state.data.flags.rain, "A goal in one zone sets the reaction flag in another")
	check(state.save_game(slot) == "" and state.load_game(slot) == "", "Save a flag change before resuming movement")
	sim.setup(state)
	actor = state.data.sim.actors.artist
	sim.tick(0.25, {}, AWAY)
	check(actor.activity == "Shelter" and _at(actor.pos, 1.5, 0), "Preemption preserves prior pending motion")
	sim.tick(0.75, {}, AWAY)
	check(_at(actor.pos, -0.5, 0) and state.data.sim.minute == 480, "Offscreen reaction moves with frozen clock")
	state.apply_effects({"flags":{"rain":false}})
	sim.tick(1, {}, AWAY)
	check(_at(actor.pos, 1.5, 0) and actor.activity == "Paint", "Return to the current schedule")
	sim.tick(0.5, {}, AWAY)
	check(state.save_game(slot) == "", "Save during an inactive interval")
	sim.tick(0.25, {"artist":null}, AWAY)
	check(_at(actor.pos, 3, 0) and actor.pending == 0, "Mounting a cell consumes the pending time")
	check(state.load_game(slot) == "", "Load a moving actor")
	sim.setup(state)
	sim.tick(0.25, {"artist":null}, AWAY)
	var restored = state.data.sim.actors.artist
	check(_at(restored.pos, 3, 0) and restored.pending == 0 and restored.activity == "Paint", "Rebuild paths without replaying motion")
	check(_at(state.world.actors.artist.pos, 0, 0), "Never mutate the design document")
	w.actors.artist.reaction.activity = "Paint"
	_start(w)
	sim.tick(0.75,{},AWAY)
	state.interact("sprinkler")
	check(state.save_game(slot)=="" and state.load_game(slot)=="","Save pending movement with identical labels")
	sim.setup(state)
	sim.tick(0.25,{},AWAY)
	check(_at(state.data.sim.actors.artist.pos,1.5,0) and state.data.sim.actors.artist.reacting,"Schedule and reaction identity is independent of activity text")
	w.simulation.start = 0
	w.simulation.rate = 1
	w.actors.artist.schedule.append(_stop(1, -8, "Close"))
	actor = _start(w)
	state.interact("sprinkler")
	sim.tick(2, {}, AWAY)
	state.apply_effects({"flags":{"rain":false}})
	sim.tick(1, {}, AWAY)
	check(actor.activity == "Close" and _at(actor.pos, -6, 0), "Choose the current schedule entry after a long interruption")

func _patrol() -> void:
	var w = _world()
	w.actors.artist.patrol = [[1, 0], [3, 0]]
	w.actors.helper = {"name":"Helper", "zone":"studio", "pos":[0, 0], "speed":1,
		"reaction":{"flag":"done", "value":false, "activity":"Help", "zone":"studio", "pos":[0, 4]}}
	w.actors.bystander = {"name":"Bystander", "zone":"studio", "pos":[0, 2]}
	var actor = _start(w)
	sim.tick(1, {}, AWAY)
	check(actor.activity == "Patrol" and actor.patrol == 1 and actor.wait == 1, "Pause after reaching a patrol point")
	check(_at(state.data.sim.actors.helper.pos, 0, 1), "Absent flag means false")
	check(state.data.sim.actors.bystander.activity == "Idle" and not sim.moved.has("bystander"), "Stationary actors remain idle")
	state.apply_effects({"flags":{"done":true}})
	sim.tick(1.5, {}, AWAY)
	check(_at(actor.pos, 2, 0) and actor.patrol == 1, "Resume patrol after exactly 1.5 seconds")
	check(_at(state.data.sim.actors.helper.pos, 0, 0), "Return home without a schedule")
	sim.tick(1, {}, AWAY)
	check(actor.patrol == 0 and _at(actor.pos, 3, 0), "Patrol loops to its first waypoint")

func _proximity() -> void:
	var w = _world()
	w.start = "studio"
	w.actors.artist.schedule = [_stop(0, 12, "Practice")]
	var actor = _start(w)
	var near = {"artist":true}
	sim.tick(0.5, near, Vector2(4, 0))
	check(_at(actor.pos, 1, 0) and sim.moved.has("artist"), "Keep moving when the player is four metres away")
	sim.tick(5, near, Vector2(4, 0))
	check(is_equal_approx(actor.pos[0], 3.15), "Stop close to the player without tunneling")
	sim.tick(0.5, near, Vector2(4, 0))
	check(is_equal_approx(actor.pos[0], 3.15), "Remain clear while the player stands still")
	sim.tick(1, near, Vector2(4, 2))
	check(is_equal_approx(actor.pos[0], 5.15), "Resume after the player steps aside")
	sim.tick(5, near, AWAY)
	sim.tick(1, near, AWAY)
	check(_at(actor.pos, 12, 0) and sim.moved.is_empty(), "Goal arrival ends movement")

func _detour() -> void:
	var w = _world()
	w.actors.artist.schedule = [_stop(0, 8, "Walk")]
	w.props.divider = {"name":"Divider", "zone":"studio", "kind":"wall", "pos":[4, 0], "yaw":90}
	var actor = _start(w)
	sim.tick(2.5, {}, AWAY)
	check(absf(actor.pos[1]) > 2.4, "A coarse tick follows the corners around a rotated wall")
	sim.tick(4, {}, AWAY)
	check(_at(actor.pos, 8, 0) and sim.stats().travel > 8 and sim.stats().routes == 1, "Reuse waypoints until arrival")
	w.simulation.navigation = false
	actor = _start(w)
	sim.tick(2.5, {}, AWAY)
	check(_at(actor.pos, 5, 0), "Direct movement can be requested independently")

func _travel() -> void:
	var w = _world()
	w.zones.loft = {"name":"Loft", "style":"empty"}
	w.props.lift = {"name":"Lift", "zone":"studio", "kind":"portal", "pos":[0, 4], "to":"loft",
		"arrival":[2, 1], "requires":{"flags":{"power":true}}}
	w.actors.artist.schedule = [{"at":0, "zone":"loft", "pos":[2, 5], "activity":"Exhibit"}]
	var actor = _start(w)
	sim.tick(1, {}, AWAY)
	check(actor.zone == "studio" and _at(actor.pos, 0, 0) and sim.stats().blocked == 1, "A locked portal blocks offscreen travel")
	state.apply_effects({"flags":{"power":true}})
	sim.tick(1, {}, AWAY)
	check(_at(actor.pos, 0, 2), "Retry blocked paths after the gate opens")
	state.apply_effects({"flags":{"power":false}})
	sim.tick(1, {}, AWAY)
	check(actor.zone == "studio" and _at(actor.pos, 0, 2), "Recheck the gate on a cached path")
	state.apply_effects({"flags":{"power":true}})
	sim.tick(2, {}, AWAY)
	check(actor.zone == "loft" and _at(actor.pos, 2, 3), "Carry unused travel time into the destination zone")
	check(sim.transferred and sim.stats().transfers == 1 and sim.stats().travel == 6 and sim.moved.has("artist"), "Track relocation separately from walking")
	check(state.data.zone == "main" and state.data.pos == w.spawn, "Actor transfers leave the player alone")
	sim.tick(1, {}, AWAY)
	check(_at(actor.pos, 2, 5) and not sim.transferred, "Complete a route across two unloaded zones")
	w.start = "loft"
	actor = _start(w)
	state.apply_effects({"flags":{"power":true}})
	sim.tick(2, {}, Vector2(2, 1))
	check(actor.zone == "studio", "Avoid arriving on top of the player")
	sim.tick(1, {}, AWAY)
	check(actor.zone == "loft" and _at(actor.pos, 2, 3), "Cross after the destination clears")

func _crowd() -> void:
	var w = _world()
	w.actors.artist.schedule = [_stop(0, 20, "Practice")]
	for i in 255:
		w.actors["person_%d" % i] = w.actors.artist.duplicate(true)
	_start(w)
	var near = {"artist":true}
	for frame in 120:
		sim.tick(1.0 / 60.0, near, AWAY)
		if frame == 59:
			check(sim.stats().routes <= Simulation.MAX_ROUTES + 1 and sim.stats().deferred > 0, "Spread simultaneous path requests over several frames")
	var result = sim.stats()
	check(result.near_updates == 120 and result.far_updates < 1000, "Use coarse updates for the inactive crowd")
	check(result.routes == 256 and result.blocked == 0, "All actors receive a route without starvation")
	var moving = 0
	for actor in state.data.sim.actors.values():
		if actor.pos[0] >= 2 and actor.pos[0] < 4.01:
			moving += 1
	check(moving == 256 and result.active == 1 and result.inactive == 255, "Every actor advances within the speed bound")
