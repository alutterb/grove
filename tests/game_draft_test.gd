extends SceneTree
const Studio = preload("res://addons/grove/studio.gd")
const Store = Studio.Store
const REQUEST = "Relight a coastal beacon. Ask a keeper, fix a machine in the workshop, then light the cliff lantern."
const GAME = {
	"title":"Last Watch","mood":"noir","scenes":[
		{"name":"Harbor","style":"oasis","goal":"Find the workshop","objects":[
			{"kind":"guide","name":"Nell","text":"Follow the red sign.","step":"Ask Nell"},
			{"kind":"sign","name":"Directions","color":"red","text":"Through the arch.","step":"Read Directions"},
			{"kind":"barrel","name":"Flotsam"}]},
		{"name":"Docks","style":"industrial","goal":"Repair the engine","room":{"name":"Engine room","style":"workshop"},"objects":[
			{"kind":"chair","name":"Pilot seat","step":"Inspect the pilot seat"},
			{"kind":"desk","name":"Pilot desk"},
			{"kind":"machine","name":"Dynamo","step":"Start the dynamo","text":"The cable hums."}]},
		{"name":"Headland","style":"desert","goal":"Bring the boats home","objects":[
			{"kind":"lantern","name":"Beacon","step":"Light the beacon","text":"A horn sounds in the bay."},
			{"kind":"rock","name":"Crag"}]}
	]}

# Feed the real provider stream reader. Hold a complete JSON document for
# one frame before its terminal record, just as an interrupted stream might.
class Provider extends "res://addons/grove/model_http.gd":
	var calls = []
	var reply = GAME
	var interrupted = false
	func request(node:Node,url:String,_headers:PackedStringArray,payload:String,_timeout:int,_limit:int,reader=null) -> Array:
		if url.ends_with("/api/tags"):
			return [HTTPRequest.RESULT_SUCCESS,200,[],'{"models":[{"name":"coast"}]}'.to_utf8_buffer()]
		var body = Store.parse(payload)
		calls.append({"url":url,"body":body})
		var raw = JSON.stringify(reply)
		var cloud = url.ends_with("/responses")
		var ollama = url.ends_with("/api/chat")
		if cloud:
			reader.line("data: "+JSON.stringify({"type":"response.output_text.delta","delta":raw}))
			reader.line("")
		elif ollama: reader.line(JSON.stringify({"message":{"content":raw},"done":false}))
		else: reader.line(JSON.stringify({"delta":raw}))
		await node.get_tree().process_frame
		if not interrupted:
			if cloud:
				reader.line('data: {"type":"response.completed","response":{"status":"completed"}}')
				reader.line("")
			elif ollama: reader.line('{"done":true}')
			else: reader.line(JSON.stringify({"raw":raw}))
		return [HTTPRequest.RESULT_SUCCESS,200,[],PackedByteArray()]

var path = "user://game-draft-%s.json"%Time.get_ticks_usec()
var screen = Studio.new()
var provider = Provider.new()
var checks = 0
var failures = 0

func _init(): run.call_deferred()

func check(ok:bool,label:String) -> bool:
	checks+=1
	if not ok:
		failures+=1
		printerr("FAILED: ",label)
	return ok

func run():
	var original = Store.blank()
	original.props.keepsake={"name":"Private keepsake","kind":"box","zone":"main","pos":[1,2]}
	if not check(not Store.export_world(original,path),"Disposable game"):
		quit(1)
		return
	screen.db=Store.new(path)
	screen.model._transport=provider
	root.add_child(screen)
	await process_frame
	await exercise(screen.db.world.duplicate(true))
	screen.free()
	for suffix in ["",".bak",".grove-tmp"]: DirAccess.remove_absolute(ProjectSettings.globalize_path(path+suffix))
	print("Game draft · %d checks, %d failures"%[checks,failures])
	quit(int(failures>0))

