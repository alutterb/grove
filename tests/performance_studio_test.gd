extends SceneTree
## Open the shipped brief in Studio. Review shared audio, change direction and
## compare the same sound at the same sample. --capture logs the actual
## frame and clip keys for muxing exact original PCM in an offline recording.
const Studio=preload("res://addons/grove/studio.gd")
const Store=preload("res://addons/grove/workspace.gd")
const Brief=preload("res://addons/grove/brief.gd")
const Speech=preload("res://runtime/speech.gd")
const FPS=24
var capture="--capture" in OS.get_cmdline_user_args()
var desk
var path="user://faces-%d-%d.json"%[OS.get_process_id(),Time.get_ticks_usec()]
var events={}
var audio=[]
var checks=0
var failures=0
var clock=0
var shapes={}

func check(ok:bool,label:String)->bool:
	checks+=1
	if not ok:
		failures+=1
		push_error(label+" · "+desk.note.text)
	return ok

func tick(frames:int):
	for i in frames if capture else mini(3,frames):
		await process_frame
		clock+=1

func mark(tag:String):
	events[tag]=clock
	print(tag," at ",clock)

func _init(): run.call_deferred()
func run():
	Store.export_world(Store.blank(),path)
	desk=Studio.new()
	desk.db=Store.new(path)
	root.add_child(desk)
	desk.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	await tick(5)
	await trial()
	desk.free()
	# Allow the asynchronous mixer to retire its final stopped playbacks.
	for i in 20:
		if not capture:OS.delay_msec(12)
		await process_frame
	for suffix in ["",".bak"]:
		if FileAccess.file_exists(path+suffix):DirAccess.remove_absolute(path+suffix)
	print("VOICE_UI ",JSON.stringify({"checks":checks,"failures":failures,"draws":Engine.get_frames_drawn(),"events":events,"clips":audio,"shapes":shapes.keys()}))
	print("Performance Studio · %d checks, %d failures"%[checks,failures])
	quit(int(failures>0))

func show(words:String,wait:=42):
	desk.input.text=words
	desk.input.emit_signal("text_changed")
	await tick(wait)
	desk._submit()
	await tick(1)

func clip(tag:String):
	var review=desk.performance
	var take=review.row
	var info=Speech.recording(review.world,take.id,take.index)
	var duration=review.speech.duration()
	if not check(review.speech.has_phones() and duration>1,"verified timing on "+tag):return
	mark(tag)
	audio.append({"id":take.id,"frame":clock,"key":info.key,"duration":duration})
	var peak=0.0
	var error=0.0
	var n=ceili(duration*FPS)
	for i in n:
		# Scrubbing samples directly keeps a software offline movie independent
		# of wall time on a loaded machine. The packed test uses the live mixer.
		review.seek(i/float(FPS))
		shapes[review.last_shape.shape]=true
		var jaw=review.actor.get_node("Skeleton3D/Face").get_blend_shape_value(0)
		peak=maxf(peak,jaw)
		error=maxf(error,absf(jaw-review.last_shape.openness))
		if capture:await tick(1)
	check(peak>0.5 and error<0.0001,"sample-synchronous blend weights")
	review.seek(duration)
	check(review.last_shape.shape=="rest","rest at clip end")
	await tick(11)

func select_sound(tag:String,shape:String):
	var panel=desk.performance
	var start=0
	for cue in panel.strip.events:
		if Speech.Phones.SHAPES[cue[1]]==shape:
			panel.seek((cue[0]+start)/(2.0*Speech.RATE))
			mark(tag)
			check(panel.last_shape.shape==shape,"land on "+shape)
			return
		start=cue[0]
	check(false,"Missing "+shape+" in "+tag)

func trial():
	var compiled=Brief.compile(FileAccess.get_file_as_string("res://examples/night_signal.brief.txt"),Store.blank())
	desk._preview(compiled.world,{},[],true)
	if not check(desk.pending.get("world",{}).get("title")=="Night Signal" and not desk.db.world.actors,"review optional sample"):return
	desk.stage.pivot=Vector3(0.65,1.29,1)
	desk.stage.radius=3.10
	desk.stage.pitch=0.035
	desk.stage._pose()
	mark("sample")
	await tick(55)
	desk._accept()
	mark("review")
	await show("Review performance for Signal.")
	if not check(desk.performance!=null,"English review"):return
	var panel=desk.performance
	var initial=desk.db.revision
	panel.seek(0)
	check(panel.takes.size()==4 and panel.row.id=="signal","base and alternate takes listed")
	check(panel.strip.peaks.size()>500 and panel.strip.events.size()>10,"nonempty waveform and timings")
	await clip("worried")
	select_sound("closed","closed")
	await tick(34)
	var before=panel.time
	panel.step(1)
	check(panel.time>before,"step one sound")
	panel.step(-1)
	check(absf(panel.time-before)<0.0001,"reversible phone stepping")
	select_sound("round","pucker")
	await tick(36)
	panel._compare()
	mark("neutral")
	check(panel.eyes.text.begins_with("Neutral") and desk.db.revision==initial,"compare without editing")
	await tick(39)
	panel._compare()
	mark("direction")
	await tick(35)
	panel._speed(0.5)
	check(not panel.running and panel.rate==0.5,"slow playback while paused")
	panel._speed(1)
	panel.restart()
	check(panel.running and panel.time==0,"restart from paused")
	panel.pause()
	check(not panel.running,"pause")
	panel.dismiss()
	await tick(3)
	mark("edit")
	await show("Give Signal a surprised expression at 85 percent.",49)
	if not check(not desk.pending.is_empty() and desk.pending.diff.size()==1,"single expression edit"):return
	check(desk.db.world.dialogue.signal.expression.mood=="worried","pending review isolated")
	desk._follow("performance")
	panel=desk.performance
	panel.select_take(panel.takes.find_custom(func(r):return r.id=="signal" and r.index==-1))
	panel.seek(0)
	check(panel.change.disabled and panel.acting.mood=="surprised","review pending direction")
	await clip("surprised")
	check(audio[0].key==audio[1].key,"same clip for both directions")
	panel.dismiss()
	desk._accept()
	await tick(3)
	desk._file_command(38)
	panel=desk.performance
	panel.select_take(panel.takes.find_custom(func(r):return r.id=="reply"))
	panel.seek(0)
	check(panel.row.who=="bruno","speaker switch")
	await clip("reply")
	panel.select_take(panel.takes.find_custom(func(r):return r.id=="home"))
	panel.seek(0)
	var pc=panel.speech.cues()
	for i in panel.languages.item_count:
		if panel.languages.get_item_text(i)=="es":panel.languages.select(i)
	panel._caption()
	check("Bienvenido" in panel.line.text and panel.speech.cues()==pc,"Spanish subtitle, English timing")
	await clip("happy")
	select_sound("smile","closed")
	await tick(42)
	panel.select_take(panel.takes.find_custom(func(r):return r.index==0))
	check(panel.line.text.begins_with("Todos") and panel.speech.has_phones(),"alternate line preview")
	panel.seek(0.75)
	mark("alternate")
	await tick(36)
	panel.dismiss()
	desk._history(true)
	check(desk.db.revision==initial,"undo expression edit")
	desk._history(false)
	check(desk.db.world.dialogue.signal.expression.mood=="surprised","redo")
	mark("end")
