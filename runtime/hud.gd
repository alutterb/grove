extends CanvasLayer
## Vector field instruments and keyboard-navigable, scrollable menus.
signal command(action: String, parameter: Variant)

const Exchange = preload("res://runtime/exchange.gd")
const Diplomacy = preload("res://runtime/diplomacy.gd")
const Deadlines = preload("res://runtime/deadlines.gd")
const Residents = preload("res://runtime/residents.gd")
var station := {}
var deals := []
const INK = Color("#101c24")
const PLATE = Color("#101c24dc")
const TEAL = Color("#83e8ce")
const GOLD = Color("#ffcb77")
const PAPER = Color("#fff3d9")
const ASH = Color("#aec2c2")
const RED = Color("#ff876e")
const SHADOW = Color("#0c151bcb")

var builds = preload("res://runtime/builds.gd")
var ammo_text:String=""
const Locales=preload("res://runtime/locales.gd")
const Saves=preload("res://runtime/saves.gd")
var slot_rows=[]
var allow_write=false
var language=""
var languages=[]
var custom_profile:=""
var custom_points:={}
var speech_meter:ProgressBar
var field: Control
var pop: Control
var strip: Control
var face: Font
var bold: FontVariation
var tracking: FontVariation
var state
var modules := {}
var target := {}
var page_status:Dictionary={}
var texture_status:Dictionary={}
var waypoint := {}
var bearings := []
var yaw := 0.0
var intro := true
var zone := ""
var objective := ""
var quest_title := ""
var goal_id := ""
var hints := true
var done := 0
var total := 0
var complete := false
var message := ""
var ttl := 0.0
var flash := 0.0
var kick := 0.0
var hit := false
var hit_amount := 0
var _first: Button
var _rows: VBoxContainer
var _scroll: ScrollContainer
var _menu := ""
var choice_indices: Array[int] = []

func _ready() -> void:
	face = ThemeDB.fallback_font
	bold = FontVariation.new()
	bold.base_font = face
	bold.variation_embolden = 0.72
	tracking = FontVariation.new()
	tracking.base_font = face
	tracking.variation_embolden = 0.55
	tracking.spacing_glyph = 1
	field = _full_control()
	field.draw.connect(_field_draw)
	pop = _full_control()
	strip = _full_control()
	strip.draw.connect(_overlay_draw)

func _full_control() -> Control:
	var c = Control.new()
	add_child(c)
	c.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return c

func _process(dt: float) -> void:
	if ttl > 0 or flash > 0 or kick > 0:
		ttl = maxf(0, ttl - dt)
		flash = maxf(0, flash - dt * 2.9)
		kick = maxf(0, kick - dt * 4.1)
		strip.queue_redraw()
		field.queue_redraw()

func tell(line: String, seconds: float = 2.5) -> void:
	message = line
	ttl = seconds
	strip.queue_redraw()

func clear_fx() -> void:
	ttl = 0
	flash = 0
	kick = 0
	target = {}
	waypoint = {}
	bearings = []
	strip.queue_redraw()

func damage(amount: int) -> void:
	hit_amount = amount
	flash = 1.0

func strike(landed: bool) -> void:
	hit = landed
	kick = 1.0

# The world marker, objective text and journal point to the same recovery control.
static func next_step(s, id:String, progress:int) -> Dictionary:
	var goal = s.world.goals[id]
	var phase = s.data.get("timers",{}).get(id,{}).get("phase","")
	var action = {"waiting":"start","paused":"resume","failed":"restart"}.get(phase,"")
	if action != "":
		var timer_target = goal.timer.get(action,"")
		if timer_target: return {"on":"interact","target":timer_target,"label":"%s at %s" % [action.capitalize(), s.world.props[timer_target].name]}
		if phase != "waiting": return {}
	return goal.steps[progress]

func set_objective(s, id: String, goal: String = "") -> void:
	state = s
	zone = s.world.zones[s.data.zone].name
	objective = ""
	quest_title = ""
	complete = false
	goal_id = goal
	waypoint = {}
	done = 0
	total = 0
	if goal != "":
		var definition = s.world.goals[goal]
		quest_title = definition.name
		done = int(s.data.goals.get(goal, 0))
		total = definition.steps.size()
		complete = done == total
		if complete:
			objective = "All steps complete"
		elif hints:
			objective = next_step(s,goal,done).get("label","")
	elif id != "":
		var q = s.world.quests[id]
		var stage = s.data.quests[id]
		complete = stage in q.end
		quest_title = q.name
		objective = q.stages[stage]
	else:
		objective = s.world.zones[s.data.zone].get("description", "")
	field.queue_redraw()

func update_field(s, heading: float, info: Dictionary, markers: Array, onboarding: bool, guide: Dictionary = {}) -> void:
	state = s
	target = info
	yaw = heading
	bearings = markers
	waypoint = guide if hints else {}
	intro = onboarding
	field.queue_redraw()

