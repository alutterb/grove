extends SceneTree
## Exercise the shipped English designs as whole projects through both offline editors.
## docs/measurements/level_walk.gd exercises the exported games through real keys.
const English = preload("res://addons/grove/english.gd")
const Brief = preload("res://addons/grove/brief.gd")
const Store = preload("res://addons/grove/workspace.gd")
const Modules = preload("res://runtime/modules.gd")
const State = preload("res://runtime/state.gd")
const Deadlines = preload("res://runtime/deadlines.gd")

var checks = 0
var failures = 0

func check(ok:bool, reason:String) -> bool:
	checks += 1
	if not ok:
		failures += 1
		printerr("FAILED: ", reason)
	return ok

func _init():
	for title in ["Tides", "Kiln"]:
		var text = FileAccess.get_file_as_string("res://examples/levels/%s.txt" % title.to_lower())
		var original = Store.blank()
		var plan = English.plan(text, original, {})
		if not check(not plan.has("error"), title + " · " + plan.get("error", "English proposal")): continue
		var result = Store.apply(original, plan)
		if not check(result.has("world"), title + " · " + result.get("error", "English transaction")): continue
		var w = result.world
		var brief = Brief.compile(text, original)
		if not check(brief.has("world"), title + " · " + brief.get("error", "Brief transaction")): continue
		check(brief.world == w and brief.repairs.is_empty(), title + " · Same design without auto-repair")
		check(Store.apply(original, brief.plan).get("world") == w, title + " · Replay Brief as an edit")
		check(Brief.is_blank(original), title + " · Both previews preserve the source")
		check(w.title == title and w.has("partition"), title + " · Partitioned design")
		check(not true in Modules.resolve(w).values(), title + " · Independent of RPG modules")
		check(w.actors.is_empty() and w.enemies.is_empty() and w.quests.is_empty(), title + " · No required NPCs or quests")
		if title == "Tides": tides(w)
		else: kiln(w)
	print("Level examples · %d checks, %d failures" % [checks, failures])
	quit(int(failures > 0))

func tides(w:Dictionary):
	var p = w.props
	check(p.passage.pos == p.crossing.pos and p.passage.elevation == 0 and p.crossing.elevation == 4, "One footprint at two heights")
	check(not p.passage.level.roof and not p.archive.level.roof, "Only one slab at each shared height")
	check(p.steps.pos == [4.75, -10.0] and p.steps.level.depth == 6.5 and p.steps.level.rise == 4, "Stair leaves space at the turn")
	check(p.observatory.level.doors == ["right"] and p.observatory.elevation == p.crossing.elevation, "Gallery door faces the bridge")
	check(p.archive.pos == p.observatory.pos and p.archive.elevation == 0, "Two rooms on the same site")
	check(w.bindings.size() == 3 and w.components.moon.tests.size() == 1, "Reusable interactive material with test")
	var s = State.new()
	s.reset(w)
	check(s.interact("ebb") == "" and s.data.flags.get("hightide", false), "Side orb changes the shared material")
	check(s.data.goals.is_empty(), "Side orb cannot finish the central objective")
	check(s.interact("pearl") == "" and s.data.goals.values() == [1], "Central orb completes the objective")
	var edit = English.plan("Set the style of Crossing to workshop.", w, {})
	var expected = w.duplicate(true)
	expected.props.crossing.level.style = "workshop"
	check(Store.apply(w, edit).get("world") == expected and p.crossing.level.style == "lodge", "Only change the requested bridge")

func kiln(w:Dictionary):
	var p = w.props
	check(p.forge.elevation == 4 and p.forge.arrival_elevation == 4 and p.catwalk.pos == p.forge.arrival, "Raised travel at both ends")
	check(p.slide.zone == "foundry" and p.slide.level.shape == "ramp" and p.slide.level.rise == 4, "Second scene has a separate descent")
	var s = State.new()
	s.reset(w)
	Deadlines.advance(s, 60)
	check(s.data.timers.quench.phase == "waiting", "No time pressure before travel")
	check(s.interact("forge") == "" and s.data.zone == "foundry" and s.data.elevation == 4, "Travel to the elevated platform")
	check(s.data.timers.quench.phase == "active" and s.data.goals.quench == 1, "Entering the scene starts the timer")
	Deadlines.advance(s, w.goals.quench.timer.seconds)
	check(s.data.timers.quench.phase == "failed" and s.data.flags.get("cold", false), "Expiry takes the failure path")
	check(s.interact("furnace") == "" and not s.data.flags.get("quenched", false), "Late use cannot complete the goal")
	check(s.interact("return") == "" and s.data.zone == "main" and s.data.elevation == 4, "Return to the raised console")
	check(s.interact("restart") == "" and not s.data.flags.cold and s.data.timers.quench.phase == "active", "Retry clears the miss")
	check(s.interact("forge") == "" and s.interact("furnace") == "" and s.data.flags.get("quenched", false), "Finish on a fresh attempt")
	check(s.data.timers.quench.phase == "complete" and s.data.goals.quench == 2, "Both steps complete")
