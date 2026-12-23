extends SceneTree
const P=preload("res://addons/grove/plan_protocol.gd")
const ModelHTTP=preload("res://addons/grove/model_http.gd")
const Plan=preload("res://addons/grove/chatgpt_plan.gd")
const Fixture=preload("res://tests/plan_fixture.gd")
const Model=preload("res://addons/grove/model.gd")
const Store=preload("res://addons/grove/workspace.gd")
const Brief=preload("res://addons/grove/brief.gd")
const English=preload("res://addons/grove/english.gd")
var checks=0
var failures=0
var path="user://grove-plan-test-%d.cfg"%OS.get_process_id()
class Mock:
	extends Plan
	var calls=[]
	var replies=[]
	var requests=[]
	var scopes=P.SCOPES
	var fail_code=0
	func _send(_node,url:String,payload:String="",bearer:String="")->Dictionary:
		calls.append(url)
		if fail_code:return problem(fail_code)
		if url==P.JWKS:return Fixture.KEYS
		if url==P.REVOKE:return {"revoked":true}
		if url==P.TOKEN:return {"access_token":"unit-access","id_token":Fixture.DUMMY_ID,"refresh_token":"unit-renew","scope":scopes,"expires_in":3600,"token_type":"Bearer"}
		if bearer!="unit-access":return problem(401)
		if url==P.RESOURCE+"/models":return {"models":[{"slug":"first","display_name":"First","visibility":"list"},{"slug":"omit","display_name":"Hidden","visibility":"hidden"},{"slug":"second","display_name":"Second","visibility":"list"}]}
		if url==P.RESOURCE+"/responses" and replies:
			requests.append(P.parse(payload))
			var s=JSON.stringify(replies.pop_front())
			return P.completion("data: "+JSON.stringify({"type":"response.output_text.delta","delta":s})+"\n\ndata: "+JSON.stringify({"type":"response.completed","response":{"status":"completed","output":[{"type":"message","content":[{"type":"output_text","text":s}]}]}})+"\n\n")
		return problem(500)

func _init():_run.call_deferred()
func check(ok:bool,title:String):
	checks+=1
	if not ok:
		failures+=1
		printerr("FAILED: ",title)

func _protocol():
	var a=P.begin(4777,P.host_id())
	var b=P.begin(4777,P.host_id(),"unit_client")
	check(a.url.begins_with(P.AUTHORIZE+"?") and "agent_name_hint=Grove" in a.url and "dynamic_agent_client" in a.url and "agent_name_hint" not in b.url,"Distinct first and returning registration")
	check(a.nonce!=b.nonce and a.state!=b.state and a.verifier!=b.verifier and P.encode(a.verifier.sha256_buffer()) in a.url and a.verifier not in a.url,"Fresh verifier, nonce and state")
	var good="GET /auth/callback?code=x&client_id=unit_client&state="+a.state+" HTTP/1.1\r\nHost: 127.0.0.1:4777\r\n\r\n"
	var grant=P.callback(good,a)
	check(grant.get("client_id")=="unit_client" and grant.get("redirect_uri")==a.redirect and grant.get("code_verifier")==a.verifier,"Issued ID, verifier and exact redirect")
	for bad in [good.replace("4777","8001"),good.replace("GET ","POST "),good.replace("auth/callback","callback"),good.replace(a.state,"stale"),good.replace("code=x","code=x&code=y"),good.replace("code=x","iss=foreign&code=x")]:
		check(not P.callback(bad,a),"Unauthenticated callback ignored")
	check(P.callback(good.replace("code=x","error=access_denied"),a).has("error"),"Decline")
	check(P.callback(good.replace("client_id=unit_client&",""),a).has("error"),"No client")
	check(P.callback(good.replace("unit_client","other").replace(a.state,b.state),b).has("error"),"Wrong account")
	var now=int(Time.get_unix_time_from_system())
	var token=Fixture.DUMMY_ID
	check(P.identity(token,Fixture.KEYS,"unit_client","unitNonce",now)=="fictional-unit-fixture","Verify issuer signature")
	for row in [[token,"other","unitNonce",now],[token,"unit_client","wrong",now],[token,"unit_client","unitNonce",4200000000],[token,"unit_client","unitNonce",1600000000],[token.left(-5)+"AAAAA","unit_client","unitNonce",now]]:
		check(P.identity(row[0],Fixture.KEYS,row[1],row[2],row[3]).is_empty(),"Invalid identity")
	check(P.identity(token,{"keys":[]},"unit_client","unitNonce",now)=="","No issuer key")
	for kind in ["response.failed","response.incomplete","response.cancelled","response.refusal.delta","error","response.completed"]:
		check(P.completion('data: {"type":"'+kind+'"}\n\n').has("error"),"No partial responses")
	check(P.completion('data: {"type":"response.output_text.delta","delta":"{}"}\n\ndata: [DONE]\n\n').has("error"),"Missing completion")
	var stopped=P.completion('data: {"type":"response.incomplete","response":{"incomplete_details":{"reason":"max_output_tokens"}}}\n\n')
	check("max_output_tokens" in stopped.error,"Name an incomplete response's provider limit")
	var failed=P.completion('data: {"type":"response.failed","response":{"error":{"code":"server_error","message":"private"}}}\n\n')
	check("server_error" in failed.error and "private" not in failed.error,"Show the provider code without its private message")
	check(not P.has_grant("chatgpt.tokens.use.direct.extra resource.invoke"),"No substring permission")
	check(Plan.problem(429).error.contains("Manage usage"),"Usage action")

