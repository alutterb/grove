@tool
extends Control
## Guided authoring in the same workspace as Studio. The only write to a
## project is the normal proposal acceptance after an explicit Apply.
const Store=preload("res://addons/grove/workspace.gd")
const English=preload("res://addons/grove/english.gd")
const Stage=preload("res://addons/grove/stage.gd")
const Icon=preload("res://addons/grove/welcome_icon.gd")
const SAMPLE="""Name the game Firefly Grove.
Set the style of Main to oasis.
Set the mood to cozy.
Add a pink tree named Blossom at (-3, -2).
Add a teal tree named Fern at (3, -3).
Add a teal lantern named Beacon at (0, 0).
Add a goal named First light: use Beacon."""
const EDIT="""Give it a gold metal finish.
Set the scale of it to 1.4.
Set the text of it to "The path is lit."."""
const TASKS=[
	["ai","AI setup","_ai_setup"],
	["backups","Backups","_recovery"],
	["export","Export game","_standalone"],
	["docs","Docs","_guide_docs"],
	["support","Support","_support"],
]
const DARK=Color("0c151a")
const BOARD=Color("17242a")
const STROKE=Color("2e4248")
const MUTED=Color("a7bec6")
const LEAF=Color("91ebbf")
const WHITE=Color("f3f8f6")
const GOLD=Color("ffc685")
const ALERT=Color("ffa18c")

var host
var marker="user://studio-welcome-v1"
var entry:Button
var sample:Dictionary
var stage
var page:VBoxContainer
var progress:HBoxContainer
var body:BoxContainer
var form:VBoxContainer
var viewer:VBoxContainer
var exit_button:Button
var scroll:ScrollContainer
var actions:GridContainer
var tools={}
var source:TextEdit
var title:Label
var caption:Label
var draft:Label
var prompt_bar
var examples
var restore:Button
var status:Label
var instruction:Label
var controls:HBoxContainer
var primary:Button
var secondary:Button
var target:OptionButton
var switch_view:Button
var view_label:Label
var tracking:Label
var pick_row
var focus:Dictionary
var inline_actions
var step=0
var own_preview={}
var inspection:bool=false
var revision=""
var project=""
var typed=""
var _compact=false
var _small=false
var _before=false
var _was_editor=false
var _initial_focus:Control

func install(studio):
	host=studio
	name="WelcomeGuide"
	hide()
	host.add_child(self)
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	entry=host._button(host.upper,"Guide",show_guide,false,"Make your first game or open Studio tools")
	host.upper.move_child(entry,host.title.get_index()+1)
	host.blocked.append(entry)
	host.resized.connect(_arrange)
	_arrange()

func _fresh()->bool:
	if host.db.failure or not host.db.revision:return false
	var w=host.db.world
	if w.get("title")!="Untitled" or w.get("props",{}) or w.get("zones",{}).size()!=1:return false
	# Godot converts saved JSON integers to floats. Compare against both
	# forms so a title, theme, module or custom spawn counts as prior work.
	var base=Store.blank()
	return w==base or w==Store.parse(Store.encode(base))

func start(in_application=false):
	if not in_application:
		if DisplayServer.get_name()=="headless" or host.db.path!=Store.WORLD:return
		if not Engine.is_editor_hint() and get_tree().current_scene!=host:return
	if FileAccess.file_exists(marker) or not _fresh() or host.input.text or host.db.history:return
	if FileAccess.file_exists(host.db.path+".bak"):return
	var checks=host.db.path.get_base_dir().path_join("checks.txt")
	if FileAccess.file_exists(checks) and FileAccess.get_file_as_string(checks).strip_edges()!="Check the world.":return
	for ext in [".grove-backups",".grove-write"]:
		if DirAccess.dir_exists_absolute(host.db.path+ext):return
	show_guide()

func show_guide():
	if visible or host.busy or host.request_context or host.pending or host.focused or not host.full_screen.visible:return
	if host.travel_board or host.level_board or host.component_board or host.continuity_board or host.checks_board or host.atelier_board or host.plan_board or host.lineup or host.performance:return
	host.preview_voice.stop_line()
	_initial_focus=get_viewport().gui_get_focus_owner()
	if _initial_focus:_initial_focus.release_focus()
	if not page:_build()
	move_to_front()
	_was_editor=host.full_screen.visible
	host.full_screen.hide()
	show()
	_arrange()
	var changed=revision!=host.db.revision or project!=host.db.path
	var empty=_fresh()
	if changed or host.db.failure:
		revision=host.db.revision
		project=host.db.path
		step=0 if empty else 2
		typed=""
		focus={}
		inspection=not empty
	if inspection:
		step=2
		focus=host.focus.duplicate()
	if step==0 and (changed or not sample):
		var w=Store.blank()
		sample=Store.apply(w,English.plan(SAMPLE,w)).get("world",{})
	_refresh()
	exit_button.grab_focus()

