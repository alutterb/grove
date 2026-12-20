extends SceneTree
## Real movement for the streaming seam, synthetic jumps for cache invalidation.
## godot --headless --fixed-fps 60 --script tests/stream_test.gd

const Game = preload("res://runtime/game.gd")
var game
var checks := 0
var failures := 0
var slot := "user://stream_%d_%d.json" % [OS.get_process_id(), Time.get_ticks_usec()]

func _initialize() -> void:
	call_deferred("_run")

func _check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error("Streaming #%d / %s" % [checks, message])

func _wait(frames: int) -> void:
	for n in frames:
		await physics_frame

func _key(code: Key, down: bool) -> void:
	var event = InputEventKey.new()
	event.keycode = code
	event.physical_keycode = code
	event.pressed = down
	Input.parse_input_event(event)
	Input.flush_buffered_events()

func _jump(x: float, z: float) -> void:
	game.player.position = Vector3(x, 0, z)
	game.player.velocity = Vector3.ZERO
	await _wait(2)

func _world() -> Dictionary:
	return {"version": 1, "title": "Seam test", "theme": {}, "start": "main", "spawn": [4, 4],
		"zones": {"main": {"name": "Main", "style": "empty"}}, "actors": {}, "items": {},
		"dialogue": {}, "quests": {}, "factions": {}, "enemies": {}, "props": {},
		"simulation": {"start": 330, "rate": 6, "step": 0.1, "navigation": false,
			"streaming": {"enabled": true, "size": 8, "radius": 1, "prefetch": 2, "budget": 2, "extent": 128}}}

func _walk() -> void:
	var w = _world()
	w.actors.host = {"name": "Host", "zone": "main", "pos": [7, 5]}
	w.props.stop = {"name": "Barrier", "kind": "wall", "zone": "main", "pos": [4, -12]}
	w.props.large = {"name": "Beam", "kind": "wall", "zone": "main", "pos": [23, 1], "scale": 5, "yaw": 10}
	w.goals = {"visit": {"name": "Visit", "steps": [{"on": "interact", "target": "stop", "label": "Find the barrier"}]}}
	for n in 12:
		w.props["box%d" % n] = {"name": "Box", "kind": "box", "zone": "main", "pos": [10 + n % 4, -11 - floori(n / 4.0)]}
	game.boot(w)
	await _wait(8)
	_check(game.sim != null and game.stream != null and game.hud.modules.combat == false, "Optional simulation with no RPG modules")
	var stats: Dictionary = game.stream_stats()
	_check(stats.active_cells == 9 and stats.prefetched == 16 and stats.worker_jobs > 0, "Background ring ready")
	_check(stats.mounted == 2 and stats.pending == 0 and not game.props.has("stop"), "Initial window only")
	_check(game.hud.waypoint.get("name") == "Barrier" and is_equal_approx(game.hud.waypoint.distance, 16.0), "Bearing to unloaded prop")
	_check(game.props.has("large") and game.props.large.scale.is_equal_approx(Vector3.ONE * 5), "Rotated prop extends in from a distant cell")
	var host = game.actors.host
	var beam = game.props.large
	var before = game.region
	var start_time = game.state.data.sim.minute
	game.open_panel("pause")
	await _wait(5)
	_check(game.state.data.sim.minute == start_time, "Paused world clock")
	game.open_panel("")
	_key(KEY_UP, true)
	var seam_seen := false
	var largest_delta := 0.0
	var last_z: float = game.player.position.z
	for i in 300:
		await physics_frame
		largest_delta = maxf(largest_delta, absf(last_z - game.player.position.z))
		last_z = game.player.position.z
		if not seam_seen and last_z < 0:
			seam_seen = true
			stats = game.stream_stats()
			_check(stats.cell_z == -1 and stats.pending > 0 and stats.hits >= 3, "Negative floor and promoted row with a model queue")
			_check(game.region == before and game.actors.host == host and game.props.large == beam, "Shared models survive the seam")
	_key(KEY_UP, false)
	await _wait(5)
	stats = game.stream_stats()
	_check(seam_seen and largest_delta < 0.08 and stats.stalls == 0, "Uninterrupted walk")
	_check(game.player.is_on_floor() and last_z > -11.6 and last_z < -11.3, "Streamed wall stopped the player")
	_check(not is_instance_valid(host) and stats.evictions > 0 and stats.cell_z == -2, "Actor released after leaving active window")
	_check(stats.peak_mounts == 2 and stats.pending == 0 and stats.mounted == 14, "Exact model budget and no duplicate large prop")
	_check(game.state.data.sim.minute > start_time and game.region.get_node("Landscape/Atmosphere").has_meta("minute"), "Sky follows the clock")
	await _jump(100, -100)
	_check(game.player.is_on_floor() and game.player.position.x == 100 and game.stream_stats().mounted == 0, "Extended world floor with just the environment")
	_check(not is_instance_valid(beam) and game._options.is_empty(), "No stale target or collider")
	await _jump(4, 4)
	_check(game.actors.has("host") and game.props.has("large"), "Models restored on return")
	_check(game.quicksave(slot).is_empty(), "Save at the seam")
	# Keep a worker in flight through an immediate restore.
	game.rebuild_zone()
	var old = game.region
	_check(game.quickload(slot).is_empty() and not is_instance_valid(old), "Quickload replaces owner and joins the old worker")
	await _wait(4)
	_check(game.stream_stats().mounted == 2 and game.stream_stats().pending == 0, "No duplicate or stale model after restore")

