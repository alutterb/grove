extends SceneTree
## Rebuild a long, reversible chain of player decisions, one reviewed English
## transaction at a time. A separate oracle checks every field after each edit.
const Store=preload("res://addons/grove/workspace.gd")
const English=preload("res://addons/grove/english.gd")
const Series=preload("res://addons/grove/series.gd")
const Lore=preload("res://runtime/lore.gd")
const CHAPTERS=["Reeds","Channels","Voices","Resonators","Movements"]
const RETUNED=["Bell Buoy","Salt Bloom","Glass Pear","Ink Crossing","Mortar Song","Silver Delta","Pearl Squall","Deep Cistern","Black Umbrella","Anchor Chain","Lake Mirror","Cloud Mill","Evening Pollen","Star Ladder","Second Hand","Ice Choir","Green Runoff","Copper Weir","Broken Spoke","Blue Spring","Clay Whistle","Waking Ember","First Daylight","Second Dawn"]
const INKS=["#965938","#3e84a7","#c0697b","#347769","#a45b37","#80569f"]
const SETTINGS=["industrial","oasis","empty","desert"]
const CONTRADICTION="Record fact counter: zones.reed1's motif is \"Silence\" from props.rumor1.text."
const BROKEN_GATE="Require played121 is true for props.onward120."
const REPAIR_GATE="Require played120 is true for props.onward120."
var folder:String
var desk
var started=Time.get_ticks_msec()
var report={"checks":0,"errors":[],"commits":0,"reopens":0,"revisions":0,"instructions":0,"operations":0,"steps":[],"rejections":[],"undos":0,"redos":0,"scripts":{}}
var keeper_hash=""
var revisions=[]

func _init():run.call_deferred()

func check(ok:bool,message:String)->bool:
	report.checks+=1
	if not ok:
		report.errors.append(message.left(400))
		printerr(message.left(400))
	return ok

func finish(ok:bool):
	report.passed=ok and report.errors.is_empty()
	report.failures=report.errors.size()
	report.elapsed_ms=Time.get_ticks_msec()-started
	print("LONG_WORLD ",JSON.stringify(report))
	quit(int(not report.passed))

func digest(value)->String:
	return Store.Parts._canonical(value).sha256_text()

func kept(w:Dictionary)->String:
	var keep={}
	for id in w.props:
		if id.begins_with("rumor") or w.props[id].kind=="portal":
			keep[id]=w.props[id]
	return digest(keep)

func score(i:int,value:String)->String:
	return "Movement %d / %s."%[i+1,value]

func retune(w:Dictionary,i:int)->String:
	# Update a cited source, its two bindings and their fingerprints by hand.
	# The third binding is an intentional exception and must stay untouched.
	var n=10*i+1
	var value=RETUNED[i]
	var text=score(i,value)
	var fact=w.lore.facts["phrase%d"%n]
	w.props["score%d"%n].text=text
	fact.stamp=(fact.source+"\n"+text).sha256_text()
	fact.value=value
	var spoken="You have entered %s. Which note shall I carry?"%value
	var shown="End of %s. The high note opens the score."%value
	w.dialogue["note%d"%(n+1)].text=spoken
	w.zones["reed%d"%(n+9)].description=shown
	for u in fact.uses:
		if u.exception:continue
		var rendered=spoken if u.target.begins_with("dialogue.") else shown
		u.stamp=(u.target+"\n"+rendered).sha256_text()
	return """Set the text of props.score%d to "%s".
Change fact phrase%d to "%s".
Confirm source for fact phrase%d.
Repair fact phrase%d."""%[n,text,n,value,n,n]

func stage_group(w:Dictionary,i:int)->String:
	var n=10*i+1
	var ink=INKS[i%INKS.size()]
	var angle=12*(i+1)
	var place=SETTINGS[i%SETTINGS.size()]
	var depth=1+(i%4)
	for x in range(n,n+10):
		w.zones["reed%d"%x].style=place
		w.actors["keeper%d"%x].role="Tuner %d / register %d"%[x,i+1]
		w.props["pipe%d"%x].color=ink
		w.props["pipe%d"%x].yaw=float(angle)
		w.props["droplet%d"%x].pos=[-4.0,-float(depth)]
	return """For each number from %d to %d:
Set the style of zones.reed{n} to %s.
Set the role of actors.keeper{n} to "Tuner {n} / register %d".
Color props.pipe{n} %s.
Rotate props.pipe{n} to %d degrees.
Move props.droplet{n} to (-4, -%d).
End repeat."""%[n,n+9,place,i+1,ink,angle,depth]

