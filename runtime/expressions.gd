@tool
extends RefCounted
## Expression direction is independent of subtitle language and the audio cache.
## Only the actor speaking the active version of a line receives its override.
const Locales=preload("res://runtime/locales.gd")
const MOODS=["neutral","happy","sad","angry","surprised","worried","curious"]

static func resolve(w:Dictionary,actor_id:String,line_id:String="",state=null)->Dictionary:
	var spec=w.get("actors",{}).get(actor_id,{}).get("expression",{})
	if line_id:
		var line=w.get("dialogue",{}).get(line_id,{})
		if line.has("expression"):
			var actual=Locales.resolve(w,line_id,state) if state!=null and line.has("variants") else line
			if actual.get("speaker")==actor_id:spec=line.expression
	# Return a fresh value so a temporary pose cannot mutate authored data.
	return {"mood":spec.get("mood","neutral"),"intensity":float(spec.get("intensity",1.0))}
