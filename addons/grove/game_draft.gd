@tool
extends "res://addons/grove/brief.gd"
## A prompt the general model builds with Grove's own records, over as many
## replies as it needs: a whole new game or a larger edit to the current one.
## Each reply sees the project with the changes so far.
const Placement = preload("res://addons/grove/scene_placement.gd")
const Settings = preload("res://runtime/settings.gd")
const LiveStream = preload("res://addons/grove/live_stream.gd")
# ChatGPT ended whole-game replies mid-answer after up to 15 minutes, so a new
# game comes in smaller replies. Grove still accepts a reply of any size.
const GAME = """Build the whole game the request describes with these records. It replaces any current game, so set the title and theme, and use or rename zone main as the start.
Build it over several replies of about 100 ops each, and continue with next until the game is complete. The game can be as large as the request needs.
"""
const CONTINUE = """Use as many replies as you need. To continue, add "next" beside ops with a note about what is still to build. The next reply sees the project with your changes so far and that note. Leave out next when the request is complete. Every reference must exist by the end of each reply, so create zones and dialogue before the records that use them.
If the request asks for behavior these records cannot express, write a script for it when your permissions include scripts. Add "missing" beside ops with a list naming each part you still cannot build and what Grove lacks for it.
You may leave out pos on new actors, props and enemies. Grove then places them in a free spot.
"""
const OBJECTS = ["actors","props","enemies"]

var missing = []
# A new game starts empty, so Grove also moves objects that overlap.
var fresh = false

# Project -> Draft game from prompt...: a new game that replaces the current one.
static func prepare(text:String,model,model_id:String,notify:=Callable(),cancelled:=Callable()) -> Dictionary:
	var work = new()
	work._start(Store.blank(),{})
	work.fresh = true
	var replies = await work._replies(text,model,model_id,GAME+CONTINUE,{},notify,cancelled)
	if replies is String: return {"error":replies}
	return work._game(replies)

# The prompt box: the general model adds to the current game. A short edit
# takes one reply; a larger request continues over more.
static func extend(text:String,base:Dictionary,focus:Dictionary,model,model_id:String,request:Dictionary,cancelled:=Callable(),notify:=Callable()) -> Dictionary:
	var work = new()
	work.source = base
	work.draft = base
	work.active = focus
	var replies = await work._replies(text,model,model_id,CONTINUE,request,notify,cancelled)
	if replies is String: return {"error":replies}
	var notes = work.repairs.duplicate()
	for part in work.missing: notes.append("Not built, Grove cannot express it: "+part)
	return {"plan":{"ops":work.operations},"world":work.draft,"replies":replies,"notes":notes}

# Ask until the model sends no note or Cancel is pressed. Returns the number
# of replies kept, or the first reply's error. A later failure or Cancel keeps
# the replies before it.
func _replies(text:String,model,model_id:String,rules:String,request:Dictionary,notify:=Callable(),cancelled:=Callable()):
	var note = ""
	var replies = 0
	# Edits kept from the last reply when ChatGPT ended it early.
	var cut = 0
	while true:
		# The prompt box keeps its plain waiting label until a reply asks to continue.
		if notify.is_valid() and (fresh or replies>0):
			notify.call("Building the game · reply %d · %d edits so far"%[replies+1,operations.size()])
		if replies:
			# Give Cancel a frame between committing a reply and sending another.
			await model.get_tree().process_frame
		if cancelled.is_valid() and cancelled.call():
			if not replies: return "Cancelled."
			repairs.append("Cancelled after reply %d. Grove kept the completed replies."%replies)
			break
		var progress = rules
		if operations: progress+="Records your replies added or changed so far: "+_added()+"\n"
		if note: progress+="Your note on what is left: "+note+"\n"
		if cut: progress+="Your last reply was cut off. Grove kept its first %d edits. Continue from there.\n"%cut
		# Only the first reply can be revised, so only it records the proposal.
		var review = request if not replies else {}
		var plan = await model.request(text,draft,active.merged({"game":progress}),"general",model_id,review)
		if cancelled.is_valid() and cancelled.call():
			if not replies: return "Cancelled."
			repairs.append("Cancelled during reply %d. Grove kept the replies before it."%(replies+1))
			break
		var issue = str(plan.error) if plan.has("error") else _take(plan,review)
		# ChatGPT can end a long reply early. A new game keeps the edits that
		# reply finished and continues, so each reply adds work.
		cut = _finished(plan.partial) if issue and fresh and plan.get("partial") is String else 0
		if cut:
			replies+=1
			repairs.append("ChatGPT ended reply %d before it finished. Grove kept %d finished edits and continued."%[replies,cut])
			continue
		if issue:
			if not replies: return issue
			repairs.append("Grove stopped after reply %d. Reply %d failed: %s"%[replies,replies+1,issue])
			break
		replies+=1
		note = review.next.strip_edges() if review.get("next") is String else ""
		if not note: break
	return replies

