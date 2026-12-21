extends SceneTree
## Movement, persistence, and migration use the authored world even offscreen.
const State = preload("res://runtime/state.gd")
const Simulation = preload("res://runtime/simulation.gd")
const Store = preload("res://addons/grove/workspace.gd")
const Migration = preload("res://runtime/migration.gd")
const Terrain = preload("res://runtime/terrain.gd")
const AWAY = Vector2(25, 30)
const NEAR = {"ari":true}
const HALF = 3.23606797749979 # At 2 m/s, 2 m on ground plus half a 4:8 ramp.
var checks = 0
var failures = 0
var state = State.new()
var sim = Simulation.new()
var slot = "user://travel_sim_%d_%d.json" % [OS.get_process_id(), Time.get_ticks_usec()]

func check(ok: bool, label: String) -> bool:
	checks += 1
	if not ok:
		failures += 1
		push_error(label)
	return ok

func _clear():
	for suffix in ["", ".tmp", ".bak", ".bak.tmp"]:
		if FileAccess.file_exists(slot + suffix):
			DirAccess.remove_absolute(slot + suffix)

func _init():
	_climb()
	_interrupt()
	_avoidance()
	_transfer()
	_terrain()
	_revisions()
	_queue()
	_roof()
	_options()
	_distant()
	_seed()
	_clear()
	print("Resident travel · %d checks, %d failures" % [checks, failures])
	quit(int(failures > 0))

func _stop(z, y, at = 0, activity = "Patrol", zone = "main") -> Dictionary:
	return {"at":at, "zone":zone, "pos":[0, z], "activity":activity, "elevation":y}

func _world() -> Dictionary:
	var w = Store.blank()
	w.simulation = {"start":0, "rate":0, "step":1.0, "navigation":true}
	w.props.ramp = {"name":"Rise", "zone":"main", "pos":[0,0], "elevation":0,
		"kind":"level", "level":{"shape":"ramp", "width":4, "depth":8, "rise":4}}
	w.props.deck = {"name":"Walk", "zone":"main", "pos":[0,-8], "elevation":4,
		"kind":"level", "level":{"shape":"deck", "width":6, "depth":8, "rise":4, "rails":false}}
	w.actors.ari = {"name":"Ari", "zone":"main", "pos":[0,6], "speed":2, "schedule":[_stop(-6, 4)]}
	return w

func _start(w: Dictionary) -> Dictionary:
	var result = Store.verify(w)
	check(not result.has("error"), result.get("error", "Valid study"))
	state.reset(w)
	sim.setup(state)
	return state.data.sim.actors.ari

func _at(a: Dictionary, z: float, y: float, detail: String):
	check(Vector3(a.pos[0], a.elevation, a.pos[1]).distance_to(Vector3(0,y,z)) < 0.003, "%s · %s" % [detail, a])

func _climb():
	var w = _world()
	var a = _start(w)
	_at(a, 6, 0, "Schedule alone opts in and home follows ground")
	sim.tick(HALF, {}, AWAY)
	_at(a, 0, 2, "Offscreen mid-climb")
	check(absf(sim.stats().travel - 2 * HALF) < 0.001, "Measure distance on incline")
	sim.tick(0.25, {}, AWAY)
	check(a.pending == 0.25, "Unspent offscreen time")
	if not check(state.save_game(slot) == "", "Save at half height"): return
	var snapshot = a.duplicate()
	sim.tick(3.25, {}, AWAY)
	_at(a, -6, 4, "Offscreen arrival")
	check(state.load_game(slot) == "", "Load raised save")
	sim.setup(state)
	a = state.data.sim.actors.ari
	_at(a, 0, 2, "Mid-climb height persisted")
	check(a.pending == 0.25 and a.activity == snapshot.activity, "Pending time and activity persisted")
	sim.tick(3.25, NEAR, AWAY)
	_at(a, -6, 4, "Replanned from a point on the slope")
	for y in [null, 3.0, 8.0, INF, NAN, "4", -5, false]:
		var corrupt = state.data.duplicate(true)
		if y == null: corrupt.sim.actors.ari.erase("elevation")
		else: corrupt.sim.actors.ari.elevation = y
		check(not state._valid_data(corrupt), "Reject invalid resident height %s" % str(y))
	_clear()
	var b = _start(w)
	for i in 420: sim.tick(1.0 / 60.0, NEAR, AWAY)
	_at(b, -6, 4, "Fine steps match coarse movement")
	check(absf(sim.stats().travel - 4 * HALF) < 0.003, "Measure actual walking speed")
	w.actors.ari.pos = [0,-6]
	w.actors.ari.erase("schedule")
	w.actors.ari.patrol = [[0,-6,4],[0,-6]]
	a = _start(w)
	sim.tick(0.5, NEAR, AWAY)
	check(a.patrol == 0 and a.wait == 0 and a.pos[1] != -6, "Coincident XZ needs a route")
	for i in 5:
		sim.tick(3.0, {}, AWAY)
	check(sim.stats().travel > 10 and a.patrol == 1, "Patrol reached raised stop")
	for i in 5:
		sim.tick(3.0, {}, AWAY)
	check(a.patrol == 0 and a.elevation < 4 and sim.stats().travel > 20, "Patrol returned to ground")

