@tool
extends Control
## View only the current page. Each thumbnail redraws once per asset change.
const Atelier = preload("res://runtime/atelier.gd")
const Art = preload("res://runtime/art.gd")
const PAGE=6
const STARTERS=[
	["radios",40,"lagoon","Echo"],["cabinets",12,"ember","Linden"],["plants",9,"orchid","Lotus"],
	["cabinets",14,"dune","Amber"],["plants",11,"forest","Canopy"],["radios",42,"glacier","Trace"]
]
const NOUN={"radios":"radio","cabinets":"cabinet","plants":"potted plant"}
const PALETTES=["lagoon","ember","dune","orchid","glacier","forest"]
const BANDS=["Near","Mid","Far"]
var host
var previous
var catalog
var workshop
var location
var title_bar
var new_button
var coat_button
var coat_page
var parts_button
var part_list
var part_info
var part_summary
var part_action
var part_text
var part_send
var highlight
var sample_menu
var part_guide
var command_base=""
var current_part={}
var sample_id=""
var previous_notice=""
var source={}
var rows=[]
var matches=[]
var start=0
var chosen={}
var starters=false
var query
var count_label
var page_label
var back
var forward
var cards=[]
var portrait={}
var split
var grid
var sidebar
var scroll
var heading
var name_label
var code
var variant
var palette_label
var dims
var budget
var level
var navigation
var edit
var protect
var kind
var hue
var swatches=[]
var replacement=""
var default_band=0
var preset
var notice
var art=Art.new()
var yaw=0.48
var pitch=0.28
var magnification=1.0
var dragging=false
var closed=false

static func generated(obj:Dictionary)->bool:
	return obj.get("mesh",{}).get("profile","")=="atelier"

static func request(text:String)->Dictionary:
	if "\n" in text or text.length()>240:return {}
	var m=RegEx.create_from_string("(?i)^(?:open|show|inspect|browse) (?:the )?asset library(?: for (.+?))?(?: at (near|mid|far) detail)?$").search(text.strip_edges().trim_suffix("."))
	return {"search":m.get_string(1).strip_edges(),"band":maxi(0,BANDS.find(m.get_string(2).capitalize()))} if m else {}

func _load():
	for id in source.props:
		var obj=source.props[id]
		if not generated(obj):continue
		var s=obj.mesh
		var haystack=[id,obj.name,s.kind,s.collection,source.zones[obj.zone].name,s.palette,Atelier.title(s),str(int(s.seed)),"locked" if s.locked else "editable"]
		for rule in s.get("surfaces",{}).values():haystack.append(rule.get("pattern",""))
		haystack.append(s.get("collision",{}).get("mode","box"))
		rows.append({"id":id,"obj":obj,"match":" ".join(haystack).to_lower()})
	starters=rows.is_empty()
	if starters:
		for entry in STARTERS:
			var spec=Atelier.recipe(entry[0],entry[1],entry[2])
			var obj={"name":entry[3],"mesh":spec,"lod":{"near":10,"far":30}}
			rows.append({"id":"","obj":obj,"match":" ".join([entry[0],entry[2],entry[3],Atelier.title(spec),str(entry[1])]).to_lower()})
	else:
		rows.sort_custom(func(a,b):return a.id.naturalnocasecmp_to(b.id)<0)

func _panel(parent,bg,pad=12):
	var block=host._add(parent,PanelContainer.new(),true,true)
	block.add_theme_stylebox_override("panel",host._skin(bg,10,pad,pad))
	return block

func _choice(parent,values,label):
	var menu=host._add(parent,OptionButton.new(),true)
	menu.fit_to_longest_item=false
	menu.clip_text=true
	menu.accessibility_name=label
	host._style_button(menu)
	for item in values:menu.add_item(item)
	return menu

func open(editor,filter_text="",band=0):
	default_band=band
	host=editor
	previous=get_viewport().gui_get_focus_owner()
	source=host._world()
	_load()
	host.full_screen.hide()
	var sheet=host._card(self,host.INK,16,true,true)
	sheet.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	var page=host._box(sheet,true,true,true,12)
	var title=host._box(page,false,true,false,14)
	host._label(title,"GROVE",host.MINT,16)
	location=host._label(title,"/    Asset library",host.TEXT,20,true)
	title_bar=host._label(title,"PREVIEW" if host.pending else ("STARTER DESIGNS" if starters else "SAVED WORLD"),host.AMBER if host.pending else host.MINT,12)
	coat_button=host._button(title,"Surfaces & collision",inspect_surfaces.bind("",false))
	new_button=host._button(title,"Design from parts",_toggle_workshop)
	new_button.visible=not host.pending
	host._button(title,"Back to scene",dismiss,false,"Esc")
	split=host._add(page,BoxContainer.new(),true,true)
	split.add_theme_constant_override("separation",14)
	var left=host._box(split,true,true,true,11)
	catalog=left
	var tools=host._box(left,false,true,false,12)
	query=host._add(tools,LineEdit.new(),true)
	query.placeholder_text="Search name, design, seed or palette"
	query.accessibility_name="Search asset designs"
	query.clear_button_enabled=true
	host._entry(query)
	count_label=host._label(tools,"",host.SOFT,13)
	grid=host._add(left,GridContainer.new(),true,true)
	grid.columns=3
	grid.add_theme_constant_override("h_separation",10)
	grid.add_theme_constant_override("v_separation",10)
	for i in PAGE:
		var block=_panel(grid,host.PANEL,8)
		var body=host._box(block,true,true,true,4)
		var photo=_stage(body,300)
		var line=host._box(body,false,true,false,5)
		var label=host._label(line,"",host.TEXT,15,true)
		var lock=host._label(line,"",host.AMBER,11)
		var sub=host._label(body,"",host.SOFT,13,true)
		var button=host._button(block,"",_pick.bind(i))
		button.flat=true
		button.mouse_default_cursor_shape=Control.CURSOR_POINTING_HAND
		for state in ["normal","hover","focus","pressed"]:
			button.add_theme_stylebox_override(state,host._skin(Color.TRANSPARENT,7,0,0,host.MINT if state in ["hover","focus"] else Color.TRANSPARENT))
		cards.append({"button":button,"block":block,"photo":photo,"label":label,"lock":lock,"sub":sub,"body":body})
	var pages=host._box(left,false,true)
	back=host._button(pages,"Previous",_move.bind(-PAGE))
	page_label=host._label(pages,"",host.SOFT,13,true)
	page_label.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
	forward=host._button(pages,"Next",_move.bind(PAGE))
	sidebar=_panel(split,host.PANEL,15)
	scroll=host._add(sidebar,ScrollContainer.new(),true,true)
	scroll.horizontal_scroll_mode=ScrollContainer.SCROLL_MODE_DISABLED
	scroll.follow_focus=true
	var right=host._box(scroll,true,true,true,7)
	var row=host._box(right,false,true)
	heading=host._label(row,"",host.MINT,12,true)
	level=_choice(row,BANDS,"Inspect mesh detail")
	level.custom_minimum_size.x=88
	level.item_selected.connect(_detail)
	name_label=host._label(right,"",host.TEXT,23,true)
	code=host._label(right,"",host.SOFT,13,true)
	portrait=_stage(right,720,true)
	portrait.frame.custom_minimum_size.y=160
	portrait.frame.gui_input.connect(_rotate)
	portrait.frame.mouse_default_cursor_shape=Control.CURSOR_DRAG
	var actions=host._box(right,false,true)
	host._label(actions,"Drag to rotate   ·   Scroll to zoom",host.SOFT,12,true)
	host._button(actions,"Reset view",_reset)
	variant=host._label(right,"",host.TEXT,16,true)
	palette_label=host._label(right,"",host.SOFT,13,true)
	var colors=host._box(right,false,true,false,4)
	for channel in Atelier.CHANNELS:
		var chip=host._add(colors,Panel.new(),true)
		chip.custom_minimum_size.y=9
		swatches.append(chip)
	dims=host._label(right,"",host.SOFT,13,true)
	budget=host._label(right,"",host.MINT,14,true)
	navigation=host._box(right,false,true)
	edit=host._button(navigation,"",_locate,true)
	edit.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	protect=host._button(navigation,"",_lock)
	parts_button=host._button(right,"Inspect named parts",_inspect_chosen)
	kind=host._box(right,false,true)
	hue=_choice(kind,PALETTES.map(func(p):return p.capitalize()),"New palette")
	preset=host._button(kind,"Draft palette edit",_recolor)
	notice=host._label(page,"",host.SOFT,13,true)
	notice.text="Starter designs are separate from your game. Choose one to draft an English instruction." if starters else "Choose Surfaces & collision to review individual materials and physical geometry."
	if host.pending:notice.text="Reviewing pending changes. Return to the scene to apply or discard the proposal."
	notice.tooltip_text=notice.text
	previous_notice=notice.text
	query.text=filter_text
	query.text_changed.connect(_search)
	resized.connect(_layout)
	_layout()
	_search(filter_text,true)
	query.grab_focus()

