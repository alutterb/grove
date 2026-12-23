@tool
extends RefCounted
## An optional per-editor session for open-source ChatGPT plan usage.
## The persisted registration contains no OAuth tokens, prompt or email.
const P=preload("res://addons/grove/plan_protocol.gd")
const Store=preload("res://addons/grove/workspace.gd")
const Feedback=preload("res://addons/grove/model_feedback.gd")
const REG="user://grove_registration.cfg"
const ModelHTTP=preload("res://addons/grove/model_http.gd")
var _transport=ModelHTTP.new()
var enabled=false
var selected=""
var catalog=[]
var identity=""
var _client=""
var _access=""
var _refresh=""
var _until=0
var _scope=""
var _identity_key=""
var _account_busy=false
var _active_asks=0
var _renewing=false
var _renew_call := {}
var _renew_waiters := []
signal _renew_done(result:Dictionary)
var _next_call := {}
var _working:bool:
	get: return _account_busy or _active_asks > 0
	set(v): _account_busy = bool(v)
var cancel=false
var registration_path=REG

func connected()->bool:
	return _client!="" and identity!=""

func allowed()->bool:
	return connected() and _access!="" and P.has_grant(_scope)

func registration()->Dictionary:
	var meta=ConfigFile.new()
	var existing=FileAccess.file_exists(registration_path)
	if existing and meta.load(registration_path)!=OK:return {"error":"Cannot open the saved client registration."}
	var host=meta.get_value("device","id","")
	if not host:
		host=P.host_id()
		meta.set_value("device","id",host)
		if meta.save(registration_path)!=OK:return {"error":"Cannot save the device registration in user data."}
	if not host is String or not RegEx.create_from_string("^urn:uuid:[a-f0-9]{8}-[a-f0-9]{4}-4[a-f0-9]{3}-[89ab][a-f0-9]{3}-[a-f0-9]{12}$").search(host):
		return {"error":"Invalid saved device registration."}
	var client=meta.get_value("account","client","")
	var key=meta.get_value("account","key","")
	if not client is String or (client and (not P.safe(client) or not key is String or key.length()!=64)):return {"error":"Invalid client registration."}
	var profiles=meta.get_value("device","profiles",{})
	if not profiles is Dictionary:return {"error":"Invalid account list."}
	if client and not profiles.has(client):profiles[client]=key
	for id in profiles:
		if not P.safe(id) or not profiles[id] is String or profiles[id].length()!=64 or not profiles[id].is_valid_hex_number(false):
			return {"error":"Cannot read saved account registration."}
	if client and profiles[client]!=key:return {"error":"Account record does not match."}
	return {"host":host,"client":client,"key":key,"profiles":profiles}

func _register(host:String,client:String,key:String)->bool:
	var old=registration()
	if old.has("error") or old.host!=host or not P.safe(client) or key.length()!=64 or not key.is_valid_hex_number(false):return false
	var profiles=old.profiles
	if profiles.has(client) and profiles[client]!=key:return false
	profiles[client]=key
	var cfg=ConfigFile.new()
	cfg.set_value("device","id",host)
	cfg.set_value("device","profiles",profiles)
	cfg.set_value("account","client",client)
	cfg.set_value("account","key",key)
	return cfg.save(registration_path)==OK

static func problem(status:int)->Dictionary:
	var msg="ChatGPT returned an unexpected response."
	match status:
		401:msg="Open AI setup, sign out and sign in again to renew this session."
		403:msg="This workspace or plan does not allow this request. Review plan access in AI setup."
		429:msg="Usage limit reached. Open Manage usage to review your ChatGPT limits."
		400,404:msg="ChatGPT rejected this request. Recheck the selected model and permissions."
		408,409:msg="OpenAI reported a temporary request conflict or timeout. Your project is unchanged."
		500,502,503,504:msg="OpenAI is temporarily unavailable. Your project is unchanged."
	var full=msg+(" (HTTP %d)"%status if status else "")
	if status in [408,409] or (status>=500 and status<600):return Store.retry_issue(full,{"http_status":status})
	return {"error":full,"http_status":status}

