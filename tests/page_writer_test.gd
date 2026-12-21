extends SceneTree
## Prove that a focused save is indistinguishable from a full rebuild on disk.
const Store=preload("res://addons/grove/workspace.gd")
const Graph=preload("res://addons/grove/graph.gd")
const Parts=preload("res://runtime/partitions.gd")
const Writer=preload("res://addons/grove/page_writer.gd")
const Forge=preload("res://runtime/forge.gd")
const English=preload("res://addons/grove/english.gd")
const Migration=preload("res://runtime/migration.gd")
var home=ProjectSettings.globalize_path("user://writer-%d-%d"%[OS.get_process_id(),Time.get_ticks_usec()])
var path=home.path_join("Workshop.json")
var checks=0
var failures=0

func check(ok:bool,label:String)->bool:
	checks+=1
	if not ok:
		failures+=1
		printerr("FAILED: "+label)
	return ok

func _erase(folder:String):
	var dir=DirAccess.open(folder)
	if not dir:return
	dir.include_hidden=true
	for f in dir.get_files():dir.remove(f)
	for d in dir.get_directories():_erase(folder.path_join(d))
	DirAccess.remove_absolute(folder)

func _write(file:String,text:String):
	var out=FileAccess.open(file,FileAccess.WRITE)
	if check(out!=null,"Fixture open"):
		check(out.store_string(text),"Fixture write")
		out.close()

func _world()->Dictionary:
	var w=Store.blank()
	w.title="Letters from the Valley"
	w.theme.notes="\n空間 ｜ Museum & archive, «複製»\n"
	w.partition={"size":8,"page_kib":64,"prefetch":0,"cache":1}
	w.zones.studio={"name":"Gallery","style":"oasis"}
	w.migrations=[]
	# Lexical order jumps between cells. Each of the three cells spans
	# multiple files. Several IDs use the same lexical prefix.
	for i in 91:
		w.props["panel"+str(i)]={
			"name":"Story "+str(i),"kind":"sign","zone":"studio" if i%3==0 else "main",
			"pos":[-0.01 if i%3==1 else 0.05,2.0625],
			"text":str(i)+" — "+"字".repeat(1300)+"\nEnding \"B\" 🪻"
		}
	w.props.panel_0={"name":"Bell","kind":"box","zone":"main","pos":[-26.01,-4.2],
		"mesh":Forge.recipe("bell"),"lod":{"near":5,"far":10},"finish":{"pattern":"copper"}}
	w.props.panel={"name":"Door","kind":"portal","zone":"main","pos":[-11,4],"to":"studio"}
	var setup=Store.apply(w,English.plan("Add a goal named Read: use props.panel1 then use props.panel2",w,{}))
	if not check(setup.has("world"),str(setup.get("error","Goal"))):return {}
	return JSON.parse_string(Store.encode(setup.world))

func _roundtrip(w:Dictionary,edits:Dictionary)->Dictionary:
	var rev=FileAccess.get_sha256(path)
	var source=JSON.parse_string(FileAccess.get_file_as_string(path))
	var files=DirAccess.get_files_at(path+".parts")
	var compiled=Writer.compile(path,rev,edits)
	if not check(compiled.has("raw"),"Compile. "+str(compiled.get("error",""))):return {}
	check(DirAccess.get_files_at(path+".parts")==files and FileAccess.get_sha256(path)==rev,"Compilation leaves source unchanged.")
	var next=w.duplicate(true)
	for id in edits:
		if edits[id]==null:next.props.erase(id)
		else:next.props[id]=edits[id]
	var expected=Parts.prepare(next)
	check(compiled.raw==expected.raw,"Byte-identical manifest")
	check(compiled.total==expected.total,"Byte accounting")
	check(compiled.stats.payload_reads==source.payloads.size(),"One read per source payload")
	check(compiled.stats.peak_pages==int(not source.payloads.is_empty()),"One decoded source page at most")
	var read_bytes=0
	var largest=0
	for entry in source.payloads:
		read_bytes+=int(entry.bytes)
		largest=maxi(largest,int(entry.bytes))
	check(read_bytes==compiled.stats.payload_bytes and largest==compiled.stats.peak_page_bytes,"Input byte metrics")
	check(compiled.stats.scratch_bytes<=read_bytes,"Scratch omits page wrappers")
	for entry in source.catalog+source.payloads:expected.blobs.erase(entry.sha)
	check(compiled.blobs==expected.blobs,"Output contains only changed immutable pages")
	check(compiled.stats.written_payload_pages+compiled.stats.reused_payload_pages==compiled.payloads.size(),"All payloads accounted for")
	var issue=Store._publish(path,compiled,rev)
	if not check(issue=="","Publish. "+issue):return {}
	var readback=Store.read_world(path)
	if not check(readback.has("world"),"Independent full editor. "+str(readback.get("error",""))):return {}
	check(readback.world==JSON.parse_string(Store.encode(next)),"All fields and references survive")
	var compact=Parts.read(path,true)
	check(compact.get("fingerprint")==Migration.fingerprint(next),"Runtime save identity")
	check(Writer.validate_snapshot(path,FileAccess.get_file_as_string(path+".bak"))=="","Historic root validated")
	return readback.world

