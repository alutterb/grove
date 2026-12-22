@tool
extends PanelContainer
## Audition a base or conditional line without changing an active game or a draft.
const Rig=preload("res://runtime/rig.gd")
const Speech=preload("res://runtime/speech.gd")
const Locales=preload("res://runtime/locales.gd")
const English=preload("res://addons/grove/english.gd")
const Bake=preload("res://addons/grove/bake.gd")
const Strip=preload("res://addons/grove/voice_strip.gd")
const Playable=preload("res://runtime/playable.gd")
const GOLD=Color("ffc787")
const VIEWS=["Front","Three-quarter","Profile"]
var host
var previous:Control
var world={}
var takes=[]
var row={}
var actor
var camera=Camera3D.new()
var stage=SubViewport.new()
var speech=Speech.new()
var strip=Strip.new()
var picker=OptionButton.new()
var languages=OptionButton.new()
var toggle:Button
var direct:Button
var change:Button
var eyes:Label
var headline:Label
var line:Label
var stamp:Label
var status:Label
var sound:Label
var shape:Label
var caption:Label
var mood_bar=ProgressBar.new()
var acting={}
var time:=0.0
var yaw:=0.0
var rate:=1.0
var directed:=true
var running:=false
var last_shape={}
var closing=false

static func parse(request:String,w:Dictionary,focus:Dictionary)->Dictionary:
	if "\n" in request or request.length()>360:return {}
	var found=RegEx.create_from_string(r"(?i)^(?:review (?:the )?(?:facial animation|lip sync|performance)(?: for| of)?|preview (?:the )?(?:face|lip sync)(?: for| of)?|audition (?:the )?line) (.+?)\.?$").search(request)
	if not found:return {}
	var compiler=English.Compiler.new()
	compiler.draft=w
	compiler.here=focus
	var ref=compiler._find(["actors","dialogue"],found.get_string(1))
	return {"error":compiler.issue} if not ref else ref

static func candidates(w:Dictionary)->Array:
	var choices=[]
	for id in w.dialogue:
		var source=w.dialogue[id]
		for index in range(-1,source.get("variants",[]).size()):
			var branch=source.variants[index] if index>=0 else {}
			var who=branch.get("speaker",source.get("speaker",""))
			if not w.actors.get(who,{}).has("rig"):continue
			var label=source.get("name",str(id).capitalize())
			if index>=0: label+=" / "+str(branch.id).capitalize()
			choices.append({"id":id,"who":who,"index":index,"label":label})
	return choices

func _selector(parent,options:Array,call:Callable,menu=OptionButton.new()):
	host._add(parent,menu)
	host._style_button(menu)
	menu.fit_to_longest_item=false
	for option in options: menu.add_item(str(option))
	menu.item_selected.connect(call)
	return menu

