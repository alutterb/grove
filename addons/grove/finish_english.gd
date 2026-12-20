@tool
extends RefCounted

const Finish = preload("res://runtime/finish.gd")
const HUES = {
	"jade":"#227466", "ivory":"#efe8ce", "cobalt":"#245aa4", "coral":"#e17c60",
	"indigo":"#495399", "walnut":"#72432f", "charcoal":"#373647", "terracotta":"#b65335",
	"sage":"#8baf8d", "honey":"#d9954a", "celadon":"#6fbaa6", "sand":"#dabc8b"
}
const QUALITIES = {
	"weathered":{"relief":1.25}, "aged":{"relief":1.4,"roughness":0.69},
	"oxidized":{"relief":1.1,"metallic":0.31}, "woven":{"relief":1.3}, "glazed":{"roughness":0.18},
	"polished":{"roughness":0.19,"relief":0.55}, "glossy":{"roughness":0.16},
	"satin":{"roughness":0.43}, "matte":{"roughness":0.88}, "rough":{"relief":1.5,"roughness":0.81},
	"brushed":{"roughness":0.39}, "smooth":{"relief":0.24}
}
const FIELDS = {
	"uv scale":"tiles", "uv repeat":"tiles", "tiles":"tiles", "tiling":"tiles",
	"uv rotation":"rotation", "rotation":"rotation", "relief":"relief",
	"roughness":"roughness", "metallic":"metallic", "metalness":"metallic",
	"tint":"tint", "mapping":"mapping", "resolution":"resolution", "seed":"seed"
}

static func _tint(c, name:String) -> String:
	if HUES.has(name): return HUES[name]
	return c._color(name)

static func _recipe(c, ref:Dictionary, description:String, condition:Dictionary):
	if ref.is_empty(): return
	var tokens = c._text(description).to_lower().trim_prefix("a ").trim_prefix("an ").trim_prefix("pbr ").split(" ",false)
	if tokens.is_empty():
		c._fail("Name a material, for example, weathered copper.")
		return
	var recipe = {"pattern":tokens[tokens.size()-1]}
	var old = c._get_record(ref).get("finish",{})
	if condition and old.has("when"): old=old.when.finish
	for k in ["mapping","rotation","tiles","resolution","seed"]:
		if old.has(k): recipe[k]=old[k]
	var quality = ""
	for i in tokens.size()-1:
		var token = tokens[i]
		if token in QUALITIES:
			if quality:
				c._fail("Choose one surface quality.")
				return
			quality=token
			recipe.merge(QUALITIES[token])
		else:
			if recipe.has("tint"):
				c._fail("Choose one finish tint.")
				return
			recipe.tint=_tint(c,token)
	_commit(c,ref,recipe,condition)

static func _commit(c,ref:Dictionary,recipe:Dictionary,condition:Dictionary):
	var existing = c._get_record(ref).get("finish",{})
	if condition:
		if not existing:
			c._fail("Choose a base finish before adding an alternate.")
			return
		var alternate = recipe
		recipe = existing.duplicate(true)
		recipe.when = condition.merged({"finish":alternate})
	elif existing.has("when"):
		recipe.when = existing.when.duplicate(true)
	var issue = Finish.validate(recipe)
	if issue: c._fail(issue)
	else: c._patch(ref,{"finish":recipe})

static func _change(c, name:String, field:String, raw:String, condition:Dictionary, relative:bool=false):
	var ref = c._find(["props"],name)
	if ref.is_empty(): return
	var spec:Dictionary = c._get_record(ref).get("finish",{}).duplicate(true)
	if spec.is_empty():
		c._fail("Choose a material first. Try Finish "+name+" with weathered copper.")
		return
	if condition:
		if not spec.has("when") or spec.when.flag!=condition.flag or spec.when.value!=condition.value:
			c._fail("Choose an alternate finish for this signal before editing it.")
			return
		spec=spec.when.finish
	var key = FIELDS[field.to_lower()]
	var text = raw.strip_edges().to_lower()
	if text in ["default","automatic"]:
		spec.erase(key)
	elif key=="tint":
		spec[key]=_tint(c,text)
	elif key=="mapping":
		spec[key]=text.replace("tri-planar","triplanar")
	else:
		if key=="rotation": text=text.trim_suffix(" degrees").trim_suffix("°")
		if key=="resolution": text=text.trim_suffix(" pixels").trim_suffix("px")
		if not c._match(c.NUMBER,text):
			c._fail("Choose a number for "+field+".")
			return
		var amount=text.to_float()
		if relative:
			if not is_finite(amount):
				c._fail("Choose a finite angle.")
				return
			amount=fmod(spec.get(key,0.0)+amount,360.0)
		spec[key]=amount
	_commit(c,ref,spec,condition)

