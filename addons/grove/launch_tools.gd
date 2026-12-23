@tool
extends Control
## Account and contact controls. Neither is part of an exported game.
const Protocol=preload("res://addons/grove/plan_protocol.gd")
const BACKENDS=["chatgpt","claude","gemini","venice","ollama","gguf"]
const REPORT_PAGE=6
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
var effort_picker
var visual_toggle:CheckBox
var internet_toggle:CheckBox
var jobs_spin:SpinBox
var listed=[]
var test_btn
var apply_btn
var sample_btn
var leave_btn
var report_text
var notes
var include_device
var pending=false
var models=[]
var _was_editor=true
var _was_focused=false
var _was_free_board=false

static func connect_ai(editor):
	_open(editor,0)

static func report(editor):
	_open(editor,REPORT_PAGE)

static func _open(editor,page:int):
	if editor.get_node_or_null("LaunchTools") or editor.busy:return
	if editor.focused and (editor.focused.locked or editor.focused.jobs.has_active() or not editor.focused.session.pending.is_empty() or page==REPORT_PAGE):return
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
	_was_editor=host.full_screen.visible
	_was_focused=host.focused!=null and host.focused.visible
	_was_free_board=host.get("free_board")!=null and host.free_board.visible
	host.full_screen.hide()
	if host.focused:host.focused.hide()
	if _was_free_board:host.free_board.hide()
	var root=host._card(self,host.INK,18,true,true)
	root.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	var sheet=host._box(root,true,true,true,14)
	var top=host._box(sheet,false,true,false,12)
	host._label(top,"GROVE",host.MINT,16)
	host._label(top,"/ Bug report" if page==REPORT_PAGE else "/ AI setup",host.TEXT,20,true)
	leave_btn=host._button(top,"Back to editor",close)
	var scroll=host._add(sheet,ScrollContainer.new(),true,true)
	scroll.horizontal_scroll_mode=ScrollContainer.SCROLL_MODE_DISABLED
	var frame=host._box(scroll,false,true,true,0)
	host._add(frame,Control.new(),true)
	var column=host._box(frame,true,true,false,14)
	column.size_flags_stretch_ratio=5
	host._add(frame,Control.new(),true)
	if page!=REPORT_PAGE:
		var nav=host._box(column,false,true)
		for title in ["ChatGPT","Claude","Gemini","Venice","Ollama","GGUF bridge"]:
			tabs.append(host._button(nav,title,_switch.bind(tabs.size())))
		host._add(nav,Control.new(),true)
		tabs.append(host._button(nav,"No AI (offline)",_offline))
		visual_toggle=host._add(column,CheckBox.new())
		host._font(visual_toggle,14,host.TEXT)
		visual_toggle.text="Send preview pictures to the model"
		visual_toggle.button_pressed=host.model.visual_review
		visual_toggle.tooltip_text="Renders modest Grove viewport pictures of visual changes so the model can spot and fix mistakes. Each picture uses input tokens. Saved across editor restarts."
		visual_toggle.toggled.connect(func(on:bool):
			host.model.visual_review=on
			host.ModelEyes.save_enabled(on,host.model.eyes_prefs_path))
		internet_toggle=host._add(column,CheckBox.new())
		host._font(internet_toggle,14,host.TEXT)
		internet_toggle.text="Internet access"
		internet_toggle.button_pressed=host.model.internet_access
		internet_toggle.tooltip_text="Allows sandboxed builds and Play to reach the public internet through an isolated network (host and local network stay closed). Turn off for completely offline sandboxes. Saved across editor restarts."
		internet_toggle.toggled.connect(func(on:bool):
			host.model.internet_access=on
			host.FreeBoard.Sandbox.save_internet_enabled(on,host.model.internet_prefs_path))
		var jobs_row=host._box(column,false,true)
		host._label(jobs_row,"Model jobs at once",host.TEXT,14)
		jobs_spin=host._add(jobs_row,SpinBox.new())
		host._entry(jobs_spin.get_line_edit())
		jobs_spin.min_value=1
		jobs_spin.max_value=100
		jobs_spin.allow_greater=true
		jobs_spin.step=1
		jobs_spin.rounded=true
		jobs_spin.value=host.jobs.max_concurrent
		jobs_spin.tooltip_text="How many model edits run at once. Higher counts spend your provider plan faster. Local GGUF runs 1 at a time. Saved across editor restarts."
		jobs_spin.value_changed.connect(func(v:float):
			host.jobs.set_concurrency(int(v))
			if host.focused:host.focused.jobs.set_concurrency(int(v)))
		_label(jobs_row,"Higher counts spend your plan faster. Local GGUF runs 1 at a time.",host.SOFT,12)
	content=host._box(column,true,true,false,13)
	message=_label(sheet,"",host.SOFT)
	if page==REPORT_PAGE:
		kind=REPORT_PAGE
		_feedback()
	else:_switch(page)
	leave_btn.grab_focus()

