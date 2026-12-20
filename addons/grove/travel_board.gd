@tool
extends Control
## A temporary 3D navigation preview. All rendered transforms belong to this view.
const Stage=preload("res://addons/grove/stage.gd")
const Check=preload("res://addons/grove/travel_check.gd")
const Ink=preload("res://addons/grove/travel_overlay.gd")
var host
var previous
var world={}
var actor=""
var zone=""
var solver=Check.new()
var report={}
var distance=0.0
var leg_start=0.0
var leg_end=0.0
var pos=Vector3.ZERO
var mode="auto"
var target=""
var closed=false
var playing=false
var rate=1.0
var frame
var stage=Stage.new()
var map=Ink.new()
var profile=Ink.new()
var picker
var selector
var stations
var status
var status_text
var command
var title
var badge
var tally
var info
var crawl
var play
var slider
var orbit
var plan
var center
var check_result
var verify
var cell=Vector2i()
var stream
var seen_angle=INF
var faces=[]
var last_camera=Transform3D()
var last_shape=Vector2.ZERO
var follow=false
var back
var go

func _choice(parent,label:String):
	var button=host._add(parent,OptionButton.new(),true)
	button.fit_to_longest_item=false
	button.clip_text=true
	button.accessibility_name=label
	host._style_button(button)
	return button

func _paragraph(parent,color:Color):
	var line=host._label(parent,"",color,14,true)
	line.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
	line.text_overrun_behavior=TextServer.OVERRUN_NO_TRIMMING
	line.max_lines_visible=3
	return line

func open(editor,opts:Dictionary):
	host=editor
	previous=get_viewport().gui_get_focus_owner()
	host.full_screen.hide()
	world=host._world()
	stream=Stage.Settings.resolve(world).streaming
	var sheet=host._card(self,host.INK,14)
	sheet.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	frame=host._box(sheet,true,true,true,10)
	var top=host._box(frame,false,true,false,13)
	host._label(top,"GROVE",host.MINT,16)
	host._label(top,"/    Actor routes",host.TEXT,20)
	host._label(top,world.title,host.SOFT,15,true)
	badge=host._label(top,"PREVIEW" if host.pending else "SAVED",host.AMBER if host.pending else host.MINT,13)
	back=host._button(top,"Review changes" if host.pending else "Back to scene",dismiss,false,"Esc")
	var main=host._box(frame,false,true,true,10)
	var left=host._box(main,true,true,true,9)
	var viewer=host._box(host._card(left,host.PANEL,8,true,true),true,true,true,7)
	var bar=host._box(viewer)
	title=host._label(bar,"",host.TEXT,15,true)
	orbit=host._button(bar,"Orbit",view.bind(false),true)
	plan=host._button(bar,"Plan",view.bind(true))
	center=host._button(bar,"Follow",toggle_follow)
	host._button(bar,"Fit",fit)
	host._add(viewer,stage,true,true)
	stage.custom_minimum_size=Vector2(100,90)
	stage.picked.connect(_pick)
	map.board=self
	stage.add_child(map)
	map.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	var strip=host._box(host._card(left,host.PANEL,12,true),true,true,false,6)
	var head=host._box(strip)
	host._label(head,"ELEVATION    /    DISTANCE",host.MINT,12)
	crawl=host._label(head,"",host.TEXT,14,true)
	crawl.horizontal_alignment=HORIZONTAL_ALIGNMENT_RIGHT
	profile.profile=true
	profile.board=self
	host._add(strip,profile,true)
	profile.custom_minimum_size.y=clampf(size.y*0.135,72,135)
	var controls=host._box(strip)
	play=host._button(controls,"Play",toggle,true,"Preview the route with no pauses or schedule changes")
	play.custom_minimum_size.x=80
	slider=host._add(controls,HSlider.new(),true)
	slider.step=0.01
	slider.accessibility_name="Distance along route"
	slider.value_changed.connect(seek)
	var speeds=host._add(controls,OptionButton.new())
	for n in [1,2,4,8]:speeds.add_item(str(n)+"×")
	speeds.accessibility_name="Preview speed"
	speeds.item_selected.connect(func(i):rate=float(1<<i))
	host._style_button(speeds)
	host._button(controls,"Restart",seek.bind(0.0))
	var sidebar=host._card(main,host.PANEL,14,false,true)
	sidebar.custom_minimum_size.x=clampf(size.x*0.27,292,390)
	var right=host._box(sidebar,true,true,true,10)
	host._label(right,"ACTOR    /    PLAN",host.MINT,12)
	var choices=host._box(right)
	picker=_choice(choices,"Actor")
	selector=_choice(choices,"Plan")
	picker.item_selected.connect(func(i):choose(picker.get_item_metadata(i),"auto"))
	selector.item_selected.connect(func(i):choose(actor,selector.get_item_metadata(i)))
	status=host._label(right,"",host.MINT,21,true)
	status_text=_paragraph(right,host.SOFT)
	tally=host._label(right,"",host.TEXT,14,true)
	host._label(right,"STOPS    /    HEIGHT",host.MINT,12)
	stations=host._add(right,ItemList.new(),true,true)
	stations.accessibility_name="Select a stop to seek"
	host._font(stations,14)
	stations.add_theme_stylebox_override("panel",host._skin(host.INK,5,7,7))
	for key in ["selected","selected_focus"]:stations.add_theme_stylebox_override(key,host._skin(Color("254743"),4,6,5))
	stations.add_theme_constant_override("v_separation",10)
	stations.item_selected.connect(select_stop)
	info=_paragraph(right,host.SOFT)
	var actions=host._box(right)
	verify=host._button(actions,"Run check",run_check,true)
	go=host._button(actions,"Select in scene",reveal)
	check_result=_paragraph(right,host.SOFT)
	var footer=host._box(host._card(frame,host.PANEL,10,true))
	host._label(footer,"ENGLISH",host.MINT,12)
	command=host._add(footer,LineEdit.new(),true)
	command.placeholder_text="Inspect Ari's route.  /  Check Ari's patrol."
	command.accessibility_name="Inspect an actor route or run a route check"
	host._entry(command)
	command.text_submitted.connect(submit)
	host._button(footer,"Inspect",func():submit(command.text))
	var ids=world.actors.keys()
	ids.sort_custom(func(a,b):return world.actors[a].name.naturalnocasecmp_to(world.actors[b].name)<0)
	var first=""
	for key in ids:
		var i=picker.item_count
		picker.add_item(world.actors[key].name)
		picker.set_item_metadata(i,key)
		picker.set_item_tooltip(i,"actors."+key)
		if not first and plans(key):first=key
	solver.setup(world)
	if opts.has("actor"):
		apply_request(opts)
	elif not ids:empty("This scene has no actors. Open the Lantern Exchange example in a blank project to try a patrol.")
	else:choose(host.focus.id if host.focus.get("table")=="actors" and host.focus.id in ids else (first if first else ids.front()),"auto")

