extends "res://tests/tactics_test.gd"
## Run under Godot at 60 fixed ticks. Use -- --soak for the extended trial.
## Compile every layout from a blank scene. Run the controller, its physics
## and its save codec. Never write a position, score or health into the game.

const HILLSIDE = """Set the biome of Main to meadow
Raise a hill named Ridge in Main at (0, -4) by 2 meters with radius 13
Add a metal wall named Baffle at (-2.8, -1)
Add a rock named Ledge at (4, -3)
Add a tree named Willow at (4, 3)"""
const LODGE = """Set the biome of Main to snow
Flatten a pad named Site in Main at (0, 0) to 3 meters with radius 14
Add a lodge named Haven at (0, 0)
Resize Haven to 14 by 14 meters
Give Haven front and back doors
Add a partition across Haven
Add a crate named Cargo at (-5, -3)
Add a barrel named Drum at (5, -3)
Add a crate named Books at (5, 3)
Add a metal wall named Rack at (-4, 2)"""
const RULES = """Enable combat, inventory and progression
Enable navigation
Start in Main at (0, 4)
Add a weapon named Arc worth 10
Make Arc a bolt weapon
Set Arc's magazine to 2
Set Arc's reserve to 4
Set Arc's reload time to 0.25 seconds
Set Arc's cooldown to 0.2 seconds
Set Arc's bolt speed to 32 meters per second
Set Arc's critical multiplier to 2
Add a pickup named Armory at (0, 2) for Arc
Add a drone named Unit at (0, -4)
Set the health of Unit to 38
Set the range of Unit to 14
Set the damage of Unit to 6
Give Unit guard tactics
Set Unit's attack interval to 6 seconds
Add a goal named Sweep: defeat Unit
When Sweep is complete give 12 XP"""

func _design(layout:String,edits:String="")->Dictionary:
	var plan=Brief.compile(RULES+"\n"+layout+"\n"+edits,Store.blank())
	expect(plan.has("world"),"author scene with English · "+str(plan.get("error","")))
	return plan.get("world",{})

func _move(code:Key,pressed:bool):
	var event=InputEventKey.new()
	event.keycode=code
	event.physical_keycode=code
	event.pressed=pressed
	Input.parse_input_event(event)
	Input.flush_buffered_events()

func _walk(code:Key,ticks:int):
	_move(code,true)
	await wait(ticks)
	_move(code,false)
	await wait(10)

func _start(w:Dictionary):
	g.boot(w)
	await wait(12)
	# Look down at the pickup rather than over it.
	var delta=g.props.armory.global_position+Vector3.UP*0.77-g.camera.global_position
	g._heading=atan2(-delta.x,-delta.z)
	g._pitch=atan2(delta.y,Vector2(delta.x,delta.z).length())
	g._apply_look()
	key(KEY_E)
	await wait(2)
	expect(g.state.data.taken.has("armory"),"take Arc from Armory")
	key(KEY_I)
	g.use_item("arc")
	key(KEY_ESCAPE)
	await wait(2)
	expect(g.state.data.equipped.weapon=="arc","equip Arc")
	aim("unit")

func _shoot(offset:=Vector3.ZERO):
	aim("unit",offset)
	key(KEY_SPACE)
	await wait(24)

func _equivalent(a:Dictionary,b:Dictionary)->bool:
	# Ignore submillimeter movement jitter and float roundoff in JSON.
	var before=a.duplicate(true)
	var after=b.duplicate(true)
	if absf(before.yaw-after.yaw)>0.00001 or absf(before.sim.minute-after.sim.minute)>0.00001: return false
	if Vector2(before.pos[0],before.pos[1]).distance_to(Vector2(after.pos[0],after.pos[1]))>0.001: return false
	for data in [before,after]:
		data.erase("pos")
		data.erase("yaw")
		data.sim.erase("minute")
	return before==after

func _restore(label:String):
	expect(g.quicksave(slot)=="",label+" · save")
	var before=g.state.data.duplicate(true)
	expect(g.quickload(slot)=="",label+" · load")
	expect(_equivalent(g.state.data,before),label+" · restore persistent state")
	await wait(12)

func _complete():
	expect(g.state.data.dead.has("unit") and not g.enemies.has("unit"),"defeated unit despawns")
	expect(g.state.data.goals.get("sweep")==1 and g.state.data.xp==12,"reward once")
	await _restore("completed objective")
	expect(not g.enemies.has("unit") and g.state.data.xp==12,"defeat and reward survive a reload")

