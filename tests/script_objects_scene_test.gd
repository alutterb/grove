extends SceneTree
## What scripts do to objects, characters and enemies shows in the running
## game: in an ordinary zone, a streamed one, a world of pages and a simulated
## one, and after leaving, saving, loading and restarting.
const Game = preload("res://runtime/game.gd")
const Exchange = preload("res://runtime/exchange.gd")
const Residents = preload("res://runtime/residents.gd")
const State = preload("res://runtime/state.gd")
const Objects = preload("res://runtime/script_objects.gd")
const SceneArt = preload("res://runtime/scene_art.gd")
const Store = preload("res://addons/grove/workspace.gd")
const Imported = preload("res://addons/grove/import_mesh.gd")

var checks = 0
var failures = 0
var path = "user://script-objects-play-%d.json" % Time.get_ticks_usec()

func _init(): run.call_deferred()

func check(ok:bool,label:String) -> bool:
	checks+=1
	if not ok:
		failures+=1
		printerr("FAILED: ",label)
	return ok

func run():
	await shows()
	await returns()
	await walks()
	await fights()
	await looks()
	await loot()
	await whereabouts()
	await streams()
	await pages()
	await textures()
	await residents()
	await ways()
	await uses()
	var folder = ProjectSettings.globalize_path("user://")
	for name in DirAccess.get_directories_at(folder):
		if not name.begins_with(path.get_file()): continue
		for file in DirAccess.get_files_at(folder.path_join(name)): DirAccess.remove_absolute(folder.path_join(name).path_join(file))
		DirAccess.remove_absolute(folder.path_join(name))
	for file in DirAccess.get_files_at(folder):
		if file.begins_with(path.get_file()): DirAccess.remove_absolute(folder.path_join(file))
	print("Script objects in play · %d checks, %d failures"%[checks,failures])
	quit(int(failures>0))

# A door, a friend, a wolf that never notices anybody and a way to the cave.
func valley() -> Dictionary:
	var w = Store.blank()
	w.zones.cave = {"name":"Cave","style":"empty"}
	w.items.pelt = {"name":"Pelt","kind":"key"}
	w.props.door = {"name":"Door","zone":"main","kind":"wall","pos":[0,-4],"color":"#884422"}
	w.props.sign = {"name":"Sign","zone":"main","kind":"sign","pos":[4,3],"text":"North"}
	w.props.gate = {"name":"Gate","zone":"main","kind":"portal","pos":[0,5],"to":"cave","arrival":[0,0]}
	w.props.back = {"name":"Back","zone":"cave","kind":"portal","pos":[0,-2],"to":"main","arrival":[0,7]}
	w.actors.ilo = {"name":"Ilo","zone":"main","pos":[-4,4],"color":"#3366aa"}
	w.enemies.wolf = {"name":"Wolf","zone":"main","pos":[8,-8],"hp":30,"range":0,"drops":{"pelt":1}}
	return w

func boot(w:Dictionary, source:String):
	w.scripts = {"probe":{"name":"Probe","source":source}}
	check(Store.export_world(w,path) == "", "Publish the game")
	var g = Game.new()
	g._world_path = path
	root.add_child(g)
	for i in 6: await physics_frame
	check(g._active, "Boot the game · " + g.state.script_error + g.partition_error)
	return g

func press(g, code:int):
	for pressed in [true,false]:
		var event = InputEventKey.new()
		event.keycode = code
		event.physical_keycode = code
		event.pressed = pressed
		Input.parse_input_event(event)
		Input.flush_buffered_events()
	for i in 2: await physics_frame
	return g

# Whatever the scene shows that the session does not say, or the reverse.
# Streaming may leave out what is far away. Characters may still be walking.
func wrong(g) -> Array:
	var out = []
	var state = g.state
	for table in Objects.TABLES:
		var nodes = g.get(table)
		for id in nodes:
			if not state.world[table].has(id): out.append(id + " is drawn but gone")
		for id in state.world[table]:
			var due = Objects.zone_of(state, table, id) == state.data.zone and not state.data.dead.has(id) and not state.data.taken.has(id)
			if not nodes.has(id):
				var at = Objects.place(state, table, id)
				if due and (not g.stream or Vector2(at[1],at[2]).distance_to(Vector2(g.player.position.x,g.player.position.z)) < 6): out.append(id + " is missing")
				continue
			if not due:
				out.append(id + " is still drawn")
				continue
			var spot = Objects.place(state, table, id)
			var node = nodes[id]
			if Vector2(node.position.x, node.position.z).distance_to(Vector2(spot[1], spot[2])) > 0.05: out.append("%s stands at %s, not %s" % [id, node.position, spot])
			if (table == "props" or Objects.edit(state, table, id).has("yaw")) and absf(angle_difference(node.rotation.y, deg_to_rad(state.world[table][id].get("yaw",0)))) > 0.01: out.append(id + " faces elsewhere")
	return out

