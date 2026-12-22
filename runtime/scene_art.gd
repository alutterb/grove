@tool
extends RefCounted
## A prop or enemy's visual asset made in Godot's editor. Grove keeps placement,
## collision and gameplay. Godot owns the meshes and materials.
## The game loads only a pinned copy named by its SHA-256. Every copy is
## checked before Godot parses it, because loading a scene runs the static
## initializer of any script the scene refers to.
const TABLES=["props","enemies"]
const DIRECTORY="res://world/assets"
const MAX_BYTES=8*1024*1024
const NODES=["Node3D","MeshInstance3D"]
const RESOURCES=["StandardMaterial3D","ORMMaterial3D","ArrayMesh","BoxMesh","CapsuleMesh","CylinderMesh","PlaneMesh","PrismMesh","QuadMesh","SphereMesh","TorusMesh","Image","ImageTexture"]
const LOCAL="Keep the scene self-contained. It refers to another file or object. In Godot, make each resource local to the scene."

# Keep the table as part of the address. An enemy and a prop can share an ID.
static func references(world:Dictionary)->Array:
	var result=[]
	for table in TABLES:
		for id in world.get(table,{}):
			var record=world[table][id]
			var mesh=record.get("mesh") if record is Dictionary else null
			if mesh is Dictionary and mesh.get("profile")=="scene":
				result.append({"table":table,"id":id,"mesh":mesh})
	return result

static func path(sha:String)->String:
	return DIRECTORY.path_join(sha+".tscn")

static func _hex(v:Variant)->bool:
	return v is String and v.length()==64 and RegEx.create_from_string("^[0-9a-f]{64}$").search(v)!=null

# Reject unsafe paths even in an unfinished scene reference.
static func path_issue(spec:Dictionary)->String:
	if spec.has("sha256") and not _hex(spec.sha256): return "Invalid scene digest."
	if not spec.has("source"): return ""
	var source=spec.source
	if not source is String or not source.begins_with("res://") or source.get_extension()!="tscn" or ".." in source.split("/") or source.simplify_path()!=source or source.begins_with(DIRECTORY+"/"):
		return "Choose a .tscn scene inside this project."
	return ""

static func validate(spec:Dictionary)->String:
	var issue=path_issue(spec)
	if issue: return issue
	if not spec.has_all(["source","sha256"]): return "Incomplete scene reference."
	var count=spec.get("triangles")
	if not (count is int or count is float) or count!=floor(count) or count<1:
		return "A Godot scene needs a whole triangle count."
	return ""

# Refuse anything Godot would load or create while parsing: other files,
# inline objects and embedded resources that are not plain meshes,
# standard materials or images. Godot reads a tag anywhere on a line, so
# every resource tag must have exactly the form Godot writes.
static func check_text(text:String)->String:
	if not text.begins_with("[gd_scene"):
		return "Choose a scene saved by Godot as text (.tscn)."
	if RegEx.create_from_string("[\\x00-\\x08\\x0b\\x0c\\x0e-\\x1f]").search(text):
		return "Remove the control characters from the scene. Godot reads them as spaces."
	if "ext_resource" in text or "ExtResource" in text or "instance_placeholder" in text:
		return LOCAL
	if RegEx.create_from_string("(?<![A-Za-z0-9_])(Resource|Object)(?:\\s|;[^\\n]*+)*+\\(").search(text):
		return LOCAL
	var exact=RegEx.create_from_string("\\[sub_resource type=\"([A-Za-z0-9_]+)\" id=\"[A-Za-z0-9_]+\"\\]")
	for tag in RegEx.create_from_string("\\[(?:\\s|;[^\\n]*+)*+(gd_resource|resource|sub_resource)\\b").search_all(text):
		var found=exact.search(text,tag.get_start())
		if found==null or found.get_start()!=tag.get_start():
			return "Save the scene again in Godot. A resource entry has an unexpected form."
		if found.get_string(1) not in RESOURCES:
			return "Scene art can use only meshes, standard materials and images. Remove the %s resource."%found.get_string(1)
	return ""

