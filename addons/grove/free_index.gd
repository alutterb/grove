@tool
extends RefCounted
## Pure-text item discovery and sandboxed editor view for free-made Godot games.
## NEVER calls ResourceLoader.load on any file inside the game project (opening
## a .tscn in Godot can run code even after text checks). Reads .tscn and
## grove.relations.json as plain UTF-8 text, and delegates 3D rendering and
## runtime inspection to a read-only helper inside bwrap that returns only PNG
## pixels, plain JSON, or var_to_bytes(..., false) arrays.

const BoxIO = preload("res://addons/grove/box_io.gd")
const Sandbox = preload("res://addons/grove/sandbox.gd")

const PROBE_TIMEOUT_MS := 60000 # a project script that never returns must not hang Grove
const GENERIC_NODE_RE := "^(Node|Node2D|Node3D|MeshInstance3D|StaticBody3D|CharacterBody3D|RigidBody3D|Area3D|CollisionShape3D|CSGBox3D|CSGSphere3D)[0-9]+$"
const SKIP_AUTO_TYPES := ["Camera3D", "DirectionalLight3D", "OmniLight3D", "SpotLight3D", "WorldEnvironment", "CollisionShape3D", "AnimationPlayer", "AudioStreamPlayer", "AudioStreamPlayer3D", "Timer", "CanvasLayer", "Control", "Label", "Button", "VBoxContainer", "HBoxContainer", "PanelContainer", "ColorRect"]

static func slugify(raw: String) -> String:
	var s := RegEx.create_from_string("[^a-z0-9]+").sub(raw.to_lower(), "_", true)
	s = s.trim_prefix("_").trim_suffix("_")
	return s if not s.is_empty() else "item"

# Decode bytes produced by var_to_bytes(..., false) strictly without Objects.
# Pre-validates Variant type tags before bytes_to_var (allow_objects=false)
# so encoded Objects/Scripts/Callables are refused cleanly at any depth.
static func decode_plain_bytes(raw: PackedByteArray) -> Dictionary:
	if raw.size() < 4:
		return {"ok": false, "error": "Empty or truncated data buffer."}
	var cursor := [0]
	if not _scan_plain_variant(raw, cursor, 0):
		return {"ok": false, "error": "Refused unsafe or encoded object in editor view data."}
	var val = bytes_to_var(raw) # allow_objects defaults to false in Godot!
	if val == null:
		return {"ok": false, "error": "Could not decode plain data buffer."}
	if _contains_object(val):
		return {"ok": false, "error": "Refused encoded object in editor view data."}
	return {"ok": true, "data": val}

static func _pad4(n: int) -> int:
	return (n + 3) & ~3

static func _scan_plain_variant(buf: PackedByteArray, cur: Array, depth: int) -> bool:
	if depth > 48 or cur[0] + 4 > buf.size(): return false
	var hdr := buf.decode_u32(cur[0])
	cur[0] += 4
	var vtype := hdr & 0xFF
	var flags := hdr >> 16
	match vtype:
		TYPE_NIL: return true
		TYPE_BOOL:
			if cur[0] + 4 > buf.size(): return false
			cur[0] += 4; return true
		TYPE_INT:
			var sz := 8 if (flags & 1) != 0 else 4
			if cur[0] + sz > buf.size(): return false
			cur[0] += sz; return true
		TYPE_FLOAT:
			var sz := 8 if (flags & 1) != 0 else 4
			if cur[0] + sz > buf.size(): return false
			cur[0] += sz; return true
		TYPE_STRING, TYPE_STRING_NAME:
			if cur[0] + 4 > buf.size(): return false
			var slen := buf.decode_u32(cur[0]); cur[0] += 4
			var step := _pad4(slen)
			if cur[0] + step > buf.size(): return false
			cur[0] += step; return true
		TYPE_VECTOR2:
			var sz := 16 if (flags & 1) != 0 else 8
			if cur[0] + sz > buf.size(): return false
			cur[0] += sz; return true
		TYPE_VECTOR3:
			var sz := 24 if (flags & 1) != 0 else 12
			if cur[0] + sz > buf.size(): return false
			cur[0] += sz; return true
		TYPE_DICTIONARY:
			if flags != 0 or cur[0] + 4 > buf.size(): return false
			var count := buf.decode_u32(cur[0]) & 0x7FFFFFFF; cur[0] += 4
			for _i in count:
				if not _scan_plain_variant(buf, cur, depth + 1): return false
				if not _scan_plain_variant(buf, cur, depth + 1): return false
			return true
		TYPE_ARRAY:
			if flags != 0 or cur[0] + 4 > buf.size(): return false
			var count := buf.decode_u32(cur[0]) & 0x7FFFFFFF; cur[0] += 4
			for _i in count:
				if not _scan_plain_variant(buf, cur, depth + 1): return false
			return true
		TYPE_PACKED_BYTE_ARRAY:
			if cur[0] + 4 > buf.size(): return false
			var n := buf.decode_u32(cur[0]); cur[0] += 4
			var step := _pad4(n)
			if cur[0] + step > buf.size(): return false
			cur[0] += step; return true
		TYPE_PACKED_INT32_ARRAY, TYPE_PACKED_FLOAT32_ARRAY:
			if cur[0] + 4 > buf.size(): return false
			var n := buf.decode_u32(cur[0]); cur[0] += 4
			if cur[0] + n * 4 > buf.size(): return false
			cur[0] += n * 4; return true
		TYPE_PACKED_VECTOR2_ARRAY:
			if cur[0] + 4 > buf.size(): return false
			var n := buf.decode_u32(cur[0]); cur[0] += 4
			if cur[0] + n * 8 > buf.size(): return false
			cur[0] += n * 8; return true
		TYPE_PACKED_VECTOR3_ARRAY:
			if cur[0] + 4 > buf.size(): return false
			var n := buf.decode_u32(cur[0]); cur[0] += 4
			if cur[0] + n * 12 > buf.size(): return false
			cur[0] += n * 12; return true
		_:
			# Reject TYPE_OBJECT (24), TYPE_CALLABLE (25), TYPE_SIGNAL (26), TYPE_RID (23), etc.
			return false

