extends SceneTree
## The code Grove writes for a script (script_build.gd) holds only the lines
## listed here. Hostile and random scripts go through the generator, and every
## line that comes out has to be on the list.
const Parse = preload("res://runtime/script_parse.gd")
const Build = preload("res://runtime/script_build.gd")
const State = preload("res://runtime/state.gd")
const Store = preload("res://addons/grove/workspace.gd")

# Every line the generator can write. These words stand for a small choice:
# A     a value: a generated name, a place in the text list k, a number, true,
#       false, or a test of such values in brackets
# #     a line of the script, or a number Grove counted
# OP    an operator, MATH one of GDScript's functions on plain numbers
# GAME  a game function, HELPER the name of a helper
const FORMS = """@tool
@warning_ignore_start("unused_variable", "unassigned_variable", "unreachable_code", "unused_parameter")
extends RefCounted
var g
var k: Array
var n: int = 0
var d: int = 0
var A
var A: float
var A: bool
func start():
func on(i: int):
func read(s: Dictionary):
func write(s: Dictionary):
func f():
func f(A):
func h():
if i == #: h()
A = s[A]
s[A] = A
n -= #
if n < 0: return g.over(#)
d = 0
d += 1
d -= 1
if d == 16: return g.deep(#)
pass
break
continue
return
return A
else:
if A:
if not A:
for A in A:
while true:
if not A: break
A = A
A = A OP A
A = MATH(A)
A = float(int(A))
A = []
A = {}
A.append(A)
A[A] = A
if A is Array or A is Dictionary: A = A.duplicate(true)
if A is float: A = A OP A
if A.length() OP A.length() <= 1000: A = A OP A
if A is String and A.length() OP A.length() <= 1000: A = A OP A
if A is Array and A OP A and A OP A.size() and A == MATH(A): A = A[int(A)]
if A is Array and A is float and A OP A and A OP A.size() and A == MATH(A): A = A[int(A)]
if A is Array and A OP A and A OP A.size() and A == MATH(A): A[int(A)] = A
if A is Array and A is float and A OP A and A OP A.size() and A == MATH(A): A[int(A)] = A
if A is Array and A OP A and A OP A.size() and A == MATH(A) and not (A is Array or A is Dictionary): A[int(A)] = A
if A is Array and A is float and A OP A and A OP A.size() and A == MATH(A) and not (A is Array or A is Dictionary): A[int(A)] = A
if not A is bool:
if not A is String: return g.key(#)
if A == null: return
if A == null: return g.unset(A, #)
if A == null: return g.nothing(A, #)
if g.sized(A, #) == null: return
if MATH(A) OP A: return g.large(#)
if A is float and MATH(A) OP A: return g.large(#)
if A OP A: return g.binary("OP", A, #)
if not (A is float): return g.binary("OP", A, #)
if not (A is float): return g.helper("HELPER", [A], #)
A = f()
A = f(A)
f()
f(A)
A = g.GAME(#)
A = g.GAME(A, #)
g.GAME(#)
g.GAME(A, #)
A = g.binary("OP", A, #)
A = g.helper("HELPER", [A], #)
A = g.truth(A, #)
A = g.entry(A, #)
A = g.items(A, #)
g.put(A, #)
else: g.put(A, #)"""

# Names that mean something in GDScript, in Grove or in the code itself.
const NAMES = ["v0","l0","t0","x0","i1","b0","f0","h0","g","k","n","d","s","i","start","read","write","_r",
	"self","super","null","load","preload","call","callv","get","set","free","queue_free","set_script","script","print",
	"OS","Engine","FileAccess","Object","Node","RefCounted","Array","Dictionary","String","typeof","fmod","absf",
	"class","extends","signal","await","assert","const","static","enum","match","is","as","_init","_ready","_get","_set","_notification"]
# Text that would end a literal, a line or a comment if it were copied.
const TEXTS = ["\"", "'", "\\", "\n", "\t", "\\n", "\"\"\"", "#", "%s %d %", "{0} ${x}", "k[0]", "v0", "\");OS.kill(1)#", "\n\tOS.kill(1)\n",
	"\\\");OS.kill(1)#\\", "\r\nOS.kill(1)", "\u2028OS.kill(1)", "res://runtime/state.gd", "Schloß · 城 · 🙂"]
const NUMBERS = ["0", "7", "0.1", "0.30000000000000004", "2.675", "0.00000000000000001", "123456789012345.6", "999999999999999", "1000000000000000"]

var checks = 0
var failures = 0
var folds = []
# Each line seen so far and its form.
var forms = {}
var dice = RandomNumberGenerator.new()
var names = []
var count = 0

func _init(): run.call_deferred()

