extends SceneTree
## Real editor authoring, progression, replay and save checks in isolation.
const State = preload("res://runtime/state.gd")
const Builds = preload("res://runtime/builds.gd")
const Migration = preload("res://runtime/migration.gd")
const Store = preload("res://addons/grove/workspace.gd")
const Explorer = preload("res://addons/grove/explorer.gd")
const English = preload("res://addons/grove/english.gd")
const Brief = preload("res://addons/grove/brief.gd")
const SOURCE = """Disable combat, inventory and journal. Enable progression.
Set the build budget to 4 points. Set each level to 50 XP.
Add a build named Guide with 2 speech and 2 repair.
Add a build named Warden with 3 combat and 1 repair.
At level 2 give Guide a perk named Insight for 1 speech.
At level 2 give Warden a perk named Shield for 2 armor.
Add a console named Lesson at (0,3). Add a goal named Study: use Lesson.
When Study is complete give 50 XP.
Add a gold lantern named Broadcast at (2,3). Require speech >= 4 for Broadcast.
Add a blue lantern named Backup at (-2,3). Require combat >= 4 for Backup.
Add a goal named Send: use Broadcast. Add a goal named Rescue: use Backup."""
var checks=0
var failures=0
var slot="user://builds-%s-%s.json"%[OS.get_process_id(),Time.get_ticks_usec()]

func expect(valid:bool,label:String):
	checks+=1
	if not valid:
		printerr("FAILED ",label)
		failures+=1

func _edit(w:Dictionary,text:String)->Dictionary:
	var plan=English.plan(text,w)
	if plan.has("error"):return plan
	return Store.apply(w,plan)

func _writing(w:Dictionary):
	var snapshot=w.duplicate(true)
	expect(Builds.ids(w)==["guide","warden"],"IDs sorted for stable menu")
	expect("Insight" in Builds.describe(w,"guide") and "+2 speech" in Builds.describe(w,"guide"),"description")
	var revisions=_edit(w,"""Set the build budget to 6 points
Allocate 1 combat, 2 speech and 3 repair to build Guide
At level 4, give Guide a perk named Insight for 3 damage
Remove perk Shield from Warden
Add a build named Test Pilot [ace] with no points
At level 1 give [ace] a perk named Shields for 1 armour
Remove build Warden""")
	expect("world" in revisions,str(revisions.get("error","revisions")))
	if "world" in revisions:
		var profiles=revisions.world.builds.profiles
		expect(profiles.guide.perks.size()==1 and profiles.guide.perks[0].stat=="damage" and profiles.guide.perks[0].level==4,"replace perk in place")
		expect(profiles.guide.skills=={"combat":1,"speech":2,"repair":3} and not profiles.has("warden"),"replace allocation and remove profile")
		expect(profiles.ace.skills=={} and profiles.ace.perks[0].stat=="armor","British spelling, custom ID")
		expect(not _edit(revisions.world,"Clear builds").world.has("builds"),"clear builds")
	expect(_edit(w,"Remove perk Shield from Warden").world.builds.profiles.warden.get("perks",[]).is_empty(),"remove perk")
	expect(_edit(w,"Reset builds\nAdd a build named Scout with 4 speech").world.builds.profiles.keys()==["scout"],"reset mid-request")
	for bad in ["Set each level to 0 XP", "Set the build budget to 31", "Set the build budget to 3", "Add a build named Muse with 3 speech and 3 repair", "At level 2 give Guide a perk named Twin for 0 combat", "At level 101 give Guide a perk named Twin for 1 armor"]:
		expect(_edit(w,bad).has("world"),bad)
	for bad in ["Add a build named Muse with 1 speech and 2 speech", "Add a build named Muse with -2 combat"]:
		expect(_edit(w,bad).has("world"),bad)
	for bad in ["Add a build named Guide with 1 repair", "Allocate 2 damage to build Guide", "At level 3 give Unknown a perk named Talk for 1 speech", "Remove perk Fast from Guide", "Remove build Ace"]:
		expect(_edit(w,bad).has("error"),bad)
	for invalid in [null,{},{"step":true},{"budget":3.5},{"profiles":[]},{"profiles":{"Bad":{"name":"Name","skills":{}}}},{"profiles":{"a":{"name":"Name","skills":{"speech":true}}}},{"profiles":{"a":{"name":"Name","skills":{},"perks":[{}]}}},{"unknown":1}]:
		var spec=w.builds.duplicate(true)
		if invalid==null or invalid=={}:spec=invalid if invalid!=null else {}
		else:spec.merge(invalid,true)
		expect(Store.verify(w.merged({"builds":spec},true)).has("world"),"Store build "+str(invalid))
	expect(Store.verify(w.merged({"builds":null},true)).has("world"),"Null build data")
	var original=w.builds.profiles.guide.duplicate(true)
	original.perks.append(original.perks.front())
	expect(Store.verify(w.merged({"builds":{"step":1,"budget":4,"profiles":{"x":original}}},true)).has("world"),"Repeated perk")
	expect(w==snapshot,"editing is immutable")

