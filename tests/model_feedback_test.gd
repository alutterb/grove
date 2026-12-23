extends SceneTree
## Exercise the emitted requests and replay the proposals without a provider.
const Model = preload("res://addons/grove/model.gd")
const Store = Model.Store
const Draft = preload("res://addons/grove/game_draft.gd")
const Brief = preload("res://addons/grove/brief.gd")
const Planner = preload("res://addons/grove/planner.gd")
const Component = preload("res://addons/grove/component_model.gd")
const Protocol = preload("res://addons/grove/plan_protocol.gd")
const SIGN = {"table":"props","id":"sign"}
const TITLE = {"op":"project","value":{"title":"River"}}
const ITEM = {"op":"put","table":"items","id":"leaf","value":{"name":"Leaf"}}
const FIX = {"op":"patch","table":"items","id":"leaf","value":{"name":"Fern"}}
const BAD_SCRIPT = {"op":"put","table":"scripts","id":"run","value":{"source":"on start:\n  OS.execute()"}}
const LOCK = {"profile":"atelier","locked":true}

class Replies extends Model:
	var answers = []
	var prompts = []
	func _ask(_cfg:Dictionary,_id:String,query:String)->Dictionary:
		prompts.append(query)
		if not answers: return {"error":"Unexpected request"}
		var answer = answers.pop_front()
		if answer is Dictionary and answer.has("error"): return answer
		return {"raw":answer if answer is String else JSON.stringify(answer)}

	# The current page writer always succeeds. Simulate its error return at
	# the workspace boundary without imposing a new page size or content rule.
	var page_checks = 0
	func _check_world(w:Dictionary)->Dictionary:
		page_checks+=1
		if w.title=="River": return {"error":"World partition · page rejected"}
		return super._check_world(w)

var bot = Replies.new()
var checks = 0
var failures = 0
var live = []

func check(ok:bool,label:String):
	checks+=1
	if not ok:
		failures+=1
		printerr("FAILED: ",label)

func _init(): run.call_deferred()

func run():
	root.add_child(bot)
	bot.correction.connect(func(messages): live.append_array(messages))
	await mixed()
	await interruption()
	await roles()
	await proposals()
	await stops()
	await endings()
	await person_problems()
	await locks()
	await extra_fields()
	await director_queue()
	await corrected_revision()
	await ignored_feedback()
	bot.free()
	print("Model feedback · %d checks, %d failures"%[checks,failures])
	quit(int(failures>0))

