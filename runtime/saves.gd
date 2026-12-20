@tool
extends RefCounted
## Slot paths depend on campaign lineage and index. Labels are display text.
const Migration = preload("res://runtime/migration.gd")
const Defaults = {"slots":[], "autosaves":0, "interval":0, "travel":false}
const MAX_SLOTS = 6

var _cfg = Defaults
var _elapsed := 0.0
var _prefix := ""

static func _integer(n: Variant, limit: int) -> bool:
	return (n is int or n is float) and is_finite(n) and n >= 0 and n <= limit and n == floor(n)

static func validate(w: Dictionary, out) -> void:
	if not w.has("saves"): return
	var spec = w.saves
	if not spec is Dictionary or not Defaults.has_all(spec.keys()):
		out.append("saves accepts slots, autosaves, interval and travel.")
		return
	var labels = spec.get("slots", [])
	if not labels is Array or labels.size() > MAX_SLOTS:
		out.append("saves.slots accepts up to six names.")
	else:
		var names = {}
		for label in labels:
			if not label is String or label.is_empty() or label.length() > 32 or label.strip_edges() != label or label.strip_escapes() != label:
				out.append("Use 1–32 visible characters for each save name.")
			elif names.has(label.to_lower()):
				out.append("Save names must be distinct.")
			else:
				names[label.to_lower()] = true
	var n = spec.get("autosaves", 0)
	var period = spec.get("interval", 0)
	var travel = spec.get("travel", false)
	if not _integer(n, MAX_SLOTS):
		out.append("saves.autosaves must be a whole number from 0 to 6.")
	elif not _integer(period, 3600) or (period > 0 and period < 5):
		out.append("saves.interval must be zero or 5–3600 whole seconds.")
	elif not travel is bool:
		out.append("saves.travel must be true or false.")
	elif n == 0 and (period > 0 or travel):
		out.append("Choose an autosave count before enabling automatic saves.")

static func config(w: Dictionary) -> Dictionary:
	var cfg = Defaults.duplicate(true)
	if w.get("saves") is Dictionary: cfg.merge(w.saves.duplicate(true), true)
	return cfg

static func enabled(w: Dictionary) -> bool:
	var cfg = w.get("saves", {})
	return not cfg.get("slots", []).is_empty() or cfg.get("autosaves", 0) > 0

func reset(state, prefix: String = "user://grove_") -> void:
	_cfg = config(state.world)
	_elapsed = 0.0
	_prefix = prefix + Migration.save_family(state.world, state._world_hash) + "_"

func due(delta: float, travelled: bool = false) -> bool:
	if not _cfg.autosaves: return false
	if delta > 0 and is_finite(delta): _elapsed += delta
	if (travelled and _cfg.travel) or (_cfg.interval > 0 and _elapsed + 0.000001 >= _cfg.interval):
		_elapsed = 0.0
		return true
	return false

func _path(index: int, automatic: bool) -> String:
	return _prefix + ("auto" if automatic else "manual") + str(index+1) + ".json"

func next_auto(state) -> String:
	# Scan only when saving. Disk records survive restarts, clock changes and
	# failed attempts without a separate, potentially stale rotation index.
	var oldest = INF
	var path = ""
	for i in int(_cfg.autosaves):
		var candidate = _path(i, true)
		var primary = state.inspect_save(candidate)
		if primary.get("foreign", false): continue
		var stamp = primary.get("stamp", 0)
		if stamp < oldest:
			oldest = stamp
			path = candidate
	return path

func rows(state) -> Array:
	var result = []
	var autos = []
	for automatic in [false, true]:
		var total = int(_cfg.autosaves) if automatic else _cfg.slots.size()
		for i in total:
			var path = _path(i, automatic)
			var label = "Autosave %d" % (i+1) if automatic else _cfg.slots[i]
			var primary = state.inspect_save(path)
			var recovery = path+".bak"
			var backup = state.inspect_save(recovery)
			if not backup.valid and not primary.valid:
				for suffix in [".bak.tmp", ".tmp"]:
					var orphan = state.inspect_save(path+suffix)
					if orphan.valid:
						recovery = path+suffix
						backup = orphan
						break
			var row = {"label":label, "path":path, "auto":automatic,
				"summary":primary.summary, "valid":primary.valid, "backup":backup.valid,
				"writable":not automatic and not primary.get("foreign", false),
				"previous":backup.summary, "recover":recovery, "stamp":primary.get("stamp", 0)}
			if automatic: autos.append(row)
			else: result.append(row)
	autos.sort_custom(func(a,b): return a.stamp > b.stamp)
	result.append_array(autos)
	return result
