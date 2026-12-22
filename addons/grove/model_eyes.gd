@tool
extends RefCounted
## Visual self-check for connected models (Stage 3: Eyes).
## Renders changed objects, characters and places in a private, on-demand
## Grove SubViewport (never the desktop or editor window, never saved outside
## temporary test folders) and lets the same model inspect, request another
## angle, fix mistakes related to the user's request, or finish.
const Store = preload("res://addons/grove/workspace.gd")
const Review = preload("res://addons/grove/change_review.gd")
const Stage = preload("res://addons/grove/stage.gd")
const RoomGroup = preload("res://addons/grove/room_group.gd")
const Playable = preload("res://runtime/playable.gd")
const Terrain = preload("res://runtime/terrain.gd")
const Settings = preload("res://runtime/settings.gd")
const Expressions = preload("res://runtime/expressions.gd")

const CLOSEUP_SIZE := Vector2i(512, 512)
const SCENE_SIZE := Vector2i(512, 384)
const JPEG_QUALITY := 0.85
const MAX_AUTO_SHOTS := 6
const MAX_LOOK_SHOTS := 4
const EYE_HEIGHT := 1.64
const POSE_TIME := 0.22

const PROP_VISUAL_FIELDS := [
	"kind", "mesh", "finish", "color", "texture", "scale", "yaw", "pos",
	"box_size", "elevation", "level", "building", "lod", "item", "zone", "room_id"
]
const ACTOR_VISUAL_FIELDS := [
	"color", "pos", "elevation", "yaw", "scale", "rig", "expression",
	"patrol", "schedule", "reaction", "zone", "mesh", "finish"
]
const ENEMY_VISUAL_FIELDS := [
	"color", "pos", "yaw", "scale", "kind", "mesh", "finish",
	"rig", "expression", "tactics", "zone", "item"
]
const ZONE_VISUAL_FIELDS := ["style", "terrain"]
const ROOM_NORMALS := {
	"front": Vector3.BACK, "back": Vector3.FORWARD,
	"left": Vector3.LEFT, "right": Vector3.RIGHT
}
const NAMED_ANGLES := {
	"front": [0.0, 8.0],
	"back": [180.0, 10.0],
	"left": [-90.0, 8.0],
	"right": [90.0, 8.0],
	"side": [90.0, 10.0],
	"three_quarter": [32.0, 16.0],
	"front_three_quarter": [32.0, 16.0],
	"back_three_quarter": [-140.0, 18.0],
	"top": [0.0, 78.0]
}
const ANGLE_TITLES := {
	"front": "front",
	"back": "back",
	"left": "left side",
	"right": "right side",
	"side": "side",
	"three_quarter": "front three-quarter",
	"front_three_quarter": "front three-quarter",
	"back_three_quarter": "back three-quarter",
	"top": "top-down",
	"face": "face close-up",
	"pose": "mid-motion pose",
	"surroundings": "surroundings",
	"arrival": "player arrival view",
	"overview": "elevated overview"
}
const LOOK_GUIDE := 'You can ask for another view by returning {"look":{"target":"props.id|actors.id|enemies.id|zones.id","angle":"front|back|left|right|three_quarter|top|face|pose|surroundings|arrival|overview" or [yaw_deg,pitch_deg]}} (or an array of up to 4 views), with or without edits.'


static func can_capture(model) -> bool:
	if model and model.get("eyes_capture") is Callable and model.eyes_capture.is_valid():
		return true
	return DisplayServer.get_name() != "headless"


static func _field_changed(field:String, table:String, before_val, after_val) -> bool:
	if field in ["Add", "Remove"]:
		return table in ["props", "actors", "enemies", "zones"]
	match table:
		"props": return field in PROP_VISUAL_FIELDS
		"actors": return field in ACTOR_VISUAL_FIELDS
		"enemies": return field in ENEMY_VISUAL_FIELDS
		"zones": return field in ZONE_VISUAL_FIELDS
		"dialogue": return field == "expression"
		"World":
			if field in ["theme", "spawn", "spawn_elevation", "textures"]:
				return true
			if field == "simulation":
				var b = before_val if before_val is Dictionary else {}
				var a = after_val if after_val is Dictionary else {}
				return b.get("daylight", true) != a.get("daylight", true) or b.get("start", 480) != a.get("start", 480)
	return false


static func analyze_changes(before:Dictionary, after:Dictionary, ops:Array=[]) -> Dictionary:
	var diff = Store.compare(before, after)
	var props := {}
	var actors := {}
	var enemies := {}
	var zones := {}
	var touched_zones := {}
	var expression_lines := {}
	var non_expression_changes := {}
	var start_zone := str(after.get("start", "main"))
	for change in diff:
		var rec:String = str(change.record)
		var field:String = str(change.field)
		var table := "World" if rec == "World" else rec.get_slice(".", 0)
		var id := "" if rec == "World" else rec.get_slice(".", 1)
		if not _field_changed(field, table, change.before, change.after):
			continue
		if table == "World":
			if after.get("zones", {}).has(start_zone):
				zones[start_zone] = true
				touched_zones[start_zone] = true
		elif table == "zones":
			if after.get("zones", {}).has(id):
				zones[id] = true
				touched_zones[id] = true
		elif table == "dialogue":
			var dlg = after.get("dialogue", {}).get(id, {})
			var speaker = str(dlg.get("speaker", ""))
			if speaker and after.get("actors", {}).has(speaker):
				actors[speaker] = true
				expression_lines[speaker] = id
				var z = str(after.actors[speaker].get("zone", start_zone))
				if after.get("zones", {}).has(z): touched_zones[z] = true
		elif table in ["props", "actors", "enemies"]:
			var current = after.get(table, {}).get(id)
			if current is Dictionary:
				var z = str(current.get("zone", start_zone))
				if after.get("zones", {}).has(z): touched_zones[z] = true
				match table:
					"props": props[id] = true
					"actors":
						actors[id] = true
						if field != "expression": non_expression_changes["actors." + id] = true
					"enemies":
						enemies[id] = true
						if field != "expression": non_expression_changes["enemies." + id] = true
			else:
				var prev = before.get(table, {}).get(id)
				var z = str(prev.get("zone", start_zone)) if prev is Dictionary else start_zone
				if after.get("zones", {}).has(z):
					zones[z] = true
					touched_zones[z] = true
	# Preserve op order for deterministic primary focus.
	var prop_list := _ordered_keys(props, ops, "props")
	var actor_list := _ordered_keys(actors, ops, "actors")
	var enemy_list := _ordered_keys(enemies, ops, "enemies")
	var zone_list := _ordered_keys(zones, ops, "zones")
	var touched_list := _ordered_keys(touched_zones, ops, "zones")
	var has_visual := not (prop_list.is_empty() and actor_list.is_empty() and enemy_list.is_empty() and zone_list.is_empty())
	return {
		"has_visual": has_visual,
		"props": prop_list,
		"actors": actor_list,
		"enemies": enemy_list,
		"zones": zone_list,
		"touched_zones": touched_list,
		"expression_lines": expression_lines,
		"non_expression_changes": non_expression_changes
	}


static func _ordered_keys(present:Dictionary, ops:Array, table:String) -> Array:
	var out := []
	for op in ops:
		if op is Dictionary and op.get("table") == table and present.has(op.get("id", "")):
			var id = str(op.id)
			if id not in out: out.append(id)
	var rest := present.keys()
	rest.sort()
	for id in rest:
		if id not in out: out.append(id)
	return out


