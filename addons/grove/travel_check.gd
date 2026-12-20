@tool
extends RefCounted
## Inspect the same path queries as the live actor, without mutating the project.
const State=preload("res://runtime/state.gd")
const Sim=preload("res://runtime/simulation.gd")
const Altitude=preload("res://runtime/altitude.gd")
const Levels=preload("res://runtime/levels.gd")
const Settings=preload("res://runtime/settings.gd")
const LIMIT=600
var world:Dictionary
var state
var nav

static func parse(text:String)->Dictionary:
	var s=text.strip_edges().trim_suffix(".").replace("’","'")
	var m=RegEx.create_from_string(r"(?i)^check (.+?)'s (patrol|schedule|route to (.+))$").search(s)
	if not m:return {}
	var key=m.get_string(1).strip_edges()
	var target=m.get_string(3).strip_edges()
	if not key or key.length()>107 or target.length()>106:return {"error":"Choose one actor and a short destination."}
	return {"kind":"travel","actor":key,"mode":"direct" if target else m.get_string(2).to_lower(),"target":target}

static func request(text:String)->Dictionary:
	var s=text.strip_edges().trim_suffix(".").replace("’","'")
	if s.to_lower() in ["inspect routes","inspect actor routes","show actor routes","open the route inspector","open route inspector","show its route","inspect its route"]:
		return {"mode":"auto"}
	var m=RegEx.create_from_string(r"(?i)^(?:open|show|inspect|preview|review) (.+?)'s (patrol|schedule|reaction|route|route to (.+))$").search(s)
	if not m:return {}
	if m.get_string(2).to_lower()=="reaction":return {"actor":m.get_string(1),"mode":"reaction"}
	if m.get_string(2).to_lower()=="route":return {"actor":m.get_string(1),"mode":"auto"}
	return parse("Check "+m.get_string(1)+"'s "+m.get_string(2))

static func resolve(w:Dictionary,table:String,key:String)->String:
	var lower=key.to_lower().strip_edges()
	if lower.begins_with(table+"."):
		var id=lower.trim_prefix(table+".")
		return id if id in w[table] else ""
	var found=""
	for id in w[table]:
		if id==lower or w[table][id].name.to_lower()==lower:
			if found:return ""
			found=id
	return found

func setup(w:Dictionary):
	world=w
	state=State.new()
	state.reset(w,"inspection")
	nav=Sim.Nav.new()
	nav.setup(state)

func _point(zone:String,pos:Array,height,label:String)->Dictionary:
	var xz=Vector2(pos[0],pos[1])
	var y=Altitude.y(world,zone,xz,height)
	return {"zone":zone,"v":Vector3(xz.x,y,xz.y),"label":label,"d":0.0}

func _stops(spec:Dictionary,mode:String,target:String)->Array:
	var goals=[]
	if mode=="patrol":
		for i in spec.get("patrol",[]).size():
			var p=spec.patrol[i]
			goals.append(_point(spec.zone,p,p[2] if p.size()==3 else null,"Stop %02d"%(i+1)))
	elif mode=="schedule":
		for s in spec.get("schedule",[]):
			goals.append(_point(s.zone,s.pos,s.get("elevation"),Settings.time_text(s.at)+"  "+s.activity))
	elif mode=="reaction" and spec.has("reaction"):
		var r=spec.reaction
		goals.append(_point(r.zone,r.pos,r.get("elevation"),r.activity))
	elif mode=="direct":
		var key=resolve(world,"props",target)
		if not key or not world.props[key].has("level"):return []
		var p=world.props[key]
		goals.append(_point(p.zone,p.pos,Levels.height_at(p,Vector2(p.pos[0],p.pos[1])),p.name))
	if goals.size()>1:
		var back=goals.front().duplicate()
		back.label="Return to first stop"
		goals.append(back)
	return goals

static func _xz(point:Dictionary)->Vector2:
	return Vector2(point.v.x,point.v.z)

func _add(result:Dictionary,point:Dictionary,transfer=false):
	var previous=result.path.back()
	if not transfer:
		result.distance+=previous.v.distance_to(point.v)
		result.ascent+=maxf(0,point.v.y-previous.v.y)
	else:
		result.transfers+=1
		point.transfer=true
	point.d=result.distance
	result.path.append(point)

