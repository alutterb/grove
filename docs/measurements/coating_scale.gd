extends "res://docs/measurements/assembly_scale.gd"
## Run with godot --headless --fixed-fps 60 --script docs/measurements/coating_scale.gd
## Only recipes and identical pairs are live together. This tests authoring,
## geometry, materials and collision data. It does not schedule a GPU draw.
const ASSEMBLY_PROBE="res://docs/measurements/assembly_scale.gd"
const BASE_PATTERNS=["oak","slate","ceramic","concrete","leather","linen"]
const TRIM_PATTERNS=["brass","copper","brass","basalt","brass","copper"]
const PART_PATTERNS=["steel","steel","enamel","marble","enamel","steel"]
const FEATURES=["Blades","Shoe","Plinth","Pillars","Strip","Spine"]
const DETAIL=["near","mid","far"]
const REVISION="""Lock the design of Stars 2.
Apply leather material to part Blades of the Stars collection with seed 91 and resolution 64."""
var materials={}
var texture_ids={}
var signatures={}
var material_ids={}

# Inject the material and physics commands before the two copied grids
# in the shared English population test. The source designs stay unchanged.
func author(w:Dictionary,commands:String)->Dictionary:
	if commands.begins_with("Create 64 copies") and w.props.size()==BOOK.size():
		var instructions=PackedStringArray()
		for i in BOOK.size():
			var title=BOOK[i]
			instructions.append("Apply %s material to %s with seed 31 and resolution 128 and tiles 2 and rotation 15."%[BASE_PATTERNS[i],title])
			instructions.append("Apply %s material to the trim of %s with seed 21 and resolution 64."%[TRIM_PATTERNS[i],title])
			var suffix=" with seed 5 and resolution 128 and relief 0.65"
			if PART_PATTERNS[i]=="steel":
				suffix+=" and metallic 0.82 and roughness 0.33 and tint #6688cc"
			instructions.append("Apply %s material to part %s of %s%s."%[PART_PATTERNS[i],FEATURES[i],title,suffix])
			instructions.append("Use fitted collision for %s at %s detail."%[title,DETAIL[i%3]])
			if i<3:instructions.append("Exclude part %s from collision on %s."%[FEATURES[i],title])
		w=super.author(w,"\n".join(instructions))
		if w.is_empty():return {}
	return super.author(w,commands)

# Each of the twelve recipes appears at a fixed seed and resolution. Hold
# one reference while checking identity across unrelated variants and LODs.
func material_ok(mat,recipe:Dictionary,tag:String)->bool:
	if not check(mat is StandardMaterial3D,tag+" · missing StandardMaterial3D"):return false
	if not check(is_equal_approx(mat.normal_scale,float(recipe.get("relief",1.0))),tag+" · incorrect normal strength"):return false
	var key=recipe.pattern
	material_ids[mat.get_instance_id()]=true
	if not check(mat.normal_enabled and mat.ao_enabled,tag+" · normal and occlusion flags"):return false
	if not check(mat.metallic_texture==mat.ao_texture and mat.roughness_texture==mat.ao_texture and
		mat.ao_texture_channel==BaseMaterial3D.TEXTURE_CHANNEL_RED and
		mat.roughness_texture_channel==BaseMaterial3D.TEXTURE_CHANNEL_GREEN and
		mat.metallic_texture_channel==BaseMaterial3D.TEXTURE_CHANNEL_BLUE,tag+" · ORM wiring"):return false
	var textures=[mat.albedo_texture,mat.normal_texture,mat.ao_texture]
	var ids=[]
	for t in textures:
		if not check(t is Texture2D and t.get_width()==recipe.resolution and t.get_height()==recipe.resolution,tag+" · missing map or wrong resolution"):return false
		ids.append(t.get_instance_id())
		texture_ids[t.get_instance_id()]=true
	if materials.has(key):
		var entry=materials[key]
		if not check(entry.spec==recipe and entry.ids==ids,tag+" · repeated material or maps rebuilt"):return false
		if entry.mat==mat:stats.shared_materials+=1
		stats.shared_textures+=3
	else:
		materials[key]={"mat":mat,"spec":recipe,"ids":ids}
		if not maps_ok(mat,recipe,tag):return false
	stats.material_bindings+=1
	return true

