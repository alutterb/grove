@tool
extends RefCounted
## Visual self-check for connected models (Stage 3: Eyes).
## Renders changed objects, characters and places in a private, on-demand
## Grove SubViewport and lets the model inspect, request another view, fix
## mistakes related to the user's request, or finish.
const Store = preload("res://addons/grove/workspace.gd")
const Review = preload("res://addons/grove/change_review.gd")
const Stage = preload("res://addons/grove/stage.gd")
const RoomGroup = preload("res://addons/grove/room_group.gd")
const Playable = preload("res://runtime/playable.gd")
const State = preload("res://runtime/state.gd")
const Terrain = preload("res://runtime/terrain.gd")
const Settings = preload("res://runtime/settings.gd")
const Expressions = preload("res://runtime/expressions.gd")

const PREFS := "user://grove_eyes.cfg"
const CLOSEUP_SIZE := Vector2i(512, 512)
const SCENE_SIZE := Vector2i(512, 384)
const JPEG_QUALITY := 0.85
const MAX_AUTO_SHOTS := 6
const MAX_LOOK_SHOTS := 4
const EYE_HEIGHT := 1.64
const POSE_TIME := 0.22
const FINISH_WAIT_MS := 10000
const VISUAL_TABLES := ["props", "actors", "enemies", "zones"]
const VISUAL_WORLD_KEYS := ["theme", "spawn", "spawn_elevation", "textures", "simulation"]
const ROOM_NORMALS := {"front": Vector3.BACK, "back": Vector3.FORWARD, "left": Vector3.LEFT, "right": Vector3.RIGHT}
const ANGLES := {
	"front": [0.0, 8.0, "front"], "back": [180.0, 10.0, "back"],
	"left": [-90.0, 8.0, "left side"], "right": [90.0, 8.0, "right side"], "side": [90.0, 10.0, "side"],
	"three_quarter": [32.0, 16.0, "front three-quarter"], "front_three_quarter": [32.0, 16.0, "front three-quarter"],
	"back_three_quarter": [-140.0, 18.0, "back three-quarter"], "top": [0.0, 78.0, "top-down"]
}
const SPECIAL_TITLES := {
	"face": "face close-up", "pose": "mid-motion pose", "surroundings": "surroundings",
	"arrival": "player arrival view", "overview": "elevated overview"
}
const LOOK_GUIDE := 'You can ask for another view by returning {"look":{"target":"props.id|actors.id|enemies.id|zones.id","angle":"front|back|left|right|three_quarter|top|face|pose|surroundings|arrival|overview" or [yaw_deg,pitch_deg]}} (or an array of up to 4 views), with or without edits.'

static func load_enabled(path:String=PREFS) -> bool:
	var cfg := ConfigFile.new()
	return bool(cfg.get_value("eyes", "enabled", true)) if cfg.load(path) == OK else true

static func save_enabled(on:bool, path:String=PREFS) -> String:
	var cfg := ConfigFile.new()
	if FileAccess.file_exists(path): cfg.load(path)
	cfg.set_value("eyes", "enabled", on)
	return "" if cfg.save(path) == OK else "Could not save preview picture preference."

# Whole-record diff on visual tables (props, actors, enemies, zones) so any
# new Stage 1 fields trigger pictures automatically without a field allowlist.
static func analyze_changes(before:Dictionary, after:Dictionary, _ops:Array=[]) -> Dictionary:
	var found := {"props": {}, "actors": {}, "enemies": {}, "zones": {}}
	var touched_zones := {}
	var expression_lines := {}
	var expr_only := {}
	var start_zone := str(after.get("start", "main"))
	var after_zones:Dictionary = after.get("zones", {})
	for k in VISUAL_WORLD_KEYS:
		if before.get(k) != after.get(k) and after_zones.has(start_zone):
			found.zones[start_zone] = true
			touched_zones[start_zone] = true
	for t in VISUAL_TABLES:
		var b_tbl:Dictionary = before.get(t, {})
		var a_tbl:Dictionary = after.get(t, {})
		for id in b_tbl.merged(a_tbl):
			if b_tbl.get(id) == a_tbl.get(id): continue
			var sid := str(id)
			var rec:Dictionary = a_tbl[id] if a_tbl.has(id) else b_tbl[id]
			var z:String = sid if t == "zones" else str(rec.get("zone", start_zone))
			if after_zones.has(z): touched_zones[z] = true
			if t == "zones" or not a_tbl.has(id):
				if after_zones.has(z): found.zones[z] = true
			else:
				found[t][sid] = true
	var b_dlg:Dictionary = before.get("dialogue", {})
	var a_dlg:Dictionary = after.get("dialogue", {})
	for id in a_dlg:
		if a_dlg[id].get("expression") == b_dlg.get(id, {}).get("expression"): continue
		var sp := str(a_dlg[id].get("speaker", ""))
		if sp and after.get("actors", {}).has(sp):
			if not found.actors.has(sp): expr_only[sp] = true
			found.actors[sp] = true
			expression_lines[sp] = str(id)
			var z := str(after.actors[sp].get("zone", start_zone))
			if after_zones.has(z): touched_zones[z] = true
	var out := {"expression_lines": expression_lines, "expr_only": expr_only}
	for t in VISUAL_TABLES:
		var keys:Array = found[t].keys()
		keys.sort()
		out[t] = keys
	var tz:Array = touched_zones.keys()
	tz.sort()
	out.touched_zones = tz
	out.has_visual = not (out.props.is_empty() and out.actors.is_empty() and out.enemies.is_empty() and out.zones.is_empty())
	return out

static func visual_fingerprint(world:Dictionary) -> String:
	var snap := {"start": world.get("start", "main"), "dialogue_expr": {}}
	for t in VISUAL_TABLES: snap[t] = world.get(t, {})
	for k in VISUAL_WORLD_KEYS:
		if world.has(k): snap[k] = world[k]
	for id in world.get("dialogue", {}):
		if world.dialogue[id] is Dictionary and world.dialogue[id].has("expression"):
			snap.dialogue_expr[id] = [world.dialogue[id].get("speaker", ""), world.dialogue[id].expression]
	return JSON.stringify(snap, "", true, true).sha256_text()

static func _shot(target:String, angle:Variant, lighting:String, world:Dictionary, expression_line:String="") -> Dictionary:
	var sz := CLOSEUP_SIZE if lighting == "neutral" else SCENE_SIZE
	var table := target.get_slice(".", 0)
	var id := target.get_slice(".", 1)
	var rec:Dictionary = world.get(table, {}).get(id, {})
	var name := str(rec.get("name", id))
	var zone_id := id if table == "zones" else str(rec.get("zone", world.get("start", "main")))
	var key := str(angle)
	var angle_desc := "yaw %d°, pitch %d°" % [roundi(float(angle[0])), roundi(float(angle[1]))] if (angle is Array and angle.size() >= 2) \
		else (str(ANGLES[key][2]) if ANGLES.has(key) else SPECIAL_TITLES.get(key, key))
	var title := "%s (%s)" % [target, name] if name and name.to_lower() != id.to_lower() else target
	var caption := "(%s, %s): %s%s" % ["neutrally lit close-up" if lighting == "neutral" else "in-scene lighting and fog", angle_desc, title, (" in zones." + zone_id) if table != "zones" and lighting == "scene" else ""]
	return {"target": target, "table": table, "id": id, "zone": zone_id, "angle": angle, "angle_desc": angle_desc, "lighting": lighting, "width": sz.x, "height": sz.y, "expression_line": expression_line, "caption": caption}

