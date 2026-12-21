extends SceneTree
## Headless accelerated campaign, real per-slot files, private test prefix.
const State = preload("res://runtime/state.gd")
const Saves = preload("res://runtime/saves.gd")
const Simulation = preload("res://runtime/simulation.gd")
const Migration = preload("res://runtime/migration.gd")
const Store = preload("res://addons/grove/workspace.gd")
const Brief = preload("res://addons/grove/brief.gd")
const English = preload("res://addons/grove/english.gd")
const Graph = preload("res://addons/grove/graph.gd")
const COMMANDS = """Name save slot 1 Dawn. Name save slot 2 Dusk.
Keep 3 autosaves. Autosave every 2 minutes. Autosave on travel."""
const SPEC = {"slots":["Dawn","Dusk"],"autosaves":3,"interval":120,"travel":true}
var prefix = "user://saves_%d_%d_" % [OS.get_process_id(),Time.get_ticks_usec()]
var files = {}
var count = 0
var failures = 0

func check(ok: bool, label: String):
	count += 1
	if not ok:
		failures += 1
		printerr("FAILED ", label)

func _write(path: String, text: String):
	var f = FileAccess.open(path,FileAccess.WRITE)
	f.store_string(text)
	f.close()

func _author():
	var seed = Store.blank()
	check(not Saves.enabled(seed) and Saves.config(seed).interval == 0, "Inactive by default")
	var result = Brief.compile(COMMANDS,seed)
	check("world" in result and result.world.get("saves") == SPEC, str(result.get("error","Save brief")))
	if not result.has("world"): return
	var w = result.world
	var plan = English.plan("Rename save slot 1 to Earlier\nDisable autosaves", w)
	var edited = Store.apply(w,plan)
	check("world" in edited and edited.world.saves == {"slots":["Earlier","Dusk"],"autosaves":0,"interval":0,"travel":false}, "Rename without shifting indices")
	check(w.saves == SPEC and not seed.has("saves"), "Immutable drafts")
	var cleared = Store.apply(w,English.plan("Reset save settings",w))
	check(cleared.has("world") and not cleared.world.has("saves"), "Restore original configuration")
	for sample in [["Keep 4 autosaves",4,120,false],["Autosave every 45 seconds",3,45,false],["Autosave on travel",3,0,true],["Keep 4 autosaves\nKeep 0 autosaves",0,0,false],
			["Autosave on travel\nDisable autosaves\nAutosave every 2 minutes",3,120,false],["Autosave on travel\nDisable autosaves\nAutosave on travel",3,0,true],["Autosave on travel\nKeep 4 autosaves",4,0,true]]:
		var chosen=Store.apply(seed,English.plan(sample[0],seed))
		check(chosen.has("world") and chosen.world.saves=={"slots":[],"autosaves":sample[1],"interval":sample[2],"travel":sample[3]},sample[0]+" · "+str(chosen))
		if not chosen.has("world"): continue
		var timer=Saves.new()
		var session=State.new()
		session.reset(chosen.world)
		timer.reset(session,prefix)
		check(timer.due(120,true)==(sample[1]>0),"Trigger after "+sample[0])
	for command in ["Keep 7 autosaves", "Autosave every 4 seconds", "Name save slot 1 dusk", "Autosave every 70 minutes"]:
		check(English.plan(command,w).has("ops"),"Keep "+command)
	for command in ["Name save slot 4 Duplicate"]:
		check(English.plan(command,w).has("error"), "Reject "+command)
	for bad in [null,[],{"slots":[""]},{"slots":["A","a"]},{"slots":[1]},{"slots":["A".repeat(33)]},{"slots":["a\nb"]},{"path":"free"},{"autosaves":1.5},{"interval":3},{"interval":7},{"travel":"no"},{"autosaves":true}]:
		var invalid = seed.duplicate(true)
		invalid.saves = bad
		check(Graph.errors(invalid).is_empty(),"Keep settings "+str(bad))

