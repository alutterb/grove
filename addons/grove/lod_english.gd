@tool
extends RefCounted
const LOD=preload("res://runtime/lod.gd")

static func _change(c,label:String,spec:Variant)->bool:
	var ref=c._find(["props"],label)
	if ref.is_empty(): return true
	var prop=c._get_record(ref)
	if spec==null:
		if not prop.has("lod"): c._fail("This prop already uses one mesh at every distance.")
		else: c._patch(ref,{"lod":null})
		return true
	var draft=prop.duplicate()
	draft.lod=spec
	var issue=LOD.validate(draft)
	if issue: c._fail(issue)
	else: c._patch(ref,{"lod":spec})
	return true

static func parse(c,s:String)->bool:
	if not ("lod" in s.to_lower() or "detail" in s.to_lower()): return false
	var what="(?:lod|(?:mesh )?detail|levels? of detail)"
	var unit="(?: ?(?:met(?:er|re)s?|m))?"
	var distances="("+c.NUMBER+")"+unit+"(?: and |, ?| then )("+c.NUMBER+")"+unit
	var m=c._match("give (.+?) "+what+" distances? of "+distances,s)
	if not m: m=c._match("set (?:the )?"+what+" distances? (?:for|of) (.+?) to "+distances,s)
	if not m: m=c._match("(?:reduce|lower) (?:the )?detail (?:on|of|for) (.+?) at "+distances,s)
	if m: return _change(c,m.get_string(1),{"near":float(m.get_string(2)),"far":float(m.get_string(3))})
	m=c._match("(enable|disable|remove|clear|turn on|turn off) (?:the )?"+what+" (?:for|on|from) (.+)",s)
	if m:
		var enabled=m.get_string(1).to_lower() in ["enable","turn on"]
		if not enabled: return _change(c,m.get_string(2),null)
		var ref=c._find(["props"],m.get_string(2))
		if ref.is_empty(): return true
		return _change(c,m.get_string(2),c._get_record(ref).get("lod",LOD.DEFAULT).duplicate())
	return false
