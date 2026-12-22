@tool
extends Control
## A working copy of one behavior, driven by the runtime in its own SubViewport.
## No trial interaction, model request or generated source is written to a game.
const Art=preload("res://runtime/art.gd")
const Store=preload("res://addons/grove/workspace.gd")
const English=preload("res://addons/grove/english.gd")
const System=preload("res://runtime/components.gd")
const Specialist=preload("res://addons/grove/component_model.gd")
const TABS=["Rules","GDScript","Shader","Tests","Changes"]
const SAMPLE="""Create component Prism with goal=3.
Give Prism a state count of 0.
On use of Prism set count = mod(count + 1, goal + 1), flag_ready = count + 1 == goal.
For Prism set shader red = 0.04 + 0.8 * (count / goal), green = 0.12 + 0.65 * v, blue = 0.85 - 0.75 * (count / goal), glow = 0.1 + 0.5 * (count / goal), roughness = 0.3.
Test Prism after 2 uses expect count = 2, flag_ready = 0.
Test Prism after 3 uses expect count = 3, flag_ready = 1.
Test Prism after 4 uses expect count = 0, flag_ready = 0."""
var host
var previous
var selected=""
var target=""
var busy=false
var closed=false
var pending_prompt=""
var prepared_focus={}
var version=""
var request_text=""
var pages={}
var tab="Rules"
var tabs={}
var close_button
var notice
var badge
var frame
var body
var toolbar
var left
var right
var editor
var target_picker
var search
var chooser
var attach
var heading
var origin
var indicator
var report
var chips
var source
var source_copy
var control
var entry
var ai_label
var ai_button
var shared
var prepare
var starter
var result={}
var compiled={}
var data={}
var machine
var view
var camera
var model
var model_frame
var box=AABB()
var turns=0.66
var tilt=0.35
var zoom=1.0
var use_button
var run_button
var reset_button
var distance_slider
var distance_label
var readout
var unsent
var back_to_editor
var waiting_for_replace=""
var scene
var art=Art.new()

func _panel(parent):
	var card=host._card(parent,host.PANEL,12,true,true)
	card.add_theme_stylebox_override("panel",host._skin(host.PANEL,9,14,13,host.LINE))
	return host._box(card,true,true,true,9)

func _choice(parent,options:Array,label:String,wide=true):
	var btn=host._add(parent,OptionButton.new(),wide)
	btn.fit_to_longest_item=false
	btn.clip_text=true
	btn.accessibility_name=label
	host._style_button(btn)
	for option in options:btn.add_item(option)
	return btn

func _line(parent,name):
	var n=host._add(parent,LineEdit.new(),true)
	host._entry(n)
	n.accessibility_name=name
	n.placeholder_text=name
	n.clear_button_enabled=true
	return n

