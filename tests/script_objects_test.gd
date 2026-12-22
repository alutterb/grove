extends SceneTree
## A Grove script can act on any object, character or enemy by its ID: read
## its place and health, move, turn, hide, show, recolour, damage and heal it,
## and spawn copies. The changes belong to the play session. They never reach
## the game being edited, and they go into saves.
const Parse = preload("res://runtime/script_parse.gd")
const State = preload("res://runtime/state.gd")
const Objects = preload("res://runtime/script_objects.gd")
const Simulation = preload("res://runtime/simulation.gd")
const Migration = preload("res://runtime/migration.gd")
const Store = preload("res://addons/grove/workspace.gd")
const Explorer = preload("res://addons/grove/explorer.gd")
const Graph = preload("res://addons/grove/graph.gd")
const Feedback = preload("res://addons/grove/model_feedback.gd")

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
	names()
	words()
	reads()
	places()
	looks()
	health()
	copies()
	defeats()
	problems()
	undo()
	alone()
	saves()
	damaged()
	residents()
	witnesses()
	floors()
	revisions()
	routes()
	wander()
	print("Script objects · %d checks, %d failures"%[checks,failures])
	quit(int(failures>0))

# A door, a friend and a wolf, in two zones.
func valley() -> Dictionary:
	var w = Store.blank()
	w.zones.cave = {"name":"Cave","style":"empty"}
	w.items.pelt = {"name":"Pelt","kind":"key"}
	w.props.door = {"name":"Door","zone":"main","kind":"wall","pos":[0,-4],"color":"#884422"}
	w.actors.ilo = {"name":"Ilo","zone":"main","pos":[2,4],"color":"#3366aa"}
	w.enemies.wolf = {"name":"Wolf","zone":"cave","pos":[5,6],"hp":30,"drops":{"pelt":1}}
	return w

func play(source:String, w:=valley()) -> State:
	w.scripts = {"probe":{"name":"Probe","source":source}}
	var state = State.new()
	state.reset(w)
	return state

func kept(state:State) -> Dictionary:
	return state.data.scripts.probe

func names():
	var arity = {"where":1,"health":1,"move":4,"turn":2,"show":1,"hide":1,"set_color":2,"damage":2,"heal":2,"spawn":4}
	check(Parse.OBJECTS == arity, "The object functions and their arguments")
	var state = play("var health = 7\nvar seen = []\nfunc heal(n):\n\treturn n + 1\nfunc spawn():\n\treturn \"mine\"\non start:\n\tvar move = 3\n\tseen = [heal(1), spawn(), health, move, health(\"wolf\")]")
	check(state.script_error == "" and kept(state).seen == [2.0, "mine", 7.0, 3.0, 30.0], "A script's own names win over the object functions · " + state.script_error)
	check(Parse.parse("on start:\n\thide()").get("error","").contains("hide takes 1 argument"), "Checked argument count")

# What the model is told, what the review shows and what a rename can find.
func words():
	for name in Parse.OBJECTS:
		var args = {"where":"id","health":"id","move":"id, zone_id, x, z","turn":"id, degrees","show":"id","hide":"id","set_color":"id, \"#rrggbb\"","damage":"id, n","heal":"id, n","spawn":"id, zone_id, x, z"}[name]
		check("%s(%s)" % [name, args] in Parse.GUIDE, "The guide explains " + name)
		var call = "%s(\"door\"%s)" % [name, {1:"",2:", 1",4:", \"cave\", 1, 1"}[Parse.OBJECTS[name]]]
		var program = Parse.parse("on key \"1\":\n\t" + call)
		check(Parse.summary(program).changes.size() == int(name not in ["where","health"]), "The review says what %s changes · %s" % [name, Parse.summary(program).changes])
		for table in ["actors","enemies","props"]: check([table, "door"] in program.refs, "%s is a use of the thing it names" % call)
		check((["zones", "cave"] in program.refs) == (name in ["move","spawn"]), "%s is a use of its zone" % call)
		check(Parse.summary(Parse.parse("func %s(a):\n\tpass\non key \"1\":\n\t%s(1)" % [name, name])).changes.is_empty(), "A script's own %s changes nothing" % name)
	check("hidden or defeated" in Parse.GUIDE, "The guide says what can be copied")
	check(["enemies", "wolf"] in Parse.parse("on start:\n\thide(\"enemies.wolf\")").refs, "An ID with its table is a use too")
	var w = valley()
	w.scripts = {"probe":{"name":"Probe","source":"on start:\n\thide(\"wolf\")\n\tmove(\"door\", \"cave\", 1, 1)"}}
	for use in [["enemies","wolf"],["props","door"],["zones","cave"]]: check("scripts.probe.source" in Graph.references(w, use[0], use[1]), "The script is listed where %s is used" % use[1])

