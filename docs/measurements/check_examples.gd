extends SceneTree
## These checks live outside the project world and run only on private examples.
const Checks=preload("res://addons/grove/game_checks.gd")
const Brief=preload("res://addons/grove/brief.gd")
const Store=preload("res://addons/grove/workspace.gd")
var rows=[]
var failures=[]

func _initialize():
	call_deferred("run")

func exercise(key:String):
	var fixture="res://examples/"+("last_relay.json" if key=="last_relay" else key+".brief.txt")
	var source=FileAccess.get_file_as_string(fixture)
	var data=Store.parse(source) if key=="last_relay" else Brief.compile(source,Store.blank()).get("world",{})
	if data.is_empty():
		failures.append(key+" · cannot open example")
		return
	# Exercise the same number types that Studio sees after reloading the project.
	var w=Store.parse(Store.encode(data))
	var original=Store.encode(w)
	var path="res://docs/checks/"+key+".txt"
	var text=FileAccess.get_file_as_string(path)
	var result=await Checks.run(root,w,text)
	if not result.passed or result.results.size()!=4 or original!=Store.encode(w):
		var messages=[result.get("error","")]
		for row in result.results:
			if not row.passed:messages.append(str(row.line)+" "+row.reason)
		failures.append(key+" · "+" ".join(messages))
		return
	var object=result.results[1].record.split(".")
	var changed=w.duplicate(true)
	changed[object[0]][object[1]].name="Renamed for verification"
	var mismatch=await Checks.run(root,changed,result.results[1].request)
	if mismatch.passed or mismatch.results.size()!=1 or not "named" in mismatch.results[0].reason or Store.encode(w)!=original:
		failures.append(key+" · could not detect isolated rename")
		return
	var info={"sample":key,"fixture":fixture.trim_prefix("res://"),"fixture_sha256":FileAccess.get_sha256(fixture),
		"checks_sha256":FileAccess.get_sha256(path),"world_hash":result.world_hash,"assertions":result.results,
		"rename_detected":mismatch.results[0].reason}
	rows.append(info)
	print("Verified ",key," · ",result.results[-1].detail)

func run():
	var before=FileAccess.get_sha256(Store.WORLD)
	var suite=FileAccess.get_sha256("res://world/checks.txt")
	for file in DirAccess.get_files_at("res://docs/checks"):
		if file.ends_with(".txt"):await exercise(file.trim_suffix(".txt"))
	if rows.size()!=14:failures.append("Expected all fourteen standard examples")
	if before!=FileAccess.get_sha256(Store.WORLD) or suite!=FileAccess.get_sha256("res://world/checks.txt"):
		failures.append("Game or suite changed")
	var proof={"passed":failures.is_empty(),"failures":failures,"rows":rows,
		"probe_sha256":FileAccess.get_sha256("res://docs/measurements/check_examples.gd")}
	print("GAME_EXAMPLES ",JSON.stringify(proof))
	quit(int(not failures.is_empty()))
