extends "res://tests/walk_test.gd"
## Refit a voiced pair through English. Exercise six independent skeletons
## on a floor, then interrupt and reload the actual player conversation.
## godot --headless --fixed-fps 60 --script tests/performance_trial_test.gd
const Store=preload("res://addons/grove/workspace.gd")
const Brief=preload("res://addons/grove/brief.gd")
const Rig=preload("res://runtime/rig.gd")
const Speech=preload("res://runtime/speech.gd")
const Expressions=preload("res://runtime/expressions.gd")
const CLIPS=["welcome","hint","clue"]
const SOCKETS={"left hand":"HandL","right hand":"HandR","head":"Head","back":"Spine"}
const FITS=[
	["compact","measured","lantern","left hand"],["tall","brisk","baton","right hand"],
	["tall","steady","hat","head"],["regular","measured","pack","back"],
	["regular","brisk","baton","left hand"],["compact","steady","lantern","right hand"]]
const DIRECT="""Enable foot placement for Mina. Enable foot placement for Otis.
Make Mina look curious. Make Otis look sad at 50 percent.
Give Welcome a happy expression at 80 percent.
Give Hint a worried expression. Give Clue a surprised expression."""
const REVISIONS=[
	"""Rig Mina as a compact pilot. Give Mina a measured gait. Give Mina full detail.
Attach a teal lantern to Mina's left hand.
Rig Otis as a tall mechanic. Give Otis a brisk gait. Give Otis simple detail.
Attach a gold baton to Otis's right hand.""",
	"""Rig Mina as a tall traveler. Give Mina a steady gait. Give Mina full detail.
Attach a blue hat to Mina's head.
Rig Otis as a regular pilot. Give Otis a measured gait. Give Otis simple detail.
Attach a brown pack to Otis's back.""",
	"""Rig Mina as a regular mechanic. Give Mina a brisk gait. Give Mina full detail.
Attach a gold baton to Mina's left hand.
Rig Otis as a compact traveler. Give Otis a steady gait. Give Otis simple detail.
Attach a red lantern to Otis's right hand."""]
const WIDTH={"rest":1.0,"closed":0.94,"teeth":1.0,"tongue":1.06,"wide":1.27,
	"open":1.06,"round":0.72,"pucker":0.49,"hiss":1.13}
var peak_mount=0.0
var peak_basis=0.0
var poses=0
var contacts=0
var slide={"start":0.0,"stop":0.0,"straight":0.0,"turn":0.0,"still":0.0}
var peak_penetration=0.0
var longest_gap=0
var peak_mouth_error=0.0
var event_count=0
var tracks={}
var shapes={}
var route=0.0
var runs=0
var live_checks=0
var misses=0

func expect(ok:bool,label:String)->bool:
	checks+=1
	if not ok:
		misses+=1
		if misses<12: printerr("FAILED Performance trial · ",label)
	return ok

func author()->Array:
	var source=FileAccess.get_file_as_string("res://examples/sun_archive.brief.txt")
	var base=Brief.compile(source+"\n"+DIRECT,Store.blank())
	if not expect(base.has("world"),base.get("error","English direction")):return []
	var w=base.world
	var versions=[]
	var fits={}
	for edit in REVISIONS:
		var change=Brief.compile(edit,w)
		if not expect(change.has("world"),change.get("error","New fittings")):return []
		var after=change.world
		expect(w.dialogue==after.dialogue and true not in after.modules.values(),"No rewriting lines or requiring a genre module")
		for id in ["mina","otis"]:
			var rig=after.actors[id].rig
			fits[rig.body+rig.detail]=true
			expect(rig.feet and rig.has("accessory") and w.actors[id].voice==after.actors[id].voice,"Retained voice and foot placement")
		versions.append(after)
		w=after
	expect(fits.size()==6,"All three builds at both mesh details")
	return versions

