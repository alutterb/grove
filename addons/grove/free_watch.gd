@tool
extends RefCounted
## Live Watch mode controller for whole-game free-making builds.
## Watches finished steps via file diffs + read-only tool inspection (adding
## nothing to prompts or model traffic), snapshots a read-only copy of the
## workspace, and shows short smooth camera flights through the board's shared
## LiveView process (live_view.gd).
## Holds up a build step only for its file scan, starts its view loads at low priority (nice 19), draws
## nothing when hidden or unchanged, and keeps the last good view quietly if
## a step leaves the game broken.

signal state_changed

const BoxIO = preload("res://addons/grove/box_io.gd")
const Sandbox = preload("res://addons/grove/sandbox.gd")
const Index = preload("res://addons/grove/free_index.gd")
const FreeMake = preload("res://addons/grove/free_make.gd")

const WATCH_W := 832
const WATCH_H := 468
const FLIGHT_FRAMES := 14
const ORBIT_FLIGHT_FRAMES := 6
const PLAYBACK_FPS := 24.0
const RENDER_TIMEOUT_MS := 20000
const COLD_CACHE_TIMEOUT_MS := 35000
const WATCH_NICE := 19
const MAX_TEXT_READ_BYTES := 524288
const MAX_TEXT_PREVIEW_BYTES := 12288
const MAX_TEXT_PREVIEW_LINES := 48
const MAX_AUDIO_BYTES := 16 * 1024 * 1024

const IMAGE_EXTS := ["png", "jpg", "jpeg", "webp"]
const MODEL_EXTS := ["tscn", "scn", "glb", "gltf", "obj"]
const AUDIO_EXTS := ["ogg", "wav", "mp3"]
const TEXT_EXTS := ["gd", "gdshader", "txt", "md", "json", "cfg", "py", "toml", "yaml", "yml", "csv"]
const LOOKING := "Looking at"
const NOISE_EXTS := ["uid", "import", "log", "zip", "tar", "gz", "bz2", "xz", "bin", "dat", "ttf", "otf", "woff", "woff2", "pyc"]
const NOISE_NAMES := ["fetch.log", "import.log", "out", "log", "plog", "head", "tree", "site", "poly", "hdris", "index", "test", "ilog", "import1.log"]

var enabled := true
var following := true
var panel_visible := true

var active_mode := "empty" # "empty" | "3d" | "image" | "audio" | "text"
var current_texture: Texture2D
var current_highlight_rect := [] # [x, y, w, h] in current_texture pixel coords
var current_label := ""
var quiet_notice := ""

var preview_text := ""
var preview_file := ""
var preview_images := [] # Array[Dictionary] {rel, root, label}
var preview_audio_files := [] # Array[Dictionary] {rel, root, name}

var last_good_view := {} # {step, texture, items, camera, label, highlight_id, target_items, target_scenes, target_script, scene, model_file, snapshot_dir}
var last_view_result := {} # Compatible with FreeBoard.last_view for click picking / Send view
var latest_focus := {}
var view_yaw := 24.0
var view_pitch := 18.0
var view_dist := 0.0

var stats := {
	"steps_seen": 0,
	"renders_started": 0,
	"renders_ok": 0,
	"renders_broken": 0,
	"renders_skipped": 0,
	"coalesced": 0,
	"frames_drawn": 0,
	"last_render_ms": 0
}

var _host: Node
var _project_dir := ""
var _overlay := {}
var _baseline_mtimes := {}
var _scene_index := {}
var _scan_id := 0 # Only the newest background scan may publish its result.
var _last_runtime_items := []

var _work_root := ""
var _home_dir := ""
var _active_snap_dir := ""
var _files_rev := 0
var _snap_rev := -1
var _live_view = null
var _owns_live_view := false
var _active_job := {}

var _render_running := false
var _render_cancel := false
var _pending_job := {}
var _pump_queued := false
var _focus_seq := 0
var _last_step_broken := false
var _fallback_gl_compat := false

var _flight_textures := []
var _flight_frames_meta := []
var _flight_idx := 0
var _flight_accum := 0.0
var _flight_playing := false

# --- Pure static helpers (diffing, indexing, classification, snapshots, media) ---

static func _is_noise_file(rel: String) -> bool:
	var low := rel.to_lower()
	var fn := low.get_file()
	if fn in NOISE_NAMES: return true
	var ext := low.get_extension()
	if ext in NOISE_EXTS: return true
	if low.begins_with(".godot/") or low.begins_with(".grove_logs/") or low.begins_with(".grove_ref/"):
		return true
	return false

# Fast regular-file fingerprint scan (mtime + size) for step-to-step diffing.
# Skips symlinks, .godot/, .grove_logs/, .grove_ref/, __pycache__/, and nested
# subfolders under hidden working dirs (e.g. .build/makehuman-master/) so scanning
# stays under ~2 ms even when thousands of unpacked archive files sit in .build/.
static func scan_workspace_mtimes(base_dir: String, upper_dir: String = "", changes: Dictionary = {}) -> Dictionary:
	var out := {}
	if not base_dir.is_empty() and DirAccess.dir_exists_absolute(base_dir):
		_walk_mtimes(base_dir.simplify_path(), "", base_dir.simplify_path(), out, 0)
	if not upper_dir.is_empty() and DirAccess.dir_exists_absolute(upper_dir):
		var scan := Sandbox.overlay_changes(base_dir, upper_dir) if changes.is_empty() else changes
		for rel in scan.get("deleted", []):
			out.erase(rel)
		_walk_mtimes(upper_dir.simplify_path(), "", upper_dir.simplify_path(), out, 0)
	return out

static func _walk_mtimes(root_abs: String, rel_prefix: String, base_root: String, out: Dictionary, hidden_depth: int) -> void:
	var cur := root_abs if rel_prefix.is_empty() else root_abs.path_join(rel_prefix)
	if BoxIO.is_symlink(cur): return
	var d := DirAccess.open(cur)
	if d == null: return
	d.include_hidden = true
	for sub in d.get_directories():
		if sub in [".", ".."] or d.is_link(sub) or not BoxIO.is_safe_name_segment(sub): continue
		if rel_prefix.is_empty() and sub in Sandbox.IGNORED_TOP: continue
		if sub == "__pycache__": continue
		var is_hid := sub.begins_with(".")
		if hidden_depth >= 1: continue
		var next_rel := sub if rel_prefix.is_empty() else (rel_prefix + "/" + sub)
		_walk_mtimes(root_abs, next_rel, base_root, out, (hidden_depth + 1) if is_hid else 0)
	for fn in d.get_files():
		if d.is_link(fn) or not BoxIO.is_safe_name_segment(fn): continue
		var next_rel := fn if rel_prefix.is_empty() else (rel_prefix + "/" + fn)
		if _is_noise_file(next_rel): continue
		var abs_p := cur.path_join(fn)
		if not BoxIO.is_regular_non_symlink(abs_p): continue
		var mtime := FileAccess.get_modified_time(abs_p)
		var sz := -1
		var fa := FileAccess.open(abs_p, FileAccess.READ)
		if fa != null:
			sz = fa.get_length()
			fa.close()
		out[next_rel] = {"root": base_root, "rel": next_rel, "mtime": mtime, "size": sz}

static func diff_mtimes(before: Dictionary, after: Dictionary) -> Dictionary:
	var added := []
	var modified := []
	var deleted := []
	for rel in after:
		if not before.has(rel):
			added.append(str(rel))
		else:
			var b: Dictionary = before[rel]
			var a: Dictionary = after[rel]
			if int(b.get("mtime", -1)) != int(a.get("mtime", -1)) or int(b.get("size", -1)) != int(a.get("size", -1)) or str(b.get("root", "")) != str(a.get("root", "")):
				modified.append(str(rel))
	for rel in before:
		if not after.has(rel):
			deleted.append(str(rel))
	added.sort()
	modified.sort()
	deleted.sort()
	return {"added": added, "modified": modified, "deleted": deleted}

static func _viewed_images(tool_calls: Array) -> Array:
	var images := []
	for tc in tool_calls:
		if not tc is Dictionary or tc.get("name") != "view_images" or not tc.get("arguments") is Dictionary: continue
		var paths = tc.get("arguments", {}).get("paths", [])
		if paths is String: paths = [paths]
		if paths is Array:
			for path in paths:
				var clean := _clean_rel(str(path))
				if not clean.is_empty() and clean not in images:
					images.append(clean)
	return images

