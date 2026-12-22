extends SceneTree
## One-prompt games of different genres and sizes. A mocked general model
## answers with queued replies; no provider or network is involved.
const GameDraft = preload("res://addons/grove/game_draft.gd")
const Store = preload("res://addons/grove/workspace.gd")
const Explorer = preload("res://addons/grove/explorer.gd")
const Model = preload("res://addons/grove/model.gd")

# Answers the general model's requests through the GGUF bridge route, one
# queued reply per request.
class Replies extends "res://addons/grove/model_http.gd":
	var queue = []
	var prompts = []
	func _init(replies:Array):
		queue = replies
	func request(_node:Node,_url:String,_headers:PackedStringArray,payload:String,_timeout:int,_limit:int,_reader=null) -> Array:
		prompts.append(Store.parse(payload).prompt)
		var reply = queue[prompts.size()-1] if prompts.size()<=queue.size() else {"error":"Unexpected request"}
		var body = reply if reply.has("error") else {"raw":JSON.stringify(reply)}
		return [HTTPRequest.RESULT_SUCCESS,200,PackedStringArray(),JSON.stringify(body).to_utf8_buffer()]

var model = Model.new()
var checks = 0
var failures = 0

func _init(): run.call_deferred()

func check(ok:bool,label:String) -> bool:
	checks+=1
	if not ok:
		failures+=1
		printerr("FAILED: ",label)
	return ok

func draft(text:String,replies:Replies,cancelled:=Callable()) -> Dictionary:
	model._transport = replies
	return await GameDraft.prepare(text,model,"sizes.gguf",Callable(),cancelled)

func run():
	root.add_child(model)
	await open_records()
	await puzzle()
	await combat()
	await open_world()
	await stops()
	model.free()
	print("Game draft sizes · %d checks, %d failures"%[checks,failures])
	quit(int(failures>0))

func open_records():
	var ops = []
	for i in 140:
		ops.append({"op":"put","table":"items","id":"part_%d"%i,"value":{"name":"Part","kind":"misc"}})
	for id in ["fillet","switchstick"]:
		ops.append({"op":"put","table":"items","id":id,"value":{"name":id,"kind":"weapon",
			"weapon":{"type":"blade","speed":62,"gravity":4,"range":9.5,"magazine":7}}})
	var last = {"ops":[
		{"op":"put","table":"items","id":"coil","value":{"name":"Coil","kind":"weapon","weapon":{"type":"arc"},"charge":17}},
		{"op":"put","table":"actors","id":"guide","value":{"name":"Guide","zone":"main","pos":[1,1],"dialogue":"unwritten"}},
		{"op":"put","table":"props","id":"gate","value":{"name":"Gate","zone":"main","kind":"portal","to":"beyond","pos":[1,1]}}]}
	var replies_in = Replies.new([{"ops":ops,"next":"Add the gate."},last,{"ops":[]}])
	var result = await draft("An armory",replies_in)
	if not check(result.has("world"),"Keep the whole weapon reply. "+str(result.get("error",""))): return
	var w = result.world
	check(result.game.replies==3 and result.plan.ops.size()==145 and "beyond" in replies_in.prompts[-1],"Continue after 142 edits and report ignored links once")
	check(w.items.fillet.weapon==Store.parse(Store.encode(ops[140].value.weapon)) and w.items.switchstick.weapon==Store.parse(Store.encode(ops[141].value.weapon)),"Keep blade settings")
	check(w.actors.guide.dialogue=="unwritten" and w.props.gate.to=="beyond","Keep unresolved references")
	w.scripts={"pending":{}}
	w.props.sketch={"mesh":{"profile":"scene"}}
	w.saves={"autosaves":1000000000}
	w.factions.team={"links":{"absent":30}}
	w.diplomacy={"pacts":{"peace":{"a":"team","b":"absent"}}}
	w.dialogue.extra={"variants":[{"text":"Next"}],"translations":{"es":23}}
	w.exchange={"stations":{"props.gate":{"offers":{"absent":{"stock":2}}}}}
	w.goals={"empty":{}}
	w.props.empty={}
	w.props.remote={"zone":"unwritten","kind":"rock","pos":[0,1]}
	w.props.room={"kind":"level","level":{"shape":"room","style":"unknown"}}
	w.props.shell={"kind":"building","building":{"style":"unknown"}}
	w.props.mesh={"kind":"box","mesh":{"profile":"vase","sides":100000000}}
	check(Store.Graph.Playable.world(w).props.mesh.get("mesh")==null and w.props.mesh.mesh.sides==100000000,"Skip oversized tessellation without editing it")
	check(preload("res://addons/grove/explorer.gd").explore(w).has("paths"),"Route search tolerates empty records")
	var path = "user://open-draft.json"
	if not check(Store.export_world(w,path)=="","Save open records"): return
	var saved = Store.read_world(path).world
	check(saved.items.coil==Store.parse(Store.encode(last.ops[0].value)),"Unknown weapon and field round trip")
	var game = preload("res://runtime/game.gd").new()
	root.add_child(game)
	game.boot(saved)
	await physics_frame
	game.state.data.equipped.weapon="coil"
	check(game.player!=null and game.state.Tactics.weapon(game.state).is_empty() and not game.state.data.get("ammo",{}).has("coil"),"Play skips unknown weapons")
	check(saved==Store.parse(Store.encode(w)),"Playing leaves the authored world untouched")
	game.free()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))

