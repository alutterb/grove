extends "res://docs/measurements/assembly_gallery.gd"
## First drafts from two independent language agents, both supplied only with
## the brief, format constraints and the same two English manuals.
const Brief=preload("res://addons/grove/brief.gd")

func _run():
	var args=OS.get_cmdline_user_args()
	if not args:return failed("Choose a new output directory, optionally with --render.")
	folder=args[0]
	if not DirAccess.dir_exists_absolute(folder) or not DirAccess.get_files_at(folder).is_empty():return failed("Use an empty directory.")
	var render="--render" in args
	if render:setup()
	for id in ["lens","lyra"]:
		var file="res://docs/measurements/05L-"+id+"-first.txt"
		var request=FileAccess.get_file_as_string(file)
		var w0=Store.blank()
		var result=Store.apply(w0,English.plan(request,w0))
		var brief=Brief.compile(request,w0)
		var row={"id":id,"source":request.sha256_text(),"brief_error":brief.get("error",""),"english_error":result.get("error","")}
		info.items.append(row)
		if not result.has("world"):
			printerr(id, " ",row.english_error)
			continue
		row.same=brief.get("world")==result.world
		var prop=result.world.props[id]
		var spec=prop.mesh
		row.parts=spec.design.parts.size()
		row.triangles=[]
		row.pieces=0
		for p in spec.design.parts:row.pieces+=int(p.get("copies",1))
		for level in [2,1,0]:
			var n=Atelier.count(spec,level)
			if n!=Atelier.mesh(spec,level).get_faces().size()/3:return failed("Triangle count disagrees.")
			row.triangles.append(n)
			if render and not await capture(id,prop,level,-0.32,str(level)):return failed("Capture failed.")
		if render and not await capture(id,prop,2,2.70,"back"):return failed("Reverse failed.")
	print("ASSEMBLY_BLIND ",JSON.stringify(info))
	if base:base.free()
	quit()
