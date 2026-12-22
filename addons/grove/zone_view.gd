@tool
extends RefCounted
## Grove's zone view: one Godot scene, res://world/grove_view.tscn, shows the
## zone Grove is showing as real nodes, so a designer can move objects with
## Godot's own 3D tools. Grove's world stays the only source of truth. At each
## editor boundary reconcile() turns handle moves, deletes and copies into one
## Grove commit and rebuilds the scene from the world. The plugin keeps one
## dictionary:
##   view = {"root":Node3D, "zone":String, "base":Dictionary, "history":int, "known":Dictionary}
## base is the world the scene was last built from. known maps "table.id" to
## the handle node built for that record.
const Store=preload("res://addons/grove/workspace.gd")
const Placement=preload("res://addons/grove/scene_placement.gd")
const RoomGroup=preload("res://addons/grove/room_group.gd")
const RoomDesign=preload("res://addons/grove/room_design.gd")
const Stage=preload("res://addons/grove/stage.gd")
const Art=preload("res://runtime/art.gd")
const Terrain=preload("res://runtime/terrain.gd")
const Settings=preload("res://runtime/settings.gd")
const Parts=preload("res://runtime/partitions.gd")
const TABLES=["props","actors","enemies"]
const PLACEMENT=["pos","elevation","yaw","scale"]
const KEY="_grove_id"
const ART="_grove_art"
const EPS=0.0005

# Take over a view scene Godot opened, for example one left open at the last
# session. Its saved handles count as known; the first build resets them.
static func adopt(root:Node3D,zone:String,history:int)->Dictionary:
	var known={}
	for node in root.find_children("*","",true,false):
		var key=str(node.get_meta(KEY,""))
		if node.owner==root and key!="" and not known.has(key): known[key]=node
	return {"root":root,"zone":zone,"base":{},"history":history,"known":known}

static func _round(v:float,places:int)->float:
	var k=pow(10.0,places)
	return roundf(v*k)/k

# Same mapping as addons/grove/stage.gd render() and runtime/game.gd _mount().
static func placed(w:Dictionary,table:String,id:String)->Transform3D:
	var obj=w[table][id]
	var at=Vector2(obj.pos[0],obj.pos[1])
	var y=float(obj.elevation) if table!="enemies" and obj.has("elevation") else Terrain.height(w.zones[obj.zone],at,Settings.extent(w))
	var basis=Basis(Vector3.UP,deg_to_rad(float(obj.get("yaw",0)))).scaled(Vector3.ONE*float(obj.get("scale",1)))
	return Transform3D(basis,Vector3(at.x,y,at.y))

static func _yaw(b:Basis)->float:
	return atan2(b.z.x,b.z.z)

# Grove stores a turn around the up axis and one size. Rebuild that from the
# basis and compare all three axes: one test rejects tilt, shear, mirroring
# and uneven scale.
static func _plain_basis(b:Basis)->bool:
	var size=b.y.length()
	var rebuilt=Basis(Vector3.UP,_yaw(b)).scaled(Vector3.ONE*size)
	for pair in [[b.x,rebuilt.x],[b.y,rebuilt.y],[b.z,rebuilt.z]]:
		if not (pair[0]-pair[1]).length()<=0.001*size: return false
	return true

