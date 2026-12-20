@tool
extends RefCounted
## Author part recipes through the same proposal boundary as ordinary props.
## Local triples are design coordinates. Only the placement pair is in world space.
const Atelier=preload("res://runtime/atelier.gd")
const Family=preload("res://addons/grove/atelier_english.gd")
const LOD=preload("res://runtime/lod.gd")
const SHAPE="(box|ball|sphere|rod|ring)"
const CHANNEL="(body|trim|accent|dark|light)"
const AXIS="([xyz])"
const PART='("[^"]+"|.+?)'
const EXPECT="Use Add a trim box named Stand to Orbit at (0, 0, 0) sized (1, 1, 1)."
const LIMIT_ERROR="Split this request into batches of up to 2,048 edits."

static func _triple(c)->String:
	var value="("+c.NUMBER+")"
	return "\\(\\s*"+value+"\\s*,\\s*"+value+"\\s*,\\s*"+value+"\\s*\\)"

static func _vec(m:RegExMatch,i:int=1)->Array:
	return [m.get_string(i).to_float(),m.get_string(i+1).to_float(),m.get_string(i+2).to_float()]

static func _number(c,s:String)->int:
	if s.length()>3 or not s.is_valid_int():
		c._fail("Use a small whole number for variation or copies.")
		return 0
	return s.to_int()

static func _new(c,m):
	var info=c._name(m.get_string(1))
	var options={}
	Family._options(c,m.get_string(5),options)
	if c.issue: return
	if options.has("cols") or options.has("step"):
		c._fail("Give a single design one location. Use copies to make a grid.")
		return
	var zone=options.get("zone",c.zone)
	var at=options.pos if options.has("pos") else c._free_position(zone)
	var spec=Atelier.recipe("assembly",options.get("seed",0),options.get("palette","lagoon"))
	spec.size=_vec(m,2)
	spec.design.title=info.name
	# An empty design exists only while compiling this proposal. The graph
	# requires a permanent part before a proposal can be accepted.
	c._put("props",info.id,{"name":info.name,"zone":zone,"kind":"box","pos":at,
		"color":"#ffffff","mesh":spec,"lod":LOD.DEFAULT.duplicate()})

static func _copies(c,m):
	if c.get("single_object")==true:
		c._fail("Switch to full editing to duplicate a design.")
		return
	var n=1 if not m.get_string(1) else _number(c,m.get_string(1))
	var ref=c._find(["props"],m.get_string(2))
	if c.issue: return
	var source=c._get_record(ref)
	if source.get("mesh",{}).get("kind")!="assembly":
		c._fail("Choose a custom design as the source of the copies.")
		return
	var info=c._name(m.get_string(3))
	var opts={}
	Family._options(c,m.get_string(4),opts)
	Family._grid(c,n,info,opts,"assembly",source)

static func _options(c,part:Dictionary,tail:String):
	var triple=_triple(c)
	var number="("+c.NUMBER+")"
	var patterns={
		"bevel":"bevel (?:of )?"+number,
		"tip":"tip (?:radius )?(?:of )?"+number,
		"rotate":"rotated (?:by )?"+triple,
		"vary":"varying (?:by )?([0-9]+) ?(?:percent|%)",
		"detail":"(near only|mid and near|near and mid|mid and up|medium and near)",
		"copies":"repeat ([0-9]+) times (?:by "+triple+"|around "+AXIS+" at "+triple+")",
		"anchor":'relative to '+PART+'(?=,| (?:and |with )?(?:rotated|varying|near only|mid and|near and|medium and|repeat|tip|bevel)|$)'
	}
	while tail and not c.issue:
		var link=c._regex("^,? +(?:(?:and|with) +)?").search(tail)
		if not link:
			c._fail("Separate each part option with a space.")
			return
		tail=tail.substr(link.get_end())
		var found=false
		for key in patterns:
			var m=c._regex("^(?:"+patterns[key]+")(?= |,|$)").search(tail)
			if not m: continue
			if part.has(key):
				c._fail("Specify "+key+" only once per part.")
				return
			var first=m.get_string(1)
			match key:
				"anchor": part.anchor=c._text(first)
				"rotate": part.rotate=_vec(m)
				"bevel","tip": part[key]=first.to_float()
				"vary": part.vary=_number(c,first)
				"detail": part.detail=2 if first.to_lower()=="near only" else 1
				"copies":
					part.copies=_number(c,first)
					if m.get_string(2): part.step=_vec(m,2)
					else: part.orbit={"axis":m.get_string(5).to_lower(),"at":_vec(m,6)}
			found=true
			tail=tail.substr(m.get_end())
			break
		if not found:
			c._fail("Unknown part option “"+tail.left(100)+"”. Try rotated (0, 45, 0) or varying 10 percent.")
			return

