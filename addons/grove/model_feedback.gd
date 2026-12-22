@tool
extends RefCounted
## Corrections share the original request. Keep the provider's reply separate
## from the plan so an invalid edit can never reach Apply or Revise.
const Store = preload("res://addons/grove/workspace.gd")
const Live = preload("res://addons/grove/live_stream.gd")
const Playable = preload("res://runtime/playable.gd")
const State = preload("res://runtime/state.gd")
const Lookup = preload("res://addons/grove/world_lookup.gd")
const FINISHED = "The model finished without changes."
const UNBUILT = "Not built, Grove cannot express it: "

static func problem(value,message:String) -> Dictionary:
	return {"edit":value,"message":message}

static func _cancelled(model,call_ctx:Dictionary={}) -> bool:
	if not call_ctx.is_empty(): return bool(call_ctx.get("cancelled",false))
	return model is Node and model.cancelled

static func _emit_waiting(model,message:String,seconds:int,call_ctx:Dictionary={}) -> void:
	var fn:Callable = call_ctx.get("on_waiting",Callable())
	if fn.is_valid(): fn.call(message,seconds)
	elif model and model.has_signal("waiting"): model.waiting.emit(message,seconds)

static func _note_rate_limit(reply:Dictionary,call_ctx:Dictionary={}) -> void:
	if reply.get("rate_limited",false) != true: return
	var fn:Callable = call_ctx.get("on_rate_limit",Callable())
	if fn.is_valid(): fn.call(str(reply.get("error","")))

static func feedback(model,problems:Array,kept:Array,notes:Array,call_ctx:Dictionary={}) -> String:
	var messages = []
	for issue in problems:
		messages.append(issue.message)
	if kept: messages.append("Grove kept %d completed edits."%kept.size())
	notes.append_array(messages)
	var fn:Callable = call_ctx.get("on_correction",Callable())
	if fn.is_valid(): fn.call(messages)
	elif model.has_signal("correction"): model.correction.emit(messages)
	return outstanding(problems,kept)

static func outstanding(problems:Array,kept:Array) -> String:
	if not problems and not kept: return ""
	var ending = '\nIf nothing is left to change, return {"ops":[]}.'
	if not problems: return "\nGrove kept these edits. Carry on with anything left.\n"+JSON.stringify({"kept":kept},"",true,true)+ending
	return "\nCorrect these problems and carry on.\n"+JSON.stringify({"problems":problems,"kept":kept},"",true,true)+"\nSkip any problem that a kept edit already fixed."+ending

# A result marked by Store.person_issue goes straight to the person instead of looping.
static func question(text:String) -> Dictionary:
	return Store.person_issue("The model asked “%s” Add the answer to your request and preview again."%text)

static func _is_question(text:String) -> bool:
	return RegEx.create_from_string("(?s)\\w.*\\?[\"'”’)*_]*(?:\\s|$)").search(text.strip_edges()) != null

static func _asked(raw) -> Dictionary:
	if not raw is String or "{" in raw: return {}
	var text = raw.strip_edges()
	return question(text) if _is_question(text) else {}

static func _json_question(doc:Dictionary) -> String:
	var asked = doc.get("question")
	if not asked is String: return ""
	for key in doc:
		if key=="question" or (key in ["ops","commands","tasks","places"] and doc[key] is Array and doc[key].is_empty()): continue
		return ""
	return asked.strip_edges()

static func retry_delay(step:int) -> int:
	if step <= 0: return 0
	return mini(60, 1 << mini(step, 6))

# Single rule for direct HTTP/transport errors in Grove. Hosted providers
# (Claude, Gemini) are classified by tools/bridge/bridge.mjs via retryable.
static func is_transient_error(status:int,transport_result:int=HTTPRequest.RESULT_SUCCESS) -> bool:
	if status > 0 and status != 200:
		return status == 408 or (status >= 500 and status < 600)
	return transport_result in [HTTPRequest.RESULT_CONNECTION_ERROR,HTTPRequest.RESULT_CANT_CONNECT,HTTPRequest.RESULT_CANT_RESOLVE,HTTPRequest.RESULT_TLS_HANDSHAKE_ERROR,HTTPRequest.RESULT_TIMEOUT]