func reads():
	var w = valley()
	w.props.gate = {"name":"Gate","zone":"cave","kind":"wall","pos":[1,1],"hp":250}
	var state = play("var seen = []\non start:\n\tseen = [where(\"door\"), where(\"ilo\"), where(\"wolf\"), where(\"player\")]\n\tseen += [health(\"door\"), health(\"ilo\"), health(\"wolf\"), health(\"gate\")]", w)
	var pos = w.spawn
	check(state.script_error == "" and kept(state).seen == [["main",0.0,-4.0], ["main",2.0,4.0], ["cave",5.0,6.0], ["main",float(pos[0]),float(pos[1])], 100.0, 100.0, 30.0, 250.0], "where and health read all three kinds and the player · " + state.script_error + str(kept(state)))

func places():
	var w = valley()
	var before = Store.encode(w)
	var state = play("var seen = []\non start:\n\tmove(\"ilo\", \"cave\", 1, 2)\n\tturn(\"door\", 90)\n\tmove(\"door\", \"main\", 9999, -3)\n\tseen = [where(\"ilo\"), where(\"door\")]", w)
	w.erase("scripts")
	check(Store.encode(w) == before, "The game being edited stays as it was")
	check(state.script_error == "" and kept(state).seen == [["cave",1.0,2.0], ["main",45.0,-3.0]], "move puts things in a zone, at most at its edge · " + state.script_error + str(kept(state)))
	check(state.world.props.door.yaw == 90 and state.world.props.door.name == "Door", "turn sets the direction")
	check(state.talk_to("ilo") == "That person is somewhere else.", "A character who moved away cannot be talked to")
	state.data.zone = "cave"
	check(state.talk_to("ilo") == "", "They can be talked to where they are now")

func looks():
	var w = valley()
	w.props.door.text = "A heavy door."
	w.props.urn = {"name":"Urn","zone":"main","kind":"box","pos":[3,3],"finish":{"pattern":"copper","seed":4}}
	w.enemies.wolf.zone = "main"
	var state = play("on key \"1\":\n\thide(\"door\")\n\thide(\"ilo\")\n\thide(\"wolf\")\non key \"2\":\n\tshow(\"door\")\n\tshow(\"ilo\")\n\tshow(\"wolf\")\non start:\n\tset_color(\"door\", \"#112233\")\n\tset_color(\"ilo\", \"red\")\n\tset_color(\"urn\", \"#445566\")", w)
	check(state.world.props.door.color == "#112233" and state.world.actors.ilo.color == "#ff4943", "set_color takes a hex colour or a colour name · " + state.script_error)
	check(state.world.props.urn.finish == {"pattern":"copper","seed":4,"tint":"#445566"} and w.props.urn.finish.size() == 2, "A finish takes the new colour as its tint")
	for name in ["gray", "Dark Red"]:
		var named = play("on start:\n\tfor id in [\"door\", \"ilo\", \"wolf\", \"urn\"]:\n\t\tset_color(id, \"%s\")" % name, w)
		var hex = "#" + Color(name).to_html(false)
		var found = [named.world.props.door.get("color"), named.world.actors.ilo.color, named.world.enemies.wolf.get("color"), named.world.props.urn.finish.get("tint")]
		check(found == [hex, hex, hex, hex] and Objects.valid(named, named.data.objects), "set_color takes %s, as a record does · %s %s" % [name, found, named.script_error])
	check(state.interact("door") == "" and state.talk_to("ilo") == "" and state.attack("wolf",1) == "", "Shown things answer")
	state.run_scripts([["key","1"]])
	check(state.interact("door") == "That object is somewhere else." and state.talk_to("ilo") == "That person is somewhere else." and state.attack("wolf",1) == "No target.", "Hidden things cannot be used, talked to or attacked")
	state.run_scripts([["key","2"]])
	check(state.interact("door") == "" and state.talk_to("ilo") == "" and state.attack("wolf",1) == "", "show brings them back")

func health():
	var state = play("var seen = []\non start:\n\tdamage(\"ilo\", 30)\n\tseen += [health(\"ilo\")]\n\theal(\"ilo\", 12.4)\n\tseen += [health(\"ilo\")]\n\theal(\"ilo\", 500)\n\tseen += [health(\"ilo\")]\n\tdamage(\"door\", 500)\n\tseen += [health(\"door\")]\n\tdamage(\"wolf\", 11)\n\theal(\"wolf\", 1)\n\tseen += [health(\"wolf\")]")
	var sturdy = valley()
	sturdy.actors.ilo.hp = 60
	sturdy.props.door.hp = 20
	check(state.Playable.ignored(sturdy).is_empty(), "Grove does not call hp on an object or a character ignored · " + str(state.Playable.ignored(sturdy)))
	check(state.script_error == "" and kept(state).seen == [70.0, 82.0, 100.0, 0.0, 20.0], "damage and heal stay between 0 and full health · " + state.script_error + str(kept(state)))
	check(state.data.enemy_hp.wolf == 20 and state.interact("door") != "That object is somewhere else.", "Enemies use the health the player fights, and an object at 0 stays")

