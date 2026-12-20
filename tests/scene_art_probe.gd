extends SceneTree
## Run by scene_art_test.gd after --main-pack. res:// is the pack alone.

func _init() -> void:
	call_deferred("_run")

func _run() -> void:
	var game=load("res://main.tscn").instantiate()
	game.save_prefix="user://scene-art-probe-%d-"%Time.get_ticks_usec()
	root.add_child(game)
	for i in 3: await physics_frame
	var lamp=game.props.get("lamp")
	var shown=lamp!=null and lamp.find_child("Scene",true,false)!=null and lamp.find_child("Body",true,false) is MeshInstance3D
	game.free()
	if shown: print("Packed scene art mounted")
	quit(0 if shown else 1)
