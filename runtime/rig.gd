@tool
extends RefCounted
## Shared human motion, individually fitted to each actor's skeleton.
## The body is skinned in bind space. Rigid items follow a named bone.
const Face=preload("res://runtime/face.gd")
const Retarget=preload("res://runtime/retarget.gd")
const ENUM = {
	"body":["tall","compact","regular"],
	"style":["traveler","pilot","mechanic"],
	"gait":["brisk","steady","measured"],
	"gesture":["reserved","relaxed","lively"],
	"stance":["neutral","guarded"],
	"detail":["full","simple"]
}
const SOCKETS={"left hand":"HandL","right hand":"HandR","back":"Spine","head":"Head"}
const SLOTS={
	"lantern":["left hand","right hand"],
	"baton":["left hand","right hand"],
	"pack":["back"],
	"hat":["head"]
}
const REST_HEIGHT = 1.80
const HIP = 0.87
const ANKLE = 0.105
const FINGERS = 0.805 - 0.662
const PROBE = 0.28
const STEP = 0.45
const UP = Vector3.UP
const X = Vector3.RIGHT
const Z = Vector3.BACK
const CENTER = Vector3.ZERO
const INK = Color("172536")
const PANTS = Color("344051")
const LEATHER = Color("743e33")
const HONEY = Color("fbb74e")
const LIGHT = Color("ffeac0")
const TEAL = Color("4eccc1")
const MOVERS = ["Spine","Head","ArmL","ForearmL","ArmR","ForearmR","ThighL","ShinL","FootL","ThighR","ShinR","FootR"]
const CLIPS = ["Idle","Walk","Talk","Turn","Guard"]
const CADENCE={"brisk":1.15,"measured":0.86,"steady":1.0}
static var libraries:Dictionary={}
# Only geometry is shared. Each actor retains its own armature and playback state.
const CACHE_LIMIT=24
static var wardrobe:Dictionary={}
static var costs:Dictionary={}

static func _valid_color(hue:Variant)->bool:
	return hue is String and hue.length()==7 and hue.begins_with("#") and Color.html_is_valid(hue)

static func _check_accessory(item:Variant)->String:
	if not item is Dictionary or item.size()!=3 or not item.has_all(["item","socket","color"]):
		return "An accessory needs an item, socket and color."
	if not item.item is String or item.item not in SLOTS: return "Choose a lantern, baton, pack or hat."
	if not item.socket is String or item.socket not in SLOTS[item.item]:
		return "Attach the "+item.item+" to the "+" or ".join(SLOTS[item.item])+"."
	if not _valid_color(item.color): return "Use a six-digit #rrggbb accessory color."
	return ""

static func validate(value:Variant) -> String:
	if not value is Dictionary: return "Rig needs an object."
	for key in value:
		if key=="height":
			var n=value.height
			if not (n is int or n is float) or not is_finite(n) or n<1.45 or n>2.1:
				return "Choose an actor height from 1.45 to 2.10 meters."
		elif key in ["width","leg_ratio"]:
			var n=value[key]
			var limits=[0.8,1.25] if key=="width" else [0.90,1.10]
			if not (n is int or n is float) or not is_finite(n) or n<limits[0] or n>limits[1]:
				return "Choose a %s multiplier from %.2f to %.2f."%[key.replace("_"," "),limits[0],limits[1]]
		elif key=="accessory":
			var issue=_check_accessory(value.accessory)
			if issue: return issue
		elif key=="motion":
			var issue=Retarget.validate(value.motion)
			if issue: return issue
		elif key in ["skin","hair"]:
			if not _valid_color(value[key]):
				return "Use a six-digit #rrggbb color for "+key+"."
		elif key=="feet":
			if not value.feet is bool: return "Foot placement needs true or false."
		elif key=="reach":
			var target=value.reach
			if not target is Dictionary or target.size()!=3 or not target.get("prop") is String or target.prop.is_empty():
				return "A reach needs a prop, hand and contact height."
			if target.get("hand") not in ["left","right"]: return "Choose the left or right hand."
			var h=target.get("height")
			if not (h is int or h is float) or not is_finite(h) or h<0.3 or h>2.4:
				return "Set the contact height between 0.3 and 2.4 meters."
		elif not ENUM.has(key):
			return "Unknown rig property "+str(key)+"."
		elif not value[key] is String or not value[key] in ENUM[key]:
			return "Choose a rig "+key+" from "+", ".join(ENUM[key])+"."
	if value.has("accessory") and value.has("reach") and value.accessory.socket==value.reach.hand+" hand":
		return "Free the reaching hand or move the accessory to the other hand."
	return ""

static func make(def:Dictionary)->Node3D:
	var rig = new()
	return rig._build(def)

## Count instantiated surfaces, including a carried item, excluding the ground
## contact decal that Art adds. Only topology changes invalidate this key.
static func triangles(def:Dictionary)->int:
	if not def.has("rig"): return 0
	var rig=def.get("rig",{})
	var key=[rig.get("style","traveler"),rig.get("detail","full"),rig.get("accessory",{}).get("item","")]
	if not costs.has(key):
		var figure=make(def)
		var total=0
		for part in figure.find_children("*","MeshInstance3D",true,false):
			var geometry:Mesh=part.mesh
			for i in geometry.get_surface_count():
				var count=geometry.surface_get_array_index_len(i)
				if count<=0: count=geometry.surface_get_array_len(i)
				total+=floori(count/3.0)
		figure.free()
		costs[key]=total
	return costs[key]

static func animate(model:Node3D,t:float,moving:bool,talking:bool)->void:
	if model.has_meta("grove_rig"):
		model.get_meta("grove_rig")._pose(model,t,moving,talking)

static func contacts(model:Node3D,props:Dictionary,preview:bool=false)->void:
	if not model.has_meta("grove_rig") or not model.is_inside_tree(): return
	var actor=model.get_meta("grove_rig")
	if actor.spec.get("feet",false): actor._plant(props,preview)
	if actor.spec.has("reach"):
		var id=actor.spec.reach.prop
		var prop=props.get("props."+id,{}).get("node") if preview else props.get(id)
		if is_instance_valid(prop) and prop.is_inside_tree() and prop.is_visible_in_tree():
			actor._reach(prop,preview)

## Apply the current line's direction and viseme after posing the body.
static func perform(model:Node3D,line_expression:Dictionary,sample:Dictionary)->void:
	if not model.has_meta("grove_rig"):return
	var rig=model.get_meta("grove_rig")
	Face.apply(rig,line_expression if line_expression else rig.expression,sample)

