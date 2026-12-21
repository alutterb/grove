extends SceneTree
const Policy=preload("res://addons/grove/plan_policy.gd")
const Planner=preload("res://addons/grove/planner.gd")
const Store=preload("res://addons/grove/workspace.gd")
const Model=preload("res://addons/grove/model.gd")
const Intro="Build a route from Main through Alcove to Port. Place a sign named Post in Alcove. Put a console called Dial in Port. "
const Delegation='For Post, ask writing to Set the text to "A city of bells.". For Dial, ask textures to Set texture to rust. To complete Chimes, read Post, activate Dial and return to Main.'
var checks=0
var failures=0
var evidence={}

class Mock:
	var queue=[]
	var called=[]
	func request(prompt,world,ref,role,_id,_review={}):
		called.append([role,ref.id])
		world.title="Not an operation"
		world.props.clear()
		return queue.pop_front() if queue else {"error":"Unexpected call "+prompt}
	func _ask(_cfg,_model,_prompt):
		return {"error":"Not a named task."}

func check(ok:bool,label:String):
	checks+=1
	if not ok:
		printerr("FAILED: "+label)
		failures+=1
	return ok

func _init():run.call_deferred()
func run():
	var base=Store.blank()
	var sample=FileAccess.get_file_as_string("res://examples/return_signal.plan.txt")
	var r=await Planner.prepare(sample,base,{},null,"",Callable(),root)
	if check(r.has("world"),str(r.get("error",""))):
		var p=r.planning
		check(p.order==[2,3,4,5,6,7,1,9] and p.steps[6].depends==[3,5],"Dependencies and repair")
		check(p.steps[5].request.ends_with('home."') and r.world.props.post.text=="Follow the light. Bring the signal home.","Quote boundaries")
		check(not p.blocked and p.trials.size()==1 and p.trials[0].limit==60 and p.trials[0].events.size()==6,"Physical checks")
		check(p.trials[0].events[-1].end.zone=="main","Returned")
		check(not p.assisted and r.repairs.size()==1 and Store.apply(base,r.plan).world==r.world,"Reproducible repair")
		evidence.order=p.order
		evidence.distance=p.trials[0].meters
		evidence.ticks=p.trials[0].ticks
		evidence.writes=r.plan.ops.size()
	check(base==Store.blank(),"Original preserved")
	var start=(await Planner.prepare(Intro,base)).world
	for bad in ["Keep Dial unchanged. Color Dial green.","Keep all existing records unchanged. Set the style of Port to desert.","Color Post red. Color Post blue.","Remove Post.","Test Blurry. Color Dial amber.","Use 0 seconds per test. Color Dial red.","Test missing within 10 seconds. Color Dial green.",'Set the text of Post to "A missing quote.',"Color Dial red. Teleport everything to Mars.","If blocked, move Dial. Color Dial amber.","Keep Missing unchanged. Color Post red.","For Post, ask writing to change its text.","Link Port to Port.","If blocked, move main_to_alcove. Color Dial blue.","Color Post red. ".repeat(65)]:
		var snapshot=Store.encode(start)
		var issue=await Planner.prepare(bad,start,{},null,"",Callable(),root)
		check(issue.has("error") and not issue.has("plan") and Store.encode(start)==snapshot,"Reject "+bad.left(68))
	var edited=await Planner.prepare('Keep Post unchanged. Color Dial teal. Give it a rusty metal texture. Set the theme to dreamlike, PS2 graphics, poetic.',start)
	if check(edited.has("world"),"Scoped follow-up "+str(edited.get("error",""))):
		check(edited.world.props.post==start.props.post and edited.world.props.dial.texture=="rust" and edited.world.props.dial.color=="#238f88","Exact compound follow-up")
		check(edited.planning.trials.is_empty() and edited.planning.notes.size()>=2 and edited.planning.preserved==start.props.size()+2,"Logic-only evidence")
	var priority=await Planner.prepare("Color Post red. Color Post blue. If edits conflict, use the last one.",start)
	check(priority.has("world") and priority.world.props.post.color=="#3077cc","Author resolves conflict")
	var conflict=await Planner.prepare("Color Post red. "+Intro+"Color Post blue. If edits conflict, use the last one.",base)
	check(conflict.get("error","").contains("Put prerequisites before conflicting instructions.") and not conflict.has("world"),"An earlier sentence retried after a prerequisite cannot override a later edit")
	var rules=Policy.new()
	rules.control("If edits conflict, use the last one",base,{})
	var authored=[{"record":"props.post","field":"color","before":"white","after":"red"}]
	var generated=[{"record":"props.post","field":"color","before":"red","after":"blue"}]
	check(rules.check(authored,1,false,base).is_empty(),"Record the authored color for a new prop")
	check(rules.check(generated,2,true,base).contains("both change"),"Last-edit permission does not let generated text overrule the author")
	var gate=await Planner.prepare(sample+" Do not add return paths.",base)
	check(gate.has("error") and "No route" in gate.error,"Respect explicit one-way constraint")
	var canceled=await Planner.prepare(sample,base,{},null,"",Callable(),root,func():return true)
	check(canceled.has("error") and "cancelled" in canceled.error,"Guard cancellation")
	await physical()
	await specialists(base)
	var args=OS.get_cmdline_user_args()
	if args.size()>=3 and args[0]=="--live":
		var model=Model.new()
		root.add_child(model)
		var tested=await Planner.prepare(Intro+Delegation,base,{},model,args[1],Callable(),root)
		if check(tested.has("world"),"Live model "+str(tested.get("error",""))):
			var p=tested.planning
			check(p.assisted and p.specialist_calls==2 and not p.blocked,"Both workers and physical proof")
			check(tested.world.props.post.text=="A city of bells." and tested.world.props.dial.texture=="rust","Live scoped tasks")
			check(Store.apply(base,tested.plan).world==tested.world,"Exact live replay")
			evidence.delegated={"model":args[1],"workers":p.specialist_calls,"meters":p.trials[0].meters,"ticks":p.trials[0].ticks,"roles":[p.steps[-2].roles[0],p.steps[-1].roles[0]]}
		model.queue_free()
		await process_frame
	evidence.checks=checks
	evidence.failures=failures
	print("PLAN_SYSTEM ",JSON.stringify(evidence))
	print("Plan and test · %d checks, %d failures"%[checks,failures])
	quit(int(failures>0))

