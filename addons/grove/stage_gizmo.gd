@tool
extends Control
## The overlay owns a temporary node transform. Only the release requests a
## record patch, so cancellation and rejected edits never touch the document.
const Groups=preload("res://addons/grove/room_group.gd")
const Terrain=preload("res://runtime/terrain.gd")
const COLORS={"Lift":Color("85edc9"),"Turn":Color("ffd089"),"Width":Color("ff9f93"),
	"Depth":Color("99ccff"),"Height":Color("a9e280"),"Scale":Color("d1b7ff")}
const AXES={"Width":0,"Height":1,"Depth":2}
const NORMALS={"front":Vector3.BACK,"back":Vector3.FORWARD,"left":Vector3.LEFT,"right":Vector3.RIGHT}

var stage
var buttons={}
var hovered=""
var faces=[]
var active={}
var patch={}
var originals={}

func _ready():
	stage=get_parent()
	mouse_filter=MOUSE_FILTER_IGNORE
	clip_contents=true
	resized.connect(_layout)
	visibility_changed.connect(func():
		if not is_visible_in_tree():cancel())
	set_process_input(false)

func _notification(what):
	if what==NOTIFICATION_WM_WINDOW_FOCUS_OUT and active:
		cancel()

func _input(event):
	if event is InputEventKey and event.pressed and event.keycode==KEY_ESCAPE:
		cancel()
		get_viewport().set_input_as_handled()
	elif event is InputEventMouseButton and event.button_index==MOUSE_BUTTON_LEFT:
		# A captured release outside the canvas must not commit the last
		# in-bounds position or leave a live drag behind.
		if not Rect2(Vector2.ZERO,size).has_point(make_input_local(event).position):
			cancel()

func refresh():
	for item in faces:
		if is_instance_valid(item[0]):item[0].visible=true
	faces.clear()
	_layout()
	if not stage.cutaway_enabled or not stage.selected.begins_with("props."):return
	var id=stage.selected.trim_prefix("props.")
	var room=stage.preview_world.props.get(id,{}).get("room_id",id)
	var entry=stage.handles.get("props."+room)
	if not entry or not entry.shell:return
	for child in entry.node.find_children("*","MeshInstance3D",true,false):
		var side=NORMALS.get(child.get_meta("face",""))
		if side!=null:faces.append([child,entry.node,side])
	update_walls()

func update_walls():
	if stage.handles.get(stage.selected,{}).has("room"):queue_redraw()
	var eye=Vector3(sin(stage.yaw),0,cos(stage.yaw))
	for item in faces:
		if is_instance_valid(item[0]):
			item[0].visible=stage.plan_view or eye.dot(item[1].basis*item[2])<=0.05

func _layout():
	buttons.clear()
	hovered=""
	queue_redraw()
	if not stage:return
	stage.mouse_default_cursor_shape=CURSOR_ARROW
	if not stage.editing_enabled or not stage.handles.has(stage.selected) or not stage.selected.begins_with("props."):return
	var obj=stage.preview_world.props[stage.selected.trim_prefix("props.")]
	var tools=["Lift","Turn"]
	if (obj.kind=="box" and not obj.has("mesh")) or obj.get("level",{}).get("shape")=="room":
		tools.append_array(["Width","Depth","Height"])
	elif not obj.kind in ["level","building"]:tools.append("Scale")
	# Keep these in screen space so plan view, an edge-on axis, or a very
	# small prop never leaves a handle unreachable.
	var vertical_count=2 if tools.has("Height") else 1
	var count=tools.size()-vertical_count
	var width=minf(82.0,floor((size.x-12.0)/count))
	var x=floor((size.x-width*count)*0.5)
	var side=_beside_selection(width,vertical_count)
	for tool in tools:
		if tool in ["Lift","Height"]:
			buttons[tool]=Rect2(side,Vector2(width-2,28))
			side.y+=32
		else:
			buttons[tool]=Rect2(x+1,8,width-2,28)
			x+=width

