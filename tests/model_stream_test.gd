extends SceneTree
## A loopback provider holds the next HTTP chunk until the editor displays the last one.
const Studio = preload("res://addons/grove/studio.gd")
const Store = Studio.Store
const P = preload("res://addons/grove/plan_protocol.gd")
const FIRST = '{"text":"Café'
const LAST = ' [b]open[/b]"}'
const RAW = FIRST + LAST

# Route only these test instances to loopback. The providers still build and
# handle their own requests, including the ChatGPT status and event checks.
class Loopback extends "res://addons/grove/model_http.gd":
	var base:String
	func request(node:Node,url:String,headers:PackedStringArray,payload:String,timeout:int,limit:int,reader=null) -> Array:
		if url.ends_with("/api/tags"):
			return [HTTPRequest.RESULT_SUCCESS,200,[],'{"models":[{"name":"test"}]}'.to_utf8_buffer()]
		var path = "/responses" if url.ends_with("/responses") else "/api/"+url.get_file()
		return await super.request(node,base+path,headers,payload,timeout,limit,reader)

var server = TCPServer.new()
var screen = Studio.new()
var checks = 0
var failures = 0

func _init(): run.call_deferred()

func check(ok:bool,label:String) -> bool:
	checks += 1
	if not ok:
		failures += 1
		printerr("FAILED: ",label)
	return ok

func connection(stream:bool):
	var peer
	var request := PackedByteArray()
	for frame in 300:
		await process_frame
		if not peer and server.is_connection_available(): peer = server.take_connection()
		if not peer: continue
		peer.poll()
		var size = peer.get_available_bytes()
		if size==0: continue
		request.append_array(peer.get_data(size)[1])
		var parts = request.get_string_from_utf8().split("\r\n\r\n",true,1)
		if parts.size()!=2: continue
		var body = P.parse(parts[1])
		if not body: continue
		check(body.get("stream")==stream,"Requested streaming only with an active listener")
		if parts[0].begins_with("POST /responses "):
			check("Accept: text/event-stream" in parts[0] and body.store==false,"Responses stream without storage")
		else:
			check("X-Grove-Client: editor" in parts[0] and "authorization:" not in parts[0].to_lower(),"Local request headers")
		peer.set_no_delay(true)
		return peer
	check(false,"Received model request")
	return null

func chunk(peer,bytes:PackedByteArray):
	peer.put_data(("%x\r\n"%bytes.size()).to_ascii_buffer()+bytes+"\r\n".to_ascii_buffer())

func delta(provider:String,text:String) -> String:
	match provider:
		"ChatGPT": return "event: response.output_text.delta\r\ndata: "+JSON.stringify({"type":"response.output_text.delta","delta":text})+"\r\n\r\n"
		"GGUF": return JSON.stringify({"delta":text})+"\n"
	return JSON.stringify({"message":{"content":text,"thinking":"private"},"done":false})+"\n"

func terminal(provider:String) -> String:
	match provider:
		"ChatGPT":
			var full = {"status":"completed","output":[{"type":"message","content":[{"type":"output_text","text":RAW}]}]}
			return "data: "+JSON.stringify({"type":"response.completed","response":full})+"\n\ndata: [DONE]\n\n"
		"GGUF": return JSON.stringify({"raw":RAW})+"\n"
	return '{"message":{"content":""},"done":true}\n'

func displayed(expected:String,provider:String):
	for frame in 120:
		await process_frame
		if screen.live_reply.visible and screen.live_reply.get_parsed_text()==expected: break
	check(screen.live_reply.visible and screen.live_reply.get_parsed_text()==expected,provider+" displayed "+expected)
	check(screen.busy and screen.pending.is_empty() and not screen.apply_btn.visible,provider+" cannot apply partial text")

func completed():
	for frame in 300:
		await process_frame
		if not screen.busy: break
	check(not screen.busy and not screen.model._busy and not screen.model.plan_account._working,"Released request")
	check(not screen.live_reply.visible and screen.live_reply.text=="","Cleared live output")

func single(doc:Dictionary,stream:bool,status="200 OK"):
	screen._submit()
	var peer = await connection(stream)
	if not peer: return
	var body = JSON.stringify(doc,"  ").to_utf8_buffer()
	var header = "HTTP/1.1 %s\r\nContent-Type: application/json; charset=utf-8\r\nContent-Length: %d\r\n\r\n"
	peer.put_data((header%[status,body.size()]).to_ascii_buffer()+body)
	await completed()
	peer.disconnect_from_host()

func configure(provider:String):
	screen.model.plan_account.enabled = provider=="ChatGPT"
	match provider:
		"ChatGPT": screen._set_ai("chatgpt","test")
		"GGUF": screen._set_ai("gguf","test.gguf")
		_: screen._set_ai("ollama","test")

