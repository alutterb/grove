@tool
extends RefCounted
## Each directive proposes data edits. All actions stay inside the current
## preview and the calling compiler verifies the resulting graph atomically.
const Lore=preload("res://runtime/lore.gd")
const KEY="([a-z][a-z0-9_]{0,47})"
const PATH="([a-z]+\\.[a-z][a-z0-9_]{0,47}\\.[a-z]+)"

static func _write(c,records:Dictionary):
	var lore={"facts":records}
	var issue=Lore.validate(lore)
	if issue:
		c._fail(issue)
		return
	# Adjacent canon-only edits can share one immutable proposed snapshot.
	if c.batches and c.batches.back().op=="project" and c.batches.back().value.keys()==["lore"]:
		c.batches.pop_back()
	c._project({"lore":lore if records else null})
	if not records: c.draft.erase("lore")

static func _ref(c,label:String)->String:
	var ref=c._find(Lore.TABLES,label)
	return ref.table+"."+ref.id if ref else ""

static func _source(c,f:Dictionary,path:String)->bool:
	var text=Lore.read(c.draft,path)
	if not Lore.valid_path(path,"source") or text.strip_edges().is_empty():
		c._fail("Choose an existing source text field such as props.log.text or zones.main.name.")
		return false
	f.source=path
	f.stamp=Lore.stamp(path,text)
	return true

static func _facts(c)->Dictionary:
	return c.draft.get("lore",{}).get("facts",{}).duplicate()

static func _edit(c,facts:Dictionary,id:String)->Dictionary:
	if not facts.has(id):
		c._fail("Unknown fact "+id+". Record it first.")
		return {}
	var f=facts[id].duplicate(true)
	facts[id]=f
	return f

static func _render(c,f:Dictionary,use:Dictionary,force:=false):
	if use.exception: return
	var path=use.target
	var parts=path.split(".")
	if not c.draft.get(parts[0],{}).has(parts[1]):
		c._fail("Missing dependent "+path+".")
		return
	var text=Lore.read(c.draft,path)
	var desired=use.template.replace("{value}",f.value)
	if not force and text!=desired and use.stamp!=Lore.stamp(path,text):
		c._fail("Manual edit at "+path+". Protect the field or explicitly refresh it before repair.")
		return
	if desired.length()>(100 if parts[2]=="role" else 4000):
		c._fail("Shorten the text for "+path+".")
		return
	if text!=desired:
		var patch={}
		patch[parts[2]]=desired
		c._patch({"table":parts[0],"id":parts[1]},patch)
	use.stamp=Lore.stamp(path,desired)

static func _safe(c,facts:Dictionary,id:String)->bool:
	var f=facts[id]
	var source=Lore.read(c.draft,f.source)
	if source.is_empty() or f.stamp!=Lore.stamp(f.source,source):
		c._fail("Check "+f.source+" first. After review, use Confirm source for fact "+id+".")
		return false
	for other in facts:
		if other!=id and Lore.clashes(f,facts[other]):
			c._fail("Contradiction between "+id+" and "+other+". Resolve the value, dates, branch or exception first.")
			return false
	return true

static func _use(f:Dictionary,target:String)->Dictionary:
	for use in f.uses:
		if use.target==target: return use
	return {}

