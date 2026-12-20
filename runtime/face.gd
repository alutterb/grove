@tool
extends RefCounted
## A small, skinned morph surface for the brows, cheeks and lips. The face
## stays in head bind space, so every channel follows the original skeleton.
## Geometry is shared. Blend weights and bone poses belong to each actor.
const MOODS={
	# Inner and outer brow lift on each side in mm, cheek lift, left and
	# right lip-corner lift in mm, eye opening. Character faces local +Z.
	"neutral":[0,0,0,0,0,0,0,1.0],
	"happy":[3,1,3,1,1,16,16,0.69],
	"sad":[11,-7,11,-7,-0.15,-12,-12,0.80],
	"angry":[-10,7,-10,7,0.22,-7,-7,0.67],
	"surprised":[12,8,12,8,-0.2,1,1,1.25],
	"worried":[9,-5,7,-7,0.12,-8,-3,1.12],
	"curious":[-3,1,12,5,0.32,0,9,0.98]
}
const CHANNELS=["Open","Spread","Narrow","Incisors","Tongue","Protrude","Seal",
	"happy","sad","angry","surprised","worried","curious",
	"LiftL","LiftR","DropL","DropR"]
const SHAPES={
	# width, fraction of aperture occupied by teeth, fraction occupied
	# by tongue, forward projection, lip compression
	"rest":[1.0,0.0,0.0,0.0,0.0],
	"closed":[0.94,0.0,0.0,0.16,1.0],
	"teeth":[1.0,0.72,0.0,0.02,0.0],
	"tongue":[1.06,0.20,0.58,0.03,0.0],
	"wide":[1.27,0.30,0.17,0.0,0.0],
	"open":[1.06,0.13,0.24,0.0,0.0],
	"round":[0.72,0.02,0.11,0.56,0.0],
	"pucker":[0.49,0.0,0.02,1.0,0.0],
	"hiss":[1.13,0.59,0.05,0.21,0.0]
}
const MOUTH_Y=1.551
const HALF_WIDTH=0.038
const GAP=0.034
const CACHE_LIMIT=24
static var _cache:Dictionary={}

static func create(rig)->MeshInstance3D:
	var key=JSON.stringify([rig.height,rig.width,rig.legs,rig.style=="pilot",rig.simple,rig.skin.to_html(),rig.hair.to_html()],"",true,true)
	var geometry=_cache.get(key)
	if geometry==null:
		geometry=new()._mesh(rig)
		if _cache.size()>=CACHE_LIMIT: _cache.erase(_cache.keys()[0])
	else: _cache.erase(key)
	_cache[key]=geometry
	var face=MeshInstance3D.new()
	face.name="Face"
	face.mesh=geometry
	face.skin=rig.binding
	face.skeleton=NodePath("..")
	face.extra_cull_margin=0.05
	return face

static func apply(rig,expression:Dictionary,sample:Dictionary):
	var mood=expression.get("mood","neutral")
	var intensity=clampf(float(expression.get("intensity",1)),0,1)
	# Idle actors keep their cached expression. A blink still updates
	# the Eyes bone independently. Speaking actors always sample the line.
	var still=sample.is_empty()
	if still and rig.rest_mood==mood and rig.rest_intensity==intensity:
		_eye_pose(rig,mood,intensity)
		return
	rig.rest_mood=mood if still else ""
	rig.rest_intensity=intensity
	var a:Array=SHAPES.get(sample.get("shape","rest"),SHAPES.rest)
	var b:Array=SHAPES.get(sample.get("next_shape",""),a)
	var weight=clampf(float(sample.get("weight",0)),0,1)
	var width=lerpf(a[0],b[0],weight)
	var gap=clampf(float(sample.get("openness",0)),0,1)
	var face:MeshInstance3D=rig.face
	face.set_blend_shape_value(0,gap)
	face.set_blend_shape_value(1,maxf(0,width-1.0))
	face.set_blend_shape_value(2,maxf(0,1.0-width))
	face.set_blend_shape_value(3,gap*lerpf(a[1],b[1],weight))
	face.set_blend_shape_value(4,gap*lerpf(a[2],b[2],weight))
	face.set_blend_shape_value(5,lerpf(a[3],b[3],weight))
	face.set_blend_shape_value(6,lerpf(a[4],b[4],weight))
	for i in range(7,13):
		face.set_blend_shape_value(i,intensity if CHANNELS[i]==mood else 0.0)
	# The brows retain their full expression while rounded lips resist
	# stretching into a smile. Keep each side independent for curiosity.
	var pose=MOODS.get(mood,MOODS.neutral)
	var resistance=clampf(1-0.40*gap-0.76*lerpf(a[3],b[3],weight),0.10,1.0)
	for side in 2:
		var lift=pose[5+side]*intensity*resistance/16.0
		face.set_blend_shape_value(13+side,maxf(lift,0))
		face.set_blend_shape_value(15+side,maxf(-lift,0))
	_eye_pose(rig,mood,intensity)
	rig.skeleton.set_bone_pose_scale(rig.bones.Mouth,Vector3(width,1+gap*2.9,1))

