extends SceneTree
## Unit coverage for partial JSON parsing, shared ChangeReview proposal lines
## and compact readable live-stream formatting.
const LiveStream = preload("res://addons/grove/live_stream.gd")
const Review = preload("res://addons/grove/change_review.gd")
const Store = preload("res://addons/grove/workspace.gd")
const P = preload("res://addons/grove/plan_protocol.gd")
const Model = preload("res://addons/grove/model.gd")
var checks = 0
var failures = 0

func check(ok:bool,label:String):
	checks += 1
	if not ok:
		failures += 1
		printerr("FAILED: "+label)

func _init():
	var w = Store.blank()
	w.props.box = {"name":"Object 1","kind":"box","pos":[0,0],"zone":"main","box_size":[2,2,2]}
	w.props.chair_2 = {"name":"Chair 2","kind":"chair","pos":[1,1],"zone":"main"}
	w.props.sign = {"name":"Sign","kind":"sign","pos":[2,0],"zone":"main"}
	var saved = w.duplicate(true)

	# Partial JSON recovery across every truncation point.
	check(LiveStream.scan_partial("").doc.is_empty(),"Empty input")
	check(LiveStream.scan_partial("   \n").doc.is_empty(),"Whitespace only")
	check(LiveStream.scan_partial("{").doc.is_empty(),"Single opening brace")
	check(LiveStream.scan_partial('{"na').doc.is_empty(),"Incomplete root key")
	check(LiveStream.scan_partial('{"text":"Café').doc == {"text":"Café"},"Partial string value with UTF-8")
	check(LiveStream.scan_partial('{"text":"Café\\').doc == {"text":"Café"},"Trailing odd backslash trimmed")
	check(LiveStream.scan_partial('{"text":"Café\\\\').doc == {"text":"Café\\"},"Trailing escaped backslash preserved")
	check(LiveStream.scan_partial('{"text":"Café\\\\\\').doc == {"text":"Café\\"},"Triple trailing backslash trimmed to escaped")
	check(LiveStream.scan_partial('{"text":"Caf\\u00').doc == {"text":"Caf"},"Incomplete unicode escape trimmed")
	check(LiveStream.scan_partial('{"text":"Caf\\u00e9').doc == {"text":"Café"},"Complete unicode escape decoded")
	check(LiveStream.scan_partial('{"text":"Caf\\\\u00').doc == {"text":"Caf\\u00"},"Escaped backslash before u preserved")
	check(LiveStream.scan_partial('{"a":1,"b":').doc == {"a":1.0},"Trailing colon drops unfinished pair")
	check(LiveStream.scan_partial('{"a":1,"na').doc == {"a":1.0},"Incomplete second key dropped")
	check(LiveStream.scan_partial('{"a":[1,').doc == {"a":[1.0]},"Trailing comma in array")
	check(LiveStream.scan_partial('{"a":[1, 2.').doc == {"a":[1.0]},"Incomplete decimal dropped")
	check(LiveStream.scan_partial('{"scale":2').doc == {"scale":2.0},"Valid integer at EOF kept")
	check(LiveStream.scan_partial('{"windows":tr').doc.is_empty(),"Incomplete boolean dropped")
	check(LiveStream.scan_partial('{"windows":true').doc == {"windows":true},"Complete boolean at EOF kept")
	check(LiveStream.scan_partial('```json\n{"texture":"rust"').doc == {"texture":"rust"},"Leading markdown fence skipped")
	var fenced = LiveStream.scan_partial('```json\n{"texture":"rust"}\n```')
	check(fenced.doc == {"texture":"rust"} and fenced.closed,"Closed fenced JSON detected")
	check(LiveStream.scan_partial('{"text":"Hello {world} \\"[b]open[/b]\\""').doc == {"text":'Hello {world} "[b]open[/b]"'},"Braces and quotes inside strings")
	check(LiveStream.scan_partial('{"a":1 "b":2}').doc.is_empty(),"Malformed JSON safely empty")

	# Shared ChangeReview.proposal formatting across every Grove proposal shape.
	var ops_partial = LiveStream.scan_partial('{"ops":[{"op":"put","table":"props","id":"desk","value":{"name":"Desk","zone":"main"}},{"op":"patch","table":"props","id":"chair_2","value":{"color":"red"')
	check(Review.proposal(ops_partial.doc,w).edits == PackedStringArray(["Add Desk","Color Chair 2 red"]),"Partial ops list")
	var hex_mid = Review.proposal({"ops":[{"op":"patch","table":"props","id":"chair_2","value":{"color":"#ff4"}}]},w)
	check(hex_mid.edits == PackedStringArray(["Change color on Chair 2"]),"Wait for complete 6-digit hex color")
	var hex_done = Review.proposal({"ops":[{"op":"patch","table":"props","id":"chair_2","value":{"color":"#ff4943"}}]},w)
	check(hex_done.edits == PackedStringArray(["Color Chair 2 #ff4943"]),"Complete hex color")

	# Room proposals stream progressively through ChangeReview.lines.
	var box_focus = {"table":"props","id":"box"}
	check(Review.proposal({"room":{}},w,box_focus).edits.is_empty(),"Empty room waits for details")
	check(Review.proposal({"room":{"type":"observatory"}},w,box_focus).edits == PackedStringArray(["Turn Object 1 into room Observatory"]),"Room type before name")
	var sized = Review.proposal({"room":{"name":"Stargazer","width":10,"depth":8,"rise":4}},w,box_focus)
	check(sized.edits == PackedStringArray(["Turn Object 1 into room Stargazer (10 × 8 m, 4 m high)"]),"Room name and size")
	var furnished = Review.proposal({"room":{"name":"Stargazer","width":10,"depth":8,"rise":4,"items":[{"kind":"assembly","name":"Brass telescope"},{"kind":"desk","name":"Star chart table"},{"kind":"stool"}]}},w,box_focus)
	check(furnished.edits == PackedStringArray(["Turn Object 1 into room Stargazer (10 × 8 m, 4 m high) with Brass telescope, Star chart table, Stool"]),"Room items grouped by shared formatter")
	var revised_world = w.duplicate(true)
	revised_world.props.box.kind = "level"
	revised_world.props.box.name = "Stargazer"
	check(Review.proposal({"room":{"name":"Stargazer","width":12,"depth":10,"rise":4}},revised_world,box_focus).edits == PackedStringArray(["Update room Stargazer (12 × 10 m, 4 m high)"]),"Revising an existing room uses Update room")

	# Furnishing swap, assembly parts, command steps, game draft and compact edits.
	check(Review.proposal({"item":{"kind":"desk","name":"Drawing desk"}},w,{"table":"props","id":"chair_2"}).edits == PackedStringArray(["Replace Chair 2 with Drawing desk"]),"Furnishing replacement")
	check(Review.proposal({"parts":[{"name":"Tripod","shape":"rod"},{"name":"Lens","shape":"ball"}]},w,box_focus).edits == PackedStringArray(["Build Object 1 with Tripod, Lens"]),"Multi-part assembly")
	var cmds = Review.proposal({"commands":["Build a 10 by 8 gallery room named Hall at (0, -8).","Give Hall front and back doors."]},w,box_focus)
	check(cmds.steps.size() == 2 and cmds.edits.is_empty(),"Command list grouped under steps")
	var draft = Review.proposal({"title":"Last Watch","mood":"noir","scenes":[
		{"name":"Harbor","objects":[{"kind":"guide","name":"Nell"},{"kind":"sign","name":"Directions"}]},
		{"name":"Docks","room":{"name":"Engine room"},"objects":[{"kind":"desk","name":"Pilot desk"}]}
	]},w,{})
	check(draft.edits == PackedStringArray(["Name the game Last Watch","Add scene Harbor with Nell, Directions","Add room Engine room with Pilot desk"]),"Game draft summary")
	check(Review.proposal({"texture":"rust"},w,{"table":"props","id":"sign"}).edits == PackedStringArray(["Give Sign a rust texture"]),"Compact texture patch")
	check(Review.proposal({"scale":2.5},w,{"table":"props","id":"sign"}).edits == PackedStringArray(["Scale Sign to 2.5×"]),"Compact scale patch")
	check(Review.proposal({"pattern":"copper","roughness":0.4},w,box_focus).edits == PackedStringArray(["Give Object 1 a copper finish"]),"Compact surface finish patch")
	check(Review.proposal({"text":"Café [b]open[/b]"},w,{"table":"props","id":"sign"}).edits == PackedStringArray(['Set Sign text to "Café [b]open[/b]"']),"Compact text patch")
	check(w == saved,"Formatting never mutates the saved world")

	# LiveStream widget behavior: sections, escaping, truncation and multi-turn reset.
	var label = RichTextLabel.new()
	var view = LiveStream.new()
	view.attach(label)
	check(not label.visible,"Hidden until tokens arrive")
	view.add_text('{"ops":[{"op":"put",',w,box_focus)
	check(label.visible and label.get_parsed_text() == "Edits\nWriting changes...","No raw JSON before first field parses")
	check("{" not in label.get_parsed_text() and "Thinking" not in label.get_parsed_text(),"Omit Thinking when provider sends none")
	view.add_text('"table":"props","id":"desk","value":{"name":"Desk"}}]}',w,box_focus)
	check(label.get_parsed_text() == "Edits\nAdd Desk","Updates to plain edit line")
	view.add_text("\n```",w,box_focus)
	check(label.get_parsed_text() == "Edits\nAdd Desk","Trailing fence keeps display intact")
	# Second turn inside same busy session (Planner / Revise) resets cleanly.
	view.add_thinking("Check [url=http://evil]Chair 2[/url] color.")
	check(label.get_parsed_text() == "Thinking\nCheck [url=http://evil]Chair 2[/url] color.","Second turn resets and escapes BBCode in Thinking")
	check("Edits" not in label.get_parsed_text(),"No empty Edits section while only thinking")
	view.add_text('{"text":"Café [b]open[/b]"}',w,{"table":"props","id":"sign"})
	check(label.get_parsed_text() == 'Thinking\nCheck [url=http://evil]Chair 2[/url] color.\n\nEdits\nSet Sign text to "Café [b]open[/b]"',"Thinking and Edits grouped with literal BBCode")
	view.add_text('{"commands":["Give Hall a back door."]}',w,box_focus)
	check(label.get_parsed_text() == "Steps\nGive Hall a back door.","New JSON object starts clean Steps section")
	view.clear()
	check(not label.visible and label.text == "" and label.get_parsed_text() == "","Clear hides and empties view")

	# Long thinking stays compact.
	var long_thought = "Plan the room layout carefully. ".repeat(30)
	view.add_thinking(long_thought)
	var rendered = label.get_parsed_text()
	check(rendered.begins_with("Thinking\n…") and rendered.length() <= LiveStream.THINKING_CAP + 20,"Long thinking trimmed to compact tail")
	label.free()

	# Provider stream readers separate thinking from final reply text.
	var thoughts = PackedStringArray()
	var texts = PackedStringArray()
	var sse = P.Completion.new(func(s): texts.append(s), func(s): thoughts.append(s))
	sse.line('data: {"type":"response.reasoning_text.delta","delta":"Plan step."}')
	sse.line("")
	sse.line('data: {"type":"response.output_text.delta","delta":"{\\"ok\\":true}"}')
	sse.line("")
	sse.line('data: {"type":"response.completed","response":{"status":"completed","output":[{"type":"reasoning","summary":[]},{"type":"message","content":[{"type":"output_text","text":"{\\"ok\\":true}"}]}]}}')
	sse.line("")
	var sse_done = sse.finish()
	check(sse_done.get("raw") == '{"ok":true}' and "".join(thoughts) == "Plan step." and "".join(texts) == '{"ok":true}',"Responses reasoning_text.delta forwarded without entering raw output")
	var bad_sse = P.Completion.new()
	bad_sse.line('data: {"type":"response.reasoning_summary_text.delta","delta":42}')
	bad_sse.line("")
	check(bad_sse.finish().has("error"),"Malformed reasoning delta rejected")

	thoughts.clear()
	texts.clear()
	var ollama = Model.LocalReply.new(false, func(s): texts.append(s), func(s): thoughts.append(s))
	ollama.line('{"message":{"role":"assistant","thinking":"Step 1."},"done":false}')
	ollama.line('{"message":{"role":"assistant","content":"{\\"a\\":1}","thinking":" Step 2."},"done":false}')
	ollama.line('{"message":{"role":"assistant","content":""},"done":true}')
	var ollama_done = ollama.finish()
	check(ollama_done.get("message",{}).get("content") == '{"a":1}' and "".join(thoughts) == "Step 1. Step 2." and "".join(texts) == '{"a":1}',"Ollama thinking-only and combined chunks stay separated from content")
	var bad_ollama = Model.LocalReply.new(false, func(_s): pass)
	bad_ollama.line('{"message":{"role":"assistant"},"done":false}')
	check(bad_ollama.finish().has("error"),"Ollama message lacking both content and thinking rejected")

	thoughts.clear()
	texts.clear()
	var bridge = Model.LocalReply.new(true, func(s): texts.append(s), func(s): thoughts.append(s))
	bridge.line('{"thinking":"Check color."}')
	bridge.line('{"delta":"{\\"color\\":\\"red\\"}"}')
	bridge.line('{"raw":"{\\"color\\":\\"red\\"}"}')
	var bridge_done = bridge.finish()
	check(bridge_done.get("raw") == '{"color":"red"}' and "".join(thoughts) == "Check color." and "".join(texts) == '{"color":"red"}',"Bridge thinking rows forwarded separately from raw output")

	print("Live stream · %d checks, %d failures"%[checks,failures])
	quit(int(failures>0))
