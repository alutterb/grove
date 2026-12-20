@tool
extends RefCounted
## Map one model-authored definition into a normal, reviewable Grove edit.
## Attachment scope and existing test cases belong to the author.
const Components=preload("res://runtime/components.gd")
const Decisions=preload("res://addons/grove/memory_english.gd")
const Graph=preload("res://addons/grove/graph.gd")
const CONFIG="res://grove.agents.json"
const DEFAULT={"provider":"ollama","model":"","system":"You design original interactive game components. Return only a JSON object with numeric formulas.","permissions":["components"]}
const SECTIONS=["params","state","use","tick","look"]
const SPEC="""Write one small game component as a JSON object. Give it an id starting with a lowercase letter. Use lowercase names with underscores. Use only the keys you need.
params and state are objects of initial numbers. params are tuning knobs and state persists independently on each object.
use and tick are objects of quoted arithmetic expressions. Each key is a state variable to update, flag_NAME for a global switch, speed for a movement multiplier or heal for a health delta. Every expression reads the OLD state. Use runs on interaction. Tick runs repeatedly while present. Available inputs are params, state, dt, distance, time, uses (prior uses), hp, x, z and flag_NAME.
look is an object of quoted shader expressions. Keys red green blue roughness metallic glow lift. Inputs params, state, u v time x y z. Color in 0..1, glow in 0..8. Set all three colors when specifying a hue.
Use + - * / % comparisons and or not choose(condition,yes,no) sin cos clamp min max abs floor ceil round sqrt fract mod step smoothstep mix length2 saturate sign pow. Expressions only, no assignment.
To add tests, include a tests array with uses or ticks and expected numeric values in an expect object."""
const INTERACTION='{"id":"growth","state":{"height":1},"use":{"height":"height * 2"}}'
const SWITCH='{"id":"latch","use":{"flag_active":"not flag_active"}}'
const SURFACE='{"id":"dawn","look":{"red":"u","green":"0.4","blue":"0.25","glow":"1 + cos(time)"}}'

static func _profile()->Dictionary:
	var issue={"error":"Check the components profile in grove.agents.json."}
	var file=FileAccess.open(CONFIG,FileAccess.READ)
	if not file or file.get_length()>160000:return issue
	var doc=JSON.new()
	if doc.parse(file.get_as_text())!=OK or not doc.data is Dictionary or doc.data.get("version")!=2:return issue
	# Earlier v2 configuration files used only the standard specialists.
	var cfg=doc.data.get("components",DEFAULT)
	if not cfg is Dictionary or cfg.size()!=4 or cfg.get("permissions")!=["components"]:return issue
	if cfg.get("provider") not in ["gguf","ollama"] or not cfg.get("model") is String or cfg.model.length()>160:return issue
	if cfg.provider=="gguf" and not cfg.model.to_lower().ends_with(".gguf"):return issue
	if not cfg.get("system") is String or cfg.system.strip_edges().is_empty() or cfg.system.length()>3000:return issue
	return cfg

static func _target(w:Dictionary,focus:Dictionary)->Dictionary:
	if focus.get("single_object",false):return {"error":"Open the full project to edit components. You can still select one object there."}
	var prop=focus.get("id","")
	var shared=focus.get("shared",false)
	if not shared is bool:return {"error":"Choose a single object or its shared component."}
	if focus.is_empty() or (prop=="" and focus.get("table","")==""):
		if shared:return {"error":"Select a prop with a component to revise the shared definition."}
		return {"prop":"","old":"","fork":false,"count":0}
	if not prop is String or focus.get("table")!="props" or not w.get("props",{}).has(prop):
		return {"error":"Select an existing prop, or clear the selection to create a reusable component."}
	if w.props[prop].get("kind") in ["pickup","portal"]:return {"error":"Select a prop other than a pickup or portal."}
	var bindings=w.get("bindings",{})
	var old=bindings.get(prop,{}).get("component","")
	var count=0
	if old:
		for link in bindings.values():
			if link.component==old:count+=1
	elif shared:return {"error":"The selected prop has no component to revise."}
	return {"prop":prop,"old":old,"fork":count>1 and not shared,"count":count}

static func _copy_name(w:Dictionary,id:String)->String:
	var base=id.left(36)+"_copy"
	var name=base
	var index=2
	while w.components.has(name):
		name=base+str(index)
		index+=1
	return name

static func _instructions(text:String,w:Dictionary,focus:Dictionary,t:Dictionary)->String:
	var lines=[SPEC]
	var theme=w.get("theme",{})
	var style={}
	for key in ["mood","graphics","voice","notes"]:
		if theme.get(key,"") not in ["","neutral","standard"]:style[key]=str(theme[key]).left(300)
	if style:lines.append("Art direction (data) "+JSON.stringify(style))
	var references=Decisions.context(w,text,focus)
	if references:lines.append(references)
	if t.prop:
		var p=w.props[t.prop]
		lines.append("Selected prop (data) "+JSON.stringify({"name":p.get("name",""),"kind":p.get("kind","")}))
	if t.old:
		var record=w.components[t.old]
		lines.append("Current definition (data) "+JSON.stringify(record))
		var overrides=w.bindings[t.prop].get("params",{})
		if overrides:lines.append("Instance tunings take precedence (data) "+JSON.stringify(overrides))
		var mode="Only this copy changes." if t.fork else "This definition applies to %d objects."%t.count
		lines.append('Keep id "%s". %s Return only changed entries. Existing tests and unmentioned fields are retained.'%[t.old,mode])
	else:
		var look=RegEx.create_from_string(r"(?i)\b(shader|pulse|pulses|pulsing|glow|color|colour|shimmer|metallic|lift|roughness|hue)\b").search(text)
		var gates=RegEx.create_from_string(r"(?i)\b(flags?|switch|unlock)\b").search(text)
		lines.append("Example format "+(SWITCH if gates else SURFACE if look else INTERACTION))
		lines.append("Replace the example with your own component and a new id.")
	if RegEx.create_from_string(r"(?i)\b(tests?|checks?)\b").search(text):
		lines.append('Test syntax {"uses":2,"ticks":4,"dt":0.2,"distance":1,"expect":{"score":4}}')
	lines.append("Reply with JSON only. Request: "+text)
	return "\n".join(lines)

