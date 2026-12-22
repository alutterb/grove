extends Node3D
## The engine owns all runtime behavior. The authoring layer supplies data only.

const Terrain = preload("res://runtime/terrain.gd")
var _landscape:Dictionary = {}
var _terrain_angle := PI / 4
var _initial_occlusion := false
var _owns_viewport := false
const Graph = preload("res://addons/grove/graph.gd")
const State = preload("res://runtime/state.gd")
const Exchange = preload("res://runtime/exchange.gd")
const Diplomacy = preload("res://runtime/diplomacy.gd")
const Deadlines = preload("res://runtime/deadlines.gd")
const Residents = preload("res://runtime/residents.gd")
const Goals = preload("res://runtime/goals.gd")
const Modules = preload("res://runtime/modules.gd")
const Art = preload("res://runtime/art.gd")
const HUD = preload("res://runtime/hud.gd")
const Effects = preload("res://runtime/effects.gd")
const Settings = preload("res://runtime/settings.gd")
const Simulation = preload("res://runtime/simulation.gd")
const TextureStream=preload("res://runtime/texture_stream.gd")
const TILE_DIR="res://grove-tiles"
var texture_stream
var _show_textures=false
const Stream = preload("res://runtime/stream.gd")
const Parts = preload("res://runtime/partitions.gd")
const PageCache = preload("res://runtime/page_cache.gd")
const Expressions = preload("res://runtime/expressions.gd")
const Speech = preload("res://runtime/speech.gd")
const Builds = preload("res://runtime/builds.gd")
var speech
const Saves=preload("res://runtime/saves.gd")
const Locales=preload("res://runtime/locales.gd")
var saves=Saves.new()
var save_prefix="user://grove_"
var script_error_log="user://grove_script_errors.json"
var _script_errors := {}
var _slot_origin=""
var _line_speaker=""
var _line_expression={}
const Tactics = preload("res://runtime/tactics.gd")
const Objects = preload("res://runtime/script_objects.gd")
const ObjectScene = preload("res://runtime/object_scene.gd")
const SLOT = "user://grove_slot.json"
const REACH = 4.65
const EYE = 1.64

var state = State.new()
var art = Art.new()
var sim
var stream
var _simulation := {}
var _extent := 45.0
var camera: Camera3D
var player: CharacterBody3D
var actors := {}
var enemies := {}
var props := {}
var target_id := ""
var target_table := ""
var panel := ""
var station := {}
var hud
var fx
var region: Node3D
var elapsed := 0.0
var bob := 0.0
var tactics = Tactics.new()
var attack_clock := 0.0
var facing_id := ""
var _heading := 0.0
var _pitch := 0.0
var _pending_action := ""
var _script_clock := 0.0
var _grace := 0.0
var _intro := 0.0
var _last_step := 0
var _log_entry := ""
var _tracked := ""
var _goal := ""
var _pin := ""
var _waypoint := {}
var _triggers := {}
var _portals := {}
var _modules := {}
var _world_path := "res://world/game.json"
var _active := false
var _zone_index := {}
var _options := {}
var _pages
var partition_error := ""
var _error_layer: CanvasLayer

func _ready() -> void:
	if _active:
		return
	var loaded = Parts.read(_world_path, true)
	if loaded.has("error"):
		_world_error(loaded.error)
		return
	boot(loaded.world, loaded)

func _world_error(reason: String) -> void:
	_active = false
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	if is_instance_valid(_error_layer): _error_layer.free()
	var layer = CanvasLayer.new()
	layer.layer = 100
	_error_layer = layer
	add_child(layer)
	var box = ColorRect.new()
	box.color = Color("#101c24")
	layer.add_child(box)
	box.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var explanation = Label.new()
	explanation.text = "GROVE    /    WORLD CHECK\n\n" + reason + "\n\nOpen the Grove editor and repair the world before playing."
	explanation.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	explanation.add_theme_color_override("font_color", Color("#ffcb77"))
	explanation.add_theme_font_size_override("font_size", 22)
	box.add_child(explanation)
	explanation.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT, Control.PRESET_MODE_MINSIZE, 80)
	print("Grove could not load the authored world. ", reason)

func _exit_tree() -> void:
	_close_stream()
	_close_pages()
	if _owns_viewport: get_viewport().use_occlusion_culling = _initial_occlusion
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE

func _build_player() -> void:
	player = CharacterBody3D.new()
	player.name = "Player"
	player.floor_snap_length = 0.12
	add_child(player)
	var collision = CollisionShape3D.new()
	var body = CapsuleShape3D.new()
	body.height = 1.82
	body.radius = 0.29
	collision.shape = body
	collision.position.y = 0.91
	player.add_child(collision)
	camera = Camera3D.new()
	camera.name = "View"
	camera.fov = 57
	camera.near = 0.035
	camera.far = 400.0
	camera.position.y = EYE
	player.add_child(camera)
	camera.current = true
	hud = HUD.new()
	add_child(hud)
	hud.command.connect(_on_command)
	speech=Speech.new()
	add_child(speech)
	fx = Effects.new()
	add_child(fx)
	fx.build(camera)

func _enabled(feature: String) -> bool:
	return _modules[feature]

func boot(w: Dictionary, storage: Dictionary = {}) -> void:
	# Restart the same disk revision even if the editor published a newer
	# manifest while this game was running. New content requires a new boot.
	var same: bool = is_same(w, state.authored)
	var restart: bool = _pages != null and same and not storage.has("pages")
	var fingerprint: String = state._world_hash if same else ""
	_close_stream()
	if restart:
		_unpin_all()
	else:
		_close_pages()
	partition_error = ""
	var issues = Graph.errors(w)
	if not issues.is_empty():
		_world_error(issues[0])
		return
	if not fingerprint: fingerprint=State.Migration.fingerprint(w)
	w=Graph.Playable.world(w)
	if storage.has("pages"):
		_pages = PageCache.new()
		_pages.setup(_world_path, storage.pages, Parts.config(w))
		if _pages.failure:
			partition_error = _pages.failure
			_world_error(partition_error)
			return
		fingerprint = storage.fingerprint
	if is_instance_valid(_error_layer): _error_layer.free()
	if not player:
		_build_player()
	# A portal needs only its destination list, even with many remote regions.
	_zone_index.clear()
	_triggers.clear()
	_portals.clear()
	for z in w.zones:
		_zone_index[z] = {"actors": [], "props": [], "enemies": []}
		_portals[z] = []
	for table in ["actors", "props", "enemies"]:
		for id in w[table]:
			var node = w[table][id]
			if not _zone_index.has(node.zone): continue
			_zone_index[node.zone][table].append(id)
			if table == "props" and node.kind == "portal":
				_portals[node.zone].append(id)
	station = {}
	for id in Residents.interactions(w): _triggers[id] = true
	for id in w.get("bindings", {}):
		# A use can drive a later tick even without an explicit use formula.
		_triggers[id] = true
	for key in w.get("exchange",{}).get("stations",{}):
		if key.begins_with("props.") and Exchange.has_station(w,"props",key.substr(6)):
			_triggers[key.substr(6)] = true
	for goal in w.get("goals", {}).values():
		var timer = goal.get("timer",{})
		for control in Deadlines.CONTROLS:
			if timer.has(control): _triggers[timer[control]] = true
		for step in goal.steps:
			if step.on == "interact":
				_triggers[step.target] = true
	if fingerprint != state._world_hash: _script_errors.clear()
	state.reset(w, fingerprint)
	var stopped = state.component_error if state.component_error else (state.script_error if state.scripts.failed.is_empty() else "")
	if stopped:
		_world_error(stopped)
		return
	saves.reset(state,save_prefix)
	hud.language=Locales.current(w)
	hud.languages=Locales.available(w)
	hud.custom_profile=""
	hud.custom_points={}
	_setup_sim()
	_modules = Modules.resolve(w)
	hud.modules = _modules
	hud.page_status = {}
	hud.hints = true
	_tracked = ""
	_goal = ""
	_pin = ""
	_log_entry = ""
	elapsed = 0
	_active = true
	_intro = 14.0
	match w.get("theme", {}).get("graphics", "standard"):
		"pixel": get_viewport().scaling_3d_scale = 0.32
		"ps2": get_viewport().scaling_3d_scale = 0.72
		_: get_viewport().scaling_3d_scale = 1.0
	rebuild_zone()
	_write_script_errors()
	_after_scripts()