# A one-room puzzle in one reply. Nothing gives a position.
func puzzle():
	var reply = {"ops":[
		{"op":"project","value":{"title":"Clockwork Attic"}},
		{"op":"patch","table":"zones","id":"main","value":{"name":"Attic","style":"empty"}},
		{"op":"put","table":"props","id":"gear","value":{"name":"Brass gear","zone":"main","kind":"crate","text":"It fits the clock."}},
		{"op":"put","table":"props","id":"clock","value":{"name":"Clock","zone":"main","kind":"tower"}},
		{"op":"put","table":"props","id":"chest","value":{"name":"Chest","zone":"main","kind":"box","requires":{"flags":{"wound":true}},"text":"A ticket to the fair."}},
		{"op":"put","table":"goals","id":"wind","value":{"name":"Wind the clock","steps":[{"on":"interact","target":"gear","label":"Take the gear"},{"on":"interact","target":"clock","label":"Fit the gear"}],"effects":{"flags":{"wound":true}}}},
		{"op":"put","table":"goals","id":"open","value":{"name":"Open the chest","requires":{"flags":{"wound":true}},"steps":[{"on":"interact","target":"chest","label":"Open the chest"}]}}
	]}
	var replies_in = Replies.new([reply])
	var result = await draft("A small clockwork puzzle in an attic.",replies_in)
	if not check(result.has("world"),"Puzzle game. "+str(result.get("error",""))): return
	var w = result.world
	check(replies_in.prompts.size()==1 and result.game.replies==1,"A reply without next finishes the game")
	options(replies_in.prompts[0])
	check(replies_in.prompts[0].ends_with("Request: A small clockwork puzzle in an attic."),"The request ends the prompt")
	var spots = {}
	for id in w.props: spots[Vector2(w.props[id].pos[0],w.props[id].pos[1])] = true
	check(spots.size()==3,"Grove gives each unplaced object its own spot")
	check(result.routes.size()==2 and result.repairs.size()==1,"Both goals reachable and one placement note")
	check(Store.apply(Store.blank(),result.plan).world==w,"Replays as an ordinary Grove plan")

