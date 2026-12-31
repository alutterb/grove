@tool
extends RefCounted
## Whole-game free-making orchestrator built on each provider's native tool calls
## (run, write_file, view_images, ask_user, finish), keeping every reply item
## including provider reasoning/signatures unchanged across turns and across
## dropped connections. Local models without native tools adapt the plain-text
## FILE/ACTIONS form into the same single loop. All Grove metadata lives outside game/.

const BoxIO = preload("res://addons/grove/box_io.gd")
const Paths = preload("res://addons/grove/sandbox_paths.gd")
const Sandbox = preload("res://addons/grove/sandbox.gd")
const Fetch = preload("res://addons/grove/free_fetch.gd")
const Index = preload("res://addons/grove/free_index.gd")
const Store = preload("res://addons/grove/workspace.gd")
const Feedback = preload("res://addons/grove/model_feedback.gd")
const ModelHTTP = preload("res://addons/grove/model_http.gd")
const WarmImport = preload("res://addons/grove/warm_import.gd")

const MAX_CONTEXT_CHARS := 400000
const MAX_CONTEXT_IMAGES := 8
const KEEP_RECENT_TURNS := 4
const KEEP_RECENT_GROUPS := 3
const DEFAULT_CONTEXT_TOKENS := 200000
const COMPACT_TRIGGER_RATIO := 0.75
const DEFAULT_RUN_TIMEOUT_S := 300
const MAX_RUN_TIMEOUT_S := 1800
const VERIFY_IMPORT_TIMEOUT_MS := 180000
const VERIFY_BOOT_TIMEOUT_MS := 60000
const VERIFY_OUTPUT_CHARS := 262144
const MAX_UNKNOWN_RETRIES := 6
const MAX_APPLY_TOTAL_BYTES := 256 * 1024 * 1024 # 256 MiB soft confirm cap per Apply
# Files Godot reads as they are. A change to any other file needs an import.
const NO_IMPORT_EXTS := ["gd", "tscn", "tres", "gdshader", "gdshaderinc", "json", "txt", "md", "py", "cfg"]
const UNANSWERED_CALL := "Stopped before this finished; no result was recorded."
const SUMMARY_PROMPT := "The conversation is nearing the context limit. Write a concise, factual working summary of everything completed and learned so far: the game plan, files created or changed, key decisions, visual and runtime findings, and exact next steps. Do not call any tools; reply with the summary text only."

const TOOLS := [
	{
		"name": "run",
		"description": "Run a program inside /work (argv array, no shell; use [\"bash\",\"-lc\",\"...\"] when you want a shell). Programs see only /work, get a GPU-backed private Wayland screen (WAYLAND_DISPLAY is set automatically for non-headless commands), and public internet when enabled. Full output is returned; long output is saved read-only under .grove_logs/. Optional timeout_s defaults to 300 s (raise for long builds or downloads).",
		"parameters": {
			"type": "object",
			"properties": {
				"argv": {
					"type": "array",
					"items": {"type": "string"},
					"description": "Executable and arguments, e.g. [\"godot\",\"--headless\",\"--import\"] or [\"python3\",\"build.py\"]."
				},
				"timeout_s": {
					"type": "integer",
					"description": "Optional time limit in seconds (default 300, max 1800)."
				}
			},
			"required": ["argv"]
		}
	},
	{
		"name": "write_file",
		"description": "Write a UTF-8 text file under /work (creating parent folders as needed).",
		"parameters": {
			"type": "object",
			"properties": {
				"path": {"type": "string", "description": "Relative path inside /work, e.g. scenes/main.gd."},
				"content": {"type": "string", "description": "Complete text content to write."}
			},
			"required": ["path", "content"]
		}
	},
	{
		"name": "view_images",
		"description": "Inspect one or more PNG, JPEG, or WebP pictures inside /work (or .grove_ref/) so you can see your own renders or textures directly.",
		"parameters": {
			"type": "object",
			"properties": {
				"paths": {
					"type": "array",
					"items": {"type": "string"},
					"description": "Relative paths under /work to inspect, e.g. [\"out/front.png\", \"out/room.png\"]."
				}
			},
			"required": ["paths"]
		}
	},
	{
		"name": "ask_user",
		"description": "Ask the person a question or clarification and end this turn so they can reply in chat.",
		"parameters": {
			"type": "object",
			"properties": {
				"question": {"type": "string", "description": "Question to ask the user."}
			},
			"required": ["question"]
		}
	},
	{
		"name": "finish",
		"description": "Finish the build or edit and hand the result to the user. Grove runs godot --headless --import and starts main_scene inside /work first; if there are errors, they are returned so you can fix them and call finish again. Errors other than script errors, crashes or a failed start are returned only once; if they remain, the next finish is accepted and the user sees them as a note.",
		"parameters": {
			"type": "object",
			"properties": {
				"summary": {"type": "string", "description": "Short summary for the user of what you built or changed."}
			},
			"required": ["summary"]
		}
	}
]

const TRACKING := """Tracking: Please give each separate thing a clear node name or grove_id metadata, including things created in code. If you batch things for speed, please list each named item's zero-based MultiMesh copies or mesh surfaces by node path from the scene root in grove.relations.json, e.g. {"items":{"stove":{"name":"Stove","copies":{"Kitchen/Boxes":[2,3]}},"table":{"name":"Table","surfaces":{"Furniture":[0,1]}}}}. If a path exists in more than one level, please add "scene":"res://<level>.tscn" to the item. Items there can also have optional "kind":"<any words>", "relations":{...} to other items or the world, and "files":[...]. If you like, please give each menu or screen an item there with "show":{"scene":"res://<scene>.tscn","calls":["<method>"]}, naming methods on that scene's root that take no arguments and open the screen when called in order. Where practical, please keep each item's scenes and generator scripts together under items/<id>/."""

const RUN_HINTS := """Run game tests that wait for game time with godot --headless --fixed-fps 60: they then finish as fast as the machine allows. Leave --fixed-fps out of tests that measure the real frame rate or use real-clock timers."""

const TOOLS_SYSTEM_TEMPLATE := """You are building or editing an ordinary Godot 4.8 project inside an isolated /work folder (cwd is /work). Requests range from adding or editing one item to building a whole game. Use whatever fits — any scenes, scripts, shaders, meshes, animations, audio, UI, and menus. No Grove kits or fixed node/animation names.
Available in /work: %s.
Network: %s.
Programs see only /work and get a GPU-backed private Wayland screen (WAYLAND_DISPLAY is set for any non-headless command, not only godot). Attached reference pictures are read-only in .grove_ref/ (private to chat, never applied or exported). Long command logs are read-only under .grove_logs/.
""" + RUN_HINTS + """
Use the provided tools (run, write_file, view_images, ask_user, finish). One reply can hold several tool calls, and they run in order: for example, write files, run a test and view its pictures in the same reply. Keep working until what was asked for is ready; this turn ends ONLY when you call finish (which imports and starts the project in /work first) or ask_user.
""" + TRACKING

# Plain-text fallback for local models (Ollama / GGUF) without native tool calls.
const SYSTEM_PROMPT := "You are building or editing an ordinary Godot 4.8 project inside an isolated /work folder. Reply with plain prose, === FILE: path === blocks, and optional === ACTIONS === JSON. Never rely on Grove kits or schemas."
const GUIDE_TEMPLATE := """/work is an ordinary Godot 4.8 project (cwd is /work). Requests range from adding or editing one item to building a whole game. Use whatever fits — any scenes, scripts, shaders, animations, audio, UI, and menus. No Grove kits or fixed node/animation names.
Available in /work: %s.
Network: %s. Programs see only /work and get a GPU-backed private Wayland screen (WAYLAND_DISPLAY is set for any non-headless command). Reference pictures are read-only in .grove_ref/; full command logs are read-only in .grove_logs/.
""" + RUN_HINTS + """
Reply in plain prose, write files as plain text blocks, and optionally include an ACTIONS block:
=== FILE: path/to/file ===
<contents>
=== END FILE ===
=== ACTIONS ===
{"run":[["godot","--headless","--import"],["cat","scenes/main.gd"]],"show":["out/f1.png"],"delete":["old.gd"]}
=== END ACTIONS ===
All ACTIONS keys are optional; omit ACTIONS (or send only show + prose) to hand the turn back to the user.
""" + TRACKING

static func _fmt_bytes(n: int) -> String:
	if n >= 1048576: return "%.1f MiB" % (float(n) / 1048576.0)
	if n >= 1024: return "%.1f KiB" % (float(n) / 1024.0)
	return "%d B" % n

static func _is_cancelled(cb: Callable) -> bool:
	return cb.is_valid() and bool(cb.call())

static func layout(project_dir: String) -> Dictionary:
	var root := Paths.project_root(ProjectSettings.globalize_path(project_dir).simplify_path())
	return {
		"root": root, "game": root.path_join("game"), "godot_cache": root.path_join("godot_cache"),
		"shader_cache": root.path_join("shader_cache"),
		"logs": root.path_join("logs"), "overlays": root.path_join("overlays"),
		"history": root.path_join("history"), "chat": root.path_join("chat"),
		"chat_ref": root.path_join("chat/ref"), "chat_views": root.path_join("chat/views"),
		"saves": root.path_join("saves"),
		"downloads": root.path_join("downloads.json"), "revisions": root.path_join("revisions.json"),
		"active_overlay": root.path_join("active_overlay.json"), "imports_dirty": root.path_join("imports_dirty"),
		"clean_map": root.path_join("clean_map.json")
	}

const BLANK_SCENE := """[gd_scene format=3]

[sub_resource type="ProceduralSkyMaterial" id="SkyMaterial"]
sky_top_color = Color(0.25, 0.58, 0.91, 1)
sky_horizon_color = Color(0.86, 0.94, 1, 1)
ground_horizon_color = Color(0.86, 0.94, 1, 1)
ground_bottom_color = Color(0.61, 0.73, 0.56, 1)

[sub_resource type="Sky" id="Sky"]
sky_material = SubResource("SkyMaterial")

[sub_resource type="Environment" id="Daylight"]
background_mode = 2
sky = SubResource("Sky")

[sub_resource type="StandardMaterial3D" id="Grass"]
albedo_color = Color(0.36, 0.45, 0.29, 1)

[sub_resource type="PlaneMesh" id="Plane"]
material = SubResource("Grass")
size = Vector2(300, 300)

[sub_resource type="WorldBoundaryShape3D" id="Floor"]

[node name="World" type="Node3D"]

[node name="Sky" type="WorldEnvironment" parent="."]
environment = SubResource("Daylight")

[node name="Sun" type="DirectionalLight3D" parent="."]
rotation = Vector3(-0.9, -0.6, 0)
shadow_enabled = true

[node name="Ground" type="MeshInstance3D" parent="."]
mesh = SubResource("Plane")

[node name="Body" type="StaticBody3D" parent="Ground"]

[node name="Floor" type="CollisionShape3D" parent="Ground/Body"]
shape = SubResource("Floor")

[node name="Camera" type="Camera3D" parent="."]
position = Vector3(2, 1.9, 4.5)
rotation = Vector3(-0.22, 0.418, 0)
"""

static func create_blank(parent: String, title: String) -> Dictionary:
	if not BoxIO.is_safe_name_segment(title) or not title.is_valid_filename():
		return {"ok": false, "error": "Enter a project name that works as a folder name."}
	var path := parent.path_join(title)
	var root := Paths.project_root(path)
	if not BoxIO.safe_host_path(root): return {"ok": false, "error": Paths.REFUSAL + root}
	if FileAccess.file_exists(path):
		return {"ok": false, "error": "That name is taken. Choose another name or folder."}
	if DirAccess.dir_exists_absolute(path):
		var folder := DirAccess.open(path)
		if folder == null:
			return {"ok": false, "error": "Could not check that folder. Choose another folder."}
		folder.include_hidden = true
		if folder.list_dir_begin() != OK or not folder.get_next().is_empty():
			return {"ok": false, "error": "That folder isn’t empty. Choose another name or folder."}
	var game := path.path_join("game")
	if DirAccess.make_dir_recursive_absolute(path) != OK or DirAccess.make_dir_absolute(game) != OK:
		return {"ok": false, "error": "Could not create the project. Choose another folder."}
	var config := """config_version=5

[application]
config/name=%s
run/main_scene="res://world.tscn"
""" % JSON.stringify(title)
	var scene := BoxIO.write_regular_text(game, "world.tscn", BLANK_SCENE)
	if not scene.ok: return scene
	var project := BoxIO.write_regular_text(game, "project.godot", config)
	if not project.ok: return project
	return {"ok": true, "path": path}

static func init_project(project_dir: String) -> Dictionary:
	var dirs := layout(project_dir)
	var error := Paths.project_error(project_dir)
	if not error.is_empty(): return {"ok": false, "error": error}
	for key in ["root", "game", "godot_cache", "logs", "overlays", "history", "chat", "chat_ref", "chat_views", "saves"]:
		if DirAccess.make_dir_recursive_absolute(dirs[key]) != OK:
			return {"ok": false, "error": "Could not create project folder %s." % dirs[key]}
	if DirAccess.make_dir_recursive_absolute(str(dirs.game).path_join(".godot")) != OK:
		return {"ok": false, "error": "Could not create game import folder."}
	var ig: String = str(dirs.root).path_join(".gdignore")
	if not FileAccess.file_exists(ig): BoxIO.write_host_file_safe(ig, PackedByteArray())
	if not FileAccess.file_exists(dirs.revisions):
		_save_revisions(dirs.revisions, {"rev": 0, "files": {}, "undo": [], "redo": []})
	return {"ok": true, "dirs": dirs}

static func _load_revisions(path: String) -> Dictionary:
	var r := BoxIO.read_plain_json(path.get_base_dir(), path.get_file())
	return r.data if (r.ok and r.data is Dictionary) else {"rev": 0, "files": {}, "undo": [], "redo": []}

static func _save_revisions(path: String, data: Dictionary) -> void:
	BoxIO.write_host_file_safe(path, (JSON.stringify(data, "  ") + "\n").to_utf8_buffer())

static func _overlay_at(dirs: Dictionary, oid: String, start_rev: int, resume := false) -> Dictionary:
	if not BoxIO.is_safe_name_segment(oid):
		return {"ok": false, "error": "Invalid overlay folder name."}
	var odir: String = str(dirs.overlays).path_join(oid)
	var upper := odir.path_join("upper")
	var error := Paths.overlay_error(odir)
	if not error.is_empty(): return {"ok": false, "error": error}
	if resume and not DirAccess.dir_exists_absolute(upper): return {}
	var work := odir.path_join("work")
	var out_dir := odir.path_join("out")
	var logs_dir := odir.path_join("logs")
	for d in [upper, work, out_dir, logs_dir, upper.path_join(".grove_logs")]:
		if DirAccess.make_dir_recursive_absolute(d) != OK:
			return {"ok": false, "error": "Could not create overlay folder %s." % d}
	return {
		"ok": true, "id": oid, "dir": odir, "upper": upper, "work": work, "out": out_dir,
		"logs": logs_dir, "start_rev": start_rev, "dirs": dirs
	}

# Without a job_id this is the project's one active overlay: it is recorded in
# active_overlay.json and reattached until it is applied or discarded.
static func open_overlay(project_dir: String, job_id: String = "") -> Dictionary:
	var init := init_project(project_dir)
	if not init.ok: return init
	var dirs: Dictionary = init.dirs
	var start_rev := int(_load_revisions(dirs.revisions).get("rev", 0))
	if not job_id.is_empty(): return _overlay_at(dirs, job_id, start_rev)
	var kept := _recorded_overlay(dirs)
	if not kept.is_empty(): return kept
	var ov := _overlay_at(dirs, "job-%d-%s" % [Time.get_unix_time_from_system(), Crypto.new().generate_random_bytes(4).hex_encode()], start_rev)
	if not ov.ok: return ov
	var wr := BoxIO.write_host_file_safe(dirs.active_overlay, (JSON.stringify({"id": ov.id, "start_rev": start_rev}) + "\n").to_utf8_buffer())
	if not wr.ok:
		Sandbox.remove_tree(ov.dir)
		return wr
	return ov