# Read one file and check its text. Returns bytes, sha256 and text.
static func read(file:String)->Dictionary:
	var f=FileAccess.open(file,FileAccess.READ)
	if f==null: return {"error":"Could not read "+file.get_file()+"."}
	if f.get_length()>MAX_BYTES: return {"error":"Choose a scene up to 8 MiB."}
	var bytes=f.get_buffer(f.get_length())
	f.close()
	var text=bytes.get_string_from_utf8()
	if text.to_utf8_buffer()!=bytes: return {"error":"Choose a scene saved by Godot as text (.tscn)."}
	var issue=check_text(text)
	if issue: return {"error":issue}
	var hash=HashingContext.new()
	hash.start(HashingContext.HASH_SHA256)
	hash.update(bytes)
	return {"bytes":bytes,"sha256":hash.finish().hex_encode()}

# Load a file whose text already passed check_text. Inspect the parsed
# scene with Godot's own SceneState, then measure the instance.
static func open(file:String)->Dictionary:
	var scene=ResourceLoader.load(file,"PackedScene")
	if not scene is PackedScene: return {"error":"Godot could not load the scene."}
	var state:SceneState=scene.get_state()
	if state.get_connection_count()>0:
		return {"error":"Remove the signal connections. Scene art has no behavior."}
	for i in state.get_node_count():
		var label=str(state.get_node_name(i))
		if state.get_node_type(i) not in NODES:
			return {"error":"%s is not a Node3D or MeshInstance3D. Scene art can contain only those two node types."%label}
		if state.get_node_instance(i)!=null or state.get_node_instance_placeholder(i)!="":
			return {"error":"%s instances another scene. Keep the scene self-contained."%label}
		for k in state.get_node_property_count(i):
			if state.get_node_property_name(i,k)=="script":
				return {"error":"Remove the script from %s. Scene art has no behavior."%label}
	var root:Node3D=scene.instantiate()
	var parts=root.find_children("*","MeshInstance3D",true,false)
	if root is MeshInstance3D: parts.append(root)
	var triangles=0
	var bounds=AABB()
	var first=true
	for part in parts:
		if part.mesh==null: continue
		triangles+=part.mesh.get_faces().size()/3
		# The root's own transform applies once the scene is mounted.
		var frame=Transform3D.IDENTITY
		var node:Node=part
		while node!=null:
			frame=node.transform*frame
			node=node.get_parent()
		var box=frame*part.mesh.get_aabb()
		bounds=box if first else bounds.merge(box)
		first=false
	if triangles==0:
		root.free()
		return {"error":"The scene has no mesh to show."}
	return {"scene":root,"triangles":triangles,"bounds":bounds}

# The collision box Grove stores for these bounds. A flat asset still gets
# the 0.1 m minimum that Forge.validate asks of every mesh.
static func measured(bounds:AABB)->Vector3:
	return bounds.size.max(Vector3.ONE*0.1)

# The pinned scene, standing on the floor at the center of its box and
# stretched to the record's size, as a resized imported GLB is.
static func instance(spec:Dictionary)->Dictionary:
	var file=read(path(spec.sha256))
	if file.has("error") or file.sha256!=spec.sha256:
		return {"error":"The pinned copy of %s is missing or changed. Attach the scene again."%spec.source.get_file()}
	var art=open(path(spec.sha256))
	if art.has("error"): return art
	if art.triangles!=int(spec.triangles):
		art.scene.free()
		return {"error":"The pinned copy of %s does not match its triangle count."%spec.source.get_file()}
	var box:AABB=art.bounds
	var holder=Node3D.new()
	holder.name="Scene"
	holder.scale=Vector3(spec.size[0],spec.size[1],spec.size[2])/measured(box)
	art.scene.position-=Vector3(box.get_center().x,box.position.y,box.get_center().z)
	holder.add_child(art.scene)
	return {"node":holder,"box":measured(box)}