static func parse(c,s:String)->bool:
	var l=s.to_lower()
	if l=="clear lore" or l=="clear world lore":
		_write(c,{})
		return true
	if not l.contains("fact ") and not l.contains(" alias "): return false
	var m=c._match("(?:record|add|remember) (?:a )?fact "+KEY+"\\s*:\\s*(.+?)(?:'s|’s) (.+?) is \"([^\"]+)\" from "+PATH+"(?: on branch "+KEY+")?(?: from day ([0-9]+) to day ([0-9]+))?",s)
	if m:
		var facts=_facts(c)
		var id=m.get_string(1).to_lower()
		if facts.has(id):
			c._fail("Fact "+id+" already exists. Use Change fact "+id+" to \"…\".")
			return true
		var subject=_ref(c,m.get_string(2))
		if not subject: return true
		var f={"subject":subject,"field":m.get_string(3).strip_edges(),"value":m.get_string(4).strip_edges(),
			"branch":m.get_string(6).to_lower() if m.get_string(6) else "shared",
			"from_day":int(m.get_string(7)) if m.get_string(7) else 0,"to_day":int(m.get_string(8)) if m.get_string(8) else Lore.END_DAY,
			"uses":[],"exception":""}
		if _source(c,f,m.get_string(5).to_lower()):
			facts[id]=f
			_write(c,facts)
		return true
	var patterns=[
		["change","(?:change|set) (?:the )?(?:value of )?fact "+KEY+" to \"([^\"]+)\""],
		["field","set (?:the )?field of fact "+KEY+" to \"([^\"]+)\""],
		["subject","set (?:the )?subject of fact "+KEY+" to (.+)"],
		["source","set (?:the )?source of fact "+KEY+" to "+PATH],
		["confirm","confirm (?:the )?source (?:for|of) fact "+KEY],
		["branch","set (?:the )?branch of fact "+KEY+" to "+KEY],
		["date","date fact "+KEY+" from day ([0-9]+) to day ([0-9]+)"],
		["exception","mark fact "+KEY+" as (?:an )?exception because \"([^\"]+)\""],
		["restore","clear (?:the )?exception (?:for|of) fact "+KEY],
		["alias","also find fact "+KEY+" by \"([^\"]+)\""],
		["unalias","remove alias \"([^\"]+)\" (?:from|for) fact "+KEY],
		["use","use fact "+KEY+" in "+PATH+" as \"([^\"]+)\""],
		["protect","protect "+PATH+" (?:for|from) fact "+KEY+" because \"([^\"]+)\""],
		["unprotect","unprotect "+PATH+" for fact "+KEY],
		["refresh","refresh "+PATH+" (?:for|from) fact "+KEY],
		["unlink","(?:detach|unlink) "+PATH+" from fact "+KEY],
		["repair","repair (?:the )?(?:dependents of )?fact "+KEY],
		["remove","(?:remove|forget|delete) fact "+KEY]
	]
	for pair in patterns:
		m=c._match(pair[1],s)
		if not m: continue
		var op=pair[0]
		var swap=op in ["protect","unprotect","refresh","unlink","unalias"]
		var id=m.get_string(2 if swap else 1).to_lower()
		var arg=m.get_string(1 if swap else 2).strip_edges() if m.get_group_count()>=2 else ""
		var facts=_facts(c)
		var f=_edit(c,facts,id)
		if not f: return true
		match op:
			"change": f.value=arg
			"field": f.field=arg
			"subject": f.subject=_ref(c,arg)
			"source": _source(c,f,arg.to_lower())
			"confirm": _source(c,f,f.source)
			"branch": f.branch=arg.to_lower()
			"date":
				f.from_day=int(arg)
				f.to_day=int(m.get_string(3))
			"exception": f.exception=arg
			"restore": f.exception=""
			"alias": f.get_or_add("aliases",[]).append(arg)
			"unalias":
				if arg not in f.get("aliases",[]): c._fail("No matching alias on "+id+".")
				else: f.aliases.erase(arg)
			"remove": facts.erase(id)
			"repair":
				if not _safe(c,facts,id): return true
				for use in f.uses:
					_render(c,f,use)
					if c.issue: return true
			_:
				var target=arg.to_lower()
				if not Lore.valid_path(target,"target"):
					c._fail("Choose a writable text field such as dialogue.intro.text or props.log.text.")
					return true
				var use=_use(f,target)
				if op=="use":
					if not _safe(c,facts,id): return true
					if use and use.exception:
						c._fail("Unprotect "+target+" for fact "+id+" first.")
						return true
					if not use:
						use={"target":target,"exception":""}
						f.uses.append(use)
					use.template=m.get_string(3)
					_render(c,f,use,true)
				elif not use: c._fail("No binding from "+id+" to "+target+".")
				elif op=="protect": use.exception=m.get_string(3).strip_edges()
				elif op=="unprotect": use.exception=""
				elif op=="unlink": f.uses.erase(use)
				elif op=="refresh":
					if use.exception: c._fail("Unprotect "+target+" before refreshing it.")
					elif _safe(c,facts,id): _render(c,f,use,true)
		if not c.issue: _write(c,facts)
		return true
	return false
