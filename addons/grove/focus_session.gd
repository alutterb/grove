@tool
extends RefCounted
## The index is never a candidate game document. All writes carry explicit, complete deltas.
const Store=preload("res://addons/grove/focus_store.gd")
const Plan=preload("res://addons/grove/focus_plan.gd")
const Words=preload("res://addons/grove/focus_english.gd")
const Settings=preload("res://runtime/settings.gd")
const Graph=preload("res://addons/grove/graph.gd")
const DEFAULTS={"cache":4,"limit":24,"radius":20,"stats":true}
var store=Store.new()
var options=DEFAULTS.duplicate()
var selected=""
var zone=""
var query=""
var pending={}
var origin=Vector2.ZERO
var mounted={}
var lens:
	get:return store.lens

func open(path:String,preferences:Dictionary={})->String:
	options=DEFAULTS.duplicate()
	for key in DEFAULTS:
		if not preferences.has(key): continue
		var v=preferences[key]
		if key=="stats":
			if v is bool: options.stats=v
		elif (v is int or v is float) and v>=1 and v<=int({"cache":64,"limit":256,"radius":2048}[key]) and floor(v)==v:
			options[key]=int(v)
	var err=store.open(path,options.cache)
	if err:return err
	selected=""
	zone=lens.world.start
	origin=_vec(lens.world.spawn)
	query=""
	pending={}
	mounted={}
	return ""

func _vec(pos:Array)->Vector2:
	return Vector2(float(pos[0]),float(pos[1]))

func _target(name:String)->Dictionary:
	var raw=name.strip_edges()
	var lower=raw.to_lower()
	for table in Plan.PLACED:
		var prefix=table+"."
		if lower.begins_with(prefix):
			var key=raw.substr(prefix.length())
			var hit=Graph.match_id(lens.world.get(table,{}),key,false)
			if hit.has("id"):return {"id":Plan.ref_key(table,hit.id)}
			if hit.has("ambiguous"):return {"error":"Several records match. Choose one from the list or use its full ID.","find":key.to_lower()}
			return {"error":"No record matches “"+name+"”.","find":key.to_lower()}
	var matches=[]
	for table in Plan.PLACED:
		var hit=Graph.match_id(lens.world.get(table,{}),raw,true)
		if hit.has("ambiguous"):return {"error":"Several records match. Choose one from the list or use its full ID.","find":lower}
		if hit.has("id"):matches.append(Plan.ref_key(table,hit.id))
	if matches.size()==1:return {"id":matches[0]}
	if matches.size()>1:return {"error":"Several records match. Choose one from the list or use its full ID.","find":lower}
	var results=search_placed(lower,"",2)
	if results.total==1:return {"id":results.ids[0]}
	if results.total>1:return {"error":"Several records match. Choose one from the list or use its full ID.","find":lower}
	return {"error":"No record matches “"+name+"”.","find":lower}

func search_placed(q:String,filter_zone:String="",limit:int=60,offset:int=0)->Dictionary:
	var needle=q.strip_edges().to_lower()
	var extra=[]
	for table in ["actors","enemies"]:
		var tbl=lens.world.get(table,{})
		var ids=tbl.keys()
		ids.sort()
		for raw_id in ids:
			var id=str(raw_id)
			var rec=tbl[raw_id]
			if not rec is Dictionary:continue
			if filter_zone!="" and str(rec.get("zone",""))!=filter_zone:continue
			var label=str(rec.get("name",id)).to_lower()
			var full=table+"."+id
			if needle.is_empty() or needle in full or needle in label or needle in str(rec.get("role","")).to_lower():
				extra.append(full)
	var props_found=lens.search(q,filter_zone,0,0)
	var total=extra.size()+int(props_found.total)
	var out=[]
	var skip=maxi(0,offset)
	if skip<extra.size():
		out.append_array(extra.slice(skip,mini(extra.size(),skip+limit)))
		skip=0
	else:
		skip-=extra.size()
	var need=limit-out.size()
	if need>0:
		out.append_array(lens.search(q,filter_zone,need,skip).ids)
	return {"ids":out,"total":total}

