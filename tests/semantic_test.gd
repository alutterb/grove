extends SceneTree
const Lore=preload("res://runtime/lore.gd")
const Store=preload("res://addons/grove/workspace.gd")
const English=preload("res://addons/grove/english.gd")

# Separate query/answer vocabulary. The build script never reads this file.
# Each query needs two clues. Another 99 facts share each clue independently.
# Several questions require a specific instance of a class or a related
# object, not just synonyms. Include difficult probes in the denominator.
const PROBES=[
	["physician","textile","doctor","cloth"],
	["pilot","airplane","aviator","plane"],
	["musician","violin","instrumentalist","fiddle"],
	["carpenter","timber","woodworker","lumber"],
	["cyclist","cheese","biker","cheddar"],
	["architect","cathedral","designer","church"],
	["chef","kettle","cook","pot"],
	["miner","gem","prospector","jewel"],
	["explorer","cave","adventurer","grotto"],
	["student","classroom","pupil","schoolroom"],
	["poet","verse","bard","poetry"],
	["monarch","castle","king","palace"],
	["chemist","poison","pharmacist","atropine"],
	["educator","flower","instructor","blossom"],
	["jailer","prisoner","turnkey","hostage"],
	["smith","forge","blacksmith","smithy"],
	["soldier","battlefield","trooper","battleground"],
	["dentist","tooth","orthodontist","incisor"],
	["conductor","orchestra","bandleader","symphony"],
	["shepherd","sheep","herder","ewe"],
	["diver","ocean","frogman","sea"],
	["veterinarian","puppy","vet","dog"],
	["banker","cash","teller","currency"],
	["sailor","vessel","crewman","watercraft"],
	["passenger","fuel","commuter","petrol"],
	["driver","wheel","cabby","tire"],
	["baker","bread","pastrycook","loaf"],
	["astronomer","comet","stargazer","icy body"],
	["farmer","harvest","grower","crop"],
	["author","novel","writer","book"],
	["florist","bouquet","flower seller","arrangement"],
	["reporter","photograph","journalist","picture"],
]
var failures=0
var checks=0

func check(ok:bool,label:String):
	checks+=1
	if not ok:
		failures+=1
		printerr("FAILED: ",label)

func _branches()->Dictionary:
	var draft=Store.blank()
	var result=Store.apply(draft,English.plan("""Add an actor named Kai at (1, 1)
Add a sign named Depot at (-2, 0)
Set the text of Depot to "Kai keeps petrol on clear mornings."
Add a sign named Shed at (-3, 2)
Set the text of Shed to "Kai stores firewood for emergencies."
Add a sign named Stand at (1, 3)
Add a sign named Decoy at (1, 4)
Add a sign named Hall at (2, 3)
Set the text of Hall to "Kai keeps petrol on clear mornings."
Add a sign named Pier at (3, 0)
Set the text of Pier to "Kai uses propane in fog."
Add a sign named Inn at (0, 3)
Set the text of Inn to "Kai uses petrol next week."
Record fact sunrise: Kai's stock is "petrol" from props.depot.text on branch clear from day 1 to day 6
Use fact sunrise in props.stand.text as "Bring {value}."
Use fact sunrise in props.decoy.text as "Bring {value}."
Protect props.decoy.text for fact sunrise because "Intentional misdirection."
Set the text of Decoy to "Bring nothing."
Change fact sunrise to "kerosene"
Set the text of Depot to "Kai keeps kerosene on clear mornings."
Record fact sunset: Kai's stock is "propane" from props.pier.text on branch fog from day 1 to day 6
Record fact later: Kai's stock is "petrol" from props.inn.text on branch clear from day 7 to day 9
Record fact reserve: Kai's backup is "firewood" from props.shed.text""",draft))
	check(result.has("world"),"natural language to fact search "+result.get("error",""))
	if not result.has("world"): return {}
	var w=result.world
	var index=Lore.new()
	index.rebuild(w)
	check(index.find("fuel",8,"",-1,{},false).is_empty(),"no alias or keyword bridge")
	var all=index.find("fuel",8,"",6)
	check(all.size()==3,"two simultaneous branches and one shared fact")
	for hit in all:
		check(hit.match=="meaning · fuel → "+hit.value,"semantic evidence names matched value")
		check(hit.source==w.lore.facts[hit.id].source,"exact source path")
		check(hit.stale==(hit.id=="sunrise"),"stale is local to source version")
	for pair in [["clear",1,"sunrise"],["clear",6,"sunrise"],["clear",7,"later"],["fog",6,"sunset"]]:
		var context=Lore.context(w,"fuel",{},6,pair[0],pair[1])
		var ids=context.map(func(hit): return hit.id)
		check(ids.size()==2 and "reserve" in ids and pair[2] in ids,"scoped context "+str(pair))
		check(JSON.stringify(context).length()<2200,"writer budget")
	check(index.find("fuel",8,"fog",7).size()==1,"expired facts disappear")
	check(index.find("zzvxqmn").is_empty(),"silent on invented word")
	check(index.find("sunrise",1)[0].match=="exact ID","exact ID explainable")
	check(index.find("fuels",8,"clear",1).size()==2,"plural fallback")
	index.rebuild(draft)
	check(index.find("fuel").is_empty(),"no stale search cache across projects")
	return w

