extends SceneTree
## Launch the private fixture's actual game pack, with no editor files mounted.
func _initialize():call_deferred("_run")
var issues=[]
func expect(ok:bool,label:String):
	if not ok:issues.append(label)
func _run():
	var game=load("res://main.tscn").instantiate()
	game.save_prefix="user://workshop-eight-%d-"%Time.get_ticks_usec()
	root.add_child(game)
	for _i in 5:await physics_frame
	var w=game.state.world
	expect(w.title=="Workshop Eight" and w.props.size()==8,"Pack identity")
	expect(game.props.size()==8,"All placements active")
	expect(not FileAccess.file_exists("res://addons/grove/english.gd"),"Editor stayed out of pack")
	var triangles=[0,0,0]
	for id in game.props:
		var node=game.props[id]
		var record=w.props[id]
		var dims=record.mesh.size
		var size=Vector3(dims[0],dims[1],dims[2])
		var shapes=node.find_children("*","CollisionShape3D",true,false)
		expect(shapes.size()==1 and shapes[0].shape.size.is_equal_approx(size),id+" collision")
		expect(node.position.is_equal_approx(Vector3(record.pos[0],0,record.pos[1])),id+" placement")
		for level in 3:
			var layer=node.get_node(["Solid","SolidMid","SolidFar"][level])
			var m=layer.mesh
			expect(m.get_aabb().size.is_equal_approx(size),id+" visual bounds")
			var n=m.get_faces().size()/3
			expect(n==node.get_meta("grove_lod")[level],id+" detail accounting")
			triangles[level]+=n
	print("ASSEMBLY_PACK ",JSON.stringify({"passed":issues.is_empty(),"errors":issues,"instances":game.props.size(),"totals":triangles}))
	game.free()
	quit(int(not issues.is_empty()))