func _interrupt():
	var w = _world()
	w.simulation.rate = 1
	w.actors.ari.schedule.append(_stop(6, 0, 3, "Return"))
	var a = _start(w)
	sim.tick(4, {}, AWAY)
	check(a.activity == "Return" and a.pos[1] > 2 and a.pos[1] < 2.5, "Split the tick at minute three, reverse halfway")
	sim.tick(4, {}, AWAY)
	_at(a, 6, 0, "Returned from interrupted ramp")
	w.simulation.rate = 0
	w.actors.ari.reaction = {"flag":"alert", "value":true, "zone":"main", "activity":"Rest", "pos":[0,6],"elevation":0}
	a = _start(w)
	sim.tick(HALF, NEAR, AWAY)
	state.data.flags.alert = true
	sim.tick(0.5, NEAR, AWAY)
	check(a.reacting and a.activity=="Rest" and a.elevation < 2, "Flag interrupts elevated route")
	state.data.flags.alert = false
	sim.tick(5, NEAR, AWAY)
	_at(a, -6, 4, "Resume previously active schedule")

func _avoidance():
	var w = _world()
	w.actors.ari.schedule = [_stop(-10, 4)]
	for layer in [0,4]:
		var a = _start(w)
		sim.tick(10, NEAR, Vector2(0, -7), layer)
		_at(a, -10 if layer==0 else -6.15, 4, "Player on separate or same floor")
		sim.tick(2, NEAR, AWAY)
		_at(a, -10, 4, "Resume after player leaves")
	var a = _start(w)
	sim.tick(10, NEAR, Vector2.ZERO, 2)
	_at(a, 0.85, 1.575, "Sweep a ramp across the player's cross section")
	sim.tick(1, NEAR, Vector2.ZERO, 2)
	_at(a, 0.85, 1.575, "Stay outside the player's collision radius")
	w.actors.ari = {"name":"Ari", "zone":"main", "pos":[0, -10], "patrol":[[0, -6]], "speed":2}
	a = _start(w)
	sim.tick(2.5, NEAR, Vector2(0, -8), 4)
	check(not a.has("elevation") and a.pos[1] == -6, "Ground walker passes under player")

func _transfer():
	var w = _world()
	w.zones.loft = {"name":"Loft", "style":"empty"}
	w.props.upper = w.props.deck.duplicate(true)
	w.props.upper.zone = "loft"
	w.props.upper.elevation = 8
	w.props.gate = {"name":"Gate", "zone":"main", "pos":[0,-7], "elevation":4,
		"kind":"portal", "to":"loft", "arrival":[0,-6], "arrival_elevation":8, "requires":{"flags":{"active":true}}}
	w.actors.ari.schedule = [_stop(-10, 8, 0, "Shift", "loft")]
	var a = _start(w)
	sim.tick(2, {}, AWAY)
	check(sim.stats().blocked==1 and a.pos[1]==6, "Closed elevated portal")
	state.data.flags.active = true
	sim.tick(HALF, NEAR, AWAY)
	_at(a, 0, 2, "Reopened")
	state.data.flags.active = false
	sim.tick(1, NEAR, AWAY)
	_at(a, 0, 2, "Invalidated the cached approach")
	state.data.flags.active = true
	state.data.zone = "loft"
	sim.tick(8, NEAR, Vector2(0,-6), 8)
	check(a.zone=="main" and sim.stats().transfers==0, "Wait until destination floor is clear")
	sim.tick(1, NEAR, Vector2(0,-6), 0)
	check(a.zone=="loft" and sim.stats().transfers==1 and sim.transferred, "Transfer above the player")
	_at(a, -8, 8, "Position on the upper landing")
	sim.tick(2, {}, AWAY)
	_at(a, -10, 8, "Walk away from portal")

