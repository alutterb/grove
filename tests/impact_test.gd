extends SceneTree

const Impact=preload("res://addons/grove/impact.gd")
const Store=preload("res://addons/grove/workspace.gd")
const English=preload("res://addons/grove/english.gd")
const SAMPLE="""Disable combat, inventory, journal and progression.
Add a scene called Gallery.
Add a portal named Lift in Main at (1, 2) to Gallery at (0, 5).
Add an actor named Ada in Main at (2, 2).
Add a sign named Ledger in Main at (-5, 0).
Set the text of Ledger to "Ada came from Eastport."
Add a sign named Marker in Gallery at (-2, 3).
Add a sign named Rumor in Gallery at (4, 3).
Add a line named Greeting for Ada: "Hello."
Add a choice "Remember this place." to Greeting then set remembered true.
Require remembered is true for Lift.
Record fact birth: Ada's home is "Eastport" from props.ledger.text on branch dawn from day 1 to day 20.
Use fact birth in dialogue.greeting.text as "I grew up in {value}."
Use fact birth in props.marker.text as "Road to {value}."
Use fact birth in props.rumor.text as "She is from {value}."
Protect props.rumor.text for fact birth because "Wrong by design."
Set the text of Rumor to "I saw her arrive from the moon.".
"""

var count=0
var failures=0

func expect(value:bool,label:String)->bool:
	count+=1
	if not value:
		failures+=1
		printerr("FAILED ",label)
	return value

func keyed(d:Dictionary)->Dictionary:
	var result={}
	for r in d.rows:
		expect(not result.has(r.key),"One witness per impacted key")
		result[r.key]=r
	return result

func run_example():
	var blank=Store.blank()
	var response=Store.apply(blank,English.plan(SAMPLE,blank))
	if not expect(not response.has("error"),str(response.get("error"))):return
	var w=response.world
	var original=w.duplicate(true)
	var index=Impact.new()
	if not expect(index.build(w)=="","Index sample"):return
	var result=index.follow("ledger")
	if not expect(result.get("key")=="props.ledger","Resolve display name"):return
	var rows=keyed(result)
	if not expect(rows.has_all(["facts.birth","props.rumor","props.marker","dialogue.greeting","flags.remembered","props.lift"]),"Cross-scene chain"):return
	expect(rows["facts.birth"].depth==1 and rows["facts.birth"].path=="props.ledger.text","Field provenance")
	expect(rows["props.rumor"].protected and "Wrong by design" in rows["props.rumor"].reason,"Protected lore field")
	expect(rows["dialogue.greeting"].via=="facts.birth" and rows["dialogue.greeting"].kind=="binding","Remote use")
	expect(rows["props.lift"].origin=="props.ledger" and rows["props.lift"].depth==4 and rows["props.lift"].via=="flags.remembered","Gate consequence")
	expect(rows["props.lift"].route==["props.ledger","facts.birth","dialogue.greeting","flags.remembered","props.lift"],"Causal witness")
	expect(not rows.has("zones.main") and not rows.has("zones.gallery"),"Scene membership stays one way")
	expect(result.total==rows.size() and not result.truncated,"Complete walk")
	var tiny=index.follow("props.ledger",1,100)
	expect(tiny.total==1 and tiny.truncated and tiny.more_depth,"Depth bound")
	var top=index.follow("props.ledger",5,2)
	expect(top.total==rows.size() and top.rows.size()==2 and top.truncated and not top.more_depth,"Row limit independent of depth")
	expect(top.rows==result.rows.slice(0,2),"Deterministic prefix")
	for args in [["missing",1,1],["ledger",0,1],["ledger",257,1],["ledger",1,0],["ledger",1,4097]]:
		expect(index.follow(args[0],args[1],args[2]).has("error"),"Unknown key or invalid bounds")
	var mirror=Store.parse(Store.encode(w))
	expect(Impact.changes(w,mirror).changed.is_empty(),"Number type changes after loading don't cause false positives")
	expect(Impact.trace(mirror,"PROPS.LEDGER")==result,"Order independent of reopening")
	var edit=w.duplicate(true)
	edit.props.ledger.text="She came from Alcove."
	var review=Impact.changes(w,edit)
	expect(review.changed==["props.ledger"] and review.total==result.total,"Multi-source preview")
	edit.props.rumor.name="Marker"
	expect(Impact.trace(edit,"Marker").has("error"),"Ambiguous names fail closed")
	expect(Impact.trace(edit,"props.marker").get("rows",[])==[],"Unambiguous leaf")
	var invalid=edit.duplicate(true)
	invalid.props.lift.to="unknown"
	expect(index.build(invalid)!="" and index.follow("Ledger").has("error"),"Old index does not survive failed rebuild")
	expect(Impact.changes(w,invalid).has("error") and Impact.changes(invalid,w).has("error"),"Reject a broken reference on either side")
	expect(original==w,"Trace never rewrites data")

