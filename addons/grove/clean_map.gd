@tool
extends RefCounted
## Clean item map and multi-level discovery for free-made Godot games.
## Hard lines: (1) zero changes to building-model prompts/tools, (2) never writes
## into game/ or overlay/upper/ (clean_map.json lives beside game/), (3) runs at
## nice 19 from a read-only snapshot, (4) Pass 1 gathers only general facts Grove
## sees for sure; Pass 2 asks the selected model one question, verified against real facts.

signal map_updated(map_data: Dictionary)
signal save_notice(message: String)

const BoxIO = preload("res://addons/grove/box_io.gd")
const Sandbox = preload("res://addons/grove/sandbox.gd")
const Objects = preload("res://addons/grove/free_objects.gd")
const Index = preload("res://addons/grove/free_index.gd")
const FreeMake = preload("res://addons/grove/free_make.gd")
const FreeWatch = preload("res://addons/grove/free_watch.gd")

const SCHEMA_VERSION := 1
const MAX_MAP_BYTES := 256 * 1024 * 1024
# Raise this when listing or grouping changes.
const LIST_RULES := 3
const MAP_NICE := 19
const PROBE_TIMEOUT_MS := 45000
const RECONCILE_DIST := 2.6
const MERGE_MAX_DIST := 6.0
const MIN_FUNC_LINES := 5
const MAX_CODE_PACKET_CHARS := 28000

const AUDIO_EXTS := ["wav", "ogg", "mp3"]
const SKIP_NODE_TYPES := ["Camera3D", "Camera2D", "DirectionalLight3D", "OmniLight3D", "SpotLight3D", "WorldEnvironment", "CollisionShape3D", "CollisionShape2D", "AnimationPlayer", "Timer", "GPUParticles3D", "CPUParticles3D", "NavigationAgent3D"]
const UI_TYPES := ["Control", "CanvasLayer", "Panel", "PanelContainer", "VBoxContainer", "HBoxContainer", "Label", "Button", "ColorRect", "MarginContainer", "CenterContainer"]
const VALID_CATEGORIES := ["character", "prop", "fight", "conversation", "screen", "sound", "rule"]
const CATEGORY_ORDER := ["character", "fight", "conversation", "screen", "sound", "rule"]
const CATEGORY_LABELS := {"character": "Characters", "fight": "Fights", "conversation": "Conversations", "screen": "Screens", "sound": "Sounds", "rule": "Rules & Code"}
const LIFECYCLE_FUNCS := ["_init", "_ready", "_process", "_physics_process", "_input", "_unhandled_input", "_exit_tree", "_draw", "_notification"]

var current_map := {}
var stats := {"runs": 0, "skipped": 0, "coalesced": 0, "last_ms": 0, "last_probe_ms": 0, "last_pass1_ms": 0, "last_pass2_ms": 0}

var _host: Node
var _project_dir := ""
var _overlay := {}
var _work_root := ""
var _snap_slot := 0
var _running := false
var _pending := false
var _pending_force := false
var _generation := 0
var _renamed := {} # item id -> the user's name, for renames made since this project was opened
static var _file_lock := Mutex.new()
var _names_ask: Callable
var _names_allowed: Callable
var _pump_queued := false
var _play_outputs := {}

# --- Persistence, naming & utilities ---

static func empty_map(title: String = "Untitled Game", main_scene: String = "") -> Dictionary:
	return {"version": SCHEMA_VERSION, "title": title, "main_scene": main_scene, "source_fingerprint": "", "content_fingerprint": "", "built_at": "", "build_ms": 0, "probe_ms": 0, "pass1_ms": 0, "pass2_ms": 0, "model_used": "", "model_status": "none", "levels": [], "items": {}, "user_renames": {}}

static func map_path(project_dir: String) -> String: return FreeMake.layout(project_dir).root.path_join("clean_map.json")

static func load_map(project_dir: String) -> Dictionary:
	var r := BoxIO.read_plain_json(FreeMake.layout(project_dir).root, "clean_map.json", MAX_MAP_BYTES)
	if not r.ok or not (r.data is Dictionary): return {"ok": false, "map": empty_map(), "error": str(r.get("error", ""))}
	var d: Dictionary = r.data
	if int(d.get("version", 0)) != SCHEMA_VERSION or not (d.get("items") is Dictionary) or not (d.get("levels") is Array):
		return {"ok": false, "map": empty_map(), "error": "Unsupported or invalid clean_map.json schema."}
	if not (d.get("user_renames") is Dictionary): d.user_renames = {}
	return {"ok": true, "map": d}

static func save_map(project_dir: String, data: Dictionary, previous: Dictionary = {}) -> Dictionary:
	return _save_bytes(project_dir, (JSON.stringify(data) + "\n").to_utf8_buffer(), not previous.is_empty())

static func _save_bytes(project_dir: String, bytes: PackedByteArray, had_previous: bool) -> Dictionary:
	var p := map_path(project_dir); var dirs := FreeMake.layout(project_dir)
	var g := str(dirs.game).simplify_path(); var o := str(dirs.overlays).simplify_path()
	if p == g or p.begins_with(g + "/") or p == o or p.begins_with(o + "/"):
		return {"ok": false, "error": "Refused writing clean_map.json inside game/ or overlays/."}
	if bytes.size() > MAX_MAP_BYTES:
		return {"ok": false, "error": "The item list exceeds the 256 MiB limit."}
	var notice := ""
	# had_previous means the caller already read the saved list, so do not read it again.
	if not had_previous and FileAccess.file_exists(p) and not load_map(project_dir).ok:
		var backup := p + ".old"
		if BoxIO.is_symlink(p) or BoxIO.is_symlink(p.get_base_dir()) or BoxIO.is_symlink(backup) or FileAccess.file_exists(backup) or DirAccess.rename_absolute(p, backup) != OK:
			return {"ok": false, "error": "Could not read or back up clean_map.json. The saved list was left untouched."}
		notice = "Could not read the item list. Kept the original as clean_map.json.old."
	var result := BoxIO.write_host_file_safe(p, bytes)
	if not result.ok: notice = (notice + " Item list not saved. " + str(result.error)).strip_edges()
	result.notice = notice
	return result

static func _is_engine_name(raw: String) -> bool:
	if raw.begins_with("@"): return true
	var cls := raw.replace(" ", "").rstrip("0123456789")
	return (cls.ends_with("3D") or cls.ends_with("2D")) and ClassDB.class_exists(cls)

static var _made_up_patterns := [
	RegEx.create_from_string("^(box|ball|sphere|cyl|cylinder|cone|tube|post|quad|plane|ring|rock|capsule|mesh|node|csg|mm|part|piece|item|prop|obj|object)[_\\- ]+(?:(?=[a-f]*[0-9])[0-9a-f]{4,8}|[0-9]+|mat[0-9]*|part[0-9]*|seg[0-9]*|inst[0-9]*)$"),
	RegEx.create_from_string("^(node|node2d|node3d|meshinstance3d|multimeshinstance3d|staticbody3d|characterbody3d|rigidbody3d|area3d|collisionshape3d|csgbox3d|csgsphere3d|csgcylinder3d|mesh|box|cube|sphere|cylinder|prop|item|obj|object|part|group|cluster)[_\\- ]*[0-9]*$"),
	RegEx.create_from_string("^[a-z]+_(?=[a-f]*[0-9])[0-9a-f]{6}$")
]

static func is_made_up_name(raw: String) -> bool:
	if _is_engine_name(raw.strip_edges()): return true
	var low := raw.strip_edges().to_lower()
	if low.is_empty() or low in ["unknown", "unnamed", "n/a", "null", "none", "item", "object", "prop", "mesh", "node"]: return true
	for pattern: RegEx in _made_up_patterns:
		if pattern.search(low) != null: return true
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
	h.update(("list_rules|%d\n" % LIST_RULES).to_utf8_buffer())
	for k in keys:
		var rec: Dictionary = mtimes[k]
		h.update(("%s|%d|%d\n" % [str(k), int(rec.get("size", 0)), int(rec.get("mtime", 0))]).to_utf8_buffer())
	for pv in play_visits:
		if pv is Dictionary: h.update(("pv|%s|%s\n" % [str(pv.get("scene", "")), str(pv.get("name", ""))]).to_utf8_buffer())
	return h.finish().hex_encode()

static func _compute_content_fingerprint(snap_dir: String, play_visits: Array = []) -> String:
	var entries := Index.effective_files(snap_dir); entries.sort_custom(func(a, b): return str(a.rel) < str(b.rel))
	var h := HashingContext.new(); h.start(HashingContext.HASH_SHA256)
	for e in entries:
		var rel := str(e.rel)
		if rel.begins_with(".") or "/." in rel or Sandbox.is_working_path(rel) or rel.ends_with(".import") or rel.ends_with(".uid"): continue
		var rr := BoxIO.read_regular_bytes(str(e.root), rel, 1048576)
		h.update((rel + "|").to_utf8_buffer()); h.update(rr.bytes if (rr.ok and rr.get("bytes") is PackedByteArray) else str(int(e.get("size", 0))).to_utf8_buffer()); h.update("\n".to_utf8_buffer())
	for pv in play_visits:
		if pv is Dictionary: h.update(("pv|%s|%s\n" % [str(pv.get("scene", "")), str(pv.get("name", ""))]).to_utf8_buffer())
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
		levels.append({"id": "level_" + Index.slugify(rname), "name": rname, "index": levels.size(), "source": "scene", "scene": res_p, "loader": {}, "play_only": false, "places": []})
		seen_scenes[res_p] = true
	for pv in play_visits:
		if not (pv is Dictionary): continue
		var p_scene := str(pv.get("scene", "")).strip_edges(); var p_rel := p_scene.trim_prefix("res://")
		if p_scene == main_scene or seen_scenes.has(p_scene) or not file_map.has(p_rel): continue
		var p_nodes: Array = scenes.get(p_rel, {}).get("nodes", [])
		if not p_nodes.is_empty() and str(p_nodes[0].get("type", "")) in UI_TYPES: continue
		var p_name := str(pv.get("name", "")).strip_edges()
		var disp := humanize_name(p_name if not p_name.is_empty() else p_rel.get_file().get_basename())
		levels.append({"id": "level_" + Index.slugify(disp), "name": disp, "index": levels.size(), "source": "scene", "scene": p_scene, "loader": {}, "play_only": true, "places": []})
		seen_scenes[p_scene] = true
	var taken := {}
	for lv in levels:
		var bid := str(lv.id); var cid := bid; var n := 2
		while taken.has(cid): cid = "%s_%d" % [bid, n]; n += 1
		taken[cid] = true; lv.id = cid
	return levels

static func _extract_static_code_levels(main_scene: String, scenes: Dictionary, scripts: Dictionary, truth_text: Dictionary) -> Array:
	var mrel := main_scene.trim_prefix("res://")
	if not scenes.has(mrel): return []
	var cscripts := []
	for nd in scenes[mrel].get("nodes", []):
		if str(nd.get("parent", "")) in ["", "."]: _add_unique(cscripts, str(nd.get("script", "")).trim_prefix("res://"))
	var re_arr := RegEx.create_from_string("^const\\s+([A-Za-z_][A-Za-z0-9_]*)\\s*(?::[^=]*)?=\\s*\\[([^\\]]+)\\]")
	var re_str := RegEx.create_from_string("[\"']([^\"']+)[\"']")
	var out := []
	for srel in cscripts:
		var lns: PackedStringArray = truth_text.get(srel, PackedStringArray()); var sc: Dictionary = scripts.get(srel, {})
		if lns.is_empty() or sc.is_empty(): continue
		var const_arrays := {}
		for ln in lns:
			var ma := re_arr.search(ln.strip_edges()); if ma == null: continue
			var vals := []
			for ms in re_str.search_all(ma.get_string(2)):
				var v := _sanitize_label(ms.get_string(1), 48); if v.length() >= 2: vals.append(v)
			if vals.size() >= 2 and vals.size() <= 24: const_arrays[ma.get_string(1)] = vals
		if const_arrays.is_empty(): continue
		for fn in sc.get("funcs", []):
			var fname := str(fn.get("name", ""))
			if fn.get("params", []).size() != 1 or fname.begins_with("_"): continue
			var body := "\n".join(lns.slice(maxi(0, int(fn.start_line) - 1), mini(lns.size(), int(fn.end_line))))
			if "add_child(" not in body: continue
			for cname in const_arrays:
				if (str(cname) + "[") not in body: continue
				var vals: Array = const_arrays[cname]; var group := []
				for ki in vals.size():
					var bid := "level_" + Index.slugify(str(vals[ki])); var lid := bid; var n := 2
					while group.any(func(lv): return lv.id == lid): lid = "%s_%d" % [bid, n]; n += 1
					group.append({"id": lid, "name": str(vals[ki]), "index": ki, "source": "method", "scene": main_scene, "loader": {"method": fname, "arg": ki, "arg_type": "int"}, "play_only": false, "probed": false, "places": []})
				out.append(group)
	return out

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
		if not (lv is Dictionary): continue
		var src := str(lv.get("source", "scene"))
		if src == "scene": specs.append({"id": str(lv.id), "name": str(lv.name), "source": "scene", "scene": str(lv.scene)})
		elif src == "method" and lv.get("loader") is Dictionary:
			var ld: Dictionary = lv.loader
			specs.append({"id": str(lv.id), "name": str(lv.name), "source": "method", "scene": str(lv.scene), "method": str(ld.get("method", "")), "arg": ld.get("arg", 0), "arg_type": str(ld.get("arg_type", "int"))})
	var specs_written: bool = (not specs.is_empty()) and bool(BoxIO.write_host_file_safe(out_dir.path_join("level_calls.json"), JSON.stringify(specs).to_utf8_buffer()).ok)
	var base_run := {"game_ro_dir": snap_dir, "home_dir": out_dir, "use_cgroup": true, "nice_level": int(opts.get("nice_level", MAP_NICE)), "timeout_ms": int(opts.get("timeout_ms", PROBE_TIMEOUT_MS)), "cancelled": cancelled, "bwrap_bin": bwrap_bin}
	if not str(opts.get("godot_cache_dir", "")).is_empty(): base_run.godot_cache_dir = str(opts.godot_cache_dir)
	var extra := []
	if opts.get("ask_fn") is Callable: extra.append("--portraits")
	if specs_written: extra.append_array(["--level-calls", "/home/sandbox/level_calls.json"])
	# Headless Godot cannot read MultiMesh transforms (DummyMeshStorage), so those games need a renderer
	# pass, which answers everything else too. Start with it when the last map found such scenery.
	var can_render := not bool(opts.get("skip_renderer_fallback", false))
	var render_first: bool = can_render and bool(opts.get("needs_renderer_mm", false))
	var rendered := {"cancelled": false, "levels": {}}; var passes := 0
	if render_first: rendered = await _probe_pass(host, base_run, extra, true); passes += 1
	var level_snaps: Dictionary = rendered.levels; var was_cancelled: bool = rendered.cancelled
	if not was_cancelled and (level_snaps.is_empty() or level_snaps.values().any(func(sn): return not bool(sn.get("ok", false)))):
		var headless := await _probe_pass(host, base_run, extra, false); passes += 1
		level_snaps = headless.levels; was_cancelled = headless.cancelled
		var need_mm_ren := level_snaps.values().any(func(sn): return bool(sn.get("needs_renderer_mm", false)))
		if need_mm_ren and not was_cancelled and can_render and not render_first: rendered = await _probe_pass(host, base_run, extra, true); passes += 1
		for id in rendered.levels:
			if bool(rendered.levels[id].get("ok", false)): level_snaps[id] = rendered.levels[id]
	var scene_index := {}
	if bool(opts.get("has_binary_scn", false)) and not was_cancelled:
		var idx_run := base_run.duplicate(); idx_run.argv = ["godot", "--headless", "--path", "/work", "--script", "/opt/grove/helpers/index_scenes.gd", "--", "--out", "/home/sandbox/scene_index.json"]
		var idx_res := await Sandbox.run_command(host, idx_run)
		if not idx_res.get("cancelled", false):
			var ir: Dictionary = await BoxIO.in_background(host, BoxIO.read_plain_json.bind(out_dir, "scene_index.json", MAX_MAP_BYTES))
			if ir.ok and ir.data is Dictionary and ir.data.get("scenes") is Dictionary: scene_index = ir.data.scenes
	Sandbox.remove_tree(out_dir)
	return {"ok": level_snaps.values().any(func(sn): return bool(sn.get("ok", false))), "cancelled": was_cancelled, "levels": level_snaps, "scene_index": scene_index, "passes": passes, "ms": Time.get_ticks_msec() - t0}

