extends SceneTree
## Narrow local and external acting prompts, without script or speech content.
const Store=preload("res://addons/grove/workspace.gd")
const English=preload("res://addons/grove/english.gd")
const Model=preload("res://addons/grove/model.gd")
const Production=preload("res://addons/grove/production.gd")
const Brief=preload("res://addons/grove/brief.gd")
const ACTOR={"table":"actors","id":"ada"}
const OTHER={"table":"actors","id":"ivo"}
const LINE={"table":"dialogue","id":"welcome"}
const PROP={"table":"props","id":"panel"}
const SOURCE="""Disable combat, journal, progression and inventory.
Add an actor named Ada at (0, 2).
Rig Ada as a tall traveler.
Give Ada a bright voice.
Add an actor named Ivo at (-2, 2).
Rig Ivo as a compact mechanic.
Give Ivo a deep voice.
Add a console named Panel at (1, -1).
Add a line named Welcome for Ada: "Keep the lighthouse dark.".
Add a choice "Across the bay" to Welcome.
Add variant Answer to Welcome spoken by Ivo when ready is true: "Wrong signal.".
Translate Welcome into es as "El faro.".
Make Ada look sad at 65 percent.
Give Welcome a surprised expression at 80 percent."""
const CASES=[
	[ACTOR,"Make her look curious.",{"mood":"curious"}],
	[LINE,"Give this line a worried facial expression.",{"mood":"worried"}],
	[ACTOR,"Set the expression intensity to 0.35.",{"intensity":0.35}],
	[LINE,"Set the facial expression to happy at 60 percent.",{"mood":"happy","intensity":0.6}]]

class Fake extends Model:
	var reply:Dictionary
	var query:String
	func _ask(_cfg:Dictionary,_model:String,text:String)->Dictionary:
		query=text
		return {"raw":JSON.stringify(reply)}

var failures=0
var checks=0
func check(ok:bool,label:String)->bool:
	checks+=1
	if not ok:
		failures+=1
		printerr("FAILED: "+label)
	return ok

func public_only(prompt:String):
	for secret in ["lighthouse","Across the bay","Wrong signal","El faro","traveler","mechanic","bright","ready","secret-note"]:
		check(secret not in prompt,"Exclude unrelated story and appearance · "+secret)

func review(w:Dictionary,plan:Dictionary,entry:Array):
	var ref=entry[0]
	if not check(plan.has("ops"),entry[1]+" · "+plan.get("error","Missing patch")):return
	check(not Model.authorize(plan,"acting"),"authorized acting patch")
	check(not Model.check_scope(plan,ref,w,"acting"),"selected target")
	check(not Model.check_scope(plan,OTHER,w,"acting").is_empty(),"different actor")
	check(not Model.authorize(plan,"rigging").is_empty(),"rigging cannot set an expression")
	var expected=w.duplicate(true)
	expected[ref.table][ref.id].expression.merge(entry[2],true)
	check(Store.apply(w,plan).get("world")==expected,"actor, line and unrelated fields · "+entry[1])

func _init(): run.call_deferred()

func run():
	var base=Store.blank()
	var built=Store.apply(base,English.plan(SOURCE,base))
	if not check(built.has("world"),built.get("error","valid cast")):
		quit(1)
		return
	var w=built.world
	w.theme.notes="secret-note"
	var before=w.duplicate(true)
	var fake=Fake.new()
	root.add_child(fake)
	for entry in CASES:
		var ref=entry[0]
		var prompt=entry[1]
		check(Model.role_for(prompt,ref)=="acting","auto route · "+prompt)
		fake.reply=entry[2]
		var plan=await fake.request(prompt,w,ref)
		review(w,plan,entry)
		public_only(fake.query)
		var external=Model.prompt(prompt,w,ref)
		public_only(external)
		check('"table":"'+ref.table+'"' in external and '"id":"'+ref.id+'"' in external and '"expression"' in external,"single external patch")
		var altered=plan.duplicate(true)
		if altered.get("ops"):
			altered.ops[0].value["voice"]={"profile":"clear"}
			check(not Model.authorize(altered,"acting").is_empty(),"reject unrelated field")
			altered.ops[0].value.erase("voice")
			altered.ops.append(altered.ops[0].duplicate(true))
			check(not Model.check_scope(altered,ref,w,"acting").is_empty(),"reject multiple patches")
	for invalid in [{},{"mood":"mauve"},{"mood":"happy","text":"changed"},{"mood":"angry","intensity":0.5},{"intensity":1.2},{"speaker":"ivo"},{"rig":{"style":"pilot"}}]:
		fake.reply=invalid
		var rejected=await fake.request("Make her look happy.",w,ACTOR,"acting")
		check(rejected.has("error"),"deny unrelated or malformed mood "+str(invalid))
	fake.reply={"intensity":0.5,"mood":"neutral"}
	var denied=await fake.request(CASES[2][1],w,ACTOR,"acting")
	check(denied.has("error"),"intensity request cannot alter mood")
	for ref in [PROP,{},{"table":"actors","id":"missing"}]:
		fake.query=""
		var rejected=await fake.request("Give it a smile.",w,ref,"acting")
		check(rejected.has("error") and not fake.query,"reject unsupported selection before inference")
		public_only(Model.prompt("Give it a smile.",w,ref,"acting"))
	for unrigged in ["ada","ivo"]:
		var cast=w.duplicate(true)
		cast.actors[unrigged].erase("rig")
		cast.actors[unrigged].erase("expression")
		cast.dialogue.welcome.erase("expression")
		for target in [LINE,{"table":"actors","id":unrigged}]:
			fake.query=""
			var rejected=await fake.request("Have them smile.",cast,target,"acting")
			check(rejected.has("error") and not fake.query,"require rig on primary and alternate speakers")
			check("rig" in Model.prompt("Have them smile.",cast,target,"acting").to_lower(),"reject unrigged external targets")
	var stale=Model._target(w,ACTOR,"acting").duplicate(true)
	stale.record.name="Changed"
	check(Production.plan({"mood":"angry"},w,stale,"expression").has("error"),"stale selection")
	check(Model.role_for('Write "Look angry and smile."',LINE)!="acting","ignore quoted words")
	var team="@acting actors.ada: Make her look curious.\n@acting dialogue.welcome: Make the speaker look curious."
	fake.reply={"mood":"curious"}
	var batch=await Brief.team(team,w,{},fake)
	var expected=w.duplicate(true)
	expected.actors.ada.expression.mood="curious"
	expected.dialogue.welcome.expression.mood="curious"
	check(batch.get("world")==expected,batch.get("error","team isolated actor and line"))
	check(Store.apply(w,batch.get("plan",{})).get("world")==expected,"team replay")
	fake.queue_free()
	var args=OS.get_cmdline_user_args()
	if args.size()>=2 and args[0]=="--live":
		var model=Model.new()
		root.add_child(model)
		for entry in CASES:
			var plan=await model.request(entry[1],w,entry[0],"auto",args[1])
			print("Live acting ",args[1]," · ",entry[1]," → ",plan.get("error",plan.get("ops",[])))
			review(w,plan,entry)
		model.queue_free()
	await process_frame
	check(w==before,"source unchanged by proposals")
	print("Acting specialist · %d checks, %d failures"%[checks,failures])
	quit(int(failures>0))
