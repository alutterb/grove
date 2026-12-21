@tool
extends RefCounted
## A local model can bind ordered interactions to named places in prose.
## No world records, prompts from other roles or quoted speech are sent.
## The model returns names only. Commands, permissions and values stay local.
const Model=preload("res://addons/grove/model.gd")
const English=preload("res://addons/grove/english.gd")

const PROMPT="""Read a trip. For every interaction extract its destination, in order. Do not add a location for the start or return trip. Copy place names from the paragraph, without articles or prepositions. Use null if unknown. Return a JSON object whose only key is "places", value an array of destination names. No examples."""
const KINDS=["lantern","console","sign","antenna","sphere","crate","barrel","box","tree","rock","tower","cactus","guide","actor"]
const UNSAFE=r"(?i)\b(?:remove|replace|update|modify|overwrite|erase|delete|rename|instead|except|no|not|never|avoid|without|don['’]t|can['’]t|shouldn['’]t|unless|skip|change|edit|move(?! on\b)|one[- ]way|enemy|fight|combat|timer|inventory|pick up|collect|purchase|enable|disable|objectives|spawn|script|code|existing|recolor|before going|reward|paint|unlock|gate|switch off|if|each|every|either|or|reverse|opposite|reduce|increase|materials?|roughness|textures?|damage|seconds?|coins?|pickups?|locks?|saves?|voice|sounds?|animations?|lighting|difficulty|portal|steel|wooden|metal|enemies|teleport|houses?|walls?|fences?|multiple)\b"
const ADVICE="For a trip, describe two to eight new places in visiting order, with one object or guide to interact with in each."
const LOCATION=r"^[A-Za-z][A-Za-z0-9-]*(?: [A-Za-z][A-Za-z0-9-]*)*\z"

static func _rx(pattern:String)->RegEx:
	return RegEx.create_from_string(pattern)

static func _key(name:String)->String:
	return _rx("[^a-z0-9]+").sub(name.to_lower(),"_",true).trim_suffix("_")

static func _fail(why:String)->Dictionary:
	return {"error":why+" No changes made."}

static func _read(text:String,world:Dictionary,focus:Dictionary)->Dictionary:
	if text.strip_edges().is_empty() or text.length()>2400:
		return _fail("Use up to 2,400 characters for a local trip description.")
	var anchor=focus.get("id") if focus.get("table")=="zones" else world.get("start")
	if not anchor is String or not world.get("zones",{}).has(anchor) or not _rx("^[a-z][a-z0-9_]*$").search(anchor):
		return _fail("Choose an existing starting zone.")
	var cleaned=text.replace("“",'"').replace("”",'"').strip_edges()
	var literal=_rx('"([^"\\r\\n]{1,480})"')
	var quotes=literal.search_all(cleaned)
	var clean=literal.sub(cleaned,"",true)
	if '"' in clean or _rx(r"[\x00-\x09\x0b\x0c\x0e-\x1f]").search(cleaned):
		return _fail("Use matching double quotes on a single line for a sign, a guide or a goal name.")
	if _rx(UNSAFE).search(clean) or _rx(r"@[a-z]|#|[()=]|\d+\s*,\s*\d+").search(clean):
		return _fail("This trip includes edits, exclusions or other mechanics the travel planner cannot safely infer. Split the request.")
	if _rx(r"(?i)\b(?:three|two|several|both|four|five|six|seven|eight|nine|ten|[2-9])\s+(?:(?:\w+) )?(?:"+"|".join(KINDS)+r")s?\b").search(clean):
		return _fail(ADVICE)
	var markers=[]
	var colors="|".join(English.Compiler.COLORS.keys())
	var pattern=_rx(r"\b(?:(?i:("+colors+r"))\s+)?("+"|".join(KINDS)+r")\b")
	var spans=[]
	var mask=cleaned
	for q in quotes:
		mask=mask.left(q.get_start())+" ".repeat(q.get_end()-q.get_start())+mask.substr(q.get_end())
	for item in pattern.search_all(mask):
		var kind=item.get_string(2)
		var actor=kind in ["guide","actor"]
		markers.append({"kind":kind,"color":item.get_string(1).to_lower(),"start":item.get_start(),"end":item.get_end(),"actor":actor,"literal":""})
		spans.append(kind)
	if markers.size()<2 or markers.size()>8:return _fail(ADVICE)
	if _rx(r"(?i)\b(?:"+"|".join(KINDS)+r")(?:s|es)\b").search(clean):
		return _fail("Use one interaction at each location.")
	var title=""
	for q in quotes:
		var prefix=mask.left(q.get_start()).strip_edges()
		if _rx(r"(?i)(?:call (?:the |this )?(?:trip|tour|route|goal|quest)|(?:trip|tour|route|goal|quest) (?:named|called))$").search(prefix):
			if title or not _rx(LOCATION).search(q.get_string(1)) or q.get_string(1).length()>46:
				return _fail("Use one short goal name in double quotes.")
			title=q.get_string(1)
			continue
		var mark={}
		for m in markers:
			if m.end<=q.get_start():mark=m
		if not mark or not (mark.actor or mark.kind=="sign") or mark.literal or not q.get_string(1).strip_edges():
			return _fail("Place each quoted line immediately after its sign or guide.")
		mark.literal=q.get_string(1)
	for mark in markers:
		if mark.actor and not mark.literal:return _fail("Give each guide a quoted line to say.")
	var unbound=_rx("(?i)\\b("+colors+")\\b").search_all(clean).size()
	for m in markers:
		if m.color:unbound-=1
	if unbound:return _fail("Place each requested color directly before its object.")
	var count_words=["zero","one","two","three","four","five","six","seven","eight","nine","ten"]
	var count_re=_rx(r"(?i)\b([0-9]+|"+"|".join(count_words)+r")[ -](?:new )?(?:stops?|locations?|places?|rooms?|destinations?|interactions?|stations?)\b")
	for c in count_re.search_all(clean):
		var val=c.get_string(1).to_lower()
		if (int(val) if val.is_valid_int() else count_words.find(val))!=markers.size():
			return _fail("The requested stop count and interaction count differ. "+ADVICE)
	var returning=_rx(r"(?i)\b(return(?:ing)?|(?:come|go|head|walk|bring (?:me|us|them|the player)|then|travel|take (?:me|us|them|the player)) back)\b").search(clean)
	if returning:
		var later=clean.substr(returning.get_end()).strip_edges().to_lower()
		var anchor_title=str(world.zones[anchor].get("name",anchor)).to_lower()
		var destination=_rx(r"^(?:to )?([a-z0-9 _-]+)").search(later)
		if destination and destination.get_string(1).strip_edges() not in [anchor,anchor_title,"home","the start","the starting point","where we started"]:
			return _fail("Only a final return to the route’s starting location is supported.")
		if pattern.search(later):return _fail("Put the return after all interactions.")
	if _rx(r"(?i)\b(?:named|called)\s+[a-z]").search(clean):
		return _fail("For individually named objects, use explicit placement instructions.")
	return {"text":mask,"kinds":spans,"markers":markers,"anchor":anchor,"title":title,"round_trip":returning!=null}

