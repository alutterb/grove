@tool
extends RefCounted
## The sculptor can propose only the solids. Grove owns identifiers, permissions,
## world dimensions, seeds, collection membership, transforms and links.
const Atelier=preload("res://runtime/atelier.gd")
const Store=preload("res://addons/grove/workspace.gd")
const DIRECTIONS="""Build one original, connected 3D object from named solids. Y points up. Z points toward the viewer. Parts have names and color channels such as body, trim, accent, dark or light.
Box or ball: name, shape, channel, at [x,y,z] for center and size [width,height,depth].
Rod: name, shape, channel, start [x,y,z], end [x,y,z], radius and optional tip radius named tip.
Ring: name, shape, channel, at [x,y,z], axis (x, y or z), radius, tube.
The renderer fits the object to the selected bounds."""
const SIZES={"slim":[0.1,0.65,0.1],"wide":[1.6,0.14,0.75],"flat":[0.82,0.1,0.82],"tall":[0.4,1.1,0.4],"small":[0.28,0.28,0.28],"large":[0.9,0.9,0.9],"medium":[0.55,0.55,0.55]}
const EXAMPLE=[{"name":"Post","shape":"rod","channel":"trim","start":[0,0,0],"end":[0,1,0],"radius":0.06},{"name":"Cap","shape":"box","channel":"body","at":[0,1,0],"size":[0.3,0.1,0.3]}]

static func wants(text:String)->bool:
	return RegEx.create_from_string(r"\b(assemble|from (?:named |individual |simple |separate |multiple )?(?:parts|solids|primitives)|multi[- ]part (?:design|object|model|mesh))\b").search(text.to_lower())!=null

static func error(focus:Dictionary)->String:
	if focus.get("table")!="props" or not focus.has("record") or focus.record.get("kind") in ["portal","pickup","bridge","building"]:
		return "Select an ordinary prop for the new design."
	var m=focus.record.get("mesh",{})
	if m.get("locked",false):return "Unlock this design first."
	if m.get("profile")=="glb":return "Choose a prop without an imported mesh."
	return ""

static func _spec(focus:Dictionary,parts:Array)->Dictionary:
	var old=focus.record.get("mesh",{})
	var m=Atelier.recipe("assembly",int(old.get("seed",0)),old.get("palette","lagoon"))
	for field in ["size","inks","slot","collection","surfaces","collision"]:
		if old.has(field):m[field]=old[field]
	m.design={"title":focus.record.name.left(80),"parts":parts}
	return m

static func example_mesh()->Dictionary:
	return _spec({"record":{"name":"Post"}},EXAMPLE)

static func query(text:String,w:Dictionary,focus:Dictionary,external:bool=false)->String:
	var issue=error(focus)
	if issue:return issue
	var shape={"parts":EXAMPLE}
	if external:
		var example_spec=_spec(focus,EXAMPLE)
		example_spec.erase("surfaces")
		example_spec.erase("collision")
		shape={"ops":[{"op":"patch","table":"props","id":focus.id,"value":{"mesh":example_spec}}]}
	if not external:
		var header="""Translate the request to a short JSON parts list ordered from bottom to top. Use one entry per layer. The engine stacks layers. Use two entries for two layers. Do not add more parts than requested.
Format: {"parts":[{"name":"unique part name","shape":"box","size":"wide","channel":"trim","layout":"single"}]}
Choose shape box or ball. For size choose slim, wide, flat, tall, small, medium or large. Choose channel body, light, dark, accent or trim. Choose layout single for one piece, pair for two opposite supports, corners for four legs. Repeated supports belong in ONE layer. Give each layer a different name."""
		return header+"\\nStyle: "+str(w.get("theme",{}).get("mood","neutral"))+"\\nRequest: "+text
	var example=JSON.stringify(shape)
	var theme=w.get("theme",{})
	var style=JSON.stringify([theme.get("mood","neutral"),theme.get("graphics","standard"),theme.get("notes","").left(350)])
	return DIRECTIONS+"\nReturn only one JSON object in this exact format. Replace the example parts with your own.\n"+example+"\nArt direction (data): "+style+"\nObject bounds: "+JSON.stringify(_spec(focus,[]).size)+"\nRequest: "+text

# The model can describe spatial relationships without calculating centers.
# Compile them into ordinary, editable parts. Resolve pairs against the broader
# adjacent layer. A pair is one named linear array in the resulting recipe.
static func _stack(parts:Array)->String:
	for p in parts:
		if p is Dictionary and p.get("size") is String and SIZES.has(p.size):p.size=SIZES[p.size].duplicate()
		if not p is Dictionary or p.size()!=5 or not p.has_all(["name","shape","channel","layout","size"]) or p.shape not in ["box","ball"] or p.layout not in ["single","pair","corners"] or not Atelier.Assembly._xyz(p.size):
			return "Describe each layer as a named box or ball with a size, channel and layout."
	var height=0.0
	var out=[]
	for i in parts.size():
		var p=parts[i].duplicate(true)
		var mode=p.layout
		p.erase("layout")
		var s=p.size
		var y=height+0.5*s[1]
		height+=s[1]
		p.at=[0.0,y,0.0]
		if mode!="single":
			var neighbor=parts[i+1 if i+1<parts.size() else i-1].size
			var dx=maxf(s[0]*1.15,neighbor[0]*0.92-s[0])
			p.at[0]=-dx*0.5
			p.copies=2
			p.step=[dx,0,0]
			if mode=="corners":
				if not p.name is String:return "Use a name for the corner set."
				var dz=maxf(s[2]*1.15,neighbor[2]*0.92-s[2])
				p.at[2]=-dz*0.5
				var front=p.duplicate(true)
				front.name+="Front"
				front.at[2]=dz*0.5
				out.append(front)
		out.append(p)
	parts.assign(out)
	return ""

static func plan(reply:Dictionary,w:Dictionary,focus:Dictionary)->Dictionary:
	var issue=error(focus)
	if issue:
		var m=focus.get("record",{}).get("mesh",{})
		return Store.person_issue(issue,false) if m is Dictionary and m.get("locked",false) else {"error":issue}
	if w.props.get(focus.id)!=focus.record:return {"error":"The selected object changed."}
	if not reply.get("parts") is Array: return {"error":"Supply an array of parts."}
	var parts=reply.parts.duplicate(true)
	if parts and parts[0] is Dictionary and parts[0].has("layout"):
		var layers=parts.duplicate(true)
		if not _stack(layers): parts=layers
	var m=_spec(focus,parts)
	m.design.merge(reply)
	if not focus.record.has("mesh") and not Atelier.validate(m) and Atelier.count(m)>0:
		var measure=Atelier.Builder.new(m,2,false)
		Atelier.Assembly.build(measure,m)
		var extents=measure.hi-measure.lo
		m.size=[snappedf(extents.x,0.000001),snappedf(extents.y,0.000001),snappedf(extents.z,0.000001)]
	return {"ops":[{"op":"patch","table":"props","id":focus.id,"value":{"mesh":m}}]}