func open(editor_host):
	host=editor_host
	previous=get_viewport().gui_get_focus_owner()
	host.full_screen.hide()
	version=host.db.revision
	var sheet=host._card(self,host.INK,16)
	sheet.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	frame=host._box(sheet,true,true,true,11)
	var bar=host._box(frame,false,true,false,12)
	host._label(bar,"GROVE",host.MINT,16)
	host._label(bar,"/ Component lab",host.TEXT,20,true)
	badge=host._label(bar,"",host.MINT,13)
	close_button=host._button(bar,"Back",dismiss,false,"Esc")
	toolbar=host._add(frame,BoxContainer.new(),true)
	toolbar.add_theme_constant_override("separation",11)
	var targeting=host._box(toolbar,false,true)
	host._label(targeting,"OBJECT",host.SOFT,12)
	search=_line(targeting,"Filter objects")
	search.size_flags_stretch_ratio=0.65
	search.text_changed.connect(func(_s):_targets())
	target_picker=_choice(targeting,[],"Preview object")
	target_picker.item_selected.connect(_choose_target)
	var pairing=host._box(toolbar,false,true)
	host._label(pairing,"COMPONENT",host.SOFT,12)
	chooser=_choice(pairing,[],"Component definition")
	chooser.item_selected.connect(_choose_definition)
	attach=host._button(pairing,"Attach",_attach)
	body=host._add(frame,BoxContainer.new(),true,true)
	body.add_theme_constant_override("separation",12)
	left=_panel(body)
	var top=host._box(left)
	heading=host._label(top,"",host.TEXT,18,true)
	indicator=host._label(top,"",host.MINT,12)
	_stage(left)
	var row=host._box(left)
	host._label(row,"Player distance",host.SOFT,13)
	distance_slider=host._add(row,HSlider.new(),true)
	distance_slider.accessibility_name="Player distance in metres"
	distance_slider.min_value=0
	distance_slider.max_value=30
	distance_slider.step=0.1
	distance_slider.size_flags_vertical=SIZE_SHRINK_CENTER
	distance_label=host._label(row,"0.0 m",host.TEXT,13)
	distance_slider.value_changed.connect(_distance)
	var controls=host._box(left)
	use_button=host._button(controls,"Use object",_act.bind(0),true,"Trigger one interaction in this isolated trial.")
	run_button=host._button(controls,"+1 second",_act.bind(20),false,"Advance 20 simulation ticks.")
	reset_button=host._button(controls,"Reset",_reset)
	for btn in [use_button,run_button,reset_button]:btn.size_flags_horizontal=host.FILL
	readout=host._add(left,RichTextLabel.new(),true)
	readout.custom_minimum_size.y=60
	readout.selection_enabled=true
	readout.add_theme_font_size_override("normal_font_size",14)
	readout.add_theme_constant_override("line_separation",4)
	right=_panel(body)
	var section=host._box(right)
	origin=host._label(section,"",host.MINT,13,true)
	source_copy=host._button(section,"Copy",_copy)
	chips=host._add(right,HFlowContainer.new(),true)
	chips.add_theme_constant_override("h_separation",5)
	for label in TABS:tabs[label]=host._button(chips,label,show_tab.bind(label))
	source=host._add(right,CodeEdit.new(),true,true)
	host._entry(source)
	source.editable=false
	source.accessibility_name="Inspected component"
	source.wrap_mode=TextEdit.LINE_WRAPPING_BOUNDARY
	source.gutters_draw_line_numbers=true
	source.highlight_current_line=false
	source.add_theme_color_override("font_readonly_color",host.TEXT)
	source.add_theme_color_override("line_number_color",host.SOFT)
	source.add_theme_font_size_override("font_size",14)
	source.add_theme_constant_override("line_spacing",3)
	report=host._label(right,"",host.SOFT,13,true)
	editor=host._box(frame,true,true,false,7)
	control=host._box(editor)
	ai_label=host._label(control,"",host.SOFT,12)
	ai_button=host._button(control,"AI setup",func(): host._ai_setup())
	shared=host._add(control,CheckBox.new())
	shared.text="Edit shared"
	shared.tooltip_text="Apply changes to all objects sharing this component."
	starter=host._button(control,"Try a sample",_sample)
	unsent=host._label(control,"",host.SOFT,13,true)
	back_to_editor=host._button(control,"Edit request",_cancel_prompt)
	prepare=host._button(control,"Preview",submit,true)
	entry=host._add(editor,TextEdit.new(),true)
	entry.accessibility_name="Component description"
	entry.wrap_mode=TextEdit.LINE_WRAPPING_BOUNDARY
	host._entry(entry)
	entry.gui_input.connect(func(e):
		if e is InputEventKey and e.pressed and e.keycode==KEY_ENTER and e.is_command_or_control_pressed():
			entry.accept_event()
			if not prepare.disabled:submit())
	notice=host._label(frame,"",host.SOFT,13,true)
	notice.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
	notice.text_overrun_behavior=TextServer.OVERRUN_NO_TRIMMING
	notice.max_lines_visible=2
	resized.connect(_layout)
	_layout()
	if host.focus.get("table")=="props":target=host.focus.id
	_load()
	if not host.pending:entry.grab_focus()

func _layout():
	toolbar.vertical=size.x<850
	body.vertical=size.x<665
	entry.custom_minimum_size.y=184 if size.y>758 else 116 if size.y>660 else 78
	body.get_child(0).size_flags_stretch_ratio=0.82 if not body.vertical else 1.0
	shared.text="Edit shared" if size.x>780 else "Shared"
	if model_frame:
		model_frame.custom_minimum_size.y=60 if body.vertical else 95

func _say(text:String,color:Color):
	notice.text=text
	notice.tooltip_text=text
	host._font(notice,13,color)

