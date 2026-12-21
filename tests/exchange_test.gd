extends SceneTree
## Run the exact documented project and attack stale quotes, balances and save boundaries.
const Game = preload("res://runtime/game.gd")
const Explorer = preload("res://addons/grove/explorer.gd")
const State = preload("res://runtime/state.gd")
const Exchange = preload("res://runtime/exchange.gd")
const Store = preload("res://addons/grove/workspace.gd")
const Graph = preload("res://addons/grove/graph.gd")
const English = preload("res://addons/grove/english.gd")
const Migration = preload("res://runtime/migration.gd")
const ADA = "actors.ada"
const BENCH = "props.bench"
var checks = 0
var failures = 0
var slot = "user://exchange-%s-%s.json" % [OS.get_process_id(),Time.get_ticks_usec()]

func expect(ok: bool, label: String):
	checks += 1
	if not ok:
		failures += 1
		printerr("FAILED ",label)

func edit(w: Dictionary, text: String) -> Dictionary:
	var plan = English.plan(text,w)
	return plan if plan.has("error") else Store.apply(w,plan)

func _initialize():
	call_deferred("_run")

func _run():
	var text = FileAccess.get_file_as_string("res://docs/EXCHANGE.md").get_slice("```text",1).get_slice("```",0)
	var result = edit(Store.blank(),text)
	expect(result.has("world"),result.get("error","documented project"))
	if result.has("world"):
		var w = result.world
		_writing(w)
		var state = State.new()
		state.reset(w)
		expect(state.data.has("markets"),"market reset")
		if state.data.has("markets"):
			_route(w,"maker",1,"research","observatory","school")
			_route(w,"host",2,"class","school","observatory")
			_accounting(w)
			_limits(w)
			_integrity(w)
			_explore(w)
			await _controller(w)
	for suffix in ["", ".bak",".tmp",".bak.tmp",".world"]:
		if FileAccess.file_exists(slot + suffix):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(slot + suffix))
	print("Exchange · %d checks · %d failures" % [checks,failures])
	quit(1 if failures > 0 else 0)

func _writing(w: Dictionary):
	var before = w.duplicate(true)
	expect(Graph.errors(w).is_empty(),"valid market")
	expect(Exchange.edges(w).size() == 9 and Exchange.rules(w).size() == 1,"station, currency, recipes and caps indexed")
	expect("exchange.stations.actors.ada" in Graph.references(w,"actors","ada"),"vendor indexed")
	expect("exchange.stations.props.bench.recipes.lens.ingredients.glass" in Graph.references(w,"items","glass"),"ingredient indexed")
	expect("exchange.stations.props.bench.recipes.lens.requires.items.frame" in Graph.references(w,"items","frame"),"gate indexed")
	for request in ["Stock Ada with 2 Coin at 1 Coin", "Stock Ada with 1 Glass at 0 Coin", "Let Ada buy Glass for 3 Coin", "At Bench craft 1 Lens from 2 Lens", "At Purse craft 1 Lens from 1 Glass", "Set the inventory cap of Lens to 0", "Remove Glass"]:
		expect(edit(w,request).has("world"),request)
	for request in ["Let Ada buy Frame for 1 Glass", "At Bench craft 1 Lens from 1 Glass and 2 glass", "Give Ada a till of 1000000001 Coin", "Require speech >= 2 to buy Lens at Ada"]:
		expect(edit(w,request).has("world"),request)
	for request in ["Remove the offer for Lens at Bench"]:
		expect(edit(w,request).has("error"),request)
	for cfg in [null,{},false,{"unknown":false},{"currency":"sand"},{"caps":{"coin":true}},{"stations":{"actors.ada":null}},
		{"stations":{1:{}}},{"stations":{"props.bench":{"recipes":{"lens":{"count":1,"ingredients":{}}}}}}]:
		var copy = w.duplicate()
		copy.exchange = cfg
		expect(Graph.errors(copy).is_empty(),"keep custom exchange " + str(cfg))
	var reset = edit(w,"Clear exchange\nAt Bench craft 2 Glass from 1 Frame")
	expect(reset.has("world") and not reset.world.exchange.has("currency"),"crafting without money")
	var changed = edit(w,"Stock Ada with 2 Glass at 4 Coin each\nRequire nothing to craft Lens at Bench")
	expect(changed.has("world") and Exchange.compatible(w,changed.world,{}) and Exchange.rules(changed.world).is_empty(),"change price and gate")
	expect(edit(w,"Remove the offer for Glass at Ada\nRemove the recipe for Lens at Bench").has("world"),"delete individual entries")
	expect(not Exchange.compatible(w,w,{"actors":{"ada":"new"}}),"reject unsafe ID migration")
	expect(w == before,"authoring preserves input")

func trade(state, action: String) -> String:
	return Exchange.transact(state,"actors","ada",action)

func craft(state) -> String:
	return Exchange.transact(state,"props","bench","craft:lens")

