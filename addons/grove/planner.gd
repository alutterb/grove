@tool
extends RefCounted
## Build on a snapshot. Only the host may publish a reviewed result.
const Brief=preload("res://addons/grove/brief.gd")
const Store=preload("res://addons/grove/workspace.gd")
const Policy=preload("res://addons/grove/plan_policy.gd")
const Itinerary=preload("res://addons/grove/itinerary.gd")
const Local=preload("res://addons/grove/plan_model.gd")
const Play=preload("res://addons/grove/plan_play.gd")
const MAX_SENTENCES=64
const MAX_ATTEMPTS=256
const WORKERS=["writing","textures","acting","voices","modeling","rigging","lighting","animation","sculpting","surfaces","architecture","detail","terrain"]
var b=Brief.new()
var rules=Policy.new()
var steps=[]
var source_focus={}
var last_focus={}
var model
var model_id=""
var progress:Callable
var cancel:Callable
var attempts=0
var assisted=false
var live_calls=0

static func prepare(text:String,world:Dictionary,focus:Dictionary={},local=null,override_id:String="",notify:Callable=Callable(),host:Node=null,stop:Callable=Callable())->Dictionary:
	var session=new()
	session.model=local
	session.model_id=override_id
	session.progress=notify
	session.cancel=stop
	return await session._build(text,world,focus,host)

func _status(text:String):
	if progress.is_valid():progress.call(text)

func _cancelled()->bool:
	return cancel.is_valid() and cancel.call()