func plans(key:String)->Array:
	var spec=world.actors[key]
	var out=[]
	for slot in ["schedule","patrol","reaction"]:
		if spec.get(slot):out.append(slot)
	return out

func empty(why:String):
	playing=false
	report={}
	title.text="    Route inspector"
	status.text="No route selected"
	status_text.text=why
	tally.text=""
	play.disabled=true
	slider.editable=false
	stations.clear()
	verify.disabled=true
	go.disabled=not actor
	info.text="Try “Inspect Ari's route to Crossing.”"
	check_result.text=""
	if actor:
		var a=world.actors[actor]
		stage.render(world,a.zone,{"table":"actors","id":actor})
		stage.frame_selected()
		stage.ring.hide()
	else:stage.reset_scene()
	profile.queue_redraw()
	map.queue_redraw()

func apply_request(opts:Dictionary):
	var id=Check.resolve(world,"actors",opts.get("actor",""))
	if not id:
		empty("Choose one actor. For repeated names, use a qualified ID such as actors.ari.")
		return
	choose(id,opts.get("mode","auto"),opts.get("target",""))

func submit(text:String):
	var query=Check.request(text)
	if query and not query.has("error"):
		if query.has("actor"):apply_request(query)
		elif actor:choose(actor,"auto")
		return
	query=Check.parse(text)
	if query and not query.has("error"):
		apply_request(query)
		if report:run_check()
		return
	check_result.text="Try “Inspect Ari's patrol.”"
	host._font(check_result,14,host.AMBER)