func mixed():
	var w = Store.blank()
	w.props.sign={"mesh":LOCK}
	var bad = [null,{"op":"move"},ITEM.merged({"extra":2}),{"op":"patch","table":"items","id":"leaf"},
		{"op":"remove","table":"items","id":"leaf","value":{}},ITEM.merged({"table":"cloud"},true),
		ITEM, FIX.merged({"id":"absent"},true),{"op":"remove","table":"props","id":"absent"},
		BAD_SCRIPT,{"op":"project","value":{"components":{"lamp":{"look":{"red":"missing"}}}}}]
	for key in ["version","format","migrations","props"]:
		bad.append({"op":"project","value":{key:{}}})
	for id in ["","a.b","a/b","a:b","a@b","a%b",'a"b']:
		bad.append(ITEM.merged({"id":id},true))
	for mesh in [{"source":"res://../x.tscn"},{"source":"user://x.tscn"},{"source":"res://x.txt"},{"sha256":"oops"}]:
		mesh.profile="scene"
		bad.append({"op":"put","table":"props","id":"unsafe","value":{"mesh":mesh}})
	bot.answers=[{"ops":[ITEM]+bad+[TITLE],"next":"Finish the garden."},{"ops":[FIX]}]
	var result = await Draft.extend("Add a leaf",w,{},bot,"",{})
	check(result.get("plan",{}).get("ops")==[ITEM,TITLE,FIX],"Keep valid siblings in order and apply only the supplied fix")
	check(result.world.props==w.props and not result.world.has("scripts") and not result.world.has("components"),"Rejected sandbox changes never enter preview")
	check(not w.items and result.world.items.leaf.name=="Fern","Source preserved")
	var request = bot.prompts.back()
	check("Finish the garden." in request and "Correct these problems" in request,"Continue and correct in one request")
	var report = Store.parse(request.split("Correct these problems and carry on.\n")[1].get_slice("\n",0))
	check(report.kept==[ITEM,TITLE] and report.problems.size()==bad.size(),"Only completed edits count")
	for i in bad.size():
		var issue=report.problems[i]
		check(issue.edit==Store.parse(JSON.stringify({"edit":bad[i]})).edit and issue.message!="","Model receives rejected edit and message "+str(i))
		check(live[i]==issue.message and result.notes[i]==issue.message,"Review and live feedback show the message alone "+str(i))
	check(Store.apply(w,result.plan).world==result.world,"Proposal replays")
	var unlock={"op":"patch","table":"props","id":"sign","value":{"mesh":{"profile":"atelier","locked":false}}}
	bot.answers=[{"ops":[unlock]}]
	result=await Draft.extend("Unlock the design of Sign.",w,{},bot,"",{})
	check(result.plan.ops==[unlock] and not result.world.props.sign.mesh.locked and not bot.answers,"The person can unlock a design through the model")
	var drop={"op":"remove","table":"scripts","id":"run"}
	bot.answers=[{"ops":[BAD_SCRIPT,drop,ITEM]},{"ops":[]}]
	result=await Draft.extend("Plant",w,{},bot,"",{})
	check(result.plan.ops==[ITEM] and "scripts.run.source" in bot.prompts.back(),"A later removal does not hide a broken script")
	w.partition={"size":32}
	var batch=[]
	for i in 40: batch.append(ITEM.merged({"id":"leaf_%d"%i},true))
	bot.page_checks=0
	bot.answers=[{"ops":batch}]
	result=await Draft.extend("Plant",w,{},bot,"",{})
	check(result.plan.ops==batch and bot.page_checks==1,"Build pages once for a good reply")
	bot.answers=[{"ops":[TITLE,ITEM]},{"ops":[FIX]}]
	result=await Draft.extend("Plant",w,{},bot,"",{})
	check(result.plan.ops==[ITEM,FIX] and "page rejected" in bot.prompts.back() and "River" in bot.prompts.back(),"Feed page failure back with its edit")

func interruption():
	var last={"type":"response.incomplete","response":{"output":[{"type":"message","content":[{"type":"output_text","text":JSON.stringify({"ops":[ITEM]})}]}]}}
	var event=Protocol.completion("data: "+JSON.stringify(last)+"\n\n")
	check(Model.Feedback.finished(event.partial)==[ITEM],"Keep output delivered only in the incomplete event")
	var partial='{"ops":['+JSON.stringify(ITEM)+","+JSON.stringify(BAD_SCRIPT)+","+JSON.stringify(TITLE)
	var cut=Protocol.completion("data: "+JSON.stringify({"type":"response.output_text.delta","delta":partial})+'\n\ndata: {"type":"response.incomplete","response":{"incomplete_details":{"reason":"max_output_tokens"}}}\n\n')
	bot.answers=[cut,"not JSON",{},{"ops":[FIX]}]
	var result=await Draft.extend("A garden",Store.blank(),{},bot,"",{})
	check(result.plan.ops==[ITEM,TITLE,FIX],"Keep a complete edit after a broken script, even without the final comma")
	var prompt=bot.prompts[-3]
	check("max_output_tokens" in prompt and "scripts.run.source" in prompt and '"kept":[' in prompt,"Incomplete response includes the cause, rejected script and kept edits")
	check("not JSON" in bot.prompts[-2] and "an ops array" in bot.prompts[-1],"Explain each subsequent failure")
	check(bot.prompts.size()>=4 and result.world.items.leaf.name=="Fern","No cap on corrections")