# Run the level probe once: headless, or on a tiny 64x64 private display with
# render_loop_enabled=false (0 GPU frames).
static func _probe_pass(host: Node, base_run: Dictionary, extra: Array, with_renderer: bool) -> Dictionary:
	var run := base_run.duplicate(); var out_name := "clean_probe_mm.json" if with_renderer else "clean_probe.json"
	var engine := ["--headless"]; var script_args := ["--rich"]
	if with_renderer:
		run.private_display = true; run.gpu = true
		engine = ["--rendering-driver", "opengl3", "--rendering-method", "gl_compatibility", "--windowed", "--resolution", "64x64", "--max-fps", "30"]
		script_args.append("--no-render-loop")
	run.argv = ["godot", "--path", "/work"] + engine + ["--script", "/opt/grove/helpers/check_project.gd", "--"] + script_args + ["--frames", "4", "--out", "/home/sandbox/" + out_name] + extra
	var res := await Sandbox.run_command(host, run); var levels := {}
	if res.get("cancelled", false): return {"cancelled": true, "levels": levels}
	var found: Dictionary = await BoxIO.in_background(host, BoxIO.read_plain_json.bind(str(base_run.home_dir), out_name, MAX_MAP_BYTES))
	if found.ok and found.data is Dictionary and found.data.get("levels") is Array:
		for snap in found.data.levels:
			if snap is Dictionary and snap.has("id"): levels[str(snap.id)] = snap
	return {"cancelled": false, "levels": levels}

# --- Pass 1: General Fact Builder ---

static func _make_item(id: String, name: String, category: String, kind: String) -> Dictionary:
	return {"id": id, "name": name, "auto_name": name, "user_name": "", "category": category, "level_id": "", "place_id": "", "kind": kind, "scene": "", "group": "", "files": [], "lines": [], "nodes": [], "pos": null, "aabb_min": null, "aabb_max": null, "parts": [], "relations": {}, "animations": [], "unclear": false, "status": "present", "match_keys": [], "shape_sig": "", "also_in": {}, "absorbs": [], "model_named": false, "model_place": ""}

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

static func _add_model_span(item: Dictionary, span: Dictionary) -> void:
	var n: int = item.lines.size(); _add_span(item, str(span.file), int(span.start), int(span.end))
	if item.lines.size() > n: item.lines[-1].first = str(span.first)

static func _merge_aabb(item: Dictionary, lo: Variant, hi: Variant) -> void:
	if not (lo is Array and lo.size() >= 3 and hi is Array and hi.size() >= 3): return
	if item.aabb_min == null or item.aabb_max == null:
		item.aabb_min = [float(lo[0]), float(lo[1]), float(lo[2])]; item.aabb_max = [float(hi[0]), float(hi[1]), float(hi[2])]
	else:
		item.aabb_min = [minf(float(item.aabb_min[0]), float(lo[0])), minf(float(item.aabb_min[1]), float(lo[1])), minf(float(item.aabb_min[2]), float(lo[2]))]
		item.aabb_max = [maxf(float(item.aabb_max[0]), float(hi[0])), maxf(float(item.aabb_max[1]), float(hi[1])), maxf(float(item.aabb_max[2]), float(hi[2]))]

static func _absorb(keep: Dictionary, drop: Dictionary) -> void:
	keep.parts.append_array(drop.get("parts", []))
	for np in drop.get("nodes", []): _add_unique(keep.nodes, str(np))
	for fp in drop.get("files", []): _add_unique(keep.files, str(fp))
	for mk in drop.get("match_keys", []) + drop.get("absorbs", []):
		if _match_pass(str(mk)) < 3: _add_unique(keep.absorbs, str(mk))
	if drop.has("show") and (not keep.has("show") or str(drop.get("group", "")) == "grove.relations.json"): keep.show = drop.show
	_merge_aabb(keep, drop.get("aabb_min"), drop.get("aabb_max"))

static func shown_in(item: Dictionary, level_id: String) -> bool:
	return str(item.get("level_id", "")) == level_id or item.get("also_in", {}).has(level_id)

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
static func _unnamed_signature(nd: Dictionary, lid: String) -> String:
	var look: Array = nd.get("pieces", []).map(func(piece): return [int(piece.signature), piece.scale])
	look.sort()
	if look.is_empty():
		var lo = nd.get("aabb_min"); var hi = nd.get("aabb_max")
		if not (lo is Array and hi is Array): look = [lid, nd.path]
		else: look = [nd.get("creator", ""), range(3).map(func(k): return snappedf(float(hi[k]) - float(lo[k]), 0.01))]
	return str([nd.type, look]).sha256_text().left(16)

static func _look(nd: Dictionary) -> String:
	for source in ["scene", "script"]:
		if not str(nd.get(source, "")).is_empty(): return str(nd[source])
	var lo = nd.get("aabb_min"); var hi = nd.get("aabb_max")
	return "%s:%s" % [nd.type, _qpos(range(3).map(func(k): return float(hi[k]) - float(lo[k])), 0.01) if lo is Array and hi is Array else ""]

static func _shared_names(snap_nodes: Array, scenes: Dictionary) -> Dictionary:
	var out := {}; var unnamed := {}; var named := {}
	for nd in snap_nodes:
		if not (nd is Dictionary): continue
		var scene := str(nd.get("scene", "")).trim_prefix("res://"); var creator := str(nd.get("creator", ""))
		if scene.is_empty() and creator.is_empty(): continue
		var family := "%s|%s|%s" % [nd.get("parent_path", ""), _look(nd), creator if scene.is_empty() else ""]
		if str(nd.name).begins_with("@"): unnamed[family] = true; continue
		var roots: Array = scenes.get(scene, {}).get("nodes", [])
		if scene.is_empty() or str(nd.name) == (scene.get_file().get_basename() if roots.is_empty() else str(roots[0].name)): named[str(nd.path)] = family
	for path in named:
		if unnamed.has(named[path]): out[path] = true
	return out

static func _is_own_path(path: String, shared: Dictionary) -> bool:
	if "@" in path: return false
	while not path.is_empty():
		if shared.has(path): return false
		path = path.get_base_dir()
	return true

static func _path_keys(kind: String, lid: String, path: String, look: String, pos: Variant, shared: Dictionary) -> Array:
	var keys := ["%s|%s|%s" % [kind, lid, path]] if _is_own_path(path, shared) else []
	if not look.is_empty() and pos is Array: keys.append("place|%s|%s|%s" % [lid, look, _qpos(pos, 0.01)])
	keys.append("counter|%s|%s|%s" % [lid, kind, path])
	return keys

static func _is_backdrop_node(node: Dictionary) -> bool:
	var lo = node.get("aabb_min"); var hi = node.get("aabb_max")
	if lo is Array and hi is Array and lo.size() >= 3 and hi.size() >= 3:
		var sx := absf(float(hi[0]) - float(lo[0])); var sy := absf(float(hi[1]) - float(lo[1])); var sz := absf(float(hi[2]) - float(lo[2]))
		if maxf(sx, sz) > 60.0 or (maxf(sx, sz) > 28.0 and sy < 1.2): return true
	return false

# A function called only this does not say what it builds.
const BARE_VERBS := ["build", "create", "make", "setup", "set up", "generate", "spawn", "add", "place"]

# Validate the whole declaration before reserving any piece. Two owners
# claiming the same index are ambiguous, regardless of JSON key order.
static func _batch_item(id: String, d: Dictionary, by_path: Dictionary, lv: Dictionary, entries: Array) -> Dictionary:
	if id.is_empty() or id != id.strip_edges() or not d.get("name") is String or d.name.strip_edges().is_empty(): return {}
	var it := _make_item(id, d.name.strip_edges(), "prop", "batched_scenery")
	it.level_id = lv.id; it.scene = lv.scene; it.match_keys = ["gid|" + id]
	it.copies = {}; it.surfaces = {}
	for field in ["copies", "surfaces"]:
		if not d.has(field): continue
		if not d[field] is Dictionary or d[field].is_empty(): return {}
		for path in d[field]:
			var nd: Dictionary = by_path.get(path, {})
			if nd.get("type") != ("MultiMeshInstance3D" if field == "copies" else "MeshInstance3D"): return {}
			var pieces: Array = nd.get("pieces" if field == "copies" else "surfaces", [])
			var indices = d[field][path]
			if not indices is Array or indices.is_empty(): return {}
			var seen := {}
			for i in indices:
				if not (i is int or i is float) or i < 0 or i >= pieces.size() or i != int(i) or seen.has(int(i)): return {}
				seen[int(i)] = true
				var p: Dictionary = pieces[int(i)]
				_merge_aabb(it, p.lo, p.hi)
				if p.get("line", 0) > 0: _add_span(it, p.file, int(p.line), int(p.line))
			it[field][path] = seen.keys()
			_attach_node_files(it, nd, entries, lv.scene)
	if it.aabb_min == null: return {}
	it.pos = range(3).map(func(i): return (it.aabb_min[i] + it.aabb_max[i]) * 0.5)
	if d.get("files") is Array:
		for file in d.files: _add_unique(it.files, str(file).trim_prefix("res://"))
	return it

static func _batch_level(d: Dictionary, levels: Array, level_paths: Dictionary) -> String:
	var types := {"copies": "MultiMeshInstance3D", "surfaces": "MeshInstance3D"}
	var fits := levels.filter(func(lv): return str(d.get("scene", lv.scene)) == lv.scene and types.keys().all(func(field):
		return not d.get(field) is Dictionary or d[field].keys().all(func(path): return level_paths[lv.id].get(path, {}).get("type") == types[field])))
	return fits[0].id if fits.size() == 1 else ""

static func _named_batches(declared: Dictionary, levels: Array, level_paths: Dictionary, lv: Dictionary, entries: Array, items: Dictionary) -> Array:
	var candidates := []; var owners := {}; var conflicts := {}
	for id in declared:
		var d = declared[id]
		if not d is Dictionary or not (d.has("copies") or d.has("surfaces")) or items.has(id): continue
		if _batch_level(d, levels, level_paths) != lv.id: continue
		var it := _batch_item(id, d, level_paths[lv.id], lv, entries)
		if it.is_empty(): continue
		candidates.append(it)
		for batch in [it.copies, it.surfaces]:
			for path in batch:
				for index in batch[path]:
					var key := [path, index]
					if owners.has(key):
						conflicts[id] = true; conflicts[owners[key]] = true
					owners[key] = id
	return candidates.filter(func(it): return not conflicts.has(it.id))

static func _unclaimed(nd: Dictionary, claimed: Dictionary) -> Dictionary:
	if not claimed.has(nd.get("path")): return nd
	var copied: bool = nd.type == "MultiMeshInstance3D"
	var all: Array = nd.pieces if copied else nd.surfaces
	var rest := range(all.size()).filter(func(i): return not claimed[nd.path].has(i)).map(func(i): return all[i])
	var out := nd.duplicate()
	if copied: out.pieces = rest
	if not nd.get("parts", []).is_empty(): return out
	if rest.is_empty(): return {}
	out.aabb_min = null; out.aabb_max = null
	for p in rest: _merge_aabb(out, p.lo, p.hi)
	if copied: out.pos = range(3).map(func(i): return (out.aabb_min[i] + out.aabb_max[i]) * 0.5)
	else: out.pieces = [nd.pieces[0].merged({"lo": out.aabb_min, "hi": out.aabb_max}, true)]
	return out

