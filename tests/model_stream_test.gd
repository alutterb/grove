extends SceneTree
## A loopback provider holds each HTTP chunk until the editor renders the readable view.
const Studio = preload("res://addons/grove/studio.gd")
const Store = Studio.Store
const P = preload("res://addons/grove/plan_protocol.gd")
const FIRST = '{"text":"Café'
const LAST = ' [b]open[/b]"}'
const RAW = FIRST + LAST
const EDIT_FIRST = 'Edits\nSet Sign text to "Café"'
const EDIT_LAST = 'Edits\nSet Sign text to "Café [b]open[/b]"'
# The effort AI setup saves for each provider. The GGUF bridge has no effort control.
const EFFORT = {"ChatGPT":"high","Claude":"xhigh","Gemini":"minimal","Ollama":"low","GGUF":""}

# Route only these test instances to loopback. Providers still build and
# handle their own requests, including ChatGPT status and event checks.
class Loopback extends "res://addons/grove/model_http.gd":
	var base:String
	var urls = []
	var bounds = []
	func request(node:Node,url:String,headers:PackedStringArray,payload:String,timeout:int,limit:int,reader=null) -> Array:
		urls.append(url)
		bounds.append([timeout,limit])
		if url.ends_with("/api/tags"):
			return [HTTPRequest.RESULT_SUCCESS,200,[],'{"models":[{"name":"test"}]}'.to_utf8_buffer()]
		var path = "/responses" if url.ends_with("/responses") else "/api/"+url.get_file()
		return await super.request(node,base+path,headers,payload,timeout,limit,reader)

var server = TCPServer.new()
var screen = Studio.new()
var checks = 0
var failures = 0
var sent = {}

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
		sent = body
		check(body.get("stream")==stream,"Requested streaming only with an active listener")
		if parts[0].begins_with("POST /responses "):
			check("Accept: text/event-stream" in parts[0] and body.store==false,"Responses stream without storage")
		else:
			check("X-Grove-Client: editor" in parts[0] and "authorization:" not in parts[0].to_lower(),"Local request headers")
		peer.set_no_delay(true)
		return peer
	check(false,"Received model request")
	return null

# Reads the effort from the field each provider documents.
func effort_sent(provider:String):
	match provider:
		"ChatGPT": return sent.get("reasoning",{}).get("effort","")
		"Claude", "Gemini": return sent.get("effort","")
		"Ollama": return sent.get("think","")
	return "" if not sent.has("effort") and not sent.has("think") else "unexpected"

func chunk(peer,bytes:PackedByteArray):
	peer.put_data(("%x\r\n"%bytes.size()).to_ascii_buffer()+bytes+"\r\n".to_ascii_buffer())

func delta(provider:String,text:String) -> String:
	match provider:
		"ChatGPT": return "event: response.output_text.delta\r\ndata: "+JSON.stringify({"type":"response.output_text.delta","delta":text})+"\r\n\r\n"
		"GGUF", "Claude", "Gemini": return JSON.stringify({"delta":text})+"\n"
	return JSON.stringify({"message":{"content":text},"done":false})+"\n"

func thinking_chunk(provider:String,text:String,second_part:=false) -> String:
	match provider:
		"ChatGPT":
			var prefix = 'event: response.reasoning_summary_part.added\r\ndata: {"type":"response.reasoning_summary_part.added","summary_index":1}\r\n\r\n' if second_part else ""
			return prefix+"event: response.reasoning_summary_text.delta\r\ndata: "+JSON.stringify({"type":"response.reasoning_summary_text.delta","delta":text})+"\r\n\r\n"
		"GGUF", "Claude", "Gemini": return JSON.stringify({"thinking":text})+"\n"
	return JSON.stringify({"message":{"role":"assistant","thinking":text},"done":false})+"\n"

func terminal(provider:String,raw:=RAW,with_reasoning:=false) -> String:
	match provider:
		"ChatGPT":
			var output = []
			if with_reasoning:
				output.append({"type":"reasoning","summary":[{"type":"summary_text","text":"checked"}]})
				output.append({"type":"message","phase":"commentary","content":[{"type":"output_text","text":"Checking the sign."}]})
			output.append({"type":"message","content":[{"type":"output_text","text":raw}]})
			var full = {"status":"completed","output":output}
			return "data: "+JSON.stringify({"type":"response.completed","response":full})+"\n\ndata: [DONE]\n\n"
		"GGUF", "Claude", "Gemini": return JSON.stringify({"raw":raw})+"\n"
	return '{"message":{"content":""},"done":true}\n'

