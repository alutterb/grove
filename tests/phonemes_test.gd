extends SceneTree
## Deterministic speech, cue storage and scrub checks plus a live Flite branch
## when the optional authoring toolchain is present. All playback tests can
## run from the shipped recordings without a synthesizer.
const Speech=preload("res://runtime/speech.gd")
const Phones=preload("res://runtime/phonemes.gd")
const Bake=preload("res://addons/grove/bake.gd")
const SHIPPED={
	"actors":{"mina":{"voice":{"profile":"bright","speed":0.94}},"otis":{"voice":{"profile":"deep"}}},
	"dialogue":{
		"welcome":{"speaker":"mina","text":"Our friends sent a song from across the sea. Can you find where we keep it?"},
		"hint":{"speaker":"otis","text":"Look for the twisted vase. The copper turns green where the waves touched it."},
		"clue":{"speaker":"mina","text":"The little blue bottle holds a storm. Try the one in the middle."}}}
var checks:=0
var failures:=0
var created:=[]
var speech=Speech.new()

class Branch:
	func meets(_requires):return true

func check(condition:bool,what:String)->bool:
	checks+=1
	if not condition:
		failures+=1
		push_error("Phoneme timing · "+what)
	return condition

func _initialize(): run.call_deferred()

func codec():
	var key:="A line with a closure".sha256_text()
	var pcm:=PackedByteArray()
	pcm.resize(6400)
	pcm.encode_s16(400,-32768)
	pcm.encode_s16(5200,16384)
	var events:=[[800,"pau"],[1600,"m"],[2400,"aa"],[3200,"f"]]
	var blob:=Phones.encode(key,pcm,events)
	check(blob.size()==104+events.size()*5,"fixed record size")
	check(Phones.decode(key,pcm,blob)==events,"binary round trip")
	check(not Phones.decode("other".sha256_text(),pcm,blob),"key mismatch")
	var other:=pcm.duplicate()
	other[0]^=1
	check(not Phones.decode(key,other,blob),"audio mismatch")
	for idx in [0,8,40,72,76,blob.size()-1]:
		var bad:=blob.duplicate()
		bad[idx]^=1
		check(not Phones.decode(key,pcm,bad),"corruption at "+str(idx))
	for i in [0,1,71,72,104,blob.size()-1]:
		check(not Phones.decode(key,pcm,blob.slice(0,i)),"truncated cue file")
	# Recompute a valid checksum on invalid data. Reject the structure itself.
	for pair in [[72,0],[77,800],[82,4000],[87,3199],[76,255]]:
		var bad:=blob.slice(0,-32)
		if pair[0]==76: bad[76]=255
		else: bad.encode_u32(pair[0],pair[1])
		bad.append_array(Phones._hash(bad))
		check(not Phones.decode(key,pcm,bad),"bad data despite checksum")
	for invalid in [null,{},[1],[],[["3200","aa"]],[[3200,"unknown"]],[[3200,1]],
			[[0,"pau"],[3200,"p"]],[[3200.5,"b"]],[[200,"b"],[200,"m"],[3200,"pau"]],
			[[3500,"b"]],[[NAN,"pau"]],[[INF,"b"]],[[true,"b"]],[[3200]]]:
		check(not Phones.encode(key,pcm,invalid),"invalid alignment")
	for phone in Phones.PHONES:
		var one=Phones.sample([[3200,phone]],1600)
		check(one.phone==phone and one.shape in Phones.GAPS and one.openness>=0.0 and one.openness<=1.0 and one.weight==0.0,"shape for "+phone)
	# The same soft audio supports both a sealed M and a wide-open AA.
	speech._pcm=pcm
	speech._duration=0.2
	check(speech.waveform(4)==PackedFloat32Array([1,0,0,0.5]),"positive and negative waveform peaks")
	check(speech.waveform(0).is_empty() and speech.waveform(10000).size()==4096,"bounded waveform")
	check(not speech.has_phones() and speech.face_at(0.0125).openness==speech.mouth_at(0.0125) and speech.face_at(0.0125).openness>0,"legacy RMS")
	speech._phones=events.duplicate(true)
	check(speech.face_at(0.0125)==Phones.rest(),"aligned silence overrides RMS")
	check(speech.face_at(0.075).shape=="closed" and speech.face_at(0.075).openness==0,"labial seal")
	check(speech.face_at(0.125).shape=="open" and speech.face_at(0.125).openness==1,"open vowel")
	var blend:=speech.face_at(0.14)
	check(blend.shape=="open" and blend.next_shape=="teeth" and is_equal_approx(blend.weight,0.5),"smooth anticipation")
	check(is_equal_approx(blend.openness,0.57),"blended aperture")
	for t in [-1.0,0.2,0.3,NAN,INF]:check(speech.face_at(t)==Phones.rest(),"silence outside clip")
	speech.stop_line()
	check(speech.waveform(128).is_empty() and not speech.has_phones(),"clear audio and timing")

