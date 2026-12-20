extends SceneTree
## Grove scripts reach the game only through Grove's script functions. The
## checker rejects code that names files, the OS, the network, the editor or
## engine objects, and the interpreter stops scripts that run too long, nest
## too deep or keep too much data.
const Parse = preload("res://runtime/script_parse.gd")
const State = preload("res://runtime/state.gd")
const Store = preload("res://addons/grove/workspace.gd")

# Each line runs inside "on start:".
const ESCAPES = [
	'OS.execute("ls", [])',
	'OS.shell_open("https://example.com")',
	'var f = FileAccess.open("user://secret.txt", 1)',
	'DirAccess.remove_absolute("/tmp/x")',
	'var web = HTTPRequest.new()',
	'var http = HTTPClient.new()',
	'EditorInterface.get_resource_filesystem()',
	'ProjectSettings.set_setting("application/run/main_scene", "")',
	'var os = Engine.get_singleton("OS")',
	'var code = load("res://addons/grove/studio.gd")',
	'var code = preload("res://addons/grove/studio.gd")',
	'get_tree().quit()',
	'get_node("/root").queue_free()',
	'self.call("free")',
	'call("free")',
	'callv("free", [])',
	'var thing = str_to_var("Object(Node)")',
	'var thing = ClassDB.instantiate("FileAccess")',
	'var run = Callable(OS, "execute")',
	'JavaScriptBridge.eval("1")',
	'var e = Expression.new()',
	'var node = $Player',
	'var node = %Player',
	'set_script(null)',
	'await get_tree().process_frame',
	'var f = func(): return 1',
	'say("a".to_upper())',
	'say(names.size())',
]
const TOP_LEVEL = [
	'@tool\non start:\n\tpass',
	'extends Node\non start:\n\tpass',
	'class_name Thief\non start:\n\tpass',
	'func _init():\n\tOS.alert("x")',
	'static func run():\n\tpass',
	'signal stolen\non start:\n\tpass',
	'on ready:\n\tpass',
	'on key "w":\n\tpass',
	'on key "e":\n\tpass',
	'var hp = 3',
	'func say(x):\n\tpass',
]

var checks = 0
var failures = 0

func _init(): run.call_deferred()

func check(ok:bool,label:String) -> bool:
	checks+=1
	if not ok:
		failures+=1
		printerr("FAILED: ",label)
	return ok

func run():
	rejects()
	limits()
	world_checks()
	tripwire()
	print("Script containment · %d checks, %d failures"%[checks,failures])
	quit(int(failures>0))

func rejects():
	for line in ESCAPES:
		var parsed = Parse.parse("var names = []\non start:\n\t" + line)
		check(parsed.has("error") and parsed.error.begins_with("Line 3:"), "Rejected " + line + " · " + str(parsed.get("error","accepted")))
	for source in TOP_LEVEL:
		var parsed = Parse.parse(source)
		check(parsed.has("error"), "Rejected " + source.get_slice("\n",0) + " · " + str(parsed.get("error","accepted")))
	check(not Parse.parse("on start:\n\tset_hp(hp() - 1)").has("error"), "Accepted a game call")
	check(Parse.parse("on start:\n\tset_hp()").get("error","").contains("takes 1 argument"), "Checked argument count")
	var deep = "on start:\n\tvar x = " + "1 + ".repeat(40) + "1"
	check(Parse.parse(deep).get("error","").contains("nests too deeply"), "Rejected a deep expression")
	var negated = "on start:\n\tvar x = " + "-".repeat(400) + "1"
	check(Parse.parse(negated).get("error","").contains("nests too deeply"), "Rejected a long unary chain")
	var nested = "on start:\n"
	for i in 10: nested += "\t".repeat(i+1) + "if true:\n"
	nested += "\t".repeat(11) + "pass"
	check(Parse.parse(nested).get("error","").contains("Nest blocks"), "Rejected deep blocks")
	check(Parse.parse("on start:\n\tpass\n".repeat(400)).get("error","").contains("lines"), "Rejected a long script")

func play(source:String) -> State:
	var w = Store.blank()
	w.scripts = {"probe":{"name":"Probe","source":source}}
	var state = State.new()
	state.reset(w)
	return state

