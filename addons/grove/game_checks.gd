@tool
extends RefCounted
## A saved test suite is plain text. It cannot edit the world or choose a file,
## command, model, script, or executable to run.
const Store=preload("res://addons/grove/workspace.gd")
const Graph=preload("res://addons/grove/graph.gd")
const Play=preload("res://addons/grove/plan_play.gd")
const LevelWalk=preload("res://addons/grove/level_walk.gd")
const Travel=preload("res://addons/grove/travel_check.gd")
const Landings=preload("res://runtime/landings.gd")
const MAX_BYTES=16384
const MAX_LINES=32
const MAX_PLAYS=4
const SPATIAL=["actors","props","enemies"]
const TABLES={"prop":"props","actor":"actors","enemy":"enemies","item":"items","zone":"zones","goal":"goals","quest":"quests","faction":"factions"}

static func _line(expr:String,s:String):
	return RegEx.create_from_string("(?i)^"+expr+"$").search(s)

static func _label(label:String)->String:
	var name=label.strip_edges()
	if name.begins_with('"') and name.ends_with('"') and name.length()>=2:
		name=name.substr(1,name.length()-2).strip_edges()
	if name.length()>100 or '"' in name:return ""
	return name

static func _parse_one(s:String)->Dictionary:
	var clean=s.trim_suffix(".").strip_edges()
	var travel=Travel.parse(clean)
	if travel:return travel
	if clean.to_lower()=="check the landings":return {"kind":"landings"}
	if clean.to_lower().begins_with("walk to "):return LevelWalk.parse(clean)
	if clean.to_lower()=="expect no continuity findings":
		return {"kind":"continuity"}
	var custom=_line(r"check component ([a-z][a-z0-9_]{0,47})",clean)
	if custom:return {"kind":"component","id":custom.get_string(1)}
	var impact=_line(r"expect a link from ([a-z0-9_.]+) to ([a-z0-9_.]+) within ([0-9]+) steps?",clean)
	if impact:
		var hops=impact.get_string(3).to_int()
		if hops<1 or hops>256:return {"error":"Choose 1 to 256 steps."}
		return {"kind":"link","source":impact.get_string(1),"target":impact.get_string(2),"depth":hops}
	if clean.to_lower() in ["check the world","validate the world"]:
		return {"kind":"world"}
	var m=_line("(?:complete|test|play through) (.+?) within ([0-9]{1,3}) seconds?",clean)
	if m:
		var target=_label(m.get_string(1))
		var seconds=int(m.get_string(2))
		if not target:return {"error":"Name a goal or quest stage."}
		if seconds<1 or seconds>120:return {"error":"Choose 1 to 120 seconds of play time."}
		return {"kind":"play","target":target,"limit":seconds}
	m=_line("keep (at most|at least|exactly) ([0-9]{1,7}) ([a-z]+)(?: in (.+))?",clean)
	if m:
		var word=m.get_string(3).to_lower()
		var table=TABLES.get(word,word)
		if table not in TABLES.values():return {"error":"Count props, actors, enemies, zones, items, goals, quests or factions."}
		var zone=_label(m.get_string(4))
		if m.get_string(4) and (not zone or table not in SPATIAL):
			return {"error":"Only props, actors and enemies can be counted in a named zone."}
		return {"kind":"count","table":table,"comparison":m.get_string(1).to_lower(),"limit":int(m.get_string(2)),"zone":zone}
	m=_line('expect (?:an? )?([a-z]+) (?:named|called) ("[^"]+"|.+?) in (.+)',clean)
	if m:
		var what=m.get_string(1).to_lower()
		if what=="lamp":what="lantern"
		if what not in ["prop","actor","enemy"] and what not in Graph.KINDS:
			return {"error":"Choose an actor, enemy, prop or supported prop kind such as lantern."}
		var target=_label(m.get_string(2))
		var zone=_label(m.get_string(3))
		if not target or not zone:return {"error":"Name one object and the zone where you expect it."}
		return {"kind":"presence","table":TABLES.get(what,"props"),"object_kind":what,"target":target,"zone":zone}
	return {"error":"Unknown check. Try “Check the world.” or “Complete Return Signal within 60 seconds.”"}

