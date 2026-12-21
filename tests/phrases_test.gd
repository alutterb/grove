extends SceneTree
const English = preload("res://addons/grove/english.gd")
const Store = preload("res://addons/grove/workspace.gd")
const State = preload("res://runtime/state.gd")
const Modules = preload("res://runtime/modules.gd")

var checks := 0
var failures := 0

func check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		printerr("FAILED ", label)

func edit(w: Dictionary, text: String, scope: Dictionary = {}) -> Dictionary:
	var before = w.duplicate(true)
	var result = Store.apply(w, English.plan(text, w, scope))
	check(w == before, "authoring must not mutate the input")
	check(result.has("world"), result.get("error", "valid proposal"))
	return result.get("world", {})

func _initialize():
	check_guide()
	check_sequence()
	check_modules()
	print("Goal and module phrases · %d checks, %d failures" % [checks, failures])
	quit(int(failures > 0))

func check_guide():
	var guide = FileAccess.get_file_as_string("res://docs/PHRASES.md")
	var blocks = guide.split("```grove\n")
	check(blocks.size() == 2, "one independent puzzle sample in the guide")
	if blocks.size() != 2:
		return
	var w = edit(Store.blank(), blocks[1].split("```")[0])
	if w.is_empty():
		return
	check(w.title == "Sun Clock" and w.goals.size() == 2, "documented example")
	check(w.actors.is_empty() and w.items.is_empty() and w.quests.is_empty() and w.enemies.is_empty(), "no role-playing dependencies")
	check(w.modules.size() == 4 and true not in w.modules.values(), "all four modules turned off")
	check(w.goals.synchronize.steps[1] == {"on":"interact", "target":"prism", "label":"Light the amber prism"}, "custom prompt with stable target")
	var state = State.new()
	state.reset(w)
	check(state.interact("lift") != "" and state.data.zone == "main", "gate initially locked")
	check(state.interact("prism") == "" and state.data.goals.get("synchronize", 0) == 0, "out of order event ignored")
	check(state.interact("dial") == "" and state.interact("prism") == "" and state.data.flags.get("signal"), "both steps unlock gate")
	check(state.interact("lift") == "" and state.data.zone == "garden" and state.data.goals.get("sun") == 1, "transition gives first step of second goal")
	check(state.interact("sundial") == "" and state.data.goals.get("sun") == 2, "finish second goal")
	var next = edit(w, """Clear effects of Synchronize
Clear requirements for Lift
Clear requirements for goals.sun
Set steps of sun to visit Garden → use Sundial
Set step 1 of sun to activate props.prism
Add step to sun: enter zones.garden
Remove step 2 from sun
Rename it to Solar Time
Set the description of it to "Track the sun." """)
	if next.is_empty():
		return
	check(next.goals.synchronize.effects.is_empty() and next.props.lift.requires.is_empty() and next.goals.sun.requires.is_empty(), "clear independent clauses")
	check(next.goals.sun.name == "Solar Time" and next.goals.sun.description == "Track the sun.", "rename and describe selected goal")
	check(next.goals.sun.steps == [{"on":"interact","target":"prism","label":"Use Prism"},{"on":"enter","target":"garden","label":"Enter Garden"}], "insert, edit and remove steps")
	var custom = edit(next, "Add an objective named Test: activate it\nWhen it is done, set lamp true", {"table":"props","id":"prism"})
	if custom.is_empty():
		return
	check(custom.goals.test.steps[0].target == "prism" and custom.goals.test.effects.flags.lamp, "pronoun first resolves the object, then the goal")
	var cleared = edit(custom, "Remove it", {"table":"goals","id":"test"})
	check(not cleared.is_empty() and not cleared.goals.has("test"), "remove goal by selection")

func check_sequence():
	var w = edit(Store.blank(), """Add a zone named Summit
Start in main at (0, 7)
Add a lantern named Beacon
Add a portal named Lift to Summit
Add an actor named Neri in Summit
Add a key named Fuse
Add a pickup named Cache in Summit for 1 fuse
Add a drone named Sentry in Summit
Set the health of Sentry to 1
Add a goal named Circuit: interact with Beacon then enter Summit then talk to Neri then collect Cache then defeat Sentry
When Circuit is complete set power true and give 7 xp and take 1 Fuse
Require power is false for Circuit""")
	if w.is_empty():
		return
	var expected = [["interact","beacon"],["enter","summit"],["talk","neri"],["collect","cache"],["defeat","sentry"]]
	for i in expected.size():
		var step = w.goals.circuit.steps[i]
		check([step.on, step.target] == expected[i], "event and target %d" % i)
	var state = State.new()
	state.reset(w)
	check(state.interact("beacon") == "" and state.interact("lift") == "", "object and destination steps")
	check(state.talk_to("neri") == "" and state.interact("cache") == "", "actor and pickup steps")
	check(state.attack("sentry") == "" and state.data.goals.get("circuit") == 5, "defeat event")
	check(state.data.flags.get("power", false) and state.data.xp == 7 and state.data.inventory.is_empty(), "composed effects")
	var old = w.duplicate(true)
	check(English.plan("Add a goal called Bad: " + "use Beacon then ".repeat(128) + "use Beacon",w).has("ops"),"Keep long objective")
	for prompt in ["Disable combat", "Add a goal called Bad: collect Beacon", "Add a goal called Bad: collect Fuse", "Add a goal called Bad: talk to Cache", "Add a goal called Bad: enter Missing", "Add a goal called Bad: defeat Cache", "Add a goal named Test: use Beacon\nRemove step 1 from Test", "Remove Beacon"]:
		check(Store.apply(w,English.plan(prompt,w)).has("world"),"Keep "+prompt)
	for prompt in ["Disable combat, journal and vehicles", "When Circuit is complete set power true and set power false"]:
		check(Store.apply(w,English.plan(prompt,w)).has("world"),"Keep "+prompt)
	for prompt in ["Enable inventory,,progression", "Add a goal called Bad: use actors.neri", "Add a goal called Bad: teleport to Summit", "Set step 0 of Circuit to use Beacon", "Set step 1 of Circuit to use Beacon then enter Summit", "Remove step 6 from Circuit"]:
		var result = Store.apply(w, English.plan(prompt, w))
		check(result.has("error") and not result.has("world"), "reject " + prompt.left(60))
	check(old == w, "rejected batches keep the original world")

func check_modules():
	var w = edit(Store.blank(), "Enable combat")
	if w.is_empty():
		return
	check(w.modules == {"combat":true, "inventory":false, "journal":false, "progression":false}, "do not activate unrequested features in empty worlds")
	var source = JSON.parse_string(FileAccess.get_file_as_string("res://examples/last_relay.json"))
	var result = edit(source, "Turn off journal, inventory, and progression\nTurn on the inventory module")
	if result.is_empty():
		return
	check(result.modules == {"combat":true, "inventory":true, "journal":false, "progression":false}, "preserve enabled combat in existing games")
	check(not result.has("goals"), "editing an existing game leaves optional tables absent")
	w.modules = {"combat":false}
	var partial = edit(w, "Disable journal")
	if partial.is_empty():
		return
	check(Modules.enabled(partial, "inventory") and not Modules.enabled(partial, "combat"), "sparse settings keep prior defaults")