# Translate a handle's transform into a Grove patch value, compared with the
# transform the base world gave it. {} = no change, {"value":{...}} = patch,
# {"error":"..."} = Grove cannot store it. ground is the terrain height at the
# handle's new spot.
static func placement(table:String,obj:Dictionary,before:Transform3D,now:Transform3D,ground:float)->Dictionary:
	if not now.is_finite(): return {"error":"has an invalid transform."}
	if not _plain_basis(now.basis):
		return {"error":"was tilted, stretched or mirrored. Grove keeps only a turn around the up axis and one even size."}
	var value={}
	var o=now.origin
	var was=before.origin
	if absf(o.x-was.x)>EPS or absf(o.z-was.z)>EPS: value.pos=[_round(o.x,4),_round(o.z,4)]
	# An object that follows the terrain and sits on the ground at its new
	# spot keeps following the terrain.
	if absf(o.y-was.y)>EPS and (obj.has("elevation") or absf(o.y-ground)>EPS):
		if table=="enemies": return {"error":"was lifted. Enemies follow the ground."}
		value.elevation=_round(o.y,4)
	if absf(angle_difference(_yaw(before.basis),_yaw(now.basis)))>deg_to_rad(0.01):
		if table=="actors": return {"error":"was turned. Characters have no stored facing."}
		value.yaw=_round(wrapf(rad_to_deg(_yaw(now.basis)),-180.0,180.0),2)
	var size=now.basis.y.length()
	if absf(size-before.basis.y.length())>EPS:
		if table=="actors": return {"error":"was resized. Characters have no stored size."}
		value.scale=_round(size,3)
	if value.is_empty(): return {}
	return {"value":value}

# Sort the view's nodes. A node counts as a record's handle only if it is the
# node Grove built for it (known), so a copy dragged above its original in
# the Scene dock cannot take over the original's ID. Godot's Duplicate gives
# the scene root the meshes inside a copy's Grove model; they are Grove's art,
# not added nodes.
static func handles(root:Node,known:Dictionary)->Dictionary:
	var found={"nodes":{},"copies":[],"other":[]}
	for node in root.find_children("*","",true,false):
		if node.owner!=root: continue
		var key=str(node.get_meta(KEY,""))
		if key=="":
			var at=node.get_parent()
			while at!=root and not at.has_meta(ART): at=at.get_parent()
			if at==root: found.other.append(node)
		elif is_same(known.get(key),node): found.nodes[key]=node
		else: found.copies.append(node)
	return found

# The handle's transform relative to the view root, even if it was reparented.
static func relative(node:Node,root:Node)->Transform3D:
	var xf=Transform3D()
	var at=node
	while at and at!=root:
		if at is Node3D: xf=at.transform*xf
		at=at.get_parent()
	return xf

# Godot gives a picking gizmo only to nodes with an owner. Owning just the
# visual meshes makes a click on the model select its handle, while contact
# shadows (PlaneMesh), colliders and lights stay unowned: no clutter gizmos,
# and nothing under a handle is saved or listed in the Scene dock.
static func _own_visuals(model:Node3D,handle:Node3D)->void:
	var nodes=model.find_children("*","MeshInstance3D",true,false)
	nodes.append(model)
	for node in nodes:
		if node is MeshInstance3D and not node.mesh is PlaneMesh: node.owner=handle

static func _model(handle:Node)->Node:
	for child in handle.get_children():
		if child.has_meta(ART): return child
	return null

# Everything but placement. A change here needs a new model.
static func _look(obj:Variant)->Variant:
	if not obj is Dictionary: return obj
	var rest=obj.duplicate()
	for field in PLACEMENT: rest.erase(field)
	return rest

