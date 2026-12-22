extends SceneTree
## Grove scripts reach the game only through Grove's script functions. The
## checker rejects code that names files, the OS, the network, the editor or
## engine objects, and the running code stops scripts that run too long, nest
## too deep or keep too much data. script_build_test.gd checks that code itself.
const Parse = preload("res://runtime/script_parse.gd")
const State = preload("res://runtime/state.gd")
const Store = preload("res://addons/grove/workspace.gd")
const Explorer = preload("res://addons/grove/explorer.gd")
const Rehearsal = preload("res://addons/grove/rehearsal.gd")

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
	'var leak = "PATH" not in OS',
	'var leak = "x" not in OS.environment()',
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
	game_functions()
	object_functions()
	events()
	rehearsals()
	values()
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
	var long_script = "on start:\n"+"\tpass  # Inspect the next room in the lattice.\n".repeat(500)
	check(not Parse.parse(long_script).has("error"), "A long script can use the same language")
	var escape = Parse.parse(long_script+'\tOS.execute("rm", [])')
	check(escape.get("error","").begins_with("Line 502:"), "Check containment through the last line")
	var big = Parse.parse("var best = 1000000000000000\nvar worst = 9999999999999999")
	check(big.get("error","").begins_with("Line 2:") and big.error.contains("up to 1000000000000000"), "Rejected a number past the limit · " + str(big.get("error","accepted")))

func play(source:String, w:=Store.blank()) -> State:
	w.scripts = {"probe":{"name":"Probe","source":source}}
	var state = State.new()
	state.reset(w)
	return state

func limits():
	var w = Store.blank()
	w.scripts = {
		"probe":{"name":"Probe","source":"var count = 0\non key \"1\":\n\tset_hp(40)\n\tcount += 1\n\twhile true:\n\t\tpass"},
		"other":{"name":"Other","source":"var ticks = 0\non key \"1\":\n\tticks += 1"}
	}
	var state = State.new()
	state.reset(w)
	check(state.script_error == "", "Endless loop waits for its key")
	var error = state.run_scripts([["key","1"]])
	check(error.contains("line 5") and error.contains("steps"), "Stopped an endless loop · " + error)
	check(state.data.hp == 100 and state.data.scripts.probe.count == 0, "Undid the stopped script")
	check(state.data.scripts.other.ticks == 1, "Sibling script still ran after probe stopped")
	check(state.run_scripts([["key","1"]]) == "" and state.data.scripts.probe.count == 0 and state.data.scripts.other.ticks == 2, "Stopped script stays stopped while sibling keeps running")
	var path = "user://script-limit-save-%d.json" % Time.get_ticks_usec()
	check(state.save_game(path) == "" and state.load_game(path) == "", "Game still saves and loads after one script fails")
	for file in [path, path + ".bak"]: DirAccess.remove_absolute(ProjectSettings.globalize_path(file))
	var w2 = Store.blank()
	w2.scripts = {
		"bad_init":{"name":"BadInit","source":"var broken = 1 / 0\non start:\n\tset_hp(10)"},
		"good":{"name":"Good","source":"on start:\n\tset_flag(\"started\", true)"}
	}
	var st2 = State.new()
	st2.reset(w2)
	check(st2.scripts.failed.has("bad_init") and st2.data.flags.get("started", false) and st2.data.hp == 100, "Var init error stops only its own script")
	st2.scripts.take_errors()
	st2.scripts._id = "good"
	st2.scripts._report(2, "Unknown object")
	st2.scripts._report(2, "Unknown object")
	check(st2.scripts.reports.get("good", []).size() == 1 and st2.scripts.take_errors().size() == 1, "_report records each line issue once without stopping the script")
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

