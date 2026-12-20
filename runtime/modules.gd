@tool
extends RefCounted
## Old documents have no explicit switches. A world with only scenery and
## spatial goals should need no RPG scaffolding. Once switches are present,
## any omitted field stays on for compatibility with partial overrides.
const KEYS = ["combat", "inventory", "journal", "progression"]

static func enabled(w: Dictionary, key: String) -> bool:
	if key not in KEYS:
		return false
	if w.has("modules"):
		return w.modules.get(key, true)
	match key:
		"combat":
			if not w.get("enemies", {}).is_empty():
				return true
			for item in w.get("items", {}).values():
				if item.get("kind") == "weapon":
					return true
			return false
		"inventory":
			return not w.get("items", {}).is_empty()
		"journal":
			return not w.get("quests", {}).is_empty()
		"progression":
			return w.has("builds") or not w.get("quests", {}).is_empty() or not w.get("factions", {}).is_empty()
	return false

static func resolve(w: Dictionary) -> Dictionary:
	var result := {}
	for key in KEYS:
		result[key] = enabled(w, key)
	return result
