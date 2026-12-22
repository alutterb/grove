@tool
extends RefCounted
## Read-only record impact. A dependency is a reason to inspect a relation,
## not proof that the player can actually exercise the relation at runtime.
const Graph=preload("res://addons/grove/graph.gd")
const Exchange=preload("res://runtime/exchange.gd")
const MAX_DEPTH=256
const MAX_ROWS=4096
var _nodes={}
var _out={}
var _names={}
var _issue="Build the index first."

static func trace(w:Dictionary,key:String,depth:int=5,limit:int=100)->Dictionary:
	var index=new()
	var problem=index.build(w)
	if problem:return {"error":problem}
	return index.follow(key,depth,limit)

static func _bounds(depth:int,limit:int)->String:
	if depth<1 or depth>MAX_DEPTH:return "Trace from 1 to 256 links."
	if limit<1 or limit>MAX_ROWS:return "Show from 1 to 4096 results."
	return ""

func follow(key:String,depth:int=5,limit:int=100)->Dictionary:
	if _issue:return {"error":_issue}
	var error=_bounds(depth,limit)
	if error:return {"error":error}
	var raw=key.strip_edges()
	var hit=Graph.match_id(_nodes,raw)
	if hit.has("ambiguous"):return {"error":"Several records match “%s”. Use the exact record ID."%raw}
	var canonical=hit.get("id","")
	if not canonical:
		var lower=raw.to_lower()
		if not _names.has(lower):return {"error":"Unknown reference. Choose a stable ID such as props.marker, facts.origin or flags.ready."}
		canonical=_names[lower]
		if not canonical:return {"error":"Several records share that name. Use a stable record ID."}
	var found=_walk([canonical],depth,"current")
	return _report(canonical,[],found.rows,depth,limit,found.more)

static func _route(key:String,rows:Dictionary)->Array:
	var result=[key]
	while rows.has(key):
		key=rows[key].via
		result.append(key)
	result.reverse()
	return result

static func _report(key:String,changed:Array,by_id:Dictionary,depth:int,limit:int,more:bool,prior:Dictionary={},current:Dictionary={})->Dictionary:
	var rows=by_id.values()
	rows.sort_custom(func(a,b):return a.depth<b.depth if a.depth!=b.depth else a.key<b.key)
	var count=rows.size()
	if count>limit:rows.resize(limit)
	# Paths are expanded only for displayed records. The path must belong
	# to one revision even when an intermediate row has another witness.
	for row in rows:
		var source=by_id if row.version=="current" else (prior if row.version=="before" else current)
		row.route=_route(row.key,source)
		if row.version=="both" and _route(row.key,prior)!=row.route:row.version="after"
	return {"key":key,"changed":changed,"rows":rows,"depth":depth,"limit":limit,"total":count,
		"more_depth":more,"truncated":more or count>limit}

static func changes(before:Dictionary,after:Dictionary,depth:int=5,limit:int=100)->Dictionary:
	var issue=_bounds(depth,limit)
	if issue:return {"error":issue}
	var old=new()
	var fresh=new()
	issue=old.build(before)
	if issue:return {"error":"Original project · "+issue}
	issue=fresh.build(after)
	if issue:return {"error":"Revised project · "+issue}
	var roots=_diff(before,after)
	# Don't invent a route by following a removed edge in one revision and
	# a newly created edge in another. Traverse each graph independently.
	var a=old._walk(roots,depth,"before")
	var b=fresh._walk(roots,depth,"after")
	var merged=b.rows.duplicate()
	for key in a.rows:
		if not b.rows.has(key) or b.rows[key].depth>a.rows[key].depth:
			merged[key]=a.rows[key]
		elif b.rows[key].depth==a.rows[key].depth and b.rows[key].via==a.rows[key].via and b.rows[key].origin==a.rows[key].origin and b.rows[key].path==a.rows[key].path and b.rows[key].reason==a.rows[key].reason:
			b.rows[key].version="both"
	return _report("",roots,merged,depth,limit,a.more or b.more,a.rows,b.rows)

static func _same(a,b)->bool:
	# Godot reads JSON integer fields as floats. Nested container equality
	# treats 3 and 3.0 as different even though the engine treats them alike.
	if is_same(a,b):return true
	if a is Dictionary and b is Dictionary:
		if a.size()!=b.size():return false
		for k in a:
			if not b.has(k) or not _same(a[k],b[k]):return false
		return true
	if a is Array and b is Array:
		if a.size()!=b.size():return false
		for i in a.size():
			if not _same(a[i],b[i]):return false
		return true
	if (a is int or a is float) and (b is int or b is float):return a==b
	return typeof(a)==typeof(b) and a==b

static func _changed_keys(a:Dictionary,b:Dictionary,prefix:String,roots:Array):
	for id in a:
		if not b.has(id) or not _same(a[id],b[id]):roots.append(prefix+id)
	for id in b:
		if not a.has(id):roots.append(prefix+id)

