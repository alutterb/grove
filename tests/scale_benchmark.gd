extends SceneTree
## Opt-in load and region isolation check, not a performance target.
## godot --headless --path . --script tests/scale_benchmark.gd
## Exercises the ordinary JSON loader, validator, zone index and model factory.
## Rendering, large asset libraries and navigation meshes are not benchmarked.

const Game = preload("res://runtime/game.gd")
const ZONES = 128
const STATIC_COUNT = 160
var failures := 0

func _initialize() -> void:
	call_deferred("_run")

func _write(path: String) -> bool:
	var file = FileAccess.open(path, FileAccess.WRITE)
	if not file:
		return false
	var w = {"title": "Region test", "version": 1, "start": "z0", "spawn": [0, 3], "theme": {},
		"zones": {}, "actors": {}, "props": {}, "items": {}, "factions": {}, "quests": {},
		"dialogue": {}, "enemies": {}}
	for z in ZONES:
		var name = "z%d" % z
		w.zones[name] = {"name": "Region %d" % z, "style": "empty"}
		for n in STATIC_COUNT:
			var id = "p%d_%d" % [z, n]
			w.props[id] = {"name": id, "zone": name, "kind": "box",
				"pos": [(n % 16) * 5 - 37.5, floori(n / 16.0) * 8 - 36.0]}
		# A closed ring in reverse order reaches the final region on first use.
		w.props["exit%d" % z] = {"name": "Exit", "zone": name, "kind": "portal",
			"pos": [0, 0], "arrival": [0, 3], "to": "z%d" % posmod(z - 1, ZONES)}
	file.store_string(JSON.stringify(w))
	file.close()
	return true

func _expect(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		push_error(message)

func _run() -> void:
	var path = "user://grove_bench_%d_%d.json" % [OS.get_process_id(), Time.get_ticks_usec()]
	if not _write(path):
		push_error("Could not write temporary region data.")
		quit(1)
		return
	var game = Game.new()
	game._world_path = path
	var started = Time.get_ticks_msec()
	root.add_child(game)
	var load_ms = Time.get_ticks_msec() - started
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	if not game._active:
		game.free()
		quit(1)
		return
	_expect(game.state.world.zones.size() == ZONES, "All regions parsed")
	_expect(game.state.world.props.size() == ZONES * (STATIC_COUNT + 1), "All props parsed")
	var swaps := []
	for region in [0, 127, 126, 125]:
		await physics_frame
		await physics_frame
		_expect(game.state.data.zone == "z%d" % region, "Arrive in region %d" % region)
		_expect(game.props.size() == STATIC_COUNT + 1, "Active model count")
		_expect(game.props.has("p%d_159" % region), "Current region objects exist")
		_expect(game.props.has("exit%d" % region), "Portal is the 161st active object")
		for node in game.props.values():
			_expect(is_instance_valid(node) and node.get_parent() == game.region, "Current model parent")
		if region == 125:
			break
		var old = game.region
		var old_prop = game.props["p%d_0" % region]
		started = Time.get_ticks_msec()
		game.interact_id("exit%d" % region, "props")
		swaps.append(Time.get_ticks_msec() - started)
		_expect(not is_instance_valid(old) and not is_instance_valid(old_prop), "Release old scene and models")
	print("REGIONS • %d zones, %d authored props, %d active, load %d ms, swaps %s ms, %d failures" % [
		ZONES, game.state.world.props.size(), game.props.size(), load_ms, swaps, failures])
	game.free()
	await process_frame
	quit(1 if failures else 0)

