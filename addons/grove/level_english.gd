@tool
extends RefCounted
## Compile multilevel spaces to ordinary, independent prop records.
const Levels=preload("res://runtime/levels.gd")
const STYLE="(studio|lodge|gallery|workshop)"
const METERS="(?: ?(?:m|met(?:er|re)s?))?"
const FACE="(?: facing (north|south|east|west))?"
const YAW={"north":0,"south":180,"east":-90,"west":90}
const AXES=[Vector2.DOWN,Vector2.RIGHT,Vector2.UP,Vector2.LEFT]
const COUNT=["one","two","three","four","five","six","seven","eight","nine","ten","eleven","twelve"]
const SHAPE="(room|deck|platform|stairs|staircase|ramp|tunnel|footbridge|walkable bridge|bridge)"
const SIDE="(?:front|back|rear|left|right)"

static func _shape(raw:String)->String:
	var key=raw.to_lower()
	return {"platform":"deck","staircase":"stairs","footbridge":"bridge","walkable bridge":"bridge"}.get(key,key)

static func _part(c,base:Dictionary,id:String,title:String,offset:Vector2,y:float,yaw:float,spec:Dictionary):
	if c.issue:return
	var error=Levels.validate(spec)
	if error:
		c._fail(error)
		return
	c._put("props",c._key(id),{"name":title,"zone":base.zone,"pos":[base.pos[0]+offset.x,base.pos[1]+offset.y],"kind":"level","elevation":y,"yaw":yaw,"level":spec.duplicate(true)})

static func _tower(c,m:RegExMatch)->bool:
	var word=m.get_string(1).to_lower()
	var count=int(word) if word.is_valid_int() else COUNT.find(word)+1
	if count<1 or count>12:
		c._fail("Choose 1 to 12 stories. Each story is independently editable.")
		return true
	var style=m.get_string(2).to_lower()
	if not style:style="studio"
	var details=c._name(m.get_string(3))
	var zone=c._id("zones",m.get_string(4)) if m.get_string(4) else c.zone
	var base={"zone":zone,"pos":c._xy(m,5)}
	var floor_y=float(m.get_string(7)) if m.get_string(7) else 0.0
	var floor_spec={"shape":"room","width":20,"depth":20,"rise":4,"style":style}
	var pad={"shape":"deck","width":4,"depth":4,"rise":4,"rails":false,"style":style}
	var run={"shape":"stairs","width":4,"depth":8,"rise":4,"style":style}
	var link={"shape":"bridge","width":4,"depth":8,"rise":4,"style":style}
	for i in count:
		var num=str(i+1)
		var side=AXES[i%4]
		var next=AXES[(i+1)%4]
		var y=floor_y+4*i
		var room=floor_spec.duplicate()
		room.roof=i==count-1
		room.doors=[Levels.SIDES[i%4]] if i else ["front","back"]
		_part(c,base,details.id+"_"+num,details.name+" "+num,Vector2.ZERO,y,0,room)
		_part(c,base,details.id+"_landing_"+num,details.name+" landing "+num,12*side,y,0,pad)
		if i==count-1:break
		var angle=90*(i%4)
		_part(c,base,details.id+"_stairs_"+num,details.name+" stairs "+num,12*side+6*next,y,angle-90,run)
		_part(c,base,details.id+"_corner_"+num,details.name+" corner "+num,12*(side+next),y+4,0,pad)
		_part(c,base,details.id+"_bridge_"+num,details.name+" bridge "+num,6*side+12*next,y+4,angle,link)
	if not c.issue:c.here={"table":"props","id":details.id+"_"+str(count)}
	return true

