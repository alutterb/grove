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

# A result marked person_stop ends the run; person_note drops that edit and carries on.
static func question(text:String) -> Dictionary:
	return Store.person_issue("The model asked “%s” Add the answer to your request and preview again."%text,true)

static func _is_question(text:String) -> bool:
	return RegEx.create_from_string("(?s)\\w.*\\?[\"'”’)*_]*(?:\\s|$)").search(text.strip_edges()) != null

static func _asked(raw) -> Dictionary:
	if not raw is String or "{" in raw: return {}
	var text = raw.strip_edges()
	return question(text) if _is_question(text) else {}

static func _json_question(doc:Dictionary) -> String:
	if doc.is_empty(): return ""
	var texts = PackedStringArray()
	for key in doc:
		var val = doc[key]
		if key in ["next","missing"]: return ""
		if key in ["ops","commands","tasks","places"] and val is Array and val.is_empty(): continue
		if val is String:
			if val.strip_edges(): texts.append(val.strip_edges())
		elif val is Array and not val.is_empty():
			for item in val:
				if not item is String or not item.strip_edges(): return ""
				texts.append(item.strip_edges())
		else:
			return ""
	if texts.is_empty(): return ""
	var joined = " ".join(texts)
	return joined if _is_question(joined) else ""

static func retry_delay(step:int) -> int:
	if step <= 0: return 0
	return mini(60, 1 << mini(step, 6))

# Single decision point for temporary provider trouble vs terminal errors.
static func is_transient_error(status:int,code:String="",message:String="",transport_result:int=HTTPRequest.RESULT_SUCCESS) -> bool:
	if status > 0 and status != 200:
		if status in [400,401,403,404,413,415,422]: return false
		if status == 408 or (status >= 500 and status < 600): return true
		if status == 429:
			var info = (code + " " + message).to_lower()
			for stop in ["insufficient_quota","usage_limit","usage limit","billing","credit","spend_limit","plan_limit","quota_exceeded","per_day","perday","daily","limit: 0"]:
				if stop in info: return false
			return true
		return false
	if transport_result in [HTTPRequest.RESULT_CONNECTION_ERROR,HTTPRequest.RESULT_CANT_CONNECT,HTTPRequest.RESULT_CANT_RESOLVE,HTTPRequest.RESULT_TLS_HANDSHAKE_ERROR,HTTPRequest.RESULT_TIMEOUT]:
		return true
	var lower = (code + " " + message).to_lower()
	if lower.strip_edges().is_empty(): return false
	for stop in ["refus","declined","insufficient_quota","usage_limit","usage limit","credit","api key","sign in","ant auth login"]:
		if stop in lower: return false
	for ok in ["server_error","rate_limit_exceeded","service_unavailable","temporarily unavailable","overloaded","gateway_timeout","timeout","connection dropped"]:
		if ok in lower: return true
	return false

static func wait_retry(model,seconds:int,reason:String) -> bool:
	if model is Node and model.cancelled: return false
	if seconds <= 0:
		if model is Node and model.is_inside_tree():
			await model.get_tree().process_frame
		return not (model is Node and model.cancelled)
	var now_fn:Callable = model.clock if model and model.get("clock") is Callable and model.clock.is_valid() else Time.get_ticks_msec
	var deadline:int = int(now_fn.call()) + seconds * 1000
	var shown := -1
	while true:
		if model is Node and model.cancelled:
			if model.has_signal("waiting"): model.waiting.emit("",0)
			return false
		var left_ms:int = deadline - int(now_fn.call())
		if left_ms <= 0: break
		var left_s:int = ceili(left_ms / 1000.0)
		if left_s != shown:
			shown = left_s
			if model and model.has_signal("waiting"):
				model.waiting.emit("%s Next try in %d s." % [reason,left_s], left_s)
		if model and model.get("advance_wait") is Callable and model.advance_wait.is_valid():
			model.advance_wait.call(left_ms)
		elif model is Node and model.is_inside_tree():
			await model.get_tree().process_frame
		else:
			break
	if model and model.has_signal("waiting"): model.waiting.emit("",0)
	return not (model is Node and model.cancelled)

static func _with_notes(result:Dictionary,notes:Array,review:Dictionary) -> Dictionary:
	review.notes = notes
	if not notes: return result
	var out = result.duplicate()
	var lines = [str(out.get("error",""))]
	for item in notes:
		if item not in lines: lines.append(item)
	out.error = "\n".join(lines)
	return out

static func missing_parts(value) -> Array:
	var parts = []
	if value is Array:
		for part in value:
			if part is String and part.strip_edges(): parts.append(part.strip_edges())
	return parts