static func _diff(a:Dictionary,b:Dictionary)->Array:
	var roots=[]
	for table in Graph.TABLES:
		_changed_keys(a.get(table,{}),b.get(table,{}),table+".",roots)
	_changed_keys(a.get("lore",{}).get("facts",{}),b.get("lore",{}).get("facts",{}),"facts.",roots)
	_changed_keys(a.get("memory",{}),b.get("memory",{}),"memory.",roots)
	for name in ["components","bindings"]:
		_changed_keys(a.get(name,{}),b.get(name,{}),name+".",roots)
	var fields=a.duplicate()
	fields.merge(b)
	for k in fields:
		if k in Graph.TABLES or k in ["lore","memory","components","bindings"]:continue
		if not _same(a.get(k),b.get(k)):roots.append("project."+k)
	roots.sort()
	return roots

func _walk(roots:Array,depth:int,version:String)->Dictionary:
	var rows={}
	var origins={}
	var frontier=roots
	for key in roots:origins[key]=key
	for distance in range(1,depth+2):
		var next=[]
		for parent in frontier:
			var edges=_out.get(parent,{})
			for key in edges:
				if origins.has(key):continue
				if distance>depth:return {"rows":rows,"more":true}
				origins[key]=origins[parent]
				var row=edges[key].duplicate()
				row.merge({"key":key,"via":parent,"depth":distance,"origin":origins[key],"version":version})
				rows[key]=row
				next.append(key)
		if next.is_empty():break
		next.sort()
		frontier=next
	return {"rows":rows,"more":false}

func _link(src:String,dest:String,kind:String,path:String,reason:String,guarded:bool=false):
	if src==dest or not src or not dest:return
	_nodes[src]=true
	_nodes[dest]=true
	var edges=_out.get_or_add(src,{})
	if edges.has(dest):
		var prior=edges[dest]
		if prior.protected!=guarded:
			if prior.protected:return
		elif prior.path<path or (prior.path==path and prior.kind<=kind):return
	edges[dest]={"kind":kind,"reason":reason,"path":path,"protected":guarded}

static func _record(path:String)->String:
	return path.get_slice(".",0)+"."+path.get_slice(".",1)

static func _owner(path:String)->String:
	if path.begins_with("exchange.stations."):return _record(path.trim_prefix("exchange.stations."))
	if path.begins_with("exchange."):return "project.exchange"
	if path.begins_with("diplomacy.pacts."):return "pacts."+path.get_slice(".",2)
	if path.begins_with("world."):return "project."+path.get_slice(".",1)
	return _record(path)

func _conditions(owner:String,rule:Dictionary,path:String,write:bool):
	# Graph already indexes consumers of items and faction standing. Include
	# explicit adjustments and other resource sources in the opposite direction.
	if write:
		for id in rule.get("items",{}):
			_link(owner,"items."+id,"quantity",path+".items."+id,"Adjusts quantity of items."+id)
		for id in rule.get("rep",{}):
			_link(owner,"factions."+id,"standing",path+".rep."+id,"Adjusts standing with factions."+id)
	for id in rule.get("skills",{}):
		var key="skills."+id
		if write:_link(owner,key,"skill",path+".skills."+id,"Adjusts "+key)
		else:_link(key,owner,"skill",path+".skills."+id,"Requires "+key)
	for group in ["flags","quests"]:
		for id in rule.get(group,{}):
			var value=rule[group][id]
			var condition="flags."+id if group=="flags" else "stages."+id+"."+value
			var field=path+"."+group+"."+id
			if write:_link(owner,condition,"write",field,"Sets "+group+"."+id+" to "+str(value))
			else:_link(condition,owner,"read",field,"Requires "+group+"."+id+" = "+str(value))