func _plate(canvas: Control, rect: Rect2, color: Color, corner: float = 5.0) -> void:
	var p = rect.position
	var q = rect.end
	canvas.draw_colored_polygon(PackedVector2Array([
		p, Vector2(q.x - corner, p.y), Vector2(q.x, p.y + corner),
		q, Vector2(p.x + corner, q.y), Vector2(p.x, q.y - corner)
	]), color)

func _text(canvas: Control, font: Font, size: int, pos: Vector2, line: String, color: Color, width: float = -1.0, align: HorizontalAlignment = HORIZONTAL_ALIGNMENT_LEFT) -> void:
	canvas.draw_string(font, pos + Vector2(0, 1), line, align, width, size, SHADOW)
	canvas.draw_string(font, pos, line, align, width, size, color)

func _diamond(canvas: Control, point: Vector2, r: float, color: Color, fill: bool = false) -> void:
	var points = PackedVector2Array([point + Vector2.UP * r, point + Vector2.RIGHT * r, point + Vector2.DOWN * r, point + Vector2.LEFT * r, point + Vector2.UP * r])
	if fill:
		canvas.draw_colored_polygon(points, color)
	else:
		canvas.draw_polyline(points, color, 1.5, true)

func _compass(w: float) -> void:
	var center = w / 2
	var size = minf(392, w * 0.28)
	var point = Vector2(center, 20)
	_plate(field, Rect2(center - size / 2, 22, size, 45), Color("#101c2498"), 8)
	field.draw_line(Vector2(center - size / 2 + 12, 50), Vector2(center + size / 2 - 12, 50), Color("#ede5ce6b"), 1.0)
	for i in 48:
		var step = wrapf(i * TAU / 48.0 + yaw, -PI, PI)
		if absf(step) > 1.11:
			continue
		var x = center + step * (size / 2 - 16) / 1.11
		if i % 6 == 0:
			var label = ["N", "NE", "E", "SE", "S", "SW", "W", "NW"][int(i / 6.0)]
			_text(field, tracking, 14, Vector2(x - 16, 43), label, GOLD if i == 0 else PAPER, 32, HORIZONTAL_ALIGNMENT_CENTER)
		else:
			field.draw_line(Vector2(x, 44), Vector2(x, 49), Color("#edf4ecc2"))
	field.draw_colored_polygon(PackedVector2Array([point + Vector2(-6, -3), point + Vector2(6, -3), point + Vector2(0, 5)]), GOLD)
	for m in bearings:
		if absf(m[0]) > 1.11:
			continue
		var x = center + m[0] * (size / 2 - 16) / 1.11
		var tint = {"enemy": RED, "actor": TEAL, "portal": GOLD}.get(m[1], PAPER)
		_diamond(field, Vector2(x, 56), 4.3, tint, m[1] != "pickup")
	if not waypoint.is_empty():
		var x = center + clampf(waypoint.bearing / 1.11, -1, 1) * (size / 2 - 16)
		var pin = Vector2(x, 56)
		if absf(waypoint.bearing) > 1.11:
			var side = signf(waypoint.bearing) * 6.0
			field.draw_polyline(PackedVector2Array([pin + Vector2(-side, -5), pin, pin + Vector2(-side, 5)]), TEAL, 2.6, true)
		else:
			_diamond(field, pin, 8.0, INK, true)
			_diamond(field, pin, 6.5, TEAL)
			_diamond(field, pin, 3.4, TEAL, true)

const Settings = preload("res://runtime/settings.gd")

