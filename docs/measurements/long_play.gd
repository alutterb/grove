extends SceneTree
## A game-specific oracle for the Rain Organ test data, never loaded into
## unrelated projects. Only real runtime actions advance the player's state.
const Store=preload("res://addons/grove/workspace.gd")
const State=preload("res://runtime/state.gd")
const Migration=preload("res://runtime/migration.gd")
const Locales=preload("res://runtime/locales.gd")
const Lore=preload("res://runtime/lore.gd")
const Graph=preload("res://addons/grove/graph.gd")
const Pack=preload("res://addons/grove/pack.gd")
const COUNT=240
const PATTERNS=["low","high","odd","even","first_high","first_low"]
const MID=[2,120,240]
var temp="user://score-%d-%d"%[OS.get_process_id(),Time.get_ticks_usec()]
var report={"checks":0,"errors":[],"routes":[],"old_saves":0,"unapproved_refused":0,"migrated":0,
	"same_revision_reloads":0,"protected_targets":0,"updated_targets":0,"all_full_actions":0,
	"resume_choices":0,"regional_reads":0,"regional_blocked":0,"locked_attempts":0,"profiles":[],"hashes":{},"mutations":[]}
var folder:String
var build:bool
var old_endings={}
var visits={}
var edges={}
var heard={}
var sinks={}

func test(ok:bool,reason:String)->bool:
	report.checks+=1
	if not ok and report.errors.size()<20:
		report.errors.append(reason)
	return ok

func _initialize():
	var args=OS.get_cmdline_user_args()
	if test(args.size() in [1,2] and args[0].is_absolute_path() and (args.size()==1 or args[1]=="--build"),"Pass the directory containing Before.json and After.json, optionally followed by --build."):
		folder=args[0]
		build=args.size()==2
		if test(DirAccess.make_dir_absolute(temp)==OK,"Open temporary save directory."):
			run()
			for file in DirAccess.get_files_at(temp):DirAccess.remove_absolute(temp.path_join(file))
			test(DirAccess.remove_absolute(temp)==OK,"Close temporary save directory.")
	report.passed=report.errors.is_empty() and report.get("complete",false)
	print("LONG_PLAY ",JSON.stringify(report))
	quit(int(not report.passed))

func vote(pattern:String,n:int)->int:
	match pattern:
		"low":return 0
		"high":return 1
		"odd":return n%2
		"even":return 1-n%2
		"first_high":return int(n==1)
		"first_low":return int(n!=1)
	return -1

func protected_drift(before:Dictionary,after:Dictionary)->Array:
	var changed=[]
	for f in before.lore.facts.values():
		for use in f.uses:
			if use.exception and Lore.read(before,use.target)!=Lore.read(after,use.target):changed.append(use.target)
	return changed

func continuity(before:Dictionary,after:Dictionary)->bool:
	if not test(before.has("lore") and after.has("lore"),"Authored facts present."):return false
	for w in [before,after]:
		if not test(Lore.warnings(w).is_empty(),"No unresolved facts."):return false
	if not test(protected_drift(before,after).is_empty(),"Manual exceptions untouched."):return false
	for n in range(1,COUNT,10):
		var id="phrase%d"%n
		var a=before.lore.facts.get(id)
		var b=after.lore.facts.get(id)
		if not test(a!=null and b!=null and a.value!=b.value,"Retuned "+id):return false
		var expected=["dialogue.note%d.text"%(n+1),"zones.reed%d.description"%(n+9),"props.rumor%d.text"%n]
		for use in b.uses:
			if not test(use.target in expected,"Unexpected paragraph for "+id):return false
			expected.erase(use.target)
			var current=Lore.read(after,use.target)
			if use.exception:
				if not test(use.target=="props.rumor%d.text"%n and current!=use.template.replace("{value}",b.value),"Protected rumor "+id):return false
				report.protected_targets+=1
			else:
				if not test(current==use.template.replace("{value}",b.value) and current!=Lore.read(before,use.target),"Updated field "+use.target):return false
				report.updated_targets+=1
		if not test(expected.is_empty(),"Every expected field checked for "+id):return false
	var disturbed=after.duplicate(true)
	disturbed.props.rumor1.text+=" A stray edit."
	var offenders=protected_drift(before,disturbed)
	if not test(offenders==["props.rumor1.text"] and Lore.warnings(disturbed).is_empty(),"Separate baseline detects drift within a deliberately protected rumor."):return false
	report.mutations.append({"edited":"props.rumor1.text","found":offenders,"oracle":"protected text comparison"})
	return true