func _clear():
	for child in content.get_children():
		content.remove_child(child)
		child.queue_free()
	accounts=null
	picker=null
	effort_picker=null
	sample_btn=null
	test_btn=null
	apply_btn=null

func _switch(i):
	if pending:return
	_clear()
	kind=i
	for j in tabs.size():host._style_button(tabs[j],i==j)
	if kind==0:_chat()
	elif kind in [1,2,3]:_hosted()
	else:_local()
	_status("Applies to this editor session.",host.SOFT)

func _status(text,color):
	message.text=text
	message.add_theme_color_override("font_color",color)

func _chat():
	var panel=_section()
	_label(panel,"ChatGPT",host.TEXT,23)
	_label(panel,"Sign in with a ChatGPT Plus or Pro account in your browser. Requests use your plan limits.",host.SOFT)
	_label(panel,"Prompts send your request and scene data to OpenAI. Review each change before applying.",host.TEXT)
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
	_label(panel2,"Model",host.MINT,16)
	_label(panel2,"Test connection loads your available models without sending scene data.",host.SOFT)
	_picker(panel2)
	var try_row=host._box(panel2,false,true)
	sample_btn=host._button(try_row,"Test one prompt",_try_model)
	_label(try_row,"Sends one test prompt with no scene data.",host.SOFT,13)
	_options(account.catalog,account.selected)
	test_btn.disabled=not account.allowed()
	_label(panel2,"Grove keeps session tokens in memory only. Sign out clears the session. Disk storage holds only a device ID and account hash.",host.SOFT,13)

func _picker(section):
	var row=host._box(section,false,true)
	picker=host._add(row,OptionButton.new(),true)
	picker.fit_to_longest_item=false
	picker.clip_text=true
	host._style_button(picker)
	picker.item_selected.connect(_efforts)
	effort_picker=host._add(row,OptionButton.new())
	host._style_button(effort_picker)
	effort_picker.tooltip_text="At higher effort, the model thinks longer on each request and uses more tokens."
	test_btn=host._button(row,"Test connection",_test)
	apply_btn=host._button(row,"Use ChatGPT plan" if not kind else "Use model",_use,true)

func _options(rows,preferred=""):
	listed=rows
	picker.clear()
	var index=0
	for i in rows.size():
		picker.add_item(rows[i].label)
		picker.set_item_metadata(i,rows[i].slug)
		if rows[i].slug==preferred:index=i
	if not rows:picker.add_item("Test connection to load models")
	picker.select(index)
	picker.disabled=rows.is_empty()
	apply_btn.disabled=rows.is_empty()
	if sample_btn:sample_btn.disabled=rows.is_empty()
	_efforts(index)