# Make the scene show `zone` of `w`. Only nodes Grove made change: handles of
# records that left the zone are freed, missing handles are made, models whose
# look changed are rebuilt and every handle gets its Grove transform back.
static func build(view:Dictionary,w:Dictionary,zone:String,art)->void:
	var root=view.root
	var have=handles(root,view.known).nodes
	for key in have:
		var t=key.get_slice(".",0)
		var id=key.get_slice(".",1)
		if not w[t].has(id) or w[t][id].zone!=zone: have[key].free()
	var sites=[]
	for obj in w.props.values():
		if obj.zone==zone and obj.get("kind") in ["building","level"]: sites.append(Art.footprint(obj))
	var ground_key=JSON.stringify([zone,w.zones[zone],w.theme,Settings.extent(w),sites])
	var ground=root.get_node_or_null("_ground")
	if ground and ground.get_meta("_grove_key","")!=ground_key:
		ground.free()
		ground=null
	if not ground:
		ground=Node3D.new()
		ground.name="_ground"
		ground.set_meta("_grove_key",ground_key)
		root.add_child(ground) # No owner: not saved, not listed, not pickable.
		art.environment(ground,w.zones[zone].get("style","desert"),w.theme,Settings.extent(w),w.zones[zone],sites)
		if DisplayServer.get_name()!="headless":
			Stage._finish_sky_upload(ground.get_node("Landscape/Atmosphere").environment.sky)
	var known={}
	for t in TABLES:
		for id in w[t]:
			var obj=w[t][id]
			if obj.zone!=zone: continue
			var key=t+"."+id
			var node=have.get(key)
			if node==null:
				node=Node3D.new()
				node.name=t+"_"+id
				node.set_meta(KEY,key)
				root.add_child(node)
				node.owner=root
			elif node.get_parent()!=root:
				node.reparent(root,false)
				node.owner=root
			var model=_model(node)
			if model==null or _look(view.base.get(t,{}).get(id))!=_look(obj):
				if model: model.free()
				match t:
					"props": model=art.prop(obj,w.items.get(obj.get("item",""),{}),true)
					"actors": model=art.actor(obj)
					"enemies":
						var look=obj.duplicate(true)
						Store.Graph.Playable.enemy_art(w,look)
						model=art.enemy(look,w.items,true)
				model.set_meta(ART,true)
				node.add_child(model)
				_own_visuals(model,node)
			node.transform=placed(w,t,id)
			known[key]=node
	view.base=w
	view.zone=zone
	view.known=known

# Handles whose transform differs from the one the base world gave them.
static func _edits(view:Dictionary,found:Dictionary)->Array:
	var base=view.base
	var edits=[]
	for key in found.nodes:
		var t=key.get_slice(".",0)
		var id=key.get_slice(".",1)
		if not base.get(t,{}).has(id) or base[t][id].zone!=view.zone: continue
		var before=placed(base,t,id)
		var now=relative(found.nodes[key],view.root)
		if now.is_equal_approx(before): continue
		var ground=Terrain.height(base.zones[view.zone],Vector2(now.origin.x,now.origin.z),Settings.extent(base))
		var change=placement(t,base[t][id],before,now,ground)
		if change: edits.append({"table":t,"id":id,"label":"%s (%s)"%[base[t][id].name,key],"change":change})
	return edits

