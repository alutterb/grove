@tool
extends RefCounted
## Opt-in finite markets and crafting. All inventory changes go through State.
## A menu is a quote only. Recompute the entire order at the time of execution.

const Modules = preload("res://runtime/modules.gd")
const LIMIT = 1_000_000_000

static func _amount(n: Variant, minimum: int = 1) -> bool:
	return (n is int or n is float) and is_finite(n) and n >= minimum and n <= LIMIT and floor(n) == n

static func _only(d: Variant, fields: Array) -> bool:
	if not d is Dictionary:
		return false
	for key in d:
		if key not in fields:
			return false
	return true

static func _item(w: Dictionary, id: Variant) -> bool:
	return (id is String or id is StringName) and w.get("items") is Dictionary and w.items.has(id)

static func validate(w: Dictionary) -> String:
	if not w.has("exchange"):
		return ""
	var cfg = w.exchange
	if not _only(cfg, ["currency","caps","stations"]) or cfg.is_empty():
		return "Supply an exchange with a currency, inventory caps or stations."
	if cfg.has("currency") and not _item(w, cfg.currency):
		return "Choose an existing item for the exchange currency."
	if not cfg.get("caps", {}) is Dictionary or not cfg.get("stations", {}) is Dictionary:
		return "Exchange caps and stations must be dictionaries."
	for id in cfg.get("caps", {}):
		if not _item(w, id) or not _amount(cfg.caps[id]):
			return "Set a positive integer inventory limit for a known item."
	for key in cfg.get("stations", {}):
		var ref = str(key).split(".") if key is String or key is StringName else PackedStringArray()
		if ref.size() != 2 or ref[0] not in ["actors","props"] or not w.get(ref[0]) is Dictionary or not w[ref[0]].get(ref[1]) is Dictionary:
			return "Use an existing station such as actors.ada or props.bench."
		if ref[0] == "props" and w.props[ref[1]].get("kind") in ["pickup","portal"]:
			return "Use an ordinary prop or an actor for %s." % key
		var station = cfg.stations[key]
		if not _only(station, ["offers","recipes","till"]) or not _amount(station.get("till", 0), 0):
			return "Invalid fields or starting funds at %s." % key
		var offers = station.get("offers", {})
		var recipes = station.get("recipes", {})
		if not offers is Dictionary or not recipes is Dictionary or (offers.is_empty() and recipes.is_empty()):
			return "Give %s at least one offer or recipe." % key
		if not cfg.has("currency") and (not offers.is_empty() or station.has("till")):
			return "Choose a currency before trading."
		for item in offers:
			var offer = offers[item]
			if not _item(w,item) or item == cfg.currency or not _only(offer, ["stock","price","buyback","requires"]):
				return "Each offer at %s needs an existing item other than the currency." % key
			if not _amount(offer.get("stock"), 0) or not _amount(offer.get("price")) or not offer.get("requires", {}) is Dictionary:
				return "Invalid stock, price or requirements at %s." % key
			if offer.has("buyback") and (not _amount(offer.buyback) or offer.buyback > offer.price):
				return "Buyback must be positive and no higher than the sale price at %s." % key
		for item in recipes:
			var recipe = recipes[item]
			if not _item(w,item) or not _only(recipe, ["count","ingredients","requires"]) or not _amount(recipe.get("count")) or not recipe.get("requires", {}) is Dictionary:
				return "Each recipe at %s needs a known output and positive integer quantity." % key
			if not recipe.get("ingredients") is Dictionary or recipe.ingredients.is_empty() or recipe.ingredients.has(item):
				return "Supply ingredients distinct from the recipe output at %s." % key
			for input in recipe.ingredients:
				if not _item(w,input) or not _amount(recipe.ingredients[input]):
					return "Use positive integer quantities of existing ingredients at %s." % key
	return ""