func copies():
	var early = play("var pup = spawn(\"wolf\", \"main\", 1, 2)\nvar seen = []\non start:\n\tseen = where(pup)")
	check(early.script_error == "" and kept(early).seen == ["main",1.0,2.0] and early.data.enemy_hp.size() == 2, "A variable can start as a new copy · " + early.script_error)
	var state = play("""var first = ""
var second = ""
var seen = []
on start:
	set_color("wolf", "#101010")
	damage("wolf", 25)
	first = spawn("wolf", "main", 3, 4)
	second = spawn(first, "cave", 1, 1)
	damage(first, 10)
	move(second, "main", 8, 8)
	turn(second, 45)
	seen = [where(first), where(second), health("wolf"), health(first), health(second), defeated(first)]
	var friend = spawn("ilo", "cave", 0, 0)
	hide(friend)
	set_color(friend, "#ffffff")
	var wall = spawn("door", "main", 4, 4)
	damage(wall, 60)
	seen += [health(friend), health(wall), health("door"), where(friend)]""")
	var ids = [kept(state).first, kept(state).second]
	check(state.script_error == "" and ids[0] is String and ids[0] != ids[1] and "wolf" not in ids, "Every copy has its own ID · " + state.script_error + str(ids))
	check(kept(state).seen == [["main",3.0,4.0], ["main",8.0,8.0], 5.0, 20.0, 30.0, false, 100.0, 40.0, 100.0, ["cave",0.0,0.0]], "Every function works on a copy, and its health is its own · " + str(kept(state).seen))
	check(state.world.enemies[ids[0]].name == "Wolf" and state.world.enemies[ids[0]].color == "#101010" and state.world.enemies[ids[1]].yaw == 45, "A copy looks like its original did")
	check(state.attack(ids[0],5) == "" and state.data.enemy_hp[ids[0]] == 15, "The player can fight a copy")
	state = play("var made = []\non start:\n\thide(\"ilo\")\n\tdamage(\"wolf\", 999)\n\tmade = [spawn(\"ilo\", \"main\", 1, 1), spawn(\"wolf\", \"main\", 2, 2)]")
	check(state.talk_to("ilo") != "" and state.talk_to(kept(state).made[0]) == "" and state.data.dead.has("wolf") and state.data.enemy_hp[kept(state).made[1]] == 30 and state.attack(kept(state).made[1],5) == "", "A copy of a hidden character shows, and one of a defeated enemy is alive · " + state.script_error)

func defeats():
	var w = valley()
	w.goals = {"hunt":{"name":"Hunt","steps":[{"on":"defeat","target":"wolf","label":"Defeat the wolf"}]}}
	var state = play("var kills = 0\nvar pup = \"\"\non start:\n\tpup = spawn(\"wolf\", \"main\", 2, 2)\non key \"1\":\n\tdamage(pup, 30)\n\tdamage(pup, 30)\n\theal(pup, 9)\non key \"2\":\n\tdamage(\"wolf\", 100)\non defeat wolf:\n\tkills += 1", w)
	var pup = kept(state).pup
	state.run_scripts([["key","1"]])
	check(kept(state).kills == 1 and state.data.dead.has(pup) and state.data.enemy_hp[pup] == 0 and state.data.inventory == {"pelt":1}, "damage that takes an enemy to 0 defeats it once, with its drops and on defeat · " + state.script_error + str(kept(state)))
	check(state.data.goals.get("hunt",0) == 0 and not state.data.dead.has("wolf"), "A copy does not finish a goal about the original")
	state.run_scripts([["key","2"]])
	check(kept(state).kills == 2 and state.data.goals.hunt == 1, "The original does")
	state = play("var kills = 0\nvar pup = \"\"\non start:\n\tpup = spawn(\"wolf\", \"main\", 2, 2)\non defeat wolf:\n\tkills += 1")
	check(state.attack(kept(state).pup,99) == "" and kept(state).kills == 1, "The player's final blow on a copy runs on defeat")
	w = valley()
	w.props.lever = {"name":"Lever","zone":"main","kind":"console","pos":[1,1]}
	state = play("var pulls = 0\nvar talks = 0\nvar lever = \"\"\nvar friend = \"\"\non start:\n\tlever = spawn(\"lever\", \"main\", 4, 4)\n\tfriend = spawn(\"ilo\", \"main\", 5, 5)\non use lever:\n\tpulls += 1\non talk ilo:\n\ttalks += 1", w)
	check(state.interact(kept(state).lever) == "" and state.talk_to(kept(state).friend) == "" and kept(state).pulls == 1 and kept(state).talks == 1, "on use and on talk run for copies · " + state.script_error)
	w = valley()
	w.exchange = {"caps":{"pelt":1}}
	state = play("var after = 0\non start:\n\tgive(\"pelt\", 1)\non key \"1\":\n\tdamage(\"wolf\", 100)\n\tafter = health(\"wolf\")", w)
	state.scripts.take_messages()
	state.run_scripts([["key","1"]])
	check(not state.data.dead.has("wolf") and kept(state).after == 30 and state.scripts.take_messages() == ["You can carry at most 1 Pelt."], "An enemy whose drops do not fit stands, as it does against the player · " + state.script_error)

