@tool
extends Control
## Native Godot main screen. Also runs independently via studio.tscn.
# The editor plugin opens or syncs the Godot zone view (zone_view.gd).
signal godot_view_pressed
const Saves=preload("res://runtime/saves.gd")
const Locales=preload("res://runtime/locales.gd")
const Lore=preload("res://runtime/lore.gd")
const Audit=preload("res://addons/grove/audit.gd")
var audit_report={}
const RoomGroup = preload("res://addons/grove/room_group.gd")
const Review = preload("res://addons/grove/change_review.gd")
const LiveStream = preload("res://addons/grove/live_stream.gd")
const Placement = preload("res://addons/grove/scene_placement.gd")
const Store = preload("res://addons/grove/workspace.gd")
const Graph = preload("res://addons/grove/graph.gd")
const English = preload("res://addons/grove/english.gd")
const Model = preload("res://addons/grove/model.gd")
const ModelEyes = preload("res://addons/grove/model_eyes.gd")
const ModelJobs = preload("res://addons/grove/model_jobs.gd")
const Explorer = preload("res://addons/grove/explorer.gd")
const FocusDesk=preload("res://addons/grove/focus_desk.gd")
const FocusWords=preload("res://addons/grove/focus_english.gd")
const PageLens=preload("res://addons/grove/page_lens.gd")
var focused
var full_screen
var enter_after_apply=false
const Parts=preload("res://runtime/partitions.gd")
const PageMap=preload("res://addons/grove/partition_map.gd")
var page_map=PageMap.new()
var page_button:Button
var _layout_info={}
const Terrain = preload("res://runtime/terrain.gd")
const Architecture = preload("res://runtime/architecture.gd")
const LOD = preload("res://runtime/lod.gd")
const Stage = preload("res://addons/grove/stage.gd")
const Brief = preload("res://addons/grove/brief.gd")
const GameDraft = preload("res://addons/grove/game_draft.gd")
const DraftStore = preload("res://addons/grove/draft_store.gd")
const Forge=preload("res://runtime/forge.gd")
const Imported=preload("res://addons/grove/import_mesh.gd")
const SceneSync=preload("res://addons/grove/scene_sync.gd")
const Finish=preload("res://runtime/finish.gd")
const Builds=preload("res://runtime/builds.gd")
const Speech=preload("res://runtime/speech.gd")
const Bake=preload("res://addons/grove/bake.gd")
const Lineup=preload("res://addons/grove/lineup.gd")
const Geometry=preload("res://addons/grove/geometry.gd")
var lineup
const PerformanceReview=preload("res://addons/grove/performance.gd")
var performance
const Planner=preload("res://addons/grove/planner.gd")
const PlanBoard=preload("res://addons/grove/plan_board.gd")
var plan_board
const ChecksBoard=preload("res://addons/grove/checks_board.gd")
var checks_board
const AtelierBoard=preload("res://addons/grove/atelier_board.gd")
var atelier_board
const ContinuityBoard=preload("res://addons/grove/continuity_board.gd")
var continuity_board
const FreeBoard=preload("res://addons/grove/free_board.gd")
var free_board
const ComponentBoard=preload("res://addons/grove/component_board.gd")
var component_board
const TravelBoard=preload("res://addons/grove/travel_board.gd")
const TravelCheck=preload("res://addons/grove/travel_check.gd")
var travel_board
var route_button
const Welcome=preload("res://addons/grove/welcome.gd")
const RecoveryBoard=preload("res://addons/grove/recovery_board.gd")
const Standalone=preload("res://addons/grove/standalone.gd")
const LaunchTools=preload("res://addons/grove/launch_tools.gd")
const ScriptView=preload("res://addons/grove/script_view.gd")
var welcome=Welcome.new()
var ai_label
var manage_usage
var ai_button
const LevelBoard=preload("res://addons/grove/level_board.gd")
var level_board
var floors_button
var planning_active=false
var cancel_requested=false
var retry_notice=""
var cancel_plan:Button
const TexturePanel=preload("res://addons/grove/texture_panel.gd")
var texture_meter=TexturePanel.new()
const Production=preload("res://addons/grove/production.gd")
var preview_voice=Speech.new()
const Modules = preload("res://runtime/modules.gd")
const Settings = preload("res://runtime/settings.gd")
const State = preload("res://runtime/state.gd")
const Simulation = preload("res://runtime/simulation.gd")
var rehearsal
var _sim_source
var timeline
var seconds_shown := 0
const Migration = preload("res://runtime/migration.gd")
const INK = Color("0d1419")
const PANEL = Color("162026")
const LIGHT = Color("202e35")
const LINE = Color("324249")
const TEXT = Color("edf3f1")
const SOFT = Color("a2b5be")
const MINT = Color("87e4c2")
const AMBER = Color("ffbf75")
const RED = Color("ff9983")
const FILL = Control.SIZE_EXPAND_FILL
const ORDER = ["zones","actors","props","goals","enemies","quests","dialogue","items","factions","scripts"]
const LABEL = {"goals":"Goals","zones":"Zones","props":"Objects","actors":"Characters","enemies":"Enemies","items":"Items","quests":"Quests","dialogue":"Dialogue","factions":"Factions","scripts":"Scripts"}
enum NoProviderMode { OFFLINE_FALLBACK, BLOCK_AND_PROMPT }
# Change to NoProviderMode.BLOCK_AND_PROMPT to require AI setup before sending prompts.
const DEFAULT_NO_PROVIDER_MODE := NoProviderMode.OFFLINE_FALLBACK
var no_provider_mode := DEFAULT_NO_PROVIDER_MODE
var ai_backend := ""
var ai_model := ""
var _input_mode := ""
var db = Store.new()
var graph = Graph.new()
var index_world = {}
var model = Model.new()
var jobs = ModelJobs.new()
var jobs_card:PanelContainer
var jobs_box:VBoxContainer
var _active_job_id := 0
var _exclusive_busy := false
var stage = Stage.new()
var tree = Tree.new()
var filter = LineEdit.new()
var input = TextEdit.new()
var revision = preload("res://addons/grove/revision.gd").new()
var live_reply = RichTextLabel.new()
var live_stream = LiveStream.new()
var info = RichTextLabel.new()
var note = Label.new()
var heading = Label.new()
var title = Label.new()
var scope_label = Label.new()
var zone_pick = OptionButton.new()
var focus = {}
var zone = ""
var busy = false
var request_clock=Timer.new()
var request_started=0
var draft_progress=""
var pending = {}
var request_context = {}
var active_examples = []
var history_buttons = []
var blocked = []
var row_index = {}
var script_error_log := ScriptView.ERROR_LOG
var _last_script_errors := {}
var outline
var details
var upper
var bar
var submit_btn
var apply_btn
var dismiss_btn
var play_btn
var godot_btn
var inspector_btn
var external
var file_menu
var force_details = false
var _watching = false   # The stream was chosen over an open review.
var showing_error = false
var _filling = false
var _show_left = true

func _skin(color:Color, corner=6, h=9, v=6, edge=Color.TRANSPARENT):
	var s = StyleBoxFlat.new()
	s.bg_color = color
	s.set_corner_radius_all(corner)
	s.content_margin_left = h
	s.content_margin_right = h
	s.content_margin_top = v
	s.content_margin_bottom = v
	if edge.a:
		s.border_color = edge
		s.set_border_width_all(1)
	return s

func _add(parent,child,wide=false,tall=false):
	parent.add_child(child)
	if wide: child.size_flags_horizontal = FILL
	if tall: child.size_flags_vertical = FILL
	return child

func _box(parent,vertical=false,wide=false,tall=false,gap=7):
	var v = VBoxContainer.new() if vertical else HBoxContainer.new()
	v.add_theme_constant_override("separation",gap)
	return _add(parent,v,wide,tall)

func _card(parent,bg= PANEL,pad=10,wide=false,tall=false):
	var panel = _add(parent,PanelContainer.new(),wide,tall)
	panel.add_theme_stylebox_override("panel",_skin(bg,0,pad,pad))
	return panel

func _font(node,size=14,color=TEXT):
	node.add_theme_font_size_override("font_size",size)
	node.add_theme_color_override("font_color",color)
	return node

func _label(parent,s,color=SOFT,sz=13,wide=false,item= null):
	var node = Label.new() if item == null else item
	node.text = s
	node.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	if wide: node.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	return _font(_add(parent,node,wide),sz,color)

func _button(parent,s,action,accent=false,tip=""):
	var b = _add(parent,Button.new())
	b.text = s
	b.tooltip_text = tip
	b.pressed.connect(action)
	_style_button(b,accent)
	return b

func _style_button(b,accent=false):
	_font(b,13,INK if accent else TEXT)
	b.add_theme_color_override("font_hover_color",INK if accent else MINT)
	b.add_theme_color_override("font_focus_color",INK if accent else TEXT)
	b.add_theme_color_override("font_pressed_color",INK if accent else TEXT)
	b.add_theme_color_override("font_disabled_color",Color("80929a"))
	for state in ["normal","hover","pressed","disabled","focus","hover_pressed"]:
		var c = (MINT if accent else LIGHT) if state=="normal" else (Color("b5f9e1") if accent else LINE)
		if state == "disabled": c = PANEL.lightened(0.015)
		var style = _skin(c,5,10,6)
		if state == "focus": style = _skin(Color.TRANSPARENT,5,10,6,MINT.darkened(0.25))
		b.add_theme_stylebox_override(state,style)

func _entry(node):
	_font(node,14)
	node.add_theme_color_override("font_placeholder_color",SOFT.darkened(0.08))
	node.add_theme_color_override("caret_color",MINT)
	node.add_theme_color_override("selection_color",Color("316956"))
	node.add_theme_stylebox_override("normal",_skin(INK,6,9,7,LINE))
	node.add_theme_stylebox_override("focus",_skin(Color.TRANSPARENT,6,9,7,MINT))

func _notification(what:int):
	if what == NOTIFICATION_PREDELETE and jobs:
		jobs.dispose()

func _ready():
	if file_menu != null: return
	add_child(model)
	add_child(preview_voice)
	stage.preview_audio=preview_voice
	theme = Theme.new()
	theme.default_font_size = 14
	theme.default_font = ThemeDB.fallback_font
	var outer = _card(self,INK,0)
	full_screen=outer
	outer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var page = _box(outer,true,true,true,2)
	upper = _box(_card(page,PANEL,8),false,true,false,6)
	_label(upper,"  GROVE  ",MINT,16)
	file_menu = _add(upper,MenuButton.new())
	file_menu.text = "Project ▾"
	_style_button(file_menu)
	var m = file_menu.get_popup()
	m.add_item("New empty scene",0)
	m.add_item("Draft game from prompt...",61)
	m.add_item("Free-made game...",63)
	m.add_item("Open sample (Last Relay)",1)
	m.add_item("Import JSON...",2)
	m.add_item("Export JSON...",3)
	m.add_item("Reload from disk",4)
	m.add_item("Backups and recovery",56)
	m.add_item("Show project folder",7)
	m.add_separator()
	m.add_item("Build standalone game...",57)
	m.add_item("Build playable pack...",10)
	m.add_separator()
	m.add_item("AI setup",55)
	m.add_item("Specialist config",6)
	m.add_item("Import GLB on selection...",21)
	m.add_item("Use Godot scene on selection...",62)
	m.add_item("Prepare voices",20)
	m.add_separator()
	var tools_menu = PopupMenu.new()
	tools_menu.name = "ToolsMenu"
	for entry in [["Asset library",41],["Component lab",46],["Floor inspector",49],["Actor routes",52],["Game checks",40],["Check routes",60],["Game systems",13],["Simulation preview",14],["Performance review",38],["Continuity",44],["Texture atlas",36],["World partitions",30],["Focused editor",33]]:
		tools_menu.add_item(entry[0],entry[1])
	tools_menu.id_pressed.connect(_file_command)
	m.add_child(tools_menu)
	m.add_submenu_node_item("Tools",tools_menu)
	var help_menu = PopupMenu.new()
	help_menu.name = "HelpMenu"
	for entry in [["Welcome guide",54],["Offline commands",9],["Handbook",58],["Bug report",59]]:
		help_menu.add_item(entry[0],entry[1])
	help_menu.id_pressed.connect(_file_command)
	m.add_child(help_menu)
	m.add_submenu_node_item("Help",help_menu)
	m.id_pressed.connect(_file_command)
	for entry in [["Undo",true],["Redo",false]]:
		history_buttons.append(_button(upper,entry[0],_history.bind(entry[1])))
	_label(upper,"",TEXT,15,true,title)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_button(upper,"World",_toggle_tree,false,"Toggle world tree")
	inspector_btn = _button(upper,"Details",_toggle_inspector)
	play_btn = _button(upper,"▶   Play",_play,true,"Play saved scene")
	if Engine.is_editor_hint():
		godot_btn = _button(upper,"Open in Godot",func(): godot_view_pressed.emit(),false,"Move this zone's objects with Godot's 3D tools")
	blocked = [file_menu,play_btn]
	var split = _add(page,HSplitContainer.new(),true,true)
	var work = _box(split,false,true,true,2)
	outline = _card(work,PANEL,10,false,true)
	var left = _box(outline,true,true,true)
	var head = _box(left)
	_label(head,"SCENE",MINT,12,true)
	var add = _button(head,"+  Object",_placeholder,false,"Add a box. Shift-drag to move, then describe changes.")
	blocked.append(add)
	filter.placeholder_text = "Filter objects"
	filter.clear_button_enabled = true
	_entry(_add(left,filter))
	filter.text_changed.connect(func(_s): _populate())
	_add(left,tree,true,true)
	tree.hide_root = true
	tree.allow_reselect = true
	tree.hide_folding = false
	tree.add_theme_constant_override("v_separation",7)
	tree.add_theme_constant_override("item_margin",12)
	tree.add_theme_color_override("font_color",TEXT)
	tree.add_theme_color_override("font_selected_color",MINT)
	tree.add_theme_stylebox_override("panel",_skin(PANEL,1,1,1))
	for n in ["selected","selected_focus","hovered_selected","hovered_selected_focus"]:
		tree.add_theme_stylebox_override(n,_skin(Color("21413d"),5,6,5))
	tree.add_theme_stylebox_override("hovered",_skin(LIGHT,4))
	tree.item_selected.connect(_tree_pick)
	tree.item_activated.connect(func(): stage.frame_selected())
	var main = _box(work,true,true,true,2)
	var viewbar = _box(_card(main,PANEL,6),false,true)
	_add(viewbar,zone_pick,true)
	_style_button(zone_pick)
	zone_pick.fit_to_longest_item = false
	zone_pick.clip_text = true
	zone_pick.item_selected.connect(func(i): _select("zones",zone_pick.get_item_metadata(i)))
	page_button=_button(viewbar,"Partitions",_toggle_pages,false,"Show partition map")
	route_button=_button(viewbar,"Paths",_travel,false,"Show actor routes")
	floors_button=_button(viewbar,"Floors",_floors,false,"Open floor inspector")
	_button(viewbar,"Frame",_frame_focus,false,"Frame selection")
	_button(viewbar,"Reset view",_reset_camera)
	_add(main,stage,true,true)
	stage.custom_minimum_size = Vector2(100,94)
	stage.picked.connect(_select)
	stage.cutaway_enabled=true
	stage.transform_requested.connect(_transform_object)
	stage.add_child(page_map)
	page_map.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	page_map.chosen.connect(_pick_page)
	page_map.hide()
	bar = _box(_card(main,PANEL,10),true,true,false,7)
	jobs_card = _card(bar,INK,6,true)
	jobs_box = _box(jobs_card,true,true,false,4)
	jobs_card.hide()
	var editline = _box(bar)
	_label(editline,"",MINT,13,true,scope_label)
	_add(bar,input,true)
	_entry(input)
	input.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	input.placeholder_text = "Describe a change..."
	input.custom_minimum_size.y = 72
	input.gui_input.connect(_shortcut)
	input.text_changed.connect(_on_input_changed)
	_add(split,live_reply,true,true)
	live_stream.attach(live_reply)
	live_reply.size_flags_stretch_ratio = 0.7
	live_reply.custom_minimum_size.x = 120
	live_reply.selection_enabled = true
	live_reply.visibility_changed.connect(_layout)
	model.text_delta.connect(_stream_text)
	model.correction.connect(live_stream.correction)
	model.waiting.connect(_model_waiting)
	model.thinking_delta.connect(_stream_thinking)
	model.visual_review_event.connect(_on_visual_event)
	jobs.setup(_run_job, func(): return [_configured_provider(), ai_model])
	jobs.changed.connect(_sync_jobs)
	var tools = _box(bar)
	ai_label=_label(tools,"",SOFT,12)
	ai_button=_button(tools,"AI setup",_ai_setup)
	blocked.append(ai_button)
	manage_usage=_button(tools,"Manage usage",func(): OS.shell_open("https://chatgpt.com/settings/usage"))
	manage_usage.hide()
	_add(tools,Control.new(),true)
	submit_btn = _button(tools,"Preview",_submit,true,"Ctrl or Cmd + Enter")
	cancel_plan = _button(tools,"Cancel",_cancel_work)
	cancel_plan.hide()
	revision.setup(self,tools,_model_preview)
	add_child(request_clock)
	request_clock.timeout.connect(_waiting)
	dismiss_btn = _button(tools,"Discard",_discard)
	apply_btn = _button(tools,"Apply",_accept,true)
	details = _card(work,PANEL,12,false,true)
	var right = _box(details,true,true,true)
	_label(right,"",MINT,12,true,heading)
	_add(right,texture_meter,true)
	texture_meter.setup(self)
	_add(right,info,true,true)
	info.add_theme_font_size_override("normal_font_size",14)
	info.add_theme_font_size_override("bold_font_size",15)
	info.add_theme_color_override("default_color",TEXT)
	info.add_theme_constant_override("line_separation",4)
	info.selection_enabled = true
	info.meta_clicked.connect(_follow)
	var footer = _box(_card(page,PANEL,5),false,true,false,5)
	_label(footer,"",SOFT,12,true,note)
	resized.connect(_layout)
	model.visual_review = ModelEyes.load_enabled(model.eyes_prefs_path)
	model.internet_access = FreeBoard.Sandbox.load_internet_enabled(model.internet_prefs_path)
	welcome.install(self)
	_ai_changed()
	var meta=PageLens.probe(db.path)
	var pref=FocusDesk.preferences(db.path)
	if meta.get("partitioned",false) and pref.get("mode","focused" if meta.total>=FocusDesk.BIG else "full")=="focused":
		if _enter_focus():return
	var err = db.open()
	if err:
		db.world = Store.blank()
		zone = db.world.start
		_refresh(true)
		_failure(err+" Open Project -> Backups and recovery to restore a backup.")
	else:
		zone = db.world.start
		_refresh(true)
		if DraftStore.exists(db.path):
			_show_saved_draft()
			_notify("Unfinished draft found. Continue or discard it.",AMBER)
		else:
			_notify("Shift-drag to move  ·  Drag to orbit  ·  Middle-drag to pan  ·  Scroll to zoom")
			welcome.start.call_deferred()
	call_deferred("_layout")

func _layout():
	if not details: return
	var wide = size.x
	outline.custom_minimum_size.x = 216 if wide > 1160 else 188
	details.custom_minimum_size.x = 280 if wide > 1160 else 224
	outline.visible = _show_left and (wide >= 866 or not force_details) and wide >= 586
	details.visible = wide >= 975 or force_details
	if wide < 918 and details.visible: outline.visible = false
	# An open review comes before another job's stream, so Apply never hides what it saves.
	live_reply.visible = not live_reply.text.is_empty() and (_watching or not _reviewing())
	if live_reply.visible:
		details.hide()
		if wide < 975: outline.hide()
	upper.get_child(0).visible = wide > 706
	title.visible = wide > 900
	for b in history_buttons: b.visible = wide > 630
	input.custom_minimum_size.y = 70 if size.y < 710 else 102
	if wide < 640 and details.visible:
		details.custom_minimum_size.x = 195

