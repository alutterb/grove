extends SceneTree
## Check actual mesh vertices after Godot applies morph weights, including
## pauses and mixed shapes. A desktop display adds rendered color checks.
const Rig=preload("res://runtime/rig.gd")
const Face=preload("res://runtime/face.gd")
const VOICE={"rest":0.0,"closed":0.0,"teeth":0.14,"tongue":0.32,"wide":0.43,
	"open":0.86,"round":0.63,"pucker":0.26,"hiss":0.11}
var checks=0
var failures=0
var poses=0
var max_aperture_error=0.0
var max_blend_error=0.0

func _init():run.call_deferred()

func check(ok:bool,why:String):
	checks+=1
	if not ok:
		failures+=1
		if failures<=10:printerr("FAILED: ",why)

func cue(shape:String)->Dictionary:
	return {"shape":shape,"openness":VOICE[shape]}

func vertices(face:MeshInstance3D)->PackedVector3Array:
	var baked=face.bake_mesh_from_current_blend_shape_mix()
	return baked.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]

func difference(a:PackedVector3Array,b:PackedVector3Array)->float:
	var result=0.0
	for i in a.size(): result=maxf(result,a[i].distance_to(b[i]))
	return result

func exercise(spec:Dictionary):
	var def={"rig":spec,"expression":{"mood":"curious","intensity":0.8}}
	var a=Rig.make(def)
	var b=Rig.make(def)
	root.add_child(a)
	root.add_child(b)
	var rig=a.get_meta("grove_rig")
	var face:MeshInstance3D=rig.face
	var copy:MeshInstance3D=b.get_node("Skeleton3D/Face")
	var original=vertices(copy)
	var sk:Skeleton3D=rig.skeleton
	var body=a.get_node("Skeleton3D/Character")
	check(face!=copy and face.mesh==copy.mesh and b.get_node("Skeleton3D/Character").mesh==body.mesh,"Instance weights, shared geometry")
	check(face.get_node(face.skeleton)==sk and face.skin==body.skin,"Identical bind matrices")
	check(face.mesh.get_faces().size()==3*(54 if spec.detail=="simple" else 148),"Reallocated facial triangle count")
	var neutral={"mood":"neutral"}
	Rig.perform(a,neutral,{})
	var basis=vertices(face)
	var origin=rig._point(Vector3(0,1.551,0))
	var middle=[]
	var corners=[]
	var cheeks=[]
	for i in basis.size():
		var p=(basis[i]-origin)/Vector3(rig.width,rig.torso,rig.height)
		if absf(p.x)<0.0001 and absf(p.y)<0.01:middle.append(i)
		if absf(p.x-0.038)<0.0001 and absf(p.y)<0.01:corners.append(i)
		if p.x>0.06 and p.y<0.05:cheeks.append(i)
	check(middle.size()>=10 and corners.size()>=10 and cheeks.size()>=3,"Identify separate lips and cheeks")
	# Each ribbon emits a lower and an upper vertex at its center.
	# Ribbons 1, 2 and 3 are tongue, mouth cavity and upper teeth.
	var rest_y=basis[corners[0]].y
	var directions={}
	for mood in Face.MOODS:
		Rig.perform(a,{"mood":mood},{})
		var v=vertices(face)
		directions[mood]=v
		if mood=="happy":
			check((v[corners[0]].y-rest_y)/rig.torso>0.015,"Smile lifts mouth corner")
			check((v[cheeks[0]].y-basis[cheeks[0]].y)/rig.torso>0.008,"Smile raises cheeks")
		if mood=="sad":check((v[corners[0]].y-rest_y)/rig.torso< -0.011,"Frown lowers mouth corner")
		Rig.perform(a,{"mood":mood,"intensity":0.5},{})
		var half=vertices(face)
		for i in half.size():max_blend_error=maxf(max_blend_error,half[i].distance_to(basis[i].lerp(v[i],0.5)))
		Rig.perform(a,{"mood":mood,"intensity":0.0},{})
		check(difference(vertices(face),basis)<0.00001,"Zero intensity returns neutral "+mood)
		var mouths={}
		for shape in VOICE:
			Rig.perform(a,{"mood":mood},cue(shape))
			var mesh=vertices(face)
			var gap=(mesh[middle[7]].y-mesh[middle[2]].y)/rig.torso
			var expected=0.0009 if shape=="closed" else 0.002+VOICE[shape]*0.034
			max_aperture_error=maxf(max_aperture_error,absf(gap-expected))
			var valid=true
			for i in range(1,middle.size()):
				if mesh[middle[i]].y<mesh[middle[i-1]].y-0.00001:valid=false
			for prior in mouths.values():
				if difference(mesh,prior)<0.00025:valid=false
			if shape=="teeth":valid=valid and (mesh[middle[7]].y-mesh[middle[6]].y)/rig.torso>0.003
			if shape=="tongue":valid=valid and (mesh[middle[3]].y-mesh[middle[2]].y)/rig.torso>0.006
			check(valid,"Distinct, ordered lips "+mood+" "+shape)
			mouths[shape]=mesh
			poses+=1
		check(mouths.wide[corners[0]].x>mouths.open[corners[0]].x and mouths.open[corners[0]].x>mouths.round[corners[0]].x and mouths.round[corners[0]].x>mouths.pucker[corners[0]].x,"Vowel widths")
		check(mouths.pucker[middle[1]].z>mouths.open[middle[1]].z,"Pucker protrudes in depth")
		Rig.perform(a,{"mood":mood},{"shape":"wide","next_shape":"pucker","weight":0.5,"openness":0.345})
		var mixed=vertices(face)
		check(absf(mixed[corners[0]].x-0.5*(mouths.wide[corners[0]].x+mouths.pucker[corners[0]].x))<0.00001,"Mixed lip width")
	for mood in directions:
		for other in directions:
			if mood<other:check(difference(directions[mood],directions[other])>0.001,"Unique expression "+mood+" "+other)
	check(difference(vertices(copy),original)==0,"Shared mesh does not leak an expression")
	Rig.animate(a,1.91-rig.phase,false,true)
	Rig.perform(a,{"mood":"surprised"},cue("open"))
	check(sk.get_bone_pose_scale(rig.bones.Eyes).y<0.06,"Blink survives expression override")
	Rig.animate(a,2.2-rig.phase,false,false)
	check(difference(vertices(face),original)<0.00001 and sk.get_bone_pose_scale(rig.bones.Mouth)==Vector3.ONE,"Stop restores default and closes the mouth")
	a.free()
	b.free()

