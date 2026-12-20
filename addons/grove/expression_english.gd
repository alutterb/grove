@tool
extends RefCounted
## Actor direction persists across lines. Direction on a line applies to its
## current speaker, including when a condition changes the speaker.
const Expressions=preload("res://runtime/expressions.gd")
const ALIASES={
	"calm":"neutral","relaxed":"neutral","straight":"neutral",
	"smile":"happy","smiling":"happy","joyful":"happy","cheerful":"happy","delighted":"happy","pleased":"happy",
	"frown":"sad","frowning":"sad","unhappy":"sad","sorrowful":"sad",
	"mad":"angry","furious":"angry","annoyed":"angry","scowl":"angry","scowling":"angry",
	"startled":"surprised","shocked":"surprised","amazed":"surprised",
	"nervous":"worried","concerned":"worried","anxious":"worried","uneasy":"worried",
	"inquisitive":"curious","puzzled":"curious","intrigued":"curious"
}
const OWNER="(?:(.+?)['’]s|its|her|his|their) "
const FACE="(?:facial )?expression"
const PREP="(?:of|on|for|from) "

static func _target(c,label:String)->Dictionary:
	if label.to_lower() in ["this line","the selected line","this dialogue","the selected dialogue"]:
		return c._find(["dialogue"],"it")
	if label.to_lower() in ["this actor","the selected actor","the selected npc"]:
		return c._find(["actors"],"it")
	return c._find(["actors","dialogue"],label if label else "it")

static func _direct(c,m:RegExMatch,amount_only:=false)->bool:
	var ref=_target(c,m.get_string(1))
	if ref.is_empty():return true
	var entry=c._get_record(ref)
	if amount_only and not entry.has("expression"):
		c._fail("Choose a facial expression first, such as Make Ada look curious.")
		return true
	var mood=m.get_string(2).to_lower() if not amount_only else ""
	var spec=entry.expression.duplicate() if amount_only else {"mood":ALIASES.get(mood,mood),"intensity":1.0}
	var index=2 if amount_only else 3
	if m.get_string(index):
		spec.intensity=float(m.get_string(index))
		if m.get_string(index+1):spec.intensity/=100.0
	var issue=Expressions.validate(spec)
	if issue:c._fail(issue)
	else:c._patch(ref,{"expression":spec})
	return true

static func parse(c,s:String)->bool:
	var lower=s.to_lower()
	if not ("expression" in lower or " look " in lower or " smile" in lower or " frown" in lower or " scowl" in lower):
		return false
	var amount="("+c.NUMBER+") ?(%|percent)?"
	var intensity="(?: (?:at|with) "+amount+"(?: intensity)?)?"
	var mood="([a-z]+)"
	var set_to="(?:set|change|adjust) "
	var m=c._match("(?:make|have|let) (.+?) look "+mood+intensity,s)
	if not m:m=c._match("(?:make|have|let) (.+?) (smile|frown|scowl)"+intensity,s)
	if not m:m=c._match("give (.+?) (?:an? )?"+mood+" "+FACE+intensity,s)
	if not m:m=c._match(set_to+OWNER+FACE+" to "+mood+intensity,s)
	if not m:m=c._match(set_to+"(?:the )?"+FACE+" "+PREP+"(.+?) to "+mood+intensity,s)
	if m:return _direct(c,m)
	var strength=FACE+" (?:intensity|strength|amount)"
	m=c._match(set_to+OWNER+strength+" to "+amount,s)
	if not m:m=c._match(set_to+"(?:the )?"+strength+" "+PREP+"(.+?) to "+amount,s)
	if m:return _direct(c,m,true)
	var clear="(?:remove|clear|reset) "
	m=c._match(clear+OWNER+FACE,s)
	if not m:m=c._match(clear+"(?:the )?"+FACE+" "+PREP+"(.+)",s)
	if m:
		c._patch(_target(c,m.get_string(1)),{"expression":null})
		return true
	return false
