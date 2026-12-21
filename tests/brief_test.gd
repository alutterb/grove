extends SceneTree
## Test the real transaction boundary independently of the model implementation.
const Brief = preload("res://addons/grove/brief.gd")
const Store = preload("res://addons/grove/workspace.gd")
const State = preload("res://runtime/state.gd")
const Modules = preload("res://runtime/modules.gd")
const Migration = preload("res://runtime/migration.gd")
const Explorer = preload("res://addons/grove/explorer.gd")
const SCOPE = {"table":"props","id":"beacon"}
const CHANGE = 'Rewrite the selected sign so it says "A city of bells." and give it a rust texture.'
const NEW = 'Trail: Build me an exploration puzzle called The Empty Hours. I want to walk from a green orchard to an industrial dock and into a desert. Light a blue lantern in the first area, activate a red console in the second, then touch a gold sphere.'
var checks = 0
var errors = 0
var scratch = "user://grove-brief-%s"%Time.get_ticks_usec()

class Fixture:
	extends RefCounted
	var responses = []
	var contexts = []
	var tasks = []
	var first = []
	func _ask(_cfg,_model,_question):
		if first:return {"raw":JSON.stringify(first.pop_front())}
		if not tasks:return {"error":"No more director responses."}
		var answer = {"raw":JSON.stringify({"tasks":tasks})}
		tasks=[]
		return answer
	func request(prompt,world,scope,role,_model,_review={}):
		contexts.append({"world":world,"scope":scope,"role":role,"prompt":prompt})
		return responses.pop_front() if responses else {"error":"Unexpected additional call."}

func _init(): call_deferred("run")
func check(ok,why):
	checks+=1
	if not ok:
		errors+=1
		push_error(why)
func patch(id,value):
	return {"ops":[{"op":"patch","table":"props","id":id,"value":value}]}