static func _entity_shots(world:Dictionary, table:String, id:String, compact:bool, changes:Dictionary) -> Array:
	var tag := table + "." + id
	var rec:Dictionary = world.get(table, {}).get(id, {})
	var mesh:Dictionary = rec.get("mesh") if rec.get("mesh") is Dictionary else {}
	var expr_line := str(changes.get("expression_lines", {}).get(id, ""))
	if table == "props" and (rec.get("kind") in ["building", "level"] or RoomGroup.is_room(rec)):
		var s := [_shot(tag, "front_three_quarter", "scene", world), _shot(tag, "back_three_quarter", "scene", world)]
		if not compact: s.append(_shot(tag, "surroundings", "scene", world))
		return s
	if table == "actors" and changes.get("expr_only", {}).has(id):
		var s := [_shot(tag, "face", "neutral", world, expr_line)]
		if not compact: s.append(_shot(tag, "front_three_quarter", "neutral", world, expr_line))
		s.append(_shot(tag, "surroundings", "scene", world, expr_line))
		return s
	var talks:bool = table == "actors" or rec.has("expression") or rec.has("voice") or str(rec.get("dialogue", "")) != "" \
		or rec.has("rig") or (table == "enemies" and Playable.enemy_body(rec) == "actors") or not not mesh.get("shapes") or not not mesh.get("faces")
	var moves:bool = table == "enemies" or rec.has("rig") or rec.has("reaction") \
		or not not rec.get("patrol") or not not rec.get("schedule") or not not mesh.get("clips") or not not mesh.get("bones")
	var out := [_shot(tag, "front_three_quarter", "neutral", world, expr_line)]
	if talks or moves:
		if not compact: out.append(_shot(tag, "back_three_quarter", "neutral", world, expr_line))
		if talks: out.append(_shot(tag, "face", "neutral", world, expr_line))
		if moves and (not compact or not talks): out.append(_shot(tag, "pose", "neutral", world, expr_line))
	else:
		if not compact: out.append(_shot(tag, "side", "neutral", world))
		out.append(_shot(tag, "back_three_quarter", "neutral", world))
	out.append(_shot(tag, "surroundings", "scene", world, expr_line))
	return out

static func _plan_zones(world:Dictionary, zone_ids:Array) -> Dictionary:
	var shots := []
	var omitted := []
	for z in zone_ids:
		if not world.get("zones", {}).has(z): continue
		if shots.size() + 2 <= MAX_AUTO_SHOTS:
			shots.append(_shot("zones." + z, "arrival", "scene", world))
			shots.append(_shot("zones." + z, "overview", "scene", world))
		else:
			omitted.append("zones." + z)
	return {"shots": shots, "omitted": omitted}

static func plan_shots(world:Dictionary, changes:Dictionary, zones_only:Array=[]) -> Dictionary:
	if not zones_only.is_empty(): return _plan_zones(world, zones_only)
	var entities := []
	for t in ["actors", "enemies", "props"]:
		for id in changes.get(t, []): entities.append([t, id])
	if not changes.get("zones", []).is_empty() or entities.size() >= 3:
		var target_zones := []
		for z in changes.get("zones", []) + changes.get("touched_zones", []):
			if z not in target_zones: target_zones.append(z)
		return _plan_zones(world, target_zones)
	var shots := []
	for ent in entities:
		shots.append_array(_entity_shots(world, ent[0], ent[1], entities.size() > 1, changes))
	return {"shots": shots.slice(0, MAX_AUTO_SHOTS), "omitted": []}

static func _resolve_target(raw:String, world:Dictionary) -> String:
	var target := raw.strip_edges()
	if "." in target:
		var t := target.get_slice(".", 0)
		var id := target.get_slice(".", 1)
		return (t + "." + id) if t in VISUAL_TABLES and world.get(t, {}).has(id) else ""
	var hits := VISUAL_TABLES.filter(func(t): return world.get(t, {}).has(target))
	return (hits[0] + "." + target) if hits.size() == 1 else ""

static func parse_look_request(raw_look, world:Dictionary) -> Dictionary:
	if not (raw_look is Dictionary or raw_look is Array):
		return {"shots": [], "errors": ["look must be an object or array of {target, angle} views."]}
	var items:Array = [raw_look] if raw_look is Dictionary else raw_look
	var shots := []
	var errors := []
	for entry in items.slice(0, MAX_LOOK_SHOTS):
		if not entry is Dictionary:
			errors.append("Each look entry must be a JSON object with target and angle.")
			continue
		var target := _resolve_target(str(entry.get("target", "")), world)
		if target.is_empty():
			errors.append("Unknown look target %s. Name an existing props.id, actors.id, enemies.id, or zones.id." % JSON.stringify(str(entry.get("target", ""))))
			continue
		var is_zone := target.begins_with("zones.")
		var angle = entry.get("angle", "arrival" if is_zone else "three_quarter")
		var lighting := "scene" if is_zone else "neutral"
		var valid := false
		if angle is Array and angle.size() == 2 and (angle[0] is int or angle[0] is float) and (angle[1] is int or angle[1] is float):
			angle = [float(angle[0]), clampf(float(angle[1]), -60.0, 85.0)]
			valid = true
		elif angle is String:
			var key := str(angle).strip_edges().to_lower().replace("-", "_").replace(" ", "_")
			var allowed := ["arrival", "overview", "top"] if is_zone else ["surroundings", "face", "pose"]
			if key in allowed or ANGLES.has(key):
				angle = [ANGLES[key][0], ANGLES[key][1]] if (is_zone and key not in allowed) else key
				if key == "surroundings": lighting = "scene"
				valid = true
		if valid: shots.append(_shot(target, angle, lighting, world))
		else: errors.append("Unsupported look angle %s for %s." % [JSON.stringify(angle), target])
	if items.size() > MAX_LOOK_SHOTS: errors.append("Grove took the first %d requested views." % MAX_LOOK_SHOTS)
	return {"shots": shots, "errors": errors}

static func format_visual_prompt(shots:Array, omitted:Array=[], look_errors:Array=[], is_checkpoint:bool=false, revision_note:String="") -> String:
	var lines := PackedStringArray([
		"Visual checkpoint: pictures of your completed area(s) are attached." if is_checkpoint else "Visual review: pictures of your current preview are attached."
	])
	if not revision_note.strip_edges().is_empty(): lines.append("Revision note: " + JSON.stringify(revision_note))
	lines.append("Fix ONLY mistakes related to the user's request—do not restyle or alter unrelated parts of the scene.")
	lines.append("Neutrally lit close-ups show shape, proportions, face, and materials clearly; in-scene views show the actual game lighting, fog, and surroundings.")
	for i in shots.size(): lines.append("Picture %d %s" % [i + 1, shots[i].caption])
	if not omitted.is_empty(): lines.append("Other changed areas not pictured yet: " + ", ".join(omitted) + ".")
	if not look_errors.is_empty(): lines.append("View request note: " + " ".join(look_errors))
	lines.append(LOOK_GUIDE)
	lines.append("Include any fixes for what you see alongside your next build edits, or leave out fixes if the pictured area looks right." if is_checkpoint \
		else "Return edits in the same JSON format if something related to the request needs fixing, request another view with look, or return {} if the preview looks right.")
	return "\n".join(lines)