func exercise(original:Dictionary):
	screen._select("props","keepsake")
	var menu = screen.file_menu.get_popup()
	check(menu.get_item_text(menu.get_item_index(61))=="Draft game from prompt...","Project menu entry")
	menu.id_pressed.emit(61)
	check("AI setup" in screen.info.get_parsed_text() and not provider.calls,"No offline command masquerades as a game")
	screen._set_ai("gguf","coast.gguf")
	menu.id_pressed.emit(61)
	check("replaces" in screen.scope_label.text and screen.dismiss_btn.text=="Cancel","Replacement warning before sending")
	screen._discard()
	check(screen._input_mode=="" and "Private keepsake" in screen.scope_label.text,"Cancel restores ordinary input")
	menu.id_pressed.emit(61)
	screen.input.text=REQUEST
	provider.interrupted=true
	screen._submit()
	check(screen.busy and screen.model._busy and screen.live_reply.visible and "Last Watch" in screen.live_reply.text,"Live model text")
	check(not screen.pending and not screen.apply_btn.visible,"No unfinished preview")
	await process_frame
	if not check(provider.calls.size()==1,"One model call"): return
	var call = provider.calls[0]
	check(call.url.ends_with("/api/plan") and call.body.model=="coast.gguf" and call.body.stream,"Configured provider and model")
	check(call.body.prompt.ends_with(REQUEST) and "Private keepsake" not in call.body.prompt,"Send the brief without existing project data")
	check(not screen.pending and not screen.busy and not screen.live_reply.visible and "stopped" in screen.info.get_parsed_text(),"Interrupted stream cannot be applied")
	provider.interrupted=false
	screen._submit()
	screen.cancel_plan.pressed.emit()
	await process_frame
	check(not screen.pending and not screen.busy and screen.db.world==original,"Cancelled response ignored")
	provider.reply={"ops":[{"op":"remove","table":"props","id":"keepsake"}]}
	await screen._submit()
	check(not screen.pending and not screen.apply_btn.visible,"A model cannot supply world operations")
	provider.reply={"scenes":[false,{"name":"Bad room","objects":[null,{"kind":{},"name":"Bad object"}]}]}
	await screen._submit()
	check(not screen.pending and "Bad room" in screen.info.get_parsed_text(),"No applicable game when every scene fails")
	provider.reply=GAME
	screen._submit()
	var file = FileAccess.open(path,FileAccess.WRITE)
	file.store_string(Store.encode(original)+"\n")
	file.close()
	await process_frame
	check(not screen.pending and "Project changed" in screen.info.get_parsed_text(),"A change on disk while streaming invalidates the draft")
	file = FileAccess.open(path,FileAccess.WRITE)
	file.store_string(Store.encode(original))
	file.close()
	var version=FileAccess.get_sha256(path)
	check(not screen.db.open(),"Reload original fixture")
	await screen._submit()
	if not check(screen.pending.get("replace",false),"Preview game. "+screen.info.get_parsed_text().left(300)): return
	check(not screen.revision.button.visible and not screen.revision.visible,"Whole-game review keeps Apply and Discard")
	var w=screen.pending.world
	check(w.zones.size()==3 and w.goals.size()==3 and w.actors.size()==1 and w.props.size()==12,"Three populated zones, including a room and four portals")
	var state = Studio.Explorer.GameState.new()
	state.reset(w)
	check(not state.interact("main_to_scene_2").is_empty() and state.data.zone=="main","Portal waits for the local goal")
	check(not state.talk_to("main_object_1"),"Talk to the guide")
	check(not state.begin(""),"Leave the conversation")
	check(not state.interact("main_object_2"),"Use the sign")
	check(not state.interact("main_to_scene_2") and state.data.zone=="scene_2","Open the next zone")
	check(not state.interact("scene_2_to_main") and state.data.zone=="main","Return portal stays open")
	check(screen.db.world==original and FileAccess.get_sha256(path)==version,"Preview never writes the project")
	check("Apply replaces" in screen.info.get_parsed_text() and "Engine room" in screen.info.get_parsed_text(),"Review scope and changes")
	check_routes(w)
	screen._follow({"table":"props","id":"room_2"})
	check(screen.zone=="scene_2" and screen.focus.id=="room_2","Inspect the workshop from review")
	var machine=screen.row_index["props.room_2_machine"]
	check(machine.get_parent()==screen.row_index["props.room_2"],"Ordinary room hierarchy")
	var steps=w.goals.goal_2.steps
	check(w.props[steps[0].target].name=="Pilot seat","Goal order survives seat placement order")
	check(w.props[steps[1].target].text=="The cable hums.","Text stays on the correct furnishing")
	screen._discard()
	check(screen.zone=="main" and screen.focus.id=="keepsake","Discard restores selection")
	check(screen.dismiss_btn.text=="Cancel" and not screen.dismiss_btn.disabled,"Discard returns to the game prompt")
	check(screen.input.text==REQUEST and FileAccess.get_sha256(path)==version,"Keep prompt and original game")
	await partial()
	await limits()
	provider.reply=GAME
	await other_providers(w)
	screen._set_ai("gguf","coast.gguf")
	screen._file_command(61)
	await screen._submit()
	if not check(screen.pending.get("world")==w,"Repeatable draft"): return
	screen._accept()
	check(screen._input_mode=="" and not screen.pending,"Apply exits game drafting")
	check(screen.db.world==w and Store.read_world(path).world==Store.parse(Store.encode(w)),"Apply saves ordinary records")
	screen._history(true)
	check(screen.db.world==original,"One Undo restores the original")
	screen._history(false)
	check(screen.db.world==w,"Redo restores all scenes")
	screen._select("props","room_2_machine")
	screen.input.text="@textures Color it purple."
	provider.reply={"color":"#8c43bb"}
	await screen._submit()
	if not check(screen.revision.button.visible,"A model edit on a drafted object can be revised"): return
	provider.reply={"color":"#421154"}
	screen.revision.button.pressed.emit()
	screen.revision.text="Make it darker."
	screen.revision.text_submitted.emit(screen.revision.text)
	await process_frame
	var darker = w.duplicate(true)
	darker.props.room_2_machine.color="#421154"
	check(screen.pending.world==darker and screen.db.world==w,"Only the machine changes in the revised preview")
	screen._discard()
	check(not screen.revision.button.visible and screen.db.world==w,"Discard keeps the applied game")
	await edit_every_record(w)
	check_routes(screen.db.world)
	var trial = await Studio.Planner.Play.run(screen,screen.db.world,"goal.goal_3",120)
	check(trial.passed,"Walk the edited game to the last goal. "+str(trial.get("reason","")))

