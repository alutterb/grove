extends SceneTree
## godot --headless --fixed-fps 60 --script tests/playable_test.gd
const Store=preload("res://addons/grove/workspace.gd")
const Playable=preload("res://runtime/playable.gd")
const State=preload("res://runtime/state.gd")
const Migration=preload("res://runtime/migration.gd")
var checks=0
var failures=0
var slot="user://playable_%d.json"%OS.get_process_id()

func check(ok:bool,label:String)->bool:
	checks+=1
	if not ok:
		failures+=1
		push_error(label)
	return ok

func _init():
	run.call_deferred()

func world()->Dictionary:
	var w=Store.blank()
	w.zones.dock={"name":"Dock","style":"empty"}
	w.actors.captain={"name":"Captain","zone":"main","pos":[1,1],"dialogue":"hello","yaw":"east","scale":-2}
	w.enemies.gull={"name":"Gull","zone":"dock","pos":[4,4],"yaw":30,"scale":0}
	w.props.crate={"name":"Crate","kind":"crate","zone":"main","pos":[2,2],"scale":0,"yaw":[1]}
	w.props.case={"name":"Case","kind":"pickup","zone":"main","pos":[-2,2],"item":"fuse","count":2.5}
	w.props.gate={"name":"Gate","kind":"portal","zone":"main","pos":[3,0],"to":"dock","requires":{"flags":{"metCaptain":true},"xp":5}}
	w.items.fuse={"name":"Fuse","kind":"key"}
	w.quests.rescue={"name":"Rescue","stages":{"find":"Find the crew."},"end":[]}
	w.dialogue.hello={"speaker":"captain","text":"Ahoy.","choices":[
		{"label":"Aye.","effects":{"flags":{"metCaptain":true,"deck.hand":true},"quests":{"rescue":"find"},"items":{"fuse":1},"skills":{"magic":1,"speech":0.5},"xp":2.5}},
		{"label":"Later.","requires":{"quests":{"rescue":"sailing"}},"effects":{"quests":{"rescue":"sailing"}}}]}
	return w

func run():
	effects()
	placement()
	migration()
	await restart()
	print("Playable · %d checks, %d failures"%[checks,failures])
	quit(int(failures>0))

func effects():
	var w=world()
	var authored=w.duplicate(true)
	var play=Playable.world(w)
	check(w==authored,"Interpreting leaves the authored world untouched")
	var choice=play.dialogue.hello.choices[0].effects
	check(choice=={"flags":{"metCaptain":true},"quests":{"rescue":"find"},"items":{"fuse":1},"skills":{}},"Keep the effect entries the game can apply · "+str(choice))
	check(play.props.gate.requires=={"flags":{"metCaptain":true}},"Drop requirement groups the game cannot check")
	check(not play.props.case.has("count"),"Drop a pickup count the game cannot grant")
	var state=State.new()
	state.reset(play)
	check(not state.interact("gate").is_empty(),"The gate starts locked")
	check(state.begin("hello")=="" and state.choose(0)=="","A camel-case flag applies with the rest of the effect")
	check(state.data.flags.get("metCaptain")==true and state.data.quests.get("rescue")=="find" and state.data.inventory.get("fuse")==1,"Flag, quest and item change together")
	check(state.data.xp==0 and state.data.skills==State.INITIAL_SKILLS,"Unsupported skill and XP entries change nothing")
	check(state.begin("hello")=="" and state.choose(1)=="","A requirement on an unknown stage is dropped")
	check(state.interact("gate")=="" and state.data.zone=="dock","The flag opens the gate")
	check(state.save_game(slot)=="","Save a camel-case flag")
	var loaded=State.new()
	loaded.reset(play)
	check(loaded.load_game(slot)=="" and loaded.data.flags.get("metCaptain")==true,"Load a camel-case flag")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(slot))

func placement():
	var play=Playable.world(world())
	var captain=play.actors.captain
	check(not captain.has("yaw") and not captain.has("scale"),"An actor ignores a text facing and a negative size")
	check(play.enemies.gull.yaw==30 and not play.enemies.gull.has("scale"),"An enemy keeps its facing and ignores a zero size")
	check(not play.props.crate.has("yaw") and not play.props.crate.has("scale"),"A prop ignores unusable transforms")
	var paged=Playable.prop(play,"crate",world().props.crate)
	check(not paged.has("yaw") and not paged.has("scale"),"A paged prop reads the same way")

func migration():
	var old=world()
	old.scripts={"idle":{}}
	var next=old.duplicate(true)
	next.enemies.Gull_2={"name":"Gull","hp":250000}
	next.enemies.wisp={"hp":0.5}
	next.simulation={"start":1500,"streaming":{"enabled":true,"extent":3000}}
	next.actors.scout={"zone":"dock","pos":[-2000,1700],"elevation":400}
	next.quests.rescue.erase("end")
	next.goals={"Sail":{"name":"Sail"}}
	var authored=next.duplicate(true)
	var prepared=Migration.prepare(old,next)
	if not check(prepared.has("world"),"Prepare a migration across partial records · "+str(prepared.get("error",""))):return
	var link=prepared.world.migrations.back()
	check(link.add_enemies.Gull_2==250000 and link.add_enemies.wisp==0 and link.add_goals,"Carry enemy health in save units")
	check(link.sim.start==60 and link.sim.added.scout.pos==[-2000,1700] and link.sim.added.scout.elevation==400,"Keep distant spawns and start at the requested time of day")
	check(Store.Graph.errors(prepared.world).is_empty(),"The approved world passes Grove's checks")
	var kept=prepared.world.duplicate(true)
	kept.erase("migrations")
	check(kept==authored and next==authored,"The migrated world keeps the authored records")
	check(Migration.prepare(old,next,{"enemies":{"gull":"Gull.2"}}).has("error"),"A remap still needs a record ID")

func restart():
	var w=world()
	var game=preload("res://runtime/game.gd").new()
	root.add_child(game)
	game.boot(w)
	await physics_frame
	var hash=game.state._world_hash
	check(hash==Migration.fingerprint(w),"The save identity is the authored world")
	game._on_command("restart",null)
	await physics_frame
	check(game.state._world_hash==hash,"Restart keeps the save identity")
	game.free()
