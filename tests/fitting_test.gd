extends SceneTree
const Store=preload("res://addons/grove/workspace.gd")

func accepted(value)->bool:
	var w=Store.blank()
	w.actors.sample={"rig":value}
	return Store.verify(w).has("world")

## CP05F. Inspect actual indexed geometry, skin weights, joint poses and
## BoneAttachment3D transforms rather than replaying the fitting equations.
const Rig=preload("res://runtime/rig.gd")
const JOINTS={"left hand":"HandL","right hand":"HandR","head":"Head","back":"Spine"}
const PAIRS=[["lantern","left hand"],["lantern","right hand"],["baton","left hand"],["baton","right hand"],["hat","head"],["pack","back"]]
var checks:=0
var failures:=0
var max_slip:=0.0
var max_drift:=0.0
var max_rotation:=0.0
var cost={"full":Vector2i(100000,0),"simple":Vector2i(100000,0)}
var saving:=1.0

func _init(): call_deferred("run")

func check(ok:bool,what:String):
	checks+=1
	if not ok:
		if failures<12: printerr("FAILED ",what)
		failures+=1

func options():
	for bad in [{"width":0.799},{"width":1.251},{"width":true},{"width":"0.8"},{"width":NAN},{"width":INF},
			{"leg_ratio":0.899},{"leg_ratio":1.101},{"leg_ratio":-INF},{"leg_ratio":null},{"detail":0},{"detail":"fine"},
			{"accessory":true},{"accessory":{}},{"accessory":{"item":"pack","socket":"back"}},
			{"accessory":{"item":"lantern","socket":"left hand","color":"#fffffX"}},
			{"accessory":{"item":"pack","socket":"back","color":"#bad"}},
			{"accessory":{"item":"pack","socket":"back","color":"#ffffff","extra":true}},
			{"accessory":{"item":"file","socket":"back","color":"#ffffff"}},{"accessory":{"item":[],"socket":false,"color":null}}]:
		check(accepted(bad),"Keep "+str(bad))
	for item in ["hat","pack","lantern","baton"]:
		for socket in JOINTS:
			var spec={"accessory":{"item":item,"socket":socket,"color":"#FA9824"}}
			check(accepted(spec),item+" on "+socket)
	for hand in ["left","right"]:
		var spec={"accessory":{"item":"baton","socket":hand+" hand","color":"#1855fd"},"reach":{"hand":hand,"prop":"beacon","height":1.14}}
		check(accepted(spec),"Keep reach on an occupied hand")
		spec.reach.hand="left" if hand=="right" else "right"
		check(accepted(spec),"The opposite hand may reach")

func counts():
	for style in Rig.ENUM.style:
		for pair in PAIRS+[[]]:
			var spec={"style":style}
			if pair: spec.accessory={"item":pair[0],"socket":pair[1],"color":"#b82b48"}
			var total={}
			for detail in ["full","simple"]:
				spec.detail=detail
				var actor=Rig.make({"rig":spec})
				var tris=0
				for part in actor.find_children("*","MeshInstance3D",true,false):
					tris+=floori(part.mesh.get_faces().size()/3.0)
				check(tris>0 and tris==Rig.triangles({"rig":spec}),"Count skinned and socket triangles "+str(spec))
				total[detail]=tris
				cost[detail]=Vector2i(mini(tris,cost[detail].x),maxi(tris,cost[detail].y))
				actor.free()
			saving=minf(saving,1.0-total.simple/float(total.full))
			check(total.simple<=2000 and total.simple<total.full*0.45,"Lightweight outfit "+str(spec))

func geometry(actor:Node3D,spec:Dictionary):
	var sk:Skeleton3D=actor.get_node("Skeleton3D")
	var figure:MeshInstance3D=sk.get_node("Character")
	var bounds=figure.mesh.get_aabb()
	check(absf(bounds.position.y)<0.003 and absf(bounds.end.y-spec.height)<0.01,"Foot-to-crown fit "+str(spec))
	var bind:Skin=figure.skin
	var valid=sk.get_bone_count()==17 and bind.get_bind_count()==17
	for i in sk.get_bone_count():
		valid=valid and (sk.get_bone_global_rest(i)*bind.get_bind_pose(i)).is_equal_approx(Transform3D.IDENTITY)
	check(valid,"Fitted inverse bind transforms")
	var arrays=figure.mesh.surface_get_arrays(0)
	var weights=arrays[Mesh.ARRAY_WEIGHTS]
	var ids=arrays[Mesh.ARRAY_BONES]
	var seen={}
	valid=weights.size()==ids.size() and weights.size()==4*arrays[Mesh.ARRAY_VERTEX].size()
	for i in range(0,weights.size(),4):
		var sum=0.0
		for k in range(i,i+4):
			valid=valid and ids[k]>=0 and ids[k]<17 and weights[k]>=0
			if weights[k]>0: seen[ids[k]]=true
			sum+=weights[k]
		valid=valid and absf(sum-1.0)<0.0001
	check(valid and seen.size()==17,"Normalized weights and every bone represented")
	var attachment:BoneAttachment3D=sk.get_node("Accessory")
	check(attachment.bone_name==JOINTS[spec.accessory.socket] and attachment.bone_idx==sk.find_bone(attachment.bone_name) and not attachment.override_pose,"Named socket attached")
	var item:MeshInstance3D=attachment.get_node("Item")
	var fit=actor.get_meta("grove_rig")
	var expected=Vector3(0,-0.07*fit.legs,0.009*fit.height)
	if spec.accessory.socket=="head": expected=Vector3.UP*0.215*fit.torso
	if spec.accessory.socket=="back": expected=Vector3(0,0.198*fit.torso,-0.20*fit.height)
	check(item.position.distance_to(expected)<0.00001 and item.get_aabb().has_point(Vector3.ZERO),"Grip or anchor crosses actual geometry at the fitted offset")
	check(item.skin==null and item.mesh.surface_get_arrays(0)[Mesh.ARRAY_BONES]==null,"Rigid accessory does not inherit a second skin deformation")

