@tool
extends RefCounted
## One fixed-size page of independently repeatable texture layers. The caller
## owns slot selection and only overwrites slots after their users are gone.
## Perform allocation, updates and binding on the main thread.
const SURFACE = preload("res://runtime/texture_atlas.gdshader")
const LEGACY = preload("res://runtime/finish.gdshader")
const BACKUP = &"grove_atlas_originals"
var size:int
var capacity:int
var bytes:=0
var color:Texture2DArray
var data:Texture2DArray
var error:=""
var _written:=PackedByteArray()
var _dummy:=false
var _shadow:Dictionary={}

func _init(edge:int,slots:int):
	if edge not in [32,64,128,256] or slots<1 or slots>256:
		error="Choose a supported atlas size and layer count."
		return
	var blank=Image.create(edge,edge,true,Image.FORMAT_RGBA8)
	var layers:Array[Image]=[]
	layers.resize(slots)
	layers.fill(blank)
	color=Texture2DArray.new()
	data=Texture2DArray.new()
	if color.create_from_images(layers)!=OK or data.create_from_images(layers)!=OK:
		color=null
		data=null
		error="Godot could not allocate a layered atlas."
		return
	size=edge
	capacity=slots
	bytes=2*blank.get_data_size()*slots
	_written.resize(slots)
	_dummy=DisplayServer.get_name()=="headless" and RenderingServer.get_video_adapter_name().is_empty()

func _valid(slot:int)->bool:
	return slot>=0 and slot<capacity and _written[slot]!=0

func write(slot:int,tile:Dictionary)->String:
	if error: return error
	if slot<0 or slot>=capacity: return "Layer outside this atlas."
	# Reject malformed pairs before updating either GPU texture.
	for channel in ["color","data"]:
		var im=tile.get(channel)
		if not im is Image or im.is_empty() or im.get_format()!=Image.FORMAT_RGBA8 or \
				im.get_width()!=size or im.get_height()!=size or not im.has_mipmaps() or \
				im.get_data_size()*2*capacity!=bytes:
			return "Invalid atlas "+channel+" layer."
	color.update_layer(tile.color,slot)
	data.update_layer(tile.data,slot)
	# The headless server accepts uploads but does not store the texels.
	# Retain that layer on CPU only under the dummy rendering driver.
	if _dummy: _shadow[slot]={"color":tile.color.duplicate(),"data":tile.data.duplicate()}
	_written[slot]=1
	return ""

## Diagnostic readback is never part of the streaming loop. In Godot 4.8
## GL compatibility, get_layer_data regenerates lower mips from the base.
## Check custom mips on the GPU with textureLod, not this CPU readback.
func read(slot:int)->Dictionary:
	if not _valid(slot): return {}
	if _dummy:
		return {"color":_shadow[slot].color.duplicate(),"data":_shadow[slot].data.duplicate()}
	return {"color":color.get_layer_data(slot),"data":data.get_layer_data(slot)}

static func _targets(model:Node3D)->Array:
	var targets=model.find_children("*","MeshInstance3D",true,false)
	if model is MeshInstance3D: targets.append(model)
	return targets

func bind(model:Node3D,spec:Dictionary,slot:int)->ShaderMaterial:
	if not _valid(slot) or not is_instance_valid(model): return null
	var mat=ShaderMaterial.new()
	mat.shader=SURFACE
	mat.set_shader_parameter("color_bank",color)
	mat.set_shader_parameter("data_bank",data)
	mat.set_shader_parameter("layer",slot)
	mat.set_shader_parameter("tiles",float(spec.get("tiles",1.0)))
	mat.set_shader_parameter("rotation",deg_to_rad(float(spec.get("rotation",0))))
	mat.set_shader_parameter("triplanar",spec.get("mapping","uv")=="triplanar")
	mat.set_shader_parameter("relief",float(spec.get("relief",1.0)))
	for target in _targets(model):
		if target.mesh==null or target.get_meta("skip_finish",false) or target.material_override!=null: continue
		var originals:Dictionary=target.get_meta(BACKUP,{})
		for i in target.mesh.get_surface_count():
			var old=target.get_active_material(i)
			if old is BaseMaterial3D and (old.shading_mode==BaseMaterial3D.SHADING_MODE_UNSHADED or old.transparency!=BaseMaterial3D.TRANSPARENCY_DISABLED):
				continue
			if old is ShaderMaterial and old.shader!=SURFACE and old.shader!=LEGACY: continue
			if old is ShaderMaterial and old.shader==LEGACY:
				# A legacy finish must not pin a second set of live textures.
				originals[i]=null
			elif not (old is ShaderMaterial and old.shader==SURFACE):
				originals[i]=target.get_surface_override_material(i)
			target.set_surface_override_material(i,mat)
		if originals: target.set_meta(BACKUP,originals)
	model.set_meta("grove_finish_spec",spec.duplicate(true))
	model.set_meta("grove_atlas_slot",slot)
	return mat

static func unbind(model:Node3D)->void:
	if not is_instance_valid(model) or not model.has_meta("grove_atlas_slot"): return
	for target in _targets(model):
		if not target.has_meta(BACKUP): continue
		var originals:Dictionary=target.get_meta(BACKUP)
		target.remove_meta(BACKUP)
		if target.mesh==null: continue
		for i in originals:
			if i>=target.mesh.get_surface_count(): continue
			var current=target.get_surface_override_material(i)
			if current is ShaderMaterial and current.shader==SURFACE:
				target.set_surface_override_material(i,originals[i])
	model.remove_meta("grove_atlas_slot")
	model.remove_meta("grove_finish_spec")
