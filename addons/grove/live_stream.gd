@tool
extends RefCounted
## Format streamed thinking and partial edits for display only.
## The model adapter receives and validates the entire reply.
const Review = preload("res://addons/grove/change_review.gd")
const COLOR_SOFT = "#a2b5be"
const COLOR_MINT = "#87e4c2"
const COLOR_TEXT = "#edf3f1"

var _label:RichTextLabel
var _problems := PackedStringArray()
var _visual := PackedStringArray()
var _wait := ""
var _thinking := ""
var _raw := ""
var _edits := PackedStringArray()
var _done := false
var _before:Dictionary = {}
var _focus:Dictionary = {}

func attach(label:RichTextLabel):
	_label = label
	_label.bbcode_enabled = true
	_label.custom_minimum_size.y = 68
	_label.add_theme_font_size_override("normal_font_size",13)
	_label.add_theme_color_override("default_color",Color(COLOR_TEXT))
	_label.add_theme_constant_override("line_separation",2)
	var style := StyleBoxFlat.new()
	style.bg_color = Color("0d1419")
	style.set_corner_radius_all(6)
	style.content_margin_left = 9
	style.content_margin_right = 9
	style.content_margin_top = 6
	style.content_margin_bottom = 6
	style.border_color = Color("324249")
	style.set_border_width_all(1)
	_label.add_theme_stylebox_override("normal",style)
	_label.scroll_following = true
	_label.hide()

func bind_label(label:RichTextLabel):
	_label = label
	_render()

func detach_label():
	_label = null

func clear():
	_problems.clear()
	_visual.clear()
	_wait = ""
	next_reply()

func visual_event(event:Dictionary):
	var kind := str(event.get("kind",""))
	match kind:
		"sent":
			var count := int(event.get("count",0))
			var total := int(event.get("total",count))
			var views:Array = event.get("views",[])
			var requested := str(event.get("requested",""))
			var line := "Sent %d %s (%d total)"%[count,"picture" if count==1 else "pictures",total]
			if requested:
				line = "Model asked for %s · %s"%[requested,line]
			elif not views.is_empty():
				line += ": "+", ".join(views)
			_visual.append(line)
		"changed":
			var lines:Array = event.get("lines",[])
			if not lines.is_empty():
				_visual.append("Changed after seeing pictures:")
				for item in lines:
					_visual.append("  • "+str(item))
		"done":
			var total := int(event.get("total",0))
			if total>0:
				_visual.append("Checked %d %s · no further changes needed."%[total,"picture" if total==1 else "pictures"])
		"note":
			var msg := str(event.get("message","")).strip_edges()
			if msg and msg not in _visual:
				_visual.append(msg)
	_render()

func set_wait(message:String):
	_wait = message
	_render()

func correction(messages:Array):
	_problems.append_array(messages)
	next_reply()

func next_reply():
	_thinking = ""
	_raw = ""
	_edits.clear()
	_done = false
	_before = {}
	_focus = {}
	if is_instance_valid(_label):
		_label.text = ""
		_label.hide()
	if _problems or _wait or _visual: _render()

func add_thinking(delta:String):
	if not delta: return
	if _done: next_reply()
	# Redrawing megabytes of reasoning for each token stalls the editor.
	# Keep scrollback in this pane independent of the response buffer.
	_thinking += delta
	if _thinking.length()>8192:
		_thinking = "…"+_thinking.right(8191)
	_render()

func add_text(delta:String,before:Dictionary={},focus:Dictionary={}):
	if not delta: return
	if _done:
		if "{" not in delta: return
		next_reply()
	_before = before
	_focus = focus
	_raw += delta
	_render()