func _write_script_errors() -> void:
	if script_error_log.is_empty(): return
	for id in state.scripts.reports:
		var lines = _script_errors.get_or_add(id, [])
		for line in state.scripts.reports[id]:
			if line not in lines: lines.append(line)
	if _script_errors.is_empty():
		if FileAccess.file_exists(script_error_log):
			var prior = JSON.parse_string(FileAccess.get_file_as_string(script_error_log))
			if prior is Dictionary and prior.get("world") == state._world_hash:
				DirAccess.remove_absolute(ProjectSettings.globalize_path(script_error_log))
		return
	var logged = {}
	for id in _script_errors: logged[id] = "\n".join(_script_errors[id])
	var file = FileAccess.open(script_error_log, FileAccess.WRITE)
	if file:
		file.store_string(JSON.stringify({"world": state._world_hash, "errors": logged}, "", true, true))
		file.close()

# Terrain is the default surface. A fixed prop elevation overrides it even
# when a worker prepared the transform before its page was fetched.
func ground(p:Vector2) -> float:
	return Terrain.height(_landscape,p,_extent) if _landscape.has("terrain") else 0.0

func _surface(p: Array) -> Vector3:
	return Vector3(p[0],ground(Vector2(p[0],p[1])),p[1])

func _ground_model(model:Node3D):
	if _landscape.has("terrain") or state.data.has("elevation"):
		model.position.y = ground(Vector2(model.position.x,model.position.z))

func _setup_sim() -> void:
	_simulation = Settings.resolve(state.world)
	_extent = Settings.extent(state.world)
	camera.far = maxf(400.0, _extent * 3.0 + 200.0)
	sim = null
	if state.world.has("simulation"):
		sim = Simulation.new()
		sim.setup(state)

func texture_stats()->Dictionary:
	return texture_stream.stats() if texture_stream else {"enabled":false}

# One upload allowance per rendered process frame, even when multiple
# physics ticks run. Continue decoding for a stationary or paused camera.
func _process(_delta:float)->void:
	if not texture_stream or not _active:return
	texture_stream.tick(player.position,state.data.flags)
	if _show_textures:
		hud.texture_status=texture_stats()
		hud.field.queue_redraw()

func _close_stream() -> void:
	if texture_stream:
		texture_stream.close()
		texture_stream=null
	_show_textures=false
	if is_instance_valid(hud):hud.texture_status={}
	if stream:
		stream.close()
		stream = null

func _close_pages() -> void:
	_unpin_all()
	if _pages:
		_pages.close()
		_pages = null

func _unpin_all() -> void:
	for id in state.pinned.keys(): _unpin(id)

func _unpin(id: String) -> void:
	if state.pinned.erase(id): Objects.refresh(state, "props." + id)

func partition_stats() -> Dictionary:
	var report: Dictionary = _pages.stats() if _pages else {}
	report["enabled"] = _pages != null
	report["pinned"] = state.pinned.size()
	report["error"] = partition_error
	return report

func _pin_record(id: String) -> Dictionary:
	# A copy shares the page of its original.
	var origin: String = Objects.source(state, "props", id)
	var record: Dictionary = _pages.fetch(origin)
	var reason: String = _pages.failure
	if not reason:
		# The routing index has already passed the whole-graph check. Validate
		# the remaining fields once per mount, never an entire graph per prop.
		var issues = Graph.prop_errors(state.world, origin, record)
		if not issues.is_empty():
			reason = issues[0]
		elif Graph.Playable.prop(state.world,origin,Parts.project_prop(record)) != state.authored.props[origin]:
			reason = "The object does not match its routing record."
	if reason:
		partition_error = "Cannot load props.%s in %s. %s" % [id, state.data.zone, reason]
		# Shut off simulation, input and saving. Never continue with a missing
		# collider or publish an autosave in a half-loaded destination.
		_active = false
		_pending_action = ""
		panel = "error"
		speech.stop_line()
		_world_error(partition_error)
		return {}
	state.pinned[id] = Graph.Playable.prop(state.world,origin,record)
	Objects.refresh(state, "props." + id)
	return state.world.props[id]

func stream_stats() -> Dictionary:
	var mounted := props.size() + actors.size() + enemies.size()
	if stream:
		return stream.stats(mounted)
	return {"active_cells": 0, "prefetched": 0, "mounted": mounted, "pending": 0,
		"loads": 0, "evictions": 0, "worker_jobs": 0, "hits": 0, "stalls": 0,
		"peak_mounts": 0, "cell_x": 0, "cell_z": 0}

