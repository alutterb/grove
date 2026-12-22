@tool
extends RefCounted
## Each directive proposes data edits. All actions stay inside the current
## preview and the calling compiler verifies the resulting graph atomically.
const Lore=preload("res://runtime/lore.gd")
const Graph=preload("res://addons/grove/graph.gd")
const KEY="([^ :]+)"
const PATH="([a-z]+\\.[^ .]+\\.[a-z]+)"

static func _path(c,raw:String)->String:
	var parts=raw.strip_edges().split(".")
	if parts.size()!=3: return raw.to_lower()
	var table=parts[0].to_lower()
	var field=parts[2].to_lower()
	var id=parts[1]
	var records=c.draft.get(table)
	if records is Dictionary:
		var hit=Graph.match_id(records,id)
		if hit.has("ambiguous"):
			c._fail("Several records match “%s”. Use the exact path, such as %s.%s.%s."%[raw,table,hit.ambiguous[0],field])
			return ""
		if hit.has("id"): id=hit.id
	return "%s.%s.%s"%[table,id,field]

static func _write(c,records:Dictionary):
	var lore={"facts":records}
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
	f.source=path
	f.stamp=Lore.stamp(path,text)
	return true

static func _facts(c)->Dictionary:
	return c.draft.get("lore",{}).get("facts",{}).duplicate()

static func _edit(c,facts:Dictionary,typed:String)->Dictionary:
	var hit=Graph.match_id(facts,typed)
	if hit.has("ambiguous"):
		c._fail("Several facts match “%s”. Use the exact ID, such as %s."%[typed,hit.ambiguous[0]])
		return {}
	if not hit.has("id"):
		c._fail("Unknown fact "+typed+". Record it first.")
		return {}
	var id=hit.id
	var f=facts[id].duplicate(true)
	facts[id]=f
	return {"id":id,"fact":f}

static func _render(c,f:Dictionary,use:Dictionary,force:=false):
	if use.exception: return
	var path=use.target
	var parts=path.split(".")
	if not c.draft.get(parts[0],{}).has(parts[1]):
		if not use.has("stamp"): use.stamp=Lore.stamp(path,"")
		return
	var text=Lore.read(c.draft,path)
	var desired=use.template.replace("{value}",f.value)
	if not force and text!=desired and use.get("stamp","")!=Lore.stamp(path,text):
		c._fail("Manual edit at "+path+". Protect the field or explicitly refresh it before repair.")
		return
	if text!=desired:
		var patch={}
		patch[parts[2]]=desired
		c._patch({"table":parts[0],"id":parts[1]},patch)
	use.stamp=Lore.stamp(path,desired)

static func _use(f:Dictionary,target:String)->Dictionary:
	for use in f.uses:
		if use.target==target: return use
	var matches=f.uses.filter(func(use):return use.target.to_lower()==target.to_lower())
	return matches[0] if matches.size()==1 else {}

static func parse(c,s:String)->bool:
	var l=s.to_lower()
	if l=="clear lore" or l=="clear world lore":
		_write(c,{})
		return true
	if not l.contains("fact ") and not l.contains(" alias "): return false
	var m=c._match("(?:record|add|remember) (?:a )?fact "+KEY+"\\s*:\\s*(.+?)(?:'s|’s) (.+?) is \"([^\"]+)\" from "+PATH+"(?: on branch "+KEY+")?(?: from day ("+c.NUMBER+") to day ("+c.NUMBER+"))?",s)
	if m:
		var facts=_facts(c)
		var id=m.get_string(1)
		if Graph.match_id(facts,id).has("id") and facts.has(id):
			c._fail("Fact "+id+" already exists. Use Change fact "+id+" to \"…\".")
			return true
		if id.to_lower()==id or not facts.has(id.to_lower()):
			id=id.to_lower()
			if facts.has(id):
				c._fail("Fact "+id+" already exists. Use Change fact "+id+" to \"…\".")
				return true
		var subject=_ref(c,m.get_string(2))
		if not subject: return true
		var src=_path(c,m.get_string(5))
		if not src: return true
		var f={"subject":subject,"field":m.get_string(3).strip_edges(),"value":m.get_string(4).strip_edges(),
			"branch":m.get_string(6).to_lower() if m.get_string(6) else "shared",
			"from_day":c._number(m.get_string(7)) if m.get_string(7) else 0,"to_day":c._number(m.get_string(8)) if m.get_string(8) else Lore.END_DAY,
			"uses":[],"exception":""}
		if _source(c,f,src):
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
		["date","date fact "+KEY+" from day ("+c.NUMBER+") to day ("+c.NUMBER+")"],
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
		var raw_id=m.get_string(2 if swap else 1)
		var arg=m.get_string(1 if swap else 2).strip_edges() if m.get_group_count()>=2 else ""
		var facts=_facts(c)
		var edited=_edit(c,facts,raw_id)
		if not edited: return true
		var id:String=edited.id
		var f:Dictionary=edited.fact
		match op:
			"change": f.value=arg
			"field": f.field=arg
			"subject": f.subject=_ref(c,arg)
			"source":
				var src=_path(c,arg)
				if not src: return true
				_source(c,f,src)
			"confirm": _source(c,f,f.source)
			"branch": f.branch=arg.to_lower()
			"date":
				f.from_day=c._number(arg)
				f.to_day=c._number(m.get_string(3))
			"exception": f.exception=arg
			"restore": f.exception=""
			"alias": f.get_or_add("aliases",[]).append(arg)
			"unalias":
				if arg not in f.get("aliases",[]): c._fail("No matching alias on "+id+".")
				else: f.aliases.erase(arg)
			"remove": facts.erase(id)
			"repair":
				for use in f.uses:
					_render(c,f,use)
					if c.issue: return true
			_:
				var target=_path(c,arg)
				if not target: return true
				if not Lore.valid_path(target,"target"):
					c._fail("Choose a writable text field such as dialogue.intro.text or props.log.text.")
					return true
				var use=_use(f,target)
				if op=="use":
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
					else: _render(c,f,use,true)
		if not c.issue: _write(c,facts)
		return true
	return false
