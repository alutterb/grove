extends SceneTree
## godot --headless --fixed-fps 60 --script tests/playable_test.gd
const Store=preload("res://addons/grove/workspace.gd")
const Playable=preload("res://runtime/playable.gd")
const State=preload("res://runtime/state.gd")
const Migration=preload("res://runtime/migration.gd")
const Simulation=preload("res://runtime/simulation.gd")
const Rehearsal=preload("res://addons/grove/rehearsal.gd")
const Audit=preload("res://addons/grove/audit.gd")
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
	reshaping()
	migration()
	await saving()
	rewards()
	bound_props()
	await objectives()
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

func reshaping():
	var w=Store.blank()
	var mesh=preload("res://runtime/forge.gd").recipe("column")
	var panel={"name":"Panel","zone":"main","pos":[0,0],"box_size":[6,2,6],"solid":false}
	for kind in ["box","lantern","bridge","monolith"]:
		w.props[kind]=panel.merged({"kind":kind})
		w.props[kind+"_mesh"]=panel.merged({"kind":kind,"mesh":mesh})
	w.props.broken=panel.merged({"kind":"box","mesh":{"profile":"missing"}})
	var authored=w.duplicate(true)
	var props=Playable.world(w).props
	check(w==authored,"Reshaped records keep their authored geometry")
	var sized=props.keys().filter(func(id):return props[id].has("box_size")).map(func(id):return String(id))
	var open=props.keys().filter(func(id):return props[id].has("solid")).map(func(id):return String(id))
	sized.sort()
	open.sort()
	check(sized==["box","broken","monolith"],"Only a drawn box uses box dimensions · "+str(sized))
	check(open==["box_mesh","bridge_mesh","lantern_mesh","monolith_mesh"],"Only a drawn mesh can turn collision off · "+str(open))
	var state=State.new()
	var nav=preload("res://runtime/navigation.gd").new()
	var one=Store.blank()
	one.props.lamp=w.props.lantern
	state.reset(Playable.world(one))
	nav.setup(state)
	check(nav.clear("main",Vector2(-4,2),Vector2(4,2)) and not nav.clear("main",Vector2(-4,0),Vector2(4,0)),"Routes follow the lantern, not the old panel")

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
	check(link.add_enemies.Gull_2==250000 and link.add_enemies.wisp==1 and link.add_goals,"Carry enemy health in save units")
	check(link.sim.start==60 and link.sim.added.scout.pos==[-2000,1700] and link.sim.added.scout.elevation==400,"Keep distant spawns and start at the requested time of day")
	check(Store.Graph.errors(prepared.world).is_empty(),"The approved world passes Grove's checks")
	var kept=prepared.world.duplicate(true)
	kept.erase("migrations")
	check(kept==authored and next==authored,"The migrated world keeps the authored records")
	check(Migration.prepare(old,next,{"enemies":{"gull":"Gull.2"}}).has("error"),"A remap still needs a record ID")

