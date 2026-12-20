extends SceneTree
const State = preload("res://runtime/state.gd")
var checks = 0
var failures = 0
var slot = "user://test_%d.json" % OS.get_process_id()

func check(ok: bool, reason: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(reason)

func match_ok(error: String, reason: String) -> void:
	check(error.is_empty(), reason + ": " + error)

func _initialize() -> void:
	var w = {
		"version": 1, "title": "Test", "theme": {}, "start": "relay", "spawn": [0, 7],
		"zones": {"relay": {"name": "Relay"}, "bay": {"name": "Bay"}},
		"actors": {"mara": {"name": "Mara", "zone": "relay", "pos": [0, 0], "dialogue": "intro"}},
		"props": {
			"gate":{"zone":"relay","name":"Lift","pos":[1,1],"kind":"portal","to":"bay","arrival":[2,-4],"requires":{"flags":{"power":true}}},
			"box":{"zone":"relay","name":"Box","pos":[-1,1],"kind":"pickup","item":"fuse","count":2},
			"post":{"zone":"relay","name":"Post","pos":[5,5],"kind":"sign","text":"Go south"},
			"radio":{"zone":"relay","name":"Radio","pos":[3,1],"kind":"console","dialogue":"intro"}
		},
		"items":{
			"fuse":{"name":"Fuse","kind":"key"},
			"rifle":{"name":"Rifle","kind":"weapon","value":16},
			"coat":{"name":"Coat","kind":"armor","value":5},
			"tonic":{"name":"Tonic","kind":"heal","value":20}
		},
		"enemies":{"bot":{"name":"Bot","zone":"bay","pos":[1,2],"drops":{"tonic":1}}},
		"factions":{"union":{"name":"Union"}},
		"quests":{"flow":{"name":"Relay","stages":{"fix":"Find a fuse","end":"Done","alt":"Closed"},"end":["end","alt"]}},
		"dialogue":{
			"intro":{"speaker":"mara","text":"Help?", "choices":[
				{"label":"Fix","requires":{"items":{"fuse":2},"quests":{"flow":"fix"},"flags":{"power":false},"skills":{"repair":2},"rep":{"union":1}},
				"effects":{"items":{"fuse":-2,"rifle":1,"coat":1},"rep":{"union":2},"flags":{"power":true},"quests":{"flow":"end"},"xp":20},"next":"thanks"},
				{"label":"Accept","requires":{"quests":{"flow":"none"}},"effects":{"rep":{"union":1},"skills":{"repair":1},"quests":{"flow":"fix"}}},
				{"label":"Refuse","requires":{"quests":{"flow":"none"}},"effects":{"quests":{"flow":"alt"},"rep":{"union":-2}}}
			]},
			"thanks":{"speaker":"mara","text":"Thanks","choices":[]}
		}
	}
	var state = State.new()
	var original = w.duplicate(true)
	state.reset(w)
	check(state.data.hp == 100 and state.attack_damage() == 10 and state.armor_rating() == 0, "Start defaults")
	check(state.meets({"flags":{"power":false},"skills":{"repair":1},"quests":{"flow":"none"},"rep":{"union":0}}), "Missing flags = false, quest = none")
	check(not state.meets({"items":{"missing":0}}), "Unknown item fails closed")
	check(not state.interact("gate").is_empty() and state.data.zone == "relay", "Door requires power")
	check(not state.attack("bot").is_empty(), "No attacks across zones")
	match_ok(state.interact("post"), "Read a sign")
	match_ok(state.interact("radio"), "Use a dialogue prop")
	check(state.data.talk == "intro", "Prop opens conversation")
	check(not state.choose(-1).is_empty() and not state.choose(3).is_empty(), "Reject invalid choice indices")
	var locked = state.choose(0)
	check("Fuse" in locked and "repair" in locked.to_lower() and "Union" in locked and state.data.talk == "intro", "Explain all unmet conditions")
	match_ok(state.choose(1), "Accept")
	check(state.data.talk == "" and state.data.quests.flow == "fix" and state.data.rep.union == 1, "Journal and reputation advance")
	match_ok(state.interact("box"), "Collect")
	check(state.data.inventory.fuse == 2 and not state.interact("box").is_empty(), "No duplicate loot")
	var snapshot = state.data.duplicate(true)
	for fx in [
		{"quests":{"flow":"end"},"flags":{"power":true},"items":{"fuse":-3}},
		{"flags":{"bad":2}},{"items":{"missing":1}},{"rep":{"unknown":1}},{"skills":{"repair":-99}},
		{"unknown":{}},{"xp":-5},{"items":{"fuse":0.5}},{"quests":{"flow":"invalid"}}
	]:
		check(not state.apply_effects(fx).is_empty() and state.data == snapshot, "Atomic rejection of %s" % JSON.stringify(fx))
	match_ok(state.begin("intro"), "Reopen")
	match_ok(state.choose(0), "Complete")
	check(state.data.talk == "thanks" and state.data.quests.flow == "end" and state.data.rep.union == 3 and state.data.xp == 20, "Chain dialogue and trigger consequences")
	check(not state.data.inventory.has("fuse") and state.data.flags.power, "Consumed and paid")
	match_ok(state.begin(""), "Leave conversation")
	match_ok(state.interact("gate"), "Use portal")
	check(state.data.zone == "bay" and state.data.pos == [2,-4] and state.data.yaw == 0, "Portal arrival")
	match_ok(state.use_item("rifle"), "Equip")
	match_ok(state.use_item("coat"), "Equip armor")
	check(state.attack_damage() == 16 and state.armor_rating() == 5, "Gear modifies stats")
	match_ok(state.attack("bot"), "Wound")
	state.hurt(15)
	check(state.data.enemy_hp.bot == 24 and state.data.hp == 90, "Damage applied")
	match_ok(state.save_game(slot), "Save wounded enemy")
	match_ok(state.attack("bot"), "Wound again")
	match_ok(state.attack("bot"), "Kill")
	check(not state.attack("bot").is_empty() and state.data.dead.bot and state.data.inventory.tonic == 1, "Only one death reward")
	match_ok(state.use_item("tonic"), "Heal")
	check(state.data.hp == 100 and not state.data.inventory.has("tonic"), "Healing has a cap and consumed the tonic")
	match_ok(state.apply_effects({"items":{"rifle":-1}}), "Hand over equipped weapon")
	check(state.attack_damage() == 10 and state.data.equipped.weapon == "", "Lost weapon no longer equipped")
	match_ok(state.save_game(slot), "Save victory")
	match_ok(state.save_game(slot + ".copy"), "Save local copy")
	state.hurt(200)
	check(state.data.hp == 0 and not state.attack("bot").is_empty() and not state.interact("gate").is_empty(), "Fallen state blocks actions")
	match_ok(state.load_game(slot), "Restore latest save")
	check(state.data.zone == "bay" and state.data.flags.power and state.data.dead.bot and state.data.hp == 100, "Restore world, choices and combat")
	match_ok(state.load_game(slot + ".bak"), "Restore prior save")
	check(state.data.hp == 90 and state.data.enemy_hp.bot == 24 and state.attack_damage() == 16, "Backup retains prior state")
	match_ok(state.save_game(slot), "Rotate backup again")
	state.reset(JSON.parse_string(JSON.stringify(w)))
	match_ok(state.load_game(slot), "Hash consistent across JSON boundary")
	state.data.erase("zone")
	check(not state.save_game(slot).is_empty(), "Invalid local state cannot overwrite a valid save")
	match_ok(state.load_game(slot), "Can recover even if local keys changed")
	var result = state.data.duplicate(true)
	var envelope = JSON.parse_string(FileAccess.get_file_as_string(slot))
	for corrupt in [
		{"zone":"missing"},{"talk":"unknown"},{"equipped":{"weapon":"fuse","armor":"coat"}},
		{"skills":{}},{"rep":"oops"},{"hp":101},{"xp":-100},{"enemy_hp":{"bot":0}},
		{"dead":{"bot":true}},{"taken":{"gate":true}},{"inventory":{"fuse":-1}},{"pos":[11,47]},
		{"quests":{"flow":"invalid"}},{"flags":{"power":"true"}}
	]:
		var invalid = result.duplicate(true)
		invalid.merge(corrupt, true)
		envelope.payload = JSON.stringify(invalid)
		envelope.sha256 = envelope.payload.sha256_text()
		_write(slot, JSON.stringify(envelope))
		check(not state.load_game(slot).is_empty() and state.data == result, "Malformed save rejected %s" % JSON.stringify(corrupt))
	for broken in ["", "{", "[]", "null", "{}", JSON.stringify({"version":1,"world":envelope.world,"payload":"{}","sha256":"bad"})]:
		_write(slot, broken)
		check(not state.load_game(slot).is_empty() and state.data == result, "Corrupt save rejected")
	match_ok(state.save_game(slot), "Replace corrupt save")
	match_ok(state.load_game(slot + ".bak"), "Last valid backup still available")
	var changed = w.duplicate(true)
	changed.title = "Altered"
	state.reset(changed)
	check("revision" in state.load_game(slot) and state.data.zone == "relay", "World mismatch fails atomically")
	match_ok(state.begin("intro"), "Open alternate route")
	match_ok(state.choose(2), "Take alternate route")
	check(state.data.quests.flow == "alt" and not state.meets({"rep":{"union":0}}), "Negative reputation persists")
	check(w == original, "No mutations to authored world")
	for suffix in ["",".bak",".tmp",".copy",".copy.bak"]:
		if FileAccess.file_exists(slot + suffix):
			DirAccess.remove_absolute(slot + suffix)
	print("STATE TESTS • %d checks, %d failures" % [checks, failures])
	quit(0 if failures == 0 else 1)

func _write(path: String, body: String) -> void:
	var file = FileAccess.open(path, FileAccess.WRITE)
	file.store_string(body)
	file.close()
