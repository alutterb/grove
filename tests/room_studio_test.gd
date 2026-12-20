extends SceneTree
## Exercise the actual authoring UI, pointer routing and disk history together.
const Studio=preload("res://addons/grove/studio.gd")
const Store=Studio.Store
const Group=Store.RoomGroup
const ASK="Turn this cube into an art classroom with a table and four chairs."
var checks=0
var failures=0
var capture=""
var s=Studio.new()
var stage=s.stage

func _init():run.call_deferred()

func check(ok:bool,label:String)->bool:
	checks+=1
	if not ok:
		failures+=1
		push_error(label)
	return ok

func clean(path:String):
	for sub in DirAccess.get_directories_at(path):clean(path.path_join(sub))
	for file in DirAccess.get_files_at(path):DirAccess.remove_absolute(path.path_join(file))
	DirAccess.remove_absolute(path)

func hold(label:String):
	for i in 4:await process_frame
	if capture:
		await RenderingServer.frame_post_draw
		check(root.get_texture().get_image().save_png(capture.path_join(label+".png"))==OK,"Capture "+label)

func button(at:Vector2,down:bool,shift:bool):
	var m=InputEventMouseButton.new()
	m.button_index=MOUSE_BUTTON_LEFT
	m.pressed=down
	m.position=at+stage.global_position
	m.global_position=m.position
	m.button_mask=MOUSE_BUTTON_MASK_LEFT if down else 0
	m.shift_pressed=shift
	root.push_input(m,true)

func drag(at:Vector2,delta:Vector2,shift:bool=true):
	button(at,true,shift)
	var m=InputEventMouseMotion.new()
	m.position=at+delta+stage.global_position
	m.global_position=m.position
	m.relative=delta
	m.button_mask=MOUSE_BUTTON_MASK_LEFT
	m.shift_pressed=shift
	root.push_input(m,true)
	button(at+delta,false,shift)

func center(id:String)->Vector2:
	return stage.camera.unproject_position(stage.handles["props."+id].box.get_center())*stage.size/Vector2(stage.vp.size)

func ask(text:String)->bool:
	s.input.text=text
	s.submit_btn.pressed.emit()
	return check(s.pending.has("world"),text+" / "+s.info.get_parsed_text().left(240))

func run():
	var args=OS.get_cmdline_user_args()
	if "--capture" in args:capture=args[args.find("--capture")+1]
	var folder="user://room-studio-%s-%s"%[OS.get_process_id(),Time.get_ticks_usec()]
	var path=folder.path_join("game.json")
	var original=FileAccess.get_sha256(Store.WORLD)
	if check(DirAccess.make_dir_absolute(folder)==OK and not Store.export_world(Store.blank(),path),"Disposable project"):
		s.db=Store.new(path)
		root.add_child(s)
		s.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		await exercise()
		s.free()
		Studio.Finish._cache.clear()
		Studio.Finish._pixels=0
		for i in 4:await process_frame
		clean(folder)
	check(original==FileAccess.get_sha256(Store.WORLD),"No writes to source world")
	print("Room Studio · %d checks, %d failures"%[checks,failures])
	quit(int(failures>0))