func rank_of(rows:Array,id:String)->int:
	for i in rows.size():
		if rows[i].id==id: return i+1
	return 0

func _campaign(w:Dictionary):
	var facts=w.lore.facts
	var roles=[]
	var objects=[]
	for query in PROBES:
		roles.append(query[2])
		objects.append(query[3])
	roles.append_array("accountant acrobat administrator agent analyst animal apprentice translator archivist artisan assistant attorney climber barber barista biologist bookkeeper botanist broker builder butler cameraman captain caterer clerk clown coach composer consultant courier critic dancer decorator director editor electrician engineer entertainer firefighter forester geologist guide historian inspector investigator janitor judge librarian lifeguard magician manager mechanic merchant messenger nurse operator organizer painter performer photographer plumber porter producer professor programmer publisher researcher pathologist".split(" "))
	objects.append_array("album anchor apple arrow atlas axe bag ball basket bed bell belt boot bottle bowl box bracelet brush bucket candle card carpet chain chair chalk clock coat coin comb compass crown cup curtain cushion desk drum feather flag flute fork frame glove guitar hat helmet jug key ladder lamp leaf letter map mask mirror mug necklace notebook paddle pen pillow plate radio ring rope scarf shell shield shoe".split(" "))
	check(roles.size()==100 and objects.size()==100,"grid dimensions")
	for i in 100:
		for j in 100:
			var id="entry_%d_%d"%[i,j]
			var actor="unit_%d"%(100*i+j)
			var description="%s holding %s"%[roles[i],objects[j]]
			w.actors[actor]={"name":"Unit %d"%(100*i+j),"role":description,"zone":"main","pos":[0,0]}
			var path="actors."+actor+".role"
			facts[id]={"subject":"actors."+actor,"field":"register","value":description,"source":path,
				"stamp":Lore.stamp(path,description),"branch":"shared","from_day":0,
				"to_day":999999,"exception":"","uses":[]}
	check(Store.verify(w).has("world"),"schema-valid 10,000-record grid")
	var index=Lore.new()
	var start=Time.get_ticks_usec()
	index.rebuild(w)
	var ready=Time.get_ticks_usec()
	var scoped=index.find("Kai fuel",8,"clear",6)
	check(scoped.any(func(r): return r.id=="sunrise" and r.stale),"stale branch evidence in campaign")
	check(not scoped.any(func(r): return r.id in ["sunset","later"]),"no sibling or future leakage")
	var lexical=0
	var first=0
	var top=0
	var mrr=0.0
	var misses=[]
	for i in PROBES.size():
		var query="Which %s has the %s?"%[PROBES[i][0],PROBES[i][1]]
		var target="entry_%d_%d"%[i,i]
		var baseline=rank_of(index.find(query,5,"",-1,{},false),target)
		var results=index.find(query,5)
		var rank=rank_of(results,target)
		lexical+=int(baseline>0)
		first+=int(rank==1)
		if rank>0:
			top+=1
			mrr+=1.0/rank
			var hit=results[rank-1]
			check(hit.match.begins_with("meaning") and Lore.read(w,hit.source)==hit.value and not hit.stale,"semantic support and provenance for "+query)
		else: misses.append(query)
		check(index.find(query,5)==results,"deterministic ranking "+query)
	var stop=Time.get_ticks_usec()
	check(lexical==0,"no direct lexical or alias hits on test pairs")
	check(first>=22 and top>=24,"semantic ranking at campaign scale")
	print("Semantic search · %d entries · %d probes · baseline hit@5 %d · semantic top1 %d · hit@5 %d · MRR@5 %.3f · rebuild %.1f ms · three runs/probe %.1f ms"%[facts.size(),PROBES.size(),lexical,first,top,mrr/PROBES.size(),(ready-start)/1000.0,(stop-ready)/1000.0])
	print("Semantic misses · ",misses)
	# Exercise every distinct combination in the same vocabulary, including
	# the diagonal above. These are recombinations, not 1,024 independent labels.
	var pair_top=0
	var pair_first=0
	var pair_mrr=0.0
	var pair_baseline=0
	var n=PROBES.size()
	for i in n:
		for j in n:
			var query="Which %s has the %s?"%[PROBES[i][0],PROBES[j][1]]
			var id="entry_%d_%d"%[i,j]
			var rank=rank_of(index.find(query,5),id)
			pair_baseline+=int(rank_of(index.find(query,5,"",-1,{},false),id)>0)
			pair_first+=int(rank==1)
			pair_top+=int(rank>0)
			if rank: pair_mrr+=1.0/rank
	print("Recombined queries · %d · baseline hit@5 %d · semantic top1 %d · hit@5 %d · MRR@5 %.3f"%[n*n,pair_baseline,pair_first,pair_top,pair_mrr/(n*n)])
	check(pair_first>=600 and pair_top>=640 and pair_baseline==0,"two-clue recombinations")

	_repair(w)

