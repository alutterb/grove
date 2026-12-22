@tool
extends RefCounted
## Writes GDScript for a script that script_parse.gd has checked, and compiles
## it. No other file compiles code made from a script.
##
## Nothing a script says is copied into that code. Its variables become v0 and
## l0, its functions f0 and its handlers h0. Its text is handed over in the
## list k. Its numbers are written out by Grove. What remains is a short list of
## forms: assignments, if, for, while and return, arithmetic and comparisons on
## values whose type was tested first, and calls to g, the one object the code
## is given (script_game.gd). tests/script_build_test.gd holds that list.
##
## The code handles plain numbers and list entries itself. Everything else, and
## every failure, goes to the functions of g. A script's numbers are always
## floats, also after loading a save, so "is float" is the test for a number.

const Parse = preload("res://runtime/script_parse.gd")
# k: the script's text. n: steps left. d: how deep functions call each other.
const HEAD = """@tool
@warning_ignore_start("unused_variable", "unassigned_variable", "unreachable_code", "unused_parameter")
extends RefCounted
var g
var k: Array
var n: int = 0
var d: int = 0
"""
const OPS = ["==","!=","<","<=",">",">=","in","+","-","*","/","%"]
# What the functions with a result give. The others give nothing.
const RESULTS = {"len":"number","int":"number","str":"text","range":"list",
	"hp":"number","xp":"number","dt":"number","item_count":"number","health":"number","zone":"text","spawn":"text",
	"flag":"bool","defeated":"bool","give":"bool","take":"bool","where":"list"}
# GDScript's own functions on plain numbers.
const MATH = {"min":"minf","max":"maxf","abs":"absf","floor":"floorf","ceil":"ceilf","round":"roundf","clamp":"clampf"}
# More arguments than this wait in a list. Godot keeps a function's variables on
# its own stack, so no expression may need many working values.
const MAX_WAITING = 16

var _program = {}
# The script's text, in the order of the list k.
var _texts = {}
# The generated names that stand for the script's own.
var _globals = {}
var _funcs = {}
var _locals = {}
# Variables that surely have a value here.
var _sure = {}
# Script variables whose lists the script changes in place.
var _edited = {}
var _lines = []
var _pad = "\t"
var _loops = 0
# Working values in use, and the most this function needs: t0 holds anything,
# x0 a number, and b0 whether a branch has run.
var _used = {"t":0,"x":0,"b":0}
var _most = {}
# Steps not paid for yet, their line, and where in _lines they began.
var _steps = 0
var _line = 0
var _from = 0

# The compiled script, or null when Godot refuses the code.
static func build(program:Dictionary, game):
	var writer = new()
	var code = GDScript.new()
	code.source_code = writer.write(program)
	if code.reload() != OK: return null
	var made = code.new()
	made.g = game
	made.k = writer._texts.keys()
	return made

func write(program:Dictionary) -> String:
	_program = program
	for entry in program.vars: _globals[entry.name] = "v%d" % _globals.size()
	for name in program.funcs: _funcs[name] = "f%d" % _funcs.size()
	var parts = [HEAD]
	for place in _globals.values(): parts.append("var %s\n" % place)
	parts.append(_function("start", [], []))
	for name in program.funcs: parts.append(_function(_funcs[name], program.funcs[name].params, program.funcs[name].body))
	for i in program.events.size(): parts.append(_function("h%d" % i, [], program.events[i].body))
	parts.append("func on(i: int):\n\td = 0\n")
	for i in program.events.size(): parts.append("\tif i == %d: h%d()\n" % [i, i])
	# Variables come from the session when an event starts and go back at its end.
	# A list that changes in place is copied, so the session keeps its own.
	parts.append("func read(s: Dictionary):\n\tpass\n")
	for name in _globals:
		parts.append("\t%s = s[%s]\n" % [_globals[name], _text(name)])
		if _edited.has(name): parts.append("\t%s\n" % _copy(_globals[name]))
	parts.append("func write(s: Dictionary):\n\tpass\n")
	for name in _globals: parts.append("\ts[%s] = %s\n" % [_text(name), _globals[name]])
	return "".join(parts)

