extends SceneTree
## Structural, authoring and kinematic tests for CP04 rigs.
const Rig = preload("res://runtime/rig.gd")
const Art = preload("res://runtime/art.gd")
const English = preload("res://addons/grove/english.gd")
const Store = preload("res://addons/grove/workspace.gd")
const Brief = preload("res://addons/grove/brief.gd")
const SPEC = """Disable combat, inventory, journal and progression.
Add an actor named Ada at (2, 3).
Rig Ada as a tall traveler.
Set Ada's rig height to 1.84 meters.
Set Ada's hair color to #6b2a35.
Set Ada's skin color to #bb765a.
Give Ada a brisk gait.
Give Ada a lively gesture.
Give Ada a neutral stance.
Color Ada teal.
Make Ada patrol (0, 1) and (3, 1).
Add an actor named Ivo at (-2, 3).
Rig Ivo as a compact pilot.
Give Ivo a guarded stance."""
var checks=0
var failures=0
var max_slip:=0.0

func _init(): call_deferred("run")

func check(ok:bool,what:String):
	checks+=1
	if not ok:
		printerr("FAILED ",what)
		failures+=1

func edit(w:Dictionary,commands:String,focus:Dictionary={})->Dictionary:
	var before=w.duplicate(true)
	var result=Store.apply(w,English.plan(commands,w,focus))
	check(w==before,"Changing appearance preserves source")
	check(not result.has("error"),result.get("error",""))
	return result.get("world",{})

func authoring():
	var w=edit(Store.blank(),SPEC)
	if w.is_empty(): return
	var brief=Brief.compile(SPEC,Store.blank())
	check(brief.get("world")==w,"Brief and English produce identical characters "+str(brief.get("error","")))
	check(not w.modules.values().has(true),"No required gameplay modules")
	var first=w.actors.ada
	check(first.rig=={"body":"tall","style":"traveler","height":1.84,"gait":"brisk","gesture":"lively","stance":"neutral","hair":"#6b2a35","skin":"#bb765a"},"All authored appearance values")
	var next=edit(w,"Rig it as a compact mechanic.\nGive it a measured gait.",{"table":"actors","id":"ada"})
	if next.is_empty(): return
	var second=next.actors.ada
	check(second.rig.style=="mechanic" and second.rig.body=="compact" and second.rig.height==1.84,"Body refit preserves height override")
	check(second.rig.gait=="measured" and second.rig.gesture=="lively","Gait and gestures are independent")
	check(second.patrol==first.patrol and second.pos==first.pos and second.color==first.color,"No changes to patrol, position or coat")
	check(next.actors.ivo==w.actors.ivo,"Changes isolated to the selected record")
	var custom=edit(next,"Clear their rig height.\nSet their gesture to reserved.\nSet their hair color to navy.",{"table":"actors","id":"ada"})
	if custom:
		check(not custom.actors.ada.rig.has("height") and custom.actors.ada.rig.gesture=="reserved" and custom.actors.ada.rig.hair=="#23355f","Focused color and reset commands")
	var removed=edit(next,"Remove Ada's rig.")
	if removed: check(not removed.actors.ada.has("rig") and removed.actors.ada.patrol==first.patrol,"Original actor restored")
	for text in ["Give Ada a dizzy gait", "Set Ada's rig height to 4 meters", "Give Ivo a reserved stance", "Set Ada's hair color to #123"]:
		check(Store.apply(w,English.plan(text,w)).has("world"),"Keep "+text)
	for text in ["Rig Ada as a ship", "Rig an unknown visitor as a pilot"]:
		check(Store.apply(w,English.plan(text,w)).has("error"),"Reject "+text)
	for invalid in [false,5,[],{"body":true},{"style":"doctor"},{"height":"2"},{"stance":1},{"extra":true},{"gait":"fast"},{"gesture":"brisk"},{"height":NAN},{"height":1.44},{"height":2.11},{"skin":"orange"},{"hair":"#12345Q"}]:
		var bad=w.duplicate(true)
		bad.actors.ada.rig=invalid
		check(Store.verify(bad).has("world"),"Keep "+str(invalid))

func structure(model:Node3D,s:Skeleton3D,height:float):
	check(s.get_bone_count()==17,"17 bones including hands and facial controls")
	var player:AnimationPlayer=model.get_node("AnimationPlayer")
	for clip in Rig.CLIPS:
		check(player.has_animation(clip) and player.get_animation(clip).get_track_count()==13,"Mapped motion clip "+clip)
	var figure:MeshInstance3D=s.get_node("Character")
	check(figure.get_node(figure.skeleton)==s,"Skinned mesh points at the same skeleton")
	var bind:Skin=figure.skin
	check(bind.get_bind_count()==s.get_bone_count(),"Full rest binding")
	for bone in s.get_bone_count():
		check((s.get_bone_global_rest(bone)*bind.get_bind_pose(bone)).is_equal_approx(Transform3D.IDENTITY),"Rest inverse "+str(bone))
	var bounds=figure.mesh.get_aabb()
	check(absf(bounds.end.y-height)<0.01 and absf(bounds.position.y)<0.002,"Foot-to-crown height")
	var arrays=figure.mesh.surface_get_arrays(0)
	var count=arrays[Mesh.ARRAY_VERTEX].size()
	check(count<12000 and count>1000 and arrays[Mesh.ARRAY_INDEX].size()<18000,"Vertex and triangle bounds")
	var ids=arrays[Mesh.ARRAY_BONES]
	var weights=arrays[Mesh.ARRAY_WEIGHTS]
	check(weights.size()==4*count and ids.size()==4*count,"4 influences per vertex")
	var valid=true
	var mixed=false
	var seen={}
	for i in count:
		var sum=0.0
		for k in 4:
			var idx=i*4+k
			if ids[idx]<0 or ids[idx]>=17 or weights[idx]<0: valid=false
			if weights[idx]>0: seen[ids[idx]]=true
			if weights[idx]>0.1 and weights[idx]<0.9: mixed=true
			sum+=weights[idx]
		if absf(sum-1.0)>0.0001: valid=false
	check(valid and mixed and seen.size()==17,"Normalized weights, blended joints and visible geometry for every bone")