static func _object_items(nodes: Array, lid: String, lscene: String, shared: Dictionary) -> Array:
	var out := []
	for run in Objects.groups(nodes):
		var box: AABB = run.box
		var center := box.get_center()
		var pos := [center.x, center.y, center.z]
		var first: Dictionary = run.parts[0]
		var name := humanize_name(str(run.builder))
		var unclear := is_made_up_name(name) or name.to_lower() in BARE_VERBS
		var mm := int(first.index) >= 0
		var centroid := Vector3.ZERO
		for piece in run.parts: centroid += piece.box.get_center() / run.parts.size()
		var tag := _qpos([centroid.x, centroid.y, centroid.z], 2.0)
		var slug := "object_" + str(run.signature) if mm else Index.slugify(str(first.shape).trim_suffix("Mesh")) + "_structure"
		var it := _make_item("prop_%s_%s_%s" % [lid.trim_prefix("level_"), slug, tag], name, "prop", "batched_scenery" if mm else "composite_prop")
		it.level_id = lid; it.scene = lscene; it.pos = pos; it.unclear = unclear; it.shape_sig = run.signature
		it.aabb_min = [box.position.x, box.position.y, box.position.z]
		it.aabb_max = [box.end.x, box.end.y, box.end.z]
		it.copies = {}
		var shapes := {}
		for piece in run.parts:
			var path := str(piece.path)
			if int(piece.index) >= 0:
				if not it.copies.has(path): it.copies[path] = []
				it.copies[path].append(int(piece.index))
			else:
				_add_unique(it.nodes, path)
				var part := {"name": str(piece.shape), "type": "MeshInstance3D", "path": path}
				if run.parts.size() > 1:
					var point: Vector3 = piece.box.get_center()
					part.merge({"pos": [point.x, point.y, point.z], "aabb_min": piece.lo, "aabb_max": piece.hi})
				it.parts.append(part)
			if int(piece.line) > 0:
				_add_unique(it.files, str(piece.file).trim_prefix("res://"))
				if mm: _add_span(it, str(piece.file), int(piece.line), int(piece.line))
			shapes[piece.shape] = int(shapes.get(piece.shape, 0)) + 1
		if mm:
			for shape in shapes:
				it.parts.append({"name": shape, "type": "MultiMesh", "count": shapes[shape]})
		if it.files.is_empty(): _add_unique(it.files, lscene.trim_prefix("res://"))
		var anchor := "place|%s|%s|%s" % [lid, run.signature, _qpos(pos, 0.01)]
		it.match_keys = [anchor + "|" + str(first.path) + "|" + str(int(first.index)), anchor]
		if not mm: it.match_keys.append_array(_path_keys("node", lid, str(first.path), "", null, shared))
		out.append(it)
	return out

# The nearest node above this one that the game named itself.
static func _holder(path: String, by_path: Dictionary) -> Dictionary:
	var above := path.get_base_dir()
	while not above.is_empty():
		var nd: Dictionary = by_path.get(above, {})
		if bool(nd.get("level_node", false)): return {}
		if not nd.is_empty() and not _is_engine_name(str(nd.name)): return nd
		above = above.get_base_dir()
	return {}

# Unnamed things take their holder's name, numbered when it holds several kinds.
static func _name_unnamed(unnamed: Array, by_path: Dictionary, declared_rel: Dictionary) -> void:
	var kinds := {}
	for it in unnamed:
		var holder := _holder(str(it.nodes[0] if not it.nodes.is_empty() else it.copies.keys()[0]), by_path)
		it.holder = str(holder.get("path", ""))
		it.name = "Unnamed kind" if holder.is_empty() else _resolved_name(holder, str(holder.get("grove_id", "")), declared_rel, str(holder.name))
		if not kinds.has(it.holder): kinds[it.holder] = []
		_add_unique(kinds[it.holder], it.shape_sig)
	for it in unnamed:
		var sigs: Array = kinds[it.holder]
		it.suffix = " %d" % (sigs.find(it.shape_sig) + 1) if it.holder.is_empty() or sigs.size() > 1 else ""
		it.name += it.suffix
		it.auto_name = it.name

# The same shape below another holder is another kind.
static func _kind_key(it: Dictionary) -> String:
	var sig := str(it.get("shape_sig", "")); var holder := str(it.get("holder", ""))
	return sig if sig.is_empty() or holder.is_empty() else sig + "_" + holder.md5_text().left(8)

# A holder of unnamed things is a row around everything directly below it.
static func _add_holders(level_items: Array, folded: Array, by_path: Dictionary, lv: Dictionary, entries: Array, declared_rel: Dictionary, base_by_node: Dictionary, shared: Dictionary, add_item: Callable) -> void:
	var rows := {}; var own_items := {}; var below := {}
	for it in level_items:
		if not str(it.get("holder", "")).is_empty(): rows[it.holder] = {}
		if it.nodes.size() == 1 and not it.has("members"): own_items[it.nodes[0]] = it
	var paths := rows.keys()
	paths.sort_custom(func(a, b): return a.get_slice_count("/") > b.get_slice_count("/"))
	var lid := str(lv.id); var lslug := lid.trim_prefix("level_"); var lscene := str(lv.get("scene", ""))
	for path in paths:
		below[path] = []
		var own: Dictionary = own_items.get(path, {})
		if not own.is_empty() and own.aabb_min == null:
			own.members = []; own.files = own.files.duplicate(); own.lines = own.lines.duplicate(); rows[path] = own; continue
		var nd: Dictionary = by_path[path]
		var nm := _resolved_name(nd, "", declared_rel, str(nd.name))
		var id := str(base_by_node.get("%s|%s" % [lscene, path], ""))
		if id.is_empty(): id = "prop_%s_%s" % [lslug, Index.slugify(nm)]
		var row := _make_item(id if own.is_empty() else "holder_%s_%s" % [lslug, Index.slugify(path)], nm, "prop", "holder")
		row.level_id = lid; row.scene = lscene; row.nodes = [path]; row.pos = nd.get("pos"); row.members = []
		row.match_keys = _path_keys("node" if own.is_empty() else "holder", lid, path, "", null, shared)
		_attach_node_files(row, nd, entries, lscene)
		add_item.call(row); level_items.append(row); rows[path] = row
	for it in level_items + folded:
		if it.has("kind_id") or it.category != "prop": continue
		var at := {}
		for path in it.nodes + it.get("copies", {}).keys() + it.get("surfaces", {}).keys():
			at[path if rows.has(path) and rows[path].kind == "holder" and it.kind != "holder" else str(_holder(path, by_path).get("path", ""))] = true
		if at.size() == 1 and below.has(at.keys()[0]): below[at.keys()[0]].append(it)
	for path in paths:
		var row: Dictionary = rows[path]
		for it in below[path]:
			it.holder_id = row.id; row.members.append(it.id)
			for file in it.files: _add_unique(row.files, file)
			for line in it.lines: _add_span(row, line.file, line.start, line.end)

