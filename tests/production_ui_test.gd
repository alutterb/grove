extends SceneTree
## Use the same menu, viewport, actor audition and allocation actions as the editor and player.
const Studio=preload("res://addons/grove/studio.gd")
const Store=preload("res://addons/grove/workspace.gd")
const Brief=preload("res://addons/grove/brief.gd")
const Game=preload("res://runtime/game.gd")
const Production=preload("res://addons/grove/production.gd")
var path="user://grove-ui4-%s.json"%Time.get_ticks_usec()
var checks=0
var failures=0
func expect(ok:bool,message:String):
	checks+=1
	if not ok:
		failures+=1
		push_error(message)

func _init(): call_deferred("run")
func run():
	var f=FileAccess.open(path,FileAccess.WRITE)
	f.store_string(Store.encode(Store.blank()))
	f.close()
	var s=Studio.new()
	s.db=Store.new(path)
	root.add_child(s)
	s.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	await process_frame
	var archive=Brief.compile(FileAccess.get_file_as_string("res://examples/sun_archive.brief.txt"),Store.blank())
	s._preview(archive.world,{},[],true)
	expect(s.pending.world.title=="Sun Archive" and not s.db.world.actors,"preview sample")
	s._follow("production")
	expect("3 voiced lines" in s.info.get_parsed_text() and "2 rigs" in s.info.get_parsed_text(),"report includes cast")
	s._follow({"table":"props","id":"vessel"})
	await process_frame
	expect("TRIS" in s.info.get_parsed_text() and "Normal" in s.info.get_parsed_text(),"surface thumbnails")
	s._follow({"table":"actors","id":"mina"})
	s._follow("clip:Walk")
	expect(s.stage.preview_clip=="Walk","walk clip in viewport")
	s._follow("listen:welcome")
	expect(s.preview_voice.speaker=="mina" and s.preview_voice.duration()>1,"audition prepared clip")
	s._accept()
	expect(not s.preview_voice.playing() and s.db.world.title=="Sun Archive","stop audition on commit")
	s._select("props","storm")
	var revision=s.db.revision
	var old=s.db.world.duplicate(true)
	s._import_glb("res://examples/assets/Armillary.glb","Grove · original Armillary sample for this project",s.focus.get("id",""),s.db.revision)
	expect(s.pending.world.props.storm.mesh.profile=="glb" and not s.pending.world.props.storm.mesh.credit.is_empty(),"import attributed geometry")
	expect(s.db.world==old and s.db.revision==revision,"uncommitted import")
	expect(s.pending.world.props.storm.finish==old.props.storm.finish and s.pending.world.props.storm.pos==old.props.storm.pos,"placement and material retained")
	var large=s.pending.world.props.storm.mesh.data
	expect(large.length()>1024 and not s.info.get_parsed_text().contains(large.left(200)),"hide raw triangles")
	expect(not s.Model.prompt("Give it a blue finish",s.pending.world,s.focus,"surfaces").contains(large.left(200)),"keep GLB data out of local context")
	s._accept()
	expect(s.db.world.props.storm.mesh.profile=="glb","GLB committed")
	s._history(true)
	expect(s.db.world==old,"undo import")
	var arena=Brief.compile(FileAccess.get_file_as_string("res://examples/relay_arena.brief.txt"),Store.blank())
	s._preview(arena.world,{},[],true)
	s._follow("production")
	expect("PLAYER BUILDS" in s.info.get_parsed_text(),"build preview")
	s._accept()
	s.free()
	await process_frame
	var g=Game.new()
	g._world_path=path
	root.add_child(g)
	await process_frame
	expect(g.panel=="build" and g.state.data.build.id.is_empty(),"withhold gameplay before selection")
	g._on_command("custom","pilot")
	expect(g.hud.custom_points.combat==3,"preset allocation")
	g._on_command("point",["speech",1])
	expect(g.hud.custom_points.get("speech",0)==0,"over-budget rejected")
	g._on_command("point",["combat",-1])
	g._on_command("point",["speech",1])
	expect(g.hud.custom_points.combat==2 and g.hud.custom_points.speech==1,"reallocate")
	g._on_command("begin","pilot")
	expect(g.panel=="" and g.state.skill("speech")==2 and g.state.data.build.id=="pilot","custom stats applied")
	var b=g.state.data.build.duplicate(true)
	expect(g.quicksave(path+".save")=="" and g.quickload(path+".save")=="" and g.state.data.build==b,"custom build persists")
	g.open_panel("pause")
	expect(g.panel=="pause","pause with profile")
	g.free()
	await process_frame
	for suffix in ["",".bak",".save",".save.bak"]:
		if FileAccess.file_exists(path+suffix): DirAccess.remove_absolute(path+suffix)
	print("Production UI %d checks, %d failures"%[checks,failures])
	quit(int(failures>0))