func open(editor,w:Dictionary,options:Array,start:int):
	host=editor
	world=w
	takes=options
	previous=get_viewport().gui_get_focus_owner()
	mouse_filter=Control.MOUSE_FILTER_STOP
	add_theme_stylebox_override("panel",host._skin(host.INK,0,20,17))
	add_child(speech)
	var body=host._box(self,true,true,true,12)
	var top=host._box(body,false,true,false,12)
	host._label(top,"GROVE",host.MINT,16)
	host._label(top,"/    Performance",host.TEXT,18,true)
	_selector(top,takes.map(func(r):return w.actors[r.who].name+"    /    "+r.label),select_take,picker)
	picker.custom_minimum_size.x=220
	var lang=Locales.available(w)
	_selector(top,lang,func(_i):_caption(),languages)
	languages.visible=lang.size()>1
	languages.custom_minimum_size.x=75
	languages.select(maxi(0,lang.find(Locales.current(w))))
	languages.tooltip_text="Subtitle language. The recording uses the original words."
	_selector(top,VIEWS,func(i):yaw=[0.0,0.69,1.40][i]).custom_minimum_size.x=155
	var done=host._button(top,"Done",dismiss,true,"Esc")
	var main=host._box(body,false,true,true,12)
	_portrait(main)
	var side=host._box(host._card(main,host.PANEL,19,false,true),true,true,true,9)
	side.custom_minimum_size.x=277
	host._label(side,"SPEAKER",host.MINT,12)
	headline=host._label(side,"",host.TEXT,27,true)
	caption=host._label(side,"",host.SOFT,14,true)
	host._add(side,HSeparator.new())
	host._label(side,"EXPRESSION",host.MINT,12)
	eyes=host._label(side,"",host.TEXT,20,true)
	mood_bar.show_percentage=false
	mood_bar.custom_minimum_size.y=6
	mood_bar.add_theme_stylebox_override("background",host._skin(host.LINE,3,0,0))
	mood_bar.add_theme_stylebox_override("fill",host._skin(host.MINT,3,0,0))
	host._add(side,mood_bar,true)
	var bar=host._box(side,false,true)
	direct=host._button(bar,"Hear with neutral face",_compare)
	direct.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	host._add(side,Control.new(),true,true)
	host._label(side,"SOUND    /    MOUTH SHAPE",GOLD,12)
	sound=host._label(side,"",host.TEXT,24,true)
	shape=host._label(side,"",host.SOFT,14,true)
	host._add(side,HSeparator.new())
	status=host._label(side,"",host.SOFT,13,true)
	change=host._button(side,"Edit expression",_edit)
	change.disabled=not host.pending.is_empty()
	var words=host._card(body,host.PANEL,12,true)
	line=host._label(words,"",host.TEXT,19,true)
	line.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
	line.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
	line.max_lines_visible=2
	host._add(body,strip,true)
	strip.scrub.connect(func(t):seek(t,false))
	strip.tooltip_text="Click or drag to see each sound. Arrow keys move between sounds."
	var bottom=host._box(body,false,true,false,9)
	toggle=host._button(bottom,"Pause",pause,true,"Space")
	toggle.custom_minimum_size.x=86
	host._button(bottom,"Restart",restart)
	host._button(bottom,"Previous sound",step.bind(-1),false,"Left arrow")
	host._button(bottom,"Next sound",step.bind(1),false,"Right arrow")
	stamp=host._label(bottom,"",host.MINT,15,true)
	host._label(bottom,"Playback",host.SOFT,13)
	var speed=_selector(bottom,["0.5×","0.75×","1×"],func(i):_speed([0.5,0.75,1.0][i]))
	speed.select(2)
	speed.custom_minimum_size.x=83
	done.grab_focus()
	select_take(start)

func _portrait(main):
	var viewport=host._add(main,SubViewportContainer.new(),true,true)
	viewport.stretch=true
	stage.own_world_3d=true
	stage.msaa_3d=Viewport.MSAA_4X
	stage.render_target_update_mode=SubViewport.UPDATE_WHEN_VISIBLE
	viewport.add_child(stage)
	camera.fov=33
	camera.near=0.04
	var env=Environment.new()
	env.background_mode=Environment.BG_COLOR
	env.background_color=Color("233941")
	env.ambient_light_source=Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color=Color("dfebfc")
	env.ambient_light_energy=0.68
	camera.environment=env
	stage.add_child(camera)
	for light in [[-32.0,-38.0,Color("ffede0"),0.96],[-18.0,130.0,Color("9adfde"),1.7],[-55.0,-142.0,Color("ffc693"),0.8]]:
		var lamp=DirectionalLight3D.new()
		lamp.rotation_degrees=Vector3(light[0],light[1],0)
		lamp.light_color=light[2]
		lamp.light_energy=light[3]
		stage.add_child(lamp)

func _caption():
	if not row: return
	var node=Locales.present(world,row.id,row.index,languages.get_item_text(languages.selected))
	line.text=node.text
	line.tooltip_text=node.text

