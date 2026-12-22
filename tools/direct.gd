extends SceneTree
## Batch interface for a local coding agent or terminal. Defaults to a dry run.
const Store = preload("res://addons/grove/workspace.gd")
const Graph = preload("res://addons/grove/graph.gd")
const English = preload("res://addons/grove/english.gd")
const Explorer = preload("res://addons/grove/explorer.gd")
const Brief = preload("res://addons/grove/brief.gd")
const Planner = preload("res://addons/grove/planner.gd")
const Migration = preload("res://runtime/migration.gd")
const Components=preload("res://runtime/components.gd")
const Specialist=preload("res://addons/grove/component_model.gd")
const Model = preload("res://addons/grove/model.gd")

func _init():
	call_deferred("start")

func finish(reply:Dictionary):
	print(JSON.stringify(reply,"  "))
	quit(1 if reply.has("error") or (reply.get("kind")=="rehearsal" and not reply.get("passed",false)) else 0)

func _model():
	var model = Model.new()
	root.add_child(model)
	model.correction.connect(func(messages): printerr("\n".join(messages)))
	var last_wait = [""]
	model.waiting.connect(func(msg,_secs):
		var head = msg.get_slice(" Next try in ",0)
		if msg and head != last_wait[0]:
			last_wait[0] = head
			printerr(msg)
		elif not msg:
			last_wait[0] = "")
	# A listener makes replies stream, so a dropped connection keeps its finished edits.
	model.text_delta.connect(func(_text): pass)
	return model

