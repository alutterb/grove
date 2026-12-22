@tool
extends RefCounted
## Bounded breadth-first objective search. Every edge goes through the live game
## rules. It assumes free movement inside a zone and victory over enemies.
## No files are written and no running game instance is touched.

const Exchange = preload("res://runtime/exchange.gd")
const Diplomacy = preload("res://runtime/diplomacy.gd")
const Deadlines = preload("res://runtime/deadlines.gd")
const Residents = preload("res://runtime/residents.gd")
const Builds = preload("res://runtime/builds.gd")
const GameState = preload("res://runtime/state.gd")
const Graph = preload("res://addons/grove/graph.gd")
const ScriptParse = preload("res://runtime/script_parse.gd")
const MAX_STATES = 10000
const MAX_ACTIONS = 24000
const MAX_SEARCH_USEC = 400000
const ASSUMPTIONS = "Logic only. Assumes free movement within zones and victory in combat. World time stays at spawn. Timers advance only at explicit waits. Actor schedules, geometry and combat difficulty are untested."

var _state = GameState.new()
var _goals: Dictionary = {}
var _steps: Array = []
var _seen: Dictionary = {}
var _paths: Dictionary = {}
var _actions: Dictionary = {}
var _chains: Dictionary = {}
var _progress: Dictionary = {}
var _zone_actions: Dictionary = {}
var _talk_actions: Dictionary = {}
var _things: Dictionary = {} # "table.id" -> its action
var _gates = {"items": {}, "skills": {}, "rep": {}, "flags": {}}
var _costs = {"items": {}, "skills": {}, "rep": {}}
var _bound = ""
var _build_options: Array = []
var _xp_limits: Dictionary = {}

static func _invalid(reason: String) -> Dictionary:
	var lines: Array[String] = ["Route check could not start. " + reason]
	return {"visited": 0, "truncated": true, "lines": lines, "paths": {}, "actions": {}, "blocked": {}}

static func explore_file(path: String, limit: int = 1500) -> Dictionary:
	var file = FileAccess.open(path, FileAccess.READ)
	if file == null:
		return _invalid("Cannot open the world file.")
	var json = JSON.new()
	if json.parse(file.get_as_text()) != OK or not json.data is Dictionary:
		return _invalid("The world file must be a JSON object.")
	return explore(json.data, limit)

static func explore(w: Dictionary, limit: int = 1500) -> Dictionary:
	var problems = Graph.errors(w)
	if not problems.is_empty():
		return _invalid(problems[0])
	var run = new()
	return run._search(Graph.Playable.world(w), clampi(limit, 0, MAX_STATES))

## Verify a machine-readable witness against a fresh simulation. A solution
## cannot jump to a dialogue ID or use a stale, out-of-zone target. Repeating a
## real attack is more expensive than the final-blow shortcut used in BFS.
static func replay(w: Dictionary, actions: Array) -> Dictionary:
	var problems = Graph.errors(w)
	if not problems.is_empty():
		return {"error": problems[0]}
	return _replay_validated(Graph.Playable.world(w), actions)

# Internal callers may reuse one Graph.errors check for the entire immutable
# world, including every independently verified witness in a campaign audit.
static func _replay_validated(w: Dictionary, actions: Array) -> Dictionary:
	if actions.size() > MAX_STATES:
		return {"error": "Route exceeds the replay limit."}
	var state = GameState.new()
	state.reset(w)
	var failed = state.scripts.failed.duplicate()
	var budget = MAX_ACTIONS
	var needs_build = Builds.enabled(w)
	for i in actions.size():
		var at = "Action %d. " % (i + 1)
		var action = actions[i]
		if not action is Dictionary or action.size() != 2 or not action.get("kind") is String:
			return {"error": at + "Expected a route action."}
		var kind = action.kind
		var id = action.get("id")
		var error = ""
		if needs_build and i == 0 and kind != "build":
			return {"error": at + "Choose a starting build first."}
		if kind == "build":
			if i != 0 or not id is String: return {"error": at + "Invalid build selection."}
			error = state.select_build(id)
		elif kind == "choose":
			if not (id is int or id is float) or not is_finite(id) or id < 0 or id > 63 or id != floor(id):
				return {"error": at + "Invalid choice index."}
			error = state.choose(int(id))
		elif not id is String:
			return {"error": at + "Expected an ID."}
		elif kind == "begin" and id.is_empty() and state.data.talk != "":
			error = state.begin("")
		elif state.data.talk != "":
			return {"error": at + "Leave the conversation first."}
		elif kind == "deal" or kind == "wait":
			error = _optional(state,kind,id)
		elif kind == "talk_to":
			error = state.talk_to(id)
		elif kind == "prop":
			error = state.interact(id)
		elif kind == "defeat":
			if state.data.dead.has(id):
				return {"error": at + "Target is already defeated."}
			while not state.data.dead.has(id) and error == "":
				if budget <= 0:
					return {"error": at + "Combat replay limit reached."}
				error = state.attack(id)
				budget -= 1
		else:
			return {"error": at + "Unsupported action."}
		if not error: error = state.scripts.new_failure(failed)
		if not error.is_empty():
			return {"error": at + error}
	return {"error": "", "data": state.data}

