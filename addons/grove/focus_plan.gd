@tool
extends RefCounted
## Preview a single object, character or enemy against an indexed revision. Only the changed
## record crosses the publication boundary. Never serialize this context.
const English = preload("res://addons/grove/english.gd")
const Brief = preload("res://addons/grove/brief.gd")
const Graph = preload("res://addons/grove/graph.gd")
const Store = preload("res://addons/grove/workspace.gd")
const PLACED = ["props","actors","enemies"]

static func split_ref(id:String) -> Dictionary:
	if id.is_empty(): return {"table":"","id":""}
	if "." in id:
		var table = id.get_slice(".",0)
		var key = id.get_slice(".",1)
		if id.count(".") != 1 or table not in PLACED or not Graph.is_id(key):
			return {"error":"Use a complete ID after props., actors. or enemies."}
		return {"table":table,"id":key}
	return {"table":"props","id":id}

static func ref_key(table:String, id:String) -> String:
	return id if table == "props" else (table + "." + id)

static func context(lens, id:String) -> Dictionary:
	var ref = split_ref(id)
	if ref.has("error"): return ref
	if lens == null or not lens.world.has("props") or not lens.revision:
		return {"error":"Open a partitioned world first."}
	# The global tables and routing records are immutable. Replace exactly
	# one entry in a private shallow copy with its complete, editable record.
	var w:Dictionary = lens.world.duplicate()
	var focus = {}
	if ref.id:
		var table:String = ref.table
		var key:String = ref.id
		if table == "props":
			w.props = w.props.duplicate()
			if not w.props.has(key):
				return {"error":"Select an existing object before editing it."}
			var result:Dictionary = lens.fetch(key)
			if result.has("error"): return result
			w.props[key] = result.record
		else:
			var issue:String = lens.check_revision()
			if issue: return {"error":issue}
			if not w.get(table,{}).has(key):
				return {"error":"Select an existing record before editing it."}
			w[table] = w[table].duplicate()
			w[table][key] = w[table][key].duplicate(true)
		focus = {"table":table,"id":key}
	else:
		var issue:String = lens.check_revision()
		if issue: return {"error":issue}
	return {"world":w,"focus":focus,"revision":lens.revision,"lens":lens}

static func full_record(table:String, id:String, kept:Array, ctx:Dictionary) -> Dictionary:
	if kept:
		var edits:Dictionary = _preview(ctx,{"ops":kept}).get("edits",{})
		var key = ref_key(table,id)
		if edits.has(key): return {"record":edits[key]}
	if table!="props" or not ctx.world.props.has(id): return {"record":ctx.world.get(table,{}).get(id)}
	return ctx.lens.fetch(id)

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
	var sel_table:String = ctx.focus.get("table","")
	var sel_id:String = ctx.focus.get("id","")
	if plan.has("error"): return {"error":str(plan.error)}
	if plan.size()!=1 or not plan.get("ops") is Array or plan.ops.is_empty():
		return {"error":"Use edits on a single placed record."}
	var world:Dictionary = ctx.world
	var target_table = ""
	var target = ""
	var prior = null
	var next = null
	for i in plan.ops.size():
		var op = plan.ops[i]
		if not op is Dictionary or op.get("table") not in PLACED or op.get("op") not in ["put","patch","remove"]:
			return {"error":"Focused editing changes one placed record (object, character or enemy). Use full editing for project settings or other kinds of records."}
		if not op.get("id") is String or not Graph.is_id(op.id):
			return {"error":"Use a valid record ID."}
		if i==0:
			target_table = op.table
			target = op.id
			if op.op=="put":
				if world.get(target_table,{}).has(target):
					return {"error":"That record already exists. Focus on %s.%s to change it." % [target_table,target]}
			else:
				if sel_table!=target_table or sel_id!=target:
					return {"error":"Focus on %s.%s before changing it." % [target_table,target]}
				prior = world[target_table][target]
				next = prior.duplicate(true)
		if op.table!=target_table or op.id!=target:
			return {"error":"Change one %s per proposal. Preview the other separately." % ("object" if target_table=="props" else "record")}
		if op.op=="remove":
			if op.size()!=3 or plan.ops.size()!=1:
				return {"error":"Delete the selected record in a separate proposal."}
			next = null
			continue
		if op.size()!=4 or not op.get("value") is Dictionary:
			return {"error":"Each edit needs a value and no extra operation fields."}
		if op.op=="put":
			if i!=0: return {"error":"Create the new record once, then patch it."}
			next = op.value.duplicate(true)
		else:
			var blocked=Store.design_change(next,op.value)
			if blocked:return Store.person_issue(blocked)
			if target_table=="props" and Store.RoomGroup.children(world,target,op.value):
				return {"error":"Switch to full editing to move a room with its contents."}
			Store.merge_record(next,target_table,op.value)
	if next==prior: return {"error":"This record already matches the request.","unchanged":true}
	# Every other record was checked when the page index opened.
	var checked=Store.blank()
	if next!=null: checked[target_table][target]=next
	var issues=Graph.errors(checked)
	if issues: return {"error":"\n".join(issues)}
	var before={target_table:{target:prior} if prior!=null else {}}
	var after={target_table:{target:next} if next!=null else {}}
	var diff=Store.compare(before,after)
	if not diff: return {"error":"No fields changed.","unchanged":true}
	var key = ref_key(target_table,target)
	return {"edits":{key:next},"diff":diff,"selected":key if next!=null else "","revision":ctx.revision}
