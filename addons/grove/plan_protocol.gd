@tool
extends RefCounted
## Protocol for the OpenAI open-source client flow. No app secret, cookie or API key.
const Store=preload("res://addons/grove/workspace.gd")
const ISSUER="https://auth.openai.com"
const AUTHORIZE=ISSUER+"/api/accounts/authorize"
const TOKEN=ISSUER+"/api/accounts/oauth/token"
const REVOKE=ISSUER+"/api/accounts/oauth/revoke"
const JWKS=ISSUER+"/.well-known/jwks.json"
const RESOURCE="https://api.openai.com/v1"
const SCOPES="openid profile email offline_access resource.invoke chatgpt.tokens.use.direct"
const NEW_CLIENT="dynamic_agent_client"
const CALLBACK="/auth/callback"
const USAGE="https://chatgpt.com/settings/usage"

static func encode(b:PackedByteArray)->String:
	return Marshalls.raw_to_base64(b).replace("+","-").replace("/","_").trim_suffix("==").trim_suffix("=")

static func decode(s:String)->PackedByteArray:
	if s.length()%4==1 or not safe(s):return PackedByteArray()
	return Marshalls.base64_to_raw(s.replace("-","+").replace("_","/")+"=".repeat((4-s.length()%4)%4))

static func safe(s)->bool:
	if not s is String or not s:return false
	for i in s.length():
		var n=s.unicode_at(i)
		if not (n>=65 and n<=90 or n>=97 and n<=122 or n>=48 and n<=57 or n==45 or n==95):return false
	return true

static func parse(s:String)->Dictionary:
	var j=JSON.new()
	if j.parse(s)==OK and j.data is Dictionary:return j.data
	return {}

static func host_id()->String:
	var b=Crypto.new().generate_random_bytes(16)
	b[6]=(b[6]&15)|64
	b[8]=(b[8]&63)|128
	var h=b.hex_encode()
	return "urn:uuid:"+h.left(8)+"-"+h.substr(8,4)+"-"+h.substr(12,4)+"-"+h.substr(16,4)+"-"+h.right(12)

static func form(values:Dictionary)->String:
	var parts=[]
	for k in values:parts.append(str(k).uri_encode()+"="+str(values[k]).uri_encode())
	return "&".join(parts)

static func begin(port:int,host:String,client:String="",consent=false)->Dictionary:
	var crypto=Crypto.new()
	var state=encode(crypto.generate_random_bytes(32))
	var nonce=encode(crypto.generate_random_bytes(32))
	var verifier=encode(crypto.generate_random_bytes(64))
	var uri="http://127.0.0.1:%d"%port+CALLBACK
	var params={"response_type":"code","client_id":client if client else NEW_CLIENT,"ext_agent_host_id":host,"redirect_uri":uri,"scope":SCOPES,"resource":RESOURCE,"state":state,"nonce":nonce,"code_challenge_method":"S256","code_challenge":encode(verifier.sha256_buffer())}
	if not client:params.agent_name_hint="Grove Studio"
	elif consent:params.prompt="consent"
	return {"url":AUTHORIZE+"?"+form(params),"state":state,"nonce":nonce,"verifier":verifier,"client":client,"redirect":uri,"port":port}