func _mount(table: String, id: String, prepared: Dictionary = {}) -> void:
	# Scripts can have loaded, moved or hidden it since it was queued.
	if partition_error or get(table).has(id) or Objects.zone_of(state, table, id) != state.data.zone: return
	var w = state.world
	var d = state.data
	var source: Dictionary = w[table][id]
	var model: Node3D
	var pos: Array = source.pos
	match table:
		"props":
			if d.taken.has(id):
				return
			if _pages:
				source = _pin_record(id)
				if partition_error: return
			model = art.prop(source, w.items.get(source.get("item", ""), {}),false,texture_stream!=null)
			if not texture_stream and source.get("finish",{}).has("when"): art.finish.apply(model,source.finish,d.flags)
			if state.scripts.used.has(id): _triggers[id] = true
			if source.kind in ["portal", "pickup"] or source.get("text", "") != "" or source.get("dialogue", "") != "" or _triggers.has(id):
				_options[id] = model
		"actors":
			if sim:
				pos = d.sim.actors[id].pos
			model = art.actor(source)
			# A non-shoving body prevents walking through speakers.
			var actor_body = AnimatableBody3D.new()
			actor_body.sync_to_physics = false
			var actor_shape = CollisionShape3D.new()
			actor_shape.position.y = 0.87
			var capsule = CapsuleShape3D.new()
			capsule.radius = 0.4
			capsule.height = 1.74
			actor_shape.shape = capsule
			actor_body.add_child(actor_shape)
			model.add_child(actor_body)
			model.set_meta("patrol_index", 0)
			model.set_meta("pause", 1.0)
		"enemies":
			if d.dead.has(id):
				return
			model = art.enemy(source,w.items)
			if source.get("finish",{}).has("when"): art.finish.apply(model,source.finish,d.flags)
			model.set_meta("cooldown", prepared.get("cooldown", 0.8))
			if prepared.has("pos"):
				pos = [prepared.pos.x, prepared.pos.y]
	get(table)[id] = model
	model.name = table + "_" + id
	if prepared.has("transform"):
		model.transform = prepared.transform
		_ground_model(model)
	else:
		model.position = _surface(pos)
		model.rotation.y = deg_to_rad(source.get("yaw", 0))
		model.scale = Vector3.ONE * float(source.get("scale", 1))
	if table == "props" and source.has("elevation"):
		model.position.y = source.elevation
	if table=="actors" and sim and d.sim.actors[id].has("elevation"):
		model.position.y = d.sim.actors[id].elevation
	region.add_child(model)
	if table=="enemies" and not model.has_node("Rotorcraft"):
		model.set_meta("hit_box",Art.local_box(model))
	if table=="props" and texture_stream and source.has("finish"):
		texture_stream.mount(id,model,source.finish)
	if table == "props" and d.has("components") and d.components.has(id):
		state.components.mount(d, id, model)

func _unmount(table: String, id: String) -> void:
	var group: Dictionary = get(table)
	if table == "props":
		_options.erase(id)
		if texture_stream:texture_stream.unmount(id)
		_unpin(id)
	group[id].free()
	group.erase(id)

func rebuild_zone() -> void:
	tactics.reset()
	state.live.clear()
	ObjectScene.sync(self, true)
	hud.ammo_text = tactics.ammo_text(state)
	# A portal, restart or successful load replaces the whole region.
	# Continuous movement inside it only changes individual instances.
	_close_stream()
	_unpin_all()
	if region:
		region.free()
	actors.clear()
	enemies.clear()
	props.clear()
	_options.clear()
	var w = state.world
	var d = state.data
	var zone: Dictionary = w.zones[d.zone]
	region = Node3D.new()
	region.name = "Region_" + d.zone
	add_child(region)
	_landscape = zone
	if not _owns_viewport:
		_initial_occlusion = get_viewport().use_occlusion_culling
		_owns_viewport = true
	var local: Dictionary = ObjectScene.local(self)
	var building_sites = []
	var cull = false
	for id in local.props:
		var prop = w.props[id]
		if prop.kind in ["building", "level"]:
			building_sites.append(Art.footprint(prop))
			if prop.kind == "building" and prop.building.get("occlusion",true): cull = true
	get_viewport().use_occlusion_culling = cull or _initial_occlusion
	_terrain_angle = deg_to_rad(zone.terrain.get("slope",40.0)) if zone.has("terrain") else PI/4
	player.floor_max_angle = _terrain_angle
	player.floor_snap_length = 0.25 if zone.has("terrain") or d.has("elevation") else 0.12
	art.environment(region, zone.get("style", "desert"), w.get("theme", {}), _extent,zone,building_sites)
	if sim and _simulation.daylight:
		art.set_time(region, d.sim.minute)
	if w.has("textures"):
		var cfg=TextureStream.Settings.config(w)
		texture_stream=TextureStream.new(cfg,TILE_DIR)
		_show_textures=cfg.monitor
	if _pages: _pages.tick(d.zone, Vector2(d.pos[0], d.pos[1]))
	if _simulation.streaming.enabled:
		stream = Stream.new()
		stream.setup(self, _simulation.streaming, local)
	else:
		for id in local.props:
			_mount("props", id)
		if sim:
			_sync_actors(d.sim.actors)
		else:
			for id in local.actors:
				_mount("actors", id)
		for id in local.enemies if _enabled("combat") else []:
			_mount("enemies", id)
	if partition_error: return
	player.position = _surface(d.pos)
	if d.has("elevation"): player.position.y = d.elevation
	elif zone.has("terrain"): player.position.y += 0.12
	player.velocity = Vector3.ZERO
	_heading = d.get("yaw", 0.0)
	_pitch = 0.0
	bob = 0.0
	_last_step = 0
	attack_clock = 0
	_grace = 1.0
	target_table = ""
	target_id = ""
	_apply_look()
	hud.clear_fx()
	_update_header()
	_show_equipment()
	if d.hp <= 0:
		open_panel("death")
	elif d.talk != "":
		open_panel("dialogue")
	else:
		open_panel("")

func _apply_look() -> void:
	_heading = wrapf(_heading, -PI, PI)
	_pitch = clampf(_pitch, -1.29, 1.29)
	player.rotation.y = _heading
	camera.rotation.x = _pitch
	state.data.yaw = _heading

func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT and _active and panel == "" and is_inside_tree():
		open_panel("pause")

