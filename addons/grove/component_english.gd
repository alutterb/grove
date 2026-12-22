@tool
extends RefCounted
## Structured English for sharing a component definition and tuning one instance.
## Only the final draft needs to compile. This lets a single proposal replace a
## parameter, all its formulas and its tests together.
const ID="([a-z][a-z0-9_]{0,47})"
const Graph=preload("res://addons/grove/graph.gd")

static func _cid(c,raw:String)->String:
	var hit=Graph.match_id(c.draft.get("components",{}),raw)
	if hit.has("ambiguous"):
		c._fail("Several components match “%s”. Use the exact ID, such as %s."%[raw,hit.ambiguous[0]])
		return ""
	return hit.get("id",raw.to_lower())
const NAME="(?:(?:the )?component )?"+ID
const NUMBER="([+-]?(?:[0-9]+(?:\\.[0-9]+)?|\\.[0-9]+)(?:e[+-]?[0-9]{1,2})?)"
const FIELDS="(parameters?|params|state|shader|look|use|tick|tests)"
const SECTIONS={"parameter":"params","parameters":"params","shader":"look"}
const HELP="Try Create component Tuner. Then Give Tuner a parameter goal of 3."
const ASSIGN="Use comma-separated assignments such as count = min(count + 1, goal), flag_open = count + 1 >= goal."

static func _section(raw:String)->String:
	var k=raw.to_lower()
	return SECTIONS.get(k,k)

static func _number(c,raw:String)->float:
	if raw in ["true","false"]:return 1.0 if raw=="true" else 0.0
	if raw.length()>36 or not c._match(NUMBER,raw) or not is_finite(raw.to_float()):
		c._fail("Use a finite number for “"+raw.left(60)+"”.")
		return 0.0
	return raw.to_float()

# A comma inside min(a, b) belongs to the formula. Separate only complete
# assignments, and keep Boolean 'and' available inside a formula.
static func _pairs(c,raw:String,literal:bool)->Dictionary:
	var text=raw.to_lower()+","
	var depth=0
	var start=0
	var fields={}
	for i in text.length():
		match text[i]:
			"(": depth+=1
			")": depth-=1
			",":
				if depth!=0:continue
				var item=text.substr(start,i-start).strip_edges()
				if start:item=item.trim_prefix("and ").strip_edges()
				start=i+1
				var m=c._match(ID+"(?:\\s*=(?!=)\\s*| +(?:to|is) +)(.+)",item)
				if not m:
					c._fail(ASSIGN)
					return {}
				var key=m.get_string(1)
				if fields.has(key):
					c._fail("Set "+key+" just once in this instruction.")
					return {}
				var value=m.get_string(2).strip_edges()
				fields[key]=_number(c,value) if literal else value
				if c.issue:return {}
		if depth<0:break
	if depth!=0:c._fail("Check the parentheses in this component formula.")
	return fields

static func _save(c,field:String,entries:Dictionary):
	if c.issue:return
	if c.single_object:
		c._fail("Open the full project to edit components. You can still select one object there.")
		return
	# Collapse repeated map replacements, including attachments from a series.
	# Applying one final map avoids storing one growing snapshot per object.
	var value=entries if entries else null
	for i in range(c.batches.size()-1,-1,-1):
		var op=c.batches[i]
		if op.op=="project" and op.value.has(field):
			op.value[field]=value
			if entries:c.draft[field]=entries
			else:c.draft.erase(field)
			return
	c._project({field:value})

static func _replace(c,id:String,definition:Dictionary):
	var all_defs=c.draft.get("components",{}).duplicate()
	all_defs[id]=definition
	_save(c,"components",all_defs)

static func _definition(c,id:String)->Dictionary:
	if not c.draft.get("components",{}).has(id):
		c._fail("No component called "+id+". Create it first.")
		return {}
	return c.draft.components[id].duplicate(true)

static func _assign(c,id:String,section:String,raw:String):
	var d=_definition(c,id)
	if c.issue:return
	var changes=_pairs(c,raw,section in ["params","state"])
	if c.issue:return
	if not d.has(section):d[section]={}
	d[section].merge(changes,true)
	_replace(c,id,d)

static func _remove(c,id:String,section:String,field:String=""):
	var d=_definition(c,id)
	if c.issue:return
	if not d.has(section) or (field and not d[section].has(field)):
		c._fail("Check the name of the "+section+" entry on "+id+".")
		return
	if field:d[section].erase(field)
	if not field or not d[section]:d.erase(section)
	_replace(c,id,d)