func checkpoint(s,path:String,n:int,profile:String)->Dictionary:
	if not test(s.save_game(path)=="","Write old slot."):return {}
	var snap=s.data.duplicate(true)
	var old=State.new()
	old.reset(s.world,s._world_hash)
	if not test(old.load_game(path)=="" and old.data==snap,"Reload old slot on original content."):return {}
	report.old_saves+=1
	var raw=FileAccess.get_file_as_string(path)
	var envelope=JSON.parse_string(raw)
	if not test(envelope.world==s._world_hash,"Save identity."):return {}
	if profile=="runtime" and n==COUNT and s.data.flags.size()>=COUNT:
		var branch="Glass" if s.data.flags.high1 else "Rain"
		old_endings[branch]=raw
	return {"n":n,"path":path,"snapshot":snap,"sha256":raw.sha256_text()}

func denial(s,portal:String,reason:String)->bool:
	var old=s.data.duplicate(true)
	var error=s.interact(portal)
	report.locked_attempts+=1
	return test(error!="" and reason in error and s.data==old,"Expected refusal at "+portal+" for "+reason+", got "+error)

func cross_to(s,id:String,zone:String)->bool:
	var error=s.interact(id)
	if not test(error=="" and s.data.zone==zone and s.data.talk=="","Travel "+id+" to "+zone+". "+error):return false
	visits[zone]=true
	edges[id]=true
	return true

func travel(s,pattern:String,start:int,profile:String,slots:Array,save:bool)->Dictionary:
	var fresh=start==1
	var high=bool(vote(pattern,1))
	var end="glass" if high else "rain"
	var other="raingate" if high else "glassgate"
	var lines=PackedStringArray()
	var action_count=0
	var variants=0
	if fresh:
		visits[s.data.zone]=true
		if not cross_to(s,"begin","reed1"):return {}
		action_count+=1
	for n in range(start,COUNT+1):
		var zone="reed%d"%n
		var gate="onward%d"%n if n<COUNT else end+"gate"
		var line="note%d"%n
		if not test(s.data.zone==zone,"Expected "+zone):return {}
		if fresh or n!=start:
			# One regional score reacts nine rooms later. Access control is
			# checked independently from the dialogue and the final branch.
			if n%10==0:
				var sign_name="score%d"%n
				if vote(pattern,n-9)==1:
					if not test(s.interact(sign_name)=="" and s.world.props[sign_name].text!="","Read regional score at "+zone):return {}
					report.regional_reads+=1
					action_count+=1
				else:
					if not denial(s,sign_name,("high%d"%(n-9)).capitalize()):return {}
					report.regional_blocked+=1
			if not denial(s,gate,("played%d"%n).capitalize()):return {}
			if not test(s.talk_to("keeper%d"%n)=="" and s.data.talk==line,"Talk at "+zone):return {}
			action_count+=1
		elif not test(s.data.talk==line,"Conversation still open on "+line):return {}
		if save and n in MID:
			var path=temp.path_join("%s-%s-%d.json"%[profile,pattern,n])
			var slot=checkpoint(s,path,n,profile)
			if slot.is_empty():return {}
			slots.append(slot)
		var shown=Locales.resolve(s.world,line,s)
		var echo=n>1 and vote(pattern,1 if n==COUNT else n-1)==1
		if not test(shown.has("variant_id")==echo,"Expected branch response at "+line):return {}
		if echo:
			var options=s.world.dialogue[line].variants
			if not test(options.size()==1 and shown.text==options[0].text and shown.text!=s.world.dialogue[line].text,"Audible echo "+line):return {}
			variants+=1
		elif not test(shown.text==s.world.dialogue[line].text,"Base score at "+line):return {}
		heard[line+("/alternate" if echo else "/base")]=true
		lines.append(shown.text)
		var picked=vote(pattern,n)
		if not test(s.choose(picked)=="" and s.data.talk=="" and s.data.flags.get("played%d"%n)==true and s.data.flags.get("high%d"%n)==bool(picked),"Decision "+line):return {}
		if not test(s.data.flags.high1==high,"Opening decision preserved in "+zone):return {}
		if n==COUNT and not denial(s,other,"high1".capitalize()):return {}
		if not cross_to(s,gate,"reed%d"%(n+1) if n<COUNT else end):return {}
		action_count+=2
	if not test(s.data.zone==end and s.data.flags.size()==2*COUNT,"All choices retained at "+end):return {}
	for n in range(1,COUNT+1):
		if not test(s.data.flags.get("played%d"%n) and s.data.flags.get("high%d"%n)==bool(vote(pattern,n)),"Unrelated flag changed at "+str(n)):return {}
	var coda="chime" if high else "downpour"
	if not test(s.interact(coda)=="" and s.world.props[coda].text!="","Read coda "+coda):return {}
	lines.append(s.world.props[coda].text)
	action_count+=1
	sinks[end]=true
	if fresh:report.all_full_actions+=action_count
	else:report.resume_choices+=COUNT-start+1
	return {"start":start,"end":end,"choices":COUNT-start+1,"actions":action_count,"variants":variants,
		"text_sha256":"\n".join(lines).sha256_text(),"state_sha256":JSON.stringify(s.data,"",true,true).sha256_text()}

