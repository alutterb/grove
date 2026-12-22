@tool
extends RefCounted
## Grove scripts: game behavior the records cannot express, written by the
## model or the author in a small language shaped like GDScript. This file
## turns the text into plain data and checks every name in it. script_run.gd
## runs that data. Godot never compiles script text, and a script can name
## only its own variables and functions, the HELPERS and the GAME functions.

# Grove runs scripts by recursion inside GDScript's own 1,024-call stack,
# so blocks, expressions and calls stay shallow.
const MAX_BLOCKS = 8
const MAX_EXPR = 20
const MAX_NEST = 96
const MAX_TEXT = 1000
const LIMIT = 1e15
# Keys Grove leaves free during play: WASD move, E interacts, R reloads,
# G toggles hints, I opens the pack and J the journal.
const KEYS = "123456789bcfhklmnopqtuvxyz"
const TARGETS = {"use":"props","talk":"actors","defeat":"enemies","enter":"zones"}
const EVENTS = ["start","tick","fall","key","use","talk","defeat","enter"]
# Name and number of arguments.
const HELPERS = {"len":1,"range":1,"min":2,"max":2,"abs":1,"floor":1,"ceil":1,"round":1,"clamp":3,"str":1,"int":1}
const GAME = {"hp":0,"xp":0,"zone":0,"dt":0,"flag":1,"item_count":1,"defeated":1,
	"set_hp":1,"set_flag":2,"give":2,"take":2,"add_xp":1,"move_to":3,"say":1,"status":1}
const KEYWORDS = ["var","func","on","if","elif","else","for","in","while","break","continue","return","pass","and","or","not","true","false"]
const COMPARE = ["==","!=","<","<=",">",">=","in"]
# Game functions whose first argument names a record, checked like any reference.
const RECORDS = {"item_count":"items","defeated":"enemies","give":"items","take":"items","move_to":"zones"}
# What the review shows a game function changes.
const CHANGES = {"set_hp":"health","set_flag":"flags","give":"items","take":"items","add_xp":"XP","move_to":"player position","say":"HUD messages","status":"HUD status"}

const GUIDE = """scripts: name, source. Write a script only for behavior these records cannot express, such as a party the player switches between. Grove runs the source in its own interpreter, in a language shaped like GDScript with tab or space indentation:
var party = ["Mara", "Ilo"]  (top-level vars keep their values and go into saves)
func name(a, b):  on start:  on tick:  on fall:  on key "1":  on use PROP_ID:  on talk ACTOR_ID:  on defeat ENEMY_ID:  on enter ZONE_ID:
Statements: var, =, +=, -=, list[i] = x, if/elif/else, for x in list, range(n) or a dictionary (its keys in sorted order), while, break, continue, return, pass. Values: numbers, "text", true, false, [lists], {"key": value}. Operators: + - * / % == != < <= > >= and or not, in and not in. List + list joins lists; text + text joins text, use str(n) for numbers.
Helpers: len, range, min, max, abs, floor, ceil, round, clamp, str, int.
Game functions, the only way to reach the game: hp(), xp(), zone(), dt() (seconds since the last tick), flag(id), item_count(item_id), defeated(enemy_id), set_hp(0..100), set_flag(id, true), give(item_id, n) and take(item_id, n) return false when they cannot, add_xp(n), move_to(zone_id, x, z), say(text) shows a short message, status(text) sets one HUD line that stays.
on tick runs 20 times a second. on fall runs when health reaches 0; set health above 0 there to keep playing. Keys 1-9 and the letters b c f h k l m n o p q t u v x y z are free. Lists and dictionaries copy when you assign or pass them and hold at most 256 values. There is no . access, no other names and no files, nodes or engine calls.
"""

var _tokens = []
var _at = 0
var _issue = ""
var _blocks = 0
var _nest = 0

# Returns {"vars":[...], "funcs":{name:{...}}, "events":[...], "refs":[[table,id]]}
# or {"error":"Line N: ..."}. A script with an error never runs.
static func parse(source) -> Dictionary:
	if not source is String: return {"error":"Write the script source as text."}
	var parser = new()
	parser._tokens = parser._scan(source)
	var program = {} if parser._issue else parser._program()
	if not parser._issue: parser._check(program)
	if parser._issue: return {"error":parser._issue}
	return program

