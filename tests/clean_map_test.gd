extends SceneTree
## Tests for CleanMap & multi-level 3D view picker:
## - Hard line 1: zero changes to building-model tools/prompts/whole-game snapshot
## - Hard line 2: clean_map.json lives outside game/; corrupt/missing/symlink maps never break game
## - Guardrail 3: level-call renders refuse writable overlay mounts; probes run read-only
## - 3 distinct games: (A) code-built multi-level game, (B) mostly scene-based harbor game,
##   (C) 3D scooter racing game (plus optional read-only check of keep-run4/horror4 if present)
## - Stable IDs across edits/re-runs, gone preservation without ID reuse, user renames win
## - Pass-2 stand-in callable: accepts valid verified levels/names/items/merges; rejects wrong ones
## - Play-visited scenes stay out of the model packet + selected-item chat context + diff scoping
## - Names go to a model only after a sent turn or a click on Name items
## - FreeBoard UI: grouped tree, Rename, level picker switching 2 levels + clicking items, async on_step

const BoxIO = preload("res://addons/grove/box_io.gd")
const Sandbox = preload("res://addons/grove/sandbox.gd")
const Needs = preload("res://tests/sandbox_needs.gd")
const Index = preload("res://addons/grove/free_index.gd")
const FreeMake = preload("res://addons/grove/free_make.gd")
const FreeWatch = preload("res://addons/grove/free_watch.gd")
const CleanMap = preload("res://addons/grove/clean_map.gd")
const FreeBoard = preload("res://addons/grove/free_board.gd")
const Studio = preload("res://addons/grove/studio.gd")

var checks := 0
var failures := 0

func _check(cond: bool, msg: String) -> void:
	checks += 1
	if not cond:
		failures += 1
		printerr("FAILED: ", msg)

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	if Needs.skip("clean_map_test"):
		quit(0)
		return
	var host := Node.new()
	root.add_child(host)
	var tmp := OS.get_temp_dir().path_join("grove-clean-map-test-%d" % OS.get_process_id())
	Sandbox.remove_tree(tmp)
	DirAccess.make_dir_recursive_absolute(tmp)

	await _run_group(host, tmp)

	Sandbox.remove_tree(tmp)
	host.queue_free()
	await process_frame
	if failures == 0:
		print("PASS clean_map_test: %d checks, 0 failures" % checks)
		quit(0)
	else:
		printerr("FAILED clean_map_test: %d checks, %d failures" % [checks, failures])
		quit(1)

func _run_group(host: Node, tmp: String) -> void:
	await test_hard_lines_and_safety(host, tmp)
	await test_three_games_and_pass2(host, tmp)

static func _write_text(p: String, txt: String) -> void:
	DirAccess.make_dir_recursive_absolute(p.get_base_dir())
	var f := FileAccess.open(p, FileAccess.WRITE)
	f.store_string(txt)
	f.close()

static func _write_wav(p: String) -> void:
	DirAccess.make_dir_recursive_absolute(p.get_base_dir())
	var b := PackedByteArray(); b.resize(44 + 64)
	for i in 4: b[i] = "RIFF".to_ascii_buffer()[i]
	b.encode_u32(4, 100)
	for i in 8: b[8 + i] = "WAVEfmt ".to_ascii_buffer()[i]
	b.encode_u32(16, 16); b.encode_u16(20, 1); b.encode_u16(22, 1)
	b.encode_u32(24, 8000); b.encode_u32(28, 8000); b.encode_u16(32, 1); b.encode_u16(34, 8)
	for i in 4: b[36 + i] = "data".to_ascii_buffer()[i]
	b.encode_u32(40, 64)
	var f := FileAccess.open(p, FileAccess.WRITE); f.store_buffer(b); f.close()

func _dir_digest(root_dir: String) -> String:
	var entries := Index.effective_files(root_dir)
	var lines := PackedStringArray()
	for e in entries:
		var r := BoxIO.read_regular_bytes(str(e.root), str(e.rel))
		var h := HashingContext.new(); h.start(HashingContext.HASH_SHA256)
		if r.ok: h.update(r.bytes)
		lines.append("%s|%s" % [str(e.rel), h.finish().hex_encode()])
	lines.sort()
	return "\n".join(lines)

func _build_code_game(proj: String) -> void:
	Sandbox.remove_tree(proj)
	FreeMake.init_project(proj)
	var g := proj.path_join("game")
	_write_text(g.path_join("project.godot"), """config_version=5
[application]
config/name="Tower of Echoes"
run/main_scene="res://main.tscn"
""")
	_write_text(g.path_join("main.tscn"), """[gd_scene load_steps=2 format=3]
[ext_resource type="Script" path="res://game.gd" id="1"]
[node name="TowerRoot" type="Node3D"]
script = ExtResource("1")
""")
	_write_text(g.path_join("game.gd"), """extends Node3D

var current_stage: Node3D
var cur_idx := 0

func _ready() -> void:
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-45, 30, 0)
	add_child(sun)
	var cam := Camera3D.new()
	cam.position = Vector3(0, 4.0, 9.5)
	add_child(cam)
	cam.look_at(Vector3(0, 1.0, 0))
	var ui := CanvasLayer.new()
	ui.name = "TitleOverlay"
	var bg := ColorRect.new()
	bg.color = Color(0.05, 0.05, 0.08, 1.0)
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	ui.add_child(bg)
	add_child(ui)
	load_stage(0)

func load_stage(idx: int) -> void:
	cur_idx = idx
	if current_stage != null:
		current_stage.queue_free()
	var st := Node3D.new()
	st.name = ["Courtyard", "Vault", "Belfry"][clampi(idx, 0, 2)]
	add_child(st)
	current_stage = st
	# Batched primitive multimeshes with generated hex names (should collapse!)
	var paint := StandardMaterial3D.new()
	paint.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	paint.albedo_color = Color.MAGENTA
	for tag in ["box_143541", "box_2a9b0c", "ball_665324", "post_d5924e"]:
		var mm := MultiMeshInstance3D.new()
		mm.name = tag
		var m := MultiMesh.new()
		m.transform_format = MultiMesh.TRANSFORM_3D
		m.mesh = BoxMesh.new()
		m.instance_count = 3
		for k in 3:
			m.set_instance_transform(k, Transform3D(Basis(), Vector3(float(k - 1) * 2.0, 0.5, -2.0)))
		mm.multimesh = m
		mm.material_override = paint
		st.add_child(mm)
	# Loose nearby unnamed primitives
	var lb1 := MeshInstance3D.new()
	lb1.name = "box_8801"
	lb1.mesh = BoxMesh.new()
	lb1.position = Vector3(-3.0, 0.5, 0.0)
	st.add_child(lb1)
	var lb2 := MeshInstance3D.new()
	lb2.name = "cyl_8802"
	lb2.mesh = CylinderMesh.new()
	lb2.position = Vector3(-2.6, 1.1, 0.2)
	st.add_child(lb2)
	# Far unnamed shape (for testing far-merge rejection)
	var far_b := MeshInstance3D.new()
	far_b.name = "box_9909"
	far_b.mesh = BoxMesh.new()
	far_b.position = Vector3(12.0, 0.5, -10.0)
	st.add_child(far_b)
	# Named actor per stage
	var actor := CharacterBody3D.new()
	actor.name = ["Watchman", "Archivist", "Bellkeeper"][clampi(idx, 0, 2)]
	actor.position = Vector3(0.0, 0.8, 0.0)
	var mesh := MeshInstance3D.new()
	mesh.name = "Body"
	mesh.mesh = CapsuleMesh.new()
	actor.add_child(mesh)
	st.add_child(actor)
	var sign := Label3D.new()
	sign.name = "ZoneSign"
	sign.text = ["West Gate", "Inner Crypt", "Bell Loft"][clampi(idx, 0, 2)]
	sign.position = Vector3(0.0, 2.5, -1.0)
	st.add_child(sign)
""")
	_write_text(g.path_join("story.gd"), """extends RefCounted

func talk_watchman() -> Array:
	var lines := [
		"The iron gate closes at midnight.",
		"Bring the lantern key from the vault.",
		"Mind the bells upstairs."
	]
	return lines

func talk_archivist() -> Array:
	var lines := [
		"Every ledger here is counted twice.",
		"Sign the registry before descending."
	]
	return lines
""")
	_write_text(g.path_join("combat.gd"), """extends RefCounted

const FOES := {
	"bellkeeper": {"hp": 120, "atk": 18, "move": "Toll Strike"},
	"warden": {"hp": 90, "atk": 14, "move": "Chain Sweep"}
}

func run_round(foe_id: String, dmg: int) -> int:
	var base: Dictionary = FOES.get(foe_id, {})
	var hp := int(base.get("hp", 50))
	return maxi(0, hp - dmg)
""")
	_write_wav(g.path_join("audio/chime.wav"))
	# Scratch dot-folder scene that MUST be ignored (Guardrail 2)
	_write_text(g.path_join(".build/scratch_probe.tscn"), "[gd_scene format=3]\n[node name=\"Scratch\" type=\"Node3D\"]\n")
	_write_text(g.path_join("grove.relations.json"), JSON.stringify({"items": {"story": {"kind": "narrative", "files": ["story.gd"]}}}, "  "))

func _build_scene_game(proj: String) -> void:
	Sandbox.remove_tree(proj)
	FreeMake.init_project(proj)
	var g := proj.path_join("game")
	_write_text(g.path_join("project.godot"), """config_version=5
[application]
config/name="Lantern Harbor"
run/main_scene="res://levels/harbor_pier.tscn"
""")
	_write_text(g.path_join("items/crate/crate.tscn"), """[gd_scene format=3]
[sub_resource type="BoxMesh" id="1"]
[node name="CargoCrate" type="Node3D"]
metadata/grove_id = "cargo_crate"
[node name="Mesh" type="MeshInstance3D" parent="."]
mesh = SubResource("1")
""")
	_write_text(g.path_join("levels/harbor_pier.tscn"), """[gd_scene load_steps=5 format=3]
[ext_resource type="PackedScene" path="res://items/crate/crate.tscn" id="1"]
[sub_resource type="BoxMesh" id="2"]
[sub_resource type="CylinderMesh" id="3"]
[sub_resource type="SphereMesh" id="4"]
[node name="HarborPier" type="Node3D"]
[node name="Sun" type="DirectionalLight3D" parent="."]
[node name="HarborMaster" type="CharacterBody3D" parent="."]
transform = Transform3D(1,0,0, 0,1,0, 0,0,1, 0,0,2)
[node name="Body" type="MeshInstance3D" parent="HarborMaster"]
mesh = SubResource("3")
[node name="PierZone" type="Node3D" parent="."]
[node name="PierSign" type="Label3D" parent="PierZone"]
transform = Transform3D(1,0,0, 0,1,0, 0,0,1, 4,2,0)
text = "South Pier"
[node name="CargoCrate1" parent="PierZone" instance=ExtResource("1")]
transform = Transform3D(1,0,0, 0,1,0, 0,0,1, 3,0,0)
[node name="CargoCrate2" parent="PierZone" instance=ExtResource("1")]
transform = Transform3D(1,0,0, 0,1,0, 0,0,1, 5,0,0)
[node name="box_11a2b3" type="MeshInstance3D" parent="PierZone"]
transform = Transform3D(1,0,0, 0,1,0, 0,0,1, 4.2,0.5,1.0)
mesh = SubResource("2")
[node name="cyl_44c5d6" type="MeshInstance3D" parent="PierZone"]
transform = Transform3D(1,0,0, 0,1,0, 0,0,1, 4.5,1.0,1.2)
mesh = SubResource("3")
[node name="FerryBoat" type="Node3D" parent="."]
transform = Transform3D(1,0,0, 0,1,0, 0,0,1, -8,0,0)
[node name="Hull" type="MeshInstance3D" parent="FerryBoat"]
mesh = SubResource("2")
""")
	_write_text(g.path_join("levels/lantern_tavern.tscn"), """[gd_scene load_steps=3 format=3]
[sub_resource type="BoxMesh" id="1"]
[sub_resource type="CylinderMesh" id="2"]
[node name="LanternTavern" type="Node3D"]
[node name="Innkeeper" type="CharacterBody3D" parent="."]
transform = Transform3D(1,0,0, 0,1,0, 0,0,1, 0,0,-3)
[node name="Mesh" type="MeshInstance3D" parent="Innkeeper"]
mesh = SubResource("2")
[node name="BarHall" type="Node3D" parent="."]
[node name="BarCounter" type="MeshInstance3D" parent="BarHall"]
transform = Transform3D(1,0,0, 0,1,0, 0,0,1, 0,0.5,-2)
mesh = SubResource("1")
[node name="HearthTable1" type="MeshInstance3D" parent="BarHall"]
transform = Transform3D(1,0,0, 0,1,0, 0,0,1, -3,0.4,1)
mesh = SubResource("1")
[node name="HearthTable2" type="MeshInstance3D" parent="BarHall"]
transform = Transform3D(1,0,0, 0,1,0, 0,0,1, 3,0.4,1)
mesh = SubResource("1")
""")
	_write_text(g.path_join("ui/hud.tscn"), "[gd_scene format=3]\n[node name=\"HarborHUD\" type=\"CanvasLayer\"]\n")
	_write_text(g.path_join("scripts/harbor_flow.gd"), """extends Node

func talk_to_innkeeper() -> Array:
	var lines := [
		"Welcome out of the fog.",
		"The lighthouse keeper left a parcel.",
		"Take the stairs before high tide."
	]
	return lines
""")
	_write_wav(g.path_join("audio/foghorn.wav"))
	_write_text(g.path_join("grove.relations.json"), JSON.stringify({"items": {"cargo_crate": {"kind": "prop", "name": "Harbor Crate", "files": ["items/crate/crate.tscn"], "relations": {"near": "pier"}}}}, "  "))