func exercise():
	for i in 4:await process_frame
	s._placeholder()
	if not check(s.focus.get("id")=="object_1" and stage.editing_enabled,"New cube selected"):return
	await hold("cube")
	var id=s.focus.id
	var lift=stage.gizmo.buttons.Lift
	check(lift.position.x>8 and lift.end.x<center(id).x and not lift.intersects(stage.gizmo.buttons.Height),"Vertical handles sit beside the box")
	var original=s.db.world.props[id].pos.duplicate()
	var old_yaw=stage.yaw
	var pivot=stage.pivot
	var n=s.db.history.size()
	drag(center(id),Vector2(46,16))
	var moved=s.db.world.props[id].pos.duplicate()
	check(moved!=original and stage.yaw==old_yaw and stage.pivot==pivot,"Shift drag moves the cube, camera held")
	check(s.db.history.size()==n+1,"One revision per drag")
	s._history(true)
	check(s.db.world.props[id].pos==original,"Undo move")
	s._history(false)
	check(s.db.world.props[id].pos==moved,"Redo move")
	var saved=s.db.revision
	if not ask(ASK):return
	check(s.focus.id==id and Group.is_room(s.pending.world.props[id]),"Preview keeps original ID")
	check(not stage.editing_enabled,"No pointer writes during preview")
	check(s.db.revision==saved and s.db.world.props.size()==1,"Preview is reversible")
	var preview=s.info.get_parsed_text()
	check(preview.begins_with("Turn Object 1 into room Art Classroom") and "12 × 10 m" in preview and "Chair 4" in preview,"Plain room review names the room, size and contents")
	check("Show JSON" in preview and "mesh" not in preview and "start over" in preview,"Fold details and explain saves")
	s._follow({"toggle_json":0})
	check("Hide JSON" in s.info.get_parsed_text() and "mesh" in s.info.get_parsed_text(),"Expand raw room records")
	s._follow({"toggle_json":0})
	check(s.info.get_parsed_text()==preview and s.db.revision==saved,"Folding does not change the proposal")
	await hold("preview")
	s._discard()
	check(stage.editing_enabled and stage.pivot==pivot and s.db.world.props.size()==1,"Discard restores cube, camera and controls")
	if not ask(ASK):return
	s.apply_btn.pressed.emit()
	check("Saved · Room Art Classroom" in s.note.text and s.db.revision.left(8) not in s.note.text and s.db.revision in s.note.tooltip_text,"Saved room name and revision tooltip")
	var members=Group.members(s.db.world,id)
	if not check(members.size()==5,"Five independently identified props, got "+str(members)):return
	check(s.db.world.props[id].pos==moved,"Conversion retains cursor placement")
	for key in members:
		check(s.row_index["props."+key].get_parent()==s.row_index["props."+id],"Nested "+key)
		check(stage.handles.has("props."+key),"Scene node "+key)
	await hold("room")
	s._history(true)
	check(s.db.world.props.size()==1 and s.db.world.props[id].kind=="box","Single undo for entire conversion")
	check("Undid · Room Art Classroom" in s.note.text and s.db.revision in s.note.tooltip_text,"Name the undone room")
	s._history(false)
	check("Redid · Room Art Classroom" in s.note.text,"Name the redone room")
	check(Group.members(s.db.world,id)==members,"Same IDs after redo")
	var item=""
	for key in members:
		if "chair" in key and stage._hit(center(key)).get("tag")=="props."+key:
			item=key
			break
	if not check(item!="","Unobstructed pointer target"):return
	var pixel=center(item)
	button(pixel,true,false)
	button(pixel,false,false)
	if not check(s.focus.id==item,"Click selects a specific child"):return
	var previous=s.db.world.duplicate(true)
	drag(pixel,Vector2(14,5))
	check(s.db.world.props[item].pos!=previous.props[item].pos,"Drag a child")
	if not ask("Color it red."):return
	check("Color" in s.info.get_parsed_text() and "#cd4135" in s.info.get_parsed_text(),"Keep a simple color diff visible")
	s._accept()
	await hold("child")
	check(s.db.world.props[item].get("color")!=previous.props[item].get("color"),"Natural language changes selected color")
	for key in previous.props:
		if key!=item:check(s.db.world.props[key]==previous.props[key],"Untouched "+key)
	s._select("props",id)
	var before=s.db.world.duplicate(true)
	var handle=stage.gizmo.buttons.Turn.get_center()
	drag(handle,Vector2(30,0),false)
	check(s.db.world.props[id].yaw==30,"Rotate room")
	for key in members:
		check(s.db.world.props[key].yaw==before.props[key].yaw+30,"Child follows parent "+key)
	s._history(true)
	check(s.db.world==before,"Undo parent gesture and all children")
	var persisted=Store.read_world(s.db.path)
	if not check(persisted.has("world"),"Reopen from disk"):return
	for key in members:
		check(persisted.world.props[key].room_id==id,"Persisted "+key)
	s._select("props",item)
	if not ask("Detach it from its room."):return
	s._accept()
	check(not s.db.world.props[item].has("room_id") and s.row_index["props."+item].get_parent()!=s.row_index["props."+id],"Detach returns to root")
	s._history(true)
	check(s.db.world.props[item].room_id==id,"Undo detach")
	s._placeholder()
	var second=s.focus.id
	var added=s.db.world.props[second]
	check(absf(added.pos[0]-moved[0])>6.5 or absf(added.pos[1]-moved[1])>5.5,"The entire new box clears the first room")
	var shifted=s.db.world.duplicate(true)
	shifted.props[second].pos=moved
	s._preview(shifted)
	check("Object 2 overlaps room Art Classroom" in s.info.get_parsed_text(),"Warn before moving a box into a room")
	s._discard()
	s._prepare_external("Turn this cube into a research lab.","structures")
	s.external.find_child("Reply",true,false).text=JSON.stringify({"room":{"type":"lab","items":[{"kind":"desk"},{"kind":"box","name":"Mast","size":[1,6,1]},{"kind":"chair"}]}})
	s.focus={"table":"props","id":id}
	s._receive()
	check(not s.pending and not s.request_context.is_empty(),"Reject stale model response")
	s.focus={"table":"props","id":second}
	s._receive()
	if check(s.pending.has("world"),"External response compiled "+s.note.text):
		check(Group.members(s.pending.world,second).size()==2 and Group.members(s.pending.world,id)==members,"Distinct second room")
		check("Mast" in s.info.get_parsed_text() and "taller than the room" in s.info.get_parsed_text(),"Review names the skipped prop and cause")
		check("overlaps room Art Classroom" in s.info.get_parsed_text(),"Warn before applying overlapping rooms")
		s._discard()
	if ask("Resize it to 2.44 by 1.56 by 1."):
		s._accept()
		var detail=s.info.get_parsed_text()
		check("Box size (W × H × D)" in detail and "2.44 × 1.56 × 1.00 m" in detail,"Label and round box dimensions")
		check("X %.2f m   Z %.2f m"%s.db.world.props[second].pos in detail,"Round position and label axes")
	s.row_index["props."+item].select(0)
	await process_frame
	check(s.focus.id==item and stage.pivot.is_equal_approx(stage.handles["props."+item].box.get_center()),"Tree selection frames the furnishing")
