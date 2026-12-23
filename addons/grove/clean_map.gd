@tool
extends RefCounted
## Clean item map and multi-level discovery for free-made Godot games.
## Hard lines: (1) zero changes to building-model prompts/tools, (2) never writes
## into game/ or overlay/upper/ (clean_map.json lives beside game/), (3) runs at
## nice 19 from a read-only snapshot, (4) Pass 1 gathers only general facts Grove
## sees for sure; Pass 2 asks one small-model question verified against real facts.

signal map_updated(map_data: Dictionary)

const BoxIO = preload("res://addons/grove/box_io.gd")
const Sandbox = preload("res://addons/grove/sandbox.gd")
const Index = preload("res://addons/grove/free_index.gd")
const FreeMake = preload("res://addons/grove/free_make.gd")
const FreeWatch = preload("res://addons/grove/free_watch.gd")

const SCHEMA_VERSION := 1
const MAP_NICE := 19
const PROBE_TIMEOUT_MS := 45000
const CLUSTER_RADIUS := 3.0
const RECONCILE_DIST := 2.6
const MERGE_MAX_DIST := 6.0
const MIN_FUNC_LINES := 5
const MAX_CODE_PACKET_CHARS := 28000

const AUDIO_EXTS := ["wav", "ogg", "mp3"]
const SKIP_NODE_TYPES := ["Camera3D", "Camera2D", "DirectionalLight3D", "OmniLight3D", "SpotLight3D", "WorldEnvironment", "CollisionShape3D", "CollisionShape2D", "AnimationPlayer", "Timer", "GPUParticles3D", "CPUParticles3D", "NavigationAgent3D"]
const UI_TYPES := ["Control", "CanvasLayer", "Panel", "PanelContainer", "VBoxContainer", "HBoxContainer", "Label", "Button", "ColorRect", "MarginContainer", "CenterContainer"]
const PRIMITIVE_PREFIXES := ["box", "ball", "sphere", "cyl", "cylinder", "cone", "tube", "post", "quad", "plane", "ring", "rock", "capsule", "prism", "mesh", "node", "csg", "mm", "multimesh", "part", "piece", "seg", "rod", "meshinstance3d", "csgbox3d", "csgsphere3d", "csgcylinder3d", "staticbody3d", "node3d", "node2d"]
const VALID_CATEGORIES := ["character", "prop", "fight", "conversation", "screen", "sound", "rule"]
const CATEGORY_ORDER := ["character", "fight", "conversation", "screen", "sound", "rule"]
const CATEGORY_LABELS := {"character": "Characters", "fight": "Fights", "conversation": "Conversations", "screen": "Screens", "sound": "Sounds", "rule": "Rules & Code"}
const LIFECYCLE_FUNCS := ["_init", "_ready", "_process", "_physics_process", "_input", "_unhandled_input", "_exit_tree", "_draw", "_notification"]

var current_map := {}
var stats := {"runs": 0, "skipped": 0, "coalesced": 0, "last_ms": 0, "last_probe_ms": 0, "last_pass1_ms": 0, "last_pass2_ms": 0}
var naming_ask_override: Callable

var _host: Node
var _project_dir := ""
var _overlay := {}
var _baseline_mtimes := {}
var _work_root := ""
var _snap_slot := 0
var _running := false
var _pending := false
var _pending_force := false
var _cancelled := false
var _pump_queued := false
var _play_outputs := {}

# --- Persistence, naming & utilities ---

static func empty_map(title: String = "Untitled Game", main_scene: String = "") -> Dictionary:
	return {"version": SCHEMA_VERSION, "title": title, "main_scene": main_scene, "source_fingerprint": "", "built_at": "", "build_ms": 0, "probe_ms": 0, "pass1_ms": 0, "pass2_ms": 0, "model_used": "", "model_status": "none", "levels": [], "items": {}, "user_renames": {}}

static func map_path(project_dir: String) -> String: return FreeMake.layout(project_dir).root.path_join("clean_map.json")

static func load_map(project_dir: String) -> Dictionary:
	var r := BoxIO.read_plain_json(FreeMake.layout(project_dir).root, "clean_map.json")
	if not r.ok or not (r.data is Dictionary): return {"ok": false, "map": empty_map(), "error": str(r.get("error", ""))}
	var d: Dictionary = r.data
	if int(d.get("version", 0)) != SCHEMA_VERSION or not (d.get("items") is Dictionary) or not (d.get("levels") is Array):
		return {"ok": false, "map": empty_map(), "error": "Unsupported or invalid clean_map.json schema."}
	if not (d.get("user_renames") is Dictionary): d.user_renames = {}
	return {"ok": true, "map": d}

static func save_map(project_dir: String, data: Dictionary) -> Dictionary:
	var p := map_path(project_dir); var dirs := FreeMake.layout(project_dir)
	var g := str(dirs.game).simplify_path(); var o := str(dirs.overlays).simplify_path()
	if p == g or p.begins_with(g + "/") or p == o or p.begins_with(o + "/"):
		return {"ok": false, "error": "Refused writing clean_map.json inside game/ or overlays/."}
	return BoxIO.write_host_file_safe(p, (JSON.stringify(data, "  ") + "\n").to_utf8_buffer())

static func is_made_up_name(raw: String) -> bool:
	var low := raw.strip_edges().to_lower()
	if low.is_empty() or low in ["unknown", "unnamed", "n/a", "null", "none", "item", "object", "prop", "mesh", "node"]: return true
	if RegEx.create_from_string("^(box|ball|sphere|cyl|cylinder|cone|tube|post|quad|plane|ring|rock|capsule|mesh|node|csg|mm|part|piece|item|prop|obj|object)[_\\- ]+(?:[0-9a-f]{4,8}|[0-9]+|mat[0-9]*|part[0-9]*|seg[0-9]*|inst[0-9]*)$").search(low) != null: return true
	if RegEx.create_from_string("^(node|node2d|node3d|meshinstance3d|multimeshinstance3d|staticbody3d|characterbody3d|rigidbody3d|area3d|collisionshape3d|csgbox3d|csgsphere3d|csgcylinder3d|mesh|box|cube|sphere|cylinder|prop|item|obj|object|part|group|cluster)[_\\- ]*[0-9]*$").search(low) != null: return true
	return RegEx.create_from_string("^[a-z]+_[0-9a-f]{6}$").search(low) != null

static func _is_primitive_name(raw: String) -> bool:
	if is_made_up_name(raw): return true
	var low := raw.strip_edges().to_lower()
	for pp in PRIMITIVE_PREFIXES:
		if low == pp or low.begins_with(pp + "_") or low.begins_with(pp + "-"): return true
	return false

static func humanize_name(raw: String) -> String:
	var s := raw.strip_edges()
	if s.is_empty(): return ""
	s = RegEx.create_from_string("([a-z0-9])([A-Z])").sub(s, "$1 $2", true)
	s = RegEx.create_from_string("([A-Za-z])([0-9]+)\\b").sub(s, "$1 $2", true)
	var parts := s.replace("_", " ").replace("-", " ").split(" ", false)
	var out := PackedStringArray()
	var small := ["to", "of", "in", "on", "at", "by", "or", "as", "is", "it", "the", "and", "for"]
	var acronyms := ["HUD", "UI", "NPC", "SFX", "HP", "XP", "TV", "AI", "3D", "2D"]
	for pi in parts.size():
		var ps := str(parts[pi]).strip_edges()
		if ps.is_empty(): continue
		var up := ps.to_upper()
		if up in acronyms: out.append(up)
		elif ps in ["/", "•", "·", "-", "&", "I", "II", "III", "IV", "V"]: out.append(ps)
		elif ps == up and ps.length() >= 2 and ps.is_valid_identifier():
			out.append(ps.to_lower() if (pi > 0 and ps.to_lower() in small) else (ps[0].to_upper() + ps.substr(1).to_lower()))
		else: out.append(ps[0].to_upper() + ps.substr(1))
	return " ".join(out)

static func _sanitize_label(raw: String, max_len: int = 64) -> String:
	var out := ""
	for i in raw.length():
		var c := raw.unicode_at(i)
		if c < 32 or c == 127: out += " "
		elif c in [91, 93]: continue
		else: out += raw[i]
	return " ".join(out.strip_edges().split(" ", false)).left(max_len).strip_edges()

static func _vec3_dist(a: Variant, b: Variant) -> float:
	if not (a is Array and a.size() >= 3 and b is Array and b.size() >= 3): return INF
	return Vector3(float(a[0]) - float(b[0]), float(a[1]) - float(b[1]), float(a[2]) - float(b[2])).length()

static func _qpos(pos: Variant, step: float = 1.0) -> String:
	if not (pos is Array and pos.size() >= 3): return "none"
	var xs := roundi(float(pos[0]) / step); var ys := roundi(float(pos[1]) / step); var zs := roundi(float(pos[2]) / step)
	return "%s_%s_%s" % [("m%d" % absi(xs)) if xs < 0 else str(xs), ("m%d" % absi(ys)) if ys < 0 else str(ys), ("m%d" % absi(zs)) if zs < 0 else str(zs)]

static func _compute_fingerprint(mtimes: Dictionary, play_visits: Array = []) -> String:
	var keys := mtimes.keys(); keys.sort()
	var h := HashingContext.new(); h.start(HashingContext.HASH_SHA256)
	for k in keys:
		var rec: Dictionary = mtimes[k]
		h.update(("%s|%d|%d\n" % [str(k), int(rec.get("size", 0)), int(rec.get("mtime", 0))]).to_utf8_buffer())
	for pv in play_visits:
		if pv is Dictionary: h.update(("pv|%s|%s|%s\n" % [str(pv.get("source", "")), str(pv.get("scene", "")), str(pv.get("name", ""))]).to_utf8_buffer())
	return h.finish().hex_encode()

# --- General GDScript fact scanner (extends, functions + line ranges, scene refs) ---

