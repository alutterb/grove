@tool
extends RefCounted
## Splits script text into tokens for the parser p (script_parse.gd), which
## keeps the first problem found.

# Tokens: {"kind": name|num|str|op|line|indent|dedent|end, "text", "line"}.
static func run(p, text:String) -> Array:
	var out = []
	var indents = [0]
	var depth = 0
	var line = 1
	var i = 0
	var start_of_line = true
	while i < text.length() and not p._issue:
		var c = text[i]
		if start_of_line and depth == 0:
			var width = 0
			while i < text.length() and text[i] in [" ","\t"]:
				width += 4 if text[i] == "\t" else 1
				i += 1
			if i >= text.length(): break
			if text[i] in ["\n","\r","#"]:
				while i < text.length() and text[i] != "\n": i += 1
				i += 1
				line += 1
				continue
			start_of_line = false
			if width > indents.back():
				indents.append(width)
				out.append({"kind":"indent","text":"","line":line})
			while width < indents.back():
				indents.pop_back()
				out.append({"kind":"dedent","text":"","line":line})
			if width != indents.back(): p._fail("This indentation matches no block above it.", line)
			continue
		if c in [" ","\t","\r"]:
			i += 1
		elif c == "#":
			while i < text.length() and text[i] != "\n": i += 1
		elif c == "\n":
			if depth == 0:
				out.append({"kind":"line","text":"","line":line})
				start_of_line = true
			line += 1
			i += 1
		elif _digit(c):
			var begin = i
			while i < text.length() and (_digit(text[i]) or text[i] == "."): i += 1
			var number = text.substr(begin, i-begin)
			if number.length() > 20 or not number.is_valid_float() or number.ends_with("."):
				p._fail("Write numbers as digits with an optional decimal part.", line)
			elif number.to_float() > p.LIMIT: p._fail("Write numbers up to %d." % int(p.LIMIT), line)
			out.append({"kind":"num","text":number,"line":line})
		elif _letter(c):
			var begin = i
			while i < text.length() and (_letter(text[i]) or _digit(text[i])): i += 1
			out.append({"kind":"name","text":text.substr(begin, i-begin),"line":line})
		elif c == "\"" or c == "'":
			i = _string(p, text, i, line, out)
		else:
			var pair = text.substr(i, 2)
			if pair in ["==","!=","<=",">=","+=","-="]:
				out.append({"kind":"op","text":pair,"line":line})
				i += 2
				continue
			if c == ".": p._fail("Grove scripts have no . access. Use the game functions instead.", line)
			elif c not in "+-*/%<>=()[]{},:": p._fail("Grove scripts cannot use the character %s." % c, line)
			if c in "([{": depth += 1
			if c in ")]}": depth = maxi(0, depth-1)
			out.append({"kind":"op","text":c,"line":line})
			i += 1
	if out and out.back().kind != "line": out.append({"kind":"line","text":"","line":line})
	for n in indents.size()-1: out.append({"kind":"dedent","text":"","line":line})
	out.append({"kind":"end","text":"","line":line})
	return out

static func _string(p, text:String, i:int, line:int, out:Array) -> int:
	var quote = text[i]
	var value = ""
	i += 1
	while i < text.length() and text[i] != quote:
		if text[i] == "\n": break
		if text[i] == "\\" and i+1 < text.length():
			i += 1
			match text[i]:
				"n": value += "\n"
				"t": value += "\t"
				"\\", "\"", "'": value += text[i]
				_: p._fail("Use only \\n, \\t, \\\\ and quote escapes in text.", line)
		else:
			value += text[i]
		i += 1
	if i >= text.length() or text[i] != quote: p._fail("Close this text with a matching quote.", line)
	if value.length() > p.MAX_TEXT: p._fail("Keep text under %d characters." % p.MAX_TEXT, line)
	out.append({"kind":"str","text":value,"line":line})
	return i + 1

static func _digit(c:String) -> bool:
	return c >= "0" and c <= "9"

static func _letter(c:String) -> bool:
	return (c >= "a" and c <= "z") or (c >= "A" and c <= "Z") or c == "_"
