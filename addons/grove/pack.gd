@tool
extends RefCounted
## Build an allowlisted data pack, playable using the stock Godot binary.
## Do not ship authoring prompts, model configuration, editor tools or history.
const Parts = preload("res://runtime/partitions.gd")
const Store = preload("res://addons/grove/workspace.gd")
const Bake = preload("res://addons/grove/bake.gd")
const TextureBake=preload("res://addons/grove/texture_bake.gd")
const SceneArt=preload("res://runtime/scene_art.gd")
const CONTENT = ["runtime/playable.gd","runtime/playable_ignored.gd","runtime/altitude.gd","runtime/floor_routes.gd","runtime/floor_clearance.gd","runtime/levels.gd","runtime/landings.gd","runtime/component_shader.gd","runtime/component_formula.gd","runtime/components.gd","runtime/script_parse.gd","runtime/script_scan.gd","runtime/script_build.gd","runtime/script_run.gd","runtime/script_helpers.gd","runtime/script_game.gd","runtime/script_objects.gd","runtime/object_scene.gd","runtime/partitions.gd","runtime/page_cache.gd","main.tscn", "addons/grove/graph.gd", "runtime/game.gd", "runtime/hud.gd",
	"runtime/texture_stream.gd", "runtime/texture_tile.gd", "runtime/texture_jobs.gd", "runtime/texture_atlas.gd", "runtime/texture_atlas.gdshader",
	"runtime/terrain.gd", "runtime/terrain.gdshader", "runtime/architecture.gd", "runtime/lod.gd",
	"runtime/art.gd", "runtime/art_sky.gdshader", "runtime/art_soil.gdshader",
	"runtime/state.gd", "runtime/effects.gd", "runtime/goals.gd", "runtime/deadlines.gd", "runtime/exchange.gd", "runtime/residents.gd", "runtime/diplomacy.gd", "runtime/migration.gd", "runtime/modules.gd",
	"runtime/settings.gd", "runtime/navigation.gd", "runtime/simulation.gd", "runtime/stream.gd",
	"runtime/coating.gd","runtime/fitted.gd","runtime/assembly.gd","runtime/atelier.gd","runtime/atelier_radios.gd","runtime/atelier_plants.gd","runtime/atelier_cabinets.gd",
	"runtime/forge.gd", "runtime/scene_art.gd", "runtime/finish.gd", "runtime/finish.gdshader", "runtime/texture_settings.gd", "runtime/rig.gd", "runtime/face.gd", "runtime/transition_support.gd", "runtime/phonemes.gd", "runtime/expressions.gd", "runtime/retarget.gd", "runtime/speech.gd",
	"runtime/builds.gd", "runtime/tactics.gd", "runtime/locales.gd", "runtime/saves.gd", "runtime/lore.gd"]

static func build(world:Dictionary, output:String) -> String:
	if output.get_extension().to_lower() != "pck":
		return "Use a .pck filename."
	var check = Store.verify(world)
	if check.has("error"): return check.error
	var data = world.duplicate(true)
	data.erase("lore")
	data.erase("memory")
	for defn in data.get("components",{}).values():defn.erase("tests")
	data.theme.erase("notes")
	data.theme.erase("voice")
	var compiled=Store.bundle(data)
	if compiled.has("error"): return compiled.error
	var name = data.title
	var config = FileAccess.get_file_as_string("res://project.godot")
	if config == "": return "Missing project settings."
	# Generate minimal runtime settings. No editor plugins or third-party data.
	config = "config_version=5\n\n[application]\nconfig/name="+var_to_str(name)+"\n" + \
		"config/use_custom_user_dir=true\nconfig/custom_user_dir_name=\"GroveGames/"+name.sha256_text().left(16)+"\"\n" + \
		"run/main_scene=\"res://main.tscn\"\n\n[display]\nwindow/size/viewport_width=1440\n"+ \
		"window/size/viewport_height=900\nwindow/size/window_width_override=1280\nwindow/size/window_height_override=800\n" + \
		"window/stretch/mode=\"canvas_items\"\nwindow/stretch/aspect=\"expand\"\n\n[rendering]\n" + \
		"renderer/rendering_method=\"gl_compatibility\"\nrenderer/rendering_method.mobile=\"gl_compatibility\"\nanti_aliasing/quality/msaa_3d=1\n"
	var final_path = ProjectSettings.globalize_path(output)
	var tmp = final_path+".grove-tmp"
	var pack = PCKPacker.new()
	if pack.pck_start(tmp) != OK: return "Could not open the export location."
	var problem=_write(pack,world,config,compiled)
	pack=null
	if problem:
		if FileAccess.file_exists(tmp): DirAccess.remove_absolute(tmp)
		return problem
	if DirAccess.rename_absolute(tmp,final_path)!=OK:
		DirAccess.remove_absolute(tmp)
		return "Unable to finalize .pck file."
	return ""

static func _write(pack:PCKPacker,world:Dictionary,config:String,compiled:Dictionary) -> String:
	# The desktop release player reads the global class map at startup.
	# Grove's shipped scripts use explicit preloads, never the editor's class map.
	if pack.add_file_from_buffer("res://.godot/global_script_class_cache.cfg","list=Array[Dictionary]([])\n".to_utf8_buffer())!=OK:
		return "Could not create the runtime class list."
	for notice in ["LICENSE","THIRD_PARTY_NOTICES.txt"]:
		if pack.add_file("res://"+notice,"res://"+notice)!=OK:
			return "Missing distribution notice "+notice
	if pack.add_file_from_buffer("res://project.godot",config.to_utf8_buffer())!=OK or \
		pack.add_file_from_buffer(Store.WORLD,compiled.raw.to_utf8_buffer())!=OK:
		return "Could not pack world settings."
	# Pack only the stripped snapshot's own pages. A source directory can
	# contain retired revisions, author notes, backups and unrelated files.
	for digest in compiled.blobs:
		if pack.add_file_from_buffer(Parts.blob_path(Store.WORLD,digest),compiled.blobs[digest])!=OK:
			return "Could not pack a world page."
	var problem=Bake.add_to_pack(world,pack)
	if problem: return problem
	problem=TextureBake.add_to_pack(world,pack)
	if problem: return problem
	problem=_add_scenes(world,pack)
	if problem: return problem
	for filename in CONTENT:
		if pack.add_file("res://"+filename,"res://"+filename)!=OK:
			return "Missing runtime file "+filename
	if pack.flush()!=OK: return "Pack write failed. Is there free space?"
	return ""

# Ship each pinned Godot scene the world uses, after the same check the
# game runs before it loads one.
static func _add_scenes(world:Dictionary,pack:PCKPacker)->String:
	var done={}
	for ref in SceneArt.references(world):
		var mesh=ref.mesh
		if preload("res://runtime/forge.gd").validate(mesh) or done.has(mesh.sha256): continue
		var art=SceneArt.instance(mesh)
		if art.has("error"): return "%s.%s: %s"%[ref.table,ref.id,art.error]
		art.node.free()
		var file=SceneArt.path(mesh.sha256)
		if pack.add_file(file,file)!=OK: return "Could not pack the Godot scene on %s.%s."%[ref.table,ref.id]
		done[mesh.sha256]=true
	return ""