func choose(id:String)->String:
	if pending:return "Apply or discard the current proposal first."
	var ref=Plan.split_ref(id)
	if ref.has("error") or ref.id.is_empty():return ref.get("error","Choose an indexed record.")
	var item=lens.world.get(ref.table,{}).get(ref.id)
	if item==null:return "Choose an indexed record."
	if ref.table=="props":
		var fetched=lens.fetch(ref.id)
		if fetched.has("error"):return fetched.error
	else:
		var issue=lens.check_revision()
		if issue:return issue
	zone=str(item.get("zone",zone))
	origin=_vec(item.get("pos",[0,0]))
	selected=Plan.ref_key(ref.table,ref.id)
	return ""

func browse(place:String,at:Vector2)->void:
	if pending:return
	zone=place
	origin=at
	selected=""
	query=""

func commands(ops:Array)->Dictionary:
	if pending:return {"error":"Apply or discard the current proposal first."}
	if ops.is_empty():return {"error":"Describe a change or choose an object."}
	if ops.size()==1:
		match ops[0].kind:
			"mode":return {"mode":ops[0].value}
			"undo","redo":return {"history":ops[0].kind=="undo"}
			"clear_cache":
				lens.clear_cache()
				return {"cleared":true}
	var cfg=options.duplicate()
	var id=selected
	var search_text=query
	var edits=PackedStringArray()
	var refocus=false
	var scene_change=false
	var searching=false
	for op in ops:
		if op.kind!="edit" and not edits.is_empty():
			return {"error":"Place all editor controls before the object description."}
		match op.kind:
			"cache","radius","limit","stats":
				cfg[op.kind]=op.value
				if op.kind in ["radius","limit"]:scene_change=true
			"focus":
				var resolved=_target(op.value)
				if resolved.has("error"):return resolved
				id=resolved.id
				refocus=true
				search_text=""
			"find":
				search_text=op.value
				searching=true
			"clear":
				id=""
				refocus=true
				search_text=""
			"edit":edits.append(op.value)
			_:return {"error":"Use a separate request for history, mode or cache clearing."}
	if searching and not edits.is_empty():return {"error":"Find shows matches. Use Focus on followed by a name or ID to edit one."}
	var proposal={}
	if not edits.is_empty():
		proposal=Plan.english(lens,id,"\n".join(edits))
		if proposal.has("error"):return proposal
	if refocus and id!="":
		var err=choose(id)
		if err:return {"error":err}
	elif refocus: selected=""
	var error=lens.set_capacity(cfg.cache)
	if error:return {"error":error}
	options=cfg
	query=search_text
	pending=proposal
	return {"frame":refocus and selected!="","scene":scene_change or refocus or not pending.is_empty(),"find":searching}

func preview_id()->String:
	if pending:return pending.selected
	return selected

func preview()->Dictionary:
	var view=preview_for(pending.get("edits",{}),preview_id())
	if view.has("error"):return view
	mounted=view.mounted
	view.erase("mounted")
	return view