func colors(node:Node) -> Array:
	var found = []
	for part in node.find_children("*","MeshInstance3D",true,false):
		for i in part.mesh.get_surface_count():
			var paint = part.mesh.surface_get_arrays(i)[Mesh.ARRAY_COLOR]
			if paint: found.append(hash(paint))
			var material = part.get_active_material(i)
			if material is BaseMaterial3D: found.append(material.albedo_color.to_html())
	return found

const EACH = "\tfor id in [\"door\", \"ilo\", \"wolf\"]:\n\t\t"
const HANDS = "var made = []\non key \"1\":\n" + EACH + "hide(id)\non key \"2\":\n" + EACH + "show(id)\non key \"3\":\n\tmove(\"door\", \"main\", 3, -3)\n\tmove(\"ilo\", \"main\", -6, 0)\n\tmove(\"wolf\", \"main\", -8, -8)\n" + EACH + "turn(id, 90)\non key \"4\":\n" + EACH + "set_color(id, \"#ff0000\")\non key \"5\":\n" + EACH + "made += [spawn(id, \"main\", 2 * len(made) - 6, -10)]\non key \"6\":\n" + EACH + "move(id, \"cave\", -4, len(id))\non key \"7\":\n" + EACH + "damage(id, 999)\non key \"8\":\n\tfor id in made:\n\t\tmove(id, \"main\", 9, len(id))\n\t\tturn(id, 45)\n\t\tset_color(id, \"#00ff00\")\n\t\thide(id)\n\t\tshow(id)\non key \"9\":\n\tmove_to(\"cave\", 0, 0)\non key \"m\":\n\tmove_to(\"main\", 0, 7)\n"

# Every kind of change, on one of each kind of thing and on copies.
func shows():
	var g = await boot(valley(), HANDS)
	check(wrong(g).is_empty(), "The zone starts as written · " + str(wrong(g)))
	await press(g, KEY_1)
	check(wrong(g).is_empty() and not g.props.has("door") and not g.actors.has("ilo") and not g.enemies.has("wolf"), "Hidden things leave the scene · " + str(wrong(g)))
	await press(g, KEY_2)
	check(wrong(g).is_empty() and g.props.has("door") and g.actors.has("ilo") and g.enemies.has("wolf"), "Shown things come back · " + str(wrong(g)))
	var before = {"door":colors(g.props.door),"ilo":colors(g.actors.ilo),"wolf":colors(g.enemies.wolf)}
	await press(g, KEY_3)
	for i in 30: await physics_frame
	check(wrong(g).is_empty(), "Moved and turned things are there · " + str(wrong(g)))
	await press(g, KEY_4)
	check(wrong(g).is_empty() and colors(g.props.door) != before.door and colors(g.actors.ilo) != before.ilo and colors(g.enemies.wolf) != before.wolf, "Recoloured things change color where they stand · " + str(wrong(g)))
	await press(g, KEY_5)
	check(wrong(g).is_empty() and g.props.size() == 4 and g.actors.size() == 2 and g.enemies.size() == 2, "Copies appear · " + str(wrong(g)))
	await press(g, KEY_8)
	for i in 30: await physics_frame
	check(wrong(g).is_empty(), "Copies follow every function too · " + str(wrong(g)))
	await press(g, KEY_6)
	check(wrong(g).is_empty() and not g.props.has("door"), "Things moved to another zone leave · " + str(wrong(g)))
	await press(g, KEY_9)
	check(wrong(g).is_empty() and g.state.data.zone == "cave" and g.props.has("door") and g.actors.has("ilo") and g.enemies.has("wolf"), "They are in that zone · " + str(wrong(g)))
	await press(g, KEY_7)
	check(wrong(g).is_empty() and not g.enemies.has("wolf") and g.props.has("door") and g.actors.has("ilo") and g.hud.message.begins_with("Wolf down"), "An enemy a script defeats falls, others stay · " + g.hud.message + str(wrong(g)))
	g.free()