func expected_surfaces(spec:Dictionary,detail:int)->Dictionary:
	# Count faces independently from the runtime builder. Part, channel,
	# whole-object precedence is tested even when colors happen to match.
	var groups={}
	for p in spec.design.parts:
		if p.get("detail",0)>detail:continue
		var slot="part:"+p.name.to_lower()
		if not spec.surfaces.has(slot):slot=p.channel if spec.surfaces.has(p.channel) else "all"
		var n=0
		match p.shape:
			"box":n=44 if detail==2 and p.has("bevel") else 12
			"ball":n=[24,48,168][detail]
			"rod":n=[16,32,48][detail]
			"ring":n=[48,96,288][detail]
		groups[slot]=groups.get(slot,0)+n*int(p.get("copies",1))
	return groups

func surface_ok(mesh:ArrayMesh,s:int,recipe:Dictionary,expected:int,tag:String)->bool:
	if not material_ok(mesh.surface_get_material(s),recipe,tag):return false
	var arrays=mesh.surface_get_arrays(s)
	var v:PackedVector3Array=arrays[Mesh.ARRAY_VERTEX]
	var n:PackedVector3Array=arrays[Mesh.ARRAY_NORMAL]
	var uv:PackedVector2Array=arrays[Mesh.ARRAY_TEX_UV]
	var tan4:PackedFloat32Array=arrays[Mesh.ARRAY_TANGENT]
	var idx:PackedInt32Array=arrays[Mesh.ARRAY_INDEX]
	if not check(expected>0 and v.size()>0 and n.size()==v.size() and uv.size()==v.size() and tan4.size()==4*v.size() and idx.size()==3*expected,tag+" · vertex or index count"):return false
	stats.vertices+=v.size()
	for i in v.size():
		if not v[i].is_finite():stats.invalid_vertices+=1
		if not n[i].is_finite() or absf(n[i].length_squared()-1.0)>0.005:stats.invalid_normals+=1
		if not uv[i].is_finite():stats.invalid_uvs+=1
		var tangent=Vector3(tan4[i*4],tan4[i*4+1],tan4[i*4+2])
		var sign_w=tan4[i*4+3]
		if not tangent.is_finite() or absf(tangent.length_squared()-1.0)>0.005 or absf(tangent.dot(n[i]))>0.005:stats.invalid_tangents+=1
		if not is_finite(sign_w) or absf(absf(sign_w)-1.0)>0.005:stats.invalid_signs+=1
		elif sign_w<0:stats.negative_signs+=1
		else:stats.positive_signs+=1
	var angle=deg_to_rad(float(recipe.get("rotation",0.0)))
	var repeat=float(recipe.get("tiles",1.0))
	var projected=Transform2D(angle,Vector2.ZERO)
	for i in range(0,idx.size(),3):
		var a=idx[i]
		var b=idx[i+1]
		var c=idx[i+2]
		if mini(a,mini(b,c))<0 or maxi(a,maxi(b,c))>=v.size():return check(false,tag+" · invalid triangle index")
		var normal=(v[c]-v[a]).cross(v[b]-v[a])
		if normal.length_squared()<1e-20:stats.degenerate_faces+=1
		# Check authored tile density and rotation on the largest-area chart.
		# Derive its axis directly from the final uncompressed triangle.
		var axis=normal.normalized().abs().max_axis_index()
		var u=(axis+1)%3
		var t=(axis+2)%3
		for vi in [a,b,c]:
			var target=projected*(Vector2(v[vi][u],-v[vi][t])*repeat)
			if target.distance_squared_to(uv[vi])>1e-10:stats.projection_errors+=1
		stats.uv_corners+=3
		if absf((uv[b]-uv[a]).cross(uv[c]-uv[a]))<1e-14:stats.degenerate_uvs+=1
	stats.surfaces+=1
	return true

