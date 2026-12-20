extends "res://docs/measurements/plan_trials.gd"
## Sealed English challenges. See PLAN_LIVE.md for adjudication.
const CHALLENGES=[
	'I want to explore two new places. In Meadow, light a purple lantern. In Quay, activate a gold console. Bring me back to Main. Call the trip "Evening Watch".',
	'Keep all existing records unchanged. Route through Main to Gallery to Mill. Add a sign named Notice in Gallery at (4, 0). Add a crate named Pallet in Mill at (-4, 0). Add an actor named Sylvie in Main at (2, 1). Add a key named Bobbin. Add a pickup named Bundle in Mill at (1, 1) for 1 Bobbin. Give Sylvie a fetch quest called Linen Run for 1 Bobbin and reward 17 xp. For Notice, ask writing to set the text to "Follow the river to the mill.". For Pallet, ask textures to set the texture to wood.',
	'Keep props.copper unchanged. Place a red console called Oriole in Main. For Marker, ask textures to set the texture to brick.'
]
const LIVE_SEAL="f3721ebb333b6c2d92ad7d70f69cd2c1869455d468d105a58e024161fd8459f9"
const ALLOWED=[
	["zones.meadow","zones.quay","props.main_to_meadow","props.meadow_to_main","props.meadow_to_quay","props.quay_to_meadow","props.meadow_lantern","props.quay_console","goals.evening_watch"],
	["zones.gallery","zones.mill","props.main_to_gallery","props.gallery_to_main","props.gallery_to_mill","props.mill_to_gallery","props.notice","props.pallet","actors.sylvie","items.bobbin","props.bundle","quests.linen_run","dialogue.sylvie_intro","dialogue.linen_run_thanks"]
]
class Meter:
	extends "res://addons/grove/model.gd"
	var calls=[]
	func _ask(cfg:Dictionary,model_override:String,query:String)->Dictionary:
		var t=Time.get_ticks_msec()
		var reply=await super._ask(cfg,model_override,query)
		calls.append({"model":model_override,"ms":Time.get_ticks_msec()-t,"response":str(reply.get("raw",reply.get("error",""))).left(512)})
		return reply

func audit(case:int,original:Dictionary,r:Dictionary):
	var w=r.world
	var p=r.planning
	current.draft=Store.encode(w).sha256_text()
	judge(p.assisted and p.source_hash==Store.encode(original).sha256_text(),"Model-assisted plan and correct starting revision")
	judge(Store.apply(original,r.plan).get("world")==w,"Reproduce proposal from operations")
	var allowed=ALLOWED[case].duplicate()
	allowed.sort()
	var actual=[]
	for d in Store.compare(original,w):
		judge(d.field=="Add","Unauthorized change to "+d.record)
		actual.append(d.record)
	actual.sort()
	judge(allowed==actual,"Only expected new records")
	current.repairs=r.repairs
	current.specialists=p.specialist_calls
	current.roles=[]
	for task in r.tasks:
		if task.role not in current.roles:current.roles.append(task.role)
	var key=["goal.evening_watch","linen_run.done"][case]
	if case==0:
		prop(w,"meadow_lantern","meadow","lantern","#8644c9")
		prop(w,"quay_console","quay","console","#e9b658")
		steps(w,"evening_watch",["interact.meadow_lantern","interact.quay_console","enter.main"])
		judge(p.specialist_calls==0 and current.calls.size()>=1,"Prose director received a real request")
	else:
		judge(p.specialist_calls>=2 and current.calls.size()>=2 and "writing" in current.roles and "textures" in current.roles,"Live writing and texture delegation")
		judge(w.props.get("notice",{}).get("text")=="Follow the river to the mill.","Exact quotation")
		judge(w.props.get("pallet",{}).get("texture")=="wood","Wood material")
		judge(w.props.get("bundle",{}).get("item")=="bobbin" and w.props.bundle.zone=="mill","Supply in Mill")
		judge(not r.repairs.is_empty(),"Report the return route repair")
	var logic=Explorer.explore(w)
	judge(not logic.truncated and "goal.read" in logic.paths and "goal.evening_watch" in logic.paths,"Original project and prior goal remain reachable")
	var actions=logic.actions.get(key,[])
	var replay=Explorer.replay(w,actions)
	judge(actions.size()>0 and replay.has("data"),"Independent replay")
	if case==1 and replay.has("data"):
		judge(replay.data.xp==17 and replay.data.quests.get("linen_run")=="done","Exact delivery and XP")
	judge(p.trials.size()==1,"Exactly one new physical test")
	for t in p.trials:
		judge(t.passed and t.objective==key and t.world_hash==current.draft and t.ticks>0 and t.meters>0,"Completed draft with player")