func _objective_plate(width: float) -> void:
	var line = objective.replace("\n", " ").strip_edges()
	var body_h := 0
	if line != "":
		body_h = int(face.get_multiline_string_size(line, HORIZONTAL_ALIGNMENT_LEFT, width - 36, 16, 3).y) + 10
	var title_h = 24 if quest_title != "" else 0
	var row_h = 26 if not waypoint.is_empty() else 0
	var height = 54 + body_h + title_h + row_h + (10 if total else 0)
	var tint = TEAL if complete else GOLD
	_plate(field, Rect2(28, 24, width, height), PLATE, 10)
	field.draw_rect(Rect2(28, 24, 3, height - 6), tint)
	_diamond(field, Vector2(56, 51), 10, tint)
	_diamond(field, Vector2(56, 51), 4, tint, true)
	var timed = state.data.has("sim")
	_text(field, bold, 22, Vector2(79, 59), zone, PAPER, width - (130 if timed else 64))
	if timed:
		_text(field, tracking, 16, Vector2(width - 54, 57), Settings.time_text(state.data.sim.minute), TEAL, 66, HORIZONTAL_ALIGNMENT_RIGHT)
	if title_h:
		var prefix = "COMPLETE" if complete else ("%d / %d" % [done + 1, total] if total else "TRACKING")
		var clock = Deadlines.label(state,goal_id)
		if clock and not complete: prefix = clock.to_upper()
		_text(field, tracking, 14, Vector2(47, 86), prefix + "    ·    " + quest_title.to_upper(), tint, width - 37)
	if body_h:
		field.draw_multiline_string(face, Vector2(47, 91 + title_h), line, HORIZONTAL_ALIGNMENT_LEFT, width - 36, 16, 3, PAPER)
	if row_h:
		var row_y = 24 + height - 27
		_diamond(field, Vector2(53, row_y - 5), 5, TEAL, true)
		_text(field, bold, 14, Vector2(67, row_y), waypoint.name, TEAL, width - 121)
		_text(field, face, 14, Vector2(width - 49, row_y), "%d m" % ceili(waypoint.distance), TEAL, 57, HORIZONTAL_ALIGNMENT_RIGHT)
	if total:
		var edge = Vector2(47, 24 + height - 14)
		var span = width - 37
		var gap = 3.0 if total <= 24 else 0.0
		var pitch = (span + gap) / total
		field.draw_rect(Rect2(edge, Vector2(span, 3)), Color("#48555a"))
		if done > 0:
			field.draw_rect(Rect2(edge, Vector2(done * pitch - gap, 3)), TEAL)
		if not complete:
			field.draw_rect(Rect2(edge + Vector2(done * pitch, 0), Vector2(pitch - gap, 3)), GOLD)
		if gap:
			for i in range(1, total):
				field.draw_rect(Rect2(edge + Vector2(i * pitch - gap, 0), Vector2(gap, 3)), INK)

func _shortcuts() -> String:
	var shortcuts = PackedStringArray()
	if modules.inventory:
		shortcuts.append("I   Pack")
	if modules.journal:
		shortcuts.append("J   Journal")
	shortcuts.append("Esc   Menu")
	return "      ".join(shortcuts)

func _controls(w: float) -> void:
	if intro:
		var show_hints = not state.world.get("goals", {}).is_empty()
		_plate(field, Rect2(w - 305, 24, 277, 107 if show_hints else 84), PLATE)
		_text(field, bold, 15, Vector2(w - 288, 48), "WASD   Move       E   Interact", PAPER)
		var alternate = "Space   Attack" if modules.combat else "Mouse   Look"
		_text(field, face, 15, Vector2(w - 288, 71), "Shift   Sprint         " + alternate, PAPER)
		_text(field, face, 15, Vector2(w - 288, 94), _shortcuts(), ASH)
		if show_hints:
			_text(field, face, 15, Vector2(w - 288, 117), "G   Hide hints" if hints else "G   Show hints", ASH)
	else:
		var keys = _shortcuts()
		var width = face.get_string_size(keys, HORIZONTAL_ALIGNMENT_LEFT, -1, 14).x + 26
		_plate(field, Rect2(w - width - 28, 24, width, 33), PLATE)
		_text(field, face, 14, Vector2(w - width - 15, 46), keys, PAPER)

func _combat_status(w: float, h: float, center: Vector2) -> void:
	var d: Dictionary = state.data
	if ammo_text:
		_plate(field,Rect2(w-297,h-124,269,34),PLATE)
		_text(field,tracking,14,Vector2(w-281,h-101),ammo_text,TEAL,237,HORIZONTAL_ALIGNMENT_RIGHT)
	var health_color = RED if d.hp <= 30 else TEAL
	_plate(field, Rect2(28, h - 87, 263, 57), PLATE, 7)
	field.draw_rect(Rect2(46, h - 68, 19, 6), health_color)
	field.draw_rect(Rect2(52.5, h - 74.5, 6, 19), health_color)
	_text(field, bold, 20, Vector2(75, h - 57), str(d.hp), PAPER)
	var stats = "%d ARM" % state.armor_rating()
	if modules.progression:
		stats += "   /   %d XP" % d.xp
	_text(field, tracking, 13, Vector2(142, h - 59), stats, ASH, 136, HORIZONTAL_ALIGNMENT_RIGHT)
	for i in 10:
		var rect = Rect2(46 + i * 23, h - 46, 20, 6)
		field.draw_rect(rect, Color("#4a555a"))
		rect.size.x *= clampf((d.hp - i * 10) * 0.1, 0, 1)
		field.draw_rect(rect, health_color)
	var item: String = state.world.items.get(d.equipped.weapon, {}).get("name", "Unarmed")
	_plate(field, Rect2(w - 297, h - 87, 269, 57), PLATE, 7)
	_text(field, bold, 18, Vector2(w - 283, h - 62), item, PAPER, 238, HORIZONTAL_ALIGNMENT_RIGHT)
	_text(field, tracking, 13, Vector2(w - 283, h - 41), "%s     /     %d DMG" % ["MELEE" if d.equipped.weapon == "" or state.world.items.get(d.equipped.weapon,{}).get("weapon",{}).get("type")=="blade" else "RANGED", state.attack_damage()], GOLD, 238, HORIZONTAL_ALIGNMENT_RIGHT)
	for axis in [Vector2.LEFT, Vector2.UP, Vector2.RIGHT, Vector2.DOWN]:
		var a = center + axis * (6 + kick * 7)
		var b = a + axis * 4
		field.draw_line(a, b, SHADOW, 3.0, true)
		field.draw_line(a, b, TEAL if not target.is_empty() else PAPER, 1.3, true)
		if hit and kick > 0:
			var diagonal = axis.rotated(PI / 4)
			field.draw_line(center + diagonal * 9, center + diagonal * 17, Color(RED, kick), 2.5, true)

