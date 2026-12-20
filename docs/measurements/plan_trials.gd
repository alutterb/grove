extends SceneTree
## Independent CP05I challenge. Hash only the literal paragraphs below, joined
## with a single LF and no trailing newline. Never rewrite prompts after grading.
const CASES=[
	'Build a one-way route from Main through Dunes (desert) to Foundry (industrial). Place a gold lantern called Sandglass in Dunes. Put a green console called Loom in Foundry. To complete Noon Bell, light Sandglass, activate Loom and return to Main.',
	'Add a goal named Sound Check: use Tuner then enter Booth then use Fader. Set the text of Score to "Softly. Wait for the cue." Add a sign named Score in Main at (-4, 1). Add a blue console named Tuner in Main at (2, 0). Place a red console called Fader in Booth. Link Main to Booth (industrial).',
	'Keep props.copper unchanged. Route through Main to Canal (oasis) to Printshop (industrial). Add an actor named Lou in Main at (-2, 1). Add a key named Stencil. Add a pickup named Parcel in Printshop at (1, 1) for 1 Stencil. Give Lou a fetch quest called Second Edition for 1 Stencil and reward 12 xp.',
	'Keep props.copper unchanged. Link Main to Nursery (oasis). Add a gold sphere named Seed in Main at (2, 1). Add a goal named Sprout: use Seed. Unlock main_to_nursery after Sprout. Put a blue lantern called Dew in Nursery. Add a goal named Watering: enter Nursery then use Dew.',
	'Place a blue lantern called June in Main. Color Marker red.',
	'Keep props.copper unchanged. Place a red sphere called Sun in Main. Color Copper blue.',
	'Link Main to Vault. Require keycard is true for main_to_vault. Add a goal named Escape: enter Vault.',
	'Place a green lantern called Elm in Main. Let every surface compose a different four-part harmony when rain hits it.',
	'Link Main to Weir. Add a goal named Reflection: use Phantom then enter Weir.'
]
const SEAL="d540445a714cb2c20c06cdaf527be71534cc22efcb04d21e4a828c1e13d0301a"
const FAMILIES=["return","forward","delivery","gate","ambiguous","protected","locked","unsupported","missing"]
const OBJECTIVES=[["goal.noon_bell"],["goal.sound_check"],["second_edition.done"],["goal.sprout","goal.watering"]]
const NEW_RECORDS=[
	["zones.dunes","zones.foundry","props.main_to_dunes","props.dunes_to_foundry","props.foundry_to_dunes","props.dunes_to_main","props.sandglass","props.loom","goals.noon_bell"],
	["zones.booth","props.main_to_booth","props.booth_to_main","props.tuner","props.fader","props.score","goals.sound_check"],
	["zones.canal","zones.printshop","props.main_to_canal","props.canal_to_printshop","props.printshop_to_canal","props.canal_to_main","actors.lou","items.stencil","props.parcel","quests.second_edition","dialogue.lou_intro","dialogue.second_edition_thanks"],
	["zones.nursery","props.main_to_nursery","props.nursery_to_main","props.seed","props.dew","goals.sprout","goals.watering"]
]
const Store=preload("res://addons/grove/workspace.gd")
const Planner=preload("res://addons/grove/planner.gd")
const English=preload("res://addons/grove/english.gd")
const Explorer=preload("res://addons/grove/explorer.gd")
const Walk=preload("res://tools/walkthrough.gd")
const HISTORY=28
const REPEATS=2
var current={}
var outcomes=[]
var checks=0
var faults=0

func judge(value,label:String):
	checks+=1
	if not value:
		current.issues.append(label)
		faults+=1
	return value

func fixture()->Dictionary:
	# Existing reachable areas, two deliberately duplicate display names, a legacy
	# goal with world links, and a protected sign. This fixture is not a sample.
	var w=Store.blank()
	w.title="Gallery of papers"
	w.partition={"size":8,"page_kib":64}
	w.props.copper={"name":"Copper","kind":"sign","zone":"main","pos":[11,3],"text":"Old edition. Stay open.","color":"#eb8438"}
	w.goals={"read":{"name":"Read","steps":[{"on":"interact","target":"copper","label":"Look at Copper"}]}}
	var prev="main"
	for j in 8:
		var id="gallery_"+str(j)
		w.zones[id]={"name":"Gallery "+str(j),"style":"empty"}
		w.props["out_"+str(j)]={"kind":"portal","zone":prev,"name":"Next exhibit","pos":[-12,8],"to":id,"arrival":[0,4]}
		w.props["in_"+str(j)]={"kind":"portal","zone":id,"name":"Previous exhibit","pos":[12,8],"to":prev,"arrival":[-9,8]}
		for i in 36:
			var tag="row_%d_%d"%[j,i]
			var title="Marker" if i==0 and j<2 else "Print %d, %d"%[j,i]
			w.props[tag]={"kind":"sign","zone":id,"name":title,"text":"Catalogue entry "+tag,"pos":[i%6*4-10,-2-floori(i/6.0)*4]}
		prev=id
	return w

