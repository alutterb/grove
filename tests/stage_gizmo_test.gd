extends SceneTree
## godot --headless --fixed-fps 60 --script tests/stage_gizmo_test.gd
const Stage=preload("res://addons/grove/stage.gd")
const Store=preload("res://addons/grove/workspace.gd")
var checks=0
var failures=0
var stage=Stage.new()
var world=Store.blank()
var edits=[]

func check(ok:bool,label:String):
	checks+=1
	if not ok:
		failures+=1
		push_error(label)

func _init():
	run.call_deferred()

func show_object(id:String):
	stage.render(world,"main",{"table":"props","id":id})
	stage.frame_selected()

func button(at:Vector2,pressed:bool,shift=false,ctrl=false,index=MOUSE_BUTTON_LEFT):
	var event=InputEventMouseButton.new()
	event.button_index=index
	event.pressed=pressed
	event.button_mask=(MOUSE_BUTTON_MASK_LEFT if index==MOUSE_BUTTON_LEFT else MOUSE_BUTTON_MASK_MIDDLE) if pressed else 0
	event.position=at+stage.position
	event.global_position=event.position
	event.shift_pressed=shift
	event.ctrl_pressed=ctrl
	root.push_input(event,true)

func move(start:Vector2,finish:Vector2,shift=false,ctrl=false,mask=MOUSE_BUTTON_MASK_LEFT):
	var event=InputEventMouseMotion.new()
	event.button_mask=mask
	event.position=finish+stage.position
	event.global_position=event.position
	event.relative=finish-start
	event.shift_pressed=shift
	event.ctrl_pressed=ctrl
	root.push_input(event,true)

func drag(start:Vector2,delta:Vector2,shift=false,ctrl=false):
	button(start,true,shift,ctrl)
	move(start,start+delta,shift,ctrl)
	button(start+delta,false,shift,ctrl)

func center(id:String)->Vector2:
	return stage.camera.unproject_position(stage.handles["props."+id].box.get_center())*stage.size/Vector2(stage.vp.size)

func handle(tool:String)->Vector2:
	return stage.gizmo.buttons.get(tool,Rect2()).get_center()

func test_motion():
	var start=center("seed")
	var delta=Vector2(64,28)
	var pivot=stage.pivot
	drag(start,delta,true)
	check(stage.pivot!=pivot and not edits,"Shift pans in a read-only stage")
	stage.editing_enabled=true
	stage.cutaway_enabled=true
	show_object("seed")
	check(stage.gizmo.buttons.size()==5,"Plain cubes have five independent handles")
	start=center("seed")
	var yaw=stage.yaw
	drag(start,delta)
	check(stage.yaw!=yaw and not edits,"Plain left drag orbits")
	pivot=stage.pivot
	drag(Vector2(12,64),delta,true)
	check(stage.pivot!=pivot and not edits,"Shift on empty canvas pans")
	pivot=stage.pivot
	button(start,true,false,false,MOUSE_BUTTON_MIDDLE)
	move(start,start+delta,false,false,MOUSE_BUTTON_MASK_MIDDLE)
	button(start+delta,false,false,false,MOUSE_BUTTON_MIDDLE)
	check(stage.pivot!=pivot and not edits,"Middle drag always pans")
	stage.yaw=0
	show_object("seed")
	start=center("seed")
	pivot=stage.pivot
	var node=stage.handles["props.seed"].node
	var before=node.transform
	button(start,true,true)
	move(start,start+delta,true)
	check(node.transform!=before and not edits and stage.pivot==pivot,"Live move leaves camera stationary and defers commit")
	check(world.props.seed.pos==[0,0],"Preview preserves document")
	button(start+delta,false,true)
	check(edits.size()==1 and edits[0].table=="props" and edits[0].id=="seed" and edits[0].patch.pos[0]>0,"Release requests one move")
	check(node.transform==before and not stage.gizmo.active,"No stale preview if request is rejected")
	edits.clear()
	drag(start,Vector2.ZERO,true)
	check(not edits,"Shift-click without travel makes no edit")
	button(start,true,true)
	move(start,start+delta,true)
	var esc=InputEventKey.new()
	esc.keycode=KEY_ESCAPE
	esc.pressed=true
	root.push_input(esc,true)
	move(start+delta,start+delta*2,true)
	button(start+delta*2,false,true)
	check(not edits and not stage.gizmo.active and node.transform==before and stage.pivot==pivot,"Escape cancels while pressed")
	drag(start,Vector2(-start.x-4,5),true)
	check(not edits and not stage.gizmo.active and node.transform==before,"Release outside stage cancels")
	button(start,true,true)
	move(start,start+delta,true)
	stage.editing_enabled=false
	button(start+delta,false,true)
	check(not edits and not stage.gizmo.active and node.transform==before,"Locking editor cancels preview")
	stage.editing_enabled=true
	stage.plan_view=true
	stage.radius=10
	stage._pose()
	start=center("seed")
	drag(start,Vector2(stage.size.y*0.1,-stage.size.y*0.2),true,true)
	check(edits.size()==1 and edits[0].patch.pos==[1.0,-2.0],"Plan-view drag maps screen to snapped X/Z")
	edits.clear()
	stage.plan_view=false
	# With an eye-level camera a horizontal ray does not intersect the floor.
	stage.pitch=0
	stage._pose()
	drag(center("seed"),Vector2(52,-22),true)
	check(edits.size()==1 and edits[0].patch.pos[0]>0 and edits[0].patch.pos[1]<0,"Eye-level drag remains finite")
	edits.clear()
	stage.pitch=0.6
	stage.radius=8
	stage._pose()
	start=center("seed")+Vector2(9,6)
	var grabbed=stage._hit(start)
	var expected=stage.camera.unproject_position(grabbed.point+Vector3(0.9,0,1.3))
	drag(start,expected-start,true)
	check(edits.size()==1 and is_equal_approx(edits[0].patch.pos[0],0.9) and is_equal_approx(edits[0].patch.pos[1],1.3),"Ray preserves an off-center grab point")
	edits.clear()
	button(start,true,true)
	move(start,start+delta,true)
	stage.home()
	button(start+delta,false,true)
	check(not edits and node.transform==before and not stage.gizmo.active,"Camera reset cancels the gesture")
	show_object("seed")