func _fixture() -> Dictionary:
	var w = Store.blank()
	w.title = "Estuary"
	w.saves = SPEC.duplicate(true)
	w.zones.harbor = {"name":"Harbor"}
	w.simulation = {"start":0,"rate":1,"step":1,"factions":true}
	w.factions = {"guild":{"name":"Guild","drift":2,"links":{"port":50}},"port":{"name":"Port"}}
	w.quests.trip = {"name":"Shipping","stages":{"begun":"Deliver","done":"Delivered"},"end":["done"]}
	w.actors.keeper = {"name":"Keeper","pos":[6,2],"zone":"main","dialogue":"hello","patrol":[[5,1],[7,2]]}
	w.dialogue.hello = {"speaker":"keeper","text":"Welcome","choices":[]}
	w.props.out = {"name":"Out","kind":"portal","zone":"main","pos":[4,0],"to":"harbor"}
	w.props.home = {"name":"Home","kind":"portal","zone":"harbor","pos":[4,0],"to":"main"}
	w.items.arc = {"kind":"weapon","name":"Arc","value":10,"weapon":{"type":"bolt","magazine":6,"reserve":22}}
	w.items.token = {"kind":"key","name":"Token"}
	w.props.case = {"name":"Box","kind":"pickup","item":"token","pos":[1,0],"zone":"main"}
	w.enemies.scout = {"name":"Scout","hp":80,"zone":"main","pos":[0,-10]}
	w.enemies.guard = {"name":"Guard","hp":4,"zone":"main","pos":[-5,-10]}
	w.builds = {"budget":4,"step":20,"profiles":{"pilot":{"name":"Pilot","skills":{"repair":3}}}}
	w.goals = {}
	w.goals.route = {"name":"Route","steps":[{"on":"collect","target":"case","label":"Take token"},{"on":"talk","target":"keeper","label":"Tell keeper"}],"effects":{"xp":20,"quests":{"trip":"done"}}}
	return w

func _upgrade(w: Dictionary) -> Dictionary:
	var remap = {"actors":{"keeper":"curator"},"quests":{"trip":"voyage"},"items":{"token":"badge"},"factions":{"guild":"union"},"enemies":{"scout":"lookout"},"props":{"case":"chest"}}
	var next = w.duplicate(true)
	for table in remap:
		for key in remap[table]:
			next[table][remap[table][key]] = next[table][key]
			next[table].erase(key)
	next.dialogue.hello.speaker = "curator"
	next.props.chest.item = "badge"
	next.goals.route.steps[0].target = "chest"
	next.goals.route.steps[1].target = "curator"
	next.goals.route.effects.quests = {"voyage":"done"}
	next.saves.slots[0] = "Before the voyage"
	var first = Migration.prepare(w,next,remap)
	check(first.has("world"),str(first.get("error","First upgrade")))
	if not first.has("world"): return {}
	next = first.world.duplicate(true)
	next.factions.visitors = {"name":"Visitors"}
	next.actors.pier = {"name":"Pier","pos":[5,1],"zone":"harbor"}
	next.enemies.drone = {"name":"Drone","hp":60,"zone":"harbor","pos":[1,2]}
	var second = Migration.prepare(first.world,next)
	check(second.has("world"),str(second.get("error","Second upgrade")))
	return second.get("world",{})

func _start(w: Dictionary, s, slots):
	s.reset(w)
	slots.reset(s,prefix)
	for row in slots.rows(s): files[row.path] = true

func _matches(snapshot: Dictionary, actual: Dictionary) -> bool:
	# JSON represents coordinate integers as doubles. Compare positions at
	# the precision of the engine's world vectors. Allow one picosecond of
	# decimal roundoff on wait timers. Compare other fields exactly.
	var saved = snapshot.duplicate(true)
	var loaded = actual.duplicate(true)
	for record in [saved,loaded]:
		for actor in [record] + record.sim.actors.values():
			actor.pos = Vector2(actor.pos[0],actor.pos[1])
	for id in saved.sim.actors:
		if not loaded.sim.actors.has(id): return false
		if absf(loaded.sim.actors[id].wait - saved.sim.actors[id].wait) > 1e-12: return false
		loaded.sim.actors[id].wait = saved.sim.actors[id].wait
	return saved == loaded