func stripped(w:Dictionary)->Dictionary:
	var v=w.duplicate(true)
	v.erase("lore")
	v.theme.erase("notes")
	v.theme.erase("voice")
	v.partition={"size":16,"cache":4,"prefetch":0}
	return v

func state_for(w:Dictionary,identity:String):
	var s=State.new()
	# Cache the verified snapshot's fingerprint across independent restarts.
	s.reset(w,identity)
	return s

func profile(name:String,old:Dictionary,raw:Dictionary,approved:Dictionary)->bool:
	var id_old=Migration.fingerprint(old)
	var id_new=Migration.fingerprint(approved)
	var lane=0 if name=="editor" else 1
	var chain=approved.migrations.back()
	if not test(chain.source[lane]==id_old and chain.target[lane]==id_new and id_old!=id_new,"Expected distinct "+name+" fingerprints."):return false
	if not test(Migration.fingerprint(raw)==id_new and Migration.save_family(approved,id_new)==id_old,"Approved save family."):return false
	var baseline=state_for(raw,id_new)
	var initial=baseline.data.duplicate(true)
	report.profiles.append({"profile":name,"old":id_old,"new":id_new})
	for pattern in (PATTERNS if name=="editor" else ["low","high"]):
		var s=state_for(old,id_old)
		var t=state_for(approved,id_new)
		var slots=[]
		var first=travel(s,pattern,1,name,slots,true)
		if first.is_empty():return false
		var path=temp.path_join(name+"-"+pattern+"-end.json")
		var end=checkpoint(s,path,COUNT+1,name)
		if end.is_empty():return false
		slots.append(end)
		var next=travel(t,pattern,1,name,[],false)
		if next.is_empty():return false
		if not test(s.data==t.data and first.end==next.end and first.variants==next.variants,"Consequences on fresh replay."):return false
		if pattern=="low" and not test(first.text_sha256!=next.text_sha256,"Fresh base dialogue reflects the retune."):return false
		var row={"profile":name,"pattern":pattern,"before":first,"after":next,"resumes":[]}
		for slot in slots:
			if not test(baseline.load_game(slot.path)==Migration.MISMATCH and baseline.data==initial,"Unapproved revision refused without mutation."):return false
			report.unapproved_refused+=1
			var resumed=state_for(approved,id_new)
			var issue=resumed.load_game(slot.path)
			if not test(issue=="" and resumed.data==slot.snapshot,"Restored complete slot. "+issue):return false
			if not test(FileAccess.get_sha256(slot.path)==slot.sha256,"Migration did not write the original slot."):return false
			report.migrated+=1
			if slot.n<=COUNT:
				var replay=travel(resumed,pattern,slot.n,name,[],false)
				if replay.is_empty():return false
			if not test(resumed.data==t.data,"Restored continuation matches fresh revised play."):return false
			if not test(resumed.save_game(slot.path)=="" and FileAccess.get_sha256(slot.path+".bak")==slot.sha256,"Resaving keeps original backup."):return false
			var verify=state_for(approved,id_new)
			if not test(verify.load_game(slot.path)=="" and verify.data==t.data,"Read revised save without reconversion."):return false
			report.same_revision_reloads+=1
			row.resumes.append({"at":slot.n,"line":slot.snapshot.talk,"zone":slot.snapshot.zone,"flags":slot.snapshot.flags.size(),"outcome":verify.data.zone})
		report.routes.append(row)
		var flags=t.data.flags.duplicate()
		if not cross_to(t,"return"+next.end,"reed240") or not cross_to(t,next.end+"gate",next.end):return false
		if not test(t.data.flags==flags,"Return portal preserves decisions."):return false
		if name=="editor" and pattern=="low" and not reverse_choice(approved,slots[2].path+".bak",id_new):return false
	return true

func reverse_choice(w:Dictionary,slot:String,identity:String)->bool:
	# Backtrack through every return portal. Revisit earlier decisions without
	# assigning the state directly or clearing the intervening permissions.
	var s=state_for(w,identity)
	if not test(s.load_game(slot)=="" and s.data.talk=="note240" and not s.data.flags.high1,"Resume the final conversation from the original low branch."):return false
	if not test(s.begin("")=="","Leave the conversation."):return false
	var old=s.data.flags.duplicate()
	for n in range(COUNT,0,-1):
		if not cross_to(s,"back%d"%n,"main" if n==1 else "reed%d"%(n-1)):return false
	if not cross_to(s,"begin","reed1"):return false
	if not test(s.talk_to("keeper1")=="" and s.choose(1)=="","Change only the opening decision."):return false
	old.high1=true
	if not test(s.data.flags==old,"Other decisions survive backtracking."):return false
	for n in range(1,COUNT):
		if not cross_to(s,"onward%d"%n,"reed%d"%(n+1)):return false
	if not test(s.talk_to("keeper240")=="" and Locales.resolve(w,s.data.talk,s).get("variant_id")=="first","A changed opening changes the final echo."):return false
	if not test(s.choose(0)=="","Play the same last note."):return false
	if not denial(s,"raingate","high1".capitalize()) or not cross_to(s,"glassgate","glass"):return false
	report.backtrack={"old":"rain","new":s.data.zone,"changed":"high1","preserved_flags":old.size()-1,"reverse_portals":COUNT,"return_portals":COUNT+1}
	return true

