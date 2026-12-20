extends SceneTree
const Audit=preload("res://addons/grove/continuity_audit.gd")
const Store=preload("res://addons/grove/workspace.gd")
const English=preload("res://addons/grove/english.gd")
const State=preload("res://runtime/state.gd")
var checks=0
var failures=0

func check(ok:bool,label:String):
	checks+=1
	if not ok:
		failures+=1
		printerr("FAILED: ",label)

func inspect(w:Dictionary,limit:int=100)->Dictionary:
	var copy=w.duplicate(true)
	var r=Audit.review(w,limit)
	check(copy==w,"Review must leave every record intact.")
	check(not r.has("error"),str(r.get("error","")))
	if r.has("error"):return {}
	check(r.total>=r.rows.size() and r.rows.size()<=limit,"Bounded but counted")
	check(r.truncated==(r.total>r.rows.size() or r.lore_capped),"Truncation is explicit")
	for row in r.rows:
		check(row.has_all(["key","via","depth","reason","kind","path"]) and row.key and row.reason,"Traceable finding")
	return r

func has(r:Dictionary,kind:String,at:String,why:String="")->bool:
	for row in r.rows:
		if row.kind==kind and row.key==at and why in row.reason:return true
	return false

func example()->Dictionary:
	var w=Store.blank()
	w.actors.guide={"name":"Artist","pos":[2,2],"zone":"main","dialogue":"ask"}
	w.dialogue.ask={"text":"Start?","choices":[]}
	w.zones.studio={"name":"Studio"}
	w.props.door={"name":"Door","pos":[2,4],"zone":"main","kind":"portal","to":"studio","requires":{"flags":{"ready":true}}}
	return w

func _gate():
	var w=example()
	w.dialogue.ask.choices=[{"label":"Later","effects":{"flags":{"ready":false}}}]
	var r=inspect(w)
	check(has(r,"gate","props.door","no provider for true") and r.unreachable_zones==1,"Writing only false cannot grant access.")
	w.props.door.requires.flags.ready=false
	check(inspect(w).total==0,"Unset flags begin false.")
	w.props.door.requires.flags.ready=true
	w.dialogue.ask.choices.append({"label":"Open","requires":{"flags":{"ready":true}},"effects":{"flags":{"ready":true}}})
	r=inspect(w)
	check(has(r,"choice","dialogue.ask","circular dependency") and has(r,"gate","props.door","flags.ready"),"A choice cannot supply its own prerequisite.")
	w.dialogue.ask.choices[1].requires.flags.ready=false
	check(inspect(w).total==0,"An alternative producer can open the gate.")
	w.dialogue.orphan={"text":"Unattached","choices":[{"label":"Again","next":"orphan"}]}
	r=inspect(w)
	check(r.total==1 and has(r,"line","dialogue.orphan","circular"),"Unseeded cycle in conversation")
	w.dialogue.ask.choices[0].next="orphan"
	w.dialogue.orphan.variants=[{"id":"night","requires":{"flags":{"dark":true}},"text":"Evening"}]
	check(has(inspect(w),"variant","dialogue.orphan","flags.dark"),"Variant lacks a source.")
	w.dialogue.ask.choices[0].effects.flags.dark=true
	check(inspect(w).total==0,"Reachable variant")
	w.dialogue.ask.choices[0].next="missing"
	check(Audit.review(w).has("error"),"Structural errors take precedence")
	check(Audit.review(Store.blank(),0).has("error"),"Invalid lower limit")
	check(Audit.review(Store.blank(),4097).has("error"),"Invalid upper limit")

func _branches():
	var w=example()
	w.quests.paint={"name":"Painting","stages":{"mix":"Mix","frame":"Frame"},"end":["frame"]}
	w.dialogue.ask.choices=[
		{"label":"Finish","requires":{"quests":{"paint":"mix"}},"effects":{"quests":{"paint":"frame"}}},
		{"label":"Begin","requires":{"quests":{"paint":"none"}},"effects":{"quests":{"paint":"mix"}}}]
	w.props.door.requires={"quests":{"paint":"frame"}}
	w.goals={"show":{"name":"Show","steps":[{"on":"enter","target":"studio","label":"Walk in"}],"effects":{"flags":{"lit":true}}}}
	w.props.sign={"name":"Sign","pos":[1,2],"zone":"studio","kind":"sign","requires":{"flags":{"lit":true}},"text":"Done"}
	var r=inspect(w)
	check(r.total==0 and r.reachable_zones==2 and r.reachable_goals==1,"Backward declaration order")
	var live=State.new()
	live.reset(w)
	for choice in [1,0]:
		check(live.talk_to("guide")=="" and live.choose(choice)=="","Replay actual progression")
	check(live.interact("door")=="" and live.interact("sign")=="" and live.data.flags.lit,"Follow the consequences into the next zone.")
	w.dialogue.ask.choices[1].effects.quests.paint="none"
	r=inspect(w)
	check(has(r,"stage","quests.paint","stages.paint.mix") and r.by_kind.stage==2,"Missing initial and derived stages")
	check(r.reachable_choices==1 and r.reachable_goals==0 and has(r,"goal","goals.show","enter.studio"),"Count downstream consequences")
	check(has(r,"gate","props.door","stages.paint.frame"),"Name the unavailable stage")
	w.goals.show.steps[0].target="main"
	check(has(inspect(w),"goal","goals.show","enter.main"),"Spawn alone does not fire enter.")
	w.props.door.to="main"
	w.props.door.requires={}
	w.goals.show.timer={"seconds":10,"start":"sign","failure":{"flags":{"alarm":true}}}
	r=inspect(w)
	check(has(r,"goal","goals.show","props.sign"),"Timer start is required")

