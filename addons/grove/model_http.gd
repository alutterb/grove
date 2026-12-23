@tool
extends RefCounted
## Provider requests. Keep HTTPRequest's result format for HTTP diagnostics.
## Only inference with a reader needs incremental access to the response body.

const DEFAULT_STREAM_IDLE_MS := 600000 # 10 min idle limit (covers quiet max thinking, bounds silent hangs)
var _cancelled=false
var _inflight := []
var _next_handle := {}
var stream_idle_ms := DEFAULT_STREAM_IDLE_MS
static var _json_ctrl_re: RegEx

# RFC 8259 JSON body serializer for every provider request.
# Godot's JSON.stringify leaves control chars (< 32, 127) raw and emits
# non-standard \v for U+000B, which strict JSON parsers reject with HTTP 400.
static func json_body(value:Variant) -> String:
	var raw := JSON.stringify(value)
	if _json_ctrl_re == null:
		_json_ctrl_re = RegEx.create_from_string("\\\\+v|[\\x01-\\x1f\\x7f]")
	var matches := _json_ctrl_re.search_all(raw)
	if matches.is_empty():
		return raw
	var parts := PackedStringArray()
	var pos := 0
	for m in matches:
		var start := m.get_start()
		var end := m.get_end()
		if start > pos:
			parts.append(raw.substr(pos, start - pos))
		var tok := m.get_string()
		if tok.ends_with("v") and tok.begins_with("\\"):
			var bs := tok.length() - 1
			if bs % 2 == 1:
				parts.append("\\".repeat(bs - 1) + "\\u000b")
			else:
				parts.append(tok)
		else:
			parts.append("\\u%04x" % tok.unicode_at(0))
		pos = end
	if pos < raw.length():
		parts.append(raw.substr(pos))
	return "".join(parts)

func cancel_handle(handle:Dictionary):
	if handle.is_empty(): return
	handle.cancelled = true
	var client = handle.get("buffered")
	if is_instance_valid(client):
		# HTTPRequest.cancel_request() does not wake the suspended caller.
		client.cancel_request()
		client.request_completed.emit(HTTPRequest.RESULT_CONNECTION_ERROR,0,PackedStringArray(),PackedByteArray())

func cancel_request():
	_cancelled=true
	for handle in _inflight.duplicate():
		if handle.get("shared",false): cancel_handle(handle)

func request(node:Node, url:String, headers:PackedStringArray, payload:String, timeout:int, limit:int, reader=null) -> Array:
	var handle := _next_handle
	_next_handle = {}
	if handle.is_empty():
		_cancelled = false
		handle = {"cancelled":false,"buffered":null,"shared":true}
	else:
		handle.buffered = null
	_inflight.append(handle)
	var reply:Array
	if reader:
		reply = await _stream(node,url,headers,payload,timeout,limit,reader.line,handle)
	else:
		var client := HTTPRequest.new()
		client.max_redirects = 0
		client.timeout = timeout
		client.body_size_limit = limit
		node.add_child(client)
		var method := HTTPClient.METHOD_GET if payload.is_empty() else HTTPClient.METHOD_POST
		if handle.get("cancelled",false) or client.request(url,headers,method,payload)!=OK:
			client.queue_free()
			_inflight.erase(handle)
			return [HTTPRequest.RESULT_CONNECTION_ERROR]
		handle.buffered = client
		reply = await client.request_completed
		handle.buffered = null
		client.queue_free()
	_inflight.erase(handle)
	return reply

static func _lines(pending:PackedByteArray, chunk:PackedByteArray, on_line:Callable):
	# A network read can end inside a UTF-8 code point, a CRLF or a JSON value.
	var start := 0
	var end := chunk.find(10)
	while end >= 0:
		pending.append_array(chunk.slice(start,end))
		on_line.call(pending.get_string_from_utf8().trim_suffix("\r"))
		pending.clear()
		start = end+1
		end = chunk.find(10,start)
	pending.append_array(chunk.slice(start))

