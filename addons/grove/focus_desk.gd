@tool
extends Control
## Reuse Studio's visual language and 3D viewport. The index never becomes db.world.
const Session=preload("res://addons/grove/focus_session.gd")
const Plan=preload("res://addons/grove/focus_plan.gd")
const Words=preload("res://addons/grove/focus_english.gd")
const FocusStore=preload("res://addons/grove/focus_store.gd")
const ModelEyes=preload("res://addons/grove/model_eyes.gd")
const ModelJobs=preload("res://addons/grove/model_jobs.gd")
const Stage=preload("res://addons/grove/stage.gd")
const Atlas=preload("res://addons/grove/focus_atlas.gd")
const PageMap=preload("res://addons/grove/partition_map.gd")
const Parts=preload("res://runtime/partitions.gd")
const Bake=preload("res://addons/grove/bake.gd")
const MINT=Color("87e4c2")
const INK=Color("0d1419")
const PANEL=Color("162026")
const LINE=Color("31444b")
const WHITE=Color("eff4f3")
const AMBER=Color("ffca7d")
const SOFT=Color("a4b9bf")
const RED=Color("ff9a85")
const SIZE=60
const BIG=4*1024*1024
var host
var session=Session.new()
var source=""
var destination_revision=""
var desk_ready=false
var stage=Stage.new()
var atlas=Atlas.new()
var grid=PageMap.new()
var info=RichTextLabel.new()
var tree=Tree.new()
var search=LineEdit.new()
var input=TextEdit.new()
var revision=preload("res://addons/grove/revision.gd").new()
var live_stream=preload("res://addons/grove/live_stream.gd").new()
var jobs=ModelJobs.new()
var jobs_card:PanelContainer
var jobs_box:VBoxContainer
var job_clock=Timer.new()
var _active_job_id := 0
var _exclusive_locked := false
var live_reply:RichTextLabel
var ai_label=Label.new()
var place=OptionButton.new()
var hint=Label.new()
var status=Label.new()
var title=Label.new()
var results=Label.new()
var scope=Label.new()
var usage=Label.new()
var nameplate=Label.new()
var nav=[]
var left
var right
var back_btn
var commit
var discard
var redo
var undo
var play_btn
var add_btn
var send
var ai_btn
var manage_usage
var samples
var menu
var page_prev
var page_next
var offset=0
var locked=false
var filling=false
var tab=0
var narrow_list=false
var error=""
var lens:
	get:return session.lens

static func preferences(path:String)->Dictionary:
	var config=ConfigFile.new()
	var id=ProjectSettings.globalize_path(path).sha256_text()
	if config.load("user://grove-focus.cfg")==OK:
		var value=config.get_value("windows",id,{})
		if value is Dictionary:return value
	return {}

static func save_options(path:String,opts:Dictionary,mode:String)->String:
	var file="user://grove-focus.cfg"
	var config=ConfigFile.new()
	if FileAccess.file_exists(file) and config.load(file)!=OK:return "Could not read local editor preferences."
	var data=opts.duplicate()
	data.mode=mode
	config.set_value("windows",ProjectSettings.globalize_path(path).sha256_text(),data)
	return "" if config.save(file)==OK else "Editor preferences could not be saved."

func _notification(what:int):
	if what == NOTIFICATION_PREDELETE and jobs:
		jobs.dispose()

