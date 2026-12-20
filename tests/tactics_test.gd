extends SceneTree
## In-engine fixtures use the live controller and physical blockers.
const Game=preload("res://runtime/game.gd")
const Store=preload("res://addons/grove/workspace.gd")
const English=preload("res://addons/grove/english.gd")
const Brief=preload("res://addons/grove/brief.gd")
const T=preload("res://runtime/tactics.gd")
var g
var checks=0
var failures=0
var slot="user://grove-test-tactics-%s.json"%Time.get_ticks_usec()

func _initialize():
	call_deferred("_run")

func expect(ok:bool,label:String):
	checks+=1
	if not ok:
		failures+=1
		push_error(label)

func wait(n:int):
	for i in n: await physics_frame

func key(code:Key):
	var e=InputEventKey.new()
	e.keycode=code
	e.pressed=true
	g._input(e)

func aim(id:String,offset:=Vector3.ZERO):
	var delta=g.enemies[id].get_node("Rotorcraft").global_position+offset-g.camera.global_position
	g._heading=atan2(-delta.x,-delta.z)
	g._pitch=atan2(delta.y,Vector2(delta.x,delta.z).length())
	g._apply_look()

func _fixture()->Dictionary:
	var w=Store.blank()
	w.modules={"combat":true,"inventory":true,"progression":false,"journal":false}
	w.items.arc={"name":"Arc","kind":"weapon","value":10,"weapon":{"type":"bolt","magazine":2,"reserve":3,"reload":0.4,"stun":0.5,"speed":14}}
	w.enemies.unit={"name":"Unit","zone":"main","pos":[0,0],"hp":100,"range":2,"tactics":{"style":"guard"}}
	return w

func _english():
	var txt="""Give Unit rush tactics
Assign Unit to squad Amber
Set Unit's field of view to 110 degrees
Set Unit's pursuit speed to 2.4 meters per second
Set Unit's memory to 5 seconds
Set Unit's attack reach to 3 meters
Set Unit's attack interval to 0.7 seconds
Make Arc a bolt weapon
Set Arc's magazine size to 12 rounds
Set Arc's reserve to 8 rounds
Set Arc's reload time to 0.6 seconds
Set Arc's bolt speed to 34 meters per second
Set Arc's gravity to 4 meters per second squared
Set Arc's cooldown to 0.7 seconds
Set Arc's weapon range to 23 meters
Set Arc's critical multiplier to 2
Set Arc's stun duration to 1 second"""
	var w=_fixture()
	w=Store.parse(Store.encode(w))
	var original=w.duplicate(true)
	var result=Store.apply(w,English.plan(txt,w))
	expect("world" in result,"English complete specification "+str(result.get("error","")))
	if not "world" in result:return
	var design=Brief.compile(txt,w)
	expect(design.get("world",{})==result.world,"Brief and English produce same config")
	var after=result.world
	expect(after.items.arc.weapon.size()==10 and after.items.arc.weapon.critical==2 and after.items.arc.weapon.speed==34,"all bolt fields")
	expect(after.enemies.unit.tactics.size()==7 and after.enemies.unit.tactics.fov==110 and after.enemies.unit.tactics.squad=="amber","all perception and movement fields")
	expect(w==original,"unmodified revision")
	var ref={"table":"items","id":"arc"}
	var blade=Store.apply(after,English.plan("Make it a blade weapon",after,ref))
	expect(blade.get("world",{}).has("items") and not blade.world.items.arc.weapon.has("magazine"),"switch to close combat")
	var clear=Store.apply(after,English.plan("Clear Arc's weapon settings\nClear Unit's tactics",after))
	expect("world" in clear and not clear.world.items.arc.has("weapon") and not clear.world.enemies.unit.has("tactics"),"clear configs")
	for bad in ["Set Arc's reserve to -1","Set Arc's magazine to 1.3","Set Unit's field of view to 0","Set Arc's gravity to 9 meters","Give Unknown guard tactics","Set Unit's pursuit speed to 99"]:
		expect(English.plan(bad,w).has("error"),"reject "+bad)
	for bad in [null,[],{},{"type":"bolt","path":""},{"type":"blade","reload":1},{"type":"pulse","gravity":1},{"type":"bolt","stun":NAN},{"type":"bolt","magazine":true},{"type":"bolt","range":INF},{"type":"blade","range":9}]:
		expect(T.validate_weapon(bad)!="","reject invalid profile")
	for bad in [{"style":"flank","squad":"../bad"},{"style":"guard","reach":false},{"style":"rush","speed":NAN},{},null]:
		expect(T.validate(bad)!="","reject invalid tactics")
	expect(T.valid_ammo(w,{"arc":{"loaded":1,"reserve":0}}),"valid slot")
	for bad in [{},{"arc":{"loaded":2.1,"reserve":0}},{"arc":{"loaded":1,"reserve":-1}},{"arc":{"loaded":1,"reserve":4}},{"arc":{"loaded":3,"reserve":0}},{"arc":{"loaded":1,"reserve":0,"other":1}}]:
		expect(not T.valid_ammo(w,bad),"reject invalid rounds")

