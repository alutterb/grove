extends RefCounted
## Which of a game's scripts and scenes use which others. Godot compiles a script
## against its parents and the scripts it names as they are at that moment, so a
## changed game must reload those first. Grove and the sandboxed view both use this.

# files: "res://a.gd" -> its text, for the game's .gd, .gd.uid and .tscn files.
# Returns each script and scene as path -> {"parent": path or "", "uses": [paths]}.
static func read_links(files: Dictionary) -> Dictionary:
	var class_line := RegEx.create_from_string("(?m)^[^#\"\\n]*\\bclass_name\\s+(\\w+)")
	var names := {} # path, class name or uid:// -> path
	for path in files:
		names[path] = path
		if path.ends_with(".uid"):
			if files.has(path.trim_suffix(".uid")): names[files[path].strip_edges()] = path.trim_suffix(".uid")
		elif path.ends_with(".gd"):
			var found := class_line.search(files[path])
			if found != null: names[found.get_string(1)] = path
	# A comment, a string or a word.
	var gd_words := RegEx.create_from_string("#[^\\n]*|\"([^\"\\n]*)\"|'([^'\\n]*)'|([A-Za-z_]\\w*)")
	var scene_words := RegEx.create_from_string("\"(res://[^\"]+)\"")
	var out := {}
	for path in files:
		if path.ends_with(".uid"): continue
		var words := []
		for found in (gd_words if path.ends_with(".gd") else scene_words).search_all(files[path]):
			var word := found.get_string(1) + found.get_string(2) + found.get_string(3)
			if not word.is_empty(): words.append(word)
		var link := {"parent": "", "uses": []}
		for i in words.size():
			var used: String = names.get(words[i], "")
			if used.is_empty() and words[i].ends_with(".gd"):
				used = names.get(path.get_base_dir().path_join(words[i]).simplify_path(), "")
			if used.is_empty() or used == path: continue
			if used not in link.uses: link.uses.append(used)
			# "class Inner extends Base" is not the script's own parent.
			if i > 0 and words[i - 1] == "extends" and link.parent.is_empty() and (i < 3 or words[i - 3] != "class"):
				link.parent = used
		out[path] = link
	return out

# Every script, after its parent and, unless they use each other, after the scripts it uses.
static func parents_first(links: Dictionary) -> Array:
	var scripts := links.keys().filter(func(path): return path.ends_with(".gd"))
	scripts.sort()
	var order := []
	for path in scripts: _add(path, links, {}, order)
	# Only scripts that extend each other in a circle are left, and those cannot load.
	for path in scripts:
		if path not in order: order.append(path)
	return order

static func _add(path: String, links: Dictionary, open: Dictionary, order: Array) -> void:
	if not path.ends_with(".gd") or path in order or open.has(path): return
	# A script waits while one it extends is still open; parents_first comes back to it.
	var parent: String = links[path].parent
	for i in links.size():
		if parent.is_empty(): break
		if open.has(parent) or parent == path: return
		parent = links[parent].parent
	open[path] = true
	for used in [links[path].parent] + links[path].uses:
		_add(used, links, open, order)
	open.erase(path)
	order.append(path)

# The given files and everything they use, directly or through others.
static func reachable(links: Dictionary, from: Array) -> Array:
	var found := from.duplicate()
	var next := 0
	while next < found.size():
		for used in links.get(found[next], {"uses": []}).uses:
			if used not in found: found.append(used)
		next += 1
	return found
