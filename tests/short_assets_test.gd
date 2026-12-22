extends SceneTree
## Every editor reader of a mesh or motion accepts the short records the build
## guide describes, and none of them writes the defaults back to the project.
const Studio = preload("res://addons/grove/studio.gd")
const Store = preload("res://addons/grove/workspace.gd")
const Export = preload("res://addons/grove/asset_export.gd")
const Limits = preload("res://addons/grove/limits.gd")
const Geometry = preload("res://addons/grove/geometry.gd")
const ZoneView = preload("res://addons/grove/zone_view.gd")
const Playable = Store.Graph.Playable
const Forge = Store.Graph.Forge
const FOCUS = {"table":"props","id":"radio"}

# Script errors do not stop a headless test, so collect them.
class Errors extends Logger:
	var seen = []
	func _log_error(function:String,file:String,line:int,code:String,rationale:String,_editor:bool,type:int,_trace:Array[ScriptBacktrace]):
		if type==ERROR_TYPE_SCRIPT: seen.append("%s:%d %s %s"%[file,line,function,rationale if rationale else code])

var errors = Errors.new()
var folder = "user://short-assets-%d-%d"%[OS.get_process_id(),Time.get_ticks_usec()]
var desk
var checks = 0
var failures = 0

func _init(): run.call_deferred()

func check(ok:bool,label:String)->bool:
	checks+=1
	if not ok:
		failures+=1
		printerr("FAILED: ",label)
	return ok

func world()->Dictionary:
	var w = Store.blank()
	var parts = [{"name":"Post","shape":"rod","channel":"trim","start":[0,0,0],"end":[0,1,0],"radius":0.06}]
	var meshes = {"radio":{"profile":"atelier","kind":"radios"},"pot":{"profile":"urn"},
		"post":{"profile":"atelier","kind":"assembly","design":{"parts":parts}},
		"plant":{"profile":"atelier","kind":"plants","collection":"Echo"},
		"fern":{"profile":"atelier","kind":"plants","collection":"Echo"}}
	for id in meshes: w.props[id]={"name":id.capitalize(),"kind":"box","zone":"main","pos":[w.props.size()*3,0],"mesh":meshes[id]}
	w.props.pot.lod={"near":8.0,"far":24.0}
	w.actors.ada={"name":"Ada","zone":"main","pos":[0,4],"rig":{"body":"tall","motion":{"clip":"wave"}}}
	w.actors.ivo={"name":"Ivo","zone":"main","pos":[2,4],"rig":{"body":"compact"}}
	w.enemies.sentinel={"name":"Sentinel","zone":"main","pos":[-3,0],"mesh":{"profile":"atelier","kind":"radios"}}
	w.enemies.guard={"name":"Guard","zone":"main","pos":[-6,0],"rig":{"body":"tall","motion":{"clip":"wave"}}}
	w.dialogue.hello={"text":"Hello.","speaker":"ada","choices":[]}
	w.zones.main.triangle_limit=1000000
	return w

func run():
	OS.add_logger(errors)
	DirAccess.make_dir_absolute(folder)
	var path = folder+"/game.json"
	check(Store.export_world(world(),path)=="","Save the short records")
	desk = Studio.new()
	desk.db = Store.new(path)
	root.add_child(desk)
	desk.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for i in 4: await process_frame
	var authored = desk.db.world.duplicate(true)
	var sites = {
		"asset library":library,"surface view":surfaces,"part workshop":part_workshop,
		"assets and builds":production,"geometry budgets":geometry,"terrain and buildings":terrain_sites,
		"inspector panels":inspector_panels,"texture atlas":texture_atlas,"world rules":world_rules,
		"campaign tools":campaign_tools,"world facts":world_facts,"campaign audit":campaign_audit,
		"routes check":routes_check,"game systems":game_systems,"world partitions":world_partitions,
		"simulation preview":sim_preview,"floor inspector":floor_inspector,"actor routes":actor_routes,
		"game checks":game_checks_panel,"continuity board":continuity_panel,"recovery board":recovery_panel,
		"motion review":motion_review,"zone triangle limit":limits,"generated asset commands":asset_commands,
		"collection seed without slot":collection_seed,"part and material commands":part_commands,
		"rig commands":rig_commands,"GLB export":export_assets,"voice study":voice_study,
		"component preview":component_preview,"Godot zone view":zone_view,"detail specialist":detail
	}
	for site in sites:
		errors.seen.clear()
		check(await sites[site].call()==true,site+" handles short records")
		check(errors.seen.is_empty(),site+" runs without script errors: "+"; ".join(errors.seen))
		check(desk.db.world==authored and desk.db.history.is_empty(),site+" leaves the project as written")
	desk.free()
	for i in 4: await process_frame
	for file in DirAccess.get_files_at(folder): DirAccess.remove_absolute(folder+"/"+file)
	preload("res://tests/recovery_cleanup.gd").remove(path)
	DirAccess.remove_absolute(folder)
	OS.remove_logger(errors)
	print("Short assets · %d checks, %d failures"%[checks,failures])
	quit(int(failures>0))