static func _part(c,name:String,shape:String,channel:String,args:String)->Dictionary:
	var p={"name":c._text(name),"shape":shape.to_lower(),"channel":channel.to_lower()}
	if p.shape=="sphere": p.shape="ball"
	var xyz=_triple(c)
	var r="("+c.NUMBER+")"
	var m
	match p.shape:
		"box","ball":
			m=c._match("at "+xyz+" (?:sized|size|with size) "+xyz+"(.*)",args)
			if not m:
				c._fail(EXPECT)
				return {}
			p.at=_vec(m)
			p.size=_vec(m,4)
			_options(c,p,m.get_string(7))
		"rod":
			m=c._match("from "+xyz+" to "+xyz+" (?:with )?radius "+r+"(.*)",args)
			if not m:
				c._fail("Specify rod endpoints and radius, for example from (0, 0, 0) to (0, 1, 0) with radius 0.1.")
				return {}
			p.start=_vec(m)
			p.end=_vec(m,4)
			p.radius=m.get_string(7).to_float()
			_options(c,p,m.get_string(8))
		"ring":
			m=c._match("at "+xyz+" around "+AXIS+" (?:with )?radius "+r+" (?:and )?tube "+r+"(.*)",args)
			if not m:
				c._fail("Specify a ring center, axis, radius and tube, for example at (0, 1, 0) around y with radius 0.5 and tube 0.05.")
				return {}
			p.at=_vec(m)
			p.axis=m.get_string(4).to_lower()
			p.radius=m.get_string(5).to_float()
			p.tube=m.get_string(6).to_float()
			_options(c,p,m.get_string(7))
	return p

static func _index(parts:Array,label:String)->int:
	for i in parts.size():
		if parts[i].name.to_lower()==label.to_lower(): return i
	return -1

static func _plus(a:Array,b:Array)->Array:
	return [a[0]+b[0],a[1]+b[1],a[2]+b[2]]

static func _modify(parts:Array,name:String,action:String,value)->String:
	var index=_index(parts,name)
	if action=="add":
		if index>=0: return "Part “"+name+"” already exists. Use Replace part to revise it."
		parts.append(value.duplicate(true))
		index=parts.size()-1
	elif index<0: return "No part named “"+name+"”."
	var p=parts[index]
	match action:
		"replace":
			parts[index]=value.duplicate(true)
			parts[index].name=p.name
			p=parts[index]
		"remove":
			for sibling in parts:
				if sibling.get("anchor","").to_lower()==name.to_lower():
					return "Part "+sibling.name+" is attached to "+name+". Reattach or remove it first."
			parts.remove_at(index)
			return ""
		"rename":
			p.name=value
			for sibling in parts:
				if sibling.get("anchor","").to_lower()==name.to_lower(): sibling.anchor=value
		"move":
			if p.shape=="rod":
				p.start=_plus(p.start,value)
				p.end=_plus(p.end,value)
			else: p.at=_plus(p.at,value)
		"at":
			if p.shape=="rod": return "Move a rod by an offset, or set its start or end point."
			p.at=value.duplicate()
		"add_rotation": p.rotate=_plus(p.get("rotate",[0,0,0]),value)
		"anchor","size","rotate","channel","radius","tip","tube","bevel","vary","detail","start","end","axis":
			if value==null: p.erase(action)
			else: p[action]=value
		"repeat":
			for field in ["copies","orbit","step"]: p.erase(field)
			p.merge(value.duplicate(true),true)
	if p.has("anchor"):
		var anchor=_index(parts,p.anchor)
		if anchor<0 or anchor>=index: return "Choose an earlier part as the anchor for "+p.name+"."
		p.anchor=parts[anchor].name
	return ""

# Part names are also addresses for material overrides and collision filters.
# The same proposal that updates anchors must keep those addresses consistent.
static func _retarget(mesh:Dictionary,name:String,action:String,value)->String:
	if action not in ["rename","remove"]:return ""
	var prior=name.to_lower()
	var next=value.to_lower() if action=="rename" else ""
	if prior==next:return ""
	var layers=mesh.get("surfaces",{})
	var key="part:"+prior
	if layers.has(key):
		if next:
			if layers.has("part:"+next):return "The new name already has a material. Choose another name."
			layers["part:"+next]=layers[key]
		layers.erase(key)
		if layers.is_empty():mesh.erase("surfaces")
	var fit=mesh.get("collision",{})
	var ignored=fit.get("exclude",[])
	if prior in ignored:
		ignored.erase(prior)
		if next:
			if next in ignored:return "The new name is already excluded from collision."
			ignored.append(next)
			ignored.sort()
		if not ignored:fit.erase("exclude")
	return ""

