extends SceneTree
## Run as an external script after --main-pack. All res:// references resolve inside the PCK.
var failed := false

func check(condition:bool, label:String) -> void:
	if not condition:
		failed=true
		push_error(label)

func _init() -> void:
	call_deferred("_run")

func _run() -> void:
	check(not FileAccess.file_exists("res://grove.agents.json"),"model configuration leaked")
	check(not FileAccess.file_exists("res://addons/grove/english.gd"),"editor leaked")
	var game=load("res://main.tscn").instantiate()
	game.save_prefix="user://probe-%d-"%Time.get_ticks_usec()
	root.add_child(game)
	for i in 5: await physics_frame
	var world=game.state.world
	match world.title:
		"Night Signal":
			await _night_signal(game)
		"Glaze Study":
			await _glaze_study(game)
		"First Light":
			check(not FileAccess.file_exists("res://addons/grove/lineup.gd"),"comparison UI leaked")
			check(world.zones.main.triangle_limit==18000,"limit restored")
			check(game.actors.has_all(["ada","ivo","sol"]),"cast mounted")
			var performer=game.actors.ivo
			var socket=performer.get_node("Skeleton3D/Accessory")
			var skeleton=performer.get_node("Skeleton3D")
			var hand=skeleton.find_bone("HandR")
			var first=skeleton.get_bone_global_pose(hand).origin
			for i in 65: await physics_frame
			check(skeleton.get_bone_global_pose(hand).origin.distance_to(first)>0.12,"packed wave")
			check(socket.bone_name=="HandL" and socket.position.distance_to(skeleton.get_bone_global_pose(skeleton.find_bone("HandL")).origin)<0.02,"packed accessory follows free hand")
			check(world.actors.ada.rig.motion==world.actors.ivo.rig.motion and world.actors.sol.rig.motion.hand=="left","transferred motion")
			game.player.position=game.props.receiver.position+Vector3(0,0.05,1.3)
			for i in 5: await physics_frame
			game.interact_id("receiver","props")
			check(game.state.data.flags.get("heard",false),"complete the installation")
		"Sky Post":
			check(game.partition_stats().enabled and world.partition.cache==8,"packed page cache")
			check(game.hud.page_status.get("capacity")==8,"diagnostics when requested")
			check(not world.props.bell.has("finish"),"remote prop excluded from active records")
			game.interact_id("dispatch","props")
			check(game.state.data.flags.get("posted",false),"activate packed dispatch")
			game.open_panel("")
			game.player.position=Vector3(0,game.ground(Vector2(0,-19))+0.08,-19)
			for i in 18: await physics_frame
			game.interact_id("arch","props")
			for i in 10:await physics_frame
			check(game.state.data.zone=="summit" and world.props.bell.has("finish"),"remote prop paged in")
			check(not world.props.dispatch.has("color") and game.partition_stats().peak<=8,"old records released")
			game.player.position=Vector3(0,0.05,-1)
			for i in 5:await physics_frame
			game.interact_id("bell","props")
			check(game.state.data.flags.get("delivered",false),"packed cross-zone outcome")
		"Ridge House":
			check(game.ground(Vector2(0,-10))==4 and game.props.haven.position.y==4,"packed foundation")
			check(game.props.vessel.has_meta("grove_lod"),"packed detail variants")
			game.interact_id("signal","props")
			check(game.panel=="dialogue","first step")
			game.open_panel("")
			game.player.position=game.props.vessel.position+Vector3(0,0.1,1.5)
			for i in 12: await physics_frame
			check(game.player.is_on_floor() and absf(game.player.position.y-4)<0.1,"walkable interior")
			game.interact_id("vessel","props")
			check(game.state.data.flags.get("restored",false),"complete a packed landscape objective")
		"Prism Garden":
			check(not FileAccess.file_exists("res://tools/semantic/index.txt"),"authoring index leaked")
			game.interact_id("satchel","props")
			for step in [["actors","iris"],["props","kiln"],["props","flower"]]:
				var target = game.get(step[0])[step[1]]
				game.player.position = target.position+Vector3(0,0,2)
				await physics_frame
				game.interact_id(step[1],step[0])
				if step[1]=="flower": break
				check(game.panel=="exchange","station did not open")
				for i in (2 if step[1]=="iris" else 1):
					game._on_command("deal","buy:shard" if step[1]=="iris" else "craft:prism")
				game.open_panel("")
			var snapshot=game.state.data
			check(snapshot.flags.get("invited",false) and snapshot.inventory.get("prism")==1,"witness and trade")
			check(snapshot.timers.bloom.phase=="complete" and snapshot.flags.get("equinox_allied",false),"timed restoration and alliance")
		"Signal Atlas":
			check(not world.has("lore"),"author facts must stay out of exported games")
			game.open_panel("pause")
			game._on_command("language",null)
			check(game.hud.language=="es","choose a translated subtitle track")
			game._on_command("slots",null)
			check(game.panel=="slots" and game.hud.slot_rows.size()==5,"slot browser")
			game._on_command("save_named",0)
			check(game.hud.slot_rows[0].valid,"named snapshot")
			game._on_command("restore_named",0)
			check(game.panel=="" and game.state.data.zone=="main","load in the packaged game")
			game.interact_id("pia","actors")
			check(game.speech.playing() and game.speech.duration()>2,"packed source voice")
			game.choose(0)
			game.interact_id("pia","actors")
			var line=load("res://runtime/locales.gd").resolve(world,"crossing",game.state,game.hud.language)
			check(line.text.begins_with("Buen viaje") and game.speech.playing(),"alternate translation and audio")
			game.choose(0)
			game.player.position=game.props.main_to_summit.position+Vector3(0,0,1.65)
			await physics_frame
			game.interact_id("main_to_summit","props")
			var rows=game.saves.rows(game.state)
			check(game.state.data.zone=="summit" and rows[2].valid,"automatic snapshot on arrival")
			game.open_panel("pause")
			game._on_command("slots",null)
			game._on_command("restore_named",0)
			check(game.state.data.zone=="main" and not game.state.data.flags.get("promised",false),"pre-departure state")
			game.open_panel("pause")
			game._on_command("slots",null)
			game._on_command("restore_named",2)
			check(game.state.data.zone=="summit" and game.state.data.flags.get("promised",false),"recover arrival")
		"Sun Archive":
			var voice=load("res://runtime/speech.gd")
			for line in ["welcome","hint","clue"]:
				var info=voice.describe(world,line)
				check(not voice.read_clip(info.key,voice.RESOURCE).is_empty(),"missing packed audio "+line)
			check(game.props.has("orrery") and game.actors.has("mina"),"missing scene assets")
			game.player.position=game.actors.mina.position+Vector3(0,0,1.35)
			await physics_frame
			game.interact_id("mina","actors")
			check(game.speech.speaker=="mina" and game.speech.duration()>2,"opening audio")
			# A fixed frame count alone can advance faster than the audio thread.
			for tick in 30:
				OS.delay_msec(10)
				await process_frame
				if game.speech.elapsed()>0.0: break
			check(game.speech.playing() and game.speech.elapsed()>0.0,"packed audio mixer")
			game.choose(0)
			check(game.speech.speaker=="otis" and game.speech.duration()>2,"second speaker")
			check(game.props.vessel.get_meta("grove_finish_spec").pattern=="marble","interactive finish")
			game.choose(0)
			check(game.panel=="" and not game.speech.playing(),"end the conversation")
		"Relay Arena":
			check(game.panel=="build","missing build choice")
			game._on_command("build","pilot")
			game.player.position=game.props.armory.position+Vector3(0,0,1.5)
			await physics_frame
			game.interact_id("armory","props")
			game.open_panel("pack")
			game.use_item("arc")
			game.open_panel("")
			check(game.state.data.build.id=="pilot" and game.state.data.equipped.weapon=="arc","loadout")
			check(game.state.data.ammo.arc.loaded==4 and game.enemies.size()==2,"ammo and squad")
		_:
			check(false,"unexpected project")
	for entry in game.saves.rows(game.state):
		for suffix in ["",".bak",".tmp",".bak.tmp"]:
			if FileAccess.file_exists(entry.path+suffix): DirAccess.remove_absolute(entry.path+suffix)
	game.free()
	# Allow the asynchronous mixer to release its WAV streams before teardown.
	for i in 14:
		OS.delay_msec(10)
		await process_frame
	if not failed: print("Verified packed play ",world.title)
	quit(int(failed))

