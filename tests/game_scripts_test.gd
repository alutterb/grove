extends SceneTree
## A one-shot prompt asks for a party the player switches between, with
## permanent death per hero. Grove's records cannot express that, so the
## mocked model writes a script. Studio shows it before Apply, lists and
## edits it, and the game runs it: in the game state, in saves and in play.
const Studio = preload("res://addons/grove/studio.gd")
const Store = Studio.Store
const State = preload("res://runtime/state.gd")
const Game = preload("res://runtime/game.gd")
const ScriptView = preload("res://addons/grove/script_view.gd")
const Pack = preload("res://addons/grove/pack.gd")
const Migration = preload("res://runtime/migration.gd")
const REQUEST = "A barrow raid with a party of four. The player switches between them with the number keys, and a hero who falls is gone for good."
const PARTY = """# Four heroes. Keys 1 to 4 pick the leader. A hero who falls stays dead.
var names = ["Mara", "Ilo", "Bren", "Sefa"]
var health = [100, 100, 100, 100]
var alive = [true, true, true, true]
var lead = 0

on start:
	show_party()

on key "1":
	switch_to(0)
on key "2":
	switch_to(1)
on key "3":
	switch_to(2)
on key "4":
	switch_to(3)

on fall:
	alive[lead] = false
	health[lead] = 0
	say(names[lead] + " has fallen for good.")
	for i in range(4):
		if alive[i]:
			lead = i
			set_hp(health[i])
			say(names[i] + " takes the lead.")
			break
	show_party()

func switch_to(i):
	if i == lead:
		return
	if not alive[i]:
		say(names[i] + " has fallen.")
		return
	health[lead] = hp()
	lead = i
	set_hp(health[i])
	say(names[i] + " takes the lead.")
	show_party()

func show_party():
	var line = ""
	for i in range(4):
		var value = health[i]
		if i == lead:
			value = hp()
		if alive[i]:
			line += names[i] + " " + str(value) + "   "
		else:
			line += names[i] + " (fallen)   "
	status(line)
"""
const DAWN = """var elapsed = 0
var presses = 0

on tick:
	elapsed += dt()
	if elapsed >= 0.5 and not flag("dawn"):
		set_flag("dawn", true)
		say("Dawn breaks over the barrow.")

on key "t":
	move_to("camp", 2, 3)

on key "z":
	presses += 1
"""
const NOTE = "Add the camp sign."
const FIRST = {"next":NOTE,"ops":[
	{"op":"project","value":{"title":"Barrow Raid","theme":{"mood":"horror","graphics":"standard","voice":"terse","notes":"Cold stone."}}},
	{"op":"patch","table":"zones","id":"main","value":{"name":"Barrow Gate"}},
	{"op":"put","table":"zones","id":"camp","value":{"name":"Camp","style":"empty"}},
	{"op":"put","table":"enemies","id":"wight","value":{"name":"Wight","zone":"main","pos":[6,-6],"hp":30,"damage":12}},
	{"op":"put","table":"scripts","id":"party","value":{"name":"Party","source":PARTY}},
	{"op":"put","table":"scripts","id":"dawn","value":{"name":"Dawn","source":DAWN}}
]}
const SECOND = {"missing":["Portraits for each hero: Grove has no character art beyond its built-in figures."],"ops":[
	{"op":"put","table":"props","id":"camp_sign","value":{"name":"Camp sign","zone":"camp","kind":"sign","pos":[0,-3],"text":"Rest here."}}
]}

# Records the world error the game would show, without the load failure line
# the suite reads as a failure.
class Probe:
	extends "res://runtime/game.gd"
	var message := ""
	func _world_error(reason: String) -> void:
		message = reason

class Provider extends "res://addons/grove/model_http.gd":
	var calls = []
	var replies = []
	var turn = 0
	func play(queue:Array):
		replies = queue
		turn = 0
	func request(_node:Node,url:String,_headers:PackedStringArray,payload:String,_timeout:int,_limit:int,reader=null) -> Array:
		if url.ends_with("/api/tags"):
			return [HTTPRequest.RESULT_SUCCESS,200,[],'{"models":[{"name":"party"}]}'.to_utf8_buffer()]
		var reply = replies[mini(turn,replies.size()-1)]
		turn += 1
		calls.append({"url":url,"body":Store.parse(payload)})
		var raw = JSON.stringify(reply)
		reader.line(JSON.stringify({"delta":raw}))
		reader.line(JSON.stringify({"raw":raw}))
		return [HTTPRequest.RESULT_SUCCESS,200,[],PackedByteArray()]

