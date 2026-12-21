extends SceneTree
## CP03 exercises go through the same offline planner, transaction and
## route review used by the editor. No external model or network needed.
const English = preload("res://addons/grove/english.gd")
const Store = preload("res://addons/grove/workspace.gd")
const Brief = preload("res://addons/grove/brief.gd")
const Modules = preload("res://runtime/modules.gd")
const Settings = preload("res://runtime/settings.gd")
const State = preload("res://runtime/state.gd")
const Simulation = preload("res://runtime/simulation.gd")
const BASE = """Disable combat, inventory, journal and progression
Enable simulation
Start the clock at 06:30
Set clock rate to 2 minutes per second
Update offscreen actors every 0.5 seconds
Enable navigation, daylight and streaming
Set clearance to 0.5 meters
Set cell size to 16 meters
Set active radius to 1 cell
Prefetch 2 rings
Load 6 models per frame
Set world extent to 128 meters
Add a zone named Loft
Start in Main at (0, 7)
Add a portal named Lift at (2, -8) to Loft at (0, 4)
Add a portal named Stairs in Loft at (0, 7) to Main at (2, -5)
Add an actor named Ada at (3, 0)
Set Ada's speed to 1.5 meters per second
At 18:30 send Ada to Loft at (3, 3) to rest
At 08:00 send Ada to Main at (-8, 6) to tend the garden
When alarm is true send Ada to Loft at (4, 2) to hide
Add a console named Bell at (0, 3)
Add a goal named Signal: use Bell
When Signal is complete set alarm true
Add a tree at (-115, -72)"""
const GROUPS = """Enable factions
Add a faction called Guild
Add a faction called Market
Add a faction called Port
Link reputation from Guild to Market by -50%
Share reputation from Guild to Port by +25%
Set Guild's drift to 3 per hour"""
var checks = 0
var errors = 0

func expect(ok:bool, reason:String):
	checks += 1
	if not ok:
		printerr("FAILED ", reason)
		errors += 1

func build(base:Dictionary, text:String, focus:Dictionary={}) -> Dictionary:
	var before = base.duplicate(true)
	var r = Store.apply(base, English.plan(text, base, focus))
	expect(before == base, "a proposal never mutates the original")
	expect(not r.has("error"), str(r.get("error","")) + " " + text.left(70))
	return r.get("world", {})

func reject(base:Dictionary, text:String):
	var before = base.duplicate(true)
	var result = Store.apply(base, English.plan(text, base))
	expect(result.has("error") and base==before, "should reject " + text)

func _initialize():
	var w = build(Store.blank(), BASE)
	if w:
		configure_world(w)
		edit_actor(w)
		edit_groups(w)
		review_brief(w)
		play_preview(w)
		invalid_inputs(w)
		run_guide()
	print("Living language checks %d, failures %d" % [checks, errors])
	quit(1 if errors else 0)

func configure_world(w:Dictionary):
	var cfg = w.simulation
	expect(not Modules.resolve(w).values().has(true), "fully independent from RPG modules")
	expect(cfg.start == 390 and cfg.rate == 2 and cfg.step == 0.5, "clock and coarse stepping")
	expect(cfg.daylight and cfg.navigation and cfg.clearance == 0.5, "navigation and light")
	expect(cfg.streaming == {"enabled":true,"size":16,"radius":1,"prefetch":2,"budget":6,"extent":128}, "streaming parameters")
	expect(w.props.tree.pos == [-115.0,-72.0], "new bounds affect existing grammar")
	var updated = build(w, """Set the active radius to 3 rings
Set prefetch radius to 4 cells
Set the streaming budget to 12 models per frame
Set zone extent to 145 m
Set the cell size to 24 metres
Set the clock to 10:45 PM
Freeze time
Turn off daylight, navigation and inventory""")
	if updated:
		var edited = updated.simulation
		expect(edited.streaming == {"enabled":true,"size":24,"radius":3,"prefetch":4,"budget":12,"extent":145}, "sparse edits keep neighboring settings")
		expect(not edited.daylight and not edited.navigation and edited.start == 1365 and edited.rate == 0, "mixed switches and paused clock")
		expect(edited.step == 0.5 and edited.clearance == 0.5, "preserves untouched numbers")
	var small = build(Store.blank(), """Enable streaming
Set world extent to 85 meters
Disable streaming
Set cell size to 20 meters""")
	if small:
		expect(Settings.extent(small) == 45 and small.simulation.streaming.extent == 85, "disabled streaming retains tuning")
		var enabled = build(small, "Enable streaming\nStart the player in main at (-85, 80)")
		if enabled: expect(enabled.spawn == [-85.0,80.0], "re-enable streaming with bounds")
	var cleared = build(w, "Remove tree\nDisable simulation")
	if cleared:
		expect(not cleared.has("simulation") and cleared.actors.ada.has("schedule"), "inactive settings retain per-actor data")
	for pair in [["midnight",0],["12 am",0],["12:15 pm",735],["noon",720],["7pm",1140],["23:59",1439]]:
		var result = build(Store.blank(), "Start the clock at " + pair[0])
		if result: expect(result.simulation.start==pair[1],"parse time " + pair[0])

