extends SceneTree
const Lore=preload("res://runtime/lore.gd")
const Store=preload("res://addons/grove/workspace.gd")
const Graph=preload("res://addons/grove/graph.gd")
const English=preload("res://addons/grove/english.gd")
const Brief=preload("res://addons/grove/brief.gd")
const Model=preload("res://addons/grove/model.gd")
const INTRO="""Add an actor named Ada at (2, 2)
Add a sign named Ledger at (-5, 0)
Set the text of Ledger to "Ada grew up in Eastport."
Add a sign named Marker at (-2, 3)
Add a sign named Rumor at (4, 3)
Add a line named Greeting for Ada: "Hello."
Record fact birth: Ada's home is "Eastport" from props.ledger.text on branch dawn from day 1 to day 20
Also find fact birth by "amber coast"
Use fact birth in dialogue.greeting.text as "I grew up in {value}."
Use fact birth in props.marker.text as "Road to {value}."
Use fact birth in props.rumor.text as "She is from {value}."
Protect props.rumor.text for fact birth because "An intentionally misleading clue."
Set the text of Rumor to "I saw her arrive from the moon."
"""
var checks=0
var failures=0

func check(ok:bool,label:String):
	checks+=1
	if not ok:
		failures+=1
		printerr("FAILED: ",label)

func apply(w:Dictionary,cmd:String)->Dictionary:
	var proposal=Store.apply(w,English.plan(cmd,w))
	check(proposal.has("world"),cmd.left(60)+" "+proposal.get("error",""))
	return proposal.get("world",w)

func denied(w:Dictionary,cmd:String):
	var before=Store.encode(w)
	var result=Store.apply(w,English.plan(cmd,w))
	check(result.has("error") and before==Store.encode(w),"reject "+cmd)

func _story()->Dictionary:
	var blank=Store.blank()
	var r=Brief.compile(INTRO,blank)
	check(r.has("world"),"Brief "+r.get("error",""))
	if not "world" in r: return {}
	var w=r.world
	check(w==apply(blank,INTRO),"same English result")
	check(not blank.has("lore") and not blank.props,"draft only")
	check(w.dialogue.greeting.text=="I grew up in Eastport.","dialogue use")
	check(w.props.marker.text=="Road to Eastport.","sign use")
	check(Lore.warnings(w).is_empty(),"intentional lie preserved")
	check("lore.facts.birth.source" in Graph.references(w,"props","ledger"),"typed source edge")
	check("lore.facts.birth.subject" in Graph.references(w,"actors","ada"),"typed subject edge")
	check("lore.facts.birth.uses[0].target" in Graph.references(w,"dialogue","greeting"),"typed use edge")
	check(Lore.search(w,"amber")[0].id=="birth","author alias")
	check(Lore.search(w,"residence")[0].subject=="actors.ada","concept expansion")
	check(Lore.search(w,"residence",3,"dawn",20).size()==1,"inclusive timeline")
	check(Lore.search(w,"residence",3,"night",10).is_empty(),"ignore sibling")
	check(Lore.search(w,"residence",3,"dawn",21).is_empty(),"ignore past day")
	check("Eastport" in Model.prompt("Write a greeting",w,{"table":"actors","id":"ada"},"writing"),"bounded prompt context")
	check(Lore.context(w,"unrelated",{"table":"dialogue","id":"greeting"})[0].id=="birth","linked line retrieves source fact")
	check(Lore.search(w,"unknown").is_empty(),"no false match on unknown word")
	var authors=apply(w,'Record fact a: Ada’s surname is "王" from actors.ada.name\nAlso find fact a by "姓氏"')
	check(Lore.search(authors,"A")[0].id=="a","exact ID survives stop-word filtering")
	check(Lore.search(authors,"姓氏")[0].value=="王","Unicode alias and value")
	check(Lore.search(authors,"",2,"frost",0)[0].id=="a","empty-query timeline includes shared branch")
	check(Store.verify(Store.parse(Store.encode(authors))).has("world"),"round trip provenance")
	var link=w.duplicate(true)
	link.props.erase("ledger")
	check(Graph.errors(link).is_empty(),"Keep deleted source")
	link=w.duplicate(true)
	link.props.erase("marker")
	check(Graph.errors(link).is_empty(),"Keep deleted dependent")
	for cmd in ["Date fact birth from day 9 to day 2", "Use fact birth in props.marker.text as \"no marker\"", "Use fact birth in props.ledger.text as \"{value}\""]:
		check(not apply(w,cmd).is_empty(),"Keep "+cmd)
	for cmd in ["Record fact next: Ada's color is \"blue\" from props.missing.text", "Set the source of fact birth to actors.ada.role"]:
		check(not apply(w,cmd).is_empty(),"Keep "+cmd)
	for cmd in ["Record fact birth: Ada's color is \"blue\" from props.ledger.text", "Use fact birth in props.marker.pos as \"{value}\"", "Use fact birth in props.rumor.text as \"{value}\"", "Change fact missing to \"Westport\"", "Set the subject of fact birth to Unknown"]:
		denied(w,cmd)
	return w

