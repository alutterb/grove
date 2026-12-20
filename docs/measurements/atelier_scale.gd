extends SceneTree
## Author the whole population through the same English compiler used in Studio.
## Hold at most two models for comparison. No draw calls, gameplay or network.
const Store=preload("res://addons/grove/workspace.gd")
const English=preload("res://addons/grove/english.gd")
const Geometry=preload("res://addons/grove/geometry.gd")
const Forge=preload("res://runtime/forge.gd")
const LOD=preload("res://runtime/lod.gd")
const Parts=preload("res://runtime/partitions.gd")
const Atelier=preload("res://runtime/atelier.gd")
const CONFIG="""Disable combat, inventory, journal and progression.
Enable streaming.
Set world extent to 96 meters.
Start in Main at (-80, -56).
Enable world partitioning.
Set partition size to 8 meters.
Cache 4 world pages."""
const TYPES=["radios","radios","cabinets","cabinets","plants","plants"]
const NAMES=["Echo","Signal","Elm","Cedar","Reed","Iris"]
const SUFFIX=[""," North"," South"," East"]
const PALETTES=["lagoon","ember","forest","dune","orchid","glacier"]
const COUNT=64
const LAYERS=["Solid","SolidMid","SolidFar"]
var stats={"checks":0,"failures":0,"errors":[],"milliseconds":{},"commands":[],"families":{},
	"triangles":[0,0,0],"draw_meshes":0,"shared_meshes":0,"peak_triangles":0,
	"invalid_normals":0,"invalid_vertices":0,"invalid_tangents":0,"invalid_uvs":0,"degenerate_faces":0}
var cold_fingerprints={}
var scratch=""
var here=0

func _initialize():
	call_deferred("_run")

func check(condition:bool,detail:String)->bool:
	stats.checks+=1
	if not condition:
		stats.failures+=1
		if stats.errors.size()<16:
			stats.errors.append(detail)
			printerr("Failed · ",detail)
	return condition

func mark(name:String):
	var end=Time.get_ticks_usec()
	stats.milliseconds[name]=roundi((end-here)/1000.0)
	here=end
	print(name," · ",stats.milliseconds[name]," ms")

func author(w:Dictionary,commands:String)->Dictionary:
	var result=Store.apply(w,English.plan(commands,w))
	if not check(result.has("world"),result.get("error","No world returned.")):return {}
	stats.commands.append(commands)
	return result.world

func create_world()->Dictionary:
	var w=author(Store.blank(),CONFIG)
	if w.is_empty():return {}
	for row in SUFFIX.size():
		var commands=PackedStringArray()
		for col in TYPES.size():
			commands.append("Create %d %s named %s in 8 columns at (%d, %d) spaced 3 meters apart with seed %d and %s palette."%
				[COUNT,TYPES[col],NAMES[col]+SUFFIX[row],col*24-72,row*24-48,col%2*COUNT,PALETTES[col]])
		w=author(w,"\n".join(commands))
		if w.is_empty():return {}
		if not check(w.props.size()==(row+1)*COUNT*TYPES.size(),"Population at row "+str(row)):return {}
	stats.placements=w.props.size()
	stats.collections=TYPES.size()*SUFFIX.size()
	stats.copies=SUFFIX.size()
	return w

func members(w:Dictionary)->Dictionary:
	var by_recipe={}
	var occupied={}
	for id in w.props:
		var p=w.props[id]
		if not check(p.has("mesh") and p.mesh.profile=="atelier" and p.has("lod"),"Missing asset or LOD · "+id):return {}
		var key="%s.%d"%[p.mesh.kind,int(p.mesh.seed)]
		by_recipe.get_or_add(key,[]).append(id)
		var point=Vector2(p.pos[0],p.pos[1])
		if not check(not occupied.has(point) and p.mesh.size[0]<3 and p.mesh.size[2]<3,"Overlapping placement · "+id):return {}
		occupied[point]=true
	if not check(by_recipe.size()==TYPES.size()*COUNT,"Expected 384 unique seed pairs."):return {}
	for key in by_recipe:
		if not check(by_recipe[key].size()==SUFFIX.size(),"Wrong repetition · "+key):return {}
		by_recipe[key].sort()
	return by_recipe

