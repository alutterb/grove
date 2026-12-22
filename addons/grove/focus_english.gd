@tool
extends RefCounted
## Focused authoring commands describe editor state. Only the host editor can
## decide whether and where to preview the original game-edit clauses.
const Store=preload("res://addons/grove/workspace.gd")
const BOUNDS={"cache":64,"radius":2048,"limit":256}
const UNITS={"cache":"editor pages","radius":"meters","limit":"objects"}
const MODE_VERBS="(?:use|open|enter|enable|start|switch to|go to) (?:the )?"
const NUMBER="([0-9]+)"
const METERS="[ -]?(?:met(?:er|re)s?|m)"
const LOOKUP="(?:focus(?: on)?|select|frame|zoom (?:in )?(?:on|to)|jump to|go to)"
const SEARCH="(?:find|search(?: (?:the )?(?:world|objects|object index))?(?: for)?|look for)"
const CONTROL_ERROR="Use one editor instruction at a time. Try Cache 4 editor pages, Set preview radius to 24 meters, Preview up to 32 objects, or Show editor stats."
const REQUEST_LIMIT=65536
# Split conversational joins only after an editor control. The game compiler
# owns conjunctions in all game-edit clauses.
const JOIN=r"(?i)(?:,[ \t]*(?:(?:and(?:[ \t]+then)?|then)[ \t]+)?|[ \t]+(?:and(?:[ \t]+then)?|then)[ \t]+)(?=(?:cache|keep|hold|set|preview|select|find|focus|show|hide|display|search|limit|cap|frame|colou?r|paint|make|move|give|turn|scale|rotate|rename|resize|remove|delete|add|place|create)\b)"

static func _match(expr:String,text:String)->RegExMatch:
	return RegEx.create_from_string("(?i)^(?:"+expr+")$").search(text)

static func _op(kind:String,value:Variant=null)->Dictionary:
	return {"kind":kind} if value==null else {"kind":kind,"value":value}

static func _numeric(kind:String,digits:String)->Dictionary:
	if digits.length()>8 or digits.to_int()<1 or digits.to_int()>BOUNDS[kind]:
		return {"error":"Choose a whole number from 1 to %d %s."%[BOUNDS[kind],UNITS[kind]]}
	return _op(kind,digits.to_int())

static func _lookup(kind:String,target:String)->Dictionary:
	target=target.strip_edges()
	if (target.begins_with('"') and target.ends_with('"')) or (target.begins_with("“") and target.ends_with("”")):
		target=target.substr(1,target.length()-2).strip_edges()
	if target.is_empty() or target.length()>256 or RegEx.create_from_string('[\\x00-\\x1f]').search(target):
		return {"error":"Supply a name, object ID or search term of 1 to 256 characters."}
	return _op(kind,target)