func _equip(w:Dictionary):
	g.boot(w)
	await wait(4)
	expect(g.state.apply_effects({"items":{"arc":1}})=="","collect weapon")
	key(KEY_I)
	g.use_item("arc")
	key(KEY_ESCAPE)
	await wait(2)
	expect(g.state.data.equipped.weapon=="arc","equip")

func _firing():
	var w=_fixture()
	await _equip(w)
	aim("unit")
	key(KEY_SPACE)
	await wait(4)
	expect(g.tactics.shots.size()==1 and g.state.data.enemy_hp.unit==100,"bolt has physical travel time")
	expect(g.state.data.ammo.arc.loaded==1 and "1 / 3" in g.hud.ammo_text,"round spent")
	key(KEY_SPACE)
	await wait(4)
	expect(g.state.data.ammo.arc.loaded==1,"cooldown enforced")
	await wait(25)
	expect(g.tactics.counters.core==1 and g.state.data.enemy_hp.unit==85,"lens critical hit")
	expect(g.enemies.unit.get_meta("stun",0.0)>0,"stun on impact")
	aim("unit",Vector3(0.52,0.06,0))
	key(KEY_SPACE)
	await wait(35)
	expect(g.tactics.counters.rotor==1 and g.state.data.enemy_hp.unit==77,"rotor hit")
	key(KEY_SPACE)
	await wait(5)
	expect(g.tactics.counters.fires==2 and g.state.data.ammo.arc.loaded==0,"empty magazine")
	key(KEY_R)
	await wait(5)
	key(KEY_ESCAPE)
	var held=g.tactics.reload_left
	await wait(36)
	expect(g.tactics.reload_left==held and g.state.data.ammo.arc.loaded==0,"pause freezes reload")
	key(KEY_ESCAPE)
	await wait(30)
	expect(g.state.data.ammo.arc.loaded==2 and g.state.data.ammo.arc.reserve==1,"reload is conservative")
	expect(g.quicksave(slot)=="","persist ammo")
	aim("unit")
	key(KEY_SPACE)
	await wait(4)
	expect(g.quickload(slot)=="" and g.state.data.ammo.arc.loaded==2 and g.state.data.ammo.arc.reserve==1 and g.tactics.shots.is_empty(),"reload save cancels transient projectiles")
	await wait(2)
	w=_fixture()
	w.props.wall={"name":"Screen","kind":"wall","zone":"main","pos":[0,3]}
	w.items.arc.weapon.speed=160
	await _equip(w)
	aim("unit")
	key(KEY_SPACE)
	await wait(10)
	expect(g.tactics.counters.blocks==1 and g.state.data.enemy_hp.unit==100,"swept collision hits wall even at 160 m/s")
	w=_fixture()
	w.items.arc.weapon.gravity=30
	await _equip(w)
	aim("unit")
	key(KEY_SPACE)
	await wait(40)
	expect(g.tactics.counters.blocks==1 and g.state.data.enemy_hp.unit==100,"gravity pulls a bolt into the ground")
	w=_fixture()
	w.items.arc.weapon={"type":"pulse"}
	await _equip(w)
	aim("unit")
	key(KEY_SPACE)
	await wait(2)
	expect(g.tactics.shots.is_empty() and g.state.data.enemy_hp.unit==85,"instant pulse")
	w=_fixture()
	w.items.arc.weapon={"type":"blade"}
	await _equip(w)
	aim("unit")
	key(KEY_SPACE)
	await wait(3)
	expect(g.state.data.enemy_hp.unit==100 and not g.state.data.has("ammo"),"blade must be near and uses no ammunition")
	expect(g.fx._blade.is_visible_in_tree() and not g.fx._ranged.visible,"distinct blade view after opening pack")
	w.spawn=[0,2.4]
	await _equip(w)
	aim("unit")
	key(KEY_SPACE)
	await wait(2)
	expect(g.state.data.enemy_hp.unit<100,"blade in reach")

