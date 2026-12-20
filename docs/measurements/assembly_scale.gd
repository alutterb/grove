extends "res://docs/measurements/atelier_scale.gd"
## New English assemblies. Reuse the archived 05K validator for common mesh,
## file and timer checks, and independently check parts and vertex diversity.
const SETUP="""Disable combat, inventory, journal and progression.
Enable streaming.
Set world extent to 192 meters.
Start in Main at (-160, -112).
Enable world partitioning.
Set partition size to 16 meters.
Cache 4 world pages."""
const BOOK=["Orbit","Brass","Bloom","Haven","Vector","Tide"]
const BATCHES=["Stars","Echoes","Petals","Shelters","Arrows","Currents"]
const COPIES=[""," East"]
const FIRST_SEED=8
const BASE="res://addons/grove/patterns/"
const PARENT_PROBE="res://docs/measurements/atelier_scale.gd"

func create_world()->Dictionary:
	var w=author(Store.blank(),SETUP)
	if w.is_empty():return {}
	for title in BOOK:
		var file=BASE+title.to_lower()+".txt"
		var words=FileAccess.get_file_as_string(file)
		if not check(not words.strip_edges().is_empty(),title+" · missing design"):return {}
		var proposal=Store.apply(w,English.plan(words,w))
		if not check(proposal.has("world"),title+" · "+proposal.get("error","design failed")):return {}
		w=proposal.world
		var original=w.props.get(title.to_lower(),{}).get("mesh",{})
		if not check(original.get("kind")=="assembly" and original.design.title==title,"Expected an original design for "+title):return {}
		stats.scripts[file.trim_prefix("res://")]=FileAccess.get_sha256(file)
		stats.families[title]={"parts":original.design.parts.size(),"triangles":[0,0,0],"variants":0}
	stats.originals=w.props.size()
	if not check(stats.originals==BOOK.size(),"Each pattern must produce one original."):return {}
	for row in COPIES.size():
		var lines=PackedStringArray()
		for col in BOOK.size():
			lines.append("Create %d copies of %s named %s at (%d, %d) in 8 columns spaced 6 meters with seed %d."%
				[COUNT,BOOK[col],BATCHES[col]+COPIES[row],col*48-144,row*144-96,FIRST_SEED])
		w=author(w,"\n".join(lines))
		if w.is_empty():return {}
	stats.collections=BOOK.size()*COPIES.size()
	stats.copies=COPIES.size()
	stats.placements=w.props.size()-stats.originals
	stats.world_props=w.props.size()
	if not check(stats.placements==COUNT*stats.collections,"Unexpected placement count"):return {}
	return w

func key_of(spec:Dictionary)->String:
	return "%s.%d"%[spec.design.title,int(spec.seed)]

func members(w:Dictionary)->Dictionary:
	var groups={}
	var occupied={}
	for row in COPIES.size():
		for col in BOOK.size():
			var title=BOOK[col]
			var source=w.props[title.to_lower()].mesh
			var collection=BATCHES[col]+COPIES[row]
			for slot in COUNT:
				var id=collection.to_lower().replace(" ","_")+"_"+str(slot+1)
				var p=w.props.get(id,{})
				if not check(p.has("mesh") and p.has("lod") and p.mesh.kind=="assembly",id+" · missing assembly"):return {}
				var spec=p.mesh
				if not check(spec.design==source.design and spec.collection==collection and spec.slot==slot+1 and spec.seed==FIRST_SEED+slot,id+" · design, seed or ownership mismatch"):return {}
				var expected=[col*48-144+(slot%8)*6,row*144-96+floori(float(slot)/8)*6]
				var point=Vector2(p.pos[0],p.pos[1])
				if not check(point==Vector2(expected[0],expected[1]) and not occupied.has(point) and spec.size[0]<6 and spec.size[2]<6,id+" · wrong placement or footprint "+str(p.pos)+" vs "+str(expected)):return {}
				occupied[point]=true
				groups.get_or_add(key_of(spec),[]).append(id)
	if not check(groups.size()==COUNT*BOOK.size(),"Expected 384 seed and design combinations"):return {}
	for key in groups:
		if not check(groups[key].size()==COPIES.size(),key+" · expected a matching instance"):return {}
	return groups