func _route(w: Dictionary, build: String, choice: int, ending: String, ally: String, rival: String):
	var state = State.new()
	state.reset(w)
	expect(state.select_build(build) == "","select " + build)
	var specialty = "repair" if build=="maker" else "speech"
	expect(state.skill(specialty)==3 and state.level()==1,"initial specialty")
	expect(state.interact("purse") == "" and state.talk_to("jo") == "" and state.choose(0) == "","start Focus")
	expect(state.skill(specialty)==4 and state.level()==2,"unlock perk")
	expect(state.talk_to("ada") == "" and trade(state,"buy:glass") == "","buy glass")
	expect(state.save_game(slot) == "","save after purchase")
	var snapshot = state.data.duplicate(true)
	expect(trade(state,"buy:glass") == "","buy remaining stock")
	state.reset(w)
	expect(state.load_game(slot) == "", "restore after purchase")
	for field in state.data:
		expect(state.data[field] == snapshot[field], "restore exact " + field)
	expect(trade(state,"buy:glass") == "" and trade(state,"buy:frame") == "","buy final materials")
	expect(state.data.markets[ADA].till == 11 and state.data.inventory.coin == 1,"currency conserved")
	expect(state.interact("bench") == "" and craft(state) == "","make a lens")
	expect(state.data.inventory == {"lens":1,"coin":1},"inputs consumed once")
	expect(state.talk_to("jo") == "" and state.choose(3-choice) != "","other skill gate blocks")
	expect(state.choose(choice) == "" and state.data.quests.focus == ending,"complete " + ending)
	expect(state.data.rep[ally] == 4 and state.data.rep[rival] == -2,"faction consequence")
	expect(state.data.inventory == {"coin":1},"hand in exactly once")
	expect(state.save_game(slot) == "","save consequence")
	state.reset(w)
	expect(state.load_game(slot) == "" and state.data.quests.focus == ending and state.data.rep[rival] == -2,"load consequence")
	expect(state.skill(specialty)==4 and state.level()==2,"perk survives restart without doubling")

func _accounting(w: Dictionary):
	var state = State.new()
	state.reset(w)
	expect(Exchange.rows(state,"actors","ada").size() == 3,"offers and buyback")
	var before = state.data.duplicate(true)
	for action in ["buy:glass","sell:frame","sell:glass","buy:coin","craft:lens","buy:glass:0","discard:glass"]:
		expect(trade(state,action) != "" and state.data == before,"reject unpaid or forged " + action)
	state.interact("purse")
	var prior = state.data
	var shown = Exchange.rows(state,"actors","ada").front()
	expect(shown.reason == "" and trade(state,shown.action) == "","quoted purchase")
	expect(prior.inventory.coin == 8 and prior.markets[ADA].stock.glass == 2,"branch isolation")
	expect(trade(state,"buy:glass") == "","buy last glass")
	before = state.data.duplicate(true)
	expect(trade(state,shown.action) != "" and state.data == before,"stale quote cannot overdraw stock")
	expect(craft(state) != "" and state.data == before,"missing ingredient")
	expect(trade(state,"sell:glass") == "" and state.data.inventory.coin == 5 and state.data.markets[ADA].till == 7 and state.data.markets[ADA].stock.glass == 1,"buyback transfers stock and currency")
	state.data.markets[ADA].till = 0
	before = state.data.duplicate(true)
	expect(trade(state,"sell:glass") != "" and state.data == before,"empty till blocks selling")
	state.data.sim.actors.ada.zone = "away"
	expect(trade(state,"buy:glass") != "","moving actor unavailable")
	state.data.sim.actors.ada.zone = "main"
	state.data.talk = "night"
	expect(trade(state,"buy:glass") != "","active dialogue")
	state.data.talk = ""
	state.data.hp = 0
	expect(trade(state,"buy:glass") != "","fallen player")
	state.reset(w)
	state.apply_effects({"items":{"frame":1,"glass":2,"lens":1}})
	before = state.data.duplicate(true)
	expect(craft(state) != "" and state.data == before,"cap preserves materials")
	expect(state.apply_effects({"items":{"lens":1},"rep":{"school":5}}) != "" and state.data == before,"cap rolls back entire effect")
	var gated = edit(w,"Require speech >= 2 and rep with School >= 2 to buy Glass at Ada")
	expect(gated.has("world"),"conditional offer")
	if gated.has("world"):
		state.reset(gated.world)
		state.select_build("host")
		state.interact("purse")
		expect(trade(state,"buy:glass") != "","reputation matters")
		state.apply_effects({"rep":{"school":2}})
		expect(trade(state,"buy:glass") == "","skill and reputation pass")
		state.apply_effects({"rep":{"school":-2}})
		expect(trade(state,"sell:glass") != "","buyback rechecks the same gate")