func roles():
	var w = Brief.compile(preload("res://tests/specialists_test.gd").WORLD,Store.blank()).world
	w.props.sign={"name":"Sign","kind":"sign","zone":"main","pos":[2,-2]}
	w=Brief.compile(preload("res://tests/site_roles_test.gd").DESIGN,w).world
	w.enemies.foe={"name":"Foe","zone":"main","pos":[8,8]}
	var actor={"table":"actors","id":"ada"}
	var enemy={"table":"enemies","id":"foe"}
	var zone={"table":"zones","id":"main"}
	var write={"op":"patch","table":"props","id":"sign","value":{"text":"Hello"}}
	var cases={
		"general":[{},{"ops":[TITLE]}],"writing":[SIGN,{"text":"Hello"}],"textures":[SIGN,{"texture":"stone"}],
		"modeling":[SIGN,{"scale":2}],"level":[{},{"ops":[write]}],"gameplay":[{},{"ops":[ITEM]}],
		"combat":[enemy,{"hp":42}],"quests":[{},{"ops":[ITEM]}],"animation":[actor,{"patrol":[[1,2],[3,4]]}],
		"lighting":[{},{"ops":[{"op":"project","value":{"theme":{"mood":"bright"}}}]}],
		"simulation":[actor,{"speed":2}],"sculpting":[SIGN,{"profile":"urn"}],"surfaces":[SIGN,{"pattern":"brass"}],
		"voices":[actor,{"profile":"warm"}],"acting":[actor,{"mood":"happy"}],"rigging":[actor,{"style":"pilot"}],
		"progression":[{},{"points":1}],"tactics":[enemy,{"style":"rush"}],
		"structures":[{},{"commands":["Build a 10 by 8 gallery room named Hall at (0, -8)."]}],
		"continuity":[{},{"command":"Keep 3 autosaves"}],"translation":[{},{"command":"Set dialogue language to es"}],
		"archivist":[{},{"command":'Record fact home: Main’s name is "Main" from zones.main.name'}],
		"terrain":[zone,{"command":"Set the biome of Main to snow"}],
		"architecture":[{"table":"props","id":"haven"},{"command":"Set the doorway width of Haven to 3 meters"}],
		"detail":[{"table":"props","id":"vessel"},{"command":"Give Vessel detail distances of 8 and 24 meters"}],
		"partition":[{},{"command":"Enable world partitioning"}],"atlas":[{},{"command":"Enable texture streaming"}]}
	for task in preload("res://tests/specialists_test.gd").TASKS:
		var scope={} if task[1]=="world" else {"table":task[1].get_slice(".",0),"id":task[1].get_slice(".",1)}
		cases[task[0]]=[scope,{"command":task[2]}]
	check(cases.size()==Model.roles().size(),"Role inventory")
	for role in Model.roles():
		var entry=cases[role]
		bot.answers=["broken response",entry[1]]
		var review={}
		var plan=await bot.request("@"+role+" Edit this.",w,entry[0],"auto","",review)
		check(plan.has("ops") and review.calls==2 and "broken response" in bot.prompts[-1] and "instead of JSON" in bot.prompts[-1],role+" correction · "+str(plan.get("error",""))+" "+str(review.get("notes",[])))

