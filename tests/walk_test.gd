extends SceneTree
## Play the shipped adventure through the actual input queue at a fixed tick.
##   godot --headless --fixed-fps 60 --script tests/walk_test.gd
## No physics overrides or direct writes to player, enemies or RPG state.
## Only the save API is called directly, to avoid overwriting a player's slot.

const Game = preload("res://runtime/game.gd")
const SAMPLE = "res://examples/last_relay.json"
var game
var slot = "user://walk_%s_%s.json" % [OS.get_process_id(), Time.get_ticks_usec()]
var checks = 0
var distance = 0.0
var hits = 0
var failed = false

func _initialize() -> void:
	call_deferred("_run")

func _check(ok: bool, expectation: String) -> void:
	if failed:
		return
	checks += 1
	if not ok:
		failed = true
		push_error("Walk #%d • %s (zone %s, position %s, panel %s, target %s, talk %s)" % [
			checks, expectation, game.state.data.zone, game.player.position, game.panel, game.target_id, game.state.data.talk])
		_cleanup()
		quit(1)

func _cleanup() -> void:
	for suffix in ["", ".tmp", ".bak"]:
		if FileAccess.file_exists(slot + suffix):
			DirAccess.remove_absolute(slot + suffix)

func _key(code: Key, pressed: bool) -> void:
	var ev = InputEventKey.new()
	ev.keycode = code
	ev.physical_keycode = code
	ev.pressed = pressed
	Input.parse_input_event(ev)
	Input.flush_buffered_events()

func _tap(code: Key) -> void:
	_key(code, true)
	await physics_frame
	_key(code, false)
	await physics_frame

func _wait(n: int) -> void:
	for i in n:
		await physics_frame

func _turn(heading: float, pitch: float) -> void:
	# A headless display has no captured mouse. Use the game's supported
	# keyboard look keys, quantized to the 60 Hz controller rates.
	var dx = roundi(angle_difference(game._heading, heading) * 30.0)
	var dy = roundi((pitch - game._pitch) * 48.0)
	var horizontal = KEY_LEFT if dx > 0 else KEY_RIGHT
	var vertical = KEY_PAGEUP if dy > 0 else KEY_PAGEDOWN
	if dx != 0:
		_key(horizontal, true)
	if dy != 0:
		_key(vertical, true)
	for i in maxi(absi(dx), absi(dy)):
		await physics_frame
		if i + 1 == absi(dx):
			_key(horizontal, false)
		if i + 1 == absi(dy):
			_key(vertical, false)
	await physics_frame

func _feet() -> Vector2:
	return Vector2(game.player.position.x, game.player.position.z)

func _walk(x: float, z: float) -> void:
	_check(game.panel == "", "Movement available")
	var destination = Vector2(x, z)
	var delta = destination - _feet()
	await _turn(atan2(-delta.x, -delta.y), 0.0)
	var budget = 60 + ceili(delta.length() * 25.0)
	var previous = _feet()
	_key(KEY_UP, true)
	for i in budget:
		await physics_frame
		var advance = previous.distance_to(_feet())
		if advance > 0.08:
			_check(false, "Unexpected jump during a walk")
			return
		distance += advance
		previous = _feet()
		if destination.distance_to(_feet()) < 0.36:
			break
	_key(KEY_UP, false)
	await _wait(10)
	_check(game.player.is_on_floor() and destination.distance_to(_feet()) < 0.46, "Walk to %s via colliders" % destination)

func _focus(table: String, id: String, height: float) -> void:
	var model = game.get(table).get(id)
	_check(is_instance_valid(model), "Target exists: " + id)
	if not is_instance_valid(model):
		return
	var ray = model.global_position + Vector3.UP * height - game.camera.global_position
	await _turn(atan2(-ray.x, -ray.z), atan2(ray.y, Vector2(ray.x, ray.z).length()))
	_check(game.target_id == id and game.target_table == table, "Acquire visible target " + id)
	hits += 1

func _use(table: String, id: String, height: float) -> void:
	await _focus(table, id, height)
	await _tap(KEY_E)

func _choose(number: int, expected: String) -> void:
	_check(game.panel == "dialogue" and game.hud.choice_indices.size() >= number, "Choice %d is visible" % number)
	await _tap(KEY_1 + number - 1)
	_check(game.state.data.talk == expected, "Conversation advances to " + expected)

func _pack(item: String) -> void:
	await _tap(KEY_I)
	_check(game.panel == "pack", "Open inventory")
	var label = game.state.world.items[item].name
	var button = root.gui_get_focus_owner()
	for i in 8:
		if button is Button and button.text.begins_with(label):
			break
		await _tap(KEY_DOWN)
		button = root.gui_get_focus_owner()
	_check(button is Button and button.text.begins_with(label), "Focus item " + label)
	await _tap(KEY_ENTER)
	await _tap(KEY_I)
	_check(game.panel == "", "Return to play after using " + label)