# Kind rows are editable selections. Only their members own geometry.
static func _fold_objects(level_items: Array, node_keys: Callable, add_item: Callable) -> Array:
	var folded := []
	var kinds := {}
	for it in level_items.duplicate():
		if it.category != "prop": continue
		if not it.parts.is_empty() and (it.parts[0].has("copies") or it.parts[0].has("nodes")):
			it.members = []
			for part in it.parts:
				var pos = part.get("pos")
				if pos == null and part.get("aabb_min") is Array:
					pos = [0.0, 0.0, 0.0]
					for k in 3: pos[k] = (float(part.aabb_min[k]) + float(part.aabb_max[k])) * 0.5
				if part.has("copies"):
					if not it.has("copies"): it.copies = {}
					for path in part.copies:
						if not it.copies.has(path): it.copies[path] = []
						it.copies[path].append_array(part.copies[path])
				var member := _make_item("%s_%s" % [it.id, _qpos(pos, 0.01)], str(part.name), "prop", "instance")
				member.merge({"level_id": it.level_id, "scene": it.scene, "files": it.files, "lines": it.lines, "nodes": part.get("nodes", []), "copies": part.get("copies", {}), "aabb_min": part.get("aabb_min"), "aabb_max": part.get("aabb_max"), "pos": pos, "kind_id": it.id}, true)
				member.match_keys = node_keys.call(member.nodes[0]) if not member.nodes.is_empty() else ["place|%s|%s|%s" % [it.level_id, member.name, _qpos(pos, 0.01)]]
				add_item.call(member)
				it.members.append(member.id)
				level_items.append(member)
			continue
		if it.shape_sig.is_empty(): continue
		var key := _kind_key(it)
		if not kinds.has(key): kinds[key] = []
		kinds[key].append(it)
	for key in kinds:
		var copies: Array = kinds[key]
		if copies.size() < 2: continue
		var first: Dictionary = copies[0]
		var kind := _make_item("kind_%s_%s" % [first.level_id, key], first.name, "prop", "object_kind")
		kind.match_keys = ["kind|%s|%s" % [first.level_id, key]]
		kind.level_id = first.level_id; kind.scene = first.scene; kind.shape_sig = first.shape_sig
		kind.unclear = first.unclear; kind.members = []; kind.copies = {}
		kind.holder = first.get("holder", "")
		if first.has("suffix"): kind.suffix = first.suffix
		add_item.call(kind); folded.append(kind)
		for member in copies:
			member.kind_id = kind.id
			kind.members.append(member.id)
			for node in member.nodes: _add_unique(kind.nodes, node)
			for file in member.files: _add_unique(kind.files, file)
			for line in member.lines: _add_span(kind, line.file, line.start, line.end)
			for path in member.get("copies", {}):
				if not kind.copies.has(path): kind.copies[path] = []
				kind.copies[path].append_array(member.copies[path])
	return folded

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
			if segs.size() >= 2 and Index.slugify(str(segs[0])) != Index.slugify(str(level.name)) and not _is_engine_name(str(segs[0])) and str(segs[0]).to_lower() not in ["main", "world", "root", "level"]:
				parent_counts[str(segs[0])] = int(parent_counts.get(str(segs[0]), 0)) + 1
	for pnm in parent_counts:
		if int(parent_counts[pnm]) >= 2:
			var clean := humanize_name(str(pnm)); var pid := "place_%s_%s" % [lslug, Index.slugify(clean)]
			if not places.has(pid): places[pid] = {"id": pid, "name": clean, "center": null, "parent_prefix": str(pnm) + "/", "source": "scene_group"}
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
	var main_nodes: Array = scenes.get(str(proj.main_scene).trim_prefix("res://"), {}).get("nodes", [])
	var main_script := str(main_nodes[0].get("script", "")).trim_prefix("res://") if not main_nodes.is_empty() else ""
	for srel in sc_keys:
		var nodes: Array = scenes[srel].get("nodes", [])
		if not nodes.is_empty() and str(nodes[0].get("type", "")) in UI_TYPES:
			var disp := str(nodes[0].get("display_name", "")).strip_edges()
			if disp.is_empty(): disp = humanize_name(str(srel).get_file().get_basename())
			var it := _make_item("screen_" + Index.slugify(str(srel).get_file().get_basename()), disp, "screen", "ui_scene")
			it.scene = "res://" + str(srel); it.show = {"scene": it.scene}; _add_unique(it.files, str(srel))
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
			if srel == main_script and fn.get("params", []).is_empty(): it.show = {"calls": [fname]}
			it.match_keys = ["func|%s|%s" % [str(srel), fname]]; add_item.call(it)
		if kept == 0:
			var it := _make_item("script_" + Index.slugify(fstem), humanize_name(fstem) + " Script", "rule", "script")
			it.group = str(srel).get_file(); _add_span(it, str(srel), 1, int(sc.line_count)); it.match_keys = ["script|" + str(srel)]; add_item.call(it)

	var level_nodes := {}; var level_paths := {}
	for lv in levels:
		var lid := str(lv.id); var lscene := str(lv.get("scene", ""))
		var snap_dict: Dictionary = level_snaps.get(lid, {}) if level_snaps.get(lid) is Dictionary else {}
		var snap_nodes: Array = snap_dict.get("nodes", []) if snap_dict.get("nodes") is Array else []
		lv.probed = bool(snap_dict.get("ok", false)) and not snap_nodes.is_empty()
		if snap_nodes.is_empty() and str(lv.get("source", "")) == "scene" and scenes.has(lscene.trim_prefix("res://")):
			lv.probed = true
			for rn in scenes[lscene.trim_prefix("res://")].get("nodes", []):
				var par := str(rn.get("parent", ""))
				if not par.is_empty():
					snap_nodes.append({"path": str(rn.name) if par == "." else (par + "/" + str(rn.name)), "parent_path": "" if par == "." else par, "name": str(rn.name), "display_name": str(rn.get("display_name", "")), "type": str(rn.type), "scene": str(rn.get("instance", "")), "script": str(rn.get("script", "")), "grove_id": str(rn.get("grove_id", "")), "pos": rn.get("pos"), "animations": rn.get("animations", []), "has_skeleton": false, "creator": ""})
		level_nodes[lid] = snap_nodes; level_paths[lid] = {}
		for nd in snap_nodes:
			if nd is Dictionary: level_paths[lid][str(nd.get("path", ""))] = nd

	var seen_actors := {}
	for lv in levels:
		var lid := str(lv.id); var lslug := lid.trim_prefix("level_"); var lscene := str(lv.get("scene", ""))
		var snap_nodes: Array = level_nodes[lid]; var by_path: Dictionary = level_paths[lid]
		var containers := {}
		for nd in snap_nodes:
			if not (nd is Dictionary): continue
			var above := str(nd.get("parent_path", ""))
			while not above.is_empty(): containers[above] = true; above = above.get_base_dir()
		var shared := _shared_names(snap_nodes, scenes)
		var node_keys := func(path: String) -> Array:
			var nd: Dictionary = by_path[path]
			return _path_keys("node", lid, path, "" if nd.get("aabb_min") == null and containers.has(path) else _look(nd), nd.get("pos"), shared)
		var level_items := []; var loose_shapes := []; var unnamed := []; var repeated := {}
		var claimed := {}
		for it in _named_batches(declared_rel, levels, level_paths, lv, entries, items):
			add_item.call(it); level_items.append(it)
			for batch in [it.copies, it.surfaces]:
				for path in batch:
					var taken: Dictionary = claimed.get_or_add(path, {})
					for index in batch[path]: taken[index] = true
		for nd in snap_nodes:
			if not (nd is Dictionary) or str(nd.get("path", "")).is_empty(): continue
			if nd.get("batch_only", false): continue
			nd = _unclaimed(nd, claimed)
			if nd.is_empty(): continue
			var npath := str(nd.path); var nm := str(nd.get("name", "")); var ntype := str(nd.get("type", "")); var gid := str(nd.get("grove_id", ""))
			var nscr := str(nd.get("script", "")).trim_prefix("res://"); var nscene := str(nd.get("scene", ""))
			var has_skel := bool(nd.get("has_skeleton", false)); var has_limbs := bool(nd.get("has_moving_limbs", false)); var is_inst := not nscene.is_empty()
			var engine_named := _is_engine_name(nm); var has_pieces: bool = ntype in ["MeshInstance3D", "MultiMeshInstance3D"] and not nd.get("pieces", []).is_empty()
			if ntype in SKIP_NODE_TYPES or ntype in UI_TYPES or ntype in ["AudioStreamPlayer", "AudioStreamPlayer2D", "AudioStreamPlayer3D", "Node"] or (bool(nd.get("level_node", false)) and nd.get("aabb_min") == null): continue
			if ntype == "Label3D" and not str(nd.get("label_text", "")).strip_edges().is_empty():
				nd = nd.duplicate()
				if nd.get("display_name", "").is_empty(): nd.display_name = nd.label_text.strip_edges()
			if ntype == "StaticBody3D" and not bool(nd.get("has_visual", true)) and gid.is_empty() and nscr.is_empty() and not is_inst: continue
			if gid.is_empty() and not is_inst and nscr.is_empty() and not has_skel and not has_limbs and ntype in ["Node3D", "Node2D"] and nd.get("aabb_min") == null and containers.has(npath): continue
			if gid.is_empty() and not is_inst and nscr.is_empty() and not has_skel and not has_limbs and str(nd.get("display_name", "")).is_empty():
				if engine_named and ntype not in ["CharacterBody3D", "CharacterBody2D"]:
					var cr_tag := str(nd.get("creator", "")).strip_edges(); var kin := []
					for egk in repeated:
						if not repeated[egk][0].has("unnamed_sig") and not cr_tag.is_empty() and str(repeated[egk][0].get("creator", "")) == cr_tag and str(repeated[egk][0].get("type", "")) == ntype and nd.get("parent_path") == repeated[egk][0].get("parent_path") and nd.get("mesh_size") == repeated[egk][0].get("mesh_size") and (ntype != "MeshInstance3D" or _unnamed_signature(nd, lid) == _unnamed_signature(repeated[egk][0], lid)): kin = repeated[egk]; break
					if not kin.is_empty(): kin.append(nd)
					elif has_pieces: loose_shapes.append(nd)
					else: nd.unnamed_sig = _unnamed_signature(nd, lid); repeated[npath] = [nd]
					continue
				if is_made_up_name(nm) and ntype in ["MeshInstance3D", "MultiMeshInstance3D", "CSGBox3D", "CSGSphere3D", "CSGCylinder3D", "CSGMesh3D", "StaticBody3D"]:
					if has_pieces: loose_shapes.append(nd); continue
			if has_skel or has_limbs or ntype in ["CharacterBody3D", "CharacterBody2D"]:
				var raw_n := nm if not engine_named else (nscene.get_file().get_basename() if is_inst else (nscr.get_file().get_basename() if not nscr.is_empty() else "Character"))
				var disp := _resolved_name(nd, gid, declared_rel, raw_n)
				var dup_anon := nm.begins_with("@"); var ckey := (gid if not gid.is_empty() else Index.slugify(disp if dup_anon else _resolved_name(nd, gid, declared_rel, nm))) + (("_" + _qpos(nd.get("pos"), 1.0)) if dup_anon else "")
				var origin := gid if not gid.is_empty() else (nscene if is_inst else nscr); var akey := ckey + "|" + origin
				if not dup_anon and not origin.is_empty() and seen_actors.has(akey) and str(items[seen_actors[akey]].level_id) != lid:
					var seen: Dictionary = items[seen_actors[akey]]
					seen.also_in[lid] = {"nodes": [npath], "pos": nd.get("pos"), "aabb_min": nd.get("aabb_min"), "aabb_max": nd.get("aabb_max")}
					for part in nd.get("parts", []):
						if not part.has("path"): continue
						for own in seen.parts:
							if own.has("id") and own.name == part.name: items[own.id].also_in[lid] = {"nodes": [part.path], "pos": part.pos, "aabb_min": part.aabb_min, "aabb_max": part.aabb_max}
					_add_unique(seen.nodes, npath); _attach_node_files(seen, nd, entries, lscene); continue
				var idx_cid := str(base_by_node.get("%s|%s" % [lscene, npath], "")) if (gid.is_empty() and not dup_anon) else ""
				var ch := _make_item(gid if not gid.is_empty() else (idx_cid if not idx_cid.is_empty() else ("char_" + ckey)), disp, "character", "actor")
				ch.level_id = lid; ch.scene = nscene if is_inst else lscene; ch.pos = nd.get("pos"); ch.aabb_min = nd.get("aabb_min"); ch.aabb_max = nd.get("aabb_max")
				ch.animations = nd.get("animations", []).duplicate(); ch.parts = nd.get("parts", []).duplicate()
				_add_unique(ch.nodes, npath); _attach_node_files(ch, nd, entries, lscene); ch.unclear = engine_named or is_made_up_name(disp)
				ch.match_keys = (["gid|" + gid] if not gid.is_empty() else []) + node_keys.call(npath)
				if gid.is_empty() and _is_own_path(npath, shared): ch.match_keys.append("char|%s|%s" % ["" if not origin.is_empty() else lid, akey])
				add_item.call(ch); level_items.append(ch)
				if not dup_anon and not origin.is_empty(): seen_actors[akey] = ch.id
				continue
			var clean_nm := nm
			if clean_nm.begins_with("@"):
				clean_nm = nscene.get_file().get_basename() if is_inst else nscr.get_file().get_basename()
			var base_nm := RegEx.create_from_string("[_\\- ]*[0-9]+$").sub(clean_nm, "", true).strip_edges()
			var has_num := base_nm != clean_nm
			var gk := gid if not gid.is_empty() else (("inst|" + nscene) if is_inst else (("num|" + Index.slugify(base_nm)) if (has_num and not base_nm.is_empty()) else ("node|" + npath)))
			if not repeated.has(gk): repeated[gk] = []
			repeated[gk].append(nd)
		var rkeys := repeated.keys(); rkeys.sort()
		for gk in rkeys:
			var grp: Array = repeated[gk]; var first: Dictionary = grp[0]; var gid := str(first.get("grove_id", ""))
			var raw_n := str(first.name)
			if _is_engine_name(raw_n):
				raw_n = str(first.get("scene", "")).get_file().get_basename()
				if raw_n.is_empty(): raw_n = str(first.get("script", "")).get_file().get_basename()
				if raw_n.is_empty(): raw_n = gid
			var bn := RegEx.create_from_string("[_\\- ]*[0-9]+$").sub(raw_n, "", true).strip_edges()
			var disp := _resolved_name(first, gid, declared_rel, bn if not bn.is_empty() else raw_n)
			var sig := str(first.get("unnamed_sig", ""))
			var idx_pid := str(base_by_node.get("%s|%s" % [lscene, str(first.path)], "")) if (gid.is_empty() and grp.size() == 1) else ""
			var pit := _make_item(gid if not gid.is_empty() else (idx_pid if not idx_pid.is_empty() else ("prop_%s_%s" % [lslug, Index.slugify(disp) if sig.is_empty() else Index.slugify(str(first.type)) + "_" + _qpos(first.get("pos"), 1.0)])), disp, "prop", "scene_prop" if not str(first.get("scene", "")).is_empty() else "prop")
			pit.level_id = lid; pit.scene = str(first.scene) if not str(first.get("scene", "")).is_empty() else lscene
			pit.pos = first.get("pos"); pit.animations = first.get("animations", []).duplicate()
			for nd in grp:
				_add_unique(pit.nodes, str(nd.path)); _merge_aabb(pit, nd.get("aabb_min"), nd.get("aabb_max")); _attach_node_files(pit, nd, entries, lscene)
				if str(nd.type) == "MultiMeshInstance3D":
					for piece in nd.get("pieces", []):
						pit.parts.append({"name": disp, "type": "MultiMeshCluster", "count": 1, "aabb_min": piece.lo, "aabb_max": piece.hi, "copies": {str(nd.path): [int(piece.index)]}})
				elif grp.size() > 1: pit.parts.append({"name": disp if _is_engine_name(str(nd.name)) else str(nd.name), "type": str(nd.type), "pos": nd.get("pos"), "nodes": [nd.path], "aabb_min": nd.get("aabb_min"), "aabb_max": nd.get("aabb_max")})
				elif nd.get("parts") is Array and not nd.parts.is_empty(): pit.parts = nd.parts.duplicate()
			if not gid.is_empty() and declared_rel.get(gid) is Dictionary and declared_rel[gid].get("relations") is Dictionary: pit.relations = declared_rel[gid].relations.duplicate(true)
			pit.unclear = is_made_up_name(disp) or disp.to_lower() in ["thing", "prop", "obj", "block", "shape", "piece"]
			pit.match_keys = ["gid|" + gid] if not gid.is_empty() else []
			pit.match_keys.append_array(node_keys.call(str(first.path)) if grp.size() == 1 else ["fold|%s|%s" % [lid, gk]])
			if grp.size() > 1 or not gid.is_empty(): _add_unique(pit.match_keys, "prop|%s|%s" % [lid, Index.slugify(disp)])
			if not sig.is_empty():
				pit.shape_sig = sig; pit.unclear = true
				if pit.parts.is_empty(): pit.parts = first.get("pieces", []).map(func(piece): return {"name": str(piece.shape), "type": "MeshInstance3D"})
				unnamed.append(pit)
			add_item.call(pit); level_items.append(pit)
		for obj in _object_items(loose_shapes, lid, lscene, shared):
			add_item.call(obj); level_items.append(obj)
			if obj.unclear: unnamed.append(obj)
		_name_unnamed(unnamed, by_path, declared_rel)
		var folded := _fold_objects(level_items, node_keys, add_item)
		_add_holders(level_items, folded, by_path, lv, entries, declared_rel, base_by_node, shared, add_item)
		if not snap_nodes.is_empty() or str(lv.source) != "method": _assign_places(lv, level_items, snap_nodes)
		for it in level_items:
			if it.has("members"): continue
			for i in it.parts.size():
				var part: Dictionary = it.parts[i]
				if not part.has("path") or not part.has("aabb_min"): continue
				if claimed.has(part.path):
					var rest := _unclaimed(by_path[part.path], claimed)
					if rest.is_empty(): continue
					part.aabb_min = rest.aabb_min; part.aabb_max = rest.aabb_max
				var child := _make_item(it.id + "_" + Index.slugify(part.name), "Part %d" % (i + 1) if _is_engine_name(part.name) else humanize_name(part.name), "part", "part")
				child.parent_id = it.id
				child.level_id = lid; child.scene = it.scene; child.nodes = [part.path]
				child.files = it.files; child.lines = it.lines; child.pos = part.pos
				child.aabb_min = part.aabb_min; child.aabb_max = part.aabb_max
				child.match_keys = _path_keys("part", lid, part.path, "part:" + str(part.name), part.pos, shared)
				add_item.call(child)
				part.id = child.id

	for raw_id in declared_rel:
		var did := str(raw_id).strip_edges()
		if did.is_empty() or not (declared_rel[raw_id] is Dictionary): continue
		var d: Dictionary = declared_rel[raw_id]
		if items.has(did):
			if d.get("relations") is Dictionary: items[did].relations = d.relations.duplicate(true)
			if d.get("show") is Dictionary: items[did].show = d.show.duplicate(true)
			continue
		if d.has("copies") or d.has("surfaces"): continue
		var it := _make_item(did, str(d.get("name", humanize_name(did))), "screen" if d.get("show") is Dictionary else "rule", str(d.get("kind", "declared")))
		if d.get("show") is Dictionary: it.show = d.show.duplicate(true)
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

static func _is_row(it: Dictionary) -> bool:
	return str(it.get("kind", "")) == "object_kind" or (it.get("nodes", []).size() > 1 and it.get("match_keys", []).any(func(mk): return str(mk).begins_with("prop|")))

static func _match_pass(key: String) -> int:
	return {"gid": 0, "place": 2, "counter": 3, "prop": 3}.get(key.get_slice("|", 0), 1)

# Cells are wider than RECONCILE_DIST, so items that close are always in touching cells.
static func _match_cell(pos: Array) -> Vector3i:
	var size := ceilf(RECONCILE_DIST)
	return Vector3i(floori(float(pos[0]) / size), floori(float(pos[1]) / size), floori(float(pos[2]) / size))

# The ids filed in the cell around pos and the cells touching it.
static func _ids_near(cells: Dictionary, pos: Variant) -> Array:
	var ids := []
	if not (pos is Array and pos.size() >= 3): return ids
	var at := _match_cell(pos)
	for x in [-1, 0, 1]:
		for y in [-1, 0, 1]:
			for z in [-1, 0, 1]:
				ids.append_array(cells.get(at + Vector3i(x, y, z), []))
	return ids

