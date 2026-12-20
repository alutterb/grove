@tool
extends RefCounted
const Saves = preload("res://runtime/saves.gd")

static func parse(c, s: String) -> bool:
	if "save" not in s.to_lower(): return false
	if c._match("(?:clear|reset|remove) (?:the )?save settings",s):
		c._project({"saves":null})
		c.draft.erase("saves")
		return true
	var cfg = Saves.config(c.draft)
	var named = c._match("(?:name|rename|label) (?:manual )?save slot ([0-9]{1,3}) (?:as |to )?(.+)", s)
	var add = c._match("(?:add|create) (?:a )?(?:manual )?save slot (?:named |called )?(.+)", s)
	var keep = c._match("(?:keep|rotate) ([0-9]{1,3}) (?:rotating )?auto[ -]?saves?", s)
	var interval = c._match("(?:auto[ -]?save|save automatically) every ([0-9]{1,6}) (seconds?|minutes?)", s)
	if named or add:
		var index = int(named.get_string(1))-1 if named else cfg.slots.size()
		if index < 0 or index > cfg.slots.size() or index >= Saves.MAX_SLOTS:
			c._fail("Number up to six manual saves consecutively starting at 1.")
			return true
		var label = c._text(named.get_string(2) if named else add.get_string(1))
		if index == cfg.slots.size(): cfg.slots.append(label)
		else: cfg.slots[index] = label
	elif keep:
		cfg.autosaves = int(keep.get_string(1))
		if cfg.autosaves == 0:
			cfg.interval = 0
			cfg.travel = false
		elif not cfg.interval and not cfg.travel: cfg.interval = 120
	elif interval:
		cfg.interval = int(interval.get_string(1)) * (60 if interval.get_string(2).to_lower().begins_with("min") else 1)
		if not cfg.interval: c._fail("Use Disable timed autosaves to stop the timer.")
		if not cfg.autosaves: cfg.autosaves = 3
	elif c._match("(?:enable )?(?:auto[ -]?save|save automatically)s? (?:on|after) travel",s):
		cfg.travel = true
		if not cfg.autosaves: cfg.autosaves = 3
	elif c._match("(?:disable|stop) auto[ -]?saves? (?:on|after) travel",s):
		cfg.travel = false
	elif c._match("(?:disable|stop) timed auto[ -]?saves?",s):
		cfg.interval = 0
	elif c._match("(?:disable|stop) auto[ -]?saves?",s):
		cfg.interval = 0
		cfg.travel = false
		cfg.autosaves = 0
	else:
		return false
	var errors = []
	Saves.validate({"saves":cfg}, errors)
	if errors: c._fail(errors[0])
	else: c._project({"saves":cfg})
	return true