func _reviewing() -> bool:
	return not pending.is_empty() and not _exclusive_busy and not _revising_job()

func _watch_job(id:int):
	_watching = true
	jobs.watch(id, live_reply)
	_layout()

func _toggle_tree():
	_show_left = not outline.visible
	if size.x < 975: force_details = false
	_layout()

func _toggle_inspector():
	if showing_error and db.world:
		force_details=true
		_layout()
		_inspect()
		return
	if _reviewing() and not live_reply.text.is_empty():
		_watching = not _watching
		force_details = not _watching
		_layout()
		return
	if size.x >= 975:
		details.visible = not details.visible
		return
	force_details = not force_details
	_layout()

func _notify(msg:String,color=SOFT):
	note.text = "  " + msg.get_slice("\n",0)
	note.tooltip_text = msg
	note.add_theme_color_override("font_color",color)

func _saved(action:String,label:String):
	_notify(action+" · "+label,MINT)
	note.tooltip_text=note.text.strip_edges()+"\nRevision "+db.revision

func _input(event: InputEvent):
	if not (stage.has_focus() or tree.has_focus()) or not (event is InputEventKey and event.keycode == KEY_DELETE):
		return
	# Keep Godot's scene-tree shortcuts away from the Stage's and World tree's selection.
	get_viewport().set_input_as_handled()
	if not event.pressed or event.echo:
		return
	if tree.has_focus() and not (busy or request_context):
		var item = tree.get_selected()
		var row = item.get_metadata(0) if item else {}
		if row and row != focus:
			_select(row.table, row.id)
		if not row or row != focus:
			_notify("Select an object in the World tree to delete.", AMBER)
			return
	_delete_selected()

func _shortcut(event:InputEvent):
	if focused or lineup or performance or plan_board or checks_board or atelier_board or travel_board or level_board or component_board or continuity_board:return
	if event is InputEventKey and event.pressed and event.keycode == KEY_ENTER and event.is_command_or_control_pressed():
		input.accept_event()
		if not submit_btn.disabled and submit_btn.visible: _submit()

func _world():
	return db.world if pending.is_empty() else pending.world

func _select(table:String,id:String):
	if _exclusive_busy or not request_context.is_empty(): return
	var w = _world()
	if not w.has(table) or not w[table].has(id): return
	if _input_mode=="game" and not pending: _input_mode=""
	focus = {"table":table,"id":id}
	var dest = id if table == "zones" else w[table][id].get("zone",zone)
	var changed = dest != zone
	zone = dest
	_refresh(changed)
	if changed: stage.home()
	if details.visible and not pending.is_empty(): _inspect()

func _transform_object(table:String,id:String,patch:Dictionary):
	if _exclusive_busy or pending or request_context or focused or not stage.editing_enabled or not patch:return
	if not is_same(stage.preview_world,db.world) or focus!={"table":table,"id":id}:return
	var result=Store.apply(db.world,{"ops":[{"op":"patch","table":table,"id":id,"value":patch}]})
	if result.has("error"):
		_failure(result.error)
		return
	if result.world==db.world:return
	var alerts=Placement.warnings(result.world,Store.compare(db.world,result.world))
	var error=db.commit(result.world,db.revision)
	if error:
		_failure(error)
		return
	_refresh(true)
	_recheck_ready_clashes()
	if alerts:_notify("Saved · "+" ".join(alerts),AMBER)
	else:_saved("Saved",db.world[table][id].name)

func _delete_selected():
	if _exclusive_busy or pending or request_context or focused:
		_notify("Apply or discard the preview, or wait for the current request, before deleting.", AMBER)
		return
	var table: String = focus.get("table", "")
	var id: String = focus.get("id", "")
	if not table in ["props", "actors", "enemies"] or not db.world[table].has(id):
		_notify("Select an object in the Stage to delete.", AMBER)
		return
	var label = str(db.world[table][id].get("name", id))
	var result = Store.apply(db.world, {"ops": [{"op": "remove", "table": table, "id": id}]})
	if result.has("error"):
		_notify(str(result.error), AMBER)
		return
	var error = db.commit(result.world, db.revision)
	if error:
		_failure(error)
		return
	focus = {}
	_refresh(true)
	_recheck_ready_clashes()
	_saved("Deleted", label)

func _tree_pick():
	if _filling: return
	var item = tree.get_selected()
	if item and item.get_metadata(0):
		var key = item.get_metadata(0)
		_select_tree_row.call_deferred(key.table,key.id)

func _select_tree_row(table:String,id:String):
	if _exclusive_busy or request_context:return
	_select(table,id)
	if stage.handles.has(table+"."+id):stage.frame_selected()

func _populate():
	if _world().is_empty(): return
	_filling = true
	var w = _world()
	var query = filter.text.strip_edges()
	var collapsed = {}
	var root = tree.get_root()
	if root:
		for old in root.get_children(): collapsed[old.get_text(0).get_slice("  ",0)] = old.collapsed
	tree.clear()
	row_index = {}
	root = tree.create_item()
	if query != "":
		for row in graph.lookup(query,120):
			_row(root,row.table,row.id,row.name,row.detail)
	else:
		for table in ORDER:
			var list = w.get(table,{})
			var ids = []
			for id in list:
				if list[id].has("zone") and list[id].zone != zone: continue
				ids.append(id)
			if ids.is_empty() and not table in ["props","actors"]: continue
			var group = tree.create_item(root)
			group.set_text(0,LABEL[table]+"  "+str(ids.size()))
			group.set_selectable(0,false)
			group.set_custom_color(0,SOFT)
			group.set_custom_font_size(0,12)
			var children={}
			if table=="props":
				for id in ids:
					var owner=list[id].get("room_id","")
					if not owner or not list.has(owner):continue
					if not children.has(owner):children[owner]=[]
					children[owner].append(id)
			for id in ids:
				if children.has(list[id].get("room_id","")):continue
				var tag=table+"."+id
				_row(group,table,id,list[id].get("name",id.capitalize()),tag)
				for child in children.get(id,[]):
					_row(row_index[tag],table,child,str(list[child].get("name",child)),table+"."+child)
			group.collapsed = collapsed.get(LABEL[table],table in ["items","factions","dialogue"])
	_sync_tree()
	_filling = false

func _row(parent,table,id,s,tip):
	var item = tree.create_item(parent)
	item.set_text(0,s.left(70))
	item.set_text_overrun_behavior(0,TextServer.OVERRUN_TRIM_ELLIPSIS)
	item.set_tooltip_text(0,tip)
	item.set_metadata(0,{"table":table,"id":id})
	row_index[table+"."+id] = item

func _sync_tree():
	var was = _filling
	_filling = true
	var tag = focus.get("table","")+"."+focus.get("id","")
	if row_index.has(tag):
		var row = row_index[tag]
		var ancestor=row.get_parent()
		while ancestor:
			ancestor.collapsed=false
			ancestor=ancestor.get_parent()
		row.select(0)
		tree.ensure_cursor_is_visible()
	elif tree.get_selected(): tree.deselect_all()
	_filling = was


func _refresh(relist=false):
	var w = _world()
	if w.is_empty(): return
	if zone not in w.zones: zone = w.start
	if not focus.is_empty() and not w.get(focus.table,{}).has(focus.id): focus = {}
	if relist:
		if not is_same(index_world,w):
			_layout_info={}
			index_world = w
			graph.build_index(w)
		zone_pick.clear()
		for id in w.zones:
			zone_pick.add_item(str(w.zones[id].get("name",id)))
			zone_pick.set_item_metadata(zone_pick.item_count-1,id)
		_populate()
	else: _sync_tree()
	for i in zone_pick.item_count:
		if zone_pick.get_item_metadata(i) == zone: zone_pick.select(i)
	title.text = w.title
	stage.render(w,zone,focus)
	page_button.visible=w.has("partition")
	route_button.visible=not w.actors.is_empty()
	floors_button.visible=w.props.values().any(func(p):return p.has("level") or p.has("elevation"))
	_update_placeholder(w)
	_examples()
	_controls()
	if pending.is_empty(): _inspect()
	else: _review()

func _update_placeholder(w:Dictionary):
	# AI setup can refresh before Studio has selected a starting zone.
	if not w.get("zones",{}).has(zone): return
	if _input_mode=="game" and not pending:
		scope_label.text = "New game  ·  Apply replaces the current game"
		input.placeholder_text = "Describe the game you want."
		return
	var label = "Zone / "+str(w.zones.get(zone,{}).get("name",zone))
	if not focus.is_empty() and focus.table != "zones":
		label = LABEL[focus.table]+" / "+w[focus.table][focus.id].get("name",focus.id.capitalize())
	if stage.limited: label+="  ·  Streamed"
	scope_label.text = label
	if _configured_provider() == "" and _input_mode == "" and no_provider_mode == NoProviderMode.BLOCK_AND_PROMPT:
		input.placeholder_text = "Connect an AI provider in AI setup to send prompts."
		return
	if _input_mode == "brief":
		input.placeholder_text = "Link Main (oasis) to Loft (industrial). To win, enter Loft."
		return
	if _input_mode == "plan":
		input.placeholder_text = "Describe places, objects, and goals to plan and test."
		return
	if focus.get("table")=="props":
		var prop=w.props[focus.id]
		if RoomGroup.is_room(prop):
			input.placeholder_text="Add a back door to it."
		elif prop.get("kind")=="box" and not prop.has("mesh"):
			input.placeholder_text="Turn this box into a classroom with a table and four chairs."
		elif prop.has("room_id"):
			input.placeholder_text="Describe a change to "+str(prop.get("name","object"))+"..."
		else:
			input.placeholder_text="Give it a rusty metal surface..."
	else:
		input.placeholder_text = "Describe what to add or change..."

func _stream_text(delta:String):
	if _exclusive_busy:
		if cancel_requested: return
		var target = {} if _input_mode=="game" else pending.get("old_focus",focus)
		live_stream.add_text(delta,db.world,target)
		return
	var wj := jobs.watched_job()
	if not wj.is_empty() and wj.status == "running" and not wj.call_ctx.get("cancelled",false):
		wj.live.add_text(delta,wj.base_world,wj.target)

func _stream_thinking(delta:String):
	if _exclusive_busy:
		if cancel_requested: return
		live_stream.add_thinking(delta)
		return
	var wj := jobs.watched_job()
	if not wj.is_empty() and wj.status == "running" and not wj.call_ctx.get("cancelled",false):
		wj.live.add_thinking(delta)

func _on_visual_event(event:Dictionary):
	if _exclusive_busy:
		live_stream.visual_event(event)

func _revising_job() -> bool:
	return not jobs.revising_for(pending).is_empty()

func _sync_jobs():
	busy = _exclusive_busy or jobs.has_active()
	if jobs.has_active() or _exclusive_busy:
		if request_clock.is_stopped(): request_clock.start(1.0)
	elif not request_clock.is_stopped():
		request_clock.stop()
	ModelJobs.render_strip(self, jobs_box, jobs, _active_job_id, {
		"watch": _watch_job,
		"stop": _stop_job,
		"review": func(id:int): _open_job_review(jobs.find(id)),
		"discard": _discard_job,
		"retry": _retry_job,
		"dismiss": func(id:int): jobs.remove(id, live_reply)
	})
	_controls()

func _controls():
	var has_jobs := jobs.has_active()
	if not busy:
		live_stream.clear()
		if is_instance_valid(live_reply) and live_reply.visible:
			live_reply.text = ""
			live_reply.hide()
	var review = not pending.is_empty()
	var waiting = not request_context.is_empty()
	var revising = _exclusive_busy or _revising_job()
	var lock = _exclusive_busy or review or waiting
	var job_lock = lock or has_jobs
	stage.editing_enabled = not lock and not focused and not db.failure and not db.world.is_empty()
	for b in blocked: b.disabled = job_lock if (b == file_menu or b == ai_button) else lock
	if godot_btn: godot_btn.disabled = focused != null or db.failure != ""
	history_buttons[0].disabled = lock or db.history.is_empty()
	history_buttons[1].disabled = lock or db.future.is_empty()
	zone_pick.disabled = _exclusive_busy or waiting
	floors_button.disabled = _exclusive_busy or waiting
	route_button.disabled = _exclusive_busy or waiting
	input.editable = not lock
	submit_btn.disabled = _exclusive_busy
	submit_btn.visible = not review and not waiting and (not _exclusive_busy or planning_active)
	cancel_plan.visible = _exclusive_busy or has_jobs
	if not _exclusive_busy: cancel_plan.disabled = not has_jobs
	revision.sync(pending, revising)
	apply_btn.disabled = revising or (review and pending.summary.get("planning",{}).get("blocked",false))
	apply_btn.visible = review
	dismiss_btn.disabled = revising
	var drafting = _input_mode=="game" and not review and not _exclusive_busy
	dismiss_btn.visible = review or waiting or drafting
	dismiss_btn.text = "Cancel" if drafting else "Discard"
	apply_btn.text = "Apply"
	submit_btn.text = "Working..." if _exclusive_busy else ("Plan & test" if _input_mode == "plan" else "Preview")
	if review: submit_btn.hide()

func _clear(head:String):
	showing_error=false
	texture_meter.hide()
	page_map.hide()
	preview_voice.stop_line()
	stage.preview_clip=""
	if rehearsal and head!="SIMULATION":
		rehearsal=null
		timeline=null
		stage.render(_world(),zone,focus)
	heading.text = head
	info.clear()
	info.scroll_to_line(0)

func _text(s:String,col=TEXT,sz=14,breaks=1):
	info.push_color(col)
	info.push_font_size(sz)
	info.add_text(s+"\n".repeat(breaks))
	info.pop()
	info.pop()

func _link(s:String,meta):
	info.push_meta(meta)
	_text(s,MINT,13)
	info.pop()

func _follow(meta):
	if meta is Dictionary and meta.has("toggle_json") and pending:
		pending.show_json=not pending.get("show_json",false)
		_review(meta.toggle_json)
	elif meta is Dictionary and meta.has("review_offset") and pending:
		_review(meta.review_offset)
	elif meta is Dictionary and meta.has("edit_script"):
		ScriptView.edit(self,meta.edit_script)
	elif meta is Dictionary and meta.has("fix_script"):
		ScriptView.fix_with_ai(self,meta.fix_script)
	elif meta is Dictionary and meta.has("table"):
		_select(meta.table,meta.id)
		stage.frame_selected()
	elif meta == "changes" and pending: _review()
	elif meta == "ai_setup": _ai_setup()
	elif meta=="plan_board":_review_plan()
	elif meta=="game_checks":_game_checks()
	elif meta=="floors":_floors()
	elif meta=="travel":_travel()
	elif meta=="components":_components()
	elif meta=="continuity":_continuity("Review continuity.")
	elif meta=="memory":_continuity("Recall project memory.")
	elif meta=="impact":_continuity("Review pending impact.")
	elif meta=="trace":_continuity("Trace impact of it.")
	elif meta=="delete":_delete_selected()
	elif meta=="asset_library":_asset_library()
	elif meta=="surface_view":_asset_library("",0,{"surface":true,"target":""})
	elif meta=="part_workshop":_asset_library("",0,{"target":""})
	elif meta=="plan_example":_plan_example()
	elif meta=="campaign": _campaign()
	elif meta=="rules": _rules()
	elif meta=="sites": _sites()
	elif meta=="pages": _pages()
	elif meta=="focused": _request_focus()
	elif meta=="route_sample": _sample("sky_post")
	elif meta=="ridge": _sample("ridge_house")
	elif meta=="garden": _sample("prism_garden")
	elif meta=="atlas": _sample("signal_atlas")
	elif meta=="facts": _facts()
	elif meta=="audit": _audit()
	elif meta=="rewards": _audit("Audit rewards")
	elif meta=="dependencies": _audit("Audit dependencies")
	elif meta=="deadlocks": _audit("Audit deadlocks")
	elif meta is String and meta.begins_with("evidence:"): _evidence(int(meta.trim_prefix("evidence:")))
	elif meta=="modules": _modules()
	elif meta=="archive": _sample("sun_archive")
	elif meta=="arena": _sample("relay_arena")
	elif meta=="production": _production()
	elif meta=="lineup": _compare({"ids":[focus.id if focus.table=="actors" else focus.table+"."+focus.id],"view":"Front"})
	elif meta=="geometry": _geometry()
	elif meta=="performance": _performance({})
	elif meta=="voice_review": _performance(focus)
	elif meta=="texture_atlas": _textures()
	elif meta is Dictionary and meta.has("texture_offset"): _textures(meta.texture_offset)
	elif meta=="bake": _prepare_voice()
	elif meta=="import": _choose_glb()
	elif meta=="scene": _choose_scene()
	elif meta=="globe": _import_glb("res://examples/assets/Armillary.glb","Grove · original Armillary sample for this project",focus.get("id",""),db.revision)
	elif meta is String and meta.begins_with("listen:"): _audition(meta.trim_prefix("listen:"))
	elif meta is String and meta.begins_with("clip:"):
		preview_voice.stop_line()
		stage.preview_clip=meta.trim_prefix("clip:")
		stage.frame_selected()
		_notify("Previewing "+stage.preview_clip+"   ·   Select a different record to stop.",MINT)
	elif meta=="time": _simulate()
	elif meta is String and meta.begins_with("skip:"): _simulate(int(meta.trim_prefix("skip:")))
	elif meta=="tides": _sample("tidewatch")
	elif meta=="winds": _sample("crosswinds")
	elif meta=="carry" and pending: _carry()
	elif meta=="puzzle": _sample("glass_choir")
	elif meta=="delivery": _sample("salt_line")
	elif meta is String and meta.begins_with("switch:"): _switch(meta.trim_prefix("switch:"))
	elif meta == "details": _inspect()
	elif meta == "draft_show": _show_saved_draft()
	elif meta == "draft_continue": _continue_saved_draft()
	elif meta == "draft_review": _review_saved_draft()
	elif meta == "draft_discard": _discard_saved_draft()
	elif meta == "test": _test()
	elif meta == "roadmap": _roadmap()
	elif meta == "guide": _guide()
	elif meta == "data":
		if focus.is_empty(): return
		_clear("RECORD DATA")
		_link("Back to details","details")
		_text(JSON.stringify(Production.public_record(_world()[focus.table][focus.id]),"  "),TEXT,13)
	elif meta is String and meta.begins_with("path:"):
		var run = Explorer.explore(_world())
		var key = meta.trim_prefix("path:")
		_clear("ROUTE")
		_link("Back to results","test")
		_text(key,MINT,16,2)
		var n = 1
		for step in run.paths.get(key,[]):
			_text(str(n)+". "+step,TEXT,13,2)
			n+=1