# Leaving and entering, saving, loading and restarting.
func returns():
	var g = await boot(valley(), HANDS)
	for key in [KEY_3, KEY_4, KEY_5]: await press(g, key)
	for i in 30: await physics_frame
	var world = g.state.world.duplicate(true)
	await press(g, KEY_9)
	check(wrong(g).is_empty() and g.state.data.zone == "cave", "The next zone is clean · " + str(wrong(g)))
	await press(g, KEY_M)
	check(wrong(g).is_empty() and g.state.world == world and g.actors.size() == 2, "Everything is as the script left it on return · " + str(wrong(g)))
	check(g.quicksave(path + ".slot") == "", "Save in play")
	for key in [KEY_1, KEY_5, KEY_6]: await press(g, key)
	check(wrong(g).is_empty(), "More changes after the save · " + str(wrong(g)))
	check(g.quickload(path + ".slot") == "" and g.state.world == world, "Load it")
	for i in 2: await physics_frame
	check(wrong(g).is_empty(), "The scene shows the loaded game · " + str(wrong(g)))
	g.open_panel("pause")
	g._on_command("restart", "")
	for i in 2: await physics_frame
	check(wrong(g).is_empty() and g.state.data.objects.is_empty() and g.actors.size() == 1 and g.state.world.props.door.color == "#884422", "A restart begins with the authored game · " + str(wrong(g)))
	g.free()

func hold(code:int, down:bool):
	var event = InputEventKey.new()
	event.keycode = code
	event.physical_keycode = code
	event.pressed = down
	Input.parse_input_event(event)
	Input.flush_buffered_events()

# How far the player walks forward in two seconds, and the companion's steps.
func stroll(source:String) -> Dictionary:
	var w = valley()
	for id in ["door","gate","sign"]: w.props.erase(id)
	w.props.erase("back")
	w.actors.ilo.pos = [0,10]
	var g = await boot(w, source)
	var longest = 0.0
	hold(KEY_W, true)
	for i in 120:
		var was = g.actors.ilo.position
		await physics_frame
		longest = maxf(longest, was.distance_to(g.actors.ilo.position))
	hold(KEY_W, false)
	var result = {"walked":7 - g.player.position.z, "aside":absf(g.player.position.x), "longest":longest, "gap":g.actors.ilo.position.distance_to(g.player.position), "wrong":g.state.script_error}
	g.free()
	return result

# The companion from docs/SCRIPTS.md, a step on every tick.
func walks():
	var alone = await stroll("on key \"1\":\n\tpass")
	var with = await stroll(FileAccess.get_file_as_string("res://docs/SCRIPTS.md").get_slice("```text\n", 2).get_slice("```", 0))
	check(alone.walked > 5 and with.gap < 3.2 and with.wrong == "", "A companion keeps up with the player · " + str(with))
	check(with.longest < 0.2, "It walks there and does not jump · " + str(with.longest))
	check(absf(with.walked - alone.walked) < 0.2, "It does not slow the player down · %s, alone %s" % [with, alone])
	with = await stroll("on tick:\n\tvar you = where(\"player\")\n\tmove(\"ilo\", you[0], you[1], you[2])")
	check(with.walked > alone.walked * 0.9 and with.aside < 0.5, "Not even one placed right on the player · %s, alone %s" % [with, alone])

# Enemies move by themselves, so where() follows them and a moved one hunts on.
func fights():
	var w = valley()
	w.enemies.wolf.range = 30
	w.props.erase("door")
	w.actors.ilo.patrol = [[-4,-6],[-4,4]]
	var g = await boot(w, "var seen = []\nvar friend = []\nvar pup = \"\"\non tick:\n\tseen = where(\"wolf\")\n\tfriend = where(\"ilo\")\non key \"1\":\n\tmove(\"wolf\", \"main\", -6, 7)\non key \"2\":\n\thide(\"wolf\")\non key \"3\":\n\tshow(\"wolf\")\non key \"4\":\n\tset_color(\"wolf\", \"#00ff00\")\non enter cave:\n\tpup = spawn(\"wolf\", \"cave\", 3, 3)\non defeat wolf:\n\tsay(\"One less\")")
	for i in 60: await physics_frame
	var wolf = g.enemies.wolf
	var seen = g.state.data.scripts.probe.seen
	check(wolf.position.distance_to(Vector3(8,0,-8)) > 0.5 and Vector2(seen[1],seen[2]).distance_to(Vector2(wolf.position.x,wolf.position.z)) < 0.2, "where follows a hunting enemy · %s %s" % [seen, wolf.position])
	for i in 60: await physics_frame
	var friend = g.state.data.scripts.probe.friend
	check(friend[2] < 3.8 and Vector2(friend[1],friend[2]).distance_to(Vector2(g.actors.ilo.position.x,g.actors.ilo.position.z)) < 0.2, "And a walking character · %s %s" % [friend, g.actors.ilo.position])
	await press(g, KEY_1)
	check(is_same(wolf, g.enemies.wolf) and wolf.position.distance_to(Vector3(-6,0,7)) < 0.3, "A script puts it somewhere else")
	for i in 60: await physics_frame
	var near = wolf.position.distance_to(g.player.position)
	check(near < 5, "It hunts on from there · " + str(near))
	var at = wolf.position
	var pose = [wolf.transform, wolf.get_meta("cooldown")]
	g.state.run_scripts([["key","4"]])
	g._after_scripts()
	wolf = g.enemies.wolf
	check(absf(pose[0].basis.get_euler().y) > 0.2 and pose == [wolf.transform, wolf.get_meta("cooldown")], "A new color leaves it facing the player where it is · %s %s" % [pose, wolf.transform])
	await press(g, KEY_2)
	for i in 30: await physics_frame
	await press(g, KEY_3)
	check(wrong(g).is_empty() and g.enemies.wolf.position.distance_to(at) < 0.5, "Shown again, it is where it was hidden · %s %s" % [g.enemies.wolf.position, at])
	g.player.position = Vector3(0,0,6.5)
	g.interact_id("gate")
	for i in 3: await physics_frame
	check(g.state.data.zone == "cave" and g.enemies.size() == 1 and g.state.data.scripts.probe.pup != "", "An enemy appears when the zone is entered · " + str(g.enemies.keys()))
	check(g.state.data.scripts.probe.friend == ["main",-4.0,4.0], "Someone who walks a route begins it again when the player returns, and where says so · " + str(g.state.data.scripts.probe.friend))
	g.state.data.enemy_hp[g.state.data.scripts.probe.pup] = 1
	g._land_attack(g.state.data.scripts.probe.pup, 5)
	for i in 3: await physics_frame
	check(g.enemies.is_empty() and "One less" in g.hud.message and g.state.data.inventory == {"pelt":1}, "The player defeats it like any other · " + g.hud.message)
	g.free()