func drawn()->Dictionary: return Playable.world(desk.db.world)

func triangles()->int:
	var total = 0
	for p in drawn().props.values(): total+=Forge.triangles(p.mesh)
	return total

func library()->bool:
	desk._asset_library("",0)
	var board = desk.atelier_board
	await process_frame
	var ok = not board.starters and board.rows.map(func(r):return r.id)==["fern","plant","post","radio"] and "Seed 0" in board.palette_label.text
	board.dismiss()
	await process_frame
	return ok

func surfaces()->bool:
	desk._asset_library("",0,{"surface":true,"target":"props.radio","collision":false})
	var board = desk.atelier_board
	await process_frame
	board.coat_text.text="Apply copper material to props.radio."
	board._try_coat()
	var ok = board.coat_trial.get("mesh",{}).get("surfaces",{}).get("all",{}).get("pattern")=="copper"
	board.dismiss()
	await process_frame
	return ok

func production()->bool:
	desk._production()
	return "5 custom meshes   /   %d triangles"%triangles() in desk.info.get_parsed_text()

func part_workshop()->bool:
	desk._asset_library("",0,{"target":"props.post"})
	var board = desk.atelier_board
	await process_frame
	var ok = board != null and board.visible
	board.dismiss()
	await process_frame
	return ok

func terrain_sites()->bool:
	desk._sites()
	var text = desk.info.get_parsed_text()
	return "MESH DETAIL" in text and "Pot" in text and "Switch at 8" in text and "24" in text

func inspector_panels()->bool:
	for pick in [["props","pot"],["props","radio"],["props","post"],["actors","ada"],["enemies","sentinel"],["enemies","guard"],["zones","main"]]:
		desk._select(pick[0],pick[1])
		if desk.info.get_parsed_text().is_empty(): return false
	return true

func texture_atlas()->bool:
	desk._textures()
	return "TEXTURE ATLAS" in desk.heading.text

func world_rules()->bool:
	desk._rules()
	return "WORLD RULES" in desk.heading.text

func campaign_tools()->bool:
	desk._campaign()
	return "CAMPAIGN" in desk.heading.text

func world_facts()->bool:
	desk._facts()
	return "WORLD FACTS" in desk.heading.text

func campaign_audit()->bool:
	desk._audit()
	return "CAMPAIGN AUDIT" in desk.heading.text

func routes_check()->bool:
	desk._test()
	return "ROUTES" in desk.heading.text

func game_systems()->bool:
	desk._modules()
	return "GAME SYSTEMS" in desk.heading.text

func world_partitions()->bool:
	desk._pages()
	var ok = "WORLD PARTITIONS" in desk.heading.text
	desk._inspect()
	return ok

func sim_preview()->bool:
	desk._simulate()
	return "SIMULATION" in desk.heading.text

func floor_inspector()->bool:
	desk._floors()
	var board = desk.level_board
	await process_frame
	var ok = board != null
	if board: board.dismiss()
	await process_frame
	return ok

func actor_routes()->bool:
	desk._travel()
	var board = desk.travel_board
	await process_frame
	var ok = board != null
	if board: board.dismiss()
	await process_frame
	return ok

func game_checks_panel()->bool:
	desk._game_checks()
	var board = desk.checks_board
	await process_frame
	var ok = board != null
	if board: board.dismiss()
	await process_frame
	return ok

func continuity_panel()->bool:
	desk._continuity("Review continuity.")
	var board = desk.continuity_board
	await process_frame
	var ok = board != null
	if board: board.dismiss()
	await process_frame
	return ok

func recovery_panel()->bool:
	desk._recovery()
	var board = desk.get_node_or_null("GroveRecovery")
	await process_frame
	var ok = board != null
	if board: board.dismiss()
	await process_frame
	return ok

func collection_seed()->bool:
	var seeded = edit("Set the seed of the Echo collection to 5.").get("world",{})
	return not seeded.is_empty() and seeded.props.fern.mesh.seed==5 and seeded.props.plant.mesh.seed==6

func geometry()->bool:
	desk._geometry()
	return "%d triangles"%Geometry.report(drawn()).total in desk.info.get_parsed_text() and "Radio" in desk.info.get_parsed_text()

func motion_review()->bool:
	desk._compare({"ids":["ada","ivo","enemies.guard"],"view":"Front"})
	var shown = desk.lineup
	for i in 4: await process_frame
	var ok = shown.models.size()==3 and shown.find_children("*","Label",true,false).any(func(l):return "Wave" in l.text)
	shown.dismiss()
	await process_frame
	return ok