# Nodes the designer added, copied or deleted in Godot. A plain copy of a
# handle becomes a Grove put of a copy of its current record, with a fresh ID,
# where the copy sits; a room member copied with a single copy of its room
# joins that copy. A deleted handle becomes a Grove remove. Grove's own checks
# decide in _apply: build() puts back the handle of a record Grove keeps, and
# reconcile() turns a copy Grove does not add into a plain node that stays in
# the view only. Added nodes, changed types and scripts stay in the view only.
# Returns {"ops":[], "copies":[], "notes":[]}; copies pairs each copy node
# with its put.
static func added_copied_deleted(view:Dictionary,found:Dictionary,w:Dictionary)->Dictionary:
	var base=view.base
	var result={"ops":[],"copies":[],"notes":[]}
	var taken=RoomDesign._taken(w)
	var rooms={}
	var rest=[]
	# Puts go before removes, so removing a room shell also clears the room_id
	# of a copied member.
	for node in found.copies:
		var key=str(node.get_meta(KEY))
		var t=key.get_slice(".",0)
		var id=key.get_slice(".",1)
		if node.get_class()!="Node3D":
			result.notes.append("%s changed type. Grove keeps the original; the node stays in the Godot view only and Grove will not add it later."%node.name)
			continue
		if not found.nodes.has(key) or not base.get(t,{}).has(id) or base[t][id].zone!=view.zone or not w[t].has(id) or w[t][id].zone!=view.zone:
			result.notes.append("%s is a copy of a node or object that is gone. It stays in the Godot view only and Grove will not add it later."%node.name)
			continue
		var obj=base[t][id]
		var copy_id=RoomDesign._unique(taken,id,true)
		if RoomGroup.is_room(w[t][id]): rooms[id]=rooms.get(id,[])+[copy_id]
		var now=relative(node,view.root)
		var ground=Terrain.height(base.zones[view.zone],Vector2(now.origin.x,now.origin.z),Settings.extent(base))
		var change=placement(t,obj,placed(base,t,id),now,ground)
		if change.has("error"):
			result.notes.append("%s, a copy of %s (%s), %s It stays in the Godot view only and Grove will not add it later."%[node.name,obj.name,key,change.error])
			continue
		var value=_look(w[t][id])
		for field in PLACEMENT:
			if obj.has(field): value[field]=obj[field]
		value.merge(change.get("value",{}),true)
		value.name=RoomDesign._unique(taken,value.name)
		var copy={"node":node,"op":{"op":"put","table":t,"id":copy_id,"value":value}}
		if RoomGroup.is_room(value): result.copies.append(copy)
		else: rest.append(copy)
	for copy in rest:
		var room=rooms.get(copy.op.value.get("room_id"),[])
		if room.size()>1:
			result.notes.append("%s is a copy of an object in a room copied more than once, so Grove cannot tell which room copy it belongs to. It stays in the Godot view only and Grove will not add it later."%copy.node.name)
			continue
		if room.size()==1: copy.op.value.room_id=room[0]
		result.copies.append(copy)
	result.ops=result.copies.map(func(c): return c.op)
	# A copy that carries the key of a missing handle means a cut and paste
	# or a type change, not a delete.
	var carried={}
	for node in found.copies: carried[str(node.get_meta(KEY))]=true
	for t in TABLES:
		for id in base.get(t,{}):
			var key=t+"."+id
			var was=base[t][id]
			if was.zone!=view.zone or found.nodes.has(key) or not w[t].has(id): continue
			var label="%s (%s)"%[was.name,key]
			if carried.has(key):
				result.notes.append(label+" was replaced by another node in Godot. Grove kept the object and put its node back.")
			elif Parts._canonical(w[t][id])!=Parts._canonical(was):
				result.notes.append(label+" was deleted in Godot and changed in Grove. Grove kept it.")
			else:
				result.ops.append({"op":"remove","table":t,"id":id})
	for node in found.other:
		result.notes.append("%s exists only in Godot and is not part of the game."%node.name)
	for key in found.nodes:
		if found.nodes[key].get_script():
			result.notes.append("%s has a script. Grove does not store scripts, so it stays in the Godot view only."%key)
	return result

# A room shell patch also moves, turns and lifts the room's members
# (room_group.gd). Apply shells first, and give each edited member of a moved
# room its full placement as Godot showed it, so the room does not carry the
# member away from that spot. A null elevation keeps it following the ground.
static func _rooms_first(ops:Array,w:Dictionary)->Array:
	var shells=[]
	var rest=[]
	for op in ops:
		if op.table=="props" and RoomGroup.is_room(w.props[op.id]): shells.append(op)
		else: rest.append(op)
	var rooms=shells.map(func(op): return op.id)
	for op in rest:
		var obj=w[op.table][op.id]
		if op.table=="props" and obj.get("room_id") in rooms:
			var value={"pos":obj.pos,"yaw":obj.get("yaw",0),"elevation":obj.get("elevation")}
			value.merge(op.value,true)
			op.value=value
	return shells+rest