func _load():
	scene=host._world()
	var draft=not host.pending.is_empty()
	host._font(badge,13,host.AMBER if draft else host.MINT)
	badge.text="DRAFT" if draft else "SAVED"
	close_button.text="Back to review" if draft else "Back"
	editor.visible=not draft
	if not _eligible(target):target=""
	_targets()
	var chosen=scene.get("bindings",{}).get(target,{}).get("component","")
	if not chosen and draft:
		for key in scene.get("components",{}):
			if scene.components[key]!=host.db.world.get("components",{}).get(key):
				chosen=key
				break
	var names=scene.get("components",{}).keys()
	names.sort()
	chooser.clear()
	for id in names:
		chooser.add_item(str(id))
		chooser.set_item_metadata(chooser.item_count-1,id)
	if names.is_empty():
		chooser.add_item("No components yet")
		chooser.disabled=true
	selected=chosen if chosen in names else names[0] if names else ""
	if selected:chooser.select(names.find(selected))
	_mode()
	_inspect()

func _eligible(id):
	return scene.props.has(id) and scene.props[id].kind not in ["portal","pickup"]

func _targets():
	var needle=search.text.strip_edges().to_lower()
	target_picker.clear()
	target_picker.add_item("Standalone")
	target_picker.set_item_metadata(0,"")
	var ids=scene.props.keys()
	ids.sort()
	if target:
		ids.erase(target)
		ids.push_front(target)
	for id in ids:
		if not _eligible(id):continue
		var item=scene.props[id]
		var label=item.name+"   /   "+item.zone
		if id!=target and needle and not (label+" "+id).to_lower().contains(needle):continue
		target_picker.add_item(label)
		var i=target_picker.item_count-1
		target_picker.set_item_metadata(i,id)
		target_picker.set_item_tooltip(i,"props."+id)
		if i==128:break
	target_picker.select(1 if target else 0)
	search.tooltip_text="Search by name, ID, or zone (shows first 128 matches)."

func _choose_target(index):
	target=target_picker.get_item_metadata(index)
	var bound=scene.get("bindings",{}).get(target,{}).get("component","")
	if bound:
		selected=bound
		for i in chooser.item_count:
			if chooser.get_item_metadata(i)==selected:chooser.select(i)
	shared.button_pressed=false
	_inspect()

func _choose_definition(index):
	selected=chooser.get_item_metadata(index)
	_inspect()

func _focus():
	if not target:return {}
	var result_focus={"table":"props","id":target}
	if shared.button_pressed and scene.get("bindings",{}).get(target,{}).get("component","")!="":result_focus.shared=true
	return result_focus

func _sample():
	if host._configured_provider() != "":
		_fill("Give this object a charge meter. Each use adds one charge. At three charges signal ready and change the glow from blue to gold. The next use resets it. Test all four uses.")
		return
	var name="Prism"
	var n=2
	while scene.get("components",{}).has(name.to_lower()):
		name="Prism"+str(n)
		n+=1
	var text=SAMPLE.replace("Prism",name)
	if target:
		var old=scene.get("bindings",{}).get(target,{}).get("component","")
		if old:text+="\nDetach "+old+" from props."+target+"."
		text+="\nAttach "+name+" to props."+target+"."
	_fill(text)

func _fill(s):
	if entry.text.strip_edges() and entry.text!=s and waiting_for_replace!=s:
		waiting_for_replace=s
		_say("Click again to replace your draft text.",host.AMBER)
		return
	waiting_for_replace=""
	entry.text=s
	entry.grab_focus()

func _attach():
	if not target or not selected:return
	var current=scene.get("bindings",{}).get(target,{}).get("component","")
	var text="Detach "+current+" from props."+target+"." if current else ""
	if current!=selected:
		if text:text+="\n"
		text+="Attach "+selected+" to props."+target+"."
	_fill(text)