# Lists the levels the provider documents for the picked model, with its
# default selected, or hides the picker when the model has no levels.
func _efforts(index:int):
	effort_picker.clear()
	var row=listed[index] if listed else {}
	var levels=row.get("efforts",[])
	effort_picker.visible=not levels.is_empty()
	var chosen=row.get("effort","")
	# Reopening AI setup on the model in use keeps the level saved with it.
	var in_use=host.ai_backend==BACKENDS[kind] and row.get("slug")==host.ai_model
	if in_use and host.model.effort in levels:chosen=host.model.effort
	for level in levels:
		effort_picker.add_item("Effort: "+level)
		effort_picker.set_item_metadata(effort_picker.item_count-1,level)
		if level==chosen:effort_picker.select(effort_picker.item_count-1)

func _hosted():
	var panel=_section()
	if kind==1:
		_label(panel,"Claude",host.TEXT,23)
		_label(panel,"Run ant auth login in a terminal to sign in to the Claude Console, or set ANTHROPIC_API_KEY. Then start tools/bridge.",host.SOFT)
		_label(panel,"Anthropic bills API use to your Console organization. Max, Ultra and Team plans include monthly API credits. Claim them in your claude.ai billing settings.",host.SOFT)
		_label(panel,"Prompts send your request and scene data to Anthropic. Review each change before applying.",host.TEXT)
	elif kind==2:
		_label(panel,"Gemini",host.TEXT,23)
		_label(panel,"Create an API key in Google AI Studio and set GEMINI_API_KEY before you start tools/bridge.",host.SOFT)
		_label(panel,"Google AI Pro and Ultra plans include monthly API credits for paid keys. Claim them in AI Studio.",host.SOFT)
		_label(panel,"Prompts send your request and scene data to Google. Google can use free-tier prompts to improve its products.",host.TEXT)
	else:
		_label(panel,"Venice",host.TEXT,23)
		_label(panel,"Create an Inference API key at venice.ai/settings/api and set VENICE_API_KEY before you start tools/bridge.",host.SOFT)
		_label(panel,"Venice is paid per use from your USD, DIEM or credit balance. Input / output price per million tokens is shown beside each model.",host.SOFT)
		_label(panel,"Prompts send your request and scene data to Venice (with Venice's default system prompt turned off). Review each change before applying.",host.TEXT)
	_label(panel,"Test connection lists your models without sending scene data.",host.SOFT)
	_picker(panel)
	_options([])
	var row=host._box(panel,false,true)
	host._button(row,"Setup guide",func():OS.shell_open(ProjectSettings.globalize_path("res://docs/CP10-AI.md")))

func _local():
	models=[]
	var panel=_section()
	_label(panel,"Ollama" if kind==4 else "GGUF bridge",host.TEXT,23)
	_label(panel,"Start Ollama with a local model installed. Grove skips remote and cloud models." if kind==4 else "Start tools/bridge with a local GGUF file. See docs/MODELS.md for setup.",host.SOFT)
	_label(panel,"Test connection lists local models without sending scene data.",host.TEXT)
	_picker(panel)
	_options([])
	var row=host._box(panel,false,true)
	host._button(row,"Setup guide",func():OS.shell_open(ProjectSettings.globalize_path("res://docs/MODELS.md")))
	host._button(row,"Use grove.agents.json defaults",_defaults)
	_label(panel,"Picking a model here overrides grove.agents.json for this session. Edit grove.agents.json to set per-role models.",host.SOFT)

func _working(value:bool):
	pending=value
	for node in tabs:node.disabled=value
	for node in content.find_children("*","BaseButton",true,false):node.disabled=value
	leave_btn.text="Cancel" if value else "Back to editor"

func _continue_login():
	var client=accounts.get_item_metadata(accounts.selected) if accounts else ""
	_signin(client=="",client)

func _signin(other:bool,client=""):
	if pending:return
	_working(true)
	_status("Finish sign-in in your browser, then return here.",host.MINT)
	var r=await account.sign_in(host.model,other,client)
	if not is_inside_tree():return
	_working(false)
	_switch(0)
	if r.has("error"):_status(r.error,host.AMBER)
	else:_status("Connected. Pick a model and click Use ChatGPT plan.",host.MINT)

