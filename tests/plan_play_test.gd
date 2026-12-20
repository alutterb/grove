extends SceneTree
## The fixture starts from an empty sky, with all four genre modules disabled.
## Independent playthroughs exercise the real controller in a separate engine.
const Store=preload("res://addons/grove/workspace.gd")
const Brief=preload("res://addons/grove/brief.gd")
const Play=preload("res://addons/grove/plan_play.gd")
const Explorer=preload("res://addons/grove/explorer.gd")
const Migration=preload("res://runtime/migration.gd")
const SAMPLE="""Disable inventory, journal, combat and progression.
Link Main (oasis) to Pier (industrial) to Hill (desert).
Add a blue lantern named Dawn in Main at (0, 1).
Add a red console named Bell in Pier at (0, 1).
Add a sphere named Sun in Hill at (0, 1).
To finish, use Dawn then use Bell then use Sun then enter Main."""
var checks=0
var failures=0
var prompts=0
var result={}

func _initialize(): call_deferred("_run")

func expect(ok:bool,message:String)->bool:
	checks+=1
	if not ok:
		failures+=1
		printerr("FAILED: ",message)
	return ok

func _private()->Array:
	var dirs=[]
	for file in DirAccess.get_directories_at("user://"):
		if file.begins_with("grove-play-"): dirs.append(file)
	return dirs

func _stop()->bool:
	prompts+=1
	return prompts>4

func _later(w:Dictionary):
	await process_frame
	w.title="A different proposal"