func visible_ok(mesh:ArrayMesh,p:Dictionary,detail:int,total:int,tag:String)->bool:
	var expected=expected_surfaces(p.mesh,detail)
	var box=mesh.get_aabb()
	var size=Forge.size_of(p.mesh)
	if not check(box.size.is_equal_approx(size) and box.get_center().is_equal_approx(Vector3.UP*size.y*0.5),tag+" · bounds"):return false
	if not check(mesh.get_surface_count()==expected.size() and expected.size()==3,tag+" · material group count"):return false
	if not check(mesh.get_faces().size()==total*3,tag+" · geometry budget"):return false
	for i in mesh.get_surface_count():
		var name=mesh.surface_get_name(i)
		if not check(expected.has(name),tag+" · unexpected selector "+name):return false
		if not surface_ok(mesh,i,p.mesh.surfaces[name],expected[name],tag+" · "+name):return false
		expected.erase(name)
	stats.draw_meshes+=1
	return expected.is_empty()

func shape_of(model:Node3D):
	var nodes=model.find_children("*","CollisionShape3D",true,false)
	if not check(nodes.size()==1 and nodes[0].get_parent() is StaticBody3D,"Expected one static collision shape"):return null
	return nodes[0].shape

# Match the multiset of triangle triples in local coordinates, including
# winding and duplicate counts, without assuming material grouping order.
func collision_ok(shape,mesh:ArrayMesh,spec:Dictionary,tag:String)->bool:
	var masked=spec.collision.get("exclude",[])
	var visual={}
	var kept=0
	var removed=0
	for i in mesh.get_surface_count():
		var arrays=mesh.surface_get_arrays(i)
		var v:PackedVector3Array=arrays[Mesh.ARRAY_VERTEX]
		var idx:PackedInt32Array=arrays[Mesh.ARRAY_INDEX]
		if mesh.surface_get_name(i).trim_prefix("part:") in masked:
			removed+=int(idx.size()/3.0)
			continue
		for j in range(0,idx.size(),3):
			var face=[v[idx[j]],v[idx[j+1]],v[idx[j+2]]]
			visual[face]=visual.get(face,0)+1
			kept+=1
	var physical:PackedVector3Array=shape.get_faces()
	if not check((removed>0)==(not masked.is_empty()) and kept>0 and kept*3==physical.size(),tag+" · removed or physical face mismatch"):return false
	for j in range(0,physical.size(),3):
		var face=[physical[j],physical[j+1],physical[j+2]]
		if not visual.has(face):return check(false,tag+" · collision face differs from selected visual detail")
		visual[face]-=1
		if visual[face]==0:visual.erase(face)
	if not check(visual.is_empty(),tag+" · missing collision triangles"):return false
	var index=2-int(spec.collision.level)
	stats.collision_triangles[index]+=kept
	stats.collision_levels[index]+=1
	stats.excluded_triangles+=removed
	if removed:stats.excluded_shapes+=1
	return true