func _build_scooter_game(proj: String) -> void:
	Sandbox.remove_tree(proj)
	FreeMake.init_project(proj)
	var g := proj.path_join("game")
	_write_text(g.path_join("project.godot"), """config_version=5
[application]
config/name="Coastal Scooter Dash"
run/main_scene="res://tracks/coastal_loop.tscn"
""")
	_write_text(g.path_join("tracks/coastal_loop.tscn"), """[gd_scene load_steps=4 format=3]
[ext_resource type="Script" path="res://scripts/race_rules.gd" id="1"]
[sub_resource type="BoxMesh" id="2"]
[sub_resource type="CylinderMesh" id="3"]
[node name="CoastalLoop" type="Node3D"]
script = ExtResource("1")
[node name="RiderScooter" type="CharacterBody3D" parent="."]
transform = Transform3D(1,0,0, 0,1,0, 0,0,1, 0,0.4,0)
[node name="Frame" type="MeshInstance3D" parent="RiderScooter"]
mesh = SubResource("2")
[node name="FrontWheel" type="MeshInstance3D" parent="RiderScooter"]
mesh = SubResource("3")
[node name="RearWheel" type="MeshInstance3D" parent="RiderScooter"]
mesh = SubResource("3")
[node name="BoostPad1" type="Area3D" parent="."]
transform = Transform3D(1,0,0, 0,1,0, 0,0,1, 0,0,-8)
[node name="PadMesh" type="MeshInstance3D" parent="BoostPad1"]
mesh = SubResource("2")
[node name="BoostPad2" type="Area3D" parent="."]
transform = Transform3D(1,0,0, 0,1,0, 0,0,1, 6,0,-16)
[node name="PadMesh" type="MeshInstance3D" parent="BoostPad2"]
mesh = SubResource("2")
[node name="box_991100" type="MeshInstance3D" parent="."]
transform = Transform3D(1,0,0, 0,1,0, 0,0,1, -4,0.5,-5)
mesh = SubResource("2")
[node name="box_991101" type="MeshInstance3D" parent="."]
transform = Transform3D(1,0,0, 0,1,0, 0,0,1, -4,0.5,-6.2)
mesh = SubResource("2")
""")
	_write_text(g.path_join("tracks/city_sprint.tscn"), """[gd_scene load_steps=2 format=3]
[sub_resource type="BoxMesh" id="1"]
[node name="CitySprint" type="Node3D"]
[node name="RivalScooter" type="CharacterBody3D" parent="."]
transform = Transform3D(1,0,0, 0,1,0, 0,0,1, 2,0.4,-4)
[node name="Body" type="MeshInstance3D" parent="RivalScooter"]
mesh = SubResource("1")
[node name="FinishArch" type="MeshInstance3D" parent="."]
transform = Transform3D(1,0,0, 0,1,0, 0,0,1, 0,3,-30)
mesh = SubResource("1")
""")
	_write_text(g.path_join("ui/race_hud.tscn"), "[gd_scene format=3]\n[node name=\"RaceHUD\" type=\"Control\"]\n")
	_write_text(g.path_join("scripts/race_rules.gd"), """extends Node3D

var lap := 1

func update_lap_timer(dt: float) -> void:
	var elapsed := dt
	if lap > 3:
		print("Done ", elapsed)
	else:
		elapsed += 0.01
""")
	_write_wav(g.path_join("audio/scooter_motor.wav"))

func test_hard_lines_and_safety(host: Node, tmp: String) -> void:
	# 1) Hard line 1: Zero change to building-model tools, prompts, and whole-game snapshot.
	var tool_names: Array = FreeMake.TOOLS.map(func(t): return str(t.name))
	_check(tool_names == ["run", "write_file", "view_images", "ask_user", "finish"], "FreeMake.TOOLS unchanged")
	var turn_proj := tmp.path_join("prompt_proj")
	_build_scene_game(turn_proj)
	var sent := []
	for with_map in [false, true]:
		if with_map:
			await CleanMap.build_clean_map(host, turn_proj)
			_check(FileAccess.file_exists(CleanMap.map_path(turn_proj)), "Prompt comparison runs with a clean map present")
		FreeMake.save_chat(turn_proj, [])
		var seen := {}
		var turn_ov := FreeMake.open_overlay(turn_proj, "prompt_ov")
		await FreeMake.run_turn(host, turn_proj, turn_ov, "Hello", {"ask_tools": func(sys: String, turns: Array, tools: Array) -> Dictionary:
			if seen.is_empty(): seen.merge({"system": sys, "turns": turns.duplicate(true), "tools": tools.duplicate(true)})
			return {"text": "", "tool_calls": [{"id": "q", "name": "ask_user", "arguments": {"question": "Which level first?"}}]}
		})
		FreeMake.discard_overlay(turn_ov)
		for row in seen.get("turns", []): row.erase("at")
		sent.append(JSON.stringify(seen))
	_check(sent[0].contains("Hello") and sent[0] == sent[1], "Emitted system prompt, tools and messages are identical with and without a clean map")
	var sample_idx := {"files": ["main.tscn", "game.gd"], "items": {"hero": {"id": "hero", "name": "Hero", "kind": "actor", "files": ["hero.gd"], "relations": {}}}}
	var snap_plain := FreeMake._workspace_snapshot(sample_idx, "")
	var snap_with_unused_ctx := FreeMake._workspace_snapshot(sample_idx, "", {"id": "fight_1", "name": "Fight 1", "files": ["combat.gd"]})
	_check(snap_plain == snap_with_unused_ctx, "Whole-game _workspace_snapshot(idx, \"\") is byte-for-byte identical even if context passed")

	# 2) Hard line 2: clean_map.json lives strictly beside game/, never inside game/.
	var proj := tmp.path_join("safety_proj")
	_build_scene_game(proj)
	var gdir := proj.path_join("game")
	var before_digest := _dir_digest(gdir)
	_check(CleanMap.map_path(proj) == FreeMake.layout(proj).clean_map, "clean_map.json path matches FreeMake.layout().clean_map")
	_check(not CleanMap.map_path(proj).begins_with(gdir), "clean_map.json is outside game/")

	# Missing, corrupt, wrong-version, and symlink clean_map.json all degrade safely
	var l_miss := CleanMap.load_map(proj)
	_check(not l_miss.ok and l_miss.map.items.is_empty(), "Missing clean_map.json returns safe empty map")
	_write_text(CleanMap.map_path(proj), "{corrupt json")
	var l_bad := CleanMap.load_map(proj)
	_check(not l_bad.ok and l_bad.map.items.is_empty(), "Corrupt clean_map.json degrades safely")
	_write_text(CleanMap.map_path(proj), "{\"version\":999,\"items\":{},\"levels\":[]}")
	var l_ver := CleanMap.load_map(proj)
	_check(not l_ver.ok, "Wrong-version clean_map.json rejected safely")
	DirAccess.remove_absolute(CleanMap.map_path(proj))
	OS.execute("/usr/bin/ln", ["-s", "/etc/passwd", CleanMap.map_path(proj)])
	var l_sym := CleanMap.load_map(proj)
	_check(not l_sym.ok, "Symlink clean_map.json refused safely via BoxIO")
	OS.execute("/usr/bin/rm", ["-f", CleanMap.map_path(proj)])

	var res := await CleanMap.build_clean_map(host, proj, "")
	_check(res.ok, "build_clean_map succeeds after cleaning bad map")
	_check(FileAccess.file_exists(CleanMap.map_path(proj)), "clean_map.json written beside game/")
	_check(_dir_digest(gdir) == before_digest, "game/ directory is byte-for-byte untouched by build_clean_map")

	# 3) Guardrail 3: render_view refuses writable overlay mount with --level-call
	var ov := FreeMake.open_overlay(proj, "ro_guard_ov")
	var refused := await Index.render_view(host, {
		"base_dir": gdir, "overlay_upper": ov.upper, "overlay_work": ov.work,
		"level_call": "load_stage:int:1"
	})
	_check(not refused.ok and "read-only" in str(refused.error).to_lower(), "Index.render_view refuses writable overlay with --level-call")
	FreeMake.discard_overlay(ov)

func test_three_games_and_pass2(host: Node, tmp: String) -> void:
	# Game A: Code-built multi-level game (Pass 1 offline + Pass 2 stand-in with good & bad answers)
	var pa := tmp.path_join("game_code")
	_build_code_game(pa)
	var ra1 := await CleanMap.build_clean_map(host, pa, "")
	_check(ra1.ok, "Game A Pass 1 builds cleanly")
	var sa1 := CleanMap.summarize_counts(ra1.map, true)
	_check(int(sa1.made_up) == 0, "Game A Pass 1 has 0 made-up names (got %d)" % int(sa1.made_up))
	_check(int(sa1.levels) == 1, "Game A Pass 1 without model finds only scene level (no regex loader hunting)")
	_check(not ra1.map.items.keys().any(func(k): return "scratch" in str(k).to_lower()), "Game A ignores .build/ scratch scene")
	var batches: Array = ra1.map.items.values().filter(func(it): return it.kind == "object_kind" and it.copies.size() == 4)
	_check(batches.size() == 1 and batches[0].members.size() == 12 and batches[0].members.all(func(id): return ra1.map.items[id].pos != null and ra1.map.items[id].aabb_min != null and ra1.map.items[id].copies.size() == 1), "Game A folds 12 individually located copies of 4 nameless MultiMeshes into one kind")

	# Find the two unclear loose-shape clusters on Courtyard for merge / far-merge testing
	var near_cluster_id := ""
	var far_cluster_id := ""
	for id in ra1.map.items:
		var it: Dictionary = ra1.map.items[id]
		if str(it.kind) == "composite_prop":
			if it.parts.size() == 2: near_cluster_id = str(id)
			elif it.parts.size() == 1: far_cluster_id = str(id)
	_check(not near_cluster_id.is_empty() and not far_cluster_id.is_empty(), "Game A clusters nearby loose shapes (2) separately from far shape (1)")

	# Pass 2 stand-in: error fallback & invalid JSON fallback must preserve Pass-1 honest names
	DirAccess.remove_absolute(CleanMap.map_path(pa))
	var ra_err := await CleanMap.build_clean_map(host, pa, "", {
		"ask_fn": func(_s, _p, _i): return {"error": "simulated network outage"}
	})
	_check(ra_err.ok and str(ra_err.map.model_status) == "fallback_after_error" and CleanMap.summarize_counts(ra_err.map, true).made_up == 0, "Pass 2 error falls back cleanly to Pass 1")
	DirAccess.remove_absolute(CleanMap.map_path(pa))
	var ra_badj := await CleanMap.build_clean_map(host, pa, "", {
		"ask_fn": func(_s, _p, _i): return {"raw": "not json at all {{{{"}
	})
	_check(ra_badj.ok and str(ra_badj.map.model_status) == "fallback_invalid_reply", "Pass 2 invalid JSON falls back cleanly to Pass 1")

	# Pass 2 stand-in with valid code levels + valid items + 6 intentionally wrong/hallucinated entries!
	DirAccess.remove_absolute(CleanMap.map_path(pa))
	var captured_packet := {"prompt": "", "img_count": 0}
	var tiny_img := Image.create(16, 16, false, Image.FORMAT_RGBA8); tiny_img.fill(Color.STEEL_BLUE)
	var shown_ids := func(prompt: String) -> Dictionary:
		var out := {"near": "", "far": "", "level": ""}
		for it in JSON.parse_string(prompt.get_slice("Pass-1 items: ", 1).get_slice("\nCode:", 0)):
			if str(it.kind) == "composite_prop": out["near" if int(it.parts_n) == 2 else "far"] = str(it.id)
		out.level = str(JSON.parse_string(prompt.get_slice("\nLevels: ", 1).get_slice("\nPass-1 items:", 0))[0].id)
		return out
	var shown_near := {"id": ""}
	var ra_reuse := await CleanMap.build_clean_map(host, pa, "", {
		"ask_fn": func(_s, prompt, _i):
			var ids: Dictionary = shown_ids.call(prompt); shown_near.id = ids.near
			return {"raw": JSON.stringify({
				"levels": [{"name": "Courtyard", "method": "load_stage", "arg": 0, "arg_type": "int", "scene": "res://main.tscn"}],
				"items": [{"id": ids.near, "name": "Lantern Stand", "category": "prop", "level_id": ids.level, "lines": [{"file": "story.gd", "start": 3, "end": 10}]}]
			})}
	})
	var reused: Array = ra_reuse.map.items.values().filter(func(it): return str(it.name) == "Lantern Stand")
	_check(reused.size() == 1 and str(reused[0].id) == "prop_courtyard_box_structure_m1_0_0" and str(shown_near.id) != "prop_courtyard_box_structure_m1_0_0" and not ra_reuse.map.items.has(shown_near.id), "An item entry that reuses a shown ID updates the rebuilt item instead of adding a second one")
	var spot := func(map: Dictionary, id: String) -> Array:
		return CleanMap.level_pick_targets(map, str(map.items[id].level_id)).filter(func(t): return str(t.id) == id).map(func(t): return [t.pos, t.aabb_min, t.aabb_max])
	_check(not reused.is_empty() and spot.call(ra_reuse.map, str(reused[0].id)) == spot.call(ra1.map, near_cluster_id), "An item renamed under its shown ID stays clickable at the same place")

	# The same reuse on a map whose levels are already known, then a plain refresh.
	var listed: Dictionary = ra_reuse.map.items[str(reused[0].id)]; var stand_id := str(listed.id); var batch_id := ""
	for id in ra_reuse.map.items:
		if str(ra_reuse.map.items[id].kind) == "batched_scenery": batch_id = str(id)
	var again := await CleanMap.build_clean_map(host, pa, "", {"ask_fn": func(_s, _p, _i): return {"raw": JSON.stringify({"items": [
		{"id": stand_id, "name": "Lantern Stand", "category": "nonsense", "level_id": "level_nowhere", "place": "West Gate", "pos": [50, 0, 50], "nodes": ["Courtyard/DoesNotExist"], "lines": [{"file": "story.gd", "start": 3, "end": 10}, {"file": "story.gd", "start": 500, "end": 510}]},
		{"id": batch_id, "name": "Cobblestones", "category": "prop", "kind": "stone_floor"}
	]})}})
	var refreshed := await CleanMap.build_clean_map(host, pa)
	for map in [again.map, refreshed.map]:
		var it: Dictionary = map.items[stand_id]
		_check(str(it.name) == "Lantern Stand" and str(it.category) == "prop" and str(it.level_id) == str(listed.level_id) and str(it.place_id).ends_with("west_gate"), "A reused ID takes the valid new facts and keeps its level")
		_check(it.parts.size() == 2 and it.nodes.size() == 2 and spot.call(map, stand_id) == spot.call(ra1.map, near_cluster_id), "A reused ID keeps its nodes, parts, bounds and click target")
		_check("game.gd" in it.files and "story.gd" in it.files and it.lines.map(func(sp): return [str(sp.file), int(sp.start), int(sp.end)]) == [["story.gd", 3, 10]], "A reused ID keeps its files and gains only the verified lines")
		_check(str(map.items[batch_id].name) == "Cobblestones" and CleanMap.level_pick_targets(map, str(map.items[batch_id].level_id)).any(func(t): return str(t.id) == batch_id), "Batched scenery named under its own ID stays clickable")
		_check(map.items.size() == ra_reuse.map.items.size() and not map.items.values().any(func(i): return str(i.status) == "gone"), "Reusing listed IDs adds nothing and marks nothing as gone")

	DirAccess.remove_absolute(CleanMap.map_path(pa))
	var stand_in := func(_sys: String, prompt: String, imgs: Array) -> Dictionary:
		captured_packet.prompt = prompt
		var ids: Dictionary = shown_ids.call(prompt)
		captured_packet.img_count = imgs.size()
		return {"raw": JSON.stringify({
			"levels": [
				{"name": "Courtyard", "method": "load_stage", "arg": 0, "arg_type": "int", "scene": "res://main.tscn"},
				{"name": "Vault", "method": "load_stage", "arg": 1, "arg_type": "int", "scene": "res://main.tscn"},
				{"name": "Belfry", "method": "load_stage", "arg": 2, "arg_type": "int", "scene": "res://main.tscn"},
				{"name": "Phantom Floor", "method": "no_such_loader", "arg": 9, "arg_type": "int", "scene": "res://main.tscn"}
			],
			"names": {
				ids.near: {"name": "Lantern [b]Stand[/b]\n", "category": "prop", "place": "West Gate"},
				"hallucinated_id_42": {"name": "Ghost"},
				"char_watchman": {"name": "Overwritten Clear Item"},
				ids.far: {"name": "box_999999"}
			},
			"items": [
				{"id": "fight_bellkeeper", "name": "Bellkeeper Duel", "category": "fight", "level_id": ids.level, "lines": [{"file": "combat.gd", "start": 3, "end": 6}], "pos": [0.0, 0.8, 0.0]},
				{"id": "conv_watchman", "name": "Watchman Greeting", "category": "conversation", "level_id": ids.level, "lines": [{"file": "story.gd", "start": 3, "end": 10}], "replaces": ["func_story_talk_watchman"]},
				{"id": "bad_oob_lines", "name": "Out Of Range", "category": "conversation", "lines": [{"file": "story.gd", "start": 500, "end": 510}]},
				{"id": "bad_missing_file", "name": "Missing Script", "category": "fight", "lines": [{"file": "nope.gd", "start": 1, "end": 2}]},
				{"id": "bad_missing_node", "name": "Fake Node", "category": "prop", "nodes": ["Courtyard/DoesNotExist"]}
			],
			"merges": [
				{"ids": [ids.near, ids.far], "name": "Too Far Merge"}
			]
		})}
	var ra2 := await CleanMap.build_clean_map(host, pa, "", {
		"ask_fn": stand_in, "model_label": "stand-in:mock", "level_jpg_bytes": tiny_img.save_jpg_to_buffer()
	})
	_check(ra2.ok and str(ra2.map.model_status) == "refined", "Game A Pass 2 stand-in succeeds")
	_check(captured_packet.img_count >= 2 and "picture" in captured_packet.prompt and "story.gd" in captured_packet.prompt, "Pass 2 receives verified render picture and code excerpts")
	_check(ra2.map.levels.size() == 3, "Pass 2 keeps 3 sandbox-verified levels and drops Phantom Floor (got %d)" % ra2.map.levels.size())
	_check(ra2.map.items.has("fight_bellkeeper") and ra2.map.items.has("conv_watchman"), "Pass 2 accepts verified fight and conversation items")
	_check(not ra2.map.items.has("func_story_talk_watchman"), "Verified conversation cleanly replaced raw function item")
	_check(not ra2.map.items.has("bad_oob_lines") and not ra2.map.items.has("bad_missing_file") and not ra2.map.items.has("bad_missing_node") and not ra2.map.items.has("hallucinated_id_42"), "Pass 2 rejects out-of-range lines, missing file, missing node, and unknown ID")
	_check(str(ra2.map.items.char_watchman.name) == "Watchman", "Pass 2 does not overwrite already-clear character")
	_check(str(ra2.map.items.fight_bellkeeper.level_id) == "level_courtyard", "A level ID the model was shown follows the rebuilt levels")
	var stand_item: Dictionary = ra2.map.items.get("prop_courtyard_box_structure_m1_0_0", {})
	_check(str(stand_item.get("name", "")) == "Lantern bStand/b", "Names given to shown IDs reach the rebuilt items, and Pass 2 strips brackets and control chars from labels")
	_check(ra2.map.items.has("prop_courtyard_box_structure_6_0_m5"), "Far-apart merge (>6m) and made-up name 'box_999999' rejected")
	_check(ra2.pass2.get("rejected", []).size() >= 6, "Pass 2 recorded all rejected wrong entries (got %d)" % ra2.pass2.get("rejected", []).size())

	# Game B: Mostly scene-based multi-level game (Lantern Harbor)
	var pb := tmp.path_join("game_scenes")
	_build_scene_game(pb)
	var rb := await CleanMap.build_clean_map(host, pb, "")
	var sb := CleanMap.summarize_counts(rb.map, true)
	_check(rb.ok and int(sb.levels) == 2 and int(sb.made_up) == 0, "Game B (scenes) finds 2 levels and 0 made-up names")
	_check(rb.map.items.has("cargo_crate") and rb.map.items.cargo_crate.parts.size() == 2, "Game B collapses repeated CargoCrate instances with relations")
	_check(rb.map.items.has("harbormaster") and rb.map.items.has("innkeeper"), "Game B finds scene characters")
	_check(rb.map.items.has("screen_hud") and str(rb.map.items.screen_hud.name) == "HUD", "Game B finds UI screen with proper HUD capitalization")
	_check(rb.map.items.has("sound_foghorn"), "Game B finds sound file")
	_check(not rb.map.items.has("prop_harbor_pier_pier_zone") and not rb.map.items.has("prop_lantern_tavern_bar_hall"), "Game B uses container Node3Ds as Places, not dummy Props")

	# Game C: 3D Scooter Race (Coastal Scooter Dash)
	var pc := tmp.path_join("game_scooter")
	_build_scooter_game(pc)
	var rc := await CleanMap.build_clean_map(host, pc, "")
	var sc := CleanMap.summarize_counts(rc.map, true)
	_check(rc.ok and int(sc.levels) == 2 and int(sc.made_up) == 0, "Game C (scooter race) finds 2 tracks and 0 made-up names")
	_check(rc.map.items.has("riderscooter") and rc.map.items.riderscooter.parts.size() == 3, "Game C collapses RiderScooter's 3 sub-parts (Frame, FrontWheel, RearWheel)")
	_check(rc.map.items.has("prop_coastal_loop_boost_pad") and rc.map.items.prop_coastal_loop_boost_pad.parts.size() == 2, "Game C groups repeated BoostPad instances")
	_check(rc.map.items.has("screen_race_hud") and str(rc.map.items.screen_race_hud.name) == "Race HUD", "Game C finds Race HUD")

