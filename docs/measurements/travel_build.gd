extends SceneTree
## Build a portable game and editable, partitioned world from one English request.
const English=preload("res://addons/grove/english.gd")
const Store=preload("res://addons/grove/workspace.gd")
const Pack=preload("res://addons/grove/pack.gd")
const SOURCE="res://examples/travel/lantern_exchange.txt"
var report={"title":"Lantern Exchange","errors":[],"checks":0}

func check(ok:bool,reason:String)->bool:
	report.checks+=1
	if not ok:report.errors.append(reason)
	return ok

func _init():
	var args=OS.get_cmdline_user_args()
	if args.size()!=1 or not args[0].is_absolute_path() or not DirAccess.dir_exists_absolute(args[0]):
		printerr("Choose an absolute output directory.")
		quit(2)
		return
	var path=args[0].path_join("build.json")
	if FileAccess.file_exists(path):
		printerr("Choose a fresh output directory.")
		quit(2)
		return
	build(args[0])
	report.passed=not report.errors
	var file=FileAccess.open(path,FileAccess.WRITE)
	if not file:
		quit(2)
		return
	file.store_string(JSON.stringify(report,"  ")+"\n")
	file.close()
	print("TRAVEL_BUILD ",report)
	quit(int(not report.passed))

func build(folder:String):
	var json=folder.path_join("Lantern-Exchange.json")
	var pack=folder.path_join("Lantern-Exchange.pck")
	if not check(not FileAccess.file_exists(json) and not FileAccess.file_exists(pack) and not DirAccess.dir_exists_absolute(json+".parts"),"Refusing to overwrite a build."):return
	var base=Store.blank()
	var plan=English.plan(FileAccess.get_file_as_string(SOURCE),base,{})
	if not check(not plan.has("error"),plan.get("error","English proposal")):return
	var result=Store.apply(base,plan)
	if not check(result.has("world"),result.get("error","English transaction")):return
	var err=Store.export_world(result.world,json)
	if not check(not err,err):return
	var reopened=Store.read_world(json)
	if not check(reopened.has("world"),reopened.get("error","Read exported game")):return
	var w=reopened.world
	if not check(w==Store.parse(Store.encode(result.world)) and w.title==report.title,"Round trip"):return
	err=Pack.build(w,pack)
	if not check(not err,err):return
	report.merge({"props":w.props.size(),"actors":w.actors.size(),"ops":plan.ops.size(),"source":FileAccess.get_sha256(SOURCE),"json":FileAccess.get_sha256(json),"pack":FileAccess.get_sha256(pack)})
