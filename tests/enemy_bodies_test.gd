extends SceneTree
## Enemy looks across runtime play, combat, preview, editor, zone view,
## recovery, scene sync, geometry budgets, prompt text and exported packs.
## godot --headless --fixed-fps 60 --script tests/enemy_bodies_test.gd
const Playable=preload("res://runtime/playable.gd")
const Art=preload("res://runtime/art.gd")
const Forge=preload("res://runtime/forge.gd")
const Rig=preload("res://runtime/rig.gd")
const SceneArt=preload("res://runtime/scene_art.gd")
const Tactics=preload("res://runtime/tactics.gd")
const Game=preload("res://runtime/game.gd")
const Store=preload("res://addons/grove/workspace.gd")
const Graph=preload("res://addons/grove/graph.gd")
const Geometry=preload("res://addons/grove/geometry.gd")
const Imported=preload("res://addons/grove/import_mesh.gd")
const SceneSync=preload("res://addons/grove/scene_sync.gd")
const Recovery=preload("res://addons/grove/recovery.gd")
const Pack=preload("res://addons/grove/pack.gd")
const Standalone=preload("res://addons/grove/standalone.gd")
const Stage=preload("res://addons/grove/stage.gd")
const Studio=preload("res://addons/grove/studio.gd")
const ZoneView=preload("res://addons/grove/zone_view.gd")
const Model=preload("res://addons/grove/model.gd")

var checks=0
var failures=0
var source="res://world/enemy_bodies_test_%d"%OS.get_process_id()
var folder="user://enemy_bodies_%d"%OS.get_process_id()
var store_existed=DirAccess.dir_exists_absolute(SceneArt.DIRECTORY)
var pins={}

class SyncHost extends Node:
	const AMBER=Color("ffbf75")
	var db
	var focused=null
	var busy=false
	var pending={}
	var request_context={}
	var note=""
	func _refresh(_relist=false): pass
	func _notify(message:String,_color=null): note=message
	func _saved(action:String,label:String): note=action+" · "+label

func check(ok:bool,label:String)->bool:
	checks+=1
	if not ok:
		failures+=1
		printerr("FAILED: "+label)
	return ok

func _init():
	run.call_deferred()

func _assembly(locked:=false)->Dictionary:
	var spec=Forge.Atelier.recipe("assembly",7,"ember")
	spec.size=[1.2,1.9,0.9]
	spec.locked=locked
	spec.design={"title":"Bone Construct","parts":[
		{"name":"Torso","shape":"box","channel":"body","at":[0,1.0,0],"size":[0.6,0.9,0.4]},
		{"name":"Skull","shape":"ball","channel":"light","at":[0,1.65,0],"size":[0.38,0.42,0.38]},
		{"name":"Spine","shape":"rod","channel":"trim","start":[0,0.2,0],"end":[0,1.4,0],"radius":0.08},
		{"name":"Halo","shape":"ring","channel":"accent","at":[0,1.75,0],"axis":"y","radius":0.34,"tube":0.04}
	]}
	return spec

func _save_scene(file:String,size:Vector3,add_ball:=false):
	var root_node=Node3D.new()
	root_node.name="Idol"
	var body=MeshInstance3D.new()
	body.name="Body"
	var box=BoxMesh.new()
	box.size=size
	body.mesh=box
	root_node.add_child(body)
	body.owner=root_node
	if add_ball:
		var crown=MeshInstance3D.new()
		crown.name="Crown"
		var ball=SphereMesh.new()
		ball.radius=0.35
		ball.height=0.7
		crown.mesh=ball
		crown.position=Vector3(0,size.y*0.5+0.3,0)
		root_node.add_child(crown)
		crown.owner=root_node
	var packed=PackedScene.new()
	packed.pack(root_node)
	ResourceSaver.save(packed,file)
	root_node.free()

func _attach_scene(file:String)->Dictionary:
	var result=Imported.read_scene(file)
	if result.has("mesh"): pins[result.mesh.sha256]=true
	return result

func _actual_tris(model:Node3D)->int:
	var total=0
	for node in model.find_children("*","MeshInstance3D",true,false):
		if node.mesh is PlaneMesh or node.visibility_range_begin>0: continue
		total+=node.mesh.get_faces().size()
	return floori(total/3.0)

