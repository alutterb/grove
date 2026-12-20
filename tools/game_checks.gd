extends SceneTree
## Run only the fixed suite for the saved project, with no write access needed.
const Store=preload("res://addons/grove/workspace.gd")
const Checks=preload("res://addons/grove/game_checks.gd")
const PATH="res://world/checks.txt"

func _initialize():call_deferred("_run")

func _finish(data:Dictionary):
	# Keep the record on a single line even in clients that split Unicode text.
	var raw=JSON.stringify(data)
	for code in [0x85,0x2028,0x2029]:
		raw=raw.replace(String.chr(code),"\\u%04x"%code)
	print("GROVE_CHECKS ",raw)
	quit(0 if data.passed else 1)

func _fail(message:String):
	_finish({"passed":false,"results":[],"error":message,"world_hash":""})

func _run():
	if OS.get_cmdline_user_args().size()!=0:return _fail("Check world/checks.txt without extra arguments.")
	var folder=DirAccess.open(PATH.get_base_dir())
	if not folder or folder.is_link(PATH.get_file()):return _fail("Use a regular world/checks.txt file.")
	var file=FileAccess.open(PATH,FileAccess.READ)
	if not file:return _fail("Could not read world/checks.txt.")
	if file.get_length()>Checks.MAX_BYTES:return _fail("Keep world/checks.txt within 16 KiB.")
	var raw=file.get_buffer(file.get_length())
	file.close()
	var source=raw.get_string_from_utf8()
	if source.to_utf8_buffer()!=raw or raw.has(0):return _fail("Use plain UTF-8 in world/checks.txt.")
	var db=Store.new()
	var problem=db.open()
	if problem:return _fail(problem)
	var report=await Checks.run(root,db.world,source)
	problem=db.check_disk()
	if problem:return _fail(problem)
	if FileAccess.get_file_as_bytes(PATH)!=raw:return _fail("The checks changed during this run. Run again.")
	report.revision=db.revision
	_finish(report)
