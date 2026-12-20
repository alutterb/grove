@tool
extends RefCounted

## Both the English compiler and the model submit a room description here.
## All IDs, links, world transforms and edit operations are produced locally.
const Furniture = preload("res://addons/grove/furniture.gd")
const Levels = preload("res://runtime/levels.gd")
const Nav = preload("res://runtime/navigation.gd")
const Terrain = preload("res://runtime/terrain.gd")
const Settings = preload("res://runtime/settings.gd")
const Atelier = preload("res://runtime/atelier.gd")
const LOD = preload("res://runtime/lod.gd")
const TABLES = ["actors","props","enemies","zones","quests","items","factions","dialogue","goals"]
const PARAMETERS = ["width","depth","rise","style","doors","windows","roof","floor_finish","wall_finish"]
const MAX_ITEMS = 64
const COMMAND = "(?i)^(?:(?:please|can you|could you) )?(?:(?:turn|convert|transform|change) (.+?) (?:into (?:an? )?|to an? )|make (.+?) (?:into (?:an? )?|an? ))(.+)$"

# Preferred local placements [object, x, z, facing] in a 12 by 10 room.
# Explicit layouts override these suggestions. Positive Z points at the front.
const STYLE_FLOOR = {"studio":"plain","lodge":"wood","gallery":"marble","workshop":"metal"}
const DEFAULT_STYLES = {
	"tavern":{"style":"lodge","wall_finish":"stone"},
	"workshop":{"style":"workshop"},"lab":{"style":"workshop"},
	"library":{"style":"gallery"},"classroom":{"style":"gallery"}
}
const ALIASES = {"laboratory":"lab","inn":"tavern","pub":"tavern","bar":"tavern"}
const LAYOUTS = {
	"tavern":[["fireplace",0,-4.35,0],["counter",3.65,-2.9,0],
		["stool",2.7,-1.95,180],["stool",3.65,-1.95,180],["stool",4.6,-1.95,180],
		["table",-3,-2.35,0],["chair",-3,-3.5,0],["chair",-3,-1.2,180],
		["table",-3,1.8,0],["bench",-3,.72,0],["bench",-3,2.88,180],
		["table",3.2,1.8,0],["chair",3.2,.65,0],["chair",3.2,2.95,180],
		["barrel",-5.1,-4,0],["lantern",-1.7,4.2,0],["lantern",1.7,4.2,0]],
	"workshop":[["workbench",0,-4.2,0],["machine",-4.95,-2,90],["cabinet",3.8,-4.4,0],
		["stool",0,-3,180],["crate",-5,2,0],["desk",5,1,-90],["chair",3.95,1,90]],
	"library":[["bookshelf",-3.6,-4.45,0],["bookshelf",-1.8,-4.45,0],["bookshelf",0,-4.45,0],
		["bookshelf",1.8,-4.45,0],["bookshelf",3.6,-4.45,0],["desk",-3,1,0],["chair",-3,2,180],
		["sofa",5,.4,-90],["planter",5,2.5,0]],
	"bedroom":[["bed",-3,-3.6,0],["cabinet",3,-4.4,0],["desk",-5,2,90],["chair",-4,2,-90]],
	"lounge":[["sofa",-3,-2,0],["table",-3,-.5,0],["chair",-3,1,180],
		["bookshelf",3,-4.45,0],["planter",5,3,0]],
	"lab":[["machine",-4.5,-4,0],["machine",-2.7,-4,0],["workbench",3.5,-4,0],
		["stool",3.5,-3,180],["console",-4.7,1,90],["desk",4.5,1,-90],["chair",3.4,1,90]],
	"classroom":[["desk",0,-3,180],["chair",0,-4,0],["cabinet",4,-4.4,0],
		["table",-2.8,-1,0],["chair",-2.8,.1,180],["table",2.8,-1,0],["chair",2.8,.1,180],
		["table",-2.8,2,0],["chair",-2.8,3.1,180],["table",2.8,2,0],["chair",2.8,3.1,180]]
}

static func eligible(p:Dictionary)->bool:
	return p.get("kind")=="box" and not p.has("mesh") and not p.has("room_id")