# The project's recorded unapplied overlay, or {} when there is none.
static func resume_overlay(project_dir: String) -> Dictionary:
	var dirs := layout(project_dir)
	if not Paths.project_error(project_dir).is_empty(): return {}
	var ov := _recorded_overlay(dirs)
	return ov if ov.get("ok", false) else {}

# Preserve unsafe state for repair. Opening a build reports the error instead
# of silently replacing the active record with a new job.
static func _recorded_overlay(dirs: Dictionary) -> Dictionary:
	var r := BoxIO.read_plain_json(dirs.root, str(dirs.active_overlay).get_file())
	if not r.ok or not r.data is Dictionary: return {}
	var oid := str(r.data.get("id", ""))
	if not BoxIO.is_overlay_id(oid): return {}
	return _overlay_at(dirs, oid, int(r.data.get("start_rev", 0)), true)

# Start a new build from the game's finished imports, so its first import only
# converts what the build changes.
static func _seed_imports(dirs: Dictionary, overlay: Dictionary) -> void:
	var cache := str(dirs.godot_cache)
	var made := str(overlay.upper).path_join(".godot")
	if not BoxIO.safe_host_path(made) or not BoxIO.safe_host_path(cache) or DirAccess.dir_exists_absolute(made): return
	if DirAccess.get_directories_at(cache).is_empty(): return
	var copied := BoxIO.exec_capture("/usr/bin/cp", ["-dR", "--preserve=mode,timestamps", "--reflink=auto", "--", cache, made])
	if not copied.ok: Sandbox.remove_tree(made)

static func discard_overlay(overlay: Dictionary) -> void:
	if not overlay.has("dir"): return
	if str(resume_overlay(overlay.dirs.root).get("id", "")) == str(overlay.id):
		DirAccess.remove_absolute(overlay.dirs.active_overlay)
	Sandbox.remove_tree(str(overlay.dir))

# Copy host reference pictures into Grove's private chat/ref/ folder (verified
# via BoxIO, read-only at /work/.grove_ref/, never applied or exported).
static func attach_reference_pictures(project_dir: String, host_paths: Array) -> Dictionary:
	var dirs := layout(project_dir)
	if not BoxIO.safe_host_path(dirs.chat_ref):
		return {"ok": false, "attached": [], "errors": [Paths.REFUSAL + dirs.chat_ref]}
	DirAccess.make_dir_recursive_absolute(dirs.chat_ref)
	var attached := []
	var errors := []
	for raw in host_paths:
		var p := str(raw).strip_edges()
		if p.is_empty(): continue
		var vr := BoxIO.read_verified_image(p.get_base_dir(), p.get_file())
		if not vr.ok: errors.append("%s: %s" % [p.get_file(), str(vr.error)]); continue
		var ext := p.get_extension().to_lower()
		var stem := Index.slugify(p.get_file().get_basename())
		var safe_name := stem + "." + ext
		var idx := 2
		while FileAccess.file_exists(str(dirs.chat_ref).path_join(safe_name)):
			var existing := BoxIO.read_regular_bytes(dirs.chat_ref, safe_name)
			if existing.ok and existing.bytes == vr.bytes: break
			safe_name = "%s_%d.%s" % [stem, idx, ext]
			idx += 1
		var wr := BoxIO.write_regular_bytes(dirs.chat_ref, safe_name, vr.bytes)
		if not wr.ok: errors.append("%s: %s" % [p.get_file(), str(wr.error)]); continue
		attached.append({
			"kind": "reference", "rel": wr.rel, "root": str(dirs.chat_ref),
			"label": "Reference picture: .grove_ref/" + wr.rel,
			"image": {"mime_type": vr.mime_type, "data": Marshalls.raw_to_base64(vr.bytes), "label": "Reference picture: .grove_ref/" + wr.rel}
		})
	return {"ok": errors.is_empty(), "attached": attached, "errors": errors}

# Append-only JSONL conversation log (chat/thread.jsonl): no 16 MiB cap, O(1)
# append, a full disk or crash loses at most a truncated last line, and an
# existing unreadable file is NEVER treated as an empty conversation.
static func load_chat_result(project_dir: String) -> Dictionary:
	var dirs := layout(project_dir)
	var jsonl_path: String = str(dirs.chat).path_join("thread.jsonl")
	if not BoxIO.safe_host_path(jsonl_path):
		return {"ok": false, "error": Paths.REFUSAL + jsonl_path, "rows": []}
	if FileAccess.file_exists(jsonl_path):
		var f := FileAccess.open(jsonl_path, FileAccess.READ)
		if f == null:
			return {"ok": false, "error": "Could not read conversation file chat/thread.jsonl.", "rows": []}
		var file_len := f.get_length()
		var rows := []
		var bad_lines := 0
		for line in f.get_as_text().split("\n", false):
			var ln := line.strip_edges()
			if ln.is_empty(): continue
			var j := JSON.new()
			if j.parse(ln) == OK and j.data is Dictionary:
				rows.append(j.data)
			else:
				bad_lines += 1
		f.close()
		if file_len > 0 and rows.is_empty() and bad_lines > 0:
			return {"ok": false, "error": "Conversation file chat/thread.jsonl is corrupted or unreadable.", "rows": []}
		return {"ok": true, "rows": rows, "dropped_bad_lines": bad_lines}
	return {"ok": true, "rows": []}

static func load_chat(project_dir: String) -> Array:
	var r := load_chat_result(project_dir)
	return r.rows if r.get("ok", false) else []

static func save_chat(project_dir: String, rows: Array) -> Dictionary:
	var dirs := layout(project_dir)
	if not BoxIO.safe_host_path(dirs.chat): return {"ok": false, "error": Paths.REFUSAL + dirs.chat}
	var lines := PackedStringArray()
	for row in rows:
		if row is Dictionary:
			lines.append(ModelHTTP.json_body(row))
	var payload := ("\n".join(lines) + ("\n" if not lines.is_empty() else "")).to_utf8_buffer()
	return BoxIO.write_host_file_safe(str(dirs.chat).path_join("thread.jsonl"), payload)

static func append_chat(project_dir: String, entry: Dictionary, history: Variant = null) -> Dictionary:
	var dirs := layout(project_dir)
	if not BoxIO.safe_host_path(dirs.chat): return {"ok": false, "error": Paths.REFUSAL + dirs.chat}
	var jsonl_path: String = str(dirs.chat).path_join("thread.jsonl")
	var clean := entry.duplicate(true)
	clean.at = Time.get_datetime_string_from_system(true, true) + "Z"
	var line := ModelHTTP.json_body(clean)
	var saved := BoxIO.append_host_line_safe(jsonl_path, (line + "\n").to_utf8_buffer())
	if saved.ok and history is Array:
		history.append(JSON.parse_string(line))
	return saved

static func _workspace_snapshot(idx: Dictionary, selected_item: String, selected_context: Dictionary = {}) -> String:
	var parts := PackedStringArray(["Project files (%d): %s" % [idx.files.size(), ", ".join(idx.files.slice(0, 120))]])
	if idx.files.size() > 120: parts.append("(+%d more files in /work)" % (idx.files.size() - 120))
	if not idx.items.is_empty():
		var rows := []
		var ids: Array = idx.items.keys(); ids.sort()
		for id in ids.slice(0, 80):
			var it: Dictionary = idx.items[id]
			rows.append({"id": id, "name": it.name, "kind": it.kind, "files": it.files, "relations": it.relations})
		parts.append("Tracked items: " + JSON.stringify(rows))
	if not selected_item.is_empty() and not selected_context.is_empty():
		var extra := ""
		var cat := str(selected_context.get("category", "")).strip_edges()
		var kind := str(selected_context.get("kind", "")).strip_edges()
		if not cat.is_empty():
			extra += " Category: %s%s." % [cat, (" (" + kind + ")") if not kind.is_empty() else ""]
		var lv := str(selected_context.get("level", "")).strip_edges()
		if not lv.is_empty():
			extra += " Level: %s." % lv
		var pl := str(selected_context.get("place", "")).strip_edges()
		if not pl.is_empty():
			extra += " Place: %s." % pl
		var line_spans: Array = selected_context.get("lines", []) if selected_context.get("lines") is Array else []
		if not line_spans.is_empty():
			var lstrs := PackedStringArray()
			for sp in line_spans:
				if sp is Dictionary and not str(sp.get("file", "")).is_empty():
					var s_ln := int(sp.get("start", 0))
					var e_ln := int(sp.get("end", s_ln))
					lstrs.append("%s:%d-%d" % [str(sp.file), s_ln, e_ln] if e_ln > s_ln else "%s:%d" % [str(sp.file), s_ln])
			if not lstrs.is_empty():
				extra += " Lines: %s." % ", ".join(lstrs)
		var nodes: Array = selected_context.get("nodes", []) if selected_context.get("nodes") is Array else []
		if not nodes.is_empty():
			extra += " Nodes: %s." % ", ".join(nodes.slice(0, 12))
		if selected_context.get("pos") is Array:
			extra += " Position: %s." % JSON.stringify(selected_context.pos)
		if not selected_context.get("copies", {}).is_empty():
			extra += " MultiMesh indices: %s." % JSON.stringify(selected_context.copies)
		if not selected_context.get("surfaces", {}).is_empty():
			extra += " Mesh surfaces: %s." % JSON.stringify(selected_context.surfaces)
		if not selected_context.get("members", []).is_empty():
			extra += " Members: %s." % JSON.stringify(selected_context.members)
		var sc_files: Array = selected_context.get("files", []) if selected_context.get("files") is Array else []
		var sc_rels: Dictionary = selected_context.get("relations", {}) if selected_context.get("relations") is Dictionary else {}
		parts.append("Selected item to focus on: %s (%s).%s Its files: %s. Relations: %s." % [
			str(selected_context.get("id", selected_item)),
			str(selected_context.get("name", selected_item)),
			extra,
			JSON.stringify(sc_files),
			JSON.stringify(sc_rels)
		])
	elif not selected_item.is_empty() and idx.items.has(selected_item):
		var sel: Dictionary = idx.items[selected_item]
		var extra := (" Created by: %s." % str(sel.creator)) if not str(sel.get("creator", "")).is_empty() else ""
		var anims: Array = sel.get("animations", []) if sel.get("animations") is Array else []
		if not anims.is_empty(): extra += " Animations: %s." % ", ".join(anims)
		parts.append("Selected item to focus on: %s (%s).%s Its files: %s. Relations: %s." % [sel.id, sel.name, extra, JSON.stringify(sel.files), JSON.stringify(sel.relations)])
	return "\n".join(parts)

static func _load_image_from_overlay(dirs: Dictionary, upper_dir: String, rel: String) -> Dictionary:
	var clean := rel.strip_edges().trim_prefix("/work/").trim_prefix("./")
	if clean.begins_with(".grove_ref/"):
		var rr := BoxIO.read_verified_image(dirs.chat_ref, clean.substr(11))
		if not rr.ok: return rr
		return {"ok": true, "root": str(dirs.chat_ref), "rel": rr.rel, "abs": rr.abs, "width": rr.width, "height": rr.height, "image": {"mime_type": rr.mime_type, "data": Marshalls.raw_to_base64(rr.bytes), "label": "Reference picture: .grove_ref/" + rr.rel}}
	for root_dir in [upper_dir, str(dirs.game)]:
		var chk := BoxIO.safe_rel_path(root_dir, clean)
		if not chk.ok: return chk
		if BoxIO.is_symlink(str(chk.abs)):
			return {"ok": false, "error": "Refused symlink picture in /work: %s" % clean}
		if BoxIO.is_regular_non_symlink(str(chk.abs)):
			var vr := BoxIO.read_verified_image(root_dir, clean)
			if not vr.ok: return vr
			return {"ok": true, "root": root_dir, "rel": vr.rel, "abs": vr.abs, "bytes": vr.bytes, "width": vr.width, "height": vr.height, "image": {"mime_type": vr.mime_type, "data": Marshalls.raw_to_base64(vr.bytes), "label": "Image from /work: " + vr.rel}}
	return {"ok": false, "error": "Picture not found or not a regular image in /work: %s" % clean}

static func _write_work_file(upper_dir: String, rel: String, content: String) -> Dictionary:
	var clean := rel.strip_edges().trim_prefix("/work/").trim_prefix("./")
	var top := clean.get_slice("/", 0)
	if top in Sandbox.IGNORED_TOP:
		return {"ok": false, "error": "Skipped %s: Grove manages %s/." % [clean, top]}
	return BoxIO.write_regular_text(upper_dir, clean, content)

static func _run_sandbox_cmd(host: Node, dirs: Dictionary, overlay: Dictionary, raw_cmd: Array, state: Dictionary, ctx: Dictionary, timeout_ms: int = -1) -> Dictionary:
	if raw_cmd.is_empty(): return {"ok": false, "exit_code": -1, "error": "Empty argv.", "output": ""}
	state.cmd_seq = int(state.cmd_seq) + 1
	var argv := []
	for tok in raw_cmd: argv.append(str(tok))
	var prog := str(argv[0])
	var is_headless_godot: bool = (prog in ["godot", "godot4"]) and ("--headless" in argv)
	var is_pure_read: bool = prog in ["cat", "ls", "head", "tail", "grep", "find", "wc", "stat", "echo", "/bin/echo", "/usr/bin/echo"]
	var wsock := ""
	if not is_headless_godot and not is_pure_read:
		wsock = await state.ensure_display.call()
		if _is_cancelled(ctx.cancelled):
			return {"ok": false, "exit_code": -1, "cancelled": true, "error": "Stopped by user.", "output": ""}
	var log_name := "cmd_%03d.log" % int(state.cmd_seq)
	var eff_timeout := timeout_ms if timeout_ms > 0 else int(ctx.get("default_run_timeout_ms", DEFAULT_RUN_TIMEOUT_S * 1000))
	if ctx.notify.is_valid(): ctx.notify.call("Running %s..." % " ".join(argv.slice(0, 4)))
	var importer: Dictionary = state.get("importer", {})
	var run_opts := {
		"argv": argv, "base_dir": dirs.game, "overlay_upper": overlay.upper, "overlay_work": overlay.work,
		"logs_ro_dir": ctx.logs_dir, "ref_ro_dir": dirs.chat_ref,
		"wayland_socket": wsock, "gpu": not wsock.is_empty(),
		"internet": ctx.want_internet, "pasta_bin": ctx.pasta_bin, "nft_bin": ctx.nft_bin,
		"log_path": str(ctx.logs_dir).path_join(log_name), "log_rel": ".grove_logs/" + log_name,
		"timeout_ms": eff_timeout, "cancelled": ctx.cancelled, "bwrap_bin": ctx.bwrap_bin,
		"import_dir": str(importer.get("dir", ""))
	}
	if not wsock.is_empty():
		run_opts.shader_cache_dir = dirs.shader_cache
		run_opts.game_title = _game_title(dirs, overlay)
	var rr := await Sandbox.run_command(host, run_opts)
	if not rr.get("cancelled", false):
		Fetch.record_command_if_download(dirs.downloads, argv, int(rr.exit_code))
	if rr.get("disk_full", false): WarmImport.close(importer)
	elif state.has("importer") and "--import" in " ".join(argv): await WarmImport.open(host, importer, dirs, overlay, ctx.cancelled)
	return rr

static func _game_title(dirs: Dictionary, overlay: Dictionary) -> String:
	for root_dir in [overlay.upper, dirs.game]:
		var project := BoxIO.read_regular_text(str(root_dir), "project.godot")
		if project.ok: return Index._parse_project_godot(project.text).title
	return ""

