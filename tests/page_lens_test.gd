extends SceneTree
## All files used by these read and corruption checks are disposable.
const Lens = preload("res://addons/grove/page_lens.gd")
const Store = preload("res://addons/grove/workspace.gd")
const Parts = preload("res://runtime/partitions.gd")
const Forge = preload("res://runtime/forge.gd")
var lens := Lens.new()
var checks := 0
var failures := 0
var folder := ProjectSettings.globalize_path("user://lens-%s-%s"%[OS.get_process_id(),Time.get_ticks_usec()])
var path := folder.path_join("cloud.json")

func check(ok:bool,label:String)->bool:
	checks+=1
	if not ok:
		failures+=1
		push_error("Lens %d · %s"%[checks,label])
	return ok

func design()->Dictionary:
	var w:=Store.blank()
	w.partition={"size":8,"cache":6,"page_kib":64}
	w.title="Sound museum"
	w.zones.studio={"name":"Studio","style":"empty"}
	w.props.left={"kind":"lantern","zone":"main","pos":[-1,0],"name":"Lamp","text":"Outer chamber"}
	w.props.right={"kind":"lantern","zone":"main","pos":[1,0],"name":"Lamp","text":"Turn on"}
	w.props.lamp={"kind":"box","zone":"studio","pos":[1,0],"name":"Lamp shade"}
	w.props.frame={"kind":"box","zone":"main","pos":[1,2],"name":"Frame","text":"Hear the bell."}
	w.props.remote={"kind":"box","zone":"main","pos":[8,0],"name":"銅鐘","mesh":Forge.recipe("bottle")}
	w.props.gauge_047_00={"kind":"console","zone":"main","pos":[0,-16],"name":"Gauge 047/00"}
	w.props.south={"kind":"cactus","zone":"main","pos":[0,16],"name":"Garden"}
	for i in 40:
		var id="sample_%02d"%i
		w.props[id]={"kind":"sign","zone":"studio","pos":[25+(i%5),25+(i>>3)],"name":"Sample %02d"%i,
			"text":"Data %02d "%i+"x".repeat(3800)}
	return w

func write(file:String,raw:String):
	var out:=FileAccess.open(file,FileAccess.WRITE)
	if not check(out!=null,"Write fixture"):return
	out.store_string(raw)
	out.close()