func _page_monitor(w:float,h:float)->void:
	if not page_status or w<600 or h<430:return
	var stats=page_status
	var start=Vector2(w-330,h-(244 if modules.combat else 126))
	_plate(field,Rect2(start,Vector2(302,96)),PLATE)
	_text(field,tracking,13,start+Vector2(17,23),"WORLD PAGES",TEAL)
	_text(field,bold,15,start+Vector2(147,23),"Cell  %d, %d"%[stats.cell_x,stats.cell_z],PAPER,136,HORIZONTAL_ALIGNMENT_RIGHT)
	var slots=int(stats.capacity)
	var stride=268.0/slots
	for i in slots:
		field.draw_rect(Rect2(start+Vector2(17+i*stride,34),Vector2(stride-1.2,5)),TEAL if i<stats.resident else Color("52656a"))
	_text(field,face,14,start+Vector2(17,61),"%d / %d cached    ·    %d active objects"%[stats.resident,slots,stats.pinned],PAPER)
	_text(field,face,14,start+Vector2(17,82),"%d reads    ·    %d hits    ·    %d evictions"%[stats.reads,stats.hits,stats.evictions],ASH,270)

func _texture_monitor(w:float,h:float)->void:
	if not texture_status or w<600 or h<430:return
	var s=texture_status
	var start=Vector2(w-330,h-(244 if modules.combat else 126)-(106 if page_status else 0))
	if start.y<65:return
	_plate(field,Rect2(start,Vector2(302,96)),PLATE)
	_text(field,tracking,13,start+Vector2(17,23),"TEXTURE ATLAS",TEAL)
	_text(field,bold,14,start+Vector2(112,23),"%.1f / %d KiB"%[s.resident_bytes/1024.0,s.budget_bytes/1024],PAPER,172,HORIZONTAL_ALIGNMENT_RIGHT)
	var bar=Rect2(start+Vector2(17,34),Vector2(268,5))
	field.draw_rect(bar,Color("52656a"))
	bar.size.x*=s.resident_bytes/float(s.budget_bytes)
	field.draw_rect(bar,GOLD if s.denied else TEAL)
	_text(field,face,14,start+Vector2(17,61),"%d layers    ·    %d bound    ·    %d waiting"%[s.resident,s.bound,s.pending],PAPER,271)
	var label="%d uploads    ·    %d evicted    ·    %d over cap"%[s.uploads,s.evictions,s.denied]
	_text(field,face,14,start+Vector2(17,82),s.last_error if s.errors else label,RED if s.errors else ASH,270)

# The one line a game script keeps on screen, above the health plate.
func _script_status(h: float) -> void:
	var line: String = state.data.get("script_status", "")
	if line == "": return
	var width = minf(field.size.x - 56, tracking.get_string_size(line, HORIZONTAL_ALIGNMENT_LEFT, -1, 14).x + 32)
	_plate(field, Rect2(28, h - 124, width, 30), PLATE)
	_text(field, tracking, 14, Vector2(44, h - 103), line, PAPER, width - 32)

func _field_draw() -> void:
	if state == null:
		return
	var w = field.size.x
	var h = field.size.y
	var center = field.size * 0.5
	_compass(w)
	_objective_plate(minf(392, w * 0.32))
	_controls(w)
	_script_status(h)
	_page_monitor(w,h)
	_texture_monitor(w,h)
	if modules.combat:
		_combat_status(w, h, center)
	elif modules.progression:
		_plate(field, Rect2(28, h - 68, 154, 38), PLATE)
		_text(field, tracking, 15, Vector2(46, h - 43), "%d XP" % state.data.xp, GOLD)
	elif target.get("ready", false):
		field.draw_arc(center, 9, 0, TAU, 32, SHADOW, 3.5, true)
		field.draw_arc(center, 9, 0, TAU, 32, TEAL, 1.7, true)
	field.draw_circle(center, 3.2, SHADOW)
	field.draw_circle(center, 2.1, PAPER)
	if target.is_empty():
		return
	var command_text = target.verb if target.ready else "%d m" % ceili(target.distance)
	var action = ("[SPACE] " if target.enemy else "[E] ") if target.ready else ""
	var label = action + command_text + "   /   " + target.name
	var bar_width = minf(w * 0.65, bold.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, 17).x + 36)
	var pos = Vector2(center.x - bar_width / 2, center.y + 58)
	_plate(field, Rect2(pos, Vector2(bar_width, 42)), PLATE)
	var color: Color = RED if target.enemy else (GOLD if target.ready else PAPER)
	_text(field, bold, 17, pos + Vector2(10, 27), label, color, bar_width - 20, HORIZONTAL_ALIGNMENT_CENTER)
	if target.enemy:
		field.draw_rect(Rect2(pos.x + 6, pos.y + 40, (bar_width - 12) * float(target.hp) / target.maximum, 4), RED)