static func _looked_item(tool_calls: Array, live_items: Array, main_rel: String) -> Dictionary:
	var file_re := RegEx.create_from_string("[^\\s'\"`=;|&<>(),]+\\.(\\w+)")
	var gap_re := RegEx.create_from_string("[^\\p{L}\\p{N}_]+")
	var files := []
	var words := " "
	for tc in tool_calls:
		if not tc is Dictionary or tc.get("name") != "run" or not tc.get("arguments") is Dictionary: return {}
		var argv = tc.arguments.get("argv")
		if not argv is Array: return {}
		var text := " ".join(argv.map(func(x): return str(x)))
		for m in file_re.search_all(text):
			var ext := m.get_string(1).to_lower()
			if ext in TEXT_EXTS or ext in IMAGE_EXTS or ext in AUDIO_EXTS: return {}
			if ext in MODEL_EXTS:
				var rel := _clean_rel(m.get_string())
				if rel != main_rel: files.append("res://" + rel)
				text = text.replace(m.get_string(), " ")
		words += gap_re.sub(text, " ", true) + " "
	var found := {}
	for item in live_items:
		if not item is Dictionary or item.get("path", "") in ["", "."] or not item.get("has_bounds", false): continue
		var named := [item.id, item.name].any(func(n):
			var plain := gap_re.sub(str(n), " ", true).strip_edges()
			return plain.length() >= 3 and not str(n).begins_with("@") and (" " + plain + " ") in words)
		if not named and item.scene not in files: continue
		if not found.is_empty(): return {}
		found = item
	if found.is_empty() or found.get("backdrop", false) or files.any(func(f): return f != found.scene): return {}
	return found

static func _clean_rel(raw: String) -> String:
	var s := raw.strip_edges().trim_prefix("/work/").trim_prefix("res://").trim_prefix("./")
	if s.begins_with("/") or ".." in s or "\\" in s: return ""
	return s

static func has_project_main_scene(base_dir: String, upper_dir: String) -> String:
	var proj_txt := ""
	for root_d in [upper_dir, base_dir]:
		if root_d.is_empty(): continue
		var r := BoxIO.read_regular_text(root_d, "project.godot", 262144)
		if r.ok:
			proj_txt = str(r.text)
			break
	if proj_txt.is_empty(): return ""
	var m := RegEx.create_from_string("run/main_scene\\s*=\\s*\"([^\"]+)\"").search(proj_txt)
	if m == null: return ""
	var main_sc := m.get_string(1).strip_edges()
	var main_rel := main_sc.trim_prefix("res://")
	if main_rel.is_empty(): return ""
	for root_d in [upper_dir, base_dir]:
		if not root_d.is_empty() and BoxIO.is_regular_non_symlink(root_d.path_join(main_rel)):
			return main_sc
	return ""

static func _read_file_text_from_map(file_map: Dictionary, rel: String, max_bytes: int = MAX_TEXT_READ_BYTES) -> String:
	var rec = file_map.get(rel)
	if not rec is Dictionary: return ""
	var r := BoxIO.read_regular_text(str(rec.root), str(rec.rel), max_bytes)
	return str(r.text) if r.ok else ""

static func is_spatial_script(file_map: Dictionary, rel: String) -> bool:
	var low := rel.to_lower()
	if low.ends_with(".gdshader"): return true
	if not low.ends_with(".gd"): return false
	var txt := _read_file_text_from_map(file_map, rel, MAX_TEXT_READ_BYTES)
	if txt.is_empty(): return false
	for kw in [
		"Node3D", "extends CharacterBody3D", "extends StaticBody3D", "extends RigidBody3D",
		"extends Area3D", "extends MeshInstance3D", "extends Camera3D", "extends Light3D",
		"MeshInstance3D", "StandardMaterial3D", "ShaderMaterial", "PlaneMesh", "BoxMesh",
		"SphereMesh", "CylinderMesh", "CapsuleMesh", "ArrayMesh", "SurfaceTool", "GridMap",
		"CSGBox3D", "CSGSphere3D", "DirectionalLight3D", "OmniLight3D", "SpotLight3D",
		"WorldEnvironment", "Skeleton3D", "PanoramaSkyMaterial"
	]:
		if kw in txt:
			return true
	# Subclass of a 3D world/actor script (e.g. extends 'res://items/world/world.gd')
	var ext_m := RegEx.create_from_string("extends\\s+[\"']res://([^\"']+)[\"']").search(txt)
	if ext_m != null:
		var base_rel := ext_m.get_string(1).strip_edges()
		if base_rel != rel and file_map.has(base_rel):
			return is_spatial_script(file_map, base_rel)
	return false

static func is_audio_script(file_map: Dictionary, rel: String) -> bool:
	var low := rel.to_lower()
	if "sound" in low or "audio" in low or "music" in low or "sfx" in low or "score.py" in low:
		var folder := rel.get_base_dir()
		for k in file_map:
			var ks := str(k)
			if ks.get_base_dir() == folder and ks.get_extension().to_lower() in AUDIO_EXTS:
				return true
	var txt := _read_file_text_from_map(file_map, rel, MAX_TEXT_READ_BYTES)
	return ("AudioStreamPlayer" in txt or "AudioServer" in txt) and not is_spatial_script(file_map, rel)

static func _is_unfocusable_kind(it: Dictionary) -> bool:
	var kind_s := str(it.get("kind", ""))
	return kind_s.ends_with("Light3D") or kind_s in ["Camera3D", "WorldEnvironment", "GPUParticles3D"]

static func map_file_to_item(idx: Dictionary, rel: String) -> Dictionary:
	var clean := _clean_rel(rel)
	if clean.is_empty(): return {}
	var items: Dictionary = idx.get("items", {})
	var res_p := "res://" + clean
	var best := {}
	var best_score := -1
	for id in items:
		var it = items[id]
		if not it is Dictionary: continue
		if _is_unfocusable_kind(it): continue
		var score := -1
		var sc := str(it.get("scene", "")).trim_prefix("res://")
		var pl := str(it.get("place", "")).trim_prefix("res://")
		var cr := str(it.get("creator", "")).trim_prefix("res://").get_slice(":", 0)
		var it_files: Array = it.get("files", [])
		if sc == clean and pl != clean: score = 100
		elif pl == clean: score = 60 # A part inside this scene, not the item the scene makes.
		elif cr == clean: score = 95
		elif clean in it_files: score = 90
		else:
			var folder := clean.get_base_dir()
			if not folder.is_empty() and folder.begins_with("items/"):
				var item_folder := "items/" + str(id)
				if clean.begins_with(item_folder + "/"):
					score = 85
				elif not sc.is_empty() and sc.get_base_dir() == folder:
					score = 75
		if score >= 0:
			if _world_pos(it, idx) != null: score += 10
			if not bool(it.get("auto_id", false)): score += 5
			if res_p == str(idx.get("main_scene", "")): score -= 20
			if score > best_score:
				best_score = score
				best = it
			elif score == best_score and cr == clean:
				best = {}
	return best

static func _humanize_slug(raw: String) -> String:
	var s := raw.replace("_", " ").replace("-", " ").strip_edges()
	var parts := s.split(" ", false)
	var out := PackedStringArray()
	for p in parts:
		var ps := str(p)
		if ps.is_empty(): continue
		if ps == "/" or ps == "•":
			out.append(ps)
		elif ps == ps.to_upper() and ps.length() >= 3 and ps.is_valid_identifier():
			out.append(ps[0].to_upper() + ps.substr(1).to_lower())
		else:
			out.append(ps[0].to_upper() + ps.substr(1))
	return " ".join(out)

static func _pretty_name(rel: String, item: Dictionary = {}, idx: Dictionary = {}) -> String:
	if not item.is_empty() and not _is_unfocusable_kind(item):
		var nm := str(item.get("name", item.get("id", ""))).strip_edges()
		if not nm.is_empty() and not nm.ends_with(".gd") and not nm.ends_with(".tscn"):
			return nm
	var main_rel := str(idx.get("main_scene", "")).trim_prefix("res://")
	var proj_title := str(idx.get("title", "")).strip_edges()
	if not proj_title.is_empty() and proj_title.to_lower() != "untitled":
		if rel == main_rel or rel == "project.godot":
			return proj_title
	var stem := rel.get_file().get_basename()
	if not stem.is_empty():
		return _humanize_slug(stem)
	return rel.get_file()

static func _non_hidden(paths: Array) -> Array:
	var out := []
	for p in paths:
		var s := str(p)
		if not s.begins_with("."):
			out.append(s)
	return out

static func _filter_exts(paths: Array, exts: Array) -> Array:
	var out := []
	for p in paths:
		var s := str(p)
		if s.get_extension().to_lower() in exts:
			out.append(s)
	return out