static func _contains_object(v: Variant, depth: int = 0) -> bool:
	if depth > 48: return true
	var t := typeof(v)
	if t == TYPE_OBJECT or t == TYPE_CALLABLE or t == TYPE_RID:
		return true
	if t == TYPE_DICTIONARY:
		for k in v:
			if _contains_object(k, depth + 1) or _contains_object(v[k], depth + 1): return true
	elif t == TYPE_ARRAY:
		for item in v:
			if _contains_object(item, depth + 1): return true
	return false

# Pure-text .tscn scanner (never calls ResourceLoader.load).
static func scan_tscn_text(text: String, rel_path: String) -> Dictionary:
	var ext_res := {} # id -> {"type": String, "path": String}
	var nodes := []
	var re_ext := RegEx.create_from_string("^\\[ext_resource\\s+(.*)\\]$")
	var re_node := RegEx.create_from_string("^\\[node\\s+(.*)\\]$")
	var re_kv := RegEx.create_from_string("([A-Za-z0-9_]+)\\s*=\\s*\"([^\"]*)\"")
	var re_inst := RegEx.create_from_string("instance\\s*=\\s*ExtResource\\(\\s*\"([^\"]+)\"\\s*\\)")
	var re_script := RegEx.create_from_string("^script\\s*=\\s*ExtResource\\(\\s*\"([^\"]+)\"\\s*\\)")
	var re_gid := RegEx.create_from_string("^metadata/grove_id\\s*=\\s*\"([^\"]+)\"")
	var re_xf := RegEx.create_from_string("^transform\\s*=\\s*Transform3D\\(([^)]+)\\)")
	var re_pos := RegEx.create_from_string("^position\\s*=\\s*Vector3\\(([^)]+)\\)")
	var cur := {}
	for raw_line in text.split("\n"):
		var line := raw_line.strip_edges()
		if line.is_empty(): continue
		if line.begins_with("["):
			if not cur.is_empty():
				nodes.append(cur)
				cur = {}
			var me := re_ext.search(line)
			if me:
				var attrs := {}
				for m in re_kv.search_all(me.get_string(1)):
					attrs[m.get_string(1)] = m.get_string(2)
				if attrs.has("id"):
					ext_res[attrs.id] = {"type": attrs.get("type", ""), "path": attrs.get("path", "")}
				continue
			var mn := re_node.search(line)
			if mn:
				var attrs := {}
				for m in re_kv.search_all(mn.get_string(1)):
					attrs[m.get_string(1)] = m.get_string(2)
				var inst_path := ""
				var mi := re_inst.search(mn.get_string(1))
				if mi and ext_res.has(mi.get_string(1)):
					inst_path = ext_res[mi.get_string(1)].path
				cur = {
					"name": attrs.get("name", ""),
					"type": attrs.get("type", "Node"),
					"parent": attrs.get("parent", ""),
					"instance": inst_path,
					"script": "",
					"grove_id": "",
					"pos": null,
					"scene": rel_path
				}
			continue
		if cur.is_empty(): continue
		var ms := re_script.search(line)
		if ms and ext_res.has(ms.get_string(1)):
			cur.script = ext_res[ms.get_string(1)].path
			continue
		var mg := re_gid.search(line)
		if mg:
			cur.grove_id = mg.get_string(1).strip_edges()
			continue
		var mx := re_xf.search(line)
		if mx:
			var nums := mx.get_string(1).split(",")
			if nums.size() >= 12:
				cur.pos = [snappedf(nums[9].strip_edges().to_float(), 0.001), snappedf(nums[10].strip_edges().to_float(), 0.001), snappedf(nums[11].strip_edges().to_float(), 0.001)]
			continue
		var mp := re_pos.search(line)
		if mp:
			var nums := mp.get_string(1).split(",")
			if nums.size() >= 3:
				cur.pos = [snappedf(nums[0].strip_edges().to_float(), 0.001), snappedf(nums[1].strip_edges().to_float(), 0.001), snappedf(nums[2].strip_edges().to_float(), 0.001)]
	if not cur.is_empty():
		nodes.append(cur)
	return {"scene": rel_path, "ext_resources": ext_res, "nodes": nodes}

# List all effective project files across base_dir + optional overlay upper_dir,
# excluding .godot/, .grove_logs/, .grove_ref/, and hidden working folders
# (.tools/, .pylibs/, __pycache__/...) and applying overlay whiteouts / opaque dirs.
static func effective_files(base_dir: String, upper_dir: String = "", changes: Dictionary = {}) -> Array:
	var files := {} # rel -> {"root": String, "rel": String, "abs": String}
	if not base_dir.is_empty() and DirAccess.dir_exists_absolute(base_dir):
		var b_abs := base_dir.simplify_path()
		_walk_files(b_abs, "", files, b_abs, true)
	if not upper_dir.is_empty() and DirAccess.dir_exists_absolute(upper_dir):
		var u_abs := upper_dir.simplify_path()
		var ov := Sandbox.overlay_changes(base_dir, upper_dir) if changes.is_empty() else changes
		if ov.get("ok", false):
			for rel in ov.get("deleted", []): files.erase(rel)
			for rel in ov.get("added", []):
				if not Sandbox.is_working_path(str(rel)):
					files[rel] = {"root": u_abs, "rel": rel, "abs": u_abs.path_join(rel)}
			for rel in ov.get("modified", []):
				if not Sandbox.is_working_path(str(rel)):
					files[rel] = {"root": u_abs, "rel": rel, "abs": u_abs.path_join(rel)}
	var out := []
	var keys := files.keys()
	keys.sort()
	for k in keys:
		out.append(files[k])
	return out

# Changes when one of the effective_files does.
static func files_key(files: Array) -> String:
	var lines := PackedStringArray()
	for e in files:
		lines.append("%s %d %d" % [e.rel, FileAccess.get_modified_time(e.abs), FileAccess.get_size(e.abs)])
	return "\n".join(lines).sha256_text()

static func _walk_files(root_abs: String, rel_prefix: String, out: Dictionary, base_root: String = "", skip_working: bool = false) -> void:
	var rroot := base_root if not base_root.is_empty() else root_abs.simplify_path()
	var cur := root_abs if rel_prefix.is_empty() else root_abs.path_join(rel_prefix)
	if BoxIO.is_symlink(cur): return
	var d := DirAccess.open(cur)
	if d == null: return
	d.include_hidden = true
	for sub in d.get_directories():
		if sub in [".", ".."] or d.is_link(sub) or not BoxIO.is_safe_name_segment(sub): continue
		if rel_prefix.is_empty() and sub in Sandbox.IGNORED_TOP: continue
		if skip_working and (sub.begins_with(".") or sub == "__pycache__"): continue
		var next_rel := sub if rel_prefix.is_empty() else (rel_prefix + "/" + sub)
		_walk_files(root_abs, next_rel, out, rroot, skip_working)
	for f in d.get_files():
		if d.is_link(f) or not BoxIO.is_safe_name_segment(f): continue
		var next_rel := f if rel_prefix.is_empty() else (rel_prefix + "/" + f)
		out[next_rel] = {"root": rroot, "rel": next_rel, "abs": cur.path_join(f)}