func _overlay_draw() -> void:
	var h = strip.size.y
	var w = strip.size.x
	if flash > 0:
		strip.draw_rect(Rect2(Vector2.ZERO, strip.size), Color(0.8, 0.033, 0.02, flash * 0.19))
		_text(strip, bold, 24, Vector2(0, h / 2 - 64), "-%d" % hit_amount, RED, w, HORIZONTAL_ALIGNMENT_CENTER)
	if ttl > 0:
		var width = minf(w * 0.75, bold.get_string_size(message, HORIZONTAL_ALIGNMENT_LEFT, -1, 17).x + 48)
		var height = ceilf(bold.get_multiline_string_size(message, HORIZONTAL_ALIGNMENT_CENTER, width - 28, 17, 4).y) + 21
		var origin = Vector2((w - width) / 2, h - 176 - height if _menu == "" else 21.0)
		_plate(strip, Rect2(origin, Vector2(width, height)), INK)
		strip.draw_multiline_string(bold, origin + Vector2(14, 27), message, HORIZONTAL_ALIGNMENT_CENTER, width - 28, 17, 4, GOLD)


func _box(tint: Color, border: Color, x: int = 16, y: int = 11) -> StyleBoxFlat:
	var style = StyleBoxFlat.new()
	style.bg_color = tint
	style.border_color = border
	style.border_width_left = 3
	style.set_corner_radius_all(3)
	style.content_margin_left = x
	style.content_margin_right = x
	style.content_margin_top = y
	style.content_margin_bottom = y
	return style

func _label(line: String, size: int, color: Color, font: Font = null) -> Label:
	var l = Label.new()
	l.text = line
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.add_theme_font_override("font", font if font else face)
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	_rows.add_child(l)
	return l

func _button(line: String, action: String, param = null, locked: bool = false) -> Button:
	var btn = Button.new()
	btn.text = line
	btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
	btn.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	btn.add_theme_font_size_override("font_size", 17)
	btn.add_theme_color_override("font_color", PAPER)
	btn.add_theme_color_override("font_focus_color", GOLD)
	btn.add_theme_color_override("font_disabled_color", ASH)
	btn.add_theme_color_override("font_hover_color", GOLD)
	btn.add_theme_stylebox_override("normal", _box(Color("#21333e"), Color("#557175")))
	btn.add_theme_stylebox_override("disabled", _box(Color("#192832"), Color("#344852")))
	btn.add_theme_stylebox_override("hover", _box(Color("#2f4550"), GOLD))
	btn.add_theme_stylebox_override("pressed", _box(Color("#374b53"), TEAL))
	btn.add_theme_stylebox_override("focus", _box(Color("#ffcb7710"), GOLD))
	btn.disabled = locked
	btn.focus_mode = Control.FOCUS_NONE if locked else Control.FOCUS_ALL
	btn.mouse_default_cursor_shape = Control.CURSOR_ARROW if locked else Control.CURSOR_POINTING_HAND
	btn.pressed.connect(_send.bind(action, param))
	_rows.add_child(btn)
	if _first == null and not locked:
		_first = btn
	return btn

func _send(action: String, parameter) -> void:
	command.emit(action, parameter)

func _goals(s) -> int:
	# The general-purpose objective list is available even without a journal.
	var count := 0
	for id in s.world.get("goals", {}):
		var goal = s.world.goals[id]
		var progress = int(s.data.goals.get(id, 0))
		var finished = progress == goal.steps.size()
		if not finished and not s.meets(goal.get("requires", {})):
			continue
		if count == 0:
			_label("OBJECTIVES", 15, GOLD, tracking)
		count += 1
		var tag = "Complete" if finished else ("Tracking" if id == goal_id else "Track")
		var line = "%s    ·    %s     /     %d of %d" % [tag, goal.name, progress, goal.steps.size()]
		if not finished and goal.has("timer"): line += "    ·    " + Deadlines.label(s,id)
		if not finished and hints:
			var step = next_step(s,id,progress)
			if not step.is_empty(): line += "\n" + step.label
		_button(line, "goal", id, finished)
		if hints and goal.get("description", "") != "":
			_label(goal.description, 16, ASH)
	return count