func _render():
	var parsed := scan_partial(_raw)
	_done = parsed.closed
	if parsed.has("tail"):
		# Only the current operation can still change. Keep the finished
		# lines, so the next token doesn't reparse the whole game.
		_raw = parsed.tail
		_edits.append_array(Review.lines(parsed.doc.ops.slice(0,parsed.complete),_before))
		parsed.doc.ops = parsed.doc.ops.slice(parsed.complete)
	var groups := Review.proposal(parsed.doc,_before,_focus)
	if _edits: groups.edits = _edits + groups.edits
	var markup := format(_thinking,groups,not _raw.strip_edges().is_empty())
	if _visual:
		var pic_box := "[color=%s]Pictures[/color]\n[color=%s]%s[/color]"%[COLOR_MINT,COLOR_TEXT,_escape("\n".join(_visual))]
		markup = pic_box + ("\n\n"+markup if markup else "")
	if _wait:
		var wait_box := "[color=#efbf7d]Waiting to retry[/color]\n"+_escape(_wait)
		markup = wait_box + ("\n\n"+markup if markup else "")
	if _problems:
		markup = "[color=#efbf7d]Sent back for correction[/color]\n"+_escape("\n".join(_problems))+"\n"+markup
	if not is_instance_valid(_label): return
	if markup.is_empty():
		_label.text = ""
		_label.hide()
		return
	if _label.text==markup: return
	_label.text = markup
	_label.show()

static func _escape(text:String)->String:
	return text.replace("[","[lb]")

static func _trim_thinking(text:String)->String:
	var lines := PackedStringArray()
	for raw_line in text.replace("\r\n","\n").replace("\r","\n").split("\n"):
		var clean := raw_line.strip_edges()
		if clean: lines.append(clean)
	return "\n".join(lines)

static func format(thinking:String,groups:Dictionary,has_text:bool)->String:
	var sections := PackedStringArray()
	var thought := _trim_thinking(thinking)
	if thought:
		sections.append("[color=%s]Thinking[/color]\n[color=%s]%s[/color]"%[COLOR_SOFT,COLOR_SOFT,_escape(thought)])
	var steps:PackedStringArray = groups.get("steps",PackedStringArray())
	if not steps.is_empty():
		sections.append("[color=%s]Steps[/color]\n[color=%s]%s[/color]"%[COLOR_MINT,COLOR_TEXT,_escape("\n".join(steps))])
	var edits:PackedStringArray = groups.get("edits",PackedStringArray())
	if not edits.is_empty():
		sections.append("[color=%s]Edits[/color]\n[color=%s]%s[/color]"%[COLOR_MINT,COLOR_TEXT,_escape("\n".join(edits))])
	elif has_text and steps.is_empty():
		sections.append("[color=%s]Edits[/color]\n[color=%s]Writing changes...[/color]"%[COLOR_MINT,COLOR_SOFT])
	return "\n\n".join(sections)

static func _strip_escape(buf:PackedByteArray)->PackedByteArray:
	var n := buf.size()
	if n == 0: return buf
	var slashes := 0
	while slashes < n and buf[n - 1 - slashes] == 92:
		slashes += 1
	if slashes % 2 == 1:
		return buf.slice(0,n - 1)
	for hex_len in range(0,4):
		var pos := n - 2 - hex_len
		if pos < 0: break
		if buf[pos] == 92 and buf[pos + 1] == 117:
			var valid := true
			for k in range(pos + 2,n):
				var b := buf[k]
				if not ((b >= 48 and b <= 57) or (b >= 65 and b <= 70) or (b >= 97 and b <= 102)):
					valid = false
					break
			if valid:
				var before := 0
				while pos - 1 - before >= 0 and buf[pos - 1 - before] == 92:
					before += 1
				if before % 2 == 0:
					return buf.slice(0,pos)
			break
	return buf

