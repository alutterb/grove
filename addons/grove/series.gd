@tool
extends RefCounted
## Expand a bounded set of instructions before ordinary English validation.
## Variables are plain substitutions. Neither expressions nor paths are evaluated.
const MAX_CHARS=131072
const MAX_COUNT=2048
const HELP="Try For each number from 1 to 8: or For each name in Cedar, Birch: on its own line. Finish the block with End repeat."

static func _bad(line:int,reason:String)->Dictionary:
	return {"error":"Line %d · %s"%[line,reason]}

static func _header(s:String,line:int)->Dictionary:
	var m=RegEx.create_from_string(r"(?i)^for +each +number +from +(-?[0-9]{1,8}) +to +(-?[0-9]{1,8})(?: +by +([0-9]{1,8}))? *:$").search(s)
	if m:
		var first=int(m.get_string(1))
		var last=int(m.get_string(2))
		var step=int(m.get_string(3)) if m.get_string(3) else 1
		if not step:return _bad(line,"Use a positive step size.")
		if last<first:step=-step
		var count=1+floori(absf(float(last-first)/step))
		if count>MAX_COUNT:return _bad(line,"Split the series into at most 2,048 entries.")
		return {"first":first,"step":step,"count":count,"names":[]}
	m=RegEx.create_from_string(r"(?i)^for +each +name +in +(.+):$").search(s)
	if not m:return _bad(line,HELP)
	var names=[]
	var seen={}
	# Keep substituted names inside a single sentence, even in Brief mode.
	var valid=RegEx.create_from_string(r"^[\p{L}0-9][\p{L}\p{M}0-9_'’ -]{0,79}\z")
	for raw in m.get_string(1).replace("“",'"').replace("”",'"').split(","):
		var label=raw.strip_edges()
		if label.length()>=2 and label.begins_with('"') and label.ends_with('"'):
			label=label.substr(1,label.length()-2).strip_edges()
		if not valid.search(label):
			return _bad(line,"Use comma-separated names up to 80 characters with letters, numbers, spaces, hyphens, underscores or apostrophes.")
		if seen.has(label.to_lower()):return _bad(line,"Repeat each name only once.")
		seen[label.to_lower()]=true
		names.append(label)
		if names.size()>MAX_COUNT:return _bad(line,"Split the list into at most 2,048 entries.")
	return {"first":1,"step":1,"count":names.size(),"names":names}

static func expand(text:String,origins:Array=[])->Dictionary:
	if text.length()>MAX_CHARS:return {"error":"Split this request into smaller batches."}
	if not RegEx.create_from_string(r"(?im)^[ \t]*(?:for +each\b|end +repeat\b)").search(text):
		return {"text":text}
	var block={}
	var start=0
	var body=[]
	var output=PackedStringArray()
	var length=0
	var line=0
	var begin=RegEx.create_from_string(r"(?i)^for +each\b")
	var close=RegEx.create_from_string(r"(?i)^end +repeat\.?$")
	for raw in text.split("\n"):
		line+=1
		var s=raw.strip_edges()
		if begin.search(s):
			if block:return _bad(line,"End the previous repeat before starting another.")
			block=_header(s,line)
			if block.has("error"):return block
			start=line
			body.clear()
		elif close.search(s):
			if not block:return _bad(line,"End repeat has no matching header.")
			if body.is_empty():return _bad(start,"Add instructions inside the repeat.")
			if output.size()+body.size()*block.count>MAX_COUNT:
				return _bad(start,"Split the request into at most 2,048 expanded instructions.")
			for index in block.count:
				var n=block.first+index*block.step
				var label=block.names[index] if block.names else str(n)
				for entry in body:
					var expanded=entry[1].replace("{n}",str(n)).replace("{index}",str(index+1))
					expanded=expanded.replace("{previous}",str(n-block.step)).replace("{next}",str(n+block.step))
					if block.names:expanded=expanded.replace("{name}",label)
					length+=expanded.length()+int(not output.is_empty())
					if length>MAX_CHARS:return _bad(start,"Split the expanded request into smaller batches.")
					output.append(expanded)
					origins.append("Line %d · repeat %s"%[entry[0],label])
			block={}
		elif s and not s.begins_with("#") and not s.begins_with("//"):
			if s.length()>8192:return _bad(line,"Use at most 8,192 characters per instruction.")
			if block:
				if not block.names and s.contains("{name}"):return _bad(line,"Use {n} in a numbered series.")
				body.append([line,s])
			else:
				length+=s.length()+int(not output.is_empty())
				if length>MAX_CHARS or output.size()>=MAX_COUNT:return _bad(line,"Split the expanded request into smaller batches.")
				output.append(s)
				origins.append("Line %d"%line)
	if block:return _bad(start,"Close this block on its own line with End repeat.")
	return {"text":"\n".join(output)}
