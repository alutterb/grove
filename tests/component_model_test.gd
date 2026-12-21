extends SceneTree
## Exercise the same component path for local responses and pasted proposals.
const Maker=preload("res://addons/grove/component_model.gd")
const English=preload("res://addons/grove/english.gd")
const Store=preload("res://addons/grove/workspace.gd")
const Model=preload("res://addons/grove/model.gd")
const Components=preload("res://runtime/components.gd")
const DIAL={"table":"props","id":"dial"}
const BOTH={"table":"props","id":"dial","shared":true}
const DEMO='{"id":"spark","params":{"goal":3},"state":{"score":0},"use":{"score":"score + 2","flag_open":"score + 2 >= goal"},"look":{"red":"score / 6","green":0,"glow":"1 + sin(time)"},"tests":[{"uses":2,"expect":{"score":4,"flag_open":1}}]}'
const SIMPLE='{"id":"star","look":{"blue":"0.5 + 0.5 * sin(time)"}}'
var checks=0
var failures=0

class Local:
	extends "res://addons/grove/model.gd"
	var replies=[]
	var requests=[]
	func _http(url:String,body:Dictionary={}) -> Dictionary:
		if url.ends_with("/api/tags"):return {"models":[{"name":"trial:latest"}]}
		requests.append(body)
		if replies.is_empty():return {"error":"Too many requests"}
		var next=replies.pop_front()
		if next is Dictionary:return next
		return {"raw":next} if body.has("prompt") else {"message":{"content":next}}

func _initialize():go.call_deferred()

func check(ok:bool,label:String):
	checks+=1
	if not ok:
		failures+=1
		push_error(label)
	return ok

func go():
	var w=Store.blank()
	w.props.dial={"kind":"console","zone":"main","pos":[0,0],"name":"Dial"}
	w.props.stand={"kind":"sphere","zone":"main","pos":[4,0],"name":"Stand"}
	w.theme.notes="Indigo light"
	var original=w.duplicate(true)
	await exercise(w)
	check(w==original,"Editor state stays unchanged")
	print("Component generation · %d checks, %d failures"%[checks,failures])
	quit(1 if failures else 0)

func exercise(w:Dictionary):
	check(not Maker._profile().has("error"),"Component profile")
	var prompt=Maker.prompt("React to a signal.",w,DIAL)
	for word in ["Dial","Indigo light","React to a signal.","params","state","tick","look","use"]:
		check(prompt.contains(word),"Includes "+word)
	check(not prompt.contains("Stand"),"Unrelated objects excluded")
	var notes=w.duplicate(true)
	notes.memory={"signal":{"text":"A blue signal means ready.","watch":{}}}
	check("A blue signal means ready." in Maker.prompt("Signal",notes,DIAL),"Project memory reaches the component model")
	var standalone=Maker.accept(SIMPLE,w,{})
	if not check(standalone.has("ops"),"Reusable component "+str(standalone.get("error",""))):return
	check(not standalone.ops[0].value.has("bindings"),"No attachment without selection")
	var proposal=Maker.accept(DEMO,w,DIAL)
	if not check(proposal.has("ops"),"New definition "+str(proposal.get("error",""))):return
	check(proposal.keys()==["ops"] and proposal.ops.size()==1 and proposal.ops[0].op=="project","One editor transaction")
	var result=Store.apply(w,proposal)
	if not check(result.has("world"),"World application "+str(result.get("error",""))):return
	var one=result.world
	check(one.bindings.dial.component=="spark" and not one.bindings.has("stand"),"Bound only to selection")
	check(one.props==w.props and one.theme==w.theme,"Project data preserved")
	check(Components.test_component(one.components.spark).passed,"Component checks")
	authoring_loop(one)
	var saved=Store.parse(Store.encode(one))
	check(Maker.accept('{"look":{"red":"0.25"}}',saved,DIAL).has("ops"),"Reload and retune")
	check(Maker.accept('{"id":"spark","use":{"score":"score + 1"}}',one,DIAL).has("ops"),"Author tests do not veto changes")
	check(Maker.accept('{"tests":[],"use":{"score":"score + 1"}}',one,DIAL).has("ops"),"Keep changes even if earlier tests disagree")
	check(not Maker.accept('{"id":"other","look":{"blue":"1"}}',one,DIAL).has("ops"),"Unrelated component edited")
	check(not Maker.accept(DEMO,one,{}).has("ops"),"Existing definition cannot be overwritten by a new one")
	var two=one.duplicate(true)
	two.bindings.stand={"component":"spark","params":{"goal":8}}
	two.bindings.dial.params={"goal":6}
	two.components.spark_copy={"look":{"red":"0.5"}}
	var frozen=two.duplicate(true)
	var info=Maker.prompt("Adjust glow.",two,DIAL)
	check("spark" in info and "score + 2" in info and "goal" in info,"The model sees current behavior and overrides")
	var retune='{"look":{"red":"0.5"}}'
	var forked=Store.apply(two,Maker.accept(retune,two,DIAL))
	if not check(forked.has("world"),"Forkable definition "+str(forked.get("error",""))):return
	var split=forked.world
	check(split.bindings.dial.component=="spark_copy2" and split.bindings.dial.params.goal==6,"Fork retains local settings and avoids name collisions")
	check(split.components.spark==two.components.spark and split.components.spark_copy==two.components.spark_copy,"Other definitions unchanged")
	check(split.bindings.stand==two.bindings.stand,"Other instance unchanged")
	check(split.components.spark_copy2.look.red=="0.5" and split.components.spark_copy2.look.glow=="1 + sin(time)","Merge only targeted channels")
	check(split.components.spark_copy2.tests==two.components.spark.tests,"Retain author tests")
	var shared=Store.apply(two,Maker.accept(retune,two,BOTH))
	if not check(shared.has("world"),"Shared definition "+str(shared.get("error",""))):return
	check(shared.world.components.spark.look.red=="0.5" and shared.world.components.size()==2,"Opt-in shared edit")
	check(shared.world.bindings==two.bindings,"Shared tune leaves all instance settings intact")
	check(two==frozen,"Shared source untouched")
	check(Maker.accept('{"id":"Upper","look":{"blue":0.5}}',w,DIAL).has("ops"),"Uppercase ID")
	for text in ["{\"id\":\"demo\",\"params\":{\"size\":2}}", "{\"id\":\"x\",\"look\":{\"red\":\"0\"},\"source\":\"fake\"}", "{\"id\":\"test\",\"look\":{\"unknown\":\"0\"}}", "{\"id\":\"test\",\"look\":{\"red\":\"0\"},\"bindings\":{}}", "{\"id\":\"test\",\"look\":{\"red\":\"1\"},\"shared\":true}"]:
		check(Maker.accept(text,w,DIAL).has("ops"),"Custom component "+text)
	for text in ["null", "[]", "{}", "{\"id\":\"test\",\"use\":{\"score\":\"score + 1\"}}", "{\"id\":\"test\",\"look\":{\"red\":\"missing\"}}", "{\"id\":\"test\",\"look\":{\"red\":\"time; bad\"}}", "{\"ops\":[]}", "{\"id\":\"test\",\"tests\":4}", "{\"id\":\"test\",\"state\":null}", "{\"id\":\"test\",\"use\":{\"a\":[]}}", "x".repeat(65537)]:
		check(Maker.accept(text,w,DIAL).has("error"),"Reject malformed proposal "+text.left(52))
	for focus in [{"table":"actors","id":"dial"},{"table":"props","id":"gone"},BOTH,{"shared":true},{"table":"props","id":"dial","shared":"yes"}]:
		check(Maker.accept(SIMPLE,w,focus).has("error"),"Reject invalid target "+str(focus))
	for kind in ["portal","pickup"]:
		var fixture=w.duplicate(true)
		fixture.props.dial.kind=kind
		check(Maker.accept(SIMPLE,fixture,DIAL).has("ops"),"Attach to "+kind)
	await provider(w,proposal)

