extends SceneTree
const Store = preload("res://addons/grove/workspace.gd")
const English = preload("res://addons/grove/english.gd")
var checks = 0
var failures = 0
func check(value,why):
	checks+=1
	if not value:
		push_error(why)
		failures+=1

func _init():
	var path = "user://grove-qa-%s.json" % Time.get_ticks_usec()
	var file = FileAccess.open(path,FileAccess.WRITE)
	var raw = FileAccess.get_file_as_string("res://examples/last_relay.json")
	file.store_string(raw)
	file.close()
	var current = Store.new(path)
	check(current.open()=="","Fixture opens")
	var before = current.world.duplicate(true)
	var rev = current.revision
	var valid = {"op":"patch","table":"props","id":"mast","value":{"scale":1.25}}
	for content in [
		{"op":"remove","table":"actors","id":"mara"},
		{"op":"remove","table":"zones","id":"relay"},
		{"op":"patch","table":"dialogue","id":"hello","value":{"choices":[{"label":"Hello","next":"missing"}]}},
		{"op":"patch","table":"props","id":"mast","value":{"script":"res://inject.gd"}},
		{"op":"patch","table":"props","id":"mast","value":{"pos":[null,"far"]}},
		{"op":"patch","table":"props","id":"mast","value":{"scale":INF}},
		{"op":"patch","table":"props","id":"mast","value":{"scale":-1}},
		{"op":"project","value":{"custom":{"future":"hello"}}}
	]:
		var kept=Store.apply(current.world,{"ops":[valid,content]})
		check(kept.has("world") and current.world==before,"Keep content "+str(content))
	for invalid in [
		null,[],{},true,"patch",{"op":"erase"},{"op":"patch","table":"scripts","id":"mast","value":{"scale":1.2}},
		{"op":"put","table":"actors","id":"mara","value":{"name":"Duplicate"}},
		{"op":"project","value":{"zones":{}}},
		{"op":"remove","table":"props","id":"bloom","more":"command"},
		{"op":"project","value":{"title":"Unauthorised"},"bogus":1},
		{"op":"put","table":"zones","id":"../../../outside","value":{"name":"Bad"}}
	]:
		var failed = Store.apply(current.world,{"ops":[valid,invalid]})
		check("error" in failed,"Invalid edit must abort batch "+str(invalid))
		check(before==current.world and current.revision==rev,"Failed edit did not mutate the source")
	check(raw==FileAccess.get_file_as_string(path),"Failed edits did not change file")
	var result = Store.apply(current.world,{"ops":[valid]})
	check(result.has("world"),"Legitimate edit")
	check(before==current.world and current.revision==rev,"Preview cannot mutate original")
	check(Store.compare(before,result.world).size()==1,"One actual changed field")
	check(current.commit(result.world,rev)=="","Commit")
	check(current.world.props.mast.scale==1.25 and current.revision!=rev,"New revision")
	check(FileAccess.get_file_as_string(path+".bak")==raw,"Backup")
	check(current.commit(before,rev)!="","Refuse stale preview")
	check(current.travel(true)=="" and current.world==before,"Undo")
	check(current.travel(false)=="" and current.world==result.world,"Redo")
	var other = Store.new(path)
	check(other.open()=="" and other.world==current.world,"Reopen current revision")
	check(other.commit(before,other.revision)=="","Second instance edits disk")
	check(current.travel(true)!="","Stale history cannot overwrite another editor")
	check(current.open()=="" and current.world==before and current.future.is_empty(),"Reload and reset history")
	var fresh = Store.blank()
	var story = FileAccess.get_file_as_string("res://examples/last_relay.txt")
	var made = Store.apply(fresh,English.plan(story,fresh))
	check(made.has("world") and Store.encode(made.world)==raw,"Full script rebuild")
	check(not fresh.actors and not fresh.props and fresh.zones.main.style=="empty","Fresh sky remains empty")
	for suffix in ["",".bak",".grove-tmp"]:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(path+suffix))
	print("Workspace ",checks," checks, ",failures," failures.")
	quit(1 if failures else 0)
