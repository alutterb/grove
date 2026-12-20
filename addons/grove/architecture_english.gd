@tool
extends RefCounted
## Deterministic building commands. Reuse the scene compiler's spatial
## resolver, names and selection so an edit never regenerates the scene.
const Architecture = preload("res://runtime/architecture.gd")
const METERS = "(?: ?(?:m|met(?:er|re)s?))?"
const STYLE = "(studio|gallery|lodge|workshop)"
const SIDE = "(?:front|back|rear|left|right)"
const OPTIONS = "(?:the )?(windows|roof|occlusion|occlusion culling)"

static func _edit(c,label:String,delta:Dictionary,door_change:String=""):
	var ref = c._find(["props"],label)
	if ref.is_empty(): return
	var prop = c._get_record(ref)
	if prop.kind!="building":
		c._fail("Choose a walkable building. Try Build a lodge named Haven at (0, -6).")
		return
	var spec = prop.building.duplicate(true)
	if door_change:
		var side = delta.doors[0]
		delta.doors = spec.get("doors",["front"]).duplicate()
		if door_change=="add":
			if side not in delta.doors: delta.doors.append(side)
		elif side in delta.doors: delta.doors.erase(side)
		else:
			c._fail("This building has no %s door."%side)
			return
	spec.merge(delta,true)
	var error = Architecture.validate(spec)
	if error:
		c._fail(error)
		return
	c._patch(ref,{"building":spec})

static func _build(c,m:RegExMatch):
	var kind = m.get_string(4).to_lower()
	var spec = {"style":"studio" if kind=="building" else kind}
	var paint = m.get_string(3)
	var rest = m.get_string(5).strip_edges()
	if m.get_string(1):
		spec.width = float(m.get_string(1))
		spec.depth = float(m.get_string(2))
	var error = Architecture.validate(spec)
	if error:
		c._fail(error)
		return
	if not rest or c._match("(?:at|in|beside|next to|to the|near|left of|right of|behind|in front of) .+",rest):
		var label = kind.capitalize()
		var count = 1
		while c.draft.props.has(c._key(label)):
			count += 1
			label = kind.capitalize()+" "+str(count)
		rest = ("named "+label+" "+rest).strip_edges()
	# The common placement routine handles coordinates, relative placement,
	# colors and optional zones. The plan contains a single building put.
	if not c._place("Add a "+(paint+" " if paint else "")+"box "+rest) or c.issue: return
	var prop = c._get_record(c.here)
	prop.kind = "building"
	prop.building = spec
	c.batches.back().value = prop.duplicate(true)

static func parse(c,s:String)->bool:
	var num = "("+c.NUMBER+")"
	var dimensions = num+METERS+" ?(?:by|x|×) ?"+num+METERS
	var paint = "("+"|".join(c.COLORS.keys())+"|#[a-f0-9]{6})"
	var m = c._match(c.ADD+"(?:(?:walkable|enterable) )?(?:"+dimensions+" )?(?:"+paint+" )?(building|studio|gallery|lodge|workshop)(?: (.+))?",s)
	if m:
		_build(c,m)
		return true
	m = c._match("(?:paint|color|colour|repaint) (?:the )?(roof|trim|floor) (?:on|of) (.+?) "+paint,s)
	if m:
		var part = m.get_string(1).to_lower()+"_color"
		_edit(c,m.get_string(2),{part:c._color(m.get_string(3))})
		return true
	m = c._match("(?:resize |(?:set|change) (?:the )?(?:footprint|dimensions) of )(.+?) to "+dimensions,s)
	if m:
		_edit(c,m.get_string(1),{"width":float(m.get_string(2)),"depth":float(m.get_string(3))})
		return true
	m = c._match("(?:set|change) (?:the )?(doorway width|door width|wall height|building height|building width|building depth) (?:of|for|on) (.+?) to "+num+METERS,s)
	if m:
		var key = {"doorway width":"door_width","door width":"door_width","wall height":"height","building height":"height","building width":"width","building depth":"depth"}[m.get_string(1).to_lower()]
		_edit(c,m.get_string(2),{key:float(m.get_string(3))})
		return true
	m = c._match("(?:set|change) (?:the )?(?:building |architectural )?style of (.+?) to "+STYLE,s)
	if not m: m = c._match("(?:make|turn|change) (.+?) (?:(?:into|to) )?a "+STYLE,s)
	if m:
		_edit(c,m.get_string(1),{"style":m.get_string(2).to_lower()})
		return true
	m = c._match("(?:give (.+?) (?:a )?|(?:set|change) (?:the )?(?:doors?|entrances?) (?:of|for|on) (.+?) to )("+SIDE+"(?:(?:,? and |, ?)"+SIDE+")*)(?: (?:doors?|entrances?))?",s)
	if m:
		var doors = []
		for part in m.get_string(3).to_lower().replace(" and "," ").replace(","," ").split(" ",false):
			doors.append(part.replace("rear","back"))
		_edit(c,m.get_string(1)+m.get_string(2),{"doors":doors})
		return true
	m = c._match("(add|remove|delete) (?:(?:the|a) )?("+SIDE+") (?:door|entrance) (?:to|from|on) (.+)",s)
	if m:
		_edit(c,m.get_string(3),{"doors":[m.get_string(2).to_lower().replace("rear","back")]},m.get_string(1).to_lower())
		return true
	m = c._match(c.ADD+"(?:interior |internal )?(?:partition|dividing wall) (across|along) (.+)",s)
	if m:
		_edit(c,m.get_string(2),{"partition":m.get_string(1).to_lower()})
		return true
	m = c._match("(?:remove|delete) (?:the )?(?:interior |internal )?(?:partition|dividing wall) (?:in|from) (.+)",s)
	if m:
		_edit(c,m.get_string(1),{"partition":"none"})
		return true
	m = c._match("(enable|disable|add|remove|show|hide) "+OPTIONS+" (?:on|for|from|to|in) (.+)",s)
	if m:
		var option = m.get_string(2).to_lower().trim_suffix(" culling")
		_edit(c,m.get_string(3),{option:m.get_string(1).to_lower() in ["enable","add","show"]})
		return true
	return false
