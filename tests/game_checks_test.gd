extends SceneTree
## Test the same read-only English suite consumed by Studio and the CI driver.
const Checks=preload("res://addons/grove/game_checks.gd")
const Store=preload("res://addons/grove/workspace.gd")
const Brief=preload("res://addons/grove/brief.gd")
const Walk=preload("res://tools/walkthrough.gd")
const SUITE="""# A gallery opens with two interactions.

Check the world.
Expect a lamp named Dawn in Hall.
Keep at most 5 props.
Keep exactly 1 prop in Main.
Keep at least 2 zones.
Complete Opening within 60 seconds."""
var checks=0
var faults=0
var proof={}
var polls=0

func _initialize():call_deferred("_run")

func verify(ok:bool,label:String)->bool:
	checks+=1
	if not ok:
		faults+=1
		printerr("FAILED: ",label)
	return ok

func syntax():
	var parsed=Checks.parse(SUITE.replace("\n","\r\n"))
	if verify(parsed.has("checks"),"Recognize suite · "+str(parsed)):
		verify(parsed.checks.size()==6 and parsed.checks[0].line==3 and parsed.checks[-1].line==8,"Source positions")
		verify(parsed.checks[1].object_kind=="lantern" and parsed.checks[-1].limit==60,"Kind and deadline")
	for s in ["","# comment","\n","Check the world. Change a prop.","remove the floor.","Check the world.\nValidate the world","Keep at most 2 props.\nKeep at most 02 props.","Keep at least -1 actor.","Keep exactly 5 quests in Hall.","Complete Beacon within 0 seconds.","Complete Hall within 121 seconds.","Complete A within 1.5 seconds.","Complete B within 6 seconds and quit.","Expect a typewriter named Test in Hall.","Expect an actor named \"\" in Hall.","#".repeat(16385),"E".repeat(513),"Complete A within 1 second\nComplete B within 1 second\nComplete C within 1 second\nComplete D within 1 second\nComplete E within 1 second"]:
		verify(Checks.parse(s).has("error"),"Reject malformed or excessive suite · "+s.left(80))
	var many=""
	for n in 32:many+="Keep at most %d items.\n"%n
	verify(not Checks.parse(many).has("error") and Checks.parse(many+"Check the world.").has("error"),"Exactly 32 checks")
	verify(Checks.parse("# note\n\nBad check.").error.begins_with("Line 3"),"Explain invalid line")
	verify(Checks.parse("expect A lantern named Dawn in Hall.\nExpect a lamp called dawn in hall").has("error"),"Reject duplicate aliases")
	verify(Checks.parse("Check the world.\nCheck the world.").error.contains("line 1"),"Name the duplicate")

func _cancel()->bool:
	polls+=1
	return polls>3

func _change(w:Dictionary):
	await process_frame
	w.title="Edited during play"

func _gallery()->Dictionary:
	var w=Store.blank()
	w.zones["hall"]={"name":"Hall","style":"empty"}
	w.props["gate"]={"zone":"main","name":"Enter","kind":"portal","to":"hall","pos":[0,0],"arrival":[0,6]}
	w.props["sun"]={"zone":"hall","name":"Dawn","kind":"lantern","pos":[0,0]}
	w["goals"]={"opening":{"name":"Opening","steps":[{"on":"enter","target":"hall","label":"Enter Hall"},{"on":"interact","target":"sun","label":"Use Dawn"}]}}
	return w

