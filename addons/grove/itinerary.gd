@tool
extends RefCounted
## Translate one route, placement, hand-in or ordered objective into Brief
## commands. Lookups use the caller's draft after all prior sentences.
## Returned commands still go through Brief permissions, replay and review.
const English = preload("res://addons/grove/english.gd")
const STYLES = {
	"oasis":"oasis", "green":"oasis", "lush":"oasis", "garden":"oasis",
	"industrial":"industrial", "factory":"industrial", "mechanical":"industrial",
	"desert":"desert", "arid":"desert", "sandy":"desert",
	"empty":"empty", "blank":"empty", "bare":"empty"
}
const ACTIONS = {
	"enter":"enter", "visit":"enter", "reach":"enter", "head to":"enter", "walk to":"enter",
	"travel to":"enter", "go to":"enter", "return to":"enter", "go back to":"enter",
	"interact with":"use", "activate":"use", "inspect":"use", "use":"use", "read":"use",
	"light":"use", "touch":"use", "ring":"use", "press":"use", "switch on":"use",
	"collect":"collect", "pick up":"collect", "retrieve":"collect", "fetch":"collect",
	"talk to":"talk to", "speak to":"talk to", "speak with":"talk to", "report to":"talk to",
	"defeat":"defeat",
	"entering":"enter", "visiting":"enter", "reaching":"enter", "walking to":"enter",
	"traveling to":"enter", "travelling to":"enter", "returning to":"enter", "going to":"enter",
	"activating":"use", "inspecting":"use", "using":"use", "interacting with":"use",
	"reading":"use", "lighting":"use", "touching":"use", "ringing":"use", "pressing":"use",
	"collecting":"collect", "picking up":"collect", "retrieving":"collect", "fetching":"collect",
	"talking to":"talk to", "speaking to":"talk to", "speaking with":"talk to",
	"reporting to":"talk to", "defeating":"defeat"
}
const TARGETS = {"enter":"zones","use":"props","collect":"props","talk to":"actors","defeat":"enemies"}
const CREATE = "(?:place|put|station|position|set up|spawn|add|leave|create)"
const NAMED = "(?:named|called)"
const ROUTE = "(?:(?:build|plan|make|add|create|extend|draw|design) (?:a |an |the )?)?((?:one|two)[ -]way )?(?:route|trail|path) from (.+)"
const COORD = "\\(\\s*" + English.Compiler.NUMBER + "\\s*,\\s*" + English.Compiler.NUMBER + "\\s*\\)"
const GOAL_NAME = "(?:(?:the )?(?:goal|objective) (?:named |called )?)?(.+?)"

static func expand(sentence:String, world:Dictionary) -> Dictionary:
	var s=sentence.strip_edges().trim_suffix(".").strip_edges()
	if not s:return {}
	if s.length()>8192 or "\n" in s or "\r" in s:
		return {"error":"Use one sentence of at most 8,192 characters."}
	var c=English.Compiler.new()
	c.draft=world
	c.here={}
	s=c._regex(r"^(?:(?:can you|could you|please)\s+)+").sub(s,"")
	var m=c._match(ROUTE,s)
	if m:return _route(c,m)
	m=c._match(r"(?:for|in) (?:the )?(?:fetch )?quest (?:named |called )?(.+?),\s*(?:bring|deliver|return) (?:([0-9]+) )?(.+?) to (.+?)(?: for ([0-9]+) xp)?",s)
	if m:return _delivery(c,m)
	m=c._match("to (?:complete|finish) "+GOAL_NAME+",\\s*(.+)",s)
	if not m:m=c._match("(?:complete|finish) "+GOAL_NAME+" by (.+)",s)
	if not m:m=c._match("(?:goal|objective) (?:called |named )?(.+?):\\s*(.+)",s)
	if m:return _objective(c,m.get_string(1),m.get_string(2))
	m=c._match("(?:(?:have|let|make) the player|the player must) (.+?) to (?:complete|finish) "+GOAL_NAME,s)
	if m:return _objective(c,m.get_string(2),m.get_string(1))
	return _placement(c,s)

static func _plan(command:String, notes:Array=[]) -> Dictionary:
	return {"commands":[command],"notes":notes}

static func _error(message:String) -> Dictionary:
	return {"error":message}