func test_stable_ids_gone_and_renames(host: Node, tmp: String) -> void:
	var proj := tmp.path_join("stable_proj")
	_build_scene_game(proj)
	var r1 := await CleanMap.build_clean_map(host, proj, "")
	var m1: Dictionary = r1.map
	var ferry_id := "ferryboat"
	var talk_id := "func_harbor_flow_talk_to_innkeeper"
	_check(m1.items.has(ferry_id) and m1.items.has(talk_id), "Initial map contains FerryBoat and talk_to_innkeeper")

	# User renames FerryBoat and talk_to_innkeeper
	var rn1 := CleanMap.apply_user_rename(m1, ferry_id, "Old Salt Ferry")
	var rn2 := CleanMap.apply_user_rename(m1, talk_id, "Innkeeper Rumors")
	_check(rn1.ok and rn2.ok, "User renames succeed")
	# Recreate the file-only fingerprint saved before listing rules were versioned.
	var files := FreeWatch.scan_workspace_mtimes(proj.path_join("game"))
	var paths := files.keys()
	paths.sort()
	var legacy := ""
	for path in paths:
		legacy += "%s|%d|%d\n" % [path, files[path].size, files[path].mtime]
	m1.source_fingerprint = legacy.sha256_text()
	# Old indented maps could exceed the default JSON limit on an unchanged game.
	var saved_path := CleanMap.map_path(proj)
	_write_text(saved_path, JSON.stringify(m1, "  ") + " ".repeat(BoxIO.DEFAULT_MAX_JSON_BYTES))
	_check(CleanMap.load_map(proj).map.items.get(ferry_id, {}).get("name") == "Old Salt Ferry", "A list over 16 MiB loads with its original ID and rename")
	var cm := CleanMap.new()
	await cm.attach(host, proj)
	while cm.is_busy(): await process_frame
	var reopened := CleanMap.load_map(proj)
	_check(cm.stats.runs == 1 and reopened.map.source_fingerprint != m1.source_fingerprint, "Opening unchanged files rebuilds a list saved under old rules")
	_check(reopened.map.items.get(ferry_id, {}).get("name") == "Old Salt Ferry", "The rebuilt list retains the renamed item under its original ID")
	await cm.attach(host, proj)
	while cm.is_busy(): await process_frame
	_check(cm.stats.runs == 1, "Reopening with the current listing rules reuses the saved list")
	cm.dispose()

	var damaged := tmp.path_join("damaged")
	var original := CleanMap.map_path(damaged)
	DirAccess.make_dir_recursive_absolute(damaged)
	_write_text(original, "{broken")
	var repaired := CleanMap.save_map(damaged, m1)
	_check(repaired.ok and "clean_map.json.old" in repaired.get("notice", "") and FileAccess.get_file_as_string(original + ".old") == "{broken", "An unreadable list is backed up with a notice")
	_write_text(original, "{again")
	_check(not CleanMap.save_map(damaged, m1).ok and FileAccess.get_file_as_string(original + ".old") == "{broken" and FileAccess.get_file_as_string(original) == "{again", "Neither unreadable list is lost when the backup already exists")

	# Edit 1: shift script lines down by 15 lines & add a new prop -> IDs and user renames MUST hold!
	var g := proj.path_join("game")
	_write_text(g.path_join("scripts/harbor_flow.gd"), "extends Node\n" + "\n".repeat(15) + """func talk_to_innkeeper() -> Array:
	var lines := [
		"Welcome out of the fog.",
		"The lighthouse keeper left a parcel.",
		"Take the stairs before high tide."
	]
	return lines
""")
	var r2 := await CleanMap.build_clean_map(host, proj, "", {
		"ask_fn": func(_s, _p, _i): return {"raw": JSON.stringify({"names": {talk_id: {"name": "Model Try Overwrite"}}})}
	})
	_check(r2.ok and r2.map.items.has(talk_id), "Function keeps exact same ID after line shift")
	_check(int(r2.map.items[talk_id].lines[0].start) >= 16, "Line range updated cleanly after edit")
	_check(str(r2.map.items[talk_id].name) == "Innkeeper Rumors", "User rename wins over both rebuild and Pass 2 model reply")

	# Edit 2: delete FerryBoat and add a brand-new Kayak at a different spot -> FerryBoat stays GONE, ID never reused!
	var pier_txt := FileAccess.get_file_as_string(g.path_join("levels/harbor_pier.tscn"))
	var cut := pier_txt.find("[node name=\"FerryBoat\"")
	_write_text(g.path_join("levels/harbor_pier.tscn"), pier_txt.substr(0, cut) + """[node name="Kayak" type="MeshInstance3D" parent="."]
transform = Transform3D(1,0,0, 0,1,0, 0,0,1, 10,0,-8)
mesh = SubResource("2")
""")
	var r3 := await CleanMap.build_clean_map(host, proj, "")
	_check(r3.ok and r3.map.items.has(ferry_id), "Deleted item stays in map")
	_check(str(r3.map.items[ferry_id].status) == "gone", "Deleted item is marked status=gone")
	_check(str(r3.map.items[ferry_id].name) == "Old Salt Ferry", "Gone item keeps user rename")
	_check(r3.map.items.has("kayak") and str(r3.map.items.kayak.status) == "present", "New item gets its own fresh ID, never reusing FerryBoat's gone ID")

func test_names_survive_plain_refreshes(host: Node, tmp: String) -> void:
	var proj := tmp.path_join("carry_proj")
	_build_code_game(proj)
	var first := await CleanMap.build_clean_map(host, proj)
	var near := ""; var far := ""; var batch := ""
	for id in first.map.items:
		if str(first.map.items[id].kind) == "batched_scenery": batch = str(id)
		if str(first.map.items[id].kind) == "composite_prop":
			if first.map.items[id].parts.size() == 2: near = str(id)
			else: far = str(id)
	var saved: Dictionary = first.map
	CleanMap.apply_user_rename(saved, far, "Old Anvil"); CleanMap.apply_user_rename(saved, batch, "Cobblestones"); CleanMap.save_map(proj, saved)
	var level_doc := func(names: Array) -> Array:
		return names.map(func(n): return {"name": n, "method": "load_stage", "arg": ["Courtyard", "Vault", "Belfry"].find(n), "arg_type": "int", "scene": "res://main.tscn"})
	var named := await CleanMap.build_clean_map(host, proj, "", {"ask_fn": func(_s, _p, _i): return {"raw": JSON.stringify({
		"levels": level_doc.call(["Courtyard", "Vault"]),
		"names": {near: {"name": "Lantern Stand", "category": "prop"}, "func_combat_run_round": {"name": "Combat Round", "category": "fight"}},
		"items": [{"id": "conv_watchman", "name": "Watchman Greeting", "category": "conversation", "lines": [{"file": "story.gd", "start": 3, "end": 9}], "replaces": ["func_story_talk_watchman"]}]
	})}})
	_check(str(named.map.items[near].name) == "Lantern Stand" and str(named.map.items[far].name) == "Old Anvil", "IDs, model names and user names survive the move from the main scene to code levels")
	_check(not named.map.items.has("func_story_talk_watchman"), "A replaced function is not left behind as gone")
	_check(not named.map.items.values().any(func(it): return str(it.status) == "gone"), "Naming a game whose files did not change marks nothing as gone")
	_check(str(named.map.items[batch].status) == "present" and str(named.map.items[batch].name) == "Cobblestones" and str(named.map.items[batch].level_id) == "level_courtyard", "Batched scenery keeps its ID and user name when its level is loaded again")

	# A plain refresh after an unrelated edit and a line shift keeps everything Pass 2 found.
	var story := proj.path_join("game/story.gd")
	_write_text(story, FileAccess.get_file_as_string(story).replace("extends RefCounted\n", "extends RefCounted\n\n\n\n"))
	var plain := await CleanMap.build_clean_map(host, proj)
	var conv: Dictionary = plain.map.items.get("conv_watchman", {})
	_check(plain.map.levels.size() == 2 and str(conv.get("status", "")) == "present" and int(conv.lines[0].start) == 6, "A plain refresh keeps levels and conversations and follows moved lines")
	_check(str(plain.map.items.func_combat_run_round.name) == "Combat Round" and str(plain.map.items.func_combat_run_round.category) == "fight", "A plain refresh keeps model names and categories")
	_check(str(plain.map.items[near].name) == "Lantern Stand" and not plain.map.items.has("func_story_talk_watchman"), "A plain refresh does not bring back raw names or replaced functions")

	# A later answer with only the new level adds it to the known ones.
	var grown := await CleanMap.build_clean_map(host, proj, "", {"ask_fn": func(_s, _p, _i): return {"raw": JSON.stringify({"levels": level_doc.call(["Belfry"])})}})
	_check(grown.map.levels.map(func(lv): return str(lv.id)) == ["level_courtyard", "level_vault", "level_belfry"], "New code levels join the known ones")

	# A build step that breaks the script keeps the levels and their items.
	var game_gd := proj.path_join("game/game.gd"); var good := FileAccess.get_file_as_string(game_gd)
	_write_text(game_gd, good + "\nfunc broken(:\n")
	var broken := await CleanMap.build_clean_map(host, proj)
	_check(broken.map.levels.size() == 3 and str(broken.map.items.char_watchman.status) == "present", "A briefly broken game keeps its known levels and items")
	_write_text(game_gd, good)
	DirAccess.remove_absolute(story)
	var cut := await CleanMap.build_clean_map(host, proj)
	_check(cut.map.levels.size() == 3 and str(cut.map.items.conv_watchman.status) == "gone", "A conversation whose file is deleted is gone")