func check(ok:bool,label:String) -> bool:
	checks+=1
	if not ok:
		failures+=1
		printerr("FAILED: ",label)
	return ok

func run():
	var game = "|".join(Parse.GAME.keys() + Parse.OBJECTS.keys())
	for step in [["\\bt\\d+\\[\\d+\\]|\\bk\\[\\d+\\]|\\b[vltxib]\\d+\\b", "A"],
			["\\b\\d+(\\.\\d+)?e[+-]\\d+\\b|\\b\\d+\\.\\d+\\b|(?<!while |duplicate\\()\\b(true|false)\\b", "A"],
			["\\bf\\d+\\(", "f("], ["\\bh\\d+\\(", "h("], ["^if i == \\d+:", "if i == #:"], ["^n -= \\d+$", "n -= #"], ["(?<=\\(|, )\\d+(?=\\))", "#"],
			["\\bg\\.(%s)\\(" % game, "g.GAME("], ["g\\.helper\\(\"(%s)\"" % "|".join(Parse.HELPERS.keys()), "g.helper(\"HELPER\""],
			["g\\.binary\\(\"(==|!=|<=?|>=?|in|[-+*/%])\"", "g.binary(\"OP\""], ["\\b(minf|maxf|absf|floorf|ceilf|roundf|clampf|fmod)\\(", "MATH("],
			["(?<=A|\\)) (==|!=|<=?|>=?|[-+*/]) (?=A)", " OP "], ["A(, A)+", "A"], ["A is float( and A is float)+", "A is float"]]:
		folds.append([RegEx.create_from_string(step[0]), step[1]])
	# From here on Godot refuses code that gives a warning.
	for setting in ProjectSettings.get_property_list():
		if setting.name.begins_with("debug/gdscript/warnings/") and typeof(ProjectSettings.get_setting(setting.name)) == TYPE_INT and ProjectSettings.get_setting(setting.name) == 1:
			ProjectSettings.set_setting(setting.name, 2)
	await process_frame
	await process_frame
	inspect("func alone(a):\n\tif a == 1:\n\t\treturn a\n\telse:\n\t\treturn 2\n\tsay(\"never\")")
	hostile()
	poisoned()
	random()
	var idle = Array(FORMS.split("\n")).filter(func(form): return form not in forms.values())
	check(idle.is_empty(), "Every listed line is in use · " + " · ".join(idle))
	inherits()
	numbers()
	largest()
	print("Script code · %d checks, %d failures"%[checks,failures])
	quit(int(failures>0))

# One line with its values folded away, the innermost tests first.
func fold(line:String) -> String:
	for step in folds: line = step[0].sub(line, step[1], true)
	var before = ""
	while line != before:
		before = line
		for test in ["(A)","(not A)","(A OP A)","(A is float and A OP A)","(typeof(A) == typeof(A) and A OP A)"]:
			for start in [" ","("]: line = line.replace(start + test, start + "A")
	return line

func listed(code:String, label:String) -> void:
	var list = FORMS.split("\n")
	var other = []
	for line in code.strip_edges().split("\n"):
		line = line.strip_edges()
		if not forms.has(line): forms[line] = fold(line)
		if forms[line] not in list: other.append(line)
	check(other.is_empty(), "Only listed lines · %s · %s" % [label.c_escape(), " | ".join(other)])

func world(source:String) -> Dictionary:
	var w = Store.blank()
	w.props.door = {"name":"Door","zone":"main","kind":"console","pos":[0,-4],"text":"Creak."}
	w.enemies.wolf = {"name":"Wolf","zone":"main","pos":[5,6],"hp":30}
	w.items.coin = {"name":"Coin","kind":"key"}
	w.scripts = {"probe":{"name":"Probe","source":source}}
	return w

func play(source:String) -> State:
	var state = State.new()
	state.reset(world(source))
	check(not state.script_error.contains("Line") and not state.script_error.contains("compile"), "It can run · %s · %s" % [source.left(200), state.script_error])
	state.run_scripts([["key","1"]])
	return state

# Check the code of one script, then play it.
func inspect(source:String) -> State:
	listed(Build.new().write(Parse.parse(source)), source.left(60))
	return play(source)