func inspect_pair(w:Dictionary,group:Array,tag:String)->bool:
	var p=w.props[group[0]]
	var q=w.props[group[1]]
	var title=p.mesh.design.title
	var col=BOOK.find(title)
	var key="part:"+FEATURES[col].to_lower()
	if not check(p.mesh.has("surfaces") and p.mesh.has("collision"),tag+" · copy dropped authored controls"):return false
	var layers=p.mesh.surfaces
	if not check(layers.size()==3 and layers.all.pattern==BASE_PATTERNS[col] and layers.trim.pattern==TRIM_PATTERNS[col] and layers[key].pattern==PART_PATTERNS[col],tag+" · recipe assignment"):return false
	var expected={"mode":"fitted","level":2-col%3}
	if col<3:expected.exclude=[FEATURES[col].to_lower()]
	if not check(p.mesh.collision==expected and q.mesh.collision==expected and q.mesh.surfaces==layers,tag+" · collision recipe or duplicate material mismatch"):return false
	var budget=LOD.budget(p)
	if not check(budget.size()==3 and budget[0]>budget[1] and budget[1]>budget[2] and budget[2]>0 and budget[0]<=8192,tag+" · detail budget"):return false
	var first=Forge.make(p)
	var duplicate=Forge.make(q)
	LOD.apply(first,p)
	LOD.apply(duplicate,q)
	var collider=shape_of(first)
	var twin=shape_of(duplicate)
	var passed=check(collider is ConcavePolygonShape3D and collider==twin,tag+" · expected one shared fitted shape")
	var hashes=[]
	if passed:
		stats.shared_shapes+=1
		var hit_mesh=first.get_node(LAYERS[2-int(p.mesh.collision.level)]).mesh
		passed=collision_ok(collider,hit_mesh,p.mesh,tag)
		hashes.append(fingerprint(collider.get_faces().to_byte_array()))
	if passed:
		for i in LAYERS.size():
			var mesh=first.get_node(LAYERS[i]).mesh
			if not check(duplicate.get_node(LAYERS[i]).mesh==mesh,tag+" · identical placements did not share visual mesh"):
				passed=false
				break
			stats.shared_meshes+=1
			for surface in mesh.get_surface_count():
				if mesh.surface_get_material(surface)==duplicate.get_node(LAYERS[i]).mesh.surface_get_material(surface):stats.twin_materials+=1
			if not visible_ok(mesh,p,2-i,budget[i],tag+" · "+LAYERS[i]):
				passed=false
				break
			hashes.append(fingerprint(mesh.get_faces().to_byte_array()))
			stats.triangles[i]+=budget[i]
			stats.families[title].triangles[i]+=budget[i]
		stats.peak_triangles=maxi(stats.peak_triangles,budget[0])
	first.free()
	duplicate.free()
	if not passed:return false
	signatures[tag]=hashes
	stats.families[title].variants+=1
	return true

func inspect_population(w:Dictionary)->bool:
	var groups=members(w)
	if groups.is_empty():return false
	stats.recipes=groups.size()
	var keys=groups.keys()
	keys.sort()
	for key in keys:
		if not inspect_pair(w,groups[key],key):return false
		if signatures.size()%COUNT==0:print("Verified ",signatures.size()," variants · ",stats.surfaces," material groups, ",stats.shared_shapes," matched fitted shapes")
	stats.patterns=materials.keys()
	stats.patterns.sort()
	stats.unique_materials=material_ids.size()
	stats.unique_textures=texture_ids.size()
	stats.geometry_sha256=JSON.stringify(signatures,"",true).sha256_text()
	var distinct={}
	for hashes in signatures.values():distinct[hashes[1]]=true
	stats.unique_geometry=distinct.size()
	check(stats.unique_geometry==stats.recipes,"Expected distinct high-detail geometry for each variant")
	check(stats.patterns.size()==12 and stats.unique_textures==36,"Twelve materials should share 36 live texture maps")
	check(stats.material_bindings==stats.surfaces and stats.surfaces==stats.draw_meshes*3 and stats.twin_materials==stats.surfaces,"Missing material or surface")
	check(stats.positive_signs+stats.negative_signs==stats.vertices,"Each tangent has a valid sign")
	check(stats.collision_levels==[128,128,128] and stats.excluded_shapes==192,"Balanced collision levels and exclusions")
	for field in ["invalid_vertices","invalid_normals","invalid_uvs","invalid_tangents","invalid_signs","degenerate_faces","degenerate_uvs","projection_errors"]:
		check(stats[field]==0,"%s · %d"%[field,stats[field]])
	return stats.failures==0


