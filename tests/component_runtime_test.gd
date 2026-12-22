extends SceneTree
## Logical transactions, save compatibility and the ordinary paged player.
const Game=preload("res://runtime/game.gd")
const State=preload("res://runtime/state.gd")
const Migration=preload("res://runtime/migration.gd")
const Graph=preload("res://addons/grove/graph.gd")
const Store=preload("res://addons/grove/workspace.gd")
const Parts=preload("res://runtime/partitions.gd")
const ShaderHost=preload("res://runtime/component_shader.gd")
var count=0
var failures=0
var folder="user://component-test-%d-%d"%[OS.get_process_id(),Time.get_ticks_usec()]
var slot=folder+"/save.json"
var path=folder+"/field.json"

func _initialize():
	call_deferred("_run")

func check(ok:bool,label:String)->bool:
	count+=1
	if not ok:
		failures+=1
		push_error("Component runtime #%d · %s"%[count,label])
	return ok

func world()->Dictionary:
	var w=Store.blank()
	w.title="Tuning room"
	w.spawn=[0,6]
	w.zones.loft={"name":"Loft","style":"empty"}
	w.props={
		"dial":{"name":"Dial","kind":"sphere","zone":"main","pos":[0,2]},
		"reed":{"name":"Reed","kind":"box","zone":"main","pos":[8,1]},
		"remote":{"name":"Remote","kind":"sphere","zone":"loft","pos":[0,0]},
		"exit":{"name":"Exit","kind":"portal","zone":"main","pos":[-6,3],"to":"loft","arrival":[0,4],"requires":{"flags":{"open":true}}},
		"back":{"name":"Back","kind":"portal","zone":"loft","pos":[-2,1],"to":"main","arrival":[0,6]}
	}
	w.components={"tuner":{
		"params":{"increment":2},
		"state":{"pulse":0,"age":0},
		"use":{"pulse":"pulse + increment", "flag_open":"pulse + increment >= 4", "heal":"11", "speed":"1.5"},
		"tick":{"age":"age + dt"},
		"look":{"red":"pulse / 4","green":"0.05","blue":"0.7","glow":"age * 0.02"}}}
	w.bindings={"dial":{"component":"tuner"},"reed":{"component":"tuner","params":{"increment":1}},"remote":{"component":"tuner"}}
	return w

func logic(w):
	var s=State.new()
	s.reset(w)
	if not check(s.component_error.is_empty(), "Setup · "+s.component_error): return
	check(s.data.components.size()==3 and s.data.component_phase==0,"Independent instance per binding")
	check(s.interact("remote")!="" and s.interact("exit")!="","Normal location and lock checks still apply")
	s.data.hp=74
	check(s.interact("dial")=="" and s.data.hp==85,"Use a prop with no text or built-in effects")
	check(s.data.components.dial.values.pulse==2 and not s.data.flags.open,"Parallel assignments see old values")
	check(s.data.components.reed.uses==0 and s.data.components.remote.uses==0,"Distinct uses by stable prop ID")
	check(s.interact("reed")=="" and s.data.components.reed.values.pulse==1,"Instance parameter override")
	check(s.interact("dial")=="" and s.data.flags.open and s.data.hp==100,"Component opens a regular gate and healing is capped")
	s.data.component_phase=0.01
	check(s.tick_components()=="" and is_equal_approx(s.data.components.dial.values.age,State.COMPONENT_STEP),"Active-zone logical tick")
	check(s.data.components.remote.values.age==0,"Inactive scene freezes")
	check(s.interact("exit")=="" and s.data.zone=="loft" and s.data.component_phase==0,"Cross the gate and start a fresh substep")
	check(s.tick_components()=="" and is_equal_approx(s.data.components.remote.values.age,State.COMPONENT_STEP),"Resume in a second scene")
	check(is_equal_approx(s.data.components.dial.values.age,State.COMPONENT_STEP),"Previous scene stays frozen")
	check(is_equal_approx(s.components.speed(s.data),1.0),"Speed effects respect scene boundaries")
	check(s.interact("back")=="" and s.data.components.dial.values.pulse==4,"Return without losing branch progress")
	var conflict=w.duplicate(true)
	conflict.goals={"prize":{"name":"Prize","steps":[{"on":"interact","target":"dial","label":"Use Dial"}],"effects":{"xp":-1}}}
	s.reset(conflict)
	s.data.hp=68
	var before=s.data.duplicate(true)
	check(s.interact("dial")!="" and before==s.data,"Failed payout rolls back component state, HP, uses and flags")
	s.data.xp=2
	check(s.interact("dial")=="" and s.data.components.dial.uses==1 and s.data.xp==1 and s.data.hp==79,"Successful goal and component commit together")
	var overflow=w.duplicate(true)
	overflow.components.tuner.use.pulse="increment * 900000000"
	overflow.components.tuner.tick.age="increment * 900000000"
	s.reset(overflow)
	check(s.interact("dial")=="" and s.data.components.dial.values.pulse==1e9,"Runtime numeric limits clamp large outputs")
	check(s.tick_components()=="" and s.data.components.dial.values.age==1e9,"Clamp large outputs on fixed steps")
	s.reset(Store.blank())
	check(not s.data.has("components") and not s.data.has("component_phase"),"Blank project retains the legacy save schema")

