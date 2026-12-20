@tool
extends RefCounted
## Dialogue presentation only. Never changes authored choices, indices or effects.
const VOICES = {"bright":"slt", "calm":"awb", "deep":"rms", "warm":"kal16", "clear":"kal"}
const TAG_PATTERN = "\\A[a-z]{2,3}(?:-[A-Z][a-z]{3})?(?:-(?:[A-Z]{2}|[0-9]{3}))?\\z"
const ID_PATTERN = "\\A[a-z][a-z0-9_]{0,47}\\z"

static func normalize(tag:String) -> String:
	var pieces = tag.strip_edges().replace("_","-").split("-")
	pieces[0]=pieces[0].to_lower()
	for i in range(1,pieces.size()):
		var part=pieces[i]
		pieces[i]=part[0].to_upper()+part.substr(1).to_lower() if part.length()==4 else part.to_upper()
	return "-".join(pieces)

static func _tag(value:Variant) -> bool:
	return value is String and value.length()<=12 and RegEx.create_from_string(TAG_PATTERN).search(value)!=null

static func _id(value:Variant) -> bool:
	return value is String and RegEx.create_from_string(ID_PATTERN).search(value)!=null

static func _text(value:Variant,limit:int) -> bool:
	return value is String and value.length()<=limit and not value.strip_edges().is_empty()

static func validate(value:Variant) -> String:
	if not value is Dictionary: return "Expected language and audio settings."
	for key in value:
		match key:
			"locale","source":
				if not _tag(value[key]): return "Use a locale code such as en, es-MX or zh-Hant-TW."
			"audio":
				if not value[key] in ["original","silent"]: return "Choose original or silent for dialogue audio."
			_: return "Unknown localization field "+str(key)+"."
	return ""

static func _translations(items:Variant, labels:Dictionary) -> String:
	if not items is Dictionary or not items.size() or items.size()>64:
		return "Supply translations for 1–64 locale codes."
	for tag in items:
		if not _tag(tag): return "Invalid locale code "+str(tag)+"."
		var fields=items[tag]
		if not fields is Dictionary or fields.is_empty(): return "Add text, a speaker name or a choice translation for "+tag+"."
		for key in fields:
			match key:
				"text","name":
					if not _text(fields[key],4000 if key=="text" else 100): return "Invalid translated "+key+" for "+tag+"."
				"choices":
					var choices=fields.choices
					if not choices is Dictionary or choices.is_empty(): return "Map original choice labels to translations."
					for original in choices:
						if labels.get(original,0)!=1: return "A translated choice must match exactly one original label. Check "+str(original)+"."
						if not _text(choices[original],300): return "Invalid translated choice for "+tag+"."
				_: return "Unknown translation field "+str(key)+"."
	return ""

static func validate_line(node:Dictionary) -> String:
	if not node.has("translations") and not node.has("variants"): return ""
	var labels={}
	if node.get("choices") is Array:
		for choice in node.choices:
			if choice is Dictionary and choice.get("label") is String:
				labels[choice.label]=int(labels.get(choice.label,0))+1
	if node.has("translations"):
		var issue=_translations(node.translations,labels)
		if issue: return issue
	if not node.has("variants"): return ""
	if not node.variants is Array or not node.variants.size() or node.variants.size()>32:
		return "Use 1–32 ordered conditional variants."
	var ids={}
	for variant in node.variants:
		if not variant is Dictionary or not _id(variant.get("id")): return "Each variant needs a valid ID."
		if ids.has(variant.id): return "Repeated variant ID "+variant.id+"."
		ids[variant.id]=true
		for k in variant:
			if k not in ["id","text","requires","speaker","profile","translations"]: return "Unknown variant field "+str(k)+"."
		if not _text(variant.get("text"),4000): return "Each variant needs nonempty text."
		if not variant.get("requires") is Dictionary or variant.requires.is_empty(): return "Supply conditions for "+variant.id+"."
		for group in variant.requires:
			var conditions=variant.requires[group]
			if group not in ["items","skills","rep","flags","quests"] or not conditions is Dictionary or conditions.is_empty():
				return "Supply nonempty conditions for "+variant.id+"."
		if variant.has("speaker") and not _id(variant.speaker): return "Use an actor ID for the variant speaker."
		if variant.has("profile"):
			if not variant.profile is String or not VOICES.has(variant.profile): return "Use a supported alternate voice profile."
			if not _id(variant.get("speaker",node.get("speaker"))): return "A voice override needs a speaker."
		if variant.has("translations"):
			var issue=_translations(variant.translations,labels)
			if issue: return variant.id+" · "+issue
	return ""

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
			if state.meets(node.variants[i].requires):
				return present(world,id,i,locale)
	return present(world,id,-1,locale)