# One function, with everything it holds declared at the top.
func _function(name:String, params:Array, body:Array) -> String:
	_lines = []
	_locals = {}
	_sure = {}
	_most = {"t":0,"x":0,"b":0}
	for param in params:
		_add(_copy(_local(param)))
		_sure[param] = true
	if name == "start": _start()
	else: _block(body)
	if _lines.is_empty(): _add("pass")
	var held = _locals.values()
	var top = "func %s(%s):\n" % [name, ", ".join(held.slice(0, params.size()))]
	for place in held.slice(params.size()): top += "\tvar %s\n" % place
	for i in _most.t: top += "\tvar t%d\n" % i
	for i in _most.x: top += "\tvar x%d: float\n" % i
	for i in _most.b: top += "\tvar b%d: bool\n" % i
	return top + "\n".join(_lines) + "\n"

func _start() -> void:
	for entry in _program.vars:
		_store(_globals[entry.name], _value(entry.value))
		_done()

func _add(line:String) -> void:
	_lines.append(_pad + line)

func _open(line:String) -> void:
	_add(line)
	_pad += "\t"

func _close() -> void:
	_pad = _pad.left(-1)

# Every part of an expression is one step, and so is every statement. The steps
# on one line are paid for together, before the code they stand for.
func _step(line:int) -> void:
	if _steps and line != _line: _pay()
	if not _steps:
		_line = line
		_from = _lines.size()
	_steps += 1

func _pay() -> void:
	if not _steps: return
	_lines.insert(_from, _pad + "n -= %d" % _steps)
	_lines.insert(_from + 1, _pad + "if n < 0: return g.over(%d)" % _line)
	_steps = 0

# An expression is finished. Its working values are free again.
func _done() -> void:
	_pay()
	_used.t = 0
	_used.x = 0

func _text(value) -> String:
	return "k[%d]" % _texts.get_or_add(value, _texts.size())

# Digits that read back as the same number, or a place in k.
func _number(value:float) -> String:
	var digits = String.num_scientific(value)
	if not "." in digits and not "e" in digits: digits += ".0"
	return digits if digits.to_float() == value else _text(value)

# Grove's own copy of a word in one of its lists. The script's is not used.
static func _word(word:String, list:Array) -> String:
	return list[list.find(word)]

func _local(name:String) -> String:
	return _locals.get_or_add(name, "l%d" % _locals.size())

func _place(name:String) -> String:
	return _globals[name] if _globals.has(name) else _local(name)

# A free working value of one sort.
func _take(sort:String) -> String:
	_used[sort] += 1
	_most[sort] = maxi(_most[sort], _used[sort])
	return "%s%d" % [sort, _used[sort] - 1]

func _hold(code:String, sort:="t") -> String:
	var place = _take(sort)
	_add("%s = %s" % [place, code])
	return place

# A test is written out where it is used. Hold it when something comes between.
func _atom(value:Dictionary) -> Dictionary:
	return {code = _hold(value.code), kind = value.kind} if value.code.begins_with("(") else value

# A working value that can be tested or changed in place.
func _held(value:Dictionary) -> String:
	return value.code if not value.kind and value.code.begins_with("t") else _hold(value.code)

# The result of a function of g, which is null after a failure.
func _ask(code:String, kind:="") -> Dictionary:
	var place = _hold(code)
	_add("if %s == null: return" % place)
	return {code = place, kind = kind}

# Done here when the test holds, otherwise by a function of g.
func _either(test:String, code:String, ask:String, kind:="") -> Dictionary:
	var place = _take("t")
	_add("if %s: %s = %s" % [test, place, code])
	_open("else:")
	_add("%s = %s" % [place, ask])
	_add("if %s == null: return" % place)
	_close()
	return {code = place, kind = kind}

static func _codes(values:Array) -> String:
	return ", ".join(values.map(func(value): return value.code))

# A test that these values are numbers. Empty when they surely are.
static func _floats(values:Array) -> String:
	return " and ".join(values.filter(func(value): return not value.kind).map(func(value): return value.code + " is float"))

# Whether these values are of one kind, or may turn out to be.
static func _may_be(kind:String, values:Array) -> bool:
	return values.all(func(value): return value.kind in ["", kind])