# Distinct *sets* of geometric positions in local coordinates. A reindex,
# different triangle order, changed UV seam or color alone cannot count.
func millimeter_positions(mesh:ArrayMesh)->String:
	var keys={}
	for v in mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]:
		var x=roundi(v.x*1000.0)+32768
		var y=roundi(v.y*1000.0)+32768
		var z=roundi(v.z*1000.0)+32768
		keys[(x<<32)|(y<<16)|z]=true
	var pts=PackedInt64Array(keys.keys())
	pts.sort()
	return fingerprint(pts.to_byte_array())

func inspect_population(w:Dictionary)->bool:
	var groups=members(w)
	if groups.is_empty():return false
	stats.recipes=groups.size()
	var signatures={}
	var positions={}
	var all_near={}
	var near_sets={}
	var keys=groups.keys()
	keys.sort()
	for key in keys:
		var group=groups[key]
		var prop=w.props[group[0]]
		var title=prop.mesh.design.title
		var family=stats.families[title]
		family.variants+=1
		var budget=LOD.budget(prop)
		if not check(budget.size()==3 and budget[0]>budget[1] and budget[1]>budget[2] and budget[2]>0 and budget[0]<=8192,key+" · invalid LOD "+str(budget)):return false
		stats.peak_triangles=maxi(stats.peak_triangles,budget[0])
		var first=Forge.make(prop)
		LOD.apply(first,prop)
		var hashes=[]
		for i in LAYERS.size():
			var mesh=first.get_node(LAYERS[i]).mesh
			var digest=inspect_mesh(mesh,budget[i],Forge.size_of(prop.mesh),key+" "+LAYERS[i])
			hashes.append(digest)
			family.triangles[i]+=budget[i]
			stats.triangles[i]+=budget[i]
			if i==0:
				var set_id=millimeter_positions(mesh)
				positions.get_or_add(title,{})[set_id]=true
				near_sets[set_id]=true
				all_near[digest]=true
		signatures[key]=hashes
		var twin=Forge.make(w.props[group[1]])
		LOD.apply(twin,w.props[group[1]])
		for layer in LAYERS:
			if twin.get_node(layer).mesh==first.get_node(layer).mesh:stats.shared_meshes+=1
		twin.free()
		first.free()
		if signatures.size()%COUNT==0:print("Verified ",title," · ",signatures.size()," recipes, ",stats.draw_meshes," detail meshes")
	stats.duplicate_mesh_requests=stats.recipes*3
	check(stats.shared_meshes==stats.duplicate_mesh_requests,"Matching instances should share their resident resources.")
	stats.unique_geometry=all_near.size()
	stats.unique_millimeter_sets=near_sets.size()
	check(stats.unique_geometry==stats.recipes,"Repeated triangle positions")
	for title in stats.families:
		var family=stats.families[title]
		family.unique_millimeter_sets=positions[title].size()
		check(family.variants==COUNT and family.unique_millimeter_sets==COUNT,title+" · duplicate position sets at 1 mm precision")
	check(stats.unique_millimeter_sets==stats.recipes,"Cross-design duplication")
	stats.far_reduction_percent=snappedf(100.0*(1.0-float(stats.triangles[2])/stats.triangles[0]),0.01)
	cold_fingerprints=signatures
	stats.geometry_sha256=JSON.stringify(signatures,"",true).sha256_text()
	for field in ["invalid_vertices","invalid_normals","invalid_uvs","invalid_tangents","degenerate_faces"]:
		check(stats[field]==0,"%s · %d"%[field,stats[field]])
	return stats.failures==0

func rebuild(w:Dictionary)->bool:
	var measured={}
	for id in w.props:
		var prop=w.props[id]
		if prop.mesh.collection.is_empty():continue
		var key=key_of(prop.mesh)
		if measured.has(key):continue
		var hashes=[]
		for level in [2,1,0]:
			var mesh=Atelier.mesh(prop.mesh,level)
			hashes.append(fingerprint(mesh.get_faces().to_byte_array()))
		measured[key]=hashes
		if not check(hashes==cold_fingerprints[key],"Rebuilt geometry mismatch · "+key):return false
	stats.rebuilt_geometry_sha256=JSON.stringify(measured,"",true).sha256_text()
	return check(stats.geometry_sha256==stats.rebuilt_geometry_sha256,"Geometry mismatch after reopening.")

func reused(a:Dictionary,b:Dictionary)->int:
	var n=0
	for key in a.pages:
		if b.pages.has(key):n+=1
	return n

func blade(spec:Dictionary)->Dictionary:
	for part in spec.design.parts:
		if part.name.to_lower()=="blades":return part
	return {}