static func speak(model:Node3D,amount:float)->void:
	if model.has_meta("grove_rig"):
		model.get_meta("grove_rig")._mouth(clampf(amount,0.0,1.0))

# The walking clip is solved for a canonical leg. For half a cycle the
# ankle translates linearly backwards relative to the pelvis. The return
# path is cubic and has the same velocity at liftoff and touchdown.
static func _step(q:float,stride:float)->Vector3:
	var step_phase=fposmod(q,1.0)
	var landing=step_phase<0.5
	var k=fposmod(step_phase*2.0,1.0)
	var horizontal=stride*(0.5-k if landing else -0.5+k*(-1+k*(6-4*k)))
	var vertical=0.0 if landing else 0.134*pow(sin(PI*k),2)
	return Vector3(horizontal,vertical,0)

static func _pose_key(clip:String,t:float,stride:float)->Dictionary:
	var a=t*TAU
	var bend=sin(a)
	var slope=cos(a)
	var lean=0.023*bend
	var p={"Pelvis":UP*(HIP-0.004),"Spine":Vector3(lean,0,0),"Head":Vector3(-lean*0.85,0.068*slope,0)}
	for side in [-1,1]:
		var end="L" if side<0 else "R"
		p["Arm"+end]=Vector3(0.08,0,side*(0.12+lean))
		p["Forearm"+end]=Vector3(-0.29,0,-side*0.10)
		p["Thigh"+end]=Vector3(-0.09,0,0)
		p["Shin"+end]=Vector3(0.18,0,0)
		p["Foot"+end]=Vector3(-0.09,0,0)
	match clip:
		"Talk":
			p.Spine=Vector3(0.036+0.03*bend,-0.08+0.06*slope,0.016*bend)
			p.Head=Vector3(0.04+0.082*sin(2*a),0.10*slope,0.058*bend)
			p.ArmR=Vector3(-0.26+0.10*bend,0.14,0.21)
			p.ForearmR=Vector3(-1.11-0.31*slope,-0.19,-0.18)
			p.ForearmL=Vector3(-0.61-0.19*bend,0.09,0.24)
		"Guard":
			p.Spine=Vector3(0.21+0.04*bend,-0.18,0)
			p.Head=Vector3(-0.11,0.24,0)
			p.Pelvis=UP*(HIP-0.043)
			for side in [-1,1]:
				var end="L" if side<0 else "R"
				p["Arm"+end]=Vector3(-0.54+0.14*side,0,side*0.24)
				p["Forearm"+end]=Vector3(-1.84,-side*0.49,-side*0.25)
				p["Thigh"+end]=Vector3(-0.33,0,0)
				p["Shin"+end]=Vector3(0.66,0,0)
				p["Foot"+end]=Vector3(-0.33,0,0)
		"Turn":
			p.Spine=Vector3(0.04,0.20,0.064)
			p.Head=Vector3(0.01,0.31,0)
		"Walk":
			var length=HIP-ANKLE
			var stance_z=stride*(0.5-fposmod(2*t,1.0))
			var hip_y=ANKLE+sqrt(length*length-stance_z*stance_z)-0.004
			p.Pelvis=UP*hip_y
			p.Spine=Vector3(0.055,0.102*slope,0.041*bend)
			p.Head=Vector3(-0.046,-0.094*slope,-0.022*bend)
			for side in [-1,1]:
				var end="L" if side<0 else "R"
				var foot=_step(t+0.5 if side<0 else t,stride)
				var drop=hip_y-ANKLE-foot.y
				var ext=sqrt(drop*drop+foot.x*foot.x)
				var knee=2*acos(clampf(ext/length,0,1))
				var hip=-atan2(foot.x,drop)-0.5*knee
				p["Thigh"+end]=Vector3(hip,0,0)
				p["Shin"+end]=Vector3(knee,0,0)
				p["Foot"+end]=Vector3(-hip-knee+1.8*foot.y,0,0)
				p["Arm"+end]=Vector3(0.035+0.386*side*slope,0,side*0.11)
				p["Forearm"+end]=Vector3(-0.44+0.14*side*slope,0,-side*0.045)
	return p

static func _motions(gait:String)->AnimationLibrary:
	if libraries.has(gait): return libraries[gait]
	var motions=AnimationLibrary.new()
	for clip in CLIPS:
		var motion=Animation.new()
		motion.length=1
		motion.loop_mode=Animation.LOOP_LINEAR
		motion.add_track(Animation.TYPE_POSITION_3D)
		motion.track_set_path(0,"Skeleton3D:Pelvis")
		for bone in MOVERS:
			var track=motion.add_track(Animation.TYPE_ROTATION_3D)
			motion.track_set_path(track,NodePath("Skeleton3D:"+bone))
		var count=32 if clip=="Walk" else 16
		for frame in count+1:
			var t=frame/float(count)
			var pose=_pose_key(clip,t,STEP/CADENCE[gait])
			motion.position_track_insert_key(0,t,pose.Pelvis)
			for i in MOVERS.size():
				motion.rotation_track_insert_key(i+1,t,Quaternion.from_euler(pose[MOVERS[i]]))
		motions.add_animation(clip,motion)
	libraries[gait]=motions
	return motions

var spec:Dictionary
var height:float
var width:float
var legs:float
var torso:float
var skin:Color
var hair:Color
var coat:Color
var accent:Color
var style:String
var simple:bool
var worn:String
var face:MeshInstance3D
var expression:Dictionary={}
var blink:=1.0
var rest_mood:=""
var rest_intensity:=-1.0
var skeleton:Skeleton3D
var mesh:SurfaceTool
var binding:Skin
var bones:Dictionary={}
var clips:Dictionary={}
var move_weight:=0.0
var guard_weight:=0.0
var speech_weight:=0.0
var turn_weight:=0.0
var cycle:=0.0
var last_time:=-1.0
var phase:=0.0
var last_yaw:=0.0
var prior:=Vector3.ZERO
var plants:Dictionary={}
var transition=preload("res://runtime/transition_support.gd").new()
var preview_steps

func _point(p:Vector3)->Vector3:
	var y=minf(p.y,HIP)*legs+maxf(0,p.y-HIP)*torso
	return Vector3(p.x*width,y,p.z*height)