func step(label:String,request:String,expected:Dictionary={})->bool:
	var clock=Time.get_ticks_msec()
	var source_hash=desk.revision
	var expanded=Series.expand(request)
	if not check(not expanded.has("error"),label+" · "+str(expanded.get("error"))):return false
	var sentences=0
	for line in expanded.text.split("\n"):
		var s=line.strip_edges()
		if s and not s.begins_with("#"):sentences+=1
	var plan=English.plan(request,desk.world)
	if not check(not plan.has("error"),label+" · "+str(plan.get("error"))):return false
	var candidate=Store.apply(desk.world,plan)
	if not check(not candidate.has("error"),label+" · "+str(candidate.get("error"))):return false
	if not check(FileAccess.get_sha256(desk.path)==source_hash,label+" preview touched disk"):return false
	if expected:
		if not check(candidate.world==expected,label+" · independent oracle mismatch"):
			printerr(str(Store.compare(expected,candidate.world)).left(300))
			return false
		if not check(kept(candidate.world)==keeper_hash,label+" changed a gate or protected sign"):return false
		if not check(Lore.warnings(candidate.world).is_empty(),label+" drifted"):return false
		report.revisions+=1
	var issue=desk.commit(candidate.world,source_hash)
	if not check(not issue,label+" commit · "+issue):return false
	var fresh=Store.new(desk.path)
	issue=fresh.open()
	if not check(not issue and fresh.revision==desk.revision,label+" reopen · "+issue):return false
	if not check(digest(fresh.world)==digest(candidate.world),label+" different after reload"):return false
	report.commits+=1
	report.reopens+=1
	report.operations+=plan.ops.size()
	report.instructions+=sentences
	var file="steps/%03d-%s.txt"%[report.commits,label]
	var handle=FileAccess.open(folder.path_join(file),FileAccess.WRITE)
	if not check(handle!=null,"Cannot write "+file):return false
	handle.store_string(request.strip_edges()+"\n")
	handle.close()
	var row={"file":file,"sha256":FileAccess.get_sha256(folder.path_join(file)),"revision":desk.revision,"instructions":sentences,"operations":plan.ops.size(),"ms":Time.get_ticks_msec()-clock}
	report.steps.append(row)
	revisions.append(desk.revision)
	if report.commits%6==0 or not expected:print("Saved ",label," · ",report.commits," revisions · ",row.ms," ms")
	return true

func export_copy(tag:String)->bool:
	var path=folder.path_join(tag+".json")
	var issue=Store.export_world(desk.world,path)
	if not check(not issue and FileAccess.get_sha256(path)==desk.revision,"Export "+tag+" · "+issue):return false
	report[tag.to_lower()+"_sha256"]=desk.revision
	return true

func build()->bool:
	report.scripts["docs/measurements/long_world.gd"]=FileAccess.get_sha256("res://docs/measurements/long_world.gd")
	for name in CHAPTERS:
		var path="docs/measurements/06-"+name+".txt"
		report.scripts[path]=FileAccess.get_sha256("res://"+path)
		if not step(name,FileAccess.get_file_as_string("res://"+path)):return false
	if not export_copy("Before") or not inspect_world(desk.world,false):return false
	var initial=desk.world.duplicate(true)
	keeper_hash=kept(desk.world)
	report.protected_sha256=keeper_hash
	var expected=desk.world.duplicate(true)
	for i in 24:
		var k=(i*7)%24
		if not step("Retune-%02d"%(k+1),retune(expected,k),expected):return false
		var j=(i*5+13)%24
		if not step("Register-%02d"%(j+1),stage_group(expected,j),expected):return false
	if not export_copy("After") or not inspect_world(desk.world,true):return false
	if not diff_rows(initial,desk.world):return false
	if not faults():return false
	return replay_history()

func run():
	var args=OS.get_cmdline_user_args()
	if not check(args.size()==1 and args[0].is_absolute_path(),"Pass one absolute path to an empty folder after --"):return finish(false)
	folder=args[0]
	if not check(DirAccess.dir_exists_absolute(folder) and DirAccess.get_files_at(folder).is_empty() and DirAccess.get_directories_at(folder).is_empty(),"Use an empty folder"):return finish(false)
	if not check(DirAccess.make_dir_absolute(folder.path_join("steps"))==OK,"Could not write steps"):return finish(false)
	desk=Store.new(folder.path_join("Work.json"))
	var issue=Store.export_world(Store.blank(),desk.path)
	if not issue:issue=desk.open()
	if not check(not issue,"Blank project · "+issue):return finish(false)
	finish(build())

