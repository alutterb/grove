extends SceneTree
## The project specialist handles texture storage only, independently of
## object surfaces, polygon budgets, world page storage and model streaming.
const Store=preload("res://addons/grove/workspace.gd")
const English=preload("res://addons/grove/english.gd")
const Brief=preload("res://addons/grove/brief.gd")
const Model=preload("res://addons/grove/model.gd")
const Campaign=preload("res://addons/grove/campaign.gd")
const Migration=preload("res://runtime/migration.gd")
const REQUESTS=[
	["Give the texture budget 1536 KiB.","Set the texture budget to 1536 KiB"],
	["Use 6 layers per texture atlas.","Use 6 layers per atlas"],
	["Stream textures within 25 meters of me.","Stream textures within 25 meters"],
	["Allow 3 texture uploads per frame.","Upload 3 textures per frame"],
	["Use a texture resolution of 64 pixels.","Set texture resolution to 64 pixels"],
	["Use raw textures for storage.","Use raw textures"],
	["Show the texture monitor during play.","Show texture stats"]]
const SCOPE={"table":"zones","id":"main"}

class Fake extends Model:
	var replies=[]
	func _ask(_cfg:Dictionary,_model:String,_query:String)->Dictionary:
		if not replies:return {"error":"Unexpected call."}
		return {"raw":JSON.stringify({"command":replies.pop_front()})}

var checks=0
var failures=0
func check(ok:bool,why:String):
	checks+=1
	if not ok:
		failures+=1
		printerr("FAILED: ",why)

func _init():run.call_deferred()

func run():
	var blank=Store.blank()
	var w=Store.apply(blank,English.plan("Enable world partitioning\nEnable streaming\nAdd a bell named Halo at (1, 1)\nFinish Halo with aged copper\nSet the triangle budget for Main to 50000",blank)).world
	var source=w.duplicate(true)
	var target=w.duplicate(true)
	target.textures={"budget_kib":1536,"layers":6,"radius":25.0,"uploads":3,"size":64,"compression":"raw","monitor":true}
	var scripted=Fake.new()
	root.add_child(scripted)
	var commands=[]
	for item in REQUESTS:
		check(Model.role_for(item[0],SCOPE)=="atlas","route "+item[0])
		check("Halo" not in Campaign.query(item[0],w,SCOPE,"atlas"),"minimize context")
		var plan=Campaign.compile({"command":item[1]},w,SCOPE,"atlas")
		check(not plan.has("error") and not Model.authorize(plan,"atlas"),"authorize "+item[1])
		commands.append("@atlas world: "+item[0])
		scripted.replies.append(item[1])
	var batch="\n".join(commands)
	var reply=await Brief.team(batch,w,{},scripted)
	check(reply.get("world")==target,reply.get("error","scripted world"))
	check(Migration.fingerprint(target)==Migration.fingerprint(w),"texture settings preserve save identity")
	check(Brief.is_blank(blank) and not Brief.is_blank(Store.apply(blank,English.plan("Enable texture streaming",blank)).world),"empty detection")
	for phrase in ["Enable streaming","Disable world partitioning","Set the triangle limit to 123","Finish Halo with oak","Set the mood to noir"]:
		check(Campaign.compile({"command":phrase},w,SCOPE,"atlas").has("error"),"refuse "+phrase)
	for role in ["surfaces","textures","simulation","partition","rigging"]:
		check(not Model.authorize(English.plan("Use raw textures",w),role).is_empty(),"exclude "+role)
	check(Campaign.compile({"command":"Use raw textures"},w,{"table":"props","id":"halo"},"atlas").has("error"),"require world selection")
	check("textures" in Model.prompt("Set texture resolution to 64 pixels.",w,SCOPE,"atlas"),"external prompt")
	for option in ["","first","last"]:
		scripted.replies=["Use 4 layers per atlas","Use 3 layers per atlas"]
		var result=await Brief.team("@atlas world: Four layers.\n@atlas world: Three layers."+("\nKeep the "+option+" proposal for textures.layers." if option else ""),w,{},scripted)
		if not option:check("textures.layers" in result.get("error",""),"conflicting edits")
		else:check(result.get("world",{}).get("textures",{}).get("layers")== (4 if option=="first" else 3),"honor "+option)
	scripted.queue_free()
	var args=OS.get_cmdline_user_args()
	if args.size()>=2 and args[0]=="--live":
		var engine=Model.new()
		root.add_child(engine)
		var result=await Brief.team(batch,w,{},engine,args[1])
		print("Live @atlas world · ",result.get("error",result.get("plan",{})))
		check(result.get("world")==target,"live composed controls")
		check(Store.apply(w,result.get("plan",{})).get("world")==target,"live replay")
		engine.queue_free()
		await process_frame
	check(w==source,"review preserved original")
	print("Atlas specialist · %d checks, %d failures"%[checks,failures])
	quit(int(failures>0))
