@tool
extends Control
## A read-only section through an accepted world or its proposed replacement.
## Edits pass through Studio's normal proposal and revision review.
const Stage=preload("res://addons/grove/stage.gd")
const Profile=preload("res://addons/grove/level_profile.gd")
const Overlay=preload("res://addons/grove/level_overlay.gd")
const English=preload("res://addons/grove/english.gd")
const Store=preload("res://addons/grove/workspace.gd")
const Levels=preload("res://runtime/levels.gd")
var host
var previous
var world={}
var zone=""
var selected=""
var slice_y=INF
var heights=[]
var entries=[]
var bases={}
var indexed={}
var stage=Stage.new()
var profile=Profile.new()
var title
var badge
var back
var plan
var orbit
var frames
var frame
var frame_button
var scene
var floors
var search
var list
var summary
var details
var support
var axis
var hint
var edit
var submit
var example
var faces=[]
var last_angle=INF
var closed=false
var cutaway=true

static func request(action:String)->Dictionary:
	var m=RegEx.create_from_string(r"^(?:show|inspect|open|review) (?:the )?(floors?|floor inspector|floor plan|cutaway|elevations?)(?: at (?:elevation )?(-?[0-9]+(?:\.[0-9]+)?) *(?:m|meters?|metres?)?)?$").search(action.strip_edges().to_lower().trim_suffix("."))
	if not m:return {}
	return {"plan":m.get_string(1)=="floor plan","height":float(m.get_string(2)) if m.get_string(2) else INF}

func _choice(parent,label:String):
	var picker=host._add(parent,OptionButton.new(),true)
	picker.fit_to_longest_item=false
	picker.clip_text=true
	picker.accessibility_name=label
	host._style_button(picker)
	return picker

func _field(parent,label:String):
	var field=host._add(parent,LineEdit.new(),true)
	field.placeholder_text=label
	field.accessibility_name=label
	field.clear_button_enabled=true
	host._entry(field)
	return field

func open(studio,options:Dictionary={}):
	host=studio
	previous=get_viewport().gui_get_focus_owner()
	host.full_screen.hide()
	world=host._world()
	zone=host.zone
	if host.focus.get("table")=="props":selected=host.focus.id
	slice_y=options.get("height",INF)
	stage.plan_view=options.get("plan",false)
	var sheet=host._card(self,host.INK,14)
	sheet.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	frame=host._box(sheet,true,true,true,10)
	var top=host._box(frame,false,true,false,13)
	host._label(top,"GROVE",host.MINT,16)
	host._label(top,"/    Floor inspector",host.TEXT,20)
	host._label(top,world.title,host.SOFT,15,true)
	badge=host._label(top,"",host.AMBER,13)
	back=host._button(top,"Back to scene",dismiss,false,"Esc")
	var body=host._box(frame,false,true,true,10)
	var main=host._box(body,true,true,true,9)
	var viewer=host._box(host._card(main,host.PANEL,8,true,true),true,true,true,7)
	var bar=host._box(viewer)
	title=host._label(bar,"",host.TEXT,15,true)
	orbit=host._button(bar,"Orbit",set_plan.bind(false))
	plan=host._button(bar,"Plan",set_plan.bind(true))
	frames=host._button(bar,"Cutaway",_toggle_faces,false,"Hide camera-facing walls. Roofs are omitted in the editor.")
	host._button(bar,"Fit",fit,false,"Fit all visible floor pieces")
	host._add(viewer,stage,true,true)
	stage.custom_minimum_size=Vector2(100,90)
	stage.picked.connect(_pick)
	var overlay=Overlay.new()
	overlay.board=self
	stage.add_child(overlay)
	overlay.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	var section=host._box(host._card(main,host.PANEL,10,true),true,true,false,1)
	var bar2=host._box(section)
	host._label(bar2,"ELEVATION",host.MINT,12)
	host._label(bar2,"   Pick a height to isolate a floor",host.SOFT,12,true)
	axis=host._button(bar2,"X axis",swap_axis)
	profile.board=self
	host._add(section,profile,true)
	profile.custom_minimum_size.y=clampf(size.y*0.18,95,185)
	profile.picked.connect(select)
	profile.isolated.connect(isolate)
	var aside=host._card(body,host.PANEL,13,false,true)
	aside.custom_minimum_size.x=clampf(size.x*0.25,280,380)
	var right=host._box(aside,true,true,true,8)
	host._label(right,"SCENE   /   FLOOR",host.MINT,12)
	var options_row=host._box(right)
	scene=_choice(options_row,"Scene")
	scene.item_selected.connect(func(i):switch_zone(scene.get_item_metadata(i)))
	for id in world.zones:
		scene.add_item(world.zones[id].name)
		scene.set_item_metadata(scene.item_count-1,id)
	floors=_choice(options_row,"Isolate a floor")
	floors.item_selected.connect(func(i):isolate(floors.get_item_metadata(i)))
	search=_field(right,"Filter by name or shape")
	search.text_changed.connect(func(_s):_list())
	list=host._add(right,ItemList.new(),true,true)
	host._font(list,14)
	list.add_theme_stylebox_override("panel",host._skin(host.INK,5,6,5))
	for state in ["selected","selected_focus"]:
		list.add_theme_stylebox_override(state,host._skin(Color("254743"),4,6,5))
	list.add_theme_constant_override("v_separation",10)
	list.item_selected.connect(func(i):select(list.get_item_metadata(i)))
	list.item_activated.connect(func(_i):frame_selected())
	summary=host._label(right,"",host.TEXT,19,true)
	details=host._label(right,"",host.SOFT,13,true)
	support=host._label(right,"",host.MINT,13,true)
	var tools=host._box(right)
	frame_button=host._button(tools,"Frame",frame_selected)
	submit=host._button(tools,"Select in scene",reveal)
	var command=host._box(host._card(frame,host.PANEL,10,true),true,true,false,5)
	hint=host._label(command,"",host.SOFT,13,true)
	var line=host._box(command)
	host._label(line,"ENGLISH",host.MINT,12)
	edit=_field(line,"Build a 10 by 8 room named Hall at (0, -6) at elevation 0.")
	edit.text_submitted.connect(func(_s):preview())
	example=host._button(line,"Try an edit",suggest)
	host._button(line,"Preview",preview,true)
	rebuild()
	fit.call_deferred()


