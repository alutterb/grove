extends SceneTree
## Exercise the stock player against a manifest, including save compatibility,
## a real keyboard walk across four disk boundaries and a corrupted future wall.
const Game = preload("res://runtime/game.gd")
const State = preload("res://runtime/state.gd")
const Store = preload("res://addons/grove/workspace.gd")
const Brief = preload("res://addons/grove/brief.gd")
const Migration = preload("res://runtime/migration.gd")
const Parts = preload("res://runtime/partitions.gd")

const GALLERY = """Call the game "Canvas".
Disable combat, inventory, progression and journal.
Enable world partitioning. Cache 1 world page. Prefetch 0 partition rings.
Set partition size to 16 meters.
Set the style of Main to oasis. Start in Main at (2, 4).
Add an industrial zone called Loft.
Add a key named Token. Add a pickup named Ticket in Main at (1, 2) for Token.
Add a portal named Entry in Main at (3, 2) to Loft at (2, 4).
Add a portal named Exit in Loft at (1, 2) to Main at (2, 4).
Add a fluted urn named Vessel in Loft at (3, 2).
Give Vessel 48 sides. Give Vessel detail distances of 5 and 12 meters.
Finish Vessel with weathered copper.
Set the text of Vessel to "Weather fills the bowl."
Add a goal named Visit: collect Ticket then enter Loft then use Vessel.
When Visit is complete set seen true.
When seen is true finish Vessel with polished jade marble."""
const TRAIL = """Call the game "Print Shop".
Enable world partitioning. Set partition size to 8 meters.
Cache 2 world pages. Prefetch 0 partition rings. Set the page budget to 64 KiB.
Enable navigation and streaming. Set cell size to 8 meters. Set active radius to 1 cell.
Prefetch 2 rings. Load 2 models per frame. Set world extent to 64 meters.
Start in Main at (4, 4).
Set the biome of Main to meadow.
Raise a hill named Crest in Main at (4, -28) by 3 meters with radius 32.
Flatten a pad named Top in Main at (4, -28) to 3 meters with radius 8.
Add a blue lantern named Blue in Main at (1, 2).
Add a sign named North in Main at (1, -12).
Set the text of North to "The print is uphill."
Add a tree named Pine in Main at (1, -20).
Add a wall named Panel in Main at (4, -28).
Set the text of Panel to "The exhibit continues outside."
To finish, use Panel."""

# Negative tests inspect exactly what the game would present. They avoid
# generating the intentional load failure line interpreted as a suite failure.
class Probe:
	extends "res://runtime/game.gd"
	var message := ""
	func _world_error(reason: String) -> void:
		message = reason

# Exercise the controller's validation boundary independently of file checks.
class InvalidPage:
	var failure := ""
	var record := {}
	func fetch(_id: String) -> Dictionary: return record
	func close(): pass

var count := 0
var failures := 0
var folder := "user://page-play-%d-%d" % [OS.get_process_id(), Time.get_ticks_usec()]
var slot := folder + "/slot.json"
var path := folder + "/game.json"

func check(ok: bool, label: String):
	count += 1
	if not ok:
		failures += 1
		push_error("Partition play #%d · %s" % [count,label])

func _initialize():
	call_deferred("_run")

func _wait(n: int):
	for i in n: await physics_frame

func _key(down: bool):
	var ev = InputEventKey.new()
	ev.keycode = KEY_UP
	ev.physical_keycode = KEY_UP
	ev.pressed = down
	Input.parse_input_event(ev)
	Input.flush_buffered_events()

func _save(w: Dictionary) -> bool:
	var problem = Store.export_world(w, path)
	check(not problem, "Publish manifest. " + problem)
	return not problem

func _launch(fault: bool = false):
	var g = Probe.new() if fault else Game.new()
	g._world_path = path
	g.save_prefix = folder + "/save-"
	root.add_child(g)
	await _wait(12)
	check(g._active and g.partition_error.is_empty(), "Boot player on disk")
	return g

