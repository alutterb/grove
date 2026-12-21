extends SceneTree
const Store=preload("res://addons/grove/workspace.gd")
const Lens=preload("res://addons/grove/page_lens.gd")
const Focus=preload("res://addons/grove/focus_plan.gd")
const Graph=Store.Graph
const Group=Store.RoomGroup
var checks=0
var failures=0

func check(ok:bool,label:String)->bool:
	checks+=1
	if not ok:
		failures+=1
		push_error(label)
	return ok

func near(pos:Array,x:float,z:float)->bool:
	return is_equal_approx(pos[0],x) and is_equal_approx(pos[1],z)

func change(w:Dictionary,id:String,patch:Dictionary)->Dictionary:
	return Store.apply(w,{"ops":[{"op":"patch","table":"props","id":id,"value":patch}]})

func clean(path:String):
	for sub in DirAccess.get_directories_at(path):clean(path.path_join(sub))
	for file in DirAccess.get_files_at(path):DirAccess.remove_absolute(path.path_join(file))
	DirAccess.remove_absolute(path)

func _init():
	var w=Store.blank()
	w.zones.annex={"name":"Annex","style":"empty"}
	w.props.shell={"name":"Signal Room","kind":"level","zone":"main","pos":[3,6],"elevation":2,
		"yaw":90,"level":{"shape":"room","width":10,"depth":8,"rise":4}}
	w.props.lens={"name":"Lens","kind":"sphere","zone":"main","pos":[3,4],"yaw":45,"elevation":3.5,"room_id":"shell"}
	w.props.panel={"name":"Panel","kind":"box","zone":"main","pos":[4,6],"elevation":2,"box_size":[1,2,0.5],"room_id":"shell"}
	w.props.loose={"name":"Loose","kind":"box","pos":[3,7],"zone":"main"}
	var original=w.duplicate(true)
	check(not Store.verify(w).has("error"),"Group accepted")
	check(Graph.references(w,"props","shell").size()==2,"Indexed membership")
	check(Group.children(w,"shell",{"name":"A"}).is_empty(),"Renaming does not transform contents")
	var spoken=Store.apply(w,preload("res://addons/grove/english.gd").plan("Move props.shell to (10,9).",w))
	check(spoken.has("world") and near(spoken.world.props.lens.pos,10,7),"Moving a room in English carries its contents")
	var rotated=change(w,"shell",{"pos":[10,9],"yaw":180,"elevation":4,"zone":"annex"})
	if check(rotated.has("world"),str(rotated.get("error","Grouped transform"))):
		var a=rotated.world.props
		check(Vector2(a.lens.pos[0],a.lens.pos[1]).is_equal_approx(Vector2(8,9)),"Local-space orbit")
		check(a.lens.yaw==135 and a.lens.elevation==5.5,"Preserve facing and lift offset")
		check(a.lens.zone=="annex" and a.panel.zone=="annex","Room members follow zone")
		check(a.loose==w.props.loose,"Unrelated overlapping object untouched")
		var restored=change(rotated.world,"shell",w.props.shell)
		if check(restored.has("world"),"Return to origin"):
			check(near(restored.world.props.lens.pos,3,4),"Inverse rotation")
	var resized=change(w,"shell",{"level":w.props.shell.level.merged({"width":20},true)})
	if check(resized.has("world"),"Resize"):
		check(near(resized.world.props.lens.pos,3,2),"Resize center spacing in room coordinates")
		check(resized.world.props.panel.box_size==[1,2,0.5],"Retain child dimensions")
	var edited=change(w,"panel",{"pos":[2,7],"color":"#113399"})
	if check(edited.has("world"),"Independent child"):
		var grouped=change(edited.world,"shell",{"pos":[4,8]})
		check(near(grouped.world.props.panel.pos,3,9) and grouped.world.props.panel.color=="#113399","Honor new relative placement")
		check(edited.world.props.lens==w.props.lens and edited.world.props.shell==w.props.shell,"Siblings and owner stable")
	var released=change(w,"panel",{"room_id":null})
	check(not released.world.props.panel.has("room_id"),"Detach")
	check(near(change(released.world,"shell",{"pos":[4,8]}).world.props.panel.pos,4,6),"Detached object stays put")
	var deleted=Store.apply(w,{"ops":[{"op":"remove","table":"props","id":"shell"}]})
	check(deleted.has("world") and deleted.world.props.size()==3 and not deleted.world.props.lens.has("room_id"),"Preserve contents on shell removal")
	var spoken_delete=Store.apply(w,preload("res://addons/grove/english.gd").plan("Delete props.shell\nCreate a room named Shell in Main at (20,20)\nMove props.shell to (22,20)",w))
	check(spoken_delete.has("world") and spoken_delete.world.props.lens.pos==w.props.lens.pos and not spoken_delete.world.props.lens.has("room_id"),"A reused room name does not adopt or move old furniture · "+str(spoken_delete.get("error","")))
	var changed=change(w,"panel",{"kind":"lantern"})
	check(changed.has("world") and changed.world.props.panel.has("box_size"),"Keep previously written geometry")
	for patch in [{"room_id":123},{"room_id":"missing"},{"room_id":"panel"},{"room_id":"loose"},{"zone":"annex"},
			{"box_size":[0,1,2]},{"box_size":[1,13,2]},{"box_size":[1,2]},{"box_size":[1,2,"a"]},{"solid":false}]:
		check(change(w,"panel",patch).has("world"),"Keep child edit "+str(patch))
	for patch in [{"pos":[]},{"pos":[1,"oops"]},{"yaw":[]},{"yaw":NAN},{"elevation":{}},{"level":true},{"level":{"shape":"room","width":0}},{"room_id":"shell"},{"pos":[44,44]}]:
		check(change(w,"shell",patch).has("world"),"Keep owner edit "+str(patch))
	check(w==original,"No proposed or rejected edits mutate input")
	var folder="user://room-group-%s-%s"%[OS.get_process_id(),Time.get_ticks_usec()]
	if check(DirAccess.make_dir_absolute(folder)==OK,"Create disposable project"):
		pages(w,folder.path_join("game.json"))
		clean(folder)
	print("Room groups · %d checks, %d failures"%[checks,failures])
	quit(int(failures>0))

func pages(w:Dictionary,path:String):
	w.partition={"size":8}
	w.props.lens.pos=[3,8.5]
	if not check(not Store.export_world(w,path),"Save partitioned group"):return
	var db=Store.new(path)
	if not check(not db.open(),"Reopen"):return
	var moved=change(db.world,"shell",{"pos":[-12,3]})
	if not check(moved.has("world") and not db.commit(moved.world,db.revision),"Save across cells"):return
	var lens=Lens.new()
	if not check(not lens.open(path,1),"Open index"):return
	var found=lens.fetch("lens")
	check(found.has("record") and near(found.record.pos,-12,5.5) and found.record.room_id=="shell","Member identity survives paging")
	var plan=Focus.english(lens,"panel","Color it red.")
	check(plan.has("edits") and plan.edits.panel.room_id=="shell","Focused child edit preserves owner")
	check(Focus.propose(lens,"shell",{"ops":[{"table":"props","id":"shell","op":"patch","value":{"pos":[1,1]}}]}).has("error"),"Prevent partial group movement")
	lens.close()
	check(not db.travel(true) and near(db.world.props.lens.pos,3,8.5),"Undo across cells")
	check(not db.travel(false) and near(db.world.props.lens.pos,-12,5.5),"Redo across cells")