func _ready():
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var panel=host._card(self,INK,0)
	panel.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var base=host._box(panel,true,true,true,2)
	var top=host._box(host._card(base,PANEL,8),false,true)
	host._label(top,"  GROVE   /   FOCUS  ",MINT,15)
	menu=host._add(top,MenuButton.new())
	menu.text="Project ▾"
	host._style_button(menu)
	for item in ["Full editor","Export editable copy…","Reload from disk","Open specialist configuration","Focused editing guide","AI setup"]:
		menu.get_popup().add_item(item)
	menu.get_popup().id_pressed.connect(_file)
	undo=host._button(top,"Undo",_travel.bind(true))
	redo=host._button(top,"Redo",_travel.bind(false))
	host._label(top,"",WHITE,15,true,title)
	title.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
	host._button(top,"Objects",_toggle)
	play_btn=host._button(top,"▶   Play",_play,true)
	var row=host._box(base,false,true,true,2)
	left=host._card(row,PANEL,10,false,true)
	var out=host._box(left,true,true,true)
	var header=host._box(out,false,true)
	host._label(header,"OBJECTS",MINT,12,true)
	add_btn=host._button(header,"+  Object",_create)
	search.placeholder_text="Search across zones"
	search.clear_button_enabled=true
	host._entry(host._add(out,search,true))
	search.text_changed.connect(_find)
	search.text_submitted.connect(func(_s):
		if tree.get_root() and tree.get_root().get_first_child():
			_choose(tree.get_root().get_first_child().get_metadata(0)))
	host._add(out,tree,true,true)
	tree.hide_root=true
	tree.allow_reselect=true
	tree.add_theme_constant_override("v_separation",8)
	tree.add_theme_stylebox_override("panel",host._skin(INK,5,4,4))
	tree.add_theme_color_override("font_color",WHITE)
	tree.add_theme_color_override("font_selected_color",MINT)
	for k in ["selected","selected_focus","hovered_selected","hovered_selected_focus"]:
		tree.add_theme_stylebox_override(k,host._skin(Color("23443e"),4))
	tree.item_selected.connect(_picked)
	var pager=host._box(out)
	page_prev=host._button(pager,"‹",_page.bind(-1))
	host._label(pager,"",SOFT,12,true,results)
	results.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
	page_next=host._button(pager,"›",_page.bind(1))
	var center=host._box(row,true,true,true,2)
	var modes=host._box(host._card(center,PANEL,6),false,true,false,4)
	host._add(modes,place,true)
	host._style_button(place)
	place.fit_to_longest_item=false
	place.clip_text=true
	place.item_selected.connect(func(i):_zone(place.get_item_metadata(i)))
	for view in ["Atlas","Cells","3D"]:
		nav.append(host._button(modes,view,_view.bind(nav.size())))
	host._button(modes,"Frame",_frame)
	for section in [atlas,grid,stage]:
		host._add(center,section,true,true)
		section.custom_minimum_size=Vector2(80,106)
		section.hide()
	atlas.chosen.connect(_zone)
	grid.chosen.connect(_cell)
	stage.picked.connect(func(t,id):if t in Plan.PLACED:_choose(Plan.ref_key(t,id)))
	var control=host._box(host._card(center,PANEL,9),true,true,false,6)
	jobs_card=host._card(control,INK,6,true)
	jobs_box=host._box(jobs_card,true,true,false,4)
	jobs_card.hide()
	var label=host._box(control)
	host._label(label,"",MINT,13,true,scope)
	samples=host._add(label,MenuButton.new())
	samples.text="Examples ▾"
	host._style_button(samples)
	samples.get_popup().id_pressed.connect(_example)
	input.wrap_mode=TextEdit.LINE_WRAPPING_BOUNDARY
	input.placeholder_text="Focus on an object or describe a change..."
	host._entry(host._add(control,input,true))
	input.gui_input.connect(_shortcut)
	live_reply=host._add(control,RichTextLabel.new(),true)
	live_stream.attach(live_reply)
	var bar=host._box(control)
	host._label(bar,"",SOFT,12,false,ai_label)
	ai_btn=host._button(bar,"AI setup",func():host._ai_setup())
	manage_usage=host._button(bar,"Manage usage",func():OS.shell_open("https://chatgpt.com/settings/usage"))
	manage_usage.hide()
	host._label(bar,"",SOFT,12,true,hint)
	send=host._button(bar,"Preview",_submit,true)
	revision.setup(host,bar,func(request):_run(request.text,1,request))
	discard=host._button(bar,"Discard",_discard)
	commit=host._button(bar,"Apply",_accept,true)
	add_child(job_clock)
	job_clock.timeout.connect(_tick_jobs)
	jobs.setup(_run_job,func():return [host._configured_provider(),host.ai_model],host.jobs.prefs_path)
	jobs.max_concurrent=host.jobs.max_concurrent
	jobs.changed.connect(_sync_jobs)
	host.model.text_delta.connect(_on_model_delta)
	host.model.thinking_delta.connect(_on_model_thinking)
	right=host._card(row,PANEL,12,false,true)
	var review=host._box(right,true,true,true)
	host._label(review,"",MINT,12,true,nameplate)
	host._add(review,info,true,true)
	info.selection_enabled=true
	info.add_theme_constant_override("line_separation",5)
	info.meta_clicked.connect(_meta)
	var foot=host._box(host._card(base,PANEL,6),false,true)
	host._label(foot,"",SOFT,12,true,status)
	host._label(foot,"",MINT,12,false,usage)
	resized.connect(_layout)
	desk_ready=true
	_initialize()
	call_deferred("_layout")

func _initialize():
	title.text=lens.world.title
	place.clear()
	for id in lens.world.zones:
		place.add_item(lens.world.zones[id].name)
		place.set_item_metadata(place.item_count-1,id)
	atlas.set_world(lens)
	_find("")
	_view(0 if lens.world.zones.size()>1 else 1)
	_report("Pick a zone or search objects. No pages loaded yet." if source=="" else "Preview only. Current project is unchanged.",AMBER if source else SOFT)

func _layout():
	if not desk_ready:return
	left.custom_minimum_size.x=224 if size.x>1100 else 184
	right.custom_minimum_size.x=286 if size.x>1160 else 226
	left.visible=(not narrow_list if size.x>=958 else narrow_list)
	right.visible=not left.visible or size.x>=958
	title.visible=size.x>=834
	usage.visible=size.x>=840 and session.options.stats
	input.custom_minimum_size.y=86 if size.y>674 else 60
	hint.visible=size.x>=1060
	undo.visible=size.x>=680
	redo.visible=undo.visible

func _toggle():
	narrow_list=not narrow_list
	_layout()

func _report(message:String,tint:Color=SOFT):
	status.text="  "+message.get_slice("\n",0)
	status.tooltip_text=message
	status.add_theme_color_override("font_color",tint)

func _fail(message:String):
	_report(message,RED)
	error=message
	_details()

func _text(value:String,tint:Color=WHITE,px:int=14):
	info.push_color(tint)
	info.push_font_size(px)
	info.add_text(value+"\n")
	info.pop()
	info.pop()

func _link(title_text:String,action:String):
	info.push_color(MINT)
	info.push_meta(action)
	info.add_text(title_text)
	info.pop()
	info.pop()
	info.newline()

func _meta(action):
	if locked:return
	match action:
		"full":_file(0)
		"guide":_file(4)
		"frame":_frame()
		"overview":_view(0)
		"cache":_run("Clear editor cache.")
		"edit":input.grab_focus()

func _units(n:float)->String:
	return "%.2f MiB"%(n/1048576.0) if n>=1048576 else "%.1f KiB"%(n/1024.0)