# A combat game in one reply: systems, builds, enemies, weapons and choices.
func combat():
	var reply = {"missing":["A party of four the player switches between: Grove has one player character."],"ops":[
		{"op":"project","value":{"title":"Rust Wastes","modules":{"combat":true,"inventory":true,"journal":true,"progression":true}}},
		{"op":"project","value":{"builds":{"budget":6,"step":100,"profiles":{"scrapper":{"name":"Scrapper","skills":{"speech":1,"combat":4,"repair":1},"perks":[{"name":"Iron gut","level":2,"stat":"armor","amount":2}]}}}}},
		{"op":"patch","table":"zones","id":"main","value":{"name":"Scrap gate","style":"desert"}},
		{"op":"put","table":"zones","id":"yard","value":{"name":"Rust yard","style":"industrial","description":"Wrecks to the horizon."}},
		{"op":"put","table":"factions","id":"scavs","value":{"name":"Scavengers"}},
		{"op":"put","table":"items","id":"pipe_gun","value":{"name":"Pipe gun","kind":"weapon","value":12,"weapon":{"type":"bolt","magazine":6,"reserve":24,"reload":2,"range":20}}},
		{"op":"put","table":"items","id":"stim","value":{"name":"Stim","kind":"heal","value":5}},
		{"op":"put","table":"props","id":"gun_crate","value":{"name":"Gun crate","zone":"main","kind":"pickup","item":"pipe_gun","pos":[4,0]}},
		{"op":"put","table":"dialogue","id":"warden_deal","value":{"text":"Clear the yard and the gate is yours.","speaker":"warden","choices":[
			{"label":"Talk me into it.","requires":{"skills":{"speech":1}},"effects":{"items":{"stim":1},"rep":{"scavs":10}}},{"label":"Fine."}]}},
		{"op":"put","table":"actors","id":"warden","value":{"name":"Warden","zone":"main","pos":[-4,0],"role":"Gatekeeper","faction":"scavs","dialogue":"warden_deal"}},
		{"op":"put","table":"props","id":"to_yard","value":{"name":"Into the yard","zone":"main","kind":"portal","pos":[0,-12],"to":"yard","arrival":[0,8]}},
		{"op":"put","table":"props","id":"to_gate","value":{"name":"Back to the gate","zone":"yard","kind":"portal","pos":[0,12],"to":"main","arrival":[0,-8]}},
		{"op":"put","table":"enemies","id":"rust_hound","value":{"name":"Rust hound","zone":"yard","pos":[6,-6],"hp":30,"damage":6,"range":2,"drops":{"stim":1},"tactics":{"style":"rush"}}},
		{"op":"put","table":"enemies","id":"scrap_king","value":{"name":"Scrap king","zone":"yard","pos":[0,-20],"hp":120,"damage":14,"range":12,"tactics":{"style":"cover"}}},
		{"op":"put","table":"quests","id":"yard_job","value":{"name":"The yard job","stages":{"go":"Clear the yard","done":"Report back"},"end":["done"]}},
		{"op":"put","table":"goals","id":"arm","value":{"name":"Arm yourself","steps":[{"on":"talk","target":"warden","label":"Hear the warden out"},{"on":"collect","target":"gun_crate","label":"Take the pipe gun"}],"effects":{"quests":{"yard_job":"go"}}}},
		{"op":"put","table":"goals","id":"clear","value":{"name":"Clear the yard","steps":[{"on":"defeat","target":"rust_hound","label":"Put down the hound"},{"on":"defeat","target":"scrap_king","label":"Topple the king"}],"effects":{"quests":{"yard_job":"done"}}}}
	]}
	var replies_in = Replies.new([reply])
	var result = await draft("A brutal scavenger RPG with builds, guns and a party of four.",replies_in)
	if not check(result.has("world"),"Combat game. "+str(result.get("error",""))): return
	var w = result.world
	check(w.enemies.size()==2 and w.items.pipe_gun.weapon.type=="bolt" and w.builds.profiles.has("scrapper"),"Enemies, a weapon and a build")
	check(w.factions.has("scavs") and w.dialogue.warden_deal.choices[0].requires.skills.speech==1,"Factions and a skill-gated choice")
	check(w.modules.combat and w.quests.yard_job.end==["done"],"Combat systems and a quest")
	check(result.game.missing==["A party of four the player switches between: Grove has one player character."],"The model names what Grove cannot express")
	check(result.repairs.is_empty() and result.routes.has("goal.clear") and result.routes.has("yard_job.done"),"Every goal and quest stage reachable")

	await continue_game(w)