func _inspect():
	var w = Graph.Playable.world(_world())
	if w.is_empty(): return
	if focus.is_empty() or focus.table == "zones":
		_clear("ZONE")
		if pending.is_empty() and DraftStore.exists(db.path):
			_link("Unfinished draft saved · Continue or discard","draft_show")
			_text("",SOFT,4)
		var loc = w.zones[zone]
		_text(loc.name,TEXT,21)
		_text(loc.get("style","desert").capitalize()+"  /  "+str(w.theme.get("graphics","standard")).to_upper(),AMBER,13,2)
		_text(loc.get("description","Empty scene. Click + Object to add a box."),TEXT,14,2)
		_text("STYLE",MINT,12)
		_text("Mood  "+str(w.theme.get("mood","neutral")).capitalize()+"\nVoice  "+str(w.theme.get("voice","neutral")).capitalize(),TEXT,14,2)
		if w.theme.get("notes","") != "": _text(w.theme.notes,SOFT,13,2)
		if w.has("partition"): _link("World partitions","pages")
		if w.props.values().any(func(p):return p.has("level") or p.has("elevation")): _link("Floor inspector","floors")
		if w.has("components"): _link("Component lab","components")
		if _has_sites(w): _link("Terrain and buildings","sites")
		if w.has("builds") or w.actors.values().any(func(a):return a.has("rig") or a.has("voice")) or w.props.values().any(func(p):return p.has("mesh") or p.has("finish")):
			_link("Assets and builds","production")
			_link("Geometry budgets","geometry")
		if w.has("textures"): _link("Texture atlas","texture_atlas")
		if w.has("saves") or w.has("localization") or w.has("lore"): _link("Campaign tools","campaign")
		if w.has("simulation"): _link("Simulation preview","time")
		_link("Game systems","modules")
		ScriptView.show_play_errors(self)
		if not w.get("goals",{}).is_empty():
			_text("\nGOALS",MINT,12)
			for id in w.goals: _link(str(w.goals[id].get("name",id)),{"table":"goals","id":id})
		if not w.quests.is_empty():
			_text("\nQUESTS",MINT,12)
			for id in w.quests: _link(w.quests[id].name,{"table":"quests","id":id})
		_text("\nHELP",MINT,12)
		_link("Offline commands","guide")
	else:
		var t = focus.table
		var id = focus.id
		var obj = w[t][id]
		_clear(LABEL[t].to_upper())
		_text(obj.get("name",id.capitalize()),TEXT,19)
		_text(id,AMBER,12,2)
		if t=="props" and obj.has("room_id"):
			_link("Room   /   "+w.props[obj.room_id].name,{"table":"props","id":obj.room_id})
		var room=t=="props" and RoomGroup.is_room(obj)
		if room:
			var spec=obj.level
			_text(Review.dimensions(spec),TEXT,14)
			var sides=", ".join(spec.get("doors",["front","back"]))
			_text("Doors    "+(sides if sides else "None"),SOFT,13)
			for key in ["floor_finish","wall_finish"]:
				if spec.has(key):_text(key.get_slice("_",0).capitalize()+"    "+spec[key].capitalize(),SOFT,13)
			_text("",SOFT,7)
			var members=RoomGroup.members(w,id)
			if members:
				_text("CONTENTS   ·   "+str(members.size()),MINT,12)
				for child in members:
					_link(w.props[child].name+"   /   "+child,{"table":"props","id":child})
				_text("",SOFT,8)
		if t=="scripts": ScriptView.inspect(self,obj,id)
		for field in ["description","text"]:
			if obj.get(field,"") != "": _text(obj[field],TEXT,14,2)
		for field in ["role","kind","style","pos","box_size","elevation","arrival_elevation","level","texture","color","scale","yaw","hp","damage","range","value","count","patrol","requires","speed","links","drift"]:
			if room and field in ["level","scale","kind"]:continue
			if obj.has(field):
				var v = obj[field]
				if field=="box_size" and Graph.Playable.numbers(v,3):
					_text("Box size (W × H × D)",SOFT,13)
					_text("%.2f × %.2f × %.2f m"%v,TEXT,13)
				elif field=="pos":
					_text("Position   ",SOFT,13,0)
					_text("X %.2f m   Z %.2f m"%v,TEXT,13)
				else:
					_text(field.capitalize()+"   ",SOFT,13,0)
					_text(Review.detail(v),TEXT,13)
		if t=="props" and (obj.has("level") or obj.has("elevation")):_link("Floor inspector","floors")
		if t=="props" and obj.kind not in ["portal","pickup","level"]:
			var custom=w.get("bindings",{}).get(id,{}).get("component","")
			_link("Component lab"+("  /  "+custom if custom else ""),"components")
		_asset_details(t,id,obj,w)
		if t=="actors":
			_link("Inspect actor route","travel")
			for entry in obj.get("schedule",[]):
				_text(Settings.time_text(entry.at)+"   "+entry.activity,AMBER,14)
				_link(w.zones[entry.zone].name+"  "+Review.detail(entry.pos),{"table":"zones","id":entry.zone})
			if obj.has("reaction"):
				var e = obj.reaction
				_text("When "+e.flag+" is "+str(e.value)+"   →   "+e.activity,AMBER,14)
				_link(w.zones[e.zone].name+"  "+Review.detail(e.pos),{"table":"zones","id":e.zone})
		if t in ["actors","factions"]: _link("Simulation preview","time")
		for field in ["dialogue","item","faction","to","speaker"]:
			if obj.get(field,"") == "": continue
			var dest = {"item":"items","dialogue":"dialogue","faction":"factions","to":"zones","speaker":"actors" if obj.get(field) in w.actors else "props"}[field]
			_link(field.capitalize()+"  →  "+obj[field],{"table":dest,"id":obj[field]})
		var n = 0
		for step in obj.get("steps",[]):
			n+=1
			_link(str(n)+"   "+step.label,{"table":preload("res://runtime/goals.gd").TARGETS[step.on],"id":step.target})
		if obj.has("effects"): _text("Effects   "+JSON.stringify(obj.effects),TEXT,13)
		for key in obj.get("stages",{}):
			_text("\n"+key.capitalize()+("   /   End" if key in obj.end else ""),AMBER,13)
			_text(obj.stages[key],TEXT,13)
		for choice in obj.get("choices",[]):
			_text("\n"+choice.label,TEXT,14)
			for k in ["requires","effects"]:
				if k in choice: _text(k.capitalize()+"  "+JSON.stringify(choice[k]),SOFT,12)
			if choice.get("next",""): _link("→  "+choice.next,{"table":"dialogue","id":choice.next})
		var refs = graph.incoming(t,id)
		if room: refs=refs.filter(func(path):return not path.ends_with(".room_id"))
		_text("\nREFERENCED BY   "+str(refs.size()),MINT,12)
		if refs.is_empty(): _text("No incoming links",SOFT,13)
		for ref in refs:
			var parts = ref.split(".")
			if parts.size()>=2 and parts[0] in Graph.TABLES:
				_link(ref,{"table":parts[0],"id":parts[1]})
			else: _text(ref,SOFT,13)
		_text("")
		if t=="props" and (obj.has("building") or obj.has("lod")): _link("Inspect terrain and buildings","sites")
		_link("Trace impact","trace")
		_link("View record data","data")
		if t in ["props","actors","enemies"]: _link("Delete object","delete")
	if not pending.is_empty(): _link("Review changes","changes")

func _guide():
	_open_right("OFFLINE COMMANDS")
	_link("Back to details","details")
	_text("\nSelect an object and refer to it as \"it\". Enter one command per line. Connect an AI in AI setup for free-form prompts.",TEXT,14,2)
	_text("Move and shape",AMBER,16)
	_text("Click + Object. Shift-drag to move. Drag the viewport handles to turn, lift, or resize. Hold Ctrl to snap, or press Esc to cancel.",TEXT,13,2)
	_text("Try \"Turn this box into a research lab with two machines and a desk.\" Apply, then select an item in the room to edit it.",TEXT,13,2)
	_text("Examples",AMBER,16)
	for entry in active_examples:
		_text(entry[1],TEXT,13,2)
	_text("See docs/PHRASES.md for the full offline syntax.",SOFT,13)

func _roadmap():
	var data = Store.parse(FileAccess.get_file_as_string("res://docs/checkpoints.json"))
	_open_right("CHECKPOINT "+str(data.get("release",""))+"   /   PROGRESS")
	_link("Back to details","details")
	_text("\nCapability tracker",TEXT,19)
	_text("Each system closes when its checks pass. See docs/CHECKPOINTS.md.",SOFT,13,2)
	for item in data.get("systems",[]):
		_text(item.name+"   /   "+item.status,AMBER if item.status!="Closed" else MINT,15)
		_text(item.now,TEXT,13)
		_text("Next   "+item.next,SOFT,13,1)
		for feature in item.verified:
			if feature.checkpoint==data.checkpoint and feature.get("release","05A")==data.get("release",""):
				_text("✓   "+feature.deliverable,MINT,12)
		_text(("Open   "+" · ".join(item.remaining) if item.remaining else "Qualification   "+item.get("acceptance_pending","Complete")),SOFT,12)
		_text("Closure test   "+item.closure_test,SOFT,12,2)

func _open_right(label):
	_watching = false
	force_details = true
	_layout()
	_clear(label)

func _test():
	if busy or _world().is_empty(): return
	var w = _world()
	var report = Explorer.explore(w)
	_open_right("ROUTES   /   "+("PREVIEW" if not pending.is_empty() else "SAVED"))
	if not pending.is_empty(): _link("Review changes","changes")
	else: _link("Back to details","details")
	_link("Audit campaign","audit")
	_text("\n"+report.lines[0],TEXT,16,2)
	if report.lines.size() > 1: _text(report.lines[1],SOFT,13,2)
	if report.paths.size():
		_text("VIEW A ROUTE",MINT,12)
		for key in report.paths:
			_link(key+"  ·  "+str(report.paths[key].size())+" steps","path:"+key)
	for line in report.lines.slice(2):
		if "Reached in" not in line: _text(line,AMBER,13,2)
	var alerts = Graph.warnings(w)
	if alerts.size() > 0:
		_text("\nGRAPH NOTES",AMBER,12)
		for warning in alerts: _text(warning,SOFT,13,2)
	_notify("Checked routes. Press Play to test movement.",AMBER)

func _examples():
	active_examples.clear()
	var t = focus.get("table","")
	var selected = focus.get("id","")
	if t == "props" and "level" in _world().props[selected]:
		active_examples.append(["Restyle structure","Set the style of it to lodge."])
		active_examples.append(["Set floor height","Set the elevation of it to 4."])
	elif t == "props":
		var prop=_world().props[selected]
		if prop.kind=="box" and not prop.has("mesh"):
			active_examples.append(["Create a furnished room","Turn this cube into an art classroom with a table and four chairs."])
		if prop.has("room_id"):
			active_examples.append(["Recolor this object","Color it red."])
			active_examples.append(["Detach from room","Detach it from its room."])
		active_examples.append(["Weather this surface","Give it a rusty metal texture"])
		if _world().props[selected].get("kind") not in ["portal","pickup"]:
			active_examples.append(["Change its shape","Make it a red lantern named Beacon"])
		active_examples.append(["Scale this object","Scale it to 1.4"])
		if _world().props[selected].get("kind") not in ["portal","pickup","bridge"]:
			active_examples.append(["Sculpt a twisted vase","Shape it into a fluted vase\nTwist it by 45 degrees\nFinish it with weathered copper"])
		active_examples.append(["Glaze this surface","Finish it with glazed cobalt ceramic\nSet "+selected+"'s UV scale to 2"])
	if t == "actors":
		active_examples.append(["Rig and voice this actor","Rig it as a tall traveler\nGive it a lively gesture\nGive it a deep voice"])
		active_examples.append(["Schedule this actor","Set "+selected+"'s speed to 1.5 meters per second\nAt 08:00 send "+selected+" to "+zone+" at (-4, 2) to open the workshop"])
		active_examples.append(["Set a patrol","Make "+selected+" patrol (1, 2) and (3, 4)"])
		active_examples.append(["Change jacket color","Color "+selected+" teal"])
	if t == "enemies":
		active_examples.append(["Give cover tactics","Give it cover tactics\nAssign it to squad Amber"])
		active_examples.append(["Adjust this encounter","Set the health of "+selected+" to 55\nSet the damage of "+selected+" to 12"])
	active_examples.append(["Build a room","Build a 10 by 8 room named Hall in "+zone+" at (0, -6) at elevation 0."])
	active_examples.append(["Place a lantern","Add a red lantern at (2, 1)"])
	active_examples.append(["Build a desert scene","Set the style of "+zone+" to desert\nAdd a tower named Lookout in "+zone+" at (5, -10)\nAdd a crate named Supplies in "+zone+" at (-2, 2)"])
	active_examples.append(["Write an encounter",'Add an actor named Lio in '+zone+' at (1, 1)\nAdd dialogue greeting for lio: "I keep a light on for anyone coming home."\nAdd dialogue reply for lio: "The sea went away one night. We kept the boats."\nAdd choice "What happened here?" to greeting -> reply\nConnect lio to greeting'])
	active_examples.append(["Build a fetch quest","Add an actor named Neri at (1, 3)\nAdd a key named Token\nAdd a pickup named Satchel at (-2, 2) for 1 token\nGive Neri a fetch quest called Small Change for 1 token and reward 15 xp"])
	active_examples.append(["Preview sunset","Start the clock at 17:30\nSet clock rate to 5 minutes per second\nEnable daylight"])
	active_examples.append(["Stream nearby scenery","Enable streaming\nSet cell size to 16 meters\nSet active radius to 1 cell\nPrefetch 2 rings\nLoad 6 models per frame"])
	active_examples.append(["Set a theme","Set the theme to horror, PS2 graphics, philosophical"])

func _on_input_changed():
	if pending.is_empty() and not busy and not request_context and input.text.strip_edges() != "":
		_notify("Press Ctrl / Cmd + Enter to preview")

func _failure(message):
	_open_right("NEEDS ATTENTION")
	showing_error=true
	_text(message,RED,14,2)
	_text("Nothing changed. Edit your prompt or check the project file.",SOFT,13,2)
	if not db.world.is_empty(): _link("Offline commands","guide")
	_notify(message,RED)

func _model_finished(notes:Array):
	_open_right("MODEL FINISHED")
	_text(Model.Feedback.FINISHED,TEXT,14,2)
	for note in notes: _text(note,AMBER,13,2)
	_notify(Model.Feedback.FINISHED,AMBER)

func _no_provider_prompt():
	_open_right("NO AI CONNECTED")
	showing_error=true
	_text("Connect ChatGPT or a local model in AI setup before sending prompts.",RED,14,2)
	_link("Open AI setup","ai_setup")
	_notify("No AI provider connected. Open AI setup.",AMBER)

func _failure_no_provider(parser_error:String):
	_open_right("NO AI CONNECTED")
	showing_error=true
	_text("No AI connected. Open AI setup to connect ChatGPT or a local model for free-form prompts, or enter an offline command.",RED,14,2)
	_text("Offline parser: "+parser_error,SOFT,13,2)
	_link("Open AI setup","ai_setup")
	if not db.world.is_empty(): _link("Offline commands","guide")
	_notify("No AI connected. Open AI setup or use an offline command.",RED)

func _plan_example():
	if pending or request_context or busy:return
	_input_mode = "plan"
	input.text=FileAccess.get_file_as_string("res://examples/return_signal.plan.txt").strip_edges()
	input.scroll_vertical=0
	_update_placeholder(_world())
	_controls()
	input.grab_focus()
	_notify("Sample loaded. Edit it if needed, then click Plan & test.")

func _waiting():
	if _exclusive_busy:
		if retry_notice:
			_notify(retry_notice,AMBER)
			return
		var elapsed=floori((Time.get_ticks_msec()-request_started)/1000.0)
		var names = {"chatgpt":"ChatGPT","claude":"Claude","gemini":"Gemini","venice":"Venice"}
		_notify("Waiting for "+names.get(_configured_provider(),"local model")+" · %d s"%elapsed+draft_progress,AMBER)
		return
	if jobs.has_active():
		_sync_jobs()
		var wj := jobs.watched_job()
		if not wj.is_empty():
			var started := mini(request_started, int(wj.started_msec)) if request_started > 0 else int(wj.started_msec)
			var elapsed := maxi(0, floori((Time.get_ticks_msec() - started) / 1000.0))
			var names = {"chatgpt":"ChatGPT","claude":"Claude","gemini":"Gemini","venice":"Venice"}
			var count := jobs.active_count()
			var prefix:String = "Waiting for "+str(names.get(_configured_provider(),"local model"))
			if count > 1: prefix = "%d jobs active · %s" % [count, wj.label]
			var extra := (" · " + str(wj.detail)) if str(wj.detail) not in ["", "Working", "Queued"] else ""
			_notify("%s · %d s%s" % [prefix, elapsed, extra], AMBER)

func _model_waiting(message:String,_seconds:int):
	if not _exclusive_busy: return
	retry_notice = message
	live_stream.set_wait(message)
	if busy: _waiting()

func _draft_reply_started(message:String):
	live_stream.next_reply()
	draft_progress=" · "+message
	request_started=Time.get_ticks_msec()
	_waiting()
	request_clock.start(1.0)

func _cancel_work():
	# The pressed button hides when the request ends. Delete must still reach the highlighted row.
	tree.grab_focus()
	if _exclusive_busy:
		cancel_requested=true
		retry_notice=""
		cancel_plan.disabled=true
		request_clock.stop()
		model.cancel_request()
		return
	var wj := jobs.watched_job()
	if not wj.is_empty():
		_stop_job(int(wj.id))

func _review_plan():
	if plan_board or not pending or not pending.summary.has("planning"):return
	plan_board=PlanBoard.new()
	add_child(plan_board)
	plan_board.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	plan_board.open(self,pending)

func _show_saved_draft():
	if busy: return
	var saved = DraftStore.load_draft(db.path)
	if saved.is_empty():
		_inspect()
		return
	_open_right("SAVED DRAFT")
	if saved.has("error"):
		_text(str(saved.error),RED,14,2)
		_link("Discard unreadable draft","draft_discard")
		_link("Back to details","details")
		return
	var changed = not str(saved.get("base_revision","")).is_empty() and str(saved.base_revision) != db.revision
	var title_text = str(saved.draft.get("title","Untitled"))
	_text(title_text,TEXT,19)
	var kind_label = "New game draft" if saved.kind == "new" else "Saved edit draft"
	var rep_count = int(saved.get("replies",0))
	var op_count = saved.get("operations",[]).size()
	_text("%s  ·  %d %s  ·  %d %s"%[kind_label,rep_count,"reply" if rep_count==1 else "replies",op_count,"edit" if op_count==1 else "edits"],SOFT,13)
	if saved.get("saved_at"): _text("Saved "+str(saved.saved_at),SOFT,12,2)
	if saved.get("prompt"): _text("Prompt: "+str(saved.prompt).left(240),TEXT,13,2)
	if saved.get("note"): _text("Left off at: "+str(saved.note),MINT,13,2)
	if changed:
		_text("The project changed since this draft was saved.",AMBER,15,1)
		_text("Continuing or reviewing uses the saved draft. Applying it will replace those newer edits on disk unless you discard it.",AMBER,13,2)
	if DraftStore.unfinished(saved): _link("Continue draft","draft_continue")
	_link("Review draft","draft_review")
	_link("Discard draft","draft_discard")
	_link("Back to details","details")

func _discard_saved_draft():
	if busy: return
	var own = not pending.is_empty() and DraftStore.may_change(db.path,pending.summary.get("draft_id",""))
	DraftStore.clear(db.path)
	if own:
		_discard()
		return
	_refresh(false)
	_notify("Saved draft discarded.")

func _review_saved_draft():
	if busy: return
	var saved = DraftStore.load_draft(db.path)
	if saved.is_empty() or saved.has("error"):
		_show_saved_draft()
		return
	if _guard_waiting_jobs("reviewing a saved draft", str(saved.get("id", ""))): return
	var changed = not str(saved.get("base_revision","")).is_empty() and str(saved.base_revision) != db.revision
	var warnings = []
	if changed:
		warnings.append("The project changed since this draft was saved. Applying replaces those newer edits on disk.")
	if saved.kind == "new":
		var summary = {"game":{"replies":int(saved.get("replies",0)),"missing":saved.get("missing",[])},
			"repairs":saved.get("repairs",[]),"tasks":saved.get("logbook",[]),"routes":{},"visited":0,"draft_id":saved.id}
		_preview(saved.draft,{},[],true,summary,warnings)
	else:
		_preview(saved.draft,{},[],changed,{"draft_id":saved.id},warnings + Array(saved.get("repairs",[])))