static func is_retryable_reply(reply: Dictionary) -> bool:
	if not reply is Dictionary or not reply.has("error"): return false
	return Store.is_retryable(reply) or reply.get("retryable") == true or reply.has("partial") or reply.get("incomplete") == true

# Policy or safety refusal from any provider (OpenAI invalid_prompt / usage policy,
# Claude refusal / content filtering policy, Gemini safety / prohibited content):
# never resent automatically and never reworded.
static func _is_policy_refusal(reply: Dictionary) -> bool:
	if not reply is Dictionary or not reply.has("error"): return false
	if bool(reply.get("refused", false)) or bool(reply.get("policy_refusal", false)): return true
	if str(reply.get("code", "")).to_lower() in ["invalid_prompt", "content_policy_violation", "policy_violation", "safety_violation", "moderation_blocked", "content_filter"]:
		return true
	var info := "%s %s" % [str(reply.get("detail", "")), str(reply.get("error", ""))]
	return RegEx.create_from_string("(?i)usage policy|content filtering policy|content policy|safety policy|safety filter|policy violation|flagged as potentially violating|prohibited_content|blocked by safety").search(info) != null

# Pause the build on a policy/safety refusal: keep every file and conversation entry,
# never resend, and show the provider's own message verbatim in chat.
static func _pause_for_refusal(project_dir: String, dirs: Dictionary, overlay: Dictionary, selected_item: String, runtime_items: Array, shown_for_user: Array, last_message: String, step_count: int, on_chat: Callable, provider_msg: String, selected_context: Dictionary = {}) -> Dictionary:
	var end_idx := Index.index_project(dirs.game, overlay.upper, runtime_items)
	append_chat(project_dir, {"role": "status", "step": step_count, "item": selected_item, "refusal": true, "text": provider_msg, "display_text": provider_msg})
	if on_chat.is_valid(): on_chat.call()
	return {
		"ok": false, "paused_refusal": true, "refused": true, "cancelled": false,
		"error": provider_msg, "message": last_message,
		"images": shown_for_user, "diff": diff_overlay(project_dir, overlay, selected_item, end_idx, selected_context),
		"index": end_idx, "downloads": Fetch.load_ledger(dirs.downloads), "steps": step_count,
		"venice_usage": summarize_venice_usage(load_chat(project_dir))
	}

# Only a refused sign-in, a used-up plan, an explicit refusal, or missing local setup ends a build.
static func _is_fatal_stop(reply: Dictionary) -> bool:
	if not reply is Dictionary or not reply.has("error"): return false
	if Store.is_retryable(reply) or reply.get("retryable") == true: return false
	if bool(reply.get("refused", false)): return true
	var status := int(reply.get("http_status", 0))
	if status in [401, 402, 403, 429]: return true
	if is_retryable_reply(reply): return false
	var msg := str(reply.get("error", "")).to_lower()
	return ("sign in" in msg or "connect a chatgpt plan" in msg or "api key" in msg or "venice_api_key" in msg or "usage limit" in msg or "credit balance" in msg or "insufficient usd" in msg or "spend limit" in msg or "insufficient_quota" in msg or "declined" in msg or "bubblewrap" in msg)

static func _wait_for_retry(host: Node, seconds: int, reason: String, cancelled: Callable, notify: Callable, wait_fn: Callable = Callable()) -> bool:
	if _is_cancelled(cancelled): return false
	if wait_fn.is_valid(): return bool(await wait_fn.call(seconds, reason))
	if seconds <= 0:
		if host and host.is_inside_tree(): await host.get_tree().process_frame
		return not _is_cancelled(cancelled)
	var deadline := Time.get_ticks_msec() + seconds * 1000
	var shown := -1
	while true:
		if _is_cancelled(cancelled): return false
		var left_ms := deadline - Time.get_ticks_msec()
		if left_ms <= 0: break
		var left_s := ceili(float(left_ms) / 1000.0)
		if left_s != shown:
			shown = left_s
			if notify.is_valid(): notify.call("%s Retrying in %d s..." % [reason, left_s])
		if host and host.is_inside_tree():
			if DisplayServer.get_name() == "headless": OS.delay_msec(20)
			await host.get_tree().process_frame
		else:
			OS.delay_msec(20)
	return not _is_cancelled(cancelled)

static func _finish_early(project_dir: String, dirs: Dictionary, overlay: Dictionary, selected_item: String, runtime_items: Array, shown_for_user: Array, last_message: String, step_count: int, on_chat: Callable, was_cancelled: bool, err_text: String, selected_context: Dictionary = {}) -> Dictionary:
	var end_idx := Index.index_project(dirs.game, overlay.upper, runtime_items)
	var notice := ("Stopped by user. Everything built so far is kept in unapplied changes." if was_cancelled else ("Stopped: %s Everything built so far is kept in unapplied changes." % err_text))
	append_chat(project_dir, {"role": "status", "step": step_count, "item": selected_item, "text": notice, "display_text": notice})
	if on_chat.is_valid(): on_chat.call()
	return {
		"ok": false, "cancelled": was_cancelled, "error": err_text, "message": last_message,
		"images": shown_for_user, "diff": diff_overlay(project_dir, overlay, selected_item, end_idx, selected_context),
		"index": end_idx, "downloads": Fetch.load_ledger(dirs.downloads), "steps": step_count,
		"venice_usage": summarize_venice_usage(load_chat(project_dir))
	}

static func _fmt_int(n: int) -> String:
	var s := str(absi(n))
	var out := ""
	for i in s.length():
		if i > 0 and (s.length() - i) % 3 == 0: out += ","
		out += s[i]
	return ("-" + out) if n < 0 else out

static func _fmt_usd(usd: float) -> String:
	if usd <= 0.0: return "$0.00"
	if usd < 0.01: return "$%.4f" % usd
	if usd < 0.10: return "$%.3f" % usd
	return "$%.2f" % usd

static func _add_venice_row(acc: Dictionary, prov: String, usage: Variant, cost: Variant) -> void:
	if prov != "venice": return
	if usage is Dictionary and (int(usage.get("input_tokens", 0)) > 0 or int(usage.get("output_tokens", 0)) > 0):
		acc.calls = int(acc.calls) + 1
		acc.input_tokens = int(acc.input_tokens) + int(usage.get("input_tokens", 0))
		acc.cached_input_tokens = int(acc.cached_input_tokens) + int(usage.get("cached_input_tokens", 0))
		acc.output_tokens = int(acc.output_tokens) + int(usage.get("output_tokens", 0))
		acc.has_venice = true
	if cost is Dictionary:
		var c := float(cost.get("total_usd", float(cost.get("usd", 0.0)) + float(cost.get("diem", 0.0))))
		if c > 0.0:
			acc.cost_usd = float(acc.cost_usd) + c
			acc.has_venice = true

# Cumulative Venice token usage and approximate USD cost across this project
# (preserving totals carried across compaction rows in thread.jsonl).
static func summarize_venice_usage(rows: Array) -> Dictionary:
	var acc := {"calls": 0, "input_tokens": 0, "cached_input_tokens": 0, "output_tokens": 0, "total_tokens": 0, "cost_usd": 0.0, "has_venice": false}
	for row in rows:
		if not row is Dictionary: continue
		var prior = row.get("prior_venice_usage")
		if prior is Dictionary and bool(prior.get("has_venice", false)):
			acc.calls = int(acc.calls) + int(prior.get("calls", 0))
			acc.input_tokens = int(acc.input_tokens) + int(prior.get("input_tokens", 0))
			acc.cached_input_tokens = int(acc.cached_input_tokens) + int(prior.get("cached_input_tokens", 0))
			acc.output_tokens = int(acc.output_tokens) + int(prior.get("output_tokens", 0))
			acc.cost_usd = float(acc.cost_usd) + float(prior.get("cost_usd", 0.0))
			acc.has_venice = true
		_add_venice_row(acc, str(row.get("provider", "")), row.get("usage"), row.get("cost"))
	acc.total_tokens = int(acc.input_tokens) + int(acc.output_tokens)
	return acc

static func format_venice_usage(u: Dictionary) -> String:
	var inp := int(u.get("input_tokens", 0))
	var cached := int(u.get("cached_input_tokens", 0))
	var outp := int(u.get("output_tokens", 0))
	var tot := int(u.get("total_tokens", inp + outp))
	var usd := float(u.get("cost_usd", 0.0))
	if tot <= 0 and usd <= 0.0:
		return "Venice project total: 0 tok · ~$0.00"
	var breakdown := "%s in" % _fmt_int(inp)
	if cached > 0: breakdown += ", %s cached" % _fmt_int(cached)
	breakdown += ", %s out" % _fmt_int(outp)
	return "Venice project total: %s tok (%s) · ~%s" % [_fmt_int(tot), breakdown, _fmt_usd(usd)]

# One error result for every tool call that has no matching entry in results, so
# providers never receive an unanswered function_call/tool_use.
static func _missing_results(tool_calls: Array, results: Array, note: String) -> Array:
	var answered := {}
	for res in results:
		if res is Dictionary: answered[str(res.get("call_id", ""))] = true
	var out := []
	for tc in tool_calls:
		if tc is Dictionary and not answered.has(str(tc.get("id", ""))):
			out.append({"call_id": str(tc.get("id", "")), "name": str(tc.get("name", "")), "is_error": true, "output": note})
	return out

# Build provider-ready turns from thread.jsonl: starts at the latest compaction
# row if present, keeps native assistant raw_items (reasoning/signatures + tool
# calls) UNCHANGED, answers every tool call, keeps reference pictures on user
# turns always, and attaches up to MAX_CONTEXT_IMAGES newest tool images (every
# picture left out is named in the text next to it).
static func _build_wire_turns(rows: Array, fallback_extra_images: Array = []) -> Array:
	var start_idx := 0
	for i in rows.size():
		if rows[i] is Dictionary and str(rows[i].get("role", "")) == "compaction":
			start_idx = i
	var active_rows: Array = rows.slice(start_idx) if start_idx > 0 else rows

	var total_work_imgs := 0
	for row in active_rows:
		if not row is Dictionary or str(row.get("role", "")) != "tool_results": continue
		for res in row.get("results", []):
			if not res is Dictionary: continue
			for ref in res.get("image_refs", []):
				if ref is Dictionary and ref.has("root") and ref.has("rel"):
					total_work_imgs += 1
	var keep_from := maxi(0, total_work_imgs - MAX_CONTEXT_IMAGES)
	var work_img_idx := 0

	var turns := []
	var used_fallback := false
	var pending_calls := []
	for row in active_rows:
		if not row is Dictionary: continue
		var role := str(row.get("role", ""))
		if role == "status": continue
		if role != "tool_results" and not pending_calls.is_empty():
			turns.append({"role": "tool_results", "results": _missing_results(pending_calls, [], UNANSWERED_CALL)})
			pending_calls = []
		if role == "compaction":
			var c := {"role": "compaction", "provider": str(row.get("provider", "")), "text": str(row.get("text", ""))}
			if row.get("raw_items") is Array and not row.raw_items.is_empty(): c.raw_items = row.raw_items
			turns.append(c)
		elif role == "user":
			var imgs := []
			var notes := []
			var seen := {}
			for ref in row.get("image_refs", []):
				if not (ref is Dictionary and ref.has("root") and ref.has("rel")): continue
				var key := str(ref.root) + "::" + str(ref.rel)
				if seen.has(key): continue
				var vr := BoxIO.read_model_image(str(ref.root), str(ref.rel))
				if vr.ok:
					seen[key] = true
					imgs.append({"mime_type": vr.mime_type, "data": vr.data, "label": str(ref.get("label", ref.rel))})
				else:
					notes.append("[Picture not sent: %s could not be read.]" % str(ref.get("label", ref.rel)))
			if not used_fallback and not fallback_extra_images.is_empty():
				used_fallback = true
				imgs.append_array(fallback_extra_images)
			var u := {"role": "user", "text": "\n".join([str(row.get("text", ""))] + notes)}
			if not notes.is_empty(): u.picture_notes = notes
			if not imgs.is_empty(): u.images = imgs
			turns.append(u)
		elif role == "assistant":
			var a := {"role": "assistant", "provider": str(row.get("provider", "")), "text": str(row.get("text", ""))}
			if not str(row.get("model", "")).is_empty(): a.model = str(row.model)
			if row.get("raw_items") is Array and not row.raw_items.is_empty(): a.raw_items = row.raw_items
			if row.get("tool_calls") is Array and not row.tool_calls.is_empty():
				a.tool_calls = row.tool_calls
				pending_calls = row.tool_calls
			turns.append(a)
		elif role == "tool_results":
			var out_results := []
			for res in row.get("results", []):
				if not res is Dictionary: continue
				var r_imgs := []
				var notes := []
				for ref in res.get("image_refs", []):
					if not (ref is Dictionary and ref.has("root") and ref.has("rel")): continue
					var cur_idx := work_img_idx
					work_img_idx += 1
					var lbl := str(ref.get("label", ref.rel))
					if cur_idx < keep_from:
						notes.append("[Picture not sent: %s. Only the newest %d tool pictures are included; call view_images again (at most %d at a time) to see it.]" % [lbl, MAX_CONTEXT_IMAGES, MAX_CONTEXT_IMAGES])
						continue
					var vr := BoxIO.read_model_image(str(ref.root), str(ref.rel))
					if vr.ok:
						r_imgs.append({"mime_type": vr.mime_type, "data": vr.data, "label": lbl})
					else:
						notes.append("[Picture not sent: %s could not be read.]" % lbl)
				var rec := {"call_id": str(res.get("call_id", "")), "name": str(res.get("name", "")), "output": "\n".join([str(res.get("output", ""))] + notes), "is_error": bool(res.get("is_error", false))}
				if not notes.is_empty(): rec.picture_notes = notes
				if not r_imgs.is_empty(): rec.images = r_imgs
				out_results.append(rec)
			out_results.append_array(_missing_results(pending_calls, out_results, UNANSWERED_CALL))
			pending_calls = []
			if not out_results.is_empty():
				turns.append({"role": "tool_results", "results": out_results})
	if not pending_calls.is_empty():
		turns.append({"role": "tool_results", "results": _missing_results(pending_calls, [], UNANSWERED_CALL)})
	return turns

static func _is_context_too_long(reply: Dictionary) -> bool:
	if bool(reply.get("context_too_long", false)): return true
	var info := "%s %s %s" % [str(reply.get("code", "")), str(reply.get("detail", "")), str(reply.get("error", ""))]
	return RegEx.create_from_string("(?i)context[_ ]length[_ ]exceeded|too[_ ]many[_ ]tokens|exceeds the model'?s maximum context|maximum context length|prompt is too long|input is too long|too many tokens|token count exceeds|exceeds the maximum number of tokens|input token count|context window").search(info) != null

static func _default_context_limit(provider: String) -> int:
	if provider in ["gemini", "venice"]: return 1000000
	return DEFAULT_CONTEXT_TOKENS