func _joint(label:String,parent:String,point:Vector3):
	var slot=skeleton.add_bone(label)
	bones[label]=slot
	var origin=_point(point)
	if parent:
		var ancestor=bones[parent]
		skeleton.set_bone_parent(slot,ancestor)
		origin-=skeleton.get_bone_global_rest(ancestor).origin
	skeleton.set_bone_rest(slot,Transform3D(Basis.IDENTITY,origin))
	skeleton.reset_bone_pose(slot)

func _armature():
	_joint("Pelvis","",UP*HIP)
	_joint("Spine","Pelvis",UP*0.987)
	_joint("Head","Spine",UP*1.49)
	_joint("Eyes","Head",Vector3(0,1.627,0.124))
	_joint("Mouth","Head",Vector3(0,1.551,0.135))
	for side in [-1,1]:
		var end="L" if side<0 else "R"
		_joint("Arm"+end,"Spine",Vector3(0.223*side,1.35,0))
		_joint("Forearm"+end,"Arm"+end,Vector3(0.253*side,1.06,0))
		_joint("Hand"+end,"Forearm"+end,Vector3(0.253*side,0.805,0))
		_joint("Thigh"+end,"Pelvis",Vector3(0.104*side,HIP,0))
		_joint("Shin"+end,"Thigh"+end,Vector3(0.104*side,(HIP+ANKLE)*0.5,0))
		_joint("Foot"+end,"Shin"+end,Vector3(0.104*side,ANKLE,0))
	binding=skeleton.create_skin_from_rest_transforms()

func _build(def:Dictionary)->Node3D:
	spec=def.rig
	var body=spec.get("body","regular")
	var fit=Retarget.fit(spec)
	height=fit.height
	legs=fit.legs
	torso=fit.torso
	width=fit.width
	simple=spec.get("detail")=="simple"
	worn=spec.get("accessory",{}).get("item","")
	style=spec.get("style","traveler")
	var index=posmod(hash(str(def.get("name","Actor"))),4)
	phase=index*0.697
	skin=[Color("ecac7f"),Color("a75e44"),Color("bb7956"),Color("e59e72")][index]
	hair=[Color("492c32"),Color("301e35"),Color("352538"),Color("842f24")][index]
	if spec.has("skin"): skin=Color(spec.skin)
	if spec.has("hair"): hair=Color(spec.hair)
	coat=Color.from_string(str(def.get("color","")),Color("348d9c"))
	accent=TEAL if coat.r>coat.g*1.3 else HONEY
	var actor=Node3D.new()
	actor.set_meta("grove_rig",self)
	skeleton=Skeleton3D.new()
	skeleton.name="Skeleton3D"
	actor.add_child(skeleton)
	_armature()
	var player=AnimationPlayer.new()
	player.name="AnimationPlayer"
	player.callback_mode_process=AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	var motions = _motions(spec.get("gait","steady"))
	player.add_animation_library("",motions)
	actor.add_child(player)
	for label in CLIPS: clips[label]=motions.get_animation(label)
	var figure=MeshInstance3D.new()
	figure.name="Character"
	figure.mesh=_garment(body)
	figure.skin=binding
	skeleton.add_child(figure)
	figure.skeleton=NodePath("..")
	face=Face.create(self)
	skeleton.add_child(face)
	expression=def.get("expression",{}).duplicate()
	Face.apply(self,expression,{})
	if worn: _attach(spec.accessory)
	return actor

func _garment(body:String)->ArrayMesh:
	var key=JSON.stringify([body,height,width,legs,style,simple,worn=="hat",worn=="pack",coat.to_html(),skin.to_html(),hair.to_html()],"",true,true)
	return _geometry(key)

func _geometry(key:String,item:Dictionary={})->ArrayMesh:
	if wardrobe.has(key):
		var previous=wardrobe[key]
		wardrobe.erase(key)
		wardrobe[key]=previous
		return previous
	mesh=SurfaceTool.new()
	mesh.begin(Mesh.PRIMITIVE_TRIANGLES)
	var material=StandardMaterial3D.new()
	material.vertex_color_use_as_albedo=true
	material.vertex_color_is_srgb=true
	material.roughness=0.8
	mesh.set_material(material)
	if item:
		_accessory(item.item,Color(item.color))
	else:
		_clothes()
		_face()
	mesh.index()
	var geometry=mesh.commit()
	mesh=null
	if wardrobe.size()>=CACHE_LIMIT: wardrobe.erase(wardrobe.keys()[0])
	wardrobe[key]=geometry
	return geometry

# In bind space the grip lies 7 cm below the wrist. Spine and head offsets
# come from those joints' actual rest transforms, so a new fit re-seats the
# item without modifying its cached mesh or any other actor's skeleton.
func _attach(item:Dictionary):
	var joint=SOCKETS[item.socket]
	var socket=BoneAttachment3D.new()
	socket.name="Accessory"
	skeleton.add_child(socket)
	socket.bone_name=joint
	socket.transform=skeleton.get_bone_global_rest(bones[joint])
	var part=MeshInstance3D.new()
	part.name="Item"
	part.mesh=_geometry(JSON.stringify([item.item,item.color,simple]),item)
	socket.add_child(part)
	match item.socket:
		"back":
			part.position=_point(Vector3(0,1.185,-0.20))-socket.position
			part.scale=Vector3(width,torso,height)
		"head":
			part.position=_point(UP*1.705)-socket.position
			part.scale=Vector3(width,torso,height)
		_:
			part.position=Vector3(0,-0.07*legs,0.009*height)
			part.scale=Vector3.ONE*height