func displayed(expected:String,label:String,previous:Dictionary={}):
	for frame in 120:
		await process_frame
		if screen.live_reply.visible and screen.live_reply.get_parsed_text()==expected: break
	var shown = screen.live_reply.get_parsed_text()
	check(screen.live_reply.visible and shown==expected,label+" (got: "+shown+")")
	check("{" not in shown and '"text"' not in shown,label+" never shows raw JSON")
	if previous:
		check(screen.busy and is_same(screen.pending,previous) and screen.apply_btn.disabled,label+" keeps the prior preview locked")
	else:
		check(screen.busy and screen.pending.is_empty() and not screen.apply_btn.visible,label+" cannot apply partial text")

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
		"ChatGPT": screen._set_ai("chatgpt","test",EFFORT.ChatGPT)
		"GGUF": screen._set_ai("gguf","test.gguf")
		"Claude": screen._set_ai("claude","claude-opus-5-5",EFFORT.Claude)
		"Gemini": screen._set_ai("gemini","gemini-helium",EFFORT.Gemini)
		_: screen._set_ai("ollama","test",EFFORT.Ollama)

func exercise(provider:String,interrupted=false):
	configure(provider)
	var previous = screen.pending
	var last = LAST
	var edit = EDIT_LAST
	if previous:
		screen.revision.button.pressed.emit()
		screen.revision.text = "Change open to closed."
		screen.revision.text_submitted.emit(screen.revision.text)
		last = LAST.replace("open","closed")
		edit = EDIT_LAST.replace("open","closed")
	else:
		screen._submit()
	var peer = await connection(true)
	if not peer: return
	check(effort_sent(provider)==EFFORT[provider],provider+(" revision" if previous else "")+" sends the saved effort")
	var kind = "text/event-stream" if provider=="ChatGPT" else "application/x-ndjson"
	peer.put_data(("HTTP/1.1 200 OK\r\nContent-Type: "+kind+"\r\nTransfer-Encoding: chunked\r\n\r\n").to_ascii_buffer())
	if provider in ["Claude","Gemini","Ollama","GGUF"]:
		check(screen.model._transport.bounds.back()==[0,-1],provider+" has no inference deadline or byte limit")
	if provider=="Ollama":
		check(not sent.get("options",{}).has("num_predict"),"Ollama omits the 4096-token num_predict cap")
	if provider in ["Claude","Gemini"]:
		var route = "/api/"+provider.to_lower()+"/plan"
		check(screen.model._transport.urls.back()==screen.model.BRIDGE+route and sent.get("model")==screen.ai_model and sent.get("system"),provider+" plans through the bridge")
		check(("Waiting for "+provider) in screen.note.text,provider+" names the provider while waiting")
	var first = delta(provider,FIRST).to_utf8_buffer()
	var split = first.find(0xc3)+1 # inside é
	chunk(peer,first.slice(0,split))
	await process_frame
	chunk(peer,first.slice(split))
	await displayed(EDIT_FIRST,provider+" first edit without Thinking",previous)
	chunk(peer,delta(provider,last).to_utf8_buffer())
	await displayed(edit,provider+" final edit without Thinking",previous)
	if interrupted:
		peer.put_data("0\r\n\r\n".to_ascii_buffer())
		var first_peer = peer
		peer = await connection(true)
		first_peer.disconnect_from_host()
		if not peer: return
		check("problems" in str(sent) and is_same(screen.pending,previous),provider+" corrects before preview")
		peer.put_data(("HTTP/1.1 200 OK\r\nContent-Type: "+kind+"\r\nTransfer-Encoding: chunked\r\n\r\n").to_ascii_buffer())
		chunk(peer,delta(provider,FIRST+last).to_utf8_buffer())
	chunk(peer,terminal(provider,FIRST+last).to_utf8_buffer())
	peer.put_data("0\r\n\r\n".to_ascii_buffer())
	await completed()
	peer.disconnect_from_host()

