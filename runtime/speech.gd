@tool
extends Node
## Playback uses only validated, pre-rendered PCM. The synthesizer belongs to
## the authoring tools and is never accessible from an exported game.
const Locales=preload("res://runtime/locales.gd")
const Phones=preload("res://runtime/phonemes.gd")
const VOICES=Locales.VOICES
const LIMITS = {"speed":[0.65,1.5], "pitch":[0.75,1.35], "volume":[-24.0,6.0]}
const RATE := 16000
const MAX_PCM := 120 * RATE * 2
const MAGIC := "GROVEV01"
const HEADER := 72 # magic, SHA-256 synthesis key, SHA-256 audio bytes
const RESOURCE := "res://voice/"
const CACHE := "user://grove_speech/"
const EXT := ".gvoice"

var speaker := ""
var line := ""
var _pcm := PackedByteArray()
var _phones := []
var _player := AudioStreamPlayer.new()
var _duration := 0.0
var _cursor := 0.0

func _init() -> void:
	add_child(_player)
	_player.finished.connect(_ended)

static func validate(value:Variant) -> String:
	if not value is Dictionary or not value.get("profile") is String or not VOICES.has(value.profile):
		return "Choose a bright, calm, deep, warm or clear voice."
	for key in value:
		if key == "profile": continue
		if not LIMITS.has(key): return "Unexpected voice field " + str(key) + "."
		var n = value[key]
		var bounds = LIMITS[key]
		if not (n is int or n is float) or not is_finite(n) or n < bounds[0] or n > bounds[1]:
			return "Set voice %s between %s and %s." % [key, bounds[0], bounds[1]]
	return ""

static func key_for(profile:Dictionary, text:String) -> String:
	# Canonical decimals cover the precision actually supplied to the backend.
	# Volume is a playback control, so mixing a line needs no new synthesis.
	var pitch := roundi(RATE * float(profile.get("pitch",1)))
	var rate := "%.7f"%float(profile.get("speed",1))
	return JSON.stringify([MAGIC, VOICES[profile.profile], pitch, rate, text]).sha256_text()

static func describe(world:Dictionary, id:String, state=null, locale:String="") -> Dictionary:
	return _audio(world,Locales.resolve(world,id,state,locale))

static func recording(world:Dictionary,id:String,index:int) -> Dictionary:
	return _audio(world,Locales.present(world,id,index))

static func _audio(world:Dictionary, node:Dictionary) -> Dictionary:
	if world.get("localization",{}).get("audio","original")=="silent": return {}
	var who:String = node.get("speaker","")
	var person=world.get("actors",{}).get(who)
	if person==null: return {}
	var voice = person.get("voice",{})
	if node.has("profile"):
		voice=voice.duplicate()
		voice.profile=node.profile
	if not validate(voice).is_empty(): return {}
	var text:String = node.get("source_text","")
	if text.strip_edges().is_empty(): return {}
	return {"key":key_for(voice,text), "speaker":who, "voice":voice, "text":text}

static func _digest(bytes:PackedByteArray) -> PackedByteArray:
	var context = HashingContext.new()
	context.start(HashingContext.HASH_SHA256)
	context.update(bytes)
	return context.finish()

static func encode(key:String, pcm:PackedByteArray) -> PackedByteArray:
	var bytes := MAGIC.to_ascii_buffer()
	bytes.append_array(key.hex_decode())
	bytes.append_array(_digest(pcm))
	bytes.append_array(pcm)
	return bytes

static func read_clip(key:String, root:String) -> PackedByteArray:
	var empty := PackedByteArray()
	if key.length()!=64 or not key.is_valid_hex_number(false): return empty
	var f := FileAccess.open(root + key + EXT, FileAccess.READ)
	if f == null: return empty
	var size := f.get_length() - HEADER
	if size <= 0 or size > MAX_PCM or size % 2 != 0: return empty
	if f.get_buffer(8).get_string_from_ascii()!=MAGIC: return empty
	if f.get_buffer(32).hex_encode()!=key: return empty
	var checksum := f.get_buffer(32)
	var pcm := f.get_buffer(size)
	if size != pcm.size() or _digest(pcm) != checksum: return empty
	return pcm

static func lookup(key:String) -> PackedByteArray:
	var pcm := read_clip(key, RESOURCE)
	if pcm.is_empty(): pcm=read_clip(key, CACHE)
	return pcm