# Keep the edits a cut reply finished, dropping any at the end that fail the
# checks, such as a reference to a record the cut left out. Returns the count.
func _finished(partial:String) -> int:
	var parsed = LiveStream.scan_partial(partial)
	if not parsed.has("complete"): return 0
	var ops = parsed.doc.ops.slice(0,parsed.complete)
	if Model.authorize({"ops":ops},"general"): return 0
	# _take sets stand-in positions, so each try gets its own copy.
	while ops and _take({"ops":ops.duplicate(true)},{}): ops.pop_back()
	return ops.size()

# Index each live record touched by earlier replies once.
func _added() -> String:
	var rows = {}
	for op in operations:
		if op.op=="project" or not draft[op.table].has(op.id): continue
		var record = draft[op.table][op.id]
		var row = [op.table,op.id,record.get("name",record.get("text",""))]
		if record.has("zone"): row.append_array([record.zone,record.get("pos",[])])
		rows[op.table+"."+op.id] = row
	return JSON.stringify(rows.values())

# Place, check and keep one authorized reply.
func _take(plan:Dictionary,review:Dictionary) -> String:
	# Check the reply with a stand-in position, then place the new objects
	# that had none or that overlap another object.
	var unplaced = {}
	var later = {}
	for op in plan.ops:
		if op.op!="put" or op.table not in OBJECTS: continue
		later[op.table+"."+op.id] = true
		if not op.value.has("pos"):
			op.value.pos = [0,0]
			unplaced[op.table+"."+op.id] = true
	var checked = Store.apply(draft,plan)
	if checked.has("error"): return checked.error
	var world = checked.world
	var moved = []
	for op in plan.ops:
		if op.op!="put" or op.table not in OBJECTS or not world[op.table].has(op.id): continue
		# An object moves for those before it, never for the ones after it.
		later.erase(op.table+"."+op.id)
		if op.table+"."+op.id not in unplaced and not (fresh and _overlaps(world,op.table,op.id,later)): continue
		var record = world[op.table][op.id]
		world[op.table].erase(op.id)
		var spot = Placement.free_spot(world,record.zone,Vector2(record.pos[0],record.pos[1]),Settings.extent(world))
		world[op.table][op.id] = record
		if spot==Vector2.INF:
			repairs.append("No free spot for %s. Grove left it where it was."%record.name)
			continue
		record.pos = [spot.x,spot.y]
		op.value.pos = [spot.x,spot.y]
		moved.append(record.name)
	if moved:
		var names = ", ".join(moved.slice(0,8))+(" and %d more"%(moved.size()-8) if moved.size()>8 else "")
		repairs.append("Grove placed objects that had no position or overlapped another: "+names+".")
	if review.get("missing") is Array:
		for part in review.missing:
			if part is String and part.strip_edges() and part.strip_edges() not in missing:
				missing.append(part.strip_edges())
	# Replay a reply with moved objects so the game always equals its operations.
	if moved:
		checked = Store.apply(draft,plan)
		if checked.has("error"): return checked.error
	operations.append_array(plan.ops)
	draft = checked.world
	_note("general","Reply %d"%(logbook.size()+1),plan.ops.size())
	return ""

# Rooms, buildings and furnishings overlap other objects on purpose.
static func _structural(record:Dictionary) -> bool:
	return record.has("level") or record.has("building") or record.has("room_id")

static func _footprint(table:String,record:Dictionary):
	if table=="props": return Placement._bounds(record)
	return Placement._bounds({"kind":"box","pos":record.pos,"elevation":record.get("elevation",0.0)})

static func _overlaps(world:Dictionary,table:String,id:String,later:Dictionary) -> bool:
	var record = world[table][id]
	if _structural(record): return false
	var box = _footprint(table,record)
	for other_table in OBJECTS:
		for other_id in world[other_table]:
			var other = world[other_table][other_id]
			if (other_id==id and other_table==table) or later.has(other_table+"."+other_id): continue
			if other.zone!=record.zone or _structural(other): continue
			var near = _footprint(other_table,other)
			if box.low>=near.high or near.low>=box.high: continue
			if Placement._overlap(box,near): return true
	return false

func _game(replies:int) -> Dictionary:
	var report = Explorer.explore(draft)
	if report.truncated:
		repairs.append("Check routes reached its search limit, so some goals are untested. Run Check routes after applying.")
	else:
		var unreachable = _missing(report)
		if unreachable: repairs.append("Check routes found no way to reach "+", ".join(unreachable)+".")
	var replay = Store.apply(source,{"ops":operations})
	if replay.has("error"): return replay
	if replay.world!=draft: return {"error":"The combined replies diverged from the checked game."}
	return {"plan":{"ops":operations},"world":draft,"tasks":logbook,"repairs":repairs,
		"routes":report.paths,"visited":report.visited,"game":{"replies":replies,"missing":missing}}
