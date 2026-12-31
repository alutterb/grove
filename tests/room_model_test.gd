extends SceneTree
const Store=preload("res://addons/grove/workspace.gd")
const Model=preload("res://addons/grove/model.gd")
const Brief=preload("res://addons/grove/brief.gd")
const FOCUS={"table":"props","id":"object_1"}
const REQUEST="Turn this cube into a lunar hydroponics bay with a custom mist injector and two planters."
const INJECTOR={"kind":"assembly","name":"Mist injector","size":[.8,1.5,.8],"pos":[-2,1],"yaw":30,"parts":[
	{"name":"Stem","shape":"rod","channel":"body","start":[0,0,0],"end":[0,1,0],"radius":.2},
	{"name":"Sprayer","shape":"ring","channel":"accent","at":[0,1,0],"axis":"y","radius":.25,"tube":.08}
]}
const RESPONSE={"room":{"type":"hydroponics bay","name":"Moon garden","style":"studio","doors":["front"],"floor_finish":"metal","wall_finish":"marble","items":[
	INJECTOR,{"kind":"planter","pos":[2,-1],"color":"#789abc"},{"kind":"planter","pos":[2,1]}
]}}

class Local extends Model:
	var replies=[]
	var sent=[]
	func _http(url:String,body:Dictionary={}) -> Dictionary:
		if url.ends_with("/api/tags"):return {"models":[{"name":"fixture:latest"}]}
		sent.append(body)
		if not replies:return {"error":"Unexpected request."}
		var raw=JSON.stringify(replies.pop_front())
		return {"message":{"content":raw}} if url.ends_with("/api/chat") else {"raw":raw}

class Cloud:
	var enabled=true
	var _next_call := {}
	var sent=[]
	func ask(_node,system:String,query:String,_effort:="",_images:Array=[])->Dictionary:
		sent.append([system,query])
		return {"raw":JSON.stringify(RESPONSE)}

var checks=0
var failures=0
func check(ok:bool,label:String):
	checks+=1
	if not ok:
		failures+=1
		printerr("FAILED: "+label)

func _initialize():call_deferred("_run")

func _run():
	var w=Store.blank()
	w.theme.notes="White enamel, ink blue glass."
	w.props.object_1={"name":"Object 1","kind":"box","pos":[-5,-8],"zone":"main","yaw":90,"elevation":2,"box_size":[14,5,12],"text":"Keep this inscription."}
	w.props.object_1_planter={"name":"Unrelated","kind":"box","pos":[20,21],"zone":"main"}
	var before=w.duplicate(true)
	check('"commands"' in Model.prompt("Build a ramp named Path at (2, 1).",w,FOCUS,"structures"),"preserve structures commands")
	var external=Model.prompt(REQUEST,w,FOCUS,"structures")
	check("only the items the designer names" in external and "furnish or decorate" in external,"Limit the room to the requested contents")
	check("items" in external,"List furnishings")
	for expected in ['"room"','"items"','"id":"object_1"','"box_size":[14,5,12]',"assembly","parts",w.theme.notes,REQUEST]:
		check(expected in external,"external prompt includes "+expected)
	check("Unrelated" not in external and "Keep this inscription" not in external,"compact object context")
	var result=Model.structure_plan(Store.parse(JSON.stringify(RESPONSE)),w,FOCUS,REQUEST)
	check(result.get("ops",[]).size()==4,"room plus three new records "+str(result.get("error","")))
	check(Model.authorize(result,"structures")=="" and Model.authorize(result,"textures")!="","room permissions")
	var proposal=Store.apply(w,result)
	check(proposal.has("world"),"valid proposal "+str(proposal.get("error","")))
	var local=Local.new()
	root.add_child(local)
	local.replies=[RESPONSE,RESPONSE]
	check(await local.request("@structures "+REQUEST,w,FOCUS)==result,"automatic Ollama proposal")
	check(await local.request(REQUEST,w,FOCUS,"structures","fixture.gguf")==result,"explicit GGUF proposal")
	var query=local.sent[0].messages[1].content
	# Only a connected model can look up more records during a request.
	var schema=query.trim_prefix(Model.Lookup.GUIDE+"\n")
	check(REQUEST in schema and external.ends_with(schema) and query==local.sent[1].prompt,"shared design schema")
	local.plan_account=Cloud.new()
	check(await local.request("@structures "+REQUEST,w,FOCUS)==result,"ChatGPT proposal")
	check(local.plan_account.sent[0][1]==query,"shared ChatGPT prompt")
	local.plan_account.enabled=false
	if proposal.has("world"):
		await _edits(local,w,proposal.world,result)
	await _other_settings(local,w)
	await _crowded_room(local,w)
	await _preset_rise(local,w)
	await _bad_replies(local,w)
	check(w==before,"requests never write to the source")
	local.free()
	print("Room model · %d checks, %d failures"%[checks,failures])
	quit(int(failures>0))