func _exit_tree():
	if host and is_instance_valid(host.model):
		if host.model.text_delta.is_connected(_on_model_delta): host.model.text_delta.disconnect(_on_model_delta)
		if host.model.thinking_delta.is_connected(_on_model_thinking): host.model.thinking_delta.disconnect(_on_model_thinking)

func _on_model_delta(delta:String):
	if _exclusive_locked: return
	var wj := jobs.watched_job()
	if not wj.is_empty() and wj.status == "running" and not wj.call_ctx.get("cancelled",false):
		var ctx:Array = wj.get("stream_ctx",[{},{}])
		wj.live.add_text(delta,ctx[0],ctx[1])

func _on_model_thinking(delta:String):
	if _exclusive_locked: return
	var wj := jobs.watched_job()
	if not wj.is_empty() and wj.status == "running" and not wj.call_ctx.get("cancelled",false):
		wj.live.add_thinking(delta)

func _revising_job() -> bool:
	return not jobs.revising_for(session.pending).is_empty()

func _tick_jobs():
	if not jobs.has_active():
		job_clock.stop()
		return
	_sync_jobs()

func _sync_jobs():
	locked = _exclusive_locked or jobs.has_active()
	if jobs.has_active():
		if job_clock.is_stopped(): job_clock.start(1.0)
	elif not job_clock.is_stopped():
		job_clock.stop()
	ModelJobs.render_strip(host, jobs_box, jobs, _active_job_id, {
		"watch": func(id:int): jobs.watch(id, live_reply),
		"stop": _stop_job,
		"review": func(id:int): _open_job_review(jobs.find(id)),
		"discard": _discard_job,
		"retry": _retry_job,
		"dismiss": func(id:int): jobs.remove(id, live_reply)
	})
	_details()