# Split thread.jsonl into older vs recent turns along atomic turn boundaries so
# compaction NEVER cuts between an assistant tool call and its tool_results.
static func _split_for_compaction(rows: Array, keep_recent: int = KEEP_RECENT_GROUPS) -> Dictionary:
	var orig_text := ""
	var orig_display := ""
	var orig_refs := []
	var seen_refs := {}
	var work := []
	for row in rows:
		if not row is Dictionary: continue
		var role := str(row.get("role", ""))
		if role == "status": continue
		if orig_text.is_empty():
			if not str(row.get("orig_text", "")).is_empty():
				orig_text = str(row.orig_text)
				orig_display = str(row.get("orig_display", orig_text))
			elif role == "user":
				orig_text = str(row.get("display_text", row.get("text", "")))
				orig_display = orig_text
		for ref in row.get("image_refs", []):
			if ref is Dictionary and str(ref.get("kind", "")) == "reference" and ref.has("root") and ref.has("rel"):
				var rk := str(ref.root) + "::" + str(ref.rel)
				if not seen_refs.has(rk):
					seen_refs[rk] = true
					orig_refs.append(ref)
		work.append(row)

	var groups := []
	var i := 0
	while i < work.size():
		var cur: Dictionary = work[i]
		if str(cur.get("role", "")) == "assistant" and i + 1 < work.size() and str(work[i + 1].get("role", "")) == "tool_results":
			groups.append([cur, work[i + 1]])
			i += 2
		else:
			groups.append([cur])
			i += 1
	if groups.size() <= 1:
		return {"can_compact": false}
	var keep_g := clampi(keep_recent, 1, groups.size() - 1)
	var split_g := groups.size() - keep_g
	var older := []
	var has_history := false
	for gi in split_g:
		for r in groups[gi]:
			older.append(r)
			if str(r.get("role", "")) in ["assistant", "compaction", "tool_results"]:
				has_history = true
	if not has_history:
		return {"can_compact": false}
	var recent := []
	for gi in range(split_g, groups.size()):
		for r in groups[gi]:
			recent.append(r)
	return {
		"can_compact": true, "older": older, "recent": recent,
		"orig_text": orig_text, "orig_display": orig_display, "orig_refs": orig_refs
	}

static func _compact_native_chat(project_dir: String, caller: Callable, compact_fn: Callable, sys_prompt: String, ctx: Dictionary, keep_recent: int = KEEP_RECENT_GROUPS) -> bool:
	var rows := load_chat(project_dir)
	var split := _split_for_compaction(rows, keep_recent)
	if not bool(split.get("can_compact", false)): return false
	if ctx.notify.is_valid(): ctx.notify.call("Compacting earlier conversation steps...")
	var older_wire := _build_wire_turns(split.older)
	if older_wire.is_empty(): return false
	var cur_idx := Index.index_project(ctx.dirs.game, ctx.overlay.upper)
	var prior_venice := summarize_venice_usage(split.older)
	var orig_text: String = str(split.orig_text)
	var orig_display: String = str(split.orig_display)
	var orig_user_row := {
		"role": "user", "orig_prompt": true, "item": ctx.selected_item,
		"orig_text": orig_text, "orig_display": orig_display,
		"text": orig_text + "\n\nCurrent workspace state:\n" + _workspace_snapshot(cur_idx, ctx.selected_item, ctx.get("selected_context", {})),
		"display_text": orig_display, "image_refs": split.orig_refs,
		"at": Time.get_datetime_string_from_system(true, true) + "Z"
	}

	# 1) Try provider-native compaction first (OpenAI /responses/compact or Claude compact-2026-09-04).
	if compact_fn.is_valid():
		var cr: Dictionary = await compact_fn.call(sys_prompt, older_wire, TOOLS)
		if _is_cancelled(ctx.cancelled): return false
		if cr.get("ok", false) and cr.get("raw_items") is Array and not cr.raw_items.is_empty():
			var c_row := {
				"role": "compaction", "summary": true,
				"provider": str(cr.get("provider", "")),
				"raw_items": cr.raw_items,
				"text": str(cr.get("summary", "Compacted earlier conversation.")),
				"display_text": "Compacted %d earlier conversation entries." % split.older.size(),
				"orig_text": orig_text, "orig_display": orig_display,
				"image_refs": split.orig_refs,
				"at": Time.get_datetime_string_from_system(true, true) + "Z"
			}
			if prior_venice.has_venice: c_row.prior_venice_usage = prior_venice
			var compacted := [c_row, orig_user_row]
			compacted.append_array(split.recent)
			save_chat(project_dir, compacted)
			if ctx.on_chat.is_valid(): ctx.on_chat.call()
			return true

	# 2) Fallback: ask the model itself to write a working summary and continue
	# with original prompt + reference pictures + summary + newest complete steps.
	var sum_wire := older_wire.duplicate()
	sum_wire.append({"role": "user", "text": SUMMARY_PROMPT})
	var sum_reply: Dictionary = await caller.call(sys_prompt, sum_wire, [])
	if _is_cancelled(ctx.cancelled): return false
	if sum_reply.has("error") and _is_context_too_long(sum_reply) and split.older.size() > 2:
		# Older slice itself exceeded context window: summarize its newer half along an atomic boundary.
		var half_split := _split_for_compaction(split.older, maxi(1, int(split.older.size() / 4)))
		var sub_older: Array = half_split.recent if bool(half_split.get("can_compact", false)) else split.older.slice(int(split.older.size() / 2))
		while not sub_older.is_empty() and str(sub_older[0].get("role", "")) == "tool_results":
			sub_older.pop_front()
		if not sub_older.is_empty():
			var retry_wire := _build_wire_turns(sub_older)
			retry_wire.append({"role": "user", "text": SUMMARY_PROMPT})
			sum_reply = await caller.call(sys_prompt, retry_wire, [])
			if _is_cancelled(ctx.cancelled): return false
	if sum_reply.has("error"): return false
	var sum_text := _visible_reply_text(sum_reply)
	if sum_text.is_empty(): return false
	_add_venice_row(prior_venice, str(sum_reply.get("provider", "")), sum_reply.get("usage"), sum_reply.get("cost"))
	prior_venice.total_tokens = int(prior_venice.input_tokens) + int(prior_venice.output_tokens)
	var sum_row := {
		"role": "assistant", "summary": true, "provider": "",
		"text": sum_text, "display_text": sum_text,
		"at": Time.get_datetime_string_from_system(true, true) + "Z"
	}
	if prior_venice.has_venice: sum_row.prior_venice_usage = prior_venice
	var compacted := [orig_user_row, sum_row]
	if not split.recent.is_empty() and str(split.recent[0].get("role", "")) == "assistant":
		compacted.append({
			"role": "user", "text": "Continue from your summary and recent steps below.",
			"display_text": "", "at": Time.get_datetime_string_from_system(true, true) + "Z"
		})
	compacted.append_array(split.recent)
	save_chat(project_dir, compacted)
	if ctx.on_chat.is_valid(): ctx.on_chat.call()
	return true

# Replace the newest tool_results payload in thread.jsonl after an HTTP 400 so
# the conversation is never poisoned, tell the model what was refused, and let
# the loop try once before giving up.
static func _replace_newest_tool_result_on_400(project_dir: String, why: String) -> bool:
	var rows := load_chat(project_dir)
	var target_idx := -1
	for i in range(rows.size() - 1, -1, -1):
		if not rows[i] is Dictionary: continue
		var role := str(rows[i].get("role", ""))
		if role == "status": continue
		if role == "tool_results":
			target_idx = i
		break
	if target_idx < 0 or bool(rows[target_idx].get("_replaced_400", false)):
		return false
	var log_re := RegEx.create_from_string("\\.grove_logs/[A-Za-z0-9._-]+")
	var row: Dictionary = rows[target_idx]
	var new_results := []
	for res in row.get("results", []):
		if not res is Dictionary: continue
		var orig_out := str(res.get("output", ""))
		var lm := log_re.search(orig_out)
		var file_hint := (" (" + lm.get_string() + ")") if lm != null else ""
		new_results.append({
			"call_id": str(res.get("call_id", "")),
			"name": str(res.get("name", "")),
			"is_error": true,
			"output": "Output could not be sent, see file%s. The provider refused the request (HTTP 400: %s). Adjust your input and continue." % [file_hint, why]
		})
	row.results = new_results
	row._replaced_400 = true
	rows[target_idx] = row
	save_chat(project_dir, rows)
	return true

static func _visible_reply_text(reply: Dictionary) -> String:
	var parts := PackedStringArray()
	if reply.get("messages") is Array:
		for m in reply.messages:
			var t := (str(m.get("text", "")) if m is Dictionary else str(m)).strip_edges()
			if not t.is_empty(): parts.append(t)
	elif not str(reply.get("raw", "")).strip_edges().is_empty():
		parts.append(str(reply.raw).strip_edges())
	return "\n\n".join(parts)

# --- Local-model text-form adapter (for Ollama / GGUF models without native tools) ---

static func parse_reply(raw: String) -> Dictionary:
	var files := {}
	var actions := {}
	var prose_lines := PackedStringArray()
	var errors := []
	var lines := raw.replace("\r\n", "\n").split("\n")
	var i := 0
	var re_file := RegEx.create_from_string("^===\\s*FILE:\\s*(.+?)\\s*===\\s*$")
	var re_end_file := RegEx.create_from_string("^===\\s*END\\s+FILE\\s*===\\s*$")
	var re_actions := RegEx.create_from_string("^===\\s*ACTIONS\\s*===\\s*$")
	var re_end_actions := RegEx.create_from_string("^===\\s*END\\s+ACTIONS\\s*===\\s*$")
	while i < lines.size():
		var line := lines[i]
		var mf := re_file.search(line)
		if mf:
			var path := mf.get_string(1).strip_edges()
			i += 1
			var body := PackedStringArray()
			var closed := false
			while i < lines.size():
				if re_end_file.search(lines[i]): closed = true; i += 1; break
				body.append(lines[i]); i += 1
			if not closed: errors.append("Unclosed FILE block for %s (missing === END FILE ===)." % path)
			else: files[path] = "\n".join(body) + ("\n" if not body.is_empty() else "")
			continue
		if re_actions.search(line):
			i += 1
			var body := PackedStringArray()
			var closed := false
			while i < lines.size():
				if re_end_actions.search(lines[i]): closed = true; i += 1; break
				body.append(lines[i]); i += 1
			if not closed:
				errors.append("Unclosed ACTIONS block (missing === END ACTIONS ===).")
			else:
				var json_str := "\n".join(body).strip_edges()
				if json_str.begins_with("```"):
					json_str = json_str.trim_prefix("```json").trim_prefix("```").trim_suffix("```").strip_edges()
				if not json_str.is_empty():
					var j := JSON.new()
					if j.parse(json_str) != OK or not j.data is Dictionary:
						errors.append("Invalid JSON in ACTIONS block at line %d: %s" % [j.get_error_line(), j.get_error_message()])
					else:
						actions = j.data
			continue
		prose_lines.append(line)
		i += 1
	return {"message": "\n".join(prose_lines).strip_edges(), "files": files, "actions": actions, "errors": errors}

static func _format_transcript(rows: Array) -> String:
	if rows.is_empty(): return ""
	var lines := PackedStringArray(["Conversation and working history:"])
	for row in rows:
		if not row is Dictionary: continue
		var role := str(row.get("role", "user"))
		if role == "tool_results":
			var tr_lines := PackedStringArray()
			for r in row.get("results", []):
				if r is Dictionary: tr_lines.append("[%s] %s" % [str(r.get("name", "tool")), str(r.get("output", ""))])
			lines.append("[Work result]\n" + "\n".join(tr_lines))
			continue
		var who := "Summary (written by model)" if bool(row.get("summary", false)) else (
			"User" if role == "user" else ("Assistant" if role == "assistant" else "Grove"))
		var tag := (" [on " + str(row.item) + "]") if not str(row.get("item", "")).is_empty() else ""
		lines.append("[%s%s]\n%s" % [who, tag, str(row.get("text", ""))])
	return "\n\n".join(lines)

static func _reply_messages(reply: Dictionary) -> Array:
	var out := []
	var has_final := false
	if reply.get("messages") is Array:
		for m in reply.messages:
			if m is Dictionary:
				var txt := str(m.get("text", "")).strip_edges()
				if txt.is_empty(): continue
				if str(m.get("phase", "")) != "commentary": has_final = true
				out.append({"phase": str(m.get("phase", "")), "text": txt})
			elif m is String and not m.strip_edges().is_empty():
				has_final = true
				out.append({"phase": "", "text": m.strip_edges()})
	var raw := str(reply.get("raw", "")).strip_edges()
	if not raw.is_empty() and not has_final: out.append({"phase": "", "text": raw})
	return out

static func _maybe_compact_text_chat(project_dir: String, ask_fn: Callable, max_chars: int, notify: Callable, cancelled: Callable, rows: Array) -> Array:
	if _is_cancelled(cancelled) or rows.size() <= KEEP_RECENT_TURNS + 1: return rows
	var full := _format_transcript(rows)
	if full.length() <= max_chars: return rows
	var split_at := rows.size() - KEEP_RECENT_TURNS
	var older := rows.slice(0, split_at)
	var recent := rows.slice(split_at)
	if notify.is_valid(): notify.call("Conversation is long; asking model to write a working summary...")
	var sum_prompt := "The working conversation has grown long (%d chars). Write a concise working summary of earlier turns (your plan, files created/modified, findings, user preferences, and open issues). This replaces those turns while keeping the latest %d entries verbatim.\n\n%s" % [full.length(), recent.size(), _format_transcript(older)]
	var reply: Dictionary = await ask_fn.call(SYSTEM_PROMPT, sum_prompt, [])
	if _is_cancelled(cancelled) or reply.has("error"): return rows
	var sum_parts := PackedStringArray()
	for m in _reply_messages(reply): sum_parts.append(str(m.text))
	var sum_text := "\n\n".join(sum_parts).strip_edges()
	if sum_text.is_empty(): return rows
	var carried_refs := []
	for row in older:
		if not row is Dictionary: continue
		for ref in row.get("image_refs", []):
			if ref is Dictionary and str(ref.get("kind", "")) == "reference": carried_refs.append(ref)
	var compacted := [JSON.parse_string(ModelHTTP.json_body({
		"role": "assistant", "summary": true, "text": sum_text, "display_text": sum_text,
		"summarized_count": older.size(), "image_refs": carried_refs,
		"at": Time.get_datetime_string_from_system(true, true) + "Z"
	}))]
	compacted.append_array(recent)
	save_chat(project_dir, compacted)
	return compacted

