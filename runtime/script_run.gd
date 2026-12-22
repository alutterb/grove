@tool
extends RefCounted
## Runs Grove scripts that script_parse.gd has checked. A script's values are
## numbers, booleans, text, lists and dictionaries that this file and
## script_helpers.gd build. The only way from a script to the game is _game
## below, which changes the game state through the checks dialogue effects
## already use. Nothing here looks up a method, class, file or node by a name
## taken from a script.

const Parse = preload("res://runtime/script_parse.gd")
const Settings = preload("res://runtime/settings.gd")
const Helpers = preload("res://runtime/script_helpers.gd")
const STEPS = 20000
const MAX_CALLS = 16
const MAX_VALUES = 256
const MAX_NESTING = 8
const LIMIT = Parse.LIMIT
# Runtime event names as scripts write them.
const NAMES = {"interact":"use","talk":"talk","defeat":"defeat","enter":"enter","start":"start","tick":"tick","fall":"fall","key":"key"}

var programs = {}
# Free keys and props some script listens for, and every event name any
# script uses.
var keys = {}
var used = {}
var listened = {}
# move_to ran: the game rebuilds the zone around the new position.
var moved = false
var failed = {}
var reports = {}
var _errors = []
var _messages = []
var _queue = []
var _state
var _id = ""
var _steps = 0
var _calls = 0
var _dt = 0.0
var _error = ""
var _returned = null

func setup(w:Dictionary) -> String:
	programs = {}
	keys = {}
	used = {}
	listened = {}
	failed = {}
	reports = {}
	_errors = []
	_messages = []
	moved = false
	var ids = w.get("scripts", {}).keys()
	ids.sort()
	for id in ids:
		if not w.scripts[id].has("source"): continue
		var program = Parse.parse(w.scripts[id].source)
		if program.has("error"): return "scripts.%s %s" % [id, program.error]
		programs[id] = program
		for handler in program.events:
			listened[handler.event] = true
			if handler.event == "key": keys[handler.target] = true
			if handler.event == "use": used[handler.target] = true
	return ""

# A new game: each script's variables take their starting values in order,
# then every on start handler runs. One failing script stops only itself.
func begin(state) -> String:
	_open(state)
	state.data.scripts = {}
	var first = ""
	for id in programs:
		_id = id
		_steps = 0
		var values = {}
		state.data.scripts[id] = values
		for entry in programs[id].vars:
			var value = _eval(entry.value, {})
			if _error:
				failed[id] = _error
				if not first: first = _error
				_error = ""
				break
			values[entry.name] = _stored(value)
		if failed.has(id):
			for entry in programs[id].vars:
				if not values.has(entry.name): values[entry.name] = 0.0
	var started = fire(state, [["start"]])
	return first if first else started

# Run the handlers for these events, such as [["interact", "lever"]] or
# [["tick"]]. Each script commits or rolls back on its own so one error
# never stops other scripts or the game.
func fire(state, events:Array, dt:=0.0) -> String:
	_queue = events.filter(func(event): return listened.has(NAMES.get(event[0], "")))
	if _queue.is_empty(): return ""
	_open(state)
	_dt = dt
	var budget = {}
	var first = ""
	while _queue:
		var event = _queue.pop_front()
		var err = _run(NAMES[event[0]], event[1] if event.size() > 1 else null, event[2] if event.size() > 2 else "", budget)
		if err and not first: first = err
	return first

# Run every live script that listens for one event. A script's own enter
# and fall follow-ups run inside its transaction before other scripts see them.
func _run(event:String, target, skip:String, budget:Dictionary) -> String:
	var first = ""
	for id in programs:
		if id == skip or failed.has(id): continue
		if not programs[id].events.any(func(h): return h.event == event and h.get("target") == target): continue
		var before = _state.data.duplicate()
		_state.data.scripts = before.scripts.duplicate(true)
		_state.data.equipped = before.equipped.duplicate()
		if before.has("goals"): _state.data.goals = before.goals.duplicate()
		var prev_moved = moved
		var prev_messages = _messages.size()
		var prev_queue = _queue
		var local = [[event, target]]
		var emitted = []
		_queue = local
		_id = id
		_steps = int(budget.get(id, 0))
		_error = ""
		var idx = 0
		while idx < local.size() and not _error:
			var step = local[idx]
			var ev = NAMES.get(step[0], step[0])
			var tgt = step[1] if step.size() > 1 else null
			if idx > 0: emitted.append(step)
			idx += 1
			for handler in programs[id].events:
				if handler.event != ev or handler.get("target") != tgt: continue
				var alive = _state.data.hp > 0
				_calls = 0
				_block(handler.body, {})
				if _error: break
				if alive and _state.data.hp <= 0 and ev != "fall": local.append(["fall", null])
		_queue = prev_queue
		budget[id] = _steps
		if _error:
			_state.data = before
			moved = prev_moved
			_messages.resize(prev_messages)
			failed[id] = _error
			if not first: first = _error
			_error = ""
		else:
			for step in emitted:
				if step[0] != "fall" or _state.data.hp <= 0: _queue.append([step[0], step[1] if step.size() > 1 else null, id])
	return first