func exercise_thinking(provider:String,expected_world:Dictionary,effort:=""):
	configure(provider)
	if effort: screen.model.effort = effort
	screen._submit()
	var peer = await connection(true)
	if not peer: return
	check(effort_sent(provider)==(effort if effort else EFFORT[provider]),provider+" Thinking request sends its effort")
	var kind = "text/event-stream" if provider=="ChatGPT" else "application/x-ndjson"
	peer.put_data(("HTTP/1.1 200 OK\r\nContent-Type: "+kind+"\r\nTransfer-Encoding: chunked\r\n\r\n").to_ascii_buffer())
	chunk(peer,thinking_chunk(provider,"Check [b]sign[/b] wording.").to_utf8_buffer())
	await displayed("Thinking\nCheck [b]sign[/b] wording.",provider+" shows Thinking alone first")
	var expected_thought = "Check [b]sign[/b] wording."
	if provider=="ChatGPT":
		chunk(peer,thinking_chunk(provider,"Keep the accent.",true).to_utf8_buffer())
		await displayed("Thinking\nCheck [b]sign[/b] wording.\nKeep the accent.",provider+" separates summary parts")
		chunk(peer,'data: {"type":"response.output_item.added","item":{"type":"message","id":"progress","phase":"commentary"}}\n\n'.to_utf8_buffer())
		chunk(peer,'data: {"type":"response.output_text.delta","item_id":"progress","delta":"Checking the sign."}\n\n'.to_utf8_buffer())
		expected_thought += "\nKeep the accent.\nChecking the sign."
		await displayed("Thinking\n"+expected_thought,"Interim messages stay out of the JSON reply")
	chunk(peer,delta(provider,FIRST).to_utf8_buffer())
	await displayed("Thinking\n"+expected_thought+"\n\n"+EDIT_FIRST,provider+" shows Thinking and partial Edit")
	chunk(peer,delta(provider,LAST).to_utf8_buffer())
	await displayed("Thinking\n"+expected_thought+"\n\n"+EDIT_LAST,provider+" updates Edit while keeping Thinking")
	chunk(peer,terminal(provider,RAW,provider=="ChatGPT").to_utf8_buffer())
	peer.put_data("0\r\n\r\n".to_ascii_buffer())
	await completed()
	peer.disconnect_from_host()
	check(screen.pending.get("world")==expected_world and screen.apply_btn.visible,provider+" thinking never enters the proposal")
	screen._discard()

