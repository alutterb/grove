extends SceneTree
## Check the documented examples and a large, deliberately synthetic edit.
## This measures geometry accounting and object-page residency. It does not
## establish render performance or evaluate the playability of the layout.
const Store=preload("res://addons/grove/workspace.gd")
const English=preload("res://addons/grove/english.gd")
const Brief=preload("res://addons/grove/brief.gd")
const Lineup=preload("res://addons/grove/lineup.gd")
const Geometry=preload("res://addons/grove/geometry.gd")
const Lens=preload("res://addons/grove/page_lens.gd")
const Focus=preload("res://addons/grove/focus_plan.gd")
const Writer=preload("res://addons/grove/page_writer.gd")
var cases=0
var failed=0
var dir="user://cast-budget-%d-%d"%[OS.get_process_id(),Time.get_ticks_usec()]
func ok(condition,info):
	cases+=1
	if not condition:
		printerr("FAIL ",info)
		failed+=1
func _init():
	work.call_deferred()
func work():
	var doc=FileAccess.get_file_as_string("res://docs/MOTION.md")
	var blocks=RegEx.create_from_string("(?s)```text\\n(.+?)```").search_all(doc)
	var w=Brief.compile(FileAccess.get_file_as_string("res://examples/first_light.brief.txt"),Store.blank()).world
	for v in ["Preview rig Ada.","Compare Ada and Ivo from the side.","Compare Ada, Ivo and Sol in orbit.","Compare Ada and Ivo.","Compare Ada, Ivo and Sol."]:
		var parsed=Lineup.parse(v,w,{})
		print(v," → ",parsed)
		ok(parsed.has("ids"),v)
	for b in blocks:
		var eng=b.get_string(1).strip_edges()
		var base=w if not eng.begins_with("Add") else Store.blank()
		var result=Store.apply(base,English.plan(eng,base))
		var brief=Brief.compile(eng,base)
		ok(result.has("world"),result.get("error","Eng"))
		ok(brief.has("world"),brief.get("error","Brief"))
		ok(brief.world.actors==result.world.actors,"same actors")
	for cmd in RegEx.create_from_string("(?m)^\\| `([^`]+)`").search_all(doc):
		var words=cmd.get_string(1)
		var proposal=Store.apply(w,English.plan(words,w))
		ok(proposal.has("world"),words+" "+str(proposal.get("error","")))
	print("Guide examples passed, ",cases," checks")
	var script=PackedStringArray(["Disable combat, inventory, journal and progression.","Enable world partitioning.","Set partition size to 8 meters.","Add an actor named Guide at (0, 0).","Rig Guide as a compact mechanic.","Have Guide point.","Set the triangle budget for Main to 1000000."])
	for i in 60:
		var name="Tutor%d"%i
		script.append("Add an actor named %s at (%d, %d)."%[name,i%12*4-23,i/12*4-9])
		script.append("Rig %s as a %s %s."%[name,["tall","regular","compact"][i%3],["traveler","pilot","mechanic"][(i/3)%3]])
		script.append("Retarget Guide's motion to %s."%name)
		script.append("Set %s's leg length to %d%%."%[name,90+i%21])
		script.append("Attach a red lantern to %s's left hand."%name)
		if i%2==0: script.append("Give %s simple detail."%name)
	for i in 280:
		script.append("Add a blue twisted spire named Peak%d at (%d, %d)."%[i,i%28*3-42,i/28*4-17])
	var base=Store.blank()
	var build=Store.apply(base,English.plan("\n".join(script),base))
	ok(build.has("world"),build.get("error","compose"))
	w=build.world
	var cost=Geometry.report(w)
	print(script.size()," lines. ",cost.total," tris ",w.actors.size()," performers ",w.props.size()," props.")
	w.zones.main.triangle_limit=cost.total
	ok(w.actors.size()==61 and w.props.size()==280 and cost.total==436044,"authored population and triangles")
	ok(DirAccess.make_dir_absolute(dir)==OK,"reserve scratch space")
	if failed:
		quit(1)
		return
	var path=dir+"/many.json"
	ok(Store.export_world(w,path)=="","save")
	var lens=Lens.new()
	ok(lens.open(path,2)=="","open")
	var candidate=Focus.english(lens,"peak3","Color it orange.")
	ok(candidate.has("edits"),candidate.get("error","preview"))
	var big=Focus.english(lens,"peak3","Give it 64 sides.")
	ok("over by" in big.get("error",""),big.get("error","must fail"))
	ok("over by 832." in big.get("error",""),"precise difference")
	var summary=Writer.compile(path,lens.revision,candidate.edits)
	ok(not summary.has("error"),summary.get("error","publish"))
	ok(lens.stats().peak<=2,"bounded pages")
	print("Batched trial · ",lens.stats().total_pages," pages, peak ",lens.stats().peak," · ",big.error)
	var stats=lens.stats()
	ok(stats.total_pages==66 and summary.stats.peak_pages==1,"bounded compilation")
	ok(summary.stats.reused_payload_pages==65,"reuse unrelated pages")
	print("CAST_SCALE ",JSON.stringify({"lines":script.size(),"actors":w.actors.size(),"props":w.props.size(),"triangles":cost.total,"error":big.get("error",""),"total_pages":stats.total_pages,"peak_resident":stats.peak,"writer":summary.stats,"checks":cases,"failures":failed}))
	lens.close()
	var pages=Store.Parts.directory(path)
	for name in DirAccess.get_files_at(pages):
		DirAccess.remove_absolute(pages.path_join(name))
	DirAccess.remove_absolute(pages)
	DirAccess.remove_absolute(path)
	DirAccess.remove_absolute(dir)
	quit(int(failed>0))