func shipped():
	var count:=0
	for id in SHIPPED.dialogue:
		var info=Speech.describe(SHIPPED,id)
		var raw=Speech.read_clip(info.key,Speech.RESOURCE)
		var cues=Phones.read_cues(info.key,raw,Speech.RESOURCE)
		if not check(raw.size()>0 and cues.size()>10,"shipped cue data for "+id): continue
		if not check(speech.play_line(SHIPPED,id) and speech.has_phones() and speech.cues()==cues,"play "+id):continue
		check(cues.back()[0]*2==raw.size(),"exact clip end")
		var first=0
		var seen={}
		for event in cues:
			var end=event[0]
			var voice=event[1]
			var start=speech.face_at(float(first)/Speech.RATE)
			var finish=speech.face_at((end-0.5)/Speech.RATE)
			var mid=speech.face_at((first+end)*0.5/Speech.RATE)
			var expected=Phones.SHAPES[voice]
			check(start.phone==voice and finish.phone==voice and mid.shape==expected and mid.weight==0,"sample boundaries "+id)
			seen[expected]=true
			first=end
			count+=1
		check(seen.has_all(["rest","closed","open","wide"]),"contrasting configurations")
		speech.seek(speech.duration()*0.5,false)
		var cursor=speech.elapsed()
		check(not speech.playing() and cursor==speech.duration()*0.5 and speech.face()==Phones.rest(),"paused retains scrub cursor")
		check(speech.face_at(cursor).phone in Phones.PHONES,"scrub preview")
		speech.seek(-0.01,false)
		check(speech.elapsed()==0,"rewind")
		speech.seek(INF)
		check(speech.elapsed()==0 and not speech.playing(),"invalid seek")
		speech.seek(speech.duration()+1)
		check(speech.elapsed()==speech.duration() and not speech.playing(),"clamped end")
		speech.seek(0.04)
		check(speech.playing() and speech.elapsed()>=0.04,"resume")
		var copy=speech.cues()
		copy[0][0]=123456
		check(speech.cues()==cues,"immutable alignment")
	print("Shipped speech · %d end-exclusive phoneme intervals"%count)
	var silent=SHIPPED.duplicate(true)
	silent.localization={"audio":"silent"}
	check(not speech.play_line(silent,"welcome") and not speech.playing() and not speech.has_phones() and speech.face()==Phones.rest(),"silent interruption clears old face")
	check(not speech.play_line(SHIPPED,"missing") and speech.cues().is_empty(),"unknown line")

func available()->bool:
	var log=[]
	if OS.execute("ffmpeg",["-hide_banner","-filters"],log,true)!=0 or " flite " not in "".join(log): return false
	var probe="import ctypes.util,sys;sys.exit(int(not all(ctypes.util.find_library('flite'+k) for k in ['', '_cmu_us_rms', '_cmu_us_slt', '_cmu_us_awb', '_cmu_us_kal16', '_cmu_us_kal'])))"
	return OS.execute("python3",["-I","-c",probe],[],true)==0

