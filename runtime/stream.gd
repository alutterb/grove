@tool
extends RefCounted
## A visit owns one index, a moving square of active cells and a larger cache.
## Only the main thread reads live state, creates models or touches Godot nodes.
## The worker cannot hold a reference to the game or any of its resources.

const Nav = preload("res://runtime/navigation.gd")
const Objects = preload("res://runtime/script_objects.gd")

class Preparation:
	var buckets: Dictionary
	var keys: Array
	var result := {}

	static func compile_cell(records: Array) -> Dictionary:
		var prepared := {}
		for r in records:
			var basis := Basis(Vector3.UP, deg_to_rad(r.yaw)).scaled(Vector3.ONE * r.scale)
			prepared[r.id] = {"table": "props", "id": r.id, "pos": r.pos, "bound": r.bound,
				"transform": Transform3D(basis, Vector3(r.pos.x, 0, r.pos.y))}
		return prepared

	func run() -> void:
		for key in keys:
			result[key] = compile_cell(buckets.get(key, []))

var _size: int
var _radius: int
var _prefetch: int
var _budget: int
var _center: Vector2i
var _buckets := {}
var _active := {}
var _window := {}
var _cache := {}
var _job: Preparation
var _task := -1
var _waiting := []
var _incoming := {}
var _enemy_cells := {}
var _enemy_poses := {}
var _loads := 0
var _evictions := 0
var _worker_jobs := 0
var _hits := 0
var _stalls := 0
var _peak_mounts := 0
var _frame := -1
var _mounts := 0

func _cell(p: Vector2) -> Vector2i:
	return Vector2i(floori(p.x / _size), floori(p.y / _size))

func _point(p: Array) -> Vector2:
	return Vector2(p[0], p[1])

func setup(game, config: Dictionary, local: Dictionary) -> void:
	_size = int(config.size)
	_radius = int(config.radius)
	_prefetch = int(config.prefetch)
	_budget = int(config.budget)
	# Index the full footprint of oversized and rotated solids. They may
	# straddle many cells, but have just one mounted instance per stable ID.
	for id in local.props:
		var prop: Dictionary = game.state.world.props[id]
		var pos := _point(prop.pos)
		var scale := float(prop.get("scale", 1))
		var bound := Nav.radius(prop)
		var record := {"id": id, "pos": pos, "scale": scale, "bound": bound, "yaw": float(prop.get("yaw", 0))}
		record.make_read_only()
		var lo := _cell(pos - Vector2.ONE * bound)
		var hi := _cell(pos + Vector2.ONE * bound)
		if (1.0+hi.x-lo.x)*(1.0+hi.y-lo.y)>65536: continue
		for x in range(lo.x, hi.x + 1):
			for z in range(lo.y, hi.y + 1):
				_buckets.get_or_add(Vector2i(x, z), []).append(record)
	for key in _buckets:
		_buckets[key].make_read_only()
	_buckets.make_read_only()
	if game._enabled("combat"):
		for id in local.enemies:
			_store_enemy(id, _point(game.state.world.enemies[id].pos), 0.8)
	# Spawn and portal arrivals are complete before players gain control.
	tick(game, true)

func _store_enemy(id: String, pos: Vector2, cooldown: float) -> void:
	if _enemy_poses.has(id):
		var old := _cell(_enemy_poses[id].pos)
		_enemy_cells[old].erase(id)
		if _enemy_cells[old].is_empty():
			_enemy_cells.erase(old)
	var pose := {"table": "enemies", "id": id, "pos": pos, "bound": 0.0, "cooldown": cooldown}
	_enemy_poses[id] = pose
	_enemy_cells.get_or_add(_cell(pos), {})[id] = pose

func enemy_position(id: String) -> Vector2:
	return _enemy_poses[id].pos

func close() -> void:
	# Join exactly once, including on F9, restart, portal use and exit.
	if _task != -1:
		WorkerThreadPool.wait_for_task_completion(_task)
		_task = -1
		_job = null

func _prefetch_missing() -> void:
	if _task != -1 or _window.size() == _cache.size():
		return
	_job = Preparation.new()
	_job.buckets = _buckets
	_job.keys = []
	for key in _window:
		if not _cache.has(key):
			_job.keys.append(key)
	_job.keys.make_read_only()
	_task = WorkerThreadPool.add_task(_job.run, false, "Grove cell preparation")

func _poll() -> void:
	if _task == -1 or not WorkerThreadPool.is_task_completed(_task):
		return
	var finished := _job
	close()
	_worker_jobs += 1
	# Fast travel or a reversal can invalidate part of a batch.
	for key in finished.result:
		if _window.has(key) and not _cache.has(key):
			_cache[key] = finished.result[key]
	_prefetch_missing()