static func _edit(c,target:String,action:String,label:String,value=null):
	if c.issue: return
	var name=c._text(label)
	var group=c._match("(?:the )?(.+?) (?:collection|family)",target)
	var refs=[]
	if group:
		if c.get("single_object")==true:
			c._fail("Switch to full editing to change a collection.")
			return
		var collection=c._text(group.get_string(1))
		for id in c.draft.props:
			if Family._is_member(c.draft.props[id],collection):
				refs.append({"table":"props","id":id})
		if not refs:
			c._fail("No collection named “"+collection+"”.")
			return
	else:
		refs.append(c._find(["props"],target))
	if c.issue: return
	var edits=0
	for ref in refs:
		var prop=c._get_record(ref)
		var original=prop.get("mesh",{})
		if original.get("locked",false):
			if group: continue
			c._fail("Unlock the design of "+prop.name+" before changing its parts.")
			return
		var mesh=original.duplicate(true)
		var patch={}
		var problem=""
		if action=="copy":
			# Explicit refresh replaces the full part list. Keep placement and
			# per-member art direction on every existing generated design.
			if prop.kind in ["portal","pickup","bridge","building"]:
				c._fail("Choose a solid prop with ordinary collision.")
				return
			if original.get("profile")=="atelier":
				mesh.kind="assembly"
				mesh.design=value.design.duplicate(true)
			else:
				mesh=value.duplicate(true)
				mesh.collection=""
				mesh.slot=0
				mesh.locked=false
				if not prop.has("lod"): patch.lod=LOD.DEFAULT.duplicate()
		else:
			if original.get("kind")!="assembly":
				c._fail(prop.name+" needs a custom design before it can have parts.")
				return
			problem=_modify(mesh.design.parts,name,action,value)
			if not problem:problem=_retarget(mesh,name,action,value)
		if not problem: problem=Atelier.validate(mesh)
		if problem:
			c._fail(prop.name+" · "+problem)
			return
		if original==mesh: continue
		if c.batches.size()>=Family.MAX_OPS:
			c._fail(LIMIT_ERROR)
			return
		patch.mesh=mesh
		c._patch(ref,patch)
		edits+=1
	if edits==0: c._fail("The targeted designs are locked or already match this edit.")

const LayerSolver=preload("res://addons/grove/assembly_model.gd")
const SIZES=LayerSolver.SIZES

static func _layers(c,m):
	var info=c._name(m.get_string(1))
	var pos=[m.get_string(2).to_float(),m.get_string(3).to_float()] if m.get_string(2) else c._free_position(c.zone)
	var parts=[]
	var words=c._regex("(?i)\\s*,?\\s+then\\s+").sub(m.get_string(4),"\n",true)
	for chunk in words.split("\n"):
		var item=c._match("(a|an|one|two|four|1|2|4) (?:("+"|".join(SIZES.keys())+") )?"+CHANNEL+" (box|boxes|balls?|spheres?) (?:named|called) "+PART+"(?: sized "+_triple(c)+")?",chunk)
		if not item or (not item.get_string(2) and not item.get_string(6)) or (item.get_string(2) and item.get_string(6)):
			c._fail("Give each layer a size. Try four slim trim boxes named Legs then a wide body box named Seat.")
			return
		var mode={"four":"corners","4":"corners","two":"pair","2":"pair"}.get(item.get_string(1).to_lower(),"single")
		var dims=SIZES[item.get_string(2).to_lower()].duplicate() if item.get_string(2) else _vec(item,6)
		parts.append({"name":c._text(item.get_string(5)),"shape":"box" if item.get_string(4).to_lower().begins_with("box") else "ball","channel":item.get_string(3).to_lower(),"size":dims,"layout":mode})
	if c.issue:return
	var prop={"kind":"box","name":info.name,"zone":c.zone,"pos":pos,"color":"#ffffff","lod":LOD.DEFAULT.duplicate()}
	var plan=LayerSolver.plan({"parts":parts},{"props":{info.id:prop}},{"table":"props","id":info.id,"record":prop})
	if plan.has("error"):
		c._fail(plan.error)
		return
	prop.mesh=plan.ops[0].value.mesh
	c._put("props",info.id,prop)