func choose(id:String,kind:String,destination:String=""):
	if id not in world.actors:return
	actor=id
	target=destination
	var options=plans(id)
	mode=kind if kind!="auto" else (options.front() if options else "")
	for i in picker.item_count:
		if picker.get_item_metadata(i)==actor:picker.select(i)
	selector.clear()
	if mode and mode not in options:options.append(mode)
	for item in options:
		var i=selector.item_count
		selector.add_item(item.capitalize() if item!="direct" else "To "+target)
		selector.set_item_metadata(i,item)
		if mode==item:selector.select(i)
	if not mode:
		empty("This actor has no patrol, schedule or reaction. Test a route to a named level in the English field.")
		return
	report=solver.plan(actor,mode,target)
	if not report.has("path"):
		empty(report.error)
		return
	playing=false
	play.text="Play"
	check_result.text="Run a game check on this copy." if mode!="reaction" else "Preview from home with initial portal conditions."
	host._font(check_result,14,host.SOFT)
	host._font(status,21,host.MINT if report.passed else host.RED)
	status.text="Route found" if report.passed else "No route to stop %d"%(report.completed+1)
	status_text.text="%.1f m   ·   %.1f m climbed   ·   %d portals"%[report.distance,report.ascent,report.transfers] if report.passed else report.error
	status_text.tooltip_text=status_text.text
	tally.text="%.1f s moving    /    %.2f m/s"%[report.distance/report.speed,report.speed] if report.passed else "Check gaps, rails, doors and headroom."
	stations.clear()
	var home=report.path.front()
	stations.add_item("Start   ·   %.1f m"%home.v.y)
	stations.set_item_tooltip(0,world.zones[home.zone].name)
	for i in report.goals.size():
		var g=report.goals[i]
		var k=stations.add_item("%02d    %s   ·   %.1f m"%[i+1,g.label,g.v.y])
		stations.set_item_custom_fg_color(k,host.MINT if i<report.completed else (host.RED if i==report.completed else host.SOFT))
		stations.set_item_tooltip(k,"%s   (%.2f, %.2f)   ·   %.2f m"%[world.zones[g.zone].name,g.v.x,g.v.z,g.v.y])
	info.text="Preview skips pauses and time changes. Run check to simulate the patrol." if mode=="patrol" else "Starting conditions only. Time, pauses and behavior changes are excluded."
	verify.disabled=mode=="reaction"
	go.disabled=false
	command.text="Inspect actors."+actor+"'s reaction." if mode=="reaction" else sentence()
	play.disabled=report.distance<=0.0001
	slider.editable=not play.disabled
	slider.max_value=maxf(report.distance,0.01)
	zone=""
	seek(0)
	fit.call_deferred()

func sentence()->String:
	return "Check actors."+actor+"'s "+("route to "+target if mode=="direct" else mode)+"."

func run_check():
	if not actor or not report or verify.disabled:return
	var query=Check.parse(sentence())
	var row={}
	var failure=solver.verify(query,row) if query and not query.has("error") else "Choose a shorter destination name."
	check_result.text=failure if failure else "Passed    /    "+row.detail
	check_result.tooltip_text=check_result.text
	host._font(check_result,14,host.RED if failure else host.MINT)

func _pick(table:String,id:String):
	if table=="actors":choose(id,"auto")

func select_stop(i:int):
	if not report:return
	if i==0:seek(0)
	elif i<=report.completed:seek(report.goals[i-1].d)
	else:
		seek(report.distance)
		check_result.text=report.error
		host._font(check_result,14,host.RED)

func toggle():
	if not report or not report.distance:return
	if distance>=report.distance:seek(0)
	playing=not playing
	play.text="Pause" if playing else "Play"

func seek(value:float):
	playing=false
	play.text="Play"
	if report:move(value)

func move(value:float):
	distance=clampf(value,0,report.distance)
	slider.set_value_no_signal(distance)
	var i=0
	while i+1<report.path.size() and report.path[i+1].d<=distance+0.00001:i+=1
	var a=report.path[i]
	var b=report.path[i+1] if i+1<report.path.size() else a
	var span=b.d-a.d
	pos=a.v.lerp(b.v,clampf((distance-a.d)/span,0,1)) if span>0.00001 else a.v
	var cell_id=Vector2i((Vector2(pos.x,pos.z)/stream.size).floor())
	if a.zone!=zone or (stage.limited and cell_id!=cell):
		var changed=zone!=a.zone
		zone=a.zone
		cell=cell_id
		_render()
		if changed and not follow:fit()
	var handle=stage.handles.get("actors."+actor)
	if handle:
		handle.node.position=pos
		if span>0.001:handle.node.rotation.y=atan2(b.v.x-a.v.x,b.v.z-a.v.z)
	if follow:
		stage.pivot=pos+Vector3.UP
		stage.radius=8
		stage._pose()
	var current=0
	while current<report.completed and report.goals[current].d<=distance+0.001:current+=1
	leg_start=report.goals[current-1].d if current else 0.0
	leg_end=report.goals[current].d if current<report.completed else distance
	stations.select(current)
	title.text="  "+world.actors[actor].name+"    /    "+world.zones[zone].name+("   ·   Local window" if stage.limited else "")
	crawl.text="%.1f / %.1f m     ·     %.1f m high"%[distance,report.distance,pos.y]
	profile.queue_redraw()
	map.queue_redraw()