static func _eye_pose(rig,mood:String,intensity:float):
	var eyes=lerpf(1,MOODS.get(mood,MOODS.neutral)[7],intensity)
	rig.skeleton.set_bone_pose_scale(rig.bones.Eyes,Vector3(1,rig.blink*eyes,1))

var _points=PackedVector3Array()
var _normals=PackedVector3Array()
var _colors=PackedColorArray()
var _deltas:Array[PackedVector3Array]=[]
var _indices=PackedInt32Array()
var _fit:Vector3
var _hip_offset:float
var _simple:bool
var _cap:bool

func _point(p:Vector3,normal:Vector3,color:Color,offsets:Dictionary)->int:
	_points.append(p*_fit+Vector3.UP*_hip_offset)
	_normals.append((normal/_fit).normalized())
	_colors.append(color)
	for i in CHANNELS.size():
		_deltas[i].append(offsets.get(CHANNELS[i],Vector3.ZERO)*_fit)
	return _points.size()-1

func _mesh(rig)->ArrayMesh:
	_fit=Vector3(rig.width,rig.torso,rig.height)
	_hip_offset=rig.HIP*(rig.legs-rig.torso)
	_simple=rig.simple
	_cap=rig.style=="pilot"
	for name in CHANNELS:_deltas.append(PackedVector3Array())
	for side in [-1,1]:
		_brow(side,rig.hair.darkened(0.15))
		_cheek(side,rig.skin.lerp(Color("e45d52"),0.36))
	_lips(rig.skin)
	var geometry=ArrayMesh.new()
	geometry.blend_shape_mode=Mesh.BLEND_SHAPE_MODE_RELATIVE
	var shapes:Array[Array]=[]
	for i in CHANNELS.size():
		geometry.add_blend_shape(CHANNELS[i])
		var shape=[]
		shape.resize(Mesh.ARRAY_MAX)
		shape[Mesh.ARRAY_VERTEX]=_deltas[i]
		# These shallow ribbons retain their unit normals as they move.
		# A packed zero normal would decode to a spurious backward vector.
		shape[Mesh.ARRAY_NORMAL]=_normals
		shapes.append(shape)
	var arrays=[]
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX]=_points
	arrays[Mesh.ARRAY_NORMAL]=_normals
	arrays[Mesh.ARRAY_INDEX]=_indices
	arrays[Mesh.ARRAY_COLOR]=_colors
	var joints=PackedInt32Array()
	var weights=PackedFloat32Array()
	joints.resize(4*_points.size())
	weights.resize(4*_points.size())
	for i in _points.size():
		joints[4*i]=rig.bones.Head
		weights[4*i]=1.0
	arrays[Mesh.ARRAY_BONES]=joints
	arrays[Mesh.ARRAY_WEIGHTS]=weights
	geometry.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays,shapes)
	var material=StandardMaterial3D.new()
	material.vertex_color_use_as_albedo=true
	material.vertex_color_is_srgb=true
	material.roughness=0.85
	geometry.surface_set_material(0,material)
	return geometry