static func scan_gdscript_facts(text: String, rel_path: String) -> Dictionary:
	var lines := text.replace("\r\n", "\n").split("\n")
	var extends_raw := ""; var funcs := []; var scene_refs := []
	var re_ext := RegEx.create_from_string("^extends\\s+(.+)$")
	var re_func := RegEx.create_from_string("^(?:static\\s+)?func\\s+([A-Za-z_][A-Za-z0-9_]*)\\s*\\(([^\\)]*)\\)")
	var re_scene := RegEx.create_from_string("[\"'](res://[^\"']+\\.(?:tscn|scn))[\"']")
	var cur := {}; var last_comment := ""
	for i in lines.size():
		var raw := lines[i]; var st := raw.strip_edges(); var ln := i + 1
		for ms in re_scene.search_all(raw):
			if ms.get_string(1) not in scene_refs: scene_refs.append(ms.get_string(1))
		if raw.begins_with(" ") or raw.begins_with("\t"): continue
		if st.begins_with("#"):
			var ct := st.trim_prefix("#").replace("-", " ").replace("=", " ").strip_edges()
			if not ct.is_empty(): last_comment = ct
			continue
		if st.is_empty(): continue
		if not cur.is_empty(): cur.end_line = ln - 1; funcs.append(cur); cur = {}
		var me := re_ext.search(st)
		if me != null and extends_raw.is_empty():
			extends_raw = me.get_string(1).strip_edges().trim_prefix("\"").trim_suffix("\"").trim_prefix("'").trim_suffix("'")
			last_comment = ""; continue
		var mf := re_func.search(st)
		if mf != null:
			var params := []
			for p in mf.get_string(2).split(",", false):
				var pn := str(p).strip_edges().get_slice(":", 0).get_slice("=", 0).strip_edges()
				if not pn.is_empty(): params.append(pn)
			cur = {"name": mf.get_string(1), "params": params, "start_line": ln, "end_line": ln, "comment": last_comment}
		last_comment = ""
	if not cur.is_empty(): cur.end_line = lines.size(); funcs.append(cur)
	return {"rel": rel_path, "extends": extends_raw, "funcs": funcs, "scene_refs": scene_refs, "line_count": lines.size()}

# --- General Level Discovery (scenes + Play/test visits + verified code loaders) ---

static func _looks_like_level_scene(rel: String, sc_data: Dictionary, main_scene: String, referenced: Dictionary, instanced_child: Dictionary) -> bool:
	var res_p := "res://" + rel
	if res_p == main_scene or referenced.has(res_p): return true
	var nodes: Array = sc_data.get("nodes", [])
	if nodes.is_empty() or str(nodes[0].get("type", "")) in UI_TYPES or str(nodes[0].get("type", "")) not in ["Node3D", "Node2D", "Node"]: return false
	var low := rel.to_lower()
	for seg in ["levels/", "maps/", "stages/", "worlds/", "tracks/", "rooms/", "areas/", "arenas/", "zones/", "chapters/"]:
		if seg in low or low.begins_with(seg): return true
	return (not instanced_child.has(res_p)) and low.begins_with("scenes/") and nodes.size() >= 3

static func discover_levels(proj: Dictionary, file_map: Dictionary, scenes: Dictionary, scripts: Dictionary, play_visits: Array, verified_code_levels: Array = []) -> Array:
	var main_scene := str(proj.get("main_scene", "")); var main_rel := main_scene.trim_prefix("res://")
	var levels := []; var seen_scenes := {}
	for vlv in verified_code_levels:
		if vlv is Dictionary and str(vlv.get("source", "")) == "method":
			var cp: Dictionary = vlv.duplicate(true)
			if not cp.has("places"): cp.places = []
			levels.append(cp)
	var referenced := {}; var instanced_child := {}
	for srel in scripts:
		for sr in scripts[srel].get("scene_refs", []):
			var low := str(sr).to_lower()
			for kw in ["level", "stage", "track", "map", "room", "world", "arena", "chapter", "zone"]:
				if kw in low: referenced[str(sr)] = true
	for rel in scenes:
		var nodes: Array = scenes[rel].get("nodes", [])
		for ni in range(1, nodes.size()):
			var inst := str(nodes[ni].get("instance", ""))
			if not inst.is_empty(): instanced_child[inst] = true
	var srels := scenes.keys(); srels.sort()
	if main_rel in srels: srels.erase(main_rel); srels.push_front(main_rel)
	for rel in srels:
		var res_p := "res://" + str(rel)
		if seen_scenes.has(res_p) or (res_p == main_scene and not levels.is_empty()): continue
		if not _looks_like_level_scene(str(rel), scenes[rel], main_scene, referenced, instanced_child): continue
		var nodes: Array = scenes[rel].get("nodes", []); var rnode: Dictionary = nodes[0] if not nodes.is_empty() else {}
		var rname := str(rnode.get("display_name", "")).strip_edges()
		if rname.is_empty():
			var nn := str(rnode.get("name", "")).strip_edges()
			rname = humanize_name(nn if (not nn.is_empty() and nn.to_lower() not in ["main", "root", "node3d", "node2d", "world", "scene"]) else str(rel).get_file().get_basename())
		levels.append({"id": "level_" + Index.slugify(rname), "name": rname, "index": levels.size(), "source": "scene", "scene": res_p, "loader": {}, "reachable": true, "unreachable_reason": "", "visited_in_play": false, "places": []})
		seen_scenes[res_p] = true
	for pv in play_visits:
		if not (pv is Dictionary): continue
		var p_scene := str(pv.get("scene", "")).strip_edges(); var p_name := str(pv.get("name", pv.get("node_name", ""))).strip_edges()
		if p_name.is_empty() and p_scene.is_empty(): continue
		var matched := false
		var pv_is_scene := str(pv.get("source", "scene")) == "scene"
		for lv in levels:
			if (pv_is_scene and str(lv.get("source", "")) == "scene" and not p_scene.is_empty() and str(lv.scene) == p_scene) or (not p_name.is_empty() and Index.slugify(str(lv.name)) == Index.slugify(p_name)):
				lv.visited_in_play = true; matched = true; break
		if not matched:
			var disp := humanize_name(p_name if not p_name.is_empty() else p_scene.get_file().get_basename())
			var can_open := (not p_scene.is_empty()) and p_scene != main_scene and file_map.has(p_scene.trim_prefix("res://"))
			levels.append({"id": "level_" + Index.slugify(disp), "name": disp, "index": levels.size(), "source": "scene" if can_open else "play_visit", "scene": p_scene if can_open else "", "loader": {}, "reachable": can_open, "unreachable_reason": "" if can_open else "Recorded during Play — cannot be opened directly without playing to it.", "visited_in_play": true, "places": []})
	var taken := {}
	for lv in levels:
		var bid := str(lv.id); var cid := bid; var n := 2
		while taken.has(cid): cid = "%s_%d" % [bid, n]; n += 1
		taken[cid] = true; lv.id = cid
	return levels

# --- Read-only multi-level sandbox probe (nice 19, offline, closed bwrap) ---

static func probe_levels_sandboxed(host: Node, snap_dir: String, levels: Array, opts: Dictionary = {}) -> Dictionary:
	var t0 := Time.get_ticks_msec(); var cancelled: Callable = opts.get("cancelled", Callable())
	if cancelled.is_valid() and bool(cancelled.call()): return {"ok": false, "cancelled": true, "levels": {}, "scene_index": {}, "ms": 0}
	var bwrap_bin := str(opts.get("bwrap_bin", Sandbox.BWRAP))
	if not Sandbox.available(bwrap_bin).ok or not FileAccess.file_exists(snap_dir.path_join("project.godot")):
		return {"ok": false, "levels": {}, "scene_index": {}, "ms": Time.get_ticks_msec() - t0}
	var out_dir := OS.get_temp_dir().path_join("grove-cmap-%d-%d" % [OS.get_process_id(), Time.get_ticks_usec() % 1000000])
	DirAccess.make_dir_recursive_absolute(out_dir)
	var specs := []
	for lv in levels:
		if not (lv is Dictionary) or not bool(lv.get("reachable", false)): continue
		var src := str(lv.get("source", "scene"))
		if src == "scene": specs.append({"id": str(lv.id), "name": str(lv.name), "source": "scene", "scene": str(lv.scene)})
		elif src == "method" and lv.get("loader") is Dictionary:
			var ld: Dictionary = lv.loader
			specs.append({"id": str(lv.id), "name": str(lv.name), "source": "method", "scene": str(lv.scene), "method": str(ld.get("method", "")), "arg": ld.get("arg", 0), "arg_type": str(ld.get("arg_type", "int"))})
	var specs_written: bool = (not specs.is_empty()) and bool(BoxIO.write_host_file_safe(out_dir.path_join("level_calls.json"), JSON.stringify(specs).to_utf8_buffer()).ok)
	var base_run := {"game_ro_dir": snap_dir, "home_dir": out_dir, "use_cgroup": true, "nice_level": int(opts.get("nice_level", MAP_NICE)), "timeout_ms": int(opts.get("timeout_ms", PROBE_TIMEOUT_MS)), "cancelled": cancelled, "bwrap_bin": bwrap_bin}
	if not str(opts.get("godot_cache_dir", "")).is_empty(): base_run.godot_cache_dir = str(opts.godot_cache_dir)
	var argv := ["godot", "--headless", "--path", "/work", "--script", "/opt/grove/helpers/check_project.gd", "--", "--rich", "--frames", "4", "--out", "/home/sandbox/clean_probe.json"]
	if specs_written: argv.append_array(["--level-calls", "/home/sandbox/level_calls.json"])
	var probe_run := base_run.duplicate(); probe_run.argv = argv
	var res := await Sandbox.run_command(host, probe_run); var level_snaps := {}
	if not res.get("cancelled", false):
		var pr := BoxIO.read_plain_json(out_dir, "clean_probe.json")
		if pr.ok and pr.data is Dictionary and pr.data.get("levels") is Array:
			for snap in pr.data.levels:
				if snap is Dictionary and snap.has("id"): level_snaps[str(snap.id)] = snap
	var scene_index := {}
	if bool(opts.get("has_binary_scn", false)) and not res.get("cancelled", false):
		var idx_run := base_run.duplicate(); idx_run.argv = ["godot", "--headless", "--path", "/work", "--script", "/opt/grove/helpers/index_scenes.gd", "--", "--out", "/home/sandbox/scene_index.json"]
		var idx_res := await Sandbox.run_command(host, idx_run)
		if not idx_res.get("cancelled", false):
			var ir := BoxIO.read_plain_json(out_dir, "scene_index.json")
			if ir.ok and ir.data is Dictionary and ir.data.get("scenes") is Dictionary: scene_index = ir.data.scenes
	Sandbox.remove_tree(out_dir)
	return {"ok": not level_snaps.is_empty(), "cancelled": bool(res.get("cancelled", false)), "levels": level_snaps, "scene_index": scene_index, "ms": Time.get_ticks_msec() - t0}

# --- Pass 1: General Fact Builder ---

static func _make_item(id: String, name: String, category: String, kind: String) -> Dictionary:
	return {"id": id, "name": name, "auto_name": name, "user_name": "", "category": category, "level_id": "", "place_id": "", "kind": kind, "scene": "", "group": "", "files": [], "lines": [], "nodes": [], "pos": null, "aabb_min": null, "aabb_max": null, "parts": [], "relations": {}, "animations": [], "unclear": false, "status": "present", "match_keys": [], "shape_sig": ""}