func _details():
	var stats=lens.stats()
	var is_draft=not session.pending.is_empty()
	var importing=not source.is_empty()
	var has_jobs=jobs.has_active()
	var revising=_exclusive_locked or _revising_job()
	var hold=_exclusive_locked or is_draft or importing
	var job_hold=hold or has_jobs
	var id=session.preview_id()
	var o=session.options
	usage.text="%d / %d cached    ·    %d reads    ·    %d evictions  "%[stats.resident,stats.capacity,stats.reads,stats.evictions]
	usage.visible=o.stats and size.x>=840
	menu.disabled=job_hold
	undo.disabled=hold or session.store.history.is_empty()
	redo.disabled=hold or session.store.future.is_empty()
	play_btn.disabled=hold
	add_btn.disabled=hold
	commit.visible=is_draft or importing
	discard.visible=commit.visible or _exclusive_locked or has_jobs
	commit.text="Use copy" if importing else "Apply"
	discard.text="Cancel" if importing or (_exclusive_locked or (has_jobs and not is_draft)) else "Discard"
	commit.disabled=revising
	discard.disabled=revising and not has_jobs and not host.model.correction.is_connected(live_stream.correction)
	revision.sync(session.pending,revising)
	if not locked:
		live_stream.clear()
		if is_instance_valid(live_reply) and live_reply.visible:
			live_reply.text=""
			live_reply.hide()
	send.visible=not commit.visible
	send.disabled=_exclusive_locked
	input.editable=not hold
	place.disabled=_exclusive_locked or is_draft
	search.editable=not _exclusive_locked and not is_draft
	samples.disabled=hold
	ai_btn.disabled=job_hold
	var active_ai = host._configured_provider() if host else ""
	if active_ai != "":
		ai_label.text = host.ai_label.text
	else:
		ai_label.text = "Offline commands" if host.no_provider_mode == host.NoProviderMode.OFFLINE_FALLBACK else "No AI connected"
	manage_usage.visible = active_ai == "chatgpt"
	hint.text="Ctrl / Cmd + Enter" if not hold else ""
	nameplate.text="REVIEW IMPORT" if importing else ("REVIEW CHANGE" if is_draft else "FOCUSED EDITOR")
	var sel=Plan.split_ref(id)
	var label_kind={"props":"Object","actors":"Character","enemies":"Enemy"}.get(sel.get("table",""),"Record")
	scope.text="Import editable copy" if importing else (label_kind+" / "+sel.id if sel.get("id","") else "Zone / "+lens.world.zones[session.zone].name)
	input.placeholder_text="Try \"Color it amber\" or \"Make it a blue lantern\"" if id else "Find an object by name, then describe your edit."
	var popup=samples.get_popup()
	popup.clear()
	for phrase in _phrases():popup.add_item(phrase)
	info.clear()
	if error:
		_text("Needs attention",RED,16)
		_text(error+"\n",WHITE,13)
	if importing:
		_text(lens.world.title,WHITE,20)
		_text("Use copy replaces your active project. Cancel keeps it unchanged.\n",AMBER,14)
	if is_draft:
		_text("%d changed field%s"%[session.pending.diff.size(),"" if session.pending.diff.size()==1 else "s"],WHITE,18)
		for note in session.pending.get("notes",[]): _text(note,AMBER,13)
		var vr:Dictionary=session.pending.get("visual_review",{})
		var vr_pics:=int(vr.get("pictures",0))
		var vr_notes:Array=vr.get("notes",[])
		var vr_note:=str(vr.get("note",""))
		if vr_pics>0 or not vr_notes.is_empty() or not vr_note.is_empty():
			_text("\nVISUAL REVIEW",MINT if vr_pics>0 else AMBER,12)
			if vr_pics>0:
				var vr_passes:=int(vr.get("passes",0))
				_text("Sent %d %s across %d %s."%[vr_pics,"picture" if vr_pics==1 else "pictures",vr_passes,"pass" if vr_passes==1 else "passes"],WHITE,13)
				var vr_changes:Array=vr.get("changes",[])
				if not vr_changes.is_empty():
					_text("Changed after seeing pictures:",SOFT,13)
					for line in vr_changes: _text("• "+str(line),WHITE,13)
				elif vr.get("inspected",false):
					_text("No further changes needed after inspecting the preview.",SOFT,13)
			for msg in vr_notes:
				if str(msg): _text(str(msg),AMBER,13)
			if vr_note and vr_note not in vr_notes: _text(vr_note,AMBER,13)
		for change in session.pending.diff:
			_text("\n"+change.record,SOFT,12)
			_text(change.field.capitalize(),MINT,14)
			if change.before!=null:_text("− "+host._short_value(change.before),RED,13)
			if change.after!=null:_text("+ "+host._short_value(change.after),WHITE,13)
		_text("\nApply checks pages one at a time. Switch to Full editor for save migration.",AMBER,13)
	elif session.selected:
		var cur=Plan.split_ref(session.selected)
		var obj=session.mounted.get(cur.id,lens.world.props[cur.id]) if cur.table=="props" else lens.world.get(cur.table,{}).get(cur.id,{})
		_text(str(obj.get("name",cur.id)),WHITE,19)
		_text(cur.table+"."+cur.id,SOFT,12)
		var subtitle=str(obj.get("kind",obj.get("role",cur.table))).capitalize()
		var zname=lens.world.zones.get(obj.get("zone",""),{}).get("name",str(obj.get("zone","")))
		_text(subtitle+"   ·   "+zname,WHITE,14)
		var pos=obj.get("pos",[0,0])
		_text("X %s    Z %s"%[pos[0],pos[1]],SOFT,13)
		if obj.has("color"):_text("Color   "+str(obj.color),WHITE,14)
		if obj.has("hp"):_text("HP %s   ·   Damage %s"%[obj.hp,obj.get("damage",0)],WHITE,14)
		if obj.has("finish"):_text("Finish   "+obj.finish.pattern,MINT,14)
		if obj.has("text"):_text("\n"+str(obj.text).left(164)+("…" if obj.text.length()>164 else ""),SOFT,13)
		_link("Frame selection","frame")
	else:
		_text("World index",WHITE,19)
		_text("%d zones    ·    %d objects"%[lens.world.zones.size(),stats.objects],WHITE,14)
		_text("%d object pages"%stats.total_pages,SOFT,14)
		_text("\nSelect a zone to see its cells. Select a cell to load nearby objects.",SOFT,14)
		if not importing:
			_text("\nTRY IN ENGLISH",MINT,12)
			_text("\n".join(_phrases().slice(0,3)),WHITE,13)
	if o.stats:
		_text("\nEDITOR CACHE",MINT,12)
		_text("%d / %d pages   ·   %s"%[stats.resident,stats.capacity,_units(stats.bytes)],WHITE,15)
		_text("%d reads   ·   %d hits   ·   %d evictions"%[stats.reads,stats.hits,stats.evictions],SOFT,13)
		_text("Index and shared data   "+_units(stats.catalog_bytes+stats.manifest_bytes),SOFT,13)
		_text("Preview   %d / %d objects   ·   %d m"%[session.mounted.size(),o.limit,o.radius],WHITE,13)
		_text("Encoded page sizes exclude preview models and the shared index.",SOFT,12)
		if session.store.last_write.has("reused_payload_pages"):
			_text("\nLAST SAVE",MINT,12)
			var report=session.store.last_write
			_text("%d pages reused   ·   %d written"%[report.reused_payload_pages,report.written_payload_pages],WHITE,13)
	if not hold:
		_text("",SOFT,6)
		if o.stats:_link("Clear editor cache","cache")
		_link("Open full editor","full")
		_link("English commands","guide")
	info.scroll_to_line(0)

func _phrases()->Array:
	var examples=[]
	if session.selected:examples.append("Color it amber.")
	elif lens.pages:
		var ref=lens.pages.keys()[0]
		if lens.pages.has("gauge_047_00"):ref="gauge_047_00"
		examples.append("Focus on props."+ref+".")
	examples.append_array(["Cache 3 editor pages.","Set preview radius to 16 meters.","Preview up to 12 objects.","Hide editor stats." if session.options.stats else "Show editor stats.","Clear editor cache.","Clear selection.","Use full editing."])
	return examples

func _example(i:int):
	input.text=_phrases()[i]
	input.grab_focus()

func _find(text:String):
	session.query=text
	offset=0
	_list()

func _page(delta:int):
	if _exclusive_locked or session.pending:return
	offset=maxi(0,offset+delta*SIZE)
	_list()

func _list():
	filling=true
	var filter_zone="" if session.query or tab==0 else session.zone
	var found=session.search_placed(session.query,filter_zone,SIZE,offset)
	if not found.ids and offset:
		offset=0
		found=session.search_placed(session.query,filter_zone,SIZE)
	tree.clear()
	var base=tree.create_item()
	for id in found.ids:
		var ref=Plan.split_ref(id)
		var obj=lens.world[ref.table][ref.id]
		var item=tree.create_item(base)
		var tag="" if ref.table=="props" else (" [Character]" if ref.table=="actors" else " [Enemy]")
		item.set_text(0,str(obj.get("name",ref.id))+tag)
		var kind_text=str(obj.get("kind",obj.get("role",ref.table)))
		item.set_tooltip_text(0,ref.table+"."+ref.id+"\n"+lens.world.zones.get(obj.get("zone",""),{}).get("name","")+"   /   "+kind_text)
		item.set_metadata(0,id)
		if session.selected==id:item.select(0)
	if tree.get_selected():tree.ensure_cursor_is_visible()
	results.text=("%d–%d  /  %d"%[offset+1,offset+found.ids.size(),found.total]) if found.total else "No matches"
	page_prev.disabled=not offset
	page_next.disabled=offset+SIZE>=found.total
	filling=false

