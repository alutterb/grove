@tool
extends RefCounted
## Ordered, one-shot event chains. A single action can emit multiple events
## (the player can use a lift and enter its destination in one interaction).
## Match every eligible goal against the SAME pre-reward snapshot and advance
## each by at most one step. No goal depends on dictionary iteration order.
const Deadlines = preload("res://runtime/deadlines.gd")
const TARGETS = {"enter":"zones", "interact":"props", "collect":"props", "talk":"actors", "defeat":"enemies"}

static func targets(world: Dictionary, on: String, target: String) -> bool:
	if on == "interact" and Deadlines.controls(world, target):
		return true
	for goal in world.get("goals", {}).values():
		for step in goal.steps:
			if step.on == on and step.target == target:
				return true
	return false

static func fire(state, on: String, target: String) -> String:
	return fire_many(state, [[on, target]])

static func fire_many(state, events: Array) -> String:
	var definitions = state.world.get("goals", {})
	if definitions.is_empty():
		return ""
	var progress = state.data.goals.duplicate()
	var clocks = state.data.get("timers", {}).duplicate()
	var combined = {}
	var changed = false
	for id in definitions:
		var goal = definitions[id]
		var index = int(progress.get(id, 0))
		if index >= goal.steps.size():
			continue
		if goal.has("timer"):
			var t = clocks[id]
			var action = Deadlines.action_for(goal.timer, t.phase, events)
			if action != "":
				if action == "start" and not state.meets(goal.get("requires", {})):
					continue
				clocks[id] = Deadlines.transition(goal.timer, t, action)
				changed = true
				if action in ["fail", "restart"]:
					progress.erase(id)
					var key = "failure" if action == "fail" else "retry"
					var conflict = Deadlines.merge_effects(combined, goal.timer.get(key, {}))
					if conflict != "":
						return conflict
				continue
			if t.phase != "active" and not (t.phase == "waiting" and not goal.timer.has("start")):
				continue
		var step = goal.steps[index]
		if [step.on, step.target] not in events or not state.meets(goal.get("requires", {})):
			continue
		changed = true
		progress[id] = index + 1
		var finished = index + 1 == goal.steps.size()
		if goal.has("timer"):
			clocks[id] = Deadlines.transition(goal.timer, clocks[id], "complete" if finished else "advance")
		if finished:
			var conflict = Deadlines.merge_effects(combined, goal.get("effects", {}))
			if conflict != "":
				return conflict
	if not changed:
		return ""
	# apply_effects replaces changed tables and can unequip items in place.
	# Isolate its mutable equipment map and keep the previous snapshot intact.
	var before = state.data
	state.data = before.duplicate()
	state.data.goals = progress
	if not clocks.is_empty():
		state.data.timers = clocks
	if not combined.is_empty():
		state.data.equipped = before.equipped.duplicate()
		var error = state.apply_effects(combined)
		if not error.is_empty():
			state.data = before
			return "Cannot finish objective. " + error
	return ""