static func _label_images(shots:Array, raw_images:Array) -> Array:
	var out := []
	for i in mini(shots.size(), raw_images.size()):
		var s:Dictionary = shots[i]
		out.append(raw_images[i].merged({"label": "Picture %d %s" % [i + 1, s.caption], "target": s.target, "angle": s.angle, "angle_desc": s.angle_desc, "lighting": s.lighting}, true))
	return out

static func _start_objects(playable:Dictionary) -> Dictionary:
	if playable.get("scripts", {}).is_empty(): return {}
	var st := State.new()
	st.reset(playable)
	return st.data.get("objects", {})

static var _capture_busy := false

# Render requested shots in a private on-demand Stage SubViewport and free it
# immediately afterwards so idle fans stay quiet.
static func capture_shots(host:Node, world:Dictionary, shots:Array, cancelled:=Callable()) -> Dictionary:
	if shots.is_empty(): return {"images": [], "shots": [], "errors": []}
	if host and host.get("eyes_capture") is Callable and host.eyes_capture.is_valid():
		var custom = await host.eyes_capture.call(world, shots)
		var imgs:Array = custom.get("images", []) if custom is Dictionary else []
		var matched := shots.slice(0, imgs.size())
		return {"images": _label_images(matched, imgs), "shots": matched, "errors": custom.get("errors", []) if custom is Dictionary else ["Capture stub returned invalid data."]}
	if DisplayServer.get_name() == "headless": return {"images": [], "shots": [], "errors": []}
	if not is_instance_valid(host) or not host.is_inside_tree():
		return {"images": [], "shots": [], "errors": ["Viewport host is not in the scene tree."]}
	while _capture_busy and is_instance_valid(host) and host.is_inside_tree():
		if cancelled.is_valid() and cancelled.call(): return {"images": [], "shots": [], "errors": []}
		await host.get_tree().process_frame
	if not is_instance_valid(host) or not host.is_inside_tree():
		return {"images": [], "shots": [], "errors": ["Viewport host is not in the scene tree."]}
	_capture_busy = true

	var playable := Playable.world(world)
	var start_objects := _start_objects(playable) if shots.any(func(s): return s.table == "zones" and str(s.angle) == "arrival") else {}
	var holder := Node.new()
	holder.name = "GroveModelEyesCapture"
	host.add_child(holder)
	var capture_stage := Stage.new()
	capture_stage.hide()
	capture_stage.stretch = false
	for fn in ["set_process", "set_process_input", "set_physics_process"]: capture_stage.call(fn, false)
	holder.add_child(capture_stage)
	var vp:SubViewport = capture_stage.vp
	capture_stage.remove_child(vp)
	holder.add_child(vp)
	vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
	vp.msaa_3d = Viewport.MSAA_2X
	var studio_rig := _make_neutral_rig(vp)
	var stream_enabled:bool = playable.has("partition") and bool(Settings.resolve(playable).streaming.enabled)
	var rendered_zone := ""
	var final_images := []
	var final_shots := []
	var errors := []
	var first_frame := true

	for shot in shots:
		if cancelled.is_valid() and cancelled.call(): break
		var z := str(shot.zone) if playable.zones.has(str(shot.zone)) else str(playable.start)
		if rendered_zone != z or stream_enabled:
			capture_stage.render(world, z, {"table": shot.table, "id": shot.id} if shot.table != "zones" else {})
			capture_stage.ring.visible = false
			capture_stage.gizmo.visible = false
			rendered_zone = z
			first_frame = true
		var res := await _capture_one(host, capture_stage, vp, studio_rig, playable, shot, first_frame, start_objects, cancelled)
		first_frame = false
		if res.has("error"): errors.append(str(res.error))
		else:
			final_images.append(res)
			final_shots.append(shot)

	vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
	capture_stage.camera.environment = null
	capture_stage.reset_scene()
	holder.free()
	_capture_busy = false
	return {"images": _label_images(final_shots, final_images), "shots": final_shots, "errors": errors}

static func _make_neutral_rig(vp:SubViewport) -> Dictionary:
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color("2b3842")
	var sky := Sky.new()
	sky.sky_material = ProceduralSkyMaterial.new()
	sky.radiance_size = Sky.RADIANCE_SIZE_64
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("eef4f8")
	env.ambient_light_energy = 0.62
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	var root := Node3D.new()
	root.visible = false
	vp.add_child(root)
	var lights := []
	for spec in [["fff6eb", 1.15], ["d8e8f8", 0.65], ["e6f0ff", 0.55]]:
		var l := DirectionalLight3D.new()
		l.light_color = Color(spec[0])
		l.light_energy = spec[1]
		root.add_child(l)
		lights.append(l)
	return {"env": env, "root": root, "lights": lights}

static func _aim_orbit(cam:Camera3D, box:AABB, facing:Basis, az_deg:float, el_deg:float, aspect:float, fill:float, min_dist:float, max_dist:float, zone_data:Dictionary={}, extent:float=45.0, floor_pad:float=-1.0) -> Vector3:
	var az := deg_to_rad(az_deg)
	var el := deg_to_rad(clampf(el_deg, -60.0, 85.0))
	var dir := (facing * Vector3(sin(az) * cos(el), sin(el), cos(az) * cos(el)).normalized()).normalized()
	var up := Vector3.FORWARD if absf(dir.dot(Vector3.UP)) > 0.98 else Vector3.UP
	var center := box.get_center()
	var b := Basis.looking_at(-dir, up)
	var hw := 0.05
	var hh := 0.05
	var hd := 0.05
	for i in 8:
		var rel:Vector3 = box.get_endpoint(i) - center
		hw = maxf(hw, absf(rel.dot(b.x)))
		hh = maxf(hh, absf(rel.dot(b.y)))
		hd = maxf(hd, absf(rel.dot(b.z)))
	var tv := tan(deg_to_rad(cam.fov * 0.5))
	var dist := clampf(maxf(hh / (tv * fill), hw / (tv * maxf(aspect, 0.25) * fill)) + hd, min_dist, max_dist)
	cam.position = center + dir * dist
	if floor_pad >= 0.0:
		cam.position.y = maxf(cam.position.y, Terrain.height(zone_data, Vector2(cam.position.x, cam.position.z), extent) + floor_pad)
	cam.look_at(center, up)
	return dir

