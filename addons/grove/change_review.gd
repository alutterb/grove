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

static func _snippet(text:String,limit:=64)->String:
	var clean=" ".join(text.strip_edges().split("\n",false))
	return clean.left(limit-1)+"…" if clean.length()>limit else clean

static func _target_name(before:Dictionary,focus:Dictionary)->String:
	var table=focus.get("table")
	var id=focus.get("id")
	if not table is String or not table or not id is String or not id:return ""
	var records=before.get(table)
	var old=records[id] if records is Dictionary and records.get(id) is Dictionary else {}
	return _name(old,id)

static func _edit(fields:Dictionary,original:String,label:String)->String:
	if fields.size()==1:
		var key=fields.keys()[0]
		var value=fields[key]
		match key:
			"title":
				if value is String and value:return "Name the game "+value
			"name":return "Rename %s to %s"%[original,label]
			"pos","box_size":
				if value is Array and value.all(func(n):return n is int or n is float):
					if key=="pos" and value.size()==2:
						return "Move %s to X %.2f m, Z %.2f m"%[label,value[0],value[1]]
					if key=="box_size" and value.size()==3:
						return "Resize %s to %.2f × %.2f × %.2f m"%[label,value[0],value[1],value[2]]
			"yaw":
				if value is int or value is float:return "Rotate %s to %s°"%[label,String.num(value,2).trim_suffix(".0")]
			"scale":
				if value is int or value is float:return "Scale %s to %s×"%[label,String.num(value,2).trim_suffix(".0")]
			"color":
				if value is String and value and (not value.begins_with("#") or value.length()==7):
					return "Color %s %s"%[label,value]
			"texture":
				if value is String and value:return "Give %s a %s texture"%[label,value]
			"text":
				if value is String and value.strip_edges():return 'Set %s text to "%s"'%[label,_snippet(value)]
			"description":
				if value is String and value.strip_edges():return 'Set %s description to "%s"'%[label,_snippet(value)]
			"mood":
				if value is String and value:
					return "Set mood to "+value if label=="the game" else "Set %s mood to %s"%[label,value]
			"kind":
				if value is String and value:return "Change %s to %s"%[label,value]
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

static func _item_label(item:Dictionary)->String:
	var label=item.get("name")
	if label is String and label.strip_edges():return label.strip_edges()
	var kind=item.get("kind")
	if kind is String and kind.strip_edges():return kind.strip_edges().capitalize()
	return ""

static func _room_ops(room:Dictionary,before:Dictionary,focus:Dictionary)->Array:
	var id=str(focus.get("id","room")) if focus.get("table")=="props" and focus.get("id") else "room"
	var old=before.get("props",{}).get(id,{})
	var title=room.get("name") if room.get("name") is String and room.name.strip_edges() else ""
	if not title and room.get("type") is String and room.type.strip_edges():title=room.type.strip_edges().capitalize()
	var level={"shape":"room"}
	var sized=false
	for key in ["width","depth","rise"]:
		if room.get(key) is int or room.get(key) is float:
			level[key]=room[key]
			sized=true
	var items=room.get("items") if room.get("items") is Array else []
	var ops=[]
	if title or sized or not items.is_empty():
		var value={"kind":"level","level":level}
		if title:value.name=title
		ops.append({"op":"patch" if old else "put","table":"props","id":id,"value":value})
	for i in items.size():
		if not items[i] is Dictionary:continue
		var label=_item_label(items[i])
		if not label:continue
		ops.append({"op":"put","table":"props","id":"%s_item_%d"%[id,i+1],"value":{"name":label,"room_id":id}})
	return ops

static func _scene_lines(doc:Dictionary)->PackedStringArray:
	var result=PackedStringArray()
	if doc.get("title") is String and doc.title.strip_edges():
		result.append_array(lines([{"op":"project","value":{"title":doc.title.strip_edges()}}]))
	var scenes=doc.get("scenes")
	if not scenes is Array:return result
	for i in scenes.size():
		var scene=scenes[i]
		if not scene is Dictionary:continue
		var scene_name=scene.get("name") if scene.get("name") is String and scene.name.strip_edges() else ""
		var objects=scene.get("objects") if scene.get("objects") is Array else []
		var room=scene.get("room")
		if room is Dictionary and room.get("name") is String and room.name.strip_edges():
			var room_id="room_%d"%(i+1)
			var ops=[{"op":"put","table":"props","id":room_id,"value":{"name":room.name.strip_edges(),"kind":"level","level":{"shape":"room"}}}]
			for j in objects.size():
				if not objects[j] is Dictionary:continue
				var label=_item_label(objects[j])
				if label:ops.append({"op":"put","table":"props","id":"%s_%d"%[room_id,j+1],"value":{"name":label,"room_id":room_id}})
			result.append_array(lines(ops))
		elif scene_name:
			var names=PackedStringArray()
			for obj in objects:
				if not obj is Dictionary:continue
				var label=_item_label(obj)
				if label:names.append(label)
			var line="Add scene "+scene_name
			if not names.is_empty():line+=" with "+", ".join(names)
			result.append(line)
	return result

# Format any partial or complete model proposal without applying it.
static func proposal(doc:Dictionary,before:Dictionary={},focus:Dictionary={})->Dictionary:
	var steps=PackedStringArray()
	var edits=PackedStringArray()
	if doc.is_empty():return {"steps":steps,"edits":edits}
	if doc.get("ops") is Array:
		edits=lines(doc.ops,before)
	elif doc.get("room") is Dictionary:
		edits=lines(_room_ops(doc.room,before,focus),before)
	elif doc.get("item") is Dictionary:
		var label=_item_label(doc.item)
		if label:
			var target=_target_name(before,focus)
			if target:edits.append("Replace %s with %s"%[target,label])
			else:edits=lines([{"op":"put","table":"props","id":"item","value":{"name":label}}],before)
	elif doc.get("parts") is Array:
		var names=PackedStringArray()
		for part in doc.parts:
			if not part is Dictionary:continue
			var label=part.get("name") if part.get("name") is String and part.name.strip_edges() else ""
			if not label and part.get("shape") is String and part.shape.strip_edges():label=part.shape.strip_edges().capitalize()
			if label:names.append(label)
		if not names.is_empty():
			var target=_target_name(before,focus)
			edits.append(("Build %s with %s"%[target,", ".join(names)]) if target else ("Build "+", ".join(names)))
	elif doc.get("command") is String or doc.get("commands") is Array:
		var raw=[doc.command] if doc.get("command") is String else doc.commands
		for entry in raw:
			if entry is String and entry.strip_edges():steps.append(_snippet(entry,160))
	elif doc.get("scenes") is Array or (focus.is_empty() and doc.get("title") is String and doc.title.strip_edges()):
		edits=_scene_lines(doc)
	else:
		var clean={}
		for key in doc:
			var value=doc[key]
			if value==null:continue
			if value is String and value.strip_edges().is_empty():continue
			if (value is Array or value is Dictionary) and value.is_empty():continue
			clean[key]=value
		if not clean.is_empty():
			var table=focus.get("table")
			var id=focus.get("id")
			if table is String and table and id is String and id:
				var value={"finish":clean} if table=="props" and clean.get("pattern") is String and clean.pattern else clean
				edits=lines([{"op":"patch","table":table,"id":id,"value":value}],before)
			else:
				edits=lines([{"op":"project","value":clean}],before)
	return {"steps":steps,"edits":edits}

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