func edit_actor(w:Dictionary):
	var a = w.actors.ada
	expect(a.zone=="main" and a.speed==1.5, "movement speed")
	expect(a.schedule.size()==2 and a.schedule[0]=={"at":480,"zone":"main","pos":[-8.0,6.0],"activity":"tend the garden"}, "daily sequence sorted by minute")
	expect(a.reaction=={"flag":"alarm","value":true,"zone":"loft","pos":[4.0,2.0],"activity":"hide"}, "flag override")
	var updated = build(w, """Schedule ADA at 8 am in MAIN at (-88.5, 6) to plant trees
At midnight, send her to (-5, 0) in MAIN to open the gate
At noon send actors.ada to (0, -2) to wait
When flag ALARM is false, send Ada to (-1.2, -5) in Loft to repair
Remove Ada’s schedule at 18:30
Set speed of Ada to 2 m/s""")
	if not updated: return
	var actor = updated.actors.ada
	expect(actor.speed==2.0 and actor.schedule.size()==3, "speed and isolated deletion")
	expect(actor.schedule[0].at==0 and actor.schedule[1].at==480 and actor.schedule[1].pos==[-88.5,6.0] and actor.schedule[2].zone=="main", "replace and insert by minute")
	expect(actor.reaction.value==false and actor.reaction.zone=="loft" and actor.reaction.flag=="alarm","replace reaction")
	var focus = {"table":"actors","id":"ada"}
	var selected = build(w, "Set her speed to 3 m/s\nRemove the selected actor's schedule at 8am\nClear her reaction\nDisable the day and night cycle",focus)
	if selected:
		expect(selected.actors.ada.speed==3 and selected.actors.ada.schedule.size()==1 and not selected.actors.ada.has("reaction") and not selected.simulation.daylight, "focused actor and daylight")
	var stripped = build(updated, """Make Ada patrol (2, 3) and (-5, 1)
Clear her patrol
Clear the schedule of the selected actor
Reset speed for her
Remove reaction from Ada
At 7pm send her to (3, 4) to rest
Remove schedule entry for her at 19:00""",focus)
	if stripped:
		expect(stripped.actors.ada.patrol==[] and not stripped.actors.ada.has("schedule") and not stripped.actors.ada.has("reaction") and not stripped.actors.ada.has("speed"), "remove optional fields without deleting an actor")
	var fresh = build(Store.blank(), "Add actor named Jo at (4, 3)\nAt 9 send Jo to (5, 5) to inspect")
	if fresh: expect(fresh.has("simulation") and fresh.actors.jo.schedule[0].at==540,"actor command opts into simulation")

func edit_groups(w:Dictionary):
	var social = build(w,GROUPS)
	if not social: return
	expect(social.factions.guild.links=={"market":-50, "port":25} and social.factions.guild.drift==3,"directed signed links and drift")
	expect(social.simulation.factions and social.simulation.streaming==w.simulation.streaming and social.modules==w.modules, "separate faction switch")
	var updated = build(social, """Disable factions
Remove the reputation link from Guild to Market
Share reputation from GUILD to port by -30%
Set reputation drift for Guild to -2 points per game hour""")
	if not updated: return
	expect(not updated.simulation.factions and updated.factions.guild.links=={"port":-30} and updated.factions.guild.drift==-2, "explicit disable and surgical replacement")
	var cleared = build(updated, "Clear Guild's drift\nClear link from Guild to Port")
	if cleared: expect(cleared.factions.guild=={"name":"Guild"}, "clear drift and last link")
	var solo = build(Store.blank(),"Add faction Sky\nSet Sky’s drift to -1 per hour")
	if solo: expect(solo.simulation.factions,"first drift opts into faction dynamics")
	for bad in ["Share reputation from Guild to Guild by 20%", "Share reputation from Guild to Lost by 15%", "Share reputation from Guild to Port by -101%", "Set Market's drift to 120 per hour"]:
		expect(Store.apply(social,English.plan(bad,social)).has("world"),"Keep "+bad)
	for bad in ["Clear link from Market to Port"]:
		reject(social,bad)

