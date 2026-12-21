extends SceneTree

const Studio = preload("res://addons/grove/studio.gd")
const Store = Studio.Store
const ORIGINAL = "Turn this cube into a workshop with two chairs and two machines."
const ROOM = {"room":{"type":"workshop","name":"Print shop","doors":["front","left"],"items":[
	{"kind":"chair","pos":[-2,1],"color":"#bb8855"},
	{"kind":"chair","pos":[2,1],"color":"#bb8855"},
	{"kind":"machine","name":"Press","pos":[-3,-3]},
	{"kind":"machine","name":"Cutter","pos":[3,-3]}
]}}

class Provider extends Studio.Model:
	var sent = []
	var reply = {}
	var queue = []
	func _http(url:String,body:Dictionary={}) -> Dictionary:
		if url != BRIDGE+"/api/plan": return {"error":"Unexpected provider"}
		sent.append(body)
		var raw = JSON.stringify(queue.pop_front() if queue else reply)
		text_delta.emit(raw)
		await get_tree().process_frame
		return {"raw":raw}

var screen = Studio.new()
var provider = Provider.new()
var checks = 0
var failures = 0
var path = "user://revision-%s/game.json"%Time.get_ticks_usec()

func _init(): run.call_deferred()

func check(ok:bool,label:String) -> bool:
	checks += 1
	if not ok:
		failures += 1
		printerr("FAILED: ",label)
	return ok

func run():
	var world = Store.blank()
	world.props.cube = {"kind":"box","name":"Cube","pos":[0,0],"zone":"main"}
	world.props.sign = {"kind":"sign","name":"Sign","pos":[9,0],"zone":"main","text":"Keep me."}
	DirAccess.make_dir_absolute(path.get_base_dir())
	check(not Store.export_world(world,path),"Disposable world")
	screen.model.free()
	screen.model = provider
	screen.db = Store.new(path)
	root.add_child(screen)
	screen.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	await process_frame
	screen._select("props","cube")
	screen.input.text = ORIGINAL
	screen._submit()
	check(screen.pending and not screen.revision.button.visible,"Offline reviews have no Revise button")
	screen._discard()
	screen._set_ai("gguf","shop.gguf")
	await room()
	await component()
	await focused()
	screen.free()
	await process_frame
	preload("res://tests/recovery_cleanup.gd").remove(path)
	clean(ProjectSettings.globalize_path(path.get_base_dir()))
	print("Model revision · %d checks, %d failures"%[checks,failures])
	quit(int(failures>0))

func clean(folder:String):
	for sub in DirAccess.get_directories_at(folder): clean(folder.path_join(sub))
	for file in DirAccess.get_files_at(folder): DirAccess.remove_absolute(folder.path_join(file))
	DirAccess.remove_absolute(folder)

func room():
	var before = screen.db.world.duplicate(true)
	var saved = FileAccess.get_sha256(path)
	var camera = screen.stage.pivot
	provider.reply = ROOM
	screen.input.text = "@structures "+ORIGINAL
	await screen._submit()
	var field = screen.revision
	if not check(field.button.visible and not field.visible,"Revise appears for a model preview"): return
	var first = screen.pending
	var original_query = provider.sent[-1].prompt
	check(ORIGINAL in original_query and '"id":"cube"' in original_query,"Request targets the cube")
	screen._select("props","cube_chair")
	field.button.pressed.emit()
	check(field.visible and field.has_focus(),"Revise focuses the note")
	field.text = "  "
	field.text_submitted.emit(field.text)
	check(provider.sent.size()==1 and is_same(first,screen.pending),"Empty note sends nothing")

	var darker = ROOM.duplicate(true)
	darker.room.items[0].color = "#442211"
	darker.room.items[1].color = "#442211"
	provider.reply = darker
	field.button.pressed.emit()
	field.text = "Make the chairs darker."
	var enter = InputEventKey.new()
	enter.keycode = KEY_ENTER
	enter.pressed = true
	root.push_input(enter,true)
	enter.pressed = false
	root.push_input(enter,true)
	var sent = provider.sent[-1]
	check(sent.model=="shop.gguf" and sent.stream,"Use the configured streaming provider")
	check(original_query in sent.prompt and JSON.stringify(ROOM) in sent.prompt and field.text in sent.prompt,"Send the original request, current room and note")
	check("Change only" in sent.prompt and "Keep everything else" in sent.prompt,"Ask for a targeted revision")
	check("Turn Cube into room Print shop" in screen.live_reply.get_parsed_text() and is_same(first,screen.pending),"Stream the original target while inspecting a child")
	check(screen.apply_btn.disabled and screen.dismiss_btn.disabled and field.button.disabled,"Lock review controls while waiting")
	await process_frame
	var expected = first.world.duplicate(true)
	expected.props.cube_chair.color = "#442211"
	expected.props.cube_chair_2.color = "#442211"
	check(screen.pending.world==expected,"Only the chair colors changed")
	check(not screen.live_reply.visible and not field.visible and field.text=="","Clear stream and note after success")

	var second = screen.pending
	provider.reply = {"room":[]}
	field.button.pressed.emit()
	field.text = "Only one machine."
	field.button.pressed.emit()
	await process_frame
	check(is_same(screen.pending,second) and field.visible and field.text=="Only one machine.","Malformed reply keeps the preview and editable note")
	check(screen.busy and screen.apply_btn.disabled and field.button.disabled,"Keep review locked through correction")
	var single = darker.duplicate(true)
	single.room.items.pop_back()
	provider.reply = single
	await process_frame
	var prompt = provider.sent[-1].prompt
	check("problems" in prompt and original_query in prompt and JSON.stringify(darker) in prompt and "Only one machine." in prompt,"Revise the last valid proposal")
	check("Make the chairs darker." not in prompt and JSON.stringify(ROOM) not in prompt,"Do not accumulate old notes or drafts")
	await process_frame
	expected.props.erase("cube_machine_2")
	check(screen.pending.world==expected,"The second revision removes one machine and keeps the darker chairs")
	check(screen.db.world==before and FileAccess.get_sha256(path)==saved and screen.db.history.is_empty(),"No memory, disk or history change during review")
	screen.dismiss_btn.pressed.emit()
	check(not screen.pending and screen.db.world==before and FileAccess.get_sha256(path)==saved,"Discard after revisions leaves the original world")
	check(screen.focus.id=="cube" and screen.stage.pivot==camera and not field.button.visible,"Restore the initial selection and camera")

	provider.reply = ROOM
	await screen._submit()
	check(provider.sent[-1].prompt==original_query,"A new preview starts without revision context")
	provider.reply = darker
	field.button.pressed.emit()
	field.text = "Make the chairs darker."
	field.text_submitted.emit(field.text)
	await process_frame
	check(screen.db.world==before and FileAccess.get_sha256(path)==saved,"Still untouched before Apply")
	screen.apply_btn.pressed.emit()
	check(screen.db.world==second.world,"Apply commits the revised room in memory")
	check(FileAccess.get_file_as_string(path)==Store.encode(second.world),"Apply writes the exact reviewed bytes")
	check(Store.read_world(path).world.props.cube_chair.color=="#442211","Reopen the darker chair")
	check(not field.button.visible and screen.db.history.size()==1,"Revisions commit in a single step")
	screen._history(true)
	check(screen.db.world==before,"Undo restores the original cube")

