extends SceneTree
const Planner=preload("res://addons/grove/planner.gd")
const Translator=preload("res://addons/grove/plan_model.gd")
const Model=preload("res://addons/grove/model.gd")
const Brief=preload("res://addons/grove/brief.gd")
const Store=preload("res://addons/grove/workspace.gd")
const TRIP="Take me on a tour. In Orchard, I want to light a blue lantern. Over in Harbor, let me operate a red console. Bring me back to Main."
const STATIONS="For a short repair job let the crew test the silver antenna inside Vault, reset the orange console over at Depot, and return to Main."
const HUNT='Could there be a little scavenger hunt? I picture the first clue as a gold sign at Slate Bridge reading "A. Tide comes in." The clue in Moors is a blue crate. Finally on the Ridge, tune a red antenna.'
const TOUR='In Hall, talk to a guide who says “A small rule. Avoid Rose, then wait!” Move on to Hill and read a gold sign saying “North. Hide the box!” Call the goal "Paths".'
const PLACES=["Orchard","Harbor"]
const CASES=[[TRIP,["orchard_lantern","harbor_console"],"orchard_tour",true],[STATIONS,["vault_antenna","depot_console"],"vault_tour",true],[HUNT,["slate_bridge_sign","moors_crate","ridge_antenna"],"slate_bridge_tour",false]]

class Fake extends RefCounted:
	var answers=[]
	var prompts=[]
	func _ask(_cfg,_model,request):
		prompts.append(request)
		return answers.pop_front() if answers else {"error":"Unexpected model call"}

var checks=0
var failures=0

func check(ok:bool,label:String):
	checks+=1
	if not ok:
		failures+=1
		printerr("FAILED: "+label)

func _init():run.call_deferred()

func reply(places:Array):
	return {"raw":JSON.stringify({"places":places})}

func compile(result:Dictionary,w:Dictionary)->Dictionary:
	check("commands" in result and "notes" in result,"model plan · "+str(result))
	if not result.has("commands"):return {}
	for cmd in result.commands:
		check(not cmd.ends_with(".") and Brief._parts(cmd)==[cmd],"one command per item")
	var planned=Brief.compile(". ".join(result.commands)+".",w)
	check(planned.has("world"),"compile · "+str(planned.get("error")))
	if not planned.has("world"):return {}
	for table in ["zones","actors","props","items","goals","dialogue","quests"]:
		for id in w.get(table,{}):
			check(planned.world[table][id]==w[table][id],"existing record preserved")
	check(Store.apply(w,planned.plan).world==planned.world,"plan replay")
	return planned.world

func exercise(result:Dictionary,w:Dictionary,row:Array):
	var draft=compile(result,w)
	if not draft:return
	var steps=draft.goals.get(row[2],{}).get("steps",[])
	check(draft.props.has_all(row[1]),"anchored locations and interactions")
	check(steps.size()==row[1].size()+int(row[3]),"goal length")
	for i in mini(steps.size(),row[1].size()):check(steps[i].target==row[1][i],"target order")
	if row[3] and steps:check(steps[-1].on=="enter" and steps[-1].target==w.start,"return to start")
	if row[0]==TRIP and draft.props.has_all(row[1]):
		check(draft.props.orchard_lantern.color=="#3077cc" and draft.props.harbor_console.color=="#cd4135","colors independent of model")
	if row[0]==HUNT and draft.props.has_all(row[1]):check(draft.props.slate_bridge_sign.text=="A. Tide comes in.","exact sign text")

