@tool
extends RefCounted
## A planning session is ephemeral. Locks and conflict rules are parsed from
## author instructions only. Neither the director nor a worker can relax them.
const Graph=preload("res://addons/grove/graph.gd")
const English=preload("res://addons/grove/english.gd")
const Store=preload("res://addons/grove/workspace.gd")
const MAX_TRIALS=4
var locked={}
var additions_only=false
var allow_last=false
var allow_repairs=true
var movable=""
var limits={}
var deadline=90
var writes={}
var notes=[]
var requested=[]
var controls={}

static func match_line(expr:String,s:String):
	return RegEx.create_from_string("(?i)^"+expr+"$").search(s)

static func resolve(label:String,w:Dictionary,focus:Dictionary)->Dictionary:
	var c=English.Compiler.new()
	c.draft=w.duplicate()
	if not c.draft.has("goals"):c.draft.goals={}
	if not c.draft.has("scripts"):c.draft.scripts={}
	c.here=focus
	var ref=c._find(Graph.TABLES,label)
	return ref if ref else {"error":c.issue}

func control(s:String,base:Dictionary,focus:Dictionary)->Dictionary:
	var lock=match_line("(?:keep|leave) (.+?) (?:unchanged|untouched|as is)",s)
	if lock:
		var label=lock.get_string(1).strip_edges()
		if label.to_lower() in ["existing records","all existing records","all existing objects"]:
			additions_only=true
			notes.append("Existing records and project settings protected.")
		else:
			var ref=resolve(label,base,focus)
			if ref.has("error"):return ref
			var key=ref.table+"."+ref.id
			locked[key]=true
			notes.append("Keep "+key+" unchanged.")
		return {"control":true}
	var move=match_line("if (?:the (?:route|path) is )?blocked,? (?:move|reposition) (.+?)(?: to a reachable spot)?",s)
	if move:
		movable=move.get_string(1)
		return _once("reposition",s)
	var clock=match_line("(?:allow|use)(?: up to)? ([0-9]+) seconds? (?:per|for each) (?:playtest|test)",s)
	if clock:
		deadline=int(clock.get_string(1))
		if deadline<1 or deadline>120:return {"error":"Allow 1 to 120 seconds per playtest."}
		return _once("duration",s)
	var test=match_line("(?:test|playtest|play through) (?:the )?(?:goal |stage )?(.+?)(?: within ([0-9]+) seconds?)?",s)
	if test:
		var n=int(test.get_string(2)) if test.get_string(2) else 0
		if test.get_string(2) and (n<1 or n>120):return {"error":"Choose 1 to 120 seconds for each test."}
		requested.append({"name":test.get_string(1),"seconds":n})
		return {"control":true}
	if s.to_lower() in ["do not add return paths","keep all routes one-way","do not repair routes","don't add return paths"]:
		allow_repairs=false
		return _once("returns",s)
	if s.to_lower() in ["if edits conflict, use the last one","use the last change when edits conflict"]:
		allow_last=true
		return _once("conflicts",s)
	return {}

func _once(key:String,s:String)->Dictionary:
	if controls.has(key):return {"error":"Specify only one policy for "+key+"."}
	controls[key]=true
	notes.append(s+".")
	return {"control":true}

# Track real changed leaves. A later update to another property of the same
# material or clock is independent. Ordered additions to a list may compose.
func _leaves(k:String,a,b,out:Dictionary):
	if a==b:return
	if b is Dictionary and (a==null or a is Dictionary) and not b.is_empty():
		var old=a if a is Dictionary else {}
		for f in old:
			if not b.has(f):_leaves(k+"."+f,old[f],null,out)
		for f in b:_leaves(k+"."+f,old.get(f),b[f],out)
	elif a is Array and b is Array and b.size()>a.size() and b.slice(0,a.size())==a:
		for i in range(a.size(),b.size()):out[k+"["+str(i)+"]"]=b[i]
	else:out[k]=b

func check(diff:Array,number:int,from_model:bool,base:Dictionary)->String:
	var updates={}
	for d in diff:
		var key=d.record
		if key in locked:return "Protected record "+key+" would change. Remove the edit or its protection."
		if key=="World":
			if additions_only or from_model:return "Project settings are protected."
		elif additions_only or from_model:
			var pair=key.split(".")
			if base.get(pair[0],{}).has(pair[1]):return "The plan would change the protected record "+key+"."
		if d.field!="Add":_leaves(key+"."+d.field,d.before,d.after,updates)
	var kept_notes=[]
	for k in updates:
		for other in writes:
			if not (other==k or k.begins_with(other+".") or other.begins_with(k+".") or other.begins_with(k+"[") or k.begins_with(other+"[")):continue
			var msg="Sentences %d and %d both change %s."%[writes[other],number,k]
			if not allow_last or from_model:
				return msg+" Choose one change or say “If edits conflict, use the last one.”"
			# Last means latest in the user's instructions, not the retry order.
			if writes[other]>=number:return msg+" Put prerequisites before conflicting instructions."
			kept_notes.append(msg+" Kept the last request.")
	notes.append_array(kept_notes)
	for k in updates:writes[k]=number
	return ""

func objectives(w:Dictionary,diff:Array)->Dictionary:
	var answers={}
	for d in diff:
		var key=d.record.split(".")
		if key[0]=="goals":answers["goal."+key[1]]=deadline
		if key[0]=="quests":
			for stage in w.quests.get(key[1],{}).get("end",[]):answers[key[1]+"."+stage]=deadline
	for test in requested:
		var raw=test.name.strip_edges()
		var matches=[]
		var parts=raw.split(".")
		if parts.size()==2:
			if parts[0].to_lower()=="goal":
				var ghit=Graph.match_id(w.get("goals",{}),parts[1])
				if ghit.has("id"): matches.append("goal."+ghit.id)
			else:
				var qhit=Graph.match_id(w.quests,parts[0])
				if qhit.has("id"):
					var shit=Graph.match_id(w.quests[qhit.id].stages,parts[1])
					if shit.has("id"): matches.append(qhit.id+"."+shit.id)
		else:
			var ghit=Graph.match_id(w.get("goals",{}),raw,true)
			if ghit.has("id"): matches.append("goal."+ghit.id)
		if matches.size()!=1:return {"error":"Name one playtest goal or quest.stage. Could not resolve “"+test.name+"”."}
		if limits.has(matches[0]):return {"error":"Set the test for "+matches[0]+" once."}
		limits[matches[0]]=true
		answers[matches[0]]=test.seconds if test.seconds else deadline
	if answers.size()>MAX_TRIALS:return {"error":"Split the paragraph into batches of at most four playtest objectives."}
	return {"targets":answers}

static func dependencies(steps:Array,w:Dictionary):
	# Use the actual reference graph, never a substring of a character name.
	var graph=Graph.new()
	graph._scan(w)
	var references={}
	for target in graph._incoming:
		for path in graph._incoming[target]:
			var parts=path.split(".")
			if parts.size()<2:continue
			var source=parts[0]+"."+parts[1]
			if not references.has(source):references[source]={}
			references[source][target]=true
	var last={}
	for row in steps:
		var ids={}
		for change in row.diff:
			var paths=[change.record]
			paths.append_array(references.get(change.record,{}).keys())
			for path in paths:
				if path in last:ids[last[path]]=true
		row.depends=ids.keys()
		row.depends.sort()
		for change in row.diff:last[change.record]=row.number

