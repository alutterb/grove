@tool
extends RefCounted
## A limit follows a zone through renames. It is independent of camera settings.
const COUNT = "([0-9]{1,10}|[0-9]{1,3}(?:,[0-9]{3}){1,3})"
const LIMIT = "(?:triangle|geometry|polygon) (?:limit|cap|budget)"
const SUBJECT = "(?:the )?(?:zone |scene )?(.+?)"

static func parse(c, s:String)->bool:
	var m = c._match("(?:set|change|raise|lower) (?:the )?"+LIMIT+"(?:(?: for| in| of) "+SUBJECT+")? to "+COUNT+"(?: triangles?)?",s)
	if not m:
		m = c._match("(?:limit|cap) "+SUBJECT+" (?:at|to) "+COUNT+" triangles?",s)
	if not m:
		m = c._match("(?:set|change) "+SUBJECT+"['’]s "+LIMIT+" to "+COUNT+"(?: triangles?)?",s)
	var clear = false
	if not m:
		m = c._match("(?:remove|clear|reset|disable) (?:the )?"+LIMIT+"(?:(?: for| in| of| from) "+SUBJECT+")?",s)
		clear = true
	if not m: return false
	var label=m.get_string(1)
	var ref={"table":"zones","id":c.zone} if label.to_lower() in ["","this zone","this scene","the current zone","current zone"] else c._find(["zones"],label)
	if ref.is_empty(): return true
	var limit=null if clear else int(m.get_string(2).replace(",",""))
	if not clear and (limit<1 or limit>1000000000):
		c._fail("Choose a whole number from 1 to 1,000,000,000 triangles.")
	else:
		c._patch(ref,{"triangle_limit":limit})
	return true