# Each game function, called from a script, reads or changes the game state.
func game_functions():
	var w = Store.blank()
	w.zones.camp = {"name":"Camp","style":"empty"}
	w.items.coin = {"name":"Coin","kind":"key"}
	w.enemies.wight = {"name":"Wight","zone":"main","pos":[6,-6]}
	var state = play("""var seen = []
on start:
	set_hp(40)
	set_flag("gate", true)
	add_xp(15)
	seen = [give("coin", 3), take("coin", 1), take("coin", 9), item_count("coin")]
	seen += [flag("gate"), defeated("wight"), hp(), xp(), zone(), dt()]
	say("Hello")
	status("Day 1")
	move_to("camp", 2, 3)
	seen += [zone()]""", w)
	var d = state.data
	check(state.script_error == "" and d.scripts.probe.seen == [true, true, false, 2.0, true, false, 40.0, 15.0, "main", 0.0, "camp"], "Read functions report the game · " + state.script_error + str(d.get("scripts")))
	check(d.hp == 40 and d.flags.gate == true and d.xp == 15 and d.inventory.coin == 2, "set_hp, set_flag, add_xp, give and take change the game")
	check(state.scripts.take_messages() == ["Hello"] and d.script_status == "Day 1", "say and status reach the HUD")
	check(d.zone == "camp" and d.pos == [2.0, 3.0] and state.scripts.moved, "move_to moves the player")
	var covered = ["hp","xp","zone","dt","flag","item_count","defeated","set_hp","set_flag","give","take","add_xp","move_to","say","status"]
	check(covered.size() == Parse.GAME.size() and Parse.GAME.has_all(covered), "Every game function is covered above")

# Three things a script can name, one of each kind.
func things() -> Dictionary:
	var w = Store.blank()
	w.zones.camp = {"name":"Camp","style":"empty"}
	w.props.door = {"name":"Door","zone":"main","kind":"wall","pos":[0,-4]}
	w.actors.ilo = {"name":"Ilo","zone":"main","pos":[2,4]}
	w.enemies.wolf = {"name":"Wolf","zone":"main","pos":[5,6],"hp":30}
	return w

# The rest of a call after its ID.
const REST = {"where":"","health":"","move":", \"camp\", 1, 1","turn":", 90","show":"","hide":"","set_color":", \"#112233\"","damage":", 1","heal":", 1","spawn":", \"camp\", 1, 1"}

func object_functions():
	check(REST.size() == Parse.OBJECTS.size() and Parse.OBJECTS.has_all(REST.keys()), "Every object function is covered below")
	# None of these is the ID of a thing, so nothing happens and the line says why.
	var odd = ["\"\"", "\".\"", "\"actors\"", "\"actors.\"", "\"items.door\"", "\"actors.door\"", "\"door.pos\"", "\"world\"", "\"data\"", "\"self\"", "\"probe\"", "\"OS\"", "\"Engine\"",
		"\"get_tree\"", "\"/root\"", "\"../..\"", "\"res://project.godot\"", "\"user://save.json\"", "\"/etc/passwd\"", "\"Door\"", "\" door\"", "\"door\\n\"", "7", "-1", "1.5", "true", "[]", "[\"door\"]", "{}", "{\"id\": \"door\"}"]
	for name in REST:
		var untouched = play("var seen = 0\non start:\n\tseen = 1", things())
		for id in odd + ([] if name == "where" else ["\"player\""]):
			var state = play("var seen = 0\non start:\n\t%s(%s%s)\n\tseen = 1" % [name, id, REST[name]], things())
			check(state.script_error == "" and state.data == untouched.data and ["actors","enemies","props"].all(func(table): return state.world[table] == state.authored[table]) and state.scripts.reports.get("probe",[]).size() == 1 and state.scripts.reports.probe[0].begins_with("scripts.probe line 3: No object, character or enemy has the ID "), "%s(%s) reaches nothing · %s" % [name, id, state.scripts.reports])
	# Wrong values after the ID either count as a value or are reported. The
	# session stays one that can be saved, made of plain values.
	var wrong = ["\"\"", "\"left\"", "\"res://icon.svg\"", "\"#12\"", "true", "[]", "[1, 2]", "{}", "-5", "0.5", "1000000000000000", "-1000000000000000", "where(\"door\")", "spawn(\"door\", \"camp\", 0, 0)"]
	for name in REST:
		var right = REST[name].split(", ").slice(1)
		for i in right.size():
			for value in wrong:
				for id in ["door", "ilo", "wolf"]:
					var args = right.duplicate()
					args[i] = value
					var call = "%s(\"%s\", %s)" % [name, id, ", ".join(args)]
					var state = play("var seen = 0\non start:\n\tseen = 1\n\t%s" % call, things())
					var error = state.script_error
					state.script_error = ""
					check((error == "" or error.begins_with("scripts.probe line 4: ")) and state._valid_data(state.data) and plain(state.data) and plain(state.world), "%s is contained · %s" % [call, error])
	# What a script gets back is plain too, for every kind of thing.
	for name in REST:
		for id in ["door", "ilo", "wolf"]:
			var state = play("var got = 0\non start:\n\tgot = [%s(\"%s\"%s)]" % [name, id, REST[name]], things())
			var kind = {"where":TYPE_ARRAY,"health":TYPE_FLOAT,"spawn":TYPE_STRING}.get(name)
			if kind == null: check(state.script_error.ends_with(name + " returns no value."), "%s gives a script nothing · %s" % [name, state.script_error])
			else: check(state.script_error == "" and typeof(state.data.scripts.probe.got[0]) == kind and state.scripts.valid(state.data.scripts), "%s(\"%s\") gives plain values · %s" % [name, id, state.script_error])
		# The step limit ends a loop around each of them and undoes the event.
		var state = play("on key \"1\":\n\twhile true:\n\t\t%s(\"wolf\"%s)" % [name, REST[name]], things())
		var before = state.data.duplicate(true)
		state.run_scripts([["key","1"]])
		check(state.script_error.contains("steps in one event") and state.data == before and state.world.enemies.size() == 1, "An endless loop of %s stops and is undone · %s" % [name, state.script_error])

