@tool
extends RefCounted
## A track is a sequence of [exclusive PCM sample end, ARPAbet phone].
## Store all timing against the final mono waveform, independent of render FPS.
## Disk sidecars contain a version, synthesis key, waveform digest, fixed-size
## records and a digest over the complete header and payload. No object decoding.
const EXT := ".gphones"
const MAGIC := "GROVEP01"
const HEADER := 72
const STRIDE := 5
const DIGEST := 32
const MAX_EVENTS := 8192
const MAX_BYTES := HEADER + MAX_EVENTS * STRIDE + DIGEST
const RATE := 16000
const MAX_SAMPLES := 120 * RATE

# Stable byte indices. Any incompatible change requires a new magic/version.
const PHONES := ["pau","aa","ae","ah","ao","aw","ax","ay","b","ch","d","dh","eh","er",
	"ey","f","g","hh","ih","iy","jh","k","l","m","n","ng","ow","oy","p","r","s","sh",
	"t","th","uh","uw","v","w","y","z","zh"]
const SHAPES := {
	"pau":"rest",
	"b":"closed","m":"closed","p":"closed",
	"f":"teeth","v":"teeth",
	"d":"tongue","dh":"tongue","t":"tongue","l":"tongue","th":"tongue","n":"tongue",
	"ih":"wide","iy":"wide","eh":"wide","ey":"wide","y":"wide",
	"aa":"open","ah":"open","ae":"open","ay":"open","ax":"open","hh":"open",
	"g":"open","k":"open","ng":"open",
	"ao":"round","ow":"round","oy":"round","aw":"round","er":"round",
	"uw":"pucker","w":"pucker","uh":"pucker","r":"pucker",
	"s":"hiss","z":"hiss","sh":"hiss","zh":"hiss","ch":"hiss","jh":"hiss"
}
const GAPS := {
	"rest":0.0,"closed":0.0,"teeth":0.14,"tongue":0.32,"wide":0.43,
	"open":0.86,"round":0.63,"pucker":0.26,"hiss":0.11
}
const MANNER := {
	"aa":1.0,"ae":0.84,"ax":0.40,"ah":0.64,"ao":0.82,"aw":0.81,"eh":0.59,
	"ey":0.52,"iy":0.30,"y":0.26,"k":0.39,"g":0.42,"ng":0.32,"hh":0.46,
	"r":0.32,"er":0.39,"w":0.18,"uw":0.23,"th":0.27,"dh":0.25,"l":0.44
}

static func _hash(bytes:PackedByteArray) -> PackedByteArray:
	var context := HashingContext.new()
	context.start(HashingContext.HASH_SHA256)
	context.update(bytes)
	return context.finish()

static func _valid(key:String,pcm:PackedByteArray) -> bool:
	return key.length()==64 and key.is_valid_hex_number(false) and key==key.to_lower() and \
		pcm.size()>0 and pcm.size()<=MAX_SAMPLES*2 and pcm.size()%2==0

static func encode(key:String,pcm:PackedByteArray,events:Variant) -> PackedByteArray:
	var out := PackedByteArray()
	if not _valid(key,pcm) or not events is Array or events.is_empty() or events.size()>MAX_EVENTS: return out
	out.append_array(MAGIC.to_ascii_buffer())
	out.append_array(key.hex_decode())
	out.append_array(_hash(pcm))
	out.resize(HEADER+STRIDE*events.size())
	var prev := 0
	var samples := pcm.size() >> 1
	var offset := HEADER
	for event in events:
		if not event is Array or event.size()!=2 or not event[1] is String: return PackedByteArray()
		var end = event[0]
		var id := PHONES.find(event[1])
		if id<0 or not (end is int or end is float) or not is_finite(end) or end!=floorf(end) \
				or end<=prev or end>samples: return PackedByteArray()
		prev=int(end)
		out.encode_u32(offset,prev)
		out[offset+4]=id
		offset+=STRIDE
	if prev!=samples: return PackedByteArray()
	out.append_array(_hash(out))
	return out

static func decode(key:String,pcm:PackedByteArray,bytes:PackedByteArray) -> Array:
	if not _valid(key,pcm) or bytes.size()>MAX_BYTES: return []
	var limit := bytes.size()-DIGEST
	if limit<=HEADER or (limit-HEADER)%STRIDE!=0: return []
	if bytes.slice(0,8)!=MAGIC.to_ascii_buffer() or bytes.slice(8,40).hex_encode()!=key: return []
	if bytes.slice(40,HEADER)!=_hash(pcm) or bytes.slice(limit)!=_hash(bytes.slice(0,limit)): return []
	var prev := 0
	var events := []
	for i in range(HEADER,limit,STRIDE):
		var end := bytes.decode_u32(i)
		var id := bytes[i+4]
		if end<=prev or id>=PHONES.size(): return []
		events.append([end,PHONES[id]])
		prev=end
	if prev!=(pcm.size() >> 1): return []
	return events

static func read_cues(key:String,pcm:PackedByteArray,root:String) -> Array:
	if not _valid(key,pcm): return []
	var f:=FileAccess.open(root+key+EXT,FileAccess.READ)
	if not f or f.get_length()>MAX_BYTES: return []
	return decode(key,pcm,f.get_buffer(f.get_length()))

static func rest() -> Dictionary:
	return {"phone":"pau","shape":"rest","next_shape":"rest","weight":0.0,"openness":0.0}

static func _gap(phone:String) -> float:
	return MANNER.get(phone,GAPS[SHAPES[phone]])

static func sample(events:Array,frame:int) -> Dictionary:
	if events.is_empty() or frame<0 or frame>=events.back()[0]: return rest()
	var lo := 0
	var hi := events.size()-1
	while lo<hi:
		var mid := (lo+hi) >> 1
		if frame<events[mid][0]: hi=mid
		else: lo=mid+1
	var phone:String=events[lo][1]
	var shape:String=SHAPES[phone]
	if shape=="rest": return rest()
	var next:String=events[lo+1][1] if lo+1<events.size() else "pau"
	var end:int=events[lo][0]
	var start:int=events[lo-1][0] if lo>0 else 0
	# Preserve the center of even the shortest phoneme. Hold lip closures
	# nearly to the release, then anticipate the following target smoothly.
	var lead := mini(112 if shape=="closed" else 560, floori((end-start)*0.4))
	var weight := smoothstep(float(end-lead),float(end),float(frame)) if lead>0 else 0.0
	var openness := lerpf(_gap(phone),_gap(next),weight)
	return {"phone":phone,"shape":shape,"next_shape":SHAPES[next],"weight":weight,"openness":openness}