static func _find_head_frame(node:Node3D, box:AABB) -> Dictionary:
	if node.has_meta("grove_rig"):
		var rig = node.get_meta("grove_rig")
		return {"center": node.global_transform * (rig._joint_pose("Head").origin + Vector3(0, 0.103 * rig.torso, 0.07 * rig.height)), "radius": maxf(0.18, 0.15 * rig.height) * maxf(node.scale.y, 0.2)}
	for skel in node.find_children("*", "Skeleton3D", true, false):
		for b in skel.get_bone_count():
			if "head" in skel.get_bone_name(b).to_lower():
				return {"center": (skel.global_transform * skel.get_bone_global_pose(b)).origin + Vector3(0, box.size.y * 0.04, 0), "radius": clampf(box.size.y * 0.16, 0.14, 0.6)}
	var head := node.find_child("Head", true, false)
	if head is Node3D:
		return {"center": head.global_position + Vector3(0, 0.02 * maxf(node.scale.y, 0.2), 0), "radius": maxf(0.20, 0.22 * maxf(node.scale.y, 0.2))}
	return {"center": Vector3(box.get_center().x, box.position.y + box.size.y * 0.80, box.get_center().z), "radius": maxf(0.22, box.size.y * 0.22)}

static func _set_rig_pose(node:Node3D, moving:bool) -> void:
	if not node.has_meta("grove_rig"): return
	var rig = node.get_meta("grove_rig")
	rig.last_time = -1
	rig.move_weight = 1.0 if moving else 0.0
	rig.speech_weight = 0.0
	rig.guard_weight = 0.0
	rig.cycle = 0.25 if moving else 0.0

static func _apply_pose(capture_stage, playable:Dictionary, entry:Dictionary, shot:Dictionary) -> void:
	if not entry.get("actor", false): return
	var node:Node3D = entry.node
	var moving:bool = str(shot.angle) == "pose"
	_set_rig_pose(node, moving)
	capture_stage.art.animate(node, POSE_TIME if moving else 0.0, moving, false)
	if node.has_meta("grove_rig"):
		if shot.lighting == "scene": capture_stage.art.rig.contacts(node, capture_stage.handles, true)
		var rec:Dictionary = playable.get(shot.table, {}).get(shot.id, {})
		var expr:Dictionary = Expressions.resolve(playable, shot.id, shot.expression_line) if shot.expression_line else rec.get("expression", {})
		if expr.is_empty() and shot.table == "actors" and rec.get("dialogue", ""):
			expr = Expressions.resolve(playable, shot.id, str(rec.dialogue))
		capture_stage.art.rig.perform(node, expr, {})
	else:
		var head := node.find_child("Head", true, false)
		if head is Node3D and str(shot.angle) == "face": head.rotation = Vector3.ZERO
		var eyes := node.find_child("Eyes", true, false)
		if eyes is Node3D: eyes.scale.y = 1.0

static func _room_cutaway(capture_stage, playable:Dictionary, shot:Dictionary, eye_dir:Vector3) -> Array:
	var hidden := []
	if shot.table != "props": return hidden
	var prop:Dictionary = playable.props.get(shot.id, {})
	var room_id := str(prop.get("room_id", shot.id if RoomGroup.is_room(prop) else ""))
	var entry = capture_stage.handles.get("props." + room_id) if room_id else null
	var flat := Vector3(eye_dir.x, 0.0, eye_dir.z)
	if not entry or not entry.get("shell", false) or flat.length_squared() < 0.0001: return hidden
	for child in entry.node.find_children("*", "MeshInstance3D", true, false):
		var side = ROOM_NORMALS.get(child.get_meta("face", ""))
		if side != null and flat.normalized().dot(entry.node.basis * side) > 0.05 and child.visible:
			child.visible = false
			hidden.append(child)
	return hidden

static func _arrival_point(playable:Dictionary, zone_id:String, extent:float) -> Vector3:
	var xz := Vector2(0.0, 7.0)
	var elev = null
	if playable.get("start") == zone_id:
		var sp = playable.get("spawn", [0.0, 7.0])
		if sp is Array and sp.size() >= 2: xz = Vector2(float(sp[0]), float(sp[1]))
		if playable.has("spawn_elevation"): elev = float(playable.spawn_elevation)
	else:
		for p in playable.get("props", {}).values():
			if p.get("kind") == "portal" and p.get("to") == zone_id:
				var arr = p.get("arrival", [0.0, 7.0])
				if arr is Array and arr.size() >= 2: xz = Vector2(float(arr[0]), float(arr[1]))
				if p.has("arrival_elevation"): elev = float(p.arrival_elevation)
				break
	var ground_y := float(elev) if elev != null else Terrain.height(playable.zones.get(zone_id, {}), xz, extent)
	return Vector3(xz.x, ground_y + EYE_HEIGHT, xz.y)

