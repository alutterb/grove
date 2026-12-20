@tool
extends RefCounted
## Portable gesture recipes. A copy carries the original bind proportions,
## never a reference to another actor, scene, resource or script.
const CLIPS = ["wave","salute","point","bow"]
const DURATION = 2.5
const HEIGHTS = {"compact":1.58, "regular":1.80, "tall":1.94}
const HIP = 0.87
const REST_HEIGHT = 1.80

static func fit(spec:Dictionary)->Dictionary:
	var body=spec.get("body","regular")
	var height=float(spec.get("height",HEIGHTS[body]))/REST_HEIGHT
	var width=height*{"compact":1.10,"regular":1.0,"tall":0.94}[body]*spec.get("width",1.0)
	var legs=height*{"compact":0.932,"regular":1.0,"tall":1.065}[body]*spec.get("leg_ratio",1.0)
	var torso=(REST_HEIGHT*height-HIP*legs)/(REST_HEIGHT-HIP)
	return {"height":height,"width":width,"legs":legs,"torso":torso}

static func create(spec:Dictionary,clip:String,hand:="right",speed:=1.0,amount:=1.0)->Dictionary:
	var body=spec.get("body","regular")
	var source={"body":body,"height":spec.get("height",HEIGHTS.get(body,REST_HEIGHT)),
		"width":spec.get("width",1.0),"leg_ratio":spec.get("leg_ratio",1.0)}
	return {"clip":clip,"hand":hand,"speed":speed,"amount":amount,"source":source}

static func copy(motion:Dictionary)->Dictionary:
	return motion.duplicate(true)

static func _number(value:Variant,low:float,high:float)->bool:
	return (value is int or value is float) and is_finite(value) and value>=low and value<=high

static func validate(motion:Variant)->String:
	if not motion is Dictionary or motion.size()!=5 or not motion.has_all(["clip","hand","speed","amount","source"]):
		return "A motion needs a clip, hand, speed, amount and source proportions."
	if not motion.clip is String or motion.clip not in CLIPS: return "Choose a wave, salute, point or bow."
	if not motion.hand is String or motion.hand not in ["left","right"]: return "Choose the left or right hand."
	if not _number(motion.speed,0.25,3.0): return "Choose a motion speed between 0.25 and 3."
	if not _number(motion.amount,0.25,1.0): return "Choose a motion amount between 25% and 100%."
	var source=motion.source
	if not source is Dictionary or source.size()!=4 or not source.has_all(["body","height","width","leg_ratio"]):
		return "A copied motion needs its source body, height, width and leg ratio."
	if not source.body is String or not HEIGHTS.has(source.body) or not _number(source.height,1.45,2.10) or not _number(source.width,0.80,1.25) or not _number(source.leg_ratio,0.90,1.10):
		return "The motion's original body proportions are outside Grove's supported range."
	return ""

# Sample the source gesture in the spine frame with the arm lengths and
# shoulder spread of the actor that first performed it. The elbow doubles
# as a pole, preserving the original bend plane on a different skeleton.
static func _source(clip:String,shape:Dictionary,side:float,phase:float)->Dictionary:
	var scale=Vector3(shape.width,shape.torso,shape.height)
	var a=(Vector3(0.030,-0.290,0)*scale).length()
	var b=0.19*shape.torso+0.065*shape.legs
	var arm:Vector3
	var fore:Vector3
	var pulse=sin(TAU*phase)
	var spine=Vector3.ZERO
	var head=Vector3.ZERO
	match clip:
		"wave":
			arm=Vector3(side*0.25,0.105+0.025*pulse,0.125)
			fore=Vector3(side*(0.119*sin(3*TAU*phase)-0.02),0.237,0.052)
			spine=Vector3(0,-side*0.06,side*0.045)
			head=Vector3(-0.055,side*0.13,side*0.065*pulse)
		"point":
			arm=Vector3(side*0.028,-0.050,0.290)
			fore=Vector3(side*0.050,0.024+0.008*pulse,0.253)
			spine=Vector3(0.055,side*0.12,0.0)
			head=Vector3(-0.015,side*0.125,0.0)
		"bow":
			arm=Vector3(side*0.085,-0.226,0.176)
			fore=Vector3(side*0.012,-0.16,0.225)
			spine.x=0.70-0.04*cos(TAU*phase)
			head.x=0.19
		"salute":
			# A salute constrains the fingertips to the brow, instead of
			# prescribing a wrist path in free space.
			return {"landmark":Vector3(0.171*side,0.158,0.151)*scale,
				"pole":Vector3(side,0.10,0.42)*scale,"spine":spine,"head":head}
	var elbow=(arm*scale).normalized()*a
	var wrist=elbow+(fore*scale).normalized()*b
	return {"reach":wrist/(a+b),"pole":elbow,"spine":spine,"head":head}