static func visual_fingerprint(world:Dictionary) -> String:
	var snap := {
		"start": world.get("start", "main"),
		"spawn": world.get("spawn", [0, 7]),
		"spawn_elevation": world.get("spawn_elevation", null),
		"theme": world.get("theme", {}),
		"textures": world.get("textures", null),
		"sim_daylight": world.get("simulation", {}).get("daylight", true),
		"sim_start": world.get("simulation", {}).get("start", 480),
		"zones": {},
		"props": {},
		"actors": {},
		"enemies": {},
		"dialogue_expr": {}
	}
	for id in world.get("zones", {}):
		var z = world.zones[id]
		snap.zones[id] = {"style": z.get("style", ""), "terrain": z.get("terrain", null)}
	for id in world.get("props", {}):
		var p = world.props[id]
		var row := {}
		for k in PROP_VISUAL_FIELDS:
			if p.has(k): row[k] = p[k]
		snap.props[id] = row
	for id in world.get("actors", {}):
		var a = world.actors[id]
		var row := {}
		for k in ACTOR_VISUAL_FIELDS:
			if a.has(k): row[k] = a[k]
		snap.actors[id] = row
	for id in world.get("enemies", {}):
		var e = world.enemies[id]
		var row := {}
		for k in ENEMY_VISUAL_FIELDS:
			if e.has(k): row[k] = e[k]
		snap.enemies[id] = row
	for id in world.get("dialogue", {}):
		var d = world.dialogue[id]
		if d.has("expression"):
			snap.dialogue_expr[id] = {"speaker": d.get("speaker", ""), "expression": d.expression}
	return JSON.stringify(snap, "", true, true).sha256_text()


static func _entity_traits(world:Dictionary, table:String, id:String) -> Dictionary:
	var rec:Dictionary = world.get(table, {}).get(id, {})
	var is_shell:bool = table == "props" and (rec.get("kind") in ["building", "level"] or RoomGroup.is_room(rec))
	var talks:bool = table == "actors" or rec.has("expression") or rec.has("voice") or str(rec.get("dialogue", "")) != "" or rec.has("rig")
	if not talks and table == "enemies" and Playable.enemy_body(rec) == "actors":
		talks = true
	if not talks and table == "actors":
		talks = true
	var moves:bool = rec.has("rig") or table == "enemies"
	if rec.get("patrol") is Array and not rec.patrol.is_empty(): moves = true
	if rec.get("schedule") is Array and not rec.schedule.is_empty(): moves = true
	if rec.has("reaction"): moves = true
	var mesh = rec.get("mesh")
	if mesh is Dictionary:
		if (mesh.get("clips") is Dictionary and not mesh.clips.is_empty()) or (mesh.get("clips") is Array and not mesh.clips.is_empty()):
			moves = true
		if (mesh.get("bones") is Dictionary and not mesh.bones.is_empty()) or (mesh.get("bones") is Array and not mesh.bones.is_empty()):
			moves = true
		if (mesh.get("shapes") is Dictionary and not mesh.shapes.is_empty()) or (mesh.get("faces") is Dictionary and not mesh.faces.is_empty()):
			talks = true
	return {"shell": is_shell, "talks": talks, "moves": moves}


static func _shot(target:String, angle:Variant, lighting:String, world:Dictionary, expression_line:String="", clip:String="", time_sec:float=-1.0) -> Dictionary:
	var sz := CLOSEUP_SIZE if lighting == "neutral" else SCENE_SIZE
	var table := target.get_slice(".", 0)
	var id := target.get_slice(".", 1)
	var rec:Dictionary = world.get(table, {}).get(id, {})
	var name := str(rec.get("name", id))
	var zone_id := id if table == "zones" else str(rec.get("zone", world.get("start", "main")))
	var angle_desc := ""
	if angle is Array and angle.size() >= 2:
		angle_desc = "yaw %d°, pitch %d°" % [roundi(float(angle[0])), roundi(float(angle[1]))]
	else:
		angle_desc = ANGLE_TITLES.get(str(angle), str(angle))
	var light_desc := "neutrally lit close-up" if lighting == "neutral" else "in-scene lighting and fog"
	var place_tag := (" in zones." + zone_id) if table != "zones" and lighting == "scene" else ""
	var title := "%s (%s)" % [target, name] if name and name.to_lower() != id.to_lower() else target
	return {
		"target": target,
		"table": table,
		"id": id,
		"zone": zone_id,
		"angle": angle,
		"angle_desc": angle_desc,
		"lighting": lighting,
		"width": sz.x,
		"height": sz.y,
		"expression_line": expression_line,
		"clip": clip,
		"time": time_sec,
		"caption": "(%s, %s): %s%s" % [light_desc, angle_desc, title, place_tag]
	}


static func _single_room_root(world:Dictionary, changes:Dictionary) -> String:
	if not changes.actors.is_empty() or not changes.enemies.is_empty() or not changes.zones.is_empty():
		return ""
	if changes.props.is_empty(): return ""
	var room_id := ""
	for id in changes.props:
		var p = world.get("props", {}).get(id, {})
		if RoomGroup.is_room(p):
			if room_id and room_id != id: return ""
			room_id = id
		elif p.get("room_id") is String and p.room_id:
			if room_id and room_id != p.room_id: return ""
			room_id = p.room_id
		else:
			return ""
	if room_id and world.get("props", {}).has(room_id):
		return room_id
	return ""


static func _entity_shots(world:Dictionary, table:String, id:String, compact:bool, changes:Dictionary) -> Array:
	var tag := table + "." + id
	var traits := _entity_traits(world, table, id)
	var expr_line := str(changes.get("expression_lines", {}).get(id, ""))
	if traits.shell:
		var out := [
			_shot(tag, "front_three_quarter", "scene", world),
			_shot(tag, "back_three_quarter", "scene", world)
		]
		if not compact: out.append(_shot(tag, "surroundings", "scene", world))
		return out
	var expr_only:bool = table == "actors" and not changes.get("non_expression_changes", {}).has(tag) and (expr_line != "" or world.get("actors", {}).get(id, {}).has("expression"))
	if expr_only:
		var out := [_shot(tag, "face", "neutral", world, expr_line)]
		if not compact:
			out.append(_shot(tag, "front_three_quarter", "neutral", world, expr_line))
			out.append(_shot(tag, "surroundings", "scene", world, expr_line))
		else:
			out.append(_shot(tag, "surroundings", "scene", world, expr_line))
		return out
	if traits.talks or traits.moves:
		if compact:
			var out := [_shot(tag, "front_three_quarter", "neutral", world, expr_line)]
			if traits.talks: out.append(_shot(tag, "face", "neutral", world, expr_line))
			elif traits.moves: out.append(_shot(tag, "pose", "neutral", world, expr_line))
			out.append(_shot(tag, "surroundings", "scene", world, expr_line))
			return out
		var out := [
			_shot(tag, "front_three_quarter", "neutral", world, expr_line),
			_shot(tag, "back_three_quarter", "neutral", world, expr_line)
		]
		if traits.talks: out.append(_shot(tag, "face", "neutral", world, expr_line))
		if traits.moves: out.append(_shot(tag, "pose", "neutral", world, expr_line))
		out.append(_shot(tag, "surroundings", "scene", world, expr_line))
		return out
	if compact:
		return [
			_shot(tag, "front_three_quarter", "neutral", world),
			_shot(tag, "back_three_quarter", "neutral", world),
			_shot(tag, "surroundings", "scene", world)
		]
	return [
		_shot(tag, "front_three_quarter", "neutral", world),
		_shot(tag, "side", "neutral", world),
		_shot(tag, "back_three_quarter", "neutral", world),
		_shot(tag, "surroundings", "scene", world)
	]


