extends SceneTree
const Store=preload("res://addons/grove/workspace.gd")
const Graph=preload("res://addons/grove/graph.gd")
const English=preload("res://addons/grove/english.gd")
const Brief=preload("res://addons/grove/brief.gd")
const Model=preload("res://addons/grove/model.gd")
const Campaign=preload("res://addons/grove/campaign.gd")
const Parts=preload("res://runtime/partitions.gd")
const COMMANDS=[
	"Enable world partitioning",
	"Set partition size to 48 meters",
	"Cache 12 world pages",
	"Prefetch 2 partition rings",
	"Set the page budget to 256 KiB"
]
const REQUESTS=[
	"Each world partition should be 48 meters wide.",
	"Keep 12 world pages in memory.",
	"Read ahead by 2 partition rings.",
	"Limit the data in a page to 256 KiB."
]
var checks=0
var failures=0

class Replies:
	extends "res://addons/grove/model.gd"
	var commands=[]
	var queries=[]
	func _ask(_cfg:Dictionary,_model:String,query:String)->Dictionary:
		queries.append(query)
		if commands.is_empty(): return {"error":"Unexpected request."}
		var reply=commands.pop_front()
		return {"raw":JSON.stringify({"command":reply} if reply is String else reply)}

func expect(ok:bool,label:String):
	checks+=1
	if not ok:
		failures+=1
		printerr("FAILED ",label)

func _init(): call_deferred("_run")

func _edit(w:Dictionary,commands:String)->Dictionary:
	return Store.apply(w,English.plan(commands,w))