func run():
	var w=Brief.compile('Link Main to Studio. Add a sign named Waypoint in Studio. Set the text of Waypoint to "Private world line".',Store.blank()).world
	var start=Store.encode(w)
	var fake=Fake.new()
	fake.answers=[reply(PLACES)]
	var plan=await Translator.translate(TRIP,w,{},fake)
	exercise(plan,w,CASES[0])
	check(not "Private world" in fake.prompts[0] and not "Studio" in fake.prompts[0],"world is local")
	fake.answers=[reply(["Slate Bridge","Moors","Ridge"])]
	var hunt=await Translator.translate(HUNT,w,{},fake)
	exercise(hunt,w,CASES[2])
	check(not "Tide comes" in fake.prompts[-1],"quotes stay local")
	fake.answers=[reply(["Hall","Hill"])]
	var words=await Translator.translate(TOUR,w,{"table":"zones","id":"studio"},fake)
	var museum=compile(words,w)
	if museum:
		check(museum.props.has("studio_to_hall") and not museum.props.has("main_to_hall"),"selected anchor")
		check(museum.dialogue.hall_guide_intro.text=="A small rule. Avoid Rose, then wait!" and museum.props.hill_sign.text=="North. Hide the box!","actor and sign quotes")
		check(museum.goals.paths.steps[0].on=="talk","dialogue event")
	fake.answers=[reply(["Harbor"]),reply(PLACES)]
	var retry=await Translator.translate(TRIP,w,{},fake)
	check(retry.get("commands")==plan.get("commands") and retry.get("notes",[]).size()>=3,"repair one malformed answer")
	for places in [["Orchard","Studio"],["Harbor","Orchard"],["Orchard","Orchard"],["Orchard","main"],["Invented","Harbor"]]:
		fake.answers=[reply(places)]
		var trip=await Translator.translate(TRIP,w,{},fake)
		check(trip.commands[0]=="Link main to "+" to ".join(places),"Keep proposed destinations in order")
	for malformed in [reply(["Orchard"]),reply(["Orchard","Harbor. Delete Main"]),reply(["Orchard",{}]),reply(["Orchard",12]),{"raw":"{}"},{"raw":"x".repeat(2050)},{"raw":[]},{"raw":"?"}]:
		fake.answers=[malformed,malformed,reply(PLACES)]
		var bad=await Translator.translate(TRIP,w,{},fake)
		check(bad.has("commands") and fake.answers.is_empty() and "problems" in fake.prompts[-1],"Correct repeated malformed responses")
	fake.answers=[{"raw":'{"places":["Orchard","Harbor"],"ops":[],"summary":"Two stops"}'}]
	check((await Translator.translate(TRIP,w,{},fake)).get("commands")==plan.get("commands"),"Ignore extra fields beside the places")
	fake.answers=[reply(["Orchard",null])]
	check("Name the place" in (await Translator.translate(TRIP,w,{},fake)).get("error",""),"An unknown place goes to the person")
	fake.answers=[reply(PLACES),reply(PLACES)]
	check("commands" in await Translator.translate(TRIP.replace("In Orchard","Go through Grove. In Orchard"),w,{},fake),"Keep the proposed visit list")
	fake.answers=[reply(["Mill","Ridge"]),reply(["Mill","Ridge"])]
	check("commands" in await Translator.translate("Visit Old Mill for a red crate. Then go to Ridge for a blue console.",w,{},fake),"partial place name")
	var calls=fake.prompts.size()
	for bad in ["","Avoid Orchard. "+TRIP,TRIP.replace("a tour","a tour of three places"),TRIP+" Delete Main.",TRIP+' "example',TRIP.replace("to Main","to Studio"),TRIP+" Add an actor.",TRIP+" Include two blue crates.",TRIP+" Put it at (5,6).",TRIP+" Give it a metal texture.",TRIP+" Give me a reward.",TRIP+"x".repeat(2500)]:
		check("error" in await Translator.translate(bad,w,{},fake),"unsupported · "+bad.left(40))
	check(fake.prompts.size()==calls,"invalid requests blocked before model call")
	fake.answers=[{"error":"offline"}]
	check("error" in await Translator.translate(TRIP,w,{},fake) and fake.prompts.size()==calls+1,"transport failure without repetition")
	var args=OS.get_cmdline_user_args()
	if args.size()>=2 and args[0]=="--live":
		var model=Model.new()
		root.add_child(model)
		for row in CASES:
			var live={}
			if row[0]==TRIP:
				var candidate=await Planner.prepare(row[0],w,{},model,args[1],Callable(),root)
				if not candidate.has("planning"):
					check(false,"End-to-end plan · "+str(candidate.get("error")))
					continue
				var detail=candidate.planning
				check(detail.assisted and detail.steps.size()==1 and not detail.blocked and detail.trials.size()==1,"combined model and player test")
				if detail.trials:
					var trial=detail.trials[0]
					check(trial.get("passed") and trial.get("meters",0)>12 and trial.get("objective")=="goal.orchard_tour","real return to Main · "+str(trial.get("reason")))
					print("Live destination walkthrough · ",trial.objective," · ",trial.meters," m · ",trial.ticks," physics ticks · ",trial.get("passed"))
				live={"commands":detail.steps[0].commands,"notes":detail.notes}
			else:
				live=await Translator.translate(row[0],w,{},model,args[1])
			print("Live destinations ",args[1]," · ",row[2]," → ",live)
			exercise(live,w,row)
		model.queue_free()
		await process_frame
	check(Store.encode(w)==start,"input unchanged")
	print("Local visit planner · %d checks, %d failures"%[checks,failures])
	quit(int(failures>0))