func run():
	var blank = Store.parse(Store.encode(Store.blank()))
	var salt = FileAccess.get_file_as_string("res://examples/salt_line.brief.txt")
	var puzzle = FileAccess.get_file_as_string("res://examples/glass_choir.brief.txt")
	check(Brief.is_blank(blank),"Fresh world recognized across JSON")
	var a=Brief.compile(puzzle,blank)
	var b=Brief.compile(salt,blank)
	check(a.has("world") and b.has("world"),"Both briefs compile")
	if errors: quit(1); return
	check(not a.world.quests and not a.world.actors and not a.world.items and not a.world.enemies,"Puzzle has no RPG content")
	check(not true in Modules.resolve(a.world).values(),"Puzzle disables RPG affordances")
	check(a.world.zones.size()==3 and a.routes.size()==3 and not a.repairs,"Three puzzle routes")
	check(a.world.props.riddle.text=="Water before fire. The last note waits above.","Punctuation preserved")
	check(b.world.zones.size()==3 and b.routes.has("low_water.done"),"Quest completion verified")
	check(b.repairs.size()==1 and "low_water.done" in b.repairs[0] and b.world.props.has_all(["jetty_to_main","fen_to_jetty"]),"Repair restored missing route")
	check(Brief.is_blank(blank),"No proposal modified the original")
	check(Store.apply(blank,b.plan).world==b.world,"Exact operation replay")
	print("Bounded repair · ",b.repairs[0])
	for key in b.routes: print(key," · "," → ".join(b.routes[key]))
	# A fixed gate cannot be bypassed by adding a shortcut on a different edge.
	var refused = Brief.compile("Link Main to Hall. Require seal is true for main_to_hall. To win, enter Hall.",blank)
	check("error" in refused and "goal.finish" in refused.error,"Unsolved lock fails closed")
	check("error" in Brief.compile("Link Main to Main.",blank),"Self-link rejected")
	check("error" in Brief.compile("Add a goal named Lost: use Gone.",blank),"Unresolved objective reference")
	check("error" in Brief.compile("Remove Ember.",a.world),"Deletion forbidden")
	var tiny = Brief.compile('Add a sign named Beacon at (1, 2). Set the text of Beacon to "Night."',blank).world
	var mock=Fixture.new()
	var sign=patch("beacon",{"text":"Dawn"})
	var rust=patch("beacon",{"texture":"rust"})
	mock.responses=[sign,rust]
	var scripted="@writing props.beacon: Change the message.\n@textures props.beacon: Make it rusty."
	var plan = await Brief.team(scripted,tiny,{},mock)
	check(plan.has("world") and plan.tasks.size()==2,"Explicit specialists compose changes")
	check(mock.contexts[1].world.props.beacon.text=="Dawn","Worker sees prior validated edits")
	check(tiny.props.beacon.text=="Night.","Passed-in world stays unchanged")
	mock.tasks=[{"role":"level","target":"new","request":"Place a sign."},{"role":"writing","target":"props.beacon","request":"Write its message."}]
	mock.responses=[{"ops":[{"op":"put","table":"props","id":"beacon","value":{"name":"Beacon","kind":"sign","pos":[1,1],"zone":"main"}}]},sign]
	plan=await Brief.team("Place a sign by the trail and write its message.",blank,{},mock)
	check(plan.has("world") and plan.world.props.beacon.text=="Dawn","Director proposals route through specialists")
	var create={"ops":[{"op":"put","table":"props","id":"box","value":{"kind":"box","zone":"main"}}]}
	var new_task={"role":"level","target":"new","request":"Add a box."}
	mock.first=[{"tasks":[{"role":"writing","target":"props.beacon","request":"Change it."}]}]
	mock.tasks=[new_task]
	mock.responses=[create]
	plan=await Brief.team("Add a box.",tiny,{},mock)
	check(plan.has("world") and plan.world.props.beacon==tiny.props.beacon and "unselected" in str(plan.repairs),"Correct the director's unselected target")
	mock.responses=[patch("beacon",{"texture":"wood"}),sign,rust]
	plan=await Brief.team(scripted,tiny,{},mock)
	check(plan.has("world") and plan.world.props.beacon.text=="Dawn" and "cannot edit" in str(plan.repairs),"Correct the writing handoff before calling textures")
	mock.responses=[patch("beacon",{"texture":"wood"}),rust]
	check("world" in await Brief.team("@textures props.beacon: Wood\n@textures props.beacon: Rust",tiny,{},mock),"Later edit wins")
	mock.responses=[patch("beacon",{"texture":"paper"}),rust]
	plan=await Brief.team("@textures props.beacon: weathered",tiny,{},mock)
	check(plan.has("world") and plan.repairs.is_empty() and plan.world.props.beacon.texture=="paper","Keep unknown texture without retrying")
	var broken=patch("missing",{"texture":"paper"})
	mock.responses=[broken,broken,broken,rust]
	plan=await Brief.team("@textures props.beacon: weathered",tiny,{},mock)
	check(plan.has("world") and mock.responses.is_empty() and plan.repairs.size()==3,"Ask until the worker edits its assigned record")
	mock.responses=[{"ops":[{"op":"remove","table":"props","id":"beacon"}]},create]
	plan=await Brief.team("@level new: replace the area",tiny,{},mock)
	check(plan.has("world") and plan.world.props.has_all(["beacon","box"]) and "new-record" in str(plan.repairs),"Correct an attempted removal in a new-record assignment")
	mock.responses=[{"ops":[{"op":"remove","table":"props","id":"beacon"}]}]
	plan=await Brief.team("@level props.beacon: remove this sign",tiny,{},mock)
	check(plan.has("world") and not plan.world.props.has("beacon") and tiny.props.has("beacon"),"Review removal of an assigned record without changing the source")
	mock.tasks=[]
	mock.responses=[]
	for i in 13:
		var id="post_%d"%i
		mock.tasks.append({"role":"level","target":"new","request":"Place "+id+"."})
		mock.responses.append({"ops":[{"op":"put","table":"props","id":id,"value":{"name":id,"kind":"box","pos":[i*3-18,8],"zone":"main"}}]})
	plan=await Brief.team("Line the road with thirteen posts.",blank,{},mock)
	check(plan.has("world") and plan.tasks.size()==13 and plan.world.props.has("post_12"),"Keep a director plan of thirteen tasks · "+str(plan.get("error","")))
	mock.tasks=[]
	check("error" in await Brief.team("Line the road.",blank,{},mock),"An empty task list is an error")
	check("error" in await Brief.team(NEW,tiny,{},mock),"Cannot overwrite a nonempty world via Trail")
	var example = {"title":"Lost","goal":"Rekindle","places":[{"name":"Moors","style":"oasis","object":"First","kind":"tree","color":"teal"},{"name":"Cliff","style":"desert","object":"Next","kind":"rock","color":"gold"}]}
	var trail = Brief.Trail.layout(example)
	check(trail.objects[0].value.kind=="tree" and trail.objects[1].value.color=="gold","Keep the director’s markers")
	trail = Brief.Trail.layout({"places":[{"style":"Ice","kind":"echo","color":"haze","weather":"Snow"}]})
	check(trail.objects[0].value.color=="haze" and trail.objects[0].value.kind=="echo" and trail.zones[1].value.weather=="Snow","Keep open-ended trail records")
	_resume(b.world)
	var args=OS.get_cmdline_user_args()
	if args.size()>=3 and args[0]=="--live":
		var model=Brief.Model.new()
		root.add_child(model)
		var generated = await Brief.team(NEW,blank,{},model,args[1])
		check(generated.has("world"),str(generated.get("error","Failed to design trail.")))
		if generated.has("world"):
			print("Local director · ",generated.world.title," · ",generated.world.zones.size()," zones · ",generated.routes)
			check(generated.world.zones.size()==3 and generated.routes.has("goal.trail"),"Generated trail must run")
		plan=await Brief.team(salt+'\n@writing actors.ada: Set the dialogue to "The salt is gone."\n@textures props.cask: Set texture to rust.',blank,{},model,args[1])
		check(plan.has("world"),str(plan.get("error","Team failed.")))
		if plan.has("world"):
			var line=plan.world.dialogue[plan.world.actors.ada.dialogue].text
			print("Live brief · writing ",line," · textures ",plan.world.props.cask.get("texture")," · ",plan.repairs)
			check(line=="The salt is gone." and plan.world.props.cask.get("texture")=="rust","Generated scene, dialogue and texture")
			_resume(plan.world)
		var focused = await Brief.team(CHANGE,tiny,SCOPE,model,args[1])
		check(focused.has("world"),str(focused.get("error","No focused changes.")))
		if focused.has("world"):
			var prop = focused.world.props.beacon
			print("Local director assigned ",focused.tasks.size()," edits · ",prop)
			check(focused.tasks.size()==2 and prop.text=="A city of bells." and prop.texture=="rust","Free-form writing and texture handoff")
		model.queue_free()
	print("Brief checks ",checks,", failures ",errors)
	quit(1 if errors else 0)