# Reuse the route planner's action index and transition semantics. A campaign
# audit visits *all* successors, even after finding the first path to every
# ending, so that a reachable dead branch is not hidden by a good branch.
func prepare_audit(w:Dictionary) -> void:
	_index(w)
	_state.reset(w)
	# A positive delta can lower another standing through a signed link.
	# Keep gated standings exact in that case, even above their thresholds.
	if w.get("simulation",{}).get("factions",false):
		for faction in w.factions.values():
			for target in faction.get("links",{}):
				if _gates.rep.has(target): _costs.rep[target]=true

func audit_options(snapshot:Dictionary,initial:bool)->Array:
	if initial and _build_options: return _build_options
	return _options(snapshot) if snapshot.talk=="" else _talk_actions[snapshot.talk]

func audit_step(snapshot:Dictionary,action:Dictionary)->String:
	_state.data=snapshot.duplicate()
	_state.data.equipped=snapshot.equipped.duplicate()
	return _act(action)

func _search(w: Dictionary, limit: int) -> Dictionary:
	_index(w)
	if _goals.is_empty():
		var lines: Array[String] = ["No targets to check. Add a goal or quest stage."]
		return {"visited": 0, "truncated": false, "lines": lines, "paths": {}, "actions": {}, "blocked": {}}
	if limit == 0:
		_bound = "State limit"
		return _report()
	_state.reset(w)
	_visit(-1, "")
	var head = 0
	var actions = 0
	var deadline = Time.get_ticks_usec() + MAX_SEARCH_USEC
	while head < _steps.size() and _bound.is_empty() and _paths.size() < _goals.size():
		var current = _steps[head].snapshot
		var options = _options(current) if current.talk == "" else _talk_actions[current.talk]
		# One branch per authored preset. A witness never mixes two builds.
		if head == 0 and not _build_options.is_empty(): options = _build_options
		var visible_index = 0
		for action in options:
			actions += 1
			if actions > MAX_ACTIONS:
				_bound = "Action limit"
				break
			if actions % 32 == 0 and Time.get_ticks_usec() > deadline:
				_bound = "Time limit"
				break
			# Persistent snapshots share definition tables. apply_effects
			# copy-on-writes counters, so only maps mutated in place need copies.
			_state.data = current.duplicate()
			if action.kind == "choose":
				# Match hud.gd: unmet quest/flag gates hide a response, while
				# locked skill, inventory and standing gates retain their slot.
				if not _state.meets(action.plot):
					continue
				visible_index += 1
				if action.leave_only:
					continue
			_state.data.equipped = current.equipped.duplicate()
			if not _act(action).is_empty():
				continue
			if _seen.has(_signature(_state.data)):
				continue
			if _steps.size() >= limit:
				_bound = "State limit"
				break
			var label = action.label
			if action.kind == "choose":
				label = "Choose %d · “%s”" % [visible_index, label]
			_visit(head, label, {"kind": action.kind, "id": action.id})
			if _paths.size() == _goals.size():
				break
		# Parent links retain the route while released snapshots free memory.
		_steps[head].snapshot = null
		head += 1
	return _report()