func preview_for(changes:Dictionary,id:String,center_ref:String="")->Dictionary:
	var anchor=origin
	var place=zone
	var sel=Plan.split_ref(id)
	var center=sel
	if center_ref!="":
		if center_ref.begins_with("zones."):
			var zid=center_ref.get_slice(".",1)
			if lens.world.get("zones",{}).has(zid):
				place=zid
				anchor=_vec(lens.world.spawn) if zid==lens.world.start else Vector2.ZERO
				center={"table":"zones","id":zid}
		else:
			var parsed=Plan.split_ref(center_ref)
			if not parsed.has("error") and parsed.get("id",""):
				center=parsed
				var ckey=Plan.ref_key(parsed.table,parsed.id)
				var crec=changes[ckey] if changes.has(ckey) else lens.world.get(parsed.table,{}).get(parsed.id)
				if crec is Dictionary:
					anchor=_vec(crec.get("pos",[0,0]))
					place=str(crec.get("zone",place))
	elif id!="" and changes.has(id) and changes[id]!=null:
		anchor=_vec(changes[id].get("pos",[0,0]))
		place=str(changes[id].get("zone",place))
	var ids=lens.nearby(place,anchor,float(options.radius),int(options.limit))
	for ref in [sel,center]:
		if ref.get("table")=="props" and ref.get("id","")!="":
			ids.erase(ref.id)
			ids.push_front(ref.id)
	var keys=[]
	var local={}
	for key in ids:
		if keys.size()+local.size()>=options.limit:break
		if changes.has(key):
			if changes[key]!=null:local[key]=changes[key]
		elif lens.world.props.has(key):keys.append(key)
	if keys:
		var got=lens.fetch_many(keys)
		if got.has("error"):return got
		local.merge(got.records)
	# A preview contains only real records. The gameplay stream and editor radius
	# use independent controls. Never pass placeholder geometry to the stage.
	var w=lens.world.duplicate()
	w.erase("partition")
	w.props=local
	var r2=float(options.radius)*float(options.radius)
	for table in ["actors","enemies"]:
		var near={}
		var tbl=lens.world.get(table,{})
		for rid in tbl:
			var full=table+"."+str(rid)
			var rec=changes[full] if changes.has(full) else tbl[rid]
			if rec==null or str(rec.get("zone",""))!=place:continue
			if full==id or full==center_ref or anchor.distance_squared_to(_vec(rec.get("pos",[0,0])))<=r2:
				near[rid]=rec
		for full in changes:
			if str(full).begins_with(table+".") and changes[full]!=null:
				var rid=str(full).substr(table.length()+1)
				if str(changes[full].get("zone",""))==place:near[rid]=changes[full]
		w[table]=near
	return {"world":w,"zone":place,"anchor":anchor,"focus":{"table":sel.table,"id":sel.id} if sel.get("id","") else {},"mounted":local}

func add_box()->String:
	if pending:return "Finish the current proposal."
	var n=1
	while lens.world.props.has("object_%d"%n):n+=1
	var extent=Settings.extent(lens.world)
	var found=false
	var spot=origin
	for i in 128:
		spot=(origin+Vector2.from_angle(2.4*i)*sqrt(float(i))*1.2).snapped(Vector2(0.1,0.1))
		if maxf(absf(spot.x),absf(spot.y))<=extent and lens.nearby(zone,spot,1.25,1).is_empty():
			found=true
			break
	if not found:return "Describe the new object and its position in English."
	var plan={"ops":[{"op":"put","table":"props","id":"object_%d"%n,"value":{
		"name":"Object %d"%n,"zone":zone,"kind":"box","pos":[spot.x,spot.y]}}]}
	var result=Plan.propose(lens,"",plan)
	if result.has("error"):return result.error
	pending=result
	return ""

func publish()->String:
	if not pending:return "Nothing to apply."
	var err=store.commit(pending.edits,pending.revision)
	if err:return err
	selected=pending.selected
	pending={}
	query=""
	_sync()
	return ""

func travel(back:bool)->String:
	if pending:return "Finish the current proposal."
	var err=store.travel(back)
	if err:return err
	_sync()
	return ""

func _sync():
	var sel=Plan.split_ref(selected)
	if not sel.has("error") and sel.id and lens.world.get(sel.table,{}).has(sel.id):
		var p=lens.world[sel.table][sel.id]
		zone=str(p.get("zone",zone))
		origin=_vec(p.get("pos",[0,0]))
	else:
		selected=""
		if zone not in lens.world.zones:
			zone=lens.world.start
			origin=_vec(lens.world.spawn)
	mounted={}