func _input(event: InputEvent) -> void:
	if not _active:
		return
	if panel == "" and event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		_heading -= event.screen_relative.x * 0.0027
		_pitch -= event.screen_relative.y * 0.0027
		_apply_look()
		return
	if panel == "" and event is InputEventMouseButton and event.pressed:
		if Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
		elif event.button_index == MOUSE_BUTTON_LEFT and _enabled("combat"):
			_pending_action = "attack"
		elif event.button_index in [MOUSE_BUTTON_RIGHT, MOUSE_BUTTON_LEFT]:
			_pending_action = "interact"
		return
	if not event is InputEventKey or not event.pressed or event.echo:
		return
	var key: int = event.keycode
	if panel=="build" and key!=KEY_F9:
		var profiles=Builds.ids(state.world)
		if key==KEY_ESCAPE and hud.custom_profile!="":
			_on_command("custom","")
		elif hud.custom_profile=="" and key>=KEY_1 and key<=KEY_9 and key-KEY_1<profiles.size():
			_on_command("build",profiles[key-KEY_1])
		else: return
	elif key == KEY_ESCAPE and panel=="slots":
		open_panel(_slot_origin)
	elif key == KEY_F9:
		quickload()
	elif key == KEY_F5 and panel != "death":
		quicksave()
	elif key == KEY_ESCAPE and panel != "death":
		open_panel("pause" if panel == "" else "")
	elif key == KEY_F1 and panel in ["", "pause"]:
		open_panel("pause" if panel == "" else "")
	elif key == KEY_G and panel in ["", "pause"] and not state.world.get("goals", {}).is_empty():
		_toggle_hints()
	elif key == KEY_J and _enabled("journal") and panel in ["", "pack", "journal"]:
		open_panel("" if panel == "journal" else "journal")
	elif key in [KEY_TAB, KEY_I] and _enabled("inventory") and panel in ["", "pack", "journal"]:
		open_panel("" if panel == "pack" else "pack")
	elif panel == "":
		if key == KEY_E:
			_pending_action = "interact"
		elif key == KEY_R and _enabled("combat"):
			tactics.start_reload(self)
		elif key == KEY_SPACE and _enabled("combat"):
			_pending_action = "attack"
		elif event.physical_keycode not in [KEY_W, KEY_A, KEY_S, KEY_D] and ((key >= KEY_1 and key <= KEY_9) or (key >= KEY_A and key <= KEY_Z)) and state.scripts.keys.has(String.chr(key).to_lower()):
			state.run_scripts([["key", String.chr(key).to_lower()]])
			_after_scripts()
			_update_header()
		else:
			return
	elif panel == "dialogue" and key == KEY_T and not station.is_empty():
		open_panel("exchange")
	elif panel == "exchange" and key >= KEY_1 and key <= KEY_9:
		if key-KEY_1 < hud.deals.size(): _on_command("deal",hud.deals[key-KEY_1].action)
	elif panel == "dialogue" and key in [KEY_E, KEY_ENTER] and state.world.dialogue[state.data.talk].choices.is_empty():
		open_panel("exchange" if not station.is_empty() else "")
	elif panel == "dialogue" and key >= KEY_1 and key <= KEY_9:
		if key - KEY_1 < hud.choice_indices.size():
			choose(hud.choice_indices[key - KEY_1])
	else:
		return
	get_viewport().set_input_as_handled()

func _sync_actors(ids: Dictionary) -> void:
	for id in ids:
		if state.data.sim.actors[id].zone == state.data.zone:
			if not actors.has(id):
				_mount("actors", id)
		elif actors.has(id):
			_unmount("actors", id)

func _simulate(dt: float) -> void:
	var hour := floori(state.data.sim.minute / 60.0)
	sim.tick(dt, actors, Vector2(player.position.x, player.position.z),player.position.y)
	if stream:
		stream.tick(self)
		if partition_error: return
	else:
		_sync_actors(sim.moved)
	if _simulation.daylight:
		art.set_time(region, state.data.sim.minute)
	# Goals can become accessible when someone crosses a portal or
	# reputation changes autonomously. Avoid graph searches every tick.
	var drifted: bool = _simulation.factions and floori(state.data.sim.minute / 60.0) != hour
	if (sim.transferred or drifted) and not state.world.get("goals", {}).is_empty():
		_update_header()

func _advance_components(dt: float) -> void:
	var data = state.data
	data.component_phase += dt
	if data.component_phase + 1e-9 < State.COMPONENT_STEP: return
	var flags = data.flags.duplicate()
	while data.component_phase + 1e-9 >= State.COMPONENT_STEP:
		data.component_phase = maxf(0.0, data.component_phase - State.COMPONENT_STEP)
		var error = state.tick_components()
		if error:
			_world_error(error)
			return
		if data.hp <= 0:
			open_panel("death")
			break
	state.components.sync_visuals(data, props)
	if flags != data.flags: _update_header()

# Script ticks run 20 times a second. Handlers that ran during the last
# frame's interaction also land here before the player moves again.
func _advance_scripts(dt: float) -> void:
	_script_clock += dt
	while _script_clock + 1e-9 >= State.COMPONENT_STEP:
		_script_clock = maxf(0.0, _script_clock - State.COMPONENT_STEP)
		state.run_scripts([["tick"]], State.COMPONENT_STEP)
	_after_scripts()

# A script may fail on its own, move the player, end their health or
# leave a message. Failing scripts stay stopped while the game keeps going.
func _after_scripts() -> void:
	var errs = state.scripts.take_errors()
	var lines = state.scripts.take_messages()
	if state.scripts.moved:
		state.scripts.moved = false
		rebuild_zone()
	else: ObjectScene.sync(self)
	if errs:
		for err in errs: print("Grove script error: ", err)
		_write_script_errors()
		hud.tell("Script error · " + "\n".join(errs.slice(-3)), 8.0)
	elif lines:
		hud.tell("\n".join(lines.slice(-3)), 3.5)
	if state.data.hp <= 0:
		open_panel("death")
	hud.field.queue_redraw()

func _physics_process(dt: float) -> void:
	if not _active:
		return
	if not state.scripts._errors.is_empty():
		_after_scripts()
	if _pages:
		_pages.tick(state.data.zone, Vector2(player.position.x, player.position.z))
		if state.world.partition.get("monitor",false):
			hud.page_status=partition_stats()
	elapsed += dt
	if panel == "dialogue":
		for id in actors:
			var speaking = _line_speaker == id
			art.animate(actors[id], elapsed, false, speaking)
			if actors[id].has_meta("grove_rig"): art.rig.contacts(actors[id],props)
			if speaking and actors[id].has_meta("grove_rig"):
				art.rig.perform(actors[id],_line_expression,speech.face())
		hud.line_progress(speech.elapsed(),speech.duration())
		return
	if panel != "":
		return
	if state.data.has("timers"):
		var changed = Deadlines.advance(state,dt)
		if changed:
			_update_header()
			hud.tell(changed,3.0)
	_intro = maxf(0, _intro - dt)
	_grace = maxf(0, _grace - dt)
	attack_clock = maxf(0, attack_clock - dt)
	if state.data.has("scripts"):
		_advance_scripts(dt)
		if not _active or panel != "": return
	_move(dt)
	if state.data.has("components"):
		_advance_components(dt)
		if not _active or panel != "": return
	if sim:
		_simulate(dt)
		if partition_error: return
	if _enabled("combat"):
		tactics.tick(self,dt)
		if panel!="": return
	_life(dt)
	if panel != "":
		return
	_target()
	var action = _pending_action
	_pending_action = ""
	if action == "interact":
		if target_id == "":
			hud.tell("Face a person or object to interact.")
		elif target_table == "enemies":
			hud.tell("Use Space or left click to attack.")
		else:
			interact_id(target_id, target_table)
			if partition_error: return
	elif action == "attack" and attack_clock <= 0 and _enabled("combat"):
		if Tactics.weapon(state):
			tactics.fire(self)
		elif target_table == "enemies":
			attack_id(target_id)
		else:
			_strike(false)
			hud.tell("Aim at a hostile target.", 1.15)

	if _enabled("combat"): hud.ammo_text = tactics.ammo_text(state)
	if panel=="" and saves.due(dt): _auto_save()