func run():
	DirAccess.make_dir_recursive_absolute(source)
	DirAccess.make_dir_recursive_absolute(folder)
	var scene_file=source+"/idol.tscn"
	_save_scene(scene_file,Vector3(0.9,1.8,0.7))
	var attached=_attach_scene(scene_file)
	if not check(attached.has("mesh"),"pin enemy Godot scene: "+str(attached)):
		cleanup()
		quit(1)
		return
	var scene_mesh:Dictionary=attached.mesh
	test_look_table(scene_mesh)
	test_unknown_and_rules(scene_mesh)
	test_color_names()
	test_scene_tables(scene_mesh,scene_file)
	await test_gameplay(scene_mesh)
	await test_level_gaze()
	await test_stage_and_studio(scene_mesh,scene_file)
	test_zone_view(scene_mesh)
	test_prompt()
	test_pack_export(scene_mesh)
	cleanup()
	print("Enemy bodies · %d checks, %d failures"%[checks,failures])
	quit(1 if failures else 0)

func test_look_table(scene_mesh:Dictionary):
	var art=Art.new()
	var glb=Imported.read_glb("res://examples/assets/Armillary.glb","Grove · Armillary enemy credit")
	check(glb.has("mesh"),"read GLB mesh for enemy table test")
	var w=Store.blank()
	w.props.post={"name":"Post","kind":"sign","zone":"main","pos":[2,0]}
	w.items.blade={"name":"Blade","kind":"weapon","value":12}
	var cases=[
		["default drone",{},"enemies"],
		["explicit drone",{"kind":"drone"},"enemies"],
		["actor body",{"kind":"actor"},"actors"],
		["rig overrides drone",{"kind":"drone","rig":{"body":"tall","style":"pilot","expression_extra":1}},"actors"],
		["custom box",{"box_size":[1.4,2.1,0.8],"texture":"stone"},"props"],
		["unknown kind",{"kind":"ghoul","color":"red"},"props"],
		["mesh overrides rig",{"rig":{"body":"compact"},"mesh":{"profile":"vase"}},"props"],
		["short atelier family",{"mesh":{"profile":"atelier","kind":"radios"}},"props"],
		["short assembly",{"mesh":{"profile":"atelier","kind":"assembly","design":{"parts":[{"name":"Post","shape":"rod","channel":"trim","start":[0,0,0],"end":[0,1,0],"radius":0.06}]}}},"props"],
		["short rig motion",{"rig":{"body":"tall","motion":{"clip":"wave"}}},"actors"],
		["assembly parts",{"mesh":_assembly()},"props"],
		["godot scene",{"mesh":scene_mesh},"props"],
		["finish on crate",{"kind":"crate","finish":{"pattern":"copper"}},"props"],
		["building kind",{"kind":"building","building":{}},"props"],
		["level kind",{"kind":"level","level":{"shape":"room","width":6,"depth":6,"rise":3}},"props"]
	]
	if glb.has("mesh"): cases.append(["glb mesh",{"mesh":glb.mesh},"props"])
	for kind in Graph.KINDS:
		if kind in ["building","level"]: continue
		var rec={"kind":kind}
		if kind=="pickup": rec.item="blade"
		cases.append(["prop kind "+kind,rec,"props"])
	for profile in Forge.PROFILES:
		cases.append(["profile "+profile,{"mesh":{"profile":profile}},"props"])
	for body in Rig.ENUM.body:
		for style in Rig.ENUM.style:
			cases.append(["rig %s/%s"%[body,style],{"rig":{"body":body,"style":style,"accessory":{"item":"baton","socket":"right hand","color":"#8899aa"},"reach":{"prop":"post","hand":"left","height":1.0}},"expression":{"mood":"angry","intensity":0.8}},"actors"])
	for row in cases:
		var label:String=row[0]
		var rec:Dictionary=row[1].duplicate(true)
		rec.merge({"name":label,"zone":"main","pos":[0,0],"hp":30})
		var probe=w.duplicate(true)
		probe.enemies.unit=rec
		check(Graph.errors(probe).is_empty(),"accept "+label)
		var play=Playable.world(probe)
		var clean:Dictionary=play.enemies.unit
		check(Playable.enemy_body(clean)==row[2],"enemy_body "+label)
		var model=art.enemy(clean,play.items)
		check((model.get_node_or_null("Rotorcraft")!=null)==(row[2]=="enemies"),"drone node matches "+label)
		check(model.find_children("*","StaticBody3D",true,false).is_empty(),"no StaticBody3D on "+label)
		var box=Art.local_box(model)
		check(box.size.x>0 and box.size.y>0 and box.size.z>0,"valid local_box for "+label)
		check(Geometry.triangles("enemies",rec,probe)==_actual_tris(model),"geometry count matches "+label)
		model.free()
	# Stand-alone credits include enemy imported meshes.
	if glb.has("mesh"):
		var cw=Store.blank()
		cw.enemies.boss={"name":"Boss","zone":"main","pos":[0,0],"mesh":glb.mesh}
		check("Armillary enemy credit" in Standalone._credits(cw),"standalone credits include enemies")