func _continue_saved_draft():
	if busy: return
	if _configured_provider()=="":
		_no_provider_prompt()
		return
	var saved = DraftStore.load_draft(db.path)
	if saved.is_empty() or saved.has("error"):
		_show_saved_draft()
		return
	if _guard_waiting_jobs("continuing a saved draft", str(saved.get("id", ""))): return
	for j in jobs.jobs.duplicate():
		if j.status == "ready" and str(j.draft_id) == str(saved.id):
			if _active_job_id == int(j.id): _active_job_id = 0
			jobs.remove(int(j.id), live_reply)
	var changed = not str(saved.get("base_revision","")).is_empty() and str(saved.base_revision) != db.revision
	var version = db.revision
	pending = {}
	planning_active = saved.kind == "new"
	cancel_requested = false
	retry_notice = ""
	cancel_plan.disabled = false
	request_started = Time.get_ticks_msec()
	_exclusive_busy = true
	busy = true
	live_stream.bind_label(live_reply)
	_controls()
	_waiting()
	request_clock.start(1.0)
	var req = {"text":str(saved.get("prompt",""))}
	var answer = await GameDraft.resume(saved,db.world,model,ai_model,req,_draft_reply_started,func():return cancel_requested,_live_preview,db.path)
	request_clock.stop()
	draft_progress = ""
	planning_active = false
	retry_notice = ""
	_exclusive_busy = false
	busy = jobs.has_active()
	_controls()
	if cancel_requested and answer.has("error"):
		_refresh(false)
		_notify("Cancelled. Saved draft kept on disk.")
		return
	if version != db.revision or db.check_disk():
		_refresh(false)
		_failure("Project changed while resuming. Reload and try again.")
		return
	if answer.has("error"):
		_failure(str(answer.error))
		return
	var warnings = ["The project changed since this draft was originally saved. Applying replaces those newer edits on disk."] if changed else []
	if saved.kind == "new":
		if answer.get("plan",{}).get("ops")==[]:
			_model_finished(answer.get("notes",[]))
			return
		var summary = {"draft_id":saved.id}
		for field in ["tasks","routes","visited","repairs"]: summary[field] = answer[field]
		if answer.has("game"): summary.game = answer.game
		if answer.has("visual_review"): summary.visual_review = answer.visual_review
		_preview(answer.world,{},[],true,summary,warnings)
	else:
		var plan = answer.get("plan",answer)
		if plan.get("ops")==[]:
			_refresh(false)
			_model_finished(answer.get("notes",[]))
			return
		var notes = warnings + Array(answer.get("notes",[]))
		var vr = answer.get("visual_review",{})
		if changed: _preview(answer.world,{},[],true,{"visual_review":vr,"draft_id":saved.id},notes)
		else: _propose(plan,notes,answer.get("world",{}),vr,saved.id)

func _guard_waiting_jobs(action:String, ignore_draft_id:String="") -> bool:
	if jobs.has_active():
		_failure("Review or discard waiting jobs before %s." % action)
		return true
	for j in jobs.jobs:
		if j.status == "ready" and (ignore_draft_id.is_empty() or str(j.draft_id) != ignore_draft_id):
			_failure("Review or discard waiting jobs before %s." % action)
			return true
	return false

func _draft_game():
	if _guard_waiting_jobs("starting a new game"): return
	if _configured_provider()=="":
		_no_provider_prompt()
		return
	_input_mode="game"
	_update_placeholder(_world())
	_controls()
	input.grab_focus()
	input.select_all()
	_notify("Describe a new game, then click Preview.")

func _design(s:String):
	var game = _input_mode=="game"
	if game and _configured_provider()=="":
		_no_provider_prompt()
		return
	if game and DraftStore.exists(db.path):
		_show_saved_draft()
		_notify("Continue or discard the saved draft before building a new game.",AMBER)
		return
	if game and jobs.has_active():
		_notify("Wait for or stop active jobs before building a new game.",AMBER)
		return
	var version=db.revision
	planning_active=true
	cancel_requested=false
	retry_notice=""
	cancel_plan.disabled=false
	_exclusive_busy=true
	busy=true
	live_stream.bind_label(live_reply)
	_controls()
	var answer:Dictionary
	if game:
		answer=await GameDraft.prepare(s,model,ai_model,_draft_reply_started,func():return cancel_requested,_live_preview,db.path,db.revision)
		request_clock.stop()
		draft_progress=""
	else:
		_notify("Checking plan and dependencies...")
		var local=model if _configured_provider() != "" else null
		answer=await Planner.prepare(s,db.world,focus,local,ai_model,_notify,self,func():return cancel_requested)
	planning_active=false
	retry_notice=""
	_exclusive_busy=false
	busy=jobs.has_active()
	_controls()
	if cancel_requested and answer.has("error"):
		_refresh(false)
		_notify("Cancelled. Nothing changed.")
		return
	if version!=db.revision or db.check_disk():
		_failure("Project changed during planning. Reload and try again.")
		return
	if answer.get("plan",{}).get("ops")==[]:
		_model_finished(answer.notes)
		return
	_show_plan(answer,game)
	if pending and pending.summary.has("planning"):
		_review_plan()

func _asset_library(search:="",band:=0,parts:Dictionary={}):
	if busy or request_context or travel_board or level_board or component_board or continuity_board or atelier_board or checks_board or plan_board or focused or lineup or performance:return
	if _world().is_empty():return
	preview_voice.stop_line()
	atelier_board=AtelierBoard.new()
	add_child(atelier_board)
	atelier_board.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	atelier_board.open(self,search,band)
	if parts.has("surface"):atelier_board.inspect_surfaces(parts.target,parts.get("collision",false))
	elif parts:atelier_board.inspect_parts(parts.target)

const AssetExport=preload("res://addons/grove/asset_export.gd")

func _choose_assets(request:Dictionary):
	if request.has("error"):
		_failure(request.error)
		return
	var d=FileDialog.new()
	d.access=FileDialog.ACCESS_FILESYSTEM
	d.file_mode=FileDialog.FILE_MODE_SAVE_FILE
	d.filters=PackedStringArray(["*.zip ; Grove GLB files and manifest"])
	d.title="Export %d designs · %d detail levels each"%[request.ids.size(),request.levels.size()]
	d.current_file="Grove-assets.zip"
	add_child(d)
	d.file_selected.connect(_export_assets.bind(request,db.revision))
	d.visibility_changed.connect(func():
		if not d.visible:d.queue_free())
	d.popup_centered_ratio(0.76)

func _export_assets(path:String,request:Dictionary,version):
	if version!=db.revision or db.check_disk() or busy or pending:
		_failure("The project changed. Review it before exporting these assets.")
		return
	var result=AssetExport.write(db.world,request,path)
	if result.has("error"):
		_failure(result.error)
		return
	_open_right("ASSETS EXPORTED")
	_text("%d GLB files · %d placements"%[result.files,result.instances],MINT,16,2)
	_text(path,TEXT,13,2)
	_text("Manifest includes each design, placement, and LOD. Verified all meshes in Godot.",SOFT,13,2)
	_link("Back to details","details")
	_notify("Exported asset archive.",MINT)

func _travel(options:Dictionary={}):
	if busy or request_context or travel_board or level_board or component_board or continuity_board or checks_board or atelier_board or plan_board or focused or lineup or performance:return
	if not _world():return
	preview_voice.stop_line()
	travel_board=TravelBoard.new()
	add_child(travel_board)
	travel_board.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	travel_board.open(self,options)

func _floors(options:Dictionary={}):
	if busy or request_context or travel_board or level_board or component_board or continuity_board or checks_board or atelier_board or plan_board or focused or lineup or performance:return
	if not _world():return
	preview_voice.stop_line()
	level_board=LevelBoard.new()
	add_child(level_board)
	level_board.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	level_board.open(self,options)

func _components():
	if busy or request_context or travel_board or level_board or component_board or continuity_board or checks_board or atelier_board or plan_board or focused or lineup or performance:return
	if _world().is_empty():return
	preview_voice.stop_line()
	component_board=ComponentBoard.new()
	add_child(component_board)
	component_board.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	component_board.open(self)

func _continuity(command:String,report:Dictionary={}):
	if busy or request_context or travel_board or level_board or component_board or continuity_board or checks_board or atelier_board or plan_board or focused or lineup or performance:return
	if _world().is_empty():return
	preview_voice.stop_line()
	continuity_board=ContinuityBoard.new()
	add_child(continuity_board)
	continuity_board.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	continuity_board.open(self,command,report)

func _game_checks():
	if busy or pending or request_context or checks_board or travel_board or level_board or component_board or continuity_board or atelier_board or plan_board or focused or lineup or performance:return
	if db.failure or db.world.is_empty():
		_failure("Reload a valid world before testing.")
		return
	preview_voice.stop_line()
	checks_board=ChecksBoard.new()
	add_child(checks_board)
	checks_board.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	checks_board.open(self)

func _submit():
	if checks_board or atelier_board or travel_board or level_board or component_board or continuity_board:return
	if not pending.is_empty() or _exclusive_busy or input.text.strip_edges().is_empty():
		if input.text.strip_edges().is_empty() and _input_mode=="game":
			input.grab_focus()
			_notify("Describe the game first.",AMBER)
		elif input.text.strip_edges().is_empty(): _guide()
		return
	if db.world.is_empty(): return
	var s = input.text.strip_edges()
	var active = _configured_provider()
	if _input_mode in ["plan","game"]:
		await _design(s)
		return
	if active == "" or _input_mode == "brief":
		if active == "" and _input_mode == "" and no_provider_mode == NoProviderMode.BLOCK_AND_PROMPT:
			_no_provider_prompt()
			return
		var action=s.to_lower().trim_suffix(".")
		if action in ["show the guide","open the guide","show welcome guide","help me get started","show the welcome guide","open welcome guide"]:
			welcome.show_guide()
			return
		if action in ["ai setup","open ai setup","connect chatgpt","sign in with chatgpt","connect a model","set up ai","test my connection","set up my model"]:
			_ai_setup()
			return
		if action in ["show backups","show my backups","restore a backup","open recovery","open backups","backups and recovery","recover my project"]:
			_recovery()
			return
		if action in ["report a bug","share feedback","show support","get support"]:
			_support()
			return
		if action in ["open the handbook","open the manual","open creator handbook"]:
			_guide_docs()
			return
		if Standalone.matches(s):
			_standalone()
			return
		var trip=TravelCheck.request(action)
		if trip:
			_travel(trip)
			return
		if action in ["open the lantern exchange example","open lantern exchange example","preview the lantern exchange example"]:
			_file_command(53)
			return
		var levels=LevelBoard.request(action)
		if levels:
			_floors(levels)
			return
		for sample in ["tides","kiln"]:
			if action in ["open the "+sample+" example","open "+sample+" example","preview the "+sample+" example"]:
				_file_command(50 if sample=="tides" else 51)
				return
		if action in ["inspect components","show components","review components","open component lab","open the component lab","inspect component","inspect its component"]:
			_components()
			return
		if action in ["open the orrery example","open orrery example","preview the orrery example"]:
			_file_command(47)
			return
		if action in ["open the garden example","open garden example","preview the garden example","open borrowed sun example"]:
			_file_command(48)
			return
		if action in ["open the rain organ example","open rain organ example","preview the rain organ example"]:
			_file_command(45)
			return
		var continuity=ContinuityBoard.Query.query(s,db.world,focus)
		if continuity:
			_continuity(s,continuity)
			return
		var imported=preload("res://addons/grove/portable.gd").plan(s,db.world,focus)
		if imported:
			_propose(imported)
			return
		var export_request=AssetExport.parse(s,db.world,focus)
		if export_request:
			_choose_assets(export_request)
			return
		var surfaces=AtelierBoard.surface_request(s)
		if surfaces:
			_asset_library("",0,surfaces)
			return
		var parts=AtelierBoard.parts_request(s)
		if parts:
			_asset_library("",0,parts)
			return
		var library=AtelierBoard.request(s)
		if library:
			_asset_library(library.search,library.band)
			return
		if action in ["review game checks","show game checks","edit game checks","open game checks","run game checks"]:
			_game_checks()
			if checks_board and action=="run game checks":await checks_board.run_checks()
			return
		if s.length()<256 and (s.to_lower().contains("focus") or s.to_lower().contains("paged")):
			var control=FocusWords.parse(s)
			if not control.has("error") and control.ops.size()==1 and control.ops[0].kind=="mode" and control.ops[0].value=="focused":
				_request_focus()
				return
		if s.to_lower().trim_suffix(".") in ["show texture atlas","inspect texture atlas","show texture budget","show texture budgets","show the texture atlas","inspect texture budget"]:
			_textures()
			return
		if s.to_lower().trim_suffix(".") in ["show geometry budgets","show triangle budgets","show geometry","show triangle counts"]:
			_geometry()
			return
		var portrait=PerformanceReview.parse(s,db.world,focus)
		if portrait:
			_performance(portrait)
			return
		var compare=Lineup.parse(s,db.world,focus)
		if compare:
			_compare(compare)
			return
		if Audit.recognizes(s):
			_audit(s)
			return
		var lookup=RegEx.create_from_string(r"(?i)^(?:find|search|show) (?:world )?(?:lore|facts?)(?: (?:about |for )?(.*?))?(?: on branch ([a-z][a-z0-9_]*))?(?: on day ([0-9]+))?\.?$").search(s)
		if lookup:
			_facts(lookup.get_string(1).strip_edges(),lookup.get_string(2).to_lower(),-1 if not lookup.get_string(3) else int(lookup.get_string(3)))
			return
	if _input_mode == "brief":
		_show_plan(Brief.compile(s,db.world,focus),false)
		return
	if active != "":
		input.clear()
		await _model_preview({"text":s})
		return
	var plan = English.plan(s,db.world,focus)
	if plan.has("error"):
		_failure_no_provider(plan.error)
		return
	_propose(plan)

func _live_preview(draft:Dictionary,view_zone:String,view_focus:Dictionary):
	if not busy or cancel_requested: return
	var target_zone = view_zone if draft.get("zones",{}).has(view_zone) else str(draft.get("start",zone))
	stage.render(draft,target_zone,view_focus)
	if view_focus and stage.handles.has(view_focus.get("table","")+"."+view_focus.get("id","")):
		stage.frame_selected()

func _target_label(target:Dictionary) -> String:
	var t := str(target.get("table",""))
	var id := str(target.get("id",""))
	if t and id and db.world.get(t,{}).has(id):
		return str(db.world[t][id].get("name",id))
	return str(db.world.get("zones",{}).get(zone,{}).get("name",zone))

func _model_preview(request:Dictionary):
	if request.has("component"):
		await _component_preview(request)
		return
	var revising:bool = request.has("proposal") and not pending.is_empty()
	if not revising: input.clear()
	var target:Dictionary = jobs.find(_active_job_id).get("target",pending.get("old_focus",focus)).duplicate() if revising else focus.duplicate()
	var named = Model.named_role(request.text)
	request_started = Time.get_ticks_msec()
	var job := jobs.enqueue({
		"prompt": str(request.text),
		"label": ModelJobs.make_label(str(request.text), _target_label(target)),
		"target": target,
		"zone": zone,
		"role": named.role,
		"request": request,
		"base_revision": pending.get("revision", db.revision) if revising else db.revision,
		"base_world": db.world,
		"revising": revising,
		"revises": _active_job_id if revising else 0,
		"previous_pending": pending if revising else {}
	}, live_reply)
	_waiting()
	await job.done.wait()

func _component_preview(request:Dictionary):
	var previous = pending
	var version = previous.get("revision",db.revision)
	_exclusive_busy = true
	busy = true
	cancel_requested=false
	retry_notice=""
	cancel_plan.disabled=false
	request_started=Time.get_ticks_msec()
	live_stream.bind_label(live_reply)
	_controls()
	_waiting()
	request_clock.start(1.0)
	var plan = await ComponentBoard.Specialist.request(model,request.text,db.world,request.component,ai_model,request)
	request_clock.stop()
	retry_notice=""
	_exclusive_busy = false
	busy = jobs.has_active()
	_controls()
	if cancel_requested and plan.has("error"):
		_refresh(false)
		_notify("Request cancelled. Nothing changed.")
		return
	if version != db.revision:
		_refresh(false)
		_failure("Project changed while waiting for the model.")
		return
	var notes = Array(request.get("notes",[]))
	if plan.get("ops")==[]:
		_refresh(false)
		_model_finished(notes)
		return
	_propose(plan,notes)
	if is_same(previous,pending): return
	if request.has("proposal"): pending.model_request = request
	for key in ["old_focus","old_zone","camera"]:
		if previous.has(key): pending[key] = previous[key]
	if previous.has("uncarried"): _carry()
	_controls()

func _job_notify(message:String, job:Dictionary):
	job.live.next_reply()
	job.detail = message
	job.started_msec = Time.get_ticks_msec()
	if int(job.id) == jobs.watched_id:
		request_started = job.started_msec
	_waiting()

func _job_live_preview(draft:Dictionary, view_zone:String, view_focus:Dictionary, job:Dictionary):
	if int(job.id) != jobs.watched_id or job.call_ctx.get("cancelled",false) or not pending.is_empty(): return
	if zone != job.zone or focus != job.target: return
	job.staged = draft
	var target_zone = view_zone if draft.get("zones",{}).has(view_zone) else str(draft.get("start",zone))
	stage.render(draft,target_zone,view_focus)
	if view_focus and stage.handles.has(view_focus.get("table","")+"."+view_focus.get("id","")):
		stage.frame_selected()

func _restore_stage(job:Dictionary):
	if not is_same(stage.preview_world,job.staged): return
	var moved:bool = stage.zone != zone
	stage.render(_world(),zone,focus)
	if moved: stage.home()