# Unskinned geometry in socket-local coordinates. A single opaque material
# and a single surface per item, with the same detail policy as the wearer.
func _accessory(item:String,tint:Color):
	var trim=tint.darkened(0.38)
	match item:
		"hat":
			_band("",CENTER,0.25,0.019,0.244,trim,16)
			_loft("",CENTER,[Vector4(0.0,0.187,0.183,0),Vector4(0.108,0.155,0.156,0),Vector4(0.145,0.129,0.138,0)],tint,16)
			_band("",UP*0.036,0.187,0.043,0.183,LEATHER,16)
			_box("",Vector3(0,0.036,0.182),Vector3(0.043,0.043,0.012),HONEY,Basis(Z,PI/4))
		"pack":
			_box("",CENTER,Vector3(0.314,0.357,0.164),trim)
			_box("",Vector3(0,0.016,-0.064),Vector3(0.29,0.315,0.106),tint)
			_band("",UP*0.153,0.202,0.102,0.125,tint,12)
			_box("",Vector3(0,-0.074,-0.119),Vector3(0.25,0.113,0.039),trim)
			for side in [-1,1]:
				_box("",Vector3(side*0.078,0.035,-0.125),Vector3(0.036,0.252,0.021),LEATHER)
				_box("",Vector3(side*0.078,0.014,-0.14),Vector3(0.057,0.039,0.016),HONEY)
		"baton":
			_box("",Z*0.134,Vector3(0.04,0.04,0.586),LEATHER,Basis(Z,PI/4))
			_box("",Z*0.261,Vector3(0.052,0.052,0.293),tint)
			for end in [-0.14,0.1,0.413]:
				_box("",Z*end,Vector3(0.063,0.063,0.024),HONEY)
			_oval("",Z*0.457,0.066,0.066,0.07,tint)
		"lantern":
			_box("",CENTER,Vector3(0.022,0.023,0.176),LEATHER)
			for side in [-1,1]:
				_box("",Vector3(0,-0.062,0.081*side),Vector3(0.012,0.135,0.014),HONEY)
			_band("",UP*-0.217,0.089,0.177,0.089,LIGHT,8)
			_loft("",CENTER,[Vector4(-0.142,0.127,0.127,0),Vector4(-0.096,0.058,0.058,0)],tint,8)
			_band("",UP*-0.309,0.117,0.042,0.117,trim,8)
			_band("",UP*-0.329,0.087,0.019,0.087,HONEY,8)
			for side in [-1,1]:
				for front in [-1,1]:
					_box("",Vector3(0.067*side,-0.215,0.067*front),Vector3(0.017,0.17,0.017),tint)


# Mix clips explicitly (manual playback) so that editor previews, headless
# tests and the player all use the same clock. Rotations are local and
# additive to the common rest orientation. Only hip height needs scaling.
func _pose(model:Node3D,t:float,moving:bool,talking:bool)->void:
	var dt=0.01667 if last_time<0 else clampf(t-last_time,0,0.15)
	# Position is measured in parent coordinates but stride is in the
	# actor's own meters. A scaled actor covers a different world distance.
	var step=0.0 if last_time<0 else model.position.distance_to(prior)/maxf(model.basis.z.length(),0.00001)
	var yaw=0.0 if last_time<0 else angle_difference(last_yaw,model.rotation.y)
	last_time=t
	last_yaw=model.rotation.y
	prior=model.position
	var cadence=CADENCE[spec.get("gait","steady")]
	if spec.get("feet",false) and transition.begin(moving,dt,step,yaw):
		cycle=0.5 if transition.leading=="L" else 0.0
	if moving:
		var dist=step if step>0 and step<1.0 else 1.12*dt
		cycle=fposmod(cycle+dist*cadence/(2.0*STEP*legs),1.0)
	var guarded = spec.get("stance")=="guarded" or model.get_meta("grove_guard",false)
	move_weight=move_toward(move_weight,1.0 if moving else 0.0,dt*6.5)
	speech_weight=move_toward(speech_weight,1.0 if talking else 0.0,dt*5.5)
	guard_weight=move_toward(guard_weight,1.0 if guarded and not talking else 0.0,dt*7.0)
	turn_weight=lerpf(turn_weight,clampf(yaw/maxf(dt*4.0,0.001),-1,1),1-exp(-dt*10.0))
	var idle=fposmod(phase+t*0.36,1.0)
	var talk=fposmod(phase+t*0.67,1.0)
	var talk_mix=speech_weight*{"relaxed":0.73,"lively":1.0,"reserved":0.32}[spec.get("gesture","relaxed")]
	var base:Vector3=clips.Idle.position_track_interpolate(0,idle)
	base=base.lerp(clips.Walk.position_track_interpolate(0,cycle),move_weight)
	base=base.lerp(clips.Guard.position_track_interpolate(0,idle),guard_weight*(1-move_weight))
	skeleton.set_bone_pose_position(bones.Pelvis,base*legs)
	for j in MOVERS.size():
		var slot=bones[MOVERS[j]]
		var i=j+1
		var rot:Quaternion=clips.Idle.rotation_track_interpolate(i,idle)
		if move_weight>0:
			rot=rot.slerp(clips.Walk.rotation_track_interpolate(i,cycle),move_weight)
		if j<2 and absf(turn_weight)>0.01:
			var delta:Quaternion=clips.Turn.rotation_track_interpolate(i,idle)
			rot*=Quaternion.IDENTITY.slerp(delta if turn_weight>0 else delta.inverse(),absf(turn_weight))
		if guard_weight>0:
			rot=rot.slerp(clips.Guard.rotation_track_interpolate(i,idle),guard_weight*(1.0 if j<6 else 1.0-move_weight))
		if talk_mix>0 and j<6:
			rot=rot.slerp(clips.Talk.rotation_track_interpolate(i,talk),talk_mix)
		skeleton.set_bone_pose_rotation(slot,rot.normalized())
	if spec.has("motion"): Retarget.apply(self,t)
	blink=clampf(absf(fposmod(t+phase,3.79)-1.91)*11.0,0.04,1.0)
	_mouth((0.12+0.48*absf(sin(13*t)))*speech_weight if talking else 0.0)

func _mouth(amount:float):
	Face.apply(self,expression,{"shape":"open","openness":amount} if amount>0 else {})

# Contacts run after clip blending. Solve in skeleton space so the lengths
# come from this fitting and actor yaw/scale only enter at the boundaries.
func _joint_pose(joint:String)->Transform3D:
	return skeleton.get_bone_global_pose(bones[joint])

func _orient(joint:String,frame:Basis):
	var slot=bones[joint]
	var parent=skeleton.get_bone_global_pose(skeleton.get_bone_parent(slot))
	var local=parent.basis.inverse()*frame
	skeleton.set_bone_pose_rotation(slot,local.orthonormalized().get_rotation_quaternion())

func _aim(joint:String,child:String,desired:Vector3):
	var frame=_joint_pose(joint).basis
	var link=frame*skeleton.get_bone_rest(bones[child]).origin
	_orient(joint,Basis(Quaternion(link.normalized(),desired.normalized()))*frame)