func _state(w:Dictionary,check):
	for id in check._outputs:
		var path=check._outputs[id]
		_link(_owner(path),"flags."+id,"computed",path,"Computes flags."+id)
	for id in w.get("diplomacy",{}).get("pacts",{}):
		var rule=w.diplomacy.pacts[id]
		_link("project.diplomacy","pacts."+id,"pact","diplomacy.pacts."+id,"Defines a relationship")
		if rule.has("truce"):_link("flags."+rule.truce,"pacts."+id,"truce","diplomacy.pacts."+id+".truce","Tests the truce flag")
	for rule in Exchange.rules(w):_conditions(_owner(rule.path),rule.requires,rule.path,false)
	for key in w.get("exchange",{}).get("stations",{}):
		_link("project.exchange",key,"station","exchange.stations."+key,"Provides offers or recipes")
		var station=w.exchange.stations[key]
		for group in ["recipes","offers"]:
			for id in station.get(group,{}):
				_link(key,"items."+id,"supply","exchange.stations."+key+"."+group+"."+id,"Can supply items."+id)
	for id in w.enemies:
		for item in w.enemies[id].get("drops",{}):
			_link("enemies."+id,"items."+item,"drop","enemies."+id+".drops."+item,"Drops items."+item)
	for id in w.actors:
		var key="actors."+id
		var actor=w.actors[id]
		if actor.has("reaction"):_link("flags."+actor.reaction.flag,key,"reaction",key+".reaction.flag","Changes activity on a flag")
		var goals=actor.get("mind",{}).get("goals",{})
		for name in goals:
			var g=goals[name]
			if g.has("flag"):_link("flags."+g.flag,key,"activity",key+".mind.goals."+name+".flag","Tests a flag for an activity")
	for id in w.props:
		var key="props."+id
		var prop=w.props[id]
		if prop.kind=="pickup":_link(key,"items."+prop.item,"pickup",key+".item","Provides items."+prop.item)
		if prop.has("requires"):_conditions(key,prop.requires,key+".requires",false)
		var finish=prop.get("finish",{}).get("when",{})
		if finish:_link("flags."+finish.flag,key,"finish",key+".finish.when.flag","Switches surface finish")
	for id in w.get("goals",{}):
		var key="goals."+id
		var goal=w.goals[id]
		_conditions(key,goal.get("requires",{}),key+".requires",false)
		_conditions(key,goal.get("effects",{}),key+".effects",true)
		for event in ["failure","retry"]:
			_conditions(key,goal.get("timer",{}).get(event,{}),key+".timer."+event,true)
	for id in w.dialogue:
		var key="dialogue."+id
		var line=w.dialogue[id]
		for i in line.get("variants",[]).size():
			_conditions(key,line.variants[i].get("requires",{}),key+".variants[%d].requires"%i,false)
		for i in line.choices.size():
			var choice=line.choices[i]
			var path=key+".choices[%d]"%i
			_conditions(key,choice.get("requires",{}),path+".requires",false)
			_conditions(key,choice.get("effects",{}),path+".effects",true)

func _facts(w:Dictionary):
	for id in w.get("lore",{}).get("facts",{}):
		var key="facts."+id
		var fact=w.lore.facts[id]
		_link(_record(fact.source),key,"source",fact.source,"Provides the source text for "+key)
		if fact.subject!=_record(fact.source):_link(fact.subject,key,"subject","lore.facts."+id+".subject","Describes this subject")
		for use in fact.uses:
			var guarded=not use.exception.is_empty()
			var reason="Protected · "+use.exception if guarded else "Uses "+key+" in "+use.target
			_link(key,_record(use.target),"binding",use.target,reason,guarded)

func build(w:Dictionary)->String:
	_nodes.clear()
	_names.clear()
	_out.clear()
	var check=Graph.new()
	var problems=Graph.errors(w)
	if problems: return problems[0]
	check._scan(w)
	for group in w:
		if group not in Graph.TABLES and group not in ["lore","memory","components","bindings"]:_nodes["project."+group]=true
	for table in Graph.TABLES:
		for id in w.get(table,{}):
			var key=table+"."+id
			_nodes[key]=true
			var label=w[table][id].get("name","").strip_edges().to_lower()
			if label:_names[label]="" if _names.has(label) else key
	for target in check._incoming:
		for path in check._incoming[target]:
			if path.begins_with("lore."):continue
			var owner=_owner(path)
			var field=path.trim_prefix(owner+".")
			var reason="References "+target+" in "+field
			if field=="zone":reason="Located in "+target
			elif field=="to":reason="Leads to "+target
			elif field=="dialogue":reason="Opens "+target
			elif field=="speaker":reason="Spoken by "+target
			elif field.ends_with(".next"):reason="Branches to "+target
			elif field.begins_with("steps["):reason="Uses "+target+" as an objective"
			_link(target,owner,"reference",path,reason)
			if field=="dialogue" or field.ends_with(".next"):
				_link(owner,target,"continuation",path,"Can continue to "+target)
	for name in w.get("components",{}):
		var ref="components."+name
		_nodes[ref]=true
		var compiled=Graph.Components.compile_component(w.components[name])
		for flag in compiled.flags:
			_link("flags."+flag,ref,"input",ref,"Reads this flag in a component formula")
		for flag in compiled.writes:
			_link(ref,"flags."+flag,"output",ref,"Can write this flag during play")
	for id in w.get("bindings",{}):
		var path="bindings."+id
		var name=w.bindings[id].component
		_link("components."+name,"props."+id,"instance",path,"Provides behavior or a shader for this object")
		_link(path,"props."+id,"override",path,"Sets the selected component and parameters")
		for event in ["use","tick"]:
			for field in w.components[name].get(event,{}):
				if field.begins_with("flag_"):
					_link("props."+id,"flags."+field.substr(5),"output",path,"May write this flag on "+event)
	_state(w,check)
	_facts(w)
	for id in w.get("memory",{}):
		var key="memory."+id
		_nodes[key]=true
		for ref in w.memory[id].get("watch",{}):
			_link(ref,key,"watch",key+".watch."+ref,"Watches "+ref+" for changes")
	_issue=""
	return ""
