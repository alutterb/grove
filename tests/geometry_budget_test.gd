extends SceneTree
const Store=preload("res://addons/grove/workspace.gd")
const Geometry=preload("res://addons/grove/geometry.gd")
const Brief=preload("res://addons/grove/brief.gd")
const English=preload("res://addons/grove/english.gd")
const Focus=preload("res://addons/grove/focus_plan.gd")
const Lens=preload("res://addons/grove/page_lens.gd")
const Writer=preload("res://addons/grove/page_writer.gd")
const Pack=preload("res://addons/grove/pack.gd")
const SETUP="""Disable combat, inventory, progression and journal
Build a gallery named Porch at (-13, 0)
Add a fluted vase named Pilot at (9, 3)
Give Pilot 24 sides
Give Pilot detail distances of 4 and 9 meters
Add an actor named Rain at (1, 1)
Rig Rain as a tall traveler
Attach a blue hat to Rain's head
Have Rain wave
Add an empty zone called Annex
Add a sign named Backdrop in Annex at (3, 3)"""
var checks=0
var failures=0
var folder="user://triangles-%s-%d"%[OS.get_process_id(),Time.get_ticks_usec()]
var path=folder.path_join("test.json")

func check(ok:bool,label:String)->bool:
	checks+=1
	if not ok:
		failures+=1
		push_error(label)
	return ok

func _init(): run.call_deferred()

func cleanup(base:String):
	for name in DirAccess.get_files_at(base): DirAccess.remove_absolute(base.path_join(name))
	for name in DirAccess.get_directories_at(base): cleanup(base.path_join(name))
	DirAccess.remove_absolute(base)

func run():
	DirAccess.make_dir_recursive_absolute(folder)
	trial()
	cleanup(folder)
	print("Triangle budgets · %d checks, %d failures"%[checks,failures])
	quit(int(failures>0))

func change(w:Dictionary,words:String,scope:Dictionary={})->Dictionary:
	return Store.apply(w,English.plan(words,w,scope))

func trial():
	var result=change(Store.blank(),SETUP)
	if not check(result.has("world"),result.get("error","setup")):return
	var w=result.world
	var counts=Geometry.report(w)
	var n=counts.zones.main
	var m=counts.zones.annex
	check(n>m and n+m==counts.total and m>0,"separate zone counts")
	for s in ["Set the triangle budget for Main to %s.","Cap Main at %s triangles.","Change Main’s geometry limit to %s triangles.","Set the geometry budget to %s triangles."]:
		var exact=change(w,s%n)
		if not check(exact.has("world") and exact.world.zones.main.triangle_limit==n,str(exact.get("error",s))): return
		var over=change(w,s%(n-1))
		check("over by 1." in over.get("error","") and "Largest model" in over.error,"reject one over")
	var draft=Brief.compile("Limit Annex to 100,000 triangles. Set the triangle budget for Main to %d triangles."%n,w)
	if not check(not draft.has("error"),draft.get("error","brief")):return
	var exact=change(w,"Set the triangle budget for Main to %d.\nLimit Annex to %d triangles."%[n,m])
	if not check(exact.has("world"),str(exact.get("error","budget"))): return
	var limited=exact.world
	check(not w.zones.main.has("triangle_limit"),"pure proposal")
	check(change(limited,"Set the triangle limit to 1,000.",{"table":"props","id":"backdrop"}).world.zones.annex.triangle_limit==1000,"default uses selection's zone")
	check(not change(limited,"Remove the geometry budget from Main.").world.zones.main.has("triangle_limit"),"remove one limit")
	for bad in [0,-1,1.25,INF,NAN,"500",false,1000000001]:
		var invalid=w.duplicate(true)
		invalid.zones.annex.triangle_limit=bad
		check(Store.verify(invalid).has("error"),"malformed limit")
	var relaxed=change(limited,"Give Rain simple detail.\nGive Pilot 48 sides.")
	check(relaxed.has("world"),"batch tested after final change")
	check(change(limited,"Give Pilot 48 sides.").has("error"),"over budget blocked")
	if not check(Store.export_world(limited,path)=="","save"): return
	var db=Store.new(path)
	check(db.open()=="" and db.world==JSON.parse_string(Store.encode(limited)),"round trip")
	check(db.commit(relaxed.world,db.revision)=="" and db.travel(true)=="" and db.world==JSON.parse_string(Store.encode(limited)),"undo")
	var rev=db.revision
	var bad=limited.duplicate(true)
	bad.props.pilot.mesh.sides=48
	check("over by" in db.commit(bad,rev) and rev==FileAccess.get_sha256(path),"save blocked")
	check("over by" in Pack.build(bad,folder.path_join("bad.pck")),"pack blocked")
	limited.partition={"size":8,"cache":1}
	check(db.commit(limited,db.revision)=="","page world")
	var lens=Lens.new()
	if not check(lens.open(path,1)=="","open paged"):return
	var edit=Focus.english(lens,"pilot","Give it 48 sides.")
	check("over by" in edit.get("error",""),"focused preview uses full shapes")
	var fewer=Focus.english(lens,"pilot","Give it 0 flutes. Give it 12 sides.")
	if not check(fewer.has("edits"),fewer.get("error","smaller")):return
	check(lens.stats().peak<=1,"preview cache bound")
	var write=Writer.compile(path,db.revision,{"pilot":bad.props.pilot})
	check("over by" in write.get("error",""),"publication independently checks cap")
	check(not Writer.compile(path,db.revision,fewer.edits).has("error"),"smaller paged edit")
	check(not Writer.compile(path,db.revision,{}).has("error"),"exact on history restore")
	check(not Writer.compile(path,db.revision,{"pilot":null}).has("error"),"deletion removes cost")
	lens.close()
	print("Capped Main %d · Annex %d · after detail adjustment %d"%[n,m,Geometry.summary(relaxed.world).zones.main])
