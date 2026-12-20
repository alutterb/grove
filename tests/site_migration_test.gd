extends SceneTree
## A player saved in an entrance and a simulated actor saved on a hill must
## both resume safely. Changes are reviewed without reading the player's slot.
const Store = preload("res://addons/grove/workspace.gd")
const Brief = preload("res://addons/grove/brief.gd")
const State = preload("res://runtime/state.gd")
const Migration = preload("res://runtime/migration.gd")
const Terrain = preload("res://runtime/terrain.gd")
const Nav = preload("res://runtime/navigation.gd")
const RENAMES = {"zones":{"main":"market"},"props":{"atrium":"hall"}}
const BUILD = """Set the biome of Main to meadow.
Raise a hill named Ridge in Main at (24, 16) by 3 meters with radius 9.
Flatten a pad named Corner in Main at (-24, -20) to 2 meters with radius 6.
Flatten a pad named Path in Main at (-20, -20) to 0 meters with radius 4.
Build a gallery named Atrium at (0, 0). Give Atrium front and back doors.
Add a fluted urn named Vase at (12, 0)."""
const REPAINT = """Set the biome of Main to snow.
Paint a heath patch named Heather in Main at (24, 16) with radius 6.
Set the building style of Atrium to lodge. Disable occlusion on Atrium.
Color Atrium red. Finish Atrium with brushed brass.
Paint the trim of Atrium blue. Paint the roof of Atrium teal. Paint the floor of Atrium gold.
Give Vase detail distances of 8 and 24 meters."""
var checks = 0
var failures = 0
var slot = "user://site_migration_%d.json" % OS.get_process_id()

func check(ok:bool,label:String):
	checks+=1
	if not ok:
		failures+=1
		push_error(label)

func denied(w:Dictionary,edit:Dictionary,why:String,remaps:Dictionary={}):
	var result = Store.verify(edit)
	check(result.has("world"),"Valid edit for "+why+" "+result.get("error",""))
	if not result.has("world"): return
	var attempt = Migration.prepare(w,edit,remaps)
	check(why in attempt.get("error","") and "new run" in attempt.get("error",""),"Require new run for "+why+" "+str(Store.compare(w,edit)))

func obstructed(w:Dictionary)->bool:
	var state = State.new()
	state.reset(w)
	var nav = Nav.new()
	nav.setup(state)
	return not nav.clear(w.start,Vector2(0,3),Vector2(0,5))

func ground(w:Dictionary):
	for change in ["clear","slope","height","radius","position","kind","order","spacing","new"]:
		var edit = w.duplicate(true)
		var cfg = edit.zones.main.terrain
		match change:
			"clear": edit.zones.main.erase("terrain")
			"slope": cfg.slope = 30
			"height": cfg.features[0].height = 6
			"radius": cfg.features[0].radius = 7
			"position": cfg.features[0].pos[0] += 1
			"kind": cfg.features[0].kind = "basin"
			"order": cfg.features.reverse()
			"spacing": edit.simulation.streaming = {"enabled":true,"extent":256}
			"new": edit.zones.yard.terrain = {"biome":"snow"}
		denied(w,edit,"terrain")
	var edit = w.duplicate(true)
	edit.simulation.streaming = {"enabled":true,"extent":96}
	edit.zones.main.terrain.slope = 40.0
	edit.zones.main.terrain.features[0].height = 3
	edit.zones.main.terrain.features[0].pos = [24,16]
	edit.zones.main.terrain.features[0].id = "peak"
	check(Migration.prepare(w,edit).has("world"),"Larger extent at the same sampling step, explicit default slope and feature rename")

func buildings(w:Dictionary):
	check(not obstructed(w),"Saved entrance is initially passable")
	for change in [{"doors":["back"]},{"door_width":2.1},{"width":12},{"depth":7},{"height":5},{"partition":"along"},{"windows":false},{"roof":false}]:
		var edit = w.duplicate(true)
		edit.props.atrium.building.merge(change,true)
		if change.has("doors"): check(obstructed(edit),"Closing the entrance would put the save inside a wall")
		denied(w,edit,"building")
	for change in [{"zone":"yard"},{"pos":[1,0]},{"yaw":30}]:
		var edit = w.duplicate(true)
		edit.props.atrium.merge(change,true)
		denied(w,edit,"building")
	var edit = w.duplicate(true)
	edit.props.atrium = {"name":"Block","pos":[0,0],"zone":"main","kind":"box"}
	denied(w,edit,"building")
	edit.props.erase("atrium")
	check(Migration.prepare(w,edit).has("world"),"Removing an unreferenced shell frees the old floor")
	denied(edit,w,"building")
	edit = w.duplicate(true)
	edit.zones.library = {"name":"Library","terrain":{"biome":"heath"}}
	edit.props.extension = {"kind":"building","name":"Library","pos":[0,0],"zone":"library","building":{}}
	check(Store.verify(edit).has("world") and Migration.prepare(w,edit).has("world"),"New zones can have new ground and buildings")