# An enemy can look like a character, an object, a custom shape or a Godot
# scene, which keeps its own colors. Scripts treat them and their copies alike.
func looks():
	var store = DirAccess.dir_exists_absolute(SceneArt.DIRECTORY)
	var file = "res://world/script_objects_%d.tscn" % OS.get_process_id()
	FileAccess.open(file, FileAccess.WRITE).store_string("[gd_scene format=3]\n[sub_resource type=\"BoxMesh\" id=\"1\"]\n[node name=\"Idol\" type=\"MeshInstance3D\"]\nmesh = SubResource(\"1\")\n")
	var scene = Imported.read_scene(file).mesh
	var forms = {"drone":{},"person":{"kind":"actor"},"pilot":{"rig":{"body":"tall","style":"pilot"}},"crate":{"kind":"crate"},"slab":{"box_size":[1,2,1],"finish":{"pattern":"copper"}},"vase":{"mesh":{"profile":"vase"}},"idol":{"mesh":scene}}
	var w = valley()
	w.enemies = {}
	for id in forms: w.enemies[id] = {"name":id,"zone":"main","pos":[3 * w.enemies.size() - 9,-8],"hp":30,"range":0}.merged(forms[id])
	var g = await boot(w, "var made = []\non key \"1\":\n\tfor id in %s:\n\t\tmade += [spawn(id, \"main\", 3 * len(made) - 9, -12)]\non key \"2\":\n\tfor id in made:\n\t\tmove(id, \"main\", where(id)[1], -16)\n\t\tturn(id, 90)\n\t\tset_color(id, \"gray\")\non key \"3\":\n\tfor id in made:\n\t\thide(id)\n\t\tdamage(id, 10)\n\t\tshow(id)\non key \"4\":\n\tfor id in made:\n\t\tdamage(id, 20)" % JSON.stringify(forms.keys()))
	var shape = func(node): return [node.has_node("Rotorcraft"), node.get_meta("hit_box", false), node.find_children("*","MeshInstance3D",true,false).map(func(part): return part.mesh.get_aabb())]
	var paint = func(node): return node.get_meta("grove_finish_spec").get("tint") if node.has_meta("grove_finish_spec") else colors(node)
	var before = {}
	for id in forms: before[id] = paint.call(g.enemies[id])
	await press(g, KEY_1)
	var made = g.state.data.scripts.probe.made
	check(wrong(g).is_empty() and made.size() == 7 and g.enemies.size() == 14, "Every look can be copied · " + str(wrong(g)))
	for i in made.size(): check(shape.call(g.enemies[made[i]]) == shape.call(g.enemies[forms.keys()[i]]), made[i] + " looks like its original")
	await press(g, KEY_2)
	check(wrong(g).is_empty(), "And moved and turned · " + str(wrong(g)))
	for i in made.size():
		var id = forms.keys()[i]
		check((paint.call(g.enemies[made[i]]) != before[id]) == (id != "idol") and paint.call(g.enemies[id]) == before[id], made[i] + " alone changes color")
	await press(g, KEY_3)
	check(wrong(g).is_empty() and made.all(func(id): return g.enemies.has(id) and g.state.data.enemy_hp[id] == 20), "Hidden, hurt and shown again · " + str(wrong(g)))
	await press(g, KEY_4)
	check(wrong(g).is_empty() and g.enemies.size() == 7 and g.enemies.has_all(forms.keys()) and g.state.script_error == "", "Defeated by a script · " + g.state.script_error + str(wrong(g)))
	for id in forms: g._land_attack(id, 30)
	check(wrong(g).is_empty() and g.enemies.is_empty(), "The originals still fall to the player · " + str(wrong(g)))
	g.free()
	for used in [file, SceneArt.path(scene.sha256)]: DirAccess.remove_absolute(used)
	if not store:
		DirAccess.remove_absolute(SceneArt.DIRECTORY + "/.gdignore")
		DirAccess.remove_absolute(SceneArt.DIRECTORY)