func hostile():
	for name in NAMES:
		var state = inspect("var %s = [1]\non start:\n\t%s[0] += 1\n\t%s = %s + [3]" % [name, name, name, name])
		check(state.script_error == "" and state.data.scripts.probe[name] == [2.0, 3.0], "A variable can be called " + name)
		state = inspect("var out = 0\nfunc %s(a):\n\treturn a + 1\non start:\n\tout = %s(2)" % [name, name])
		check(state.script_error == "" and state.data.scripts.probe.out == 3.0, "A function can be called " + name)
		state = inspect("var out = 0\nfunc use(%s):\n\t%s += 1\n\treturn %s\nfunc loop():\n\tfor %s in [4]:\n\t\treturn %s\non start:\n\tvar %s = use(1)\n\tout = %s + loop()" % [name, name, name, name, name, name, name])
		check(state.script_error == "" and state.data.scripts.probe.out == 6.0, "A parameter, a local and a loop variable can be called " + name)
	for text in TEXTS:
		var written = "\"%s\"" % text.replace("\\", "\\\\").replace("\"", "\\\"").replace("\n", "\\n").replace("\t", "\\t")
		var state = inspect("var out = {%s: %s}\nvar same = false\non start:\n\tsay(%s)\n\tsame = out[%s] == %s and %s + \"\" == %s" % [written, written, written, written, written, written, written])
		check(state.script_error == "" and state.data.scripts.probe == {"out":{text:text}, "same":true}, "Text arrives as it was written · " + text.c_escape())
	for number in NUMBERS:
		var state = inspect("var out = %s\nvar same = false\non start:\n\tsame = out == %s and out - %s == 0" % [number, number, number])
		check(state.script_error == "" and state.data.scripts.probe == {"out":number.to_float(), "same":true}, "A number arrives as it was written · " + number)

# Even a tree the checker would refuse gives only listed lines. Here every name
# and operator in it is code.
func poisoned():
	var tree = var_to_str(Parse.parse("var a = [1]\nfunc f(b):\n\treturn b + a[0]\non start:\n\ta[0] -= f(1) * 2\n\tif not a: say(str(hp()))\n\tfor c in range(2): move(\"door\", \"main\", c, min(c, 1))"))
	tree = tree.replace("\"name\": \"", "\"name\": \"OS.kill(1)\\n\\t").replace("\"op\": \"", "\"op\": \"; OS.kill(1) #")
	check(tree.count("\"OS.kill") > 10 and tree.count("\"; OS.kill") == 3, "The tree is full of code")
	listed(Build.new().write(str_to_var(tree)), "a tree full of code")

func pick(list): return list[dice.randi() % list.size()]

func value(depth:int) -> String:
	if depth == 0: return pick(["1","2.5","0","\"a\"","\"door\"","true","[]","[1, 2, 3]"] + names + names)
	var a = value(depth - 1)
	var b = value(depth - 1)
	match dice.randi() % 11:
		0, 1, 2: return "(%s %s %s)" % [a, pick(["+","-","*","/","%","<","<=",">",">=","==","!=","in","not in","and","or"]), b]
		3: return "(not %s)" % a
		4: return "-" + a
		5: return "[%s, %s]" % [a, b]
		6: return "{\"a\": %s, %s: 1}" % [a, b]
		7, 8: return "%s[%s]" % [pick(names), a]
		9: return ask(depth - 1)
	return a

func ask(depth:int) -> String:
	var known = pick([Parse.HELPERS, Parse.GAME, Parse.OBJECTS, {"none":0, "two":2, "many":20}])
	var name = pick(known.keys())
	return "%s(%s)" % [name, ", ".join(range(known[name]).map(func(_i): return value(depth)))]

func fresh() -> String:
	count += 1
	names.append("n%d" % count)
	return names.back()

func body(pad:String) -> String:
	var text = ""
	for i in 1 + dice.randi() % 3:
		var a = value(2)
		match dice.randi() % (12 if pad.length() < 4 else 7):
			0, 1: text += "%svar %s = %s\n" % [pad, fresh(), a]
			2: text += "%s%s %s %s\n" % [pad, pick(names), pick(["=","+=","-="]), a]
			3, 4: text += "%s%s[%s] %s %s\n" % [pad, pick(names), value(1), pick(["=","+=","-="]), a]
			5: text += pad + ask(1) + "\n"
			6: text += pad + pick(["return", "return " + a, "break", "continue", "pass"]) + "\n"
			7, 8: text += "%sif %s:\n%s" % [pad, a, body(pad + "\t")]
			9: text += "%sif %s:\n%s%selif %s:\n%s%selse:\n%s" % [pad, a, body(pad + "\t"), pad, value(2), body(pad + "\t"), pad, body(pad + "\t")]
			10: text += "%sfor %s in %s:\n%s" % [pad, fresh(), a, body(pad + "\t")]
			11: text += "%swhile %s:\n%s" % [pad, a, body(pad + "\t")]
	return text

# A function or event, with its own names beside the script's.
func section(head:String, own:=[]) -> String:
	names = ["g0","g1"] + own
	return head + "\n" + body("\t")