func _run() -> void:
	game = Game.new()
	game._world_path = SAMPLE
	root.add_child(game)
	await _wait(4)
	var state = game.state
	_check(game.player.is_on_floor() and game.target_id == "mara", "Spawn faces Mara on solid ground")
	await _use("actors", "mara", 1.35)
	await _choose(2, "warning")
	_check(state.data.quests.get("ledger") == "inspect", "Accept the side quest")
	await _tap(KEY_E)
	await _use("actors", "mara", 1.35)
	await _choose(1, "job")
	_check(state.data.quests.get("water") == "find", "Mara grants the release code")
	await _tap(KEY_E)
	await _use("props", "gun_case", 0.77)
	_check(state.data.inventory.get("coilgun") == 1, "Take the coilgun")
	await _pack("coilgun")
	_check(state.data.equipped.weapon == "coilgun", "Equip the coilgun")
	await _walk(0.65, 2.0)
	await _use("props", "logbook", 1.12)
	await _choose(1, "")
	_check(state.data.skills.repair == 2 and state.data.quests.get("ledger") == "learned", "Recover the missing procedure")
	await _walk(-0.8, -9.7)
	await _use("props", "milepost", 1.12)
	_check(game.panel == "note" and game._log_entry == state.world.props.milepost.text, "Read the Relay sign")
	await _tap(KEY_ESCAPE)
	await _use("props", "lift", 1.45)
	_check(state.data.zone == "basin" and _feet().distance_to(Vector2(0,7)) < 0.1, "Freight lift arrives in Glass Basin")
	await _use("actors", "ivo", 1.35)
	await _choose(1, "secret")
	_check(state.data.skills.speech == 2, "Get Ivo's promise")
	await _tap(KEY_E)
	await _use("props", "locker", 0.77)
	_check(state.data.inventory.has("vest"), "Collect the vest")
	await _pack("vest")
	_check(state.armor_rating() == 4, "Equip armor")
	# Enter the drone's sight, let it close the gap and test armor on a real hit.
	await _walk(1.5, -0.3)
	for i in 240:
		if state.data.hp < 100:
			break
		await physics_frame
	_check(state.data.hp == 95, "Watcher closes in and armor reduces a strike")
	await _focus("enemies", "watcher", 1.22)
	await _tap(KEY_SPACE)
	_check(state.data.enemy_hp.watcher == 18, "First shot deals 24 damage")
	await _tap(KEY_SPACE)
	_check(state.data.enemy_hp.watcher == 18, "Cooldown prevents rapid fire")
	await _wait(20)
	await _tap(KEY_SPACE)
	_check(state.data.dead.get("watcher",false) and state.data.inventory.has("wrap"), "Second shot earns one field wrap")
	await _pack("wrap")
	_check(state.data.hp == 100 and not state.data.inventory.has("wrap"), "Consume the dropped wrap")
	await _walk(1.0, -6.4)
	await _use("props", "cache", 0.77)
	_check(state.data.inventory.get("fuse") == 1, "Pick up the ceramic fuse")
	await _walk(0.0, 8.1)
	await _use("props", "notice", 1.12)
	_check(game.panel == "note" and game._log_entry == state.world.props.notice.text, "Read the Basin sign")
	await _tap(KEY_ESCAPE)
	await _use("props", "back", 1.45)
	_check(state.data.zone == "relay" and not game.props.has("gun_case"), "Return with pickups preserved")
	await _walk(0.35, 1.3)
	await _use("props", "med_case", 0.77)
	_check(state.data.inventory.get("wrap") == 1, "Take the medical pouch on the return trip")
	await _use("actors", "mara", 1.35)
	await _choose(2, "return_line")
	_check(state.data.quests.get("water") == "choose", "Route to the final decision")
	_check(game.quicksave(slot) == "", "Save the decision to a private slot")
	for branch in [[2,"ridge","hill_end",3,-1,55],[3,"canal","canal_end",-2,4,55],[4,"shared","both_end",2,3,95]]:
		if branch[0] != 2:
			_check(game.quickload(slot) == "", "Reload prior to " + branch[1])
			await _wait(3)
			_check(state.data.talk == "return_line" and state.data.inventory.has("fuse"), "Reload preserves choices and resources")
		await _choose(branch[0], branch[2])
		_check(state.data.quests.get("water") == branch[1], "Complete " + branch[1])
		_check(state.data.rep.keepers == branch[3] and state.data.rep.union == branch[4], "Standing updates for " + branch[1])
		_check(not state.data.inventory.has("fuse") and state.data.xp == branch[5], "Pay the fuse once and receive XP")
		await _tap(KEY_E)
		await _tap(KEY_J)
		_check(game.panel == "journal", "Open journal for " + branch[1])
		await _tap(KEY_ESCAPE)
	_cleanup()
	game.free()
	await process_frame
	print("WALK TESTS • %d checks, %.1f m walked, %d targets, 3 endings, 0 failures" % [checks, distance, hits])
	quit()