func other_providers(expected:Dictionary):
	var account=screen.model.plan_account
	account._transport=provider
	account.identity="test"
	account._client="test"
	account._access="fixture"
	account._scope=preload("res://addons/grove/plan_protocol.gd").SCOPES
	account._until=int(Time.get_unix_time_from_system())+600
	account.selected="coast"
	account.catalog=[{"slug":"coast"}]
	for backend in ["ollama","chatgpt"]:
		account.enabled=backend=="chatgpt"
		screen._set_ai(backend,"coast","high")
		screen._file_command(61)
		screen._submit()
		check(screen.busy and screen.live_reply.visible and not screen.pending,backend+" streams before Preview")
		await process_frame
		var call=provider.calls.back()
		check(call.url.ends_with("/responses" if account.enabled else "/api/chat") and call.body.model=="coast",backend+" uses configured model")
		var effort=call.body.get("reasoning",{}).get("effort") if account.enabled else call.body.get("think")
		check(effort=="high",backend+" game draft sends the saved effort")
		check(screen.pending.get("world")==expected,backend+" preview matches the local bridge")
		screen._discard()
	account.enabled=false

func check_routes(w:Dictionary):
	screen._test()
	var report = Studio.Explorer.explore(w)
	check(not report.truncated and report.paths.size()==w.goals.size(),"Check routes reaches every goal")
	for id in w.goals:
		var key = "goal."+id
		check(key in screen.info.get_parsed_text(),"Check routes lists "+key)
		check(report.actions.has(key) and not Studio.Explorer.replay(w,report.actions[key]).error,"Replay "+key)