static func _nests(place:String) -> String:
	return "%s is Array or %s is Dictionary" % [place, place]

# Lists and dictionaries copy when stored, so no two variables share one.
static func _copy(place:String) -> String:
	return "if %s: %s = %s.duplicate(true)" % [_nests(place), place, place]

func _store(place:String, value:Dictionary) -> void:
	_add("%s = %s" % [place, value.code])
	if not value.kind: _add(_copy(place))

func _block(body:Array) -> void:
	for s in body:
		_step(s.line)
		_statement(s)
		_done()
		# Nothing after these runs.
		if s.do in ["return","break","continue"]: return

# A block one level in. It may not run, so what it sets may stay unset.
func _inside(body:Array) -> void:
	var before = _sure.duplicate()
	_block(body)
	_sure = before
	_close()

func _statement(s:Dictionary) -> void:
	match s.do:
		"var":
			_store(_local(s.name), _value(s.value))
			_sure[s.name] = true
		"set":
			_assign(s, _atom(_value(s.value)))
		"call":
			_step(s.line)
			_call(s.call, false)
		"return":
			var value = "" if s.value == null else " " + _value(s.value).code
			_pay()
			_add("return" + value)
		"break", "continue":
			_pay()
			# Outside a loop these end the function.
			if not _loops: _add("return")
			else: _add("break" if s.do == "break" else "continue")
		"if": _choose(s)
		"for": _each(s)
		"while":
			_pay()
			_loops += 1
			_open("while true:")
			_step(s.line)
			var test = _truth(_value(s.test), s.line)
			_done()
			_add("if not %s: break" % test)
			_inside(s.body)
			_loops -= 1

# With elif, a flag says that a branch has run, so a long chain nests no deeper.
func _choose(s:Dictionary) -> void:
	var ran = _hold("false", "b") if s.branches.size() > 1 else ""
	for i in s.branches.size():
		if i: _open("if not %s:" % ran)
		var test = _truth(_value(s.branches[i][0]), s.line)
		_done()
		_open("if %s:" % test)
		if ran: _add(ran + " = true")
		_inside(s.branches[i][1])
		if i: _close()
	if s.else:
		_open("if not %s:" % ran if ran else "else:")
		_inside(s.else)
	if ran: _used.b -= 1

func _each(s:Dictionary) -> void:
	var items = _value(s.over)
	var numbers = s.over.is == "call" and s.over.name == "range"
	if not numbers: items = _ask("g.items(%s, %d)" % [items.code, s.line])
	_done()
	_loops += 1
	_open("for i%d in %s:" % [_loops, items.code])
	_store(_local(s.name), {code = "i%d" % _loops, kind = "number" if numbers else ""})
	var before = _sure.duplicate()
	_sure[s.name] = true
	_inside(s.body)
	_sure = before
	_loops -= 1

func _assign(s:Dictionary, value:Dictionary) -> void:
	var target = s.target
	if target.is == "name":
		if s.op != "=": value = _operate(s.op.left(1), _value(target), value, s.line)
		_store(_place(target.name), value)
		_sure[target.name] = true
		return
	var list = _value(target.target)
	var key = _atom(_value(target.key))
	if s.op != "=": value = _operate(s.op.left(1), _entry(list, key, s.line), value, s.line)
	var root = target
	while root.is == "index": root = root.target
	_edited[root.name] = true
	var spot = _spot(list, key)
	if not value.kind:
		value.code = _held(value)
		_add(_copy(value.code))
		spot[0] += " and not (%s)" % _nests(value.code)
	var put = "g.put(%s, %s, %s, %s, %d)" % [list.code, key.code, value.code, _place(root.name), s.line]
	# A list inside a list needs its size checked. Only a number names a place in one.
	if value.kind == "list" or not _may_be("number", [key]):
		_add(put)
		return
	_add("if %s: %s = %s" % [spot[0], spot[1], value.code])
	_add("else: " + put)

# A test that a list has this entry, and the entry itself.
static func _spot(list:Dictionary, key:Dictionary) -> Array:
	var number = "" if key.kind else "%s is float and " % key.code
	var test = "%s is Array and %s%s >= 0.0 and %s < %s.size() and %s == floorf(%s)" % [list.code, number, key.code, key.code, list.code, key.code, key.code]
	return [test, "%s[int(%s)]" % [list.code, key.code]]

