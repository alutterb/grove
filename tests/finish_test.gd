extends SceneTree
const Finish = preload("res://runtime/finish.gd")
const English = preload("res://addons/grove/english.gd")
const Store = preload("res://addons/grove/workspace.gd")
const Brief = preload("res://addons/grove/brief.gd")
const Art = preload("res://runtime/art.gd")
const Forge = preload("res://runtime/forge.gd")
const LINES = """Add a box named Tall Pedestal at (-2, 0)
Finish Tall Pedestal with weathered copper
Set Tall Pedestal's finish seed to 21
Set Tall Pedestal's UV scale to 2
Rotate Tall Pedestal's UVs by 90 degrees
Set Tall Pedestal's roughness to 0.4
Set Tall Pedestal's metallic to 0.7
Set Tall Pedestal's finish resolution to 64 pixels
Set Tall Pedestal's relief to 1.25
Use triplanar mapping on Tall Pedestal
Add a box named Muse at (2, 0)
Give Muse a polished jade marble finish"""
var checks := 0
var failures := 0

func expect(ok:bool, label:String):
	checks+=1
	if not ok:
		printerr("FAILED ",label)
		failures+=1

func authoring():
	var w = Store.blank()
	var plan=English.plan(LINES,w)
	if "error" in plan:
		expect(false,plan.error)
		return
	var result = Store.apply(w,plan)
	if result.has("error"):
		expect(false,result.error)
		return
	expect(w.props.is_empty(),"World untouched")
	var doc = result.world
	var p = doc.props.tall_pedestal.finish
	var m = doc.props.muse.finish
	expect(p.pattern=="copper" and p.seed==21 and p.resolution==64,"Named finish")
	expect(p.relief==1.25 and p.metallic==0.7 and p.roughness==0.4,"Individual PBR controls")
	expect(p.rotation==90 and p.mapping=="triplanar" and p.tiles==2,"UV settings")
	expect(m.pattern=="marble" and m.tint=="#227466" and m.roughness==0.19,"Quality and tint")
	var b = Brief.compile(LINES.replace("\n",". ")+".",w)
	expect("world" in b and b.world==doc,"Brief and English agree. "+b.get("error",""))
	var focus = {"table":"props","id":"tall_pedestal"}
	var edit = "Rotate its UVs by 30 degrees"
	var rev=Store.apply(doc,English.plan(edit+"\nSet its finish tint to #f0a241\nSet the roughness of it to default",doc,focus))
	expect("world" in rev,"Follow-up. "+rev.get("error",""))
	if "world" in rev:
		var change=rev.world.props.tall_pedestal.finish
		expect(change.rotation==120 and change.tint=="#f0a241" and not change.has("roughness"),"Partial edit")
		expect(rev.world.props.muse==doc.props.muse and doc.props.tall_pedestal.finish.rotation==90,"Other records and old draft retained")
	rev=Store.apply(doc,English.plan("Clear Tall Pedestal's finish",doc,focus))
	expect("world" in rev and not rev.world.props.tall_pedestal.has("finish"),"Remove only this finish")
	var legacy=Store.apply(w,English.plan("Add a box named Test\nGive it a red marble finish",w))
	expect(legacy.get("world",{}).get("props",{}).get("test",{}).get("texture","")=="marble","CP03 marble syntax preserved")
	for bad in ["Set Tall Pedestal's UV scale to 0", "Set Tall Pedestal's metallic to 1.5", "Finish Muse with unobtainium", "Set Muse's finish resolution to 75", "Set Muse's finish seed to 1.2", "Set Muse's finish tint to #ed"]:
		expect(Store.apply(doc,English.plan(bad,doc)).has("world"),"Keep "+bad)
	for bad in ["Finish Missing with oak"]:
		var change = English.plan(bad,doc)
		expect("error" in change or "error" in Store.apply(doc,change),"Refuse "+bad)
	expect(not Finish.validate({"pattern":"oak","extra":true,"mapping":"invalid","resolution":75,"tiles":25}),"Use known fields of a custom finish")
	for bad in [null,false,[],1,{},{"pattern":7},{"pattern":"oak","tiles":"1"},{"pattern":"oak","seed":INF},{"pattern":"oak","resolution":true},{"pattern":"oak","relief":NAN},{"pattern":"oak","tint":8}]:
		expect(Finish.validate(bad)!="","Validation "+str(bad))
		var test=doc.duplicate(true)
		test.props.muse.finish=bad
		expect(Store.verify(test).has("world"),"Graph keeps "+str(bad))

