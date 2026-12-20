extends SceneTree
## A sound installation authored from a blank sky. Walk both revisions through
## Game using real input, selection, physics and interaction after a disk round trip.
const Store = preload("res://addons/grove/workspace.gd")
const Brief = preload("res://addons/grove/brief.gd")
const English = preload("res://addons/grove/english.gd")
const Graph = preload("res://addons/grove/graph.gd")
const Game = preload("res://runtime/game.gd")
const DESIGN = """Disable combat, inventory, journal and progression.
Enable navigation.
Set clearance to 0.4 meters.
Start in Main at (0, 7).
Build a gallery named Soundhouse at (0, 0).
Resize Soundhouse to 12 by 8 meters.
Give Soundhouse front and back doors.
Add a partition across Soundhouse.
Set the doorway width of Soundhouse to 2.4 meters.
Add a teal fluted column named Tuner at (3, -1.6).
Set the mesh size of Tuner to (1, 1.6, 0.9).
Add an actor named Sela at (3, -2.5).
Rig Sela as a compact mechanic.
Attach a gold baton to Sela's left hand.
Have Sela wave with her left hand.
Have Sela reach for Tuner with the right hand at 1.2 meters.
Add a line named Resonance for Sela: "Listen for two notes in the same breath."
Add a choice "I hear them" to Resonance.
Add a goal named Duet: use Tuner then talk to Sela then use Soundhouse.
When Duet is complete set harmonized true."""
const REVISIONS = [
	["props","soundhouse","""Resize it to 14 by 10 meters.
Set the doorway width of it to 4 meters.
Set the building style of it to workshop.
Paint the trim of it blue."""],
	["actors","sela","""Rig it as a tall traveler.
Set their body width to 112%.
Set their leg length to 97%.
Give it simple detail."""],
	["props","tuner","""Set the profile of it to (0.45, 0), (1, 0.55), (0.85, 0.9), (0.4, 1).
Resize it to 2 by 1.8 by 0.98 meters.
Give it 48 sides.
Twist it by 135 degrees."""]
]

var checks := 0
var failures := 0
var game
var costs := []

func _init(): call_deferred("_run")

func check(ok:bool, label:String):
	checks += 1
	if not ok:
		failures += 1
		printerr("FAILED ",label)

func _author()->Array:
	var blank = Store.blank()
	var proposal = Brief.compile(DESIGN,blank)
	check(proposal.has("world"),proposal.get("error","Create installation"))
	if not proposal.has("world"): return []
	var first = proposal.world
	check(first==Store.apply(blank,English.plan(DESIGN,blank)).get("world"),"English and Brief agree")
	check(blank==Store.blank() and not true in first.modules.values(),"Blank project intact, all four gameplay modules off")
	var original = first.duplicate(true)
	var current = first
	for edit in REVISIONS:
		var selection = {"table":edit[0],"id":edit[1]}
		var candidate = Store.apply(current,English.plan(edit[2],current,selection))
		check(candidate.has("world"),candidate.get("error","Scoped revision "+edit[1]))
		if not candidate.has("world"): return []
		var corrected = candidate.world.duplicate(true)
		check(corrected[edit[0]][edit[1]]!=current[edit[0]][edit[1]],"Selection changed "+edit[1])
		corrected[edit[0]][edit[1]] = current[edit[0]][edit[1]]
		check(corrected==current,"All other records unchanged "+edit[1])
		current = candidate.world
	check(first==original,"Original proposal remains independent")
	check(current.props.soundhouse.building.style=="workshop" and current.props.tuner.mesh.profile=="custom","Rebuilt shell and original radial profile")
	var rig = current.actors.sela.rig
	check(rig.body=="tall" and rig.detail=="simple" and is_equal_approx(rig.width,1.12) and is_equal_approx(rig.leg_ratio,0.97),"Independent fit and mesh edits")
	for field in ["motion","accessory","reach"]:
		check(rig[field]==first.actors.sela.rig[field],"Preserve "+field)
	for edit in REVISIONS:
		var links = Graph.references(first,edit[0],edit[1])
		check(links and links==Graph.references(current,edit[0],edit[1]),"Incoming references preserved for "+edit[1])
		check(Store.apply(current,English.plan("Delete "+edit[1],current)).has("error"),"Reject dangling link to "+edit[1])
	return [first,current]