static func wait_retry(model,seconds:int,reason:String,call_ctx:Dictionary={}) -> bool:
	if _cancelled(model,call_ctx): return false
	if seconds <= 0:
		if model is Node and model.is_inside_tree():
			await model.get_tree().process_frame
		return not _cancelled(model,call_ctx)
	var now_fn:Callable = model.clock if model and model.get("clock") is Callable and model.clock.is_valid() else Time.get_ticks_msec
	var deadline:int = int(now_fn.call()) + seconds * 1000
	var shown := -1
	while true:
		if _cancelled(model,call_ctx):
			_emit_waiting(model,"",0,call_ctx)
			return false
		var left_ms:int = deadline - int(now_fn.call())
		if left_ms <= 0: break
		var left_s:int = ceili(left_ms / 1000.0)
		if left_s != shown:
			shown = left_s
			var prefix = reason.strip_edges()
			if prefix and prefix[-1] not in [".","!","?"]: prefix += "."
			_emit_waiting(model,"%s Next try in %d s." % [prefix,left_s], left_s, call_ctx)
		if model and model.get("advance_wait") is Callable and model.advance_wait.is_valid():
			model.advance_wait.call(left_ms)
		elif model is Node and model.is_inside_tree():
			await model.get_tree().process_frame
		else:
			break
	_emit_waiting(model,"",0,call_ctx)
	return not _cancelled(model,call_ctx)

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
	var asked_json = _json_question(parsed.doc)
	if asked_json: return question(asked_json)
	var doc:Dictionary = parsed.doc.duplicate()
	var parts = missing_parts(doc.get("missing"))
	if parts: doc.erase("missing")
	if doc!={"ops":[]} and not (parts and doc.is_empty()): return {}
	var lines = [FINISHED]
	for part in parts: lines.append(UNBUILT+part)
	return Store.person_issue("\n".join(lines))

# Component definitions, view controls, destinations and director responses
# each have their own compiler. None of them accepts arbitrary operations.
static func single(model,cfg:Dictionary,id:String,query:String,compile:Callable,review:Dictionary) -> Dictionary:
	if cfg.has("error"): return cfg
	review.erase("proposal")
	review.erase("notes")
	var notes = []
	var follow = ""
	var streak = 0
	var call_ctx:Dictionary = review.get("_call",{})
	if model is Node:
		if model._manual_busy: return {"error":"Wait for the current model request."}
		model._active += 1
		if call_ctx.is_empty(): model.cancelled = false
	var result = {}
	while true:
		var reply = await model._ask_call(cfg,id,query+follow,[],call_ctx) if not call_ctx.is_empty() else await model._ask(cfg,id,query+follow)
		if _cancelled(model,call_ctx):
			result = {"error":"Cancelled."}
			break
		if reply.has("error") and not reply.has("partial"):
			if Store.is_retryable(reply):
				_note_rate_limit(reply,call_ctx)
				streak += 1
				var why = str(reply.error)
				if why not in notes: notes.append(why)
				if not await wait_retry(model,retry_delay(streak),why,call_ctx):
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
		if Store.is_person(result): break
		follow = feedback(model,[problem(raw,str(result.error))],[],notes,call_ctx)
		streak += 1
		var empty_drop = reply.has("partial") and raw.strip_edges().is_empty() and Store.is_retryable(reply)
		var wait_s = retry_delay(streak if empty_drop else streak - 1)
		var wait_why = str(reply.error) if reply.has("error") else ("%d replies in a row brought no usable edits." % streak)
		if not await wait_retry(model,wait_s,wait_why,call_ctx):
			result = {"error":"Cancelled."}
			break
	if model is Node: model._active = maxi(0, model._active - 1)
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
	var pictured = review.has("visual_prompt")
	if doc.has("find"):
		review.find = doc.get("find")
		doc.erase("find")
	if doc.has("read"):
		review.read = doc.get("read")
		doc.erase("read")
	var has_lookup = review.has("find") or review.has("read")
	if game:
		review.unfinished = (pictured and doc.is_empty()) or doc.get("look") or has_lookup
		review.next = doc.get("next")
		doc.erase("next")
	if doc.has("look"):
		review.look = doc.get("look")
		doc.erase("look")
	review.missing = missing_parts(doc.get("missing"))
	doc.erase("missing")
	if (pictured or review.missing or review.has("look") or has_lookup) and doc.is_empty(): doc = {"ops":[]}
	return {"doc":doc,"full":full,"raw":raw}