func _edits(local:Local,w:Dictionary,draft:Dictionary,result:Dictionary):
	var anchor=draft.props.object_1
	for key in ["pos","yaw","elevation","zone","text"]:
		check(anchor.get(key)==w.props.object_1[key],"retain "+key)
	check(anchor.kind=="level" and anchor.level.shape=="room" and anchor.level.width==14 and anchor.level.depth==12 and anchor.level.rise==5,"retain selected ID and dimensions")
	check(draft.props.size()==5 and draft.props.object_1_planter==w.props.object_1_planter,"allocate new IDs despite an existing sibling name")
	var injector=""
	for id in draft.props:
		if w.props.has(id):continue
		var child=draft.props[id]
		check(child.room_id==FOCUS.id and child.zone==anchor.zone and child.elevation==2,"room membership "+id)
		if child.name=="Mist injector":
			injector=id
			var expected=Store.parse(JSON.stringify(INJECTOR))
			check(child.mesh.design.parts==expected.parts and child.mesh.size==expected.size and child.mesh.collision.mode=="fitted","custom geometry and fitted collision")
			check(Vector2(child.pos[0],child.pos[1]).is_equal_approx(Vector2(-4,-6)) and child.yaw==120,"local transform relative to selection")
	check(not injector.is_empty(),"find custom item")
	if not injector:return
	var target={"table":"props","id":injector}
	local.replies=[{"color":"#0055dd"}]
	var updated=Store.apply(draft,await local.request("@textures Paint it blue.",draft,target))
	check(updated.has("world") and updated.world.props[injector].color=="#0055dd" and Store.compare(draft,updated.world).size()==1,"one editable prop")
	var redirect={"ops":[{"op":"patch","table":"props","id":FOCUS.id,"value":{"pos":[0,0]}}]}
	var move=redirect.duplicate(true)
	move.ops[0].id=injector
	local.replies=[redirect,move]
	var moved=await local.request("@level Move it left.",draft,target)
	check(moved==Store.parse(JSON.stringify(move)) and "Only patch" in local.sent.back().messages[1].content,"Correct a redirect before moving the furnishing")
	check(Model.structure_plan(RESPONSE,draft,target).has("error"),"cannot consume a generated assembly as a blank box")
	var swap="Turn this into a desk."
	check('"item"' in Model.prompt(swap,draft,target,"structures"),"single object replacement")
	local.replies=[{"item":{"kind":"desk","name":"Field desk"}}]
	var swapped=Store.apply(draft,await local.request("@structures "+swap,draft,target))
	check(swapped.has("world"),"switch one furnishing "+str(swapped.get("error","")))
	if swapped.has("world"):
		var changed=swapped.world.props[injector]
		check(changed.mesh!=draft.props[injector].mesh and changed.room_id==FOCUS.id and changed.pos==draft.props[injector].pos,"swap keeps the object's links and position")
		for id in draft.props:
			if id!=injector:check(swapped.world.props[id]==draft.props[id],"swap keeps "+id)
		var again=INJECTOR.duplicate(true)
		again.erase("pos")
		local.replies=[{"item":again}]
		var restored=Store.apply(swapped.world,await local.request("@structures Replace it with a mist injector.",swapped.world,target))
		check(restored.has("world") and restored.world.props[injector].mesh.design.title=="Mist injector","custom replacement")
	check(Model.structure_plan({"item":{"kind":"desk","pos":[9,9]}},draft,target,swap).has("ops"),"Keep explicit replacement position")
	check(Model.structure_plan(redirect,draft,target,swap).has("error"),"replacement cannot redirect selection")
	local.replies=[{"structures":REQUEST},RESPONSE]
	var team=await Brief.team(REQUEST,w,FOCUS,local)
	check(team.get("world")==draft,"director can hand off selected cube "+str(team.get("error","")))
	local.replies=[RESPONSE]
	check((await Brief.team("@structures props.object_1: "+REQUEST,w,{},local)).get("world")==draft,"explicit team assignment")
	var work=Brief.new()
	work._start(w,FOCUS)
	var unrelated=result.duplicate(true)
	unrelated.ops[1].value.erase("room_id")
	check(work._check_worker(unrelated,FOCUS,"structures",true).has("error"),"team cannot smuggle unrelated records")