static func _ending(raw:String) -> Dictionary:
	var asked = _asked(raw)
	if asked: return asked
	var parsed = Store.parse_object(raw)
	if parsed.has("error"): return {}
	var doc:Dictionary = parsed.doc.duplicate()
	var parts = missing_parts(doc.get("missing"))
	if parts: doc.erase("missing")
	if doc!={"ops":[]} and not (parts and doc.is_empty()): return {}
	var lines = [FINISHED]
	for part in parts: lines.append(UNBUILT+part)
	return Store.person_issue("\n".join(lines),true)

# Component definitions, view controls, destinations and director responses
# each have their own compiler. None of them accepts arbitrary operations.
static func single(model,cfg:Dictionary,id:String,query:String,compile:Callable,review:Dictionary) -> Dictionary:
	if cfg.has("error"): return cfg
	review.erase("proposal")
	review.erase("notes")
	var notes = []
	var follow = ""
	var streak = 0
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
			if Store.is_retryable(reply):
				streak += 1
				var why = str(reply.error)
				if why not in notes: notes.append(why)
				if not await wait_retry(model,retry_delay(streak),why):
					result = {"error":"Cancelled."}
					break
				continue
			result = reply
			break
		var raw = reply.get("raw",reply.get("partial",""))
		if not raw is String: raw = ""
		result = reply if reply.has("partial") else _ending(raw)
		if not result: result = compile.call(raw)
		if not result.has("error"):
			review.proposal = raw
			break
		if not reply.has("partial"):
			var parsed = Store.parse_object(raw)
			if not parsed.has("error"):
				var asked_json = _json_question(parsed.doc)
				if asked_json:
					result = question(asked_json)
					break
		if Store.is_person(result): break
		follow = feedback(model,[problem(raw,str(result.error))],[],notes)
		streak += 1
		var empty_drop = reply.has("partial") and raw.strip_edges().is_empty() and Store.is_retryable(reply)
		var wait_s = retry_delay(streak if empty_drop else streak - 1)
		var wait_why = str(reply.error) if reply.has("error") else ("%d replies in a row brought no usable edits." % streak)
		if not await wait_retry(model,wait_s,wait_why):
			result = {"error":"Cancelled."}
			break
	if model is Node: model._busy = false
	if result.has("error"): return _with_notes(result,notes,review)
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
	var full = doc.duplicate()
	if game:
		review.next = doc.get("next")
		doc.erase("next")
	review.missing = missing_parts(doc.get("missing"))
	doc.erase("missing")
	if review.missing and doc.is_empty(): doc = {"ops":[]}
	return {"doc":doc,"full":full,"raw":raw}

