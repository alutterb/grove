extends SceneTree
## Build a console and give it a previously unseen design after linking it.
## Run the same script against the resulting PCK from outside the editor.
const SETUP="""Call the game "Link study".
Disable combat, inventory, journal and progression.
Start in Main at (0, 2).
Add a console named Station at (0, 0).
Add a goal named Listen: use Station.
When Listen is complete set heard true."""
const EDIT="""Copy the design of Lyra to Station.
Set the channel of part Diadem of Station to light.
Resize Station to 1.2 by 2 by 0.4 meters."""
func _initialize():call_deferred("_run")
func fail(reason:String):
	printerr(reason)
	quit(1)
func _run():
	var args=OS.get_cmdline_user_args()
	if FileAccess.file_exists("res://addons/grove/english.gd"):
		if args.size()!=1 or FileAccess.file_exists(args[0]):return fail("Choose a fresh PCK path.")
		var store=load("res://addons/grove/workspace.gd")
		var english=load("res://addons/grove/english.gd")
		var w=store.blank()
		var source=FileAccess.get_file_as_string("res://docs/measurements/05L-lyra-first.txt").replace("at (0, 0) with seed","at (-5, 0) with seed")
		var before={}
		for text in [SETUP,source,EDIT]:
			var r=store.apply(w,english.plan(text,w))
			if r.has("error"):return fail(r.error)
			w=r.world
			if not before:before=w.goals.duplicate(true)
		if w.goals!=before or w.props.station.kind!="console":return fail("Link changed during revision.")
		var issue=load("res://addons/grove/pack.gd").build(w,args[0])
		if issue:return fail(issue)
		print("Wrote standalone link study.")
		quit()
		return
	var game=load("res://main.tscn").instantiate()
	game.save_prefix="user://assembly-link-%d-"%Time.get_ticks_usec()
	root.add_child(game)
	for i in 20:await physics_frame
	var target=game.target_id
	var w=game.state.world
	if target!="station" or game.target_table!="props" or game.state.data.flags.get("heard",false):
		game.free()
		return fail("Expected inactive Station in view, got "+target)
	var mesh=game.props.station.get_node("Solid").mesh
	var triangles=mesh.get_faces().size()/3
	var key=InputEventKey.new()
	key.keycode=KEY_E
	key.pressed=true
	Input.parse_input_event(key)
	for i in 5:await physics_frame
	key.pressed=false
	Input.parse_input_event(key)
	await physics_frame
	var heard=game.state.data.flags.get("heard",false)
	var ok=heard and w.props.station.mesh.design.title=="Lyra" and triangles==5640 and w.props.station.kind=="console" and mesh.get_aabb().size.is_equal_approx(Vector3(1.2,2.0,0.4))
	print("ASSEMBLY_LINK ",JSON.stringify({"passed":ok,"target":target,"triangles":triangles,"flag":heard,"shape":w.props.station.mesh.design.title,"kind":w.props.station.kind,"commands":[SETUP,EDIT]}))
	game.free()
	quit(int(not ok))
