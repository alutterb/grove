@tool
extends Control
## Read-only projections of a pending revision. Keep the real commit, disk
## revision check, discard and undo paths on the Studio host.
const PAGE=16
const TEAL=Color("1b3937")
const RUN_COLORS=[Color("87e4c2"),Color("8dc8ef"),Color("e5bb88"),Color("bdb4f4")]
var host
var proposal:Dictionary
var plan:Dictionary
var summary:Dictionary
var previous:Control
var tabs=[]
var stage:VBoxContainer
var apply_button:Button
var back_button:Button
var status:Label
var split:BoxContainer
var left:VBoxContainer
var right:VBoxContainer
var menu_scroll:ScrollContainer
var info_scroll:ScrollContainer
var rows=[]
var selected:=0
var tab:=0
var closing:=false
var _tests=[]

func open(editor,pending:Dictionary):
	host=editor
	proposal=pending
	summary=pending.summary
	plan=summary.planning
	previous=get_viewport().gui_get_focus_owner()
	mouse_filter=MOUSE_FILTER_STOP
	var sheet=host._card(self,host.INK,17,true,true)
	sheet.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	var body=host._box(sheet,true,true,true,13)
	var bar=host._box(body,false,true,false,11)
	host._label(bar,"GROVE",host.MINT,16)
	host._label(bar,"/    Plan review",host.TEXT,18,true)
	var mode="Local model" if plan.assisted or plan.get("specialist_calls",0)>0 else "Offline English"
	host._label(bar,mode,host.SOFT,13)
	back_button=host._button(bar,"View in 3D",dismiss,false,"Close this review and keep the preview open  ·  Esc")
	var nav=host._box(body,false,true,false,6)
	for pair in [["Plan",show_steps],["Playtests",show_tests],["All changes",show_changes]]:
		tabs.append(host._button(nav,pair[0],pair[1]))
	status=host._label(nav,"",host.MINT,14,true)
	status.horizontal_alignment=HORIZONTAL_ALIGNMENT_RIGHT
	stage=host._box(body,true,true,true,9)
	var footer=host._box(body,false,true,false,9)
	var blocked=plan.get("blocked",false)
	var state="Preview only   ·   Apply saves one revision"
	if blocked:state="Apply blocked   ·   Revise the brief and test again"
	else:
		var alerts=proposal.get("warnings",[]).size()
		if alerts:state="Review %d warning%s in Playtests before applying"%[alerts,"" if alerts==1 else "s"]
	var hint=host._label(footer,state,host.RED if blocked else host.SOFT,14,true)
	hint.tooltip_text=state
	host._button(footer,"Revise brief",revise,false,"Discard this preview and return to the original request")
	apply_button=host._button(footer,"Apply plan",_apply,true,"Save all reviewed edits as one revision")
	apply_button.disabled=blocked
	if blocked:apply_button.tooltip_text="Review the failed checks in Playtests"
	resized.connect(_layout)
	_tests=plan.trials.duplicate()
	if blocked:show_tests()
	else:show_steps()
	back_button.grab_focus()

func _layout():
	if not is_instance_valid(split):return
	split.vertical=size.x<730
	menu_scroll.size_flags_stretch_ratio=0.6 if split.vertical else 0.7

func _wrap(parent,value,color,px:=15,limit:=-1):
	var label=host._label(parent,str(value),color,px,true)
	label.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
	if limit<0:label.text_overrun_behavior=TextServer.OVERRUN_NO_TRIMMING
	if limit>0:
		label.max_lines_visible=limit
		label.tooltip_text=label.text
	return label

func _caption(parent,value,color=Color("a2b5be")):
	return _wrap(parent,value,color,12)

func _panel(parent,color,pad:=13,edge=Color.TRANSPARENT):
	var card=host._card(parent,color,pad,true)
	card.add_theme_stylebox_override("panel",host._skin(color,7,pad,pad,edge))
	return host._box(card,true,true,false,6)

func _scroll(parent):
	var scroll=host._add(parent,ScrollContainer.new(),true,true)
	scroll.horizontal_scroll_mode=ScrollContainer.SCROLL_MODE_DISABLED
	scroll.follow_focus=true
	return scroll