func _branches(w:Dictionary):
	var sibling=apply(w,"""Record fact alternate: Ada's home is "Snow Hill" from zones.main.name on branch frost from day 1 to day 20
Use fact alternate in zones.main.description as "Born in {value}."
Record fact tomorrow: Ada's home is "Dry Hill" from zones.main.name on branch dawn from day 21 to day 40""")
	check(not Lore.warnings(sibling),"distinct branches, successive date ranges")
	var broken=apply(sibling,'Record fact error: Ada’s HOME is "Lagoon" from zones.main.name on branch dawn from day 20 to day 22')
	var notice=" ".join(Graph.warnings(broken))
	check("Contradiction" in notice and "birth" in notice and "tomorrow" in notice and "alternate" not in notice,"detect both shared-day endpoints")
	check(not apply(broken,"Repair fact birth").is_empty(),"Contradictions are advisory")
	var excepted=apply(broken,'Mark fact error as an exception because "An alternate account."')
	check(Lore.warnings(excepted).is_empty() and Lore.search(excepted,"Lagoon")[0].exception=="An alternate account.","explicit exception retained")
	var active=apply(excepted,"Clear the exception for fact error\nSet the branch of fact error to shared")
	check(not Lore.warnings(active).is_empty(),"shared branch competes with named branches")
	var restored=apply(active,"Remove fact error")
	check(restored==sibling,"remove restores branch purity")
	var changed=apply(sibling,'Change fact birth to "Westport"')
	check("Stale dependent" in " ".join(Lore.warnings(changed)),"changed text flagged")
	var impact=" ".join(Lore.impact(sibling,changed))
	check("dawn" in impact and "props.marker.text" in impact and "protected" in impact and not "frost" in impact,"branch-local blast radius")
	var unreviewed=apply(changed,'Set the text of Ledger to "Born in Westport."')
	check("Stale source" in " ".join(Graph.warnings(unreviewed)) and Lore.context(unreviewed,"Westport")[0].stale,"source changes flagged for author and model")
	check(not apply(unreviewed,"Repair fact birth").is_empty(),"Stale sources are advisory")
	var corrected=apply(unreviewed,"Confirm source for fact birth\nRepair fact birth")
	check(corrected.props.marker.text=="Road to Westport." and corrected.dialogue.greeting.text=="I grew up in Westport.","repair all stale fields")
	check(corrected.zones.main.description==sibling.zones.main.description and corrected.props.rumor.text==sibling.props.rumor.text,"independent branch and intentional exception unchanged")
	check(Lore.warnings(corrected).is_empty(),"repair clears diagnostics")
	var manual=apply(corrected,'Set the text of Marker to "Hand edited."')
	check("Manual edit" in " ".join(Lore.warnings(manual)),"authored override detected")
	denied(manual,"Repair fact birth")
	var resolved=apply(manual,"Refresh props.marker.text for fact birth")
	check(resolved==corrected,"explicit retry only changes selected target")
	var tweaked=apply(corrected,"""Set the field of fact birth to "Origin"
Set the subject of fact birth to Main
Set the source of fact birth to actors.ada.name
Remove alias "amber coast" from fact birth
Unprotect props.rumor.text for fact birth
Unlink props.rumor.text from fact birth""")
	check(tweaked.lore.facts.birth.uses.size()==2 and tweaked.lore.facts.birth.subject=="zones.main" and tweaked.lore.facts.birth.source=="actors.ada.name","edit or remove bindings")
	check(not apply(tweaked,"Clear lore").has("lore"),"clear lore only")