func _help(w: Dictionary) -> void:
	var move = "WASD   Move      /      Shift   Sprint      /      Mouse   Look"
	var controls = PackedStringArray()
	if modules.combat:
		controls.append("E or right click   Interact")
		controls.append("Space or left click   Attack")
	else:
		controls.append("E or click   Interact")
	if modules.inventory:
		controls.append("I   Pack")
	if modules.journal:
		controls.append("J   Journal")
	var lines = PackedStringArray([move, "      /      ".join(controls), "Arrows   Walk and turn      /      Page Up or Down   Look"])
	if not w.dialogue.is_empty():
		lines.append("1–9   Dialogue      /      Up, Down and Enter   Select")
	_label("\n".join(lines), 17, PAPER)
	if hints and not w.get("goals", {}).is_empty():
		_label("Follow the teal diamond to your target or the next open route. An arrow shows which way to turn.", 15, ASH)
	elif modules.combat:
		_label("Compass     People in teal, routes in gold, pickups in white and enemies in red.", 15, ASH)

func _pack(s) -> void:
	var d = s.data
	var summary = PackedStringArray([zone.to_upper()])
	if modules.combat:
		summary.append("%d HP" % d.hp)
	if modules.progression:
		summary.append("%d XP" % d.xp)
	_label("     /     ".join(summary), 15, TEAL, tracking)
	_label("Pack", 33, PAPER, bold)
	if modules.progression:
		var skills = "Speech   %d        Repair   %d" % [s.skill("speech"), s.skill("repair")]
		if modules.combat:
			skills += "        Combat   %d" % s.skill("combat")
		_label(skills, 18, GOLD)
	if modules.combat:
		_label("Damage    %d        Armor    %d" % [s.attack_damage(), s.armor_rating()], 16, ASH)
	if d.inventory.is_empty():
		_label("Nothing in your pack yet.", 17, PAPER)
	for id in d.inventory:
		var item = s.world.items[id]
		var line = "%s    ×%d" % [item.name, d.inventory[id]]
		if modules.combat:
			var tag = item.kind.capitalize()
			match item.kind:
				"weapon", "armor":
					tag = "Unequip" if d.equipped[item.kind] == id else "Equip"
					tag += "    /    %d %s" % [item.get("value", 10 if item.kind == "weapon" else 0), "damage" if item.kind == "weapon" else "armor"]
				"heal": tag = "Use    /    +%d HP" % item.get("value", 25)
			line += "      ·      " + tag
		if item.get("description", "") != "":
			line += "\n" + item.description
		_button(line, "use", id, not modules.combat or item.kind not in ["weapon", "armor", "heal"])
	_button("[I]    Close pack", "close")

