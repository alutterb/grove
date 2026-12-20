@tool
extends RefCounted
## Disk partitions and the running game's model streaming cells are independent.
## Only page settings are exposed. File and directory names belong to the store.
const Partitions=preload("res://runtime/partitions.gd")
const VALUE="([0-9]+)"
const WIDTH="[ -]?(?:m|met(?:er|re)s?)"
const PAGE="(?:world |partition )?pages?"
const RING="(?:world )?partition rings?"
const MONITOR="(?:the )?(?:world )?partition (?:stats|statistics|monitor|overlay)"
const BUDGET=" ?(?:kib|kibibytes?)"

static func _edit(c,key:String="",value:String="")->bool:
	var settings=c.draft.get("partition",{}).duplicate()
	if key=="monitor":
		if value=="off" and not c.draft.has("partition"):
			c._fail("The partition monitor is already off in this single-file world.")
			return true
		settings.monitor=value=="on"
	elif key:
		if value.length()>8:
			c._fail("Use a whole number within the partition limits.")
			return true
		settings[key]=value.to_int()
	var error=Partitions.validate(settings)
	if error: c._fail(error)
	else: c._project({"partition":settings})
	return true

static func parse(c,s:String)->bool:
	var lower=s.to_lower()
	if not ("partition" in lower or "page" in lower or "single file" in lower or "one file" in lower or lower.begins_with("split ") or lower.begins_with("divide ")): return false
	if c._match("(?:show|display|enable|turn on) "+MONITOR+"(?: during play)?|(?:turn|switch) "+MONITOR+" on",s):
		return _edit(c,"monitor","on")
	if c._match("(?:hide|disable|turn off) "+MONITOR+"|(?:turn|switch) "+MONITOR+" off",s):
		return _edit(c,"monitor","off")
	if c._match("(?:enable|turn on|use) (?:the )?(?:world )?partitioning|(?:turn|switch) (?:world )?partitioning on|partition (?:the |my |this )?(?:world|project)|split (?:the |my |this )?(?:world|project) into (?:world )?partitions",s):
		return _edit(c)
	if c._match("(?:disable|turn off|remove) (?:the )?(?:world )?partitioning|(?:turn|switch) (?:world )?partitioning off|(?:store|save|keep) (?:the |my |this )?(?:world|project) (?:as|in) (?:a single file|one file)",s):
		c._project({"partition":null})
		return true
	var m=c._match(c.SET+"(?:world )?partition (?:size|width) to "+VALUE+"(?:"+WIDTH+")?",s)
	if not m: m=c._match("(?:use|create) "+VALUE+WIDTH+" (?:world )?partitions",s)
	if not m: m=c._match("(?:partition|split|divide) (?:the |my |this )?(?:world|project) into "+VALUE+WIDTH+" (?:square )?(?:partitions|regions|chunks)",s)
	if not m: m=c._match("(?:make|keep) (?:each |the )?(?:world )?partitions? "+VALUE+WIDTH+"(?: wide| across)?",s)
	if m: return _edit(c,"size",m.get_string(1))
	m=c._match("(?:cache|keep) (?:up to )?"+VALUE+" "+PAGE+"(?: in (?:the )?(?:cache|memory))?",s)
	if not m: m=c._match("use (?:a |an )?"+VALUE+"[ -]page (?:world |partition )?cache",s)
	if not m: m=c._match(c.SET+"(?:(?:world |partition )?page cache|partition cache)(?: size)? to "+VALUE+"(?: "+PAGE+")?",s)
	if m: return _edit(c,"cache",m.get_string(1))
	m=c._match("(?:prefetch|preload|read ahead by) "+VALUE+" (?:"+RING+"|rings? of (?:world )?partitions)",s)
	if not m: m=c._match(c.SET+"(?:world )?partition prefetch(?: radius)? to "+VALUE+"(?: rings?)?",s)
	if m: return _edit(c,"prefetch",m.get_string(1))
	if c._match("(?:disable|turn off|stop) (?:world )?partition prefetch(?:ing)?",s): return _edit(c,"prefetch","0")
	m=c._match(c.SET+"(?:world |partition )?page (?:size|budget|limit|size limit) to "+VALUE+BUDGET,s)
	if not m: m=c._match("(?:limit|cap) (?:each )?"+PAGE+" (?:to|at) "+VALUE+BUDGET,s)
	if not m: m=c._match("limit the data in (?:each|a) page to "+VALUE+BUDGET,s)
	if m: return _edit(c,"page_kib",m.get_string(1))
	return false