func _validation(w:Dictionary):
	for bad in [false,{},{"facts":[]},{"facts":{"bad":false}},{"facts":{"x":{}}},{"facts":{"bad.id":{}}}]:
		check(Lore.validate(bad)!="","bad shape "+str(bad))
	for edit in [{"from_day":1.5},{"to_day":INF},{"branch":"Bad!"},{"value":{}},{"source":"props.foo.script"},{"stamp":"fake"},
			{"uses":[null]},{"extra":true},{"exception":" "},{"field":""},{"aliases":["yes","Yes"]}]:
		var invalid=w.lore.duplicate(true)
		invalid.facts.birth.merge(edit,true)
		check(Graph.errors(w.merged({"lore":invalid},true)).is_empty(),"Keep fact "+str(edit))
	var dup=w.lore.duplicate(true)
	dup.facts.copy=dup.facts.birth.duplicate(true)
	check(not Lore.validate(dup),"Shared dependent fields")
	# Binding a fact to a missing record keeps lore valid and active.
	var missing_use=apply(w,'Use fact birth in props.nope.text as "Road to {value}."')
	check(Lore.validate(missing_use.lore)=="" and preload("res://runtime/playable.gd").world(missing_use).has("lore"),"Missing dependent target keeps lore valid in Playable")
	var mw="\n".join(Lore.warnings(missing_use))
	check("props.nope.text" in mw and not Lore.search(missing_use,"birth").is_empty(),"Missing dependent target warns and preserves fact search · "+mw)
	var with_nope=missing_use.duplicate(true)
	with_nope.props.nope={"name":"Nope","kind":"sign","zone":"main","pos":[4,4],"text":""}
	var repaired=apply(with_nope,"Repair fact birth")
	check(repaired.props.nope.text=="Road to Eastport.","Creating the missing record lets Repair fill it")

func _campaign(w:Dictionary):
	var world=w.duplicate(true)
	var facts=world.lore.facts
	var count=10000
	for i in count:
		var key="npc_%d"%i
		world.actors[key]={"name":"Scout %d"%i,"zone":"main","pos":[0,0]}
		var item=facts.birth.duplicate()
		item.subject="actors."+key
		item.field="specialty"
		item.branch="shared"
		item.value="repair" if i==8427 else "walk"
		item.aliases=[]
		item.uses=[]
		facts["role_%d"%i]=item
	# Plant one incorrect source, one stale dependent and one alternate
	# branch alongside thousands of independent records.
	var special=facts.role_8427.duplicate(true)
	special.branch="frost"
	special.field="hometown"
	special.value="Tarn"
	special.source="props.ledger.text"
	special.stamp=Lore.stamp(special.source,"Before the city changed its name.")
	special.uses=[{"target":"zones.main.description","template":"Scout from {value}.","exception":"","stamp":Lore.stamp("zones.main.description","Scout from Mist.")}]
	world.zones.main.description="Scout from Mist."
	facts["archive"]=special
	var sibling=special.duplicate(true)
	sibling.value="Stillwater"
	sibling.branch="dawn"
	sibling.uses=[]
	sibling.stamp=Lore.stamp(sibling.source,world.props.ledger.text)
	facts["sibling"]=sibling
	var size=Store.encode(world).to_utf8_buffer().size()
	check(size<16*1024*1024 and Store.verify(world).has("world"),"synthetic authored world fits the schema and file budget")
	var idx=Lore.new()
	var start=Time.get_ticks_usec()
	idx.rebuild(world)
	var ready=Time.get_ticks_usec()
	for i in 100:
		var hit=idx.find("mend",3,"dawn",3)
		check(hit.size()==1 and hit[0].id=="role_8427","rank sparse concept")
	var stop=Time.get_ticks_usec()
	var conflict=facts.role_8427.duplicate(true)
	conflict.value="lost"
	conflict.branch="dawn"
	facts.fault=conflict
	var problem=" ".join(Lore.warnings(world))
	check("role_8427" in problem and "fault" in problem,"detect planted contradiction")
	check("Stale source" in problem and "Stale dependent" in problem and "archive" in problem,"stale fields planted")
	var edited=apply(world,'Change fact fault to "repair"\nConfirm source for fact archive\nRepair fact archive')
	check(edited.zones.main.description=="Scout from Tarn." and edited.lore.facts.sibling==sibling,"repair only the authored target")
	var delta=" ".join(Lore.impact(world,edited))
	check("archive" in delta and "zones.main.description" in delta and "sibling" not in delta,"report only changed branches")
	check(not Lore.warnings(edited),"repair planted contradiction")
	check("protected" in str(Lore.search(edited,"birth")[0].targets),"preserve clue during campaign repair")
	print("Campaign lore · %d facts · %d bytes · index %.1f ms · 100 sparse concept lookups %.1f ms · first hit role_8427"%[facts.size(),size,(ready-start)/1000.0,(stop-ready)/1000.0])

func _init():
	var w=_story()
	if w:
		_branches(w)
		_validation(w)
		_campaign(w)
	print("World memory · %d checks, %d failures"%[checks,failures])
	quit(int(failures>0))