func proposals():
	var w=Store.blank()
	w.props.sign={"name":"Sign","kind":"sign","zone":"main","pos":[1,1]}
	bot.answers=[{"commands":["Build a 10 by 8 gallery room named Hall at (0, -8).","Paint it with Where."]},{"command":"Give Hall front and back doors."}]
	var structures=await bot.request("@structures Build a gallery.",w,{})
	check(structures.get("ops",[]).size()==2 and "Paint it with Where." in bot.prompts[-1] and "Hall" in bot.prompts[-1],"Keep valid commands and compile the correction against the new room")
	bot.answers=[{"ops":[{"op":"remove","table":"props","id":"sign"},ITEM]},{"ops":[{"op":"put","table":"items","id":"flower","value":{}}]}]
	var assigned=await Brief.team("@gameplay new: Add a leaf and flower.",w,{},bot)
	check(assigned.get("world",{}).get("items",{}).has_all(["leaf","flower"]) and assigned.world.props==w.props and "new-record task" in bot.prompts[-1],"Keep authorized operations in a mixed handoff")
	var task={"role":"writing","target":"props.sign","request":"Say hello."}
	for assignment in ["@writing props.sign: Say hello.","Say hello."]:
		bot.answers=["bad worker",{"text":"Hello"}]
		if assignment=="Say hello.":bot.answers=["bad director",{"writing":"Say hello."}]+bot.answers
		var team=await Brief.team(assignment,w,SIGN,bot)
		check(team.world.props.sign.text=="Hello" and "bad worker" in bot.prompts[-1] and "bad worker" in str(team.repairs),"Team worker and repairs")
		if assignment=="Say hello.":check("bad director" in bot.prompts[-3],"Focused director feedback")
	bot.answers=[{"tasks":[task]},{"tasks":[{"role":"level","target":"new","request":"Build a sign."}]},{"ops":[{"op":"put","table":"props","id":"sign","value":w.props.sign}]}]
	var team=await Brief.team("Add a sign.",Store.blank(),{},bot)
	check(team.get("world",{}).get("props",{})==Store.parse(Store.encode(w)).props and "unknown record" in bot.prompts[-2],"Team director corrects the target")
	bot.answers=[{"places":[42]},{"places":[{"name":"Field","object":"Light"}]}]
	team=await Brief.team("Trail: Find a light.",Store.blank(),{},bot)
	check(team.has("world") and "Expected a place record" in bot.prompts[-1],"Trail correction")
	bot.answers=["bad plan",{"text":"Fresh"}]
	var plan=await Planner.prepare("For Sign, ask writing to say Fresh.",w,{},bot)
	check(plan.get("world",{}).get("props",{}).get("sign",{}).get("text")=="Fresh" and "bad plan" in bot.prompts[-1] and "bad plan" in str(plan.repairs),"Plan worker feedback")
	w.bindings={"sign":{"component":"lamp"}}
	w.components={"lamp":{"look":{"red":"0.5"}}}
	for shared in [false,true]:
		bot.answers=[{"id":"lamp","look":{"red":"bad_variable"}},{"id":"lamp","look":{"red":"0.9"}}]
		var review={"proposal":JSON.stringify(w.components.lamp),"note":"More red"}
		var output=await Component.request(bot,"Glow",w,SIGN.merged({"shared":shared}),"",review)
		check(output.has("ops") and "bad_variable" in bot.prompts[-1] and "More red" in bot.prompts[-1] and review.notes.size()==1,"Component revision and shared definition")

func stops():
	var w=Store.blank()
	w.props.sign={"name":"Sign","kind":"sign","zone":"main","pos":[1,1]}
	bot.answers=[{"ops":[ITEM,BAD_SCRIPT]},bot.plan_account.problem(429),{"text":"Never"}]
	var team=await Brief.team("@gameplay new: Plant.\n@writing props.sign: Say never.",w,{},bot)
	check(team.get("plan",{}).get("ops")==[ITEM] and bot.answers.size()==1 and "429" in str(team.repairs),"A usage limit stops further handoffs and keeps finished edits")
	bot.answers=[{"text":"Fresh"},bot.plan_account.problem(401),{"text":"Never"}]
	var trial=await Planner.prepare("For Sign, ask writing to say Fresh. For Sign, ask textures to use wood.",w,{},bot)
	check(trial.get("world",{}).get("props",{}).get("sign",{}).get("text")=="Fresh" and trial.planning.blocked and "401" in str(trial.repairs) and bot.answers.size()==1,"Keep stopped plans for review without approving untested edits")
	for code in [401,429]:
		bot.answers=[{"ops":[ITEM, BAD_SCRIPT]},bot.plan_account.problem(code),{"ops":[FIX]}]
		var result=await Draft.extend("A garden",Store.blank(),{},bot,"",{})
		check(result.plan.ops==[ITEM] and str(code) in str(result.notes) and bot.answers.size()==1,"Stop with completed edits on HTTP "+str(code))
	bot.answers=[{"ops":[ITEM,BAD_SCRIPT]},{"ops":[FIX]}]
	var stop = func(_messages):bot.cancel_request()
	bot.correction.connect(stop,CONNECT_ONE_SHOT)
	var plan=await bot.request("Plant",Store.blank(),{})
	check(plan.ops==[ITEM] and bot.answers.size()==1,"Cancel during correction keeps the valid edit")