static func plan_shots(world:Dictionary, changes:Dictionary, zones_only:Array=[]) -> Dictionary:
	var shots := []
	var omitted := []
	if not zones_only.is_empty():
		for z in zones_only:
			if not world.get("zones", {}).has(z): continue
			if shots.size() + 2 <= MAX_AUTO_SHOTS:
				shots.append(_shot("zones." + z, "arrival", "scene", world))
				shots.append(_shot("zones." + z, "overview", "scene", world))
			else:
				omitted.append("zones." + z)
		return {"shots": shots, "omitted": omitted}

	var room_root := _single_room_root(world, changes)
	if room_root:
		return {"shots": _entity_shots(world, "props", room_root, false, changes), "omitted": []}

	var entities := []
	for id in changes.actors: entities.append(["actors", id])
	for id in changes.enemies: entities.append(["enemies", id])
	for id in changes.props: entities.append(["props", id])

	var whole_place:bool = (not changes.zones.is_empty() and entities.size() != 1) or entities.size() >= 3
	if whole_place:
		var target_zones := []
		for z in changes.zones:
			if z not in target_zones and world.get("zones", {}).has(z): target_zones.append(z)
		for z in changes.touched_zones:
			if z not in target_zones and world.get("zones", {}).has(z): target_zones.append(z)
		for z in target_zones:
			if shots.size() + 2 <= MAX_AUTO_SHOTS:
				shots.append(_shot("zones." + z, "arrival", "scene", world))
				shots.append(_shot("zones." + z, "overview", "scene", world))
			else:
				omitted.append("zones." + z)
		return {"shots": shots, "omitted": omitted}

	if not changes.zones.is_empty() and entities.size() == 1:
		var z = changes.zones[0]
		if world.get("zones", {}).has(z):
			shots.append(_shot("zones." + z, "arrival", "scene", world))
			shots.append(_shot("zones." + z, "overview", "scene", world))
		var ent = entities[0]
		shots.append_array(_entity_shots(world, ent[0], ent[1], true, changes))
		return {"shots": shots.slice(0, MAX_AUTO_SHOTS), "omitted": omitted}

	var compact := entities.size() > 1
	for ent in entities:
		shots.append_array(_entity_shots(world, ent[0], ent[1], compact, changes))
	return {"shots": shots.slice(0, MAX_AUTO_SHOTS), "omitted": omitted}


static func _resolve_target(raw_target:String, world:Dictionary) -> String:
	var target := raw_target.strip_edges()
	if target.is_empty(): return ""
	if "." in target:
		var table := target.get_slice(".", 0)
		var id := target.get_slice(".", 1)
		if table in ["props", "actors", "enemies", "zones"] and world.get(table, {}).has(id):
			return table + "." + id
		return ""
	var hits := []
	for table in ["props", "actors", "enemies", "zones"]:
		if world.get(table, {}).has(target):
			hits.append(table + "." + target)
	return hits[0] if hits.size() == 1 else ""


static func parse_look_request(raw_look, world:Dictionary) -> Dictionary:
	var items := []
	if raw_look is Dictionary:
		items = [raw_look]
	elif raw_look is Array:
		items = raw_look
	else:
		return {"shots": [], "errors": ["look must be an object or array of {target, angle} views."]}
	if items.is_empty():
		return {"shots": [], "errors": []}
	var shots := []
	var errors := []
	var clipped := items.size() > MAX_LOOK_SHOTS
	for entry in items.slice(0, MAX_LOOK_SHOTS):
		if not entry is Dictionary:
			errors.append("Each look entry must be a JSON object with target and angle.")
			continue
		var target := _resolve_target(str(entry.get("target", "")), world)
		if target.is_empty():
			errors.append("Unknown look target %s. Name an existing props.id, actors.id, enemies.id, or zones.id." % JSON.stringify(str(entry.get("target", ""))))
			continue
		var table := target.get_slice(".", 0)
		var angle = entry.get("angle", "arrival" if table == "zones" else "three_quarter")
		var lighting := "scene" if table == "zones" else "neutral"
		if str(entry.get("lighting", "")) == "scene":
			lighting = "scene"
		var valid_angle := false
		if angle is Array and angle.size() == 2 and (angle[0] is int or angle[0] is float) and (angle[1] is int or angle[1] is float):
			angle = [float(angle[0]), clampf(float(angle[1]), -60.0, 85.0)]
			valid_angle = true
		elif angle is String:
			var key:String = str(angle).strip_edges().to_lower().replace("-", "_").replace(" ", "_")
			if table == "zones":
				if key in ["arrival", "overview", "top"]:
					angle = key
					valid_angle = true
				elif NAMED_ANGLES.has(key):
					angle = NAMED_ANGLES[key]
					valid_angle = true
			else:
				if key in ["surroundings", "face", "pose"] or NAMED_ANGLES.has(key):
					angle = key
					if key == "surroundings": lighting = "scene"
					valid_angle = true
		if not valid_angle:
			errors.append("Unsupported look angle %s for %s." % [JSON.stringify(angle), target])
			continue
		var clip := str(entry.get("clip", "")).strip_edges().to_lower()
		var t_val := float(entry.get("time", -1.0)) if (entry.get("time") is int or entry.get("time") is float) else -1.0
		shots.append(_shot(target, angle, lighting, world, "", clip, t_val))
	if clipped:
		errors.append("Grove took the first %d requested views." % MAX_LOOK_SHOTS)
	return {"shots": shots, "errors": errors}


static func _look_signature(shots:Array) -> String:
	var rows := []
	for s in shots:
		rows.append([s.target, s.angle, s.lighting, s.clip, s.time])
	return JSON.stringify(rows, "", true, true)


static func format_visual_prompt(shots:Array, role:String, omitted:Array=[], look_errors:Array=[], is_checkpoint:bool=false, revision_note:String="") -> String:
	var lines := PackedStringArray()
	if is_checkpoint:
		lines.append("Visual checkpoint: pictures of your completed area(s) are attached.")
	else:
		lines.append("Visual review: pictures of your current preview are attached.")
	if not revision_note.strip_edges().is_empty():
		lines.append("Revision note: " + JSON.stringify(revision_note))
	lines.append("Fix ONLY mistakes related to the user's request—do not restyle or alter unrelated parts of the scene.")
	lines.append("Neutrally lit close-ups show shape, proportions, face, and materials clearly; in-scene views show the actual game lighting, fog, and surroundings.")
	for i in shots.size():
		lines.append("Picture %d %s" % [i + 1, shots[i].caption])
	if not omitted.is_empty():
		lines.append("Other changed areas not pictured yet: " + ", ".join(omitted) + ".")
	if not look_errors.is_empty():
		lines.append("View request note: " + " ".join(look_errors))
	lines.append(LOOK_GUIDE)
	if is_checkpoint:
		lines.append("Include any fixes for what you see alongside your next build edits, or leave out fixes if the pictured area looks right.")
	else:
		var empty_reply := "{}" if role in ["writing", "textures", "modeling", "animation", "combat", "simulation", "sculpting", "surfaces", "rigging", "acting", "voices", "progression", "tactics"] else '{"ops":[]}'
		lines.append("Return edits in the same JSON format if something related to the request needs fixing, request another view with look, or return %s if the preview looks right." % empty_reply)
	return "\n".join(lines)