# A missing ID is reported once with its line and the handler carries on. A
# value of the wrong kind stops that handler like every other script problem.
func problems():
	var state = play("var seen = []\non start:\n\tseen = [where(\"wofl\"), health(7), spawn([], \"main\", 0, 0), spawn(\"wolf\", \"attic\", 0, 0)]\n\tfor i in range(3):\n\t\thide(\"wofl\")\n\tmove(\"ilo\", \"attic\", 0, 0)\n\tseen += [\"done\"]")
	check(kept(state).seen == [["",0.0,0.0], 0.0, "", "", "done"] and state.world.actors.ilo.zone == "main", "The handler carries on past missing IDs · " + state.script_error + str(kept(state)))
	var told = state.scripts.reports.get("probe",[])
	check(told.any(func(line): return line == "scripts.probe line 5: No object, character or enemy has the ID \"wofl\"."), "A missing ID is reported with its line · " + str(told))
	check(told.any(func(line): return line.contains("line 6") and line.contains("No zone has the ID \"attic\"")), "So is a missing zone · " + str(told))
	check(told.size() == 6, "Each problem is reported once · " + str(told))
	check(state.scripts.failed.is_empty() and state.scripts.take_errors() == told, "The game shows them and the script goes on · " + str(state.scripts.failed))
	check(Feedback._script_issues(state.authored).map(func(issue): return issue.message) == told, "The model that wrote the script is told too")
	for line in ["move(\"ilo\", \"cave\", \"left\", 0)", "turn(\"ilo\", [1])", "set_color(\"ilo\", \"reddish\")", "set_color(\"ilo\", 7)", "damage(\"ilo\", true)", "damage(\"ilo\", -5)", "heal(\"ilo\", \"all\")", "spawn(\"ilo\", \"cave\", 0, {})"]:
		state = play("on start:\n\t%s" % line)
		check(state.script_error.begins_with("scripts.probe line 2: ") and state.world.actors == state.authored.actors, line + " is reported · " + state.script_error)
	var w = valley()
	w.actors.wolf = {"name":"Tame wolf","zone":"main","pos":[1,1]}
	state = play("var seen = []\non start:\n\tseen = [health(\"wolf\"), where(\"actors.wolf\"), health(\"enemies.wolf\"), spawn(\"actors.wolf\", \"main\", 0, 0)]\n\tseen += [where(seen[3])]", w)
	check(kept(state).seen[0] == 0 and kept(state).seen[1] == ["main",1.0,1.0] and kept(state).seen[2] == 30 and kept(state).seen[4] == ["main",0.0,0.0], "An ID in two tables needs its table · " + str(kept(state)))
	check(state.scripts.reports.probe == ["scripts.probe line 3: \"wolf\" is the ID of more than one thing. Write actors.wolf or enemies.wolf."], "The report says which to write · " + str(state.scripts.reports))

const BUSY = "on key \"1\":\n\tmove(spawn(\"wolf\", \"main\", 1, 1), \"cave\", 2, 2)\n\tset_color(spawn(\"ilo\", \"main\", 3, 1), \"gold\")\n\thide(spawn(\"door\", \"main\", 5, 1))\n\tmove(\"ilo\", \"cave\", 1, 1)\n\tturn(\"ilo\", 30)\n\tdamage(\"ilo\", 40)\n\thide(\"door\")\n\tset_color(\"door\", \"#000000\")\n\tdamage(\"wolf\", 100)\n"

# A stopped handler takes back all it did, and swapping the session, as the
# route check does for every branch, shows that session's things.
func undo():
	var state = play(BUSY + "\tvar x = 1 / 0")
	var before = state.data.duplicate(true)
	var world = state.world.duplicate(true)
	state.run_scripts([["key","1"]])
	check(state.script_error.contains("divides by zero") and state.data == before and state.world == world and state.scripts.touched.is_empty(), "A stopped handler leaves everything as it was, with nothing to redraw")
	state = play(BUSY)
	var first = state.data
	world = state.world.duplicate(true)
	state.data = first.duplicate()
	state.run_scripts([["key","1"]])
	var later = state.world.duplicate(true)
	check(state.script_error == "" and state.world.enemies.size() == 2 and state.world.props.door.zone == "" and first.objects.is_empty(), "An earlier snapshot keeps its own things · " + state.script_error)
	var second = state.data
	state.data = first
	check(state.world == world, "Going back shows the earlier things")
	state.data = second
	check(state.world == later, "Going forward shows the later ones")
	state.reset(state.authored)
	check(state.data.objects.is_empty() and state.scripts.touched.is_empty() and state.world == world and state.authored.enemies.size() == 1, "A new game starts from the authored world")

