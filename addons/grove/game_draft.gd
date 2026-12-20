@tool
extends "res://addons/grove/brief.gd"
## A one-prompt game. The general model builds it with Grove's own records,
## over as many replies as it needs. Each reply sees the game built so far.
const Placement = preload("res://addons/grove/scene_placement.gd")
const Settings = preload("res://runtime/settings.gd")
# About 1,500 output tokens: inside the GGUF bridge's 1,840-token and
# Ollama's 4,096-token budgets, and short enough to stream well within the
# ChatGPT and bridge deadlines.
const REPLY_OPS = 25
# A model that never finishes must not keep a paid request loop running.
const MAX_REPLIES = 24
const GAME = """Build the whole game the request describes with these records. It replaces any current game, so set the title and theme, and use or rename zone main as the start. Work over as many replies as you need. Return at most %d operations in each reply. Every reference must exist by the end of each reply, so create zones and dialogue before the records that use them.
Beside ops, add "next" with a short note to yourself about what is still to build. The next reply sees the game so far and that note. Leave out next in the reply that finishes the game.
If the request asks for something these records cannot express, add "missing" with a list naming each part and what Grove lacks for it.
You may leave out pos on actors, props and enemies. Grove then places them in a free spot.
"""
const OBJECTS = ["actors","props","enemies"]

var missing = []

static func prepare(text:String,model,model_id:String,notify:=Callable()) -> Dictionary:
	if text.strip_edges().is_empty() or text.length()>16000:
		return {"error":"Describe the game in 1 to 16,000 characters."}
	var cfg = Model._config("general")
	if cfg.has("error"): return cfg
	var work = new()
	work._start(Store.blank(),{})
	var note = ""
	var replies = 0
	while replies<MAX_REPLIES:
		if notify.is_valid():
			notify.call("Building the game · reply %d · %d edits so far"%[replies+1,work.operations.size()])
		var rules = GAME%REPLY_OPS+"Game so far: "+_index(work.draft)+"\n"
		if note: rules+="Your note on what is left: "+note+"\n"
		var reply = await model.request_game(Model._full(text,work.draft,{"game":rules},"general",cfg),model_id)
		var doc = {}
		var issue = str(reply.error) if reply.has("error") else ""
		if not issue:
			var raw = reply.raw if reply.get("raw") is String else ""
			doc = Store.parse(raw)
			issue = work._take(doc,raw)
		if issue:
			if not replies: return {"error":issue}
			work.repairs.append("Grove stopped after reply %d. Reply %d failed: %s"%[replies,replies+1,issue])
			break
		replies+=1
		note = doc.next.strip_edges().left(2000) if doc.get("next") is String else ""
		if not note: break
		if replies==MAX_REPLIES:
			work.repairs.append("Grove stopped after %d replies. The model still planned: %s"%[replies,note])
	return work._game(replies)

# Every record by ID and name, so a later reply can extend and link the game.
static func _index(w:Dictionary) -> String:
	var rows = []
	for table in Model.TABLES:
		for id in w.get(table,{}):
			var record = w[table][id]
			var row = [table,id,str(record.get("name",record.get("text",""))).left(60)]
			if record.has("zone"): row.append_array([record.zone,record.get("pos",[])])
			rows.append(row)
	var project = {}
	for key in ["title","theme","start","spawn","modules","builds"]:
		if w.has(key): project[key]=w[key]
	return JSON.stringify({"project":project,"records":rows})

func _take(doc:Dictionary,raw:String) -> String:
	if not doc.get("ops") is Array or doc.ops.is_empty():
		return "The model replied “%s” instead of game edits."%raw.strip_edges().left(400)
	var plan = {"ops":doc.ops}
	var denied = Model.authorize(plan,"general")
	if denied: return denied
	# Check the reply with a stand-in position, then place the new objects
	# that had none or that overlap another object.
	var unplaced = []
	var later = {}
	for op in plan.ops:
		if op.op!="put" or op.table not in OBJECTS: continue
		later[op.table+"."+op.id] = true
		if not op.value.has("pos"):
			op.value.pos = [0,0]
			unplaced.append(op.table+"."+op.id)
	var checked = Store.apply(draft,plan)
	if checked.has("error"): return checked.error
	var world = checked.world
	var moved = []
	for op in plan.ops:
		if op.op!="put" or op.table not in OBJECTS or not world[op.table].has(op.id): continue
		# An object moves for those before it, never for the ones after it.
		later.erase(op.table+"."+op.id)
		if op.table+"."+op.id not in unplaced and not _overlaps(world,op.table,op.id,later): continue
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
	if doc.get("missing") is Array:
		for part in doc.missing.slice(0,12):
			if part is String and part.strip_edges() and part.strip_edges().left(300) not in missing:
				missing.append(part.strip_edges().left(300))
	# Replay the placed reply so the game always equals its operations.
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
	var output = Store.apply(source,{"ops":operations})
	if output.has("error"): return output
	if output.world!=draft: return {"error":"The combined replies diverged from the checked game."}
	return {"plan":{"ops":operations},"world":draft,"tasks":logbook,"repairs":repairs,
		"routes":report.paths,"visited":report.visited,"game":{"replies":replies,"missing":missing}}
