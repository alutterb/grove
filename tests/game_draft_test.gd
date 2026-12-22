extends SceneTree
## Project -> Draft game from prompt... in Studio. A mocked general model
## builds a small mystery over two replies with ordinary Grove records.
const Studio = preload("res://addons/grove/studio.gd")
const Store = Studio.Store
const REQUEST = "A murder mystery in an old manor. The butler knows more than he says, a locked study hides the letter, and the player names the culprit."
const NOTE = "Add the study clues, the maid and the goals."
const FIRST = {"next":NOTE,"ops":[
	{"op":"project","value":{"title":"Ashgrove Manor","theme":{"mood":"noir","graphics":"standard","voice":"wry","notes":"Rain on old glass."}}},
	{"op":"patch","table":"zones","id":"main","value":{"name":"Foyer","description":"Rain on the windows."}},
	{"op":"put","table":"zones","id":"study","value":{"name":"Study","style":"empty","description":"Cold ash in the grate."}},
	{"op":"put","table":"quests","id":"case","value":{"name":"The case","stages":{"start":"Find out who did it","solved":"Name the culprit"},"end":["solved"]}},
	{"op":"put","table":"dialogue","id":"butler_found","value":{"text":"The maid found him. Ask her in the study.","choices":[]}},
	{"op":"put","table":"dialogue","id":"butler_hello","value":{"text":"The master is dead, sir.","choices":[
		{"label":"Who found him?","next":"butler_found","effects":{"flags":{"asked_butler":true},"quests":{"case":"start"}}},{"label":"Leave"}]}},
	{"op":"put","table":"actors","id":"butler","value":{"name":"Hobbs","zone":"main","pos":[3,1],"role":"Butler","dialogue":"butler_hello"}},
	{"op":"put","table":"items","id":"brass_key","value":{"name":"Brass key","kind":"key","description":"Warm from a pocket."}},
	{"op":"put","table":"props","id":"key_pickup","value":{"name":"Brass key","zone":"main","kind":"pickup","item":"brass_key"}},
	{"op":"put","table":"props","id":"study_door","value":{"name":"To the study","zone":"main","kind":"portal","pos":[0,-10],"to":"study","arrival":[0,6],"requires":{"items":{"brass_key":1}}}},
	{"op":"put","table":"props","id":"foyer_door","value":{"name":"To the foyer","zone":"study","kind":"portal","pos":[0,10],"to":"main","arrival":[0,-6]}}
]}
const SECOND = {"missing":["Rain that grows heavier over time: Grove has one mood for the whole game."],"ops":[
	{"op":"put","table":"props","id":"desk","value":{"name":"Desk","zone":"study","kind":"box","pos":[2,-2],"text":"A torn letter: I know what you did."}},
	{"op":"put","table":"props","id":"ledger","value":{"name":"Ledger","zone":"study","kind":"sign","pos":[2,-2],"text":"Debts, all to the butler."}},
	{"op":"put","table":"dialogue","id":"maid_hello","value":{"text":"I found him at dawn.","choices":[
		{"label":"The butler did it.","requires":{"flags":{"asked_butler":true}},"effects":{"quests":{"case":"solved"}}},{"label":"Goodbye"}]}},
	{"op":"put","table":"actors","id":"maid","value":{"name":"Ada","zone":"study","pos":[-3,-1],"role":"Maid","dialogue":"maid_hello"}},
	{"op":"put","table":"goals","id":"find_key","value":{"name":"Find the key","steps":[{"on":"collect","target":"key_pickup","label":"Take the brass key"}]}},
	{"op":"put","table":"goals","id":"accuse","value":{"name":"Name the culprit","steps":[{"on":"interact","target":"desk","label":"Read the letter"},{"on":"talk","target":"maid","label":"Confront Ada"}]}}
]}

