extends SceneTree
## Exercise inputs, optional UI and route selection in a non-RPG project.
## The fixture and slot are process-private. No changes to world/game.json.
const Game = preload("res://runtime/game.gd")
const Modules = preload("res://runtime/modules.gd")
const OFF = {"combat": false, "inventory": false, "journal": false, "progression": false}
var checks := 0
var failures := 0
var game
var slot := "user://modules_%s_%s.json" % [OS.get_process_id(), Time.get_ticks_usec()]

func _initialize() -> void:
	call_deferred("_run")

func _check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(label)

func _tick() -> void:
	await physics_frame
	await physics_frame

func _key(code: Key) -> void:
	var e = InputEventKey.new()
	e.keycode = code
	e.pressed = true
	game._input(e)

func _menu() -> String:
	var lines = PackedStringArray()
	for node in game.hud._rows.get_children():
		if node is Button or node is Label:
			lines.append(node.text)
	return "\n".join(lines)

func _world() -> Dictionary:
	return {
		"version": 1, "title": "Route test", "theme": {}, "start": "start", "spawn": [0, 5],
		"zones": {"start": {"name": "Start", "style": "empty"}, "pass": {"name": "Pass"}, "end": {"name": "End"}},
		"actors": {}, "items": {}, "dialogue": {}, "quests": {}, "factions": {}, "enemies": {},
		"props": {
			"lamp": {"name": "Lamp", "kind": "lantern", "zone": "start", "pos": [0, 1]},
			"lock": {"name": "Access", "kind": "portal", "zone": "start", "pos": [3, 4],
				"to": "pass", "arrival": [0, 5], "requires": {"flags": {"lit": true}}},
			"exit": {"name": "Crossing", "kind": "portal", "zone": "pass", "pos": [0, 1], "to": "end", "arrival": [0, 5]},
			"bell": {"name": "Bell", "kind": "sphere", "zone": "end", "pos": [0, 1]}
		},
		"goals": {
			"arrive": {"name": "Finish", "steps": [
				{"on": "enter", "target": "end", "label": "Cross the pass"},
				{"on": "interact", "target": "bell", "label": "Ring the bell"}
			]},
			"light": {"name": "Ignition", "steps": [{"on": "interact", "target": "lamp", "label": "Light the lamp"}],
				"effects": {"flags": {"lit": true}}}
		}
	}