# Godot converts JSON numbers to float. Compare the same canonical
# representation on each side, including nested arrays and dictionaries.
func canonical(d):
	return JSON.parse_string(JSON.stringify(d,"",true,true))

func save_and_migrate(w):
	var old=State.new()
	old.reset(w)
	old.data.hp=70
	old.data.component_phase=0.022
	check(old.interact("dial")=="" and old.tick_components()=="","Seed save")
	if not check(old.save_game(slot)=="","Write component state"):return
	var original=canonical(old.data)
	old.interact("dial")
	check(old.load_game(slot)=="" and canonical(old.data)==original,"Slot load returns instance and fractional phase")
	check(typeof(old.data.components.dial.uses)==TYPE_INT,"Integer use counter restored")
	var envelope=JSON.parse_string(FileAccess.get_file_as_string(slot))
	for fault in ["record","variable","extra","text","counter","fraction","negative","speed","phase","container"]:
		var payload=JSON.parse_string(envelope.payload)
		match fault:
			"record":payload.components.erase("remote")
			"variable":payload.components.dial.values.erase("pulse")
			"extra":payload.components.dial.values.other=0
			"text":payload.components.dial.values.pulse="7"
			"counter":payload.components.dial.uses=-1
			"fraction":payload.components.dial.uses=1.5
			"negative":payload.components.dial.time=-0.1
			"speed":payload.components.dial.speed=77
			"phase":payload.component_phase=State.COMPONENT_STEP
			"container":payload.components=[]
		var altered=envelope.duplicate(true)
		altered.payload=JSON.stringify(payload,"",true,true)
		altered.sha256=altered.payload.sha256_text()
		var file=FileAccess.open(folder+"/bad.json",FileAccess.WRITE)
		file.store_string(JSON.stringify(altered))
		file.close()
		check(old.load_game(folder+"/bad.json")!="" and canonical(old.data)==original,"Reject repaired-checksum save with corrupt "+fault)
	var revised=w.duplicate(true)
	revised.components.tuner.params.increment=5
	revised.components.tuner.use.heal="3"
	var current=State.new()
	current.reset(revised)
	check(current.load_game(slot)!="","Unapproved gameplay change leaves old save untouched")
	var approved=Migration.prepare(w,revised)
	if not check(approved.has("world"),"Approve tuning · "+approved.get("error","")):return
	current.reset(approved.world)
	check(current.load_game(slot)=="" and canonical(current.data)==original,"Compatible tuning preserves all instance data")
	check(current.interact("dial")=="" and current.data.components.dial.values.pulse==7 and current.data.hp==84,"Next interaction runs the revised formula")
	var annotated=w.duplicate(true)
	annotated.components.tuner.tests=[{"uses":1,"expect":{"pulse":2}}]
	check(Migration.fingerprint(w)==Migration.fingerprint(annotated) and annotated.components.tuner.has("tests"),"Editing test cases does not invalidate saves or mutate the definition")
	for mutation in ["detached","name","added","removed","component","renamed"]:
		var bad=w.duplicate(true)
		match mutation:
			"detached":bad.bindings.erase("dial")
			"name":
				bad.bindings.fork=bad.bindings.dial
				bad.bindings.erase("dial")
				bad.props.fork=bad.props.dial
				bad.props.erase("dial")
			"added":bad.components.tuner.state.fresh=0
			"removed":bad.components.tuner.state.erase("age")
			"component":
				bad.components.other=bad.components.tuner.duplicate(true)
				bad.bindings.dial.component="other"
			"renamed":
				bad.components.tuner.state.erase("age")
				bad.components.tuner.state.clock=0
		var result=Migration.prepare(w,bad)
		check(result.has("error") and "component" in result.error,"Refuse incompatible component change · "+mutation)