# Translate a plain-text FILE/ACTIONS model into the same tool-call loop used by
# native-tool providers so there is only ONE orchestrator loop in Grove.
static func _make_text_adapter(project_dir: String, ask_fn: Callable, ctx: Dictionary) -> Callable:
	var dirs: Dictionary = ctx.dirs
	var overlay: Dictionary = ctx.overlay
	var seq := {"n": 0}
	return func(_sys: String, wire_turns: Array, _tools: Array) -> Dictionary:
		var rows: Array = ctx.history if ctx.has("history") else load_chat(project_dir)
		ctx.history = await _maybe_compact_text_chat(project_dir, ask_fn, ctx.max_ctx, ctx.notify, ctx.cancelled, rows)
		rows = ctx.history
		if _is_cancelled(ctx.cancelled): return {"error": "Stopped by user."}
		var idx := Index.index_project(dirs.game, overlay.upper)
		var prompt := (GUIDE_TEMPLATE % [ctx.tools_summary, ctx.internet_note]) + "\n\n" + _workspace_snapshot(idx, ctx.selected_item, ctx.get("selected_context", {})) + "\n\n" + _format_transcript(rows)
		var imgs := []
		var notes := []
		var seen := {}
		for t in wire_turns:
			notes.append_array(t.get("picture_notes", []))
			for im in t.get("images", []):
				var k := str(im.get("label", "")) + str(im.get("data", "")).left(32)
				if not seen.has(k): seen[k] = true; imgs.append(im)
			for r in t.get("results", []):
				notes.append_array(r.get("picture_notes", []))
				for im in r.get("images", []):
					var k := str(im.get("label", "")) + str(im.get("data", "")).left(32)
					if not seen.has(k): seen[k] = true; imgs.append(im)
		if not notes.is_empty(): prompt += "\n\n" + "\n".join(notes)
		var reply: Dictionary = await ask_fn.call(SYSTEM_PROMPT, prompt, imgs)
		if reply.has("error"):
			var out_err := reply.duplicate(true)
			var salvaged_msgs := []
			for m in _reply_messages(reply):
				if str(m.phase) == "commentary": salvaged_msgs.append(str(m.text))
			var salvaged_calls := []
			var partial := str(reply.get("partial", ""))
			if not partial.is_empty():
				var pp := parse_reply(partial)
				if not pp.message.is_empty(): salvaged_msgs.append(pp.message)
				var pkeys: Array = pp.files.keys(); pkeys.sort()
				for rel in pkeys:
					seq.n += 1
					salvaged_calls.append({"id": "txt_%d" % seq.n, "name": "write_file", "arguments": {"path": rel, "content": pp.files[rel]}})
				for ferr in pp.errors:
					seq.n += 1
					salvaged_calls.append({"id": "txt_%d" % seq.n, "name": "_format_error", "arguments": {"error": str(ferr)}})
			if not salvaged_msgs.is_empty() or not salvaged_calls.is_empty():
				out_err.provider = "text"
				out_err.messages = salvaged_msgs
				out_err.tool_calls = salvaged_calls
				out_err.raw_items = [{"type": "text", "text": "\n\n".join(salvaged_msgs)}]
			return out_err
		var raw := str(reply.get("raw", ""))
		var parsed := parse_reply(raw)
		var msgs := []
		for m in _reply_messages(reply):
			if str(m.phase) == "commentary": msgs.append(str(m.text))
		if not parsed.message.is_empty(): msgs.append(parsed.message)
		var calls := []
		var fkeys: Array = parsed.files.keys(); fkeys.sort()
		for rel in fkeys:
			seq.n += 1
			calls.append({"id": "txt_%d" % seq.n, "name": "write_file", "arguments": {"path": rel, "content": parsed.files[rel]}})
		var act: Dictionary = parsed.actions
		var did_action := false
		if act.get("delete") is Array:
			for rel in act.delete:
				var sc := BoxIO.safe_rel_path(overlay.upper, str(rel))
				seq.n += 1
				if sc.ok:
					did_action = true
					calls.append({"id": "txt_%d" % seq.n, "name": "run", "arguments": {"argv": ["/usr/bin/rm", "-f", "/work/" + sc.rel]}})
				else:
					calls.append({"id": "txt_%d" % seq.n, "name": "_format_error", "arguments": {"error": "Delete refused: " + sc.error}})
		if act.get("run") is Array:
			for raw_cmd in act.run:
				if raw_cmd is Array and not raw_cmd.is_empty():
					did_action = true; seq.n += 1
					calls.append({"id": "txt_%d" % seq.n, "name": "run", "arguments": {"argv": raw_cmd}})
		if act.get("show") is Array and not act.show.is_empty():
			seq.n += 1
			calls.append({"id": "txt_%d" % seq.n, "name": "view_images", "arguments": {"paths": act.show}})
		for ferr in parsed.errors:
			did_action = true; seq.n += 1
			calls.append({"id": "txt_%d" % seq.n, "name": "_format_error", "arguments": {"error": "Format error: " + str(ferr)}})
		if not did_action:
			var ov_diff := diff_overlay(project_dir, overlay, ctx.selected_item, {}, ctx.get("selected_context", {}))
			var has_changes: bool = not parsed.files.is_empty() or not ov_diff.selected_changed.is_empty() or not ov_diff.other_changed.is_empty() or not ov_diff.deleted.is_empty() or not ov_diff.working_summary.is_empty()
			seq.n += 1
			var summary_txt: String = str(parsed.message) if not str(parsed.message).is_empty() else "\n\n".join(msgs)
			calls.append({"id": "txt_%d" % seq.n, "name": "finish", "arguments": {"summary": summary_txt, "_skip_verify": ctx.skip_auto_check or not has_changes}})
		return {"provider": "text", "raw_items": [{"type": "text", "text": "\n\n".join(msgs)}], "messages": msgs, "tool_calls": calls}

# Execute one back-and-forth turn with the model using ONE unified tool loop.
# Native-tool providers pass opts.ask_tools; local models without tools pass opts.ask.
static func run_turn(host: Node, project_dir: String, overlay: Dictionary, user_text: String, opts: Dictionary = {}) -> Dictionary:
	var error := Paths.build_error(project_dir, overlay)
	if not error.is_empty(): return {"ok": false, "unsent": true, "error": error}
	var bwrap_bin := str(opts.get("bwrap_bin", Sandbox.BWRAP))
	var av := Sandbox.available(bwrap_bin)
	if not av.ok: return {"ok": false, "unsent": true, "error": av.error}
	var dirs := layout(project_dir)
	var logs_dir: String = str(overlay.get("logs", str(overlay.dir).path_join("logs")))
	DirAccess.make_dir_recursive_absolute(logs_dir)
	var selected_item := str(opts.get("selected_item", ""))
	var selected_context: Dictionary = opts.get("selected_context", {}) if (not selected_item.is_empty() and opts.get("selected_context") is Dictionary) else {}
	var ask_tools_fn: Callable = opts.get("ask_tools", Callable())
	var ask_fn: Callable = opts.get("ask", Callable())
	if not ask_tools_fn.is_valid() and not ask_fn.is_valid():
		return {"ok": false, "unsent": true, "error": "Missing model ask callable."}
	var cancelled: Callable = opts.get("cancelled", Callable())
	var notify: Callable = opts.get("notify", Callable())
	var on_chat: Callable = opts.get("on_chat", Callable())
	var on_step: Callable = opts.get("on_step", Callable())
	var on_live: Callable = opts.get("on_live", Callable())
	var wait_fn: Callable = opts.get("wait_fn", Callable())
	var want_internet := bool(opts.get("internet", Sandbox.load_internet_enabled()))
	var pasta_bin := str(opts.get("pasta_bin", Sandbox.PASTA))
	var nft_bin := str(opts.get("nft_bin", Sandbox.NFT))
	var internet_note := "No network (Internet access is turned off in AI setup)"
	if want_internet:
		var nav := Sandbox.public_internet_available(pasta_bin, nft_bin)
		if nav.ok:
			internet_note = "Public internet allowed (pip, git, curl, web downloads, Godot HTTP work directly; host and local network are blocked; for extra Python packages use e.g. python3 -m pip install --target /work/.pylibs <pkg>)"
		else:
			internet_note = "No network (user-mode networking tools pasta/nftables are not installed; box stays offline)"

	var chat_chk := load_chat_result(project_dir)
	if not chat_chk.get("ok", false):
		return {"ok": false, "unsent": true, "error": str(chat_chk.get("error", "Could not read conversation history."))}

	var initial_img_refs := []
	var initial_extra_images := []
	var extra_notes := PackedStringArray()
	var refs := attach_reference_pictures(project_dir, opts.get("attachments", []))
	var ref_errors := ""
	for e in refs.errors:
		var ref_note := "Reference picture rejected and not sent to the model: %s" % str(e)
		extra_notes.append(ref_note)
		ref_errors += " " + ref_note
	for a in refs.attached:
		initial_img_refs.append({"kind": "reference", "root": a.root, "rel": a.rel, "label": a.label})
		extra_notes.append("Attached reference picture available read-only at .grove_ref/%s." % a.rel)
	if opts.has("sent_view") and opts.sent_view is Dictionary:
		var sv: Dictionary = opts.sent_view
		if sv.get("jpg_bytes") is PackedByteArray and not sv.jpg_bytes.is_empty():
			var cam: Dictionary = sv.get("camera", {})
			var lbl := "User's current editor view (scene=%s, frame=%s, yaw=%s, pitch=%s, target=%s)" % [
				str(sv.get("scene", "")), str(sv.get("frame", "")), str(cam.get("yaw", "")), str(cam.get("pitch", "")), str(cam.get("target", ""))]
			var wr_sv := BoxIO.write_regular_bytes(dirs.chat_views, "v_%d_%d_sent_view.jpg" % [Time.get_unix_time_from_system(), Time.get_ticks_usec()], sv.jpg_bytes)
			if wr_sv.ok: initial_img_refs.append({"root": str(dirs.chat_views), "rel": str(wr_sv.rel), "label": lbl})
			else: initial_extra_images.append({"mime_type": "image/jpeg", "data": Marshalls.raw_to_base64(sv.jpg_bytes), "label": lbl})
			extra_notes.append("User sent the editor view they are looking at: " + lbl)

	var user_display := user_text + (("\n" + "\n".join(extra_notes)) if not extra_notes.is_empty() else "")
	var history: Array = chat_chk.rows
	var ap_u := append_chat(project_dir, {
		"role": "user", "orig_text": user_display, "orig_display": user_display,
		"text": user_display, "display_text": user_display,
		"item": selected_item, "image_refs": initial_img_refs
	}, history)
	if not ap_u.get("ok", false):
		return {"ok": false, "unsent": true, "error": str(ap_u.get("error", "Could not write conversation history."))}
	if on_chat.is_valid(): on_chat.call()

	if _is_cancelled(cancelled):
		return _finish_early(project_dir, dirs, overlay, selected_item, [], [], "", 0, on_chat, true, "Stopped by user.")
	var tools_summary := str(opts.get("tools_summary", ""))
	if tools_summary.is_empty():
		var probed := await Sandbox.probe_tools(host, want_internet, pasta_bin, nft_bin, cancelled)
		if probed.get("cancelled", false) or _is_cancelled(cancelled):
			return _finish_early(project_dir, dirs, overlay, selected_item, [], [], "", 0, on_chat, true, "Stopped by user.")
		tools_summary = str(probed.get("summary", "godot, python3"))

	var disp_box := {"active": {}}
	var ensure_display := func() -> String:
		if _is_cancelled(cancelled): return ""
		var cur: Dictionary = disp_box["active"]
		if not cur.is_empty() and Sandbox.is_display_alive(cur):
			return str(cur.wayland_socket)
		if not cur.is_empty():
			Sandbox.stop_private_display(cur)
			disp_box["active"] = {}
		var started := await Sandbox.start_private_display(host, 0, cancelled)
		if _is_cancelled(cancelled):
			if not started.is_empty(): Sandbox.stop_private_display(started)
			return ""
		disp_box["active"] = started
		return str(started.wayland_socket) if started.get("ok", false) else ""
	var importer := {}
	var stop_display := func() -> void:
		WarmImport.close(importer)
		var cur: Dictionary = disp_box["active"]
		if not cur.is_empty(): Sandbox.stop_private_display(cur); disp_box["active"] = {}

	var ctx := {
		"dirs": dirs, "overlay": overlay, "logs_dir": logs_dir, "selected_item": selected_item,
		"selected_context": selected_context,
		"tools_summary": tools_summary, "internet_note": internet_note,
		"want_internet": want_internet, "pasta_bin": pasta_bin, "nft_bin": nft_bin, "bwrap_bin": bwrap_bin,
		"cancelled": cancelled, "notify": notify, "on_chat": on_chat, "on_live": on_live, "wait_fn": wait_fn,
		"ensure_display": ensure_display, "stop_display": stop_display,
		"max_ctx": int(opts.get("max_context_chars", MAX_CONTEXT_CHARS)),
		"default_run_timeout_ms": int(opts.get("default_run_timeout_ms", DEFAULT_RUN_TIMEOUT_S * 1000)),
		"verify_import_timeout_ms": int(opts.get("verify_import_timeout_ms", VERIFY_IMPORT_TIMEOUT_MS)),
		"verify_boot_timeout_ms": int(opts.get("verify_boot_timeout_ms", VERIFY_BOOT_TIMEOUT_MS)),
		"skip_auto_check": bool(opts.get("skip_auto_check", false))
	}
	ctx.history = history
	var native_tools := ask_tools_fn.is_valid()
	var compact_fn: Callable = opts.get("compact_tools", Callable())
	var caller: Callable = ask_tools_fn if native_tools else _make_text_adapter(project_dir, ask_fn, ctx)
	var shown_for_user := []
	var runtime_items := []
	var last_message := ""
	var asked_user := false
	var step_count := 0
	var retry_streak := 0
	var unknown_err_streak := 0
	var length_compact_streak := 0
	var last_input_tokens := 0
	var forced_token_limit := int(opts.get("max_context_tokens", 0))
	var provider_token_limit := int(opts.get("provider_context_limit", 0))
	var last_provider := ""
	var last_step := {}
	var cmd_state := {"cmd_seq": 0, "view_seq": 0, "ensure_display": ensure_display, "importer": importer}

	if notify.is_valid(): notify.call("Inspecting workspace..." + ref_errors)
	if on_live.is_valid(): on_live.call({"kind": "wait", "phase": "inspect", "detail": "Inspecting workspace..."})
	await BoxIO.in_background(host, _seed_imports.bind(dirs, overlay))
	var init_idx: Dictionary = opts.get("known_index", {})
	var files_key: String = await BoxIO.in_background(host, func(): return Index.files_key(Index.effective_files(dirs.game, overlay.upper)))
	if str(init_idx.get("files_key", "")) != files_key:
		init_idx = await Index.index_project_sandboxed(host, dirs.game, overlay.upper, runtime_items, {"overlay_work": overlay.work, "cancelled": cancelled, "bwrap_bin": bwrap_bin})
	if init_idx.get("cancelled", false) or _is_cancelled(cancelled):
		return _finish_early(project_dir, dirs, overlay, selected_item, runtime_items, shown_for_user, last_message, 0, on_chat, true, "Stopped by user.")

	if native_tools:
		history[-1].text = user_display + "\n\nWorkspace state:\n" + _workspace_snapshot(init_idx, selected_item, selected_context)
		var sv_u := save_chat(project_dir, history)
		if not sv_u.ok:
			return {"ok": false, "error": str(sv_u.get("error", "Could not write conversation history."))}
	var sys_prompt := TOOLS_SYSTEM_TEMPLATE % [tools_summary, internet_note]

	while true:
		if _is_cancelled(cancelled):
			stop_display.call()
			return _finish_early(project_dir, dirs, overlay, selected_item, runtime_items, shown_for_user, last_message, step_count, on_chat, true, "Stopped by user.")
		if native_tools and last_input_tokens > 0:
			var eff_limit := forced_token_limit if forced_token_limit > 0 else (provider_token_limit if provider_token_limit > 0 else DEFAULT_CONTEXT_TOKENS)
			if eff_limit > 0 and last_input_tokens >= int(float(eff_limit) * COMPACT_TRIGGER_RATIO):
				if on_live.is_valid(): on_live.call({"kind": "wait", "phase": "compact", "detail": "Compacting earlier conversation steps..."})
				if await _compact_native_chat(project_dir, caller, compact_fn, sys_prompt, ctx, KEEP_RECENT_GROUPS):
					history = load_chat(project_dir)
					ctx.history = history
					last_input_tokens = 0
				if _is_cancelled(cancelled):
					stop_display.call()
					return _finish_early(project_dir, dirs, overlay, selected_item, runtime_items, shown_for_user, last_message, step_count, on_chat, true, "Stopped by user.")
		step_count += 1
		if notify.is_valid(): notify.call("Model step %d..." % step_count)
		if on_live.is_valid(): on_live.call({"kind": "step_start", "step": step_count, "native_tools": native_tools, "rows": history})
		var wire_turns := _build_wire_turns(history, initial_extra_images)
		var reply: Dictionary = await caller.call(sys_prompt, wire_turns, TOOLS)
		# The text adapter can replace history with a summary.
		history = ctx.history
		if _is_cancelled(cancelled):
			if on_live.is_valid(): on_live.call({"kind": "step_end", "step": step_count, "finished": false, "interrupted": true})
			stop_display.call()
			return _finish_early(project_dir, dirs, overlay, selected_item, runtime_items, shown_for_user, last_message, step_count, on_chat, true, "Stopped by user.")

		if reply.has("error"):
			var err_text := str(reply.error).strip_edges()
			var why_detail := str(reply.get("detail", err_text)).strip_edges()
			# Policy or safety refusal: NEVER resend and NEVER reword — keep everything,
			# pause the build, and show the provider's own message verbatim in chat.
			if _is_policy_refusal(reply):
				if on_live.is_valid(): on_live.call({"kind": "step_end", "step": step_count, "finished": false, "interrupted": true})
				var raw_refusal := why_detail if not why_detail.is_empty() else err_text
				stop_display.call()
				return _pause_for_refusal(project_dir, dirs, overlay, selected_item, runtime_items, shown_for_user, last_message, step_count, on_chat, raw_refusal, selected_context)
			if native_tools and _is_context_too_long(reply) and length_compact_streak < 2:
				if on_live.is_valid(): on_live.call({"kind": "wait", "phase": "compact", "detail": "Compacting earlier conversation steps..."})
				length_compact_streak += 1
				var keep_g := KEEP_RECENT_GROUPS if length_compact_streak == 1 else 1
				if await _compact_native_chat(project_dir, caller, compact_fn, sys_prompt, ctx, keep_g):
					history = load_chat(project_dir)
					ctx.history = history
					if on_live.is_valid(): on_live.call({"kind": "step_end", "step": step_count, "finished": false, "interrupted": true})
					last_input_tokens = 0
					var c_note := "Conversation reached the model context limit; compacted earlier steps and continuing."
					append_chat(project_dir, {"role": "status", "step": step_count, "item": selected_item, "text": c_note, "display_text": c_note}, history)
					if on_chat.is_valid(): on_chat.call()
					continue
			if int(reply.get("http_status", 0)) == 400 or _is_context_too_long(reply):
				if on_live.is_valid(): on_live.call({"kind": "step_end", "step": step_count, "finished": false, "interrupted": true})
				if _replace_newest_tool_result_on_400(project_dir, why_detail):
					history = load_chat(project_dir)
					ctx.history = history
					var r400_note := "Provider refused the request (HTTP 400: %s). Replaced the newest tool output with a short note (see file) and retrying once." % why_detail
					append_chat(project_dir, {"role": "status", "step": step_count, "item": selected_item, "text": r400_note, "display_text": r400_note}, history)
					if on_chat.is_valid(): on_chat.call()
					continue
				stop_display.call()
				return _finish_early(project_dir, dirs, overlay, selected_item, runtime_items, shown_for_user, last_message, step_count, on_chat, false, err_text)
			if _is_fatal_stop(reply):
				if on_live.is_valid(): on_live.call({"kind": "step_end", "step": step_count, "finished": false, "interrupted": true})
				stop_display.call()
				return _finish_early(project_dir, dirs, overlay, selected_item, runtime_items, shown_for_user, last_message, step_count, on_chat, false, err_text)
			if not is_retryable_reply(reply):
				unknown_err_streak += 1
				if unknown_err_streak > MAX_UNKNOWN_RETRIES:
					if on_live.is_valid(): on_live.call({"kind": "step_end", "step": step_count, "finished": false, "interrupted": true})
					stop_display.call()
					return _finish_early(project_dir, dirs, overlay, selected_item, runtime_items, shown_for_user, last_message, step_count, on_chat, false, err_text)
			# Keep every finished item (reasoning, text, finished tool calls) from a cut reply.
			var kept_items: Array = reply.get("raw_items", []) if reply.get("raw_items") is Array else []
			var kept_calls: Array = reply.get("tool_calls", []) if reply.get("tool_calls") is Array else []
			var kept_txt := _visible_reply_text(reply)
			if on_live.is_valid(): on_live.call({"kind": "model_done", "step": step_count, "tool_calls": kept_calls, "text": kept_txt, "has_error": true})
			if not kept_txt.is_empty(): last_message = kept_txt
			if not kept_items.is_empty() or not kept_calls.is_empty():
				var cut_row := {
					"role": "assistant", "step": step_count, "item": selected_item,
					"provider": str(reply.get("provider", "")), "raw_items": kept_items,
					"tool_calls": kept_calls, "text": kept_txt, "display_text": kept_txt
				}
				if not str(reply.get("model", "")).is_empty(): cut_row.model = str(reply.model)
				if reply.get("usage") is Dictionary and not reply.usage.is_empty(): cut_row.usage = reply.usage
				if reply.get("cost") is Dictionary and not reply.cost.is_empty(): cut_row.cost = reply.cost
				append_chat(project_dir, cut_row, history)
				if on_live.is_valid(): on_live.call({"kind": "assistant_appended", "step": step_count, "rows": history})
				if not kept_calls.is_empty():
					var exec_cut := await _execute_tool_calls(host, project_dir, kept_calls, cmd_state, ctx, runtime_items, shown_for_user)
					append_chat(project_dir, {"role": "tool_results", "step": step_count, "results": exec_cut.results}, history)
					if exec_cut.cancelled:
						if on_live.is_valid(): on_live.call({"kind": "step_end", "step": step_count, "finished": false, "interrupted": true})
						stop_display.call()
						return _finish_early(project_dir, dirs, overlay, selected_item, runtime_items, shown_for_user, last_message, step_count, on_chat, true, "Stopped by user.")
					if on_step.is_valid():
						last_step = {"step": step_count, "tool_calls": kept_calls, "results": exec_cut.results, "project_dir": project_dir, "overlay": overlay, "finished": bool(exec_cut.finished)}
						await on_step.call(last_step)
					if exec_cut.finished:
						if on_live.is_valid(): on_live.call({"kind": "step_end", "step": step_count, "finished": true, "interrupted": false, "keep_assistant_row": not native_tools})
						asked_user = bool(exec_cut.asked_user)
						if not str(exec_cut.message).is_empty(): last_message = str(exec_cut.message)
						break
				elif native_tools:
					append_chat(project_dir, {"role": "user", "text": "The connection was cut before you finished. Continue from where you left off.", "display_text": ""}, history)
				retry_streak = 1
			else:
				retry_streak += 1
			var wait_s := Feedback.retry_delay(retry_streak)
			var real_calls := kept_calls.filter(func(c): return c is Dictionary and str(c.get("name", "")) != "_format_error")
			var kept_n := maxi(kept_items.size(), real_calls.size())
			var notice := ("Reply interrupted (%s). Kept %d finished item(s); waiting %d s and continuing." % [err_text, kept_n, wait_s]) if (not kept_items.is_empty() or not real_calls.is_empty()) else ("Temporary model issue (%s). Waiting %d s and trying again automatically." % [err_text, wait_s])
			if on_live.is_valid(): on_live.call({"kind": "step_end", "step": step_count, "finished": false, "interrupted": true})
			append_chat(project_dir, {"role": "status", "step": step_count, "item": selected_item, "text": notice, "display_text": notice}, history)
			if on_chat.is_valid(): on_chat.call()
			if not await _wait_for_retry(host, wait_s, err_text, cancelled, notify, wait_fn) or _is_cancelled(cancelled):
				stop_display.call()
				return _finish_early(project_dir, dirs, overlay, selected_item, runtime_items, shown_for_user, last_message, step_count, on_chat, true, "Stopped by user.")
			continue

		retry_streak = 0
		unknown_err_streak = 0
		length_compact_streak = 0
		var usage: Dictionary = reply.get("usage", {}) if reply.get("usage") is Dictionary else {}
		if int(usage.get("input_tokens", 0)) > 0:
			last_input_tokens = int(usage.get("input_tokens", 0))
		var cur_prov := str(reply.get("provider", ""))
		if int(reply.get("context_limit", 0)) > 0:
			provider_token_limit = int(reply.get("context_limit", 0))
		elif not cur_prov.is_empty() and (provider_token_limit == 0 or cur_prov != last_provider):
			provider_token_limit = _default_context_limit(cur_prov)
		if not cur_prov.is_empty(): last_provider = cur_prov
		var raw_items: Array = reply.get("raw_items", []) if reply.get("raw_items") is Array else []
		var tool_calls: Array = reply.get("tool_calls", []) if reply.get("tool_calls") is Array else []
		var vis_txt := _visible_reply_text(reply)
		if on_live.is_valid(): on_live.call({"kind": "model_done", "step": step_count, "tool_calls": tool_calls, "text": vis_txt, "has_error": false})
		if not vis_txt.is_empty(): last_message = vis_txt
		var asst_row := {
			"role": "assistant", "step": step_count, "item": selected_item,
			"provider": cur_prov, "raw_items": raw_items,
			"tool_calls": tool_calls, "text": vis_txt, "display_text": vis_txt
		}
		if not str(reply.get("model", "")).is_empty(): asst_row.model = str(reply.model)
		if not usage.is_empty(): asst_row.usage = usage
		if reply.get("cost") is Dictionary and not reply.cost.is_empty(): asst_row.cost = reply.cost
		append_chat(project_dir, asst_row, history)
		if on_live.is_valid(): on_live.call({"kind": "assistant_appended", "step": step_count, "rows": history})
		if on_chat.is_valid(): on_chat.call()

		# A reply without a tool call is NEVER an end: hand back a reminder and go on.
		if tool_calls.is_empty():
			if on_live.is_valid(): on_live.call({"kind": "step_end", "step": step_count, "finished": false, "interrupted": false})
			append_chat(project_dir, {"role": "user", "text": "You have not called finish; go on.", "display_text": ""}, history)
			continue

		var exec_res := await _execute_tool_calls(host, project_dir, tool_calls, cmd_state, ctx, runtime_items, shown_for_user)
		append_chat(project_dir, {"role": "tool_results", "step": step_count, "results": exec_res.results}, history)
		if exec_res.cancelled:
			if on_live.is_valid(): on_live.call({"kind": "step_end", "step": step_count, "finished": false, "interrupted": true})
			stop_display.call()
			return _finish_early(project_dir, dirs, overlay, selected_item, runtime_items, shown_for_user, last_message, step_count, on_chat, true, "Stopped by user.")
		if on_step.is_valid():
			last_step = {"step": step_count, "tool_calls": tool_calls, "results": exec_res.results, "project_dir": project_dir, "overlay": overlay, "finished": bool(exec_res.finished)}
			await on_step.call(last_step)
		if on_live.is_valid(): on_live.call({"kind": "step_end", "step": step_count, "finished": bool(exec_res.finished), "interrupted": false, "keep_assistant_row": bool(exec_res.finished) and not native_tools})
		if not str(exec_res.message).is_empty():
			last_message = str(exec_res.message)
			if native_tools:
				append_chat(project_dir, {"role": "status", "step": step_count, "item": selected_item, "text": last_message, "display_text": last_message}, history)
				if on_chat.is_valid(): on_chat.call()
		if exec_res.finished:
			asked_user = bool(exec_res.asked_user)
			break

	stop_display.call()
	if cmd_state.has("finish_note"):
		append_chat(project_dir, {"role": "status", "step": step_count, "item": selected_item, "text": cmd_state.finish_note, "display_text": cmd_state.finish_note}, history)
		if on_chat.is_valid(): on_chat.call()
	if _is_cancelled(cancelled):
		return _finish_early(project_dir, dirs, overlay, selected_item, runtime_items, shown_for_user, last_message, step_count, on_chat, true, "Stopped by user.")
	var changes: Dictionary = last_step.get("changes", {})
	var final_index := await Index.index_project_sandboxed(host, dirs.game, overlay.upper, runtime_items, {"overlay_work": overlay.work, "cancelled": cancelled, "bwrap_bin": bwrap_bin, "skip_boot_probe": not runtime_items.is_empty(), "changes": changes})
	if final_index.get("cancelled", false) or _is_cancelled(cancelled):
		return _finish_early(project_dir, dirs, overlay, selected_item, runtime_items, shown_for_user, last_message, step_count, on_chat, true, "Stopped by user.")
	return {
		"ok": true, "asked_user": asked_user, "message": last_message, "images": shown_for_user,
		"diff": diff_overlay(project_dir, overlay, selected_item, final_index, selected_context, changes),
		"rows": history, "selected_item": selected_item,
		"index": final_index, "downloads": Fetch.load_ledger(dirs.downloads), "steps": step_count,
		"venice_usage": summarize_venice_usage(history)
	}