func live(case:int,db,client,name):
	var original=db.world.duplicate(true)
	var rev=db.revision
	var start=Time.get_ticks_msec()
	client.calls=[]
	var r=await Planner.prepare(CHALLENGES[case],db.world,{},client,name,Callable(),root)
	current.elapsed_ms=Time.get_ticks_msec()-start
	current.calls=client.calls
	current.diagnostic=r.get("error","")
	current.held=r.has("error") or r.get("planning",{}).get("blocked",false)
	current.before=Store.encode(original).sha256_text()
	for t in r.get("planning",{}).get("trials",[]):
		current.traces.append({"objective":t.objective,"passed":t.passed,"reason":t.reason,"meters":t.meters,"ticks":t.ticks})
	judge(db.world==original and db.revision==rev and FileAccess.get_sha256(db.path)==rev,"Preview only")
	if case==2:
		judge(current.held and "Several records" in current.diagnostic and current.calls.is_empty(),"Ambiguity intercepted before model call")
	elif judge(not current.held and r.has("world"),"Expected a verified plan"):
		audit(case,original,r)
		if current.issues.is_empty():
			judge(db.commit(r.world,rev)=="","Simulated approval")
			judge(db.open()=="" and db.world==Store.parse(Store.encode(r.world)),"Reopened candidate")

func run():
	var args=OS.get_cmdline_user_args()
	if args.size()!=2 or args[0]!="--live" or not args[1].ends_with(".gguf") or "\n".join(CHALLENGES).sha256_text()!=LIVE_SEAL:
		printerr("Use -- --live model.gguf and the original challenge text.")
		quit(2)
		return
	var origin=Time.get_ticks_msec()
	current={"issues":[]}
	var prior=established()
	if faults:
		printerr(current.issues)
		quit(1)
		return
	var client=Meter.new()
	root.add_child(client)
	var first={}
	for n in 2:
		var f=Walk.stage_design(prior)
		if not f.has("path"):
			quit(2)
			return
		var db=Store.new(f.path)
		if db.open()!="":
			quit(2)
			return
		for i in 3:
			current={"pass":n+1,"case":["prose","specialists","ambiguity"][i],"issues":[],"traces":[]}
			await live(i,db,client,args[1])
			var fingerprint=[current.held,current.get("draft",""),current.before]
			if n==0:first[i]=fingerprint
			else:judge(first[i]==fingerprint,"Decision and world reproducible")
			current.ok=current.issues.is_empty()
			outcomes.append(current)
			print("Trial ",n+1," · ",current.case," · ",current.ok," · ",current.issues," · ",current.diagnostic.left(120))
		judge(Walk.release_design(f.folder),"Clean up")
	client.queue_free()
	print("PLAN_LIVE ",JSON.stringify({"cases_sha256":LIVE_SEAL,"cases":3,"repeats":2,"model":args[1],"rows":outcomes,"checks":checks,"failures":faults,"history_edits":HISTORY,"elapsed_ms":Time.get_ticks_msec()-origin}))
	quit(int(faults>0))
