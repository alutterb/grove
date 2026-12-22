@tool
extends RefCounted
## Compare an authored world with its playable copy and describe in plain words
## everything the game drops, changes or draws as a plain cube.

static func _number(n)->bool:
	return (n is int or n is float) and is_finite(n)

static func _numbers(v)->bool:
	return v is Array and not v.is_empty() and v.all(_number)

static func _same_val(a,b)->bool:
	if is_same(a,b): return true
	if (a is int or a is float) and (b is int or b is float): return a==b
	if a is Array and b is Array:
		return a.size()==b.size() and range(a.size()).all(func(i):return _same_val(a[i],b[i]))
	if a is Dictionary and b is Dictionary:
		return a.size()==b.size() and a.keys().all(func(k):return b.has(k) and _same_val(a[k],b[k]))
	return typeof(a)==typeof(b) and a==b

static func _brief(v)->String:
	if v is String: return '"%s"'%v.left(48)
	if v is Dictionary and v.has("on") and v.has("target"): return "%s %s"%[v.on,v.target]
	if v is Dictionary and v.has("name"): return str(v.name).left(48)
	return JSON.stringify(v).left(64)

static func _subset(a,b)->bool:
	if a is Dictionary and b is Dictionary:
		return a.keys().all(func(k):return b.has(k) and _subset(a[k],b[k]))
	return _same_val(a,b)

static func _diff(a,b,path:String,record:String,colors:Dictionary,out:Array):
	if a is Dictionary and b is Dictionary:
		var keys=a.keys()
		keys.sort()
		for k in keys:
			if k=="color" and a[k] is String and colors.has(a[k]) and _same_val(b.get(k),colors[a[k]]): continue
			var p="%s.%s"%[path,k] if path else str(k)
			if not b.has(k):
				if k=="texture" and _same_val(a[k],""): continue
				var msg="%s mesh (%s) is ignored, so the game draws it as a plain cube."%[record,_brief(a[k])] if k=="mesh" and record.begins_with("props.") else "%s (%s) is ignored in play."%[p,_brief(a[k])]
				out.append({"key":p,"record":record,"message":msg})
			elif not _same_val(a[k],b[k]):
				if k=="kind" and _same_val(b[k],"") and record.begins_with("props."):
					var why="points to missing zone %s"%_brief(a.get("to","")) if _same_val(a[k],"portal") else ("uses missing item %s"%_brief(a.get("item","")) if _same_val(a[k],"pickup") else "is incomplete")
					out.append({"key":p,"record":record,"message":"%s %s %s, so the game draws it as a plain cube."%[record,a[k],why]})
				elif (a[k] is Dictionary and b[k] is Dictionary) or (a[k] is Array and b[k] is Array and not _numbers(a[k])):
					_diff(a[k],b[k],p,record,colors,out)
				else:
					out.append({"key":p,"record":record,"message":"%s (%s) is changed to %s in play."%[p,_brief(a[k]),_brief(b[k])]})
	elif a is Array and b is Array:
		if a.size()==b.size():
			for i in a.size():
				if not _same_val(a[i],b[i]): _diff(a[i],b[i],"%s[%d]"%[path,i],record,colors,out)
		else:
			var j=0
			for i in a.size():
				if j<b.size() and _subset(a[i],b[j]): j+=1
				elif j<b.size() and a[i] is Dictionary and b[j] is Dictionary and ((a[i].has("label") and not a[i].has("on") and _same_val(a[i].label,b[j].get("label"))) or (a[i].has("at") and _same_val(a[i].at,b[j].get("at")))):
					_diff(a[i],b[j],"%s[%d]"%[path,i],record,colors,out)
					j+=1
				else: out.append({"key":"%s[%d]"%[path,i],"record":record,"message":"%s[%d] (%s) is ignored in play."%[path,i,_brief(a[i])]})

static func report(source:Dictionary,play:Dictionary,colors:Dictionary,kinds:Array)->Array:
	var out=[]
	var keys=source.keys()
	keys.sort()
	for k in keys:
		if k in ["actors","props","enemies","items","zones","factions","quests","goals","dialogue","scripts"]:
			var ids=source[k].keys()
			ids.sort()
			for id in ids: _diff(source[k][id],play[k][id],"%s.%s"%[k,id],"%s.%s"%[k,id],colors,out)
		elif k=="start" and source.start is String and not source.get("zones",{}).has(source.start):
			out.append({"key":"start","record":"World","message":'start zone "%s" is missing, so the game creates an empty zone for it.'%source.start})
		else: _diff({k:source[k]},{k:play[k]} if play.has(k) else {},"","World",colors,out)
	var prop_ids=play.props.keys()
	prop_ids.sort()
	for id in prop_ids:
		if source.props.has(id) and not play.props[id].has("mesh") and not _same_val(play.props[id].kind,"") and play.props[id].kind not in kinds:
			out.append({"key":"props.%s.kind"%id,"record":"props.%s"%id,"message":'props.%s uses unknown kind "%s", so the game draws it as a plain cube.'%[id,play.props[id].kind]})
	var enemy_ids=play.enemies.keys()
	enemy_ids.sort()
	for id in enemy_ids:
		var e=play.enemies[id]
		if source.enemies.has(id) and not e.has("mesh") and not e.has("rig") and e.get("kind","") not in ["","drone","actor"]+kinds:
			out.append({"key":"enemies.%s.kind"%id,"record":"enemies.%s"%id,"message":'enemies.%s uses unknown kind "%s", so the game draws it as a plain cube.'%[id,e.kind]})
	for table in ["actors","props","enemies"]:
		var ids=play[table].keys()
		ids.sort()
		for id in ids:
			var z=play[table][id].get("zone","")
			if not _same_val(z,"") and not play.zones.has(z):
				out.append({"key":"%s.%s.zone"%[table,id],"record":"%s.%s"%[table,id],"message":'%s.%s is in missing zone "%s", so it will not appear in play.'%[table,id,z]})
	return out
