extends SceneTree
## Table test over every typed-id-case-siblings member routed through Graph.match_id.
## Covers exact mixed-case IDs, unique case-folded IDs, and case-sibling ambiguity.
const Store = preload("res://addons/grove/workspace.gd")
const Graph = preload("res://addons/grove/graph.gd")
const English = preload("res://addons/grove/english.gd")
const Brief = preload("res://addons/grove/brief.gd")
const Itinerary = preload("res://addons/grove/itinerary.gd")
const Director = preload("res://addons/grove/director.gd")
const Rehearsal = preload("res://addons/grove/rehearsal.gd")
const PlanPolicy = preload("res://addons/grove/plan_policy.gd")
const Audit = preload("res://addons/grove/audit.gd")
const GameChecks = preload("res://addons/grove/game_checks.gd")
const TravelCheck = preload("res://addons/grove/travel_check.gd")
const Impact = preload("res://addons/grove/impact.gd")
const AssetExport = preload("res://addons/grove/asset_export.gd")
const FocusSession = preload("res://addons/grove/focus_session.gd")
const LevelWalk = preload("res://addons/grove/level_walk.gd")
const Lore = preload("res://runtime/lore.gd")
const Atelier = preload("res://runtime/atelier.gd")

var checks = 0
var failures = 0

func check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		printerr("FAILED: ", label)

func _init() -> void:
	run.call_deferred()

func fixture() -> Dictionary:
	var w = Store.blank()
	w.simulation = {"start": 480, "rate": 1}
	w.zones.Harbor = {"name": "North Dock", "style": "empty"}
	w.zones.harbor = {"name": "South Dock", "style": "empty"}
	w.zones.Spire = {"name": "Old Spire", "style": "empty"}
	w.actors.Ada = {"name": "Captain Ada", "zone": "main", "pos": [1, 1], "dialogue": "Intro",
		"mind": {"witnesses": {"SawTheft": {"on": "interact", "target": "Crate", "change": -2}, "sawtheft": {"on": "interact", "target": "crate", "change": -1}},
			"goals": {"Watch": {"zone": "main", "pos": [2, 2], "priority": 10, "memory": "SawTheft"}, "watch": {"zone": "main", "pos": [3, 3], "priority": 5, "memory": "sawtheft"}}}}
	w.actors.ada = {"name": "Junior Ada", "zone": "main", "pos": [2, 1]}
	w.props.Crate = {"name": "Upper Crate", "kind": "box", "zone": "main", "pos": [3, 0], "text": "Alpha", "mesh": Atelier.recipe("cabinets", 1, "dune")}
	w.props.crate = {"name": "Lower Crate", "kind": "box", "zone": "main", "pos": [-3, 0], "text": "Beta", "mesh": Atelier.recipe("cabinets", 2, "dune")}
	w.props.Tower = {"name": "Lone Tower", "kind": "sign", "zone": "main", "pos": [0, 3], "text": "Eastport"}
	w.dialogue.Intro = {"speaker": "Ada", "text": "Hello", "variants": [{"id": "AltLine", "text": "Alt"}],
		"choices": [{"label": "Go", "effects": {"flags": {"GateOpen": true}, "quests": {"Case": "Solved"}}}]}
	w.quests.Case = {"name": "Big Case", "stages": {"Solved": "Done", "solved": "Lower"}, "end": ["Solved"]}
	w.quests.case = {"name": "Small Case", "stages": {"done": "Done"}, "end": ["done"]}
	w.goals = {
		"Deliver": {"name": "Main Delivery", "steps": [{"on": "interact", "target": "Crate"}]},
		"deliver": {"name": "Side Delivery", "steps": [{"on": "interact", "target": "crate"}]}
	}
	w.builds = {"budget": 2, "step": 50, "profiles": {"Scout": {"name": "Scout One", "skills": {"combat": 1}}, "scout": {"name": "Scout Two", "skills": {"speech": 1}}}}
	w.components = {"Tuner": {"params": {"goal": 2}, "state": {"n": 0}, "use": {"n": "n + 1"}, "tests": [{"uses": 1, "expect": {"n": 1}}]},
		"tuner": {"params": {"goal": 3}, "state": {"n": 0}, "use": {"n": "n + 1"}, "tests": [{"uses": 1, "expect": {"n": 1}}]}}
	w.bindings = {"Crate": {"component": "Tuner"}}
	w.lore = {"facts": {
		"Origin": {"subject": "actors.Ada", "field": "home", "value": "Eastport", "source": "props.Tower.text", "stamp": Lore.stamp("props.Tower.text", "Eastport"), "branch": "shared", "from_day": 0, "to_day": Lore.END_DAY, "exception": "", "uses": []},
		"origin": {"subject": "actors.ada", "field": "home", "value": "Westport", "source": "props.Tower.text", "stamp": Lore.stamp("props.Tower.text", "Eastport"), "branch": "shared", "from_day": 0, "to_day": Lore.END_DAY, "exception": "", "uses": []}
	}}
	return w

