@tool
extends PanelContainer
## Read-only motion review. Give each model a private stage and a shared
## metre scale. The preview never mutates actor records, play state or history.
const Art=preload("res://runtime/art.gd")
const Rig=preload("res://runtime/rig.gd")
const Retarget=preload("res://runtime/retarget.gd")
const English=preload("res://addons/grove/english.gd")
const INK=Color("0d1419")
const ACCENTS=[Color("83e5c6"),Color("ffbd79"),Color("9ac5ff")]
const VIEWS={"Front":0.0,"Side":PI*0.5,"Back":PI,"Orbit":0.0}
var models=[]
var cameras=[]
var clock:=0.0
var angle:=0.0
var rate:=1.0
var playing:=true
var orbit:=false
var view:OptionButton
var toggle:Button
var readout:Label
var host
var total:=0
var previous:Control

static func parse(request:String,w:Dictionary,focus:Dictionary)->Dictionary:
	if "\n" in request or request.length()>400: return {}
	var m=RegEx.create_from_string(r"(?i)^(?:compare (?:the )?(?:rigs? (?:of |for )?|actors? )?|preview (?:the )?rigs? (?:of |for )?)(.+?)(?: (?:from the |in )?(front|side|back|orbit)(?: view)?)?\.?$").search(request)
	if not m: return {}
	var compiler=English.Compiler.new()
	compiler.draft=w
	compiler.here=focus
	var ids=[]
	var names=RegEx.create_from_string("(?i)\\s+(?:and|with|to|versus|vs\\.?)\\s+|,\\s*(?:and )?").sub(m.get_string(1),"\n",true)
	for label in names.split("\n"):
		var ref=compiler._find(["actors"],label)
		if ref.is_empty(): return {"error":compiler.issue}
		if not w.actors[ref.id].has("rig"): return {"error":"Rig "+w.actors[ref.id].name+" before comparing."}
		if ref.id in ids: return {"error":"Choose different actors."}
		ids.append(ref.id)
	if ids.size()>3: return {"error":"Compare up to three actors at once."}
	return {"ids":ids,"view":m.get_string(2).capitalize() if m.get_string(2) else "Front"}

func open(editor,w:Dictionary,ids:Array,direction:="Front"):
	host=editor
	previous=get_viewport().gui_get_focus_owner()
	mouse_filter=Control.MOUSE_FILTER_STOP
	add_theme_stylebox_override("panel",host._skin(INK,0,18,16))
	var body=host._box(self,true,true,true,13)
	var top=host._box(body,false,true,false,12)
	host._label(top,"GROVE",host.MINT,17)
	host._label(top,"  /   Motion review",host.TEXT,19,true)
	host._button(top,"Restart",restart)
	toggle=host._button(top,"Pause",pause)
	view=host._add(top,OptionButton.new())
	host._style_button(view)
	for v in VIEWS: view.add_item(v)
	view.item_selected.connect(func(i):set_view(VIEWS.keys()[i]))
	var close=host._button(top,"Done",dismiss,true)
	var strip=host._box(body,false,true,true,12)
	for i in ids.size():
		var ref:String=ids[i]
		var table="actors"
		var record_id=ref
		if "." in ref:
			table=ref.get_slice(".",0)
			record_id=ref.get_slice(".",1)
		var p:Dictionary=w[table][record_id].duplicate(true)
		if table=="enemies": preload("res://runtime/playable.gd").enemy_art(w,p)
		var r:Dictionary=p.rig
		var accent=ACCENTS[i]
		var n=Rig.triangles(p)
		total+=n
		var panel=host._card(strip,host.PANEL,0,true,true)
		var col=host._box(panel,true,true,true,0)
		var card=host._box(host._card(col,host.PANEL,15),true,true,false,4)
		host._label(card,"%02d     %s     /     %s"%[i+1,r.get("body","regular").to_upper(),r.get("style","traveler").to_upper()],accent,13,true)
		var heading=host._box(card,false,true)
		host._label(heading,p.name,host.TEXT,23,true)
		host._label(heading,"%.2f m"%(Retarget.fit(r).height*1.8),host.SOFT,16)
		_stage(col,p,accent)
		var caption=host._box(host._card(col,host.PANEL,15),true,true,false,5)
		var clip="Idle"
		if r.has("motion"): clip=r.motion.clip.capitalize()+"   ·   "+str(r.motion.speed)+"×"
		if r.get("stance")=="guarded": clip="Guard"
		var row=host._box(caption,false,true)
		host._label(row,clip,accent,17,true)
		host._label(row,"%s   /   %d tris"%[r.get("detail","full").capitalize(),n],host.TEXT,15)
		var item="No accessory"
		if r.has("accessory"): item=r.accessory.item.capitalize()+" on "+r.accessory.socket
		host._label(caption,"Width %d%%    Legs %d%%    ·    %s"%[roundi(100*r.get("width",1)),roundi(100*r.get("leg_ratio",1)),item],host.SOFT,13,true)
	var foot=host._box(body,false,true,false,12)
	readout=host._label(foot,"00.00 s",host.MINT,14)
	host._label(foot,"Shared scale    /    %d triangles    /    Scene contacts excluded"%total,host.SOFT,14,true)
	for speed in [0.25,0.5,1.0,2.0]:
		host._button(foot,str(speed)+"×",_speed.bind(speed))
	close.grab_focus()
	set_view(direction)
	restart()

