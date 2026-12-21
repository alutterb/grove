@tool
extends RefCounted
const Speech = preload("res://runtime/speech.gd")

static func _write(c, name:String, field:String, value:Variant):
	var ref = c._find(["actors"], name)
	if ref.is_empty(): return
	var spec = c._get_record(ref).get("voice",{"profile":"warm"}).duplicate()
	spec[field]=value
	var issue = Speech.validate(spec)
	if issue: c._fail(issue)
	else: c._patch(ref, {"voice":spec})

static func parse(c, s:String) -> bool:
	var m = c._match("give (.+?) (?:a |an )?([a-z]+) voice",s)
	if not m: m=c._match("(?:set|change) (.+?)['’]s voice to (?:a |an )?([a-z]+)(?: voice)?",s)
	if not m: m=c._match("(?:set|change) (?:the )?voice of (.+?) to ([a-z]+)",s)
	if m:
		_write(c,m.get_string(1),"profile",m.get_string(2).to_lower())
		return true
	m=c._match("(?:set|change) (.+?)['’]s (?:speaking |speech |voice )(speed|rate|pitch|volume) to ("+c.NUMBER+")(?: ?(d[bB]|x))?",s)
	if m:
		var field:String=m.get_string(2).to_lower()
		if field=="rate": field="speed"
		var suffix:String=m.get_string(4).to_lower()
		if suffix and ((field=="volume")!=(suffix=="db")):
			c._fail("Use dB for volume or x for speed and pitch.")
			return true
		_write(c,m.get_string(1),field,float(m.get_string(3)))
		return true
	m=c._match("(?:remove|clear|delete) (.+?)['’]s voice",s)
	if not m: m=c._match("(?:remove|clear) (?:the )?voice (?:of|from) (.+)",s)
	if m:
		c._patch(c._find(["actors"],m.get_string(1)),{"voice":null})
		return true
	m=c._match("(?:assign|set|change) (?:the )?speaker of (.+?) to (.+)",s)
	if m:
		var ref = c._find(["dialogue"],m.get_string(1))
		var speaker = c._find(["actors","props"],m.get_string(2))
		if not speaker.is_empty(): c._patch(ref,{"speaker":speaker.id})
		return true
	return false