func test_unsent_naming_request_is_dropped(host: Node, tmp: String) -> void:
	var calls := {"n": 0}
	var ask := func(_s, _p, _i): calls.n += 1; return {"raw": "{\"names\":{}}"}
	var allowed := func(): return true
	for blocked_by in ["missing main scene", "failed snapshot", "closed view"]:
		calls.n = 0
		var proj := tmp.path_join("dropped_" + blocked_by.replace(" ", "_"))
		_build_scene_game(proj)
		var settings := proj.path_join("game/project.godot"); var ready_text := FileAccess.get_file_as_string(settings)
		if blocked_by == "missing main scene": _write_text(settings, "config_version=5\n")
		var cm := CleanMap.new(); var board := Node.new(); root.add_child(board)
		await cm.attach(board, proj); cm.cancel()
		while cm._pump_queued: await process_frame
		var copies := proj.path_join("copies"); var locked := [copies.path_join("snap_0"), copies.path_join("snap_1"), copies]
		if blocked_by == "failed snapshot":
			# Read-only folders make the copy fail.
			for d in locked: DirAccess.make_dir_recursive_absolute(d)
			for d in locked: FileAccess.set_unix_permissions(d, 0x16D) # 0555
			cm._work_root = copies
		cm.request_names(ask, allowed)
		if blocked_by == "closed view": root.remove_child(board)
		while cm._pump_queued or cm.is_busy(): await process_frame
		_check(calls.n == 0 and cm.current_map.is_empty(), "A %s stops the naming request (calls=%d)" % [blocked_by, calls.n])
		if blocked_by == "missing main scene": _write_text(settings, ready_text)
		if blocked_by == "failed snapshot":
			for d in locked: FileAccess.set_unix_permissions(d, 0x1C0) # 0700
		if blocked_by == "closed view": root.add_child(board)
		for i in 2:
			cm.request_refresh(true)
			while cm._pump_queued or cm.is_busy(): await process_frame
		_check(not cm.current_map.is_empty() and calls.n == 0, "Ordinary refreshes after a %s update the list without a model call (calls=%d)" % [blocked_by, calls.n])
		cm.request_names(ask, allowed, true)
		while cm._pump_queued or cm.is_busy(): await process_frame
		cm.request_refresh(true)
		while cm._pump_queued or cm.is_busy(): await process_frame
		_check(calls.n == 1 and str(cm.current_map.model_status) == "refined", "Name items after a %s asks once (calls=%d)" % [blocked_by, calls.n])
		cm.dispose(); board.free()

func test_cancel_rename_and_switch(host: Node, tmp: String) -> void:
	var proj := tmp.path_join("race_proj")
	_build_scene_game(proj)
	await CleanMap.build_clean_map(host, proj)
	var saved := FileAccess.get_file_as_string(CleanMap.map_path(proj))
	for stop_at in ["probe", "reply"]:
		var state := {"stop": false, "checks": 0, "asked": false}
		var res := await CleanMap.build_clean_map(host, proj, "", {
			"cancelled": func():
				state.checks += 1
				return state.stop or (stop_at == "probe" and state.checks > 2),
			"ask_fn": func(_s, _p, _i): state.asked = true; state.stop = true; return {"raw": "{}"}
		})
		_check(not res.ok and state.asked == (stop_at == "reply") and FileAccess.get_file_as_string(CleanMap.map_path(proj)) == saved, "A refresh stopped at the %s saves nothing" % stop_at)

	# A rename saved while the model is answering wins.
	var renamed := await CleanMap.build_clean_map(host, proj, "", {"ask_fn": func(_s, _p, _i):
		var m: Dictionary = CleanMap.load_map(proj).map
		CleanMap.apply_user_rename(m, "ferryboat", "Night Ferry"); CleanMap.save_map(proj, m)
		return {"raw": "{}"}
	})
	_check(str(renamed.map.items.ferryboat.name) == "Night Ferry" and str(CleanMap.load_map(proj).map.items.ferryboat.name) == "Night Ferry", "A rename made during a refresh is kept")

	# One rename lands before the reply, one while the reply is being merged.
	var naming := CleanMap.new(); var naming_board := Node.new(); root.add_child(naming_board)
	await naming.attach(naming_board, proj)
	naming.request_refresh(true)
	while naming._pump_queued or naming.is_busy(): await process_frame
	var unclear: Array = naming.current_map.items.keys().filter(func(id): return bool(naming.current_map.items[id].get("unclear", false)))
	_check(unclear.size() >= 2, "The harbor has two unclear items to name (got %s)" % str(unclear))
	var asked := {"n": 0}
	naming.request_names(func(_s, _p, _i):
		asked.n += 1
		await process_frame
		naming.rename_item("harbormaster", "Captain Reed")
		naming.rename_item.call_deferred(unclear[0], "My Crate")
		return {"raw": JSON.stringify({"names": {unclear[0]: {"name": "Model Crate"}, unclear[1]: {"name": "Mooring Post"}}})}
	, func(): return true, true)
	while naming._pump_queued or naming.is_busy(): await process_frame
	for map in [naming.current_map, CleanMap.load_map(proj).map]:
		var names := ["harbormaster", unclear[0], unclear[1]].map(func(id): return str(map.items[id].name))
		_check(asked.n == 1 and names == ["Captain Reed", "My Crate", "Mooring Post"], "Renames during naming win and the model's other names land (asked %d, got %s)" % [asked.n, str(names)])
	naming.dispose(); naming_board.free()

	# Switching projects mid-refresh never shows or saves the old project's map.
	var other := tmp.path_join("race_other")
	_build_scooter_game(other)
	await CleanMap.build_clean_map(host, other)
	var other_saved := FileAccess.get_file_as_string(CleanMap.map_path(other))
	var cm := CleanMap.new(); var board := Node.new(); root.add_child(board)
	await cm.attach(board, proj)
	cm.request_refresh(true)
	while not cm._running: await process_frame
	await cm.attach(board, other)
	while cm.is_busy(): await process_frame
	_check(str(cm.current_map.title) == "Coastal Scooter Dash" and FileAccess.get_file_as_string(CleanMap.map_path(other)) == other_saved, "A refresh of the previous project is dropped")
	cm.dispose(); board.free()

func _row_center(board, id: String) -> Vector2:
	board._live_view.set_highlight(id)
	var result: Array = await board._live_view.selection_ready
	var r: Array = result[1]
	_check(r.size() == 4, "The live view outlines row %s" % id)
	if r.is_empty(): return Vector2.ZERO
	return Vector2(r[0] + r[2] * 0.5, r[1] + r[3] * 0.5)

func _click_id(board, point: Vector2) -> String:
	board.pick_view_pixel(point)
	var result: Array = await board._live_view.selection_ready
	return "" if str(result[0]).is_empty() else board.selected_item

func test_code_shapes_backdrops_and_shared_names(host: Node, tmp: String) -> void:
	for real_name in ["rock_face", "wall_facade", "shop_facade"]:
		_check(not CleanMap.is_made_up_name(real_name), "%s is a real name" % real_name)
	_check(CleanMap.is_made_up_name("box_143541") and CleanMap.is_made_up_name("wall_2a9b0c"), "Names with a hash are made up")

	var proj := tmp.path_join("shapes_proj")
	_build_scooter_game(proj)
	var g := proj.path_join("game")
	_write_text(g.path_join("project.godot"), FileAccess.get_file_as_string(g.path_join("project.godot")) + "[rendering]\nrenderer/rendering_method=\"gl_compatibility\"\n")
	_write_text(g.path_join("boss.gd"), "extends CharacterBody3D\n")
	_write_text(g.path_join("tracks/coastal_loop.tscn"), """[gd_scene load_steps=5 format=3]
[ext_resource type="Script" path="res://scripts/course.gd" id="1"]
[ext_resource type="Script" path="res://boss.gd" id="2"]
[sub_resource type="BoxMesh" id="3"]
[sub_resource type="BoxMesh" id="4"]
size = Vector3(90, 0.2, 90)
[node name="CoastalLoop" type="Node3D"]
script = ExtResource("1")
[node name="Cam" type="Camera3D" parent="."]
transform = Transform3D(1,0,0, 0,0.8,0.6, 0,-0.6,0.8, 0,7,9)
[node name="CoastRoad" type="MeshInstance3D" parent="."]
mesh = SubResource("4")
[node name="TrafficCone" type="MeshInstance3D" parent="."]
transform = Transform3D(1,0,0, 0,1,0, 0,0,1, 0,0.6,0)
mesh = SubResource("3")
[node name="Rival" type="CharacterBody3D" parent="."]
transform = Transform3D(1,0,0, 0,1,0, 0,0,1, 3,0.6,0)
[node name="Champion" type="CharacterBody3D" parent="."]
transform = Transform3D(1,0,0, 0,1,0, 0,0,1, -3,0.6,0)
script = ExtResource("2")
""")
	_write_text(g.path_join("scripts/course.gd"), """extends Node3D
func _ready() -> void:
	var crate := MeshInstance3D.new()
	crate.mesh = BoxMesh.new()
	crate.position = Vector3(-20, 0.5, -12)
	add_child(crate)
	var water := MeshInstance3D.new()
	var plane := PlaneMesh.new(); plane.size = Vector2(200, 200)
	water.mesh = plane
	water.position = Vector3(-20, -1, -12)
	add_child(water)
""")
	_write_text(g.path_join("tracks/city_sprint.tscn"), """[gd_scene load_steps=2 format=3]
[ext_resource type="Script" path="res://boss.gd" id="1"]
[node name="CitySprint" type="Node3D"]
[node name="Rival" type="CharacterBody3D" parent="."]
transform = Transform3D(1,0,0, 0,1,0, 0,0,1, 7,0,0)
[node name="Champion" type="CharacterBody3D" parent="."]
transform = Transform3D(1,0,0, 0,1,0, 0,0,1, 9,0,0)
script = ExtResource("1")
""")
	var res := await CleanMap.build_clean_map(host, proj)
	var shapes: Array = res.map.items.values().filter(func(it): return str(it.kind) == "composite_prop")
	_check(shapes.size() == 2 and shapes.all(func(it): return it.nodes.size() == 1 and not str(it.name).begins_with("@")), "Unnamed code shapes are listed, with the big one apart from the crate inside it (got %s)" % str(shapes.map(func(it): return [it.name, it.nodes])))
	var again := await CleanMap.build_clean_map(host, proj)
	_check(again.map.items.values().all(func(it): return str(it.status) == "present"), "Unnamed code shapes keep their IDs on a refresh")
	var rivals: Array = res.map.items.values().filter(func(it): return str(it.name) == "Rival")
	_check(rivals.size() == 2 and str(rivals[0].level_id) != str(rivals[1].level_id), "Unrelated characters with one name stay separate per level")
	var champions: Array = res.map.items.values().filter(func(it): return str(it.name) == "Champion")
	var city := CleanMap.level_pick_targets(res.map, "level_city_sprint").filter(func(t): return str(t.name) == "Champion")
	_check(champions.size() == 1 and city.size() == 1 and float(city[0].pos[0]) == 9.0, "A character sharing its script is one item, clickable where it stands in each level")

	var studio = Studio.new(); root.add_child(studio)
	var board = FreeBoard.new(); root.add_child(board)
	await board.open(studio, proj)
	while board._clean_map.is_busy(): await process_frame
	var shown: Dictionary = await board.select_level_by_id("level_coastal_loop")
	_check(shown.ok, "Track renders (%s)" % str(board.last_view.get("error", "")))
	var road := ""; var cone := ""
	for it in board.last_view.get("items", []):
		if not bool(it.get("clean_map_target", false)): continue
		if str(it.name) == "Coast Road": road = it.id
		if str(it.name) == "Traffic Cone": cone = it.id
	_check(not road.is_empty() and not cone.is_empty(), "The large road and the small cone are both click targets")
	var mid := await _row_center(board, cone)
	_check(await _click_id(board, mid) == cone, "The road does not cover the cone")
	_check(await _click_id(board, Vector2(640, 670)) == road, "Clicking bare road selects the road")
	_check(await _click_id(board, mid) == cone, "Clicking through the road outline selects the foreground cone")
	board.close_board(); studio.queue_free()
	await process_frame