# Allow the worker real time to read the pack even in fixed-FPS headless play.
func _wait_glaze(game, pattern:String)->Dictionary:
	for tick in 1000:
		OS.delay_msec(1)
		await physics_frame
		var s=game.texture_stats()
		if s.errors or s.jobs.jobs_failed: break
		if s.pending or s.jobs.jobs_pending or s.mounted!=s.bound or not s.bound: continue
		if game.props.bloom.get_meta("grove_finish_spec",{}).get("pattern")!=pattern: continue
		check(s.jobs.jobs_baked>0 and s.jobs.jobs_generated==0 and s.jobs.jobs_corrupt==0,"read only baked "+pattern+" tiles")
		check(s.resident==s.wanted and s.denied==0 and s.peak_uploads==1 and s.peak_bytes<=s.budget_bytes,"honor texture limits")
		check(game.hud.texture_status.get("bound")==s.bound,"texture monitor tracks bindings")
		return s
	check(false,"missing "+pattern+" finish in packed game "+str(game.texture_stats()))
	return {}

func _glaze_study(game)->void:
	check(game.partition_stats().enabled and game.texture_stats().enabled,"both streaming systems active")
	check(game.props.has_all(["bloom","echo","moss"]) and game.target_id=="bloom","face Bloom at spawn")
	if failed: return
	var start=await _wait_glaze(game,"ceramic")
	if not start: return
	var shared=game.texture_stream.status("bloom")
	check(shared.get("size")==128 and shared==game.texture_stream.status("echo"),"Bloom shares Echo's cobalt layer")
	var original=game.props.bloom.get_node("Solid").get_active_material(0)
	var echo=game.props.echo.get_node("Solid").get_active_material(0)
	check(original is ShaderMaterial and echo is ShaderMaterial and original.get_shader_parameter("color_bank")==echo.get_shader_parameter("color_bank") and original.get_shader_parameter("layer")==echo.get_shader_parameter("layer"),"shared atlas in rendered materials")
	var neighbors={}
	for id in game.props:
		if id!="bloom": neighbors[id]=game.texture_stream.status(id)
	var key=InputEventKey.new()
	key.keycode=KEY_E
	key.pressed=true
	game._input(key)
	var finish=await _wait_glaze(game,"brass")
	if not finish: return
	check(game.state.data.flags.get("fired",false),"E fires Bloom without moving")
	check(finish.jobs.jobs_baked==start.jobs.jobs_baked+1,"read one new baked finish")
	check(game.texture_stream.status("bloom").key!=shared.key and game.props.bloom.get_node("Solid").get_active_material(0)!=original,"Bloom alone switches glaze")
	check(game.props.echo.get_node("Solid").get_active_material(0)==echo,"Echo keeps its original material")
	for id in neighbors:
		check(game.texture_stream.status(id)==neighbors[id],"unchanged neighboring layer "+id)

