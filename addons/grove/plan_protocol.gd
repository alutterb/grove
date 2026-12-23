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
				for ck in ["context_length","context_window","max_input_tokens"]:
					if typeof(m.get(ck)) in [TYPE_INT,TYPE_FLOAT] and int(m[ck])>0:
						row.context_limit=int(m[ck])
						break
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

static func _sanitize_call_id(raw:String,fallback:String)->String:
	var s := raw.strip_edges()
	if not s.is_empty() and s.length() <= 64 and RegEx.create_from_string("^[A-Za-z0-9_-]+$").search(s) != null:
		return s
	return fallback

static func _build_input_items(turns:Array)->Array:
	var input_items := []
	var prev_was_openai := false
	var pending_id_map := {}
	var id_seq := 0
	for i in turns.size():
		var turn = turns[i]
		if not turn is Dictionary: continue
		var role := str(turn.get("role", ""))
		var next_results: Array = []
		if i + 1 < turns.size() and turns[i + 1] is Dictionary and str(turns[i + 1].get("role", "")) == "tool_results":
			var nr = turns[i + 1].get("results", [])
			if nr is Array: next_results = nr
		if role == "compaction":
			if str(turn.get("provider", "")) == "openai" and turn.get("raw_items") is Array and not turn.raw_items.is_empty():
				for raw_item in turn.raw_items:
					input_items.append(raw_item)
			else:
				var ctext := str(turn.get("text", "")).strip_edges()
				if not ctext.is_empty():
					input_items.append({"role": "assistant", "content": ctext})
			prev_was_openai = false
			pending_id_map = {}
		elif role == "user":
			var text := str(turn.get("text", ""))
			var images: Array = turn.get("images", []) if turn.get("images") is Array else []
			var content: Variant = text
			if not images.is_empty():
				var parts := []
				if not text.is_empty(): parts.append({"type": "input_text", "text": text})
				for img in images:
					if not img is Dictionary or not img.get("data") is String or img.data.is_empty(): continue
					var lbl := str(img.get("label", "")).strip_edges()
					if lbl: parts.append({"type": "input_text", "text": lbl})
					var mime := str(img.get("mime_type", "image/jpeg"))
					parts.append({"type": "input_image", "image_url": "data:%s;base64,%s" % [mime, img.data], "detail": "auto"})
				if not parts.is_empty(): content = parts
			if (content is String and not content.is_empty()) or (content is Array and not content.is_empty()):
				input_items.append({"role": "user", "content": content})
			prev_was_openai = false
			pending_id_map = {}
		elif role == "assistant":
			prev_was_openai = false
			pending_id_map = {}
			if str(turn.get("provider", "")) == "openai" and turn.get("raw_items") is Array and not turn.raw_items.is_empty():
				for raw_item in turn.raw_items:
					input_items.append(raw_item)
				prev_was_openai = true
			else:
				# Foreign provider turn (e.g. Venice, Claude, Gemini): never forward foreign
				# raw_items (reasoning_content, signatures); emit plain message + paired calls.
				var atext := str(turn.get("text", "")).strip_edges()
				var tcs: Array = turn.get("tool_calls", []) if turn.get("tool_calls") is Array else []
				var res_ids := {}
				for r in next_results:
					if r is Dictionary: res_ids[str(r.get("call_id", ""))] = true
				var paired_calls := []
				var unpaired_notes := PackedStringArray()
				for tc in tcs:
					if not tc is Dictionary or str(tc.get("name", "")).is_empty(): continue
					var orig_id := str(tc.get("id", ""))
					var raw_args = tc.get("arguments", {})
					var arg_str := str(raw_args) if raw_args is String else JSON.stringify(raw_args if raw_args is Dictionary else {})
					if not next_results.is_empty() and res_ids.has(orig_id):
						id_seq += 1
						var mapped := _sanitize_call_id(orig_id, "xcall_%d" % id_seq)
						pending_id_map[orig_id] = mapped
						paired_calls.append({"type": "function_call", "call_id": mapped, "name": str(tc.name), "arguments": arg_str})
					else:
						unpaired_notes.append("[called %s(%s)]" % [str(tc.name), arg_str])
				if not unpaired_notes.is_empty():
					atext = (atext + "\n" if not atext.is_empty() else "") + "\n".join(unpaired_notes)
				if not atext.is_empty():
					input_items.append({"role": "assistant", "content": atext})
				for fc in paired_calls:
					input_items.append(fc)
		elif role == "tool_results":
			var results: Array = turn.get("results", []) if turn.get("results") is Array else []
			if results.is_empty():
				prev_was_openai = false
				pending_id_map = {}
				continue
			var fallback_parts := []
			var emitted := {}
			for r in results:
				if not r is Dictionary: continue
				var orig_id := str(r.get("call_id", ""))
				var r_imgs: Array = r.get("images", []) if r.get("images") is Array else []
				if prev_was_openai or (pending_id_map.has(orig_id) and not emitted.has(pending_id_map[orig_id])):
					var mapped_id := orig_id if prev_was_openai else str(pending_id_map[orig_id])
					emitted[mapped_id] = true
					var out_val: Variant = str(r.get("output", ""))
					if not r_imgs.is_empty():
						var parts := []
						if not str(out_val).is_empty(): parts.append({"type": "input_text", "text": str(out_val)})
						for img in r_imgs:
							if not img is Dictionary or not img.get("data") is String or img.data.is_empty(): continue
							var lbl := str(img.get("label", "")).strip_edges()
							if lbl: parts.append({"type": "input_text", "text": lbl})
							var mime := str(img.get("mime_type", "image/png"))
							parts.append({"type": "input_image", "image_url": "data:%s;base64,%s" % [mime, img.data], "detail": "auto"})
						out_val = parts
					input_items.append({
						"type": "function_call_output",
						"call_id": mapped_id,
						"output": out_val
					})
				else:
					fallback_parts.append({"type": "input_text", "text": "[%s] %s" % [str(r.get("name", "tool")), str(r.get("output", ""))]})
					for img in r_imgs:
						if not img is Dictionary or not img.get("data") is String or img.data.is_empty(): continue
						var lbl := str(img.get("label", "")).strip_edges()
						if lbl: fallback_parts.append({"type": "input_text", "text": lbl})
						var mime := str(img.get("mime_type", "image/png"))
						fallback_parts.append({"type": "input_image", "image_url": "data:%s;base64,%s" % [mime, img.data], "detail": "auto"})
			if not fallback_parts.is_empty():
				var only_text := fallback_parts.all(func(p): return p.get("type") == "input_text")
				if only_text:
					var lines := PackedStringArray()
					for p in fallback_parts: lines.append(str(p.text))
					input_items.append({"role": "user", "content": "\n".join(lines)})
				else:
					input_items.append({"role": "user", "content": fallback_parts})
			prev_was_openai = false
			pending_id_map = {}
	return input_items