func _layout():
	var narrow=size.x<820
	if coat_page:coat_page.vertical=narrow
	split.vertical=narrow
	sidebar.size_flags_stretch_ratio=1.0 if narrow else 0.56
	sidebar.custom_minimum_size.x=0 if narrow else 296
	for card in cards:card.sub.visible=not narrow
	if portrait:portrait.frame.custom_minimum_size.y=135 if narrow else 160

func _search(text:String,initial=false):
	matches.clear()
	start=0
	var key=text.strip_edges().to_lower()
	var idx=0
	for row in rows:
		if key.is_empty() or row.match.contains(key):
			if initial and row.id and host.focus.get("table")=="props" and host.focus.id==row.id:idx=matches.size()
			matches.append(row)
	count_label.text="%d of %d   ·   %s"%[matches.size(),rows.size(),"starters" if starters else "objects"]
	start=idx-idx%PAGE
	_page(idx%PAGE)

func _move(delta:int):
	start=clampi(start+delta,0,maxi(0,matches.size()-1))
	_page(0)

func _page(index:int):
	for i in PAGE:
		var card=cards[i]
		var available=start+i<matches.size()
		card.body.visible=available
		card.button.visible=available
		if not available:
			card.photo.model.mesh=null
			continue
		var row=matches[start+i]
		var spec=row.obj.mesh
		card.label.text=Atelier.title(spec) if starters else row.obj.name
		card.sub.text=(spec.palette.capitalize()+"   ·   "+str(int(spec.seed))) if starters else Atelier.title(spec)
		card.lock.text="LOCK" if spec.locked else ""
		card.button.tooltip_text=card.label.text+"   /   "+card.sub.text
		card.button.accessibility_name=card.button.tooltip_text
		_model(card.photo,row.obj,2)
	page_label.text="No matches" if not matches else "%d – %d   /   %d"%[start+1,mini(start+PAGE,matches.size()),matches.size()]
	back.disabled=start==0
	forward.disabled=start+PAGE>=matches.size()
	_pick(index)

func _pick(index:int):
	current_index=index
	for i in PAGE:
		var active=i==index and start+i<matches.size()
		var card=cards[i]
		card.block.add_theme_stylebox_override("panel",host._skin(Color("1b3637") if active else host.PANEL,9,9,9,host.MINT if active else host.LINE))
	chosen=matches[start+index] if start+index<matches.size() else {}
	scroll.visible=not chosen.is_empty()
	if not chosen:
		portrait.model.mesh=null
		return
	_inspect_asset()

func _inspect_asset():
	var obj=chosen.obj
	var spec=obj.mesh
	parts_button.visible=assembled(obj) and catalog.visible
	if parts_button.visible:parts_button.text="Inspect %d named parts"%spec.design.parts.size()
	heading.text=spec.kind.to_upper()+"    /    "+("STARTER" if not chosen.id else source.zones[obj.zone].name.to_upper())
	name_label.text=Atelier.title(spec) if not chosen.id else obj.name
	code.text="Try in your project" if not chosen.id else "props."+chosen.id
	if spec.collection:code.text+="    ·    %s  #%d"%[spec.collection,int(spec.slot)]
	code.tooltip_text=code.text
	variant.text=(obj.name+"   /   "+NOUN[spec.kind].capitalize()) if not chosen.id and not assembled(obj) else Atelier.title(spec)
	palette_label.text="%s palette    ·    Seed %d%s"%[spec.palette.capitalize(),int(spec.seed),"    ·    Locked" if spec.locked else ""]
	if spec.has("inks"):palette_label.text+="    ·    Custom"
	for i in swatches.size():
		var channel=Atelier.CHANNELS[i]
		var ink=spec.get("inks",{}).get(channel,Atelier.PALETTES[spec.palette][i])
		var color=Color.from_string(ink,Color.WHITE)
		swatches[i].add_theme_stylebox_override("panel",host._skin(color,3,0,0))
		swatches[i].tooltip_text=channel.capitalize()+"    #"+color.to_html(false)
	var scale_factor=float(obj.get("scale",1))
	dims.text="%.2f × %.2f × %.2f m    ·    W × H × D"%[spec.size[0]*scale_factor,spec.size[1]*scale_factor,spec.size[2]*scale_factor]
	hue.select((PALETTES.find(spec.palette)+1)%PALETTES.size())
	edit.text="Draft this design" if starters else "Find in scene"
	edit.tooltip_text="Prepare a single object in English" if starters else "Close the library and frame this object in the scene"
	protect.tooltip_text="Prepare 12 objects in English" if starters else "Prepare an English design lock change"
	preset.tooltip_text="Replacing the palette also clears individual color overrides."
	protect.visible=not host.pending
	protect.text="Draft set" if starters else ("Draft unlock" if spec.locked else "Draft lock")
	kind.visible=catalog.visible and not starters and not host.pending and not spec.locked
	navigation.visible=catalog.visible
	edit.disabled=starters and not host.pending.is_empty()
	for n in [1,2]:level.set_item_disabled(n,not obj.has("lod"))
	level.select(default_band if obj.has("lod") else 0)
	_detail(level.selected)
	scroll.scroll_vertical=0

