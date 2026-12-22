@tool
extends RefCounted
## Opt-in encounter director. The world contains data only. Projectiles, 
## awareness and firing timers are local to one continuous zone visit.
const Nav = preload("res://runtime/navigation.gd")
const STYLES = ["guard","flank","rush","cover"]
const TYPES = ["pulse","bolt","blade"]
const ENEMY_LIMITS = {"speed":[0.2,8],"fov":[15,360],"memory":[0.2,30],"reach":[1,30],"interval":[0.2,10]}
const TOOL_LIMITS = {"magazine":[1,500],"reserve":[0,100000],"reload":[0.1,15],"range":[1,60],"cooldown":[0.06,5],"speed":[1,160],"gravity":[0,30],"stun":[0,5],"critical":[1,5]}
const MAX_SHOTS = 96

static func _number(n,lo,hi,integer:bool=false)->bool:
	return (n is float or n is int) and is_finite(n) and n>=lo and n<=hi and (not integer or floorf(n)==n)

static func _limits(cfg:Dictionary,limits:Dictionary,allowed:Array)->String:
	for key in cfg:
		if key in allowed: continue
		if not limits.has(key): return "Unsupported setting "+str(key)+"."
		var bounds=limits[key]
		if not _number(cfg[key],bounds[0],bounds[1],key in ["magazine","reserve"]):
			return "%s needs %s between %s and %s."%[str(key),"an integer" if key in ["magazine","reserve"] else "a number",bounds[0],bounds[1]]
	return ""

static func validate(value:Variant)->String:
	if not value is Dictionary or not value.get("style") in STYLES:
		return "Choose guard, flank, cover or rush tactics."
	if value.has("squad") and (not value.squad is String or RegEx.create_from_string("^[a-z][a-z0-9_]{0,47}\\z").search(value.squad)==null):
		return "Choose a squad ID of 1 to 48 lower-case letters, digits or underscores, starting with a letter."
	return _limits(value,ENEMY_LIMITS,["style","squad"])

static func validate_weapon(value:Variant)->String:
	if not value is Dictionary or not value.get("type") in TYPES:
		return "Choose a pulse, bolt or blade weapon."
	var issue = _limits(value,TOOL_LIMITS,["type"])
	if issue: return issue
	if value.type!="bolt" and (value.has("gravity") or value.has("speed")): return "Only bolts use velocity and gravity."
	if value.type=="blade":
		if value.has("magazine") or value.has("reserve") or value.has("reload"): return "Blades do not use ammunition."
		if value.get("range",2.8)>4: return "Blade reach cannot exceed four meters."
	return ""

static func initial_ammo(w:Dictionary)->Dictionary:
	var ammo={}
	for id in w.get("items",{}):
		var item=w.items[id]
		if not item is Dictionary or item.get("kind")!="weapon" or not item.get("weapon") is Dictionary: continue
		var spec = item.weapon
		if spec.get("type") not in ["bolt","pulse"]: continue
		ammo[id]={"loaded":int(spec.get("magazine",6)),"reserve":int(spec.get("reserve",24))}
	return ammo

static func valid_ammo(w:Dictionary,value:Variant)->bool:
	var capacity = initial_ammo(w)
	if not value is Dictionary or value.size()!=capacity.size(): return false
	for key in capacity:
		var entry=value.get(key)
		if not entry is Dictionary or entry.size()!=2: return false
		if not _number(entry.get("loaded"),0,capacity[key].loaded,true): return false
		if not _number(entry.get("reserve"),0,capacity[key].reserve,true): return false
	return true

static func weapon(state)->Dictionary:
	var item=state.world.items.get(state.data.equipped.weapon,{})
	var spec=item.get("weapon")
	if item.get("kind")!="weapon" or not spec is Dictionary or spec.get("type") not in TYPES: return {}
	return spec

static func reach(spec:Dictionary)->float:
	return float(spec.get("range",2.8 if spec.get("type")=="blade" else 18.0))

var reload_left := 0.0
var loading := ""
var shots := []
var tactics := {}
var squad_sight := {}
var counters := {}
var nav
var _paths_left := 0