func menu(kind: String, s, note: String, speaker: String, current: String) -> void:
	_menu = kind
	speech_meter=null
	choice_indices.clear()
	field.visible = kind == ""
	pop.visible = kind != ""
	_first = null
	for node in pop.get_children():
		pop.remove_child(node)
		node.queue_free()
	if kind == "":
		return
	var lower = kind in ["dialogue", "note"]
	var veil = ColorRect.new()
	pop.add_child(veil)
	veil.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	veil.color = Color("#08111b24") if lower else Color("#08111b99")
	var box = PanelContainer.new()
	pop.add_child(box)
	box.add_theme_stylebox_override("panel", _box(Color("#101d27f5"), GOLD, 27, 23))
	if lower:
		box.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
		var span = minf(pop.size.x * 0.46, 470)
		box.offset_left = -span
		box.offset_right = span
		box.offset_top = -pop.size.y * 0.53
		box.offset_bottom = -28
	else:
		box.set_anchors_preset(Control.PRESET_CENTER)
		var wide = minf(322, pop.size.x * 0.43)
		var tall = minf(362, pop.size.y * 0.44)
		box.offset_left = -wide
		box.offset_right = wide
		box.offset_top = -tall
		box.offset_bottom = tall
	_scroll = ScrollContainer.new()
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.follow_focus = true
	box.add_child(_scroll)
	_rows = VBoxContainer.new()
	_rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_rows.add_theme_constant_override("separation", 11)
	_scroll.add_child(_rows)
	var d: Dictionary = s.data
	var w: Dictionary = s.world
	match kind:
		"exchange":
			var source = w[station.table][station.id]
			var key = station.table+"."+station.id
			_label("TRADE   /   CRAFT",15,TEAL,tracking)
			_label(source.name,30,PAPER,bold)
			if source.get("text","") != "": _label(source.text,17,ASH)
			var currency = w.exchange.get("currency","")
			if currency and not w.exchange.stations[key].get("offers",{}).is_empty():
				_label("%s     ·     You   %d     /     Station   %d" % [w.items[currency].name,d.inventory.get(currency,0),d.markets[key].till],18,GOLD,bold)
			deals = Exchange.rows(s,station.table,station.id)
			for i in deals.size():
				var row = deals[i]
				var line = ("[%d]    "%(i+1) if i<9 else "") + row.label
				if row.reason: line += "\n" + row.reason
				_button(line,"deal",row.action,row.reason!="")
			var bag = PackedStringArray()
			for id in d.inventory:
				if id != currency: bag.append("%s  ×%d" % [w.items[id].name,d.inventory[id]])
			if not bag.is_empty(): _label("Held     /     " + "    ·    ".join(bag),17,TEAL)
			_button("[Esc]    Leave","close")
		"slots":
			_label("SAVED GAMES",15,TEAL,tracking)
			_label(w.title,30,PAPER,bold)
			_button("[Esc]    Back","return_slots")
			var mode=""
			for i in slot_rows.size():
				var row=slot_rows[i]
				var heading="AUTOMATIC   /   MOST RECENT FIRST" if row.auto else "NAMED SLOTS"
				if mode!=heading:
					mode=heading
					_label(mode,14,GOLD,tracking)
				_label(row.label,19,PAPER,bold)
				_label(row.summary,15,ASH)
				if row.valid: _button("Load   ·   "+row.label,"restore_named",i)
				if allow_write and not row.auto and row.get("writable",true):
					_button(("Replace   ·   " if row.valid else "Save   ·   ")+row.label,"save_named",i)
				if row.backup: _button("Recover   ·   "+row.previous,"restore_previous",i)
		"build":
			_build_options(s)
		"dialogue":
			var branch: Dictionary = Locales.resolve(w,d.talk,s,language)
			var voice: String = branch.get("speaker", speaker)
			var person: Dictionary = w.actors.get(voice, w.props.get(voice, {}))
			var role: String = person.get("role", "")
			var attribution: String = branch.get("display_name",person.get("name", zone))
			if role != "":
				attribution += "     /     " + role
			_label(attribution.to_upper(), 16, GOLD, tracking)
			_label(branch.text, 22, PAPER)
			if person.has("voice") or branch.has("profile"):
				speech_meter=ProgressBar.new()
				speech_meter.custom_minimum_size.y=4
				speech_meter.show_percentage=false
				speech_meter.max_value=1
				speech_meter.step=0.001
				speech_meter.visible=false
				var track=StyleBoxFlat.new()
				track.bg_color=Color("263f45")
				var fill=StyleBoxFlat.new()
				fill.bg_color=TEAL
				speech_meter.add_theme_stylebox_override("background",track)
				speech_meter.add_theme_stylebox_override("fill",fill)
				_rows.add_child(speech_meter)
			var i = 0
			for choice in branch.choices:
				var req: Dictionary = choice.get("requires", {})
				# Plot conditions hide future branches. Ability gates stay visible.
				if not s.meets({"quests": req.get("quests", {}), "flags": req.get("flags", {})}):
					i += 1
					continue
				var reason = s.explain(req)
				choice_indices.append(i)
				var k = choice_indices.size()
				var code = "[%d]    " % k if k <= 9 else "  •    "
				var label = code + choice.label
				if reason != "":
					label += "    ·    Locked    /    " + reason
				_button(label, "choose", i, reason != "")
				i += 1
			if not station.is_empty() : _button("[T]    Trade or craft","trade")
			_button("[Esc]    Leave", "close")
		"note":
			_label(w.props.get(speaker, {}).get("name", "Record").to_upper(), 16, GOLD, tracking)
			_label(note, 22, PAPER)
			_button("[Esc]    Close", "close")
		"pack":
			_pack(s)
		"journal":
			_label(zone.to_upper(), 15, TEAL, tracking)
			_label("Journal", 33, PAPER, bold)
			if w.zones[d.zone].get("description", "") != "":
				_label(w.zones[d.zone].description, 18, PAPER)
			if _goals(s) == 0 and d.quests.is_empty():
				_label("No active assignments. Talk to people and examine the area.", 16, ASH)
			for id in d.quests:
				var q: Dictionary = w.quests[id]
				var stage = d.quests[id]
				var resolved = stage in q.end
				var tag := "Complete" if resolved else ("Tracking" if current == id and goal_id == "" else "Track")
				_button("%s     /     %s\n%s" % [tag, q.name, q.stages[stage]], "track", id, resolved)
				if q.get("description", "") != "" and q.description != q.stages[stage]:
					_label(q.description, 16, ASH)
			if modules.progression and not d.rep.is_empty():
				_label("STANDING", 15, GOLD, tracking)
				for id in d.rep:
					_label("%s    %d" % [w.factions[id].name, d.rep[id]], 17, PAPER)
			for line in Diplomacy.lines(w,d): _label(line,17,TEAL)
			if d.has("memories"):
				_label("RELATIONSHIPS",15,GOLD,tracking)
				for actor in d.memories: _label(Residents.summary(s,actor),17,PAPER)
			_button("[J]    Close journal", "close")
		"death":
			_label("SIGNAL LOST", 16, RED, tracking)
			_label("You fell in " + zone, 32, PAPER, bold)
			if not s.scripts.reports.is_empty():
				_label("SCRIPT ERRORS", 15, RED, tracking)
				for list in s.scripts.reports.values():
					for line in list: _label(line, 15, PAPER)
			if Saves.enabled(w): _button("Named saves and autosaves","slots")
			_button("[F9]    Load saved game", "load")
			if FileAccess.file_exists("user://grove_slot.json.bak"):
				_button("Load previous save", "backup")
			_button("Start again", "restart")
		"pause":
			_label(zone.to_upper() + "     /     PAUSED", 15, TEAL, tracking)
			_label(w.title, 33, PAPER, bold)
			if not s.scripts.reports.is_empty():
				_label("SCRIPT ERRORS", 15, RED, tracking)
				for list in s.scripts.reports.values():
					for line in list: _label(line, 15, PAPER)
			if d.has("build") and d.build.id!="": _label(builds.summary(s),17,GOLD)
			if s.data.has("ammo"): _label("R    Reload equipped weapon",16,TEAL)
			_help(w)
			_button("[Esc]    Resume", "close")
			if languages.size()>1: _button("Dialogue language     /     "+language+"    ›","language")
			if not w.get("goals", {}).is_empty():
				_button("[G]    Hide objective hints" if hints else "[G]    Show objective hints", "hints")
			_button("[F5]    Save game", "save")
			if Saves.enabled(w): _button("Named saves and autosaves","slots")
			_button("[F9]    Load saved game", "load")
			if FileAccess.file_exists("user://grove_slot.json.bak"):
				_button("Load previous save", "backup")
			_button("Quit game", "quit")
			_goals(s)
	if _first:
		_first.grab_focus()
	if get_tree().process_frame.is_connected(_shrink): get_tree().process_frame.disconnect(_shrink)
	get_tree().process_frame.connect(_shrink.bind(weakref(box),weakref(_rows),lower),CONNECT_ONE_SHOT)