func _detail(index:int):
	if chosen.is_empty():return
	var obj=chosen.obj
	var triangles=Atelier.count(obj.mesh,2-index)
	var detail="Fixed mesh"
	if obj.has("lod"):
		detail=["0–%s m"%str(obj.lod.near),"%s–%s m"%[str(obj.lod.near),str(obj.lod.far)],"Beyond %s m"%str(obj.lod.far)][index]
	budget.text="%s    ·    %d tris    /    %s"%[BANDS[index],triangles,detail]
	budget.tooltip_text=budget.text
	if not catalog.visible and highlight.button_pressed and current_part:
		# Isolate the selected part through a private palette override. No shared
		# vertex buffer, author colors, or game records are ever altered.
		obj=obj.duplicate(true)
		var mesh=obj.mesh
		mesh.erase("surfaces")
		mesh.inks={"body":"#457179","accent":"#ffae4d"}
		obj.color="#ffffff"
		for part in mesh.design.parts:
			part.channel="accent" if part.name==current_part.name else "body"
	_model(portrait,obj,2-index)

func _stage(parent,pixels:int,large=false):
	var frame=host._add(parent,Control.new(),true,true)
	frame.mouse_filter=Control.MOUSE_FILTER_STOP if large else Control.MOUSE_FILTER_IGNORE
	var texture=TextureRect.new()
	texture.mouse_filter=Control.MOUSE_FILTER_IGNORE
	texture.expand_mode=TextureRect.EXPAND_IGNORE_SIZE
	texture.stretch_mode=TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	frame.add_child(texture)
	texture.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	var viewport=SubViewport.new()
	viewport.own_world_3d=true
	viewport.size=Vector2i(pixels,pixels)
	viewport.msaa_3d=Viewport.MSAA_4X
	viewport.render_target_update_mode=SubViewport.UPDATE_DISABLED
	viewport.transparent_bg=true
	frame.add_child(viewport)
	texture.texture=viewport.get_texture()
	var camera=Camera3D.new()
	camera.projection=Camera3D.PROJECTION_ORTHOGONAL
	camera.near=0.01
	camera.far=90.0
	var env=Environment.new()
	env.background_mode=Environment.BG_COLOR
	env.ambient_light_source=Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color=Color("edf3ff")
	env.ambient_light_energy=0.66
	camera.environment=env
	viewport.add_child(camera)
	var lights=[]
	for entry in [[-42,-30,"ffefdc",0.95],[-22,126,"bcfff0",1.4],[-20,70,"c4d9ff",0.33]]:
		var lamp=DirectionalLight3D.new()
		lights.append(lamp)
		viewport.add_child(lamp)
		lamp.rotation_degrees=Vector3(entry[0],entry[1],0)
		lamp.light_color=Color(entry[2])
		lamp.light_energy=entry[3]
	var model=MeshInstance3D.new()
	viewport.add_child(model)
	var base=Node3D.new()
	viewport.add_child(base)
	art._contact(base,1.38,1.45)
	return {"vp":viewport,"lights":lights,"model":model,"camera":camera,"frame":frame,"hero":large,"base":base}

func _model(view,obj,band:int):
	view.model.mesh=Atelier.mesh(obj.mesh,band,Color.from_string(obj.get("color","#ffffff"),Color.WHITE))
	var size=view.model.mesh.get_aabb().size
	view.base.scale=Vector3(size.x,1,size.z)
	_pose(view)

func _pose(view):
	if not view.model.mesh:return
	var bearing=yaw if view.hero else 0.42
	var tilt=pitch if view.hero else 0.26
	var camera=view.camera
	var bounds=view.model.mesh.get_aabb()
	var target=bounds.get_center()
	camera.position=target+Vector3(sin(bearing)*cos(tilt),sin(tilt),cos(bearing)*cos(tilt))*32
	camera.look_at(target)
	var span=(camera.global_transform.affine_inverse()*bounds).size
	camera.size=maxf(span.x,span.y)*1.1/(magnification if view.hero else 1.0)
	view.vp.render_target_update_mode=SubViewport.UPDATE_ONCE

func _rotate(event:InputEvent):
	var view=coat_view if coat_page and coat_page.visible else portrait
	if event is InputEventMouseButton:
		if event.button_index==MOUSE_BUTTON_LEFT:dragging=event.pressed
		if event.pressed and event.button_index in [MOUSE_BUTTON_WHEEL_DOWN,MOUSE_BUTTON_WHEEL_UP]:
			magnification=clampf(magnification*(1.12 if event.button_index==MOUSE_BUTTON_WHEEL_UP else 1/1.12),0.6,2.8)
			_pose(view)
			view.frame.accept_event()
	if event is InputEventMouseMotion and dragging:
		if (event.button_mask&MOUSE_BUTTON_MASK_LEFT)==0:
			dragging=false
			return
		yaw-=event.relative.x*0.01
		pitch=clampf(pitch+event.relative.y*0.009,-0.75,1.38)
		_pose(view)

func _reset():
	yaw=0.48
	pitch=0.28
	magnification=1.0
	_pose(coat_view if coat_page and coat_page.visible else portrait)

func _locate():
	if not chosen:return
	if starters:
		var spec=chosen.obj.mesh
		_prefill("Create a %s named %s at (0, 0) with seed %d and %s palette."%[NOUN[spec.kind],chosen.obj.name,int(spec.seed),spec.palette])
		return
	dismiss()
	_focus_design()

func _focus_design():
	host._select("props",chosen.id)
	host._frame_focus()
	frame_item(host.stage)

static func frame_group(stage,changes):
	var boxes=[]
	for item in changes:
		if item.field!="Add" or not stage.handles.has(item.record) or not item.record.begins_with("props."):continue
		if not assembled(item.after):continue
		var n=stage.handles[item.record].node.get_node_or_null("Solid") as MeshInstance3D
		if n:boxes.append(n.global_transform*n.get_aabb())
	if boxes.size()==1:
		frame_item(stage)
	elif boxes:
		var full=boxes.front()
		for b in boxes:full=full.merge(b)
		stage.pivot=full.get_center()
		stage.yaw=0.23
		stage.pitch=0.47
		stage.radius=clampf(full.size.length()*0.95,1.8,78)
		stage._pose()

static func frame_item(stage):
	# Fit the actual design, excluding the ground shadow and nearby rows.
	if not stage.handles.has(stage.selected):return
	var model=stage.handles[stage.selected].node
	var solid=model.get_node_or_null("Solid") as MeshInstance3D
	if not solid:return
	var bounds=solid.mesh.get_aabb()
	stage.pivot=solid.global_transform*bounds.get_center()
	stage.yaw=model.rotation.y+0.36
	stage.pitch=0.23
	stage._pose()
	var tangent=tan(deg_to_rad(stage.camera.fov)*0.5)
	var aspect=float(stage.vp.size.x)/maxi(1,stage.vp.size.y)
	var axes=stage.camera.global_basis.inverse()
	var distance=0.0
	for i in 8:
		var offset=axes*(solid.global_transform*bounds.get_endpoint(i)-stage.pivot)
		distance=maxf(distance,offset.z+1.14*maxf(absf(offset.x)/aspect,absf(offset.y))/tangent)
	stage.radius=clampf(distance,0.65,52.0)
	stage._pose()

func _lock():
	if not chosen:return
	if starters:
		var s=chosen.obj.mesh
		_prefill("Create 12 %s named %s in 4 columns at (-4, -4) spaced 2.5 meters apart with seed %d and %s palette."%[s.kind,chosen.obj.name,int(s.seed),s.palette])
	else:_prefill("%s the design of props.%s."%["Unlock" if chosen.obj.mesh.locked else "Lock",chosen.id])

