extends SceneTree
const Studio=preload("res://addons/grove/studio.gd")
const Store=preload("res://addons/grove/workspace.gd")
const Brief=preload("res://addons/grove/brief.gd")
const Parts=preload("res://runtime/partitions.gd")
var root_path="user://focus-desk-%d"%Time.get_ticks_usec()
var dest=root_path+"/active.json"
var checks=0
var failures=0
var desk

func _init():
	_run.call_deferred()

func expect(ok:bool,what:String):
	checks+=1
	if not ok:
		failures+=1
		push_error(what+"   "+(desk.focused.error if desk.focused else desk.note.text))
	return ok

func _remove(folder:String):
	for f in DirAccess.get_files_at(folder):DirAccess.remove_absolute(folder.path_join(f))
	for sub in DirAccess.get_directories_at(folder):_remove(folder.path_join(sub))
	DirAccess.remove_absolute(folder)

func _mount():
	desk=Studio.new()
	desk.db=Store.new(dest)
	root.add_child(desk)
	desk.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	await process_frame

func _end():
	desk.free()
	await process_frame
	_remove(root_path)
	print("Focus editor · %d checks, %d failures · object, project, atlas, review and rollback"%[checks,failures])
	quit(int(failures!=0))

func _run():
	DirAccess.make_dir_recursive_absolute(root_path)
	Store.export_world(Store.blank(),dest)
	await _mount()
	desk.input.text="Use focused editing."
	await desk._submit()
	if not expect(desk.pending and not desk.focused,"Preview conversion before enabling focus"):return await _end()
	desk._discard()
	expect(not desk.db.world.has("partition"),"Cancel keeps flat document")
	desk._set_ai("claude","claude-opus-5-5")
	desk._file_command(33)
	desk._accept()
	await process_frame
	if not expect(desk.focused!=null,"Open focused editor"):return await _end()
	expect(desk.ai_backend=="" and desk.model.api_provider=="","Focused editing drops a hosted provider")
	var f=desk.focused
	expect(f.lens.stats().reads==0 and desk.db.world.is_empty(),"Blank focus keeps full graph released")
	f._create()
	if not expect(f.session.pending.get("selected")=="object_1","New object review"):return await _end()
	await f._accept()
	expect(f.session.selected=="object_1","Select new object")
	f.input.text="Make it a gold lantern named Beam."
	await f._submit()
	if not expect(f.session.pending.get("edits",{}).get("object_1",{}).get("name")=="Beam","Describe selected object"):return await _end()
	await f._accept()
	var first=f.session.store.revision
	await f._run("Color it red.")
	expect(f.session.pending and f.session.store.revision==first,"Preview is isolated")
	f._discard()
	expect(f.session.store.revision==first and not f.session.pending,"Discard drops all changes")
	await f._run("Use full editing.")
	await process_frame
	if not expect(desk.focused==null and desk.db.world.props.object_1.name=="Beam","Return to full mode"):return await _end()
	desk._file_command(31)
	desk._accept()
	desk._file_command(33)
	await process_frame
	f=desk.focused
	if not expect(f and f.atlas.visible and f.lens.stats().reads==0,"Two-zone index without object reads"):return await _end()
	f.atlas.chosen.emit("summit")
	expect(f.grid.visible and f.lens.stats().reads==0,"Zone map uses index")
	f.grid.chosen.emit(Vector2i(0,-1))
	expect(f.stage.visible and f.session.selected!="","Cell click opens real objects")
	await f._run("Cache 2 editor pages. Set preview radius to 5 meters. Preview up to 3 objects. Show editor stats. Focus on props.dispatch.")
	expect(f.session.options.cache==2 and f.session.options.radius==5 and f.session.options.limit==3 and f.session.options.stats,"Independent controls")
	expect(f.session.selected=="dispatch" and f.session.mounted.size()<=3 and f.stage.handles.has("props.dispatch"),"Distant selection drives scene")
	var initial=f.session.store.revision
	var reads=f.lens.stats().reads
	await f._run("Find bell.")
	expect(f.lens.stats().reads==reads and f.session.query=="bell","Search does not open pages")
	await f._run("Focus on props.bell. Color it red.")
	if not expect(f.session.pending and f.session.selected=="bell" and f.session.pending.edits.bell.color=="#cd4135","Selected preview across zones"):return await _end()
	expect(f.session.store.revision==initial and f.lens.world.props.bell.has("color")==false,"No write before Apply")
	f._choose("dispatch")
	expect(f.session.selected=="bell","Lock focus during review")
	await f._accept()
	var changed=f.session.store.revision
	expect(changed!=initial and Parts.read(dest).world.props.bell.color=="#cd4135","Apply publishes complete object")
	expect(f.session.store.last_write.written_payload_pages==1,"One new page")
	await f._run("Undo.")
	expect(f.session.store.revision==initial,"Undo exact revision")
	await f._run("Redo.")
	expect(f.session.store.revision==changed,"Redo exact revision")
	await f._run("Clear editor cache.")
	expect(f.lens.stats().resident==0,"Clear cached pages")
	await f._run("Hide editor stats.")
	expect(not f.usage.visible and not f.session.options.stats,"Hide diagnostics")
	await f._run("Cache 0 editor pages. Color it blue.")
	expect(f.error!="" and not f.session.pending and f.session.options.cache==2,"Reject invalid limits atomically")
	await f._run("Enable combat.")
	expect(f.error!="" and not f.session.pending and f.session.store.revision==changed,"Full editor handles gameplay settings")
	f._export(root_path+"/export.json")
	expect(Parts.read(root_path+"/export.json").world==Parts.read(dest).world,"Export active revision only")
	desk.free()
	await process_frame
	await _mount()
	f=desk.focused
	if not expect(f!=null and f.lens.stats().reads==0 and f.session.options.limit==3 and f.session.options.cache==2 and not f.session.options.stats,"Reopen with local preferences"):return await _end()
	await f._run("Focus on props.bell. Color it blue.")
	if not expect(not f.session.pending.is_empty(),"Ready to test stale write"):return await _end()
	var other=Store.new(dest)
	other.open()
	var draft=other.world.duplicate(true)
	draft.title="Edited elsewhere"
	expect(other.commit(draft,other.revision)=="","Second writer")
	await f._accept()
	expect(f.session.pending and f.error!="" and Parts.read(dest).world.title==draft.title,"Reject stale Apply and retain proposal")
	f._discard()
	f._file(2)
	expect(f.lens.world.title==draft.title,"Reload")
	await _end()