func _beside_selection(width:float,count:int)->Vector2:
	var bounds:AABB=stage.handles[stage.selected].box
	var low=Vector2.INF
	var high=-low
	for i in 8:
		var corner=bounds.get_endpoint(i)
		if stage.camera.is_position_behind(corner):continue
		var pixel=stage.camera.unproject_position(corner)*size/Vector2(stage.vp.size)
		low=low.min(pixel)
		high=high.max(pixel)
	if low==Vector2.INF:
		low=size*0.5
		high=low
	var x=low.x-width-10
	if x<6 and high.x+width+16<size.x:x=high.x+10
	var y=(low.y+high.y-count*32)*0.5
	var bottom=size.y-count*32+4
	return Vector2(clampf(x,6,size.x-width-6),clampf(y,minf(38,bottom),bottom)).floor()

func _label(rect:Rect2,text:String,tint:Color,highlight:bool=false):
	var panel=StyleBoxFlat.new()
	panel.bg_color=Color("29394a") if highlight else Color("101823ed")
	panel.set_corner_radius_all(5)
	panel.border_color=tint if highlight else Color("435565")
	panel.set_border_width_all(1)
	draw_style_box(panel,rect)
	draw_string(get_theme_default_font(),rect.position+Vector2(0,19),text,HORIZONTAL_ALIGNMENT_CENTER,rect.size.x,13,tint)

func _draw_room(entry:Dictionary):
	# Screen-space brackets stay thin at any zoom. Use the preview transform
	# itself, including temporary scale, to follow all four floor corners.
	var points=PackedVector2Array()
	for side in [Vector2(-1,-1),Vector2(1,-1),Vector2(1,1),Vector2(-1,1)]:
		var local=Vector3(side.x*entry.room.width*0.5,0,side.y*entry.room.depth*0.5)
		var point=entry.node.transform*local
		if stage.camera.is_position_behind(point):return
		points.append(stage.camera.unproject_position(point)*size/Vector2(stage.vp.size))
	for i in 4:
		var a=points[i]
		var left=(points[i-1]-a)
		var right=(points[(i+1)%4]-a)
		var length=minf(18,minf(left.length(),right.length())*0.18)
		var lines=PackedVector2Array([a+left.normalized()*length,a,a+right.normalized()*length])
		draw_polyline(lines,Color("123a40"),5,true)
		draw_polyline(lines,Color("83ffcb"),2.5,true)

func _draw():
	var entry=stage.handles.get(stage.selected,{})
	if stage.cutaway_enabled and entry.has("room"):_draw_room(entry)
	for tool in buttons:
		var rect=buttons[tool]
		var caption=tool
		if rect.size.x>=72:caption+= "  ↕" if tool in ["Height","Lift"] else "  ↔"
		elif rect.size.x<48:caption=tool.left(1)
		_label(rect,caption,COLORS[tool],active.get("tool",hovered)==tool)
	if active and patch:
		var text=""
		match active.tool:
			"Move":text="X %.2f     Z %.2f"%patch.pos
			"Lift":text="Elevation %.2f m"%patch.elevation
			"Turn":text="Yaw %.1f°"%patch.yaw
			"Scale":text="Scale %.2f×"%patch.scale
			_:text="%s %.2f m"%[active.tool,_dimensions(patch)[AXES[active.tool]]*active.obj.get("scale",1)]
		_label(Rect2(size.x*0.5-100,size.y-40,200,28),text,COLORS.get(active.tool,Color("85edc9")))

func _button_at(pixel:Vector2)->String:
	for key in buttons:
		if buttons[key].has_point(pixel):return key
	return ""

