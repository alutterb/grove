extends "res://tests/speech_test.gd"
## Repeat the same dialogue node through a branch, interruption, save and reload.
const Locales=preload("res://runtime/locales.gd")
const Story=preload("res://runtime/state.gd")
const BRIEF="""Disable combat, inventory, journal and progression.
Add an actor named Ada at (-1, 4). Rig Ada as a traveler. Give Ada a bright voice.
Add an actor named Sol at (1, 4). Rig Sol as a pilot. Give Sol a calm voice.
Set dialogue language to es-MX. Set source language to en. Set dialogue audio to original.
Add a line named Welcome for Ada: "Will you raise the flag?"
Add a choice "Raise it" to Welcome if ready is false then set ready true -> Welcome.
Add a choice "Lower it" to Welcome if ready is true then set ready false -> Welcome.
Add a choice "Leave" to Welcome.
Translate Welcome into es as "¿Subes la bandera?"
Translate speaker of Welcome into es as "Ana".
Translate choice "Raise it" of Welcome into es as "Subir".
Translate choice "Lower it" of Welcome into es as "Bajar".
Translate choice "Leave" of Welcome into es as "Salir".
Translate choice "Leave" of Welcome into es-MX as "Hasta pronto".
Translate Welcome into zh-Hant as "要升旗嗎？"
Add variant Return to Welcome spoken by Sol when ready is true: "The tower has your signal."
Give variant Return of Welcome a deep voice.
Translate variant Return of Welcome into es as "La torre recibió tu señal."
Translate speaker of variant Return of Welcome into es as "Soleil".
Translate choice "Lower it" of variant Return of Welcome into es as "Bajar la bandera"."""

func _change(w:Dictionary, text:String) -> Dictionary:
	return Store.apply(w,English.plan(text,w))

func _in_dialogue(text:String) -> bool:
	for child in game.hud._rows.get_children():
		if (child is Label or child is Button) and text in child.text: return true
	return false

func _switch_locale(tag:String):
	for child in game.hud._rows.get_children():
		if child is Button and child.text.begins_with("Dialogue language"):
			child.pressed.emit()
			break
	await _wait(2)
	_check(game.panel=="pause" and game.hud.language==tag and _in_dialogue(tag),"Switch Pause language to "+tag)

