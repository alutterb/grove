extends "res://docs/measurements/portable_gallery.gd"
## Live turntables of six restored designs, each using the same display rig
## as the stills. Render with --fixed-fps 20 --resolution 1280x800.
const SHOTS=[
	["lens","pbr",-0.8,0.53,55],
	["lyra","pbr",0.55,-0.57,45],
	["tide","pbr",0.14,1.04,45],
	["haven","pbr",-0.94,0.46,45],
	["orbit","pbr",-0.8,0.43,45],
	["arcade","plain",-0.52,-0.21,34],
	["arcade","pbr",-0.21,0.17,45],
	["arcade","detail",0.0,0.25,45],
	["arcade","shell",0.17,-0.14,50]]
func _run():
	var blank=Store.blank()
	var reply=Store.apply(blank,Import.plan(RESTORE,blank))
	if reply.has("error"):return failed(reply.error)
	light_table()
	var timeline=[]
	for shot in SHOTS:
		var id=shot[0]
		var view=shot[1]
		var spec=reply.world.props[id].mesh
		fit_geometry(spec,view)
		timeline.append(Engine.get_frames_drawn())
		for i in shot[4]:
			var f=float(i)/float(shot[4])
			compose(id,spec,lerpf(shot[2],shot[3],f),view)
			if view=="detail":
				camera.position.x+=0.62*(f-0.5)
				camera.size*=lerpf(1.26,0.88,f)
			if id in ["lens","orbit"]:camera.size*=0.91
			await process_frame
	print("REEL ",timeline)
	quit()