func _play(w:Dictionary):
	var a=State.new()
	a.reset(Store.blank())
	expect(a.level()==1 and a.skill("speech")==1 and not a.data.has("build") and not a.data.has("ammo"),"legacy state")
	expect(Builds.ids(a.world)==[] and Builds.summary(a)=="" and a.select_build("guide")!="","opt-in")
	a.reset(_edit(w,"Disable progression").world)
	expect(Builds.ids(a.world)==[] and a.select_build("guide")!="" and a.skill("combat")==1,"explicit off wins")
	a.reset(w)
	var before=a.data.duplicate(true)
	expect(a.select_build("bad")!="","reject unknown ID")
	for allocation in [{"speech":5},{"speech":2,"repair":3},{"damage":1},{"speech":-1},{"repair":true},{"repair":2.2},{"combat":INF}]:
		expect(a.select_build("guide",allocation)!="","reject custom assignment "+str(allocation))
	expect(before==a.data,"invalid selection preserves state")
	var custom={"speech":1,"combat":3}
	expect(a.select_build("guide",custom)=="","custom allocation")
	custom.combat=2
	expect(a.skill("combat")==4 and a.attack_damage()==16 and a.skill("speech")==2,"isolated custom damage")
	expect(a.select_build("warden")!="" and a.data.build.id=="guide","selection locks")
	expect(a.interact("backup")=="" and a.data.goals.rescue==1,"custom route")
	a.reset(w)
	expect(a.select_build("warden",{"combat":0})=="" and a.skill("combat")==1,"explicit zero override")
	a.reset(w)
	expect(a.select_build("guide")=="" and a.skill("speech")==3 and "Guide" in Builds.summary(a),"starting guide")
	expect(a.interact("broadcast")!="" and a.interact("backup")!="","neither threshold met")
	expect(a.interact("lesson")=="" and a.level()==2 and a.skill("speech")==4,"automatic unlock")
	expect("Insight" in Builds.summary(a) and a.interact("broadcast")=="" and a.data.goals.send==1,"perk opens role-specific gate")
	expect(a.interact("lesson")=="" and a.data.xp==50,"single reward")
	expect(a.apply_effects({"xp":50,"skills":{"repair":-5}})!="" and a.data.xp==50,"atomic failure")
	expect(a.apply_effects({"xp":99999,"skills":{"speech":1}})=="" and a.level()==100 and a.skill("speech")==5,"level cap and permanent gains")
	expect(a.apply_effects({"xp":-100049})=="" and a.level()==1 and a.skill("speech")==4,"derived bonuses respond to changing XP")
	var team=w.duplicate(true)
	team.modules.combat=true
	team.enemies.dummy={"name":"Dummy","zone":"main","pos":[0,0],"hp":80}
	team.builds.profiles.warden.perks.append({"name":"Strength","level":2,"stat":"damage","amount":3})
	a.reset(team)
	expect(a.select_build("warden")=="" and a.interact("lesson")=="" and a.attack_damage()==19 and a.armor_rating()==2,"Warden derived stats")
	a.hurt(7)
	expect(a.data.hp==95 and a.attack("dummy")=="" and a.data.enemy_hp.dummy==61,"armor and damage applied")
	expect(a.attack("dummy",7)=="" and a.data.enemy_hp.dummy==54,"already-resolved tactical hit")
	expect(a.attack("dummy",-2)!="" and a.data.enemy_hp.dummy==54,"bad override")