func verify_browser():
	var w:=design()
	if not check(Store.export_world(w,path)=="","Export a valid partitioned project"):return
	var before:=Lens.probe(path)
	if not check(before.get("partitioned",false),"Probe identifies partitioning"):return
	if not check(lens.open(path,2)=="","Open index"):return
	var zero:=lens.stats()
	check(zero.objects==47 and zero.total_pages==9,"Two zones, a shared cell and a paginated cell")
	var total:int=zero.manifest_bytes+zero.catalog_bytes
	for entry in lens.head.payloads:total+=int(entry.bytes)
	check(before.total==total and zero.manifest_bytes==FileAccess.get_size(path),"Manifest, catalogs and payload sizes counted")
	check(zero.resident==0 and zero.bytes_read==0 and zero.capacity==2,"No payloads at open, editor budget is independent")
	check(not lens.world.props.right.has("text") and lens.world.props.remote.mesh!=w.props.remote.mesh,"Details remain on disk")
	check(lens.world.is_read_only() and lens.world.props.right.pos.is_read_only() and lens.pages.right.is_read_only(),"Frozen index and nested records")
	var draft=lens.world.duplicate(true)
	draft.props.right.pos[0]=40
	check(lens.world.props.right.pos[0]==1,"Deep copies are independently editable")
	check(lens.search("Lamp").ids==["lamp","left","right"],"Exact ID takes precedence over names")
	check(lens.search("  PROPS.RIGHT  ").ids==["right"],"Case-insensitive qualified ID")
	check(lens.search("Gauge 047 00").ids==["gauge_047_00"],"Spoken identifier")
	check(lens.search("047/00").ids==["gauge_047_00"],"Punctuation alias")
	check(lens.search("銅").ids==["remote"],"Unicode display name")
	check(lens.search("boxes").total==3 and lens.search("cacti").ids==["south"],"Irregular plural kinds")
	check(lens.search("lanterns","main").ids==["left","right"],"Plural and stable tie breaking")
	check(lens.search("lamp","main").ids==["left","right"] and lens.search("","absent").total==0,"Disjoint zone filters")
	check(lens.search("Sample","studio",3,37)=={"total":40,"ids":["sample_37","sample_38","sample_39"]},"Stable offsets")
	check(lens.search("sample","studio",3,40).ids==[] and lens.search("", "",0).total==47,"Bounded output with exact count")
	check(lens.search("Hear the bell").ids==[],"No opaque page scan during search")
	check(lens.nearby("main",Vector2.ZERO,1.0)==["left","right"],"Opposite sides of the origin ordered by ID on ties")
	check(lens.nearby("main",Vector2(8,0),0.0)==["remote"],"Zero radius and exact cell boundary")
	check(lens.nearby("main",Vector2(0,-16),1.5)==["gauge_047_00"],"Negative coordinates")
	check(lens.nearby("main",Vector2.ZERO,100,3)==["left","right","frame"],"Nearest first, truncate by count")
	check(lens.nearby("studio",Vector2(25,25),10.0).size()==40,"Dense square includes all of its pages")
	check(lens.nearby("absent",Vector2.ZERO,8.0).is_empty() and lens.nearby("main",Vector2.ZERO,-1).is_empty(),"Bad zone or distance")
	check(lens.stats().reads==0 and lens.stats().hits==0,"Search and spatial queries stay in the routing index")
	if not check(lens.fetch("missing").has("error") and lens.stats().reads==0,"Missing ID fails before disk access"):return
	var a:=lens.fetch("props.right")
	if not check(a.has("record") and a.record.text=="Turn on","Read object from qualified ID"):return
	a.record.pos[0]=38
	a.record.text="Altered"
	var b=lens.fetch("right").record
	check(b.pos[0]==1 and b.text=="Turn on" and not lens.world.props.right.has("text"),"Detached payload copy and unchanged stub")
	check(lens.fetch("frame").record.text=="Hear the bell." and lens.stats().reads==1 and lens.stats().hits==2,"Shared page read once")
	check(lens.fetch("left").record.text=="Outer chamber","Read neighboring page")
	lens.fetch("right")
	check(lens.fetch("remote").record.mesh.profile=="bottle","Restore a full mesh")
	var usage=lens.stats()
	check(usage.reads==3 and usage.resident==2 and usage.evictions==1 and usage.peak==2,"Bounded LRU")
	check(usage.bytes==int(lens.pages.right.bytes+lens.pages.remote.bytes) and usage.bytes_read==usage.bytes+int(lens.pages.left.bytes),"Resident and cumulative byte counts")
	check(usage.peak_bytes>=usage.bytes and usage.total_pages==zero.total_pages,"Peak and total pages")
	check(lens.set_capacity(0)!="" and lens.set_capacity(65)!="" and lens.stats().capacity==2,"Reject invalid budgets without changes")
	check(lens.set_capacity(1)=="" and lens.stats().resident==1 and lens.stats().evictions==2,"Shrink eagerly")
	check(lens.fetch("remote").has("record") and lens.stats().reads==3,"Hot page retained")
	check(lens.fetch("left").has("record") and lens.stats().reads==4,"Reread an evicted object")
	lens.clear_cache()
	check(lens.stats().resident==0 and lens.stats().bytes==0 and lens.stats().reads==4,"Cache clearing retains cumulative counts")
	check(lens.set_capacity(64)=="" and lens.stats().capacity==64,"Maximum budget")
	lens.fetch("left")
	var raw:=FileAccess.get_file_as_string(path)
	write(path,raw+" ")
	check(lens.check_revision()==Parts.WRONG_REVISION and lens.stats().resident==0,"External manifest edit invalidates all cached data")
	check(lens.fetch("left").has("error"),"Old index cannot silently serve a changed design")
	write(path,raw)
	check(lens.open(path,2)=="" and lens.stats().reads==0,"Reopen resets counters")
	var west=Parts.blob_path(path,lens.pages.left.sha)
	var payload=FileAccess.get_file_as_string(west)
	DirAccess.remove_absolute(west)
	check(Lens.probe(path)==before and lens.open(path,1)=="","Open even when an unvisited page is missing")
	check(lens.fetch("left").has("error") and lens.stats().resident==0,"Missing page never accepted")
	check(lens.fetch("right").has("record"),"Unrelated pages remain available")
	write(west,payload.replace("Outer","Inner"))
	check("Checksum" in lens.fetch("left").get("error",""),"Same-length damage rejected")
	write(west,payload)
	check(lens.fetch("left").record.text=="Outer chamber","Recovery after restoring a valid page")
	write(west,"{}")
	check(lens.fetch("left").has("error") and lens.stats().resident==0,"Notice a truncated file while still cached")
	write(west,payload)
	var flat=folder.path_join("flat.json")
	check(Store.export_world(Store.blank(),flat)=="","Save single-file project")
	check(Lens.probe(flat)=={"partitioned":false,"total":FileAccess.get_size(flat)},"Flat probe")
	check(lens.open(flat)!="" and lens.world.is_empty() and lens.pages.is_empty() and lens.revision.is_empty(),"Failed open releases prior project")
	check(lens.open(path,65)!="" and lens.world.is_empty(),"Invalid capacity at open")
	check(lens.open(path)=="" and lens.stats().capacity==4,"Default capacity independent of play settings")
	check(lens.set_capacity(1)=="","Use a single editor page")
	var wanted=["right","left","frame","props.left"]
	var group=lens.fetch_many(wanted)
	if not check(group.has("records"),"Batch fetch"):return
	check(group.records.keys()==["right","left","frame"],"Stable caller order and duplicate removal")
	check(group.records.frame.text=="Hear the bell." and group.records.left.text=="Outer chamber","Full details across cells")
	check(lens.stats().peak==1 and lens.stats().reads==2 and lens.stats().evictions==1,"One read per page even with interleaved requests")
	check(lens.stats().revision_checks==2,"One pair of revision guards per batch")
	group.records.left.pos[0]=22
	check(lens.fetch("left").record.pos[0]==-1,"Batch results are detached")
	check(lens.fetch_many(["frame","absent"]).has("error") and lens.stats().reads==2,"Reject an unknown object before reading any page")
	check(lens.fetch_many([1]).has("error"),"Reject an invalid batch key")
	var oversized=[]
	oversized.resize(1025)
	check(lens.fetch_many(oversized).has("error"),"Reject an excessive batch")
	check(lens.fetch_many([])=={"records":{}},"Empty preview")
	var bad_root=JSON.parse_string(raw)
	bad_root.seal="0".repeat(64)
	write(path,JSON.stringify(bad_root))
	check(Lens.probe(path).has("error") and lens.open(path)!="","Invalid manifest seal")
	write(path,raw)
	var entry=bad_root.catalog[0]
	write(Parts.blob_path(path,entry.sha),"{}")
	check(lens.open(path)!="" and lens.world.is_empty(),"Corrupt shared catalog prevents opening")

