extends SceneTree
## Measure the fitted skeleton, independently of the gesture solver.
const Rig=preload("res://runtime/rig.gd")
const Retarget=preload("res://runtime/retarget.gd")
const SHAPES=[
	{"body":"compact","height":1.45,"leg_ratio":0.90,"width":1.25},
	{"body":"tall","height":2.10,"leg_ratio":1.10,"width":0.80},
	{"body":"regular"}
]
var checks=0
var failures=0
var takes=0
var samples=0
var max_error:=0.0
var min_sweep:=INF
var max_step:=0.0

func _init(): call_deferred("run")

func check(ok:bool,what:String):
	checks+=1
	if not ok:
		printerr("FAILED ",what)
		failures+=1

func contracts():
	var first=Retarget.create(SHAPES[0],"wave","left",0.25,0.25)
	var second=Retarget.copy(first)
	check(first==second and not is_same(first.source,second.source),"Deep copy of the original bind proportions")
	check(first.source==SHAPES[0] and Rig.validate({"motion":first})=="","Snapshot round trip")
	second.speed=3.0
	second.amount=1.0
	second.source.height=2.10
	check(first.source.height==1.45 and first.speed==0.25 and Rig.validate({"motion":second})=="","Copies can change independently")
	var packed=JSON.parse_string(JSON.stringify(first))
	check(packed==first and Rig.validate({"motion":packed})=="","JSON round trip")
	for item in [null, [], "wave", 1, {}, first.merged({"extra":"pass"})]:
		check(Rig.validate({"motion":item})!="","Reject malformed request")
	for invalid in [{"clip":"run"},{"clip":[]},{"speed":true},{"speed":0.24},{"speed":3.01},{"hand":1},{"hand":"both"},{"speed":NAN},{"amount":0.2},{"amount":1.1},{"amount":INF},{"source":false},{"source":[]},{"source":{}}]:
		check(Rig.validate({"motion":first.merged(invalid,true)})!="","Reject invalid motion "+str(invalid))
	for invalid in [{"body":"regular "},{"body":0},{"width":0.79},{"height":2.11},{"leg_ratio":1.11},{"width":null},{"extra":1}]:
		var trial=Retarget.copy(first)
		trial.source.merge(invalid,true)
		check(Rig.validate({"motion":trial})!="","Reject invalid bind snapshot "+str(invalid))

func actor(target:Dictionary,motion:Dictionary={})->Node3D:
	var spec=target.duplicate(true)
	if motion: spec.motion=Retarget.copy(motion)
	var model=Rig.make({"name":"Tao","rig":spec})
	root.add_child(model)
	return model

func palm(rig,side:String)->Vector3:
	return rig._joint_pose("Hand"+side)*(Vector3.DOWN*Rig.FINGERS*rig.legs)

func measure(source:Dictionary,target:Dictionary,clip:String,hand:String,plain:Node3D):
	var motion=Retarget.create(source,clip,hand)
	var model=actor(target,motion)
	var rig=model.get_meta("grove_rig")
	var base=plain.get_meta("grove_rig")
	var side="R" if hand=="right" else "L"
	var sign_x=1.0 if side=="R" else -1.0
	var low=INF
	var high=-INF
	var finger_error=0.0
	var foot_delta=0.0
	var previous=Vector3.ZERO
	var step=0.0
	var center=Vector3.ZERO
	var tilt=0.0
	var steady=true
	var label="%s to %s, %s %s"%[source.body,target.body,hand,clip]
	# One complete cycle while walking and talking. Both models share the
	# same initial gait state. Compare toes before any contact correction.
	for frame in 151:
		var time=frame/60.0
		for subject in [model,plain]:
			subject.position.z=time*1.12
			Rig.animate(subject,time,true,true)
		for foot in ["FootR","FootL"]:
			foot_delta=maxf(foot_delta,rig._joint_pose(foot).origin.distance_to(base._joint_pose(foot).origin))
		var tip=palm(rig,side)
		if frame>0: step=maxf(step,tip.distance_to(previous))
		previous=tip
		if frame in [0,150]:
			steady=steady and tip.is_equal_approx(palm(base,side))
		if frame>40 and frame<110:
			low=minf(low,tip.x)
			high=maxf(high,tip.x)
			if clip=="salute":
				var brow=rig._joint_pose("Head")*Vector3(0.171*sign_x*rig.width,0.158*rig.torso,0.151*rig.height)
				finger_error=maxf(finger_error,tip.distance_to(brow))
		if frame==75:
			center=tip
			tilt=rig._joint_pose("Spine").basis.y.z
		samples+=1
	max_step=maxf(max_step,step)
	check(rig.clips.Motion.get_track_count()==4 and rig.clips.Motion.track_get_key_count(0)==41,"Baked rotation tracks "+label)
	check(foot_delta<0.00001 and steady,"Feet and loop boundaries match unmodified walk "+label)
	check(step<0.15,"Continuous fingertip path "+label+" "+str(step))
	match clip:
		"wave":
			min_sweep=minf(min_sweep,high-low)
			check(high-low>0.20 and center.x*sign_x>0.20,"Lateral swing on requested side "+label)
		"salute":
			max_error=maxf(max_error,finger_error)
			check(finger_error<0.0001,"Fingertips reach the target temple "+label)
		"point":
			check(center.z>0.45 and center.x*sign_x>0.25,"Arm extends forward "+label)
		"bow":
			check(tilt>0.60,"Spine bends forward "+label)
	takes+=1
	model.free()