# Exercise the provider-facing build prompt, including a whole earlier game
# and a new script too long for the focused specialist context.
func continue_game(w:Dictionary):
	var source = "var count = 0\non start:\n"+"    count += 1\n".repeat(600)
	var ops = [
		{"op":"put","table":"scripts","id":"counter","value":{"name":"Counter","source":source}},
		{"op":"put","table":"props","id":"hall","value":{"kind":"level","zone":"main","pos":[0,0],"level":{"shape":"room"}}},
		{"op":"put","table":"props","id":"dial","value":{"kind":"astrolabe","texture":"pearl","zone":"yard","pos":[2,3]}},
		{"op":"project","value":{"exchange":{"currency":"stim","stations":{"props.dial":{"offers":{"pipe_gun":{"stock":1,"price":2}}}}}}},
		{"op":"project","value":{"party":["Mara","Ilo"],"weather":{"kind":"storm"},"focus":"stealth","memory":{"tone":{"text":"Keep it bleak.","watch":{}}}}}
	]
	w.migrations=[]
	var replies = Replies.new([{"ops":ops,"next":"Continue."},{"ops":[]}])
	model._transport = replies
	var focus = {"table":"props","id":"gun_crate"}
	var result = await GameDraft.extend("Expand the game.",w,focus,model,"sizes.gguf",{})
	if not check(result.has("world") and replies.prompts.size()==2,"Build continues with unlisted prop values"): return
	var first = project_context(replies.prompts[0])
	check(first.focus.get("record")==w.props.gun_crate and ["actors","warden",w.actors.warden] in first.relevant_records,
		"First reply sees the complete selection and nearby records")
	check(["enemies","scrap_king","Scrap king"] in first.other_ids and ["enemies","scrap_king",w.enemies.scrap_king] not in first.relevant_records,
		"First reply indexes a distant record by name and ID")
	check(Model.OMITTED in replies.prompts[0] and Model.OMITTED not in replies.prompts[1],"Only a prompt with omitted records explains how to see them")
	check("Grove built-ins:" in replies.prompts[0] and "Grove built-ins:" in replies.prompts[1],"Both replies retain the build guide")
	var game = result.world
	check(game.props.dial.kind=="astrolabe" and game.props.dial.texture=="pearl","Keep the unlisted kind and texture")
	check("Walkable centers" in replies.prompts[1] and game.props.hall.level=={"shape":"room"},"Use defaults for room centers without editing the room")
	var context = project_context(replies.prompts[1])
	check(context.other_ids.is_empty() and context.focus.get("id")=="gun_crate","Continuation carries full records and preserves focus")
	var settings = game.duplicate()
	for key in Store.Graph.TABLES+["version","migrations"]: settings.erase(key)
	check(settings.has_all(["exchange","party","weather","focus","memory"]) and context.project==Store.parse(Store.encode(settings)),"Next request carries every project field, known or not")
	var records = {}
	for row in context.relevant_records:
		records.get_or_add(row[0],{})[row[1]]=row[2]
	for table in Store.Graph.TABLES:
		check(records.get(table)==game[table],"Next request carries every value in "+table)
	replies = Replies.new([{"ops":[]}])
	model._transport = replies
	await GameDraft.extend("Expand the game.",game,{},model,"sizes.gguf",{})
	var unselected = project_context(replies.prompts[0])
	check(unselected.focus=={} and unselected.other_ids.is_empty() and unselected.relevant_records==context.relevant_records,
		"A first prompt without a selection carries all full records")
	check(Model.OMITTED not in replies.prompts[0],"A prompt with complete records has no omission note")
	replies = Replies.new([{"ops":[],"next":"Read every enemy first."},{"ops":[]}])
	model._transport = replies
	await GameDraft.extend("Double every health value.",game,focus,model,"sizes.gguf",{})
	if not check(replies.prompts.size()==2,"An empty reply with next continues"): return
	check(Model.OMITTED in replies.prompts[0] and Model.OMITTED not in replies.prompts[1],"The omission note ends once records are complete")
	var full = project_context(replies.prompts[1])
	check(full.other_ids.is_empty() and full.relevant_records==context.relevant_records,"An empty reply with next is followed by every full record")

