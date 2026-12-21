extends SceneTree
const English = preload("res://addons/grove/english.gd")
const State = preload("res://runtime/state.gd")
const Store = preload("res://addons/grove/workspace.gd")

var failures = 0
var checks = 0

func expect(ok: bool, label: String):
	checks += 1
	if not ok:
		failures += 1
		printerr("FAILED ",label)

func blank() -> Dictionary:
	return Store.blank()

func compile_text(w: Dictionary, text: String, scope: Dictionary = {}) -> Dictionary:
	var original = w.duplicate(true)
	var result = English.plan(text, w, scope)
	expect(original == w, "no mutation during preview")
	if result.has("error"):
		expect(false, result.error)
		return {}
	var verified = Store.apply(w,result)
	expect(not verified.has("error"), verified.get("error",""))
	return verified.get("world",{})

func _initialize():
	check_demo()
	check_edit()
	check_quest()
	check_failures()
	check_references()
	check_guide()
	check_relative()
	check_partial()
	print("English checks %d, failures %d" % [checks,failures])
	quit(1 if failures > 0 else 0)

func check_demo():
	var text = FileAccess.get_file_as_string("res://examples/last_relay.txt")
	var world = compile_text(blank(), text)
	if world.is_empty():
		return
	expect(world.title == "The Last Relay", "project title")
	expect(world.theme.mood == "desert" and world.theme.graphics == "ps2" and world.theme.voice == "philosophical", "theme")
	expect(world.start == "relay" and world.zones.size() == 2 and not world.zones.has("main"), "world seed replaced")
	expect(world.actors.mara.dialogue == "hello" and world.actors.ivo.patrol.size() == 2, "speaker and patrol")
	expect(world.props.lift.requires.flags.assigned and world.props.lift.to == "basin", "gated portal")
	expect(world.props.mast.texture == "rust" and world.props.station.yaw == 18, "scenery")
	expect(world.quests.water.end == ["ridge","canal","shared"], "branching quest")
	var final = world.dialogue.return_line.choices[3]
	expect(final.requires == {"items":{"fuse":1},"skills":{"repair":2, "speech":2}}, "multi-gate choice")
	expect(final.effects == {"items":{"fuse":-1}, "quests":{"water":"shared"}, "rep":{"keepers":2, "union":2},"xp":80}, "shared outcome")
	expect(world.enemies.watcher.hp == 42 and world.enemies.watcher.drops.wrap == 1, "enemy")


