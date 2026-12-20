extends SceneTree
const Model=preload("res://addons/grove/model.gd")
const Production=preload("res://addons/grove/production.gd")
const Brief=preload("res://addons/grove/brief.gd")
const Store=preload("res://addons/grove/workspace.gd")
var checks=0
var failed=0
func _init(): call_deferred("run")
func expect(test:bool,what:String):
	checks+=1
	if not test:
		failed+=1
		printerr("FAILED ",what)

func run():
	var sample=Brief.compile(FileAccess.get_file_as_string("res://examples/sun_archive.brief.txt"),Store.blank())
	if "error" in sample: push_error(sample.error);quit(1);return
	var w=sample.world
	var before=w.duplicate(true)
	var actor={"table":"actors","id":"mina"}
	var prop={"table":"props","id":"vessel"}
	for test in [[actor,"Give her a deep voice","voices"],[actor,"Change her gait","rigging"],[prop,"Set roughness to 0.4","surfaces"],[prop,"Twist this mesh","sculpting"],[{"table":"items"},"Add a magazine","tactics"],[{},"Add a player build","progression"]]:
		expect(Model.role_for(test[1],test[0])==test[2],test[1])
	for entry in [[actor,"rigging","rig",{"gait":"brisk"}],[actor,"voices","voice",{"pitch":1.15}],[prop,"surfaces","finish",{"roughness":0.4}],[prop,"sculpting","mesh",{"twist":-10}]]:
		var focus=Model._target(w,entry[0],entry[1])
		var edit=Production.plan(entry[3],w,focus,entry[2])
		expect(Model.authorize(edit,entry[1])=="","valid "+entry[1])
		expect(Model.check_scope(edit,entry[0],w,entry[1])=="","target "+entry[1])
		expect(Model.authorize(edit,"writing")!="","writer cannot edit "+entry[2])
		var other={"table":"actors","id":"otis"} if focus.table=="actors" else {"table":"props","id":"moss"}
		expect(Model.check_scope(edit,other,w,entry[1])!="","target isolation "+entry[2])
		var proposed=Store.apply(w,edit)
		var expected=w.duplicate(true)
		expected[focus.table][focus.id][entry[2]].merge(entry[3],true)
		expect(expected==proposed.get("world",{}),"unrelated settings retained "+entry[1])
	var mock={"mesh":{"profile":"glb","data":"never include","credit":"Source"}}
	expect(not Production.public_record(mock).mesh.has("data") and mock.mesh.has("data"),"private model payload")
	var args=OS.get_cmdline_user_args()
	if args.size()>=2 and args[0]=="--live":
		var model=Model.new()
		root.add_child(model)
		var result=await Brief.team("@surfaces props.vessel: Set the roughness of this surface to 0.35.\n@voices actors.mina: Please set the pitch of this voice to 1.1.",w,{},model,args[1])
		print("Asset specialists · ",result.get("error",result.get("plan",{})))
		expect(result.has("world"),"model returned valid data")
		var desired=w.duplicate(true)
		desired.props.vessel.finish.roughness=0.35
		desired.actors.mina.voice.pitch=1.1
		expect(result.get("world",{})==desired,"voice and surface isolated")
		model.queue_free()
		await process_frame
	expect(before==w,"no mutation")
	print("Production specialists %d checks, %d failed"%[checks,failed])
	quit(int(failed>0))