# Keep generated labels within a single grammar slot. In particular, never
# absorb a trailing condition, modifier or second command as part of an ID.
static func _label(c, value:String) -> String:
	var name=value.strip_edges()
	if name.begins_with('"') and name.ends_with('"') and name.length()>2:
		name=name.substr(1,name.length()-2).strip_edges()
	if not c._match("[a-z][a-z0-9 _-]{0,46}",name):
		return ""
	if c._regex(r"\b(?:not|except|avoid|never|then|and|or|with|without|if|unless|after|before|only|until|instead|but|in|via|through|at|to|from|for|where|that|when|which|while|named|called)\b").search(name):
		return ""
	return name

static func _target(c, table:String, name:String) -> String:
	if not c.draft.has(table):return ""
	var ref=c._find([table],name)
	return table+"."+ref.id if ref else ""

static func _route(c,m:RegExMatch) -> Dictionary:
	var outward=m.get_string(1).to_lower().begins_with("one")
	var path=m.get_string(2)
	# “From A to C via B” and “from A via B to C” specify the same order.
	var detour=c._match(r"(.+?) to (.+?) (?:through|via) (.+)",path)
	if detour:
		for i in [1,2,3]:
			if c._regex(r"\b(?:via|through|to|then)\b").search(detour.get_string(i)):
				return _error("List the stops in travel order, e.g. Main via Harbor to Hill.")
		path=detour.get_string(1)+" via "+detour.get_string(3)+" to "+detour.get_string(2)
	var separator=r",?\s+(?:(?:and )?then )?(?:through|via|to)\s+"
	var stops=c._regex(separator).sub(path,"\n",true).split("\n")
	if stops.size()<2 or stops.size()>13:
		return _error("Give two to thirteen stops, e.g. Build a route from Main via Harbor to Hill.")
	var notes=[]
	var labels=[]
	var seen={}
	for stop in stops:
		var part=c._match(r"(.+?)(?:\s*\(([a-z]+)\))?",stop.strip_edges())
		if not part:return _error("Name every stop in order.")
		var name=part.get_string(1).strip_edges()
		var requested=part.get_string(2).to_lower()
		var style=STYLES.get(requested,"")
		if requested and not style:return _error("Choose oasis, industrial, desert or empty for "+name+".")
		if requested!=style:notes.append("Use "+style+" for the "+requested+" style at "+name+".")
		var id=""
		if name.to_lower().begins_with("zones."):
			id=c._id("zones",name)
			if not id:return _error(c.issue)
			name=id
		else:
			name=_label(c,name)
			if not name:return _error("Use a short name and an optional style in parentheses for each stop. Keep other edits in separate sentences.")
			for k in c.draft.zones:
				if k==name.to_lower() or c.draft.zones[k].name.to_lower()==name.to_lower():
					if id:return _error("Ambiguous zone "+name+". Use the exact ID.")
					id=k
		if not id:
			if c._regex(r"^(?:add|build|create|change|put|place|move|rename|remove|delete|set|clear|disable|enable) ").search(name):
				return _error("Keep route stops and commands in separate sentences.")
			if labels.is_empty():return _error("Start the route in an existing zone, e.g. Main. Unknown origin "+name+".")
			id=c._key(name)
			if not id:return _error(c.issue)
			if c.draft.zones.has(id):return _error("The new stop would collide with zones."+id+". Use that ID or choose a different name.")
		else:
			# Brief's Link grammar uses unqualified IDs or display names.
			for k in c.draft.zones:
				if k!=id and c.draft.zones[k].name.to_lower()==id:
					return _error("The name "+id+" overlaps another zone’s ID. Rename one before linking.")
			name=id
		if seen.has(id):return _error("List each stop once. Use a separate link or a return step to revisit "+name+".")
		seen[id]=true
		labels.append(name+(" ("+style+")" if style else ""))
	if outward:notes.append("Start with outbound travel. A required return can add proposed reverse passages during route review.")
	return _plan(("Route through " if outward else "Link ")+" to ".join(labels),notes)