func start():
	var db = Store.new()
	var failure = db.open()
	if failure: return finish({"error":failure})
	var args = OS.get_cmdline_user_args()
	var i = 0
	var opts = {}
	while i<args.size():
		var k = args[i]
		if k not in ["--select","--input","--text","--role","--local","--apply","--search","--prompt","--ops","--mode","--keep-saves","--impact","--inspect-component"] or i+1>=args.size() or k in opts:
			return finish({"error":"Expected a unique option and value. See docs/AUTHORING.md."})
		opts[k] = args[i+1]
		i+=2
	var focus = {}
	if opts.has("--select"):
		var ref = opts["--select"].split(".")
		if ref.size()!=2 or ref[0] not in Graph.TABLES or not db.world.get(ref[0],{}).has(ref[1]):
			return finish({"error":"Use a table and record ID such as actors.mara."})
		focus = {"table":ref[0],"id":ref[1]}
	if opts.has("--inspect-component"):
		var id=opts["--inspect-component"].to_lower()
		if not db.world.get("components",{}).has(id):return finish({"error":"Select a component ID in this project."})
		var defn=db.world.components[id]
		var program=Components.compile_component(defn)
		if program.has("error"):return finish(program)
		return finish({"id":id,"definition":defn,"source":program.source,"shader":program.shader,"tests":Components.test_component(defn,program),"revision":db.revision})
	if opts.has("--search"):
		return finish({"revision":db.revision,"records":Graph.search(db.world,opts["--search"])})
	if not (opts.has("--text") or opts.has("--input") or opts.has("--ops") or opts.has("--prompt")):
		var result = {"title":db.world.title,"revision":db.revision,"warnings":Graph.warnings(db.world),"quests":Explorer.explore(db.world)}
		if focus:
			result["record"] = db.world[focus.table][focus.id]
			result["references"] = Graph.references(db.world,focus.table,focus.id)
		return finish(result)
	var text = opts.get("--text",opts.get("--prompt",""))
	if opts.has("--input"):
		var file = FileAccess.open(opts["--input"],FileAccess.READ)
		if not file or file.get_length()>131072: return finish({"error":"Expected a readable English file under 128 KiB."})
		text = file.get_as_text()
	var role = opts.get("--role","auto")
	if role!="auto" and role not in Model.roles(): return finish({"error":"Unknown role."})
	var plan = {}
	var summary = {}
	var review = {}
	var mode = opts.get("--mode","edit")
	if mode in ["component","shared-component"]:
		if role!="auto" or "--ops" in opts:return finish({"error":"Use the component profile without a role or patch list."})
		if mode=="shared-component":focus.shared=true
		if opts.has("--prompt"):
			var prepared=Specialist.prompt(text,db.world,focus)
			if not prepared.contains("\n"):return finish({"error":prepared})
			return finish({"prompt":prepared,"revision":db.revision})
		if opts.has("--local"):
			var generator=_model()
			plan=await Specialist.request(generator,text,db.world,focus,opts["--local"],review)
			generator.queue_free()
		else:
			plan=Specialist.accept(text,db.world,focus)
		if not plan.has("error"):
			var old=db.world.get("components",{})
			var catalog=plan.ops[0].value.components
			for id in catalog:
				if old.get(id)!=catalog[id]:
					var compiled=Components.compile_component(catalog[id])
					if compiled.has("error"):return finish(compiled)
					var prior=db.world.get("bindings",{}).get(focus.get("id",""),{}).get("component","")
					var proposal=catalog[id].duplicate(true)
					proposal.id=prior if prior else id
					summary.component={"id":id,"reply":proposal,"source":compiled.source,"shader":compiled.shader,"tests":Components.test_component(catalog[id],compiled)}
	elif mode not in ["edit","brief","team","plan"]: return finish({"error":"Choose edit, brief, team, plan, component or shared-component."})
	elif mode!="edit":
		if role!="auto" or "--ops" in opts or "--prompt" in opts or (mode=="brief" and "--local" in opts):
			return finish({"error":"Brief uses structured English. Team uses the configured local specialists. Omit role and JSON overrides."})
		var design
		if mode=="plan":
			if "--keep-saves" in opts:return finish({"error":"Playtests verify the exact draft. Prepare save migration separately."})
			var local=_model() if "--local" in opts else null
			design=await Planner.prepare(text,db.world,focus,local,opts.get("--local",""),Callable(),root)
			if local:local.queue_free()
		elif mode=="team":
			var team_model = _model()
			design = await Brief.team(text,db.world,focus,team_model,opts.get("--local",""))
			team_model.queue_free()
		else:
			design = Brief.compile(text,db.world,focus)
		if design.has("error"): return finish(design)
		if design.has("planning"):
			summary.planning=design.planning
			if design.planning.blocked:
				return finish({"error":design.planning.get("stopped","Playtest failed. Nothing applied."),"saved":false,"design":design.planning,"repairs":design.repairs})
		plan = design.plan
		for k in ["tasks","repairs","routes","visited"]: summary[k]=design[k]
	elif opts.has("--ops"):
		if role=="auto": return finish({"error":"Specify the intended --role when providing JSON."})
		plan = Store.parse(FileAccess.get_file_as_string(opts["--ops"]))
		if role=="structures" and not plan.has("error"):plan=Model.structure_plan(plan,db.world,focus)
	elif opts.has("--prompt"):
		var chosen = role
		if role=="auto":
			var named = Model.named_role(text)
			chosen = named.role
			text = named.text
			if chosen not in Model.roles(): return finish(Model._config(chosen))
		return finish({"role":chosen,"revision":db.revision,"prompt":Model.prompt(text,db.world,focus,chosen)})
	elif opts.has("--local"):
		var model = _model()
		plan = await model.request(text,db.world,focus,role,opts["--local"],review)
		model.queue_free()
		if plan.get("ops")==[]:
			return finish({"saved":false,"revision":db.revision,"changes":[],"warnings":review.notes,"plan":plan})
	else:
		var continuity=preload("res://addons/grove/continuity.gd").query(text,db.world,focus)
		if continuity:return finish(continuity)
		plan = preload("res://addons/grove/portable.gd").plan(text,db.world,focus)
		if not plan: plan = English.plan(text,db.world,focus)
	if "error" in plan: return finish({"error":str(plan.error)})
	if role!="auto" and not review.has("calls"):
		failure = Model.authorize(plan,role)
		if not failure: failure = Model.check_scope(plan,focus,db.world,role)
		if failure: return finish({"error":failure})
	var proposed = Store.apply(db.world,plan)
	if proposed.has("error"): return finish(proposed)
	var w = proposed.world
	if "--impact" in opts:
		var report=preload("res://addons/grove/continuity.gd").query(opts["--impact"],w,focus,db.world)
		if report.is_empty():return finish({"error":"Use Review pending impact. Or Review continuity."})
		if report.has("error"):return finish(report)
		summary.impact=report
	if "--keep-saves" in opts:
		var maps = {}
		if opts["--keep-saves"]!="yes":
			maps = Store.parse(FileAccess.get_file_as_string(opts["--keep-saves"]))
			if "error" in maps: return finish(maps)
		var migrated = Migration.prepare(db.world,w,maps)
		if "error" in migrated: return finish(migrated)
		w = migrated.world
	var proof=("\nplan\n"+text) if mode=="plan" else ""
	var token = (db.revision+"\n"+Store.encode(w)+proof).sha256_text()
	var report = {"saved":false,"preview":token,"revision":db.revision,"changes":Store.compare(db.world,w),
		"warnings":Graph.warnings(w),"quest_check":Explorer.explore(w).lines}
	if plan.has("room_warnings"):
		report.warnings.append_array(plan.room_warnings)
		plan.erase("room_warnings")
	if review.get("notes"):report.warnings.append_array(review.notes)
	if summary: report["design"]=summary
	if "--keep-saves" in opts: report["compatible_with"]=Migration.fingerprint(db.world)
	if "--apply" in opts:
		if opts["--apply"]!=token:
			return finish({"error":"Preview hash changed. Review the new candidate before applying."})
		failure = db.commit(w,db.revision)
		if failure: return finish({"error":failure})
		report.saved = true
		report.revision = db.revision
	report["plan"] = plan
	finish(report)