func _disconnect():
	if pending:return
	_working(true)
	_status("Signing out...",host.SOFT)
	var r=await account.sign_out(host.model)
	if host.ai_backend=="chatgpt":host.ai_backend=""
	host._ai_changed()
	_working(false)
	_switch(0)
	_status(r.get("error","Signed out. No AI connected."),host.AMBER if r.has("error") else host.MINT)

func _test():
	if pending:return
	_working(true)
	_status("Checking connection...",host.MINT)
	var r
	if not kind:r=await account.test_connection(host.model)
	else:
		var url=host.Model.BRIDGE+"/api/models"
		if kind==1:url=host.Model.BRIDGE+"/api/claude/models"
		if kind==2:url=host.Model.BRIDGE+"/api/gemini/models"
		if kind==3:url=host.Model.BRIDGE+"/api/venice/models"
		if kind==4:url=host.Model.OLLAMA+"/api/tags"
		r=await host.model._http(url)
		models=[]
		if r.get("models") is Array:
			for item in r.models:
				if kind in [1,2,3] and item is Dictionary:
					var lbl=str(item.get("label",item.id))
					var row={"slug":item.id,"label":lbl,"efforts":item.get("efforts",[]),"effort":item.get("effort","")}
					if item.has("vision"): row.vision=bool(item.vision)
					if item.has("context_limit"): row.context_limit=int(item.context_limit)
					if item.get("pricing") is Dictionary: row.pricing=item.pricing
					models.append(row)
					continue
				var id=""
				if kind==4 and item is Dictionary:id=host.Model._installed({"models":[item]},"")
				if kind==5 and item is String and item.to_lower().ends_with(".gguf"):id=item
				if not id:continue
				var row={"slug":id,"label":id}
				if kind==4:row.merge(_ollama_efforts(await host.model._http(host.Model.OLLAMA+"/api/show",{"model":id})))
				models.append(row)
	if not is_inside_tree():return
	_working(false)
	var choices=account.catalog if not kind else models
	var preferred=account.selected if not kind else host.ai_model
	# Preselect the provider's default model until the user picks one of its models.
	if kind==1 and host.ai_backend!="claude":preferred="claude-opus-5-5"
	if kind==2 and host.ai_backend!="gemini":preferred="gemini-helium"
	if kind==3 and host.ai_backend!="venice":preferred="deepseek-v4-1-flash-uncensored"
	_options([] if r.has("error") else choices,preferred)
	if r.has("error"):_status(r.error,host.AMBER)
	elif not choices:_status("No models found. Install or enable a model first.",host.AMBER)
	else:_status("Found %d models."%choices.size(),host.MINT)

# Ollama's /api/show lists a model's thinking values and its default
# (https://docs.ollama.com/capabilities/thinking). Strings are named levels;
# true and false only turn thinking on or off, so they get no effort choice.
static func _ollama_efforts(show:Dictionary)->Dictionary:
	var thinking=show.get("thinking")
	if not thinking is Dictionary or not thinking.get("values") is Array:return {}
	var levels=thinking.values.filter(func(value):return value is String)
	if not thinking.get("default") in levels:return {}
	return {"efforts":levels,"effort":thinking.default}

func _try_model():
	if pending or not account.allowed() or not sample_btn or sample_btn.disabled:return
	var chosen=picker.get_item_metadata(picker.selected)
	_working(true)
	_status("Testing model...",host.MINT)
	var result=await account.probe(host.model,chosen)
	_working(false)
	test_btn.disabled=not account.allowed()
	_status(result.get("error","Test passed. Click Use ChatGPT plan to use this model."),host.AMBER if result.has("error") else host.MINT)