func _recolor():
	if chosen and not starters and not chosen.obj.mesh.locked:
		_prefill("Give props.%s the %s palette."%[chosen.id,PALETTES[hue.selected]])

func _prefill(command:String,focus_row:Dictionary={}):
	if host.pending or closed:return
	var draft=host.input.text.strip_edges()
	if draft and request(draft).is_empty() and parts_request(draft).is_empty() and surface_request(draft).is_empty() and replacement!=command:
		replacement=command
		notice.text="This replaces your unsent text. Repeat the action to confirm, or go back to keep editing."
		notice.tooltip_text=notice.text
		host._font(notice,13,host.AMBER)
		return
	dismiss()
	if focus_row:chosen=focus_row
	if chosen.get("id",""):
		_focus_design()
	host.provider.select(0)
	host.specialist.select(0)
	host._mode(0)
	host.input.text=command
	host.input.grab_focus()
	host._notify("Review this instruction, then choose Preview.",host.MINT)

func dismiss():
	if closed:return
	closed=true
	host.atelier_board=null
	host.full_screen.show()
	if is_instance_valid(previous) and previous.is_visible_in_tree():previous.grab_focus()
	hide()
	queue_free()

func _input(event):
	if not is_visible_in_tree() or not event is InputEventKey or not event.pressed or event.echo:return
	if event.keycode==KEY_ESCAPE:
		get_viewport().set_input_as_handled()
		dismiss()

# The workshop uses the existing mesh viewer. Example recipes compile in a
# private, empty design space. Drafting always returns to the English editor.
const PATTERNS=["orbit","brass","bloom","haven","vector","tide"]
const SIMPLE="""Create a design named Token sized (1.2, 0.6, 1.2) at (0, 0).
Add a body rod named Disk to Token from (0, 0, 0) to (0, 0.3, 0) with radius 0.6.
Add an accent ring named Rim to Token at (0, 0.3, 0) around y with radius 0.52 and tube 0.055.
Add a light ball named Inset to Token at (0, 0.32, 0) sized (0.6, 0.42, 0.6)."""
var part_guide_label
var parts_title
var starter_button
var current_index=0

static func assembled(obj:Dictionary)->bool:
	return generated(obj) and obj.mesh.get("kind")=="assembly"

static func parts_request(text:String)->Dictionary:
	if "\n" in text or text.length()>240:return {}
	var s=text.strip_edges().trim_suffix(".")
	if s.to_lower() in ["open design workshop","show design workshop","open the design workshop","show the design workshop","design from parts","show named parts","inspect named parts"]:
		return {"target":""}
	var found=RegEx.create_from_string("(?i)^(?:show|inspect|browse|edit) (?:the )?(?:named )?parts (?:of|for|in) (.+)$").search(s)
	return {"target":found.get_string(1).strip_edges()} if found else {}

func _toggle_workshop():
	if coat_page and coat_page.visible:
		_close_surfaces()
		return
	if catalog.visible:inspect_parts("")
	else:
		workshop.hide()
		catalog.show()
		location.text="/    Asset library"
		title_bar.text="PREVIEW" if host.pending else ("STARTER DESIGNS" if starters else "SAVED WORLD")
		new_button.text="Design from parts"
		new_button.visible=not host.pending
		notice.text=previous_notice
		notice.tooltip_text=notice.text
		host._font(notice,13,host.SOFT)
		_reset()
		_pick(current_index)
		query.grab_focus()

func _inspect_chosen():
	if chosen and assembled(chosen.obj):_open_parts(chosen)

func inspect_parts(target:String):
	if target:
		var parser=host.English.Compiler.new()
		parser.draft=source
		parser.here=host.focus
		var ref=parser._find(["props"],target)
		if ref and assembled(source.props[ref.id]):
			_open_parts({"id":ref.id,"obj":source.props[ref.id]})
			return
		var problem=parser.issue if not ref else "Choose a design built from named parts."
		dismiss()
		host._failure(problem)
		return
	if chosen and assembled(chosen.obj) and host.focus.get("table")=="props" and host.focus.id==chosen.id:
		_open_parts(chosen)
	elif not host.pending:_open_parts({})
	else:_notice("Select a design built from named parts first.")

func _notice(text):
	notice.text=text
	notice.tooltip_text=text
	host._font(notice,13,host.AMBER)

func _build_workshop():
	workshop=host._box(split,true,true,true,10)
	split.move_child(workshop,0)
	var head=host._box(workshop,false,true,false,12)
	parts_title=host._label(head,"",host.TEXT,20,true)
	sample_menu=_choice(head,[],"Starter design")
	sample_menu.custom_minimum_size.x=148
	for stem in PATTERNS:
		if FileAccess.file_exists("res://addons/grove/patterns/"+stem+".txt"):
			sample_menu.add_item(stem.capitalize())
			sample_menu.set_item_metadata(sample_menu.item_count-1,stem)
	sample_menu.add_item("Start small")
	sample_menu.set_item_metadata(sample_menu.item_count-1,"simple")
	sample_menu.item_selected.connect(_pattern)
	starter_button=host._button(head,"New design",_pattern.bind(0))
	var panel=host._box(_panel(workshop,host.PANEL,14),true,true,true,8)
	var label_row=host._box(panel,false,true)
	part_summary=host._label(label_row,"",host.MINT,13,true)
	highlight=host._button(label_row,"Highlight part",_mark_part)
	highlight.toggle_mode=true
	part_list=host._add(panel,Tree.new(),true,true)
	part_list.hide_root=true
	part_list.columns=5
	part_list.column_titles_visible=true
	part_list.select_mode=Tree.SELECT_ROW
	part_list.allow_reselect=true
	part_list.accessibility_name="Named parts"
	part_list.add_theme_constant_override("v_separation",11)
	part_list.add_theme_constant_override("item_margin",5)
	part_list.add_theme_stylebox_override("panel",host._skin(host.INK,6,8,6))
	for state in ["selected","selected_focus"]:
		part_list.add_theme_stylebox_override(state,host._skin(Color("214943"),5,4,4))
	for i in 5:
		part_list.set_column_title(i,["Part","Shape","Channel","Copies","Visible at"][i])
		part_list.set_column_title_alignment(i,HORIZONTAL_ALIGNMENT_LEFT)
		part_list.set_column_expand_ratio(i,[4,2,2,2,3][i])
	part_list.item_selected.connect(_select_part)
	part_info=host._label(panel,"",host.TEXT,14,true)
	part_guide_label=host._label(panel,"",host.SOFT,13,true)
	part_guide=host._box(workshop,true,true,false,7)
	var actions=host._box(part_guide,false,true,false,9)
	host._label(actions,"ENGLISH",host.MINT,13)
	part_action=_choice(actions,[],"Choose an English draft")
	part_action.item_selected.connect(_instruction)
	part_send=host._button(actions,"Send to English",_draft_part,true)
	part_text=host._add(part_guide,TextEdit.new(),true)
	part_text.custom_minimum_size.y=110
	part_text.editable=false
	part_text.add_theme_color_override("font_readonly_color",host.TEXT)
	part_text.wrap_mode=TextEdit.LINE_WRAPPING_BOUNDARY
	part_text.accessibility_name="English draft"
	host._entry(part_text)
	part_text.add_theme_constant_override("line_spacing",5)