func _key(key:Key, down:bool):
	var event = InputEventKey.new()
	event.keycode = key
	event.physical_keycode = key
	event.pressed = down
	Input.parse_input_event(event)
	Input.flush_buffered_events()

func _walk_to(z:float):
	game._heading = 0.0
	game._pitch = 0.0
	_key(KEY_UP,true)
	for tick in 200:
		await physics_frame
		if game.player.position.z<z+0.18: break
	_key(KEY_UP,false)
	for tick in 10: await physics_frame
	var p = game.player.position
	check(game.player.is_on_floor() and absf(p.x)<0.01 and absf(p.z-z)<0.12,"Player reaches z=%s on foot, observed %s"%[z,p])

func _use(table:String, id:String, height:float):
	var delta = game.get(table)[id].global_position + Vector3.UP*height - game.camera.global_position
	game._heading = atan2(-delta.x,-delta.z)
	game._pitch = atan2(delta.y,Vector2(delta.x,delta.z).length())
	for tick in 2: await physics_frame
	check(game.target_table==table and game.target_id==id,"Camera picks "+id+" at interaction range, observed "+game.target_id)
	_key(KEY_E,true)
	_key(KEY_E,false)
	for tick in 2: await physics_frame

func _hit(a:Vector3,b:Vector3)->Dictionary:
	var ray = PhysicsRayQueryParameters3D.create(a,b)
	ray.exclude = [game.player.get_rid()]
	return game.get_world_3d().direct_space_state.intersect_ray(ray)

func _structure(revised:bool):
	var nav = game.sim.nav
	var entry = Vector2(0,7)
	var exit = Vector2(0,-7)
	var route = nav.route("main",entry,"main",exit)
	check(route.size()==1 and route[0].pos==exit and nav.clear("main",entry,exit),"Navigation crosses all three openings")
	check(not nav.clear("main",Vector2(3,7),Vector2(3,2)),"Unbroken front wall rejects an off-center route")
	check(nav.clear("main",Vector2(1.4,7),Vector2(1.4,2))==revised,"Wider door opens a new path")
	check(nav.clear("main",Vector2(1.9,-0.8),Vector2(1.9,-2.4))!=revised,"Wider instrument closes a previously clear path")
	var face = _hit(Vector3(3,0.5,7),Vector3(3,0.5,2))
	check(face and game.props.soundhouse.is_ancestor_of(face.collider) and absf(face.position.z-(5.12 if revised else 4.12))<0.001,"Front wall collider follows depth")
	check(_hit(Vector3(1.4,0.5,7),Vector3(1.4,0.5,2)).is_empty()==revised,"Door collision follows width")
	var aisle = _hit(Vector3(4,0.5,1),Vector3(4,0.5,-1))
	check(aisle and game.props.soundhouse.is_ancestor_of(aisle.collider),"Interior partition stays solid")
	var instrument = game.props.tuner
	var edge = _hit(Vector3(0,0.5,-1.6),Vector3(3,0.5,-1.6))
	var mesh = instrument.get_node("Solid").mesh
	var size = Vector3(2,1.8,0.98) if revised else Vector3(1,1.6,0.9)
	check(mesh.get_aabb().size.is_equal_approx(size) and edge and instrument.is_ancestor_of(edge.collider) and absf(edge.position.x-(3-size.x*0.5))<0.001,"Visible instrument and physical edge match")
	var person = _hit(Vector3(0,0.9,-2.5),Vector3(3,0.9,-2.5))
	check(person and game.actors.sela.is_ancestor_of(person.collider) and absf(person.position.x-2.6)<0.01,"Actor keeps the shared movement capsule")

func _triangles(model:Node3D)->int:
	var count := 0
	for node in model.find_children("*","MeshInstance3D",true,false):
		count += floori(node.mesh.get_faces().size()/3.0)
	return count