static func _pair_items(prev_items: Dictionary, items: Dictionary) -> Dictionary:
	var by_key := {}; var pairs := {}; var claimed := {}; var fids: Array = items.keys(); fids.sort()
	for pid in prev_items:
		var side := "row|" if _is_row(prev_items[pid]) else ""
		for mk in prev_items[pid].get("match_keys", []):
			var known := str(by_key.get(side + str(mk), ""))
			if known.is_empty() or (str(prev_items[known].get("status", "")) == "gone" and str(prev_items[pid].get("status", "")) != "gone"): by_key[side + str(mk)] = str(pid)
	var can_resemble := func(pid: String, fit: Dictionary) -> bool:
		var pit: Dictionary = prev_items[pid]
		# Proximity must never replace an explicit batch ID or transfer its rename.
		if fit.has("surfaces") or pit.has("surfaces"): return false
		return str(pit.get("category", "")) == str(fit.get("category", "")) and _is_row(pit) == _is_row(fit) and not fit.has("members") and not pit.has("members")
	for step in 4:
		for fid in fids:
			if pairs.has(fid): continue
			var side := "row|" if _is_row(items[fid]) else ""
			for mk in items[fid].get("match_keys", []):
				var c := str(by_key.get(side + str(mk), ""))
				if _match_pass(str(mk)) == step and not c.is_empty() and not claimed.has(c): claimed[c] = true; pairs[fid] = c; break
		if step != 2: continue
		var cells := {}; var near := []
		for pid in prev_items:
			var at = prev_items[pid].get("pos")
			if not claimed.has(pid) and at is Array and at.size() >= 3: cells.get_or_add(_match_cell(at), []).append(pid)
		for fid in fids:
			if pairs.has(fid): continue
			var fit: Dictionary = items[fid]
			for pid in _ids_near(cells, fit.get("pos")):
				var pit: Dictionary = prev_items[pid]
				var d := _vec3_dist(fit.get("pos"), pit.get("pos"))
				if d > RECONCILE_DIST or str(pit.get("level_id", "")) != str(fit.get("level_id", "")) or not can_resemble.call(str(pid), fit): continue
				var sk := str(pit.get("kind", "")) == str(fit.get("kind", ""))
				var ss := (not str(fit.get("scene", "")).is_empty()) and str(pit.get("scene", "")) == str(fit.get("scene", ""))
				var sh := (not str(fit.get("shape_sig", "")).is_empty()) and str(pit.get("shape_sig", "")) == str(fit.get("shape_sig", ""))
				if (str(pit.get("status", "")) == "gone" and not (sk or ss or sh)) or (not sk and not ss and not sh and d > 0.75): continue
				near.append([d - (0.8 if ss else 0.0) - (0.6 if sh else 0.0) - (0.3 if sk else 0.0), str(fid), str(pid)])
		near.sort()
		for hit in near:
			if not pairs.has(hit[1]) and not claimed.has(hit[2]): claimed[hit[2]] = true; pairs[hit[1]] = hit[2]
	for fid in fids:
		if not pairs.has(fid) and prev_items.has(fid) and not claimed.has(fid) and can_resemble.call(str(fid), items[fid]): claimed[fid] = true; pairs[fid] = str(fid)
	return pairs

static func reconcile(prev_map: Dictionary, fresh_map: Dictionary, probe_ok: bool = true) -> Dictionary:
	if prev_map.is_empty() or not (prev_map.get("items") is Dictionary) or prev_map.items.is_empty():
		var first: Dictionary = fresh_map.duplicate(true)
		if not (first.get("user_renames") is Dictionary): first.user_renames = {}
		return first
	var out: Dictionary = fresh_map.duplicate(true)
	var prev_items: Dictionary = prev_map.get("items", {}); var fresh_items: Dictionary = fresh_map.get("items", {})
	var user_renames: Dictionary = prev_map.get("user_renames", {}).duplicate(true) if prev_map.get("user_renames") is Dictionary else {}
	for pid in prev_items:
		var pit: Dictionary = prev_items[pid]
		var un := str(pit.get("user_name", "")).strip_edges()
		if not un.is_empty() and not user_renames.has(pid): user_renames[pid] = un
	var absorbed := {}
	for fid in fresh_items:
		for mk in fresh_items[fid].get("absorbs", []): absorbed[str(mk)] = true
	var was_absorbed := func(pid) -> bool: return not user_renames.has(pid) and prev_items[pid].get("match_keys", []).any(func(mk): return absorbed.has(str(mk)))
	var f2p := _pair_items(prev_items, fresh_items); var claimed := {}; var fids: Array = fresh_items.keys(); fids.sort()
	for fid in f2p: claimed[f2p[fid]] = true
	var reserved := {}
	for pid in prev_items:
		if not was_absorbed.call(pid): reserved[str(pid)] = true
	for fid in f2p: reserved[str(f2p[fid])] = true
	var final_items := {}
	for fid in fids:
		var fit: Dictionary = fresh_items[fid].duplicate(true); var final_id := str(f2p.get(fid, ""))
		if final_id.is_empty():
			var cid := str(fid); var n := 2
			while reserved.has(cid): cid = "%s_%d" % [str(fid), n]; n += 1
			reserved[cid] = true; final_id = cid
		fit.id = final_id; fit.status = "present"
		f2p[fid] = final_id
		if prev_items.has(final_id):
			var p0: Dictionary = prev_items[final_id]
			if bool(fit.get("unclear", false)) and not bool(p0.get("unclear", true)) and not is_made_up_name(str(p0.get("auto_name", ""))):
				fit.auto_name = str(p0.auto_name); fit.name = str(p0.auto_name); fit.unclear = false; fit.model_named = bool(p0.get("model_named", false))
		final_items[final_id] = fit
	for item in final_items.values():
		if item.has("parent_id"): item.parent_id = f2p.get(item.parent_id, item.parent_id)
		for part in item.get("parts", []):
			if part.has("id"): part.id = f2p.get(part.id, part.id)
		if item.has("kind_id"): item.kind_id = f2p.get(item.kind_id, item.kind_id)
		if item.has("holder_id"): item.holder_id = f2p.get(item.holder_id, item.holder_id)
		if item.has("members"): item.members = item.members.map(func(id): return f2p.get(id, id)).filter(func(id): return final_items.has(id))
	var blind := {}
	for lv in out.levels:
		if not probe_ok and str(lv.source) == "method": blind[str(lv.id)] = true
	var now_iso := Time.get_datetime_string_from_system(true, true) + "Z"
	for pid in prev_items:
		if claimed.has(pid) or was_absorbed.call(pid): continue
		if blind.has(str(prev_items[pid].get("level_id", ""))): final_items[str(pid)] = prev_items[pid].duplicate(true); continue
		var g: Dictionary = prev_items[pid].duplicate(true); g.id = str(pid); g.status = "gone"
		if str(g.get("gone_at", "")).is_empty(): g.gone_at = now_iso
		final_items[str(pid)] = g
	for iid in final_items:
		var un := str(user_renames.get(iid, "")).strip_edges()
		if not un.is_empty(): final_items[iid].user_name = un; final_items[iid].name = un; final_items[iid].unclear = false
	_inherit_kind_names(final_items)
	out.items = final_items; out.user_renames = user_renames
	return out

static func _inherit_kind_names(items: Dictionary) -> void:
	for it in items.values():
		if not (it.has("kind_id") or it.has("holder_id")) or not str(it.user_name).is_empty(): continue
		var kind: Dictionary = items.get(it.get("kind_id", ""), {})
		var holder: Dictionary = items.get((it if kind.is_empty() else kind).get("holder_id", ""), {})
		if not str(kind.get("user_name", "")).is_empty():
			it.name = kind.name; it.unclear = false
		elif it.unclear and it.has("suffix") and not str(holder.get("user_name", "")).is_empty():
			it.name = holder.name + it.suffix

static func apply_user_rename(map_data: Dictionary, item_id: String, new_name: String) -> Dictionary:
	var clean := _sanitize_label(new_name, 64)
	if clean.is_empty(): return {"ok": false, "error": "Enter a non-empty name."}
	if not (map_data.get("items") is Dictionary) or not map_data.items.has(item_id): return {"ok": false, "error": "Item '%s' not found in map." % item_id}
	if not (map_data.get("user_renames") is Dictionary): map_data.user_renames = {}
	map_data.user_renames[item_id] = clean
	var it: Dictionary = map_data.items[item_id]; it.user_name = clean; it.name = clean; it.unclear = false
	_inherit_kind_names(map_data.items)
	return {"ok": true, "id": item_id, "name": clean}

# --- Pass 2: One Model Question (Strictly Verified Against Real Facts) ---

static func naming_ask(host: Node) -> Callable:
	return func(sys: String, prompt: String, imgs: Array) -> Dictionary:
		var model = host.model; var lowest := ""
		for level in ["none", "minimal", "low", "medium", "high", "xhigh", "max"]:
			if level in model.efforts: lowest = level; break
		var chosen := str(host.ai_model).strip_edges()
		if chosen.is_empty() and model.get("plan_account") != null and bool(model.plan_account.enabled):
			chosen = str(model.plan_account.selected).strip_edges()
		if not imgs.is_empty() and not (await model.vision_capability({"provider": "ollama", "model": ""}, chosen)).supported: imgs = []
		var silent_ctx := {"effort": lowest, "on_delta": func(_t): pass, "on_thinking": func(_t): pass}
		return await model.ask_free(sys, prompt, imgs, chosen, {}, silent_ctx)

static func _collect_snapshot_truth(snap_dir: String) -> Dictionary:
	var file_lines := {}; var text := {}
	for e in Index.effective_files(snap_dir):
		var rel := str(e.rel)
		if rel.begins_with(".") or "/." in rel or Sandbox.is_working_path(rel): continue
		file_lines[rel] = 0
		if rel.ends_with(".gd"):
			var r := BoxIO.read_regular_text(str(e.root), rel, 262144)
			if r.ok: text[rel] = str(r.text).replace("\r\n", "\n").split("\n"); file_lines[rel] = text[rel].size()
	return {"file_lines": file_lines, "text": text, "valid_nodes": {}}

static func _valid_nodes(map_data: Dictionary, probe_levels: Dictionary) -> Dictionary:
	var out := {}
	for id in map_data.items:
		for np in map_data.items[id].nodes: out[str(np)] = true
	for lid in probe_levels:
		for nd in probe_levels[lid].get("nodes", []):
			if nd is Dictionary and not str(nd.get("path", "")).is_empty(): out[str(nd.path)] = true
	return out

static func build_model_packet(map_data: Dictionary, truth: Dictionary, probe_levels: Dictionary = {}) -> Dictionary:
	var levels: Array = map_data.levels.filter(func(lv): return not bool(lv.get("play_only", false)))
	var hidden := {}
	for lv in map_data.levels:
		if bool(lv.get("play_only", false)): hidden[str(lv.id)] = true
	var pictures := {}; var items_summary := []; var map_items: Dictionary = map_data.get("items", {}); var ids: Array = map_items.keys(); ids.sort()
	for id in ids:
		var it: Dictionary = map_items[id]
		if str(it.get("status", "present")) == "present" and not hidden.has(str(it.level_id)) and not it.has("kind_id") and not it.has("parent_id") and it.kind != "holder":
			var sig := _kind_key(it)
			if it.unclear and not sig.is_empty() and pictures.has(sig): continue
			var row := {"id": id, "name": str(it.name), "category": str(it.category), "kind": str(it.kind), "level_id": str(it.level_id), "unclear": bool(it.unclear), "pos": it.pos, "files": it.files, "lines": it.lines, "nodes": it.nodes.slice(0, 6), "parts_n": it.parts.size()}
			if it.unclear and not sig.is_empty():
				var sample: Dictionary = map_items[it.members[0]] if it.has("members") else it
				row.shapes = sample.parts.map(func(part): return [part.name, part.get("count", 1)])
				pictures[sig] = {"sample": sample, "row": row}
			items_summary.append(row)
	var images := Objects.portraits(pictures.values(), probe_levels)
	var code := []; var used := 0
	for rel in truth.text:
		if used >= MAX_CODE_PACKET_CHARS: break
		var num := PackedStringArray(); var lns: PackedStringArray = truth.text[rel]
		for i in lns.size(): num.append("%d: %s" % [i + 1, lns[i]])
		var chunk := "\n".join(num)
		if chunk.length() > MAX_CODE_PACKET_CHARS - used: chunk = chunk.left(MAX_CODE_PACKET_CHARS - used) + "\n..."
		code.append({"file": rel, "lines": lns.size(), "code": chunk}); used += chunk.length()
	var sys := "Organize a Godot game's map from verified facts and code. Return ONLY strict JSON with optional keys: \"levels\" ([{\"name\",\"method\",\"arg\",\"arg_type\",\"scene\"}]), \"names\" ({\"<existing_id>\":{\"name\",\"category\",\"place\"}}), \"items\" ([{\"id\",\"name\",\"category\",\"kind\",\"level_id\",\"place\",\"files\",\"lines\":[{\"file\",\"start\",\"end\"}],\"nodes\",\"pos\",\"replaces\"}]), \"merges\" ([{\"ids\":[...],\"name\"}]). Valid categories: character, prop, fight, conversation, screen, sound, rule. Never invent files, lines, or nodes. To change a listed item, reuse its ID."
	var prompt := "Game: %s (main_scene: %s)\nLevels: %s\nPass-1 items: %s\nCode:\n%s" % [str(map_data.get("title", "")), str(map_data.get("main_scene", "")), JSON.stringify(levels), JSON.stringify(items_summary), JSON.stringify(code)]
	return {"system": sys, "prompt": prompt, "images": images}

static func parse_model_json(raw_reply: String) -> Dictionary:
	var s := raw_reply.strip_edges()
	if s.is_empty(): return {"ok": false, "error": "Empty model reply."}
	var candidates := [s]
	var f0 := s.find("```")
	if f0 >= 0:
		var inner := s.substr(f0 + 3)
		if inner.begins_with("json"): inner = inner.substr(4)
		var f1 := inner.find("```")
		if f1 >= 0: candidates.append(inner.substr(0, f1).strip_edges())
	var b0 := s.find("{"); var b1 := s.rfind("}")
	if b0 >= 0 and b1 > b0: candidates.append(s.substr(b0, b1 - b0 + 1).strip_edges())
	for cand in candidates:
		if cand.is_empty(): continue
		var j := JSON.new()
		if j.parse(cand) == OK and j.data is Dictionary: return {"ok": true, "doc": j.data}
	return {"ok": false, "error": "Model reply is not valid JSON."}