func _logic(w:Dictionary):
	var state=Story.new()
	state.reset(w)
	var original=w.duplicate(true)
	var row=Locales.resolve(w,"welcome",state)
	_check(row.text=="¿Subes la bandera?" and row.display_name=="Ana", "Regional fallback for line and speaker")
	_check(row.choices[0].label=="Subir" and row.choices[2].label=="Hasta pronto","Per-label regional fallback")
	_check(Locales.resolve(w,"welcome",state,"zh-Hant-TW").text=="要升旗嗎？","Script fallback")
	_check(Locales.resolve(w,"welcome",state,"fr").text==w.dialogue.welcome.text,"Source fallback")
	_check(Locales.available(w)==["en","es","es-MX","zh-Hant"],"List available locales")
	_check(state.talk_to("ada")=="" and state.choose(0)=="" and state.data.flags.ready,"Original action fires")
	row=Locales.resolve(w,"welcome",state)
	_check(row.variant_id=="return" and row.speaker=="sol" and row.display_name=="Soleil","Conditional speaker name")
	_check(row.choices[1].label=="Bajar la bandera" and row.choices[2].label=="Hasta pronto","Variant label override")
	var missing=Locales.resolve(w,"welcome",state,"zh-Hant")
	_check(missing.text==row.source_text and not missing.has("display_name"),"Never show a base subtitle for a different line")
	var audio=Speech.describe(w,"welcome",state)
	_check(audio.text==row.source_text and audio.voice.profile=="deep","Variant voice renders original script")
	_check(Speech.describe(w,"welcome",state,"fr").key==audio.key,"Changing subtitles reuses PCM")
	_check(w==original,"Presentation never mutates the design")
	var first=_change(w,'Add variant Another to Welcome when ready is true: "Later."')
	_check(Locales.resolve(first.world,"welcome",state).variant_id=="return","First matching variant wins")
	var mute=_change(w,"Set dialogue audio to silent")
	_check(not Speech.describe(mute.world,"welcome",state) and Bake.prepare(mute.world).lines==0,"Author may mute the entire project")
	var cleared=_change(w,"Clear translations of variant Return of Welcome\nReset voice of variant Return of Welcome")
	_check(Locales.resolve(cleared.world,"welcome",state).text==row.source_text and Speech.describe(cleared.world,"welcome",state).voice.profile=="calm","Restore speaker profile and source line")
	var reset=_change(w,"Clear translations of Welcome\nRemove variant Return from Welcome\nReset localization")
	_check(not reset.world.has("localization") and not reset.world.dialogue.welcome.has("translations") and not reset.world.dialogue.welcome.has("variants"),"Remove optional localization fields")
	for bad in ["Set dialogue language to ../cache"]:
		_check("world" in _change(w,bad),"Keep "+bad)
	for bad in ["Set dialogue audio to synth", "Add variant Return to Welcome when ready is false: \"Duplicate.\"", "Give variant Return of Welcome a missing voice", "Add variant Stop to Welcome spoken by Missing when ready is true: \"No.\"", "Translate choice \"Absent\" of Welcome into es as \"Falta\"", "Remove choice \"Raise it\" from Welcome"]:
		_check("world" in _change(w,bad),"Keep "+bad)
	for bad in ["Translate variant Unknown of Welcome into es as \"Falta\""]:
		_check("error" in _change(w,bad),"Reject "+bad)
	for invalid in [null, [], [1], [{"id":"used","requires":{"flags":{}},"text":"Hi"}],
			[{"id":"ok","requires":{"flags":{"ready":7}},"text":"Hello"}],
			[{"id":"ok","requires":{"flags":{"ready":true}},"speaker":"ghost","text":"Hello"}],
			[{"id":"ok","requires":{"flags":{"ready":true}},"text":"Hi","effects":{}}]]:
		var altered=w.duplicate(true)
		altered.dialogue.welcome.variants=invalid
		_check("world" in Store.verify(altered),"Keep custom variants")
	for invalid in [null, [], {}, {"es":{}},{"es":{"text":1}},{"es":{"choices":{"missing":"Yes"}}},{"fr":{"next":"welcome"}}]:
		var altered=w.duplicate(true)
		altered.dialogue.welcome.translations=invalid
		_check("world" in Store.verify(altered),"Keep custom translations")

func _track_clips(w:Dictionary):
	for info in Bake._collect(w).clips.values():
		var path=Speech.CACHE+info.key+Speech.EXT
		if not FileAccess.file_exists(path) and not generated.has(info.key): generated.append(info.key)