func test_handles():
	var delta=Vector2(64,0)
	drag(handle("Turn"),delta,false,true)
	check(edits.size()==1 and edits[0].patch=={"yaw":60.0},"Ctrl rounds turn to 15°")
	edits.clear()
	drag(handle("Lift"),Vector2(0,54))
	check(edits.size()==1 and edits[0].patch.elevation<0,"Vertical lift changes elevation")
	edits.clear()
	for axis in 3:
		var key=["Width","Height","Depth"][axis]
		drag(handle(key),Vector2(0,54) if axis==1 else delta)
		var next=[1,1,1]
		if edits and edits[0].patch.has("box_size"):
			next=edits[0].patch.box_size.duplicate()
		check(next[axis]!=1,key+" has its own patch")
		next[axis]=1
		check(next==[1,1,1],key+" preserves other axes")
		edits.clear()
	drag(handle("Lift"),Vector2(0,-60))
	check(edits.size()==1 and edits[0].patch.elevation>0,"Drag upwards to raise")
	edits.clear()
	world.props.seed.box_size=[4,1,0.5]
	world.props.seed.yaw=45
	show_object("seed")
	stage.plan_view=true
	stage._pose()
	var empty=stage.camera.unproject_position(Vector3(1,0,1))
	check(not stage._hit(empty),"Rotated box does not capture the empty corner of its axis-aligned bounds")
	var node=stage.handles["props.seed"].node
	var start=handle("Width")
	button(start,true)
	move(start,start+delta)
	check(node.scale.x>1 and is_equal_approx(node.scale.z,1) and world.props.seed.box_size==[4,1,0.5],"Preview resizes the local axis only")
	button(start+delta,false)
	check(edits.size()==1 and edits[0].patch.box_size[0]>4 and edits[0].patch.box_size[2]==0.5,"Resizing starts at the stored dimensions")
	edits.clear()
	stage.plan_view=false
	world.props.seed.erase("box_size")
	world.props.seed.kind="crate"
	show_object("seed")
	check(stage.gizmo.buttons.has("Scale") and not stage.gizmo.buttons.has("Width"),"Kit props use uniform dimensions")
	drag(handle("Scale"),delta)
	check(edits.size()==1 and is_equal_approx(edits[0].patch.scale,1.64),"Uniform scale on an ordinary prop")
	edits.clear()
	world.props.seed.scale=0
	show_object("seed")
	check(stage.handles["props.seed"].node.scale.is_equal_approx(Vector3.ONE),"Preview shows a zero scale at full size")
	drag(handle("Scale"),Vector2(-64,0))
	check(edits.size()==1 and is_equal_approx(edits[0].patch.scale,0.15),"A drag keeps scale at or above the minimum")
	edits.clear()
	world.props.seed.erase("scale")