func inspect_world(w:Dictionary,revised:bool)->bool:
	if not check(w.zones.size()==243 and w.props.size()==2647 and w.actors.size()==w.dialogue.size() and w.actors.size()==240,"Record totals"):return false
	if not check(w.start=="main" and w.props.begin.to=="reed1" and w.props.begin.zone=="main","Opening"):return false
	for feature in ["inventory","journal","combat","progression"]:
		if not check(w.modules.get(feature)==false,"Core module active · "+feature):return false
	var choices=0
	var variants=0
	var gates=0
	var portals=0
	for prop in w.props.values():
		if prop.kind=="portal":portals+=1
		if prop.has("requires"):gates+=1
	for n in range(1,241):
		var stage="reed%d"%n
		var act="keeper%d"%n
		var line="note%d"%n
		var note=w.dialogue[line]
		if not check(w.actors[act].zone==stage and w.actors[act].dialogue==line and note.speaker==act and note.choices.size()==2,"Speaker, location and choices · "+line):return false
		for i in 2:
			var flags={"played%d"%n:true,"high%d"%n:i==1}
			if not check(note.choices[i].effects.flags==flags,"Decision effects · "+line):return false
			choices+=1
		if n>1:
			var source=1 if n==240 else n-1
			if not check(note.variants.size()==1 and note.variants.front().requires.flags=={"high%d"%source:true},"Variant source · "+line):return false
			variants+=1
		var back=w.props["back%d"%n]
		if not check(back.zone==stage and back.to==("main" if n==1 else "reed%d"%(n-1)) and not back.has("requires"),"Back gate · "+stage):return false
		if n<240:
			var forward=w.props["onward%d"%n]
			if not check(forward.zone==stage and forward.to=="reed%d"%(n+1) and forward.requires.flags=={"played%d"%n:true},"Forward gate · "+stage):return false
	if not check(portals==484 and gates==265 and variants==239 and choices==480,"Portal, gate, variant and choice counts"):return false
	for place in ["glass","rain"]:
		var gate=w.props[place+"gate"]
		if not check(gate.zone=="reed240" and gate.to==place and gate.requires.flags=={"played240":true,"high1":place=="glass"} and w.props["return"+place].to=="reed240","Final fork · "+place):return false
	if not check(w.lore.facts.size()==24 and Lore.warnings(w).is_empty(),"No pre-existing or dangling contradictions"):return false
	for i in 24:
		var n=10*i+1
		var fact=w.lore.facts["phrase%d"%n]
		var first_edition=w.props["rumor%d"%n].text
		if not check(fact.subject=="zones.reed%d"%n and fact.source=="props.score%d.text"%n and fact.uses.size()==3,"Provenance for movement %d"%(i+1)):return false
		if not check(fact.uses[2].exception=="A surviving first edition." and fact.uses[2].target=="props.rumor%d.text"%n,"Exception · %d"%n):return false
		if not check(fact.value==RETUNED[i] if revised else first_edition=="The first edition calls this %s."%fact.value,"First edition · %d"%n):return false
		if not check(w.props["score%d"%(n+9)].requires.flags=={"high%d"%n:true},"Distant score gate · %d"%n):return false
		if not check(w.props["score%d"%n].text==score(i,fact.value) and w.dialogue["note%d"%(n+1)].text.contains(fact.value) and w.zones["reed%d"%(n+9)].description.contains(fact.value),"Cross-scene fact · %d"%n):return false
	report.merge({"zones":w.zones.size(),"props":w.props.size(),"actors":w.actors.size(),"dialogue":w.dialogue.size(),"choices":choices,"variants":variants,"portals":portals,"gates":gates,"facts":w.lore.facts.size(),"protected_uses":24,"dependent_texts":48})
	return true

func diff_rows(initial:Dictionary,final:Dictionary)->bool:
	var stable={}
	var changed=0
	var records=0
	var counts={}
	for table in ["zones","actors","props","dialogue"]:
		counts[table]=0
		for id in initial[table]:
			records+=1
			if initial[table][id]==final[table][id]:stable[table+"."+id]=initial[table][id]
			else:
				changed+=1
				counts[table]+=1
	report.records=records
	report.changed_records=changed
	report.changed_by_table=counts
	report.unchanged_records=stable.size()
	report.unchanged_sha256=digest(stable)
	return check(records==3370 and changed==894 and stable.size()==2476 and counts=={"actors":240,"dialogue":24,"props":444,"zones":186},"Revisions drifted beyond their known record set")

