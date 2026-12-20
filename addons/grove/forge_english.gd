@tool
extends RefCounted
const Reader = preload("res://addons/grove/import_mesh.gd")
const Forge = preload("res://runtime/forge.gd")

static func _apply(c,ref:Dictionary,spec:Dictionary)->bool:
	if ref.is_empty(): return true
	var prop=c._get_record(ref)
	if prop.kind in ["portal","pickup","bridge"]:
		c._fail("Use a solid prop for new geometry. Portals, pickups and bridges have special collision rules.")
		return true
	var error=Forge.validate(spec)
	if error: c._fail(error)
	else: c._patch(ref,{"mesh":spec})
	return true

static func _modify(c,label:String,fields:Dictionary)->bool:
	var ref=c._find(["props"],label)
	if ref.is_empty(): return true
	var rec=c._get_record(ref)
	if not rec.has("mesh") and not fields.has("points"):
		c._fail("Give this object a mesh first. Try Shape it into a vase.")
		return true
	var spec=rec.get("mesh",Forge.recipe("vase")).duplicate(true)
	if spec.profile=="atelier" and not fields.has("size"):
		c._fail("Use an asset seed to vary this design. Sides, flutes and twist require a radial mesh.")
		return true
	if spec.profile in ["glb","scene"] and not fields.has("size"):
		c._fail("Imported meshes can be resized. Choose a procedural shape before editing rings.")
		return true
	spec.merge(fields,true)
	return _apply(c,ref,spec)

static func _shape(c,ref:Dictionary,profile:String,detail:String)->bool:
	var key=profile.to_lower()
	if key=="armillary":
		if detail:
			c._fail("The armillary has fixed geometry. Resize it or choose a procedural mesh to edit its profile.")
			return true
		if ref.is_empty(): return true
		var result=Reader.read_glb("res://examples/assets/Armillary.glb","Grove · original Armillary sample for this project")
		if result.has("error"):
			c._fail(result.error)
			return true
		_apply(c,ref,result.mesh)
		if not c.issue: c._patch(ref,{"color":"#ffffff"})
		return true
	if key=="chess piece": key="pawn"
	var spec=Forge.recipe(key)
	if detail.to_lower().contains("fluted"):
		spec.flutes=8
		spec.sides=32
	if detail.to_lower().contains("twisted"):
		spec.twist=90
		if spec.sides>12: spec.flutes=8
	return _apply(c,ref,spec)

static func parse(c,s:String)->bool:
	var num=c.NUMBER
	var attached=c._match("attach (?:the )?(?:example )?armillary to (.+)",s)
	if attached: return _shape(c,c._find(["props"],attached.get_string(1)),"armillary","")
	var types="("+"|".join(Forge.PROFILES.keys())+"|chess piece|armillary)"
	var modifiers="((?:(?:fluted|twisted) ){0,2})"
	var m=c._match(c.ADD+"(?:("+"|".join(c.COLORS.keys())+"|#[a-f0-9]{6}) )?"+modifiers+types+"(?: (.+))?",s)
	if m:
		# Preserve the stock lantern recipe and the layout grammar of CP01.
		if m.get_string(3).to_lower()=="lantern" and m.get_string(2)=="": return false
		var tint=m.get_string(1)
		var rest=m.get_string(4)
		if rest=="" or c._match("(?:at|in) .+",rest):
			var label=m.get_string(3).capitalize()
			var unique=label
			var i=1
			while c.draft.props.has(c._key(unique)):
				i+=1
				unique=label+" "+str(i)
			rest=("named "+unique+" "+rest).strip_edges()
		c._place("Add a "+(tint+" " if tint else "")+"box "+rest)
		if c.issue: return true
		return _shape(c,c.here,m.get_string(3),m.get_string(2))
	m=c._match("(?:shape|sculpt|turn|make|reshape) (.+?) (?:into |as )?(?:(?:a|an) )?"+modifiers+types,s)
	if m:
		if c._match(".+ (?:named|called)",m.get_string(1)): return false
		if m.get_string(3).to_lower()=="lantern" and not m.get_string(2) and not s.to_lower().begins_with("shape "): return false
		return _shape(c,c._find(["props"],m.get_string(1)),m.get_string(3),m.get_string(2))
	m=c._match("(?:clear|remove|reset) (?:the )?(?:mesh|custom shape) (?:of|on|from) (.+)",s)
	if m:
		var ref=c._find(["props"],m.get_string(1))
		if ref: c._patch(ref,{"mesh":null})
		return true
	m=c._match("set (?:the )?(?:mesh size|mesh dimensions) of (.+?) to \\(\\s*("+num+")\\s*,\\s*("+num+")\\s*,\\s*("+num+")\\s*\\)(?: meters?)?",s)
	if not m: m=c._match("resize (.+?) to ("+num+") (?:by|x) ("+num+") (?:by|x) ("+num+")(?: meters?)?",s)
	if m:
		return _modify(c,m.get_string(1),{"size":[float(m.get_string(2)),float(m.get_string(3)),float(m.get_string(4))]})
	m=c._match("give (.+?) ([0-9]+) (sides|flutes)",s)
	if m:
		var opts={}
		opts[m.get_string(3).to_lower()]=int(m.get_string(2))
		return _modify(c,m.get_string(1),opts)
	m=c._match("twist (.+?) (?:by )?("+num+") degrees?",s)
	if m: return _modify(c,m.get_string(1),{"twist":float(m.get_string(2))})
	m=c._match("set (?:the )?(?:mesh )?profile of (.+?) to (.+)",s)
	if m:
		var pts=[]
		var rest=m.get_string(2).strip_edges()
		while rest:
			var pair=c._match(c.COORDS+"(?:\\s*(?:,|and|then)\\s*(.+))?",rest)
			if not pair or pts.size()==24:
				c._fail("Try Set the profile of it to (0.5, 0), (1, 0.4), (0.2, 1).")
				return true
			pts.append([float(pair.get_string(1)),float(pair.get_string(2))])
			rest=pair.get_string(3).strip_edges()
		return _modify(c,m.get_string(1),{"profile":"custom","points":pts})
	return false