static func _add_unique(arr: Array, val: String) -> void:
	var s := val.strip_edges()
	if not s.is_empty() and s not in arr: arr.append(s)

static func _add_span(item: Dictionary, file_rel: String, start_ln: int, end_ln: int) -> void:
	var clean := file_rel.trim_prefix("res://")
	if clean.is_empty() or start_ln <= 0: return
	_add_unique(item.files, clean)
	for sp in item.lines:
		if sp is Dictionary and str(sp.get("file", "")) == clean and int(sp.get("start", 0)) == start_ln and int(sp.get("end", 0)) == end_ln: return
	item.lines.append({"file": clean, "start": start_ln, "end": maxi(start_ln, end_ln)})

static func _merge_aabb(item: Dictionary, lo: Variant, hi: Variant) -> void:
	if not (lo is Array and lo.size() >= 3 and hi is Array and hi.size() >= 3): return
	if item.aabb_min == null or item.aabb_max == null:
		item.aabb_min = [float(lo[0]), float(lo[1]), float(lo[2])]; item.aabb_max = [float(hi[0]), float(hi[1]), float(hi[2])]
	else:
		item.aabb_min = [minf(float(item.aabb_min[0]), float(lo[0])), minf(float(item.aabb_min[1]), float(lo[1])), minf(float(item.aabb_min[2]), float(lo[2]))]
		item.aabb_max = [maxf(float(item.aabb_max[0]), float(hi[0])), maxf(float(item.aabb_max[1]), float(hi[1])), maxf(float(item.aabb_max[2]), float(hi[2]))]

static func _attach_node_files(item: Dictionary, nd: Dictionary, entries: Array, lscene: String) -> void:
	var ns := str(nd.get("script", "")).trim_prefix("res://")
	if not ns.is_empty(): _add_unique(item.files, ns)
	var sc := str(nd.get("scene", "")).trim_prefix("res://")
	if not sc.is_empty():
		_add_unique(item.files, sc)
		var folder := sc.get_base_dir()
		if folder.begins_with("items/"):
			for e in entries:
				var rel := str(e.rel)
				if rel.begins_with(folder + "/") and not rel.ends_with(".import") and not rel.ends_with(".uid"): _add_unique(item.files, rel)
	var cr := str(nd.get("creator", ""))
	if not cr.is_empty():
		var cf := cr.trim_prefix("res://").get_slice(":", 0); var cl := int(cr.get_slice(":", -1)) if ":" in cr else 0
		if cl > 0: _add_span(item, cf, cl, cl)
		else: _add_unique(item.files, cf)
	if item.files.is_empty() and not lscene.is_empty(): _add_unique(item.files, lscene.trim_prefix("res://"))

static func _resolved_name(nd: Dictionary, gid: String, declared_rel: Dictionary, fallback: String) -> String:
	var d := str(nd.get("display_name", "")).strip_edges()
	if d.is_empty() and not gid.is_empty() and declared_rel.get(gid) is Dictionary: d = str(declared_rel[gid].get("name", "")).strip_edges()
	return d if not d.is_empty() else humanize_name(fallback)
static func _is_backdrop_node(node: Dictionary) -> bool:
	var lo = node.get("aabb_min"); var hi = node.get("aabb_max")
	if lo is Array and hi is Array and lo.size() >= 3 and hi.size() >= 3:
		var sx := absf(float(hi[0]) - float(lo[0])); var sy := absf(float(hi[1]) - float(lo[1])); var sz := absf(float(hi[2]) - float(lo[2]))
		if maxf(sx, sz) > 60.0 or (maxf(sx, sz) > 28.0 and sy < 1.2): return true
	return false

# Group loose unnamed/primitive shapes by parent and spatial nearness into expandable items.
static func _group_loose_shapes(loose_nodes: Array, anchors: Array, level_id: String, level_scene: String) -> Array:
	if loose_nodes.is_empty(): return []
	var by_parent := {}
	for nd in loose_nodes:
		var p := str(nd.get("parent_path", ""))
		if not by_parent.has(p): by_parent[p] = []
		by_parent[p].append(nd)
	var out := []; var pkeys := by_parent.keys(); pkeys.sort(); var gidx := 0
	for pkey in pkeys:
		var bucket: Array = by_parent[pkey]; var n := bucket.size(); var vis := []; vis.resize(n); vis.fill(false)
		for i in n:
			if vis[i]: continue
			var comp := []; var q := [i]; vis[i] = true
			while not q.is_empty():
				var cur: int = q.pop_back(); comp.append(bucket[cur])
				var cur_mm := str(bucket[cur].get("type", "")) == "MultiMeshInstance3D"
				for j in n:
					if vis[j]: continue
					var j_mm := str(bucket[j].get("type", "")) == "MultiMeshInstance3D"
					if cur_mm != j_mm: continue
					if cur_mm or _vec3_dist(bucket[cur].get("pos"), bucket[j].get("pos")) <= CLUSTER_RADIUS:
						vis[j] = true; q.append(j)
			gidx += 1
			var csum := Vector3.ZERO; var cnt := 0; var all_mm := true
			var parts := []; var npaths := []; var files := []; var shapes := {}
			var it := _make_item("", "", "prop", "composite_prop")
			for nd in comp:
				var tp := str(nd.get("type", "MeshInstance3D")); if tp != "MultiMeshInstance3D": all_mm = false
				var pos = nd.get("pos")
				if pos is Array and pos.size() >= 3: csum += Vector3(float(pos[0]), float(pos[1]), float(pos[2])); cnt += 1
				var nm := str(nd.get("name", "")); var pr := {"name": nm, "type": tp}
				if pos is Array and pos.size() >= 3: pr.pos = pos
				if int(nd.get("multimesh_count", 0)) > 0: pr.count = int(nd.multimesh_count)
				parts.append(pr); _add_unique(npaths, str(nd.get("path", nm)))
				var cr := str(nd.get("creator", "")).trim_prefix("res://").get_slice(":", 0)
				if not cr.is_empty(): _add_unique(files, cr)
				var sl := nm.to_lower().get_slice("_", 0); shapes[sl] = int(shapes.get(sl, 0)) + 1
				_merge_aabb(it, nd.get("aabb_min"), nd.get("aabb_max"))
			var c := csum / float(maxi(1, cnt))
			var center := [snappedf(c.x, 0.01), snappedf(c.y, 0.01), snappedf(c.z, 0.01)]
			var parent_leaf := str(pkey).get_slice("/", -1); var word := "Scenery shapes" if all_mm else "Shape group"
			if not all_mm:
				var bn := 0
				for sk in shapes:
					if int(shapes[sk]) > bn:
						bn = int(shapes[sk])
						word = "Box structure" if "box" in sk else ("Post structure" if ("cyl" in sk or "post" in sk or "pole" in sk) else (("Lamp cluster" if comp.size() <= 3 else "Sphere group") if ("sphere" in sk or "ball" in sk) else ("Cone prop" if "cone" in sk else "Shape group")))
			var disp := (("%s scenery (%d)" % [humanize_name(parent_leaf), comp.size()]) if not parent_leaf.is_empty() else ("Batched scenery (%d)" % comp.size())) if all_mm else ""
			if not all_mm:
				var nlbl := ""; var ndist := 10.0
				for anc in anchors:
					var d := _vec3_dist(center, anc.get("pos"))
					if d < ndist: ndist = d; nlbl = str(anc.get("name", ""))
				disp = ("%s near %s" % [word, nlbl]) if not nlbl.is_empty() else (("%s in %s" % [word, humanize_name(parent_leaf)]) if not parent_leaf.is_empty() else ("%s %d" % [word, gidx]))
			var qtag := _qpos(center, 2.0)
			it.id = "prop_%s_%s_%s" % [Index.slugify(level_id.trim_prefix("level_")), Index.slugify(word), Index.slugify(parent_leaf if all_mm else qtag)]
			it.name = disp; it.auto_name = disp; it.kind = "batched_scenery" if all_mm else "composite_prop"
			it.level_id = level_id; it.scene = level_scene; it.pos = null if all_mm else center
			it.parts = parts; it.nodes = npaths; it.files = files; it.unclear = true
			if it.files.is_empty() and not level_scene.is_empty(): _add_unique(it.files, level_scene.trim_prefix("res://"))
			var sks := shapes.keys(); sks.sort(); it.shape_sig = "+".join(sks) + "x" + str(comp.size())
			it.match_keys = ["cluster|%s|%s|%s|%s" % [level_id, str(pkey), it.shape_sig, qtag]]
			out.append(it)
	return out

static func _assign_places(level: Dictionary, level_items: Array, snap_nodes: Array) -> void:
	var places := {}; var anchors := []; var lslug := str(level.id).trim_prefix("level_")
	for nd in snap_nodes:
		if str(nd.get("type", "")) == "Label3D":
			var txt := str(nd.get("label_text", "")).strip_edges()
			if txt.length() < 3 or txt.length() > 48: continue
			var clean := humanize_name(txt)
			if clean.is_empty(): continue
			var pid := "place_%s_%s" % [lslug, Index.slugify(clean)]
			if not places.has(pid): places[pid] = {"id": pid, "name": clean, "center": nd.get("pos"), "source": "sign"}; anchors.append({"id": pid, "name": clean, "pos": nd.get("pos")})
	var parent_counts := {}
	for it in level_items:
		for np in it.get("nodes", []):
			var segs := str(np).split("/", false)
			if segs.size() >= 2 and Index.slugify(str(segs[0])) != Index.slugify(str(level.name)) and str(segs[0]).to_lower() not in ["main", "world", "root", "level"]:
				parent_counts[str(segs[0])] = int(parent_counts.get(str(segs[0]), 0)) + 1
	for pnm in parent_counts:
		if int(parent_counts[pnm]) >= 2:
			var clean := humanize_name(str(pnm)); var pid := "place_%s_%s" % [lslug, Index.slugify(clean)]
			if not places.has(pid): places[pid] = {"id": pid, "name": clean, "center": null, "parent_prefix": str(pnm) + "/", "source": "scene_group"}
	var cx := 0.0; var cz := 0.0; var scnt := 0
	for it in level_items:
		if it.get("pos") is Array and it.pos.size() >= 3: cx += float(it.pos[0]); cz += float(it.pos[2]); scnt += 1
	if scnt > 0: cx /= float(scnt); cz /= float(scnt)
	for it in level_items:
		if not str(it.get("place_id", "")).is_empty(): continue
		var mp := ""
		for pid in places:
			var pref := str(places[pid].get("parent_prefix", ""))
			if not pref.is_empty():
				for np in it.get("nodes", []):
					if str(np).begins_with(pref): mp = pid; break
			if not mp.is_empty(): break
		if mp.is_empty() and it.get("pos") is Array and it.pos.size() >= 3 and not anchors.is_empty():
			var bd := 12.0
			for anc in anchors:
				var d := _vec3_dist(it.pos, anc.pos)
				if d < bd: bd = d; mp = str(anc.id)
		if mp.is_empty():
			if level_items.size() < 5 or not (it.get("pos") is Array and it.pos.size() >= 3):
				var pm := "place_%s_main" % lslug
				if not places.has(pm): places[pm] = {"id": pm, "name": "Main Area", "center": [cx, 0.0, cz], "source": "sector"}
				mp = pm
			else:
				var dx := float(it.pos[0]) - cx; var dz := float(it.pos[2]) - cz
				var sn := "Central Area" if (absf(dx) <= 4.5 and absf(dz) <= 5.5) else (("West Wing" if dx < 0.0 else "East Wing") if absf(dx) > absf(dz) * 1.15 else ("North Side" if dz < 0.0 else "South Side"))
				var ps := "place_%s_%s" % [lslug, Index.slugify(sn)]
				if not places.has(ps): places[ps] = {"id": ps, "name": sn, "center": [it.pos[0], 0.0, it.pos[2]], "source": "sector"}
				mp = ps
		it.place_id = mp
	var used := {}; for it in level_items: used[str(it.place_id)] = true
	var final_places := []; var pids := places.keys(); pids.sort()
	for pid in pids:
		if used.has(pid): final_places.append(places[pid])
	level.places = final_places