func reset() -> void:
	clock=0.0
	reload_left=0.0
	loading=""
	shots.clear()
	nav=null
	tactics.clear()
	squad_sight.clear()
	counters={"fires":0,"hits":0,"core":0,"rotor":0,"blocks":0,"stuns":0,"reloads":0,
		"alerts":0,"shared":0,"cover":0,"dives":0,"flanks":0,"hostile_shots":0,"hostile_hits":0}

func start_reload(g) -> void:
	var id=g.state.data.equipped.weapon
	var slot=g.state.data.get("ammo",{}).get(id)
	if not slot or reload_left>0: return
	var spec=weapon(g.state)
	if slot.loaded>=spec.get("magazine",6): return
	if slot.reserve<=0:
		g.hud.tell("Reserve empty.",1.1)
		return
	loading=id
	reload_left=spec.get("reload",1.2)
	g.fx.cue("open")

func ammo_text(state)->String:
	var id=state.data.equipped.weapon
	var slot=state.data.get("ammo",{}).get(id)
	if not slot: return ""
	if loading==id: return "Reload  %.1f s"%reload_left
	return "%d / %d    [R] Reload"%[slot.loaded,slot.reserve]

func _reload(g,dt:float) -> void:
	if loading=="": return
	if loading!=g.state.data.equipped.weapon:
		loading=""
		reload_left=0.0
		return
	reload_left=maxf(0.0,reload_left-dt)
	if reload_left>0.0: return
	var slot=g.state.data.ammo[loading]
	var count=mini(int(slot.reserve),int(weapon(g.state).get("magazine",6))-int(slot.loaded))
	slot.loaded=int(slot.loaded)+count
	slot.reserve=int(slot.reserve)-count
	loading=""
	counters.reloads+=1
	g.fx.cue("confirm")

# A finite ray in the model's local frame. The center lens has priority
# within the shell, while an occluding wall always wins the distance test.
static func _fraction(start:Vector3,step:Vector3,center:Vector3,radius:float)->float:
	var offset = start-center
	var c = offset.length_squared()-radius*radius
	if c<=0: return 0.0
	var b=offset.dot(step)
	var a=step.length_squared()
	var disc=b*b-a*c
	if a<0.0000001 or b>=0 or disc<0: return INF
	var t=(-b-sqrt(disc))/a
	return t if t<=1 else INF

static func target_point(model:Node3D)->Vector3:
	if model.has_meta("hit_box"):
		return model.to_global(model.get_meta("hit_box").get_center())
	return model.get_node("Rotorcraft").global_position

# The height on a body nearest the gaze. Bodies under 1.22 m count as that tall,
# so looking straight ahead still reaches a short enemy at melee range.
static func aim_point(model:Node3D,eye:Vector3,forward:Vector3)->Vector3:
	if not model.has_meta("hit_box"): return target_point(model)
	var box:AABB=model.get_meta("hit_box")
	var middle=box.get_center()
	var foot=model.to_global(Vector3(middle.x,box.position.y,middle.z))
	var top=model.to_global(Vector3(middle.x,box.end.y,middle.z))
	top.y=maxf(top.y,model.global_position.y+1.22)
	return Geometry3D.get_closest_points_between_segments(eye,eye+forward*100.0,foot,top)[1]

static func hit_region(model:Node3D,start:Vector3,end:Vector3)->Dictionary:
	if model.has_meta("hit_box"):
		var box:AABB=model.get_meta("hit_box")
		var origin=model.to_local(start)
		var finish=model.to_local(end)
		if box.has_point(origin): return {"at":0.0,"region":"body"}
		var point=box.intersects_segment(origin,finish)
		if point==null: return {"at":INF,"region":"body"}
		var span=origin.distance_to(finish)
		return {"at":0.0 if span==0.0 else origin.distance_to(point)/span,"region":"body"}
	var hull=model.get_node("Rotorcraft")
	var a:Vector3=hull.to_local(start)
	var d:Vector3=hull.to_local(end)-a
	var nearest=_fraction(a,d,Vector3.ZERO,0.32)
	var region="hull"
	for side in [-1,1]:
		var rotor=_fraction(a,d,Vector3(side*0.52,0.06,0),0.23)
		if rotor<nearest:
			nearest=rotor
			region="rotor"
	var core=_fraction(a,d,Vector3(0,0,0.36),0.145)
	if core<=nearest and core<INF:
		nearest=core
		region="core"
	return {"at":nearest,"region":region}