# What can be done in this zone, with the people and things scripts put here.
# Whatever they took away or hid refuses its action.
func _options(d: Dictionary) -> Array:
	var options = _zone_actions[d.zone]
	for key in d.get("objects", {}):
		var made = d.objects[key]
		var id = key.get_slice(".", 1)
		var action = _things.get(key.get_slice(".", 0) + "." + made.get("copy", id))
		if made.get("zone") != d.zone or not action: continue
		action = action.merged({"id": id}, true)
		if action not in options: options = options + [action]
	return options

func _visit(parent: int, label: String, action: Dictionary = {}) -> void:
	var index = _steps.size()
	var state = _state.data
	_seen[_signature(state)] = true
	_steps.append({"snapshot": state, "parent": parent, "label": label, "action": action})
	for id in state.quests:
		_record(index, id + "." + state.quests[id])
	for id in state.get("goals", {}):
		var count = int(state.goals[id])
		_progress[id] = maxi(_progress.get(id, 0), count)
		if count == _chains[id].steps.size():
			_record(index, "goal." + id)

func _record(cursor: int, goal: String) -> void:
	if _paths.has(goal):
		return
	var route: Array[String] = []
	var actions = []
	while cursor > 0:
		route.append(_steps[cursor].label)
		actions.append(_steps[cursor].action.duplicate())
		cursor = _steps[cursor].parent
	route.reverse()
	actions.reverse()
	_paths[goal] = route
	_actions[goal] = actions

# Each deal includes approaching a station and leaving any conversation
# through its trade button. This also triggers witnesses and goal steps.
static func _optional(state,kind:String,id:String) -> String:
	if kind == "wait":
		if id != "deadline": return "Unknown wait."
		var remaining = INF
		for clock in state.data.get("timers",{}).values():
			if clock.phase == "active": remaining = minf(remaining,clock.remaining)
		if is_inf(remaining): return "No active deadlines."
		Deadlines.advance(state,remaining)
		return ""
	var parts = id.split("|")
	if parts.size()!=2: return "Invalid station."
	var ref = parts[0].split(".")
	if ref.size()!=2 or not Exchange.has_station(state.world,ref[0],ref[1]): return "Unknown station."
	var reason = state.talk_to(ref[1]) if ref[0]=="actors" else state.interact(ref[1])
	if reason: return reason
	if state.data.talk: state.begin("")
	return Exchange.transact(state,ref[0],ref[1],parts[1])

# A script error fails only this action. Other branches keep searching.
func _act(action: Dictionary) -> String:
	var stopped = _state.script_error
	var failed = _state.scripts.failed.duplicate()
	var reports = _state.scripts.reports.duplicate(true)
	var error = _action(action)
	if not error: error = _state.scripts.new_failure(failed)
	_state.script_error = stopped
	_state.scripts.failed = failed
	_state.scripts.reports = reports
	_state.scripts.take_errors()
	return error

func _action(action: Dictionary) -> String:
	var id = action.id
	match action.kind:
		"deal","wait":
			return _optional(_state,action.kind,id)
		"build":
			return _state.select_build(id)
		"begin":
			return _state.begin(id)
		"talk_to":
			return _state.talk_to(id)
		"choose":
			return _state.choose(id)
		"prop":
			if _state.world.props[id].kind == "pickup":
				if _state.data.taken.has(id):
					return "taken"
				_state.data.taken = _state.data.taken.duplicate()
			return _state.interact(id)
		"defeat":
			if _state.data.dead.has(id):
				return "defeated"
			# Skip the fight, but use the real final blow to award drops once.
			_state.data.enemy_hp = _state.data.enemy_hp.duplicate()
			_state.data.dead = _state.data.dead.duplicate()
			_state.data.enemy_hp[id] = 1
			return _state.attack(id)
	return "unknown action"

func _requirements(req: Dictionary) -> void:
	for field in _gates:
		for id in req.get(field, {}):
			var needed = int(req[field][id])
			_gates[field][id] = maxi(_gates[field].get(id, needed), needed)

func _track_costs(effects: Dictionary) -> void:
	for field in _costs:
		for key in effects.get(field, {}):
			if effects[field][key] < 0:
				_costs[field][key] = true