var path = "user://game-scripts-%s.json"%Time.get_ticks_usec()
var slot = "user://game-scripts-slot-%s.json"%Time.get_ticks_usec()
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
	if not check(not Store.export_world(Store.blank(),path),"Disposable game"):
		quit(1)
		return
	screen.db=Store.new(path)
	screen.model._transport=provider
	root.add_child(screen)
	await process_frame
	var w = await draft()
	if not w.is_empty():
		await edit(w)
		play(screen.db.world)
		await live(screen.db.world)
	await stops()
	check("runtime/script_parse.gd" in Pack.CONTENT and "runtime/script_build.gd" in Pack.CONTENT and "runtime/script_run.gd" in Pack.CONTENT,"Exported games carry the script engine")
	screen.free()
	for file in [path,path+".bak",path+".grove-tmp",slot,slot+".bak"]: DirAccess.remove_absolute(ProjectSettings.globalize_path(file))
	print("Game scripts · %d checks, %d failures"%[checks,failures])
	quit(int(failures>0))

func draft() -> Dictionary:
	screen._set_ai("gguf","party.gguf")
	screen._file_command(61)
	screen.input.text=REQUEST
	provider.play([FIRST,SECOND])
	await screen._submit()
	if not check(screen.pending.get("replace",false),"Preview the game · "+screen.info.get_parsed_text().left(300)): return {}
	var prompt = provider.calls[0].body.prompt
	check("Game functions, the only way to reach the game" in prompt and "on key \"1\"" in prompt,"The model learns the script language")
	check("write a script for it" in prompt and "No paths or configuration" in provider.calls[0].body.system,"Scripts for behavior records cannot express")
	var w = screen.pending.world
	check(w.scripts.party.source==PARTY and w.scripts.dawn.name=="Dawn","Scripts arrive as records")
	var review = screen.info.get_parsed_text()
	check("Party   ·   " in review and "new" in review and "takes the lead" in review,"The review shows each script's full source")
	var preamble = review.get_slice(PARTY,0).get_slice("SCRIPTS\n",1)
	check("Party   ·   " in preamble and preamble.count("\n")<=2,"Script source follows at most three lines including the section heading")
	check(review.find("SCRIPTS") < review.find("NOT BUILT") and "Portraits for each hero" in review,"Scripts sit above what stays not built")
	screen._select("scripts","party")
	check("switch_to(0)" in screen.info.get_parsed_text() and "Edit script" not in screen.info.get_parsed_text(),"A script in a preview is read-only")
	screen._follow({"edit_script":"party"})
	check(not is_instance_valid(screen.external) or screen.external.find_child("Source",true,false) == null,"Editing waits for Apply")
	screen._accept()
	check(screen.db.world==w and Store.read_world(path).world.scripts.party.source==PARTY,"Apply saves the scripts")
	return w

func edit(w:Dictionary):
	check(screen.row_index.has("scripts.party") and screen.row_index.has("scripts.dawn"),"The World tree lists scripts")
	screen._select("scripts","party")
	var shown = screen.info.get_parsed_text()
	check("Edit script" in shown and "switch_to(0)" in shown and "Listens for" in shown,"Select a script to read it")
	check("Listens for   start, key 1, key 2, key 3, key 4, fall" in shown and "Changes   HUD messages, health, HUD status" in shown,
		"The script inspector lists triggers and changes")
	screen._follow({"edit_script":"party"})
	var code = screen.external.find_child("Source",true,false) if is_instance_valid(screen.external) else null
	if not check(code is CodeEdit and code.text==PARTY,"Open the script editor"): return
	code.text = PARTY.replace("show_party()\n\non key \"1\"","show_party()\n\tOS.execute(\"rm\", [])\n\non key \"1\"")
	_press("Preview edit")
	check(is_instance_valid(screen.external) and "Line 9" in screen.info.get_parsed_text() and not screen.pending,"The editor rejects an escaping line and keeps the text")
	code.text = PARTY.replace(" takes the lead.\")\n\tshow_party()\n"," steps forward.\")\n\tshow_party()\n")
	_press("Preview edit")
	if not check(screen.pending.get("diff",[]).size()==1 and screen.pending.diff[0].record=="scripts.party","Preview the edit · "+screen.info.get_parsed_text().left(200)): return
	check("changed" in screen.info.get_parsed_text(),"The review marks the script changed")
	screen._accept()
	check("steps forward" in Store.read_world(path).world.scripts.party.source,"Apply saves the author's edit")
	screen._history(true)
	check(screen.db.world==w,"Undo restores the model's script")
	screen._history(false)

