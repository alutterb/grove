@tool
extends "res://addons/grove/brief.gd"
## A prompt the general model builds with Grove's own records, over as many
## replies as it needs: a whole new game or a larger edit to the current one.
## Each reply sees the project with the changes so far.
const Settings = preload("res://runtime/settings.gd")
const Eyes = preload("res://addons/grove/model_eyes.gd")
const Lookup = preload("res://addons/grove/world_lookup.gd")
const DraftStore = preload("res://addons/grove/draft_store.gd")
# ChatGPT ended whole-game replies mid-answer after up to 15 minutes, so a new
# game comes in smaller replies. Grove still accepts a reply of any size.
const GAME = """Build the whole game the request describes with these records. It replaces any current game, so set the title and theme, and use or rename zone main as the start.
Build it over several replies of about 100 ops each, and continue with next until the game is complete. The game can be as large as the request needs.
"""
const CONTINUE = """Use as many replies as you need. To continue, add "next" beside ops with a note about what is still to build. The next reply sees the project with your changes so far and that note. Leave out next when the request is complete.
When your permissions include scripts, you can choose any game behavior and write a script for it. Add "missing" beside ops with a list naming each part you still cannot build and what Grove lacks for it.
You may leave out pos on new actors, props and enemies. Grove then places them in a free spot.
"""
const OBJECTS = ["actors","props","enemies"]

var missing = []
var fresh = false
var continued = false
var visual_review = {}
var draft_path = ""
var base_revision = ""
var draft_id = Crypto.new().generate_random_bytes(16).hex_encode()
var revising = false
var owed = []

# Project -> Draft game from prompt...: a new game that replaces the current one.
static func prepare(text:String,model,model_id:String,notify:=Callable(),cancelled:=Callable(),live_preview:=Callable(),save_path:String="",revision:String="") -> Dictionary:
	var work = new()
	work._start(Store.blank(),{})
	work.fresh = true
	work.draft_path = save_path
	work.base_revision = revision
	var replies = await work._replies(text,model,model_id,GAME+CONTINUE,{},notify,cancelled,live_preview)
	if replies is String: return {"error":replies}
	if not work.operations: return {"plan":{"ops":[]},"notes":work._notes(),"visual_review":work.visual_review}
	return work._game(replies)

# The prompt box: the general model adds to the current game. A short edit
# takes one reply; a larger request continues over more.
static func extend(text:String,base:Dictionary,focus:Dictionary,model,model_id:String,request:Dictionary,cancelled:=Callable(),notify:=Callable(),live_preview:=Callable(),save_path:String="",revision:String="") -> Dictionary:
	var work = new()
	work.source = base
	work.draft = base
	work.active = focus
	work.draft_path = save_path
	work.base_revision = revision
	work.revising = request.has("proposal")
	work.draft_id = request.get("draft_id",work.draft_id)
	var replies = await work._replies(text,model,model_id,CONTINUE,request,notify,cancelled,live_preview)
	if replies is String: return {"error":replies}
	# Revise starts from the combined edits in the preview.
	if work.operations and not work.continued:
		request.proposal = JSON.stringify({"ops":work.operations},"",true,true)
		request.draft_id = work.draft_id
	return {"plan":{"ops":work.operations},"world":work.draft,"continued":work.continued,"notes":work._notes(),"visual_review":work.visual_review,"draft_id":work.draft_id}

# Resume a saved draft written by an earlier build session.
static func resume(saved:Dictionary,base:Dictionary,model,model_id:String,request:Dictionary,notify:=Callable(),cancelled:=Callable(),live_preview:=Callable(),save_path:String="") -> Dictionary:
	var work = new()
	work.fresh = str(saved.get("kind","")) == "new"
	var start_world = Store.parse(Store.encode(Store.blank())) if work.fresh else base
	work._start(start_world, saved.get("active",{}).duplicate(true))
	work.draft = saved.draft.duplicate(true)
	work.operations = saved.get("operations",[]).duplicate(true)
	work.repairs = saved.get("repairs",[]).duplicate(true)
	work.missing = saved.get("missing",[]).duplicate(true)
	work.logbook = saved.get("logbook",[]).duplicate(true)
	work.base_revision = str(saved.get("base_revision",""))
	work.draft_id = str(saved.id)
	work.owed = saved.get("owed",[]).duplicate(true)
	work.draft_path = save_path
	var prior_replies = int(saved.get("replies",0))
	work.continued = prior_replies > 0
	var lookup_state = Lookup.new_state()
	for item in saved.get("lookup_reads",[]):
		if item is Dictionary and item.get("ref") is String:
			lookup_state.reads.append({"ref":item.ref,"offset":int(item.get("offset",0))})
	for item in saved.get("lookup_finds",[]):
		if item is Dictionary and item.get("key") is String and item.get("query") is Dictionary and item.get("result") is Dictionary:
			lookup_state.finds.append(item)
	var lookup_text = ""
	if saved.has("pending_find") or saved.has("pending_read"):
		lookup_text = Lookup.apply_turn(lookup_state,work.draft,saved.get("pending_find"),saved.get("pending_read"),false).prompt
	else:
		lookup_text = Lookup.render(lookup_state,work.draft)
	var rules = (GAME + CONTINUE) if work.fresh else CONTINUE
	var replies = await work._replies(str(saved.get("prompt","")),model,model_id,rules,request,notify,cancelled,live_preview,prior_replies,str(saved.get("note","")),lookup_state,lookup_text)
	if replies is String: return {"error":replies}
	if work.fresh:
		if not work.operations: return {"plan":{"ops":[]},"notes":work._notes(),"visual_review":work.visual_review}
		return work._game(replies)
	if work.operations and not work.continued: request.proposal = JSON.stringify({"ops":work.operations},"",true,true)
	return {"plan":{"ops":work.operations},"world":work.draft,"continued":work.continued,"notes":work._notes(),"visual_review":work.visual_review,"draft_id":work.draft_id}

