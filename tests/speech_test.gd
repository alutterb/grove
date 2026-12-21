extends "res://tests/walk_test.gd"
## The editor may synthesize locally. The exported game only sees audio data.
const Speech = preload("res://runtime/speech.gd")
const Bake = preload("res://addons/grove/bake.gd")
const English = preload("res://addons/grove/english.gd")
const Brief = preload("res://addons/grove/brief.gd")
const Pack = preload("res://addons/grove/pack.gd")
const Store = preload("res://addons/grove/workspace.gd")
const SOURCE = """Disable combat, inventory, journal and progression.
Add an actor named Ada at (-1, 4).
Add an actor named Sol at (1, 4).
Rig Ada as a traveler. Rig Sol as a tall pilot.
Give Ada a bright voice. Set Ada's speaking speed to 1.1.
Set Ada's voice pitch to 0.95. Set Ada's voice volume to -3 dB.
Give Sol a deep voice.
Add a line named Welcome for Ada: "The river rose overnight."
Add a line named Reply for Sol: "We can wait or find another crossing."
Add a line named Return for Ada: "Follow the road east."
Add a choice "Ask Sol" to Welcome if ready is false then set ready true -> Reply.
Add a choice "Which way?" to Welcome if ready is true -> Return.
Add a choice "Thanks" to Reply."""
var generated := []

func _clear_cache() -> void:
	for key in generated:
		var path=Speech.CACHE+key+Speech.EXT
		if FileAccess.file_exists(path): DirAccess.remove_absolute(path)

func _cleanup() -> void:
	super._cleanup()
	_clear_cache()
	for suffix in [".pck",".pck.grove-tmp"]:
		if FileAccess.file_exists(slot+suffix): DirAccess.remove_absolute(slot+suffix)

func _has_flite() -> bool:
	var log=[]
	return OS.execute("ffmpeg",["-hide_banner","-filters"],log,true)==0 and " flite " in "".join(log)

func _remember(world:Dictionary):
	for id in world.dialogue:
		var spec=Speech.describe(world,id)
		if spec.is_empty(): continue
		if not FileAccess.file_exists(Speech.CACHE+spec.key+Speech.EXT) and not generated.has(spec.key):
			generated.append(spec.key)