func _run():
	_protocol()
	var m=Model.new()
	root.add_child(m)
	var plan=Mock.new()
	plan.registration_path=path
	m.plan_account=plan
	var reg=plan.registration()
	check(reg.host==plan.registration().host and reg.host.begins_with("urn:uuid:"),"Stable host")
	var attempt={"client":"","nonce":"unitNonce"}
	var grant={"client_id":"unit_client","code":"dummy"}
	plan.scopes="openid profile"
	var denied=await plan._exchange(m,grant,attempt,reg)
	check(denied.has("error") and plan.connected() and not plan.allowed() and plan.calls.size()==2,"No model access without plan scope")
	plan.scopes=P.SCOPES
	check((await plan._exchange(m,grant,attempt,reg)).get("count")==2,"Account model listing")
	check(plan.selected=="first" and plan.catalog[1].label=="Second" and not plan.enabled,"Picker follows account order, opt in required")
	var cfg=FileAccess.get_file_as_string(path)
	for value in ["unit-access","unit-renew","fictional-unit-fixture",Fixture.DUMMY_ID]:
		check(value not in cfg,"No credential in registration")
	var changed=plan.registration()
	changed.key="other"
	check((await plan._exchange(m,grant,{"client":"unit_client","nonce":"unitNonce"},changed)).has("error"),"Registration mismatch")
	plan.replies=[{"ready":true}]
	check((await plan.probe(m,"first")).get("ready",false) and not plan.enabled,"One content-free test without enabling editor")
	check(plan.requests.size()==1 and "Grove" not in str(plan.requests) and "actors" not in str(plan.requests),"No project data in probe")
	plan.requests.clear()
	plan.enabled=true
	plan.selected="second"
	plan._until=0
	var base=Store.blank()
	var result=Store.apply(base,English.plan("Build a five-story lodge building named Ray at (0, 0).\nAdd an actor named Ari on Ray 1.",base,{}))
	if result.has("world"):
		var w=result.world
		var focus={"table":"actors","id":"ari"}
		plan.replies=[{"ops":[{"op":"patch","table":"actors","id":"ari","value":{"zone":"main","pos":[0,0],"elevation":8}}]},{"patrol":[[0,0,8],[0,0,16]]}]
		var team=await Brief.team("@level actors.ari: Place Ari on Ray 3.\n@animation actors.ari: Have Ari patrol Ray 3 then Ray 5.",w,focus,m)
		check(team.has("world"),team.get("error","Multi-agent request"))
		check(plan.calls.count(P.TOKEN)==4,"Session refresh once")
		check(plan.requests.size()==2 and w.actors.ari.elevation==0,"Propose without changing original")
		if team.has("world"):check(team.world.actors.ari.patrol[1][2]==16 and team.world.actors.ari.elevation==8,"Role output")
		for r in plan.requests:
			check(r.keys().size()==5 and r.store==false and r.stream==true and r.instructions and r.input[0].role=="user" and r.model=="second","Supported plan request")
		plan.fail_code=429
		var limited=await m.request("Have Ari patrol Ray 1 then Ray 2.",w,focus)
		check(limited.get("http_status")==429 and plan.enabled and plan.calls.back()==P.RESOURCE+"/responses","No silent fallback")
	else:check(false,"World fixture")
	plan.fail_code=0
	await plan.sign_out(m)
	check(plan.calls.back()==P.REVOKE and not plan.enabled and not plan.connected() and not plan.catalog and not plan._access and not plan._refresh,"Revoke and clear")
	check(plan.registration().client=="unit_client","Sign back in with same registration")
	var original=plan.registration()
	var second="another subject".sha256_text()
	check(plan._register(original.host,"second_client",second),"Remember a separate registration")
	var multiple=plan.registration()
	check(multiple.profiles.size()==2 and multiple.profiles.unit_client==original.key and multiple.client=="second_client","Retain both accounts")
	check(not plan._register(original.host,"unit_client",second),"Cannot overwrite a different account")
	check((await plan.sign_in(m,false,"absent")).has("error") and not plan.connected(),"Missing selection does not open browser")
	check(plan._register(original.host,original.client,original.key) and plan.registration().profiles.second_client==second,"Switch without losing account")
	var ctrl_bytes := PackedByteArray()
	for ci in range(1, 32): ctrl_bytes.append(ci)
	ctrl_bytes.append(127)
	var jb := ModelHTTP.json_body({"c": ctrl_bytes.get_string_from_utf8(), "esc": "\\v", "esc2": "\\\\v"})
	var no_raw_ctrl := true
	for cb in jb.to_utf8_buffer():
		if cb < 32 or cb == 127: no_raw_ctrl = false
	check(no_raw_ctrl and "\\u001b" in jb and "\\u000b" in jb and "\\u007f" in jb and "\\\"esc\\\":\\\"\\\\v\\\"" not in jb and "\"esc\":\"\\\\v\"" in jb, "ModelHTTP.json_body escapes control chars and \\v cleanly")
	DirAccess.remove_absolute(path)
	m.free()
	print("ChatGPT plan protocol · %d checks, %d failures"%[checks,failures])
	quit(int(failures>0))