func _mobile() -> void:
	var w = _world()
	w.zones.lab = {"name": "Lab", "style": "empty"}
	w.props.gate = {"name": "Lift", "kind": "portal", "zone": "main", "pos": [59, 7], "to": "lab", "arrival": [0, 4]}
	w.actors.guide = {"name": "Guide", "zone": "main", "pos": [56, 7], "speed": 4,
		"schedule": [{"at": 0, "zone": "lab", "pos": [0, 1], "activity": "Preparing the lab"}]}
	w.actors.runner = {"name": "Runner", "zone": "main", "pos": [18, 0], "speed": 5,
		"schedule": [{"at": 0, "zone": "main", "pos": [12, 0], "activity": "Run"}]}
	w.goals = {"visit": {"name": "Visit", "steps": [{"on": "talk", "target": "guide", "label": "Find the guide"}]}}
	game.boot(w)
	await _wait(4)
	_check(game.actors.is_empty() and game.hud.waypoint.get("name") == "Guide", "Distant actor tracked before portal crossing")
	var previous: float = game.hud.waypoint.distance
	await _wait(30)
	_check(game.actors.has("runner") and game.hud.waypoint.distance > previous, "Inactive actor moves into view and distant bearing follows its target")
	await _wait(80)
	_check(game.state.data.sim.actors.guide.zone == "lab" and game.hud.waypoint.get("name") == "Lift", "Compass redirects to unloaded portal")
	await _jump(59, 9)
	_check(game.props.has("gate") and game.actors.is_empty(), "Portal enters window")
	var visit = game.stream
	_check(game.quickload(slot + ".missing") != "" and game.stream == visit, "Failed restore preserves the live window")
	_check(game.quicksave(slot).is_empty(), "Save after a remote actor crossed zones")
	game.interact_id("gate")
	await _wait(3)
	_check(game.state.data.zone == "lab" and game.actors.has("guide") and game.hud.waypoint.get("name") == "Guide", "Portal arrival mounts relocated actor")
	_check(game.quickload(slot).is_empty() and game.state.data.zone == "main" and game.actors.is_empty(), "Restore uses dynamic zones instead of spawn records")
	await _wait(3)
	_check(game.hud.waypoint.get("name") == "Lift", "Restored route targets the portal")
	game.interact_id("gate")
	await _wait(3)
	_check(game.actors.has("guide") and game.actors.guide.position.is_equal_approx(Vector3(0, 0, 1)), "Retain the actor's destination through save, load and re-entry")
	game.interact_id("guide")
	_check(game.state.data.goals.get("visit") == 1, "Talk interaction in actor's new zone")
	# Without partitioning, movement between zones must still update the models.
	w.simulation.streaming.enabled = false
	w.props.gate.pos = [19, 7]
	w.actors.guide.pos = [16, 7]
	game.boot(w)
	await _wait(3)
	_check(game.stream == null and game.actors.has("guide"), "Clock and schedules without partitioning")
	await _wait(80)
	_check(not game.actors.has("guide") and game.actors.has("runner"), "Departed actor removed without partitioning")

func _persistence() -> void:
	var w = _world()
	w.simulation.streaming.prefetch = 1
	w.simulation.daylight = false
	w.props.prize = {"name": "Token", "kind": "pickup", "zone": "main", "pos": [4, 2], "item": "token"}
	w.items.token = {"name": "Token", "kind": "key"}
	w.enemies.drone = {"name": "Drone", "zone": "main", "pos": [58, 3], "hp": 1, "range": 20}
	game.boot(w)
	await _wait(3)
	_check(not game.region.get_node("Landscape/Atmosphere").has_meta("minute") and game.stream_stats().worker_jobs == 0, "Static sky and no extra prefetch ring")
	game.interact_id("prize")
	_check(game.state.data.inventory.get("token") == 1 and game.props.is_empty(), "Collect once")
	await _jump(69, 5)
	_check(game.enemies.has("drone"), "Distant enemy materializes")
	var drone = game.enemies.drone
	await _wait(220)
	await _jump(74, 5)
	_check(game.enemies.get("drone") == drone and drone.position.x > 64, "Pursuit survives leaving the spawn cell behind")
	var last: Vector3 = drone.position
	await _jump(4, 4)
	_check(not is_instance_valid(drone), "Pursuer evicted at its actual position")
	await _jump(74, 5)
	_check(game.enemies.has("drone") and last.distance_to(game.enemies.drone.position) < 0.15, "Pursuer re-enters at its last pose")
	await _jump(last.x, last.z + 2)
	game.attack_id("drone")
	_check(game.state.data.dead.has("drone") and game.enemies.is_empty(), "Defeat remains authoritative")
	await _jump(4, 4)
	_check(game.props.is_empty() and game.state.data.inventory.token == 1, "No double pickup after eviction")
	await _jump(70, 5)
	_check(game.enemies.is_empty() and game.quicksave(slot).is_empty(), "No enemy resurrection after eviction")
	_check(game.quickload(slot).is_empty() and game.enemies.is_empty(), "Defeat survives restoration")
	await _jump(4, 4)
	_check(game.props.is_empty() and game.state.data.inventory.token == 1, "Collection survives restoration")