func _damage(g,id:String,shot:Dictionary,region:String)->void:
	var damage=shot.power
	if region=="core": damage=roundi(damage*shot.critical)
	elif region=="rotor": damage=maxi(1,roundi(damage*0.75))
	var err=g._land_attack(id,damage)
	if err:
		g.hud.tell(err)
		return
	counters.hits+=1
	g.hud.strike(true)
	if region in ["rotor","core"]: counters[region]+=1
	if g.enemies.has(id):
		var unit=g.enemies[id]
		var effect=shot.stun*(2 if region=="rotor" else 1)
		if effect>0:
			counters.stuns+=1
			unit.set_meta("stun",maxf(unit.get_meta("stun",0.0),effect))
		if tactics.has(id):
			tactics[id].seen=clock
			tactics[id].last=_xz(g.player.position)
		var feedback=region.capitalize()+"   −"+str(damage)
		if effect>0: feedback+="    Stunned"
		g.hud.tell(feedback,0.7)

func _trace(g,shot:Dictionary,endpoint:Vector3)->bool:
	var origin:Vector3=shot.pos
	var ray=PhysicsRayQueryParameters3D.create(origin,endpoint)
	ray.hit_from_inside=true
	if not shot.hostile: ray.exclude=[g.player.get_rid()]
	var hit=g.get_world_3d().direct_space_state.intersect_ray(ray)
	var end:Vector3=endpoint if hit.is_empty() else hit.position
	if shot.hostile:
		if not hit.is_empty() and hit.collider==g.player:
			var dealt=g.state.hurt(shot.power)
			g.fx.cue("hurt")
			g.hud.damage(dealt)
			counters.hostile_hits+=1
			if g.state.data.hp<=0: g.open_panel("death")
		shot.pos=end
		return not hit.is_empty()
	var best=INF
	var target=""
	var region=""
	for id in g.enemies:
		var contact=hit_region(g.enemies[id],origin,end)
		if contact.at<best:
			target=id
			best=contact.at
			region=contact.region
	if target!="":
		shot.pos=origin.lerp(end,best)
		_damage(g,target,shot,region)
		return true
	shot.pos=end
	if hit: counters.blocks+=1
	return not hit.is_empty()

func _bolt(g,shot:Dictionary):
	var orb=MeshInstance3D.new()
	orb.name="Signal"
	var mesh=SphereMesh.new()
	mesh.radius=0.075
	mesh.height=0.15
	mesh.radial_segments=8
	mesh.rings=4
	var mat=StandardMaterial3D.new()
	mat.shading_mode=BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color=Color("#ff724b" if shot.hostile else "#8cfcef")
	mesh.material=mat
	orb.mesh=mesh
	orb.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	g.region.add_child(orb)
	orb.position=shot.pos
	shot.node=orb
	shots.append(shot)

func fire(g) -> void:
	var spec=weapon(g.state)
	if not spec or loading!="": return
	if spec.type=="bolt" and shots.size()>=MAX_SHOTS: return
	if spec.type!="blade":
		var slot=g.state.data.ammo[g.state.data.equipped.weapon]
		if slot.loaded<=0:
			g.hud.tell("Empty   [R] Reload" if slot.reserve else "Out of ammunition.",1.0)
			return
		slot.loaded=int(slot.loaded)-1
	counters.fires+=1
	g._strike(false)
	g.attack_clock=spec.get("cooldown",0.42 if spec.type=="blade" else 0.34)
	var origin=g.camera.global_position
	var direction=-g.camera.global_basis.z
	var shot={"hostile":false,"pos":origin,"power":g.state.attack_damage(),"remaining":reach(spec),
		"critical":spec.get("critical",1.5),"stun":spec.get("stun",0.0)}
	if spec.type=="bolt":
		shot.velocity=direction*float(spec.get("speed",26))
		shot.gravity=spec.get("gravity",0.0)
		_bolt(g,shot)
	elif spec.type=="blade":
		# Preserve precise aim (including rotor strikes) before assisting
		# a near miss. The physical ray below still stops at obstructions.
		if g.target_table=="enemies" and g.enemies.has(g.target_id):
			var target=g.enemies[g.target_id]
			if hit_region(target,origin,origin+direction*shot.remaining).at==INF:
				direction=origin.direction_to(target_point(target))
		_trace(g,shot,origin+direction*shot.remaining)
	else:
		_trace(g,shot,origin+direction*shot.remaining)

