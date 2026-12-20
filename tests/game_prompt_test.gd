extends SceneTree
## A whole-game prompt typed in the ordinary prompt box. Before the fix the word
## "lore" sent it to the archivist, whose ChatGPT reply was a question that
## Grove then parsed as an English command.
const Studio = preload("res://addons/grove/studio.gd")
const Store = Studio.Store
const GameDraft = preload("res://addons/grove/game_draft.gd")
const Model = preload("res://addons/grove/model.gd")
# The captain's opening sentences. "lore" is what picked the archivist.
const REQUEST = "Id like you to build a 3d horror rpg that has the depth, esthetics and mechanics of fear and hunger but 3d. The dense level design, lore, and brutality are all core characters of fear and hunger that we should take inspiration from. I see the setting as a bunch of wealthy people visiting a remote part of the world, an island, like love island. Deeper and deeper under the island more and more is uncovered, the lattices as they are called. This should be an RPG game with a party of 4."
const QUESTION = "Which scene source should I cite to record the fact that the Lattices lie beneath the island resort?"
const GAME = {
	"title":"The Lattices","mood":"horror","scenes":[
		{"name":"Paradise Villa","style":"oasis","goal":"Meet the host","objects":[
			{"kind":"guide","name":"Host","text":"Welcome to paradise, darlings.","step":"Talk to the host"},
			{"kind":"sign","name":"Welcome sign","text":"Love is in the air.","step":"Read the welcome sign"}]},
		{"name":"Service Tunnel","style":"industrial","goal":"Find the way down","objects":[
			{"kind":"console","name":"Old console","text":"The hatch unlocks below you.","step":"Use the old console"},
			{"kind":"barrel","name":"Rusted drum"}]}
	]}

class Provider extends "res://addons/grove/model_http.gd":
	var calls = []
	func request(node:Node,url:String,_headers:PackedStringArray,payload:String,_timeout:int,_limit:int,reader=null) -> Array:
		var body = Store.parse(payload)
		calls.append({"url":url,"body":body,"payload":payload})
		var reply = GAME if "Design a short playable game" in payload else {"command":QUESTION}
		reader.line("data: "+JSON.stringify({"type":"response.output_text.delta","delta":JSON.stringify(reply)}))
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
	words()
	var original = Store.blank()
	if not check(not Store.export_world(original,path),"Disposable project"):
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
	original = screen.db.world.duplicate(true)
	await whole_game(original)
	await archivist_question(original)
	screen.free()
	for suffix in ["",".bak",".grove-tmp"]: DirAccess.remove_absolute(ProjectSettings.globalize_path(path+suffix))
	print("Game prompt · %d checks, %d failures"%[checks,failures])
	quit(int(failures>0))

func words():
	check(GameDraft.wants(REQUEST),"The captain's prompt asks for a game")
	check(GameDraft.wants("Build a horror RPG on a resort island."),"The documented example asks for a game")
	for edit in ["Rename the game to Lattice.","Set the game theme to horror.","Add a crate named Cooler.",
			"Build a 3-story lodge building named Beacon at (0, 0).","Record the lore that the Lattices lie beneath the resort."]:
		check(not GameDraft.wants(edit),"An edit stays an edit: "+edit)
	var asked = Model.structure_plan({"commands":["Which floor should the hall be on?"]},Store.blank())
	check("The model asked" in asked.get("error","") and "couldn't parse" not in asked.error,"Structures never parse a question")
	var unusable = Model.structure_plan({"commands":["Sounds like a fun build!"]},Store.blank())
	check(unusable.get("error","").begins_with("Grove couldn't use the model's reply"),"Structures say the model wrote the unusable line")

func whole_game(original:Dictionary):
	check(screen._input_mode=="","Ordinary prompt box")
	screen.input.text=REQUEST
	await screen._submit()
	if not check(provider.calls.size()==1,"One model call"): return
	var call = provider.calls[0]
	check(call.url.ends_with("/responses") and call.body.model=="gpt-6.3-astra","Configured ChatGPT model")
	check(call.body.get("reasoning",{}).get("effort")=="max","Saved effort")
	check("Design a short playable game" in call.payload and "ONE Grove English sentence" not in call.payload,"The prompt reaches the game draft, not the archivist")
	var shown = screen.info.get_parsed_text()
	check("couldn't parse" not in shown and QUESTION not in shown,"No reply is read as an instruction")
	if not check(screen.pending.get("replace",false),"Whole-game review. "+shown.left(300)): return
	check(screen.pending.world.zones.size()==2 and screen.pending.world.title=="The Lattices","Two scenes become zones")
	check("Apply replaces" in shown,"Review warns before replacing the game")
	check(screen.db.world==original,"Preview never writes the project")
	screen._accept()
	check(screen.db.world.title=="The Lattices" and screen.db.world.zones.size()==2,"Apply saves the drafted game")
	check(screen._input_mode=="","Apply returns to ordinary prompts")
	screen._history(true)
	check(screen.db.world==original,"One Undo restores the previous game")

func archivist_question(original:Dictionary):
	provider.calls.clear()
	screen.input.text="Record the lore that the Lattices lie beneath the resort."
	await screen._submit()
	if not check(provider.calls.size()==1,"One archivist call"): return
	check("ONE Grove English sentence" in provider.calls[0].payload,"Lore requests still go to the archivist")
	var shown = screen.info.get_parsed_text()
	check("The model asked" in shown and QUESTION in shown,"Show the model's question. "+shown.left(300))
	check("couldn't parse" not in shown,"Never parse a question as a command")
	check(not screen.pending and screen.db.world==original,"Nothing changes")