func _run_job(job:Dictionary):
	var want_stream:bool = model.text_delta.has_connections()
	var call_ctx := ModelJobs.make_call(
		(func(delta:String): job.live.add_text(delta, job.base_world, job.target)) if want_stream else Callable(),
		func(delta:String): job.live.add_thinking(delta),
		func(msgs:Array): job.live.correction(msgs),
		func(msg:String, _s:int):
			job.live.set_wait(msg)
			job.detail = msg if msg else "Working"
			_waiting(),
		func(ev:Dictionary): job.live.visual_event(ev)
	)
	job.call_ctx = call_ctx
	if int(job.id) == jobs.watched_id:
		job.live.bind_label(live_reply)
	var req:Dictionary = job.request.duplicate()
	req._call = call_ctx
	if not str(job.clash_prompt).is_empty():
		req.clash_prompt = job.clash_prompt
	var named = Model.named_role(str(job.prompt))
	var plan
	var world := {}
	var notes := []
	var visual_review := {}
	var continued := false
	var draft_id := ""
	var is_cancelled := func(): return bool(call_ctx.get("cancelled", false))
	if named.role == "general":
		var save_path:String = db.path if (jobs.jobs.size() == 1 or job.revising) else ""
		var built = await GameDraft.extend(named.text, job.base_world, job.target, model, ai_model, req, is_cancelled, _job_notify.bind(job), _job_live_preview.bind(job), save_path, job.base_revision)
		plan = built.get("plan", built)
		world = built.get("world", {})
		notes = built.get("notes", [])
		visual_review = built.get("visual_review", {})
		continued = built.get("continued", false)
		draft_id = built.get("draft_id", "")
	else:
		var spec = await ModelEyes.run_specialist(model, req, job.base_world, job.target, named.role, ai_model, _job_live_preview.bind(job), _job_notify.bind(job), is_cancelled)
		plan = spec.get("plan", spec)
		world = spec.get("world", {})
		notes = spec.get("notes", [])
		visual_review = spec.get("visual_review", {})
	var was_cancelled:bool = bool(call_ctx.get("cancelled", false))
	ModelJobs.clear_call(job)
	_restore_stage(job)
	if req.has("proposal"): job.request.proposal = req.proposal
	if req.has("draft_id"): job.request.draft_id = req.draft_id
	var req_notes := Array(req.get("notes", []))
	var was_sole:bool = jobs.jobs.size() == 1 and pending.is_empty()
	if was_cancelled and plan.has("error"):
		var restore_prompt := str(job.prompt)
		var was_rev:bool = job.revising
		jobs.remove(int(job.id), live_reply)
		if was_sole and not was_rev and input.text.strip_edges().is_empty():
			input.text = restore_prompt
		if not was_rev: _refresh(false)
		else: _controls()
		_notify("Request cancelled. Nothing changed." if was_sole or was_rev else "Stopped · " + job.label)
		job.done.finished.emit(job)
		return
	var restore_failed:bool = was_sole and not job.revising and input.text.strip_edges().is_empty()
	var disk_err := db.check_disk()
	if not disk_err.is_empty():
		job.error = "Project changed on disk. Reload and try again."
		if restore_failed:
			jobs.remove(int(job.id), live_reply)
			input.text = str(job.prompt)
			_refresh(false)
			_failure(job.error)
		else:
			job.status = "failed"
			job.detail = job.error
			_sync_jobs()
			_notify("Job failed · " + job.label, RED)
		job.done.finished.emit(job)
		return
	if plan.has("error"):
		job.error = str(plan.error)
		if job.revising:
			jobs.remove(int(job.id), live_reply)
			_controls()
			_failure(job.error)
		elif restore_failed:
			jobs.remove(int(job.id), live_reply)
			input.text = str(job.prompt)
			_refresh(false)
			_failure(job.error)
		else:
			job.status = "failed"
			job.detail = job.error.get_slice("\n", 0)
			_sync_jobs()
			_notify("Job failed · " + job.label, RED)
		job.done.finished.emit(job)
		return
	var all_notes:Array = job.clash_notes + notes + req_notes
	if plan.get("ops") == []:
		jobs.remove(int(job.id), live_reply)
		if was_sole and not job.revising:
			if input.text.strip_edges().is_empty(): input.text = str(job.prompt)
			_refresh(false)
			_model_finished(all_notes)
		else:
			_notify("Finished without changes · " + job.label, AMBER)
		job.done.finished.emit(job)
		return
	job.ops = plan.ops
	job.world = world
	job.notes = all_notes
	job.visual_review = visual_review
	job.continued = continued
	job.draft_id = draft_id
	job.room_warnings = Array(plan.get("room_warnings", []))
	# Fast O(k) clash check when another edit committed while this job ran.
	if db.revision != job.base_revision:
		var clashes := ModelJobs.find_clashes(job.ops, job.base_world, db.world)
		if not clashes.is_empty():
			if jobs.requeue_clash(job, clashes, db.world, db.revision):
				_notify("Clash on %s · redoing %s on current state." % [", ".join(ModelJobs.clash_keys(clashes)), job.label], AMBER)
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
	if job.revising and is_same(job.previous_pending, pending):
		_open_job_review(job)
	elif jobs.jobs.size() == 1 and pending.is_empty() and not _exclusive_busy and input.text.strip_edges().is_empty():
		_open_job_review(job)
	else:
		_notify("Ready to review · " + job.label, MINT)
	job.done.finished.emit(job)

func _open_job_review(job:Dictionary):
	if job.is_empty() or job.status != "ready": return
	if _exclusive_busy or (not pending.is_empty() and _active_job_id == 0 and not is_same(job.previous_pending, pending)):
		_notify("Finish the current preview or request before reviewing another job.", AMBER)
		return
	var world:Dictionary = job.world
	if db.revision != job.base_revision:
		var clashes := ModelJobs.find_clashes(job.ops, job.base_world, db.world)
		if not clashes.is_empty() and job.clash_versions.is_empty():
			if jobs.requeue_clash(job, clashes, db.world, db.revision):
				_notify("Clash on %s · redoing %s on current state." % [", ".join(ModelJobs.clash_keys(clashes)), job.label], AMBER)
				return
		# Replay once against the current world when the person opens Review.
		var replayed := Store.apply(db.world, {"ops": job.ops})
		if replayed.has("error"):
			if job.clash_versions.is_empty():
				if jobs.requeue_clash(job, clashes, db.world, db.revision, null, str(replayed.error)):
					_notify("Clash replaying %s · redoing on current state." % job.label, AMBER)
					return
			_failure("\n".join(job.clash_versions if not job.clash_versions.is_empty() else [str(replayed.error)]))
			return
		world = replayed.world
		job.world = world
		job.base_world = db.world
		job.base_revision = db.revision
	var previous = job.previous_pending if job.revising else {}
	var warnings:Array = job.room_warnings + job.clash_versions + job.notes
	var shown = pending
	_propose({"ops": job.ops}, warnings, world, job.visual_review, job.draft_id)
	if is_same(shown, pending):
		if job.revising and is_same(previous, pending): jobs.remove(int(job.id), live_reply)
		return
	if not pending.is_empty():
		pending.prompt = job.prompt
		if jobs.find(int(job.revises)).get("status", "") == "ready":
			jobs.remove(int(job.revises), live_reply)
		_active_job_id = int(job.id)
		if not job.continued and job.request.has("proposal"):
			pending.model_request = job.request
		if job.revising:
			for key in ["old_focus","old_zone","camera"]:
				if previous.has(key): pending[key] = previous[key]
			if previous.has("uncarried"): _carry()
			if not previous.has("prompt"):
				jobs.remove(int(job.id), live_reply)
				_active_job_id = 0
	_sync_jobs()

func _stop_job(id:int):
	jobs.cancel(id, model, live_reply)
	_sync_jobs()

func _discard_job(id:int):
	if _active_job_id == id:
		_discard()
		return
	var job := jobs.find(id)
	if not job.is_empty() and not str(job.draft_id).is_empty():
		DraftStore.finish(db.path, str(job.draft_id))
	jobs.remove(id, live_reply)
	_notify("Discarded · " + str(job.get("label", "job")))

func _retry_job(id:int):
	jobs.retry_failed(id, db.world, db.revision, null, live_reply)
	_waiting()

func _recheck_ready_clashes():
	for job in jobs.jobs.duplicate():
		if job.status != "ready": continue
		if job.base_revision == db.revision: continue
		var clashes := ModelJobs.find_clashes(job.ops, job.base_world, db.world)
		if not clashes.is_empty():
			if jobs.requeue_clash(job, clashes, db.world, db.revision):
				_notify("Clash on %s · redoing %s on current state." % [", ".join(ModelJobs.clash_keys(clashes)), job.label], AMBER)
			else:
				_notify("Clashed twice on %s · open Review to decide." % job.label, AMBER)

func _prepare_external(s:String,role:String):
	if role == "auto":
		var named = Model.named_role(s)
		role = named.role
		s = named.text
	request_context = {"role":role,"text":s,"focus":focus.duplicate(),"prompt":Model.prompt(s,db.world,focus,role),"stamp":db.revision}
	_controls()
	_open_right("EXTERNAL MODEL   /   "+role.to_upper())
	_text("Inspect the context before sharing. Copy the request into your model, then paste its JSON response in the text area below.",SOFT,13,2)
	_text(request_context.prompt,TEXT,13)
	external = _card(bar,INK,6)
	var pane = _box(external,true,true)
	var buttons = _box(pane)
	_button(buttons,"Copy request",func(): DisplayServer.clipboard_set(request_context.prompt); _notify("Copied the model request."))
	_button(buttons,"Review reply",_receive,true)
	var reply = _add(pane,TextEdit.new(),true)
	reply.name = "Reply"
	reply.custom_minimum_size.y = 84
	reply.placeholder_text = "Paste JSON from your model"
	_entry(reply)
	input.hide()

func _receive():
	if request_context.get("focus",focus)!=focus or request_context.stamp!=db.revision:
		_failure("Selection or revision changed. Discard and prepare the request again.")
		return
	var text = external.find_child("Reply",true,false).text.strip_edges()
	if text.begins_with("```"):
		text = text.trim_prefix("```json").trim_prefix("```").trim_suffix("```").strip_edges()
	var plan = Store.parse(text)
	var role = request_context.role
	if role == "structures" and not plan.has("error"):plan = Model.structure_plan(plan,db.world,focus,request_context.get("text",""))
	var issue = str(plan.error) if plan.has("error") else Model.authorize(plan,role)
	if issue == "": issue = Model.check_scope(plan,focus,db.world,role)
	if issue:
		_failure(issue)
		return
	_close_external()
	_propose(plan)

func _close_external():
	request_context.clear()
	if is_instance_valid(external):
		bar.remove_child(external)
		external.queue_free()
		external = null
	input.show()
	_controls()

func _propose(plan:Dictionary,notes:=[],world:={},visual_review:={},draft_id:=""):
	var r = {"world":world} if world else Store.apply(db.world,plan)
	if r.has("error"):
		_failure(r.error)
		return
	var last = {}
	for e in plan.ops:
		if e.op in ["put","patch"] and r.world[e.table].has(e.id):
			last = {"table":e.table,"id":e.id}
	var summary = {"visual_review":visual_review} if visual_review else {}
	if draft_id: summary.draft_id = draft_id
	_preview(r.world,last,[],false,summary,Array(plan.get("room_warnings",[]))+notes)


func _preview(w:Dictionary,last={},notes=[],replace=false,summary={},warnings=[]):
	if replace and _guard_waiting_jobs("replacing the project"): return
	var res = Store.verify(w)
	if res.has("error"):
		_failure(res.error)
		return
	var diff = Store.compare(db.world,w)
	if diff.is_empty() and not (replace and db.failure):
		_notify("Nothing to change.",AMBER)
		return
	pending = {"world":w,"revision":db.revision,"old_focus":focus,"old_zone":zone,
		"description":Review.describe(db.world,diff),
		"diff":diff,"summary":summary,"notes":notes,"replace":replace,"warnings":warnings}
	# Loss of a reachable route can be a deliberate rewrite. Show the impact
	# alongside the diff so the author can decide before committing.
	if not replace and (db.world.quests or db.world.get("goals",{})):
		var old = Explorer.explore(db.world)
		var changed = Explorer.explore(w)
		for path in old.paths:
			if not changed.paths.has(path):
				pending.warnings.append(path+" was reachable. No route was found in the preview.")
		if old.truncated or changed.truncated:
			pending.warnings.append("Quest search reached its limit. Some routes remain unverified.")
	if not replace:
		pending.warnings.append_array(Placement.warnings(Graph.Playable.world(w),diff))
		var prior_warnings = {}
		var prior_ignored = {}
		if not db.world.is_empty():
			for warning in Graph.warnings(db.world): prior_warnings[warning] = true
			for item in Graph.Playable.ignored(db.world): prior_ignored[item.key + "\n" + item.message] = true
		for warning in Graph.warnings(w):
			if not prior_warnings.has(warning): pending.warnings.append(warning)
		for item in Graph.Playable.ignored(w):
			if not prior_ignored.has(item.key + "\n" + item.message) and not pending.warnings.any(func(line): return line.begins_with(item.message)):
				pending.warnings.append(item.message)
		if db.world.has("lore") or w.has("lore"):
			for warning in Lore.impact(db.world,w):
				pending.warnings.append(warning)
	else:
		for item in Graph.Playable.ignored(w):
			if not pending.warnings.any(func(line): return line.begins_with(item.message)):
				pending.warnings.append(item.message)
	if replace:
		focus = {}
		zone = w.start
		filter.clear()
	var converted=""
	if not replace:
		for change in diff:
			if change.field=="kind" and change.record.begins_with("props.") and change.before=="box" and change.after=="level":
				var candidate=change.record.trim_prefix("props.")
				if RoomGroup.is_room(w.props[candidate]):
					converted=candidate
					if focus.get("id")==candidate:break
	if converted:
		last={"table":"props","id":converted}
		pending.camera=[stage.pivot,stage.yaw,stage.pitch,stage.radius]
	if not last.is_empty():
		focus = last
		zone = w[last.table][last.id].get("zone",last.id if last.table=="zones" else zone)
	_refresh(true)
	if replace: stage.home()
	elif converted:stage.frame_selected()
	elif last.get("table")=="props" and not w.props[last.id].has("room_id") and AtelierBoard.assembled(w.props[last.id]):
		AtelierBoard.frame_group(stage,diff)
	if summary.has("game"): _notify("Preview. Click Apply to save, or Discard.",AMBER)
	else: _notify("Click Apply to save this preview.",AMBER)

func _review_game():
	_text("Apply replaces the current game.",AMBER,15,2)
	var w = pending.world
	var game = pending.summary.game
	_text(w.title,TEXT,18)
	var counts = PackedStringArray()
	for table in Model.TABLES:
		if w.get(table,{}): counts.append("%s %d"%[LABEL[table],w[table].size()])
	_text("  ·  ".join(counts),SOFT,13)
	_text("Built in %d %s."%[game.replies,"reply" if game.replies==1 else "replies"],SOFT,13,2)
	if game.missing:
		_text("NOT BUILT",AMBER,12)
		_text("The model says Grove cannot express these parts of your prompt:",SOFT,13)
		for part in game.missing: _text(part,AMBER,13)
		_text("",SOFT,6)
	if pending.summary.repairs:
		_text("DRAFT NOTES",AMBER,12)
		for message in pending.summary.repairs: _text(message,AMBER,13,2)
	for id in w.zones: _link(str(w.zones[id].get("name",id)),{"table":"zones","id":id})
	_text("",SOFT,6)
	for id in w.get("goals",{}): _link(str(w.goals[id].get("name",id)),{"table":"goals","id":id})
	_link("Check routes","test")

func _review_visual(vr:Dictionary):
	if vr.is_empty(): return
	var pictures := int(vr.get("pictures",0))
	var passes := int(vr.get("passes",0))
	var changes:Array = vr.get("changes",[])
	var vr_notes:Array = vr.get("notes",[])
	var note_text := str(vr.get("note",""))
	if pictures <= 0 and note_text.is_empty() and vr_notes.is_empty(): return
	_text("\nVISUAL REVIEW",MINT if pictures>0 else AMBER,12)
	if pictures > 0:
		_text("Sent %d %s across %d %s."%[pictures,"picture" if pictures==1 else "pictures",passes,"pass" if passes==1 else "passes"],TEXT,13)
		if not changes.is_empty():
			_text("Changed after seeing pictures:",SOFT,13)
			for line in changes: _text("• "+str(line),TEXT,13)
		elif vr.get("inspected",false):
			_text("No further changes needed after inspecting the preview.",SOFT,13)
	for msg in vr_notes:
		if str(msg): _text(str(msg),AMBER,13)
	if note_text and note_text not in vr_notes:
		_text(note_text,AMBER,13)
	_text("",SOFT,4)

func _review(offset:=0):
	_open_right("REVIEW  /  %d CHANGE%s" % [pending.diff.size(),"" if pending.diff.size()==1 else "S"])
	_text(pending.description.text,TEXT,15,2)
	for warning in pending.warnings:_text(warning,AMBER,13)
	_review_visual(pending.summary.get("visual_review",{}))
	ScriptView.review(self,db.world,pending.world)
	if pending.summary.has("planning"):
		_link("Review plan and playtests","plan_board")
		if pending.summary.planning.blocked:_text("Playtest failed. Fix the plan before applying.",RED,14,2)
	var saved_draft = DraftStore.load_draft(db.path) if DraftStore.may_change(db.path,pending.summary.get("draft_id","")) else {}
	if not saved_draft.has("error") and DraftStore.unfinished(saved_draft):
		_link("Continue building saved draft","draft_continue")
	var game = pending.summary.has("game")
	if game: _review_game()
	elif pending.replace: _text("Replaces the whole scene",AMBER,16,2)
	if db.world and not db.failure and (db.world.has("memory") or db.world.has("lore") or pending.world.has("memory") or pending.world.has("lore") or pending.diff.size()>3):
		_link("Review impact","impact")
	if pending.world.props.values().any(func(p):return p.has("level") or p.has("elevation")) or db.world.props.values().any(func(p):return p.has("level") or p.has("elevation")):
		_link("Floor inspector","floors")
	if pending.world.actors:_link("Actor routes","travel")
	if pending.world.has("components") or db.world.has("components"):
		_link("Component lab","components")
	if pending.world.has("saves") or pending.world.has("localization") or pending.world.has("lore"):
		_link("Campaign settings","campaign")
	if pending.has("backup"): _text("Restores the selected backup and replaces the unreadable file.",AMBER,14,2)
	if pending.world.dialogue and pending.world.actors.values().any(func(a):return a.has("rig") and a.has("voice")):_link("Performance review","performance")
	if focus.get("table")=="props" and AtelierBoard.assembled(pending.world.props.get(focus.id,{})):
		_link("Inspect parts","part_workshop")
	if focus.get("table")=="props" and AtelierBoard.generated(pending.world.props.get(focus.id,{})):
		_link("Surfaces and collision","surface_view")
	if pending.world.props.values().any(AtelierBoard.generated): _link("Asset library","asset_library")
	if pending.world.has("textures") or db.world.has("textures"): _link("Texture atlas","texture_atlas")
	if pending.world.has("partition") or db.world.has("partition"): _link("World partitions","pages")
	if _has_sites(pending.world): _link("Terrain and buildings","sites")
	if _has_rules(pending.world): _link("World rules","rules")
	if pending.world.has("simulation"): _link("Simulation preview","time")
	if pending.world.has("builds") or pending.world.actors.values().any(func(a): return a.has("rig") or a.has("voice")) or pending.world.props.values().any(func(p): return p.has("mesh") or p.has("finish")):
		_link("Assets and builds","production")
	var sumup = {} if game else pending.summary
	if sumup and sumup.has("tasks"):
		_text(str(sumup.tasks.size())+" tasks  /  "+str(sumup.routes.size())+" routes checked",TEXT,15)
		_text(str(sumup.visited)+" logic states checked",SOFT,13,2)
		for message in sumup.repairs:
			_text("REPAIR",AMBER,12)
			_text(message,AMBER,13,2)
	_link("Inspect preview","details")
	if not game and (pending.world.quests or pending.world.get("goals",{})): _link("Check routes","test")
	if not pending.replace and not pending.summary.has("planning"):
		if pending.diff.all(func(d):return d.record=="World" and d.field in ["textures","partition"]) and pending.diff.any(func(d):return d.field=="textures"):
			_text("\nTexture and page settings keep existing saves.",MINT,13)
		elif pending.diff.all(func(d):return d.record=="World" and d.field=="partition"):
			_text("\nPartition settings keep existing saves.",MINT,13)
		elif pending.has("uncarried"):
			_text("\nCompatible saves load after this edit.",MINT,13)
			_link("Undo save compatibility","carry")
		else:
			_text("\nPlayers may need to start over after this edit.",SOFT,13)
			_link("Let players load compatible saves","carry")
		if pending.has("carry_error"): _text(pending.carry_error,AMBER,13)
	if sumup and sumup.has("tasks"):
		_text("\nDESIGN TASKS",MINT,12)
		for item in sumup.tasks:
			_text(item.role.capitalize()+"   ·   "+str(item.edits),TEXT,13)
			_text(item.task,SOFT,12)
		_text("\nCHANGES",MINT,12)
	if not pending.notes.is_empty():
		_text("\nIMPORT NOTES",AMBER,13)
		for message in pending.notes: _text(message,AMBER,12,2)
	const PAGE=80
	offset=clampi(offset,0,maxi(0,pending.diff.size()-1))
	var stop=mini(offset+PAGE,pending.diff.size())
	if pending.diff.size()>PAGE:
		_text("\nChanges %d–%d of %d    ·    Apply includes all pages." % [offset+1,stop,pending.diff.size()],SOFT,13,2)
		if offset>0: _link("Previous changes",{"review_offset":maxi(0,offset-PAGE)})
		if stop<pending.diff.size(): _link("Next changes",{"review_offset":stop})
	var previous = ""
	var page=pending.diff.slice(offset,stop)
	var structured=page.any(func(d):
		if d.record=="World" and d.field in ["memory","migrations","components","bindings","lore"]:return false
		return d.before is Dictionary or d.after is Dictionary or d.before is Array or d.after is Array)
	if structured:
		_link("Hide JSON" if pending.get("show_json",false) else "Show JSON",{"toggle_json":offset})
	for change in page:
		if change.record=="World" and change.field in ["components","bindings"]:
			var prior=change.before if change.before else {}
			var draft=change.after if change.after else {}
			var keys=draft.keys()
			for id in prior:
				if not draft.has(id):keys.append(id)
			var changed=keys.filter(func(id):return prior.get(id)!=draft.get(id))
			_link(change.field.capitalize()+"   /   %d changed"%changed.size(),"components")
			for id in changed.slice(0,8):
				var action="Removed" if not draft.has(id) else ("Added" if not prior.has(id) else "Updated")
				var label=id if change.field=="components" else "props."+id
				_text(action+"   "+label,RED if not draft.has(id) else TEXT,13)
			if changed.size()>8:_text("Showing eight changes here. Open Component lab for details.",SOFT,12)
			continue
		if change.record=="World" and change.field=="memory":
			var prior=change.before if change.before else {}
			var updated=change.after if change.after else {}
			var ids=updated.keys()
			for id in prior:
				if not updated.has(id):ids.append(id)
			var altered=ids.filter(func(id):return prior.get(id)!=updated.get(id))
			_link("Project memory   /   %d changed"%altered.size(),"memory")
			for id in altered.slice(0,8):
				_text(id,MINT,13)
				if prior.has(id):_text("− "+prior[id].text.left(200),RED,13)
				if updated.has(id):
					_text("+ "+updated[id].text.left(200),TEXT,13)
					if updated[id].watch:_text("Watches "+", ".join(updated[id].watch.keys()),SOFT,12)
					if prior.has(id) and prior[id].watch!=updated[id].watch:_text("Watch list or reviewed version updated.",AMBER,12)
			if altered.size()>8:_text("Showing eight decision changes. Review project memory for the full draft.",SOFT,12)
			continue
		if change.record=="World" and change.field=="lore":
			_link("World facts   /   "+str(change.after.facts.size() if change.after else 0),"facts")
			continue
		if change.record=="World" and change.field=="migrations":
			_text("Save history   /   "+str(change.after.size() if change.after else 0)+" approved steps",SOFT,13)
			continue
		if structured and not pending.get("show_json",false):
			if pending.diff.size()>PAGE or pending.description.more:
				_text("%s · %s"%[change.record,change.field.capitalize()],SOFT,13)
			continue
		if previous != change.record:
			_text("\n"+change.record,MINT,15)
			previous = change.record
		_text(change.field.capitalize(),SOFT,13)
		if change.before != null: _text("− "+_short_value(change.before),RED,13)
		if change.after != null: _text("+ "+_short_value(change.after),TEXT,13)
	if stop<pending.diff.size(): _link("Next changes",{"review_offset":stop})
	info.scroll_to_line(0)