func _erase(parent):
	for node in parent.get_children():
		parent.remove_child(node)
		node.queue_free()

func _switch(which:int):
	tab=which
	host._font(status,14,host.MINT)
	for i in tabs.size():host._style_button(tabs[i],i==tab)
	_erase(stage)
	rows.clear()
	split=host._add(stage,BoxContainer.new(),true,true)
	split.add_theme_constant_override("separation",13)
	menu_scroll=_scroll(split)
	left=host._box(menu_scroll,true,true,false,7)
	menu_scroll.visible=tab!=2
	info_scroll=_scroll(split)
	right=host._box(info_scroll,true,true,false,10)
	_layout()

func _row(title:String,subtitle:String,color:Color,action:Callable):
	var button=host._button(left,"",action)
	button.size_flags_horizontal=SIZE_EXPAND_FILL
	button.custom_minimum_size.y=80
	button.tooltip_text=title+"\n"+subtitle
	button.accessibility_name=title+" "+subtitle
	var content=host._box(button,true,true,false,3)
	content.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	content.offset_left=14
	content.offset_right=-14
	content.offset_top=8
	content.offset_bottom=-7
	content.mouse_filter=MOUSE_FILTER_IGNORE
	_wrap(content,title,color,12,1)
	_wrap(content,subtitle,host.TEXT,15,2)
	rows.append(button)

func _highlight(which:int):
	for i in rows.size():
		var col=TEAL if i==which else host.PANEL
		var edge=host.MINT if i==which else Color.TRANSPARENT
		rows[i].add_theme_stylebox_override("normal",host._skin(col,7,2,2,edge))
		rows[i].add_theme_stylebox_override("hover",host._skin(col.lightened(0.045),7,2,2,host.LINE))
	if which==0:menu_scroll.scroll_vertical=0
	elif which>0 and which<rows.size():_reveal(rows[which])
	_erase(right)
	info_scroll.scroll_vertical=0

func _reveal(button:Button):
	# A fresh list has no layout until containers have sorted their children.
	if not menu_scroll.size.y:await get_tree().process_frame
	if is_instance_valid(button) and button in rows and is_inside_tree():
		menu_scroll.ensure_control_visible(button)

func _count(n:int,unit:String)->String:
	return "%d %s%s"%[n,unit,"" if n==1 else "s"]

func _roles(step:Dictionary)->String:
	var names=[]
	for role in step.roles:
		var title=str(role).capitalize()
		if title not in names:names.append(title)
	return "  +  ".join(names) if names else "Planning"

func show_steps():
	_switch(0)
	status.text=_count(plan.steps.size(),"step")+"    /    "+_count(plan.preserved,"record")+" preserved"
	_caption(left,"BUILD ORDER     /     SENTENCE NUMBER")
	for i in plan.steps.size():
		var step=plan.steps[i]
		var repair=(step.request=="Repair return travel" or step.request in summary.repairs)
		_row(_step_title(step),step.request,host.AMBER if repair else host.MINT,select_step.bind(i))
	if plan.steps:select_step(selected)
	else:_wrap(right,"This plan has no separate build steps.",host.SOFT)

func _step_title(step:Dictionary)->String:
	var tag="REPAIR" if (step.request=="Repair return travel" or step.request in summary.repairs) else "SENTENCE %02d"%int(step.number)
	return tag+"     /     "+_roles(step).to_upper()

func select_step(index:int):
	if index<0 or index>=plan.steps.size():return
	selected=index
	if tab!=0:
		show_steps()
		return
	_highlight(index)
	var step=plan.steps[index]
	var header=_panel(right,host.PANEL,18)
	_caption(header,_step_title(step),host.MINT)
	_wrap(header,step.request,host.TEXT,22)
	if step.depends:
		_caption(header,"DEPENDS ON")
		var choices=host._add(header,HFlowContainer.new(),true)
		for number in step.depends:
			var target=plan.steps.find_custom(func(other):return other.number==number)
			if target>=0:
				host._button(choices,"Sentence %02d"%int(number),select_step.bind(target),false,plan.steps[target].request)
	if step.commands and step.commands!=[step.request]:
		_caption(header,"INSTRUCTIONS",host.SOFT)
		for line in step.commands:_wrap(header,line,host.MINT,15)
	_changes(right,step.diff,0,false)