static func read_effective_text(file_map: Dictionary, rel: String) -> String:
	var rec = file_map.get(rel)
	if not rec is Dictionary: return ""
	var r := BoxIO.read_regular_text(str(rec.root), str(rec.rel))
	return str(r.text) if r.ok else ""

static func _parse_project_godot(text: String) -> Dictionary:
	var out := {"title": "Untitled Game", "main_scene": ""}
	var re_name := RegEx.create_from_string("config/name\\s*=\\s*\"([^\"]+)\"")
	var re_main := RegEx.create_from_string("run/main_scene\\s*=\\s*\"([^\"]+)\"")
	var mn := re_name.search(text)
	if mn: out.title = mn.get_string(1)
	var mm := re_main.search(text)
	if mm: out.main_scene = mm.get_string(1)
	return out

static func _unique_id(taken: Dictionary, base: String) -> String:
	var id := slugify(base)
	if not taken.has(id):
		taken[id] = true
		return id
	var n := 2
	while taken.has("%s_%d" % [id, n]): n += 1
	var final := "%s_%d" % [id, n]
	taken[final] = true
	return final

static func _is_cancelled(cb: Callable) -> bool:
	return cb.is_valid() and bool(cb.call())

# Run-first item discovery inside bwrap:
# 1) Boots main_scene with check_project.gd to capture runtime-built items
#    (e.g. procedural rooms/floors/subtitles and their creator script:line).
# 2) Inspects every .tscn and .scn scene with index_scenes.gd to add items
#    defined in scene files (including compressed binary .scn like Hana.scn).
# Host receives only plain JSON — never calls ResourceLoader.load.
static func index_project_sandboxed(host: Node, base_dir: String, upper_dir: String = "", runtime_items: Array = [], opts: Dictionary = {}) -> Dictionary:
	var cancelled: Callable = opts.get("cancelled", Callable())
	if _is_cancelled(cancelled):
		var stopped := index_project(base_dir, upper_dir, runtime_items, {})
		stopped.cancelled = true
		return stopped
	var changes: Dictionary = opts.get("changes", {})
	if not upper_dir.is_empty() and changes.is_empty():
		changes = await BoxIO.in_background(host, Sandbox.overlay_changes.bind(base_dir, upper_dir))
	var listed: Dictionary = await BoxIO.in_background(host, func() -> Dictionary:
		var files := effective_files(base_dir, upper_dir, changes)
		return {"files": files, "key": files_key(files)})
	var entries: Array = listed.files
	var has_scenes := entries.any(func(e): return str(e.rel).ends_with(".tscn") or str(e.rel).ends_with(".scn"))
	var has_proj := entries.any(func(e): return str(e.rel) == "project.godot")
	var sandbox_scenes := {}
	var boot_items := []
	var was_cancelled := false
	if has_scenes and Sandbox.available(str(opts.get("bwrap_bin", Sandbox.BWRAP))).ok:
		var out_dir := OS.get_temp_dir().path_join("grove-idx-%d-%d" % [OS.get_process_id(), Time.get_ticks_usec()])
		DirAccess.make_dir_recursive_absolute(out_dir)
		var base_run := {
			"home_dir": out_dir,
			"use_cgroup": true,
			"timeout_ms": int(opts.get("timeout_ms", PROBE_TIMEOUT_MS)),
			"cancelled": cancelled,
			"bwrap_bin": str(opts.get("bwrap_bin", Sandbox.BWRAP))
		}
		if not upper_dir.is_empty() and opts.has("overlay_work"):
			base_run.base_dir = base_dir
			base_run.overlay_upper = upper_dir
			base_run.overlay_work = opts.overlay_work
		else:
			base_run.game_ro_dir = base_dir
			if not str(opts.get("godot_cache_dir", "")).is_empty():
				base_run.godot_cache_dir = str(opts.godot_cache_dir)
		# 1) Boot-first probe (captures nodes created dynamically in _ready()).
		if has_proj and not opts.get("skip_boot_probe", false) and not _is_cancelled(cancelled):
			var boot_run := base_run.duplicate()
			boot_run.argv = ["godot", "--headless", "--path", "/work", "--script", "/opt/grove/helpers/check_project.gd", "--", "--frames", "4", "--out", "/home/sandbox/boot_items.json"]
			var boot_res := await Sandbox.run_command(host, boot_run)
			if boot_res.get("cancelled", false) or _is_cancelled(cancelled):
				was_cancelled = true
			else:
				var br: Dictionary = await BoxIO.in_background(host, BoxIO.read_plain_json.bind(out_dir, "boot_items.json"))
				if br.ok and br.data is Dictionary and br.data.get("runtime_items") is Array:
					boot_items = br.data.runtime_items
		# 2) Scene-file inspection (adds all .tscn and binary .scn scenes).
		if not was_cancelled and not _is_cancelled(cancelled):
			var idx_run := base_run.duplicate()
			idx_run.argv = ["godot", "--headless", "--path", "/work", "--script", "/opt/grove/helpers/index_scenes.gd", "--", "--out", "/home/sandbox/scene_index.json"]
			var idx_res := await Sandbox.run_command(host, idx_run)
			if idx_res.get("cancelled", false) or _is_cancelled(cancelled):
				was_cancelled = true
			else:
				var ir: Dictionary = await BoxIO.in_background(host, BoxIO.read_plain_json.bind(out_dir, "scene_index.json"))
				if ir.ok and ir.data is Dictionary and ir.data.get("scenes") is Dictionary:
					sandbox_scenes = ir.data.scenes
		Sandbox.remove_tree(out_dir)
	var merged_rt := merge_runtime_snapshots(boot_items, runtime_items)
	var idx_out: Dictionary = await BoxIO.in_background(host, index_project.bind(base_dir, upper_dir, merged_rt.duplicate(true), sandbox_scenes, changes.duplicate(true)))
	idx_out.cancelled = was_cancelled or _is_cancelled(cancelled)
	if not idx_out.cancelled: idx_out.files_key = listed.key
	return idx_out