func _picked():
	if filling or _exclusive_locked or session.pending:return
	if tree.get_selected():_choose.call_deferred(tree.get_selected().get_metadata(0))

func _choose(id:String):
	if _exclusive_locked or session.pending:return
	error=""
	var issue=session.choose(id)
	if issue:_fail(issue);return
	_view(2,true)
	if error=="":
		var sel_ref=Plan.split_ref(id)
		_report("Showing "+sel_ref.table+"."+sel_ref.id+" and nearby records.")

func _zone(id:String):
	if _exclusive_locked or session.pending:return
	session.browse(id,session._vec(lens.world.spawn) if id==lens.world.start else Vector2.ZERO)
	error=""
	search.clear()
	offset=0
	_view(1)
	_report("Click an occupied cell, or choose an object from the list.")

func _cell(pos:Vector2i):
	if _exclusive_locked or session.pending:return
	var edge=Parts.config(lens.world).size
	var point=(Vector2(pos)+Vector2(.5,.5))*float(edge)
	var nearest=lens.nearby(session.zone,point,float(edge),256)
	for id in nearest:
		if Parts.cell_of(lens.world.props[id],int(edge))==pos:
			_choose(id)
			return
	for id in lens.world.props:
		if lens.world.props[id].zone==session.zone and Parts.cell_of(lens.world.props[id],int(edge))==pos:
			_choose(id)
			return

func _view(i:int,frame=false):
	if _exclusive_locked or (session.pending and i!=2):return
	tab=i
	for j in 3:
		var ctl=[atlas,grid,stage][j]
		ctl.visible=i==j
		host._style_button(nav[j],i==j)
		nav[j].disabled=session.pending.size()>0 and j!=2
	if tab==0:atlas.focus(session.zone)
	if tab==1:grid.display(lens.world,session.zone,lens.head.payloads,{"table":"props","id":session.selected})
	if tab==2:
		var view=session.preview()
		if view.has("error"):
			# Never display old geometry as the preview for a different selection.
			if session.pending:
				session.pending={}
				_active_job_id=0
			session.mounted={}
			stage.reset_scene()
			_view(1)
			_fail(view.error)
			return
		stage.render(view.world,view.zone,view.focus)
		if frame:
			if view.focus:stage.frame_selected()
			else:stage.frame_near(view.anchor,minf(38,session.options.radius*1.1))
	for j in place.item_count:
		if place.get_item_metadata(j)==(stage.zone if tab==2 else session.zone):place.select(j)
	if search.text!=session.query:search.text=session.query
	_list()
	_details()

func _frame():
	if not locked:_view(2,true)

func _shortcut(event):
	if event is InputEventKey and event.pressed and event.keycode==KEY_ENTER and event.is_command_or_control_pressed():
		input.accept_event()
		_submit()

func _waiting_label()->String:
	var names={"chatgpt":"ChatGPT","claude":"Claude","gemini":"Gemini","venice":"Venice"}
	var provider=host._configured_provider() if host else ""
	return "Waiting for "+names.get(provider,"local model")+"..."

func _live_preview(draft:Dictionary,view_zone:String,view_focus:Dictionary,job:Dictionary):
	if tab!=2 or session.zone!=job.zone or session.selected!=job.selected_ref:return
	job.staged=draft
	var target_zone=view_zone if draft.get("zones",{}).has(view_zone) else session.zone
	stage.render(draft,target_zone,view_focus)
	if view_focus and stage.handles.has(view_focus.get("table","")+"."+view_focus.get("id","")):
		stage.frame_selected()

func _restore_stage(job:Dictionary):
	if tab==2 and is_same(stage.preview_world,job.staged):_view(2,stage.zone!=session.zone)

func _snapshot_record(selected_ref:String):
	if selected_ref.is_empty(): return null
	var ref := Plan.split_ref(selected_ref)
	if ref.has("error") or ref.id.is_empty(): return null
	if ref.table == "props":
		if not lens.world.props.has(ref.id): return null
		var fetched:Dictionary = lens.fetch(ref.id)
		return null if fetched.has("error") else fetched.record
	var rec = lens.world.get(ref.table, {}).get(ref.id)
	return rec.duplicate(true) if rec is Dictionary else null

func _record_label(selected_ref:String) -> String:
	var ref := Plan.split_ref(selected_ref)
	if not ref.has("error") and not ref.id.is_empty():
		var rec = lens.world.get(ref.table, {}).get(ref.id, {})
		return str(rec.get("name", ref.id))
	return str(lens.world.zones.get(session.zone, {}).get("name", session.zone))

func _submit():
	if _exclusive_locked or source or session.pending:return
	var channel = 1 if host._configured_provider() != "" else 0
	await _run(input.text.strip_edges(),channel)

