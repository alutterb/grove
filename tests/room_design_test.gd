extends SceneTree

const Model=preload("res://addons/grove/model.gd")
const English=preload("res://addons/grove/english.gd")
const Design=preload("res://addons/grove/room_design.gd")
const Store=preload("res://addons/grove/workspace.gd")
const SCOPE={"table":"props","id":"block"}
const REQUEST="Turn this cube into a medieval tavern with wooden floors, stone walls, a fireplace and a front entrance. Preserve its current position and dimensions."
var checks=0
var failures=0

func check(ok:bool,label:String):
	checks+=1
	if not ok:
		failures+=1
		printerr("FAILED ",label)

func blank()->Dictionary:
	var w=Store.blank()
	w.props.block={"name":"Block","kind":"box","zone":"main","pos":[8,-8],"yaw":45,"elevation":3}
	return w

func edit(w:Dictionary,request:String,scope:Dictionary=SCOPE)->Dictionary:
	var result=Store.apply(w,English.plan(request,w,scope))
	check(result.has("world"),request+" "+str(result.get("error","")))
	return result.get("world",w)

func _init():
	var w=blank()
	for command in ["Resize it to 70 by 10","Turn it into a room with 65 chairs"]:
		var plan=Model.structure_plan({"command":command},w,SCOPE)
		var proposal=Store.apply(w,plan)
		check(proposal.has("world"),command+" "+str(plan.get("error","")))
		if proposal.has("world"):
			check(proposal.world==edit(w,command),"Structure replies and English use the same dimensions and counts")
			if command.begins_with("Resize"):
				check(proposal.world.props.block.box_size[0]==70,"Keep the requested width")
			else:
				check(proposal.world.props.size()==66,"Keep the room and all 65 chairs")
	var resized=edit(w,"Resize it to 12 by 10.\nSet the height of it to 4.")
	check(resized.props.block.get("box_size")==[12.0,4.0,10.0],"Box can be resized in three dimensions")
	resized.props.block.texture="wood"
	var room=edit(resized,REQUEST)
	if room.props.block.has("level"):
		var base=room.props.block
		check(base.name=="Medieval Tavern" and base.level.width==12 and base.level.depth==10 and base.level.rise==4,"Room footprint and identity")
		check(base.pos==[8,-8] and base.yaw==45 and base.elevation==3 and base.zone=="main","Keep placement")
		check(not base.has("texture") and not base.has("box_size"),"Clear box fields")
		check(base.level.floor_finish=="wood" and base.level.wall_finish=="stone" and base.level.doors==["front"],"Surface and entrance choices")
		check(room.props.has("block_fireplace"),"Explicit named item")
		var updated=edit(room,"Set the floor finish of it to marble.\nSet the wall finish of it to brick.\nSet the height of it to 5.")
		check(updated.props.block.level.floor_finish=="marble" and updated.props.block.level.wall_finish=="brick" and updated.props.block.level.rise==5,"Edit room surfaces and height")
		check(updated.props.block_fireplace==room.props.block_fireplace,"Refinishing leaves interior props intact")
	var split=edit(resized,REQUEST.replace(". Preserve",".\nPreserve"))
	check(split==room,"Sentence splitting keeps the requested placement")
	var classic=edit(w,"Turn it into a medieval tavern.")
	check(classic.props.size()>8,"Default furnishing")
	_check_children(classic)
	var room2=edit(w,"Turn it into a 12 by 10 lodge room named Inn.")
	check(room2.props.size()==1 and room2.props.block.name=="Inn" and room2.props.block.level.style=="lodge","Empty named room")
	var custom=edit(w,"Transform it into a spectral memory palace named Prism with a table named Signal and two chairs and a photomultiplier named Echo.")
	check(custom.props.size()==5 and custom.props.block.name=="Prism","Custom room theme and object count")
	if custom.props.size()==5:
		check(custom.props.block_box.mesh.design.title.contains("placeholder") and custom.props.block_box.name=="Echo","Explicitly labeled local proxy")
		check(custom.props.block_chair_2.name=="Chair 2","Collision-free human names")
		var painted=edit(custom,"Color Signal red.")
		check(painted.props.block_table.color=="#cd4135","Independently paint an assembly")
		check(painted.props.block_chair==custom.props.block_chair and painted.props.block==custom.props.block,"Do not alter siblings or parent")
		var child={"table":"props","id":"block_chair_2"}
		var swapped=edit(painted,"Turn it into a red desk.",child)
		check(swapped.props.block_chair_2.mesh.design.title=="Desk" and swapped.props.block_chair_2.color=="#cd4135" and swapped.props.block_chair_2.pos==painted.props.block_chair_2.pos,"Furniture swap retains ID and position")
		var ordinary=edit(swapped,"Make it a crate.",child)
		check(not ordinary.props.block_chair_2.has("mesh") and ordinary.props.block_chair_2.kind=="crate" and ordinary.props.block_chair_2.room_id=="block","Ordinary prop swap clears assembly and keeps room")
		var detached=edit(painted,"Detach it from its room.",child)
		check(not detached.props.block_chair_2.has("room_id"),"Detach selected item")
	for request in ["Make it a furnished workshop.","Make it a furnished library.","Make it a furnished bedroom.","Turn this cube into an orbital research lab named Horizon with two machines and a desk.","Transform it into an art classroom with a table named Drafting Station and four chairs.","Turn this cube into a medieval tavern with tables, chairs and a fireplace."]:
		var built=edit(w,request)
		check(built.props.size()>3,request+" uses actual furniture")
		_check_children(built)
		if "four chairs" in request and built.props.has("block_table"):
			var top=built.props.block_table.pos
			for id in built.props:
				if not "chair" in id:continue
				var chair=built.props[id]
				var direction=Vector2(top[0]-chair.pos[0],top[1]-chair.pos[1])
				check(direction.length()<1.6 and direction.normalized().dot(Vector2.DOWN.rotated(-deg_to_rad(chair.yaw)))>.99,"Chairs face their table")
	var small=edit(w,"Resize it to 4 by 4.\nTurn it into a furnished room.")
	check(small.props.size()>1 and small.props.block.level.width==4 and small.props.block.level.rise>=2.6,"Compact room adapts to footprint")
	var tiny=edit(w,"Resize it to 2 by 3.")
	var command="Turn it into a furnished tavern"
	var furnished=edit(tiny,command)
	check(furnished.props.block.level.width==4 and furnished.props.block.level.depth==4,"Omitted dimensions use the minimum footprint")
	check(furnished.props.size()>1 and furnished.props.size()<classic.props.size(),"Skip preset furniture that cannot fit")
	var nested=edit(w,"Turn it into a room with a box.")
	if nested.props.has("block_box"):
		var scope={"table":"props","id":"block_box"}
		check(not Design.eligible(nested.props.block_box),"No accidental nesting")
		var independent=edit(nested,"Detach it from its room.\nMake it a studio room.",scope)
		check(independent.props.block_box.kind=="level","Detach before conversion")
	_check_planner(w)
	print("Room design · %d checks, %d failures"%[checks,failures])
	quit(int(failures>0))