func _duel(w:Dictionary,blade:bool):
	await _start(w)
	await wait(98)
	expect(g.tactics.counters.alerts==1 and g.tactics.counters.hostile_hits==1 and g.state.data.hp==94,"guard detects the exposed player and hits once")
	if blade:
		await _shoot()
		expect(g.tactics.counters.hits==0 and not g.state.data.has("ammo"),"blade out of reach")
		await _walk(KEY_W,96)
		var gap=g.player.position.distance_to(g.enemies.unit.position)
		expect(gap>1.2 and gap<2.8 and g.player.position.z<0,"walk to contact range")
	await _shoot()
	expect(g.tactics.counters.core==1 and g.state.data.enemy_hp.unit==18,"front lens deals 20")
	await _shoot(Vector3(0.52,0.06,0))
	expect(g.tactics.counters.rotor==1 and g.state.data.enemy_hp.unit==10,"rotor deals 8")
	if not blade:
		expect(g.state.data.ammo.arc=={"loaded":0,"reserve":4},"spend two rounds")
		key(KEY_R)
		await wait(20)
		expect(g.tactics.counters.reloads==1 and g.state.data.ammo.arc=={"loaded":2,"reserve":2},"reload two rounds")
	await _restore("injured unit")
	expect(g.state.data.hp==94 and g.state.data.enemy_hp.unit==10 and not g.state.data.dead.has("unit"),"player and target health persist")
	await _shoot()
	if not blade: expect(g.state.data.ammo.arc=={"loaded":1,"reserve":2},"spend one round after reload")
	await _complete()
	return g.state.data.duplicate(true)

func _obstacle(w:Dictionary):
	await _start(w)
	await wait(94)
	expect(g.tactics.counters.alerts==0 and g.tactics.counters.hostile_shots==0,"physical barrier prevents detection")
	await _shoot()
	expect(g.tactics.counters.blocks==1 and g.tactics.counters.hits==0 and g.state.data.enemy_hp.unit==38,"solid barrier stops attack")
	if g.state.data.has("ammo"): expect(g.state.data.ammo.arc.loaded==1,"blocked shot spends a round")

func _cover(w:Dictionary):
	g.boot(w)
	await wait(120)
	var unit=g.enemies.unit
	expect(g.tactics.counters.dives==1 and g.tactics.counters.cover==1,"takes reachable cover")
	expect(not g._sight(unit.get_node("Rotorcraft").global_position,g.camera.global_position),"solid object blocks sight at actual hover height")
	await wait(135)
	expect(g.tactics.counters.hostile_shots>=2 and g.tactics.counters.hostile_hits>=2,"emerges to attack twice")

func _rush(w:Dictionary):
	g.boot(w)
	await wait(8)
	var initial=g.enemies.unit.position
	var previous=initial
	var grounded=true
	for i in 36:
		await wait(4)
		var p=g.enemies.unit.position
		if absf(p.y-g.ground(Vector2(p.x,p.z)))>0.001 or p.distance_to(previous)>4.0*4/60+0.001: grounded=false
		previous=p
	expect(grounded and previous.z>2,"pursuer follows surface and respects 3D speed")
	if not w.props.has("haven"): expect(initial.y-previous.y>0.7,"pursuer changes elevation")
	expect(g.tactics.counters.hostile_hits>0 and g.state.data.hp<100,"pursuer attacks in contact range")

func _layout(layout:String):
	var blade=_design(layout,"Make Arc a blade weapon\nSet Arc's cooldown to 0.2 seconds\nSet Arc's critical multiplier to 2")
	var bolt=_design(layout)
	var cover=_design(layout,"Give Unit cover tactics\nSet Unit's attack interval to 2.5 seconds\nSet Unit's pursuit speed to 4 meters per second")
	var rush=_design(layout,"Give Unit rush tactics\nSet Unit's attack reach to 1.8 meters\nSet Unit's pursuit speed to 4 meters per second")
	if failures: return
	for weapon in [bolt,blade]:
		var first=await _duel(weapon,weapon==blade)
		var second=await _duel(weapon,weapon==blade)
		expect(_equivalent(first,second),"replayed duel reaches identical final state")
	await _cover(cover)
	await _rush(rush)

func _barriers():
	# A close strike across a wall has sufficient reach but no clear path.
	# The same thin partition must also stop a 160 m/s projectile.
	for layout in [LODGE,HILLSIDE+"\nMove Baffle to (3, 0)"]:
		var close=_design(layout,"""Start in Main at (3, 1.2)
Move Unit to (3, -1.2)
Move Armory to (3, 0.6)
Make Arc a blade weapon""")
		var far=_design(layout,"""Start in Main at (3, 4)
Move Unit to (3, -4)
Move Armory to (3, 2)
Set Arc's bolt speed to 160 meters per second""")
		if failures: return
		await _obstacle(close)
		await _obstacle(far)
	var ridge=_design("""Set the biome of Main to canyon
Raise a hill named Divide in Main at (0, 0) by 4 meters with radius 4
Move Armory to (0, 3.2)
Set Arc's bolt speed to 160 meters per second""")
	var slope=_design(HILLSIDE,"Set the range of Unit to 8")
	if failures: return
	await _obstacle(ridge)
	g.boot(slope)
	await wait(110)
	expect(g._sight(g.enemies.unit.get_node("Rotorcraft").global_position,g.camera.global_position),"slope has clear sight")
	expect(g.tactics.counters.alerts==0 and g.tactics.counters.hostile_shots==0,"elevation puts player beyond 8 m detection range")