func _shrink(container:WeakRef, rows_ref:WeakRef, lower:bool) -> void:
	# Short replies leave the speaker visible. Longer conversations scroll.
	var box=container.get_ref()
	var rows=rows_ref.get_ref()
	if is_instance_valid(box) and box.is_inside_tree() and rows == _rows:
		if lower:
			box.offset_top = -minf(pop.size.y * 0.53, rows.get_combined_minimum_size().y + 79.0)
		else:
			var delta = minf(minf(362, pop.size.y * 0.44), rows.get_combined_minimum_size().y * 0.5 + 26)
			box.offset_top = -delta
			box.offset_bottom = delta


func line_progress(seconds:float,length:float):
	if is_instance_valid(speech_meter) and length>0:
		speech_meter.visible=true
		speech_meter.value=clampf(seconds/length,0,1)

func _build_options(s):
	var w:Dictionary=s.world
	_label(w.title.to_upper(),15,TEAL,tracking)
	if custom_profile=="":
		_label("Choose a build",31,PAPER,bold)
		_label("Use a preset or adjust its starting points. Your choice stays with this save.",16,ASH)
		var i=0
		for id in builds.ids(w):
			i+=1
			var prefix="[%d]    "%i if i<=9 else ""
			_button(prefix+w.builds.profiles[id].name+"\n"+builds.describe(w,id),"build",id)
			_button("Adjust points   /   "+w.builds.profiles[id].name,"custom",id)
		if Saves.enabled(w): _button("Named saves and autosaves","slots")
		_button("[F9]    Load saved game","load")
		_button("Quit game","quit")
		return
	var left=int(w.builds.budget)
	for key in custom_points: left-=int(custom_points[key])
	_label(w.builds.profiles[custom_profile].name,31,PAPER,bold)
	_label("%d points left   /   %d total"%[left,w.builds.budget],17,GOLD)
	_label("Adjust your starting bonuses. This build keeps its level perks.",16,ASH)
	for key in ["speech","repair","combat"]:
		var n=int(custom_points.get(key,0))
		var row=HBoxContainer.new()
		_rows.add_child(row)
		var title=_label("%s     +%d"%[key.capitalize(),n],19,PAPER,bold)
		title.reparent(row)
		title.size_flags_horizontal=Control.SIZE_EXPAND_FILL
		for delta in [-1,1]:
			var b=_button("−" if delta<0 else "+","point",[key,delta],left<=0 if delta>0 else n<=0)
			b.alignment=HORIZONTAL_ALIGNMENT_CENTER
			b.custom_minimum_size=Vector2(72,42)
			b.reparent(row)
	_button("Begin with these points","begin",custom_profile,left!=0)
	_button("Back to builds","custom","")