func _check_children(w:Dictionary):
	var p=w.props.block
	if not p.has("level"):return
	var occupied=Design._blocked(p.level)
	for id in w.props:
		if id=="block":continue
		var item=w.props[id]
		check(item.get("room_id")=="block" and item.elevation==p.elevation and item.zone==p.zone,id+" room and floor")
		var local=(Vector2(item.pos[0],item.pos[1])-Vector2(p.pos[0],p.pos[1])).rotated(deg_to_rad(p.yaw))
		var angle=deg_to_rad(item.yaw-p.yaw)
		var size=Design._size(item)
		var span=Vector2.from_angle(angle).abs()*size.x+Vector2.from_angle(angle+PI/2).abs()*size.z
		var bounds=Rect2(local-span*.5,span)
		check(Rect2(-5.82,-4.82,11.64,9.64).encloses(bounds),id+" within walls")
		check(occupied.all(func(other):return not bounds.intersects(other)),id+" clear of items and doors")
		occupied.append(bounds)

func _check_planner(w:Dictionary):
	var design={"type":"Deep Space Relay","items":[{"kind":"box","name":"Radio","pos":[1,-2],"yaw":75,"size":[1.2,.8,1.1]},{"kind":"table"}]}
	var first=Design.plan(w,SCOPE,design)
	check(first==Design.plan(w,SCOPE,design) and w==blank(),"Pure deterministic creation")
	var result=Store.apply(w,first)
	check(result.has("world"),str(result.get("error","Explicit model data")))
	if result.has("world"):
		var radio=result.world.props.block_box
		var expected=Vector2(8,-8)+Vector2(1,-2).rotated(-PI/4)
		check(Vector2(radio.pos[0],radio.pos[1]).is_equal_approx(expected) and radio.yaw==120,"Relative position and yaw")
		check(Store.verify(Store.parse(JSON.stringify(result.world))).has("world"),"Serialization round trip")
	check(Design.plan(w,SCOPE,{"items":[null]}).has("error"),"Each furnishing needs a record")
	for invalid in [{"type":false},{"width":3},{"doors":["front","front"]},{"items":[{"kind":"box","room_id":"victim"}]},{"items":[{"kind":"box","pos":[7,2]}]},{"items":[{"kind":"table","pos":[0,4]}]},{"items":[{"kind":"box","pos":[0,0]},{"kind":"box","pos":[0,0]}]}]:
		check(Design.plan(w,SCOPE,invalid).has("ops"),"Keep layout "+str(invalid))
	for command in ["Turn it into a sphere","Make it a bit smaller","Make it a wooden chair","Make it say \"the room\"","Turn it into a vase"]:
		check(not Design.wants(command),"Leave unrelated edits alone: "+command)