static func wants(text:String)->bool:
	var m=RegEx.create_from_string(COMMAND).search(text.get_slice("\n",0).strip_edges().trim_suffix("."))
	if not m:return false
	var description=m.get_string(3).to_lower()
	var category=description.get_slice(" named ",0).get_slice(" called ",0).get_slice(" with ",0).get_slice(" without ",0)
	var noun=category.split(" ")[-1]
	# Keep ordinary prop transformations, dialogue and relative edits on their
	# existing paths. Any room theme is accepted, including unnamed interiors.
	if noun in Nav.SIZE or noun in Furniture.SIZES or noun in ["cube","portal","pickup","bridge","texture","finish","material"]:
		return false
	for prefix in ["member of ","bit ","little ","few ","lot ","pair of "]:
		if category.begins_with(prefix):return false
	return noun not in ["vase","urn","bowl","bottle","pedestal","pawn","pot","jug","object","prop","mesh","asset","radio","receiver","cupboard","plant"]

static func _number(v:Variant,lo:float,hi:float)->bool:
	return (v is int or v is float) and is_finite(v) and v>=lo and v<=hi

static func _title(v:Variant)->bool:
	return v is String and not v.strip_edges().is_empty() and v.length()<=80 and not v.contains("\n")

static func _size(p:Dictionary)->Vector3:
	var dims=p.get("mesh",{}).get("size",p.get("box_size",[1,1,1]))
	if p.kind in Nav.SIZE and p.kind!="box" and not p.has("mesh"):
		var span:Vector2=Nav.SIZE[p.kind]
		if p.kind=="sign":span.x=1.85
		if p.kind=="lantern":span=Vector2(.55,.55)
		return Vector3(span.x,1,span.y)*p.get("scale",1)
	return Vector3(dims[0],dims[1],dims[2])*p.get("scale",1)

static func _preset(title:String)->String:
	var label=title.to_lower().trim_suffix(" room")
	for key in LAYOUTS:
		if label==key or label.ends_with(" "+key):return key
	for key in ALIASES:
		if label==key or label.ends_with(" "+key):return ALIASES[key]
	if label.begins_with("furnished"):return "lounge"
	return ""

static func _spec(p:Dictionary,design:Dictionary,preset:String)->Dictionary:
	var dims=_size(p) if p.has("box_size") else Vector3(12,4,10)
	var spec={"shape":"room","width":maxf(4,dims.x),"depth":maxf(4,dims.z),"rise":maxf(2.6,dims.y),
		"style":"studio","doors":["front"],"roof":true,"windows":true}
	spec.merge(DEFAULT_STYLES.get(preset,{}),true)
	for key in PARAMETERS:
		if design.has(key):spec[key]=design[key]
	if not spec.has("floor_finish"):spec.floor_finish=STYLE_FLOOR.get(spec.style,"plain")
	return spec

static func _taken(world:Dictionary)->Dictionary:
	var taken={}
	for table in TABLES:
		for key in world.get(table,{}):
			taken[key]=true
			taken[world[table][key].get("name","").to_lower()]=true
	return taken

static func _unique(taken:Dictionary,base:String,id:bool=false)->String:
	var result=base
	var suffix=1
	while taken.has(result.to_lower()):
		suffix+=1
		var tail=("_" if id else " ")+str(suffix)
		result=base.left((48 if id else 80)-tail.length())+tail
	taken[result.to_lower()]=true
	return result

## Swap one prop in place. References, room membership, name, location and
## orientation survive unless explicitly renamed or turned.
static func item_patch(existing:Dictionary,item:Dictionary)->Dictionary:
	if existing.get("kind") not in Nav.SIZE:return {"error":"Choose a regular prop to replace."}
	if item.has("pos"):return {"error":"Move the object separately."}
	var patch=_item(item)
	if patch.has("error"):return patch
	for key in ["mesh","solid","lod","box_size","texture"]:
		if existing.has(key) and not patch.has(key):patch[key]=null
	if item.has("name"):patch.name=item.name
	if item.has("yaw"):patch.yaw=item.yaw
	if existing.get("solid")==false and not patch.has("scale"):patch.scale=1
	return patch