static func _test(c,id:String,m:RegExMatch):
	var d=_definition(c,id)
	if c.issue:return
	var t={"expect":_pairs(c,m.get_string(7),true)}
	for i in 4:
		var value=m.get_string(i+2)
		if value:t[["uses","ticks","dt","distance"][i]]=_number(c,value)
	if m.get_string(6):
		var inputs=_pairs(c,m.get_string(6),true)
		for key in inputs:
			var flag=key.begins_with("flag_")
			var field="flags" if flag else "params"
			if not t.has(field):t[field]={}
			t[field][key.trim_prefix("flag_")]=inputs[key]
	if not d.has("tests"):d.tests=[]
	d.tests.append(t)
	_replace(c,id,d)

static func _bind(c,id:String,label:String,params:String=""):
	var d=_definition(c,id)
	if c.issue:return
	var target=c._find(["props"],label)
	if c.issue:return
	var bindings=c.draft.get("bindings",{}).duplicate()
	if bindings.has(target.id):
		c._fail("Detach "+bindings[target.id].component+" from props."+target.id+" before attaching another component.")
		return
	var entry={"component":id}
	if params:
		entry.params=_pairs(c,params,true)
		for key in entry.params:
			if not d.get("params",{}).has(key):c._fail("Unknown parameter "+key+" on "+id+".")
	bindings[target.id]=entry
	_save(c,"bindings",bindings)
	if not c.issue:c.here=target

static func _instance(c,label:String,action:String,key:String="",value:String=""):
	var target=c._find(["props"],label)
	if c.issue:return
	var bindings=c.draft.get("bindings",{}).duplicate()
	if not bindings.has(target.id):
		c._fail("Attach a component to props."+target.id+" first.")
		return
	var entry=bindings[target.id].duplicate(true)
	var id=entry.component
	if action=="detach":
		if key and key!=id:
			c._fail("props."+target.id+" currently uses "+id+". Check which component to detach.")
			return
		bindings.erase(target.id)
	else:
		if not c.draft.components[id].get("params",{}).has(key):
			c._fail("Unknown parameter "+key+" on "+id+".")
			return
		if action=="reset":
			if not entry.get("params",{}).has(key):
				c._fail(key+" already uses its default on props."+target.id+".")
				return
			entry.params.erase(key)
			if not entry.params:entry.erase("params")
		else:
			if not entry.has("params"):entry.params={}
			entry.params[key]=_number(c,value)
		bindings[target.id]=entry
	_save(c,"bindings",bindings)
	if not c.issue:c.here=target

