@tool
extends RefCounted
## Both targets share the same scalar language. A formula is parsed as data.
## Only engine-owned bindings, canonical decimal literals and fixed templates
## can reach the generated source. Never take symbol bindings from world data.

const MAX_CHARS = 1024
const MAX_TOKENS = 192
const MAX_DEPTH = 32
const MAX_CODE = 16384
const PRECEDENCE = {"or":1, "||":1, "and":2, "&&":2, "==":3, "!=":3,
	"<":4, ">":4, "<=":4, ">=":4, "+":5, "-":5, "*":6, "/":6, "%":6}
const ARITY = {"min":2,"max":2,"abs":1,"sin":1,"cos":1,"floor":1,"ceil":1,"round":1,
	"clamp":3,"sqrt":1,"fract":1,"step":2,"smoothstep":3,"mix":3,"mod":2,"choose":3,
	"length2":2,"saturate":1,"pow":2,"sign":1}
const CONSTANTS = {"true":"1.0","false":"0.0","pi":"3.141592653589793","PI":"3.141592653589793",
	"tau":"6.283185307179586","TAU":"6.283185307179586"}

static func compile_formula(source:String, symbols:Dictionary, shader:bool=false)->Dictionary:
	if source.length()>MAX_CHARS:
		return {"error":"Use up to %d characters per formula."%MAX_CHARS}
	var parser=Parser.new()
	parser.text=source
	parser.symbols=symbols
	parser.shader=shader
	parser.advance()
	var code=parser.expression(1,0)
	if parser.issue:return {"error":parser.issue}
	if parser.token:return {"error":"Unexpected token at character %d."%(parser.start+1)}
	if code.length()>MAX_CODE:return {"error":"Formula produces too much code."}
	return {"code":code,"used":parser.used.keys()}

class Parser:
	var text:String
	var symbols:Dictionary
	var shader:bool
	var used={}
	var pos=0
	var start=0
	var count=0
	var issue=""
	var token=""
	var number=false

	func fail(reason:String)->String:
		if not issue:issue="Formula at character %d. %s"%[start+1,reason]
		token=""
		return ""

	func _digit(i:int)->bool:
		if i>=text.length():return false
		var c=text.unicode_at(i)
		return c>=48 and c<=57

	func _letter(i:int)->bool:
		if i>=text.length():return false
		var c=text.unicode_at(i)
		return (c>=65 and c<=90) or (c>=97 and c<=122) or c==95

	func advance()->void:
		token=""
		number=false
		if issue:return
		while pos<text.length() and text.unicode_at(pos) in [9,10,13,32]:
			pos+=1
		start=pos
		if pos==text.length():return
		count+=1
		if count>MAX_TOKENS:
			fail("Use fewer terms.")
			return
		if _letter(pos):
			pos+=1
			while _letter(pos) or _digit(pos):pos+=1
			token=text.substr(start,pos-start)
			return
		if _digit(pos) or (text[pos]=="." and _digit(pos+1)):
			number=true
			while _digit(pos):pos+=1
			if pos<text.length() and text[pos]==".":
				pos+=1
				while _digit(pos):pos+=1
			if pos<text.length() and text[pos] in ["e","E"]:
				pos+=1
				if pos<text.length() and text[pos] in ["+","-"]:pos+=1
				if not _digit(pos):
					fail("A decimal exponent needs digits.")
					return
				while _digit(pos):pos+=1
			if pos-start>36:
				fail("Number is too long.")
				return
			var raw=text.substr(start,pos-start)
			# Reject giant exponents before the engine's decimal parser.
			var exponent=raw.to_lower().get_slice("e",1).trim_prefix("-").trim_prefix("+").lstrip("0") if "e" in raw.to_lower() else ""
			if exponent.length()>2 or exponent.to_int()>48:
				fail("Number is outside the supported range.")
				return
			var value=raw.to_float()
			if not is_finite(value) or value>1.0e9 or (value>0.0 and value<1.0e-12):
				fail("Use zero or a magnitude from 1e-12 to 1e9.")
				return
			if value==0.0 and raw.to_lower().get_slice("e",0).replace("0","").replace(".",""):
				fail("Number is too small.")
				return
			token=String.num(value,16)
			if not token.contains("."):token+=".0"
			return
		var pair=text.substr(pos,2)
		if pair in ["<=",">=","==","!=","&&","||"]:
			token=pair
			pos+=2
		elif text[pos] in ["+","-","*","/","%","<",">","!","(",")",","]:
			token=text[pos]
			pos+=1
		else:
			fail("Expected an arithmetic operator, name or number.")

	func expression(min_level:int,depth:int)->String:
		if depth>MAX_DEPTH:return fail("Use fewer nested expressions.")
		var value=term(depth)
		while not issue and PRECEDENCE.get(token,0)>=min_level:
			var op=token
			advance()
			var rhs=expression(PRECEDENCE[op]+1,depth+1)
			if issue:return ""
			value=binary(op,value,rhs)
			if value.length()>MAX_CODE:return fail("Formula produces too much code.")
		return value

	func term(depth:int)->String:
		if not token:return fail("Expected a number, a variable or a parenthesized expression.")
		var word=token
		var literal=number
		var identifier=_letter(start)
		advance()
		if issue:return ""
		if literal:return word
		if word in ["not","!","-","+"]:
			var rhs=expression(7,depth+1)
			if word=="+":return rhs
			if word=="-":return "(-("+rhs+"))"
			return truth(rhs+" == 0.0")
		if word=="(":
			var inner=expression(1,depth+1)
			if token!=")":return fail("Close the parenthesis.")
			advance()
			return inner
		if not identifier or word in ["or","and"]:return fail("Expected a value.")
		if token=="(":
			if not ARITY.has(word):return fail("Unknown function "+word+".")
			var n:int=ARITY[word]
			var args=[]
			advance()
			for i in n:
				if i:
					if token!=",":return fail("%s expects %d arguments."%[word,n])
					advance()
				args.append(expression(1,depth+1))
				if issue:return ""
			if token!=")":return fail("Close %s after %d arguments."%[word,n])
			advance()
			return function_code(word,args)
		if symbols.has(word):
			var snippet=symbols[word]
			if not snippet is String or snippet.is_empty() or snippet.length()>256 or "\n" in snippet or "\r" in snippet:
				return fail("Invalid engine binding for "+word+".")
			used[word]=true
			return "gf_v(float(("+snippet+")))"
		if CONSTANTS.has(word):return CONSTANTS[word]
		return fail("Unknown value "+word+".")

	func truth(condition:String)->String:
		if shader:return "(("+condition+") ? 1.0 : 0.0)"
		return "(1.0 if ("+condition+") else 0.0)"

	func binary(op:String,a:String,b:String)->String:
		match op:
			"+","-","*":return "gf_v("+a+" "+op+" "+b+")"
			"/":return "gf_div("+a+", "+b+")"
			"%":return "gf_mod("+a+", "+b+")"
			"and","&&":return truth(a+" != 0.0"+(" && " if shader else " and ")+b+" != 0.0")
			"or","||":return truth(a+" != 0.0"+(" || " if shader else " or ")+b+" != 0.0")
			_:return truth(a+" "+op+" "+b)

	func function_code(word:String,args:Array)->String:
		# Only names from ARITY can reach this branch. Never substitute a
		# variable's spelling, source text or a string literal here.
		match word:
			"choose":
				if shader:return "(("+args[0]+" != 0.0) ? "+args[1]+" : "+args[2]+")"
				return "("+args[1]+" if "+args[0]+" != 0.0 else "+args[2]+")"
			"mix","mod","step","smoothstep","sign","round","length2","fract","pow","saturate","clamp":
				return "gf_"+word+"("+", ".join(args)+")"
			"sqrt":return "sqrt("+("max" if shader else "maxf")+"("+args[0]+", 0.0))"
			"min","max","abs","floor","ceil":return word+("" if shader else "f")+"("+", ".join(args)+")"
			_:return word+"("+", ".join(args)+")"