static func extract_candidate_code_levels(doc: Dictionary, main_scene: String, file_lines: Dictionary) -> Array:
	var out := []; var id_re := RegEx.create_from_string("^[A-Za-z_][A-Za-z0-9_]*$")
	if not (doc.get("levels") is Array): return out
	for ent in doc.levels:
		if not (ent is Dictionary): continue
		var nm := _sanitize_label(str(ent.get("name", "")), 48); var meth := str(ent.get("method", "")).strip_edges()
		var at := str(ent.get("arg_type", "int")).strip_edges().to_lower(); var sc := str(ent.get("scene", main_scene)).strip_edges()
		if sc.is_empty(): sc = main_scene
		if nm.length() < 2 or is_made_up_name(nm) or id_re.search(meth) == null or at not in ["int", "string", "none"] or not file_lines.has(sc.trim_prefix("res://")): continue
		out.append({"id": "level_" + Index.slugify(nm), "name": nm, "index": out.size(), "source": "method", "scene": sc, "loader": {"method": meth, "arg": ent.get("arg", 0), "arg_type": at}, "play_only": false, "places": []})
	return out

static func _loader_key(level: Dictionary) -> String:
	var ld: Dictionary = level.loader; var at := str(ld.get("arg_type", "none"))
	return "%s|%s|%s|%s" % [str(level.scene), str(ld.get("method", "")), at, "" if at == "none" else (str(int(ld.get("arg", 0))) if at == "int" else str(ld.get("arg", "")))]

static func _new_code_levels(proposed: Array, map_data: Dictionary) -> Array:
	var out := []; var loaders := {}; var used := {}
	for lv in map_data.levels:
		if str(lv.source) == "method": loaders[_loader_key(lv)] = true
		if str(lv.source) == "method" or str(lv.scene) != str(map_data.main_scene): used[str(lv.id)] = true
	for lv in proposed:
		if loaders.has(_loader_key(lv)): continue
		loaders[_loader_key(lv)] = true
		var bid := str(lv.id); var n := 2
		while used.has(lv.id): lv.id = "%s_%d" % [bid, n]; n += 1
		used[lv.id] = true; out.append(lv)
	return out

static func _id_translation(shown: Dictionary, rebuilt: Dictionary) -> Dictionary:
	var sigs := func(it: Dictionary) -> Array:
		var out := []
		for look in [_kind_key(it), str(it.shape_sig)]:
			var s := "%s|%s" % [str(it.kind), look if not look.is_empty() else str(it.name)]
			out.append_array([s + "|" + _qpos(it.pos, 0.5), s])
		return out
	var by_level := {"": {}}
	for lv in rebuilt.levels: by_level[str(lv.id)] = {}
	for id in rebuilt.items:
		var known: Dictionary = by_level[str(rebuilt.items[id].level_id)]
		for s in sigs.call(rebuilt.items[id]).slice(0, 2):
			if not known.has(s): known[s] = str(id)
	var levels := {}; var ids := {}
	for lv in shown.levels:
		var old := str(lv.id); levels[old] = old if by_level.has(old) else ""
		if by_level.has(old): continue
		var best := 0
		for lid in by_level:
			var hits: int = shown.items.values().filter(func(it): return str(it.level_id) == old and (by_level[lid].has(sigs.call(it)[0]) or by_level[lid].has(sigs.call(it)[2]))).size()
			if not str(lid).is_empty() and hits > best: best = hits; levels[old] = str(lid)
	for id in shown.items:
		var it: Dictionary = shown.items[id]; ids[str(id)] = ""
		if str(it.level_id).is_empty(): ids[str(id)] = str(id) if rebuilt.items.has(id) else ""; continue
		var known: Dictionary = by_level[levels[str(it.level_id)]]
		for s in sigs.call(it):
			if known.has(s): ids[str(id)] = known[s]; break
	return {"levels": levels, "items": ids}

static func _translate_doc(doc: Dictionary, moved: Dictionary) -> Dictionary:
	var out := doc.duplicate(true); var ids: Dictionary = moved.items
	var swap := func(id): return ids.get(str(id).strip_edges(), str(id))
	if doc.get("names") is Dictionary:
		out.names = {}
		for id in doc.names: out.names[swap.call(id)] = doc.names[id]
	if out.get("items") is Array:
		for it in out.items:
			if not (it is Dictionary): continue
			var moved_id := str(ids.get(str(it.get("id", "")).strip_edges(), ""))
			if not moved_id.is_empty(): it.id = moved_id
			if it.has("level_id"): it.level_id = moved.levels.get(str(it.level_id).strip_edges(), it.level_id)
			if it.get("replaces") is Array: it.replaces = it.replaces.map(swap)
	if out.get("merges") is Array:
		for m in out.merges:
			if m is Dictionary and m.get("ids") is Array: m.ids = m.ids.map(swap)
	return out

static func _retarget_levels(map_data: Dictionary, levels: Dictionary) -> void:
	for id in map_data.get("items", {}).keys():
		var it: Dictionary = map_data.items[id]; var old := str(it.level_id); var now := str(levels.get(old, old))
		if now.is_empty() or now == old: continue
		var slug := now.trim_prefix("level_")
		if it.kind == "holder" and Index.slugify(str(it.nodes[0])) == slug and str(it.user_name).is_empty(): map_data.items.erase(id); continue
		if not str(it.get("holder", "")).is_empty() and Index.slugify(it.holder) == slug:
			var key := _kind_key(it); it.holder = ""
			it.match_keys = it.match_keys.map(func(mk): return str(mk).replace(key, it.shape_sig))
		it.level_id = now; it.match_keys = it.match_keys.map(func(mk): return str(mk).replace("|%s|" % old, "|%s|" % now))

static func _carry_model_facts(prev: Dictionary, map_data: Dictionary, truth: Dictionary, probe_ok: bool) -> void:
	var prev_items: Dictionary = prev.get("items", {}); var items: Dictionary = map_data.items
	var renames: Dictionary = prev.get("user_renames", {}); var pairs := _pair_items(prev_items, items); var now := {}
	for id in pairs:
		var pid: String = pairs[id]; var it: Dictionary = items[id]; var p: Dictionary = prev_items[pid]
		if not it.match_keys.any(func(mk): return mk in p.get("match_keys", [])): continue
		now[pid] = id; it.user_name = str(renames.get(pid, ""))
		if bool(p.get("model_named", false)): _set_model_name(map_data, it, str(p.auto_name), str(p.category), str(p.kind), str(p.get("model_place", "")))
		for sp in p.lines:
			var kept := {"files": [str(sp.file)], "lines": [sp.duplicate()], "nodes": []}
			if sp.has("first") and _still_there(kept, truth, probe_ok): _add_model_span(it, kept.lines[0])
	var level_ids: Array = map_data.levels.map(func(lv): return str(lv.id))
	for pid in prev_items:
		if not str(prev_items[pid].get("match_keys", [""])[0]).begins_with("model|"): continue
		var c: Dictionary = prev_items[pid].duplicate(true)
		if items.has(pid): continue
		if not _still_there(c, truth, probe_ok): continue
		c.status = "present"; c.erase("gone_at"); c.erase("show"); c.place_id = ""
		if str(c.level_id) not in level_ids: c.level_id = ""
		items[pid] = c; now[pid] = pid
		if not str(c.level_id).is_empty(): _apply_verified_place(map_data, c, str(c.get("model_place", "")))
	var absorber := {}
	for pid in now:
		for mk in prev_items[pid].get("absorbs", []): absorber[str(mk)] = now[pid]
	for id in items.keys():
		if not str(items[id].user_name).is_empty(): continue
		for mk in items[id].match_keys:
			var into := str(absorber.get(str(mk), id))
			if into != str(id) and items.has(into): _absorb(items[into], items[id]); _erase_item(items, id); break

static func _erase_item(items: Dictionary, id: String) -> void:
	var it: Dictionary = items[id]; items.erase(id)
	for up in [str(it.get("kind_id", "")), str(it.get("holder_id", ""))]:
		if not items.has(up): continue
		var row: Dictionary = items[up]; row.members.erase(id)
		row.nodes = row.nodes.filter(func(np): return np not in it.nodes)
		for path in it.get("copies", {}):
			if not row.get("copies", {}).has(path): continue
			row.copies[path] = row.copies[path].filter(func(i): return i not in it.copies[path])
			if row.copies[path].is_empty(): row.copies.erase(path)
		if row.members.is_empty() and up == str(it.get("kind_id", "")): _erase_item(items, up)

static func _still_there(item: Dictionary, truth: Dictionary, probe_ok: bool) -> bool:
	if not item.files.all(func(fp): return truth.file_lines.has(str(fp))): return false
	for sp in item.lines:
		var lns: PackedStringArray = truth.text.get(str(sp.file), PackedStringArray())
		var start := int(sp.start); var at := 0; var first := str(sp.get("first", ""))
		for i in lns.size():
			if not first.strip_edges().is_empty() and lns[i] == first and (at == 0 or absi(i + 1 - start) < absi(at - start)): at = i + 1
		if at > 0: sp.end = mini(int(sp.end) + at - start, lns.size()); sp.start = at
		elif int(sp.end) > lns.size(): return false
	return not probe_ok or item.nodes.is_empty() or item.nodes.any(func(np): return truth.valid_nodes.has(str(np)))

static func _set_model_name(map_data: Dictionary, it: Dictionary, nm: String, cat: String = "", kind: String = "", place: String = "") -> void:
	if not str(it.get("shape_sig", "")).is_empty() and not it.has("kind_id"):
		for other in map_data.items.values():
			if _kind_key(other) == _kind_key(it) and other.unclear and str(other.user_name).is_empty():
				other.name = nm; other.auto_name = nm; other.model_named = true; other.unclear = false
	it.auto_name = nm; it.name = nm; it.unclear = false; it.model_named = true
	for id in it.get("members", []):
		var member: Dictionary = map_data.items.get(id, {})
		if member.get("kind_id") == it.id and member.get("unclear", false) and str(member.get("user_name", "")).is_empty():
			member.name = nm; member.auto_name = nm; member.model_named = true; member.unclear = false
	if cat in VALID_CATEGORIES and not it.has("members") and not it.has("kind_id") and not it.has("parent_id"): it.category = cat
	# The view finds batched scenery by its kind.
	if not kind.is_empty() and not it.has("members") and str(it.kind) != "batched_scenery": it.kind = kind
	if place.length() >= 2 and not is_made_up_name(place) and not str(it.level_id).is_empty(): _apply_verified_place(map_data, it, place)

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
			var info: Dictionary = val if val is Dictionary else {}
			_set_model_name(map_data, it, sname, str(info.get("category", "")).strip_edges().to_lower(), _sanitize_label(str(info.get("kind", "")), 32).to_lower().replace(" ", "_"), _sanitize_label(str(info.get("place", "")), 48))
			accepted.append({"id": id, "name": sname, "action": "rename"})
	var replaced_funcs := {}
	if doc.get("items") is Array:
		for raw_it in doc.items:
			if not (raw_it is Dictionary): continue
			var sname := _sanitize_label(str(raw_it.get("name", "")), 64); var cat := str(raw_it.get("category", "")).strip_edges().to_lower()
			var given := str(raw_it.get("id", "%s_%s" % [cat, sname])).strip_edges(); var raw_id := given if items.has(given) else Index.slugify(given)
			var listed := items.has(raw_id)
			if sname.length() < 2 or is_made_up_name(sname) or (not listed and cat not in VALID_CATEGORIES): rejected.append({"name": sname, "reason": "invalid_name_or_category"}); continue
			var lid := str(raw_it.get("level_id", "")).strip_edges()
			if listed and not str(items[raw_id].get("user_name", "")).is_empty(): rejected.append({"id": raw_id, "reason": "user_renamed"}); continue
			if listed and items[raw_id].kind == "holder": rejected.append({"id": raw_id, "reason": "already_clear"}); continue
			if not listed and not lid.is_empty() and not valid_levels.has(lid): rejected.append({"name": sname, "reason": "unknown_level"}); continue
			var ok_refs := true; var vfiles := []; var vlines := []; var vnodes := []
			for sp in raw_it.get("lines", []):
				if not (sp is Dictionary): ok_refs = false; continue
				var frel := str(sp.get("file", "")).trim_prefix("res://"); var sl := int(sp.get("start", 0)); var el := int(sp.get("end", sl)); var ml := int(file_lines.get(frel, -1))
				if ml <= 0 or sl < 1 or el < sl or el > ml: ok_refs = false; continue
				vlines.append({"file": frel, "start": sl, "end": el, "first": truth.text[frel][sl - 1]}); _add_unique(vfiles, frel)
			for rf in raw_it.get("files", []):
				var frel := str(rf).trim_prefix("res://")
				if not file_lines.has(frel): ok_refs = false; continue
				_add_unique(vfiles, frel)
			if listed:
				var it: Dictionary = items[raw_id]
				_set_model_name(map_data, it, sname, cat, _sanitize_label(str(raw_it.get("kind", "")), 32).to_lower().replace(" ", "_"), _sanitize_label(str(raw_it.get("place", "")), 48))
				for fp in vfiles: _add_unique(it.files, fp)
				for sp in vlines: _add_model_span(it, sp)
				accepted.append({"id": raw_id, "name": sname, "action": "update"})
			else:
				for rn in raw_it.get("nodes", []):
					if not valid_nodes.has(str(rn).strip_edges()): ok_refs = false; break
					_add_unique(vnodes, str(rn).strip_edges())
				if not ok_refs or (vfiles.is_empty() and vnodes.is_empty()): rejected.append({"name": sname, "reason": "unverified_file_line_or_node"}); continue
				var nit := _make_item(raw_id, sname, cat, _sanitize_label(str(raw_it.get("kind", cat)), 32).to_lower().replace(" ", "_"))
				nit.level_id = lid; nit.scene = str(valid_levels[lid].get("scene", "")) if valid_levels.has(lid) else ""
				nit.files = vfiles; nit.lines = vlines; nit.nodes = vnodes
				if raw_it.get("pos") is Array and raw_it.pos.size() >= 3:
					var p: Array = raw_it.pos; nit.pos = [float(p[0]), float(p[1]), float(p[2])]
					nit.aabb_min = [float(p[0]) - 0.8, float(p[1]), float(p[2]) - 0.8]; nit.aabb_max = [float(p[0]) + 0.8, float(p[1]) + 1.8, float(p[2]) + 0.8]
				if not lid.is_empty():
					var pl_s := _sanitize_label(str(raw_it.get("place", "")), 48)
					_apply_verified_place(map_data, nit, pl_s if (pl_s.length() >= 2 and not is_made_up_name(pl_s)) else "Main Area")
				nit.match_keys = ["model|" + raw_id]
				items[raw_id] = nit; accepted.append({"id": raw_id, "name": sname, "action": "item"})
			if raw_it.get("replaces") is Array:
				for rep_id in raw_it.replaces:
					var rid := str(rep_id).strip_edges()
					if rid != raw_id and items.has(rid) and str(items[rid].get("user_name", "")).is_empty() and str(items[rid].get("kind", "")) in ["function", "script", "declared"]: replaced_funcs[rid] = raw_id
	for rid in replaced_funcs:
		if items.has(replaced_funcs[rid]): _absorb(items[replaced_funcs[rid]], items[rid]); items.erase(rid)
	var already_merged := {}
	if doc.get("merges") is Array:
		for m in doc.merges:
			if not (m is Dictionary): continue
			var mids = m.get("ids", []); var mname := _sanitize_label(str(m.get("name", "")), 64)
			if not (mids is Array) or mids.size() < 2 or mname.length() < 2 or is_made_up_name(mname): rejected.append({"ids": mids, "reason": "invalid_merge_spec"}); continue
			var ok_m := true; var blv := ""; var rpos = null; var cids := []
			for raw_mid in mids:
				var mid := str(raw_mid).strip_edges()
				if not items.has(mid) or items[mid].has("parent_id") or items[mid].parts.any(func(p): return p.has("id")) or items[mid].has("copies") or items[mid].has("members") or items[mid].has("kind_id") or already_merged.has(mid) or mid in cids: ok_m = false; break
				var mit: Dictionary = items[mid]
				if not bool(mit.get("unclear", false)) or not str(mit.get("user_name", "")).is_empty(): ok_m = false; break
				if blv.is_empty(): blv = str(mit.get("level_id", "")); rpos = mit.get("pos")
				elif str(mit.get("level_id", "")) != blv or _vec3_dist(rpos, mit.get("pos")) > MERGE_MAX_DIST: ok_m = false; break
				cids.append(mid)
			if not ok_m or cids.size() < 2: rejected.append({"ids": mids, "reason": "merge_failed_reality_check"}); continue
			var keep: Dictionary = items[cids[0]]; _set_model_name(map_data, keep, mname)
			for idx in range(1, cids.size()):
				_absorb(keep, items[cids[idx]])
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
		item.place_id = pid; item.model_place = place_name; return