func _window():
	# The same aperture can transmit sight and fire but require a detour
	# for an actor. The front doorway of the lodge is centered at x = 0.
	var window="""Start in Main at (2.68, 9.5)
Move Armory to (2.68, 8.2)
Move Unit to (2.68, 5)"""
	var guard=_design(LODGE,window)
	var pursuit=_design(LODGE,window+"\nGive Unit rush tactics\nSet Unit's pursuit speed to 4 meters per second")
	if failures: return
	await _start(guard)
	await wait(90)
	await _shoot()
	expect(g.state.data.hp==94 and g.state.data.enemy_hp.unit==18,"both players and opponents can fire through the window")
	g.boot(pursuit)
	var through_door=false
	for i in 180:
		await physics_frame
		var p=g.enemies.unit.position
		if absf(p.z-7.0)<0.08: through_door=absf(p.x)<1.0
	expect(through_door and g.enemies.unit.position.z>7.5,"pursuit routes around the sill and out the front door")
	expect(g.tactics.counters.hostile_hits>0,"pursuer reacquires the player from outside")

func _relocate(goal:Vector2):
	# Steer through the real movement controller, allowing space to brake.
	var walking=false
	for i in 90:
		var offset=goal-Vector2(g.player.position.x,g.player.position.z)
		if offset.length()<0.23:
			if walking: _move(KEY_W,false)
			await wait(90-i)
			return
		g._heading=atan2(-offset.x,-offset.y)
		if not walking:
			walking=true
			_move(KEY_W,true)
		await physics_frame
	_move(KEY_W,false)
	expect(false,"reach firing position")

func _soak(layout:String,rounds:int):
	# Each exchange runs for 20 seconds of physics. Step into view,
	# exchange fire, withdraw behind cover and reload before returning.
	var edits="""Set the damage of Unit to 1
Set Unit's attack interval to 10 seconds
Set Arc's reserve to %d
Set the health of Unit to %d"""%[rounds-2,rounds*20]
	var w=_design(layout,edits)
	if failures: return
	await _start(w)
	for turn in range(1,rounds+1):
		await wait(100)
		await _shoot()
		expect(g.state.data.enemy_hp.unit==(rounds-turn)*20,"shot %d reaches the lens"%turn)
		await _relocate(Vector2(-3.5,4))
		if turn%2==0 and turn<rounds: key(KEY_R)
		await wait(896)
		var ammo=g.state.data.ammo.arc
		expect(ammo.loaded+ammo.reserve==rounds-turn,"round conservation at exchange %d"%turn)
		var hp=g.state.data.hp
		expect(hp>0,"survived controlled exposure")
		if turn<rounds:
			expect(not g._sight(g.enemies.unit.get_node("Rotorcraft").global_position,g.camera.global_position),"shelter after exchange %d"%turn)
			if turn%5==0:
				await _restore("exchange %d"%turn)
				print("Exchange %d/%d · player HP %d · remaining rounds %d"%[turn,rounds,hp,rounds-turn])
		await _relocate(Vector2(0,4))
		if failures: return
	await _complete()
	expect(g.state.data.hp<100,"hostile fire also landed")
	print("Finished %d exchanges · %d physics ticks plus setup and restores · %d HP · %d XP"%[rounds,rounds*1200,g.state.data.hp,g.state.data.xp])

func _run():
	slot="user://grove-encounter-%d-%d.json"%[OS.get_process_id(),Time.get_ticks_usec()]
	g=Game.new()
	g._world_path="res://examples/last_relay.json"
	root.add_child(g)
	await wait(3)
	if "--soak" in OS.get_cmdline_user_args():
		await _soak(LODGE,90)
		await _soak(HILLSIDE,90)
	else:
		await _layout(LODGE)
		await _layout(HILLSIDE)
		await _barriers()
		await _window()
	g.free()
	for ext in ["",".tmp",".bak"]:
		if FileAccess.file_exists(slot+ext):DirAccess.remove_absolute(slot+ext)
	await process_frame
	print("Encounters %d checks, %d failures"%[checks,failures])
	quit(1 if failures else 0)