# The first script stopped since the known failures, as its name, line and reason.
func new_failure(known:={}) -> String:
	for id in failed:
		if not known.has(id): return failed[id]
	return ""

func take_errors() -> Array:
	var lines = _errors
	_errors = []
	return lines

func take_messages() -> Array:
	var lines = _messages
	_messages = []
	return lines

# A saved game's script variables: the same names as each script declares,
# holding plain values inside the script limits.
func valid(stored) -> bool:
	if not stored is Dictionary or stored.size() != programs.size(): return false
	for id in programs:
		var values = stored.get(id)
		if not values is Dictionary or values.size() != programs[id].vars.size(): return false
		for entry in programs[id].vars:
			if not values.has(entry.name) or not _plain(values[entry.name], 0): return false
	return true

static func _plain(value, nesting:int) -> bool:
	if value is bool: return true
	if value is int or value is float: return is_finite(value) and absf(value) <= LIMIT
	if value is String: return value.length() <= Parse.MAX_TEXT
	if not (value is Array or value is Dictionary) or nesting >= MAX_NESTING or _size(value, 1) > MAX_VALUES: return false
	for key in value:
		if value is Dictionary and not key is String: return false
		if not _plain(value[key] if value is Dictionary else key, nesting+1): return false
	return true

func _open(state) -> void:
	_state = state
	_steps = 0
	_calls = 0
	_error = ""
	_returned = null

func _report(line:int, reason:String) -> String:
	var text = "scripts.%s line %d: %s" % [_id, line, reason]
	var list = reports.get_or_add(_id, [])
	if text not in list:
		list.append(text)
		_errors.append(text)
	return text

func _fail(line:int, reason:String) -> void:
	if not _error: _error = _report(line, reason)

func _spend(line:int) -> bool:
	_steps += 1
	if _steps > STEPS: _fail(line, "ran more than %d steps in one event. Grove stopped this script." % STEPS)
	return not _error

# Returns "", "break", "continue", "return" or "error".
func _block(body:Array, locals:Dictionary) -> String:
	for statement in body:
		var flow = _statement(statement, locals)
		if flow: return flow
	return ""

func _statement(s:Dictionary, locals:Dictionary) -> String:
	if not _spend(s.line): return "error"
	match s.do:
		"var":
			var value = _eval(s.value, locals)
			if not _error: locals[s.name] = _stored(value)
		"set":
			_assign(s, locals)
		"call":
			if _spend(s.line): _call(s.call, locals)
		"return":
			_returned = null if s.value == null else _eval(s.value, locals)
			if not _error: return "return"
		"break", "continue":
			return s.do
		"if":
			for branch in s.branches:
				var test = _truth(_eval(branch[0], locals), s.line)
				if _error: return "error"
				if test: return _block(branch[1], locals)
			return _block(s.else, locals)
		"for":
			var over = _eval(s.over, locals)
			if _error: return "error"
			if not (over is Array or over is Dictionary):
				_fail(s.line, "for needs a list, a dictionary or range(n).")
				return "error"
			var items = over.duplicate() if over is Array else over.keys()
			if over is Dictionary: items.sort()
			for item in items:
				locals[s.name] = _stored(item)
				var flow = _block(s.body, locals)
				if flow == "break": break
				if flow in ["return", "error"]: return flow
		"while":
			while _spend(s.line):
				var test = _truth(_eval(s.test, locals), s.line)
				if _error or not test: break
				var flow = _block(s.body, locals)
				if flow == "break": break
				if flow in ["return", "error"]: return flow
	return "error" if _error else ""