func _mood(actor:Node3D,name:String,intensity:float):
	var face=actor.get_node("Skeleton3D/Face")
	for key in ["happy","curious","surprised","sad","worried","angry"]:
		var index=face.find_blend_shape_by_name(key)
		var target=intensity if key==name else 0.0
		check(index>=0 and is_equal_approx(face.get_blend_shape_value(index),target),"Facial weight "+key+" for "+name)

func _night_line(game,id:String,actor:String,mood:String,subtitle:String)->String:
	var voice=load("res://runtime/speech.gd")
	var world=game.state.world
	var speech=game.speech
	var source=voice.describe(world,id,game.state,"en")
	var translated=voice.describe(world,id,game.state,"es")
	var bytes=voice.read_clip(source.key,voice.RESOURCE)
	var cues=voice.Phones.read_cues(source.key,bytes,voice.RESOURCE)
	check(game.panel=="dialogue" and game.state.data.talk==id and speech.line==id,"Selected line "+id)
	check(speech.playing() and speech.speaker==actor and speech.has_phones(),"Live phone track for "+id)
	check(source==translated and speech._pcm==bytes and speech.cues()==cues and cues.size()>10,"Original recording and matching packed phonemes for "+id)
	check(game.hud._rows.get_children().any(func(row):return row is Label and row.text.contains(subtitle)),"Spanish subtitle in HUD for "+id)
	_mood(game.actors[actor],mood,1.0)
	var listener="bruno" if actor=="mira" else "mira"
	var idle=world.actors[listener].expression
	_mood(game.actors[listener],idle.mood,idle.intensity)
	var face=game.actors[listener].get_node("Skeleton3D/Face")
	check(is_zero_approx(face.get_blend_shape_value(face.find_blend_shape_by_name("Open"))),"Release listener mouth for "+id)
	return source.key