func _attachment(revised:bool):
	var actor = game.actors.sela
	var skeleton:Skeleton3D = actor.get_node("Skeleton3D")
	var socket = skeleton.get_node_or_null("Accessory")
	check(socket is BoneAttachment3D and socket.bone_name=="HandL" and socket.get_node("Item").mesh.get_faces().size()>0,"Baton is attached to the left hand")
	if not socket: return
	var start = socket.global_position
	var item = socket.get_node("Item")
	var grip_offset = item.transform
	var left_pose = skeleton.get_bone_global_rest(skeleton.find_bone("ArmL"))
	var right_pose = skeleton.get_bone_global_rest(skeleton.find_bone("ArmR"))
	var width = right_pose.origin.x-left_pose.origin.x
	var expected = 0.446*(1.94*0.94*1.12 if revised else 1.58*1.10)/1.80
	check(absf(width-expected)<0.0001,"Live shoulder span follows fitted width")
	var aligned = true
	var face_z = -2.09 if revised else -2.05
	var target = Vector3(3+expected*0.5,1.2,face_z)
	var travel := 0.0
	var offset := 0.0
	var contact := 0.0
	for tick in 150:
		await physics_frame
		var hand = skeleton.global_transform*skeleton.get_bone_global_pose(skeleton.find_bone("HandL"))
		var grip = skeleton.global_transform*skeleton.get_bone_global_pose(skeleton.find_bone("HandR"))
		var tip = grip*(Vector3.DOWN*0.143*actor.get_meta("grove_rig").legs)
		contact = maxf(contact,tip.distance_to(target))
		aligned = aligned and item.global_transform.is_equal_approx(hand*grip_offset)
		offset = maxf(offset,hand.origin.distance_to(socket.global_position))
		travel = maxf(travel,start.distance_to(socket.global_position))
	check(aligned,"Baton mesh follows the palm orientation for a whole gesture")
	check(travel>0.35,"Moving left hand carries baton, excursion %.3f m"%travel)
	check(offset<0.001,"Baton stays on its bone, maximum offset %.5f m"%offset)
	check(contact<0.001,"Free hand touches the Tuner collision box, maximum error %.5f m"%contact)

	var counts = [_triangles(actor),_triangles(game.props.tuner)]
	costs.append(counts)
	print("%s · actor %d triangles, instrument %d, wrist excursion %.4f m, socket error %.6f m, contact error %.6f m"%["Revised" if revised else "Original",counts[0],counts[1],travel,offset,contact])

func _play(w:Dictionary,revised:bool):
	var path = "user://soundhouse_%s_%s.json"%[OS.get_process_id(),Time.get_ticks_usec()]
	var issue = Store.export_world(w,path)
	check(issue.is_empty(),issue)
	if issue: return
	game = Game.new()
	game._world_path = path
	root.add_child(game)
	DirAccess.remove_absolute(path)
	for tick in 8: await physics_frame
	check(game._active and game.actors.has("sela") and game.props.has_all(["soundhouse","tuner"]),"Reload and mount all three authored records")
	if not game._active or not game.actors.has("sela") or not game.props.has_all(["soundhouse","tuner"]):
		game.free()
		return
	_structure(revised)
	await _attachment(revised)
	await _walk_to(-1.6)
	await _use("props","tuner",1.116 if revised else 0.992)
	check(game.state.data.goals.get("duet")==1,"Using Tuner advances the sequence")
	await _walk_to(-2.5)
	await _use("actors","sela",1.35)
	check(game.panel=="dialogue" and game.state.data.talk=="resonance" and game.state.data.goals.get("duet")==2,"Speaker and line still resolve")
	_key(KEY_1,true)
	_key(KEY_1,false)
	for tick in 2: await physics_frame
	check(game.panel=="","Close the authored choice")
	await _use("props","soundhouse",1.12)
	check(game.state.data.goals.get("duet")==3 and game.state.data.flags.get("harmonized")==true,"Activating the building completes the linked sequence")
	await _walk_to(-7)
	game.free()
	await physics_frame

func _run():
	var versions = _author()
	for i in versions.size(): await _play(versions[i],i==1)
	check(costs.size()==2 and costs[0][0]>costs[1][0] and costs[0][1]<costs[1][1],"Simplify the body while adding instrument detail")
	print("Soundhouse modeling trial · %d revisions, %d checks, %d failures"%[versions.size(),checks,failures])
	quit(int(failures>0))