static func _prefer_primary_file(paths: Array, main_rel: String) -> String:
	# Prefer non-main spatial scenes/scripts so editing a specific item or area focuses it.
	for p in paths:
		var s := str(p)
		if s != main_rel and s.get_extension().to_lower() in ["tscn", "scn", "glb", "gltf", "obj"]:
			return s
	for p in paths:
		var s := str(p)
		if s != main_rel and s.get_extension().to_lower() in ["gd", "gdshader"]:
			return s
	return str(paths[0]) if not paths.is_empty() else ""

static func _ran_godot_import(tool_calls: Array) -> bool:
	for tc in tool_calls:
		if not tc is Dictionary or str(tc.get("name", "")) != "run": continue
		var argv = tc.get("arguments", {}).get("argv", []) if tc.get("arguments") is Dictionary else []
		if argv is Array:
			var joined := " ".join(argv.map(func(x): return str(x)))
			if "godot" in joined and "--import" in joined:
				return true
	return false

# Tracked items in the main scene that are new, moved, or use other files than before.
static func changed_main_items(before: Dictionary, after: Dictionary) -> Array:
	var main_scene := str(after.get("main_scene", ""))
	if main_scene.trim_prefix("res://") not in before.get("scenes", []): return []
	var old_items: Dictionary = before.get("items", {})
	var out := []
	for id in after.items:
		var it: Dictionary = after.items[id]
		if str(it.place) != main_scene or _is_unfocusable_kind(it): continue
		var old: Dictionary = old_items.get(id, {})
		if old.is_empty() or old.place != it.place or old.pos != it.pos or old.files != it.files:
			out.append(str(id))
	return out

# Positions inside other scenes are local to them, so only main-scene ones are world positions.
static func _world_pos(item: Dictionary, idx: Dictionary) -> Variant:
	return item.get("pos") if str(item.get("place", "")) == str(idx.get("main_scene", "")) else null

# Scene files that show an item: its own, then the one it is placed in.
static func _target_scenes(idx: Dictionary, item_id: String) -> Array:
	var item: Dictionary = idx.get("items", {}).get(item_id, {})
	return [str(item.get("scene", "")), str(item.get("place", ""))].filter(func(s): return not s.is_empty())

static func _focus_target(focus_rel: String, main_rel: String, idx: Dictionary, changed_items: Array) -> Dictionary:
	var whole_world := focus_rel == main_rel or focus_rel == "project.godot"
	var item := {} if whole_world else map_file_to_item(idx, focus_rel)
	var target_items := []
	if item.is_empty() and not changed_items.is_empty():
		item = idx.items[changed_items[0]]
		target_items = Index.view_targets(idx, changed_items)
	return {
		"target_id": str(item.get("id", "")),
		"target_items": target_items,
		"target_script": ("res://" + focus_rel) if not whole_world and target_items.is_empty() and focus_rel.ends_with(".gd") else "",
		"target_pos": _world_pos(item, idx),
		"name": _pretty_name(focus_rel, item, idx)
	}

static func _text_tag(rel: String) -> String:
	var low := rel.to_snake_case()
	if RegEx.create_from_string("(^|[^a-z])(story|stories|dialog(ue)?s?|lore)([^a-z]|$)").search(low) != null: return "Story"
	if RegEx.create_from_string("(^|[^a-z])(combat|rules?|quests?|stats?)([^a-z]|$)").search(low) != null: return "Rules"
	return "Code"

# Decide what Watch mode should show after a finished step.
static func classify_step(project_dir: String, upper_dir: String, diff: Dictionary, tool_calls: Array, idx: Dictionary, file_map: Dictionary, has_good_world: bool, retry_world_after_import: bool = false, changed_items: Array = [], live_items: Array = []) -> Dictionary:
	var dirs := FreeMake.layout(project_dir)
	var main_scene := has_project_main_scene(dirs.game, upper_dir)
	var main_rel := main_scene.trim_prefix("res://")
	var can_load_world := not main_scene.is_empty()

	var added: Array = diff.get("added", [])
	var modified: Array = diff.get("modified", [])
	var deleted: Array = diff.get("deleted", [])
	var changed_all := []
	changed_all.append_array(added)
	changed_all.append_array(modified)
	var changed_vis := _non_hidden(changed_all)
	var viewed_imgs := _viewed_images(tool_calls) if not has_good_world else []

	var verb := "Added" if (not added.is_empty() and modified.is_empty()) else "Editing"

	# 1) Prioritize changed game files first.
	if not changed_vis.is_empty():
		var audio_ch := _filter_exts(changed_vis, AUDIO_EXTS)
		var model_ch := _filter_exts(changed_vis, MODEL_EXTS)
		var img_ch := _filter_exts(changed_vis, IMAGE_EXTS)
		var spatial_ch := []
		var text_ch := []
		for p in changed_vis:
			var s := str(p)
			var ext := s.get_extension().to_lower()
			if ext in MODEL_EXTS or s == "project.godot":
				spatial_ch.append(s)
			elif ext in ["gd", "gdshader"]:
				if is_spatial_script(file_map, s) or not map_file_to_item(idx, s).is_empty():
					spatial_ch.append(s)
				elif is_audio_script(file_map, s):
					if has_good_world: audio_ch.append(s)
				else:
					text_ch.append(s)
			elif ext in TEXT_EXTS:
				if not map_file_to_item(idx, s).is_empty() and s != "grove.relations.json":
					spatial_ch.append(s)
				else:
					text_ch.append(s)
			elif ext in IMAGE_EXTS:
				# Textures inside a 3D item/world folder trigger 3D refresh once world loads.
				# UI/portrait images only change the caption then; pre-boot images show as pictures.
				var is_ui_img := ("interface/" in s.to_lower() or "ui/" in s.to_lower() or "portrait" in s.to_lower())
				if can_load_world and has_good_world and not is_ui_img and viewed_imgs.is_empty():
					spatial_ch.append(s)

		# A builder may only call other helpers, with no 3D types in this file.
		var builders := text_ch.filter(func(p): return can_load_world and p.ends_with(".gd") and _text_tag(p) == "Code")

		# Sound / music generated or updated
		if not audio_ch.is_empty() and spatial_ch.is_empty() and builders.is_empty():
			return {
				"kind": "audio", "action": verb,
				"label": "Sound · %s%s" % [str(audio_ch[0]).get_file(), (" (+%d)" % (audio_ch.size() - 1)) if audio_ch.size() > 1 else ""],
				"files": audio_ch
			}

		# Before the game loads for the first time: show single models and pictures.
		if not can_load_world:
			if not model_ch.is_empty():
				var mf := str(model_ch[0])
				var is_scn := mf.ends_with(".tscn") or mf.ends_with(".scn")
				return {
					"kind": "model", "action": verb,
					"label": "Model · %s" % mf.get_file(),
					"scene": ("res://" + mf) if is_scn else "",
					"model_file": "" if is_scn else ("res://" + mf),
					"target_id": mf.get_file().get_basename(),
					"files": [mf]
				}
			if not img_ch.is_empty():
				return {
					"kind": "image", "action": verb,
					"label": "Picture · %s%s" % [str(img_ch[0]).get_file(), (" (+%d)" % (img_ch.size() - 1)) if img_ch.size() > 1 else ""],
					"files": img_ch
				}

		# 3D world work when main_scene exists
		if can_load_world and not spatial_ch.is_empty():
			var focus_rel := _prefer_primary_file(spatial_ch, main_rel)
			var focus := _focus_target(focus_rel, main_rel, idx, changed_items)
			return {
				"kind": "world", "action": verb,
				"label": "%s · %s" % [verb, focus.name],
				"target_id": focus.target_id,
				"target_items": focus.target_items,
				"target_script": focus.target_script,
				"target_pos": focus.target_pos,
				"scene": main_scene,
				"files": spatial_ch
			}

		# Pictures changed (e.g. UI portraits / logos)
		if not img_ch.is_empty() and text_ch.is_empty():
			return {
				"kind": "image", "action": verb,
				"label": "Picture · %s%s" % [str(img_ch[0]).get_file(), (" (+%d)" % (img_ch.size() - 1)) if img_ch.size() > 1 else ""],
				"files": img_ch
			}

		# Non-spatial text / code / story / rules
		if not text_ch.is_empty():
			if not builders.is_empty():
				return {"kind": "world", "action": verb, "scene": main_scene, "target_script": "res://" + builders[0],
					"label": "Code · " + _pretty_name(builders[0], {}, idx), "files": text_ch}
			var tf := str(text_ch[0])
			var tag := _text_tag(tf)
			var tname := _pretty_name(tf, {}, idx)
			var lbl := tag if tname.to_lower() == tag.to_lower() else ("%s · %s" % [tag, tname])
			return {
				"kind": "text", "action": verb,
				"label": lbl,
				"files": text_ch
			}

	# 2) Pre-boot / preview pictures created in hidden .build/ or explicitly viewed via view_images
	if not viewed_imgs.is_empty():
		return {
			"kind": "image", "action": "Viewing",
			"label": "Viewing · %s%s" % [str(viewed_imgs[0]).get_file(), (" (+%d)" % (viewed_imgs.size() - 1)) if viewed_imgs.size() > 1 else ""],
			"files": viewed_imgs
		}
	var hidden_imgs := _filter_exts(changed_all, IMAGE_EXTS)
	if not hidden_imgs.is_empty() and not has_good_world:
		return {
			"kind": "image", "action": "Preview",
			"label": "Picture · %s" % str(hidden_imgs[0]).get_file(),
			"files": hidden_imgs
		}

	# 3) Deleted visible game files trigger a world refresh if world already loaded
	var del_vis := _non_hidden(deleted)
	if can_load_world and has_good_world and not del_vis.is_empty():
		return {
			"kind": "world", "action": "Removed",
			"label": "Removed · %s" % str(del_vis[0]).get_file(),
			"target_id": "",
			"target_script": "",
			"target_pos": null,
			"scene": main_scene,
			"files": del_vis
		}

	# 3b) After godot --import succeeds when world hasn't loaded cleanly yet, retry loading the world.
	if can_load_world and (not has_good_world or retry_world_after_import) and _ran_godot_import(tool_calls):
		return {
			"kind": "world", "action": "Loaded",
			"label": "Imported · %s" % str(idx.get("title", main_rel.get_file())),
			"target_id": "",
			"target_script": "",
			"target_pos": null,
			"scene": main_scene,
			"files": [main_rel]
		}

	# 4) A step that only read about one placed item.
	if can_load_world and has_good_world and changed_all.is_empty() and deleted.is_empty():
		var looked := _looked_item(tool_calls, live_items, main_rel)
		if not looked.is_empty():
			var shown := str(looked.name) if not str(looked.name).begins_with("@") else _pretty_name(looked.scene)
			return {"kind": "world", "action": LOOKING, "scene": main_scene, "target_items": [looked.path],
				"label": "%s %s" % [LOOKING, shown], "files": []}

	return {"kind": "none"}

