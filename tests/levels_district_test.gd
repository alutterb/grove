extends "res://tests/walk_test.gd"
## Compact regression for disk pages + streamed traversal. The larger
## independently replayable district lives in docs/measurements/district*.gd.
## godot --headless --fixed-fps 60 --script tests/levels_district_test.gd
const Store = preload("res://addons/grove/workspace.gd")

func _piece(shape: String, z: int, y: int, yaw := 0) -> Dictionary:
	return {"kind":"level","name":shape.capitalize(),"zone":"main","pos":[4,z],"elevation":y,"yaw":yaw,
		"level":{"shape":shape,"width":6,"depth":8,"rise":4,"roof":shape != "tunnel"}}

func _run() -> void:
	var w = Store.blank()
	w.spawn = [4,20]
	w.partition = {"size":8,"cache":2,"prefetch":1}
	w.simulation = {"streaming":{"enabled":true,"size":8,"radius":1,"prefetch":2,"budget":2,"extent":64}}
	w.props = {"up":_piece("stairs",12,0), "span":_piece("bridge",4,4),
		"vault":_piece("tunnel",-4,0), "gallery":_piece("room",-4,4), "down":_piece("ramp",-12,0,180)}
	var path = slot + ".world"
	var issue = Store.export_world(w, path)
	if issue:
		push_error(issue)
		quit(1)
		return
	game = Game.new()
	game._world_path = path
	root.add_child(game)
	await _wait(8)
	if not game._active or not game.stream or not game.partition_stats().enabled:
		push_error("District boot failed")
		failed = true
	else:
		await _exercise()
	game.free()
	_cleanup()
	var pages = Store.Parts.directory(path)
	for file in DirAccess.get_files_at(pages):
		DirAccess.remove_absolute(pages.path_join(file))
	DirAccess.remove_absolute(pages)
	DirAccess.remove_absolute(path)
	if not failed:
		print("LEVEL DISTRICT • %d checks, %.1f m walked, 0 failures" % [checks,distance])
	quit(int(failed))

func _exercise() -> void:
	_check(not game.props.has("gallery"), "Upper room starts outside active cells")
	for target in [[4,4,4],[4,-4,4],[4,-20,0],[10,-20,0],[10,4,0],[4,4,0],[4,-4,0]]:
		await _walk(target[0],target[1])
		if failed:return
		_check(absf(game.player.position.y - target[2]) < 0.07, "Correct floor at " + str(target))
		if target == [4,-4,4]:
			_check(game.props.has("gallery") and game.props.has("vault"), "Both floors mounted together")
			_check(game.quicksave(slot) == "" and game.quickload(slot) == "", "Save and restore above tunnel")
			await _wait(6)
			_check(absf(game.player.position.y - 4) < 0.07 and game.player.is_on_floor(), "Remain upstairs")
		if target == [4,-20,0]:
			_check(not game.props.has("span"), "Bridge evicted on descent")
		if failed:return
	var s = game.stream_stats()
	var pages = game.partition_stats()
	_check(game.props.has("span") and s.evictions > 0 and s.peak_mounts <= 2, "Remount the overhead bridge within budget")
	_check(pages.peak <= 2 and pages.evictions > 0 and not pages.error, "Bounded page cache with eviction")
