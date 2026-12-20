@tool
extends Control
## Account and contact controls. Neither is part of an exported game.
const Protocol=preload("res://addons/grove/plan_protocol.gd")
var host
var account
var previous
var tabs=[]
var kind=0
var body
var content
var message
var accounts
var picker
var test_btn
var apply_btn
var sample_btn
var leave_btn
var report_text
var notes
var include_device
var pending=false
var local_models=[]

static func connect_ai(editor):
	_open(editor,0)

static func report(editor):
	_open(editor,3)

static func _open(editor,page:int):
	if editor.get_node_or_null("LaunchTools") or editor.busy or editor.focused:return
	var panel=load("res://addons/grove/launch_tools.gd").new()
	panel.name="LaunchTools"
	editor.add_child(panel)
	panel.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	panel.open(editor,page)

func _label(parent,text,color,sz=14):
	var line=host._label(parent,text,color,sz,true)
	line.text_overrun_behavior=TextServer.OVERRUN_NO_TRIMMING
	line.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
	return line

func _section():
	return host._box(host._card(content,host.PANEL,18,true),true,true,false,10)

func open(editor,page):
	host=editor
	account=host.model.plan_account
	previous=get_viewport().gui_get_focus_owner()
	host.full_screen.hide()
	var root=host._card(self,host.INK,18,true,true)
	root.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	var sheet=host._box(root,true,true,true,14)
	var top=host._box(sheet,false,true)
	host._label(top,"GROVE   /",host.MINT,15)
	host._label(top,"Feedback and bug reports" if page==3 else "AI setup",host.TEXT,21,true)
	leave_btn=host._button(top,"Back to scene",close)
	var scroll=host._add(sheet,ScrollContainer.new(),true,true)
	scroll.horizontal_scroll_mode=ScrollContainer.SCROLL_MODE_DISABLED
	var frame=host._box(scroll,false,true,true,0)
	host._add(frame,Control.new(),true)
	var column=host._box(frame,true,true,false,14)
	column.size_flags_stretch_ratio=5
	host._add(frame,Control.new(),true)
	if page!=3:
		var nav=host._box(column,false,true)
		for title in ["ChatGPT plan","Ollama","GGUF bridge"]:
			tabs.append(host._button(nav,title,_switch.bind(tabs.size())))
		host._add(nav,Control.new(),true)
		tabs.append(host._button(nav,"Use offline English",_offline))
	content=host._box(column,true,true,false,13)
	message=_label(sheet,"",host.SOFT)
	if page==3:
		kind=3
		_feedback()
	else:_switch(page)
	leave_btn.grab_focus()

func _clear():
	for child in content.get_children():
		content.remove_child(child)
		child.queue_free()
	accounts=null
	picker=null
	sample_btn=null
	test_btn=null
	apply_btn=null

func _switch(i):
	if pending:return
	_clear()
	kind=i
	for j in tabs.size():host._style_button(tabs[j],i==j)
	if kind==0:_chat()
	else:_local()
	_status("Account choices apply to this editor session. English and Brief work without connecting.",host.SOFT)

func _status(text,color):
	message.text=text
	message.add_theme_color_override("font_color",color)

func _chat():
	var panel=_section()
	_label(panel,"Use your ChatGPT plan",host.TEXT,23)
	_label(panel,"Eligible Plus and Pro users can authorize Grove in a browser. Your plan limits or available credits apply. Grove has no separate AI fee.",host.SOFT)
	_label(panel,"When you use an AI mode, OpenAI receives your prompt, the specialist’s instructions and relevant project data. A team or plan can make several requests. Review proposals before applying them.",host.TEXT)
	var row=host._box(panel,false,true)
	if account.connected():
		host._label(row,account.identity,host.MINT,15,true)
		if not account.allowed():host._button(row,"Enable plan usage",_signin.bind(false),true)
		host._button(row,"Sign out",_disconnect)
	else:
		if FileAccess.file_exists(account.registration_path):
			var reg=account.registration()
			if reg.get("profiles",{}).size():
				accounts=host._add(row,OptionButton.new(),true)
				host._style_button(accounts)
				accounts.fit_to_longest_item=false
				accounts.clip_text=true
				for id in reg.profiles:
					var index=accounts.item_count
					accounts.add_item("ChatGPT · "+reg.profiles[id].left(8))
					accounts.set_item_metadata(index,id)
					if id==reg.client:accounts.select(index)
				accounts.add_item("Add another account")
				accounts.set_item_metadata(accounts.item_count-1,"")
		host._button(row,"Continue with ChatGPT",_continue_login,true)
	host._button(row,"Manage usage",func():OS.shell_open(Protocol.USAGE))
	var panel2=_section()
	_label(panel2,"Choose a model",host.MINT,16)
	_label(panel2,"Test connection checks the model list without sending your scene. The selected model powers the current specialist, AI team and Plan + ChatGPT.",host.SOFT)
	_picker(panel2)
	var try_row=host._box(panel2,false,true)
	sample_btn=host._button(try_row,"Try one prompt",_try_model)
	_label(try_row,"Uses plan allowance for one test, without sending any project content.",host.SOFT,13)
	_options(account.catalog,account.selected)
	test_btn.disabled=not account.allowed()
	_label(panel2,"Session tokens stay in memory. Sign out to request revocation. Only a device ID, client registration and account fingerprint persist locally.",host.SOFT,13)