static func _rate_limit(body:String="")->Dictionary:
	var used_up=RegEx.create_from_string("(?i)insufficient_quota|usage_not_included|usage[ _]limit|plan[ _]limit|per[ _-]?day|daily")
	if used_up.search(body):return problem(429)
	return Store.retry_issue("ChatGPT rate limit reached. (HTTP 429)",{"http_status":429})

static func _is_length_error(code:String,body:String)->bool:
	return RegEx.create_from_string("(?i)context[_ ]length[_ ]exceeded|maximum context length|too many tokens|prompt is too long|input is too long|exceeds.*context|token limit").search(code+" "+body)!=null

static func _is_policy_refusal(code:String,text:String)->bool:
	if code.to_lower() in ["invalid_prompt","content_policy_violation","policy_violation","safety_violation","moderation_blocked","content_filter"]:
		return true
	return RegEx.create_from_string("(?i)usage policy|content policy|safety policy|safety filter|policy violation|flagged as potentially violating|violating our.*policy|content_policy|safety_block").search(text)!=null

func _send(node,url:String,payload:String="",bearer:String="")->Dictionary:
	var call_ctx := _next_call
	_next_call = {}
	var api=url in [P.RESOURCE+"/models",P.RESOURCE+"/responses"]
	if not api and not url in [P.JWKS,P.TOKEN,P.REVOKE]:return {"error":"Grove blocked an unknown ChatGPT address."}
	if api!=bool(bearer.length()) or "\n" in bearer or "\r" in bearer:return problem(401)
	var headers=PackedStringArray()
	if api:headers.append("Authorization: Bearer "+bearer)
	if payload:headers.append("Content-Type: "+("application/json" if api else "application/x-www-form-urlencoded"))
	var reader
	if url.ends_with("/responses"):
		headers.append("Accept: text/event-stream")
		# ChatGPT uses session-id for cache affinity. Match the Responses cache key across build steps and retries.
		if P.safe(call_ctx.get("build_id")):headers.append("session-id: "+call_ctx.build_id)
		var on_delta:Callable = call_ctx.get("on_delta",Callable())
		var on_thinking:Callable = call_ctx.get("on_thinking",Callable())
		var on_tool:Callable = call_ctx.get("on_tool",Callable())
		reader=P.Completion.new(on_delta if on_delta.is_valid() else node.text_delta.emit, on_thinking if on_thinking.is_valid() else node.thinking_delta.emit, on_tool)
	var http_handle:Dictionary = call_ctx.get("http_handle",{})
	if not http_handle.is_empty() and _transport.get("_next_handle") != null:
		_transport._next_handle = http_handle
	var reply=await _transport.request(node,url,headers,payload,0,-1,reader)
	if reply[0]!=HTTPRequest.RESULT_SUCCESS:
		var status=reply[1] if reply.size()>1 else 0
		var msg="The connection to ChatGPT dropped before the reply finished."
		match reply[0]:
			HTTPRequest.RESULT_CANT_RESOLVE:msg="Grove could not resolve the ChatGPT server address."
			HTTPRequest.RESULT_CANT_CONNECT:msg="Grove could not connect to the ChatGPT server."
			HTTPRequest.RESULT_TLS_HANDSHAKE_ERROR:msg="Grove could not establish a secure connection to ChatGPT."
		if status and status!=200:msg=(_rate_limit() if status==429 else problem(status)).error+" "+msg
		if reader and status in [0,200] and reply[0]==HTTPRequest.RESULT_CONNECTION_ERROR:
			var ended=reader.finish()
			if not ended.has("partial"):return ended
			var drop_extra={"partial":ended.partial}
			for k in ["messages","provider","raw_items","tool_calls","incomplete"]:
				if ended.has(k): drop_extra[k]=ended[k]
			return Store.retry_issue(msg,drop_extra)
		if status==429 or Feedback.is_transient_error(status,reply[0]):
			return Store.retry_issue(msg,{"http_status":status})
		return {"error":msg,"http_status":status}
	if reply[1]!=200:
		var body=reply[3].get_string_from_utf8()
		var parsed=P.parse(body)
		var details=parsed.get("error",{})
		var code=details.code.left(100) if details is Dictionary and details.get("code") is String and P.safe(details.code) else ""
		var detail_msg=""
		if details is Dictionary and details.get("message") is String: detail_msg=details.message.strip_edges().left(1000)
		elif parsed.get("detail") is String: detail_msg=parsed.detail.strip_edges().left(1000)
		var issue=_rate_limit(body) if reply[1]==429 else problem(reply[1])
		if _is_policy_refusal(code,detail_msg if detail_msg else body):
			var raw_msg=detail_msg if not detail_msg.is_empty() else str(issue.error)
			issue={"error":raw_msg,"http_status":reply[1],"refused":true,"policy_refusal":true}
		elif reply[1]==401 and (code=="hardened_oauth_rule_missing" or "not authorized for the requested operation" in body.to_lower()):
			issue={"error":"This ChatGPT plan sign-in is not authorized for that operation. Your sign-in is still active. (HTTP 401)","http_status":401,"operation_unauthorized":true}
		for h in reply[2]:
			if h.to_lower().begins_with("x-request-id:"):issue.request_id=h.substr(13).strip_edges().left(100)
		if code:issue.code=code
		if detail_msg:issue.detail=detail_msg
		if not issue.get("policy_refusal",false) and _is_length_error(code,detail_msg if detail_msg else body):issue.context_too_long=true
		return issue
	if url==P.REVOKE:return {"revoked":true}
	if reader:return reader.finish()
	var data=P.parse(reply[3].get_string_from_utf8())
	if not data or data.has("error"):return problem(0)
	return data

