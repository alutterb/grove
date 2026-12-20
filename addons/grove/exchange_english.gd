@tool
extends RefCounted
## Project-scoped station edits. Resolve IDs against the compiler's live draft.

static func _station(c, cfg: Dictionary, label: String) -> Dictionary:
	var ref = c._find(["actors","props"], label)
	if ref.is_empty():
		return {}
	var key = ref.table + "." + ref.id
	if not cfg.has("stations"):
		cfg.stations = {}
	if not cfg.stations.has(key):
		cfg.stations[key] = {"offers":{},"recipes":{}}
	var station = cfg.stations[key]
	station.merge({"offers":{},"recipes":{}})
	c.here = ref
	return station

static func _currency(c, cfg: Dictionary, label: String):
	var coin = c._id("items",label)
	if cfg.get("currency",coin) != coin:
		c._fail("Prices and the station till must use the project's currency.")
	cfg.currency = coin

static func _count(c, raw: String) -> int:
	if raw.length() > 10 or int(raw) > 1_000_000_000:
		c._fail("The maximum quantity or price is 1,000,000,000.")
		return 0
	return int(raw)

static func _ingredients(c, text: String) -> Dictionary:
	var ingredients = {}
	for cost in c._regex("\\s*(?:,\\s*(?:and\\s+)?|\\s+and\\s+)").sub(text,"\n",true).split("\n"):
		var m = c._match("([0-9]+) (.+)",cost)
		if not m:
			c._fail("List each ingredient with its quantity, such as 2 Ore and 1 Glass.")
			return {}
		var id = c._id("items",m.get_string(2))
		if ingredients.has(id):
			c._fail("Combine duplicate ingredients into one quantity per item.")
			return {}
		ingredients[id] = _count(c,m.get_string(1))
	return ingredients

static func _apply(c, cfg: Dictionary, s: String) -> bool:
	var m = c._match("use (.+?) as (?:the )?currency",s)
	if m:
		cfg.currency = c._id("items",m.get_string(1))
		return true
	m = c._match("set (?:the )?inventory (?:cap|limit) (?:of|for) (.+?) to ([0-9]+)",s)
	if m:
		if not cfg.has("caps"):
			cfg.caps = {}
		cfg.caps[c._id("items",m.get_string(1))] = _count(c,m.get_string(2))
		return true
	m = c._match("remove (?:the )?inventory (?:cap|limit) (?:of|for) (.+)",s)
	if m:
		if not cfg.get("caps",{}).erase(c._id("items",m.get_string(1))):
			c._fail("No inventory limit is set for that item.")
		return true
	m = c._match("stock (.+?) with ([0-9]+) (.+?) (?:at|for) ([0-9]+) (.+?)(?: each)?",s)
	if m:
		var station = _station(c,cfg,m.get_string(1))
		var item = c._id("items",m.get_string(3))
		_currency(c,cfg,m.get_string(5))
		if not station.is_empty():
			var offer = station.offers.get(item,{})
			offer.stock = _count(c,m.get_string(2))
			offer.price = _count(c,m.get_string(4))
			station.offers[item] = offer
		return true
	m = c._match("give (.+?) a till of ([0-9]+) (.+)",s)
	if m:
		var station = _station(c,cfg,m.get_string(1))
		_currency(c,cfg,m.get_string(3))
		station.till = _count(c,m.get_string(2))
		return true
	m = c._match("let (.+?) buy (?:back )?(.+?) for ([0-9]+) (.+?)(?: each)?",s)
	if m:
		var station = _station(c,cfg,m.get_string(1))
		var item = c._id("items",m.get_string(2))
		_currency(c,cfg,m.get_string(4))
		if station.get("offers",{}).has(item):
			station.offers[item].buyback = _count(c,m.get_string(3))
		else:
			c._fail("Stock that item first, using zero stock if needed.")
		return true
	m = c._match("at (.+?)[,]? (?:craft|make) ([0-9]+) (.+?) from (.+)",s)
	if m:
		var station = _station(c,cfg,m.get_string(1))
		var item = c._id("items",m.get_string(3))
		if not station.is_empty():
			var recipe = station.recipes.get(item,{})
			recipe.count = _count(c,m.get_string(2))
			recipe.ingredients = _ingredients(c,m.get_string(4))
			station.recipes[item] = recipe
		return true
	m = c._match("require (.+?) to (buy|trade|craft) (.+?) at (.+)",s)
	if m:
		var station = _station(c,cfg,m.get_string(4))
		var group = "recipes" if m.get_string(2).to_lower() == "craft" else "offers"
		var item = c._id("items",m.get_string(3))
		if not station.get(group,{}).has(item):
			c._fail("Create the offer or recipe before setting its requirements.")
		elif m.get_string(1).to_lower() == "nothing":
			station[group][item].erase("requires")
		else:
			station[group][item].requires = c._clauses(m.get_string(1),false)
		return true
	m = c._match("remove (?:the )?(offer|recipe|buyback) for (.+?) (?:at|from) (.+)",s)
	if m:
		var station = _station(c,cfg,m.get_string(3))
		var what = m.get_string(1).to_lower()
		var group = "recipes" if what == "recipe" else "offers"
		var item = c._id("items",m.get_string(2))
		if not station.get(group,{}).has(item):
			c._fail("Unknown offer or recipe.")
		elif what == "buyback":
			if not station.offers[item].erase("buyback"):
				c._fail("There is no buyback for this offer.")
		else:
			station[group].erase(item)
			if station.offers.is_empty() and station.recipes.is_empty():
				cfg.stations.erase(c.here.table + "." + c.here.id)
		return true
	return false

static func parse(c, s: String) -> bool:
	if c._match("(?:clear|reset) (?:the )?exchange",s):
		c._project({"exchange":null})
		return true
	if s.get_slice(" ",0).to_lower() not in ["use","set","remove","stock","give","let","at","require"]:
		return false
	var cfg = c.draft.get("exchange",{}).duplicate(true)
	if not _apply(c,cfg,s):
		return false
	c._project({"exchange":cfg})
	return true