func saving():
	var base=Store.blank()
	base.zones.dock={"name":"Dock"}
	base.items={"gun":{"name":"Gun","kind":"weapon","weapon":{"type":"bolt"}},"coin":{"name":"Coin","kind":"key"},"nut":{"name":"Nut","kind":"key"}}
	base.actors.ada={"name":"Ada","pos":[1,1],"zone":"main"}
	base.props.bench={"name":"Bench","kind":"crate","pos":[2,2],"zone":"main"}
	base.enemies.wisp={"name":"Wisp","pos":[5,5],"zone":"main"}
	base.simulation={}
	base.exchange={"currency":"coin","stations":{"props.bench":{"till":5,"offers":{"nut":{"stock":3,"price":1}}}}}
	var bench="exchange/stations/props.bench"
	var stop={"at":0,"zone":"main","pos":[1,8],"activity":"Rest ".repeat(40)}
	var step={"on":"talk","target":"ada"}
	# Each entry is [edits, expected substring in Playable.ignored(w) or "" when nothing is ignored].
	var cases=[
		[{},""],
		[{"items/gun/weapon/reserve":-1},"reserve"],[{"items/gun/weapon/magazine":-1},"magazine"],[{"items/gun/weapon/magazine":1e300},"magazine"],
		[{"enemies/wisp/hp":0},"hp"],[{"enemies/wisp/hp":0.5},"hp"],[{"enemies/wisp/hp":-3},"hp"],[{"enemies/wisp/hp":1e300},"hp"],
		[{"actors/ada/schedule":[stop]},""],[{"actors/ada/schedule":[stop.merged({"activity":5},true)]},"activity"],
		[{"actors/ada/reaction":stop.merged({"flag":"rain","value":false})},""],[{"actors/ada/mind":{"goals":{"rest":stop.merged({"priority":1})}}},""],
		[{"actors/ada/mind":{"trust":500}},"trust"],[{"actors/ada/mind":{"trust":-500}},"trust"],
		[{"actors/ada/pos":[0,-80]},""],[{"actors/ada/zone":"nowhere"},"missing zone"],[{"actors/ada/elevation":5},""],
		[{bench+"/offers/nut/stock":-1},"stock"],[{bench+"/till":-4},"till"],[{bench:{"till":2.5}},"till"],[{"exchange/caps":{"nut":-1}},"caps.nut"],
		[{"goals":{"g":{"steps":[step],"timer":{"seconds":0}}}},"timer"],[{"goals":{"g":{"steps":[step],"timer":{"seconds":-5}}}},"timer"],[{"goals":{"g":{"timer":{"seconds":5}}}},"timer"],
		[{"simulation/start":-30},"start"],[{"simulation/start":1500},"start"],[{"simulation/rate":-60},"rate"],[{"simulation/step":60,"actors/ada/schedule":[stop]},""],
		[{"spawn":[60,0]},"spawn"],[{"spawn_elevation":600},"spawn_elevation"],
		[{"components":{"c":{"state":{"n":1e12},"use":{"n":"n+1"}}},"bindings":{"bench":{"component":"c"}}},"state.n"],
		[{"props/bench/kind":"bookshelf"},"plain cube"],
		[{"props/bench":{"name":"Bench","kind":"portal","zone":"main","pos":[2,2],"to":"nowhere"}},"plain cube"],
		[{"props/bench":{"name":"Bench","kind":"pickup","zone":"main","pos":[2,2],"item":"missing_item"}},"plain cube"],
		[{"props/bench/mesh":{"profile":"missing"}},"plain cube"],
		[{"props/bench/finish":{"style":"gold"}},"finish"],
		[{"props/bench/texture":"velvet"},"texture"],
		[{"props/bench/arrival_elevation":3},"arrival_elevation"],
		[{"goals":{"stay":{"name":"Stay","steps":[{"on":"survive","target":"60"}]}}},"survive"],
		[{"actors/ada/dialogue":"hi","dialogue":{"hi":{"text":"Hi","choices":[{"label":"Lift","requires":{"skills":{"strength":6}}}]}}},"strength"],
		[{"builds":{"budget":2,"profiles":{"hero":{"name":"Hero","skills":{"magic":2,"combat":5},"perks":[{"name":"Fly","level":1,"stat":"flight","amount":1}]}}}},"magic"],
		[{"actors/ada/rig":{"body":"centaur","style":"pilot"}},"body"],
		[{"actors/ada/voice":{"profile":"robot"},"actors/ada/expression":{"mood":"ecstatic"}},"voice"],
		[{"enemies/wisp/tactics":{"style":"teleport"},"enemies/wisp/damage":-5},"tactics"],
		[{"enemies/wisp/kind":"ghoul"},"plain cube"],
		[{"enemies/wisp/mesh":{"profile":"missing"}},"enemies.wisp.mesh"],
		[{"enemies/wisp/rig":{"body":"giant","style":"priest","skin":"pale"},"enemies/wisp/elevation":4},"enemies.wisp.elevation"],
		[{"enemies/wisp/kind":"crate","enemies/wisp/texture":"velvet","enemies/wisp/color":"not_a_color"},"enemies.wisp.texture"],
		[{"enemies/wisp/kind":"crate","enemies/wisp/color":"gray","enemies/wisp/texture":"stone"},""],
		[{"enemies/wisp/rig":{"body":"tall","style":"pilot"},"enemies/wisp/expression":{"mood":"angry"}},""],
		[{"items/gun/weapon":{"type":"laser"}},"weapon"],
		[{"props/bench/text":42,"actors/ada/role":["guard"],"zones/main/description":{"a":1}},"props.bench.text"],
		[{"lore":{"bad":1},"textures":{"bad":1}},"lore"],
		[{"start":"missing_start"},"missing_start"],
		[{"actors/ada/schedule":[stop.merged({"at":"08:00"},true),stop.merged({"at":600},true)]},"schedule[0]"],
		[{"actors/ada/dialogue":"hi","dialogue":{"hi":{"text":"Hi","choices":["Nod",{"label":5}]}}},"choices[0]"],
		[{"props/bench/zone":3,"props/shelf":{"name":"Shelf","kind":"bookshelf","zone":"main","pos":[4,4]}},'props.shelf uses unknown kind "bookshelf"'],
		[{"props/bench/zone":3},"props.bench is in missing zone"],
		[{"actors/ada/zone":3},"actors.ada is in missing zone"],
		[{"enemies/wisp/zone":3},"enemies.wisp is in missing zone"],
		[{"props/bench/kind":3},"props.bench 3 is incomplete"]
	]
	var game=preload("res://runtime/game.gd").new()
	game.script_error_log=""
	root.add_child(game)
	for entry in cases:
		var edits:Dictionary=entry[0]
		var expect:String=entry[1]
		var w=base.duplicate(true)
		for path in edits:
			var keys=path.split("/")
			var record=w
			for i in keys.size()-1: record=record[keys[i]]
			record[keys[-1]]=edits[path]
		var label=str(edits).left(120)
		var authored=w.duplicate(true)
		check(Store.Graph.errors(w).is_empty(),"Accept "+label)
		var play=Playable.world(w)
		check(w==authored,"Keep the authored values "+label)
		var notes=Playable.ignored(w,play)
		var report="\n".join(notes.map(func(n):return n.message))
		if expect: check(expect in report,"Report ignored part (%s) for %s · got %s"%[expect,label,report])
		else: check(notes.is_empty(),"No spurious ignored report for %s · got %s"%[label,report])
		var state=State.new()
		state.reset(play)
		check(state.save_game(slot)=="","Save the first frame "+label)
		var sim=Simulation.new()
		sim.setup(state)
		for i in 19: sim.tick(0.1,{},Vector2(40,40))
		check(state.save_game(slot)=="","Save during play "+label)
		var loaded=State.new()
		loaded.reset(play)
		check(loaded.load_game(slot)=="","Load "+label)
		# Exercise play actions (attack, interact, talk), goal header, rehearsal and audit.
		loaded.attack("wisp",1)
		loaded.interact("bench")
		loaded.talk_to("ada")
		game.boot(w)
		game._update_header()
		check(game._active,"Boot and header stay active "+label)
		var reh=Rehearsal.run("Rehearse odd\nUse bench",w)
		check(not reh.has("error"),"Rehearsal runs without error "+label+" · "+str(reh.get("error","")))
		var aud=Audit.run(w)
		check(not aud.has("error"),"Audit runs without error "+label+" · "+str(aud.get("error","")))
	game.free()
	await physics_frame
	var w=base.duplicate(true)
	w.items.gun.weapon.reserve=-1
	w.enemies.wisp.merge({"hp":0,"drops":{"nut":1}})
	w.exchange.stations["props.bench"].offers.nut.stock=-1
	var state=State.new()
	state.reset(Playable.world(w))
	check(state.data.ammo.gun=={"loaded":6,"reserve":State.LIMIT} and state.data.markets["props.bench"].stock.nut==State.LIMIT,"A negative reserve or stock has no limit")
	check(state.attack("wisp",1)=="" and state.data.dead.has("wisp") and state.data.inventory.get("nut")==1,"An enemy without health falls to one hit and drops its items")
	check(state.save_game(slot)=="","Save after the defeat")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(slot))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(slot+".bak"))