static func _commands(doc:Dictionary,src:Dictionary,world:Dictionary)->Dictionary:
	if doc.size()!=1 or not doc.get("places") is Array:
		return _fail("Return the places array only.")
	var places=doc.places
	var anchor=src.anchor
	var n=src.markers.size()
	if places.size()!=n:return _fail("Expected exactly %d destinations."%n)
	var names=[anchor]
	var commands=[]
	var steps=[]
	var notes=[]
	for i in n:
		var proposal=places[i]
		if not proposal is String or not _rx(LOCATION).search(proposal) or _rx(r"(?i)\b(?:then|to|in|and|at|the|this|that|use|enter)\b").search(proposal):
			return _fail("Give each interaction a place name on a single line.")
		var mark=src.markers[i]
		var place=proposal
		var key=_key(place)
		names.append(place)
		var label=place+" "+mark.kind.capitalize()
		var id=_key(label)
		var table="actors" if mark.actor else "props"
		if world.get(table,{}).has(id) or world.get("dialogue",{}).has(id+"_intro"):
			return _fail("The generated name "+label+" is already in use.")
		var ref=table+"."+id
		var kind="actor" if mark.actor else mark.kind
		var tint=mark.color+" " if mark.color else ""
		var article="an " if (tint+kind)[0] in "aeiou" else "a "
		commands.append("Add "+article+tint+kind+" named "+label+" in zones."+key)
		if mark.literal:
			commands.append(('Make '+ref+' say "' if mark.actor else 'Set the text of '+ref+' to "')+mark.literal+'"')
		steps.append(("talk to " if mark.actor else "use ")+ref)
	if src.round_trip:steps.append("enter zones."+anchor)
	var title=src.title if src.title else names[1]+" Tour"
	if world.get("goals",{}).has(_key(title)):return _fail("Choose a different goal name.")
	commands.push_front("Link "+" to ".join(names))
	commands.append("Add a goal named "+title+": "+" then ".join(steps))
	notes.append("Local model placed %d interactions along %s. Check these destinations before applying."%[n," → ".join(names)])
	notes.append("Assumptions · paired passages, empty new zones, automatic object placement and a goal called "+title+". Interactions count as goal steps. No additional mechanics are inferred.")
	return {"commands":commands,"notes":notes}

static func translate(text:String,world:Dictionary,focus:Dictionary,model,model_id:String="",notify:Callable=Callable())->Dictionary:
	var source=_read(text,world,focus)
	if source.has("error"):return source
	var cfg=Model._config("general")
	if cfg.has("error"):return cfg
	if not model is Object or not is_instance_valid(model) or not model.has_method("_ask"):return _fail("Choose a local model for a prose trip.")
	var question=PROMPT+"\nInteractions: "+", ".join(source.kinds)+"\nParagraph: "+source.text
	var correction=""
	for turn in 2:
		if not is_instance_valid(model):return _fail("The local planner has closed.")
		if notify.is_valid():notify.call("Checking place names with the local model…" if turn==0 else "Retrying destination extraction once…")
		var reply=await model._ask(cfg,model_id,question+correction)
		if not reply is Dictionary:return _fail("Invalid local model response.")
		if reply.has("error"):return _fail(str(reply.error).left(240))
		var raw=reply.get("raw")
		var json=JSON.new()
		var doc={}
		if raw is String and json.parse(raw)==OK and json.data is Dictionary:doc=json.data
		var result=_commands(doc,source,world)
		if not result.has("error"):
			if turn:result.notes.push_front("One invalid model answer was rejected. The second answer passed source checks.")
			return result
		if turn:return _fail(result.error.trim_suffix(" No changes made.")+" "+ADVICE)
		correction="\nCorrection: "+result.error+" Supply only the "+str(source.markers.size())+" destination names. Never include a return stop."
	return _fail(ADVICE)
