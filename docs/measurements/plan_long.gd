extends SceneTree
## Successive English revisions of one partitioned project. Expected worlds
## are authored directly below and never derived from the proposed patches.
const Store=preload("res://addons/grove/workspace.gd")
const Planner=preload("res://addons/grove/planner.gd")
const ROOMS=12
const ARCHIVE=64
const ROUNDS=3*ROOMS
var folder="user://planner-history-%d-%d"%[OS.get_process_id(),Time.get_ticks_usec()]
var path=folder+"/gallery.json"
var stats={"checks":0,"failures":0,"commits":0,"reopens":0,"undos":0,"redos":0,
	"sentences":0,"rejected":[],"trials":[],"roles":[],"stale_rejected":false,"route_rechecks":0,
	"min_unchanged":999999,"max_history":0,"history_limit":Store.LIMIT}
var lines=[]
var stamps=[]
var durations=[]
var expected={}
var original={}
var start_usec=0
var desk
var archive_ids=PackedStringArray()

func _init():run.call_deferred()

func check(ok:bool,label:String)->bool:
	stats.checks+=1
	if not ok:
		printerr("FAIL · ",label)
		stats.failures+=1
	return ok

func digest(data)->String:
	# Normalize numeric types once, as the saved JSON world does.
	return Store.Parts._canonical(data).sha256_text()

func room(i:int)->String:return "main" if not i else "room%d"%i

func initial():
	var w=Store.blank()
	w.title="Traveling Exhibition"
	w.modules={"combat":false,"inventory":false,"journal":false,"progression":false}
	w.partition={"size":16,"cache":8,"prefetch":1,"page_kib":64}
	for i in ROOMS:
		var z=room(i)
		w.zones[z]={"name":"Gallery %d"%i,"style":["empty","industrial","oasis","desert"][i%4]}
		w.actors["host%d"%i]={"name":"Host%d"%i,"zone":z,"pos":[7,-3],
			"rig":{"style":"traveler","body":"regular","detail":"simple"}}
		w.props["guide%d"%i]={"zone":z,"name":"Guide%d"%i,"kind":"sign","pos":[6,1],"text":"Closed"}
		# The lettered catalog stays away from the walking path.
		for j in ARCHIVE:
			var id="item_%02d_%02d"%[i,j]
			archive_ids.append(id)
			w.props[id]={"zone":z,"name":"Twin" if j==0 and i<2 else "Exhibit %02d.%02d"%[i,j],
				"kind":"sign","pos":[(13+3*(j%8))*(-1 if j%16<8 else 1),-20+5*floori(j/16.0)],
				"text":"Catalog %d, series %d. The caption mentions Host%d and props.guide%d. Keep it verbatim."%[i,j,i,i]}
		if i>0:
			w.props["east%d"%i]={"zone":room(i-1),"to":z,"arrival":[0,6],"name":"Next %d"%i,"kind":"portal","pos":[0,-7]}
			w.props["west%d"%i]={"zone":z,"to":room(i-1),"arrival":[0,-3],"name":"Previous %d"%i,"kind":"portal","pos":[0,10]}
	return w

func protected_hash(w):
	var kept={}
	for id in archive_ids:kept[id]=w.props.get(id)
	return digest(kept)

func extend(w,n:int)->String:
	# Generate the paragraph alongside its independent whole-world oracle.
	var phase=floori(n/float(ROOMS))
	var k=(n*5+phase*7)%ROOMS
	var z=room(k)
	var actor="host%d"%k
	var lamp="beacon%d"%k
	var panel="guide%d"%k
	var words=[]
	if phase==0:
		var desc="Gallery %d. Evening program."%k
		words.append("Add a blue lantern named Beacon%d in zones.%s at (2, 0)." % [k,z])
		w.props[lamp]={"name":"Beacon%d"%k,"zone":z,"kind":"lantern","pos":[2,0],"color":"#3077cc"}
		words.append("Set the description of zones.%s to \"%s\"."%[z,desc])
		w.zones[z].description=desc
		words.append("Make Host%d look curious at 50 percent."%k)
		w.actors[actor].expression={"mood":"curious","intensity":0.5}
		words.append("Give Beacon%d a wood texture."%k)
		w.props[lamp].texture="wood"
	elif phase==1:
		var caption="Stop %d. Please return to Main when the bell sounds."%k
		words.append("Set the text of props.%s to \"%s\"."%[panel,caption])
		w.props[panel].text=caption
		words.append("Color Beacon%d amber."%k)
		w.props[lamp].color="#e5983d"
		words.append("Give props.%s a metal texture."%lamp)
		w.props[lamp].texture="metal"
		words.append("Rotate props.%s to %d degrees."%[lamp,15*(k+1)])
		w.props[lamp].yaw=15*(k+1)
	else:
		var desc="Gallery %d. Open by appointment."%k
		words.append("Move props.%s to (-3, 0)."%lamp)
		w.props[lamp].pos=[-3,0]
		words.append("Make actors.%s look happy at 75 percent."%actor)
		w.actors[actor].expression={"mood":"happy","intensity":0.75}
		words.append("Set the description of zones.%s to \"%s\"."%[z,desc])
		w.zones[z].description=desc
		words.append("Color props.%s teal."%panel)
		w.props[panel].color="#238f88"
	if n==ROOMS-1 or n==ROUNDS-1:
		var closing=n==ROUNDS-1
		var label="Closing" if closing else "Opening"
		var steps=[{"on":"interact","target":"beacon0","label":"Use Beacon0"},
			{"on":"interact","target":"beacon1","label":"Use Beacon1"}]
		var goal="Add a goal named "+label+": use Beacon0 then use Beacon1"
		if closing:
			steps.append({"on":"interact","target":"beacon2","label":"Use Beacon2"})
			steps.append({"on":"enter","target":"main","label":"Enter Gallery 0"})
			goal+=" then use Beacon2 then enter zones.main"
		if not w.has("goals"):w.goals={}
		w.goals[label.to_lower()]={"name":label,"steps":steps}
		words.append(goal+".")
	if n==ROUNDS-1:words.append("Test Opening within 55 seconds.")
	stats.sentences+=words.size()
	return " ".join(words)

