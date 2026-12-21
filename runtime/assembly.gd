@tool
extends RefCounted
## Render solids in order so anchors can use earlier centers.
const AXES={"x":Vector3.RIGHT,"y":Vector3.UP,"z":Vector3.BACK}
const FORMS={
	"box":["at","size"],"ball":["at","size"],
	"rod":["start","end","radius"],"ring":["at","axis","radius","tube"]
}

static func _number(n)->bool:
	return (n is float or n is int) and is_finite(n)

static func _xyz(a)->bool:
	return a is Array and a.size()==3 and a.all(_number)

static func _v(a)->Vector3:
	return Vector3(a[0],a[1],a[2])

static func validate(d,channels:Array)->String:
	if not d is Dictionary or not d.get("title") is String or not d.get("parts") is Array:
		return "Missing assembly data."
	for p in d.parts:
		if not p is Dictionary or not p.get("name") is String or not p.get("anchor","") is String:
			return "Missing part name or invalid anchor."
		var kind=p.get("shape")
		if not FORMS.has(kind) or not p.has_all(FORMS[kind]) or p.get("channel") not in channels:
			return "Unknown part geometry or channel."
		for key in ["at","start","end","step","size","rotate"]:
			if p.has(key) and not _xyz(p[key]): return "Invalid part vector."
		for key in ["radius","tube","bevel","tip","vary","detail","copies"]:
			if p.has(key) and not _number(p[key]): return "Nonnumeric part field."
		if kind=="ring" and not AXES.has(p.axis): return "Unknown ring axis."
		if p.has("orbit"):
			var orbit=p.orbit
			if not orbit is Dictionary or not AXES.has(orbit.get("axis")) or not _xyz(orbit.get("at")):
				return "Unknown orbit axis or pivot."
	return ""

static func build(b,spec:Dictionary):
	var centers={}
	var level=b.detail
	for p in spec.design.parts:
		var base=centers.get(p.get("anchor","").to_lower(),Vector3.ZERO)
		var rod=p.shape=="rod"
		var mid=(_v(p.start)+_v(p.end))*0.5 if rod else _v(p.at)
		centers[p.name.to_lower()]=base+mid
		if p.get("detail",0)>level:continue
		var copies=p.get("copies",1)
		if copies<=0: continue
		# Stop the dry count before multiplication can overflow.
		if b.measuring and copies>8192:
			b.total=8193
			return
		var n=int(copies)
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
				elif p.has("step"):center+=_v(p.step)*i
			match p.shape:
				"box":b.box(center,_v(p.size)*scale_factor,tint,p.bevel*scale_factor if bevel else 0.0,basis*tilt)
				"ball":b.ball(center,_v(p.size)*scale_factor,tint,[6,8,12][level],[3,4,8][level],basis*tilt)
				"rod":
					var delta=basis*(_v(p.end)-mid)*scale_factor
					b.rod(center-delta,center+delta,p.radius*scale_factor,tint,[4,8,12][level],p.get("tip",p.radius)*scale_factor)
				"ring":b.ring(center,basis*AXES[p.axis],p.radius*scale_factor,p.tube*scale_factor,tint,[8,12,24][level],[3,4,6][level])