# Combine an authoritative single-run boot snapshot with optional extra runtime
# observations (e.g. Play-only spawns) without double-counting the same items
# across repeated checks, shots, or boot runs.
static func merge_runtime_snapshots(boot_items: Array, extra_items: Array) -> Array:
	if boot_items.is_empty():
		return extra_items.duplicate()
	if extra_items.is_empty():
		return boot_items.duplicate()
	var seen_gids := {}
	var seen_scenes := {}
	var seen_slugs := {}
	for b in boot_items:
		if not b is Dictionary: continue
		var gid := str(b.get("grove_id", "")).strip_edges()
		var sc := str(b.get("scene", "")).strip_edges()
		var nm := str(b.get("node_name", b.get("name", ""))).strip_edges()
		if not gid.is_empty(): seen_gids[gid] = true
		if not sc.is_empty(): seen_scenes[sc] = true
		if not nm.is_empty(): seen_slugs[slugify(nm)] = true
	var out := boot_items.duplicate()
	for ex in extra_items:
		if not ex is Dictionary: continue
		var gid := str(ex.get("grove_id", "")).strip_edges()
		var sc := str(ex.get("scene", "")).strip_edges()
		var nm := str(ex.get("node_name", ex.get("name", ""))).strip_edges()
		var sl := slugify(nm) if not nm.is_empty() else ""
		if not gid.is_empty() and seen_gids.has(gid): continue
		if not sc.is_empty() and seen_scenes.has(sc): continue
		if not sl.is_empty() and seen_slugs.has(sl): continue
		out.append(ex)
	return out

# The paths inside a folder ("items/hana/"). Sorted paths with the same start are neighbours.
static func _paths_under(sorted_rels: PackedStringArray, prefix: String) -> PackedStringArray:
	var from := sorted_rels.bsearch(prefix)
	var to := from
	while to < sorted_rels.size() and sorted_rels[to].begins_with(prefix): to += 1
	return sorted_rels.slice(from, to)

