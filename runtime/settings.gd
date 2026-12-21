@tool
extends RefCounted
## Optional clocks, movement and spatial partitioning. No game module required.
const DEFAULTS = {
	"start":480, "rate":1.0, "step":1.0, "navigation":true, "clearance":0.45,
	"factions":false, "daylight":true,
	"streaming":{"enabled":false,"size":16,"radius":1,"prefetch":2,"budget":6,"extent":45}
}

static func resolve(w:Dictionary) -> Dictionary:
	var options = DEFAULTS.duplicate(true)
	var custom = w.get("simulation",{})
	if custom is Dictionary:
		for k in options:
			if k=="streaming":
				if not custom.get(k) is Dictionary: continue
				for key in options.streaming:
					var v=custom[k].get(key)
					if v is float or v is int or (key=="enabled" and v is bool):
						options.streaming[key]=v
			elif custom.get(k) is bool or custom.get(k) is float or custom.get(k) is int: options[k]=custom[k]
	if not options.streaming.get("enabled",false): options.streaming.extent=45
	if int(options.streaming.size)<=0: options.streaming.enabled=false
	return options

static func extent(w:Dictionary) -> float:
	var cfg = w.get("simulation")
	if cfg is Dictionary and cfg.get("streaming") is Dictionary and cfg.streaming.get("enabled") is bool and cfg.streaming.enabled:
		var n = cfg.streaming.get("extent")
		if (n is float or n is int) and is_finite(n) and n>0: return float(n)
	return 45.0

static func time_text(minutes:float) -> String:
	var value = posmod(floori(minutes),1440)
	return "%02d:%02d"%[floori(value/60.0),value%60]