func probe(request:String)->Dictionary:
	return Store.apply(desk.world,English.plan(request,desk.world))

func reject(request:String,contains:String)->bool:
	var result=probe(request)
	if not check(result.has("error") and contains in result.error and not result.has("world"),"Expected "+contains+" in "+str(result.get("error","accepted"))):return false
	report.rejections.append({"request":request,"error":result.error.left(360)})
	return true

func faults()->bool:
	var snapshot=Store.encode(desk.world).sha256_text()
	var stamp=desk.revision
	var stale='Set the text of props.score1 to "A different movement."'
	var custom='Set the text of dialogue.note2 to "I want this line in my own words."'
	var entries=[]
	for problem in [[CONTRADICTION,"Contradiction"],[stale,"Stale source"],[custom,"Manual edit"]]:
		var result=probe(problem[0])
		if not check(result.has("world"),"Missing diagnostic draft · "+problem[0]):return false
		var warnings=Lore.warnings(result.world)
		if not check(warnings.size()==1 and problem[1] in warnings[0],"Wrong diagnostic · "+str(warnings)):return false
		entries.append({"request":problem[0],"finding":warnings[0]})
		var reason={"Contradiction":"Contradiction between","Stale source":"Confirm source","Manual edit":"Manual edit"}[problem[1]]
		if not reject(problem[0]+"\nRepair fact phrase1.",reason):return false
	var exception=probe(CONTRADICTION+'\nMark fact counter as an exception because "An obsolete publisher’s claim."')
	if not check(exception.has("world") and Lore.warnings(exception.world).is_empty() and exception.world.lore.facts.size()==25,"Explicit exception did not preserve alternative testimony"):return false
	if not reject("Remove actors.keeper89.","missing actors.keeper89"):return false
	if not reject("For each number from 239 to 241:\nColor props.pipe{n} teal.\nEnd repeat.","props.pipe241"):return false
	# Independent test of sequence reachability for this fixture. The only
	# writer of played121 lives beyond the only forward exit from reed120.
	var blocked=probe(BROKEN_GATE)
	if not check(blocked.has("world") and blocked.world.props.onward120.requires.flags=={"played121":true},"Missing deliberately circular prerequisite"):return false
	var visited={"main":true}
	var available={}
	for n in range(1,241):
		var zone="reed%d"%n
		visited[zone]=true
		var d=blocked.world.dialogue[blocked.world.actors["keeper%d"%n].dialogue]
		available.merge(d.choices[0].effects.flags,true)
		if n==240:break
		var open=true
		for key in blocked.world.props["onward%d"%n].requires.flags:
			if not available.get(key,false):open=false
		if not open:break
	var lost=desk.world.zones.size()-visited.size()
	if not check(lost==122 and not visited.has("reed121"),"Expected exactly 122 downstream rooms to be cut off"):return false
	var repaired=Store.apply(blocked.world,English.plan(REPAIR_GATE,blocked.world))
	if not check(repaired.get("world")==desk.world,"Repaired gate changed other records"):return false
	if not check(FileAccess.get_sha256(desk.path)==stamp and Store.encode(desk.world).sha256_text()==snapshot,"Fault injection touched the accepted world"):return false
	report.issues=entries
	report.broken_gate={"request":BROKEN_GATE,"repair":REPAIR_GATE,"reachable":visited.size(),"lost_zones":lost,"restored":true}
	return true

func replay_history()->bool:
	if not check(desk.history.size()==Store.LIMIT and desk.future.is_empty(),"History retention"):return false
	var current=revisions.size()-1
	var first=current-Store.LIMIT
	for back in [true,false]:
		for i in Store.LIMIT:
			var issue=desk.travel(back)
			current+=-1 if back else 1
			if not check(not issue and desk.revision==revisions[current] and FileAccess.get_sha256(desk.path)==revisions[current],"History diverged at "+str(current+1)+" · "+issue):return false
			if back:report.undos+=1
			else:report.redos+=1
		if not check(not desk.travel(back).is_empty() and desk.revision==revisions[current],"Unexpected extra history"):return false
		if back and not check(current==first,"Wrong undo boundary"):return false
	var stale=desk.commit(Store.blank(),revisions[first])
	if not check(not stale.is_empty() and FileAccess.get_sha256(desk.path)==report.after_sha256,"A stale change reached disk"):return false
	report.stale_message=stale
	return true