# Apply the batch. If Grove refuses it, apply the edits one at a time, keep the
# ones that pass and note the rest with Grove's reason.
static func _apply(ops:Array,w:Dictionary,report:Dictionary)->Dictionary:
	var whole=Store.apply(w,{"ops":ops})
	if not whole.has("error"):
		report.ops=ops
		return whole.world
	var next=w
	for op in ops:
		var one=Store.apply(next,{"ops":[op]})
		if one.has("error"):
			var reason=one.error.get_slice("\n",0)
			match op.op:
				"remove": report.notes.append("%s (%s.%s) was deleted in Godot, but Grove kept it: %s"%[w[op.table][op.id].name,op.table,op.id,reason])
				"put": report.notes.append("Grove did not add %s, a copy made in Godot: %s The copy stays in the Godot view only and Grove will not add it later."%[op.value.name,reason])
				_: report.notes.append("Grove refused a Godot edit: "+reason)
		else:
			next=one.world
			report.ops.append(op)
	return next

# One editor boundary. Three-way check of each handle against base and the
# current world: Godot's placement edits, deletes and copies commit as one
# Grove history entry, Grove wins when both sides changed the same object, and
# anything Grove cannot store snaps back with a note. Then the scene is
# rebuilt from the world.
# idle is false while Studio is busy, reviewing a change or focused.
static func reconcile(view:Dictionary,db,art,idle:bool,zone:String)->Dictionary:
	var report={"ops":[],"notes":[],"committed":false,"rebuilt":false,"held":false,"has_native_only":false}
	var found=handles(view.root,view.known)
	var edits=_edits(view,found)
	if not idle:
		var pending=not edits.is_empty()
		for node in found.copies:
			if node.get_class()=="Node3D" and found.nodes.has(str(node.get_meta(KEY))): pending=true
		for t in TABLES:
			for id in view.base.get(t,{}):
				if view.base[t][id].zone==view.zone and not found.nodes.has(t+"."+id): pending=true
		if pending:
			report.held=true
			report.notes.append("Grove kept your Godot edits in the view because it is busy, reviewing a change or in focused mode.")
		return report
	var w=db.world
	var ops=[]
	for edit in edits:
		if edit.change.has("error"):
			report.notes.append(edit.label+" "+edit.change.error)
			continue
		var now=w[edit.table].get(edit.id)
		if now==null or now.zone!=view.zone:
			report.notes.append(edit.label+" was removed or moved to another zone in Grove. Grove dropped the Godot edit.")
			continue
		var was=view.base[edit.table][edit.id]
		if PLACEMENT.any(func(f): return Parts._canonical(now.get(f))!=Parts._canonical(was.get(f))):
			report.notes.append(edit.label+" was also moved in Grove. Grove kept its own placement.")
			continue
		ops.append({"op":"patch","table":edit.table,"id":edit.id,"value":edit.change.value})
	var changes=added_copied_deleted(view,found,w)
	report.notes.append_array(changes.notes)
	var next=_apply(_rooms_first(ops,w)+changes.ops,w,report) if ops or changes.ops else w
	var added=changes.copies.filter(func(c): return report.ops.has(c.op)).map(func(c): return c.node)
	for node in found.copies:
		if not node in added: node.remove_meta(KEY)
	if report.ops:
		report.notes.append_array(Placement.warnings(next,Store.compare(w,next)))
		var err=db.commit(next,db.revision)
		if err:
			report.notes.append("Grove could not save your Godot edits. "+err)
			report.held=true
			return report
		report.committed=true
		w=db.world
		# build() makes a handle for each new record, so a committed copy goes.
		for node in added:
			if not is_instance_valid(node): continue
			for child in node.get_children():
				if child.owner==view.root: child.reparent(view.root)
			found.copies.erase(node)
			node.free()
	# Read these before build() frees handles of removed records.
	var nested=found.nodes.values().any(func(n): return n.get_parent()!=view.root)
	report.has_native_only=not found.copies.is_empty() or not found.other.is_empty() or found.nodes.values().any(func(n): return n.get_script()!=null)
	if not w.zones.has(zone): zone=w.start
	if not is_same(w,view.base) or edits or nested or found.nodes.size()<view.known.size() or zone!=view.zone or view.root.get_node_or_null("_ground")==null:
		build(view,w,zone,art)
		report.rebuilt=true
	return report