func endings():
	var w=Store.blank()
	w.props.sign={"name":"Sign","kind":"sign","zone":"main","pos":[1,1]}
	bot.answers=[{"ops":[ITEM,BAD_SCRIPT]},{"ops":[]},{"ops":[FIX]}]
	var result=await Draft.extend("Plant",w,{},bot,"",{})
	check(result.plan.ops==[ITEM] and bot.answers.size()==1 and "scripts.run.source" in str(result.notes),"An empty list ends the run and keeps the edits")
	bot.answers=[{"ops":[],"next":"Add a leaf."},{"ops":[ITEM]}]
	result=await Draft.extend("Plant",w,{},bot,"",{})
	check(result.plan.ops==[ITEM] and not "Correct these problems" in bot.prompts[-1],"An empty list with next continues")
	for reply in [{"ops":[],"missing":["Rain"]},{"missing":["Rain"]}]:
		bot.answers=[reply,{"ops":[FIX]}]
		result=await Draft.extend("Add rain",w,{},bot,"",{})
		check(result.plan.ops==[] and "Rain" in str(result.notes) and bot.answers.size()==1,"Show missing behavior and end")
		bot.answers=[reply,{"ops":[FIX]}]
		var review={}
		var plan=await bot.request("@writing Add rain",w,SIGN,"auto","",review)
		check(plan=={"ops":[]} and "Rain" in str(review.notes) and bot.answers.size()==1,"A specialist can report missing behavior")
	bot.answers=[{"ops":[]}]
	var drafted=await Draft.extend("A garden",Store.blank(),{},bot,"",{})
	check(drafted.plan.ops==[] and not bot.answers,"A prompt can end without edits")
	for reply in [{},{"next":"More"},{"ops":null}]:
		bot.answers=[reply,{"ops":[ITEM]}]
		result=await Draft.extend("Plant",w,{},bot,"",{})
		check(result.plan.ops==[ITEM] and "Correct these problems" in bot.prompts[-1],"Missing or malformed ops is not completion "+str(reply))
	for partial in ["","{\"ops\":[","{\"ops\":[]}"]:
		bot.answers=[{"error":"Dropped","partial":partial},{"ops":[ITEM]}]
		result=await Draft.extend("Plant",w,{},bot,"",{})
		check(result.plan.ops==[ITEM] and not bot.answers,"Recover an interrupted reply with no edits")
	bot.answers=[{},{"text":"Fresh"}]
	var team=await Brief.team("@writing props.sign: Leave it.\n@writing props.sign: Say fresh.",w,{},bot)
	check(team.get("world",{}).get("props",{}).get("sign",{}).get("text")=="Fresh","A finished worker lets the next one run")

