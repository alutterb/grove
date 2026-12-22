extends SceneTree
const Model=preload("res://addons/grove/model.gd")
const Campaign=preload("res://addons/grove/campaign.gd")
const Brief=preload("res://addons/grove/brief.gd")
const Store=preload("res://addons/grove/workspace.gd")
const Graph=preload("res://addons/grove/graph.gd")
var checks=0
var failed=0
class TaskPair:
	var replies=[]
	var prompts=[]
	func request(prompt,_world,_scope,_role,_id,_review={}):
		prompts.append(prompt)
		return replies.pop_front() if replies else {"error":"Unexpected retry."}

func _init(): call_deferred("run")
func expect(ok:bool,what:String):
	checks+=1
	if not ok:
		failed+=1
		printerr("FAILED ",what)

func patch(value:Dictionary)->Dictionary:
	return {"ops":[{"op":"patch","table":"props","id":"log","value":value}]}

func run():
	var sample=Brief.compile(FileAccess.get_file_as_string("res://examples/signal_atlas.brief.txt"),Store.blank())
	if "error" in sample: push_error(sample.error);quit(1);return
	var w=sample.world
	var before=w.duplicate(true)
	var line={"table":"dialogue","id":"crossing"}
	var model=TaskPair.new()
	var work="@textures props.log: Give it a stone surface.\n@modeling props.log: Use wood. Make it bigger."
	for preference in ["","first","last"]:
		model.replies=[patch({"texture":"stone"}),patch({"texture":"wood","scale":1.4})]
		var task=("Keep the "+preference+" proposal for props.log.texture.\n" if preference else "")+work
		var res=await Brief.team(task,w,{},model)
		if not preference:
			expect(res.has("world"),"Keep successive edits")
			continue
		expect("world" in res,"resolved "+preference+str(res.get("error","")))
		if "world" in res:
			expect(res.world.props.log.texture==("stone" if preference=="first" else "wood") and res.world.props.log.scale==1.4,"preserve other fields")
			expect(res.repairs.size()==1 and "stone" in res.repairs[0] and "wood" in res.repairs[0],"explain decision")
			expect(Store.apply(w,res.plan).world==res.world and res.routes.has("goal.finish"),"replay exact merged operations")
	model.replies=[patch({"texture":"stone"}),patch({"texture":"wood","name":"Renamed"}),patch({"texture":"wood"})]
	var wrong=await Brief.team("Keep the last proposal for props.log.texture\n"+work.replace("@modeling","@textures"),w,{},model)
	var notes=str(wrong.get("repairs",[]))
	expect(wrong.has("world") and wrong.world.props.log.name==w.props.log.name
		and "name" in notes and "Renamed" not in notes and "Renamed" in model.prompts.back(),
		"show the field error and send the rejected edit to the model despite a preference")
	model.replies=[patch({"texture":"stone"}),patch({"texture":"wood"})]
	var early=await Brief.team("Keep first proposal for props.log.texture\n"+work,w,{},model)
	expect(early.has("world") and early.plan.ops.size()==1 and early.world.props.log.texture=="stone","skip entire superseded edit")
	model.replies=[patch({"texture":"stone"}),patch({"texture":"wood"})]
	expect("world" in await Brief.team("Keep first proposal for props.basin.texture\n"+work,w,{},model),"priorities cannot leak across props")
	model.replies=[Model._sim_plan({"rate":1.25},w,{}),Model._sim_plan({"rate":2.0,"step":3.0},w,{})]
	var time=await Brief.team("Keep the first proposal for simulation.rate\n@simulation world: Rate 1.25\n@simulation world: Rate 2 and step 3",w,{},model)
	expect("world" in time and time.world.simulation.rate==1.25 and time.world.simulation.step==3,"merge clock subfields")
	for entry in [["Autosave every 90 seconds",{},"continuity"],['Translate Crossing into fr as "Écoute."',line,"translation"],['Record fact harbor: Pia’s destination is "Summit" from props.log.text',{},"archivist"]]:
		var role=entry[2]
		var plan=Campaign.compile({"command":entry[0]},w,entry[1],role)
		expect(not plan.has("error") and Model.authorize(plan,role)=="","convert "+role+" "+str(plan.get("error","")))
		if not plan.has("error"):
			expect(Store.apply(w,plan).has("world"),"apply "+role)
			expect(Model.authorize(plan,"writing")!="","permission boundary "+role)
		expect("error" in Campaign.compile({"command":"Add a rock at (0, 1)"},w,entry[1],role),"reject unrelated edits")
		expect("error" in Campaign.compile({"command":entry[0]+"\nRename Main to Next"},w,entry[1],role),"reject multiple commands")
	var context=JSON.parse_string(Model._context("Pia's harbor",w,line))
	expect(context.facts.size()==1 and context.facts[0].id=="haven" and not context.facts[0].stale,"source-backed context")
	var stale=w.duplicate(true)
	stale.props.log.text="New evidence"
	expect(JSON.parse_string(Model._context("Pia's harbor",stale,line)).facts[0].stale,"warn model when source edited")
	expect(not Graph.warnings(stale).is_empty(),"source drift in editor")
	expect("Stillwater" in Model._compact("Describe Pia's home",w,Model._target(w,line,"writing"),"writing",Model._config("writing")),"writer sees facts")
	var args=OS.get_cmdline_user_args()
	if args.size()>=2 and args[0]=="--live":
		var engine=Model.new()
		root.add_child(engine)
		var res=await Brief.team("@continuity world: Autosave every 90 seconds.",w,{},engine,args[1])
		print("Live save policy · ",res.get("error",res.get("plan",{})))
		var desired=w.duplicate(true)
		desired.saves.interval=90
		expect(res.get("world",{})==desired,"live change only timer")
		engine.queue_free()
		await process_frame
	expect(before==w,"no source mutation")
	print("Campaign specialists and field priorities · %d checks, %d failures"%[checks,failed])
	quit(int(failed>0))