static func _label_images(shots:Array, raw_images:Array) -> Array:
	var out := []
	for i in mini(shots.size(), raw_images.size()):
		var img:Dictionary = raw_images[i].duplicate()
		img.label = "Picture %d %s" % [i + 1, shots[i].caption]
		img.target = shots[i].target
		img.angle = shots[i].angle
		img.angle_desc = shots[i].angle_desc
		img.lighting = shots[i].lighting
		out.append(img)
	return out


# Render all requested shots in a private on-demand Stage SubViewport and free
# every rendering resource before returning so idle fans stay quiet.
static func capture_shots(host:Node, world:Dictionary, shots:Array, cancelled:=Callable()) -> Dictionary:
	if shots.is_empty():
		return {"images": [], "errors": []}
	if host and host.get("eyes_capture") is Callable and host.eyes_capture.is_valid():
		var custom = await host.eyes_capture.call(world, shots)
		if custom is Dictionary:
			var imgs = custom.get("images", [])
			return {"images": _label_images(shots, imgs), "errors": custom.get("errors", [])}
		return {"images": [], "errors": ["Capture stub returned invalid data."]}
	if DisplayServer.get_name() == "headless":
		return {"images": [], "errors": []}
	if not is_instance_valid(host) or not host.is_inside_tree():
		return {"images": [], "errors": ["Viewport host is not in the scene tree."]}

	var playable := Playable.world(world)
	var holder := Node.new()
	holder.name = "GroveModelEyesCapture"
	host.add_child(holder)
	var capture_stage := Stage.new()
	capture_stage.hide()
	capture_stage.stretch = false
	capture_stage.set_process(false)
	capture_stage.set_process_input(false)
	capture_stage.set_physics_process(false)
	holder.add_child(capture_stage)
	# Reparent SubViewport directly under holder so it renders strictly offscreen
	# on UPDATE_ONCE without ever drawing onto Studio's UI window.
	var vp:SubViewport = capture_stage.vp
	capture_stage.remove_child(vp)
	holder.add_child(vp)
	vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
	vp.msaa_3d = Viewport.MSAA_2X
	capture_stage.ring.visible = false
	capture_stage.gizmo.visible = false

	var studio_rig := _make_neutral_rig(vp)
	var rendered_key := ""
	var results := []
	var errors := []
	results.resize(shots.size())
	var ok_count := 0

	# Group shot indices by zone to minimize scene rebuilds while preserving order.
	var zone_groups := {}
	var zone_order := []
	for i in shots.size():
		var z := str(shots[i].zone)
		if not playable.zones.has(z): z = playable.start
		if not zone_groups.has(z):
			zone_groups[z] = []
			zone_order.append(z)
		zone_groups[z].append(i)

	for z in zone_order:
		if cancelled.is_valid() and cancelled.call(): break
		var indices:Array = zone_groups[z]
		var first_scene_frame := true
		for idx in indices:
			if cancelled.is_valid() and cancelled.call(): break
			var shot:Dictionary = shots[idx]
			var focus := {"table": shot.table, "id": shot.id} if shot.table != "zones" else {}
			var stream_cfg = Settings.resolve(playable).streaming
			var needs_render:bool = rendered_key != z or (playable.has("partition") and bool(stream_cfg.enabled))
			if needs_render:
				capture_stage.render(world, z, focus)
				if ResourceLoader.exists("res://runtime/sculpt.gd"):
					var sculpt = load("res://runtime/sculpt.gd")
					if sculpt and sculpt.has_method("settle"):
						sculpt.settle()
				capture_stage.ring.visible = false
				capture_stage.gizmo.visible = false
				rendered_key = z
				first_scene_frame = true
			var shot_result := await _capture_one(host, capture_stage, vp, studio_rig, playable, shot, first_scene_frame)
			first_scene_frame = false
			if shot_result.has("error"):
				errors.append(str(shot_result.error))
			else:
				results[idx] = shot_result
				ok_count += 1

	vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
	capture_stage.camera.environment = null
	capture_stage.reset_scene()
	holder.free()

	var final_images := []
	var final_shots := []
	for i in shots.size():
		if results[i] is Dictionary:
			final_images.append(results[i])
			final_shots.append(shots[i])
	return {"images": _label_images(final_shots, final_images), "errors": errors}


static func _make_neutral_rig(vp:SubViewport) -> Dictionary:
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color("2b3842")
	var sky := Sky.new()
	var sky_mat := ProceduralSkyMaterial.new()
	sky_mat.sky_top_color = Color("7b8e9c")
	sky_mat.sky_horizon_color = Color("bcc8d1")
	sky_mat.ground_bottom_color = Color("3a454d")
	sky_mat.ground_horizon_color = Color("6b7882")
	sky.sky_material = sky_mat
	sky.radiance_size = Sky.RADIANCE_SIZE_64
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("eef4f8")
	env.ambient_light_energy = 0.62
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY

	var rig_root := Node3D.new()
	rig_root.name = "NeutralStudioLights"
	rig_root.visible = false
	vp.add_child(rig_root)

	var key := DirectionalLight3D.new()
	key.light_color = Color("fff6eb")
	key.light_energy = 1.15
	key.shadow_enabled = false
	rig_root.add_child(key)

	var fill := DirectionalLight3D.new()
	fill.light_color = Color("d8e8f8")
	fill.light_energy = 0.65
	fill.shadow_enabled = false
	rig_root.add_child(fill)

	var rim := DirectionalLight3D.new()
	rim.light_color = Color("e6f0ff")
	rim.light_energy = 0.55
	rim.shadow_enabled = false
	rig_root.add_child(rim)

	return {"env": env, "root": rig_root, "key": key, "fill": fill, "rim": rim}


static func _orient_studio_lights(studio_rig:Dictionary, cam_basis:Basis) -> void:
	# Light relative to camera basis so every side (front, back, profile, face)
	# has crisp key/fill/rim modeling and never falls into silhouette.
	var fwd := -cam_basis.z
	var right := cam_basis.x
	var up := cam_basis.y
	var key_dir := (fwd * 0.72 + right * 0.48 - up * 0.50).normalized()
	var fill_dir := (fwd * 0.65 - right * 0.68 - up * 0.34).normalized()
	var rim_dir := (-fwd * 0.78 - right * 0.32 - up * 0.54).normalized()
	studio_rig.key.basis = Basis.looking_at(key_dir, Vector3.UP)
	studio_rig.fill.basis = Basis.looking_at(fill_dir, Vector3.UP)
	studio_rig.rim.basis = Basis.looking_at(rim_dir, Vector3.UP)


static func _find_head_frame(node:Node3D, box:AABB) -> Dictionary:
	if node.has_meta("grove_rig"):
		var rig = node.get_meta("grove_rig")
		var head_local:Vector3 = rig._joint_pose("Head").origin + Vector3(0, 0.103 * rig.torso, 0.07 * rig.height)
		return {
			"center": node.global_transform * head_local,
			"radius": maxf(0.18, 0.15 * rig.height) * maxf(node.scale.y, 0.2)
		}
	# Support Stage 1 custom skeletons automatically by searching for a head bone.
	for skel in node.find_children("*", "Skeleton3D", true, false):
		for b in skel.get_bone_count():
			if "head" in skel.get_bone_name(b).to_lower():
				var pose:Transform3D = skel.global_transform * skel.get_bone_global_pose(b)
				return {
					"center": pose.origin + Vector3(0, box.size.y * 0.04, 0),
					"radius": clampf(box.size.y * 0.16, 0.14, 0.6)
				}
	var head_node := node.find_child("Head", true, false)
	if head_node is Node3D:
		return {
			"center": head_node.global_position + Vector3(0, 0.02 * maxf(node.scale.y, 0.2), 0),
			"radius": maxf(0.20, 0.22 * maxf(node.scale.y, 0.2))
		}
	var c := box.get_center()
	return {
		"center": Vector3(c.x, box.position.y + box.size.y * 0.80, c.z),
		"radius": maxf(0.22, box.size.y * 0.22)
	}


