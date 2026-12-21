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
