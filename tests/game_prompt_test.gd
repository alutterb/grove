extends SceneTree
## A whole-game prompt typed in the ordinary prompt box. Before the fix the word
## "lore" sent it to the archivist, whose ChatGPT reply was a question that
## Grove then parsed as an English command. Now an ordinary prompt goes to the
## general model and a specialist runs only when the prompt names it.
const Studio = preload("res://addons/grove/studio.gd")
const Store = Studio.Store
const Model = preload("res://addons/grove/model.gd")
# The captain's opening sentences. "lore" is what picked the archivist.
const REQUEST = "Id like you to build a 3d horror rpg that has the depth, esthetics and mechanics of fear and hunger but 3d. The dense level design, lore, and brutality are all core characters of fear and hunger that we should take inspiration from. I see the setting as a bunch of wealthy people visiting a remote part of the world, an island, like love island. Deeper and deeper under the island more and more is uncovered, the lattices as they are called. This should be an RPG game with a party of 4."
const QUESTION = "Which scene source should I cite to record the fact that the Lattices lie beneath the island resort?"
# The general model builds the game's records itself from what it sees.
const GAME = {"ops":[
	{"op":"project","value":{"title":"The Lattices"}},
	{"op":"put","table":"zones","id":"lattice_gate","value":{"name":"Lattice Gate","style":"industrial","description":"Wet stone under the resort."}},
	{"op":"put","table":"dialogue","id":"host_intro","value":{"text":"Welcome to paradise, darlings. Salvation waits at the bottom.","choices":[]}},
	{"op":"put","table":"actors","id":"host","value":{"name":"Host","zone":"main","pos":[0,4],"role":"Entrepreneur","dialogue":"host_intro"}},
	{"op":"put","table":"actors","id":"mei","value":{"name":"Mei","zone":"main","pos":[-3,1],"role":"Heiress"}},
	{"op":"put","table":"actors","id":"jun","value":{"name":"Jun","zone":"main","pos":[3,1],"role":"Surgeon"}},
	{"op":"put","table":"actors","id":"claire","value":{"name":"Claire","zone":"main","pos":[-3,-2],"role":"Influencer"}},
	{"op":"put","table":"actors","id":"wes","value":{"name":"Wes","zone":"main","pos":[3,-2],"role":"Boxer"}},
	{"op":"put","table":"props","id":"hatch","value":{"name":"Hatch","zone":"main","kind":"portal","pos":[0,-8],"to":"lattice_gate"}},
	{"op":"put","table":"goals","id":"descend","value":{"name":"Descend","steps":[{"on":"talk","target":"host","label":"Hear the host out"},{"on":"enter","target":"lattice_gate","label":"Go below"}]}}
]}

class Provider extends "res://addons/grove/model_http.gd":
	var calls = []
	var reply = GAME
	# Replies to send in order before falling back to reply.
	var queue = []
	func request(node:Node,url:String,_headers:PackedStringArray,payload:String,_timeout:int,_limit:int,reader=null) -> Array:
		calls.append({"url":url,"body":Store.parse(payload),"payload":payload})
		var next = queue.pop_front() if queue else reply
		var raw = next if next is String else JSON.stringify(next)
		# Leave one quiet frame before any progress from this reply.
		await node.get_tree().process_frame
		reader.line('data: {"type":"response.reasoning_summary_text.delta","delta":"Planning the next edits."}')
		reader.line("")
		reader.line("data: "+JSON.stringify({"type":"response.output_text.delta","delta":raw}))
		reader.line("")
		await node.get_tree().process_frame
		reader.line('data: {"type":"response.completed","response":{"status":"completed"}}')
		reader.line("")
		return [HTTPRequest.RESULT_SUCCESS,200,[],PackedByteArray()]

var path = "user://game-prompt-%s.json"%Time.get_ticks_usec()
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
	names()
	if not check(not Store.export_world(Store.blank(),path),"Disposable project"):
		quit(1)
		return
	screen.db=Store.new(path)
	var account=screen.model.plan_account
	account._transport=provider
	account.identity="test"
	account._client="test"
	account._access="fixture"
	account._scope=preload("res://addons/grove/plan_protocol.gd").SCOPES
	account._until=int(Time.get_unix_time_from_system())+600
	account.selected="gpt-6.3-astra"
	account.catalog=[{"slug":"gpt-6.3-astra"}]
	account.enabled=true
	root.add_child(screen)
	await process_frame
	screen._set_ai("chatgpt","gpt-6.3-astra","max")
	var original = screen.db.world.duplicate(true)
	await whole_game(original)
	await continued(original)
	await named_question(original)
	await prose_reply(original)
	await unknown_name(original)
	screen.free()
	for suffix in ["",".bak",".grove-tmp"]: DirAccess.remove_absolute(ProjectSettings.globalize_path(path+suffix))
	print("Game prompt · %d checks, %d failures"%[checks,failures])
	quit(int(failures>0))