static func parse(text:String)->Dictionary:
	if text.to_utf8_buffer().size()>MAX_BYTES:return {"error":"Keep the whole suite within 16 KiB."}
	var seen={}
	var checks=[]
	var plays=0
	var number=0
	var block=[]
	var start=0
	for raw in text.replace("\r\n","\n").replace("\r","\n").split("\n"):
		number+=1
		var s=raw.strip_edges()
		if not s or s.begins_with("#"):continue
		var prefix="Line %d · "%number
		if checks.size()>=MAX_LINES:return {"error":prefix+"Keep at most 32 checks."}
		if s.length()>512:return {"error":prefix+"Keep each check within 512 characters."}
		var check={}
		var at=number
		if s.to_lower().begins_with("rehearse "):
			if block:return {"error":prefix+"End the preceding rehearsal first."}
			start=number
			block=[s]
			continue
		if block:
			if s.to_lower().trim_suffix(".")!="end rehearsal":
				block.append(s)
				continue
			if block.size()<2:return {"error":prefix+"Add at least one action or expectation."}
			at=start
			s=block[0]
			check={"kind":"rehearsal","script":"\n".join(block)}
			block=[]
		else:check=_parse_one(s)
		if check.has("error"):return {"error":prefix+check.error}
		var key=JSON.stringify(check).to_lower()
		if seen.has(key):return {"error":prefix+"Duplicates line %d. Keep only one copy."%seen[key]}
		seen[key]=at
		if check.kind in ["play","walk"]:
			plays+=1
			if plays>MAX_PLAYS:return {"error":prefix+"Keep at most four playthroughs."}
		check.line=at
		check.request=s
		checks.append(check)
	if block:return {"error":"Line %d · Finish with End rehearsal."%start}
	if checks.is_empty():return {"error":"Add at least one check. Try “Check the world.”"}
	return {"checks":checks}

static func _zone(w:Dictionary,label:String)->Dictionary:
	var typed=label.to_lower().begins_with("zones.")
	var hit=Graph.match_id(w.zones,label.substr(6) if typed else label,not typed)
	if hit.has("id"):return {"id":hit.id}
	if hit.has("ambiguous"):return {"error":"Several zones match “%s”. Use zones.%s."%[label,hit.ambiguous[0]]}
	return {"error":"No zone named “%s”. Check the name or use zones.id."%label}

static func _objective(w:Dictionary,label:String)->Dictionary:
	var raw=label.strip_edges()
	var parts=raw.split(".")
	var goals=w.get("goals",{})
	if parts.size()==2:
		if parts[0].to_lower()=="goal":
			var ghit=Graph.match_id(goals,parts[1])
			if ghit.has("id"):return {"id":"goal."+ghit.id}
			if ghit.has("ambiguous"):return {"error":"Several objectives match “%s”. Use goal.%s or another exact objective ID."%[label,ghit.ambiguous[0]]}
		else:
			var qhit=Graph.match_id(w.quests,parts[0])
			if qhit.has("id"):
				var shit=Graph.match_id(w.quests[qhit.id].stages,parts[1])
				if shit.has("id"):return {"id":qhit.id+"."+shit.id}
	var found=[]
	var ghit=Graph.match_id(goals,raw,true)
	if ghit.has("id"):found.append("goal."+ghit.id)
	elif ghit.has("ambiguous"):
		for id in ghit.ambiguous: found.append("goal."+id)
	var qhit=Graph.match_id(w.quests,raw,true)
	if qhit.has("id"):
		var q=w.quests[qhit.id]
		if q.end.size()!=1:return {"error":"Choose one stage of “%s”, for example %s.%s."%[label,qhit.id,q.stages.keys()[0]]}
		found.append(qhit.id+"."+q.end[0])
	elif qhit.has("ambiguous"):
		for id in qhit.ambiguous: found.append(id+"."+w.quests[id].end[0] if w.quests[id].end else id)
	if found.size()==1:return {"id":found[0]}
	if found.size()>1:return {"error":"Several objectives match “%s”. Use %s or another exact objective ID."%[label,found[0]]}
	return {"error":"No objective named “%s”. Use a goal name, goal.id or quest_id.stage_id."%label}

static func _objects(w:Dictionary,c:Dictionary,row:Dictionary)->String:
	var zone=""
	if c.zone:
		var match_zone=_zone(w,c.zone)
		if match_zone.has("error"):return match_zone.error
		zone=match_zone.id
	var table=w.get(c.table,{})
	var typed=c.kind=="presence" and c.target.to_lower().begins_with(c.table+".")
	var target_hit=Graph.match_id(table,c.target.substr(c.table.length()+1)) if typed else {}
	if typed and target_hit.has("ambiguous"):
		return "%d matches in %s. Use a record ID such as %s.%s."%[target_hit.ambiguous.size(),c.zone,c.table,target_hit.ambiguous[0]]
	var amount=0
	var found=""
	for id in table:
		var obj=table[id]
		if zone and obj.zone!=zone:continue
		if c.kind=="presence":
			if c.object_kind in Graph.KINDS and c.object_kind!=obj.kind:continue
			if typed:
				if id!=target_hit.get("id",""):continue
			elif c.target.to_lower()!=obj.name.to_lower():continue
			if not found:found=c.table+"."+id
		amount+=1
	row.actual=amount
	if c.kind=="presence":
		if amount==0:return "No %s named “%s” in %s."%[c.object_kind,c.target,c.zone]
		if amount>1:return "%d matches in %s. Use a record ID such as %s."%[amount,c.zone,found]
		row.record=found
		row.detail="Found %s in %s."%[found,c.zone]
		return ""
	row.limit=c.limit
	var noun=TABLES.find_key(c.table) if amount==1 else c.table
	row.detail="%d %s%s."%[amount,noun,(" in "+c.zone) if c.zone else ""]
	if (c.comparison=="at most" and amount>c.limit) or (c.comparison=="at least" and amount<c.limit) or (c.comparison=="exactly" and amount!=c.limit):
		return "Found %s Expected %s %d."%[row.detail,c.comparison,c.limit]
	return ""

