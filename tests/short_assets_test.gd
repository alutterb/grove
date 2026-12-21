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
		"plant":{"profile":"atelier","kind":"plants","collection":"Echo"}}
	for id in meshes: w.props[id]={"name":id.capitalize(),"kind":"box","zone":"main","pos":[w.props.size()*3,0],"mesh":meshes[id]}
	w.actors.ada={"name":"Ada","zone":"main","pos":[0,4],"rig":{"body":"tall","motion":{"clip":"wave"}}}
	w.actors.ivo={"name":"Ivo","zone":"main","pos":[2,4],"rig":{"body":"compact"}}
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
		"asset library":library,"surface view":surfaces,"assets and builds":production,"geometry budgets":geometry,
		"motion review":motion_review,"zone triangle limit":limits,"generated asset commands":asset_commands,
		"part and material commands":part_commands,"rig commands":rig_commands,"GLB export":export_assets,
		"voice study":voice_study,"component preview":component_preview,"Godot zone view":zone_view,"detail specialist":detail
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
	var ok = not board.starters and board.rows.map(func(r):return r.id)==["plant","post","radio"] and "Seed 0" in board.palette_label.text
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
	return "4 custom meshes   /   %d triangles"%triangles() in desk.info.get_parsed_text()

func geometry()->bool:
	desk._geometry()
	return "%d triangles"%Geometry.report(drawn()).total in desk.info.get_parsed_text() and "Radio" in desk.info.get_parsed_text()

func motion_review()->bool:
	desk._compare({"ids":["ada","ivo"],"view":"Front"})
	var shown = desk.lineup
	for i in 4: await process_frame
	var ok = shown.models.size()==2 and shown.find_children("*","Label",true,false).any(func(l):return "Wave" in l.text)
	shown.dismiss()
	await process_frame
	return ok

func limits()->bool:
	var w = desk.db.world.duplicate(true)
	var cost = triangles()
	for id in w.actors: cost+=Geometry.triangles("actors",w.actors[id],w)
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
	if not check(result.get("instances")==3,"Export every short asset. "+str(result)): return false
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