static func _edit(c,label:String,delta:Dictionary,door_change:String="")->bool:
	var prior=c.issue
	var ref=c._find(["props"],label)
	var prop=c._get_record(ref)
	if prop.get("kind")!="level":
		# Shared syntax also addresses buildings and terrain features.
		c.issue=prior
		return false
	var spec=prop.level.duplicate(true)
	if door_change:
		var side=delta.doors[0]
		delta.doors=spec.get("doors",["front","back"]).duplicate()
		if door_change=="add":
			if side not in delta.doors:delta.doors.append(side)
		elif side in delta.doors:delta.doors.erase(side)
		else:c._fail("This room has no %s door."%side)
	spec.merge(delta,true)
	var error=Levels.validate(spec)
	if error:c._fail(error)
	else:c._patch(ref,{"level":spec})
	return true

static func _build(c,m:RegExMatch)->bool:
	# Leave classic decorative bridges to the original prop grammar.
	if m.get_string(4).to_lower()=="bridge" and not m.get_string(1) and not m.get_string(3) and not m.get_string(6) and not m.get_string(8):return false
	var shape=_shape(m.get_string(4))
	var spec={"shape":shape,"width":8.0,"depth":8.0,"rise":4.0}
	if m.get_string(1):
		spec.width=float(m.get_string(1))
		spec.depth=float(m.get_string(2))
	if m.get_string(3):spec.style=m.get_string(3).to_lower()
	var bottom=float(m.get_string(6)) if m.get_string(6) else 0.0
	if m.get_string(7):spec.rise=float(m.get_string(7))-bottom
	var error=Levels.validate(spec)
	if error:
		c._fail(error)
		return true
	var rest=m.get_string(5)
	if not rest or c._match("(?:at|in|beside|next to|near|left of|right of|behind|in front of) .+",rest):
		var label=shape.capitalize()
		var index=1
		while c.draft.props.has(c._key(label)):
			index+=1
			label=shape.capitalize()+" "+str(index)
		rest=("named "+label+" "+rest).strip_edges()
	if not c._place("Add a box "+rest) or c.issue:return true
	var prop=c._get_record(c.here)
	prop.merge({"kind":"level","level":spec,"elevation":bottom,"yaw":YAW.get(m.get_string(8).to_lower(),0)},true)
	c.batches.back().value=prop.duplicate(true)
	return true

static func _level(c,label:String)->Dictionary:
	var prop=c._get_record(c._find(["props"],label))
	if prop.get("kind")!="level":
		c._fail("Choose a room or another walkable structure.")
		return {}
	return prop

static func _stack(c,m:RegExMatch):
	var info=c._name(m.get_string(1))
	var ref=c._find(["props"],m.get_string(2))
	var p=c._get_record(ref)
	if p.get("kind")!="level" or p.level.shape!="room":
		c._fail("Stack a room above another room.")
		return
	var spec=p.level.duplicate(true)
	spec.roof=false
	c._patch(ref,{"level":spec.duplicate(true)})
	spec.roof=true
	_part(c,p,info.id,info.name,Vector2.ZERO,p.elevation+spec.rise,p.get("yaw",0),spec)

static func _span(p:Dictionary,axis:int)->float:
	var swapped=posmod(roundi(p.get("yaw",0)/90.0),2)
	return p.level.width if axis==swapped else p.level.depth

# A room needs a centered doorway on the connecting face. Deck rails
# are a single pair, so a side approach must open both sides.
static func _open_end(c,ref:Dictionary,direction:Vector2):
	var p=c._get_record(ref)
	var local=direction.rotated(deg_to_rad(p.get("yaw",0))).round()
	var side=Levels.SIDES[AXES.find(local)]
	var spec=p.level.duplicate(true)
	if spec.shape=="room":
		var doors=spec.get("doors",Levels.DEFAULTS.doors).duplicate()
		if side in doors:return
		doors.append(side)
		spec.doors=doors
	elif side in ["left","right"]:
		if spec.shape=="tunnel":
			c._fail("Turn the tunnel to face the connecting span.")
			return
		if not spec.get("rails",true):return
		spec.rails=false
	else:return
	c._patch(ref,{"level":spec})