static func _fit_distance(corners:Array, center:Vector3, cam_basis:Basis, fov_deg:float, aspect:float, fill:float=0.76) -> float:
	var half_w := 0.05
	var half_h := 0.05
	var half_d := 0.05
	for corner in corners:
		var rel:Vector3 = corner - center
		half_w = maxf(half_w, absf(rel.dot(cam_basis.x)))
		half_h = maxf(half_h, absf(rel.dot(cam_basis.y)))
		half_d = maxf(half_d, absf(rel.dot(cam_basis.z)))
	var tan_v := tan(deg_to_rad(fov_deg * 0.5))
	var tan_h := tan_v * maxf(aspect, 0.25)
	var dist := maxf(half_h / (tan_v * fill), half_w / (tan_h * fill)) + half_d
	return maxf(dist, 0.35)


static func _box_corners(box:AABB) -> Array:
	var out := []
	for i in 8:
		out.append(box.get_endpoint(i))
	return out


static func _apply_pose(capture_stage, playable:Dictionary, entry:Dictionary, shot:Dictionary) -> void:
	if not entry.get("actor", false): return
	var node:Node3D = entry.node
	var angle_str := str(shot.angle)
	var is_pose:bool = angle_str == "pose" or str(shot.clip) != "" or float(shot.time) >= 0.0
	var moving:bool = is_pose and str(shot.clip) not in ["idle", "talk", "guard"]
	var talking:bool = str(shot.clip) == "talk"
	var t:float = float(shot.time) if float(shot.time) >= 0.0 else (POSE_TIME if is_pose else 0.0)
	if node.has_meta("grove_rig"):
		var rig = node.get_meta("grove_rig")
		rig.last_time = -1
		rig.move_weight = 1.0 if moving else 0.0
		rig.speech_weight = 1.0 if talking else 0.0
		rig.guard_weight = 1.0 if shot.clip == "guard" else 0.0
		rig.cycle = 0.25 if moving else 0.0
		node.set_meta("grove_guard", shot.clip == "guard")
	capture_stage.art.animate(node, t, moving, talking)
	if node.has_meta("grove_rig"):
		if shot.lighting == "scene":
			capture_stage.art.rig.contacts(node, capture_stage.handles, true)
		var rec:Dictionary = playable.get(shot.table, {}).get(shot.id, {})
		var expr:Dictionary = rec.get("expression", {})
		if shot.expression_line:
			expr = Expressions.resolve(playable, shot.id, shot.expression_line)
		elif expr.is_empty() and shot.table == "actors" and rec.get("dialogue", ""):
			expr = Expressions.resolve(playable, shot.id, str(rec.dialogue))
		capture_stage.art.rig.perform(node, expr, {})
	else:
		# Keep unrigged actors' eyes open and face level for inspection shots.
		var head := node.find_child("Head", true, false)
		if head is Node3D and angle_str == "face": head.rotation = Vector3.ZERO
		var eyes := node.find_child("Eyes", true, false)
		if eyes is Node3D: eyes.scale.y = 1.0


static func _room_cutaway(capture_stage, playable:Dictionary, shot:Dictionary, eye_dir:Vector3) -> Array:
	var hidden := []
	if shot.table != "props": return hidden
	var prop:Dictionary = playable.props.get(shot.id, {})
	var room_id := str(prop.get("room_id", shot.id if RoomGroup.is_room(prop) else ""))
	if not room_id: return hidden
	var entry = capture_stage.handles.get("props." + room_id)
	if not entry or not entry.get("shell", false): return hidden
	var flat_eye := Vector3(eye_dir.x, 0.0, eye_dir.z)
	if flat_eye.length_squared() < 0.0001: return hidden
	flat_eye = flat_eye.normalized()
	for child in entry.node.find_children("*", "MeshInstance3D", true, false):
		var side = ROOM_NORMALS.get(child.get_meta("face", ""))
		if side != null and flat_eye.dot(entry.node.basis * side) > 0.05:
			if child.visible:
				child.visible = false
				hidden.append(child)
	return hidden


static func _arrival_point(playable:Dictionary, zone_id:String, extent:float) -> Vector3:
	var zdata:Dictionary = playable.zones.get(zone_id, {})
	var xz := Vector2(0.0, 7.0)
	var has_elev := false
	var elev := 0.0
	if playable.get("start") == zone_id:
		var sp = playable.get("spawn", [0.0, 7.0])
		if sp is Array and sp.size() >= 2:
			xz = Vector2(float(sp[0]), float(sp[1]))
		if playable.has("spawn_elevation"):
			has_elev = true
			elev = float(playable.spawn_elevation)
	else:
		for id in playable.get("props", {}):
			var p:Dictionary = playable.props[id]
			if p.get("kind") == "portal" and p.get("to") == zone_id:
				var arr = p.get("arrival", [0.0, 7.0])
				if arr is Array and arr.size() >= 2:
					xz = Vector2(float(arr[0]), float(arr[1]))
				if p.has("arrival_elevation"):
					has_elev = true
					elev = float(p.arrival_elevation)
				break
	var ground_y := elev if has_elev else Terrain.height(zdata, xz, extent)
	return Vector3(xz.x, ground_y + EYE_HEIGHT, xz.y)


