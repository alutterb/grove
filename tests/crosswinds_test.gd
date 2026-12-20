extends "res://tests/walk_test.gd"
## Exercise a second genre with the same natural-language and runtime boundary.
const Brief = preload("res://addons/grove/brief.gd")
const Store = preload("res://addons/grove/workspace.gd")
const State = preload("res://runtime/state.gd")
const Modules = preload("res://runtime/modules.gd")
const Simulation = preload("res://runtime/simulation.gd")

func manual_route():
	var state = game.state
	_check(game.target_id == "west" and game.player.is_on_floor(), "Start facing live red console")
	_check(game.sim != null and game.props.size() == 6, "Mount weather station at dawn")
	await _tap(KEY_I)
	await _tap(KEY_J)
	await _tap(KEY_SPACE)
	_check(game.panel == "" and game._pending_action == "", "No inventory, journal or combat controls")
	await _use("props", "west", 1.12)
	_check(game.panel == "dialogue" and state.data.talk == "west_intro", "Read storm alert")
	_check(state.data.rep == {"windward":4,"leeward":-2}, "One reading affects both stations")
	var paused = state.data.sim.minute
	await _wait(10)
	_check(state.data.sim.minute == paused, "Clock pauses for the alert")
	await _tap(KEY_E)
	await _walk(3, 5)
	await _use("props", "east", 1.12)
	_check(state.data.talk == "radio" and game.hud.choice_indices == [0,1], "Offer manual sync")
	await _choose(1, "")
	_check(game.panel == "" and state.data.flags.get("synced", false) and state.data.rep.leeward == 2,
		"Sync stations resets the deficit")
	await _tap(KEY_E)
	_check(game.hud.choice_indices == [1], "A second sync is unavailable")
	await _tap(KEY_ESCAPE)
	await _walk(0, 5)
	await _walk(0, 0)
	await _use("props", "beacon", 1.12)
	_check(state.data.talk == "beacon_intro" and state.data.goals == {"sounding":1,"finish":1},
		"Broadcast storm warning using only movement and interaction keys")

func automatic_route(world: Dictionary):
	var state = State.new()
	state.reset(world)
	var sim = Simulation.new()
	sim.setup(state)
	_check(state.interact("east") != "" and state.interact("beacon") != "", "Cannot skip the initial reading")
	_check(state.interact("west") == "" and state.begin("") == "", "West signal recorded")
	_check(state.interact("beacon") != "", "Conflicting measurements block the beacon")
	sim.tick(39.75, {}, Vector2.ZERO)
	_check(state.data.sim.minute == 538.5 and state.data.rep.leeward == 1, "Observe three hourly updates")
	_check(state.interact("beacon") != "", "Manual sync still needed before 09:00")
	_check(state.save_game(slot+".branch") == "", "Save just before the hourly transition")
	state.reset(world)
	_check(state.load_game(slot+".branch") == "", "Resume the waiting route")
	DirAccess.remove_absolute(slot+".branch")
	sim.setup(state)
	sim.tick(0.25, {}, Vector2.ZERO)
	_check(state.data.sim.minute == 540 and state.data.rep.leeward == 2, "Fourth hour resolves the disagreement")
	_check(state.interact("beacon") == "" and state.data.goals.get("finish") == 1 and not state.data.flags.has("synced"),
		"Waiting until 09:00 also permits a broadcast")

func _run() -> void:
	var source = FileAccess.get_file_as_string("res://examples/crosswinds.brief.txt")
	var blank = Store.blank()
	var proposal = Brief.compile(source, blank)
	if proposal.has("error"):
		push_error(proposal.error)
		quit(1)
		return
	var world = Store.apply(blank, proposal.plan).world
	var f = FileAccess.open(slot + ".tmp", FileAccess.WRITE)
	f.store_string(Store.encode(world))
	f.close()
	game = Game.new()
	game._world_path = slot + ".tmp"
	root.add_child(game)
	await _wait(5)
	_check(Brief.is_blank(blank) and world == proposal.world, "Replay the exact natural-language edit")
	_check(not true in Modules.resolve(world).values(), "All RPG modules disabled")
	_check(not world.enemies and not world.actors and not world.items and not world.quests, "A console puzzle needs no characters or equipment")
	_check(proposal.routes.has("goal.finish") and not proposal.repairs, "Offline planner finds the immediate solution unaided")
	automatic_route(world)
	await manual_route()
	_cleanup()
	game.free()
	await process_frame
	print("Crosswinds • %.1f m walked, %d checks, %d failures" % [distance, checks, int(failed)])
	quit(int(failed))
