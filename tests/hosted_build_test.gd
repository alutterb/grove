extends "res://tests/model_stream_test.gd"
## Both Studio entry points run through the ChatGPT adapter and a loopback
## Responses endpoint. The scale run waits past the old 150-second deadline.
## A new game asks for replies of about 100 ops. When ChatGPT ends a reply
## early, Grove keeps the edits it finished and continues, or stops if there
## are none.
const Island = preload("res://tests/game_prompt_test.gd")
const TURNS = 32
const HEADER = "HTTP/1.1 200 OK\r\nContent-Type: text/event-stream\r\n"
var continuation = "Keep going. ".repeat(200)+"Finish the descent."

func run():
	var path = "user://hosted-build.json"
	if not await start_provider(Store.blank(),path): return
	screen.size = Vector2(1280,800)
	var plan = screen.model.plan_account
	plan.enabled = true
	plan.selected = "gpt-6.3-astra"
	plan.catalog = [{"slug":plan.selected}]
	screen._set_ai("chatgpt",plan.selected,"max")
	await cancel_build("renew")
	await cancel_build("headers")
	await cancel_build("thinking")
	await cancel_build("edits")
	await cancel_build("between")
	await build(false)
	screen.file_menu.get_popup().id_pressed.emit(61)
	await cancel_build("between")
	await cancel_build("edits")
	await build(true)
	await cut_reply(0)
	await cut_reply(1)
	await cut_and_continue()
	screen.free()
	server.stop()
	print("Hosted builds · %d checks, %d failures"%[checks,failures])
	quit(int(failures>0))

func send(peer,raw:String):
	chunk(peer,delta("ChatGPT",raw).to_utf8_buffer())
	chunk(peer,terminal("ChatGPT",raw).to_utf8_buffer())
	peer.put_data("0\r\n\r\n".to_ascii_buffer())

func cancel_build(stage:String):
	var plan = screen.model.plan_account
	var calls = plan._transport.urls.size()
	if stage=="renew":
		plan._until = 0
		plan._refresh = "fixture"
	screen.input.text = Island.REQUEST
	screen._submit()
	var peer
	if stage=="renew":
		for frame in 300:
			await process_frame
			if server.is_connection_available():
				peer = server.take_connection()
				break
		check(plan._transport.urls.back()==P.TOKEN,"Wait for account renewal")
	else:
		peer = await connection(true)
	if not check(peer!=null,"Waiting at "+stage): return
	check(plan._transport.bounds.back()==[0,-1],"No hosted request deadline or byte cap at "+stage)
	if stage not in ["headers","renew"]:
		peer.put_data((HEADER+"Transfer-Encoding: chunked\r\n\r\n").to_ascii_buffer())
		if stage=="between":
			send(peer,JSON.stringify({"ops":Island.GAME.ops,"next":"Build the next floor."}))
			for frame in 120:
				await process_frame
				if not screen.model._busy: break
			check(screen.busy and not screen.model._busy,"Between two replies")
		elif stage=="thinking":
			chunk(peer,thinking_chunk("ChatGPT","Checking the descent.").to_utf8_buffer())
			await displayed("Thinking\nChecking the descent.","Cancel during silent thinking")
		else:
			chunk(peer,delta("ChatGPT",'{"ops":[{"op":"project","value":{"title":"Island"}}').to_utf8_buffer())
			await displayed("Edits\nName the game Island","Cancel with an unfinished plan")
	check(screen.cancel_plan.visible and not screen.cancel_plan.disabled,"Cancel available at "+stage)
	screen.cancel_plan.pressed.emit()
	await completed()
	peer.disconnect_from_host()
	plan._until = int(Time.get_unix_time_from_system())+600
	check(plan._transport.urls.size()==calls+1,"Cancel sends no further request at "+stage)
	if stage=="between":
		check(screen.pending.get("world",{}).get("title")=="The Lattices","Keep completed reply")
		check("Cancelled after reply 1" in screen.info.get_parsed_text(),"Explain the partial build")
		screen._discard()
	else:
		check(not screen.pending,"No unfinished edits at "+stage)

