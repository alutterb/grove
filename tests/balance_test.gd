extends "res://tools/balance.gd"
## Compare a controlled encounter where both builds share the same field.
var checks=0
var errors=0

func expect(ok:bool,label:String):
	checks+=1
	if not ok:
		errors+=1
		push_error(label)

func _run():
	var preview=Brief.compile(FileAccess.get_file_as_string("res://examples/relay_arena.brief.txt"),Store.blank())
	if "error" in preview:
		_reject(preview.error)
		return
	var w=preview.world.duplicate(true)
	w.props={}
	w.goals={}
	w.spawn=[0,6]
	w.enemies={"a":{"name":"A","zone":"main","pos":[0,0],"hp":150,"damage":10,"tactics":{"style":"guard","interval":0.75}},
		"b":{"name":"B","zone":"main","pos":[3,0],"hp":150,"damage":10,"tactics":{"style":"guard","interval":0.75}}}
	w.items.arc.weapon={"type":"pulse","magazine":3,"reserve":12,"reload":0.5,"cooldown":0.3}
	expect(not Store.verify(w).has("error"),"valid balance fixture")
	var before=w.duplicate(true)
	_start()
	var trials={}
	for id in ["pilot","warden"]:
		for run in 2:
			var result=await _trial(w,id,"arc",50,480)
			expect(result.outcome=="clear" and result.hp>0,"completed in eight seconds")
			expect(result.reloads>0 and result.incoming>0,"received damage and reloaded")
			if run==0:
				trials[id]=result
				print("Balance • ",id," • ",result.ticks," ticks, ",result.hp," HP left, ",result.shots," shots, ",result.reloads," reloads, ",result.incoming," hits received")
			else:
				expect(result==trials[id],"repeatable controlled run for "+id)
	expect(trials.pilot.ticks<trials.warden.ticks and trials.pilot.shots<trials.warden.shots,"higher damage clears this arena faster")
	expect(w==before,"trial cannot edit game design")
	game.free()
	await process_frame
	print("Balance %d checks, %d failures"%[checks,errors])
	quit(1 if errors else 0)