# Loot: a hidden pickup is the pattern for one that appears where an enemy fell.
func loot():
	var w = valley()
	w.items.gem = {"name":"Gem","kind":"misc"}
	w.props.gem = {"name":"Gem","zone":"main","kind":"pickup","item":"gem","pos":[30,30]}
	var g = await boot(w, "var drop = \"\"\non start:\n\thide(\"gem\")\non key \"1\":\n\tmove(\"wolf\", \"main\", 2, 5)\n\tdamage(\"wolf\", 999)\non defeat wolf:\n\tvar at = where(\"wolf\")\n\tdrop = spawn(\"gem\", at[0], at[1], at[2])")
	await press(g, KEY_1)
	var drop = g.state.data.scripts.probe.drop
	check(wrong(g).is_empty() and g.props.has(drop) and g.props[drop].position.distance_to(Vector3(2,0,5)) < 0.1, "Loot appears where the enemy fell · %s %s" % [drop, wrong(g)])
	g.player.position = Vector3(2,0,6)
	g.interact_id(drop)
	for i in 3: await physics_frame
	check(g.state.data.inventory.get("gem") == 1 and not g.props.has(drop) and wrong(g).is_empty(), "The player takes it · %s" % g.state.data.inventory)
	check(g.quicksave(path + ".loot") == "" and g.quickload(path + ".loot") == "" and not g.props.has(drop) and g.state.data.inventory.get("gem") == 1, "And has it after loading")
	g.free()

# Streaming loads what is near. What a script touched stays loaded while the
# player is in the zone, wherever it is, and is never loaded where it was.
# Every part of the game that asks where something is gets the session's
# answer: while it is there, hidden, shown again, in another zone and back.
func whereabouts():
	for streaming in [false, true]:
		var w = valley()
		w.simulation = {"start":600,"rate":1.0,"navigation":true}
		if streaming: w.simulation.merge({"extent":64,"streaming":{"enabled":true,"size":8,"radius":1,"prefetch":1,"budget":4}})
		w.actors.ilo.mind = {"radius":40,"witnesses":{"knock":{"on":"interact","target":"sign","change":5}}}
		w.items.coin = {"name":"Coin","kind":"misc"}
		var stall = {"recipes":{"pelt":{"count":1,"ingredients":{"coin":1}}}}
		w.exchange = {"stations":{"props.door":stall,"actors.ilo":stall}}
		var each = "\tfor id in [\"door\", \"ilo\", \"wolf\", \"gate\"]:\n\t\t"
		var g = await boot(w, "on key \"1\":\n" + each + "hide(id)\non key \"2\":\n" + each + "show(id)\non key \"3\":\n" + each + "move(id, \"cave\", 3, 3)\non key \"4\":\n" + each + "move(id, \"main\", 2, 4)")
		var s = g.state
		var asks = {
			"using": func(): return s.interact("door") == "",
			"talking": func(): return s.talk_to("ilo") == "",
			"fighting": func(): return s.attack("wolf", 1) == "",
			"trading at an object": func(): return Exchange._access(s, "props", "door") == "",
			"trading with a character": func(): return Exchange._access(s, "actors", "ilo") == "",
			"witnessing": func():
				s.data.memories.ilo.seen = {}
				Residents.observe(s, [["interact","sign"]], "main", [0,0])
				return s.data.memories.ilo.seen.has("knock"),
			"ways to another zone": func(): return g._routes().has("cave"),
		}
		for thing in [["props","door","interact"],["actors","ilo","talk"],["enemies","wolf","defeat"],["props","gate","interact"]]:
			asks["drawing " + thing[1]] = func(): return g.get(thing[0]).has(thing[1])
			asks["pointing to " + thing[1]] = func(): return g._route({"on":thing[2],"target":thing[1]}, g._routes()) == {"table":thing[0],"id":thing[1]}
		if streaming: asks["loading"] = func():
			g.stream._reconcile_actors(g, {"ilo":true})
			return g.actors.has("ilo") or g.stream._incoming.has("ilo")
		for step in [["there",0,true],["hidden",KEY_1,false],["shown",KEY_2,true],["in the cave",KEY_3,false],["back",KEY_4,true]]:
			if step[1]: await press(g, step[1])
			for i in 20: await physics_frame
			for ask in asks: check(asks[ask].call() == step[2], "%s, %s%s · %s" % [ask, step[0], ", streamed" if streaming else "", s.script_error])
		g.free()

