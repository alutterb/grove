@tool
extends RefCounted
## The model describes a room in local space. Grove assigns IDs and applies
## the selected prop's transform when compiling the room into a proposal.
const Furniture=preload("res://addons/grove/furniture.gd")
const Assembly=preload("res://addons/grove/assembly_model.gd")
const Design=preload("res://addons/grove/room_design.gd")

static func can_design(w:Dictionary,scope:Dictionary)->bool:
	if scope.get("table")!="props":return false
	var prop=w.get("props",{}).get(scope.get("id",""),{})
	return Design.eligible(prop)

static func wants(text:String,w:Dictionary,scope:Dictionary)->bool:
	if scope.get("table")!="props":return false
	var prop=w.get("props",{}).get(scope.get("id",""),{})
	if not prop.has("room_id") and not Design.eligible(prop):return false
	var words=RegEx.create_from_string('"[^"]*"|“[^”]*”').sub(text.to_lower()," line ",true)
	if prop.has("room_id"):
		if Assembly.wants(words):return false
		if RegEx.create_from_string(r"\breplace .+? with ").search(words):return true
		var change=RegEx.create_from_string(Design.COMMAND).search(words)
		if not change:return false
		return not RegEx.create_from_string(r"^(?:bit|little|few|lot|member of) ").search(change.get_string(3))
	if Design.wants(words):return true
	# Model prompts can describe an interior without using the command grammar.
	var target=r"(?:(?:this|the|my) (?:selected )?(?:blank )?(?:object|cube|box|block)|this|it)"
	if RegEx.create_from_string(r"\b(?:furnish|outfit) "+target+r"\b").search(words):return true
	var build=RegEx.create_from_string(r"\b(?:build|design|create) (.+?) (?:inside|in|from|using) "+target+r"\b").search(words)
	if build:return Design.wants("turn it into "+build.get_string(1))
	var m=RegEx.create_from_string(r"\b(?:use|reimagine|design|repurpose|remodel) "+target+r" (?:as|into) (.+)").search(words)
	return m!=null and Design.wants("turn it into "+m.get_string(1))

static func query(text:String,w:Dictionary,scope:Dictionary)->String:
	var selected=w.props[scope.id]
	var anchor={"id":scope.id,"name":selected.get("name","")}
	for key in ["box_size","scale","yaw","pos","elevation"]:
		if selected.has(key):anchor[key]=selected[key]
	var dimensions={}
	for kind in Furniture.SIZES:
		var d:Vector3=Furniture.SIZES[kind]
		dimensions[kind]=[snappedf(d.x,.01),snappedf(d.z,.01)]
	var task="""Design an original walkable room around the selected cube. Match the user's request and art direction. Include only the items the designer names. Match the requested counts. Add other items only if the designer asks you to furnish or decorate the room. Give each item its own entry, including repeats. Keep a clear route from each door.
Return only JSON in this format. Replace the example with your design.
{"room":{"type":"room","name":"Signal House","style":"gallery","doors":["front"],"windows":true,"roof":true,"floor_finish":"stone","wall_finish":"plain","items":[{"kind":"desk","name":"Corner desk","pos":[-2,-2],"yaw":0},{"kind":"chair","name":"Swivel chair","pos":[-2,-1],"yaw":180,"color":"#39597e"}]}}
Room settings include style, floor_finish, wall_finish, width, depth, rise and doors. The selected object supplies the origin. Each item can have a kind, name, local pos [x,z] in metres (+x right, +z front), yaw in degrees, scale and color. Omit pos for automatic placement. Omit items to use a built-in layout (%s).
Furniture footprints [width,depth] in metres: """ % ", ".join(Design.LAYOUTS.keys())
	if selected.has("room_id"):
		task="""Replace only the selected furnishing. Return JSON like {"item":{"kind":"desk","name":"Drawing desk"}}. Match the user's description. The current item supplies position, room, ID and connections. Optional color #rrggbb, scale, yaw in degrees if requested.
Furniture footprints [width,depth] in metres: """
	task+=JSON.stringify(dimensions)+"\nOther kinds: "+", ".join(Design.Nav.SIZE.keys())+". A box may have size [width,height,depth] in metres.\n"
	task+='For a custom object use kind assembly, a name, size [width,height,depth] in metres and a parts array. Optional inks override individual channels, e.g. {"body":"#8acbd1","trim":"#354a67"}. The renderer understands these assembly fields. '+Assembly.DIRECTIONS
	return task+"\nSelection: "+JSON.stringify(anchor)+"\nArt direction: "+JSON.stringify(w.get("theme",{}))+"\nRequest: "+text

static func plan(reply:Dictionary,w:Dictionary,scope:Dictionary)->Dictionary:
	var prop=w.get("props",{}).get(scope.get("id",""),{})
	var replace=scope.get("table")=="props" and prop.has("room_id")
	if not replace and not can_design(w,scope):return {"error":"Select a plain box for the room."}
	var field="item" if replace else "room"
	if reply.keys()!=[field] or not reply[field] is Dictionary or reply[field].is_empty():
		return {"error":"Return one design inside the %s field."%field}
	var room={"items":[reply.item.duplicate(true)]} if replace else reply.room.duplicate(true)
	var items=room.get("items",[])
	if not items is Array:return {"error":"Supply an array of room items."}
	for item in items:
		if not item is Dictionary:return {"error":"Supply a room item record."}
		if item.get("kind")!="assembly" or not item.get("parts") is Array: continue
		var mesh=Assembly.Atelier.recipe("assembly",0,"dune")
		if item.has("size"): mesh.size=item.size
		mesh.design={"title":item.get("name","Assembly"),"parts":item.parts}
		mesh.collision={"mode":"fitted","level":0}
		if item.has("inks"):mesh.inks=item.inks
		item.erase("inks")
		item.erase("size")
		item.erase("parts")
		item.kind="box"
		item.mesh=mesh
	if replace:
		var patch=Design.item_patch(prop,items[0])
		if patch.has("error"):return patch
		return {"ops":[{"op":"patch","table":"props","id":scope.id,"value":patch}]}
	return Design.plan(w,scope,room,true)