func map_checks():
	var samples={}
	for pattern in Finish.PALETTE:
		var maps = Finish.maps({"pattern":pattern})
		expect(maps.size()==5,pattern+" has five maps")
		for key in Finish.MAPS:
			var img = maps[key].get_image()
			expect(img.get_width()==128 and img.get_height()==128 and img.has_mipmaps(),pattern+" mip chain "+key)
			var continuous = true
			for x in 128:
				if img.get_pixel(x,0)!=img.get_pixel(x,127) or img.get_pixel(0,x)!=img.get_pixel(127,x):
					continuous=false
			expect(continuous,pattern+" periodic edge "+key)
			var lo = 2.0
			var hi = -2.0
			var unit = true
			for y in range(0,128,3):
				for x in range(0,128,3):
					var c:Color=img.get_pixel(x,y)
					lo=minf(lo,c.r)
					hi=maxf(hi,c.r)
					if key=="normal":
						var n=Vector3(c.r,c.g,c.b)*2.0-Vector3.ONE
						if n.z<=0 or abs(n.length()-1)>0.02: unit=false
			if key=="normal": expect(unit,pattern+" normalized forward normals")
			if key!="metallic" or pattern in ["copper","brass","basalt"]:
				expect(hi>lo,pattern+" map variation "+key)
			else:
				expect(hi==0,pattern+" dielectric")
		samples[pattern]=maps.albedo.get_image().get_data()
	var a={"pattern":"copper","resolution":64,"seed":21,"metallic":0.8,"roughness":0.4}
	var set_a=Finish.maps(a)
	expect(is_same(set_a,Finish.maps({"rotation":90,"tiles":2,"mapping":"triplanar","relief":0.5}.merged(a))),"UV and relief edits share maps")
	expect(absf(set_a.metallic.get_image().get_pixel(3,4).r-0.8)<0.005 and absf(set_a.roughness.get_image().get_pixel(3,4).r-0.4)<0.005,"Scalar overrides")
	expect(samples.oak!=Finish.maps({"pattern":"oak","seed":2}).albedo.get_image().get_data(),"Seed changes material")
	# Run past the LRU limit with distinct materials, then regenerate.
	for i in 9:
		Finish.maps({"pattern":"brass","seed":i,"resolution":256})
		expect(Finish._pixels<=Finish.CACHE_PIXELS,"Cache pixel budget")
	expect(Finish._cache.size()==8 and Finish._pixels==Finish.CACHE_PIXELS,"Oldest map sets evicted")
	expect(samples.oak==Finish.maps({"pattern":"oak"}).albedo.get_image().get_data(),"Deterministic regeneration")

func swap():
	var art=Art.new()
	var prop={"kind":"box","finish":{"pattern":"oak"}}
	var a=art.prop(prop)
	var b=art.prop(prop)
	root.add_child(a)
	root.add_child(b)
	var left:MeshInstance3D = a.find_children("*","MeshInstance3D",true,false).filter(func(n): return n.mesh is ArrayMesh)[0]
	var right:MeshInstance3D = b.find_children("*","MeshInstance3D",true,false).filter(func(n): return n.mesh is ArrayMesh)[0]
	var old=right.get_active_material(0)
	var collider=a.find_children("*","CollisionShape3D",true,false)[0].shape
	var mesh=left.mesh
	expect(old is ShaderMaterial and old.get_shader_parameter("albedo_map")==left.get_active_material(0).get_shader_parameter("albedo_map"),"Map reuse across nodes")
	Finish.apply(a,{"pattern":"ceramic","mapping":"triplanar","rotation":90,"tiles":2})
	var changed = left.get_active_material(0)
	expect(changed.get_shader_parameter("albedo_map")!=old.get_shader_parameter("albedo_map"),"Live swap")
	expect(changed.get_shader_parameter("triplanar") and changed.get_shader_parameter("tiles")==2.0 and is_equal_approx(changed.get_shader_parameter("rotation"),PI/2),"Projection, tiling and rotation reach shader")
	expect(right.get_active_material(0)==old and left.mesh==mesh and a.find_children("*","CollisionShape3D",true,false)[0].shape==collider,"Other instance, geometry and collision stable")
	for n in a.find_children("*","MeshInstance3D",true,false):
		if n.mesh is PlaneMesh: expect(n.get_active_material(0) is StandardMaterial3D,"Transparent contact retained")
	a.free()
	b.free()
	var pot = art.prop({"kind":"box","mesh":Forge.recipe("vase"),"finish":{"pattern":"marble"}})
	expect(pot.find_children("*","MeshInstance3D",true,false).any(func(n): return n.get_active_material(0) is ShaderMaterial),"Procedural silhouette accepts finish")
	pot.free()

