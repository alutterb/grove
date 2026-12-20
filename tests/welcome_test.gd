extends SceneTree
## Test the Studio guide in a fresh disposable project. Production launches and
## platform dialogs terminate at their boundaries. Playtest the saved scene.
const Studio=preload("res://addons/grove/studio.gd")
const Store=Studio.Store
const Checks=preload("res://addons/grove/game_checks.gd")
const Guide=Studio.Welcome
class Probe:
	extends Studio
	var used=""
	func _launch(world:Dictionary):used=world.title
	func _standalone():used="export"
	func _ai_setup():used="ai"
	func _recovery():used="backups"
	func _support():used="support"
	func _guide_docs():used="docs"
var folder="user://welcome-%d-%d"%[OS.get_process_id(),Time.get_ticks_usec()]
var project=folder.path_join("game.json")
var marker=folder.path_join("seen")
var capture=""
var checks=0
var failures=0
var screen
var guide

func _init():run.call_deferred()

func check(ok:bool,label:String)->bool:
	checks+=1
	if not ok:
		failures+=1
		push_error(label)
	return ok

func _cleanup(path:String):
	if not DirAccess.dir_exists_absolute(path):return
	for sub in DirAccess.get_directories_at(path):_cleanup(path.path_join(sub))
	for file in DirAccess.get_files_at(path):DirAccess.remove_absolute(path.path_join(file))
	DirAccess.remove_absolute(path)

func hold(label:String):
	for i in 4:await process_frame
	var bounds=guide.get_global_rect().grow(1)
	check(bounds.encloses(guide.primary.get_global_rect()),"Action visible on "+label)
	check(bounds.encloses(guide.actions.get_global_rect()),"Tools visible on "+label+" at "+str(guide.actions.get_global_rect())+" for "+str(bounds))
	if capture:
		await RenderingServer.frame_post_draw
		check(root.get_texture().get_image().save_png(capture.path_join(label+".png"))==OK,"Capture "+label)
		print("Captured ",label)

func _create():
	screen=Probe.new()
	screen.db=Store.new(project)
	guide=screen.welcome
	guide.marker=marker
	root.add_child(screen)
	screen.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	await process_frame

func run():
	var args=OS.get_cmdline_user_args()
	if "--capture" in args:capture=args[args.find("--capture")+1]
	var sha=FileAccess.get_sha256(Store.WORLD)
	if check(DirAccess.make_dir_absolute(folder)==OK,"Private folder") and check(not Store.export_world(Store.blank(),project),"Fresh world"):
		var file=FileAccess.open(folder.path_join("checks.txt"),FileAccess.WRITE)
		file.store_line("Check the world.")
		file.close()
		await _create()
		await exercise()
		screen.free()
		Studio.Finish._cache.clear()
		Studio.Finish._pixels=0
		for i in 6:await process_frame
		_cleanup(folder)
		check(not DirAccess.dir_exists_absolute(folder),"Removed temporary workspace")
	check(sha==FileAccess.get_sha256(Store.WORLD),"Kept the original world untouched")
	print("Welcome guide · %d checks, %d failures"%[checks,failures])
	quit(int(failures>0))