func _terrain():
	var w = _world()
	w.props.clear()
	w.actors.ari.elevation = 0
	w.actors.ari.schedule = [_stop(-6,0)]
	w.zones.main.terrain = {"biome":"heath", "features":[{"id":"crest","pos":[0,0],"kind":"hill","radius":5,"height":1.5}]}
	var a = _start(w)
	sim.tick(2.8, {}, AWAY)
	var expected = Terrain.height(w.zones.main, Vector2(a.pos[0], a.pos[1]))
	check(a.elevation > 1.3 and absf(a.elevation - expected) < 0.0001, "Follow the collision heightfield across a hill")
	check(state.save_game(slot) == "", "Supported terrain save")
	_clear()
	var midway = a.duplicate(true)
	a = _start(w)
	for i in 168: sim.tick(1.0/60.0, NEAR, AWAY)
	_at(a, midway.pos[1], midway.elevation, "Same sloped terrain position regardless of tick granularity")
	sim.tick(5, NEAR, AWAY)
	check(sim.stats().travel > 12.2, "Travel measured on terrain")

func _revisions():
	var old = _world()
	old.actors.ari.erase("schedule")
	old.actors.ari.pos = [0,7]
	var a = _start(old)
	a.pos = [0,6.5]
	check(state.save_game(slot) == "" and a.size()==7, "Seven-field legacy resident is unchanged")
	var lifted = _world()
	lifted.actors.luz = {"name":"Luz","zone":"main","pos":[0,-7],"elevation":4}
	var approved = Migration.prepare(old,lifted)
	if not check(approved.has("world"), "Compatible promotion"):return
	check(Migration.errors(approved.world).is_empty(), "Valid conversion metadata")
	var edition = lifted.duplicate(true)
	edition.actors.kai = edition.actors.ari
	edition.actors.erase("ari")
	var renamed = Migration.prepare(approved.world, edition, {"actors":{"ari":"kai"}})
	if not check(renamed.has("world"),"Rename after promotion"):return
	state.reset(renamed.world)
	check(state.load_game(slot) == "", "Load through two revisions")
	_at(state.data.sim.actors.kai, 6.5, 0, "Promoted actor kept its actual ground position")
	_at(state.data.sim.actors.luz, -7, 4, "New actor starts upstairs")
	check(Migration.prepare(approved.world,old).has("error"),"Never drop a stored height")
	_clear()
	a = _start(lifted)
	sim.tick(HALF, NEAR, AWAY)
	check(state.save_game(slot) == "", "Retain slope position through a paint edit")
	var revised = lifted.duplicate(true)
	revised.props.deck.color = "#6655cc"
	var recolored = Migration.prepare(lifted,revised)
	if check(recolored.has("world"), "Compatible paint change"):
		state.reset(recolored.world)
		check(state.load_game(slot) == "", "Load old slot after cosmetic change")
		_at(state.data.sim.actors.ari, 0, 2, "Resident keeps its exact surface")
	_clear()

func _queue():
	var w = _world()
	for n in 23:
		w.actors["mover%d"%n] = w.actors.ari.duplicate(true)
	_start(w)
	sim.tick(1.0, {}, AWAY)
	check(sim.stats().routes == Simulation.MAX_FLOOR_ROUTES and sim.stats().deferred==16, "Bound new floor searches")
	for n in 6: sim.tick(1.0, {}, AWAY)
	for a in state.data.sim.actors.values():
		_at(a,-6,4,"Round-robin deferred travel")
	check(sim.stats().blocked==0, "Deferral never counts as a blocked path")