func _awareness():
	var w=_fixture()
	w.enemies.unit.range=12
	w.enemies.unit.tactics={"style":"guard","fov":75,"squad":"one"}
	w.spawn=[0,-5]
	g.boot(w)
	await wait(100)
	expect(g.tactics.counters.alerts==0 and g.state.data.hp==100,"unseen behind observer")
	w.spawn=[0,7]
	w.props.wall={"name":"Baffle","kind":"wall","zone":"main","pos":[0,3]}
	g.boot(w)
	await wait(100)
	expect(g.tactics.counters.alerts==0 and g.state.data.hp==100,"occluded by solid")
	w.props.clear()
	w.enemies.friend={"name":"Friend","zone":"main","pos":[5,-2],"range":2,"tactics":{"style":"flank","squad":"one"}}
	w.enemies.other={"name":"Other","zone":"main","pos":[-5,-2],"range":2,"tactics":{"style":"flank","squad":"two"}}
	g.boot(w)
	await wait(104)
	expect(g.tactics.counters.shared==1 and g.tactics.tactics.friend.action=="search","group investigates last sighting")
	expect(g.tactics.tactics.other.action=="idle","unrelated group stays idle")
	expect(g.tactics.counters.hostile_hits>0 and g.state.data.hp<100,"exposed player takes projectile damage")
	w.enemies.friend.range=14
	g.boot(w)
	await wait(20)
	expect(g.tactics.counters.flanks>0 and absf(g.enemies.friend.position.x-5)>0.1,"flanker displaces laterally")
	w.enemies.erase("friend")
	w.enemies.erase("other")
	w.enemies.unit.tactics={"style":"cover","interval":2.5,"speed":4}
	w.props.wall={"name":"Baffle","kind":"wall","zone":"main","pos":[-2.8,2]}
	g.boot(w)
	await wait(115)
	expect(g.tactics.counters.dives>0 and g.tactics.counters.cover>0,"unit takes verified cover after firing")
	await wait(125)
	expect(g.tactics.counters.hostile_shots>=2,"emerges to fire again")
	w.enemies.unit.tactics={"style":"rush","reach":1.7,"memory":1.0}
	w.props.clear()
	g.boot(w)
	await wait(60)
	expect(g.enemies.unit.position.z>1 and g.tactics.counters.hostile_shots==0,"rush closes distance")
	g.player.position=Vector3(20,0,20)
	await wait(90)
	expect(g.tactics.tactics.unit.action=="idle","loses track when sighting expires")

func _arena(w:Dictionary,choice:int)->Dictionary:
	g.boot(w)
	await wait(4)
	expect(g.panel=="build","choose a profile")
	key(KEY_1 if choice==0 else KEY_2)
	await wait(3)
	expect(g.panel=="" and g.state.data.build.id==("pilot" if choice==0 else "warden"),"selected build")
	key(KEY_E)
	await wait(2)
	expect(g.state.data.xp==50 and g.state.data.inventory.get("arc")==1,"collect Arc for level two")
	key(KEY_I)
	g.use_item("arc")
	key(KEY_ESCAPE)
	await wait(3)
	var before=g.state.attack_damage()
	var armor=g.state.armor_rating()
	for i in 2:
		aim("scout")
		key(KEY_SPACE)
		await wait(35)
	expect(g.state.data.dead.has("scout") and g.state.data.goals.get("sweep")==1,"same objective completed")
	expect(g.quicksave(slot)=="" and g.quickload(slot)=="","arena save restored")
	await wait(4)
	expect(g.state.attack_damage()==before and g.state.armor_rating()==armor and g.state.data.ammo.arc.loaded==2 and not g.enemies.has("scout"),"persist build, ammo and defeat")
	return {"damage":before,"armor":armor}

func _run():
	_english()
	var design=Brief.compile(FileAccess.get_file_as_string("res://examples/relay_arena.brief.txt"),Store.blank())
	if "error" in design:
		push_error(design.error)
		quit(1)
		return
	g=Game.new()
	g._world_path="res://examples/last_relay.json"
	root.add_child(g)
	await wait(3)
	await _firing()
	await _awareness()
	var left=await _arena(design.world,0)
	var right=await _arena(design.world,1)
	expect(left.damage>right.damage and right.armor>left.armor,"distinct play styles")
	print("Relay Arena  ",left," / ",right)
	print("Tactics %d checks, %d failures"%[checks,failures])
	g.free()
	for ext in ["",".bak",".tmp"]:
		if FileAccess.file_exists(slot+ext):DirAccess.remove_absolute(slot+ext)
	await process_frame
	quit(1 if failures else 0)