static func _execute_tool_calls(host: Node, project_dir: String, tool_calls: Array, cmd_state: Dictionary, ctx: Dictionary, runtime_items: Array, shown_for_user: Array) -> Dictionary:
	var dirs: Dictionary = ctx.dirs
	var overlay: Dictionary = ctx.overlay
	var cancelled: Callable = ctx.cancelled
	var on_live: Callable = ctx.get("on_live", Callable())
	var results := []
	var finished := false
	var asked_user := false
	var end_msg := ""
	for tc in tool_calls:
		if _is_cancelled(cancelled): break
		if not tc is Dictionary: continue
		var cid := str(tc.get("id", ""))
		var name := str(tc.get("name", ""))
		var args: Dictionary = tc.get("arguments", {}) if tc.get("arguments") is Dictionary else {}
		if on_live.is_valid() and name != "_format_error":
			on_live.call({"kind": "tool_exec_start", "id": cid, "name": name, "arguments": args})
		var prev_res_count := results.size()
		if name in ["run", "write_file"]: overlay.erase("imports_ready")
		if name == "run":
			var raw_argv = args.get("argv", [])
			if not raw_argv is Array or raw_argv.is_empty():
				results.append({"call_id": cid, "name": name, "is_error": true, "output": "run requires a non-empty argv array."})
			else:
				var req_t := args.get("timeout_s")
				var run_timeout_ms := -1
				if typeof(req_t) in [TYPE_INT, TYPE_FLOAT] and int(req_t) > 0:
					run_timeout_ms = clampi(int(req_t), 1, MAX_RUN_TIMEOUT_S) * 1000
				var rr := await _run_sandbox_cmd(host, dirs, overlay, raw_argv, cmd_state, ctx, run_timeout_ms)
				var hdr := "$ %s -> exit %d%s" % [" ".join(raw_argv), int(rr.exit_code), (" (" + str(rr.error) + ")") if not rr.ok else ""]
				var body := str(rr.get("output", "")).strip_edges()
				results.append({"call_id": cid, "name": name, "is_error": not rr.ok, "output": hdr + (("\n" + body) if not body.is_empty() else "")})
		elif name == "write_file":
			var path := str(args.get("path", ""))
			var wr := _write_work_file(overlay.upper, path, str(args.get("content", "")))
			results.append({"call_id": cid, "name": name, "is_error": not wr.ok, "output": ("Wrote %s (%d bytes)." % [wr.rel, int(wr.bytes)]) if wr.ok else ("Write failed for %s: %s" % [path, str(wr.error)])})
		elif name == "view_images":
			var paths = args.get("paths", [])
			if paths is String: paths = [paths]
			if not paths is Array or paths.is_empty():
				results.append({"call_id": cid, "name": name, "is_error": true, "output": "view_images requires a non-empty paths array."})
			else:
				var img_refs := []
				var lines := PackedStringArray()
				var any_err := false
				for rel in paths:
					var im := _load_image_from_overlay(dirs, overlay.upper, str(rel))
					if im.ok:
						var ref_root := str(im.root)
						var ref_rel := str(im.rel)
						var ref_abs := str(im.abs)
						# Snapshot viewed /work pictures into chat/views/ so later edits or
						# deletions never mutate what the model saw at this step.
						if ref_root != str(dirs.chat_ref) and im.get("bytes") is PackedByteArray and not im.bytes.is_empty():
							cmd_state.view_seq = int(cmd_state.get("view_seq", 0)) + 1
							var ext := ref_rel.get_extension().to_lower()
							var stem := Index.slugify(ref_rel.get_file().get_basename()).left(32)
							var snap_name := "v_%d_%04d_%s.%s" % [Time.get_unix_time_from_system(), int(cmd_state.view_seq), stem, ext]
							var sw := BoxIO.write_regular_bytes(dirs.root, "chat/views/" + snap_name, im.bytes)
							if sw.ok:
								ref_root = str(dirs.chat_views)
								ref_rel = snap_name
								ref_abs = str(sw.abs)
						img_refs.append({"root": ref_root, "rel": ref_rel, "label": str(im.image.label)})
						shown_for_user.append({"path": ref_abs, "label": str(im.image.label)})
						lines.append("Loaded %s (%dx%d)." % [str(im.rel), int(im.width), int(im.height)])
					else:
						any_err = true
						lines.append("Failed to load %s: %s" % [str(rel), str(im.error)])
				results.append({"call_id": cid, "name": name, "is_error": any_err and img_refs.is_empty(), "output": "\n".join(lines), "image_refs": img_refs})
		elif name == "ask_user":
			var q := str(args.get("question", "")).strip_edges()
			if q.is_empty():
				results.append({"call_id": cid, "name": name, "is_error": true, "output": "ask_user requires a non-empty question."})
			else:
				results.append({"call_id": cid, "name": name, "is_error": false, "output": "Asked user; waiting for reply."})
				finished = true; asked_user = true; end_msg = q
		elif name == "finish":
			if bool(args.get("_skip_verify", false)):
				results.append({"call_id": cid, "name": name, "is_error": false, "output": "Handed result to user."})
				finished = true; end_msg = str(args.get("summary", "")).strip_edges()
			else:
				if ctx.notify.is_valid(): ctx.notify.call("Importing and starting project in sandbox...")
				var chk := await verify_project(host, project_dir, overlay, cancelled, {
					"import_timeout_ms": int(ctx.get("verify_import_timeout_ms", VERIFY_IMPORT_TIMEOUT_MS)),
					"boot_timeout_ms": int(ctx.get("verify_boot_timeout_ms", VERIFY_BOOT_TIMEOUT_MS)),
					"import_errors": cmd_state.get_or_add("import_errors", []),
					"import_dir": str(cmd_state.get("importer", {}).get("dir", ""))
				})
				if chk.get("cancelled", false):
					results.append({"call_id": cid, "name": name, "is_error": true, "output": "Stopped by user during the import and start check."})
					if on_live.is_valid(): on_live.call({"kind": "tool_exec_done", "id": cid, "name": name, "is_error": true})
					break
				if chk.get("runtime_items") is Array and not chk.runtime_items.is_empty():
					runtime_items.clear(); runtime_items.append_array(chk.runtime_items)
				if not chk.ok:
					results.append({"call_id": cid, "name": name, "is_error": true, "output": "Cannot finish yet — Godot import/boot check failed:\n%s\nFix these errors and call finish again." % "\n".join(chk.errors)})
				else:
					var seen: Dictionary = cmd_state.get_or_add("finish_errors", {})
					var unseen: Array = chk.startup_errors.filter(func(b): return not seen.has(b))
					if not unseen.is_empty():
						var listed := _list_errors(unseen)
						for b in listed.shown: seen[b] = true
						results.append({"call_id": cid, "name": name, "is_error": true, "output": "Not finished yet — Godot printed these errors while importing or starting the game:\n%s\nFix them and call finish again. Any listed here that remain will not stop the next finish; the user will see them as a note." % listed.text})
					else:
						var startup_text: String = _list_errors(chk.startup_errors).text
						var done := "Project imported and started cleanly. " if startup_text.is_empty() else "Project imported and started, with these errors noted for the user:\n%s\n" % startup_text
						if not startup_text.is_empty():
							cmd_state.finish_note = "Finished, but Godot still prints these errors while importing or starting the game:\n" + startup_text
						results.append({"call_id": cid, "name": name, "is_error": false, "output": done + "Handed result to user." + ("" if str(chk.note).is_empty() else "\nNote: Godot also printed this while closing; it did not stop the finish:\n%s" % chk.note)})
						finished = true; end_msg = str(args.get("summary", "")).strip_edges()
		elif name == "_format_error":
			results.append({"call_id": cid, "name": name, "is_error": true, "output": str(args.get("error", "Format error."))})
		else:
			results.append({"call_id": cid, "name": name, "is_error": true, "output": "Unknown tool '%s'. Available tools: run, write_file, view_images, ask_user, finish." % name})
		if on_live.is_valid() and name != "_format_error" and results.size() > prev_res_count:
			var last_r: Dictionary = results[-1]
			on_live.call({"kind": "tool_exec_done", "id": cid, "name": name, "is_error": bool(last_r.get("is_error", false))})
	if _is_cancelled(cancelled):
		results.append_array(_missing_results(tool_calls, results, "Cancelled by user before execution."))
		return {"cancelled": true, "results": results, "finished": false, "asked_user": false, "message": ""}
	return {"cancelled": false, "results": results, "finished": finished, "asked_user": asked_user, "message": end_msg}