func run_relations():
	var w=Store.blank()
	w.simulation={}
	w.quests={"relay":{"name":"Relay","stages":{"open":"Open","closed":"Closed"},"end":["closed"]}}
	w.dialogue={
		"command":{"text":"Listen","choices":[{"label":"Begin","next":"loop","effects":{"quests":{"relay":"open"},"flags":{"start":false}}}]},
		"loop":{"text":"Return","choices":[{"label":"Back","next":"command"}]},
		"reader":{"text":"Current","variants":[{"id":"connected","requires":{"quests":{"relay":"open"}},"text":"Open"}],"choices":[]},
		"unrelated":{"text":"Current","variants":[{"id":"other","requires":{"quests":{"relay":"closed"}},"text":"Closed"}],"choices":[]}}
	w.props={
		"switch":{"name":"Switch","kind":"console","zone":"main","pos":[2,0]},
		"lamp":{"name":"Lamp","kind":"box","zone":"main","pos":[0,0],"finish":{"pattern":"oak","when":{"flag":"reset","value":true,"finish":{"pattern":"brass"}}}}}
	w.goals={"task":{"name":"Start","steps":[{"on":"interact","target":"switch","label":"Press"}],
		"timer":{"seconds":5,"retry":{"flags":{"reset":true}},"failure":{"flags":{"lost":true}}},
		"requires":{"flags":{"start":false}},"effects":{"flags":{"done":true}}}}
	w.actors={"guide":{"name":"Guest","zone":"main","pos":[0,3],
		"reaction":{"flag":"done","value":true,"zone":"main","pos":[-2,1],"activity":"Wait"},
		"mind":{"bond":{"flag":"approved","minimum":1},"goals":{"home":{"flag":"lost","value":true,"zone":"main","pos":[-2,4],"activity":"Return","priority":1}}}}}
	w.factions={"one":{"name":"First"},"two":{"name":"Second"}}
	w.diplomacy={"pacts":{"partners":{"a":"one","b":"two","alliance":1,"conflict":1,"truce":"approved"}}}
	var index=Impact.new()
	var error=index.build(w)
	if not expect(error.is_empty(),error):return
	var review=index.follow("dialogue.command",16)
	var rows=keyed(review)
	expect(rows.has_all(["dialogue.loop","stages.relay.open","dialogue.reader","flags.start","goals.task","flags.reset","flags.lost","flags.done","actors.guide","props.lamp","flags.approved","pacts.partners","flags.partners_allied"]),"Conditional, timer, stage and computed paths")
	expect(not rows.has("dialogue.unrelated") and not rows.has("dialogue.command"),"Other stage excluded and cycle stopped")
	expect(index.follow("stages.relay.closed").rows[0].key=="dialogue.unrelated","Stable stage reference")
	var after=w.duplicate(true)
	after.dialogue.command.choices[0].effects.quests.relay="closed"
	var diff=Impact.changes(w,after,16)
	var revised=keyed(diff)
	expect(diff.changed==["dialogue.command"],"Exactly one changed record")
	expect(revised["dialogue.reader"].version=="before" and revised["dialogue.unrelated"].version=="after","Preserve removed and added chains")
	expect(revised["dialogue.loop"].version=="both","Shared witness")
	expect(index.follow("flags.lost").rows[0].kind=="activity" and index.follow("flags.done").rows[0].kind=="reaction","Guarded activity and reaction")
	expect(index.follow("props.switch").rows[0].key=="goals.task","Ordered activity target")