func _inspect():
	var definition=scene.get("components",{}).get(selected,{})
	var applied=scene.get("bindings",{}).get(target,{})
	var actual=applied.get("component","")
	var assigned=selected and actual==selected
	var refs=[]
	for id in scene.get("bindings",{}):
		if scene.bindings[id].component==selected:refs.append(id)
	refs.sort()
	attach.visible=not host.pending and (selected!="") and (target!="")
	attach.text="Detach" if assigned else "Replace" if actual else "Attach"
	attach.tooltip_text="Prepare an English request to change the attachment."
	heading.text=scene.props[target].name if target else "Test sphere"
	indicator.text="ATTACHED" if assigned else "ISOLATED TRIAL" if selected else "NO COMPONENT"
	indicator.tooltip_text="Trial state is separate from the player and disappears when the preview closes."
	origin.text=("%s   /   %d object%s"%[selected,refs.size(),"" if refs.size()==1 else "s"]) if selected else "Build your first component"
	origin.tooltip_text=origin.text
	result={}
	compiled={}
	var parameters=applied.get("params",{}) if assigned else {}
	pages={}
	if selected:
		compiled=System.compile_component(definition)
		result=System.test_component(definition,compiled)
		pages.GDScript=compiled.get("source","")
		pages.Shader=compiled.get("shader","")
		if not pages.Shader:pages.Shader="No shader. Keeps the object's existing materials."
		pages.Rules=_rules(definition,parameters,refs)
		pages.Tests=_test_text()
	else:
		pages.Rules="""Components add scripted behavior or shaders to objects.

1. Pick an object or keep Standalone.
2. Try a sample or describe the behavior below.
3. Preview and test with the controls on the left.

Multiple objects can share one component with separate state."""
	pages.Changes=_changes()
	report.text="Describe a component below or click Try a sample." if not selected else _score()
	report.tooltip_text=report.text
	host._font(report,13,host.MINT if result.get("checks",0)>0 and result.get("passed",false) else host.SOFT)
	if not pages.has(tab):tab="Rules"
	show_tab(tab)
	_reset()
	_mode()
	if host.pending:_say("Preview only. Return to review to apply or discard.",host.AMBER)
	elif selected and not assigned and target:_say("Previewing "+selected+" on props."+target+". Click "+attach.text+" to update.",host.AMBER)
	else:_say("Drag to rotate, scroll to zoom. Tests run in an isolated sandbox.",host.SOFT)

func _rules(definition,overrides,refs):
	var lines=PackedStringArray()
	for item in [["params","Parameters"],["state","Initial state"],["use","On use"],["tick","On each tick"],["look","Shader"]]:
		var key=item[0]
		if not definition.get(key,{}):continue
		lines.append("# "+item[1])
		for name in definition[key]:
			var text="  "+name+" = "+str(definition[key][name])
			if key=="params" and overrides.has(name):text+="    # Here   "+str(overrides[name])
			lines.append(text)
		lines.append("")
	lines.append("# Attached objects")
	if not refs:lines.append("  No objects use this definition yet.")
	for id in refs:
		var values=scene.bindings[id].get("params",{})
		lines.append("  props."+id+("   "+JSON.stringify(values) if values else ""))
	return "\n".join(lines)

func _score():
	var count=result.get("checks",0)
	if not count:return "No saved tests. Add an expectation to check this behavior."
	return "%d check%s   /   %s   ·   Definition tests"%[count,"" if count==1 else "s","Passed" if result.get("passed",false) else "Failed"]

func _test_text():
	var lines=PackedStringArray(["# "+_score(),""])
	var rows=result.get("rows",[])
	for i in rows.size():
		var row=rows[i]
		lines.append(("%02d    "%(i+1))+("PASS" if row.get("passed",false) else "FAIL")+"   "+str(row.get("detail","")))
		lines.append("")
	var cases=scene.components[selected].get("tests",[])
	if cases:lines.append("# Test definitions\n"+JSON.stringify(cases,"  "))
	else:lines.append("Example for a counter with a count variable\n\nTest "+selected+" after 3 uses expect count = 3.")
	return "\n".join(lines)

func _changes():
	if not host.pending:return "Preview an edit to compare its definitions and attachments with the saved project."
	var lines=PackedStringArray()
	for key in ["components","bindings"]:
		var old=host.db.world.get(key,{})
		var draft=scene.get(key,{})
		var ids=old.keys()
		for id in draft:
			if id not in old:ids.append(id)
		ids.sort()
		for id in ids:
			if old.get(id)==draft.get(id):continue
			lines.append("# "+key+"."+id)
			for section in ["component","params","state","use","tick","look","tests"]:
				var a=old.get(id,{}).get(section)
				var b=draft.get(id,{}).get(section)
				if a==b:continue
				if a!=null:lines.append("−   "+section+"   "+JSON.stringify(a))
				if b!=null:lines.append("+   "+section+"   "+JSON.stringify(b))
			if id not in old:lines.append("Added")
			if id not in draft:lines.append("Removed")
			lines.append("")
	if not lines:return "This draft makes no changes to components or their attachments."
	return "\n".join(lines)