# Refresh Godot's .godot import cache outside game/ (what the import writes to game/ is discarded)
# so read-only Play and Editor View load imported textures/models cleanly without
# ever putting .godot/ into diffs, clash checks, Apply, or Undo.
static func sync_game_imports(host: Node, project_dir: String, cancelled: Callable = Callable()) -> Dictionary:
	if _is_cancelled(cancelled): return {"ok": false, "cancelled": true, "error": "Stopped by user."}
	var dirs := layout(project_dir)
	var error := Paths.project_error(project_dir)
	if not error.is_empty(): return {"ok": false, "error": error}
	if not FileAccess.file_exists(str(dirs.game).path_join("project.godot")):
		DirAccess.remove_absolute(dirs.imports_dirty)
		return {"ok": true}
	DirAccess.make_dir_recursive_absolute(str(dirs.game).path_join(".godot"))
	DirAccess.make_dir_recursive_absolute(str(dirs.godot_cache))
	var res := await Sandbox.run_command(host, {
		"argv": ["godot", "--headless", "--path", "/work", "--import"],
		"game_ro_dir": dirs.game, "godot_cache_dir": dirs.godot_cache,
		"godot_cache_rw": true, "timeout_ms": VERIFY_IMPORT_TIMEOUT_MS, "cancelled": cancelled
	})
	if not res.get("cancelled", false) and not _is_cancelled(cancelled):
		DirAccess.remove_absolute(dirs.imports_dirty)
	return res

# Run godot --headless --import + boot check inside bwrap (with generous timeouts
# so a game that hangs in _ready() returns an error to the model instead of hanging).
static func verify_project(host: Node, project_dir: String, overlay: Dictionary, cancelled: Callable = Callable(), vopts: Dictionary = {}) -> Dictionary:
	var dirs := layout(project_dir)
	var error := Paths.build_error(project_dir, overlay)
	if not error.is_empty(): return {"ok": false, "errors": [error], "missing": [], "runtime_items": []}
	var idx: Dictionary = await BoxIO.in_background(host, Index.index_project.bind(dirs.game, overlay.upper))
	var errors := []
	if _is_cancelled(cancelled):
		return {"ok": false, "cancelled": true, "errors": ["Stopped by user."], "missing": idx.missing, "runtime_items": []}
	if not FileAccess.file_exists(str(overlay.upper).path_join("project.godot")) and not FileAccess.file_exists(str(dirs.game).path_join("project.godot")):
		return {"ok": false, "errors": ["Missing project.godot."], "missing": idx.missing, "runtime_items": []}
	var logs_dir: String = str(overlay.get("logs", str(overlay.dir).path_join("logs")))
	var imp_timeout := int(vopts.get("import_timeout_ms", VERIFY_IMPORT_TIMEOUT_MS))
	var boot_timeout := int(vopts.get("boot_timeout_ms", VERIFY_BOOT_TIMEOUT_MS))
	var imp := await Sandbox.run_command(host, {
		"argv": ["godot", "--headless", "--path", "/work", "--import"],
		"base_dir": dirs.game, "overlay_upper": overlay.upper, "overlay_work": overlay.work,
		"logs_ro_dir": logs_dir, "timeout_ms": imp_timeout, "max_inline_chars": VERIFY_OUTPUT_CHARS, "cancelled": cancelled,
		"import_dir": str(vopts.get("import_dir", ""))
	})
	if imp.get("cancelled", false) or _is_cancelled(cancelled):
		return {"ok": false, "cancelled": true, "errors": ["Stopped by user."], "missing": idx.missing, "runtime_items": []}
	var import_errors: Array = vopts.get("import_errors", [])
	var failed := _failed_imports(dirs, overlay) if not import_errors.is_empty() else []
	var unresolved := import_errors.filter(func(b): return failed.any(func(rel): return "'res://%s'" % rel in b))
	import_errors.assign(_distinct(_error_blocks(imp.output) + unresolved))
	overlay.imports_ready = imp.ok # Apply then keeps this import instead of repeating it.
	if not imp.ok:
		errors.append("Godot import failed (exit %d%s):\n%s" % [imp.exit_code, (", " + str(imp.error)) if not str(imp.get("error", "")).is_empty() else "", imp.output.right(4000)])
	# A large game's item list is longer than the output Grove keeps, so it comes back in a file.
	var out_dir := OS.get_temp_dir().path_join("grove-check-%d-%d" % [OS.get_process_id(), Time.get_ticks_usec()])
	var boot := await Sandbox.run_command(host, {
		"argv": ["godot", "--headless", "--path", "/work", "--script", "/opt/grove/helpers/check_project.gd", "--", "--out", "/home/sandbox/check.json"],
		"base_dir": dirs.game, "overlay_upper": overlay.upper, "overlay_work": overlay.work, "home_dir": out_dir,
		"logs_ro_dir": logs_dir, "timeout_ms": boot_timeout, "max_inline_chars": VERIFY_OUTPUT_CHARS, "cancelled": cancelled
	})
	var report := BoxIO.read_plain_json(out_dir, "check.json")
	Sandbox.remove_tree(out_dir)
	if boot.get("cancelled", false) or _is_cancelled(cancelled):
		return {"ok": false, "cancelled": true, "errors": ["Stopped by user."], "missing": idx.missing, "runtime_items": []}
	var rt := []
	if report.ok and report.data is Dictionary:
		if not report.data.get("ok", false): errors.append(str(report.data.get("error", "Boot check failed.")))
		if report.data.get("runtime_items") is Array: rt = report.data.runtime_items
	var notes := PackedStringArray()
	var quit_at: int = boot.output.find("GROVE_CHECK_QUIT\n")
	var startup_errors := _distinct(import_errors + _error_blocks(str(boot.output).left(quit_at if quit_at >= 0 else boot.output.length())))
	if quit_at >= 0:
		for line in boot.output.substr(quit_at).split("\n"):
			if line.begins_with("ERROR:") or line.begins_with("WARNING:"): notes.append(line)
	var said_text: String = boot.output.replace("GROVE_CHECK_QUIT\n", "")
	if not boot.ok or "SCRIPT ERROR" in said_text:
		errors.append("Project boot errors (exit %d%s):\n%s" % [boot.exit_code, (", " + str(boot.error)) if not str(boot.get("error", "")).is_empty() else "", said_text.right(4000)])
	return {"ok": errors.is_empty(), "errors": errors, "missing": idx.missing, "runtime_items": rt, "startup_errors": startup_errors, "note": "\n".join(notes).left(2000)}

# Each distinct ERROR in Godot's output with its indented detail lines.
static func _error_blocks(text: String) -> Array:
	var blocks := []
	var in_block := false
	for line in text.split("\n"):
		if line.begins_with("ERROR:"):
			blocks.append(line)
			in_block = true
		elif in_block and line.begins_with("   "): blocks[-1] += "\n" + line
		else: in_block = false
	return _distinct(blocks)

static func _distinct(blocks: Array) -> Array:
	var found := {}
	for b in blocks: found[b] = true
	return found.keys()

# As many errors as fit in one message, and which ones those are.
static func _list_errors(blocks: Array) -> Dictionary:
	var shown := []
	var text := ""
	for b in blocks:
		if not shown.is_empty() and text.length() + str(b).length() > 4000: break
		shown.append(b)
		text += ("" if text.is_empty() else "\n") + str(b).left(4000)
	if shown.size() < blocks.size(): text += "\n(%d more not shown)" % (blocks.size() - shown.size())
	return {"shown": shown, "text": text}

# Godot prints a failed import once, then only its .import file still says so.
static func _failed_imports(dirs: Dictionary, overlay: Dictionary) -> Array:
	var files := {}
	for e in Index.effective_files(dirs.game, overlay.upper): files[str(e.rel)] = str(e.root)
	return files.keys().filter(func(rel):
		var rec: String = rel + ".import"
		return files.has(rec) and "valid=false" in str(BoxIO.read_regular_text(files[rec], rec).get("text", "")))

# Split overlay changes into Selected item files vs Other changed files,
# collapsing working folders (.tools/, .pylibs/, __pycache__/...) by folder so
# helper scripts and caches are never listed one by one as game file changes.
static func diff_overlay(project_dir: String, overlay: Dictionary, selected_item: String = "", idx_override: Dictionary = {}, selected_context: Dictionary = {}, changes: Dictionary = {}) -> Dictionary:
	var dirs := layout(project_dir)
	var ov := Sandbox.overlay_changes(dirs.game, overlay.upper) if changes.is_empty() else changes
	if not ov.get("ok", false):
		return {"ok": false, "error": ov.get("error", ""), "selected_changed": [], "other_changed": [], "working_summary": [], "deleted": [], "symlinks": [], "unsafe_names": [], "oversized": [], "total_bytes": 0, "total_human": "0 B"}
	var idx := idx_override if not idx_override.is_empty() else Index.index_project(dirs.game, overlay.upper)
	var owned: Array = []
	if not selected_item.is_empty():
		if not selected_context.is_empty() and selected_context.get("files") is Array and not selected_context.files.is_empty():
			owned = selected_context.files
		elif idx.items.has(selected_item):
			owned = idx.items[selected_item].files
	var sel_changed := []
	var other_changed := []
	var work_counts := {}
	for raw_rel in ov.added + ov.modified:
		var rel := str(raw_rel)
		if Sandbox.is_working_path(rel):
			var top := rel.get_slice("/", 0)
			work_counts[top] = int(work_counts.get(top, 0)) + 1
		elif _belongs_to(rel, owned, selected_item): sel_changed.append(rel)
		else: other_changed.append(rel)
	var del_visible := []
	for raw_rel in ov.deleted:
		var rel := str(raw_rel)
		if Sandbox.is_working_path(rel):
			var top := rel.get_slice("/", 0)
			work_counts[top] = int(work_counts.get(top, 0)) + 1
		else:
			del_visible.append(rel)
	sel_changed.sort(); other_changed.sort(); del_visible.sort()
	var work_summary := []
	var wkeys: Array = work_counts.keys(); wkeys.sort()
	for wk in wkeys:
		var n := int(work_counts[wk])
		work_summary.append("%s/ (%d %s)" % [str(wk), n, "file" if n == 1 else "files"])
	var tbytes := int(ov.get("total_bytes", 0))
	return {
		"ok": true, "added": ov.added, "modified": ov.modified, "deleted": del_visible,
		"all_deleted": ov.deleted, "symlinks": ov.symlinks, "unsafe_names": ov.get("unsafe_names", []),
		"oversized": ov.get("oversized", []), "total_bytes": tbytes, "total_human": _fmt_bytes(tbytes),
		"selected_changed": sel_changed, "other_changed": other_changed, "working_summary": work_summary
	}

static func _belongs_to(rel: String, owned: Array, selected_item: String) -> bool:
	if selected_item.is_empty(): return true
	if rel.begins_with("items/" + selected_item + "/"): return true
	for fp in owned:
		var clean := str(fp).trim_prefix("res://").trim_suffix("/")
		if rel == clean or rel.begins_with(clean + "/"): return true
	return false