static func build_pass1(base_dir: String, upper_dir: String = "", probe_data: Dictionary = {}, play_outputs: Dictionary = {}, verified_code_levels: Array = []) -> Dictionary:
	var t0 := Time.get_ticks_msec(); var entries := Index.effective_files(base_dir, upper_dir); var file_map := {}
	for e in entries: file_map[str(e.rel)] = e
	var proj := Index._parse_project_godot(Index.read_effective_text(file_map, "project.godot"))
	var rel_doc := {}; var rel_text := Index.read_effective_text(file_map, "grove.relations.json")
	if not rel_text.strip_edges().is_empty():
		var pr = JSON.parse_string(rel_text); if pr is Dictionary: rel_doc = pr
	var sandbox_scenes: Dictionary = probe_data.get("scene_index", {}) if probe_data.get("scene_index") is Dictionary else {}
	var scenes := {}; var scripts := {}; var audio_files := []
	for e in entries:
		var rel := str(e.rel)
		if rel.begins_with(".") or "/." in rel or Sandbox.is_working_path(rel): continue
		if rel.ends_with(".tscn") or rel.ends_with(".scn"):
			if sandbox_scenes.has(rel) and sandbox_scenes[rel] is Dictionary: scenes[rel] = sandbox_scenes[rel]
			elif rel.ends_with(".tscn"): scenes[rel] = Index.scan_tscn_text(Index.read_effective_text(file_map, rel), rel)
		elif rel.ends_with(".gd"):
			var txt := Index.read_effective_text(file_map, rel)
			if not txt.is_empty(): scripts[rel] = scan_gdscript_facts(txt, rel)
		elif rel.get_extension().to_lower() in AUDIO_EXTS: audio_files.append(rel)
	audio_files.sort()

	var play_visits: Array = play_outputs.get("visited_levels", []) if play_outputs.get("visited_levels") is Array else []
	var levels := discover_levels(proj, file_map, scenes, scripts, play_visits, verified_code_levels)
	var base_by_node: Dictionary = Index.index_project(base_dir, upper_dir, [], sandbox_scenes).get("by_node", {})
	var level_snaps: Dictionary = probe_data.get("levels", {}) if probe_data.get("levels") is Dictionary else {}
	var declared_rel: Dictionary = rel_doc.get("items", {}) if rel_doc.get("items") is Dictionary else {}
	var items := {}
	var add_item := func(it: Dictionary) -> void:
		var bid := str(it.id); var cid := bid; var n := 2
		while items.has(cid): cid = "%s_%d" % [bid, n]; n += 1
		it.id = cid; items[cid] = it

	var sc_keys := scenes.keys(); sc_keys.sort()
	for srel in sc_keys:
		var nodes: Array = scenes[srel].get("nodes", [])
		if not nodes.is_empty() and str(nodes[0].get("type", "")) in UI_TYPES:
			var disp := str(nodes[0].get("display_name", "")).strip_edges()
			if disp.is_empty(): disp = humanize_name(str(srel).get_file().get_basename())
			var it := _make_item("screen_" + Index.slugify(str(srel).get_file().get_basename()), disp, "screen", "ui_scene")
			it.scene = "res://" + str(srel); _add_unique(it.files, str(srel))
			if not str(nodes[0].get("script", "")).is_empty(): _add_unique(it.files, str(nodes[0].script).trim_prefix("res://"))
			it.nodes = [str(nodes[0].get("name", ""))]; it.match_keys = ["screen|scene|" + str(srel)]; add_item.call(it)

	for raw_a in audio_files:
		var arel := str(raw_a); var stem := arel.get_file().get_basename()
		var it := _make_item("sound_" + Index.slugify(stem), humanize_name(stem), "sound", "audio_file")
		_add_unique(it.files, arel); it.match_keys = ["sound|" + arel, "sound|" + stem]; add_item.call(it)

	var gd_keys := scripts.keys(); gd_keys.sort()
	for srel in gd_keys:
		var sc: Dictionary = scripts[srel]; var fstem := str(srel).get_file().get_basename(); var kept := 0
		for fn in sc.get("funcs", []):
			var fname := str(fn.name)
			if fname in LIFECYCLE_FUNCS or fname.begins_with("_") or (int(fn.end_line) - int(fn.start_line) + 1) < MIN_FUNC_LINES: continue
			kept += 1; var disp := humanize_name(fname)
			if is_made_up_name(disp) or disp.length() <= 2: disp = "%s: %s" % [humanize_name(fstem), disp]
			var it := _make_item("func_%s_%s" % [Index.slugify(fstem), Index.slugify(fname)], disp, "rule", "function")
			it.group = str(srel).get_file(); _add_span(it, str(srel), int(fn.start_line), int(fn.end_line))
			it.match_keys = ["func|%s|%s" % [str(srel), fname]]; add_item.call(it)
		if kept == 0:
			var it := _make_item("script_" + Index.slugify(fstem), humanize_name(fstem) + " Script", "rule", "script")
			it.group = str(srel).get_file(); _add_span(it, str(srel), 1, int(sc.line_count)); it.match_keys = ["script|" + str(srel)]; add_item.call(it)

	var seen_actors := {}
	for lv in levels:
		var lid := str(lv.id); var lslug := lid.trim_prefix("level_"); var lscene := str(lv.get("scene", ""))
		var snap_nodes: Array = level_snaps.get(lid, {}).get("nodes", []) if level_snaps.get(lid) is Dictionary else []
		if snap_nodes.is_empty() and str(lv.get("source", "")) == "scene" and scenes.has(lscene.trim_prefix("res://")):
			for rn in scenes[lscene.trim_prefix("res://")].get("nodes", []):
				var par := str(rn.get("parent", ""))
				if not par.is_empty():
					snap_nodes.append({"path": str(rn.name) if par == "." else (par + "/" + str(rn.name)), "parent_path": "" if par == "." else par, "name": str(rn.name), "display_name": str(rn.get("display_name", "")), "type": str(rn.type), "scene": str(rn.get("instance", "")), "script": str(rn.get("script", "")), "grove_id": str(rn.get("grove_id", "")), "pos": rn.get("pos"), "animations": rn.get("animations", []), "has_skeleton": false, "creator": ""})
		var child_counts := {}
		for nd in snap_nodes:
			if nd is Dictionary and not str(nd.get("parent_path", "")).is_empty(): child_counts[str(nd.parent_path)] = int(child_counts.get(str(nd.parent_path), 0)) + 1
		var level_items := []; var anchors := []; var loose_shapes := []; var repeated := {}
		for nd in snap_nodes:
			if not (nd is Dictionary) or str(nd.get("path", "")).is_empty(): continue
			var npath := str(nd.path); var nm := str(nd.get("name", "")); var ntype := str(nd.get("type", "")); var gid := str(nd.get("grove_id", ""))
			var nscr := str(nd.get("script", "")).trim_prefix("res://"); var nscene := str(nd.get("scene", ""))
			var has_skel := bool(nd.get("has_skeleton", false)); var is_inst := not nscene.is_empty()
			if ntype in SKIP_NODE_TYPES or ntype in UI_TYPES or ntype in ["Label3D", "AudioStreamPlayer", "AudioStreamPlayer2D", "AudioStreamPlayer3D", "Node"] or Index.slugify(nm) == Index.slugify(str(lv.name)): continue
			if gid.is_empty() and (_is_backdrop_node(nd) or (not is_inst and nscr.is_empty() and not has_skel and ntype in ["Node3D", "Node2D"] and nd.get("aabb_min") == null and int(child_counts.get(npath, 0)) > 0)): continue
			if gid.is_empty() and not is_inst and nscr.is_empty() and not has_skel:
				if (ntype == "MultiMeshInstance3D" and _is_primitive_name(nm)) or (is_made_up_name(nm) and ntype in ["MeshInstance3D", "CSGBox3D", "CSGSphere3D", "CSGCylinder3D", "CSGMesh3D", "StaticBody3D"]):
					loose_shapes.append(nd); continue
			if has_skel or ntype in ["CharacterBody3D", "CharacterBody2D"]:
				var raw_n := nm if not nm.begins_with("@") else (nscene.get_file().get_basename() if is_inst else (nscr.get_file().get_basename() if not nscr.is_empty() else "Character"))
				var disp := _resolved_name(nd, gid, declared_rel, raw_n)
				var dup_anon := nm.begins_with("@"); var ckey := (gid if not gid.is_empty() else Index.slugify(disp)) + (("_" + _qpos(nd.get("pos"), 1.0)) if dup_anon else "")
				if not dup_anon and seen_actors.has(ckey) and str(items[seen_actors[ckey]].get("level_id", "")) != lid:
					_add_unique(items[seen_actors[ckey]].nodes, npath); continue
				var idx_cid := str(base_by_node.get("%s|%s" % [lscene, npath], "")) if (gid.is_empty() and not dup_anon) else ""
				var ch := _make_item(gid if not gid.is_empty() else (idx_cid if not idx_cid.is_empty() else ("char_" + ckey)), disp, "character", "actor")
				ch.level_id = lid; ch.scene = nscene if is_inst else lscene; ch.pos = nd.get("pos"); ch.aabb_min = nd.get("aabb_min"); ch.aabb_max = nd.get("aabb_max")
				ch.animations = nd.get("animations", []).duplicate(); ch.parts = nd.get("parts", []).duplicate()
				_add_unique(ch.nodes, npath); _attach_node_files(ch, nd, entries, lscene); ch.unclear = dup_anon or is_made_up_name(disp)
				ch.match_keys = ["char|" + (gid if not gid.is_empty() else ckey), "node|%s|%s" % [lid, npath]]
				add_item.call(ch); level_items.append(ch); anchors.append({"name": disp, "pos": ch.pos})
				if not dup_anon: seen_actors[ckey] = ch.id
				continue
			var clean_nm := nm
			if clean_nm.begins_with("@"):
				if not is_inst and nscr.is_empty() and gid.is_empty():
					var cr_tag := str(nd.get("creator", "")).strip_edges()
					if not cr_tag.is_empty():
						for egk in repeated:
							if str(repeated[egk][0].get("creator", "")) == cr_tag and str(repeated[egk][0].get("type", "")) == ntype: repeated[egk].append(nd); break
					continue
				clean_nm = nscene.get_file().get_basename() if is_inst else nscr.get_file().get_basename()
			var base_nm := RegEx.create_from_string("[_\\- ]*[0-9]+$").sub(clean_nm, "", true).strip_edges()
			var has_num := base_nm != clean_nm
			var gk := gid if not gid.is_empty() else (("inst|" + nscene) if is_inst else (("num|" + Index.slugify(base_nm)) if (has_num and not base_nm.is_empty()) else ("node|" + npath)))
			if not repeated.has(gk): repeated[gk] = []
			repeated[gk].append(nd)
		var rkeys := repeated.keys(); rkeys.sort()
		for gk in rkeys:
			var grp: Array = repeated[gk]; var first: Dictionary = grp[0]; var gid := str(first.get("grove_id", ""))
			var bn := RegEx.create_from_string("[_\\- ]*[0-9]+$").sub(str(first.name), "", true).strip_edges()
			var disp := _resolved_name(first, gid, declared_rel, bn if not bn.is_empty() else str(first.name))
			var idx_pid := str(base_by_node.get("%s|%s" % [lscene, str(first.path)], "")) if (gid.is_empty() and grp.size() == 1) else ""
			var pit := _make_item(gid if not gid.is_empty() else (idx_pid if not idx_pid.is_empty() else ("prop_%s_%s" % [lslug, Index.slugify(disp)])), disp, "prop", "scene_prop" if not str(first.get("scene", "")).is_empty() else "prop")
			pit.level_id = lid; pit.scene = str(first.scene) if not str(first.get("scene", "")).is_empty() else lscene
			pit.pos = first.get("pos"); pit.animations = first.get("animations", []).duplicate()
			for nd in grp:
				_add_unique(pit.nodes, str(nd.path)); _merge_aabb(pit, nd.get("aabb_min"), nd.get("aabb_max")); _attach_node_files(pit, nd, entries, lscene)
				if grp.size() > 1: pit.parts.append({"name": str(nd.name), "type": str(nd.type), "pos": nd.get("pos")})
				elif nd.get("parts") is Array and not nd.parts.is_empty(): pit.parts = nd.parts.duplicate()
			if not gid.is_empty() and declared_rel.get(gid) is Dictionary and declared_rel[gid].get("relations") is Dictionary: pit.relations = declared_rel[gid].relations.duplicate(true)
			pit.unclear = is_made_up_name(disp) or disp.to_lower() in ["thing", "prop", "obj", "block", "shape", "piece"]
			pit.match_keys = [("gid|" + gid) if not gid.is_empty() else ("node|%s|%s" % [lid, str(first.path)])]
			if grp.size() > 1 or not gid.is_empty(): _add_unique(pit.match_keys, "prop|%s|%s" % [lid, Index.slugify(disp)])
			add_item.call(pit); level_items.append(pit); anchors.append({"name": disp, "pos": pit.pos})
		for cl in _group_loose_shapes(loose_shapes, anchors, lid, lscene): add_item.call(cl); level_items.append(cl)
		_assign_places(lv, level_items, snap_nodes)

	for raw_id in declared_rel:
		var did := str(raw_id).strip_edges()
		if did.is_empty() or not (declared_rel[raw_id] is Dictionary): continue
		var d: Dictionary = declared_rel[raw_id]
		if items.has(did):
			if d.get("relations") is Dictionary: items[did].relations = d.relations.duplicate(true)
			continue
		var it := _make_item(did, str(d.get("name", humanize_name(did))), "rule", str(d.get("kind", "declared")))
		it.group = "grove.relations.json"; it.scene = str(d.get("scene", ""))
		if d.get("files") is Array:
			for fp in d.files: _add_unique(it.files, str(fp).trim_prefix("res://"))
		if d.get("relations") is Dictionary: it.relations = d.relations.duplicate(true)
		it.match_keys = ["gid|" + did]; add_item.call(it)

	var out := empty_map(str(proj.title), str(proj.main_scene))
	out.built_at = Time.get_datetime_string_from_system(true, true) + "Z"
	out.pass1_ms = Time.get_ticks_msec() - t0; out.levels = levels; out.items = items
	return out