func exercise_room_and_ops():
	configure("ChatGPT")
	screen._select("props","box")
	screen.input.text = "@structures Turn this cube into an observatory named Stargazer with a star chart table and a stool."
	screen._submit()
	var peer = await connection(true)
	if not peer: return
	peer.put_data("HTTP/1.1 200 OK\r\nContent-Type: text/event-stream\r\nTransfer-Encoding: chunked\r\n\r\n".to_ascii_buffer())
	var part1 = '{"room":{"name":"Stargazer","style":"gallery","width":10,"depth":8,"rise":4,"doors":["front"],'
	var part2 = '"items":[{"kind":"desk","name":"Star chart table"},{"kind":"stool","name":"Stool"}]}}'
	chunk(peer,delta("ChatGPT",part1).to_utf8_buffer())
	await displayed("Edits\nTurn Object 1 into room Stargazer (10 × 8 m, 4 m high)","Room shell streams through shared formatter")
	chunk(peer,delta("ChatGPT",part2).to_utf8_buffer())
	await displayed("Edits\nTurn Object 1 into room Stargazer (10 × 8 m, 4 m high) with Star chart table, Stool","Room furnishings append in live view")
	chunk(peer,terminal("ChatGPT",part1+part2).to_utf8_buffer())
	peer.put_data("0\r\n\r\n".to_ascii_buffer())
	await completed()
	peer.disconnect_from_host()
	check("Turn Object 1 into room Stargazer (10 × 8 m, 4 m high) with Star chart table, Stool" in screen.info.get_parsed_text(),"Live room summary matches final review")
	screen._discard()

	# Multi-op stream (put + patch) via Ollama.
	configure("Ollama")
	screen._select("zones","main")
	screen.input.text = "Add a box named Desk and paint Chair 2 red."
	screen._submit()
	peer = await connection(true)
	if not peer: return
	peer.put_data("HTTP/1.1 200 OK\r\nContent-Type: application/x-ndjson\r\nTransfer-Encoding: chunked\r\n\r\n".to_ascii_buffer())
	var ops1 = '{"ops":[{"op":"put","table":"props","id":"desk","value":{"name":"Desk","zone":"main","kind":"box","pos":[2,2]}},'
	var ops2 = '{"op":"patch","table":"props","id":"chair_2","value":{"color":"#ff4943"}}]}'
	chunk(peer,delta("Ollama",ops1).to_utf8_buffer())
	await displayed("Edits\nAdd Desk","First op streams as Add Desk")
	chunk(peer,delta("Ollama",ops2).to_utf8_buffer())
	await displayed("Edits\nAdd Desk\nColor Chair 2 #ff4943","Second op streams with target name")
	chunk(peer,terminal("Ollama").to_utf8_buffer())
	peer.put_data("0\r\n\r\n".to_ascii_buffer())
	await completed()
	peer.disconnect_from_host()
	check(screen.pending.has("world") and screen.pending.world.props.has("desk") and screen.pending.world.props.chair_2.color=="#ff4943","Multi-op preview applies cleanly")
	screen._discard()

	# Command steps stream via GGUF.
	configure("GGUF")
	screen._select("props","box")
	screen.input.text = "@structures Build a 10 by 8 gallery room named Hall at (0, -8)."
	screen._submit()
	peer = await connection(true)
	if not peer: return
	peer.put_data("HTTP/1.1 200 OK\r\nContent-Type: application/x-ndjson\r\nTransfer-Encoding: chunked\r\n\r\n".to_ascii_buffer())
	var cmd_raw = '{"commands":["Build a 10 by 8 gallery room named Hall at (0, -8)."]}'
	chunk(peer,delta("GGUF",cmd_raw).to_utf8_buffer())
	await displayed("Steps\nBuild a 10 by 8 gallery room named Hall at (0, -8).","Command proposal streams under Steps")
	chunk(peer,terminal("GGUF",cmd_raw).to_utf8_buffer())
	peer.put_data("0\r\n\r\n".to_ascii_buffer())
	await completed()
	peer.disconnect_from_host()
	check(screen.pending.has("world") and screen.pending.world.props.has("hall"),"Command steps produce preview")
	screen._discard()

func cancel_wait(provider:String,partial:bool,stream:=true,thinking_only:=false):
	configure(provider)
	var prompt=screen.input.text
	var previous=screen.pending
	if previous:
		screen.revision.button.pressed.emit()
		screen.revision.text="Change open to closed."
		screen.revision.text_submitted.emit(screen.revision.text)
	else:
		screen._submit()
	var peer=await connection(stream)
	if not peer:return
	check(screen.cancel_plan.visible and not screen.cancel_plan.disabled and "0 s" in screen.note.text,"Can cancel before the first token")
	if partial:
		var kind = "text/event-stream" if provider=="ChatGPT" else "application/x-ndjson"
		peer.put_data(("HTTP/1.1 200 OK\r\nContent-Type: "+kind+"\r\nTransfer-Encoding: chunked\r\n\r\n").to_ascii_buffer())
		if thinking_only:
			chunk(peer,thinking_chunk(provider,"Working out the wording.").to_utf8_buffer())
			await displayed("Thinking\nWorking out the wording.",provider+" cancel during Thinking",previous)
		else:
			chunk(peer,delta(provider,RAW).to_utf8_buffer())
			await displayed(EDIT_LAST,provider+" cancel during Edits",previous)
	screen.request_started-=3000
	for i in 70:await process_frame
	check("0 s" not in screen.note.text and "Waiting for" in screen.note.text,"Elapsed time updates while the provider stalls")
	screen.cancel_plan.pressed.emit()
	await completed()
	if previous:
		check(is_same(screen.pending,previous) and not screen.apply_btn.disabled,"Cancel keeps the last valid preview")
		check(screen.revision.editable and screen.revision.text=="Change open to closed.","Keep the revision note after cancellation")
	else:
		check(screen.input.text==prompt and screen.input.editable and screen.submit_btn.visible and not screen.pending,"Keep the prompt and discard any partial result")
	check(not screen.cancel_plan.visible and screen.request_clock.is_stopped() and "cancelled" in screen.note.text,"Stop the clock on cancellation")
	for i in 60:
		await process_frame
		peer.poll()
		if peer.get_status()!=StreamPeerTCP.STATUS_CONNECTED:break
	check(peer.get_status()!=StreamPeerTCP.STATUS_CONNECTED,"Close the provider connection")
	peer.disconnect_from_host()