func timeline(w:Dictionary):
	var player=Speech.new()
	root.add_child(player)
	for id in CLIPS:
		if not expect(player.play_line(w,id) and player.has_phones(),"Aligned recording "+id):break
		var start=0
		var valid=true
		var samples=[]
		for cue in player.cues():
			var stop:int=cue[0]
			var middle=player.face_at((start+stop)*0.5/16000.0)
			valid=valid and start<stop and middle.phone==cue[1] and middle.weight==0
			valid=valid and player.face_at((start+0.5)/16000.0).phone==cue[1]
			valid=valid and player.face_at((stop-0.5)/16000.0).phone==cue[1]
			if cue[1] in ["p","b","m"]:valid=valid and middle.shape=="closed" and middle.openness==0
			if cue[1]=="pau":valid=valid and middle.shape=="rest" and middle.openness==0
			shapes[middle.shape]=true
			event_count+=1
			start=stop
		expect(valid and start==roundi(16000*player.duration()),"Every cue midpoint and both half-sample edges match the recording "+id)
		for frame in ceili(player.duration()*60.0):
			samples.append(player.face_at(frame/60.0))
		tracks[id]=samples
		player.stop_line()
	expect(shapes.has_all(WIDTH.keys()),"Varied vowels and lip closures")
	player.free()

func floor_body():
	var plane=StaticBody3D.new()
	var shape=CollisionShape3D.new()
	shape.shape=BoxShape3D.new()
	shape.shape.size=Vector3(60,0.20,60)
	plane.position.y=-0.10
	plane.add_child(shape)
	root.add_child(plane)
	return plane

# Measure two opposing vertices on the actual shoe, in foot-bone bind
# coordinates. Neither gait phase nor an internal IK pin declares contact.
func markers(sk:Skeleton3D,side:String)->Dictionary:
	var skin=sk.get_node("Character")
	var arrays=skin.mesh.surface_get_arrays(0)
	var bone=sk.find_bone("Foot"+side)
	var verts=arrays[Mesh.ARRAY_VERTEX]
	var ids=arrays[Mesh.ARRAY_BONES]
	var weights=arrays[Mesh.ARRAY_WEIGHTS]
	var toe=Vector3(0,0,-INF)
	var heel=Vector3(0,0,INF)
	for i in verts.size():
		if ids[4*i]!=bone or weights[4*i]<0.999 or verts[i].y>0.001:continue
		if verts[i].z>toe.z:toe=verts[i]
		if verts[i].z<heel.z:heel=verts[i]
	expect(toe.is_finite() and heel.is_finite() and toe.z-heel.z>0.20,"Sole spans heel to toe")
	var bind=skin.skin.get_bind_pose(bone)
	return {"bone":bone,"toe":bind*toe,"heel":bind*heel}

func mount(w:Dictionary,id:String,i:int):
	var person=w.actors[id]
	var model=Rig.make(person)
	root.add_child(model)
	model.position=Vector3((i-2.5)*3.5,0,-10)
	var sk=model.get_node("Skeleton3D")
	var socket=sk.get_node("Accessory")
	var item=socket.get_node("Item")
	var spec=person.rig
	var fit=model.get_meta("grove_rig")
	expect([spec.body,spec.gait,fit.worn,spec.accessory.socket]==FITS[i],"English fitting "+str(i))
	var bone=sk.find_bone(SOCKETS[FITS[i][3]])
	var seat=Vector3(0,-0.07*fit.legs,0.009*fit.height)
	var size=Vector3.ONE*fit.height
	if FITS[i][3] in ["head","back"]:
		var crown=FITS[i][3]=="head"
		var y=0.87*fit.legs+((1.705 if crown else 1.185)-0.87)*fit.torso
		seat=Vector3(0,y,0 if crown else -0.20*fit.height)-sk.get_bone_global_rest(bone).origin
		size=Vector3(fit.width,fit.torso,fit.height)
	expect(item.position.is_equal_approx(seat) and item.scale.is_equal_approx(size),"Grip or seat fitted to proportions")
	expect(bone==socket.bone_idx and not socket.override_pose,"Selected socket on "+id)
	return {"id":id,"w":w,"model":model,"sk":sk,"bone":bone,"item":item,"offset":Transform3D(Basis.from_scale(size),seat),
		"feet":[markers(sk,"L"),markers(sk,"R")],"guarded":false,"gap":0,"stance_count":0,"walk":0.0,"max_swing":0.0}