func _record_position() -> void:
	state.data.pos = [player.position.x, player.position.z]
	if state.data.has("elevation"):
		state.data.elevation = player.position.y

# A low terrain slope cap should still allow climbing an authored stair.
# Probe the center and both edges of the capsule. Its heel can still be on
# the slope for a few frames after its center has passed the last step.
func _walking_angle(dt: float) -> float:
	if _terrain_angle >= deg_to_rad(35) or not state.data.has("elevation"):
		return _terrain_angle
	var travel = player.velocity * Vector3(1, 0, 1)
	var edge = travel.normalized() * 0.29
	for point in [player.position, player.position + travel * dt + edge, player.position - edge]:
		var ray = PhysicsRayQueryParameters3D.create(point + Vector3.UP * 0.48, point - Vector3.UP * 0.48)
		ray.exclude = [player.get_rid()]
		var hit = get_world_3d().direct_space_state.intersect_ray(ray)
		if hit and hit.collider.has_meta("grove_slope"):
			return deg_to_rad(35)
	return _terrain_angle

func _move(dt: float) -> void:
	_heading += (int(Input.is_key_pressed(KEY_LEFT)) - int(Input.is_key_pressed(KEY_RIGHT))) * dt * 2.0
	_pitch += (int(Input.is_key_pressed(KEY_PAGEUP)) - int(Input.is_key_pressed(KEY_PAGEDOWN))) * dt * 1.25
	_apply_look()
	var forward = int(Input.is_physical_key_pressed(KEY_W) or Input.is_key_pressed(KEY_UP))
	var back = int(Input.is_physical_key_pressed(KEY_S) or Input.is_key_pressed(KEY_DOWN))
	var strafe = int(Input.is_physical_key_pressed(KEY_D)) - int(Input.is_physical_key_pressed(KEY_A))
	var wish = player.basis * Vector3(strafe, 0, back - forward).normalized()
	var speed = 6.25 if Input.is_key_pressed(KEY_SHIFT) else 3.65
	if state.data.has("components"):
		speed *= state.components.speed(state.data)
	player.velocity.x = move_toward(player.velocity.x, wish.x * speed, 31 * dt)
	player.velocity.z = move_toward(player.velocity.z, wish.z * speed, 31 * dt)
	player.velocity.y = maxf(-7, player.velocity.y - 20 * dt)
	if stream and (player.velocity.x != 0.0 or player.velocity.z != 0.0):
		var predicted := player.position + player.velocity * dt
		if not stream.safe_to_move(Vector2(predicted.x, predicted.z)):
			player.velocity.x = 0.0
			player.velocity.z = 0.0
	player.floor_max_angle = _walking_angle(dt)
	player.move_and_slide()
	player.position.x = clampf(player.position.x, -_extent, _extent)
	player.position.z = clampf(player.position.z, -_extent, _extent)
	var surface_y=ground(Vector2(player.position.x,player.position.z))
	if player.position.y < surface_y - 0.3:
		player.position.y = surface_y
		player.velocity.y = 0
	_record_position()
	var pace = Vector2(player.velocity.x, player.velocity.z).length()
	bob += pace * dt * 2.05
	if int(bob / PI) != _last_step and player.is_on_floor():
		_last_step = int(bob / PI)
		fx.cue("step")
	camera.position.y = lerpf(camera.position.y, EYE + sin(bob * 2) * minf(pace, 4) * 0.005, minf(1, dt * 15))
	if _enabled("combat"):
		fx.sway(bob, pace)

func _sight(start: Vector3, end: Vector3, target: Node3D = null) -> bool:
	var q = PhysicsRayQueryParameters3D.create(start, end)
	q.exclude = [player.get_rid()]
	q.hit_from_inside = true
	var hit = get_world_3d().direct_space_state.intersect_ray(q)
	return hit.is_empty() or (target != null and target.is_ancestor_of(hit.collider))

func _face(model: Node3D, toward: Vector3, dt: float) -> void:
	if toward.length_squared() > 0.00001:
		model.rotation.y = lerp_angle(model.rotation.y, atan2(toward.x, toward.z), minf(1, dt * 7))

func _life(dt: float) -> void:
	var foot = player.position if _landscape.has("terrain") or state.data.has("elevation") else player.position * Vector3(1, 0, 1)
	for id in actors:
		var model: Node3D = actors[id]
		var route: Array = state.world.actors[id].get("patrol", [])
		var gap = foot - model.position
		var moving := false
		var made: Dictionary = Objects.edit(state, "actors", id)
		if made.has("pos"):
			moving = ObjectScene.walk(self, id, model, gap, dt)
		elif sim:
			var live=state.data.sim.actors[id]
			var next_pos := _surface(live.pos)
			if live.has("elevation"):next_pos.y=live.elevation
			var motion := next_pos - model.position
			model.position = next_pos
			moving = motion.length_squared() > 0.000001
			if moving:
				_face(model, motion, dt)
			elif gap.length() < 4.7:
				_face(model, gap, dt)
		elif gap.length() < 4.7:
			_face(model, gap, dt)
		elif not route.is_empty():
			var index: int = model.get_meta("patrol_index")
			var pause: float = model.get_meta("pause")
			var next = _surface(route[index]) - model.position
			if pause > 0:
				model.set_meta("pause", pause - dt)
			elif next.length() < 0.16:
				model.set_meta("patrol_index", (index + 1) % route.size())
				model.set_meta("pause", 1.5)
			else:
				moving = true
				model.position += next.normalized() * dt * 1.12
				_ground_model(model)
				_face(model, next, dt)
				state.live["actors." + id] = [model.position.x, model.position.z]
		if made.has("yaw") and not moving: model.rotation.y = deg_to_rad(made.yaw)
		if model.has_meta("grove_rig"): model.set_meta("grove_guard",attack_clock>0.0 and gap.length()<6)
		art.animate(model, elapsed, moving, false)
		if model.has_meta("grove_rig"): art.rig.contacts(model,props)
	for id in enemies:
		var model: Node3D = enemies[id]
		var def = state.world.enemies[id]
		state.live["enemies." + id] = [model.position.x, model.position.z]
		var gap = foot - model.position
		var cd: float = maxf(0.0, model.get_meta("cooldown") - dt)
		var stun:float=model.get_meta("stun",0.0)
		if stun>0.0:
			model.set_meta("stun",maxf(0,stun-dt))
			model.set_meta("cooldown",cd)
			art.animate(model, elapsed, false, false)
			art.rig.contacts(model,props)
			continue
		if def.has("tactics"):
			var motion:bool=tactics.enemy(self,id,dt,cd)
			art.animate(model, elapsed, motion, false)
			art.rig.contacts(model,props)
			continue
		var alert: bool = gap.length() < float(def.get("range", 10.0)) and _sight(Tactics.target_point(model), camera.global_position)
		var moving := false
		if alert:
			_face(model, gap, dt)
			if gap.length() > 1.86:
				model.position += gap.normalized() * dt * 1.96
				_ground_model(model)
				moving = true
			elif cd <= 0 and _grace <= 0:
				cd = 1.3
				var dealt = state.hurt(int(def.get("damage", 10)))
				fx.cue("hurt")
				hud.damage(dealt)
				if state.data.hp <= 0:
					open_panel("death")
					return
		model.set_meta("cooldown", cd)
		art.animate(model, elapsed, moving, false)
		art.rig.contacts(model,props)