func names():
	check(Model.named_role(REQUEST)=={"role":"general","text":REQUEST},"A keyword never picks a specialist")
	check(Model.named_role("Record fact home from the sign.").role=="general","Lore words go to the general model")
	check(Model.named_role("@writing  Make the sign friendlier.")=={"role":"writing","text":"Make the sign friendlier."},"Name a specialist first")
	check(Model.named_role('Make Ada say "@writing hello"').role=="general","Only a leading name counts")
	check(Model.named_role("@Textures Set texture to rust.")=={"role":"textures","text":"Set texture to rust."},"A capitalised name calls the specialist")
	check("no specialist named @lorekeeper" in Model.prompt("@Lorekeeper Record the island.",Store.blank(),{}),"A capitalised unknown name is refused")
	var asked = Model.structure_plan({"commands":["Which floor should the hall be on?"]},Store.blank())
	check("The model asked" in asked.get("error","") and "couldn't parse" not in asked.error,"Structures never parse a question")
	var unusable = Model.structure_plan({"commands":["Sounds like a fun build!"]},Store.blank())
	check(unusable.get("error","").begins_with("Grove couldn't use the model's reply"),"Structures say the model wrote the unusable line")

func whole_game(original:Dictionary):
	screen.input.text=REQUEST
	await screen._submit()
	if not check(provider.calls.size()==1,"One model call"): return
	var call = provider.calls[0]
	check(call.url.ends_with("/responses") and call.body.model=="gpt-6.3-astra","Configured ChatGPT model")
	check(call.body.get("reasoning",{}).get("effort")=="max","Saved effort")
	check("Build what the request describes" in call.payload and "ONE Grove English sentence" not in call.payload,"The prompt reaches the general model, not the archivist")
	check("builds" in call.payload and "rig" in call.payload,"The general model sees optional record fields without a keyword")
	check("at most 64 operations" not in call.payload and "Leave out next" in call.payload,"The model decides when to continue")
	var shown = screen.info.get_parsed_text()
	check("couldn't parse" not in shown,"No reply is read as an instruction")
	if not check(screen.pending.has("world"),"Preview the drafted records. "+shown.left(300)): return
	var w = screen.pending.world
	check(w.title=="The Lattices" and w.zones.size()==2 and w.actors.size()==5 and w.goals.has("descend"),"The model's game becomes ordinary records")
	check(screen.db.world==original,"Preview never writes the project")
	screen._accept()
	check(screen.db.world.actors.has("mei") and Store.read_world(path).world.actors.has("mei"),"Apply saves the game")
	screen._history(true)
	check(screen.db.world==original,"One Undo restores the previous game")

# A prompt too big for one reply continues and adds to the current game.
func continued(original:Dictionary):
	provider.calls.clear()
	var first = {"next":"Add the cast, the hatch and the goal.","ops":GAME.ops.slice(0,4)}
	var second = {"missing":["A party the player switches between: Grove has one player character."],"ops":GAME.ops.slice(4)}
	provider.queue=[first,second]
	screen.input.text=REQUEST
	screen._submit()
	await process_frame
	var live = screen.live_reply.get_parsed_text()
	check(screen.live_reply.visible and "Thinking" in live and "Edits" in live,"Show the first reply before it finishes")
	screen.request_started -= 3000
	await process_frame
	check(screen.busy and not screen.live_reply.visible and screen.live_reply.text=="","Clear the first reply while the second is quiet")
	check("0 s · Building the game · reply 2 · 4 edits so far" in screen.note.text,"Restart the clock and show progress on the second reply")
	while screen.busy: await process_frame
	if not check(provider.calls.size()==2,"Two replies"): return
	var later = provider.calls[1].payload
	check("Your note on what is left: Add the cast, the hatch and the goal." in later and "host_intro" in later,"The second reply sees its note and the records added so far")
	if not check(screen.pending.has("world"),"Preview the continued change. "+screen.info.get_parsed_text().left(300)): return
	var w = screen.pending.world
	check(w.actors.size()==5 and w.props.has("hatch") and w.goals.has("descend"),"Both replies build ordinary records")
	check(original.zones.keys().all(func(id):return w.zones.has(id)),"The change adds to the current game")
	var shown = screen.info.get_parsed_text()
	check("Not built, Grove cannot express it: A party the player switches between" in shown,"The review names what the model could not build")
	check(not screen.revision.button.visible,"A change built over several replies has no Revise")
	screen._discard()
	provider.queue=[first,"Sorry, I lost track.",second]
	await screen._submit()
	shown = screen.info.get_parsed_text()
	check(screen.pending.has("world") and screen.pending.world.actors.has("host") and screen.pending.world.props.has("hatch"),"Correct the second reply and keep the first")
	check("The model replied “Sorry, I lost track.”" in shown,"Say what went wrong. "+shown.left(300))
	screen._discard()
	provider.calls.clear()
	provider.reply={"ops":[{"op":"project","value":{"title":"Short"}}]}
	screen.input.text="Rename the game Short."
	screen._submit()
	check(screen.note.text.strip_edges()=="Waiting for ChatGPT · 0 s","A short edit keeps the plain waiting label after a continued request")
	while screen.busy: await process_frame
	check(provider.calls.size()==1 and screen.pending.world.title=="Short" and screen.revision.button.visible,"A short edit is one request and keeps Revise")
	screen._discard()
	provider.reply={"missing":["Falling rain"],"ops":[{"op":"put","table":"props","id":"crate","value":{"name":"Crate","zone":"main","kind":"crate"}}]}
	screen.input.text="Add a crate."
	await screen._submit()
	provider.reply={"ops":[{"op":"put","table":"props","id":"crate","value":{"name":"Crate","zone":"main","kind":"crate","color":"#aa2222"}}]}
	screen.revision.button.pressed.emit()
	screen.revision.text="Make it red."
	screen.revision.text_submitted.emit(screen.revision.text)
	while screen.busy: await process_frame
	var crate = screen.pending.get("world",{}).get("props",{}).get("crate",{})
	check(crate.get("color")=="#aa2222" and crate.has("pos") and "Falling rain" not in screen.info.get_parsed_text(),"Revise places a new object again and drops old missing parts")
	screen._discard()
	var coins = []
	for reply in 9:
		coins.append({"next":"More coins.","ops":[]})
		for i in 228: coins[reply].ops.append({"op":"put","table":"items","id":"coin_%d_%d"%[reply,i],"value":{"name":"Coin","kind":"misc"}})
	coins.back().erase("next")
	provider.queue=coins
	screen.input.text="Fill the vault with coins."
	await screen._submit()
	check(screen.pending.get("world",{}).get("items",{}).size()==2052,"A prompt-box change past 2,048 operations previews every reply. "+screen.info.get_parsed_text().left(300))
	screen._discard()
	provider.reply=GAME
	check(screen.db.world==original,"Discard leaves the project unchanged")