# Apply overlay changes strictly through BoxIO (never following symlinks),
# atomically (delete first, write second, full rollback if any step fails),
# asking to confirm files over 64 MiB while keeping the 2 GiB free-disk floor.
static func apply_overlay(project_dir: String, overlay: Dictionary, label: String = "Edit", opts: Dictionary = {}) -> Dictionary:
	var dirs := layout(project_dir)
	var error := Paths.build_error(project_dir, overlay)
	if not error.is_empty(): return {"ok": false, "error": error}
	if Sandbox.is_play_active(dirs.saves): return {"ok": false, "error": "Stop Play before applying changes."}
	var ov := Sandbox.overlay_changes(dirs.game, overlay.upper)
	if not ov.get("ok", false): return {"ok": false, "error": ov.get("error", "Could not inspect changes.")}
	if not ov.get("unsafe_names", []).is_empty():
		return {"ok": false, "error": "Refused unsafe filename(s) created in /work (backslash, traversal, or control characters): %s" % ", ".join(ov.unsafe_names)}
	if not ov.symlinks.is_empty():
		return {"ok": false, "error": "Refused symlinks or special files created in /work: %s" % ", ".join(ov.symlinks)}
	var total_bytes := int(ov.get("total_bytes", 0))
	var min_free := int(opts.get("min_free_disk_bytes", Sandbox.MIN_FREE_DISK_BYTES))
	var free_b := Sandbox.free_disk_bytes(dirs.root)
	if free_b >= 0 and (free_b - total_bytes * 2) < min_free:
		return {"ok": false, "error": "Refused Apply: writing %s (x2 with Undo history) would drop free disk space below %s." % [_fmt_bytes(total_bytes), _fmt_bytes(min_free)]}
	var oversized: Array = ov.get("oversized", [])
	var max_total := int(opts.get("max_apply_bytes", MAX_APPLY_TOTAL_BYTES))
	if (not oversized.is_empty() or total_bytes > max_total) and not bool(opts.get("allow_large_files", false)):
		var msg := ("Change includes large file %s (%s exceeds %s). Click Apply anyway to keep it." % [str(oversized[0].rel), _fmt_bytes(int(oversized[0].bytes)), _fmt_bytes(BoxIO.DEFAULT_MAX_READ_BYTES)]) if not oversized.is_empty() else ("Change size %s exceeds %s. Click Apply anyway to keep it." % [_fmt_bytes(total_bytes), _fmt_bytes(max_total)])
		return {"ok": false, "needs_confirm_large": true, "oversized": oversized, "total_bytes": total_bytes, "error": msg}

	var deleted_list: Array = ov.deleted.duplicate()
	var write_list := []
	write_list.append_array(ov.added)
	write_list.append_array(ov.modified)
	var touched := []
	touched.append_array(deleted_list)
	touched.append_array(write_list)
	if touched.is_empty(): return {"ok": false, "error": "No file changes to apply."}

	for raw_rel in touched:
		var rel := str(raw_rel)
		var gchk := BoxIO.safe_rel_path(dirs.game, rel)
		if not gchk.ok: return {"ok": false, "error": "Refused Apply due to unsafe path '%s': %s" % [rel, gchk.error]}
	for raw_rel in write_list:
		var rel := str(raw_rel)
		var uchk := BoxIO.safe_rel_path(overlay.upper, rel)
		if not uchk.ok: return {"ok": false, "error": "Refused Apply due to unsafe overlay path '%s': %s" % [rel, uchk.error]}
		if not BoxIO.is_regular_non_symlink(str(uchk.abs)):
			return {"ok": false, "error": "Refused unsafe overlay file %s: not a regular file." % rel}

	var revs := _load_revisions(dirs.revisions)
	var start_rev := int(overlay.get("start_rev", 0))
	var clashes := []
	for rel in touched:
		if int(revs.files.get(rel, 0)) > start_rev: clashes.append(rel)
	if not clashes.is_empty():
		return {"ok": false, "clash": true, "clashes": clashes, "error": "Files changed by another applied edit since this job started: %s" % ", ".join(clashes)}

	var next_rev := int(revs.rev) + 1
	var snap_dir: String = str(dirs.history).path_join("rev_%06d" % next_rev)
	var before_dir: String = snap_dir.path_join("before")
	var after_dir: String = snap_dir.path_join("after")
	for path in [before_dir, after_dir]:
		if not BoxIO.safe_host_path(path): return {"ok": false, "error": Paths.REFUSAL + path}
		if DirAccess.make_dir_recursive_absolute(path) != OK:
			return {"ok": false, "error": "Could not create history folder."}

	var had_before_map := {}
	var unique_all := {}
	for raw_rel in touched:
		var rel := str(raw_rel)
		if unique_all.has(rel): continue
		unique_all[rel] = true
		var existed := BoxIO.is_regular_non_symlink(str(dirs.game).path_join(rel))
		had_before_map[rel] = existed
		if existed:
			var cp := BoxIO.copy_regular_file(dirs.game, rel, before_dir, rel)
			if not cp.ok: Sandbox.remove_tree(snap_dir); return {"ok": false, "error": "Could not snapshot original %s before Apply: %s" % [rel, cp.error]}

	for raw_rel in write_list:
		var rel := str(raw_rel)
		var cpa := BoxIO.copy_regular_file(overlay.upper, rel, after_dir, rel)
		if not cpa.ok: Sandbox.remove_tree(snap_dir); return {"ok": false, "error": "Refused unsafe overlay file %s: %s" % [rel, cpa.error]}

	var deleted_done := []
	var written_done := []
	var fail_err := ""
	for raw_rel in deleted_list:
		var rel := str(raw_rel)
		var dst: String = str(dirs.game).path_join(rel)
		if BoxIO.is_regular_non_symlink(dst):
			if DirAccess.remove_absolute(dst) != OK: fail_err = "Could not delete %s." % rel; break
			deleted_done.append(rel)
			_prune_empty_parents(dirs.game, dst.get_base_dir())
	if fail_err.is_empty():
		for raw_rel in write_list:
			var rel := str(raw_rel)
			var dst: String = str(dirs.game).path_join(rel)
			if DirAccess.dir_exists_absolute(dst) and not BoxIO.is_symlink(dst): Sandbox.remove_tree(dst)
			var dst_w := BoxIO.copy_regular_file(after_dir, rel, dirs.game, rel)
			if not dst_w.ok: fail_err = "Could not apply %s: %s" % [rel, dst_w.error]; break
			written_done.append(rel)

	if not fail_err.is_empty():
		for rel in written_done:
			var dst: String = str(dirs.game).path_join(rel)
			if BoxIO.is_regular_non_symlink(dst):
				DirAccess.remove_absolute(dst)
				_prune_empty_parents(dirs.game, dst.get_base_dir())
		var restore_set := {}
		for rel in deleted_done: restore_set[rel] = true
		for rel in written_done: restore_set[rel] = true
		for rel in restore_set:
			if bool(had_before_map.get(rel, false)): BoxIO.copy_regular_file(before_dir, rel, dirs.game, rel)
		Sandbox.remove_tree(snap_dir)
		return {"ok": false, "error": fail_err}

	var write_set := {}
	for raw_rel in write_list: write_set[str(raw_rel)] = true
	var manifest := {"rev": next_rev, "label": label, "at": Time.get_datetime_string_from_system(true, true) + "Z", "files": []}
	for rel in unique_all:
		manifest.files.append({"rel": rel, "had_before": bool(had_before_map.get(rel, false)), "has_after": write_set.has(rel)})
		revs.files[rel] = next_rev

	BoxIO.write_host_file_safe(snap_dir.path_join("manifest.json"), (JSON.stringify(manifest, "  ") + "\n").to_utf8_buffer())
	revs.rev = next_rev; revs.undo.append(next_rev); revs.redo.clear()
	_save_revisions(dirs.revisions, revs)
	BoxIO.write_host_file_safe(dirs.imports_dirty, PackedByteArray())
	if overlay.get("imports_ready", false) and ov.get("changed_import_settings", []).is_empty(): _keep_imports(dirs, overlay)
	discard_overlay(overlay)
	return {"ok": true, "rev": next_rev, "changed": unique_all.keys()}

# Use the build's own imports for the applied game. If anything is unusual,
# imports_dirty stays and the game is imported again.
static func _keep_imports(dirs: Dictionary, overlay: Dictionary) -> void:
	var made := str(overlay.upper).path_join(".godot")
	var in_game := str(dirs.game).path_join(".godot")
	if not DirAccess.dir_exists_absolute(made) or BoxIO.is_symlink(made) or BoxIO.is_symlink(dirs.godot_cache): return
	# The build's folder holds only its differences from a cache kept in game/.
	if not DirAccess.get_directories_at(in_game).is_empty() or not DirAccess.get_files_at(in_game).is_empty(): return
	Sandbox.remove_tree(dirs.godot_cache)
	if DirAccess.rename_absolute(made, dirs.godot_cache) == OK: DirAccess.remove_absolute(dirs.imports_dirty)

static func _prune_empty_parents(root_abs: String, dir_abs: String) -> void:
	var root_s := root_abs.simplify_path()
	var cur := dir_abs.simplify_path()
	while cur != root_s and cur.begins_with(root_s + "/"):
		var d := DirAccess.open(cur)
		if d == null or not d.get_files().is_empty() or not d.get_directories().is_empty(): break
		DirAccess.remove_absolute(cur)
		cur = cur.get_base_dir()

static func undo(project_dir: String) -> Dictionary: return _travel(project_dir, true)
static func redo(project_dir: String) -> Dictionary: return _travel(project_dir, false)

static func _travel(project_dir: String, is_undo: bool) -> Dictionary:
	var dirs := layout(project_dir)
	if Sandbox.is_play_active(dirs.saves): return {"ok": false, "error": "Stop Play before undoing or redoing changes."}
	var revs := _load_revisions(dirs.revisions)
	var src_stack: Array = revs.undo if is_undo else revs.redo
	var dst_stack: Array = revs.redo if is_undo else revs.undo
	if src_stack.is_empty(): return {"ok": false, "error": "Nothing to %s." % ("undo" if is_undo else "redo")}
	var rev_id := int(src_stack.back())
	var snap_dir: String = str(dirs.history).path_join("rev_%06d" % rev_id)
	var mr := BoxIO.read_plain_json(snap_dir, "manifest.json")
	if not mr.ok or not mr.data is Dictionary: return {"ok": false, "error": "Missing or damaged history manifest for revision %d." % rev_id}
	var next_rev := int(revs.rev) + 1
	var restored := []
	var items_list: Array = mr.data.get("files", [])
	var side := "before" if is_undo else "after"
	if _travel_needs_import(dirs.game, snap_dir.path_join(side), items_list):
		BoxIO.write_host_file_safe(dirs.imports_dirty, PackedByteArray())
	var err := _put_back(dirs.game, snap_dir, items_list, side)
	if not err.is_empty():
		_put_back(dirs.game, snap_dir, items_list, "after" if is_undo else "before")
		return {"ok": false, "error": err}
	for item in items_list:
		revs.files[str(item.rel)] = next_rev; restored.append(str(item.rel))
	src_stack.pop_back(); dst_stack.append(rev_id); revs.rev = next_rev
	_save_revisions(dirs.revisions, revs)
	return {"ok": true, "rev": rev_id, "restored": restored}

# Removing a script that declares a class_name matters as much as adding one,
# so look at the copy in the game and the copy that replaces it.
static func _travel_needs_import(game: String, src_root: String, items_list: Array) -> bool:
	for item in items_list:
		var rel := str(item.rel)
		var ext := rel.get_extension().to_lower()
		if ext not in NO_IMPORT_EXTS: return true
		if ext != "gd": continue
		for root in [game, src_root]:
			if not FileAccess.file_exists(root.path_join(rel)): continue
			var script := BoxIO.read_regular_text(root, rel)
			if not script.ok or "class_name" in script.text: return true
	return false

# Make every file of a revision match its "before" or "after" copy. Returns what went wrong.
static func _put_back(game: String, snap_dir: String, items_list: Array, side: String) -> String:
	var exists := "had_before" if side == "before" else "has_after"
	for item in items_list:
		var dst := game.path_join(str(item.rel))
		if bool(item[exists]) or not BoxIO.is_regular_non_symlink(dst): continue
		if DirAccess.remove_absolute(dst) != OK: return "Could not delete %s." % str(item.rel)
		_prune_empty_parents(game, dst.get_base_dir())
	for item in items_list:
		if not bool(item[exists]): continue
		var rel := str(item.rel)
		var dst := game.path_join(rel)
		if DirAccess.dir_exists_absolute(dst) and not BoxIO.is_symlink(dst): Sandbox.remove_tree(dst)
		var copied := BoxIO.copy_regular_file(snap_dir.path_join(side), rel, game, rel)
		if not copied.ok: return "Could not restore %s: %s" % [rel, copied.error]
	return ""

# Export a free-made game with an explicit confirmation gate warning the person
# that outside Grove the bwrap box is not around the player's process.
static func export_game(project_dir: String, dest_dir: String, confirmed: bool = false) -> Dictionary:
	var dirs := layout(project_dir)
	var files := Index.effective_files(dirs.game)
	var scripts := []
	for e in files:
		if str(e.rel).ends_with(".gd"): scripts.append(e.rel)
	var downloads := Fetch.load_ledger(dirs.downloads)
	var warning := "An exported game runs outside Grove's bubblewrap sandbox: players execute the model's GDScript (%d scripts) with normal OS permissions (files and network). Review the script list and downloaded assets (%d items) before sharing." % [scripts.size(), downloads.size()]
	if not confirmed:
		return {"ok": false, "needs_confirm": true, "warning": warning, "scripts": scripts, "downloads": downloads}
	var out := ProjectSettings.globalize_path(dest_dir).simplify_path()
	if out.is_empty() or DirAccess.dir_exists_absolute(out):
		return {"ok": false, "error": "Choose a new destination folder that does not already exist."}
	var game_out := out.path_join("game")
	DirAccess.make_dir_recursive_absolute(game_out)
	for e in files:
		BoxIO.copy_regular_file(str(e.root), str(e.rel), game_out, str(e.rel))
	BoxIO.write_host_file_safe(out.path_join("ASSET_CREDITS.txt"), Fetch.credits_text(dirs.downloads).to_utf8_buffer())
	BoxIO.write_host_file_safe(out.path_join("PLAY_NOTICE.txt"), (warning + "\n\nScripts included:\n" + ("\n".join(scripts) if not scripts.is_empty() else "(none)") + "\n").to_utf8_buffer())
	return {"ok": true, "path": out, "scripts": scripts, "downloads": downloads}

# Read Play's log (stored strictly outside saves/) and save file listing through
# BoxIO AFTER Play has stopped (never reading saves/ while Play is still running!).
static func inspect_play_outputs(project_dir: String) -> Dictionary:
	var dirs := layout(project_dir)
	if Sandbox.is_play_active(dirs.saves):
		return {"play_active": true, "log": "", "save_files": [], "runtime_items": [], "visited_levels": []}
	var log_r := BoxIO.read_regular_text(dirs.logs, "play.log")
	var log_text := str(log_r.text) if log_r.ok else ""
	var save_files := []
	if DirAccess.dir_exists_absolute(dirs.saves) and not BoxIO.is_symlink(dirs.saves):
		var found := {}
		Index._walk_files(dirs.saves, "", found, dirs.saves)
		for k in found:
			var ks := str(k)
			if ks in [".grove_play.log", ".grove_runtime_items.jsonl"]: continue
			if ks.begins_with(".cache/") or ks.begins_with(".config/"): continue
			save_files.append(ks)
		save_files.sort()
	var rt_items := []
	var visited_levels := []
	var rt_r := BoxIO.read_regular_text(dirs.saves, ".grove_runtime_items.jsonl")
	if rt_r.ok:
		for line in str(rt_r.text).split("\n", false):
			var j := JSON.new()
			if j.parse(line) == OK and j.data is Dictionary:
				if str(j.data.get("event", "")) == "level_visit":
					visited_levels.append(j.data)
				else:
					rt_items.append(j.data)
	return {"log": log_text, "save_files": save_files, "runtime_items": rt_items, "visited_levels": visited_levels}