func controls():
	var base=actor(SHAPES[2])
	var regular=actor(SHAPES[2],Retarget.create(SHAPES[0],"wave"))
	var other=actor(SHAPES[2],Retarget.create(SHAPES[1],"wave"))
	var slower=actor(SHAPES[2],Retarget.create(SHAPES[0],"wave","right",0.5))
	var softer=actor(SHAPES[2],Retarget.create(SHAPES[0],"wave","right",1,0.5))
	var models=[base,regular,other,slower,softer]
	var hands=[]
	for model in models:
		Rig.animate(model,2.5 if model==slower else 1.25,false,false)
		hands.append(palm(model.get_meta("grove_rig"),"R"))
	check(hands[1].distance_to(hands[2])>0.05,"Source elbow and wrist path survive transfer onto an identical target")
	check(hands[1].is_equal_approx(hands[3]),"Half speed reaches the same pose after twice as long")
	check(hands[0].distance_to(hands[4])>0.1 and hands[1].distance_to(hands[4])>0.1,"Strength blends into the underlying animation")
	for model in [base,regular]:
		model.set_meta("grove_guard",true)
		Rig.animate(model,1.5,false,false)
	check(palm(base.get_meta("grove_rig"),"R").is_equal_approx(palm(regular.get_meta("grove_rig"),"R")),"Guard has priority over a gesture")
	for model in models: model.free()

func contact():
	# The same hand may have an optional reach. While the surface can
	# be touched, reach wins. Leaving it restores the original clip.
	var model=actor({"reach":{"hand":"right","height":1.15,"prop":"block"}},Retarget.create(SHAPES[0],"wave"))
	var prop=StaticBody3D.new()
	var collider=CollisionShape3D.new()
	collider.shape=BoxShape3D.new()
	collider.shape.size=Vector3(1.2,1.4,0.5)
	prop.position=Vector3(0,0.7,0.70)
	prop.add_child(collider)
	root.add_child(prop)
	var rig=model.get_meta("grove_rig")
	var handles={"props.block":{"node":prop}}
	Rig.animate(model,1.25,false,true)
	var raised=palm(rig,"R")
	var opposite=palm(rig,"L")
	Rig.contacts(model,handles,true)
	var hit=palm(rig,"R")
	check(absf(hit.z-0.45)<0.001 and absf(hit.y-1.15)<0.001 and raised.distance_to(hit)>0.5,"Reach overrides a transferred wave on the same hand")
	check(opposite.is_equal_approx(palm(rig,"L")),"Reach leaves the opposite arm alone")
	prop.position.z=4.0
	Rig.animate(model,1.25,false,true)
	Rig.contacts(model,handles,true)
	check(raised.is_equal_approx(palm(rig,"R")),"Wave resumes outside reach")
	model.free()
	prop.free()

func run():
	contracts()
	for source in SHAPES:
		for target in SHAPES:
			for clip in Retarget.CLIPS:
				for hand in ["left","right"]:
					var plain=actor(target)
					measure(source,target,clip,hand,plain)
					plain.free()
	controls()
	contact()
	print("Retarget · %d checks, %d failures · %d transfers, %d poses · max salute error %.5f mm, min wave sweep %.1f mm, max fingertip step %.1f mm at 60 Hz"%[checks,failures,takes,samples,1000*max_error,1000*min_sweep,1000*max_step])
	quit(int(failures>0))