func _resources():
	var w=example()
	w.dialogue.ask.choices=[{"label":"Buy","effects":{"items":{"pass":-1},"flags":{"ready":true}}}]
	w.items.pass={"kind":"misc","name":"Pass"}
	w.items.ink={"kind":"misc","name":"Ink"}
	w.exchange={"stations":{"actors.guide":{"recipes":{"pass":{"count":1,"ingredients":{"ink":3}}}}}}
	var r=inspect(w)
	check(has(r,"choice","dialogue.ask","items.pass") and has(r,"exchange","actors.guide","items.ink"),"Crafting prerequisite and negative item costs")
	w.props.pickup={"name":"Ink","zone":"main","kind":"pickup","item":"ink","count":3,"pos":[1,1]}
	check(inspect(w).total==0,"Pickup enables crafting")
	w.props.erase("pickup")
	w.enemies.robot={"name":"Robot","zone":"main","pos":[1,1],"drops":{"ink":3}}
	check(inspect(w).total==0,"Enabled combat can supply drops")
	w.modules={"combat":false}
	check(inspect(w).unreachable_zones==1,"Inactive encounters cannot supply drops")

func _lore():
	var w=Store.blank()
	var text="""Add an actor named Ada at (2, 2)
Add a sign named Origin at (-5, 0)
Set the text of Origin to "Dawn"
Add a sign named Marker at (-2, 3)
Record fact sign: Ada's shift is "Dawn" from props.origin.text
Use fact sign in props.marker.text as "Next visit at {value}"
Protect props.marker.text for fact sign because "Misleading clue"
Set the text of Marker to "Tonight"
Record fact rumor: Ada's shift is "Dusk" from actors.ada.name
Mark fact rumor as an exception because "Outdated record" """
	var proposal=Store.apply(w,English.plan(text,w))
	check(proposal.has("world"),str(proposal.get("error","")))
	if not proposal.has("world"):return
	w=proposal.world
	var r=inspect(w)
	check(r.exceptions==1 and r.protected==1 and not r.total,"Authored exceptions and protected text")
	w.lore.facts.rumor.exception=""
	w.props.origin.text="Revised"
	r=inspect(w)
	check(r.total==2 and has(r,"lore","facts.sign","Stale source") and "Contradiction" in r.rows[1].reason,"Source drift and collision")
	w.lore.facts.sign.uses[0].exception=""
	check(has(inspect(w),"lore","facts.sign","Manual edit"),"Edited dependent now visible")

func _copy_example():
	var text="""Disable combat, inventory, journal and progression.
Add an empty scene named Annex.
Add a portal named Gate in Main at (0, -3) to Annex at (0, 4).
Add an actor named Lux in Annex at (2, 0).
Add a line named Welcome for Lux: "I can open the annex."
Add a choice "Unlock it" to Welcome then set admitted true.
Require admitted is true for Gate."""
	var base=Store.blank()
	var proposal=Store.apply(base,English.plan(text,base))
	check(proposal.has("world"),str(proposal.get("error","")))
	if not proposal.has("world"):return
	var w=proposal.world
	var r=inspect(w)
	check(r.total==3 and r.reachable_choices==0,"A blocked entrance hides an actor and line.")
	check(has(r,"gate","props.gate","circular dependency") and has(r,"gate","props.gate","flags.admitted"),"Explain circular gate")
	var repair="Add a console named Desk in Main at (2, 2).\nAdd a line named Offer for Desk: \"Need access?\"\nAdd a choice \"Yes\" to Offer then set admitted true."
	var applied=Store.apply(w,English.plan(repair,w))
	check(applied.has("world"),str(applied.get("error","")))
	if not applied.has("world"):return
	check(not inspect(applied.world).total and inspect(w).total==3,"Alternative provider repairs draft without mutating base.")
	var player=State.new()
	player.reset(applied.world)
	check(not player.interact("gate").is_empty(),"Gate starts locked.")
	check(player.interact("desk")=="" and player.choose(0)=="" and player.interact("gate")=="" and player.talk_to("lux")=="","Verify repair on actual runtime.")