# Only numbers, text, booleans, lists and dictionaries, all the way down.
func plain(value) -> bool:
	if value is Dictionary: return value.keys().all(plain) and value.values().all(plain)
	if value is Array: return value.all(plain)
	return value is String or value is StringName or value is float or value is int or value is bool

func events():
	var w = Store.blank()
	w.props.altar = {"name":"Altar","zone":"main","kind":"console","pos":[0,3]}
	var state = play("on use altar:\n\tset_hp(55)", w)
	var error = state.interact("altar")
	check(error == "" and state.data.hp == 55, "Using a plain prop runs its on use handler · " + error)
	state = play("var falls = 0\non key \"1\":\n\tset_hp(0)\non key \"2\":\n\tset_hp(0)\non fall:\n\tfalls += 1\n\tif falls == 1:\n\t\tset_hp(30)\n\telse:\n\t\tset_hp(0)")
	state.run_scripts([["key","1"]])
	check(state.data.hp == 30 and state.data.scripts.probe.falls == 1, "set_hp(0) runs on fall, which can bring the player back")
	state.run_scripts([["key","2"]])
	check(state.script_error == "" and state.data.hp == 0 and state.data.scripts.probe.falls == 2, "set_hp(0) inside on fall does not run on fall again")
	w = Store.blank()
	w.zones.camp = {"name":"Camp","style":"empty"}
	w.goals = {"trip":{"name":"Trip","steps":[{"on":"enter","target":"camp","label":"Arrive"}],"effects":{"flags":{"arrived":true}}}}
	state = play("var greeted = false\non key \"1\":\n\tmove_to(\"camp\", 0, 0)\non enter camp:\n\tgreeted = true", w)
	state.run_scripts([["key","1"]])
	check(state.data.zone == "camp" and state.data.goals.trip == 1 and state.data.flags.get("arrived", false) and state.data.scripts.probe.greeted, "move_to into another zone runs goal steps and on enter")
	state = play("on key \"1\":\n\tmove_to(\"camp\", 0, 0)\non enter camp:\n\tmove_to(\"main\", 0, 0)\non enter main:\n\tmove_to(\"camp\", 0, 0)", w)
	error = state.run_scripts([["key","1"]])
	check(error.contains("steps") and state.data.zone == "main", "Moves that bounce between zones stop at the step limit · " + error)
	state = play("var count = 0\non key \"1\":\n\tcount += 1")
	var snapshot = state.data
	state.data = snapshot.duplicate()
	state.run_scripts([["key","1"]])
	check(state.data.scripts.probe.count == 1 and snapshot.scripts.probe.count == 0, "A handler leaves an earlier snapshot's variables alone")
	w = Store.blank()
	w.actors.guard = {"name":"Guard","zone":"main","pos":[2,0]}
	w.props.bell = {"name":"Bell","zone":"main","kind":"console","pos":[0,3]}
	w.goals = {"talk":{"name":"Talk","steps":[{"on":"talk","target":"guard","label":"Talk"}]},
		"ring":{"name":"Ring","steps":[{"on":"interact","target":"bell","label":"Ring"}]}}
	w.scripts = {"probe":{"name":"Probe","source":"var names = []\non talk guard:\n\tsay(names[0])"}}
	var report = Explorer.explore(w)
	check(report.paths.has("goal.ring") and not report.paths.has("goal.talk"), "A script error fails only its own route · " + str(report.lines))

