@tool
extends RefCounted
## Checkpoints are explicit world-space positions, never teleport destinations.
const Levels=preload("res://runtime/levels.gd")
const Terrain=preload("res://runtime/terrain.gd")
const Settings=preload("res://runtime/settings.gd")

static func parse(text:String)->Dictionary:
	var m=RegEx.create_from_string(r"(?i)^walk to (.+) within (\d{1,3}) seconds?$").search(text)
	if not m or not int(m.get_string(2)) or int(m.get_string(2))>120:
		return {"error":"Try Walk to Hall then Steps within 20 seconds. Choose 1 to 120 seconds."}
	var number=r"([+-]?\d+(?:\.\d+)?)"
	var point=RegEx.create_from_string(r"^\(\s*"+number+r"\s*,\s*"+number+r"\s*\) at elevation "+number+"$")
	var stops=[]
	for token in m.get_string(1).to_lower().split(" then "):
		var key=token.strip_edges()
		var match_point=point.search(key)
		if match_point:
			var stop={"name":key,"x":float(match_point.get_string(1)),"z":float(match_point.get_string(2)),"y":float(match_point.get_string(3))}
			if not is_finite(stop.y) or stop.y< -128 or stop.y>268:return {"error":"Choose a reachable height."}
			stops.append(stop)
		elif not key or key.length()>100 or "(" in key or ")" in key:
			return {"error":"Use a prop name or (x, z) at elevation Y."}
		else:stops.append(key)
	if stops.size()>24:return {"error":"Use up to 24 stops per walk."}
	return {"kind":"walk","stops":stops,"limit":int(m.get_string(2))}

static func resolve(w:Dictionary,stops:Array)->Dictionary:
	var extent=Settings.extent(w)
	var steps=[]
	for key in stops:
		if key is Dictionary:
			if not is_finite(key.x) or not is_finite(key.z) or maxf(absf(key.x),absf(key.z))>extent:return {"error":"Stay within the playable bounds."}
			steps.append(key)
			continue
		var options=[]
		for id in w.props:
			var p=w.props[id]
			if p.zone==w.start and (id==key or p.name.to_lower()==key):options.append(p)
		if options.size()!=1:return {"error":"Choose one prop in the starting zone for “"+key+"”."}
		var prop=options[0]
		var v=Vector2(prop.pos[0],prop.pos[1])
		var h=Levels.height_at(prop,v) if prop.kind=="level" else prop.get("elevation",Terrain.height(w.zones[w.start],v,extent))
		steps.append({"name":prop.name,"x":v.x,"z":v.y,"y":h})
	return {"steps":steps}

static func reached(stop:Dictionary,pose:Dictionary)->bool:
	for k in ["x","y","z"]:
		if typeof(pose.get(k)) not in [TYPE_FLOAT,TYPE_INT] or not is_finite(pose[k]):return false
	return pose.get("floor")==true and absf(pose.y-stop.y)<=0.18 and Vector2(pose.x-stop.x,pose.z-stop.z).length()<=0.3