static func has_render_error(output: String) -> bool:
	if output.is_empty(): return false
	for pat in [
		"SCRIPT ERROR", "Parse Error", "GROVE_VIEW_ERROR",
		"Failed to load script", "Could not preload", "Cannot load resource",
		"Error parsing", "Parser Error"
	]:
		if pat in output:
			return true
	return false

# Pure-buffer audio decoding without ResourceLoader.load.
static func decode_audio_bytes(bytes: PackedByteArray, ext: String) -> Dictionary:
	if bytes.is_empty():
		return {"ok": false, "error": "Empty audio file."}
	if bytes.size() > MAX_AUDIO_BYTES:
		return {"ok": false, "error": "Audio file exceeds size limit."}
	var low := ext.to_lower()
	if low == "ogg":
		if bytes.size() < 4 or bytes.slice(0, 4).get_string_from_ascii() != "OggS":
			return {"ok": false, "error": "Invalid Ogg header."}
		var st := AudioStreamOggVorbis.load_from_buffer(bytes)
		if st == null:
			return {"ok": false, "error": "Could not decode Ogg audio."}
		return {"ok": true, "stream": st, "length": st.get_length()}
	if low == "wav":
		if bytes.size() < 12 or bytes.slice(0, 4).get_string_from_ascii() != "RIFF" or bytes.slice(8, 12).get_string_from_ascii() != "WAVE":
			return {"ok": false, "error": "Invalid WAV header."}
		var st := AudioStreamWAV.load_from_buffer(bytes)
		if st == null:
			return {"ok": false, "error": "Could not decode WAV audio."}
		return {"ok": true, "stream": st, "length": st.get_length()}
	if low == "mp3":
		var ok_hdr := (bytes.size() >= 3 and bytes.slice(0, 3).get_string_from_ascii() == "ID3") or (bytes.size() >= 2 and bytes[0] == 0xFF and (bytes[1] & 0xE0) == 0xE0)
		if not ok_hdr:
			return {"ok": false, "error": "Invalid MP3 header."}
		var st := AudioStreamMP3.new()
		st.data = bytes
		return {"ok": true, "stream": st, "length": st.get_length()}
	return {"ok": false, "error": "Unsupported audio format: " + ext}

static func remove_snapshot(dir: String) -> void:
	if BoxIO.safe_host_path(dir):
		BoxIO.exec_capture("/usr/bin/rm", ["-rf", "--", dir])

# Snapshot effective workspace (base_dir + overlay upper_dir + .godot cache)
# into a private read-only directory using hardlinks (copy fallback), strictly
# skipping symlinks, special files, overlay whiteouts, .grove_logs, .grove_ref,
# and heavy hidden scratch folders. Runs in ~20-230 ms without touching overlay_work.
static func make_readonly_snapshot(base_dir: String, upper_dir: String, godot_cache_dir: String, snap_dir: String) -> Dictionary:
	for path in [base_dir, upper_dir, godot_cache_dir, snap_dir]:
		if not path.is_empty() and not BoxIO.safe_host_path(path):
			return {"ok": false, "error": Sandbox.Paths.REFUSAL + path}
	remove_snapshot(snap_dir)
	if DirAccess.make_dir_recursive_absolute(snap_dir) != OK:
		return {"ok": false, "error": "Could not create watch snapshot folder."}
	var py := """
import os, shutil, stat, sys
base_dir, upper_dir, gcache_dir, dst_dir = sys.argv[1], sys.argv[2], sys.argv[3], sys.argv[4]
skip_top = {'.grove_logs', '.grove_ref', '.build', '.tools', '.pylibs', '.venv', '.cache', '__pycache__'}

def is_opaque(path):
    try:
        for attr in os.listxattr(path):
            if attr in ('user.overlay.opaque', 'trusted.overlay.opaque'):
                if os.getxattr(path, attr) == b'y':
                    return True
    except OSError:
        pass
    return False

def copy_nofollow(src, dst):
    os.makedirs(os.path.dirname(dst), exist_ok=True)
    if os.path.lexists(dst):
        os.unlink(dst)
    flags = os.O_RDONLY | getattr(os, 'O_NOFOLLOW', 0)
    try:
        fd = os.open(src, flags)
    except OSError:
        return False
    try:
        st = os.fstat(fd)
        if not stat.S_ISREG(st.st_mode):
            os.close(fd)
            return False
        rf = os.fdopen(fd, 'rb')
        fd = -1
        with rf, open(dst, 'wb') as wf:
            shutil.copyfileobj(rf, wf, 1048576)
        return True
    except OSError:
        if fd >= 0:
            try: os.close(fd)
            except OSError: pass
        return False

def link_or_copy(src, dst, rel_p=''):
    os.makedirs(os.path.dirname(dst), exist_ok=True)
    if os.path.lexists(dst):
        os.unlink(dst)
    try:
        st = os.lstat(src)
    except OSError:
        return False
    if not stat.S_ISREG(st.st_mode):
        return False
    # Copy text/scene/script/small non-cache files (<= 64 KiB) to a fresh inode via O_NOFOLLOW
    # so an in-place rewrite during the next build step never mutates a running flight.
    ext = os.path.splitext(rel_p or src)[1].lower()
    is_cache = (rel_p or '').startswith('.godot/')
    if not is_cache and (st.st_size <= 65536 or ext in ('.gd', '.tscn', '.gdshader', '.godot', '.json', '.cfg', '.txt', '.md', '.py', '.tres')):
        return copy_nofollow(src, dst)
    try:
        os.link(src, dst, follow_symlinks=False)
        return True
    except (OSError, NotImplementedError):
        return copy_nofollow(src, dst)

deleted_files = set()
opaque_dirs = set()
upper_map = {}

if upper_dir and os.path.isdir(upper_dir) and not os.path.islink(upper_dir):
    for r, ds, fs in os.walk(upper_dir):
        rel_r = os.path.relpath(r, upper_dir)
        if rel_r == '.':
            ds[:] = [d for d in ds if d not in skip_top and not os.path.islink(os.path.join(r, d))]
        else:
            ds[:] = [d for d in ds if d != '__pycache__' and not os.path.islink(os.path.join(r, d))]
            if is_opaque(r):
                opaque_dirs.add(rel_r.replace(os.sep, '/'))
        for name in ds + fs:
            sp = os.path.join(r, name)
            rel = name if rel_r == '.' else os.path.join(rel_r, name)
            rel_p = rel.replace(os.sep, '/')
            try:
                st = os.lstat(sp)
            except OSError:
                continue
            if stat.S_ISLNK(st.st_mode):
                continue
            if stat.S_ISCHR(st.st_mode) and st.st_rdev == 0:
                deleted_files.add(rel_p)
            elif stat.S_ISREG(st.st_mode):
                upper_map[rel_p] = sp

def under_deleted_or_opaque(rel_p):
    if rel_p in deleted_files:
        return True
    parts = rel_p.split('/')
    for i in range(1, len(parts)):
        pref = '/'.join(parts[:i])
        if pref in deleted_files or pref in opaque_dirs:
            return True
    return False

count = 0
if base_dir and os.path.isdir(base_dir) and not os.path.islink(base_dir):
    for r, ds, fs in os.walk(base_dir):
        rel_r = os.path.relpath(r, base_dir)
        if rel_r == '.':
            ds[:] = [d for d in ds if d not in skip_top and not os.path.islink(os.path.join(r, d))]
        else:
            ds[:] = [d for d in ds if d != '__pycache__' and not os.path.islink(os.path.join(r, d))]
        for fn in fs:
            sp = os.path.join(r, fn)
            rel = fn if rel_r == '.' else os.path.join(rel_r, fn)
            rel_p = rel.replace(os.sep, '/')
            if rel_p in upper_map or under_deleted_or_opaque(rel_p):
                continue
            try:
                st = os.lstat(sp)
            except OSError:
                continue
            if not stat.S_ISREG(st.st_mode):
                continue
            if link_or_copy(sp, os.path.join(dst_dir, rel), rel_p):
                count += 1

for rel_p, sp in upper_map.items():
    if link_or_copy(sp, os.path.join(dst_dir, rel_p), rel_p):
        count += 1

# If snapshot lacks .godot/imported cache, pull read-only host godot_cache if available.
snap_godot = os.path.join(dst_dir, '.godot')
if (not os.path.isdir(snap_godot) or not os.listdir(snap_godot)) and gcache_dir and os.path.isdir(gcache_dir) and not os.path.islink(gcache_dir):
    for r, ds, fs in os.walk(gcache_dir):
        rel_r = os.path.relpath(r, gcache_dir)
        ds[:] = [d for d in ds if not os.path.islink(os.path.join(r, d))]
        for fn in fs:
            sp = os.path.join(r, fn)
            try:
                st = os.lstat(sp)
            except OSError:
                continue
            if not stat.S_ISREG(st.st_mode): continue
            rel = fn if rel_r == '.' else os.path.join(rel_r, fn)
            if link_or_copy(sp, os.path.join(snap_godot, rel), '.godot/' + rel):
                count += 1

proj_p = os.path.join(dst_dir, 'project.godot')
if not os.path.exists(proj_p):
    with open(proj_p, 'w', encoding='utf-8') as f:
        f.write('config_version=5\\n[application]\\nconfig/name="Watch Preview"\\n[rendering]\\nrenderer/rendering_method="gl_compatibility"\\n')
print(count)
"""
	var r := BoxIO.exec_capture(Sandbox.PYTHON, PackedStringArray(["-c", py, base_dir, upper_dir, godot_cache_dir, snap_dir]), 65536)
	if not r.ok:
		return {"ok": false, "error": "Could not snapshot workspace: " + str(r.output).left(240)}
	return {"ok": true, "dir": snap_dir, "files": int(str(r.output).strip_edges())}