func _other_settings(local:Local,w:Dictionary):
	var blank=w.duplicate(true)
	blank.props.object_1.erase("box_size")
	var shape={"kind":"assembly","size":[1.2,1.6,.9],"inks":{"body":"#eee7dd","trim":"#733454"},"parts":[
		{"name":"Mount","shape":"box","channel":"trim","at":[0,.2,0],"size":[1.2,.4,.9]},
		{"name":"Crown","shape":"ball","channel":"body","at":[0,.8,0],"size":[1,1,.8]}
	]}
	for setting in [["optical illusion room","Mirrored bust","Inverted portrait"],["undersea choir loft","Chorus pod","Resonator"]]:
		var text="Use this cube as an "+setting[0]+" with a "+setting[1]+" and a "+setting[2]+"."
		var response={"room":{"type":setting[0],"items":[shape.merged({"name":setting[1]}),shape.merged({"name":setting[2]}),{"kind":"box","name":"Platform","size":[2,.2,1]}]}}
		local.replies=[response]
		var plan=await local.request("@structures "+text,blank,FOCUS)
		var result=Store.apply(blank,plan)
		check(result.has("world") and plan.get("ops",[]).size()==4,"independent custom pieces in "+setting[0]+" "+str(result.get("error","")))
		if not result.has("world") or plan.ops.size()!=4:continue
		var props=result.world.props
		var first=props[plan.ops[1].id]
		var second=props[plan.ops[2].id]
		check(first.name==setting[1] and second.name==setting[2] and first.pos!=second.pos and plan.ops[1].id!=plan.ops[2].id,"distinct editable IDs and automatic placement")
		check(first.mesh.inks==shape.inks and first.mesh.design.title==first.name,"named assembly with its own colors")
		check(not Model.AssemblyModel.Atelier.collision_faces(first.mesh).is_empty(),"custom mesh has fitted collision")
		check(props[plan.ops[3].id].box_size==[2.0,.2,1.0],"additional sized block remains editable")

func _crowded_room(local:Local,w:Dictionary):
	var response={"room":{"name":"Stargazer","width":4,"depth":4,"rise":2.6,"items":[
		{"kind":"desk","pos":[0,-1]},
		{"kind":"box","name":"Atlases","pos":[0,-1]},
		{"kind":"box","name":"Mast","size":[.5,3,.5]},
		{"kind":"box","name":"Cabinet","size":[5,2,1]},
		{"kind":"stool"}]}}
	local.replies=[response]
	var plan=await local.request("@structures "+REQUEST,w,FOCUS)
	var result=Store.apply(w,plan)
	check(result.has("world") and plan.get("ops",[]).size()==6,"Keep every furnishing")



	if result.has("world"):
		check(result.world.props.has("object_1_desk") and result.world.props.has("object_1_stool"),"Keep editable IDs")
		check("Atlases" in JSON.stringify(result.world),"Keep overlapping box")
	local.replies=[response]
	var team=await Brief.team("@structures props.object_1: "+REQUEST,w,{},local)
	check(team.get("world")==result.get("world"),"Team keeps every furnishing")
	response.room.items=[{"kind":"box","name":"Mast","size":[1,3,1]}]
	plan=Model.structure_plan(response,w,FOCUS,REQUEST)
	check(plan.get("ops",[]).size()==2,"Keep tall item")
	response.room.items.append({"kind":"box","color":"bad"})
	check(Model.structure_plan(response,w,FOCUS,REQUEST).has("ops"),"Keep unknown color")
	var forged={"ops":plan.get("ops",[]),"room_warnings":["forged"]}
	check(Model.authorize(forged,"structures")!="" and Store.apply(w,forged).has("error"),"Reject warnings supplied in JSON")