func physical():
	var w=Store.blank()
	for i in 4:
		w.props["wall_"+str(i)]={"name":"Wall","kind":"wall","zone":"main","pos":[[0,2],[2,0],[0,-2],[-2,0]][i],"yaw":90*i,"scale":1.3}
	var s="Add a console named Keypad at (0, 0). To complete Release, activate Keypad."
	var a=await Planner.prepare(s,w,{},null,"",Callable(),root)
	if check(a.has("world"),"Blocked proposal remains inspectable "+str(a.get("error",""))):
		check(a.planning.blocked and not a.planning.trials[0].passed and a.world.props.keypad.pos[0]==0 and a.world.props.keypad.pos[1]==0,"No permission to relocate")
	var fixed=await Planner.prepare(s+" If blocked, reposition Keypad.",w,{},null,"",Callable(),root)
	if check(fixed.has("world") and not fixed.planning.blocked,"Local repair "+str(fixed.get("error",""))):
		var diff=Store.compare(a.world,fixed.world)
		check(diff.size()==1 and diff[0].record=="props.keypad" and diff[0].field=="pos","Repair only changes intended position")
		check(Store.apply(w,fixed.plan).world==fixed.world and fixed.planning.trials[0].passed,"Replayed after moving")
		check(fixed.planning.failed_trials[0].world_hash==a.planning.world_hash,"Retain failed evidence")
		evidence.relocation={"position":fixed.world.props.keypad.pos,"before":fixed.planning.failed_trials[0].reason,"after":fixed.planning.trials[0].passed}
	check(w.props.size()==4,"Preserve all walls")

func patch(id,fields):
	return {"ops":[{"op":"patch","table":"props","id":id,"value":fields}]}

func specialists(base):
	var m=Mock.new()
	var text="For Dial, ask textures to set the texture to rust."
	for value in [patch("post",{"texture":"rust"}),patch("dial",{"kind":"crate"}),{"ops":[{"op":"remove","table":"props","id":"dial"}]},{"ops":[{"op":"project","value":{"title":"Leaked"}}]}]:
		m.queue=[value,patch("dial",{"texture":"rust"})]
		var corrected=await Planner.prepare(Intro+text,base,{},m)
		check(corrected.has("world") and corrected.world.props.dial.texture=="rust" and corrected.repairs.size()==1 and m.queue.is_empty(),"Correct alternate record, field or action")
	m.queue=[patch("dial",{"texture":"paper"}),patch("dial",{"texture":"rust"})]
	var retry=await Planner.prepare(Intro+text,base,{},m)
	check(retry.world.props.dial.texture=="paper" and retry.planning.specialist_calls==1,"Keep unknown texture without retry")
	m.queue=[patch("post",{"text":"Unrequested words"})]
	var written=await Planner.prepare(Intro+'For Post, ask writing to set the text to "Exact words".',base,{},m)
	check(written.world.props.post.text=="Unrequested words","Keep the specialist’s wording for review")
	check(base==Store.blank(),"Model gets only disposable drafts")