# --- Instance lifecycle & live watching ---

func begin_build(host_node: Node, project_dir: String, overlay: Dictionary) -> void:
	_host = host_node
	_project_dir = project_dir
	_overlay = overlay
	_render_cancel = false
	_pending_job = {}
	var dirs := FreeMake.layout(project_dir)
	quiet_notice = ""
	_files_rev += 1
	var snap_root := str(dirs.root).path_join("views/watch_snapshots")
	if _work_root != snap_root:
		remove_snapshot(_work_root)
		_work_root = snap_root
	# Reuse per-project views/watch as sandbox home so Mesa shader cache stays warm
	# across refreshes (LiveView clears its frame slots before it starts a new process).
	_home_dir = str(dirs.root).path_join("views/watch")
	_scan_id += 1
	var scan_id := _scan_id
	var upper := str(overlay.get("upper", ""))
	var found: Dictionary = await BoxIO.in_background(_host, func() -> Dictionary:
		return {"mtimes": scan_workspace_mtimes(dirs.game, upper), "index": Index.index_project(dirs.game, upper)})
	if scan_id != _scan_id: return
	_baseline_mtimes = found.mtimes
	_scene_index = found.index

func set_live_view(lv) -> void:
	if _live_view == lv: return
	if _live_view != null:
		if _live_view.frame_ready.is_connected(_on_live_frame):
			_live_view.frame_ready.disconnect(_on_live_frame)
		if _live_view.load_failed.is_connected(_on_live_failed):
			_live_view.load_failed.disconnect(_on_live_failed)
		if _owns_live_view:
			_live_view.dispose()
	_live_view = lv
	_owns_live_view = false
	if _live_view != null:
		_live_view.frame_ready.connect(_on_live_frame)
		_live_view.load_failed.connect(_on_live_failed)

func _ensure_live_view():
	if _live_view == null:
		var cls = load("res://addons/grove/live_view.gd")
		_live_view = cls.new()
		_live_view.attach(_host)
		_live_view.frame_ready.connect(_on_live_frame)
		_live_view.load_failed.connect(_on_live_failed)
		_owns_live_view = true
	return _live_view

func show_refreshed_view(result: Dictionary, texture: Texture2D) -> void:
	_stop_playback()
	active_mode = "3d"
	current_texture = texture
	current_highlight_rect = []
	current_label = ""
	quiet_notice = ""
	last_view_result = result
	latest_focus = {}
	if not has_render_error(str(result.get("output", ""))):
		_active_snap_dir = ""

func set_enabled(on: bool) -> void:
	if enabled == on: return
	enabled = on
	if not enabled:
		_stop_playback()
		cancel_pending()
		if _owns_live_view and _live_view != null:
			_live_view.stop(false)
	state_changed.emit()

func set_panel_visible(vis: bool) -> void:
	if panel_visible == vis: return
	panel_visible = vis
	if not panel_visible:
		_stop_playback()
	elif enabled and following and not latest_focus.is_empty():
		_apply_plan(latest_focus)

func stop_following() -> void:
	if not following: return
	following = false
	_stop_playback()
	state_changed.emit()

func resume_following() -> void:
	following = true
	if enabled and panel_visible and not latest_focus.is_empty():
		_apply_plan(latest_focus)
	state_changed.emit()

func cancel_pending() -> void:
	_scan_id += 1
	_render_cancel = true
	_pending_job = {}
	_stop_playback()

func is_flight_playing() -> bool:
	return _flight_playing

func has_pending_render() -> bool:
	return not _pending_job.is_empty()

func is_render_busy() -> bool:
	return _render_running or not _pending_job.is_empty()