func _run():
	var blank=Store.blank()
	var first=Brief.compile("Partition the world.",blank)
	if first.has("error"):
		printerr(first.error)
		quit(1)
		return
	expect(Parts.config(first.world)==Parts.DEFAULTS and first.world.has("partition"),"default controls")
	expect(not Brief.is_blank(first.world),"a partition-only project is an authored world")
	expect(not blank.has("partition") and not first.world.has("simulation"),"no implicit streaming or source edits")
	var target=blank.duplicate(true)
	target.partition={"size":48,"cache":12,"prefetch":2,"page_kib":256}
	var english=_edit(blank,"\n".join(COMMANDS))
	var brief=Brief.compile(". ".join(COMMANDS)+".",blank)
	expect(english.get("world")==target,str(english.get("error","full English batch")))
	expect(brief.get("world")==target,str(brief.get("error","full Brief")))
	expect(brief.get("tasks",[]).size()==1 and brief.tasks[0].role=="partition","brief attribution")
	expect(_edit(target,"Disable world partitioning").get("world")==blank,"single document")
	expect(_edit(target,"Disable partitioning\nCache 3 world pages").get("world",{}).get("partition")=={"cache":3},"clean reset within a batch")
	var shown=target.duplicate(true)
	shown.partition.monitor=true
	var hidden=target.duplicate(true)
	hidden.partition.monitor=false
	expect(not Parts.config(first.world).get("monitor",false),"monitor hidden by default")
	expect(_edit(blank,"Hide partition stats").has("error"),"hide cannot activate storage")
	for line in ["Show partition stats","Show the partition monitor","Display the world partition statistics","Turn the partition overlay on"]:
		expect(Model.role_for(line)=="partition","monitor routing "+line)
		expect(_edit(target,line).get("world")==shown,"show preserves controls "+line)
		expect(Brief.compile(line+".",target).get("world")==shown,"brief "+line)
	for line in ["Hide partition stats","Disable the partition monitor","Turn off the world partition statistics","Switch the partition overlay off"]:
		expect(Model.role_for(line)=="partition","monitor routing "+line)
		expect(_edit(shown,line).get("world")==hidden,"hide preserves controls "+line)
		expect(Brief.compile(line+".",shown).get("world")==hidden,"brief "+line)
	expect(_edit(target,"Turn on partitioning").get("world")==target,"enabling preserves settings")
	expect(_edit(blank,"Use 48-metre partitions\nSet the partition cache to 12 pages\nPrefetch 2 rings of partitions\nLimit each page to 256 KiB").get("world")==target,"alternate phrasings")
	for command in ["Turn world partitioning on","Switch world partitioning off","Split my world into 16-meter regions","Use 48-metre partitions","Use an 8-page cache","Use a 4-page partition cache","Prefetch 2 rings of world partitions","Disable partition prefetching","Set page limit to 1024 KiB"]:
		expect(Model.role_for(command)=="partition","storage intent "+command)
		expect(_edit(blank,command).has("world"),"alternative command "+command)
	var scene=Brief.compile("Enable streaming. Set cell size to 16 meters. Prefetch 3 rings. Build a gallery named Loft at (0, -10). Add a partition across Loft.",blank)
	if not scene.has("world"):
		printerr(scene.error)
		quit(1)
		return
	var w=scene.world
	var before=w.duplicate(true)
	var expected=w.duplicate(true)
	expected.partition=target.partition
	var mixed=_edit(w,"\n".join(COMMANDS))
	expect(mixed.get("world")==expected,"streaming and room partition unaffected")
	expect(Model.role_for("Add a partition across Loft",{"table":"props","id":"loft"})=="architecture","room partition routing")
	expect(Model.role_for("Prefetch 2 rings")=="simulation","model streaming routes independently")
	expect(Model.role_for('Make Loft say "Disable world partitioning"')=="writing","quoted words stay in dialogue")
	for entry in [["Set partition size to %d m",8,256],["Cache %d world pages",1,64],["Prefetch %d partition rings",0,4],["Set page budget to %d KiB",64,4096]]:
		for n in [entry[1],entry[2]]: expect(_edit(w,entry[0]%n).has("world"),entry[0]%n)
		for n in [entry[1]-1,entry[2]+1]: expect(_edit(w,entry[0]%n).has("error"),"reject "+entry[0]%n)
	for bad in ["Set page budget to 128 MB","Cache 2.9 world pages","Partition the world into /tmp/area","Set partition size to 10 ft","Use -32 meter partitions","Prefetch 1.25 partition rings"]:
		expect(_edit(w,bad).has("error"),"reject "+bad)
	for bad in [false,null,[],{"directory":"../other"},{"cache":false},{"prefetch":2.5},{"size":INF},{"page_kib":0},{"monitor":1},{"monitor":"yes"}]:
		var trial=blank.duplicate()
		trial.partition=bad
		expect(not Graph.errors(trial).is_empty(),"schema "+str(bad))
	var scope={"table":"zones","id":"main"}
	var role="partition"
	expect(not Model._config(role).has("error"),"partition role configured")
	for line in COMMANDS+["Partition the world","Disable world partitioning","Set the world page cache to 12 pages","Use 32 meter partitions"]:
		expect(Model.role_for(line,scope)==role,"route "+line)
		var plan=Campaign.compile({"command":line},w,scope,role)
		expect(not plan.has("error") and not Model.authorize(plan,role) and not Model.check_scope(plan,scope,w,role),"restricted scope "+line)
		expect(Model.authorize(plan,"simulation")!="","isolate from simulation")
		expect(Store.apply(w,plan).get("world")==_edit(w,line).get("world"),"equivalent "+line)
	expect(Model.authorize(English.plan("Enable streaming",w),role)!="","cannot change streaming")
	for bad in [{"command":"Rename Main to Loft"},{"command":"Cache 3 world pages\nEnable combat"},{"command":"Disable streaming"},{"command":"Cache 8 world pages","op":"remove"},{"ops":[]},{"command":"Add an actor named Val at (1, 2)"}]:
		expect("error" in Campaign.compile(bad,w,{},role),"reject unrelated or compound reply")
	var external=Model.prompt("Cache 3 world pages",expected,scope)
	expect('"cache":12' in external and '"partition"' in external and "Loft" not in external,"external prompt is settings only")
	var stub=Replies.new()
	root.add_child(stub)
	var requests=[]
	for request in REQUESTS:
		expect(Model.role_for(request)=="partition","free-form intent "+request)
		requests.append("@partition world: "+request)
	stub.commands=COMMANDS.slice(1)
	var team=await Brief.team("\n".join(requests),w,{},stub)
	expect(team.get("world")==expected,str(team.get("error","independent controls compose")))
	expect(Store.apply(w,team.get("plan",{})).get("world")==expected,"exact replay")
	expect(stub.queries.size()==4,"one request per control")
	for q in stub.queries: expect("Loft" not in q and "command" in q,"keep geometry out of model context")
	var conflict="@partition world: Cache 4 pages.\n@partition world: Cache 5 pages."
	for rule in ["","first","last"]:
		stub.commands=["Cache 4 pages","Cache 5 pages"]
		var reply=await Brief.team(conflict+("\nKeep the "+rule+" proposal for partition.cache." if rule else ""),w,{},stub)
		if not rule: expect("partition.cache" in reply.get("error",""),"unresolved conflict")
		else: expect(reply.get("world",{}).get("partition",{}).get("cache")== (4 if rule=="first" else 5),"respect "+rule+" choice")
	stub.commands=["Enable world partitioning","Cache 9 pages","Disable world partitioning"]
	var reset=await Brief.team("@partition world: Enable.\n@partition world: Increase cache.\n@partition world: Disable.\nKeep the first proposal for partition.",w,{},stub)
	expect(reset.get("world",{}).get("partition")=={"cache":9},"retaining partitioning keeps its page settings")
	stub.commands=["Hide partition stats"]
	var monitor=await Brief.team("@partition world: Disable the partition monitor.",shown,{},stub)
	expect(monitor.get("world")==hidden,"hide changes only the monitor")
	expect("Hide partition stats" in stub.queries[-1] and "Disable world partitioning" not in stub.queries[-1],"monitor prompt excludes world toggles")
	var count=stub.queries.size()
	expect("error" in await Brief.team("@partition props.loft: Prefetch 2 partition rings.",w,{},stub),"deny prop scope")
	expect(count==stub.queries.size(),"invalid scopes rejected before model submission")
	stub.queue_free()
	var args=OS.get_cmdline_user_args()
	if args.size()>=2 and args[0]=="--live":
		var engine=Model.new()
		root.add_child(engine)
		var live=await Brief.team("\n".join(requests),w,{},engine,args[1])
		print("Live @partition world · ",live.get("error",live.get("plan",{})))
		expect(live.get("world")==expected,"four successive requests preserve geometry and simulation")
		var overlay=await Brief.team("@partition world: Show the partition monitor during play.",expected,{},engine,args[1])
		var visible=expected.duplicate(true)
		visible.partition.monitor=true
		print("Live @partition monitor · ",overlay.get("error",overlay.get("plan",{})))
		expect(overlay.get("world")==visible,"monitor changes only visibility")
		engine.queue_free()
		await process_frame
	expect(w==before and blank==Store.blank(),"inputs unchanged")
	print("Partition language · %d checks, %d failures"%[checks,failures])
	quit(int(failures>0))
