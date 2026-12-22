@tool
extends RefCounted
## Runs Grove scripts that script_parse.gd has checked and script_build.gd has
## compiled. A script's values are numbers, booleans, text, lists and
## dictionaries. The only ways from a script to the game are script_game.gd and
## script_objects.gd, which change plain game state after checking every value.
## Nothing here looks up a method, class, file or node by a name taken from a
## script.

const Parse = preload("res://runtime/script_parse.gd")
const Build = preload("res://runtime/script_build.gd")
const Game = preload("res://runtime/script_game.gd")
const Things = preload("res://runtime/script_objects.gd")
const STEPS = 20000
const MAX_CALLS = Parse.MAX_CALLS
const MAX_VALUES = Parse.MAX_VALUES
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
# What scripts changed since the game last drew it, as "table.id" to the
# changed fields.
var touched = {}
var failed = {}
var reports = {}
var _errors = []
var _messages = []
var _queue = []
var _state
var _id = ""
# The compiled script that is running, and all it can call.
var _code
var _game = Game.new()
var _dt = 0.0
var _error = ""
# A raised floor changed since the floors were last indexed.
var _floors = false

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
	touched = {}
	var ids = w.get("scripts", {}).keys()
	ids.sort()
	for id in ids:
		if not w.scripts[id].has("source"): continue
		var program = Parse.parse(w.scripts[id].source)
		if program.has("error"): return "scripts.%s %s" % [id, program.error]
		program.code = Build.build(program, _game)
		if not program.code: return "scripts.%s Godot could not compile this script." % id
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
		_code = programs[id].code
		_code.n = STEPS
		_code.start()
		if _error:
			failed[id] = _error
			if not first: first = _error
			_error = ""
		Things.settle(self)
		var values = {}
		_code.write(values)
		for name in values:
			if values[name] == null: values[name] = 0.0
		state.data.scripts[id] = values
	_close()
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
	_close()
	return first

# Run every live script that listens for one event. A script's own enter, defeat
# and fall follow-ups run inside its transaction before other scripts see them.
func _run(event:String, target, skip:String, budget:Dictionary) -> String:
	# Handlers name the original. They run for its copies too.
	if Parse.TARGETS.has(event): target = Things.source(_state, Parse.TARGETS[event], target)
	var first = ""
	for id in programs:
		if id == skip or failed.has(id): continue
		if not programs[id].events.any(func(h): return h.event == event and h.get("target") == target): continue
		var before = _state.data.duplicate()
		for table in ["equipped", "objects", "dead", "enemy_hp"]: _state.data[table] = before[table].duplicate()
		if before.has("goals"): _state.data.goals = before.goals.duplicate()
		if before.has("sim"):
			_state.data.sim = before.sim.duplicate()
			_state.data.sim.actors = before.sim.actors.duplicate()
		var prev_live = _state.live.duplicate()
		var prev_touched = touched.duplicate()
		var prev_moved = moved
		var prev_messages = _messages.size()
		var prev_queue = _queue
		var local = [[event, target]]
		var emitted = []
		_queue = local
		_id = id
		_code = programs[id].code
		_code.n = STEPS - budget.get(id, 0)
		_code.read(before.scripts[id])
		var idx = 0
		while idx < local.size() and not _error:
			var step = local[idx]
			var ev = NAMES.get(step[0], step[0])
			var tgt = step[1] if step.size() > 1 else null
			if idx > 0: emitted.append(step)
			idx += 1
			for i in programs[id].events.size():
				var handler = programs[id].events[i]
				if handler.event != ev or handler.get("target") != tgt: continue
				var alive = _state.data.hp > 0
				_code.on(i)
				if _error: break
				if alive and _state.data.hp <= 0 and ev != "fall": local.append(["fall", null])
		_queue = prev_queue
		budget[id] = STEPS - _code.n
		if not _error: Things.settle(self)
		if _error:
			_floors = false
			_state.data = before
			_state.live = prev_live
			touched = prev_touched
			moved = prev_moved
			_messages.resize(prev_messages)
			failed[id] = _error
			if not first: first = _error
			_error = ""
		else:
			_state.data.scripts = before.scripts.duplicate()
			_state.data.scripts[id] = {}
			_code.write(_state.data.scripts[id])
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
	_game._r = self
	_error = ""
	_floors = false

# Outside an event nothing leads from a script to the game.
func _close() -> void:
	_state = null
	_game._r = null

func _report(line:int, reason:String) -> String:
	var text = "scripts.%s line %d: %s" % [_id, line, reason]
	var list = reports.get_or_add(_id, [])
	if text not in list:
		list.append(text)
		_errors.append(text)
	return text

# A failure takes the steps the script has left, so its next line stops it.
func _fail(line:int, reason:String) -> void:
	if not _error: _error = _report(line, reason)
	_code.n = -1

func _entry(container, key, line:int):
	if container is Array and _index(container, key, line): return container[int(key)]
	if container is Dictionary and key is String and container.has(key): return container[key]
	_fail(line, "That list or dictionary has no entry %s." % _shown(key))
	return null

func _put(container, key, value, root, line:int) -> void:
	if container is Array and _index(container, key, line): container[int(key)] = value
	elif container is Dictionary and key is String: container[key] = value
	elif not _error: _fail(line, "Set entries only in a list by number or in a dictionary by text.")
	if not _error: _check_size(root, line)

# What a for loop runs over: a list as it is now, or a dictionary's keys in order.
func _items(over, line:int):
	if over is Array: return over.duplicate()
	if not over is Dictionary:
		_fail(line, "for needs a list, a dictionary or range(n).")
		return null
	var keys = over.keys()
	keys.sort()
	return keys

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