func _strip(i:int,n:int,reverse:bool):
	if reverse:_indices.append_array(PackedInt32Array([i,i+n+1,i+1,i,i+n,i+n+1]))
	else:_indices.append_array(PackedInt32Array([i,i+1,i+n+1,i,i+n+1,i+n]))

func _brow(side:int,color:Color):
	var steps=2 if _simple else 4
	var rows=2 if _simple else 3
	var first=_points.size()
	for j in steps+1:
		var t=float(j)/steps
		var offsets={}
		for mood in MOODS:
			var v=MOODS[mood]
			var dy=lerpf(v[0],v[1],t) if side<0 else lerpf(v[2],v[3],t)
			if _cap:dy*=0.61
			offsets[mood]=Vector3(0,dy*0.001,0)
		var arch=4.0*t*(1.0-t)
		var y=(1.654 if _cap else 1.658)+0.004*arch-0.003*t
		var z=(0.130 if _simple else 0.141)-t*0.021+0.005*arch
		for k in rows:
			var f=float(k)/(rows-1)
			var p=Vector3((0.027+t*0.067)*side,y+(f-0.5)*(0.009+0.003*arch-0.005*t),z+0.002*sin(f*PI))
			_point(p,Vector3(t*0.55*side,f-0.5,1),color,offsets)
			if j>0 and k>0:_strip(first+(j-1)*rows+k-1,rows,side<0)

func _cheek(side:int,color:Color):
	var n=3 if _simple else 10
	var p=Vector3(0.080*side,1.589,0.121 if _simple else 0.125)
	var normal=Vector3(0.58*side,0,1)
	var offsets={}
	for mood in MOODS:offsets[mood]=Vector3(-0.003*side,0.009,0.003)*MOODS[mood][4]
	var center=_point(p+Vector3.BACK*0.002,normal,color,offsets)
	for i in n:
		var t=i*TAU/n
		var d=Vector3(0.020*cos(t),0.0065*sin(t),-0.012*side*cos(t))
		_point(p+d,normal,color,offsets)
		_indices.append_array(PackedInt32Array([center,center+1+(i+1)%n,center+1+i]))

func _lips(skin:Color):
	# Bottom to top. The teeth and tongue boundaries share the current
	# aperture. When the lips meet there is no residual tooth or tongue.
	var steps=4 if _simple else 8
	var lip=skin.lerp(Color("853d46"),0.65)
	var colors=[lip.lightened(0.12), Color("df6b70"), Color("482335"), Color("fff6e6"), lip.darkened(0.18)]
	if not _simple:colors.append(lip)
	for band in colors.size():
		var first=_points.size()
		for j in steps+1:
			var t=2.0*j/steps-1.0
			var arch=sqrt(maxf(0,1-t*t))
			for k in 2:
				var row=band+k
				var lower=row<=2
				var rim=(-0.0032 if row==0 else (0.0018 if row==5 else (0.0036 if row==6 else 0.0)))
				if _simple and row==5:rim=0.0032
				var offsets={}
				var p=Vector3(t*HALF_WIDTH,MOUTH_Y+arch*(rim+(-0.0010 if lower else 0.0010)),0.131 if _simple else 0.141)
				p.z-=0.0035*t*t
				if rim:p.z+=0.001
				offsets.Spread=Vector3.RIGHT*p.x
				offsets.Narrow=Vector3.LEFT*p.x
				offsets.Open=Vector3(0,GAP*arch*(-0.77 if lower else 0.23),(-0.006 if lower else 0.001)*arch)
				if row==2:offsets.Tongue=Vector3(0,GAP*arch,0.007*arch)
				if row==3:offsets.Incisors=Vector3(0,-GAP*arch,-0.007*arch)
				offsets.Protrude=Vector3(0,0,0.009*arch+0.002)
				offsets.Seal=Vector3(0,(-rim*0.5+(0.00055 if lower else -0.00055))*arch,0)
				var side="L" if t<0 else "R"
				var delta=0.016*t*t
				offsets["Lift"+side]=Vector3(0,delta,0.13*delta)
				offsets["Drop"+side]=-offsets["Lift"+side]
				_point(p,Vector3(0.21*t,0.0,1),colors[band],offsets)
			if j>0:_strip(first+(j-1)*2,2,false)