static func _item(item:Variant)->Dictionary:
	if not item is Dictionary or not _title(item.get("kind")):return {"error":"Give each item a kind."}
	for key in item:
		if key not in ["kind","name","pos","yaw","scale","color","mesh","size","box_size"]:
			return {"error":"Unknown room item setting %s."%str(key)}
	var kind:String=item.kind
	if not _title(item.get("name",kind)):return {"error":"Use 1 to 80 characters for an item name."}
	if not _number(item.get("scale",1),.15,5) or not _number(item.get("yaw",0),-3600,3600):
		return {"error":"Use scale 0.15 to 5 and yaw from -3600 to 3600 degrees."}
	if item.has("pos") and (not item.pos is Array or item.pos.size()!=2 or not _number(item.pos[0],-32,32) or not _number(item.pos[1],-32,32)):
		return {"error":"Use a local [x, z] inside the room."}
	var p={}
	if item.has("mesh") or item.has("size") or item.has("box_size"):
		if kind!="box":return {"error":"Use box for a custom assembly or block."}
		if item.has("mesh"):
			if not item.mesh is Dictionary or item.has("box_size"):return {"error":"Use a valid mesh for a custom item."}
			p={"kind":"box","mesh":item.mesh.duplicate(true),"lod":LOD.DEFAULT.duplicate()}
			if item.has("size"):p.mesh.size=item.size
			var issue=Atelier.validate(p.mesh)
			if issue:return {"error":issue}
		else:
			var dims=item.get("box_size",item.get("size"))
			if not dims is Array or dims.size()!=3 or not _number(dims[0],.15,64) or not _number(dims[1],.15,12) or not _number(dims[2],.15,64):
				return {"error":"Use box size [width, height, depth] in meters."}
			p={"kind":"box","box_size":dims}
	elif kind in Furniture.SIZES:p=Furniture.make(kind)
	elif kind in Nav.SIZE:p={"kind":kind}
	else:return {"error":"Unknown item kind %s. Provide an assembly for custom geometry."%kind}
	if item.has("color"):
		if not item.color is String or not RegEx.create_from_string("^#[0-9A-Fa-f]{6}$").search(item.color):return {"error":"Use #rrggbb for an item color."}
		p.color=item.color
	if item.has("scale"):
		p.scale=item.scale*p.get("scale",1.0)
		if not _number(p.scale,.15,5):return {"error":"The scaled item would be too small or too large."}
	return p

static func _blocked(spec:Dictionary)->Array:
	# Leave room for a person through each door. Keep the entrance itself
	# clear even with a model-specified position.
	var half=Vector2(spec.width,spec.depth)*.5
	var out=[]
	for side in spec.doors:
		match side:
			"front":out.append(Rect2(-1.2,half.y-1.45,2.4,1.45))
			"back":out.append(Rect2(-1.2,-half.y,2.4,1.45))
			"left":out.append(Rect2(-half.x,-1.2,1.45,2.4))
			"right":out.append(Rect2(half.x-1.45,-1.2,1.45,2.4))
	return out

static func _free(at:Vector2,span:Vector2,used:Array)->bool:
	var rect=Rect2(at-span*.5,span).grow(.06)
	for other in used:
		if rect.intersects(other):return false
	return true

static func _place(half:Vector2,span:Vector2,used:Array,wanted:Vector2,exact:bool)->Vector2:
	var limit=half-span*.5-Vector2.ONE*(Levels.WALL+.025)
	if limit.x<0 or limit.y<0:return Vector2.INF
	var center=wanted.clamp(-limit,limit)
	if exact and not center.is_equal_approx(wanted):return Vector2.INF
	if _free(center,span,used):return center
	if exact:return Vector2.INF
	# A bounded grid searches near the preferred spot, including wall edges.
	var best=Vector2.INF
	var distance=INF
	var cells=Vector2i((limit*4).ceil()).clamp(Vector2i.ONE,Vector2i(22,22))
	for z in cells.y+1:
		for x in cells.x+1:
			var at=(2*Vector2(x,z)/Vector2(cells)-Vector2.ONE)*limit
			var score=at.distance_squared_to(center)
			if score<distance and _free(at,span,used):
				distance=score
				best=at
	return best