func tick(g,dt:float)->void:
	clock+=dt
	_reload(g,dt)
	_paths_left=16
	for i in range(shots.size()-1,-1,-1):
		var shot=shots[i]
		var delta=Vector3.DOWN*float(shot.gravity)*dt
		var travel:Vector3=(shot.velocity+0.5*delta)*dt
		shot.velocity+=delta
		if travel.length()>shot.remaining: travel=travel.normalized()*float(shot.remaining)
		shot.remaining-=travel.length()
		if _trace(g,shot,shot.pos+travel) or shot.remaining<0.0001:
			shot.node.free()
			shots.remove_at(i)
		else: shot.node.position=shot.pos
		if g.panel!="": break

static func _xz(p:Vector3)->Vector2:
	return Vector2(p.x,p.z)

static func _at(p:Vector2,h:float)->Vector3:
	return Vector3(p.x,h,p.y)

# The navigation route is planar. Lift its waypoints onto the collision
# triangles before making spatial decisions. A candidate behind a ridge
# is cover only if the sight ray from the enemy's center height is blocked.
static func _ground(g,p:Vector2)->Vector3:
	return _at(p,g.ground(p))

# Every role uses the same visibility and damage rules. Sightings broadcast
# only a timestamp and a last known point. Never aim at a hidden player.
var clock := 0.0

func _detect(g,id:String,cfg:Dictionary,unit:Node3D,mind:Dictionary,gap:Vector2)->bool:
	var forward=_xz(unit.basis.z).normalized()
	var facing=gap.is_zero_approx() or forward.dot(gap.normalized())>=cos(deg_to_rad(cfg.get("fov",180))*0.5)
	var within=unit.position.distance_to(g.player.position)<=g.state.world.enemies[id].get("range",10)
	var visible=within and facing and g._sight(target_point(unit),g.camera.global_position)
	var squad=cfg.get("squad","")
	var memory=cfg.get("memory",4)
	var asleep=clock-mind.seen>memory
	if visible:
		if asleep: counters.alerts+=1
		mind.seen=clock
		mind.last=_xz(g.player.position)
		if squad!="":
			squad_sight[squad]={"point":mind.last,"at":clock}
	elif squad_sight.has(squad):
		var shared=squad_sight[squad]
		if shared.at>mind.seen and clock-shared.at<=memory:
			if asleep: counters.shared+=1
			mind.seen=shared.at
			mind.last=shared.point
	return visible

func _look_for_cover(g,start:Vector2,mind:Dictionary,eye_height:float)->bool:
	var zone=g.state.data.zone
	var best=INF
	# Require a clear path to a location where a fixed object blocks a
	# shot from eye height. Test the nearest ring first, then wider rings.
	for radius in [1.6,3.0,4.5]:
		for i in 12:
			var p=start+Vector2.from_angle(TAU*i/12.0)*float(radius)
			if p.distance_to(mind.last)<2 or not nav.clear(zone,start,p): continue
			if g._sight(_ground(g,p)+Vector3.UP*eye_height,g.camera.global_position): continue
			var cost=radius-0.04*mind.last.distance_to(p)
			if cost<best:
				best=cost
				mind.shelter=p
		if best<INF:
			mind.peek=start
			mind.hiding=true
			counters.dives+=1
			return true
	return false