static func parse(c,s:String)->bool:
	# Avoid running the full grammar for unrelated instructions.
	if not c._match("(?:create|add|define|copy|duplicate|delete|remove|give|set|on|when|for|clear|test|attach|bind|detach|unbind|tune|reset) .+",s):return false
	var m=c._match("(?:create|add|define) (?:a |the )?(?:reusable )?component (?:named |called )?"+ID+"(?: with (?:parameters? )?(.+))?",s)
	if m:
		var id=m.get_string(1).to_lower()
		if c.draft.get("components",{}).has(id):
			c._fail("Component "+id+" already exists. Edit it by name.")
		else:
			var raw=m.get_string(2)
			_replace(c,id,{"params":_pairs(c,raw,true)} if raw else {})
		return true
	m=c._match("(?:copy|duplicate) (?:the )?component "+ID+" as "+ID,s)
	if m:
		var src=_cid(c,m.get_string(1))
		if c.issue:return true
		var id=m.get_string(2).to_lower()
		if c.draft.get("components",{}).has(id):c._fail("Component "+id+" already exists.")
		else:_replace(c,id,_definition(c,src))
		return true
	m=c._match("(?:delete|remove) (?:the )?component "+ID,s)
	if m:
		var id=_cid(c,m.get_string(1))
		if c.issue:return true
		var definitions=c.draft.get("components",{}).duplicate()
		if not definitions.erase(id):c._fail("No component called "+id+".")
		for prop in c.draft.get("bindings",{}):
			if c.draft.bindings[prop].component==id:
				c._fail("Detach "+id+" from props."+prop+" before deleting the component.")
				break
		_save(c,"components",definitions)
		return true
	m=c._match("give "+NAME+" (?:a |the )?(parameter|state) "+ID+" (?:of |starting at |= *)?"+NUMBER,s)
	if m:
		var id=_cid(c,m.get_string(1))
		if not c.issue:_assign(c,id,_section(m.get_string(2)),m.get_string(3)+"="+m.get_string(4))
		return true
	m=c._match("set (?:the )?(parameter|state) "+ID+" (?:of|on|for) "+NAME+" to "+NUMBER,s)
	if m:
		var id=_cid(c,m.get_string(3))
		if not c.issue:_assign(c,id,_section(m.get_string(1)),m.get_string(2)+"="+m.get_string(4))
		return true
	m=c._match("for "+NAME+",? set (?:the )?(parameters?|params|state|shader|look|use|tick) (.+)",s)
	if m:
		var id=_cid(c,m.get_string(1))
		if not c.issue:_assign(c,id,_section(m.get_string(2)),m.get_string(3))
		return true
	m=c._match("on (use|tick) of "+NAME+",? set (.+)",s)
	if m:
		var id=_cid(c,m.get_string(2))
		if not c.issue:_assign(c,id,m.get_string(1).to_lower(),m.get_string(3))
		return true
	m=c._match("when "+NAME+" is used,? (set|increase|decrease|toggle) (.+)",s)
	if m:
		var instruction=m.get_string(3)
		var verb=m.get_string(2).to_lower()
		if verb=="toggle":instruction+=" = not "+instruction
		elif verb!="set":
			var delta=c._match(ID+" by (.+)",instruction)
			if not delta:
				c._fail("Try When Tuner is used, increase count by 1.")
				return true
			var k=delta.get_string(1)
			instruction=k+" = "+k+(" + (" if verb=="increase" else " - (")+delta.get_string(2)+")"
		var id=_cid(c,m.get_string(1))
		if not c.issue:_assign(c,id,"use",instruction)
		return true
	m=c._match("clear (?:the )?"+FIELDS+" (?:for|of|on) "+NAME,s)
	if m:
		var id=_cid(c,m.get_string(2))
		if not c.issue:_remove(c,id,_section(m.get_string(1)))
		return true
	m=c._match("remove test ([0-9]{1,8}) from "+NAME,s)
	if m:
		var id=_cid(c,m.get_string(2))
		if c.issue:return true
		var i=m.get_string(1).to_int()-1
		var d=_definition(c,id)
		if i<0 or i>=d.get("tests",[]).size():
			c._fail("Choose an existing test, numbered from 1.")
			return true
		d.tests.remove_at(i)
		if not d.tests:d.erase("tests")
		_replace(c,id,d)
		return true
	m=c._match("remove (parameter|state|shader|use|tick) (?:output )?"+ID+" from "+NAME,s)
	if m:
		var id=_cid(c,m.get_string(3))
		if not c.issue:_remove(c,id,_section(m.get_string(1)),m.get_string(2).to_lower())
		return true
	m=c._match("test "+NAME+"(?: after (?=[0-9])(?:([0-9]{1,8}) uses?(?: and (?=[0-9])|(?![0-9])))?(?:([0-9]{1,8}) ticks?(?: of "+NUMBER+"(?: seconds?)?)?)?)?(?: at distance "+NUMBER+")?(?: with (.+?))?[,]? expect (.+)",s)
	if m:
		var id=_cid(c,m.get_string(1))
		if not c.issue:_test(c,id,m)
		return true
	m=c._match('(?:attach|bind) '+NAME+' to ("[^"]+"|.+?)(?: with (.+))?',s)
	if m:
		# Preserve the existing mesh import shortcut.
		if s.to_lower().begins_with("attach armillary to "):return false
		var id=_cid(c,m.get_string(1))
		if not c.issue:_bind(c,id,m.get_string(2),m.get_string(3))
		return true
	m=c._match("(?:detach|unbind) (?:the )?component from (.+)",s)
	if m:
		_instance(c,m.get_string(1),"detach")
		return true
	m=c._match("(?:detach|unbind) "+NAME+" from (.+)",s)
	if m:
		var id=_cid(c,m.get_string(1))
		if not c.issue:_instance(c,m.get_string(2),"detach",id)
		return true
	m=c._match("tune (?:parameter )?"+ID+" (?:on|for) (.+?) to "+NUMBER,s)
	if m:
		_instance(c,m.get_string(2),"tune",m.get_string(1).to_lower(),m.get_string(3))
		return true
	m=c._match("reset (?:the )?parameter "+ID+" (?:on|for) (.+)",s)
	if m:
		_instance(c,m.get_string(2),"reset",m.get_string(1).to_lower())
		return true
	if c._match("(?:create|add|define|copy|duplicate|delete|remove) (?:a |the )?(?:reusable )?component(?: .*)?",s):
		c._fail(HELP)
		return true
	return false