func pane():
	for frame in 4: await process_frame
	var split = screen.live_reply.get_parent()
	if not check(split is HSplitContainer,"Live reply beside the workspace"): return
	var width = screen.live_reply.size.x
	check(width>250 and screen.live_reply.size.y>400,"Room for the live stream")
	split.split_offset += 80
	for frame in 4: await process_frame
	var area = screen.live_reply.get_global_rect()
	check(area.size.x<width,"Moving the divider resizes the pane")
	for control in [screen.cancel_plan,screen.note]:
		check(control.is_visible_in_tree() and not area.intersects(control.get_global_rect()),"Keep build controls clear")
	split.split_offset -= 80

func build(fresh:bool):
	var prompt = Island.REQUEST
	if not fresh: prompt += " Add a relic to each floor.".repeat(700)
	screen.input.text = prompt
	screen._submit()
	for i in TURNS:
		var peer = await connection(true)
		if not peer: return
		var query = sent.input[0].content
		check(sent.model=="gpt-6.3-astra" and sent.reasoning.effort=="max","Astra at max effort")
		check(query.ends_with(prompt) and ("Build the whole game" in query)==fresh,"Uncut request for this entry point")
		check(("about 100 ops each" in query)==fresh,"Ask only a new game for replies of about 100 ops")
		if i==TURNS-1:
			check(continuation in query and "Relic 0" in query and "Relic 2050" in query,"Keep both ends of the index and continuation note")
		if i==TURNS-2:
			await large_reply(peer,fresh)
		else:
			peer.put_data((HEADER+"Transfer-Encoding: chunked\r\n\r\n").to_ascii_buffer())
			var doc = {"ops":[{"op":"project","value":{"title":"Island %d"%i}}]}
			if i==0:
				doc.ops = Island.GAME.ops
				chunk(peer,thinking_chunk("ChatGPT","Planning the island.").to_utf8_buffer())
				chunk(peer,'data: {"type":"response.web_search_call.in_progress","item_id":"ws1"}\n\n'.to_utf8_buffer())
				await displayed("Thinking\nPlanning the island.\nTool · web search","Thinking and tool activity")
				await pane()
				if fresh:
					var silence = 152000 if "--large" in OS.get_cmdline_user_args() else 1100
					var until = Time.get_ticks_msec()+silence
					while screen.busy and Time.get_ticks_msec()<until:
						OS.delay_msec(25)
						await process_frame
					if not check(screen.busy,"Keep the connection open without keepalives"): return
			if i<TURNS-1: doc.next = "Continue."
			send(peer,JSON.stringify(doc))
		for frame in 600:
			await process_frame
			if not screen.busy or server.is_connection_available(): break
		peer.disconnect_from_host()
		if not screen.busy: break
	await completed()
	var draft = screen.pending.get("world",{})
	check(draft.get("title")=="Island 31" and draft.get("items",{}).size()==2051,"Finish all replies. "+screen.info.get_parsed_text().left(300))
	check(draft.get("actors",{}).has("mei") and draft.get("goals",{}).has("descend"),"Keep the cast and goal")
	if screen.pending: screen._discard()

func large_reply(peer,chunked:bool):
	var ops = []
	for i in 2051:
		var item = {"name":"Relic %d"%i,"kind":"misc","description":"The lattice. ".repeat(156)}
		ops.append({"op":"put","table":"items","id":"relic_%d"%i,"value":item})
	var raw = JSON.stringify({"ops":ops,"next":continuation})
	var rows = PackedStringArray()
	for pos in range(0,raw.length(),16384):
		rows.append(delta("ChatGPT",raw.substr(pos,16384)))
	rows.append(terminal("ChatGPT",raw))
	var bytes = "".join(rows).to_utf8_buffer()
	check(raw.length()>4194304,"More than 4 MiB of edits before SSE framing")
	var framing = "Transfer-Encoding: chunked" if chunked else "Content-Length: %d"%bytes.size()
	peer.put_data((HEADER+framing+"\r\n\r\n").to_ascii_buffer())
	for pos in range(0,bytes.size(),16384):
		if not screen.busy: return
		var part = bytes.slice(pos,pos+16384)
		if chunked: chunk(peer,part)
		else: peer.put_data(part)
		await process_frame
		if pos==65536:
			for frame in 60:
				if "Add Relic 0" in screen.live_reply.get_parsed_text(): break
				await process_frame
			check("Add Relic 0" in screen.live_reply.get_parsed_text(),"Edits arrive before the large reply finishes")
	if chunked: peer.put_data("0\r\n\r\n".to_ascii_buffer())