func relocate(w:Dictionary)->Dictionary:
	var next = w.duplicate(true)
	next.start = "market"
	next.zones.market = next.zones.main
	next.zones.erase("main")
	next.props.hall = next.props.atrium
	next.props.erase("atrium")
	for p in next.props.values(): p.zone = "market"
	next.actors.guest.zone = "market"
	next.props.hall.building.doors.reverse()
	next.props.hall.building.door_width = 2.4
	next.props.hall.building.height = 4.0
	next.props.hall.pos = [0,0]
	next.props.hall.yaw = 0.0
	return next

func lane(w:Dictionary,revision:Dictionary,unsafe:Dictionary,packed:bool):
	var state = State.new()
	if packed:
		for v in [w,revision,unsafe]:
			v.theme.erase("notes")
			v.theme.erase("voice")
	state.reset(w)
	state.data.pos = [0.0,4.0]
	state.data.sim.actors.guest.pos = [24.25,16.0]
	state.data.sim.minute = 601.75
	var before = state.data.duplicate(true)
	check(state.save_game(slot)=="","Write a save in the doorway")
	var original = FileAccess.get_file_as_string(slot)
	state.reset(unsafe)
	var initial = state.data.duplicate(true)
	check(state.load_game(slot)!="" and state.data==initial,"Unsafe edit cannot inherit slot or alter a live session")
	state.reset(revision)
	check(state.load_game(slot)=="","Approved chain converts a saved session")
	before.zone = "market"
	before.sim.actors.guest.zone = "market"
	check(state.data==before,"Remap the player and simulated actor without moving them")
	check(not obstructed(revision),"The door remains walkable")
	var actor = Vector2(24.25,16)
	check(Terrain.height(w.zones.main,actor)==Terrain.height(revision.zones.market,actor),"Saved actor keeps the same ground height")
	check(FileAccess.get_file_as_string(slot)==original,"Loading leaves original slot intact")

func continuity(w:Dictionary):
	var repaint = Brief.compile(REPAINT,w)
	check(repaint.has("world"),repaint.get("error","Cosmetic edit"))
	if not repaint.has("world"): return
	var first = Migration.prepare(w,repaint.world)
	check(first.has("world"),first.get("error","Allow biome, paint, color, style, occlusion, finish and LOD edits"))
	if not first.has("world"): return
	var next = relocate(first.world)
	var before = next.duplicate(true)
	var approved = Migration.prepare(first.world,next,RENAMES)
	check(approved.has("world") and next==before,"Renaming a zone and a building together leaves the proposal intact")
	if not approved.has("world"): return
	var revision = JSON.parse_string(Store.encode(approved.world))
	check(Store.verify(revision).has("world") and revision.migrations.size()==2,"Reload both approvals")
	var unsafe = next.duplicate(true)
	unsafe.props.hall.building.doors = ["back"]
	denied(first.world,unsafe,"building",RENAMES)
	var moved = next.duplicate(true)
	moved.zones.market.terrain.features[0].pos[0] += 2
	denied(first.world,moved,"terrain",RENAMES)
	var extra = next.duplicate(true)
	extra.props.annex = {"kind":"building","name":"Annex","pos":[-12,0],"zone":"market","building":{}}
	denied(first.world,extra,"building",RENAMES)
	for packed in [false,true]:
		lane(w.duplicate(true),revision.duplicate(true),unsafe.duplicate(true),packed)

func _initialize():
	var start = Store.blank()
	start.zones.yard = {"name":"Yard"}
	start.actors.guest = {"name":"Guest","zone":"main","pos":[22,15]}
	start.simulation = {}
	var built = Brief.compile(BUILD,start)
	check(built.has("world"),built.get("error","Test site"))
	if built.has("world"):
		var original = built.world.duplicate(true)
		ground(built.world)
		buildings(built.world)
		continuity(built.world)
		check(original==built.world,"Original world is untouched")
	for suffix in ["",".bak",".tmp"]:
		if FileAccess.file_exists(slot+suffix): DirAccess.remove_absolute(slot+suffix)
	print("Site migration • %d checks, %d failures" % [checks,failures])
	quit(int(failures>0))