func _run(text:String,channel=0,review:Dictionary={}):
	if _exclusive_locked or source or (session.pending and not review):return
	error=""
	var result={}
	if not text:_report("Pick an example or enter a command.");return
	var parsed={}
	if channel==0 and host._configured_provider() == "" and host.no_provider_mode == host.NoProviderMode.BLOCK_AND_PROMPT:
		_fail("No AI connected. Open AI setup to connect a model.")
		return
	if channel==1 and not review:
		var offline_cmd=Words.parse(text)
		if not offline_cmd.has("error") and offline_cmd.ops.all(func(op):return op.kind!="edit"):
			channel=0
	if channel == 1:
		var revising:bool = not review.is_empty() and not session.pending.is_empty()
		var target_ref:String = jobs.find(_active_job_id).get("selected_ref", session.selected) if revising else session.selected
		if not review: review = {"text": text}
		if not revising: input.clear()
		var job := jobs.enqueue({
			"prompt": text,
			"label": ModelJobs.make_label(text, _record_label(target_ref)),
			"selected_ref": target_ref,
			"zone": session.zone,
			"request": review,
			"base_revision": lens.revision,
			"base_record": _snapshot_record(target_ref),
			"revising": revising,
			"revises": _active_job_id if revising else 0,
			"previous_pending": session.pending if revising else {}
		}, live_reply)
		if not job.done.over: _report(_waiting_label(), AMBER)
		await job.done.wait()
		return
	if channel == 2:
		_exclusive_locked=true
		locked=true
		_report(_waiting_label(),AMBER)
		live_stream.bind_label(live_reply)
		host.model.correction.connect(live_stream.correction)
		host.model.waiting.connect(_model_waiting)
		_details()
		parsed=await Words.translate(host.model,text,host.ai_model)
		host.model.correction.disconnect(live_stream.correction)
		host.model.waiting.disconnect(_model_waiting)
		_exclusive_locked=false
		locked=jobs.has_active()
		var stale=lens.check_revision()
		if stale:_fail(stale);return
	else:parsed=Words.parse(text)
	if parsed.has("error"):_fail(parsed.error);return
	result=session.commands(parsed.ops)
	if result.has("error"):
		if result.has("find"):
			search.text=result.find
			_find(result.find)
		_fail(result.error)
		return
	if result.has("mode"):
		if result.mode=="full":_file(0)
		else:_report("Focused editing is already enabled.")
		return
	if result.has("history"):
		_travel(result.history)
		return
	if not session.pending:input.clear()
	var pref=save_options(session.store.path,session.options,"focused")
	if result.get("find",false):offset=0
	if result.get("scene",false) and (session.selected or session.pending or tab==2):
		_view(2,result.get("frame",false) or not session.pending.is_empty())
	else:
		search.text=session.query
		_list()
		_details()
	if error:return
	if pref:_report(pref,AMBER)
	elif session.pending:_report("Click Apply to save this preview.",AMBER)
	elif result.get("cleared",false):_report("Cleared editor cache.")
	elif result.get("find",false):_report("Select a match to load it.")
	else:_report("View updated.",MINT)

func _run_job(job:Dictionary):
	var stream_ctx := [{}, {}]
	job.stream_ctx = stream_ctx
	var call_ctx := ModelJobs.make_call(
		func(delta:String): job.live.add_text(delta, stream_ctx[0], stream_ctx[1]),
		func(delta:String): job.live.add_thinking(delta),
		func(msgs:Array): job.live.correction(msgs),
		func(msg:String, _s:int):
			job.live.set_wait(msg)
			job.detail = msg if msg else "Working"
			_sync_jobs(),
		func(ev:Dictionary): job.live.visual_event(ev)
	)
	job.call_ctx = call_ctx
	if int(job.id) == jobs.watched_id:
		job.live.bind_label(live_reply)
	var req:Dictionary = job.request.duplicate()
	if not str(job.clash_prompt).is_empty():
		req.clash_prompt = job.clash_prompt
	var is_cancelled := func(): return bool(call_ctx.get("cancelled", false))
	var built:Dictionary = await ModelEyes.run_focused(
		host.model, session, str(job.selected_ref), req, host.ai_model,
		func(draft:Dictionary, view_zone:String, view_focus:Dictionary):
			if int(job.id) == jobs.watched_id and session.pending.is_empty() and not is_cancelled.call():
				_live_preview(draft, view_zone, view_focus, job),
		func(msg:String):
			job.detail = msg
			if int(job.id) == jobs.watched_id: _report(msg, AMBER)
			_sync_jobs(),
		is_cancelled,
		func(w:Dictionary, f:Dictionary):
			stream_ctx[0] = w
			stream_ctx[1] = f,
		{"_call": call_ctx}
	)
	var was_cancelled:bool = bool(call_ctx.get("cancelled", false))
	ModelJobs.clear_call(job)
	_restore_stage(job)
	if req.has("proposal"): job.request.proposal = req.proposal
	var result:Dictionary = built.proposal
	var was_sole:bool = jobs.jobs.size() == 1 and session.pending.is_empty()
	if was_cancelled and result.has("error"):
		var restore_prompt := str(job.prompt)
		var was_rev:bool = job.revising
		jobs.remove(int(job.id), live_reply)
		if was_sole and not was_rev and input.text.strip_edges().is_empty():
			input.text = restore_prompt
		_details()
		_report("Cancelled." if was_sole or was_rev else "Stopped · " + job.label)
		job.done.finished.emit(job)
		return
	var restore_failed:bool = was_sole and not job.revising and input.text.strip_edges().is_empty()
	var stale:String = str(lens.check_revision())
	if stale:
		job.error = stale
		if restore_failed:
			jobs.remove(int(job.id), live_reply)
			input.text = str(job.prompt)
			_fail(stale)
		else:
			job.status = "failed"
			job.detail = stale
			_sync_jobs()
			_report("Job failed · " + job.label, RED)
		job.done.finished.emit(job)
		return
	if result.has("error"):
		var post_ops:Array = Array(built.get("ops", []))
		if not post_ops.is_empty() and lens.revision != job.base_revision:
			var clashes := ModelJobs.find_focused_clash(post_ops, job.base_record, lens)
			job.ops = post_ops
			if jobs.requeue_clash(job, clashes, {}, lens.revision, _snapshot_record(str(job.selected_ref)), str(result.error)):
				_report("Clash on %s · redoing on current state." % (", ".join(ModelJobs.clash_keys(clashes)) if not clashes.is_empty() else job.label), AMBER)
				return
		job.error = str(result.error)
		if job.revising:
			jobs.remove(int(job.id), live_reply)
			_fail(job.error)
		elif restore_failed:
			jobs.remove(int(job.id), live_reply)
			input.text = str(job.prompt)
			_fail(job.error)
		else:
			job.status = "failed"
			job.detail = job.error.get_slice("\n", 0)
			_sync_jobs()
			_report("Job failed · " + job.label, RED)
		job.done.finished.emit(job)
		return
	job.ops = built.ops
	job.proposal = result
	job.notes = job.clash_notes + Array(built.notes)
	job.visual_review = built.visual_review
	if lens.revision != job.base_revision:
		var clashes := ModelJobs.find_focused_clash(job.ops, job.base_record, lens)
		if not clashes.is_empty():
			if jobs.requeue_clash(job, clashes, {}, lens.revision, _snapshot_record(str(job.selected_ref))):
				_report("Clash on %s · redoing on current state." % ", ".join(ModelJobs.clash_keys(clashes)), AMBER)
				return
	job.status = "ready"
	if job.clash_versions.is_empty(): job.detail = "Ready"
	job.live.detach_label()
	if int(job.id) == jobs.watched_id:
		jobs.watched_id = 0
		var next_active := jobs.watched_job()
		if not next_active.is_empty(): jobs.watch(int(next_active.id), live_reply)
		elif is_instance_valid(live_reply):
			live_reply.text = ""
			live_reply.hide()
	_sync_jobs()
	if job.revising and is_same(job.previous_pending, session.pending):
		_open_job_review(job)
	elif jobs.jobs.size() == 1 and session.pending.is_empty() and not _exclusive_locked and input.text.strip_edges().is_empty():
		_open_job_review(job)
	else:
		_report("Ready to review · " + job.label, MINT)
	job.done.finished.emit(job)

