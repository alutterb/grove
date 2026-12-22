@tool
extends RefCounted
## A read-only script for one explicit branch. No route search, file access,
## player state injection, timers or direct jumps to conversations.
const Graph=preload("res://addons/grove/graph.gd")
const Series=preload("res://addons/grove/series.gd")
const State=preload("res://runtime/state.gd")
const Locales=preload("res://runtime/locales.gd")
const HELP='Start with Rehearse a route. Then enter one step per line, such as Talk to Ada. Choose 1. Expect flag open is true.'
const TABLES={"value":"props","use":"props","locked":"props","unlocked":"props","talk":"actors","zone":"zones","dialogue":"dialogue","quest":"quests","goal":"goals","item":"items"}
const RULES={
	"use":"(?:use|interact with|inspect|collect) (.+)",
	"talk":"(?:talk|speak) to (.+)",
	"leave":"(?:leave|end|close) (?:the )?(?:conversation|dialogue)",
	"build":"(?:choose|select) build ([a-z][a-z0-9_]{0,47})",
	"choose":'choose (?:([1-9][0-9]?)|"([^"]+)")',
	"zone":"expect (?:zone|scene) (.+)",
	"locked":"expect locked (.+)",
	"unlocked":"expect unlocked (.+)",
	"value":r"expect component (.+?) ([a-z][a-z0-9_]{0,47}) (?:is|to be) (-?[0-9]+(?:\.[0-9]+)?)",
	"advance":r"advance components? (?:by )?([0-9]{1,4}) ticks?",
	"flag":r"expect flag (?:flags\.)?(.+?) (?:is|to be) (true|false|unset)",
	"goal":"expect goal (.+?) (?:is|to be) (complete|incomplete)",
	"quest":"expect quest (.+?) (?:is|to be) ([a-z][a-z0-9_]{0,47})",
	"item":"expect item (.+?) (?:is|to be) ([0-9]{1,10})",
	"dialogue":"expect dialogue (.+)",
	"variant":"expect variant ([a-z][a-z0-9_]{0,47})",
	"text":'expect text "(.+)"'
}
var sim=State.new()
var w:Dictionary
var names={}
var key=""
var detail=""
var sign=""

static func run(text:String,w:Dictionary,limit:int=100)->Dictionary:
	if limit<1 or limit>4096:return {"error":"Show between 1 and 4,096 rehearsal steps."}
	var prepared=Series.expand(text)
	if prepared.has("error"):return prepared
	var title=""
	var ticks=0
	var patterns={}
	for op in RULES:patterns[op]=RegEx.create_from_string("(?i)^(?:"+RULES[op]+")$")
	var steps=[]
	for raw in prepared.text.split("\n"):
		var line=raw.strip_edges().trim_suffix(".").strip_edges().replace("“",'"').replace("”",'"')
		if not line or line.begins_with("#") or line.begins_with("//"):continue
		if not title:
			if not line.to_lower().begins_with("rehearse "):return {"error":HELP}
			title=line.substr(9).strip_edges()
			if title.is_empty() or title.length()>100:return {"error":"Use a rehearsal name of 1 to 100 characters."}
			continue
		if steps.size()>=2048 or line.length()>8192:return {"error":"Use up to 2,048 steps of at most 8,192 characters each."}
		var action=""
		for op in patterns:
			var m=patterns[op].search(line)
			if m:
				if op=="advance":
					var count=m.get_string(1).to_int()
					ticks+=count
					if count<1 or ticks>4096:return {"error":"Use 1–4,096 component ticks in a rehearsal."}
				steps.append({"op":op,"args":m.strings,"line":line})
				action=op
				break
		if not action:return {"error":"Unknown step %d · %s. "%[steps.size()+1,line.left(100)]+HELP}
	if not steps:return {"error":HELP}
	var issues=Graph.errors(w)
	if issues:return {"error":"World validation · "+issues[0]}
	var play=Graph.Playable.world(w)
	var job=new()
	job.w=play
	job.sim.reset(play)
	return job._play(title,steps,limit)

func _play(title:String,steps:Array,limit:int)->Dictionary:
	var rows=[]
	var assertions=0
	var failure=""
	for s in steps:
		key="zones."+sim.data.zone
		detail=""
		var assertion=s.line.to_lower().begins_with("expect ")
		if assertion:assertions+=1
		failure=_step(s.op,s.args)
		var n=rows.size()+1
		var reason="%d · %s"%[n,s.line.left(320)]
		if failure:reason="Stopped · "+reason+" · "+failure.left(420)
		elif detail:reason+=" · "+detail.left(180)
		rows.append({"key":key,"depth":0,"via":"","step":n,"zone":sim.data.zone,"path":s.line,"reason":reason,"kind":"error" if failure else ("assertion" if assertion else "action")})
		if failure:break
	var total=rows.size()
	if total>limit:rows=rows.slice(total-limit)
	if failure:rows.push_front(rows.pop_back())
	var summary="Stopped at step %d · %s"%[total,failure.left(160)] if failure else "Passed · %d steps · %d expectations"%[total,assertions]
	summary+=" · Final scene "+sim.data.zone+". Logic only. Free movement within scenes, only explicit component ticks advance time."
	return {"kind":"rehearsal","title":"Rehearsal · "+title,"summary":summary,"rows":rows,"passed":failure=="","total":total,"truncated":total>limit,"steps":total,"zone":sim.data.zone,"planned":steps.size(),"assertions":assertions}