func run_inventory():
	var w=Store.blank()
	w.items={"ore":{"name":"Ore","kind":"misc"},"token":{"name":"Token","kind":"key"}}
	w.props={
		"depot":{"name":"Depot","kind":"box","zone":"main","pos":[0,3]},
		"gate":{"name":"Door","kind":"box","zone":"main","pos":[1,1],"requires":{"items":{"token":1}}},
		"source":{"name":"Source","kind":"pickup","zone":"main","pos":[2,2],"item":"ore"}}
	w.exchange={"stations":{"props.depot":{"recipes":{"token":{"count":1,"ingredients":{"ore":2}}}}}}
	var found=Impact.trace(w,"Source")
	if not expect(not found.has("error"),str(found.get("error"))):return
	var rows=keyed(found)
	expect(rows["props.gate"].route==["props.source","items.ore","props.depot","items.token","props.gate"],"Crafting dependency crosses station")
	expect(rows["items.token"].kind=="supply","Station supplies output")

func run_memory():
	var w=Store.blank()
	w.props={"box":{"kind":"box","name":"Example","zone":"main","pos":[1,1]}}
	w.memory={"rationale":{"text":"Left on the platform","watch":{"props.box":"a".repeat(64)}}}
	var after=w.duplicate(true)
	after.props.erase("box")
	var result=Impact.changes(w,after)
	if not expect(result.get("changed")==["props.box"],"Removal is a direct edit"):return
	expect(result.rows.size()==1 and result.rows[0].key=="memory.rationale","Watch survives record deletion")
	expect(Impact.trace(after,"props.box").rows[0].kind=="watch","Why did a removed record matter?")
	after=w.duplicate(true)
	after.memory.rationale.text="A new note"
	expect(Impact.changes(w,after).changed==["memory.rationale"],"Decision-only revision")
	expect(Impact.changes(after,Store.blank()).changed==["memory.rationale","props.box"],"Root order and metadata erasure")
	after.memory["free"]={"text":"Keep the sky","watch":{}}
	expect(Impact.trace(after,"memory.free").get("total")==0,"Standalone decision")
	var bad=after.duplicate(true)
	bad.memory.free.watch={"props.box":"bad"}
	expect(Impact.trace(bad,"memory.free").has("error"),"Bad fingerprints do not enter the index")

func run_scale():
	var w=Store.blank()
	for i in 2500:
		var id="panel"+str(i)
		w.props[id]={"name":"Panel "+str(i),"kind":"box","zone":"main","pos":[0,1],"requires":{"flags":{"alert":i%2==0}}}
	var index=Impact.new()
	if not expect(index.build(w)=="","Index large world"):return
	var all_rows=index.follow("flags.alert",1,4096)
	if not expect(all_rows.total==2500 and not all_rows.truncated,"Large fan-out"):return
	var first=index.follow("flags.alert",1,25)
	expect(first.total==2500 and first.rows==all_rows.rows.slice(0,25) and first.truncated,"Page prefix")
	var last=""
	for row in all_rows.rows:
		expect(last<row.key and row.via=="flags.alert" and row.depth==1,"Stable order")
		last=row.key
	expect(index.follow("Panel 5").total==0,"Distant panels sharing a zone and flag are independent")

func _initialize():
	run_example()
	run_relations()
	run_scale()
	run_memory()
	run_inventory()
	print("Impact · %d checks, %d failures"%[count,failures])
	quit(int(failures>0))
