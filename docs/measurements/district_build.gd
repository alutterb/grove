extends SceneTree
## Generate or replay a district entirely through the ordinary offline English
## compiler. Run from GroveGodot with -- /absolute/output/directory [--replay].
const English = preload("res://addons/grove/english.gd")
const Store = preload("res://addons/grove/workspace.gd")
const Pack = preload("res://addons/grove/pack.gd")
const STYLES = ["studio","gallery","lodge","workshop"]
const PALETTE = ["#c27051","#5c9e9c","#e5ac54","#ce795c","#7699ad","#dea884"]
const START = """Name the game High Line.
Set the style of Main to industrial.
Set the mood to cozy.
Enable streaming.
Set the world extent to 272 meters.
Set the cell size to 8 meters.
Set the active radius to 2.
Set the prefetch radius to 3.
Load 8 models per frame.
Set the world partition size to 8 meters.
Set the page cache to 12 pages.
Prefetch 1 partition ring.
Set the clock to 09:00.
Set the clock rate to 1 minute per second.
Start in Main at (4, 76).
Build a 4 by 8 gallery staircase named South Stair at (4, 68) from elevation 0 to 4 facing north.
Build a 4 by 8 workshop ramp named North Ramp at (4, -68) from elevation 0 to 4 facing south.
"""
var started = Time.get_ticks_msec()
var folder: String
var replay := false
var world := Store.blank()
var audit := {"batches":[],"instructions":0,"operations":0}

func _spine() -> String:
	var out = START
	for i in 16:
		var z := 60 - 8*i
		var index := floori(i / 4.0)
		var style = STYLES[index]
		var tint = PALETTE[index]
		if i % 4 == 1:
			out += "Build an 8 by 8 %s tunnel named Passage%d at (4, %d) at elevation 0.\n" % [style,index,z]
			out += "Disable roof on Passage%d.\n" % index
			out += "Build an 8 by 8 %s room named Salon%d at (4, %d) at elevation 4.\n" % [style,index,z]
			out += "Paint Salon%d %s.\n" % [index,tint]
			out += "Add a gold lantern named Sconce%d at (1, %d) at elevation 4.\n" % [index,z]
			out += "Add a cyan lantern named Beacon%d at (7, %d) at elevation 0.\n" % [index,z]
		elif i % 4 == 3 and i < 15:
			out += "Build a 6 by 8 %s room named Arcade%d at (4, %d) at elevation 0.\n" % [style,index,z]
			out += "Disable roof on Arcade%d.\n" % index
			out += "Build a 6 by 8 %s deck named Terrace%d at (4, %d) at elevation 4.\n" % [style,index,z]
		else:
			out += "Build a 4 by 8 %s footbridge named Span%d at (4, %d) at elevation 4.\n" % [style,i,z]
			out += "Paint Span%d %s.\n" % [i,tint]
	return out

func _residents() -> String:
	var out = """Add an amber actor named Ari at (6, 46).
Make Ari patrol (6, 42) and (6, 46).
Set Ari's walking speed to 0.8.
"""
	for i in 79:
		var x = [-4,12,-20,28][i%4]
		var z = floori(i / 4.0)*16-152
		out += "Add a %s actor named Walker%d at (%d, %d).\n" % [PALETTE[i%6],i,x,z-3]
		out += "Make Walker%d patrol (%d, %d) and (%d, %d).\n" % [i,x,z+3,x,z-3]
	return out

