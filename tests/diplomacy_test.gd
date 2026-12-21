extends SceneTree
## Local authoring through to cross-zone play, replay, rollback and save validation.
const Diplomacy = preload("res://runtime/diplomacy.gd")
const Migration = preload("res://runtime/migration.gd")
const Simulation = preload("res://runtime/simulation.gd")
const State = preload("res://runtime/state.gd")
const Graph = preload("res://addons/grove/graph.gd")
const Store = preload("res://addons/grove/workspace.gd")
const English = preload("res://addons/grove/english.gd")
const Brief = preload("res://addons/grove/brief.gd")
const Explorer = preload("res://addons/grove/explorer.gd")
const SOURCE = """Disable combat, inventory and journal. Enable progression.
Set the build budget to 2 points.
Add a build named Guide with 2 speech. Add a build named Maker with 2 repair.
Link Main to Harbor. Add a faction named Tide. Add a faction named Relay. Add a faction named Sun.
Share reputation from Tide to Relay by 50%. Share reputation from Relay to Sun by -50%.
Propagate reputation up to 2 hops. Track relations between Tide and Sun as Coast.
Set Coast's conflict threshold to 10. Set Coast's alliance threshold to 5.
Use treaty as the ceasefire flag for Coast.
Add a console named Signal in Main at (0, 3). Add a goal named Send: use Signal.
When Send is complete give 8 rep with Tide.
Require coast_conflict is true for main_to_harbor.
Add an actor named Reed in Harbor at (4, -3).
When coast_conflict is true send Reed to Harbor at (4, 0) to watch the crossing.
Add a console named Desk in Harbor at (0, 2).
Add a line named Terms for Desk: "What should we do?"
Add a choice "Pause" to Terms if coast_conflict is true and speech >= 3 then set treaty true.
Add a choice "Restore service" to Terms if repair >= 3 and coast_conflict is true then give 7 rep with Sun.
Add a choice "Leave" to Terms.
Add a lantern named Bell in Harbor at (3, 2). Require coast_ceasefire is true for Bell.
Add a lantern named Beam in Harbor at (-3, 2). Require coast_allied is true for Beam.
Add a goal named Pause: use Bell. Add a goal named Join: use Beam."""
var checks = 0
var failures = 0
var slot = "user://diplomacy-%s-%s.json" % [OS.get_process_id(),Time.get_ticks_usec()]

func expect(ok: bool, label: String):
	checks += 1
	if not ok:
		printerr("FAILED ",label)
		failures += 1

func _edit(w: Dictionary, text: String) -> Dictionary:
	var plan = English.plan(text,w)
	return plan if plan.has("error") else Store.apply(w,plan)

func _links():
	var w = {"diplomacy":{"hops":6},"factions":{
		"a":{"links":{"b":100,"c":100}},
		"b":{"links":{"d":100,"a":100}},
		"c":{"links":{"d":100}},
		"d":{"links":{"a":100,"e":-50}},
		"e":{"links":{"b":100}}}}
	var direct = {"a":3}
	expect(Diplomacy.spread(w,direct) == {"a":3,"b":3,"c":3,"d":3,"e":-2},"diamond cap, cycle, signed rounding")
	expect(Diplomacy.spread(w,{"a":-3}) == {"a":-3,"b":-3,"c":-3,"d":-3,"e":2},"negative source cap")
	expect(direct == {"a":3},"input untouched")
	w.factions.c.links.d = -100
	expect(Diplomacy.spread(w,direct) == {"a":3,"b":3,"c":3},"cancelling arrivals stop")
	w.diplomacy.hops = 1
	expect(Diplomacy.spread(w,{"b":2,"a":3}) == {"a":5,"b":5,"c":3,"d":2},"simultaneous sources")
	w.diplomacy.hops = 6
	expect(Diplomacy.spread(w,{"a":3,"b":2}) == Diplomacy.spread(w,{"b":2,"a":3}),"order independent")
	w.factions.a.links.d = 50
	expect(Diplomacy.spread(w,direct).d == 2,"first arrival suppresses later arrivals")