func _repair(w:Dictionary):
	var seed="""Record fact dispute: Kai's stock is "petrol" from props.hall.text on branch clear from day 4 to day 6
Record fact deception: Kai's stock is "nothing" from props.decoy.text on branch clear from day 1 to day 6
Mark fact deception as an exception because "Deliberate lie." """
	var planted=Store.apply(w,English.plan(seed.strip_edges(),w))
	check(planted.has("world"),"plant contradiction and exception "+planted.get("error",""))
	if not planted.has("world"): return
	var before=planted.world
	var warnings=Lore.warnings(before)
	print("Campaign evidence · ",warnings)
	var causes=" ".join(warnings)
	check(warnings.size()==3 and "Contradiction" in causes and "dispute" in causes and "days 4–6" in causes,"named conflict and overlap")
	check("Stale source · sunrise" in causes and "props.depot.text" in causes and "props.hall.text" in causes,"pinpoint stale origin")
	check("Stale dependent · sunrise" in causes and "props.stand.text" in causes,"pinpoint outdated binding")
	var hits=Lore.search(before,"Kai fuel",12,"clear",5)
	check(hits.any(func(hit): return hit.id=="dispute" and hit.source=="props.hall.text"),"semantic retrieval finds competing assertion")
	check(hits.any(func(hit): return hit.id=="sunrise" and hit.stale and "props.decoy.text (protected)" in hit.targets),"semantic retrieval names protected target")
	var fix="""Set the text of Hall to "Kai keeps kerosene on clear mornings."
Change fact dispute to "kerosene"
Confirm source for fact dispute
Confirm source for fact sunrise
Repair fact sunrise"""
	var proposal=Store.apply(before,English.plan(fix,before))
	check(proposal.has("world"),"reviewed repair "+proposal.get("error",""))
	if not proposal.has("world"): return
	var after=proposal.world
	check(Lore.warnings(after).is_empty(),"all three causes resolved")
	check(before.props.stand.text=="Bring petrol." and after.props.stand.text=="Bring kerosene.","dependent repaired in proposal only")
	check(after.props.decoy.text=="Bring nothing." and before.lore.facts.deception==after.lore.facts.deception,"protected text and intentional exception survive")
	check(before.lore.facts.sunset==after.lore.facts.sunset and before.lore.facts.later==after.lore.facts.later,"independent branch and future unchanged")
	var corrected=Lore.search(after,"Kai fuel",12,"clear",5)
	check(not corrected.any(func(hit): return hit.stale),"no stale retrieval after repair")
	print("Repair · %d facts · %d alerts before · %d after · protected claim retained"%[after.lore.facts.size(),warnings.size(),Lore.warnings(after).size()])

func _init():
	var start=Time.get_ticks_usec()
	var size=Lore.semantic_size()
	check(size>=60000,"local semantic vocabulary")
	print("Semantic terms · %d · first load %.1f ms"%[size,(Time.get_ticks_usec()-start)/1000.0])
	var w=_branches()
	if w: _campaign(w)
	print("Semantic retrieval · %d checks, %d failures"%[checks,failures])
	quit(int(failures>0))
