@tool
extends RefCounted
## Provider requests. Keep HTTPRequest's result format for HTTP diagnostics.
## Only inference with a reader needs incremental access to the response body.

var _buffered:HTTPRequest
var _cancelled=false
var _inflight := []
var _next_handle := {}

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
		cancel_handle(handle)
	if is_instance_valid(_buffered):
		_buffered.cancel_request()
		_buffered.request_completed.emit(HTTPRequest.RESULT_CONNECTION_ERROR,0,PackedStringArray(),PackedByteArray())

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
		if handle.get("shared",false): _buffered = client
		reply = await client.request_completed
		handle.buffered = null
		if _buffered == client: _buffered = null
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
	var sent := false
	var status := 0
	var streaming := false
	var fields := PackedStringArray()
	var body := PackedByteArray()
	var pending := PackedByteArray()
	var received := 0
	while is_instance_valid(node) and node.is_inside_tree():
		if handle.get("cancelled",false) or (_cancelled and handle.get("shared",true)):
			client.close()
			return failure
		if timeout>0 and Time.get_ticks_msec()-started>=timeout*1000: return [HTTPRequest.RESULT_TIMEOUT,status]
		if client.poll()!=OK:
			match client.get_status():
				HTTPClient.STATUS_CANT_RESOLVE: return [HTTPRequest.RESULT_CANT_RESOLVE]
				HTTPClient.STATUS_CANT_CONNECT: return [HTTPRequest.RESULT_CANT_CONNECT]
				HTTPClient.STATUS_TLS_HANDSHAKE_ERROR: return [HTTPRequest.RESULT_TLS_HANDSHAKE_ERROR]
			return failure
		if client.get_status()==HTTPClient.STATUS_CONNECTED and not sent:
			if client.request(HTTPClient.METHOD_POST,"/"+parts[3],headers,payload)!=OK: return failure
			sent = true
		if not status and client.has_response():
			status = client.get_response_code()
			failure[1] = status
			fields = client.get_response_headers()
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