func _night_signal(game)->void:
	check(game._active and game.actors.has_all(["bruno","mira"]) and game.target_id=="mira","Night Signal boot")
	for name in ["addons/grove/studio.gd","addons/grove/expression_english.gd","addons/grove/bake.gd","tools/voice/align.py","examples/night_signal.brief.txt"]:
		check(not FileAccess.file_exists("res://"+name),"No authoring resource in export · "+name)
	if failed:return
	var starting={}
	for id in ["bruno","mira"]:
		var actor=game.actors[id]
		starting[id]=[actor.global_position,actor.get_node("Skeleton3D").position]
		var initial=game.state.world.actors[id].expression
		_mood(actor,initial.mood,initial.intensity)
	game.open_panel("pause")
	game._on_command("language",null)
	game.open_panel("")
	check(game.hud.language=="es","Spanish selected")
	game.interact_id("mira","actors")
	var first=_night_line(game,"signal","mira","worried","¿Oíste eso?")
	# Wait for actual audio-driven movement, then interrupt the line rather
	# than letting the old voice end on its own. Fixed ticks outrun the mixer.
	var face=game.actors.mira.get_node("Skeleton3D/Face")
	var opening=face.find_blend_shape_by_name("Open")
	for i in 220:
		OS.delay_msec(5)
		await physics_frame
		if face.get_blend_shape_value(opening)>0.10:break
	check(face.get_blend_shape_value(opening)>0.10 and game.speech.playing() and game.speech.elapsed()>0,"Opening voice moves Mira’s face")
	game.choose(0)
	var second=_night_line(game,"reply","bruno","surprised","A cinco millas")
	check(second!=first,"Choice interrupts Mira and starts Bruno")
	game.choose(0)
	var third=_night_line(game,"home","mira","happy","Bienvenido a casa")
	check(third!=second and game.state.data.flags.get("found",false),"Hand back to Mira")
	game.choose(0)
	check(game.state.data.flags.get("safe",false) and game.panel=="" and not game.speech.playing() and not game.speech.has_phones(),"Clear finished conversation")
	_mood(game.actors.mira,"curious",0.55)
	game.interact_id("mira","actors")
	var alternate=_night_line(game,"signal","mira","worried","Todos volvieron")
	check(alternate not in [first,second,third],"Morning uses a distinct packed source track")
	game.open_panel("")
	for id in starting:
		var actor=game.actors[id]
		check(actor.global_position.is_equal_approx(starting[id][0]) and actor.get_node("Skeleton3D").position.is_equal_approx(starting[id][1]),"No root displacement for "+id)
		var initial=game.state.world.actors[id].expression
		_mood(actor,initial.mood,initial.intensity)
	if not failed:print("Night Signal · 4 packed phone tracks, Spanish HUD, 3 choices, live interruption and alternate morning line")
