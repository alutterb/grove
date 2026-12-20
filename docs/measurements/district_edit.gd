extends SceneTree
## Exercise the focused editor on an isolated copy of the entire district.
const Store = preload("res://addons/grove/workspace.gd")
const Focus = preload("res://addons/grove/focus_store.gd")
const Plan = preload("res://addons/grove/focus_plan.gd")
const REQUESTS = [
	["salon0","Set the style of Salon0 to gallery.\nPaint Salon0 #569d99.\nDisable windows on Salon0."],
	["sconce0","Move Sconce0 onto Salon0 at (2, 54)."]]
var path = "user://focus-high-line-%d-%d.json" % [OS.get_process_id(),Time.get_ticks_usec()]
var report = {"edits":[],"undo":[],"redo":[]}
var editor = Focus.new()

func exercise(source: String) -> String:
	var opened = Store.read_world(source)
	if opened.has("error"):return opened.error
	report.source = opened.revision
	var issue = Store.export_world(opened.world,path)
	if issue:return issue
	issue = editor.open(path,2)
	if issue:return issue
	if editor.revision != opened.revision:return "Cloned revision differs."
	var revisions = [editor.revision]
	for request in REQUESTS:
		var proposal = Plan.english(editor.lens,request[0],request[1])
		if proposal.has("error"):return proposal.error
		if proposal.edits.keys() != [request[0]] or FileAccess.get_sha256(path)!=editor.revision:
			return "Preview changed another object or wrote to disk."
		var lens = editor.lens.stats()
		issue = editor.commit(proposal.edits,proposal.revision)
		if issue:return issue
		var stats = editor.last_write
		if stats.written_payload_pages != 1 or stats.reused_payload_pages != 3089:
			return "Unexpected page write footprint · "+str(stats)
		revisions.append(editor.revision)
		report.edits.append({"id":request[0],"prompt":request[1],"lens":lens,"writer":stats,"revision":editor.revision})
	var saved = Store.read_world(path)
	if saved.has("error"):return saved.error
	var expected = opened.world
	expected.props.salon0.level.style = "gallery"
	expected.props.salon0.level.windows = false
	expected.props.salon0.color = "#569d99"
	expected.props.sconce0.pos = [2.0,54.0]
	if expected != saved.world:return "Unexpected change after reopening the full district."
	report.checked_props = saved.world.props.size()
	for i in [1,0,1,2]:
		var back = report.undo.size()<2
		issue = editor.travel(back)
		if issue:return issue
		if editor.revision != revisions[i] or FileAccess.get_sha256(path)!=revisions[i]:
			return "History differs after reopening."
		report["undo" if back else "redo"].append(editor.revision)
	if FileAccess.get_sha256(source)!=opened.revision:return "Source changed during the run."
	return ""

func _initialize():
	var args = OS.get_cmdline_user_args()
	if args.size()!=2 or not args[0].is_absolute_path() or not args[1].is_absolute_path() or args[0].simplify_path()==args[1].simplify_path():
		push_error("After -- supply absolute paths to High-Line.json and a separate output report.")
		quit(1)
		return
	var issue = exercise(args[0])
	editor.close()
	var parts = Store.Parts.directory(path)
	if DirAccess.dir_exists_absolute(parts):
		for file in DirAccess.get_files_at(parts):
			DirAccess.remove_absolute(parts.path_join(file))
		DirAccess.remove_absolute(parts)
	for suffix in ["",".bak"]:
		if FileAccess.file_exists(path+suffix):DirAccess.remove_absolute(path+suffix)
	if issue:
		push_error(issue)
		quit(1)
		return
	var handle = FileAccess.open(args[1],FileAccess.WRITE)
	if not handle:
		push_error("Cannot write report.")
		quit(1)
		return
	report.passed = true
	handle.store_string(JSON.stringify(report,"  ")+"\n")
	handle.close()
	print("DISTRICT EDIT · %d props compared · two focused edits · two undos and redos" % report.checked_props)
	quit()