static func _command(raw:String)->Dictionary:
	# Keep game instructions exactly as typed for the scene compiler.
	var text=raw.trim_suffix(".").trim_suffix("?").strip_edges()
	for lead in ["- ","can you ","could you ","please "]:
		if text.to_lower().begins_with(lead):text=text.substr(lead.length()).strip_edges()
	var s=RegEx.create_from_string("\\s+").sub(text," ",true).to_lower()
	if _match(MODE_VERBS+"(?:focused|focus|paged) (?:editing|editor|mode|workspace)|(?:use|open|enter) focus",s):
		return _op("mode","focused")
	if _match(MODE_VERBS+"(?:full|complete|standard) (?:editing|editor|mode|workspace)|(?:leave|exit|disable|close) (?:the )?(?:focused|focus|paged) (?:editor|editing|mode|workspace)",s):
		return _op("mode","full")
	if _match("(?:unselect|deselect)(?: all)?|(?:clear|remove) (?:the |my |current )?(?:selection|focus)|unfocus",s):
		return _op("clear")
	if _match("(?:clear|flush|empty|drop|purge) (?:the )?(?:editor (?:page )?cache|cached editor pages)",s):
		return _op("clear_cache")
	if _match("(?:undo|redo)(?: (?:the )?(?:last )?(?:change|edit))?",s):
		return _op(s.get_slice(" ",0))
	var monitor="(?:the )?(?:editor|preview) (?:page )?(?:stats|statistics|counters|metrics|monitor|diagnostics)"
	if _match("(?:show|display|enable|turn on) "+monitor+"|(?:switch|turn) "+monitor+" on",s):
		return _op("stats",true)
	if _match("(?:hide|disable|turn off) "+monitor+"|(?:switch|turn) "+monitor+" off",s):
		return _op("stats",false)
	var m=_match("(?:cache|keep|hold|store) (?:up to )?"+NUMBER+" editor pages?(?: in (?:memory|the cache))?",s)
	if not m:m=_match("(?:set|change|limit) (?:the )?editor (?:page )?cache(?: size)? to "+NUMBER+"(?: pages?)?",s)
	if not m:m=_match("use (?:a |an )?"+NUMBER+"[ -]page editor cache",s)
	if m:return _numeric("cache",m.get_string(1))
	m=_match("(?:set|change|limit) (?:the )?(?:editor )?preview radius to "+NUMBER+"(?:"+METERS+")?",s)
	if not m:m=_match("(?:use|set) (?:a |an )?"+NUMBER+METERS+" (?:editor )?preview radius",s)
	if not m:m=_match("(?:preview|show) (?:nearby )?(?:objects|props|models) within "+NUMBER+METERS,s)
	if m:return _numeric("radius",m.get_string(1))
	m=_match("(?:preview|display|show) (?:up to |at most |no more than )?"+NUMBER+" (?:nearby )?(?:objects?|models?|props?)(?: in (?:the )?preview)?",s)
	if not m:m=_match("(?:set|change|limit|cap) (?:the )?(?:editor )?preview(?: (?:object )?limit)? (?:to|at) "+NUMBER+"(?: objects?| models?| props?)?",s)
	if m:return _numeric("limit",m.get_string(1))
	if _match(LOOKUP+"|"+SEARCH,s):return {"error":"Name the object or search term."}
	m=_match(LOOKUP+"\\s+(.+)",text)
	if m:return _lookup("focus",m.get_string(1))
	m=_match(SEARCH+"\\s+(.+)",text)
	if m:return _lookup("find",m.get_string(1))
	if '"' in text or "“" in text:return _op("edit",raw)
	if _match("(?:set|change|limit|clear|turn|hide|show|display|enable|disable|cap|open) (?:the )?(?:editor (?:page|cache|stat|metric|monitor|diagnostic)|preview (?:radius|limit|object)).*|(?:cache|keep|store|hold|use) .*editor (?:pages?|cache).*|preview .*|(?:show|display) .* (?:objects|models|props)",s):
		return {"error":CONTROL_ERROR}
	return _op("edit",raw)

static func _clause(parts:Array,raw:String)->String:
	if raw.is_empty() or raw.begins_with("#") or raw.begins_with("//"):return ""
	var op=_command(raw)
	if op.has("error"):return op.error
	parts.append(op)
	if parts.size()>256:return "Split this brief into at most 256 instructions."
	return ""