func route(event)->bool:
	if event is InputEventMouseMotion:
		if active:
			if not event.button_mask & MOUSE_BUTTON_MASK_LEFT:cancel()
			elif Rect2(Vector2.ZERO,size).has_point(event.position):_preview(event.position,event.ctrl_pressed)
			return true
		var tool=_button_at(event.position)
		if tool!=hovered:
			hovered=tool
			stage.mouse_default_cursor_shape=CURSOR_VSIZE if tool in ["Lift","Height"] else (CURSOR_HSIZE if tool else CURSOR_ARROW)
			queue_redraw()
	elif event is InputEventMouseButton:
		if active:
			if event.button_index==MOUSE_BUTTON_RIGHT and event.pressed:cancel()
			elif event.button_index==MOUSE_BUTTON_LEFT and not event.pressed:
				if not Rect2(Vector2.ZERO,size).has_point(event.position):cancel()
				else:
					_preview(event.position,event.ctrl_pressed)
					var result=patch
					var target=active
					cancel()
					if result:stage.transform_requested.emit(target.table,target.id,result)
			return true
		if event.button_index==MOUSE_BUTTON_LEFT and event.pressed:
			var tool=_button_at(event.position)
			if tool:
				_begin(tool,event.position,stage.selected)
				return true
			if event.shift_pressed:
				var hit=stage._hit(event.position)
				if not hit:return false
				var tag=hit.tag
				if tag!=stage.selected:stage.picked.emit(tag.get_slice(".",0),tag.get_slice(".",1))
				if stage.editing_enabled and stage.handles.has(tag):_begin("Move",event.position,tag,hit.point)
				return true
	return false

func _begin(tool:String,pixel:Vector2,tag:String,hit=Vector3.ZERO):
	var entry=stage.handles[tag]
	var table=tag.get_slice(".",0)
	var id=tag.get_slice(".",1)
	var node=entry.node
	stage.down=false
	active={"tool":tool,"pixel":pixel,"table":table,"id":id,"obj":stage.preview_world[table][id],
		"tag":tag,"ring":stage.ring.transform,"meters":stage.radius/maxf(1,size.y)}
	originals[tag]=node.transform
	if Groups.is_room(active.obj):
		# During a drag, preview only visible members. The editor expands the
		# final patch against the entire world once on release.
		var props={id:active.obj}
		for child in Groups.members(stage.preview_world,id):
			if stage.handles.has("props."+child):props[child]=stage.preview_world.props[child]
		active.group={"props":props}
	if tool=="Move":
		active.plane=Plane(Vector3.UP,hit.y)
		active.hit=hit
		var eye=stage.camera.position
		active.shallow=not stage.plan_view and absf(eye.direction_to(hit).y)<0.25
		if active.shallow:active.meters=eye.distance_to(hit)*2*tan(deg_to_rad(stage.camera.fov*0.5))/maxf(size.y,1)
	set_process_input(true)
	queue_redraw()

func _dimensions(record:Dictionary)->Array:
	if record.has("level"):
		var l=record.level
		return [l.width,l.rise,l.depth]
	return record.get("box_size",[1,1,1])

func _translation(pixel:Vector2)->Vector3:
	# A horizontal sightline never intersects the movement plane. In this
	# view drag along camera-right and camera-depth in world units.
	if active.shallow:
		var right=stage.camera.basis.x
		var delta=pixel-active.pixel
		return (right*delta.x+right.cross(Vector3.UP)*delta.y*2)*active.meters
	var p=pixel*Vector2(stage.vp.size)/size
	var eye=stage.camera.project_ray_origin(p)
	var ray=stage.camera.project_ray_normal(p)
	var hit=active.plane.intersects_ray(eye,ray)
	# Limit travel above the horizon to avoid a discontinuity at infinity.
	var limit=eye.distance_to(active.hit)*8
	if hit==null or eye.distance_to(hit)>limit:hit=eye+ray*limit
	return hit-active.hit

