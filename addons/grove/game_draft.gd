@tool
extends "res://addons/grove/brief.gd"
## A one-prompt brief. The model names things and describes interactions.
## Only Grove assigns record IDs, positions, links and progression rules.
const Room = preload("res://addons/grove/room_design.gd")
const MAX_SCENES = 8
# Check routes explores return trips and each open conversation at every
# step. Keep the branching factor small even on an eight-zone route.
const MAX_STEPS = 4
const MAX_GUIDES = 2
# Leave the middle clear between spawn, the two doors and the portals.
const SPOTS = [[-3,2],[3,1],[-3,-2],[3,-3],[-7,3],[7,3],[-7,-1],[7,-1],[-3,6],[3,6],[-7,-5],[7,-5]]
const PROMPT = """Design a short playable game from the request. Return one JSON object with original content.
{
  "title":"Night Shift", "mood":"noir",
  "scenes":[
    {"name":"Yard", "style":"desert", "description":"The signal has gone dark.", "goal":"Find the code",
     "objects":[
       {"name":"Keeper","kind":"guide","text":"Try the old mast.","step":"Ask the keeper for help"},
       {"name":"Mast","kind":"antenna","color":"#cf8056","step":"Read the code on the mast","text":"The code is blue."}
     ]},
    {"name":"Relay", "style":"industrial", "room":{"name":"Control room","style":"workshop"}, "goal":"Restore the signal",
     "objects":[
       {"name":"Blue switch","kind":"console","step":"Press the blue switch","text":"The beacon lights up."},
       {"name":"Tool rack","kind":"cabinet"}
     ]}
  ]
}
Use 2 to %d scenes in travel order. Give each a distinct name, short description, goal and 2 to 8 objects.
List objects in play order. Each object with a step advances the goal when used or spoken to.
Write 1 to %d steps per scene. Name the object in each instruction. Omit step for scenery.
Use text for clues, dialogue and feedback. Completing a goal opens the next scene. End with a final interaction.
Choose a mood from %s. Scene styles are %s.
For interiors include room with a name and style from %s. All objects go inside. Omit room outdoors.
Choose object kinds from %s. Outdoors you can include up to %d guides (kind guide, with dialogue in text).
Use unique names up to 80 characters. Optional color is #rrggbb. Grove supplies positions, IDs, portals and rules.
Request
"""

var scenes = []

# A request for a whole game, such as "build a 3d horror rpg", in the
# ordinary prompt box. A quoted line is content, not a request.
static func wants(text:String) -> bool:
	var words = RegEx.create_from_string('"[^"]*"|“[^”]*”').sub(text.to_lower()," line ",true)
	return RegEx.create_from_string(r"\b(?:build|make|create|design|draft) (?:me )?(?:a|an) (?:[a-z0-9-]+ ){0,4}(?:game|rpg)\b").search(words) != null

static func prepare(text:String,model,model_id:String) -> Dictionary:
	if text.strip_edges().is_empty() or text.length()>16000:
		return {"error":"Describe the game in 1 to 16,000 characters."}
	var kinds = Room.Nav.SIZE.keys() + Room.Furniture.SIZES.keys()
	kinds.erase("house") # Larger than a placement slot.
	var prompt = PROMPT % [
		MAX_SCENES, MAX_STEPS, ", ".join(Graph.SKINS), ", ".join(Graph.STYLES),
		", ".join(Room.STYLE_FLOOR.keys()), ", ".join(kinds), MAX_GUIDES
	]
	var reply = await model.request_game(prompt+text,model_id)
	if reply.has("error"): return reply
	var doc = Store.parse(reply.raw) if reply.get("raw") is String else {}
	if not doc.get("scenes") is Array or not doc.scenes:
		return {"error":"The model returned no scenes. Describe the places and what the player should do in each."}
	return new()._build(doc)

static func _label(value,limit:=80) -> String:
	if not value is String or value.length()>limit or "\n" in value: return ""
	return value.strip_edges()