func _static(w: Dictionary):
	var flat = w.duplicate(true)
	flat.erase("partition")
	var before = Migration.fingerprint(flat)
	check(not flat.has("simulation"), "Portal pages need no simulation clock")
	check(before == Migration.fingerprint(w), "Storage has no gameplay identity")
	check(Migration.fingerprint(flat,true) == Migration.fingerprint(w,true), "Packed save identity unchanged")
	var approval = Migration.prepare(flat, w)
	check(approval.has("world") and not approval.world.has("migrations"), "Pure conversion needs no migration")
	var state = State.new()
	state.reset(flat)
	check(state.save_game(slot) == "", "Create original single-file save")
	if not _save(w): return
	var g = await _launch()
	if not g._active:
		g.free()
		return
	var start = g.partition_stats()
	check(not g.sim and not g.stream and start.enabled, "Independent of simulation and model streaming")
	check(start.pages == 2 and start.reads == 1 and start.pinned == 2, "No payload read for the distant zone")
	check(not g.state.world.props.vessel.has("text") and not g.state.world.props.vessel.has("finish"), "Remote payload absent")
	check(g.state._world_hash == before and g.quickload(slot) == "", "Read prior save after partitioning")
	await _wait(4)
	g.interact_id("ticket", "props")
	check(g.state.data.taken.has("ticket") and g.partition_stats().pinned == 1, "Pickup releases payload")
	g.interact_id("entry", "props")
	await _wait(6)
	check(g._active and g.state.data.zone == "loft" and g.actors.is_empty(), "Portal arrived without optional modules")
	if not g._active:
		g.free()
		return
	check(g.partition_stats().resident == 1 and g.partition_stats().pinned == 2, "Bounded payload cache and independently pinned models")
	check(g.state.world.props.vessel == JSON.parse_string(Store.encode(w.props.vessel)), "Exact interactive record hydrated")
	check(g.props.has("vessel") and g.props.vessel.has_meta("grove_lod"), "Detailed mesh mounted")
	g.interact_id("vessel", "props")
	check(g.panel == "note" and g._log_entry == "Weather fills the bowl.", "Loaded note is readable")
	check(g.state.data.flags.get("seen",false), "Objective crosses two disk pages")
	g.open_panel("")
	check(g.quicksave(slot) == "", "Save while hydrated")
	var roundtrip = State.new()
	roundtrip.reset(flat)
	check(roundtrip.load_game(slot) == "" and roundtrip.data.flags.get("seen",false), "Read page save in original flat layout")
	g.interact_id("exit", "props")
	await _wait(5)
	check(g.state.data.zone == "main" and not g.props.has("ticket"), "Collected item stays gone after eviction")
	check(g.partition_stats().evictions >= 2 and g.partition_stats().pinned == 1, "Returning through the portal evicts the loft page")
	check(not g.state.world.props.vessel.has("text"), "Distant texture and text released")
	var next = w.duplicate(true)
	next.partition.size = 32
	next.partition.cache = 4
	next.partition.prefetch = 1
	check(Migration.fingerprint(next) == before, "Repartition preserves save family")
	if not _save(next):
		g.free()
		return
	g._on_command("restart", null)
	await _wait(5)
	check(g.partition_stats().capacity == 1 and g.state._world_hash == before, "Restart uses the original manifest")
	check(g.props.has("ticket") and g.state.data.taken.is_empty(), "Restart resets player state")
	g.free()
	g = await _launch()
	check(g.partition_stats().capacity == 4 and g.quickload(slot) == "", "Reopen picks up new layout and reads original slot")
	await _wait(8)
	check(g.state.data.zone == "loft" and g.state.data.flags.get("seen",false), "Rehydrate the saved location")
	check(g.partition_stats().worker_jobs > 0 and not g.stream, "Read-ahead is independent of simulation")
	g.free()
	var amended = next.duplicate(true)
	amended.props.vessel.text = "A revised description."
	check(Migration.fingerprint(amended) != before, "Offscreen content change affects save identity")
	if not _save(amended): return
	g = await _launch()
	check(g.quickload(slot) != "", "A content edit still requires approval")
	g.free()
	var migrated = Migration.prepare(next, amended)
	check(not migrated.has("error") and migrated.world.migrations.size() == 1, "One approved change")
	if migrated.has("error") or not _save(migrated.world): return
	g = await _launch()
	check(g.quickload(slot) == "", "Read a migrated page save")
	await _wait(8)
	check(g.state.world.props.vessel.get("text") == amended.props.vessel.text and g.state.data.flags.get("seen",false), "Updated offscreen record and original state")
	g.free()