func propose(text):
	return await Planner.prepare(text,desk.world,{},null,"",Callable(),root)

func open_same(wanted:Dictionary)->bool:
	var view=Store.new(path)
	var issue=view.open()
	if not check(not issue and digest(view.world)==digest(wanted),"Independent disk read. "+issue):return false
	stats.reopens+=1
	return true

func step(n:int)->bool:
	var previous=expected
	var revision=desk.revision
	var next=expected.duplicate(true)
	var words=extend(next,n)
	lines.append(words)
	var t=Time.get_ticks_usec()
	var candidate=await propose(words)
	durations.append((Time.get_ticks_usec()-t)/1000.0)
	if not check(digest(desk.world)==digest(previous) and FileAccess.get_sha256(path)==revision,"Preview changed source at %d"%n):return false
	if not check(candidate.has("world"),"Revision %d, %s. %s"%[n,words,candidate.get("error","")]):return false
	var plan=candidate.planning
	if not check(not plan.blocked,"Blocked at %d · %s"%[n,str(plan.trials).left(680)]):return false
	var expected_trials={}
	if n==ROOMS-1:expected_trials={"goal.opening":90}
	if n==ROUNDS-1:expected_trials={"goal.opening":55,"goal.closing":90}
	if not check(plan.trials.size()==expected_trials.size(),"Playtest scheduling at %d"%n):return false
	stats.min_unchanged=mini(stats.min_unchanged,plan.preserved)
	if not check(plan.preserved>=archive_ids.size(),"Record count below protected corpus size"):return false
	for test in plan.trials:
		if not check(expected_trials.get(test.objective)==test.limit and test.ticks<=test.limit*60,"Wrong target or duration"):return false
		expected_trials.erase(test.objective)
		var actions=[]
		for event in test.events:actions.append(event.action.id)
		var route=["beacon0","east1","beacon1"]
		if test.objective=="goal.closing":route.append_array(["east2","beacon2","west2","west1"])
		if not check(actions==route and test.input_changes>0,"Wrong interactions or missing input trace"):return false
		if not check(test.passed and test.meters>1 and test.ticks>0 and test.world_hash==Store.encode(candidate.world).sha256_text(),"Missing physical evidence"):return false
		stats.trials.append({"revision":n+1,"objective":test.objective,"ticks":test.ticks,"meters":snappedf(test.meters,0.01),"limit":test.limit,"actions":actions,"input_changes":test.input_changes})
	if not check(digest(candidate.world)==digest(next),"Unexpected diff at %d"%n):
		printerr(str(Store.compare(next,candidate.world)).left(700))
		return false
	var replay=Store.apply(previous,candidate.plan)
	if not check(digest(replay.get("world"))==digest(next),"Operations disagree with independently authored revision %d"%n):return false
	if not check(protected_hash(candidate.world)==stats.protected_sha256,"An unrelated exhibit changed"):return false
	for task in candidate.tasks:
		if task.role not in stats.roles:stats.roles.append(task.role)
	for id in next.get("goals",{}):
		if not check(candidate.routes.has("goal."+id),"Lost prior route "+id):return false
		stats.route_rechecks+=1
	var issue=desk.commit(candidate.world,revision)
	if not check(not issue,"Save failed at %d · %s"%[n,issue]):return false
	if not check(desk.history.size()==mini(n+1,Store.LIMIT) and not desk.future,"History bounds at %d"%n):return false
	if not open_same(next):return false
	expected=next
	stamps.append(desk.revision)
	stats.commits+=1
	stats.max_history=maxi(stats.max_history,desk.history.size())
	return true

