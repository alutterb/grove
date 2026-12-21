extends SceneTree
## All fixtures live in a disposable directory. Compare small focused
## proposals with the existing full editor, including unmodified fields.
const FocusPlan=preload("res://addons/grove/focus_plan.gd")
const Lens=preload("res://addons/grove/page_lens.gd")
const Store=preload("res://addons/grove/workspace.gd")
const English=preload("res://addons/grove/english.gd")
const Brief=preload("res://addons/grove/brief.gd")
const Model=preload("res://addons/grove/model.gd")
const Parts=preload("res://runtime/partitions.gd")
const SETUP="""Disable combat, inventory, progression and journal
Enable world partitioning
Set partition size to 8 meters
Add an industrial zone called Balcony
Add a fluted urn named Sundial at (1, 1)
Give Sundial 48 sides
Give Sundial detail distances of 5 and 12 meters
Finish Sundial with weathered copper
Set the text of Sundial to "Follow the shadows."
Add a goal named Visit: use Sundial
Add a lantern named North Star in Balcony at (27, -13)
Set the text of North Star to "A hidden message."
Add a wooden crate named Drum at (-12, 0)
Add a sign named Marker [east] at (35,0)
Add a sign named Marker [west] at (-35,0)
Add dialogue greeting: "We are open."
Add a key named Token"""
const ADD='Add a sign named Guide 2 meters north of props.north_star. Set the text of it to "Take a seat. Wait here."'
const SHIFT="Move it 3 meters east of North Star. Color it teal. Rotate it by 45 degrees."
const SCULPT="Give it 36 sides. Twist it by 45 degrees. Set the mesh size of it to (1.25, 2, 1.25)."
const LINK="Connect it to dialogue.greeting. Require have 1 Token for it."
var checks=0
var failed=0
var lens=Lens.new()
var folder="user://focus-plan-%d-%d"%[OS.get_process_id(),Time.get_ticks_usec()]
var path=folder.path_join("sample.json")
var original={}

func _check(ok:bool,label:String)->bool:
	checks+=1
	if not ok:
		failed+=1
		printerr("FAILED: ",label)
	return ok

func _init():
	_run.call_deferred()

func _run():
	DirAccess.make_dir_recursive_absolute(folder)
	await _cases()
	lens.close()
	var pages=Parts.directory(path)
	if DirAccess.dir_exists_absolute(pages):
		for file in DirAccess.get_files_at(pages):DirAccess.remove_absolute(pages.path_join(file))
		DirAccess.remove_absolute(pages)
	if FileAccess.file_exists(path):DirAccess.remove_absolute(path)
	DirAccess.remove_absolute(folder)
	print("Focused proposals · %d checks, %d failures"%[checks,failed])
	quit(int(failed>0))

func _match_full(id:String,text:String,out_id:String)->Dictionary:
	var focus={"table":"props","id":id} if id else {}
	var plan=English.plan("\n".join(Brief._parts(text)),original,focus)
	var full=Store.apply(original,plan)
	if not _check(not full.has("error"),text+" · "+full.get("error","")):return {}
	var scoped=FocusPlan.english(lens,id,text)
	if not _check(not scoped.has("error"),text+" · "+scoped.get("error","")):return {}
	_check(scoped.edits.size()==1 and scoped.edits.has(out_id),text+" · one record")
	var expected=full.world.props.get(out_id)
	_check(scoped.edits.get(out_id)==expected,text+" · identical full record")
	_check(scoped.selected==(out_id if expected!=null else ""),text+" · focus after apply")
	_check(scoped.diff==Store.compare(original,full.world),text+" · identical review")
	_check(scoped.revision==lens.revision and not scoped.has("world"),text+" · pinned revision")
	_check(FocusPlan.propose(lens,id,plan)==scoped,text+" · same model scope")
	return scoped

