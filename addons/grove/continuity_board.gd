@tool
extends Control
## Read-only review over one saved or pending world. No scan during normal edits.
const Query=preload("res://addons/grove/continuity.gd")
const PAGE=40
const NAMES={"actors":"Character","props":"Object","dialogue":"Dialogue","zones":"Zone","quests":"Quest","goals":"Goal","flags":"Flag","stages":"Stage","facts":"Fact","memory":"Decision","items":"Item","factions":"Faction","enemies":"Enemy"}
const BLUE=Color("a7cafe")
const LILAC=Color("d1b5ff")
var host
var previous
var command:LineEdit
var body
var status
var title
var caption
var count
var rows
var list
var pager
var page_info
var prev
var next
var detail
var details
var jump
var trace
var buttons={}
var seen=[]
var go_back
var report:Dictionary={}
var page=0
var selected=-1
var buttons_by_id={}
var indexed={}
var path=[]

func open(editor,text:String,result:Dictionary={}):
	host=editor
	previous=get_viewport().gui_get_focus_owner()
	host.full_screen.hide()
	var sheet=host._card(self,host.INK,17)
	sheet.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	var frame=host._box(sheet,true,true,true,12)
	var bar=host._box(frame,false,true,false,12)
	host._label(bar,"GROVE",host.MINT,16)
	host._label(bar,"/    Continuity",host.TEXT,20,true)
	status=host._label(bar,"DRAFT" if host.pending else "SAVED",host.AMBER if host.pending else host.MINT,13)
	host._button(bar,"Back to review" if host.pending else "Back to scene",dismiss,false,"Esc")
	var tools=host._box(frame)
	go_back=host._button(tools,"Previous",_back)
	command=host._add(tools,LineEdit.new(),true)
	host._entry(command)
	command.accessibility_name="English continuity query"
	command.placeholder_text="Trace impact of props.ledger up to 5 steps."
	command.clear_button_enabled=true
	command.text_submitted.connect(run)
	host._button(tools,"Run query",func():run(command.text),true)
	var tabs=host._add(frame,HFlowContainer.new(),true)
	tabs.add_theme_constant_override("h_separation",6)
	for option in [["audit","Consistency","Review continuity."],["memory","Project memory","Recall project memory."],["impact","Trace selection","Trace impact of it."],["pending","Pending impact","Review pending impact."]]:
		var btn=host._button(tabs,option[1],run.bind(option[2]),false,option[2])
		buttons[option[0]]=btn
		btn.disabled=(option[0]=="pending" and not host.pending) or (option[0]=="impact" and not host.focus)
	body=host._add(frame,BoxContainer.new(),true,true)
	body.add_theme_constant_override("separation",14)
	var left=panel(body)
	title=host._label(left,"",host.TEXT,23,true)
	caption=_wrap(left,"",host.SOFT,14)
	caption.max_lines_visible=3
	var strip=host._box(left)
	count=host._label(strip,"",host.MINT,12,true)
	pager=host._box(strip)
	prev=host._button(pager,"‹",_move.bind(-1),false,"Previous results")
	page_info=host._label(pager,"",host.TEXT,13)
	next=host._button(pager,"›",_move.bind(1),false,"Next results")
	list=scroll(left)
	rows=host._box(list,true,true,false,6)
	var right=panel(body)
	var location=host._box(right)
	host._label(location,"INSPECT",host.MINT,12)
	host._label(location,editor._world().get("title",""),host.SOFT,13,true).horizontal_alignment=HORIZONTAL_ALIGNMENT_RIGHT
	detail=scroll(right)
	details=host._box(detail,true,true,false,9)
	var actions=host._box(right)
	trace=host._button(actions,"Trace from here",_trace)
	jump=host._button(actions,"Open record",_jump,true)
	host._label(frame,"Read-only   /   "+("Return to review to apply or discard your changes." if host.pending else "Explore links without editing the world. Select a result to follow its path."),host.SOFT,13,true)
	resized.connect(_layout)
	_layout()
	run(text,result)
	command.grab_focus()
	command.caret_column=command.text.length()

func _layout():
	body.vertical=size.x<780
	body.get_child(0).size_flags_stretch_ratio=1.2 if body.vertical else 1.38

func panel(parent):
	var card=host._card(parent,host.PANEL,14,true,true)
	card.add_theme_stylebox_override("panel",host._skin(host.PANEL,9,15,15,host.LINE))
	return host._box(card,true,true,true,9)

func _wrap(parent,value,color,px=14):
	var line=host._label(parent,str(value),color,px,true)
	line.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
	line.text_overrun_behavior=TextServer.OVERRUN_NO_TRIMMING
	line.tooltip_text=str(value)
	return line

func scroll(parent):
	var box=host._add(parent,ScrollContainer.new(),true,true)
	box.horizontal_scroll_mode=ScrollContainer.SCROLL_MODE_DISABLED
	box.follow_focus=true
	return box

