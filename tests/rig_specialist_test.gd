extends SceneTree
## Keep a fitted motion and all unrelated properties across a reviewed model edit.
const Model=preload("res://addons/grove/model.gd")
const Production=preload("res://addons/grove/production.gd")
const Retarget=preload("res://runtime/retarget.gd")
const Store=preload("res://addons/grove/workspace.gd")
const WHO={"table":"actors","id":"ren"}
const OTHER={"table":"actors","id":"paz"}
const REQUESTS=[
	["Set the body width multiplier to 1.17.",{"width":1.17}],
	["Change the leg length multiplier to 0.94.",{"leg_ratio":0.94}],
	["Use simple detail for this character.",{"detail":"simple"}],
	["Attach a baton with color #be5723 to the right hand.",{"accessory":{"item":"baton","socket":"right hand","color":"#be5723"}}]
]
var checks=0
var failed=0

func _init():
	_run.call_deferred()

func _check(ok:bool,label:String):
	checks+=1
	if not ok:
		printerr("FAILED: ",label)
		failed+=1

func _review(w:Dictionary,plan:Dictionary,edit:Dictionary):
	_check(Model.authorize(plan,"rigging")=="","Rigging role authorized")
	_check(Model.authorize(plan,"textures")!="","No appearance changes through a surface role")
	_check(Model.check_scope(plan,WHO,w,"rigging")=="","Selected actor only")
	_check(Model.check_scope(plan,OTHER,w,"rigging")!="","Cannot apply to a different actor")
	var expected=w.duplicate(true)
	expected.actors.ren.rig.merge(edit,true)
	var proposed=Store.apply(w,plan)
	_check(proposed.get("world")==expected,"Exact fit edit with no other changes "+str(edit))

func _run():
	var w=Store.blank()
	var rig={"style":"pilot","body":"tall","height":1.82,"width":1.02,"feet":true,"detail":"full"}
	rig.motion=Retarget.create({"body":"compact","leg_ratio":0.93},"salute")
	w.actors.ren={"name":"Ren","pos":[3,2],"zone":"main","rig":rig}
	w.actors.paz={"name":"Paz","pos":[1,2],"zone":"main"}
	var before=w.duplicate(true)
	var focus=Model._target(w,WHO,"rigging")
	for pair in REQUESTS:
		_check(Model.role_for(pair[0],WHO)=="rigging","Route "+pair[0])
		var query=Production.query(pair[0],w,focus,"rig")
		_check(not "motion" in query and not "salute" in query,"No motion snapshot in model context")
		_check(not "pilot" in query and pair[1].keys()[0] in query,"Small schema for one parameter")
		_review(w,Production.plan(pair[1],w,focus,"rig",pair[0]),pair[1])
		var extra=pair[1].merged({"style":"mechanic"})
		_check(Production.plan(extra,w,focus,"rig",pair[0]).has("error"),"Reject unsolicited field")
	var combined={"width":0.95,"detail":"simple","leg_ratio":1.04}
	_review(w,Production.plan(combined,w,focus,"rig","Adjust width and leg length and detail"),combined)
	for invalid in [{},{"position":[0,0]},{"name":"new"},{"motion":rig.motion},{"motion":null},{"width":"1.1"},{"width":0.79},{"leg_ratio":1.11},{"detail":"draft"},{"accessory":{"socket":"head","item":"pack","color":"#ffffff"}},{"accessory":{"item":"pack"}}]:
		_check(Production.plan(invalid,w,focus,"rig").has("error"),"Reject invalid rig patch "+str(invalid))
	_check(Production.plan({"width":1.1},w,{},"rig").has("error"),"Require a selection")
	var stale=focus.duplicate(true)
	stale.record.rig.erase("motion")
	_check(Production.plan({"width":1.1},w,stale,"rig").has("error"),"Reject a stale fitting")
	var args=OS.get_cmdline_user_args()
	if "--live" in args:
		var model=Model.new()
		root.add_child(model)
		for pair in REQUESTS:
			var plan=await model.request(pair[0],w,WHO,"auto",args[1])
			var field=pair[1].keys()[0]
			var actual=plan.get("error","No edit")
			if plan.has("ops"): actual=plan.ops[0].get("value",{}).get("rig",{}).get(field)
			print("Live rigging ",args[1]," · ",pair[0]," → ",actual)
			_review(w,plan,pair[1])
		model.queue_free()
		await process_frame
	_check(w==before,"Review left the source world untouched")
	print("Rigging specialist · %d checks, %d failures"%[checks,failed])
	quit(int(failed>0))