func _options():
	var w = _world()
	w.actors.ari.erase("schedule")
	w.actors.ari.mind = {"goals":{"focus":{"activity":"Inspect","zone":"main","pos":[0,-7],"elevation":4,"priority":80,"flag":"report","value":true}}}
	var a = _start(w)
	sim.tick(2, {}, AWAY)
	check(a.activity=="Idle" and a.elevation==0, "Retain height when choice inactive")
	state.data.flags.report = true
	sim.tick(9, {}, AWAY)
	_at(a,-7,4,"An actor goal can lie on an upper floor")
	check(state.data.memories.ari.choice=="focus" and a.activity=="Inspect", "Choice selected")
	check(state.save_game(slot) == "" and state.load_game(slot) == "", "Remember elevated choice")
	sim.setup(state)
	a = state.data.sim.actors.ari
	state.data.flags.report = false
	sim.tick(9, {}, AWAY)
	_at(a,6,0,"Return to the original ground position")
	_clear()

func _distant():
	var w = _world()
	w.simulation.streaming = {"enabled":true,"extent":1024}
	w.props.deck.pos[1] += 999.0
	w.props.ramp.pos[1] += 999.0
	w.actors.ari.pos[1] += 999.0
	w.actors.ari.schedule[0].pos[1] += 999.0
	w.actors.ari.speed = 0.6
	var a = _start(w)
	for i in 660: sim.tick(1.0/60.0, NEAR, AWAY)
	check(a.elevation > 1.9 and a.elevation < 2.2, "Slow climb near the edge of a 2 km zone")
	check(absf(a.elevation-(1003-a.pos[1])*0.5)<0.0004,"No height drift on distant inclines")
	if not check(state.save_game(slot)=="" and state.load_game(slot)=="","Save at a distant incline"):return
	sim.setup(state)
	for i in 2: sim.tick(6, {}, AWAY)
	_at(state.data.sim.actors.ari,993,4,"Replan after a distant mid-climb save")
	_clear()

func _roof():
	var w = _world()
	w.props.clear()
	w.props.studio = {"name":"Studio","zone":"main","pos":[0,0],"kind":"level",
		"elevation":0,"level":{"shape":"room","width":10,"depth":10,"rise":4}}
	w.actors.ari = {"name":"Ari","zone":"main","pos":[0,2],"elevation":4,"patrol":[[0,-2,4],[0,2,4]],"speed":2}
	var a = _start(w)
	sim.tick(1, NEAR, Vector2(0,0), 0)
	_at(a,0,4,"Walk across a roof")
	check(state.save_game(slot)=="" and state.load_game(slot)=="", "Persist roof position")
	_clear()
	var bad = state.data.duplicate(true)
	bad.sim.actors.ari.pos[1] = 20.0
	check(not state._valid_data(bad), "Reject floating beside roof")
	bad = state.data.duplicate(true)
	bad.sim.actors.ari.elevation = 2.8
	check(not state._valid_data(bad), "Reject a body intersecting roof slab")

func _seed():
	var old = _world()
	old.actors.clear()
	old.erase("simulation")
	old.zones.main.terrain = {"biome":"snow","features":[{"id":"plaza","kind":"pad","pos":[0,18],"radius":4,"height":-2}]}
	state.reset(old)
	check(state.save_game(slot)=="","Static world slot")
	var revised = old.duplicate(true)
	revised.simulation = {}
	revised.actors.ari = {"name":"Ari","zone":"main","pos":[0,18],"patrol":[[0,18,-2],[0,16]]}
	var seed = Migration.prepare(old,revised)
	if not check(seed.has("world"),"Enable vertical patrol in a static world"):return
	check(Migration.errors(seed.world).is_empty(),"Valid negative height in newly added actor defaults")
	state.reset(seed.world)
	if check(state.load_game(slot)=="","Load old world into newly simulated game"):
		_at(state.data.sim.actors.ari,18,-2,"Absent height follows terrain even below datum")
	var high = seed.world.duplicate(true)
	high.migrations[0].sim.added.ari.elevation = 1e6
	check(Migration.errors(high).is_empty(),"Keep high actor elevation in migration")
	for invalid in [INF,"-2.0",null,NAN]:
		var malformed = seed.world.duplicate(true)
		malformed.migrations[0].sim.added.ari.elevation = invalid
		check(not Migration.errors(malformed).is_empty(),"Reject invalid added actor height")
	_clear()