func _prop_aim(def: Dictionary) -> float:
	var scale_factor = float(def.get("scale",1))
	if def.has("mesh"):
		return minf(1.35,art.forge.size_of(def.mesh).y*scale_factor*0.62)
	if def.has("box_size"):
		return minf(1.35,def.box_size[1]*scale_factor*0.62)
	return {"pickup": 0.77, "portal": 1.45}.get(def.get("kind",""),1.12)*scale_factor

func _target() -> void:
	var best := -INF
	var cam = camera.global_position
	var forward: Vector3 = -camera.global_basis.z
	var info := {}
	var bearings := []
	var guide := {}
	target_id = ""
	target_table = ""
	for table in ["enemies", "actors", "props"]:
		var group: Dictionary = _options if table == "props" else get(table)
		for id in group:
			var model: Node3D = group[id]
			var def: Dictionary = state.world[table][id]
			var kind: String = def.get("kind", "")
			var origin = model.global_position + Vector3.UP * 1.35
			if table == "enemies":
				origin = Tactics.target_point(model)
			elif table == "props":
				origin = model.global_position + Vector3.UP * _prop_aim(def)
			var line = origin - cam
			var dist = model.position.distance_to(player.position) if _landscape.has("terrain") or state.data.has("elevation") or (table=="actors" and sim and state.data.sim.actors[id].has("elevation")) else Vector2(line.x, line.z).length()
			var enemy = table == "enemies"
			if hud.hints and _waypoint.get("table") == table and _waypoint.id == id:
				guide = {"name": def.name, "bearing": wrapf(atan2(line.x, -line.z) + _heading, -PI, PI), "distance": dist}
			elif dist < 45 and (enemy or table == "actors" or kind in ["portal", "pickup"]):
				var bearing = wrapf(atan2(line.x, -line.z) + _heading, -PI, PI)
				bearings.append([bearing, "enemy" if enemy else ("actor" if table == "actors" else kind)])
			if dist > (maxf(19.0, _attack_range()) if enemy else 9.0):
				continue
			var aim = Tactics.aim_point(model, cam, forward) - cam if enemy else line
			var alignment := forward.dot(aim.normalized())
			var threshold = 0.68 if dist < 1.8 else 0.925
			if enemy and dist > 3:
				threshold = 0.982
			if alignment < threshold:
				continue
			var rank = alignment - dist * 0.004 + (0.35 if dist <= REACH else 0.0) + (0.56 if enemy and dist < 4.5 else 0.0)
			if rank <= best or not _sight(cam, origin, model):
				continue
			best = rank
			target_table = table
			target_id = id
			var verb = "Talk"
			match kind:
				"pickup": verb = "Take"
				"portal": verb = "Travel"
				_:
					if table == "props":
						verb = "Use" if def.has("dialogue") or _triggers.has(id) else "Inspect"
			var limit := REACH
			if enemy:
				limit = _attack_range()
				verb = "Fire" if limit > 3 else "Strike"
			info = {"name": def.name, "verb": verb, "distance": dist, "ready": dist <= limit, "enemy": enemy}
			if enemy:
				info.hp = state.data.enemy_hp[id]
				info.maximum = int(def.get("hp", 40))
	# Wayfinding uses simulation data even outside the rendered window.
	if hud.hints and guide.is_empty() and not _waypoint.is_empty():
		var table: String = _waypoint.table
		var id: String = _waypoint.id
		var record: Dictionary = state.world[table][id]
		var pos := _surface(record.pos)
		if table == "props" and record.has("elevation"):
			pos.y = record.elevation
		if sim and table == "actors":
			var live: Dictionary = state.data.sim.actors[id]
			pos = _surface(live.pos)
			if live.has("elevation"):
				pos.y = live.elevation
		elif stream and table == "enemies":
			var last: Vector2 = stream.enemy_position(id)
			pos = Vector3(last.x, ground(last), last.y)
		var line: Vector3 = pos - cam
		guide = {"name": record.name, "bearing": wrapf(atan2(line.x, -line.z) + _heading, -PI, PI),
			"distance": pos.distance_to(player.position)}
	hud.update_field(state, _heading, info, bearings, _intro > 0, guide)

# Pick the first usable portal on a shortest route. Only graph connectivity is
# assumed here. Within each zone the compass gives a bearing, not a nav mesh.
func _routes() -> Dictionary:
	var origin: String = state.data.zone
	var first_hop := {}
	var queue := [origin]
	var index := 0
	while index < queue.size():
		var z = queue[index]
		index += 1
		for id in _portals[z]:
			var p = state.world.props[id]
			if p.zone != z: continue
			if first_hop.has(p.to) or not state.meets(p.get("requires", {})):
				continue
			first_hop[p.to] = id if z == origin else first_hop[z]
			if p.to != origin:
				queue.append(p.to)
	return first_hop

func _route(step: Dictionary, routes: Dictionary) -> Dictionary:
	var table: String = Goals.TARGETS[step.on]
	var dest: String = step.target
	if table != "zones":
		var record = state.world[table].get(step.target)
		if record == null: return {}
		if table == "props" and (state.data.taken.has(step.target) or not state.meets(record.get("requires", {}))):
			return {}
		if table == "enemies" and state.data.dead.has(step.target):
			return {}
		dest = Objects.zone_of(state, table, step.target)
		if dest == state.data.zone:
			return {"table": table, "id": step.target}
	if not routes.has(dest):
		return {}
	return {"table": "props", "id": routes[dest]}

func _update_header() -> void:
	art.finish.sync(self)
	var active := ""
	var latest := ""
	for id in state.data.quests:
		var q = state.world.quests[id]
		latest = id
		if state.data.quests[id] not in q.end:
			active = id
			if id == _tracked:
				break
	_tracked = active if _enabled("journal") else ""
	var quest = active if active != "" else latest
	if not _enabled("journal"):
		quest = ""
	_waypoint.clear()
	var chosen := ""
	var completed := ""
	var priority := 0
	var routes = {} if state.world.get("goals", {}).is_empty() else _routes()
	for id in state.world.get("goals", {}):
		var goal = state.world.goals[id]
		var done = int(state.data.goals.get(id, 0))
		if done == goal.steps.size():
			if completed != _goal or completed == "":
				completed = id
			continue
		if not state.meets(goal.get("requires", {})):
			continue
		var step = HUD.next_step(state,id,done)
		var marker = {} if step.is_empty() else _route(step, routes)
		var rank = 1 + int(_goal == id) + 2 * int(done > 0)
		if not marker.is_empty():
			rank += 4
		if _pin == "goal." + id:
			rank += 8
		if rank > priority:
			priority = rank
			chosen = id
			_waypoint = marker
	if _tracked != "" and _pin == "quest." + _tracked:
		chosen = ""
		_waypoint.clear()
	elif _pin != "goal." + chosen:
		_pin = ""
	if chosen == "" and quest == "":
		chosen = completed
	_goal = chosen
	hud.set_objective(state, quest, chosen)