func _entry(list:Dictionary, key:Dictionary, line:int) -> Dictionary:
	var ask = "g.entry(%s, %s, %d)" % [list.code, key.code, line]
	if not _may_be("number", [key]) or not _may_be("list", [list]): return _ask(ask)
	var spot = _spot(list, key)
	return _either(spot[0], spot[1], ask)

# Writes the code that works out an expression. Returns the code that names its
# value, and the kind it surely is: "number", "bool", "text", "list" for a list
# or dictionary that nothing else holds, or "" for anything. Code in brackets is
# a test, to be used or held before the next expression is worked out. Only the
# few working values in that code stay in use.
func _value(node:Dictionary) -> Dictionary:
	_step(node.line)
	var used = _used.duplicate()
	match node.is:
		"value":
			if node.value is bool: return {code = "true" if node.value else "false", kind = "bool"}
			if node.value is String: return {code = _text(node.value), kind = "text"}
			return {code = _number(node.value), kind = "number"}
		"name":
			# A function called later on this line could change a script variable.
			var place = _hold(_globals[node.name]) if _globals.has(node.name) else _local(node.name)
			if not _sure.has(node.name): _add("if %s == null: return g.unset(%s, %d)" % [place, _text(node.name), node.line])
			return {code = place, kind = ""}
		"not": return {code = "(not %s)" % _truth(_value(node.value), node.line), kind = "bool"}
		"list": return _items(node)
		"dict": return _pairs(node)
		"call": return _call(node, true)
		"index":
			var list = _atom(_value(node.target))
			var key = _atom(_value(node.key))
			_used = used
			return _entry(list, key, node.line)
	if node.op in ["and","or"]:
		var place = _take("t")
		used = _used.duplicate()
		_add("%s = %s" % [place, _truth(_value(node.left), node.line)])
		_pay()
		_open("if %s:" % place if node.op == "and" else "if not %s:" % place)
		_add("%s = %s" % [place, _truth(_value(node.right), node.line)])
		_pay()
		_close()
		_used = used
		return {code = place, kind = "bool"}
	var left = _atom(_value(node.left))
	var right = _atom(_value(node.right))
	# Both are read before the result is written, so it may take their place.
	_used = used
	return _operate(node.op, left, right, node.line)

# A new list, filled item by item. Adds the kinds of the items to kinds.
func _fill(items:Array, kinds:Dictionary) -> String:
	var list = _hold("[]")
	for item in items:
		var used = _used.duplicate()
		var value = _value(item)
		_add("%s.append(%s)" % [list, value.code])
		kinds[value.kind] = true
		_used = used
	return list

func _items(node:Dictionary) -> Dictionary:
	var kinds = {}
	return _sized(_fill(node.items, kinds), kinds, node.items.size(), node.line)

func _pairs(node:Dictionary) -> Dictionary:
	var made = _hold("{}")
	var kinds = {}
	for pair in node.pairs:
		var used = _used.duplicate()
		var key = _atom(_value(pair[0]))
		var value = _atom(_value(pair[1]))
		if key.kind != "text":
			key.code = _held(key)
			_add("if not %s is String: return g.key(%d)" % [key.code, node.line])
		_add("%s[%s] = %s" % [made, key.code, value.code])
		kinds[value.kind] = true
		_used = used
	return _sized(made, kinds, node.pairs.size(), node.line)

# Only entries that may be lists can make a short list too large.
func _sized(place:String, kinds:Dictionary, count:int, line:int) -> Dictionary:
	if count > Parse.MAX_VALUES or kinds.has("") or kinds.has("list"): _add("if g.sized(%s, %d) == null: return" % [place, line])
	return {code = place, kind = "" if kinds.has("") else "list"}

