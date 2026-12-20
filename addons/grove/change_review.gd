@tool
extends RefCounted
## Presentation only. Never apply a partial model reply to obtain a summary.
const FIELDS={"pos":"position","box_size":"box size","yaw":"rotation","room_id":"room","hp":"health","level":"structure"}

static func dimensions(spec:Dictionary)->String:
	var values=[spec.width,spec.depth,spec.rise].map(func(v):return String.num(v,2).trim_suffix(".0"))
	return "%s × %s m, %s m high"%values

static func detail(value:Variant)->String:
	if value is float:return "%.2f"%snappedf(value,0.01)
	if value is Array:
		var parts=[]
		for item in value:parts.append(detail(item))
		return ", ".join(parts)
	if value is Dictionary:
		var parts=[]
		for key in value:parts.append(str(key).capitalize()+" "+detail(value[key]))
		return " · ".join(parts)
	return str(value)

# A preview may come from an import, undo, or a multi-step plan. Reconstruct
# one operation per changed record from the final diff, including removals.
static func operations(diff:Array)->Array:
	var records={}
	for change in diff:
		var path=change.record
		if not records.has(path):
			if path=="World":
				records[path]={"op":"project","value":{}}
			else:
				records[path]={"op":"patch","table":path.get_slice(".",0),"id":path.get_slice(".",1),"value":{}}
		var op=records[path]
		match change.field:
			"Add":
				op.op="put"
				op.value=change.after
			"Remove":
				op.op="remove"
				op.erase("value")
			_:op.value[change.field]=change.after
	return records.values()

static func _name(record:Dictionary,id:String)->String:
	var label=record.get("name")
	return label if label is String and label else id.capitalize()

static func _edit(fields:Dictionary,original:String,label:String)->String:
	if fields.size()==1:
		var key=fields.keys()[0]
		var value=fields[key]
		match key:
			"title":
				if value is String:return "Name the game "+value
			"name":return "Rename %s to %s"%[original,label]
			"pos","box_size":
				if value is Array and value.all(func(n):return n is int or n is float):
					if key=="pos" and value.size()==2:
						return "Move %s to X %.2f m, Z %.2f m"%[label,value[0],value[1]]
					if key=="box_size" and value.size()==3:
						return "Resize %s to %.2f × %.2f × %.2f m"%[label,value[0],value[1],value[2]]
			"yaw":
				if value is int or value is float:return "Rotate %s to %s°"%[label,String.num(value,2).trim_suffix(".0")]
			"finish":
				if value is Dictionary and value.get("pattern") is String:
					return "Give %s a %s finish"%[label,value.pattern]
	var names=[]
	for key in fields:names.append(FIELDS.get(key,str(key).replace("_"," ")))
	return "Change %s on %s"%[", ".join(names),label]

# Accept any prefix of the operations, even if the last entry lacks fields.
# The optional saved world supplies names for edits and removals.
static func lines(ops:Array,before:Dictionary={})->PackedStringArray:
	var result=PackedStringArray()
	var rooms={}
	var contents={}
	for op in ops:
		if not op is Dictionary or op.get("table")!="props" or not op.get("id") is String:continue
		if op.get("op") not in ["put","patch"] or not op.get("value") is Dictionary:continue
		var level=op.value.get("level")
		if level is Dictionary and level.get("shape")=="room":rooms[op.id]=true
		if op.op=="put" and op.value.get("room_id") is String:
			var owner=op.value.room_id
			if not contents.has(owner):contents[owner]=[]
			contents[owner].append(_name(op.value,op.id))
	for op in ops:
		if not op is Dictionary or op.get("op") not in ["put","patch","remove","project"]:continue
		if op.op=="project":
			if op.get("value") is Dictionary and op.value:
				result.append(_edit(op.value,"the game","the game"))
			continue
		if not op.get("table") is String or not op.get("id") is String:continue
		var table=op.table
		var id=op.id
		var records=before.get(table)
		var old={}
		if records is Dictionary and records.get(id) is Dictionary:
			old=records[id]
		var original=_name(old,id)
		if op.op=="remove":
			result.append("Remove "+original)
			continue
		if not op.get("value") is Dictionary or op.value.is_empty():continue
		var fields=op.value
		var label=_name(fields,id) if fields.has("name") or not old else original
		if table=="props" and op.op=="put" and rooms.has(fields.get("room_id")):continue
		if table=="props" and rooms.has(id) and fields.get("level") is Dictionary:
			var spec=fields.level
			var line="Add room "+label if op.op=="put" else "Update room "+label
			if op.op=="patch" and (old.get("kind")=="box" or fields.get("kind")=="level" and old.is_empty()):
				line="Turn %s into room %s"%[original,label]
			if ["width","depth","rise"].all(func(k):return spec.get(k) is float or spec.get(k) is int):
				line+=" (%s)"%dimensions(spec)
			if contents.has(id):line+=" with "+", ".join(contents[id])
			result.append(line)
		elif op.op=="put":
			result.append("Add "+label)
		else:
			result.append(_edit(fields,original,label))
	return result

static func describe(before:Dictionary,diff:Array)->Dictionary:
	var ops=operations(diff)
	var summary=lines(ops,before)
	if not summary:return {"text":"No changes","label":"No changes","more":false}
	var label=summary[0]
	for op in ops:
		if op.get("table")!="props":continue
		var record=op.get("value",{})
		if record.get("level") is Dictionary and record.level.get("shape")=="room":
			var saved=before.get("props",{}).get(op.id,{})
			label="Room "+record.get("name",_name(saved,op.id))
			break
	if summary.size()>1:label+=" (+%d)"%(summary.size()-1)
	var more=summary.size()>4
	if more:
		var extra=summary.size()-4
		summary.resize(4)
		summary.append("+ %d more change%s"%[extra,"" if extra==1 else "s"])
	return {"text":"\n".join(summary),"label":label,"more":more}