func project_context(prompt:String) -> Dictionary:
	var data = prompt.get_slice("Project data (relevant_records are [table,id,value]): ",1)
	return Store.parse(data.get_slice("\n",0))

func options(prompt:String):
	const Graph = Store.Graph
	const Rig = preload("res://runtime/rig.gd")
	const Atelier = preload("res://runtime/atelier.gd")
	const Tactics = preload("res://runtime/tactics.gd")
	const Levels = preload("res://runtime/levels.gd")
	var fields = {
		"theme.mood":Model.English.MOODS,"theme.graphics":Model.English.GRAPHICS,"theme.voice":Model.English.VOICES,
		"zones.style":Model.English.ZONE_STYLES,"perk.stat":preload("res://runtime/builds.gd").STATS,
		"props.kind":Graph.KINDS,"props.texture":Graph.TEXTURES,"items.kind":Graph.ITEM_KINDS,
		"finish.pattern":preload("res://runtime/finish.gd").PALETTE.keys(),
		"mesh.profile":Graph.Forge.PROFILES.keys()+["custom","atelier"],
		"mesh.kind":Atelier.FAMILIES.keys()+["assembly"],"mesh.palette":Atelier.PALETTES.keys(),
		"mesh.surfaces patterns":Atelier.Coating.PALETTE.keys(),
		"part fields by shape":Atelier.Assembly.FORMS,"part.channel":Atelier.CHANNELS,
		"part.axis":Atelier.Assembly.AXES.keys(),"color names":Graph.Playable.COLORS.keys(),
		"level.shape":Levels.SHAPES,"level.doors":Levels.SIDES,"level finishes":Levels.FINISHES,
		"level and building styles":Levels.Architecture.STYLES,
		"terrain.biome":Graph.Playable.Terrain.BIOMES,
		"rig":Rig.ENUM,"rig.accessory sockets by item":Rig.SLOTS,"rig.motion.clip":Rig.Retarget.CLIPS,
		"expression.mood":preload("res://runtime/expressions.gd").MOODS,
		"voice.profile":preload("res://runtime/locales.gd").VOICES.keys(),
		"tactics.style":Tactics.STYLES,"weapon.type":Tactics.TYPES,
		"goal targets by event":Graph.Goals.TARGETS,"skills":Graph.Playable.SKILLS.keys()
	}
	var builtins = Store.parse(prompt.get_slice("Grove built-ins: ",1).get_slice("\n",0))
	for field in fields:
		check(builtins.get(field)==fields[field],"Built-ins for "+field)
	for field in Model.Campaign.ROLES.values()+["components","bindings","variants","stations","recipes","room_id"]:
		check(field in prompt,"Build guide includes "+field)
	var examples = Store.parse('{"meshes":'+prompt.get_slice("Example prop meshes: ",1).get_slice("\n",0)+"}").meshes
	check(examples.map(func(m):return m.profile)==["atelier","vase","custom"],"Examples of an assembly, a profile and a custom shape")
	for mesh in examples: drawn(mesh)
	drawn({"profile":"urn"})
	drawn({"profile":"custom","points":[[1,0],[0.5,1]]})
	drawn({"profile":"atelier","kind":"radios"})
	drawn({"profile":"atelier","kind":"assembly","design":{"parts":examples[0].design.parts}})
	short_motion()
	check("party" not in prompt and "records cannot express" not in prompt,"Neutral script guide")