func _open_parts(row:Dictionary):
	if not workshop:_build_workshop()
	location.text="/    Design workshop"
	new_button.text="Asset library"
	new_button.visible=true
	catalog.hide()
	workshop.show()
	replacement=""
	_reset()
	if row:_show_parts(row,"")
	else:_pattern(0)

func _pattern(index:int):
	if host.pending:return
	sample_menu.select(index)
	var stem=sample_menu.get_item_metadata(index)
	var instructions=SIMPLE if stem=="simple" else FileAccess.get_file_as_string("res://addons/grove/patterns/"+stem+".txt").strip_edges()
	var blank=host.Store.blank()
	var proposal=host.Store.apply(blank,host.English.plan(instructions,blank))
	if proposal.has("error") or proposal.world.props.size()!=1:
		_notice("Could not open this example. "+proposal.get("error","Expected one design."))
		if not current_part:_toggle_workshop()
		return
	var id=proposal.world.props.keys()[0]
	var obj=proposal.world.props[id]
	if not assembled(obj):
		_notice("This example has no named parts.")
		return
	sample_id=id
	_show_parts({"id":"","obj":obj},instructions)

func _show_parts(row:Dictionary,base:String):
	chosen=row
	command_base=base
	current_part={}
	highlight.set_pressed_no_signal(false)
	highlight.text="Highlight part"
	parts_title.text="Starter design" if base else row.obj.name
	title_bar.text="PREVIEW" if host.pending else ("STARTER DESIGNS" if base else "SAVED WORLD")
	sample_menu.visible=not base.is_empty()
	starter_button.visible=not host.pending and base.is_empty()
	part_guide.visible=not host.pending
	scroll.show()
	_inspect_asset()
	var spec=row.obj.mesh
	var parts=spec.design.parts
	var total=0
	part_list.clear()
	var root=part_list.create_item()
	for i in parts.size():
		var p=parts[i]
		var copies=int(p.get("copies",1))
		total+=copies
		var item=part_list.create_item(root)
		item.set_metadata(0,i)
		var visibility=["All levels","Near + mid","Near only"][int(p.get("detail",0))]
		var columns=[p.name,p.shape.capitalize(),p.channel.capitalize(),str(copies),visibility]
		for j in columns.size():
			item.set_text(j,columns[j])
			item.set_tooltip_text(j,columns[j])
		item.set_custom_color(1,host.SOFT)
		item.set_custom_color(2,host.MINT)
		item.set_custom_color(4,host.SOFT)
	part_summary.text="%d NAMED PARTS    /    %d PIECES"%[parts.size(),total]
	part_action.clear()
	if base:part_action.add_item("Create this design")
	if spec.locked:
		part_action.add_item("Unlock design")
	else:
		for action in ["Change channel","Move part","Add a part","Make copies","Try a palette"]:
			part_action.add_item(action)
		if spec.collection:part_action.add_item("Edit across collection")
	part_action.select(0)
	root.get_first_child().select(0)
	part_list.scroll_to_item(root.get_first_child())
	_select_part()
	notice.text="Reviewing the proposed geometry. Go back to the scene to apply or discard it." if host.pending else "Choose a part and an action. Send the draft to English, edit the instructions and preview before saving."
	notice.tooltip_text=notice.text
	host._font(notice,13,host.SOFT)
	part_list.grab_focus()

func _select_part():
	var item=part_list.get_selected()
	if not item:return
	var p=chosen.obj.mesh.design.parts[item.get_metadata(0)]
	current_part=p
	var geometry=""
	match p.shape:
		"rod":geometry="From %s to %s    /    Radius %s"%[p.start,p.end,p.radius]
		"ring":geometry="Radius %s    /    Tube %s    /    Axis %s"%[p.radius,p.tube,str(p.axis).to_upper()]
		_:geometry="Size %s    /    Position %s"%[p.size,p.at]
	part_info.text=p.name+"    ·    "+geometry
	part_info.tooltip_text=part_info.text
	var notes=[]
	if p.has("anchor"):notes.append("Relative to "+str(p.anchor))
	if p.has("step"):notes.append("Step "+str(p.step))
	if p.has("orbit"):notes.append("Around "+str(p.orbit.axis).to_upper()+" at "+str(p.orbit.at))
	if p.has("rotate"):notes.append("Rotation "+str(p.rotate))
	if p.has("vary"):notes.append("Variation "+str(p.vary)+"%")
	part_guide_label.text="    ·    ".join(notes) if notes else "Coordinates are local to this design."
	part_guide_label.tooltip_text=part_guide_label.text
	if highlight.button_pressed:_mark_part()
	if not host.pending:_instruction(part_action.selected)

func _mark_part():
	highlight.text="Show palette" if highlight.button_pressed else "Highlight part"
	_detail(level.selected)

func _instruction(index:int):
	if not current_part or host.pending or index<0:return
	var part=current_part
	var spec=chosen.obj.mesh
	var id="props."+(chosen.id if chosen.id else sample_id)
	var next="accent" if part.channel!="accent" else "body"
	var command=""
	match part_action.get_item_text(index):
		"Change channel":command="Set the channel of part %s of %s to %s."%[part.name,id,next]
		"Move part":command="Move part %s of %s by (0, 0.1, 0)."%[part.name,id]
		"Add a part":command="Add a trim box named Detail to %s at (0, 0.1, 0) sized (0.4, 0.2, 0.4) with bevel 0.03."%id
		"Unlock design":command="Unlock the design of %s."%id
		"Try a palette":command="Give %s the %s palette."%[id,"ember" if spec.palette!="ember" else "lagoon"]
		"Edit across collection":command="Set the channel of part %s of the %s collection to %s."%[part.name,spec.collection,next]
		"Make copies":
			var space=maxi(3,ceili(maxf(spec.size[0],spec.size[2])+0.5))
			command="Create 12 copies of %s named Moons at (%d, %d) in 4 columns spaced %d meters with seed 8."%[id,-space*2,space,space]
	part_text.text=(command_base+"\n"+command).strip_edges()
	part_text.scroll_vertical=0
	if command:part_text.set_caret_line(part_text.get_line_count()-1)

func _draft_part():
	if not host.pending and part_text.text:_prefill(part_text.text)


# Material and collision inspection. Local trials compile the same English
# proposal as the editor and never write to the world or a cached mesh.
const Coating=preload("res://runtime/coating.gd")
const PATTERN_CHOICES=["oak","brass","enamel","steel","ceramic","copper","marble","slate","linen","basalt","leather","concrete"]
var coat_view={}
var coat_item={}
var coat_trial={}
var coat_base=""
var coat_previous={}
var coat_display
var coat_distance
var coat_sweep
var coat_name
var coat_target
var coat_summary
var coat_maps=[]
var coat_review
var coat_layers
var coat_properties
var coat_stats
var coat_physics
var coat_draft
var coat_action
var coat_kind
var coat_text
var coat_try
var coat_send
var coat_shell
var coat_edges
var coat_faces=PackedVector3Array()
var coat_shape=""
var coat_original_title
var coat_code

