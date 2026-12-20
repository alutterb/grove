extends SceneTree
## Optional semantic observations. Never modifies the author's world.
const Model=preload("res://addons/grove/model.gd")
const Store=preload("res://addons/grove/workspace.gd")
const Maker=preload("res://addons/grove/component_model.gd")
const Runtime=preload("res://runtime/components.gd")
const Formula=preload("res://runtime/component_formula.gd")
const Samples={
	"counter":"Make a counter that starts at zero and adds two each time I use it.",
	"signal":"Turn on a flag called launch on the third use of this object. Leave it off for the first two uses and keep it on after the third.",
	"ocean":"Make this sphere pulse ocean blue. Leave red and green at zero. The blue channel should oscillate between zero and one using sine."
}
const FOCUS={"table":"props","id":"orb"}
class Recorder:
	extends "res://addons/grove/model.gd"
	var attempts=[]
	func _ask(profile:Dictionary,override_id:String,query:String)->Dictionary:
		var reply=await super._ask(profile,override_id,query)
		attempts.append({"query_sha256":query.sha256_text(),"raw":str(reply.get("raw","")).left(5000),"error":reply.get("error","")})
		return reply

func _init():run.call_deferred()
func run():
	var names=OS.get_cmdline_user_args()
	if names.is_empty():
		printerr("Supply local model names after --")
		quit(2)
		return
	var w=Store.blank()
	w.props.orb={"kind":"sphere","name":"Orb","pos":[0,0],"zone":"main"}
	var before=Store.encode(w)
	var m=Recorder.new()
	root.add_child(m)
	var out={"trials":[],"proposals":0,"matched":0,"requests":0,"scripts":{}}
	for path in ["docs/measurements/component_models.gd","addons/grove/component_model.gd","addons/grove/model.gd","runtime/components.gd","runtime/component_formula.gd","runtime/component_shader.gd","grove.agents.json"]:
		out.scripts[path]=FileAccess.get_sha256("res://"+path)
	for model in names:
		for task in Samples:
			m.attempts=[]
			var p=await Maker.request(m,Samples[task],w,FOCUS,model)
			var trial={"model":model,"task":task,"request":Samples[task],"attempts":m.attempts,"matched":false}
			var result=Store.apply(w,p)
			if result.has("error"):
				trial.error=result.error
			else:
				out.proposals+=1
				var ready=result.world
				var defn=ready.components[ready.bindings.orb.component]
				trial.definition=defn
				var readout=sample_shader(defn) if task=="ocean" else sample_actions(ready,task)
				trial.merge(readout,true)
				if trial.matched:out.matched+=1
			out.requests+=m.attempts.size()
			out.trials.append(trial)
			print("Component model · ",model," / ",task," · ",trial.get("error","matched "+str(trial.matched)))
	m.queue_free()
	await process_frame
	out.unchanged=Store.encode(w)==before
	print("COMPONENT_MODELS ",JSON.stringify(out))
	quit(0 if out.unchanged else 1)

func sample_actions(w:Dictionary,task:String)->Dictionary:
	var runtime=Runtime.new()
	var issue=runtime.setup(w)
	if issue:return {"error":issue}
	var player={"components":Runtime.initial(w),"pos":[0,0],"flags":{},"hp":100}
	var states=[]
	var flags=[]
	for i in 13:
		if i:
			issue=runtime.use(player,"orb")
			if issue:return {"error":issue}
		states.append(player.components.orb.values.duplicate())
		flags.append(player.flags.get("launch",false))
	var found=false
	if task=="counter":
		for name in states[0]:
			var exact=true
			for i in states.size():
				if states[i].get(name)!=2*i:exact=false
			if exact:found=true
	else:
		found=true
		for i in flags.size():
			if flags[i]!=(i>=3):found=false
	return {"states":states,"launch":flags,"matched":found}

func sample_shader(defn:Dictionary)->Dictionary:
	# Sample the shared scalar rules in GDScript independently of GPU timing.
	var keys=["u","v","x","y","z","time"]
	var env=[0.5,0.5,0.0,0.0,0.0,0.0]
	for group in ["state","params"]:
		for k in defn.get(group,{}):
			keys.append(k)
			env.append(float(defn[group][k]))
	var symbols={}
	for i in keys.size():symbols[keys[i]]="float(env[%d])"%i
	var outputs=[]
	for key in ["red","green","blue"]:
		var channel=defn.get("look",{}).get(key,"1.0")
		var result=Formula.compile_formula(channel,symbols)
		if result.has("error"):return result
		outputs.append(result.code)
	var program=GDScript.new()
	program.source_code="extends RefCounted\n"+Formula.helpers()+"\nstatic func rgb(env:Array)->Array:\n\treturn ["+",".join(outputs)+"]\n"
	if program.reload()!=OK:return {"error":"Cannot sample the shader formulas."}
	var lo=[1.0,1.0,1.0]
	var hi=[0.0,0.0,0.0]
	var exact=true
	for n in 129:
		env[5]=n*TAU/128.0
		var values=program.call("rgb",env)
		for j in 3:
			if not is_finite(values[j]):return {"error":"Non-finite shader sample."}
			var v=clampf(values[j],0,1)
			lo[j]=minf(lo[j],v)
			hi[j]=maxf(hi[j],v)
			if j==2 and absf(v-(sin(env[5])+1.0)*0.5)>0.001:exact=false
	return {"min_rgb":lo,"max_rgb":hi,"samples":129,"matched":exact and hi[0]<0.001 and hi[1]<0.001}