static func _connect(c,m:RegExMatch):
	var ends=[c._find(["props"],m.get_string(1)),c._find(["props"],m.get_string(2))]
	var a=c._get_record(ends[0])
	var b=c._get_record(ends[1])
	if a.get("kind")!="level" or b.get("kind")!="level":
		c._fail("Choose two walkable structures.")
		return
	if a.zone!=b.zone or a.level.shape in Levels.SLOPES or b.level.shape in Levels.SLOPES:
		c._fail("Connect two flat structures in one zone.")
		return
	if a.elevation>b.elevation:
		ends.reverse()
		var swap=a
		a=b
		b=swap
	var delta=Vector2(b.pos[0]-a.pos[0],b.pos[1]-a.pos[1])
	if (delta.x!=0 and delta.y!=0) or fmod(a.get("yaw",0),90)!=0 or fmod(b.get("yaw",0),90)!=0:
		c._fail("Align centers on X or Z and rotate both endpoints to multiples of 90 degrees.")
		return
	var axis=0 if delta.x!=0 else 1
	var start=_span(a,axis)/2.0
	var gap=delta.length()-start-_span(b,axis)/2.0
	if gap<2:
		c._fail("Leave at least two meters between the edges of the structures.")
		return
	var dir=delta.normalized()
	var yaw=rad_to_deg(atan2(-dir.x,-dir.y))
	var shape=_shape(m.get_string(3))
	var rise=b.elevation-a.elevation
	if shape not in ["ramp","stairs","bridge"] or (shape=="bridge" and rise!=0):
		c._fail("Use a footbridge between equal levels or stairs or a ramp for a rise.")
		return
	var info=c._name(m.get_string(4))
	var width=min(4.0,_span(a,1-axis),_span(b,1-axis))
	var spec={"shape":shape,"width":width,"depth":gap,"rise":4 if shape=="bridge" else rise,"style":a.level.get("style","studio")}
	_open_end(c,ends[0],dir)
	_open_end(c,ends[1],-dir)
	_part(c,a,info.id,info.name,dir*(start+gap/2.0),a.elevation,yaw,spec)