func _author(w: Dictionary):
	var snapshot = w.duplicate(true)
	expect("diplomacy.pacts.coast.a" in Graph.references(w,"factions","tide"),"reference index")
	var missing = w.duplicate(true)
	missing.diplomacy.pacts.coast.b = "missing"
	expect(Graph.errors(missing).is_empty(),"missing faction")
	for instruction in ["Propagate reputation up to 0 hops", "Set reputation propagation to 7 hops", "Set Coast's alliance threshold to 0", "Track relations between Tide and Tide as Twin", "Track relations between Sun and Tide as Reverse", "Track relations between Sea and Tide as Unknown", "Use coast_allied as the ceasefire flag for Coast"]:
		expect(_edit(w,instruction).has("world"),instruction)
	for instruction in ["Track relations between Tide and Relay as Coast", "Remove pact Missing"]:
		expect(_edit(w,instruction).has("error"),instruction)
	for bad in [null,{},{"hops":true},{"hops":1.1},{"hops":INF},{"pacts":1},{"extra":1},
			{"pacts":{"bad":null}},{"pacts":{"bad name":{}}},{"pacts":{"coast":{"a":"tide","b":"sun"}}}]:
		expect(Graph.errors(w.merged({"diplomacy":bad},true)).is_empty(),"keep "+str(bad))
	var forbidden = w.duplicate(true)
	forbidden.goals.send.effects.flags = {"coast_conflict":true}
	expect(Graph.errors(forbidden).is_empty(),"store computed flag overrides")
	var revised = _edit(w,"Set Coast's conflict threshold to 7\nClear ceasefire flag for Coast\nPropagate reputation for 1 hop")
	expect(revised.has("world"),str(revised.get("error","revise")))
	if revised.has("world"):
		var spec = revised.world.diplomacy
		expect(spec.hops == 1 and spec.pacts.coast.conflict == 7 and not spec.pacts.coast.has("truce"),"independent edits")
	var removed = _edit(w,"Remove pact Coast")
	expect(removed.has("world") and removed.world.diplomacy.pacts.is_empty(),"remove pact")
	var reset = _edit(w,"Clear diplomacy")
	expect(reset.has("world") and not reset.world.has("diplomacy"),"return to one hop")
	expect(w == snapshot,"immutable world")
	var changed = w.duplicate(true)
	changed.diplomacy.hops = 4
	expect(Migration.prepare(w,changed).has("error"),"reject reinterpreted rules")
	changed = w.duplicate(true)
	changed.title = "New title"
	expect(Migration.prepare(w,changed).has("world"),"allow unrelated revision")

func _play(w: Dictionary):
	var routes = Explorer.explore(w)
	for row in [["guide",0,"ceasefire","bell","pause"],["maker",1,"allied","beam","join"]]:
		var a = State.new()
		a.reset(w)
		expect(a.data.flags.get("coast_neutral",false) and a.select_build(row[0]) == "","neutral at start")
		expect(a.interact("main_to_harbor") != "","portal locked")
		expect(a.interact("signal") == "" and a.data.rep == {"tide":8,"relay":4,"sun":-2},"first reward propagates")
		expect(a.data.flags.get("coast_conflict",false),"conflict at exact gap")
		expect(a.interact("main_to_harbor") == "" and a.data.zone == "harbor","conflict opens crossing")
		expect(a.interact("desk") == "" and a.choose(1-row[1]) != "","wrong skill locked")
		expect(a.choose(row[1]) == "" and a.data.flags.get("coast_"+row[2],false),"resolve as "+row[2])
		expect(not a.data.flags.get("coast_conflict",true) and row[2].capitalize() in " ".join(Diplomacy.lines(w,a.data)),"HUD follows state")
		var saved = a.data.duplicate(true)
		expect(a.save_game(slot) == "","save "+row[0])
		a.reset(w)
		# Portal coordinates become JSON numbers on load.
		saved.pos = [float(saved.pos[0]),float(saved.pos[1])]
		expect(a.load_game(slot) == "" and a.data == saved,"load in second zone")
		expect(a.interact(row[3]) == "" and a.data.goals.get(row[4]) == 1,"saved gate")
		a.data.flags.coast_neutral = true
		expect(a.save_game(slot) != "","reject forged diplomacy")
		var route = routes.actions.get("goal."+row[4],[])
		expect(not route.is_empty(),"route "+row[4])
		if not route.is_empty():
			var replay = Explorer.replay(w,route)
			expect(replay.error == "" and replay.data.build.id == row[0] and replay.data.goals.get(row[4]) == 1,"replay "+row[0])