func test_unknown_and_rules(scene_mesh:Dictionary):
	var w=Store.blank()
	w.props.altar={"name":"Altar","kind":"crate","zone":"main","pos":[2,0]}
	w.enemies.ghoul={"name":"Ghoul","zone":"main","pos":[0,0],"kind":"ghoul","mesh":{"profile":"human_statue"},"finish":{"pattern":"slime"},"box_size":[-1,0,0],"elevation":4}
	w.enemies.priest={"name":"Priest","zone":"main","pos":[3,0],"rig":{"body":"giant","style":"priest","skin":"pale","reach":{"prop":"altar","hand":"right","height":1.0}},"expression":{"intensity":0.5}}
	w.enemies.bad_mesh_only={"name":"Bot","zone":"main","pos":[6,0],"mesh":{"profile":"unknown_mesh"}}
	w.enemies.bad_rig_type={"name":"Stray","zone":"main","pos":[-3,0],"rig":"humanoid","kind":42,"color":"not_a_color"}
	w.enemies.locked_boss={"name":"Idol","zone":"main","pos":[-6,0],"mesh":_assembly(true)}
	var authored=w.duplicate(true)
	check(Graph.errors(w).is_empty(),"unknown enemy looks are accepted and saved")
	var play=Playable.world(w)
	check(w==authored,"Playable leaves authored enemy records untouched")
	check(Playable.enemy_body(play.enemies.ghoul)=="props" and not play.enemies.ghoul.has("mesh") and not play.enemies.ghoul.has("finish") and not play.enemies.ghoul.has("box_size") and not play.enemies.ghoul.has("elevation"),"ghoul keeps unknown kind, drops invalid mesh/finish/box_size/elevation")
	check(Playable.enemy_body(play.enemies.priest)=="actors" and play.enemies.priest.has("rig") and not play.enemies.priest.rig.has("body"),"unknown rig style keeps actor body")
	check(Playable.enemy_body(play.enemies.bad_mesh_only)=="enemies" and not play.enemies.bad_mesh_only.has("kind"),"invalid mesh alone falls back to drone without inventing kind")
	check(Playable.enemy_body(play.enemies.bad_rig_type)=="enemies" and not play.enemies.bad_rig_type.has("rig") and not play.enemies.bad_rig_type.has("kind"),"non-dict rig and non-string kind fall back to drone")
	check("enemies.priest.rig.reach.prop" in Graph.references(w,"props","altar"),"graph tracks enemy rig reach reference")
	var blocked=Store.apply(w,{"ops":[{"op":"patch","table":"enemies","id":"locked_boss","value":{"mesh":scene_mesh}}]})
	check(blocked.has("error") and blocked.get("person",false),"locked design on enemy cannot be overwritten")
	var cleared=Store.apply(w,{"ops":[{"op":"patch","table":"enemies","id":"priest","value":{"rig":null,"expression":null}}]})
	check(cleared.has("world") and not cleared.world.enemies.priest.has("rig") and not cleared.world.enemies.priest.has("expression"),"enemy look fields are removable")