func room_bounds()->Rect2:
	var entry=stage.handles["props.seed"]
	var bounds=Rect2(0.5,0.5,0,0)
	for i in 8:
		var corner=entry.node.transform*entry.local.get_endpoint(i)
		bounds=bounds.expand(stage.camera.unproject_position(corner)/Vector2(stage.vp.size))
	return bounds

func test_group():
	world.props.seed={"kind":"level","name":"Gallery","pos":[0,0],"zone":"main","elevation":0,
		"level":{"shape":"room","width":10,"depth":8,"rise":4,"doors":["left"]}}
	world.props.display={"kind":"box","name":"Display","pos":[2,0],"zone":"main","room_id":"seed","yaw":25,"elevation":0}
	show_object("seed")
	var node=stage.handles["props.display"].node
	var before=node.transform
	var frame=room_bounds()
	check(frame.position.y>0.15 and frame.end.y<0.85 and frame.size.y>0.67,"Center the room with vertical breathing room")
	check(not stage.ring.visible and stage.gizmo.visible,"Room selection leaves the floor unobstructed")
	check(stage.gizmo.faces.any(func(pair):return not pair[0].visible),"Near walls cut away")
	stage.editing_enabled=false
	check(not stage.gizmo.buttons and stage.gizmo.faces.any(func(pair):return not pair[0].visible),"Cutaway persists in proposal preview without handles")
	stage.editing_enabled=true
	var start=handle("Width")
	var finish=start+Vector2(68,0)
	button(start,true)
	move(start,finish)
	check(node.position.x>2 and node.scale.is_equal_approx(Vector3.ONE),"Room preview adjusts spacing without stretching contents")
	button(finish,false)
	check(edits.size()==1 and edits[0].patch.level.width>10 and edits[0].patch.level.doors==["left"],"Room dimension patch preserves other details")
	check(world.props.seed.level.width==10 and node.transform==before,"Room and contents restored after preview")
	edits.clear()
	start=handle("Turn")
	button(start,true)
	move(start,start+Vector2(90,0))
	check(node.position.is_equal_approx(Vector3(0,0,-2)),"Contents rotate around room origin")
	stage.cancel_transform()
	button(start+Vector2(90,0),false)
	check(node.transform==before and not edits,"Room cancellation restores children")
	drag(center("display"),Vector2.ZERO)
	check(stage.ring.visible,"Selecting an item restores its own selection ring")
	check(stage.selected=="props.display" and stage.gizmo.faces.any(func(pair):return not pair[0].visible),"Contents selectable through cutaway")
	show_object("seed")
	drag(center("display"),Vector2(44,19),true)
	check(edits.size()==1 and edits[0].id=="display" and stage.selected=="props.display","Shift-drag selects an individual child")
	edits.clear()

func test_actor():
	world.actors.guide={"name":"Guide","zone":"main","pos":[-8,0]}
	stage.render(world,"main",{"table":"actors","id":"guide"})
	stage.frame_selected()
	check(not stage.gizmo.buttons,"Actors do not expose prop controls")
	drag(stage.size/2,Vector2(40,0),true)
	check(edits.size()==1 and edits[0].table=="actors" and edits[0].patch.keys()==["pos"],"An actor can be repositioned with its own ID")

func test_room_framing():
	world.props.seed.level.width=48
	world.props.seed.yaw=32
	stage.yaw=0.2
	for plan in [false,true]:
		stage.plan_view=plan
		show_object("seed")
		var frame=room_bounds()
		check(Rect2(0.11,0.14,0.78,0.72).encloses(frame),"Wide rotated room fits in "+("plan" if plan else "perspective"))

func run():
	root.size=Vector2i(960,640)
	root.add_child(stage)
	stage.position=Vector2(35,42)
	stage.size=Vector2(850,530)
	stage.transform_requested.connect(func(table,id,patch):edits.append({"table":table,"id":id,"patch":patch}))
	stage.picked.connect(func(table,id):
		stage.render(world,"main",{"table":table,"id":id}))
	world.props.seed={"kind":"box","name":"Seed","zone":"main","pos":[0,0]}
	await process_frame
	show_object("seed")
	await process_frame
	test_motion()
	test_handles()
	test_group()
	test_actor()
	test_room_framing()
	await process_frame
	stage.reset_scene()
	stage.queue_free()
	await process_frame
	print("Stage transforms · %d checks, %d failures"%[checks,failures])
	quit(int(failures>0))