func _run():
	var old_dirs=_private()
	var file=FileAccess.get_sha256(Store.WORLD)
	var proposal=Brief.compile(SAMPLE,Store.blank())
	if not expect(proposal.has("world"),proposal.get("error","compile the trip")):
		quit(1)
		return
	var w=proposal.world
	w.saves={"autosaves":1,"interval":5}
	var slot="user://grove_"+Migration.fingerprint(w)+"_auto1.json"
	var saved=FileAccess.get_sha256(slot) if FileAccess.file_exists(slot) else ""
	var clean=Store.encode(w)
	for args in [["../goal",90],["missing",90],["finish",0],["goal.finish",121],["finish\n--report",10]]:
		var bad=await Play.run(root,w,args[0],args[1])
		expect(not bad.passed and bad.reason and bad.ticks==0 and bad.events.is_empty(),"Reject missing objective or invalid duration")
	var immediate=await Play.run(root,w,"finish",90,func():return true)
	expect(not immediate.passed and "cancel" in immediate.reason,"Early cancellation")
	var stopped=await Play.run(root,w,"finish",90,_stop)
	expect(not stopped.passed and "cancel" in stopped.reason and prompts>=5,"Cancellation with a running worker")
	var modified=w.duplicate(true)
	_later(modified)
	var stale=await Play.run(root,modified,"finish",1)
	expect(not stale.passed and "changed" in stale.reason,"Discard success or failure after draft changes")
	var short=await Play.run(root,w,"finish",1)
	expect(not short.passed and short.reason=="Time budget exhausted" and short.ticks==60,"Bound simulation and release controls · "+str(short.reason))
	var first_frame=Engine.get_process_frames()
	var a=await Play.run(root,w,"finish",90)
	if expect(a.passed,"Trip · "+a.reason):
		expect(a.objective=="goal.finish" and a.world_hash==clean.sha256_text(),"Exact tested draft hash and goal")
		expect(a.ticks>300 and a.ticks<=5400 and a.legs>0 and a.meters>12 and a.shape_queries>0,"Walking and physics")
		expect(Engine.get_process_frames()>first_frame and a.input_changes>12 and not a.has("inputs"),"Asynchronous playback and compact result")
		expect(not Input.is_key_pressed(KEY_UP) and not Input.is_key_pressed(KEY_E),"No input reached the editor")
		expect(a.events.size()==7 and a.actions.size()==7,"Every interaction has before/after evidence")
		var locations=[]
		for event in a.events: locations.append(event.end.zone)
		expect(locations==["main","pier","pier","hill","hill","pier","main"],"Three zones and a return")
		result={"ticks":a.ticks,"events":a.events.size(),"meters":a.meters,"legs":a.legs,"zones":locations,"input_changes":a.input_changes,"hash":a.world_hash}
		expect(a.engine==Engine.get_version_info().string and a.signature.length()==64,"Bound engine and trace")
	var slot_after=FileAccess.get_sha256(slot) if FileAccess.file_exists(slot) else ""
	expect(saved==slot_after and Store.encode(w)==clean,"No writes to player saves or source")
	var paged=Brief.compile("Enable world partitioning. Set partition size to 32 meters. Cache 4 world pages.",w)
	if expect(paged.has("world"),paged.get("error","partitioned world")):
		var b=await Play.run(root,paged.world,"goal.finish")
		if expect(b.passed,"Partitioned run · "+b.reason):
			expect(b.has("partition") and b.world_hash!=a.world_hash and b.events.size()==a.events.size(),"Temporary pages used, same path")
	var salt=Brief.compile(FileAccess.get_file_as_string("res://examples/salt_line.brief.txt"),Store.blank())
	var quest=await Play.run(root,salt.world,"low_water.done")
	if expect(quest.passed,"Quest stage · "+quest.reason):
		expect(quest.objective=="low_water.done" and quest.events.any(func(e):return e.action.kind=="choose"),"Quest dialogue via keyboard")
		result.quest_actions=quest.events.size()
	var blocked=Store.blank()
	blocked.goals={"finish":{"name":"Finish","steps":[{"on":"interact","target":"beacon","label":"Use the Beacon"}]}}
	blocked.props={"beacon":{"name":"Beacon","kind":"console","pos":[0,0],"zone":"main"}}
	for i in 4:
		blocked.props["wall_"+str(i)]={"name":"Wall","kind":"wall","zone":"main","pos":[[0,2],[2,0],[0,-2],[-2,0]][i],"yaw":90*i,"scale":1.3}
	expect(Explorer.explore(blocked).actions.has("goal.finish"),"Sealed console appears reachable logically")
	var miss=await Play.run(root,blocked,"finish")
	expect(not miss.passed and "physical route" in miss.reason and miss.meters==0,"Respect collisions · "+miss.reason)
	result.blocked=miss.reason
	var opened=blocked.duplicate(true)
	opened.props.erase("wall_0")
	var hit=await Play.run(root,opened,"finish")
	expect(hit.passed and hit.world_hash!=miss.world_hash and hit.meters>0,"Recheck the actual revised draft · "+hit.reason)
	_evidence(opened,hit)
	expect(_private()==old_dirs,"Private runs and save folders removed")
	expect(FileAccess.get_sha256(Store.WORLD)==file,"No change to project file")
	print("PLAN_PLAY ",JSON.stringify(result))
	print("Draft playtest · %d checks, %d failures"%[checks,failures])
	quit(int(failures>0))

func _evidence(w:Dictionary,hit:Dictionary):
	if not hit.passed:return
	var job=Play.new()
	job._draft=w
	job._objective=hit.objective
	job._hash=hit.world_hash
	job._seconds=90
	job._token="test"
	var forged=hit.duplicate(true)
	forged.nonce=job._token
	forged.inputs=[]
	for change in [{"nonce":"bad"},{"world_hash":"another draft"},{"engine":"4.0"},{"format":99},{"objective":"goal.fake"},{"instruction":"Complete another goal"},{"ticks":5600},{"signature":"fake"}]:
		var record=forged.duplicate(true)
		record.merge(change,true)
		expect(not job._inspect(record,0).passed,"Reject detached evidence · "+str(change.keys()))
	expect(not job._inspect(forged,1).passed,"A failed process cannot report success")
	forged.signature=JSON.stringify([true,"",forged.events,forged.inputs]).sha256_text()
	expect(not job._inspect(forged,0).passed,"Even a consistent trace cannot certify an interaction without input")
