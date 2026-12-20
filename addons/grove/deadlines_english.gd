@tool
extends RefCounted
const Deadlines = preload("res://runtime/deadlines.gd")

static func _edit(c, name: String, key: String, value: Variant) -> void:
	var ref = c._find(["goals"], name)
	if ref.is_empty():
		return
	var clock = c._get_record(ref).get("timer", {}).duplicate(true)
	if key != "seconds" and clock.is_empty():
		c._fail("Give this objective a deadline first.")
		return
	if value == null:
		clock.erase(key)
	else:
		clock[key] = value
	var error = Deadlines.validate(clock)
	if not error.is_empty():
		c._fail(error)
		return
	c._patch(ref, {"timer":clock})

static func parse(c, s: String) -> bool:
	var m = c._match("give (.+?) a (?:deadline|time limit) of (" + c.NUMBER + ") ?(" + c.SECONDS + "|minutes?|mins?)", s)
	if not m:
		m = c._match("(?:set|change) (?:the )?(?:deadline|time limit) (?:for|of) (.+?) to (" + c.NUMBER + ") ?(" + c.SECONDS + "|minutes?|mins?)", s)
	if m:
		var scale = 60 if m.get_string(3).to_lower().begins_with("m") else 1
		_edit(c, m.get_string(1), "seconds", float(m.get_string(2)) * scale)
		return true
	m = c._match("(?:remove|clear) (?:the )?(?:deadline|time limit) (?:from|for) (.+)", s)
	if m:
		c._patch(c._find(["goals"], m.get_string(1)), {"timer":null})
		return true
	# Preserve existing spawn and simulation instructions.
	if c._match("start (?:the )?(?:clock|day|simulation) at " + c.TIME, s):
		return false
	m = c._match("(start|pause|suspend|resume|restart|fail) (.+?) (?:at|by using|when using) (.+)", s)
	if m and not m.get_string(3).begins_with("("):
		var action = m.get_string(1).to_lower()
		_edit(c, m.get_string(2), "pause" if action == "suspend" else action, c._id("props", m.get_string(3)))
		return true
	m = c._match("when (.+?) (fails|expires|restarts),? (?:then )?(.+)", s)
	if m:
		var key = "retry" if m.get_string(2).to_lower() == "restarts" else "failure"
		_edit(c, m.get_string(1), key, c._clauses(m.get_string(3), true))
		return true
	m = c._match("(?:remove|clear) (?:the )?(start|pause|resume|restart|fail) control (?:for|from) (.+)", s)
	if m:
		_edit(c, m.get_string(2), m.get_string(1).to_lower(), null)
		return true
	m = c._match("clear (?:the )?(failure|restart) effects (?:for|of|on) (.+)", s)
	if m:
		_edit(c, m.get_string(2), "retry" if m.get_string(1).to_lower() == "restart" else "failure", null)
		return true
	return false