# The pages failed after a whole reply. Add its edits one at a time to find
# the cause, with a frame between them for Cancel.
static func _isolate(model,w:Dictionary,kept:Array,fresh:Array,issues:Array) -> Dictionary:
	var draft = w.duplicate(true)
	var stop_person = ""
	var person_notes = []
	for op in kept: Store.apply_edit(draft,op,1)
	for i in fresh.size():
		await model.get_tree().process_frame
		if model.cancelled: break
		var next = draft.duplicate(true)
		var result = Store.apply_edit(next,fresh[i],i+1)
		if not result: result = model._check_world(next)
		if Store.is_person(result):
			if Store.person_stops(result): stop_person = str(result.error)
			elif str(result.error) not in person_notes: person_notes.append(str(result.error))
			continue
		if result.has("error"):
			issues.append(problem(fresh[i],result.error))
			continue
		kept.append(fresh[i])
		draft = next
	return {"draft":draft,"stop_person":stop_person,"person_notes":person_notes}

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
	var streak = int(review.get("streak",0))
	for stale_key in ["proposal","stopped","feedback","next","missing","notes","world","streak"]:
		review.erase(stale_key)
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
			if not model.cancelled and Store.is_retryable(reply):
				streak += 1
				var why = str(reply.error)
				if why not in notes: notes.append(why)
				if not await wait_retry(model,retry_delay(streak),why):
					review.stopped = "Cancelled."
					if not kept: return _with_notes({"error":review.stopped},notes,review)
					notes.append("Cancelled. Grove kept the completed edits.")
					break
				continue
			review.stopped = str(reply.error)
			if not kept: return _with_notes(reply,notes,review)
			notes.append(review.stopped)
			break
		var issues = []
		var stop_person = ""
		var person_notes = []
		var decoded = _decode(reply,game,review,issues)
		if decoded: decoded.doc = model._envelope(decoded.doc,role,scope,w)
		if decoded and not game:
			for part in review.missing: notes.append(UNBUILT+part)
		var before = kept.size()
		# Compile related commands together so "it" can refer to a record
		# created earlier in the reply. On error, check each command in turn.
		var inputs = []
		if decoded:
			if decoded.doc.has("ops") and decoded.doc.size()>1 and decoded.doc.ops is Array:
				var fields_doc = decoded.doc.duplicate()
				fields_doc.erase("ops")
				inputs.append({"doc":fields_doc,"raw":decoded.raw})
				if not decoded.doc.ops.is_empty():
					inputs.append({"doc":{"ops":decoded.doc.ops},"raw":JSON.stringify({"ops":decoded.doc.ops})})
			else:
				inputs.append(decoded)
		while inputs:
			var entry = inputs.pop_front()
			var plan = compile.call(entry.doc,draft)
			if role=="structures" and plan.has("error") and entry.doc.size()==1 and entry.doc.get("commands") is Array and entry.doc.commands.size()>1:
				for command in entry.doc.commands:
					inputs.append({"doc":{"commands":[command]},"raw":command})
				continue
			if Store.is_person(plan):
				if Store.person_stops(plan): stop_person = str(plan.error)
				elif str(plan.error) not in person_notes: person_notes.append(str(plan.error))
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
					if Store.is_unchanged(result):
						if not kept:
							same = str(result.error)
							continue
						result = {}
				elif not issue:
					result = Store.check_edit(draft,op,i+1)
					if not result: result = Store.apply_edit(draft,op,i+1)
				if Store.is_person(result):
					if Store.person_stops(result): stop_person = str(result.error)
					elif str(result.error) not in person_notes: person_notes.append(str(result.error))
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
			if checked.stop_person: stop_person = checked.stop_person
			for note in checked.person_notes:
				if note not in person_notes: person_notes.append(note)
		# Report anything the play copy ignores, changes or draws as a cube once,
		# plus any script runtime error on start or first tick.
		if kept.size()>before and not review.has("preview") and not stop_person and not model.cancelled:
			var play = Playable.world(draft)
			for item in Playable.ignored(draft,play) + _script_issues(play):
				var sig = item.key + "\n" + item.message
				if reported.has(sig): continue
				reported[sig] = true
				issues.append(problem(item.record,item.message))
		if not stop_person and kept.size()==before and decoded and not reply.has("partial") and not (game and review.get("next") is String and review.next.strip_edges()) and not review.get("missing",[]):
			if issues or not person_notes:
				var asked_json = _json_question(decoded.full)
				if asked_json:
					stop_person = str(question(asked_json).error)
					issues.clear()
		for note in person_notes:
			if note not in notes: notes.append(note)
		if stop_person:
			review.stopped = stop_person
			if not kept: return _with_notes(Store.person_issue(stop_person,true),notes,review)
			for issue in issues: notes.append(issue.message)
			if stop_person not in notes: notes.append(stop_person)
			break
		if issues:
			follow = feedback(model,issues,kept,notes)
			if kept.size()>before:
				streak = 0
			else:
				streak += 1
				var empty_drop = reply.has("partial") and str(reply.partial).strip_edges().is_empty() and Store.is_retryable(reply)
				var wait_s = retry_delay(streak if empty_drop else streak - 1)
				var wait_why = str(reply.error) if reply.has("error") else ("%d replies in a row brought no usable edits." % streak)
				if not await wait_retry(model,wait_s,wait_why):
					review.stopped = "Cancelled."
					if not kept: return _with_notes({"error":review.stopped},notes,review)
					notes.append("Cancelled. Grove kept the completed edits.")
					break
			if game:
				review.feedback = follow
				review.streak = streak
				break
			if kept.size()>before:
				await model.get_tree().process_frame
		if model.cancelled:
			review.stopped = "Cancelled."
			if not kept: return _with_notes({"error":review.stopped},notes,review)
			notes.append("Cancelled. Grove kept the completed edits.")
			break
		if not issues:
			if kept.size()>before: streak = 0
			elif game and not person_notes and review.get("next") is String and review.next.strip_edges():
				streak += 1
				if not await wait_retry(model,retry_delay(streak - 1),"%d replies in a row brought no usable edits." % streak):
					review.stopped = "Cancelled."
					return _with_notes({"error":review.stopped},notes,review)
			if person_notes and not kept:
				if game and review.get("next") is String and review.next.strip_edges():
					review.streak = streak
					break
				return _with_notes(Store.person_issue(person_notes[0],false),notes,review)
			if before==0 and not person_notes and reply.has("raw"): proposal = reply.raw
			break
	if same and not kept: return _with_notes(Store.unchanged_issue(same),notes,review)
	if kept: review.proposal = proposal if proposal else JSON.stringify({"ops":kept},"",true,true)
	review.notes = notes
	review.streak = streak
	if game: review.world = draft
	var output = {"ops":kept}
	if warnings: output.room_warnings = warnings
	return output
