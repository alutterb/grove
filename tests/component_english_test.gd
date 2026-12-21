extends SceneTree
## Verify both entry points through the same project transaction boundary.
const English=preload("res://addons/grove/english.gd")
const Store=preload("res://addons/grove/workspace.gd")
const State=preload("res://runtime/state.gd")
const Brief=preload("res://addons/grove/brief.gd")
const FOCUS={"table":"props","id":"dial"}
const BUILD="""Add a console named Dial at (0, 2).
Create component Tuner.
Give Tuner a parameter goal of 3.
Give Tuner a state count of 0.
On use of Tuner set count = count + 1, flag_open = count + 1 >= goal.
For Tuner set shader red = count / goal, blue = 0.4, glow = 1.
Test Tuner after 3 uses expect count = 3, flag_open = 1.
Attach Tuner to props.dial.
Add a lantern named Second at (3, 2).
Attach Tuner to it with goal = 5."""
const RELAY="""Add an empty scene named Beyond.
Add a portal named Exit in Main at (0, -6) to Beyond at (0, 5).
Add a console named Switch in Main at (0, -2).
Create component Relay.
When Relay is used, toggle flag_unlocked.
Test Relay after 1 use expect flag_unlocked is true.
Test Relay after 2 uses expect flag_unlocked is false.
Test Relay after 1 use with flag_unlocked=true expect flag_unlocked is false.
Attach Relay to Switch.
Require unlocked is true for Exit."""
const TRIAL="""Create component Buoy with rate=2, height=1.
For Buoy set state drift=0, active=0.
When Buoy is used, toggle active.
On tick of Buoy set drift = clamp(drift + rate * dt, 0, height).
For Buoy set shader lift = drift, glow = active * (0.5 + 0.5 * sin(time)).
Test Buoy after 1 use and 10 ticks of 0.05 seconds at distance 2 with rate=1 expect active=1, drift=0.5.
Attach Buoy to it."""
var checks=0
var failed=0

func expect(ok:bool,why:String)->bool:
	checks+=1
	if not ok:
		failed+=1
		printerr("FAILED: ",why.left(300))
	return ok

func edit(w:Dictionary,s:String,focus:Dictionary={})->Dictionary:
	var before=Store.encode(w)
	var plan=English.plan(s,w,focus)
	var result=Store.apply(w,plan)
	expect(Store.encode(w)==before,"Preview mutated its source")
	return result

func _init():
	_trial()
	print("Component English · %d checks, %d failures"%[checks,failed])
	quit(int(failed>0))