func _run() -> void:
	var blank=Store.blank()
	var proposal=Brief.compile(BRIEF,blank)
	if proposal.has("error"):
		push_error(proposal.error)
		quit(1)
		return
	var old:Dictionary=proposal.world
	var edit=_change(old,'Set variant Return of Welcome to "The ferry captain saw your signal."\nTranslate variant Return of Welcome into es as "El capitán vio tu señal."')
	if edit.has("error"):
		push_error(edit.error)
		quit(1)
		return
	var w=edit.world
	var live=_has_flite()
	var count=0
	if live:
		_track_clips(old)
		_track_clips(w)
		var before=Bake.prepare(old)
		var after=Bake.prepare(w)
		if before.get("lines")!=2 or after.get("lines")!=2 or after.cached<1:
			push_error("Render and revise two lines "+str(before)+str(after))
			_cleanup()
			quit(1)
			return
		count=after.bytes
	var f=FileAccess.open(slot+".tmp",FileAccess.WRITE)
	f.store_string(Store.encode(w))
	f.close()
	game=Game.new()
	game._world_path=slot+".tmp"
	root.add_child(game)
	await _wait(4)
	_logic(old)
	var revised=Speech.recording(w,"welcome",0)
	_check(revised.key!=Speech.recording(old,"welcome",0).key and Speech.recording(w,"welcome",-1).key==Speech.recording(old,"welcome",-1).key,"Revision changes only the alternate recording")
	await _use("actors","ada",1.35)
	_check(game.hud.choice_indices==[0,2] and _in_dialogue("¿Subes la bandera?") and _in_dialogue("Subir") and _in_dialogue("ANA"),"Translated opening in real HUD")
	var s=game.speech
	var initial=s._player.stream
	await _choose(1,"welcome")
	_check(game.hud.choice_indices==[1,2] and _in_dialogue("El capitán vio tu señal.") and _in_dialogue("Bajar la bandera") and _in_dialogue("SOLEIL"),"Alternate subtitle, speaker and choice index")
	if live: _check(s.speaker=="sol" and s.playing() and s._player.stream!=initial and s._player.stream.data==Speech.lookup(revised.key),"Immediate speaker and clip swap")
	_check(game.quicksave(slot)=="","Save the selected branch")
	await _choose(1,"welcome")
	_check(not game.state.data.flags.ready and _in_dialogue("¿Subes la bandera?"),"Trigger source with unchanged choice effects")
	await _tap(KEY_ESCAPE)
	_check(not s.playing() and s.level()==0.0,"Leaving interrupts playback")
	await _tap(KEY_ESCAPE)
	await _switch_locale("zh-Hant")
	await _tap(KEY_ESCAPE)
	await _tap(KEY_E)
	_check(_in_dialogue("要升旗嗎？") and _in_dialogue("Raise it"),"Player language with a missing label")
	await _tap(KEY_ESCAPE)
	await _tap(KEY_ESCAPE)
	await _switch_locale("en")
	await _switch_locale("es")
	await _switch_locale("es-MX")
	await _tap(KEY_ESCAPE)
	_check(game.quickload(slot)=="" and _in_dialogue("El capitán vio tu señal.") and _in_dialogue("SOLEIL"),"Restore the revised subtitle and actor")
	if live:
		_check(s.speaker=="sol" and s._player.stream.data==Speech.lookup(revised.key),"Reload the revised alternate audio")
		var mesh=game.actors.sol.get_node("Skeleton3D")
		var jaw=mesh.find_bone("Mouth")
		var moved=false
		for i in 120:
			OS.delay_msec(10)
			await process_frame
			if mesh.get_bone_pose_scale(jaw).y>1.15:
				moved=true
				break
		_check(moved and s.elapsed()>0 and game.hud.speech_meter.value>0,"Reloaded jaw and subtitle bar follow the clip")
		await _tap(KEY_ESCAPE)
		var issue=Pack.build(w,ProjectSettings.globalize_path(slot+".pck"))
		_check(issue=="" and ProjectSettings.load_resource_pack(ProjectSettings.globalize_path(slot+".pck")),"Mount localized pack")
		_clear_cache()
		_check(Speech.read_clip(revised.key,Speech.RESOURCE).size()>0 and Speech.read_clip(Speech.recording(old,"welcome",0).key,Speech.RESOURCE).is_empty(),"Pack selects the current variant only")
		_check(game.quickload(slot)=="" and s.playing() and s.speaker=="sol","Replay from pack after clearing the generated cache")
	s.stop_line()
	_cleanup()
	game.free()
	for i in 10:
		OS.delay_msec(10)
		await process_frame
	print("Localized dialogue • %s, %d bytes, %d checks, %d failures"%["live Flite revision, reload and packed playback" if live else "live synthesis skipped",count,checks,int(failed)])
	quit(int(failed))