func cache():
	var spec={"body":"regular","height":1.8}
	var meshes=[]
	var rest=[]
	for change in [{},{"width":1.22},{"leg_ratio":1.10},{"width":1.22,"leg_ratio":1.10},{"detail":"simple"},{"gait":"brisk"}]:
		var actor=Rig.make({"rig":spec.merged(change)})
		var sk=actor.get_node("Skeleton3D")
		meshes.append(sk.get_node("Character").mesh)
		rest.append(sk.get_bone_global_rest(sk.find_bone("ThighR")).origin)
		actor.free()
	check(meshes[0]==meshes[5] and rest[0]==rest[5],"Playback can reuse immutable geometry")
	for a in 5:
		for b in a: check(meshes[a]!=meshes[b],"Distinct shapes have distinct meshes")
	check(rest[0].x<rest[1].x and is_equal_approx(rest[0].y,rest[1].y) and meshes[0].get_aabb().size.x<meshes[1].get_aabb().size.x,"Width fits both joints and clothing")
	check(rest[0].y<rest[2].y and is_equal_approx(rest[0].x,rest[2].x) and absf(meshes[0].get_aabb().size.y-meshes[2].get_aabb().size.y)<0.001,"Leg ratio changes hip height at fixed stature")
	check(rest[0]==rest[4],"Lower detail preserves proportions")

func matrix()->Array:
	var samples=[]
	for b in 3:
		for shape in 4:
			for accessory in PAIRS.size():
				var pair=PAIRS[accessory]
				var spec={"body":Rig.ENUM.body[b],"style":Rig.ENUM.style[(accessory+shape+b)%3],
					"gait":Rig.ENUM.gait[(accessory+shape)%3],"height":[1.45,1.8,2.1][(accessory+b)%3],
					"width":0.8 if shape%2==0 else 1.25,"leg_ratio":0.9 if shape<2 else 1.1,
					"accessory":{"socket":pair[1],"item":pair[0],"color":"#c13642"}}
				for detail in ["full","simple"]:
					var fit=spec.merged({"detail":detail})
					check(accepted(fit),"Legal extreme proportions")
					var actor=Rig.make({"rig":fit})
					actor.rotation.y=(shape-2)*0.36
					actor.scale=Vector3.ONE*(0.9+0.08*accessory)
					root.add_child(actor)
					geometry(actor,fit)
					var sk=actor.get_node("Skeleton3D")
					var joint=sk.get_node("Accessory")
					samples.append({"actor":actor,"sk":sk,"rig":actor.get_meta("grove_rig"),"joint":joint,
						"item":joint.get_node("Item"),"mount":joint.get_node("Item").transform,"pins":{},"hits":0})
	return samples

func run():
	options()
	counts()
	cache()
	var samples=matrix()
	check(Rig.wardrobe.size()<=Rig.CACHE_LIMIT,"Bounded outfit cache")
	# Advance poses with the game API, then let the engine deliver bone
	# notifications. Comparing local, pre-notification data would miss lag.
	await process_frame
	for frame in 151:
		for sample in samples:
			var actor=sample.actor
			if frame>=1 and frame<=120: actor.position+=actor.basis.z*(1.12/60.0)
			if frame>120: actor.rotation.y+=0.025
			Rig.animate(actor,frame/60.0,frame>=1 and frame<=120,frame>=121)
		await process_frame
		for sample in samples:
			var sk:Skeleton3D=sample.sk
			var goal:Transform3D=sk.global_transform*sk.get_bone_global_pose(sample.joint.bone_idx)*sample.mount
			var actual:Transform3D=sample.item.global_transform
			max_drift=maxf(max_drift,actual.origin.distance_to(goal.origin))
			for col in 3: max_rotation=maxf(max_rotation,goal.basis[col].distance_to(actual.basis[col]))
			if frame<15 or frame>120: continue
			for side in ["L","R"]:
				var q=fposmod(sample.rig.cycle+(0.5 if side=="L" else 0.0),1.0)
				if q>=0.5:
					sample.pins.erase(side)
					continue
				var foot=sk.to_global(sk.get_bone_global_pose(sk.find_bone("Foot"+side)).origin)
				if not sample.pins.has(side):
					sample.pins[side]=foot
					sample.hits+=1
				max_slip=maxf(max_slip,foot.distance_to(sample.pins[side]))
	for sample in samples:
		check(sample.hits>=3,"At least three support intervals")
		sample.actor.free()
	check(max_drift<0.00001 and max_rotation<0.00001,"Rigid mount follows pose in the same rendered frame")
	check(max_slip<0.002,"Steady, straight stance drift below 2 mm")
	print("Fitting · %d checks, %d failures · %d builds × 151 samples, max socket drift %.5f mm, basis error %.8f, stance drift %.4f mm, full %s and simple %s triangles, minimum saving %.2f%%"%[checks,failures,samples.size(),max_drift*1000,max_rotation,max_slip*1000,str(cost.full),str(cost.simple),saving*100])
	quit(int(failures>0))