## Include once, above the generated functions. Division and modulo never
## evaluate the zero-denominator case, even when both operands are constants.
static func helpers(shader:bool=false)->String:
	if shader:return SHADER_HELPERS
	return SCRIPT_HELPERS

const SCRIPT_HELPERS="""
static func gf_v(a:float)->float:
	return 0.0 if is_nan(a) else clampf(a,-1.0e9,1.0e9)
static func gf_div(a:float,b:float)->float:
	return 0.0 if absf(b)<1.0e-8 else gf_v(a/b)
static func gf_mod(a:float,b:float)->float:
	return 0.0 if absf(b)<1.0e-8 else a-b*floorf(a/b)
static func gf_sign(a:float)->float:
	return signf(a)
static func gf_round(a:float)->float:
	return signf(a)*floorf(absf(a)+0.5)
static func gf_fract(a:float)->float:
	return a-floorf(a)
static func gf_mix(a:float,b:float,t:float)->float:
	return gf_v(a+(b-a)*t)
static func gf_saturate(a:float)->float:
	return clampf(a,0.0,1.0)
static func gf_clamp(a:float,b:float,c:float)->float:
	return clampf(a,minf(b,c),maxf(b,c))
static func gf_step(a:float,b:float)->float:
	return 1.0 if b>=a else 0.0
static func gf_smoothstep(a:float,b:float,x:float)->float:
	if absf(b-a)<1.0e-8:return gf_step(a,x)
	var t=gf_saturate((x-a)/(b-a))
	return t*t*(3.0-2.0*t)
static func gf_length2(a:float,b:float)->float:
	return gf_v(sqrt(a*a+b*b))
static func gf_pow(a:float,b:float)->float:
	if b==0.0:return 1.0
	if a==0.0 or (a<0.0 and b!=floorf(b)):return 0.0
	var y=gf_v(pow(absf(a),b))
	return -y if a<0.0 and gf_mod(b,2.0)!=0.0 else y

"""
const SHADER_HELPERS="""
float gf_v(float a){return (a!=a)?0.0:clamp(a,-1.0e9,1.0e9);}
float gf_div(float a,float b){if(abs(b)<1.0e-8){return 0.0;}return gf_v(a/b);}
float gf_mod(float a,float b){if(abs(b)<1.0e-8){return 0.0;}return a-b*floor(a/b);}
float gf_sign(float a){return sign(a);}
float gf_round(float a){return sign(a)*floor(abs(a)+0.5);}
float gf_fract(float a){return a-floor(a);}
float gf_mix(float a,float b,float t){return gf_v(a+(b-a)*t);}
float gf_saturate(float a){return clamp(a,0.0,1.0);}
float gf_clamp(float a,float b,float c){return clamp(a,min(b,c),max(b,c));}
float gf_step(float a,float b){return (b>=a)?1.0:0.0;}
float gf_smoothstep(float a,float b,float x){
	if(abs(b-a)<1.0e-8){return gf_step(a,x);}
	float t=gf_saturate((x-a)/(b-a));
	return t*t*(3.0-2.0*t);
}
float gf_length2(float a,float b){return gf_v(sqrt(a*a+b*b));}
float gf_pow(float a,float b){
	if(b==0.0){return 1.0;}
	if(a==0.0 || (a<0.0 && b!=floor(b))){return 0.0;}
	float y=gf_v(pow(abs(a),b));
	return (a<0.0 && gf_mod(b,2.0)!=0.0)?-y:y;
}
"""