static func lookup_cues(key:String,pcm:PackedByteArray) -> Array:
	var events := Phones.read_cues(key,pcm,RESOURCE)
	if events.is_empty(): events=Phones.read_cues(key,pcm,CACHE)
	return events

func has_phones() -> bool:
	return not _phones.is_empty()

func cues() -> Array:
	return _phones.duplicate(true)

## Sampling and preview use the same PCM-indexed timeline as playback.
## Older recordings without verified alignments keep their amplitude jaw.
func face_at(seconds:float) -> Dictionary:
	if not is_finite(seconds) or seconds<0.0 or seconds>=_duration: return Phones.rest()
	if has_phones():
		# Correct sub-nanosecond roundoff when converting exact sample times.
		return Phones.sample(_phones,floori(seconds*RATE+0.00000001))
	var energy := mouth_at(seconds)
	if not energy: return Phones.rest()
	return {"phone":"","shape":"open","next_shape":"open","weight":0.0,"openness":energy}

func face() -> Dictionary:
	return face_at(elapsed()) if playing() else Phones.rest()

func play_line(world:Dictionary, id:String, state=null, locale:String="") -> bool:
	stop_line()
	line=id
	var info := describe(world,id,state,locale)
	if info.is_empty(): return false
	speaker=info.speaker
	_pcm=lookup(info.key)
	if _pcm.is_empty() or not is_inside_tree(): return false
	_phones=lookup_cues(info.key,_pcm)
	var wav := AudioStreamWAV.new()
	wav.format=AudioStreamWAV.FORMAT_16_BITS
	wav.stereo=false
	wav.mix_rate=RATE
	wav.data=_pcm
	_player.stream=wav
	_player.volume_db=float(info.voice.get("volume",0))
	_duration=float(_pcm.size())/(2.0*RATE)
	_player.play()
	return true

func stop_line() -> void:
	_player.stop()
	_player.stream=null
	_pcm=PackedByteArray()
	_phones.clear()
	_duration=0.0
	_cursor=0.0
	speaker=""
	line=""

## Seeking keeps the loaded stream and its sample-bound cues. Unlike
## play_line(), the cursor may move backwards, even after playback ends.
func seek(seconds:float, play:bool=true) -> void:
	if not _player.stream or _duration<=0.0 or not is_finite(seconds): return
	_player.stop()
	_cursor=clampf(seconds,0.0,_duration)
	if play and _cursor<_duration and is_inside_tree(): _player.play(_cursor)

## Absolute peaks of contiguous sample bins. Studio can cache this once per
## clip and sample the inexpensive timing track separately while scrubbing.
func waveform(columns:int) -> PackedFloat32Array:
	var peaks:=PackedFloat32Array()
	if _pcm.is_empty() or columns<1: return peaks
	var count:=_pcm.size() >> 1
	var width:=mini(columns,4096)
	peaks.resize(width)
	for i in width:
		var start:=floori(float(i)*count/width)
		var end:=maxi(start+1,floori(float(i+1)*count/width))
		var peak:=0
		for j in range(start,end):
			peak=maxi(peak,absi(_pcm.decode_s16(j*2)))
		peaks[i]=float(peak)/32768.0
	return peaks

func _ended() -> void:
	_cursor=_duration

func playing() -> bool:
	return _player.playing

func elapsed() -> float:
	if playing():
		var time := _player.get_playback_position() + AudioServer.get_time_since_last_mix() - AudioServer.get_output_latency()
		_cursor=clampf(time,_cursor,_duration)
	return _cursor

func duration() -> float:
	return _duration

## Read a 40 ms RMS window of the actual mixed line, independent of FPS.
## This is jaw energy rather than a guessed phoneme or a fixed-rate sine.
func mouth_at(seconds:float) -> float:
	if not is_finite(seconds) or seconds<0 or seconds>=_duration: return 0.0
	var center := int(seconds * RATE)
	var first := maxi(center - 320, 0)
	var last := mini(center + 320, _pcm.size() >> 1)
	var energy := 0.0
	var count := 0
	for i in range(first,last,4):
		var sample := float(_pcm.decode_s16(2*i)) / 32768.0
		energy += sample*sample
		count += 1
	if not count: return 0.0
	return clampf((sqrt(energy/count) - 0.005)*5.8,0,1)

func level() -> float:
	return mouth_at(elapsed()) if playing() else 0.0