func rewards():
	for amount in [1.5,"two",-1,0,null,[],1e300]:
		var w=world()
		w.items.pearl={"name":"Pearl","kind":"key"}
		w.enemies.gull.merge({"zone":"main","hp":5,"drops":{"pearl":2,"fuse":amount}},true)
		w.goals={"hunt":{"steps":[{"on":"defeat","target":"gull"}],"effects":{"xp":7}}}
		var authored=w.duplicate(true)
		var state=State.new()
		state.reset(Playable.world(w))
		var label=" · drop amount "+str(amount)
		check(state.attack("gull",9)=="" and state.data.dead.has("gull"),"Defeat an enemy"+label)
		check(state.data.inventory=={"pearl":2} and state.data.goals.get("hunt")==1 and state.data.xp==7,"Grant valid drops and the goal reward"+label)
		check(state.save_game(slot)=="" and w==authored,"Save and keep the authored drops"+label)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(slot))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(slot+".bak"))

func bound_props():
	var w=world()
	w.props.gate.erase("requires")
	w.props.case.count=2
	w.components={"counter":{"state":{"n":0},"use":{"n":"n + 1"}}}
	w.bindings={}
	for id in ["gate","case","crate"]: w.bindings[id]={"component":"counter"}
	var authored=w.duplicate(true)
	check(Store.Graph.errors(w).is_empty(),"Accept components on a portal and a pickup")
	var play=Playable.world(w)
	var state=State.new()
	state.reset(play)
	check(state.interact("crate")=="" and state.data.components.crate.values.n==1,"An ordinary prop runs its component")
	check(state.interact("case")=="" and state.data.taken.has("case") and state.data.inventory.get("fuse")==2,"Collect a bound pickup")
	check(state.interact("gate")=="" and state.data.zone=="dock","Travel through a bound portal")
	check(state.save_game(slot)=="","Save after using bound props")
	var loaded=State.new()
	loaded.reset(play)
	check(loaded.load_game(slot)=="" and loaded.data.zone=="dock","Load after using bound props")
	check(w==authored,"Keep the authored bindings")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(slot))