func test_color_names():
	var w=Store.blank()
	var rig={"skin":"brown","hair":"black","accessory":{"item":"baton","socket":"right hand","color":"crimson"}}
	w.enemies.drone={"name":"Drone","zone":"main","pos":[0,0],"color":"black"}
	w.enemies.crate={"name":"Crate","zone":"main","pos":[2,0],"kind":"crate","color":"gray"}
	w.enemies.guard={"name":"Guard","zone":"main","pos":[4,0],"color":"crimson","rig":rig.duplicate(true)}
	w.enemies.palette={"name":"Palette","zone":"main","pos":[6,0],"color":"red"}
	w.enemies.stray={"name":"Stray","zone":"main","pos":[8,0],"color":"not_a_color","rig":{"skin":"pale","hair":7}}
	w.actors.guard={"name":"Guard","zone":"main","pos":[-4,0],"color":"crimson","rig":rig.duplicate(true)}
	w.props.crate={"name":"Crate","zone":"main","pos":[-2,0],"kind":"crate","color":"gray"}
	var play=Playable.world(w)
	check(play.enemies.drone.get("color")=="black","drone keeps a standard color name")
	check(play.enemies.crate.get("color")=="gray" and play.props.crate.get("color")=="gray","prop looks keep a standard color name")
	check(play.enemies.palette.get("color")==Playable.COLORS.red,"Grove color names keep their palette value")
	check(not play.enemies.stray.has("color") and not play.enemies.stray.rig.has("skin") and not play.enemies.stray.rig.has("hair"),"unreadable colors are dropped")
	var art=Art.new()
	for model in [art.enemy(play.enemies.guard,play.items),art.actor(play.actors.guard)]:
		var body=model.get_meta("grove_rig")
		check(body.coat==Color("crimson") and body.skin==Color("brown") and body.hair==Color("black"),"character body draws standard color names")
		check(body.spec.get("accessory",{}).get("color")=="crimson","accessory keeps a standard color name")
		model.free()

func test_scene_tables(scene_mesh:Dictionary,scene_file:String):
	# Table test across every member of SceneArt.TABLES ("props" and "enemies").
	for table in SceneArt.TABLES:
		var w=Store.blank()
		w[table].shared={"name":"Shared","zone":"main","pos":[0,0],"mesh":scene_mesh.duplicate(true)}
		if table=="props": w.props.shared.kind="box"
		check(Graph.errors(w).is_empty(),"Graph accepts scene on "+table)
		var bad=w.duplicate(true)
		bad[table].shared.mesh.source="user://outside.tscn"
		check(not Graph.errors(bad).is_empty() and (table+".shared.mesh") in Graph.errors(bad)[0],"Graph rejects unsafe scene path on "+table)
		var refs=SceneArt.references(w)
		check(refs.size()==1 and refs[0].table==table and refs[0].id=="shared","SceneArt.references finds "+table)
		for partitioned in [false,true]:
			var path=folder+"/rec-%s-%s.json"%[table,partitioned]
			var bw=w.duplicate(true)
			if partitioned: bw.partition={}
			check(Store.export_world(bw,path)=="","export recovery world for %s (partitioned=%s)"%[table,partitioned])
			var db=Store.new(path)
			db.open()
			var next=db.world.duplicate(true)
			next.title="Updated"
			check(db.commit(next,db.revision)=="","commit triggers backup for %s (partitioned=%s)"%[table,partitioned])
			var rows=db.recovery_status().backups
			var backup=Recovery._read(Recovery.absolute(path),rows[0].id,true)
			check(backup.error=="" and backup.scenes.keys()==[scene_mesh.sha256],"backup pins scene on %s (partitioned=%s)"%[table,partitioned])
	# Shared ID in both props and enemies syncs together in one undo entry.
	var sync_path=folder+"/sync_both.json"
	var sw=Store.blank()
	sw.props.shared={"name":"Prop Shared","kind":"box","zone":"main","pos":[-2,0],"mesh":scene_mesh.duplicate(true)}
	sw.enemies.shared={"name":"Enemy Shared","zone":"main","pos":[2,0],"mesh":scene_mesh.duplicate(true)}
	Store.export_world(sw,sync_path)
	var host=SyncHost.new()
	host.db=Store.new(sync_path)
	host.db.open()
	_save_scene(scene_file,Vector3(0.9,1.8,0.7),true)
	check(SceneSync.boundary(host)=="","SceneSync updates both props and enemies with the same ID")
	var new_sha=FileAccess.get_sha256(scene_file)
	pins[new_sha]=true
	check(host.db.world.props.shared.mesh.sha256==new_sha and host.db.world.enemies.shared.mesh.sha256==new_sha and host.db.history.size()==1,"both records updated in one commit")
	host.free()
	# Restore original bytes for subsequent tests.
	DirAccess.copy_absolute(SceneArt.path(scene_mesh.sha256),scene_file)

