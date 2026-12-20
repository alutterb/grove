extends SceneTree

const Model = preload("res://addons/grove/model.gd")
const Store = preload("res://addons/grove/workspace.gd")
const LINE = {"table":"dialogue","id":"greet"}
const PROP = {"table":"props","id":"chest"}
const ACTOR = {"table":"actors","id":"keeper"}
var issues = 0
var checks = 0

class Mock:
	extends "res://addons/grove/model.gd"
	var sent = []
	var out = '{"texture":"stone"}'
	func _http(url:String,body:Dictionary={}) -> Dictionary:
		if url.ends_with("/api/tags"):
			return {"models":[{"name":"remote","remote_host":"example.com"},{"name":"example-cloud:9b"},{"name":"local:latest"}]}
		sent.append(body)
		if url.ends_with("/api/chat"): return {"message":{"content":out}}
		return {"raw":out}

func _initialize():
	call_deferred("_go")

func _check(ok:bool,label:String):
	checks += 1
	if not ok:
		issues += 1
		printerr("FAILED: ",label)

func _patch(scope:Dictionary,fields:Dictionary) -> Dictionary:
	return {"ops":[{"op":"patch","table":scope.table,"id":scope.id,"value":fields}]}

func _go():
	var w = {
		"version":1,"title":"Relay","theme":{"mood":"desert","graphics":"ps2","voice":"philosophical"},
		"start":"relay","spawn":[0,7],"zones":{"relay":{"name":"Relay 09","style":"desert"}},
		"actors":{"keeper":{"name":"Mara Vale","zone":"relay","pos":[-1,1],"dialogue":"greet"}},
		"dialogue":{"greet":{"text":"Welcome.","choices":[{"label":"Close"}],"speaker":"keeper"}},
		"props":{"chest":{"kind":"crate","name":"Chest","zone":"relay","pos":[1,1]}},
		"items":{},"factions":{},"quests":{},"enemies":{}
	}
	var before = w.duplicate(true)
	for k in Model.roles():
		_check(not Model._config(k).has("error"), "valid role "+k)
	for pair in [
		["Give it a rusty metal texture","textures"],["Write a line about the town","writing"],
		["Make it say “rust in our veins”","writing"],["Add a wooden crate","level"],
		["Make it smaller","modeling"],["Make it twice as big","modeling"],["Give the keeper a patrol","animation"],
		["Make the mood horror","lighting"],["Give me a quest with two choices","quests"],
		["Add a wandering drone","combat"],["Add a portal to the mine","gameplay"]]:
		_check(Model.role_for(pair[0],{}) == pair[1],"route "+pair[0])
	var edit = _patch(LINE,{"text":"Ready?"})
	_check(Model.authorize(edit,"writing") == "","writer text")
	_check(Model.authorize(edit,"textures") != "","artist cannot edit lines")
	_check(Model.check_scope(edit,ACTOR,w,"writing") == "","actor links to opening line")
	_check(Model.check_scope(_patch(PROP,{"text":"Ready?"}),ACTOR,w,"writing") != "","writer scope")
	for fields in [{"choices":[]},{"text":"Go","next":"lose"},{"effects":{}},{"texture":"rust"}]:
		_check(Model.authorize(_patch(LINE,fields),"writing") != "","writer permissions "+str(fields))
	for malformed in [null,true,{},[],["something"],[{"op":"patch","table":"props","id":"chest","value":[]}]]:
		_check(Model.authorize({"ops":malformed},"general") != "","malformed "+str(malformed))
	_check(Model.authorize({"ops":[{"op":"project","value":{"theme":{"mood":"horror"}}}]},"lighting") == "","lighting")
	_check(Model.authorize({"ops":[{"op":"project","value":{"start":"other"}}]},"lighting") != "","lighting cannot change spawn")
	var prepared = Model.prompt("Give it a rusty metal texture",w,PROP)
	_check("material artist" in prepared and "narrative designer" not in prepared and "philosophical" in prepared and "props/chest" in prepared,"clipboard brief")
	var fake = Mock.new()
	root.add_child(fake)
	var a = await fake.request("Set texture to stone.",w,PROP)
	_check(a == _patch(PROP,{"texture":"stone"}),"local patch normalized")
	_check(not fake.sent.is_empty() and fake.sent[0].model == "local:latest" and "material artist" in fake.sent[0].messages[0].content,"local system role")
	_check((await fake.request("Set texture to stone.",w,PROP,"auto","remote")).has("error"),"reject cloud")
	fake.out = '{"text":"Welcome home."}'
	_check((await fake.request("Write a line",w,ACTOR,"auto","writer.gguf")) == _patch(LINE,{"text":"Welcome home."}),"linked line")
	_check(fake.sent[-1].model == "writer.gguf" and "narrative designer" in fake.sent[-1].system,"bridge system role")
	fake.out = '{"texture":"stone","damage":12}'
	_check((await fake.request("Set texture to stone",w,PROP)).has("error"),"out of scope edit")
	fake.out = '{"ops":[{"op":"patch","table":"props","id":"other","value":{"texture":"stone"}}]}'
	_check((await fake.request("Set texture to stone",w,PROP)).has("error"),"cannot redirect operation")
	fake.out = '{"patrol":[[1,2],[3,3]]}'
	_check((await fake.request("Patrol (1,2) to (4,3).",w,ACTOR)).has("error"),"preserve patrol coordinates")
	fake.out = '{"patrol":[[1,2],[4,3]]}'
	_check(not (await fake.request("Patrol (1,2) to (4,3).",w,ACTOR)).has("error"),"matching patrol coordinates")
	fake.out = "bad json"
	_check((await fake.request("Set texture to stone",w,PROP)).has("error"),"reject malformed response")
	fake.queue_free()
	var args = OS.get_cmdline_user_args()
	if "--live" in args:
		if args.size() < 3:
			_check(false,"Use -- --live writer.gguf artist.gguf")
		else:
			var model = Model.new()
			root.add_child(model)
			var words = await model.request('Set the dialogue to "The lock remembers."',w,LINE,"auto",args[1])
			print("Live Writing ",args[1]," ",words)
			_check(words == _patch(LINE,{"text":"The lock remembers."}),"exact line")
			var texture = await model.request("Set texture to rust.",w,PROP,"auto",args[2])
			print("Live Textures ",args[2]," ",texture)
			_check(texture == _patch(PROP,{"texture":"rust"}),"rust only")
			await _sample(model,args[1],args[2])
			model.queue_free()
	_check(w == before,"proposals never edit project")
	print("Model checks: ",checks,", failures: ",issues)
	quit(1 if issues else 0)