static func parse(c,s:String)->bool:
	if not c._regex(r"\b(?:room|deck|platform|stairs|staircase|ramp|tunnel|bridge|footbridge|building|tower|block|stack|copy|duplicate|on|onto|elevation|resize|footprint|dimensions|rise|width|depth|studio|lodge|gallery|workshop|style|shape|doors?|entrances?|windows|roof|rails|railings)\b").search(s):return false
	var num="("+c.NUMBER+")"+METERS
	var at="(?: at elevation "+num+")?"
	var dim=num+" ?(?:by|x|×) ?"+num
	var m=c._match(c.ADD+"([0-9]+|"+"|".join(COUNT)+")[ -](?:stor(?:ey|y|ies|eys)|level|floor) (?:"+STYLE+" )?(?:building|tower|block) (?:named|called) (.+?)(?: in (.+?))? at "+c.COORDS+at,s)
	if m:return _tower(c,m)
	m=c._match(c.ADD+"(?:"+dim+" )?(?:"+STYLE+" )?"+SHAPE+"(?: (.+?))?(?: (?:at|from) elevation "+num+"(?: to (?:elevation )?"+num+")?)?"+FACE,s)
	if m:return _build(c,m)
	m=c._match("stack (?:a )?room (?:named|called) (.+?) (?:above|on top of|on) (.+)",s)
	if m:
		_stack(c,m)
		return true
	m=c._match("connect (.+?) to (.+?) with (?:a )?"+SHAPE+" (?:named|called) (.+)",s)
	if m:
		_connect(c,m)
		return true
	m=c._match("(?:copy|duplicate) (.+?) (?:as|named|called) (.+?)(?: in (.+?))? at "+c.COORDS+at,s)
	if m:
		var p=_level(c,m.get_string(1)).duplicate(true)
		if c.issue:return true
		var info=c._name(m.get_string(2))
		p.name=info.name
		p.pos=c._xy(m,4)
		if m.get_string(3):p.zone=c._id("zones",m.get_string(3))
		if m.get_string(6):p.elevation=float(m.get_string(6))
		c._put("props",info.id,p)
		return true
	m=c._match("(?:move|place|put|position) (.+?) (?:on|onto) (.+?)(?: at "+c.COORDS+")?",s)
	if m:
		var ref=c._find(["props","actors"],m.get_string(1))
		if c.issue:return true
		var landing=c.Travel.surface(c,m.get_string(2),c._xy(m,3) if m.get_string(3) else [])
		if c.issue:return true
		if ref.table=="actors":c._enable_sim()
		c._patch(ref,landing)
		return true
	m=c._match("(?:"+c.SET+"spawn elevation to "+num+"|reset (?:the )?spawn elevation)",s)
	if m:
		c._project({"spawn_elevation":float(m.get_string(1)) if m.get_string(1) else null})
		return true
	m=c._match("(set|change|reset) (?:the )?(arrival )?elevation (?:of|for|on) (.+?)(?: to "+num+")?",s)
	if m:
		var prior=c.issue
		var ref=c._find(["props"] if m.get_string(2) else ["props","actors"],m.get_string(3))
		if ref.is_empty() and not m.get_string(2) and m.get_string(1).to_lower()!="reset":
			c.issue=prior
			return false
		var field="arrival_elevation" if m.get_string(2) else "elevation"
		var reset=m.get_string(1).to_lower()=="reset"
		if reset != m.get_string(4).is_empty():c._fail("Set an elevation to a number or reset it.")
		elif field=="arrival_elevation" and c._get_record(ref).get("kind")!="portal":c._fail("Choose a portal.")
		elif reset and c._get_record(ref).get("kind")=="level":c._fail("Structures require a floor elevation. Set it to 0 for world zero.")
		elif ref:
			if ref.table=="actors" and not reset:c._enable_sim()
			c._patch(ref,{field:null if reset else float(m.get_string(4))})
		return true
	m=c._match("(?:resize |(?:set|change) (?:the )?(?:footprint|dimensions) of )(.+?) to "+dim,s)
	if m:return _edit(c,m.get_string(1),{"width":float(m.get_string(2)),"depth":float(m.get_string(3))})
	m=c._match(c.SET+"(rise|width|depth) (?:of|for|on) (.+?) to "+num,s)
	if m:return _edit(c,m.get_string(2),{m.get_string(1).to_lower():float(m.get_string(3))})
	m=c._match(c.SET+"(?:building |architectural )?style of (.+?) to "+STYLE,s)
	if not m:m=c._match("(?:make|turn|change) (.+?) (?:(?:into|to) )?a "+STYLE,s)
	if m:return _edit(c,m.get_string(1),{"style":m.get_string(2).to_lower()})
	m=c._match(c.SET+"shape of (.+?) to "+SHAPE,s)
	if m:return _edit(c,m.get_string(1),{"shape":_shape(m.get_string(2))})
	m=c._match("(?:give (.+?) (?:a )?|(?:set|change) (?:the )?(?:doors?|entrances?) (?:of|for|on) (.+?) to )((?:"+SIDE+"(?:(?:,? and |, ?)"+SIDE+")*)|no|none)(?: (?:doors?|entrances?))?",s)
	if m:
		var doors=[]
		for part in m.get_string(3).to_lower().replace(" and "," ").replace(","," ").split(" ",false):
			if part not in ["no","none"]:doors.append(part.replace("rear","back"))
		return _edit(c,m.get_string(1)+m.get_string(2),{"doors":doors})
	m=c._match("(add|remove|delete) (?:(?:the|a) )?("+SIDE+") (?:door|entrance) (?:to|from|on) (.+)",s)
	if m:return _edit(c,m.get_string(3),{"doors":[m.get_string(2).to_lower().replace("rear","back")]},m.get_string(1).to_lower())
	m=c._match("(enable|disable|add|remove|show|hide) (?:the )?(windows|roof|rails|railings) (?:on|for|from|to|in) (.+)",s)
	if m:return _edit(c,m.get_string(3),{m.get_string(2).to_lower().replace("railings","rails"):m.get_string(1).to_lower() in ["enable","add","show"]})
	return false