func _aim(g,id:String):
	var delta=Tactics.target_point(g.enemies[id])-g.camera.global_position
	g._heading=atan2(-delta.x,-delta.z)
	g._pitch=atan2(delta.y,Vector2(delta.x,delta.z).length())
	g._apply_look()

func _wait_ticks(n:int):
	for i in n: await physics_frame

func test_gameplay(scene_mesh:Dictionary):
	var w=Store.blank()
	w.modules={"combat":true,"inventory":true,"progression":false,"journal":false}
	w.spawn=[0,8]
	w.items.rifle={"name":"Rifle","kind":"weapon","value":20,"weapon":{"type":"pulse","magazine":20,"reserve":40,"range":30,"cooldown":0.06,"stun":0.2}}
	w.items.boltgun={"name":"Boltgun","kind":"weapon","value":12,"weapon":{"type":"bolt","magazine":8,"reserve":16,"range":30,"speed":24,"cooldown":0.06,"stun":0.2}}
	w.items.blade={"name":"Blade","kind":"weapon","value":10,"weapon":{"type":"blade","range":3.5,"cooldown":0.06}}
	w.items.token={"name":"Token","kind":"key"}
	w.enemies.walker={"name":"Walker","zone":"main","pos":[0,5.2],"hp":10,"damage":7,"range":12,"kind":"actor","drops":{"token":1}}
	w.enemies.priest={"name":"Priest","zone":"main","pos":[-3.5,2],"hp":45,"damage":5,"range":14,"scale":1.1,"yaw":90,"rig":{"body":"tall","style":"pilot","feet":true},"expression":{"mood":"angry","intensity":1.0},"tactics":{"style":"rush","speed":2.5,"reach":2.0}}
	w.enemies.construct={"name":"Construct","zone":"main","pos":[3.5,2],"hp":45,"damage":5,"range":14,"mesh":_assembly(),"finish":{"pattern":"copper","when":{"flag":"cursed","value":true,"finish":{"pattern":"basalt"}}},"tactics":{"style":"guard"}}
	w.enemies.idol={"name":"Idol","zone":"main","pos":[0,-1],"hp":20,"damage":5,"range":14,"mesh":scene_mesh,"tactics":{"style":"guard"}}
	w.enemies.old_drone={"name":"Old Drone","zone":"main","pos":[6,2],"hp":30,"damage":5,"range":14,"tactics":{"style":"guard"}}
	w.enemies.ghoul={"name":"Ghoul","zone":"main","pos":[-6,2],"hp":15,"damage":5,"range":14,"kind":"ghoul","color":"#445544"}
	var g=Game.new()
	root.add_child(g)
	g.boot(w)
	await _wait_ticks(4)
	check(g.enemies.size()==6,"all 6 enemy looks mounted in game")
	check(g.enemies.priest.has_meta("grove_rig") and g.enemies.priest.has_meta("hit_box"),"rigged enemy has rig and hit_box")
	check(g.enemies.construct.get_node_or_null("Solid")!=null and g.enemies.construct.has_meta("hit_box"),"assembly enemy mounted Solid mesh")
	check(g.enemies.idol.get_node_or_null("Scene")!=null and g.enemies.idol.has_meta("hit_box"),"scene enemy mounted Scene node")
	check(g.enemies.old_drone.get_node_or_null("Rotorcraft")!=null and not g.enemies.old_drone.has_meta("hit_box"),"drone kept Rotorcraft")
	# Conditional finish updates on enemy when flag toggles.
	check(g.enemies.construct.get_meta("grove_finish_spec",{}).get("pattern")=="copper","initial enemy finish applied")
	g.state.apply_effects({"flags":{"cursed":true}})
	g._update_header()
	check(g.enemies.construct.get_meta("grove_finish_spec",{}).get("pattern")=="basalt","conditional enemy finish updates on flag change")
	# Pursuing actor-body and rigged-tactics enemies walk toward player and attack.
	var walker_start_z:float=g.enemies.walker.position.z
	var priest_start:Vector3=g.enemies.priest.position
	var hp_before:int=g.state.data.hp
	await _wait_ticks(120)
	check(g.enemies.walker.position.z>walker_start_z+0.5,"actor-body enemy walks toward player")
	check(g.enemies.priest.position.distance_to(priest_start)>0.5,"rigged tactics enemy rushes player")
	check(g.state.data.hp<hp_before,"enemy attacks player")
	# Unarmed melee targets and defeats the walking actor-body enemy.
	_aim(g,"walker")
	g._target()
	check(g.target_table=="enemies" and g.target_id=="walker","target lock finds actor-body enemy")
	g.attack_id("walker")
	check(g.state.data.dead.has("walker") and not g.enemies.has("walker") and g.state.data.inventory.get("token")==1,"melee kills actor-body enemy and drops loot")
	# Equip tactical blade to hit nearby rushing rigged enemy, boltgun for assembly, pulse for the rest.
	g.state.apply_effects({"items":{"blade":1,"boltgun":1,"rifle":1}})
	g.open_panel("pack")
	g.use_item("blade")
	g.open_panel("")
	await _wait_ticks(2)
	_aim(g,"priest")
	g._target()
	g.attack_clock=0
	g.tactics.fire(g)
	check(g.state.data.enemy_hp.priest<int(w.enemies.priest.hp),"blade weapon hits rigged enemy")
	g.open_panel("pack")
	g.use_item("boltgun")
	g.open_panel("")
	await _wait_ticks(2)
	_aim(g,"construct")
	g.attack_clock=0
	g.tactics.fire(g)
	await _wait_ticks(30)
	check(g.state.data.enemy_hp.construct<int(w.enemies.construct.hp),"bolt projectile hits assembly enemy")
	g.open_panel("pack")
	g.use_item("rifle")
	g.open_panel("")
	await _wait_ticks(2)
	check(g.state.data.equipped.weapon=="rifle","equipped pulse rifle")
	for id in ["priest","construct","idol","ghoul"]:
		_aim(g,id)
		g.attack_clock=0
		g.tactics.fire(g)
		check(g.state.data.enemy_hp[id]<int(w.enemies[id].hp),"pulse rifle hits "+id)
		if g.enemies.has(id): check(g.enemies[id].get_meta("stun",0.0)>0,"stun applies to "+id)
		for _shot in 8:
			if not g.enemies.has(id): break
			g.attack_clock=0
			_aim(g,id)
			g.tactics.fire(g)
		check(g.state.data.dead.has(id) and not g.enemies.has(id),"pulse rifle kills "+id)
	# Drone still supports core critical region.
	_aim(g,"old_drone")
	g.attack_clock=0
	g.tactics.fire(g)
	check(g.tactics.counters.core>=1,"drone core crit still works")
	# Zero-length segment in hit_region never produces NaN.
	var dummy=Node3D.new()
	root.add_child(dummy)
	dummy.set_meta("hit_box",AABB(Vector3(-0.5,0,-0.5),Vector3(1,1,1)))
	var edge=Tactics.hit_region(dummy,Vector3(0.5,0.5,0.5),Vector3(0.5,0.5,0.5))
	check(not is_nan(edge.at),"zero-length hit_region does not return NaN")
	dummy.free()
	g.free()