# What a script listens for and what it changes, for the review.
static func summary(program:Dictionary) -> Dictionary:
	var listens = []
	for handler in program.events:
		var label = handler.event
		if handler.event == "key": label = "key " + handler.target
		elif handler.has("target"): label = handler.event + " " + handler.target
		if label not in listens: listens.append(label)
	var changes = []
	for name in program.calls:
		if CHANGES.has(name) and CHANGES[name] not in changes: changes.append(CHANGES[name])
	return {"listens":listens,"changes":changes}

func _fail(reason:String, line:int) -> void:
	if not _issue: _issue = "Line %d: %s" % [line, reason]

# Tokens: {"kind": name|num|str|op|line|indent|dedent|end, "text", "line"}.
func _scan(text:String) -> Array:
	var out = []
	var indents = [0]
	var depth = 0
	var line = 1
	var i = 0
	var start_of_line = true
	while i < text.length() and not _issue:
		var c = text[i]
		if start_of_line and depth == 0:
			var width = 0
			while i < text.length() and text[i] in [" ","\t"]:
				width += 4 if text[i] == "\t" else 1
				i += 1
			if i >= text.length(): break
			if text[i] in ["\n","\r","#"]:
				while i < text.length() and text[i] != "\n": i += 1
				i += 1
				line += 1
				continue
			start_of_line = false
			if width > indents.back():
				indents.append(width)
				out.append({"kind":"indent","text":"","line":line})
			while width < indents.back():
				indents.pop_back()
				out.append({"kind":"dedent","text":"","line":line})
			if width != indents.back(): _fail("This indentation matches no block above it.", line)
			continue
		if c in [" ","\t","\r"]:
			i += 1
		elif c == "#":
			while i < text.length() and text[i] != "\n": i += 1
		elif c == "\n":
			if depth == 0:
				out.append({"kind":"line","text":"","line":line})
				start_of_line = true
			line += 1
			i += 1
		elif _digit(c):
			var begin = i
			while i < text.length() and (_digit(text[i]) or text[i] == "."): i += 1
			var number = text.substr(begin, i-begin)
			if number.length() > 20 or not number.is_valid_float() or number.ends_with("."):
				_fail("Write numbers as digits with an optional decimal part.", line)
			elif number.to_float() > LIMIT: _fail("Write numbers up to %d." % int(LIMIT), line)
			out.append({"kind":"num","text":number,"line":line})
		elif _letter(c):
			var begin = i
			while i < text.length() and (_letter(text[i]) or _digit(text[i])): i += 1
			out.append({"kind":"name","text":text.substr(begin, i-begin),"line":line})
		elif c == "\"" or c == "'":
			i = _string(text, i, line, out)
		else:
			var pair = text.substr(i, 2)
			if pair in ["==","!=","<=",">=","+=","-="]:
				out.append({"kind":"op","text":pair,"line":line})
				i += 2
				continue
			if c == ".": _fail("Grove scripts have no . access. Use the game functions instead.", line)
			elif c not in "+-*/%<>=()[]{},:": _fail("Grove scripts cannot use the character %s." % c, line)
			if c in "([{": depth += 1
			if c in ")]}": depth = maxi(0, depth-1)
			out.append({"kind":"op","text":c,"line":line})
			i += 1
	if out and out.back().kind != "line": out.append({"kind":"line","text":"","line":line})
	for n in indents.size()-1: out.append({"kind":"dedent","text":"","line":line})
	out.append({"kind":"end","text":"","line":line})
	return out

func _string(text:String, i:int, line:int, out:Array) -> int:
	var quote = text[i]
	var value = ""
	i += 1
	while i < text.length() and text[i] != quote:
		if text[i] == "\n": break
		if text[i] == "\\" and i+1 < text.length():
			i += 1
			match text[i]:
				"n": value += "\n"
				"t": value += "\t"
				"\\", "\"", "'": value += text[i]
				_: _fail("Use only \\n, \\t, \\\\ and quote escapes in text.", line)
		else:
			value += text[i]
		i += 1
	if i >= text.length() or text[i] != quote: _fail("Close this text with a matching quote.", line)
	if value.length() > MAX_TEXT: _fail("Keep text under %d characters." % MAX_TEXT, line)
	out.append({"kind":"str","text":value,"line":line})
	return i + 1

static func _digit(c:String) -> bool:
	return c >= "0" and c <= "9"

static func _letter(c:String) -> bool:
	return (c >= "a" and c <= "z") or (c >= "A" and c <= "Z") or c == "_"

func _peek() -> Dictionary:
	return _tokens[_at]

