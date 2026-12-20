extends SceneTree
## Exercise the playable controller, UI, scene replacement and save file.
## This test uses a private save path and never touches the player's slot.

const Game = preload("res://runtime/game.gd")
var game
var errors := 0
var count := 0
var slot = "user://gameplay_test_%s.json" % Time.get_ticks_usec()

func _initialize() -> void:
	call_deferred("_run")

func _check(ok: bool, label: String) -> void:
	count += 1
	if not ok:
		push_error(label)
		errors += 1

func _key(code: Key) -> void:
	var e = InputEventKey.new()
	e.keycode = code
	e.pressed = true
	game._input(e)

func _warp(x: float, z: float, heading := 0.0) -> void:
	game.player.position = Vector3(x, 0, z)
	game._heading = heading
	game._pitch = 0
	game._apply_look()
	await physics_frame
	await physics_frame

func _run() -> void:
	game = Game.new()
	game._world_path = "res://examples/last_relay.json"
	root.add_child(game)
	await process_frame
	await physics_frame
	await physics_frame
	var s = game.state
	_check(game.camera.current and game.player.is_on_floor(), "Player stands in the world.")
	_check(game.target_id == "mara", "The opening interaction should be available.")
	_check(game.actors.has("mara") and not game.actors.has("ivo"), "Only the current zone has actors.")
	game.interact_id("lift")
	_check(s.data.zone == "relay", "Can't travel at a distance.")
	_key(KEY_E)
	await physics_frame
	await physics_frame
	_check(game.panel == "dialogue" and s.data.talk == "hello", "Interact key launches a conversation.")
	_check(game.hud.choice_indices == [0, 1, 8], "Future outcomes are hidden.")
	_key(KEY_2)
	_check(s.data.quests.get("ledger") == "inspect", "Keyboard selection starts a quest.")
	_key(KEY_ESCAPE)
	game.interact_id("mara")
	game.choose(0)
	_check(s.data.quests.get("water") == "find" and s.data.flags.get("assigned", false), "Second quest accepted.")
	_key(KEY_ESCAPE)
	game.interact_id("gun_case")
	_check(not game.props.has("gun_case") and s.data.inventory.get("coilgun") == 1, "Collect once and unload the model.")
	_key(KEY_I)
	game.use_item("coilgun")
	_check(s.data.equipped.weapon == "coilgun", "Equip in the pack.")
	_key(KEY_J)
	_check(game.panel == "journal", "Open the journal from the pack.")
	_key(KEY_ESCAPE)
	await _warp(2.1, 2.4)
	game.interact_id("logbook")
	game.choose(0)
	_check(s.data.skills.repair == 2 and s.data.quests.get("ledger") == "learned", "Console effect and quest stage.")
	await _warp(-1, -10)
	var former = game.region
	game.interact_id("lift")
	_check(s.data.zone == "basin" and not is_instance_valid(former), "Zone travel releases the old scene.")
	_check(game.actors.has("ivo") and not game.actors.has("mara"), "Correct zone actors.")
	await physics_frame
	await physics_frame
	game.interact_id("ivo")
	game.choose(0)
	_check(s.data.skills.speech == 2, "Talk to the runner.")
	_key(KEY_ESCAPE)
	game.interact_id("locker")
	_key(KEY_I)
	game.use_item("vest")
	_check(s.armor_rating() == 4, "Equipment modifies armor.")
	_key(KEY_ESCAPE)
	await _warp(2, -3.4)
	game._grace = 0
	if game.enemies.has("watcher"):
		game.enemies.watcher.set_meta("cooldown", 0.0)
	await physics_frame
	await physics_frame
	_check(s.data.hp == 95, "The drone strikes and armor reduces the hit.")
	_check(game.target_id == "watcher", "The player can target the drone.")
	_key(KEY_SPACE)
	await physics_frame
	await physics_frame
	_check(s.data.enemy_hp.get("watcher") == 18, "Ranged attack deals weapon damage.")
	game.attack_id("watcher")
	_check(s.data.enemy_hp.get("watcher") == 18, "Attack cooldown enforced.")
	game.attack_clock = 0
	game.attack_id("watcher")
	_check(s.data.dead.get("watcher", false) and not game.enemies.has("watcher"), "The drone leaves play.")
	_check(s.data.inventory.get("wrap") == 1, "Combat reward was granted.")
	_key(KEY_I)
	game.use_item("wrap")
	_check(s.data.hp == 100, "Healing restores health.")
	_key(KEY_ESCAPE)
	await _warp(1, -6)
	game.interact_id("cache")
	_check(s.data.inventory.get("fuse") == 1, "Recover the fuse.")
	_check(game.quicksave(slot).is_empty(), "Save at the cache.")
	await _warp(0, 8, PI)
	game.interact_id("back")
	_check(s.data.zone == "relay" and not game.props.has("gun_case"), "Return preserves taken items.")
	_check(game.quickload(slot).is_empty(), "Load the mid-quest save.")
	_check(s.data.zone == "basin" and not game.props.has("cache") and not game.enemies.has("watcher"), "Rebuild without defeated enemies or taken items.")
	_check(game.player.position.distance_to(Vector3(1, 0, -6)) < 0.1, "Restore the player's location.")
	await _warp(0, 8, PI)
	game.interact_id("back")
	await _warp(0, 5.8)
	game.interact_id("mara")
	_check(game.hud.choice_indices == [2, 3, 8], "New choices use original indices.")
	_key(KEY_2)
	_check(s.data.talk == "return_line", "Keyboard choice follows visible order.")
	game.choose(3)
	_check(s.data.quests.get("water") == "shared" and not s.data.inventory.has("fuse"), "Complete the combined requirement branch.")
	_check(s.data.rep.get("union") == 3 and s.data.rep.get("keepers") == 2, "Both faction changes persist.")
	_key(KEY_ESCAPE)
	s.hurt(1000)
	game.open_panel("death")
	_check(game.panel == "death" and game.quicksave(slot) != "", "Death cannot overwrite a live save.")
	_check(game.quickload(slot) == "" and game.panel == "" and s.data.hp > 0, "Load after death.")
	for suffix in ["", ".bak", ".tmp"]:
		if FileAccess.file_exists(slot + suffix):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(slot + suffix))
	game.free()
	await process_frame
	print("Gameplay • %d checks, %d failures" % [count, errors])
	quit(1 if errors else 0)