func check_edit():
	var quoted=compile_text(blank(), 'Add a gold lantern named Signal at (-1.2, 10)\nMake Signal say "Climb the ridge. Touch the copper to wake it."')
	expect(quoted.get("dialogue",{}).get("signal_intro",{}).get("text")=="Climb the ridge. Touch the copper to wake it.", "Keep a spoken action inside the dialogue")
	var seed = compile_text(blank(),"""Set the style of main to oasis
Rename main to The Marsh
Set the theme notes to "Everyone speaks in whispers."
Add a small green wooden crate named Anvil at (5, 5)
Add a tower named Relay at (4, 4)
Give it a red brick texture
Add a red lantern named Broken Bulb at (-1.5, 2)
Give Broken Bulb a wood grain texture
Add an object at (1, 4)
Make it a red rusty metal tower named Beacon
Give it a stone finish
Make it twice as big
Rotate it by 30 degrees
Add a faction called Guild
Add an actor called Mira [guide] at (2, 0)
Make Mira a member of Guild
Give Mira the role "Navigator"
Make Mira patrol (1, 2), (3, 4) and (1, 5)
Make her say "Turn left and take the key."
Add a quest called The Arrival [intro]""")
	if seed.is_empty():
		return
	expect(seed.props.anvil.scale == 0.7 and seed.props.anvil.texture == "wood" and seed.props.anvil.has("color"), "combined size, tint and finish")
	expect(seed.props.relay.texture == "brick" and seed.props.relay.has("color"), "tinted material")
	expect(seed.zones.main.name == "The Marsh" and seed.zones.main.style == "oasis", "zone edit")
	expect(seed.props.broken_bulb.texture == "wood" and seed.props.broken_bulb.pos == [-1.5,2.0], "named material")
	expect(seed.props.object.scale == 2 and seed.props.object.name == "Beacon" and seed.props.object.yaw == 30 and seed.props.object.texture == "stone", "object conversion")
	expect(seed.actors.guide.faction == "guild" and seed.actors.guide.patrol.size() == 3, "actor placement")
	expect(seed.dialogue.guide_intro.text == "Turn left and take the key.", "literal quote")
	expect(seed.quests.intro.stages.active == "The Arrival", "draft quest")
	var edited = compile_text(seed,"""Move it 3 meters north
Color it #112233
Scale it by 1.5
Rotate it to -23
Rename it to “Radio”
Give it a rusty metal texture""",{"table":"props","id":"object"})
	if edited.is_empty():
		return
	var obj = edited.props.object
	expect(obj.pos == [1.0,1.0] and obj.scale == 3 and obj.yaw == -23, "relative transforms")
	expect(obj.texture == "rust" and obj.color == "#112233" and obj.name == "Radio","retains ID")
	expect(seed.props.object.name == "Beacon", "input remains unchanged")
	var revised = compile_text(edited,"""Set the text of guide_intro to "Turn right instead."
Add choice "Never mind." to guide_intro
Add choice "Thank you." to guide_intro
Remove choice "Never mind." from guide_intro
Set stage active of intro to "Talk to Mira."
Set the mood to horror
Set the voice to wistful
Move props.object to (-2, 0) in main
Remove its texture""")
	if revised.is_empty():
		return
	expect(revised.dialogue.guide_intro.text == "Turn right instead." and revised.dialogue.guide_intro.choices == [{"label":"Thank you."}], "revise dialogue")
	expect(revised.quests.intro.stages.active == "Talk to Mira.", "revise objective")
	expect(revised.theme.voice == "wistful" and revised.theme.mood == "horror" and revised.theme.notes == "Everyone speaks in whispers.","theme patch")
	expect(revised.props.object.pos == [-2.0,0.0] and revised.props.object.texture == "plain", "reset texture")

func check_quest():
	var w = compile_text(blank(),"""Add a desert zone named Ridge
Start in main at (0, 7)
Add an actor named Vale at (1, 2)
Add a key named Fuse
Add a pickup named Cache at (2, 0) for 3 fuse
Add a portal named Lift at (1, -3) to Ridge at (0, 5)
Give Vale a fetch quest called First Light for 2 fuse and reward 25 xp
Let Vale unlock Lift in exchange for 1 fuse""")
	if w.is_empty():
		return
	var state = State.new()
	state.reset(w)
	var talk = w.actors.vale.dialogue
	expect(w.dialogue[talk].choices.size() == 3, "two generators share a single conversation")
	expect(not state.interact("lift").is_empty(), "gate locked")
	expect(state.begin(talk).is_empty() and not state.choose(1).is_empty(), "turn-in blocked")
	expect(state.choose(0).is_empty() and state.data.quests.first_light == "find", "start fetch quest")
	expect(state.interact("cache").is_empty() and state.data.inventory.fuse == 3,"collect")
	expect(state.begin(talk).is_empty() and state.choose(1).is_empty(), "finish fetch quest")
	expect(state.data.quests.first_light == "done" and state.data.inventory.fuse == 1 and state.data.xp == 25, "reward and debit")
	expect(state.begin(talk).is_empty() and not state.choose(1).is_empty(), "no repeat payout")
	expect(state.choose(2).is_empty() and state.data.flags.lift_unlocked and not state.data.inventory.has("fuse"),"exchange remaining key")
	expect(state.interact("lift").is_empty() and state.data.zone == "ridge", "gate opens after exchange")

