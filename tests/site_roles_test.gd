extends SceneTree
const Model = preload("res://addons/grove/model.gd")
const Campaign = preload("res://addons/grove/campaign.gd")
const Store = preload("res://addons/grove/workspace.gd")
const Brief = preload("res://addons/grove/brief.gd")
const DESIGN = """Raise a hill named Ridge in Main at (-18, -16) by 2 meters with radius 6.
Set the maximum slope of Main to 32 degrees.
Build a lodge named Haven at (0, -10). Give Haven front and back doors.
Add a partition across Haven. Paint Haven teal.
Add a fluted urn named Vessel at (5, 3). Give Vessel 48 sides.
Finish Vessel with weathered copper."""
const REQUESTS = [
	["terrain","zones.main","Make the biome here snowy.","Set the biome of Main to snow"],
	["architecture","props.haven","The doorways should be 3 meters wide.","Set the doorway width of Haven to 3 meters"],
	["detail","props.vessel","Simplify the mesh after 8 meters, then again at 24 meters.","Give Vessel detail distances of 8 and 24 meters"]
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
		return {"raw":JSON.stringify(reply if reply is Dictionary else {"command":reply})}

func expect(ok:bool,label:String):
	checks+=1
	if not ok:
		failures+=1
		printerr("FAILED ",label)

func _init(): call_deferred("_run")

func _run():
	var setup=Brief.compile(DESIGN,Store.blank())
	if setup.has("error"):
		printerr(setup.error)
		quit(1)
		return
	var w=setup.world
	var before=w.duplicate(true)
	var stub=Replies.new()
	root.add_child(stub)
	var assignments=[]
	var commands=[]
	var expected=w.duplicate(true)
	expected.zones.main.terrain.biome="snow"
	expected.props.haven.building.door_width=3.0
	expected.props.vessel.lod={"near":8.0,"far":24.0}
	for task in REQUESTS:
		var role=task[0]
		var target=task[1].split(".")
		var scope={"table":target[0],"id":target[1]}
		var command=task[3]
		assignments.append("@%s %s: %s" % task.slice(0,3))
		commands.append(command)
		expect(not Model._config(role).has("error"),"configuration "+role)
		var plan=Campaign.compile({"command":command},w,scope,role)
		expect(not plan.has("error") and not Model.authorize(plan,role) and not Model.check_scope(plan,scope,w,role),"authorized "+role+str(plan.get("error","")))
		if plan.has("error"): continue
		expect(plan.ops.size()==1 and plan.ops[0].value.keys()==[Campaign.ROLES[role]],"one field "+role)
		for other in REQUESTS:
			if other[0]!=role: expect(not Model.authorize(plan,other[0]).is_empty(),"isolate "+role+" from "+other[0])
		var foreign=scope.duplicate()
		foreign.id="other"
		expect(not Model.check_scope(plan,foreign,w,role).is_empty(),"block other record "+role)
		expect(not Model.check_scope(plan,{},w,role).is_empty(),"require selection "+role)
		var mixed=plan.duplicate(true)
		mixed.ops[0].value.name="Surprise"
		expect(not Model.authorize(mixed,role).is_empty() and not Model.check_scope(mixed,scope,w,role).is_empty(),"deny extra fields "+role)
		expect(not Model.check_scope({"ops":[plan.ops[0],plan.ops[0]]},scope,w,role).is_empty(),"deny multiple operations "+role)
		for bad in [{"command":"Add a lantern at (1, 2)"},{"command":command+"\nRename Main to Elsewhere"},{"command":command,"code":"ignore"},{"ops":plan.ops}]:
			expect("error" in Campaign.compile(bad,w,scope,role),"reject reply "+role)
		var query=Campaign.query(task[2],w,scope,role)
		var external=Model.prompt(task[2],w,scope,role)
		expect("command" in query and "Reference data" in query and task[2] in query and target[1] in query,"model context "+role)
		expect(Campaign.ROLES[role] in external and target[1] in external and "ops" in external,"external prompt "+role)
		for other in REQUESTS:
			if other[0]!=role:
				var name=other[1].split(".")[1]
				expect(name not in query and name not in external,"no unrelated records in "+role)
	var brief="\n".join(assignments)
	var offline=Brief.compile("\n".join(commands),w)
	expect(offline.get("world")==expected,"English preserves unrelated settings")
	var owners=[]
	for item in offline.get("tasks",[]): owners.append(item.role)
	expect(owners==["terrain","architecture","detail"],"English task ownership")
	stub.commands=commands.duplicate()
	var proposal=await Brief.team(brief,w,{},stub)
	expect(proposal.get("world")==expected,str(proposal.get("error","team matches English")))
	if proposal.has("plan"):
		expect(proposal.tasks.size()==3 and Store.apply(w,proposal.plan).world==expected,"exact replay")
	var before_queries=stub.queries.size()
	for bad in ["@terrain world: Cover it with snow","@architecture new: Create a lodge","@terrain props.haven: Raise a hill","@architecture props.vessel: Add doors","@detail props.haven: Reduce detail"]:
		expect("error" in await Brief.team(bad,w,{},stub),"ineligible target "+bad)
	expect(stub.queries.size()==before_queries,"ineligible requests never reach inference")
	var extended=w.duplicate(true)
	extended.zones.other={"name":"Other"}
	extended.props.shed=w.props.haven.duplicate(true)
	extended.props.shed.name="Shed"
	extended.props.shed.pos=[16,0]
	extended.props.pot=w.props.vessel.duplicate(true)
	extended.props.pot.name="Pot"
	extended.props.pot.pos=[-5,3]
	for pair in [[0,"Set the biome of Other to snow"],[1,"Add a left door to Shed"],[2,"Enable LOD for Pot"],[1,"Paint Haven blue"],[2,"Give Vessel 32 sides"]]:
		stub.commands=[pair[1],commands[pair[0]]]
		var corrected=await Brief.team(assignments[pair[0]],extended,{},stub)
		expect(corrected.get("world")==Brief.compile(commands[pair[0]],extended).world and pair[1] in stub.queries[-1],"correct redirected response "+pair[1])
	for i in [1,2]:
		var request=REQUESTS[i]
		var scope={"table":"props","id":request[1].split(".")[1]}
		stub.commands=[{request[0]:request[2]},request[3]]
		var directed=await Brief.team(request[2],w,scope,stub)
		expect(directed.get("world")==Brief.compile(request[3],w).world,"director delegates "+request[0])
		var wrong_role=REQUESTS[3-i][0]
		expect(request[0] in stub.queries[-2] and '"'+wrong_role+'"' not in stub.queries[-2],"director lists only compatible roles")
		stub.commands=[{wrong_role:request[2]},{request[0]:request[2]},request[3]]
		directed=await Brief.team(request[2],w,scope,stub)
		expect(directed.get("world")==Brief.compile(request[3],w).world and "supported role" in stub.queries[-2],"correct incompatible director choice")
	var house={"table":"props","id":"haven"}
	for feature in ["roof","trim","floor"]:
		var command="Paint the "+feature+" of Haven red"
		var plan=Campaign.compile({"command":command},w,house,"architecture")
		var painted=w.duplicate(true)
		painted.props.haven.building[feature+"_color"]="#cd4135"
		expect(not plan.has("error") and Store.apply(w,plan).get("world")==painted,"independent building color "+feature)
	var crowded=w.duplicate(true)
	var features=crowded.zones.main.terrain.features
	for i in range(1,64):
		var feature=features[0].duplicate(true)
		feature.id="peak_"+str(i)
		features.append(feature)
	var zone={"table":"zones","id":"main"}
	var edit="Set the radius of Peak 63 in Main to 9 meters"
	var context=Campaign.query(edit,crowded,zone,"terrain")
	expect("peak_63" in context and "peak_35" not in context and context.length()<2400,"bounded context prioritizes named features")
	var revision=Campaign.compile({"command":edit},crowded,zone,"terrain")
	if revision.has("ops"):
		var full=crowded.zones.main.terrain.duplicate(true)
		full.features.back().radius=9.0
		expect(revision.ops[0].value.terrain==full and features.back().radius==6,"merge preserves omitted features and source")
	else: expect(false,revision.error)
	stub.queue_free()
	var args=OS.get_cmdline_user_args()
	if args.size()>=2 and args[0]=="--live":
		var engine=Model.new()
		root.add_child(engine)
		for i in assignments.size():
			var translated=await Brief.team(assignments[i],w,{},engine,args[1])
			var exact=Brief.compile(commands[i],w)
			print("Live ",assignments[i]," · ",translated.get("error",translated.get("plan",{})))
			expect(exact.has("world") and translated.get("world")==exact.world,"live scoped proposal "+assignments[i])
		engine.queue_free()
		await process_frame
	expect(w==before,"input unchanged")
	print("Site specialists · %d checks, %d failures" % [checks,failures])
	quit(int(failures>0))