func photograph(actor:Node3D,mood:String,shape:String)->Image:
	Rig.perform(actor,{"mood":mood},cue(shape))
	await process_frame
	await RenderingServer.frame_post_draw
	return root.get_texture().get_image()

func changed(a:Image,b:Image)->int:
	var total=0
	for y in a.get_height():
		for x in a.get_width():
			var c=a.get_pixel(x,y)-b.get_pixel(x,y)
			if absf(c.r)+absf(c.g)+absf(c.b)>0.09:total+=1
	return total

func rendered():
	var stage=Node3D.new()
	root.add_child(stage)
	var actor=Rig.make({"name":"Maya","rig":{}})
	stage.add_child(actor)
	var key=DirectionalLight3D.new()
	key.rotation_degrees=Vector3(-19,20,0)
	stage.add_child(key)
	var camera=Camera3D.new()
	camera.position=Vector3(0,1.61,0.92)
	camera.fov=34
	stage.add_child(camera)
	await process_frame
	var baseline=await photograph(actor,"neutral","rest")
	var happy=await photograph(actor,"happy","rest")
	var opened=await photograph(actor,"happy","open")
	var closed=await photograph(actor,"happy","closed")
	var round_lips=await photograph(actor,"happy","pucker")
	var returned=await photograph(actor,"neutral","rest")
	var counts=[changed(baseline,happy),changed(opened,closed),changed(round_lips,opened),changed(baseline,returned)]
	check(counts[0]>30 and counts[1]>30 and counts[2]>30 and counts[3]==0,"Rendered smile, open, closure, pucker and neutral reset")
	print("Rendered pixel differences · ",counts)
	stage.free()

func run():
	for shape in ["compact","regular","tall"]:
		for detail in ["full","simple"]:
			exercise({"body":shape,"detail":detail,"style":"pilot" if shape=="compact" else ("mechanic" if shape=="regular" else "traveler"),
				"width":0.8 if detail=="simple" else 1.25,"leg_ratio":1.1 if shape=="compact" else 0.9})
	check(max_aperture_error<0.00001,"Gap tracks every phone across expressions and fits")
	check(max_blend_error<0.00001,"Half-strength morphs interpolate geometry")
	if DisplayServer.get_name()!="headless":await rendered()
	print("Face rig · %d checks, %d failures · %d poses, max gap error %.6f mm, max blend error %.6f mm"%[checks,failures,poses,max_aperture_error*1000,max_blend_error*1000])
	quit(int(failures>0))

