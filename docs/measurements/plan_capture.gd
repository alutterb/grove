extends "res://tools/walkthrough.gd"
## Run the exact Return Signal proposal in a visible player. For a movie use
## --fixed-fps 20 --write-movie /tmp/route.avi with a desktop display.
const Planner=preload("res://addons/grove/planner.gd")
func _initialize():call_deferred("preview")
func preview():
	var paragraph=FileAccess.get_file_as_string("res://examples/return_signal.plan.txt")
	# Studio starts from a saved project. Use the same JSON number types.
	var origin=Store.parse(Store.encode(Store.blank()))
	var proposal=await Planner.prepare(paragraph,origin,{},null,"",Callable(),root)
	if proposal.has("error") or proposal.planning.blocked:
		printerr(proposal.get("error","Draft failed"))
		quit(1)
		return
	var expected=proposal.planning.trials[0]
	var start_frame=Engine.get_frames_drawn()
	print("Run starts ",start_frame)
	var report=await exercise(proposal.world,"Test Return Signal within 60 seconds")
	var same=report.get("world_hash")==expected.world_hash and report.get("actions")==expected.actions and report.get("signature")==expected.signature
	var data={"start_frame":start_frame,"end_frame":Engine.get_frames_drawn(),"passed":report.get("passed",false),"matched":same}
	for k in ["meters","ticks","reason","events","signature","world_hash","legs"]:data[k]=report.get(k)
	print("PLAN_FILM ",JSON.stringify(data))
	quit(int(not data.passed or not same))