func _show_equipment() -> void:
	fx.set_armed(_enabled("combat") and state.data.equipped.weapon!="", Tactics.weapon(state).get("type")=="blade")
	hud.ammo_text=tactics.ammo_text(state)

func _attack_range() -> float:
	var spec=Tactics.weapon(state)
	if spec: return Tactics.reach(spec)
	return 2.8 if state.data.equipped.weapon == "" else 18.0

func _strike(hit: bool) -> void:
	attack_clock = 0.42 if state.data.equipped.weapon == "" else 0.34
	fx.strike()
	hud.strike(hit)

func attack_id(id: String) -> void:
	if not _enabled("combat") or panel != "" or attack_clock > 0 or not enemies.has(id):
		return
	var model: Node3D = enemies[id]
	var distance = (player.position - model.position).length()
	if distance > _attack_range() or not _sight(camera.global_position, Tactics.target_point(model), model):
		hud.tell("Move closer or find a clear shot.", 1.4)
		return
	if Tactics.weapon(state):
		tactics.fire(self)
		return
	var err = _land_attack(id,-1)
	if err != "":
		hud.tell(err)
		return
	_strike(true)

func _land_attack(id:String,damage:int) -> String:
	var model:Node3D=enemies[id]
	var err=state.attack(id,damage,[model.position.x,model.position.z])
	if err!="": return err
	if state.data.dead.has(id): _defeated(id)
	if not state.scripts._errors.is_empty(): _after_scripts()
	return ""

# The player's final blow and a script's look the same.
func _defeated(id:String) -> void:
	var model:Node3D=enemies[id]
	var enemy = state.world.enemies[id]
	var message = enemy.name + " down"
	for item in enemy.get("drops", {}):
		message += "   +%d %s" % [enemy.drops[item], state.world.items[item].name]
	hud.tell(message)
	enemies.erase(id)
	fx.burst(Tactics.target_point(model), region)
	model.free()
	_update_header()

func interact_id(id: String, table: String = "") -> void:
	if panel != "":
		return
	if table.is_empty():
		table = "actors" if actors.has(id) else "props"
	if table not in ["actors", "props"] or not get(table).has(id):
		hud.tell("This object is gone.")
		return
	var model: Node3D = get(table)[id]
	var def: Dictionary = state.world[table][id]
	var gap = model.position - player.position
	var aim = _prop_aim(def) if table == "props" else 1.35
	if gap.length() > REACH or not _sight(camera.global_position, model.global_position + Vector3.UP * aim, model):
		hud.tell("Move closer to " + def.name + ".", 1.4)
		return
	facing_id = id
	station = {}
	var is_station = Exchange.has_station(state.world,table,id)
	var note: String = def.get("text", "")
	if table == "actors":
		var err = state.talk_to(id)
		if err != "":
			hud.tell(err)
			return
		if state.data.talk == "":
			var label: String = def.get("role", "Traveler")
			if sim and (def.has("schedule") or def.has("reaction") or def.has("mind") or not def.get("patrol", []).is_empty()):
				label = state.data.sim.actors[id].activity
			hud.tell(def.name + "   /   " + label)
	else:
		var before: Dictionary = state.data.get("goals", {})
		var timers = state.data.get("timers",{})
		var memories = state.data.get("memories",{})
		var err = state.interact(id)
		if err != "":
			hud.tell(note + "   /   " + err if note != "" else err, 4.0)
			fx.cue("locked")
			return
		var bound = state.data.has("components") and state.data.components.has(id)
		if bound:
			state.components.sync_visuals(state.data, props)
			if state.data.hp <= 0:
				open_panel("death")
				return
		if def.kind == "portal":
			rebuild_zone()
			if partition_error: return
			fx.cue("travel")
			if saves.due(0,true): _auto_save()
			if not state.scripts._errors.is_empty(): _after_scripts()
			return
		if def.kind == "pickup":
			_unmount("props", id)
			var item: Dictionary = state.world.items[def.item]
			var tip := ""
			if _enabled("inventory") and _enabled("combat") and item.kind in ["weapon", "armor", "heal"]:
				tip = "     [I]   Open pack"
			hud.tell("+%d   %s" % [def.get("count", 1), item.name] + tip, 3.5)
			fx.cue("pickup")
		elif is_station:
			pass
		elif state.data.talk == "" and not note.is_empty():
			_log_entry = note
			open_panel("note")
		elif state.data.talk == "":
			var advanced = bound or state.scripts.used.has(id) or before != state.data.get("goals", {}) or timers != state.data.get("timers",{}) or memories != state.data.get("memories",{})
			hud.tell(def.name + ("   /   Activated" if advanced else "   /   No change"), 1.6)
			fx.cue("confirm" if advanced else "locked")
	if is_station: station = {"table":table,"id":id}
	_update_header()
	if not station.is_empty() and state.data.talk == "":
		fx.cue("open")
		open_panel("exchange")
	elif state.data.talk != "":
		fx.cue("open")
		open_panel("dialogue")
	if not state.scripts._errors.is_empty(): _after_scripts()

func choose(index: int) -> void:
	if panel != "dialogue":
		return
	var story: Dictionary = state.data.quests.duplicate()
	var err = state.choose(index)
	if err != "":
		hud.tell(err, 3.0)
		fx.cue("locked")
		return
	fx.cue("confirm")
	_show_equipment()
	for id in state.data.quests:
		if _enabled("journal") and story.get(id, "") != state.data.quests[id]:
			_tracked = id
			hud.tell("Journal updated   /   " + state.world.quests[id].name)
	_update_header()
	open_panel("dialogue" if state.data.talk != "" else ("exchange" if not station.is_empty() else ""))

func use_item(id: String) -> void:
	if panel != "pack" or not _enabled("inventory") or not _enabled("combat"):
		return
	var err = state.use_item(id)
	if err != "":
		hud.tell(err)
		fx.cue("locked")
	else:
		fx.cue("confirm")
		_show_equipment()
		_update_header()
		open_panel("pack")