func _picker(section):
	var row=host._box(section,false,true)
	picker=host._add(row,OptionButton.new(),true)
	picker.fit_to_longest_item=false
	picker.clip_text=true
	host._style_button(picker)
	test_btn=host._button(row,"Test connection",_test)
	apply_btn=host._button(row,"Use ChatGPT plan" if not kind else "Use model",_use,true)

func _options(rows,preferred=""):
	picker.clear()
	var index=0
	for i in rows.size():
		picker.add_item(rows[i].label)
		picker.set_item_metadata(i,rows[i].slug)
		if rows[i].slug==preferred:index=i
	if not rows:picker.add_item("Connect to list available models")
	picker.select(index)
	picker.disabled=rows.is_empty()
	apply_btn.disabled=rows.is_empty()
	if sample_btn:sample_btn.disabled=rows.is_empty()

func _local():
	local_models=[]
	var panel=_section()
	_label(panel,"Ollama on this computer" if kind==1 else "Local GGUF bridge",host.TEXT,23)
	_label(panel,"Start Ollama and install a local model of your choice. This list excludes models marked as remotely hosted." if kind==1 else "Use tools/bridge to load a GGUF model on this computer. See docs/MODELS.md for the setup commands.",host.SOFT)
	_label(panel,"Test connection lists installed models on the loopback interface. No project content is sent.",host.TEXT)
	_picker(panel)
	_options([])
	var row=host._box(panel,false,true)
	host._button(row,"Open setup instructions",func():OS.shell_open(ProjectSettings.globalize_path("res://docs/MODELS.md")))
	host._button(row,"Use specialist defaults",_defaults)
	_label(panel,"An individual model overrides grove.agents.json for this session. To assign different local models to different specialists, use Project → Open specialist configuration.",host.SOFT)

func _working(value:bool):
	pending=value
	for node in tabs:node.disabled=value
	for node in content.find_children("*","BaseButton",true,false):node.disabled=value
	leave_btn.text="Cancel" if value else "Back to scene"

func _continue_login():
	var client=accounts.get_item_metadata(accounts.selected) if accounts else ""
	_signin(client=="",client)

func _signin(other:bool,client=""):
	if pending:return
	_working(true)
	_status("Finish in your browser, then return here to choose the model.",host.MINT)
	var r=await account.sign_in(host.model,other,client)
	if not is_inside_tree():return
	_working(false)
	_switch(0)
	if r.has("error"):_status(r.error,host.AMBER)
	else:_status("Connected. Select a model and choose Use ChatGPT plan.",host.MINT)

func _disconnect():
	if pending:return
	_working(true)
	_status("Signing out…",host.SOFT)
	var r=await account.sign_out(host.model)
	host._ai_changed()
	_working(false)
	_switch(0)
	_status(r.get("error","Signed out. English mode is available offline."),host.AMBER if r.has("error") else host.MINT)