func _limits(w: Dictionary):
	var state = State.new()
	var changes = edit(w,"""Add an armor named Vest worth 2
Stock Ada with 0 Vest at 5 Coin each
Let Ada buy Vest for 2 Coin
Set the inventory cap of Coin to 8
Add a pickup named Bonus at (2,-2) for 1 Coin""")
	expect(changes.has("world"),"add equipment offer to live draft")
	if not changes.has("world"):
		return
	state.reset(changes.world)
	state.interact("purse")
	state.apply_effects({"items":{"vest":1}})
	state.use_item("vest")
	var snapshot = state.data.duplicate(true)
	expect(trade(state,"sell:vest") != "" and state.data == snapshot,"currency cap protects equipped copy")
	expect(state.interact("bonus") != "" and state.data == snapshot,"full inventory leaves pickup intact")
	expect(trade(state,"buy:glass") == "" and trade(state,"sell:vest") == "","sale succeeds after spending")
	expect(state.data.equipped.armor.is_empty() and state.data.markets[ADA].stock.vest == 1,"sold equipment unequipped")
	expect(trade(state,"buy:vest") == "" and state.data.inventory.vest == 1,"buy sold stock back")
	expect(state.data.inventory.coin == 3 and state.data.markets[ADA].till == 9,"round trip cannot create money")
	var recipe = edit(w,"Clear exchange\nAt Bench craft 2 Glass from 1 Frame")
	if recipe.has("world"):
		state.reset(recipe.world)
		state.apply_effects({"items":{"frame":1}})
		expect(Exchange.transact(state,"props","bench","craft:glass") == "" and state.data.inventory == {"glass":2},"standalone crafting")
	var off = edit(w,"Disable inventory")
	expect(off.has("world"),"disable inventory")
	if off.has("world"):
		state.reset(off.world)
		expect(Exchange.rows(state,"actors","ada").is_empty() and trade(state,"buy:glass") != "","disabled module hides and blocks station")

func _integrity(w: Dictionary):
	var state = State.new()
	state.reset(w)
	var clean = state.data.markets
	expect(Exchange.valid(w,clean),"valid fresh markets")
	for invalid in [null,{}, {"actors.ada":[]}, 1, [], "stock"]:
		expect(not Exchange.valid(w,invalid),"reject invalid saved shape")
	for bad in [-1,0.5,true,1_000_000_001,INF,NAN,"10"]:
		var saved = clean.duplicate(true)
		saved[ADA].till = bad
		expect(not Exchange.valid(w,saved),"invalid till " + str(bad))
		saved = clean.duplicate(true)
		saved[ADA].stock.glass = bad
		expect(not Exchange.valid(w,saved),"invalid stock " + str(bad))
	state.data.markets[ADA].stock.frame = 2
	expect(state.save_game(slot) != "","impossible stock rejected at save boundary")
	state.reset(w)
	state.data.inventory.lens = 2
	expect(state.save_game(slot) != "","over-cap inventory rejected at save boundary")
	var changed = w.duplicate(true)
	changed.exchange.stations[ADA].offers.glass.stock += 1
	expect(Migration.prepare(w,changed).has("error"),"migration prevents stock reset")
	state.reset(Store.blank())
	expect(not state.data.has("markets") and Exchange.rows(state,"actors","ada").is_empty(),"legacy projects untouched")

func _controller(w: Dictionary):
	var file = FileAccess.open(slot + ".world",FileAccess.WRITE)
	file.store_string(Store.encode(w))
	file.close()
	var game = Game.new()
	game._world_path = slot + ".world"
	game.save_prefix = slot + ".save"
	root.add_child(game)
	await process_frame
	await physics_frame
	await physics_frame
	game._on_command("build","maker")
	game.interact_id("ada")
	expect(game.panel == "" and game.station.is_empty(),"distant actor cannot open a station")
	game.interact_id("purse")
	expect(game.state.data.inventory.get("coin") == 8,"collect purse in controller")
	game.player.position = Vector3(-3,0,4)
	await physics_frame
	await physics_frame
	game.interact_id("ada")
	expect(game.panel == "exchange" and game.hud.deals.size() == 3,"vendor menu opens without dialogue")
	game._on_command("deal","buy:glass")
	game._on_command("deal","buy:glass")
	game._on_command("deal","buy:frame")
	expect(game.state.data.inventory.get("coin") == 1,"purchase through live menu")
	game._on_command("close",null)
	game._on_command("deal","sell:glass")
	expect(game.state.data.inventory.get("glass") == 2,"stale menu event denied")
	game.player.position = Vector3(3,0,4)
	await physics_frame
	await physics_frame
	game.interact_id("bench")
	expect(game.panel == "exchange" and game.hud.deals.size() == 1,"plain prop opens recipe menu")
	var key = InputEventKey.new()
	key.keycode = KEY_1
	key.pressed = true
	game._input(key)
	expect(game.state.data.inventory.get("lens") == 1,"keyboard crafts selected recipe")
	game._on_command("close",null)
	game.free()
	await process_frame

func _explore(w: Dictionary):
	var report = Explorer.explore(w)
	for target in ["focus.research","focus.class"]:
		expect(report.actions.has(target),"find a market route to " + target)
		if report.actions.has(target):
			var route = report.actions[target]
			var verified = Explorer.replay(w,route)
			expect(verified.error.is_empty() and verified.data.quests.focus == target.get_slice(".",1),"replay " + target)
		else:
			print(report.lines)