# Build the tracked item index straight from the project's scenes + optional
# grove.relations.json + runtime-spawned items reported by the sandbox probe.
# sandbox_scenes (from index_scenes.gd inside bwrap) covers binary .scn scenes
# as well as .tscn scenes without ever calling ResourceLoader.load on the host.
static func index_project(base_dir: String, upper_dir: String = "", runtime_items: Array = [], sandbox_scenes: Dictionary = {}, changes: Dictionary = {}) -> Dictionary:
	var entries := effective_files(base_dir, upper_dir, changes)
	var file_map := {}
	for e in entries: file_map[e.rel] = e
	var proj := _parse_project_godot(read_effective_text(file_map, "project.godot"))
	var rel_doc := {}
	var rel_text := read_effective_text(file_map, "grove.relations.json")
	var missing := []
	if not rel_text.strip_edges().is_empty():
		var parsed = JSON.parse_string(rel_text)
		if parsed is Dictionary:
			rel_doc = parsed
		else:
			missing.append("grove.relations.json is not valid JSON.")
	if proj.main_scene.is_empty():
		missing.append("project.godot has no application/run/main_scene.")
	else:
		var main_rel: String = proj.main_scene.trim_prefix("res://")
		if not file_map.has(main_rel):
			missing.append("Main scene %s does not exist." % proj.main_scene)

	var items := {}
	var taken := {}
	var by_scene := {} # "res://..." -> id
	var by_slug := {} # slug -> id
	var by_place_slug := {} # "res://place|slug" -> id
	var by_node := {} # "res://place|node/path" -> id
	var static_subnodes := {} # "res://place|node_name" -> true (non-top-level inline children already inside a .tscn)
	var main_root_script := ""
	var generic_re := RegEx.create_from_string(GENERIC_NODE_RE)

	# 1) Register items declared in grove.relations.json first so their IDs stay stable.
	var declared: Dictionary = rel_doc.get("items", {}) if rel_doc.get("items") is Dictionary else {}
	for raw_id in declared:
		var id := str(raw_id).strip_edges()
		if id.is_empty() or not declared[raw_id] is Dictionary: continue
		var d: Dictionary = declared[raw_id]
		taken[id] = true
		var files := []
		if d.get("files") is Array:
			for fp in d.files: files.append(str(fp))
		var dname := str(d.get("name", id.capitalize()))
		items[id] = {
			"id": id,
			"name": dname,
			"kind": str(d.get("kind", "")),
			"relations": d.get("relations", {}).duplicate(true) if d.get("relations") is Dictionary else {},
			"files": files,
			"scene": str(d.get("scene", "")),
			"place": str(d.get("place", "")),
			"pos": null,
			"dynamic": false,
			"runtime_count": 0,
			"auto_id": false
		}
		by_slug[slugify(id)] = id
		if not by_slug.has(slugify(dname)): by_slug[slugify(dname)] = id
		if not items[id].scene.is_empty():
			by_scene[items[id].scene] = id

	# 2) Scan every .tscn (plain text) and binary .scn (via sandbox_scenes) for placed items, animations, scripts, and transforms.
	var scenes := {}
	for e in entries:
		if not (e.rel.ends_with(".tscn") or e.rel.ends_with(".scn")): continue
		var sc: Dictionary
		if sandbox_scenes.has(e.rel) and sandbox_scenes[e.rel] is Dictionary:
			sc = sandbox_scenes[e.rel]
		elif e.rel.ends_with(".tscn"):
			sc = scan_tscn_text(read_effective_text(file_map, e.rel), e.rel)
		else:
			continue
		scenes[e.rel] = sc
		var res_path: String = "res://" + str(e.rel)
		var root_node: Dictionary = sc.nodes[0] if not sc.nodes.is_empty() else {}
		var root_gid := str(root_node.get("grove_id", ""))
		if not root_gid.is_empty():
			by_scene[res_path] = root_gid
	for e in entries:
		if not scenes.has(e.rel): continue
		var sc: Dictionary = scenes[e.rel]
		var res_path: String = "res://" + str(e.rel)
		var root_is_item := false
		if not sc.nodes.is_empty():
			var rg := str(sc.nodes[0].get("grove_id", ""))
			root_is_item = (not rg.is_empty()) and (res_path != proj.main_scene)
		for idx in sc.nodes.size():
			var n: Dictionary = sc.nodes[idx]
			var is_root: bool = (idx == 0)
			var gid := str(n.get("grove_id", ""))
			var disp := str(n.get("display_name", ""))
			var anims: Array = n.get("animations", []) if n.get("animations") is Array else []
			var is_inst := not str(n.get("instance", "")).is_empty()
			var top_child := str(n.get("parent", "")) == "." and not root_is_item
			if is_root:
				if res_path == proj.main_scene and not str(n.script).is_empty():
					main_root_script = str(n.script).trim_prefix("res://")
				if gid.is_empty() and not by_scene.has(res_path):
					continue
				var rid := gid if not gid.is_empty() else str(by_scene[res_path])
				if not items.has(rid):
					taken[rid] = true
					items[rid] = {
						"id": rid, "name": disp if not disp.is_empty() else str(n.name), "kind": "scene",
						"relations": {}, "files": [e.rel], "scene": res_path, "animations": anims.duplicate(),
						"place": "", "pos": n.pos, "dynamic": false, "runtime_count": 0, "auto_id": false
					}
				else:
					if items[rid].scene.is_empty(): items[rid].scene = res_path
					if e.rel not in items[rid].files: items[rid].files.append(e.rel)
					if not anims.is_empty(): items[rid].animations = anims.duplicate()
				if not str(n.script).is_empty():
					var srel := str(n.script).trim_prefix("res://")
					if srel not in items[rid].files: items[rid].files.append(srel)
				by_scene[res_path] = rid
				by_node[res_path + "|."] = rid
				by_slug[slugify(rid)] = rid
				if not str(n.name).is_empty() and not by_slug.has(slugify(str(n.name))):
					by_slug[slugify(str(n.name))] = rid
				continue
			if gid.is_empty() and not is_inst and not (top_child and str(n.type) not in SKIP_AUTO_TYPES):
				if not str(n.name).is_empty():
					static_subnodes[res_path + "|" + str(n.name)] = true
				continue
			if gid.is_empty() and generic_re.search(str(n.name)):
				missing.append("%s has unnamed node %s (%s); give it a clear name or metadata/grove_id so Grove can track it." % [e.rel, n.name, n.type])
				continue
			var item_id := gid
			var auto_assigned := false
			if item_id.is_empty() and is_inst and by_scene.has(n.instance):
				item_id = str(by_scene[n.instance])
			if item_id.is_empty():
				item_id = _unique_id(taken, str(n.name))
				auto_assigned = true
			if not items.has(item_id):
				taken[item_id] = true
				items[item_id] = {
					"id": item_id,
					"name": disp if not disp.is_empty() else str(n.name),
					"kind": str(n.type),
					"relations": {},
					"files": [],
					"scene": str(n.instance) if is_inst else res_path,
					"animations": anims.duplicate(),
					"place": res_path,
					"pos": n.pos,
					"dynamic": false,
					"runtime_count": 0,
					"auto_id": auto_assigned
				}
			else:
				if items[item_id].place.is_empty(): items[item_id].place = res_path
				if n.pos != null: items[item_id].pos = n.pos
				if items[item_id].scene.is_empty(): items[item_id].scene = str(n.instance) if is_inst else res_path
				if not anims.is_empty(): items[item_id].animations = anims.duplicate()
			if is_inst:
				if gid.is_empty() and not by_scene.has(n.instance):
					by_scene[n.instance] = item_id
				var irel := str(n.instance).trim_prefix("res://")
				if irel not in items[item_id].files: items[item_id].files.append(irel)
			if not str(n.script).is_empty():
				var srel := str(n.script).trim_prefix("res://")
				if srel not in items[item_id].files: items[item_id].files.append(srel)
			if items[item_id].files.is_empty():
				items[item_id].files.append(e.rel)
			var parent_path := str(n.get("parent", ""))
			by_node[res_path + "|" + (str(n.name) if parent_path == "." else parent_path + "/" + str(n.name))] = item_id
			var nslug := slugify(str(n.name))
			if not nslug.is_empty():
				by_place_slug[res_path + "|" + nslug] = item_id
				if not by_slug.has(nslug): by_slug[nslug] = item_id
			if not by_slug.has(slugify(item_id)): by_slug[slugify(item_id)] = item_id

	# 2b) Include sibling build scripts and assets in any item's dedicated folder
	# (e.g. items/hana/sculpt.py, costume.py, perform.py, Bake.gd alongside Hana.scn).
	var folder_owners := {} # "items/hana" -> Array[item_id]
	for id in items:
		var it: Dictionary = items[id]
		var sc_rel := str(it.get("scene", "")).trim_prefix("res://")
		var folder := sc_rel.get_base_dir()
		if not folder.is_empty() and folder != "." and folder != "scenes":
			if not folder_owners.has(folder): folder_owners[folder] = []
			if id not in folder_owners[folder]: folder_owners[folder].append(id)
	var sorted_rels := PackedStringArray()
	for e in entries: sorted_rels.append(str(e.rel))
	sorted_rels.sort()
	for id in items:
		var it: Dictionary = items[id]
		var expanded := []
		for fp in it.files:
			var clean := str(fp).trim_prefix("res://")
			if clean.ends_with("/"):
				for rel in _paths_under(sorted_rels, clean):
					if rel not in expanded: expanded.append(rel)
			else:
				if clean not in expanded: expanded.append(clean)
		var sc_rel := str(it.get("scene", "")).trim_prefix("res://")
		var folder := sc_rel.get_base_dir()
		if not folder.is_empty() and folder_owners.get(folder, []).size() == 1:
			for rel in _paths_under(sorted_rels, folder + "/"):
				if rel not in expanded: expanded.append(rel)
		expanded.sort()
		it.files = expanded

	# 3) Merge runtime-spawned items observed inside the sandbox.
	# Match runtime nodes back to existing static scene items by grove_id, node
	# path, instanced scene, or (place +) node name slug so one real item never
	# produces duplicate lines, and always link the files that create it.
	var rt_counts := {} # item_id -> single-run node count
	var play_max_counts := {} # item_id -> max Play JSONL count
	var main_rel: String = str(proj.main_scene).trim_prefix("res://")
	for rt in runtime_items:
		if not rt is Dictionary: continue
		var gid := str(rt.get("grove_id", "")).strip_edges()
		var sc_path := str(rt.get("scene", "")).strip_edges()
		var nm := str(rt.get("name", "")).strip_edges()
		var node_nm := str(rt.get("node_name", nm)).strip_edges()
		var place := str(rt.get("place", "")).strip_edges()
		var creator := str(rt.get("creator", "")).strip_edges()
		var slug := slugify(node_nm) if not node_nm.is_empty() else (slugify(nm) if not nm.is_empty() else "")
		# Skip non-top-level static child sub-nodes (e.g. a player's Mesh child in main.tscn)
		# that were loaded from the .tscn rather than created dynamically by a script.
		var check_place: String = place if not place.is_empty() else str(proj.main_scene)
		if gid.is_empty() and sc_path.is_empty() and creator.is_empty() and static_subnodes.has(check_place + "|" + node_nm):
			continue
		var node_path := str(rt.get("path", ""))
		var target_id := ""
		if not gid.is_empty() and items.has(gid):
			target_id = gid
		elif not node_path.is_empty() and by_node.has(place + "|" + node_path):
			target_id = str(by_node[place + "|" + node_path])
		elif not sc_path.is_empty() and by_scene.has(sc_path):
			target_id = str(by_scene[sc_path])
		elif not place.is_empty() and not slug.is_empty() and by_place_slug.has(place + "|" + slug):
			target_id = str(by_place_slug[place + "|" + slug])
		elif not slug.is_empty() and by_slug.has(slug):
			target_id = str(by_slug[slug])
		elif not gid.is_empty():
			target_id = gid
		elif not nm.is_empty():
			target_id = _unique_id(taken, nm)
		else:
			continue

		var cfile := creator.trim_prefix("res://").get_slice(":", 0) if not creator.is_empty() else ""
		var srel := str(rt.get("script", "")).trim_prefix("res://")
		var sc_rel := sc_path.trim_prefix("res://")
		if items.has(target_id):
			var it: Dictionary = items[target_id]
			if not creator.is_empty() and not it.has("creator"):
				it.creator = creator
			for cand in [sc_rel, srel, cfile]:
				if not cand.is_empty() and cand not in it.files:
					it.files.append(cand)
			if it.pos == null and rt.get("pos") is Array:
				it.pos = rt.pos
			if it.get("animations", []).is_empty() and rt.get("animations") is Array and not rt.animations.is_empty():
				it.animations = rt.animations.duplicate()
		else:
			taken[target_id] = true
			var files := []
			for cand in [sc_rel, srel, cfile]:
				if not cand.is_empty() and cand not in files:
					files.append(cand)
			items[target_id] = {
				"id": target_id,
				"name": nm if not nm.is_empty() else target_id.capitalize(),
				"kind": str(rt.get("type", "runtime")),
				"relations": {},
				"files": files,
				"scene": sc_path,
				"animations": rt.get("animations", []).duplicate() if rt.get("animations") is Array else [],
				"place": place,
				"pos": rt.get("pos"),
				"dynamic": true,
				"creator": creator,
				"runtime_count": 1,
				"auto_id": gid.is_empty()
			}
			if not sc_path.is_empty() and not by_scene.has(sc_path): by_scene[sc_path] = target_id
			if not slug.is_empty() and not by_slug.has(slug): by_slug[slug] = target_id
			if not place.is_empty() and not slug.is_empty(): by_place_slug[place + "|" + slug] = target_id
		if not node_path.is_empty(): by_node[place + "|" + node_path] = target_id

		if rt.has("count"):
			play_max_counts[target_id] = maxi(int(play_max_counts.get(target_id, 0)), int(rt.count))
		else:
			rt_counts[target_id] = int(rt_counts.get(target_id, 0)) + 1

	# Finalize per-item counts and guarantee every real item links to the file(s) that make it.
	for id in items:
		var it: Dictionary = items[id]
		var seen_n := maxi(int(rt_counts.get(id, 0)), int(play_max_counts.get(id, 0)))
		if bool(it.get("dynamic", false)):
			it.runtime_count = maxi(1, seen_n)
		else:
			it.runtime_count = seen_n if seen_n > 1 else 0
		if it.files.is_empty():
			var prel := str(it.get("place", "")).trim_prefix("res://")
			if not prel.is_empty() and file_map.has(prel):
				it.files.append(prel)
			elif not main_rel.is_empty() and file_map.has(main_rel):
				it.files.append(main_rel)
			if not main_root_script.is_empty() and file_map.has(main_root_script) and main_root_script not in it.files:
				it.files.append(main_root_script)
		var uniq_files := []
		for fp in it.files:
			var clean_fp := str(fp)
			if not clean_fp.is_empty() and clean_fp not in uniq_files:
				uniq_files.append(clean_fp)
		uniq_files.sort()
		it.files = uniq_files

	# 4) Verify declared files and relation targets, handing missing details back.
	for id in items:
		var it: Dictionary = items[id]
		for fp in it.files:
			var clean_fp := str(fp).trim_prefix("res://").trim_suffix("/")
			if clean_fp.is_empty(): continue
			var exists := file_map.has(clean_fp) or entries.any(func(e): return str(e.rel).begins_with(clean_fp + "/"))
			if not exists:
				missing.append("Item '%s' lists missing file or folder '%s'." % [id, fp])
		if it.relations is Dictionary:
			for rel_key in it.relations:
				var rv = it.relations[rel_key]
				var refs := []
				if rv is Array: refs = rv
				elif rv is String and rel_key in ["place", "owner", "parent", "target", "spawns", "gives", "drops", "talks_to"]:
					refs = [rv]
				for ref in refs:
					var rstr := str(ref)
					if rstr in ["player", "world", ""]: continue
					if rstr.begins_with("res://") or "/" in rstr or "." in rstr: continue
					if not items.has(rstr) and rel_key in ["place", "spawns", "gives", "drops", "talks_to", "contains", "held_by", "uses"]:
						missing.append("Item '%s' relation %s references unknown item '%s'." % [id, rel_key, rstr])

	return {
		"title": proj.title,
		"main_scene": proj.main_scene,
		"files": entries.map(func(e): return e.rel),
		"items": items,
		"scenes": scenes.keys(),
		"missing": missing,
		"by_node": by_node,
		"by_scene": by_scene,
		"runtime_items": runtime_items,
		"sandbox_scenes": sandbox_scenes
	}