func close():
	if not visible:return
	if source.visible and not own_preview:typed=source.text
	own_preview={}
	stage.reset_scene()
	hide()
	host.full_screen.visible=_was_editor
	entry.visible=host.size.x>=850
	if not FileAccess.file_exists(marker):
		var file=FileAccess.open(marker,FileAccess.WRITE)
		if file:
			file.store_line("You can reopen the guide from Studio.")
			file.close()
	if is_instance_valid(_initial_focus) and _initial_focus.is_visible_in_tree():_initial_focus.grab_focus()
	_initial_focus=null

func _input(event:InputEvent):
	if not is_visible_in_tree() or not event is InputEventKey or not event.pressed or event.echo:return
	if event.keycode==KEY_ESCAPE:
		get_viewport().set_input_as_handled()
		if own_preview:_discard()
		else:close()
	elif event.keycode==KEY_ENTER and event.is_command_or_control_pressed() and source.visible and not own_preview:
		get_viewport().set_input_as_handled()
		_preview()

func _text(parent,text:String,point:int,color:Color,wrap=false)->Label:
	var label=host._label(parent,text,color,point)
	if wrap:
		label.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
		label.size_flags_horizontal=SIZE_EXPAND_FILL
		label.add_theme_constant_override("line_spacing",3)
	return label

func _card(parent,fill:Color,pad:int,wide=true,tall=false):
	var card=host._add(parent,PanelContainer.new(),wide,tall)
	card.add_theme_stylebox_override("panel",host._skin(fill,12,pad,pad,STROKE))
	return card

func _action(parent,text:String,callback:Callable,accent=false)->Button:
	var b=host._button(parent,text,callback,accent)
	host._font(b,15,host.INK if accent else WHITE)
	b.custom_minimum_size.y=44
	return b