# Called by the board after each finished step, once ev.changes holds the overlay scan.
# The scan runs in the background; the board waits for it before the next step.
func on_step(ev: Dictionary) -> void:
	stats.steps_seen = int(stats.steps_seen) + 1
	var proj := str(ev.get("project_dir", _project_dir))
	var ov: Dictionary = ev.get("overlay", _overlay) if ev.get("overlay") is Dictionary else _overlay
	if proj.is_empty(): return
	_project_dir = proj
	_overlay = ov
	var dirs := FreeMake.layout(proj)
	var upper := str(ov.get("upper", ""))
	var changes: Dictionary = ev.get("changes", {})
	var look := enabled and panel_visible
	var before := _baseline_mtimes
	var rt_items := _last_runtime_items.duplicate()
	_scan_id += 1
	var scan_id := _scan_id
	var found: Dictionary = await BoxIO.in_background(_host, func() -> Dictionary:
		var out := {"mtimes": scan_workspace_mtimes(dirs.game, upper, changes)}
		out.diff = diff_mtimes(before, out.mtimes)
		if look:
			out.index = Index.index_project(dirs.game, upper, rt_items, {}, changes)
			if str(out.index.main_scene).trim_prefix("res://") in out.diff.added + out.diff.modified:
				out.scene_index = Index.index_project(dirs.game, upper, [], {}, changes)
		return out)
	if scan_id != _scan_id:
		# Stopped or replaced: the next step compares with the same files as this one.
		_files_rev += 1
		return
	var after_mtimes: Dictionary = found.mtimes
	var diff: Dictionary = found.diff
	_baseline_mtimes = after_mtimes
	if diff.values().any(func(rels): return not rels.is_empty()) or _ran_godot_import(ev.get("tool_calls", [])):
		_files_rev += 1

	if not look or not enabled or not panel_visible:
		stats.renders_skipped = int(stats.renders_skipped) + 1
		return

	var idx: Dictionary = found.index
	var changed_items := []
	if found.has("scene_index"):
		changed_items = changed_main_items(_scene_index, found.scene_index)
		_scene_index = found.scene_index
	var has_good := not last_view_result.is_empty() or not last_good_view.is_empty()
	var plan := classify_step(proj, upper, diff, ev.get("tool_calls", []), idx, after_mtimes, has_good, _last_step_broken, changed_items, last_view_result.get("items", []))
	plan.step = int(ev.get("step", stats.steps_seen))
	plan.file_map = after_mtimes
	plan.target_scenes = _target_scenes(idx, str(plan.get("target_id", "")))
	var skip_look: bool = plan.get("action") == LOOKING and (not following or _last_step_broken or is_render_busy())
	if str(plan.get("kind", "none")) == "none" or skip_look:
		stats.renders_skipped = int(stats.renders_skipped) + 1
		return
	# A caption must not cancel a flight or replace the destination waiting for Follow.
	if plan.kind in ["text", "audio", "image"] and (has_good or is_render_busy()):
		current_label = plan.label
		state_changed.emit()
		return
	latest_focus = plan
	if not following:
		state_changed.emit()
		return
	_apply_plan(plan)

func _apply_plan(plan: Dictionary) -> void:
	var kind := str(plan.get("kind", "none"))
	if kind == "none": return
	var step_num := int(plan.get("step", 0))
	var lbl := str(plan.get("label", ""))
	var file_map: Dictionary = plan.get("file_map", _baseline_mtimes)
	var dirs := FreeMake.layout(_project_dir)
	var upper := str(_overlay.get("upper", ""))

	if kind == "image":
		_focus_seq += 1
		_show_image_preview(plan.get("files", []), file_map, dirs, upper, lbl)
		return
	if kind == "text":
		_focus_seq += 1
		_show_text_preview(plan.get("files", []), file_map, dirs, upper, lbl)
		return
	if kind == "audio":
		_focus_seq += 1
		_show_audio_preview(plan.get("files", []), file_map, dirs, upper, lbl)
		return
	if kind in ["world", "model"]:
		_focus_seq += 1
		var job := {
			"seq": _focus_seq,
			"step": step_num,
			"label": lbl,
			"action": plan.action,
			"scene": str(plan.get("scene", "")),
			"model_file": str(plan.get("model_file", "")),
			"target_id": str(plan.get("target_id", "")),
			"target_items": plan.get("target_items", []),
			"target_scenes": plan.get("target_scenes", []),
			"target_script": str(plan.get("target_script", "")),
			"target_pos": plan.get("target_pos"),
			"flight_frames": FLIGHT_FRAMES,
			"manual_orbit": false
		}
		_enqueue_render(job)

func request_manual_orbit(yaw: float, pitch: float, dist: float, target: String = "") -> void:
	view_yaw = yaw
	view_pitch = pitch
	view_dist = dist
	stop_following()
	if not enabled or not panel_visible or _project_dir.is_empty(): return
	var dirs := FreeMake.layout(_project_dir)
	var upper := str(_overlay.get("upper", ""))
	var scene := str(last_good_view.get("scene", ""))
	var model_f := str(last_good_view.get("model_file", ""))
	if scene.is_empty() and model_f.is_empty():
		scene = has_project_main_scene(dirs.game, upper)
	if scene.is_empty() and model_f.is_empty(): return
	var orbit_target := target if not target.is_empty() else str(last_good_view.get("highlight_id", ""))
	var orbit_pos = null
	var orbit_dist := dist
	var cam_d = last_good_view.get("camera", {})
	if orbit_target.is_empty():
		if cam_d is Dictionary and cam_d.get("look") is Array and cam_d.look.size() >= 3:
			orbit_pos = cam_d.look
	if orbit_dist <= 0.0 and cam_d is Dictionary and float(cam_d.get("dist", 0.0)) > 0.0:
		orbit_dist = clampf(float(cam_d.dist), 2.4, 16.0)
	_focus_seq += 1
	_enqueue_render({
		"seq": _focus_seq,
		"step": int(last_good_view.get("step", 0)),
		"label": str(last_good_view.get("label", "Free camera")),
		"scene": scene,
		"model_file": model_f,
		"target_id": orbit_target,
		"target_items": last_good_view.get("target_items", []) if target.is_empty() else [],
		"target_scenes": last_good_view.get("target_scenes", []) if target.is_empty() else [],
		"target_script": str(last_good_view.get("target_script", "")) if target.is_empty() else "",
		"target_pos": orbit_pos,
		"yaw": yaw,
		"pitch": pitch,
		"dist": orbit_dist,
		"flight_frames": ORBIT_FLIGHT_FRAMES,
		"manual_orbit": true
	})

func _enqueue_render(job: Dictionary) -> void:
	if _render_running and not _pending_job.is_empty():
		stats.coalesced = int(stats.coalesced) + 1
	_pending_job = job
	_render_cancel = false
	if not _render_running and not _pump_queued and _host != null:
		_pump_queued = true
		call_deferred("_pump_render_queue")

# Compare world-space bounds, not screen rectangles which change as we fly.
static func changed_live_items(before: Array, after: Array) -> Array:
	var serial := RegEx.create_from_string("@([^/@]+)@\\d+")
	var key := func(item: Dictionary) -> Array:
		return [serial.sub(item.get("path", ""), "@$1", true), item.get("aabb_min"), item.get("aabb_max"), item.get("pos")]
	var old := {}
	for item in before:
		if item is Dictionary: old[key.call(item)] = true
	var changed := []
	for item in after:
		if not item is Dictionary or not item.get("has_bounds", false): continue
		if item.get("path", "") in ["", "."]: continue
		if not old.has(key.call(item)): changed.append(item.path)
	return changed

func _on_live_frame(info: Dictionary) -> void:
	if _active_job.is_empty() or bool(_active_job.get("done", false)):
		return
	var job: Dictionary = _active_job.job
	if _render_cancel or (not job.manual_orbit and not following): return
	if _active_job.has("flight"):
		var spec: Dictionary = _active_job.flight
		_active_job.erase("flight")
		if job.target_items.is_empty():
			job.target_items = changed_live_items(last_view_result.get("items", []), info.items)
			spec.target_items = job.target_items
		if not job.target_items.is_empty() or not job.target_id.is_empty() or info.meta.get("target_found", false):
			_live_view.request_frame(spec)
			return
	var img: Image = info.get("image")
	var snap_tex: Texture2D = ImageTexture.create_from_image(img) if img != null else info.get("texture")
	var meta: Dictionary = info.get("meta", {}) if info.get("meta") is Dictionary else {}
	# The renderer can reject a backdrop and frame a nested script instead.
	if not job.manual_orbit and not job.target_items.is_empty() and info.get("flight_step") == 1:
		var framed := str(meta.get("focus_name", ""))
		if not framed.is_empty() and not framed.begins_with("@") and job.action != LOOKING:
			job.label = "%s · %s" % [job.action, framed]
		if job.seq == _focus_seq:
			latest_focus.merge({"target_items": job.target_items, "label": job.label}, true)
	var cam: Dictionary = meta.get("camera", {}) if meta.get("camera") is Dictionary else {}
	var hrect: Array = info.get("highlight_rect", []) if info.get("highlight_rect") is Array else []
	_active_job.frames.append(snap_tex)
	_active_job.metas.append({
		"highlight_rect": hrect,
		"cam_pos": cam.get("pos", []),
		"cam_look": cam.get("look", [])
	})
	if int(job.get("seq", _focus_seq)) == _focus_seq:
		# Keep the warning on manual moves around the old snapshot only.
		if not _last_step_broken or _live_view.last_good_spec().get("game_dir") != _active_snap_dir:
			quiet_notice = ""
		active_mode = "3d"
		current_label = str(job.get("label", ""))
		current_texture = info.get("texture", snap_tex)
		current_highlight_rect = hrect
		stats.frames_drawn = int(stats.frames_drawn) + 1
		state_changed.emit()
	var is_flight := bool(info.get("is_flight", false))
	var flight_done := bool(info.get("flight_done", false))
	if (not is_flight) or flight_done:
		_active_job.ok = true
		_active_job.final_info = info
		_active_job.done = true