# The bend joint lies on the intersection circle of two spheres. Project
# the pole onto its plane to pick one stable point on that circle.
func _solve(upper:String,lower:String,tip:String,goal:Vector3,pole:Vector3,extension:=0.0):
	var base=_joint_pose(upper).origin
	var a=skeleton.get_bone_rest(bones[lower]).origin.length()
	var b=skeleton.get_bone_rest(bones[tip]).origin.length()+extension
	var direction=goal-base
	if direction.length_squared()<0.000001: return
	var span=clampf(direction.length(),absf(a-b)+0.00001,a+b-0.00001)
	direction=direction.normalized()
	var center=(a*a+span*span-b*b)/(2.0*span)
	var bend=pole.slide(direction)
	if bend.length_squared()<0.000001: bend=X.slide(direction)
	var hinge=direction*center+bend.normalized()*sqrt(maxf(0,a*a-center*center))
	_aim(upper,lower,hinge)
	_aim(lower,tip,direction*span-hinge)

func _ray(start:Vector3,finish:Vector3)->Dictionary:
	var query=PhysicsRayQueryParameters3D.create(start,finish)
	var exclude:Array[RID]=[]
	for child in skeleton.get_parent().get_children():
		if child is CollisionObject3D: exclude.append(child.get_rid())
	query.exclude=exclude
	return skeleton.get_world_3d().direct_space_state.intersect_ray(query)

# Preserve the world-space contact while a walking actor follows a curve.
# Release over the first quarter of swing. Never drag a foot through a
# teleport, a sharp pivot, or a transition back to idle.
func _support(end:String,foot:Transform3D)->Transform3D:
	if transition.active:
		var transition_phase=fposmod(cycle+(0.5 if transition.leading=="L" else 0.0),1.0)
		if transition.walking and transition_phase>=0.41:
			transition.active=false
		else:
			foot=transition.target(end,skeleton,foot,transition_phase,STEP*legs/CADENCE[spec.get("gait","steady")],legs,ANKLE*legs)
			# On a curved start, pin the leading foot when its short step lands.
			if not transition.walking or end!=transition.leading or transition_phase<0.18:
				plants.erase(end)
				return foot
	var q=fposmod(cycle+(0.5 if end=="L" else 0.0),1.0)
	# An interpolated shoe can touch down one sample before cycle wrap.
	# Keep that first ground point instead of shifting it on the next turn.
	if q>0.97 and foot.origin.y-ANKLE*legs<0.00075: q-=1.0
	if (move_weight<0.95 and not transition.active) or q>=0.625:
		plants.erase(end)
		return foot
	var basis=skeleton.global_basis.orthonormalized()
	if not plants.has(end) or q<plants[end].phase:
		if q<0.5:
			plants[end]={"point":skeleton.to_global(foot.origin),"frame":basis*foot.basis,"phase":q}
		return foot
	var pin=plants[end]
	pin.phase=q
	var position=skeleton.to_local(pin.point)
	position.y=foot.origin.y
	var frame:Basis=basis.inverse()*pin.frame
	var angle=frame.get_rotation_quaternion().angle_to(foot.basis.get_rotation_quaternion())
	var weight=1.0-smoothstep(0.5,0.625,q)
	weight*=1.0-smoothstep(0.14,0.22,position.distance_to(foot.origin)/legs)
	weight*=1.0-smoothstep(0.55,0.8,angle)
	if weight<=0.0: plants.erase(end)
	return Transform3D(foot.basis.slerp(frame,weight),foot.origin.lerp(position,weight))

# Stage renders outside the physics tick. Its props only yaw and scale.
# Cache low box tops for the lifetime of this static preview scene.
func _preview_floor(axis:Vector3,handles:Dictionary)->float:
	if preview_steps==null:
		preview_steps=[]
		for key in handles:
			if not key.begins_with("props."): continue
			var node:Node3D=handles[key].node
			for part in node.find_children("*","CollisionShape3D",true,false):
				if part.disabled or not part.shape is BoxShape3D: continue
				var half:Vector3=part.shape.size*0.5
				var floor_y=skeleton.to_local(part.to_global(UP*half.y)).y
				if floor_y<=0 or floor_y>=PROBE: continue
				var to_box:Transform3D=part.global_transform.affine_inverse()*skeleton.global_transform
				preview_steps.append({"half":half,"to_box":to_box,"y":floor_y})
	var level=0.0
	for step in preview_steps:
		var p:Vector3=step.to_box*axis
		if absf(p.x)<=step.half.x and absf(p.z)<=step.half.z: level=maxf(level,step.y)
	return level

func _plant(props:Dictionary,preview:bool):
	var targets={}
	var drop=PROBE
	for end in ["L","R"]:
		var foot=_joint_pose("Foot"+end)
		if not preview: foot=_support(end,foot)
		var axis=Vector3(foot.origin.x,0,foot.origin.z)
		var normal=UP
		var level=0.0
		if preview:
			level=_preview_floor(axis,props)
		else:
			var hit=_ray(skeleton.to_global(axis+UP*PROBE),skeleton.to_global(axis-UP*PROBE))
			if hit.is_empty() or not hit.collider is StaticBody3D:
				plants.erase(end)
				continue
			normal=(skeleton.global_basis.transposed()*hit.normal).normalized()
			if normal.y<0.7:
				plants.erase(end)
				continue
			level=skeleton.to_local(hit.position).y
		# Preserve the source clip's lift and toe pitch during swing.
		var ankle=ANKLE*legs
		var lift=maxf(0,foot.origin.y-ankle)
		if not preview: transition.remember(end,skeleton,foot,lift)
		var goal=axis+UP*(level+ankle/normal.y+lift)
		targets[end]={"point":goal,"frame":Basis(Quaternion(UP,normal))*foot.basis}
		drop=minf(drop,level)
		# A planted ankle can end up farther from the hip on a curve.
		var hip=_joint_pose("Thigh"+end).origin
		var horizontal=(goal-hip).slide(UP)
		var span=(HIP-ANKLE)*legs-0.001
		var limit=goal.y+sqrt(maxf(0,span*span-horizontal.length_squared()))-hip.y
		drop=minf(drop,maxf(-PROBE,limit))
	if targets.is_empty(): return
	if targets.size()==1: drop=minf(0,drop)
	# Only change the rendered skeleton, never move the actor's collider.
	skeleton.set_bone_pose_position(bones.Pelvis,skeleton.get_bone_pose_position(bones.Pelvis)+UP*drop)
	for end in targets:
		_solve("Thigh"+end,"Shin"+end,"Foot"+end,targets[end].point,Z)
		_orient("Foot"+end,targets[end].frame)