func _drift(w: Dictionary):
	var a = State.new()
	var t = w.duplicate(true)
	t.factions.tide.drift = 4
	t.simulation.rate = 60
	a.reset(t)
	var sim = Simulation.new()
	sim.setup(a)
	sim.tick(2.0,{},Vector2.ZERO)
	var reed = a.data.sim.actors.reed
	expect(reed.reacting and reed.activity == "watch the crossing" and reed.pos[1] > -3.0,"offscreen actor reacts to conflict")
	expect(a.data.rep == {"tide":8,"relay":4,"sun":-2} and a.data.flags.get("coast_conflict",false),"hourly changes")
	var before = a.data.duplicate(true)
	expect(a.apply_effects({"rep":{"sun":7},"flags":{"treaty":true},"items":{"missing":-2}}) != "" and a.data == before,"failed action leaves all standing and modes unchanged")
	expect(a.apply_effects({"flags":{"treaty":true},"rep":{"sun":7}}) == "" and a.data.flags.get("coast_ceasefire",false),"ceasefire overrides alliance")
	sim.tick(0.1,{},Vector2.ZERO)
	expect(not reed.reacting,"ceasefire stands down watcher")
	expect(a.apply_effects({"flags":{"treaty":false}}) == "" and a.data.flags.get("coast_allied",false),"resume from live standing")
	a.drift_hours(3)
	expect(a.data.flags.get("coast_conflict",false),"drift reopens conflict")
	t.simulation.factions = false
	a.reset(t)
	a.drift_hours(3)
	a.apply_effects({"rep":{"tide":18}})
	expect(a.data.rep.relay == 0 and a.data.rep.tide == 18 and a.data.flags.get("coast_neutral",false),"explicit opt-out")
	t.erase("diplomacy")
	t.simulation.factions = true
	a.reset(t)
	a.drift_hours(2)
	expect(a.data.rep == {"tide":8,"relay":4,"sun":0} and a.data.flags.is_empty(),"legacy one hop")

func _repeated():
	var small = Brief.compile("""Disable combat, progression, inventory and journal.
Add a faction named Red. Add a faction named Blue.
Track relations between Red and Blue as Match. Set Match's conflict threshold to 3.
Add a console named Point at (0, 2). Add a line named Score for Point: "Award a point?"
Add a choice "Yes" to Score then give 1 rep with Red.
Add a lantern named Win at (3, 2). Require match_conflict is true for Win.
Add a goal named Finish: use Win.""",Store.blank())
	expect("world" in small,str(small.get("error","repeated rewards")))
	if small.has("world"):
		var route = Explorer.explore(small.world).actions.get("goal.finish",[])
		expect(route.size() == 7 and Explorer.replay(small.world,route).error == "","three rounds before reaching a hidden threshold")

func _initialize():
	_links()
	_repeated()
	var result = Brief.compile(SOURCE,Store.blank())
	expect(not result.has("error"),str(result.get("error","brief")))
	if result.has("world"):
		_author(result.world)
		_play(result.world)
		_drift(result.world)
	for suffix in ["",".bak",".tmp",".bak.tmp"]:
		if FileAccess.file_exists(slot+suffix): DirAccess.remove_absolute(slot+suffix)
	print("Diplomacy · %d checks, %d failures" % [checks,failures])
	quit(int(failures>0))
