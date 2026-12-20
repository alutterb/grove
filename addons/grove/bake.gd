@tool
extends RefCounted
## Editor-only. Render offline, keep an immutable cache and export only clips
## referenced by the selected design. The pack never needs a local synthesizer.
const Speech = preload("res://runtime/speech.gd")
const Locales = preload("res://runtime/locales.gd")
const Phones = preload("res://runtime/phonemes.gd")
const ALIGN = "res://tools/voice/align.py"
const MAX_TOTAL := 256 * 1024 * 1024

static func _collect(world:Dictionary) -> Dictionary:
	var needed := {}
	var count := 0
	var settings := Locales.validate(world.get("localization",{}))
	if settings: return {"error":settings}
	for actor in world.actors:
		if world.actors[actor].has("voice"):
			var issue := Speech.validate(world.actors[actor].voice)
			if issue: return {"error": "actors." + str(actor) + " · " + issue}
	for id in world.dialogue:
		var node:Dictionary=world.dialogue[id]
		var issue:=Locales.validate_line(node)
		if issue: return {"error":"dialogue."+str(id)+" · "+issue}
		# Export branches even if their conditions are false at startup.
		for index in range(-1,node.get("variants",[]).size()):
			var info := Speech.recording(world,id,index)
			if info.is_empty(): continue
			count+=1
			info.id=str(id) + ("/"+node.variants[index].id if index>=0 else "")
			needed[info.key]=info
	return {"clips":needed, "lines":count}

static func _filter_path(path:String) -> String:
	# Escape twice for FFmpeg's option and filtergraph parsers. Only the
	# generated filename enters the graph. Scripted dialogue stays in the file.
	var first := ""
	for ch in path:
		if ch in ["\\","'",":"," ","\t"]: first+="\\"
		first+=ch
	var second := ""
	for ch in first:
		if ch in ["\\","'",",",";","[","]"]: second+="\\"
		second+=ch
	return second

static func _execute(program:String,args:PackedStringArray) -> int:
	# Direct argv preserves escaped punctuation in paths on Unix. Quiet
	# output and a timeout keep the child from blocking on an unread pipe.
	var job := OS.execute_with_pipe(program,args,false)
	var code := -1
	if not job.is_empty():
		var started := Time.get_ticks_msec()
		while OS.is_process_running(job.pid) and Time.get_ticks_msec()-started < 30000:
			OS.delay_msec(10)
		if OS.is_process_running(job.pid): OS.kill(job.pid)
		else: code=OS.get_process_exit_code(job.pid)
		job.stdio.close()
		job.stderr.close()
	return code

static func _render(info:Dictionary) -> Dictionary:
	var voice:Dictionary=info.voice
	var profile:String=Speech.VOICES[voice.profile]
	var sample_rate := roundi(Speech.RATE*float(voice.get("pitch",1)))
	var tempo := sqrt(float(voice.get("speed",1))*Speech.RATE/sample_rate)
	var token := Crypto.new().generate_random_bytes(16).hex_encode()
	var raw := ProjectSettings.globalize_path(Speech.CACHE+token+".txt")
	var out := ProjectSettings.globalize_path(Speech.CACHE+token+".pcm")
	var file := FileAccess.open(raw,FileAccess.WRITE)
	if file==null:
		return {"error":"Cannot open a temporary voice script."}
	var written := file.store_string(info.text)
	file.close()
	if not written:
		DirAccess.remove_absolute(raw)
		return {"error":"Cannot write the voice script."}
	# Splitting tempo into two stages keeps both inside the high-quality range.
	var filters := "aresample=%d,asetrate=%d,aresample=%d,atempo=%.8f,atempo=%.8f,loudnorm=I=-18:TP=-1.5:LRA=11"%[
		Speech.RATE,sample_rate,Speech.RATE,tempo,tempo]
	var args := PackedStringArray(["-hide_banner","-loglevel","quiet","-nostdin","-n","-f","lavfi",
		"-i","flite=textfile="+_filter_path(raw)+":voice="+profile,
		"-af",filters,"-ar",str(Speech.RATE),"-ac","1","-t","121","-f","s16le",out])
	var code:=_execute("ffmpeg",args)
	DirAccess.remove_absolute(raw)
	var f := FileAccess.open(out,FileAccess.READ)
	var length := f.get_length() if f else 0
	var pcm := PackedByteArray()
	if f:
		if code==0 and length>0 and length<=Speech.MAX_PCM:
			pcm=f.get_buffer(length)
		f.close()
	if FileAccess.file_exists(out): DirAccess.remove_absolute(out)
	if length>Speech.MAX_PCM: return {"error":"Split this spoken line into sections under two minutes."}
	if code!=0 or pcm.is_empty() or pcm.size()!=length or length%2:
		return {"error":"Could not render speech. Check FFmpeg with the flite filter on PATH and use English text, or remove this actor’s voice for subtitles only."}
	return {"pcm":pcm}