# Hash only the ordered triangle positions, excluding names, material, seed
# and metadata. This tests numeric diversity, not perceived artistic diversity.
func fingerprint(data:PackedByteArray)->String:
	var digest=HashingContext.new()
	digest.start(HashingContext.HASH_SHA256)
	digest.update(data)
	return digest.finish().hex_encode()

func inspect_mesh(m:ArrayMesh,expected:int,dimensions:Vector3,tag:String)->String:
	stats.draw_meshes+=1
	if not check(m!=null and m.get_surface_count()==1,tag+" · expected a single mesh surface"):return ""
	var bounds=m.get_aabb()
	check(bounds.size.is_equal_approx(dimensions) and bounds.get_center().is_equal_approx(Vector3.UP*(dimensions.y*0.5)),tag+" · bounds "+str(bounds))
	var faces=m.get_faces()
	if not check(faces.size()==3*expected and expected>0,tag+" · triangle accounting"):return ""
	for i in range(0,faces.size(),3):
		var n=(faces[i+1]-faces[i]).cross(faces[i+2]-faces[i])
		if not n.is_finite() or n.length_squared()<1e-20:stats.degenerate_faces+=1
	var arrays=m.surface_get_arrays(0)
	var verts:PackedVector3Array=arrays[Mesh.ARRAY_VERTEX]
	for pt in verts:
		if not pt.is_finite():stats.invalid_vertices+=1
	var normals=arrays[Mesh.ARRAY_NORMAL]
	if check(normals!=null and normals.size()==verts.size(),tag+" · normal channel"):
		for n in normals:
			if not n.is_finite() or absf(n.length_squared()-1.0)>0.005:stats.invalid_normals+=1
	var uv=arrays[Mesh.ARRAY_TEX_UV]
	if check(uv!=null and uv.size()==verts.size(),tag+" · UV channel"):
		for point in uv:
			if not point.is_finite():stats.invalid_uvs+=1
	var tangents=arrays[Mesh.ARRAY_TANGENT]
	if check(tangents!=null and tangents.size()==verts.size()*4,tag+" · tangent channel"):
		for v in tangents:
			if not is_finite(v):stats.invalid_tangents+=1
	return fingerprint(faces.to_byte_array())

func inspect_population(w:Dictionary)->bool:
	var groups=members(w)
	if groups.is_empty():return false
	stats.recipes=groups.size()
	var signatures={}
	var keys=groups.keys()
	keys.sort()
	for key in keys:
		var group=groups[key]
		var prop=w.props[group[0]]
		var family=stats.families.get_or_add(prop.mesh.kind,{"variants":0,"triangles":[0,0,0],"forms":[],"signatures":{}})
		family.variants+=1
		var name=Atelier.title(prop.mesh)
		if not name in family.forms:family.forms.append(name)
		var budget=LOD.budget(prop)
		if not check(budget.size()==3 and budget[0]>budget[1] and budget[1]>budget[2] and budget[2]>0 and budget[0]<=8192,key+" · invalid LOD "+str(budget)):return false
		stats.peak_triangles=maxi(stats.peak_triangles,budget[0])
		var first=Forge.make(prop)
		LOD.apply(first,prop)
		var hashes=[]
		for i in LAYERS.size():
			var mesh=first.get_node(LAYERS[i]).mesh
			var hash_text=inspect_mesh(mesh,budget[i],Forge.size_of(prop.mesh),key+" "+LAYERS[i])
			hashes.append(hash_text)
			family.triangles[i]+=budget[i]
			stats.triangles[i]+=budget[i]
		family.signatures[hashes[0]]=true
		signatures[key]=hashes
		for slot in range(1,group.size()):
			var twin=w.props[group[slot]]
			var model=Forge.make(twin)
			LOD.apply(model,twin)
			for layer in LAYERS:
				if model.get_node(layer).mesh==first.get_node(layer).mesh:stats.shared_meshes+=1
			model.free()
		first.free()
		if signatures.size()%64==0:print("Verified ",signatures.size()," recipes · ",stats.draw_meshes," detail meshes")
	stats.duplicate_mesh_requests=(stats.placements-stats.recipes)*3
	check(stats.shared_meshes==stats.duplicate_mesh_requests,"Repeated instances should share geometry.")
	stats.unique_geometry=0
	for kind in stats.families:
		var family=stats.families[kind]
		family.unique_geometry=family.signatures.size()
		check(family.unique_geometry==family.variants,kind+" · duplicate high-detail triangle positions")
		stats.unique_geometry+=family.unique_geometry
		family.erase("signatures")
		check(family.forms.size()>=4 and family.variants==128,kind+" · expected four forms and 128 recipes.")
	stats.far_reduction_percent=snappedf(100.0*(1.0-float(stats.triangles[2])/stats.triangles[0]),0.01)
	cold_fingerprints=signatures
	stats.geometry_sha256=JSON.stringify(signatures,"",true).sha256_text()
	for field in ["invalid_vertices","invalid_normals","invalid_uvs","invalid_tangents","degenerate_faces"]:
		check(stats[field]==0,"%s · %d"%[field,stats[field]])
	return stats.failures==0