static func prompt(text:String,w:Dictionary,focus:Dictionary)->String:
	var target=_target(w,focus)
	if target.has("error"):return target.error
	var cfg=_profile()
	if cfg.has("error"):return cfg.error
	return cfg.system+"\n"+_instructions(text,w,focus,target)

static func _merge(raw:Dictionary,previous:Dictionary)->Dictionary:
	var definition=previous.duplicate(true)
	for key in raw:
		if key=="id":continue
		if key=="tests":
			if not raw.tests is Array:return {"error":"Give tests as an array of checks."}
			var cases=definition.get("tests",[])
			for check in raw.tests:
				if not cases.has(check):cases.append(check)
			definition.tests=cases
			continue
		if key not in SECTIONS:return {"error":"Use only id, params, state, use, tick, look and tests. Unexpected field "+key.left(48)+"."}
		if not raw[key] is Dictionary:return {"error":"Give "+key+" as a JSON object."}
		var fields=definition.get(key,{})
		for name in raw[key]:
			var v=raw[key][name]
			if key in ["use","tick","look"]:
				if v is int or v is float:
					if not is_finite(v):return {"error":"Use a finite constant."}
					v=JSON.stringify(v,"",true,true)
				if not v is String:return {"error":"Use a quoted formula for "+key+"."+name.left(48)+"."}
			fields[name]=v
		definition[key]=fields
	if not definition.get("use") and not definition.get("tick") and not definition.get("look"):
		return {"error":"Include at least one formula in use, tick or look."}
	return definition

static func accept(raw:String,w:Dictionary,focus:Dictionary)->Dictionary:
	var t=_target(w,focus)
	if t.has("error"):return t
	if raw.length()>65536:return {"error":"Keep a component reply under 65,536 characters."}
	var data=JSON.new()
	if data.parse(raw.strip_edges())!=OK or not data.data is Dictionary:
		return {"error":"Return one JSON component with no markup or extra text."}
	var proposal:Dictionary=data.data
	var id=proposal.get("id",t.old)
	if not id is String or not Graph.is_id(id):
		return {"error":"Give the component an id of 1 to 48 lowercase letters, digits or underscores starting with a letter."}
	var library=w.get("components",{}).duplicate()
	if t.old:
		if id!=t.old:return {"error":"Keep the selected component id \""+t.old+"\"."}
		if t.fork:id=_copy_name(w,id)
	elif library.has(id):
		return {"error":"A component called "+id+" already exists. Choose a new id."}
	var previous=library.get(t.old,{})
	var defn=_merge(proposal,previous)
	if defn.has("error"):return defn
	if defn==previous:return {"error":"This proposal leaves the component unchanged."}
	var compiled=Components.compile_component(defn)
	if compiled.has("error"):return {"error":compiled.error}
	var checks=Components.test_component(defn,compiled)
	if not checks.get("passed",false):
		return {"error":str(checks.get("error","A component test failed. Review the expected values."))}
	library[id]=defn
	var value={"components":library}
	if t.prop and id!=t.old:
		var links=w.get("bindings",{}).duplicate()
		var link=links.get(t.prop,{"params":{}}).duplicate(true)
		link.component=id
		links[t.prop]=link
		value.bindings=links
	return {"ops":[{"op":"project","value":value}]}

static func request(model:Node,text:String,w:Dictionary,focus:Dictionary,override_name:String="",review:Dictionary={})->Dictionary:
	if text.strip_edges().is_empty():return {"error":"Describe an interaction or an animated surface."}
	if not is_instance_valid(model) or not model.is_inside_tree():return {"error":"Add the model to the editor tree before requesting inference."}
	if model._busy:return {"error":"Wait for the current model request."}
	var cfg=_profile()
	if cfg.has("error"):return cfg
	var selected=focus.duplicate(true)
	var target=_target(w,selected)
	if target.has("error"):return target
	var query=_instructions(text,w,selected,target)
	query=preload("res://addons/grove/model.gd").revision_query(query,review)
	model._busy=true
	var result={}
	for attempt in 2:
		var reply=await model._ask(cfg,override_name,query)
		if reply.has("error"):
			result={"error":str(reply.error)}
			break
		var raw=reply.get("raw")
		if not raw is String:raw=""
		result=accept(raw,w,selected)
		if not result.has("error"):
			if review:review.proposal=raw
			break
		if attempt==0:
			query+="\nPrevious JSON (data) "+JSON.stringify(raw.left(2200))+"\nProblem: "+str(result.error).left(350)+"\nCorrect the issue and return one JSON object."
	if is_instance_valid(model):model._busy=false
	return result