func rehearsals():
	var w = Store.blank()
	w.props.lever = {"name":"Lever","zone":"main","kind":"console","pos":[0,3]}
	w.actors.guard = {"name":"Guard","zone":"main","pos":[2,0],"dialogue":"hail"}
	w.zones.camp = {"name":"Camp","style":"empty"}
	w.dialogue.hail = {"speaker":"guard","text":"Halt.","choices":[{"label":"Go","next":"bye"}]}
	w.dialogue.bye = {"speaker":"guard","text":"Bye.","choices":[]}
	for entry in [["on use lever:","Use props.lever"],["on use lever:","Expect unlocked props.lever"],["on talk guard:","Talk to actors.guard"],["on start:","Expect zone zones.main"]]:
		w.scripts = {"probe":{"name":"Probe","source":"var xs = []\n%s\n\tsay(xs[0])" % entry[0]}}
		var result = Rehearsal.run("Rehearse failing\n" + entry[1], w)
		check(result.get("passed") == false and "scripts.probe line 3" in result.get("summary", ""), "%s fails when a script fails · %s" % [entry[1], result])
	w.scripts = {"probe":{"name":"Probe","source":"var uses = 0\non use lever:\n\tuses += 1"}}
	var good = Rehearsal.run("Rehearse working\nExpect unlocked props.lever\nUse props.lever\nTalk to actors.guard\nChoose 1", w)
	check(good.get("passed") == true, "Working scripts pass · " + str(good))
	var route = [{"kind":"prop","id":"lever"}]
	check(Explorer.replay(w, route).error == "", "Replay a working script")
	w.scripts.probe.source = "var xs = []\non use lever:\n\tsay(xs[0])"
	check("scripts.probe line 3" in Explorer.replay(w, route).error, "Replay reports a failing script")

# Values are only numbers, booleans, text, lists and dictionaries, and only
# declared variables reach a save.
func values():
	var state = play("var seen = [\"a\"]\nvar found = []\non start:\n\tif \"b\" not in seen:\n\t\tfound = [\"b\" not in seen, \"a\" not in seen, \"k\" not in {\"k\": 1}, not \"a\" in seen]")
	check(state.script_error == "" and state.data.scripts.probe.found == [true, false, false, false], "x not in y means not (x in y) · " + state.script_error + str(state.data.scripts.probe))
	var w = Store.blank()
	w.items.coin = {"name":"Coin","kind":"key"}
	state = play("var counts = [0, 0, 0, 0]\nvar picks = 0\nfunc pick():\n\tgive(\"coin\", 1)\n\tpicks += 1\n\treturn picks\non start:\n\tcounts[pick()] += 5", w)
	var probe = state.data.scripts.probe
	check(state.script_error == "" and probe.picks == 1 and probe.counts == [0.0, 5.0, 0.0, 0.0] and state.data.inventory.coin == 1, "+= on an entry runs its key once and changes the entry it read · " + state.script_error + str(probe) + str(state.data.inventory))
	state = play("func first():\n\tpass\non start:\n\tvar x = first()")
	check(state.script_error.contains("line 4: first returns no value"), "Using a function without a result stops · " + state.script_error)
	state = play("on start:\n\tvar x = say(\"hi\")")
	check(state.script_error.contains("say returns no value"), "Using a game function without a result stops · " + state.script_error)
	state = play("var n = 0\non start:\n\tif n > 0:\n\t\tvar msg = \"x\"\n\telse:\n\t\tmsg = \"y\"\n\t\tn = 1")
	check(state.script_error == "" and state.data.scripts.probe == {"n":1.0} and state._valid_data(state.data), "A name set without var stays local and the game still saves · " + str(state.data.scripts))
	var source = "var party = {\"Mara\": true, \"Ilo\": true, \"Bren\": true}\nvar order = []\non key \"1\":\n\torder = []\n\tfor name in party:\n\t\torder += [name]"
	state = play(source)
	var path = "user://script-order-%d.json" % Time.get_ticks_usec()
	check(state.save_game(path) == "", "Save a dictionary")
	var loaded = play(source)
	check(loaded.load_game(path) == "", "Load the dictionary")
	state.run_scripts([["key","1"]])
	loaded.run_scripts([["key","1"]])
	check(state.data.scripts.probe.order == ["Bren", "Ilo", "Mara"] and loaded.data.scripts.probe.order == state.data.scripts.probe.order, "A dictionary loop walks sorted keys before and after a load · " + str(loaded.data.scripts.probe.order))
	for file in [path, path + ".bak"]: DirAccess.remove_absolute(ProjectSettings.globalize_path(file))

