extends SceneTree
const Explorer = preload("res://addons/grove/explorer.gd")
const GameState = preload("res://runtime/state.gd")
const SAMPLE = "res://examples/last_relay.json"

var checks = 0
var failures = 0

func check(ok: bool, reason: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(reason)

# Replay the actual human-readable route on a fresh runtime instance, with the
# normal damage model for each hit instead of the searcher's combat shortcut.
func replay(w: Dictionary, goal: String, route: Array) -> void:
	var state = GameState.new()
	state.reset(w)
	for step in route:
		var id = step.get_slice("[", 1).get_slice("]", 0)
		var error = ""
		if step.begins_with("Choose "):
			var number = int(step.get_slice(" ", 1))
			var visible = []
			var choices = w.dialogue[state.data.talk].choices
			for i in choices.size():
				var req = choices[i].get("requires", {})
				if state.meets({"quests":req.get("quests", {}), "flags":req.get("flags", {})}):
					visible.append(i)
			var index = visible[number - 1] if number > 0 and number <= visible.size() else -1
			check(index >= 0 and step.contains(choices[index].label), "Choice text matches visible number " + step)
			error = state.choose(index)
		elif step.begins_with("Leave "):
			check(state.data.talk != "", "Leave an active conversation")
			error = state.begin("")
		else:
			check(state.data.talk == "", "Interactions require a closed menu")
			if step.begins_with("Talk "):
				check(w.actors[id].zone == state.data.zone, "Actor belongs to current zone")
				error = state.begin(w.actors[id].dialogue)
			elif step.begins_with("Defeat "):
				while not state.data.dead.has(id) and error == "":
					error = state.attack(id)
			else:
				error = state.interact(id)
		check(error == "", goal + " • " + step + " • " + error)
	check(state.data.quests.get(goal.get_slice(".", 0)) == goal.get_slice(".", 1), "Witness reaches " + goal)

func _initialize() -> void:
	var start = Time.get_ticks_usec()
	var sample = Explorer.explore_file(SAMPLE)
	print("Last Relay quest search • %.1f ms" % ((Time.get_ticks_usec() - start) / 1000.0))
	print("\n".join(sample.lines))
	var world = JSON.parse_string(FileAccess.get_file_as_string(SAMPLE))
	var snapshot = world.duplicate(true)
	var goals = ["water.find","water.choose","water.ridge","water.canal","water.shared","ledger.inspect","ledger.learned"]
	check(not sample.truncated and sample.paths.size() == 7 and sample.paths.has_all(goals), "All seven sample stages reached")
	for goal in sample.paths:
		replay(world, goal, sample.paths[goal])
	check(sample.paths.get("water.shared", []).size() == 17, "Switching both lines takes seventeen logical actions")
	check("Choose 2 · “I have the fuse. We need to talk.”" in sample.paths.get("water.shared", []), "Hidden responses do not count toward visible numbers")
	check(sample.paths.get("water.ridge", []).size() == 9, "Search finds a short direct route")
	var tiny = Explorer.explore(world, 2)
	check(tiny.truncated and tiny.visited == 2 and tiny.paths.is_empty(), "Small state limit is respected")
	var none = Explorer.explore(world, 0)
	check(none.truncated and none.visited == 0, "Zero limit visits nothing")
	check(world == snapshot, "Exploration does not mutate the editor's world")
	var broken = world.duplicate(true)
	broken.actors.erase("ivo")
	broken.dialogue.runner.erase("speaker")
	broken.dialogue.secret.erase("speaker")
	broken.dialogue.hope.erase("speaker")
	var missing = Explorer.explore(broken)
	check(not missing.truncated and not missing.paths.has("water.shared") and missing.paths.size() == 6, "No shared ending without the speech grant")
	check("water.shared · No route found" in "\n".join(missing.lines), "Missing stage named in report")
	var w = {
		"version":1, "title":"Key test", "theme":{}, "start":"dock", "spawn":[0,0],
		"zones":{"dock":{"name":"Dock"},"fort":{"name":"Fort"}},
		"actors":{}, "items":{"key":{"name":"Key","kind":"key"},"rice":{"name":"Rice","kind":"misc"}},
		"props":{
			"gate":{"name":"Gate","kind":"portal","zone":"dock","pos":[0,0],"to":"fort","requires":{"items":{"key":1}}},
			"desk":{"name":"Desk","kind":"console","zone":"fort","pos":[2,0],"dialogue":"open"}
		},
		"enemies":{"slug":{"name":"Slug","zone":"dock","pos":[1,1],"hp":57,"drops":{"key":1}}},
		"factions":{"guild":{"name":"Guild"}},
		"quests":{"access":{"name":"Get inside","stages":{"won":"Inside","missing":"Closed"},"end":["won","missing"]}},
		"dialogue":{"open":{"text":"Desk","choices":[
			{"label":"Wait","effects":{"xp":1,"items":{"rice":2},"flags":{"irrelevant":true}},"next":"open"},
			{"label":"Study","effects":{"skills":{"repair":1},"rep":{"guild":1}},"next":"open"},
			{"label":"Open","requires":{"skills":{"repair":3},"rep":{"guild":2}},"effects":{"items":{"key":-1},"quests":{"access":"won"}}},
			{"label":"Force","effects":{"items":{"key":-2},"quests":{"access":"missing"}}}
		]}}
	}
	for i in 100:
		w.props["box_%d" % i] = {"name":"Box", "zone":"dock", "pos":[0,1],"kind":"pickup","item":"rice"}
	var result = Explorer.explore(w)
	check(result.paths.has("access.won") and not result.paths.has("access.missing"), "Enemy loot counts once, including implicit costs")
	check(result.visited < 30 and not result.truncated, "Useless loops and irrelevant pickups collapse")
	if result.paths.has("access.won"):
		replay(w, "access.won", result.paths["access.won"])
		check(result.paths["access.won"].size() == 6, "Defeat, travel, open, train twice, spend")
	w.props.spare = {"name":"Case","kind":"pickup","zone":"dock","pos":[1,1],"item":"key"}
	var stocked = Explorer.explore(w)
	check(stocked.paths.has("access.missing"), "Spare key stockpiled across a one-way portal")
	if stocked.paths.has("access.missing"):
		replay(w, "access.missing", stocked.paths["access.missing"])
	w.props.gate.to = "nowhere"
	var invalid = Explorer.explore(w)
	check(invalid.visited == 0 and invalid.truncated and "nowhere" in invalid.lines[0], "Invalid graphs fail before search")
	check(Explorer.explore_file("user://missing_%d.json" % OS.get_process_id()).visited == 0, "Missing files handled")
	print("EXPLORER TESTS • %d checks, %d failures" % [checks, failures])
	quit(0 if failures == 0 else 1)