# --- Stable ID Reconciliation, Gone Preservation & User Rename Precedence ---

static func reconcile(prev_map: Dictionary, fresh_map: Dictionary) -> Dictionary:
	if prev_map.is_empty() or not (prev_map.get("items") is Dictionary) or prev_map.items.is_empty():
		var first: Dictionary = fresh_map.duplicate(true)
		if not (first.get("user_renames") is Dictionary): first.user_renames = {}
		return first
	var out: Dictionary = fresh_map.duplicate(true)
	var prev_items: Dictionary = prev_map.get("items", {}); var fresh_items: Dictionary = fresh_map.get("items", {})
	var user_renames: Dictionary = prev_map.get("user_renames", {}).duplicate(true) if prev_map.get("user_renames") is Dictionary else {}
	var prev_by_key := {}; var prev_by_node := {}
	for pid in prev_items:
		var pit: Dictionary = prev_items[pid]
		var un := str(pit.get("user_name", "")).strip_edges()
		if not un.is_empty() and not user_renames.has(pid): user_renames[pid] = un
		for mk in pit.get("match_keys", []):
			if not str(mk).is_empty() and not prev_by_key.has(str(mk)): prev_by_key[str(mk)] = str(pid)
		for np in pit.get("nodes", []):
			var nk := str(pit.get("level_id", "")) + "|" + str(np)
			if not str(np).is_empty() and not prev_by_node.has(nk): prev_by_node[nk] = str(pid)
	var claimed := {}; var f2p := {}; var fids: Array = fresh_items.keys(); fids.sort()
	var can_claim := func(c: String, fit: Dictionary) -> bool:
		return (not c.is_empty()) and (not claimed.has(c)) and prev_items.has(c) and str(prev_items[c].get("category", "")) == str(fit.get("category", ""))
	for fid in fids:
		var fit: Dictionary = fresh_items[fid]; var m := ""
		for mk in fit.get("match_keys", []):
			var c := str(prev_by_key.get(str(mk), ""))
			if can_claim.call(c, fit): m = c; break
		if m.is_empty() and can_claim.call(str(fid), fit): m = str(fid)
		if not m.is_empty(): claimed[m] = true; f2p[fid] = m
	for fid in fids:
		if f2p.has(fid): continue
		var fit: Dictionary = fresh_items[fid]
		for np in fit.get("nodes", []):
			var c := str(prev_by_node.get(str(fit.get("level_id", "")) + "|" + str(np), ""))
			if can_claim.call(c, fit): claimed[c] = true; f2p[fid] = c; break
	for fid in fids:
		if f2p.has(fid) or not (fresh_items[fid].get("pos") is Array and fresh_items[fid].pos.size() >= 3): continue
		var fit: Dictionary = fresh_items[fid]; var bpid := ""; var bsc := INF
		for pid in prev_items:
			if not can_claim.call(str(pid), fit) or str(prev_items[pid].get("level_id", "")) != str(fit.get("level_id", "")): continue
			var pit: Dictionary = prev_items[pid]; var d := _vec3_dist(fit.pos, pit.get("pos"))
			if d > RECONCILE_DIST: continue
			var sk := str(pit.get("kind", "")) == str(fit.get("kind", ""))
			var ss := (not str(fit.get("scene", "")).is_empty()) and str(pit.get("scene", "")) == str(fit.get("scene", ""))
			var sh := (not str(fit.get("shape_sig", "")).is_empty()) and str(pit.get("shape_sig", "")) == str(fit.get("shape_sig", ""))
			if (str(pit.get("status", "")) == "gone" and not (sk or ss or sh)) or (not sk and not ss and not sh and d > 0.75): continue
			var sc := d - (0.8 if ss else 0.0) - (0.6 if sh else 0.0) - (0.3 if sk else 0.0)
			if sc < bsc: bsc = sc; bpid = str(pid)
		if not bpid.is_empty(): claimed[bpid] = true; f2p[fid] = bpid
	var reserved := {}; for pid in prev_items: reserved[str(pid)] = true
	for fid in f2p: reserved[str(f2p[fid])] = true
	var final_items := {}
	for fid in fids:
		var fit: Dictionary = fresh_items[fid].duplicate(true); var final_id := str(f2p.get(fid, ""))
		if final_id.is_empty():
			var cid := str(fid); var n := 2
			while reserved.has(cid): cid = "%s_%d" % [str(fid), n]; n += 1
			reserved[cid] = true; final_id = cid
		fit.id = final_id; fit.status = "present"
		if prev_items.has(final_id):
			var p0: Dictionary = prev_items[final_id]
			if bool(fit.get("unclear", false)) and not bool(p0.get("unclear", true)) and not is_made_up_name(str(p0.get("auto_name", ""))):
				fit.auto_name = str(p0.auto_name); fit.name = str(p0.auto_name); fit.unclear = false
		final_items[final_id] = fit
	var now_iso := Time.get_datetime_string_from_system(true, true) + "Z"
	for pid in prev_items:
		if claimed.has(pid): continue
		var g: Dictionary = prev_items[pid].duplicate(true); g.id = str(pid); g.status = "gone"
		if str(g.get("gone_at", "")).is_empty(): g.gone_at = now_iso
		final_items[str(pid)] = g
	for iid in final_items:
		var un := str(user_renames.get(iid, "")).strip_edges()
		if not un.is_empty(): final_items[iid].user_name = un; final_items[iid].name = un; final_items[iid].unclear = false
	var cur_lids := {}; for lv in out.levels: cur_lids[str(lv.id)] = true
	for plv in prev_map.get("levels", []):
		if plv is Dictionary and bool(plv.get("visited_in_play", false)) and not str(plv.get("id", "")).is_empty():
			var plid := str(plv.id)
			if cur_lids.has(plid):
				for lv in out.levels:
					if str(lv.id) == plid: lv.visited_in_play = true; break
			else: out.levels.append(plv.duplicate(true)); cur_lids[plid] = true
	out.items = final_items; out.user_renames = user_renames
	return out