func _operate(op:String, a:Dictionary, b:Dictionary, line:int) -> Dictionary:
	op = _word(op, OPS)
	var both = [a, b]
	var code = "%s %s %s" % [a.code, op, b.code]
	var ask = "g.binary(\"%s\", %s, %s, %d)" % [op, a.code, b.code, line]
	var floats = _floats(both)
	var limit = _number(Parse.LIMIT)
	if op in ["==","!="]:
		var same = "typeof(%s) == typeof(%s) and %s == %s" % [a.code, b.code, a.code, b.code]
		if "number" in [a.kind, b.kind]:
			same = "%s%s == %s" % [floats + " and " if floats else "", a.code, b.code]
			if not _may_be("number", both): same = "false"
		return {code = "(%s)" % same if op == "==" else "(not (%s))" % same, kind = "bool"}
	if op == "+" and "text" in [a.kind, b.kind] and _may_be("text", both):
		var tests = both.filter(func(side): return not side.kind).map(func(side): return side.code + " is String")
		tests.append("%s.length() + %s.length() <= %d" % [a.code, b.code, Parse.MAX_TEXT])
		return _either(" and ".join(tests), code, ask, "text")
	if op == "in" or not _may_be("number", both): return _ask(ask, "" if op in "+-*/%" else "bool")
	if op in ["<","<=",">",">="]:
		if floats: return _either(floats, code, ask, "bool")
		return {code = "(%s)" % code, kind = "bool"}
	if op == "+" and not "number" in [a.kind, b.kind]:
		var sum = _either(floats, code, ask)
		_add("if %s is float and absf(%s) > %s: return g.large(%d)" % [sum.code, sum.code, limit, line])
		return sum
	if floats: _add("if not (%s): return %s" % [floats, ask])
	if op in ["/","%"] and not (b.code.is_valid_float() and b.code.to_float() != 0.0): _add("if %s == 0.0: return %s" % [b.code, ask])
	if op == "%": return {code = _hold("fmod(%s, %s)" % [a.code, b.code], "x"), kind = "number"}
	var result = _hold(code, "x")
	_add("if absf(%s) > %s: return g.large(%d)" % [result, limit, line])
	return {code = result, kind = "number"}

# The truth of a value, as code that is true or false.
func _truth(value:Dictionary, line:int) -> String:
	if value.kind == "bool": return value.code
	if value.kind == "number": return "(%s != 0.0)" % value.code
	var place = _held(value)
	_open("if not %s is bool:" % place)
	_add("%s = g.truth(%s, %d)" % [place, place, line])
	_add("if %s == null: return" % place)
	_close()
	return place

func _call(node:Dictionary, wanted:bool) -> Dictionary:
	var used = _used.duplicate()
	var args = []
	if node.args.size() > MAX_WAITING:
		var list = _fill(node.args, {})
		for i in node.args.size(): args.append({code = "%s[%d]" % [list, i], kind = ""})
	else:
		for arg in node.args: args.append(_atom(_value(arg)))
	_used = used
	if Parse.HELPERS.has(node.name): return _help(node, args)
	var own = _funcs.has(node.name)
	var code = ""
	if own:
		_pay()
		_add("if d == %d: return g.deep(%d)" % [Parse.MAX_CALLS, node.line])
		_add("d += 1")
		code = "%s(%s)" % [_funcs[node.name], _codes(args)]
	else:
		var known = Parse.OBJECTS if Parse.OBJECTS.has(node.name) else Parse.GAME
		args.append({code = str(node.line)})
		code = "g.%s(%s)" % [_word(node.name, known.keys()), _codes(args)]
	var place = _hold(code) if wanted else ""
	if not wanted: _add(code)
	if own: _add("d -= 1")
	if wanted: _add("if %s == null: return g.nothing(%s, %d)" % [place, _text(node.name), node.line])
	return {code = place, kind = "" if own else RESULTS.get(node.name, "")}

func _help(node:Dictionary, args:Array) -> Dictionary:
	var name = _word(node.name, Parse.HELPERS.keys())
	var ask = "g.helper(\"%s\", [%s], %d)" % [name, _codes(args), node.line]
	if MATH.has(name) and _may_be("number", args):
		var floats = _floats(args)
		if floats: _add("if not (%s): return %s" % [floats, ask])
		return {code = _hold("%s(%s)" % [MATH[name], _codes(args)], "x"), kind = "number"}
	if name == "int" and args[0].kind == "number": return {code = _hold("float(int(%s))" % args[0].code, "x"), kind = "number"}
	return _ask(ask, RESULTS.get(name, "number"))
