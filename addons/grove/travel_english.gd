@tool
extends RefCounted
## Resolve named destinations against the current proposal. The resulting world
## contains world-space coordinates, never transient Node references or paths.
const Levels=preload("res://runtime/levels.gd")

static func surface(c,label:String,point:Array=[])->Dictionary:
	var p=c._get_record(c._find(["props"],label))
	if p.get("kind")!="level" or not p.get("level") is Dictionary or p.level.get("shape") not in Levels.SHAPES:
		c._fail("Choose a walkable surface, such as a room, landing or ramp.")
		return {}
	var at=p.merged({"pos":[0,0],"zone":c.draft.get("start"),"elevation":0})
	at.level={"width":10,"depth":8,"rise":4}.merged(p.level,true)
	var pos=point.duplicate() if point else at.pos.duplicate()
	var y=Levels.height_at(at,Vector2(pos[0],pos[1]))
	if not is_finite(y):
		return {"pos":pos,"zone":at.zone,"elevation":at.elevation}
	return {"pos":pos,"zone":at.zone,"elevation":y}

static func spawn(c,s:String)->bool:
	if not (" on " in s.to_lower() or " onto " in s.to_lower()):return false
	var m=c._match(c.ADD+'(?:actor|npc|character) (?:named|called) ("[^"]+"|[^"]+?) (?:on|onto) (.+?)(?: at '+c.COORDS+')?',s)
	if not m:return false
	var info=c._name(m.get_string(1))
	var rec=surface(c,m.get_string(2),c._xy(m,3) if m.get_string(3) else [])
	if not c.issue:
		rec.name=info.name
		c._enable_sim()
		c._put("actors",info.id,rec)
	return true

static func patrol(c,label:String,route:String):
	var ref=c._find(["actors"],label)
	if not ref:return
	var area=c._get_record(ref).zone
	var points=[]
	var elevated=false
	# Do not split commas inside coordinate pairs or words in object names.
	var delimiter=c._regex(r"\s*(?:,|and|then|->)\s*(?=\()|\s+(?:then|and|->)\s+")
	for raw in delimiter.sub(route,"\n",true).split("\n"):
		var stop=raw.strip_edges()
		var pair=c._match(c.COORDS+"(?: at elevation ("+c.NUMBER+")"+c.LENGTH+")?",stop)
		if pair:
			var point=c._xy(pair,1)
			if pair.get_string(3):
				elevated=true
				point.append(float(pair.get_string(3)))
			points.append(point)
		else:
			var target=c._match("(?:(?:on|onto) )?(.+?)(?: at "+c.COORDS+")?",stop)
			if not target:
				c._fail("Use a level or coordinates for each patrol stop.")
				return
			var landing=surface(c,target.get_string(1),c._xy(target,2) if target.get_string(2) else [])
			if c.issue:return
			if landing.zone!=area:
				c._fail("Patrol stops must share the actor's home zone. Use a schedule or reaction for portal travel.")
				return
			elevated=true
			points.append([landing.pos[0],landing.pos[1],landing.elevation])
		if points.size()>64:
			c._fail("Choose up to 64 patrol stops.")
			return
	if elevated:c._enable_sim()
	c._patch(ref,{"patrol":points})

static func destination(c,ref:Dictionary,m:RegExMatch,i:int)->Dictionary:
	var label=m.get_string(i+6)
	var activity=c._text(m.get_string(i+7))
	if label:
		var stop=surface(c,label)
		stop.activity=activity
		return stop
	var area=c._get_record(ref).get("zone","")
	var before=m.get_string(i)
	var after=m.get_string(i+4)
	var pos=c._xy(m,i+1)
	if before and after:c._fail("Name the destination zone only once.")
	elif before or after:
		var prior=c.issue
		area=c._id("zones",before if before else after)
		# "to Hall at (x,z)" can also name a point on a specific floor.
		# Existing zone names keep their original meaning.
		if before and not c.draft.zones.has(area) and not prior:
			var known=c._find(["props"],before)
			c.issue=prior
			if known:
				var landing=surface(c,before,pos)
				area=landing.get("zone",area)
				if not m.get_string(i+3) and not m.get_string(i+5):
					landing.activity=activity
					return landing
	var result={"zone":area,"pos":pos,"activity":activity}
	var first=m.get_string(i+3)
	var last=m.get_string(i+5)
	if first and last:c._fail("Give the destination one elevation.")
	elif first or last:result.elevation=float(first if first else last)
	return result