func clear(parent):
	for node in parent.get_children():
		parent.remove_child(node)
		node.queue_free()

func run(text:String,result:Dictionary={},back=false):
	text=text.strip_edges()
	if not back and text and (not seen or seen[-1]!=text):
		seen.append(text)
		if seen.size()>32:seen.pop_front()
	go_back.disabled=seen.size()<2
	command.text=text if not text.contains("\n") else ""
	command.placeholder_text="Return to the scene to edit a rehearsal." if text.contains("\n") else "Trace impact of props.ledger up to 5 steps."
	if not result:result=Query.query(text,host._world(),host.focus,host.db.world if host.pending else {})
	if not result:result={"error":"Enter a review query. Use the scene editor for changes."}
	report=result
	for key in buttons:host._style_button(buttons[key],key==report.get("kind",""))
	title.text=report.get("title","Check the request")
	title.tooltip_text=title.text
	caption.text=report.get("error",report.get("summary",""))
	caption.tooltip_text=caption.text
	caption.add_theme_color_override("font_color",host.AMBER if report.has("error") else host.SOFT)
	indexed.clear()
	for row in report.get("rows",[]):indexed[row.key]=row
	page=0
	_render()

func _back():
	if seen.size()<2:return
	seen.pop_back()
	run(seen[-1],{},true)

func _move(delta):
	page=clampi(page+delta,0,maxi(0,(report.get("rows",[]).size()-1)/PAGE))
	_render()

func _tint(row):
	if report.get("kind","")=="audit":return host.AMBER
	if row.get("protected",false) or row.get("kind","") in ["missing","changed","warning","error"]:return host.AMBER
	match row.key.get_slice(".",0):
		"facts","memory":return LILAC
		"flags","stages","dialogue":return BLUE
	return host.MINT

func _render():
	clear(rows)
	buttons_by_id.clear()
	list.scroll_vertical=0
	var data=report.get("rows",[])
	var start=page*PAGE
	var total=report.get("total",data.size())
	var end=mini(start+PAGE,data.size())
	var clipped=report.get("truncated",false)
	count.text=("%d–%d  /  %d"%[start+1,end,total] if data else "NO RESULTS")+("    ·    PARTIAL VIEW" if clipped else "")
	if report.get("kind")=="rehearsal" and clipped:count.text="LAST %d OF %d STEPS"%[data.size(),total]
	count.add_theme_color_override("font_color",host.AMBER if clipped else host.MINT)
	pager.visible=data.size()>PAGE
	page_info.text="%d / %d"%[page+1,ceili(float(data.size())/PAGE)]
	prev.disabled=page==0
	next.disabled=end==data.size()
	for index in range(start,end):
		var row=data[index]
		var tint=_tint(row)
		var button=host._button(rows,"",select.bind(index),false,row.key+"\n"+row.reason)
		button.accessibility_name=row.key+" "+row.reason
		button.custom_minimum_size.y=68
		button.size_flags_horizontal=host.FILL
		buttons_by_id[index]=button
		var strip=host._box(button,false,true,true,12)
		strip.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
		strip.offset_left=10
		strip.offset_right=-12
		var label=NAMES.get(row.key.get_slice(".",0),"Record")
		var badge=host._label(strip,label.to_upper(),tint,12)
		badge.custom_minimum_size.x=86
		var words=host._box(strip,true,true,true,3)
		words.alignment=BoxContainer.ALIGNMENT_CENTER
		host._label(words,row.key,host.TEXT,16,true)
		host._label(words,row.reason,host.SOFT,13,true)
		if report.get("kind")=="rehearsal" and row.has("step"):host._label(strip,"Step "+str(row.step),host.SOFT,12)
		elif row.get("protected",false):host._label(strip,"protected",host.AMBER,12)
		elif row.depth>0:host._label(strip,"%d step%s"%[row.depth,"" if row.depth==1 else "s"],host.SOFT,12)
		_ignore(strip)
	if not data:
		_wrap(rows,"Try “Recall project memory.” or trace a record by its ID." if report.has("error") else "No matching entries in this view.",host.SOFT,15)
	select(start if data else -1)

func _ignore(node):
	node.mouse_filter=Control.MOUSE_FILTER_IGNORE
	for child in node.get_children():_ignore(child)

func _record(key:String,w:Dictionary):
	var group=key.get_slice(".",0)
	var id=key.get_slice(".",1)
	if group=="facts":return w.get("lore",{}).get("facts",{}).get(id,{})
	if group in host.Graph.TABLES or group=="memory":return w.get(group,{}).get(id,{})
	return {}

func _excerpt(record):
	if not record is Dictionary:return ""
	for field in ["text","value","description","role","name"]:
		if record.get(field) is String and record[field]:return record[field].left(420)
	return ""