func _routes(w:Dictionary):
	var report=Explorer.explore(w)
	expect(report.paths.size()==3,"find all targets")
	for pair in [["goal.send","guide"],["goal.rescue","warden"]]:
		var route=report.actions[pair[0]]
		expect(route.front()=={"kind":"build","id":pair[1]},"witness includes build "+pair[1])
		var result=Explorer.replay(w,JSON.parse_string(JSON.stringify(route)))
		expect(result.error=="" and result.data.build.id==pair[1],"live replay")
		expect(Explorer.replay(w,route.slice(1)).error!="","replay requires a starting build")
		expect(Explorer.replay(w,route+[route[0]]).error!="","reject second build")
	var locked=w.duplicate(true)
	locked.props.broadcast.requires.skills.combat=4
	expect(not Explorer.explore(locked).paths.has("goal.send"),"one route cannot mix builds")
	# A partial level must not collapse when XP comes solely from dialogue.
	var story=w.duplicate(true)
	story.goals.erase("study")
	story.props.lesson.dialogue="lesson_start"
	story.dialogue.lesson_start={"speaker":"lesson","text":"One more practice?","choices":[{"label":"Train","effects":{"xp":25}}]}
	var chain=Explorer.explore(story)
	expect("goal.send" in chain.paths and chain.paths["goal.send"].size()==6,"two dialogue awards reach a perk gate")

func _saves(w:Dictionary):
	var a=State.new()
	var t=w.duplicate(true)
	t.spawn=[0.0,7.0]
	t.items.pulse={"name":"Pulse","kind":"weapon","weapon":{"type":"pulse","magazine":5,"reserve":18}}
	a.reset(t)
	a.select_build("guide",{"speech":3,"repair":1})
	a.apply_effects({"xp":125})
	a.data.ammo.pulse.loaded=2
	a.data.ammo.pulse.reserve=7
	var saved=a.data.duplicate(true)
	expect(a.save_game(slot)=="","save selection and ammo")
	a.reset(t)
	expect(a.load_game(slot)=="" and a.data==saved and a.skill("speech")==5 and a.level()==3 and a.data.ammo.pulse.loaded is int,"load and derive once")
	for key in ["bad","too many","bad ammo","extra","negative"]:
		var broken=saved.duplicate(true)
		match key:
			"bad":broken.build.id="missing"
			"too many":broken.build.points.speech=4
			"bad ammo":broken.ammo.pulse.loaded=6
			"extra":broken.ammo.pulse.other=0
			"negative":broken.ammo.pulse.reserve=-1
		a.data=broken
		expect(a.save_game(slot)!="","save rejects "+key)
	var change=t.duplicate(true)
	change.title="New direction"
	change.builds.profiles.guide.skills={"repair":4}
	change.builds.profiles.guide.perks[0].amount=3
	var upgraded=Migration.prepare(t,change)
	expect("world" in upgraded,"approve perk tuning")
	a.reset(upgraded.world)
	expect(a.load_game(slot)=="" and a.skill("speech")==7 and a.data.ammo==saved.ammo,"old points and ammo, current perk rules")
	for key in ["capacity","drop","budget","system"]:
		change=t.duplicate(true)
		match key:
			"capacity":change.items.pulse.weapon.reserve=50
			"drop":change.builds.profiles.erase("guide")
			"budget":change.builds.budget=3
			"system":change.erase("builds")
		expect("error" in Migration.prepare(t,change),"incompatible "+key)

func _initialize():
	var r=Brief.compile(SOURCE,Store.blank())
	expect(not r.has("error"),str(r.get("error","brief plan")))
	if "world" in r:
		_writing(r.world)
		_play(r.world)
		_routes(r.world)
		_saves(r.world)
	for suffix in ["",".bak",".tmp"]:
		if FileAccess.file_exists(slot+suffix):DirAccess.remove_absolute(slot+suffix)
	print("Player builds · %d checks, %d failures"%[checks,failures])
	quit(int(failures>0))