func _next() -> Dictionary:
	var token = _tokens[_at]
	if token.kind != "end": _at += 1
	return token

# Token text that is an operator or keyword, never a quoted string.
func _is(text:String) -> bool:
	return _peek().kind in ["op","name"] and _peek().text == text

func _take(text:String) -> bool:
	if not _is(text): return false
	_next()
	return true

func _expect(text:String, reason:String) -> void:
	if not _take(text): _fail(reason, _peek().line)

func _name(reason:String) -> String:
	var token = _next()
	if token.kind != "name" or token.text in KEYWORDS:
		_fail(reason, token.line)
		return ""
	return token.text

func _end_line() -> void:
	if _peek().kind != "line": _fail("Unexpected %s here." % _shown(_peek()), _peek().line)
	_next()

static func _shown(token:Dictionary) -> String:
	if token.kind == "str": return "text"
	if token.kind in ["line","end"]: return "end of line"
	return token.text

func _program() -> Dictionary:
	var program = {"vars":[],"funcs":{},"events":[],"refs":[],"calls":{},"flags":{},"items":{}}
	while _peek().kind != "end" and not _issue:
		var line = _peek().line
		if _take("var"):
			var name = _name("Name the variable after var.")
			_expect("=", "Give the variable a starting value with =.")
			program.vars.append({"name":name,"value":_expression(),"line":line})
			_end_line()
		elif _take("func"):
			var name = _name("Name the function after func.")
			var params = []
			_expect("(", "Put the parameters in parentheses.")
			while not _is(")") and not _issue:
				params.append(_name("Name each parameter."))
				if not _take(","): break
			_expect(")", "Close the parameters with ).")
			if program.funcs.has(name): _fail("The function %s is already defined." % name, line)
			program.funcs[name] = {"params":params,"body":_block(),"line":line}
		elif _take("on"):
			program.events.append(_handler(line, program))
		else:
			_fail("Start each top-level line with var, func or on.", line)
	return program

func _handler(line:int, program:Dictionary) -> Dictionary:
	var event = _name("Name the event after on.")
	var handler = {"event":event,"line":line}
	if event not in EVENTS:
		_fail("Grove has no event %s. Use %s." % [event, ", ".join(EVENTS)], line)
	elif event == "key":
		var token = _next()
		if token.kind != "str" or token.text.length() != 1 or token.text not in KEYS:
			_fail("Name one free key in quotes, such as on key \"1\".", line)
		handler.target = token.text
	elif TARGETS.has(event):
		handler.target = _name("Name the %s ID after on %s." % [TARGETS[event].trim_suffix("s"), event])
		program.refs.append([TARGETS[event], handler.target])
	handler.body = _block()
	return handler

# A colon, then statements on the same line or an indented block.
func _block() -> Array:
	_expect(":", "End this line with a colon.")
	if _peek().kind != "line":
		return [_simple()]
	_next()
	if _peek().kind != "indent":
		_fail("Indent the block under this line.", _peek().line)
		return []
	_next()
	_blocks += 1
	if _blocks > MAX_BLOCKS: _fail("Nest blocks at most %d deep." % MAX_BLOCKS, _peek().line)
	var body = []
	while _peek().kind != "dedent" and _peek().kind != "end" and not _issue:
		body.append(_statement())
	_next()
	_blocks -= 1
	return body

func _statement() -> Dictionary:
	var line = _peek().line
	if _take("if"):
		var branches = [[_expression(), _block()]]
		var otherwise = []
		while _take("elif"): branches.append([_expression(), _block()])
		if _take("else"): otherwise = _block()
		return {"do":"if","branches":branches,"else":otherwise,"line":line}
	if _take("for"):
		var name = _name("Name the loop variable after for.")
		_expect("in", "Write for NAME in LIST.")
		return {"do":"for","name":name,"over":_expression(),"body":_block(),"line":line}
	if _take("while"):
		return {"do":"while","test":_expression(),"body":_block(),"line":line}
	return _simple()