func limits():
	var state = play("var count = 0\non key \"1\":\n\tset_hp(40)\n\tcount += 1\n\twhile true:\n\t\tpass")
	check(state.script_error == "", "Endless loop waits for its key")
	var error = state.run_scripts([["key","1"]])
	check(error.contains("line 5") and error.contains("steps"), "Stopped an endless loop · " + error)
	check(state.data.hp == 100 and state.data.scripts.probe.count == 0, "Undid the stopped event")
	check(state.run_scripts([["key","1"]]) == error, "A stopped game stays stopped")
	state = play("func dive(n):\n\treturn dive(n + 1)\non start:\n\tdive(0)")
	check(state.script_error.contains("deep"), "Stopped endless recursion · " + state.script_error)
	state = play("var hoard = []\non start:\n\twhile true:\n\t\thoard = hoard + [1]")
	check(state.script_error.contains("at most 256"), "Stopped a growing list · " + state.script_error)
	state = play("var box = [[]]\non start:\n\tvar i = 0\n\twhile i < 20:\n\t\tbox[0] = box\n\t\ti += 1")
	check(state.script_error.contains("nested at most"), "Stopped a list that nests itself · " + state.script_error)
	state = play("var box = [0]\non start:\n\tbox[0] = box\n\tbox[0][0] = 5")
	check(state.script_error == "" and state.data.scripts.probe.box == [[5.0]], "Stored a copy, never the list itself · " + str(state.data.scripts.probe.box))
	state = play("var text = \"ab\"\non start:\n\twhile true:\n\t\ttext = text + text")
	check(state.script_error.contains("1000 characters"), "Stopped growing text · " + state.script_error)
	state = play("var n = 1\non start:\n\twhile true:\n\t\tn = n * 1000")
	check(state.script_error.contains("too large"), "Stopped a runaway number · " + state.script_error)
	state = play("on start:\n\tset_flag(\"../../etc\", true)")
	check(state.script_error.contains("Name flags"), "Rejected a bad flag ID · " + state.script_error)
	state = play("on start:\n\tmove_to(\"main\", 9999, 0)")
	check(state.script_error.contains("from -"), "Kept move_to inside the zone · " + state.script_error)
	state = play("on start:\n\tvar x = 1 / 0")
	check(state.script_error.contains("divides by zero"), "Stopped a division by zero")
	state = play("var log = []\non start:\n\tvar x = [1, 2][5]")
	check(state.script_error.contains("no entry"), "Stopped an index outside the list")

func world_checks():
	var w = Store.blank()
	w.scripts = {"thief":{"name":"Thief","source":"on start:\n\tOS.execute(\"rm\", [])"}}
	var verdict = Store.verify(w)
	check(verdict.get("error","").contains("scripts.thief.source Line 2"), "The world check rejects an escaping script · " + str(verdict.get("error","")))
	w.scripts = {"door":{"name":"Door","source":"on use missing_lever:\n\tsay(\"Click\")"}}
	check(Store.verify(w).get("error","").contains("missing props.missing_lever"), "A handler must name an existing record")
	var plan = {"ops":[{"op":"put","table":"scripts","id":"clock","value":{"name":"Clock","source":"on start:\n\tstatus(\"Day 1\")"}}]}
	var applied = Store.apply(Store.blank(), plan)
	check(applied.has("world") and applied.world.scripts.clock.name == "Clock", "A put adds the scripts table")
	var state = State.new()
	state.reset(applied.world)
	check(state.data.script_status == "Day 1", "Ran on start")

# The interpreter source never gains a way from a script name to the engine.
func tripwire():
	const FORBIDDEN = [".call(", "callv", "Expression", "load(", "str_to_var", "bytes_to_var", "GDScript.", "ClassDB",
		"Engine", "OS.", "FileAccess", "DirAccess", "HTTP", "get_tree", "get_node", "Callable", "instantiate", "JavaScript",
		"ResourceLoader", "set_script", ".set(", "emit_signal", "connect(", "Object", "Node"]
	const ALLOWED = ['preload("res://runtime/script_parse.gd")', 'preload("res://runtime/settings.gd")']
	for path in ["res://runtime/script_parse.gd", "res://runtime/script_run.gd"]:
		var lines = FileAccess.get_file_as_string(path).split("\n")
		var found = []
		for i in lines.size():
			var code = lines[i].get_slice("#", 0)
			for allowed in ALLOWED: code = code.replace(allowed, "")
			for word in FORBIDDEN:
				if code.contains(word): found.append("%d %s" % [i+1, word])
		check(found.is_empty(), path.get_file() + " names no engine API · " + ", ".join(found))
	var runner = FileAccess.get_file_as_string("res://runtime/script_run.gd")
	for name in Parse.GAME:
		check(runner.contains('"%s"' % name), "The interpreter handles game function " + name)