static func _capture_one(host:Node, capture_stage, vp:SubViewport, studio_rig:Dictionary, playable:Dictionary, shot:Dictionary, warmup:bool, start_objects:Dictionary, cancelled:Callable) -> Dictionary:
	var cam:Camera3D = capture_stage.camera
	var land:Node3D = capture_stage.land
	if not is_instance_valid(land): return {"error": "Preview scene did not build for %s." % shot.target}
	var neutral:bool = str(shot.lighting) == "neutral"
	var aspect := float(shot.width) / maxf(float(shot.height), 1.0)
	var extent := Settings.extent(playable)
	vp.size = Vector2i(shot.width, shot.height)
	vp.scaling_3d_scale = 1.0 if neutral else {"ps2": 0.72, "pixel": 0.32}.get(playable.theme.get("graphics"), 1.0)
	cam.projection = Camera3D.PROJECTION_PERSPECTIVE
	cam.environment = studio_rig.env if neutral else null
	studio_rig.root.visible = neutral
	var hidden_nodes := []
	var posed_node:Node3D = null

	if shot.table == "zones":
		cam.fov = 57.0
		cam.near = 0.035
		cam.far = maxf(400.0, extent * 3.0 + 200.0)
		if str(shot.angle) == "arrival":
			for k in start_objects:
				var ed:Dictionary = start_objects[k]
				if ed.get("hidden", false) or (ed.has("zone") and str(ed.zone) != shot.id):
					var h = capture_stage.handles.get(k)
					if h and is_instance_valid(h.node) and h.node.visible:
						h.node.visible = false
						hidden_nodes.append(h.node)
			var eye := _arrival_point(playable, shot.id, extent)
			cam.position = eye
			cam.look_at(eye + Vector3(0.0, 0.0, -10.0), Vector3.UP)
		else:
			var boxes:Array = capture_stage.handles.values().map(func(h): return h.box)
			var focal:Array = boxes.filter(func(b): return not (maxf(b.size.x, b.size.z) > 25.0 and b.size.y < 1.5))
			var chosen:Array = focal if not focal.is_empty() else boxes
			var arr := _arrival_point(playable, shot.id, extent)
			var bounds:AABB = chosen[0] if not chosen.is_empty() else AABB(Vector3(arr.x - 10.0, arr.y - EYE_HEIGHT, arr.z - 16.0), Vector3(20.0, 4.0, 20.0))
			for b in chosen.slice(1): bounds = bounds.merge(b)
			var az := 0.0 if str(shot.angle) == "top" else (float(shot.angle[0]) if shot.angle is Array else 28.0)
			var el := 82.0 if str(shot.angle) == "top" else (clampf(float(shot.angle[1]), 12.0, 84.0) if shot.angle is Array else 42.0)
			var max_dist := maxf(140.0, extent * 2.2)
			var air := land.get_node_or_null("Landscape/Atmosphere")
			if air is WorldEnvironment and air.environment and air.environment.fog_enabled and air.environment.fog_depth_end > 0.0:
				max_dist = minf(max_dist, maxf(18.0, air.environment.fog_depth_end * 0.58))
			_aim_orbit(cam, bounds, Basis.IDENTITY, az, el, aspect, 0.84, 6.0, max_dist, playable.zones.get(shot.id, {}), extent, 0.5)
	else:
		var entry = capture_stage.handles.get(shot.target)
		if not entry or not is_instance_valid(entry.node):
			return {"error": "Target %s is not visible in zone %s." % [shot.target, shot.zone]}
		var node:Node3D = entry.node
		_apply_pose(capture_stage, playable, entry, shot)
		if entry.get("actor", false): posed_node = node
		var world_box:AABB = node.transform * Stage.Art.local_box(node)
		var facing := Basis(Vector3.UP, node.rotation.y)
		if neutral:
			for child in land.get_children():
				if child != node and child is Node3D and child.visible:
					child.visible = false
					hidden_nodes.append(child)
		if str(shot.angle) == "face":
			var head := _find_head_frame(node, world_box)
			cam.fov = 33.0
			var dist := maxf(head.radius / (tan(deg_to_rad(cam.fov * 0.5)) * 0.68), 0.28)
			cam.near = clampf(dist * 0.05, 0.015, 0.08)
			cam.far = maxf(120.0, dist * 20.0)
			cam.position = head.center + (facing * Vector3(sin(0.14), 0.03, cos(0.14)).normalized()) * dist
			cam.look_at(head.center, Vector3.UP)
		else:
			var key := str(shot.angle)
			var az := float(shot.angle[0]) if (shot.angle is Array and shot.angle.size() >= 2) else (38.0 if key == "pose" else (float(ANGLES[key][0]) if ANGLES.has(key) else 32.0))
			var el := float(shot.angle[1]) if (shot.angle is Array and shot.angle.size() >= 2) else (12.0 if key == "pose" else (7.0 if key == "surroundings" else (float(ANGLES[key][1]) if ANGLES.has(key) else 16.0)))
			cam.fov = 40.0 if neutral else 57.0
			var frame_box := world_box
			var zone_data:Dictionary = playable.zones.get(shot.zone, {})
			var expanded_floor := false
			if key == "surroundings":
				var ground_y := Terrain.height(zone_data, Vector2(world_box.get_center().x, world_box.get_center().z), extent)
				var floor_y := maxf(ground_y, world_box.position.y - 6.0)
				if floor_y < frame_box.position.y - 0.05:
					frame_box = frame_box.expand(Vector3(world_box.get_center().x, floor_y, world_box.get_center().z))
					expanded_floor = true
			var fill := 0.55 if expanded_floor else (0.38 if key == "surroundings" else (0.84 if neutral else 0.76))
			var dir := _aim_orbit(cam, frame_box, facing, az, el, aspect, fill, 4.5 if key == "surroundings" else 0.35, 1e6, zone_data, extent, -1.0 if neutral else 0.35)
			var dist := cam.position.distance_to(frame_box.get_center())
			cam.near = clampf(dist * 0.03, 0.02, 0.15)
			cam.far = maxf(400.0, dist * 12.0 + extent * 3.0)
			if not neutral: hidden_nodes.append_array(_room_cutaway(capture_stage, playable, shot, dir))
		if neutral:
			var b := cam.global_basis
			var dirs := [(-b.z * 0.72 + b.x * 0.48 - b.y * 0.50).normalized(), (-b.z * 0.65 - b.x * 0.68 - b.y * 0.34).normalized(), (b.z * 0.78 - b.x * 0.32 - b.y * 0.54).normalized()]
			for i in 3: studio_rig.lights[i].basis = Basis.looking_at(dirs[i], Vector3.UP)

	var finish_deadline := Time.get_ticks_msec() + FINISH_WAIT_MS
	while capture_stage.textures:
		capture_stage.textures.tick(cam.position, {})
		if capture_stage.textures.stats().pending == 0 or Time.get_ticks_msec() >= finish_deadline: break
		if cancelled.is_valid() and cancelled.call(): break
		await host.get_tree().process_frame
	for _pass in (2 if warmup else 1):
		vp.render_target_update_mode = SubViewport.UPDATE_ONCE
		await host.get_tree().process_frame
		# A minimized window never draws, so frame_post_draw would not arrive.
		if DisplayServer.window_can_draw(): await RenderingServer.frame_post_draw
		else: RenderingServer.force_draw(false)
	var img:Image = vp.get_texture().get_image() if vp.get_texture() else null

	for child in hidden_nodes:
		if is_instance_valid(child): child.visible = true
	if is_instance_valid(posed_node):
		_set_rig_pose(posed_node, false)
		capture_stage.art.animate(posed_node, 0.0, false, false)
	if img == null or img.is_empty(): return {"error": "Viewport produced an empty image for %s." % shot.target}
	var jpg := img.save_jpg_to_buffer(JPEG_QUALITY)
	if jpg.is_empty(): return {"error": "Failed to encode JPEG for %s." % shot.target}
	return {"mime_type": "image/jpeg", "data": Marshalls.raw_to_base64(jpg), "width": img.get_width(), "height": img.get_height()}

# Session state for one edit or whole-game build run.
var model
var model_id:String
var revision_note := ""
var live_preview:Callable
var notify:Callable
var cancelled:Callable
var unreviewed_before:Dictionary
var unreviewed_ops := []
var unreviewed_zones := {}
var last_reply_zones := []
var last_reply_visual := false
var seen_states := {}
var seen_looks := {}
var look_misses := 0
var pending_images := []
var _pending := {}
var _in_flight := {}
var vision_checked := false
var vision_ok := true
var note := ""
var notes := []
var total_pictures := 0
var inspected := false
var passes := 0
var changes_after_pictures := PackedStringArray()
var requested_views := []
var on_event:Callable
var call_ctx := {}
var target_index := {}
var world_for_shot:Callable

func _init(p_model=null, initial_world:Dictionary={}, p_model_id:String="", p_live_preview:=Callable(), p_notify:=Callable(), p_cancelled:=Callable(), p_on_event:=Callable(), p_call_ctx:Dictionary={}):
	model = p_model
	unreviewed_before = initial_world.duplicate(true)
	model_id = p_model_id
	live_preview = p_live_preview
	notify = p_notify
	cancelled = p_cancelled
	on_event = p_on_event
	call_ctx = p_call_ctx

func _emit(event:Dictionary) -> void:
	if on_event.is_valid(): on_event.call(event)
	if model and model.has_signal("visual_review_event"): model.visual_review_event.emit(event)

func _reset_unreviewed(draft:Dictionary) -> void:
	unreviewed_before = draft.duplicate(true)
	unreviewed_ops.clear()

func _keep_omitted(zones:Array, omitted:Array) -> void:
	for z in zones:
		if "zones." + z not in omitted: unreviewed_zones.erase(z)

func _mark_look_pictured(draft:Dictionary) -> void:
	for img in pending_images:
		if str(img.target).begins_with("zones."): unreviewed_zones.erase(str(img.target).get_slice(".", 1))
		for z in unreviewed_zones.keys():
			unreviewed_zones[z].erase(img.target)
			if unreviewed_zones[z].is_empty(): unreviewed_zones.erase(z)
	if unreviewed_zones.is_empty(): _reset_unreviewed(draft)