func open_panel(kind: String) -> void:
	if kind == "exchange" and station.is_empty(): return
	if kind not in ["exchange","dialogue"]: station = {}
	hud.station = station
	if (kind == "pack" and not _enabled("inventory")) or (kind == "journal" and not _enabled("journal")):
		return
	if kind=="slots" and Saves.enabled(state.world) and panel in ["slots","pause","build","death"]:
		if panel!="slots": _slot_origin=panel
		hud.slot_rows=saves.rows(state)
		hud.allow_write=_slot_origin=="pause"
	elif kind=="slots": return
	elif state.data.hp <= 0:
		kind = "death"
	elif Builds.enabled(state.world) and state.data.build.id=="":
		kind = "build"
	# A line may be interrupted during a close, choice, save restore or speaker change.
	if _line_speaker and actors.has(_line_speaker) and actors[_line_speaker].has_meta("grove_rig"):
		art.rig.perform(actors[_line_speaker],Expressions.resolve(state.world,_line_speaker),{})
	_line_speaker=""
	_line_expression={}
	speech.stop_line()
	if kind != "dialogue" and state.data.talk != "":
		state.begin("")
	if kind == "dialogue" and state.data.talk == "":
		kind = ""
	camera.fov = 57
	if kind == "dialogue":
		speech.play_line(state.world,state.data.talk,state,hud.language)
		var voice = Locales.resolve(state.world,state.data.talk,state,hud.language).get("speaker", facing_id)
		_line_speaker=voice
		_line_expression=Expressions.resolve(state.world,voice,state.data.talk,state)
		if actors.has(voice):
			var person = actors[voice]
			if person.has_meta("grove_rig"): art.rig.perform(person,_line_expression,speech.face())
			var gap: Vector3 = person.position - player.position
			var distance = maxf(0.1, Vector2(gap.x, gap.z).length())
			if gap.length() <= REACH and _sight(camera.global_position, person.global_position + Vector3.UP * 1.35, person):
				# Frame the face above dialogue without moving the player.
				_heading = atan2(-gap.x, -gap.z)
				person.rotation.y = _heading
				var eye_y=1.57 + gap.y
				var span=0.85
				if person.has_meta("grove_rig") and (state.world.actors[voice].has("expression") or state.world.dialogue[state.data.talk].has("expression")):
					var rig=person.get_meta("grove_rig")
					eye_y=person.position.y-player.position.y+person.scale.y*rig._point(Vector3(0,1.59,0)).y
					span=0.57*rig.height*person.scale.y
				camera.fov = clampf(rad_to_deg(2 * atan(span / distance)), 12 if span!=0.85 else 21, 57)
				_pitch = atan2(eye_y - camera.position.y, distance) - atan(tan(deg_to_rad(camera.fov) * 0.5) * 0.49)
				_apply_look()
	elif panel == "dialogue":
		_pitch = 0
		_apply_look()
	_pending_action = ""
	panel = kind
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED if panel == "" else Input.MOUSE_MODE_VISIBLE
	hud.menu(kind, state, _log_entry, facing_id, _tracked)
	fx.visible_weapon(panel == "" and _enabled("combat"))

func _on_command(command: String, parameter) -> void:
	if partition_error: return
	match command:
		"trade":
			if panel=="dialogue" and not station.is_empty(): open_panel("exchange")
		"deal":
			if panel!="exchange" or station.is_empty() or not parameter is String: return
			var problem = Exchange.transact(state,station.table,station.id,parameter)
			if problem:
				fx.cue("locked")
				hud.tell(problem)
				return
			fx.cue("pickup")
			_show_equipment()
			_update_header()
			open_panel("exchange")
		"build","begin":
			if panel!="build": return
			var problem=state.select_build(parameter,hud.custom_points if command=="begin" else {})
			if problem:
				hud.tell(problem)
				return
			_update_header()
			open_panel("")
			hud.tell(Builds.summary(state),3.5)
		"custom":
			if panel!="build": return
			hud.custom_profile=parameter
			hud.custom_points={} if not parameter else state.world.builds.profiles[parameter].skills.duplicate()
			open_panel("build")
		"point":
			if panel!="build" or not hud.custom_profile: return
			var adjusted=hud.custom_points.duplicate()
			adjusted[parameter[0]]=int(adjusted.get(parameter[0],0))+parameter[1]
			if Builds.valid_points(adjusted,state.world.builds.budget):
				hud.custom_points=adjusted
				open_panel("build")
		"close": open_panel("")
		"save": quicksave()
		"load": quickload()
		"backup": quickload(SLOT + ".bak")
		"slots": open_panel("slots")
		"return_slots": open_panel(_slot_origin)
		"save_named","restore_named","restore_previous":
			if panel!="slots" or not parameter is int or parameter<0 or parameter>=hud.slot_rows.size(): return
			var row=hud.slot_rows[parameter]
			if command=="save_named" and hud.allow_write and not row.auto and row.get("writable",true):
				quicksave(row.path)
				open_panel("slots")
			elif command=="restore_named" and row.valid: quickload(row.path)
			elif command=="restore_previous" and row.backup: quickload(row.recover)
		"language":
			if panel=="pause" and hud.languages.size()>1:
				hud.language=hud.languages[(hud.languages.find(hud.language)+1)%hud.languages.size()]
				open_panel("pause")
		"restart": boot(state.authored)
		"hints": _toggle_hints()
		"choose": choose(parameter)
		"use": use_item(parameter)
		"track":
			_tracked = parameter
			_pin = "quest." + _tracked
			_update_header()
			open_panel("")
		"goal":
			_pin = "goal." + parameter
			_update_header()
			open_panel("")
		"quit": get_tree().quit()

func _toggle_hints() -> void:
	hud.hints = not hud.hints
	_update_header()
	if panel == "pause":
		open_panel("pause")
	else:
		hud.tell("Objective hints on" if hud.hints else "Objective hints off", 1.4)

func _auto_save():
	if state.data.hp<=0 or panel!="": return
	var path=saves.next_auto(state)
	if path=="":
		hud.tell("Autosaves belong to another revision.",4.0)
		return
	_record_position()
	state.data.yaw=_heading
	var err=state.save_game(path)
	hud.tell("Autosaved" if not err else "Autosave failed · "+err,1.8 if not err else 5.0)

func quicksave(path: String = SLOT) -> String:
	if partition_error: return partition_error
	if state.data.hp <= 0:
		return "Cannot save after death."
	_record_position()
	state.data.yaw = _heading
	var err = state.save_game(path)
	hud.tell("Game saved" if err == "" else err)
	fx.cue("confirm" if err == "" else "locked")
	return err

func quickload(path: String = SLOT) -> String:
	if partition_error: return partition_error
	_write_script_errors()
	var err = state.load_game(path)
	if err == "":
		state.scripts.take_messages()
		state.scripts.moved = false
		_goal = ""
		_pin = ""
		saves.reset(state,save_prefix)
		_setup_sim()
		rebuild_zone()
		if partition_error: return partition_error
	hud.tell("Game restored" if err == "" else err)
	fx.cue("open" if err == "" else "locked")
	return err