func streams():
	var w = valley()
	w.simulation = {"start":600,"rate":1.0,"navigation":true,"extent":64,"streaming":{"enabled":true,"size":8,"radius":1,"prefetch":1,"budget":4}}
	for x in 5:
		w.props["lamp%d" % x] = {"name":"Lamp","zone":"main","kind":"lantern","pos":[-40,8*x-16]}
		w.actors["guard%d" % x] = {"name":"Guard","zone":"main","pos":[-44,8*x-16]}
		w.enemies["fox%d" % x] = {"name":"Fox","zone":"main","pos":[-48,8*x-16],"range":0}
	var source = ""
	for n in 5:
		source += "on key \"%d\":\n\tfor id in [\"lamp\", \"guard\", \"fox\"]:\n\t\t%s\n" % [n+1, ["move(id + \"0\", \"main\", 2, 2)","turn(id + \"1\", 90)","hide(id + \"2\")","set_color(id + \"3\", \"#ff0000\")","spawn(id + \"4\", \"main\", -40, 30)"][n]]
	var g = await boot(w, source)
	check(wrong(g).is_empty() and not g.props.has("lamp0") and not g.actors.has("guard0") and not g.enemies.has("fox0"), "Far things are not loaded · " + str(wrong(g)))
	for key in [KEY_1, KEY_2, KEY_3, KEY_4, KEY_5]: await press(g, key)
	for i in 30: await physics_frame
	check(wrong(g).is_empty() and g.props.has("lamp0") and g.actors.has("guard0") and g.enemies.has("fox0"), "What a script brings near is loaded · " + str(wrong(g)))
	for spot in [Vector3(-44,0,0), Vector3(40,0,40), Vector3(-44,0,0), Vector3(0,0,7)]:
		g.player.position = spot
		for i in 40: await physics_frame
		check(wrong(g).is_empty(), "Streaming agrees with the session at %s · %s" % [spot, wrong(g)])
		var kept = []
		for kind in [["props","lamp"],["actors","guard"],["enemies","fox"]]:
			var nodes = g.get(kind[0])
			if not nodes.has(kind[1] + "0") or not nodes.has(kind[1] + "1") or not nodes.keys().any(func(id): return "4#" in id): kept.append(kind[0] + " unloaded")
			if nodes.has(kind[1] + "2"): kept.append(kind[0] + " hidden one loaded")
		check(kept.is_empty(), "What a script touched stays loaded at %s · %s" % [spot, kept])
	g.free()

# Worlds of pages keep only a short record of what is not loaded.
func pages():
	var w = valley()
	w.partition = {"size":16,"cache":1,"prefetch":0}
	w.props.door.merge({"text":"It is heavy.","hp":250})
	w.props.crate = {"name":"Crate","zone":"cave","kind":"crate","pos":[4,4],"text":"Full of nails.","hp":70,"finish":{"pattern":"copper","seed":4}}
	var g = await boot(w, HANDS + "var seen = []\non key \"n\":\n\tseen = [health(\"door\"), health(\"crate\")]\non key \"b\":\n\tset_color(\"crate\", \"#0000ff\")\n\tmade += [spawn(\"crate\", \"main\", 2, 2)]")
	check(g.partition_stats().enabled, "The world is made of pages")
	for key in [KEY_3, KEY_4, KEY_5]: await press(g, key)
	for i in 30: await physics_frame
	var twin = g.state.data.scripts.probe.made[0]
	await press(g, KEY_N)
	check(g.props.has("door") and not g.props.has("crate") and g.state.data.scripts.probe.seen == [250.0,70.0], "health reads a loaded and an unloaded object · " + str(g.state.data.scripts.probe.seen))
	check(wrong(g).is_empty() and g.state.world.props[twin].text == "It is heavy." and g.state.world.props.door.text == "It is heavy." and g.state.world.props.door.color == "#ff0000", "A changed object and a copy keep their full record · " + g.partition_error + str(wrong(g)))
	await press(g, KEY_1)
	check(wrong(g).is_empty() and not g.state.world.props.door.has("text"), "An unloaded object lets its full record go")
	for key in [KEY_2, KEY_B]: await press(g, key)
	var crate = g.state.data.scripts.probe.made[-1]
	check(wrong(g).is_empty() and g.state.world.props[crate].text == "Full of nails." and g.state.world.props[crate].finish.tint == "#0000ff", "A copy from another zone loads its page · " + g.partition_error)
	await press(g, KEY_9)
	check(wrong(g).is_empty() and g.props.has("crate") and g.partition_error == "" and g.state.world.props.crate.finish.tint == "#0000ff", "So does a changed object there · " + g.partition_error + str(wrong(g)))
	await press(g, KEY_N)
	check(not g.props.has("door") and g.props.has("crate") and g.state.data.scripts.probe.seen == [250.0,70.0], "And the same once the other one is loaded · " + str(g.state.data.scripts.probe.seen))
	check(g.quicksave(path + ".page") == "" and g.quickload(path + ".page") == "" and wrong(g).is_empty(), "Save and load · " + g.partition_error)
	for key in [KEY_M, KEY_5]: await press(g, key)
	var later = g.state.data.scripts.probe.made[-3]
	check(g.props.has(later) and g.state.load_game(path + ".page") == "" and not g.state.world.props.has(later), "A load forgets copies made after the save")
	g.rebuild_zone()
	g.open_panel("pause")
	g._on_command("restart", "")
	for i in 2: await physics_frame
	check(wrong(g).is_empty() and g._active and g.props.size() == 3 and not g.state.world.props.crate.has("text"), "Restart · " + g.partition_error + str(wrong(g)))
	g.free()

