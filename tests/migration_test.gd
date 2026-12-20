extends SceneTree
## No main game save is touched. Exercise both the editor and exported-game
## fingerprints and read/write actual version-1 slot envelopes.
const State = preload("res://runtime/state.gd")
const Migration = preload("res://runtime/migration.gd")
const Graph = preload("res://addons/grove/graph.gd")
const RENAMES = {
	"zones":{"hall":"atrium"}, "actors":{"guide":"curator"}, "props":{"case":"cache"},
	"enemies":{"bot":"watcher","scout":"drone"}, "items":{"blade":"sword"}, "factions":{"guild":"union"},
	"dialogue":{"brief":"hello"}, "quests":{"task":"search"}, "goals":{"route":"path"}
}
var slot = "user://migration_test_%d.json" % OS.get_process_id()
var count = 0
var failures = 0

func check(ok: bool, label: String) -> void:
	count += 1
	if not ok:
		failures += 1
		push_error(label)

func world() -> Dictionary:
	return {
		"version":1,"title":"Gallery","theme":{"mood":"neutral","notes":"draft","voice":"soft"},
		"start":"hall","spawn":[2,3],"zones":{"hall":{"name":"Hall"}},
		"props":{"case":{"name":"Case","kind":"pickup","item":"blade","zone":"hall","pos":[1,1]}},
		"actors":{"guide":{"name":"Rei","zone":"hall","pos":[4,1],"dialogue":"brief"}},
		"dialogue":{"brief":{"speaker":"guide","text":"Welcome","choices":[]}},
		"enemies":{"bot":{"name":"Bot","zone":"hall","pos":[6,3],"hp":8},
			"scout":{"name":"Scout","zone":"hall","pos":[9,5],"hp":50}},
		"items":{"blade":{"name":"Blade","kind":"weapon","value":12}},
		"factions":{"guild":{"name":"Guild"}},
		"quests":{"task":{"name":"Task","stages":{"find":"Search","end":"Done"},"end":["end"]}},
		"goals":{"route":{"name":"Route","steps":[
			{"on":"collect","target":"case","label":"Pick up the case"},
			{"on":"defeat","target":"bot","label":"Defeat the bot"},
			{"on":"talk","target":"guide","label":"Tell Rei"},
			{"on":"defeat","target":"scout","label":"Stop the scout"}],"effects":{"xp":15}}}
	}

func renamed_world() -> Dictionary:
	var w = world()
	for table in RENAMES:
		for id in RENAMES[table]:
			w[table][RENAMES[table][id]] = w[table][id]
			w[table].erase(id)
	w.start = "atrium"
	w.props.cache.item = "sword"
	w.actors.curator.dialogue = "hello"
	w.dialogue.hello.speaker = "curator"
	w.goals.path.steps[0].target = "cache"
	w.goals.path.steps[1].target = "watcher"
	w.goals.path.steps[2].target = "curator"
	w.goals.path.steps[3].target = "drone"
	for table in ["props","actors","enemies"]:
		for value in w[table].values():
			value.zone = "atrium"
	w.enemies.guard = {"name":"Guard","zone":"atrium","pos":[1,9],"hp":25}
	w.factions.council = {"name":"Council"}
	return w

func packed(w: Dictionary) -> Dictionary:
	var copy = w.duplicate(true)
	copy.theme.erase("notes")
	copy.theme.erase("voice")
	return copy

func _write(path: String, content: String) -> void:
	var f = FileAccess.open(path, FileAccess.WRITE)
	f.store_string(content)
	f.close()

func _populate(s) -> void:
	check(s.interact("case") == "" and s.use_item("blade") == "", "Collect and equip.")
	check(s.attack("scout") == "" and s.attack("bot") == "", "One enemy injured and another defeated.")
	check(s.apply_effects({"rep":{"guild":5},"flags":{"seen":true},"quests":{"task":"find"},"xp":10}) == "", "Set narrative state.")
	check(s.talk_to("guide") == "" and s.data.goals.route == 3, "Partial ordered objective and active line.")
	s.data.pos = [8.5,1.75]
	s.data.yaw = 0.35
	s.hurt(20)