func _cases():
	var setup=Store.apply(Store.blank(),English.plan(SETUP,Store.blank()))
	if not _check(not setup.has("error"),setup.get("error","")):return
	var issue=Store.export_world(setup.world,path)
	if not _check(issue=="",issue):return
	issue=lens.open(path,1)
	if not _check(issue=="",issue):return
	original=Store.read_world(path).world
	var index=lens.world.duplicate(true)
	_check(lens.stats().reads==0 and not index.props.sundial.has("text"),"No payload on open")
	_check(FocusPlan.context(lens,"").focus=={},"No target")
	var box={"name":"Object 1","zone":"main","kind":"box","pos":[2.4,1.5]}
	var fresh=FocusPlan.propose(lens,"",{"ops":[{"op":"put","table":"props","id":"object_1","value":box}]})
	_check(fresh.get("selected")=="object_1" and fresh.edits=={"object_1":box} and fresh.diff[0].field=="Add","New object button selects its new ID")
	_check(FocusPlan.context(lens,"props.").has("error"),"Malformed qualified selection")
	var sign=_match_full("",ADD,"guide")
	if sign:
		_check(sign.edits.guide.text=="Take a seat. Wait here." and sign.edits.guide.zone=="balcony","Quoted text and zone from anchor")
		_check(sign.edits.guide.pos==[27.0,-15.0],"Place relative to an indexed object")
	_check(lens.stats().reads==0,"Creating with an indexed anchor needs no payload")
	var ctx=FocusPlan.context(lens,"props.sundial")
	if not _check(ctx.get("focus")=={"table":"props","id":"sundial"},"Explicit ID"):return
	_check(ctx.world.props.sundial==original.props.sundial,"Complete selected record")
	_check(not ctx.world.props.north_star.has("text"),"No unrequested payload in context")
	ctx.world.props.sundial.mesh.size[0]=10
	_check(lens.fetch("sundial").record==original.props.sundial,"Detached context")
	var removed=FocusPlan.propose(lens,"props.sundial",{"ops":[{"op":"patch","table":"props","id":"sundial","value":{"finish":null}}]})
	_check(removed.get("selected")=="sundial" and not removed.edits.sundial.has("finish") and removed.edits.sundial.mesh==original.props.sundial.mesh,"Remove a finish without erasing geometry")
	_check(FocusPlan.english(lens,"props.sundial","Color it teal")==FocusPlan.english(lens,"sundial","Color it teal"),"Qualified and bare IDs agree")
	var moved=_match_full("sundial",SHIFT,"sundial")
	if moved:
		_check(moved.edits.sundial.pos==[30.0,-13.0] and moved.edits.sundial.zone=="balcony","Cross a zone and preserve relative coordinates")
		_check(moved.edits.sundial.mesh.profile=="urn" and moved.edits.sundial.text=="Follow the shadows.","Preserve mesh and original text")
	_match_full("sundial",SCULPT,"sundial")
	_match_full("sundial",LINK,"sundial")
	_match_full("sundial","Finish it with polished jade marble.","sundial")
	_match_full("sundial","Give it a rusty metal texture.","sundial")
	_match_full("sundial","Set the text of it to \"Sunset. Look east.\"","sundial")
	_match_full("sundial","Move it 3 meters east of props.west","sundial")
	_check(lens.stats().reads==1,"Only the selected payload read")
	for text in ["Remove it", "Give it 999 sides", "Move it to (5000, 1)", "Connect it to dialogue.missing"]:
		var response=FocusPlan.english(lens,"sundial",text)
		_check(response.has("edits"),"Keep "+text)
	for text in ["Move it beside Marker", "Color Drum red", "Rename main to Island", "Add a box named Drum", "Add a crate named A. Add a crate named B.", "Add a tower named Signal. Paint Sundial blue.", "Color it red. Remove it.", "Disable world partitioning", "Color it red. Color Drum green.", "Delete props.north_star", "Move it 0 meters north."]:
		var response=FocusPlan.english(lens,"sundial",text)
		_check(response.has("error") and not response.has("edits"),"Reject "+text)
	_check(FocusPlan.english(lens,"","Paint Sundial green").has("error"),"No selected object")
	_check(FocusPlan.english(lens,"missing","Paint it green").has("error"),"Missing selection")
	_check(lens.stats().reads==1,"Blocked edits never open a different payload")
	_match_full("drum","Remove it.","drum")
	_match_full("drum","Add a fluted vase named Chalice at (3, 1). Finish it with brushed brass.","chalice")
	var patch={"op":"patch","id":"drum","table":"props","value":{"texture":"rust"}}
	for value in [{"bad":1},{"pos":[]},{"dialogue":"unknown"}]:
		var edit=patch.merged({"value":value},true)
		_check(FocusPlan.propose(lens,"drum",{"ops":[edit]}).has("edits"),"Keep "+str(value))
	for invalid in [null,{},{"op":"project","value":{"partition":null}},patch.merged({"id":"west"},true),patch.merged({"table":"actors"},true),patch.merged({"ignored":true}),patch.merged({"value":{}},true),patch.merged({"op":"put"},true)]:
		var response=FocusPlan.propose(lens,"drum",{"ops":[invalid]})
		_check(response.has("error") and not response.has("edits"),"Malformed or out-of-scope operation")
	var valid=FocusPlan.propose(lens,"drum",{"ops":[patch]})
	_check(valid.get("selected")=="drum" and valid.edits.drum.texture=="rust","Validated data-only patch")
	patch.value.texture="plain"
	_check(valid.edits.drum.texture=="rust","Detached from proposal")
	var args=OS.get_cmdline_user_args()
	if "--live" in args and _check(args.size()==3,"Expected --live writer.gguf artist.gguf"):
		var model=Model.new()
		root.add_child(model)
		var ready=FocusPlan.context(lens,"drum")
		var plan=await model.request("Set texture to rust.",ready.world,ready.focus,"textures",args[2])
		print("Live focused texture ",args[2]," · ",plan)
		_check(FocusPlan.propose(lens,"drum",plan)==valid,"Live model matches one expected change")
		model.queue_free()
	_check(lens.world==index and lens.stats().peak==1,"No mutated routing data or cache growth")
	_check(Store.read_world(path).world==original,"Previews do not publish")
	var absent=Parts.blob_path(path,lens.pages.north_star.sha)
	DirAccess.remove_absolute(absent)
	_check(FocusPlan.english(lens,"north_star","Color it blue").has("error"),"A missing target never turns into a stub edit")
	_check(not FocusPlan.english(lens,"drum","Move it 5 meters west of North Star").has("error"),"Other coordinates remain available through the index before full save checks")
	var previous=FileAccess.get_file_as_string(path)
	var out=FileAccess.open(path,FileAccess.WRITE)
	out.store_string(previous+" ")
	out.close()
	_check(FocusPlan.english(lens,"","Add a lantern named Dawn").has("error"),"Stale unselected creation")
	_check(FocusPlan.english(lens,"sundial","Color it teal").has("error"),"Stale selection")