func _build(doc:Dictionary) -> Dictionary:
	_start(Store.blank(),{})
	var title = _label(doc.get("title"),100)
	if not title:
		title = "Untitled"
		repairs.append("The model gave no usable title. Grove used Untitled.")
	var theme = draft.theme.duplicate()
	if doc.get("mood") in Graph.SKINS: theme.mood=doc.mood
	elif doc.has("mood"): repairs.append("Grove used a neutral mood.")
	var project = [
		{"op":"project","value":{"title":title}},
		{"op":"project","value":{"theme":theme}}
	]
	var issue = _local_ops({"ops":project},title)
	if issue: return {"error":issue}
	if doc.scenes.size()>MAX_SCENES: repairs.append("Grove kept the first eight scenes.")
	for i in mini(doc.scenes.size(),MAX_SCENES):
		var scene = doc.scenes[i]
		var name = _label(scene.get("name")) if scene is Dictionary else ""
		if not name:
			repairs.append("Skipped scene %d. It needs a name."%(i+1))
			continue
		issue = _scene(scene,name)
		if issue: repairs.append("Skipped %s. %s"%[name,issue])
	if not scenes:
		return {"error":"Grove could not build any scenes.\n"+"\n".join(repairs.slice(0,6))}
	if scenes.size()==1: repairs.append("Only one scene is ready. Edit the prompt to try for more.")
	# Link survivors in order. A rejected middle scene must leave no dangling
	# portal, missing prerequisite or reference to an unplaced object.
	for i in range(1,scenes.size()):
		var previous = scenes[i-1]
		var current = scenes[i]
		var forward = _passage(previous.zone,current.zone,false)
		var back = _passage(current.zone,previous.zone,true)
		if forward.has("error"): return forward
		if back.has("error"): return back
		forward.value.pos = [0,-10]
		forward.value.arrival = [0,7]
		back.value.arrival = [0,-7]
		var gate = {"flags":{"cleared_"+previous.zone:true}}
		forward.value.requires = gate
		var unlock = {"op":"patch","table":"goals","id":previous.goal,"value":{"effects":gate}}
		var next_goal = {"op":"patch","table":"goals","id":current.goal,"value":{"requires":gate}}
		issue = _local_ops({"ops":[forward,back,unlock,next_goal]},"Connect "+previous.zone+" to "+current.zone)
		if issue: return {"error":issue}
	var result = _finish()
	result.scenes = scenes
	return result

func _scene(scene:Dictionary,name:String) -> String:
	if not scene.get("objects") is Array or not scene.objects: return "The model gave no objects."
	for other in scenes:
		if draft.zones[other.zone].name.nocasecmp_to(name)==0:
			return "Another scene has this name."
	var n = str(scenes.size()+1)
	var zone = "main" if not scenes else "scene_"+n
	var place = {"name":name,"style":scene.get("style","empty")}
	if place.style not in Graph.STYLES:
		place.style="empty"
		repairs.append(name+" uses an empty background. Grove couldn't use the suggested style.")
	place.description = _label(scene.get("description"),500)
	if not place.description: place.description=name
	var ops = [{"op":"patch" if not scenes else "put","table":"zones","id":zone,"value":place}]
	var room = scene.get("room",{})
	if not room is Dictionary:
		repairs.append(name+" has no room. Grove placed the objects outdoors.")
		room={}
	var room_id = "room_"+n if room else ""
	if room:
		var room_name = _label(room.get("name"))
		if not room_name: room_name="Room "+n
		var anchor = {"kind":"box","pos":[0,0],"name":room_name,"zone":zone}
		ops.append({"op":"put","table":"props","id":room_id,"value":anchor})
	# Work on a disposable scene until its objects and goal validate together.
	var base = Store.apply(draft,{"ops":ops})
	if base.has("error"): return base.error
	var objects = _objects(scene.objects,name,room_id,Room._taken(base.world))
	if not objects: return "No objects fit the scene."
	if room:
		var layout = _room(base.world,room_id,room,objects)
		if layout.has("error"): return layout.error
		ops.append_array(layout.ops)
	else:
		ops.append_array(_outdoors(zone,objects))
	var placed = objects.filter(func(obj):return obj.has("id"))
	if not placed: return "No objects fit the room."
	var goal = _label(scene.get("goal"))
	if not goal: goal="Explore "+name
	var goal_id = "goal_"+n
	var steps = _goal_steps(placed,name)
	ops.append({"op":"put","table":"goals","id":goal_id,"value":{"name":goal,"steps":steps}})
	var issue = _local_ops({"ops":ops},name)
	if not issue: scenes.append({"zone":zone,"room":room_id,"goal":goal_id,"count":placed.size()})
	return issue

