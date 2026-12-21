@tool
extends RefCounted
## Corrections share the original request. Keep the provider's reply separate
## from the plan so an invalid edit can never reach Apply or Revise.
const Store = preload("res://addons/grove/workspace.gd")
const Live = preload("res://addons/grove/live_stream.gd")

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
	return "\nCorrect these problems and carry on.\n"+JSON.stringify({"problems":problems,"kept":kept},"",true,true)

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
		result = reply if reply.has("partial") else compile.call(raw)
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
		for key in ["next","missing"]:
			if doc.has(key): review[key] = doc[key]
			else: review.erase(key)
			doc.erase(key)
	return {"doc":doc,"raw":raw}

static func edits(model,cfg:Dictionary,id:String,query:String,compile:Callable,w:Dictionary,scope:Dictionary,role:String,review:Dictionary) -> Dictionary:
	var game = scope.has("game")
	var kept = []
	var notes = []
	var warnings = PackedStringArray()
	var follow = ""
	var draft = w if review.has("preview") else w.duplicate(true)
	review.calls = 0
	while true:
		review.calls = review.get("calls",0)+1
		var reply = await model._ask(cfg,id,query+follow)
		if model.cancelled: reply = {"error":"Cancelled."}
		if reply.has("error") and not reply.has("partial"):
			review.stopped = str(reply.error)
			if not kept: return reply
			notes.append(review.stopped)
			break
		var issues = []
		var decoded = _decode(reply,game,review,issues)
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
			if not Store.valid_plan(plan):
				var message = plan.get("error","Expected a JSON object with a nonempty ops array.")
				issues.append(problem(entry.raw,str(message)))
				continue
			for i in plan.ops.size():
				var op = plan.ops[i]
				var issue = model._permissions([op],role,cfg.permissions)
				if not issue: issue = model.check_scope({"ops":[op]},scope,w,role)
				if not issue and review.has("assigned"): issue = review.assigned.call(op,kept)
				if not issue and op.get("table")=="props" and op.op=="patch":
					issue = Store.design_change(draft.props.get(op.id,{}),op.value,false)
				if not issue and review.has("preview"):
					issue = review.preview.call({"ops":kept+[op]}).get("error","")
				elif not issue:
					var result = model._apply_edit(draft,op,i+1)
					issue = result.get("error","")
					if not issue and result.has("world"): draft = result.world
				if issue:
					issues.append(problem(op,issue))
				else:
					kept.append(op)
			if plan.has("room_warnings"): warnings.append_array(plan.room_warnings)
		if not issues:
			review.proposal = reply.raw if before==0 else JSON.stringify({"ops":kept},"",true,true)
			break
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
	review.notes = notes
	if game: review.world = draft
	var output = {"ops":kept}
	if warnings: output.room_warnings = warnings
	return output
