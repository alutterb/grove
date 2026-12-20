extends SceneTree
## Nine deterministic player-state traces, each backed by an English rehearsal.
## The camera is fixed for the stills. Movement is tested in component_walk.gd.
const English=preload("res://addons/grove/english.gd")
const Store=preload("res://addons/grove/workspace.gd")
const Game=preload("res://runtime/game.gd")
const Rehearse=preload("res://addons/grove/rehearsal.gd")
const State=preload("res://runtime/state.gd")
const Model=preload("res://addons/grove/component_model.gd")
const Impact=preload("res://addons/grove/impact.gd")
var report={"checks":0,"errors":[],"runs":[],"shapes":[]}
var output=""
var game
var image_count=0
func _init():
	start.call_deferred()

func expect(ok:bool,message:String)->bool:
	report.checks+=1
	if not ok:report.errors.append(message.left(190))
	return ok

func start():
	var args=OS.get_cmdline_user_args()
	if args.size()==1 and args[0].is_absolute_path():output=args[0]
	await trial()
	if game:game.free()
	for i in 6:await process_frame
	report.passed=report.errors.is_empty()
	report.images=image_count
	print("DIALS ",JSON.stringify(report))
	quit(int(not report.passed))

func snapshot(state):
	var d=state.data
	var row={"charge":snappedf(d.components.sun.values.charge,0.0001),"open":d.flags.get("aligned",false)}
	if not output:return row
	var f="sun%03d.webp"%image_count
	image_count+=1
	# The signal on the satellites updates at the next fixed step.
	var presentation=d.duplicate(true)
	if row.open:state.components.tick(presentation,0.05)
	state.components.sync_visuals(presentation,game.props)
	await process_frame
	await RenderingServer.frame_post_draw
	var image=root.get_texture().get_image()
	image.resize(576,360,Image.INTERPOLATE_LANCZOS)
	var path=output.path_join(f)
	expect(image.save_webp(path,true,0.87)==OK,"Render "+f)
	row.image=f
	row.sha256=FileAccess.get_sha256(path)
	return row

func trial():
	var blank=Store.blank()
	var project=Store.apply(blank,English.plan(FileAccess.get_file_as_string("res://examples/components/orrery.txt"),blank))
	if not expect(project.has("world"),project.get("error","Build")):return
	var source=project.world
	if output:
		var camera_world=source.duplicate(true)
		camera_world.spawn=[0,4.25]
		game=Game.new()
		root.add_child(game)
		game.boot(camera_world)
		game.set_physics_process(false)
		game.hud.visible=false
		for i in 8:await process_frame
		if not expect(game.props.has("sun"),"Camera sees sun"):return
	var focus={"table":"props","id":"sun"}
	var reply='{"use":{"charge":"min(1,charge+power*2)"}}'
	var rejected=Model.accept(reply,source,focus)
	expect(rejected.has("error") and "expected" in rejected.error,"Existing test checks a change in power.")
	report.rejected=rejected.get("error","")
	var route=Impact.trace(source,"components.orrery")
	for row in route.rows:
		if row.key=="props.daybreak":report.path=row.route
	expect(report.get("path",[])==["components.orrery","flags.aligned","props.daybreak"],"Dependency route")
	var original=Store.encode(source)
	for shared in [false,true]:
		focus.shared=shared
		var edit=Store.apply(source,Model.accept('{"look":{"roughness":"0.4"}}',source,focus))
		if not expect(edit.has("world"),edit.get("error","Proposal")):return
		var touched=[]
		for id in edit.world.bindings:
			if edit.world.components[edit.world.bindings[id].component]!=source.components[source.bindings[id].component]:
				touched.append(id)
		touched.sort()
		expect(touched==(["star","sun"] if shared else ["sun"]),"Selected or shared edit")
		report.shapes.append({"shared":shared,"changed":touched})
	# Check an actual authoring pitfall at an exact decimal boundary.
	# Never round flags globally. Repair just the rule that needs it.
	var boundary="Tune power on props.sun to 0.60."
	var remedy="On use of Orrery set flag_aligned = flag_aligned or round((charge + power) * 10000) >= 10000."
	var rehearsal="Rehearse the threshold.\nUse Sun.\nAdvance components by 50 ticks.\nUse Sun.\nExpect unlocked Daybreak."
	var testworld=Store.apply(source,English.plan(boundary,source)).world
	var broken=Rehearse.run(rehearsal,testworld)
	var repair=Store.apply(testworld,English.plan(remedy,testworld))
	if not expect(repair.has("world"),repair.get("error","Decimal repair")):return
	var fixed=Rehearse.run(rehearsal,repair.world)
	expect(not broken.passed and fixed.passed,"Rounding the authored decimal comparison repairs the boundary case.")
	report.precision={"setup":boundary,"repair":remedy,"rehearsal":rehearsal,"before":broken.summary,"after":fixed.summary}
	for power in [0.27,0.42,0.62]:
		var word="Tune power on props.sun to %.2f."%power
		var change=Store.apply(source,English.plan(word,source))
		if not expect(change.has("world"),change.get("error","Tune")):return
		var w=change.world
		expect(w.components==source.components and w.bindings.star==source.bindings.star,"Unrelated instance")
		for wait in [0,20,50]:
			var state=State.new()
			state.reset(w)
			var rows=[await snapshot(state)]
			var steps=["Rehearse the sun.","Expect locked Daybreak."]
			var expected=0.0
			for i in 16:
				if i and wait:
					steps.append("Advance components by %d ticks."%wait)
					expected=maxf(0,expected-0.08*0.05*wait)
					for t in wait:
						if not expect(state.tick_components()=="","Decay step"):return
				expected=minf(1,expected+power)
				steps.append("Use Sun.")
				if not expect(state.interact("sun")=="","Use the sun"):return
				var sample=await snapshot(state)
				rows.append(sample)
				expect(absf(sample.charge-expected)<0.00001 and sample.open==(expected>=1),"Independent charge calculation")
				steps.append("Expect component Sun charge is %.4f."%sample.charge)
				if sample.open:break
				steps.append("Expect locked Daybreak.")
			steps.append_array(["Expect unlocked Daybreak.","Use Daybreak.","Expect zone Dawn."])
			var text="\n".join(steps)
			var check=Rehearse.run(text,w)
			expect(check.get("passed",false),check.get("error",check.get("summary","Rehearsal")))
			report.runs.append({"edit":word,"power":power,"ticks":wait,"samples":rows,"rehearsal":text,"steps":check.get("steps",0)})
	expect(original==Store.encode(source),"Original study remains unchanged")