func frames(n:int):
	for i in n:await physics_frame

func key(code:Key,down:bool):
	var event=InputEventKey.new()
	event.keycode=code
	event.physical_keycode=code
	event.pressed=down
	Input.parse_input_event(event)
	Input.flush_buffered_events()

func physical(w):
	var paged=w.duplicate(true)
	paged.partition={"size":8,"cache":2,"prefetch":0,"page_kib":64}
	var issue=Store.export_world(paged,path)
	if not check(issue.is_empty(),"Save a partitioned study · "+issue):return
	var g=Game.new()
	g._world_path=path
	g.save_prefix=folder+"/automatic-"
	root.add_child(g)
	await frames(8)
	if not check(g._active and g.props.has("dial") and g.state.pinned.has("dial"),"Mount the bound prop from a page"):
		g.free()
		return
	var s=g.state
	check(g.target_id=="dial" and g.target_table=="props","A plain sphere is a keyboard target")
	check(s.data.components.dial.values.age>0 and s.data.components.remote.values.age==0,"Physical clock runs in current scene")
	if not check(g.props.dial.has_meta(ShaderHost.KEY),"Mount generated material"):
		g.free()
		return
	var mat=g.props.dial.get_meta(ShaderHost.KEY)
	check(mat.last.pulse==0 and mat.material!=g.props.reed.get_meta(ShaderHost.KEY).material,"Shared script, distinct materials")
	s.data.hp=50
	key(KEY_E,true)
	await physics_frame
	key(KEY_E,false)
	await frames(2)
	check(s.data.hp==61 and s.data.components.dial.uses==1,"E runs component logic")
	check(mat.last.pulse==2 and g.props.reed.get_meta(ShaderHost.KEY).last.pulse==0,"Use updates only the selected shader")
	g.open_panel("pause")
	var paused=s.data.duplicate(true)
	await frames(9)
	check(paused==s.data,"Player menu suspends simulation including component phase")
	g.open_panel("")
	check(g.quicksave(slot)=="","Save the hydrated game")
	var expected=s.data.duplicate(true)
	g.interact_id("dial","props")
	check(s.data.components.dial.uses==2 and s.data.flags.open,"Second action opens gate")
	check(g.quickload(slot)=="" and canonical(g.state.data)==canonical(expected),"Reload component state without a startup tick")
	check(g.props.dial.get_meta(ShaderHost.KEY).last.pulse==2,"Remount with the restored shader state")
	key(KEY_D,true)
	await frames(18)
	var velocity=g.player.velocity.x
	key(KEY_D,false)
	check(is_equal_approx(velocity,3.65*1.5),"Controller applies component speed · "+str(velocity))
	g._unmount("props","dial")
	check(not g.props.has("dial") and s.data.components.has("dial"),"Unmount retains game data")
	g._mount("props","dial")
	check(g.props.dial.get_meta(ShaderHost.KEY).last.pulse==2,"Reloading page uses restored state")
	g.boot(s.world)
	check(g.state.data.components.dial.uses==0 and g.props.dial.get_meta(ShaderHost.KEY).last.pulse==0,"Restart clears progress and resets visuals")
	g.free()

func _run():
	if not check(DirAccess.make_dir_absolute(folder)==OK,"Private test directory"):
		quit(1)
		return
	var w=world()
	var issues=Graph.errors(w)
	if check(issues.is_empty(),"Valid world · "+" / ".join(issues)):
		logic(w)
		save_and_migrate(w)
		await physical(w)
	var parts=Parts.directory(path)
	if DirAccess.dir_exists_absolute(parts):
		for name in DirAccess.get_files_at(parts):DirAccess.remove_absolute(parts.path_join(name))
		DirAccess.remove_absolute(parts)
	for name in DirAccess.get_files_at(folder):DirAccess.remove_absolute(folder.path_join(name))
	check(DirAccess.remove_absolute(folder)==OK,"Remove private test folder")
	print("Component runtime · %d checks, %d failures"%[count,failures])
	quit(int(failures>0))