# Repair a truncated JSON object prefix into a parseable Dictionary so edits
# can be summarized live without showing raw JSON.
static func scan_partial(raw:String)->Dictionary:
	var start := raw.find("{")
	if start < 0: return {"doc":{},"closed":false}
	var src := raw.substr(start)
	var quick := JSON.new()
	if quick.parse(src) == OK and quick.data is Dictionary:
		return {"doc":quick.data,"closed":true}
	var buf := src.to_utf8_buffer()
	var n := buf.size()
	var frames := []
	var in_string := false
	var escaped := false
	var i := 0
	while i < n:
		var b := buf[i]
		if in_string:
			if escaped:
				escaped = false
			elif b == 92:
				escaped = true
			elif b == 34:
				in_string = false
				if not frames.is_empty():
					var top:Dictionary = frames.back()
					if not top.expect_key:
						top.has_value = true
						top.token_start = -1
			i += 1
			continue
		if b == 32 or b == 9 or b == 10 or b == 13:
			i += 1
			continue
		if b == 34:
			in_string = true
			if not frames.is_empty():
				var top:Dictionary = frames.back()
				if not top.expect_key:
					top.token_start = -1
			i += 1
			continue
		if b == 123 or b == 91:
			if not frames.is_empty():
				var parent:Dictionary = frames.back()
				parent.has_value = true
				parent.token_start = -1
			frames.append({"close":125 if b == 123 else 93,"cut":i + 1,"expect_key":b == 123,"has_value":false,"token_start":-1})
			i += 1
			continue
		if b == 125 or b == 93:
			if frames.is_empty() or frames.back().close != b:
				return {"doc":{},"closed":false}
			frames.pop_back()
			if frames.is_empty():
				var complete := JSON.new()
				if complete.parse(buf.slice(0,i + 1).get_string_from_utf8()) == OK and complete.data is Dictionary:
					return {"doc":complete.data,"closed":true}
				return {"doc":{},"closed":true}
			i += 1
			continue
		if not frames.is_empty():
			var top:Dictionary = frames.back()
			if b == 58 and top.close == 125:
				top.expect_key = false
				top.has_value = false
				top.token_start = -1
			elif b == 44:
				top.cut = i
				top.expect_key = top.close == 125
				top.has_value = false
				top.token_start = -1
			else:
				if top.token_start < 0:
					top.token_start = i
				top.has_value = true
		i += 1
	if frames.is_empty(): return {"doc":{},"closed":false}
	var out:PackedByteArray
	var top:Dictionary = frames.back()
	if in_string:
		if top.expect_key:
			out = buf.slice(0,top.cut)
		else:
			out = _strip_escape(buf)
			out.append(34)
	else:
		if not top.has_value:
			out = buf.slice(0,top.cut)
		elif top.token_start >= 0:
			var token := buf.slice(top.token_start,n).get_string_from_utf8().strip_edges()
			var tail := token.right(1)
			var check := JSON.new()
			if (token not in ["true","false"] and tail in [".","e","E","+","-"]) or check.parse(token) != OK:
				out = buf.slice(0,top.cut)
			else:
				out = buf.duplicate()
		else:
			out = buf.duplicate()
	for k in range(frames.size() - 1,-1,-1):
		out.append(frames[k].close)
	var doc := JSON.new()
	if doc.parse(out.get_string_from_utf8()) == OK and doc.data is Dictionary:
		# A comma in the top-level ops array ends a complete operation.
		# Use the scanner's byte offset, even when text contains commas or braces.
		if doc.data.get("ops") is Array:
			if frames.size()==1 or doc.data.keys().back()!="ops":
				return {"doc":doc.data,"closed":false,"complete":doc.data.ops.size()}
			if frames.size()==2 and not in_string and src.strip_edges().ends_with("}"):
				return {"doc":doc.data,"closed":false,"complete":doc.data.ops.size()}
		if frames.size()>=2 and doc.data.get("ops") is Array and doc.data.keys().back()=="ops":
			var array = frames[1]
			if array.close==93 and array.cut<n and buf[array.cut]==44:
				var complete = doc.data.ops.size()-int(array.has_value)
				var tail = '{"ops":['+buf.slice(array.cut+1,n).get_string_from_utf8()
				return {"doc":doc.data,"closed":false,"tail":tail,"complete":complete}
		return {"doc":doc.data,"closed":false}
	return {"doc":{},"closed":false}