func test_level_gaze():
	# Enemies stop about 1.84 m away. Looking straight ahead must still reach
	# every body, and looking down at its middle must keep working.
	var looks={"drone":{},"compact":{"rig":{"body":"compact"}},"tall":{"rig":{"body":"tall"}},"crate":{"kind":"crate"},"unknown":{"kind":"ghoul"},"small":{"kind":"crate","scale":0.5}}
	for look in looks:
		var w=Store.blank()
		w.modules={"combat":true,"inventory":false,"progression":false,"journal":false}
		w.spawn=[0,8]
		var foe={"name":"Foe","zone":"main","pos":[0,6.16],"hp":100,"damage":0,"range":12}
		foe.merge(looks[look])
		w.enemies.foe=foe
		var g=Game.new()
		root.add_child(g)
		g.boot(w)
		await _wait_ticks(4)
		for gaze in ["level","down"]:
			_aim(g,"foe")
			if gaze=="level":
				g._pitch=0.0
				g._apply_look()
			g.attack_clock=0
			var before:int=g.state.data.enemy_hp.get("foe",100)
			var press=InputEventKey.new()
			press.keycode=KEY_SPACE
			press.physical_keycode=KEY_SPACE
			press.pressed=true
			root.push_input(press)
			await _wait_ticks(3)
			check(g.state.data.enemy_hp.get("foe",100)<before,"Space hits %s enemy, %s gaze"%[look,gaze])
		g.free()