static func parse(c,s:String)->bool:
	var line=s.to_lower()
	if " by stacking " in line:
		var layers=c._match(c.ADD+"(?:a )?(?:design|assembly) (?:named|called) "+PART+"(?: at "+c.COORDS+")? by stacking (.+)",s)
		if layers:
			_layers(c,layers)
			return true
	if "design " in line or "assembly " in line:
		var create=c._match(c.ADD+"(?:custom )?(?:design|assembly) (?:named|called) "+PART+" (?:sized|with size) "+_triple(c)+"(.*)",s)
		if create:
			_new(c,create)
			return true
		var refresh=c._match("copy (?:the )?(?:design|assembly) (?:of|from) "+PART+" to (.+)",s)
		if refresh:
			if c.get("single_object")==true:
				c._fail("Use full editing to copy a design between objects.")
				return true
			var source=c._get_record(c._find(["props"],refresh.get_string(1))).get("mesh",{})
			if source.get("kind")!="assembly": c._fail("Choose a custom design as the source.")
			else: _edit(c,refresh.get_string(2),"copy",source.design.title,source)
			return true
	if " copies of " in line or " copy of " in line:
		var copies=c._match(c.ADD+"(?:([0-9]+) )?(?:copies|copy) of "+PART+" (?:named|called) "+PART+"((?:,| (?:at |in |with |spaced |spacing |using |starting at )).*)?",s)
		if copies:
			if not copies.get_string(1) and " copies of " in line:
				c._fail("Specify the number of copies to create.")
				return true
			_copies(c,copies)
			return true
	if " named " in line or " called " in line:
		var add=c._match(c.ADD+CHANNEL+" "+SHAPE+" (?:named|called) "+PART+" (?:to|on) "+PART+" ((?:at|from) *\\(.+)",s)
		if add:
			var part=_part(c,add.get_string(3),add.get_string(2),add.get_string(1),add.get_string(5))
			_edit(c,add.get_string(4),"add",add.get_string(3),part)
			return true
	if not " part " in line: return false
	var labels="(?:the )?part "+PART+" (?:of|on|in) "+PART
	var m=c._match("replace "+labels+" with (?:an? )?"+CHANNEL+" "+SHAPE+" (.+)",s)
	if m:
		_edit(c,m.get_string(2),"replace",m.get_string(1),_part(c,m.get_string(1),m.get_string(4),m.get_string(3),m.get_string(5)))
		return true
	m=c._match("(?:delete|remove) (?:the )?part "+PART+" (?:from|of|in) (.+)",s)
	if m:
		_edit(c,m.get_string(2),"remove",m.get_string(1))
		return true
	m=c._match("rename "+labels+" to (.+)",s)
	if m:
		_edit(c,m.get_string(2),"rename",m.get_string(1),c._text(m.get_string(3)))
		return true
	m=c._match("(move|rotate|resize) "+labels+" (to|by) "+_triple(c),s)
	if m:
		var op=m.get_string(1).to_lower()
		var relative=m.get_string(4).to_lower()=="by"
		if op=="resize" and relative:
			c._fail("Use Resize part to specify absolute dimensions.")
			return true
		if op=="move" and not relative: op="at"
		elif op=="rotate" and relative: op="add_rotation"
		elif op=="resize": op="size"
		_edit(c,m.get_string(3),op,m.get_string(2),_vec(m,5))
		return true
	m=c._match("set (?:the )?(channel|axis|radius|bevel|tip|tube|anchor|variation|detail|start|end|size|rotation|position) of "+labels+" to (.+)",s)
	if m:
		var key=m.get_string(1).to_lower()
		var raw=m.get_string(4)
		var value
		match key:
			"start","end","position","size","rotation":
				var vec=c._match(_triple(c),raw)
				if not vec:
					c._fail("Provide a triple, for example (0, 1, 0).")
					return true
				value=_vec(vec)
				key={"position":"at","rotation":"rotate"}.get(key,key)
			"variation":
				var pct=c._match("([0-9]+) ?(?:percent|%)",raw)
				if not pct:
					c._fail("Specify a variation from 1 to 45 percent.")
					return true
				key="vary"
				value=_number(c,pct.get_string(1))
			"detail":
				if raw.to_lower() not in ["near only","mid and near","all"]:
					c._fail("Choose near only, mid and near or all.")
					return true
				value={"near only":2,"mid and near":1,"all":null}[raw.to_lower()]
			"channel","axis": value=raw.to_lower()
			"anchor": value=c._text(raw)
			_:
				if not c._match(c.NUMBER,raw):
					c._fail("Enter a number for "+key+".")
					return true
				value=raw.to_float()
		_edit(c,m.get_string(3),key,m.get_string(2),value)
		return true
	m=c._match("(?:clear|reset) (?:the )?(anchor|rotation|bevel|tip|variation|detail|repetition) of "+labels,s)
	if m:
		var key=m.get_string(1).to_lower()
		key={"variation":"vary","rotation":"rotate","repetition":"repeat"}.get(key,key)
		_edit(c,m.get_string(3),key,m.get_string(2),{} if key=="repeat" else null)
		return true
	m=c._match("repeat "+labels+" ([0-9]+ times .+)",s)
	if m:
		var repeat={}
		_options(c,repeat," repeat "+m.get_string(3))
		if repeat.has("copies") and repeat.size()==2: _edit(c,m.get_string(2),"repeat",m.get_string(1),repeat)
		elif not c.issue: c._fail("Choose a single step or circular pattern.")
		return true
	return false