func _accept():
	if pending.is_empty() or _exclusive_busy or _revising_job(): return
	if pending.summary.has("planning"):
		var proposal=pending.summary.planning
		if proposal.blocked:
			_notify("Revise the failed playtest before applying.",RED)
			return
		if proposal.world_hash!=Store.encode(pending.world).sha256_text() or proposal.source_hash!=Store.encode(db.world).sha256_text():
			_failure("This draft changed after the checks. Preview again.")
			return
		if plan_board:plan_board.dismiss()
	var recovered=pending.has("backup")
	var description=pending.description.label
	var err = db.restore_backup(pending.revision,pending.backup) if recovered else db.commit(pending.world,pending.revision)
	if err:
		_failure(err)
		return
	DraftStore.finish(db.path,pending.summary.get("draft_id",""))
	if pending.summary.has("game"): _input_mode=""
	var finished_id := _active_job_id
	_active_job_id = 0
	pending = {}
	if finished_id != 0: jobs.remove(finished_id, live_reply)
	if finished_id == 0: input.clear()
	if enter_after_apply:
		enter_after_apply=false
		if _enter_focus():return
	_refresh(true)
	_layout()
	_recheck_ready_clashes()
	if recovered: _notify("Backup restored. Undo history cleared.",MINT)
	else: _saved("Saved",description)

func _discard():
	if _exclusive_busy or _revising_job(): return
	if not pending and _input_mode=="game":
		_input_mode=""
		_refresh()
		_notify("Game draft cancelled.")
		return
	if plan_board:plan_board.dismiss()
	enter_after_apply=false
	if request_context:
		_close_external()
	var camera=pending.get("camera",[])
	var restore_prompt := str(pending.get("prompt",""))
	var finished_id := _active_job_id
	_active_job_id = 0
	if pending:
		DraftStore.finish(db.path,pending.summary.get("draft_id",""))
		focus = pending.old_focus
		zone = pending.old_zone
		pending = {}
	if finished_id != 0: jobs.remove(finished_id, live_reply)
	if not restore_prompt.is_empty() and input.text.strip_edges().is_empty():
		input.text = restore_prompt
	_refresh(true)
	_layout()
	if camera:
		stage.pivot=camera[0]
		stage.yaw=camera[1]
		stage.pitch=camera[2]
		stage.radius=camera[3]
		stage._pose()
	_notify("Preview discarded")

func _history(back):
	if _exclusive_busy or pending or request_context or focused: return
	var old=db.world
	var err = db.travel(back)
	if err:
		_failure(err)
		return
	_refresh(true)
	_recheck_ready_clashes()
	var before=db.world if back else old
	var after=old if back else db.world
	_saved("Undid" if back else "Redid",Review.describe(before,Store.compare(before,after)).label)

func _placeholder():
	if _exclusive_busy or pending or request_context or focused: return
	var w = db.world
	if w.is_empty(): return
	var n = 1
	while w.props.has("object_"+str(n)): n += 1
	var p = stage.pivot
	var spot=Placement.free_spot(w,zone,Vector2(p.x,p.z),stage.extent)
	if spot==Vector2.INF:
		_notify("No free space for a box here. Pan to an open area and try again.",AMBER)
		return
	var id = "object_"+str(n)
	var result = Store.apply(w,{"ops":[{"op":"put","table":"props","id":id,"value":{
		"name":"Object "+str(n),"pos":[spot.x,spot.y],"zone":zone,"kind":"box"}}]})
	if result.has("error"):
		_failure(result.error)
		return
	var err = db.commit(result.world,db.revision)
	if err:
		_failure(err)
		return
	_input_mode = ""
	focus = {"table":"props","id":id}
	filter.clear()
	input.clear()
	_refresh(true)
	_recheck_ready_clashes()
	stage.frame_selected()
	stage.radius=8.0
	stage.pitch=0.6
	stage._pose()
	input.grab_focus()
	_notify("Shift-drag to move  ·  Drag handles to turn or resize  ·  Ctrl snaps  ·  Esc cancels",MINT)

func check_disk():
	if focused:
		focused.check_disk()
		return
	if db.revision!="" and FileAccess.get_file_as_string(db.path).sha256_text() != db.revision:
		_notify("File changed on disk. Open Project -> Reload from disk.",AMBER)
	var errs = ScriptView.play_errors(db.world, script_error_log)
	if errs != _last_script_errors:
		_last_script_errors = errs.duplicate()
		if not errs.is_empty():
			_notify("Script error in last play. Select the script or open Zone details to fix.", RED)
			if pending.is_empty() and not busy and not is_instance_valid(external): _inspect()

func _play():
	if not pending.is_empty() or not db.failure.is_empty(): return
	var issue=db.check_disk()
	if issue:
		_failure(issue)
		return
	_launch(db.world)

func _launch(world:Dictionary):
	preview_voice.stop_line()
	var audio=Bake.prepare(world)
	if audio.has("error"): _notify("Playing with subtitles. "+audio.error,AMBER)
	if Engine.is_editor_hint():
		EditorInterface.play_main_scene()
	else:
		var process = OS.create_process(OS.get_executable_path(),["--path",ProjectSettings.globalize_path("res://"),"res://main.tscn"])
		if process < 0: _failure("Could not start the game player.")

func _recovery():
	if _guard_waiting_jobs("restoring a backup"): return
	RecoveryBoard.show_for(self)

func _recovered():
	focus={}
	zone=db.world.start
	input.clear()
	_refresh(true)
	_notify("Backup restored.",MINT)

func _standalone():
	Standalone.choose(self)

func _ai_setup():
	if busy or pending or request_context:return
	LaunchTools.connect_ai(self)

func _support():
	LaunchTools.report(self)

func _guide_docs():
	var path="res://docs/CP10-Guide.html"
	if not FileAccess.file_exists(path) or OS.shell_open(ProjectSettings.globalize_path(path))!=OK:
		_notify("Open docs/CP10-Guide.html in your web browser.",AMBER)

func _cloud():
	return model.get("plan_account")!=null and model.plan_account.enabled

func _configured_provider()->String:
	if _cloud(): return "chatgpt"
	if ai_backend in ["ollama","gguf","local","claude","gemini","venice"]: return ai_backend
	return ""

func _set_ai(backend:String,chosen_model:String="",effort:String="",vision_known:bool=false,vision_supported:bool=true,context_limit:int=0,pricing:Dictionary={},efforts:Array=[]):
	ai_backend = backend
	ai_model = chosen_model
	model.api_provider = backend if backend in ["claude","gemini","venice"] else ""
	model.effort = effort
	model.efforts = efforts
	model.vision_known = vision_known
	model.vision_supported = vision_supported
	model.context_limit = context_limit
	model.pricing = pricing.duplicate(true)
	model._ollama_vision_cache.clear()
	_input_mode = ""
	_ai_changed()

func _reset_input_mode():
	_input_mode = ""
	_update_placeholder(_world())
	_controls()

func _ai_changed():
	var active = _configured_provider()
	if active == "chatgpt":
		var slug = str(model.plan_account.selected)
		ai_label.text = "ChatGPT · "+slug if slug else "ChatGPT plan"
	elif active == "ollama":
		ai_label.text = "Ollama · "+ai_model if ai_model else "Ollama"
	elif active == "gguf":
		ai_label.text = "GGUF · "+ai_model if ai_model else "GGUF bridge"
	elif active == "local":
		ai_label.text = "Local · "+ai_model if ai_model else "Local defaults"
	elif active == "claude":
		ai_label.text = "Claude · "+ai_model
	elif active == "gemini":
		ai_label.text = "Gemini · "+ai_model
	elif active == "venice":
		ai_label.text = "Venice · "+ai_model
	else:
		ai_label.text = "No AI · offline commands" if no_provider_mode == NoProviderMode.OFFLINE_FALLBACK else "No AI connected"
	manage_usage.visible = active == "chatgpt"
	if not _world().is_empty(): _update_placeholder(_world())
	_controls()
	if focused: focused._details()
	if component_board: component_board._mode()
	if free_board and free_board.has_method("_refresh_ai_header"): free_board._refresh_ai_header()

func _file_command(i):
	if not pending.is_empty() or busy or checks_board or atelier_board or travel_board or level_board or component_board or continuity_board or free_board: return
	if _input_mode=="game" and i!=61: _reset_input_mode()
	match i:
		0: _preview(Store.blank(),{},[],true)
		61: _draft_game()
		63: _free_make()
		1: _load_file("res://examples/last_relay.json")
		2,3,10:
			if i == 2 and _guard_waiting_jobs("opening another project"): return
			var d = FileDialog.new()
			d.access = FileDialog.ACCESS_FILESYSTEM
			d.filters = PackedStringArray(["*.pck ; Godot game pack" if i==10 else "*.json ; Grove project"])
			d.file_mode = FileDialog.FILE_MODE_OPEN_FILE if i==2 else FileDialog.FILE_MODE_SAVE_FILE
			d.title = "Import Grove project" if i==2 else "Export world"
			if i==3: d.current_file = "Grove-world.json"
			if i==10:
				d.title = "Build playable pack"
				d.current_file = db.world.title.validate_filename()+".pck"
			add_child(d)
			d.file_selected.connect(_load_file if i==2 else (_pack_game if i==10 else _export))
			d.visibility_changed.connect(func():
				if not d.visible: d.queue_free())
			d.popup_centered_ratio(0.76)
		4:
			if _guard_waiting_jobs("reloading from disk"): return
			var err = db.open()
			if err: _failure(err)
			else:
				focus = {}
				zone = db.world.start
				_refresh(true)
				_notify("Reloaded from disk. Undo history cleared.",MINT)
		5: _load_file(db.path+".bak")
		6: OS.shell_open(ProjectSettings.globalize_path("res://grove.agents.json"))
		7: OS.shell_open(ProjectSettings.globalize_path("res://"))
		8: _roadmap()
		9: _guide()
		11: _sample("glass_choir")
		12: _sample("salt_line")
		13: _modules()
		14: _simulate()
		15: _sample("tidewatch")
		16: _sample("crosswinds")
		17: _sample("sun_archive")
		18: _sample("relay_arena")
		19: _production()
		20: _prepare_voice()
		21: _choose_glb()
		62: _choose_scene()
		22: _sample("signal_atlas")
		23: _campaign()
		24: _audit()
		25: _facts()
		26: _sample("prism_garden")
		27: _rules()
		28: _sample("ridge_house")
		29: _sites()
		30: _pages()
		31: _sample("sky_post")
		32: _load_file("res://weather-trial/Weather-Archive.json")
		33: _request_focus()
		34: _sample("first_light")
		35: _sample("glaze_study")
		36: _textures()
		37: _sample("night_signal")
		38: _performance(focus if focus.get("table") in ["actors","dialogue"] else {})
		39: _plan_example()
		40: _game_checks()
		41: _asset_library()
		42: _asset_library("",0,{"target":""})
		43: _asset_library("",0,{"target":"","surface":true})
		44: _continuity("Review continuity.")
		45: _load_file("res://examples/production/rain_organ.json")
		46: _components()
		47: _component_sample("orrery")
		48: _component_sample("garden")
		49: _floors()
		52:_travel()
		54:welcome.show_guide()
		55:_ai_setup()
		56:_recovery()
		57:_standalone()
		58:_guide_docs()
		59:_support()
		60:_test()
		50,51,53:
			var sample="tides" if i==50 else "kiln"
			var instructions=FileAccess.get_file_as_string("res://examples/travel/lantern_exchange.txt" if i==53 else "res://examples/levels/"+sample+".txt")
			if not instructions:
				_failure("Missing example file.")
				return
			var blank=Store.blank()
			var result=Store.apply(blank,English.plan(instructions,blank))
			if result.has("error"):_failure(result.error)
			else:_preview(result.world,{},[],true)

func _component_sample(stem:String):
	if pending or busy or request_context:return
	var instructions=FileAccess.get_file_as_string("res://examples/components/"+stem+".txt")
	if instructions.is_empty():
		_failure("Missing component study file.")
		return
	var blank=Store.blank()
	var result=Store.apply(blank,English.plan(instructions,blank))
	if result.has("error"):
		_failure(result.error)
		return
	_preview(result.world,{},[],true)

func _pack_game(path:String):
	var err = preload("res://addons/grove/pack.gd").build(db.world,path)
	if err: _failure(err)
	else:
		_open_right("GAME EXPORTED")
		_text("Built "+path,TEXT,14,2)
		_text("Run this pack with Godot 4.8 from a terminal. Excludes editor plugins, AI settings, and undo history.",SOFT,13,2)
		_text('godot --main-pack "'+path+'"',MINT,13,2)
		_link("Back to details","details")
		_notify("Saved playable pack.",MINT)

func _load_file(path:String):
	if _guard_waiting_jobs("opening another project"): return
	if not db.failure and not path.ends_with(".bak"):
		var meta=PageLens.probe(path)
		if meta.get("partitioned",false) and meta.total>=FocusDesk.BIG and path!=db.path:
			_enter_focus(path)
			return
	var loaded=Parts.read(path)
	if loaded.has("error"):
		_failure(str(loaded.error))
		return
	var original=loaded.world
	if original.has("scenes"):
		var converted = preload("res://addons/grove/legacy.gd").convert(original)
		if converted.has("error"):
			_failure(str(converted.error))
			return
		_preview(converted.world,{},converted.notes,true)
	else:
		_preview(original,{},[],true)
		if pending and db.failure and path==db.path+".bak":
			pending.backup=loaded.revision
			_review()

func _export(path:String):
	var target=ProjectSettings.globalize_path(path).simplify_path()
	for reserved in [db.path,db.path+".bak","res://grove.agents.json","res://examples/last_relay.json"]:
		if target==ProjectSettings.globalize_path(reserved).simplify_path() or not path.ends_with(".json"):
			_failure("Choose a different JSON file.")
			return
	var issue=Store.export_world(db.world,path)
	if issue:
		_failure(issue)
		return
	_notify("Exported "+path+(" and its .parts folder" if db.world.has("partition") else ""),MINT)


func _show_plan(result:Dictionary,replace:bool):
	if result.has("error"):
		_failure(result.error)
		return
	var summary = {}
	for field in ["tasks","routes","visited","repairs"]: summary[field] = result[field]
	if result.has("planning"):summary.planning=result.planning
	if result.has("game"):summary.game=result.game
	if result.has("visual_review"):summary.visual_review=result.visual_review
	if result.has("draft_id"):summary.draft_id=result.draft_id
	_preview(result.world,{},[],replace,summary)

func _sample(stem:String):
	if pending or busy or request_context: return
	var body = FileAccess.get_file_as_string("res://examples/"+stem+".brief.txt")
	_input_mode = "brief"
	input.text = body
	input.scroll_vertical=0
	_show_plan(Brief.compile(body,Store.blank()),not Brief.is_blank(db.world))

func _modules():
	_open_right("GAME SYSTEMS")
	_link("Back to details","details")
	_text("\nPlayer systems",TEXT,17)
	_text("Systems turn on when your scene uses them, or you can toggle them below.",SOFT,13,2)
	var modes = Modules.resolve(_world())
	var labels = {"combat":"Attacks, hostile AI, and weapons","inventory":"Pack, equipment, and items","journal":"Quest journal and tracking","progression":"XP, skills, and faction standing"}
	for key in modes:
		var label = ("On    " if modes[key] else "Off   ")+key.capitalize()
		if not pending and not busy and not request_context:
			_link(label,"switch:"+key)
		else: _text(label,MINT,14)
		_text(labels[key],SOFT,13,2)
	_text("Goals, movement, and saves stay on. Items can trigger conditions even when the inventory UI is off.",SOFT,13)
	if pending: _link("Review changes","changes")

func _switch(key:String):
	if pending or busy or request_context or not key in Modules.KEYS: return
	var settings = Modules.resolve(db.world)
	settings[key] = not settings[key]
	_propose({"ops":[{"op":"project","value":{"modules":settings}}]})

func _carry():
	if pending.is_empty() or pending.replace or pending.summary.has("planning"): return
	if pending.has("uncarried"):
		pending.world = pending.uncarried
		pending.erase("uncarried")
	else:
		var migrated = Migration.prepare(db.world,pending.world)
		if migrated.has("error"):
			pending.carry_error = migrated.error
		else:
			pending.erase("carry_error")
			pending.uncarried = pending.world
			pending.world = migrated.world
	pending.diff = Store.compare(db.world,pending.world)
	pending.description = Review.describe(db.world,pending.diff)
	_review()