func _listen(node,server:TCPServer,attempt:Dictionary)->Dictionary:
	var expires=Time.get_ticks_msec()+180000
	var peer
	var buf=""
	var limit=0
	while not cancel and Time.get_ticks_msec()<expires and is_instance_valid(node) and node.is_inside_tree():
		await node.get_tree().process_frame
		if not peer and server.is_connection_available():
			peer=server.take_connection()
			buf=""
			limit=Time.get_ticks_msec()+2500
		if not peer:continue
		peer.poll()
		if peer.get_status()!=StreamPeerTCP.STATUS_CONNECTED or Time.get_ticks_msec()>limit or buf.length()>16384:
			peer.disconnect_from_host()
			peer=null
			continue
		var n=mini(peer.get_available_bytes(),16385)
		if n<=0:continue
		buf+=peer.get_string(n)
		if not "\r\n\r\n" in buf:continue
		var grant=P.callback(buf,attempt)
		var message="Return to Grove Studio to finish connecting. You can close this tab." if grant else "This address is only for the pending Grove sign-in."
		var code="200 OK" if grant else "400 Bad Request"
		peer.put_data(("HTTP/1.1 "+code+"\r\nCache-Control: no-store\r\nReferrer-Policy: no-referrer\r\nContent-Type: text/plain; charset=utf-8\r\nConnection: close\r\nContent-Length: "+str(message.length())+"\r\n\r\n"+message).to_utf8_buffer())
		peer.disconnect_from_host()
		peer=null
		if grant:return grant
	return {"error":"Sign-in cancelled." if cancel else "Sign-in timed out. Open AI setup to try again."}

func sign_in(node,other=false,chosen="")->Dictionary:
	if _working:return {"error":"Already connecting."}
	if connected() and allowed():return {"error":"Disconnect before changing accounts."}
	cancel=false
	_working=true
	var result=await _login(node,other,chosen)
	_working=false
	return result

func _login(node,other:bool,chosen:String)->Dictionary:
	var reg=registration()
	if reg.has("error"):return reg
	if chosen:
		if other or not reg.profiles.has(chosen):return {"error":"Select a saved registration."}
		reg.client=chosen
		reg.key=reg.profiles[chosen]
	var server=TCPServer.new()
	if server.listen(0,"127.0.0.1")!=OK:return {"error":"Grove could not open a local browser callback."}
	var attempt=P.begin(server.get_local_port(),reg.host,"" if other else reg.client,connected() and not allowed())
	if OS.shell_open(attempt.url)!=OK:
		server.stop()
		return {"error":"Your browser could not open the OpenAI sign-in page."}
	var grant=await _listen(node,server,attempt)
	server.stop()
	if grant.has("error") or cancel:return {"error":grant.get("error","Cancelled.")}
	return await _exchange(node,grant,attempt,reg)