# Only the editor launches the optional aligner. The exact final waveform
# is supplied even when the voice was rendered by a previous Grove version.
static func _align(info:Dictionary,pcm:PackedByteArray) -> PackedByteArray:
	var empty := PackedByteArray()
	if not FileAccess.file_exists(ALIGN) or DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(Speech.CACHE))!=OK:
		return empty
	var token := ProjectSettings.globalize_path(Speech.CACHE+Crypto.new().generate_random_bytes(16).hex_encode())
	var script_path := token+".txt"
	var audio_path := token+".pcm"
	var output_path := token+".json"
	var source := FileAccess.open(script_path,FileAccess.WRITE)
	if not source: return empty
	var okay := source.store_string(info.text)
	source.close()
	var audio := FileAccess.open(audio_path,FileAccess.WRITE)
	if audio:
		okay=okay and audio.store_buffer(pcm)
		audio.close()
	else: okay=false
	var result := empty
	if okay:
		var voice:Dictionary=info.voice
		var args := PackedStringArray(["-I",ProjectSettings.globalize_path(ALIGN),
			"--voice",Speech.VOICES[voice.profile],"--text",script_path,"--pcm",audio_path,
			"--out",output_path,"--speed","%.7f"%float(voice.get("speed",1)),
			"--pitch","%.7f"%float(voice.get("pitch",1))])
		if _execute("python3",args)==0:
			var output := FileAccess.open(output_path,FileAccess.READ)
			if output and output.get_length()<=Phones.MAX_EVENTS*32:
				result=Phones.encode(info.key,pcm,JSON.parse_string(output.get_as_text()))
			if output: output.close()
	for path in [script_path,audio_path,output_path]:
		if FileAccess.file_exists(path): DirAccess.remove_absolute(path)
	return result

static func _write_asset(target:String,bytes:PackedByteArray) -> String:
	var tmp := target+"."+Crypto.new().generate_random_bytes(8).hex_encode()+".grove-tmp"
	var f := FileAccess.open(tmp,FileAccess.WRITE)
	if not f: return "Cannot write the voice cache."
	var ok := f.store_buffer(bytes)
	f.close()
	if not ok or DirAccess.rename_absolute(tmp,target)!=OK:
		DirAccess.remove_absolute(tmp)
		return "Could not finalize the voice recording."
	return ""

static func _write_clip(root:String, key:String, pcm:PackedByteArray) -> String:
	var issue:=_write_asset(ProjectSettings.globalize_path(root+key+Speech.EXT),Speech.encode(key,pcm))
	if issue: return issue
	if Speech.read_clip(key,root)!=pcm: return "Voice cache verification failed."
	return ""

static func _track(info:Dictionary,pcm:PackedByteArray,seed_project:bool,summary:Dictionary,pack:PCKPacker) -> String:
	var key:String=info.key
	var events:=Phones.read_cues(key,pcm,Speech.RESOURCE)
	var shipped:=not events.is_empty()
	if not shipped: events=Phones.read_cues(key,pcm,Speech.CACHE)
	var payload:=Phones.encode(key,pcm,events)
	if payload.is_empty():
		payload=_align(info,pcm)
		if payload.is_empty():
			summary.unaligned+=1
			if not summary.alignment_error:
				summary.alignment_error="Using jaw volume for unaligned clips. Verify Python 3, Flite voice libraries and tools/voice/align.py."
			return ""
		if not seed_project:
			var issue:=_write_asset(ProjectSettings.globalize_path(Speech.CACHE+key+Phones.EXT),payload)
			if issue: return issue
	if seed_project and not shipped:
		var issue:=_write_asset(ProjectSettings.globalize_path(Speech.RESOURCE+key+Phones.EXT),payload)
		if issue: return issue
	if pack and pack.add_file_from_buffer(Speech.RESOURCE+key+Phones.EXT,payload)!=OK:
		return "Failed to package facial timing for dialogue."+str(info.id)+"."
	summary.aligned+=1
	summary.timing_bytes+=payload.size()
	summary.bytes+=payload.size()
	return ""

static func _run(world:Dictionary, seed_project:bool, pack:PCKPacker=null) -> Dictionary:
	var plan:=_collect(world)
	if plan.has("error"): return plan
	var summary:={"created":0,"cached":0,"lines":plan.lines,"bytes":0,
		"aligned":0,"unaligned":0,"alignment_error":"","timing_bytes":0}
	if plan.clips.is_empty(): return summary
	if seed_project and DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(Speech.RESOURCE))!=OK:
		return {"error":"Choose a writable project for the voice recordings."}
	for key in plan.clips:
		var info:Dictionary=plan.clips[key]
		var pcm := Speech.read_clip(key,Speech.RESOURCE)
		var shipped := not pcm.is_empty()
		if pcm.is_empty(): pcm=Speech.read_clip(key,Speech.CACHE)
		if pcm.is_empty():
			if DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(Speech.CACHE))!=OK:
				return {"error":"Cannot create the voice cache folder."}
			var rendered := _render(info)
			if rendered.has("error"):
				return {"error":"dialogue."+str(info.id)+" · "+rendered.error}
			pcm=rendered.pcm
			var issue:=_write_clip(Speech.CACHE,key,pcm)
			if issue: return {"error":issue}
			summary.created+=1
		else: summary.cached+=1
		var alignment_issue:=_track(info,pcm,seed_project,summary,pack)
		if alignment_issue: return {"error":alignment_issue}
		summary.bytes+=pcm.size()+Speech.HEADER
		if summary.bytes>MAX_TOTAL:
			return {"error":"Voice clips exceed the 256 MiB project budget. Shorten or remove some spoken lines."}
		if seed_project and not shipped:
			var issue:=_write_clip(Speech.RESOURCE,key,pcm)
			if issue: return {"error":issue}
		if pack and pack.add_file_from_buffer(Speech.RESOURCE+key+Speech.EXT,Speech.encode(key,pcm))!=OK:
			return {"error":"Failed to package voice data for dialogue."+str(info.id)+"."}
	return summary

static func prepare(world:Dictionary) -> Dictionary:
	return _run(world,false)

static func seed(world:Dictionary) -> Dictionary:
	return _run(world,true)

static func add_to_pack(world:Dictionary, pack:PCKPacker) -> String:
	var report:=_run(world,false,pack)
	if report.get("unaligned",0)>0:
		push_warning("%d clips without phoneme timing. %s"%[report.unaligned,report.alignment_error])
	return report.get("error","")