func loaded(id:String)->bool:
	return "props."+id in stage.handles

func base(id:String)->float:
	return bases[id]

func matches(id:String)->bool:
	if slice_y==INF:return true
	var p=world.props[id]
	var h=base(id)
	return is_equal_approx(slice_y,h) or (Profile.shape(p) in Profile.SLOPES and h<=slice_y and slice_y<=h+p.level.rise)

func switch_zone(id:String):
	zone=id
	selected=""
	search.clear()
	slice_y=INF
	rebuild()
	fit()

func rebuild():
	world=host._world()
	if zone not in world.zones:zone=world.start
	if selected not in world.props or world.props[selected].zone!=zone:selected=""
	for i in scene.item_count:
		if scene.get_item_metadata(i)==zone:scene.select(i)
	entries.clear()
	bases.clear()
	indexed.clear()
	var levels={}
	for id in world.props:
		var p=world.props[id]
		if p.zone!=zone:continue
		var h=float(p.elevation) if p.has("elevation") else Stage.Terrain.height(world.zones[zone],Vector2(p.pos[0],p.pos[1]),Stage.Settings.extent(world))
		bases[id]=h
		if not p.has("elevation") and id!=selected:continue
		entries.append(id)
		indexed[id]=true
		levels[h]=true
		if Profile.shape(p) in Profile.SLOPES:levels[h+float(p.level.rise)]=true
	heights=levels.keys()
	heights.sort()
	entries.sort_custom(func(a,b):
		if world.props[a].has("level")!=world.props[b].has("level"):return world.props[a].has("level")
		if base(a)!=base(b):return base(a)>base(b)
		return world.props[a].name.naturalnocasecmp_to(world.props[b].name)<0)
	if slice_y!=INF and slice_y not in heights:
		heights.append(slice_y)
		heights.sort()
	floors.clear()
	floors.add_item("All floors")
	floors.set_item_metadata(0,INF)
	for h in heights:
		floors.add_item(Profile.meters(h))
		floors.set_item_metadata(floors.item_count-1,h)
	if selected and not matches(selected):selected=""
	badge.text="%d changes   /   PREVIEW"%host.pending.diff.size() if host.pending else "SAVED"
	host._font(badge,13,host.AMBER if host.pending else host.MINT)
	back.text="Review changes" if host.pending else "Back to scene"
	edit.get_parent().visible=not host.pending
	_update()