func _run() -> void:
	var w=Store.blank()
	var result=Brief.compile(SOURCE,w)
	if result.has("error"):
		push_error(result.error)
		quit(1)
		return
	var world:Dictionary=result.world
	var f=FileAccess.open(slot+".tmp",FileAccess.WRITE)
	f.store_string(Store.encode(world))
	f.close()
	game=Game.new()
	game._world_path=slot+".tmp"
	root.add_child(game)
	await _wait(4)
	_check(w.actors.is_empty() and w.dialogue.is_empty(),"Brief is isolated")
	_check(world.actors.ada.voice=={"profile":"bright","speed":1.1,"pitch":0.95,"volume":-3.0},"Speak controls")
	_check(world.actors.sol.voice.profile=="deep" and not true in world.modules.values(),"Voice-only world")
	for profile in Speech.VOICES:
		_check(Speech.validate({"profile":profile})=="","Valid profile "+profile)
	for spec in [null,"bright",{},{"profile":"missing"},{"profile":"calm","pitch":NAN},{"profile":"bright","volume":"10"}]:
		_check(Speech.validate(spec)!="","Unplayable voice")
	for spec in [{"profile":"calm","speed":0.1},{"profile":"warm","speed":2},{"profile":"deep","volume":7},{"profile":"warm","unknown":1}]:
		_check(Speech.validate(spec)=="","Custom voice")
	for command in ["Give Sol a velvet voice"]:
		_check(English.plan(command,world).has("ops"),"Keep "+command)
	for command in ["Set Sol's voice pitch to 2.0"]:
		_check(English.plan(command,world).has("ops"),"Keep "+command)
	for command in ["Set Sol's voice volume to 0.8x", "Give ghost a deep voice"]:
		_check(English.plan(command,world).has("error"),"Reject "+command)
	var edit=English.plan("Give it a calm voice\nAssign the speaker of Reply to Ada",world,{"table":"actors","id":"ada"})
	var patched=Store.apply(world,edit)
	_check(patched.has("world") and patched.world.dialogue.reply.speaker=="ada" and patched.world.actors.ada.voice.speed==1.1,"Keep neighboring settings")
	patched=Store.apply(world,English.plan("Remove Ada's voice",world))
	_check(patched.has("world") and not patched.world.actors.ada.has("voice"),"Remove voice only")
	var silent=world.duplicate(true)
	silent.actors.sol.erase("voice")
	_check(not game.speech.play_line(silent,"reply") and game.speech.duration()==0,"Accessible silent fallback")
	var first=Speech.describe(world,"welcome")
	var voice=world.actors.ada.voice.duplicate(true)
	voice.volume=2
	_check(first.key==Speech.key_for(voice,first.text),"Mix changes reuse PCM")
	voice.pitch=1.2
	_check(first.key!=Speech.key_for(voice,first.text),"Pitch changes invalidate PCM")
	_check(first.key!=Speech.key_for(first.voice,"Edited text"),"Text changes invalidate PCM")
	if not _has_flite():
		print("Speech • %d checks, %d failures. FFmpeg flite unavailable, live synthesis skipped."%[checks,int(failed)])
		_cleanup()
		game.free()
		quit(int(failed))
		return
	_remember(world)
	var prep=Bake.prepare(world)
	_check(prep.get("lines")==3 and prep.get("bytes",0)>0,"Render the English scene "+str(prep))
	var repeat=Bake.prepare(world)
	_check(repeat.cached==3 and repeat.created==0 and prep.bytes==repeat.bytes,"Unchanged lines all hit cache")
	var variant=world.duplicate(true)
	variant.dialogue.reply.text="Turn to the west. Don't read [x] as a road sign."
	_remember(variant)
	var revised=Bake.prepare(variant)
	_check(revised.get("lines")==3 and revised.cached>=2,"Only a changed line needs rendering")
	var duplicate=world.duplicate(true)
	duplicate.dialogue.duplicate_line=world.dialogue.reply.duplicate(true)
	var reuse=Bake.prepare(duplicate)
	_check(reuse.cached==3 and reuse.lines==4,"Repeated lines share a single recording")
	var bytes=Speech.lookup(first.key)
	_check(bytes.size()>8000 and bytes!=Speech.lookup(Speech.describe(world,"reply").key),"Distinct rendered signals")
	var bad=Speech.encode(first.key,bytes)
	bad[bad.size()-1]^=1
	var temp=slot+"."
	var filename=temp+first.key+Speech.EXT
	var corrupt=FileAccess.open(filename,FileAccess.WRITE)
	corrupt.store_buffer(bad)
	corrupt.close()
	_check(Speech.read_clip(first.key,temp).is_empty(),"Reject a changed sample")
	DirAccess.remove_absolute(filename)
	await _use("actors","ada",1.35)
	var speech=game.speech
	_check(speech.speaker=="ada" and speech.playing() and speech.line=="welcome","Correct first speaker")
	_check(game.hud.choice_indices==[0] and speech.duration()==float(bytes.size())/(2*Speech.RATE),"Subtitle, timing and visible choice")
	var low=1.0
	var high=0.0
	for i in 100:
		var energy=speech.mouth_at(speech.duration()*i/100.0)
		low=minf(low,energy)
		high=maxf(high,energy)
	_check(low<0.05 and high>0.4 and speech.mouth_at(speech.duration())==0.0,"Jaw motion follows the actual clip")
	# The dummy mixer advances on wall time even at fixed rendering FPS.
	var skeleton=game.actors.ada.get_node("Skeleton3D")
	var jaw=skeleton.find_bone("Mouth")
	var moved=false
	for i in 120:
		OS.delay_msec(10)
		await process_frame
		if skeleton.get_bone_pose_scale(jaw).y > 1.15:
			moved=true
			break
	_check(moved and speech.elapsed()>0.0,"Live mixer drives the speaking character's jaw")
	_check(game.hud.speech_meter.visible and game.hud.speech_meter.value>0.0,"Subtitle progress follows actual playback")
	var old_stream=speech._player.stream
	await _choose(1,"reply")
	_check(speech.playing() and speech.speaker=="sol" and speech._player.stream!=old_stream,"Interrupt the first speaker immediately")
	_check(game.quicksave(slot)=="","Save during speech")
	await _tap(KEY_ESCAPE)
	_check(not speech.playing() and speech.speaker=="" and speech.level()==0,"Closing a scene cancels the clip")
	_check(game.quickload(slot)=="" and speech.playing() and speech.speaker=="sol" and speech.line=="reply","Restore speaker on reload")
	await _tap(KEY_ESCAPE)
	await _use("actors","ada",1.35)
	_check(game.hud.choice_indices==[1],"Persisted signal shows alternate response")
	await _choose(1,"return")
	_check(speech.line=="return" and speech.playing(),"Alternate voiced route")
	await _tap(KEY_ESCAPE)
	var issue=Pack.build(world,ProjectSettings.globalize_path(slot+".pck"))
	_check(issue=="","Build voiced game pack "+issue)
	_check(ProjectSettings.load_resource_pack(ProjectSettings.globalize_path(slot+".pck")),"Mount exported pack")
	_check(Speech.read_clip(first.key,Speech.RESOURCE)==bytes,"Identical audio supplied by game pack")
	_check(Speech.read_clip(Speech.describe(variant,"reply").key,Speech.RESOURCE).is_empty(),"Unused recording omitted")
	_clear_cache()
	_check(speech.play_line(world,"welcome") and speech.playing(),"Replay after removing test-only user cache")
	speech.stop_line()
	_cleanup()
	game.free()
	# Let the audio server retire the final mixer voice even at fixed FPS.
	for i in 10:
		OS.delay_msec(10)
		await process_frame
	print("Speech • FFmpeg Flite, %d recorded lines, %d bytes, multi-actor branch and packed playback, %d checks, %d failures"%[prep.lines,prep.bytes,checks,int(failed)])
	quit(int(failed))