func _render():
	var local=world.duplicate()
	local.actors=world.actors.duplicate()
	local.actors[actor]=world.actors[actor].duplicate()
	local.actors[actor].zone=zone
	local.actors[actor].pos=[pos.x,pos.z]
	local.actors[actor].elevation=pos.y
	stage.render(local,zone,{"table":"actors","id":actor})
	stage.ring.hide()
	var air=stage.land.get_node_or_null("Landscape/Atmosphere")
	if air:air.environment.fog_enabled=false
	faces.clear()
	for tag in stage.handles:
		var handle=stage.handles[tag]
		if not handle.shell:continue
		var node=handle.node
		for child in node.get_children():
			if child.has_meta("face"):
				var normal={"front":Vector3.BACK,"back":Vector3.FORWARD,"left":Vector3.LEFT,"right":Vector3.RIGHT}.get(child.get_meta("face"))
				if normal!=null:faces.append([child,node.basis*normal])
	seen_angle=INF

func view(flat:bool):
	stage.plan_view=flat
	host._style_button(orbit,not flat)
	host._style_button(plan,flat)
	seen_angle=INF
	fit()

func toggle_follow():
	if not report:return
	follow=not follow
	host._style_button(center,follow)
	if follow:move(distance)
	else:fit()

func fit():
	if closed or not report:return
	follow=false
	host._style_button(center,false)
	var bounds=AABB(pos,Vector3.ZERO)
	for p in report.path:
		if p.zone==zone:bounds=bounds.expand(p.v)
	if not report.passed and report.goals[report.completed].zone==zone:bounds=bounds.expand(report.goals[report.completed].v)
	bounds=bounds.grow(2.4)
	stage.pivot=bounds.get_center()+Vector3.UP*0.65
	var s=bounds.size
	var aspect=maxf(0.5,stage.size.x/maxf(1,stage.size.y))
	stage.pitch=0.59
	stage.yaw=-0.33 if s.x>s.z else 1.18
	if stage.plan_view:stage.radius=maxf(s.x/aspect,s.z)*1.14
	else:
		stage.radius=5.0
		var view_basis=Basis.looking_at(-Vector3(sin(stage.yaw)*cos(stage.pitch),sin(stage.pitch),cos(stage.yaw)*cos(stage.pitch)),Vector3.UP).inverse()
		for i in 8:
			var q=view_basis*(bounds.get_endpoint(i)-stage.pivot)
			stage.radius=maxf(stage.radius,q.z+1.12*maxf(absf(q.x)/aspect,absf(q.y))/tan(deg_to_rad(stage.camera.fov)*0.5))
	stage.camera.far=maxf(1000,stage.radius*3)
	stage._pose()

func _process(dt):
	if closed or not report:return
	if playing:
		move(distance+dt*rate*report.speed)
		if distance>=report.distance:seek(distance)
	stage.preview_clip="Walk" if playing else ""
	if seen_angle!=stage.yaw:
		seen_angle=stage.yaw
		var eye=Vector3(sin(stage.yaw),0,cos(stage.yaw))
		for face in faces:face[0].visible=stage.plan_view or eye.dot(face[1])<=0.05
	if last_camera!=stage.camera.transform or last_shape!=stage.size:
		last_camera=stage.camera.transform
		last_shape=stage.size
		map.queue_redraw()

func reveal():
	if not actor:return
	host._select("actors",actor)
	host.stage.frame_selected()
	dismiss()

func dismiss():
	if closed:return
	closed=true
	host.travel_board=null
	host.full_screen.show()
	if host.pending:host._review()
	if is_instance_valid(previous) and previous.is_visible_in_tree():previous.grab_focus()
	queue_free()

func _unhandled_key_input(event):
	if event.is_action_pressed("ui_cancel") and is_visible_in_tree():
		get_viewport().set_input_as_handled()
		dismiss()