func person_problems():
	var w=Store.blank()
	w.props.sign={"name":"Sign","kind":"sign","zone":"main","pos":[1,1],"text":"Hello"}
	bot.answers=["Which sign do you mean? I see two.",{"ops":[ITEM]}]
	var result=await Draft.extend("Plant",w,{},bot,"",{})
	check("Which sign do you mean?" in result.get("error","") and bot.answers.size()==1,"A question goes to the person")
	bot.answers=[{"ops":[ITEM],"next":"More"},"Which sign?",{"ops":[FIX]}]
	result=await Draft.extend("Plant",w,{},bot,"",{})
	check(result.plan.ops==[ITEM] and "Which sign?" in str(result.notes) and bot.answers.size()==1,"A later question keeps the edits")
	bot.answers=[{"commands":["Build a 10 by 8 gallery room named Hall at (0, -8).","Where?"]},{"commands":[]}]
	var review={}
	var plan=await bot.request("@structures Build a gallery.",w,{},"auto","",review)
	check(plan.get("ops",[]).size()==1 and "Where?" in str(review.notes) and bot.answers.size()==1,"Keep valid commands beside a question")
	bot.answers=[{"text":"Hello"},{"text":"Never"}]
	var team=await Brief.team("@writing props.sign: Say hello.",w,{},bot)
	check(team.has("error") and bot.answers.size()==1,"A task that already matches stops at the person")
	w.goals={"grand_tour":{"name":"Grand Tour","steps":[]}}
	var trip="In Orchard, light a red lantern. Then in Harbor, use a blue console."
	var Trips=preload("res://addons/grove/plan_model.gd")
	var calls=bot.prompts.size()
	result=await Trips.translate(trip+' Call the trip "Grand Tour".',w,{},bot)
	check("goal name" in result.get("error","") and bot.prompts.size()==calls,"Report a title the person must change without a model call")
	w.goals={}
	w.props.orchard_lantern={"name":"Orchard Lantern","kind":"lantern","zone":"main","pos":[4,4]}
	bot.answers=[{"places":["Orchard","Harbor"]},{"places":["Grove","Harbor"]}]
	result=await Trips.translate(trip,w,{},bot)
	check("already in use" in result.get("error","") and bot.answers.size()==1,"Report a place name the person must change")
	var Focus=preload("res://addons/grove/focus_plan.gd")
	var ctx={"world":w,"focus":SIGN,"revision":"r"}
	bot.answers=[{"text":"Hello"},{"text":"Never"}]
	review={"preview":func(edit):return Focus._preview(ctx,edit)}
	plan=await bot.request("@writing Say hello",w,SIGN,"auto","",review)
	check("already matches" in plan.get("error","") and bot.answers.size()==1,"An unchanged object goes to the person")

func locks():
	var w=Store.blank()
	w.props.sign={"name":"Sign","kind":"box","zone":"main","pos":[1,1],"mesh":preload("res://runtime/atelier.gd").recipe("assembly",0,"dune")}
	w.props.sign.mesh.locked=true
	var edit={"op":"patch","table":"props","id":"sign","value":{"mesh":{}}}
	bot.answers=[{"ops":[ITEM,edit,TITLE],"next":"More"},{"ops":[FIX]}]
	live.clear()
	var result=await Draft.extend("Plant",w,{},bot,"",{})
	check(result.get("plan",{}).get("ops")==[ITEM,TITLE] and bot.answers.size()==1 and "Unlock the design of Sign" in str(result.notes) and not live,"A locked design goes to the person and keeps the other edits")
	check(result.world.props.sign==w.props.sign,"The locked design stays unchanged")
	bot.answers=[{"ops":[edit]},{"ops":[FIX]}]
	result=await Draft.extend("Change the sign",w,{},bot,"",{})
	check("Unlock the design of Sign" in result.get("error","") and bot.answers.size()==1,"A reply with only a locked edit ends the run")
	bot.answers=[{"commands":["Set the asset seed of Sign to 19.","Build a 10 by 8 gallery room named Hall at (0, -8)."]},{"commands":[]}]
	var review={}
	var plan=await bot.request("@structures Build a gallery.",w,{},"auto","",review)
	check(plan.get("ops",[]).size()==1 and "Unlock the design of Sign" in str(review.notes) and bot.answers.size()==1,"A locked design in a command goes to the person")
	var Focus=preload("res://addons/grove/focus_plan.gd")
	var ctx={"world":w,"focus":SIGN,"revision":"r"}
	bot.answers=[{"ops":[{"op":"patch","table":"props","id":"sign","value":{"scale":2}},edit]},{"ops":[]}]
	review={"preview":func(next):return Focus._preview(ctx,next)}
	plan=await bot.request("@general Change the sign",w,SIGN,"auto","",review)
	check(plan.get("ops",[]).size()==1 and "Unlock the design of Sign" in str(review.notes) and bot.answers.size()==1,"Focused editing treats the lock the same way")
	w.partition={"size":32}
	bot.answers=[{"ops":[ITEM,TITLE,edit]},{"ops":[]}]
	result=await Draft.extend("Plant",w,{},bot,"",{})
	check(result.plan.ops==[ITEM] and bot.answers.size()==1 and "Unlock the design of Sign" in str(result.notes),"A page failure beside a lock still ends at the person")

