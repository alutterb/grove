@tool
extends RefCounted
## A decision is guidance. Its watch list is deliberately soft. Authors can
## remove an object without erasing the reason for the original design.
const Graph=preload("res://addons/grove/graph.gd")
const ID="([a-z][a-z0-9_]{0,47})"
const HELP='Try Remember decision lighting about props.lamp: "Keep the exit easy to see."'
const CONTEXT_LIMIT=8000
const CONTEXT_ITEMS=24
const CONTEXT_TEXT_LIMIT=1000
const CONTEXT_WATCH_LIMIT=16

static func _record(w:Dictionary,key:String):
	var names=key.split(".")
	if names.size()!=2 or names[0] not in Graph.TABLES:return null
	return w.get(names[0],{}).get(names[1])

static func _hash(value:Dictionary)->String:
	# JSON round trip normalizes integer literals across an editor reopen.
	return JSON.stringify(JSON.parse_string(JSON.stringify(value,"",true,true)),"",true,true).sha256_text()

static func parse(c,s:String)->bool:
	if not c._match("(?:remember|revise|confirm|forget|update|watch) (?:the )?(?:design )?decision\\b.*",s):return false
	if c.single_object:
		c._fail("Open the full project to edit project memory.")
		return true
	var m=c._match('(remember|revise|update|confirm|forget|watch) (?:the )?(?:design )?decision '+ID+'(?: (?:about|for|on) (.+?))?(?::? *"(.+)")?',s)
	if not m:
		c._fail(HELP)
		return true
	var verb=m.get_string(1).to_lower()
	var id=m.get_string(2).to_lower()
	var about=m.get_string(3).strip_edges()
	var text=m.get_string(4).strip_edges()
	var notes=c.draft.get("memory",{}).duplicate()
	if verb=="remember" and notes.has(id):
		c._fail("Use Revise decision "+id+" to change a decision.")
		return true
	if verb!="remember" and not notes.has(id):
		c._fail("No decision called "+id+".")
		return true
	var change=verb in ["remember","update","revise"]
	if change!=(not text.is_empty()) or (verb=="watch" and not about) or (verb in ["confirm","forget"] and about):
		c._fail(HELP)
		return true
	if verb=="forget":notes.erase(id)
	else:
		var item=notes.get(id,{"text":"","watch":{}}).duplicate(true)
		if change:item.text=text
		# Text-only revisions intentionally don't confirm unrelated changes.
		if about or verb=="confirm":
			var keys=item.watch.keys()
			if about:
				keys=[]
				if about.to_lower()!="project":
					var labels=RegEx.create_from_string("(?i) +and +").sub(about,",",true)
					for part in labels.split(","):
						var label=part.strip_edges()
						var ref=c._find(c.TABLES,label)
						if c.issue:return true
						var key=ref.table+"."+ref.id
						if key not in keys:keys.append(key)
			item.watch={}
			for key in keys:
				var rec=_record(c.draft,key)
				if not rec:
					c._fail("Missing "+key+". Update the watch list first.")
					return true
				item.watch[key]=_hash(rec)
		notes[id]=item
	var issue=Graph.validate_memory(notes)
	if issue:c._fail(issue)
	else:c._project({"memory":notes if notes else null})
	return true

static func _status(w:Dictionary,watch:Dictionary,hashes:Dictionary)->Dictionary:
	var missing=[]
	var changed=[]
	var keys=watch.keys()
	keys.sort()
	for key in keys:
		var record=_record(w,key)
		if not record:
			missing.append(key)
			continue
		if not hashes.has(key):hashes[key]=_hash(record)
		if watch[key]!=hashes[key]:changed.append(key)
	return {"missing":missing,"changed":changed,"keys":keys,"kind":"missing" if missing else "changed" if changed else "current" if keys else "global"}