const SEATS=["chair","stool","bench"]
const SURFACES=["table","desk","workbench","counter"]

# Offer seats around real tabletops, including resized and rotated ones.
# A workstation seats people along its working edge.
static func _seats(kind:String,at:Vector2,dims:Vector3,yaw:float)->Array:
	var x=dims.x*.5+.52
	var z=dims.z*.5+.52
	var offsets=[[0,z,180]]
	if kind=="table":offsets.append_array([[0,-z,0],[x,0,-90],[-x,0,90]])
	if kind=="counter":offsets.append_array([[dims.x*.34,z,180],[-dims.x*.34,z,180]])
	var seats=[]
	for o in offsets:seats.append([at+Vector2(o[0],o[1]).rotated(-deg_to_rad(yaw)),yaw+o[2]])
	return seats

static func plan(world:Dictionary,scope:Dictionary,design:Dictionary,allow_omissions:=false)->Dictionary:
	var id=scope.get("id","")
	var p=world.get("props",{}).get(id,{})
	if scope.get("table")!="props" or not eligible(p):
		return {"error":"Select a standalone blank box to turn into a room."}
	for key in design:
		if key not in PARAMETERS and key not in ["name","type","items"]:return {"error":"Unknown room setting %s."%str(key)}
	var title=design.get("type","room")
	if not _title(title) or not _title(design.get("name",title)):return {"error":"Use 1 to 80 characters for the room type and name."}
	var preset=_preset(title)
	var spec=_spec(p,design,preset)
	var issue=Levels.validate(spec)
	if issue:return {"error":issue}
	var origin=Vector2(p.pos[0],p.pos[1])
	var turn=deg_to_rad(p.get("yaw",0))
	var floor_y=p.get("elevation",Terrain.height(world.zones[p.zone],origin,Settings.extent(world)))
	var taken=_taken(world)
	var name=design.get("name",title.capitalize()).strip_edges()
	var change={"kind":"level","level":spec,"elevation":floor_y,"scale":1,
		"name":p.name if name.to_lower()==p.name.to_lower() else _unique(taken,name)}
	for key in ["texture","box_size"]:
		if p.has(key):change[key]=null
	var ops=[{"op":"patch","table":"props","id":id,"value":change}]
	var slots=LAYOUTS.get(preset,[]).duplicate()
	var items=design.get("items",[])
	if not items is Array or items.size()>MAX_ITEMS:return {"error":"Provide up to %s room items."%MAX_ITEMS}
	var defaults=not design.has("items")
	if defaults:
		for slot in slots:items.append({"kind":slot[0]})
	var half=Vector2(spec.width,spec.depth)*.5
	var used=_blocked(spec)
	if world.start==p.zone and absf(world.get("spawn_elevation",0)-floor_y)<1.8:
		var start=(Vector2(world.spawn[0],world.spawn[1])-origin).rotated(turn)
		used.append(Rect2(start-Vector2.ONE*.5,Vector2.ONE))
	# Reserve explicit positions first so omitted positions adapt to them.
	var ordered=[]
	for item in items:
		if item is Dictionary and item.has("pos"):ordered.append(item)
	var seats=[]
	var sitting=[]
	for item in items:
		if item is Dictionary and item.has("pos"):continue
		if not defaults and item is Dictionary and item.get("kind") in SEATS:sitting.append(item)
		else:ordered.append(item)
	ordered.append_array(sitting)
	var warnings=PackedStringArray()
	var n=0
	for item in ordered:
		var child=_item(item)
		if child.has("error"):return child
		var target=Vector2(-.7 if n%2==0 else .7, -.82 if n%4<2 else .65)*half
		var yaw=0.0
		for slot in slots:
			if slot[0]==item.kind:
				target=Vector2(slot[1]/6.0,slot[2]/5.0)*half
				yaw=slot[3]
				slots.erase(slot)
				break
		if not defaults and item.kind in SURFACES and not preset:
			target=Vector2(-.48 if n%2==0 else .48,-.44 if n%4<2 else .44)*half
		if item.has("pos"):
			target=Vector2(item.pos[0],item.pos[1])
			yaw=0
		elif not defaults and item.kind in SEATS and seats:
			# Distribute requested chairs across the tables before doubling up.
			var group=seats.pop_front()
			var seat=group.pop_front()
			target=seat[0]
			yaw=seat[1]
			if group:seats.append(group)
		yaw=item.get("yaw",yaw)
		var dims=_size(child)
		var angle=deg_to_rad(yaw)
		var span=Vector2.from_angle(angle).abs()*dims.x+Vector2.from_angle(angle+PI/2).abs()*dims.z
		var at=_place(half,span,used,target,item.has("pos"))
		if at==Vector2.INF or dims.y>spec.rise+.001:
			if defaults:continue
			var label=item.get("name",item.kind.capitalize()).strip_edges()
			if not allow_omissions:
				return {"error":"No clear space for %s. Move it, reduce its size or enlarge the room."%label}
			var reason="no free floor space at that spot" if item.has("pos") else "no free floor space"
			if dims.y>spec.rise+.001:reason="taller than the room"
			warnings.append("Skipped %s (%s)."%[label,reason])
			continue
		if not defaults and item.kind in SURFACES:seats.append(_seats(item.kind,at,dims,yaw))
		used.append(Rect2(at-span*.5,span))
		var pos=origin+at.rotated(-turn)
		var rotation=yaw+p.get("yaw",0)
		if absf(rotation)>3600:rotation=wrapf(rotation,-180,180)
		var key=_unique(taken,id.left(30)+"_"+item.kind,true)
		child.merge({"zone":p.zone,"room_id":id,"pos":[pos.x,pos.y],"yaw":rotation,"elevation":floor_y,
			"name":_unique(taken,item.get("name",item.kind.capitalize()).strip_edges())})
		ops.append({"op":"put","table":"props","id":key,"value":child})
		n+=1
	return {"ops":ops,"room_warnings":warnings} if warnings else {"ops":ops}