func plan(id:String,mode:String,target="")->Dictionary:
	if id not in world.actors:return {"error":"Choose an actor."}
	var spec=world.actors[id]
	if mode=="auto":
		mode="schedule" if spec.get("schedule",[]) else ("patrol" if spec.get("patrol",[]) else "reaction")
	var goals=_stops(spec,mode,target)
	if not goals:
		if mode=="direct":return {"error":"Name a single walkable surface. Use props.id if names coincide."}
		return {"error":spec.name+" has no "+mode+"."}
	if not state.data.has("sim"):return {"error":"Enable simulation to test actor movement."}
	var home=_point(spec.zone,spec.pos,spec.get("elevation"),"Start")
	var result={"id":id,"mode":mode,"path":[home],"goals":goals,"distance":0.0,"ascent":0.0,"transfers":0,"completed":0,"passed":false,"speed":spec.get("speed",1.12)}
	var vertical=Altitude.vertical(spec)
	var point=home
	for goal in goals:
		var path=[]
		if vertical:
			path=nav.route3(point.zone,_xz(point),point.v.y,goal.zone,_xz(goal),goal.v.y)
		elif absf(goal.v.y-Altitude.ground(world,goal.zone,_xz(goal)))<0.02:
			path=nav.route(point.zone,_xz(point),goal.zone,_xz(goal))
		if not path:
			result.error="No route to %s at %.1f m in %s."%[goal.label,goal.v.y,world.zones[goal.zone].name]
			if not vertical and mode=="direct":result.error+=" Check the actor's elevation settings."
			return result
		for step in path:
			var next=_point(step.zone,[step.pos.x,step.pos.y],step.get("elevation"),"")
			_add(result,next)
			if step.portal:
				var portal=world.props[step.portal]
				next.label=portal.name
				var entry=_point(portal.to,portal.get("arrival",[0,0]),portal.get("arrival_elevation"),"Arrive")
				_add(result,entry,true)
			if result.path.size()>8192:
				result.error="Route too complex. Inspect fewer stops."
				return result
		point=result.path.back()
		if point.zone!=goal.zone or point.v.distance_to(goal.v)>0.1:
			result.error="Route ended on the wrong floor at "+goal.label+"."
			return result
		goal.d=result.distance
		goal.index=result.path.size()-1
		result.completed+=1
	result.passed=true
	return result

func verify(check:Dictionary,row:Dictionary)->String:
	var id=resolve(world,"actors",check.actor)
	if not id:return "Choose one actor for “"+check.actor+"”. Use actors.id for ambiguous names."
	var result=plan(id,check.mode,check.target)
	row.actor=id
	row.legs=result.get("completed",0)
	if result.has("error"):return result.error
	row.meters=snappedf(result.distance,0.001)
	row.transfers=result.transfers
	row.detail="%s  ·  %d destinations  ·  %.2f m  ·  %d portal crossings"%[world.actors[id].name,row.legs,row.meters,row.transfers]
	if check.mode!="patrol":
		row.detail+="  ·  Starting conditions"
		return ""
	# Rehearse an actual patrol in isolation. Nothing can overwrite editor saves.
	# Keep the resident's goals, schedule and reactions, so overrides still count.
	var fresh=State.new()
	fresh.reset(world,"patrol")
	var actor=fresh.data.sim.actors[id]
	fresh.data.sim.actors={id:actor}
	var simulation=Sim.new()
	simulation.setup(fresh)
	var stop=0
	var previous_wait=0.0
	var near={id:true}
	for tick in LIMIT*10:
		simulation.tick(0.1,near,Vector2(10000,10000))
		if actor.wait>previous_wait+0.1:
			var goal=result.goals[stop]
			if actor.zone!=goal.zone or Vector2(actor.pos[0],actor.pos[1]).distance_to(_xz(goal))>0.04 or absf(actor.get("elevation",goal.v.y)-goal.v.y)>0.05:
				return "The actor paused away from "+goal.label+"."
			stop+=1
			if stop==result.goals.size():
				row.simulated_seconds=(tick+1)*0.1
				row.detail+="  ·  %.1f s in simulation"%row.simulated_seconds
				return ""
		previous_wait=actor.wait
		if actor.reacting or world.actors[id].get("schedule",[]) or fresh.data.get("memories",{}).get(id,{}).get("choice",""):
			return "The active behavior takes priority over this patrol."
	return "The actor missed "+result.goals[stop].label+" within %d game seconds."%LIMIT