func _advance(g,mind:Dictionary,unit:Node3D,to:Vector2,dist:float)->bool:
	var zone=g.state.data.zone
	var at=_xz(unit.position)
	if at.distance_to(to)<0.035: return false
	if nav.clear(zone,at,to):
		mind.path=[]
	else:
		if mind.path.is_empty() or mind.path.back().pos.distance_to(to)>0.65 or clock>=mind.replan:
			if _paths_left<=0 or clock<mind.retry: return false
			_paths_left-=1
			mind.path=nav.route(zone,at,zone,to)
			mind.replan=clock+1.0
			mind.retry=clock+0.25
		if mind.path.is_empty() or mind.path[0].portal!="": return false
		to=mind.path[0].pos
	var next=at.move_toward(to,dist)
	var projected=_ground(g,next)
	# Avoid gaining speed on an incline. Re-sample at the shorter stride
	# so the actor never interpolates directly through a terrain ridge.
	if not is_equal_approx(projected.y,unit.position.y):
		var length=unit.position.distance_to(projected)
		if length>dist:
			next=at.lerp(next,dist/length)
			projected=_ground(g,next)
	if next.distance_to(_xz(g.player.position))<1.0 or not nav.clear(zone,at,next): return false
	if mind.path and next.is_equal_approx(to): mind.path.pop_front()
	unit.position=projected
	return next!=at

func enemy(g,id:String,dt:float,cd:float)->bool:
	if nav==null:
		nav=Nav.new()
		nav.setup(g.state)
	var unit=g.enemies[id]
	var def=g.state.world.enemies[id]
	var cfg=def.tactics
	if not cfg is Dictionary or cfg.get("style") not in STYLES: return false
	if not tactics.has(id):
		tactics[id]={"last":Vector2.ZERO,"seen":-INF,"hiding":false,"covered":false,
			"path":[],"replan":0.0,"retry":0.0,"side":1 if hash(id)%2==0 else -1,"action":"patrol"}
	var mind=tactics[id]
	var at=_xz(unit.position)
	var gap=_xz(g.player.position)-at
	var visible=_detect(g,id,cfg,unit,mind,gap)
	unit.set_meta("cooldown",cd)
	if clock-mind.seen>cfg.get("memory",4):
		mind.action="idle"
		mind.hiding=false
		mind.covered=false
		return false
	var known=at.direction_to(mind.last)
	g._face(unit,_at(known,0),dt)
	var reach_m=cfg.get("reach",1.86 if cfg.style=="rush" else 9.0)
	var interval=cfg.get("interval",1.3)
	var stride=dt*float(cfg.get("speed",1.96))
	var distance=unit.position.distance_to(g.player.position)
	var can_fire=visible and distance<=reach_m and cd<=0 and g._grace<=0 and shots.size()<MAX_SHOTS
	if can_fire:
		var eye=target_point(unit)
		_bolt(g,{"hostile":true,"power":int(def.get("damage",10)),"remaining":float(reach_m)+0.8,
			"pos":eye,"velocity":eye.direction_to(g.camera.global_position)*14.0,"gravity":0.0})
		counters.hostile_shots+=1
		cd=interval
		unit.set_meta("cooldown",cd)
		if cfg.style=="cover" and not mind.hiding and _paths_left>0:
			_paths_left-=1
			_look_for_cover(g,at,mind,eye.y-unit.position.y)
	if cfg.style=="guard":
		mind.action="guard"
		return false
	if cfg.style=="cover" and mind.hiding:
		if at.distance_to(mind.shelter)<0.08 and not mind.covered and not visible:
			# Being beyond detection range or facing away is not cover.
			if not g._sight(target_point(unit),g.camera.global_position):
				counters.cover+=1
				mind.covered=true
		if mind.covered and cd<=0.4*interval or cd<=0:
			mind.action="peek"
			if at.distance_to(mind.peek)<0.08 or (visible and mind.covered):
				mind.hiding=false
				mind.covered=false
			else:
				return _advance(g,mind,unit,mind.peek,stride)
		elif mind.hiding:
			mind.action="cover"
			return _advance(g,mind,unit,mind.shelter,stride)
	if cfg.style=="flank" and visible and gap.length()>2.0:
		var p=at+known.orthogonal()*2.1*float(mind.side)
		if gap.length()>reach_m*0.72: p+=known*2.0
		if not nav.clear(g.state.data.zone,at,p): mind.side*=-1
		else:
			if mind.action!="flank": counters.flanks+=1
			mind.action="flank"
			return _advance(g,mind,unit,p,stride)
	if visible and distance<=reach_m*0.85:
		mind.action="hold"
		return false
	mind.action="chase" if visible else "search"
	return _advance(g,mind,unit,mind.last,stride)
