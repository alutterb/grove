extends SceneTree
const Store=preload("res://addons/grove/workspace.gd")
const English=preload("res://addons/grove/english.gd")
const Components=preload("res://runtime/components.gd")
const Checks=preload("res://addons/grove/game_checks.gd")
const Impact=preload("res://addons/grove/impact.gd")
const Kit=preload("res://addons/grove/component_export.gd")
const Model=preload("res://addons/grove/component_model.gd")
const State=preload("res://runtime/state.gd")
const Rehearsal=preload("res://addons/grove/rehearsal.gd")
const RECIPE="""Add an empty scene named Yard.
Add a sphere named Knob in Main at (0, 2).
Add a portal named Gate in Main at (3, 1) to Yard at (0, 0).
Require ready is true for Gate.
Create component Clockwork with goal=3.
Give Clockwork a state count of 0.
Give Clockwork a state dwell of 0.
On use of Clockwork set count = count + 1, flag_ready = count + 1 >= goal.
On tick of Clockwork set dwell = dwell + dt * flag_ready.
For Clockwork set shader red = count / goal, blue = 0.4, glow = 1.
Test Clockwork after 3 uses and 4 ticks of 0.05 seconds expect count = 3, flag_ready = true, dwell = 0.2.
Attach Clockwork to Knob."""
const SUITE="""Check the world.
Check component Clockwork.
Expect a link from components.clockwork to props.gate within 2 steps.
Expect no continuity findings.
Rehearse Clockwork.
Use Knob.
Expect locked Gate.
Use Knob.
Expect component Knob count is 2.
Use Knob.
Advance components by 4 ticks.
Expect component props.knob dwell is 0.2.
Expect unlocked Gate.
Use Gate.
Expect zone Yard.
End rehearsal."""
var n=0
var fails=0
func expect(ok:bool,label:String)->bool:
	n+=1
	if not ok:
		fails+=1
		push_error(label.left(230))
	return ok

func _init():
	run.call_deferred()

func run():
	await exercise()
	print("Native components · %d checks, %d failures"%[n,fails])
	quit(int(fails>0))