func component():
	screen._select("props","cube")
	screen._components()
	provider.reply = {"id":"ink","look":{"red":"0.4","blue":"0.6"}}
	screen.component_board.entry.text = "Give the cube a two-color glow."
	await screen.component_board.submit()
	screen.component_board.dismiss()
	if not check(screen.revision.button.visible,"Model component can be revised in Studio"): return
	screen._select("props","sign")
	provider.reply = {"id":"ink","look":{"red":"0.2","blue":"0.6"}}
	screen.revision.button.pressed.emit()
	screen.revision.text = "Use less red."
	screen.revision.text_submitted.emit(screen.revision.text)
	await process_frame
	check(screen.pending.world.components.ink.look==provider.reply.look and screen.pending.world.bindings.keys()==["cube"],"Keep the original component target")
	screen._discard()

func focused():
	screen._request_focus()
	check(not screen.revision.button.visible,"A partition preview is not a model proposal")
	screen._accept()
	var desk = screen.focused
	desk._choose("sign")
	provider.reply = {"text":"Open"}
	desk.input.text = "@writing Write a line on the sign."
	await desk._submit()
	if not check(desk.revision.button.visible,"Focused model edit has Revise"): return
	provider.reply = {"text":"Closed"}
	desk.revision.button.pressed.emit()
	desk.revision.text = "Say closed."
	desk.revision.text_submitted.emit(desk.revision.text)
	check('Set Sign text to "Closed"' in desk.live_reply.get_parsed_text() and desk.commit.disabled,"Focused revision streams before review")
	await process_frame
	check(desk.session.pending.edits.sign.text=="Closed" and not desk.live_reply.visible,"Replace the focused preview")
	desk._discard()
	check(Store.read_world(path).world.props.sign.text=="Keep me.","Focused discard leaves the sign unchanged")
	provider.sent.clear()
	provider.reply = {"ops":[{"op":"patch","table":"props","id":"sign","value":{"text":"Fresh fish today."}}]}
	desk.input.text = "Write a friendly line on the sign."
	await desk._submit()
	var asked = provider.sent[-1] if provider.sent else {}
	var focused_prompt = asked.get("prompt","")
	check("Build what the request describes" in asked.get("system","") and "Change only props/sign, or create one new prop" in focused_prompt and "256 operations" not in focused_prompt,"An unnamed focused edit asks the general model for one object")
	if not check(desk.session.pending and desk.session.pending.edits.sign.text=="Fresh fish today.","An unnamed focused edit previews the sign. "+desk.error): return
	desk._discard()
	var stall = {"op":"put","table":"props","id":"stall","value":{"name":"Stall","zone":"main","kind":"box","pos":[3,3]}}
	provider.queue = [{"ops":[provider.reply.ops[0],stall]}]
	provider.reply = {"ops":[{"op":"patch","table":"props","id":"sign","value":{"text":"Corrected"}}]}
	desk.input.text = "Write a friendly line on the sign."
	await desk._submit()
	check(desk.session.pending.edits.sign.text=="Corrected" and "Change one object per proposal" in provider.sent[-1].prompt,"An unnamed focused edit changes one object. "+desk.error)
	check(Store.read_world(path).world.props.sign.text=="Keep me.","A rejected focused edit leaves the sign unchanged")
	desk._discard()
	desk._choose("sign")
	provider.reply = {"ops":[stall]}
	desk.input.text = "Add a stall beside the sign."
	await desk._submit()
	check(desk.session.pending and desk.session.pending.edits.keys()==["stall"] and desk.session.pending.edits.stall.name=="Stall","An unnamed focused edit can create one new object while another is selected. "+desk.error)
	desk._discard()
	var full_prompt = Studio.Model.prompt("Write a friendly line on the sign.",Store.read_world(path).world,{"table":"props","id":"sign"})
	check("256 operations" not in full_prompt and "Change only props/sign" not in full_prompt,"The full editor's general model may edit several records")
