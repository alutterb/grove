extends SceneTree
const Studio = preload("res://addons/grove/studio.gd")
const Store = preload("res://addons/grove/workspace.gd")
var checks = 0
var errors = 0
var path = "user://test-studio-%d.json"%Time.get_ticks_usec()

class MockModel:
	extends Studio.Model
	var calls = []
	var reply = {}
	func request(text:String,_w:Dictionary,scope:Dictionary,role:String="auto",model_override:String="",_review:Dictionary={})->Dictionary:
		calls.append({"text":text,"scope":scope.duplicate(),"role":role,"model":model_override,"cloud":plan_account.enabled,"slug":plan_account.selected,"provider":api_provider})
		_review.world=Store.apply(_w,reply).world
		return reply.duplicate(true)

func _init():
	call_deferred("run")

func check(ok,what):
	checks += 1
	if not ok:
		errors += 1
		push_error(what)

func key(code:int,pressed:bool,ctrl:bool=false):
	var ev = InputEventKey.new()
	ev.keycode = code
	ev.physical_keycode = code
	ev.pressed = pressed
	ev.ctrl_pressed = ctrl
	Input.parse_input_event(ev)
	await process_frame

func run():
	var file = FileAccess.open(path,FileAccess.WRITE)
	file.store_string(FileAccess.get_file_as_string("res://examples/last_relay.json"))
	file.close()
	var s = Studio.new()
	s.db = Store.new(path)
	root.add_child(s)
	s.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	await process_frame
	check(s.db.world.title=="The Last Relay" and s.zone=="relay","Ready")
	check(s.stage.handles.has("actors.mara") and not s.stage.handles.has("actors.ivo"),"Only active zone")
	check(s.db.world.actors.size()==2,"Actors loaded")
	var pt = s.stage.camera.unproject_position(Vector3(-0.65,1.1,2.6))
	s.stage._select(pt*Vector2(s.stage.size)/Vector2(s.stage.vp.size))
	check(s.focus.get("id")=="mara","Select 3D model")
	s._select("actors","mara")
	check("hello" in s.info.get_parsed_text(),"Dialogue linked")
	s._test()
	check("7 / 7" in s.info.get_parsed_text(),"All routes")
	s._follow("path:water.shared")
	check("Ivo" in s.info.get_parsed_text() or "[ivo]" in s.info.get_parsed_text(),"Path details")
	for example in s.active_examples:
		var result = Store.apply(s.db.world,s.English.plan(example[1],s.db.world,s.focus))
		check("error" not in result,"Example "+example[0]+" "+str(result.get("error","")))
	s.filter.text = "ceramic"
	s._populate()
	check(s.row_index.has("items.fuse"),"Search all tables")
	s.filter.clear()
	s._select("props","rations")
	s.input.text = "Give it a rusty metal texture"
	s._submit()
	check(s.pending.get("world",{}).get("props",{}).get("rations",{}).get("texture")=="rust","Preview texture")
	check(s.db.world.props.rations.texture=="wood","Preview is isolated")
	check(s.apply_btn.visible and not s.submit_btn.visible,"Review UI")
	s._discard()
	check(s.db.world.props.rations.texture=="wood" and s.pending.is_empty(),"Discard")
	s._submit()
	s._accept()
	check(s.db.world.props.rations.texture=="rust","Commit")
	s._history(true)
	check(s.db.world.props.rations.texture=="wood","Undo")
	s._history(false)
	check(s.db.world.props.rations.texture=="rust","Redo")
	s._history(true)
	s._select("props","rations")
	s.input.text = "Give it a rusty metal texture"
	s._submit()
	s._follow("carry")
	check(s.pending.has("uncarried") and s.pending.world.migrations.size()==1,"Approve save migration")
	s._follow("carry")
	check(not s.pending.world.has("migrations"),"Remove migration approval")
	s._follow("carry")
	s._accept()
	check(s.db.world.has("migrations"),"Persist approved migration")
	s._history(true)
	check(not s.db.world.has("migrations"),"Undo removes migration approval")
	s._history(false)
	check(s.db.world.has("migrations"),"Redo restores migration approval")
	s._history(true)
	s._file_command(13)
	check(s.heading.text=="GAME SYSTEMS" and "Inventory" in s.info.get_parsed_text(),"Systems available")
	var had_inv = s.Modules.resolve(s.db.world).inventory
	s._follow("switch:inventory")
	check(s.pending.world.modules.inventory==not had_inv,"Individual module control")
	s._discard()
	s._performance({})
	check("Voice study" not in s.info.get_parsed_text() and "rigged actor" in s.info.get_parsed_text(),"Performance error avoids removed menu entry")
	s._propose({"ops":[{"op":"put","table":"scripts","id":"probe","value":{"name":"Probe","source":"on start:\n\tsay(\"Ready.\")\n"}}]})
	s._accept()
	s._follow({"edit_script":"probe"})
	check(is_instance_valid(s.external) and not s.submit_btn.visible and not s.dismiss_btn.visible,"Inline script editor hides prompt action buttons")
	var code_box = s.external.find_child("Source",true,false)
	var unsaved = "on start:\n\tsay(\"Unsaved script work.\")\n"
	code_box.text = unsaved
	var job_ops = [{"op":"patch","table":"props","id":"rations","value":{"texture":"moss"}}]
	var job = {
		"id": 91, "status": "ready", "ops": job_ops,
		"world": Store.apply(s.db.world,{"ops":job_ops}).world,
		"base_world": s.db.world, "base_revision": s.db.revision,
		"revising": false, "revises": 0, "previous_pending": {},
		"room_warnings": [], "clash_versions": [], "notes": [],
		"visual_review": {}, "draft_id": "", "prompt": "Give rations moss",
		"label": "Rations — moss", "continued": false, "request": {},
		"live": Studio.LiveStream.new()
	}
	s.jobs.jobs.append(job)
	s._open_job_review(job)
	check(not s.pending.is_empty() and s.pending.world.props.rations.texture == "moss" and s.dismiss_btn.visible,"Finished job opens review while script editor is open")
	s._discard()
	check(s.pending.is_empty() and s.jobs.jobs.is_empty(),"Discard clears finished job review")
	check(is_instance_valid(s.external) and is_instance_valid(code_box) and code_box.text == unsaved,"Discard keeps unsaved inline script edits")
	check(not s.submit_btn.visible and not s.input.visible,"Inline script editor keeps prompt hidden after Discard")
	s._close_external()
	check(not is_instance_valid(s.external) and s.submit_btn.visible and s.input.visible,"Closing inline script editor restores prompt button")
	s._history(true)
	s._select("props","rations")
	s.input.text = "Make it shimmer like wet sea glass"
	s._submit()
	check(s.pending.is_empty() and "AI setup" in s.info.get_parsed_text(),"Unparsed free-form prompt guides to AI setup")
	s.input.text = "Make it look like an antique brass telescope on a tripod, pointed at the sky."
	s._submit()
	var message=s.info.get_parsed_text()
	check("Line 1" in message and "offline command" in message and "Unknown reference" not in message and "Create it first" not in message,"No invented object name in the offline error")
	check("Open AI setup" in message and "Offline commands" in message,"Keep the setup and command links")
	check("Unknown reference" in s.English.plan("Color Missing Lamp red.",s.db.world,s.focus).get("error",""),"Real name lookup errors remain specific")
	s.inspector_btn.pressed.emit()
	check(s.details.visible and s.db.world.props.rations.name in s.info.get_parsed_text() and not s.showing_error,"Details returns from the error to the selection")
	s.no_provider_mode = Studio.NoProviderMode.BLOCK_AND_PROMPT
	s.input.text = "Color it red."
	s._submit()
	check(s.pending.is_empty() and "AI setup" in s.info.get_parsed_text(),"Block mode requires configured AI provider")
	s.no_provider_mode = Studio.NoProviderMode.OFFLINE_FALLBACK
	var original_model = s.model
	var mock = MockModel.new()
	s.remove_child(original_model)
	s.add_child(mock)
	s.model = mock
	mock.reply = {"ops":[{"op":"patch","table":"props","id":"rations","value":{"texture":"stone"}}]}
	s._set_ai("ollama","mock-local")
	check(s.ai_label.text=="Ollama · mock-local" and not s.manage_usage.visible,"Local provider label")
	s.input.text = "Make it look like carved stone"
	await s._submit()
	check(mock.calls.size()==1 and mock.calls[0].model=="mock-local" and not mock.calls[0].cloud,"Routes directly to configured local model")
	check(s.pending.get("world",{}).get("props",{}).get("rations",{}).get("texture")=="stone","Configured local model preview")
	s._discard()
	mock.plan_account.enabled = true
	mock.plan_account.selected = "gpt-mock"
	s._set_ai("chatgpt","gpt-mock")
	check(s.ai_label.text=="ChatGPT · gpt-mock" and s.manage_usage.visible,"ChatGPT provider label and usage link")
	s.input.text = "Give it a carved stone surface"
	await s._submit()
	check(mock.calls.size()==2 and mock.calls[1].cloud and mock.calls[1].slug=="gpt-mock","Routes directly to configured ChatGPT plan")
	check(s.pending.get("world",{}).get("props",{}).get("rations",{}).get("texture")=="stone","Configured ChatGPT preview")
	s._discard()
	mock.plan_account.enabled = false
	s._set_ai("claude","claude-opus-5-5")
	check(s.ai_label.text=="Claude · claude-opus-5-5" and not s.manage_usage.visible,"Claude provider label")
	s.input.text = "Give it a carved stone surface"
	await s._submit()
	check(mock.calls.size()==3 and mock.calls[2].provider=="claude" and mock.calls[2].model=="claude-opus-5-5" and not mock.calls[2].cloud,"Routes directly to configured Claude model")
	s._discard()
	s._set_ai("gemini","gemini-helium")
	check(s.ai_label.text=="Gemini · gemini-helium" and mock.api_provider=="gemini","Gemini provider label and route")
	s._set_ai("","")
	check(s._configured_provider()=="" and mock.api_provider=="" and not s.manage_usage.visible,"Disconnected provider returns to offline")
	s.remove_child(mock)
	mock.free()
	s.add_child(original_model)
	s.model = original_model
	var unreachable = s.db.world.duplicate(true)
	unreachable.actors.erase("ivo")
	for d in ["runner","secret","hope"]: unreachable.dialogue.erase(d)
	s._preview(unreachable)
	check("water.shared" in s.info.get_parsed_text() and "was reachable" in s.info.get_parsed_text(),"Warn about lost ending before saving")
	s._discard()
	s._file_command(0)
	s._accept()
	check(s.db.world.zones.main.style=="empty" and not s.db.world.props,"New empty sky")
	s._placeholder()
	check(s.focus.id=="object_1" and s.db.world.props.object_1.kind=="box","Object created")
	s.input.text="Make it a red lantern named Beacon"
	s._submit()
	s._accept()
	check(s.db.world.props.object_1.kind=="lantern" and s.db.world.props.object_1.name=="Beacon","Identity maintained")
	s._file_command(1)
	s._accept()
	check(s.db.world.actors.has("mara"),"Restored sample")
	var original = s.db.revision
	s.input.text="Remove mara"
	s._submit()
	check(not s.pending.is_empty() and s.db.revision==original,"Preview removal of a referenced actor")
	s._discard()
	s._file_command(0)
	s._accept()
	s.input.text = FileAccess.get_file_as_string("res://examples/last_relay.txt")
	s._submit()
	check(not s.pending.is_empty(),"Generate from sample English")
	s._accept()
	check(FileAccess.get_file_as_string(path)==FileAccess.get_file_as_string("res://examples/last_relay.json"),"File matches")
	s._file_command(0)
	s._accept()
	s._placeholder()
	check(s.db.world.props.has("object_1"),"Created object for delete test")
	s._follow("delete")
	check(not s.db.world.props.has("object_1") and s.focus.is_empty(),"Delete removes selected object")
	s._history(true)
	check(s.db.world.props.has("object_1"),"Undo restores deleted object")
	s._file_command(1)
	s._accept()
	s._select("actors","mara")
	check("Delete object" in s.info.get_parsed_text(),"Stage object offers delete")
	var rev_before = s.db.revision
	var note_before = s.note.text
	s._follow("delete")
	check(not s.db.world.actors.has("mara") and s.db.revision!=rev_before,"Remove a referenced actor")
	s._history(true)
	s._select("quests","water")
	note_before = s.note.text
	s._follow("delete")
	check(not "Delete object" in s.info.get_parsed_text() and s.db.world.quests.has("water") and s.db.revision==rev_before and s.note.text!=note_before,"Delete is offered only for Stage objects")
	s._select("props","rations")
	s.input.text = "Give it a rusty metal texture"
	s._submit()
	note_before = s.note.text
	s._follow("delete")
	check(not s.pending.is_empty() and s.db.world.props.has("rations") and s.db.revision==rev_before and s.note.text!=note_before,"Delete during a preview keeps the world and shows notice")
	s._discard()
	# Single-edit review shows only warnings caused by that edit, not pre-existing ones.
	var noisy = s.db.world.duplicate(true)
	noisy.zones.orphan_zone = {"name":"Orphan"}
	noisy.props.pre_cube = {"name":"PreCube","kind":"bookshelf","zone":"main","pos":[4,4]}
	noisy.props.cottage = {"name":"Cottage","kind":"house","zone":"main","pos":[-4,4]}
	check(not Store.export_world(noisy,path) and not s.db.open(),"Save noisy world")
	s._refresh(true)
	s._select("props","cottage")
	s.input.text = "Color it red"
	s._submit()
	var small_review = s.info.get_parsed_text()
	check(not s.pending.is_empty() and "orphan_zone" not in small_review and "pre_cube" not in small_review and "bookshelf" not in small_review,"Small edit hides pre-existing warnings · "+small_review.left(300))
	s._discard()
	s._propose({"ops":[{"op":"patch","table":"props","id":"cottage","value":{"kind":"gazebos"}}]})
	var new_odd = s.info.get_parsed_text()
	check("gazebos" in new_odd and "plain cube" in new_odd and "pre_cube" not in new_odd,"Single edit surfaces its own newly ignored kind · "+new_odd.left(300))
	s._discard()
	s._preview(noisy,{},[],true)
	check("bookshelf" in s.info.get_parsed_text() and "plain cube" in s.info.get_parsed_text(),"Whole-world preview shows ignored items")
	s._discard()
	s.stage.yaw = 0.0
	s.input.grab_focus()
	await key(KEY_W,true)
	s.stage.grab_focus()
	var p0 = s.stage.pivot
	await process_frame
	s.stage._process(0.1)
	check(s.stage.pivot == p0,"Stage ignores a key pressed while typing")
	await key(KEY_W,false)
	await key(KEY_UP,true)
	s.stage._process(0.1)
	check(s.stage.has_focus() and s.stage.pivot.z < p0.z,"Arrow key moves the focused stage and keeps focus")
	await key(KEY_UP,false)
	var p1 = s.stage.pivot
	await key(KEY_W,true,true)
	s.stage._process(0.1)
	check(s.stage.pivot == p1,"Modified keys do not move the stage")
	await key(KEY_W,false,true)
	s.stage.plan_view = true
	s.stage.yaw = 1.18
	await key(KEY_D,true)
	s.stage._process(0.1)
	check(s.stage.pivot.x > p1.x and is_equal_approx(s.stage.pivot.z,p1.z),"Plan view moves along screen axes")
	await key(KEY_D,false)
	s.stage.plan_view = false
	s.free()
	await process_frame
	for suffix in ["",".bak",".grove-tmp"]: DirAccess.remove_absolute(ProjectSettings.globalize_path(path+suffix))
	print("Studio ",checks," checks, ",errors," failures.")
	quit(1 if errors else 0)