func test_play_visits_chat_context_and_overlay(host: Node, tmp: String) -> void:
	var proj := tmp.path_join("play_ctx_proj")
	_build_code_game(proj)
	var dirs := FreeMake.layout(proj)
	# A scene only Play reached, and a scripted actor that must not become a level.
	_write_text(dirs.game.path_join("bonus/cellar.tscn"), "[gd_scene load_steps=2 format=3]\n[sub_resource type=\"BoxMesh\" id=\"1\"]\n[node name=\"SecretCellar\" type=\"Node3D\"]\n[node name=\"WineRack\" type=\"MeshInstance3D\" parent=\".\"]\nmesh = SubResource(\"1\")\n")
	_write_text(dirs.game.path_join("hero.gd"), "extends CharacterBody3D\n")
	_write_text(dirs.game.path_join("game.gd"), FileAccess.get_file_as_string(dirs.game.path_join("game.gd")) + """
var _ticks := 0
func _process(_dt: float) -> void:
	_ticks += 1
	if _ticks == 3:
		var hero := CharacterBody3D.new(); hero.name = "Hero"; hero.set_script(load("res://hero.gd")); add_child(hero)
	if _ticks == 6: get_tree().change_scene_to_file("res://bonus/" + "cellar" + ".tscn")
""")
	var played := await Sandbox.run_command(host, {"game_ro_dir": dirs.game, "home_dir": dirs.saves, "timeout_ms": 30000, "argv": ["godot", "--headless", "--path", "/work", "--script", "/opt/grove/helpers/play_boot.gd", "--", "--max-frames", "20"]})
	var pout := FreeMake.inspect_play_outputs(proj)
	_check(pout.visited_levels.map(func(v): return str(v.scene)) == ["res://main.tscn", "res://bonus/cellar.tscn"], "Play records scene changes only (got %s, exit %s)" % [str(pout.visited_levels), str(played.get("exit_code"))])
	_check(pout.runtime_items.any(func(r): return str(r.name) == "Hero"), "A scripted actor is a runtime item, not a level")

	var packet := {"prompt": ""}
	var res := await CleanMap.build_clean_map(host, proj, "", {"play_outputs": pout, "ask_fn": func(_s, p, _i): packet.prompt = p; return {"raw": "{}"}})
	var secret_lv := {}
	for lv in res.map.levels:
		if str(lv.name) == "Secret Cellar": secret_lv = lv
	_check(not secret_lv.is_empty() and str(secret_lv.scene) == "res://bonus/cellar.tscn" and res.map.items.values().any(func(it): return str(it.name) == "Wine Rack"), "A scene reached in Play is a level with items")
	_check(not packet.prompt.is_empty() and "Cellar" not in packet.prompt.get_slice("\nCode:", 0) and "Wine Rack" not in packet.prompt, "Levels known only from Play are not sent to the model")
	var rack_id := str(res.map.items.values().filter(func(it): return str(it.name) == "Wine Rack")[0].id)
	_check(str(CleanMap.item_chat_context(res.map, rack_id).level).is_empty(), "Chat context leaves out a level name known only from Play")

	# Selected-item chat context & overlay diff scoping for a CleanMap item NOT in raw idx.items
	var ctx := CleanMap.item_chat_context(res.map, "func_story_talk_watchman")
	_check(not ctx.is_empty() and ctx.lines.size() == 1 and str(ctx.lines[0].file) == "story.gd", "item_chat_context includes exact file and line range")
	var raw_idx := Index.index_project(dirs.game)
	_check(not raw_idx.items.has("func_story_talk_watchman"), "CleanMap function item is not in raw idx.items")
	var snap := FreeMake._workspace_snapshot(raw_idx, "func_story_talk_watchman", ctx)
	_check("story.gd:3-9" in snap or "story.gd:3-10" in snap, "_workspace_snapshot injects exact lines for selected CleanMap item")
	var ov := FreeMake.open_overlay(proj, "ctx_ov")
	BoxIO.write_regular_text(ov.upper, "story.gd", "extends RefCounted\n# edited\n")
	BoxIO.write_regular_text(ov.upper, "combat.gd", "extends RefCounted\n# other\n")
	var diff := FreeMake.diff_overlay(proj, ov, "func_story_talk_watchman", raw_idx, ctx)
	_check("story.gd" in diff.selected_changed and "combat.gd" in diff.other_changed, "diff_overlay scopes selected CleanMap item's files cleanly")

	# Unapplied overlay CleanMap build never writes into game/ or overlay/upper/
	var g_before := _dir_digest(dirs.game)
	var u_before := _dir_digest(ov.upper)
	var r_ov := await CleanMap.build_clean_map(host, proj, ov.upper)
	_check(r_ov.ok and _dir_digest(dirs.game) == g_before and _dir_digest(ov.upper) == u_before, "CleanMap on unapplied overlay writes nothing into game/ or overlay/upper/")
	FreeMake.discard_overlay(ov)

func test_free_board_levels_picking_and_async(host: Node, tmp: String, turns := false) -> void:
	var proj := tmp.path_join("board_proj")
	_build_code_game(proj)
	var dirs := FreeMake.layout(proj)
	var studio = Studio.new()
	root.add_child(studio)
	var board = FreeBoard.new()
	var p2_calls := {"n": 0}
	board.clean_map_naming_override = func(_sys: String, _prompt: String, _imgs: Array) -> Dictionary:
		p2_calls.n += 1
		return {"raw": JSON.stringify({
			"levels": [
				{"name": "Courtyard", "method": "load_stage", "arg": 0, "arg_type": "int", "scene": "res://main.tscn"},
				{"name": "Vault", "method": "load_stage", "arg": 1, "arg_type": "int", "scene": "res://main.tscn"}
			],
			"items": [
				{"id": "conv_watchman", "name": "Watchman Greeting", "category": "conversation", "level_id": "level_courtyard", "lines": [{"file": "story.gd", "start": 3, "end": 10}], "replaces": ["func_story_talk_watchman"]}
			]
		})}
	root.add_child(board)
	board.open(studio, proj)
	# Wait for background low-priority CleanMap attach refresh to complete
	var deadline := Time.get_ticks_msec() + 30000
	while (board._clean_map.is_busy() or board._clean_map.current_map.is_empty() or board._view_busy) and Time.get_ticks_msec() < deadline:
		await process_frame

	_check(board._has_clean_map(), "FreeBoard populated CleanMap asynchronously on open")
	var settle := func() -> void:
		var until := Time.get_ticks_msec() + 30000
		await process_frame
		while (board._clean_map.is_busy() or board._view_busy) and Time.get_ticks_msec() < until: await process_frame
	await settle.call()
	_check(p2_calls.n == 0, "Opening a project asks no model")
	_check("your local model" in board._name_items_btn.tooltip_text or "AI setup" in board._name_items_btn.tooltip_text, "Name items says where data goes")
	board._name_items_btn.pressed.emit()
	await settle.call()
	_check(p2_calls.n == 1 and str(board._clean_map_data().model_status) == "refined", "Name items asks the model once")
	_check(board._level_pick.visible and board._level_pick.item_count == 2, "Level picker shows Courtyard and Vault (got %d)" % board._level_pick.item_count)

	if turns:
		await _check_board_turns(host, tmp, board, proj, dirs, p2_calls, settle)
	else:
		await _check_board_picking(board, settle)
		await _check_save_notice(board, proj, tmp, settle)
	board._clean_map.cancel()
	board.close_board()
	studio.queue_free()
	await process_frame

func _check_save_notice(board, proj: String, tmp: String, settle: Callable) -> void:
	_write_text(CleanMap.map_path(proj), "{broken")
	board._clean_map.request_refresh(true)
	await settle.call()
	var notice: String = board._status_lbl.text
	_check("clean_map.json.old" in notice, "A damaged list shows the backup notice (got %s)" % notice)
	board._notice_until_ms = Time.get_ticks_msec() + 60000
	await board._on_refresh(false)
	_check(board._status_lbl.text == notice, "Loading the view keeps the backup notice (got %s)" % board._status_lbl.text)
	board._notice_until_ms = Time.get_ticks_msec()
	await process_frame
	await process_frame
	_check(board._status_lbl.text.begins_with("View updated"), "The latest status returns after the notice (got %s)" % board._status_lbl.text)
	board._clean_map.save_notice.emit(notice)
	board._set_status("Could not load 3D view.", board.host.RED)
	_check(board._status_lbl.text == "Could not load 3D view.", "An error replaces the backup notice")
	board._clean_map.save_notice.emit(notice)
	await board._switch_project_dir(tmp.path_join("empty_proj"))
	_check(board._status_lbl.text != notice, "Another project does not show the backup notice")

func _check_board_picking(board, settle: Callable) -> void:
	# A click is ignored while a render runs, so the picker and picture always agree.
	var before_level: String = board._selected_level_id
	board._view_busy = true
	var ignored: Dictionary = await board.select_level_by_id("level_vault")
	board._view_busy = false
	_check(not ignored.ok and board._selected_level_id == before_level, "Choosing a level during a render changes nothing")

	# Switch to Level 0 (Courtyard) and click Watchman
	var sw0: Dictionary = await board.select_level_by_id("level_courtyard")
	_check(sw0.ok and not board.last_view.jpg_bytes.is_empty(), "FreeBoard renders Courtyard inside closed read-only bwrap")
	var click0 := await _row_center(board, "char_watchman")
	_check(await _click_id(board, click0) == "char_watchman", "Picking level 0 selects char_watchman")
	_check(board._item_tree.get_selected().get_metadata(0) == "char_watchman", "Selected row matches the hit")

	# The right-most batched block stands clear of other items: clicking it selects the scenery.
	var batch_ids := []
	for id in board._clean_map_data().items:
		var bit: Dictionary = board._clean_map_data().items[id]
		if str(bit.kind) == "batched_scenery" and str(bit.level_id) == "level_courtyard" and str(bit.status) == "present": batch_ids.append(str(id))
	var pic := Image.new(); pic.load_jpg_from_buffer(board.last_view.jpg_bytes)
	var block_px := Vector2(-1, -1)
	for x in range(pic.get_width() - 1, -1, -1):
		for y in pic.get_height():
			var c := pic.get_pixel(x, y)
			if c.r > 0.8 and c.g < 0.2 and c.b > 0.8: block_px = Vector2(x - 6, y + 6); break
		if block_px.x >= 0.0: break
	_check(not batch_ids.is_empty() and block_px.x >= 0.0, "The Courtyard picture shows a batched block")
	_check(await _click_id(board, block_px) in batch_ids and board.selected_item in batch_ids and board._clean_map_data().items[board.selected_item].pos[0] > 0, "Clicking a batched block selects the right hand copy (got %s at %s)" % [board.selected_item, block_px])
	_check(await _click_id(board, Vector2(2, 2)) not in batch_ids, "Clicking away from every block does not select the scenery")

	# Switch to Level 1 (Vault) and click Archivist
	var sw1: Dictionary = await board.select_level_by_id("level_vault")
	_check(sw1.ok and not board.last_view.jpg_bytes.is_empty(), "FreeBoard renders Vault inside closed read-only bwrap")
	var click1 := await _row_center(board, "char_archivist")
	_check(await _click_id(board, click1) == "char_archivist", "Picking level 1 selects char_archivist")
	_check(board._item_tree.get_selected().get_metadata(0) == "char_archivist", "Selected row matches the hit")

	# Turning the camera on a level changes the rendered angle; choosing a level resets it.
	var cam_before: Dictionary = board.last_view.meta.camera
	board._orbit(10.0, 5.0, 0.0)
	await settle.call()
	var cam_after: Dictionary = board.last_view.meta.camera
	_check(absf(angle_difference(deg_to_rad(float(cam_before.yaw) + 10.0), deg_to_rad(float(cam_after.yaw)))) < 0.01 and absf(float(cam_after.pitch) - clampf(float(cam_before.pitch) + 5.0, -55.0, 80.0)) < 0.3, "A small turn on a level starts from the angle on screen (yaw %s to %s)" % [cam_before.yaw, cam_after.yaw])

	# A picture whose level was replaced by a newer map can still be clicked.
	board.last_view.level_id = "level_replaced"
	board.selected_item = ""
	board._on_selection_ready("char_archivist", [10, 10, 20, 20], true)
	_check(board.selected_item == "char_archivist", "A picture of a replaced level still selects known items")

	# An object the map does not know says so instead of selecting a made-up ID.
	var kept: String = board.selected_item
	board._on_selection_ready("@MeshInstance3D@99", [10, 10, 20, 20], true)
	_check(board.selected_item == kept, "Clicking an untracked object selects nothing")
	var sharing: Array = board._clean_map_data().items.values().filter(func(it): return str(it.level_id) == "level_courtyard" and str(it.category) == "prop").slice(0, 2)
	for it in sharing: it.nodes.append("Shared/Batch")
	board._on_selection_ready("Shared/Batch", [10, 10, 20, 20], true)
	_check(sharing.size() == 2 and board.selected_item == kept, "A batch listed by two items selects neither")
	for it in sharing: it.nodes.erase("Shared/Batch")

	# A map update while an item of another level is selected leaves the chosen level alone.
	await board.select_level_by_id("level_courtyard")
	board._clean_map.map_updated.emit(board._clean_map_data())
	await settle.call()
	_check(board.selected_item == "char_archivist" and board._selected_level_id == "level_courtyard" and str(board._level_pick.get_selected_metadata()) == "level_courtyard" and str(board.last_view.get("level_id", "")) == "level_courtyard", "A map update keeps the chosen level when the selected item is in another (got %s)" % board._selected_level_id)

func _check_board_turns(host: Node, tmp: String, board, proj: String, dirs: Dictionary, p2_calls: Dictionary, settle: Callable) -> void:
	# Non-blocking on_step returns immediately (< 50 ms), skips Pass 2 while busy=true,
	# and upgrades to Pass 2 once busy=false without re-snapshotting on main thread.
	var ov := FreeMake.open_overlay(proj, "async_ov")
	BoxIO.write_regular_text(ov.upper, "story.gd", FileAccess.get_file_as_string(dirs.game.path_join("story.gd")) + "\n# touch\n")
	p2_calls.n = 0
	board.busy = true
	var t0 := Time.get_ticks_msec()
	board._clean_map.on_step({"project_dir": proj, "overlay": ov, "step": 1})
	var step_ms := Time.get_ticks_msec() - t0
	_check(step_ms < 250, "on_step returns immediately without blocking build (took %d ms)" % step_ms)
	var d_busy := Time.get_ticks_msec() + 20000
	while board._clean_map.is_busy() and Time.get_ticks_msec() < d_busy:
		await process_frame
	_check(p2_calls.n == 0 and str(board._clean_map.current_map.model_status) == "not_asked", "A refresh during a build asks no model (calls=%d)" % p2_calls.n)
	board.busy = false
	FreeMake.discard_overlay(ov)
	await settle.call()

	# A sent turn names once; Stop, Apply, Undo and Redo never do.
	board.ask_override = func(_sys: String, _prompt: String, _imgs: Array) -> Dictionary:
		return {"raw": "=== FILE: notes.gd ===\nextends Node\n=== END FILE ==="} if board.overlay.is_empty() or not FileAccess.file_exists(str(board.overlay.upper).path_join("notes.gd")) else {"raw": "Added notes."}
	board._prompt_edit.text = "Add notes"
	await board._on_send()
	await settle.call()
	_check(p2_calls.n == 1, "A finished turn asks for names once (calls=%d)" % p2_calls.n)
	await board._on_apply()
	await settle.call()
	_check(board.overlay.is_empty() and p2_calls.n == 1 and str(board._clean_map_data().model_status) == "refined", "Apply asks no model and preserves refined model_status across mtime changes (got %s)" % str(board._clean_map_data().model_status))
	await board._on_undo()
	await settle.call()
	_check(p2_calls.n == 1 and board._clean_map_data().levels.size() == 2 and str(board._clean_map_data().items.conv_watchman.status) == "present", "Undo asks no model and keeps known levels and conversations")
	await board._on_redo()
	await settle.call()
	_check(p2_calls.n == 1, "Redo asks no model")
	board._clean_map.request_refresh(true)
	board._on_stop()
	await settle.call()
	_check(p2_calls.n == 1 and str(board._clean_map_data().source_fingerprint) == CleanMap._compute_fingerprint(FreeWatch.scan_workspace_mtimes(dirs.game)), "Stop leaves an up-to-date map without asking a model")

	# Passing pre-built snap_dir to build_clean_map reuses it without re-snapshotting; silent call_ctx passed to model.ask_free
	var snap_test := tmp.path_join("pre_snap")
	var sr := FreeWatch.make_readonly_snapshot(dirs.game, "", dirs.godot_cache, snap_test)
	_check(sr.ok, "Pre-built snapshot created")
	_write_text(snap_test.path_join("sentinel_reuse.txt"), "kept")
	var spy_script := GDScript.new()
	spy_script.source_code = """extends Node
var efforts := ["low", "high"]
var captured_ctx := {}
var captured_model := ""
func vision_capability(_cfg: Dictionary, _m: String) -> Dictionary: return {"supported": true}
func ask_free(_sys: String, _q: String, _imgs: Array = [], m: String = "", _cfg: Dictionary = {}, call_ctx: Dictionary = {}) -> Dictionary:
	captured_ctx = call_ctx.duplicate(true); captured_model = m
	return {"raw": "{}"}
"""
	spy_script.reload()
	var spy_model := Node.new(); spy_model.set_script(spy_script)
	var fake_mhost := Node.new(); fake_mhost.set_script(GDScript.new())
	var fh_script := GDScript.new()
	fh_script.source_code = "extends Node\nvar model: Node\nvar ai_model := \"big-model\"\n"
	fh_script.reload()
	fake_mhost.set_script(fh_script); fake_mhost.set("model", spy_model)
	root.add_child(fake_mhost); fake_mhost.add_child(spy_model)
	var r_snap := await CleanMap.build_clean_map(host, proj, "", {
		"snap_dir": snap_test, "skip_sandbox_probe": true, "no_save": true,
		"ask_fn": CleanMap.naming_ask(fake_mhost)
	})
	_check(r_snap.ok and FileAccess.file_exists(snap_test.path_join("sentinel_reuse.txt")), "build_clean_map reuses caller-supplied snap_dir without re-snapshotting")
	var got_ctx: Dictionary = spy_model.get("captured_ctx")
	_check(str(got_ctx.get("effort", "")) == "low" and str(spy_model.get("captured_model")) == "big-model" and got_ctx.get("on_delta") is Callable and got_ctx.on_delta.is_valid(), "Naming uses the chosen model at its lowest effort with silent stream callbacks")
	fake_mhost.queue_free()
	Sandbox.remove_tree(snap_test)