# Grove solid props use one or more oriented boxes. For nonsolid props
# (e.g. pickups) use their local mesh bounds, ignoring flat shadow discs.
func _nearest_surface(prop:Node3D,sample:Vector3)->Vector3:
	var closest=Vector3.INF
	var distance=INF
	var shapes=prop.find_children("*","CollisionShape3D",true,false)
	if shapes.is_empty(): shapes=prop.find_children("*","MeshInstance3D",true,false)
	for part in shapes:
		var bounds:AABB
		if part is CollisionShape3D and not part.disabled and part.shape is BoxShape3D:
			bounds=AABB(-part.shape.size*0.5,part.shape.size)
		elif part is MeshInstance3D and part.mesh and part.is_visible_in_tree():
			bounds=part.get_aabb()
			if bounds.size.y<0.01: continue
		else: continue
		var local:Vector3=part.to_local(sample)
		if bounds.has_point(local): continue
		var point:Vector3=part.to_global(local.clamp(bounds.position,bounds.end))
		if sample.distance_squared_to(point)<distance:
			closest=point
			distance=sample.distance_squared_to(point)
	return closest

func _reach(prop:Node3D,preview:bool):
	var right=spec.reach.hand=="right"
	var end="R" if right else "L"
	var shoulder=_joint_pose("Arm"+end).origin
	var origin=skeleton.to_global(shoulder)
	# The rest shoulder anchors the prop contact through speech and breathing.
	var sample=skeleton.to_global(skeleton.get_bone_global_rest(bones["Arm"+end]).origin)
	sample.y=skeleton.global_position.y+spec.reach.height
	var surface=_nearest_surface(prop,sample)
	if not surface.is_finite(): return
	var goal=skeleton.to_local(surface)
	var extension=FINGERS*legs
	var span=skeleton.get_bone_rest(bones["Forearm"+end]).origin.length()
	span+=skeleton.get_bone_rest(bones["Hand"+end]).origin.length()+extension
	var gap=goal.distance_to(shoulder)
	# Ease back into the authored pose at the edge of the workspace.
	var weight=1.0-smoothstep(span,span+0.12*height,gap)
	weight*=smoothstep(0.16*height,0.26*height,gap)*smoothstep(-0.10,0.05,goal.z)
	if weight<=0.0: return
	if not preview:
		var hit=_ray(origin,surface)
		if not hit.is_empty() and hit.collider!=prop and not prop.is_ancestor_of(hit.collider): return
	var upper="Arm"+end
	var lower="Forearm"+end
	var arm=skeleton.get_bone_pose_rotation(bones[upper])
	var forearm=skeleton.get_bone_pose_rotation(bones[lower])
	_solve(upper,lower,"Hand"+end,goal,Vector3(0.55 if right else -0.55,-1,-0.15),extension)
	if weight<1.0:
		skeleton.set_bone_pose_rotation(bones[upper],arm.slerp(skeleton.get_bone_pose_rotation(bones[upper]),weight))
		skeleton.set_bone_pose_rotation(bones[lower],forearm.slerp(skeleton.get_bone_pose_rotation(bones[lower]),weight))

func _quad(j:String,a:Vector3,b:Vector3,c:Vector3,d:Vector3,tint:Color,other:String="",fraction:=0.0):
	var corners=[_point(a),_point(b),_point(c),_point(d)] if j else [a,b,c,d]
	var n=(corners[3]-corners[1]).cross(corners[2]-corners[0]).normalized()
	mesh.set_normal(n)
	mesh.set_color(tint)
	if j:
		mesh.set_bones(PackedInt32Array([bones[j],bones[other] if other else 0,0,0]))
		mesh.set_weights(PackedFloat32Array([1.0-fraction,fraction,0.0,0.0]))
	var indices=[0,1,2] if a==d else ([0,2,3] if b==c else [0,1,2,0,2,3])
	for i in indices:
		if other=="Mouth":
			# The lower jaw follows the lip aperture. Keep deformation
			# below the muzzle so the cheeks and eyes stay independent.
			var share=fraction*clampf((1.551-[a,b,c,d][i].y)/0.044,0,1)
			mesh.set_weights(PackedFloat32Array([1.0-share,share,0.0,0.0]))
		mesh.set_uv([Vector2(0,1),Vector2.ZERO,Vector2(1,0),Vector2.ONE][i])
		mesh.add_vertex(corners[i])

func _box(j:String,p:Vector3,size:Vector3,tint:Color,frame:=Basis.IDENTITY):
	var x=frame.x*size.x*0.5
	var y=frame.y*size.y*0.5
	var z=frame.z*size.z*0.5
	_quad(j,p-x-y+z,p-x+y+z,p+x+y+z,p+x-y+z,tint)
	_quad(j,p+x-y-z,p+x+y-z,p-x+y-z,p-x-y-z,tint)
	_quad(j,p+x-y+z,p+x+y+z,p+x+y-z,p+x-y-z,tint)
	_quad(j,p-x-y-z,p-x+y-z,p-x+y+z,p-x-y+z,tint)
	_quad(j,p-x+y+z,p-x+y-z,p+x+y-z,p+x+y+z,tint)
	_quad(j,p-x-y-z,p-x-y+z,p+x-y+z,p+x-y-z,tint)

# Each ring is (elevation, half-width, half-depth, forward offset).
func _loft(j:String,p:Vector3,rings:Array,tint:Color,n:=10,other:String="",fraction:=0.0):
	if simple: n=maxi(4,ceili(n*0.5))
	var first:Vector4=rings.front()
	var final:Vector4=rings.back()
	var levels=[Vector4(first.x,0,0,first.w)]+rings+[Vector4(final.x,0,0,final.w)]
	for k in levels.size()-1:
		var low:Vector4=levels[k]
		var high:Vector4=levels[k+1]
		for i in n:
			var a=(i-0.5)*TAU/n
			var b=(i+0.5)*TAU/n
			var v0=p+Vector3(sin(a)*low.y,low.x,cos(a)*low.z+low.w)
			var v1=p+Vector3(sin(a)*high.y,high.x,cos(a)*high.z+high.w)
			var v2=p+Vector3(sin(b)*high.y,high.x,cos(b)*high.z+high.w)
			var v3=p+Vector3(sin(b)*low.y,low.x,cos(b)*low.z+low.w)
			_quad(j,v0,v1,v2,v3,tint,other,fraction)