func show_tab(label):
	if not pages.has(label):return
	tab=label
	for name in tabs:
		tabs[name].visible=pages.has(name)
		host._style_button(tabs[name],name==label)
	source_copy.text="Copy"
	source_copy.tooltip_text="Copy "+label+" to your clipboard."
	source.syntax_highlighter=null
	var highlights=CodeHighlighter.new()
	highlights.number_color=host.AMBER
	highlights.symbol_color=host.SOFT
	highlights.function_color=Color("9ad3fc")
	highlights.member_variable_color=Color("cdc0fa")
	for word in ["func","const","var","static","class_name","extends","return","void","vec3","uniform","float","PASS","shader_type","if","else"]:
		highlights.add_keyword_color(word,host.MINT)
	highlights.add_color_region("#","",host.MINT,true)
	highlights.add_color_region("//","",host.SOFT,true)
	source.syntax_highlighter=highlights
	source.gutters_draw_line_numbers=selected!=""
	source.text=pages[label]
	source.set_caret_line(0)
	source.scroll_vertical=0
	if label=="GDScript" or (label=="Shader" and compiled.get("shader","")):
		# Move to the generated gameplay surface rather than its math support.
		var pattern="void vertex()" if label=="Shader" else "static func on_use("
		var pos=source.text.find(pattern)
		if label=="Shader" and pos>=0:source.scroll_vertical=source.text.left(pos).count("\n")
	source.scroll_horizontal=0

func _copy():
	DisplayServer.clipboard_set(source.text)
	_say("Copied "+("the model request." if pending_prompt else tab+"."),host.MINT)

func _stage(parent):
	model_frame=host._add(parent,Control.new(),true,true)
	model_frame.mouse_filter=Control.MOUSE_FILTER_STOP
	model_frame.gui_input.connect(_rotate)
	var surface=TextureRect.new()
	surface.mouse_filter=Control.MOUSE_FILTER_IGNORE
	surface.expand_mode=TextureRect.EXPAND_IGNORE_SIZE
	surface.stretch_mode=TextureRect.STRETCH_SCALE
	model_frame.add_child(surface)
	surface.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	view=SubViewport.new()
	view.own_world_3d=true
	view.msaa_3d=Viewport.MSAA_4X
	view.render_target_update_mode=SubViewport.UPDATE_WHEN_VISIBLE
	model_frame.add_child(view)
	surface.texture=view.get_texture()
	camera=Camera3D.new()
	camera.projection=Camera3D.PROJECTION_ORTHOGONAL
	camera.near=0.01
	camera.far=500.0
	var env=Environment.new()
	env.background_mode=Environment.BG_COLOR
	env.background_color=Color("101921")
	env.ambient_light_source=Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color=Color("eef2ff")
	env.ambient_light_energy=0.53
	camera.environment=env
	view.add_child(camera)
	for light in [[-50,-35,"fff0e9",1.13],[-18,140,"a6efe7",1.3],[-25,50,"aacbff",0.33]]:
		var sun=DirectionalLight3D.new()
		view.add_child(sun)
		sun.rotation_degrees=Vector3(light[0],light[1],0)
		sun.light_color=Color(light[2])
		sun.light_energy=light[3]
	model_frame.resized.connect(_pose)

func _distance(v):
	distance_label.text="%.1f m"%v
	if data:data.pos=[v,0.0]

func _pose():
	if not view:return
	var dims=model_frame.size
	if dims.x<2 or dims.y<2:return
	var ratio=minf(1.5,1400.0/maxf(dims.x,dims.y))
	view.size=Vector2i(dims*ratio)
	var aim=box.get_center()
	camera.position=aim+Vector3(sin(turns)*cos(tilt),sin(tilt),cos(turns)*cos(tilt))*160.0
	camera.look_at(aim)
	var span=(camera.global_transform.affine_inverse()*box).size
	camera.size=maxf(0.4,maxf(span.y,span.x*dims.y/dims.x))*1.35/zoom