func match_channel(old:Dictionary,newer:Dictionary,id:String)->bool:
	var expected=old.duplicate(true)
	var changed=blade(expected.mesh)
	if not check(changed.get("channel")=="body",id+" · missing body channel on Blades"):return false
	changed.channel="light"
	if not check(expected==newer,id+" · unexpected edit outside Blades"):return false
	var before=Atelier.mesh(old.mesh)
	var after=Atelier.mesh(newer.mesh)
	return check(before!=after and before.get_faces()==after.get_faces() and before.surface_get_arrays(0)[Mesh.ARRAY_COLOR]!=after.surface_get_arrays(0)[Mesh.ARRAY_COLOR],id+" · expected only color to change")

func selected(db)->bool:
	var scope={"table":"props","id":"stars_3"}
	var previous=db.revision
	var command="Move part Blades of it by (0, 0.08, 0)."
	var result=Store.apply(db.world,English.plan(command,db.world,scope))
	if not check(result.has("world"),result.get("error","Cannot edit selected asset")):return false
	var changes=Store.compare(db.world,result.world)
	if not check(changes.size()==1 and changes[0].record=="props.stars_3" and changes[0].field=="mesh","Unexpected edit outside selected mesh"):return false
	var old=db.world.props.stars_3.mesh
	var updated=result.world.props.stars_3.mesh
	check(Atelier.mesh(old).get_faces()!=Atelier.mesh(updated).get_faces(),"Moving one part should change the geometry")
	var restored=updated.design.duplicate(true)
	var edited_part=blade({"design":restored})
	edited_part.clear()
	edited_part.merge(blade(old))
	check(restored==old.design,"Moving the blade must preserve all other parts")
	stats.commands.append(command)
	stats.selected=scope.id
	var initial=file_layout(db.path)
	if not check(db.commit(result.world,previous)=="","Commit selected change"):return false
	stats.selected_reused_pages=reused(initial,file_layout(db.path))
	check(stats.selected_reused_pages==stats.payload_pages-1,"The selected edit changed more than one page.")
	check(db.travel(true)=="" and db.revision==previous,"Undo selected edit.")
	return stats.failures==0

func publish(w:Dictionary)->bool:
	var path=scratch.path_join("assemblies.json")
	if not check(Store.export_world(w,path)=="","Export partitioned project"):return false
	var db=Store.new(path)
	if not check(db.open()=="","Open partitioned project"):return false
	var initial=file_layout(path)
	stats.payload_pages=initial.pages.size()
	stats.revision_bytes=initial.bytes
	stats.world_sha256=stored_sha(w)
	check(stats.payload_pages==112,"Expected 12 collections of nine pages and four source pages.")
	check(stored_sha(db.world)==stats.world_sha256,"Unchanged world after reading saved data.")
	var total=Geometry.report(db.world,false).total
	stats.total_triangles=total
	stats.original_triangles=0
	for title in BOOK:stats.original_triangles+=Atelier.count(db.world.props[title.to_lower()].mesh)
	check(total==stats.original_triangles+stats.triangles[0]*stats.copies,"Scene triangle accounting includes all placements.")
	var command="Set the triangle budget for Main to %d."%(total-1)
	var issue=Store.apply(db.world,English.plan(command,db.world)).get("error","")
	stats.budget_rejection=issue
	check("over by 1." in issue,"Expected the one-triangle overrun to be rejected.")
	var revision=db.revision
	mark("save_reopen_and_budget")
	if not rebuild(db.world):return false
	mark("regenerate")
	var updated=author(db.world,"Lock the design of Stars 2.\nSet the channel of part Blades of the Stars collection to light.")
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
		elif id!="stars_2" and match_channel(old,next,id):
			modified+=1
	stats.restyled=modified
	check(modified==63,"63 unlocked designs")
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
	stats.scripts={PARENT_PROBE.trim_prefix("res://"):FileAccess.get_sha256(PARENT_PROBE)}
	var temp=ProjectSettings.globalize_path("user://assembly-scale-%d-%d"%[OS.get_process_id(),Time.get_ticks_usec()])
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
	stats.probe_sha256=FileAccess.get_sha256("res://docs/measurements/assembly_scale.gd")
	stats.passed=stats.failures==0 and stats.has("selected_reused_pages")
	print("ASSEMBLY_SCALE ",JSON.stringify(stats))
	quit(int(not stats.passed))