# Draw a stored mesh the way the game does and compare it with the plain cube.
func drawn(mesh:Dictionary):
	var w = Store.blank()
	w.props.shape = {"kind":"unlisted","mesh":mesh}
	var authored = w.duplicate(true)
	var art = preload("res://runtime/art.gd").new()
	var prop = Store.Graph.Playable.world(w).props.shape
	var model = art.prop(prop)
	var solid = model.get_node_or_null("Solid")
	var label = JSON.stringify(mesh)
	if check(prop.has("mesh") and solid!=null,"Keep and draw "+label):
		var size = Store.Graph.Forge.size_of(prop.mesh)
		check(solid.mesh.get_aabb().size.is_equal_approx(size) and solid.mesh.get_faces().size()==Store.Graph.Forge.triangles(prop.mesh)*3 and solid.mesh.get_faces().size()>36,"Its own shape, not a cube: "+label)
	check(w==authored,"Drawing leaves the record as written")
	model.free()

func short_motion():
	const Retarget = preload("res://runtime/retarget.gd")
	var w = Store.blank()
	var rig = {"body":"tall"}
	w.actors.greeter = {"rig":rig.merged({"motion":{"clip":"wave"}})}
	w.actors.copycat = {"rig":rig.merged({"motion":{"clip":"bow","source":{"body":"compact"}}})}
	var actors = Store.Graph.Playable.world(w).actors
	check(actors.greeter.rig.get("motion")==Retarget.create(rig,"wave"),"A motion with only a clip still plays")
	check(actors.copycat.rig.get("motion")==Retarget.create({"body":"compact"},"bow"),"A partial motion source keeps its own body")

# A game beyond one reply's old limit: 24 chained zones and 263 operations
# over 11 replies of up to 25 operations.
func open_world():
	var ops = [{"op":"project","value":{"title":"Island Chain","theme":{"mood":"cozy","graphics":"pixel","voice":"warm","notes":""}}}]
	for i in 24:
		var zone = "main" if i==0 else "isle_%d"%i
		if i==0: ops.append({"op":"patch","table":"zones","id":zone,"value":{"name":"Isle 0"}})
		else:
			var previous = "main" if i==1 else "isle_%d"%(i-1)
			ops.append({"op":"put","table":"zones","id":zone,"value":{"name":"Isle %d"%i,"style":"oasis"}})
			ops.append({"op":"put","table":"props","id":"ferry_%d"%i,"value":{"name":"Ferry to isle %d"%i,"zone":previous,"kind":"portal","pos":[0,-14],"to":zone,"arrival":[0,10]}})
			ops.append({"op":"put","table":"props","id":"return_%d"%i,"value":{"name":"Ferry back","zone":zone,"kind":"portal","pos":[0,14],"to":previous,"arrival":[0,-10]}})
		ops.append({"op":"put","table":"dialogue","id":"hello_%d"%i,"value":{"text":"Welcome to isle %d."%i,"choices":[]}})
		ops.append({"op":"put","table":"actors","id":"keeper_%d"%i,"value":{"name":"Keeper %d"%i,"zone":zone,"pos":[5,2],"dialogue":"hello_%d"%i}})
		ops.append({"op":"put","table":"props","id":"shell_%d"%i,"value":{"name":"Shell %d"%i,"zone":zone,"kind":"rock"}})
		ops.append({"op":"put","table":"props","id":"palm_%d"%i,"value":{"name":"Palm %d"%i,"zone":zone,"kind":"tree","pos":[5,2]}})
		for rock in ["a","b","c"]:
			ops.append({"op":"put","table":"props","id":"rock_%s_%d"%[rock,i],"value":{"name":"Rock %s%d"%[rock,i],"zone":zone,"kind":"rock"}})
		var goal = {"name":"Find shell %d"%i,"steps":[{"on":"interact","target":"shell_%d"%i,"label":"Pick up the shell"}],"effects":{"flags":{"shell_%d"%i:true}}}
		if i: goal.requires = {"flags":{"shell_%d"%(i-1):true}}
		ops.append({"op":"put","table":"goals","id":"shell_goal_%d"%i,"value":goal})
	var replies = []
	for start in range(0,ops.size(),25):
		replies.append({"ops":ops.slice(start,start+25),"next":"Keep adding islands."})
	replies.back().erase("next")
	check(ops.size()>256 and replies.size()==11,"Fixture exceeds the old 256-operation cap")
	var replies_in = Replies.new(replies)
	var result = await draft("Small islands joined by ferries, a shell to find on each.",replies_in)
	if not check(result.has("world"),"Large game. "+str(result.get("error",""))): return
	var w = result.world
	check(replies_in.prompts.size()==11 and result.game.replies==11,"Eleven replies")
	check("isle_12" in replies_in.prompts[8] and "isle_12" not in replies_in.prompts[1],"Each reply sees the game built so far")
	check(w.zones.size()==24 and w.actors.size()==24 and w.props.size()==166 and w.goals.size()==24,"Every record from every reply")
	check(result.plan.ops.size()==ops.size() and Store.apply(Store.blank(),result.plan).world==w,"Replays as one ordinary Grove plan")
	check(result.routes.has("goal.shell_goal_23") or "search limit" in str(result.repairs),"Report the last island or the route search timeout")
	check(w.actors.keeper_7.pos==w.props.palm_7.pos,"Keep a palm on top of a keeper")