func maps_ok(mat:StandardMaterial3D,recipe:Dictionary,tag:String)->bool:
	var maps=mat.get_meta("grove_maps",{})
	if not check(maps.has_all(["albedo","normal","orm"]),tag+" · missing source maps"):return false
	var n=int(recipe.resolution)
	var hashes={}
	for key in ["albedo","normal","orm"]:
		var im:Image=maps[key]
		if not check(im.get_size()==Vector2i(n,n) and im.get_format()==Image.FORMAT_RGB8,tag+" · "+key+" map size or format"):return false
		for i in n:
			if im.get_pixel(0,i)!=im.get_pixel(n-1,i) or im.get_pixel(i,0)!=im.get_pixel(i,n-1):
				return check(false,tag+" · visible map boundary in "+key)
		hashes[key]=fingerprint(im.get_data())
		stats.map_bytes+=im.get_data_size()
	var normals:PackedByteArray=maps.normal.get_data()
	for base in range(0,normals.size(),3):
		var norm=Vector3(normals[base],normals[base+1],normals[base+2])/127.5-Vector3.ONE
		if absf(norm.length_squared()-1)>0.026 or norm.z<=0:return check(false,tag+" · invalid tangent-space normal pixel")
	if recipe.pattern=="steel":
		var orm:PackedByteArray=maps.orm.get_data()
		for i in range(0,orm.size(),3):
			if absf(orm[i+1]/255.0-recipe.roughness)>0.005 or absf(orm[i+2]/255.0-recipe.metallic)>0.005:
				return check(false,tag+" · incorrect packed roughness or metalness override")
	stats.map_sha256[recipe.pattern]=hashes
	return true

func rebuild(w:Dictionary)->bool:
	var measured={}
	for id in w.props:
		var prop=w.props[id]
		if prop.mesh.collection.is_empty():continue
		var key=key_of(prop.mesh)
		if measured.has(key):continue
		var hashes=[fingerprint(Atelier.collision_faces(prop.mesh).to_byte_array())]
		for level in [2,1,0]:
			var mesh=Atelier.mesh(prop.mesh,level)
			hashes.append(fingerprint(mesh.get_faces().to_byte_array()))
			for i in mesh.get_surface_count():
				var mat=mesh.surface_get_material(i)
				var pattern=prop.mesh.surfaces[mesh.surface_get_name(i)].pattern
				var ref=materials[pattern].mat
				if mat.albedo_texture!=ref.albedo_texture or mat.normal_texture!=ref.normal_texture or mat.ao_texture!=ref.ao_texture:
					return check(false,key+" · texture cache mismatch after reopen")
				stats.reopened_bindings+=1
		measured[key]=hashes
		if not check(hashes==signatures[key],"Rebuilt visual or collision geometry mismatch · "+key):return false
	stats.rebuilt_geometry_sha256=JSON.stringify(measured,"",true).sha256_text()
	return check(stats.geometry_sha256==stats.rebuilt_geometry_sha256 and stats.reopened_bindings==stats.surfaces,"Geometry or materials mismatch after reopening.")

func selected(db)->bool:
	var scope={"table":"props","id":"stars_3"}
	var previous=db.revision
	var command="Use box collision for it."
	var result=Store.apply(db.world,English.plan(command,db.world,scope))
	if not check(result.has("world"),result.get("error","Cannot edit selected asset")):return false
	var changes=Store.compare(db.world,result.world)
	if not check(changes.size()==1 and changes[0].record=="props.stars_3" and changes[0].field=="mesh","Unexpected edit outside selected mesh"):return false
	var old=db.world.props.stars_3
	var updated=result.world.props.stars_3
	var expected=old.duplicate(true)
	expected.mesh.erase("collision")
	check(updated==expected,"Box change should affect collision settings alone.")
	var fitted=Forge.make(old)
	var box=Forge.make(updated)
	check(shape_of(fitted) is ConcavePolygonShape3D and shape_of(box) is BoxShape3D,"Switch on one prop")
	check(fitted.get_node("Solid").mesh==box.get_node("Solid").mesh,"Changing collision should reuse visuals")
	fitted.free()
	box.free()
	stats.commands.append(command)
	stats.selected=scope.id
	var initial=file_layout(db.path)
	if not check(db.commit(result.world,previous)=="","Commit selected change"):return false
	stats.selected_reused_pages=reused(initial,file_layout(db.path))
	check(stats.selected_reused_pages==stats.payload_pages-1,"The selected edit changed more than one page.")
	check(db.travel(true)=="" and db.revision==previous,"Undo selected edit.")
	return stats.failures==0