func exercise_long_draft():
	var plan = screen.model.plan_account
	plan.enabled = true
	plan.selected = "gpt-6.3-astra"
	plan.catalog = [{"slug":plan.selected}]
	screen._set_ai("chatgpt",plan.selected,"max")
	screen.file_menu.get_popup().id_pressed.emit(61)
	screen.input.text = "Build an island RPG with a treasure collection."
	screen._submit()
	for turn in 2:
		var peer = await connection(true)
		if not peer: return
		check(sent.model==plan.selected and sent.reasoning=={"effort":"max","summary":"auto"},"Ask Astra for a summary at max effort")
		check("at most 64 operations" not in sent.input[0].content,"No hosted edit allowance")
		if turn:
			check("coin_0_63" in sent.input[0].content,"Continuation includes the first reply")
			check("reply 2" in screen.note.text and not screen.live_reply.visible,"Clear the last reply while waiting for the next")
		else:
			screen.request_started -= 3000
			for frame in 70: await process_frame
			check("Waiting for ChatGPT" in screen.note.text and "0 s" not in screen.note.text and "reply 1" in screen.note.text,"Show elapsed time during a silent draft")
		peer.put_data("HTTP/1.1 200 OK\r\nContent-Type: text/event-stream\r\nTransfer-Encoding: chunked\r\n\r\n".to_ascii_buffer())
		if turn==0:
			chunk(peer,thinking_chunk("ChatGPT","Planning the island.").to_utf8_buffer())
			await displayed("Thinking\nPlanning the island.","Reasoning before any edits")
			chunk(peer,'data: {"type":"response.web_search_call.in_progress","item_id":"ws1"}\n\n'.to_utf8_buffer())
			chunk(peer,'data: {"type":"response.web_search_call.searching","item_id":"ws1"}\n\n'.to_utf8_buffer())
			await displayed("Thinking\nPlanning the island.\nTool · web search","Search activity appears once")
			chunk(peer,'data: {"type":"response.output_item.added","item":{"type":"function_call","name":"map_island","arguments":"private"}}\n\n'.to_utf8_buffer())
			await displayed("Thinking\nPlanning the island.\nTool · web search\nTool · map island","Show the tool without its arguments")
		var doc = {"ops":[]}
		if turn==0: doc.next = "Add the remaining coins."
		for i in 64:
			doc.ops.append({"op":"put","table":"items","id":"coin_%d_%d"%[turn,i],"value":{"name":"Coin","kind":"misc"}})
		var raw = JSON.stringify(doc)
		for start in range(0,raw.length(),500):
			chunk(peer,delta("ChatGPT",raw.substr(start,500)).to_utf8_buffer())
		chunk(peer,terminal("ChatGPT",raw).to_utf8_buffer())
		peer.put_data("0\r\n\r\n".to_ascii_buffer())
		for frame in 300:
			await process_frame
			if not screen.busy or server.is_connection_available(): break
		peer.disconnect_from_host()
	await completed()
	check(screen.pending.get("world",{}).get("items",{}).size()==128,"Preview both completed replies")
	check(screen.request_clock.is_stopped(),"Stop timing the completed draft")
	screen._discard()

