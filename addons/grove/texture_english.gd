@tool
extends RefCounted
## These settings affect the project's streamed finishes. Object appearance,
## geometry, disk partitions and the simulation have their own vocabularies.
const Settings=preload("res://runtime/texture_settings.gd")
const SERVICE="(?:the )?(?:texture streaming|texture atlas(?:es)?|streaming textures)"
const MONITOR="(?:the )?texture (?:streaming )?(?:stats|statistics|monitor|overlay)"
const MEMORY="(?:texture|atlas|texture atlas) (?:streaming |memory )?(?:budget|limit|cap)"
const AMOUNT="(-?[0-9]+(?:\\.[0-9]+)?|\\.[0-9]+)[ -]?(kib|mib|kb|mb|kibibytes?|mebibytes?|kilobytes?|megabytes?)"
const VALUE="(-?[0-9]+(?:[.][0-9]+)?)"
const PER_FRAME="(?: per frame| each frame|/frame)"
const RESOLUTION="(?:maximum |max )?(?:texture (?:streaming |atlas )?|atlas )(?:tile |layer )?(?:size|resolution)"
const UNITS="(?:[ -]?(?:pixels?|px))?"
const RADIUS="texture (?:streaming |stream |load )?(?:distance|radius)"
const LAYERS="(?:texture )?atlas (?:layers|capacity|layer count)|layers per (?:texture )?atlas"
const STORAGE="(?:texture|texture atlas|atlas) (?:storage|compression)"
const CODEC="(zstd|zstandard|raw|uncompressed|lossless|off|none)"

static func _edit(c,key:String="",value:Variant=null)->bool:
	var cfg=c.draft.get("textures",{}).duplicate()
	if key: cfg[key]=value
	c._project({"textures":cfg})
	return true

static func _budget(c,m:RegExMatch)->bool:
	var amount=float(m.get_string(1))
	var unit=m.get_string(2).to_lower()
	var kib=amount
	match unit:
		"mib","mebibyte","mebibytes": kib*=1024.0
		"mb","megabyte","megabytes": kib=amount*1000000.0/1024.0
		"kb","kilobyte","kilobytes": kib=amount*1000.0/1024.0
	return _edit(c,"budget_kib",int(kib) if kib==floor(kib) else kib)

static func parse(c,s:String)->bool:
	var lower=s.to_lower()
	if not ("texture" in lower or "atlas" in lower): return false
	if c._match("(?:show|display|enable|turn on) "+MONITOR+"(?: during play)?|(?:turn|switch) "+MONITOR+" on",s):
		return _edit(c,"monitor",true)
	if c._match("(?:hide|disable|turn off) "+MONITOR+"|(?:turn|switch) "+MONITOR+" off",s):
		if not c.draft.has("textures"):
			c._fail("Texture streaming is off and its monitor is already hidden.")
			return true
		return _edit(c,"monitor",false)
	if c._match("(?:enable|turn on|use|start) "+SERVICE+"|(?:turn|switch) "+SERVICE+" on|stream textures",s):
		return _edit(c)
	if c._match("(?:disable|turn off|remove|stop) "+SERVICE+"|(?:turn|switch) "+SERVICE+" off",s):
		c._project({"textures":null})
		return true
	var m=c._match(c.SET+MEMORY+" to "+AMOUNT,s)
	if not m: m=c._match("(?:limit|cap) (?:the )?(?:textures|texture (?:memory|streaming)|"+MEMORY+") (?:to|at) "+AMOUNT,s)
	if not m: m=c._match("(?:use|allow|reserve|allocate) (?:up to )?"+AMOUNT+" for (?:streamed )?textures",s)
	if not m: m=c._match("use (?:a |an )?"+AMOUNT+" "+MEMORY,s)
	if m: return _budget(c,m)
	m=c._match(c.SET+RESOLUTION+" to "+VALUE+UNITS,s)
	if not m: m=c._match("(?:limit|cap) (?:the )?(?:textures|"+RESOLUTION+") (?:to|at) "+VALUE+"[ -]?(?:pixels?|px)",s)
	if not m: m=c._match("(?:use|stream) "+VALUE+"[ -]?(?:pixels?|px) (?:textures|atlas layers|texture tiles)",s)
	if m: return _edit(c,"size",c._number(m.get_string(1)))
	m=c._match(c.SET+"(?:"+LAYERS+") to "+VALUE+"(?: layers?)?",s)
	if not m: m=c._match("(?:use|allow|pack) (?:up to )?"+VALUE+" layers? (?:per |in each )(?:texture )?atlas",s)
	if not m: m=c._match("use "+VALUE+"[ -]layer (?:texture )?atlases",s)
	if m: return _edit(c,"layers",c._number(m.get_string(1)))
	m=c._match(c.SET+RADIUS+" to ("+c.NUMBER+")"+c.LENGTH,s)
	if not m: m=c._match("(?:stream|load) textures (?:within |up to |in a )("+c.NUMBER+")[ -]?(?:m|met(?:er|re)s?)(?: radius| of the player| of me| away)?",s)
	if m: return _edit(c,"radius",float(m.get_string(1)))
	m=c._match("(?:upload|load|stream) (?:up to |at most )?"+VALUE+" textures?"+PER_FRAME,s)
	if not m: m=c._match(c.SET+"texture (?:uploads?|upload limit|upload budget)(?:"+PER_FRAME+")? to "+VALUE+"(?: textures?)?(?:"+PER_FRAME+")?",s)
	if not m: m=c._match("(?:limit|cap) texture uploads (?:to|at) "+VALUE+PER_FRAME,s)
	if m: return _edit(c,"uploads",c._number(m.get_string(1)))
	m=c._match(c.SET+STORAGE+" to "+CODEC,s)
	if not m: m=c._match("use "+CODEC+" (?:textures|"+STORAGE+")",s)
	if not m: m=c._match("compress textures (?:with|using) "+CODEC,s)
	if m: return _edit(c,"compression","zstd" if m.get_string(1).to_lower() in ["zstd","zstandard","lossless"] else "raw")
	if c._match("(?:enable|turn on) (?:the )?texture compression|compress textures",s): return _edit(c,"compression","zstd")
	if c._match("(?:disable|turn off) (?:the )?texture compression",s): return _edit(c,"compression","raw")
	return false