func _build():
	var background=host._card(self,DARK,0)
	background.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	scroll=host._add(background,ScrollContainer.new(),true,true)
	scroll.horizontal_scroll_mode=ScrollContainer.SCROLL_MODE_DISABLED
	scroll.follow_focus=true
	var margins=host._add(scroll,MarginContainer.new(),true,true)
	page=host._box(margins,true,true,true,21)
	var top=host._box(page,false,true,false,12)
	top.add_child(Icon.new("grove",LEAF,31))
	_text(top,"GROVE",19,LEAF)
	_text(top,"/    Studio guide",17,WHITE)
	host._add(top,Control.new(),true)
	progress=host._box(top,false,false,false,9)
	host._add(top,Control.new(),true)
	exit_button=_action(top,"Open editor",close)
	body=host._add(page,BoxContainer.new(),true,true)
	var card=_card(body,BOARD,26,true,true)
	card.size_flags_stretch_ratio=0.86
	form=host._box(card,true,true,true,13)
	caption=_text(form,"",13,LEAF,true)
	title=_text(form,"",32,WHITE,true)
	var strong=FontVariation.new()
	strong.base_font=ThemeDB.fallback_font
	strong.variation_embolden=0.42
	title.add_theme_font_override("font",strong)
	instruction=_text(form,"",16,MUTED,true)
	pick_row=host._box(form,false,true,false,12)
	_text(pick_row,"Object",14,MUTED)
	target=host._add(pick_row,OptionButton.new(),true)
	host._style_button(target)
	target.fit_to_longest_item=false
	target.clip_text=true
	target.item_selected.connect(_choose)
	target.accessibility_name="Object to edit"
	prompt_bar=host._box(form,false,true,false,6)
	draft=_text(prompt_bar,"",13,LEAF,true)
	restore=host._button(prompt_bar,"Restore text",_restore,false,"Restore the sample instructions. Your project is unchanged.")
	source=host._add(form,TextEdit.new(),true,true)
	source.custom_minimum_size.y=198
	source.wrap_mode=TextEdit.LINE_WRAPPING_BOUNDARY
	source.accessibility_name="English instructions for the guide"
	host._entry(source)
	source.add_theme_constant_override("line_spacing",5)
	source.add_theme_font_size_override("font_size",16)
	source.add_theme_stylebox_override("normal",host._skin(DARK,7,13,12,STROKE))
	source.add_theme_stylebox_override("focus",host._skin(DARK,7,13,12,LEAF))
	source.add_theme_stylebox_override("read_only",host._skin(DARK,7,13,12,STROKE))
	source.add_theme_color_override("font_readonly_color",WHITE)
	source.text_changed.connect(_changed)
	examples=host._box(form,false,true,false,7)
	inline_actions=host._box(form,true,true,true,10)
	status=_text(form,"",14,MUTED,true)
	controls=host._box(form,false,true,false,10)
	primary=_action(controls,"Preview scene",_next,true)
	primary.size_flags_horizontal=SIZE_EXPAND_FILL
	secondary=_action(controls,"Discard",_back)
	var preview=_card(body,BOARD,10,true,true)
	preview.size_flags_stretch_ratio=1.14
	viewer=host._box(preview,true,true,true,9)
	var display=host._box(viewer,false,true,false,10)
	view_label=host._label(display,"",WHITE,15,true)
	switch_view=host._button(display,"Show saved",_compare)
	host._button(display,"Reset view",_frame)
	stage=host._add(viewer,Stage.new(),true,true)
	stage.custom_minimum_size=Vector2(60,318)
	stage.picked.connect(_picked)
	tracking=_text(viewer,"",13,MUTED,true)
	actions=host._add(page,GridContainer.new(),true)
	actions.add_theme_constant_override("h_separation",11)
	actions.add_theme_constant_override("v_separation",9)
	for item in TASKS:
		var button=_action(actions,"",_tool.bind(item[0]))
		tools[item[0]]=button
		button.accessibility_name=item[1]
		button.size_flags_horizontal=SIZE_EXPAND_FILL
		button.custom_minimum_size=Vector2(145,53)
		var center=CenterContainer.new()
		button.add_child(center)
		center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		center.mouse_filter=MOUSE_FILTER_IGNORE
		var row=host._box(center,false,false,false,10)
		row.mouse_filter=MOUSE_FILTER_IGNORE
		row.add_child(Icon.new(item[0],LEAF))
		var label=_text(row,item[1],15,WHITE)
		label.mouse_filter=MOUSE_FILTER_IGNORE

func _arrange():
	if not is_instance_valid(entry):return
	var width=host.size.x
	var height=host.size.y
	entry.visible=width>=850
	if not page:return
	_small=width<910
	_compact=height<828 or width<1120
	var dense=height<710
	var gap=9 if dense else (12 if _compact else 22)
	var pad=10 if dense else (14 if _compact else 30)
	for edge in ["top","bottom","left","right"]:
		var amount=maxi(pad,int((width-1510)*0.5)) if edge in ["left","right"] else pad
		page.get_parent().add_theme_constant_override("margin_"+edge,amount)
	page.add_theme_constant_override("separation",gap)
	body.vertical=_small
	body.add_theme_constant_override("separation",gap)
	form.get_parent().add_theme_stylebox_override("panel",host._skin(BOARD,12,16 if _compact else 26,16 if _compact else 25,STROKE))
	form.add_theme_constant_override("separation",7 if dense else (9 if _compact else 13))
	for item in tools.values():item.custom_minimum_size.y=43 if dense else 53
	for button in [primary,secondary,exit_button]:button.custom_minimum_size.y=38 if dense else 44
	instruction.add_theme_font_size_override("font_size",14 if _compact else 16)
	source.add_theme_constant_override("line_spacing",2 if _compact else 5)
	status.add_theme_font_size_override("font_size",13 if _compact else 14)
	title.add_theme_font_size_override("font_size",26 if _compact else 32)
	source.add_theme_font_size_override("font_size",14 if _compact else 16)
	source.custom_minimum_size.y=180 if _compact else 208
	actions.columns=5 if width>=880 else (3 if width>=520 else 2)
	progress.visible=not _small and not inspection

func _clear(parent):
	for child in parent.get_children():
		parent.remove_child(child)
		child.queue_free()