func _objective(trial)->String:
	var key=str(trial.get("objective",""))
	var name=proposal.world.get("goals",{}).get(key.trim_prefix("goal."),{}).get("name","")
	return name if name else (key if key else "Playtest")

func show_tests(index:=-1):
	if index<0:index=maxi(0,_tests.find_custom(func(t):return not t.get("passed",false)))
	_switch(1)
	var count=_tests.filter(func(t):return t.get("passed",false)).size()
	status.text=("%d / %d playtests passed"%[count,_tests.size()]) if _tests else "Logic only"
	if count<_tests.size():host._font(status,14,host.RED)
	if _tests:_caption(left,"IN-GAME RUNS")
	for i in _tests.size():
		var trial=_tests[i]
		var passed=trial.get("passed",false)
		var state="PASSED" if passed else "FAILED"
		_row("%s     /     %.2f s"%[state,trial.get("ticks",0)/60.0],_objective(trial),host.MINT if passed else host.RED,_test_details.bind(i))
	_caption(left,"LOGICAL CHECKS")
	_row(_count(summary.routes.size(),"route").to_upper()+"    /    "+_count(summary.visited,"state").to_upper(),"Replay details",host.SOFT,_logic)
	_row(_count(summary.repairs.size(),"repair").to_upper()+"    /    "+_count(proposal.get("warnings",[]).size(),"warning").to_upper(),"Planner notes",host.AMBER,_notes)
	if plan.get("failed_trials",[]):
		_caption(left,"BEFORE REPAIR")
		for i in plan.failed_trials.size():
			var old=plan.failed_trials[i]
			var caption="PASSED" if old.passed else "BLOCKED"
			_row("%s     /     %.2f s"%[caption,old.ticks/60.0],_objective(old),host.AMBER,_test_details.bind(i,true))
	if _tests:_test_details(clampi(index,0,_tests.size()-1))
	else:_logic()

func _note_box(parent,title:String,items:Array,color):
	if not items:return
	var area=_panel(parent,host.PANEL,12)
	_caption(area,title,color)
	for message in items:_wrap(area,message,host.TEXT,14)

func _notes():
	_highlight(_tests.size()+1)
	_wrap(right,"Planner notes",host.TEXT,23)
	_note_box(right,"WARNINGS",proposal.get("warnings",[]),host.RED)
	_note_box(right,"REPAIRS",summary.repairs,host.AMBER)
	_note_box(right,"PLANNING",plan.notes,host.MINT)
	_note_box(right,"PREVIEW",proposal.get("notes",[]),host.SOFT)
	if right.get_child_count()==1:_wrap(right,"No additional notes for this revision.",host.SOFT)

func _logic():
	_highlight(_tests.size())
	var title=_panel(right,host.PANEL,18)
	_caption(title,"RULES AND REACHABILITY",host.MINT)
	_wrap(title,_count(summary.routes.size(),"route")+" replayed   ·   "+_count(summary.visited,"state")+" visited",host.TEXT,22)
	_wrap(title,"These checks follow game rules. In-game runs also test movement and interaction." if _tests else "These checks follow game rules. No in-game movement was tested.",host.SOFT)
	_note_box(right,"REPAIRS",summary.repairs,host.AMBER)
	for key in summary.routes:
		var path=summary.routes[key]
		var tile=_panel(right,host.PANEL,12)
		_wrap(tile,key,host.MINT,15)
		_wrap(tile,"   →   ".join(path) if path else "Available at the start",host.TEXT,14)

func _zone(id:String)->String:
	return proposal.world.zones.get(id,{}).get("name",id)