func _rotate(event):
	if event is InputEventMouseButton and event.pressed and event.button_index in [MOUSE_BUTTON_WHEEL_DOWN,MOUSE_BUTTON_WHEEL_UP]:
		zoom=clampf(zoom*(1.12 if event.button_index==MOUSE_BUTTON_WHEEL_UP else 1/1.12),0.3,4.0)
		_pose()
		model_frame.accept_event()
	if event is InputEventMouseMotion and event.button_mask&MOUSE_BUTTON_MASK_LEFT:
		turns-=event.relative.x*0.012
		tilt=clampf(tilt+event.relative.y*0.009,-1.38,1.38)
		_pose()
		model_frame.accept_event()

func _reset():
	if model:model.free()
	var obj=Store.Graph.Playable.prop(scene,target,scene.props[target]) if target else {"kind":"sphere","name":"Preview","color":"#3c86ba"}
	model=art.prop(obj,{},true)
	view.add_child(model)
	var bounds=[]
	for mesh in model.find_children("*","MeshInstance3D",true,false):
		if mesh.mesh and not mesh.get_meta("skip_finish",false):bounds.append(mesh.global_transform*mesh.get_aabb())
	box=bounds[0] if bounds else AABB(Vector3(-0.5,0,-0.5),Vector3.ONE)
	for b in bounds:box=box.merge(b)
	turns=0.66
	tilt=0.35
	zoom=1.0
	_pose()
	machine=null
	data={}
	for b in [use_button,run_button,reset_button,distance_slider]:b.visible=(selected!="")
	distance_slider.get_parent().visible=(selected!="")
	if not selected:
		readout.text="Test state appears here. Click Try a sample to load an example."
		return
	var stored=scene.get("bindings",{}).get(target,{})
	var binding=stored if stored.get("component","")==selected else {"component":selected}
	var sandbox={"components":{selected:scene.components[selected]},"bindings":{"trial":binding},"props":{"trial":{"zone":"main","pos":[0.0,0.0]}}}
	machine=System.new()
	var error=machine.setup(sandbox)
	if error:
		_say(error,host.RED)
		machine=null
		return
	data={"hp":100,"flags":{},"zone":"main","pos":[distance_slider.value,0.0],"components":System.initial(sandbox)}
	machine.mount(data,"trial",model)
	_display()

func _act(steps):
	if not machine:return
	var error=""
	if steps==0:error=machine.use(data,"trial")
	else:
		for i in steps:
			error=machine.tick(data,0.05)
			if error:break
	if error:_say(error,host.RED)
	_display()

func _display():
	machine.sync_visuals(data,{"trial":model})
	var current=data.components.trial
	var line=PackedStringArray()
	for k in current.values:line.append(k+"  "+str(current.values[k]))
	for k in data.flags:line.append(k+"  "+("true" if data.flags[k] else "false"))
	readout.clear()
	readout.push_color(host.MINT)
	readout.add_text("Uses   %d      ·      Time   %.2f s      ·      HP   %s      ·      Speed   %s×\n"%[current.uses,current.time,str(data.hp),str(current.speed)])
	readout.pop()
	readout.add_text("      /      ".join(line) if line else "No stored values.")


func _mode():
	var waiting=not pending_prompt.is_empty()
	var active=host._configured_provider()
	var has_ai=active != ""
	var attached=scene.get("bindings",{}).get(target,{}).get("component","")
	ai_label.text=host.ai_label.text
	ai_button.disabled=busy or waiting
	shared.visible=has_ai and (attached!="") and not waiting
	close_button.text="Cancel" if busy else ("Back to review" if not host.pending.is_empty() else "Back")
	for btn in [target_picker,attach,shared,starter]:btn.disabled=busy or waiting
	chooser.disabled=busy or waiting or not selected
	search.editable=not busy and not waiting
	entry.editable=not busy
	prepare.disabled=busy
	starter.visible=not waiting
	back_to_editor.visible=waiting
	chips.visible=not waiting
	if not waiting:
		entry.placeholder_text="Describe what this object should do or how it should look." if has_ai else ("Connect an AI in AI setup." if host.no_provider_mode == host.NoProviderMode.BLOCK_AND_PROMPT else "Enter component commands (one per line) or connect an AI.")
		prepare.text="Working..." if busy else ("Generate" if has_ai else "Preview")
		if has_ai:
			unsent.text=("Edit "+attached if attached else "Create for "+target) if target else "Create reusable component"
		else:
			unsent.text=""
		unsent.tooltip_text=unsent.text
	else:
		entry.placeholder_text="Paste the JSON object from your model."
		prepare.text="Review reply"
		unsent.text="Review context before sharing"
		source_copy.text="Copy request"