func _test():
	if pending:return
	_working(true)
	_status("Checking model access…",host.MINT)
	var r
	if not kind:r=await account.test_connection(host.model)
	else:
		r=await host.model._http(host.Model.OLLAMA+"/api/tags" if kind==1 else host.Model.BRIDGE+"/api/models")
		local_models=[]
		if r.get("models") is Array:
			for item in r.models:
				var id=""
				if kind==1 and item is Dictionary:id=host.Model._installed({"models":[item]},"")
				if kind==2 and item is String and item.to_lower().ends_with(".gguf"):id=item
				if id:local_models.append({"slug":id,"label":id})
	if not is_inside_tree():return
	_working(false)
	var choices=account.catalog if not kind else local_models
	_options([] if r.has("error") else choices,account.selected if not kind else host.model_id.text)
	if r.has("error"):_status(r.error,host.AMBER)
	elif not choices:_status("No available models. Install or enable a model first.",host.AMBER)
	else:_status("Connection verified. %d available models."%choices.size(),host.MINT)

func _try_model():
	if pending or not account.allowed() or not sample_btn or sample_btn.disabled:return
	var chosen=picker.get_item_metadata(picker.selected)
	_working(true)
	_status("Sending a single test prompt to ChatGPT…",host.MINT)
	var result=await account.probe(host.model,chosen)
	_working(false)
	test_btn.disabled=not account.allowed()
	_status(result.get("error","Answer verified. Choose Use ChatGPT plan to enable editing."),host.AMBER if result.has("error") else host.MINT)

func _use():
	if pending or apply_btn.disabled:return
	var choice=picker.get_item_metadata(picker.selected)
	if kind==0:
		if not account.allowed():return
		account.selected=choice
		account.enabled=true
	else:
		account.enabled=false
		host.model_id.text=choice
	_finish(1,"Using ChatGPT plan · "+choice if not kind else "Using local model · "+choice)

func _defaults():
	if pending:return
	account.enabled=false
	host.model_id.text=""
	_finish(1,"Using local specialist defaults.")

func _offline():
	if pending:return
	account.enabled=false
	_finish(0,"Using documented English commands offline.")

func _finish(index:int,text:String):
	host.provider.select(index)
	host._ai_changed()
	close()
	host._notify(text,host.MINT)

static func diagnostic(detail:String,device:bool)->String:
	var extra=""
	if device:
		extra="\nSystem · "+OS.get_name()+" / "+Engine.get_architecture_name()+"\nDisplay · "+DisplayServer.get_name()+" / "+RenderingServer.get_current_rendering_method()+"\n"
	return "Grove Studio CP10 · Godot "+Engine.get_version_info().string+"\n"+extra+"\n"+detail.strip_edges()+"\n"

func _feedback():
	var p=_section()
	_label(p,"Help improve Grove",host.TEXT,23)
	_label(p,"Describe the smallest example that reproduces the problem. Remove private project content, model replies, file paths and account details before sharing.",host.SOFT)
	notes=host._add(p,TextEdit.new(),true)
	notes.custom_minimum_size.y=118
	host._entry(notes)
	notes.text="What I wanted to make\n\nSteps to reproduce\n\nWhat I expected\n\nWhat happened\n"
	notes.wrap_mode=TextEdit.LINE_WRAPPING_BOUNDARY
	notes.text_changed.connect(_refresh_report)
	include_device=host._add(p,CheckBox.new())
	include_device.text="Include operating system, architecture and renderer"
	include_device.toggled.connect(func(_v):_refresh_report())
	var b=_section()
	_label(b,"Review before sharing",host.MINT,15)
	report_text=host._add(b,TextEdit.new(),true)
	report_text.custom_minimum_size.y=142
	report_text.editable=false
	report_text.wrap_mode=TextEdit.LINE_WRAPPING_BOUNDARY
	host._entry(report_text)
	_refresh_report()
	var row=host._box(b)
	host._button(row,"Copy report",func():
		DisplayServer.clipboard_set(report_text.text)
		_status("Report copied. Paste it in the issue tracker where you downloaded Grove.",host.MINT),true)
	host._button(row,"Support guide",func():OS.shell_open(ProjectSettings.globalize_path("res://SUPPORT.md")))
	_status("Grove never sends this report. Share it with the distributor or repository yourself.",host.SOFT)

func _refresh_report():
	report_text.text=diagnostic(notes.text,include_device.button_pressed)

func close():
	if pending:
		account.cancel=true
		_status("Finishing the current connection check. No model has been selected.",host.AMBER)
		return
	host.full_screen.show()
	if is_instance_valid(previous) and previous.is_visible_in_tree():previous.grab_focus()
	host.remove_child(self)
	queue_free()

func _unhandled_key_input(event):
	if event is InputEventKey and event.pressed and event.keycode==KEY_ESCAPE:
		get_viewport().set_input_as_handled()
		close()