func file_layout(path:String)->Dictionary:
	var bytes=FileAccess.get_file_as_bytes(path)
	var head=Store.parse(bytes.get_string_from_utf8())
	var content=bytes.size()
	var pages={}
	for item in head.catalog:content+=int(item.bytes)
	for item in head.payloads:
		content+=int(item.bytes)
		pages[item.sha]=true
	return {"pages":pages,"bytes":content}

func stored_sha(w:Dictionary)->String:
	# Serialized integers reopen as floats. Normalize precisely once on both sides.
	return Store.encode(Store.parse(Store.encode(w))).sha256_text()

func rebuild(w:Dictionary)->bool:
	# Rebuild from recipes after loading a real paged revision. The live model
	# pairs used earlier were freed. The cache only retained weak references.
	var measured={}
	for id in w.props:
		var prop=w.props[id]
		var key="%s.%d"%[prop.mesh.kind,int(prop.mesh.seed)]
		if measured.has(key):continue
		var hashes=[]
		for level in [2,1,0]:
			var mesh=Atelier.mesh(prop.mesh,level)
			hashes.append(fingerprint(mesh.get_faces().to_byte_array()))
		measured[key]=hashes
		if not check(hashes==cold_fingerprints[key],"Rebuilt geometry mismatch · "+key):return false
	stats.rebuilt_geometry_sha256=JSON.stringify(measured,"",true).sha256_text()
	return check(stats.geometry_sha256==stats.rebuilt_geometry_sha256,"Geometry mismatch after reopening.")

func selected(db)->bool:
	var scope={"table":"props","id":"echo_3"}
	var previous=db.revision
	var path=db.path
	var command="Give it the orchid palette."
	var plan=English.plan(command,db.world,scope)
	var result=Store.apply(db.world,plan)
	if not check(result.has("world"),result.get("error","Cannot edit selected asset")):return false
	var changes=Store.compare(db.world,result.world)
	if not check(changes.size()==1 and changes[0].record=="props.echo_3" and result.world.props.echo_3.mesh.palette=="orchid","Selection changed an unrelated object."):return false
	stats.commands.append(command)
	stats.selected=scope.id
	var initial=file_layout(path)
	if not check(db.commit(result.world,previous)=="","Commit selected change"):return false
	var newer=file_layout(path)
	var same=0
	for key in initial.pages:
		if newer.pages.has(key):same+=1
	stats.selected_reused_pages=same
	check(same==stats.payload_pages-1,"The selected edit changed more than one page.")
	check(db.travel(true)=="" and db.revision==previous,"Undo selected edit.")
	return stats.failures==0