# The tracked item id for one item reported by the 3D view, or "" if untracked.
static func resolve_view_item(index: Dictionary, view_item: Dictionary) -> String:
	var items: Dictionary = index.get("items", {})
	if view_item.get("explicit_id", false) and items.has(view_item.id): return str(view_item.id)
	var by_node: Dictionary = index.get("by_node", {})
	var node_key := "%s|%s" % [str(view_item.get("place", "")), str(view_item.get("path", ""))]
	if by_node.has(node_key): return str(by_node[node_key])
	return str(index.get("by_scene", {}).get(str(view_item.get("scene", "")), ""))

# What the 3D view can find a tracked item by: its node path in the main scene,
# or its own id (an explicit grove_id).
static func view_target(index: Dictionary, item_id: String) -> String:
	var prefix := str(index.get("main_scene", "")) + "|"
	var by_node: Dictionary = index.get("by_node", {})
	for key in by_node:
		if by_node[key] == item_id and str(key).begins_with(prefix): return str(key).trim_prefix(prefix)
	return item_id

# Resolve a Watch batch in one pass, keeping the first main-scene path like view_target.
static func view_targets(index: Dictionary, item_ids: Array) -> Array:
	var prefix := str(index.get("main_scene", "")) + "|"
	var by_node: Dictionary = index.get("by_node", {})
	var paths := {}
	for key in by_node:
		var id = by_node[key]
		if not paths.has(id) and str(key).begins_with(prefix):
			paths[id] = str(key).trim_prefix(prefix)
	return item_ids.map(func(id): return paths.get(id, id))