func _open_job_review(job:Dictionary):
	if job.is_empty() or job.status != "ready": return
	if _exclusive_locked or (not session.pending.is_empty() and _active_job_id == 0 and not is_same(job.previous_pending, session.pending)):
		_report("Finish the current preview or request before reviewing another job.", AMBER)
		return
	var prop:Dictionary = job.proposal
	if lens.revision != job.base_revision:
		var clashes := ModelJobs.find_focused_clash(job.ops, job.base_record, lens)
		if not clashes.is_empty() and job.clash_versions.is_empty():
			if jobs.requeue_clash(job, clashes, {}, lens.revision, _snapshot_record(str(job.selected_ref))):
				_report("Clash on %s · redoing on current state." % ", ".join(ModelJobs.clash_keys(clashes)), AMBER)
				return
		var rebased:Dictionary = Plan.propose(lens, str(job.selected_ref), {"ops": job.ops})
		if rebased.has("error"):
			if job.clash_versions.is_empty():
				if jobs.requeue_clash(job, clashes, {}, lens.revision, _snapshot_record(str(job.selected_ref)), str(rebased.error)):
					_report("Clash replaying %s · redoing on current state." % job.label, AMBER)
					return
			_fail("\n".join(job.clash_versions if not job.clash_versions.is_empty() else [str(rebased.error)]))
			return
		prop = rebased
		job.proposal = prop
		job.base_revision = lens.revision
		job.base_record = _snapshot_record(str(job.selected_ref))
	prop = prop.duplicate(true)
	prop.notes = job.clash_versions + job.notes
	if not job.visual_review.is_empty(): prop.visual_review = job.visual_review
	if job.request.has("proposal"): prop.model_request = job.request
	prop.prompt = job.prompt
	if jobs.find(int(job.revises)).get("status", "") == "ready":
		jobs.remove(int(job.revises), live_reply)
	session.pending = prop
	_active_job_id = int(job.id)
	_view(2, true)
	_sync_jobs()
	if not error: _report("Click Apply to save this preview.", AMBER)

func _stop_job(id:int):
	jobs.cancel(id, host.model, live_reply)
	_sync_jobs()

func _discard_job(id:int):
	if _active_job_id == id:
		_discard()
		return
	var job := jobs.find(id)
	jobs.remove(id, live_reply)
	_report("Discarded · " + str(job.get("label", "job")))

func _retry_job(id:int):
	var job := jobs.find(id)
	if job.is_empty(): return
	jobs.retry_failed(id, {}, lens.revision, _snapshot_record(str(job.selected_ref)), live_reply)
	_report(_waiting_label(), AMBER)

