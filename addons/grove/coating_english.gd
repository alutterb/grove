@tool
## Commands share the normal proposal and validation path. Imported maps come
## through explicit Studio import commands or a validated project recipe.
## only through a separate picker. Text alone never reads a texture file.
const Atelier=preload("res://runtime/atelier.gd")
const Family=preload("res://addons/grove/atelier_english.gd")
const Colors=preload("res://addons/grove/finish_english.gd")
const Finish=preload("res://runtime/finish.gd")
const Coating=preload("res://runtime/coating.gd")
const LEVELS={"near":2,"mid":1,"medium":1,"far":0}
const FIELDS="(roughness|metallic|metalness|rotation|tiles|tiling|relief|seed|resolution|tint)"
const TARGET='((?:"[^"]*"|[^"])+?)'
const PART='("[^"]+"|.+?)'

static func _field(c,key:String,raw:String):
	var text=raw.strip_edges().to_lower()
	if key=="tint":return Colors._tint(c,text)
	if key=="rotation": text=text.trim_suffix(" degrees").trim_suffix("°")
	if key=="resolution": text=text.trim_suffix(" pixels").trim_suffix("px")
	if not c._match(c.NUMBER,text) or not is_finite(text.to_float()):
		c._fail("Give the material "+key+" a finite number.")
		return null
	var number=text.to_float()
	if key=="resolution":
		if not (number==64 or number==128 or number==256 or number==512):
			c._fail("Choose material resolution 64, 128, 256 or 512 pixels.")
			return null
		return int(number)
	var bounds=Finish.RANGES[key]
	if number<bounds[0] or number>bounds[1] or (key=="seed" and floorf(number)!=number):
		c._fail("Choose material %s between %s and %s%s."%[key,bounds[0],bounds[1]," (whole number)" if key=="seed" else ""])
		return null
	return int(number) if key=="seed" else number

static func _recipe(c,description:String,suffix:String)->Dictionary:
	var tokens=description.to_lower().split(" ",false)
	var pattern=tokens[-1]
	if not Coating.PALETTE.has(pattern):
		c._fail("Choose a material from "+", ".join(Coating.PALETTE.keys())+".")
		return {}
	var recipe={"pattern":pattern}
	var quality=""
	for i in tokens.size()-1:
		var word=tokens[i]
		if word in Colors.QUALITIES and not quality:
			quality=word
			recipe.merge(Colors.QUALITIES[quality])
		elif not recipe.has("tint"):
			recipe.tint=Colors._tint(c,word)
		else:
			c._fail("Choose one material quality and one tint.")
			return {}
	if not suffix or c.issue:return recipe
	var supplied={}
	if recipe.has("tint"):supplied.tint=true
	var items=c._regex("\\s*,\\s*(?:and +)?| +and +").sub(suffix,"\n",true)
	for item in items.split("\n"):
		var m=c._match(FIELDS+" +(?:(?:of|to) +)?(.+)",item.strip_edges())
		if not m:
			c._fail("Unknown material setting “"+item.left(80)+"”. Try with seed 3 and roughness 0.6.")
			return {}
		var key=Colors.FIELDS[m.get_string(1).to_lower()]
		if supplied.has(key):
			c._fail("Choose "+key+" only once per material.")
			return {}
		supplied[key]=true
		recipe[key]=_field(c,key,m.get_string(2))
		if c.issue:return {}
	return recipe

static func _target(c,label:String)->Dictionary:
	var part=c._match("(?:the )?part "+PART+" (?:of|on|in) (.+)",label)
	if part:
		return {"label":part.get_string(2),"key":"part:"+c._text(part.get_string(1)).to_lower()}
	var channel=c._match("(?:the )?(?:channel )?"+Family.CHANNELS+"(?: channel)? (?:of|on|in) (.+)",label)
	if channel:return {"label":channel.get_string(2),"key":channel.get_string(1).to_lower()}
	return {"label":label,"key":"all"}

static func _material(mesh:Dictionary,key:String,action:String,value)->String:
	if key!="all" and mesh.kind!="assembly":return "Channel and part materials require a custom design."
	var layers=mesh.get("surfaces",{}).duplicate(true)
	var inherited="all"
	if key.begins_with("part:"):
		var part_name=key.substr(5)
		var slot=mesh.design.parts.find_custom(func(p):return p.name.to_lower()==part_name)
		if slot<0:return "No part named “"+part_name+"”."
		var channel=mesh.design.parts[slot].channel
		if layers.has(channel):inherited=channel
	match action:
		"apply": layers[key]=value.duplicate(true)
		"set":
			if not layers.has(key):
				if not layers.has(inherited) or value.amount==null:
					return "Apply a material to that target before tuning it."
				# Fork the nearest explicit assignment so its other users stay intact.
				layers[key]=layers[inherited].duplicate(true)
			var surface=layers[key]
			if surface.pattern=="source" and value.field not in ["tiles","rotation","relief"]:
				return "For imported maps, change tiles, rotation or relief. Replace the source to change other settings."
			if value.amount==null:surface.erase(value.field)
			else:surface[value.field]=value.amount
		"clear": layers.erase(key)
		"clear_all":
			if key!="all":return "Choose an object or collection to clear all its materials."
			layers.clear()
		_:return "Unknown material request."
	if layers:mesh.surfaces=layers
	else:mesh.erase("surfaces")
	return ""