## Rehearse a draft without playing, touching a save or changing the editor revision.
func _simulate(skip:=0):
	if busy or request_context: return
	var raw = _world()
	_open_right("SIMULATION")
	_link("Back to changes" if pending else "Back to details","changes" if pending else "details")
	if not raw.has("simulation") or not raw.simulation is Dictionary:
		_text("\nClock stopped",TEXT,19,2)
		_text("Commands to start simulation:",SOFT,13)
		_text("Start the clock at 17:30.\nSet clock rate to 4 minutes per second.\nEnable daylight, navigation and streaming.",TEXT,14,2)
		return
	if skip<=0 or not rehearsal or not is_same(raw,_sim_source):
		_sim_source=raw
		rehearsal=State.new()
		rehearsal.reset(Graph.Playable.world(raw))
		timeline=Simulation.new()
		timeline.setup(rehearsal)
		seconds_shown=0
	var w = rehearsal.world
	var cfg = Settings.resolve(w)
	var st = cfg.streaming
	var data = rehearsal.data.sim
	var player = Vector2(w.spawn[0],w.spawn[1])
	var near = {}
	for tick in skip*10:
		if tick%5==0:
			near.clear()
			for id in data.actors:
				var a = data.actors[id]
				if a.zone!=w.start: continue
				if st.enabled and (absi(floori(a.pos[0]/float(st.size))-floori(player.x/st.size))>st.radius or absi(floori(a.pos[1]/float(st.size))-floori(player.y/st.size))>st.radius): continue
				near[id]=true
		timeline.tick(0.1,near,player,w.get("spawn_elevation"))
	seconds_shown+=skip
	var pose = w.duplicate()
	pose.actors=w.actors.duplicate(true)
	for id in pose.actors:
		pose.actors[id].pos=data.actors[id].pos
		pose.actors[id].zone=data.actors[id].zone
		if data.actors[id].has("elevation"):pose.actors[id].elevation=data.actors[id].elevation
	stage.render(pose,zone,focus,data.minute)
	_text("\n"+Settings.time_text(data.minute)+"     Day "+str(1+floori(data.minute/1440.0)),TEXT,22)
	_text("%d s elapsed   /   %s min per second"%[seconds_shown,str(cfg.rate)],AMBER,13,2)
	_link("Advance 5 seconds","skip:5")
	_link("Advance 30 seconds","skip:30")
	_link("Reset preview","time")
	_text("\nACTORS   /   "+str(data.actors.size()),MINT,12)
	var count = 0
	for id in data.actors:
		var a = data.actors[id]
		_link(w.actors[id].name+"   ·   "+a.activity,{"table":"actors","id":id})
		_text("%s   (%0.1f, %0.1f)"%[w.zones[a.zone].name,a.pos[0],a.pos[1]]+("   ·   %.1f m"%a.elevation if a.has("elevation") else ""),SOFT,13)
		count+=1
		if count==16 and count<data.actors.size():
			_text("And %d more"%[data.actors.size()-count],SOFT,13)
			break
	if cfg.factions:
		_text("\nSTANDINGS",MINT,12)
		for id in w.factions.keys().slice(0,16):
			_text("%s   %+d"%[w.factions[id].name,rehearsal.data.rep.get(id,0)])
	_text("\nWORLD",MINT,12)
	_text("Navigation "+("on" if cfg.navigation else "off")+"   /   Daylight "+("on" if cfg.daylight else "off"))
	if st.enabled:
		_text("%d m cells   /   %d active rings\n%d prefetch rings   /   %d models per frame"%[st.size,st.radius,st.prefetch,st.budget],TEXT,13)
	if timeline.stats().blocked: _text("Blocked route attempts   "+str(timeline.stats().blocked),AMBER,13)
	_text("\nPreview starts at spawn. Actors move in 0.1 s steps. Use Play to test interactions, collisions and cell loading.",SOFT,13)

func _short_value(value:Variant)->String:
	if value is Dictionary:
		if value.get("profile")=="glb":
			value=value.duplicate()
			value.erase("data")
		elif value.get("profile")=="atelier":
			value=Production.public_record({"mesh":value}).mesh
		else: value=Production.public_record(value)
	return JSON.stringify(value)

func _performance(ref:Dictionary):
	if busy or lineup or performance or plan_board or checks_board or atelier_board or travel_board or level_board or component_board or continuity_board or free_board or request_context:return
	if ref.has("error"):
		_failure(ref.error)
		return
	var rows=PerformanceReview.candidates(_world())
	var start=0
	if ref:
		var field="who" if ref.get("table")=="actors" else "id"
		start=rows.find_custom(func(r):return r[field]==ref.get("id",""))
	if not rows or start==-1:
		_failure("Choose a dialogue line with a rigged actor. Try Project → Voice study.")
		return
	preview_voice.stop_line()
	performance=PerformanceReview.new()
	add_child(performance)
	performance.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	performance.open(self,_world(),rows,start)

func _free_make(dir_path:String=""):
	if busy or free_board: return
	preview_voice.stop_line()
	free_board = FreeBoard.new()
	add_child(free_board)
	free_board.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	free_board.open(self, dir_path)

func _compare(options:Dictionary):
	if lineup or busy or performance or plan_board or checks_board or atelier_board or travel_board or level_board or component_board or continuity_board: return
	if options.has("error"):
		_failure(options.error)
		return
	preview_voice.stop_line()
	lineup=Lineup.new()
	add_child(lineup)
	lineup.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	lineup.open(self,_world(),options.ids,options.view)

func _geometry():
	if busy or request_context:return
	_open_right("GEOMETRY BUDGETS")
	_link("Back to assets","production")
	var w=Graph.Playable.world(_world())
	var counts=Geometry.report(w)
	_text("\n%d triangles"%counts.total,TEXT,21)
	_text("Highest-LOD models in each zone. Includes roofs and accessories; excludes terrain, effects, and shadows.",SOFT,13,2)
	var zones=w.zones.keys()
	zones.erase(zone)
	zones.push_front(zone)
	for key in zones.slice(0,48):
		var loc=w.zones[key]
		var used=counts.zones[key]
		_link(loc.name,{"table":"zones","id":key})
		if loc.has("triangle_limit"):
			var limit=int(loc.triangle_limit)
			_text("%d / %d     ·     %d free"%[used,limit,limit-used],AMBER if used>=0.9*limit else TEXT,14,2)
		else:
			_text("%d    ·    No limit"%used,TEXT,14,2)
	if zones.size()>48:_text("Select another zone to bring it to the top.",SOFT)
	_text("LARGEST MODELS",AMBER,12)
	var paths=counts.objects.keys()
	paths.sort_custom(func(a,b):return counts.objects[a]>counts.objects[b] if counts.objects[a]!=counts.objects[b] else a<b)
	for path in paths.slice(0,10):
		var t=path.get_slice(".",0)
		var id=path.get_slice(".",1)
		_link("%d   /   %s"%[counts.objects[path],w[t][id].name],{"table":t,"id":id})
	_text("\nTry \"Set the triangle budget for zones."+zone+" to 50000.\"",SOFT)

func _textures(offset:=0):
	if busy or request_context or _world().is_empty(): return
	_open_right("TEXTURE ATLAS")
	texture_meter.display(self,_world(),offset)

func _production():
	if busy or request_context: return
	_open_right("ASSETS AND BUILDS")
	var w=Graph.Playable.world(_world())
	_link("Back to changes" if pending else "Back to details","changes" if pending else "details")
	var count=0
	var triangles=0
	var voiced=0
	var cast=0
	var finishes={}
	var records=[]
	for id in w.props:
		var prop=w.props[id]
		if prop.has("mesh"):
			triangles+=Forge.triangles(prop.mesh)
			count+=1
		if prop.has("finish"): finishes[JSON.stringify(prop.finish)]=true
		if prop.has("mesh") or prop.has("finish"): records.append(["props",id])
	for id in w.actors:
		var actor=w.actors[id]
		if actor.has("rig"): cast+=1
		if actor.has("rig") or actor.has("voice"): records.append(["actors",id])
	for id in w.dialogue:
		if not Speech.describe(w,id).is_empty(): voiced+=1
	_text("\n"+w.title,TEXT,20)
	_text("%d custom meshes   /   %d triangles\n%d finishes   /   %d rigs\n%d voiced lines"%[count,triangles,finishes.size(),cast,voiced],SOFT,14,2)
	_link("Inspect geometry budgets","geometry")
	_link("Inspect texture atlas","texture_atlas")
	if voiced:
		_link("Review performance","performance")
		_link("Prepare voices","bake")
	if w.has("builds"):
		_text("\nPLAYER BUILDS",AMBER,12)
		_text("%d points   /   %d XP per level"%[w.builds.budget,w.builds.step],SOFT)
		for id in Builds.ids(w):
			_text(w.builds.profiles[id].name,TEXT,16)
			_text(Builds.describe(w,id),SOFT,13)
		if not Builds.enabled(w): _text("Enable progression to use builds.",AMBER,13)
	if records:
		_text("\nSELECT A MODEL",AMBER,12)
		for row in records.slice(0,48):
			var o=w[row[0]][row[1]]
			var tags=[]
			for field in ["mesh","finish","rig","voice"]:
				if o.has(field): tags.append(field)
			_link(o.name+"    /    "+", ".join(tags),{"table":row[0],"id":row[1]})
		if records.size()>48: _text("Search the world browser for more models.",SOFT,13)
	_text("\nEdit prompts",TEXT,16)
	_text("Select an object and try \"Shape it into a fluted vase\" or \"Finish it with weathered copper\". Select a character and try \"Rig it as a tall traveler\".",SOFT,13,2)
	_text("Counts custom props. Open Geometry budgets for all models. Export bakes streamed textures and used voice clips.",SOFT,12)

func _asset_details(t:String,id:String,obj:Dictionary,w:Dictionary):
	var shown=obj
	if t=="enemies":
		shown=obj.duplicate(true)
		Graph.Playable.enemy_art(w,shown)
	if shown.has("mesh"):
		var spec=shown.mesh
		_text("\n"+spec.profile.to_upper()+"   /   "+str(Forge.triangles(spec))+" TRIS",MINT,12)
		var dims=Forge.size_of(spec)*float(shown.get("scale",1))
		_text("%.2f × %.2f × %.2f m"%[dims.x,dims.y,dims.z],TEXT,14)
		if spec.profile=="atelier":
			_text(Forge.Atelier.title(spec)+"   /   "+spec.palette.capitalize(),TEXT,14)
			_text("Seed %d%s"%[int(spec.seed),"    ·    Locked" if spec.get("locked",false) else ""],SOFT,13)
			if spec.get("collection",""):_text("%s    /    #%d"%[spec.collection,int(spec.get("slot",0))],SOFT,13)
			if spec.kind=="assembly":
				if t=="props": _link("Inspect %d named parts"%spec.design.parts.size(),"part_workshop")
				else: _text("%d named parts"%spec.design.parts.size(),SOFT,13)
			_text("%d material rules    /    %s collision"%[spec.get("surfaces",{}).size(),spec.get("collision",{}).get("mode","box")],SOFT,13)
			if t=="props":
				_link("Inspect surfaces and collision","surface_view")
				_link("Inspect asset library","asset_library")
		elif spec.profile=="glb":
			_text(spec.credit,AMBER,13)
			_text("SHA-256  "+spec.source_sha256.left(16)+"…",SOFT,12)
		elif spec.profile=="scene":
			_text("Made in Godot   ·   "+spec.source,TEXT,13)
			_text("SHA-256  "+spec.sha256.left(16)+"…",SOFT,12)
			var sha=FileAccess.get_sha256(spec.source) if FileAccess.file_exists(spec.source) else ""
			if sha=="": _text("The source scene is gone. The approved copy stays in the game.",AMBER,13)
			elif sha!=spec.sha256 and sha!=SceneSync.seen.get(spec.source): _text("The source has edits that are not in the game yet. Grove takes them when you switch to Grove or 3D, save or run.",AMBER,13)
			elif sha!=spec.sha256: _text("This approved version stays in the game. Grove takes the source's next edit when you switch to Grove or 3D, save or run.",AMBER,13)
		else: _text("%d sides    %d flutes    %s° twist"%[spec.sides,spec.flutes,str(spec.twist)],SOFT,13)
	if shown.has("finish"):
		var spec=shown.finish
		if t=="props" and w.has("textures"): _link("Inspect texture atlas","texture_atlas")
		var maps=Finish.maps(spec)
		_text("\n"+spec.pattern.to_upper()+"   /   "+str(maps.albedo.get_width())+" PX",MINT,12)
		var sz=clampi(int(info.size.x/5.6),26,52)
		for channel in ["albedo","normal","roughness","metallic","ao"]:
			info.add_image(maps[channel],sz,sz,Color.WHITE,INLINE_ALIGNMENT_CENTER,Rect2(),null,false,channel.capitalize())
			info.add_text(" ")
		_text("\nColor · Normal · Roughness · Metal · AO",SOFT,12)
		_text("%s    %s×    %s°"%[spec.get("mapping","uv").to_upper(),str(spec.get("tiles",1)),str(spec.get("rotation",0))],TEXT,13)
		if spec.has("when"): _text("If %s is %s   →   %s"%[spec.when.flag,str(spec.when.value),spec.when.finish.pattern],AMBER,13)
	if not pending and _can_attach_scene(t,obj):
		if t=="props": _link("Import GLB on selection...","import")
		_link("Use Godot scene on selection...","scene")
	if shown.has("rig"):
		var rig=shown.rig
		_text("\nRIG   /   "+rig.get("style","traveler").to_upper(),MINT,12)
		_text(rig.get("body","regular").capitalize()+"   ·   "+rig.get("gait","steady")+" gait",TEXT,13)
		_text("%d tris   ·   %s detail"%[Geometry.triangles(t,shown,w),rig.get("detail","full")],SOFT,13)
		_text("Width %d%%   ·   Legs %d%%"%[roundi(100*rig.get("width",1)),roundi(100*rig.get("leg_ratio",1))],SOFT,13)
		if rig.has("accessory"): _text(rig.accessory.item.capitalize()+"   ·   "+rig.accessory.socket,SOFT,13)
		if rig.has("motion"):
			var motion=rig.motion
			_text("%s   ·   %s×   ·   %d%%"%[motion.clip.capitalize(),str(motion.speed),roundi(motion.amount*100)],AMBER,14)
			_text("Source   %s   /   %.2f m"%[motion.source.body,motion.source.height],SOFT,13)
		_link("Review motion","lineup")
		_link("Inspect geometry budgets","geometry")
		for clip in ["Walk","Talk","Guard","Idle"]:
			info.push_meta("clip:"+clip)
			_text(clip+"    ",MINT,14,0)
			info.pop()
		_text("")
	if shown.has("expression") and shown.expression.has("mood"):
		_text("EXPRESSION   /   %s   %d%%"%[shown.expression.mood.to_upper(),roundi(100*shown.expression.get("intensity",1))],AMBER,13)
	if (t=="dialogue" and w.actors.get(obj.get("speaker",""),{}).has("rig")) or (t=="actors" and obj.has("rig") and obj.get("dialogue","")):
		_link("Review performance","voice_review")
	if obj.has("voice"):
		_text("VOICE   /   "+obj.voice.profile.to_upper(),AMBER,12)
		_text("Speed %s×    Pitch %s×"%[str(obj.voice.get("speed",1)),str(obj.voice.get("pitch",1))],TEXT,13)
		for line in w.dialogue:
			if w.dialogue[line].get("speaker")==id: _link("▶   "+w.dialogue[line].text.left(36),"listen:"+line)
	if t=="dialogue" and not Speech.describe(w,id).is_empty(): _link("▶   Play line","listen:"+id)
	for key in ["tactics","weapon"]:
		if obj.has(key):
			_text("\n"+key.to_upper(),MINT,12)
			for field in obj[key]: _text(field.capitalize()+"   "+str(obj[key][field]),TEXT,13)

func _prepare_voice():
	if busy or request_context: return
	preview_voice.stop_line()
	var report=Bake.prepare(_world())
	if "error" in report:
		_notify(report.error,AMBER)
		return
	var status="%d voiced lines   ·   %d prepared   ·   %d cached   ·   %d aligned"%[report.lines,report.created,report.cached,report.aligned]
	if report.unaligned:
		_notify(status+"   ·   %d volume only   ·   "%report.unaligned+report.alignment_error,AMBER)
	else:_notify(status,MINT)

func _audition(line:String):
	if busy or request_context: return
	var w=_world()
	var data=Speech.describe(w,line)
	if data.is_empty(): return
	_select("actors",data.speaker)
	stage.frame_selected()
	var one={"actors":{data.speaker:w.actors[data.speaker]},"dialogue":{line:w.dialogue[line]}}
	var result=Bake.prepare(one)
	if result.has("error"):
		_notify(result.error,AMBER)
		return
	if preview_voice.play_line(w,line): _notify(data.text,MINT)
	else: _notify("Recording unavailable. Choose Prepare voices.",AMBER)

func _choose_glb():
	if pending or busy or request_context: return
	if focus.get("table")!="props" or db.world.props[focus.id].kind in ["portal","pickup","bridge"]:
		_notify("Select a solid prop first. Use + Object to create one.",AMBER)
		return
	var d=FileDialog.new()
	d.access=FileDialog.ACCESS_FILESYSTEM
	d.filters=PackedStringArray(["*.glb ; Static GLB 2.0 mesh"])
	d.file_mode=FileDialog.FILE_MODE_OPEN_FILE
	d.title="Replace mesh on "+db.world.props[focus.id].name
	add_child(d)
	d.file_selected.connect(_credit_glb.bind(focus.id,db.revision))
	d.visibility_changed.connect(func():
		if not d.visible: d.queue_free())
	d.popup_centered_ratio(0.8)

func _can_attach_scene(table:String,obj:Dictionary)->bool:
	return table in Forge.SceneArt.TABLES and obj.get("kind") not in ["portal","pickup","bridge","building","level"]

func _choose_scene():
	if pending or busy or request_context: return
	var table=focus.get("table","")
	var obj=db.world.get(table,{}).get(focus.get("id",""),{})
	if not _can_attach_scene(table,obj):
		_notify("Select a solid prop or enemy first. Use + Object to create a prop.",AMBER)
		return
	var d=FileDialog.new()
	d.access=FileDialog.ACCESS_RESOURCES
	d.filters=PackedStringArray(["*.tscn ; Godot scene"])
	d.file_mode=FileDialog.FILE_MODE_OPEN_FILE
	d.title="Show a Godot scene on "+obj.name
	add_child(d)
	d.file_selected.connect(_attach_scene.bind(table,focus.id,db.revision))
	d.visibility_changed.connect(func():
		if not d.visible: d.queue_free())
	d.popup_centered_ratio(0.8)

func _attach_scene(path:String,table:String,id:String,rev:String):
	if pending or busy or request_context or rev!=db.revision or id!=focus.get("id") or focus.get("table")!=table:
		_notify("Selection changed. Select the target prop or enemy and try again.",AMBER)
		return
	var result=Imported.read_scene(path)
	if result.has("error"):
		_failure(result.error)
		return
	_propose({"ops":[{"op":"patch","table":table,"id":id,"value":{"mesh":result.mesh}}]})
	if pending: stage.frame_selected()

func _credit_glb(path:String,id:String,rev:String):
	var confirm=ConfirmationDialog.new()
	confirm.title="Mesh attribution"
	confirm.ok_button_text="Preview"
	var box=VBoxContainer.new()
	confirm.add_child(box)
	_label(box,path.get_file().left(45),TEXT,16)
	_label(box,"Creator and license credit for this mesh.",SOFT,13)
	var credit=LineEdit.new()
	credit.max_length=240
	credit.placeholder_text="e.g. Studio North, original work"
	box.add_child(credit)
	add_child(confirm)
	confirm.confirmed.connect(func(): _import_glb(path,credit.text,id,rev))
	confirm.visibility_changed.connect(func():
		if not confirm.visible: confirm.queue_free())
	confirm.popup_centered(Vector2i(506,164))
	credit.grab_focus()