# --- Context, Pick Targets, Summary & End-to-End Build ---

static func item_chat_context(map_data: Dictionary, item_id: String) -> Dictionary:
	if item_id.is_empty() or not (map_data.get("items") is Dictionary) or not map_data.items.has(item_id): return {}
	var it: Dictionary = map_data.items[item_id]; var lv_name := ""; var pl_name := ""
	for lv in map_data.get("levels", []):
		if str(lv.get("id", "")) == str(it.get("level_id", "")):
			if not bool(lv.get("play_only", false)): lv_name = str(lv.get("name", ""))
			for pl in lv.get("places", []):
				if str(pl.get("id", "")) == str(it.get("place_id", "")): pl_name = str(pl.get("name", "")); break
			break
	return {"id": str(it.id), "name": str(it.name), "copies": it.get("copies", {}), "surfaces": it.get("surfaces", {}), "members": it.get("members", []), "category": str(it.category), "kind": str(it.kind), "level": lv_name, "level_id": str(it.get("level_id", "")), "place": pl_name, "scene": str(it.get("scene", "")), "files": it.get("files", []).duplicate(), "lines": it.get("lines", []).duplicate(true), "nodes": it.get("nodes", []).duplicate(), "pos": it.get("pos"), "relations": it.get("relations", {}).duplicate(true), "status": str(it.get("status", "present"))}

static func level_pick_targets(map_data: Dictionary, level_id: String) -> Array:
	var out := []; var items: Dictionary = map_data.get("items", {}); var ids: Array = items.keys(); ids.sort()
	for id in ids:
		var it: Dictionary = items[id]
		if str(it.get("status", "present")) != "present" or not shown_in(it, level_id): continue
		if it.has("members"): continue
		var spot: Dictionary = it.get("also_in", {}).get(level_id, it)
		var rec := {"id": str(it.id), "name": str(it.name), "kind": str(it.kind), "category": str(it.category),
			"nodes": spot.get("nodes", it.nodes), "copies": it.get("copies", {}),
			"backdrop": str(it.kind) == "batched_scenery" or _is_backdrop_node(spot)}
		if it.has("surfaces"): rec.surfaces = it.surfaces
		if it.has("parent_id"): rec.parent_id = it.parent_id
		if it.get("copies", null) is Dictionary and it.copies.is_empty() and not it.parts.is_empty():
			# Physical parts own their own paths. The picker follows parent_id
			# back up to the whole assembly on the first click.
			var owned: Array = it.parts.filter(func(p): return p.has("id")).map(func(p): return p.path)
			rec.nodes = rec.nodes.filter(func(path): return path not in owned)
		if it.has("kind_id"): rec.kind_id = it.kind_id
		var holder := str(items.get(it.get("kind_id", ""), it).get("holder_id", ""))
		while items.has(holder):
			rec.get_or_add("holder_ids", []).append(holder)
			holder = str(items[holder].get("holder_id", ""))
		if spot.get("pos") is Array: rec.pos = spot.pos
		if spot.get("aabb_min") is Array and spot.get("aabb_max") is Array: rec.aabb_min = spot.aabb_min; rec.aabb_max = spot.aabb_max
		if rec.has("pos") or not rec.copies.is_empty() or (not rec.nodes.is_empty() and rec.category in ["prop", "character"]): out.append(rec)
	var width := func(t: Dictionary) -> float: return maxf(float(t.aabb_max[0]) - float(t.aabb_min[0]), float(t.aabb_max[2]) - float(t.aabb_min[2])) if t.has("aabb_min") else 0.0
	out.sort_custom(func(a, b): return width.call(a) > width.call(b))
	return out

static func level_call_arg(level: Dictionary) -> String:
	if str(level.get("source", "")) != "method": return ""
	var ld: Dictionary = level.get("loader", {}) if level.get("loader") is Dictionary else {}
	var m := str(ld.get("method", "")).strip_edges()
	return "" if m.is_empty() else ("%s:%s:%s" % [m, str(ld.get("arg_type", "none")), str(ld.get("arg", ""))])

# The board counts at every chat update. Counting made-up names is slow, so that is only done on request.
static func summarize_counts(map_data: Dictionary, count_made_up := false) -> Dictionary:
	var items: Dictionary = map_data.get("items", {}); var present := 0; var gone := 0; var made_up := 0; var unclear := 0; var by_cat := {}
	for id in items:
		var it: Dictionary = items[id]
		if it.has("members") or it.has("parent_id"): continue
		if str(it.get("status", "present")) == "gone": gone += 1; continue
		present += 1; var c := str(it.get("category", "prop")); by_cat[c] = int(by_cat.get(c, 0)) + 1
		if count_made_up and is_made_up_name(str(it.get("name", ""))): made_up += 1
		if bool(it.get("unclear", false)): unclear += 1
	var counts := {"levels": map_data.get("levels", []).size(), "present": present, "gone": gone, "unclear": unclear, "by_category": by_cat}
	if count_made_up: counts.made_up = made_up
	return counts

static func _saved_map(project_dir: String) -> Dictionary:
	var r := load_map(project_dir)
	return r.map if r.ok else {}

static func build_clean_map(host: Node, project_dir: String, upper_dir: String = "", opts: Dictionary = {}) -> Dictionary:
	var dirs := FreeMake.layout(project_dir); var snap_dir := str(opts.get("snap_dir", ""))
	var play_out: Dictionary = opts.get("play_outputs", {}) if opts.get("play_outputs") is Dictionary else {}
	if play_out.is_empty(): play_out = FreeMake.inspect_play_outputs(project_dir)
	var mtimes: Dictionary = await BoxIO.in_background(host, FreeWatch.scan_workspace_mtimes.bind(dirs.game, upper_dir))
	var visits: Array = play_out.get("visited_levels", [])
	var fp := _compute_fingerprint(mtimes, visits); var has_scn := mtimes.keys().any(func(k): return str(k).ends_with(".scn"))
	if not snap_dir.is_empty():
		if not DirAccess.dir_exists_absolute(snap_dir): return {"ok": false, "error": "Snapshot directory missing.", "map": _saved_map(project_dir)}
		return await _map_snapshot(host, project_dir, snap_dir, fp, has_scn, visits, opts)
	snap_dir = OS.get_temp_dir().path_join("grove-cmap-snap-%d-%d" % [OS.get_process_id(), Time.get_ticks_usec() % 1000000])
	var sr := FreeWatch.make_readonly_snapshot(dirs.game, upper_dir, dirs.godot_cache, snap_dir)
	if not sr.ok: return {"ok": false, "error": str(sr.get("error", "Snapshot failed.")), "map": _saved_map(project_dir)}
	var res := await _map_snapshot(host, project_dir, snap_dir, fp, has_scn, visits, opts)
	Sandbox.remove_tree(snap_dir)
	return res