func _steps():
	_clear(progress)
	progress.visible=not _small and not inspection
	for i in 3:
		var tint=LEAF if i<=step else MUTED
		if i:
			var line=ColorRect.new()
			line.color=STROKE
			line.custom_minimum_size=Vector2(30,2)
			line.size_flags_vertical=SIZE_SHRINK_CENTER
			progress.add_child(line)
		progress.add_child(Icon.new("done" if i<step else str(i+1),tint,23))
		_text(progress,["Scene","Object","Play"][i],15,tint)


func _message(text:String,color=MUTED):
	status.text=text.left(330)
	status.tooltip_text=text
	status.add_theme_color_override("font_color",color)

func _refresh():
	var review=not own_preview.is_empty()
	var failed=not host.db.failure.is_empty()
	var game=host.db.world
	_before=false
	source.visible=step<2
	source.editable=not review
	prompt_bar.visible=step<2
	restore.visible=not review
	_clear(examples)
	examples.visible=step<2 and not review
	pick_row.visible=step==1
	inline_actions.visible=step==2
	_clear(inline_actions)
	_steps()
	exit_button.text="Review in editor" if review else ("Open empty sky" if step==0 else "Back to editor")
	primary.disabled=false
	secondary.visible=step!=0 or review
	for key in tools:
		tools[key].disabled=review or (failed and key=="export")
		tools[key].tooltip_text="Apply or discard this preview first." if review else ""
		tools[key].modulate.a=0.56 if tools[key].disabled else 1.0
	match step:
		0:
			caption.text="QUICK START     /     01"
			title.text="Make a game in English"
			instruction.text="Your project is an empty sky. Try this small game where the player finds a lantern, or edit the instructions to make it yours."
			draft.text="ENGLISH     /     ONE LINE PER EDIT"
			source.text=typed if typed else SAMPLE
			_presets("Mood",["Cozy","Noir","Dreamlike"])
			primary.text="Preview scene"
			_message("Works offline. Apply saves your changes.")
		1:
			_targets(game)
			var obj=game.props.get(focus.get("id",""),{})
			caption.text="OBJECT EDITING" if inspection else "QUICK START     /     02"
			title.text="Change one object"
			instruction.text="Click an object in the view or choose one below. Use “it” to describe the selected object."
			draft.text="ENGLISH     /     SELECTION"
			source.text=typed if typed else _suggest(obj)
			if game.props:
				_presets("Color",["Gold","Blue","Teal"])
			else:
				title.text="Create an object"
				instruction.text="Try adding a lantern to your project. You can change the object, name or location."
				draft.text="ENGLISH     /     NEW OBJECT"
				pick_row.hide()
				examples.hide()
			primary.text="Preview edit"
			secondary.text="Back" if inspection else "Skip edit"
			_message("Preview an edit before saving. Undo is available in the editor.")
		2:
			caption.text="YOUR PROJECT" if inspection else "QUICK START     /     03"
			title.text="Welcome back" if inspection else "Play your game"
			instruction.text="Continue editing your saved project or test it in the player." if inspection else "Your changes are saved. Try the game, then come back to refine the scene."
			var project_panel=_card(inline_actions,DARK,16,true,false)
			var summary=host._box(project_panel,true,true,false,8)
			_text(summary,game.title,22,WHITE,true)
			var place=game.zones.get(host.zone,game.zones[game.start]).name
			var records="%d object%s    /    %d actor%s"%[game.props.size(),"" if game.props.size()==1 else "s",game.actors.size(),"" if game.actors.size()==1 else "s"]
			_text(summary,place+"    /    "+records,14,MUTED,true)
			var goals=game.get("goals",{})
			var steps=goals.get("first_light",{}).get("steps",[])
			var first=steps[0] if steps else {}
			if first.get("target")=="beacon" and first.get("on")=="interact" and game.props.has("beacon"):
				_text(inline_actions,"Find "+game.props.beacon.name+" and press E to complete "+goals.first_light.name+".",16,LEAF,true)
			for binding in [["W A S D","Move"],["Mouse","Look around"],["E","Use a nearby object"],["F5   /   F9","Save or load game progress"]]:
				var row=host._box(inline_actions,false,true,false,12)
				var key=_text(row,binding[0],15,WHITE)
				key.custom_minimum_size.x=78
				_text(row,binding[1],15,MUTED,true)
			_message("Export game packages the saved revision. Use Backups to recover an earlier version.")
			primary.text="Play game"
			secondary.text="Edit object" if game.props else "Create object"
			if failed:
				caption.text="PROJECT RECOVERY"
				title.text="Check your backups"
				instruction.text="Studio could not load this project. Review a backup before making changes."
				_clear(inline_actions)
				_message(host.db.failure,ALERT)
				primary.text="Open backups"
				secondary.hide()
	if review:
		caption.text="PREVIEW     /     UNSAVED"
		title.text="Review the changes"
		draft.text="ENGLISH     /     PREVIEW"
		var count=own_preview.diff.size()
		var names=PackedStringArray()
		for edit in own_preview.diff:
			names.append(edit.field+"  ·  "+edit.record)
		instruction.text="%d %s. Compare the preview with the saved version before applying."%[count,"change" if count==1 else "changes"]
		instruction.tooltip_text="\n".join(names)
		primary.text="Apply & save"
		secondary.text="Discard"
		var remove=Array(names).filter(func(s):return s.begins_with("Remove"))
		if remove:
			_message("Removes records. Review in editor for full details.\n"+", ".join(remove),GOLD)
		elif own_preview.warnings:
			_message("Review in editor for details. "+str(own_preview.warnings[0]),GOLD)
		else:
			_message("Apply saves this revision. Discard lets you revise the instructions.",GOLD)
	else:instruction.tooltip_text=""
	_render()
	scroll.scroll_vertical=0