func publish(w:Dictionary)->bool:
	var path=scratch.path_join("populated.json")
	if not check(Store.export_world(w,path)=="","Export partitioned project"):return false
	var db=Store.new(path)
	if not check(db.open()=="","Open partitioned project"):return false
	var initial=file_layout(path)
	stats.payload_pages=initial.pages.size()
	stats.revision_bytes=initial.bytes
	stats.world_sha256=stored_sha(w)
	check(stats.payload_pages==216,"Expected 24 non-overlapping collections of nine pages.")
	check(stored_sha(db.world)==stats.world_sha256,"Unchanged world after reading saved data.")
	var total=Geometry.report(db.world,false).total
	stats.total_triangles=total
	check(total==stats.triangles[0]*stats.copies,"Scene triangle accounting includes all placements.")
	var command="Set the triangle budget for Main to %d."%(total-1)
	var issue=Store.apply(db.world,English.plan(command,db.world)).get("error","")
	stats.budget_rejection=issue
	check("over by 1." in issue,"Expected the one-triangle overrun to be rejected.")
	var revision=db.revision
	mark("save_reopen_and_budget")
	if not rebuild(db.world):return false
	mark("regenerate")
	# A protected member must survive both changes, while the others advance
	# by their own slot and stay linked to the original object IDs.
	var updated=author(db.world,"Lock the design of Echo 2.\nGive the Echo collection the dune palette.\nSet the seed of the Echo collection to 800.")
	if updated.is_empty():return false
	var locked=db.world.props.echo_2.duplicate(true)
	locked.mesh.locked=true
	check(updated.props.echo_2==locked,"Design lock changed more than the lock bit.")
	var modified=0
	for id in db.world.props:
		var old=db.world.props[id]
		var next=updated.props[id]
		if old.mesh.collection!="Echo":
			check(old==next,"Scope leak · "+id)
		elif id!="echo_2":
			modified+=1
			var expected=old.duplicate(true)
			expected.mesh.palette="dune"
			expected.mesh.seed=800+int(old.mesh.slot)-1
			check(expected==next,"Only seed and palette should change · "+id)
	stats.restyled=modified
	check(modified==63,"63 unlocked designs")
	if not check(db.commit(updated,revision)=="","Commit revised assets"):return false
	var published=db.revision
	var final_layout=file_layout(path)
	var same=0
	for key in initial.pages:
		if final_layout.pages.has(key):same+=1
	stats.reused_payload_pages=same
	check(same==stats.payload_pages-9,"All unaffected payload pages reused.")
	check(db.travel(true)=="" and db.revision==revision,"Undo snapshot")
	check(db.travel(false)=="" and db.revision==published,"Redo snapshot")
	var reread=Store.read_world(path)
	stats.edited_sha256=stored_sha(updated)
	check(reread.has("world") and stored_sha(reread.world)==stats.edited_sha256,"Edited data survives reopening.")
	check(stats.world_sha256!=stats.edited_sha256,"Distinct revision fingerprints")
	mark("revise_undo_redo")
	if not selected(db):return false
	mark("selected_undo")
	return stats.failures==0

func _clean(path:String):
	for sub in DirAccess.get_directories_at(path):_clean(path.path_join(sub))
	for file in DirAccess.get_files_at(path):DirAccess.remove_absolute(path.path_join(file))
	DirAccess.remove_absolute(path)

func _run():
	var snapshot=FileAccess.get_sha256(Store.WORLD)
	var temp=ProjectSettings.globalize_path("user://atelier-scale-%d-%d"%[OS.get_process_id(),Time.get_ticks_usec()])
	if check(DirAccess.make_dir_absolute(temp)==OK,"Temporary directory"):
		scratch=temp
		here=Time.get_ticks_usec()
		var w=create_world()
		mark("author")
		if w and inspect_population(w):
			mark("geometry_and_validation")
			publish(w)
		_clean(scratch)
		check(not DirAccess.dir_exists_absolute(scratch),"Cleanup")
	check(snapshot==FileAccess.get_sha256(Store.WORLD),"Active project stayed intact.")
	stats.engine=Engine.get_version_info().string
	stats.probe_sha256=FileAccess.get_sha256("res://docs/measurements/atelier_scale.gd")
	stats.passed=stats.failures==0 and stats.has("selected_reused_pages")
	print("ATELIER_SCALE ",JSON.stringify(stats))
	quit(int(not stats.passed))