static func _map_snapshot(host: Node, project_dir: String, snap_dir: String, fp: String, has_scn: bool, visits: Array, opts: Dictionary, prev_map: Dictionary = {}) -> Dictionary:
	var t0 := Time.get_ticks_msec()
	if prev_map.is_empty():
		prev_map = await BoxIO.in_background(host, _saved_map.bind(project_dir))
	var cancelled: Callable = opts.get("cancelled", Callable())
	var stopped := func() -> bool: return cancelled.is_valid() and bool(cancelled.call())
	var stop_res := {"ok": false, "cancelled": true, "error": "Stopped.", "map": prev_map}
	if stopped.call(): return stop_res
	var known := []; var play := {"visited_levels": visits.duplicate(true)}
	for plv in prev_map.get("levels", []):
		if str(plv.get("source", "")) == "method": known.append(plv.duplicate(true))
		if bool(plv.get("play_only", false)): play.visited_levels.append(plv)
	var can_probe := host != null and not bool(opts.get("skip_sandbox_probe", false))
	var snap_facts: Dictionary = await BoxIO.in_background(host, func() -> Dictionary: return {"truth": _collect_snapshot_truth(snap_dir), "cfp": _compute_content_fingerprint(snap_dir, visits)})
	if stopped.call(): return stop_res
	var truth: Dictionary = snap_facts.truth; var cfp: String = snap_facts.cfp; var static_groups := []
	opts = opts.duplicate(); opts.needs_renderer_mm = bool(prev_map.get("needs_renderer_mm", false))
	if known.is_empty() and can_probe:
		var boot_p1: Dictionary = await BoxIO.in_background(host, build_pass1.bind(snap_dir, "", {}, play, []))
		if stopped.call(): return stop_res
		var mrel := str(boot_p1.main_scene).trim_prefix("res://")
		if not mrel.is_empty():
			static_groups = await BoxIO.in_background(host, func() -> Array:
				var m_scenes := {mrel: Index.scan_tscn_text(BoxIO.read_regular_text(snap_dir, mrel).get("text", ""), mrel)}; var m_scripts := {}
				for srel in truth.text: m_scripts[srel] = scan_gdscript_facts("\n".join(truth.text[srel]), srel)
				return _extract_static_code_levels(str(boot_p1.main_scene), m_scenes, m_scripts, truth.text))
			if stopped.call(): return stop_res
	var probe := {"ok": false, "levels": {}, "scene_index": {}, "ms": 0}
	if can_probe:
		var popts := opts.duplicate(); popts.has_binary_scn = has_scn
		if not static_groups.is_empty(): popts.skip_renderer_fallback = true
		var unprobed: Dictionary = await BoxIO.in_background(host, build_pass1.bind(snap_dir, "", {}, play, known))
		if stopped.call(): return stop_res
		probe = await probe_levels_sandboxed(host, snap_dir, unprobed.levels, popts)
		if stopped.call(): return stop_res
	var loads := func(res: Dictionary, lv: Dictionary) -> bool:
		var sn: Dictionary = res.levels.get(str(lv.id), {})
		return bool(sn.get("ok", false)) and not sn.get("nodes", []).is_empty()
	known = known.filter(func(lv):
		var def := RegEx.create_from_string("^func\\s+%s\\s*\\(" % str(lv.loader.method))
		return loads.call(probe, lv) or (not probe.ok and truth.text.values().any(func(lns): return Array(lns).any(func(ln): return def.search(ln) != null))))
	var raw: Dictionary = await BoxIO.in_background(host, build_pass1.bind(snap_dir, "", probe, play, known))
	if stopped.call(): return stop_res
	if known.is_empty() and can_probe and probe.ok and not static_groups.is_empty():
		var boot_names := {}
		for sn in probe.levels.values():
			for nd in sn.get("nodes", []):
				if nd is Dictionary: boot_names[Index.slugify(str(nd.get("name", "")))] = true
		for grp in static_groups:
			if not grp.any(func(clv): return boot_names.has(Index.slugify(str(clv.name)))): continue
			var popts_s := opts.duplicate(); popts_s.has_binary_scn = false
			var lp_s := await probe_levels_sandboxed(host, snap_dir, grp, popts_s); probe.ms = int(probe.get("ms", 0)) + int(lp_s.get("ms", 0))
			if stopped.call(): return stop_res
			var ok_grp: Array = grp.filter(func(clv): return loads.call(lp_s, clv) and lp_s.levels[str(clv.id)].get("nodes", []).any(func(nd): return nd is Dictionary and bool(nd.get("level_node", false))))
			if ok_grp.size() >= 2:
				known = ok_grp; probe.levels.merge(lp_s.levels, true)
				raw = await BoxIO.in_background(host, build_pass1.bind(snap_dir, "", probe, play, known))
				if stopped.call(): return stop_res
				break
		if known.is_empty() and probe.levels.values().any(func(sn): return bool(sn.get("needs_renderer_mm", false))):
			var popts_r := opts.duplicate(); popts_r.has_binary_scn = false
			var pr_r := await probe_levels_sandboxed(host, snap_dir, raw.levels, popts_r); probe.ms = int(probe.get("ms", 0)) + int(pr_r.get("ms", 0))
			if stopped.call(): return stop_res
			probe.levels.merge(pr_r.levels, true)
			raw = await BoxIO.in_background(host, build_pass1.bind(snap_dir, "", probe, play, known))
			if stopped.call(): return stop_res
	truth.valid_nodes = _valid_nodes(raw, probe.levels)

	var probe_ms := int(probe.get("ms", 0)); var pass2_ms := 0; var doc := {}; var answered := false; var rej_lvs := []; var moved := {}
	var prev_cfp := str(prev_map.get("content_fingerprint", ""))
	var same_content := (not prev_cfp.is_empty() and prev_cfp == cfp) or (prev_cfp.is_empty() and str(prev_map.get("source_fingerprint", "")) == fp)
	var prev_st := str(prev_map.get("model_status", ""))
	var pass2_res := {"ok": true, "called": false}
	var status := prev_st if (same_content and prev_st in ["refined", "fallback_after_error", "fallback_invalid_reply"]) else "not_asked"
	var ask_fn: Callable = opts.get("ask_fn", Callable()); var may_ask: Callable = opts.get("may_ask", Callable())
	if ask_fn.is_valid() and (not may_ask.is_valid() or bool(may_ask.call())):
		var shown := raw.duplicate(true); _carry_model_facts(prev_map, shown, truth, probe.ok)
		var pkt := build_model_packet(shown, truth, probe.levels); var imgs := []; var p2_t0 := Time.get_ticks_msec()
		if opts.get("level_jpg_bytes") is PackedByteArray and not opts.level_jpg_bytes.is_empty():
			imgs.append({"mime_type": "image/jpeg", "data": Marshalls.raw_to_base64(opts.level_jpg_bytes), "label": "Current 3D level overview"})
		imgs.append_array(pkt.images)
		var reply: Dictionary = await ask_fn.call(str(pkt.system), str(pkt.prompt), imgs); pass2_ms = Time.get_ticks_msec() - p2_t0
		if stopped.call(): return stop_res
		var pj := {"ok": false, "error": str(reply.error)} if reply.has("error") else parse_model_json(str(reply.get("raw", reply.get("text", ""))))
		if not pj.ok:
			status = "fallback_after_error" if reply.has("error") else "fallback_invalid_reply"
			pass2_res = {"ok": false, "called": true, "fallback": true, "error": str(pj.error)}
		else:
			doc = pj.doc; answered = true; status = "refined"; var fresh_lvs := []
			var cands := _new_code_levels(extract_candidate_code_levels(doc, str(raw.main_scene), truth.file_lines), raw) if can_probe else []
			if not cands.is_empty():
				var popts2 := opts.duplicate(); popts2.has_binary_scn = false
				var lp := await probe_levels_sandboxed(host, snap_dir, cands, popts2); probe_ms += int(lp.get("ms", 0))
				if stopped.call(): return stop_res
				for clv in cands:
					if loads.call(lp, clv): fresh_lvs.append(clv)
					else: rej_lvs.append({"name": str(clv.name), "reason": str(lp.levels.get(str(clv.id), {}).get("error", "loader_failed_in_sandbox"))})
				if not fresh_lvs.is_empty():
					var all_probes := probe.duplicate(true); all_probes.levels.merge(lp.levels, true)
					var rebuilt: Dictionary = await BoxIO.in_background(host, build_pass1.bind(snap_dir, "", all_probes, play, known + fresh_lvs))
					if stopped.call(): return stop_res
					moved = _id_translation(raw, rebuilt); doc = _translate_doc(doc, moved)
					raw = rebuilt; truth.valid_nodes = _valid_nodes(raw, all_probes.levels)

	var model_label := str(opts.get("model_label", "stand-in"))
	var save := not bool(opts.get("no_save", false))
	var merge := func(renamed: Dictionary) -> Dictionary:
		var merged := raw.duplicate(true)
		# A rename may have landed while the game or the naming model ran.
		var previous := _saved_map(project_dir)
		for id in renamed: apply_user_rename(previous, id, renamed[id])
		if not moved.is_empty(): _retarget_levels(previous, moved.levels)
		_carry_model_facts(previous, merged, truth, probe.ok)
		merged.model_used = str(previous.get("model_used", ""))
		var pass2 := pass2_res
		if answered:
			var applied := apply_model_answer(merged, doc, truth); merged.model_used = model_label
			pass2 = {"ok": true, "called": true, "model": merged.model_used, "accepted": applied.accepted, "rejected": applied.rejected + rej_lvs, "merged": applied.merged}
		merged.probe_ms = probe_ms; merged.pass2_ms = pass2_ms; merged.source_fingerprint = fp; merged.content_fingerprint = cfp; merged.model_status = status
		merged.needs_renderer_mm = probe.levels.values().any(func(sn): return bool(sn.get("needs_renderer_mm", false))) if probe.ok else bool(previous.get("needs_renderer_mm", false))
		var reconciled := reconcile(previous, merged, probe.ok)
		for id in renamed: apply_user_rename(reconciled, id, renamed[id])
		reconciled.build_ms = Time.get_ticks_msec() - t0
		var out := {"ok": true, "map": reconciled, "probe": probe, "pass2": pass2}
		if save and not stopped.call():
			var saved := save_map(project_dir, reconciled, previous)
			out.notice = saved.get("notice", saved.get("error", ""))
		return out
	var renamed_now: Callable = opts.get("renamed", func() -> Dictionary: return {})
	var renamed: Dictionary = renamed_now.call()
	var result: Dictionary = await BoxIO.in_background(host, _with_file_lock.bind(merge.bind(renamed)))
	while not stopped.call() and renamed != renamed_now.call():
		renamed = renamed_now.call()
		result = await BoxIO.in_background(host, _with_file_lock.bind(merge.bind(renamed)))
	return stop_res if stopped.call() else result

# --- Async Low-Priority Background Controller ---

func set_overlay(ov: Dictionary) -> void:
	_overlay = ov

func attach(host_node: Node, project_dir: String, overlay: Dictionary = {}, play_outputs: Dictionary = {}) -> void:
	if project_dir != _project_dir:
		cancel()
		current_map = {}; _renamed = {}
	_host = host_node; _project_dir = project_dir; _overlay = overlay; _play_outputs = play_outputs
	if current_map.is_empty():
		var saved: Dictionary = await BoxIO.in_background(host_node, _saved_map.bind(project_dir))
		if project_dir != _project_dir or _host == null: return
		if current_map.is_empty(): current_map = saved
	# Does nothing when the map already matches the files.
	request_refresh(false)

func on_step(ev: Dictionary) -> void:
	var proj := str(ev.get("project_dir", _project_dir))
	var ov: Dictionary = ev.get("overlay", _overlay) if ev.get("overlay") is Dictionary else _overlay
	if proj.is_empty(): return
	_project_dir = proj; _overlay = ov
	# The refresh already compares the workspace fingerprint and coalesces
	# pending requests. Do not scan the overlay a second time on each step.
	request_refresh(false)

func request_refresh(force: bool = false, play_outputs: Dictionary = {}) -> void:
	if not play_outputs.is_empty(): _play_outputs = play_outputs
	if _running and _pending: stats.coalesced = int(stats.coalesced) + 1
	_pending = true; _pending_force = _pending_force or force
	if not _running and not _pump_queued and _host != null: _pump_queued = true; call_deferred("_pump")

func request_names(ask_fn: Callable, may_ask: Callable, force: bool = false) -> void:
	_names_ask = ask_fn; _names_allowed = may_ask
	request_refresh(force)

func is_busy() -> bool: return _running or _pending
func cancel() -> void: _generation += 1; _pending = false; _pending_force = false; _names_ask = Callable(); _names_allowed = Callable()
func dispose() -> void:
	cancel()
	_host = null
	if not _work_root.is_empty():
		Sandbox.remove_tree(_work_root)
		if not _running: _work_root = ""

func rename_item(item_id: String, new_name: String) -> Dictionary:
	var project_dir := _project_dir
	var r := apply_user_rename(current_map, item_id, new_name)
	if not r.ok or project_dir.is_empty(): return r
	_renamed[item_id] = r.name
	map_updated.emit(current_map)
	var saved: Dictionary = await BoxIO.in_background(_host, _with_file_lock.bind(_save_rename.bind(project_dir, item_id, r.name)))
	if saved.is_empty() and project_dir == _project_dir: saved = save_map(project_dir, current_map)
	if not saved.get("ok", true): return saved
	r.notice = saved.get("notice", "")
	return r

# A refresh and a rename each read, change and write clean_map.json as one step.
static func _with_file_lock(work: Callable) -> Dictionary:
	_file_lock.lock()
	var out: Dictionary = work.call()
	_file_lock.unlock()
	return out

# Returns {} when the saved list cannot be read or does not have the item.
static func _save_rename(project_dir: String, item_id: String, new_name: String) -> Dictionary:
	var on_disk := _saved_map(project_dir)
	return save_map(project_dir, on_disk, on_disk) if apply_user_rename(on_disk, item_id, new_name).ok else {}

func _pump() -> void:
	_pump_queued = false
	if _running: return
	_running = true
	while _pending:
		_pending = false
		if _host == null or not is_instance_valid(_host) or not _host.is_inside_tree():
			_names_ask = Callable(); _names_allowed = Callable()
			break
		var force := _pending_force; _pending_force = false
		await _run_one_refresh(force)
	_running = false
	if _host == null and not _work_root.is_empty():
		Sandbox.remove_tree(_work_root)
		_work_root = ""

func _run_one_refresh(force: bool) -> void:
	if _project_dir.is_empty(): return
	var project_dir := _project_dir; var generation := _generation; var ask_fn := _names_ask; var may_ask := _names_allowed
	# A request that cannot run now is dropped: a later ordinary refresh must never send it.
	_names_ask = Callable(); _names_allowed = Callable()
	var stale := func() -> bool: return generation != _generation
	var dirs := FreeMake.layout(project_dir); var upper := str(_overlay.get("upper", ""))
	if FreeWatch.has_project_main_scene(dirs.game, upper).is_empty(): return
	var mtimes: Dictionary = await BoxIO.in_background(_host, FreeWatch.scan_workspace_mtimes.bind(dirs.game, upper))
	if stale.call(): return
	var fp := _compute_fingerprint(mtimes, _play_outputs.get("visited_levels", []))
	var up_to_date := not current_map.is_empty() and str(current_map.get("source_fingerprint", "")) == fp and (not ask_fn.is_valid() or str(current_map.get("model_status", "")) == "refined")
	if up_to_date and not force: stats.skipped = int(stats.skipped) + 1; return
	if _work_root.is_empty():
		_work_root = OS.get_temp_dir().path_join("grove-cmap-bg-%d-%d" % [OS.get_process_id(), Time.get_ticks_usec() % 1000000])
		DirAccess.make_dir_recursive_absolute(_work_root)
	_snap_slot = (_snap_slot + 1) % 2; var snap_dir := _work_root.path_join("snap_%d" % _snap_slot)
	var snapshot: Dictionary = await BoxIO.in_background(_host, FreeWatch.make_readonly_snapshot.bind(dirs.game, upper, dirs.godot_cache, snap_dir))
	if stale.call(): Sandbox.remove_tree(snap_dir); return
	if not bool(snapshot.get("ok", false)): return
	var opts := {"nice_level": MAP_NICE, "cancelled": stale, "renamed": func() -> Dictionary: return _renamed.duplicate(), "ask_fn": ask_fn, "may_ask": may_ask}
	if _host.get("host") != null and _host.host.has_method("_configured_provider"): opts.model_label = "%s:%s" % [str(_host.host._configured_provider()), str(_host.host.get("ai_model"))]
	if _host.get("last_view") is Dictionary and _host.last_view.get("jpg_bytes") is PackedByteArray: opts.level_jpg_bytes = _host.last_view.jpg_bytes
	var has_scn := mtimes.keys().any(func(k): return str(k).ends_with(".scn"))
	var res := await _map_snapshot(_host, project_dir, snap_dir, fp, has_scn, _play_outputs.get("visited_levels", []), opts, current_map)
	if stale.call() or not bool(res.get("ok", false)): return
	# Releasing thousands of nested arrays can cost more than drawing
	# the new list. Drop our references away from the UI thread.
	var retired := [current_map, res.probe]
	res.erase("probe")
	current_map = res.map
	stats.runs = int(stats.runs) + 1; stats.last_ms = int(current_map.get("build_ms", 0))
	stats.last_probe_ms = int(current_map.get("probe_ms", 0)); stats.last_pass1_ms = int(current_map.get("pass1_ms", 0)); stats.last_pass2_ms = int(current_map.get("pass2_ms", 0))
	map_updated.emit(current_map)
	if not str(res.get("notice", "")).is_empty(): save_notice.emit(res.notice)
	await BoxIO.in_background(_host, func(): retired.clear())