func exercise_drop_after_completion():
	for provider in EFFORT:
		configure(provider)
		screen._submit()
		var peer = await connection(true)
		if not peer: return
		var mime = "text/event-stream" if provider=="ChatGPT" else "application/x-ndjson"
		peer.put_data(("HTTP/1.1 200 OK\r\nContent-Type: "+mime+"\r\nTransfer-Encoding: chunked\r\n\r\n").to_ascii_buffer())
		chunk(peer,delta(provider,RAW).to_utf8_buffer())
		await displayed(EDIT_LAST,provider+" reply before the drop")
		chunk(peer,terminal(provider).to_utf8_buffer())
		for frame in 5: await process_frame
		peer.disconnect_from_host()
		await completed()
		check(not screen.pending.is_empty() and not server.is_connection_available() and "dropped" not in screen.info.get_parsed_text(),provider+" keeps a finished reply after the connection drops")
		if screen.pending: screen._discard()

func exercise_transport_errors():
	configure("ChatGPT")
	var fake_now = [1000]
	screen.model.clock = func(): return fake_now[0]
	screen.model.advance_wait = func(ms): fake_now[0] += ms
	for failure in ["drop","status"]:
		screen._submit()
		var peer = await connection(true)
		if not peer: return
		var header = "HTTP/1.1 200 OK\r\nContent-Type: text/event-stream\r\n"
		if failure=="status":
			peer.put_data("HTTP/1.1 429 Too Many Requests\r\nTransfer-Encoding: chunked\r\n\r\n".to_ascii_buffer())
			chunk(peer,"private".to_ascii_buffer())
			for frame in 10: await process_frame
			peer.disconnect_from_host()
			peer = await connection(true)
			if not peer: return
			peer.put_data((header+"Transfer-Encoding: chunked\r\n\r\n").to_ascii_buffer())
			chunk(peer,delta("ChatGPT",RAW).to_utf8_buffer())
			chunk(peer,terminal("ChatGPT").to_utf8_buffer())
			peer.put_data("0\r\n\r\n".to_ascii_buffer())
		else:
			peer.put_data((header+"Transfer-Encoding: chunked\r\n\r\n").to_ascii_buffer())
			chunk(peer,delta("ChatGPT",RAW).to_utf8_buffer())
			await displayed(EDIT_LAST,"Partial reply before "+failure)
			peer.disconnect_from_host()
			peer=await connection(true)
			if not peer:return
			check("dropped" in sent.input[0].content and '"kept":[]' in sent.input[0].content,"Report the dropped connection")
			peer.put_data((header+"Transfer-Encoding: chunked\r\n\r\n").to_ascii_buffer())
			chunk(peer,terminal("ChatGPT").to_utf8_buffer())
			peer.put_data("0\r\n\r\n".to_ascii_buffer())
		await completed()
		var message = screen.info.get_parsed_text()
		match failure:
			"drop": check("dropped" in message,"Explain the lost connection")
			"status": check("HTTP 429" in message and "dropped" in message and "private" not in message,"Keep the status when the error body cuts off")
		check(not screen.pending.is_empty(),"A retry after "+failure+" reaches preview")
		if screen.pending: screen._discard()
		peer.disconnect_from_host()
	screen.model.clock = Time.get_ticks_msec
	screen.model.advance_wait = Callable()

func start_provider(world:Dictionary,path:String):
	if not check(server.listen(0,"127.0.0.1")==OK and not Store.export_world(world,path),"Loopback fixture"):
		quit(1)
		return false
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
	return true