func extra_fields():
	var w=Store.blank()
	w.props.sign={"name":"Sign","kind":"sign","zone":"main","pos":[1,1]}
	bot.answers=[{"ops":[ITEM],"summary":"Added a leaf.","notes":[1]}]
	var result=await Draft.extend("Plant",w,{},bot,"",{})
	check(result.plan.ops==[ITEM] and not bot.answers and not result.notes,"Keep edits beside a summary")
	bot.answers=[{"ops":[],"summary":"Done"},{"ops":[ITEM]}]
	result=await Draft.extend("Plant",w,{},bot,"",{})
	check(result.plan.ops==[] and bot.answers.size()==1,"A summary beside an empty list still ends the run")
	var hall="Build a 10 by 8 gallery room named Hall at (0, -8)."
	for case in [["general",{"ops":[ITEM],"next":"More"}],["structures",{"commands":[hall],"summary":"A hall"}],
		["structures",{"commands":[hall],"ops":[]}],["continuity",{"command":"Keep 3 autosaves","next":"More"}]]:
		bot.answers=[case[1],{"ops":[]}]
		var review={}
		var plan=await bot.request("Edit this",w,{},case[0],"",review)
		check(plan.get("ops",[]).size()==1 and review.calls==1 and not review.notes,"Ignore extra reply fields "+str(case))
	bot.answers=[{"commands":[hall,"Paint it with Where."],"summary":"A hall"},{"commands":[]}]
	var kept=await bot.request("@structures Build a gallery.",w,{})
	check(kept.get("ops",[]).size()==1 and "Paint it with Where." in bot.prompts[-1],"Keep valid commands beside a summary and a bad command")
	bot.answers=[{"writing":"Say hello.","summary":"One task"},{"text":"Hello"}]
	var team=await Brief.team("Say hello.",w,SIGN,bot)
	check(team.get("world",{}).get("props",{}).get("sign",{}).get("text")=="Hello" and not bot.answers,"Ignore extra director fields")

func director_queue():
	var make=func(id): return {"role":"gameplay","target":"new","request":"Create "+id+"."}
	var item=func(id): return {"ops":[ITEM.merged({"id":id},true)]}
	var bad={"role":"writing","target":"props.absent","request":"Write it."}
	bot.answers=[{"tasks":[make.call("a"),bad,make.call("c")],"summary":"Three tasks"},item.call("a"),
		{"tasks":[make.call("b"),make.call("c")]},item.call("b"),item.call("c"),item.call("c")]
	var team=await Brief.team("Create three items.",Store.blank(),{},bot)
	check(team.get("world",{}).get("items",{}).keys()==["a","b","c"] and bot.answers.size()==1,"A corrected director answer runs each queued task once "+str(team.get("error","")))
	check(team.get("tasks",[]).size()==3 and "Create c." in bot.prompts[-3].get_slice("queued tasks:",1),"Tell the director which tasks were queued")

