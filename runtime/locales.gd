@tool
extends RefCounted
## Dialogue presentation only. Never changes authored choices, indices or effects.
const VOICES = {"bright":"slt", "calm":"awb", "deep":"rms", "warm":"kal16", "clear":"kal"}

static func normalize(tag:String) -> String:
	var pieces = tag.strip_edges().replace("_","-").split("-")
	pieces[0]=pieces[0].to_lower()
	for i in range(1,pieces.size()):
		var part=pieces[i]
		pieces[i]=part[0].to_upper()+part.substr(1).to_lower() if part.length()==4 else part.to_upper()
	return "-".join(pieces)

static func current(world:Dictionary) -> String:
	var cfg=world.get("localization",{})
	return cfg.get("locale",cfg.get("source","en"))

static func available(world:Dictionary) -> Array:
	var tags={}
	tags[world.get("localization",{}).get("source","en")]=true
	tags[current(world)]=true
	for node in world.get("dialogue",{}).values():
		for tag in node.get("translations",{}): tags[tag]=true
		for variant in node.get("variants",[]):
			for tag in variant.get("translations",{}): tags[tag]=true
	var result=tags.keys()
	result.sort()
	return result

static func _bundle(node:Dictionary, tags:Array) -> Dictionary:
	var result={}
	var labels={}
	for tag in tags:
		var bundle=node.get("translations",{}).get(tag,{})
		result.merge(bundle,true)
		labels.merge(bundle.get("choices",{}),true)
	result.choices=labels
	return result

## For the baker and editor, index -1 means the base line. Voice always
## follows the actual selected source text, independent of subtitle locale.
static func present(world:Dictionary,id:String,index:int=-1,locale:String="") -> Dictionary:
	var node=world.get("dialogue",{}).get(id)
	if node==null or index < -1 or index>=node.get("variants",[]).size(): return {}
	var variant:Dictionary=node.variants[index] if index>=0 else {}
	var source=world.get("localization",{}).get("source","en")
	var tag=current(world) if locale.is_empty() else normalize(locale)
	var tags=[]
	while tag and tag!=source:
		tags.push_front(tag)
		tag=tag.rsplit("-",true,1)[0] if "-" in tag else ""
	var base=_bundle(node,tags)
	var text=_bundle(variant,tags) if index>=0 else base
	var branch:Dictionary=node.duplicate()
	if variant.has("speaker"): branch.speaker=variant.speaker
	if variant.has("profile"): branch.profile=variant.profile
	if variant.has("id"): branch.variant_id=variant.id
	branch.source_text=variant.get("text",node.text)
	branch.text=text.get("text",branch.source_text)
	if text.has("name"): branch.display_name=text.name
	elif base.has("name") and branch.get("speaker")==node.get("speaker"): branch.display_name=base.name
	var translated=base.choices.duplicate()
	translated.merge(text.choices,true)
	if translated:
		branch.choices=node.choices.duplicate()
		for i in branch.choices.size():
			var label=node.choices[i].label
			if translated.has(label):
				branch.choices[i]=node.choices[i].duplicate()
				branch.choices[i].label=translated[label]
	return branch

static func resolve(world:Dictionary,id:String,state=null,locale:String="") -> Dictionary:
	var node=world.get("dialogue",{}).get(id)
	if node==null: return {}
	if state!=null and node.has("variants"):
		for i in node.variants.size():
			if state.meets(node.variants[i].get("requires",{})):
				return present(world,id,i,locale)
	return present(world,id,-1,locale)