static func recall(w:Dictionary,query:String="",limit:int=100,attention:bool=false)->Dictionary:
	var notes=w.get("memory",{})
	var needle=query.to_lower().strip_edges()
	var rows=[]
	var hashes={}
	var total=0
	var flagged=0
	var ids=notes.keys()
	ids.sort()
	for id in ids:
		var note=notes[id]
		if needle and not (id+" "+note.text+" "+", ".join(note.watch.keys())).to_lower().contains(needle):continue
		var status=_status(w,note.watch,hashes)
		var stale=status.kind in ["changed","missing"]
		if attention and not stale:continue
		if stale:flagged+=1
		total+=1
		if rows.size()>=limit:continue
		var label=[]
		if status.missing:label.append("Missing "+", ".join(status.missing))
		if status.changed:label.append("Changed "+", ".join(status.changed))
		if not label:label.append("Project-wide" if not status.keys else "Current")
		var watched=", ".join(status.keys)
		rows.append({"key":"memory."+id,"depth":0,"via":status.keys[0] if status.keys else "","kind":status.kind,
			"reason":" · ".join(label)+" · "+note.text+(" · Watches "+watched if watched else "")})
	return {"kind":"memory","title":"Project memory","rows":rows,"total":total,"truncated":total>rows.size(),"flagged":flagged,
		"summary":"%d decisions · %d need review. Changes are advisory."%[total,flagged] if total else ("No matching decisions." if needle or attention else HELP)}

static func context(w:Dictionary,text:String,focus:Dictionary)->String:
	if not w.get("memory"):return ""
	var key=str(focus.get("table",""))+"."+str(focus.get("id",""))
	var query=text.to_lower()
	var selected=_record(w,key)
	var zone=key if key.begins_with("zones.") else "zones."+str(selected.get("zone","")) if selected else ""
	var words={}
	for m in RegEx.create_from_string("[a-z0-9_]{4,}").search_all(query):
		var term=m.get_string()
		if term not in ["make","turn","this","that","from","with","have","into","please","change","keep","about","more","give","some","should","would","could","will","only","them","then"]:words[term]=true
	var scored=[]
	for id in w.memory:
		var entry=w.memory[id]
		var score=2 if entry.watch.is_empty() else 0
		if key in entry.watch:score+=200
		if zone in entry.watch:score+=50
		for target in entry.watch:
			if query.contains(target):score+=100
		var body=(id+" "+entry.text).to_lower()
		for word in words:
			if body.contains(word):score+=4
		if score>0:scored.append([score,id])
	scored.sort_custom(func(a,b):return a[0]>b[0] if a[0]!=b[0] else a[1]<b[1])
	var result=[]
	var hashes={}
	for row in scored.slice(0,CONTEXT_ITEMS):
		var note=w.memory[row[1]]
		var status=_status(w,note.watch,hashes)
		var record={"decision":row[1],"text":note.text.left(CONTEXT_TEXT_LIMIT),"status":status.kind,"watches":status.keys.slice(0,CONTEXT_WATCH_LIMIT)}
		if note.text.length()>CONTEXT_TEXT_LIMIT:record.total_chars=note.text.length()
		if status.keys.size()>CONTEXT_WATCH_LIMIT:record.total_watches=status.keys.size()
		if JSON.stringify(result+[record]).length()<=CONTEXT_LIMIT:result.append(record)
	var omitted=w.memory.size()-result.size()
	var lookup=not focus.has("no_lookup")
	if not result:
		if not lookup:return "%d project %s stored but left out of this request.\n"%[w.memory.size(),"decision is" if w.memory.size()==1 else "decisions are"]
		return "%d project %s stored; use find with table \"decisions\" and read \"decisions.id\" to inspect them.\n"%[w.memory.size(),"decision is" if w.memory.size()==1 else "decisions are"]
	var header="Project decisions for reference. Changed or missing links need review. The current request takes priority."
	if omitted>0:
		header+=" (%d more %s omitted%s.)"%[omitted,"decision is" if omitted==1 else "decisions are","; use find with table \"decisions\" and read \"decisions.id\" to inspect them" if lookup else ""]
	return header+"\n"+JSON.stringify(result)+"\n"