func _exchange(node,grant:Dictionary,attempt:Dictionary,reg:Dictionary)->Dictionary:
	var doc=await _send(node,P.TOKEN,P.form(grant))
	if doc.has("error"):return doc
	var keys=await _send(node,P.JWKS)
	if keys.has("error"):return keys
	if not doc.get("id_token") is String or cancel:return {"error":"No verified sign-in was returned."}
	var subject=P.identity(doc.id_token,keys,grant.client_id,attempt.nonce,int(Time.get_unix_time_from_system()))
	if not subject:return {"error":"Grove could not verify the OpenAI ID token. Check your clock and sign in again."}
	var key=(subject+"|"+grant.client_id).sha256_text()
	if attempt.client and (grant.client_id!=attempt.client or key!=reg.key):return {"error":"Wrong ChatGPT account. Choose a different account explicitly."}
	if not _tokens(doc,true):return {"error":"The sign-in did not include a usable access token."}
	if not _register(reg.host,grant.client_id,key):return {"error":"Unable to save the registration."}
	_clear()
	_identity_key=key
	_client=grant.client_id
	identity="ChatGPT · "+key.left(8)
	if not _tokens(doc):return {"error":"The sign-in did not include a usable access token."}
	if not allowed():return {"error":"Signed in without plan access. Choose Enable plan usage to grant it, or use a local model."}
	return await _models(node)

func _tokens(doc:Dictionary,validate_only=false)->bool:
	var token=doc.get("access_token")
	var refresh=doc.get("refresh_token","")
	var scope=doc.get("scope",_scope)
	if not token is String or not token or not refresh is String or not scope is String:return false
	if str(doc.get("token_type","")).to_lower()!="bearer":return false
	var lifetime=doc.get("expires_in")
	if not typeof(lifetime) in [TYPE_FLOAT,TYPE_INT] or lifetime<=0:return false
	if validate_only:return true
	_access=token
	_refresh=refresh
	_scope=scope
	_until=int(Time.get_unix_time_from_system())+int(lifetime)
	return true

func _renew(node,call_ctx:Dictionary={},force:bool=false)->Dictionary:
	if not allowed():return problem(403)
	if not force and _until>int(Time.get_unix_time_from_system())+30:return {}
	if not _refresh:return problem(401)
	_renew_waiters.append(call_ctx)
	if _renewing:
		var shared = await _renew_done
		_renew_waiters.erase(call_ctx)
		return shared
	_renewing=true
	_renew_call={"http_handle":{"cancelled":false,"buffered":null}}
	_next_call=_renew_call
	var doc=await _send(node,P.TOKEN,P.form({"grant_type":"refresh_token","refresh_token":_refresh,"client_id":_client,"resource":P.RESOURCE}))
	var out := {}
	if doc.has("error"): out = doc
	elif not _tokens(doc) or not allowed(): out = problem(401)
	_renew_call={}
	_renew_waiters.clear()
	_renewing=false
	_renew_done.emit(out)
	return out

func _models(node)->Dictionary:
	var fresh=await _renew(node)
	if fresh.has("error"):return fresh
	var rows=await _send(node,P.RESOURCE+"/models","",_access)
	if rows.has("error"):return rows
	catalog=P.models(rows)
	if not catalog:
		selected=""
		return {"error":"No models are listed for this account."}
	if not catalog.any(func(r):return r.slug==selected):selected=catalog[0].slug
	return {"count":catalog.size()}

func test_connection(node)->Dictionary:
	if _working:return {"error":"Please wait for the current request."}
	_working=true
	var result=await _models(node)
	_working=false
	return result

func cancel_request():
	if not _working:return
	_transport.cancel_request()
	_leave_renewal({})

func cancel_call(call_ctx:Dictionary):
	var handle:Dictionary = call_ctx.get("http_handle",{})
	if not handle.is_empty() and _transport.has_method("cancel_handle"):
		_transport.cancel_handle(handle)
	_leave_renewal(call_ctx)

func _leave_renewal(call_ctx:Dictionary):
	if _renewing and _renew_waiters.has(call_ctx):
		_renew_waiters.erase(call_ctx)
		if _renew_waiters.is_empty() and not _renew_call.is_empty():
			var rh:Dictionary = _renew_call.get("http_handle",{})
			if not rh.is_empty() and _transport.has_method("cancel_handle"):
				_transport.cancel_handle(rh)