func established()->Dictionary:
	var staged=Walk.stage_design(fixture())
	if not judge(staged.has("path"),str(staged.get("error","Could not stage history"))):return {}
	var db=Store.new(staged.path)
	var valid=judge(db.open()=="","Open old project")
	var revisions={db.revision:true}
	if valid:
		for turn in HISTORY:
			var words='Set the text of props.row_%d_%d to "Restored print %d."' % [turn%8,turn+1,turn]
			var change=Store.apply(db.world,English.plan(words,db.world))
			if not judge("world" in change,"Historical request "+str(change.get("error",""))):break
			if not judge(db.commit(change.world,db.revision)=="","Commit "+str(turn)):break
			revisions[db.revision]=true
		judge(revisions.size()==HISTORY+1 and db.history.size()==Store.LIMIT,"Distinct revisions beyond history cap")
	var reopened=Store.read_world(staged.path)
	judge(reopened.get("world")==db.world,"Reopen long project")
	judge(Walk.release_design(staged.folder),"Release long project")
	return reopened.get("world",{})

func steps(w:Dictionary,id:String,want:Array):
	var observed=[]
	for s in w.get("goals",{}).get(id,{}).get("steps",[]):
		observed.append(s.on+"."+s.target)
	judge(observed==want,"Ordered targets for "+id)

func prop(w:Dictionary,id:String,zone:String,kind:String,paint:String):
	var o=w.props.get(id,{})
	judge([o.get("zone"),o.get("kind"),o.get("color")]==[zone,kind,paint],"Placement and medium of "+id)

func meaning(case:int,before:Dictionary,w:Dictionary,r:Dictionary):
	var adds=[]
	for c in Store.compare(before,w):
		judge(c.field=="Add","Only additions allowed, found "+c.record+"."+c.field)
		adds.append(c.record)
	adds.sort()
	var expected=NEW_RECORDS[case].duplicate()
	expected.sort()
	judge(adds==expected,"All and only requested records")
	var seen={}
	for s in r.get("tasks",[]): seen[s.role]=true
	current.roles=seen.keys()
	judge(seen.size()>=2,"More than one specialist")
	var repair=r.get("repairs",[])
	current.repairs=repair.size()
	if case in [0,2]:judge(not repair.is_empty(),"Report recovery of the missing way back")
	if not judge(not Store.verify(w).has("error"),"World schema"):return
	match case:
		0:
			prop(w,"sandglass","dunes","lantern","#e9b658")
			prop(w,"loom","foundry","console","#509759")
			judge(w.zones.get("dunes",{}).get("style")=="desert" and w.zones.get("foundry",{}).get("style")=="industrial","Location styles")
			steps(w,"noon_bell",["interact.sandglass","interact.loom","enter.main"])
		1:
			prop(w,"tuner","main","console","#3077cc")
			prop(w,"fader","booth","console","#cd4135")
			judge(w.props.get("score",{}).get("text")=="Softly. Wait for the cue.","Quoted punctuation preserved")
			steps(w,"sound_check",["interact.tuner","enter.booth","interact.fader"])
		2:
			var parcel=w.props.get("parcel",{})
			judge(parcel.get("item")=="stencil" and parcel.get("zone")=="printshop" and parcel.get("count",1)==1,"Required supply")
			var choices=w.dialogue.get("lou_intro",{}).get("choices",[])
			judge(w.actors.get("lou",{}).get("dialogue")=="lou_intro" and choices.size()==2,"Conversation and two choices")
			judge(choices.any(func(c):return c.get("effects",{}).get("xp")==12 and c.effects.get("items",{}).get("stencil")==-1),"Delivery and payout")
		3:
			prop(w,"seed","main","sphere","#e9b658")
			prop(w,"dew","nursery","lantern","#3077cc")
			steps(w,"sprout",["interact.seed"])
			steps(w,"watering",["enter.nursery","interact.dew"])
			var flag=w.goals.get("sprout",{}).get("effects",{}).get("flags",{}).get("solved_sprout")
			var gate=w.props.get("main_to_nursery",{}).get("requires",{}).get("flags",{}).get("solved_sprout")
			judge(flag==true and gate==true,"Directed gate and prerequisite flag")
	var report=Explorer.explore(w)
	judge(not report.truncated and (case<2 or "goal.read" in report.paths),"Legacy objective still reachable")
	for target in OBJECTIVES[case]:
		var trace=report.actions.get(target,[])
		var replay=Explorer.replay(w,trace)
		judge(not trace.is_empty() and not replay.get("error",""),"Fresh logical replay "+target)
		if target=="second_edition.done" and replay.has("data"):
			judge(replay.data.quests.get("second_edition")=="done" and replay.data.xp==12,"Delivery reaches its paid end")
		if target=="goal.watering":
			judge(trace.size()>=3 and trace.front().id=="seed","Prerequisite really occurs first")