func _persist(text:String,note:String,replies:int,lookup_state:Dictionary,pending_find=null,pending_read=null) -> void:
	if draft_path.is_empty(): return
	if operations.is_empty() and revising: return
	if operations.is_empty() and note.is_empty():
		DraftStore.finish(draft_path,draft_id)
		return
	var err = DraftStore.save(draft_path,{
		"id":draft_id,
		"kind":"new" if fresh else "extend",
		"base_revision":base_revision,
		"prompt":text,
		"active":active,
		"draft":draft,
		"operations":operations,
		"note":note,
		"replies":replies,
		"repairs":repairs,
		"missing":missing,
		"logbook":logbook,
		"lookup_reads":lookup_state.reads,
		"lookup_finds":lookup_state.finds,
		"owed":owed,
		"pending_find":pending_find,
		"pending_read":pending_read
	})
	if err and err not in repairs: repairs.append(err)

func _finished() -> void:
	if operations and not fresh and Store.compare(source,draft).is_empty(): DraftStore.finish(draft_path,draft_id)

func _notes() -> Array:
	return repairs+missing.map(func(part): return Model.Feedback.UNBUILT+part)

func _fail_with_notes(message:String) -> String:
	var lines = [message]
	for line in repairs:
		if line not in lines: lines.append(line)
	return "\n".join(lines)