func _optimism():
	var w=example()
	w.simulation={"factions":true}
	w.factions={"north":{"name":"North"},"south":{"name":"South"}}
	w.diplomacy={"pacts":{"coast":{"a":"north","b":"south","conflict":1,"alliance":4}}}
	w.actors.guide.mind={"bond":{"flag":"trusted","minimum":10}}
	w.props.door.requires={"flags":{"trusted":true,"coast_allied":true},"rep":{"south":100},"skills":{"repair":5}}
	var r=inspect(w)
	check(r.implicit_flags==5 and not r.total,"Derived resident and diplomacy outputs are treated as possible.")
	check(r.optimistic_thresholds==2,"Numerical thresholds are explicitly counted.")
	var player=State.new()
	player.reset(w)
	check(not player.interact("door").is_empty(),"A clean static review does not guarantee a playable path.")
	w=example()
	w.props.door.requires.flags.ready=true
	w.goals={"show":{"name":"Show","steps":[{"on":"talk","target":"guide","label":"Talk"}],"timer":{"seconds":2,"failure":{"flags":{"ready":true}}}}}
	r=inspect(w)
	check(not r.total,"Timer failure can provide a flag.")
	w.goals.show.timer.start="door"
	check(has(inspect(w),"gate","props.door","circular dependency"),"Timer start cannot hide a self-lock.")

func _cap():
	var w=example()
	w.props.door.requires={}
	var facts={}
	for i in 120:
		facts["fact"+str(i)]={"subject":"actors.guide","field":"role","value":"Artist","source":"actors.guide.name","stamp":"0".repeat(64),"branch":"shared","from_day":0,"to_day":1,"exception":"","uses":[]}
	w.lore={"facts":facts}
	var r=inspect(w,3)
	check(r.lore_capped and r.total==100 and r.truncated,"Report the lore ceiling even with a smaller display limit.")

func _chain():
	var w=Store.blank()
	for n in range(240,0,-1):
		var z="reed"+str(n)
		var prior="main" if n==1 else "reed"+str(n-1)
		var test="signal"+str(n)
		w.zones[z]={"name":"Reed "+str(n)}
		w.actors[z]={"name":"Artist","zone":prior,"pos":[2,2],"dialogue":z}
		w.dialogue[z]={"text":"Sound?","choices":[{"label":"Play","effects":{"flags":{test:true}}},{"label":"Wait"}]}
		w.props[z]={"name":"Portal","zone":prior,"kind":"portal","pos":[0,0],"to":z,"requires":{"flags":{test:true}}}
	var r=inspect(w)
	check(not r.total and r.reachable_zones==241 and r.reachable_choices==480,"240 reversed links with 480 choices")
	w.props.reed120.requires.flags={"signal121":true}
	r=inspect(w,3)
	check(r.truncated and r.total==242 and r.unreachable_zones==121 and r.reachable_dialogue==120,"Full totals with bounded output")
	check(has(r,"gate","props.reed120","signal121") and has(r,"gate","props.reed120","circular"),"Root cause first")
	check(r==Audit.review(w,3),"Reproducible diagnosis")

func _real(path:String):
	var loaded=Store.read_world(path)
	if not loaded.has("world"):
		check(false,str(loaded.get("error")))
		return
	var w=loaded.world
	var start=Time.get_ticks_msec()
	var good=inspect(w)
	print("Baseline ",good.summary," in ",Time.get_ticks_msec()-start," ms")
	check(good.unreachable_zones==0 and good.reachable_choices>=480,"Real chain reachable")
	var proposal=Store.apply(w,English.plan("Require played121 is true for props.onward120.",w))
	if not proposal.has("world"):
		check(false,str(proposal.get("error")))
		return
	start=Time.get_ticks_msec()
	var blocked=inspect(proposal.world,5)
	print("Blocked ",blocked.summary," in ",Time.get_ticks_msec()-start," ms · ",blocked.rows[0])
	check(blocked.unreachable_zones==122 and has(blocked,"gate","props.onward120","flags.played121"),"Real chain self-lock")

func _init():
	_gate()
	_branches()
	_resources()
	_lore()
	_chain()
	_copy_example()
	_optimism()
	_cap()
	for path in OS.get_cmdline_user_args():_real(path)
	print("Continuity audit · %d checks, %d failures"%[checks,failures])
	quit(int(failures>0))
