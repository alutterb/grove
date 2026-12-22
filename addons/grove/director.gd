@tool
extends RefCounted
const Model = preload("res://addons/grove/model.gd")
const Graph = preload("res://addons/grove/graph.gd")
const WORLD_ROLES = ["structures","simulation","progression","continuity","translation","archivist","economy","diplomacy","partition","atlas"]
const NEW_ROLES = ["gameplay","quests","level","combat","structures"]
const META_KEYS = ["summary","notes","explanation","reasoning"]

const DIRECTOR = """Split this design brief into ordered tasks. Respond with JSON only, exactly
{"tasks":[{"role":"level","target":"new","request":"Create a zone with ID coast and a portal from main to it."},{"role":"textures","target":"props.dock","request":"Give the dock a wood texture."}]}
Use actual requests, consistent IDs, no examples. Role level creates connected zones and props. Role structures builds walkable rooms, multistory buildings, stairs, bridges, ramps, tunnels and decks. Gameplay creates actors, pickups, items and goals. Quests creates quests with dialogue and backlinks. Combat creates enemies. Only those roles may use target new. Target a single record like props.dock for writing (text), textures, modeling (shape), lighting (zones), animation (actor patrol) or combat. Use terrain for a selected zone's biome and landforms, architecture for a selected building's layout and detail for a procedural mesh's LOD distances. For the selected actor use level (position and elevation), animation (patrol stops), simulation (schedules and reactions) or residents (trust, memories and priorities). For elevated travel the project must have simulation enabled first. For a selected goal use deadlines (timer settings). Mention the exact IDs in every instruction. You may add new records. Edit existing records only if selected. Preserve unrelated records, permissions and game systems. Return tasks only."""

static func request(model,id:String,text:String,source:Dictionary,active:Dictionary,notes:Array) -> Dictionary:
	var cfg = Model._config("general")
	var focused = active.get("table")=="props" and source.props.has(active.get("id"))
	var question = DIRECTOR+"\nWorld data:\n"+Model._context(text,source,active)+"\nDesign brief:\n"+text
	var allowed = ["writing","textures","modeling"]
	if focused:
		var prop = source.props[active.id]
		var site_role = Model.Campaign.site_prop_role(prop)
		var options = '"writing" (text), "textures" (surface or tint), "modeling" (shape or size)'
		if prop.get("kind","")=="level":
			allowed.append("structures")
			options += ', "structures" (walkable geometry, elevation, doors, windows, rails, roof and stairs)'
		elif Model.RoomModel.can_design(source,active):
			allowed.append("structures")
			options += ', "structures" (convert this cube into any walkable interior and describe all its furnishings together as one task)'
		elif prop.has("room_id"):
			allowed.append("structures")
			options += ', "structures" (replace this furnishing with a different object)'
		if site_role:
			allowed.append(site_role)
			options += ', "architecture" (building layout, doors, roof, windows, walls)' if site_role=="architecture" else ', "detail" (mesh detail distances or LOD)'
		question = """You are planning edits to a single %s. For each requested change choose a specialist and task. Return ONLY a JSON dictionary mapping role to task. Keys must be one of %s. Do not add other fields. Split requests. Example: {"writing":"Set text to Rain","textures":"Give it a wood texture."}
Request: %s"""%[prop.get("kind",""),options,text]
	var review = {}
	var answer = await Model.Feedback.single(model,cfg,id,question,_tasks.bind(focused,allowed,active),review)
	notes.append_array(review.get("notes",[]))
	return answer

static func _tasks(raw:String,focused:bool,allowed:Array,active:Dictionary) -> Dictionary:
	var parsed = Model.Store.parse_object(raw)
	if parsed.has("error"): return parsed
	var doc:Dictionary = parsed.doc
	if doc=={"tasks":[]} or (focused and doc.is_empty()):
		return Model.Store.person_issue("The director finished without any tasks.",true)
	var tasks = []
	if focused:
		for role in doc:
			if role in META_KEYS: continue
			if role not in allowed: return {"error":"Choose a supported role for this prop from "+", ".join(allowed)+". Unknown role: "+str(role)+"."}
			if not doc[role] is String or not doc[role].strip_edges():
				return {"error":"Supply a non-empty task string for "+role+"."}
			tasks.append({"role":role,"request":doc[role],"target":"props."+active.id})
	elif doc.get("tasks") is Array:
		tasks=doc.tasks
	if not tasks: return {"error":"Supply at least one task per team brief."}
	return {"tasks":tasks}

static func scope_for(step,explicit:bool,draft:Dictionary,source:Dictionary,active:Dictionary) -> Dictionary:
	if not step is Dictionary or step.size()!=3 or not step.get("role") is String or step.role=="general" or step.role not in Model.roles() or not step.get("request") is String or not step.request.strip_edges() or not step.get("target") is String:
		return {"error":"A team task needs a non-director role, target and a request."}
	var scope = {}
	if step.target=="world":
		if not explicit or step.role not in WORLD_ROLES: return {"error":"Use an explicit @role world assignment for project settings."}
		scope={"table":"project"}
	elif step.target=="new":
		if step.role not in NEW_ROLES: return {"error":"Select a record for "+step.role+"."}
	else:
		var ref = step.target.split(".")
		var table = ref[0].to_lower() if ref.size()==2 else ""
		var hit = Graph.match_id(draft.get(table,{}),ref[1]) if table in Model.TABLES else {}
		if hit.has("ambiguous"):
			return {"error":"Several records match "+step.target+". Use the exact ID."}
		if not hit.has("id"):
			return {"error":"A handoff targets an unknown record. Check "+step.target+"."}
		scope = {"table":table,"id":hit.id}
		if not explicit and source.get(table,{}).has(hit.id) and scope!=active:
			return {"error":"The director tried to edit an unselected record ("+step.target+"). Select it or name the target on an @role line."}
	return scope
