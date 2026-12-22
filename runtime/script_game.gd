@tool
extends RefCounted
## The one object a compiled script is given, as g. Its functions are all a
## script can call: the game functions, the functions that act on objects
## (script_objects.gd) and the helpers (script_helpers.gd). The last ones here
## take over when a value is not a plain number or something failed. Each one
## checks its arguments and reports a bad one through the running script. The
## code a script becomes (script_build.gd) can name these functions and
## nothing else, and line is always the line of the script that called.

const Settings = preload("res://runtime/settings.gd")
const Helpers = preload("res://runtime/script_helpers.gd")
const Things = preload("res://runtime/script_objects.gd")

# The runner (script_run.gd), only while an event runs.
var _r

func hp(_line): return float(_r._state.data.hp)
func xp(_line): return float(_r._state.data.xp)
func zone(_line): return _r._state.data.zone
func dt(_line): return _r._dt

func flag(id, line):
	if _flag(id, line): return _r._state.data.flags.get(id, false)

func item_count(id, _line):
	return float(_r._state.data.inventory.get(id, 0)) if _r._state.world.items.has(id) else 0.0

func defeated(id, _line):
	return _r._state.world.enemies.has(id) and _r._state.data.dead.has(id)

func set_hp(n, line):
	if Things.whole(_r, n, -_r.LIMIT, _r.LIMIT, line, false): _r._state.data.hp = clampi(roundi(n), 0, 100)

func set_flag(id, on, line):
	if not on is bool: _r._fail(line, "set_flag needs true or false.")
	elif _flag(id, line): _effects({"flags":{id:on}}, line)

func give(id, n, line): return _carry(id, n, 1, line)
func take(id, n, line): return _carry(id, n, -1, line)

func add_xp(n, line):
	if Things.whole(_r, n, -1000000, 1000000, line): _effects({"xp":int(n)}, line)

func move_to(to, x, z, line):
	var state = _r._state
	var data = state.data
	var edge = Settings.extent(state.world)
	if not state.world.zones.has(to) or not Things.whole(_r, x, -edge, edge, line, false) or not Things.whole(_r, z, -edge, edge, line, false): return
	Things.settle(_r)
	var entered = to != data.zone
	data.zone = to
	data.pos = [float(x), float(z)]
	data.yaw = 0.0
	if data.has("components"): data.component_phase = 0.0
	state._arrive(data, null)
	_r.moved = true
	if entered:
		var issue = state.progress([["enter", to]], to, data.pos)
		if issue: _r._fail(line, issue)
		_r._queue.append(["enter", to])

func say(text, line):
	if _text(text, line): _r._messages.append(text)

func status(text, line):
	if _text(text, line): _r._state.data.script_status = text

func where(id, line): return Things.where(_r, id, line)
func health(id, line): return Things.health(_r, id, line)
func move(id, to, x, z, line): Things.move(_r, id, to, x, z, line)
func turn(id, degrees, line): Things.turn(_r, id, degrees, line)
func show(id, line): Things.hide(_r, id, false, line)
func hide(id, line): Things.hide(_r, id, true, line)
func set_color(id, color, line): Things.set_color(_r, id, color, line)
func damage(id, n, line): Things.heal(_r, id, n, -1, line)
func heal(id, n, line): Things.heal(_r, id, n, 1, line)
func spawn(id, to, x, z, line): return _sound(Things.spawn(_r, id, to, x, z, line))

func helper(name, args, line): return _sound(Helpers.run(_r, name, args, line))
func binary(op, a, b, line): return _sound(Helpers.binary(_r, op, a, b, line))
func truth(value, line): return _sound(_r._truth(value, line))
func entry(list, key, line): return _r._entry(list, key, line)
func put(list, key, value, root, line): _r._put(list, key, value, root, line)
func items(over, line): return _r._items(over, line)
func sized(value, line):
	_r._check_size(value, line)
	return _sound(value)

func large(line): _r._fail(line, "That number is too large.")
func over(line): _r._fail(line, "ran more than %d steps in one event. Grove stopped this script." % _r.STEPS)
func deep(line): _r._fail(line, "Functions call each other more than %d deep." % _r.MAX_CALLS)
func unset(name, line): _r._fail(line, "%s has no value yet." % name)
func nothing(name, line): _r._fail(line, "%s returns no value." % name)
func key(line): _r._fail(line, "Dictionary keys must be text.")

# Nothing after a failure, whatever a helper made of the wrong value.
func _sound(value): return null if _r._error else value

func _effects(fx, line):
	var issue = _r._state.apply_effects(fx)
	if issue: _r._fail(line, issue)

func _carry(id, n, sign, line):
	if not _r._state.world.items.has(id): return false
	if Things.whole(_r, n, 1, 1000000, line): return _r._state.apply_effects({"items":{id:int(n) * sign}}) == ""

func _flag(id, line) -> bool:
	if id is String and not id.is_empty() and id.validate_node_name() == id: return true
	_r._fail(line, "Name flags without . : @ / \" or %, such as \"gate_open\".")
	return false

func _text(value, line) -> bool:
	if value is String: return true
	_r._fail(line, "This needs text. Use str(n) for a number.")
	return false