func cases():
	var w=_gallery()
	var original=Store.encode(w)
	var invalid=await Checks.run(root,w,"Complete Opening within 60 seconds.\nUnsupported.")
	verify(not invalid.passed and not invalid.results and "Line 2" in invalid.error,"No partial suite when line 2 is invalid")
	var bad=w.duplicate(true)
	bad.props.gate.to="absent"
	var broken=await Checks.run(root,bad,"Keep at most 5 props.")
	verify(not broken.passed and "absent" in broken.error,"Missing graph links fail even without an explicit world check")
	var partial=await Checks.run(root,w,"Keep exactly 0 zones.\nExpect a lantern named Dawn in Main.\nKeep at least 1 actor.\nComplete Lost within 10 seconds.\nCheck the world.")
	if verify(not partial.passed and partial.results.size()==5,"Collect independent errors"):
		for i in 4:
			verify(not partial.results[i].passed and partial.results[i].reason!="","Explain failure "+str(i))
		verify(partial.results[4].passed and partial.results[4].detail!="","Report later success without masking failures")
	var duplicate=w.duplicate(true)
	duplicate.props.sun2=duplicate.props.sun.duplicate(true)
	duplicate.props.sun2.pos=[-4,0]
	duplicate.goals.sun2=duplicate.goals.opening.duplicate(true)
	var ambiguous=await Checks.run(root,duplicate,"Expect a lantern named Dawn in Hall.\nExpect a lantern named props.sun in zones.hall.\nComplete Opening within 5 seconds.")
	if verify(not ambiguous.passed and ambiguous.results.size()==3,"Ambiguous labels"):
		verify("matches" in ambiguous.results[0].reason and ambiguous.results[1].passed and ambiguous.results[1].record=="props.sun","Disambiguate by exact path")
		verify("Several" in ambiguous.results[2].reason,"Ambiguous objective blocked")
	duplicate.zones.main.name="Hall"
	var same=await Checks.run(root,duplicate,"Keep at most 5 props in Hall.\nKeep at most 5 props in zones.hall.")
	verify(not same.passed and same.results.size()==2 and not same.results[0].passed and same.results[1].passed,"Resolve duplicate zone names explicitly")
	duplicate.props.sun.name="Light in the Fog"
	var quoted=await Checks.run(root,duplicate,'Expect a lantern named "Light in the Fog" in zones.hall.')
	verify(quoted.passed,"Allow quoted names containing in")
	var cancel=await Checks.run(root,w,SUITE,func():return true)
	verify(not cancel.passed and cancel.has("error") and cancel.results.is_empty(),"Cancel before starting")
	cancel=await Checks.run(root,w,"Complete Opening within 60 seconds.",_cancel)
	verify(not cancel.passed and "cancelled" in cancel.error and polls>3,"Cancel during movement")
	bad=w.duplicate(true)
	_change(bad)
	var stale=await Checks.run(root,bad,"Complete Opening within 1 second.")
	verify(not stale.passed and "changed" in stale.error,"Reject a changed world")
	var timeout=await Checks.run(root,w,"Complete Opening within 1 second.")
	if verify(not timeout.passed and timeout.results.size()==1,"One second fails the trip"):
		var row=timeout.results[0]
		verify(row.reason=="Time budget exhausted" and row.ticks==60 and row.signature.length()==64,"Replayable deadline failure")
		proof.deadline=row.ticks
	var result=await Checks.run(root,w,SUITE)
	if verify(result.passed,"Gallery visit · "+str(result).right(700)):
		var row=result.results[-1]
		verify(result.world_hash==original.sha256_text() and row.events.size()==2 and row.meters>0 and row.ticks>60 and row.input_changes>0,"Recorded travel from the exact project")
		verify(row.objective=="goal.opening" and row.limit==60 and row.line==8,"Bound to objective and original line number")
		proof.gallery=row.ticks
		var again=await Checks.run(root,w,SUITE)
		verify(again==result,"Deterministic repeated suite")
		var paged=w.duplicate(true)
		paged.partition={"size":16,"cache":2,"page_kib":64,"prefetch":1}
		var f=Walk.stage_design(paged)
		if verify(f.has("path"),"Stage a partitioned world"):
			var db=Store.new(f.path)
			if verify(db.open()=="" and not DirAccess.get_files_at(f.path+".parts").is_empty(),"Reopen partitioned project"):
				var actual=await Checks.run(root,db.world,SUITE)
				verify(actual.passed and actual.results[-1].signature==row.signature and actual.world_hash!=result.world_hash,"Same inputs on a partitioned project")
				verify(db.check_disk()=="","No writes to published partition")
			verify(Walk.release_design(f.folder),"Remove private pages")
	verify(Store.encode(w)==original,"No edits to the checked world")

func delivery():
	var built=Brief.compile(FileAccess.get_file_as_string("res://examples/salt_line.brief.txt"),Store.blank())
	if not verify(built.has("world"),"Build a separate quest example"):return
	var text="Expect an actor named Ada in Brine Point.\nKeep exactly 1 quest.\nComplete Low Water within 90 seconds."
	var report=await Checks.run(root,built.world,text)
	if verify(report.passed,"Quest · "+str(report).left(500)):
		var row=report.results[-1]
		verify(row.objective=="low_water.done" and row.events.any(func(e):return e.action.kind=="choose"),"Physical delivery and dialogue")
		proof.delivery=row.ticks
	var q=built.world.quests.low_water
	q.end.append("find")
	var blocked=await Checks.run(root,built.world,text)
	verify(not blocked.passed and blocked.results.size()==3 and "stage" in blocked.results[-1].reason,"Do not invent a quest ending")
	verify(Checks._objective(built.world,"low_water.done").get("id")=="low_water.done","Explicit quest stage")

func _run():
	var previous=FileAccess.get_sha256(Store.WORLD)
	syntax()
	await cases()
	await delivery()
	verify(previous==FileAccess.get_sha256(Store.WORLD),"Active project untouched")
	print("GAME_CHECK_TESTS ",JSON.stringify(proof))
	print("Game checks · %d checks, %d failures"%[checks,faults])
	quit(int(faults>0))