func _on_live_failed(reason: String, info: Dictionary) -> void:
	if _active_job.is_empty() or bool(_active_job.get("done", false)):
		return
	_active_job.ok = false
	_active_job.err = reason
	_active_job.timed_out = bool(info.get("timed_out", false))
	_active_job.done = true

func _pump_render_queue() -> void:
	_pump_queued = false
	if _render_running: return
	_render_running = true
	while not _pending_job.is_empty():
		if _render_cancel or not enabled or not panel_visible:
			_pending_job = {}
			break
		var job: Dictionary = _pending_job
		_pending_job = {}
		await _run_render_job(job)
	_render_running = false

func _run_live_attempt(lv, spec: Dictionary, job: Dictionary, is_manual: bool) -> Dictionary:
	_active_job = {
		"job": job,
		"done": false,
		"ok": false,
		"err": "",
		"timed_out": false,
		"frames": [],
		"metas": [],
		"final_info": {}
	}
	# A script can build many items without any .tscn changes. Load once at the
	# displayed pose, then use the live list to fly in that same process.
	var launch := spec
	var needs_items: bool = job.target_id.is_empty() or not job.target_script.is_empty()
	if needs_items and not is_manual and spec.has("from_pos") and not lv.same_world(spec):
		job.target_items = job.target_items.filter(func(path): return "@" not in path)
		spec.target_items = job.target_items
		launch = spec.duplicate()
		launch.keep_camera = true
		launch.cam_pos = spec.from_pos
		launch.flight_frames = 0
		var cam: Dictionary = lv.last_meta.get("camera", {})
		for key in ["yaw", "pitch", "dist"]:
			if cam.has(key): launch[key] = cam[key]
		_active_job.flight = spec
	var gen: int = await lv.load_scene(launch)
	while not bool(_active_job.get("done", false)):
		if lv.load_gen() != gen or _render_cancel or not enabled or (not is_manual and not following):
			_active_job.done = true
			_active_job.cancelled = true
			break
		if _host == null or not is_instance_valid(_host) or not _host.is_inside_tree():
			_active_job.done = true
			_active_job.cancelled = true
			break
		if _owns_live_view or DisplayServer.get_name() == "headless":
			lv.poll(0.016)
			if DisplayServer.get_name() == "headless":
				OS.delay_msec(10)
		await _host.get_tree().process_frame
	var out := _active_job
	_active_job = {}
	return out

func _run_render_job(job: Dictionary) -> void:
	if _host == null or not is_instance_valid(_host) or not _host.is_inside_tree():
		return
	var is_manual := bool(job.get("manual_orbit", false))
	if not is_manual and not following:
		return
	stats.renders_started = int(stats.renders_started) + 1
	var t0 := Time.get_ticks_msec()
	var dirs := FreeMake.layout(_project_dir)
	var upper := str(_overlay.get("upper", ""))
	var snap_dir := _active_snap_dir
	var snap_rev := _snap_rev
	if (not is_manual and _snap_rev != _files_rev) or snap_dir.is_empty() or not DirAccess.dir_exists_absolute(snap_dir):
		snap_rev = _files_rev
		var in_use := [_active_snap_dir, str(_live_view.last_good_spec().get("game_dir", "")) if _live_view != null else ""]
		var next_snap := ""
		for i in 3:
			next_snap = _work_root.path_join("snap_%d" % i)
			if next_snap not in in_use: break
		var snap_out := {"done": false, "res": {}}
		var snap_t := Thread.new()
		snap_t.start(func():
			snap_out.res = make_readonly_snapshot(dirs.game, upper, dirs.godot_cache, next_snap)
			snap_out.done = true
		)
		while not bool(snap_out.done):
			if _host == null or not is_instance_valid(_host) or not _host.is_inside_tree():
				break
			await _host.get_tree().process_frame
		snap_t.wait_to_finish()
		if _render_cancel or not enabled or _host == null or not is_instance_valid(_host) or not _host.is_inside_tree():
			return
		var sr: Dictionary = snap_out.res if snap_out.res is Dictionary else {"ok": false, "error": "Snapshot cancelled."}
		if not sr.get("ok", false):
			_handle_broken_step(job, snap_rev, str(sr.get("error", "Snapshot failed.")))
			return
		snap_dir = next_snap

	var lv = _ensure_live_view()
	var prev_cam: Dictionary = lv.last_meta.get("camera", last_good_view.get("camera", {}))
	var previous: Dictionary = lv.last_good_spec()
	var same_world: bool = not previous.is_empty() and previous.get("scene", "") == job.scene and previous.get("model_file", "") == job.model_file
	var has_cache := DirAccess.dir_exists_absolute(_home_dir.path_join(".cache"))
	var spec := {
		"source_key": "%s|%d" % [snap_dir, snap_rev],
		"files_rev": snap_rev,
		"game_dir": snap_dir,
		"snapshot_of": str(dirs.game),
		"home_dir": _home_dir,
		"move_w": WATCH_W,
		"move_h": WATCH_H,
		"crisp_w": WATCH_W,
		"crisp_h": WATCH_H,
		"flight_frames": int(job.get("flight_frames", FLIGHT_FRAMES)),
		"yaw": float(job.get("yaw", view_yaw)),
		"pitch": float(job.get("pitch", view_pitch)),
		"dist": float(job.get("dist", 0.0)),
		"target": str(job.get("target_id", "")),
		"target_items": job.get("target_items", []),
		"target_scenes": job.get("target_scenes", []),
		"target_script": str(job.get("target_script", "")),
		"highlight_id": str(job.get("target_id", "")),
		"scene": str(job.get("scene", "")),
		"model_file": str(job.get("model_file", "")),
		"manual_orbit": is_manual,
		"timeout_ms": RENDER_TIMEOUT_MS if has_cache else COLD_CACHE_TIMEOUT_MS,
		"nice_level": WATCH_NICE
	}
	if _fallback_gl_compat:
		spec.rendering_method = "gl_compatibility"
	if job.get("target_pos") is Array and job.target_pos.size() >= 3:
		spec.target_pos = job.target_pos
	if same_world and prev_cam.get("pos") is Array and prev_cam.get("look") is Array:
		spec.from_pos = prev_cam.pos
		spec.from_look = prev_cam.look

	var attempt := await _run_live_attempt(lv, spec, job, is_manual)
	if not bool(attempt.get("cancelled", false)) and not bool(attempt.get("ok", false)) and bool(attempt.get("timed_out", false)) and attempt.frames.is_empty() and not _fallback_gl_compat and not _render_cancel and enabled and (is_manual or following):
		_fallback_gl_compat = true
		lv.stop(false)
		spec.rendering_method = "gl_compatibility"
		spec.timeout_ms = RENDER_TIMEOUT_MS
		spec.force_reload = true
		attempt = await _run_live_attempt(lv, spec, job, is_manual)

	stats.last_render_ms = Time.get_ticks_msec() - t0
	if bool(attempt.get("cancelled", false)) or _render_cancel or not enabled:
		return
	if not is_manual and not following:
		return

	var texs: Array = attempt.get("frames", [])
	var flight_meta: Array = attempt.get("metas", [])
	if not bool(attempt.get("ok", false)) or texs.is_empty():
		_handle_broken_step(job, snap_rev, str(attempt.get("err", "View failed.")))
		return

	stats.renders_ok = int(stats.renders_ok) + 1
	if snap_dir != _active_snap_dir:
		_last_step_broken = false
	_active_snap_dir = snap_dir
	_snap_rev = snap_rev
	var final_info: Dictionary = attempt.get("final_info", {})
	var meta: Dictionary = final_info.get("meta", {}) if final_info.get("meta") is Dictionary else {}
	var final_items: Array = final_info.get("items", []) if final_info.get("items") is Array else []
	var rt_items: Array = meta.get("runtime_items", []) if meta.get("runtime_items") is Array else []
	_last_runtime_items = rt_items

	var cam: Dictionary = meta.get("camera", {}) if meta.get("camera") is Dictionary else {}
	if not is_manual and cam.has("yaw"):
		view_yaw = float(cam.yaw)
		view_pitch = float(cam.pitch)
		if float(cam.get("dist", 0.0)) > 0.0:
			view_dist = clampf(float(cam.dist), 2.4, 24.0)

	last_good_view = {
		"step": int(job.get("step", 0)),
		"texture": texs[-1],
		"items": final_items,
		"camera": cam,
		"label": str(job.get("label", "")),
		"highlight_id": str(job.get("target_id", "")),
		"target_items": job.get("target_items", []),
		"target_scenes": job.get("target_scenes", []),
		"target_script": str(job.get("target_script", "")),
		"scene": str(job.get("scene", "")),
		"model_file": str(job.get("model_file", "")),
		"snapshot_dir": snap_dir
	}
	last_view_result = {
		"ok": true,
		"items": final_items,
		"meta": meta,
		"jpg_bytes": PackedByteArray()
	}

	var job_seq := int(job.get("seq", _focus_seq))
	if job_seq != _focus_seq:
		return

	if not _last_step_broken: quiet_notice = ""
	active_mode = "3d"
	current_label = str(job.get("label", ""))
	_flight_textures = texs
	_flight_frames_meta = flight_meta
	_flight_idx = texs.size() - 1
	_flight_accum = 0.0
	_flight_playing = false
	current_texture = texs[-1]
	current_highlight_rect = flight_meta[-1].get("highlight_rect", []) if not flight_meta.is_empty() else []
	state_changed.emit()