func test_scenery_characters_and_areas(host: Node, tmp: String) -> void:
	# 1a: parse_model_json handles prose around fenced or plain JSON objects
	var pj1 := CleanMap.parse_model_json("Here is the map:\n```json\n{\"names\":{\"a\":{\"name\":\"Lantern\"}}}\n```\nDone.")
	var pj2 := CleanMap.parse_model_json("Result: {\"levels\":[]} thanks")
	_check(pj1.ok and pj1.doc.has("names") and pj2.ok and pj2.doc.has("levels"), "parse_model_json extracts JSON wrapped in prose or fences")

	# 1b + 1c + 1e: Stand-in Game 1 (direct MultiMesh + nested Skeleton3D + moving limbs + rotating prop + 3 code-built chambers + 2-arg decoy)
	var p1 := tmp.path_join("standin_diorama")
	FreeMake.init_project(p1)
	var g1 := p1.path_join("game")
	_write_text(g1.path_join("project.godot"), "config_version=5\n[application]\nconfig/name=\"Sun Court\"\nrun/main_scene=\"res://main.tscn\"\n")
	_write_text(g1.path_join("main.tscn"), "[gd_scene load_steps=2 format=3]\n[ext_resource type=\"Script\" path=\"res://main.gd\" id=\"1\"]\n[node name=\"Root\" type=\"Node3D\"]\nscript = ExtResource(\"1\")\n")
	_write_text(g1.path_join("rules.gd"), "extends RefCounted\nstatic func score_gems(n: int) -> int:\n\tvar v := n * 10\n\tif v < 0: return 0\n\treturn v\n")
	_write_text(g1.path_join("sentinel.gd"), """extends Node3D
var _t := 0.0
var _a: Node3D
var _b: Node3D
func _ready() -> void:
	var torso := MeshInstance3D.new(); torso.name = "Torso"; torso.mesh = BoxMesh.new(); torso.position = Vector3(0, 1.0, 0); add_child(torso)
	_a = Node3D.new(); _a.name = "LeftArm"; _a.position = Vector3(-0.4, 1.2, 0); add_child(_a)
	var ma := MeshInstance3D.new(); ma.mesh = BoxMesh.new(); ma.mesh.size = Vector3(0.2, 0.6, 0.2); _a.add_child(ma)
	_b = Node3D.new(); _b.name = "RightArm"; _b.position = Vector3(0.4, 1.2, 0); add_child(_b)
	var mb := MeshInstance3D.new(); mb.mesh = BoxMesh.new(); mb.mesh.size = Vector3(0.2, 0.6, 0.2); _b.add_child(mb)
func _process(dt: float) -> void:
	_t += maxf(dt, 0.03) * 4.0
	if _a: _a.rotation.x = sin(_t) * 0.5
	if _b: _b.rotation.x = -sin(_t) * 0.5
""")
	_write_text(g1.path_join("windmill.gd"), """extends Node3D
func _ready() -> void:
	var blade := MeshInstance3D.new(); blade.name = "Blade"; blade.mesh = BoxMesh.new(); blade.mesh.size = Vector3(2.0, 0.2, 0.1); add_child(blade)
func _process(dt: float) -> void:
	rotate_z(maxf(dt, 0.03) * 1.5)
""")
	_write_text(g1.path_join("main.gd"), """extends Node3D
const Sentinel = preload("res://sentinel.gd")
const Windmill = preload("res://windmill.gd")
const CHAMBERS := ["Sun Court", "Amber Vault", "Bell Spire"]
const DECOY := ["Slime", "Bat"]
var cur: Node3D
func _ready() -> void:
	open_chamber(0)
func spawn_foe(idx: int, pos: Vector3) -> void:
	var f := Node3D.new(); f.name = DECOY[idx % DECOY.size()]; f.position = pos; add_child(f)
func _add_mm(par: Node3D, nm: String, mesh: Mesh, xfs: Array) -> void:
	var mmi := MultiMeshInstance3D.new(); mmi.name = nm
	var mm := MultiMesh.new(); mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mesh; mm.instance_count = xfs.size()
	for i in xfs.size(): mm.set_instance_transform(i, xfs[i])
	mmi.multimesh = mm; par.add_child(mmi)
func open_chamber(idx: int) -> void:
	if is_instance_valid(cur): remove_child(cur); cur.queue_free()
	var c := clampi(idx, 0, CHAMBERS.size() - 1)
	cur = Node3D.new(); cur.name = CHAMBERS[c]; add_child(cur)
	var bm := BoxMesh.new(); var cm := CylinderMesh.new()
	_add_mm(cur, "Floor", bm, [Transform3D(Basis.from_scale(Vector3(28, 0.4, 28)), Vector3(0, -0.2, 0))])
	if c == 0:
		_add_mm(cur, "Blocks", bm, [Transform3D(Basis.from_scale(Vector3(1.2, 3.0, 1.2)), Vector3(-6, 1.5, -3)), Transform3D(Basis.from_scale(Vector3(2.2, 1.1, 1.2)), Vector3(6, 0.55, -3))])
		_add_mm(cur, "Posts", cm, [Transform3D(Basis.from_scale(Vector3(2.0, 0.8, 2.0)), Vector3(0, 0.4, 0))])
		var arch := Node3D.new(); arch.name = "Archivist"; arch.position = Vector3(-2, 0, 3); cur.add_child(arch)
		var rig := Node3D.new(); rig.name = "VisualRig"; arch.add_child(rig)
		var sk := Skeleton3D.new(); sk.name = "Skeleton3D"; rig.add_child(sk)
		var robe := MeshInstance3D.new(); robe.name = "Robe"; robe.mesh = CapsuleMesh.new(); robe.position = Vector3(0, 0.9, 0); sk.add_child(robe)
		var sent := Sentinel.new(); sent.name = "ClockworkSentinel"; sent.position = Vector3(2.5, 0, 3); cur.add_child(sent)
		var wm := Windmill.new(); wm.name = "WindmillVane"; wm.position = Vector3(0, 3.5, -6); cur.add_child(wm)
	else:
		_add_mm(cur, "Altar", bm, [Transform3D(Basis.from_scale(Vector3(2.0, 1.2, 1.4)), Vector3(0, 0.6, -2 - c * 2))])
""")
	var r1 := await CleanMap.build_clean_map(host, p1, "")
	var lv_names: Array = r1.map.levels.map(func(lv): return str(lv.name))
	_check(r1.ok and lv_names == ["Sun Court", "Amber Vault", "Bell Spire"], "Static 1-arg code-built areas discovered and verified without matching 2-arg decoy (got %s)" % str(lv_names))
	var chars := {}
	for id in r1.map.items:
		var it: Dictionary = r1.map.items[id]
		if str(it.category) == "character": chars[str(it.name)] = it
	_check(chars.has("Archivist") and chars.has("Clockwork Sentinel"), "Nested Skeleton3D and moving-limb figure both classify as characters (got %s)" % str(chars.keys()))
	_check(not chars.has("Windmill Vane") and r1.map.items.values().any(func(it): return str(it.name) == "Windmill Vane" and str(it.category) == "prop"), "Root-only rotating prop stays a prop, not a character")
	_check(not r1.map.items.values().any(func(it): return not it.has("parent_id") and str(it.name) in ["Torso", "Left Arm", "Right Arm", "Visual Rig", "Robe"]), "No character body parts leak to top level")
	var sun_copies := {}
	for it in r1.map.items.values():
		if str(it.level_id) == "level_sun_court" and it.parts.any(func(p): return str(p.type) == "MultiMeshCluster"): sun_copies[str(it.name)] = it.parts.size()
	_check(sun_copies == {"Floor": 1, "Blocks": 2, "Posts": 1}, "Named MultiMeshes stay their own items with their copies below them (got %s)" % str(sun_copies))

	# 1b: Stand-in Game 2 (temp MeshInstance3D batched into MultiMesh with builder provenance)
	var p2 := tmp.path_join("standin_workshop")
	FreeMake.init_project(p2)
	var g2 := p2.path_join("game")
	_write_text(g2.path_join("project.godot"), "config_version=5\n[application]\nconfig/name=\"Iron Workshop\"\nrun/main_scene=\"res://main.tscn\"\n")
	_write_text(g2.path_join("main.tscn"), "[gd_scene load_steps=2 format=3]\n[ext_resource type=\"Script\" path=\"res://workshop.gd\" id=\"1\"]\n[node name=\"Workshop\" type=\"Node3D\"]\nscript = ExtResource(\"1\")\n")
	_write_text(g2.path_join("workshop.gd"), """extends Node3D
var _box := BoxMesh.new()
func _ready() -> void:
	var geo := Node3D.new(); geo.name = "Props"; add_child(geo)
	_put(geo, Vector3(0, -0.2, 0), Vector3(24, 0.4, 24))
	workbench(geo, Vector3(-4, 0, -1))
	anvil_stand(geo, Vector3(4, 0, 1))
	_batch(geo)
func _put(par: Node3D, p: Vector3, s: Vector3) -> void:
	var mi := MeshInstance3D.new(); mi.mesh = _box; mi.position = p; mi.scale = s; par.add_child(mi)
func workbench(par: Node3D, p: Vector3) -> void:
	_put(par, p + Vector3(0, 0.85, 0), Vector3(2.0, 0.14, 1.0))
	_put(par, p + Vector3(-0.8, 0.4, 0), Vector3(0.15, 0.8, 0.8))
	_put(par, p + Vector3(0.8, 0.4, 0), Vector3(0.15, 0.8, 0.8))
func anvil_stand(par: Node3D, p: Vector3) -> void:
	_put(par, p + Vector3(0, 0.45, 0), Vector3(0.6, 0.9, 0.6))
func _batch(par: Node3D) -> void:
	var xfs := []
	for ch in par.get_children():
		if ch is MeshInstance3D: xfs.append(ch.transform); par.remove_child(ch); ch.free()
	var mmi := MultiMeshInstance3D.new(); var mm := MultiMesh.new(); mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = _box; mm.instance_count = xfs.size()
	for i in xfs.size(): mm.set_instance_transform(i, xfs[i])
	mmi.multimesh = mm; par.add_child(mmi)
""")
	var r2 := await CleanMap.build_clean_map(host, p2, "")
	var pnames: Array = r2.map.items.values().filter(func(it): return str(it.kind) == "batched_scenery").map(func(it): return str(it.name))
	_check("Workbench" in pnames and "Anvil Stand" in pnames, "Temp-mesh batched MultiMeshes recover builder names and standing positions in headless (got %s)" % str(pnames))
	var picks2 := CleanMap.level_pick_targets(r2.map, str(r2.map.levels[0].id))
	_check(picks2.any(func(t): return str(t.name) == "Workbench" and t.has("aabb_min") and t.has("aabb_max") and bool(t.get("backdrop", false))), "Nameless scenery exports tight pickable AABBs as backdrop, so characters win a click")

	# 1b scale & sibling-dedup: large open-world (>100m) MultiMesh prop is not dropped by a fixed arena clamp
	var p_open := tmp.path_join("standin_open_world")
	FreeMake.init_project(p_open)
	var g_open := p_open.path_join("game")
	_write_text(g_open.path_join("project.godot"), "config_version=5\n[application]\nconfig/name=\"Open Steppe\"\nrun/main_scene=\"res://main.tscn\"\n")
	_write_text(g_open.path_join("main.tscn"), "[gd_scene load_steps=2 format=3]\n[ext_resource type=\"Script\" path=\"res://steppe.gd\" id=\"1\"]\n[node name=\"Steppe\" type=\"Node3D\"]\nscript = ExtResource(\"1\")\n")
	_write_text(g_open.path_join("steppe.gd"), """extends Node3D
var _box := BoxMesh.new()
func _ready() -> void:
	var geo := Node3D.new(); geo.name = "Land"; add_child(geo)
	for x in [-110.0, -55.0, 0.0, 55.0, 110.0]:
		cairn(geo, Vector3(x, 0.0, 0.0))
	var xfs := []
	for ch in geo.get_children():
		if ch is MeshInstance3D: xfs.append(ch.transform); geo.remove_child(ch); ch.free()
	var mmi := MultiMeshInstance3D.new(); var mm := MultiMesh.new(); mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = _box; mm.instance_count = xfs.size()
	for i in xfs.size(): mm.set_instance_transform(i, xfs[i])
	mmi.multimesh = mm; geo.add_child(mmi)
func cairn(par: Node3D, p: Vector3) -> void:
	var mi := MeshInstance3D.new(); mi.mesh = _box; mi.position = p + Vector3(0, 1.0, 0); mi.scale = Vector3(1.5, 2.0, 1.5); par.add_child(mi)
""")
	var r_open := await CleanMap.build_clean_map(host, p_open, "")
	var far_cairn := CleanMap.level_pick_targets(r_open.map, str(r_open.map.levels[0].id)).any(func(t): return t.get("pos") is Array and absf(float(t.pos[0])) > 100.0)
	_check(r_open.ok and far_cairn, "Open-world MultiMesh props beyond 100 m are preserved without an arena-size cap")