static func callback(req:String,attempt:Dictionary)->Dictionary:
	var lines=req.split("\r\n")
	var line=lines[0].split(" ")
	if line.size()!=3 or line[0]!="GET" or not line[1].begins_with(CALLBACK+"?"):return {}
	var hosts=0
	for row in lines:
		if row.to_lower().begins_with("host:"):
			if row.substr(5).strip_edges()!="127.0.0.1:"+str(attempt.port):return {}
			hosts+=1
	if hosts!=1:return {}
	var fields={}
	for pair in line[1].substr(CALLBACK.length()+1).split("&"):
		var entry=pair.split("=",true,1)
		if entry.size()!=2:return {}
		var k=entry[0].uri_decode()
		if fields.has(k):return {}
		fields[k]=entry[1].uri_decode()
	if fields.get("state")!=attempt.state or fields.get("iss",ISSUER)!=ISSUER:return {}
	if fields.has("error"):return {"error":"Sign-in was declined or cancelled. Grove stayed offline."}
	var client=fields.get("client_id",attempt.client)
	if not safe(client) or client==NEW_CLIENT or client.length()>256 or (attempt.client and client!=attempt.client):
		return {"error":"The ChatGPT registration did not match. Please sign in again."}
	if not fields.get("code",""):return {"error":"The authorization code was missing."}
	return {"client_id":client,"code":fields.code,"code_verifier":attempt.verifier,"redirect_uri":attempt.redirect,"resource":RESOURCE,"grant_type":"authorization_code"}

# Translate public JWK integers to SubjectPublicKeyInfo. Godot Crypto performs
# standard RS256 signature verification with the issuer's public key.
static func _der(tag:int,data:PackedByteArray)->PackedByteArray:
	var n=data.size()
	var out=PackedByteArray([tag])
	if n<128:out.append(n)
	elif n<256:out.append_array(PackedByteArray([129,n]))
	else:out.append_array(PackedByteArray([130,n>>8,n&255]))
	out.append_array(data)
	return out

static func _integer(b:PackedByteArray)->PackedByteArray:
	if b[0]&128:b=PackedByteArray([0])+b
	return _der(2,b)

static func public_key(jwk:Dictionary):
	if jwk.get("kty")!="RSA" or jwk.get("use","sig")!="sig" or jwk.get("alg","RS256")!="RS256":return null
	if not safe(jwk.get("n")) or not safe(jwk.get("e")) or jwk.n.length()>1500 or jwk.e.length()>10:return null
	var n=decode(jwk.n)
	var e=decode(jwk.e)
	if n.size()<256 or n.size()>1024 or e.is_empty():return null
	var seq=_der(48,_integer(n)+_integer(e))
	var encoded=_der(48,"300d06092a864886f70d0101010500".hex_decode()+_der(3,PackedByteArray([0])+seq))
	var key=CryptoKey.new()
	var pem="-----BEGIN PUBLIC KEY-----\n"+Marshalls.raw_to_base64(encoded)+"\n-----END PUBLIC KEY-----\n"
	if key.load_from_string(pem,true)!=OK:return null
	return key

static func identity(jwt:String,keys:Dictionary,client:String,nonce:String,now:int)->String:
	var parts=jwt.split(".")
	if parts.size()!=3 or jwt.length()>64000 or not keys.get("keys") is Array:return ""
	var header=parse(decode(parts[0]).get_string_from_utf8())
	if header.get("alg")!="RS256" or not header.get("kid") is String or not header.kid or header.has("crit"):return ""
	var signature=decode(parts[2])
	if signature.is_empty():return ""
	var valid=false
	for key in keys.keys:
		if not key is Dictionary or header.kid!=key.get("kid"):continue
		var pub=public_key(key)
		if pub:valid=Crypto.new().verify(HashingContext.HASH_SHA256,(parts[0]+"."+parts[1]).sha256_buffer(),signature,pub)
		break
	if not valid:return ""
	var claims=parse(decode(parts[1]).get_string_from_utf8())
	if claims.get("iss")!=ISSUER or claims.get("nonce")!=nonce or not claims.get("sub") is String or not claims.sub:return ""
	var aud=claims.get("aud")
	if aud is Array:
		if not client in aud or (aud.size()>1 and claims.get("azp")!=client):return ""
	elif aud!=client:return ""
	if claims.get("azp",client)!=client:return ""
	for key in ["exp","iat","nbf"]:
		if key=="nbf" and not claims.has(key):continue
		if not typeof(claims.get(key)) in [TYPE_FLOAT,TYPE_INT] or not is_finite(claims[key]):return ""
	if claims.exp<=now or claims.iat>now+15 or claims.get("nbf",0)>now+15:return ""
	return claims.sub