func _press(label:String):
	for button in screen.external.find_children("*","Button",true,false):
		if button.text==label:
			button.pressed.emit()
			return

func play(w:Dictionary):
	var state = State.new()
	state.reset(w)
	var party = func(): return state.data.scripts.party
	check(state.script_error=="" and state.data.script_status.begins_with("Mara 100   Ilo 100"),"on start shows the party · "+state.script_error)
	state.run_scripts([["key","2"]])
	check(party.call().lead==1 and state.data.hp==100,"Key 2 switches to Ilo")
	check(state.hurt(40)==40 and state.data.hp==60,"Ilo takes a hit of 40")
	state.run_scripts([["key","3"]])
	check(party.call().lead==2 and state.data.hp==100 and party.call().health[1]==60,"Bren takes over with full health and Ilo keeps 60")
	state.run_scripts([["key","2"]])
	check(state.data.hp==60,"Ilo returns with 60")
	var dealt = state.hurt(500)
	check(state.data.hp==100 and party.call().lead==0 and party.call().alive==[true,false,true,true],"Ilo falls for good and Mara takes the lead")
	check(dealt==60,"The hit counts Ilo's 60 health, not Mara's · "+str(dealt))
	check("Ilo (fallen)" in state.data.script_status,"The HUD line shows the fallen hero")
	var lines = state.scripts.take_messages()
	check(lines.size()>=2 and "Ilo has fallen for good." in lines,"Messages for the HUD · "+str(lines))
	state.run_scripts([["key","2"]])
	check(party.call().lead==0 and "Ilo has fallen." in state.scripts.take_messages(),"A fallen hero cannot lead")
	check(state.save_game(slot)=="","Save the party")
	var loaded = State.new()
	loaded.reset(w)
	check(loaded.load_game(slot)=="" and loaded.data.scripts.party.alive==[true,false,true,true],"Load keeps who fell")
	loaded.run_scripts([["key","2"]])
	check(loaded.data.scripts.party.lead==0,"A loaded game still refuses the fallen hero")
	loaded.run_scripts([["key","3"]])
	check(loaded.data.scripts.party.lead==2 and loaded.script_error=="","A loaded game switches heroes")
	var tampered = loaded.data.duplicate(true)
	tampered.scripts.party.stolen = 1
	check(not loaded._valid_data(tampered),"A save with unknown script variables is refused")
	for i in 3: loaded.hurt(500)
	check(loaded.data.hp==0 and loaded.data.script_status.count("(fallen)")==4,"When every hero falls the game ends")
	loaded.reset(w)
	check(loaded.scripts.take_messages().is_empty(),"A new run drops the last run's messages")
	var renamed = w.duplicate(true)
	renamed.scripts.party.source = PARTY.replace("lead","leader")
	check(Migration.prepare(w,renamed).get("error","").contains("variable names"),"Saves cannot carry over renamed script variables")
	var reworded = w.duplicate(true)
	reworded.scripts.party.source = PARTY.replace("takes the lead.","steps up.")
	check(Migration.prepare(w,reworded).has("world"),"Saves carry over a script edit that keeps its variables")

