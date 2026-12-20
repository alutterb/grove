extends SceneTree
const Store=preload("res://addons/grove/workspace.gd")
const English=preload("res://addons/grove/english.gd")
const Model=preload("res://addons/grove/model.gd")
const Atelier=preload("res://runtime/atelier.gd")
const Assembly=Model.AssemblyModel
const FOCUS={"table":"props","id":"switch"}
const REQUEST="Assemble a signal on a stand."
class Mock extends Model:
	var reply={}
	var sent=[]
	func _ask(_cfg:Dictionary,_override:String,query:String)->Dictionary:
		sent.append(query)
		return {"raw":JSON.stringify(reply)}

var checks=0
var failures=0
func check(ok:bool,message:String):
	checks+=1
	if not ok:
		printerr(message)
		failures+=1

func _initialize():call_deferred("_run")
func _run():
	var w=Store.blank()
	w=Store.apply(w,English.plan("Add a console named Switch at (3, 2).\nAdd a box named Unrelated at (-3, 2).",w)).world
	var primer="Create a design named Paint sized (1,1,1) at (4, 2).\nSet the body color of Paint to #323456."
	check(Store.apply(w,English.plan(primer,w)).has("error"),"color alone cannot save an empty asset")
	var colored=Store.apply(w,English.plan(primer+"\nAdd a body box named Frame to Paint at (0,0,0) sized (1,1,1).",w))
	check(colored.has("world") and colored.world.props.paint.mesh.inks.body=="#323456","palette before geometry")
	var words="Build a design named Stool at (3, 4) by stacking four slim trim boxes named Legs then a wide body box named Seat."
	var layered=Store.apply(w,English.plan(words,w))
	check(layered.has("world") and layered.world.props.stool.pos==[3.0,4.0] and Atelier.count(layered.world.props.stool.mesh)==60,"from adjectives")
	check(preload("res://addons/grove/brief.gd").compile(words,w).get("world")==layered.get("world"),"same in Brief")
	var measured=Store.apply(w,English.plan("Create a design named Light by stacking two dark boxes named Feet sized (0.2, 0.2, 0.2) then a large light ball named Globe.",w))
	check(measured.has("world") and measured.world.props.light.mesh.design.parts[0].copies==2,"two supports")
	var mock=Mock.new()
	root.add_child(mock)
	var orig=w.duplicate(true)
	mock.reply={"parts":Assembly.EXAMPLE.duplicate(true)}
	check(Model.role_for(REQUEST,FOCUS)=="sculpting","automatic routing")
	check(Model.role_for("Design a lamp from named parts",FOCUS)=="sculpting","prose routing")
	check(Model.role_for(REQUEST,{})!="sculpting","requires a prop")
	var external=Model.prompt(REQUEST,w,FOCUS)
	check(external.contains('"id":"switch"') and external.contains('"ops"') and external.contains('"parts"') and not external.contains("Unrelated"),"external scoped schema")
	var plan=await mock.request(REQUEST,w,FOCUS)
	check(mock.sent.size()==1 and "Unrelated" not in mock.sent[0] and REQUEST in mock.sent[0],"minimum context")
	check(plan.has("ops") and plan.ops.size()==1 and plan.ops[0].id=="switch" and plan.ops[0].value.keys()==["mesh"],"selected mesh only")
	var made=Store.apply(w,plan).world
	var m=made.props.switch.mesh
	var thin=m.duplicate(true)
	thin.design.parts[1].size[0]=0.0005
	check("0.001" in Atelier.validate(thin),"Reject a part below the minimum thickness")
	thin.design.parts[1].size[0]=0.001
	check(Atelier.validate(thin)=="","Allow the minimum thickness")
	check(m.kind=="assembly" and m.design.parts.size()==2 and m.design.title=="Switch","named design")
	check(made.props.switch.kind=="console" and w==orig and made.props.unrelated==w.props.unrelated,"retain identity and project state")
	for level in 3:
		var mesh=Atelier.mesh(m,level)
		check(mesh.get_faces().size()==3*Atelier.count(m,level),"cost equals output")
		check(mesh.get_aabb().size.is_equal_approx(Vector3(m.size[0],m.size[1],m.size[2])),"fitted dimensions")
		var edit=m.duplicate(true)
		edit.design.parts[0].radius=0.095
		check(Atelier.mesh(edit,level).get_faces()!=mesh.get_faces(),"part values in cache key")
		check(Atelier.mesh(m,level)==mesh,"unchanged mesh stays shared")
	var locked=Store.apply(made,English.plan("Lock the design of Switch.",made)).world
	check((await mock.request(REQUEST,locked,FOCUS)).has("error") and mock.sent.size()==1,"locked before inference")
	var copy=made.duplicate(true)
	copy.props.switch.mesh.size=[3,2,1]
	var other=await mock.request(REQUEST,copy,FOCUS)
	check(other.ops[0].value.mesh.size==[3,2,1],"existing bounds retained")
	var support={"name":"Legs","shape":"box","size":[0.1,0.5,0.1],"channel":"trim","layout":"pair"}
	var top={"name":"Seat","shape":"box","size":[1.8,0.15,0.5],"channel":"body","layout":"single"}
	mock.reply={"parts":[support,top]}
	for layout in ["pair","corners","single","bad"]:
		support.layout=layout
		var trial=await mock.request(REQUEST,w,FOCUS)
		if layout=="bad":
			check(trial.has("error"),"reject unknown layout")
			continue
		var proposed=Store.apply(w,trial).world.props.switch.mesh
		check(Atelier.count(proposed)=={"pair":36,"corners":60,"single":24}[layout],"solve "+layout)
		check(is_equal_approx(proposed.design.parts.back().at[1],0.575),"stack touches")
		check(is_equal_approx(proposed.size[0],1.8) and is_equal_approx(proposed.size[1],0.65),"preserve generated proportions")
	for reply in [{"ops":[]},{"parts":[]},{"parts":[[],null]},{"parts":Assembly.EXAMPLE,"size":[1,1,1]},{"parts":[Assembly.EXAMPLE[0],Assembly.EXAMPLE[0]]},{"parts":[Assembly.EXAMPLE[0],{"shape":"script"}]}]:
		mock.reply=reply
		check((await mock.request(REQUEST,w,FOCUS)).has("error"),"reject bad model output")
	for patch in [{"anchor":"Cap"},{"copies":32,"step":[0,0,0]},{"step":[1,2,3]},{"orbit":{"axis":"q","at":[]},"copies":4},{"anchor":{}},{"channel":false},{"rotate":[0,0,0]},{"radius":0},{"start":[NAN,0,0]},{"start":[0,1,0]},{"end":[0,INF,0]},{"name":"\nBad"},{"detail":3},{"script":"any"},{"vary":0.5}]:
		var bad=m.duplicate(true)
		bad.design.parts[0].merge(patch,true)
		check(Atelier.validate(bad)!="","invalid recipe was accepted")
	var huge=m.duplicate(true)
	huge.design.parts=[]
	for i in 9:
		huge.design.parts.append({"shape":"box","name":"Frame"+str(i),"channel":"body","at":[0,0,0],"size":[1,1,1],"copies":32,"step":[1,0,0]})
	check(Atelier.validate(huge).contains("256"),"expanded instance limit")
	mock.free()
	print("Assembly model · %s checks, %s failures"%[checks,failures])
	quit(int(failures>0))