func _test_details(index:int,prior:=false):
	_highlight(_tests.size()+2+index if prior else index)
	var trial=plan.failed_trials[index] if prior else _tests[index]
	var good=trial.get("passed",false)
	var color=host.MINT if good else host.RED
	var header=_panel(right,host.PANEL,16)
	var phase="BEFORE REPAIR" if prior else "PLAYTEST"
	_caption(header,phase+"   /   "+("PASSED" if good else "FAILED"),color)
	_wrap(header,_objective(trial),host.TEXT,23)
	if trial.get("reason",""):_wrap(header,trial.reason,host.RED)
	var events=trial.get("events",[])
	var actions=trial.get("actions",[])
	var path=summary.routes.get(trial.get("objective",""),[])
	var duration=trial.get("ticks",0)/60.0
	_wrap(header,"%.2f s elapsed     ·     %.1f m walked     ·     %d legs"%[duration,trial.get("meters",0),trial.get("legs",0)],host.TEXT,16)
	if events:
		var places=[]
		var strip=host._box(header,false,true,false,2)
		for i in events.size():
			var event=events[i]
			var zone=event.start.zone
			if zone not in places:places.append(zone)
			var section=host._add(strip,ColorRect.new(),true)
			section.color=RUN_COLORS[places.find(zone)%RUN_COLORS.size()]
			section.custom_minimum_size.y=9
			section.size_flags_stretch_ratio=maxf(1.0,event.end.tick-event.start.tick)
			section.tooltip_text="%.2f–%.2f s   /   %s"%[event.start.tick/60.0,event.end.tick/60.0,_zone(zone)]
	var limit=int(trial.get("limit",plan.deadline))
	var info="Simulation time   ·   %d s limit"%limit
	if trial.get("input_changes",0)>0:info+="   ·   %d input events"%trial.input_changes
	_wrap(header,info,host.SOFT,13)
	_note_box(right,"REPAIRS",summary.repairs,host.AMBER)
	_caption(right,"ACTION LOG     /     ELAPSED TIME")
	var logbook=_panel(right,host.PANEL,12)
	var visited=[]
	for i in maxi(actions.size(),events.size()):
		var event=events[i] if i<events.size() else {}
		var row=host._box(logbook,false,true,false,9)
		var time=host._label(row,"—",host.SOFT,13)
		time.custom_minimum_size.x=69
		var where=""
		if event:
			var zone=event.start.zone
			if zone not in visited:visited.append(zone)
			time.text="%.2f s"%(event.end.tick/60.0)
			host._font(time,13,RUN_COLORS[visited.find(zone)%RUN_COLORS.size()])
			where=_zone(zone)
			if zone!=event.end.zone:where+=" → "+_zone(event.end.zone)
		else:where="Not attempted"
		var line=host._box(row,true,true,false,1)
		var action=actions[i] if i<actions.size() else event.get("action",{})
		var label=str(path[i]) if i<path.size() else str(action.get("kind","")).capitalize()+" "+str(action.get("id",""))
		var display=label
		if action.get("kind")=="prop":
			var prop=proposal.world.props.get(action.id,{})
			if prop.get("kind")=="portal":display="Travel to "+_zone(prop.to)
			elif prop.get("kind")!="pickup" and prop.has("name"):display="Use "+prop.name
		if action.get("kind")=="talk_to":
			display="Talk to "+str(proposal.world.actors.get(action.id,{}).get("name",action.id))
		_wrap(line,display,host.TEXT if event else host.SOFT,15).tooltip_text=label
		_caption(line,where)
	if not actions and not events:_wrap(logbook,"No actions recorded.",host.SOFT)

func show_changes(page:=0):
	_switch(2)
	var stats=_count(proposal.diff.size(),"change")+"    /    "+_count(plan.preserved,"record")+" preserved"
	status.text=stats
	_caption(right,"FINAL CHANGES     /     ALL REQUESTS AND REPAIRS")
	_changes(right,proposal.diff,page,true)

func _select_page(page:int):
	var step=plan.steps[selected]
	for item in right.get_children().slice(1):
		right.remove_child(item)
		item.queue_free()
	_changes(right,step.diff,page,false)
	info_scroll.scroll_vertical=0