func _build(text:String,base:Dictionary,focus:Dictionary,host:Node)->Dictionary:
	if text.length()>16000 or not text.strip_edges():return {"error":"Describe an edit in 1 to 16,000 characters."}
	if not Store.verify(base).has("world"):return {"error":"Fix the current project before adding a plan."}
	var rows=[]
	var workers=[]
	var count=0
	for line in text.replace("“",'"').replace("”",'"').split("\n"):
		if line.count('"')%2!=0:return {"error":"Close each quoted line before continuing."}
	# A sentence ending inside a closing quote can be followed immediately by
	# another instruction. Keep inner punctuation in the authored line.
	var clean=""
	var quoted=false
	var normalized=text.replace("“",'"').replace("”",'"')
	for i in normalized.length():
		var ch=normalized[i]
		clean+=ch
		if ch!='"':continue
		quoted=not quoted
		if not quoted and i>0 and normalized[i-1] in [".","?","!"] and i+1<normalized.length() and normalized[i+1] in [" ","\t"]:
			var rest=normalized.substr(i+1).strip_edges()
			if rest and rest[0].to_upper()!=rest[0].to_lower() and rest[0].to_upper()==rest[0]:clean+="."
	for s in Brief._parts(clean):
		count+=1
		if count>MAX_SENTENCES or s.length()>8192:return {"error":"Split the plan into at most 64 sentences of 8,192 characters each."}
		var setting=rules.control(s,base,focus)
		if setting.has("error"):return _error(count,setting.error)
		if setting:continue
		var job={"number":count,"request":s}
		var call=Policy.match_line("for (.+?), ask (?:the )?([a-z]+)(?: specialist)? to (.+)",s)
		if not call:
			call=Policy.match_line("on (.+?), have (?:the )?([a-z]+)(?: specialist)? (.+)",s)
		if call:
			job.target=call.get_string(1)
			job.role=call.get_string(2).to_lower()
			job.prompt=call.get_string(3)
			if job.role not in WORKERS:return _error(count,"Select a record specialist such as writing, textures or acting.")
			if not model:return _error(count,"Choose Plan + local AI for specialist requests.")
			if workers.size()>=8:return _error(count,"Use up to eight local specialist tasks per request.")
			workers.append(job)
		else:rows.append(job)
	if not rows and not workers:return {"error":"Include an edit with your protections and tests. For an existing project use Check routes."}
	var snapshot=Store.encode(base).sha256_text()
	source_focus=focus.duplicate()
	last_focus=source_focus
	b._start(base,source_focus)
	if b.before.truncated:return {"error":"The existing project exceeded the route search budget. No changes prepared."}
	var failure=_schedule(rows)
	if failure:
		if not model or steps or workers or not failure.get("unresolved",false) or _cancelled():return failure
		var original=[]
		for row in rows:original.append(row.request)
		var prose=". ".join(original)+"."
		var translated=await Local.translate(prose,base.duplicate(true),source_focus.duplicate(),model,model_id,progress)
		if translated.has("error"):return {"error":str(failure.error)+"\nLocal planner · "+str(translated.error)}
		assisted=true
		var job={"number":rows[0].number,"request":prose}
		var result=_try(job,translated,true)
		if result:return _error(job.number,result.error)
	for worker in workers:
		if _cancelled():return {"error":"Plan cancelled. No edits saved."}
		var response=await _delegate(worker)
		if b.stopped and b.operations:break
		if response:return _error(worker.number,response.error)
	if _cancelled() and not b.stopped:return {"error":"Plan cancelled. No edits saved."}
	_status("Finding a route to each objective…")
	if not rules.allow_repairs:b.routes.clear()
	var before=b.draft
	var first=b.operations.size()
	var result=b._proposal(Brief.Explorer.explore(b.draft)) if assisted else b._finish()
	if result.has("error"):
		if not b.operations:result.error="\n".join([result.error]+rules.notes)
		return result
	var repair_diff=Store.compare(before,result.world)
	if repair_diff:
		var commands=[]
		for op in b.operations.slice(first):
			if op.op!="put" or op.table!="props" or op.value.kind!="portal":return {"error":"An unexpected repair was refused."}
			commands.append("Connect "+op.value.zone+" → "+op.value.to)
		steps.append({"number":count+1,"request":"Repair return travel","commands":commands,"roles":["level"],"depends":[],"diff":repair_diff})
	var changes=Store.compare(base,result.world)
	if changes.is_empty():return {"error":"\n".join(["The project already matches this plan."]+b.repairs+rules.notes)}
	Policy.dependencies(steps,result.world)
	var testing=rules.objectives(result.world,changes)
	if testing.has("error"):return testing
	var preserved=0
	for table in Policy.Graph.TABLES:
		for id in base.get(table,{}):
			if result.world[table].get(id)==base[table][id]:preserved+=1
	var order=[]
	for row in steps:order.append(row.number)
	var planning={"steps":steps,"order":order,"blocked":false,"trials":[],"preserved":preserved,
		"assisted":assisted,"specialist_calls":live_calls,"notes":rules.notes,"deadline":rules.deadline,
		"source_hash":snapshot,"world_hash":Store.encode(result.world).sha256_text()}
	if b.stopped:
		planning.blocked=true
		planning.stopped=b.stopped
		result.planning=planning
		return result
	if not testing.targets:
		planning.notes.append("No new objective to walk. Existing routes were checked by logic only. To rehearse one, add “Test <goal name>.”")
	var movable=""
	if rules.movable:
		var ref=Policy.resolve(rules.movable,result.world,{})
		if ref.has("error"):return ref
		if ref.table!="props" or ref.id in base.props or result.world.props[ref.id].kind=="portal":
			return {"error":"Only a new, named non-portal prop may move to repair a route."}
		movable=ref.id
	var outcome=await _walk(host,result.world,testing.targets)
	if outcome.has("error"):return outcome
	planning.trials=outcome.trials
	planning.blocked=outcome.blocked
	if movable and planning.blocked:
		var repaired=await _reposition(host,movable,result,planning,testing.targets)
		if repaired.has("error"):return repaired
	if Store.encode(base).sha256_text()!=snapshot:return {"error":"Project changed during planning. Preview again."}
	result.planning=planning
	return result

func _walk(host,world:Dictionary,targets:Dictionary)->Dictionary:
	var trials=[]
	var blocked=false
	var digest=Store.encode(world).sha256_text()
	for objective in targets:
		if _cancelled():return {"error":"Plan cancelled. No edits saved."}
		_status("Playing "+objective+"   ·   %d of %d"%[trials.size()+1,targets.size()])
		var trial=await Play.run(host,world,objective,targets[objective],cancel)
		if _cancelled():return {"error":"Plan cancelled. No edits saved."}
		trial["limit"]=targets[objective]
		if trial.get("passed",false) and (trial.get("world_hash")!=digest or trial.get("objective")!=objective):
			return {"error":"A playtest returned results for a different draft or objective."}
		if not trial.get("passed",false):blocked=true
		trials.append(trial)
	return {"trials":trials,"blocked":blocked}