func named_question(original:Dictionary):
	provider.calls.clear()
	provider.queue=[{"command":QUESTION}]
	provider.reply={"command":'Record fact home: Main’s name is "Main" from zones.main.name'}
	screen.input.text="@archivist Record that the Lattices lie beneath the resort."
	await screen._submit()
	if not check(provider.calls.size()==1,"A question ends the run"): return
	var payload = provider.calls[0].payload
	check("ONE Grove English sentence" in payload and "@archivist" not in payload,"A named specialist gets the request without its name")
	var shown = screen.info.get_parsed_text()
	check("The model asked" in shown and QUESTION in shown,"Show the model's question. "+shown.left(300))
	check("couldn't parse" not in shown,"Never parse a question as a command")
	check(not screen.pending and screen.db.world==original,"A question changes nothing")

func prose_reply(original:Dictionary):
	provider.queue=["Do you want the island above ground too?"]
	provider.reply=GAME
	screen.input.text="Build the resort."
	await screen._submit()
	var shown = screen.info.get_parsed_text()
	check("The model asked “Do you want the island above ground too?”" in shown,"Show a prose question. "+shown.left(300))
	check(not screen.pending and screen.db.world==original,"A prose question changes nothing")
	provider.queue=[{"ops":[],"missing":["Falling rain"]}]
	await screen._submit()
	shown = screen.info.get_parsed_text()
	check(not screen.pending and "Falling rain" in shown and "finished without changes" in shown,"Show what Grove cannot build and finish")
	provider.queue=[{"ops":[{"op":"project","value":{"title":"Lattice"}},{"op":"move"}]},{"ops":[]}]
	await screen._submit()
	check(screen.pending.get("world",{}).get("title")=="Lattice" and screen.revision.button.visible,"A corrected edit keeps Revise")
	screen._discard()
	for broken in ['{"ops":[{"op":"project","value":{"title":"The Lattices"}}', '[{"op":"project","value":{"title":"The Lattices"}}]', '```json\n{"ops":[{"op":"project","value":{"title":"The Lattices"}}]}\n```']:
		provider.queue=[broken]
		screen.input.text="Build the resort."
		await screen._submit()
		shown = screen.info.get_parsed_text()
		check("Expected a JSON object" in shown and "The model replied" not in shown,"Broken JSON is not called prose. "+shown.left(300))
		check(screen.pending and screen.db.world==original,"Review after broken JSON")
		screen._discard()

func unknown_name(original:Dictionary):
	provider.calls.clear()
	screen.input.text="@lorekeeper Record the island."
	await screen._submit()
	check(not provider.calls and "no specialist named @lorekeeper" in screen.info.get_parsed_text(),"An unknown name is refused before any call")
	check(not screen.pending and screen.db.world==original,"Nothing changes for an unknown name")