# Feed the real provider stream readers, one queued reply per request.
# Hold each document for one frame before its terminal record.
class Provider extends "res://addons/grove/model_http.gd":
	var calls = []
	var replies = [FIRST,SECOND]
	var turn = 0
	var interrupt = -1
	func play(queue:Array,stop:=-1):
		replies = queue
		turn = 0
		interrupt = stop
	func request(node:Node,url:String,_headers:PackedStringArray,payload:String,_timeout:int,_limit:int,reader=null) -> Array:
		if url.ends_with("/api/tags"):
			return [HTTPRequest.RESULT_SUCCESS,200,[],'{"models":[{"name":"manor"}]}'.to_utf8_buffer()]
		_cancelled = false
		var reply = replies[mini(turn,replies.size()-1)]
		var cut = turn==interrupt
		turn += 1
		calls.append({"url":url,"body":Store.parse(payload)})
		var raw = reply if reply is String else JSON.stringify(reply)
		var cloud = url.ends_with("/responses")
		var ollama = url.ends_with("/api/chat")
		if cloud:
			reader.line("data: "+JSON.stringify({"type":"response.output_text.delta","delta":raw}))
			reader.line("")
		elif ollama: reader.line(JSON.stringify({"message":{"content":raw},"done":false}))
		else: reader.line(JSON.stringify({"delta":raw}))
		await node.get_tree().process_frame
		# The real transport drops the connection when Studio cancels.
		if _cancelled: return [HTTPRequest.RESULT_CONNECTION_ERROR]
		if not cut:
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
	screen._set_ai("gguf","manor.gguf")
	menu.id_pressed.emit(61)
	check("replaces" in screen.scope_label.text and screen.dismiss_btn.text=="Cancel","Replacement warning before sending")
	screen._discard()
	check(screen._input_mode=="" and "Private keepsake" in screen.scope_label.text,"Cancel restores ordinary input")
	menu.id_pressed.emit(61)
	screen.input.text=REQUEST
	provider.play([FIRST,SECOND],0)
	screen._submit()
	check(screen.busy and screen.model._busy and screen.live_reply.visible and "Add Hobbs" in screen.live_reply.text,"Live model text")
	check(not screen.pending and not screen.apply_btn.visible,"No unfinished preview")
	await process_frame
	if not check(provider.calls.size()==1,"One model call"): return
	var call = provider.calls[0]
	check(call.url.ends_with("/api/plan") and call.body.model=="manor.gguf" and call.body.stream,"Configured provider and model")
	var prompt = call.body.prompt
	check(prompt.ends_with("Request: "+REQUEST) and "Private keepsake" not in prompt and "keepsake" not in prompt,"Send the request without the current game")
	check("Leave out next" in prompt and "Build the whole game" in prompt and "dialogue: text, choices" in prompt and "builds" in prompt,"The general record format and the multi-reply rules")
	check("256 operations" not in prompt and "scenes" not in prompt,"No single-reply cap and no fixed scene format")
	check(not screen.pending and screen.busy and "stopped" in screen.live_reply.get_parsed_text(),"Show the interruption before applying")
	while screen.busy:await process_frame
	check(screen.pending.world.actors.has("maid") and "kept" in provider.calls[-1].body.prompt,"Continue after interrupted stream")
	screen._discard()
	provider.play([FIRST,SECOND])
	screen._submit()
	screen.cancel_plan.pressed.emit()
	await process_frame
	check(not screen.pending and not screen.busy and screen.db.world==original,"Cancelled response ignored")
	provider.play([{"ops":[{"op":"remove","table":"props","id":"keepsake"}]},SECOND,{"ops":[]}])
	await screen._submit()
	check(screen.pending and "Unknown record props.keepsake" in screen.info.get_parsed_text() and "missing zone" in screen.info.get_parsed_text(),"A reply cannot reach the current game and reports missing zones")
	screen._discard()
	provider.play(["Which manor era do you want?",SECOND])
	await screen._submit()
	check(not screen.pending and "Which manor era" in screen.info.get_parsed_text() and screen._input_mode=="game","A question goes to the person")
	provider.play([FIRST,SECOND])
	screen._submit()
	var file = FileAccess.open(path,FileAccess.WRITE)
	file.store_string(Store.encode(original)+"\n")
	file.close()
	while screen.busy: await process_frame
	check(not screen.pending and "Project changed" in screen.info.get_parsed_text(),"A change on disk while streaming invalidates the draft")
	file = FileAccess.open(path,FileAccess.WRITE)
	file.store_string(Store.encode(original))
	file.close()
	var version=FileAccess.get_sha256(path)
	check(not screen.db.open(),"Reload original fixture")
	screen._discard_saved_draft()
	provider.calls.clear()
	provider.play([FIRST,SECOND])
	await screen._submit()
	if not check(screen.pending.get("replace",false),"Preview game. "+screen.info.get_parsed_text().left(300)): return
	check(provider.calls.size()==2,"Two replies")
	var second = provider.calls[1].body.prompt
	check("Records your replies added or changed so far" in second and "butler_hello" in second and NOTE in second,"The second reply sees the game so far and its own note")
	var w=screen.pending.world
	check(w.title=="Ashgrove Manor" and w.zones.size()==2 and w.actors.size()==2 and w.dialogue.size()==3,"Zones, characters and dialogue")
	check(w.items.has("brass_key") and w.quests.has("case") and w.goals.size()==2 and w.props.size()==5,"Items, quests, goals and objects")
	check(w.dialogue.butler_hello.choices.size()==2 and int(w.props.study_door.requires.items.brass_key)==1,"Choices and a locked door stay as written")
	check(w.props.key_pickup.has("pos") and Vector2(w.props.ledger.pos[0],w.props.ledger.pos[1])==Vector2(2,-2) and Vector2(w.props.desk.pos[0],w.props.desk.pos[1])==Vector2(2,-2),"Fill in the pickup position and keep the overlapping ledger")
	check(screen.db.world==original and FileAccess.get_sha256(path)==version,"Preview never writes the project")
	var review = screen.info.get_parsed_text()
	check("Apply replaces" in review and "Ashgrove Manor" in review and "Built in 2 replies" in review,"Review scope")
	check("NOT BUILT" in review and "grows heavier" in review and "Brass key" in review,"Review lists what the model could not build and what Grove placed")
	check("Foyer" in review and "Name the culprit" in review,"Review links zones and goals")
	check_routes(w)
	screen._follow({"table":"zones","id":"study"})
	check(screen.zone=="study" and screen.focus.id=="study","Inspect a zone from review")
	screen._discard()
	check(screen.zone=="main" and screen.focus.id=="keepsake","Discard restores selection")
	check(screen.dismiss_btn.text=="Cancel" and not screen.dismiss_btn.disabled,"Discard returns to the game prompt")
	check(screen.input.text==REQUEST and FileAccess.get_sha256(path)==version,"Keep prompt and original game")
	await partial()
	await other_providers(w)
	screen._set_ai("gguf","manor.gguf")
	screen._file_command(61)
	provider.play([FIRST,SECOND])
	await screen._submit()
	if not check(screen.pending.get("world")==w,"Repeatable draft"): return
	screen._accept()
	check(screen._input_mode=="" and not screen.pending,"Apply exits game drafting")
	check(screen.db.world==w and Store.read_world(path).world==Store.parse(Store.encode(w)),"Apply saves ordinary records")
	screen._history(true)
	check(screen.db.world==original,"One Undo restores the original")
	screen._history(false)
	check(screen.db.world==w,"Redo restores the whole game")
	screen._select("props","desk")
	screen.input.text="@textures Color it purple."
	provider.play([{"color":"#8c43bb"}])
	await screen._submit()
	var purple = w.duplicate(true)
	purple.props.desk.color="#8c43bb"
	check(screen.pending.get("world")==purple and screen.db.world==w,"A drafted object takes an ordinary focused edit")
	screen._discard()
	await edit_every_record(w)
	check_routes(screen.db.world)
	var trial = await Studio.Planner.Play.run(screen,screen.db.world,"goal.accuse",120)
	check(not trial.passed and "route" in trial.reason,"Play reports the obstruction without moving the ledger")