func _oval(j:String,p:Vector3,w:float,h:float,d:float,tint:Color,n:=8):
	if simple:
		_loft(j,p,[Vector4(-h,0.43*w,0.43*d,0),Vector4(0.08*h,w,d,0),Vector4(h,0.38*w,0.38*d,0)],tint,n)
		return
	_loft(j,p,[Vector4(-h,0.42*w,0.42*d,0),Vector4(-0.45*h,0.87*w,0.87*d,0),Vector4(0.17*h,w,d,0),Vector4(0.74*h,0.73*w,0.73*d,0),Vector4(h,0.32*w,0.32*d,0)],tint,n)

func _band(j:String,p:Vector3,w:float,h:float,d:float,tint:Color,n:=10):
	_loft(j,p,[Vector4(-0.5*h,w,d,0),Vector4(0.5*h,w,d,0)],tint,n)

func _clothes():
	var panel=coat.darkened(0.27)
	var scarf=accent.darkened(0.15)
	# Folded jacket, fitted waist, belt and asymmetric clasp.
	_loft("Pelvis",CENTER,[Vector4(0.774,0.206,0.145,0),Vector4(0.855,0.215,0.158,0),Vector4(1.017,0.174,0.129,0)],PANTS,12)
	_loft("Spine",CENTER,[Vector4(0.897,0.201,0.156,0),Vector4(1.019,0.181,0.132,0),Vector4(1.22,0.215,0.155,0.003),Vector4(1.348,0.239,0.141,-0.002),Vector4(1.413,0.145,0.111,0)],coat,12)
	_box("Spine",Vector3(0,1.167,0.15),Vector3(0.026,0.31,0.025),panel)
	_band("Spine",UP*0.992,0.205,0.091,0.152,LEATHER,12)
	_box("Spine",Vector3(0,0.99,0.161),Vector3(0.102,0.057,0.023),HONEY)
	if not simple:
		_box("Spine",Vector3(0,0.99,0.177),Vector3(0.068,0.029,0.013),INK)
		_box("Spine",Vector3(-0.145,0.962,0.122),Vector3(0.096,0.133,0.063),LEATHER.lightened(0.12),Basis(UP,-0.33))
		_box("Spine",Vector3(-0.157,0.984,0.15),Vector3(0.099,0.05,0.025),LEATHER,Basis(UP,-0.33))
		_box("Spine",Vector3(-0.16,0.975,0.164),Vector3(0.015,0.016,0.009),HONEY)
	_band("Spine",UP*1.441,0.089,0.16,0.081,skin)
	_band("Spine",UP*1.403,0.144,0.105,0.123,panel)
	# Contrasting trim, shoulder insignia, ankle wraps and soles.
	for side in [-1,1]:
		var end="L" if side<0 else "R"
		var arm="Arm"+end
		var fore="Forearm"+end
		var hand="Hand"+end
		var leg="Thigh"+end
		var shin="Shin"+end
		var foot="Foot"+end
		var sh=X*0.246*side
		var low=X*0.253*side
		var hip=X*0.104*side
		_loft(arm,sh,[Vector4(1.028,0.069,0.082,0),Vector4(1.24,0.089,0.089,0),Vector4(1.336,0.097,0.11,0),Vector4(1.394,0.073,0.078,0)],coat)
		_band(arm,sh+UP*1.302,0.105,0.064,0.12,panel)
		_band(arm,sh+UP*1.269,0.104,0.017,0.115,accent)
		if not simple: _band(arm,sh+UP*1.234,0.095,0.012,0.094,LIGHT)
		_loft(arm,low,[Vector4(1.012,0.066,0.066,0),Vector4(1.063,0.081,0.091,0),Vector4(1.089,0.054,0.051,0)],panel,8,fore,0.5)
		_loft(fore,low,[Vector4(0.79,0.054,0.059,0),Vector4(0.99,0.075,0.081,0),Vector4(1.075,0.058,0.061,0)],skin if style=="mechanic" else panel)
		_band(fore,low+UP*1.006,0.084,0.071,0.086,coat)
		_band(fore,low+UP*0.838,0.064,0.077,0.066,LEATHER)
		if not simple: _band(fore,low+UP*0.856,0.066,0.018,0.068,accent)
		_oval(hand,low+UP*0.754+Z*0.005,0.052,0.076,0.066,INK)
		_oval(hand,low+UP*0.75-X*side*0.036+Z*0.053,0.025,0.048,0.025,LEATHER)
		if simple:
			_box(hand,low+UP*0.689+Z*0.0035,Vector3(0.052,0.054,0.096),LEATHER)
		else:
			for i in 4:
				_box(hand,low+UP*0.689+Z*(i*0.025-0.034),Vector3(0.052,0.054,0.021),LEATHER)
		_loft(leg,hip,[Vector4(0.458,0.079,0.082,0),Vector4(0.636,0.094,0.103,0),Vector4(0.824,0.108,0.124,0),Vector4(0.89,0.103,0.117,0)],PANTS)
		_band(leg,hip+UP*0.683,0.101,0.049,0.114,INK)
		_loft(shin,hip,[Vector4(0.071,0.068,0.072,0),Vector4(0.281,0.081,0.092,-0.008),Vector4(0.42,0.076,0.079,0),Vector4(0.51,0.077,0.085,0)],PANTS)
		_loft(shin,hip,[Vector4(0.407,0.053,0.078,0.02),Vector4(0.482,0.086,0.104,0.013),Vector4(0.547,0.076,0.093,0.012)],INK,8,leg,0.5)
		if not simple: _box(shin,hip+UP*0.473+Z*0.114,Vector3(0.07,0.017,0.009),accent)
		_loft(shin,hip,[Vector4(0.068,0.078,0.092,0),Vector4(0.163,0.073,0.088,0),Vector4(0.283,0.093,0.106,-0.006)],LEATHER)
		_band(shin,hip+UP*0.249,0.097,0.036,0.112,INK)
		if not simple: _band(shin,hip+UP*0.219,0.093,0.016,0.104,HONEY)
		_loft(foot,hip,[Vector4(0.019,0.09,0.149,0.041),Vector4(0.079,0.089,0.145,0.041),Vector4(0.134,0.076,0.089,0)],LEATHER,10)
		_band(foot,hip+UP*0.019+Z*0.041,0.093,0.037,0.155,INK)
		_box(foot,hip+UP*0.074+Z*0.122,Vector3(0.147,0.057,0.137),INK,Basis(X,0.214))
		if not simple: _box("Spine",Vector3(0.076*side,1.277,0.137),Vector3(0.033,0.146,0.033),panel,Basis(Z,0.7*side))
	if style=="traveler":
		# A climbing sash and two long scarf tails.
		_box("Spine",Vector3(0,1.18,0.162),Vector3(0.384,0.058,0.032),LEATHER,Basis(Z,-0.795))
		_box("Spine",Vector3(-0.063,1.242,0.184),Vector3(0.087,0.072,0.012),HONEY,Basis(Z,-0.795))
		_box("Spine",Vector3(-0.063,1.242,0.193),Vector3(0.056,0.046,0.009),LEATHER,Basis(Z,-0.795))
		_band("Spine",UP*1.405,0.183,0.113,0.141,accent)
		_box("Spine",Vector3(0.039,1.385,0.114),Vector3(0.255,0.086,0.077),scarf,Basis(Z,0.19))
		_box("Spine",Vector3(0.148,1.274,0.151),Vector3(0.082,0.299,0.041),accent,Basis(Z,0.103))
		_box("Spine",Vector3(0.158,1.16,0.175),Vector3(0.082,0.017,0.012),LIGHT,Basis(Z,0.103))
		if worn!="pack":
			_box("Spine",Vector3(0,1.173,-0.185),Vector3(0.285,0.355,0.155),LEATHER)
			_band("Spine",Vector3(0,1.315,-0.19),0.193,0.114,0.106,panel)
	elif style=="mechanic":
		_box("Spine",Vector3(0,1.16,0.149),Vector3(0.299,0.239,0.034),INK)
		for side in [-1,1]:
			_box("Spine",Vector3(0.102*side,1.322,0.138),Vector3(0.052,0.185,0.044),LEATHER)
			_box("Spine",Vector3(0.102*side,1.271,0.172),Vector3(0.039,0.024,0.016),HONEY)
		_box("Spine",Vector3(0,1.131,0.171),Vector3(0.183,0.089,0.019),PANTS)
		_box("Spine",Vector3(0,1.169,0.183),Vector3(0.178,0.013,0.011),LIGHT)
	else:
		_band("Spine",UP*1.419,0.165,0.079,0.131,LIGHT)
		_band("Spine",UP*1.387,0.173,0.026,0.138,accent)
		for side in [-1,1]:
			_box("Spine",Vector3(0.107*side,1.256,0.136),Vector3(0.133,0.094,0.049),panel)
			_box("Spine",Vector3(0.107*side,1.274,0.166),Vector3(0.109,0.02,0.009),LIGHT)
			_box("Spine",Vector3(0.11*side,1.097,0.144),Vector3(0.149,0.041,0.035),accent)