func test_fresh_board_naming_and_tree(tmp: String) -> void:
	# 1a + 1d + 1e: FreeBoard tree folds Rules & Code by script, shows 'not opened yet' on unprobed area,
	# and preserves naming across fresh-folder single-step turn + Apply (including fallback persistence)
	var p3 := tmp.path_join("standin_fresh_ui")
	FreeMake.init_project(p3)
	var studio = Studio.new(); root.add_child(studio)
	var board = FreeBoard.new(); root.add_child(board)
	var ncalls := {"n": 0, "fail": false}
	board.clean_map_naming_override = func(_s: String, _p: String, _i: Array) -> Dictionary:
		ncalls.n += 1
		if ncalls.fail: return {"error": "simulated model error"}
		return {"raw": "Here:\n```json\n{\"names\":{}}\n```"}
	board.open(studio, p3)
	var wait_cm := func() -> void:
		var until := Time.get_ticks_msec() + 25000
		await process_frame
		while (board._clean_map.is_busy() or board._view_busy) and Time.get_ticks_msec() < until: await process_frame
	await wait_cm.call()
	board.ask_override = func(_s: String, _p: String, _i: Array) -> Dictionary:
		if board.overlay.is_empty() or not FileAccess.file_exists(str(board.overlay.upper).path_join("project.godot")):
			return {"raw": "=== FILE: project.godot ===\nconfig_version=5\n[application]\nconfig/name=\"Fresh\"\nrun/main_scene=\"res://main.tscn\"\n=== END FILE ===\n=== FILE: main.tscn ===\n[gd_scene load_steps=2 format=3]\n[ext_resource type=\"Script\" path=\"res://logic.gd\" id=\"1\"]\n[node name=\"Main\" type=\"Node3D\"]\nscript = ExtResource(\"1\")\n=== END FILE ===\n=== FILE: logic.gd ===\nextends Node3D\nfunc helper_calc(a: int) -> int:\n\tvar x := a + 1\n\tvar y := x * 2\n\treturn y\n=== END FILE ==="}
		return {"raw": "Created fresh game."}
	board._prompt_edit.text = "Make a tiny game"
	await board._on_send()
	await wait_cm.call()
	_check(ncalls.n == 1 and str(board._clean_map_data().model_status) == "refined", "Single-step build on brand-new folder runs naming once without losing overlay (calls=%d status=%s)" % [ncalls.n, str(board._clean_map_data().model_status)])
	await board._on_apply()
	await wait_cm.call()
	_check(ncalls.n == 1 and str(board._clean_map_data().model_status) == "refined", "Apply after fresh build keeps refined model_status without re-asking")

	# Fallback status also survives plain refresh / mtime change
	ncalls.fail = true
	board._name_items_btn.pressed.emit()
	await wait_cm.call()
	_check(str(board._clean_map_data().model_status) == "fallback_after_error", "Naming failure records fallback_after_error")
	board._clean_map.request_refresh(true)
	await wait_cm.call()
	_check(str(board._clean_map_data().model_status) == "fallback_after_error", "Plain refresh on unchanged content preserves fallback status instead of wiping to not_asked")

	# 1d + 1e tree UI assertions: Rules & Code collapsed + grouped by script; unprobed area shows 'not opened yet'
	board._clean_map.current_map.levels.append({"id": "level_unopened", "name": "Secret Vault", "index": 1, "source": "method", "scene": "res://main.tscn", "loader": {"method": "load_vault", "arg": 1, "arg_type": "int"}, "play_only": false, "probed": false, "places": []})
	board._populate_tree()
	var rules_row: TreeItem = null
	var unopened_lbl := ""
	var r0: TreeItem = board._item_tree.get_root()
	var ch := r0.get_first_child() if r0 != null else null
	while ch != null:
		if ch.get_text(0).begins_with("Rules & Code"): rules_row = ch
		if ch.get_text(0).begins_with("Levels"):
			var lch := ch.get_first_child()
			while lch != null:
				if "Secret Vault" in lch.get_text(0): unopened_lbl = lch.get_text(0)
				lch = lch.get_next()
		ch = ch.get_next()
	board._open_row(rules_row) # Folded rows are made when they are opened.
	var has_script_sub := rules_row != null and rules_row.get_first_child() != null and rules_row.get_first_child().get_text(0).begins_with("logic.gd") and rules_row.get_first_child().collapsed
	_check(rules_row != null and rules_row.collapsed and has_script_sub, "Rules & Code starts collapsed with collapsed per-script subfolders")
	_check("not opened yet" in unopened_lbl, "Unprobed area shows 'not opened yet' in item tree (got %s)" % unopened_lbl)

	board._clean_map.cancel()
	board.close_board()
	studio.queue_free()
	await process_frame

func test_every_visible_mesh_has_one_item(host: Node, tmp: String) -> void:
	var proj := tmp.path_join("one_item_each")
	FreeMake.init_project(proj)
	var g := proj.path_join("game")
	_write_text(g.path_join("project.godot"), "config_version=5\n[application]\nconfig/name=\"Hamlet\"\nrun/main_scene=\"res://main.tscn\"\n")
	_write_text(g.path_join("main.tscn"), "[gd_scene load_steps=2 format=3]\n[ext_resource type=\"Script\" path=\"res://main.gd\" id=\"1\"]\n[node name=\"Root\" type=\"Node3D\"]\nscript = ExtResource(\"1\")\n")
	_write_text(g.path_join("house.gd"), """extends Node3D
func _ready() -> void:
	var mm := MultiMesh.new(); mm.transform_format = MultiMesh.TRANSFORM_3D; mm.mesh = BoxMesh.new(); mm.instance_count = 4
	for i in 4: mm.set_instance_transform(i, Transform3D(Basis(), Vector3(i, 3, 0)))
	var tiles := MultiMeshInstance3D.new(); tiles.multimesh = mm; add_child(tiles)
""")
	_write_text(g.path_join("house.tscn"), "[gd_scene load_steps=3 format=3]\n[ext_resource type=\"Script\" path=\"res://house.gd\" id=\"1\"]\n[sub_resource type=\"BoxMesh\" id=\"2\"]\n[node name=\"House\" type=\"Node3D\"]\nscript = ExtResource(\"1\")\n[node name=\"Shell\" type=\"MeshInstance3D\" parent=\".\"]\nmesh = SubResource(\"2\")\n")
	_write_text(g.path_join("forest.gd"), """extends Node3D
func _ready() -> void:
	for spec in [["Firs", 1.0], ["Stones", 0.5], ["", 0.25]]:
		var mm := MultiMesh.new(); mm.transform_format = MultiMesh.TRANSFORM_3D; mm.mesh = BoxMesh.new(); mm.mesh.size = Vector3.ONE * float(spec[1]); mm.instance_count = 3
		for i in 3: mm.set_instance_transform(i, Transform3D(Basis(), Vector3(i * 4.0, 0.5, 60.0 + float(spec[1]) * 20.0)))
		var mmi := MultiMeshInstance3D.new(); mmi.multimesh = mm
		if not str(spec[0]).is_empty(): mmi.name = str(spec[0])
		add_child(mmi)
""")
	_write_text(g.path_join("valley.gd"), "extends Node3D\n")
	_write_text(g.path_join("main.gd"), """extends Node3D
var coins := []
func _mesh(par: Node3D, nm: String, p: Vector3) -> MeshInstance3D:
	var mi := MeshInstance3D.new(); mi.name = nm; mi.mesh = BoxMesh.new(); mi.position = p; par.add_child(mi); return mi
func _many(par: Node3D, nm: String, size: Vector3, spots: Array) -> MultiMeshInstance3D:
	var mm := MultiMesh.new(); mm.transform_format = MultiMesh.TRANSFORM_3D; mm.mesh = BoxMesh.new(); mm.mesh.size = size; mm.instance_count = spots.size()
	for i in spots.size(): mm.set_instance_transform(i, Transform3D(Basis(), spots[i]))
	var mmi := MultiMeshInstance3D.new(); mmi.multimesh = mm
	if not nm.is_empty(): mmi.name = nm
	par.add_child(mmi); return mmi
func _ready() -> void:
	var land := Node3D.new(); land.name = "Land"; add_child(land)
	var grid := []
	for i in 300: grid.append(Vector3((i % 20) * 3.0, 1, (i / 20) * 3.0))
	_many(land, "Pines", Vector3(1, 2, 1), grid).set_meta("grove_id", "pine_forest")
	_many(land, "Crates", Vector3.ONE, [Vector3(-6, 0.5, 0), Vector3(-9, 0.5, 0)])
	_many(land, "Crates", Vector3.ONE, [Vector3(-12, 0.5, 0)])
	_many(land, "", Vector3(0.3, 1, 0.3), [Vector3(-4, 0.5, 4)]).set_meta("display_name", "Old Lamps")
	var ring := []
	for i in 10:
		var d := i * 2.0 - 9.0
		ring.append_array([Vector3(d, 1, -10), Vector3(d, 1, 10), Vector3(-10, 1, d), Vector3(10, 1, d)])
	_many(land, "Walls", Vector3(2, 2, 2), ring)
	_many(land, "", Vector3(2, 1, 2), ring)
	_many(land, "", Vector3(6, 6, 6), [Vector3(0, 3, 0), Vector3(90, 3, 0)])
	var plaza := Node3D.new(); plaza.name = "Plaza"; add_child(plaza)
	_stall(plaza)
	_many(plaza, "", Vector3(0.2, 0.2, 0.2), [Vector3(1, 0, 30), Vector3(4, 0, 30), Vector3(8, 0, 30)])
	var bank := Node3D.new(); bank.name = "Bank"; bank.set_meta("grove_id", "old_bank"); add_child(bank)
	_many(bank, "", Vector3.ONE, [Vector3(0, 0.5, 50)])
	var forest: Node3D = load("res://forest.gd").new(); forest.name = "Forest"; add_child(forest)
	var valley: Node3D = load("res://valley.gd").new(); valley.name = "Valley"; add_child(valley)
	var slope := Node3D.new(); slope.name = "Slope"; valley.add_child(slope)
	_many(slope, "Shrubs", Vector3(0.4, 0.4, 0.4), [Vector3(0, 0.2, 90), Vector3(3, 0.2, 90)])
	var block := StaticBody3D.new(); block.name = "Boulder"; add_child(block)
	_many(block, "", Vector3.ONE, [Vector3(20, 0.5, 50)])
	var house: Node3D = load("res://house.tscn").instantiate(); house.position = Vector3(-20, 0, 0); add_child(house)
	var world := Node3D.new(); world.name = "World"; add_child(world)
	coins = [_mesh(world, "GoldCoin", Vector3(1, 1, 1)), _mesh(world, "SilverCoin", Vector3(3, 1, 1))]
	_mesh(world, "Oak", Vector3(5, 1, 5)); _mesh(world, "Birch", Vector3(-5, 1, 5))
	var player := CharacterBody3D.new(); player.name = "Player"; world.add_child(player); _mesh(player, "Body", Vector3.ZERO)
	var sage := Node3D.new(); sage.name = "Sage"; sage.position = Vector3(2, 0, 6); world.add_child(sage)
	var rig := Skeleton3D.new(); rig.name = "Rig"; sage.add_child(rig); _mesh(rig, "Robe", Vector3.ZERO)
func _stall(par: Node3D) -> void:
	market_stall(par)
	var spots := []; var shared: Mesh
	for ch in par.get_children(): spots.append(ch.transform); shared = ch.mesh; par.remove_child(ch); ch.free()
	var mmi := _many(par, "", Vector3.ONE, [Vector3(0, 0, 0), Vector3(0, 0, 0)]); mmi.multimesh.mesh = shared
	for i in 2: mmi.multimesh.set_instance_transform(i, spots[i])
func market_stall(par: Node3D) -> void:
	var top := _mesh(par, "Top", Vector3(0, 1.5, 20)); _mesh(par, "Leg", Vector3(0, 0.5, 20)).mesh = top.mesh
func _process(dt: float) -> void:
	for c in coins: c.rotate_y(maxf(dt, 0.03))
""")
	var r := await CleanMap.build_clean_map(host, proj, "")
	var listed: Array = r.map.items.values().filter(func(it): return str(it.category) in ["character", "prop"] and it.kind not in ["instance", "object_kind", "holder"])
	var owners := func(path: String) -> Array:
		return listed.filter(func(it): return it.nodes.any(func(n): return path == str(n) or path.begins_with(str(n) + "/"))).map(func(it): return [str(it.id), str(it.name), str(it.category)])
	var level := str(r.map.levels[0].id).trim_prefix("level_")
	var want := {
		"Land/Pines": ["pine_forest", "Pines", "prop"], "Land/Crates": ["prop_%s_crates" % level, "Crates", "prop"], "Land/Walls": ["prop_%s_walls" % level, "Walls", "prop"],
		"Bank/tiles": ["old_bank", "Bank", "prop"], "Boulder/tiles": ["prop_%s_boulder" % level, "Boulder", "prop"], "House/Shell": ["prop_%s_house" % level, "House", "prop"],
		"World/GoldCoin": ["prop_%s_gold_coin" % level, "Gold Coin", "prop"], "World/SilverCoin": ["prop_%s_silver_coin" % level, "Silver Coin", "prop"],
		"World/Oak": ["prop_%s_oak" % level, "Oak", "prop"], "World/Birch": ["prop_%s_birch" % level, "Birch", "prop"],
		"World/Player/Body": ["char_player", "Player", "character"], "World/Sage/Rig/Robe": ["char_sage", "Sage", "character"]
	}
	for path in want: _check(owners.call(path) == [want[path]], "%s belongs to exactly one item with its own ID and name (got %s)" % [path, str(owners.call(path))])
	var copies := func(items: Array) -> int:
		var n := 0
		for it in items:
			for p in it.parts: n += int(p.get("count", 0))
		return n
	var by_name := func(nm: String) -> Array: return listed.filter(func(it): return str(it.name) == nm)
	_check(copies.call(by_name.call("Pines")) == 300 and copies.call(by_name.call("Walls")) == 40 and copies.call(by_name.call("Crates")) == 3 and copies.call(by_name.call("Old Lamps")) == 1, "Every copy hangs below its named MultiMesh")
	var scenery: Array = listed.filter(func(it): return str(it.kind) == "batched_scenery")
	_check(copies.call(by_name.call("Firs")) == 3 and copies.call(by_name.call("Stones")) == 3 and copies.call(by_name.call("Shrubs")) == 2 and by_name.call("Forest").filter(func(it): return str(it.kind) == "prop").size() == 1 and by_name.call("Valley").size() == 1, "A scripted group stays listed and so does every MultiMesh below it")
	_check(copies.call(scenery) == 50, "Every copy of the nameless MultiMeshes is listed once, and none from inside another item (got %d)" % copies.call(scenery))
	_check(copies.call(by_name.call("Market Stall")) == 2, "Copies of batched shapes keep their builder's name beside a direct MultiMesh")
	_check(listed.size() == want.size() + 6 + scenery.size(), "Nothing else is listed (got %s)" % str(listed.map(func(it): return str(it.name))))
	var picks := CleanMap.level_pick_targets(r.map, str(r.map.levels[0].id))
	for it in listed:
		var wanted: Array = [it.id]
		while wanted.any(func(id): return r.map.items[id].has("members")):
			var inside := []
			for id in wanted: inside.append_array(r.map.items[id].get("members", [id]))
			wanted = inside
		_check(wanted.all(func(id): return picks.any(func(t): return t.id == id)), "Every instance of %s can be clicked" % str(it.name))