# Build a multi-turn Responses API request with native function tools and
# encrypted reasoning preservation (store: false, include: ["reasoning.encrypted_content"]).
static func request_tools(model:String,instruction:String,turns:Array,tools:Array,effort:="")->Dictionary:
	var input_items := _build_input_items(turns)
	# GPT-6.2+ renders top-level instructions after input, outside the cached prefix.
	if not instruction.is_empty():
		input_items.push_front({"role": "developer", "content": instruction})
	var api_tools := []
	for t in tools:
		if not t is Dictionary: continue
		var params: Dictionary = t.get("parameters", {"type": "object", "properties": {}}).duplicate(true)
		if not params.has("additionalProperties"):
			params["additionalProperties"] = false
		# OpenAI strict:true requires every property in `required`; wrap optional
		# properties as nullable so Claude/Gemini keep clean optional types.
		var props: Dictionary = params.get("properties", {}) if params.get("properties") is Dictionary else {}
		var req: Array = params.get("required", []).duplicate() if params.get("required") is Array else []
		for pk in props.keys():
			if not (pk in req):
				var orig: Dictionary = props[pk] if props[pk] is Dictionary else {}
				var desc := str(orig.get("description", ""))
				var base := orig.duplicate(true)
				base.erase("description")
				var wrapped := {"anyOf": [base, {"type": "null"}]}
				if not desc.is_empty(): wrapped.description = desc
				props[pk] = wrapped
				req.append(pk)
		params["properties"] = props
		params["required"] = req
		api_tools.append({
			"type": "function",
			"name": str(t.get("name", "")),
			"description": str(t.get("description", "")),
			"parameters": params,
			"strict": true
		})
	var body := {
		"model": model,
		"input": input_items,
		"store": false,
		"stream": true,
		"include": ["reasoning.encrypted_content"]
	}
	if not api_tools.is_empty():
		body.tools = api_tools
	if effort:
		body.reasoning = {"effort": effort}
		if effort != "none":
			body.reasoning.summary = "auto"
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
	var _refusal_parts=PackedStringArray()
	var _issue=""
	var _code=""
	var _refusal=false
	var _incomplete=false
	var _done=false
	var _ended=false
	var _rejected=false
	var _on_delta:Callable
	var _on_thinking:Callable
	var _on_tool:Callable
	var _saw_thinking=false
	var _commentary_id=""
	var _commentary_ids={}
	var _msg_order=[]
	var _msg_by_id={}
	var _completed_messages=[]
	var _done_items=[]
	var _completed_output=[]
	var _usage={}
	var _last_tool_id=""
	var _tool_by_id={}

	func _init(on_delta:Callable=Callable(),on_thinking:Callable=Callable(),on_tool:Callable=Callable()):
		_on_delta=on_delta
		_on_thinking=on_thinking
		_on_tool=on_tool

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
			"response.refusal.delta":
				_refusal=true
				if data.get("delta") is String and data.delta: _refusal_parts.append(data.delta)
				if _issue.is_empty(): _issue="ChatGPT declined the request."
				return true
			"response.refusal.done":
				_refusal=true
				var rtxt=data.get("refusal","")
				if rtxt is String and not rtxt.strip_edges().is_empty():
					_issue=rtxt.strip_edges()
				elif not _refusal_parts.is_empty():
					_issue="".join(_refusal_parts).strip_edges()
				elif _issue.is_empty():
					_issue="ChatGPT declined the request."
				return false
			"error","response.failed","response.cancelled":
				_issue="ChatGPT stopped the reply."
				var response=data.get("response",data)
				if response is Dictionary:
					var detail=response.get("incomplete_details")
					if not detail is Dictionary:detail=response.get("error")
					if not detail is Dictionary:detail=response
					var code=detail.get("reason",detail.get("code",detail.get("type")))
					if code is String and code.is_valid_identifier():
						_code=code.left(100)
						_issue+=" ("+_code+")"
					var dmsg=detail.get("message","")
					var cl=_code.to_lower()
					var is_pol=cl in ["invalid_prompt","content_policy_violation","policy_violation","safety_violation","moderation_blocked","content_filter"]
					if not is_pol and dmsg is String and RegEx.create_from_string("(?i)usage policy|content policy|safety policy|safety filter|policy violation|flagged as potentially violating|violating our").search(dmsg)!=null:
						is_pol=true
					if is_pol:
						_refusal=true
						if dmsg is String and not dmsg.strip_edges().is_empty():
							_issue=dmsg.strip_edges().left(1000)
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
					if item.type=="function_call":
						var fcid:=str(item.get("call_id",item_id))
						var fnm:=str(item.get("name",""))
						if item_id: _tool_by_id[item_id]={"id":fcid,"name":fnm}
						if _on_tool.is_valid():
							var tev:={"phase":"start","id":fcid,"name":fnm}
							if item.get("arguments") is String and not str(item.arguments).is_empty():
								tev.arguments=str(item.arguments)
							elif item.get("arguments") is Dictionary and not item.arguments.is_empty():
								tev.arguments=item.arguments
							_on_tool.call(tev)
			"response.output_item.done":
				if _done:return false
				var done_item=data.get("item")
				if done_item is Dictionary and done_item.get("type") is String and _is_finished_item(done_item):
					_done_items.append(done_item.duplicate(true))
					if _on_tool.is_valid() and done_item.type=="function_call":
						var did:=str(done_item.get("call_id",done_item.get("id","")))
						var dnm:=str(done_item.get("name",""))
						var dargs=done_item.get("arguments","")
						_on_tool.call({"phase":"done","id":did,"name":dnm,"arguments":dargs})
			"response.function_call_arguments.delta":
				if _done:return false
				if _on_tool.is_valid() and data.get("delta") is String and not str(data.delta).is_empty():
					var info:Dictionary=_tool_by_id.get(item_id,{})
					_on_tool.call({"phase":"delta","id":str(info.get("id",item_id)),"name":str(info.get("name","")),"delta":str(data.delta)})
			"response.function_call_arguments.done":
				if _done:return false
				if _on_tool.is_valid():
					var info:Dictionary=_tool_by_id.get(item_id,{})
					var final_args=data.get("arguments","")
					_on_tool.call({"phase":"done","id":str(info.get("id",item_id)),"name":str(info.get("name","")),"arguments":final_args if final_args is String or final_args is Dictionary else ""})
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
				var raw_out=[]
				if response.get("output") is Array:
					for item in response.output:
						if not item is Dictionary:continue
						if not _incomplete or _is_finished_item(item):
							raw_out.append(item.duplicate(true))
						if item.get("type")!="message":continue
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
				if not raw_out.is_empty():
					_completed_output=raw_out
				var usage=response.get("usage")
				if usage is Dictionary:
					var inp=int(usage.get("input_tokens",0))
					var outp=int(usage.get("output_tokens",0))
					var tot=int(usage.get("total_tokens",inp+outp))
					if inp>0 or outp>0:
						_usage={"input_tokens":inp,"output_tokens":outp,"total_tokens":tot}
				_done=true
		# A tool can send both an output item and progress events for the same call.
		# Show its name once. Arguments and results never enter the proposal.
		if tool is String and tool and not _on_tool.is_valid() and _on_thinking.is_valid() and (not item_id or item_id!=_last_tool_id):
			_last_tool_id=item_id
			_on_thinking.call("\nTool · "+tool.left(80).replace("_"," ")+"\n")
		return true

	static func _is_finished_item(item:Dictionary)->bool:
		var st=str(item.get("status",""))
		if not st.is_empty() and st!="completed":return false
		if item.get("type")=="function_call":
			var cid=str(item.get("call_id",item.get("id","")))
			var nm=str(item.get("name",""))
			if cid.is_empty() or nm.is_empty():return false
			var raw_args=item.get("arguments","")
			if raw_args is Dictionary:return true
			if not raw_args is String or raw_args.strip_edges().is_empty():return false
			var j=JSON.new()
			return j.parse(raw_args)==OK and j.data is Dictionary
		return true

	func _ordered_messages()->Array:
		if not _completed_messages.is_empty():
			return _completed_messages.duplicate(true)
		var out=[]
		for rec in _msg_order:
			var t="".join(rec.parts).strip_edges()
			if not t.is_empty():
				out.append({"phase":rec.phase,"text":t})
		if out.is_empty():
			for item in _done_items:
				if not item is Dictionary or item.get("type")!="message" or not item.get("content") is Array:continue
				var phase=str(item.get("phase",""))
				var txt=""
				for part in item.content:
					if part is Dictionary and part.get("type")=="output_text" and part.get("text") is String:
						txt+=part.text
				if not txt.strip_edges().is_empty():
					out.append({"phase":phase,"text":txt.strip_edges()})
		return out

	func _ordered_raw_items()->Array:
		if not _completed_output.is_empty():
			return _completed_output.duplicate(true)
		return _done_items.duplicate(true)

	func _extract_tool_calls(raw_items:Array)->Array:
		var out=[]
		for item in raw_items:
			if not item is Dictionary or item.get("type")!="function_call":continue
			var cid=str(item.get("call_id",item.get("id","")))
			var name=str(item.get("name",""))
			var raw_args=item.get("arguments","{}")
			var args:Dictionary={}
			if raw_args is Dictionary:
				args=raw_args
			elif raw_args is String and not raw_args.strip_edges().is_empty():
				var j=JSON.new()
				if j.parse(raw_args)==OK and j.data is Dictionary:
					args=j.data
			out.append({"id":cid,"name":name,"arguments":args})
		return out

	func finish()->Dictionary:
		line("")
		var msgs=_ordered_messages()
		var raw_items=_ordered_raw_items()
		var tool_calls=_extract_tool_calls(raw_items)
		var common={}
		if not msgs.is_empty(): common.messages=msgs
		if not raw_items.is_empty():
			common.provider="openai"
			common.raw_items=raw_items
		if not tool_calls.is_empty(): common.tool_calls=tool_calls
		if not _usage.is_empty(): common.usage=_usage.duplicate()
		if _incomplete:
			var inc_extra=common.duplicate(true)
			inc_extra.partial="".join(_parts)
			inc_extra.incomplete=true
			return Store.retry_issue(_issue if _issue else "ChatGPT left the reply incomplete.",inc_extra)
		if _issue:
			if _refusal:
				var rmsg="".join(_refusal_parts).strip_edges() if (_issue=="ChatGPT declined the request." and not _refusal_parts.is_empty()) else _issue
				var rout={"error":rmsg,"refused":true,"policy_refusal":true}
				if _code: rout.code=_code
				return rout
			var extra=common.duplicate(true)
			if not _parts.is_empty(): extra.partial="".join(_parts)
			if _code: extra.code=_code
			var cl=_code.to_lower()
			var permanent=cl in ["insufficient_quota","usage_limit_reached","invalid_api_key","authentication_error","permission_error","billing_hard_limit_reached","context_length_exceeded"]
			if cl=="context_length_exceeded": extra.context_too_long=true
			if not permanent and (cl.is_empty() or cl in ["server_error","rate_limit_exceeded","server_is_overloaded","overloaded","service_unavailable","internal_error","timeout","api_error","model_overloaded"]):
				return Store.retry_issue(_issue,extra)
			return {"error":_issue}.merged(extra)
		if _rejected:return {"error":"ChatGPT sent an invalid response."}
		var text="".join(_parts).strip_edges()
		# A function-call-only reply has no output_text, so accept when _done and tool_calls exist.
		if not _done or (text.is_empty() and tool_calls.is_empty()):
			var cut_extra=common.duplicate(true)
			cut_extra.partial=text
			cut_extra.incomplete=true
			return Store.retry_issue("ChatGPT stopped before finishing the reply.",cut_extra)
		var res={"raw":text,"provider":"openai"}
		for k in common: res[k]=common[k]
		return res