func live(w:Dictionary):
	var game_path = "user://game-scripts-play-%s.json"%Time.get_ticks_usec()
	check(Store.export_world(w,game_path)=="","Publish the game")
	var g = Game.new()
	g._world_path = game_path
	root.add_child(g)
	for i in 12: await physics_frame
	if check(g._active and g.state.data.script_status.begins_with("Mara 100"),"Boot the game with its scripts · "+g.state.script_error):
		_key(KEY_2)
		for i in 2: await physics_frame
		check(g.state.data.scripts.party.lead==1 and "Ilo steps forward." in g.hud.message,"A number key switches heroes in play · "+g.hud.message)
		for i in 40: await physics_frame
		check(g.state.data.flags.get("dawn",false),"Ticks run in play")
		_key(KEY_Z,KEY_W)
		for i in 2: await physics_frame
		check(g.state.data.scripts.dawn.presses==0,"Walking forward on an AZERTY keyboard, where W types z, runs no script")
		_key(KEY_Z)
		for i in 2: await physics_frame
		check(g.state.data.scripts.dawn.presses==1,"A z press away from the movement keys runs on key \"z\"")
		g.state.hurt(500)
		for i in 2: await physics_frame
		check(g.panel=="" and g.state.data.hp==100,"A fallen hero hands over without the death panel")
		_key(KEY_T)
		for i in 2: await physics_frame
		check(g.state.data.zone=="camp" and g.region.name=="Region_camp","move_to takes the player to the camp")
		check(g.quicksave(game_path+".slot")=="","Save in play")
		for i in 3: g.state.hurt(500)
		for i in 2: await physics_frame
		check(g.panel=="death","The death panel opens when the whole party has fallen")
		g.quickload(game_path+".slot")
		for i in 2: await physics_frame
		for i in 3: g.state.hurt(500)
		g.open_panel("death")
		g.quickload(game_path+".slot")
		for i in 2: await physics_frame
		check(g.panel=="" and g.hud.message=="Game restored","A load drops messages from before it · "+g.hud.message)
	g.free()
	for file in [game_path,game_path+".slot",game_path+".slot.bak"]: DirAccess.remove_absolute(ProjectSettings.globalize_path(file))

