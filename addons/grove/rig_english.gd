@tool
extends RefCounted
## Optional actor appearance and movement. Keep placement and story fields intact.
const Rig = preload("res://runtime/rig.gd")
const Retarget = preload("res://runtime/retarget.gd")
const Playable = preload("res://runtime/playable.gd")
const OWNER = "(?:(.+?)['’]s|its|her|his|their)"
const FIT = {"body width":"width","rig width":"width","leg length":"leg_ratio","leg ratio":"leg_ratio",
	"detail":"detail","rig detail":"detail","motion":"motion","accessory":"accessory"}

static func _owner(label:String)->String:
	return label if label else "this actor"

static func _change(c, name:String, fields:Dictionary, clear:=false) -> bool:
	var ref = c._find(["actors"],name)
	if ref.is_empty(): return true
	if clear or (not c._get_record(ref).has("rig") and (fields.values()==[null] or fields=={"feet":false})):
		c._patch(ref,{"rig":null})
		return true
	var spec = c._get_record(ref).get("rig",{}).duplicate(true)
	spec.merge(fields,true)
	for key in fields:
		if fields[key]==null: spec.erase(key)
	var issue = Rig.validate(Playable.rig_defaults(spec))
	if issue: c._fail(issue)
	else: c._patch(ref,{"rig":spec})
	return true

static func _fitting(c,s:String)->bool:
	var m=c._match("(?:reset|clear|remove) "+OWNER+" ("+"|".join(FIT.keys())+")",s)
	if m:
		return _change(c,_owner(m.get_string(1)),{FIT[m.get_string(2).to_lower()]:null})
	var setting="(?:set|adjust|change) "+OWNER+" "
	var factor="("+c.NUMBER+") ?(%|percent|x|×)?"
	m=c._match(setting+"(body width|rig width|leg length|leg ratio|motion speed|motion strength|motion amount) to "+factor,s)
	if m:
		var name=_owner(m.get_string(1))
		var field=m.get_string(2).to_lower()
		var value=float(m.get_string(3))
		if m.get_string(4).to_lower() in ["%","percent"]: value/=100.0
		if field in FIT: return _change(c,name,{FIT[field]:value})
		return _adjust(c,name,"motion","speed" if field=="motion speed" else "amount",value)
	m=c._match(setting+"(?:rig )?detail to (full|simple)",s)
	if m: return _change(c,_owner(m.get_string(1)),{"detail":m.get_string(2).to_lower()})
	m=c._match("give (.+?) (full|simple) (?:rig )?detail",s)
	if m: return _change(c,m.get_string(1),{"detail":m.get_string(2).to_lower()})
	m=c._match("(?:attach|add|put) (?:an? |the )?(?:(\\S+) )?(lantern|baton|hat|pack) (?:to|on|in) "+OWNER+" (left hand|right hand|head|back)",s)
	if m:
		var item=m.get_string(2).to_lower()
		var hue=c._color(m.get_string(1) if m.get_string(1) else "gold")
		return _change(c,_owner(m.get_string(3)),{"accessory":{"item":item,"socket":m.get_string(4).to_lower(),"color":hue}})
	m=c._match(setting+"accessory colou?r to (.+)",s)
	if m: return _adjust(c,_owner(m.get_string(1)),"accessory","color",c._color(m.get_string(2)))
	m=c._match(setting+"motion hand to (left|right)",s)
	if m: return _adjust(c,_owner(m.get_string(1)),"motion","hand",m.get_string(2).to_lower())
	m=c._match("(?:make|have|let) (.+?) ("+"|".join(Retarget.CLIPS)+")(?: with (?:(?:the|their|its|his|her) )?(left|right) hand)?",s)
	if m:
		var name=m.get_string(1)
		var ref=c._find(["actors"],name)
		if ref.is_empty(): return true
		var hand=m.get_string(3).to_lower()
		var motion=Retarget.create(c._get_record(ref).get("rig",{}),m.get_string(2).to_lower(),hand if hand else "right")
		return _change(c,name,{"motion":motion})
	var transfer="(?:retarget|copy|transfer) "
	m=c._match(transfer+OWNER+" motion (?:to|onto) (.+)",s)
	if not m: m=c._match(transfer+"(?:the )?motion from (.+?) (?:to|onto) (.+)",s)
	if m:
		# Snapshot the original fit. Later refits or removal of the source
		# must leave the recipient independent and preserve its own wardrobe.
		var ref=c._find(["actors"],_owner(m.get_string(1)))
		if ref.is_empty(): return true
		var src=Playable.rig_defaults(c._get_record(ref).get("rig",{}))
		if not src.has("motion"):
			c._fail("Give the source a motion first, such as Have Ada wave.")
			return true
		return _change(c,m.get_string(2),{"motion":Retarget.copy(src.motion)})
	return false