# Ways a draft ends early. None of them throws away finished replies.
func stops():
	var first = {"next":"Add the cellar.","ops":[{"op":"put","table":"zones","id":"cellar","value":{"name":"Cellar","style":"empty"}}]}
	var broken = {"ops":[{"op":"put","table":"props","id":"door","value":{"name":"Door","zone":"attic","kind":"portal","pos":[0,0],"to":"cellar"}}]}
	var result = await draft("A house.",Replies.new([first,broken,{"ops":[]}]))
	check(result.game.replies==3 and result.world.props.door.zone=="attic","Missing zone reports once and does not stop the draft")
	result = await draft("A house.",Replies.new([first,{"error":"The model timed out. Try a shorter request."}]))
	check(result.get("repairs",[]).any(func(note):return "timed out" in note),"A timed-out later reply keeps the game so far")
	result = await draft("A house.",Replies.new([broken,{"ops":[]}]))
	check(result.world.props.door.to=="cellar","An unresolved first reply applies")
	var huge = {"ops":[]}
	for i in 257: huge.ops.append({"op":"put","table":"items","id":"coin_%d"%i,"value":{"name":"Coin","kind":"misc"}})
	result = await draft("Coins.",Replies.new([huge]))
	check(result.get("world",{}).get("items",{}).size()==257,"One reply can exceed 256 edits")
	var full = []
	for reply in 26:
		full.append({"next":"More coins.","ops":[]})
		for i in 25: full[reply].ops.append({"op":"put","table":"items","id":"coin_%d_%d"%[reply,i],"value":{"name":"Coin","kind":"misc"}})
	full.back().erase("next")
	result = await draft("Coins.",Replies.new(full))
	check(result.has("world") and result.world.items.size()==650 and result.game.replies==26,"A build runs past the old 24-reply and 600-record limits until the model stops")
	var seams = []
	for reply in 9:
		seams.append({"next":"More coins.","ops":[]})
		for i in (255 if reply<8 else 7): seams[reply].ops.append({"op":"put","table":"items","id":"coin_%d_%d"%[reply,i],"value":{"name":"Coin","kind":"misc"}})
	seams.back().erase("next")
	seams.back().ops.append({"op":"put","table":"actors","id":"keeper","value":{"name":"Keeper","zone":"main","pos":[3,3],"dialogue":"greet"}})
	seams.back().ops.append({"op":"put","table":"dialogue","id":"greet","value":{"text":"Count them twice.","speaker":"keeper","choices":[]}})
	result = await draft("A vault.",Replies.new(seams))
	check(result.has("world") and result.plan.ops.size()==2049 and result.world.items.size()==2047 and result.world.actors.keeper.dialogue=="greet","A game past 2,048 operations keeps a reply whose links cross operation 2,048. "+str(result.get("error","")))
	var more = {"next":"More.","ops":[{"op":"put","table":"items","id":"coin","value":{"name":"Coin","kind":"misc"}}]}
	var gem = {"ops":[{"op":"put","table":"items","id":"gem","value":{"name":"Gem","kind":"misc"}}]}
	for third in [gem,{"error":"Check the local Grove bridge on port 4389."}]:
		var cancel_in = Replies.new([first,more,third])
		result = await draft("A house.",cancel_in,func():return cancel_in.prompts.size()==3)
		check(result.has("world") and result.world.zones.has("cellar") and result.world.items.has("coin") and not result.world.items.has("gem") and result.game.replies==2,"Cancel during a reply keeps the replies before it")
		check(cancel_in.prompts.size()==3 and result.repairs.has("Cancelled during reply 3. Grove kept the replies before it.") and not result.repairs.any(func(note):return "failed" in note),"Cancel is not reported as a failed reply")
	result = await draft("A house.",Replies.new([first]),func():return true)
	check(result.get("error")=="Cancelled.","Cancel during the first reply builds nothing")
	var crowded = {"ops":[]}
	for i in 12:
		crowded.ops.append({"op":"put","table":"items","id":"seal_%d"%i,"value":{"name":"Seal","kind":"key"}})
		crowded.ops.append({"op":"put","table":"props","id":"cache_%d"%i,"value":{"name":"Cache","kind":"pickup","item":"seal_%d"%i,"zone":"main","pos":[i*3,0]}})
	crowded.ops.append({"op":"put","table":"goals","id":"all_seals","value":{"name":"All seals","steps":[{"on":"enter","target":"main","label":"Return"}],"requires":{"items":{}}}})
	for i in 12: crowded.ops.back().value.requires.items["seal_%d"%i]=1
	result = await draft("A vault.",Replies.new([crowded]))
	check(result.get("world",{}).get("props",{}).size()==12 and result.repairs.any(func(note):return "search limit" in note),"Incomplete route search reports and retains the whole game")
	var lost = {"missing":["Day and night","Day and night"],"ops":[
		{"op":"put","table":"props","id":"lever","value":{"name":"Lever","zone":"main","kind":"console","pos":[3,3],"requires":{"flags":{"never":true}}}},
		{"op":"put","table":"goals","id":"pull","value":{"name":"Pull the lever","requires":{"flags":{"never":true}},"steps":[{"on":"interact","target":"lever","label":"Pull it"}]}}]}
	result = await draft("A lever.",Replies.new([lost]))
	check(result.has("world") and result.game.missing==["Day and night"],"Missing parts are listed once")
	check(result.repairs.any(func(note):return "no way to reach goal.pull" in note),"An unreachable goal is a review note, not a failure")
	result = await draft("A tower.",Replies.new([{"note":"Building a tower."},gem]))
	check(result.has("world") and result.world.items.has("gem") and "an ops array" in str(result.repairs),"Correct a reply without ops")
	result = await draft("A tower.",Replies.new([{"question":"How many floors?"},gem]))
	check(result.has("error") and "How many floors?" in result.error,"A JSON-only question goes to the person")