# A statement that fits on one line.
func _simple() -> Dictionary:
	var line = _peek().line
	var statement = {}
	if _take("var"):
		var name = _name("Name the variable after var.")
		_expect("=", "Give the variable a starting value with =.")
		statement = {"do":"var","name":name,"value":_expression(),"line":line}
	elif _take("return"):
		var value = null if _peek().kind == "line" else _expression()
		statement = {"do":"return","value":value,"line":line}
	elif _is("break") or _is("continue") or _is("pass"):
		statement = {"do":_next().text,"line":line}
	else:
		var target = _expression()
		if _is("=") or _is("+=") or _is("-="):
			var op = _next().text
			if target.get("is") not in ["name","index"]: _fail("Assign only to a variable or a list entry.", line)
			statement = {"do":"set","target":target,"op":op,"value":_expression(),"line":line}
		elif target.get("is") == "call":
			statement = {"do":"call","call":target,"line":line}
		else:
			_fail("This line does nothing. Call a function or assign a value.", line)
	_end_line()
	return statement

const LEVELS = [["or"],["and"],["not"],COMPARE,["+","-"],["*","/","%"]]

func _expression(level:=0) -> Dictionary:
	_nest += 1
	if _nest > MAX_NEST: _fail("This expression nests too deeply. Split it into steps.", _peek().line)
	var result = {}
	if _issue:
		result = {"is":"value","value":0.0,"line":_peek().line}
	elif level == LEVELS.size():
		result = _unary()
	elif LEVELS[level] == ["not"]:
		var line = _peek().line
		result = _deep({"is":"not","value":_expression(level),"line":line}) if _take("not") else _expression(level+1)
	else:
		result = _expression(level+1)
		while not _issue and _peek().kind in ["op","name"] and (_peek().text in LEVELS[level] or (level == 3 and _is("not") and _tokens[_at+1].kind == "name" and _tokens[_at+1].text == "in")):
			var line = _peek().line
			var negate = _take("not")
			var op = _next().text
			result = _deep({"is":"op","op":op,"left":result,"right":_expression(level+1),"line":line})
			if negate: result = _deep({"is":"not","value":result,"line":line})
			if level == 3: break
	_nest -= 1
	return result

func _unary() -> Dictionary:
	var line = _peek().line
	if _take("-"):
		_nest += 1
		if _nest > MAX_NEST: _fail("This expression nests too deeply. Split it into steps.", line)
		var negated = _deep({"is":"op","op":"-","left":{"is":"value","value":0.0,"line":line},"right":_unary(),"line":line})
		_nest -= 1
		return negated
	var result = _atom()
	while _is("[") and not _issue:
		_next()
		result = _deep({"is":"index","target":result,"key":_expression(),"line":line})
		_expect("]", "Close the index with ].")
	return result

func _atom() -> Dictionary:
	var token = _next()
	var line = token.line
	match token.kind:
		"num": return {"is":"value","value":token.text.to_float(),"line":line}
		"str": return {"is":"value","value":token.text,"line":line}
		"name":
			if token.text in ["true","false"]: return {"is":"value","value":token.text == "true","line":line}
			if token.text in KEYWORDS:
				_fail("Unexpected %s here." % token.text, line)
				return {}
			if not _take("("): return {"is":"name","name":token.text,"line":line}
			var args = []
			while not _is(")") and not _issue:
				args.append(_expression())
				if not _take(","): break
			_expect(")", "Close the call with ).")
			return _deep({"is":"call","name":token.text,"args":args,"line":line})
		"op":
			if token.text == "(":
				var inner = _expression()
				_expect(")", "Close the parentheses with ).")
				return inner
			if token.text == "[":
				var items = []
				while not _is("]") and not _issue:
					items.append(_expression())
					if not _take(","): break
				_expect("]", "Close the list with ].")
				return _deep({"is":"list","items":items,"line":line})
			if token.text == "{":
				var pairs = []
				while not _is("}") and not _issue:
					var key = _expression()
					_expect(":", "Separate each key and value with a colon.")
					pairs.append([key, _expression()])
					if not _take(","): break
				_expect("}", "Close the dictionary with }.")
				return _deep({"is":"dict","pairs":pairs,"line":line})
	_fail("Unexpected %s here." % _shown(token), line)
	return {}

# The depth of an expression tree, from its children's depths.
func _deep(node:Dictionary) -> Dictionary:
	var children = []
	match node.get("is"):
		"op": children = [node.left, node.right]
		"not": children = [node.value]
		"index": children = [node.target, node.key]
		"call": children = node.args
		"list": children = node.items
		"dict":
			for pair in node.pairs: children.append_array(pair)
	var depth = 1
	for child in children: depth = maxi(depth, child.get("depth", 1) + 1)
	node.depth = depth
	if depth > MAX_EXPR: _fail("This expression nests too deeply. Split it into steps.", node.line)
	return node

