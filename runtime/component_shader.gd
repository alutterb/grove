@tool
extends RefCounted
## A component derives a complete spatial shader from numeric formulas.
## Only build() consumes project data. mount() receives its generated source.
const Formula=preload("res://runtime/component_formula.gd")
const DEFAULTS={
	"red":"1.0","green":"1.0","blue":"1.0",
	"glow":"0.0","lift":"0.0","roughness":"0.65","metallic":"0.0"
}
const BUILTINS={
	"u":"UV.x","v":"UV.y","time":"TIME",
	"x":"grove_xyz.x","y":"grove_xyz.y","z":"grove_xyz.z"
}
const MAX_INPUTS=64
const CACHE_LIMIT=64
const KEY=&"grove_component_material"
const SLOT_HEADER="// Grove inputs "
const LIFT="VERTEX.y +="
static var _cache:Dictionary={}

static func build(defn:Dictionary)->Dictionary:
	var look=defn.get("look",{})
	if not look is Dictionary:return {"error":"The component look must be a set of shader channels."}
	if look.is_empty():return {"source":""}
	for channel in look:
		if not DEFAULTS.has(channel):return {"error":"Unknown shader channel. Choose red, green, blue, glow, lift, roughness or metallic."}
		if not look[channel] is String:return {"error":"Write the shader formula for "+channel+" as text."}

	# Only numbered uniforms enter the shader grammar. The comment maps those
	# slots back to names, so a packed game can bind a freshly rebuilt shader.
	var fields=[]
	var valid=RegEx.create_from_string("^[a-z][a-z0-9_]{0,47}\\z")
	for group in ["params","state"]:
		var entries=defn.get(group,{})
		if not entries is Dictionary or fields.size()+entries.size()>MAX_INPUTS:
			return {"error":"Use at most 64 parameter and state inputs for a component shader."}
		for key in entries:
			if not (key is String or key is StringName) or not valid.search(str(key)):
				return {"error":"A shader input must be a valid component ID."}
			if BUILTINS.has(key) or key in fields:
				return {"error":"Duplicate or reserved shader input "+str(key)+"."}
			fields.append(str(key))
	fields.sort()
	var symbols=BUILTINS.duplicate()
	var names=PackedStringArray()
	for i in fields.size():
		symbols[fields[i]]="grove_slot_"+str(i)
		names.append(fields[i].to_utf8_buffer().hex_encode())
	var code=DEFAULTS.duplicate()
	var used={}
	for channel in look:
		var compiled=Formula.compile_formula(look[channel],symbols,true)
		if compiled.has("error"):return {"error":"Shader "+channel+". "+compiled.error}
		code[channel]=compiled.code
		for key in compiled.used:used[key]=true
	var source="shader_type spatial;\n"+SLOT_HEADER+",".join(names)+"\n"
	for i in fields.size():
		if used.has(fields[i]):source+="uniform float grove_slot_%d;\n"%i
	source+="varying vec3 grove_local;\n\n"+Formula.helpers(true)+"\n"
	source+="""float grove_finite(float value) {
	return (isnan(value) || isinf(value)) ? 0.0 : value;
}

void vertex() {
	vec3 grove_xyz = VERTEX;
	grove_local = grove_xyz;
"""
	if look.has("lift"):
		source+="\tVERTEX.y += clamp(grove_finite(%s), -2.0, 2.0);\n"%code.lift
	source+="""}

void fragment() {
	vec3 grove_xyz = grove_local;
	ALBEDO = clamp(vec3(grove_finite(%s), grove_finite(%s), grove_finite(%s)), vec3(0.0), vec3(1.0));
	ROUGHNESS = clamp(grove_finite(%s), 0.0, 1.0);
	METALLIC = clamp(grove_finite(%s), 0.0, 1.0);
	EMISSION = ALBEDO * clamp(grove_finite(%s), 0.0, 8.0);
}
"""%[code.red,code.green,code.blue,code.roughness,code.metallic,code.glow]
	return {"source":source}

# The cache holds weak references only. A material's lifetime follows the
# instance. Recently mounted copies share the program but never its values.
static func _program(source:String)->Dictionary:
	var key=source.sha256_text()
	if _cache.has(key):
		var prev=_cache[key]
		var existing=prev.shader.get_ref()
		_cache.erase(key)
		if existing and existing.code==source:
			_cache[key]=prev
			return {"shader":existing,"slots":prev.slots}
	var shader=Shader.new()
	shader.code=source
	var fields=source.get_slice("\n",1).trim_prefix(SLOT_HEADER).split(",",false)
	var slots={}
	for i in fields.size():
		var slot="grove_slot_"+str(i)
		if source.contains("uniform float "+slot+";"):
			slots[fields[i].hex_decode().get_string_from_utf8()]=StringName(slot)
	if _cache.size()>=CACHE_LIMIT:_cache.erase(_cache.keys().front())
	_cache[key]={"shader":weakref(shader),"slots":slots}
	return {"shader":shader,"slots":slots}

static func _opaque(part:MeshInstance3D)->bool:
	if part.mesh==null or part.get_meta("skip_finish",false):return false
	# The contact shadow under a kit prop is a transparent plane. Since this
	# shader replaces an entire mesh, skip any mesh that needs transparency.
	for i in part.mesh.get_surface_count():
		var material=part.get_active_material(i)
		if material is BaseMaterial3D and material.transparency!=BaseMaterial3D.TRANSPARENCY_DISABLED:
			return false
	return true

static func mount(model:Node3D,source:String,values:Dictionary)->void:
	clear(model)
	if source.is_empty():return
	var parts=model.find_children("*","MeshInstance3D",true,false)
	if model is MeshInstance3D:parts.append(model)
	var program=_program(source)
	var mat=ShaderMaterial.new()
	mat.shader=program.shader
	var targets=[]
	var lift=source.contains(LIFT)
	for part in parts:
		if not _opaque(part):continue
		var margin=part.extra_cull_margin
		var expanded=maxf(margin,2.0) if lift else margin
		targets.append([weakref(part),part.material_override,margin,expanded])
		part.material_override=mat
		if margin!=expanded:part.extra_cull_margin=expanded
	model.set_meta(KEY,{"material":mat,"slots":program.slots,"targets":targets,"last":{}})
	update(model,values)

static func update(model:Node3D,values:Dictionary)->void:
	if not model.has_meta(KEY):return
	var record:Dictionary=model.get_meta(KEY)
	for field in record.slots:
		if not values.has(field):continue
		var raw=values[field]
		var value=0.0
		if (raw is float or raw is int) and is_finite(raw):value=clampf(float(raw),-1.0e30,1.0e30)
		if record.last.get(field)==value:continue
		record.material.set_shader_parameter(record.slots[field],value)
		record.last[field]=value

static func clear(model:Node3D)->void:
	if not model.has_meta(KEY):return
	var record:Dictionary=model.get_meta(KEY)
	for entry in record.targets:
		var part=entry[0].get_ref()
		if not part:continue
		if part.material_override==record.material:part.material_override=entry[1]
		if entry[2]!=entry[3] and part.extra_cull_margin==entry[3]:
			part.extra_cull_margin=entry[2]
	model.remove_meta(KEY)