func _campaign():
	var w = _fixture()
	var issues = Graph.errors(w)
	check(issues.is_empty(),str(issues))
	var slots = Saves.new()
	var s = State.new()
	_start(w,s,slots)
	var rows = slots.rows(s)
	var dawn = rows[0].path
	var dusk = rows[1].path
	check(rows.size() == 5 and rows[2].auto and not rows[1].valid, "Separate empty rows")
	check(not slots.due(119.99) and slots.due(0.01) and not slots.due(0), "Interval, no double event")
	check(s.select_build("pilot",{"combat":1,"repair":3}) == "", "Custom allocation")
	check(s.interact("case") == "" and s.data.goals.route == 1, "Partial objective")
	check(s.apply_effects({"items":{"arc":1},"flags":{"active":true},"quests":{"trip":"begun"}}) == "" and s.use_item("arc") == "", "Quest, flags and equipment")
	check(s.attack("scout") == "" and s.attack("guard") == "", "Injured and defeated entities")
	s.data.ammo.arc.loaded = 4
	check(s.save_game(dawn) == "", "Manual checkpoint")
	var original = FileAccess.get_file_as_string(dawn)
	var sim = Simulation.new()
	sim.setup(s)
	var n = 0
	var paths = []
	var reached = {}
	for day in 30:
		for second in 1440:
			sim.tick(1.0,{},Vector2.ZERO)
			if slots.due(1.0):
				var target = slots.next_auto(s)
				if paths.size() < 3: paths.append(target)
				check(paths[n%3] == target and s.save_game(target) == "", "Automatic rotation %d"%n)
				n += 1
		check(s.interact("out" if day%2 == 0 else "home") == "" and slots.due(0,true), "Travel trigger")
		var destination = slots.next_auto(s)
		check(destination == paths[n%3] and s.save_game(destination) == "", "Travel rotation")
		n += 1
		reached[s.data.zone] = true
		var snapshot = s.data.duplicate(true)
		s = State.new()
		slots = Saves.new()
		_start(w,s,slots)
		var latest = slots.rows(s)[2]
		check(latest.path == destination and latest.valid and latest.backup and s.load_game(latest.path) == "" and _matches(snapshot,s.data), "Restore day %d from newest slot"%[day+1])
		sim.setup(s)
	check(n == 390 and reached.size() == 2 and s.data.sim.minute == 43200 and s.data.rep == {"guild":1440,"port":720},"720 simulated hours and 390 writes")
	check(s.save_game(dusk) == "" and FileAccess.get_file_as_string(dawn) == original, "Manual files unaffected")
	var end = s.data.duplicate(true)
	var next = _upgrade(w)
	if next.is_empty(): return
	check(Graph.errors(next).is_empty(),str(Graph.errors(next)))
	var unapproved = next.duplicate(true)
	unapproved.title = "Another project"
	_start(unapproved,s,slots)
	check(slots.rows(s)[0].path != dawn and not slots.rows(s)[0].valid, "Unapproved worlds have isolated slots")
	_start(next,s,slots)
	rows = slots.rows(s)
	check(rows[0].path == dawn and rows[0].label == "Before the voyage" and rows[0].valid, "Stable lineage after rename")
	check(s.load_game(dawn) == "" and s.data.sim.minute == 0 and s.data.rep.union == 0 and s.data.inventory.badge == 1, "Earlier manual save upgrades")
	check(s.load_game(rows[2].recover) == "" and s.data.zone == "harbor" and s.data.quests.voyage == "begun", "Older automatic backup upgrades")
	check(s.load_game(dusk) == "" and s.data.sim.minute == 43200 and s.data.rep == {"union":1440,"port":720,"visitors":0}, "Faction relationships")
	check(s.data.sim.actors.curator == end.sim.actors.keeper and s.data.sim.actors.pier.zone == "harbor","Moving actor and newly introduced actor")
	check(s.data.dead.guard and s.data.enemy_hp.lookout == end.enemy_hp.scout and s.data.enemy_hp.drone == 60, "Entity continuity")
	check(s.data.inventory == {"badge":1,"arc":1} and s.data.equipped.weapon == "arc" and s.data.build == end.build and s.data.ammo == end.ammo, "Equipment, ammo, inventory and skills")
	check(s.data.flags.active and s.data.taken.chest and s.interact("chest") != "", "Collected remains collected")
	check(s.talk_to("curator") == "" and s.data.quests.voyage == "done" and s.data.goals.route == 2 and s.data.xp == 20, "Complete migrated quest")
	check(s.save_game(dusk) == "" and s.load_game(dusk) == "" and s.data.talk == "hello" and s.talk_to("curator") == "" and s.data.xp == 20, "No repeated rewards")
	check(s.load_game(dusk+".bak") == "" and s.data.goals.route == 1 and s.data.quests.voyage == "begun", "Previous revision recoverable")
	print("Campaign • 43,200 simulation ticks, 720 game hours, 30 fresh sessions, %d autosaves, two approved upgrades" % n)