func tour(back:bool)->bool:
	for i in Store.LIMIT:
		var issue=desk.travel(back)
		var j=ROUNDS-1-i if back else ROUNDS-Store.LIMIT+1+i
		if not check(not issue and desk.revision==stamps[j],"Restoring revision %d · %s"%[j,issue]):return false
		if not check(FileAccess.get_sha256(path)==stamps[j] and protected_hash(desk.world)==stats.protected_sha256,"Undo or redo drifted at "+str(j)):return false
		if back:stats.undos+=1
		else:stats.redos+=1
	var old=desk.revision
	return check(desk.travel(back)!="" and desk.revision==old and FileAccess.get_sha256(path)==old,"History boundary")

func refused()->bool:
	for text in ["Keep props.guide3 unchanged. Color props.guide3 amber.",
		"Set the text of props.guide1 to \"New sign\". Color Twin amber.",
		"Rotate props.guide6 to 20 degrees. Make every room last forever.",
		"Color props.guide2 red. Color props.guide2 yellow."]:
		var h=desk.revision
		var outcome=await propose(text)
		if not check(outcome.has("error") and outcome.get("sentence")==2 and not outcome.has("world") and not outcome.has("plan"),"Expected refusal for "+text):return false
		if not check(desk.revision==h and FileAccess.get_sha256(path)==h and digest(expected)==digest(desk.world),"Partial write during refusal"):return false
		stats.rejected.append({"request":text,"reason":outcome.error.left(240)})
	return true

func trial():
	original=initial()
	expected=original.duplicate(true)
	var issue=Store.export_world(original,path)
	if not check(not issue,"Generating fixture. "+issue):return
	desk=Store.new(path)
	issue=desk.open()
	if not check(not issue and digest(desk.world)==digest(original),"Opening generated fixture. "+issue):return
	stamps.append(desk.revision)
	stats.start_revision=desk.revision
	stats.rooms=original.zones.size()
	stats.protected=archive_ids.size()
	stats.protected_sha256=protected_hash(original)
	stats.initial_props=original.props.size()
	stats.initial_pages=JSON.parse_string(FileAccess.get_file_as_string(path)).payloads.size()
	var stale=Store.new(path)
	var conflict={}
	for n in ROUNDS:
		if n==ROOMS and not await refused():return
		if n==ROOMS*2:
			if not check(stale.open()=="","Open rival workspace"):return
			conflict=await Planner.prepare("Color Beacon3 purple. Move Guide4 to (8, 2).",stale.world,{},null,"",Callable(),root)
			if not check(conflict.has("world") and not conflict.planning.blocked,"Rival preview"):return
		if not await step(n):return
		if n==ROOMS*2:
			var refusal=stale.commit(conflict.world,stale.revision)
			stats.stale_rejected="Another editor" in refusal
			if not check(stats.stale_rejected and FileAccess.get_sha256(path)==desk.revision and not stale.history,"Rival publication. "+refusal):return
		if (n+1)%ROOMS==0:print(n+1," accepted paragraphs, ",int((Time.get_ticks_usec()-start_usec)/1000.0)," ms")
	stats.final_revision=desk.revision
	stats.final_props=expected.props.size()
	stats.final_pages=JSON.parse_string(FileAccess.get_file_as_string(path)).payloads.size()
	if not tour(true) or not tour(false):return
	if not check(digest(expected)==digest(desk.world),"Full history round trip"):return
	if not open_same(expected):return
	stats.roles.sort()
	stats.prompts_sha256="\n".join(lines).sha256_text()
	stats.median_preview_ms=snappedf(median(durations),0.01)
	stats.max_preview_ms=snappedf(durations.max(),0.01)

func median(data:Array):
	var copy=data.duplicate()
	copy.sort()
	var low=floori((copy.size()-1)*0.5)
	return (copy[low]+copy[low+1])/2.0

func run():
	if not check(DirAccess.make_dir_absolute(folder)==OK,"Reserve a new temporary project"):
		quit(1)
		return
	start_usec=Time.get_ticks_usec()
	await trial()
	stats.elapsed_ms=roundi((Time.get_ticks_usec()-start_usec)/1000.0)
	var pages=Store.Parts.directory(path)
	if DirAccess.dir_exists_absolute(pages):
		for f in DirAccess.get_files_at(pages):
			DirAccess.remove_absolute(pages.path_join(f))
		DirAccess.remove_absolute(pages)
	for file in DirAccess.get_files_at(folder):DirAccess.remove_absolute(folder.path_join(file))
	check(DirAccess.remove_absolute(folder)==OK,"Clean up")
	print("PLAN_LONG ",JSON.stringify(stats))
	quit(int(stats.failures>0))
