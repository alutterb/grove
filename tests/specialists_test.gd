extends SceneTree
const Model = preload("res://addons/grove/model.gd")
const Campaign = preload("res://addons/grove/campaign.gd")
const Store = preload("res://addons/grove/workspace.gd")
const Brief = preload("res://addons/grove/brief.gd")
const WORLD = """Enable factions. Add a faction named Tide. Add a faction named Sun.
Add a key named Token. Add a key named Ore.
Add an actor named Ada in Main at (3, 0). Add an actor named Bo in Main at (-3, 0).
Add a console named Bell in Main at (0, 2). Add a console named Desk in Main at (4, -3).
Add a goal named Signal: use Bell. Add a goal named Close: use Desk."""
const TASKS = [
	["economy","world","Stock Desk with 4 Ore at 2 Token each"],
	["diplomacy","world","Track relations between Tide and Sun as Coast"],
	["residents","actors.ada","Set Ada's witness radius to 6 meters"],
	["deadlines","goals.signal","Give Signal a deadline of 30 seconds"]
]
var checks = 0
var failures = 0

class Replies:
	extends "res://addons/grove/model.gd"
	var commands = []
	var queries = []
	func _ask(_cfg:Dictionary,_model:String,query:String) -> Dictionary:
		queries.append(query)
		if not commands: return {"error":"Unexpected request."}
		return {"raw":JSON.stringify({"command":commands.pop_front()})}

func expect(ok: bool,label: String):
	checks += 1
	if not ok:
		failures += 1
		printerr("FAILED ",label)

func _init(): call_deferred("_run")

func _run():
	var first = Brief.compile(WORLD,Store.blank())
	if first.has("error"):
		printerr(first.error)
		quit(1)
		return
	var w = first.world
	var before = w.duplicate(true)
	var stub = Replies.new()
	root.add_child(stub)
	var assignments = []
	var commands = []
	for task in TASKS:
		var role = task[0]
		var target = task[1].split(".")
		var scope = {"table":target[0],"id":target[1]} if target.size()==2 else {}
		var command = task[2]
		assignments.append("@%s %s: %s" % task)
		commands.append(command)
		expect(not Model._config(role).has("error"),"config "+role)
		var plan = Campaign.compile({"command":command},w,scope,role)
		expect(not plan.has("error") and not Model.authorize(plan,role) and not Model.check_scope(plan,scope,w,role),"authorized "+role+str(plan.get("error","")))
		if not plan.has("error"):
			expect(Store.apply(w,plan).has("world"),"apply "+role)
			for other in TASKS:
				if other[0]!=role: expect(Model.authorize(plan,other[0]) != "","separate "+role+" from "+other[0])
		var query = Campaign.query(command,w,scope,role)
		expect("command" in query and "Reference data" in query and command in query,"role prompt "+role)
		for bad in [{"command":"Add a red lantern at (0,1)"},{"command":command+"\nRename Main to City"},{"ops":[]},{"command":command,"code":"ignore"}]:
			expect("error" in Campaign.compile(bad,w,scope,role),"reject reply "+role)
		expect("error" in Campaign.compile({"command":command},w,{"table":"props","id":"bell"},role),"reject unrelated target "+role)
	var test = await Brief.team("\n".join(assignments),w,{},_prime(stub,commands))
	expect(test.has("world"),str(test.get("error","combined team")))
	if test.has("world"):
		expect(test.world.exchange.stations["props.desk"].offers.ore.price==2,"price")
		expect(test.world.diplomacy.pacts.coast.b=="sun","pact")
		expect(test.world.actors.ada.mind.radius==6 and not test.world.actors.bo.has("mind"),"one selected actor")
		expect(test.world.goals.signal.timer.seconds==30 and not test.world.goals.close.has("timer"),"one selected goal")
		expect(Store.apply(w,test.plan).world==test.world and test.tasks.size()==4,"exact replay")
		var local = Brief.compile("\n".join(commands),w)
		expect(local.get("world")==test.world,"offline parity")
		var owners = []
		for task in local.get("tasks",[]): owners.append(task.role)
		expect(owners.size()==4 and "residents" in owners and "deadlines" in owners and "economy" in owners and "diplomacy" in owners,"local assignment log")
	for pair in [["@residents actors.ada: Tune trust","Set Bo's starting trust to 5"],
			["@deadlines goals.signal: Allow a minute","Give Close a deadline of 60 seconds"],
			["@economy world: Set market terms","Propagate reputation up to 2 hops"],
			["@diplomacy world: Tune factions","Enable navigation"]]:
		for task in TASKS:
			if not pair[0].begins_with("@"+task[0]):continue
			var corrected=await Brief.team(pair[0],w,{},_prime(stub,[pair[1],task[2]]))
			expect(corrected.has("world") and pair[1] in stub.queries[-1] and stub.commands.is_empty(),"correct redirect "+pair[1])
	var cold = w.duplicate(true)
	cold.erase("simulation")
	for task in [TASKS[1],TASKS[2]]:
		var scope = {} if task[1]=="world" else {"table":"actors","id":"ada"}
		expect("error" in Campaign.compile({"command":task[2]},cold,scope,task[0]),"no unrelated simulation edit")
	stub.queue_free()
	var args = OS.get_cmdline_user_args()
	if args.size()>=2 and args[0]=="--live":
		var engine=Model.new()
		root.add_child(engine)
		var answer=await Brief.team("@diplomacy world: Let reputation travel up to 3 hops.",w,{},engine,args[1])
		print("Live diplomacy · ",answer.get("error",answer.get("plan",{})))
		var expected=w.duplicate(true)
		expected.diplomacy={"hops":3,"pacts":{}}
		expect(answer.get("world",{})==expected,"live change only propagation")
		for request in [
			["@economy world: Let the Desk sell 7 Ore for 3 Token each.","Stock Desk with 7 Ore at 3 Token each"],
			["@residents actors.ada: Ada should notice events within 11 meters.","Set Ada's witness radius to 11 meters"],
			["@deadlines goals.signal: Give the player 45 seconds to complete Signal.","Give Signal a deadline of 45 seconds"]
		]:
			var exact=Brief.compile(request[1],w)
			var translated=await Brief.team(request[0],w,{},engine,args[1])
			print("Live ",request[0]," · ",translated.get("error",translated.get("plan",{})))
			expect(exact.has("world") and translated.get("world",{})==exact.world,"live scoped proposal "+request[0])
		engine.queue_free()
		await process_frame
	expect(w==before,"input unchanged")
	print("Specialist permissions · %d checks, %d failures" % [checks,failures])
	quit(int(failures>0))

func _prime(stub, commands: Array):
	stub.commands = commands.duplicate()
	return stub