func _face():
	# Chin, cheeks and forehead taper separately, with forward-facing planes
	# for eyes and jaw. Eye and mouth bones inherit head motion.
	_loft("Head",CENTER,[Vector4(1.507,0.065,0.079,0.038),Vector4(1.539,0.106,0.114,0.022),Vector4(1.59,0.136,0.128,0.016),Vector4(1.682,0.14,0.14,0.003),Vector4(1.73,0.114,0.113,0),Vector4(1.753,0.065,0.07,0)],skin,12,"Mouth",0.09)
	_oval("Head",Vector3(0,1.675,-0.046),0.157,0.12,0.13,hair,12)
	_oval("Head",Vector3(0,1.608,-0.077),0.135,0.102,0.095,hair,10)
	_oval("Head",Vector3(0,1.591,0.141),0.016,0.018,0.018,skin.darkened(0.075),6)
	for side in [-1,1]:
		var u=X*side
		_oval("Head",u*0.134+UP*1.591,0.028,0.04,0.026,skin.darkened(0.068))
		_oval("Head",u*0.131+UP*1.665+Z*0.017,0.027,0.079,0.065,hair)
		_oval("Eyes",u*0.055+UP*1.627+Z*0.131,0.027,0.023,0.012,LIGHT)
		_oval("Eyes",u*0.052+UP*1.627+Z*0.139,0.0165,0.022,0.009,INK)
		_box("Eyes",u*0.046+UP*1.634+Z*0.15,Vector3.ONE*0.007,Color.WHITE)
	if worn=="hat": return
	if style=="traveler":
		_oval("Head",Vector3(-0.073,1.721,0.074),0.085,0.064,0.083,hair)
		_oval("Head",Vector3(0.013,1.734,0.096),0.082,0.062,0.071,hair.lightened(0.09))
		_oval("Head",Vector3(0.09,1.717,0.057),0.067,0.058,0.075,hair)
		_oval("Head",Vector3(-0.111,1.687,0.079),0.036,0.08,0.047,hair)
		_oval("Head",Vector3(0,1.632,-0.164),0.1,0.092,0.072,hair)
		_band("Head",Vector3(0,1.572,-0.18),0.054,0.031,0.056,accent)
		_oval("Head",Vector3(-0.027,1.495,-0.207),0.065,0.077,0.052,hair)
	elif style=="mechanic":
		_oval("Head",UP*1.727,0.159,0.073,0.153,accent,12)
		_band("Head",UP*1.709,0.156,0.079,0.156,INK,12)
		for side in [-1,1]:
			_box("Head",Vector3(0.072*side,1.712,0.127),Vector3(0.12,0.081,0.038),LEATHER,Basis(UP,side*0.35))
			_box("Head",Vector3(0.079*side,1.712,0.147),Vector3(0.096,0.06,0.021),TEAL,Basis(UP,side*0.35))
			_box("Head",Vector3(0.086*side,1.722,0.16),Vector3(0.04,0.013,0.011),LIGHT,Basis(UP,side*0.35))
	else:
		_oval("Head",UP*1.728,0.163,0.072,0.163,coat,12)
		_band("Head",UP*1.7,0.167,0.057,0.163,coat,12)
		_band("Head",UP*1.678,0.168,0.017,0.164,accent,12)
		_box("Head",Vector3(0,1.675,0.151),Vector3(0.228,0.014,0.11),INK,Basis(X,0.045))
		_box("Head",Vector3(0,1.725,0.162),Vector3(0.026,0.026,0.009),LIGHT,Basis(Z,0.785))
		for side in [-1,1]:
			_box("Head",Vector3(0.15*side,1.622,-0.009),Vector3(0.066,0.131,0.087),INK)
			_box("Head",Vector3(0.181*side,1.626,-0.009),Vector3(0.015,0.082,0.06),accent)
		_box("Head",Vector3(0.115,1.578,0.09),Vector3(0.011,0.012,0.151),INK,Basis(UP,-0.7))
		_box("Head",Vector3(0.067,1.578,0.146),Vector3(0.046,0.019,0.024),INK)