# Every name must be a variable in scope, or a function the script defines,
# a helper or a game function called with the right number of arguments.
func _check(program:Dictionary) -> void:
	var globals = {}
	for entry in program.vars:
		_declare(entry.name, globals, {}, program, entry.line)
		_check_expression(entry.value, globals, {}, program)
		globals[entry.name] = true
	for name in program.funcs:
		if HELPERS.has(name) or GAME.has(name) or globals.has(name): _fail("The name %s is already taken." % name, program.funcs[name].line)
		var scope = {}
		for param in program.funcs[name].params:
			_declare(param, globals, scope, program, program.funcs[name].line)
			scope[param] = true
		_check_block(program.funcs[name].body, globals, scope, program)
	for handler in program.events:
		_check_block(handler.body, globals, {}, program)

func _declare(name:String, globals:Dictionary, scope:Dictionary, program:Dictionary, line:int) -> void:
	if HELPERS.has(name) or GAME.has(name) or program.funcs.has(name) or globals.has(name) or scope.has(name):
		_fail("The name %s is already taken." % name, line)

func _check_block(body:Array, globals:Dictionary, scope:Dictionary, program:Dictionary) -> void:
	for statement in body:
		match statement.do:
			"var":
				_check_expression(statement.value, globals, scope, program)
				# A name declared again in a later branch reuses the same local.
				if not scope.has(statement.name):
					_declare(statement.name, globals, scope, program, statement.line)
					scope[statement.name] = true
			"set":
				_check_expression(statement.target, globals, scope, program)
				_check_expression(statement.value, globals, scope, program)
				var root = statement.target
				while root.is == "index": root = root.target
				if root.is != "name": _fail("Assign only to a variable or a list entry.", statement.line)
			"call":
				_check_expression(statement.call, globals, scope, program)
			"return":
				if statement.value != null: _check_expression(statement.value, globals, scope, program)
			"if":
				for branch in statement.branches:
					_check_expression(branch[0], globals, scope, program)
					_check_block(branch[1], globals, scope, program)
				_check_block(statement.else, globals, scope, program)
			"for":
				_check_expression(statement.over, globals, scope, program)
				if not scope.has(statement.name):
					_declare(statement.name, globals, scope, program, statement.line)
					scope[statement.name] = true
				_check_block(statement.body, globals, scope, program)
			"while":
				_check_expression(statement.test, globals, scope, program)
				_check_block(statement.body, globals, scope, program)

func _check_expression(node:Dictionary, globals:Dictionary, scope:Dictionary, program:Dictionary) -> void:
	match node.get("is"):
		"name":
			if not scope.has(node.name) and not globals.has(node.name):
				_fail("Unknown name %s. A script can use only its own variables, its functions, the helpers and the game functions." % node.name, node.line)
		"call":
			var arity = program.funcs[node.name].params.size() if program.funcs.has(node.name) else HELPERS.get(node.name, GAME.get(node.name, -1))
			if arity < 0:
				_fail("Unknown function %s. A script can call only its own functions, the helpers and the game functions." % node.name, node.line)
			elif node.args.size() != arity:
				_fail("%s takes %d argument%s." % [node.name, arity, "" if arity == 1 else "s"], node.line)
			program.calls[node.name] = true
			if RECORDS.has(node.name) and node.args and node.args[0].get("is") == "value" and node.args[0].value is String:
				program.refs.append([RECORDS[node.name], node.args[0].value])
			if node.name == "set_flag" and node.args.size() == 2 and not (node.args[1].get("is") == "value" and node.args[1].value is bool and not node.args[1].value):
				program.flags[node.args[0].value if node.args[0].get("is") == "value" and node.args[0].value is String else ""] = true
			if node.name == "give" and node.args.size() == 2:
				program.items[node.args[0].value if node.args[0].get("is") == "value" and node.args[0].value is String else ""] = true
			for arg in node.args: _check_expression(arg, globals, scope, program)
		"op":
			_check_expression(node.left, globals, scope, program)
			_check_expression(node.right, globals, scope, program)
		"not":
			_check_expression(node.value, globals, scope, program)
		"index":
			_check_expression(node.target, globals, scope, program)
			_check_expression(node.key, globals, scope, program)
		"list":
			for item in node.items: _check_expression(item, globals, scope, program)
		"dict":
			for pair in node.pairs:
				_check_expression(pair[0], globals, scope, program)
				_check_expression(pair[1], globals, scope, program)