# Work from the bundled example exclusively. Never load or save a personal world.
func _sample(model, writer:String, artist:String):
	var project = Store.new("res://examples/last_relay.json")
	var error = project.open()
	_check(error == "", "open fixture: " + error)
	if error: return
	var world = project.world.duplicate(true)
	for step in [
		["actors","mara",'Set the dialogue to "The lock remembers."',writer,"dialogue","hello",{"text":"The lock remembers."}],
		["props","drum","Set texture to rust.",artist,"props","drum",{"texture":"rust"}],
		["enemies","watcher","Set health to 60 and damage to 14.",writer,"enemies","watcher",{"hp":60.0,"damage":14.0}],
		["props","drum","Make it twice as big.",writer,"props","drum",{"scale":2.0}],
		["actors","ivo","Make him patrol from (1,2) to (4,3).",writer,"actors","ivo",{"patrol":[[1.0,2.0],[4.0,3.0]]}],
		["actors","mara","Write an ominous line about a dying signal.",writer,"dialogue","hello",{}]
	]:
		var scope = {"table":step[0],"id":step[1]}
		var before = world.duplicate(true)
		var proposal = await model.request(step[2],world,scope,"auto",step[3])
		print(step[2]," → ",proposal)
		var result = Store.apply(world,proposal)
		_check(result.has("world"),"proposal failed for " + step[2])
		if not result.has("world"): continue
		var record = before[step[4]][step[5]]
		if step[6].is_empty():
			var line = result.world[step[4]][step[5]].text
			_check(line != record.text and not line.strip_edges().is_empty(),"new line")
			record.text = line
		else:
			record.merge(step[6],true)
		_check(result.world == before,"only requested fields change for " + step[2])
		world = result.world

