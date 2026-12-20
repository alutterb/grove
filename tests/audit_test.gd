extends SceneTree
const Audit=preload("res://addons/grove/audit.gd")
const Explorer=preload("res://addons/grove/explorer.gd")
const Store=preload("res://addons/grove/workspace.gd")

var checks=0
var failures=0

func check(ok:bool,reason:String):
	checks+=1
	if not ok:
		failures+=1
		push_error(reason)

func find(report:Dictionary,kind:String,target:String="")->Dictionary:
	for item in report.findings:
		if item.kind==kind and (not target or item.target==target):return item
	return {}

func run(w:Dictionary,request:String="Audit campaign")->Dictionary:
	var before=w.duplicate(true)
	var report=Audit.run(w,request)
	check(w==before,"Never mutate project data.")
	check(not report.has("error"),str(report.lines))
	for entry in report.findings+report.get("targets",{}).values():
		if entry.replayed:
			check(entry.steps.size()==entry.actions.size(),"Route alignment")
			var replay=Explorer.replay(w,JSON.parse_string(JSON.stringify(entry.actions)))
			check(not replay.error,"Replay after writing and reading JSON: "+replay.error)
	return report

func base()->Dictionary:
	var w=Store.blank()
	w.actors["guide"]={"name":"Guide","zone":"main","pos":[2,0],"dialogue":"offer"}
	w.dialogue["offer"]={"text":"Ready?","choices":[]}
	return w

func trip()->Dictionary:
	var w=base()
	w.zones["island"]={"name":"Island"}
	w.quests["journey"]={"name":"A Journey","stages":{"start":"Board","a":"Stay","b":"Depart"},"end":["a","b"]}
	w.dialogue.offer.choices=[
		{"label":"Start","requires":{"quests":{"journey":"none"}},"effects":{"quests":{"journey":"start"}}},
		{"label":"Stay","requires":{"quests":{"journey":"start"}},"effects":{"quests":{"journey":"a"}}},
		{"label":"Depart","requires":{"quests":{"journey":"start"}},"effects":{"quests":{"journey":"b"}}}]
	w.props["out"]={"name":"Jetty","kind":"portal","zone":"main","to":"island","pos":[0,2],"requires":{"quests":{"journey":"start"}}}
	return w

func _init():
	var w=trip()
	var report=run(w)
	var trap=find(report,"deadlock","quest.journey")
	check(report.targets["quest.journey"].status=="reached" and not trap.is_empty(),"Good paths must not hide the stranded branch.")
	check(trap.get("replayed",false) and trap.actions.back().id=="out","Show how to reach the trap.")
	check("quest.journey.a" in report.stages and "quest.journey.b" in report.stages,"Both endings")
	check(report.dependencies.providers["quest.journey.start"]==["dialogue.offer.choices[0]"],"Stage setter")
	check(report.dependencies.needs["props.out"]==["quest.journey.start"],"Portal gate")
	check(report.dependencies.zones.main[0].ends_with("island"),"Portal destination")
	report=run(w,"Please audit the quest A Journey with 2 states.")
	check(report.truncated and report.targets["quest.journey"].status=="unknown" and report.findings.is_empty(),"Truncated graph is inconclusive.")
	w.props["back"]={"name":"Return","kind":"portal","zone":"island","to":"main","pos":[0,2]}
	check(run(w,"Audit deadlocks").findings.is_empty(),"Alternate endings with a return path")
	w.props.out.requires={"flags":{"ticket":true}}
	report=run(w,"Audit dependencies")
	for kind in ["missing_source","blocked_gate","unreachable_region"]:
		check(not find(report,kind).is_empty(),"Closed portal · "+kind)
	w=trip()
	w.goals={"visit":{"name":"Round Trip","steps":[{"on":"enter","target":"island","label":"Arrive"},{"on":"talk","target":"guide","label":"Report"}]}}
	report=run(w,'Audit goal "Round Trip"')
	check(report.targets.keys()==["goal.visit"] and report.targets["goal.visit"].status=="unreachable","Scoped ordered event analysis")
	check(find(report,"deadlock","goal.visit").get("replayed",false),"Ordered event trap")
	w.props["back"]={"name":"Return","kind":"portal","zone":"island","to":"main","pos":[0,2]}
	report=run(w,"Audit goal visit")
	check(report.targets["goal.visit"].replayed and report.findings.is_empty(),"Ordered chain repaired")

	w=base()
	w.dialogue.offer.choices=[{"label":"Claim","effects":{"xp":7}}]
	report=run(w,"Audit rewards")
	var farm=find(report,"repeat_reward")
	check(farm.get("gain",{}).get("xp",0)==7 and farm.actions.size()==4 and farm.loop_start==0,"Twice-replayed XP reward")
	w.dialogue["thanks"]={"text":"Enjoy.","choices":[]}
	w.dialogue.offer.choices[0].next="thanks"
	farm=find(run(w),"repeat_reward")
	check(farm.get("actions",[]).size()==6 and farm.actions.back().kind=="begin","Esc from thank-you line")
	w.dialogue.offer.choices[0].requires={"flags":{"paid":false}}
	w.dialogue.offer.choices[0].effects.flags={"paid":true}
	check(run(w).findings.is_empty(),"A single claim is not an exploit.")
	w=base()
	w.items["token"]={"name":"Token","kind":"key"}
	w.props["coin"]={"name":"Coin","kind":"pickup","zone":"main","pos":[1,1],"item":"token"}
	w.dialogue.offer.choices=[{"label":"Trade","effects":{"xp":5,"items":{"token":-1}}}]
	check(run(w).findings.is_empty(),"A finite trade is not free.")
	w.dialogue.offer.choices=[{"label":"Prize","effects":{"items":{"token":2}}}]
	farm=find(run(w),"repeat_reward")
	check(farm.get("gain",{}).get("inventory.token",0)==2,"Repeated inventory reward")
	w.dialogue.offer.choices=[{"label":"Goodbye"}]
	w.goals={"hello":{"name":"Hello","steps":[{"on":"talk","target":"guide","label":"Speak"}],"effects":{"xp":50}}}
	check(run(w).findings.is_empty(),"An automatic one-shot goal is safe.")
	for text in ["Audit all files","Audit quest","Audit goal Missing","Audit campaign with 0 states","Audit dependencies with 10001 states"]:
		check(Audit.run(w,text).has("error"),"Reject "+text)
	check(Audit.recognizes("Please audit rewards") and not Audit.recognizes("Add Audit Desk"),"Command dispatch")
	check(Audit.run({}).has("error"),"Malformed data rejected")

	w=JSON.parse_string(FileAccess.get_file_as_string("res://examples/last_relay.json"))
	report=run(w)
	check(report.findings.is_empty() and not report.truncated and report.regions.size()==2,"No false positives on Last Relay")
	for stage in ["ridge","canal","shared"]:
		check("quest.water."+stage in report.stages,"Alternative resolution "+stage)
	w=Store.blank()
	var previous=w.start
	for i in 96:
		var next="z"+str(i)
		w.zones[next]={"name":"Station "+str(i)}
		w.props[next]={"name":"Train","kind":"portal","zone":previous,"to":next,"pos":[0,2]}
		previous=next
	w.goals={"arrive":{"name":"Arrive","steps":[{"on":"enter","target":previous,"label":"Arrival"}]}}
	report=run(w)
	check(report.regions.size()==97 and report.targets["goal.arrive"].actions.size()==96 and report.findings.is_empty(),"96 transitions across 97 regions")
	print("audit · %d checks, %d failures"%[checks,failures])
	quit(1 if failures else 0)