func ask(node,system:String,query:String,effort:="",images:Array=[])->Dictionary:
	var call_ctx := _next_call
	_next_call = {}
	if not enabled or not allowed():return {"error":"Connect a ChatGPT plan in AI setup before editing."}
	if _account_busy:return {"error":"Wait for the active account operation."}
	if not selected or not catalog.any(func(r):return r.slug==selected):return {"error":"Choose an available ChatGPT model in AI setup."}
	_active_asks += 1
	var result=await _renew(node,call_ctx)
	if Feedback._cancelled(node,call_ctx):
		_active_asks = maxi(0, _active_asks - 1)
		return {"error":"Cancelled."}
	if not result.has("error"):
		var body=P.request(selected,system,query,effort,images)
		var payload=ModelHTTP.json_body(body)
		_next_call = call_ctx
		result=await _send(node,P.RESOURCE+"/responses",payload,_access)
		if result.get("http_status")==401 and not result.get("operation_unauthorized",false) and not _refresh.is_empty() and not Feedback._cancelled(node,call_ctx):
			var renewed=await _renew(node,call_ctx,true)
			if not renewed.has("error") and not Feedback._cancelled(node,call_ctx):
				_next_call = call_ctx
				result=await _send(node,P.RESOURCE+"/responses",payload,_access)
	_active_asks = maxi(0, _active_asks - 1)
	return result

func ask_tools(node,system:String,turns:Array,tools:Array,effort:="")->Dictionary:
	var call_ctx := _next_call
	_next_call = {}
	if not enabled or not allowed():return {"error":"Connect a ChatGPT plan in AI setup before editing."}
	if _account_busy:return {"error":"Wait for the active account operation."}
	if not selected or not catalog.any(func(r):return r.slug==selected):return {"error":"Choose an available ChatGPT model in AI setup."}
	_active_asks += 1
	var result=await _renew(node,call_ctx)
	if Feedback._cancelled(node,call_ctx):
		_active_asks = maxi(0, _active_asks - 1)
		return {"error":"Cancelled."}
	if not result.has("error"):
		var body=P.request_tools(selected,system,turns,tools,effort)
		if P.safe(call_ctx.get("build_id")):body.prompt_cache_key=call_ctx.build_id
		var payload=ModelHTTP.json_body(body)
		_next_call = call_ctx
		result=await _send(node,P.RESOURCE+"/responses",payload,_access)
		if result.get("http_status")==401 and not result.get("operation_unauthorized",false) and not _refresh.is_empty() and not Feedback._cancelled(node,call_ctx):
			var renewed=await _renew(node,call_ctx,true)
			if not renewed.has("error") and not Feedback._cancelled(node,call_ctx):
				_next_call = call_ctx
				result=await _send(node,P.RESOURCE+"/responses",payload,_access)
		if not result.has("error"):
			for row in catalog:
				if row is Dictionary and row.get("slug")==selected and int(row.get("context_limit",0))>0:
					result.context_limit=int(row.context_limit)
					break
	_active_asks = maxi(0, _active_asks - 1)
	return result

func probe(node,slug:String)->Dictionary:
	if _working or not allowed() or not catalog.any(func(r):return r.slug==slug):return problem(403)
	_working=true
	var reply=await _renew(node)
	if not reply.has("error"):
		var body=P.request(slug,"Reply in plain JSON only.",'Return exactly {"ready":true}')
		reply=await _send(node,P.RESOURCE+"/responses",ModelHTTP.json_body(body),_access)
	_working=false
	if reply.has("error"):return reply
	if P.parse(reply.get("raw",""))!={"ready":true}:return {"error":"The model responded, but the test expected a JSON object. Try another model."}
	return {"ready":true}

func _clear():
	enabled=false
	_client=""
	_identity_key=""
	_scope=""
	_until=0
	_refresh=""
	_access=""
	identity=""
	catalog=[]
	selected=""

func sign_out(node)->Dictionary:
	if _working:return {"error":"Wait for the current request."}
	_working=true
	enabled=false
	var status={}
	if _refresh:status=await _send(node,P.REVOKE,P.form({"token":_refresh,"token_type_hint":"refresh_token","client_id":_client}))
	_clear()
	_working=false
	if status.has("error"):return {"error":"Local session cleared. Revocation could not be confirmed. Disconnect Grove in ChatGPT settings."}
	return {"signed_out":true}