func _init(): call_deferred("run")

func run():
	authoring()
	map_checks()
	swap()
	await _react()
	print("Finish • %d checks, %d failures"%[checks,failures])
	quit(int(failures>0))

const Game = preload("res://runtime/game.gd")
const REACT = """Disable combat, inventory, journal and progression.
Enable streaming. Set cell size to 8 meters. Set world extent to 96 meters.
Add a console named Switch at (0, 4). Add a vase named Vessel at (-2, 2).
Finish Vessel with weathered copper.
When listening is true finish Vessel with polished jade marble.
When listening is true set Vessel's UV scale to 2.
Add a console named Reset at (2, 4).
Add a goal named Listen: use Switch. When Listen is complete set listening true.
Add a goal named Mute: use Reset. When Mute is complete set listening false."""

func _view(game) -> Dictionary:
	return game.props.vessel.get_meta("grove_finish_spec",{})

func _wait(frames:int):
	for i in frames: await physics_frame

func _react():
	var plan=Brief.compile(REACT,Store.blank())
	expect(plan.has("world"),"Compile conditional finish "+plan.get("error",""))
	if not "world" in plan: return
	var spec=plan.world.props.vessel.finish
	expect(spec.pattern=="copper" and spec.when.finish.pattern=="marble" and spec.when.finish.tiles==2 and not spec.has("tiles"),"Alternate UV controls")
	expect(Finish.resolve(spec,{}).pattern=="copper","Absent flag is false")
	var inverse=spec.duplicate(true)
	inverse.when.value=false
	expect(Finish.resolve(inverse,{}).pattern=="marble","Negative condition")
	var clear=Store.apply(plan.world,English.plan("Clear Vessel's alternate finish",plan.world))
	expect(clear.has("world") and not clear.world.props.vessel.finish.has("when"),"Remove alternate only")
	for bad in [{},false,{"flag":"","value":true,"finish":spec},{"flag":"ok","value":0,"finish":{"pattern":"oak"}},{"flag":"ok","value":true,"finish":spec},{"flag":"ok","value":true,"finish":{"pattern":"invalid"}}]:
		expect(Finish.validate({"pattern":"copper","when":bad})!="","Reject invalid switch")
	var slot="user://finish_%d_%d.json"%[OS.get_process_id(),Time.get_ticks_usec()]
	var f=FileAccess.open(slot+".world",FileAccess.WRITE)
	f.store_string(Store.encode(plan.world))
	f.close()
	var game=Game.new()
	game._world_path=slot+".world"
	root.add_child(game)
	await _wait(6)
	expect(_view(game).pattern=="copper","Start with copper")
	var model=game.props.vessel
	var body=model.find_children("*","CollisionShape3D",true,false)[0]
	var other=game.props.reset
	game.interact_id("switch","props")
	await _wait(2)
	expect(game.state.data.flags.get("listening",false) and _view(game).pattern=="marble","Goal changes finish during play")
	expect(model==game.props.vessel and body==model.find_children("*","CollisionShape3D",true,false)[0] and other==game.props.reset,"Mesh nodes and collision persist")
	expect(game.quicksave(slot)=="","Save after changing finish")
	game.player.position=Vector3(40,0,7)
	await _wait(5)
	expect(not game.props.has("vessel"),"Distant prop evicted")
	game.player.position=Vector3(0,0,7)
	await _wait(6)
	expect(game.props.has("vessel") and _view(game).pattern=="marble","Alternate finish survives remount")
	game.interact_id("reset","props")
	await _wait(2)
	expect(game.state.data.flags.get("listening",true)==false and _view(game).pattern=="copper","Clearing signal restores finish")
	expect(game.quickload(slot)=="" and _view(game).pattern=="marble","Saved signal restores correct surface")
	game.free()
	await process_frame
	for ext in ["",".world",".tmp",".bak"]:
		if FileAccess.file_exists(slot+ext): DirAccess.remove_absolute(slot+ext)