func _recheck_ready_clashes():
	for job in jobs.jobs.duplicate():
		if job.status != "ready": continue
		if job.base_revision == lens.revision: continue
		var clashes := ModelJobs.find_focused_clash(job.ops, job.base_record, lens)
		if not clashes.is_empty():
			if jobs.requeue_clash(job, clashes, {}, lens.revision, _snapshot_record(str(job.selected_ref))):
				_report("Clash on %s · redoing on current state." % ", ".join(ModelJobs.clash_keys(clashes)), AMBER)
			else:
				_report("Clashed twice on %s · open Review to decide." % job.label, AMBER)

func _model_waiting(message:String,_seconds:int):
	live_stream.set_wait(message)
	if message:_report(message,AMBER)
	elif locked:_report(_waiting_label(),AMBER)

func _create():
	if source or _exclusive_locked or session.pending:return
	error=""
	var issue=session.add_box()
	if issue:_fail(issue);return
	_view(2,true)
	_report("Apply to create the box, then describe changes.",AMBER)

func _discard():
	if _exclusive_locked:
		host.model.cancel_request()
		return
	if session.pending.is_empty() and jobs.has_active():
		var wj := jobs.watched_job()
		if not wj.is_empty(): _stop_job(int(wj.id))
		return
	var own_revision := jobs.revising_for(session.pending)
	if not own_revision.is_empty():
		_stop_job(int(own_revision.id))
		return
	if source:
		host._exit_focus(true)
		return
	var restore_prompt := str(session.pending.get("prompt",""))
	var finished_id := _active_job_id
	_active_job_id = 0
	session.pending={}
	if finished_id != 0: jobs.remove(finished_id, live_reply)
	if not restore_prompt.is_empty() and input.text.strip_edges().is_empty():
		input.text = restore_prompt
	error=""
	_view(2,true)
	_sync_jobs()
	if not error:_report("Preview discarded.")

func _accept():
	if _exclusive_locked or _revising_job() or (not source and not session.pending):return
	error=""
	_exclusive_locked=true
	locked=true
	_report("Verifying pages and saving...",AMBER)
	_details()
	# Update feedback before the synchronous storage transaction.
	if DisplayServer.get_name()!="headless": await RenderingServer.frame_post_draw
	var issue=""
	if source:
		issue=lens.check_revision()
		if not issue:
			issue=FocusStore.copy_world(source,host.db.path,destination_revision)
		if not issue:
			issue=session.open(host.db.path,session.options)
			if not issue:
				source=""
				_exclusive_locked=false
				locked=false
				host._release_full()
				save_options(host.db.path,session.options,"focused")
				search.clear()
				_initialize()
				_report("Opened an independent editable copy. Your source is unchanged.",MINT)
				return
	else:
		issue=session.publish()
	_exclusive_locked=false
	locked=jobs.has_active()
	if issue:_fail(issue);return
	var finished_id := _active_job_id
	_active_job_id = 0
	if finished_id != 0: jobs.remove(finished_id, live_reply)
	if finished_id == 0: input.clear()
	search.clear()
	offset=0
	atlas.set_world(lens)
	_view(2,true)
	_sync_jobs()
	_recheck_ready_clashes()
	if not error:_report("Saved this revision. Undo restores the previous manifest.",MINT)

func _guard_waiting_jobs(action:String) -> bool:
	if jobs.has_active() or jobs.ready_count() > 0:
		_fail("Review or discard waiting jobs before %s." % action)
		return true
	return false

func _travel(back:bool):
	if _exclusive_locked or source or session.pending:return
	error=""
	var err=session.travel(back)
	if err:_fail(err);return
	input.clear()
	atlas.set_world(lens)
	_view(tab,true)
	_recheck_ready_clashes()
	if not error:_report("Restored the previous revision." if back else "Restored the next revision.",MINT)

func _file(i:int):
	if _exclusive_locked or source or session.pending:return
	match i:
		0:
			if _guard_waiting_jobs("switching to Full editor"): return
			host._exit_focus(false)
		1:
			if jobs.has_active(): return
			var d=FileDialog.new()
			d.access=FileDialog.ACCESS_FILESYSTEM
			d.filters=PackedStringArray(["*.json ; Grove project"])
			d.file_mode=FileDialog.FILE_MODE_SAVE_FILE
			d.title="Export to a new JSON file"
			d.current_file=lens.world.title.validate_filename()+".json"
			add_child(d)
			d.file_selected.connect(_export)
			d.visibility_changed.connect(func():
				if not d.visible:d.queue_free())
			d.popup_centered_ratio(.76)
		2:
			if _guard_waiting_jobs("reloading from disk"): return
			var err=session.open(host.db.path,session.options)
			if err:_fail(err);return
			error=""
			search.clear()
			_initialize()
		3:OS.shell_open(ProjectSettings.globalize_path("res://grove.agents.json"))
		4:OS.shell_open(ProjectSettings.globalize_path("res://docs/FOCUSED_EDITING.md"))
		5:
			if jobs.has_active(): return
			host._ai_setup()

func _export(dest:String):
	if locked or source or session.pending:return
	var issue=lens.check_revision()
	if not issue:issue=FocusStore.copy_world(host.db.path,dest)
	if issue:_fail(issue);return
	_report("Exported the manifest and its current pages.",MINT)

func _play():
	if _exclusive_locked or source or session.pending:return
	var issue=Parts.audit(session.store.path,session.store.revision)
	if issue:_fail(issue);return
	host._launch(lens.world)

func check_disk():
	if not locked and lens:
		var err=lens.check_revision()
		if err:_report(err,AMBER)


func dispose_unattached():
	for view in [atlas,grid,stage,info,tree,search,input,revision,ai_label,place,hint,status,title,results,scope,usage,nameplate,job_clock]:view.free()
	free()