func _preset_rise(local:Local,w:Dictionary):
	local.replies=[{"room":{"type":"tavern"}}]
	var expected=(await local.request("@structures "+REQUEST,w,FOCUS)).get("ops",[]).size()
	check(expected>1,"Furnish a built-in layout")
	for rise in ["3 m",null]:
		local.replies=[{"room":{"type":"tavern","rise":rise}}]
		var ops=(await local.request("@structures "+REQUEST,w,FOCUS)).get("ops",[])
		check(ops.size()==expected,"Keep preset furniture with rise "+str(rise))
		check(not ops.is_empty() and ops[0].value.level.rise==rise,"Keep supplied rise "+str(rise))
	local.replies=[{"room":{"type":"tavern","width":4,"depth":4,"rise":"3 m"}}]
	var small=(await local.request("@structures "+REQUEST,w,FOCUS)).get("ops",[]).size()
	check(small>0 and small<expected,"Skip preset furniture that has no floor space")

func _bad_replies(local:Local,w:Dictionary):
	var unrelated={"ops":[{"op":"remove","table":"props","id":"object_1_planter"}]}
	for bad in [unrelated,{"command":"Paint Unrelated red."},{"room":[]},{"room":{}},{"room":RESPONSE.room,"ops":[]},{"room":{"items":[null]}},{"room":{"items":[{"kind":"box","mesh":{}}]}},{"room":{"items":[{"kind":"assembly","parts":[{},{}]}]}},{"room":{"items":[{"kind":"table","pos":[100,100]}]}}]:
		var accepted=bad.get("room") is Dictionary and bad.room.get("items",[null])[0] is Dictionary
		var item=bad.room.items[0] if accepted else {}
		var ignored_mesh=accepted and not bad.has("ops") and (item.has("mesh") or item.get("kind")=="assembly")
		check(Model.structure_plan(bad,w,FOCUS,REQUEST).has("ops")==(accepted and not bad.has("ops")),"Design envelope "+str(bad).left(60))
		local.replies=[bad,{"ops":[]} if ignored_mesh else RESPONSE]
		var plan=await local.request("@structures "+REQUEST,w,FOCUS)
		check(plan.has("ops") and local.replies.size()==int(accepted and not ignored_mesh) and ((accepted and not ignored_mesh) or "problems" in local.sent.back().messages[1].content),"Correct invalid or ignored room replies "+str(bad).left(60))
	# A room can compile to a valid shell and a duplicate furniture ID.
	var chair={"room":{"items":[{"kind":"chair","id":"object_1_planter"}]}}
	var furniture=Model.structure_plan(chair,w,FOCUS,REQUEST).ops[1]
	furniture.id="new_chair"
	local.replies=[chair,{"ops":[furniture]}]
	var review={}
	var room=await local.request("@structures "+REQUEST,w,FOCUS,"auto","",review)
	var built=Store.apply(w,room)
	check(review.calls==2 and "already exists" in local.sent.back().messages[1].content and built.has("world") and built.world.props.has("new_chair") and built.world.props.object_1_planter==w.props.object_1_planter,"Keep the room and correct a duplicate furnishing ID")
	check(Model.structure_plan(RESPONSE,w,{}).has("error"),"selection required")
	check(Model.structure_plan(RESPONSE,w,{"table":"props","id":"missing"}).has("error"),"deleted cube")
	for changed in [{"size":[3,1,-1]},{"parts":[{},{}]},{"inks":{"accent":"red"}},{"room_id":"unrelated"},{"script":"hidden"}]:
		var malformed={"room":{"items":[INJECTOR.merged(changed,true)]}}
		check(Model.structure_plan(malformed,w,FOCUS,REQUEST).has("ops"),"Keep assembly fields "+str(changed))