func _assign(s:Dictionary, locals:Dictionary) -> void:
	var value = _eval(s.value, locals)
	var target = s.target
	var container = null
	var key = null
	if target.is == "index":
		container = _eval(target.target, locals)
		key = _eval(target.key, locals)
	if _error: return
	if s.op != "=":
		var current = _eval(target, locals) if target.is == "name" else _entry(container, key, s.line)
		if _error: return
		value = Helpers.binary(self, s.op.left(1), current, value, s.line)
		if _error: return
	value = _stored(value)
	if target.is == "name":
		var values = _state.data.scripts[_id]
		if values.has(target.name): values[target.name] = value
		else: locals[target.name] = value
		return
	if container is Array and _index(container, key, s.line): container[int(key)] = value
	elif container is Dictionary and key is String: container[key] = value
	elif not _error: _fail(s.line, "Set entries only in a list by number or in a dictionary by text.")
	var root = target
	while root.is == "index": root = root.target
	if not _error: _check_size(_name(root.name, s.line, locals), s.line)

func _eval(node:Dictionary, locals:Dictionary):
	if not _spend(node.line): return null
	match node.is:
		"value":
			return node.value
		"name":
			return _name(node.name, node.line, locals)
		"list":
			var items = []
			for item in node.items:
				items.append(_eval(item, locals))
				if _error: return null
			_check_size(items, node.line)
			return items
		"dict":
			var entries = {}
			for pair in node.pairs:
				var key = _eval(pair[0], locals)
				var value = _eval(pair[1], locals)
				if _error: return null
				if not key is String:
					_fail(node.line, "Dictionary keys must be text.")
					return null
				entries[key] = value
			_check_size(entries, node.line)
			return entries
		"index":
			var container = _eval(node.target, locals)
			var key = _eval(node.key, locals)
			if _error: return null
			return _entry(container, key, node.line)
		"not":
			var value = _truth(_eval(node.value, locals), node.line)
			return null if _error else not value
		"op":
			if node.op in ["and", "or"]:
				var left = _truth(_eval(node.left, locals), node.line)
				if _error: return null
				if left == (node.op == "or"): return left
				var right = _truth(_eval(node.right, locals), node.line)
				return null if _error else right
			var a = _eval(node.left, locals)
			var b = _eval(node.right, locals)
			if _error: return null
			return Helpers.binary(self, node.op, a, b, node.line)
		"call":
			var result = _call(node, locals)
			if result == null and not _error: _fail(node.line, "%s returns no value." % node.name)
			return result
	return null

func _call(node:Dictionary, locals:Dictionary):
	var args = []
	for arg in node.args:
		args.append(_eval(arg, locals))
		if _error: return null
	if programs[_id].funcs.has(node.name): return _user(programs[_id].funcs[node.name], args, node.line)
	if Parse.HELPERS.has(node.name): return Helpers.run(self, node.name, args, node.line)
	return _game(node.name, args, node.line)

func _entry(container, key, line:int):
	if container is Array and _index(container, key, line): return container[int(key)]
	if container is Dictionary and key is String and container.has(key): return container[key]
	_fail(line, "That list or dictionary has no entry %s." % _shown(key))
	return null

func _name(name:String, line:int, locals:Dictionary):
	if locals.has(name): return locals[name]
	var values = _state.data.scripts[_id]
	if values.has(name): return values[name]
	_fail(line, "%s has no value yet." % name)
	return null

func _user(function:Dictionary, args:Array, line:int):
	_calls += 1
	if _calls > MAX_CALLS:
		_fail(line, "Functions call each other more than %d deep." % MAX_CALLS)
		return null
	var locals = {}
	for i in args.size(): locals[function.params[i]] = _stored(args[i])
	_returned = null
	_block(function.body, locals)
	_calls -= 1
	var result = _returned
	_returned = null
	return result

# Lists and dictionaries copy when stored, so no two variables share one
# and none can contain itself.
static func _stored(value):
	if value is Array or value is Dictionary: return value.duplicate(true)
	return value

# Values inside a list or dictionary, counted through nested ones. Stops
# counting once past the limit.
static func _size(value, nesting:int) -> int:
	if nesting > MAX_NESTING: return MAX_VALUES + 1
	var total = 0
	for key in value:
		var item = value[key] if value is Dictionary else key
		total += 1
		if item is Array or item is Dictionary: total += _size(item, nesting+1)
		if total > MAX_VALUES: break
	return total