func corrected_revision():
	var w=Store.blank()
	var request={"text":"Plant"}
	bot.answers=[{"ops":[ITEM,BAD_SCRIPT]},{"ops":[FIX]}]
	var result=await Draft.extend("Plant",w,{},bot,"",request)
	check(not result.continued and Store.parse(request.proposal).ops==[ITEM,FIX],"Revise the combined edits after a correction")
	request.note="Rename it"
	var fern=ITEM.merged({"value":{"name":"Moss"}},true)
	bot.answers=[{"ops":[fern,BAD_SCRIPT]},{"ops":[]}]
	result=await Draft.extend("Plant",w,{},bot,"",request)
	check('"name":"Fern"' in bot.prompts[-2] and Store.parse(request.proposal).ops==[fern],"A second Revise uses the preview on screen")

func ignored_feedback():
	var w=Store.blank()
	w.props.sign={"name":"Sign","kind":"sign","zone":"main","pos":[1,1]}
	# Specialist edit with ignored field keeps the edit, reports once, and lets the model leave it.
	bot.answers=[{"style":"gold"},{}]
	var review={}
	var plan=await bot.request("@surfaces Make it gold.",w,SIGN,"auto","",review)
	check(plan.has("ops") and plan.ops.size()==1 and review.calls==2 and "ignored in play" in bot.prompts[-1],"Report ignored finish once and finish when left alone")
	# Build with unknown kind, unsupported skill and failing script keeps all authored edits and reports each once.
	var odd_ops=[
		{"op":"put","table":"props","id":"shelf","value":{"name":"Shelf","kind":"bookshelf","zone":"main","pos":[2,2]}},
		{"op":"put","table":"dialogue","id":"hi","value":{"text":"Hi","choices":[{"label":"Lift","requires":{"skills":{"strength":6}}}]}},
		{"op":"put","table":"scripts","id":"crash","value":{"name":"Crash","source":"var xs = []\non start:\n\tsay(xs[0])"}}
	]
	bot.answers=[{"ops":odd_ops},{"ops":[]}]
	var before_prompts = bot.prompts.size()
	var built=await Draft.extend("An odd room",Store.blank(),{},bot,"",{})
	check(built.has("world") and built.world.props.shelf.kind=="bookshelf" and built.world.dialogue.hi.choices[0].requires.skills.strength==6 and built.world.scripts.has("crash"),"Save odd edits exactly as written")
	var asked=bot.prompts[-1]
	check("bookshelf" in asked and "plain cube" in asked and "strength" in asked and "scripts.crash line 3" in asked,"Report ignored cube, skill and script error to the model · "+asked.left(400))
	check(bot.prompts.size()-before_prompts==2 and not bot.answers,"Model leaving odd items alone still finishes")
	# Model fixing the reported issues clears them without looping.
	bot.answers=[{"ops":odd_ops},{"ops":[
		{"op":"patch","table":"props","id":"shelf","value":{"kind":"box"}},
		{"op":"patch","table":"dialogue","id":"hi","value":{"choices":[{"label":"Lift","requires":{"skills":{"combat":2}}}]}},
		{"op":"patch","table":"scripts","id":"crash","value":{"source":"on start:\n\tsay(\"ok\")"}}
	]}]
	before_prompts = bot.prompts.size()
	built=await Draft.extend("An odd room fixed",Store.blank(),{},bot,"",{})
	check(built.has("world") and bot.prompts.size()-before_prompts==2 and not bot.answers and built.world.props.shelf.kind=="box","Model can fix reported items in its follow-up")
	bot.answers=[{"ops":[ITEM],"next":"More"},{"ops":[FIX]}]
	check((await Draft.extend("Plant",w,{},bot,"",{})).continued,"A continued change has no Revise")
	w.props.sign.texture="plasma"
	var clear = {"op":"patch","table":"props","id":"sign","value":{"texture":""}}
	bot.answers=[{"ops":[clear]}]
	var cleared = await Draft.extend("Clear the sign texture.",w,SIGN,bot,"",{})
	check(cleared.get("world",{}).get("props",{}).get("sign",{}).get("texture") == "" and cleared.get("notes")==[],
		"Clearing an ignored texture previews without a warning or correction")
