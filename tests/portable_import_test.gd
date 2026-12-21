extends SceneTree
const Import=preload("res://addons/grove/portable.gd")
const W=Import.Store
const E=Import.English
const Export=Import.Export
const Prod=preload("res://addons/grove/production.gd")
const Sculpt=preload("res://addons/grove/assembly_model.gd")
const FORM="""Create a design named Stand sized (2, 2, 2) at (4, 0).
Add a trim box named Top to Stand at (0, 1, 0) sized (2, 0.2, 2) with bevel 0.04.
Add a body rod named Post to Stand from (0,0,0) to (0, 1, 0) with radius 0.07.
Apply oak material to Stand.
Use fitted collision for Stand at mid detail.
Exclude part Top from collision on Stand."""
var folder="user://grove-transfer-"+str(Time.get_ticks_usec())
var checks=0
var failures=0
var target="Import material from Silk onto part Top of Stand."
func check(ok:bool,description:String)->bool:
	checks+=1
	if not ok:
		failures+=1
		printerr("FAILED ",description)
	return ok

func send(text:String,w:Dictionary,scope:Dictionary={})->Dictionary:
	return W.apply(w,Import.plan(text,w,scope,folder))

func trial():
	var world=W.blank()
	var start=W.apply(world,E.plan(FORM,world))
	if not check(start.has("world"),str(start.get("error"))):return
	var w=start.world
	var silk=folder+"/Silk/"
	DirAccess.make_dir_recursive_absolute(silk)
	check(Import.plan("Apply brass material to Stand.",w,{},folder).is_empty(),"ordinary edits fall through")
	for s in [target,"Import designs from Lost.zip.","Import designs from ../Old.zip","Import material from ../Silk onto Stand.","Import designs from /.zip","Import designs from Studio.zip.\nRemove Stand."]:
		check(send(s,w).has("error"),s)
	var m=Import.Coating.images({"pattern":"ceramic","resolution":64})
	for key in m:check(m[key].save_png(silk+key+".png")==OK,"write "+key)
	check(send(target,w).has("world"),"Source maps without a credit file")
	var file=FileAccess.open(silk+"credit.txt",FileAccess.WRITE)
	file.store_line("Original test design")
	file.close()
	var state=send(target,w)
	if not check(state.has("world"),str(state.get("error"))):return
	var next=state.world
	var prop=next.props.stand
	var layer=prop.mesh.surfaces["part:top"]
	check(layer.credit=="Original test design\n" and layer.resolution==64,"preserve source")
	check(prop.mesh.surfaces.all.pattern=="oak" and w.props.stand.mesh.surfaces.size()==1,"locality")
	var focus={"table":"props","id":"stand","record":prop}
	check(not JSON.stringify(Prod.public_record(prop)).contains(layer.source.orm),"omit bytes from context")
	check(not Sculpt.query("Assemble it.",next,focus,true).contains(layer.source.orm),"omit source from example")
	for key in m:check(Import.Coating.images(layer)[key].get_data()==m[key].get_data(),key)
	var zip=folder+"/Collection.zip"
	var text="Import designs from Collection.zip."
	var result=Export.write(next,Export.parse("Export all assets as GLB with all detail levels.",next),zip)
	if not check(result.get("files")==3,str(result)):return
	var other=W.blank()
	other.zones.port={"name":"Port","style":"empty"}
	var restored=send(text,other,{"table":"zones","id":"port"})
	if not check(restored.has("world"),str(restored.get("error"))):return
	var copy=restored.world.props.stand
	check(copy.zone=="port" and [copy.pos,copy.mesh]==JSON.parse_string(JSON.stringify([prop.pos,prop.mesh],"",true,true)),"recover recipe and anchor in selected zone")
	check(Export.Atelier.collision_faces(copy.mesh)==Export.Atelier.collision_faces(prop.mesh),"reconstruct collision")
	check(send(text,w).has("error") and w.props.size()==1,"no overwrite")
	check(send(text,world,{"single_object":true}).has("error"),"scope")
	for field in ["albedo","orm","normal"]:
		var img=Import.Coating.images(layer)[field]
		img.resize(128,128)
		img.save_png(silk+field+".png")
		check(send(target,w).has("error"),"reject mismatched or oversized "+field)
		m[field].save_png(silk+field+".png")
	var reader=ZIPReader.new()
	reader.open(zip)
	for mode in ["tamper","wrong_surface","duplicate","extra","traversal"]:
		var writer=ZIPPacker.new()
		var tmp=folder+"/"+mode+".zip"
		writer.open(tmp)
		for path in reader.get_files():
			if path=="meshes/":continue
			var data=reader.read_file(path)
			if path=="manifest.json":
				var doc=W.parse(data.get_string_from_utf8())
				if mode=="wrong_surface":doc.instances[0].record.mesh.surfaces.all.pattern="steel"
				if mode=="duplicate":doc.instances.append(doc.instances[0])
				data=JSON.stringify(doc,"",true,true).to_utf8_buffer()
			elif mode=="tamper":data[-1]^=1
			Export._add(writer,path,data)
		if mode in ["extra","traversal"]:Export._add(writer,"bad.txt" if mode=="extra" else "../bad",PackedByteArray([1]))
		writer.close()
		check(send("Import designs from "+mode+".zip.",world).has("error"),"reject "+mode)
	reader.close()
	check(world.props.is_empty(),"source world unchanged")

func _initialize():
	trial()
	for path in [folder+"/Silk",folder]:
		if DirAccess.dir_exists_absolute(path):
			for f in DirAccess.get_files_at(path):DirAccess.remove_absolute(path.path_join(f))
			DirAccess.remove_absolute(path)
	print("Portable import · %d checks, %d failures"%[checks,failures])
	quit(int(failures>0))