func _return_look_errors(errors:Array, prev_flight:Dictionary) -> Dictionary:
	var problem := " ".join(errors)
	if problem not in notes: notes.append(problem)
	_pending = prev_flight.merged({"prompt": "Grove sent no pictures for your view request: %s\n%s\nAsk for a corrected view, carry on with your edits, or return {} if nothing needs another look." % [problem, LOOK_GUIDE]}, true)
	look_misses += 1
	await model.Feedback.wait_retry(model, model.Feedback.retry_delay(look_misses - 1), "%d view requests in a row brought no pictures." % look_misses, call_ctx)
	return {"action": "continue"}

func attach_to_review(review:Dictionary) -> void:
	review.erase("images")
	review.erase("visual_prompt")
	if not pending_images.is_empty(): review.images = pending_images
	if not _pending.is_empty(): review.visual_prompt = _pending.prompt
	_in_flight = _pending
	pending_images = []
	_pending = {}

func record_ops(before_reply:Dictionary, after_reply:Dictionary, ops:Array) -> void:
	var reply_changes := analyze_changes(before_reply, after_reply, ops)
	last_reply_visual = reply_changes.has_visual
	last_reply_zones = reply_changes.touched_zones.duplicate()
	unreviewed_ops.append_array(ops)
	for t in VISUAL_TABLES:
		for id in reply_changes[t]:
			var z := str(id) if t == "zones" else str(after_reply[t][id].get("zone", after_reply.get("start", "main")))
			if z in reply_changes.touched_zones: unreviewed_zones.get_or_add(z, {})[t + "." + id] = true
	if not _in_flight.has("zones") or ops.is_empty(): return
	var attributed := ops
	if _in_flight.get("checkpoint", false):
		var pzones:Dictionary = _in_flight.get("zones", {})
		attributed = ops.filter(func(op):
			if not op is Dictionary: return false
			var t := str(op.get("table", ""))
			var id := str(op.get("id", ""))
			var z := id if t == "zones" else str(after_reply.get(t, {}).get(id, before_reply.get(t, {}).get(id, {})).get("zone", ""))
			return t in VISUAL_TABLES and pzones.has(z))
	if attributed.is_empty(): return
	var summary_lines := Review.lines(attributed, before_reply)
	if not summary_lines.is_empty():
		changes_after_pictures.append_array(summary_lines)
		_emit({"kind": "changed", "lines": Array(summary_lines), "total": total_pictures, "passes": passes})

func handle_visual_error(err:String) -> void:
	var first := vision_ok
	vision_ok = false
	vision_checked = true
	_in_flight = {}
	if not first: return
	note = "Visual review skipped: %s Kept the built preview." % err
	notes.append(note)
	_emit({"kind": "note", "message": note})

func _check_ready(cfg:Dictionary) -> bool:
	var has_cap:bool = (model and model.get("eyes_capture") is Callable and model.eyes_capture.is_valid()) or DisplayServer.get_name() != "headless"
	if not model or not model.get("visual_review") or not has_cap or not vision_ok: return false
	if not vision_checked:
		vision_checked = true
		var cap:Dictionary = await model.vision_capability(cfg, model_id, call_ctx)
		if not cap.get("supported", false):
			vision_ok = false
			note = "%s Continuing without preview pictures." % str(cap.get("reason", "The selected model does not accept pictures."))
			notes.append(note)
			_emit({"kind": "note", "message": note})
			return false
	return true

func _capture_and_queue(cfg:Dictionary, draft:Dictionary, shots:Array, omitted:Array, look_errors:Array, is_checkpoint:bool, requested_desc:String="") -> bool:
	if shots.is_empty() or not await _check_ready(cfg): return false
	var first_world := draft
	if world_for_shot.is_valid():
		var built = world_for_shot.call(shots[0])
		if built is Dictionary and not built.is_empty(): first_world = built
	if live_preview.is_valid():
		live_preview.call(first_world, shots[0].zone, {"table": shots[0].table, "id": shots[0].id} if shots[0].table != "zones" else {})
	if notify.is_valid():
		notify.call("Taking %d preview %s..." % [shots.size(), "picture" if shots.size() == 1 else "pictures"])
	var captured:Dictionary
	if world_for_shot.is_valid():
		var all_images := []
		var all_shots := []
		var all_errors := []
		var grouped := []
		var by_target := {}
		for s in shots:
			var tkey := str(s.target)
			if not by_target.has(tkey):
				by_target[tkey] = []
				grouped.append(tkey)
			by_target[tkey].append(s)
		for tkey in grouped:
			if cancelled.is_valid() and cancelled.call(): break
			var batch:Array = by_target[tkey]
			var sw = world_for_shot.call(batch[0])
			if not sw is Dictionary or sw.is_empty():
				all_errors.append("Could not load preview for %s." % tkey)
				continue
			var res := await capture_shots(model, sw, batch, cancelled)
			all_images.append_array(res.images)
			all_shots.append_array(res.shots)
			all_errors.append_array(res.errors)
		captured = {"images": _label_images(all_shots, all_images), "shots": all_shots, "errors": all_errors}
	else:
		captured = await capture_shots(model, draft, shots, cancelled)
	if cancelled.is_valid() and cancelled.call(): return false
	if captured.images.is_empty():
		if not captured.errors.is_empty(): handle_visual_error(str(captured.errors[0]))
		return false
	var active_shots:Array = captured.shots
	passes += 1
	look_misses = 0
	total_pictures += captured.images.size()
	inspected = false
	pending_images = captured.images
	var pzones := {}
	for s in active_shots: pzones[str(s.zone)] = true
	_pending = {"prompt": format_visual_prompt(active_shots, omitted, look_errors + captured.errors, is_checkpoint, revision_note), "checkpoint": is_checkpoint, "zones": pzones}
	_emit({"kind": "sent", "count": captured.images.size(), "total": total_pictures, "passes": passes, "views": active_shots.map(func(s): return "%s (%s)" % [s.target, s.angle_desc]), "requested": requested_desc})
	return true

