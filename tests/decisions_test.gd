extends SceneTree
## Verify the persistent decision workflow, including data presented to models.
const English=preload("res://addons/grove/english.gd")
const W=preload("res://addons/grove/workspace.gd")
const Brief=preload("res://addons/grove/brief.gd")
const Checks=preload("res://addons/grove/game_checks.gd")
const Review=preload("res://addons/grove/continuity.gd")
const Model=preload("res://addons/grove/model.gd")
const Migration=preload("res://runtime/migration.gd")
const Pack=preload("res://addons/grove/pack.gd")
const Memory=Review.Decisions
const BUILD="""Add a lantern named Anchor at (2.5, 3).
Add a sign named Plaque at (-3,0).
Set the text of Plaque to "Red rain."
Add a blue box named Loop at (-1,2).
Record fact weather: Main's weather is "Red rain" from props.plaque.text.
Use fact weather in zones.main.description as "The forecast is {value}." """
const NOTES="""Remember decision mood: "Use faded paint."
Remember decision harbor about props.plaque and Anchor: "Make the old dock look inhabited."
Remember decision distant about props.loop: "Unrelated winding lock." """
const FOCUS={"table":"props","id":"plaque"}
var checks=0
var failed=0
var dir="user://notes-"+str(Time.get_ticks_usec())
func expect(ok:bool,why:String)->bool:
	checks+=1
	if not ok:
		failed+=1
		printerr("FAILED: ",why)
	return ok

func edit(w:Dictionary,text:String)->Dictionary:
	return W.apply(w,English.plan(text,w))

func _init():call_deferred("run")

func run():
	DirAccess.make_dir_recursive_absolute(dir)
	await trial()
	for p in DirAccess.get_files_at(dir):DirAccess.remove_absolute(dir.path_join(p))
	DirAccess.remove_absolute(dir)
	print("Project decisions · %d checks, %d failures"%[checks,failed])
	quit(int(failed>0))