func motion(model:Node3D,s:Skeleton3D,gait:String):
	var rig=model.get_meta("grove_rig")
	Rig.animate(model,0,false,false)
	var full=2.0*Rig.STEP*rig.legs/Rig.CADENCE[gait]
	var bounds=Vector2(INF,-INF)
	var previous=0.0
	var lift=0.0
	# Ensure the stance foot stays planted in world space for one straight
	# support interval after the idle-to-walk transition has completed.
	for frame in range(1,65):
		model.position.z=full*frame/32.0
		Rig.animate(model,frame/60.0,true,false)
		var foot=s.get_bone_global_pose(s.find_bone("FootR")).origin
		if frame>=32 and frame<=48:
			var plant=foot.z+model.position.z
			bounds.x=minf(bounds.x,plant)
			bounds.y=maxf(bounds.y,plant)
			previous=maxf(previous,absf(foot.y-rig.legs*Rig.ANKLE))
		if frame>48: lift=maxf(lift,foot.y-rig.legs*Rig.ANKLE)
	max_slip=maxf(max_slip,bounds.y-bounds.x)
	check(bounds.y-bounds.x<0.002 and previous<0.002,"Steady stance for "+gait+" "+str(bounds)+" y "+str(previous))
	check(lift>0.08,"Return leg clears flat floor")
	# Sample between clip keys at 1.12 m/s, so interpolation errors are visible.
	var projected:float=model.position.z
	var smallest:=INF
	var largest:=-INF
	for frame in range(1,20):
		model.position.z+=1.12/60.0
		Rig.animate(model,(64+frame)/60.0,true,false)
		var progress=(model.position.z-projected)/full
		if progress>=0.49: break
		var heel=s.get_bone_global_pose(s.find_bone("FootR")).origin.z+model.position.z
		smallest=minf(smallest,heel)
		largest=maxf(largest,heel)
	max_slip=maxf(max_slip,largest-smallest)
	check(largest>=smallest and largest-smallest<0.002,"Interpolation drift for "+gait)
	var fore=s.find_bone("ForearmR")
	var start=s.get_bone_pose_rotation(fore)
	model.rotation.y=0.42
	model.set_meta("grove_guard",true)
	Rig.animate(model,84/60.0,false,false)
	check(rig.move_weight>0 and rig.move_weight<1 and rig.guard_weight>0 and rig.guard_weight<1 and rig.turn_weight>0,"Walk, turn and guard blend")
	var middle=s.get_bone_pose_rotation(fore)
	for i in range(85,101): Rig.animate(model,i/60.0,false,false)
	var end=s.get_bone_pose_rotation(fore)
	check(start.angle_to(middle)>0 and middle.angle_to(end)>0.5 and rig.guard_weight==1.0,"Guard uses actual bones")
	for i in range(101,120): Rig.animate(model,i/60.0,false,true)
	check(rig.speech_weight==1 and rig.guard_weight==0 and end.angle_to(s.get_bone_pose_rotation(fore))>0.3,"Talk interrupts guard")
	var jaw=s.find_bone("Mouth")
	Rig.speak(model,1.0)
	check(s.get_bone_pose_scale(jaw).y>3.0,"Audio opens mouth")
	Rig.speak(model,0.0)
	check(s.get_bone_pose_scale(jaw)==Vector3.ONE,"Silence closes mouth")
	for i in s.get_bone_count(): check(s.get_bone_global_pose(i).is_finite(),"Finite blended pose "+str(i))

func run():
	authoring()
	var art=Art.new()
	for row in [["tall","traveler","brisk",1.94],["regular","mechanic","steady",1.80],["compact","pilot","measured",1.58]]:
		var model=art.actor({"name":"Lee","rig":{"body":row[0],"style":row[1],"gait":row[2]}})
		root.add_child(model)
		var s:Skeleton3D=model.get_node("Skeleton3D")
		structure(model,s,row[3])
		motion(model,s,row[2])
		model.free()
	var source={"name":"Bee","rig":{"style":"mechanic","body":"regular"}}
	var left=art.actor(source)
	source.rig={"style":"mechanic","body":"regular","gesture":"lively","gait":"brisk"}
	var right=art.actor(source)
	var a=left.get_node("Skeleton3D")
	var b=right.get_node("Skeleton3D")
	check(a.get_node("Character").mesh==b.get_node("Character").mesh,"Identical outfits reuse geometry across movement styles")
	Rig.speak(left,1)
	check(a!=b and not a.get_bone_pose_scale(a.find_bone("Mouth")).is_equal_approx(b.get_bone_pose_scale(b.find_bone("Mouth"))),"Shared art retains independent poses")
	left.free()
	right.free()
	var ordinary=art.actor({"name":"Lee"})
	check(not ordinary.has_meta("grove_rig"),"CP03 characters stay unchanged")
	Rig.speak(ordinary,0.9)
	ordinary.free()
	print("Rig · %d checks, %d failures · three fits and gaits, max sampled stance drift %.4f mm"%[checks,failures,max_slip*1000])
	quit(int(failures>0))