func after_reply(cfg:Dictionary, draft:Dictionary, had_ops:bool, next_note:String, feedback:String, raw_look) -> Dictionary:
	if cancelled.is_valid() and cancelled.call(): return {"action": "done"}
	if not feedback.is_empty(): return {"action": "continue"}
	var had_visual:bool = had_ops and last_reply_visual
	last_reply_visual = false
	var prev_flight := _in_flight
	_in_flight = {}

	if had_visual: look_misses = 0

	var look_errors := []
	if raw_look != null:
		var fallback := "done" if next_note.is_empty() else "continue"
		if not await _check_ready(cfg): return {"action": fallback}
		var parsed := parse_look_request(raw_look, target_index if not target_index.is_empty() else draft)
		look_errors = parsed.errors
		var sig := visual_fingerprint(draft) + "|" + JSON.stringify(parsed.shots.map(func(s): return [s.target, s.angle, s.lighting]), "", true, true)
		var desc := ", ".join(parsed.shots.map(func(s): return "%s (%s)" % [s.target, s.angle_desc]))
		if not parsed.shots.is_empty() and (had_visual or not seen_looks.has(sig)):
			seen_looks[sig] = true
			requested_views.append(desc)
			if not await _capture_and_queue(cfg, draft, parsed.shots, [], look_errors, not next_note.is_empty(), desc):
				return {"action": fallback}
			_mark_look_pictured(draft)
			return {"action": "continue"}
		if not parsed.shots.is_empty(): look_errors.append("You already saw %s and nothing visible has changed since." % desc)
		if not look_errors.is_empty() and not had_visual: return await _return_look_errors(look_errors, prev_flight)

	if not next_note.is_empty():
		if unreviewed_zones.size() >= 2 and not last_reply_zones.is_empty():
			var finished := unreviewed_zones.keys().filter(func(z): return z not in last_reply_zones and draft.get("zones", {}).has(z))
			finished.sort()
			if not finished.is_empty():
				var planned := _plan_zones(draft, finished)
				if await _capture_and_queue(cfg, draft, planned.shots, planned.omitted, look_errors, true):
					_keep_omitted(finished, planned.omitted)
					_reset_unreviewed(draft)
		if not look_errors.is_empty() and pending_images.is_empty() and vision_ok: return await _return_look_errors(look_errors, prev_flight)
		return {"action": "continue"}

	var extra_zones := unreviewed_zones.keys().filter(func(z): return draft.get("zones", {}).has(z))
	extra_zones.sort()
	var pending_changes := analyze_changes(unreviewed_before, draft, unreviewed_ops)
	var unpictured := extra_zones.filter(func(z): return z not in pending_changes.zones and unreviewed_zones[z].keys().any(func(tag): return tag.get_slice(".", 1) not in pending_changes[tag.get_slice(".", 0)]))
	var done_without_edits:bool = not prev_flight.is_empty() and not prev_flight.get("checkpoint", false) and not had_visual and extra_zones.is_empty()
	if done_without_edits or (not pending_changes.has_visual and unpictured.is_empty()):
		if not look_errors.is_empty(): return await _return_look_errors(look_errors, prev_flight)
		inspected = vision_ok
		if not prev_flight.is_empty() and total_pictures > 0 and changes_after_pictures.is_empty():
			_emit({"kind": "done", "total": total_pictures, "passes": passes, "changed": false})
		return {"action": "done"}
	var state_hash := visual_fingerprint(draft) + "|" + ",".join(extra_zones)
	if seen_states.has(state_hash):
		var repeat_msg := "Visual review stopped: the preview returned to an earlier state."
		notes.append(repeat_msg)
		_emit({"kind": "note", "message": repeat_msg})
		return {"action": "done"}
	seen_states[state_hash] = true
	if pending_changes.has_visual and not unpictured.is_empty(): pending_changes.zones.append_array(unpictured)
	var planned:Dictionary = _plan_zones(draft, unpictured) if not pending_changes.has_visual else plan_shots(draft, pending_changes)
	if await _capture_and_queue(cfg, draft, planned.shots, planned.omitted, look_errors, false):
		_keep_omitted(unreviewed_zones.keys(), planned.omitted)
		_reset_unreviewed(draft)
		return {"action": "continue"}
	return {"action": "done"}

func summary() -> Dictionary:
	return {"pictures": total_pictures, "passes": passes, "inspected": inspected, "changes": Array(changes_after_pictures), "requested_views": requested_views.duplicate(), "note": note, "notes": notes.duplicate()}

static func _visual_loop(model, cfg:Dictionary, eyes, initial_review:Dictionary, all_notes:Array, cancelled:Callable, call_opts:Dictionary, state:Dictionary, ask_next:Callable, apply_follow:Callable) -> void:
	var lookup_prompt := str(initial_review.get("lookup_prompt", ""))
	var lookup_state:Dictionary = initial_review.get("lookup_state", {}) if initial_review.get("lookup_state") is Dictionary else {}
	var step:Dictionary = await eyes.after_reply(cfg, state.draft, true, "", "", initial_review.get("look"))
	while step.action == "continue":
		await model.get_tree().process_frame
		if cancelled.is_valid() and cancelled.call():
			all_notes.append("Cancelled during visual review. Grove kept the last good preview.")
			break
		var next_review := call_opts.duplicate()
		if not lookup_prompt.is_empty(): next_review.lookup_prompt = lookup_prompt
		if not lookup_state.is_empty(): next_review.lookup_state = lookup_state
		eyes.attach_to_review(next_review)
		var follow:Dictionary = await ask_next.call(next_review)
		lookup_prompt = str(next_review.get("lookup_prompt", ""))
		if next_review.get("lookup_state") is Dictionary: lookup_state = next_review.lookup_state
		var stopped_cancel:bool = cancelled.is_valid() and cancelled.call()
		if next_review.has("visual_error") or (not stopped_cancel and follow.has("error")):
			eyes.handle_visual_error(str(next_review.get("visual_error", follow.get("error", ""))))
			break
		var had_ops:bool = not follow.get("ops", []).is_empty()
		if had_ops and not apply_follow.call(follow, stopped_cancel):
			break
		if stopped_cancel:
			all_notes.append("Cancelled during visual review. Grove kept the last good preview.")
			break
		all_notes.append_array(next_review.get("notes", []))
		if next_review.get("stopped"): break
		step = await eyes.after_reply(cfg, state.draft, had_ops, "", "", next_review.get("look"))

static func run_specialist(model, request:Dictionary, base:Dictionary, target:Dictionary, role:String, model_id:String, live_preview:=Callable(), notify:=Callable(), cancelled:=Callable()) -> Dictionary:
	var cfg = model._config(role)
	if cfg.has("error"): return {"plan": cfg, "world": {}, "notes": [], "visual_review": {}}
	var review := request.duplicate()
	request.erase("notes")
	var plan:Dictionary = await model.request(request.text, base, target, "auto", model_id, review)
	if review.has("proposal"): request.proposal = review.proposal
	var all_notes:Array = Array(review.get("notes", []))
	var applied = Store.apply(base, plan) if not plan.has("error") and not plan.get("ops", []).is_empty() else {}
	if applied.is_empty() or applied.has("error"):
		return {"plan": applied if applied.has("error") else plan, "world": {}, "notes": all_notes, "visual_review": {}}

	var state := {"all_ops": plan.ops.duplicate(), "room_warnings": Array(plan.get("room_warnings", [])), "draft": applied.world}
	var call_opts := {"_call": request._call} if request.has("_call") else {}
	var eyes = new(model, base, model_id, live_preview, notify, cancelled, call_opts.get("_call", {}).get("on_visual", Callable()), call_opts.get("_call", {}))
	eyes.revision_note = str(request.get("note", ""))
	eyes.record_ops(base, state.draft, plan.ops)
	var ask_next := func(next_review:Dictionary) -> Dictionary:
		return await model.request(request.text, state.draft, target, "auto", model_id, next_review)
	var apply_follow := func(follow:Dictionary, stopped_cancel:bool) -> bool:
		var before_reply:Dictionary = state.draft
		var next_applied = Store.apply(before_reply, follow)
		if next_applied.has("error"):
			if not stopped_cancel: eyes.handle_visual_error(str(next_applied.error))
			return false
		state.all_ops.append_array(follow.ops)
		state.room_warnings.append_array(follow.get("room_warnings", []))
		state.draft = next_applied.world
		eyes.record_ops(before_reply, state.draft, follow.ops)
		request.proposal = JSON.stringify({"ops": state.all_ops}, "", true, true)
		return true
	await _visual_loop(model, cfg, eyes, review, all_notes, cancelled, call_opts, state, ask_next, apply_follow)
	var out_plan := {"ops": state.all_ops}
	if not state.room_warnings.is_empty(): out_plan.room_warnings = state.room_warnings
	return {"plan": out_plan, "world": state.draft, "notes": all_notes, "visual_review": eyes.summary()}