static func apply_user_rename(map_data: Dictionary, item_id: String, new_name: String) -> Dictionary:
	var clean := _sanitize_label(new_name, 64)
	if clean.is_empty(): return {"ok": false, "error": "Enter a non-empty name."}
	if not (map_data.get("items") is Dictionary) or not map_data.items.has(item_id): return {"ok": false, "error": "Item '%s' not found in map." % item_id}
	if not (map_data.get("user_renames") is Dictionary): map_data.user_renames = {}
	map_data.user_renames[item_id] = clean
	var it: Dictionary = map_data.items[item_id]; it.user_name = clean; it.name = clean; it.unclear = false
	return {"ok": true, "id": item_id, "name": clean}

# --- Pass 2: One Small-Model Question (Strictly Verified Against Real Facts) ---

static func pick_cheap_model(provider: String, current_model: String = "") -> Dictionary:
	match provider:
		"gemini": return {"ok": true, "provider": "gemini", "model": "gemini-3.5-flash-lite"}
		"claude": return {"ok": true, "provider": "claude", "model": "claude-haiku-5-5"}
		"venice": return {"ok": true, "provider": "venice", "model": "deepseek-v4-1-flash-uncensored"}
		"chatgpt", "ollama", "gguf", "local": return {"ok": true, "provider": provider, "model": current_model}
		_: return {"ok": false, "provider": "", "model": ""}

static func _collect_snapshot_truth(snap_dir: String, map_data: Dictionary, probe_levels: Dictionary = {}) -> Dictionary:
	var file_lines := {}; var code_excerpts := []; var used := 0
	for e in Index.effective_files(snap_dir):
		var rel := str(e.rel)
		if rel.begins_with(".") or "/." in rel or Sandbox.is_working_path(rel): continue
		file_lines[rel] = 0
		if rel.ends_with(".gd"):
			var r := BoxIO.read_regular_text(str(e.root), rel, 262144)
			if r.ok:
				var lns := str(r.text).replace("\r\n", "\n").split("\n"); file_lines[rel] = lns.size()
				if used < MAX_CODE_PACKET_CHARS:
					var num := PackedStringArray()
					for i in lns.size(): num.append("%d: %s" % [i + 1, lns[i]])
					var chunk := "\n".join(num)
					if chunk.length() > MAX_CODE_PACKET_CHARS - used: chunk = chunk.left(MAX_CODE_PACKET_CHARS - used) + "\n..."
					code_excerpts.append({"file": rel, "lines": lns.size(), "code": chunk}); used += chunk.length()
	var valid_nodes := {}
	for id in map_data.get("items", {}):
		for np in map_data.items[id].get("nodes", []): valid_nodes[str(np)] = true
	for lid in probe_levels:
		if probe_levels[lid] is Dictionary:
			for nd in probe_levels[lid].get("nodes", []):
				if nd is Dictionary and not str(nd.get("path", "")).is_empty(): valid_nodes[str(nd.path)] = true
	return {"file_lines": file_lines, "code_excerpts": code_excerpts, "valid_nodes": valid_nodes}

static func build_model_packet(map_data: Dictionary, truth: Dictionary) -> Dictionary:
	var items_summary := []; var map_items: Dictionary = map_data.get("items", {}); var ids: Array = map_items.keys(); ids.sort()
	for id in ids:
		var it: Dictionary = map_items[id]
		if str(it.get("status", "present")) == "present":
			items_summary.append({"id": id, "name": str(it.name), "category": str(it.category), "kind": str(it.kind), "level_id": str(it.level_id), "unclear": bool(it.unclear), "pos": it.pos, "files": it.files, "lines": it.lines, "nodes": it.nodes.slice(0, 6), "parts_n": it.parts.size()})
	var sys := "Organize a Godot game's map from verified facts and code. Return ONLY strict JSON with optional keys: \"levels\" ([{\"name\",\"method\",\"arg\",\"arg_type\",\"scene\"}]), \"names\" ({\"<existing_id>\":{\"name\",\"category\",\"place\"}}), \"items\" ([{\"id\",\"name\",\"category\",\"kind\",\"level_id\",\"place\",\"files\",\"lines\":[{\"file\",\"start\",\"end\"}],\"nodes\",\"pos\",\"replaces\"}]), \"merges\" ([{\"ids\":[...],\"name\"}]). Valid categories: character, prop, fight, conversation, screen, sound, rule. Never invent IDs, files, lines, or nodes."
	var prompt := "Game: %s (main_scene: %s)\nLevels: %s\nPass-1 items: %s\nCode:\n%s" % [str(map_data.get("title", "")), str(map_data.get("main_scene", "")), JSON.stringify(map_data.get("levels", [])), JSON.stringify(items_summary), JSON.stringify(truth.get("code_excerpts", []))]
	return {"system": sys, "prompt": prompt}

static func parse_model_json(raw_reply: String) -> Dictionary:
	var s := raw_reply.strip_edges()
	if s.begins_with("```"):
		s = s.trim_prefix("```json").trim_prefix("```")
		if s.ends_with("```"): s = s.substr(0, s.length() - 3)
		s = s.strip_edges()
	if s.is_empty(): return {"ok": false, "error": "Empty model reply."}
	var j := JSON.new()
	return {"ok": true, "doc": j.data} if (j.parse(s) == OK and j.data is Dictionary) else {"ok": false, "error": "Model reply is not valid JSON."}

static func extract_candidate_code_levels(doc: Dictionary, main_scene: String, file_lines: Dictionary) -> Array:
	var out := []; var id_re := RegEx.create_from_string("^[A-Za-z_][A-Za-z0-9_]*$")
	if not (doc.get("levels") is Array): return out
	for ent in doc.levels:
		if not (ent is Dictionary): continue
		var nm := _sanitize_label(str(ent.get("name", "")), 48); var meth := str(ent.get("method", "")).strip_edges()
		var at := str(ent.get("arg_type", "int")).strip_edges().to_lower(); var sc := str(ent.get("scene", main_scene)).strip_edges()
		if sc.is_empty(): sc = main_scene
		if nm.length() < 2 or is_made_up_name(nm) or id_re.search(meth) == null or at not in ["int", "string", "none"] or not file_lines.has(sc.trim_prefix("res://")): continue
		out.append({"id": "level_" + Index.slugify(nm), "name": nm, "index": out.size(), "source": "method", "scene": sc, "loader": {"method": meth, "arg": ent.get("arg", 0), "arg_type": at}, "reachable": true, "unreachable_reason": "", "visited_in_play": false, "places": []})
	return out