# Solve a local two-link chain against measured rest vectors. This preserves
# segment lengths and handles shoulders with nonvertical upper-arm rests.
static func _joint_keys(upper:Vector3,lower:Vector3,goal:Vector3,pole:Vector3)->Array:
	var a=upper.length()
	var b=lower.length()
	var span=clampf(goal.length(),absf(a-b)+0.00001,a+b-0.00001)
	var line=goal.normalized()
	var along=(a*a-b*b+span*span)/(2*span)
	var radial=pole.slide(line).normalized()
	var hinge=line*along+radial*sqrt(maxf(0,a*a-along*along))
	var arm=Quaternion(upper.normalized(),hinge.normalized()).normalized()
	var relative=arm.inverse()*(line*span-hinge)
	var fore=Quaternion(lower.normalized(),relative.normalized()).normalized()
	return [arm,fore]

# Bake once per mounted actor. Never insert actor-specific tracks into
# the library shared by every actor with the same gait.
static func bake(rig)->Animation:
	var motion:Dictionary=rig.spec.motion
	var shape=fit(motion.source)
	var sign_x=1.0 if motion.hand=="right" else -1.0
	var end="R" if sign_x>0 else "L"
	var skel:Skeleton3D=rig.skeleton
	var ids:Dictionary=rig.bones
	var upper=skel.get_bone_rest(ids["Forearm"+end]).origin
	var lower=skel.get_bone_rest(ids["Hand"+end]).origin
	var head=skel.get_bone_rest(ids.Head).origin
	var shoulder=skel.get_bone_rest(ids["Arm"+end]).origin
	var scale=Vector3(rig.width,rig.torso,rig.height)/Vector3(shape.width,shape.torso,shape.height)
	if motion.clip=="salute": lower+=Vector3.DOWN*0.143*rig.legs
	var result=Animation.new()
	result.length=DURATION
	result.loop_mode=Animation.LOOP_LINEAR
	var joints=["Spine","Head","Arm"+end,"Forearm"+end]
	for joint in joints:
		var track=result.add_track(Animation.TYPE_ROTATION_3D)
		result.track_set_path(track,NodePath("Skeleton3D:"+joint))
	const SAMPLES=40
	for frame in SAMPLES+1:
		var phase=frame/float(SAMPLES)
		var pose=_source(motion.clip,shape,sign_x,phase)
		var goal:Vector3
		if pose.has("landmark"):
			goal=head-shoulder+pose.landmark*scale
		else:
			goal=pose.reach*(upper.length()+lower.length())
		var arm=_joint_keys(upper,lower,goal,pose.pole)
		var keys=[Quaternion.from_euler(pose.spine),Quaternion.from_euler(pose.head),arm[0],arm[1]]
		for track in keys.size():
			result.rotation_track_insert_key(track,phase*DURATION,keys[track])
	return result

static func _blend(skel:Skeleton3D,slot:int,rotation:Quaternion,weight:float)->void:
	var current=skel.get_bone_pose_rotation(slot)
	skel.set_bone_pose_rotation(slot,current.slerp(rotation,weight).normalized())

static func apply(rig,t:float)->void:
	var motion:Dictionary=rig.spec.motion
	if not rig.clips.has("Motion"): rig.clips.Motion=bake(rig)
	var animation:Animation=rig.clips.Motion
	var time=fposmod(t*motion.speed,DURATION)
	var phase=time/DURATION
	var envelope=smoothstep(0,0.22,phase)*(1.0-smoothstep(0.76,0.98,phase))
	var weight=envelope*motion.amount*(1.0-rig.guard_weight)
	if weight<=0.0: return
	var hand="R" if motion.hand=="right" else "L"
	var joints=["Spine","Head","Arm"+hand,"Forearm"+hand]
	var other="L" if hand=="R" else "R"
	for i in joints.size():
		var rotation=animation.rotation_track_interpolate(i,time)
		_blend(rig.skeleton,rig.bones[joints[i]],rotation,weight)
		if i>=2 and motion.clip=="bow":
			var reflected=Quaternion(rotation.x,-rotation.y,-rotation.z,rotation.w)
			_blend(rig.skeleton,rig.bones[("Arm" if i==2 else "Forearm")+other],reflected,weight)
