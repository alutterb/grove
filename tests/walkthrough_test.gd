extends "res://tools/walkthrough.gd"
## No hand-authored waypoints. Fresh layouts are generated from seeds.
var checks=0
var failures=0
var layouts=0
var traveled=0.0
var detours=0
var base="user://walkthrough-%d-%d"%[OS.get_process_id(),Time.get_ticks_usec()]

func expect(ok:bool,label:String):
	checks+=1
	if not ok:
		printerr("FAILED ",label)
		failures+=1

func _generated():
	var seen={}
	var routes={}
	for n in [1,7,173,419,11043,45273,410233,2134001,878129760,980924000]:
		var world=generate(n)
		var before=Store.encode(world)
		var result=await exercise(world,"Complete Finish within 45 seconds")
		expect(result.get("passed",false),"seed %d — "%n+str(result.get("reason",result.get("error",""))))
		if result.get("passed",false):
			layouts+=1
			traveled+=result.meters
			detours+=result.legs
			expect(result.legs>=3 and result.turn_ticks>0 and result.shape_queries>100,"Path re-evaluated on seed %d"%n)
			expect(result.meters>=20.0 and result.meters<50.0,"Plausible distance to target")
			expect(result.ticks<=45*HZ and result.ticks>320,"Tick bounds")
			expect(result.events.size()==1 and result.events[0].end.target=="beacon","Physical target acquired")
			expect(not seen.has(result.world_hash),"Distinct layout")
			seen[result.world_hash]=true
			var route=JSON.stringify(result.inputs).sha256_text()
			expect(not routes.has(route),"Input sequence adapts to geometry")
			routes[route]=true
			expect(result.inputs[-2][1]==KEY_E and result.inputs[-1][2]==0,"Interaction and release via key events")
			expect(Store.encode(world)==before and game==null,"World intact and simulation released")
			expect(pressed.is_empty() and not Input.is_key_pressed(KEY_UP),"No held controls")
			print("Course %d · %.2f m · %d segments · %d physics ticks"%[n,result.meters,result.legs,result.ticks])

func _seed_replay():
	var path=base+".report.json"
	var report=await command(["--seed","173","Complete Finish within 1 second","--report",path])
	expect(not report.get("passed",true) and report.get("reason")=="Time budget exhausted" and report.ticks==60,"Short test times out with a reproducible reason")
	expect(pressed.is_empty(),"Timeout releases input")
	expect(FileAccess.file_exists(path),"Failure saved")
	var old=FileAccess.get_sha256(path)
	var repeat=await command(["--replay",path])
	expect(repeat.get("matched",false) and not repeat.passed,"Seed and controls reproduce the same failure")
	var collision=await command(["--seed","7","Complete Finish","--report",path])
	expect(collision.has("error") and FileAccess.get_sha256(path)==old,"Never overwrite a report")
	DirAccess.remove_absolute(path)
	if report.has("error"): return
	report.engine="a different engine"
	expect((await replay(report)).has("error"),"Version mismatch")
	var good=await command(["--seed","7","Play through the goal Finish."])
	expect(good.get("passed",false) and (await replay(good)).get("matched",false),"Success replay repeats exact controls")
	good.signature="altered"
	expect(not (await replay(good)).get("matched",true),"Detect input trace divergence")
	var malformed=await command(["--seed","-1","Complete Finish"])
	expect(malformed.has("error"),"Invalid seed")
	expect(parse_instruction(generate(1),"Test unknown").has("error"),"No unknown goal")
	expect(parse_instruction(generate(1),"Complete Finish within 0 seconds").has("error"),"No zero time")
	expect(parse_instruction(generate(1),"Complete Finish within 121 seconds").has("error"),"Bound runtime")

func _sealed():
	# A logical solver permits this interaction, but four connected walls
	# make it unreachable in 3D. An emulator that teleports would pass.
	var w=generate(111)
	w.props={"beacon":w.props.beacon}
	w.props.beacon.pos=[0,0]
	for i in 4:
		var p=[[0,2],[2,0],[0,-2],[-2,0]][i]
		w.props["wall_"+str(i)]={"name":"Wall","kind":"wall","zone":"main","pos":p,"yaw":90*i,"scale":1.3}
	expect(Explorer.explore(w).actions.has("goal.finish"),"The abstract witness exists")
	var path=base+".world.json"
	var report=base+".failure.json"
	var f=FileAccess.open(path,FileAccess.WRITE)
	f.store_string(Store.encode(w))
	f.close()
	var original=FileAccess.get_sha256(path)
	var blocked=await command([path,"Test the goal Finish.","--report",report])
	expect(blocked.get("reason")=="No physical route to a visible interaction point","Sealed console rejected by collider search "+str(blocked.get("reason",blocked.get("error",""))))
	if blocked.has("reason"):
		expect(blocked.meters==0 and blocked.inputs.is_empty(),"No teleportation or wall interaction")
		var same=await command(["--replay",report,path])
		expect(same.get("matched",false) and not same.passed,"World report replays the same obstruction")
		expect(FileAccess.get_sha256(path)==original,"Playback is read only")
		w.props.erase("wall_0")
		f=FileAccess.open(path,FileAccess.WRITE)
		f.store_string(Store.encode(w))
		f.close()
		var different=await command(["--replay",report,path])
		expect(different.has("error") and "changed" in different.error,"Stale replay rejected")
		var open=await command([path,"Test Finish"])
		expect(open.get("passed",false),"Removing the nearest wall opens the physical route")
	for file in [path,report]:
		if FileAccess.file_exists(file): DirAccess.remove_absolute(file)

func _authored():
	for pair in [["sky_post","Complete Delivery",2],["ridge_house","Complete Trail",1],["prism_garden","Complete Bloom",1],["glass_choir","Complete Finish",3],["salt_line","Reach low_water.done",3],["tidewatch","Complete Finish",1]]:
		var result=await command(["res://examples/"+pair[0]+".brief.txt",pair[1]])
		expect(result.get("passed",false),pair[0]+" "+str(result.get("reason",result.get("error",""))))
		if not result.get("passed",false): continue
		var zones={}
		var chat=false
		for event in result.events:
			zones[event.end.zone]=true
			if event.action.kind=="choose": chat=true
		expect(zones.size()==pair[2],"Portal travel verified in "+pair[0])
		if pair[0]=="ridge_house": expect(result.meters>21 and result.events.back().end.z < -8,"Climb into the house")
		if pair[0]=="salt_line": expect(chat,"Dialogue choices use visible keyboard indices")
		if pair[0]=="tidewatch": expect(result.meters>48,"Follow the streamed route")
		print("Authored %s · %d actions · %d zone%s · %.2f m"%[pair[0],result.actions.size(),zones.size(),"" if zones.size()==1 else "s",result.meters])

func _isolated():
	var w=generate(7)
	w.saves={"autosaves":1,"interval":5}
	var slot="user://grove_"+preload("res://runtime/migration.gd").fingerprint(w)+"_auto1.json"
	var before=FileAccess.get_sha256(slot) if FileAccess.file_exists(slot) else ""
	var result=await exercise(w,"Complete Finish")
	expect(result.get("passed",false) and result.ticks>300,"Complete past the first automatic save")
	var after=FileAccess.get_sha256(slot) if FileAccess.file_exists(slot) else ""
	expect(scratch=="" and before==after,"Private saves leave player files alone")

func _run():
	await _generated()
	await _seed_replay()
	await _sealed()
	await _authored()
	await _isolated()
	print("Autonomous traversal · %d checks, %d failures · %d generated layouts, %.2f m, %d segments"%[checks,failures,layouts,traveled,detours])
	quit(int(failures>0))