func _use():
	if pending or apply_btn.disabled:return
	var choice=picker.get_item_metadata(picker.selected)
	var row=listed[picker.selected] if picker.selected>=0 and picker.selected<listed.size() else {}
	var vision_known=row.has("vision")
	var vision_ok=bool(row.get("vision",true))
	var ctx_limit=int(row.get("context_limit",0))
	var pricing:Dictionary=row.get("pricing",{}) if row.get("pricing") is Dictionary else {}
	var effort=effort_picker.get_item_metadata(effort_picker.selected) if effort_picker.visible else ""
	var named=choice+", "+effort+" effort" if effort else choice
	if kind==0:
		if not account.allowed():return
		account.selected=choice
		account.enabled=true
		_finish("chatgpt",choice,"AI set to ChatGPT ("+named+").",effort,vision_known,vision_ok,ctx_limit,{},row.get("efforts",[]))
	else:
		account.enabled=false
		_finish(BACKENDS[kind],choice,"AI set to "+named+".",effort,vision_known,vision_ok,ctx_limit,pricing,row.get("efforts",[]))

func _defaults():
	if pending:return
	account.enabled=false
	_finish("local","","AI set to grove.agents.json defaults.")

func _offline():
	if pending:return
	account.enabled=false
	_finish("","","AI disconnected.")

func _finish(backend:String,chosen_model:String,text:String,effort:="",vision_known:bool=false,vision_ok:bool=true,ctx_limit:int=0,pricing:Dictionary={},efforts:Array=[]):
	host._set_ai(backend,chosen_model,effort,vision_known,vision_ok,ctx_limit,pricing,efforts)
	close()
	host._notify(text,host.MINT)

static func diagnostic(detail:String,device:bool)->String:
	var extra=""
	if device:
		extra="\nSystem · "+OS.get_name()+" / "+Engine.get_architecture_name()+"\nDisplay · "+DisplayServer.get_name()+" / "+RenderingServer.get_current_rendering_method()+"\n"
	return "Grove Studio · Godot "+Engine.get_version_info().string+"\n"+extra+"\n"+detail.strip_edges()+"\n"

func _feedback():
	var p=_section()
	_label(p,"Bug report",host.TEXT,23)
	_label(p,"Describe how to reproduce the issue. Remove private scene data, file paths, and account details before sharing.",host.SOFT)
	notes=host._add(p,TextEdit.new(),true)
	notes.custom_minimum_size.y=118
	host._entry(notes)
	notes.text="What I wanted to do\n\nSteps to reproduce\n\nExpected\n\nActual\n"
	notes.wrap_mode=TextEdit.LINE_WRAPPING_BOUNDARY
	notes.text_changed.connect(_refresh_report)
	include_device=host._add(p,CheckBox.new())
	host._font(include_device,14,host.TEXT)
	include_device.text="Include OS, CPU architecture, and renderer"
	include_device.toggled.connect(func(_v):_refresh_report())
	var b=_section()
	_label(b,"Report text",host.MINT,15)
	report_text=host._add(b,TextEdit.new(),true)
	report_text.custom_minimum_size.y=142
	report_text.editable=false
	report_text.wrap_mode=TextEdit.LINE_WRAPPING_BOUNDARY
	host._entry(report_text)
	_refresh_report()
	var row=host._box(b)
	host._button(row,"Copy report",func():
		DisplayServer.clipboard_set(report_text.text)
		_status("Copied to clipboard.",host.MINT),true)
	host._button(row,"Support guide",func():OS.shell_open(ProjectSettings.globalize_path("res://SUPPORT.md")))
	_status("Grove does not upload this report. Copy and paste it where you file issues.",host.SOFT)

func _refresh_report():
	report_text.text=diagnostic(notes.text,include_device.button_pressed)

func close():
	if pending:
		account.cancel=true
		_status("Cancelling connection check...",host.AMBER)
		return
	host.full_screen.visible=_was_editor
	if host.focused and _was_focused:
		host.focused.show()
		host.focused._details()
	if host.get("free_board") and _was_free_board:
		host.free_board.show()
		if host.free_board.has_method("_refresh_ai_header"): host.free_board._refresh_ai_header()
	if is_instance_valid(previous) and previous.is_visible_in_tree():previous.grab_focus()
	host.remove_child(self)
	queue_free()

func _unhandled_key_input(event):
	if event is InputEventKey and event.pressed and event.keycode==KEY_ESCAPE:
		get_viewport().set_input_as_handled()
		close()