# Ask until the model sends no note and the picture review ends, or Cancel is
# pressed. Returns the number of replies kept, or the first reply's error. A
# later failure or Cancel keeps the replies before it.
func _replies(text:String,model,model_id:String,rules:String,request:Dictionary,notify:=Callable(),cancelled:=Callable(),live_preview:=Callable(),initial_replies:int=0,initial_note:String="",initial_lookup:Dictionary={},initial_lookup_text:String=""):
	var note = initial_note
	var replies = initial_replies
	var feedback = Model.Feedback.outstanding(owed,[]) if owed else ""
	var streak = 0
	var reported = {}
	var lookup_state:Dictionary = initial_lookup if not initial_lookup.is_empty() else Lookup.new_state()
	var lookup_text = initial_lookup_text
	var awaiting_lookup = not lookup_text.is_empty()
	var cfg = Model._config("general")
	var call_ctx:Dictionary = request.get("_call",{})
	var eyes = Eyes.new(model,draft,model_id,live_preview,notify,cancelled,call_ctx.get("on_visual",Callable()),call_ctx)
	eyes.revision_note = str(request.get("note",""))
	var play = Graph.Playable.world(draft)
	for item in Graph.Playable.ignored(draft,play) + Model.Feedback._script_issues(play): reported[item.key + "\n" + item.message] = true
	while true:
		# The prompt box keeps its plain waiting label until a reply asks to continue.
		if notify.is_valid():
			if not eyes.pending_images.is_empty():
				notify.call("Checking preview pictures · %d %s sent"%[eyes.total_pictures,"picture" if eyes.total_pictures==1 else "pictures"])
			elif awaiting_lookup:
				notify.call("Looking up records · reply %d · %d edits so far"%[replies+1,operations.size()] if fresh or replies>0 else "Looking up records...")
			elif fresh or replies>0:
				notify.call("Building the game · reply %d · %d edits so far"%[replies+1,operations.size()])
		if replies > initial_replies:
			# Give Cancel a frame between committing a reply and sending another.
			await model.get_tree().process_frame
		if cancelled.is_valid() and cancelled.call():
			if not operations: return _fail_with_notes("Cancelled.")
			repairs.append("Cancelled after reply %d. Grove kept the completed replies."%replies)
			break
		var progress = rules
		if operations: progress+="Records your replies added or changed so far: "+_added()+"\n"
		if note: progress+="Your note on what is left: "+note+"\n"
		if feedback:
			if operations and request.has("note"): progress+="Revision note: "+JSON.stringify(request.note)+"\n"
			progress+=feedback+"\n"
		var review = request.duplicate() if not operations else {}
		if not call_ctx.is_empty(): review._call = call_ctx
		review.streak = streak
		review.reported = reported
		review.owed = owed
		if not lookup_text.is_empty(): review.lookup_prompt = lookup_text
		eyes.attach_to_review(review)
		var before_reply = draft
		var expanded := fresh or continued or not note.is_empty()
		var plan = await model.request(text,draft,active.merged({"game":progress,"game_reply":replies if expanded else 0,"game_note":note}),"general",model_id,review)
		if cancelled.is_valid() and cancelled.call():
			if review.get("stopped") and plan.get("ops"):
				replies+=1
				if note: continued = true
				repairs.append_array(review.get("notes",[]))
				owed = review.owed
				_take(plan,review)
				eyes.record_ops(before_reply,draft,plan.ops)
				_persist(text,note,replies,lookup_state)
			elif not operations: return _fail_with_notes("Cancelled.")
			else: repairs.append("Cancelled during reply %d. Grove kept the replies before it."%(replies+1))
			break
		if review.has("visual_error"):
			eyes.handle_visual_error(str(review.visual_error))
			if note.is_empty() and feedback.is_empty() and not awaiting_lookup:
				_finished()
				break
			continue
		if plan.has("error"):
			if not operations: return _fail_with_notes(str(plan.error))
			repairs.append("Grove stopped after reply %d. %s"%[replies,plan.error])
			break
		replies+=1
		if note: continued = true
		repairs.append_array(review.get("notes",[]))
		owed = review.owed
		var has_lookup = review.has("find") or review.has("read")
		var reply_feedback = str(review.get("feedback",""))
		if reply_feedback or not has_lookup: feedback = reply_feedback
		for part in review.get("missing",[]):
			if part not in missing: missing.append(part)
		var had_ops = not plan.ops.is_empty()
		if had_ops:
			_take(plan,review)
			eyes.record_ops(before_reply,draft,plan.ops)
			streak = 0
		else:
			streak = int(review.get("streak",streak))
		if review.get("next") is String: note=review.next.strip_edges()
		elif not feedback and not review.get("unfinished"): note=""
		if has_lookup:
			var ans = Lookup.apply_turn(lookup_state,draft,review.get("find"),review.get("read"),had_ops)
			lookup_text = ans.prompt
			awaiting_lookup = true
			if ans.repeated:
				streak += 1
				if not await Model.Feedback.wait_retry(model,Model.Feedback.retry_delay(streak - 1),"Repeated the same lookup with no changes.",call_ctx):
					if operations: repairs.append("Cancelled after reply %d. Grove kept the completed replies."%replies)
					break
			else:
				streak = 0
		else:
			awaiting_lookup = false
			if had_ops and not lookup_state.reads.is_empty():
				lookup_text = Lookup.render(lookup_state,draft)
		_persist(text,note,replies,lookup_state,review.get("find") if has_lookup else null,review.get("read") if has_lookup else null)
		if review.get("stopped"): break
		if has_lookup:
			if review.has("look"):
				await eyes.after_reply(cfg,draft,had_ops,note if note else "lookup",reply_feedback,review.get("look"))
			continue
		var step = await eyes.after_reply(cfg,draft,had_ops,note,feedback,review.get("look"))
		if cancelled.is_valid() and cancelled.call():
			if operations: repairs.append("Cancelled during visual review. Grove kept the last good preview.")
			break
		if step.action == "done" and note.is_empty() and feedback.is_empty():
			_finished()
			break
	visual_review = eyes.summary()
	return replies

# Index each live record touched by earlier replies once, within a flat budget.
func _added() -> String:
	return Lookup.recent_changes(draft,operations)

# Place, check and keep one authorized reply.
func _take(plan:Dictionary,review:Dictionary):
	var moved = []
	var world = review.world
	for op in plan.ops:
		if op.op!="put" or op.table not in OBJECTS or not world[op.table].has(op.id): continue
		var record = world[op.table][op.id]
		if record.has("pos") or op.value.has("pos"): continue
		var spot = Placement.free_spot(world,str(record.get("zone",world.get("start","main"))),Vector2.ZERO,Settings.extent(world))
		if spot==Vector2.INF: spot=Vector2.ZERO
		record.pos = [spot.x,spot.y]
		op.value.pos = record.pos
		moved.append(str(record.get("name",op.id)))
	if moved:
		repairs.append("Grove filled in missing positions for "+", ".join(moved)+".")
	operations.append_array(plan.ops)
	draft = world
	_note("general","Reply %d"%(logbook.size()+1),plan.ops.size())

func _game(replies:int) -> Dictionary:
	var report = Explorer.explore(draft)
	if report.truncated:
		repairs.append("Check routes reached its search limit, so some goals are untested. Run Check routes after applying.")
	else:
		var unreachable = _missing(report)
		if unreachable: repairs.append("Check routes found no way to reach "+", ".join(unreachable)+".")
	var replay = Store.apply(source,{"ops":operations})
	if replay.has("error"): return replay
	if Store.encode(replay.world)!=Store.encode(draft): return {"error":"The combined replies diverged from the checked game."}
	return {"plan":{"ops":operations},"world":draft,"tasks":logbook,"repairs":repairs,
		"routes":report.paths,"visited":report.visited,"game":{"replies":replies,"missing":missing},"visual_review":visual_review,"draft_id":draft_id}