func select(index:int):
	selected=index
	if buttons_by_id.has(index):list.ensure_control_visible(buttons_by_id[index])
	for i in buttons_by_id:
		var btn=buttons_by_id[i]
		var active=i==index
		btn.add_theme_stylebox_override("normal",host._skin(Color("21413d") if active else host.LIGHT,6,7,5,host.MINT if active else Color.TRANSPARENT))
		btn.add_theme_stylebox_override("hover",host._skin(host.LINE,6,7,5,host.MINT if active else host.SOFT))
	clear(details)
	detail.scroll_vertical=0
	path.clear()
	trace.disabled=true
	jump.disabled=true
	if index<0:
		_wrap(details,"Choose a starting point",host.TEXT,21)
		_wrap(details,"Select a record in the scene, then trace its impact here. You can also ask about a record directly using its stable ID.",host.SOFT,15)
		if host.focus:host._button(details,"Trace selection",run.bind("Trace impact of it."))
		return
	var row=report.rows[index]
	var key=row.key
	var group=key.get_slice(".",0)
	var obj=_record(key,host._world())
	var old=_record(key,host.db.world)
	jump.disabled=not (obj and group in host.Graph.TABLES)
	trace.disabled=not (obj or group in ["flags","stages"])
	# Each witness belongs to one revision. Never combine edges from both
	# drafts to invent a path that only exists in their union.
	if row.has("route"):path.assign(row.route)
	elif not key.begins_with("memory.") and row.via and row.via!=key:path.assign([row.via,key])
	_wrap(details,key,host.TEXT,22)
	_wrap(details,row.reason,_tint(row),15)
	if path.size()>1:
		var side={"before":"    /    SAVED","after":"    /    DRAFT","both":"    /    BOTH VERSIONS"}.get(row.get("version",""),"")
		host._label(details,"LINKED RECORDS"+side,host.SOFT,12,true)
		var chain=host._box(details,true,true,false,3)
		for i in path.size():
			var k=path[i]
			var meta=indexed.get(k,{"key":k})
			var part=host._box(chain,false,true,false,10)
			host._label(part,"%02d"%(i+1),host.SOFT,12)
			host._label(part,NAMES.get(k.get_slice(".",0),"Record"),_tint(meta),13).custom_minimum_size.x=79
			var link=host._button(part,k,_follow.bind(k),k==key,k+"\n"+meta.get("reason",""))
			link.clip_text=true
			link.size_flags_horizontal=host.FILL
			if k==key:
				link.disabled=true
				link.add_theme_color_override("font_disabled_color",host.TEXT)
				link.add_theme_stylebox_override("disabled",host._skin(Color("21413d"),6,10,6,host.MINT))
			elif not _record(k,host._world()) and k.get_slice(".",0) not in ["flags","stages"]:link.disabled=true
	if obj is Dictionary and obj.get("zone",""):
		host._label(details,"SCENE    /    "+host._world().zones[obj.zone].name,host.MINT,12,true)
	if host.pending and old and _excerpt(old)!=_excerpt(obj):
		_quote("SAVED",_excerpt(old),host.SOFT)
	var content=_excerpt(obj)
	if content and (group!="memory" or report.get("kind") in ["pending","impact"]):_quote("DRAFT" if host.pending else "SAVED",content,host.TEXT)
	if group=="facts" and obj:
		_wrap(details,"Source   "+obj.source,host.SOFT,13)
		_wrap(details,"Branch   "+str(obj.branch),host.SOFT,13)
	if group=="memory" and obj and obj.watch:
		host._label(details,"WATCHED RECORDS",host.SOFT,12)
		for watched in obj.watch:
			var open_watch=host._button(details,watched,_follow.bind(watched),false,watched)
			open_watch.clip_text=true
			open_watch.disabled=not _record(watched,host._world())
	if row.get("zone",""):_wrap(details,"Player scene   "+host._world().zones[row.zone].name,host.MINT,14)
	if row.get("path","") and row.path!=key and row.path not in row.reason:_wrap(details,row.path,host.SOFT,13)

func _quote(label:String,value:String,color):
	if not value:return
	var panel=host._box(host._card(details,host.INK,11,true),true,true,false,5)
	host._label(panel,label,host.SOFT,12)
	_wrap(panel,value,color,15)

func _follow(key):
	run("Trace impact of "+key+" up to 5 steps.")

func _trace():
	if selected>=0 and not trace.disabled:_follow(report.rows[selected].key)

func _jump():
	if jump.disabled or selected<0:return
	var key=report.rows[selected].key
	dismiss()
	host.force_details=true
	host._layout()
	host._select(key.get_slice(".",0),key.get_slice(".",1))
	host.stage.frame_selected()

func dismiss():
	host.continuity_board=null
	host.full_screen.show()
	if is_instance_valid(previous) and previous.is_visible_in_tree():previous.grab_focus()
	hide()
	queue_free()

func _input(event):
	if not is_visible_in_tree() or not event is InputEventKey or not event.pressed or event.echo:return
	if event.keycode==KEY_ESCAPE:
		get_viewport().set_input_as_handled()
		dismiss()