func _run() -> void:
	var w := _world()
	_check(Modules.resolve(w) == OFF, "An empty kit infers no RPG interfaces")
	_check(Modules.resolve({"items": {"rod": {"kind": "weapon"}}}).combat, "A carried weapon implies combat")
	_check(Modules.resolve({"enemies": {"a": {}}}).combat, "An enemy implies combat")
	_check(Modules.resolve({"quests": {"q": {}}}).journal, "A quest implies a journal")
	_check(Modules.resolve({"factions": {"a": {}}}).progression, "A faction implies standing")
	_check(Modules.resolve({"items": {"ticket": {"kind": "key"}}}).inventory, "An item implies a pack")
	_check(Modules.resolve({"modules": {"combat": false}}) == {"combat": false, "inventory": true, "journal": true, "progression": true}, "Explicit partial switches")
	var out = FileAccess.open(slot + ".world", FileAccess.WRITE)
	out.store_string(JSON.stringify(w))
	out.close()
	game = Game.new()
	game._world_path = slot + ".world"
	root.add_child(game)
	await _tick()
	var hud = game.hud
	var s = game.state
	_check(hud.modules == OFF and game._modules == OFF, "HUD and input agree on inferred modules")
	_check(hud.goal_id == "light" and hud.objective == "Light the lamp", "A locked future objective does not preempt an accessible one")
	_check(hud.waypoint.get("name") == "Lamp" and game.target_id == "lamp", "Textless step has bearing and interaction")
	_check(hud.target.get("verb") == "Use" and hud.target.ready, "Visible E action")
	_check(not game.fx._tool.visible and not game.fx._show, "No weapon")
	for code in [KEY_I, KEY_TAB, KEY_J, KEY_SPACE]:
		_key(code)
		_check(game.panel == "" and game._pending_action == "", "Unused key " + str(code))
	_key(KEY_ESCAPE)
	var menu := _menu()
	_check(hud._shortcuts() == "Esc   Menu", "No pack or journal hints in play")
	_check(menu.contains("Light the lamp") and menu.contains("Resume"), "Objectives stay available in pause")
	for word in ["Pack", "Attack", "Journal", "XP", "enemies", "Dialogue"]:
		_check(not menu.contains(word), "No unnecessary menu hint for " + word)
	_key(KEY_G)
	_check(not _menu().contains("Light the lamp") and _menu().contains("Show objective hints"), "A puzzle can hide the next answer in the menu")
	_key(KEY_ESCAPE)
	await _tick()
	_check(hud.objective.is_empty() and hud.waypoint.is_empty() and hud.total == 1, "Hide step text and compass markers but retain progress")
	_key(KEY_G)
	await _tick()
	_check(hud.objective == "Light the lamp" and hud.waypoint.get("name") == "Lamp", "G restores the current clue and route")
	game.interact_id("lock", "props")
	_check(s.data.zone == "start", "Gate closed before trigger")
	_key(KEY_E)
	await _tick()
	_check(game.panel == "" and s.data.flags.get("lit", false), "Textless activation avoids an empty note")
	_check(hud.goal_id == "arrive" and hud.waypoint.get("name") == "Access", "Compass routes two zones ahead")
	game.interact_id("lock", "props")
	await _tick()
	_check(s.data.zone == "pass" and hud.waypoint.get("name") == "Crossing", "Second leg of route")
	_key(KEY_E)
	await _tick()
	_check(s.data.zone == "end" and hud.done == 1 and hud.total == 2, "Entry event advances step counter")
	_check(hud.waypoint.get("name") == "Bell" and hud.objective == "Ring the bell", "Compass follows the next objective")
	_check(game.quicksave(slot).is_empty(), "Save at next step")
	_key(KEY_E)
	await _tick()
	_check(hud.goal_id == "arrive" and hud.complete and hud.done == 2 and hud.waypoint.is_empty(), "Last step shows completion")
	_check(game.quickload(slot).is_empty(), "Load earlier progress")
	await _tick()
	_check(not hud.complete and hud.done == 1 and hud.waypoint.get("name") == "Bell", "Reload restores active objective")
	w.modules = OFF.duplicate()
	w.enemies = {"drone": {"name": "Dormant", "zone": "start", "pos": [0, 4]}}
	w.items = {"tool": {"name": "Tool", "kind": "weapon"}}
	game.boot(w)
	await _tick()
	_check(game.enemies.is_empty(), "An explicit toggle suppresses hostile spawns")
	s.hurt(50)
	_check(s.data.hp == 100 and s.attack("drone") != "", "Disabled combat blocks state damage and attacks")
	w.modules.inventory = true
	game.boot(w)
	await _tick()
	s.apply_effects({"items": {"tool": 1}})
	_key(KEY_I)
	menu = _menu()
	_check(game.panel == "pack" and menu.contains("Tool"), "Standalone inventory works")
	for word in ["HP", "XP", "Damage", "Combat", "Equip"]:
		_check(not menu.contains(word), "Non-combat pack hides " + word)
	game.use_item("tool")
	_check(s.data.equipped.weapon == "", "Non-combat pack cannot equip weapons")
	game.free()
	await process_frame
	for suffix in ["", ".tmp", ".bak", ".world"]:
		if FileAccess.file_exists(slot + suffix):
			DirAccess.remove_absolute(slot + suffix)
	print("Optional modules • %d checks, %d failures" % [checks, failures])
	quit(1 if failures else 0)