# Offline authoring. This parser only supplies design data: local placement
# and all persistence rules are shared with the model path.
const COUNTS=["zero","one","two","three","four","five","six","seven","eight","nine","ten","eleven","twelve"]
const SINGULAR={"benches":"bench","bookshelves":"bookshelf","shelves":"bookshelf","boxes":"box","cacti":"cactus","machinery":"machine","shelf":"bookshelf","bar":"counter","bar stools":"stool","bar stool":"stool","workbenches":"workbench"}
const FINISHES={"wooden":"wood","timber":"wood","steel":"metal","metallic":"metal","stonework":"stone","brickwork":"brick"}
const SIDES="(front|back|rear|left|right)"
const SURFACE="(wooden|wood|timber|stonework|stone|brickwork|brick|metallic|metal|steel|marble|plain)"

static func _selected(c,label:String)->Dictionary:
	if c._match("(?:this|the|the selected|my|the current|selected) (?:blank )?(?:box|cube|square|block|object)",label):label="it"
	return c._find(["props"],label)

static func _resize(c,s:String)->bool:
	var n="("+c.NUMBER+")"+c.LENGTH
	var dim=" ?(?:by|x|×) ?"+n
	var m=c._match("(?:resize |(?:set|change) (?:the )?(?:footprint|dimensions|size) of )(.+?) to "+n+dim+"(?:"+dim+")?",s)
	var axis=c._match(c.SET+"(height|rise|width|depth) (?:of|for|on) (.+?) to "+n,s)
	if not m and not axis:return false
	var prior=c.issue
	var ref=_selected(c,m.get_string(1) if m else axis.get_string(2))
	var p=c._get_record(ref)
	if axis and axis.get_string(1).to_lower()=="height" and p.get("level",{}).get("shape")=="room":
		return c.Walkable._edit(c,axis.get_string(2),{"rise":float(axis.get_string(3))})
	if p.get("kind")!="box" or p.has("mesh"):
		c.issue=prior
		return false
	var dims=_size(p)
	if m:
		dims.x=float(m.get_string(2))
		dims.z=float(m.get_string(3))
		if m.get_string(4):
			dims.y=dims.z
			dims.z=float(m.get_string(4))
	else:
		var idx={"width":0,"height":1,"rise":1,"depth":2}[axis.get_string(1).to_lower()]
		dims[idx]=float(axis.get_string(3))
	if not _number(dims.x,.15,64) or not _number(dims.y,.15,12) or not _number(dims.z,.15,64):
		c._fail("Use a width and depth of 0.15 to 64 meters and a height of 0.15 to 12 meters.")
	else:c._patch(ref,{"box_size":[dims.x,dims.y,dims.z],"scale":1})
	return true