func _initialize() -> void:
	var base = world()
	var renamed = renamed_world()
	check(Graph.errors(base).is_empty() and Graph.errors(renamed).is_empty(), "Valid source and target fixtures.")
	var a = base.duplicate(true)
	var b = renamed.duplicate(true)
	var first = Migration.prepare(base, renamed, RENAMES)
	check(first.has("world") and Graph.errors(first.world).is_empty(), "Approve all record types. " + first.get("error", ""))
	if not first.has("world"):
		quit(1)
		return
	check(base == a and renamed == b, "Approval leaves inputs untouched.")
	var next = first.world.duplicate(true)
	next.goals.path.steps[0].label = "Take the case"
	next.dialogue.hello.text = "Where have you been?"
	next.theme.notes = "an unreleased plan"
	next.enemies.drone.hp = 60
	var second = Migration.prepare(first.world, next)
	if second.has("error"):
		print(second.error)
		quit(1)
		return
	check(second.has("world") and second.world.migrations.size() == 2, "Stack two approved transitions.")
	var revision = JSON.parse_string(JSON.stringify(second.world, "", true, true))
	check(Graph.errors(revision).is_empty() and "unreleased" not in JSON.stringify(revision.migrations), "Chain survives JSON without private author notes.")
	for exported in [false,true]:
		var s = State.new()
		var v1 = packed(base) if exported else base
		var v2 = packed(first.world) if exported else first.world
		var v3 = packed(revision) if exported else revision
		s.reset(v1)
		_populate(s)
		check(s.save_game(slot) == "", "Write source revision.")
		var raw = FileAccess.get_file_as_string(slot)
		var snap = s.data.duplicate(true)
		s.reset(v2)
		check(s.load_game(slot) == "", "Forward upgrade in one step.")
		check(s.data.equipped.weapon == "sword" and s.data.inventory == {"sword":1} and s.data.taken == {"cache":true}, "Items, equipment and pickups are remapped together.")
		check(s.data.zone == "atrium" and s.data.pos == snap.pos and s.data.yaw == snap.yaw, "Current zone, position, yaw.")
		check(s.data.quests == {"search":"find"} and s.data.rep == {"union":5, "council":0}, "Faction, fresh reputation, quest state.")
		check(s.data.goals == {"path":3} and s.data.goals.path is int and s.data.talk == "hello" and s.data.flags.seen, "Active objective, line and flags.")
		check(s.data.enemy_hp == {"watcher":0,"drone":38,"guard":25} and s.data.dead == {"watcher":true}, "Defeated, injured and newly added enemies.")
		check(s.data.hp == 80 and s.data.xp == 10, "Health and unspent rewards.")
		check(s.save_game(slot+".mid") == "", "Intermediate save.")
		s.reset(v3)
		check(s.load_game(slot) == "" and s.data.enemy_hp.drone == 38 and s.data.goals.path == 3, "Chain from original.")
		var converted = s.data.duplicate(true)
		check(s.load_game(slot+".mid") == "" and s.data == converted, "Chain from intermediate save.")
		check(FileAccess.get_file_as_string(slot) == raw, "Migration never rewrites a save on load.")
		s.begin("")
		for n in 4:
			s.attack("drone")
		check(s.data.goals.path == 4 and s.data.xp == 25, "Continue to completion after migration.")
		check(s.save_game(slot) == "" and FileAccess.get_file_as_string(slot+".bak") == raw, "First new save preserves original slot.")
		check(s.load_game(slot) == "" and s.data.xp == 25 and s.data.goals.path == 4, "New revision round trip.")
		check(s.load_game(slot+".bak") == "" and s.data == converted, "Original backup continues to upgrade.")
		s.reset(v1)
		check(s.load_game(slot) != "" and s.load_game(slot+".bak") == "", "No implicit downgrade.")
		var stale = v3.duplicate(true)
		stale.title += " unapproved"
		s.reset(stale)
		var unchanged = s.data.duplicate(true)
		check("revision" in s.load_game(slot+".bak") and s.data == unchanged, "Stale chain is inert.")
		var later = stale.duplicate(true)
		later.title = "New line"
		var new_line = Migration.prepare(stale, later)
		check(new_line.world.migrations.size() == 1, "No accidental bridging of a missed approval.")
		s.reset(new_line.world)
		check(s.load_game(slot+".bak") != "", "New chain excludes approvals before a gap.")
		s.reset(v3)
		unchanged = s.data.duplicate(true)
		var envelope = JSON.parse_string(raw)
		envelope.sha256 = "broken"
		_write(slot+".bad",JSON.stringify(envelope))
		check("checksum" in s.load_game(slot+".bad") and s.data == unchanged, "Checksum enforced before conversion.")
		for change in [{"zone":"missing"}, {"inventory":{"blade":1, "sword":2}}, {"talk":2}, {"equipped":{}},
				{"goals":{"route":5}}, {"goals":{"route":0}}, {"goals":{"route":1.5}}, {"dead":{"bot":1}},
				{"rep":{"guild":2, "council":2}}, {"enemy_hp":{"bot":0,"scout":10,"guard":5}}]:
			var corrupt = snap.duplicate(true)
			corrupt.merge(change,true)
			envelope.payload = JSON.stringify(corrupt)
			envelope.sha256 = envelope.payload.sha256_text()
			_write(slot+".bad",JSON.stringify(envelope))
			check(s.load_game(slot+".bad") != "" and s.data == unchanged, "Reject invalid conversion. " + JSON.stringify(change))

	# Existing CP01 slots do not carry a goals field.
	var old = base.duplicate(true)
	old.erase("goals")
	var legacy = State.new()
	legacy.reset(old)
	var prior_hash = JSON.stringify(JSON.parse_string(JSON.stringify(old,"",true,true)),"",true,true).sha256_text()
	check(legacy._world_hash == prior_hash and not legacy.data.has("goals"), "Original CP01 hash and shape.")
	check(legacy.save_game(slot) == "", "Save CP01 shape.")
	var amended = Migration.prepare(old, base)
	legacy.reset(amended.world)
	check(legacy.load_game(slot) == "" and legacy.data.goals == {}, "Enable ordered goals on an existing save.")
	check(Migration.prepare(base,base).world == base, "No-op does not mint an approval.")
	check(Migration.prepare(base,renamed).has("error"), "A rename must be explicit.")
	for invalid in [{"items":{"blade":"missing"}},{"items":{"missing":"sword"}},{"items":{"blade":"blade"}},
			{"unknown":{"x":"y"}},{"items":{"x":"sword","blade":"sword"}},{"items":{"blade":"sword","sword":"blade"}},
			{"items":"string"},{"items":{"no spaces":"target"}},{"zones":{"hall":"atrium"}}]:
		check(Migration.prepare(base,renamed,invalid).has("error"), "Reject invalid rename " + JSON.stringify(invalid))
	var active = renamed.duplicate(true)
	active.items.blade = {"name":"Blade","kind":"weapon"}
	check(Migration.prepare(base,active,RENAMES).has("error"), "Reject a source ID still in use.")
	for field in ["item","pickup","hp","stage","terminal","event","length","target","missing"]:
		var invalid = base.duplicate(true)
		match field:
			"item": invalid.items.blade.kind = "key"
			"pickup": invalid.props.case.kind = "box"
			"hp": invalid.enemies.bot.hp = 2
			"stage": invalid.quests.task.stages.erase("find")
			"terminal": invalid.quests.task.end = []
			"event": invalid.goals.route.steps[0].on = "interact"
			"length": invalid.goals.route.steps.pop_back()
			"target": invalid.goals.route.steps[1].target = "scout"
			"missing": invalid.factions.erase("guild")
		check(Migration.prepare(base,invalid).has("error"), "Reject incompatible "+field)
	for mutation in [{"source":[]}, {"target":[1]}, {"remaps":{"items":[]}}, {"add_goals":1},
			{"add_enemies":{"test":-1}}, {"add_factions":["same","same"]}, {"extra":"x"}]:
		var invalid = revision.duplicate(true)
		invalid.migrations[0].merge(mutation,true)
		check(not Graph.errors(invalid).is_empty(), "Reject malformed metadata "+JSON.stringify(mutation))
	var discontinuous = revision.duplicate(true)
	discontinuous.migrations[1].source[0] = "0".repeat(64)
	check(not Graph.errors(discontinuous).is_empty(), "Reject out-of-order chain.")
	var history = base
	for i in Migration.MAX_LINKS:
		var update = history.duplicate(true)
		update.title = "Version " + str(i)
		history = Migration.prepare(history, update).world
	check(history.migrations.size() == Migration.MAX_LINKS and Migration.prepare(history,base).has("error"), "Bound the chain without silent eviction.")
	for suffix in ["", ".bad", ".mid", ".bak", ".mid.bak", ".tmp", ".mid.tmp"]:
		if FileAccess.file_exists(slot + suffix):
			DirAccess.remove_absolute(slot + suffix)
	print("Migration • %d checks, %d failures" % [count,failures])
	quit(0 if failures == 0 else 1)