func _stream(node:Node, url:String, headers:PackedStringArray, payload:String, timeout:int, limit:int, on_line:Callable, handle:Dictionary={}) -> Array:
	# Callers only supply Grove's fixed provider URLs. Never follow redirects.
	var parts := url.split("/",true,3)
	var host := parts[2].split(":")
	var tls := TLSOptions.client() if parts[0]=="https:" else null
	var port := host[1].to_int() if host.size()>1 else (443 if tls else 80)
	var client := HTTPClient.new()
	var failure := [HTTPRequest.RESULT_CONNECTION_ERROR,0]
	if client.connect_to_host(host[0],port,tls)!=OK: return [HTTPRequest.RESULT_CANT_CONNECT]
	var started := Time.get_ticks_msec()
	var last_activity := started
	var idle_ms := int(handle.get("idle_timeout_ms", stream_idle_ms))
	var sent := false
	var status := 0
	var streaming := false
	var fields := PackedStringArray()
	var body := PackedByteArray()
	var pending := PackedByteArray()
	var received := 0
	while is_instance_valid(node) and node.is_inside_tree():
		if handle.get("cancelled",false) or (_cancelled and handle.get("shared",false)):
			client.close()
			return failure
		var now := Time.get_ticks_msec()
		if timeout>0 and now-started>=timeout*1000:
			client.close()
			return [HTTPRequest.RESULT_TIMEOUT,status]
		if idle_ms>0 and now-last_activity>=idle_ms:
			client.close()
			return [HTTPRequest.RESULT_CONNECTION_ERROR,status]
		if client.poll()!=OK:
			match client.get_status():
				HTTPClient.STATUS_CANT_RESOLVE: return [HTTPRequest.RESULT_CANT_RESOLVE]
				HTTPClient.STATUS_CANT_CONNECT: return [HTTPRequest.RESULT_CANT_CONNECT]
				HTTPClient.STATUS_TLS_HANDSHAKE_ERROR: return [HTTPRequest.RESULT_TLS_HANDSHAKE_ERROR]
			return failure
		if client.get_status()==HTTPClient.STATUS_CONNECTED and not sent:
			if client.request(HTTPClient.METHOD_POST,"/"+parts[3],headers,payload)!=OK: return failure
			sent = true
			last_activity = Time.get_ticks_msec()
		if not status and client.has_response():
			status = client.get_response_code()
			failure[1] = status
			fields = client.get_response_headers()
			last_activity = Time.get_ticks_msec()
			streaming = status==200
			# Older local servers can ignore stream=true and send a single JSON document.
			for field in fields:
				if field.to_lower().begins_with("content-type:"):
					var mime := field.get_slice(":",1).get_slice(";",0).strip_edges().to_lower()
					if mime=="application/json": streaming = false
			if limit>=0 and client.get_response_body_length()>limit:
				return [HTTPRequest.RESULT_BODY_SIZE_LIMIT_EXCEEDED,status]
		# Drain small token chunks together, yielding regularly for the editor.
		var budget := 65536
		while client.get_status()==HTTPClient.STATUS_BODY and budget>0:
			var chunk := client.read_response_body_chunk()
			if chunk.is_empty(): break
			last_activity = Time.get_ticks_msec()
			received += chunk.size()
			if limit>=0 and received>limit: return [HTTPRequest.RESULT_BODY_SIZE_LIMIT_EXCEEDED,status]
			budget -= chunk.size()
			if streaming: _lines(pending,chunk,on_line)
			else: body.append_array(chunk)
		match client.get_status():
			HTTPClient.STATUS_CONNECTED:
				if status:
					if not pending.is_empty(): on_line.call(pending.get_string_from_utf8().trim_suffix("\r"))
					return [HTTPRequest.RESULT_SUCCESS,status,fields,body]
			HTTPClient.STATUS_RESOLVING, HTTPClient.STATUS_CONNECTING, HTTPClient.STATUS_REQUESTING, HTTPClient.STATUS_BODY:
				pass
			_: return failure
		await node.get_tree().process_frame
	return failure
