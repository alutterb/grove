@tool
extends RefCounted

## Offline, deterministic authoring for Grove. The calling editor still applies its
## permission, scope and whole-graph checks before committing any transaction.
static func plan(text: String, w: Dictionary, scope: Dictionary = {}) -> Dictionary:
	var origins=[]
	var expanded=preload("res://addons/grove/series.gd").expand(text,origins)
	if expanded.has("error"):return expanded
	var result=Compiler.new().run(expanded.text,w,scope)
	if origins and result.has("error"):
		var m=RegEx.create_from_string("^Line ([0-9]+)").search(result.error)
		if m and int(m.get_string(1))<=origins.size():
			result.error=origins[int(m.get_string(1))-1]+result.error.substr(m.get_end())
	return result


class Compiler:
	const Store = preload("res://addons/grove/workspace.gd")
	const Rooms = preload("res://addons/grove/room_design.gd")
	const Travel = preload("res://addons/grove/travel_english.gd")
	const Walkable = preload("res://addons/grove/level_english.gd")
	const FEATURES = [
		preload("res://addons/grove/coating_english.gd"),
		preload("res://addons/grove/assembly_english.gd"),
		preload("res://addons/grove/atelier_english.gd"),
		preload("res://addons/grove/texture_english.gd"),
		preload("res://addons/grove/partition_english.gd"),
		preload("res://addons/grove/budget_english.gd"),
		preload("res://addons/grove/lod_english.gd"),
		preload("res://addons/grove/terrain_english.gd"),
		preload("res://addons/grove/architecture_english.gd"),
		preload("res://addons/grove/exchange_english.gd"),
		preload("res://addons/grove/diplomacy_english.gd"),
		preload("res://addons/grove/deadlines_english.gd"),
		preload("res://addons/grove/residents_english.gd"),
		preload("res://addons/grove/lore_english.gd"),
		preload("res://addons/grove/memory_english.gd"),
		preload("res://addons/grove/component_english.gd"),
		preload("res://addons/grove/saves_english.gd"),
		preload("res://addons/grove/locale_english.gd"),
		preload("res://addons/grove/forge_english.gd"),
		preload("res://addons/grove/finish_english.gd"),
		preload("res://addons/grove/expression_english.gd"),
		preload("res://addons/grove/rig_english.gd"),
		preload("res://addons/grove/speech_english.gd"),
		preload("res://addons/grove/builds_english.gd"),
		preload("res://addons/grove/tactics_english.gd")
	]
	const Settings = preload("res://runtime/settings.gd")
	const Goals = preload("res://runtime/goals.gd")
	const Modules = preload("res://runtime/modules.gd")
	const TABLES = ["actors", "props", "enemies", "zones", "quests", "items", "factions", "dialogue", "goals"]
	const EVENTS = {
		"interact with":"interact", "use":"interact", "activate":"interact", "inspect":"interact",
		"enter":"enter", "visit":"enter", "talk to":"talk", "speak to":"talk", "speak with":"talk",
		"collect":"collect", "pick up":"collect", "defeat":"defeat"
	}
	const VERBS = {"interact":"Use", "enter":"Enter", "talk":"Talk to", "collect":"Collect", "defeat":"Defeat"}
	const SPATIAL = ["actors", "props", "enemies"]
	const SPEAKERS = ["actors", "props"]
	const KINDS = ["box", "crate", "rock", "tree", "lantern", "tower", "portal", "house", "fence", "sign", "console", "pickup", "sphere", "barrel", "bridge", "antenna", "cactus", "wall"]
	const SKILLS = ["combat", "speech", "repair"]
	const FINISHES = ["plain", "wood", "stone", "brick", "metal", "rust", "cloth", "marble", "moss"]
	const FINISH_ALIASES = {"rusty metal":"rust", "rusty":"rust", "rusted metal":"rust", "brushed metal":"metal", "steel":"metal", "metallic":"metal", "wooden":"wood", "wood grain":"wood", "fabric":"cloth", "mossy":"moss", "none":"plain"}
	const SIZES = {"tiny":0.4, "small":0.7, "big":1.4, "large":1.4, "tall":1.4, "huge":2.0}
	const COLORS = {
		"red":"#cd4135", "orange":"#eb8438", "gold":"#e9b658", "golden":"#e9b658",
		"yellow":"#ffd656", "green":"#509759", "teal":"#238f88", "turquoise":"#40c3ab",
		"cyan":"#41c8ec", "blue":"#3077cc", "navy":"#23355f", "purple":"#8644c9",
		"pink":"#ed70aa", "white":"#f4f2ed", "gray":"#91979d", "grey":"#91979d",
		"black":"#1a1e29", "brown":"#895332", "silver":"#b1becb", "amber":"#e5983d"
	}
	const NUMBER = "[+-]?(?:[0-9]+(?:\\.[0-9]+)?|\\.[0-9]+)"
	const COORDS = "\\(\\s*(" + NUMBER + ")\\s*,\\s*(" + NUMBER + ")\\s*\\)"
	const ADD = "(?:add|create|place|build|put|spawn) (?:(?:a|an|the|some) )?(?:new )?"
	const NAMED = "(?:(?:named|called) )?"
	const ID = "[a-z][a-z0-9_]{0,47}"

	var single_object := false
	var draft: Dictionary
	var here: Dictionary
	var zone: String
	var batches: Array = []
	var issue: String = ""
	var rx: Dictionary = {}

	func run(text: String, original: Dictionary, scope: Dictionary) -> Dictionary:
		single_object = scope.get("single_object",false)
		if text.length() > 131072:
			return {"error":"Split this request into smaller batches."}
		for table in TABLES:
			if table == "goals" and not original.has(table):
				continue
			if not original.get(table) is Dictionary:
				return {"error":"Missing world table " + table + "."}
		if not original.get("modules", {}) is Dictionary:
			return {"error":"Expected a map of modules."}
		draft = original.duplicate(true)
		# Older worlds gain this table on their first goal edit only.
		if not draft.has("goals"):
			draft.goals = {}
		zone = draft.get("start", "")
		here = {}
		if scope.get("table", "") in TABLES and draft[scope.table].has(scope.get("id", "")):
			here = {"table":scope.table, "id":scope.id}
			if here.table == "zones":
				zone = here.id
			elif here.table in SPATIAL:
				zone = _get_record(here).zone
		var number = 0
		for raw in text.split("\n"):
			number += 1
			var s = raw.strip_edges()
			if s.is_empty() or s.begins_with("#") or s.begins_with("//"):
				continue
			if s.length() > 8192:
				return {"error":"Line %s is longer than 8,192 characters." % number}
			s = s.replace("“", '"').replace("”", '"').trim_suffix(".").strip_edges()
			for initial in ["please ", "can you ", "could you ", "please ", "- "]:
				if s.to_lower().begins_with(initial):
					s = s.substr(initial.length()).strip_edges()
			_line(s)
			if batches.size()>2048:
				_fail("Split the request into batches of at most 2,048 edits.")
			if not issue.is_empty():
				return {"error":"Line %d · %s" % [number, issue]}
		if batches.is_empty():
			return {"error":"Describe an edit, for example, Add a red lantern at (2, 1)."}
		# A quest can be drafted on its own. Explicit stages in the same request
		# always take precedence over this provisional stage.
		for op in batches:
			if op.op == "put" and op.table == "quests" and draft.quests.has(op.id) and draft.quests[op.id].stages.is_empty():
				op.value.stages = {"active":op.value.name}
		return {"ops":batches}

	func _regex(expr: String) -> RegEx:
		if not rx.has(expr):
			var compiled = RegEx.new()
			if compiled.compile("(?i)" + expr) != OK:
				_fail("The authoring grammar needs repair.")
			rx[expr] = compiled
		return rx[expr]

	func _match(expr: String, value: String) -> RegExMatch:
		return _regex("^(?:" + expr + ")$").search(value)

	func _fail(message: String):
		if issue.is_empty():
			issue = message

	func _text(value: String) -> String:
		var s = value.strip_edges()
		if s.begins_with('"') and s.ends_with('"') and s.length() >= 2:
			s = s.substr(1, s.length() - 2)
		if s.is_empty():
			_fail("Supply nonempty text.")
		return s

	func _key(value: String) -> String:
		var key = _regex("[^a-z0-9]+").sub(value.to_lower(), "_", true).trim_prefix("_").trim_suffix("_")
		if not _match(ID, key):
			_fail("Use an ID such as relay_09, beginning with a letter, up to 48 characters. Append [relay_09] after a display name.")
			return ""
		return key

	func _name(value: String) -> Dictionary:
		var m = _match("(.+?)\\s+\\[(" + ID + ")\\]", value.strip_edges())
		var title = _text(m.get_string(1) if m else value)
		if not m and (title.contains("[") or title.contains("]")):
			_fail("Use an ID such as [relay_09] after the name.")
		var key = m.get_string(2).to_lower() if m else _key(title)
		return {"id":key, "name":title}

	func _get_record(ref: Dictionary) -> Dictionary:
		if ref.is_empty():
			return {}
		return draft[ref.table].get(ref.id, {})

	func _find(tables: Array, label: String) -> Dictionary:
		var what = label.strip_edges()
		var path = _match("([a-z]+)\\.(" + ID + ")",what.to_lower())
		if path and path.get_string(1) in TABLES:
			var table = path.get_string(1)
			var id = path.get_string(2)
			if table in tables and draft[table].has(id):
				return {"table":table,"id":id}
			_fail("Unknown or incompatible reference “%s”." % what)
			return {}
		if what.to_lower() in ["it", "this", "them", "him", "her", "the selection", "this object", "the selected object", "the selected actor", "this actor", "the selected npc"]:
			if not here.is_empty() and here.table in tables:
				return here
			_fail("Select a suitable record first or name it explicitly.")
			return {}
		var explicit_id = what.begins_with("[") and what.ends_with("]")
		var key = _text(what).to_lower()
		if explicit_id:
			key = key.substr(1, key.length() - 2)
		var candidates = [key]
		if key.begins_with("the ") and not explicit_id:
			candidates.append(key.substr(4))
		for candidate in candidates:
			var found: Array = []
			for table in tables:
				for id in draft[table]:
					var n = str(draft[table][id].get("name", "")).to_lower()
					if id == candidate or (not explicit_id and n == candidate):
						found.append({"table":table, "id":id})
			if found.size() == 1:
				return found[0]
			if found.size() > 1:
				_fail("Several records match “%s”. Use the exact path, such as %s.%s." % [what,found[0].table,found[0].id])
				return {}
		# A phrase after a pronoun can be the tail of an unsupported request.
		# Keep real name matches above, but don't suggest creating that phrase.
		if here and _match("(?:it|them|him|her) .+",what):
			_fail("Grove couldn't match this line to an offline command.")
		else:
			_fail("Unknown reference “%s”. Create it first or check the name." % what)
		return {}

	func _id(table: String, label: String) -> String:
		return _find([table], label).get("id", "")

	func _put(table: String, id: String, fields: Dictionary):
		if not issue.is_empty():
			return
		if draft[table].has(id):
			_fail("The ID “%s” already exists in %s. Provide a different name or append [another_id]." % [id, table])
			return
		draft[table][id] = fields.duplicate(true)
		batches.append({"op":"put", "table":table, "id":id, "value":fields})
		here = {"table":table, "id":id}

	func _patch(ref: Dictionary, fields: Dictionary):
		if not issue.is_empty() or ref.is_empty():
			return
		var record = _get_record(ref)
		if ref.table=="props":
			for child in Store.RoomGroup.children(draft,ref.id,fields):
				draft.props[child.id].merge(child.value,true)
		Store.merge_record(record,ref.table,fields)
		batches.append({"op":"patch", "table":ref.table, "id":ref.id, "value":fields})
		here = ref

	func _project(fields: Dictionary):
		if not issue.is_empty():
			return
		draft.merge(fields.duplicate(true), true)
		for key in ["spawn_elevation","simulation","builds","localization","saves","lore","memory","components","bindings","exchange","diplomacy","partition","textures"]:
			if fields.has(key) and fields[key]==null: draft.erase(key)
		batches.append({"op":"project","value":fields})

	func _speech_literal(s:String)->bool:
		var m = _match('(?:make (.+?) say|give (.+?) (?:the |a )?(?:dialogue|line)(?: of dialogue)?|(.+?) says) (".+")', s)
		if m:
			var label = m.get_string(1) + m.get_string(2) + m.get_string(3)
			var speaker = _find(SPEAKERS, label)
			if not speaker.is_empty():
				var text = _text(m.get_string(4))
				var existing = _get_record(speaker).get("dialogue","")
				if existing:
					_patch(_find(["dialogue"], existing), {"text":text})
				else:
					_make_line(_key(speaker.id.left(42) + "_intro"), speaker, text)
				here = speaker
			return true
		return false

	func _line(s: String):
		# Action words such as “reach for” inside a spoken line are dialogue.
		if s.ends_with('"') and _speech_literal(s): return
		if Travel.spawn(self,s):return
		if Rooms.parse(self,s):return
		if Walkable.parse(self,s):return
		var raised=_match("((?:start|spawn|add|create|place|build|put|move|position) .+?) at elevation ("+NUMBER+")"+LENGTH,s)
		if raised:
			var base=raised.get_string(1)
			var y=float(raised.get_string(2))
			if _match("(?:start|spawn)(?: the player)? in .+? at "+COORDS,base):
				_world_line(base)
				if not issue:
					batches.back().value.spawn_elevation=y
					draft.spawn_elevation=y
				return
			var prior=batches.size()
			_ordinary_line(base)
			if issue:return
			if batches.size()!=prior+1 or batches.back().get("table") not in ["actors","props"] or batches.back().op not in ["put","patch"]:
				_fail("Use at elevation with one prop, actor or player start.")
				return
			batches.back().value.elevation=y
			draft[batches.back().table][batches.back().id].elevation=y
			if batches.back().table=="actors":_enable_sim()
			return
		_ordinary_line(s)

	func _ordinary_line(s:String):
		for feature in FEATURES:
			if feature.parse(self,s):return
		if _world_line(s) or _simulation_line(s) or _actor_line(s) or _faction_line(s):
			return
		if _goal_line(s) or _story_line(s) or _place(s) or _update(s):
			return
		_fail("I couldn't parse “%s”. Use one instruction per line. See docs/PHRASES.md and docs/LIVING.md for examples." % s.left(115))

	func _world_line(s: String) -> bool:
		var m = _match("(enable|disable|turn on|turn off) (?:the )?(.+?)(?: modules?)?", s)
		if m:
			var enabled = m.get_string(1).to_lower() in ["enable", "turn on"]
			_feature_list(m.get_string(2), enabled)
			return true
		m = _match("(?:name|rename|call) (?:the )?(?:game|project|world)(?: to)? (.+)", s)
		if m:
			_project({"title":_text(m.get_string(1))})
			return true
		m = _match("(?:set |change )?(?:the )?(?:game )?(theme notes|theme|mood|graphics|voice)(?: to| is|:)? (.+)", s)
		if m:
			var field = m.get_string(1).to_lower()
			var value = _text(m.get_string(2))
			var theme: Dictionary = draft.get("theme", {}).duplicate(true)
			match field:
				"voice": theme.voice = value
				"theme notes": theme.notes = value
				"theme":
					var parts = value.split(",")
					for p in parts:
						var word = p.to_lower().strip_edges().trim_suffix(" graphics").trim_suffix(" voice")
						if word in ["desert", "horror", "cozy", "noir", "dreamlike", "neutral"]:
							theme.mood = word
						elif word in ["standard", "ps2", "pixel"]:
							theme.graphics = word
						elif word in ["philosophical", "minimal", "folklore", "wry", "poetic", "plain"]:
							theme.voice = word
						else:
							_fail("Unknown style “%s”. Use Set the theme notes to … for free text." % word)
				_: theme[field] = value.to_lower().trim_suffix(" graphics")
			_project({"theme":theme})
			return true
		m = _match(ADD + "(?:(empty|desert|industrial|oasis) )?(?:zone|scene) " + NAMED + "(.+)", s)
		if m:
			var info = _name(m.get_string(2))
			var style = m.get_string(1).to_lower()
			_put("zones", info.id, {"name":info.name, "style":style if style else "empty", "description":""})
			zone = info.id
			return true
		m = _match("(?:set|change) (?:the )?style of (.+?) to (empty|desert|industrial|oasis)", s)
		if m:
			_patch(_find(["zones"], m.get_string(1)), {"style":m.get_string(2).to_lower()})
			return true
		m = _match("(?:start|spawn|start the player|spawn the player) in (.+?) at " + COORDS, s)
		if m:
			zone = _id("zones", m.get_string(1))
			_project({"start":zone,"spawn":_xy(m, 2)})
			return true
		m = _match(ADD + "(faction|quest|key|weapon|armor|armour|healing item|medicine|item|misc item) " + NAMED + "(.+?)(?: (?:worth|with value) ([0-9]+))?", s)
		if m:
			var kind = m.get_string(1).to_lower()
			var info = _name(m.get_string(2))
			var value = m.get_string(3)
			if kind in ["faction","quest"] and not value.is_empty():
				_fail("Only items can have a value.")
			elif kind == "faction":
				_put("factions", info.id, {"name":info.name})
			elif kind == "quest":
				_put("quests", info.id, {"name":info.name, "stages":{}, "end":[], "description":""})
			else:
				kind = {"armour":"armor", "healing item":"heal", "medicine":"heal", "item":"misc", "misc item":"misc"}.get(kind,kind)
				var fallback = {"heal":25, "armor":3, "weapon":10}.get(kind,1)
				_put("items", info.id, {"kind":kind,"name":info.name,"value":int(value) if value else fallback})
			return true
		return false

	func _xy(m: RegExMatch, i: int) -> Array:
		var result = [float(m.get_string(i)), float(m.get_string(i+1))]
		var extent = Settings.extent(draft)
		if abs(result[0]) > extent or abs(result[1]) > extent:
			_fail("Both coordinates must lie between -%d and %d. For larger zones, enable streaming and set the world extent first." % [extent, extent])
		return result

	# Presence of simulation opts in. Preserve sparse overrides and never
	# stomp an explicit feature switch while editing its tuning parameters.
	func _set_sim(field: String, value, stream: bool = false):
		var options = draft.get("simulation", {}).duplicate(true)
		if stream:
			var cells = options.get("streaming", {})
			if not cells.has("enabled"):
				cells.enabled = true
			cells[field] = value
			options.streaming = cells
		else:
			options[field] = value
		_project({"simulation":options})

	func _enable_sim():
		if not draft.has("simulation"):
			_project({"simulation":{}})

	func _feature_list(raw: String, enabled: bool):
		var features = raw.to_lower().replace("day and night cycle", "day/night cycle")
		var names = _regex("\\s*,\\s*(?:and\\s+)?|\\s+and\\s+").sub(features, "\n", true)
		var modules = draft.modules.duplicate() if draft.has("modules") else Modules.resolve(draft)
		var options = draft.get("simulation", {}).duplicate(true)
		var edit_modules = false
		var edit_options = false
		var clear_options = false
		for word in names.split("\n"):
			var id = word.trim_prefix("the ")
			if id in Modules.KEYS:
				modules[id] = enabled
				edit_modules = true
				continue
			edit_options = true
			match id:
				"simulation", "world simulation", "living world": clear_options = not enabled
				"navigation", "pathfinding": options.navigation = enabled
				"daylight", "daylight cycle", "day/night cycle", "day-night cycle": options.daylight = enabled
				"factions", "faction simulation", "faction dynamics": options.factions = enabled
				"streaming", "cell streaming", "world streaming":
					var cells = options.get("streaming", {})
					cells.enabled = enabled
					options.streaming = cells
				_:
					_fail("Unknown module “%s”. Choose simulation, navigation, daylight, streaming, factions, combat, inventory, journal or progression." % word)
					return
		var change = {}
		if edit_modules: change.modules = modules
		if edit_options: change.simulation = null if clear_options else options
		_project(change)

	const TIME = "(?:noon|midnight|[0-9]{1,2}(?::[0-9]{2})?(?: ?[ap]m)?)"
	const LENGTH = "(?: ?(?:met(?:er|re)s?|m))?"
	const SECONDS = "(?:seconds?|secs?|s)"
	# Keep a leading "the" when it belongs to a name or "the selected actor".
	const SET = "(?:set|change|adjust) (?:the )??"
	const CLEAR = "(?:remove|clear|reset|delete) (?:the )??"
	const HEIGHT = "(?: at elevation (" + NUMBER + ")" + LENGTH + ")?"
	const DEST = "(?:(?:(?:to|in) (.+?) at |(?:to |at )?)" + COORDS + HEIGHT + "(?: in (.+?))?" + HEIGHT + "|(?:to|on|onto) (.+?))(?: to | for |: ?)(.+)"

	func _minutes(text: String) -> int:
		var stamp = text.to_lower().replace(" ", "")
		if stamp == "midnight": return 0
		if stamp == "noon": return 720
		var twelve = stamp.ends_with("am") or stamp.ends_with("pm")
		var parts = stamp.trim_suffix("am").trim_suffix("pm").split(":")
		var hour = int(parts[0])
		var minute = int(parts[1]) if parts.size() == 2 else 0
		if hour > 23 or minute > 59 or (twelve and (hour < 1 or hour > 12)):
			_fail("Use a time from 00:00 to 23:59 or a 12-hour time like 7:30 pm.")
		if twelve:
			hour = hour % 12 + (12 if stamp.ends_with("pm") else 0)
		return hour * 60 + minute

	func _simulation_line(s: String) -> bool:
		var m = _match("(?:start (?:the )?(?:clock|day|simulation) at |" + SET + "(?:start time|clock|time of day) to )(" + TIME + ")", s)
		if m:
			_set_sim("start", _minutes(m.get_string(1)))
			return true
		if _match("(?:pause|freeze|stop) (?:the )?(?:clock|time)", s):
			_set_sim("rate", 0.0)
			return true
		m = _match(SET + "(?:clock rate|time scale|clock speed) to (" + NUMBER + ")(?: (?:game )?(?:minutes?|mins?)(?: per |/)(?:real )?" + SECONDS + ")?", s)
		if m:
			_set_sim("rate", float(m.get_string(1)))
			return true
		m = _match("(?:update (?:off-?screen|inactive) actors every |" + SET + "(?:off-?screen|inactive) (?:actor )?(?:step|interval) to )(" + NUMBER + ") ?" + SECONDS, s)
		if m:
			_set_sim("step", float(m.get_string(1)))
			return true
		m = _match(SET + "(?:(?:navigation|actor) )?clearance to (" + NUMBER + ")" + LENGTH, s)
		if m:
			_set_sim("clearance", float(m.get_string(1)))
			return true
		m = _match(SET + "(cell size|world extent|zone extent) to ([0-9]+)" + LENGTH, s)
		if m:
			_set_sim("size" if m.get_string(1).to_lower() == "cell size" else "extent", int(m.get_string(2)), true)
			return true
		m = _match(SET + "(active|prefetch)(?: cell)? radius to ([0-9]+)(?: cells?| rings?)?", s)
		if m:
			_set_sim("radius" if m.get_string(1).to_lower() == "active" else "prefetch", int(m.get_string(2)), true)
			return true
		m = _match("prefetch ([0-9]+) (?:rings?|cells?)", s)
		if m:
			_set_sim("prefetch", int(m.get_string(1)), true)
			return true
		m = _match("(?:load |" + SET + "(?:load|streaming) budget to )([0-9]+) models? per frame", s)
		if m:
			_set_sim("budget", int(m.get_string(1)), true)
			return true
		return false

	# A clock minute identifies a daily entry. Replacing one never rebuilds
	# the other entries, even across multiple commands in a single preview.
	func _schedule(ref: Dictionary, minute: int, entry: Dictionary):
		var entries = _get_record(ref).get("schedule", []).duplicate(true)
		var i = 0
		while i < entries.size() and entries[i].at < minute:
			i += 1
		if i < entries.size() and entries[i].at == minute:
			entries.remove_at(i)
		elif entry.is_empty():
			_fail("No schedule entry at " + Settings.time_text(minute) + ".")
		if not entry.is_empty():
			_enable_sim()
			entry.at = minute
			entries.insert(i, entry)
		_patch(ref, {"schedule":null if entries.is_empty() else entries})

	func _destination(ref: Dictionary, m: RegExMatch, i: int) -> Dictionary:
		return Travel.destination(self,ref,m,i)

	func _actor_line(s: String) -> bool:
		var m = _match("at (" + TIME + "),? (?:send|move) (.+?) " + DEST, s)
		var first = m != null
		if not m:
			m = _match("schedule (.+?) at (" + TIME + ") " + DEST, s)
		if m:
			var ref = _find(["actors"], m.get_string(2 if first else 1))
			_schedule(ref, _minutes(m.get_string(1 if first else 2)), _destination(ref, m, 3))
			return true
		m = _match("(?:when|if|while) (?:flag )?(" + ID + ") is (true|false),? (?:then )?(?:send|move) (.+?) " + DEST, s)
		if m:
			var ref = _find(["actors"], m.get_string(3))
			var response = _destination(ref, m, 4)
			response.flag = m.get_string(1).to_lower()
			response.value = m.get_string(2).to_lower() == "true"
			_enable_sim()
			_patch(ref, {"reaction":response})
			return true
		# Only rewrite the possessive in the command. Leave quoted labels
		# and activities containing words like “her schedule” untouched.
		s = _regex("^(set|change|adjust|remove|clear|reset|delete) (?:its|her|his|their) (?=(?:walking )?(?:speed|schedule|reaction|patrol)\\b)").sub(s, "$1 this actor's ")
		m = _match(SET + "(?:(.+?)['’]s (?:walking )?speed|(?:walking )?speed (?:of|for) (.+?)) to (" + NUMBER + ")(?: ?(?:m/s|met(?:er|re)s? per second))?", s)
		if m:
			var ref = _find(["actors"], m.get_string(1) + m.get_string(2))
			_enable_sim()
			_patch(ref, {"speed":float(m.get_string(3))})
			return true
		m = _match(CLEAR + "(?:(.+?)['’]s schedule(?: entry)?|schedule(?: entry)? (?:of|for|from) (.+?)) at (" + TIME + ")", s)
		if m:
			_schedule(_find(["actors"], m.get_string(1) + m.get_string(2)), _minutes(m.get_string(3)), {})
			return true
		m = _match(CLEAR + "(?:(.+?)['’]s (speed|schedule|reaction|patrol)|(speed|schedule|reaction|patrol) (?:for|of|from) (.+))", s)
		if m:
			var ref = _find(["actors"], m.get_string(1) + m.get_string(4))
			var field = (m.get_string(2) + m.get_string(3)).to_lower()
			_patch(ref, {field:[] if field == "patrol" else null})
			return true
		return false

	func _faction_line(s: String) -> bool:
		var m = _match("(?:link|share) reputation from (.+?) to (.+?) (?:by|at) ([+-]?[0-9]+) ?%", s)
		var add = m != null
		if not m:
			m = _match(CLEAR + "(?:reputation )?link from (.+?) to (.+)", s)
		if m:
			var ref = _find(["factions"], m.get_string(1))
			var target = _id("factions", m.get_string(2))
			var links = _get_record(ref).get("links", {}).duplicate()
			if ref.get("id") == target:
				_fail("Choose two different factions.")
			elif add:
				if not draft.get("simulation", {}).has("factions"):
					_set_sim("factions", true)
				links[target] = int(m.get_string(3))
			elif not links.erase(target):
				_fail("That reputation link does not exist.")
			_patch(ref, {"links":null if links.is_empty() else links})
			return true
		m = _match(SET + "(?:(.+?)['’]s (?:reputation )?drift|(?:reputation )?drift (?:of|for) (.+?)) to ([+-]?[0-9]+)(?: points?)? per (?:game )?hour", s)
		if m:
			var ref = _find(["factions"], m.get_string(1) + m.get_string(2))
			if not draft.get("simulation", {}).has("factions"):
				_set_sim("factions", true)
			_patch(ref, {"drift":int(m.get_string(3))})
			return true
		m = _match(CLEAR + "(?:(.+?)['’]s (?:reputation )?drift|(?:reputation )?drift (?:for|of|from) (.+))", s)
		if m:
			_patch(_find(["factions"], m.get_string(1) + m.get_string(2)), {"drift":null})
			return true
		return false

	func _steps(raw: String) -> Array:
		var steps = []
		var sequence = _regex(",?\\s+(?:and\\s+)?then\\s+|\\s*(?:->|→)\\s*").sub(raw, "\n", true)
		for clause in sequence.split("\n"):
			var m = _match("(" + "|".join(EVENTS.keys()) + ") (.+)", clause.strip_edges())
			if not m:
				_fail("Unknown goal step “%s”. Try use, enter, talk to, collect or defeat followed by a name." % clause)
				return []
			var event = EVENTS[m.get_string(1).to_lower()]
			var ref = _find([Goals.TARGETS[event]], m.get_string(2))
			if ref.is_empty():
				return []
			var record = _get_record(ref)
			if event == "collect" and record.get("kind") != "pickup":
				_fail("Collect needs a pickup in the scene. For other objects, use interact with.")
				return []
			steps.append({"on":event, "target":ref.id, "label":VERBS[event] + " " + record.name})
			if steps.size() > 128:
				_fail("Split this route into goals of at most 128 steps each.")
				return []
		return steps

	func _goal_line(s: String) -> bool:
		var m = _match(ADD + "(?:goal|objective) " + NAMED + "(.+?)\\s*:\\s*(.+)", s)
		if m:
			var goal = _name(m.get_string(1))
			_put("goals", goal.id, {"name":goal.name, "steps":_steps(m.get_string(2))})
			return true
		m = _match("when (.+?) is (?:complete|completed|done),? (?:then )?(.+)", s)
		if m:
			_patch(_find(["goals"], m.get_string(1)), {"effects":_clauses(m.get_string(2), true)})
			return true
		m = _match("clear (?:the )?(?:completion )?effects (?:for|of|on) (.+)", s)
		if m:
			_patch(_find(["goals"], m.get_string(1)), {"effects":{}})
			return true
		m = _match("(?:set|change) (?:the )?steps (?:of|for) (.+?) to (.+)", s)
		if m:
			_patch(_find(["goals"], m.get_string(1)), {"steps":_steps(m.get_string(2))})
			return true
		m = _match(ADD + "(?:steps? to) (.+?)\\s*:\\s*(.+)", s)
		if m:
			var ref = _find(["goals"], m.get_string(1))
			if not ref.is_empty():
				var steps = _get_record(ref).steps + _steps(m.get_string(2))
				if steps.size() > 128:
					_fail("A goal supports at most 128 steps.")
				_patch(ref, {"steps":steps})
			return true
		m = _match("(?:(?:set|change) (?:the )?(label of )?step ([0-9]+) (?:of|for) (.+?) to (.+)|(?:remove|delete) step ([0-9]+) from (.+))", s)
		if m:
			var ref = _find(["goals"], m.get_string(3) + m.get_string(6))
			if ref.is_empty():
				return true
			var steps = _get_record(ref).steps.duplicate(true)
			var i = int(m.get_string(2) + m.get_string(5)) - 1
			if i < 0 or i >= steps.size():
				_fail("Choose a step from 1 to %d." % steps.size())
			elif m.get_string(5):
				if steps.size() == 1:
					_fail("A goal needs at least one step. Remove the goal to delete it.")
				else:
					steps.remove_at(i)
			elif m.get_string(1):
				steps[i].label = _text(m.get_string(4))
			else:
				var replacement = _steps(m.get_string(4))
				if replacement.size() != 1:
					_fail("Specify a single replacement step.")
				else:
					steps[i] = replacement[0]
			_patch(ref, {"steps":steps})
			return true
		return false

	func _story_line(s: String) -> bool:
		var m = _match("give (.+?) (?:a )?fetch quest " + NAMED + "(.+?) for (?:([0-9]+) )?(.+?)(?: and reward ([0-9]+) xp)?",s)
		if m:
			var actor = _find(["actors"],m.get_string(1))
			var quest = _name(m.get_string(2))
			var count = int(m.get_string(3)) if m.get_string(3) else 1
			var item = _id("items",m.get_string(4))
			var xp = int(m.get_string(5)) if m.get_string(5) else 10
			if issue.is_empty():
				_fetch_quest(actor,quest,count,item,xp)
			return true
		m = _match("let (.+?) unlock (.+?) (?:in exchange )?for (?:([0-9]+) )?(.+)",s)
		if m:
			var actor = _find(["actors"],m.get_string(1))
			var portal = _find(["props"],m.get_string(2))
			var count = int(m.get_string(3)) if m.get_string(3) else 1
			var item = _id("items",m.get_string(4))
			if issue.is_empty():
				_gate(actor,portal,count,item)
			return true
		m = _match(ADD + "(?:(final|terminal) )?stage (.+?) to (.+?)\\s*:\\s*(.+)", s)
		if m:
			var ref = _find(["quests"], m.get_string(3))
			var key = _key(_text(m.get_string(2)))
			if key == "none":
				_fail("Use a different stage name. The word none means unstarted.")
			if not ref.is_empty():
				var q = _get_record(ref)
				var stages = q.stages.duplicate()
				var ends = q.end.duplicate()
				if stages.has(key):
					_fail("Stage %s already exists. Use Set stage %s of %s to … to revise it." % [key, key, ref.id])
				stages[key] = _text(m.get_string(4))
				if m.get_string(1):
					ends.append(key)
				_patch(ref, {"stages":stages, "end":ends})
			return true
		m = _match("(?:set|change) (?:the )?stage (.+?) of (.+?) to (.+)", s)
		if m:
			var ref = _find(["quests"], m.get_string(2))
			var key = _key(_text(m.get_string(1)))
			if not ref.is_empty():
				var stages = _get_record(ref).stages.duplicate()
				if not stages.has(key):
					_fail("Unknown stage %s." % key)
				stages[key] = _text(m.get_string(3))
				_patch(ref, {"stages":stages})
			return true
		m = _match(ADD + "(?:dialogue|line) " + NAMED + "(.+?)(?: for (.+?))?\\s*:\\s*(.+)", s)
		if m:
			var speaker: Dictionary = {}
			if m.get_string(2):
				speaker = _find(SPEAKERS, m.get_string(2))
			_make_line(_key(_text(m.get_string(1))), speaker, _text(m.get_string(3)))
			return true
		m = _match("(?:connect|link) (.+?) to (?:dialogue )?(.+)", s)
		if m:
			var speaker = _find(SPEAKERS, m.get_string(1))
			var dialog_id = _id("dialogue", m.get_string(2))
			if not speaker.is_empty() and _get_record(speaker).get("dialogue", "") != dialog_id:
				_patch(speaker, {"dialogue":dialog_id})
			elif not speaker.is_empty():
				here = speaker
			return true
		m = _match(ADD + '(?:choice|response|option) "([^"]+)" to (.+?)(?: if (.+?))?(?: then (.+?))?(?: (?:->|→|go to) (.+))?', s)
		if m:
			var node = _find(["dialogue"], m.get_string(2))
			if node.is_empty():
				return true
			var choice = {"label":_text(m.get_string(1))}
			if m.get_string(3):
				choice.requires = _clauses(m.get_string(3), false)
			if m.get_string(4):
				choice.effects = _clauses(m.get_string(4), true)
			if m.get_string(5) and m.get_string(5).to_lower() != "end":
				choice.next = _id("dialogue", m.get_string(5))
			var options = _get_record(node).choices.duplicate()
			options.append(choice)
			_patch(node, {"choices":options})
			return true
		m = _match('(?:remove|delete) (?:the )?choice "([^"]+)" from (.+)', s)
		if m:
			var ref = _find(["dialogue"], m.get_string(2))
			if not ref.is_empty():
				var options = _get_record(ref).choices
				var new_options = []
				for item in options:
					if item.label != m.get_string(1):
						new_options.append(item)
				if new_options.size() != options.size() - 1:
					_fail("Specify one unique existing choice label, matching its capitalization.")
				_patch(ref, {"choices":new_options})
			return true
		m = _match("require (.+?) for (.+)", s)
		if m:
			var ref = _find(["props", "goals"], m.get_string(2))
			_patch(ref, {"requires":_clauses(m.get_string(1), false)})
			return true
		m = _match("clear (?:the )?requirements (?:for|of|on) (.+)", s)
		if m:
			_patch(_find(["props", "goals"], m.get_string(1)), {"requires":{}})
			return true
		return false

	func _make_line(id: String, speaker: Dictionary, text: String):
		var line = {"text":text, "choices":[]}
		if not speaker.is_empty():
			line.speaker = speaker.id
		_put("dialogue", id, line)
		if not speaker.is_empty() and not _get_record(speaker).get("dialogue", ""):
			_patch(speaker, {"dialogue":id})
			here = {"table":"dialogue", "id":id}

	func _greeting(actor: Dictionary, text: String) -> Dictionary:
		var id = _get_record(actor).get("dialogue","")
		if id == "":
			id = actor.id.left(42) + "_intro"
			_make_line(id, actor, text)
		var ref = _find(["dialogue"], id)
		var speaker = _get_record(ref).get("speaker", "")
		if speaker and speaker != actor.id:
			_fail("This actor shares a different speaker's greeting. Connect a dedicated greeting first.")
		return ref

	func _fetch_quest(actor: Dictionary, quest: Dictionary, count: int, item: String, xp: int):
		var id = quest.id
		var who = _get_record(actor).name
		var what = "%s × %d" % [draft.items[item].name,count]
		var task = "Bring %s to %s." % [what,who]
		_put("quests",id,{"name":quest.name, "description":task, "stages":{"find":task,
			"done":"Delivered %s to %s." % [what,who]}, "end":["done"]})
		if issue:
			return
		var greeting = _greeting(actor,"Can you bring me something?")
		if issue:
			return
		var choices = _get_record(greeting).choices.duplicate()
		var thanks = id.left(41) + "_thanks"
		_make_line(thanks,actor,"That's everything I needed. Thank you.")
		choices.append({"label":"I can bring you %s." % what,"requires":{"quests":{id:"none"}},
			"effects":{"quests":{id:"find"}}})
		choices.append({"label":"Here's %s.  (+%d XP)" % [what,xp], "requires":{"quests":{id:"find"},"items":{item:count}},
			"effects":{"quests":{id:"done"},"items":{item:-count},"xp":xp},"next":thanks})
		_patch(greeting,{"choices":choices})
		here = actor

	func _gate(actor: Dictionary, portal: Dictionary, count: int, item: String):
		var gate = _get_record(portal)
		if gate.kind != "portal":
			_fail("An unlock exchange needs a portal as the destination.")
			return
		var flag = portal.id.left(39) + "_unlocked"
		var req = gate.get("requires",{}).duplicate(true)
		if req.get("flags",{}).has(flag):
			_fail("This portal already has a requirement for %s." % flag)
			return
		_assign(req,"flags",flag,true)
		var greeting = _greeting(actor,"You want to get through to %s?" % gate.name)
		if issue:
			return
		var choices = _get_record(greeting).choices.duplicate()
		choices.append({"label":"Unlock %s for %s × %d." % [gate.name,draft.items[item].name,count],
			"requires":{"items":{item:count},"flags":{flag:false}},
			"effects":{"items":{item:-count},"flags":{flag:true}}})
		_patch(greeting,{"choices":choices})
		_patch(portal,{"requires":req})
		here = actor

	func _clauses(raw: String, effects: bool) -> Dictionary:
		var output = {}
		var parts = _regex("\\s+and\\s+").sub(raw, "\n", true)
		for s in parts.split("\n"):
			if effects:
				_effect(s, output)
			else:
				_condition(s, output)
			if issue:
				break
		return output

	func _assign(out: Dictionary, section: String, key: String, value):
		if not out.has(section):
			out[section] = {}
		if out[section].has(key):
			_fail("Duplicate instruction for %s. Use one entry per field." % key)
		out[section][key] = value

	func _condition(s: String, out: Dictionary):
		var m = _match("(speech|repair|combat) (?:>=|at least|is at least) ([0-9]+)", s)
		if m:
			_assign(out, "skills", m.get_string(1).to_lower(), int(m.get_string(2)))
			return
		m = _match("(?:rep|reputation) with (.+?) (?:>=|at least|is at least) ([+-]?[0-9]+)", s)
		if m:
			_assign(out, "rep", _id("factions", m.get_string(1)), int(m.get_string(2)))
			return
		m = _match("(?:you )?(?:have|has|carry) (?:([0-9]+) )?(.+)", s)
		if m:
			_assign(out, "items", _id("items", m.get_string(2)), int(m.get_string(1)) if m.get_string(1) else 1)
			return
		m = _match("(.+?) is (.+)", s)
		if m:
			var desired = _key(m.get_string(2))
			if desired in ["true", "false"]:
				_assign(out, "flags", _key(m.get_string(1)), desired == "true")
			else:
				_assign(out, "quests", _id("quests", m.get_string(1)), desired)
			return
		_fail("Unknown condition “%s”. Try have 1 fuse, power is true, flow is seek, or speech >= 2." % s)

	func _effect(s: String, out: Dictionary):
		var m = _match("set (.+?) (?:to )?(true|false)", s)
		if m:
			_assign(out, "flags", _key(m.get_string(1)), m.get_string(2).to_lower() == "true")
			return
		m = _match("set (.+?) to (.+)", s)
		if m:
			_assign(out, "quests", _id("quests", m.get_string(1)), _key(m.get_string(2)))
			return
		m = _match("(give|take) ([+-]?[0-9]+) (?:rep|reputation) with (.+)", s)
		if m:
			var amount = int(m.get_string(2)) * (-1 if m.get_string(1).to_lower() == "take" else 1)
			_assign(out, "rep", _id("factions", m.get_string(3)), amount)
			return
		m = _match("heal ([0-9]+)", s)
		if m:
			if out.has("heal"):
				_fail("Duplicate heal effect.")
			out.heal = int(m.get_string(1))
			return
		m = _match("(give|take) (?:([0-9]+) )?(.+)", s)
		if m:
			var label = m.get_string(3).to_lower()
			var amount = int(m.get_string(2)) if m.get_string(2) else 1
			if m.get_string(1).to_lower() == "take":
				amount *= -1
			if label in SKILLS:
				_assign(out, "skills", label, amount)
			elif label in ["xp", "experience"]:
				if out.has("xp"):
					_fail("Duplicate XP effect.")
				out.xp = amount
			else:
				_assign(out, "items", _id("items", label), amount)
			return
		_fail("Unknown effect “%s”. Try give 5 xp, set flow to done, or take 1 fuse." % s)


	func _place(s: String) -> bool:
		var types = "|".join(KINDS + ["actor","character","npc","enemy","drone","prop","object","cube","door"])
		var paint = "|".join(COLORS.keys()) + "|#[a-f0-9]{6}"
		var finish = "|".join(FINISHES + FINISH_ALIASES.keys())
		var sizes = "|".join(SIZES.keys())
		var pair = _match(ADD + "(?:two|2) (?:("+paint+") )?(lanterns|trees|crates|towers|barrels|rocks|antennas|fences|signs|spheres) (?:beside|flanking|on either side of) (.+)", s)
		if pair:
			var target = _find(SPATIAL,pair.get_string(3))
			if not target.is_empty():
				var prefix = "Add a " + (pair.get_string(1) + " " if pair.get_string(1) else "") + pair.get_string(2).to_lower().trim_suffix("s")
				for side in [" left of "," right of "]:
					_place(prefix + side + target.table + "." + target.id)
			return true
		var m = _match(ADD + "(?:(" + sizes + ") )?(?:(" + paint + ") )?(?:(" + finish + ") )?(" + types + ")(?: (.+))?", s)
		if not m:
			return false
		var kind = m.get_string(4).to_lower()
		var seed_id = kind
		var rest = m.get_string(5).strip_edges()
		var table = "props"
		var rec = {"zone":zone}
		if m.get_string(2):
			rec.color = _color(m.get_string(2))
		if kind in ["actor","character","npc"]:
			table = "actors"
		elif kind in ["enemy","drone"]:
			table = "enemies"
		else:
			kind = {"cube":"box","prop":"box","object":"box","door":"portal"}.get(kind,kind)
			rec.kind = kind
		if m.get_string(1) or m.get_string(3):
			if table != "props":
				_fail("Only props accept a scale or surface pattern.")
				return true
			if m.get_string(1):
				rec.scale = SIZES[m.get_string(1).to_lower()]
			if m.get_string(3):
				rec.texture = _texture(m.get_string(3))
		if kind == "portal":
			m = _match("(?:(.+) )?to (.+?)(?: at " + COORDS + ")?", rest)
			if not m:
				_fail("Try Add a portal named Lift in main at (1, 1) to basin at (0, 7).")
				return true
			rest = m.get_string(1)
			rec.to = _id("zones", m.get_string(2))
			rec.arrival = _xy(m,3) if m.get_string(3) else [0,7]
		if kind == "pickup":
			m = _match("(?:(.+?) )?(?:for|containing) (?:([0-9]+) )?(.+)", rest)
			if not m:
				_fail("Try Add a pickup named Case at (2, 2) for 1 fuse. Define its item first.")
				return true
			rest = m.get_string(1)
			rec.item = _id("items", m.get_string(3))
			rec.count = int(m.get_string(2)) if m.get_string(2) else 1
		var relation = _relative(rest)
		if issue:
			return true
		if not relation.is_empty():
			rest = relation.prefix
			rec.pos = relation.pos
			rec.zone = relation.zone
		m = _match("(?:(.+?) )?at " + COORDS + "(?: in (.+))?", rest)
		if m:
			if rec.has("pos"):
				_fail("Use either a relative placement or coordinates for this object.")
				return true
			rest = m.get_string(1)
			rec.pos = _xy(m, 2)
			if m.get_string(4):
				rec.zone = _id("zones", m.get_string(4))
		m = _match("(?:(.+?) )?in (.+)", rest)
		if m:
			rest = m.get_string(1)
			rec.zone = _id("zones", m.get_string(2))
			if not relation.is_empty() and rec.zone != relation.zone:
				_fail("A relative placement must share its reference object's zone.")
				return true
		if not rec.has("pos"):
			rec.pos = _free_position(rec.zone)
		var id = ""
		if rest.is_empty():
			id = seed_id
			var count = 1
			while draft[table].has(id):
				count += 1
				id = seed_id + "_" + str(count)
			rec.name = id.capitalize()
		else:
			m = _match('(?:named |called )?(".+"(?: \\[.+\\])?)|(?:named|called) (.+)', rest)
			if not m or _regex("(?:^| )at [\\(0-9]").search(rest):
				_fail('Use named before the name, and enter coordinates as (x, z).')
				return true
			var info = _name(m.get_string(1) + m.get_string(2))
			id = info.id
			rec.name = info.name
		_put(table, id, rec)
		return true

	func _relative(s: String) -> Dictionary:
		var m = _match("(?:(.+?) )??(?:("+NUMBER+") (?:units? |meters? |metres? )?)?(?:to the )?(left of|right of|behind|in front of|north of|south of|east of|west of|beside|next to) (.+)", s)
		if not m:
			return {}
		var ref = _find(SPATIAL,m.get_string(4))
		if ref.is_empty():
			return {}
		var distance = float(m.get_string(2)) if m.get_string(2) else 2.0
		var anchor = _get_record(ref)
		var pos = anchor.pos.duplicate()
		match m.get_string(3).to_lower():
			"left of","west of": pos[0] -= distance
			"behind","north of": pos[1] -= distance
			"in front of","south of": pos[1] += distance
			_: pos[0] += distance
		return {"prefix":m.get_string(1),"pos":pos,"zone":anchor.zone}

	func _free_position(zone_id: String) -> Array:
		# Skip occupied cells when the author leaves out a position.
		var occupied = {}
		for table in SPATIAL:
			for obj in draft[table].values():
				if obj.zone == zone_id:
					occupied[Vector2i(round(obj.pos[0]/2.0), round(obj.pos[1]/2.0))] = true
		if draft.start == zone_id:
			occupied[Vector2i(round(draft.spawn[0]/2.0), round(draft.spawn[1]/2.0))] = true
		for ring in range(23):
			for z in range(-ring, ring+1):
				for x in range(-ring, ring+1):
					if maxi(absi(x), absi(z)) == ring and not occupied.has(Vector2i(x,z)):
						return [x*2,z*2]
		_fail("No open grid position. Place the object explicitly.")
		return [0,0]

	func _color(value: String) -> String:
		var name = value.to_lower()
		if COLORS.has(name):
			return COLORS[name]
		if _match("#[a-f0-9]{6}", name):
			return name
		_fail("Name a basic color or specify a six-digit hex value, like #bf613d.")
		return ""

	func _texture(value: String) -> String:
		var name = value.to_lower().trim_prefix("a ").trim_prefix("an ").trim_suffix(" texture").trim_suffix(" finish").trim_suffix(" material")
		name = FINISH_ALIASES.get(name, name)
		if not name in FINISHES:
			_fail("Use a supported surface such as rusty metal, wood or stone.")
		return name

	func _update(s: String) -> bool:
		var types = "|".join(KINDS + ["cube"])
		var paint = "|".join(COLORS.keys()) + "|#[a-f0-9]{6}"
		var finish = "|".join(FINISHES + FINISH_ALIASES.keys())
		var shape = _match("(?:make|turn|change|transform) (.+?) (?:(?:look like|into) )?(?:a|an) (?:("+paint+") )?(?:("+finish+") )?("+types+")(?: (?:named|called) (.+))?",s)
		if shape:
			var ref = _find(["props"],shape.get_string(1))
			var kind = shape.get_string(4).to_lower()
			if kind in ["portal","pickup"] or _get_record(ref).get("kind") in ["portal","pickup"]:
				_fail("Configure pickups and portals with their own creation commands.")
				return true
			var fields = {"kind":"box" if kind == "cube" else kind}
			var previous=_get_record(ref)
			if previous.has("room_id") and previous.has("mesh"):
				fields=Rooms.item_patch(previous,fields)
				if fields.has("error"):
					_fail(fields.error)
					return true
			if shape.get_string(2):
				fields.color = _color(shape.get_string(2))
			if shape.get_string(3):
				fields.texture = _texture(shape.get_string(3))
			if shape.get_string(5):
				fields.name = _text(shape.get_string(5))
			_patch(ref,fields)
			return true
		var m = _match("(?:rename|call) (.+?) (?:to )?\"([^\"]+)\"|rename (.+?) to (.+)", s)
		if m:
			_patch(_find(SPATIAL + ["zones","items","quests","factions","goals"], m.get_string(1)+m.get_string(3)), {"name":_text(m.get_string(2)+m.get_string(4))})
			return true
		m = _match("(?:move|place|position) (.+?) (?:to|at) " + COORDS + "(?: in (.+))?", s)
		if m:
			var fields = {"pos":_xy(m, 2)}
			if m.get_string(4):
				fields.zone = _id("zones",m.get_string(4))
			_patch(_find(SPATIAL,m.get_string(1)),fields)
			return true
		m = _match("(?:move|place|position) (.+)",s)
		if m:
			var relation = _relative(m.get_string(1))
			if issue:
				return true
			if not relation.is_empty():
				_patch(_find(SPATIAL,relation.prefix),{"pos":relation.pos,"zone":relation.zone})
				return true
		m = _match("(?:move|shift) (.+?) (?:by )?(" + NUMBER + ") (?:meters? |metres? |units? )?(left|right|forward|back|backward|north|south|east|west)", s)
		if m:
			var ref = _find(SPATIAL,m.get_string(1))
			if not ref.is_empty():
				var distance = float(m.get_string(2))
				var pos = _get_record(ref).pos.duplicate()
				match m.get_string(3).to_lower():
					"left","west": pos[0] -= distance
					"right","east": pos[0] += distance
					"forward","north": pos[1] -= distance
					_: pos[1] += distance
				_patch(ref, {"pos":pos})
			return true
		m = _match("(?:scale|resize|rotate|turn) (.+?) (to|by) ("+NUMBER+")(?:x| degrees?)?", s)
		if m:
			var ref = _find(["props"],m.get_string(1))
			var rotation = s.to_lower().begins_with("rotate") or s.to_lower().begins_with("turn")
			var amount = float(m.get_string(3))
			if m.get_string(2).to_lower() == "by":
				var rec = _get_record(ref)
				amount = amount + rec.get("yaw",0) if rotation else amount * rec.get("scale",1)
			_patch(ref, {"yaw":amount} if rotation else {"scale":amount})
			return true
		m = _match("(?:make|resize) (.+?) (twice as big|twice as large|half as big|half as large|half the size)", s)
		if m:
			var ref = _find(["props"],m.get_string(1))
			var factor = 0.5 if m.get_string(2).to_lower().begins_with("half") else 2.0
			_patch(ref, {"scale":_get_record(ref).get("scale",1)*factor})
			return true
		m = _match("(?:set|change) (?:the )?(text|description|role|health|hp|damage|range|value|color|colour|tint|texture|scale|yaw|name) of (.+?) to (.+)", s)
		if m:
			var field = m.get_string(1).to_lower()
			var label = m.get_string(2)
			var value = m.get_string(3)
			match field:
				"text": _patch(_find(["dialogue","props"], label), {"text":_text(value)})
				"description": _patch(_find(["zones","quests","items","goals"], label), {"description":_text(value)})
				"role": _patch(_find(["actors"], label), {"role":_text(value)})
				"name": _patch(_find(SPATIAL+["zones","quests","items","factions","goals"], label), {"name":_text(value)})
				"color","colour","tint": _patch(_find(SPATIAL, label), {"color":_color(value)})
				"texture": _patch(_find(["props"], label), {"texture":_texture(value)})
				_:
					if field == "health":
						field = "hp"
					var table = "props" if field in ["scale","yaw"] else ("items" if field == "value" else "enemies")
					if not value.is_valid_float():
						_fail("Use a numeric value.")
					else:
						_patch(_find([table],label),{field:float(value)})
			return true
		m = _match("(?:give|assign) (.+?) (?:the |a )?role (.+)", s)
		if m:
			_patch(_find(["actors"], m.get_string(1)), {"role":_text(m.get_string(2))})
			return true
		m = _match("make (.+?) (?:a member of|join) (.+)", s)
		if m:
			_patch(_find(["actors"], m.get_string(1)), {"faction":_id("factions",m.get_string(2))})
			return true
		m = _match("(?:make|have) (.+?) patrol (.+)", s)
		if m:
			Travel.patrol(self,m.get_string(1),m.get_string(2))
			return true
		m = _match("(?:make|have) (.+?) drop (?:([0-9]+) )?(.+)", s)
		if m:
			var ref = _find(["enemies"],m.get_string(1))
			var drops = _get_record(ref).get("drops",{}).duplicate()
			drops[_id("items",m.get_string(3))] = int(m.get_string(2)) if m.get_string(2) else 1
			_patch(ref, {"drops":drops})
			return true
		m = _match("(?:give|make) (.+?) (?:a |an )?(?:("+paint+") )?("+finish+") (?:texture|finish|material)|(?:texture|cover) (.+?) (?:in|with) (.+)", s)
		if m:
			var fields = {"texture":_texture(m.get_string(3)+m.get_string(5))}
			if m.get_string(2):
				fields.color = _color(m.get_string(2))
			_patch(_find(["props"],m.get_string(1)+m.get_string(4)), fields)
			return true
		m = _match("(?:remove|clear|reset) (?:the |its )?(?:texture|material|finish)(?: (?:of|from|on) (.+))?",s)
		if m:
			_patch(_find(["props"],m.get_string(1) if m.get_string(1) else "it"), {"texture":"plain"})
			return true
		m = _match("(?:colou?r|paint|repaint|tint|make|turn) (.+?) (?:to )?([^ ]+)", s)
		if m:
			_patch(_find(SPATIAL,m.get_string(1)), {"color":_color(m.get_string(2))})
			return true
		m = _match("(?:remove|delete) (.+)", s)
		if m:
			var ref = _find(TABLES,m.get_string(1))
			if not ref.is_empty():
				batches.append({"op":"remove","table":ref.table,"id":ref.id})
				if ref.table=="props" and Store.RoomGroup.is_room(_get_record(ref)):
					for child in Store.RoomGroup.members(draft,ref.id):draft.props[child].erase("room_id")
				draft[ref.table].erase(ref.id)
				if here == ref:
					here = {}
				if ref.table == "zones" and zone == ref.id:
					zone = draft.start
			return true
		return false