func exercise(provider:String,interrupted=false):
	configure(provider)
	screen._submit()
	var peer = await connection(true)
	if not peer: return
	var kind = "text/event-stream" if provider=="ChatGPT" else "application/x-ndjson"
	peer.put_data(("HTTP/1.1 200 OK\r\nContent-Type: "+kind+"\r\nTransfer-Encoding: chunked\r\n\r\n").to_ascii_buffer())
	var first = delta(provider,FIRST).to_utf8_buffer()
	var split = first.find(0xc3)+1 # inside é
	chunk(peer,first.slice(0,split))
	await process_frame
	chunk(peer,first.slice(split))
	await displayed(FIRST,provider)
	chunk(peer,delta(provider,LAST).to_utf8_buffer())
	await displayed(RAW,provider)
	if not interrupted: chunk(peer,terminal(provider).to_utf8_buffer())
	peer.put_data("0\r\n\r\n".to_ascii_buffer())
	await completed()
	peer.disconnect_from_host()

func cancel_wait(provider:String,partial:bool,stream:=true):
	configure(provider)
	var prompt=screen.input.text
	screen._submit()
	var peer=await connection(stream)
	if not peer:return
	check(screen.cancel_plan.visible and not screen.cancel_plan.disabled and "0 s" in screen.note.text,"Can cancel before the first token")
	if partial:
		peer.put_data("HTTP/1.1 200 OK\r\nContent-Type: text/event-stream\r\nTransfer-Encoding: chunked\r\n\r\n".to_ascii_buffer())
		chunk(peer,delta(provider,RAW).to_utf8_buffer())
		await displayed(RAW,provider)
	screen.request_started-=3000
	for i in 70:await process_frame
	check("0 s" not in screen.note.text and "Waiting for" in screen.note.text,"Elapsed time updates while the provider stalls")
	screen.cancel_plan.pressed.emit()
	await completed()
	check(screen.input.text==prompt and screen.input.editable and screen.submit_btn.visible and not screen.pending,"Keep the prompt and discard any partial result")
	check(not screen.cancel_plan.visible and screen.request_clock.is_stopped() and "cancelled" in screen.note.text,"Stop the clock on cancellation")
	for i in 60:
		await process_frame
		peer.poll()
		if peer.get_status()!=StreamPeerTCP.STATUS_CONNECTED:break
	check(peer.get_status()!=StreamPeerTCP.STATUS_CONNECTED,"Close the provider connection")
	peer.disconnect_from_host()

func run():
	var path = "user://model-stream-%s.json"%Time.get_ticks_usec()
	var world = Store.blank()
	world.props.sign = {"name":"Sign","kind":"sign","pos":[0,0],"zone":"main"}
	if not check(server.listen(0,"127.0.0.1")==OK and not Store.export_world(world,path),"Loopback fixture"):
		quit(1)
		return
	var mock = Loopback.new()
	mock.base = "http://127.0.0.1:"+str(server.get_local_port())
	screen.model._transport = mock
	var plan = screen.model.plan_account
	plan._transport = mock
	plan.identity = "test"
	plan._client = "test"
	plan._access = "fixture"
	plan._scope = P.SCOPES
	plan._until = int(Time.get_unix_time_from_system())+600
	plan.selected = "test"
	plan.catalog = [{"slug":"test"}]
	screen.db = Store.new(path)
	root.add_child(screen)
	await process_frame
	screen._select("props","sign")
	var before = screen.db.world.duplicate(true)
	var revision = FileAccess.get_sha256(path)
	configure("Ollama")
	screen.input.text = "Write a line on this sign."
	screen.model.text_delta.disconnect(screen._stream_text)
	await cancel_wait("Ollama",false,false)
	await single({"message":{"content":RAW},"done":true},false)
	var expected = screen.pending.get("world",{})
	check(expected.get("props",{}).get("sign",{}).get("text")=="Café [b]open[/b]","Ordinary preview")
	screen._discard()
	screen.model.text_delta.connect(screen._stream_text)
	await cancel_wait("ChatGPT",false)
	await cancel_wait("ChatGPT",true)
	await cancel_wait("GGUF",true)
	configure("GGUF")
	await single({"raw":RAW},true)
	check(screen.pending.get("world")==expected,"Older bridge ignores stream and returns one JSON document")
	screen._discard()
	for provider in ["Ollama","GGUF","ChatGPT"]:
		await exercise(provider)
		check(screen.pending.get("world")==expected and screen.apply_btn.visible,provider+" matches the ordinary preview")
		screen._discard()
		await exercise(provider,true)
		check(not screen.pending and not screen.apply_btn.visible,provider+" rejects valid JSON without a final record")
	await single({"error":{"code":"rate_limit_exceeded","message":"private"}},true,"429 Too Many Requests")
	check(not screen.pending and "429" in screen.info.get_parsed_text() and "private" not in screen.info.get_parsed_text(),"Cloud HTTP error stays sanitized")
	check(screen.db.world==before and FileAccess.get_sha256(path)==revision,"No edit before Apply")
	screen.free()
	server.stop()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	print("Model streaming · %d checks, %d failures"%[checks,failures])
	quit(int(failures>0))