func _reposition(host,id:String,result:Dictionary,planning:Dictionary,targets:Dictionary)->Dictionary:
	# Only a physical obstruction while approaching the named new prop is
	# eligible. Never relocate portals, bypass gates or increase a time limit.
	var prop=result.world.props[id]
	var origin
	for trial in planning.trials:
		if trial.passed or not trial.events:continue
		var last=trial.events[-1]
		if last.action.kind!="prop" or last.action.id!=id or last.start.zone!=prop.zone:continue
		if "physical route" in trial.reason or "obstructed" in trial.reason or "isolate visible" in trial.reason:
			origin=last.start
			break
	if not origin:return {}
	var count=0
	for offset in [[0,-2.6],[2.6,0],[-2.6,0],[0,2.6]]:
		var pos=[snappedf(origin.x+offset[0],0.01),snappedf(origin.z+offset[1],0.01)]
		if not Brief.Placement.usable(result.world,prop.zone,pos):continue
		var op={"op":"patch","table":"props","id":id,"value":{"pos":pos}}
		var issue=Brief.Model.authorize({"ops":[op]},"level")
		if issue:return {"error":issue}
		var proposal={"ops":result.plan.ops+[op]}
		var revised=Store.apply(b.source,proposal)
		if revised.has("error"):continue
		count+=1
		_status("Trying a reachable position for "+prop.name+"…")
		var rerun=await _walk(host,revised.world,targets)
		if rerun.has("error"):return rerun
		if not rerun.blocked:
			var changes=Store.compare(result.world,revised.world)
			if changes.size()!=1 or changes[0].record!="props."+id or changes[0].field!="pos":return {"error":"Unexpected repair scope."}
			var logic=Brief.Explorer.explore(revised.world)
			if logic.truncated or logic.paths!=result.routes:return {"error":"Relocation changed the logical routes."}
			for path in logic.actions.values():
				if Brief.Explorer.replay(revised.world,path).get("error",""):return {"error":"Repaired route did not replay."}
			var number=int(planning.order.max())+1
			var label="Moved "+prop.name+" from "+str(prop.pos)+" to "+str(pos)+" after a blocked approach. Replayed every requested route."
			result.repairs.append(label)
			result.tasks.append({"role":"level","task":label,"edits":1})
			planning.steps.append({"number":number,"request":label,"commands":["Move props."+id+" to ("+str(pos[0])+", "+str(pos[1])+")"],"roles":["level"],"diff":changes,"depends":[]})
			planning.order.append(number)
			planning.failed_trials=planning.trials
			planning.trials=rerun.trials
			planning.blocked=false
			planning.world_hash=Store.encode(revised.world).sha256_text()
			result.world=revised.world
			result.plan=proposal
			Policy.dependencies(planning.steps,revised.world)
			return {}
		if count>=2:break
	planning.notes.append("Could not verify a better position for "+prop.name+". Its original position was kept.")
	return {}

func _error(number:int,reason:String)->Dictionary:
	return {"error":"Sentence %d · %s"%[number,reason],"sentence":number}

# Failed attempts are isolated. Missing prerequisites can be created by
# later sentences. A failed pass with no progress terminates immediately.
func _schedule(requests:Array)->Dictionary:
	var todo=requests.duplicate()
	var waiting={}
	var last_refs={}
	while todo:
		var retry=[]
		var messages=[]
		for job in todo:
			if _cancelled():return {"error":"Plan cancelled. No edits saved."}
			attempts+=1
			if attempts>MAX_ATTEMPTS:return {"error":"Too many unresolved prerequisites. Split the plan."}
			var n=job.number
			if not last_refs.has(n):last_refs[n]=last_focus
			job.focus=last_refs[n]
			var expansion=Itinerary.expand(job.request,b.draft)
			var failure=expansion if expansion.has("error") else _try(job,expansion)
			if failure:
				if failure.get("fatal",false):return _error(n,failure.error)
				waiting[n]=str(failure.error)
				retry.append(job)
				messages.append("Sentence %d · %s"%[n,str(failure.error).left(320)])
			elif waiting.has(n):
				rules.notes.append("Revisited sentence %d after its prerequisites were available."%n)
		if retry.size()==todo.size():
			return {"error":"\n".join(messages.slice(0,4))+"\nNo partial edits were applied.","sentence":retry[0].number,"unresolved":true}
		todo=retry
	return {}