func measure(row:Dictionary,kind:String):
	var sk:Skeleton3D=row.sk
	var expected:Transform3D=sk.global_transform*sk.get_bone_global_pose(row.bone)*row.offset
	var actual:Transform3D=row.item.global_transform
	peak_mount=maxf(peak_mount,actual.origin.distance_to(expected.origin))
	for i in 3:peak_basis=maxf(peak_basis,actual.basis[i].distance_to(expected.basis[i]))
	var support=false
	for foot in row.feet:
		var frame:Transform3D=sk.global_transform*sk.get_bone_global_pose(foot.bone)
		var toe:Vector3=frame*foot.toe
		var heel:Vector3=frame*foot.heel
		peak_penetration=maxf(peak_penetration,-minf(toe.y,heel.y))
		row.max_swing=maxf(row.max_swing,minf(toe.y,heel.y))
		if maxf(toe.y,heel.y)>0.001:
			foot.erase("anchor")
			continue
		support=true
		if not foot.has("anchor"):
			foot.anchor=[toe,heel]
			row.stance_count+=1
			contacts+=1
		var shift=maxf((toe-foot.anchor[0]).slide(Vector3.UP).length(),(heel-foot.anchor[1]).slide(Vector3.UP).length())
		slide[kind]=maxf(slide[kind],shift)
	row.gap=0 if support else row.gap+1
	longest_gap=maxi(longest_gap,row.gap)
	poses+=1

func check_face(row:Dictionary,sample:Dictionary,expression:Dictionary):
	var sk:Skeleton3D=row.sk
	var face:MeshInstance3D=sk.get_node("Face")
	var width=lerpf(WIDTH[sample.shape],WIDTH[sample.next_shape],sample.weight)
	var jaw=sk.get_bone_pose_scale(sk.find_bone("Mouth"))
	peak_mouth_error=maxf(peak_mouth_error,absf((jaw.y-1.0)/2.9-sample.openness))
	peak_mouth_error=maxf(peak_mouth_error,absf(jaw.x-width))
	peak_mouth_error=maxf(peak_mouth_error,absf(face.get_blend_shape_value(0)-sample.openness))
	for i in range(7,13):
		var target=expression.intensity if face.mesh.get_blend_shape_name(i)==expression.mood else 0.0
		peak_mouth_error=maxf(peak_mouth_error,absf(face.get_blend_shape_value(i)-target))

func rehearsal(versions:Array):
	var ground=floor_body()
	var rows=[]
	for w in versions:
		for id in ["mina","otis"]:rows.append(mount(w,id,rows.size()))
	await physics_frame
	await physics_frame
	var frame=0
	for id in CLIPS:
		for sample in tracks[id]:
			var k=frame%240
			var moving=k>=15 and k<119 or k>=151 and k<211
			var turning=(k>=70 and k<119) or (k>=151 and k<180)
			var speed=[0.7,1.12,1.65][(frame/240)%3]
			var kind="still"
			if moving:kind="start" if k<44 or k>=151 and k<180 else ("turn" if turning else "straight")
			elif k>=119 and k<147 or k>=211:kind="stop"
			if k==15 or k==151:runs+=1
			for row in rows:
				var model:Node3D=row.model
				if turning:model.rotation.y+=0.006
				if moving:
					model.position+=model.basis.z*(speed/60.0)
					row.walk+=speed/60.0
				model.set_meta("grove_guard",k>=119 and k<151)
				var talking=row.id==row.w.dialogue[id].speaker
				Rig.animate(model,frame/60.0,moving,talking)
				Rig.contacts(model,{})
				if model.get_meta("grove_rig").guard_weight>=0.95:row.guarded=true
				var direction=Expressions.resolve(row.w,row.id,id)
				if talking:Rig.perform(model,direction,sample)
				check_face(row,sample if talking else Speech.Phones.rest(),direction)
			await process_frame
			for row in rows:measure(row,kind)
			frame+=1
	for row in rows:
		expect(row.guarded,"Guard pose reached as listener")
		expect(row.stance_count>15 and row.max_swing>0.06 and row.walk>6,"Alternating floor contacts and visible swing")
		route=row.walk
		row.model.free()
	ground.free()
	expect(peak_mount<0.00001 and peak_basis<0.00001,"Socket stays aligned at every pose")
	expect(peak_mouth_error<0.00001,"Blend channels and jaw follow the sampled shapes")

	for kind in slide:
		expect(slide[kind]<=0.001,"Heel and toe stay within 1 mm of first contact during "+kind)
	expect(peak_penetration<=0.001 and longest_gap==0,"No clipped soles or unsupported frames")