static func apply_model_answer(map_data: Dictionary, doc: Dictionary, truth: Dictionary) -> Dictionary:
	var accepted := []; var rejected := []; var merged := []
	var items: Dictionary = map_data.get("items", {}); var file_lines: Dictionary = truth.get("file_lines", {}); var valid_nodes: Dictionary = truth.get("valid_nodes", {})
	var valid_levels := {}; for lv in map_data.get("levels", []): valid_levels[str(lv.get("id", ""))] = lv
	if doc.get("names") is Dictionary:
		for raw_id in doc.names:
			var id := str(raw_id).strip_edges()
			if not items.has(id): rejected.append({"id": id, "reason": "unknown_id"}); continue
			var it: Dictionary = items[id]
			if not str(it.get("user_name", "")).is_empty(): rejected.append({"id": id, "reason": "user_renamed"}); continue
			if not bool(it.get("unclear", false)) and str(it.get("kind", "")) not in ["function", "script", "declared"]: rejected.append({"id": id, "reason": "already_clear"}); continue
			var val = doc.names[raw_id]
			var sname := _sanitize_label(str(val) if val is String else (str(val.get("name", "")) if val is Dictionary else ""), 64)
			if sname.length() < 2 or is_made_up_name(sname): rejected.append({"id": id, "reason": "invalid_or_made_up_name"}); continue
			it.auto_name = sname; it.name = sname; it.unclear = false
			if val is Dictionary:
				var cat := str(val.get("category", "")).strip_edges().to_lower()
				if cat in VALID_CATEGORIES: it.category = cat
				var knd := _sanitize_label(str(val.get("kind", "")), 32).to_lower().replace(" ", "_")
				if not knd.is_empty(): it.kind = knd
				var pl := _sanitize_label(str(val.get("place", "")), 48)
				if pl.length() >= 2 and not is_made_up_name(pl) and not str(it.level_id).is_empty(): _apply_verified_place(map_data, it, pl)
			accepted.append({"id": id, "name": sname, "action": "rename"})
	var replaced_funcs := {}
	if doc.get("items") is Array:
		for raw_it in doc.items:
			if not (raw_it is Dictionary): continue
			var sname := _sanitize_label(str(raw_it.get("name", "")), 64); var cat := str(raw_it.get("category", "")).strip_edges().to_lower()
			if sname.length() < 2 or is_made_up_name(sname) or cat not in VALID_CATEGORIES: rejected.append({"name": sname, "reason": "invalid_name_or_category"}); continue
			var lid := str(raw_it.get("level_id", "")).strip_edges()
			if not lid.is_empty() and not valid_levels.has(lid): rejected.append({"name": sname, "reason": "unknown_level"}); continue
			var ok_refs := true; var vfiles := []; var vlines := []; var vnodes := []
			for sp in raw_it.get("lines", []):
				if not (sp is Dictionary): ok_refs = false; break
				var frel := str(sp.get("file", "")).trim_prefix("res://"); var sl := int(sp.get("start", 0)); var el := int(sp.get("end", sl)); var ml := int(file_lines.get(frel, -1))
				if ml <= 0 or sl < 1 or el < sl or el > ml: ok_refs = false; break
				vlines.append({"file": frel, "start": sl, "end": el}); _add_unique(vfiles, frel)
			if ok_refs:
				for rf in raw_it.get("files", []):
					var frel := str(rf).trim_prefix("res://")
					if not file_lines.has(frel): ok_refs = false; break
					_add_unique(vfiles, frel)
			if ok_refs:
				for rn in raw_it.get("nodes", []):
					if not valid_nodes.has(str(rn).strip_edges()): ok_refs = false; break
					_add_unique(vnodes, str(rn).strip_edges())
			if not ok_refs or (vfiles.is_empty() and vnodes.is_empty()): rejected.append({"name": sname, "reason": "unverified_file_line_or_node"}); continue
			var raw_id := Index.slugify(str(raw_it.get("id", "%s_%s" % [cat, sname])))
			if items.has(raw_id) and not str(items[raw_id].get("user_name", "")).is_empty(): rejected.append({"id": raw_id, "reason": "user_renamed"}); continue
			var nit := _make_item(raw_id, sname, cat, _sanitize_label(str(raw_it.get("kind", cat)), 32).to_lower().replace(" ", "_"))
			nit.level_id = lid; nit.scene = str(valid_levels[lid].get("scene", "")) if valid_levels.has(lid) else ""
			nit.files = vfiles; nit.lines = vlines; nit.nodes = vnodes
			if raw_it.get("pos") is Array and raw_it.pos.size() >= 3:
				var p: Array = raw_it.pos; nit.pos = [float(p[0]), float(p[1]), float(p[2])]
				nit.aabb_min = [float(p[0]) - 0.8, float(p[1]), float(p[2]) - 0.8]; nit.aabb_max = [float(p[0]) + 0.8, float(p[1]) + 1.8, float(p[2]) + 0.8]
			if raw_it.get("parts") is Array:
				for pt in raw_it.parts.slice(0, 16):
					if pt is Dictionary and not str(pt.get("name", "")).is_empty(): nit.parts.append({"name": _sanitize_label(str(pt.name), 48), "type": _sanitize_label(str(pt.get("type", "part")), 24)})
			if not lid.is_empty():
				var pl_s := _sanitize_label(str(raw_it.get("place", "")), 48)
				_apply_verified_place(map_data, nit, pl_s if (pl_s.length() >= 2 and not is_made_up_name(pl_s)) else "Main Area")
			nit.match_keys = ["model|%s|%s|%s" % [cat, str(vfiles[0]) if not vfiles.is_empty() else "", raw_id]]
			items[raw_id] = nit; accepted.append({"id": raw_id, "name": sname, "action": "item"})
			if raw_it.get("replaces") is Array:
				for rep_id in raw_it.replaces:
					var rid := str(rep_id).strip_edges()
					if items.has(rid) and str(items[rid].get("user_name", "")).is_empty() and str(items[rid].get("kind", "")) in ["function", "script", "declared"]: replaced_funcs[rid] = true
	for rid in replaced_funcs: items.erase(rid)
	var already_merged := {}
	if doc.get("merges") is Array:
		for m in doc.merges:
			if not (m is Dictionary): continue
			var mids = m.get("ids", []); var mname := _sanitize_label(str(m.get("name", "")), 64)
			if not (mids is Array) or mids.size() < 2 or mname.length() < 2 or is_made_up_name(mname): rejected.append({"ids": mids, "reason": "invalid_merge_spec"}); continue
			var ok_m := true; var blv := ""; var rpos = null; var cids := []
			for raw_mid in mids:
				var mid := str(raw_mid).strip_edges()
				if not items.has(mid) or already_merged.has(mid) or mid in cids: ok_m = false; break
				var mit: Dictionary = items[mid]
				if not bool(mit.get("unclear", false)) or not str(mit.get("user_name", "")).is_empty(): ok_m = false; break
				if blv.is_empty(): blv = str(mit.get("level_id", "")); rpos = mit.get("pos")
				elif str(mit.get("level_id", "")) != blv or _vec3_dist(rpos, mit.get("pos")) > MERGE_MAX_DIST: ok_m = false; break
				cids.append(mid)
			if not ok_m or cids.size() < 2: rejected.append({"ids": mids, "reason": "merge_failed_reality_check"}); continue
			var keep: Dictionary = items[cids[0]]; keep.auto_name = mname; keep.name = mname; keep.unclear = false
			for idx in range(1, cids.size()):
				var drop: Dictionary = items[cids[idx]]
				for p in drop.get("parts", []): keep.parts.append(p)
				for np in drop.get("nodes", []): _add_unique(keep.nodes, str(np))
				for fp in drop.get("files", []): _add_unique(keep.files, str(fp))
				_merge_aabb(keep, drop.get("aabb_min"), drop.get("aabb_max"))
				items.erase(cids[idx]); already_merged[cids[idx]] = true
			already_merged[cids[0]] = true; merged.append({"kept": cids[0], "merged": cids, "name": mname})
	return {"ok": true, "accepted": accepted, "rejected": rejected, "merged": merged}

static func _apply_verified_place(map_data: Dictionary, item: Dictionary, place_name: String) -> void:
	for lv in map_data.get("levels", []):
		if str(lv.get("id", "")) != str(item.level_id): continue
		var pid := "place_%s_%s" % [str(lv.id).trim_prefix("level_"), Index.slugify(place_name)]
		var exists := false
		for pl in lv.get("places", []):
			if str(pl.get("id", "")) == pid: exists = true; break
		if not exists: lv.places.append({"id": pid, "name": place_name, "center": item.pos, "source": "model_verified"})
		item.place_id = pid; return

# --- Context, Pick Targets, Summary & End-to-End Build ---

static func item_chat_context(map_data: Dictionary, item_id: String) -> Dictionary:
	if item_id.is_empty() or not (map_data.get("items") is Dictionary) or not map_data.items.has(item_id): return {}
	var it: Dictionary = map_data.items[item_id]; var lv_name := ""; var pl_name := ""
	for lv in map_data.get("levels", []):
		if str(lv.get("id", "")) == str(it.get("level_id", "")):
			lv_name = str(lv.get("name", ""))
			for pl in lv.get("places", []):
				if str(pl.get("id", "")) == str(it.get("place_id", "")): pl_name = str(pl.get("name", "")); break
			break
	return {"id": str(it.id), "name": str(it.name), "category": str(it.category), "kind": str(it.kind), "level": lv_name, "level_id": str(it.get("level_id", "")), "place": pl_name, "scene": str(it.get("scene", "")), "files": it.get("files", []).duplicate(), "lines": it.get("lines", []).duplicate(true), "nodes": it.get("nodes", []).duplicate(), "pos": it.get("pos"), "relations": it.get("relations", {}).duplicate(true), "status": str(it.get("status", "present"))}

static func level_pick_targets(map_data: Dictionary, level_id: String) -> Array:
	var out := []; var items: Dictionary = map_data.get("items", {}); var ids: Array = items.keys(); ids.sort()
	for id in ids:
		var it: Dictionary = items[id]
		if str(it.get("status", "present")) != "present" or str(it.get("level_id", "")) != level_id: continue
		if it.get("pos") is Array and it.pos.size() >= 3:
			var rec := {"id": str(it.id), "name": str(it.name), "kind": str(it.kind), "pos": it.pos}
			if it.get("aabb_min") is Array and it.get("aabb_max") is Array: rec.aabb_min = it.aabb_min; rec.aabb_max = it.aabb_max
			out.append(rec)
	return out

static func level_call_arg(level: Dictionary) -> String:
	if str(level.get("source", "")) != "method": return ""
	var ld: Dictionary = level.get("loader", {}) if level.get("loader") is Dictionary else {}
	var m := str(ld.get("method", "")).strip_edges()
	return "" if m.is_empty() else ("%s:%s:%s" % [m, str(ld.get("arg_type", "none")), str(ld.get("arg", ""))])

static func summarize_counts(map_data: Dictionary) -> Dictionary:
	var items: Dictionary = map_data.get("items", {}); var present := 0; var gone := 0; var made_up := 0; var unclear := 0; var by_cat := {}
	for id in items:
		var it: Dictionary = items[id]
		if str(it.get("status", "present")) == "gone": gone += 1; continue
		present += 1; var c := str(it.get("category", "prop")); by_cat[c] = int(by_cat.get(c, 0)) + 1
		if is_made_up_name(str(it.get("name", ""))): made_up += 1
		if bool(it.get("unclear", false)): unclear += 1
	return {"levels": map_data.get("levels", []).size(), "present": present, "gone": gone, "made_up": made_up, "unclear": unclear, "by_category": by_cat}