func _fixtures():
	var w=_world()
	if w.is_empty() or not check(Store.export_world(w,path)=="","Initial world"):return
	var first=FileAccess.get_file_as_string(path)
	var first_rev=first.sha256_text()
	var verified=Writer.compile(path,first_rev,{})
	if not check(verified.get("raw")==first and verified.get("blobs",null)=={},"Validate existing revision. "+str(verified.get("error",""))):return
	check(verified.stats.payload_reads>=7 and verified.stats.peak_pages==1,"Dense cells, fragmented files")
	var edit=w.props.panel15.duplicate(true)
	edit.color="#814acc"
	var proposal=Writer.compile(path,first_rev,{"panel15":edit})
	if not check(proposal.has("stats"),"Single edit. "+str(proposal.get("error",""))):return
	check(proposal.stats.written_payload_pages==1 and proposal.stats.affected_cells==1,"One source cell changes")
	print("PAGED_SAVE ",JSON.stringify(proposal.stats))
	w=_roundtrip(w,{"panel15":edit})
	if w.is_empty():return
	check(Writer.compile(path,first_rev,{"panel15":edit}).has("error"),"Rejected stale revision")
	var changes={"panel3":null,"panel_0":w.props.panel_0.duplicate(true),"panel4":w.props.panel4.duplicate(true),
		"arch":{"name":"Statue","kind":"box","zone":"main","pos":[16.2,-7],"mesh":Forge.recipe("urn")}}
	changes.panel_0.zone="studio"
	changes.panel_0.pos=[0,1]
	changes.panel4.pos=[-8.01,-32.399]
	changes.panel4.text="Opening the gallery."
	w=_roundtrip(w,changes)
	if w.is_empty():return
	w=_roundtrip(w,{"panel":null,"arch":null})
	if w.is_empty():return
	var rev=FileAccess.get_sha256(path)
	for change in [{"panel1":null},{"panel2":{}},{"panel4":{"name":"Empty","kind":"sign","zone":"nowhere","pos":[1,2]}},{"Invalid":w.props.panel1}]:
		check(Writer.compile(path,rev,change).has("raw"),"Compile sparse or unresolved edit")
	for invalid in [{"absent":null},{"panel2":17}]:
		check(Writer.compile(path,rev,invalid).has("error"),"Reject malformed, dangling or absent change")
	check(FileAccess.get_sha256(path)==rev,"Rejected edits leave world intact")
	var old=JSON.parse_string(first)
	old.fingerprint="0".repeat(64)
	old.erase("seal")
	old.seal=Parts._canonical(old).sha256_text()
	check("fingerprint" in Writer.validate_snapshot(path,JSON.stringify(old)),"Reject a forged fingerprint even with a matching seal")
	var current=JSON.parse_string(FileAccess.get_file_as_string(path))
	var last=Parts.blob_path(path,current.payloads.back().sha)
	var bytes=FileAccess.get_file_as_string(last)
	_write(last,"!"+bytes.substr(1))
	check(Writer.compile(path,rev,{"panel15":null}).has("error"),"Corrupt distant page cannot be skipped")
	_write(last,bytes)
	check(Writer.validate_snapshot(path,FileAccess.get_file_as_string(path))=="","Repair allows verification")
	var malformed=w.duplicate(true)
	malformed.props.panel1.color="bad"
	var corrupt=Parts.prepare(malformed)
	check(Parts.publish(path,corrupt.blobs)=="","Publish malformed fixture pages")
	check(Writer.validate_snapshot(path,corrupt.raw)=="","Allow unfamiliar color on intact page")
	check(Writer.validate_snapshot(path,first)=="","First revision survives all changes")

func _empty():
	path=home.path_join("Empty.json")
	var w=Store.blank()
	w.partition={}
	w.zones.main={"name":"Match"}
	w.factions.main={"name":"Match"}
	if not check(Store.export_world(w,path)=="","Empty world with shared catalog pages"):return
	var item={"a":{"name":"Lily","zone":"main","kind":"rock","pos":[-1,0]}}
	w=_roundtrip(w,item)
	if not w.is_empty():_roundtrip(w,{"a":null})

func _initialize():
	if check(DirAccess.make_dir_absolute(home)==OK,"Fixture directory"):
		_fixtures()
		_empty()
		_erase(home)
	print("Page writer · %d checks, %d failures"%[checks,failures])
	quit(int(failures>0))