# Render a safe editor view inside bwrap (private headless Wayland + renderD128).
# Host receives only plain PNG bytes + JSON/var_to_bytes(false) picking table.
static func render_view(host: Node, opts: Dictionary) -> Dictionary:
	var cancelled: Callable = opts.get("cancelled", Callable())
	if _is_cancelled(cancelled):
		return {"ok": false, "cancelled": true, "error": "Stopped by user.", "output": "", "png_path": "", "png_bytes": PackedByteArray(), "meta": {}, "items": [], "runtime_items": [], "sequence": [], "sequence_images": []}
	var out_dir := str(opts.get("out_dir", ""))
	if out_dir.is_empty():
		out_dir = OS.get_temp_dir().path_join("grove-view-%d-%d" % [OS.get_process_id(), Time.get_ticks_usec()])
	var seq_dir := out_dir.path_join("seq")
	if not BoxIO.safe_host_path(seq_dir):
		return {"ok": false, "cancelled": false, "timed_out": false, "error": Sandbox.Paths.REFUSAL + seq_dir,
			"output": "", "png_path": "", "png_bytes": PackedByteArray(), "meta": {}, "level_error": "",
			"items": [], "runtime_items": [], "sequence": [], "sequence_images": []}
	DirAccess.make_dir_recursive_absolute(seq_dir)
	# Clear stale outputs from a reused watcher cache folder while preserving .cache/.
	if bool(opts.get("clear_outputs", false)):
		for old_f in ["view.png", "view.json", "view.gbytes", "pick_targets.json"]:
			var fp := out_dir.path_join(old_f)
			if FileAccess.file_exists(fp) and not BoxIO.is_symlink(fp):
				DirAccess.remove_absolute(fp)
		if not BoxIO.is_symlink(seq_dir):
			var sd_old := DirAccess.open(seq_dir)
			if sd_old:
				for fn in sd_old.get_files():
					var sp := seq_dir.path_join(fn)
					if not BoxIO.is_symlink(sp):
						DirAccess.remove_absolute(sp)
	var flight_frames := maxi(0, int(opts.get("flight_frames", 0)))
	var frames := maxi(2, int(opts.get("frames", 8)))
	var skip_main_png := bool(opts.get("skip_main_png", false))
	var uargs := [
		"--out-json", "/home/sandbox/view.json",
		"--out-bytes", "/home/sandbox/view.gbytes",
		"--out-seq-dir", "/home/sandbox/seq",
		"--yaw", str(float(opts.get("yaw", 32.0))),
		"--pitch", str(float(opts.get("pitch", 22.0))),
		"--dist", str(float(opts.get("dist", 0.0))),
		"--frames", str(frames)
	]
	if not skip_main_png:
		uargs.append_array(["--out-png", "/home/sandbox/view.png"])
	if flight_frames >= 2:
		uargs.append_array(["--flight-frames", str(flight_frames)])
	if not str(opts.get("seq_format", "")).is_empty():
		uargs.append_array(["--seq-format", str(opts.seq_format)])
	if not str(opts.get("scene", "")).is_empty():
		uargs.append_array(["--scene", str(opts.scene)])
	if not str(opts.get("level_call", "")).is_empty():
		uargs.append_array(["--level-call", str(opts.level_call)])
	if bool(opts.get("hide_ui", false)):
		uargs.append("--hide-ui")
	if opts.get("pick_targets") is Array and not opts.pick_targets.is_empty():
		var pt_wr := BoxIO.write_host_file_safe(out_dir.path_join("pick_targets.json"), JSON.stringify(opts.pick_targets).to_utf8_buffer())
		if pt_wr.ok:
			uargs.append_array(["--pick-targets", "/home/sandbox/pick_targets.json"])
	if not str(opts.get("model_file", "")).is_empty():
		uargs.append_array(["--model-file", str(opts.model_file)])
	if not str(opts.get("target", "")).is_empty():
		uargs.append_array(["--target", str(opts.target)])
	for target_item in opts.get("target_items", []):
		uargs.append_array(["--target-item", str(target_item)])
	for target_scene in opts.get("target_scenes", []):
		uargs.append_array(["--target-scene", str(target_scene)])
	if not str(opts.get("target_script", "")).is_empty():
		uargs.append_array(["--target-script", str(opts.target_script)])
	if not str(opts.get("highlight_id", "")).is_empty():
		uargs.append_array(["--highlight-id", str(opts.highlight_id)])
	if opts.get("target_pos") is Array and opts.target_pos.size() >= 3:
		uargs.append_array(["--target-pos", "%s,%s,%s" % [str(opts.target_pos[0]), str(opts.target_pos[1]), str(opts.target_pos[2])]])
	if opts.get("from_pos") is Array and opts.from_pos.size() >= 3:
		uargs.append_array(["--from-pos", "%s,%s,%s" % [str(opts.from_pos[0]), str(opts.from_pos[1]), str(opts.from_pos[2])]])
	if opts.get("from_look") is Array and opts.from_look.size() >= 3:
		uargs.append_array(["--from-look", "%s,%s,%s" % [str(opts.from_look[0]), str(opts.from_look[1]), str(opts.from_look[2])]])
	if opts.get("manual_orbit", false):
		uargs.append("--manual-orbit")
	if opts.get("game_camera", false):
		uargs.append("--game-camera")
	if int(opts.get("seq_every", 0)) > 0:
		uargs.append_array(["--seq-every", str(int(opts.seq_every))])

	var extra_quit := 2 if not str(opts.get("level_call", "")).is_empty() else 0
	var total_quit := ((flight_frames + 4) if flight_frames >= 2 else (frames + 3)) + extra_quit
	var argv := ["godot", "--path", "/work"]
	var ren_method := str(opts.get("rendering_method", "")).strip_edges()
	if not ren_method.is_empty():
		argv.append_array(["--rendering-method", ren_method])
	var res_str := str(opts.get("resolution", "")).strip_edges()
	if not res_str.is_empty():
		argv.append_array(["--windowed", "--resolution", res_str])
	if int(opts.get("max_fps", 0)) > 0:
		argv.append_array(["--max-fps", str(int(opts.max_fps))])
	argv.append_array(["--quit-after", str(total_quit), "--script", "/opt/grove/helpers/view_scene.gd", "--"])
	argv.append_array(uargs)
	var run_opts := {
		"argv": argv,
		"private_display": str(opts.get("wayland_socket", "")).is_empty(),
		"wayland_socket": str(opts.get("wayland_socket", "")),
		"gpu": true,
		"home_dir": out_dir,
		"timeout_ms": int(opts.get("timeout_ms", PROBE_TIMEOUT_MS)),
		"cancelled": cancelled,
		"use_cgroup": true
	}
	if int(opts.get("nice_level", 0)) > 0:
		run_opts.nice_level = int(opts.nice_level)
	if opts.has("overlay_upper") and opts.has("overlay_work"):
		if not str(opts.get("level_call", "")).is_empty():
			return {"ok": false, "cancelled": false, "timed_out": false, "error": "Refused writable overlay mount with --level-call; use a read-only snapshot.", "output": "", "png_path": "", "png_bytes": PackedByteArray(), "meta": {}, "level_error": "Refused writable overlay mount with --level-call.", "items": [], "runtime_items": [], "sequence": [], "sequence_images": []}
		run_opts.base_dir = opts.base_dir
		run_opts.overlay_upper = opts.overlay_upper
		run_opts.overlay_work = opts.overlay_work
	else:
		run_opts.game_ro_dir = opts.get("game_dir", opts.get("base_dir", ""))
		if not str(opts.get("godot_cache_dir", "")).is_empty():
			run_opts.godot_cache_dir = str(opts.godot_cache_dir)
	var res := await Sandbox.run_command(host, run_opts)
	if res.get("cancelled", false) or _is_cancelled(cancelled):
		return {"ok": false, "cancelled": true, "error": "Stopped by user.", "output": str(res.get("output", "")), "png_path": "", "png_bytes": PackedByteArray(), "meta": {}, "items": [], "runtime_items": [], "sequence": [], "sequence_images": []}
	# Read ALL outputs AFTER the box exits strictly through BoxIO: never follow
	# symlinks, never read non-regular files, and verify every picture decodes!
	var img_r := BoxIO.read_verified_image(out_dir, "view.png") if not skip_main_png else {"ok": false}
	var png_bytes: PackedByteArray = img_r.bytes if img_r.ok else PackedByteArray()
	var meta := {}
	var gb_r := BoxIO.read_regular_bytes(out_dir, "view.gbytes")
	if gb_r.ok:
		var dec := decode_plain_bytes(gb_r.bytes)
		if dec.ok and dec.data is Dictionary: meta = dec.data
	if meta.is_empty():
		var js_r := BoxIO.read_plain_json(out_dir, "view.json")
		if js_r.ok and js_r.data is Dictionary: meta = js_r.data
	var seq_paths := []
	var seq_images := []
	if not BoxIO.is_symlink(seq_dir):
		var sd := DirAccess.open(seq_dir)
		if sd:
			var names := Array(sd.get_files())
			names.sort()
			for fn in names:
				var fns := str(fn)
				if not (fns.ends_with(".png") or fns.ends_with(".jpg") or fns.ends_with(".jpeg") or fns.ends_with(".webp")): continue
				var vr_img := BoxIO.read_verified_image(out_dir, "seq/" + fns)
				if vr_img.ok:
					seq_paths.append(vr_img.abs)
					seq_images.append(vr_img)
	var has_img := (not png_bytes.is_empty()) or (skip_main_png and not seq_images.is_empty())
	var out_path := str(img_r.abs) if img_r.ok else (str(seq_images[-1].abs) if not seq_images.is_empty() else "")
	return {
		"ok": (res.ok or (flight_frames >= 2 and not seq_images.is_empty() and not meta.is_empty())) and has_img,
		"cancelled": false,
		"timed_out": "timed out" in str(res.get("error", "")).to_lower(),
		"error": res.error if not res.ok else ("" if has_img else "Editor view produced no valid image."),
		"output": res.output,
		"png_path": out_path,
		"png_bytes": png_bytes,
		"meta": meta,
		"level_error": str(meta.get("level_error", "")),
		"items": meta.get("items", []),
		"runtime_items": meta.get("runtime_items", []),
		"sequence": seq_paths,
		"sequence_images": seq_images
	}

# Pick the tightest visible item box containing pixel (x, y) in the rendered view.
static func pick_item(items: Array, pixel: Vector2) -> Dictionary:
	var best := {}
	var best_area := INF
	for it in items:
		if not it is Dictionary: continue
		for r in it.get("instance_rects", [it.get("screen_rect")]):
			if not r is Array or r.size() < 4: continue
			var rect := Rect2(float(r[0]), float(r[1]), float(r[2]), float(r[3]))
			if rect.has_point(pixel):
				var area := rect.size.x * rect.size.y
				if area < best_area:
					best_area = area
					best = it
					if it.has("instance_rects"): best = it.merged({"screen_rect": r})
	return best