func live():
	var w={"actors":{},"dialogue":{}}
	for profile in Speech.VOICES:
		var voice={"profile":profile}
		if profile=="warm":voice.merge({"pitch":1.13,"speed":0.78})
		if profile=="calm":voice.merge({"pitch":0.93,"speed":1.31})
		w.actors[profile]={"voice":voice}
		w.dialogue[profile]={"text":"Meet me by the blue boat.","speaker":profile}
	w.dialogue.duplicate_line=w.dialogue.clear.duplicate(true)
	w.dialogue.bright.variants=[{"id":"echo","requires":{"flags":{"echo":true}},"profile":"warm","speaker":"deep","text":"Move very slowly."}]
	w.dialogue.bright.translations={"es":{"text":"Nos vemos junto al barco azul."}}
	var needed:=Bake._collect(w)
	if not check(needed.has("clips") and needed.clips.size()==6,"deduplicate recordings"): return
	for key in needed.clips:
		for ext in [Speech.EXT,Phones.EXT]:
			var path=Speech.CACHE+key+ext
			if not FileAccess.file_exists(path): created.append(path)
	var report:=Bake.prepare(w)
	if not check(report.get("aligned",0)==6 and report.unaligned==0 and report.lines==7,"align all profiles and alternate line "+str(report)): return
	var repeat:=Bake.prepare(w)
	check(repeat.cached==6 and repeat.timing_bytes==report.timing_bytes and repeat.aligned==6,"cache audio and timing")
	var keys={}
	var event_count=0
	for profile in Speech.VOICES:
		var info=Speech.describe(w,profile)
		keys[info.key]=true
		if not check(speech.play_line(w,profile) and speech.has_phones(),"live "+profile):continue
		var cues=speech.cues()
		event_count+=cues.size()
		var names=cues.map(func(pair):return pair[1])
		check("m" in names and "b" in names and "uw" in names,"labial closures and rounded vowel for "+profile)
		check(cues.back()[0]*2==speech._pcm.size(),"duration "+profile)
	check(keys.size()==5,"voice and rate keys")
	speech.play_line(w,"bright",null,"es")
	var regular=speech.cues()
	check(speech.play_line(w,"bright",null,"en") and regular==speech.cues(),"translated subtitles keep source timing")
	check(speech.play_line(w,"bright",Branch.new(),"es") and speech.speaker=="deep" and regular!=speech.cues() and speech.has_phones(),"interrupt with alternate speaker")
	var revised=w.duplicate(true)
	revised.actors.bright.voice.pitch=1.1
	check(Speech.describe(w,"bright").key!=Speech.describe(revised,"bright").key,"pitch invalidation")
	revised.actors.bright.voice={"profile":"bright","volume":-10}
	check(Speech.describe(w,"bright").key==Speech.describe(revised,"bright").key,"volume preserves timing")
	speech.stop_line()
	var file=ProjectSettings.globalize_path("user://phones-%d-%d.pck"%[OS.get_process_id(),Time.get_ticks_usec()])
	var pack=PCKPacker.new()
	if not check(pack.pck_start(file)==OK,"create voice-only pack"):return
	var single=w.duplicate(true)
	single.dialogue={"bright":w.dialogue.bright}
	var bundle=Bake._run(single,false,pack)
	if not check(bundle.get("aligned",0)==2 and pack.flush()==OK,"pack referenced timings only"):return
	pack=null
	if not check(ProjectSettings.load_resource_pack(file),"mount cue pack"):return
	for info in needed.clips.values():
		var baked:=Phones.read_cues(info.key,Speech.lookup(info.key),Speech.RESOURCE)
		check(baked.is_empty()==(not info.id.begins_with("bright")),"packed sidecar selection "+info.id)
	print("Live alignment · 5 profiles · %d phonemes plus a branch · %d timing bytes · %d combined bytes"%[event_count,report.timing_bytes,report.bytes])
	DirAccess.remove_absolute(file)

func run():
	root.add_child(speech)
	codec()
	shipped()
	if available():live()
	else:print("Optional live alignment unavailable. Shipped cues still checked.")
	speech.stop_line()
	speech.free()
	for path in created:
		if FileAccess.file_exists(path):DirAccess.remove_absolute(path)
	for i in 10:
		OS.delay_msec(10)
		await process_frame
	print("Phonemes · %d checks, %d failures"%[checks,failures])
	quit(int(failures>0))