# A script error stops only that script, shows why in play and in Studio (with
# Fix with AI), and lets the rest of the game keep running. An escaping script
# still refuses to boot.
func stops():
	var w = Store.blank()
	w.enemies.wight = {"name":"Wight","zone":"main","pos":[20,-20]}
	w.scripts = {
		"probe":{"name":"Probe","source":"var names = []\non fall:\n\tsay(names[0])"},
		"pulse":{"name":"Pulse","source":"var ticks = 0\non tick:\n\tticks += 1"}
	}
	var game_path = "user://game-scripts-stop-%s.json"%Time.get_ticks_usec()
	var err_log = "user://game-scripts-errors-%s.json"%Time.get_ticks_usec()
	check(Store.export_world(w,game_path)=="","Publish a game whose on fall fails")
	var g = Probe.new()
	g._world_path = game_path
	g.script_error_log = err_log
	root.add_child(g)
	for i in 4: await physics_frame
	g.state.hurt(500)
	g.open_panel("death")
	for i in 2: await physics_frame
	var death_text = "\n".join(g.hud.pop.find_children("*","Label",true,false).map(func(l): return l.text))
	check(g._active and g.message == "" and g.state.data.hp == 0 and "scripts.probe line 3" in g.hud.message and "scripts.probe line 3" in death_text,"A failing on fall keeps the game running and shows the error · "+g.hud.message)
	# Restart, verify sibling script still ticks and pause screen shows script errors too.
	g.state.data.hp = 100
	g.open_panel("")
	var before_ticks = g.state.data.scripts.pulse.ticks
	for i in 6: await physics_frame
	check(g.state.data.scripts.pulse.ticks > before_ticks,"Other scripts keep running after probe fails")
	g.open_panel("pause")
	var pause_text = "\n".join(g.hud.pop.find_children("*","Label",true,false).map(func(l): return l.text))
	check("SCRIPT ERRORS" in pause_text and "scripts.probe line 3" in pause_text,"Pause menu shows script errors")
	# The log outlives a load and a restart, and gathers later errors.
	g.open_panel("")
	check(g.quicksave(game_path+".slot")=="" and g.quickload(game_path+".slot")=="","Save and load after the error")
	check("scripts.probe line 3" in ScriptView.play_errors(w,err_log).get("probe",""),"A load keeps the logged error")
	g._on_command("restart",null)
	for i in 2: await physics_frame
	check(g.state.scripts.reports.is_empty() and "scripts.probe line 3" in ScriptView.play_errors(w,err_log).get("probe",""),"A restart keeps the logged error")
	var other = w.duplicate(true)
	other.title = "Another world"
	other.scripts.pulse.source = "var names = []\non start:\n\tsay(names[0])"
	g.boot(other)
	check(ScriptView.play_errors(other,err_log).keys()==["pulse"],"Another world starts its own log")
	g._on_command("restart",null)
	g.state.hurt(500)
	for i in 2: await physics_frame
	check(ScriptView.play_errors(other,err_log).size()==2,"Errors from one run gather in the log")
	g.free()
	g = Probe.new()
	g._world_path = game_path
	g.script_error_log = err_log
	root.add_child(g)
	for i in 2: await physics_frame
	g.boot(w)
	g.state.hurt(500)
	for i in 2: await physics_frame
	check(ScriptView.play_errors(w,err_log).has("probe"),"A new run logs its own error")
	g.free()
	g = Probe.new()
	g._world_path = game_path
	g.script_error_log = err_log
	root.add_child(g)
	for i in 2: await physics_frame
	check(ScriptView.play_errors(w,err_log).is_empty(),"A new run clears the last run's log")
	g.state.hurt(500)
	for i in 2: await physics_frame
	g.free()
	# Studio surfaces the logged play error and routes Fix with AI to the model.
	var editor = Studio.new()
	editor.db = Store.new(game_path)
	editor.model._transport = provider
	editor.script_error_log = err_log
	root.add_child(editor)
	await process_frame
	editor._set_ai("gguf","party.gguf")
	editor.check_disk()
	check("SCRIPT ERRORS FROM LAST PLAY" in editor.info.get_parsed_text() and "scripts.probe line 3" in editor.info.get_parsed_text(),"Zone details show script errors from last play")
	editor._select("scripts","probe")
	check("LAST PLAY ERROR" in editor.info.get_parsed_text() and "Fix with AI" in editor.info.get_parsed_text(),"Script details offer Fix with AI")
	provider.play([{"ops":[{"op":"patch","table":"scripts","id":"probe","value":{"source":"var names = [\"Hero\"]\non fall:\n\tsay(names[0])"}}]}])
	editor._follow({"fix_script":"probe"})
	while editor.busy: await process_frame
	check(editor.pending.has("world") and "scripts.probe line 3" in provider.calls[-1].body.prompt,"Fix with AI sends the play error to the model and previews the fix")
	editor.free()
	# A script error from before the request is not sent as a problem with it.
	var broken = w.duplicate(true)
	broken.scripts.probe.source = "var names = []\non start:\n\tsay(names[0])"
	check(Store.export_world(broken,game_path)=="","Publish a game whose on start fails")
	editor = Studio.new()
	editor.db = Store.new(game_path)
	editor.model._transport = provider
	editor.script_error_log = ""
	root.add_child(editor)
	await process_frame
	editor._set_ai("gguf","party.gguf")
	provider.play([{"ops":[{"op":"put","table":"props","id":"oak","value":{"name":"Oak","zone":"main","kind":"tree","pos":[4,4]}}]},{"ops":[]}])
	var asked = provider.calls.size()
	editor.input.text = "Make the clearing feel older and more wooded."
	await editor._submit()
	while editor.busy: await process_frame
	check(editor.pending.get("world",{}).get("props",{}).has("oak") and provider.calls.size()==asked+1,"An earlier script error asks for no correction · %d calls"%(provider.calls.size()-asked))
	editor.free()
	w.scripts = {"thief":{"name":"Thief","source":"on start:\n\tOS.execute(\"rm\", [])"}}
	var file = FileAccess.open(game_path,FileAccess.WRITE)
	file.store_string(JSON.stringify(w))
	file.close()
	check("scripts.thief.source Line 2" in Store.read_world(game_path).get("error",""),"Loading a world file with an escaping script fails its check")
	g = Probe.new()
	g._world_path = game_path
	g.script_error_log = err_log
	root.add_child(g)
	await physics_frame
	check(not g._active and "scripts.thief.source Line 2" in g.message,"An exported game refuses that world at load · "+g.message)
	g.free()
	for f in [game_path, game_path+".slot", game_path+".slot.bak", err_log]: DirAccess.remove_absolute(ProjectSettings.globalize_path(f))

func _key(code:int,physical:=0):
	for pressed in [true,false]:
		var event = InputEventKey.new()
		event.keycode = code
		event.physical_keycode = physical if physical else code
		event.pressed = pressed
		Input.parse_input_event(event)
		Input.flush_buffered_events()