func test_stage_and_studio(scene_mesh:Dictionary,scene_file:String):
	var w=Store.blank()
	w.enemies.drone={"name":"Drone","zone":"main","pos":[-6,0]}
	w.enemies.priest={"name":"Priest","zone":"main","pos":[-2,0],"rig":{"body":"tall","style":"pilot","motion":{"clip":"wave"}},"expression":{"mood":"angry","intensity":0.9},"elevation":5}
	w.enemies.construct={"name":"Construct","zone":"main","pos":[2,0],"mesh":{"profile":"atelier","kind":"assembly","design":{"parts":_assembly().design.parts}}}
	w.enemies.idol={"name":"Idol","zone":"main","pos":[6,0],"mesh":scene_mesh}
	w.enemies.odd={"name":"Odd","zone":"main","pos":[0,-4],"kind":"ghoul","rig":"humanoid","finish":{"pattern":"slime"},"box_size":[-1,0,0]}
	var stage=Stage.new()
	stage.size=Vector2(640,360)
	root.add_child(stage)
	await process_frame
	stage.render(w,"main",{"table":"enemies","id":"priest"})
	stage.preview_clip="Walk"
	stage._process(0.05)
	check(stage.handles.size()==5,"Stage rendered all 5 enemy looks")
	check(is_equal_approx(stage.handles["enemies.priest"].node.position.y,0.0),"Stage keeps enemy on ground despite elevation field")
	check(stage.handles["enemies.construct"].node.get_node_or_null("Solid")!=null,"Stage shows assembly enemy")
	check(stage.handles["enemies.idol"].node.get_node_or_null("Scene")!=null,"Stage shows Godot scene enemy")
	stage.frame_selected()
	check(stage.ring.visible,"Stage shows selection ring on enemy")
	stage.reset_scene()
	stage.free()
	# Studio inspector, motion review and Godot scene attach on enemies.
	var path=folder+"/studio.json"
	Store.export_world(w,path)
	var studio=Studio.new()
	studio.db=Store.new(path)
	root.add_child(studio)
	studio.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	await process_frame
	for id in ["drone","priest","construct","idol","odd"]:
		studio._select("enemies",id)
		check(studio.focus=={"table":"enemies","id":id},"Studio selected enemy "+id)
	studio._select("enemies","priest")
	var details=studio.info.get_parsed_text()
	check("RIG" in details and "Use Godot scene on selection..." in details,"Studio shows rig details and scene attach on enemy")
	studio._follow("lineup")
	check(studio.lineup!=null,"Motion review opens for rigged enemy")
	if studio.lineup: studio.lineup.dismiss()
	studio._select("enemies","drone")
	studio._attach_scene(scene_file,"enemies","drone",studio.db.revision)
	check(not studio.pending.is_empty() and studio.pending.world.enemies.drone.mesh.profile=="scene","Studio attaches Godot scene to enemy")
	studio.queue_free()
	await process_frame