static func _check(host:Node,w:Dictionary,c:Dictionary,row:Dictionary,cancel:Callable)->String:
	if c.kind=="landings":
		var findings=Landings.warnings(w)
		if findings:return findings[0]
		row.detail="Start and portal arrivals passed the floor and clearance check."
		return ""
	if c.kind=="walk":
		var resolved=LevelWalk.resolve(w,c.stops)
		if resolved.has("error"):return resolved.error
		var trip=await Play.run(host,w,"walk",c.limit,cancel,resolved.steps)
		row.limit=c.limit
		for key in ["objective","ticks","meters","events","signature","legs","input_changes"]:
			if trip.has(key):row[key]=trip[key]
		if not trip.passed:return trip.reason
		row.detail="%.2f of %d s · %.2f m across %d stops · %.2f m elevation"%[trip.ticks/60.0,c.limit,trip.meters,trip.legs,trip.events[-1].end.y]
		return ""
	if c.kind=="component":
		var hit=Graph.match_id(w.get("components",{}),c.id)
		if hit.has("ambiguous"):return "Several components match “%s”. Use the exact ID."%c.id
		if not hit.has("id"):return "Missing component "+c.id+"."
		var cid=hit.id
		var test=Graph.Components.test_component(w.components[cid])
		if not test.passed:return test.error
		if not test.checks:return "Add an expectation to "+cid+" first."
		row.detail="%s · %d component expectations passed"%[cid,test.checks]
		return ""
	if c.kind=="continuity":
		var report=preload("res://addons/grove/continuity.gd").query("Review continuity.",w)
		if report.has("error"):return report.error
		row.detail=report.summary
		if report.rows:return report.rows[0].key+" · "+report.rows[0].reason
		if report.truncated:return "Continuity review incomplete."
		return ""
	if c.kind=="link":
		var result=preload("res://addons/grove/impact.gd").trace(w,c.source,c.depth,4096)
		if result.has("error"):return result.error
		var found={}
		for match_row in result.rows: found[match_row.key]=match_row
		var thit=Graph.match_id(found,c.target)
		if thit.has("ambiguous"):return "Several linked records match “%s”. Use the exact ID."%c.target
		if thit.has("id"):
			var match_row=found[thit.id]
			row.detail="%s → %s · %d %s"%[result.key,thit.id,match_row.depth,"step" if match_row.depth==1 else "steps"]
			return ""
		if result.total>result.rows.size():return "More than 4,096 linked records. Narrow this check."
		return "No link found within %d steps from %s to %s."%[c.depth,result.key,c.target]
	if c.kind=="rehearsal":
		var route=preload("res://addons/grove/continuity.gd").query(c.script,w)
		if route.has("error"):return route.error
		row.detail=route.summary
		row.steps=route.steps
		row.zone=route.zone
		if not route.passed:return route.summary+(" · "+route.rows[0].reason if route.rows else "")
		return ""
	if c.kind=="world":
		row.detail="World validated · Zones %d · Props %d"%[w.zones.size(),w.props.size()]
		return ""
	if c.kind=="play":
		var objective=_objective(w,c.target)
		if objective.has("error"):return objective.error
		var trial=await Play.run(host,w,objective.id,c.limit,cancel)
		row.limit=c.limit
		for key in ["objective","ticks","meters","events","signature","legs","input_changes"]:
			if trial.has(key):row[key]=trial[key]
		if not trial.passed:return trial.reason
		row.detail="%.2f of %d s · %.2f m · %d interactions."%[trial.ticks/60.0,c.limit,trial.meters,trial.events.size()]
		return ""
	return _objects(w,c,row)

static func run(host:Node,world:Dictionary,text:String,cancel:Callable=Callable())->Dictionary:
	var suite=parse(text)
	var result={"passed":false,"results":[],"world_hash":""}
	if suite.has("error"):
		result.error=suite.error
		return result
	var errors=Graph.errors(world)
	if errors:
		result.error="Invalid world · "+errors[0]
		return result
	var source=world
	result.world_hash=Store.encode(source).sha256_text()
	world=Graph.Playable.world(world)
	var passed=true
	var travel
	for c in suite.checks:
		if cancel.is_valid() and cancel.call():
			result.error="Checks cancelled."
			return result
		var row={"line":c.line,"request":c.request,"kind":c.kind,"passed":false,"reason":"","detail":""}
		if c.kind=="travel":
			if travel==null:
				travel=Travel.new()
				travel.setup(world)
			row.reason=travel.verify(c,row)
		else:row.reason=await _check(host,world,c,row,cancel)
		row.passed=row.reason==""
		result.results.append(row)
		if not row.passed:passed=false
		if c.kind in ["play","walk"]:
			if not is_instance_valid(host) or not host.is_inside_tree() or (cancel.is_valid() and cancel.call()):
				result.error="Checks cancelled."
				return result
			if result.world_hash!=Store.encode(source).sha256_text():
				result.error="The world changed while testing. Run again."
				return result
	result.passed=passed
	return result
