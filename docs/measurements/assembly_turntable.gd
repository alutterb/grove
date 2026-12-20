extends "res://docs/measurements/assembly_gallery.gd"
## A continuous, uncropped inspection of the two independently drafted objects.
## Run at 20 fps, 1280x800 in Godot's movie mode, using the compatibility renderer.
func _run():
	var w=Store.blank()
	var placed=Store.apply(w,English.plan(commands(),w))
	if not placed.has("world"):return failed(placed.get("error","No world."))
	setup()
	camera.size=4.35
	camera.position=Vector3(0,3.75,12)
	camera.look_at(Vector3(0,1.22,0))
	var duo=[]
	for key in ["lens","lyra"]:
		var prop=placed.world.props[key]
		var body=MeshInstance3D.new()
		body.mesh=Atelier.mesh(prop.mesh,2,Color(prop.color))
		body.position.x=-1.45 if key=="lens" else 1.72
		base.add_child(body)
		duo.append(body)
	piece.hide()
	for i in 156:
		var t=clampf((i-13.0)/129.0,0,1)
		var spin=smoothstep(0,1,t)*TAU
		duo[0].rotation.y=spin-0.34
		duo[1].rotation.y=-spin+0.28
		await process_frame
	print("WORKSHOP_TURNTABLE ",Engine.get_frames_drawn())
	base.free()
	quit()