static func _capture_one(host:Node, capture_stage, vp:SubViewport, studio_rig:Dictionary, playable:Dictionary, shot:Dictionary, warmup:bool) -> Dictionary:
	var cam:Camera3D = capture_stage.camera
	var land:Node3D = capture_stage.land
	if not is_instance_valid(land):
		return {"error": "Preview scene did not build for %s." % shot.target}

	var neutral:bool = str(shot.lighting) == "neutral"
	var aspect := float(shot.width) / maxf(float(shot.height), 1.0)
	var extent := Settings.extent(playable)
	vp.size = Vector2i(shot.width, shot.height)
	vp.scaling_3d_scale = 1.0 if neutral else {"ps2": 0.72, "pixel": 0.32}.get(playable.theme.get("graphics"), 1.0)

	var hidden_nodes := []
	var hidden_walls := []
	var posed_entry := {}

	if shot.table == "zones":
		cam.projection = Camera3D.PROJECTION_PERSPECTIVE
		cam.fov = 57.0
		cam.near = 0.035
		cam.far = maxf(400.0, extent * 3.0 + 200.0)
		cam.environment = null
		studio_rig.root.visible = false
		var angle = shot.angle
		if str(angle) == "arrival":
			var eye := _arrival_point(playable, shot.id, extent)
			cam.position = eye
			cam.look_at(eye + Vector3(0.0, 0.0, -10.0), Vector3.UP)
		else:
			var bounds := AABB()
			var first := true
			# Prefer focal scene objects over giant flat ocean/backdrop slabs so
			# overviews frame the playable area cleanly inside fog visibility.
			for pass_all in [false, true]:
				if not first: break
				for k in capture_stage.handles:
					var b:AABB = capture_stage.handles[k].box
					if not pass_all and maxf(b.size.x, b.size.z) > 25.0 and b.size.y < 1.5:
						continue
					bounds = b if first else bounds.merge(b)
					first = false
			if first:
				var arr := _arrival_point(playable, shot.id, extent)
				bounds = AABB(Vector3(arr.x - 10.0, arr.y - EYE_HEIGHT, arr.z - 16.0), Vector3(20.0, 4.0, 20.0))
			var az_deg := 28.0
			var el_deg := 42.0
			if str(angle) == "top":
				az_deg = 0.0
				el_deg = 82.0
			elif angle is Array and angle.size() >= 2:
				az_deg = float(angle[0])
				el_deg = clampf(float(angle[1]), 12.0, 84.0)
			var az := deg_to_rad(az_deg)
			var el := deg_to_rad(el_deg)
			var dir := Vector3(sin(az) * cos(el), sin(el), cos(az) * cos(el)).normalized()
			var center := bounds.get_center()
			var up := Vector3.FORWARD if absf(dir.dot(Vector3.UP)) > 0.98 else Vector3.UP
			var look_basis := Basis.looking_at(-dir, up)
			var max_dist := maxf(140.0, extent * 2.2)
			var air := land.get_node_or_null("Landscape/Atmosphere")
			if air is WorldEnvironment and air.environment and air.environment.fog_enabled and air.environment.fog_depth_end > 0.0:
				max_dist = minf(max_dist, maxf(18.0, air.environment.fog_depth_end * 0.58))
			var dist := clampf(_fit_distance(_box_corners(bounds), center, look_basis, cam.fov, aspect, 0.84), 6.0, max_dist)
			cam.position = center + dir * dist
			var min_y := Terrain.height(playable.zones.get(shot.id, {}), Vector2(cam.position.x, cam.position.z), extent) + 0.5
			cam.position.y = maxf(cam.position.y, min_y)
			cam.look_at(center, up)
	else:
		var entry = capture_stage.handles.get(shot.target)
		if not entry or not is_instance_valid(entry.node):
			return {"error": "Target %s is not visible in zone %s." % [shot.target, shot.zone]}
		var node:Node3D = entry.node
		_apply_pose(capture_stage, playable, entry, shot)
		posed_entry = entry
		var local_box:AABB = Stage.Art.local_box(node)
		var world_box:AABB = node.transform * local_box
		var center := world_box.get_center()
		var facing := Basis(Vector3.UP, node.rotation.y)

		if neutral:
			for child in land.get_children():
				if child != node and child is Node3D and child.visible:
					child.visible = false
					hidden_nodes.append(child)
			cam.environment = studio_rig.env
			studio_rig.root.visible = true
		else:
			cam.environment = null
			studio_rig.root.visible = false

		cam.projection = Camera3D.PROJECTION_PERSPECTIVE
		if str(shot.angle) == "face":
			var head := _find_head_frame(node, world_box)
			cam.fov = 33.0
			var local_dir := Vector3(sin(0.14), 0.03, cos(0.14)).normalized()
			var dir := (facing * local_dir).normalized()
			var dist := maxf(head.radius / (tan(deg_to_rad(cam.fov * 0.5)) * 0.68), 0.28)
			cam.near = clampf(dist * 0.05, 0.015, 0.08)
			cam.far = maxf(120.0, dist * 20.0)
			cam.position = head.center + dir * dist
			cam.look_at(head.center, Vector3.UP)
		else:
			var az_deg := 32.0
			var el_deg := 16.0
			var fill_ratio := 0.84 if neutral else 0.76
			cam.fov = 57.0 if not neutral else 40.0
			if shot.angle is Array and shot.angle.size() >= 2:
				az_deg = float(shot.angle[0])
				el_deg = float(shot.angle[1])
			elif str(shot.angle) == "pose":
				az_deg = 38.0
				el_deg = 12.0
			elif str(shot.angle) == "surroundings":
				az_deg = 32.0
				el_deg = 22.0
				fill_ratio = 0.36
			elif NAMED_ANGLES.has(str(shot.angle)):
				var pair:Array = NAMED_ANGLES[str(shot.angle)]
				az_deg = float(pair[0])
				el_deg = float(pair[1])
			var az := deg_to_rad(az_deg)
			var el := deg_to_rad(clampf(el_deg, -60.0, 85.0))
			var local_dir := Vector3(sin(az) * cos(el), sin(el), cos(az) * cos(el)).normalized()
			var dir := (facing * local_dir).normalized()
			var up := Vector3.FORWARD if absf(dir.dot(Vector3.UP)) > 0.98 else Vector3.UP
			var look_basis := Basis.looking_at(-dir, up)
			var dist := _fit_distance(_box_corners(world_box), center, look_basis, cam.fov, aspect, fill_ratio)
			if str(shot.angle) == "surroundings":
				dist = maxf(dist, 4.5)
			cam.near = clampf(dist * 0.03, 0.02, 0.15)
			cam.far = maxf(400.0, dist * 12.0 + extent * 3.0)
			cam.position = center + dir * dist
			if not neutral:
				var min_y := Terrain.height(playable.zones.get(shot.zone, {}), Vector2(cam.position.x, cam.position.z), extent) + 0.35
				cam.position.y = maxf(cam.position.y, min_y)
				hidden_walls = _room_cutaway(capture_stage, playable, shot, dir)
			cam.look_at(center, up)
		if neutral:
			_orient_studio_lights(studio_rig, cam.global_basis)

	if capture_stage.textures:
		capture_stage.textures.tick(cam.position, {})
	if warmup:
		vp.render_target_update_mode = SubViewport.UPDATE_ONCE
		await host.get_tree().process_frame
		await RenderingServer.frame_post_draw
		if capture_stage.textures:
			capture_stage.textures.tick(cam.position, {})
	vp.render_target_update_mode = SubViewport.UPDATE_ONCE
	await host.get_tree().process_frame
	await RenderingServer.frame_post_draw

	var tex := vp.get_texture()
	var img:Image = tex.get_image() if tex else null

	# Restore visibility and pose before moving to the next shot.
	for child in hidden_nodes:
		if is_instance_valid(child): child.visible = true
	for wall in hidden_walls:
		if is_instance_valid(wall): wall.visible = true
	if posed_entry and is_instance_valid(posed_entry.get("node")):
		if posed_entry.node.has_meta("grove_rig"):
			var rig = posed_entry.node.get_meta("grove_rig")
			rig.last_time = -1
			rig.move_weight = 0.0
			rig.speech_weight = 0.0
			rig.guard_weight = 0.0
			rig.cycle = 0.0
			posed_entry.node.set_meta("grove_guard", false)
		capture_stage.art.animate(posed_entry.node, 0.0, false, false)

	if img == null or img.is_empty():
		return {"error": "Viewport produced an empty image for %s." % shot.target}
	var jpg := img.save_jpg_to_buffer(JPEG_QUALITY)
	if jpg.is_empty():
		return {"error": "Failed to encode JPEG for %s." % shot.target}
	return {
		"mime_type": "image/jpeg",
		"data": Marshalls.raw_to_base64(jpg),
		"width": img.get_width(),
		"height": img.get_height()
	}


# Tracks one editing or whole-game build run across visual checkpoints,
# model-requested look angles, repeat-state guards, and side-pane summaries.
var model
var model_id:String
var role:String
var fresh:bool
var revision_note:String = ""
var live_preview:Callable
var notify:Callable
var cancelled:Callable