# Streamed textures load by distance, so they follow an object that moves.
func textures():
	var w = valley()
	w.textures = {"size":64,"layers":8,"budget_kib":256,"radius":8,"uploads":2}
	w.props.urn = {"name":"Urn","zone":"main","kind":"crate","pos":[40,40],"finish":{"pattern":"copper","seed":4}}
	var g = await boot(w, "on key \"1\":\n\tmove(\"urn\", \"main\", 0, 4)\non key \"2\":\n\tmove(\"urn\", \"main\", 1, 4)\non key \"3\":\n\tmove(\"urn\", \"main\", 40, 40)")
	for i in 60: await process_frame
	check(g.texture_stats().get("bound") == 0, "A far object has no streamed texture · " + str(g.texture_stats()))
	await press(g, KEY_1)
	for i in 2000:
		if g.texture_stats().bound: break
		await process_frame
		OS.delay_msec(1)
	check(g.texture_stats().bound == 1, "Brought near, it gets one · " + str(g.texture_stats()))
	g.state.run_scripts([["key","2"]])
	g._after_scripts()
	check(g.texture_stats().bound == 1 and wrong(g).is_empty(), "A step keeps it, so nothing flashes")
	await press(g, KEY_3)
	for i in 60: await process_frame
	check(g.texture_stats().bound == 0, "Taken away, it lets go · " + str(g.texture_stats()))
	g.free()

# In a simulated world characters live in the simulation.
func residents():
	var w = valley()
	w.simulation = {"start":600,"rate":1.0,"navigation":true}
	w.actors.ilo.patrol = [[-4,4],[-4,-6]]
	var g = await boot(w, HANDS + "on key \"b\":\n\tturn(\"ilo\", 180)\non key \"c\":\n\thide(\"ilo\")")
	for i in 180: await physics_frame
	var at = g.actors.ilo.position
	check(at.z < 3.9 and wrong(g).is_empty(), "Ilo walks a route · " + str(at))
	await press(g, KEY_C)
	check(not g.actors.has("ilo") and wrong(g).is_empty(), "Hidden people leave the scene")
	for i in 60: await physics_frame
	await press(g, KEY_2)
	check(g.actors.has("ilo") and wrong(g).is_empty(), "And come back into their routine · " + str(wrong(g)))
	await press(g, KEY_3)
	for i in 60: await physics_frame
	check(g.actors.ilo.position.distance_to(Vector3(-6,0,0)) < 0.1 and wrong(g).is_empty(), "A placed person stays there · " + str(wrong(g)))
	for key in [KEY_5, KEY_9, KEY_6]: await press(g, key)
	check(g.state.data.zone == "cave" and g.actors.has("ilo") and wrong(g).is_empty(), "Someone brought to the player's zone appears · " + str(wrong(g)))
	g.free()