func provider(w:Dictionary,proposal:Dictionary):
	var mock=Local.new()
	root.add_child(mock)
	mock.replies=['{"id":"test","use":{"score":"typo"}}',DEMO]
	var repaired=await Maker.request(mock,"Build the signal.",w,DIAL,"tiny.gguf")
	check(repaired==proposal,"One correction matches the external proposal")
	check(mock.requests.size()==2 and "typo" in mock.requests[-1].prompt and "problems" in mock.requests[-1].prompt,"A correction includes the compiler problem")
	check("Build the signal." in mock.requests[0].prompt and mock.requests[0].model=="tiny.gguf","Named bridge request")
	check(not mock._busy,"Local request released")
	mock.replies=["[]","bad",DEMO]
	check((await Maker.request(mock,"Change it",w,DIAL,"trial"))==proposal,"Ollama accepts the third answer")
	check(mock.replies.is_empty() and not mock._busy and "bad" in mock.requests[-1].messages[1].content,"Second problem reaches the model")
	check(mock.requests[-1].model=="trial:latest" and not mock.requests[-1].stream,"Model selection")
	mock.replies=[{"error":"Disconnected"},DEMO]
	check((await Maker.request(mock,"Change it",w,DIAL,"trial")).error=="Disconnected","Pass on transport errors")
	check(mock.replies==[DEMO] and not mock._busy,"No second call on transport errors")
	mock._busy=true
	check((await Maker.request(mock,"Change",w,DIAL,"trial")).has("error") and mock._busy,"Respect an existing request")
	mock._busy=false
	for focus in [{"table":"actors","id":"a"},{"table":"props","id":"missing"}]:
		check((await Maker.request(mock,"Change",w,focus,"trial")).has("error"),"No invalid target sent")
	check((await Maker.request(mock,"",w,DIAL,"trial")).has("error") and mock.replies==[DEMO],"No empty request sent")
	mock.free()

func authoring_loop(one:Dictionary):
	var plan=English.plan("Tune goal on it to 7.\nAttach Spark to Stand with goal=2.",one,DIAL)
	var edited=Store.apply(one,plan)
	if not check(edited.has("world"),"Tune through English "+str(edited.get("error",""))):return
	var w=edited.world
	check(w.bindings.stand.params.goal==2 and w.bindings.dial.params.goal==7,"Independent parameters")
	var external='{"look":{"green":"0.2"},"tests":[{"uses":3,"expect":{"score":6}}]}'
	var changed=Store.apply(w,Maker.accept(external,w,DIAL))
	if not check(changed.has("world"),"Review the selected object's revised look"):return
	w=changed.world
	var new_id=w.bindings.dial.component
	check(new_id!="spark" and w.components[new_id].tests.size()==2 and w.components.spark.tests.size()==1,"Tests appended to fork only")
	var engine=Components.new()
	if not check(engine.setup(w)=="","Real generated program"):return
	var player={"zone":"main","components":Components.initial(w),"hp":100,"pos":[0,0],"flags":{}}
	check(engine.use(player,"dial")=="" and not player.flags.open,"First instance below threshold")
	check(engine.use(player,"stand")=="" and player.flags.open,"Second instance has its own threshold")
	check(player.components.dial.values.score==2 and player.components.stand.values.score==2,"Isolated counters")
	var partial=DIAL.merged({"single_object":true})
	check(English.plan("Tune goal on it to 3.",w,partial).has("error"),"Paged editor declines project edits")
	check(Maker.accept(external,w,partial).has("error"),"Paged scope has no component authority")

