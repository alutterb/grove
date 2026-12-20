@tool
extends RefCounted
## A closed vocabulary of solids with strictly bounded expansion. The serialized
## record contains data only. Angles are in degrees. Anchors name the first
## instance of an earlier solid, so even a hand-edited file cannot form a cycle.
const AXES={"x":Vector3.RIGHT,"y":Vector3.UP,"z":Vector3.BACK}
const FORMS={
	"box":["at","size"],"ball":["at","size"],
	"rod":["start","end","radius"],"ring":["at","axis","radius","tube"]
}
const COMMON=["name","shape","channel","anchor","vary","detail","copies","step","orbit"]
const EXTRA={"box":["bevel","rotate"],"ball":["rotate"],"rod":["tip"],"ring":[]}

static func _number(n,lo,hi,whole:=false)->bool:
	return (n is float or n is int) and is_finite(n) and n>=lo and n<=hi and (not whole or int(n)==n)

static func _xyz(a,lo:float=-64,hi:float=64)->bool:
	return a is Array and a.size()==3 and _number(a[0],lo,hi) and _number(a[1],lo,hi) and _number(a[2],lo,hi)

static func _text(a,n)->bool:
	if not a is String or a.strip_edges()!=a or a.is_empty() or a.length()>n:return false
	for i in a.length():
		if a.unicode_at(i)<32:return false
	return true

static func _v(a)->Vector3:
	return Vector3(a[0],a[1],a[2])

static func validate(d,channels:Array)->String:
	if not d is Dictionary or d.size()!=2 or not _text(d.get("title"),80) or not d.get("parts") is Array:
		return "Provide a design title and an ordered set of named parts."
	if d.parts.is_empty() or d.parts.size()>64:return "Include 1 to 64 named parts in a design."
	var seen={}
	var instances=0
	var permanent=false
	for p in d.parts:
		if not p is Dictionary or not _text(p.get("name"),40) or seen.has(p.name.to_lower()):
			return "Use unique part names of 1 to 40 characters."
		var label=p.name+" — "
		var kind=p.get("shape")
		if not kind is String or not FORMS.has(kind) or not p.has_all(FORMS[kind]) or p.get("channel") not in channels:
			return label+"use a box, ball, rod or ring and choose one of the five color channels."
		for key in p:
			if key not in COMMON and key not in FORMS[kind] and key not in EXTRA[kind]:
				return label+"unexpected field for a "+kind+"."
		for key in ["at","start","end","step"]:
			if p.has(key) and not _xyz(p[key]):return label+"use XYZ coordinates between -64 and 64."
		if p.has("size") and not _xyz(p.size,0.001,64):return label+"use positive dimensions from 0.001 to 64."
		for key in ["radius","tube","bevel","tip"]:
			if p.has(key) and not _number(p[key],0.001,64):return label+"use a "+key+" from 0.001 to 64."
		if kind=="rod" and _v(p.start).distance_to(_v(p.end))<0.000999:
			return label+"place the rod ends at least 0.001 apart."
		if kind=="ring" and (not p.axis is String or not AXES.has(p.axis) or p.tube>=p.radius):
			return label+"choose an X, Y or Z axis and a tube thinner than the ring radius."
		if p.has("rotate") and not _xyz(p.rotate,-3600,3600):return label+"use three angles within ±3600 degrees."
		if p.has("anchor") and (not _text(p.anchor,40) or not seen.has(p.anchor.to_lower())):
			return label+"choose an earlier part as the anchor."
		if p.has("vary") and not _number(p.vary,1,45,true):return label+"vary by 1 to 45 whole percent."
		if p.has("detail"):
			if not _number(p.detail,1,2,true):return label+"request medium or near detail."
		else:permanent=true
		if p.has("copies"):
			if not _number(p.copies,2,32,true) or p.has("step")==p.has("orbit"):
				return label+"repeat 2 to 32 times with a step or an axis and pivot."
			if p.has("step") and _v(p.step).length()<0.000999:return label+"use a nonzero step."
			if p.has("orbit"):
				var orbit=p.orbit
				if not orbit is Dictionary or orbit.size()!=2 or not orbit.get("axis") is String or not AXES.has(orbit.axis) or not _xyz(orbit.get("at")):
					return label+"choose an axis and a pivot for the circular array."
		elif p.has("step") or p.has("orbit"):return label+"specify how many copies to make."
		instances+=int(p.get("copies",1))
		if instances>256:return "A design may expand to at most 256 solids."
		seen[p.name.to_lower()]=true
	return "" if permanent else "Keep at least one part visible at all distances."

static func build(b,spec:Dictionary):
	var centers={}
	var level=b.detail
	for p in spec.design.parts:
		var base=centers.get(p.get("anchor","").to_lower(),Vector3.ZERO)
		var rod=p.shape=="rod"
		var mid=(_v(p.start)+_v(p.end))*0.5 if rod else _v(p.at)
		centers[p.name.to_lower()]=base+mid
		if p.get("detail",0)>level:continue
		var n=int(p.get("copies",1))
		var bevel=level==2 and p.has("bevel")
		if b.measuring:
			match p.shape:
				"box":b.total+=n*(44 if bevel else 12)
				"ball":b.total+=n*[24,48,168][level]
				"rod":b.total+=n*[16,32,48][level]
				"ring":b.total+=n*[48,96,288][level]
			continue
		if b.capture_parts:b.mark_part(p)
		var tint=b.get(p.channel)
		var scale_factor=1.0
		if p.has("vary"):
			# Each name gets its own stream. Editing or reordering other parts
			# cannot reshuffle this one. Repetitions share a scale for symmetry.
			b.rng.seed=65536*int(p.name.to_lower().hash())+b.seed
			scale_factor+=b.rng.randf_range(-1.0,1.0)*float(p.vary)*0.01
		var tilt=Basis.from_euler(_v(p.rotate)*(PI/180.0)) if p.has("rotate") else Basis.IDENTITY
		for i in n:
			var basis=Basis.IDENTITY
			var center=base+mid
			if i>0:
				if p.has("orbit"):
					basis=Basis(AXES[p.orbit.axis],TAU*i/n)
					var pivot=base+_v(p.orbit.at)
					center=pivot+basis*(center-pivot)
				else:center+=_v(p.step)*i
			match p.shape:
				"box":b.box(center,_v(p.size)*scale_factor,tint,p.bevel*scale_factor if bevel else 0.0,basis*tilt)
				"ball":b.ball(center,_v(p.size)*scale_factor,tint,[6,8,12][level],[3,4,8][level],basis*tilt)
				"rod":
					var delta=basis*(_v(p.end)-mid)*scale_factor
					b.rod(center-delta,center+delta,p.radius*scale_factor,tint,[4,8,12][level],p.get("tip",p.radius)*scale_factor)
				"ring":b.ring(center,basis*AXES[p.axis],p.radius*scale_factor,p.tube*scale_factor,tint,[8,12,24][level],[3,4,6][level])