# A script that fails takes back only what it did itself, and the others find
# the game as if it had never run. It makes no difference which one runs first.
func alone():
	var bad = "on key \"1\":\n\tmove(\"wolf\", \"main\", 5, 5)\n\tspawn(\"ilo\", \"main\", 1, 1)\n\thide(\"door\")\n\tdamage(\"wolf\", 999)\n\tvar stop = 1 / 0"
	var good = "var seen = []\non key \"1\":\n\tseen = where(\"wolf\")\n\tmove(\"ilo\", \"main\", 3, 3)\n\tspawn(\"door\", \"main\", 4, 4)\n\tdamage(\"wolf\", 5)"
	for sources in [[bad, good], [good, bad]]:
		var w = valley()
		w.scripts = {"a":{"name":"A","source":sources[0]},"b":{"name":"B","source":sources[1]}}
		var state = State.new()
		state.reset(w)
		state.live["enemies.wolf"] = [7.0, 8.0]
		state.run_scripts([["key","1"]])
		var seen = state.data.scripts["b" if sources[0] == bad else "a"].seen
		var changed = state.data.objects.keys()
		check(state.scripts.failed.size() == 1 and seen == ["cave",7.0,8.0] and changed == ["actors.ilo","props.door#2"] and state.scripts.touched.keys() == changed, "Only the good script's changes stay · %s %s %s" % [seen, changed, state.scripts.touched])
		check(state.data.enemy_hp == {"wolf":25} and state.data.dead.is_empty() and state.world.enemies == w.enemies and state.world.props.door.zone == "main" and state.live == {"enemies.wolf":[7.0,8.0]}, "The failed one leaves no trace · %s %s %s" % [state.data.enemy_hp, state.world.enemies, state.live])

func slot() -> String:
	return "user://script-objects-%d.json" % Time.get_ticks_usec()

func forget(path:String):
	for file in [path, path + ".bak"]: DirAccess.remove_absolute(ProjectSettings.globalize_path(file))

# The values a save holds, where every number is a float.
func plain(value):
	return JSON.parse_string(JSON.stringify(value))

func saves():
	var state = play(BUSY)
	state.run_scripts([["key","1"]])
	var path = slot()
	check(state.save_game(path) == "", "Save a session with changed things and copies")
	var loaded = play(BUSY)
	check(loaded.inspect_save(path).valid and loaded.world.enemies.size() == 1, "Listing a save leaves the session alone")
	check(loaded.load_game(path) == "" and plain(loaded.data) == plain(state.data) and loaded.world == state.world, "A save brings back every change and copy")
	loaded.run_scripts([["key","1"]])
	check(loaded.world.enemies.size() == 3 and loaded.save_game(path) == "", "A loaded game goes on making copies · " + loaded.script_error)
	forget(path)
	# A save from before objects were kept has no list of them.
	state = play(BUSY)
	check(state.save_game(path) == "", "Save an untouched session")
	var envelope = JSON.parse_string(FileAccess.get_file_as_string(path))
	var data = JSON.parse_string(envelope.payload)
	data.erase("objects")
	envelope.payload = JSON.stringify(data, "", true, true)
	envelope.sha256 = envelope.payload.sha256_text()
	var file = FileAccess.open(path, FileAccess.WRITE)
	file.store_string(JSON.stringify(envelope, "", true, true))
	file.close()
	state.run_scripts([["key","1"]])
	check(state.load_game(path) == "" and state.data.objects.is_empty() and state.world.enemies.size() == 1, "An older save still loads")
	forget(path)

