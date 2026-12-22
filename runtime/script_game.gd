@tool
extends RefCounted
## The functions that let a Grove script read and change the player's game.
## Each one checks its arguments, goes through the same state checks as
## dialogue effects and reports a bad argument through the running script r
## (script_run.gd).

const Settings = preload("res://runtime/settings.gd")

static func run(r, name:String, args:Array, line:int):
	var data = r._state.data
	var world = r._state.world
	match name:
		"hp": return float(data.hp)
		"xp": return float(data.xp)
		"zone": return data.zone
		"dt": return r._dt
		"flag":
			if _flag(r, args[0], line): return data.flags.get(args[0], false)
		"item_count":
			return float(data.inventory.get(args[0],0)) if world.items.has(args[0]) else 0.0
		"defeated":
			return world.enemies.has(args[0]) and data.dead.has(args[0])
		"set_hp":
			if whole(r, args[0], -r.LIMIT, r.LIMIT, line, false): data.hp = clampi(roundi(args[0]), 0, 100)
		"set_flag":
			if not args[1] is bool:
				r._fail(line, "set_flag needs true or false.")
			elif _flag(r, args[0], line):
				var issue = r._state.apply_effects({"flags":{args[0]:args[1]}})
				if issue: r._fail(line, issue)
		"give", "take":
			if not world.items.has(args[0]): return false
			if whole(r, args[1], 1, 1000000, line):
				var count = int(args[1]) if name == "give" else -int(args[1])
				return r._state.apply_effects({"items":{args[0]:count}}) == ""
		"add_xp":
			if whole(r, args[0], -1000000, 1000000, line):
				var issue = r._state.apply_effects({"xp":int(args[0])})
				if issue: r._fail(line, issue)
		"move_to":
			var extent = Settings.extent(world)
			if world.zones.has(args[0]) and whole(r, args[1], -extent, extent, line, false) and whole(r, args[2], -extent, extent, line, false):
				var entered = args[0] != data.zone
				data.zone = args[0]
				data.pos = [float(args[1]), float(args[2])]
				data.yaw = 0.0
				if data.has("components"): data.component_phase = 0.0
				r._state._arrive(data, null)
				r.moved = true
				if entered:
					var issue = r._state.progress([["enter", args[0]]], args[0], data.pos)
					if issue: r._fail(line, issue)
					r._queue.append(["enter", args[0]])
		"say":
			if text(r, args[0], line): r._messages.append(args[0])
		"status":
			if text(r, args[0], line): data.script_status = args[0]
	return null

static func _flag(r, id, line:int) -> bool:
	if id is String and not id.is_empty() and id.validate_node_name() == id: return true
	r._fail(line, "Name flags without . : @ / \" or %, such as \"gate_open\".")
	return false

static func whole(r, value, low:float, high:float, line:int, whole_number:=true) -> bool:
	if (value is float or value is int) and value >= low and value <= high and (not whole_number or value == floorf(value)): return true
	r._fail(line, "Use a %s from %s to %s, not %s." % ["whole number" if whole_number else "number", r._text_of(low), r._text_of(high), r._shown(value)])
	return false

static func text(r, value, line:int) -> bool:
	if value is String: return true
	r._fail(line, "This needs text. Use str(n) for a number.")
	return false