static func has_grant(scope)->bool:
	if not scope is String:return false
	var scopes=scope.split(" ",false)
	return "chatgpt.tokens.use.direct" in scopes and "resource.invoke" in scopes

# Each model's default reasoning effort and the levels it accepts, from OpenAI's
# model pages (https://developers.openai.com/api/docs/models/<slug>) and, for
# gpt-6.3-astra's default, https://developers.openai.com/api/docs/guides/reasoning.
# The plan's model list carries no levels. Models whose pages do not give both
# the levels and the default get no effort choice.
const EFFORTS={
	"gpt-5.2":{"effort":"none","efforts":["none","low","medium","high","xhigh"]},
	"gpt-5.4":{"effort":"none","efforts":["none","low","medium","high","xhigh"]},
	"gpt-5.4-mini":{"effort":"none","efforts":["none","low","medium","high","xhigh"]},
	"gpt-5.4-pro":{"effort":"medium","efforts":["medium","high","xhigh"]},
	"gpt-5.5":{"effort":"medium","efforts":["none","low","medium","high","xhigh"]},
	"gpt-5.5-pro":{"effort":"high","efforts":["medium","high","xhigh"]},
	"gpt-5.6-luna":{"effort":"medium","efforts":["none","low","medium","high","xhigh","max"]},
	"gpt-5.6-sol":{"effort":"medium","efforts":["none","low","medium","high","xhigh","max"]},
	"gpt-5.6-terra":{"effort":"medium","efforts":["none","low","medium","high","xhigh","max"]},
	"gpt-6-luna":{"effort":"medium","efforts":["none","low","medium","high","xhigh","max"]},
	"gpt-6-sol":{"effort":"medium","efforts":["none","low","medium","high","xhigh","max"]},
	"gpt-6.1-sol":{"effort":"medium","efforts":["low","medium","high","xhigh","max"]},
	"gpt-6.1-terra":{"effort":"medium","efforts":["none","low","medium","high","xhigh","max"]},
	"gpt-6.3-astra":{"effort":"medium","efforts":["low","medium","high","xhigh","max"]},
}

static func models(doc:Dictionary)->Array:
	var out=[]
	if doc.get("models") is Array:
		for m in doc.models:
			if m is Dictionary and m.get("visibility")=="list" and m.get("slug") is String and m.slug and m.get("display_name") is String:
				var row={"slug":m.slug,"label":m.display_name}
				row.merge(EFFORTS.get(m.slug,{}))
				out.append(row)
	return out

# effort is the level picked in AI setup, sent as reasoning.effort.
# images follow OpenAI's Responses API Images and Vision guide:
# https://developers.openai.com/api/docs/guides/images-vision
static func request(model:String,instruction:String,prompt:String,effort:="",images:Array=[])->Dictionary:
	var content:Variant = prompt
	if not images.is_empty():
		var parts = [{"type":"input_text","text":prompt}]
		for img in images:
			if not img is Dictionary or not img.get("data") is String or img.data.is_empty(): continue
			var label = str(img.get("label","")).strip_edges()
			if label: parts.append({"type":"input_text","text":label})
			var mime = str(img.get("mime_type","image/jpeg"))
			parts.append({"type":"input_image","image_url":"data:%s;base64,%s"%[mime,img.data],"detail":"auto"})
		if parts.size()>1: content = parts
	var body={"model":model,"instructions":instruction,"input":[{"role":"user","content":content}],"store":false,"stream":true}
	if effort:
		body.reasoning={"effort":effort}
		if effort!="none":body.reasoning.summary="auto"
	return body

# Use the same SSE decoder for incremental reads and recorded responses.
static func completion(stream:String)->Dictionary:
	var reader=Completion.new()
	for line in stream.split("\n"):
		reader.line(line.trim_suffix("\r"))
	return reader.finish()