static func _contents(c,detail:String,design:Dictionary):
	var items=[]
	var remove=[]
	var slots=LAYOUTS.get(_preset(design.type),[])
	var parts=c._regex(",? +and +|, *| *; *| +with +").sub(detail,"\n",true)
	for part in parts.split("\n",false):
		var label=part.strip_edges()
		if c._regex(r"\b(?:floor(?:s|ing)?|walls?|entrances?|doors?|windows?|roofs?|dimensions|position|footprint|elevation|height|ceiling)\b").search(label):continue
		var header=c._match("(?:(?:a|an|the|some) )?(?:([0-9]+|"+"|".join(COUNTS)+"|no|without) )?(.+?)(?: (?:named|called) (.+))?",label)
		if not header:continue
		var amount=header.get_string(1).to_lower()
		var desc=header.get_string(2)
		var raw=desc.to_lower()
		var noun=raw.split(" ")[-1]
		var kind=SINGULAR.get(raw,SINGULAR.get(noun,noun.trim_suffix("s")))
		var custom=kind not in Furniture.SIZES and kind not in Nav.SIZE
		if amount in ["without","no"]:
			remove.append(kind)
			continue
		var count=1
		if amount:count=int(amount) if amount.is_valid_int() else COUNTS.find(amount)
		elif noun!=kind and noun.ends_with("s"):
			count=maxi(2,slots.filter(func(slot):return slot[0]==kind).size())
		if count<1 or count+items.size()>MAX_ITEMS:
			c._fail("Choose 1 to %s items in total."%MAX_ITEMS)
			return
		var item={"kind":kind}
		if custom:
			if not _title(desc):
				c._fail("Give each custom object a short description.")
				return
			var title=desc.capitalize()
			item={"kind":"box","name":title,"mesh":Furniture.custom(title).mesh}
		if header.get_string(3):item.name=c._text(header.get_string(3))
		var color=raw.get_slice(" ",0)
		if c.COLORS.has(color):item.color=c.COLORS[color]
		for i in count:items.append(item)
	if items:design.items=items
	elif remove:
		design.items=[]
		for slot in slots:
			if not slot[0] in remove:design.items.append({"kind":slot[0]})

const PRESERVE="(?:keep|preserve|maintain|keeping|preserving) (?:its |the )?(?:current |original |same )?(?:position|size|dimensions|scale|location|footprint|rotation)(?: and (?:dimensions|size|orientation|rotation|position))?"

