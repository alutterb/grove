@tool
extends RefCounted
## Optional per-goal clocks use play time, independent of the day/night cycle.
## Keep the ordinary sparse goals table for completed and partial step counts.
const CONTROLS = ["start", "pause", "resume", "restart", "fail"]
const PHASES = ["waiting", "active", "paused", "failed", "complete"]

static func validate(definition: Variant) -> String:
	if not definition is Dictionary:
		return "Expected a deadline definition."
	var n = definition.get("seconds")
	if typeof(n) not in [TYPE_INT, TYPE_FLOAT] or not is_finite(n) or n < 0.01 or n > 86400:
		return "Deadline seconds must be between 0.01 and 86400."
	var seen = {}
	for field in definition:
		var value = definition[field]
		if field in CONTROLS:
			if not value is String or value.is_empty():
				return "Choose an object for the %s control." % field
			if seen.has(value):
				return "Choose different objects for %s and %s." % [seen[value], field]
			seen[value] = field
		elif field in ["failure", "retry"]:
			if not value is Dictionary:
				return "Expected an effect map for %s." % field
			for group in value:
				if group not in ["flags", "quests"] or not value[group] is Dictionary:
					return "Failure and restart can only set flags and quest stages."
		elif field != "seconds":
			return "Unknown deadline field %s." % str(field)
	return ""

static func _clock(phase: String, remaining: float) -> Dictionary:
	return {"phase":phase, "remaining":remaining}

static func initial(w: Dictionary) -> Dictionary:
	var clocks = {}
	for id in w.get("goals", {}):
		var goal = w.goals[id]
		if goal.has("timer"):
			var wait = goal.timer.has("start") or goal.steps.size() > 1
			clocks[id] = _clock("waiting" if wait else "active", goal.timer.seconds)
	return clocks

static func valid(w: Dictionary, saved: Variant, progress: Variant = null) -> bool:
	var expected = initial(w)
	if not saved is Dictionary or saved.size() != expected.size():
		return false
	if progress != null and not progress is Dictionary:
		return false
	for id in expected:
		var t = saved.get(id)
		if not t is Dictionary or t.size() != 2 or t.get("phase") not in PHASES:
			return false
		var left = t.get("remaining")
		if typeof(left) not in [TYPE_INT, TYPE_FLOAT] or not is_finite(left) or left < 0 or left > expected[id].remaining:
			return false
		if (t.phase == "failed") != (left == 0):
			return false
		if t.phase == "waiting" and t != expected[id]:
			return false
		var goal = w.goals[id]
		if t.phase == "paused" and not goal.timer.has("pause"):
			return false
		if progress != null:
			var n = progress.get(id, 0)
			if typeof(n) not in [TYPE_INT, TYPE_FLOAT] or not is_finite(n) or n != int(n) or n < 0 or n > goal.steps.size():
				return false
			if (t.phase == "complete") != (n == goal.steps.size()):
				return false
			if n and t.phase in ["waiting", "failed"]:
				return false
			if n == 0 and t.phase in ["active", "paused"] and expected[id].phase == "waiting" and not goal.timer.has("start") and not goal.timer.has("restart"):
				return false
	return true

static func label(state, id: String) -> String:
	var t = state.data.get("timers", {}).get(id)
	if not t:
		return ""
	match t.phase:
		"complete": return "Complete"
		"failed": return "Failed"
		"waiting": return "Waiting"
		_: return "%s%ds" % ["Paused · " if t.phase == "paused" else "", ceili(t.remaining)]

static func controls(w: Dictionary, prop_id: String) -> bool:
	for goal in w.get("goals", {}).values():
		if goal.has("timer"):
			for action in CONTROLS:
				if goal.timer.get(action) == prop_id:
					return true
	return false

## A control consumes this goal's event batch. A single press cannot start
## and finish, or pause and advance, even if a portal also emits an entry.
static func action_for(timer: Dictionary, phase: String, events: Array) -> String:
	for action in CONTROLS:
		if timer.has(action) and ["interact", timer[action]] in events:
			match action:
				"start":
					if phase == "waiting": return action
				"pause":
					if phase == "active": return action
				"resume":
					if phase == "paused": return action
				"fail":
					if phase in ["active", "paused"]: return action
				"restart":
					if phase == "failed": return action
	return ""

static func transition(timer: Dictionary, clock: Dictionary, action: String) -> Dictionary:
	match action:
		"fail": return _clock("failed", 0)
		"restart", "start": return _clock("active", timer.seconds)
		"pause": return _clock("paused", clock.remaining)
		"complete": return _clock("complete", clock.remaining)
		_: return _clock("active", clock.remaining)

## Reuse the same conflict checks for timed outcomes and ordinary rewards.
static func merge_effects(combined: Dictionary, effects: Dictionary) -> String:
	for field in effects:
		var values = effects[field]
		if field in ["xp", "heal"]:
			combined[field] = combined.get(field, 0) + int(values)
			continue
		if not combined.has(field):
			combined[field] = {}
		var group = combined[field]
		for key in values:
			if field in ["quests", "flags"]:
				if group.has(key) and group[key] != values[key]:
					return "Conflicting goal effects for %s.%s." % [field, key]
				group[key] = values[key]
			else:
				group[key] = group.get(key, 0) + int(values[key])
	return ""

## Group exact ties for atomic effects. Process different deadlines in time
## order even if a long frame crosses several of them at once.
static func advance(state, seconds: float) -> String:
	if not state.data.has("timers") or seconds <= 0 or not is_finite(seconds):
		return ""
	var expired = {}
	var clocks = state.data.timers
	var updated = {}
	for id in clocks:
		var t = clocks[id]
		if t.phase != "active":
			continue
		if updated.is_empty():
			updated = clocks.duplicate()
		if t.remaining - seconds > 0.000000001:
			updated[id] = _clock("active", t.remaining - seconds)
		else:
			updated[id] = _clock("failed", 0)
			var due = float(t.remaining)
			if not expired.has(due):
				expired[due] = []
			expired[due].append(id)
	if updated.is_empty():
		return ""
	state.data = state.data.duplicate()
	state.data.timers = updated
	if expired.is_empty():
		return ""
	var times = expired.keys()
	times.sort()
	var messages = []
	state.data.goals = state.data.goals.duplicate()
	state.data.equipped = state.data.equipped.duplicate()
	for time in times:
		var combined = {}
		var error = ""
		for id in expired[time]:
			var goal = state.world.goals[id]
			state.data.goals.erase(id)
			messages.append("%s failed." % goal.name)
			if error.is_empty():
				error = merge_effects(combined, goal.timer.get("failure", {}))
		if error.is_empty() and not combined.is_empty():
			error = state.apply_effects(combined)
		if not error.is_empty():
			messages.append("Failure effects skipped. " + error)
	return " ".join(messages)