func _index(w: Dictionary) -> void:
	_chains = w.get("goals", {})
	var targets = {"interact": {}, "collect": {}, "talk": {}, "defeat": {}, "enter": {}}
	for actor in w.actors.values():
		for rule in actor.get("mind",{}).get("witnesses",{}).values():
			targets[rule.on][rule.target] = true
	for script in w.get("scripts",{}).values():
		if not script.has("source"): continue
		for handler in ScriptParse.parse(script.source).get("events",[]):
			if ScriptParse.TARGETS.has(handler.event):
				targets["interact" if handler.event == "use" else handler.event][handler.target] = true
	for pact in w.get("diplomacy",{}).get("pacts",{}).values():
		for faction in [pact.a,pact.b]:
			_gates.rep[faction] = 0
			_costs.rep[faction] = true
		if pact.has("truce"): _gates.flags[pact.truce] = true
	var timed = false
	for id in _chains:
		var goal = _chains[id]
		if goal.has("timer"):
			timed = true
			for action in Deadlines.CONTROLS:
				if goal.timer.has(action): targets.interact[goal.timer[action]] = true
		_goals["goal." + id] = "Goal"
		_requirements(goal.get("requires", {}))
		_track_costs(goal.get("effects", {}))
		for step in goal.steps:
			targets[step.on][step.target] = true
	for id in w.quests:
		var quest = w.quests[id]
		for stage in quest.stages:
			_goals[id + "." + stage] = "Ending" if stage in quest.end else "Stage"
	for zone in w.zones:
		_zone_actions[zone] = []
		if timed: _zone_actions[zone].append({"kind":"wait","id":"deadline","label":"Wait for the next deadline"})
	if w.has("exchange"):
		for edge in Exchange.edges(w):
			if edge.table=="items": _costs.items[edge.id] = true
		for rule in Exchange.rules(w): _requirements(rule.requires)
		var session = GameState.new()
		session.reset(w)
		for key in w.exchange.get("stations",{}):
			var ref = key.split(".")
			var station = w[ref[0]][ref[1]]
			if not _zone_actions.has(station.zone): continue
			for row in Exchange.rows(session,ref[0],ref[1]):
				var parts = row.action.split(":")
				var label = "%s %s at %s" % [parts[0].capitalize(),w.items[parts[1]].name,station.name]
				_zone_actions[station.zone].append({"kind":"deal","id":key+"|"+row.action,"label":label})
	for id in w.dialogue:
		var choices = w.dialogue[id].choices
		var menu = []
		for i in choices.size():
			var choice = choices[i]
			_requirements(choice.get("requires", {}))
			var effects = choice.get("effects", {})
			_track_costs(effects)
			# Even a response equivalent to Esc contributes to the numbering.
			var req = choice.get("requires", {})
			menu.append({"kind": "choose", "id": i, "label": choice.label,
				"plot": {"quests":req.get("quests", {}), "flags":req.get("flags", {})},
				"leave_only":effects.is_empty() and choice.get("next", "") == ""})
		menu.append({"kind": "begin", "id": "", "label": "Leave dialogue (Esc)"})
		_talk_actions[id] = menu
	for prop in w.props.values():
		if prop.has("requires"):
			_requirements(prop.requires)
	# Include XP in state identity up to the last skill perk that can open
	# a gate. Missing a partial level here can lose a route after two rewards.
	for id in Builds.ids(w):
		var profile=w.builds.profiles[id]
		_build_options.append({"kind":"build","id":id,"label":"Choose build %s [%s]"%[profile.name,id]})
		_xp_limits[id]=0
		for perk in profile.get("perks",[]):
			if _gates.skills.has(perk.stat):
				_xp_limits[id]=maxi(_xp_limits[id],int((perk.level-1)*w.builds.step))
	# A cost is itself a gate even if the author omitted a matching condition.
	for field in ["items", "skills"]:
		for id in _costs[field]:
			_gates[field][id] = _gates[field].get(id, 0)
	for id in w.actors:
		var actor = w.actors[id]
		if actor.has("dialogue") or targets.talk.has(id):
			_things["actors." + id] = {"kind": "talk_to", "id": id,
				"label": "Talk to %s [%s]" % [actor.name, id]}
			_zone_actions.get_or_add(actor.zone,[]).append(_things["actors." + id])
	for id in w.props:
		var prop = w.props[id]
		var interactive = prop.has("dialogue") or targets.interact.has(id) or targets.collect.has(id)
		var label = "Use %s [%s]" % [prop.name, id]
		if prop.kind == "portal":
			label = "Take %s [%s] to %s" % [prop.name, id, w.zones[prop.to].name]
		elif prop.kind == "pickup":
			if not _gates.items.has(prop.item) and not interactive:
				continue
			label = "Collect %s ×%d from %s [%s]" % [w.items[prop.item].name, prop.get("count", 1), prop.name, id]
		elif not interactive:
			continue
		_things["props." + id] = {"kind": "prop", "id": id, "label": label}
		_zone_actions.get_or_add(prop.zone,[]).append(_things["props." + id])
	if not w.get("modules", {}).get("combat", true):
		return
	for id in w.enemies:
		var enemy = w.enemies[id]
		var loot = PackedStringArray()
		for item in enemy.get("drops", {}):
			if _gates.items.has(item):
				loot.append("%s ×%d" % [w.items[item].name, enemy.drops[item]])
		if not loot.is_empty() or targets.defeat.has(id):
			var label = "Defeat %s [%s]" % [enemy.name, id]
			if not loot.is_empty():
				label += " for " + ", ".join(loot)
			_things["enemies." + id] = {"kind": "defeat", "id": id, "label": label}
			_zone_actions.get_or_add(enemy.zone,[]).append(_things["enemies." + id])