func _change(pixel:Vector2,snap:bool)->Dictionary:
	var delta=pixel-active.pixel
	var amount=-delta.y if active.tool in ["Lift","Height"] else delta.x
	if (delta.length() if active.tool=="Move" else absf(amount))<3:return {}
	var origin=originals[active.tag].origin
	var obj=active.obj
	var step=0.5 if snap else 0.01
	match active.tool:
		"Move":
			var at=origin+_translation(pixel)
			var x=clampf(snappedf(at.x,step),-stage.extent,stage.extent)
			var z=clampf(snappedf(at.z,step),-stage.extent,stage.extent)
			if not is_equal_approx(x,origin.x) or not is_equal_approx(z,origin.z):return {"pos":[x,z]}
		"Lift":
			var y=clampf(snappedf(origin.y+amount*active.meters,step),-128,256)
			if not is_equal_approx(y,origin.y):return {"elevation":y}
		"Turn":
			var yaw=float(obj.get("yaw",0))
			var angle=snappedf(yaw+amount,15.0 if snap else 0.5)
			if not is_equal_approx(yaw,angle):return {"yaw":wrapf(angle,-180,180)}
		"Scale":
			var scale0=float(obj.get("scale",1))
			var value=clampf(snappedf(scale0+amount*0.01,0.25 if snap else 0.01),0.15,5)
			if not is_equal_approx(scale0,value):return {"scale":value}
		_:
			var axis=AXES[active.tool]
			var old=_dimensions(obj)
			var next=old.duplicate()
			amount*=active.meters/obj.get("scale",1)
			var low=(2.6 if axis==1 else 4.0) if obj.has("level") else 0.15
			next[axis]=clampf(snappedf(old[axis]+amount,step),low,12 if axis==1 else 64)
			if is_equal_approx(next[axis],old[axis]):return {}
			if not obj.has("level"):return {"box_size":next}
			var level=obj.level.duplicate(true)
			level[["width","rise","depth"][axis]]=next[axis]
			return {"level":level}
	return {}

func _place(tag:String,change:Dictionary):
	if not stage.handles.has(tag):return
	var node=stage.handles[tag].node
	if not originals.has(tag):originals[tag]=node.transform
	var old=originals[tag]
	node.transform=old
	if change.has("pos"):
		var at=Vector2(change.pos[0],change.pos[1])
		var obj=stage.preview_world[tag.get_slice(".",0)][tag.get_slice(".",1)]
		var y=float(obj.elevation) if obj.has("elevation") else Terrain.height(stage.terrain_zone,at,stage.extent)
		node.position=Vector3(at.x,y,at.y)
	if change.has("elevation"):node.position.y=change.elevation
	if change.has("yaw"):node.rotation.y=deg_to_rad(change.yaw)
	if change.has("scale"):node.scale=Vector3.ONE*change.scale
	if change.has("box_size") or change.has("level"):
		var dimensions=_dimensions(change)
		var before=_dimensions(active.obj)
		node.scale*=Vector3(dimensions[0]/float(before[0]),dimensions[1]/float(before[1]),dimensions[2]/float(before[2]))

func _preview(pixel:Vector2,snap:bool):
	var next=_change(pixel,snap)
	if next==patch:return
	patch=next
	for tag in originals:stage.handles[tag].node.transform=originals[tag]
	var entry=stage.handles[active.tag]
	_place(active.tag,patch)
	if patch and active.has("group"):
		for op in Groups.children(active.group,active.id,patch):_place(op.table+"."+op.id,op.value)
	var bounds=entry.node.transform*entry.local
	stage.ring.position=entry.node.position+Vector3.UP*0.04
	stage.ring.scale=Vector3.ONE*clampf(max(bounds.size.x,bounds.size.z)*1.12,0.88,9)
	update_walls()
	queue_redraw()

func cancel():
	if not active:return
	for tag in originals:
		if stage.handles.has(tag):stage.handles[tag].node.transform=originals[tag]
	stage.ring.transform=active.ring
	active={}
	patch={}
	originals.clear()
	set_process_input(false)
	update_walls()
	queue_redraw()