func check_failures():
	var w = compile_text(blank(),"""Add a crate named Red [one] at (1, 3)
Add a crate named Red [two] at (3, 4)
Add an actor named One at (2, 4)
Add a console named Kiosk at (3, 1)
Add dialogue yes for Kiosk: "Yes."
Add a key named Fuse""")
	if w.is_empty():
		return
	var source = w.duplicate(true)
	for prompt in ["Move two to (50, 0)", "Add a portal named Door at (0, 1) to nowhere", "Add a pickup named Bag for unknown", "Add an actor named %%"]:
		expect(English.plan(prompt,w).has("ops"),"Keep "+prompt)
	for prompt in ["Add choice \"Yes.\" to yes then take 3 fuse and take 1 fuse", "Give two a uranium texture"]:
		expect(English.plan(prompt,w).has("ops"),"Keep "+prompt)
	for prompt in ["Set the theme to mystery", "Color Red blue", "Paint one #123456", "Move it to (0, 0)", "Add a crate named Duplicate [one]", "Add a barrel at (0, 0) and fly it away", "Add choice \"Yes.\" to yes if sun rises", "Delete missing", "Add a crate\nDo something else"]:
		var result = English.plan(prompt, w)
		expect(result.has("error") and not result.has("ops"), "reject unsupported or ambiguous input “%s”" % prompt)
	expect(w == source, "invalid previews never edit the game")
	var by_path = compile_text(w, "Make props.one blue")
	if not by_path.is_empty():
		expect(by_path.props.one.has("color") and not by_path.actors.one.has("color"),"disambiguate exact paths")
	var bad = Store.apply(w, English.plan("Remove kiosk", w))
	expect(bad.has("world"),"Keep dangling link")

func check_references():
	var w = compile_text(blank(),"""Add a key named Fuse
Add a box named Large Shell [shell] at (3, 3)
Add a box named Other [Gull_2] at (6, 3)""")
	if w.is_empty():
		return
	var next = compile_text(w,"""Paint [Shell] red
Move props.Shell to (1, 1)
Paint Props.gull_2 blue
Move [GULL_2] to (5, 5)
Add a pickup named First for [Fuse]
Add a pickup named Second for items.Fuse
Add a pickup named Third for Items.fuse
Add a pickup named Later for Items.Coil_2
Add a pickup named Last for [Valve]""")
	if not next.is_empty():
		var props = next.props
		expect(props.shell.has("color") and props.shell.pos == [1.0,1.0] and props.Gull_2.has("color") and props.Gull_2.pos == [5.0,5.0],"typed references ignore case")
		expect([props.first.item,props.second.item,props.third.item] == ["fuse","fuse","fuse"],"item references use the stored ID")
		expect(props.later.item == "Coil_2" and props.last.item == "Valve","forward references keep their spelling")
		expect(props.has("Gull_2") and not props.has("gull_2"),"stored IDs keep their spelling")
	var twins = w.duplicate(true)
	twins.items.FUSE = {"name":"Spare","kind":"key"}
	twins.props.SHELL = twins.props.shell.duplicate(true)
	var exact = compile_text(twins,"Move props.SHELL to (0, 1)\nMove [shell] to (0, 2)\nAdd a pickup named First for [FUSE]")
	if not exact.is_empty():
		expect(exact.props.SHELL.pos == [0.0,1.0] and exact.props.shell.pos == [0.0,2.0] and exact.props.first.item == "FUSE","an exact ID wins")
	for prompt in ["Paint [Shell] red","Move props.Shell to (1, 1)","Add a pickup named First for [Fuse]","Add a pickup named First for items.Fuse"]:
		expect(English.plan(prompt,twins).get("error","").contains("Several records match"),"ask which record “%s” means" % prompt)

func check_guide():
	var w = blank()
	var n = 0
	for block in FileAccess.get_file_as_string("res://docs/PHRASES.md").split("```"):
		if not block.begins_with("text\n"):
			continue
		var next = compile_text(w, block.substr(5))
		if next.is_empty():
			printerr("Check guide example ",n+1)
			return
		w = next
		n += 1
	expect(n == 6 and w.quests.size() == 2 and w.textures.budget_kib==2048 and w.textures.monitor and w.textures.radius==24, "all six English guide examples can be applied in sequence")