func _shift(game, pos: Vector2) -> void:
	_center = _cell(pos)
	_window.clear()
	var next := {}
	for key in _buckets:
		var delta:Vector2i=key-_center
		var distance=maxi(absi(delta.x),absi(delta.y))
		if distance>_prefetch: continue
		_window[key] = true
		if distance<=_radius:
			next[key] = true
			if not _cache.has(key):
				_cache[key] = Preparation.compile_cell(_buckets[key])
			elif not _active.has(key):
				_hits += 1
	_active = next
	for key in _cache.keys():
		if not _window.has(key):
			_cache.erase(key)
	_prefetch_missing()

	# An enemy may pursue the player through its original cell boundary.
	# Freeze its last pose only once its actual position leaves the window.
	for id in game.enemies.keys():
		var node: Node3D = game.enemies[id]
		var here := Vector2(node.position.x, node.position.z)
		if not _near(here) and not _held(game, "enemies", id):
			_store_enemy(id, here, node.get_meta("cooldown"))
			game._unmount("enemies", id)
			_evictions += 1
	var wanted := {}
	_waiting.clear()
	for key in _active:
		wanted.merge(_cache[key])
	for key in _enemy_cells:
		var offset:Vector2i=key-_center
		if maxi(absi(offset.x),absi(offset.y))>_radius: continue
		for pose in _enemy_cells[key].values():
			if not game.enemies.has(pose.id) and not game.state.data.dead.has(pose.id):
				_waiting.append(pose)
	for id in game.props.keys():
		if not wanted.has(id) and not _held(game, "props", id):
			game._unmount("props", id)
			_evictions += 1
	for id in wanted:
		if not game.props.has(id) and not game.state.data.taken.has(id):
			_waiting.append(wanted[id])
	# Near colliders first. pop_back() keeps each subsequent removal O(1).
	_waiting.sort_custom(func(a, b):
		return pos.distance_to(a.pos) - a.bound > pos.distance_to(b.pos) - b.bound)

# What a script changed stays loaded while the player is in its zone. The
# cells here know only where it was when the player came in.
func _held(game, table: String, id: String) -> bool:
	return not Objects.edit(game.state, table, id).is_empty()

func _near(pos:Vector2)->bool:
	var delta=_cell(pos)-_center
	return maxi(absi(delta.x),absi(delta.y))<=_radius

func _reconcile_actors(game, ids: Dictionary) -> void:
	var data: Dictionary = game.state.data
	for id in ids:
		var actor: Dictionary = data.sim.actors[id]
		var here := _point(actor.pos)
		if Objects.zone_of(game.state, "actors", id) == data.zone and (_near(here) or _held(game, "actors", id)):
			if not game.actors.has(id):
				_incoming[id] = here
		else:
			_incoming.erase(id)
			if game.actors.has(id):
				game._unmount("actors", id)
				_evictions += 1

func tick(game, initial: bool = false) -> void:
	var pos := _point(game.state.data.pos)
	_poll()
	var shifted := initial or _center != _cell(pos)
	if shifted:
		_shift(game, pos)
	_reconcile_actors(game, game.state.data.sim.actors if shifted else game.sim.moved)
	# When physics catches up with a slow frame, all ticks in that frame
	# share one creation budget across actors, enemies and static geometry.
	var frame := Engine.get_process_frames()
	if frame != _frame:
		_frame = frame
		_mounts = 0
	var count := 0
	for id in _incoming.keys():
		if not initial and _mounts + count >= _budget:
			break
		game._mount("actors", id)
		_incoming.erase(id)
		count += 1
	while not _waiting.is_empty() and (initial or _mounts + count < _budget):
		var model: Dictionary = _waiting.pop_back()
		game._mount(model.table, model.id, model)
		count += 1
	_loads += count
	if not initial:
		_mounts += count
		_peak_mounts = maxi(_peak_mounts, _mounts)

func safe_to_move(to: Vector2) -> bool:
	# Extremely dense cells at very low budgets must never create a path
	# through a missing wall. Resume once its collider has entered physics.
	for model in _waiting:
		if model.bound > 0 and to.distance_squared_to(model.pos) < (model.bound + 0.55) ** 2:
			_stalls += 1
			return false
	for id in _incoming:
		if to.distance_squared_to(_incoming[id]) < 0.9:
			_stalls += 1
			return false
	return true

func stats(mounted: int) -> Dictionary:
	return {"active_cells": _active.size(), "prefetched": _cache.size() - _active.size(),
		"mounted": mounted, "pending": _waiting.size() + _incoming.size(), "loads": _loads,
		"evictions": _evictions, "worker_jobs": _worker_jobs, "hits": _hits, "stalls": _stalls,
		"peak_mounts": _peak_mounts, "cell_x": _center.x, "cell_z": _center.y}