func _handle_broken_step(job: Dictionary, snap_rev: int, _err: String) -> void:
	stats.renders_broken = int(stats.renders_broken) + 1
	_last_step_broken = true
	_snap_rev = snap_rev
	if int(job.get("seq", _focus_seq)) != _focus_seq:
		return
	var step_num := int(job.get("step", 0))
	var is_manual := bool(job.get("manual_orbit", false))
	if not last_good_view.is_empty():
		var prev_step := int(last_good_view.get("step", 0))
		quiet_notice = "Step %d did not load yet — keeping last good view%s." % [step_num, (" (step %d)" % prev_step) if prev_step > 0 else ""]
		if is_manual: quiet_notice = "Camera move did not load — keeping last good view."
		if active_mode != "3d":
			active_mode = "3d"
			current_texture = last_good_view.get("texture")
			current_label = str(last_good_view.get("label", current_label))
			current_highlight_rect = []
	else:
		quiet_notice = "Step %d is not ready to load yet — waiting for a valid scene." % step_num
		if is_manual: quiet_notice = "The world is not ready to load yet — waiting for a valid scene."
	state_changed.emit()

func _apply_flight_frame(idx: int) -> void:
	if idx < 0 or idx >= _flight_textures.size(): return
	current_texture = _flight_textures[idx]
	current_highlight_rect = []
	if idx < _flight_frames_meta.size() and _flight_frames_meta[idx] is Dictionary:
		var hr = _flight_frames_meta[idx].get("highlight_rect", [])
		if hr is Array and hr.size() >= 4:
			current_highlight_rect = hr
	stats.frames_drawn = int(stats.frames_drawn) + 1

func _stop_playback() -> void:
	_flight_playing = false
	_flight_accum = 0.0

# Called from FreeBoard._process(dt). Does ZERO work and triggers ZERO redraws
# when idle, Watch is off, or the panel is hidden.
func tick(dt: float) -> bool:
	if not _flight_playing or not enabled or not panel_visible:
		return false
	_flight_accum += dt
	var step_dt := 1.0 / PLAYBACK_FPS
	if _flight_accum < step_dt:
		return false
	var advance := int(_flight_accum / step_dt)
	_flight_accum = fmod(_flight_accum, step_dt)
	_flight_idx = mini(_flight_idx + advance, _flight_textures.size() - 1)
	_apply_flight_frame(_flight_idx)
	if _flight_idx >= _flight_textures.size() - 1:
		_flight_playing = false
	state_changed.emit()
	return true

# --- Non-spatial & pre-boot previews (strictly through BoxIO) ---

func _resolve_file(rel: String, file_map: Dictionary, dirs: Dictionary, upper: String) -> Dictionary:
	var clean := _clean_rel(rel)
	if clean.begins_with(".grove_ref/"):
		return {"root": str(dirs.chat_ref), "rel": clean.substr(11)}
	if file_map.has(clean) and file_map[clean] is Dictionary:
		return {"root": str(file_map[clean].root), "rel": str(file_map[clean].rel)}
	for root_d in [upper, str(dirs.game)]:
		if not root_d.is_empty() and BoxIO.is_regular_non_symlink(root_d.path_join(clean)):
			return {"root": root_d, "rel": clean}
	return {}

func _show_image_preview(rels: Array, file_map: Dictionary, dirs: Dictionary, upper: String, label: String) -> void:
	for rel in rels:
		var loc := _resolve_file(str(rel), file_map, dirs, upper)
		if loc.is_empty(): continue
		var vr := BoxIO.read_verified_image(str(loc.root), str(loc.rel))
		if not vr.ok: continue
		var img := Image.new()
		var err := img.load_png_from_buffer(vr.bytes) if vr.mime_type == "image/png" else (img.load_webp_from_buffer(vr.bytes) if vr.mime_type == "image/webp" else img.load_jpg_from_buffer(vr.bytes))
		if err != OK or img.is_empty(): continue
		_stop_playback()
		active_mode = "image"
		current_texture = ImageTexture.create_from_image(img)
		current_highlight_rect = []
		current_label = label
		preview_file = str(rel)
		quiet_notice = ""
		stats.frames_drawn = int(stats.frames_drawn) + 1
		state_changed.emit()
		return

func _show_text_preview(rels: Array, file_map: Dictionary, dirs: Dictionary, upper: String, label: String) -> void:
	for rel in rels:
		var loc := _resolve_file(str(rel), file_map, dirs, upper)
		if loc.is_empty(): continue
		var r := BoxIO.read_regular_text(str(loc.root), str(loc.rel), MAX_TEXT_READ_BYTES)
		if not r.ok: continue
		var lines := str(r.text).replace("\r\n", "\n").split("\n")
		var shown := "\n".join(lines.slice(0, MAX_TEXT_PREVIEW_LINES))
		if shown.length() > MAX_TEXT_PREVIEW_BYTES:
			shown = shown.left(MAX_TEXT_PREVIEW_BYTES) + "\n... (truncated)"
		elif lines.size() > MAX_TEXT_PREVIEW_LINES:
			shown += "\n... (+%d more lines)" % (lines.size() - MAX_TEXT_PREVIEW_LINES)
		_stop_playback()
		active_mode = "text"
		current_label = label
		current_highlight_rect = []
		preview_file = str(rel)
		preview_text = shown
		quiet_notice = ""
		state_changed.emit()
		return

func _show_audio_preview(rels: Array, file_map: Dictionary, dirs: Dictionary, upper: String, label: String) -> void:
	var tracks := []
	for rel in rels:
		var loc := _resolve_file(str(rel), file_map, dirs, upper)
		if loc.is_empty(): continue
		tracks.append({"root": str(loc.root), "rel": str(loc.rel), "name": str(rel).get_file(), "full": str(rel)})
	if tracks.is_empty(): return
	_stop_playback()
	active_mode = "audio"
	current_label = label
	current_highlight_rect = []
	preview_audio_files = tracks
	preview_file = str(tracks[0].full)
	quiet_notice = ""
	state_changed.emit()

func load_audio_track(index: int = 0) -> Dictionary:
	if index < 0 or index >= preview_audio_files.size():
		return {"ok": false, "error": "No audio track selected."}
	var tr: Dictionary = preview_audio_files[index]
	var rr := BoxIO.read_regular_bytes(str(tr.root), str(tr.rel), MAX_AUDIO_BYTES)
	if not rr.ok: return rr
	return decode_audio_bytes(rr.bytes, str(tr.rel).get_extension())

func reset_project() -> void:
	cancel_pending()
	_active_job = {}
	if _owns_live_view and _live_view != null:
		_live_view.stop(false)
	active_mode = "empty"
	current_texture = null
	current_highlight_rect = []
	current_label = ""
	quiet_notice = ""
	preview_text = ""
	preview_file = ""
	preview_audio_files = []
	last_good_view = {}
	last_view_result = {}
	latest_focus = {}
	_last_runtime_items = []
	_active_snap_dir = ""
	_scene_index = {}
	_last_step_broken = false
	_fallback_gl_compat = false
	state_changed.emit()

func dispose() -> void:
	cancel_pending()
	_active_job = {}
	if _live_view != null:
		if _live_view.frame_ready.is_connected(_on_live_frame):
			_live_view.frame_ready.disconnect(_on_live_frame)
		if _live_view.load_failed.is_connected(_on_live_failed):
			_live_view.load_failed.disconnect(_on_live_failed)
		if _owns_live_view:
			_live_view.dispose()
		_live_view = null
		_owns_live_view = false
	if not _work_root.is_empty():
		remove_snapshot(_work_root)
		_work_root = ""
		_home_dir = ""
		_active_snap_dir = ""