func exercise():
	var blank=FileAccess.get_sha256(project)
	check(not guide.visible,"No automatic guide in tests")
	check(guide._fresh(),"Starter project is eligible")
	guide.start(true)
	if not check(guide.visible and guide.step==0 and not screen.full_screen.visible,"First time"):return
	if not check(guide.stage.handles.has("props.beacon") and screen.stage.handles.is_empty(),"Separate example scene"):return
	await hold("welcome")
	check(screen.pending.is_empty() and FileAccess.get_sha256(project)==blank,"First run reads only")
	guide.examples.get_child(2).pressed.emit()
	check("Set the mood to noir." in guide.source.text and guide.stage.preview_world.theme.mood=="noir","English mood shortcut")
	guide.restore.pressed.emit()
	check(guide.source.text==Guide.SAMPLE and guide.stage.preview_world.theme.mood=="cozy","Restore sample without changing the world")
	guide.switch_view.pressed.emit()
	check(guide.stage.handles.is_empty(),"Show empty sky")
	guide.exit_button.pressed.emit()
	check(screen.full_screen.visible and not guide.visible and FileAccess.file_exists(marker),"Skip to sky")
	guide.start(true)
	check(not guide.visible,"Remember dismissal")
	screen.input.text="Show the guide."
	screen._submit()
	check(guide.visible and guide.step==0,"English guide command")
	guide.source.text="Unknown command."
	guide.primary.pressed.emit()
	check(screen.pending.is_empty() and "Line 1" in guide.status.text,"English error feedback")
	guide.source.text=Guide.SAMPLE
	guide.primary.pressed.emit()
	if not check(not screen.pending.is_empty() and guide.own_preview and guide.secondary.text=="Discard","Preview ready"):return
	check(FileAccess.get_sha256(project)==blank,"No premature save")
	check(guide.tools.export.disabled,"Pending changes cannot be exported")
	await hold("preview")
	guide.secondary.pressed.emit()
	check(screen.pending.is_empty() and guide.source.text==Guide.SAMPLE and FileAccess.get_sha256(project)==blank,"Discard and retain instructions")
	guide.examples.get_child(3).pressed.emit()
	check(guide.source.text==Guide.SAMPLE.replace("cozy","dreamlike"),"Edit mood through text")
	guide.primary.pressed.emit()
	guide.primary.pressed.emit()
	if not check(screen.db.world.theme.mood=="dreamlike" and guide.step==1 and guide.focus.id=="beacon","Apply customized scene"):return
	var first=FileAccess.get_sha256(project)
	check(first!=blank and first==screen.db.revision,"Saved revision")
	guide.stage.picked.emit("props","blossom")
	check(guide.focus.id=="blossom","Pick nearby tree")
	guide.stage.picked.emit("props","beacon")
	check(guide.focus.id=="beacon" and guide.source.text==Guide.EDIT,"Return to Beacon")
	guide.examples.get_child(2).pressed.emit()
	check(guide.source.text==Guide.EDIT.replace("gold","blue"),"Update color without discarding text")
	guide.examples.get_child(1).pressed.emit()
	await hold("object")
	guide.primary.pressed.emit()
	if not check(guide.own_preview and screen.pending.world.props.beacon.texture=="metal","Scoped natural-language edit"):return
	check(FileAccess.get_sha256(project)==first and screen.pending.world.props.fern==screen.db.world.props.fern,"Keep other objects unchanged")
	guide.switch_view.pressed.emit()
	check(not guide.stage.preview_world.props.beacon.has("texture"),"Saved side of comparison")
	guide.switch_view.pressed.emit()
	check(guide.stage.preview_world.props.beacon.texture=="metal","Proposed side of comparison")
	await hold("change")
	guide.primary.pressed.emit()
	if not check(guide.step==2 and host_ready(),"Apply the object edit"):return
	var keys=guide.inline_actions.find_children("*","Label",true,false).map(func(item):return item.text)
	check("Left / Right" in keys and "Page Up / Down" in keys,"Guide includes keyboard camera controls")
	check(guide.exit_button.text=="Back to editor","Guide exit matches AI setup")
	await hold("play")
	guide.primary.pressed.emit()
	check(not guide.visible and screen.used=="Firefly Grove","Play the saved project")
	var saved=Store.read_world(project)
	check(saved.world.props.beacon.text=="The path is lit.","Saved the change on disk")
	var played=await Checks.run(root,saved.world,"Complete First light within 30 seconds.")
	check(played.passed,"Playable goal in real player "+str(played).left(480))
	var current=FileAccess.get_sha256(project)
	screen.free()
	await process_frame
	DirAccess.remove_absolute(marker)
	await _create()
	guide.start(true)
	check(not guide.visible,"Existing projects stay in the editor")
	screen.input.text="Give it a red metal finish."
	screen._file_command(54)
	check(guide.visible and guide.step==2 and guide.inspection,"Project menu on an existing world")
	for key in ["ai","backups","export","docs","support"]:
		guide.show_guide()
		guide.tools[key].pressed.emit()
		check(not guide.visible and screen.used==key,"Studio action "+key)
	screen._file_command(54)
	guide.secondary.pressed.emit()
	check(guide.step==1,"Edit existing project")
	guide.source.text="Paint it blue."
	guide.primary.pressed.emit()
	guide.exit_button.pressed.emit()
	check(not screen.pending.is_empty() and screen.full_screen.visible and not guide.visible,"Transfer proposal to full review")
	screen._discard()
	check(FileAccess.get_sha256(project)==current and screen.input.text=="Give it a red metal finish.","Keep project and unfinished editor prompt")
	screen._file_command(54)
	guide.secondary.pressed.emit()
	guide.source.text="Paint it blue."
	guide.primary.pressed.emit()
	var other=Store.new(project)
	check(other.open()=="","Open second workspace")
	var replacement=other.world.duplicate(true)
	replacement.title="Newer work"
	check(other.commit(replacement,other.revision)=="","Commit a different revision")
	var updated=FileAccess.get_sha256(project)
	guide.primary.pressed.emit()
	check(guide.own_preview and guide.visible and not screen.pending.is_empty() and FileAccess.get_sha256(project)==updated,"Detect concurrent edits")
	guide.secondary.pressed.emit()
	guide.close()

func host_ready()->bool:
	return screen.pending.is_empty() and screen.db.world.props.beacon.texture=="metal" and screen.db.revision==FileAccess.get_sha256(project)