func run() -> void:
	var w = fixture()
	var zw = Store.blank()
	zw.zones.Harbor = {"name": "North Dock", "style": "empty"}
	zw.zones.harbor = {"name": "South Dock", "style": "empty"}
	zw.zones.Spire = {"name": "Old Spire", "style": "empty"}
	var fw = w.duplicate(true)
	fw.partition = {"size": 32}
	var focus_path = "user://typed-id-focus-%d.json" % Time.get_ticks_usec()
	Store.export_world(fw, focus_path)
	var session = FocusSession.new()
	var open_err = session.open(focus_path)
	check(open_err == "", "Open focus session · " + open_err)
	var idx = Lore.new()
	idx.rebuild(w)

	# One table over every member of the typed-id-case-siblings class.
	var members: Array = [
		["graph.match_id", func():
			return Graph.match_id(w.props, "Crate").get("id") == "Crate" \
				and Graph.match_id(w.props, "crate").get("id") == "crate" \
				and Graph.match_id(w.props, "tower").get("id") == "Tower" \
				and Graph.match_id(w.props, "CRATE").has("ambiguous")],
		["english._find", func():
			var a = English.plan("Color props.Crate red", w)
			var b = English.plan("Color props.tower blue", w)
			var c = English.plan("Color props.CRATE red", w)
			return a.get("ops", [{}])[0].get("id") == "Crate" and b.get("ops", [{}])[0].get("id") == "Tower" and c.has("error")],
		["brief._connect", func():
			var ok = Brief.compile("Link Main to Spire", zw)
			var amb = Brief.compile("Link Main to HARBOR", zw)
			return ok.has("world") and not ok.world.zones.has("spire") and amb.has("error")],
		["director.scope_for", func():
			var s1 = Director.scope_for({"role": "writing", "target": "props.Crate", "request": "Hi"}, true, w, w, {})
			var s2 = Director.scope_for({"role": "writing", "target": "props.tower", "request": "Hi"}, true, w, w, {})
			var s3 = Director.scope_for({"role": "writing", "target": "props.CRATE", "request": "Hi"}, true, w, w, {})
			return s1.get("id") == "Crate" and s2.get("id") == "Tower" and s3.has("error")],
		["itinerary._route", func():
			var ok = Itinerary.expand("Build a route from Main to Spire", zw)
			var amb = Itinerary.expand("Build a route from Main to HARBOR", zw)
			return not ok.has("error") and "Spire" in str(ok.get("commands", [])) and amb.has("error")],
		["lore_english", func():
			var a = English.plan('Use fact Origin in props.Crate.text as "From {value}."', w)
			var b = English.plan('Change fact ORIGIN to "South"', w)
			var applied = Store.apply(w, a) if not a.has("error") else {}
			return applied.has("world") and applied.world.props.Crate.text == "From Eastport." and applied.world.props.crate.text == "Beta" and b.has("error")],
		["lore.find", func():
			var exact = idx.find("Origin", 2)
			return exact.size() > 0 and exact[0].id == "Origin"],
		["residents_english", func():
			var a = English.plan("Remove actors.Ada's goal Watch\nRemove actors.Ada's memory SawTheft", w)
			var b = English.plan("Remove actors.Ada's memory SAWTHEFT", w)
			var applied = Store.apply(w, a) if not a.has("error") else {}
			return applied.has("world") and not applied.world.actors.Ada.mind.goals.has("Watch") and applied.world.actors.Ada.mind.goals.has("watch") and not applied.world.actors.Ada.mind.witnesses.has("SawTheft") and applied.world.actors.Ada.mind.witnesses.has("sawtheft") and b.has("error")],
		["component_english", func():
			var a = English.plan("Give component Tuner a state extra of 5", w)
			var b = English.plan("Give component TUNER a state extra of 5", w)
			var applied = Store.apply(w, a) if not a.has("error") else {}
			return applied.has("world") and applied.world.components.Tuner.state.get("extra") == 5.0 and not applied.world.components.tuner.state.has("extra") and b.has("error")],
		["rehearsal", func():
			var r = Rehearsal.run("Rehearse mixed\nSelect build Scout\nTalk to actors.Ada\nChoose 1\nExpect flag GateOpen is true\nExpect quest quests.Case is Solved\nUse props.Crate\nExpect goal goals.Deliver is complete", w)
			var bad = Rehearsal.run("Rehearse amb\nSelect build Scout\nUse props.CRATE", w)
			return r.get("passed", false) and not bad.get("passed", true)],
		["plan_policy.objectives", func():
			var p = PlanPolicy.new()
			p.requested = [{"name": "goal.Deliver", "seconds": 10}, {"name": "Case.Solved", "seconds": 10}]
			var ok = p.objectives(w, [])
			var p2 = PlanPolicy.new()
			p2.requested = [{"name": "goal.DELIVER", "seconds": 10}]
			return ok.get("targets", {}).has_all(["goal.Deliver", "Case.Solved"]) and p2.objectives(w, []).has("error")],
		["builds_english._lookup", func():
			var a = English.plan("At level 1, give [Scout] a perk named Quick for 1 combat", w)
			var b = English.plan("At level 1, give [SCOUT] a perk named Quick for 1 combat", w)
			var applied = Store.apply(w, a) if not a.has("error") else {}
			return applied.has("world") and applied.world.builds.profiles.Scout.has("perks") and not applied.world.builds.profiles.scout.has("perks") and b.has("error")],
		["audit.parse", func():
			var a = Audit.parse(w, "Audit goal Deliver")
			var b = Audit.parse(w, "Audit goal DELIVER")
			return a.get("target") == "goal.Deliver" and b.has("error")],
		["game_checks", func():
			var z1 = GameChecks._zone(w, "zones.Harbor")
			var z2 = GameChecks._zone(w, "zones.spire")
			var z3 = GameChecks._zone(w, "zones.HARBOR")
			var o1 = GameChecks._objective(w, "goal.Deliver")
			var o2 = GameChecks._objective(w, "Case.Solved")
			var o3 = GameChecks._objective(w, "goal.DELIVER")
			var parsed = GameChecks.parse("Check component Tuner.\nExpect a box named props.Crate in Main.")
			return z1.get("id") == "Harbor" and z2.get("id") == "Spire" and z3.has("error") \
				and o1.get("id") == "goal.Deliver" and o2.get("id") == "Case.Solved" and o3.has("error") \
				and parsed.get("checks", [{}])[0].get("id") == "Tuner"],
		["travel_check.resolve", func():
			return TravelCheck.resolve(w, "actors", "actors.Ada") == "Ada" \
				and TravelCheck.resolve(w, "props", "props.tower") == "Tower" \
				and TravelCheck.resolve(w, "actors", "actors.ADA") == ""],
		["impact.follow", func():
			var a = Impact.trace(w, "props.Crate", 2)
			var b = Impact.trace(w, "props.tower", 2)
			var c = Impact.trace(w, "props.CRATE", 2)
			return a.get("key") == "props.Crate" and b.get("key") == "props.Tower" and c.has("error")],
		["asset_export.parse", func():
			var a = AssetExport.parse("Export props.Crate as GLB", w)
			var b = AssetExport.parse("Export props.CRATE as GLB", w)
			return a.get("ids") == ["Crate"] and b.has("error")],
		["focus_session._target", func():
			var a = session._target("props.Crate")
			var b = session._target("props.tower")
			var c = session._target("props.CRATE")
			return a.get("id") == "Crate" and b.get("id") == "Tower" and c.has("error")],
		["level_walk.resolve", func():
			var a = LevelWalk.resolve(w, LevelWalk.parse("Walk to props.Crate then props.tower within 10 seconds").stops)
			var b = LevelWalk.resolve(w, LevelWalk.parse("Walk to props.CRATE within 10 seconds").stops)
			return a.get("steps", []).size() == 2 and a.steps[0].name == "Upper Crate" and a.steps[1].name == "Lone Tower" and b.has("error")],
	]
	for entry in members:
		check(entry[1].call(), "typed-id-case-siblings · " + entry[0])

	var parts_dir = ProjectSettings.globalize_path(focus_path + ".parts")
	if DirAccess.dir_exists_absolute(parts_dir):
		for f in DirAccess.get_files_at(parts_dir): DirAccess.remove_absolute(parts_dir.path_join(f))
		DirAccess.remove_absolute(parts_dir)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(focus_path))
	print("Typed ID case siblings · %d checks, %d failures" % [checks, failures])
	quit(int(failures > 0))