# A wall a script puts in the way stops enemies and residents. Without it they
# find their way through.
func ways():
	var w = valley()
	w.simulation = {"start":600,"rate":1.0,"navigation":true}
	for id in ["gate","back"]: w.props.erase(id)
	w.spawn = [4,4.8]
	# A yard around the wolf and Ilo, 12 by 12 metres, open to the south.
	w.props.door = {"name":"Door","zone":"main","kind":"box","pos":[30,30],"box_size":[12,3,0.4]}
	for side in [["north",[0,-14],[12.4,3,0.4]],["west",[-6,-8],[0.4,3,12]],["east",[6,-8],[0.4,3,12]]]:
		w.props[side[0]] = {"name":side[0],"zone":"main","kind":"box","pos":side[1],"box_size":side[2]}
	w.actors.ilo.merge({"pos":[2,-10],"schedule":[{"at":0,"zone":"main","pos":[10,4],"activity":"Out"}]}, true)
	w.enemies.wolf = {"name":"Wolf","zone":"main","pos":[-2,-8],"hp":30,"range":40,"tactics":{"style":"rush","memory":60}}
	for leave in ["", "\n\tmove_to(\"cave\", 0, 0)"]:
		var g = await boot(w, "on key \"1\":\n\tmove(\"door\", \"main\", 0, -2)\non key \"2\":\n\thide(\"door\")" + leave + "\non use sign:\n\tmove(\"door\", \"main\", 30, 30)\n\tspawn(\"door\", \"main\", 34, 34)")
		await press(g, KEY_1)
		for i in 480: await physics_frame
		check(g.enemies.wolf.position.z < -2 and g.state.data.sim.actors.ilo.pos[1] < -2, "Nobody passes the closed door · %s %s" % [g.enemies.wolf.position, g.state.data.sim.actors.ilo.pos])
		check(g.quicksave(path + ".way") == "", "Save behind the closed door")
		await press(g, KEY_2)
		for i in 480: await physics_frame
		check((leave or g.enemies.wolf.position.z > -2) and g.state.data.sim.actors.ilo.pos[1] > -2, "The open door lets them out%s · %s %s" % [", also once the player has left" if leave else "", g.enemies.keys(), g.state.data.sim.actors.ilo.pos])
		check(g.quickload(path + ".way") == "" and wrong(g).is_empty(), "Load it")
		for i in 2: await physics_frame
		g.interact_id("sign")
		check(g.panel == "note" and g.state.world.props.size() == 6 and g.quickload(path + ".way") == "" and g.panel == "" and wrong(g).is_empty(), "Load it again while a note hides what a script just did")
		for i in 480: await physics_frame
		check(g.enemies.wolf.position.z < -2 and g.state.data.sim.actors.ilo.pos[1] < -2, "The door is closed again after loading · %s %s" % [g.enemies.wolf.position, g.state.data.sim.actors.ilo.pos])
		g.free()

# A thing with nothing to say answers E when a script listens for it, and so
# does its copy. The goal marker follows what a script moves on a tick.
func uses():
	var w = valley()
	w.props = {"gate":w.props.gate,"back":w.props.back,"lever":{"name":"Lever","zone":"main","kind":"box","pos":[0,3.2]},"post":{"name":"Post","zone":"main","kind":"box","pos":[9,9]}}
	w.goals = {"see":{"name":"See","steps":[{"on":"interact","target":"post","label":"Look at the post"}]}}
	w.spawn = [0,5]
	var g = await boot(w, "var pulls = 0\nvar wish = \"\"\nvar door = \"\"\non key \"3\":\n\tdoor = spawn(\"gate\", \"main\", 6, 6)\non use lever:\n\tpulls += 1\non key \"1\":\n\thide(\"lever\")\n\tspawn(\"lever\", \"main\", 0, 3.2)\n\twish = \"hide\"\non key \"2\":\n\twish = \"move\"\non tick:\n\tif wish == \"hide\":\n\t\thide(\"post\")\n\tif wish == \"move\":\n\t\tshow(\"post\")\n\t\tmove(\"post\", \"cave\", 3, 3)\n\twish = \"\"")
	for i in 3: await physics_frame
	await press(g, KEY_E)
	check(g.state.data.scripts.probe.pulls == 1, "E uses a plain object a script listens for · " + str(g.target_id))
	check(g._waypoint == {"table":"props","id":"post"}, "The marker starts on the post · " + str(g._waypoint))
	await press(g, KEY_1)
	for i in 6: await physics_frame
	check(g._waypoint.is_empty(), "The marker leaves a hidden object · " + str(g._waypoint))
	await press(g, KEY_E)
	check(g.state.data.scripts.probe.pulls == 2, "E uses the copy · " + str(g.target_id))
	await press(g, KEY_2)
	for i in 6: await physics_frame
	check(g._waypoint == {"table":"props","id":"gate"}, "The marker points the way to its new zone · " + str(g._waypoint))
	await press(g, KEY_3)
	for i in 6: await physics_frame
	g.player.position = Vector3(6,0,7)
	g.interact_id(g.state.data.scripts.probe.door)
	for i in 3: await physics_frame
	check(g.state.data.zone == "cave" and wrong(g).is_empty() and g.props.has("post"), "The copy of a portal leads to the same zone · " + g.state.data.zone)
	g.free()
