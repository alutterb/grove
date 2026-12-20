extends "res://tests/walk_test.gd"
## Recompile each short brief every run, then load it through the same JSON
## boundary as a real project. All motion and interaction use keyboard input.
## Run with godot --headless --fixed-fps 60 --script tests/district_walk_test.gd
const Brief = preload("res://addons/grove/brief.gd")
const Store = preload("res://addons/grove/workspace.gd")

func _run() -> void:
	for stem in ["glass_choir", "salt_line"]:
		var source = FileAccess.get_file_as_string("res://examples/" + stem + ".brief.txt")
		var compiled = Brief.compile(source, Store.blank())
		if compiled.has("error"):
			push_error(stem + " failed to compile. " + compiled.error)
			quit(1)
			return
		# The generated game and save slot stay in a unique scratch location.
		var temp = FileAccess.open(slot + ".tmp", FileAccess.WRITE)
		if temp == null:
			push_error("Cannot prepare temporary world.")
			quit(1)
			return
		temp.store_string(Store.encode(compiled.world))
		temp.close()
		game = Game.new()
		game._world_path = slot + ".tmp"
		root.add_child(game)
		await _wait(4)
		_cleanup()
		_check(game.player.is_on_floor() and game.state.data.zone == "main", "Spawn on solid ground in " + stem)
		if stem == "glass_choir":
			await _puzzle()
		else:
			_check(not compiled.repairs.is_empty(), "Test the return route added during repair")
			await _delivery()
		_cleanup()
		game.free()
		await process_frame
		if failed:
			return
	print("DISTRICT WALK • %d checks, %.1f m walked, %d targets, 2 briefs, 0 failures" % [checks, distance, hits])
	quit()

func _pass(id: String, where: String) -> void:
	await _use("props", id, 1.45)
	await _wait(3)
	_check(game.state.data.zone == where and game.player.is_on_floor(), id + " leads to " + where)

func _puzzle() -> void:
	var state = game.state
	_check(true not in game.hud.modules.values() and state.world.quests.is_empty(), "Puzzle has no RPG dependencies")
	_check(game.hud.goal_id == "chord" and game._waypoint.get("id") == "tide", "First accessible goal points to the blue lantern")
	await _tap(KEY_I)
	_check(game.panel == "", "No inventory panel")
	await _tap(KEY_J)
	_check(game.panel == "", "No journal panel")
	await _tap(KEY_SPACE)
	_check(game.attack_clock == 0.0, "Attacks disabled")
	await _use("props", "riddle", 1.12)
	_check(game.panel == "note" and game._log_entry == state.world.props.riddle.text, "Read the clue")
	await _tap(KEY_ESCAPE)
	# Leave room for the sign in the middle of the two lanterns.
	await _walk(1.1, 5.0)
	await _walk(1.1, -2.5)
	await _use("props", "main_to_vault", 1.45)
	_check(state.data.zone == "main" and game.hud.ttl > 0 and not game.hud.message.is_empty(), "Locked gate stays closed with feedback")
	await _walk(0.0, 0.0)
	await _use("props", "ember", 1.12)
	_check(state.data.goals.get("chord", 0) == 0, "Wrong order does not advance the puzzle")
	await _use("props", "tide", 1.12)
	_check(state.data.goals.get("chord") == 1 and game.hud.done == 1, "First lantern counted")
	await _use("props", "ember", 1.12)
	_check(state.data.goals.get("chord") == 2, "Second lantern completes the first goal")
	_check(game.hud.goal_id == "resonance" and game._waypoint.get("id") == "main_to_vault", "Guide chooses unlocked passage ahead of later goals")
	await _walk(0.0, -2.5)
	await _pass("main_to_vault", "vault")
	_check(state.data.goals.get("resonance") == 1, "Entering the vault counts")
	await _walk(1.6, 3.0)
	await _use("props", "bell", 1.12)
	_check(state.data.goals.get("resonance") == 2, "Ring the bell")
	_check(game.hud.goal_id == "finish" and game._waypoint.get("id") == "vault_to_crown", "Guide points to the second passage")
	await _walk(1.6, -2.5)
	await _pass("vault_to_crown", "crown")
	_check(state.data.goals.get("finish") == 1, "Entering the final area counts")
	await _walk(0.5, 3.0)
	await _use("props", "echo", 1.12)
	_check(state.data.goals.get("finish") == 2 and game.hud.complete, "All three goals complete")
	_check(game.hud.goal_id == "finish" and game._waypoint.is_empty(), "Final completed goal stays visible and clears guidance")
	_check(state.data.inventory.is_empty() and state.data.xp == 0 and state.data.quests.is_empty(), "Completion needs no inventory, XP or quest")

func _delivery() -> void:
	var state = game.state
	_check(game.hud.modules.inventory and game.hud.modules.journal and not game.hud.modules.combat, "Delivery uses inventory and journal without combat")
	await _use("actors", "ada", 1.35)
	await _choose(1, "")
	_check(state.data.quests.get("low_water") == "find", "Accept Ada's request")
	await _tap(KEY_J)
	_check(game.panel == "journal", "Journal available")
	await _tap(KEY_ESCAPE)
	await _walk(0.8, -2.5)
	await _pass("main_to_jetty", "jetty")
	_check(state.data.goals.get("survey") == 1, "Reached Jetty")
	await _walk(0.0, -2.5)
	await _pass("jetty_to_fen", "fen")
	_check(state.data.goals.get("survey") == 2, "Reached Fen")
	await _walk(0.0, 3.5)
	await _use("props", "cask", 0.77)
	_check(state.data.goals.get("survey") == 3 and state.data.inventory.get("salt") == 1, "Salt collected")
	await _tap(KEY_I)
	_check(game.panel == "pack", "Inventory available")
	await _tap(KEY_ESCAPE)
	_check(game.quicksave(slot) == "" and game.quickload(slot) == "", "Reload midway through the delivery")
	await _wait(4)
	_check(not game.props.has("cask") and state.data.goals.get("survey") == 3, "Pickup and goal survive reload")
	_check(game._waypoint.get("id") == "fen_to_jetty", "Guide points to the first repaired return passage after reload")
	await _walk(0.0, 7.1)
	await _pass("fen_to_jetty", "jetty")
	await _walk(0.0, 7.1)
	await _pass("jetty_to_main", "main")
	await _walk(0.0, 0.0)
	await _use("actors", "ada", 1.35)
	_check(state.data.goals.get("survey") == 4, "Conversation completes the survey")
	await _choose(1, "low_water_thanks")
	_check(state.data.quests.get("low_water") == "done" and state.data.xp == 20 and state.data.inventory.is_empty(), "Ada receives the salt and rewards 20 XP")
	await _tap(KEY_E)
	await _use("actors", "ada", 1.35)
	_check(game.panel == "dialogue" and game.hud.choice_indices.is_empty() and state.data.xp == 20, "No duplicate turn-in on another conversation")