func _targets(game:Dictionary):
	target.clear()
	if not game.props:return
	if focus.get("table")!="props" or focus.get("id") not in game.props:
		focus={"table":"props","id":"beacon" if "beacon" in game.props else game.props.keys()[0]}
	var chosen=focus.id
	# Limit long native menus. The viewport can select any rendered object.
	var keys=game.props.keys().slice(0,200)
	if not chosen in keys:keys.push_front(chosen)
	for key in keys:
		var record=game.props[key]
		var idx=target.item_count
		target.add_item(record.name+"    /    "+key)
		target.set_item_metadata(idx,key)
		if key==chosen:target.select(idx)
	target.disabled=not own_preview.is_empty()
	target.tooltip_text="Click a visible object for more choices." if game.props.size()>200 else "Select a prop by name or ID"

func _suggest(obj:Dictionary)->String:
	if not obj:return "Add a gold lantern named Beacon at (0, 0)."
	if not inspection and obj.get("kind")=="lantern":return EDIT
	return "Paint it teal." if obj.get("color")=="#e9b658" else "Paint it gold."

func _picked(table:String,id:String):
	if table!="props" or step==0 or own_preview or id not in host.db.world.props:return
	if step==1 and not source.text.is_empty() and source.text!=_suggest(host.db.world.props[focus.id]):
		typed=source.text
	else:typed=""
	focus={"table":"props","id":id}
	step=1
	_refresh()

func _choose(index:int):
	_picked("props",target.get_item_metadata(index))

func _render():
	var w=host.db.world
	var label="Saved"
	if not _before and own_preview:
		w=own_preview.world
		label="Preview"
	elif not _before and step==0 and sample:
		w=sample
		label="Example"
	var current=focus if w.get(focus.get("table",""),{}).has(focus.get("id","")) else {}
	var obj=w.get(current.get("table",""),{}).get(current.get("id",""),{})
	var place=obj.get("zone",host.zone if host.zone in w.zones else w.start)
	view_label.text="   "+label+"    /    "+w.title
	view_label.tooltip_text=view_label.text
	switch_view.visible=step==0 or not own_preview.is_empty()
	switch_view.text=("Show preview" if own_preview else "Show example") if _before else ("Show empty sky" if step==0 else "Show saved")
	stage.render(w,place,current if step==1 else {})
	_frame()
	tracking.text="   Drag to orbit     ·     Scroll to zoom"
	if step==1 and obj:
		tracking.text+="     ·     "+obj.name+" selected"
	elif step==0 and not _before and not own_preview:
		tracking.text+="     ·     Example only"

func _frame():
	if not stage.preview_world:return
	stage.home()
	if step==1 and stage.selected in stage.handles:
		stage.frame_selected()
		stage.radius=maxf(4.6,stage.radius)
	elif stage.handles.has("props.beacon") and not inspection:
		var bounds=stage.handles["props.beacon"].box
		stage.pivot=bounds.get_center()
		stage.radius=maxf(5.8,bounds.size.length()*1.58)
		stage.pitch=0.12
		stage.yaw=0.04
	stage._pose()