func _trial():
	var base=Store.blank()
	var proposal=edit(base,BUILD)
	if not expect(proposal.has("world"),proposal.get("error","Create Tuner")):return
	var w=proposal.world
	expect(not base.has("components") and not base.has("bindings"),"Blank stays blank")
	expect(w.components.tuner.params.goal==3 and w.components.tuner.state.count==0,"Shared definition")
	expect(w.components.tuner.tests[0].uses==3 and w.components.tuner.tests[0].expect.flag_open==1,"Default test")
	expect(w.components.tuner.look.size()==3,"Shader assignments")
	expect(w.bindings.dial.component=="tuner" and w.bindings.second.params.goal==5,"Independent attachment")
	var play=State.new()
	play.reset(w)
	for i in 3:
		expect(play.interact("dial")=="","Use Dial")
	expect(play.data.flags.open and play.data.components.dial.values.count==3,"Third use sets flag")
	expect(play.data.components.second.values.count==0,"Separate state for second instance")
	for i in 5:
		expect(play.interact("second")=="" and play.data.flags.open==(i==4),"Override changes activation threshold")
	var b=Brief.compile(BUILD.replace(".\n",". "),base)
	if expect(not b.has("error"),"Brief "+str(b.get("error",""))):
		var resolved=Store.apply(base,b.plan)
		expect(resolved.get("world",{})==w,"English and Brief agree")
	var multiline=Brief.compile(BUILD,base)
	if expect(not multiline.has("error"),"Multiline "+str(multiline.get("error",""))):
		expect(Store.apply(base,multiline.plan).get("world",{})==w,"Same multiline design")
	var switch=edit(base,RELAY)
	if expect(switch.has("world"),"Plain language "+str(switch.get("error",""))):
		play.reset(switch.world)
		expect(play.interact("exit")!="" and play.data.zone=="main","Gate closed at first")
		expect(play.interact("switch")=="" and play.data.flags.unlocked,"Switch controls a global flag")
		expect(play.interact("switch")=="" and play.interact("exit")!="","A second use closes it again")
		expect(play.interact("switch")=="" and play.interact("exit")=="" and play.data.zone=="beyond","Third use permits travel")
		var door=Brief.compile(RELAY,base)
		if expect(not door.has("error"),"Brief with flag requirement "+str(door.get("error",""))):
			expect(Store.apply(base,door.plan).get("world",{})==switch.world,"Activation flag via Brief")
		var updated=edit(switch.world,"Remove test 2 from Relay.")
		expect(updated.has("world") and updated.world.components.relay.tests.size()==2 and updated.world.components.relay.tests[1].flags.unlocked==1,"Remove a test without rewriting the others")
	var deliberate=edit(w,"Set parameter goal of Tuner to 5.")
	expect(deliberate.has("world"),"Failed test leaves the edit in place")
	var repair=edit(w,"""Set parameter goal of Tuner to 5.
Remove test 1 from Tuner.
Test Tuner after 3 uses expect flag_open=0.
Test Tuner after 5 uses expect flag_open=1.
Test Tuner after 2 uses with goal=2 expect flag_open=1.""")
	expect(repair.has("world"),"Change a default and its affected tests together "+str(repair.get("error","")))
	var path="user://tuner-%d-%d.json"%[OS.get_process_id(),Time.get_ticks_usec()]
	if expect(Store.export_world(w,path)=="","Export authored project"):
		var read=Store.read_world(path)
		DirAccess.remove_absolute(path)
		expect(read.has("world") and read.world.components==w.components and read.world.bindings==w.bindings,"Reopen")
	var tuned=edit(w,"Tune goal on it to 7.",FOCUS)
	if expect(tuned.has("world"),"Tune active selection"):
		expect(tuned.world.bindings.dial.params.goal==7 and tuned.world.bindings.second.params.goal==5,"Local override")
		expect(tuned.world.components==w.components,"Defaults unchanged")
		expect(edit(tuned.world,"Reset parameter goal on it.",FOCUS).get("world",{})==w,"Restore defaults")
	var copy=edit(w,"""Duplicate component Tuner as Pointer.
Clear tests for Pointer.
Set parameter goal of Pointer to 8.
Set state count of Pointer to 2.
When Pointer is used, increase count by 2.
On use of Pointer set flag_open to count + 2 >= goal.
For Pointer set shader green = max(0, min(count / goal, 1)), and glow = abs(sin(time)).
Remove shader blue from Pointer.
Test Pointer after 3 uses, expect count=8, flag_open=true.
Detach Tuner from it.
Attach component Pointer to it.""",FOCUS)
	if expect(copy.has("world"),"Duplicate "+str(copy.get("error",""))):
		var cp=copy.world
		expect(cp.components.tuner==w.components.tuner,"Original survives edits to duplicate")
		expect(cp.components.pointer.look.green=="max(0, min(count / goal, 1))","Nested arguments")
		expect(not cp.components.pointer.look.has("blue"),"Delete one output")
		expect(cp.components.pointer.params.goal==8 and cp.components.pointer.state.count==2,"Definition defaults")
		expect(cp.bindings.dial.component=="pointer" and cp.bindings.second.component=="tuner","Swap one prop")
	var actual=edit(base,"Add a sphere named Float at (0, 0).\n"+TRIAL)
	if expect(actual.has("world"),"Continuous "+str(actual.get("error",""))):
		play.reset(actual.world)
		expect(play.interact("float")=="" and play.data.components.float.values.active==1,"Start pulse")
		for i in 10:expect(play.tick_components()=="","Run physics tick")
		expect(is_equal_approx(play.data.components.float.values.drift,1.0),"Default rate advances to 1.0 in half a second")
		var t=actual.world.components.buoy.tests[0]
		expect(t.uses==1 and t.ticks==10 and t.dt==0.05 and t.distance==2 and t.params.rate==1,"Combined test")
		var decl=edit(actual.world,"""Clear shader for Buoy.
Clear tests for Buoy.
Clear tick for Buoy.
Remove state drift from Buoy.
Remove parameter height from Buoy.
For Buoy set parameters rate = 4.
When Buoy is used, set active to 0.
Test Buoy after 2 ticks expect active=0.""")
		if expect(decl.has("world"),"Remove outputs "+str(decl.get("error",""))):
			var d=decl.world.components.buoy
			expect(d.params=={"rate":4.0} and not d.has("look") and not d.has("tick"),"Drop unused entries")
	var swap=edit(w,"""Detach Tuner from Dial.
Detach component from Second.
Delete component Tuner.""")
	if expect(swap.has("world"),"Remove component"):
		expect(not swap.world.has("components") and not swap.world.has("bindings"),"No empty maps")
	var series="""For each number from 1 to 12:
Add a box named Pad{n} at ({n}, -4).
Attach Tuner to it with goal = {n}.
End repeat."""
	var spread=edit(w,series)
	if expect(spread.has("world"),"Series "+str(spread.get("error",""))):
		for i in range(1,13):
			expect(spread.world.bindings["pad"+str(i)].params.goal==i,"Pad "+str(i))
		expect(English.plan(series,w).ops.size()==13,"One final map for a whole series")
	var fixture=edit(base,"""Add a box named Sample at (0, 0).
Create component Charge.
For Charge set state amount=8.
When Charge is used, decrease amount by 2.
Test Charge after 2 uses expect amount=4.
Attach Charge to it.""")
	expect(fixture.has("world"),"Decrease "+str(fixture.get("error","")))
	for s in ["Attach Tuner to Dial.", "Attach Tuner to Main.", "Attach Tuner to Missing.", "Attach Unknown to Dial.", "Delete component Tuner.", "Tune mystery on Second to 4.", "Tune goal on Dial to 6.\nAttach Tuner to Missing."]:
		expect(edit(w,s).has("world"),"Keep "+s)
	for s in [
		"Create component Tuner.",
		"Create component 77.",
		"Create component compound name.",
		"Test Tuner after expect count=0.",
		"Test Tuner after 3 uses expect count=bad.",
		"Test Tuner after -1 uses expect count=-1.",
		"Detach Pointer from Dial.",
		"Delete component Missing.",
		"Duplicate component Tuner as Tuner.",
		"Reset parameter goal on Dial.",
		"Tune goal on it to 2.",
		"On use of Tuner set count = 2, count = 3.",
		"On tick of Tuner set count = max(count, 2.",
		"For Tuner set shader red=0.2, blue=0.5,",
		"Give Tuner a parameter bad of 1e999.",
		"Remove test 0 from Tuner.",
		"Remove test 2 from Tuner.",
		"Remove parameter missing from Tuner.",
		"Clear tests for Unknown."]:
		expect(edit(w,s).has("error"),"Refuse "+s)
	expect(edit(w,"Tune goal on it to 5.",{"table":"props","id":"dial","single_object":true}).has("error"),"No project edits in isolated mode")
	var rejected=edit(w,"""For each name in Dial, Unknown:
Tune goal on {name} to 4.
End repeat.""")
	expect("repeat Unknown" in rejected.get("error",""),"Series error points back to rejected name")
	expect(w.bindings.second.params.goal==5 and not w.bindings.dial.has("params"),"All failures preserve previous defaults")