var unreviewed_before:Dictionary
var unreviewed_ops := []
var unreviewed_zones := {}
var last_reply_zones := []
var seen_states := {}
var seen_looks := {}
var pending_images := []
var pending_prompt := ""
var pending_checkpoint := false
var pending_pictured_zones := {}
var awaiting_visual_reply := false
var awaiting_checkpoint := false
var last_pictured_zones := {}
var last_reply_had_visual := false
var vision_checked := false
var vision_ok := true
var vision_disabled_note := ""
var noted_unavailable := false

var total_pictures := 0
var passes := 0
var changes_after_pictures := PackedStringArray()
var notes := []
var requested_views := []


func _init(p_model=null, initial_world:Dictionary={}, p_model_id:String="", p_role:String="general", p_fresh:bool=false, p_live_preview:=Callable(), p_notify:=Callable(), p_cancelled:=Callable()):
	model = p_model
	unreviewed_before = initial_world.duplicate(true)
	model_id = p_model_id
	role = p_role
	fresh = p_fresh
	live_preview = p_live_preview
	notify = p_notify
	cancelled = p_cancelled


func _emit(event:Dictionary) -> void:
	if model and model.has_signal("visual_review_event"):
		model.visual_review_event.emit(event)


func attach_to_review(review:Dictionary) -> void:
	if not pending_images.is_empty():
		review.images = pending_images
		review.visual_prompt = pending_prompt
		awaiting_visual_reply = true
		awaiting_checkpoint = pending_checkpoint
		last_pictured_zones = pending_pictured_zones.duplicate()
	else:
		review.erase("images")
		review.erase("visual_prompt")
		awaiting_visual_reply = false
		awaiting_checkpoint = false
		last_pictured_zones = {}
	pending_images = []
	pending_prompt = ""
	pending_checkpoint = false
	pending_pictured_zones = {}


func record_ops(before_reply:Dictionary, after_reply:Dictionary, ops:Array) -> void:
	var reply_changes := analyze_changes(before_reply, after_reply, ops)
	last_reply_had_visual = reply_changes.has_visual
	last_reply_zones = reply_changes.touched_zones.duplicate()
	unreviewed_ops.append_array(ops)
	for z in reply_changes.touched_zones:
		unreviewed_zones[z] = true
	if awaiting_visual_reply and not ops.is_empty():
		var attributed := ops
		if awaiting_checkpoint:
			attributed = []
			for op in ops:
				if not op is Dictionary: continue
				var t := str(op.get("table", ""))
				var id := str(op.get("id", ""))
				if t == "zones" and last_pictured_zones.has(id):
					attributed.append(op)
				elif t in ["props", "actors", "enemies"]:
					var z := str(after_reply.get(t, {}).get(id, before_reply.get(t, {}).get(id, {})).get("zone", ""))
					if last_pictured_zones.has(z):
						attributed.append(op)
		if not attributed.is_empty():
			var summary_lines := Review.lines(attributed, before_reply)
			if not summary_lines.is_empty():
				changes_after_pictures.append_array(summary_lines)
				_emit({"kind": "changed", "lines": Array(summary_lines), "total": total_pictures, "passes": passes})


func handle_visual_error(err:String) -> void:
	vision_ok = false
	vision_checked = true
	awaiting_visual_reply = false
	var msg := "Visual review skipped: %s Kept the built preview." % err
	if not noted_unavailable:
		noted_unavailable = true
		vision_disabled_note = msg
		notes.append(msg)
		_emit({"kind": "note", "message": msg})


func _check_ready(cfg:Dictionary) -> bool:
	if not model or not model.get("visual_review"):
		return false
	if not can_capture(model):
		return false
	if not vision_ok:
		return false
	if not vision_checked:
		vision_checked = true
		var cap:Dictionary = await model.vision_capability(cfg, model_id)
		if not cap.get("supported", false):
			vision_ok = false
			var why := str(cap.get("reason", "The selected model does not accept pictures."))
			var msg := "%s Continuing without preview pictures." % why
			if not noted_unavailable:
				noted_unavailable = true
				vision_disabled_note = msg
				notes.append(msg)
				_emit({"kind": "note", "message": msg})
			return false
	return true


func _update_live_stage(draft:Dictionary, shots:Array) -> void:
	if not live_preview.is_valid() or shots.is_empty(): return
	var first:Dictionary = shots[0]
	var f := {"table": first.table, "id": first.id} if first.table != "zones" else {}
	live_preview.call(draft, first.zone, f)


func _capture_and_queue(cfg:Dictionary, draft:Dictionary, shots:Array, omitted:Array, look_errors:Array, is_checkpoint:bool, requested_desc:String="") -> bool:
	if not await _check_ready(cfg):
		return false
	if shots.is_empty():
		return false
	_update_live_stage(draft, shots)
	if notify.is_valid():
		notify.call("Taking %d preview %s..." % [shots.size(), "picture" if shots.size() == 1 else "pictures"])
	var captured := await capture_shots(model, draft, shots, cancelled)
	if cancelled.is_valid() and cancelled.call():
		return false
	var imgs:Array = captured.images
	if imgs.is_empty():
		if not captured.errors.is_empty():
			handle_visual_error(str(captured.errors[0]))
		return false
	var active_shots := []
	for img in imgs:
		for s in shots:
			if s.target == img.target and str(s.angle) == str(img.angle) and s.lighting == img.lighting:
				active_shots.append(s)
				break
	if active_shots.size() != imgs.size():
		active_shots = shots.slice(0, imgs.size())
	passes += 1
	total_pictures += imgs.size()
	pending_images = imgs
	pending_prompt = format_visual_prompt(active_shots, role, omitted, look_errors, is_checkpoint, revision_note)
	pending_checkpoint = is_checkpoint
	pending_pictured_zones = {}
	for s in active_shots:
		pending_pictured_zones[str(s.zone)] = true
	var labels := []
	for s in active_shots:
		labels.append("%s (%s)" % [s.target, s.angle_desc])
	_emit({
		"kind": "sent",
		"count": imgs.size(),
		"total": total_pictures,
		"passes": passes,
		"views": labels,
		"requested": requested_desc
	})
	return true