# The pages failed after a whole reply. Add its edits one at a time to find
# the cause, with a frame between them for Cancel.
static func _isolate(model,w:Dictionary,kept:Array,fresh:Array,issues:Array,call_ctx:Dictionary={}) -> Dictionary:
	var draft = w.duplicate(true)
	var person = ""
	for op in kept: Store.apply_edit(draft,op,1)
	for i in fresh.size():
		await model.get_tree().process_frame
		if _cancelled(model,call_ctx): break
		var next = draft.duplicate(true)
		var result = Store.apply_edit(next,fresh[i],i+1)
		if not result: result = model._check_world(next)
		if Store.is_person(result):
			person = str(result.error)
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
	var call_ctx:Dictionary = review.get("_call",{})
	var kept = []
	var owed = review.get("owed",[]).duplicate() if game else []
	var notes = []
	var warnings = PackedStringArray()
	var follow = ""
	var lookup_follow = ("\n" + str(review.lookup_prompt)) if review.get("lookup_prompt") is String and not review.lookup_prompt.is_empty() else ""
	var same = ""
	var proposal = ""
	var streak = int(review.get("streak",0))
	var lookup_state:Dictionary = review.get("lookup_state") if review.get("lookup_state") is Dictionary else Lookup.new_state()
	for stale_key in ["proposal","stopped","feedback","next","missing","notes","world","streak","look","visual_error","find","read","lookup_prompt"]:
		review.erase(stale_key)
	var images:Array = review.get("images",[]) if review.get("images") is Array else []
	var draft = w if review.has("preview") else w.duplicate(true)
	var reported = review.get("reported") if review.get("reported") is Dictionary else {}
	if not review.has("reported") and not review.has("preview"):
		var base_play = Playable.world(draft)
		for item in Playable.ignored(draft,base_play) + _script_issues(base_play):
			reported[item.key + "\n" + item.message] = true
	review.calls = 0
	while true:
		review.calls+=1
		review.erase("find")
		review.erase("read")
		var turn_query = query + lookup_follow + follow
		var reply = await model._ask_call(cfg,id,turn_query,images,call_ctx) if not call_ctx.is_empty() else (await model._ask_images(cfg,id,turn_query,images) if not images.is_empty() else await model._ask(cfg,id,turn_query))
		if _cancelled(model,call_ctx): reply = {"error":"Cancelled."}
		var asked = _asked(reply.get("raw"))
		if asked: reply = asked
		if reply.has("error") and not reply.has("partial"):
			if not _cancelled(model,call_ctx) and Store.is_retryable(reply):
				_note_rate_limit(reply,call_ctx)
				streak += 1
				var why = str(reply.error)
				if why not in notes: notes.append(why)
				if not await wait_retry(model,retry_delay(streak),why,call_ctx):
					review.stopped = "Cancelled."
					if not kept: return _with_notes({"error":review.stopped},notes,review)
					notes.append("Cancelled. Grove kept the completed edits.")
					break
				continue
			if not images.is_empty() and not _cancelled(model,call_ctx):
				# An image that is refused or fails to send never fails the run.
				review.visual_error = str(reply.error)
				break
			review.stopped = str(reply.error)
			if not kept: return _with_notes(reply,notes,review)
			notes.append(review.stopped)
			break
		var issues = []
		var person = ""
		var decoded = _decode(reply,game,review,issues)
		if decoded: decoded.doc = model._envelope(decoded.doc,role)
		if decoded and not game:
			for part in review.missing: notes.append(UNBUILT+part)
		var before = kept.size()
		var asked_json = _json_question(decoded.full) if decoded else ""
		if asked_json: person = str(question(asked_json).error)
		# Compile related commands together so "it" can refer to a record
		# created earlier in the reply. On error, check each command in turn.
		var inputs = [decoded] if decoded and not asked_json else []
		while inputs:
			var entry = inputs.pop_front()
			var plan = compile.call(entry.doc,draft)
			if role=="structures" and plan.has("error") and entry.doc.size()==1 and entry.doc.get("commands") is Array and entry.doc.commands.size()>1:
				for command in entry.doc.commands:
					inputs.append({"doc":{"commands":[command]},"raw":command})
				continue
			if Store.is_person(plan):
				person = str(plan.error)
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
					if result.get("unchanged",false):
						if not kept:
							same = str(result.error)
							continue
						result = {}
				elif not issue:
					result = Store.check_edit(draft,op,i+1)
					if not result: result = Store.apply_edit(draft,op,i+1)
				if Store.is_person(result):
					person = str(result.error)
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
			var checked = await _isolate(model,w,kept,fresh,issues,call_ctx)
			draft = checked.draft
			if checked.person: person = checked.person
		# Report anything the play copy ignores, changes or draws as a cube once,
		# plus any script runtime error on start or first tick.
		if kept.size()>before and not review.has("preview") and not person and not _cancelled(model,call_ctx):
			var play = Playable.world(draft)
			for item in Playable.ignored(draft,play) + _script_issues(play):
				var sig = item.key + "\n" + item.message
				if reported.has(sig): continue
				reported[sig] = true
				issues.append(problem(item.record,item.message))
		if person:
			review.stopped = person
			if not kept: return _with_notes(Store.person_issue(person),notes,review)
			for issue in issues: notes.append(issue.message)
			notes.append(person)
			break
		var has_lookup = review.has("find") or review.has("read")
		if has_lookup:
			for issue in issues:
				if issue not in owed: owed.append(issue)
		else: owed = issues
		if game: review.owed = owed
		if issues: feedback(model,issues,kept,notes,call_ctx)
		follow = outstanding(owed,kept) if issues or has_lookup else ""
		if issues:
			if kept.size()>before:
				streak = 0
			elif not has_lookup:
				streak += 1
				var empty_drop = reply.has("partial") and str(reply.partial).strip_edges().is_empty() and Store.is_retryable(reply)
				var wait_s = retry_delay(streak if empty_drop else streak - 1)
				var wait_why = str(reply.error) if reply.has("error") else ("%d replies in a row brought no usable edits." % streak)
				if not await wait_retry(model,wait_s,wait_why,call_ctx):
					review.stopped = "Cancelled."
					if not kept: return _with_notes({"error":review.stopped},notes,review)
					notes.append("Cancelled. Grove kept the completed edits.")
					break
			if game:
				review.feedback = follow
				review.streak = streak
				break
			if kept.size()>before and not has_lookup:
				await model.get_tree().process_frame
		if _cancelled(model,call_ctx):
			review.stopped = "Cancelled."
			if not kept: return _with_notes({"error":review.stopped},notes,review)
			notes.append("Cancelled. Grove kept the completed edits.")
			break
		if has_lookup and not game:
			var ans = Lookup.apply_turn(lookup_state,draft,review.get("find"),review.get("read"),kept.size()>before,review.fetch.bind(kept) if review.has("fetch") else Callable())
			review.lookup_state = lookup_state
			if review.has("look") and owed.is_empty():
				review.lookup_prompt = ans.prompt
				break
			lookup_follow = "\n" + ans.prompt
			if ans.repeated:
				streak += 1
				if not await wait_retry(model,retry_delay(streak - 1),"Repeated the same lookup with no changes.",call_ctx):
					review.stopped = "Cancelled."
					if not kept: return _with_notes({"error":review.stopped},notes,review)
					notes.append("Cancelled. Grove kept the completed edits.")
					break
			else:
				streak = 0
				await model.get_tree().process_frame
			continue
		if not issues:
			if kept.size()>before: streak = 0
			elif game and not review.get("look") and not has_lookup and review.get("next") is String and review.next.strip_edges():
				streak += 1
				if not await wait_retry(model,retry_delay(streak - 1),"%d replies in a row brought no usable edits." % streak,call_ctx):
					review.stopped = "Cancelled."
					return _with_notes({"error":review.stopped},notes,review)
			if before==0 and reply.has("raw"): proposal = reply.raw
			break
	if same and not kept: return _with_notes({"error":same},notes,review)
	if kept: review.proposal = proposal if proposal else JSON.stringify({"ops":kept},"",true,true)
	review.notes = notes
	review.streak = streak
	if game: review.world = draft
	var output = {"ops":kept}
	if warnings: output.room_warnings = warnings
	return output