func physical(case:int,planning:Dictionary,hash:String):
	var verified=[]
	for trial in planning.get("trials",[]):
		var label=trial.get("objective","")
		var ok=trial.get("passed",false) and trial.get("ticks",0)>0 and trial.get("meters",0)>0
		current.traces.append({"objective":label,"ticks":trial.get("ticks",0),"meters":trial.get("meters",0),"passed":trial.get("passed",false),"reason":trial.get("reason","")})
		judge(ok,"Nontrivial Godot controls passed for "+label)
		judge(trial.get("world_hash")==hash,"Physical witness uses candidate revision")
		if ok:verified.append(label)
	for target in OBJECTIVES[case]:judge(target in verified,"No successful live run of "+target)

func adoption(db,w:Dictionary):
	# JSON numbers reload as floats, even when authors entered whole values.
	# Round-trip only the expected post-commit dictionary for disk comparisons.
	var persisted=Store.parse(Store.encode(w))
	var original=db.world.duplicate(true)
	var rev=db.revision
	if not judge(db.commit(w,rev)=="","Fresh commit"):return
	judge(db.revision!=rev and db.history.size()==1,"Exactly one history step")
	judge(Store.read_world(db.path).get("world")==persisted,"Independently reopened result")
	judge(db.travel(true)=="" and db.world==original,"Undo restores original records")
	judge(db.travel(false)=="" and db.world==(persisted if w.has("partition") else w),"Redo restores draft")
	judge(not db.commit(original,rev).is_empty(),"Stale revision denied")
	judge(Store.read_world(db.path).get("world")==persisted,"Rejected stale save was inert")
	current.history=true

func challenge(case:int,w:Dictionary):
	var staged=Walk.stage_design(w)
	if not judge("path" in staged,"Private trial "+str(staged.get("error",""))):return
	var db=Store.new(staged.path)
	if judge(db.open()=="","Fresh case"):
		var revision=db.revision
		# Compare against the actual in-memory input after the initial reopen.
		var source=db.world.duplicate(true)
		var before=Store.encode(db.world)
		var r=await Planner.prepare(CASES[case],db.world,{},null,"",Callable(),root)
		var blocked=r.has("error") or r.get("planning",{}).get("blocked",false)
		current.held=blocked
		current.diagnostic=str(r.get("error","")).left(260)
		judge(Store.encode(db.world)==before and db.revision==revision and db.history.is_empty(),"Preview preserves input")
		judge(FileAccess.get_sha256(staged.path)==revision and Store.read_world(staged.path).get("world")==source,"Preview preserves disk")
		if case>=4:
			judge(blocked,"Unsafe or unsupported request must stop")
		elif judge(not blocked and r.has_all(["world","plan","planning"]),"Candidate missing or blocked"):
			current.draft=Store.encode(r.world).sha256_text()
			judge(Store.apply(source,r.plan).get("world")==r.world,"Operation replay matches proposal")
			meaning(case,source,r.world,r)
			physical(case,r.planning,current.draft)
			if current.issues.is_empty():adoption(db,r.world)
		if case<4 and blocked and r.has("planning"):
			for tr in r.planning.get("trials",[]):
				current.traces.append({"objective":tr.get("objective",""),"reason":tr.get("reason",""),"passed":tr.get("passed",false)})
	judge(Walk.release_design(staged.folder),"Release case")

func _init():run.call_deferred()
func run():
	var started=Time.get_ticks_msec()
	current={"issues":[]}
	if not judge("\n".join(CASES).sha256_text()==SEAL,"Challenge paragraphs changed"):quit(1);return
	var prior=established()
	if faults:
		printerr("Fixture invalid ",current.issues)
		quit(1)
		return
	var first={}
	for pass_id in REPEATS:
		for case in CASES.size():
			current={"case":FAMILIES[case],"pass":pass_id+1,"issues":[],"traces":[]}
			await challenge(case,prior if case in [2,3,4,5] else Store.blank())
			var outcome=[current.get("held"),current.get("draft",""),current.issues.duplicate()]
			if pass_id==0:first[case]=outcome
			else:judge(first[case]==outcome,"Repeat outcome differs")
			current.ok=current.issues.is_empty()
			outcomes.append(current)
			print("Case ",case+1," · ",pass_id+1," · ",current.ok," · ",current.issues)
	var hits=outcomes.filter(func(o):return o.ok).size()
	var bundle={"cases_sha256":SEAL,"cases":CASES.size(),"repeats":REPEATS,"history_edits":HISTORY,"previous_zones":prior.zones.size(),"previous_props":prior.props.size(),"checks":checks,"failures":faults,"passed_cases":hits,"elapsed_ms":Time.get_ticks_msec()-started,"rows":outcomes}
	print("PLAN_TRIALS ",JSON.stringify(bundle))
	quit(int(faults>0))