func _update():
	stage.render(world,zone,{"table":"props","id":selected} if selected else {})
	stage.ring.hide()
	# Keep the plan legible at any zoom without changing game lighting.
	var air=stage.land.get_node_or_null("Landscape/Atmosphere")
	if air:air.environment.fog_enabled=false
	for tag in stage.handles:
		var id=tag.trim_prefix("props.")
		stage.handles[tag].node.visible=slice_y==INF or (tag.begins_with("props.") and id in bases and matches(id))
	faces.clear()
	for id in entries:
		if not loaded(id) or not world.props[id].has("level"):continue
		var node=stage.handles["props."+id].node
		for child in node.find_children("*","MeshInstance3D",true,false):
			if child.has_meta("face"):
				var normal={"front":Vector3.BACK,"back":Vector3.FORWARD,"left":Vector3.LEFT,"right":Vector3.RIGHT}.get(child.get_meta("face"))
				if normal!=null:faces.append([child,node.basis*normal])
	last_angle=INF
	_walls()
	title.text="  "+world.zones[zone].name+"    /    "+("All floors" if slice_y==INF else Profile.meters(slice_y))+("    ·    Streamed window" if stage.limited else "")
	floors.select(heights.find(slice_y)+1 if slice_y!=INF else 0)
	host._style_button(orbit,not stage.plan_view)
	host._style_button(plan,stage.plan_view)
	host._style_button(frames,cutaway)
	frames.disabled=stage.plan_view
	frame_button.disabled=not selected
	submit.disabled=not selected
	profile.queue_redraw()
	_list()
	_info()
	var msg="Review changes to apply or discard this preview." if host.pending else "Edit the selection with “it” or build a new structure."
	if slice_y!=INF and not entries.any(matches):msg="No floor here. Pick another height or show all floors."
	_notice(msg)

func _notice(message:String,failed=false):
	hint.text=message
	hint.tooltip_text=message
	host._font(hint,13,host.RED if failed else host.SOFT)

func _process(_dt):
	if not closed and last_angle!=stage.yaw:_walls()

func _walls():
	last_angle=stage.yaw
	var eye=Vector3(sin(stage.yaw),0,cos(stage.yaw))
	for face in faces:
		face[0].visible=stage.plan_view or not cutaway or eye.dot(face[1])<=0.05

func _toggle_faces():
	cutaway=not cutaway
	host._style_button(frames,cutaway)
	_walls()

func _list():
	list.clear()
	var term=search.text.strip_edges()
	for id in entries:
		var p=world.props[id]
		if not matches(id) or (term and not (p.name+" "+Profile.shape(p)).containsn(term)):continue
		var i=list.add_item(p.name+"   ·   "+Profile.meters(base(id)))
		list.set_item_metadata(i,id)
		list.set_item_custom_fg_color(i,Profile.tint(p))
		list.set_item_tooltip(i,Profile.shape(p).capitalize()+"  /  "+p.name+"  ·  "+id)
		if selected==id:
			list.select(i)
			list.ensure_current_is_visible.call_deferred()

func _info():
	if not selected:
		host._font(summary,19,host.TEXT)
		summary.text="%d visible records"%list.item_count if entries else "No raised objects"
		details.text="Pick a structure or prop.\nDouble-click its name to frame it."
		support.text="Drag to pan" if stage.plan_view else "Drag to orbit   ·   Shift + drag to pan"
		return
	var p=world.props[selected]
	var shape=Profile.shape(p)
	var h=base(selected)
	summary.text=p.name
	host._font(summary,19,Profile.tint(p))
	details.text=shape.capitalize()+"    /    "+Profile.meters(h)
	if p.has("level"):
		var spec=p.level
		if shape in Profile.SLOPES:details.text+="  →  "+Profile.meters(h+spec.rise)
		details.text+="    ·    "+spec.get("style","studio").capitalize()
		details.text+="\n%s × %s m    ·    %s°"%[str(spec.width),str(spec.depth),str(p.get("yaw",0))]
	else:
		details.text+="\nX  %s     Z  %s"%[p.pos[0],p.pos[1]]
	if shape in Profile.SLOPES:
		var corners=Profile.corners(p)
		var a=(corners[0]+corners[1])/2
		var b=(corners[2]+corners[3])/2
		var direction=(b-a).normalized()*0.15
		support.text=_surface(a-direction,h)+"  →  "+_surface(b+direction,h+p.level.rise)
	elif shape=="room":
		support.text="Doors   ·   "+", ".join(p.level.get("doors",["front","back"]))
	else:
		support.text="Below   ·   "+_surface(Vector2(p.pos[0],p.pos[1]),h)
	support.tooltip_text=support.text+"\nThis samples nearby surfaces. Run a playtest to check traversal."