func _check_size(value, line:int) -> void:
	if (value is Array or value is Dictionary) and _size(value, 1) > MAX_VALUES:
		_fail(line, "A list or dictionary holds at most %d values, nested at most %d deep." % [MAX_VALUES, MAX_NESTING])

func _index(list:Array, key, line:int) -> bool:
	if (key is float or key is int) and key == floorf(key) and key >= 0 and key < list.size(): return true
	_fail(line, "The list has no entry %s. It has %d." % [_shown(key), list.size()])
	return false

func _truth(value, line:int) -> bool:
	if value is bool: return value
	if value is float or value is int: return value != 0
	if not _error: _fail(line, "This needs true or false, not %s." % _shown(value))
	return false

func _number(value:float, line:int):
	if is_finite(value) and absf(value) <= LIMIT: return value
	_fail(line, "That number is too large.")
	return null

static func _shown(value) -> String:
	if value == null: return "nothing"
	if value is String: return "\"%s\"" % value.left(40)
	if value is float or value is int: return _text_of(value)
	if value is bool: return "true" if value else "false"
	return "a list" if value is Array else "a dictionary"

static func _text_of(value) -> String:
	if (value is float or value is int) and value == floorf(value) and absf(value) < LIMIT: return str(int(value))
	if value is bool: return "true" if value else "false"
	if value is String: return value
	return JSON.stringify(value)

static func _same(a, b) -> bool:
	var numbers = (a is float or a is int) and (b is float or b is int)
	return (numbers or typeof(a) == typeof(b)) and a == b

# The game functions. Each one checks its arguments and goes through the
# same state checks as dialogue effects.
func _game(name:String, args:Array, line:int):
	var data = _state.data
	var world = _state.world
	match name:
		"hp": return float(data.hp)
		"xp": return float(data.xp)
		"zone": return data.zone
		"dt": return _dt
		"flag":
			if _flag(args[0], line): return data.flags.get(args[0], false)
		"item_count":
			return float(data.inventory.get(args[0],0)) if world.items.has(args[0]) else 0.0
		"defeated":
			return world.enemies.has(args[0]) and data.dead.has(args[0])
		"set_hp":
			if _whole(args[0], -LIMIT, LIMIT, line, false): data.hp = clampi(roundi(args[0]), 0, 100)
		"set_flag":
			if not args[1] is bool:
				_fail(line, "set_flag needs true or false.")
			elif _flag(args[0], line):
				var issue = _state.apply_effects({"flags":{args[0]:args[1]}})
				if issue: _fail(line, issue)
		"give", "take":
			if not world.items.has(args[0]): return false
			if _whole(args[1], 1, 1000000, line):
				var count = int(args[1]) if name == "give" else -int(args[1])
				return _state.apply_effects({"items":{args[0]:count}}) == ""
		"add_xp":
			if _whole(args[0], -1000000, 1000000, line):
				var issue = _state.apply_effects({"xp":int(args[0])})
				if issue: _fail(line, issue)
		"move_to":
			var extent = Settings.extent(world)
			if world.zones.has(args[0]) and _whole(args[1], -extent, extent, line, false) and _whole(args[2], -extent, extent, line, false):
				var entered = args[0] != data.zone
				data.zone = args[0]
				data.pos = [float(args[1]), float(args[2])]
				data.yaw = 0.0
				if data.has("components"): data.component_phase = 0.0
				_state._arrive(data, null)
				moved = true
				if entered:
					var issue = _state.progress([["enter", args[0]]], args[0], data.pos)
					if issue: _fail(line, issue)
					_queue.append(["enter", args[0]])
		"say":
			if _text(args[0], line): _messages.append(args[0])
		"status":
			if _text(args[0], line): data.script_status = args[0]
	return null

func _flag(id, line:int) -> bool:
	if id is String and not id.is_empty() and id.validate_node_name() == id: return true
	_fail(line, "Name flags without . : @ / \" or %, such as \"gate_open\".")
	return false

func _whole(value, low:float, high:float, line:int, whole:=true) -> bool:
	if (value is float or value is int) and value >= low and value <= high and (not whole or value == floorf(value)): return true
	_fail(line, "Use a %s from %s to %s, not %s." % ["whole number" if whole else "number", _text_of(low), _text_of(high), _shown(value)])
	return false

func _text(value, line:int) -> bool:
	if value is String: return true
	_fail(line, "This needs text. Use str(n) for a number.")
	return false