func test_zone_view(scene_mesh:Dictionary):
	var view={"root":Node3D.new(),"zone":"","base":{},"known":{}}
	var w=Store.blank()
	w.enemies.priest={"name":"Priest","zone":"main","pos":[0,0],"rig":{"body":"tall","style":"mechanic"},"yaw":45,"scale":1.2,"elevation":3}
	w.enemies.idol={"name":"Idol","zone":"main","pos":[4,0],"mesh":scene_mesh}
	ZoneView.build(view,w,"main",Art.new())
	var priest=view.known["enemies.priest"]
	check(is_equal_approx(priest.position.y,0.0),"ZoneView keeps enemy on ground")
	check(ZoneView._model(priest).has_meta("grove_rig"),"ZoneView builds rigged enemy")
	var idol=view.known["enemies.idol"]
	check(idol.find_child("Scene",true,false)!=null and idol.find_child("Body",true,false).owner==idol,"ZoneView owns Godot scene mesh on enemy")
	var at=Transform3D(Basis(),Vector3(1,0,1))
	var turned=Transform3D(Basis(Vector3.UP,deg_to_rad(90)).scaled(Vector3.ONE*1.5),at.origin)
	var placed=ZoneView.placement("enemies",{"pos":[1,1]},at,turned,0.0)
	check(placed.get("value")=={"yaw":90.0,"scale":1.5},"ZoneView allows enemy yaw and scale: "+str(placed))
	check(ZoneView.placement("enemies",{"pos":[1,1]},at,at.translated(Vector3(0,2,0)),0.0).has("error"),"ZoneView still refuses lifting an enemy")
	check(ZoneView.placement("actors",{"pos":[1,1]},at,turned,0.0).has("error"),"ZoneView still refuses turning an actor")
	# Changing enemy look rebuilds the model.
	var before_id=ZoneView._model(priest).get_instance_id()
	var next=w.duplicate(true)
	next.enemies.priest.erase("rig")
	ZoneView.build(view,next,"main",Art.new())
	check(ZoneView._model(priest).get_instance_id()!=before_id and ZoneView._model(priest).get_node_or_null("Rotorcraft")!=null,"ZoneView rebuilds enemy when look changes")
	view.root.free()

func test_prompt():
	var prompt=Model.prompt("Build a gothic horror RPG",Store.blank(),{},"general")
	for token in ['kind "actor"',"rig","expression","box_size","finish","mesh","custom parts","attached Godot scene","scale and yaw","drone"]:
		check(token in prompt,"prompt mentions "+token)
	var guide=preload("res://addons/grove/production.gd").build_guide()
	check("Enemies can use the same looks" in guide and "attached Godot scene" in guide,"build_guide lists enemy looks")

func test_pack_export(scene_mesh:Dictionary):
	var w=Store.blank()
	w.modules={"combat":true,"inventory":false,"progression":false,"journal":false}
	w.enemies.priest={"name":"Priest","zone":"main","pos":[-3,0],"rig":{"body":"tall","style":"pilot"}}
	w.enemies.construct={"name":"Construct","zone":"main","pos":[0,0],"mesh":_assembly()}
	w.enemies.idol={"name":"Idol","zone":"main","pos":[3,0],"mesh":scene_mesh}
	w.enemies.drone={"name":"Drone","zone":"main","pos":[6,0]}
	var pck=ProjectSettings.globalize_path(folder+"/enemies.pck")
	check(Pack.build(w,pck)=="","pack world with enemy looks")
	var probe=ProjectSettings.globalize_path(folder+"/probe.gd")
	var f=FileAccess.open(probe,FileAccess.WRITE)
	f.store_string("""extends SceneTree
func _init():
	call_deferred("_go")
func _go():
	var g=preload("res://runtime/game.gd").new()
	root.add_child(g)
	await process_frame
	await physics_frame
	var ok=g.enemies.size()==4 and g.enemies.priest.has_meta("grove_rig") and g.enemies.construct.get_node_or_null("Solid")!=null and g.enemies.idol.get_node_or_null("Scene")!=null and g.enemies.drone.get_node_or_null("Rotorcraft")!=null
	print("PACK_OK" if ok else "PACK_FAIL")
	g.free()
	quit(0 if ok else 1)
""")
	f.close()
	var log=[]
	var code=OS.execute(OS.get_executable_path(),["--headless","--no-header","--main-pack",pck,"--script",probe],log,true)
	check(code==0 and "PACK_OK" in log[0],"exported pack mounts all enemy looks: "+str(log))

func cleanup():
	for sha in pins: DirAccess.remove_absolute(SceneArt.path(sha))
	if not store_existed:
		DirAccess.remove_absolute(SceneArt.DIRECTORY+"/.gdignore")
		DirAccess.remove_absolute(SceneArt.DIRECTORY)
	for dir in [source,folder]:
		_remove(ProjectSettings.globalize_path(dir))

func _remove(dir:String):
	var d=DirAccess.open(dir)
	if d==null: return
	d.include_hidden=true
	for sub in d.get_directories(): _remove(dir.path_join(sub))
	for file in d.get_files(): DirAccess.remove_absolute(dir.path_join(file))
	DirAccess.remove_absolute(dir)