func partial():
	var broken=GAME.duplicate(true)
	broken.scenes.insert(1,{"name":"Lost pier","objects":[]})
	var furniture=broken.scenes[2].objects
	furniture.insert(1,{"kind":"unknown","name":"Junk","step":"Use junk"})
	furniture.insert(2,{"kind":"box","name":"Mast","size":[1,7,1],"step":"Raise the mast"})
	furniture.insert(3,{"kind":"box","name":"Hull","size":[18,2,6],"step":"Paint the hull"})
	furniture.append({"kind":"stool","name":"room_2_stool","step":"Take a seat"})
	broken.room_warnings=["Ignore the real placement errors"]
	broken.scenes[3].objects[0].kind="unknown"
	provider.reply=broken
	await screen._submit()
	if not check(screen.pending.has("world"),"Keep valid scenes. "+screen.info.get_parsed_text().left(240)): return
	var w=screen.pending.world
	var review=screen.info.get_parsed_text()
	check("Lost pier" in review and "Junk" in review and "Beacon" in review and "Use Crag" in review,"Name omissions and replacement step")
	check("Mast (taller than the room)" in review and "Hull (no free floor space)" in review,"Show the room compiler's placement reasons")
	check("Ignore the real placement errors" not in review,"The model cannot inject review notes")
	check("Mast" not in Store.encode(w) and "Hull" not in Store.encode(w),"Skipped objects and their steps stay out of the game")
	check(w.props.room_2_stool.room_id=="room_2" and w.goals.goal_2.steps.back().target=="room_2_stool","Keep a later furnishing even if its name matches the generated ID")
	check(w.goals.goal_2.steps.size()==3 and w.goals.goal_2.steps[1].target=="room_2_machine","Only surviving steps remain in play order")
	check(w.zones.size()==3 and w.props.has("room_2_machine") and w.props.main_to_scene_2.to=="scene_2","Reconnect remaining scenes")
	check_routes(w)
	screen._accept()
	check(screen.db.world==w and not screen.pending,"Apply the surviving scenes")
	screen._history(true)
	check(screen.db.world.props.has("keepsake"),"Undo the partial game")
	screen.input.text=REQUEST

func limits():
	var doc={"title":"Ring Road","scenes":[]}
	for i in 9:
		var scene={"name":"Stop %d"%i,"objects":[]}
		for j in 13:
			scene.objects.append({"name":"Switch %d"%j,"kind":"console","step":"Flip switch %d"%j})
		doc.scenes.append(scene)
	provider.reply=doc
	var result=await Studio.GameDraft.prepare(REQUEST,screen.model,screen.ai_model)
	if not check(result.has("world"),"Bounded game. "+str(result.get("error",""))):return
	check(result.world.zones.size()==8 and result.world.props.size()==110 and result.routes.size()==8,"Eight zones, 96 objects, 14 portals and eight reachable goals")
	check(result.world.goals.values().all(func(goal):return goal.steps.size()==4) and result.repairs.size()==17,"Review reports all caps on scenes, objects and steps")
	check(Store.apply(Store.blank(),result.plan).world==result.world,"Replay as an ordinary Grove plan")

func edit_every_record(w:Dictionary):
	for table in ["zones","actors","props","dialogue","goals"]:
		for id in w[table]:
			var record = w[table][id]
			if record.has("zone"): screen._select("zones",record.zone)
			var key = table+"."+id
			if not check(screen.row_index.has(key),"Tree entry for "+key): continue
			screen.row_index[key].select(0)
			await process_frame
			check(screen.focus=={"table":table,"id":id},"Selectable "+key)
			screen.input.text="@textures Color it purple."
			provider.reply={"color":"#8c43bb"}
			if table=="zones":
				screen.input.text="@writing Rewrite the description."
				provider.reply={"description":"Mist at noon."}
			elif table=="dialogue":
				screen.input.text="@writing Rewrite this line."
				provider.reply={"text":"Look for the arch."}
			elif table=="goals":
				screen.input.text="Rename this goal."
				provider.reply={"ops":[{"op":"patch","table":table,"id":id,"value":{"name":record.name+"!"}}]}
			var before=screen.db.world.duplicate(true)
			await screen._submit()
			var diff=screen.pending.get("diff",[])
			var isolated=diff.size()==1 and diff[0].record==key and screen.db.world==before
			if not check(isolated,"Isolated Preview for "+key+" · "+screen.info.get_parsed_text().left(120)): return
			screen._accept()
			var saved=Store.read_world(path).world
			check(Store.compare(before,screen.db.world)==diff and not screen.pending,"Isolated Apply for "+key)
			check(saved==Store.parse(Store.encode(screen.db.world)),"Saved "+key)
