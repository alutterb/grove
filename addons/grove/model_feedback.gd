@tool
extends RefCounted
## Corrections share the original request. Keep the provider's reply separate
## from the plan so an invalid edit can never reach Apply or Revise.
const Store = preload("res://addons/grove/workspace.gd")
const Live = preload("res://addons/grove/live_stream.gd")
const Playable = preload("res://runtime/playable.gd")
const State = preload("res://runtime/state.gd")
const FINISHED = "The model finished without changes."
const UNBUILT = "Not built, Grove cannot express it: "

static func problem(value,message:String) -> Dictionary:
	return {"edit":value,"message":message}

static func feedback(model,problems:Array,kept:Array,notes:Array) -> String:
	var messages = []
	for issue in problems:
		var label = JSON.stringify(issue.edit).left(160)
		messages.append("%s · %s" % [issue.message,label])
	if kept: messages.append("Grove kept %d completed edits."%kept.size())
	notes.append_array(messages)
	if model.has_signal("correction"): model.correction.emit(messages)
	return "\nCorrect these problems and carry on.\n"+JSON.stringify({"problems":problems,"kept":kept},"",true,true)+'\nIf nothing is left to change, return {"ops":[]}.'

# A result marked person ends the run. No model reply can settle it.
static func question(text:String) -> Dictionary:
	return {"error":"The model asked “%s” Add the answer to your request and preview again."%text,"person":true}

static func _asked(raw) -> Dictionary:
	if not raw is String or "{" in raw: return {}
	var text = raw.strip_edges()
	if not RegEx.create_from_string("(?s)\\w.*\\?[\"'”’)*_]*(?:\\s|$)").search(text): return {}
	return question(text)

static func missing_parts(value) -> Array:
	var parts = []
	if value is Array:
		for part in value:
			if part is String and part.strip_edges(): parts.append(part.strip_edges())
	return parts

static func _ending(raw:String) -> Dictionary:
	var asked = _asked(raw)
	if asked: return asked
	var doc = Store.parse(raw)
	var parts = missing_parts(doc.get("missing"))
	if parts: doc.erase("missing")
	if doc!={"ops":[]} and not (parts and doc.is_empty()): return {}
	var lines = [FINISHED]
	for part in parts: lines.append(UNBUILT+part)
	return {"error":"\n".join(lines),"person":true}

# Component definitions, view controls, destinations and director responses
# each have their own compiler. None of them accepts arbitrary operations.
static func single(model,cfg:Dictionary,id:String,query:String,compile:Callable,review:Dictionary) -> Dictionary:
	if cfg.has("error"): return cfg
	var notes = []
	var follow = ""
	if model is Node:
		if model._busy: return {"error":"Wait for the current model request."}
		model._busy = true
		model.cancelled = false
	var result = {}
	while true:
		var reply = await model._ask(cfg,id,query+follow)
		if model is Node and model.cancelled:
			result = {"error":"Cancelled."}
			break
		if reply.has("error") and not reply.has("partial"):
			result = reply
			break
		var raw = reply.get("raw",reply.get("partial",""))
		if not raw is String: raw = ""
		result = reply if reply.has("partial") else _ending(raw)
		if not result: result = compile.call(raw)
		if result.has("person"): break
		if not result.has("error"):
			review.proposal = raw
			break
		follow = feedback(model,[problem(raw,str(result.error))],[],notes)
		if model is Node:
			await model.get_tree().process_frame
			if model.cancelled:
				result = {"error":"Cancelled."}
				break
	if model is Node: model._busy = false
	review.notes = notes
	return result

# A partial stream can end immediately after an operation's closing brace.
# Count only real closing braces, never ones supplied for the live preview.
static func finished(raw:String) -> Array:
	if not raw.strip_edges().begins_with("{"): return []
	var parsed = Live.scan_partial(raw)
	var ops = parsed.doc.get("ops")
	if not ops is Array: return []
	if parsed.closed: return ops
	return ops.slice(0,parsed.get("complete",0))

static func _decode(reply:Dictionary,game:bool,review:Dictionary,issues:Array) -> Dictionary:
	var raw = reply.get("partial",reply.get("raw"))
	var json = JSON.new()
	var valid = raw is String and json.parse(raw)==OK and json.data is Dictionary
	if reply.has("partial") or not valid:
		var message = "Expected a JSON object from the selected model."
		if raw is String and raw.strip_edges() and raw.strip_edges()[0] not in "{[`":
			message = "The model replied “%s” instead of JSON edits." % raw.strip_edges().left(400)
		issues.append(problem(raw,reply.get("error",message)))
		var ops = finished(raw) if raw is String else []
		if not ops: return {}
		json.data = {"ops":ops}
	var doc = json.data
	if game:
		review.next = doc.get("next")
		doc.erase("next")
	review.missing = missing_parts(doc.get("missing"))
	doc.erase("missing")
	if review.missing and doc.is_empty(): doc = {"ops":[]}
	return {"doc":doc,"raw":raw}

# The pages failed after a whole reply. Add its edits one at a time to find
# the cause, with a frame between them for Cancel.
static func _isolate(model,w:Dictionary,kept:Array,fresh:Array,issues:Array) -> Dictionary:
	var draft = w.duplicate(true)
	var person = ""
	for op in kept: Store.apply_edit(draft,op,1)
	for i in fresh.size():
		await model.get_tree().process_frame
		if model.cancelled: break
		var next = draft.duplicate(true)
		var result = Store.apply_edit(next,fresh[i],i+1)
		if not result: result = model._check_world(next)
		if result.has("person"):
			person = result.error
			continue
		if result.has("error"):
			issues.append(problem(fresh[i],result.error))
			continue
		kept.append(fresh[i])
		draft = next
	return {"draft":draft,"person":person}

