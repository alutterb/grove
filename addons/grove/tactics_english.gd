@tool
extends RefCounted
const Tactics = preload("res://runtime/tactics.gd")
const TERMS={
	"field of view":"fov","pursuit speed":"speed","memory":"memory","attack reach":"reach",
	"attack interval":"interval","magazine":"magazine","magazine size":"magazine","reserve":"reserve",
	"reload time":"reload","weapon range":"range","cooldown":"cooldown","bolt speed":"speed",
	"gravity":"gravity","stun duration":"stun","critical multiplier":"critical"}
const UNITS={
	"fov":"degrees?","speed":"meters? per second|m/s","memory":"seconds?","interval":"seconds?",
	"reach":"meters?","reload":"seconds?","range":"meters?","cooldown":"seconds?","gravity":"m/s²|meters? per second squared",
	"stun":"seconds?","reserve":"rounds?","magazine":"rounds?"}

static func _edit(c,ref:Dictionary,field:String,key:String,value:Variant)->bool:
	if not ref: return true
	var existing=c._get_record(ref)
	if field=="weapon" and existing.get("kind")!="weapon":
		c._fail("Choose a weapon item.")
		return true
	if key=="":
		c._patch(ref,{field:null})
		return true
	var spec=existing.get(field,{}).duplicate(true)
	if field=="tactics" and not spec.has("style"): spec.style="guard"
	if field=="weapon" and not spec.has("type"): spec.type="bolt" if key in ["speed","gravity"] else "pulse"
	if key=="type" and spec.type!=value:
		if value!="bolt":
			spec.erase("speed")
			spec.erase("gravity")
		if value=="blade":
			for k in ["magazine","reserve","reload","range"]: spec.erase(k)
	if value==null: spec.erase(key)
	else: spec[key]=value
	var issue=Tactics.validate(spec) if field=="tactics" else Tactics.validate_weapon(spec)
	if issue: c._fail(issue)
	else: c._patch(ref,{field:spec})
	return true

static func parse(c, s:String)->bool:
	var m=c._match("give (.+?) (guard|flank|rush|cover) tactics",s)
	if m: return _edit(c,c._find(["enemies"],m.get_string(1)),"tactics","style",m.get_string(2).to_lower())
	m=c._match("assign (.+?) to squad (.+)",s)
	if m: return _edit(c,c._find(["enemies"],m.get_string(1)),"tactics","squad",c._key(m.get_string(2)))
	m=c._match("remove (.+?) from (?:the |its )?squad",s)
	if m: return _edit(c,c._find(["enemies"],m.get_string(1)),"tactics","squad",null)
	m=c._match("make (.+?) a (pulse|bolt|blade) weapon",s)
	if m: return _edit(c,c._find(["items"],m.get_string(1)),"weapon","type",m.get_string(2).to_lower())
	m=c._match("(?:reset|clear) (.+?)['’]s (tactics|weapon settings)",s)
	if m:
		if m.get_string(2).to_lower()=="tactics": return _edit(c,c._find(["enemies"],m.get_string(1)),"tactics","",null)
		return _edit(c,c._find(["items"],m.get_string(1)),"weapon","",null)
	if not s.to_lower().begins_with("set "): return false
	m=c._match("set (.+?)['’]s ("+"|".join(TERMS.keys())+") to (-?[0-9]+(?:\\.[0-9]+)?)(?: (.+))?",s)
	if not m: return false
	var what=m.get_string(2).to_lower()
	var key=TERMS[what]
	var unit=m.get_string(4)
	if unit!="" and (not UNITS.has(key) or not c._match(UNITS[key],unit)):
		c._fail("Check the units for "+what+".")
		return true
	var n=m.get_string(3).to_float()
	if what in ["field of view","pursuit speed","memory","attack reach","attack interval"]:
		return _edit(c,c._find(["enemies"],m.get_string(1)),"tactics",key,n)
	return _edit(c,c._find(["items"],m.get_string(1)),"weapon",key,n)