func verify_payload_checks():
	var w=design()
	var other=folder.path_join("invalid.json")
	# Exercise valid checksums with bad content. A neighboring record with an
	# invalid field must block the shared page before any record is exposed.
	w.props.right.color="not a color"
	var bad=Parts.prepare(w)
	check(Parts.publish(other,bad.blobs)=="","Publish invalid test data")
	write(other,bad.raw)
	check(lens.open(other)=="" and lens.stats().reads==0,"Bad color is absent from the index")
	check(lens.fetch("frame").has("error") and lens.stats().resident==0,"Reject malformed sibling on the same page")
	# Publish a well-formed replacement page that disagrees with the index.
	# Keep both hashes and the root seal valid to exercise the routing check.
	w.props.erase("right")
	var changed=Parts.prepare(w)
	var head=JSON.parse_string(changed.raw)
	var previous=""
	var replacement=""
	for entry in head.payloads:
		if entry.zone=="main" and entry.x==-1 and entry.z==0:
			previous=entry.sha
			var body=changed.blobs[previous].get_string_from_utf8().replace("Lamp","Tree")
			replacement=body.sha256_text()
			changed.blobs[replacement]=body.to_utf8_buffer()
			entry.sha=replacement
	for entry in head.catalog:
		if entry.table=="index":
			var body=changed.blobs[entry.sha].get_string_from_utf8().replace(previous,replacement)
			entry.sha=body.sha256_text()
			changed.blobs[entry.sha]=body.to_utf8_buffer()
	head.erase("seal")
	head.seal=Parts._canonical(head).sha256_text()
	check(Parts.publish(other,changed.blobs)=="","Publish disagreeing payload fixture")
	write(other,JSON.stringify(head))
	check(lens.open(other)=="","Re-signed root still opens from compact data")
	check("routing record" in lens.fetch("left").get("error",""),"Reject a valid prop that disagrees with its route")
	w.props.left.zone="missing"
	bad=Parts.prepare(w)
	check(Parts.publish(other,bad.blobs)=="","Publish invalid shared reference")
	write(other,bad.raw)
	check(lens.open(other)!="","Validate route references before browsing")
	lens.close()
	lens.close()
	check(lens.search("").total==0 and lens.stats().resident==0 and lens.fetch("frame").has("error"),"Idempotent close")

func clean(where:String):
	for file in DirAccess.get_files_at(where):DirAccess.remove_absolute(where.path_join(file))
	for sub in DirAccess.get_directories_at(where):clean(where.path_join(sub))
	DirAccess.remove_absolute(where)

func _initialize():
	if check(DirAccess.make_dir_recursive_absolute(folder)==OK,"Private workspace"):
		verify_browser()
		verify_payload_checks()
		clean(folder)
	print("Page lens · %d checks, %d failures"%[checks,failures])
	quit(int(failures>0))
