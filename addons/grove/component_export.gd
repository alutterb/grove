@tool
extends RefCounted
## Export one portable Godot source folder per definition. The script has no
## dependency on the Grove project or any service. No user text is executed.
const Components=preload("res://runtime/components.gd")
const Graph=preload("res://addons/grove/graph.gd")

static func files(id:String,defn:Dictionary)->Dictionary:
	if not Graph.is_id(id):return {"error":"Choose a component ID."}
	var built=Components.compile_component(defn)
	if built.has("error"):return built
	var tests=Components.test_component(defn,built)
	if not tests.passed:return {"error":tests.error}
	var proposal=defn.duplicate(true)
	proposal.id=id
	var payload={id+".json":JSON.stringify(proposal,"  ",true,true)+"\n"}
	var code=built.source.trim_prefix("@tool\n").replace("extends RefCounted","extends Node")
	# Defaults are finite numbers with checked identifiers. Use JSON for the
	# external exchange data, var_to_str for native Godot numeric literals.
	code+="\n\nvar parameters: Dictionary = "+var_to_str(defn.get("params",{}))+"\n"
	code+="var values: Dictionary = "+var_to_str(defn.get("state",{}))+"\n"
	code+="const INPUT_FLAGS = "+var_to_str(built.flags)+"\n"
	var keys=defn.get("params",{}).keys()+defn.get("state",{}).keys()
	keys.sort()
	var slots={}
	for i in keys.size():
		if built.shader.contains("uniform float grove_slot_%d;"%i):slots[keys[i]]="grove_slot_%d"%i
	code+="const UNIFORMS = "+var_to_str(slots)+"\n"+DRIVER
	var script=GDScript.new()
	script.source_code=code
	if script.reload()!=OK:return {"error":"Could not compile native component "+id+"."}
	payload[id+".gd"]=code
	if built.shader:payload[id+".gdshader"]=built.shader
	return {"files":payload,"checks":tests.checks}

const DRIVER="""
# Attach to a Node. Set player_xz and distance before activate() or advance().
# Flags can share one dictionary across multiple nodes. No automatic clock.
var flags := {}
var player_xz := Vector2.ZERO
var distance := 0.0
var speed := 1.0
var hp := 100
var uses := 0
var time := 0.0
var material: ShaderMaterial

func activate() -> Dictionary:
	return _run(true, 0.0)

func advance(dt: float) -> Dictionary:
	if not is_finite(dt) or dt < 0.0 or dt > 10.0:
		return {"error":"Use a finite step in seconds, up to ten."}
	return _run(false, dt)

func update_material() -> void:
	if material:
		for key in UNIFORMS:
			material.set_shader_parameter(UNIFORMS[key], float(values.get(key,parameters.get(key,0.0))))

func _run(used: bool, dt: float) -> Dictionary:
	var env = {"x":player_xz.x,"z":player_xz.y,"dt":dt,"distance":distance,
		"hp":hp,"speed":speed,"time":time,"uses":uses}
	env.merge(parameters)
	env.merge(values)
	for f in INPUT_FLAGS:
		env["flag_"+f] = 1.0 if flags.get(f,false) else 0.0
	var changes = on_use(env) if used else on_tick(env)
	for key in changes:
		if not is_finite(changes[key]) or absf(changes[key]) > 1.0e9:
			return {"error":"Result out of range."}
	for key in changes:
		var n = float(changes[key])
		if key == "speed": speed = clampf(n,0.1,5.0)
		elif key == "heal": hp = clampi(hp+roundi(n),1,100)
		elif key.begins_with("flag_"): flags[key.substr(5)] = n != 0.0
		else: values[key] = n
	if used: uses = mini(1000000000,uses+1)
	else: time = minf(1.0e9,time+dt)
	update_material()
	return changes
"""

static func archive(w:Dictionary,path:String)->Dictionary:
	if path.get_extension().to_lower()!="zip":return {"error":"Choose a new .zip archive."}
	if FileAccess.file_exists(path):return {"error":"Choose a new name to keep the previous export."}
	if not w.get("components"):return {"error":"Create a component before exporting."}
	var issue=Components.validate(w)
	if issue:return {"error":issue}
	var entries={"README.md":README}
	var checks=0
	for id in w.components:
		var content=files(id,w.components[id])
		if content.has("error"):return content
		checks+=content.checks
		for name in content.files:entries[id+"/"+name]=content.files[name]
	var tmp=path+"."+str(OS.get_process_id())+"."+str(Time.get_ticks_usec())+".tmp"
	var store=ZIPPacker.new()
	if store.open(tmp)!=OK:return {"error":"Cannot open export destination."}
	for name in entries:
		if store.start_file(name)!=OK or store.write_file(entries[name].to_utf8_buffer())!=OK or store.close_file()!=OK:
			issue="Could not write "+name+"."
			break
	if store.close()!=OK:issue="Cannot finish source archive."
	if not issue and not FileAccess.file_exists(path) and DirAccess.rename_absolute(ProjectSettings.globalize_path(tmp),ProjectSettings.globalize_path(path))==OK:
		return {"path":path,"files":entries.keys(),"checks":checks}
	DirAccess.remove_absolute(ProjectSettings.globalize_path(tmp))
	return {"error":issue if issue else "Cannot finalize export."}

const README="""# Grove components for Godot 4.8

Each folder contains an independent Node script, a definition for import into Grove and a spatial shader when the definition has a look. These are reusable defaults. Per-object parameter overrides belong to your scene.

1. Attach the .gd script to a Node. Set its parameters and supply your own position in player_xz and the distance from the player to the object in distance.
2. For a visible effect, create a unique ShaderMaterial using the .gdshader, apply it to the desired mesh and assign it to the node’s material. Call update_material() once.
3. Call activate() for an interaction and advance(0.05) every 50 ms during play. To connect objects, assign the same dictionary to their flags. Both callbacks return evaluated changes or an error. Read values, speed and hp as needed. Your application owns movement, persistence and timing.
4. To reuse a definition in Grove, open the Component lab on an unbound prop and use the JSON reply workflow. Choose an unused component ID. English can also attach a definition already present in your project.

A vertex animation affects the visible surface only. Give each copy its own material if independent colors are needed.
"""