func select_take(i:int):
	if i<0 or i>=takes.size():return
	speech.stop_line()
	picker.select(i)
	row=takes[i]
	_caption()
	if is_instance_valid(actor): actor.free()
	var person=world.actors[row.who]
	actor=Rig.make(person.merged({"rig":Playable.rig_defaults(person.rig)},true))
	stage.add_child(actor)
	headline.text=person.name
	var node=Locales.present(world,row.id,row.index)
	acting=node.get("expression",person.get("expression",{}))
	directed=true
	var info=Speech.recording(world,row.id,row.index)
	var issue="No recording   ·   subtitles only"
	if info:
		# Bake only the selected take. Localized subtitles keep the source audio.
		var voice_actor={"voice":info.voice}
		var project={"actors":{row.who:voice_actor},"dialogue":{row.id:{"speaker":row.who,"text":info.text}}}
		var baked=Bake.prepare(project)
		if baked.has("error"):issue=baked.error
		elif speech.play_line(project,row.id):issue=""
	caption.text=row.label+"    ·    "+(info.voice.profile.capitalize()+" voice" if info else "Subtitles")
	caption.tooltip_text=caption.text
	strip.load_audio(speech)
	status.text=issue if issue else ("%d timed sounds   ·   %.2f s"%[strip.events.size(),speech.duration()] if speech.has_phones() else "Volume only   ·   no phoneme timing")
	status.tooltip_text=status.text
	seek(0.0,speech.duration()>0)
	_compare_ui()

func _compare():
	directed=not directed
	_compare_ui()
	_pose()

func _compare_ui():
	var mood=acting.get("mood","neutral") if directed else "neutral"
	var amount=0 if mood=="neutral" else roundi(100*acting.get("intensity",1.0))
	eyes.text=str(mood).capitalize()+"    "+str(amount)+"%"
	mood_bar.value=amount
	direct.text="Compare with neutral" if directed else "Restore direction"

func _edit():
	if host.pending:return
	var target=row.id
	dismiss()
	host._select("dialogue",target)
	host._reset_input_mode()
	host.input.text="Give dialogue."+target+" a happy expression at 80 percent."
	host.input.select_all()
	host.input.grab_focus()

func _speed(value:float):
	rate=value
	speech._player.pitch_scale=rate
	seek(time,running)

func seek(t:float,play:=false):
	time=clampf(t,0.0,speech.duration())
	running=play and time<speech.duration()
	speech.seek(time,running)
	toggle.disabled=speech.duration()==0
	toggle.text="Pause" if running else "Play"
	_pose()

func restart():seek(0,true)
func pause():seek(0 if time>=speech.duration() else time,not running)

func step(direction:int):
	if not strip.events:return
	var i=0
	while i<strip.events.size() and strip.events[i][0]<=time*Speech.RATE:i+=1
	i=clampi(i+direction,0,strip.events.size()-1)
	var start=strip.events[i-1][0] if i else 0
	seek((start+strip.events[i][0])/(2.0*Speech.RATE))

func _process(_dt:float):
	if closing or not is_instance_valid(actor):return
	if running:
		time=speech.elapsed()
		if not speech.playing():
			running=false
			toggle.text="Play"
	_pose()

func _pose():
	var rig=actor.get_meta("grove_rig")
	last_shape=speech.face_at(time)
	# The exact same frame is repeatable on a backward seek.
	rig.last_time=-1
	rig.speech_weight=1.0
	Rig.animate(actor,time,false,true)
	Rig.perform(actor,acting if directed and acting else {"mood":"neutral"},last_shape)
	var pivot=rig._joint_pose("Head").origin+Vector3(0,0.103*rig.torso,0.07*rig.height)
	var aspect=stage.size.x/maxf(stage.size.y,1)
	camera.position=pivot+Vector3(sin(yaw),0.025,cos(yaw))*rig.height*maxf(0.99,0.82/maxf(0.25,aspect))
	camera.look_at(pivot)
	sound.text=("%s    /    %s"%[last_shape.phone.to_upper() if last_shape.phone else "—",last_shape.shape.capitalize()])
	shape.text="Lip opening    %d%%"%roundi(100*last_shape.openness)
	stamp.text="  %05.2f  /  %05.2f s"%[time,speech.duration()]
	strip.cursor=time
	strip.queue_redraw()

func _input(event):
	if closing or not event is InputEventKey or not event.pressed:return
	if event.keycode==KEY_ESCAPE:dismiss()
	elif event.keycode==KEY_SPACE and not event.echo:pause()
	elif event.keycode==KEY_RIGHT:step(1)
	elif event.keycode==KEY_LEFT:step(-1)
	else:return
	get_viewport().set_input_as_handled()

func dismiss():
	closing=true
	speech.stop_line()
	host.performance=null
	if is_instance_valid(previous):previous.grab_focus()
	hide()
	queue_free()