func exercise():
	var blank=Store.blank()
	var large={"params":{},"state":{},"use":{},"look":{"glow":"p69"},"tests":[]}
	for i in 70:
		large.params["p%d"%i]=i
		large.state["s%d"%i]=0
		large.use["s%d"%i]="s%d + p%d + flag_f%d"%[i,i,i]
		large.use["flag_g%d"%i]="1"
		large.tests.append({"uses":1,"expect":{"s%d"%i:i}})
	var all={"uses":1,"flags":{},"expect":{}}
	for i in 70:
		all.flags["f%d"%i]=true
		all.expect["s%d"%i]=i+1
	large.tests.append(all)
	var bulk=Components.test_component(large)
	expect(bulk.passed and bulk.checks==140,"Keep large components · "+str(bulk.get("error","")))
	expect(not Components.test_component({"state":{"n":0},"use":{"n":"n+1"},"tests":[{"uses":4097,"expect":{"n":4097}}]}).passed,"Keep the step budget")
	var edited=Store.apply(blank,English.plan(RECIPE,blank))
	if not expect(edited.has("world"),str(edited.get("error","No world"))):return
	var w=edited.world
	var stored=Components.initial(w)
	stored.knob.speed=0.05
	expect(not Components.valid(w,stored),"Reject saved speed below 0.1")
	stored.knob.speed=0.1
	expect(Components.valid(w,stored),"Allow the minimum saved speed")
	var trial=w.components.clockwork.duplicate(true)
	trial.tests=[{"dt":0.000001,"expect":{"time":0}}]
	expect(not Components.test_component(trial).passed,"Reject a time step below 0.00001")
	trial.tests[0].dt=0.00001
	expect(Components.test_component(trial).passed,"Allow the minimum time step")
	var suite=await Checks.run(root,w,SUITE)
	expect(suite.passed,"Saved test suite "+JSON.stringify(suite).right(770))
	var bad=SUITE.replace("dwell is 0.2","dwell is 0.25")
	var failed=await Checks.run(root,w,bad)
	expect(not failed.passed and failed.results[-1].steps==7,"First failure")
	var miss=await Checks.run(root,w,"Check component absent.")
	expect(not miss.passed,"Missing definition")
	expect(Rehearsal.run("Rehearse R.\nAdvance components by 5000 ticks.",w).has("error"),"Tick work bounded")
	var old=JSON.stringify(w)
	var invalid=Store.apply(w,English.plan("On use of Clockwork set count = count + 2.",w))
	expect(invalid.has("world") and not Components.test_component(invalid.world.components.clockwork).passed,"Saved test reports the failure after applying")
	expect(JSON.stringify(w)==old,"Rollback leaves input unchanged")
	var edit=Store.apply(w,English.plan("For Clockwork set shader blue = 0.2.",w))
	if not expect(edit.has("world"),"Revised shader"):return
	var delta=Impact.changes(w,edit.world)
	expect(delta.changed==["components.clockwork"] and delta.rows.any(func(r):return r.key=="props.gate"),"Pending component impact")
	var t=Impact.trace(w,"components.clockwork")
	expect(t.rows.any(func(r):return r.key=="props.gate" and r.route==["components.clockwork","flags.ready","props.gate"]),"Signal chain")
	var parts=Kit.files("clockwork",w.components.clockwork)
	if not expect(parts.has("files"),parts.get("error","Native source")):return
	var script=GDScript.new()
	script.source_code=parts.files["clockwork.gd"]
	if not expect(script.reload()==OK,"Independent Node script"):return
	var instance=script.new()
	root.add_child(instance)
	var shader=Shader.new()
	shader.code=parts.files["clockwork.gdshader"]
	var mat=ShaderMaterial.new()
	mat.shader=shader
	instance.material=mat
	var sim=State.new()
	sim.reset(w)
	for step in 16:
		if step%3==0:
			instance.activate()
			expect(sim.interact("knob")=="","Activate")
		else:
			instance.advance(0.05)
			expect(sim.tick_components()=="","Advance")
		expect(instance.values==sim.data.components.knob.values,"Native and Grove agree in step "+str(step))
		expect(instance.flags==sim.data.flags,"Shared outputs")
	expect(mat.get_shader_parameter("grove_slot_0")==6.0,"Uniform mapping")
	instance.free()
	var item=Model.accept(parts.files["clockwork.json"],blank,{})
	expect(not item.has("error") and Store.apply(blank,item).world.components==w.components,"Round trip")
	var path="user://kit%d.zip"%Time.get_ticks_usec()
	var result=Kit.archive(w,path)
	if expect(result.get("checks")==3,"Write kit"):
		var archive=ZIPReader.new()
		expect(archive.open(path)==OK,"Open kit")
		for f in parts.files:
			expect(archive.read_file("clockwork/"+f).get_string_from_utf8()==parts.files[f],"Archive "+f)
		archive.close()
		expect(Kit.archive(w,path).has("error"),"Preserve prior archive")
		DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	for corrupt in [{"params":{"x":1}},{"state":{"charge":INF}},{"state":{"charge":0},"tick":{"charge":"charge; print(1)"}},{"use":{"flag_bad name":"1"}},{"state":{"bad[]":0}},{"state":{"tick_ok":"2"}},{"tick":{"speed":"foo(9)"}},{"tests":false},{"tests":[{"uses":-1,"expect":{"time":0}}]},{"tests":[{"ticks":5000,"expect":{"time":0}}]},{"look":{"green":"a.b"}}]:
		expect(not Components.test_component(corrupt).passed,"Refuse malformed definition")
	for example in ["orrery","garden"]:
		var text=FileAccess.get_file_as_string("res://examples/components/"+example+".txt")
		var built=Store.apply(blank,English.plan(text,blank))
		if not expect(built.has("world"),example+" · "+str(built.get("error","Build"))):continue
		expect(built.world.bindings.size()>=7,"Multiple instances")
		for name in built.world.components:
			var exported=Kit.files(name,built.world.components[name])
			expect(exported.has("files"),name+" · "+str(exported.get("error","Export")))