# Live, ChatGPT ended a whole-game reply mid-answer: reasoning, keepalives and
# text, then the end of the chunked body with no final event.
func cut_reply(after:int):
	var plan = screen.model.plan_account
	var calls = plan._transport.urls.size()
	screen.input.text = Island.REQUEST
	screen._submit()
	var peer = await connection(true)
	if not peer: return
	check("Build the whole game" in sent.input[0].content,"Draft a new game")
	if after:
		peer.put_data((HEADER+"Transfer-Encoding: chunked\r\n\r\n").to_ascii_buffer())
		send(peer,JSON.stringify({"ops":Island.GAME.ops,"next":"Build the next floor."}))
		var first = peer
		peer = await connection(true)
		first.disconnect_from_host()
		if not peer: return
	peer.put_data((HEADER+"Transfer-Encoding: chunked\r\n\r\n").to_ascii_buffer())
	var created = 'event: response.created\ndata: {"type":"response.created","response":{"status":"in_progress"}}\n\n'
	for event in [created,thinking_chunk("ChatGPT","Planning a single reply."),": keep-alive\n\n",delta("ChatGPT",'{"ops":[{"op":"project","value":{"title":"Island"}}')]:
		chunk(peer,event.to_utf8_buffer())
	peer.put_data("0\r\n\r\n".to_ascii_buffer())
	await completed()
	peer.disconnect_from_host()
	var shown = screen.info.get_parsed_text()
	check(plan._transport.urls.size()==calls+1+after,"No retry after reply %d ends early"%(after+1))
	if after:
		check(screen.pending.get("world",{}).get("title")=="The Lattices","Keep the reply before the cut one")
		check("Reply 2 failed: ChatGPT stopped before finishing the reply." in shown,"Name the cut reply. "+shown.left(300))
		screen._discard()
	else:
		check(not screen.pending and "ChatGPT stopped before finishing the reply." in shown,"A cut first reply changes nothing. "+shown.left(300))
		check(screen.input.text==Island.REQUEST,"Keep the prompt after a cut first reply")

# The host comes before its dialogue, so only the title and the zone pass the
# checks. The next reply continues from those two edits.
func cut_and_continue():
	var plan = screen.model.plan_account
	var calls = plan._transport.urls.size()
	screen.input.text = Island.REQUEST
	screen._submit()
	var peer = await connection(true)
	if not peer: return
	var ops = Island.GAME.ops
	var partial = '{"ops":['+JSON.stringify(ops[0])+","+JSON.stringify(ops[1])+","+JSON.stringify(ops[3])+',{"op":"put","table":"dialogue","id":"host_in'
	peer.put_data((HEADER+"Transfer-Encoding: chunked\r\n\r\n").to_ascii_buffer())
	chunk(peer,delta("ChatGPT",partial).to_utf8_buffer())
	peer.put_data("0\r\n\r\n".to_ascii_buffer())
	var first = peer
	peer = await connection(true)
	first.disconnect_from_host()
	if not peer: return
	var query = sent.input[0].content
	check("Grove kept its first 2 edits. Continue from there." in query,"Ask the next reply to continue")
	check('"lattice_gate"' in query and '"actors","host"' not in query,"Index only the edits Grove kept")
	peer.put_data((HEADER+"Transfer-Encoding: chunked\r\n\r\n").to_ascii_buffer())
	send(peer,JSON.stringify({"ops":ops.slice(2)}))
	await completed()
	peer.disconnect_from_host()
	var draft = screen.pending.get("world",{})
	check(draft.get("title")=="The Lattices" and draft.get("actors",{}).has("host") and draft.get("goals",{}).has("descend"),"Finish the game after a cut reply")
	check("ChatGPT ended reply 1 before it finished. Grove kept 2 finished edits and continued." in screen.info.get_parsed_text(),"Say what Grove kept. "+screen.info.get_parsed_text().left(300))
	check(plan._transport.urls.size()==calls+2,"Continue without sending the cut reply again")
	screen._discard()
