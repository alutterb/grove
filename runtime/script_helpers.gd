@tool
extends RefCounted
## The helpers a Grove script can call: len, range, min, max, abs, floor,
## ceil, round, clamp, str and int. Each one takes and returns plain values
## and reports a bad argument through the running script r (script_run.gd).

const Parse = preload("res://runtime/script_parse.gd")

static func run(r, name:String, args:Array, line:int):
	var x = args[0] if args else null
	var numbers = args.all(func(v): return v is float or v is int)
	match name:
		"len":
			if x is Array or x is Dictionary or x is String: return float(x.size() if not x is String else x.length())
			r._fail(line, "len needs a list, a dictionary or text.")
			return null
		"str":
			var text = r._text_of(x)
			if text.length() > Parse.MAX_TEXT: r._fail(line, "Text holds at most %d characters." % Parse.MAX_TEXT)
			return text
		"int":
			if x is String and x.is_valid_float(): x = x.to_float()
			if x is float or x is int: return r._number(float(int(x)), line)
			r._fail(line, "int needs a number or text with a number.")
			return null
	if not numbers:
		r._fail(line, "%s needs numbers." % name)
		return null
	match name:
		"range":
			if x != floorf(x) or x < 0 or x > r.MAX_VALUES:
				r._fail(line, "range needs a whole number from 0 to %d." % r.MAX_VALUES)
				return null
			var items = []
			for i in int(x): items.append(float(i))
			return items
		"min": return minf(args[0], args[1])
		"max": return maxf(args[0], args[1])
		"abs": return absf(x)
		"floor": return floorf(x)
		"ceil": return ceilf(x)
		"round": return roundf(x)
		"clamp": return clampf(args[0], args[1], args[2])
	return null

static func binary(r, op:String, a, b, line:int):
	var numbers = (a is float or a is int) and (b is float or b is int)
	match op:
		"==": return r._same(a, b)
		"!=": return not r._same(a, b)
		"in":
			if b is Array:
				for item in b:
					if r._same(a, item): return true
				return false
			if b is Dictionary and a is String: return b.has(a)
			if b is String and a is String: return b.contains(a)
			r._fail(line, "in needs a list, a dictionary or text on its right.")
		"<", "<=", ">", ">=":
			if not numbers and not (a is String and b is String):
				r._fail(line, "%s compares two numbers or two texts." % op)
				return null
			match op:
				"<": return a < b
				"<=": return a <= b
				">": return a > b
				">=": return a >= b
		"+":
			if numbers: return r._number(a + b, line)
			if a is String and b is String:
				if a.length() + b.length() > Parse.MAX_TEXT: r._fail(line, "Text holds at most %d characters." % Parse.MAX_TEXT)
				return a + b
			if a is Array and b is Array:
				var joined = a + b
				r._check_size(joined, line)
				return joined
			r._fail(line, "+ joins two numbers, two texts or two lists. Use str(n) to add a number to text.")
		"-", "*", "/", "%":
			if not numbers:
				r._fail(line, "%s needs two numbers." % op)
				return null
			if op in ["/", "%"] and b == 0:
				r._fail(line, "This divides by zero.")
				return null
			match op:
				"-": return r._number(a - b, line)
				"*": return r._number(a * b, line)
				"/": return r._number(float(a) / b, line)
				"%": return r._number(fmod(a, b), line)
	return null