func _changes(parent,diff:Array,page:int,all:bool):
	if not diff:
		_wrap(parent,"This step leaves the current draft unchanged.",host.SOFT)
		return
	var start=page*PAGE
	var end=mini(start+PAGE,diff.size())
	if diff.size()>PAGE:
		var nav=host._box(parent,false,true)
		host._label(nav,"Changes %d–%d of %d"%[start+1,end,diff.size()],host.SOFT,13,true)
		var fn=show_changes if all else _select_page
		if start>0:host._button(nav,"Previous",fn.bind(page-1))
		if end<diff.size():host._button(nav,"Next",fn.bind(page+1))
	for change in diff.slice(start,end):
		var entry=_panel(parent,host.PANEL,14)
		var label=change.field
		if label=="Add":label="New record"
		elif label=="Remove":label="Removed"
		var row=host._box(entry,false,true)
		host._label(row,change.record,host.TEXT,16,true).tooltip_text=change.record
		host._label(row,label,host.SOFT,13)
		if change.field=="Add" and change.after is Dictionary:
			_record(entry,change.after)
		else:
			if change.before!=null:_value(entry,change.before,false)
			if change.after!=null:_value(entry,change.after,true)

func _record(entry,item:Dictionary):
	# Show the authored intent first. Keep every field available for review.
	var line=host._box(entry,false,true)
	var name=str(item.get("name",item.get("text","New record")))
	var kind=str(item.get("kind",item.get("style",""))).capitalize()
	var color=str(item.get("color",""))
	if color.is_valid_html_color():
		var patch=host._add(line,ColorRect.new())
		patch.custom_minimum_size=Vector2(15,15)
		patch.size_flags_vertical=SIZE_SHRINK_CENTER
		patch.color=Color.from_string(color,host.MINT)
		patch.tooltip_text=color
	var parts=[name]
	if kind:parts.append(kind)
	if item.has("zone"):parts.append(_zone(item.zone))
	if item.has("pos"):parts.append("(%s, %s)"%[item.pos[0],item.pos[1]])
	_wrap(line,"   ·   ".join(parts),host.MINT,16,3)
	var raw=host._box(entry,true,true)
	var toggle=host._button(line,"Show data",_toggle_data.bind(raw))
	raw.set_meta("toggle",toggle)
	raw.set_meta("source",item)
	raw.hide()
	if item.has("steps") and item.steps is Array:
		for i in mini(10,item.steps.size()):
			var step=item.steps[i]
			if step is Dictionary:_wrap(entry,"%02d    %s"%[i+1,step.get("label",step.get("on",""))],host.TEXT,14)
		if item.steps.size()>10:_caption(entry,"Show data for the remaining steps.")

func _toggle_data(panel:Control):
	if not panel.get_child_count():_value(panel,panel.get_meta("source"),true)
	panel.visible=not panel.visible
	panel.get_meta("toggle").text="Hide data" if panel.visible else "Show data"

func _value(parent,value,adding:bool):
	var row=host._box(parent,false,true,false,10)
	var color=host.MINT if adding else host.RED
	var icon=host._label(row,"+" if adding else "−",color,17)
	icon.size_flags_vertical=SIZE_SHRINK_BEGIN
	var data=JSON.stringify(value,"",true,true)
	if data.length()<=460:
		_wrap(row,data,color,14)
	else:
		# Full raw value in an independently scrollable, read-only text control.
		var box=host._add(row,TextEdit.new(),true)
		box.custom_minimum_size.y=150
		box.editable=false
		box.wrap_mode=TextEdit.LINE_WRAPPING_BOUNDARY
		host._font(box,13,color)
		box.add_theme_color_override("font_readonly_color",color)
		box.text=JSON.stringify(value,"  ",true,true)

func _input(event):
	if closing or not visible or not event is InputEventKey or not event.pressed:return
	if event.keycode==KEY_ESCAPE:
		get_viewport().set_input_as_handled()
		dismiss()

func _apply():
	if closing or apply_button.disabled or plan.get("blocked",true):return
	if not is_same(host.pending,proposal):return
	dismiss()
	host._accept()

func revise():
	if closing:return
	dismiss()
	if is_same(host.pending,proposal):
		host._discard()
		host.input.grab_focus()

func dismiss():
	if closing:return
	closing=true
	if host.plan_board==self:host.plan_board=null
	if is_instance_valid(previous) and previous.is_visible_in_tree():previous.grab_focus()
	hide()
	queue_free()