func _invalid_payloads(w: Dictionary):
	if not _save(w): return
	var g = await _launch(true)
	if not g._active:
		g.free()
		return
	var compact = g.state.world.props.vessel
	var original = JSON.parse_string(Store.encode(w.props.vessel))
	var page = InvalidPage.new()
	g._pages.close()
	g._pages = page
	for bad in [{"mesh":"vase"},{"mesh":{"size":false}},{"color":"bad"},{"text":[]},{"finish":{"pattern":"invalid"}},{"lod":{"near":5,"far":3}},{"pos":[3,12]}]:
		page.record = original.duplicate(true)
		page.record.merge(bad,true)
		g.partition_error = ""
		g._active = true
		var returned = g._pin_record("vessel")
		if bad.has("mesh") or bad.has("pos"):
			check(returned.is_empty() and not g._active,"Reject index mismatch")
		else:
			check(not returned.is_empty() and g._active,"Load custom presentation fields")
			g._unpin("vessel")
			check(g.state.world.props.vessel==compact,"Return to the routing record")

	g.free()

func _walk(w: Dictionary, fault: bool):
	if not _save(w): return
	var index = Parts.read(path,true)
	if not index.has("pages"):
		check(false, "Routing index missing")
		return
	var g = await _launch(fault)
	if not g._active:
		g.free()
		return
	check(g.stream != null and g.partition_stats().reads == 1 and not g.props.has("panel"), "Only the starting cell was required at spawn")
	check(g.hud.waypoint.get("name") == "Panel", "Unloaded objective remains visible on the compass")
	check(not g.state.world.props.panel.has("text"), "No payload for a far collider")
	var page_path = Parts.blob_path(path,index.pages.panel.sha)
	var original = FileAccess.get_file_as_bytes(page_path)
	if fault:
		var f = FileAccess.open(page_path,FileAccess.WRITE)
		f.store_string("{}")
		f.close()
	var old = g.region
	var max_step := 0.0
	var prev: Vector3 = g.player.position
	_key(true)
	for i in 620:
		await physics_frame
		max_step = maxf(max_step,prev.distance_to(g.player.position))
		prev = g.player.position
		if g.partition_error: break
	_key(false)
	await _wait(8)
	if fault:
		var f = FileAccess.open(page_path,FileAccess.WRITE)
		f.store_buffer(original)
		f.close()
		check("props.panel" in g.partition_error and g.message == g.partition_error, "Report the exact blocked object")
		check(not g._active and g.panel == "error" and g.player.position.z > -27, "Stop before the missing collider")
		check(not g.props.has("panel") and not g.state.world.props.panel.has("text"), "No partial mount")
		check(g.quicksave(folder+"/invalid.json") != "" and not FileAccess.file_exists(folder+"/invalid.json"), "Cannot save an incomplete scene")
	else:
		var stats = g.partition_stats()
		check(g._active and g.region == old and max_step < 0.08, "No zone replacement or position jump")
		check(g.player.is_on_floor() and absf(g.player.position.y-3) < 0.1, "Ground matches the raised pad")
		check(g.player.position.z < -27 and g.player.position.z > -27.65, "A late-loaded wall blocks the player")
		check(not g.props.has("blue") and not g.state.world.props.blue.has("color"), "Release the original payload")
		check(stats.peak <= 2 and stats.reads == 4 and stats.pinned == g.props.size(), "Bounded reads and pins on a four-page walk")
		check(g.state.world.props.panel.text == w.props.panel.text, "Page provides the distant interaction")
		g.interact_id("panel","props")
		check(g.panel == "note" and g.state.data.goals.get("finish") == 1, "Interaction resolves across streaming and storage boundaries")
		print("Walk · %.1f m uphill · %d disk reads · %d peak resident · %d pinned" % [4-g.player.position.z,stats.reads,stats.peak,stats.pinned])
	g.free()
	await _wait(8)

func _run():
	if DirAccess.make_dir_recursive_absolute(folder) != OK:
		quit(1)
		return
	var gallery = Brief.compile(GALLERY,Store.blank())
	var trail = Brief.compile(TRAIL,Store.blank())
	check(gallery.has("world"),gallery.get("error","Compile non-simulated gallery"))
	check(trail.has("world"),trail.get("error","Compile streamed hill"))
	if gallery.has("world"):
		await _static(gallery.world)
		await _invalid_payloads(gallery.world)
	if trail.has("world"):
		await _walk(trail.world,false)
		await _walk(trail.world,true)
	var parts = Parts.directory(path)
	if DirAccess.dir_exists_absolute(parts):
		for file in DirAccess.get_files_at(parts): DirAccess.remove_absolute(parts.path_join(file))
		DirAccess.remove_absolute(parts)
	for file in DirAccess.get_files_at(folder): DirAccess.remove_absolute(folder.path_join(file))
	DirAccess.remove_absolute(folder)
	print("Partition play · %d checks, %d failures" % [count, failures])
	quit(1 if failures else 0)