func damaged():
	var state = play(BUSY)
	state.run_scripts([["key","1"]])
	check(state._valid_data(state.data), "The session is sound to begin with")
	var copy = state.data.objects.keys().filter(func(key): return key.begins_with("enemies.wolf#"))[0]
	var damage = {
		"an unknown table": func(d): d.objects["zones.main"] = {"yaw":1.0},
		"an unknown thing": func(d): d.objects["props.ghost"] = {"yaw":1.0},
		"a key without a table": func(d): d.objects["door"] = {"yaw":1.0},
		"a copy of nothing": func(d): d.objects[copy].copy = "ghost",
		"a copy without a place": func(d): d.objects[copy].erase("pos"),
		"a copy the enemies lack": func(d): d.enemy_hp.erase(copy.trim_prefix("enemies.")),
		"a missing zone": func(d): d.objects["actors.ilo"].zone = "attic",
		"a place outside the world": func(d): d.objects["actors.ilo"].pos = [900, 0],
		"a direction in words": func(d): d.objects["actors.ilo"].yaw = "left",
		"a color in words": func(d): d.objects["props.door"].color = "reddish",
		"hidden as a number": func(d): d.objects["props.door"].hidden = 1,
		"health below zero": func(d): d.objects["actors.ilo"].health = -5,
		"a field nobody writes": func(d): d.objects["actors.ilo"].mesh = {},
		"a list for a change": func(d): d.objects["actors.ilo"] = [],
		"a list of changes": func(d): d.objects = [],
	}
	for reason in damage:
		var data = state.data.duplicate(true)
		damage[reason].call(data)
		check(not state._valid_data(data), "A save with %s is refused" % reason)
	check(state._valid_data(state.data), "The checks leave the session alone")

# Characters in a simulated world keep their place in data.sim.
func residents():
	var w = valley()
	w.simulation = {"start":600,"rate":1.0}
	w.actors.ilo.patrol = [[2,4],[8,4]]
	w.actors.mia = {"name":"Mia","zone":"main","pos":[20,20],"patrol":[[20,20],[20,40]]}
	w.actors.guard = {"name":"Guard","zone":"main","pos":[-5,5],"schedule":[{"at":0,"zone":"main","pos":[-5,30],"activity":"Post"}],"mind":{"trust":0,"witnesses":{"saw":{"on":"talk","target":"ilo","delta":1}}}}
	var state = play("var seen = []\nvar twin = \"\"\non key \"1\":\n\tseen = [where(\"ilo\"), where(\"guard\")]\n\tmove(\"ilo\", \"cave\", 3, 3)\n\ttwin = spawn(\"guard\", \"main\", 0, 8)\non key \"2\":\n\thide(\"guard\")\n\thide(\"mia\")\non key \"3\":\n\tshow(\"guard\")\n\tshow(\"mia\")\non key \"4\":\n\tmove(\"ilo\", \"main\", -6, 0)", w)
	var sim = Simulation.new()
	sim.setup(state)
	var far = Vector2(40,40)
	for i in 40: sim.tick(0.1, state.world.actors, far)
	state.run_scripts([["key","1"]])
	var twin = kept(state).twin
	check(state.script_error == "" and kept(state).seen[0][1] > 2.5 and kept(state).seen[1][2] > 5.5, "where follows people as they walk · " + state.script_error + str(kept(state)))
	for i in 40: sim.tick(0.1, state.world.actors, far)
	var ilo = state.data.sim.actors.ilo
	check(ilo.zone == "cave" and ilo.pos == [3.0,3.0] and state.data.sim.actors[twin].pos == [0.0,8.0], "Someone a script placed stays there · " + str(ilo))
	check(state._valid_data(state.data), "The session can be saved")
	state.run_scripts([["key","2"]])
	check(state.talk_to("guard") == "That person is somewhere else." and state.talk_to(twin) == "", "A hidden person cannot be talked to, their copy can")
	var was = state.data.sim.actors.guard.pos
	for i in 30: sim.tick(0.1, state.world.actors, far)
	state.run_scripts([["key","3"]])
	check(state.data.sim.actors.guard.pos != was and state.talk_to("guard") == "" and state._valid_data(state.data), "A hidden person keeps their routine")
	var again = Simulation.new()
	state.run_scripts([["key","2"],["key","4"]])
	again.setup(state)
	state.run_scripts([["key","3"]])
	var mia = state.data.sim.actors.mia.pos
	for i in 60: again.tick(0.1, state.world.actors, far)
	check(state.data.sim.actors.mia.pos != mia, "Loading while they are hidden does not end their route · %s, before %s" % [state.data.sim.actors.mia, mia])
	for i in 300: again.tick(0.1, state.world.actors, far)
	check(state.data.sim.actors.ilo.pos == [-6.0,0.0], "Nor does it send someone a script placed back to their route · " + str(state.data.sim.actors.ilo))
	check(state.data.sim.actors.guard.pos == [-5.0,30.0], "Loading while they are hidden does not lose their home · " + str(state.data.sim.actors.guard))

# Whoever stands near sees a script defeat an enemy where it is by then.
func witnesses():
	for at in [["near",3,5,true],["far away",9,9,false]]:
		var w = valley()
		w.simulation = {"start":600,"rate":1.0}
		w.actors.ilo.mind = {"radius":3,"witnesses":{"fall":{"on":"defeat","target":"wolf","change":1}}}
		var state = play("on key \"1\":\n\tmove(\"wolf\", \"main\", %d, %d)\n\tdamage(\"wolf\", 999)" % [at[1],at[2]], w)
		state.run_scripts([["key","1"]])
		check(state.data.dead.has("wolf") and state.data.memories.ilo.seen.has("fall") == at[3], "An enemy defeated %s · %s%s" % [at[0], state.script_error, state.data.memories])