func _compare():
	_before=not _before
	_render()

func _restore():
	if own_preview or step>1:return
	var line=SAMPLE if step==0 else _suggest(host.db.world.props.get(focus.get("id",""),{}))
	_edit_text(line)
	if step==0:
		_sample(SAMPLE)

func _edit_text(text:String):
	if text==source.text:return
	source.select_all()
	source.insert_text_at_caret(text)
	typed=text
	source.grab_focus()
	_changed()

func _sample(text:String):
	var base=Store.blank()
	sample=Store.apply(base,English.plan(text,base)).get("world",sample)
	_before=false
	_render()

func _presets(name_of_group:String,options:Array):
	_text(examples,name_of_group,14,MUTED)
	for item in options:
		var b=host._button(examples,item,_preset.bind(item.to_lower()))
		b.tooltip_text="Change the English instructions. Preview before saving."

func _preset(value:String):
	if own_preview or step>1:return
	var pattern="(?im)^Set the mood to [a-z]+[.]?$" if step==0 else "(?im)^Paint it [a-z]+[.]?$"
	var line=("Set the mood to " if step==0 else "Paint it ")+value+"."
	var text=source.text
	var match_line=RegEx.create_from_string(pattern).search(text)
	if match_line:
		text=text.left(match_line.get_start())+line+text.substr(match_line.get_end())
	elif step==1 and RegEx.create_from_string("(?im)^Give it a (gold|blue|teal) metal finish[.]$").search(text):
		text=RegEx.create_from_string("(?im)^Give it a (gold|blue|teal) metal finish[.]$").sub(text,"Give it a "+value+" metal finish.")
	else:text=text.strip_edges()+"\n"+line
	_edit_text(text)
	if step==0:_sample(SAMPLE.replace("cozy",value))

func _changed():
	if not visible or own_preview or not source.visible:return
	typed=source.text
	_message("Preview to see your changes. The saved world stays untouched.")

func _preview():
	if not visible or host.pending or host.busy or own_preview or step>1:return
	if not source.text.strip_edges():
		_message("Enter an instruction first, such as Add a blue lantern at (1, 1).",GOLD)
		return
	if revision!=host.db.revision or project!=host.db.path:
		_message("Your project changed. Close and reopen the guide before previewing.",GOLD)
		return
	typed=source.text
	var scope=focus if step==1 else {}
	var plan=English.plan(typed,host.db.world,scope)
	var result=Store.apply(host.db.world,plan)
	if result.has("error"):
		_message(result.error,ALERT)
		return
	var last=scope if scope and result.world.props.has(scope.id) else {}
	if not last:
		for op in plan.ops:
			if op.get("table")=="props" and result.world.props.has(op.get("id")):
				last={"table":"props","id":op.id}
	host._preview(result.world,last)
	if not host.pending:
		_message(host.note.text.strip_edges(),GOLD)
		return
	own_preview=host.pending
	_refresh()
	secondary.grab_focus()

func _discard():
	if not own_preview or not is_same(own_preview,host.pending):return
	host._discard()
	own_preview={}
	_refresh()
	source.grab_focus()

func _accept():
	if not own_preview or not is_same(host.pending,own_preview):return
	# The editor has its own prompt. Preserve it when the guide was opened
	# from the toolbar over a draft the author has not submitted.
	var text=host.input.text
	host._accept()
	if host.pending:
		_message(host.note.tooltip_text if host.note.tooltip_text else host.note.text,ALERT)
		return
	if text:host.input.text=text
	own_preview={}
	revision=host.db.revision
	typed=""
	step=1 if step==0 and host.db.world.props else 2
	focus=host.focus.duplicate()
	_refresh()
	secondary.grab_focus()

func _next():
	if own_preview:
		_accept()
	elif step<2:
		_preview()
	elif host.db.failure:
		_tool("backups")
	else:
		close()
		host._play()

func _back():
	if own_preview:
		_discard()
	elif step==1:
		step=2
		typed=""
		_refresh()
	else:
		step=1
		if not host.db.world.props:focus={}
		typed=""
		_refresh()

func _tool(key:String):
	if not visible or own_preview or not tools.has(key) or tools[key].disabled:return
	for item in TASKS:
		if item[0]==key:
			close()
			host.call(item[2])
			return