func _low_budget() -> void:
	var w = _world()
	w.simulation.streaming.budget = 1
	w.actors.host = {"name": "Host", "zone": "main", "pos": [65, 4]}
	w.props.stop = {"name": "Barrier", "zone": "main", "kind": "wall", "pos": [64, 3]}
	w.props.decoy = {"name": "Decoy", "zone": "main", "kind": "box", "pos": [20, 3]}
	game.boot(w)
	# Synthetic jump straight into the pending collider's safety margin.
	game.player.position = Vector3(64, 0, 4)
	game.state.data.pos = [64, 4]
	game.stream.tick(game)
	game.stream.tick(game)
	_check(game.stream_stats().mounted == 1 and game.stream_stats().pending == 1, "Multiple physics ticks share a single frame budget")
	_check(not game.stream.safe_to_move(Vector2(64, 3.9)), "Pending solid blocks unsafe movement")
	await _wait(4)
	_check(game.stream_stats().mounted == 2 and game.stream_stats().peak_mounts == 1 and game.props.has("stop"), "Next frame completes model queue")
	_check(game.stream.safe_to_move(Vector2(64, 3.9)), "Hand collision back to physics once mounted")
	for x in [20, -96, 96, -48, 64]:
		game.player.position = Vector3(x, 0, 4)
		game.state.data.pos = [x, 4]
		game.stream.tick(game)
	await _wait(8)
	_check(not game.props.has("decoy") and game.props.has("stop") and game.stream_stats().prefetched == 16, "Outdated results discarded after rapid jumps")

func _nodes(node: Node) -> int:
	var total := 1
	for child in node.get_children():
		total += _nodes(child)
	return total

func _benchmark() -> void:
	# 128 x 128 regular boxes, four per cell, no dynamic actors or obstacles
	# on the center line. Measures graph validation, indexing, simulation
	# setup, sky and first models. Excludes generation and parsing of JSON.
	var w = _world()
	w.spawn = [0, 4]
	w.simulation.streaming.merge({"size": 16, "extent": 640, "budget": 3}, true)
	for x in 128:
		for z in 128:
			var id = "tile_%d_%d" % [x, z]
			w.props[id] = {"name": id, "zone": "main", "kind": "box", "pos": [(x - 64) * 8 + 4, (z - 64) * 8 + 4]}
	var start = Time.get_ticks_usec()
	game.boot(w)
	var setup_ms = (Time.get_ticks_usec() - start) * 0.001
	var nodes = _nodes(game.region)
	await _wait(10)
	_check(game.stream_stats().mounted == 36 and game.stream_stats().prefetched == 16, "Large zone has a bounded initial scene")
	_key(KEY_SHIFT, true)
	_key(KEY_UP, true)
	start = Time.get_ticks_usec()
	await _wait(640)
	_key(KEY_UP, false)
	_key(KEY_SHIFT, false)
	var run_ms = (Time.get_ticks_usec() - start) * 0.001
	await _wait(12)
	var stats = game.stream_stats()
	var distance = 4.0 - game.player.position.z
	_check(distance > 65 and game.player.is_on_floor() and stats.cell_z == -4, "Continuous sprint across four rows")
	_check(stats.mounted == 36 and _nodes(game.region) == nodes and stats.pending == 0, "Stable scene node count after streaming")
	_check(stats.loads == 84 and stats.evictions == 48 and stats.peak_mounts == 3, "Four rows of twelve models mounted and evicted")
	_check(stats.hits == 12 and stats.stalls == 0 and stats.prefetched == 16, "Every new cell was prefetched, no safety holds")
	print("Stream benchmark | %d props, %.1f ms boot, %.1f m sprint, %.1f ms elapsed for 640 physics ticks | %d region nodes, %d mounted, %d loads, %d evictions, %d cell hits, %d worker batches, %d peak mounts/frame, %d stalls" % [
		w.props.size(), setup_ms, distance, run_ms, nodes, stats.mounted, stats.loads, stats.evictions, stats.hits, stats.worker_jobs, stats.peak_mounts, stats.stalls])

func _run() -> void:
	game = Game.new()
	var file = FileAccess.open(slot + ".world", FileAccess.WRITE)
	file.store_string(JSON.stringify(_world()))
	file.close()
	game._world_path = slot + ".world"
	root.add_child(game)
	await _walk()
	await _mobile()
	await _persistence()
	await _low_budget()
	await _benchmark()
	game.boot(_world())
	game.free()
	await process_frame
	for suffix in ["", ".world", ".tmp", ".bak"]:
		if FileAccess.file_exists(slot + suffix):
			DirAccess.remove_absolute(slot + suffix)
	print("Streaming • %d checks, %d failures" % [checks, failures])
	quit(1 if failures else 0)