## The graph owns condition validation and indexes every referenced record.
static func edges(w: Dictionary) -> Array:
	var result = []
	var cfg = w.get("exchange", {})
	if cfg.has("currency"):
		result.append({"table":"items","id":cfg.currency,"path":"exchange.currency"})
	for id in cfg.get("caps", {}):
		result.append({"table":"items","id":id,"path":"exchange.caps." + id})
	for key in cfg.get("stations", {}):
		var parts = str(key).split(".")
		var path = "exchange.stations." + key
		result.append({"table":parts[0],"id":parts[1],"path":path})
		var station = cfg.stations[key]
		for group in ["offers","recipes"]:
			for item in station.get(group, {}):
				var at = path + "." + group + "." + item
				result.append({"table":"items","id":item,"path":at})
				for input in station[group][item].get("ingredients", {}):
					result.append({"table":"items","id":input,"path":at + ".ingredients." + input})
	return result

static func rules(w: Dictionary) -> Array:
	var result = []
	var stations = w.get("exchange", {}).get("stations", {})
	for key in stations:
		for group in ["offers","recipes"]:
			for item in stations[key].get(group, {}):
				var record = stations[key][group][item]
				if record.has("requires"):
					result.append({"requires":record.requires,"path":"exchange.stations.%s.%s.%s.requires" % [key, group, item]})
	return result

static func initial(w: Dictionary) -> Dictionary:
	var result = {}
	var stations = w.get("exchange", {}).get("stations", {})
	for key in stations:
		var stock = {}
		for id in stations[key].get("offers", {}):
			stock[id] = int(stations[key].offers[id].stock)
		result[key] = {"stock":stock,"till":int(stations[key].get("till", 0))}
	return result

static func valid(w: Dictionary, saved: Variant) -> bool:
	var stations = w.get("exchange", {}).get("stations", {})
	if not saved is Dictionary or saved.size() != stations.size():
		return false
	for key in stations:
		var market = saved.get(key)
		if not _only(market, ["stock","till"]) or not _amount(market.get("till"),0) or not market.get("stock") is Dictionary:
			return false
		var offers = stations[key].get("offers", {})
		if offers.is_empty() and market.till != stations[key].get("till",0):
			return false
		if market.stock.size() != offers.size():
			return false
		for item in offers:
			var count = market.stock.get(item)
			if not _amount(count,0) or (not offers[item].has("buyback") and count > offers[item].stock):
				return false
	return true

static func compatible(old: Dictionary, new_world: Dictionary, remaps: Dictionary) -> bool:
	if old.has("exchange") != new_world.has("exchange"):
		return false
	if not old.has("exchange"):
		return true
	var a = old.exchange
	var b = new_world.exchange
	var renamed = remaps.get("items", {})
	if a.get("currency") != b.get("currency") or renamed.has(a.get("currency")) or initial(old) != initial(new_world):
		return false
	for id in b.get("caps", {}):
		if b.caps[id] < a.get("caps", {}).get(id,LIMIT):
			return false
	for key in a.get("stations", {}):
		var ref = str(key).split(".")
		if remaps.get(ref[0],{}).has(ref[1]):
			return false
		for id in a.stations[key].get("offers", {}):
			if renamed.has(id) or (a.stations[key].offers[id].has("buyback") and not b.stations[key].offers[id].has("buyback")):
				return false
	return true

static func capacity_error(w: Dictionary, inventory: Dictionary) -> String:
	var caps = w.get("exchange", {}).get("caps", {})
	for id in caps:
		if inventory.get(id,0) > caps[id]:
			return "You can carry at most %d %s." % [caps[id],w.items[id].name]
	return ""

static func has_station(w: Dictionary, table: String, id: String) -> bool:
	return w.get("exchange", {}).get("stations", {}).has(table + "." + id) and Modules.enabled(w, "inventory")

static func _access(state, table: String, id: String) -> String:
	if not has_station(state.world,table,id):
		return "No exchange available."
	var data = state.data
	if data.hp <= 0 or not data.talk.is_empty():
		return "You cannot trade or craft right now."
	var locations = data.sim.actors if table == "actors" and data.has("sim") else state.world[table]
	if locations[id].zone != data.zone:
		return "This station is somewhere else."
	return state.explain(state.world[table][id].get("requires", {}))