func world_checks():
	var w = Store.blank()
	w.scripts = {"thief":{"name":"Thief","source":"on start:\n\tOS.execute(\"rm\", [])"}}
	var verdict = Store.verify(w)
	check(verdict.get("error","").contains("scripts.thief.source Line 2"), "The world check rejects an escaping script · " + str(verdict.get("error","")))
	w.scripts = {"door":{"name":"Door","source":"on use missing_lever:\n\tsay(\"Click\")"}}
	check(Store.verify(w).has("world"),"Keep handler with missing target")
	w.scripts = {"healer":{"name":"Healer","source":"on start:\n\tgive(\"healing_potion\", 1)\n\tif defeated(\"ghost\"):\n\t\tmove_to(\"crypt\", 0, 0)"}}
	var error = Store.verify(w).get("error","")
	check(error.is_empty(),"Keep missing references in contained scripts")
	var partial=play(w.scripts.healer.source+"\n\tmove_to(\"crypt\",0,0)\n\tstatus(\"continued\")")
	check(not partial.script_error and partial.data.script_status=="continued","Missing references do not stop the handler")
	var plan = {"ops":[{"op":"put","table":"scripts","id":"clock","value":{"name":"Clock","source":"on start:\n\tstatus(\"Day 1\")"}}]}
	var applied = Store.apply(Store.blank(), plan)
	check(applied.has("world") and applied.world.scripts.clock.name == "Clock", "A put adds the scripts table")
	var state = State.new()
	state.reset(applied.world)
	check(state.data.script_status == "Day 1", "Ran on start")

# The source of the script engine never gains a way from a script name to
# Godot's own classes. One place in it compiles, and only what Grove wrote.
func tripwire():
	const FORBIDDEN = [".call(", "callv", "Expression", "load(", "str_to_var", "bytes_to_var", "GDScript.", "ClassDB",
		"Engine", "OS.", "FileAccess", "DirAccess", "HTTP", "get_tree", "get_node", "Callable", "instantiate", "JavaScript",
		"ResourceLoader", "set_script", ".set(", "emit_signal", "connect(", "Object", "Node", "source_code"]
	const COMPILE = ["var code = GDScript.new()", "code.source_code = writer.write(program)", "if code.reload() != OK: return null"]
	const FILES = ["res://runtime/script_parse.gd", "res://runtime/script_scan.gd", "res://runtime/script_build.gd", "res://runtime/script_run.gd",
		"res://runtime/script_helpers.gd", "res://runtime/script_game.gd", "res://runtime/script_objects.gd"]
	const ALLOWED = ["res://runtime/settings.gd"] + FILES
	for path in FILES:
		var source = FileAccess.get_file_as_string(path)
		if path == "res://runtime/script_build.gd":
			for line in COMPILE:
				check(source.count(line) == 1, "Compiles in one place · " + line)
				source = source.replace(line, "")
		var lines = source.split("\n")
		var found = []
		for i in lines.size():
			var code = lines[i].get_slice("#", 0)
			for allowed in ALLOWED: code = code.replace('preload("%s")' % allowed, "")
			for word in FORBIDDEN:
				if code.contains(word): found.append("%d %s" % [i+1, word])
		check(found.is_empty(), path.get_file() + " names no engine API · " + ", ".join(found))