func _objects(items:Array,scene:String,room_id:String,taken:Dictionary) -> Array:
	var objects = []
	var guides = 0
	if items.size()>SPOTS.size(): repairs.append(scene+" uses only the first 12 objects.")
	for i in mini(items.size(),SPOTS.size()):
		var item = items[i]
		var name = _label(item.get("name")) if item is Dictionary else ""
		if not name:
			repairs.append("%s · Skipped object %d. It needs a name."%[scene,i+1])
			continue
		var kind = _label(item.get("kind")).to_lower()
		# A child name matching its auto-assigned ID would be renamed by
		# the room compiler. Keep the display name and goal binding together.
		if room_id and name.to_lower().begins_with(room_id+"_"):
			name=name.replace("_"," ")
		var spec = {"kind":kind}
		if item.has("color"):
			var color = _label(item.color).to_lower()
			color=Trail.COLORS.get(color,color)
			if color.length()==7 and color.begins_with("#") and Color.html_is_valid(color):
				spec.color=color
			else:
				repairs.append("Grove couldn't use the color for "+name+".")
		if room_id:
			for field in ["size","scale"]:
				if item.has(field): spec[field]=item[field]
		var line = _label(item.get("text"),1000)
		var prop = {}
		if kind=="guide" and not room_id:
			if not line:
				prop={"error":"A guide needs a line to say."}
			elif guides>=MAX_GUIDES:
				prop={"error":"A scene can have two guides."}
			else:
				guides+=1
				if spec.has("color"): prop.color=spec.color
		elif kind=="house":
			prop={"error":"Choose a smaller object."}
		else:
			# Reject malformed items individually before giving the room its
			# whole layout. Only the shared room compiler decides what fits.
			prop=Room._item(spec)
		if prop.has("error"):
			repairs.append("%s · Skipped %s. %s"%[scene,name,prop.error])
			continue
		spec.name=Room._unique(taken,name)
		var step = _label(item.get("step"),300)
		if item.has("step") and not step: repairs.append("Skipped an invalid step for "+spec.name+".")
		objects.append({"spec":spec,"prop":prop,"text":line,"step":step})
	return objects

static func _outdoors(zone:String,objects:Array) -> Array:
	var ops = []
	for i in objects.size():
		var obj = objects[i]
		obj.id = zone+"_object_"+str(i+1)
		var record = obj.prop
		record.merge({"name":obj.spec.name,"zone":zone,"pos":SPOTS[i]})
		var guide = obj.spec.kind=="guide"
		if guide:
			record.dialogue=obj.id+"_line"
			var line = {"speaker":obj.id,"text":obj.text,"choices":[]}
			ops.append({"op":"put","table":"dialogue","id":record.dialogue,"value":line})
		elif obj.text: record.text=obj.text
		ops.append({"op":"put","table":"actors" if guide else "props","id":obj.id,"value":record})
	return ops

func _room(world:Dictionary,id:String,room:Dictionary,objects:Array) -> Dictionary:
	var name = world.props[id].name
	var style = _label(room.get("style","studio"))
	if style not in Room.STYLE_FLOOR:
		style="studio"
		repairs.append(name+" uses the studio style.")
	var design = {"name":name,"style":style,"doors":["front","back"],"items":[]}
	for obj in objects:
		design.items.append(obj.spec)
	var plan = Model.RoomModel.plan({"room":design},world,{"table":"props","id":id})
	if plan.has("error"): return plan
	for warning in plan.get("room_warnings",[]):
		repairs.append(name+" · "+warning)
	# The compiler can reorder seats and skip furniture. Bind only actual
	# child IDs and keep goal steps in the player's original order.
	var placed = {}
	for op in plan.ops:
		if op.op=="put": placed[op.value.name]=op
	for obj in objects:
		if not placed.has(obj.spec.name): continue
		var op = placed[obj.spec.name]
		obj.id=op.id
		if obj.text: op.value.text=obj.text
	return plan

func _goal_steps(objects:Array,scene:String) -> Array:
	var steps = []
	for obj in objects:
		if obj.step:
			var event = "talk" if obj.spec.kind=="guide" else "interact"
			steps.append({"on":event,"target":obj.id,"label":obj.step})
	if steps.size()>MAX_STEPS:
		repairs.append(scene+" keeps all its objects. Only the first four steps count toward the goal.")
		steps.resize(MAX_STEPS)
	if not steps:
		var first = objects[0]
		var talk = first.spec.kind=="guide"
		var label = ("Talk to " if talk else "Use ")+first.spec.name
		steps.append({"on":"talk" if talk else "interact","target":first.id,"label":label})
		repairs.append('%s had no usable steps. Grove added "%s".'%[scene,label])
	return steps