static func parse(c, s:String) -> bool:
	var condition={}
	var trigger=c._match("when ("+c.ID+") is (true|false),? (.+)",s)
	if trigger:
		condition={"flag":trigger.get_string(1).to_lower(),"value":trigger.get_string(2).to_lower()=="true"}
		s=trigger.get_string(3)
	var m=c._match("(?:finish|resurface) (.+?) (?:with|in) (.+)",s)
	if m:
		_recipe(c,c._find(["props"],m.get_string(1)),m.get_string(2),condition)
		return true
	m=c._match("give (.+?) (?:an? )?((?:pbr )?(?:(?:"+"|".join(QUALITIES.keys())+") )?(?:(?:"+"|".join(HUES.keys()+c.COLORS.keys())+"|#[a-f0-9]{6}) )?(?:"+"|".join(Finish.PALETTE.keys())+")) finish",s)
	if m:
		# Preserve CP03 "Give it a [color] marble finish" as a texture edit.
		if c._match("(?:(?:"+"|".join(c.COLORS.keys())+"|#[a-f0-9]{6}) )?marble",m.get_string(2)): return false
		_recipe(c,c._find(["props"],m.get_string(1)),m.get_string(2),condition)
		return true
	m=c._match("(?:set|change) (?:the )?(?:pbr )?finish of (.+?) to (.+)",s)
	if m:
		_recipe(c,c._find(["props"],m.get_string(1)),m.get_string(2),condition)
		return true
	m=c._match("(?:clear|remove|reset) (.+?)['’]s (?:alternate|conditional) finish",s)
	if m and not condition:
		var ref=c._find(["props"],m.get_string(1))
		if not ref: return true
		var spec=c._get_record(ref).get("finish",{}).duplicate(true)
		if not spec.erase("when"):
			c._fail("This prop has no alternate finish.")
			return true
		c._patch(ref,{"finish":spec})
		return true
	m=c._match("(?:clear|remove|reset) (.+?)['’]s (?:pbr )?finish",s)
	if m and not condition:
		c._patch(c._find(["props"],m.get_string(1)),{"finish":null})
		return true
	m=c._match("(?:clear|remove|reset) (?:the |its )?(?:pbr )?finish(?: (?:of|from|on) (.+))?",s)
	if m and not condition:
		var ref=c._find(["props"],m.get_string(1) if m.get_string(1) else "it")
		if not ref: return true
		if not c._get_record(ref).has("finish"): return false
		c._patch(ref,{"finish":null})
		return true
	m=c._match("use (uv|tri-?planar) mapping (?:on|for) (.+)",s)
	if m:
		_change(c,m.get_string(2),"mapping",m.get_string(1),condition)
		return true
	m=c._match("rotate (?:(.+?)['’]s|its) uvs? by (.+)",s)
	if m:
		_change(c,m.get_string(1) if m.get_string(1) else "it","rotation",m.get_string(2),condition,true)
		return true
	var choices = "uv scale|uv repeat|uv rotation|tiles|tiling|roughness|metallic|metalness|relief|mapping|finish (?:"+"|".join(FIELDS.keys())+")"
	m=c._match("(?:set|change) (?:(.+?)['’]s|its) ("+choices+") to (.+)",s)
	if m:
		_change(c,m.get_string(1) if m.get_string(1) else "it",m.get_string(2).to_lower().trim_prefix("finish "),m.get_string(3),condition)
		return true
	m=c._match("(?:set|change) (?:the )?("+choices+") of (.+?) to (.+)",s)
	if m:
		_change(c,m.get_string(2),m.get_string(1).to_lower().trim_prefix("finish "),m.get_string(3),condition)
		return true
	return false