# Explicit paths have priority. A bare ID or label must match a single record.
func _resolve(table:String,label:String)->String:
	var target=label.strip_edges().trim_prefix('"').trim_suffix('"').strip_edges()
	var records=w.get(table,{})
	if target.to_lower().begins_with(table+"."):
		return Graph.match_id(records,target.substr(table.length()+1)).get("id","")
	return Graph.match_id(records,target,true).get("id","")

func _step(op:String,args:PackedStringArray)->String:
	var data=sim.data
	if op=="build":
		var hit=Graph.match_id(w.get("builds",{}).get("profiles",{}),args[1])
		return sim.select_build(hit.get("id",args[1].to_lower()))
	if State.Builds.enabled(w) and not data.build.id:return "Choose a starting build first."
	var id=""
	if TABLES.has(op):
		var table=TABLES[op]
		id=_resolve(table,args[1])
		if not id:return "Unknown or ambiguous %s reference. Use %s.id."%[table,table]
		key=table+"."+id
	if op in ["use","talk","locked","unlocked"] and data.talk:return "Leave the current conversation first."
	match op:
		"use","talk":
			var issue=sim.interact(id) if op=="use" else sim.talk_to(id)
			if issue:return issue
			sign=""
			if sim.data.talk:detail=Locales.resolve(w,sim.data.talk,sim).text
			elif op=="use" and w.props[id].get("text","") and w.props[id].kind not in ["pickup","portal"]:
				sign=id
				detail=w.props[id].text
			elif sim.data.zone!=data.zone:detail="Entered "+sim.data.zone
		"locked","unlocked":
			var object=w.props[id]
			if object.zone!=data.zone:return "That object is in a different scene."
			if data.taken.has(id):return "The item has already been collected."
			var reason=sim.explain(object.get("requires",{}))
			if op=="locked":
				if not reason:return "Requirements are met."
				detail=reason
			else:
				if reason:return "Still locked · "+reason
				# A consumed item or decoration is not an available interaction.
				var previous=sim.data
				var stopped=sim.script_error
				var failed=sim.scripts.failed.duplicate()
				var reports=sim.scripts.reports.duplicate(true)
				sim.data=previous.duplicate(true)
				var blocked=sim.interact(id)
				sim.data=previous
				sim.script_error=stopped
				sim.scripts.failed=failed
				sim.scripts.reports=reports
				sim.scripts.take_errors()
				if blocked:return blocked
				detail="Available"
		"choose","leave","dialogue","variant","text":
			if op=="text" and sign:
				key="props."+sign
				if w.props[sign].text!=args[1]:return "Read “"+w.props[sign].text.left(240)+"”."
				return ""
			if not data.talk:return "No active conversation."
			key="dialogue."+data.talk
			if op=="leave":return sim.begin("")
			if op=="dialogue":return "" if data.talk==id else "Current dialogue is "+data.talk+"."
			var line=Locales.resolve(w,data.talk,sim)
			if op=="variant":
				var active=line.get("variant_id","")
				var variants={}
				for v in w.dialogue[data.talk].get("variants",[]):
					if v.get("id","") is String and v.id: variants[v.id]=v
				var want=Graph.match_id(variants,args[1]).get("id",args[1])
				return "" if active==want else "Current variant is "+(active if active else "the base line")+"."
			if op=="text":return "" if line.text==args[1] else "Heard “"+line.text.left(240)+"”."
			var index=-1
			if args[1]:index=int(args[1])-1
			else:
				for i in line.choices.size():
					if line.choices[i].label==args[2]:
						if index>=0:return "Several choices match. Choose by number."
						index=i
			if index<0 or index>=line.choices.size():return "No matching choice."
			detail=line.choices[index].label
			return sim.choose(index)
		"zone":
			if data.zone!=id:return "Current scene is "+data.zone+"."
		"value":
			if not data.get("components",{}).has(id):return "No component on props."+id+"."
			var slot=data.components[id]
			var field=args[2].to_lower()
			var actual=slot.get(field) if field in ["time","speed","uses"] else slot.values.get(field)
			if actual==null:return "Missing component value "+field+"."
			detail="%s is %s."%[field,actual]
			if absf(float(actual)-args[3].to_float())>0.00001:return detail
		"advance":
			if data.talk:return "Leave the current conversation first."
			if not data.has("components"):return "No bound components to advance."
			for i in int(args[1]):
				var issue=sim.tick_components()
				if issue:return issue
			detail="Advanced %.2f seconds of component time."%(int(args[1])*State.COMPONENT_STEP)
		"flag":
			var hit=Graph.match_id(data.flags,args[1])
			if hit.has("ambiguous"):return "Several flags match “%s”. Use the exact ID."%args[1]
			id=hit.get("id",args[1])
			key="flags."+id
			var actual=str(data.flags[id]) if data.flags.has(id) else "unset"
			if actual!=args[2].to_lower():return "Flag "+id+" is "+actual+"."
		"goal":
			var complete=data.goals.get(id,0)>=w.goals[id].steps.size()
			if complete!=(args[2].to_lower()=="complete"):return "Goal is "+("complete." if complete else "incomplete.")
		"quest":
			var stage=data.quests.get(id,"none")
			var stages=w.quests[id].stages.duplicate()
			stages["none"]=""
			var want=Graph.match_id(stages,args[2])
			if want.has("ambiguous"):return "Several stages match “%s”. Use the exact stage ID."%args[2]
			if stage!=want.get("id",args[2].to_lower()):return "Current stage is "+stage+"."
		"item":
			var amount=data.inventory.get(id,0)
			if amount!=int(args[2]):return "Current quantity is %d."%amount
	return ""