func test_small_code_built_rooms_keep_their_objects(host: Node, tmp: String) -> void:
	var proj := tmp.path_join("small_rooms")
	FreeMake.init_project(proj)
	var g := proj.path_join("game")
	_write_text(g.path_join("project.godot"), "config_version=5\n[application]\nconfig/name=\"Small Rooms\"\nrun/main_scene=\"res://main.tscn\"\n")
	_write_text(g.path_join("main.tscn"), "[gd_scene load_steps=2 format=3]\n[ext_resource type=\"Script\" path=\"res://main.gd\" id=\"1\"]\n[node name=\"Root\" type=\"Node3D\"]\nscript = ExtResource(\"1\")\n")
	_write_text(g.path_join("main.gd"), """extends Node3D
const AREAS := ["Old Cellar", "Kitchen", "Crypt"]
var area: Node3D
func _ready() -> void:
	open_area(0)
func _mesh(par: Node3D, nm: String, p: Vector3) -> void:
	var mi := MeshInstance3D.new(); mi.name = nm; mi.mesh = BoxMesh.new(); mi.position = p; par.add_child(mi)
func open_area(idx: int) -> void:
	if area: remove_child(area); area.queue_free()
	area = Node3D.new(); area.name = AREAS[idx]; add_child(area)
	if idx == 0:
		_mesh(area, "Floor", Vector3.ZERO); _mesh(area, "Barrel", Vector3(-1.5, 0.5, 0)); _mesh(area, "Chest", Vector3(1.5, 0.4, 0.5))
	elif idx == 1:
		_mesh(area, "Stove", Vector3(-1.2, 0.6, 0)); _mesh(area, "Table", Vector3(1.4, 0.4, 0))
	else:
		var keeper := Node3D.new(); keeper.name = "Keeper"; area.add_child(keeper)
		var rig := Skeleton3D.new(); rig.name = "Rig"; keeper.add_child(rig); _mesh(rig, "Robe", Vector3.ZERO)
""")
	var r := await CleanMap.build_clean_map(host, proj, "")
	var rooms := {}
	for lv in r.map.levels:
		var names: Array = r.map.items.values().filter(func(it): return not it.has("parent_id") and str(it.level_id) == str(lv.id)).map(func(it): return "%s:%s" % [it.category, it.name])
		names.sort(); rooms[str(lv.name)] = names
		var picks := CleanMap.level_pick_targets(r.map, str(lv.id)).map(func(t): return str(t.name))
		_check(names.all(func(n): return str(n).get_slice(":", 1) in picks), "Every object in %s can be clicked (got %s)" % [str(lv.name), str(picks)])
	_check(rooms == {"Old Cellar": ["prop:Barrel", "prop:Chest", "prop:Floor"], "Kitchen": ["prop:Stove", "prop:Table"], "Crypt": ["character:Keeper"]}, "Small code-built rooms list each of their objects (got %s)" % str(rooms))

func test_objects_and_areas_with_awkward_names_stay_listed(host: Node, tmp: String) -> void:
	var head := """extends Node3D
var area: Node3D
func _ready() -> void:
	open_area(0)
func _mesh(par: Node3D, nm: String, p: Vector3) -> void:
	var mi := MeshInstance3D.new(); mi.name = nm; mi.mesh = BoxMesh.new(); mi.position = p; par.add_child(mi)
func _clear() -> void:
	if area: remove_child(area); area.queue_free()
"""
	var games := {
		"same_name": ["""const AREAS := ["Lighthouse", "Windmill"]
func open_area(idx: int) -> void:
	_clear(); area = Node3D.new(); area.name = AREAS[idx]; add_child(area)
	_mesh(area, "Ground", Vector3.ZERO)
	if idx == 0:
		_mesh(area, "Lighthouse", Vector3(-3.5, 2.5, -1))
	else:
		var mill := Node3D.new(); mill.name = "Windmill"; mill.position.x = 4.0; area.add_child(mill)
		_mesh(mill, "Tower", Vector3.ZERO); _mesh(mill, "Sails", Vector3.UP)
""", {"Lighthouse": ["prop:Ground", "prop:Lighthouse"], "Windmill": ["prop:Ground", "prop:Windmill"]}],
		"non_latin": ["""const AREAS := ["地下室", "台所"]
func open_area(idx: int) -> void:
	_clear(); area = Node3D.new(); area.name = AREAS[idx]; add_child(area)
	_mesh(area, "Floor", Vector3.ZERO)
	_mesh(area, ["宝箱", "Stove"][idx], Vector3(1.5, 0.4, 0.5))
""", {"地下室": ["prop:Floor", "prop:宝箱"], "台所": ["prop:Floor", "prop:Stove"]}],
		"spawned_enemies": ["""const ENEMIES := ["Goblin", "Orc"]
func open_area(idx: int) -> void:
	_clear(); area = CharacterBody3D.new(); area.name = ENEMIES[idx]; add_child(area)
	_mesh(area, "Body", Vector3.ZERO)
""", {"Main": ["character:Goblin"]}],
	}
	for key in games:
		var proj := tmp.path_join(key)
		FreeMake.init_project(proj)
		var g := proj.path_join("game")
		_write_text(g.path_join("project.godot"), "config_version=5\n[application]\nconfig/name=\"Rooms\"\nrun/main_scene=\"res://main.tscn\"\n")
		_write_text(g.path_join("main.tscn"), "[gd_scene load_steps=2 format=3]\n[ext_resource type=\"Script\" path=\"res://main.gd\" id=\"1\"]\n[node name=\"Root\" type=\"Node3D\"]\nscript = ExtResource(\"1\")\n")
		_write_text(g.path_join("main.gd"), head + str(games[key][0]))
		# The second build reads the areas back from the saved map.
		for pass_name in ["first build", "refresh"]:
			var r := await CleanMap.build_clean_map(host, proj, "")
			var rooms := {}
			for lv in r.map.levels:
				var names: Array = r.map.items.values().filter(func(it): return not it.has("parent_id") and str(it.level_id) == str(lv.id)).map(func(it): return "%s:%s" % [it.category, it.name])
				names.sort(); rooms[str(lv.name)] = names
				var picks := CleanMap.level_pick_targets(r.map, str(lv.id)).map(func(t): return str(t.name))
				_check(names.all(func(n): return str(n).get_slice(":", 1) in picks), "%s: every object in %s can be clicked (got %s)" % [key, str(lv.name), str(picks)])
			_check(rooms == games[key][1], "%s, %s: every object is listed in its area (got %s)" % [key, pass_name, str(rooms)])

func test_animated_figure_owner(host: Node, tmp: String) -> void:
	var proj := tmp.path_join("animated_figure")
	FreeMake.init_project(proj)
	var g := proj.path_join("game")
	_write_text(g.path_join("project.godot"), "config_version=5\n[application]\nrun/main_scene=\"res://main.tscn\"\n")
	_write_text(g.path_join("main.tscn"), "[gd_scene load_steps=2 format=3]\n[ext_resource type=\"Script\" path=\"res://main.gd\" id=\"1\"]\n[node name=\"Stage\" type=\"Node3D\"]\nscript = ExtResource(\"1\")\n")
	_write_text(g.path_join("model.tscn"), """[gd_scene load_steps=2 format=3]
[sub_resource type="BoxMesh" id="1"]
[node name="Model" type="Node3D"]
[node name="Armature" type="Node3D" parent="."]
[node name="Skeleton3D" type="Skeleton3D" parent="Armature"]
[node name="Body" type="MeshInstance3D" parent="Armature/Skeleton3D"]
mesh = SubResource("1")
""")
	_write_text(g.path_join("puppet_model.tscn"), """[gd_scene load_steps=2 format=3]
[sub_resource type="BoxMesh" id="1"]
[node name="PuppetModel" type="Node3D"]
[node name="Torso" type="MeshInstance3D" parent="."]
mesh = SubResource("1")
[node name="ArmL" type="MeshInstance3D" parent="."]
transform = Transform3D(1, 0, 0, 0, 1, 0, 0, 0, 1, -1, 0, 0)
mesh = SubResource("1")
[node name="ArmR" type="MeshInstance3D" parent="."]
transform = Transform3D(1, 0, 0, 0, 1, 0, 0, 0, 1, 1, 0, 0)
mesh = SubResource("1")
""")
	_write_text(g.path_join("main.gd"), """extends Node3D
class Puppet extends Node3D:
	var rig := Node3D.new()
	func _process(dt):
		rig.position.y += dt
		for arm in rig.get_children():
			if arm.name != "Torso": arm.rotate_z(dt)
class Hero extends Node3D:
	func _process(dt):
		for limb in get_child(0).get_children():
			if str(limb.name).begins_with("Arm"): limb.rotate_z(dt)
class Mover extends Node3D:
	func _process(dt):
		for ch in get_children():
			if ch.name != "Crates": ch.position.y += dt; ch.rotate_y(dt)
func batch(parent, nm := ""):
	var node := MultiMeshInstance3D.new()
	if nm: node.name = nm
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = BoxMesh.new()
	mm.instance_count = 1
	mm.set_instance_transform(0, Transform3D.IDENTITY)
	node.multimesh = mm
	parent.add_child(node)
func shape(parent, nm, x := 0.0):
	var node := MeshInstance3D.new()
	node.name = nm
	node.mesh = BoxMesh.new()
	node.position.x = x
	parent.add_child(node)
func put(node, nm, x):
	node.name = nm
	node.position.x = x
	add_child(node)
	return node
func _ready():
	var dancer = put(Puppet.new(), "Dancer", 0)
	dancer.rig.name = "Pivot"
	dancer.add_child(dancer.rig)
	shape(dancer.rig, "Torso")
	for side in [-1, 1]:
		var arm := Node3D.new()
		arm.name = "Arm%d" % (side + 1)
		arm.position.x = side
		dancer.rig.add_child(arm)
		shape(arm, "Hand")
	put(Hero.new(), "Hero", 10).add_child(load("res://model.tscn").instantiate())
	put(Hero.new(), "Acrobat", 20).add_child(load("res://puppet_model.tscn").instantiate())
	var knight = put(Hero.new(), "Knight", 30)
	var knight_model = load("res://model.tscn").instantiate()
	knight_model.name = "KnightModel"
	knight.add_child(knight_model)
	shape(knight, "Banner", 2.0)
	var guard := Node3D.new()
	guard.name = "Guard"
	guard.position.x = 3
	put(Mover.new(), "Enemies", 40).add_child(guard)
	var bones := Skeleton3D.new()
	guard.add_child(bones)
	shape(bones, "GuardBody")
	var weather = put(Mover.new(), "Weather", 50)
	batch(weather, "Clouds"); batch(weather, "Rain")
	var arena = put(Mover.new(), "Arena", 60)
	shape(arena, "BladeA", -1.0); shape(arena, "BladeB", 1.0); batch(arena, "Crates")
	var pickups = put(Mover.new(), "Pickups", 70)
	for i in 2:
		var coin := Node3D.new()
		coin.name = ["CoinA", "CoinB"][i]
		coin.position.x = i * 2 - 1
		pickups.add_child(coin)
		shape(coin, "Disc")
	batch(self)
""")
	var res := await CleanMap.build_clean_map(host, proj)
	var items: Array = res.map.items.values()
	var characters := []
	for it in items:
		if it.category == "character": characters.append_array(it.nodes)
	characters.sort()
	_check(characters == ["Acrobat", "Dancer", "Enemies/Guard", "Hero", "Knight/KnightModel"], "Each figure belongs to its scripted owner, and groups never become one (got %s)" % str(characters))
	var nodes := []
	for it in items:
		if not it.has("parent_id"): nodes.append_array(it.nodes)
	for inner in ["Dancer/Pivot", "Hero/Model", "Acrobat/PuppetModel"]:
		_check(inner not in nodes, "%s is part of its character, not an item" % inner)
	for path in ["Knight/Banner", "Weather/Clouds", "Weather/Rain", "Arena/BladeA", "Arena/BladeB", "Arena/Crates", "Pickups/CoinA", "Pickups/CoinB"]:
		_check(items.any(func(it): return it.category == "prop" and path in it.nodes), "%s stays its own item (got %s)" % [path, str(nodes)])
	_check(items.any(func(it): return it.kind == "batched_scenery"), "Unlabelled scenery beside a figure stays listed")

func _tree_ids(row: TreeItem) -> Array:
	var out := []
	while row != null:
		if row.get_metadata(0) is String: out.append(row.get_metadata(0))
		out.append_array(_tree_ids(row.get_first_child()))
		row = row.get_next()
	return out

func test_gone_items_leave_the_list(tmp: String) -> void:
	var proj := tmp.path_join("gone_items")
	FreeMake.init_project(proj)
	var studio = Studio.new(); root.add_child(studio)
	var board = FreeBoard.new(); root.add_child(board)
	await board.open(studio, proj)
	while board._clean_map.is_busy() or board._view_busy: await process_frame
	var item := func(id: String, category: String, status: String) -> Dictionary:
		return {"id": id, "name": id.capitalize(), "category": category, "kind": "prop", "level_id": "yard", "place_id": "", "status": status, "files": [], "lines": [], "nodes": [id], "parts": [], "pos": [0, 0, 0]}
	var map := CleanMap.empty_map()
	map.levels = [{"id": "yard", "name": "Yard", "source": "scene", "probed": true, "places": []}]
	map.items = {"crate": item.call("crate", "prop", "present"), "barrel": item.call("barrel", "prop", "present"), "chat": item.call("chat", "conversation", "gone")}
	board._clean_map.current_map = map
	board._on_clean_map_updated(map)
	_check("barrel" in _tree_ids(board._item_tree.get_root()), "A present item is listed")
	board.selected_item = "barrel"
	_check((await board._clean_map.rename_item("barrel", "Old Barrel")).ok and board.selected_item == "barrel", "A present item keeps its selection")
	map.items.barrel.status = "gone"
	CleanMap.save_map(proj, map)
	board._on_clean_map_updated(map)
	var ids := _tree_ids(board._item_tree.get_root())
	_check("crate" in ids and "barrel" not in ids and "chat" not in ids, "Gone items leave every section (got %s)" % str(ids))
	_check(board.selected_item.is_empty() and board._selected_item_context().is_empty() and board._rename_btn.disabled, "A gone item does not stay selected")
	board.last_view = {"ok": true, "level_id": "yard", "items": [{"id": "barrel", "name": "Old Barrel", "clean_map_target": true, "screen_rect": [0, 0, 10, 10]}]}
	board._on_selection_ready("barrel", [0, 0, 10, 10], true)
	_check(board.selected_item.is_empty(), "A click in an older picture cannot select a gone item")
	var saved := CleanMap.load_map(proj)
	_check(saved.ok and str(saved.map.items.barrel.status) == "gone" and str(saved.map.items.barrel.name) == "Old Barrel", "The gone item and its rename stay saved")
	board.close_board(); studio.queue_free()
	await process_frame