func negative(w:Dictionary)->bool:
	# This mutation has valid types and references. The gate cannot open on
	# the low route while high1 stays false, even if every local note is played.
	var changed=w.duplicate(true)
	var n=COUNT-1
	var gate="onward%d"%n
	changed.props[gate].requires.flags.high1=true
	if not test(Graph.errors(changed).is_empty(),"Injected gate is structurally valid."):return false
	var identity=Migration.fingerprint(changed)
	var row={"edited":"props."+gate+".requires.flags.high1","value":true,"oracle":"branch replay"}
	for first in [0,1]:
		var s=state_for(changed,identity)
		if not test(s.interact("begin")=="","Start gate control."):return false
		for i in range(1,n+1):
			if not test(s.talk_to("keeper%d"%i)=="" and s.choose(first if i==1 else 0)=="","Control decision "+str(i)):return false
			var reason=s.interact("onward%d"%i)
			if first==0 and i==n:
				if not test("high1".capitalize() in reason and s.data.zone=="reed%d"%n,"Detect the first inaccessible room on the low branch."):return false
				row.blocked=s.data.zone
				row.reason=reason
			elif not test(reason=="" and s.data.zone=="reed%d"%(i+1),"Control advancement "+str(i)):return false
		if first==1:row.allowed=s.data.zone
	report.mutations.append(row)
	return true

func publish(world:Dictionary)->bool:
	var pack=folder.path_join("Rain-Organ.pck")
	for file in ["Rain-Organ.pck","Rain-Organ.pck.grove-tmp","Before-Rain.json","Before-Glass.json"]:
		var dir=DirAccess.open(folder)
		if not test(not dir.is_link(file) and not dir.file_exists(file) and not dir.dir_exists(file),"Choose new destinations for the pack and test saves."):return false
	var source=world.duplicate(true)
	source.partition={"size":16,"cache":4,"prefetch":0}
	var issue=Pack.build(source,pack)
	if not test(issue=="","Build partitioned pack. "+issue):return false
	report.pack_sha256=FileAccess.get_sha256(pack)
	for branch in ["Glass","Rain"]:
		var path=folder.path_join("Before-"+branch+".json")
		var out=FileAccess.open(path,FileAccess.WRITE)
		if not test(out!=null,"Write packaged example save."):return false
		out.store_string(old_endings[branch])
		out.close()
		report.hashes[path.get_file()]=FileAccess.get_sha256(path)
	return true

func run():
	var worlds=[]
	for name in ["Before.json","After.json"]:
		var file=folder.path_join(name)
		var read=Store.read_world(file)
		if not test(read.has("world"),read.get("error","Missing "+name)):return
		report.hashes[name]=FileAccess.get_sha256(file)
		worlds.append(read.world)
	var before=worlds[0]
	var after=worlds[1]
	if not test(not before.has("migrations") and not after.has("migrations"),"Independent revision snapshots."):return
	if not continuity(before,after):return
	if not negative(after):return
	var result=Migration.prepare(before,after)
	if not test(result.has("world"),result.get("error","Approval failed.")):return
	var approved=JSON.parse_string(JSON.stringify(result.world,"",true,true))
	if not test(Graph.errors(approved).is_empty() and approved.get("migrations",[]).size()==1,"Round-tripped revision approval."):return
	if not profile("editor",before,after,approved):return
	if not profile("runtime",stripped(before),stripped(after),stripped(approved)):return
	report.zones=visits.size()
	report.portals=edges.size()
	report.lines=heard.size()
	report.endings=sinks.keys()
	var portals=0
	for p in after.props.values():
		if p.kind=="portal":portals+=1
	report.available_portals=portals
	if not test(report.zones==after.zones.size() and report.lines==2*COUNT-1 and report.endings.size()==2 and report.portals==portals,"Full named room and conditional presentation coverage."):return
	for name in ["Before.json","After.json"]:
		if not test(report.hashes[name]==FileAccess.get_sha256(folder.path_join(name)),"Preserve "+name):return
	if build and not publish(approved):return
	report.complete=true