func _resume(world):
	var state=State.new()
	state.reset(world)
	for issue in [state.talk_to("ada"),state.choose(0),state.interact("main_to_jetty"),state.interact("jetty_to_fen"),state.interact("cask")]:
		check(issue=="","Follow the outbound path. "+issue)
	check(state.save_game(scratch)=="","Save mid-brief")
	var revised=Brief.compile("Add a lantern named Pierlight in Jetty at (6, 6).",world)
	check(revised.has("world"),"Compatible addition")
	if not revised.has("world"): return
	var after=State.new()
	after.reset(revised.world)
	check(after.load_game(scratch)!="","Unapproved migration blocked")
	var approved=Migration.prepare(world,revised.world)
	if "error" in approved: check(false,approved.error); return
	after.reset(Store.parse(Store.encode(approved.world)))
	check(after.load_game(scratch)=="" and after.data.zone=="fen" and after.data.goals.survey==3 and after.data.taken.cask,"Carry exact progress")
	for issue in [after.interact("fen_to_jetty"),after.interact("jetty_to_main"),after.talk_to("ada"),after.choose(1)]:
		check(issue=="","Complete after editing. "+issue)
	check(after.data.quests.low_water=="done" and after.data.goals.survey==4 and after.data.xp==20,"Completion after revision pays once")
	for suffix in ["",".bak",".tmp"]:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(scratch+suffix))

