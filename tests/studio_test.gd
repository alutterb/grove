extends SceneTree
const Studio = preload("res://addons/grove/studio.gd")
const Store = preload("res://addons/grove/workspace.gd")
var checks = 0
var errors = 0
var path = "user://test-studio-%d.json"%Time.get_ticks_usec()

func _init():
	call_deferred("run")

func check(ok,what):
	checks += 1
	if not ok:
		errors += 1
		push_error(what)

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
	s._select("actors","mara")
	s.input.text='Set the dialogue to "Hello there."'
	s.provider.select(2)
	s._mode(2)
	s._submit()
	check(s.request_context.get("role")=="writing","External context")
	var reply = s.external.find_child("Reply",true,false)
	reply.text = '{"ops":[{"op":"patch","table":"props","id":"rations","value":{"texture":"moss"}}]}'
	s._receive()
	check(s.pending.is_empty() and not s.request_context.is_empty(),"External scope blocked")
	reply.text = '{"ops":[{"op":"patch","table":"dialogue","id":"hello","value":{"text":"Hello there."}}]}'
	s._receive()
	check(s.pending.has("world") and s.pending.world.dialogue.hello.text=="Hello there.","Approved scope")
	s._discard()
	s.provider.select(0)
	s._mode(0)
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
	check(s.pending.is_empty() and s.db.revision==original,"Reference violation")
	s._file_command(0)
	s._accept()
	s.input.text = FileAccess.get_file_as_string("res://examples/last_relay.txt")
	s._submit()
	check(not s.pending.is_empty(),"Generate from sample English")
	s._accept()
	check(FileAccess.get_file_as_string(path)==FileAccess.get_file_as_string("res://examples/last_relay.json"),"File matches")
	s.free()
	await process_frame
	for suffix in ["",".bak",".grove-tmp"]: DirAccess.remove_absolute(ProjectSettings.globalize_path(path+suffix))
	print("Studio ",checks," checks, ",errors," failures.")
	quit(1 if errors else 0)