# Compare live performance only while the audio clock brackets a stable
# sound. The deterministic rehearsal above covers every blend and pause.
func listen(id:String,speaker:String,mood:String):
	var audio=game.speech
	if not expect(game.panel=="dialogue" and audio.line==id and audio.speaker==speaker and audio.has_phones() and audio.playing(),"Active recording "+id):return
	var seen={}
	var other="otis" if speaker=="mina" else "mina"
	var listener={"sk":game.actors[other].get_node("Skeleton3D")}
	var actor={"sk":game.actors[speaker].get_node("Skeleton3D")}
	var direction=game._line_expression
	expect(direction.mood==mood,"Line direction "+id)
	for tick in 90:
		OS.delay_msec(8)
		await physics_frame
		var before=audio.elapsed()
		await process_frame
		var after=audio.elapsed()
		check_face(listener,Speech.Phones.rest(),Expressions.resolve(game.state.world,other))
		if after<=0 or after-before>0.025:continue
		var a=audio.face_at(before)
		var b=audio.face_at(after)
		if a.shape=="rest" or a.phone!=b.phone or a.weight>0 or b.weight>0:continue
		check_face(actor,b,direction)
		seen[b.shape]=true
		if seen.size()>=2:break
	expect(seen.size()>=2 and audio.playing(),"Two distinct live mouth shapes before interruption on "+id)
	live_checks+=seen.size()

func live_player(w:Dictionary):
	var f=FileAccess.open(slot+".tmp",FileAccess.WRITE)
	f.store_string(Store.encode(w))
	f.close()
	game=Game.new()
	game._world_path=slot+".tmp"
	root.add_child(game)
	await _wait(5)
	await _use("actors","mina",1.35)
	await listen("welcome","mina","happy")
	await _choose(1,"hint")
	await listen("hint","otis","worried")
	_check(game.quicksave(slot)=="","Save during a recording")
	await _tap(KEY_1)
	expect(game.panel=="" and not game.speech.playing() and not game.speech.has_phones(),"End the conversation and clear cues")
	_check(game.quickload(slot)=="","Reload the conversation")
	await listen("hint","otis","worried")
	await _tap(KEY_1)
	await _use("actors","mina",1.35)
	await _choose(2,"clue")
	await listen("clue","mina","surprised")
	await _tap(KEY_ESCAPE)
	await _wait(3)
	expect(game.panel=="" and not game.speech.playing(),"Interrupt a same-speaker replacement")
	for id in ["mina","otis"]:
		check_face({"sk":game.actors[id].get_node("Skeleton3D")},Speech.Phones.rest(),Expressions.resolve(w,id))
	expect(peak_mouth_error<0.00001,"Live speaker, silent listener and restored expressions")
	_cleanup()
	game.free()
	for i in 8:
		OS.delay_msec(10)
		await process_frame

func _run():
	var versions=author()
	if versions:
		timeline(versions[0])
		if not misses:await rehearsal(versions)
		if not misses:await live_player(versions[0])
	var mm={}
	for kind in slide:mm[kind]=snappedf(slide[kind]*1000,0.0001)
	print("PERFORMANCE_TRIAL ",JSON.stringify({"fits":versions.size()*2,"tracks":tracks.size(),"phones":event_count,
		"shapes":shapes.keys(),"poses":poses,"route_m_per_fit":snappedf(route,0.001),"starts_per_fit":runs,
		"contacts":contacts,"peak_slide_mm":mm,"max_unsupported_frames":longest_gap,"peak_penetration_mm":peak_penetration*1000,
		"peak_socket_mm":peak_mount*1000,"peak_axis_error":peak_basis,"peak_face_error":peak_mouth_error,
		"live_shape_checks":live_checks,"checks":checks,"failures":misses+int(failed)}))
	quit(int(misses>0 or failed))