static func _with_edits(world:Dictionary, edits:Dictionary) -> Dictionary:
	var FocusPlan = preload("res://addons/grove/focus_plan.gd")
	var w:Dictionary = world.duplicate()
	for key in edits:
		var ref := FocusPlan.split_ref(str(key))
		if ref.has("error") or ref.id.is_empty(): continue
		w[ref.table] = w.get(ref.table, {}).duplicate()
		if edits[key] == null: w[ref.table].erase(ref.id)
		else: w[ref.table][ref.id] = edits[key].duplicate(true)
	return w

static func _focused_ctx(lens, base_ctx:Dictionary, edits:Dictionary, selected_ref:String) -> Dictionary:
	var FocusPlan = preload("res://addons/grove/focus_plan.gd")
	var w := _with_edits(base_ctx.world, edits)
	var focus := {}
	var sel := FocusPlan.split_ref(selected_ref)
	if not sel.has("error") and not sel.id.is_empty() and w.get(sel.table, {}).has(sel.id):
		focus = {"table": sel.table, "id": sel.id}
	return {"world": w, "focus": focus, "revision": base_ctx.revision, "lens": lens}

static func run_focused(model, session, selected:String, request:Dictionary, model_id:String, live_preview:=Callable(), notify:=Callable(), cancelled:=Callable(), on_ctx:=Callable(), call_opts:Dictionary={}) -> Dictionary:
	var FocusPlan = preload("res://addons/grove/focus_plan.gd")
	var ctx:Dictionary = FocusPlan.context(session.lens, selected)
	if ctx.has("error"): return {"proposal": ctx, "ops": [], "notes": [], "visual_review": {}}
	var named:Dictionary = model.named_role(str(request.get("text", "")))
	var cfg:Dictionary = model._config(named.role)
	if cfg.has("error"): return {"proposal": cfg, "ops": [], "notes": [], "visual_review": {}}
	if on_ctx.is_valid(): on_ctx.call(ctx.world, ctx.focus)
	var review:Dictionary = request.duplicate()
	review.merge(call_opts, true)
	request.erase("notes")
	review.preview = func(plan): return FocusPlan._preview(ctx, plan)
	review.fetch = func(table, record, kept):
		var live := {"world": ctx.world, "focus": ctx.focus, "revision": session.lens.revision, "lens": session.lens}
		return FocusPlan.full_record(table, record, kept, live)
	var plan:Dictionary = await model.request(str(request.text), ctx.world, ctx.focus.merged({"single_object": true}), "auto", model_id, review)
	review.erase("preview")
	review.erase("fetch")
	if review.has("proposal"): request.proposal = review.proposal
	var all_notes:Array = Array(review.get("notes", []))
	if plan.has("error"):
		return {"proposal": plan, "ops": [], "notes": all_notes, "visual_review": {}}
	if plan.get("ops") == []:
		return {"proposal": {"error": "\n".join([model.Feedback.FINISHED] + all_notes), "empty": true}, "ops": [], "notes": all_notes, "visual_review": {}}
	var all_ops:Array = plan.ops.duplicate()
	var proposal:Dictionary = FocusPlan.propose(session.lens, selected, plan)
	if proposal.has("error"):
		return {"proposal": proposal, "ops": all_ops, "notes": all_notes, "visual_review": {}}
	var can_picture:bool = bool(model and model.get("visual_review")) and ((model.get("eyes_capture") is Callable and model.eyes_capture.is_valid()) or DisplayServer.get_name() != "headless")
	if not can_picture:
		return {"proposal": proposal, "ops": all_ops, "notes": all_notes, "visual_review": {}}

	# Compare one fixed neighbourhood with and without this job's edits, so only
	# those edits choose the pictures, wherever the person browses meanwhile.
	var before_view:Dictionary = session.preview_for({}, selected, selected)
	if before_view.has("error"):
		return {"proposal": proposal, "ops": all_ops, "notes": all_notes, "visual_review": {}}
	var state := {"all_ops": all_ops, "proposal": proposal, "draft": _with_edits(before_view.world, proposal.edits)}
	var eyes := new(model, before_view.world, model_id, live_preview, notify, cancelled, call_opts.get("_call", {}).get("on_visual", Callable()), call_opts.get("_call", {}))
	eyes.revision_note = str(request.get("note", ""))
	eyes.target_index = session.lens.world
	eyes.world_for_shot = func(shot:Dictionary) -> Dictionary:
		var view:Dictionary = session.preview_for(state.proposal.edits, state.proposal.selected, str(shot.target))
		return {} if view.has("error") else view.world
	eyes.record_ops(before_view.world, state.draft, plan.ops)
	var ask_next := func(next_review:Dictionary) -> Dictionary:
		var fresh_ctx:Dictionary = FocusPlan.context(session.lens, selected)
		var base_ctx:Dictionary = ctx if fresh_ctx.has("error") else fresh_ctx
		var next_ctx := _focused_ctx(session.lens, base_ctx, state.proposal.edits, state.proposal.selected)
		if on_ctx.is_valid(): on_ctx.call(next_ctx.world, next_ctx.focus)
		next_review.preview = func(next_plan):
			return FocusPlan._preview(base_ctx, {"ops": state.all_ops + next_plan.get("ops", [])})
		next_review.fetch = func(table, record, kept):
			var live := {"world": base_ctx.world, "focus": base_ctx.focus, "revision": session.lens.revision, "lens": session.lens}
			return FocusPlan.full_record(table, record, state.all_ops + kept, live)
		var follow:Dictionary = await model.request(str(request.text), next_ctx.world, next_ctx.focus.merged({"single_object": true}), "auto", model_id, next_review)
		next_review.erase("preview")
		next_review.erase("fetch")
		return follow
	var apply_follow := func(follow:Dictionary, stopped_cancel:bool) -> bool:
		var before_reply:Dictionary = state.draft
		var combined:Array = state.all_ops + follow.ops
		var next_prop:Dictionary = FocusPlan.propose(session.lens, selected, {"ops": combined})
		if next_prop.has("error"):
			if not stopped_cancel and not next_prop.get("unchanged", false):
				eyes.handle_visual_error(str(next_prop.error))
			return false
		state.all_ops = combined
		state.proposal = next_prop
		state.draft = _with_edits(before_view.world, next_prop.edits)
		eyes.target_index = session.lens.world
		eyes.record_ops(before_reply, state.draft, follow.ops)
		request.proposal = JSON.stringify({"ops": state.all_ops}, "", true, true)
		return true
	await _visual_loop(model, cfg, eyes, review, all_notes, cancelled, call_opts, state, ask_next, apply_follow)
	return {"proposal": state.proposal, "ops": state.all_ops, "notes": all_notes, "visual_review": eyes.summary()}
