@tool
extends RefCounted
const Locales=preload("res://runtime/locales.gd")
const CODES={"english":"en","spanish":"es","french":"fr","german":"de","japanese":"ja","korean":"ko","italian":"it","portuguese":"pt","chinese":"zh","traditional chinese":"zh-Hant","simplified chinese":"zh-Hans","arabic":"ar"}

static func _code(raw:String) -> String:
	return Locales.normalize(CODES.get(raw.to_lower(),raw))

static func _find_variant(c,variants:Array,raw:String) -> int:
	var id=c._key(raw)
	for i in variants.size():
		if variants[i].id==id: return i
	c._fail("Unknown variant "+str(id)+". Add it before editing it.")
	return -1

static func _edit(c,ref:Dictionary,key:String,value:Variant):
	var line:Dictionary=c._get_record(ref).duplicate()
	if value==null: line.erase(key)
	else: line[key]=value
	var issue=Locales.validate_line(line)
	if issue: c._fail(issue)
	else: c._patch(ref,{key:value})

static func _translate(c,m:RegExMatch):
	var ref=c._find(["dialogue"],m.get_string(4))
	if not ref: return
	var node=c._get_record(ref)
	var variants=node.get("variants",[]).duplicate(true)
	var named=m.get_string(3)
	var i=-1
	if named:
		i=_find_variant(c,variants,named)
		if i<0: return
	var src=variants[i] if named else node
	var translations=src.get("translations",{}).duplicate(true)
	var tag=_code(m.get_string(5))
	var values=translations.get(tag,{})
	var text=c._text(m.get_string(6))
	if m.get_string(1):
		var labels=values.get("choices",{})
		labels[m.get_string(1)]=text
		values.choices=labels
	elif m.get_string(2):
		values.name=text
	else:
		values.text=text
	translations[tag]=values
	if named:
		variants[i].translations=translations
		_edit(c,ref,"variants",variants)
	else:
		_edit(c,ref,"translations",translations)

static func parse(c,s:String) -> bool:
	var m=c._match("(?:set|change) (?:the )?(dialogue language|subtitle language|source language|dialogue audio|locale) to (.+)",s)
	if m:
		var setting={"source language":"source","dialogue audio":"audio"}.get(m.get_string(1).to_lower(),"locale")
		var next=c.draft.get("localization",{}).duplicate()
		next[setting]=m.get_string(2).to_lower() if setting=="audio" else _code(m.get_string(2))
		var issue=Locales.validate(next)
		if issue: c._fail(issue)
		else: c._project({"localization":next})
		return true
	if c._match("reset (?:the )?locali[sz]ation",s):
		c._project({"localization":null})
		return true
	m=c._match('translate (?:choice "([^"]+)" of |(speaker) of )?(?:variant (.+?) of )?(.+?) (?:into|to) (.+?) as "(.+)"',s)
	if m:
		_translate(c,m)
		return true
	m=c._match('(?:add|create) (?:a )?(?:variant|alternate line) (.+?) (?:to|for) (.+?)(?: spoken by (.+?))? (?:when|if) (.+?)\\s*:\\s*"(.+)"',s)
	if m:
		var ref=c._find(["dialogue"],m.get_string(2))
		if not ref: return true
		var variants=c._get_record(ref).get("variants",[]).duplicate(true)
		var rule={"id":c._key(m.get_string(1)),"requires":c._clauses(m.get_string(4),false),"text":m.get_string(5)}
		if m.get_string(3): rule.speaker=c._id("actors",m.get_string(3))
		variants.append(rule)
		_edit(c,ref,"variants",variants)
		return true
	m=c._match("(?:clear|remove) (?:the )?translations (?:of|from) (?:variant (.+?) of )?(.+)",s)
	if m:
		var ref=c._find(["dialogue"],m.get_string(2))
		if not ref: return true
		if m.get_string(1):
			var variants=c._get_record(ref).get("variants",[]).duplicate(true)
			var i=_find_variant(c,variants,m.get_string(1))
			if i>=0:
				variants[i].erase("translations")
				_edit(c,ref,"variants",variants)
		else:
			_edit(c,ref,"translations",null)
		return true
	m=c._match('(?:remove|delete) variant (.+?) from (.+)',s)
	var action="remove"
	if not m:
		action="text"
		m=c._match('(?:set|change) variant (.+?) of (.+?) to "(.+)"',s)
	if not m:
		action="voice"
		m=c._match('give variant (.+?) of (.+?) (?:a |an )?([a-z]+) voice',s)
	if not m:
		action="reset"
		m=c._match('(?:reset|clear|remove) (?:the )?voice of variant (.+?) of (.+)',s)
	if m:
		var ref=c._find(["dialogue"],m.get_string(2))
		if not ref: return true
		var variants=c._get_record(ref).get("variants",[]).duplicate(true)
		var i=_find_variant(c,variants,m.get_string(1))
		if i<0: return true
		match action:
			"voice": variants[i].profile=m.get_string(3).to_lower()
			"text": variants[i].text=m.get_string(3)
			"reset": variants[i].erase("profile")
			"remove": variants.remove_at(i)
		_edit(c,ref,"variants",variants if variants else null)
		return true
	return false