static func parse(text:String)->Dictionary:
	if text.length()>REQUEST_LIMIT:return {"error":"Keep a focused brief within 65,536 characters."}
	var ops=[]
	var source=text.replace("\r\n","\n").replace("\r","\n")+"\n"
	var joins={}
	for link in RegEx.create_from_string(JOIN).search_all(source):
		joins[link.get_start()]=link.get_end()
	var start=0
	var quoted=""
	var comment=false
	for i in source.length():
		if i<start:continue
		var c=source[i]
		if c=="\n":
			if quoted:return {"error":"Close both quotation marks on the same line."}
			comment=false
		elif comment:continue
		elif quoted:
			if c==quoted:quoted=""
			continue
		elif c=='"' or c=='“':
			quoted='”' if c=='“' else c
			continue
		elif c=="#" or (c=="/" and source[i+1]=="/"):
			if source.substr(start,i-start).strip_edges().is_empty():comment=true
			continue
		elif joins.has(i):
			var prefix=source.substr(start,i-start).strip_edges()
			if _command(prefix).get("kind","edit")!="edit":
				var error=_clause(ops,prefix)
				if error:return {"error":error}
				start=joins[i]
			continue
		elif c!=";" and not (c=="." and source[i+1] in [" ","\n","\t"]):continue
		var issue=_clause(ops,source.substr(start,i-start+(1 if c=="." else 0)).strip_edges())
		if issue:return {"error":issue}
		start=i+1
	if ops.is_empty():return {"error":"Enter an editor command or describe an object change."}
	if ops.size()>1:
		for op in ops:
			if op.kind in ["mode","undo","redo","clear_cache"]:return {"error":"Use mode changes, cache clearing, undo or redo in a separate request."}
	return {"ops":ops}

# The model receives only a short request and the list of view controls.
# Its output is decoded as a single typed value, never as game instructions.
static func _query(text:String)->String:
	var format='{"cache":4} for editor pages, {"radius":24} for distance in meters, {"limit":32} for number of objects, {"stats":true} to show editor counters or {"stats":false} to hide them, {"focus":"NAME"} to select, {"find":"TERM"} to search'
	return 'Translate one view request. Return one JSON property. Formats: '+format+'. Copy the requested value exactly. No units in JSON. If unrelated return {}.\nRequest: '+text

static func translate(model:Node,text:String,model_id:String="")->Dictionary:
	text=text.strip_edges()
	if text.is_empty() or text.length()>1024 or "\n" in text or "\r" in text:
		return {"error":"Describe one editor control in 1 to 1,024 characters on one line."}
	if not is_instance_valid(model) or not model.has_method("request_focus"):
		return {"error":"A local editor specialist is unavailable."}
	return await model.request_focus(_query(text),model_id,_control.bind(text))

static func _control(raw:String,text:String)->Dictionary:
	var doc=JSON.new()
	if doc.parse(raw)==OK and doc.data is Dictionary and doc.data.is_empty():
		return Store.person_issue(CONTROL_ERROR,true)
	if raw.length()>2048 or doc.parse(raw)!=OK or not doc.data is Dictionary or doc.data.size()!=1:
		return {"error":"Expected one editor control. "+CONTROL_ERROR}
	var kind=doc.data.keys()[0]
	var value=doc.data[kind]
	var op={}
	if kind in BOUNDS and (value is int or value is float) and is_finite(value) and value==floor(value):
		if kind=="radius" and RegEx.create_from_string(r"(?i)\b(?:feet|foot|ft|miles?|mi|kilometers?|kilometres?|km|cm|inches|yards?|yd)\b").search(text):
			return Store.person_issue("Give the preview radius in meters.",true)
		var supplied=RegEx.create_from_string(r"[-+]?\d+(?:\.\d+)?").search_all(text)
		if supplied.size()!=1 or supplied[0].get_string().to_float()!=floor(supplied[0].get_string().to_float()):
			return Store.person_issue("Use one explicit whole number.",true)
		if supplied[0].get_string().to_float()!=value:
			return {"error":"Use one explicit whole number. The model must preserve that number."}
		op=_numeric(kind,str(int(value)))
		if op.has("error"):return Store.person_issue(op.error,true)
	elif kind=="stats" and value is bool:
		op=_op(kind,value)
	elif kind in ["find","focus"] and value is String and text.findn(value)>=0:
		op=_lookup(kind,value)
	else:return {"error":"The model can only propose an editor lookup, page count, radius, object limit or monitor setting."}
	if op.has("error"):return op
	var exact=_command(text)
	if exact.get("kind") in ["cache","radius","limit","stats"] and exact!=op:
		return {"error":"The reply changed the requested editor control. Use the original English command."}
	return {"ops":[op]}