# Decide what happens after a validated reply. Returns {"action":"continue"|"done"}
# with optional queued images/prompt for the next turn.
func after_reply(cfg:Dictionary, draft:Dictionary, had_ops:bool, next_note:String, feedback:String, raw_look) -> Dictionary:
	if cancelled.is_valid() and cancelled.call():
		return {"action": "done"}
	if not feedback.is_empty():
		return {"action": "continue"}

	var had_visual_this_reply:bool = had_ops and last_reply_had_visual
	last_reply_had_visual = false
	var was_visual_reply:bool = awaiting_visual_reply
	var was_checkpoint:bool = awaiting_checkpoint
	awaiting_visual_reply = false
	awaiting_checkpoint = false

	# 1. Explicit model "look" request (allowed during edits or long builds).
	if raw_look != null:
		var parsed := parse_look_request(raw_look, draft)
		var look_shots:Array = parsed.shots
		var state_hash := visual_fingerprint(draft)
		if not look_shots.is_empty():
			var sig := state_hash + "|" + _look_signature(look_shots)
			if not had_visual_this_reply and seen_looks.has(sig):
				notes.append("Visual review stopped: the model asked for the same view again without changes.")
				return {"action": "done" if next_note.is_empty() else "continue"}
			seen_looks[sig] = true
			var desc_parts := []
			for s in look_shots: desc_parts.append("%s (%s)" % [s.target, s.angle_desc])
			var desc := ", ".join(desc_parts)
			requested_views.append(desc)
			var queued := await _capture_and_queue(cfg, draft, look_shots, [], parsed.errors, not next_note.is_empty(), desc)
			if queued:
				if had_visual_this_reply:
					unreviewed_before = draft.duplicate(true)
					unreviewed_ops.clear()
					unreviewed_zones.clear()
				return {"action": "continue"}
			return {"action": "done" if next_note.is_empty() else "continue"}
		elif not parsed.errors.is_empty():
			notes.append(" ".join(parsed.errors))
			return {"action": "done" if next_note.is_empty() else "continue"}

	# 2. Mid-build checkpoint when continuing with "next": send pictures only
	# when the model shifts work to a new zone, finishing an earlier one.
	if not next_note.is_empty():
		if unreviewed_zones.size() >= 2 and not last_reply_zones.is_empty():
			var finished_zones := []
			for z in unreviewed_zones:
				if z not in last_reply_zones and draft.get("zones", {}).has(z):
					finished_zones.append(z)
			finished_zones.sort()
			if not finished_zones.is_empty():
				var current_changes := analyze_changes(unreviewed_before, draft, unreviewed_ops)
				var planned := plan_shots(draft, current_changes, finished_zones)
				var queued := await _capture_and_queue(cfg, draft, planned.shots, planned.omitted, [], true)
				if queued:
					for z in finished_zones: unreviewed_zones.erase(z)
					unreviewed_before = draft.duplicate(true)
					unreviewed_ops.clear()
		return {"action": "continue"}

	# 3. Reply ended without "next". Check end conditions (Firstmate point 1):
	# done if the model returned no edits, changed nothing visible, or repeated
	# a visual state already photographed (unless unreviewed zones from an
	# earlier mid-build step still need their final pictures).
	var extra_zones := []
	for z in unreviewed_zones:
		if draft.get("zones", {}).has(z):
			extra_zones.append(z)
	extra_zones.sort()
	if was_visual_reply and not was_checkpoint and (not had_ops or not had_visual_this_reply) and extra_zones.is_empty():
		if total_pictures > 0 and changes_after_pictures.is_empty():
			_emit({"kind": "done", "total": total_pictures, "passes": passes, "changed": false})
		return {"action": "done"}

	var pending_changes := analyze_changes(unreviewed_before, draft, unreviewed_ops)
	var unpictured_extra := []
	for z in extra_zones:
		if z not in pending_changes.zones and z not in pending_changes.touched_zones:
			unpictured_extra.append(z)
	if not pending_changes.has_visual and unpictured_extra.is_empty():
		if was_visual_reply and total_pictures > 0 and changes_after_pictures.is_empty():
			_emit({"kind": "done", "total": total_pictures, "passes": passes, "changed": false})
		return {"action": "done"}

	var state_hash := visual_fingerprint(draft)
	if seen_states.has(state_hash):
		var repeat_msg := "Visual review stopped: the preview returned to an earlier state."
		notes.append(repeat_msg)
		_emit({"kind": "note", "message": repeat_msg})
		return {"action": "done"}
	seen_states[state_hash] = true

	var planned:Dictionary
	if not pending_changes.has_visual and not unpictured_extra.is_empty():
		planned = plan_shots(draft, pending_changes, unpictured_extra)
	else:
		if not unpictured_extra.is_empty():
			for z in unpictured_extra: pending_changes.zones.append(z)
		planned = plan_shots(draft, pending_changes)
	var queued := await _capture_and_queue(cfg, draft, planned.shots, planned.omitted, [], false)
	if queued:
		unreviewed_before = draft.duplicate(true)
		unreviewed_ops.clear()
		unreviewed_zones.clear()
		return {"action": "continue"}
	return {"action": "done"}


func summary() -> Dictionary:
	return {
		"pictures": total_pictures,
		"passes": passes,
		"changes": Array(changes_after_pictures),
		"requested_views": requested_views.duplicate(),
		"note": vision_disabled_note,
		"notes": notes.duplicate()
	}


# Visual look-and-fix wrapper for non-general specialist roles (@sculpting,
# @rigging, @acting, @surfaces, @modeling, @textures, @structures, @level, etc.).
static func run_specialist(model, request:Dictionary, base:Dictionary, target:Dictionary, role:String, model_id:String, live_preview:=Callable(), notify:=Callable(), cancelled:=Callable()) -> Dictionary:
	var cfg = model._config(role)
	if cfg.has("error"): return {"plan": cfg, "world": {}, "notes": [], "visual_review": {}}
	var review := request.duplicate()
	request.erase("notes")
	var plan:Dictionary = await model.request(request.text, base, target, "auto", model_id, review)
	if review.has("proposal"): request.proposal = review.proposal
	var all_notes:Array = Array(review.get("notes", []))
	if plan.has("error") or plan.get("ops", []).is_empty():
		return {"plan": plan, "world": {}, "notes": all_notes, "visual_review": {}}
	var applied = Store.apply(base, plan)
	if applied.has("error"):
		return {"plan": applied, "world": {}, "notes": all_notes, "visual_review": {}}

	var all_ops:Array = plan.ops.duplicate()
	var room_warnings:Array = Array(plan.get("room_warnings", []))
	var draft:Dictionary = applied.world
	var eyes = new(model, base, model_id, role, false, live_preview, notify, cancelled)
	eyes.revision_note = str(request.get("note", ""))
	eyes.record_ops(base, draft, plan.ops)
	var step:Dictionary = await eyes.after_reply(cfg, draft, true, "", "", review.get("look"))
	while step.action == "continue":
		await model.get_tree().process_frame
		if cancelled.is_valid() and cancelled.call():
			all_notes.append("Cancelled during visual review. Grove kept the last good preview.")
			break
		var next_review := {}
		eyes.attach_to_review(next_review)
		var before_reply := draft
		var follow:Dictionary = await model.request(request.text, draft, target, "auto", model_id, next_review)
		if cancelled.is_valid() and cancelled.call():
			if follow.get("ops"):
				var kept_apply = Store.apply(draft, follow)
				if not kept_apply.has("error"):
					all_ops.append_array(follow.ops)
					draft = kept_apply.world
					eyes.record_ops(before_reply, draft, follow.ops)
					if next_review.has("proposal"): request.proposal = next_review.proposal
			all_notes.append("Cancelled during visual review. Grove kept the last good preview.")
			break
		if next_review.has("visual_error"):
			eyes.handle_visual_error(str(next_review.visual_error))
			break
		all_notes.append_array(next_review.get("notes", []))
		if follow.has("error"):
			# Never discard the already-good preview if a visual-check follow-up fails.
			eyes.handle_visual_error(str(follow.error))
			break
		var had_ops:bool = not follow.get("ops", []).is_empty()
		if had_ops:
			var next_applied = Store.apply(draft, follow)
			if next_applied.has("error"):
				eyes.handle_visual_error(str(next_applied.error))
				break
			all_ops.append_array(follow.ops)
			room_warnings.append_array(follow.get("room_warnings", []))
			draft = next_applied.world
			eyes.record_ops(before_reply, draft, follow.ops)
			if next_review.has("proposal"): request.proposal = next_review.proposal
		if next_review.get("stopped"):
			break
		step = await eyes.after_reply(cfg, draft, had_ops, "", "", next_review.get("look"))

	var out_plan := {"ops": all_ops}
	if not room_warnings.is_empty(): out_plan.room_warnings = room_warnings
	var visual_summary:Dictionary = eyes.summary()
	return {"plan": out_plan, "world": draft, "notes": all_notes, "visual_review": visual_summary}