static func _adjust(c,name:String,section:String,key:String,value:Variant)->bool:
	var ref=c._find(["actors"],name)
	if ref.is_empty(): return true
	var spec=c._get_record(ref).get("rig",{})
	if not spec.has(section):
		c._fail("Choose an accessory first." if section=="accessory" else "Choose a motion first.")
		return true
	var edit=spec[section].duplicate(true)
	edit[key]=value
	return _change(c,name,{section:edit})

static func parse(c,s:String) -> bool:
	s = c._regex("^(set|adjust|change|remove|clear|reset) (?:its|her|his|their) (?=(?:rig|hair colou?r|skin colou?r|gait|gesture|stance|height|reach)\\b)").sub(s,"$1 this actor's ")
	var m = c._match("(enable|disable|turn on|turn off) (?:foot placement|foot IK) (?:for|on) (.+)",s)
	if m: return _change(c,m.get_string(2),{"feet":m.get_string(1).to_lower() in ["enable","turn on"]})
	m = c._match("(?:have|make|let) (.+?) (?:reach for|touch) (.+?)(?: with (?:(?:the|their|its|his|her) )?(left|right) hand)?(?: at ([0-9]+(?:\\.[0-9]+)?) ?(?:m|meters?|metres?))?",s)
	if m:
		var prop=c._find(["props"],m.get_string(2))
		if prop.is_empty(): return true
		var hand=m.get_string(3).to_lower()
		var height=float(m.get_string(4)) if m.get_string(4) else 1.15
		return _change(c,m.get_string(1),{"reach":{"prop":prop.id,"hand":hand if hand else "right","height":height}})
	m = c._match("stop (.+?) (?:from )?reaching",s)
	if m: return _change(c,m.get_string(1),{"reach":null})
	if _fitting(c,s): return true
	m = c._match("(?:reset|clear) (.+?)['’]s (?:rig )?(height|skin|hair|stance|gait|gesture|reach)(?: colou?r)?",s)
	if m:
		var edit={}
		edit[m.get_string(2).to_lower()]=null
		return _change(c,m.get_string(1),edit)
	m = c._match("(?:set|change) (.+?)['’]s (hair|skin) colou?r to (.+)",s)
	if m:
		var edit={}
		edit[m.get_string(2).to_lower()]=c._color(m.get_string(3))
		return _change(c,m.get_string(1),edit)
	m = c._match("(?:rig|dress) (.+?) as (?:an? )?(?:(tall|compact|regular) )?(traveler|traveller|pilot|mechanic)",s)
	if m:
		var edit = {"style":m.get_string(3).to_lower().replace("traveller","traveler")}
		if m.get_string(2): edit.body=m.get_string(2).to_lower()
		return _change(c,m.get_string(1),edit)
	m = c._match("(?:give|assign) (.+?) (?:an? )?(tall|compact|regular) (?:body|rig)",s)
	if m: return _change(c,m.get_string(1),{"body":m.get_string(2).to_lower()})
	m = c._match("(?:set|adjust|change) (?:(.+?)['’]s (?:actor |rig )?height|(?:rig |actor )height (?:of|for) (.+?)) to ([0-9]+(?:\\.[0-9]+)?) ?(?:m|meters?|metres?)?",s)
	if m:
		return _change(c,m.get_string(1)+m.get_string(2),{"height":float(m.get_string(3))})
	m = c._match("(?:give (.+?) (?:an? )?([a-z]+) (gait|gesture|stance)|(?:set|change) (.+?)['’]s (gait|gesture|stance) to ([a-z]+))",s)
	if m:
		var k = (m.get_string(3)+m.get_string(5)).to_lower()
		var edit={}
		edit[k]=(m.get_string(2)+m.get_string(6)).to_lower()
		return _change(c,m.get_string(1)+m.get_string(4),edit)
	m = c._match("(?:remove|clear|reset) (?:(.+?)['’]s rig|(?:the )?rig (?:on|of|from|for) (.+))",s)
	if m: return _change(c,m.get_string(1)+m.get_string(2),{},true)
	return false