static func _quote(state, key: String, action: String) -> Dictionary:
	var cfg = state.world.exchange
	var station = cfg.stations[key]
	var market = state.data.markets[key]
	var parts = action.split(":")
	if parts.size() != 2 or parts[0] not in ["buy","sell","craft"]:
		return {"reason":"Unknown action."}
	var verb = parts[0]
	var item = parts[1]
	var entry = station.get("recipes" if verb == "craft" else "offers",{}).get(item,{})
	if entry.is_empty() or (verb == "sell" and not entry.has("buyback")):
		return {"reason":"This offer is unavailable."}
	var reason = state.explain(entry.get("requires",{}))
	var items = state.world.items
	var inventory = state.data.inventory
	var delta = {}
	var label = ""
	if verb == "craft":
		var costs = PackedStringArray()
		for input in entry.ingredients:
			delta[input] = -int(entry.ingredients[input])
			costs.append("%d %s" % [entry.ingredients[input],items[input].name])
		delta[item] = int(entry.count)
		label = "Craft %d %s · %s" % [entry.count,items[item].name,", ".join(costs)]
	else:
		var buy = verb == "buy"
		var price = int(entry.price if buy else entry.buyback)
		delta[item] = 1 if buy else -1
		delta[cfg.currency] = -price if buy else price
		var stock = market.stock[item] - delta[item]
		var till = market.till - delta[cfg.currency]
		if reason.is_empty():
			if stock < 0:
				reason = "Sold out."
			elif till < 0:
				reason = "The seller has insufficient funds."
			elif stock > LIMIT or till > LIMIT:
				reason = "Station limit reached."
		label = "%s %s · %d %s · %d in stock · %d held" % [verb.capitalize(),items[item].name,price,items[cfg.currency].name,market.stock[item],inventory.get(item,0)]
	if reason.is_empty():
		var caps = cfg.get("caps",{})
		for id in delta:
			var total = inventory.get(id,0) + delta[id]
			if total < 0:
				reason = "Need %d %s (have %d)." % [-delta[id],items[id].name,inventory.get(id,0)]
				break
			if total > caps.get(id,LIMIT):
				reason = "You can carry at most %d %s." % [caps.get(id,LIMIT),items[id].name]
				break
	return {"action":action,"label":label,"reason":reason,"delta":delta}

static func rows(state, table: String, id: String) -> Array:
	if not has_station(state.world,table,id):
		return []
	var key = table + "." + id
	var station = state.world.exchange.stations[key]
	var reason = _access(state,table,id)
	var actions = []
	for item in station.get("offers",{}):
		actions.append("buy:" + item)
		if station.offers[item].has("buyback"):
			actions.append("sell:" + item)
	for item in station.get("recipes",{}):
		actions.append("craft:" + item)
	var result = []
	for action in actions:
		var quote = _quote(state,key,action)
		quote.erase("delta")
		if not reason.is_empty():
			quote.reason = reason
		result.append(quote)
	return result

static func transact(state, table: String, id: String, action: String) -> String:
	var reason = _access(state,table,id)
	if not reason.is_empty():
		return reason
	var key = table + "." + id
	var quote = _quote(state,key,action)
	if not quote.reason.is_empty():
		return quote.reason
	# Inventory and equipment are committed together by State. Only the selected
	# market is copied, preserving snapshots used by the route explorer.
	var before = state.data
	state.data = before.duplicate()
	state.data.equipped = before.equipped.duplicate()
	reason = state.apply_effects({"items":quote.delta})
	if not reason.is_empty():
		state.data = before
		return reason
	if not action.begins_with("craft:"):
		var item = action.get_slice(":",1)
		var market = before.markets[key].duplicate(true)
		market.stock[item] -= quote.delta[item]
		market.till -= quote.delta[state.world.exchange.currency]
		state.data.markets = before.markets.duplicate()
		state.data.markets[key] = market
	return ""