func _import_glb(path:String,credit:String,id:String,rev:String):
	if pending or busy or request_context or rev!=db.revision or id!=focus.get("id") or focus.get("table")!="props":
		_notify("Selection changed. Select the target prop and import again.",AMBER)
		return
	var result=Imported.read_glb(path,credit)
	if result.has("error"):
		_failure(result.error)
		return
	var fields={"mesh":result.mesh}
	if path=="res://examples/assets/Armillary.glb": fields.color="#ffffff"
	_propose({"ops":[{"op":"patch","table":"props","id":id,"value":fields}]})
	if pending: stage.frame_selected()

func _frame_focus():
	if page_map.visible: _toggle_pages()
	stage.frame_selected()

func _reset_camera():
	if page_map.visible: _toggle_pages()
	if stage.limited: _select("zones",zone)
	stage.home()

func _toggle_pages():
	if page_map.visible:
		if pending: _review()
		else: _inspect()
	elif not busy and not request_context: _pages()

func _page_size(n:int)->String:
	return "%.2f MiB"%(n/1048576.0) if n>=1048576 else "%.1f KiB"%(n/1024.0)

func _pages():
	var w=_world()
	_open_right("WORLD PARTITIONS   /   "+("PREVIEW" if pending else "SAVED"))
	_link("Review changes" if pending else "Back to details","changes" if pending else "details")
	if w.has("partition"):
		var cfg=Parts.config(w)
		if not _layout_info: _layout_info=Parts.preview(w)
		if _layout_info.has("error"):
			_text(_layout_info.error,RED,14)
			return
		var total=0
		var active=0
		var records=0
		var cells={}
		var largest=0
		for part in _layout_info.payloads:
			total+=int(part.bytes)
			largest=maxi(largest,int(part.bytes))
			if part.zone==zone:
				active+=1
				records+=int(part.count)
				cells[Vector2i(part.x,part.z)]=true
		_text("\n"+str(w.zones.get(zone,{}).get("name",zone)),TEXT,20)
		_text("%d occupied cells   ·   %d pages\n%d objects   ·   %d m cells"%[cells.size(),active,records,cfg.size],MINT,14,2)
		_text("Select a cell on the map to see its objects.",SOFT,13,2)
		_text("ENTIRE WORLD",MINT,12)
		_text("%d zones   ·   %d object pages"%[w.zones.size(),_layout_info.payloads.size()],TEXT,14)
		_text("Object data    "+_page_size(total)+"\nShared data and index    "+_page_size(_layout_info.total-total),SOFT,13,2)
		_text("RUNTIME CACHE",MINT,12)
		_text("%d pages   ·   %d prefetch rings"%[cfg.cache,cfg.prefetch],TEXT,14)
		_text("Page target    %d KiB\nLargest object page    %s"%[cfg.page_kib,_page_size(largest)],SOFT,13)
		var stream=Settings.resolve(w).streaming
		_text(("Models stream in %d m cells around your selection."%stream.size if stream.enabled else "All models in this zone load at once. Turn on streaming to load nearby cells."),AMBER,13,2)
		_text("Live monitor  "+("On" if cfg.get("monitor",false) else "Off"),TEXT,13)
		_text("The index and loaded objects use memory outside this cache.",SOFT,13)
		page_map.display(w,zone,_layout_info.payloads,focus)
	else:
		_text("\nSingle file",TEXT,20)
		_text("Turn on partitioning to split objects into pages that load as the player moves.",SOFT,14,2)
	_text("\nCOMMANDS",MINT,12)
	_text("Enable world partitioning.\nSet partition size to 16 meters.\nCache 8 world pages.\nPrefetch 1 partition ring.\nSet the page budget to 256 KiB.\nShow partition stats.",TEXT,13,2)
	if not pending:
		_link("Open focused editor","focused")

func _pick_page(cell:Vector2i):
	if busy or request_context:return
	var w=_world()
	var edge=int(Parts.config(w).size)
	var ids=[]
	for id in w.props:
		var obj=w.props[id]
		if obj.zone==zone and Parts.cell_of(obj,edge)==cell:ids.append(id)
	if not ids:return
	ids.sort()
	var row=page_map.cells[cell]
	_select("props",ids[0])
	var pos=w.props[ids[0]].pos
	stage.frame_near(Vector2(pos[0],pos[1]),minf(28.0,edge*1.15))
	_open_right("PARTITION   /   "+str(cell))
	_link("Back to world map","pages")
	if pending:_link("Review changes","changes")
	_text("\n"+str(w.zones.get(zone,{}).get("name",zone)),TEXT,20)
	_text("%d objects   ·   %d pages   ·   %s"%[ids.size(),row.pages,_page_size(row.bytes)],MINT,14)
	_text("X   %d to %d m    Z   %d to %d m"%[edge*cell.x,edge*(cell.x+1),edge*cell.y,edge*(cell.y+1)],SOFT,13,2)
	_text("Select an object to frame and edit it.",SOFT,13,2)
	for i in mini(ids.size(),80):
		var obj=w.props[ids[i]]
		_link(obj.name+"    /    "+obj.kind,{"table":"props","id":ids[i]})
	if ids.size()>80:_text("Search the world browser for the remaining objects.",SOFT,13)
	
func _has_sites(w):
	return w.zones.values().any(func(area): return area.has("terrain")) or w.props.values().any(func(p): return p.has("building") or p.has("lod"))

func _sites():
	var w=Graph.Playable.world(_world())
	_open_right("TERRAIN & BUILDINGS   /   "+("PREVIEW" if pending else "SAVED"))
	_link("Review changes" if pending else "Back to details","changes" if pending else "details")
	var area=w.zones[zone]
	_text("\n"+area.name,TEXT,20)
	var extent=Settings.extent(w)
	var land=area.get("terrain",{})
	if land:
		_text("%s   ·   %d° walking limit   ·   %s m grid"%[land.biome.capitalize(),land.get("slope",40),Terrain.spacing(area,extent)],AMBER,14)
	else:
		_text("Flat ground   ·   No terrain edits",SOFT,13)
	for id in w.props:
		var p=w.props[id]
		if p.zone!=zone or not p.has("building"): continue
		var spec=Architecture.DEFAULTS.duplicate()
		spec.merge(p.building,true)
		_link("\n"+spec.style.to_upper()+"    /    "+p.name,{"table":"props","id":id})
		var elevation=Terrain.height(area,Vector2(p.pos[0],p.pos[1]),extent)
		_text("%s × %s m   ·   %s m high   ·   base %s m"%[spec.width,spec.depth,spec.height,elevation],TEXT,14)
		_text("%s m doorways   ·   %s\nPartition %s   ·   Occlusion %s"%[spec.door_width,", ".join(spec.doors),spec.partition,"on" if spec.occlusion else "off"],SOFT,13)
		if spec.roof: _text("Roof hidden in editor. Play to go inside.",SOFT,12)
	for id in w.props:
		var p=w.props[id]
		if p.zone!=zone or not p.has("lod"): continue
		_link("\nMESH DETAIL    /    "+p.name,{"table":"props","id":id})
		_text("%d  →  %d  →  %d triangles"%LOD.budget(p),TEXT,14)
		_text("Switch at %s m and %s m"%[p.lod.near,p.lod.far],SOFT,13)
	if land.get("features",[]): _text("\nLANDFORMS & PAINT",MINT,12)
	for feature in land.get("features",[]):
		var pos=Vector2(feature.pos[0],feature.pos[1])
		var kind=feature.get("biome",feature.kind)
		_text("%s   /   %s    %s"%[str(feature.get("id","")).capitalize(),kind.capitalize(),pos],TEXT,14)
		_text("Radius %s m   ·   ground %.2f m"%[feature.radius,Terrain.height(area,pos,extent)],SOFT,13)
	_text("\nCOMMANDS",MINT,12)
	_text("Set the biome of %s to heath.\nRaise a hill named Crown in %s at (0, -8) by 3 meters with radius 24.\nFlatten a pad named Court in %s at (0, -8) to 3 meters with radius 9.\nBuild a gallery named Loft at (0, -8)."%[area.name,area.name,area.name],TEXT,13,2)

func _has_rules(w):
	return w.has("exchange") or w.has("diplomacy") or w.actors.values().any(func(a): return a.has("mind")) or w.get("goals",{}).values().any(func(g): return g.has("timer"))

func _rules():
	var w = Graph.Playable.world(_world())
	_open_right("WORLD RULES   /   "+("PREVIEW" if pending else "SAVED"))
	_link("Review changes" if pending else "Back to details","changes" if pending else "details")
	_text("\n"+w.title,TEXT,20)
	_text("Pick a rule to inspect.",SOFT,13,2)
	if not _has_rules(w):
		_text("No rules yet. Add a character or goal, then enter a command.",TEXT,14,2)
	for id in w.get("goals",{}):
		var goal = w.goals[id]
		if not goal.has("timer"): continue
		_link("DEADLINE    /    "+goal.name,{"table":"goals","id":id})
		_text("%s seconds of play time" % String.num(goal.timer.seconds,3).trim_suffix(".0"),TEXT,16)
		var controls = PackedStringArray()
		for key in ["start","pause","resume","fail","restart"]:
			if goal.timer.has(key): controls.append("%s at %s" % [key.capitalize(), w.props[goal.timer[key]].name])
		if controls: _text("   ·   ".join(controls),SOFT,13,2)
	for id in w.actors:
		var actor = w.actors[id]
		if not actor.has("mind"): continue
		_link("MEMORY    /    "+actor.name,{"table":"actors","id":id})
		var mind = actor.mind
		for event in mind.get("witnesses",{}).values():
			var tbl = preload("res://runtime/goals.gd").TARGETS[event.on]
			_text("%s %s    ·    %+d trust" % [event.on.capitalize(),w.get(tbl,{}).get(event.target,{}).get("name",event.target),event.get("change",0)],TEXT,15)
		if mind.has("bond"): _text("Trust ≥ %s activates %s" % [mind.bond.minimum,mind.bond.flag],SOFT,13)
		for task in mind.get("goals",{}).values():
			_text("Priority %d   ·   %s" % [task.priority,task.activity],SOFT,13)
		_text("",SOFT,10)
	var economy = w.get("exchange",{})
	for key in economy.get("stations",{}):
		var station = economy.stations[key]
		var parts = key.split(".")
		_link("STATION    /    "+w[parts[0]][parts[1]].name,{"table":parts[0],"id":parts[1]})
		for item in station.get("offers",{}):
			var offer = station.offers[item]
			_text("%s × %d    ·    %d %s each" % [w.items[item].name,offer.stock,offer.price,w.items[economy.currency].name],TEXT,15)
		for item in station.get("recipes",{}):
			var recipe = station.recipes[item]
			var cost = PackedStringArray()
			for part in recipe.ingredients: cost.append("%d %s" % [recipe.ingredients[part],w.items[part].name])
			_text("%s   →   %d %s" % [" + ".join(cost),recipe.count,w.items[item].name],TEXT,15)
		_text("",SOFT,10)
	var relations = w.get("diplomacy",{})
	for id in relations.get("pacts",{}):
		var pact = relations.pacts[id]
		_text("RELATIONS    /    "+id.capitalize(),MINT,13)
		_text("%s   ↔   %s" % [w.factions[pact.a].name,w.factions[pact.b].name],TEXT,15)
		_text("Alliance ≥ %d each    ·    Conflict gap ≥ %d"%[pact.alliance,pact.conflict],SOFT,13,2)
	_link("Check routes and rewards","audit")
	_text("\nCOMMANDS",MINT,12)
	_text("Give Bloom a deadline of 30 seconds.\nSet Iris's witness radius to 8 meters.\nSet the inventory cap of Prism to 2.",SOFT,13)

func _campaign():
	var w=Graph.Playable.world(_world())
	_open_right("CAMPAIGN   /   "+("PREVIEW" if pending else "SAVED"))
	_link("Review changes" if pending else "Back to details","changes" if pending else "details")
	_text("\n"+w.title,TEXT,20)
	_text("%d regions    ·    %d objectives    ·    %d conversations"%[w.zones.size(),w.get("goals",{}).size(),w.dialogue.size()],SOFT,13,2)
	_text("REVIEW",MINT,12)
	_link("Inspect world rules","rules")
	_link("Audit campaign","audit")
	_link("Look for dead ends","deadlocks")
	_link("Check repeat rewards","rewards")
	_link("Trace dependencies","dependencies")
	_text("\nWORLD FACTS",MINT,12)
	_link("Inspect facts  /  "+str(w.get("lore",{}).get("facts",{}).size()),"facts")
	_text("Try \"Find facts about the harbor\".",SOFT,13,2)
	_text("DIALOGUE",MINT,12)
	var variants=0
	for line in w.dialogue.values(): variants+=line.get("variants",[]).size()
	_text("Default   "+Locales.current(w)+"    ·    "+str(variants)+" alternate lines",TEXT,15)
	_text("Languages    "+", ".join(Locales.available(w)),SOFT,13,2)
	_text("SAVE POLICY",MINT,12)
	var c=Saves.config(w)
	_text("Slots   "+(", ".join(c.slots) if c.slots else "Quick save only"),TEXT,14)
	_text("%d automatic slots   ·   %s   ·   %s"%[c.autosaves,("%d s"%c.interval if c.interval else "No timer"),"On travel" if c.travel else "Travel off"],SOFT,13,2)
	_text("Try \"Name save slot 1 Dawn\" and \"Autosave every 3 minutes\" on separate lines.",SOFT,13,2)

func _facts(query:String="",branch:String="",day:int=-1):
	var w=Graph.Playable.world(_world())
	_open_right("WORLD FACTS")
	_link("Campaign tools","campaign")
	var hits=Lore.search(w,query,32,branch,day)
	_text("\n"+(query if query else "Timeline"),TEXT,19)
	_text("%s   ·   %s   ·   Up to 32 matches"%[branch if branch else "All branches","Day %d"%day if day>=0 else "All days"],SOFT,12,2)
	if not hits:
		_text("No matching facts. Add a sign, then record a fact:",SOFT,14)
		_text('Record fact home: Main\'s name is "Bay" from props.log.text',TEXT,14,2)
	for problem in Lore.warnings(w): _text(problem,AMBER,13,2)
	for hit in hits:
		_text(hit.id.to_upper()+"   /   "+hit.branch,MINT,12)
		_text("%s   ·   %s   ·   %s"%[hit.name,hit.field,hit.value],TEXT,15)
		_text("Day %s – %s"%[hit.from_day,"ongoing" if hit.to_day==Lore.END_DAY else str(hit.to_day)],SOFT,12)
		if query and hit.get("match",""): _text(hit.match,SOFT,12)
		if hit.get("stale",false): _text("Source changed since this fact was recorded",AMBER,13)
		if hit.exception: _text(hit.exception,AMBER,13)
		for path in [hit.source]+hit.targets:
			var keys=path.split(".")
			_link(("Source   " if path==hit.source else "Used in   ")+path,{"table":keys[0],"id":keys[1]})
		_text("",SOFT,12)

func _audit(request:String="Audit campaign"):
	audit_report=Audit.run(_world(),request)
	_open_right("CAMPAIGN AUDIT")
	_link("Campaign tools","campaign")
	if pending: _link("Review changes","changes")
	if audit_report.has("error"):
		_text(audit_report.error,RED,14)
		return
	_text("\n"+audit_report.lines[0],TEXT,17,2)
	if audit_report.truncated: _text("Incomplete   ·   "+", ".join(audit_report.limits),AMBER,14,2)
	_text("Test findings in Play. Route checks ignore physics and time.",SOFT,13,2)
	if audit_report.findings:
		_text("FINDINGS",AMBER,12)
		for i in audit_report.findings.size():
			var f=audit_report.findings[i]
			_link(f.kind.capitalize()+"   /   "+f.target,"evidence:"+str(i))
			_text(f.message,SOFT,13,2)
		if audit_report.findings_clipped: _text("Some findings omitted. Narrow the audit.",AMBER,13)
	elif not audit_report.truncated:
		_text("No issues found.",MINT,14,2)
	for key in audit_report.targets.keys().slice(0,80):
		var t=audit_report.targets[key]
		_text(key+"    ·    "+t.status,TEXT,14)
		if t.steps: _text(" → ".join(t.steps).left(700),SOFT,12,2)
	if audit_report.scope=="dependencies":
		for item in audit_report.dependencies.needs.keys().slice(0,80):
			_text(item,TEXT,14)
			_text("Needs   "+", ".join(audit_report.dependencies.needs[item]),SOFT,13,2)

func _evidence(i:int):
	if i<0 or i>=audit_report.get("findings",[]).size(): return
	var f=audit_report.findings[i]
	_open_right("AUDIT   /   "+f.kind.to_upper())
	_link("Campaign tools","campaign")
	_text("\n"+f.target,TEXT,17)
	_text(f.message,AMBER,14,2)
	if f.replayed:
		_text("REPLAYED FROM SPAWN",MINT,12)
		for n in f.steps.size(): _text("%02d   %s"%[n+1,f.steps[n]],TEXT,13)
	else: _text("Review these dependencies in the editor. No replay attached.",SOFT,13)


func _request_focus():
	if busy or pending or request_context or focused:return
	if _guard_waiting_jobs("switching to Focused editor"): return
	if db.failure:
		_failure(db.failure)
		return
	if not db.world.has("partition"):
		_propose(English.plan("Enable world partitioning.",db.world,{}))
		enter_after_apply=not pending.is_empty()
		if enter_after_apply:_notify("Click Apply to turn on partitioning and open Focused editor.",AMBER)
		return
	_enter_focus()

func _release_full():
	preview_voice.stop_line()
	stage.reset_scene()
	page_map.hide()
	tree.clear()
	row_index.clear()
	info.clear()
	graph=Graph.new()
	index_world={}
	_layout_info={}
	rehearsal=null
	timeline=null
	audit_report={}
	db=Store.new(db.path)
	focus={}
	input.clear()
	zone=""

func _enter_focus(source:String="")->bool:
	if focused or pending or busy or request_context:return false
	if _guard_waiting_jobs("opening another project" if not source.is_empty() else "switching to Focused editor"): return false
	var candidate=FocusDesk.new()
	candidate.host=self
	var err=candidate.session.open(source if source else db.path,FocusDesk.preferences(db.path))
	if err:
		candidate.dispose_unattached()
		if db.world:_failure(err)
		return false
	candidate.source=source
	candidate.destination_revision=db.revision
	if not source:
		var target=candidate.session.store
		if db.revision==target.revision:
			# Carry only contiguous manifest history. A flat-world snapshot
			# would keep the entire design alive in the focused editor.
			for pair in [[db.history,target.history],[db.future,target.future]]:
				for i in range(pair[0].size()-1,-1,-1):
					if not pair[0][i] is String:break
					pair[1].push_front(pair[0][i])
		_release_full()
	full_screen.hide()
	focused=candidate
	add_child(candidate)
	if not source:FocusDesk.save_options(db.path,focused.session.options,"focused")
	return true

func _exit_focus(cancelled:bool):
	if not focused:return
	var old=focused
	if not cancelled:
		var loaded=Store.new(db.path)
		var err=loaded.open()
		if err:
			old._fail(err)
			return
		if loaded.revision==old.session.store.revision:
			loaded.history=old.session.store.history.duplicate()
			loaded.future=old.session.store.future.duplicate()
		db=loaded
		FocusDesk.save_options(db.path,old.session.options,"full")
		zone=old.session.zone if db.world.zones.has(old.session.zone) else db.world.start
		var sel=FocusDesk.Plan.split_ref(old.session.selected)
		focus={"table":sel.table,"id":sel.id} if sel.get("id","") and db.world.get(sel.table,{}).has(sel.id) else {}
	focused=null
	old.hide()
	old.queue_free()
	full_screen.show()
	if not cancelled:
		filter.clear()
		input.clear()
		_refresh(true)
		if focus:stage.frame_selected()
		_notify("Full editor",MINT)
	_layout()