class Completion:
	var _data=PackedStringArray()
	var _parts=PackedStringArray()
	var _issue=""
	var _code=""
	var _refusal=false
	var _incomplete=false
	var _done=false
	var _ended=false
	var _rejected=false
	var _on_delta:Callable
	var _on_thinking:Callable
	var _saw_thinking=false
	var _commentary_id=""
	var _commentary_ids={}
	var _msg_order=[]
	var _msg_by_id={}
	var _completed_messages=[]
	var _last_tool_id=""

	func _init(on_delta:Callable=Callable(),on_thinking:Callable=Callable()):
		_on_delta=on_delta
		_on_thinking=on_thinking

	func line(value:String):
		if _rejected or _ended:return
		if value.begins_with("data:"):
			_data.append(value.substr(5).strip_edges())
		elif value.is_empty() and not _data.is_empty():
			var body="\n".join(_data)
			_data.clear()
			if body=="[DONE]":
				_ended=true
				return
			_rejected=not _event(body)

	func _event(body:String)->bool:
		var json=JSON.new()
		if json.parse(body)!=OK or not json.data is Dictionary:return false
		var data=json.data
		if not data.get("type") is String:return false
		var tool=""
		var item_id=data.get("item_id","")
		match data.type:
			"response.refusal.delta","response.refusal.done":
				_refusal=true
				_issue="ChatGPT declined the request."
				return false
			"error","response.failed","response.cancelled":
				_issue="ChatGPT stopped the reply."
				var response=data.get("response",data)
				if response is Dictionary:
					var detail=response.get("incomplete_details")
					if not detail is Dictionary:detail=response.get("error")
					if not detail is Dictionary:detail=response
					var code=detail.get("reason",detail.get("code"))
					if code is String and code.is_valid_identifier():
						_code=code.left(100)
						_issue+=" ("+_code+")"
				return false
			"response.reasoning_summary_part.added":
				if _done:return false
				if _saw_thinking and _on_thinking.is_valid():_on_thinking.call("\n")
			"response.output_item.added":
				var item=data.get("item")
				if not item is Dictionary or not item.get("type") is String:return false
				item_id=item.get("id","")
				# An interim message uses the same text events as the final answer.
				if item.type=="message":
					var phase:String=item.get("phase","") if item.get("phase") is String else ""
					if phase=="commentary":
						_commentary_id=item_id
						if item_id: _commentary_ids[item_id]=true
						if _saw_thinking and _on_thinking.is_valid():_on_thinking.call("\n")
					else:
						_commentary_id=""
					var rec={"id":item_id,"phase":phase,"parts":PackedStringArray()}
					_msg_order.append(rec)
					if item_id: _msg_by_id[item_id]=rec
				if item.type.ends_with("_call"):
					tool=item.get("name",item.type.trim_suffix("_call"))
			"response.web_search_call.in_progress","response.web_search_call.searching":tool="web_search"
			"response.file_search_call.in_progress","response.file_search_call.searching":tool="file_search"
			"response.code_interpreter_call.in_progress","response.code_interpreter_call.interpreting":tool="code_interpreter"
			"response.reasoning_summary_text.delta","response.reasoning_text.delta","response.output_text.delta":
				if _done or not data.get("delta") is String:return false
				if not data.delta:return true
				if data.type=="response.output_text.delta":
					var is_comm:bool=(not item_id.is_empty() and (_commentary_ids.has(item_id) or item_id==_commentary_id))
					if not item_id.is_empty() and _msg_by_id.has(item_id):
						_msg_by_id[item_id].parts.append(data.delta)
					elif not _msg_order.is_empty() and (_msg_order[-1].phase=="commentary")==is_comm and (item_id.is_empty() or _msg_order[-1].id==item_id):
						_msg_order[-1].parts.append(data.delta)
					else:
						var mrec={"id":item_id,"phase":"commentary" if is_comm else "","parts":PackedStringArray([data.delta])}
						_msg_order.append(mrec)
						if not item_id.is_empty(): _msg_by_id[item_id]=mrec
					if not is_comm:
						_parts.append(data.delta)
						if _on_delta.is_valid():_on_delta.call(data.delta)
					else:
						_saw_thinking=true
						if _on_thinking.is_valid():_on_thinking.call(data.delta)
				else:
					_saw_thinking=true
					if _on_thinking.is_valid():_on_thinking.call(data.delta)
			"response.completed","response.incomplete":
				if _done:return false
				var response=data.get("response",{})
				_incomplete=data.type=="response.incomplete"
				if not response is Dictionary:return false
				_incomplete=_incomplete or response.get("status")=="incomplete"
				if _incomplete:
					_issue="ChatGPT left the reply incomplete."
					var detail=response.get("incomplete_details")
					if detail is Dictionary:
						var reason=detail.get("reason")
						if reason is String and reason.is_valid_identifier():_issue+=" ("+reason.left(100)+")"
				if not _incomplete and (response.get("status")!="completed" or response.get("error")):return false
				var full=""
				var msgs=[]
				if response.get("output") is Array:
					for item in response.output:
						if not item is Dictionary or item.get("type")!="message":continue
						var phase:String=item.get("phase","") if item.get("phase") is String else ""
						if phase=="commentary":
							if item.get("content") is Array:
								var ctext=""
								for part in item.content:
									if part is Dictionary and part.get("type")=="output_text" and part.get("text") is String:
										ctext+=part.text
								if not ctext.strip_edges().is_empty():
									msgs.append({"phase":"commentary","text":ctext.strip_edges()})
							continue
						if not item.get("content") is Array:return false
						var mtext=""
						for part in item.content:
							if not part is Dictionary or part.get("type")!="output_text" or not part.get("text") is String:return false
							mtext+=part.text
						if not mtext.strip_edges().is_empty():
							msgs.append({"phase":phase,"text":mtext.strip_edges()})
						full+=mtext
				if full:
					if _parts and "".join(_parts)!=full:return false
					_parts=PackedStringArray([full])
				if not msgs.is_empty():
					_completed_messages=msgs
				_done=true
		# A tool can send both an output item and progress events for the same call.
		# Show its name once. Arguments and results never enter the proposal.
		if tool is String and tool and _on_thinking.is_valid() and (not item_id or item_id!=_last_tool_id):
			_last_tool_id=item_id
			_on_thinking.call("\nTool · "+tool.left(80).replace("_"," ")+"\n")
		return true

	func _ordered_messages()->Array:
		if not _completed_messages.is_empty():
			return _completed_messages.duplicate(true)
		var out=[]
		for rec in _msg_order:
			var t="".join(rec.parts).strip_edges()
			if not t.is_empty():
				out.append({"phase":rec.phase,"text":t})
		return out

	func finish()->Dictionary:
		line("")
		var msgs=_ordered_messages()
		if _incomplete:
			var inc_extra={"partial":"".join(_parts)}
			if not msgs.is_empty(): inc_extra.messages=msgs
			return Store.retry_issue(_issue if _issue else "ChatGPT left the reply incomplete.",inc_extra)
		if _issue:
			if _refusal:return {"error":_issue}
			var extra={}
			if not _parts.is_empty(): extra.partial="".join(_parts)
			if not msgs.is_empty(): extra.messages=msgs
			if _code.to_lower() in ["server_error","rate_limit_exceeded"]:return Store.retry_issue(_issue,extra)
			return {"error":_issue}.merged(extra)
		if _rejected:return {"error":"ChatGPT sent an invalid response."}
		var text="".join(_parts).strip_edges()
		# A game draft keeps the edits a reply finished before ChatGPT ended it.
		if not _done or not text:
			var cut_extra={"partial":text}
			if not msgs.is_empty(): cut_extra.messages=msgs
			return Store.retry_issue("ChatGPT stopped before finishing the reply.",cut_extra)
		var res={"raw":text}
		if not msgs.is_empty(): res.messages=msgs
		return res