func run():
	var path = "user://model-stream-%s.json"%Time.get_ticks_usec()
	var world = Store.blank()
	world.props.sign = {"name":"Sign","kind":"sign","pos":[0,0],"zone":"main"}
	world.props.box = {"name":"Object 1","kind":"box","pos":[4,0],"zone":"main","box_size":[2,2,2]}
	world.props.chair_2 = {"name":"Chair 2","kind":"crate","pos":[-2,0],"zone":"main"}
	if not await start_provider(world,path): return
	screen._select("props","sign")
	var before = screen.db.world.duplicate(true)
	var revision = FileAccess.get_sha256(path)
	configure("Ollama")
	screen.input.text = "@writing Write a line on this sign."
	screen.model.text_delta.disconnect(screen._stream_text)
	await cancel_wait("Ollama",false,false)
	await single({"message":{"content":RAW},"done":true},false)
	var expected = screen.pending.get("world",{})
	check(expected.get("props",{}).get("sign",{}).get("text")=="Café [b]open[/b]","Ordinary preview")
	screen._discard()
	screen.model.text_delta.connect(screen._stream_text)
	await cancel_wait("ChatGPT",false)
	await cancel_wait("ChatGPT",true)
	await cancel_wait("Ollama",true,true,true)
	await cancel_wait("GGUF",true)
	configure("GGUF")
	await single({"raw":RAW},true)
	check(screen.pending.get("world")==expected,"Older bridge ignores stream and returns one JSON document")
	screen._discard()
	for provider in ["Ollama","GGUF","ChatGPT","Claude","Gemini"]:
		await exercise(provider)
		check(screen.pending.get("world")==expected and screen.apply_btn.visible,provider+" matches the ordinary preview")
		screen._carry()
		await exercise(provider)
		check(screen.pending.world.props.sign.text=="Café [b]closed[/b]",provider+" replaces the preview after the final record")
		check(screen.pending.has("uncarried") and screen.pending.world.has("migrations"),provider+" preserves the save compatibility choice")
		var revised = screen.pending
		await exercise(provider,true)
		check(screen.pending.world==revised.world and not screen.apply_btn.disabled,provider+" corrected revision")
		screen._discard()
		await exercise(provider,true)
		check(screen.pending.world==expected and screen.apply_btn.visible,provider+" previews corrected response")
		screen._discard()
	await exercise("ChatGPT")
	await cancel_wait("ChatGPT",true,true,true)
	screen._discard()
	for provider in ["Ollama","ChatGPT","GGUF","Claude","Gemini"]:
		await exercise_thinking(provider,expected)
	# The level only changes the request. Thinking streams the same at both ends of each range.
	for pair in [["ChatGPT","none"],["ChatGPT","max"],["Claude","low"],["Claude","max"],["Gemini","xhigh"],["Ollama","high"]]:
		await exercise_thinking(pair[0],expected,pair[1])
	await exercise_room_and_ops()
	configure("ChatGPT")
	screen._select("props","sign")
	screen.input.text = "@writing Write a line on this sign."
	await single({"error":{"code":"usage_limit_reached","message":"private"}},true,"429 Too Many Requests")
	check(not screen.pending and "429" in screen.info.get_parsed_text() and "private" not in screen.info.get_parsed_text(),"Cloud HTTP error stays sanitized")
	# A temporary rate-limit 429 retries and recovers without leaking provider text.
	var fake_now = [1000]
	screen.model.clock = func(): return fake_now[0]
	screen.model.advance_wait = func(ms): fake_now[0] += ms
	screen._submit()
	var rl_peer = await connection(true)
	if rl_peer:
		var rl_body = JSON.stringify({"error":{"code":"rate_limit_exceeded","message":"private"}}).to_utf8_buffer()
		rl_peer.put_data(("HTTP/1.1 429 Too Many Requests\r\nContent-Type: application/json\r\nContent-Length: %d\r\n\r\n"%rl_body.size()).to_ascii_buffer()+rl_body)
		var retry_peer = await connection(true)
		rl_peer.disconnect_from_host()
		if retry_peer:
			retry_peer.put_data("HTTP/1.1 200 OK\r\nContent-Type: text/event-stream\r\nTransfer-Encoding: chunked\r\n\r\n".to_ascii_buffer())
			chunk(retry_peer,delta("ChatGPT",RAW).to_utf8_buffer())
			chunk(retry_peer,terminal("ChatGPT").to_utf8_buffer())
			retry_peer.put_data("0\r\n\r\n".to_ascii_buffer())
			await completed()
			retry_peer.disconnect_from_host()
	screen.model.clock = Time.get_ticks_msec
	screen.model.advance_wait = Callable()
	check(screen.pending.get("world")==expected and "private" not in screen.info.get_parsed_text(),"Temporary 429 retries and recovers cleanly")
	if screen.pending: screen._discard()
	await exercise_drop_after_completion()
	await exercise_transport_errors()
	await exercise_long_draft()
	check(screen.db.world==before and FileAccess.get_sha256(path)==revision,"No edit before Apply")
	screen.free()
	server.stop()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	print("Model streaming · %d checks, %d failures"%[checks,failures])
	quit(int(failures>0))