func trial():
	var original=edit(W.blank(),BUILD)
	if not expect(original.has("world"),original.get("error","World")):return
	var base=original.world
	var result=edit(base,NOTES)
	if not expect(result.has("world"),result.get("error","Edited decision")):return
	var w=result.world
	var notes=w.memory
	expect(notes.size()==3 and not base.has("memory"),"Separate draft")
	expect(notes.harbor.watch.has_all(["props.anchor","props.plaque"]),"Name and stable ID")
	expect(Migration.fingerprint(w)==Migration.fingerprint(base),"No save migration for editor memory")
	var b=Brief.compile(NOTES,base)
	expect(not b.has("error"),"Brief "+str(b.get("error","")))
	var path=dir+"/World.json"
	var pack=dir+"/World.pck"
	expect(W.export_world(w,path)=="","Commit world")
	expect(Pack.build(w,pack)=="","Pack")
	if FileAccess.file_exists(pack):
		var bytes=FileAccess.get_file_as_bytes(pack).hex_encode()
		expect(not bytes.contains(notes.harbor.text.to_utf8_buffer().hex_encode()),"Editor decisions omitted")
	var restored=W.read_world(path)
	if not expect(restored.has("world"),"Reopen"):return
	w=restored.world
	var data=Review.query("Recall project memory.",w)
	expect(data.flagged==0 and data.total==3,"No spurious invalidations after opening")
	expect(Review.query("Recall project memory about it.",w,FOCUS).total==1,"Record context")
	expect(Review.query("Recall project memory with 1 result.",w).truncated,"Bounded display")
	expect(Review.query("Review pending impact.",w).has("error"),"No pending edit")
	expect(Review.query("Trace impact of it.",w).has("error"),"No default target")
	expect(Review.query("Trace impact of it up to 2 steps.",w,FOCUS).rows.any(func(x):return x.key=="memory.harbor"),"Decision dependency")
	expect(Review.query("What depends on props.plaque?",w).key=="props.plaque","Question")
	expect(Review.query("Trace impact of props.plaque for 0 steps.",w).has("error"),"Depth bound")
	var prompt=Model.prompt("Retouch this.",w,FOCUS,"writing")
	expect(prompt.contains(notes.mood.text) and prompt.contains(notes.harbor.text) and not prompt.contains(notes.distant.text),"Relevant context only")
	expect(edit(w,'Remember decision huge: "'+"m".repeat(1201)+'"').has("world"),"Keep long decision")
	for wrong in ['Remember decision mood: "Conflict."','Remember decision no about Missing: "No."','Forget decision unknown.','Remember decision no: ""','Confirm decision mood: "Oops."','Watch decision mood.']:
		expect(edit(w,wrong).has("error"),"Reject "+wrong.left(46))
	for bad in [null, [], {"k":[]},{"a":{"text":"","watch":{}}},{"b":{"text":"x","watch":{"props.anchor":"bad"}}},{"c":{"text":"x","watch":{"../../tmp":"b".repeat(64)}}}]:
		var world=w.duplicate()
		world.memory=bad
		expect(W.verify(world).has("world"),"Keep unfamiliar memory data")
	var draft=edit(w,"Color Anchor gold.")
	if not expect(draft.has("world"),str(draft.get("error"))):return
	var x=draft.world
	expect(Review.query("Review continuity.",x).rows[0].kind=="changed","Stale notice")
	expect(Review.query("Review pending impact.",x,{},w).rows.any(func(row):return row.key=="memory.harbor"),"Review impact")
	expect(Review.query("Recall project memory.",x).flagged==1,"Only the targeted note")
	expect(Memory.context(x,"",FOCUS).contains("changed"),"Stale model context")
	var change=edit(x,'Revise decision harbor: "Preserve the brass."')
	expect(change.has("world") and Memory.recall(change.world).flagged==1,"Editing words keeps review state")
	var approved=edit(x,"Confirm decision harbor.")
	expect(approved.has("world") and Memory.recall(approved.world).flagged==0,"Explicit confirmation")
	var dropped=W.apply(w,{"ops":[{"op":"remove","table":"props","id":"anchor"}]})
	if not expect(dropped.has("world"),"No creative veto on removal"):return
	expect(Memory.recall(dropped.world,"harbor").rows[0].kind=="missing","Deleted target is visible")
	expect(edit(dropped.world,"Confirm decision harbor.").has("error"),"Missing watch needs retarget")
	var amended=edit(dropped.world,"Watch decision harbor about props.plaque.")
	expect(amended.has("world") and Memory.recall(amended.world).flagged==0,"Retarget")
	var empty=edit(w,"Forget decision mood.\nForget decision harbor.\nForget decision distant.")
	expect(empty.has("world") and not empty.world.has("memory"),"Remove last note")
	var many=w.duplicate(true)
	for n in 1000:many.memory["intent"+str(n)]={"text":"x".repeat(620),"watch":{}}
	var brief=Memory.context(many,"",FOCUS)
	expect(brief.contains("harbor") and brief.length()<2600,"Bounded context and focus priority")
	var suite="Expect no continuity findings.\nExpect a link from props.plaque to zones.main within 2 steps."
	var ok=await Checks.run(root,w,suite)
	expect(ok.passed,"Stored assertions "+str(ok.get("results","")).left(330))
	var bad=await Checks.run(root,x,suite)
	expect(not bad.passed and bad.results[1].passed,"A failed check leaves unrelated evidence")
	for invalid in ["Rehearse A.\nExpect zone zones.main.","Rehearse B.\nEnd rehearsal.","End rehearsal.","Rehearse A.\nRehearse B.\nEnd rehearsal.","Expect a link from x to y within 0 steps."]:
		expect(Checks.parse(invalid).has("error"),"Malformed CI route")

	var minimal=edit(W.blank(),"""Disable combat, inventory, journal and progression.
Add an empty scene named Track.
Add a portal named Start in Main at (0, 2) to Track at (0, 6).
Add a sign named Speed in Track at (0, 3).
Set the text of Speed to "Lap one".""")
	if not expect(minimal.has("world"),minimal.get("error","Non-narrative fixture")):return
	var auto="""Check the world.
Rehearse Time trial.
Use Start.
Expect zone Track.
Use Speed.
Expect text "Lap one".
End rehearsal.
Expect no continuity findings."""
	var check_suite=await Checks.run(root,minimal.world,auto)
	expect(check_suite.passed and check_suite.results[1].steps==4 and check_suite.results[1].zone=="track","Rehearsal and other checks "+str(check_suite).left(420))
	var red=await Checks.run(root,minimal.world,auto.replace("Lap one","Lap two"))
	expect(not red.passed and red.results.size()==3 and red.results[2].line==8 and red.results[2].passed and red.results[1].reason.contains("step 4"),"Failed route remained local")
	var replay=Review.query("Rehearse Practice.\nUse props.start.\nExpect scene Track.",minimal.world)
	expect(replay.get("passed",false) and replay.steps==2,"Run the same query from Studio")
	expect(Review.query("Color it red.\nShow the map.",minimal.world).is_empty(),"Ordinary commands fall through")
	var tiny=W.blank()
	var cases=edit(tiny,"""For each name in Atlas, Amber, Mine:
Add a sign named {name} at ({n},2).
Remember decision seat{n} about it: "Give {name} a clear label."
End repeat.""")
	if expect(cases.has("world"),cases.get("error","Series memory")):
		expect(cases.world.memory.seat3.watch.keys()==["props.mine"],"Selection follows each loop")
		expect(Review.query("Recall project memory with 2 results.",cases.world).total==3,"Collection")

	var example=W.read_world("res://examples/production/rain_organ.json")
	var test_data=FileAccess.get_file_as_string("res://examples/production/rain_organ.checks.txt")
	if not expect(example.has("world"),"Load optional 243-scene example"):return
	var dry=await Checks.run(root,example.world,test_data)
	if not expect(dry.passed and dry.results.size()==8,"Two long rehearsals and six checks"):return
	expect(dry.results[-1].steps==728 and dry.results[-2].steps==729,"Both routes replayed through the game-check interface")
	var broken=edit(example.world,"Require played121 is true for props.onward120.")
	if not expect(broken.has("world"),"Keep deliberate self-lock editable"):return
	var lost=await Checks.run(root,broken.world,test_data)
	expect(not lost.passed and not lost.results[3].passed and not lost.results[-1].passed and not lost.results[-2].passed,"Review and both rehearsals detect stranded player")
	expect(lost.results[-1].zone=="reed120" and lost.results[-2].zone=="reed120","First broken scene")