func review_brief(w:Dictionary):
	var combined = BASE.replace("\n",". ") + ". " + GROUPS.replace("\n",". ") + "."
	var r = Brief.compile(combined, Store.blank())
	expect(r.has("world"),"full Brief " + str(r.get("error","")))
	if not r.has("world"): return
	var direct = build(w,GROUPS)
	expect(r.world==direct,"English and Brief produce identical worlds")
	var edit = Brief.compile("Remove Ada's schedule at 08:00. Clear Ada's reaction. Remove link from Guild to Market.",r.world)
	expect(edit.has("world"),"Brief field removal " + str(edit.get("error","")))
	if edit.has("world"): expect(edit.world.actors.ada.schedule.size()==1 and not edit.world.actors.ada.has("reaction") and edit.world.factions.guild.links=={"port":25}, "Brief preserves neighboring fields")
	var isolated = Brief.compile("At 7:45 pm send her to (4, -3) in main to rest.",w,{"table":"actors","id":"ada"})
	expect(isolated.has("world") and isolated.world.actors.ada.schedule[2].at==1185,"single sentence in focused Brief")

func play_preview(w:Dictionary):
	var preview = build(w, GROUPS + """
Start the clock at 07:59
When Signal is complete set alarm true and give 4 rep with Guild""")
	if not preview: return
	var state = State.new()
	state.reset(preview)
	var sim = Simulation.new()
	sim.setup(state)
	var ada = state.data.sim.actors.ada
	expect(ada.activity=="rest", "last stop from yesterday applies before first daily stop")
	sim.tick(0.5, {"ada":true}, Vector2(0,7))
	expect(ada.activity=="tend the garden" and state.data.rep=={"guild":3,"market":-2,"port":1}, "hour boundary changes activity and propagates drift once")
	expect(state.interact("bell")=="", "the goal sets a flag and awards reputation")
	sim.tick(0.1, {"ada":true}, Vector2(0,7))
	expect(ada.activity=="hide" and state.data.rep=={"guild":7,"market":-4,"port":2}, "flag overrides schedule and reward uses one-hop links")
	for _frame in 100:
		sim.tick(0.1, {}, Vector2(0,7))
	expect(ada.zone=="loft" and Vector2(ada.pos[0],ada.pos[1]).distance_to(Vector2(4,2))<0.1,"inactive actor reaches the reaction target through a real portal")

func invalid_inputs(w:Dictionary):
	for bad in ["Set clock rate to -1", "Set clearance to 0.3 meters", "Set the cell size to 4 m", "Set active radius to 3", "Prefetch 7 rings", "Load 0 models per frame", "Update offscreen actors every 0.01 seconds", "Disable streaming", "Set world extent to 100", "Set Ada's speed to 0", "At 1 send Ada to Loft at (2, 130) to work", "At noon send Ada to Missing at (2,4) to work", "When alarm is true send Ada to Loft at (3, 4) to aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa", "Freeze time\nSet Ada's speed to 9 m/s", "Turn on daylight and arbitrary"]:
		expect(Store.apply(w,English.plan(bad,w)).has("world"),"Keep "+bad)
	for bad in ["Start the clock at 24:00", "Start the clock at 8:60", "Start the day at 0 pm", "At -3 send Ada to (0, 0) to run", "At 10 send Bell to (1, 2) to sit", "Remove Ada's schedule at noon"]:
		reject(w,bad)
	var too_many = PackedStringArray()
	for i in 25:
		too_many.append("At 00:%02d send Ada to (3, -2) to inspect" % i)
	expect(English.plan("\n".join(too_many),w).has("ops"),"Keep long schedule")

func run_guide():
	var blocks = FileAccess.get_file_as_string("res://docs/LIVING.md").split("```grove\n")
	expect(blocks.size()==4, "all three guide examples available")
	var current = Store.blank()
	for i in range(1,blocks.size()):
		var command = blocks[i].get_slice("```",0).strip_edges()
		var standard = build(current,command)
		var reviewed = Brief.compile(command,current)
		expect(reviewed.get("world")==standard, "guide example %d in Brief %s" % [i,reviewed.get("error","")])
		if not standard: return
		current = standard