func check_relative():
	var w = compile_text(blank(),"""Add an oasis zone named Marsh
Add a tower named Beacon in Marsh at (4, -5)
Start in main at (0, 7)
Add two red lanterns beside Beacon
Add a tree 3 meters south of Beacon
Add a stone wall named Floodgate 3 meters behind Beacon
Add a crate in main at (1, 5)
Move it 1.5 meters left of Floodgate
Add a console next to it""")
	if w.is_empty():
		return
	expect(w.props.tree.pos == [4.0,-2.0], "relative offset without a name")
	expect(w.props.lantern.pos == [2.0,-5.0] and w.props.lantern_2.pos == [6.0,-5.0], "flank reference")
	expect(w.props.floodgate.pos == [4.0,-8.0] and w.props.floodgate.zone == "marsh", "relative placement")
	expect(w.props.crate.pos == [2.5,-8.0] and w.props.crate.zone == "marsh", "relative move")
	expect(w.props.console.pos == [4.5,-8.0], "relative pronoun")

func check_partial():
	var w = blank()
	w.actors["ada"] = {"name":"Ada","dialogue":"hi"}
	w.dialogue["hi"] = {"speaker":"ada","text":"Hello."}
	w.goals = {"route":{"name":"Route"}}
	w.props["hall"] = {"name":"Hall","kind":"level","level":{"shape":"room"}}
	w.items["fuse"] = {"name":"Fuse","kind":"key"}
	var asked = compile_text(w, 'Add choice "Ask" to hi')
	expect(asked.get("dialogue",{}).get("hi",{}).get("choices",[]).size() == 1, "add a choice to a line written without choices")
	var fetched = compile_text(w, "Give Ada a fetch quest named Errand for 2 fuse")
	expect(fetched.get("dialogue",{}).get("hi",{}).get("choices",[]).size() == 2, "a fetch quest extends a greeting written without choices")
	var stepped = compile_text(w, "Add steps to Route: talk to Ada")
	expect(stepped.get("goals",{}).get("route",{}).get("steps",[]).size() == 1, "add a step to a goal written without steps")
	var near = compile_text(w, "Add a crate 2 meters south of Ada\nMove Ada 3 meters east")
	var crate = near.get("props",{}).get("crate",{}).get("pos",[])
	var ada = near.get("actors",{}).get("ada",{}).get("pos",[])
	expect(crate.size() == 2 and Vector2(crate[0],crate[1]) == Vector2(0,2) and ada.size() == 2 and Vector2(ada[0],ada[1]) == Vector2(3,0), "place and move from a record written without a position")
	var stacked = compile_text(w, "Stack a room named Loft above Hall")
	expect(stacked.get("props",{}).get("loft",{}).get("zone") == "main" and stacked.get("props",{}).get("loft",{}).get("elevation") == 4.0, "stack above a room written with only its shape")
	var labelled = w.duplicate(true)
	labelled.dialogue.hi.choices = [{"next":"hi"},{"label":"Ask"}]
	var removed = compile_text(labelled, 'Remove choice "Ask" from hi')
	expect(removed.get("dialogue",{}).get("hi",{}).get("choices",[]) == [{"next":"hi"}], "remove a choice beside one written without a label")
	var forward = compile_text(blank(), "Add a pickup named Case at (2, 2) for 1 Fuse Cell\nAdd a key named Fuse Cell")
	expect(forward.get("props",{}).get("case",{}).get("item") == "fuse_cell" and forward.get("items",{}).has("fuse_cell"), "a display name used before creation resolves to the ID creation gives it")
	var explicit = compile_text(blank(), "Add a pickup named Case at (2, 2) for 1 [Fuse_X]\nAdd a key named Fuse [Fuse_X]")
	expect(explicit.get("props",{}).get("case",{}).get("item") == "Fuse_X", "an explicit ID used before creation keeps its spelling")
