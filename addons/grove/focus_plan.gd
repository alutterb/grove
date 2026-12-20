@tool
extends RefCounted
## Preview a single object against an indexed revision. Only the changed
## record crosses the publication boundary. Never serialize this context.
const English = preload("res://addons/grove/english.gd")
const Brief = preload("res://addons/grove/brief.gd")
const Graph = preload("res://addons/grove/graph.gd")
const Store = preload("res://addons/grove/workspace.gd")
const LIMIT = 256

static func context(lens, id:String) -> Dictionary:
	if id.begins_with("props."):
		id = id.trim_prefix("props.")
		if not Graph.is_id(id): return {"error":"Use the complete object ID after props."}
	if lens == null or not lens.world.has("props") or not lens.revision:
		return {"error":"Open a partitioned world first."}
	# The global tables and routing records are immutable. Replace exactly
	# one entry in a private shallow copy with its complete, editable record.
	var w:Dictionary = lens.world.duplicate()
	w.props = w.props.duplicate()
	var focus = {}
	if id:
		if not w.props.has(id):
			return {"error":"Select an existing object before editing it."}
		var result:Dictionary = lens.fetch(id)
		if result.has("error"): return result
		w.props[id] = result.record
		focus = {"table":"props","id":id}
	else:
		var issue:String = lens.check_revision()
		if issue: return {"error":issue}
	return {"world":w,"focus":focus,"revision":lens.revision,"lens":lens}

static func english(lens, id:String, text:String) -> Dictionary:
	if text.length() > 131072:
		return {"error":"Split this request into smaller batches."}
	var ctx = context(lens,id)
	if ctx.has("error"): return ctx
	var lines = "\n".join(Brief._parts(text))
	var plan = English.plan(lines,ctx.world,ctx.focus.merged({"single_object":true}))
	return _preview(ctx,plan)

## Call after Model.request, which enforces role permissions. The caller
## must also reject a changed selection or revision after awaiting a model.
static func propose(lens, id:String, plan:Dictionary) -> Dictionary:
	if plan.has("error"): return {"error":str(plan.error)}
	var ctx = context(lens,id)
	if ctx.has("error"): return ctx
	return _preview(ctx,plan)

static func _preview(ctx:Dictionary, plan:Dictionary) -> Dictionary:
	var id:String = ctx.focus.get("id","")
	if plan.has("error"): return {"error":str(plan.error)}
	if plan.size()!=1 or not plan.get("ops") is Array or plan.ops.is_empty() or plan.ops.size()>LIMIT:
		return {"error":"Use 1–256 edits on a single object."}
	var world:Dictionary = ctx.world
	var target = ""
	var prior = null
	var next = null
	for i in plan.ops.size():
		var op = plan.ops[i]
		if not op is Dictionary or op.get("table")!="props" or op.get("op") not in ["put","patch","remove"]:
			return {"error":"Focused editing changes one object. Use full editing for project settings or other kinds of records."}
		if not op.get("id") is String or not Graph.is_id(op.id):
			return {"error":"Use a valid object ID."}
		if i==0:
			target = op.id
			if op.op=="put":
				if world.props.has(target):
					return {"error":"That object already exists. Focus on props."+target+" to change it."}
			else:
				if id!=target:
					return {"error":"Focus on props."+target+" before changing it."}
				prior = world.props[id]
				next = prior.duplicate(true)
		if op.id!=target:
			return {"error":"Change one object per proposal. Preview the other object separately."}
		if op.op=="remove":
			if op.size()!=3 or plan.ops.size()!=1:
				return {"error":"Delete the selected object in a separate proposal."}
			next = null
			continue
		if op.size()!=4 or not op.get("value") is Dictionary or op.value.is_empty():
			return {"error":"Each object edit needs a nonempty value and no extra operation fields."}
		if op.op=="put":
			if i!=0: return {"error":"Create the new object once, then patch it."}
			next = op.value.duplicate(true)
		else:
			var blocked=Store.design_change(next,op.value)
			if blocked:return {"error":blocked}
			if Store.RoomGroup.children(world,target,op.value):
				return {"error":"Switch to full editing to move a room with its contents."}
			Store.merge_record(next,"props",op.value)
	if next==prior: return {"error":"This object already matches the request."}
	# Validate incoming references as well as the new record, without
	# repacking any routing records as if they were the real payload.
	if next==null: world.props.erase(target)
	else: world.props[target]=next
	var issues=Graph.errors(world)
	if issues: return {"error":"\n".join(issues)}
	var issue=Store.Limits.focused(ctx.lens,target,next)
	if issue: return {"error":issue}
	var before={"props":{target:prior} if prior!=null else {}}
	var after={"props":{target:next} if next!=null else {}}
	var diff=Store.compare(before,after)
	if not diff: return {"error":"No fields changed."}
	return {"edits":{target:next},"diff":diff,"selected":target if next!=null else "","revision":ctx.revision}