# A walkable floor a script hides, moves or copies changes which heights a
# save may hold.
func floors():
	var w = valley()
	w.props.deck = {"name":"Deck","zone":"main","kind":"level","pos":[0,0],"elevation":2,"level":{"shape":"deck","width":6,"depth":6}}
	w.props.lamp = {"name":"Lamp","zone":"cave","kind":"lantern","pos":[6,6]}
	var state = play("on key \"1\":\n\thide(\"deck\")\non key \"2\":\n\tshow(\"deck\")\n\tmove(\"deck\", \"cave\", 0, 0)\non key \"3\":\n\tspawn(\"deck\", \"main\", 10, 0)\non key \"4\":\n\tspawn(\"deck\", \"cave\", 10, 0)\n\tspawn(\"deck\", \"main\", 25, 0)", w)
	state.data.pos = [0.0, 0.0]
	state.data.elevation = 1.9
	check(not state._valid_data(state.data), "Nobody stands inside a floor")
	state.run_scripts([["key","1"]])
	check(state.script_error == "" and state._valid_data(state.data), "Where a hidden floor was, anybody can stand · " + state.script_error)
	state.run_scripts([["key","2"]])
	check(state._valid_data(state.data) == true and not state.data.has("elevation"), "A zone without its only floor is flat again")
	var path = slot()
	check(state.save_game(path) == "", "Save after the floor moved")
	state.run_scripts([["key","3"]])
	check(state.data.has("elevation") and state._valid_data(state.data), "A copied floor gives its zone heights")
	check(state.load_game(path) == "" and not state.data.has("elevation"), "Loading returns to the flat zone")
	# Two copies: while loading shows them one by one, the height must hold.
	state.run_scripts([["key","3"]])
	state.run_scripts([["key","4"]])
	state.data.pos = [10.0, 0.0]
	state.data.elevation = 2.0
	check(state.save_game(path) == "", "Save on top of a copied floor")
	var fresh = State.new()
	fresh.reset(state.authored)
	check(fresh.load_game(path) == "" and fresh.data.elevation == 2.0 and fresh._valid_data(fresh.data), "Loading keeps the player on it · " + str(fresh.data.get("elevation")))
	var snapshot = fresh.data
	fresh.reset(state.authored)
	fresh.data = snapshot.duplicate()
	check(fresh.data.elevation == 2.0, "So does going back to a snapshot")
	fresh.reset(valley().merged({"scripts":{"probe":{"name":"Probe","source":"on start:\n\tpass"}}}, true))
	check(not fresh.data.has("elevation") and fresh.save_game(path) == "" and fresh.world.props.size() == 1, "Another world starts clean after it")
	forget(path)

# An approved revision can rename and remove things that a save has changes for.
func revisions():
	var old = valley()
	old.props.crate = {"name":"Crate","zone":"main","kind":"crate","pos":[9,9]}
	var state = play("on start:\n\tpass\non key \"1\":\n\tspawn(\"wolf\", \"cave\", 1, 1)\n\tmove(\"door\", \"cave\", 2, 2)\n\thide(\"crate\")\n\tspawn(\"crate\", \"main\", 3, 3)", old)
	state.run_scripts([["key","1"]])
	var path = slot()
	check(state.save_game(path) == "", "Save under the old revision")
	var next = state.authored.duplicate(true)
	next.zones.den = next.zones.cave
	next.zones.erase("cave")
	next.enemies.warg = next.enemies.wolf
	next.enemies.warg.zone = "den"
	next.enemies.erase("wolf")
	next.props.erase("crate")
	next.scripts.probe.source = "on key \"2\":\n\thide(\"door\")"
	var approved = Migration.prepare(state.authored, next, {"zones":{"cave":"den"},"enemies":{"wolf":"warg"}})
	check(approved.has("world"), "Approve the revision · " + str(approved.get("error","")))
	var fresh = State.new()
	fresh.reset(approved.world)
	fresh.run_scripts([["key","2"]])
	check(fresh.world.props.door.zone == "", "The new session has changes of its own")
	check(fresh.load_game(path) == "", "Load the save in the new revision · " + fresh.load_game(path))
	var copies = fresh.world.enemies.keys().filter(func(id): return id != "warg")
	check(copies.size() == 1 and fresh.world.enemies[copies[0]].name == "Wolf" and fresh.world.enemies[copies[0]].zone == "den" and fresh.world.props.door.zone == "den" and fresh.world.props.size() == 1, "Changes follow renamed things, and changes to removed things go · " + str(fresh.data.objects))
	forget(path)