static func _describe(c,s:String)->Dictionary:
	var design={}
	var desc=c._regex("[.,]? "+PRESERVE+"$").sub(s,"")
	var n="("+c.NUMBER+")"+c.LENGTH
	var dimensions=c._regex(n+" ?(?:by|x|×) ?"+n).search(desc)
	if dimensions:
		design.width=float(dimensions.get_string(1))
		design.depth=float(dimensions.get_string(2))
		desc=desc.replace(dimensions.get_string(),"").strip_edges()
	var raised=c._regex(n+" (?:high|tall|(?:ceiling|wall) height)").search(desc)
	if raised:design.rise=float(raised.get_string(1))
	var m=c._match("(.+?)(?: (?:named|called) (.+?))?(?:,? (with|without|containing|including|featuring|equipped with|filled with) (.+))?",desc)
	if not m:
		c._fail("Give the room a type or name.")
		return {}
	design.type=m.get_string(1).strip_edges()
	if m.get_string(2):design.name=c._text(m.get_string(2))
	var style=c._regex(r"\b(studio|lodge|workshop|gallery)\b").search(design.type)
	if style:design.style=style.get_string(1).to_lower()
	for material in c._regex("\\b"+SURFACE+" (floors?|flooring|walls?)\\b").search_all(desc):
		var finish=material.get_string(1).to_lower()
		var key="wall_finish" if material.get_string(2).to_lower().begins_with("wall") else "floor_finish"
		design[key]=FINISHES.get(finish,finish)
	var doors=[]
	for entrance in c._regex(SIDES+" (?:entrance|door)|(?:entrance|door) (?:on|at) (?:the )?"+SIDES).search_all(desc):
		var side=(entrance.get_string(1)+entrance.get_string(2)).to_lower().replace("rear","back")
		if side not in doors:doors.append(side)
	if doors:design.doors=doors
	if c._regex(r"\b(?:no|without) (?:a )?(?:doors?|entrances?)\b").search(desc):design.doors=[]
	for feature in ["windows","roof"]:
		if c._regex("\\b(?:no|without) (?:a )?"+feature+"\\b").search(desc):design[feature]=false
	if c._regex(r"\b(?:empty|unfurnished|bare|no furniture|without furniture)\b").search(desc):
		design.items=[]
	elif m.get_string(4):
		_contents(c,("without " if m.get_string(3).to_lower()=="without" else "")+m.get_string(4),design)
	return design

static func parse(c,s:String)->bool:
	# A Brief may split a room request into sentences before invoking English.
	if c.batches and c._match(PRESERVE,s) and c._get_record(c.here).has("level"):
		return c.batches.any(func(op):return op.get("id")==c.here.id and op.get("value",{}).has("level"))
	if not c._regex("^(?:detach|set|change|adjust|resize|make|turn|convert|transform) ").search(s):return false
	var detach=c._match("detach (.+?) from (?:its|the|this) room",s)
	if detach:
		var ref=_selected(c,detach.get_string(1))
		if not c._get_record(ref).has("room_id"):c._fail("Select an item attached to a room.")
		else:c._patch(ref,{"room_id":null})
		return true
	var surface=c._match(c.SET+"(floor|wall)s?(?: finish| material)? (?:of|for|on) (.+?) to "+SURFACE,s)
	if surface:
		var finish=surface.get_string(3).to_lower()
		var field=surface.get_string(1).to_lower()+"_finish"
		return c.Walkable._edit(c,surface.get_string(2),{field:FINISHES.get(finish,finish)})
	if _resize(c,s):return true
	var m=c._regex(COMMAND).search(s)
	if not m:return false
	var swap=c._match("(?:("+("|".join(c.COLORS.keys()))+") )?(?:(?:wooden|metal|stone|wood) )?("+"|".join(Furniture.SIZES.keys())+")(?: (?:called|named) (.+))?",m.get_string(3))
	if swap:
		var previous_issue=c.issue
		var target=_selected(c,m.get_string(1)+m.get_string(2))
		var existing=c._get_record(target)
		if not eligible(existing) and not existing.has("room_id"):
			c.issue=previous_issue
			return false
		var item={"kind":swap.get_string(2).to_lower()}
		if swap.get_string(1):item.color=c._color(swap.get_string(1))
		if swap.get_string(3):item.name=c._text(swap.get_string(3))
		var patch=item_patch(existing,item)
		if patch.has("error"):c._fail(patch.error)
		else:c._patch(target,patch)
		return true
	if not wants(s):return false
	var prior=c.issue
	var ref=_selected(c,m.get_string(1)+m.get_string(2))
	if not eligible(c._get_record(ref)):
		c.issue=prior
		return false
	var design=_describe(c,m.get_string(3))
	if c.issue:return true
	var result=plan(c.draft,ref,design)
	if result.has("error"):c._fail(result.error)
	else:
		for op in result.ops:
			if op.op=="patch":c._patch(ref,op.value)
			else:c._put("props",op.id,op.value)
		c.here=ref
	return true