func _stage(col,p:Dictionary,accent:Color):
	var box=host._add(col,SubViewportContainer.new(),true,true)
	box.stretch=true
	var vp=SubViewport.new()
	vp.own_world_3d=true
	vp.msaa_3d=Viewport.MSAA_2X
	vp.render_target_update_mode=SubViewport.UPDATE_WHEN_VISIBLE
	box.add_child(vp)
	var camera=Camera3D.new()
	cameras.append(camera)
	camera.projection=Camera3D.PROJECTION_ORTHOGONAL
	camera.size=2.55
	var environment=Environment.new()
	environment.background_mode=Environment.BG_COLOR
	environment.background_color=Color("23353e")
	environment.ambient_light_source=Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color=Color("dcebf2")
	environment.ambient_light_energy=0.73
	camera.environment=environment
	vp.add_child(camera)
	var lamp=DirectionalLight3D.new()
	lamp.rotation_degrees=Vector3(-43,-34,0)
	lamp.light_color=Color("fff2e2")
	lamp.light_energy=1.06
	lamp.shadow_enabled=true
	lamp.directional_shadow_max_distance=12
	vp.add_child(lamp)
	var bounce=DirectionalLight3D.new()
	bounce.rotation_degrees=Vector3(-30,132,0)
	bounce.light_color=accent
	bounce.light_energy=1.3
	vp.add_child(bounce)
	var base=MeshInstance3D.new()
	var floor_disc=CylinderMesh.new()
	floor_disc.top_radius=0.65
	floor_disc.bottom_radius=0.65
	floor_disc.height=0.05
	var stone=StandardMaterial3D.new()
	stone.albedo_color=Color("354851")
	floor_disc.material=stone
	base.mesh=floor_disc
	base.position.y=-0.025
	vp.add_child(base)
	var edge=MeshInstance3D.new()
	var rim=TorusMesh.new()
	rim.inner_radius=0.633
	rim.outer_radius=0.646
	var line=StandardMaterial3D.new()
	line.shading_mode=BaseMaterial3D.SHADING_MODE_UNSHADED
	line.albedo_color=accent
	rim.material=line
	edge.mesh=rim
	vp.add_child(edge)
	var model=Art.new().actor(p)
	vp.add_child(model)
	models.append(model)

func set_view(direction:String):
	orbit=direction=="Orbit"
	view.select(VIEWS.keys().find(direction))
	angle=VIEWS[direction]
	_draw_pose()

func pause():
	playing=not playing
	toggle.text="Pause" if playing else "Resume"

func _speed(speed:float):
	rate=speed
	_draw_pose()

func restart():
	clock=0
	for model in models:
		var rig=model.get_meta("grove_rig")
		rig.last_time=-1
		rig.guard_weight=1.0 if rig.spec.get("stance")=="guarded" else 0.0
	_draw_pose()

func _draw_pose():
	if not is_instance_valid(readout): return
	readout.text="%.2f s   ·   %s×"%[clock,str(rate)]
	for i in models.size():
		var camera:Camera3D=cameras[i]
		# Keep actors at the same scale even in narrow editor docks.
		var size=camera.get_viewport().size
		camera.size=maxf(2.55,2.05*size.y/maxf(size.x,1))
		var center=Vector3.UP*1.07
		camera.position=center+Vector3(5*sin(angle),0.48,5*cos(angle))
		camera.look_at(center)
		Rig.animate(models[i],clock,false,false)

func _process(dt:float):
	if playing: clock+=dt*rate
	if orbit: angle+=dt*0.78
	_draw_pose()

func _input(event:InputEvent):
	if event is InputEventKey and event.pressed:
		if event.keycode==KEY_ESCAPE: dismiss()
		elif event.keycode==KEY_SPACE and not event.echo: pause()
		else: return
		get_viewport().set_input_as_handled()

func dismiss():
	host.lineup=null
	if is_instance_valid(previous): previous.grab_focus()
	hide()
	queue_free()