func _surface(point:Vector2,h:float)->String:
	var best=-INF
	var label="Open air"
	for id in entries:
		var p=world.props[id]
		if id==selected or not p.has("level"):continue
		var y=Levels.height_at(p,point)
		if y==INF or y>h+0.12:continue
		if Profile.shape(p) in Profile.ROOMS and p.level.get("roof",true) and y+p.level.rise<=h+0.12:y+=p.level.rise
		if y>best:
			best=y
			label=p.name
	var ground=Stage.Terrain.height(world.zones[zone],point,stage.extent)
	if ground>best+0.01 and ground<=h+0.12:
		best=ground
		label="Ground"
	if best!=-INF and h-best>0.12:label+=" (gap "+Profile.meters(h-best)+")"
	return label

func isolate(h:float):
	slice_y=h
	if selected and not matches(selected):selected=""
	_update()
	fit()

func swap_axis():
	profile.axis=1-profile.axis
	axis.text="Z axis" if profile.axis else "X axis"
	profile.queue_redraw()

func _pick(table:String,id:String):
	if table=="props":select(id)

func select(id:String):
	if id not in bases:return
	selected=id
	if not matches(id):slice_y=INF
	var reframe=not loaded(id)
	if id not in entries:rebuild()
	else:_update()
	if reframe:fit()

func set_plan(value:bool):
	stage.plan_view=value
	_update()
	fit()

func fit():
	var boxes=[]
	var all_boxes=[]
	for tag in stage.handles:
		var handle=stage.handles[tag]
		if not handle.node.visible:continue
		all_boxes.append(handle.box)
		if tag.begins_with("props.") and tag.trim_prefix("props.") in indexed:boxes.append(handle.box)
	if not boxes:boxes=all_boxes
	if not boxes:stage.home()
	else:_frame_boxes(boxes)

func frame_selected():
	if loaded(selected):_frame_boxes([stage.handles["props."+selected].box])

func _frame_boxes(boxes:Array):
	var bounds=boxes[0]
	for box in boxes:bounds=bounds.merge(box)
	stage.pivot=bounds.get_center()
	stage.pitch=0.56
	stage.yaw=-0.42
	var aspect=maxf(0.5,stage.size.x/maxf(stage.size.y,1))
	if stage.plan_view:
		stage.radius=maxf(3.5,1.20*maxf(bounds.size.z,bounds.size.x/aspect))
	else:
		# Fit projected corners with a consistent border, even for long ramps.
		var direction=Vector3(sin(stage.yaw)*cos(stage.pitch),sin(stage.pitch),cos(stage.yaw)*cos(stage.pitch))
		var view=Basis.looking_at(-direction,Vector3.UP).inverse()
		var f=1.14/tan(deg_to_rad(stage.camera.fov)*0.5)
		stage.radius=3.5
		for box in boxes:
			for i in 8:
				var q=view*(box.get_endpoint(i)-stage.pivot)
				stage.radius=maxf(stage.radius,q.z+f*maxf(absf(q.x)/aspect,absf(q.y)))
	stage.camera.far=maxf(1000,stage.radius*3)
	stage._pose()
	_walls()

func suggest():
	if not selected:edit.text="Build a 10 by 8 room named Hall in "+zone+" at (0, -6) at elevation 0."
	elif world.props[selected].has("level"):edit.text="Set the style of it to "+("gallery." if world.props[selected].level.get("style")=="lodge" else "lodge.")
	else:edit.text="Set the elevation of it to "+str(base(selected)+4)+"."
	edit.grab_focus()
	edit.caret_column=edit.text.length()

func preview():
	if host.pending or not edit.text.strip_edges():return
	var scope={"table":"props","id":selected} if selected else {"table":"zones","id":zone}
	var proposal=English.plan(edit.text.strip_edges(),world,scope)
	var result=Store.apply(world,proposal)
	if result.has("error"):
		_notice(result.error,true)
		return
	var last=scope
	for op in proposal.ops:
		if op.get("table")=="props" and op.id in result.world.props:last={"table":"props","id":op.id}
	host._preview(result.world,last if last.id in result.world[last.table] else {})
	if not host.pending:
		_notice(host.note.text,true)
		return
	zone=host.zone
	selected=host.focus.id if host.focus.get("table")=="props" else ""
	if selected and slice_y!=INF:slice_y=float(host.pending.world.props[selected].get("elevation",INF))
	rebuild()
	fit()

func reveal():
	if not selected:return
	host._select("props",selected)
	host.stage.frame_selected()
	dismiss()

func dismiss():
	if closed:return
	closed=true
	host.level_board=null
	host.full_screen.show()
	if host.pending:host._review()
	if is_instance_valid(previous) and previous.is_visible_in_tree():previous.grab_focus()
	queue_free()

func _unhandled_key_input(event):
	if event.is_action_pressed("ui_cancel") and is_visible_in_tree():
		get_viewport().set_input_as_handled()
		dismiss()