static func _objective(c, raw_name:String, instructions:String) -> Dictionary:
	var name=_label(c,raw_name)
	if not name:return _error("Give this objective a short name and keep modifiers in their own sentences.")
	if c.draft.get("goals",{}).has(c._key(name)):return _error("A goal named "+name+" already exists. Choose another name or edit its steps.")
	var notes=[]
	var steps=[]
	var verbs="|".join(ACTIONS.keys())
	var clauses=c._regex(r"\s*,\s*(?:(?:and )?then |and )?|\s+(?:(?:and )?then|and|followed by)\s+|\s*(?:->|→)\s*").sub(instructions,"\n",true).split("\n")
	if clauses.size()>128:return _error("Use at most 128 steps per goal.")
	for clause in clauses:
		var m=c._match("("+verbs+") (.+)",clause.strip_edges())
		if not m:return _error("Unrecognized step “"+clause.left(100)+"”. Try enter, use, talk to, collect or defeat followed by a name.")
		var action=m.get_string(1).to_lower()
		var event=ACTIONS[action]
		var label=m.get_string(2)
		var target=_target(c,TARGETS[event],label)
		if not target:return _error(c.issue if c.issue else "Unknown target "+label+".")
		if event=="collect" and c.draft.props[target.get_slice(".",1)].kind!="pickup":
			return _error("Collect the name of the pickup, not an ordinary prop. For example, collect Supply Box.")
		if event=="use" and action not in ["use","interact with","inspect","activate"]:
			notes.append("“"+clause.strip_edges()+"” counts as interacting with "+label+". Describe visual or sound changes separately.")
		steps.append(event+" "+target)
	return _plan("Add a goal named "+name+": "+" then ".join(steps),notes)

static func _delivery(c,m:RegExMatch) -> Dictionary:
	var title=_label(c,m.get_string(1))
	if not title:return _error("Use a short delivery quest name.")
	var count=m.get_string(2) if m.get_string(2) else "1"
	if int(count)<1 or int(count)>100000:return _error("Choose a delivery quantity from 1 to 100000.")
	var item=_target(c,"items",m.get_string(3))
	var actor=_target(c,"actors",m.get_string(4))
	if not item or not actor:return _error(c.issue)
	var xp=m.get_string(5) if m.get_string(5) else "0"
	if int(xp)>100000:return _error("Use a reward between 0 and 100000 XP.")
	var command="Give "+actor+" a fetch quest named "+title+" for "+count+" "+item+" and reward "+xp+" xp"
	return _plan(command,["Add acceptance and hand-in choices to "+actor+"’s greeting. Hand-in consumes "+count+" "+item+" and awards "+xp+" XP."])

static func _placement(c,s:String) -> Dictionary:
	var before=c._match("in (.+?),\\s*("+CREATE+" .+)",s)
	var zone=before.get_string(1) if before else ""
	var request=before.get_string(2) if before else s
	var supply=c._match(CREATE+" (?:([0-9]+) )?(.+?) in (?:a |the )?pickup "+NAMED+" (.+)",request)
	var suffix=""
	if supply:
		var amount=supply.get_string(1) if supply.get_string(1) else "1"
		if int(amount)<1 or int(amount)>100000:return _error("Choose a pickup quantity from 1 to 100000.")
		var item=_target(c,"items",supply.get_string(2))
		if not item:return _error(c.issue)
		suffix=" for "+amount+" "+item
		request="Place a pickup named "+supply.get_string(3)
	var m=c._match(CREATE+" (?:an? |the )?(?:new )?(.+?) "+NAMED+" (.+)",request)
	if not m:return {}
	var thing=m.get_string(1).strip_edges()
	var rest=m.get_string(2)
	# English already knows how to handle native pickup/portal syntax,
	# relative placements, explicit IDs and omitted placement.
	if thing.to_lower() in ["portal","door","pickup"] and not supply:return {}
	if not supply and not zone and (not " in " in rest.to_lower() or "[" in rest):return {}
	var kinds=c.KINDS+["actor","character","npc","enemy","drone","cube","prop","object"]
	if thing.to_lower().split(" ")[-1] not in kinds:return {}
	if not c._match("(?:(?:"+"|".join(c.SIZES.keys())+") )?(?:(?:"+"|".join(c.COLORS.keys())+"|#[a-f0-9]{6}) )?(?:(?:"+"|".join(c.FINISHES+c.FINISH_ALIASES.keys())+") )?(?:"+"|".join(kinds)+")",thing):
		return _error("Unsupported placement modifier. Try a size, color and surface before the object type.")
	var position=""
	var pos=c._match("(.+?) at ("+COORD+")( in .+)?",rest)
	if pos:
		rest=pos.get_string(1)+pos.get_string(3)
		position=" at "+pos.get_string(2)
	var where=c._match("(.+?) in (.+)",rest)
	if where:
		if zone:return _error("Choose one zone for this object.")
		zone=where.get_string(2)
		rest=where.get_string(1)
	if not zone:return _error("Name the zone for this placement.")
	var title=_label(c,rest)
	if not title:return _error("Use a short object name. Describe any additional actions in separate sentences.")
	var destination=_target(c,"zones",zone)
	if not destination:return _error(c.issue)
	var article="an" if thing[0].to_lower() in "aeiou" else "a"
	return _plan("Add "+article+" "+thing+" named "+title+" in "+destination+position+suffix)