# The route check plays real rules, so a hidden portal is no way through and
# a script that shows it opens one.
func routes():
	var w = valley()
	w.props.gate = {"name":"Gate","zone":"main","kind":"portal","pos":[5,5],"to":"cave","arrival":[0,0]}
	w.props.lever = {"name":"Lever","zone":"main","kind":"console","pos":[1,1]}
	w.goals = {"in":{"name":"Get in","steps":[{"on":"enter","target":"cave","label":"Enter"}]}}
	w.scripts = {"probe":{"name":"Probe","source":"on start:\n\thide(\"gate\")"}}
	check(not Explorer.explore(w).paths.has("goal.in"), "No route through a hidden portal")
	w.scripts.probe.source += "\non use lever:\n\tshow(\"gate\")"
	var report = Explorer.explore(w)
	check(report.paths.get("goal.in",[]).size() == 2, "Showing it opens the route · " + str(report.lines))
	w.goals = {"met":{"name":"Meet","steps":[{"on":"enter","target":"cave","label":"Enter"},{"on":"talk","target":"ilo","label":"Talk to Ilo"}]}}
	w.scripts.probe.source = "on enter cave:\n\tmove(\"ilo\", \"cave\", 1, 1)"
	report = Explorer.explore(w)
	check(report.paths.has("goal.met"), "The check finds someone a script moved to another zone · " + str(report.lines))

# Random calls on random things. However a session gets somewhere, it can be
# saved, it loads as the same session, and undo returns to the one before.
func wander():
	var random = RandomNumberGenerator.new()
	random.seed = 7
	var w = valley()
	w.simulation = {"start":600,"rate":1.0}
	w.actors.ilo.patrol = [[2,4],[8,4]]
	w.actors.ilo.elevation = 0
	w.props.deck = {"name":"Deck","zone":"main","kind":"level","pos":[12,0],"elevation":2,"level":{"shape":"deck","width":6,"depth":6}}
	w.props.pelt = {"name":"Pelt","zone":"main","kind":"pickup","item":"pelt","pos":[1,1]}
	var calls = []
	for name in Parse.OBJECTS:
		var rest = {"where":"","health":"","show":"","hide":"","move":", area, x, z","spawn":", area, x, z","turn":", x * 9","set_color":", \"#aa0011\"","damage":", n","heal":", n"}[name]
		calls.append("on key \"%s\":\n\t%s%s(ids[pick]%s)%s" % [Parse.KEYS[calls.size()], "ids += [" if name == "spawn" else "", name, rest, "]" if name == "spawn" else ""])
	# An event that does everything and then stops, so it is undone.
	calls.append("on key \"u\":\n\tspawn(ids[pick], area, x, z)\n\tmove(ids[pick], area, z, x)\n\tdamage(ids[pick], 90)\n\thide(ids[pick])\n\tset_color(ids[pick], \"#00ff00\")\n\tvar stop = 1 / 0")
	var state = play("var ids = [\"door\", \"ilo\", \"wolf\", \"deck\", \"pelt\"]\nvar pick = 0\nvar area = \"main\"\nvar x = 0\nvar z = 0\nvar n = 0\n" + "\n".join(calls), w)
	if not check(state.script_error == "", "The random script starts · " + state.script_error): return
	var other = State.new()
	other.reset(state.authored)
	var path = slot()
	var bad = []
	var done = 0
	for i in 400:
		var vars = kept(state)
		vars.pick = float(random.randi_range(0, vars.ids.size()-1))
		vars.area = ["main","cave"][random.randi_range(0,1)]
		vars.x = float(random.randi_range(-20,20))
		vars.z = float(random.randi_range(-20,20))
		vars.n = float(random.randi_range(0,60))
		var name = (Parse.OBJECTS.keys() + ["undo"])[random.randi_range(0, Parse.OBJECTS.size())]
		if name == "spawn" and vars.ids.size() > 40: continue
		var before = state.data.duplicate(true)
		var world = state.world.duplicate(true)
		state.run_scripts([["key", "u" if name == "undo" else Parse.KEYS[Parse.OBJECTS.keys().find(name)]]])
		if name == "undo":
			if not state.script_error.contains("divides by zero") or state.data != before or state.world != world: bad.append("%d undo" % i)
			state.script_error = ""
			state.scripts.failed.clear()
		elif state.script_error: bad.append("%d %s: %s" % [i, name, state.script_error])
		else: done += 1
		if state.world != State.Objects.played(state.authored, state.data.objects): bad.append("%d %s: the world shows something else" % [i, name])
		if i % 20 == 0:
			if state.save_game(path) or other.load_game(path) or plain(other.data) != plain(state.data) or other.world != state.world: bad.append("%d %s: save" % [i, name])
		elif not state._valid_data(state.data): bad.append("%d %s: not sound" % [i, name])
	check(bad.is_empty() and done > 250 and state.data.objects.size() > 20, "%d random calls keep the session sound · %s" % [done, str(bad.slice(0,5))])
	forget(path)