func _signature(d: Dictionary) -> String:
	# Only fields that can affect future gates matter. Repeated rewards for
	# XP, unobserved items or flags collapse into the same state. A monotone
	# counter can saturate at its highest threshold. Spendable counters stay
	# exact so spending a key twice or stockpiling three keys remains distinct.
	var key = [d.zone, d.talk, d.quests, d.taken, d.dead]
	if d.has("goals"):
		key.append(d.goals)
	for feature in ["timers","markets","scripts","objects"]:
		if d.has(feature): key.append(d[feature])
	for id in d.get("memories",{}):
		# No movement or time passage in the logic search. Recency cannot
		# affect the next rule here, but one-shot discoveries can.
		key.append([id,d.memories[id].seen,d.memories[id].trust])
	if not _build_options.is_empty():
		key.append(d.build.id)
		key.append(mini(d.xp,_xp_limits.get(d.build.id,0)))
	for field in _gates:
		var values = d.inventory if field == "items" else d[field]
		for id in _gates[field]:
			var value = int(values.get(id, 0))
			if field == "flags" or _costs[field].has(id):
				key.append(value)
			else:
				key.append(mini(value, _gates[field][id]))
	return JSON.stringify(key, "", true)

func _report() -> Dictionary:
	var targets = "quest stages" if _chains.is_empty() else "targets"
	var blocked = {}
	var lines: Array[String] = [
		"%d / %d %s reached · %d states checked" % [_paths.size(), _goals.size(), targets, _steps.size()],
		ASSUMPTIONS
	]
	if not _build_options.is_empty():
		lines[1] += " Search uses authored starting builds. Custom allocations can change the available paths."
	if _bound != "":
		lines.append(_bound + " reached. Search incomplete. Missing routes may still exist.")
	for goal in _goals:
		var prefix = _goals[goal] + " " + goal + " · "
		if _paths.has(goal):
			lines.append(prefix + "Reached in %d steps" % _paths[goal].size())
		elif _goals[goal] == "Goal":
			var id = goal.trim_prefix("goal.")
			var done = _progress.get(id, 0)
			if done>=_chains[id].steps.size():
				lines.append(prefix+"No remaining steps")
				continue
			var step = _chains[id].steps[done]
			blocked[goal] = {"completed": done, "step": step.duplicate()}
			lines.append(prefix + "No route found to step %d · %s %s · %s" % [done + 1, step.on, step.target, step.label])
		else:
			lines.append(prefix + "No route found")
	return {"visited": _steps.size(), "truncated": not _bound.is_empty(), "lines": lines,
		"paths": _paths, "actions": _actions, "blocked": blocked}