func objectives():
	var w=world()
	w.goals={}
	for on in ["talk","interact","collect","defeat","enter"]:
		w.goals["a_"+on]={"steps":[{"on":on,"target":"ghost","label":"Missing "+on}]}
	w.goals.b_open={"steps":[{"on":"interact","target":"ghost","label":"Unreachable"}],"timer":{"seconds":1,"start":"ghost","pause":"ghost","resume":"ghost","restart":"ghost","fail":"ghost"}}
	w.goals.c_greet={"steps":[{"on":"talk","target":"captain","label":"Greet the captain"},{"on":"collect","target":"case","label":"Take the fuse"}],
		"timer":{"seconds":300,"start":"ghost"}}
	var authored=w.duplicate(true)
	var game=preload("res://runtime/game.gd").new()
	root.add_child(game)
	game.boot(w)
	await physics_frame
	check(game.hud.objective=="Greet the captain" and game._waypoint=={"table":"actors","id":"captain"},"Missing targets leave a valid objective and waypoint · "+game.hud.objective)
	check(game.state.talk_to("captain")=="" and game.state.data.goals.get("c_greet")==1,"A goal advances without its missing start control")
	State.Deadlines.advance(game.state,2)
	check(game.state.data.timers.b_open.phase=="failed" and game.state.data.timers.c_greet.phase=="active","Timers run without their missing controls")
	game._update_header()
	check(game.hud.objective=="Take the fuse" and game._waypoint=={"table":"props","id":"case"},"The header follows the next valid step · "+game.hud.objective)
	check(w==authored,"Keep the authored targets and controls")
	game.free()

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