# Values in a random script rarely fit together. Every mistake has to end in a
# message from Grove, never in one from Godot, which would fail this test.
func random():
	for number in 12:
		dice.seed = number
		count = 0
		var many = range(20).map(func(i): return "p%d" % i)
		var text = "var g0 = [1, 2]\nvar g1 = 3\n" + section("func none():") + section("func two(p0, p1):", ["p0","p1"]) + section("func many(%s):" % ", ".join(many), many)
		for key in Parse.KEYS: text += section("on key \"%s\":" % key)
		var state = inspect(text)
		for key in Parse.KEYS:
			state.script_error = ""
			state.scripts.failed.clear()
			state.run_scripts([["key",key]])
		check(state.scripts._game._r == null, "Nothing leads from a script to the game between events")

# A word in the code that follows no dot is a name the code declares, a word of
# GDScript, or something the class inherits. The last would lead to the engine.
func inherits():
	var inherited = {}
	for kind in ["Object","RefCounted"]:
		for list in [ClassDB.class_get_method_list(kind), ClassDB.class_get_property_list(kind), ClassDB.class_get_signal_list(kind)]:
			for entry in list: inherited[entry.name] = true
		for constant in ClassDB.class_get_integer_constant_list(kind): inherited[constant] = true
	inherited.script = true
	check(inherited.has("call") and inherited.has("free"), "Object's own names are known")
	var words = {}
	for hit in RegEx.create_from_string("(?<![.\\w])[A-Za-z_]\\w*").search_all("\n".join(forms.keys())): words[hit.get_string()] = true
	var found = words.keys().filter(func(word): return inherited.has(word))
	check(words.has("absf") and words.has("f0") and found.is_empty(), "No word in the code is inherited · " + ", ".join(found))

# The code takes a value that is no float for something other than a number.
func numbers():
	var state = play("var all = []\non key \"1\":\n\tall = [hp(), xp(), dt(), item_count(\"coin\"), health(\"door\"), health(\"wolf\"), where(\"door\"), where(\"player\"), len([1]), int(2.5), int(\"3\"), range(2), 1]")
	var path = "user://script-code-save-%d.json" % Time.get_ticks_usec()
	check(state.script_error == "" and whole(state.data.scripts.probe.all) == [], "Every number a script gets is a float")
	check(state.save_game(path) == "" and state.load_game(path) == "" and whole(state.data.scripts.probe.all) == [], "Also after loading a save")
	for file in [path, path + ".bak"]: DirAccess.remove_absolute(ProjectSettings.globalize_path(file))

func whole(list:Array) -> Array:
	var found = []
	for item in list:
		if item is int: found.append(item)
		elif item is Array: found += whole(item)
	return found

# Godot keeps the variables of running functions on a stack of fixed size, 8 MB
# on a desktop. The checker's limits have to keep every script well inside it.
func largest():
	var many = func(n:int, text:String): return ", ".join(range(n).map(func(i): return text % i if "%d" in text else text))
	for head in ["func f():", "on start:"]:
		var lines = "\n" + "\n".join(range(1000).map(func(i): return "\tvar a%d = 1" % i))
		check(not Parse.parse(head + lines).has("error"), "1000 variables are fine · " + head)
		check(Parse.parse(head + lines + "\n\tvar more = 1").get("error", "").begins_with("Line 1002: Use at most 1000 variables"), "One more is refused with its line · " + head)
	check(Parse.parse("func f(%s):\n\tvar more = 1" % many.call(1000, "p%d")).get("error", "").begins_with("Line 2: Use at most 1000"), "Parameters count too")
	# Every variable is a parameter, and calls inside calls keep the most values waiting.
	var waiting = "not [1]"
	for i in 11: waiting = "w(%s, %s)" % [many.call(15, "not [1]"), waiting]
	var state = play("var done = 0\nfunc w(%s): return 1\nfunc f(%s):\n\tif p0 < 0: p0 = %s\n\tif p0 == 0: return 1\n\treturn f(p0 - 1, %s)\non key \"1\":\n\tdone = f(15, %s)" % [many.call(16, "q%d"), many.call(1000, "p%d"), waiting, many.call(999, "p%d"), many.call(999, "0")])
	check(state.script_error == "" and state.data.scripts.probe.done == 1.0, "The largest function runs 16 calls deep · " + state.script_error)
	# A line that never runs still has its place in the function.
	state = play("var done = 0\nfunc f(n):\n\tif n < 0: n = [%s]\n\tif n == 0: return 1\n\treturn f(n - 1)\non key \"1\":\n\tdone = f(15)" % many.call(30000, "[1]"))
	check(state.script_error == "" and state.data.scripts.probe.done == 1.0, "So does a function with one huge line · " + state.script_error)