# A later interruption keeps completed edits and asks for the rest.
func partial():
	provider.play([FIRST,SECOND,{"ops":[{"op":"project","value":{"title":"Complete"}}]}],1)
	await screen._submit()
	if not check(screen.pending.has("world"),"Keep the first reply. "+screen.info.get_parsed_text().left(240)): return
	var w = screen.pending.world
	check(w.actors.has("butler") and w.actors.has("maid") and w.title=="Complete","Keep both replies and correction")
	check("stopped before finishing" in screen.info.get_parsed_text(),"Show interrupted reply")
	screen._discard()
	screen.input.text=REQUEST

func other_providers(expected:Dictionary):
	var account=screen.model.plan_account
	account._transport=provider
	account.identity="test"
	account._client="test"
	account._access="fixture"
	account._scope=preload("res://addons/grove/plan_protocol.gd").SCOPES
	account._until=int(Time.get_unix_time_from_system())+600
	account.selected="manor"
	account.catalog=[{"slug":"manor"}]
	for backend in ["ollama","chatgpt"]:
		account.enabled=backend=="chatgpt"
		screen._set_ai(backend,"manor","high")
		screen._file_command(61)
		provider.play([FIRST,SECOND])
		screen._submit()
		check(screen.busy and screen.live_reply.visible and not screen.pending,backend+" streams before Preview")
		while screen.busy: await process_frame
		var call=provider.calls.back()
		check(call.url.ends_with("/responses" if account.enabled else "/api/chat") and call.body.model=="manor",backend+" uses configured model")
		var effort=call.body.get("reasoning",{}).get("effort") if account.enabled else call.body.get("think")
		check(effort=="high",backend+" game draft sends the saved effort")
		check(screen.pending.get("world")==expected,backend+" preview matches the local bridge")
		screen._discard()
	account.enabled=false

func check_routes(w:Dictionary):
	screen._test()
	var report = Studio.Explorer.explore(w)
	check(not report.truncated and report.paths.size()==w.goals.size()+2,"Check routes reaches every goal and quest stage")
	for id in w.goals:
		var key = "goal."+id
		check(key in screen.info.get_parsed_text(),"Check routes lists "+key)
		check(report.actions.has(key) and not Studio.Explorer.replay(w,report.actions[key]).error,"Replay "+key)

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
			provider.play([{"color":"#8c43bb"}])
			if table=="zones":
				screen.input.text="@writing Rewrite the description."
				provider.play([{"description":"Mist at noon."}])
			elif table=="dialogue":
				screen.input.text="@writing Rewrite this line."
				provider.play([{"text":"Look for the arch."}])
			elif table=="goals":
				screen.input.text="Rename this goal."
				provider.play([{"ops":[{"op":"patch","table":table,"id":id,"value":{"name":record.name+"!"}}]}])
			var before=screen.db.world.duplicate(true)
			await screen._submit()
			var diff=screen.pending.get("diff",[])
			var isolated=diff.size()==1 and diff[0].record==key and screen.db.world==before
			if not check(isolated,"Isolated Preview for "+key+" · "+screen.info.get_parsed_text().left(120)): return
			screen._accept()
			var saved=Store.read_world(path).world
			check(Store.compare(before,screen.db.world)==diff and not screen.pending,"Isolated Apply for "+key)
			check(saved==Store.parse(Store.encode(screen.db.world)),"Saved "+key)
