extends SceneTree
## Compile the full English example and build a portable game.
const Store=preload("res://addons/grove/workspace.gd")
const English=preload("res://addons/grove/english.gd")
const Pack=preload("res://addons/grove/pack.gd")
const Components=preload("res://runtime/components.gd")
const PATH="res://examples/components/orrery.txt"
var result={"checks":0,"errors":[]}

func _initialize():
	var args=OS.get_cmdline_user_args()
	if check(args.size()==1 and args[0].is_absolute_path(),"Pass the absolute path of an output directory."):
		build(args[0])
	result.passed=result.errors.is_empty()
	print("ORRERY_BUILD ",JSON.stringify(result))
	quit(int(not result.passed))

func check(ok:bool,detail:String)->bool:
	result.checks+=1
	if not ok:result.errors.append(detail)
	return ok

func build(dir:String):
	var game=dir.path_join("Orrery.json")
	var pack=dir.path_join("Orrery.pck")
	if not check(not FileAccess.file_exists(game) and not FileAccess.file_exists(pack),"Choose an empty directory."): return
	var proposal=English.plan(FileAccess.get_file_as_string(PATH),Store.blank(),{})
	if not check(not proposal.has("error"),proposal.get("error","")):return
	var edit=Store.apply(Store.blank(),proposal)
	if not check(edit.has("world"),edit.get("error","No world.")):return
	var w=edit.world
	var issue=Components.validate(w)
	if not check(not issue,issue):return
	issue=Store.export_world(w,game)
	if not check(not issue,issue):return
	var reopened=Store.read_world(game)
	if not check(reopened.has("world") and JSON.parse_string(Store.encode(reopened.world))==JSON.parse_string(Store.encode(w)),"Reopen authored world"):return
	issue=Pack.build(w,pack)
	if not check(not issue,issue):return
	result.commands=FileAccess.get_file_as_string(PATH).strip_edges().split("\n").size()
	result.props=w.props.size()
	result.bindings=w.bindings.size()
	result.definitions=w.components.size()
	result.source=FileAccess.get_sha256(PATH)
	result.world=FileAccess.get_sha256(game)
	result.pack=FileAccess.get_sha256(pack)