static func _collision(mesh:Dictionary,action:String,value)->String:
	if action=="box":
		mesh.erase("collision")
		return ""
	if action=="fitted":
		var fit=mesh.get("collision",{}).duplicate(true)
		fit.mode="fitted"
		fit.level=value
		mesh.collision=fit
		return ""
	if not mesh.has("collision"):return "Use fitted collision before excluding or including a part."
	if mesh.kind!="assembly":return "Only a custom design has named collision parts."
	if not mesh.design.parts.any(func(p):return p.name.to_lower()==value):
		return "No part named “"+value+"”."
	var names=mesh.collision.get("exclude",[]).duplicate()
	if action=="exclude" and value not in names:
		names.append(value)
		names.sort()
	elif action=="include":names.erase(value)
	if names:mesh.collision.exclude=names
	else:mesh.collision.erase("exclude")
	return ""

# Reused by the local material importer after decoding and verifying all maps.
# Resolve each member and validate the entire proposal before emitting edits.
static func _edit(c,target:String,action:String,value=null):
	if c.issue:return
	var material=action in ["apply","set","clear","clear_all"]
	var selection=_target(c,target) if material else {"label":target,"key":"all"}
	if c.issue:return
	var label=selection.label
	var collection=c._match("(?:the )?(.+?) (?:collection|family)",label)
	var every=label.to_lower()=="all generated assets"
	var group=every or collection!=null
	var refs=[]
	if group:
		if c.get("single_object")==true:
			c._fail("Use full editing to change more than one design.")
			return
		var family=c._text(collection.get_string(1)) if collection else ""
		for id in c.draft.props:
			var p=c.draft.props[id]
			if p.get("mesh",{}).get("profile")=="atelier" and (every or Family._is_member(p,family)):
				refs.append({"table":"props","id":id})
		if refs.is_empty():
			c._fail("No matching generated assets. Check the collection name.")
			return
	else:
		var ref=c._find(["props"],label)
		if c.issue:return
		if c.get("single_object")==true and c.here!=ref:
			c._fail("Focus on that asset before editing it.")
			return
		refs.append(ref)
	var pending=[]
	var skipped=0
	for ref in refs:
		var prop=c._get_record(ref)
		var old=prop.get("mesh",{})
		if old.get("profile")!="atelier":
			# Preserve the older texture command on ordinary, ungenerated props.
			if action=="clear" and selection.key=="all" and not group:
				c._patch(ref,{"texture":"plain"})
			else:c._fail("Choose a generated asset or custom design.")
			return
		if old.locked:
			if group:
				skipped+=1
				continue
			c._fail("Unlock the design of "+prop.name+" before changing it.")
			return
		if material and prop.has("finish"):
			c._fail("Clear the finish of "+prop.name+" before applying individual materials.")
			return
		var mesh=old.duplicate(true)
		var problem=_material(mesh,selection.key,action,value) if material else _collision(mesh,action,value)
		# Allow a base treatment before the first solid in this proposal.
		# Named parts must already exist. The final graph always validates.
		var preparing=mesh.kind=="assembly" and mesh.design.parts.is_empty()
		if not problem and not preparing:problem=Atelier.validate(mesh)
		if problem:
			c._fail(prop.name+" · "+problem)
			return
		if old==mesh:continue
		if c.batches.size()+pending.size()>=Family.MAX_OPS:
			c._fail("Split this request into batches of at most 2,048 edits.")
			return
		pending.append([ref,mesh])
	if pending.is_empty():
		c._fail("Unlock a design in the collection first." if skipped==refs.size() else "No changes. Check the target and its current settings.")
		return
	for op in pending:c._patch(op[0],{"mesh":op[1]})

static func parse(c,s:String)->bool:
	var line=s.to_lower()
	var m
	if "material" in line:
		m=c._match("(?:apply|use) (?:an? )?([^ ]+(?: [^ ]+){0,2}) material (?:to|on|for) "+TARGET+"(?: with (.+))?",s)
		if m:
			var recipe=_recipe(c,m.get_string(1),m.get_string(3))
			_edit(c,m.get_string(2),"apply",recipe)
			return true
		m=c._match("(?:set|change) (?:the )?material "+FIELDS+" (?:of|on|for) "+TARGET+" to (.+)",s)
		if m:
			var key=Colors.FIELDS[m.get_string(1).to_lower()]
			var raw=m.get_string(3)
			var amount=null if raw.to_lower() in ["default","automatic"] else _field(c,key,raw)
			_edit(c,m.get_string(2),"set",{"field":key,"amount":amount})
			return true
		m=c._match("(?:clear|reset|remove) (?:the )?material "+FIELDS+" (?:of|on|for|from) (.+)",s)
		if m:
			_edit(c,m.get_string(2),"set",{"field":Colors.FIELDS[m.get_string(1).to_lower()],"amount":null})
			return true
		m=c._match("(?:clear|reset|remove) (?:the )?(all materials|material) (?:of|from|on) (.+)",s)
		if m:
			_edit(c,m.get_string(2),"clear" if m.get_string(1).to_lower()=="material" else "clear_all")
			return true
	if "collision" in line:
		m=c._match("(?:use|enable) (?:a )?(fitted|box) collision (?:for|on) (.+?)(?: at (near|mid|medium|far) detail)?",s)
		if m:
			var mode=m.get_string(1).to_lower()
			if mode=="box" and m.get_string(3):c._fail("Choose a detail level only for fitted collision.")
			else:_edit(c,m.get_string(2),mode,LEVELS.get(m.get_string(3).to_lower(),2))
			return true
		m=c._match("(exclude|include) (?:the )?part "+PART+" (?:from|in) (?:the )?collision (?:on|of|for) (.+)",s)
		if m:
			_edit(c,m.get_string(3),m.get_string(1).to_lower(),c._text(m.get_string(2)).to_lower())
			return true
	return false