static func surface_request(text:String)->Dictionary:
	if "\n" in text or text.length()>240:return {}
	var match_text=RegEx.create_from_string("(?i)^(?:open|show|inspect|browse) (?:the )?(surfaces and collision|surfaces|materials|collision)(?: (?:of|for|on) (.+))?$").search(text.strip_edges().trim_suffix("."))
	if not match_text:return {}
	return {"surface":true,"target":match_text.get_string(2).strip_edges(),"collision":match_text.get_string(1).to_lower()=="collision"}

func inspect_surfaces(target:String,collision:bool):
	var row=chosen
	if target:
		var parser=host.English.Compiler.new()
		parser.draft=source
		parser.here=host.focus
		var ref=parser._find(["props"],target)
		if not ref or not generated(source.props[ref.id]):
			dismiss()
			host._failure(parser.issue if not ref else "Choose a generated design from the asset library.")
			return
		row={"id":ref.id,"obj":source.props[ref.id]}
	if not row:
		_notice("Select a generated object first.")
		return
	coat_base=""
	if not row.id:
		if host.pending:
			_notice("Apply or discard the current proposal before trying a starter.")
			return
		if catalog.visible:
			var spec=row.obj.mesh
			coat_base="Create a %s named %s at (0, 0) with seed %d and %s palette."%[NOUN[spec.kind],row.obj.name,int(spec.seed),spec.palette]
			var blank=host.Store.blank()
			var temp=host.Store.apply(blank,host.English.plan(coat_base,blank))
			if temp.has("error"):
				_notice(temp.error)
				return
			var id=temp.world.props.keys()[0]
			row={"id":id,"obj":temp.world.props[id]}
		else:
			coat_base=command_base
			row={"id":sample_id,"obj":row.obj}
	coat_item=row
	coat_trial={}
	coat_previous={"label":location.text,"title":title_bar.text,"button":new_button.text,"visible":new_button.visible,"notice":notice.text}
	if not coat_page:_build_surfaces()
	coat_original_title=title_bar.text
	coat_page.show()
	split.hide()
	new_button.text="Asset library" if catalog.visible else "Named parts"
	new_button.show()
	coat_button.hide()
	location.text="/    Surfaces & collision"
	coat_name.text=row.obj.name
	coat_name.tooltip_text=row.obj.name
	coat_code.text="props."+row.id
	coat_display.select(1 if collision else 0)
	coat_distance.select(0)
	for i in [1,2]:coat_distance.set_item_disabled(i,not row.obj.has("lod"))
	coat_sweep.value=-30
	coat_target.clear()
	_add_target("Whole object","all")
	if assembled(row.obj):
		for channel in Atelier.CHANNELS:_add_target(channel.capitalize(),channel)
	var selected=0
	for part in row.obj.mesh.get("design",{}).get("parts",[]):
		if not catalog.visible and current_part and current_part.name==part.name:selected=coat_target.item_count
		_add_target("Part   /   "+part.name,"part:"+part.name.to_lower())
	_review_layers(row.obj.mesh)
	coat_target.select(selected)
	coat_draft.visible=not host.pending
	coat_kind.select(0)
	coat_shape=""
	_reset()
	_change_scope()
	coat_display.grab_focus()

func _selected_layer():
	var item=coat_layers.get_selected()
	if not item:return
	var index=int(item.get_metadata(0))
	if coat_target.selected==index:return
	coat_target.select(index)
	_change_scope()

func _review_layers(spec):
	var layers=spec.get("surfaces",{})
	coat_review.visible=not host.pending.is_empty() and not layers.is_empty()
	coat_layers.clear()
	var root=coat_layers.create_item()
	for i in coat_target.item_count:
		var key=coat_target.get_item_metadata(i)
		if not layers.has(key):continue
		var label=coat_target.get_item_text(i)
		var value=layers[key].pattern.capitalize()
		coat_target.set_item_text(i,label+"    ·    "+value)
		if not coat_review.visible:continue
		var row=coat_layers.create_item(root)
		row.set_metadata(0,i)
		row.set_text(0,label)
		row.set_text(1,value)
		row.set_custom_color(1,host.MINT)

func _add_target(label,key):
	coat_target.add_item(label)
	coat_target.set_item_metadata(coat_target.item_count-1,key)

func _close_surfaces():
	coat_page.hide()
	split.show()
	coat_button.show()
	location.text=coat_previous.label
	title_bar.text=coat_previous.title
	new_button.text=coat_previous.button
	new_button.visible=coat_previous.visible
	notice.text=coat_previous.notice
	notice.tooltip_text=notice.text
	host._font(notice,13,host.SOFT)
	coat_view.model.mesh=null
	coat_edges.mesh=null
	coat_shell.mesh=null
	coat_item={}
	coat_trial={}
	coat_faces.clear()
	for tile in coat_maps:tile.texture=null
	_reset()
	coat_button.grab_focus()