static func build_clean_map(host: Node, project_dir: String, upper_dir: String = "", opts: Dictionary = {}) -> Dictionary:
	var t0 := Time.get_ticks_msec(); var dirs := FreeMake.layout(project_dir)
	var prev_loaded := load_map(project_dir); var prev_map: Dictionary = prev_loaded.map if prev_loaded.ok else {}
	var play_out: Dictionary = opts.get("play_outputs", {}) if opts.get("play_outputs") is Dictionary else {}
	if play_out.is_empty(): play_out = FreeMake.inspect_play_outputs(project_dir)
	var mtimes := FreeWatch.scan_workspace_mtimes(dirs.game, upper_dir)
	var fp := _compute_fingerprint(mtimes, play_out.get("visited_levels", []))
	var prev_code_levels := []
	for plv in prev_map.get("levels", []):
		if plv is Dictionary and str(plv.get("source", "")) == "method" and bool(plv.get("reachable", false)): prev_code_levels.append(plv)
	var snap_dir := str(opts.get("snap_dir", "")); var own_snap := snap_dir.is_empty()
	if own_snap:
		snap_dir = OS.get_temp_dir().path_join("grove-cmap-snap-%d-%d" % [OS.get_process_id(), Time.get_ticks_usec() % 1000000])
		var sr := FreeWatch.make_readonly_snapshot(dirs.game, upper_dir, dirs.godot_cache, snap_dir)
		if not sr.ok: return {"ok": false, "error": str(sr.get("error", "Snapshot failed.")), "map": prev_map}
	elif not DirAccess.dir_exists_absolute(snap_dir):
		return {"ok": false, "error": "Snapshot directory missing.", "map": prev_map}
	var has_scn := false
	for k in mtimes:
		if str(k).ends_with(".scn"): has_scn = true; break
	var static_pre := build_pass1(snap_dir, "", {}, play_out, prev_code_levels)
	var probe := {"ok": false, "levels": {}, "scene_index": {}, "ms": 0}
	if not bool(opts.get("skip_sandbox_probe", false)) and host != null:
		var popts := opts.duplicate(); popts.has_binary_scn = has_scn
		probe = await probe_levels_sandboxed(host, snap_dir, static_pre.levels, popts)
	var ok_code_levels := []
	for clv in prev_code_levels:
		var sn: Dictionary = probe.get("levels", {}).get(str(clv.id), {})
		if bool(sn.get("ok", false)) and not sn.get("nodes", []).is_empty(): ok_code_levels.append(clv)
	var fresh := build_pass1(snap_dir, "", probe, play_out, ok_code_levels)
	fresh.probe_ms = int(probe.get("ms", 0)); fresh.source_fingerprint = fp

	var pass2_res := {"ok": true, "called": false}; var ask_fn: Callable = opts.get("ask_fn", Callable()); var model_label := str(opts.get("model_label", "stand-in"))
	var skip_p2_fn: Callable = opts.get("should_skip_pass2", Callable())
	var skip_p2 := bool(opts.get("skip_pass2", false)) or (skip_p2_fn.is_valid() and bool(skip_p2_fn.call()))
	if not skip_p2:
		if not ask_fn.is_valid():
			var pick := pick_cheap_model(str(opts.get("provider", "")), str(opts.get("current_model", ""))); var mhost = opts.get("model_host", host)
			if pick.ok and mhost != null and mhost.get("model") != null:
				model_label = "%s:%s" % [str(pick.provider), str(pick.model)]; var cm := str(pick.model)
				ask_fn = func(sys: String, prompt: String, imgs: Array) -> Dictionary: return await mhost.model.ask_free(sys, prompt, imgs, cm, {}, {"silent": true})
		if ask_fn.is_valid():
			var p2_t0 := Time.get_ticks_msec(); var truth := _collect_snapshot_truth(snap_dir, fresh, probe.get("levels", {}))
			var pkt := build_model_packet(fresh, truth); var imgs := []
			if opts.get("level_png_bytes") is PackedByteArray and not opts.level_png_bytes.is_empty():
				imgs.append({"mime_type": "image/png", "data": Marshalls.raw_to_base64(opts.level_png_bytes), "label": "Current 3D level overview"})
			var reply: Dictionary = await ask_fn.call(str(pkt.system), str(pkt.prompt), imgs); fresh.pass2_ms = Time.get_ticks_msec() - p2_t0
			if not (reply is Dictionary) or reply.has("error"):
				fresh.model_status = "fallback_after_error"; pass2_res = {"ok": false, "called": true, "fallback": true, "error": str(reply.get("error", "Model call failed."))}
			else:
				var pj := parse_model_json(str(reply.get("raw", reply.get("text", ""))))
				if not pj.ok: fresh.model_status = "fallback_invalid_reply"; pass2_res = {"ok": false, "called": true, "fallback": true, "error": str(pj.error)}
				else:
					var doc: Dictionary = pj.doc; var cand_lvs := extract_candidate_code_levels(doc, str(fresh.main_scene), truth.file_lines); var rej_lvs := []
					if not cand_lvs.is_empty() and not bool(opts.get("skip_sandbox_probe", false)) and host != null:
						var popts2 := opts.duplicate(); popts2.has_binary_scn = false
						var lp := await probe_levels_sandboxed(host, snap_dir, cand_lvs, popts2); fresh.probe_ms += int(lp.get("ms", 0)); var verified_lvs := []
						for clv in cand_lvs:
							var sn: Dictionary = lp.get("levels", {}).get(str(clv.id), {})
							if bool(sn.get("ok", false)) and not sn.get("nodes", []).is_empty(): verified_lvs.append(clv)
							else: rej_lvs.append({"name": str(clv.name), "reason": str(sn.get("error", "loader_failed_in_sandbox"))})
						if not verified_lvs.is_empty():
							var mp := probe.duplicate(true)
							for k in lp.get("levels", {}): mp.levels[k] = lp.levels[k]
							var p2m := int(fresh.pass2_ms); var prm := int(fresh.probe_ms)
							fresh = build_pass1(snap_dir, "", mp, play_out, verified_lvs)
							fresh.probe_ms = prm; fresh.pass2_ms = p2m; fresh.source_fingerprint = fp
							truth = _collect_snapshot_truth(snap_dir, fresh, mp.get("levels", {}))
					var applied := apply_model_answer(fresh, doc, truth)
					for rl in rej_lvs: applied.rejected.append(rl)
					fresh.model_used = model_label; fresh.model_status = "refined"
					pass2_res = {"ok": true, "called": true, "model": model_label, "accepted": applied.accepted, "rejected": applied.rejected, "merged": applied.merged}
		else: fresh.model_status = "offline_fallback"
	else: fresh.model_status = str(opts.get("skip_pass2_status", "deferred_while_busy" if (skip_p2_fn.is_valid() and bool(skip_p2_fn.call())) else "offline_fallback"))
	if own_snap: Sandbox.remove_tree(snap_dir)
	var reconciled := reconcile(prev_map, fresh); reconciled.build_ms = Time.get_ticks_msec() - t0
	if not bool(opts.get("no_save", false)): save_map(project_dir, reconciled)
	return {"ok": true, "map": reconciled, "probe": probe, "pass2": pass2_res}

# --- Async Low-Priority Background Controller ---

func attach(host_node: Node, project_dir: String, overlay: Dictionary = {}, play_outputs: Dictionary = {}) -> Dictionary:
	_host = host_node; _project_dir = project_dir; _overlay = overlay; _play_outputs = play_outputs; _cancelled = false
	var dirs := FreeMake.layout(project_dir); var upper := str(overlay.get("upper", ""))
	_baseline_mtimes = FreeWatch.scan_workspace_mtimes(dirs.game, upper)
	var loaded := load_map(project_dir); current_map = loaded.map if loaded.ok else {}
	var fp := _compute_fingerprint(_baseline_mtimes, _play_outputs.get("visited_levels", []))
	if not FreeWatch.has_project_main_scene(dirs.game, upper).is_empty() and (current_map.is_empty() or str(current_map.get("source_fingerprint", "")) != fp or (not bool(_host.get("busy")) and str(current_map.get("model_status", "")) == "deferred_while_busy")):
		request_refresh(false)
	return current_map

func on_step(ev: Dictionary) -> void:
	var proj := str(ev.get("project_dir", _project_dir))
	var ov: Dictionary = ev.get("overlay", _overlay) if ev.get("overlay") is Dictionary else _overlay
	if proj.is_empty(): return
	_project_dir = proj; _overlay = ov
	var dirs := FreeMake.layout(proj); var upper := str(ov.get("upper", ""))
	var after := FreeWatch.scan_workspace_mtimes(dirs.game, upper)
	var diff := FreeWatch.diff_mtimes(_baseline_mtimes, after); _baseline_mtimes = after
	if (diff.added.is_empty() and diff.modified.is_empty() and diff.deleted.is_empty()) or FreeWatch.has_project_main_scene(dirs.game, upper).is_empty():
		stats.skipped = int(stats.skipped) + 1; return
	request_refresh(false)

func request_refresh(force: bool = false, play_outputs: Dictionary = {}) -> void:
	if not play_outputs.is_empty(): _play_outputs = play_outputs
	if _running and _pending: stats.coalesced = int(stats.coalesced) + 1
	_pending = true; _pending_force = _pending_force or force; _cancelled = false
	if not _running and not _pump_queued and _host != null: _pump_queued = true; call_deferred("_pump")

func is_busy() -> bool: return _running or _pending
func cancel() -> void: _cancelled = true; _pending = false
func dispose() -> void:
	cancel()
	if not _work_root.is_empty(): Sandbox.remove_tree(_work_root); _work_root = ""

func rename_item(item_id: String, new_name: String) -> Dictionary:
	var r := apply_user_rename(current_map, item_id, new_name)
	if r.ok and not _project_dir.is_empty(): save_map(_project_dir, current_map); map_updated.emit(current_map)
	return r

func _pump() -> void:
	_pump_queued = false
	if _running: return
	_running = true
	while _pending:
		if _cancelled or _host == null or not is_instance_valid(_host) or not _host.is_inside_tree(): _pending = false; break
		_pending = false; var force := _pending_force; _pending_force = false
		await _run_one_refresh(force)
	_running = false

func _run_one_refresh(force: bool) -> void:
	if _project_dir.is_empty() or _host == null or not is_instance_valid(_host) or not _host.is_inside_tree(): return
	var dirs := FreeMake.layout(_project_dir); var upper := str(_overlay.get("upper", ""))
	if FreeWatch.has_project_main_scene(dirs.game, upper).is_empty(): return
	var fp := _compute_fingerprint(FreeWatch.scan_workspace_mtimes(dirs.game, upper), _play_outputs.get("visited_levels", []))
	var host_busy := bool(_host.get("busy"))
	var needs_pass2_upgrade := (not host_busy) and str(current_map.get("model_status", "")) == "deferred_while_busy"
	if not force and not needs_pass2_upgrade and not current_map.is_empty() and str(current_map.get("source_fingerprint", "")) == fp: stats.skipped = int(stats.skipped) + 1; return
	if _work_root.is_empty():
		_work_root = OS.get_temp_dir().path_join("grove-cmap-bg-%d-%d" % [OS.get_process_id(), Time.get_ticks_usec() % 1000000])
		DirAccess.make_dir_recursive_absolute(_work_root)
	_snap_slot = (_snap_slot + 1) % 2; var snap_dir := _work_root.path_join("snap_%d" % _snap_slot)
	var snap_state := {"done": false, "res": {}}; var th := Thread.new()
	th.start(func(): snap_state.res = FreeWatch.make_readonly_snapshot(dirs.game, upper, dirs.godot_cache, snap_dir); snap_state.done = true)
	while not bool(snap_state.done):
		if _host == null or not is_instance_valid(_host) or not _host.is_inside_tree(): break
		await _host.get_tree().process_frame
	th.wait_to_finish()
	if _cancelled or not bool(snap_state.res.get("ok", false)): return
	var opts := {"snap_dir": snap_dir, "play_outputs": _play_outputs, "nice_level": MAP_NICE, "cancelled": func(): return _cancelled, "should_skip_pass2": func(): return _host != null and is_instance_valid(_host) and bool(_host.get("busy")), "model_host": _host.get("host") if _host.get("host") != null else _host}
	if host_busy:
		opts.skip_pass2 = true
		opts.skip_pass2_status = "deferred_while_busy"
	if naming_ask_override.is_valid(): opts.ask_fn = naming_ask_override
	elif _host.get("host") != null and _host.host.has_method("_configured_provider"):
		opts.provider = str(_host.host._configured_provider()); opts.current_model = str(_host.host.get("ai_model"))
	if _host.get("last_view") is Dictionary and _host.last_view.get("png_bytes") is PackedByteArray and not _host.last_view.png_bytes.is_empty():
		opts.level_png_bytes = _host.last_view.png_bytes
	var res := await build_clean_map(_host, _project_dir, upper, opts)
	if _cancelled or not bool(res.get("ok", false)): return
	current_map = res.map
	stats.runs = int(stats.runs) + 1; stats.last_ms = int(current_map.get("build_ms", 0))
	stats.last_probe_ms = int(current_map.get("probe_ms", 0)); stats.last_pass1_ms = int(current_map.get("pass1_ms", 0)); stats.last_pass2_ms = int(current_map.get("pass2_ms", 0))
	map_updated.emit(current_map)