static func _script_issues(play:Dictionary) -> Array:
	if play.get("scripts",{}).is_empty(): return []
	var sim = State.new()
	sim.reset(play)
	if sim.scripts.listened.has("tick"):
		sim.run_scripts([["tick"]], State.COMPONENT_STEP)
	var out = []
	for id in sim.scripts.reports:
		for err in sim.scripts.reports[id]:
			out.append({"key":"script\n"+err,"record":"scripts."+id,"message":err})
	return out

static func edits(model,cfg:Dictionary,id:String,query:String,compile:Callable,w:Dictionary,scope:Dictionary,role:String,review:Dictionary) -> Dictionary:
	var game = scope.has("game")
	var kept = []
	var notes = []
	var warnings = PackedStringArray()
	var follow = ""
	var same = ""
	var proposal = ""
	var draft = w if review.has("preview") else w.duplicate(true)
	var reported = review.get("reported") if review.get("reported") is Dictionary else {}
	if not review.has("reported") and not review.has("preview"):
		var base_play = Playable.world(draft)
		for item in Playable.ignored(draft,base_play) + _script_issues(base_play):
			reported[item.key + "\n" + item.message] = true
	review.calls = 0
	while true:
		review.calls+=1
		var reply = await model._ask(cfg,id,query+follow)
		if model.cancelled: reply = {"error":"Cancelled."}
		var asked = _asked(reply.get("raw"))
		if asked: reply = asked
		if reply.has("error") and not reply.has("partial"):
			review.stopped = str(reply.error)
			if not kept: return reply
			notes.append(review.stopped)
			break
		var issues = []
		var person = ""
		var decoded = _decode(reply,game,review,issues)
		if decoded: decoded.doc = model._envelope(decoded.doc,role)
		if decoded and not game:
			for part in review.missing: notes.append(UNBUILT+part)
		var before = kept.size()
		# Compile related commands together so "it" can refer to a record
		# created earlier in the reply. On error, check each command in turn.
		var inputs = [decoded] if decoded else []
		while inputs:
			var entry = inputs.pop_front()
			var plan = compile.call(entry.doc,draft)
			if role=="structures" and plan.has("error") and entry.doc.size()==1 and entry.doc.get("commands") is Array and entry.doc.commands.size()>1:
				for command in entry.doc.commands:
					inputs.append({"doc":{"commands":[command]},"raw":command})
				continue
			if plan.has("person"):
				person = plan.error
				continue
			if plan=={"ops":[]}: continue
			if not Store.valid_plan(plan):
				var message = plan.get("error","Expected a JSON object with an ops array.")
				issues.append(problem(entry.raw,str(message)))
				continue
			for i in plan.ops.size():
				var op = plan.ops[i]
				var issue = model._permissions([op],role,cfg.permissions)
				if not issue: issue = model.check_scope({"ops":[op]},scope,w,role)
				if not issue and review.has("assigned"): issue = review.assigned.call(op,kept)
				var result = {}
				if not issue and review.has("preview"):
					result = review.preview.call({"ops":kept+[op]})
					if result.has("unchanged"):
						if not kept:
							same = result.error
							continue
						result = {}
				elif not issue:
					result = Store.check_edit(draft,op,i+1)
					if not result: result = Store.apply_edit(draft,op,i+1)
				if result.has("person"):
					person = result.error
					continue
				if not issue: issue = result.get("error","")
				if issue:
					issues.append(problem(op,issue))
				else:
					kept.append(op)
			if plan.has("room_warnings"): warnings.append_array(plan.room_warnings)
		# Build pages once for the whole reply.
		if kept.size()>before and draft.has("partition") and not review.has("preview") and model._check_world(draft).has("error"):
			var fresh = kept.slice(before)
			kept.resize(before)
			var checked = await _isolate(model,w,kept,fresh,issues)
			draft = checked.draft
			if checked.person: person = checked.person
		# Report anything the play copy ignores, changes or draws as a cube once,
		# plus any script runtime error on start or first tick.
		if kept.size()>before and not review.has("preview") and not person and not model.cancelled:
			var play = Playable.world(draft)
			for item in Playable.ignored(draft,play) + _script_issues(play):
				var sig = item.key + "\n" + item.message
				if reported.has(sig): continue
				reported[sig] = true
				issues.append(problem(item.record,item.message))
		if person:
			review.stopped = person
			if not kept: return {"error":person}
			for issue in issues: notes.append(issue.message)
			notes.append(person)
			break
		if issues:
			follow = feedback(model,issues,kept,notes)
			if game:
				review.feedback = follow
				break
			await model.get_tree().process_frame
		if model.cancelled:
			review.stopped = "Cancelled."
			if not kept: return {"error":review.stopped}
			notes.append("Cancelled. Grove kept the completed edits.")
			break
		if not issues:
			if before==0: proposal = reply.raw
			break
	if same and not kept: return {"error":same}
	if kept: review.proposal = proposal if proposal else JSON.stringify({"ops":kept},"",true,true)
	review.notes = notes
	if game: review.world = draft
	var output = {"ops":kept}
	if warnings: output.room_warnings = warnings
	return output
