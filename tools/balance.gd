extends SceneTree
## Read-only, fixed-tick encounter comparisons using the actual game,
## player damage, projectiles, perception, collisions, and reload controller.
## Run from the project root with --headless --fixed-fps 60, see TACTICS.md.
const Game=preload("res://runtime/game.gd")
const Store=preload("res://addons/grove/workspace.gd")
const Brief=preload("res://addons/grove/brief.gd")
const Walkthrough=preload("res://tools/walkthrough.gd")
const Builds=preload("res://runtime/builds.gd")
const Modules=preload("res://runtime/modules.gd")
const Tactics=preload("res://runtime/tactics.gd")
var game

func _initialize():
	call_deferred("_run")

func _start():
	game=Game.new()
	game._world_path="res://examples/last_relay.json"
	root.add_child(game)

func _aim():
	var closest=INF
	var id=""
	var eye=game.camera.global_position
	for key in game.enemies:
		var target=game.enemies[key].get_node("Rotorcraft").global_position
		var dist=eye.distance_to(target)
		if dist>game._attack_range() or dist>=closest or not game._sight(eye,target): continue
		id=key
		closest=dist
	if id=="": return
	var ray=game.enemies[id].get_node("Rotorcraft").global_position-eye
	game._heading=atan2(-ray.x,-ray.z)
	game._pitch=atan2(ray.y,Vector2(ray.x,ray.z).length())
	game._apply_look()
	var slot=game.state.data.get("ammo",{}).get(game.state.data.equipped.weapon)
	if slot and slot.loaded==0:
		if slot.reserve>0: game.tactics.start_reload(game)
	else: game._pending_action="attack"

func _trial(w:Dictionary,id:String,item:String,xp:int,ticks:int)->Dictionary:
	game.boot(w)
	if id!="": game._on_command("build",id)
	var err=game.state.apply_effects({"items":{item:1},"xp":xp})
	if err: return {"error":err}
	err=game.state.use_item(item)
	if err: return {"error":err}
	var initial=0
	for d in w.enemies.values():
		if d.zone==w.start: initial+=1
	var elapsed=0
	var ending="timeout"
	await physics_frame
	for tick in ticks:
		# Permit two full warm-up ticks for collision registration and
		# sight checks. Fire at the nearest visible center every 0.1 s.
		if tick>=2 and (tick-2)%6==0: _aim()
		await physics_frame
		elapsed+=1
		if game.state.data.hp<=0:
			ending="down"
			break
		if game.state.data.dead.size()==initial:
			ending="clear"
			break
	var counts=game.tactics.counters
	return {"build":id,"weapon":item,"outcome":ending,"ticks":elapsed,"hp":game.state.data.hp,
		"defeated":game.state.data.dead.size(),"opponents":initial,"shots":counts.fires,
		"reloads":counts.reloads,"hits":counts.hits,"critical":counts.core,
		"incoming":counts.hostile_hits,"cover":counts.cover,"shared":counts.shared}

func _reject(reason:String):
	printerr(reason)
	quit(1)

func _run():
	var args=OS.get_cmdline_user_args()
	if args.size()<2 or args.size()>4:
		_reject("Usage: -- WORLD.json|DESIGN.brief.txt WEAPON_ID [seconds=12] [XP=0]")
		return
	var path=args[0]
	var item=args[1]
	var seconds=12
	var xp=0
	if args.size()>=3:
		if not args[2].is_valid_int() or int(args[2])<=0 or int(args[2])>60:
			_reject("Choose an integer duration between 1 and 60 seconds.")
			return
		seconds=int(args[2])
	if args.size()==4:
		if not args[3].is_valid_int() or int(args[3])<0 or int(args[3])>1000000:
			_reject("Choose a whole starting XP value from 0 to 1000000.")
			return
		xp=int(args[3])
	var source=Walkthrough.load_design(path)
	if source.has("error"):
		_reject(source.error)
		return
	var w=source.world
	if not Modules.enabled(w,"combat") or not w.items.get(item,{}).has("weapon") or not w.enemies.values().any(func(d):return d.zone==w.start):
		_reject("Enable combat, specify a configured weapon ID and add opponents to the starting zone.")
		return
	var ids=Builds.ids(w)
	if ids.is_empty(): ids.append("")
	var results=[]
	_start()
	for id in ids:
		var result=await _trial(w,id,item,xp,seconds*60)
		if "error" in result:
			_reject(result.error)
			return
		results.append(result)
	game.free()
	await process_frame
	print(JSON.stringify({"seconds":seconds,"starting_xp":xp,"tick_rate":60,"policy":"stationary nearest visible center","runs":results},"  "))
	quit()