func _build_surfaces():
	var parent=split.get_parent()
	coat_page=host._add(parent,BoxContainer.new(),true,true)
	parent.move_child(coat_page,split.get_index())
	coat_page.vertical=size.x<820
	coat_page.add_theme_constant_override("separation",14)
	var left=host._box(_panel(coat_page,host.PANEL,16),true,true,true,10)
	var head=host._box(left,false,true,false,10)
	coat_name=host._label(head,"",host.TEXT,22,true)
	coat_display=_choice(head,["Materials","Collision overlay","Collision only","Base colors"],"Inspection view")
	coat_display.custom_minimum_size.x=152
	coat_distance=_choice(head,BANDS,"Visible mesh detail")
	coat_distance.custom_minimum_size.x=88
	coat_display.item_selected.connect(_show_view)
	coat_distance.item_selected.connect(_show_view)
	coat_view=_stage(left,960,true)
	coat_view.frame.custom_minimum_size.y=136
	coat_view.frame.gui_input.connect(_rotate)
	coat_view.frame.mouse_default_cursor_shape=Control.CURSOR_DRAG
	coat_shell=MeshInstance3D.new()
	coat_edges=MeshInstance3D.new()
	coat_view.vp.add_child(coat_shell)
	coat_view.vp.add_child(coat_edges)
	var sweep=host._box(left,false,true,false,14)
	host._label(sweep,"Key light",host.SOFT,13)
	coat_sweep=host._add(sweep,HSlider.new(),true)
	coat_sweep.min_value=-130
	coat_sweep.max_value=130
	coat_sweep.value=-30
	coat_sweep.accessibility_name="Light angle"
	coat_sweep.value_changed.connect(_light_angle)
	host._button(sweep,"Reset view",_reset_coat)
	coat_stats=host._label(left,"",host.MINT,14,true)
	coat_code=host._label(left,"",host.SOFT,13,true)
	var right=_panel(coat_page,host.PANEL,16)
	right.size_flags_stretch_ratio=0.64
	right.custom_minimum_size.x=328
	var inspector=host._add(right,ScrollContainer.new(),true,true)
	inspector.follow_focus=true
	inspector.horizontal_scroll_mode=ScrollContainer.SCROLL_MODE_DISABLED
	var column=host._box(inspector,true,true,true,10)
	var line=host._box(column,false,true,false,10)
	host._label(line,"SURFACE",host.MINT,13)
	coat_target=_choice(line,[],"Object, palette channel or named part")
	coat_target.item_selected.connect(_change_scope)
	coat_summary=host._label(column,"",host.TEXT,18,true)
	var maps=host._box(column,false,true,false,10)
	for label in ["Base color","Normal","ORM"]:
		var card=host._box(maps,true,true,false,4)
		var tile=host._add(card,TextureRect.new(),true)
		tile.expand_mode=TextureRect.EXPAND_IGNORE_SIZE
		tile.stretch_mode=TextureRect.STRETCH_KEEP_ASPECT_COVERED
		tile.custom_minimum_size.y=96
		tile.tooltip_text="Red = occlusion, green = roughness, blue = metallic" if label=="ORM" else label
		coat_maps.append(tile)
		if host.pending:tile.custom_minimum_size.y=128
		host._label(card,label,host.SOFT,12,true).horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
	coat_properties=host._label(column,"",host.SOFT,13,true)
	coat_properties.text_overrun_behavior=TextServer.OVERRUN_NO_TRIMMING
	coat_properties.custom_minimum_size.y=46
	coat_properties.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
	column.add_child(HSeparator.new())
	host._label(column,"COLLISION",host.MINT,13)
	coat_physics=host._label(column,"",host.TEXT,14,true)
	coat_physics.text_overrun_behavior=TextServer.OVERRUN_NO_TRIMMING
	coat_physics.custom_minimum_size.y=46
	coat_physics.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
	coat_review=host._box(column,true,true,true,8)
	coat_review.add_child(HSeparator.new())
	host._label(coat_review,"MATERIAL ASSIGNMENTS",host.MINT,13)
	coat_layers=host._add(coat_review,Tree.new(),true,true)
	coat_layers.hide_root=true
	coat_layers.columns=2
	coat_layers.select_mode=Tree.SELECT_ROW
	coat_layers.allow_reselect=true
	coat_layers.accessibility_name="Inspect material assignments"
	coat_layers.add_theme_constant_override("v_separation",14)
	coat_layers.add_theme_stylebox_override("panel",host._skin(host.INK,6,9,6))
	for state in ["selected","selected_focus"]:
		coat_layers.add_theme_stylebox_override(state,host._skin(Color("214943"),5,4,4))
	coat_layers.custom_minimum_size.y=146
	coat_layers.item_selected.connect(_selected_layer)
	coat_draft=host._box(column,true,true,true,8)
	coat_draft.add_child(HSeparator.new())
	host._label(coat_draft,"ENGLISH DRAFT",host.MINT,13)
	var options=host._box(coat_draft,false,true,false,10)
	coat_action=_choice(options,[],"Draft action")
	coat_kind=_choice(options,PATTERN_CHOICES.map(func(p):return p.capitalize()),"Material")
	coat_action.item_selected.connect(_change_draft)
	coat_kind.item_selected.connect(_change_draft)
	coat_text=host._add(coat_draft,TextEdit.new(),true,true)
	coat_text.custom_minimum_size.y=105
	coat_text.wrap_mode=TextEdit.LINE_WRAPPING_BOUNDARY
	coat_text.editable=false
	coat_text.accessibility_name="Suggested command"
	host._entry(coat_text)
	coat_text.add_theme_color_override("font_readonly_color",host.TEXT)
	coat_text.add_theme_constant_override("line_spacing",5)
	var buttons=host._box(coat_draft,false,true)
	coat_try=host._button(buttons,"Try here",_try_coat)
	coat_try.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	coat_send=host._button(buttons,"Send to English",_send_coat,true)
	coat_send.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	_light_angle(-30)

func _reset_coat():
	coat_sweep.value=-30
	_reset()

func _light_angle(value):
	var lamp=coat_view.lights[0]
	lamp.rotation_degrees=Vector3(-24,value,0)
	lamp.light_energy=1.36
	coat_view.lights[1].light_energy=0.94
	coat_view.camera.environment.ambient_light_energy=0.54
	coat_view.vp.render_target_update_mode=SubViewport.UPDATE_ONCE

func _scope_key():
	return coat_target.get_item_metadata(coat_target.selected)

func _chosen_part(spec,key):
	if key.begins_with("part:"):
		for part in spec.design.parts:
			if part.name.to_lower()==key.substr(5):return part
	return {}

func _change_scope(_index=0):
	var spec=coat_item.obj.mesh
	var key=_scope_key()
	var actions=["Apply material","Custom material"]
	if spec.kind=="assembly":actions.append("Layer materials")
	if spec.get("surfaces",{}).has(key):
		if spec.surfaces[key].pattern!="source":actions.append("Change roughness")
		actions.append("Clear material")
	for detail in ["Near","Mid","Far"]:
		if spec.get("collision",{}).get("level",-1)!=2-BANDS.find(detail):
			actions.append("Fit collision  /  "+detail)
	if spec.has("collision"):
		if key.begins_with("part:"):
			actions.append("Include part" if key.substr(5) in spec.collision.get("exclude",[]) else "Exclude part")
		actions.append("Box collision")
	if spec.locked:actions=["Unlock design"]
	coat_action.clear()
	for action in actions:coat_action.add_item(action)
	coat_action.select(0)
	_change_draft()

func _change_draft(_index=0):
	var spec=coat_item.obj.mesh
	var key=_scope_key()
	var part=_chosen_part(spec,key)
	var id="props."+coat_item.id
	var target=id
	if part:target="part %s of %s"%[part.name,id]
	elif key!="all":target="the %s of %s"%[key,id]
	var action=coat_action.get_item_text(coat_action.selected)
	var command=""
	coat_kind.visible=action in ["Apply material","Custom material"]
	if action.begins_with("Fit collision"):
		command="Use fitted collision for %s at %s detail."%[id,action.get_slice("  /  ",1).to_lower()]
	else:
		match action:
			"Apply material","Custom material":
				var suffix="" if action=="Apply material" else " with seed 4 and resolution 128 and roughness 0.4 and metallic 0.8 and tiles 2 and rotation 45 and relief 1 and tint #6688cc"
				command="Apply %s material to %s%s."%[PATTERN_CHOICES[coat_kind.selected],target,suffix]
			"Layer materials":
				var lines=[]
				var layers=spec.get("surfaces",{})
				for rule in [["all","oak",id],["body","enamel","the body of "+id],["trim","brass","the trim of "+id]]:
					if layers.get(rule[0])!={"pattern":rule[1]}:
						lines.append("Apply %s material to %s."%[rule[1],rule[2]])
				if part and layers.get(key)!={"pattern":"steel"}:lines.append("Apply steel material to %s."%target)
				if not lines:lines.append("Apply copper material to %s."%target)
				command="\n".join(lines)
			"Change roughness":
				var value="0.7" if is_equal_approx(float(spec.surfaces[key].get("roughness",0)),0.3) else "0.3"
				command="Set the material roughness of %s to %s."%[target,value]
			"Clear material":command="Clear the material of %s."%target
			"Include part":command="Include part %s in collision on %s."%[part.name,id]
			"Exclude part":command="Exclude part %s from collision on %s."%[part.name,id]
			"Box collision":command="Use box collision for %s."%id
			"Unlock design":command="Unlock the design of %s."%id
	coat_text.text=(coat_base+"\n"+command).strip_edges()
	coat_text.set_caret_line(coat_text.get_line_count()-1)
	coat_trial={}
	_update_surface()

