extends SceneTree
## Runs in a fresh process with res:// pointing at one of the repacked examples.
func _init():
	_open.call_deferred()

func _open():
	var game=load("res://main.tscn").instantiate()
	root.add_child(game)
	for i in 12:await physics_frame
	var p=game.partition_stats()
	if not p.enabled or p.error!="" or p.peak>p.capacity or p.peak==0 or game.state.world.title=="":
		push_error("Unexpected page status "+str(p))
		quit(1)
		return
	print("BOOT ",JSON.stringify({"title":game.state.world.title,"peak":p.peak,"capacity":p.capacity,"pinned":p.pinned,"zone":game.state.data.zone}))
	game.free()
	for i in 5:await process_frame
	quit()