func _cancel_prompt():
	if not pending_prompt:return
	pending_prompt=""
	entry.text=request_text
	_inspect()
	entry.grab_focus()

func prepare_external(text:String):
	if busy or closed or host.pending:return
	var body=text.strip_edges()
	if not body:return
	var context=_focus()
	var prompt=Specialist.prompt(body,scene,context)
	if not prompt.contains("\n"):
		_say(prompt,host.RED)
		return
	request_text=body
	prepared_focus=context
	pending_prompt=prompt
	_mode()
	origin.text="EXTERNAL REQUEST"
	source.syntax_highlighter=null
	source.text=prompt
	source.scroll_vertical=0
	report.text="Review the context before copying."
	report.tooltip_text=report.text
	entry.clear()
	entry.grab_focus()
	_say("Copy the request to your model, then paste its JSON reply below.",host.SOFT)

func submit():
	if busy or closed or host.pending:return
	var text=entry.text.strip_edges()
	if not text:
		_say("Paste the model reply first." if pending_prompt else "Describe a component or click Try a sample.",host.AMBER)
		return
	if version!=host.db.revision or host.db.check_disk():
		_say("Project changed on disk. Reload before making a new edit.",host.RED)
		return
	var context=_focus()
	var plan={}
	var review={}
	var active=host._configured_provider()
	if pending_prompt:
		var raw=text.trim_prefix("```json").trim_prefix("```").trim_suffix("```").strip_edges()
		plan=Specialist.accept(raw,scene,prepared_focus)
	elif active != "":
		busy=true
		_mode()
		var names={"chatgpt":"ChatGPT","claude":"Claude","gemini":"Gemini"}
		_say("Waiting for "+names.get(active,"local model")+"...",host.AMBER)
		review={"text":text,"component":context.duplicate()}
		host.model.correction.connect(_correction)
		host.model.waiting.connect(_waiting)
		plan=await Specialist.request(host.model,text,scene,context,host.ai_model,review)
		if not is_instance_valid(host) or not is_inside_tree():return
		host.model.correction.disconnect(_correction)
		host.model.waiting.disconnect(_waiting)
		busy=false
		_mode()
		if version!=host.db.revision or host.pending or host.db.check_disk():
			_say("Project changed while waiting for the model. Reload and try again.",host.RED)
			return
	else:
		if host.no_provider_mode == host.NoProviderMode.BLOCK_AND_PROMPT:
			_say("No AI provider connected. Click AI setup first.",host.AMBER)
			return
		plan=English.plan(text,scene,context)
	var trial=Store.apply(scene,plan)
	if trial.has("error"):
		var msg=str(trial.error)
		if active == "" and not pending_prompt:
			msg="No AI connected. Open AI setup for free-form prompts. ("+msg+")"
		_say(msg,host.RED)
		return
	if not Store.compare(scene,trial.world):
		_say("Nothing changed.",host.AMBER)
		return
	if target and not trial.world.props.has(target):context={}
	context.erase("shared")
	var proposed=trial.world
	if context.is_empty():
		for id in proposed.get("bindings",{}):
			if proposed.bindings[id]!=scene.get("bindings",{}).get(id):
				target=id
				context={"table":"props","id":id}
				break
	host._preview(proposed,context,[],false,{},review.get("notes",[]))
	if not host.pending:
		_say("No changes proposed. Check your request.",host.RED)
		return
	if review.has("proposal"):
		host.pending.model_request={"text":review.text,"proposal":review.proposal,"component":review.component}
		host._controls()
	pending_prompt=""
	tab="Rules"
	_load()

func _correction(messages:Array):
	_say("\n".join(messages),host.AMBER)

func _waiting(message:String,_seconds:int):
	if message:_say(message,host.AMBER)

func dismiss():
	if busy:
		host.model.cancel_request()
		return
	if closed:return
	closed=true
	host.component_board=null
	host.full_screen.show()
	if is_instance_valid(previous) and previous.is_visible_in_tree():previous.grab_focus()
	hide()
	queue_free()

func _input(event):
	if not is_visible_in_tree() or not event is InputEventKey or not event.pressed or event.echo:return
	if event.keycode==KEY_ESCAPE:
		get_viewport().set_input_as_handled()
		if pending_prompt:_cancel_prompt()
		else:dismiss()