func _recovery():
	var w = Store.blank()
	w.saves = {"slots":["../Camp"],"travel":true,"autosaves":1}
	var s = State.new()
	var slots = Saves.new()
	_start(w,s,slots)
	var path = slots.rows(s)[0].path
	check(not "Camp" in path and not slots.due(1000) and slots.due(0,true), "No paths from names, travel-only")
	check(s.save_game(path) == "", "Initial write")
	var legacy = JSON.parse_string(FileAccess.get_file_as_string(path))
	legacy.erase("header")
	legacy.erase("stamp")
	_write(path,JSON.stringify(legacy))
	check(s.load_game(path) == "", "CP01–04 envelope remains readable")
	s.data.xp = 5
	check(s.save_game(path) == "", "Save after legacy read")
	var current = FileAccess.get_file_as_string(path)
	var previous = FileAccess.get_file_as_string(path+".bak")
	_write(path+".tmp","{")
	_write(path+".bak.tmp","{")
	check(s.load_game(path) == "" and s.data.xp == 5 and s.load_game(path+".bak") == "" and s.data.xp == 0,"Interrupted staging preserves both committed files")
	var broken = JSON.parse_string(current)
	broken.stamp += 1
	_write(path,JSON.stringify(broken))
	check("checksum" in s.load_game(path) and s.data.xp == 0, "Header damage rejected atomically")
	_write(path,"{")
	var row = slots.rows(s)[0]
	check(not row.valid and row.backup and s.load_game(row.recover) == "" and s.data.xp == 0, "Recover damaged primary")
	check(s.save_game(path) == "" and FileAccess.get_file_as_string(path+".bak") == previous, "Keep valid backup when replacing damage")
	DirAccess.remove_absolute(path)
	DirAccess.remove_absolute(path+".bak")
	_write(path+".tmp",current)
	row = slots.rows(s)[0]
	check(row.backup and row.recover == path+".tmp" and s.load_game(row.recover) == "" and s.data.xp == 5, "First write interrupted before commit")
	check(s.save_game(path) == "" and FileAccess.get_file_as_string(path+".bak") == current, "Rescue orphan before replacing it")
	check(DirAccess.make_dir_absolute(path+".tmp") == OK, "Inject blocked staging path")
	s.data.xp = 10
	check(s.save_game(path) != "" and s.load_game(path) == "" and s.data.xp == 5,"I/O failure preserves committed state")
	DirAccess.remove_absolute(path+".tmp")

func _pack_lanes():
	var old = Store.blank()
	old.theme.erase("voice")
	old.theme.erase("notes")
	old.lore = {"facts":{}}
	old.saves = {"slots":["Before"],"autosaves":1,"travel":true}
	var revised = old.duplicate(true)
	revised.saves.slots[0] = "After"
	var approved = Migration.prepare(old, revised)
	check("world" in approved, "Approve label change")
	if not approved.has("world"): return
	var packed = approved.world.duplicate(true)
	packed.erase("lore")
	var source = old.duplicate(true)
	source.erase("lore")
	var from_hash = Migration.fingerprint(source)
	var target = Migration.fingerprint(packed)
	check(from_hash == Migration.fingerprint(old, true) and target == Migration.fingerprint(revised,true), "Pack excludes author lore")
	check(Migration.save_family(packed,target) == from_hash, "Packed slot lineage uses the stripped fingerprint")
	var s = State.new()
	var slots = Saves.new()
	_start(source,s,slots)
	var path = slots.rows(s)[0].path
	s.data.xp = 3
	check(s.save_game(path) == "", "Packed source slot")
	_start(packed,s,slots)
	var row = slots.rows(s)[0]
	check(row.label == "After" and row.path == path and s.load_game(row.path) == "" and s.data.xp == 3, "Packed slot survives upgrade")

	check(s.save_game(path) == "" and s.save_game(slots.next_auto(s)) == "", "Write both slot kinds on updated world")
	_start(source,s,slots)
	var previous = slots.rows(s)[0]
	check(not previous.valid and not previous.writable and previous.backup and s.load_game(previous.recover) == "", "Downgrade can recover earlier backup but cannot replace the new slot")
	check(slots.next_auto(s) == "", "Do not overwrite a newer version's autosave")

func _initialize():
	_author()
	_pack_lanes()
	_recovery()
	_campaign()
	for path in files:
		for extension in ["",".tmp",".bak",".bak.tmp"]:
			if FileAccess.file_exists(path+extension): DirAccess.remove_absolute(path+extension)
	print("SAVES TESTS • %d checks, %d failures" % [count,failures])
	quit(1 if failures else 0)