func _try_coat():
	if host.pending:return
	if coat_trial:
		coat_trial={}
	else:
		var plan=host.English.plan(coat_text.text,source,host.focus)
		var result=host.Store.apply(source,plan)
		if result.has("error"):
			_notice(result.error)
			return
		coat_trial=result.world.props[coat_item.id]
		var collision="collision" in coat_action.get_item_text(coat_action.selected) or coat_action.get_item_text(coat_action.selected) in ["Include part","Exclude part"]
		coat_display.select(1 if collision else 0)
	_update_surface()

func _send_coat():
	if host.pending:return
	_prefill(coat_text.text,{} if coat_base else coat_item)

func _update_surface():
	title_bar.text="LOCAL TRIAL" if coat_trial else coat_original_title
	coat_try.text="Revert trial" if coat_trial else "Try here"
	notice.text="Drag to orbit and scroll to zoom. Try here previews a single draft. Send to English to edit, preview and save."
	if host.pending:notice.text="Read-only review. Return to the scene to apply or discard."
	elif coat_trial:notice.text="Local trial only. Reverting or changing the draft restores the original. Send to English to continue."
	notice.tooltip_text=notice.text
	host._font(notice,13,host.MINT if coat_trial else host.SOFT)
	var spec=coat_trial.mesh if coat_trial else coat_item.obj.mesh
	var layers=spec.get("surfaces",{})
	var key=_scope_key()
	var part=_chosen_part(spec,key)
	var slot=key
	if part and not layers.has(slot):slot=part.channel
	if not layers.has(slot):slot="all"
	if coat_review.visible:
		coat_layers.deselect_all()
		for item in coat_layers.get_root().get_children():
			if coat_target.get_item_metadata(item.get_metadata(0))==slot:
				coat_layers.set_block_signals(true)
				item.select(0)
				coat_layers.set_block_signals(false)
				coat_layers.scroll_to_item(item)
				break
	var rule=layers.get(slot,{})
	var images=Coating.images(rule) if rule else {}
	for i in coat_maps.size():
		var tile=coat_maps[i]
		tile.get_parent().get_parent().visible=not images.is_empty()
		tile.texture=ImageTexture.create_from_image(images[Coating.MAPS[i]]) if images else null
	if images:
		var label="Part" if slot.begins_with("part:") else ("Whole object" if slot=="all" else slot.capitalize())
		coat_summary.text="%s    /    %s    ·    %d px"%[rule.pattern.capitalize(),label,images.albedo.get_width()]
		var rough=str(rule.get("roughness","map"))
		var metal=str(rule.get("metallic","map"))
		coat_properties.text="Roughness  %s    /    Metallic  %s\nTiles  %s    /    Rotation  %s°    /    Relief  %s"%[rough,metal,rule.get("tiles",1),rule.get("rotation",0),rule.get("relief",1)]
		if rule.has("credit"):coat_properties.text+="\n"+rule.credit
	else:
		coat_summary.text="Palette    /    "+spec.palette.capitalize()
		coat_properties.text="No material assigned here. A part uses its own material first, then its channel and finally the whole object."
	coat_properties.tooltip_text=coat_properties.text
	coat_summary.tooltip_text=coat_summary.text
	var shape_key=JSON.stringify(spec.get("collision",{}))
	if coat_shape!=shape_key:
		coat_shape=shape_key
		_generate_shape(spec)
	_show_view()

func _show_view(_index=0):
	if not coat_item:return
	var obj=coat_trial if coat_trial else coat_item.obj
	var mode=coat_display.selected
	var band=2-coat_distance.selected
	if mode==3:
		obj=obj.duplicate(true)
		obj.mesh.erase("surfaces")
	_model(coat_view,obj,band)
	coat_view.model.visible=mode!=2
	coat_sweep.editable=mode!=2
	coat_shell.visible=mode==2
	coat_edges.visible=mode==1
	var surfaces=coat_view.model.mesh.get_surface_count()
	var tris=Atelier.count(obj.mesh,band)
	coat_stats.text="%s   /   %d visible tris   /   %d draw surfaces   /   %d assignments"%[BANDS[2-band],tris,surfaces,obj.mesh.get("surfaces",{}).size()]
	if mode in [1,2]:
		var kind="Fitted" if obj.mesh.has("collision") else "Box"
		coat_stats.text="Collision   /   %s   /   %d triangles%s"%[kind,coat_faces.size()/3,"   ·   box visualization" if kind=="Box" else ""]
	coat_stats.tooltip_text=coat_stats.text
	var realized=coat_trial if coat_trial else coat_item.obj
	var render_size=coat_view.model.mesh.get_aabb().size*float(realized.get("scale",1))
	coat_code.text="props.%s   /   %.2f × %.2f × %.2f m   /   %s"%[coat_item.id,render_size.x,render_size.y,render_size.z,"Locked" if realized.mesh.locked else "Static prop"]

# Per-triangle barycentric coordinates draw the actual edges without relying
# on editor-only wireframe modes. Only the overlay receives a depth offset.
const GUIDE_SHADER="""
shader_type spatial;
render_mode unshaded, cull_disabled;
varying vec3 edge;
void vertex() {
	int corner = VERTEX_ID % 3;
	edge = corner == 0 ? vec3(1.,0.,0.) : (corner == 1 ? vec3(0.,1.,0.) : vec3(0.,0.,1.));
	// OFFSET
}
void fragment() {
	vec3 pixels = edge / max(fwidth(edge),vec3(0.00001));
	float wire = 1. - smoothstep(0.0,1.3,min(pixels.x,min(pixels.y,pixels.z)));
	vec3 facing = normalize(cross(dFdx(VERTEX), dFdy(VERTEX)));
	float brightness = .36 + .64 * abs(dot(facing,normalize(vec3(.5,.8,.55))));
	ALBEDO = mix(vec3(.11,.36,.42)*brightness,vec3(.25,1.,.73),wire);
	// ALPHA
}
"""

func _shape_material(overlay):
	var shader=Shader.new()
	shader.code=GUIDE_SHADER.replace("// OFFSET","VERTEX.xyz += normalize((inverse(MODELVIEW_MATRIX) * vec4(0.,0.,1.,0.)).xyz) * .0008;" if overlay else "").replace("// ALPHA","ALPHA = .09 + wire * .85;" if overlay else "")
	var mat=ShaderMaterial.new()
	mat.shader=shader
	return mat

func _generate_shape(spec):
	var fit=spec.get("collision",{})
	if fit:
		coat_faces=Atelier.collision_faces(spec)
		coat_physics.text="Fitted   /   %s detail   /   %d triangles"%[BANDS[2-int(fit.level)],coat_faces.size()/3]
		if fit.has("exclude"):coat_physics.text+="\nExcluded   ·   "+", ".join(fit.exclude)
	else:
		var box=BoxMesh.new()
		box.size=Vector3(spec.size[0],spec.size[1],spec.size[2])
		coat_faces=box.get_faces()
		for i in coat_faces.size():coat_faces[i]+=Vector3.UP*box.size.y*0.5
		coat_physics.text="Box   /   One solid volume\nFitting triangles can preserve gaps in a static object."
	var arrays=[]
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX]=coat_faces
	var mesh=ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays)
	coat_shell.mesh=mesh
	coat_edges.mesh=mesh
	if not coat_shell.material_override:
		coat_shell.material_override=_shape_material(false)
		coat_edges.material_override=_shape_material(true)