func limits()->bool:
	var w = desk.db.world.duplicate(true)
	var cost = triangles()
	for id in w.actors: cost+=Geometry.triangles("actors",w.actors[id],w)
	for id in w.enemies: cost+=Geometry.triangles("enemies",w.enemies[id],w)
	w.zones.main.triangle_limit=cost
	var fits = Limits.full(w)==""
	w.zones.main.triangle_limit=cost-1
	return fits and "over by 1." in Limits.full(w)

func edit(text:String)->Dictionary:
	var plan = desk.English.plan(text,desk.db.world,FOCUS)
	return plan if plan.has("error") else Store.apply(desk.db.world,plan)

func asset_commands()->bool:
	var seeded = edit("Set the seed of props.radio to 5.").get("world",{})
	var painted = edit("Give props.radio the ember palette.").get("world",{})
	var family = edit("Give the Echo collection the dune palette.").get("world",{})
	var locked = edit("Lock the design of props.radio.")
	if not check(seeded and painted and family and locked.has("world"),"Asset commands apply"): return false
	var unlocked = Store.apply(locked.world,desk.English.plan("Unlock the design of props.radio.",locked.world,FOCUS))
	return seeded.props.radio.mesh.seed==5 and painted.props.radio.mesh=={"profile":"atelier","kind":"radios","palette":"ember"} \
		and family.props.plant.mesh.palette=="dune" and family.props.radio==desk.db.world.props.radio \
		and unlocked.get("world",{}).get("props",{}).get("radio",{}).get("mesh",{}).get("locked")==false

func part_commands()->bool:
	var copied = edit("Copy the design of props.post to props.radio.").get("world",{})
	var coated = edit("Apply copper material to the Echo collection.").get("world",{})
	return copied and copied.props.radio.mesh.design.parts==desk.db.world.props.post.mesh.design.parts \
		and coated and coated.props.plant.mesh.surfaces.all.pattern=="copper" and not coated.props.radio.mesh.has("surfaces")

func rig_commands()->bool:
	var faster = edit("Set Ada's motion speed to 150%.").get("world",{})
	var wider = edit("Set Ada's body width to 110%.").get("world",{})
	var copied = edit("Copy Ada's motion to Ivo.").get("world",{})
	return faster and faster.actors.ada.rig.motion=={"clip":"wave","speed":1.5} and wider and wider.actors.ada.rig.width==1.1 \
		and copied and copied.actors.ivo.rig.motion.source.body=="tall"

func export_assets()->bool:
	var w = desk.db.world
	var zip = folder+"/assets.zip"
	var request = Export.parse("Export all assets as GLB with all detail levels.",w)
	var result = Export.write(w,request,zip)
	if not check(result.get("instances")==4,"Export every short asset. "+str(result)): return false
	var reader = ZIPReader.new()
	reader.open(zip)
	var manifest = Store.parse(reader.read_file("manifest.json").get_string_from_utf8())
	reader.close()
	var finished = w.duplicate(true)
	finished.props.radio.finish={"pattern":"brick"}
	var tinted = w.duplicate(true)
	tinted.props.radio.color="not a color"
	return manifest.instances.all(func(row):return Export.Atelier.validate(row.record.mesh)=="") \
		and "finish" in Export.parse("Export all assets as GLB",finished).get("error","") \
		and "tint" in Export.parse("Export all assets as GLB",tinted).get("error","")

func voice_study()->bool:
	desk._performance({})
	var study = desk.performance
	for i in 4: await process_frame
	var ok = study.actor.get_meta("grove_rig").spec.motion==drawn().actors.ada.rig.motion
	study.dismiss()
	await process_frame
	return ok

func component_preview()->bool:
	desk.focus={"table":"props","id":"pot"}
	desk._components()
	var board = desk.component_board
	await process_frame
	var ok = board.target=="pot" and board.model.get_node("Solid").mesh.get_faces().size()==Forge.triangles(drawn().props.pot.mesh)*3
	board.dismiss()
	await process_frame
	return ok

func zone_view()->bool:
	var place = Node3D.new()
	root.add_child(place)
	var view = ZoneView.adopt(place,"main",0)
	ZoneView.build(view,desk.db.world,"main",desk.stage.art)
	var ok = is_same(view.base,desk.db.world) and view.known["props.radio"].find_child("Solid",true,false)!=null
	place.free()
	return ok

func detail()->bool:
	const Campaign = preload("res://addons/grove/campaign.gd")
	return Campaign.site_prop_role(desk.db.world.props.pot)=="detail" and Campaign.site_prop_role(desk.db.world.props.radio)==""