func _try(job:Dictionary,expanded:Dictionary,generated:=false)->Dictionary:
	var commands=expanded.get("commands",[job.request])
	if not commands or commands.size()>40:return {"error":"Expected one to forty commands.","fatal":true}
	var temp=Brief.new()
	temp.source=b.source
	temp.draft=b.draft
	temp.active=job.get("focus",source_focus)
	for s in commands:
		if not s is String or Brief._parts(s).size()!=1 or "\n" in s:return {"error":"Expected a single command.","fatal":true}
	var problem=temp._offline("\n".join(commands))
	if problem:return {"error":problem}
	var diff=Store.compare(b.draft,temp.draft)
	if not generated and '"' in job.request:
		for change in diff:
			if change.field=="text" and change.after is String and '"' in change.after:
				return {"error":"Separate the next instruction with a period after the quotation mark.","fatal":true}
	var denied=rules.check(diff,job.number,generated,b.source)
	if denied:return {"error":denied,"fatal":true}
	if temp.operations.size()+b.operations.size()>2048:return {"error":"Split this plan into smaller requests.","fatal":true}
	var roles=[]
	for task in temp.logbook:
		if not task.role in roles:roles.append(task.role)
		task.task=job.request.left(360)
	b.logbook.append_array(temp.logbook)
	b.operations.append_array(temp.operations)
	b.routes.append_array(temp.routes)
	b.draft=temp.draft
	rules.notes.append_array(expanded.get("notes",[]))
	if not diff:rules.notes.append("Sentence %d already matched the draft."%job.number)
	for op in temp.operations:
		if op.op in ["put","patch"] and op.table in ["actors","props","enemies"] and not (op.table=="props" and temp.draft.props[op.id].kind=="portal"):
			last_focus={"table":op.table,"id":op.id}
	steps.append({"number":job.number,"request":job.request,"commands":commands,"roles":roles,"diff":diff,"depends":[]})
	return {}

func _blocked_target(role:String,target:Dictionary,number:int)->String:
	if rules.allow_last: return ""
	var fields=[]
	for p in Brief.Model.CEILING.get(role,[]):
		if p==target.table: return ""
		for f in Brief.Model.FIELDS.get(p,{}).get(target.table,[]):
			if f not in fields: fields.append(f)
	if not fields: return ""
	var first=""
	for f in fields:
		var key=target.table+"."+target.id+"."+f
		if not rules.writes.has(key): return ""
		if not first: first=key
	return "Sentences %d and %d both change %s. Choose one change or say “If edits conflict, use the last one.”"%[rules.writes[first],number,first]

func _delegate(job:Dictionary)->Dictionary:
	var ref=Policy.resolve(job.target,b.draft,source_focus)
	if ref.has("error"):return ref
	var role=job.role
	var target=Brief.Model._target(b.draft,ref,role)
	if not target:return {"error":"Select a valid target for "+role+"."}
	if ref.table+"."+ref.id in rules.locked or target.table+"."+target.id in rules.locked:return {"error":"A protected record cannot be delegated."}
	if rules.additions_only and b.source.get(target.table,{}).has(target.id):return {"error":"The plan would change the protected record "+target.table+"."+target.id+"."}
	var conflict=_blocked_target(role,target,job.number)
	if conflict:return {"error":conflict}
	assisted=true
	_status("Asking "+role+" about "+job.target+"…")
	var policy=func(world):return rules.check(Store.compare(b.draft,world),job.number,false,b.source)
	var checked=await b._worker(model,model_id,job.prompt,ref,role,true,policy)
	if checked.has("error"):return checked
	live_calls+=checked.calls
	var diff=Store.compare(b.draft,checked.world)
	if not diff:rules.notes.append("Sentence %d made no changes."%job.number)
	b.operations.append_array(checked.accepted)
	b.draft=checked.world
	b._note(role,job.request,checked.accepted.size())
	steps.append({"number":job.number,"request":job.request,"commands":[job.prompt],"roles":[role],"diff":diff,"depends":[]})
	return {}