func _street(n: int) -> String:
	# Two rows of 32 houses per edit. Keep the promenade open in the middle.
	var out := ""
	for j in 64:
		var col = j%32
		var row = 2*n + floori(j/32.0)
		var x = 4 + (col-16 if col < 16 else col-15)*16
		var z = row*16-184
		var i = 64*n+j
		var style = STYLES[(row+3*col)%4]
		var accent = PALETTE[(row+5*col)%6]
		for floor_no in 3:
			var id = "Block%dFloor%d" % [i,floor_no]
			out += "Build a 10 by 10 %s room named %s at (%d, %d) at elevation %d.\n" % [style,id,x,z,4*floor_no]
			if floor_no < 2:out += "Disable roof on it.\n"
			if floor_no == 1:out += "Paint it %s.\n" % accent
			if floor_no > 0:out += "Give it no doors.\n"
		out += "Add a teal antenna named Mast%d at (%d, %d) at elevation 12.\n" % [i,x+2,z+1]
		out += "Add a gold metal box named Vent%d at (%d, %d) at elevation 12.\n" % [i,x-3,z-2]
		out += "Add a %s sphere named Finial%d at (%d, %d) at elevation 12.\n" % [accent,i,x,z-3]
		out += "Add a tree named Grove%d at (%d, %d).\n" % [i,x+6,z+4]
		out += "Add a tree named Park%d at (%d, %d).\n" % [i,x-6,z-4]
		out += "Add a lantern named Entrance%d at (%d, %d).\n" % [i,x-2,z+6]
		out += "Add a wood crate named Delivery%d at (%d, %d).\n" % [i,x+3,z+6]
		out += "Add a barrel named Cask%d at (%d, %d).\n" % [i,x-2,z-6]
	return out

func _write(file: String, source: String) -> String:
	var f := FileAccess.open(folder.path_join(file),FileAccess.WRITE)
	if not f:return "Cannot write "+file
	f.store_string(source)
	f.close()
	return ""

func _batch(file: String, source: String) -> String:
	if replay:
		source = FileAccess.get_file_as_string(folder.path_join(file))
	else:
		var issue = _write(file,source)
		if issue:return issue
	var plan = English.plan(source,world)
	if plan.has("error"):return file+" · "+plan.error
	var applied = Store.apply(world,plan)
	if applied.has("error"):return file+" · "+applied.error
	world = applied.world
	var lines = source.split("\n",false).size()
	audit.instructions += lines
	audit.operations += plan.ops.size()
	audit.batches.append({"file":file,"sha256":source.sha256_text(),"instructions":lines,"ops":plan.ops.size()})
	print(file," · ",world.props.size()," props · ",Time.get_ticks_msec()-started," ms")
	return ""

func _build() -> String:
	var args = OS.get_cmdline_user_args()
	if args.is_empty() or not args[0].is_absolute_path():return "Supply an absolute output directory after --."
	folder = args[0]
	replay = args.has("--replay")
	if DirAccess.make_dir_recursive_absolute(folder.path_join("Streets")) != OK:return "Cannot create Streets directory"
	var issue = _batch("High-Line.txt",_spine())
	if issue:return issue
	issue = _batch("Streets/00-residents.txt",_residents())
	if issue:return issue
	for i in 12:
		issue = _batch("Streets/%02d-avenue.txt" % (i+1),_street(i))
		if issue:return issue
	audit.compile_ms = Time.get_ticks_msec()-started
	var base = folder.path_join("High-Line")
	issue = Store.export_world(world,base+".json")
	if issue:return issue
	var opened = Store.read_world(base+".json")
	if opened.has("error"):return opened.error
	if Store.Parts._canonical(opened.world) != Store.Parts._canonical(world):return "Exported world differs from the reviewed edits."
	audit.reopened = true
	audit.manifest = FileAccess.get_sha256(base+".json")
	issue = Pack.build(opened.world,base+".pck")
	if issue:return issue
	audit.pack = FileAccess.get_sha256(base+".pck")
	audit.build_ms = Time.get_ticks_msec()-started
	return _write("High-Line.build.json",JSON.stringify(audit,"  ")+"\n")

func _initialize() -> void:
	var issue = _build()
	if issue:push_error(issue)
	else:print("HIGH LINE · ",audit.instructions," instructions · ",audit.build_ms," ms")
	quit(int(not issue.is_empty()))