func publish(w:Dictionary)->bool:
	var path=scratch.path_join("coated.json")
	if not check(Store.export_world(w,path)=="","Export partitioned project"):return false
	var db=Store.new(path)
	if not check(db.open()=="","Open partitioned project"):return false
	var initial=file_layout(path)
	stats.payload_pages=initial.pages.size()
	stats.revision_bytes=initial.bytes
	stats.world_sha256=stored_sha(w)
	check(stats.payload_pages==112,"Expected 12 collections of nine pages and four source pages.")
	check(stored_sha(db.world)==stats.world_sha256,"Unchanged world after reading saved data.")
	stats.total_triangles=Geometry.report(db.world,false).total
	stats.original_triangles=0
	for title in BOOK:stats.original_triangles+=Atelier.count(db.world.props[title.to_lower()].mesh)
	check(stats.total_triangles==stats.original_triangles+stats.triangles[0]*stats.copies,"Painting does not alter geometry budgets.")
	var revision=db.revision
	mark("save_and_reopen")
	if not rebuild(db.world):return false
	mark("regenerate")
	var updated=author(db.world,REVISION)
	if updated.is_empty():return false
	var locked=db.world.props.stars_2.duplicate(true)
	locked.mesh.locked=true
	check(updated.props.stars_2==locked,"Design lock changed more than the lock bit.")
	var modified=0
	for id in db.world.props:
		var old=db.world.props[id]
		var next=updated.props[id]
		if old.mesh.collection!="Stars":
			check(old==next,"Scope leak · "+id)
		elif id!="stars_2":
			var expected=old.duplicate(true)
			expected.mesh.surfaces["part:blades"]={"pattern":"leather","seed":91,"resolution":64}
			if check(expected==next,"Unexpected material edit · "+id):modified+=1
	stats.restyled=modified
	check(modified==63,"63 unlocked designs")
	var before=Forge.make(db.world.props.stars_3)
	var after=Forge.make(updated.props.stars_3)
	check(shape_of(before)==shape_of(after),"Changing appearance should reuse the fitted collider")
	var old_mesh=before.get_node("Solid").mesh
	var new_mesh=after.get_node("Solid").mesh
	check(old_mesh.get_faces()==new_mesh.get_faces(),"A material-only edit moved vertices")
	for i in old_mesh.get_surface_count():
		var replaced=old_mesh.surface_get_material(i).albedo_texture!=new_mesh.surface_get_material(i).albedo_texture
		check(replaced==(old_mesh.surface_get_name(i)=="part:blades"),"Only the blade material should change.")
	before.free()
	after.free()
	if not check(db.commit(updated,revision)=="","Commit revised assets"):return false
	var published=db.revision
	stats.reused_payload_pages=reused(initial,file_layout(path))
	check(stats.reused_payload_pages==stats.payload_pages-9,"All unaffected payload pages reused.")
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

func _run():
	var snapshot=FileAccess.get_sha256(Store.WORLD)
	stats.scripts={}
	for f in [PARENT_PROBE,ASSEMBLY_PROBE]:stats.scripts[f.trim_prefix("res://")]=FileAccess.get_sha256(f)
	for field in ["vertices","projection_errors","uv_corners","invalid_signs","positive_signs","negative_signs","degenerate_uvs","material_bindings","shared_materials","shared_textures","shared_shapes","excluded_shapes","excluded_triangles","surfaces","map_bytes","reopened_bindings","twin_materials"]:
		stats[field]=0
	stats.collision_levels=[0,0,0]
	stats.collision_triangles=[0,0,0]
	stats.map_sha256={}
	var temp=ProjectSettings.globalize_path("user://coating-scale-%d-%d"%[OS.get_process_id(),Time.get_ticks_usec()])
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
	stats.probe_sha256=FileAccess.get_sha256("res://docs/measurements/coating_scale.gd")
	stats.passed=stats.failures==0 and stats.has("selected_reused_pages")
	print("COATING_SCALE ",JSON.stringify(stats))
	quit(int(not stats.passed))
