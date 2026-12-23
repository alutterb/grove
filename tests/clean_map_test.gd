extends SceneTree
## Tests for CleanMap & multi-level 3D view picker:
## - Hard line 1: zero changes to building-model tools/prompts/whole-game snapshot
## - Hard line 2: clean_map.json lives outside game/; corrupt/missing/symlink maps never break game
## - Guardrail 3: level-call renders refuse writable overlay mounts; probes run read-only
## - 3 distinct games: (A) code-built multi-level game, (B) mostly scene-based harbor game,
##   (C) 3D scooter racing game (plus optional read-only check of keep-run4/horror4 if present)
## - Stable IDs across edits/re-runs, gone preservation without ID reuse, user renames win
## - Pass-2 stand-in callable: accepts valid verified levels/names/items/merges; rejects wrong ones
## - Play-visited levels + plain unreachable message + selected-item chat context + diff scoping
## - FreeBoard UI: grouped tree, Rename, level picker switching 2 levels + clicking items, async on_step

const BoxIO = preload("res://addons/grove/box_io.gd")
const Sandbox = preload("res://addons/grove/sandbox.gd")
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
	var host := Node.new()
	root.add_child(host)
	var tmp := OS.get_temp_dir().path_join("grove-clean-map-test-%d" % OS.get_process_id())
	Sandbox.remove_tree(tmp)
	DirAccess.make_dir_recursive_absolute(tmp)

	await test_hard_lines_and_safety(host, tmp)
	await test_three_games_and_pass2(host, tmp)
	await test_stable_ids_gone_and_renames(host, tmp)
	await test_play_visits_chat_context_and_overlay(host, tmp)
	await test_free_board_levels_picking_and_async(host, tmp)

	Sandbox.remove_tree(tmp)
	host.queue_free()
	await process_frame
	if failures == 0:
		print("PASS clean_map_test: %d checks, 0 failures" % checks)
		quit(0)
	else:
		printerr("FAILED clean_map_test: %d checks, %d failures" % [checks, failures])
		quit(1)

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
	_check("clean_map" not in FreeMake.TOOLS_SYSTEM_TEMPLATE.to_lower() and "level picker" not in FreeMake.TOOLS_SYSTEM_TEMPLATE.to_lower(), "TOOLS_SYSTEM_TEMPLATE has zero CleanMap rules")
	_check("clean_map" not in FreeMake.SYSTEM_PROMPT.to_lower() and "clean_map" not in FreeMake.GUIDE_TEMPLATE.to_lower(), "Plain-text prompts have zero CleanMap rules")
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

	var res := await CleanMap.build_clean_map(host, proj, "", {"skip_pass2": true})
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
	var ra1 := await CleanMap.build_clean_map(host, pa, "", {"skip_pass2": true})
	_check(ra1.ok, "Game A Pass 1 builds cleanly")
	var sa1 := CleanMap.summarize_counts(ra1.map)
	_check(int(sa1.made_up) == 0, "Game A Pass 1 has 0 made-up names (got %d)" % int(sa1.made_up))
	_check(int(sa1.levels) == 1, "Game A Pass 1 without model finds only scene level (no regex loader hunting)")
	_check(not ra1.map.items.keys().any(func(k): return "scratch" in str(k).to_lower()), "Game A ignores .build/ scratch scene")
	var has_collapsed_mm := false
	for id in ra1.map.items:
		var it: Dictionary = ra1.map.items[id]
		if str(it.kind) == "batched_scenery" and it.parts.size() == 4:
			has_collapsed_mm = true
	_check(has_collapsed_mm, "Game A collapses 4 batched hex MultiMesh primitives into 1 expandable scenery item")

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
	_check(ra_err.ok and str(ra_err.map.model_status) == "fallback_after_error" and CleanMap.summarize_counts(ra_err.map).made_up == 0, "Pass 2 error falls back cleanly to Pass 1")
	DirAccess.remove_absolute(CleanMap.map_path(pa))
	var ra_badj := await CleanMap.build_clean_map(host, pa, "", {
		"ask_fn": func(_s, _p, _i): return {"raw": "not json at all {{{{"}
	})
	_check(ra_badj.ok and str(ra_badj.map.model_status) == "fallback_invalid_reply", "Pass 2 invalid JSON falls back cleanly to Pass 1")

	# Pass 2 stand-in with valid code levels + valid items + 6 intentionally wrong/hallucinated entries!
	DirAccess.remove_absolute(CleanMap.map_path(pa))
	var captured_packet := {"prompt": "", "img_count": 0}
	var tiny_img := Image.create(16, 16, false, Image.FORMAT_RGBA8); tiny_img.fill(Color.STEEL_BLUE)
	var stand_in := func(_sys: String, prompt: String, imgs: Array) -> Dictionary:
		captured_packet.prompt = prompt
		captured_packet.img_count = imgs.size()
		return {"raw": JSON.stringify({
			"levels": [
				{"name": "Courtyard", "method": "load_stage", "arg": 0, "arg_type": "int", "scene": "res://main.tscn"},
				{"name": "Vault", "method": "load_stage", "arg": 1, "arg_type": "int", "scene": "res://main.tscn"},
				{"name": "Belfry", "method": "load_stage", "arg": 2, "arg_type": "int", "scene": "res://main.tscn"},
				{"name": "Phantom Floor", "method": "no_such_loader", "arg": 9, "arg_type": "int", "scene": "res://main.tscn"}
			],
			"names": {
				"prop_courtyard_box_structure_m1_0_0": {"name": "Lantern [b]Stand[/b]\n", "category": "prop", "place": "West Gate"},
				"hallucinated_id_42": {"name": "Ghost"},
				"char_watchman": {"name": "Overwritten Clear Item"},
				"prop_courtyard_box_structure_6_0_m5": {"name": "box_999999"}
			},
			"items": [
				{"id": "fight_bellkeeper", "name": "Bellkeeper Duel", "category": "fight", "level_id": "level_belfry", "lines": [{"file": "combat.gd", "start": 3, "end": 6}], "pos": [0.0, 0.8, 0.0]},
				{"id": "conv_watchman", "name": "Watchman Greeting", "category": "conversation", "level_id": "level_courtyard", "lines": [{"file": "story.gd", "start": 3, "end": 10}], "replaces": ["func_story_talk_watchman"]},
				{"id": "bad_oob_lines", "name": "Out Of Range", "category": "conversation", "lines": [{"file": "story.gd", "start": 500, "end": 510}]},
				{"id": "bad_missing_file", "name": "Missing Script", "category": "fight", "lines": [{"file": "nope.gd", "start": 1, "end": 2}]},
				{"id": "bad_missing_node", "name": "Fake Node", "category": "prop", "nodes": ["Courtyard/DoesNotExist"]}
			],
			"merges": [
				{"ids": ["prop_courtyard_box_structure_m1_0_0", "prop_courtyard_box_structure_6_0_m5"], "name": "Too Far Merge"}
			]
		})}
	var ra2 := await CleanMap.build_clean_map(host, pa, "", {
		"ask_fn": stand_in, "model_label": "stand-in:mock", "level_png_bytes": tiny_img.save_png_to_buffer()
	})
	_check(ra2.ok and str(ra2.map.model_status) == "refined", "Game A Pass 2 stand-in succeeds")
	_check(captured_packet.img_count == 1 and "story.gd" in captured_packet.prompt, "Pass 2 receives verified render picture and code excerpts")
	_check(ra2.map.levels.size() == 3, "Pass 2 keeps 3 sandbox-verified levels and drops Phantom Floor (got %d)" % ra2.map.levels.size())
	_check(ra2.map.items.has("fight_bellkeeper") and ra2.map.items.has("conv_watchman"), "Pass 2 accepts verified fight and conversation items")
	_check(not ra2.map.items.has("func_story_talk_watchman"), "Verified conversation cleanly replaced raw function item")
	_check(not ra2.map.items.has("bad_oob_lines") and not ra2.map.items.has("bad_missing_file") and not ra2.map.items.has("bad_missing_node") and not ra2.map.items.has("hallucinated_id_42"), "Pass 2 rejects out-of-range lines, missing file, missing node, and unknown ID")
	_check(str(ra2.map.items.char_watchman.name) == "Watchman", "Pass 2 does not overwrite already-clear character")
	var stand_item: Dictionary = ra2.map.items.get("prop_courtyard_box_structure_m1_0_0", {})
	_check(str(stand_item.get("name", "")) == "Lantern bStand/b" or ("[" not in str(stand_item.get("name", "")) and "\n" not in str(stand_item.get("name", ""))), "Pass 2 strips brackets and control chars from labels")
	_check(ra2.map.items.has("prop_courtyard_box_structure_6_0_m5"), "Far-apart merge (>6m) and made-up name 'box_999999' rejected")
	_check(ra2.pass2.get("rejected", []).size() >= 6, "Pass 2 recorded all rejected wrong entries (got %d)" % ra2.pass2.get("rejected", []).size())

	# Game B: Mostly scene-based multi-level game (Lantern Harbor)
	var pb := tmp.path_join("game_scenes")
	_build_scene_game(pb)
	var rb := await CleanMap.build_clean_map(host, pb, "", {"skip_pass2": true})
	var sb := CleanMap.summarize_counts(rb.map)
	_check(rb.ok and int(sb.levels) == 2 and int(sb.made_up) == 0, "Game B (scenes) finds 2 levels and 0 made-up names")
	_check(rb.map.items.has("cargo_crate") and rb.map.items.cargo_crate.parts.size() == 2, "Game B collapses repeated CargoCrate instances with relations")
	_check(rb.map.items.has("char_harbor_master") and rb.map.items.has("char_innkeeper"), "Game B finds scene characters")
	_check(rb.map.items.has("screen_hud") and str(rb.map.items.screen_hud.name) == "HUD", "Game B finds UI screen with proper HUD capitalization")
	_check(rb.map.items.has("sound_foghorn"), "Game B finds sound file")
	_check(not rb.map.items.has("prop_harbor_pier_pier_zone") and not rb.map.items.has("prop_lantern_tavern_bar_hall"), "Game B uses container Node3Ds as Places, not dummy Props")

	# Game C: 3D Scooter Race (Coastal Scooter Dash)
	var pc := tmp.path_join("game_scooter")
	_build_scooter_game(pc)
	var rc := await CleanMap.build_clean_map(host, pc, "", {"skip_pass2": true})
	var sc := CleanMap.summarize_counts(rc.map)
	_check(rc.ok and int(sc.levels) == 2 and int(sc.made_up) == 0, "Game C (scooter race) finds 2 tracks and 0 made-up names")
	_check(rc.map.items.has("char_rider_scooter") and rc.map.items.char_rider_scooter.parts.size() == 3, "Game C collapses RiderScooter's 3 sub-parts (Frame, FrontWheel, RearWheel)")
	_check(rc.map.items.has("prop_coastal_loop_boost_pad") and rc.map.items.prop_coastal_loop_boost_pad.parts.size() == 2, "Game C groups repeated BoostPad instances")
	_check(rc.map.items.has("screen_race_hud") and str(rc.map.items.screen_race_hud.name) == "Race HUD", "Game C finds Race HUD")

func test_stable_ids_gone_and_renames(host: Node, tmp: String) -> void:
	var proj := tmp.path_join("stable_proj")
	_build_scene_game(proj)
	var r1 := await CleanMap.build_clean_map(host, proj, "", {"skip_pass2": true})
	var m1: Dictionary = r1.map
	var ferry_id := "prop_harbor_pier_ferry_boat"
	var talk_id := "func_harbor_flow_talk_to_innkeeper"
	_check(m1.items.has(ferry_id) and m1.items.has(talk_id), "Initial map contains FerryBoat and talk_to_innkeeper")

	# User renames FerryBoat and talk_to_innkeeper
	var rn1 := CleanMap.apply_user_rename(m1, ferry_id, "Old Salt Ferry")
	var rn2 := CleanMap.apply_user_rename(m1, talk_id, "Innkeeper Rumors")
	_check(rn1.ok and rn2.ok, "User renames succeed")
	CleanMap.save_map(proj, m1)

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
	var r3 := await CleanMap.build_clean_map(host, proj, "", {"skip_pass2": true})
	_check(r3.ok and r3.map.items.has(ferry_id), "Deleted item stays in map")
	_check(str(r3.map.items[ferry_id].status) == "gone", "Deleted item is marked status=gone")
	_check(str(r3.map.items[ferry_id].name) == "Old Salt Ferry", "Gone item keeps user rename")
	_check(r3.map.items.has("prop_harbor_pier_kayak") and str(r3.map.items.prop_harbor_pier_kayak.status) == "present", "New item gets its own fresh ID, never reusing FerryBoat's gone ID")

func test_play_visits_chat_context_and_overlay(host: Node, tmp: String) -> void:
	var proj := tmp.path_join("play_ctx_proj")
	_build_code_game(proj)
	var dirs := FreeMake.layout(proj)
	# Simulate play_boot.gd writing a Play-visited level (strictly read after Play stops!)
	BoxIO.write_regular_text(dirs.saves, ".grove_runtime_items.jsonl",
		JSON.stringify({"event": "level_visit", "source": "node", "scene": "res://main.tscn", "name": "Secret Cellar", "script": "res://cellar.gd", "frame": 42}) + "\n" +
		JSON.stringify({"grove_id": "lantern_1", "name": "Lantern", "type": "Node3D", "scene": "", "creator": "res://game.gd:20", "place": "res://main.tscn", "count": 1}) + "\n"
	)
	var pout := FreeMake.inspect_play_outputs(proj)
	_check(pout.visited_levels.size() == 1 and str(pout.visited_levels[0].name) == "Secret Cellar", "inspect_play_outputs separates level_visit from runtime_items")
	_check(pout.runtime_items.size() == 1 and str(pout.runtime_items[0].name) == "Lantern", "inspect_play_outputs preserves runtime_items")

	var res := await CleanMap.build_clean_map(host, proj, "", {"skip_pass2": true, "play_outputs": pout})
	var secret_lv := {}
	for lv in res.map.levels:
		if str(lv.name) == "Secret Cellar": secret_lv = lv
	_check(not secret_lv.is_empty() and bool(secret_lv.visited_in_play), "Play-visited level appears in CleanMap levels")
	_check(not bool(secret_lv.reachable) and not str(secret_lv.unreachable_reason).is_empty(), "Play-only level states plainly that it cannot be opened directly")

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
	var r_ov := await CleanMap.build_clean_map(host, proj, ov.upper, {"skip_pass2": true})
	_check(r_ov.ok and _dir_digest(dirs.game) == g_before and _dir_digest(ov.upper) == u_before, "CleanMap on unapplied overlay writes nothing into game/ or overlay/upper/")
	FreeMake.discard_overlay(ov)

func test_free_board_levels_picking_and_async(host: Node, tmp: String) -> void:
	var proj := tmp.path_join("board_proj")
	_build_code_game(proj)
	var dirs := FreeMake.layout(proj)
	# Seed Play-visited unreachable level too
	BoxIO.write_regular_text(dirs.saves, ".grove_runtime_items.jsonl",
		JSON.stringify({"event": "level_visit", "source": "node", "scene": "res://main.tscn", "name": "Secret Cellar", "script": "res://cellar.gd", "frame": 10}) + "\n"
	)

	var studio = Studio.new()
	root.add_child(studio)
	var board = FreeBoard.new()
	board._view_gl_fallback = true
	board.clean_map_naming_override = func(_sys: String, _prompt: String, _imgs: Array) -> Dictionary:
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
	while (board._clean_map.is_busy() or board._clean_map.current_map.is_empty()) and Time.get_ticks_msec() < deadline:
		await process_frame

	_check(board._has_clean_map(), "FreeBoard populated CleanMap asynchronously on open")
	_check(board._level_pick.visible and board._level_pick.item_count >= 3, "Level picker shows Courtyard, Vault, and Secret Cellar (got %d)" % board._level_pick.item_count)

	# Switch to Level 0 (Courtyard) and click Watchman
	var sw0: Dictionary = await board.select_level_by_id("level_courtyard")
	_check(sw0.ok and not board.last_view.png_bytes.is_empty(), "FreeBoard renders Courtyard inside closed read-only bwrap")
	var w_rect := []
	for it in board.last_view.get("items", []):
		if it is Dictionary and str(it.get("id", "")) == "char_watchman" and it.get("screen_rect") is Array:
			w_rect = it.screen_rect; break
	_check(w_rect.size() == 4, "Courtyard render projects clickable screen_rect for Watchman")
	if w_rect.size() == 4:
		var pick0: Dictionary = board.pick_view_pixel(Vector2(float(w_rect[0]) + float(w_rect[2]) * 0.5, float(w_rect[1]) + float(w_rect[3]) * 0.5))
		_check(str(pick0.get("id", "")) == "char_watchman" and board.selected_item == "char_watchman", "Clicking Watchman on Level 0 selects char_watchman")

	# Switch to Level 1 (Vault) and click Archivist
	var sw1: Dictionary = await board.select_level_by_id("level_vault")
	_check(sw1.ok and not board.last_view.png_bytes.is_empty(), "FreeBoard renders Vault inside closed read-only bwrap")
	var a_rect := []
	for it in board.last_view.get("items", []):
		if it is Dictionary and str(it.get("id", "")) == "char_archivist" and it.get("screen_rect") is Array:
			a_rect = it.screen_rect; break
	_check(a_rect.size() == 4, "Vault render projects clickable screen_rect for Archivist")
	if a_rect.size() == 4:
		var pick1: Dictionary = board.pick_view_pixel(Vector2(float(a_rect[0]) + float(a_rect[2]) * 0.5, float(a_rect[1]) + float(a_rect[3]) * 0.5))
		_check(str(pick1.get("id", "")) == "char_archivist" and board.selected_item == "char_archivist", "Clicking Archivist on Level 1 selects char_archivist")

	# Selecting unreachable Play-only level shows honest plain message
	var sw_u: Dictionary = await board.select_level_by_id("level_secret_cellar")
	_check(not sw_u.ok and not bool(sw_u.get("reachable", true)) and board._text_preview_box.visible, "Unreachable Play-only level displays plain notice without faking a render")

	# Non-blocking on_step returns immediately (< 50 ms), skips Pass 2 while busy=true,
	# and upgrades to Pass 2 once busy=false without re-snapshotting on main thread.
	var ov := FreeMake.open_overlay(proj, "async_ov")
	BoxIO.write_regular_text(ov.upper, "story.gd", FileAccess.get_file_as_string(dirs.game.path_join("story.gd")) + "\n# touch\n")
	var p2_calls := {"n": 0}
	board._clean_map.naming_ask_override = func(_sys: String, _prompt: String, _imgs: Array) -> Dictionary:
		p2_calls.n += 1
		return {"raw": JSON.stringify({
			"levels": [
				{"name": "Courtyard", "method": "load_stage", "arg": 0, "arg_type": "int", "scene": "res://main.tscn"},
				{"name": "Vault", "method": "load_stage", "arg": 1, "arg_type": "int", "scene": "res://main.tscn"}
			]
		})}
	board.busy = true
	var t0 := Time.get_ticks_msec()
	board._clean_map.on_step({"project_dir": proj, "overlay": ov, "step": 1})
	var step_ms := Time.get_ticks_msec() - t0
	_check(step_ms < 250, "on_step returns immediately without blocking build (took %d ms)" % step_ms)
	var d_busy := Time.get_ticks_msec() + 20000
	while board._clean_map.is_busy() and Time.get_ticks_msec() < d_busy:
		await process_frame
	_check(p2_calls.n == 0 and str(board._clean_map.current_map.get("model_status", "")) == "deferred_while_busy", "Mid-build on_step while busy=true skips Pass 2 (calls=%d, status=%s)" % [p2_calls.n, str(board._clean_map.current_map.get("model_status", ""))])
	board.busy = false
	board._clean_map.request_refresh(false)
	var d_idle := Time.get_ticks_msec() + 20000
	while board._clean_map.is_busy() and Time.get_ticks_msec() < d_idle:
		await process_frame
	_check(p2_calls.n == 1 and str(board._clean_map.current_map.get("model_status", "")) == "refined", "Post-build refresh upgrades deferred Pass 1 map with Pass 2 (calls=%d, status=%s)" % [p2_calls.n, str(board._clean_map.current_map.get("model_status", ""))])

	# Passing pre-built snap_dir to build_clean_map reuses it without re-snapshotting; silent call_ctx passed to model.ask_free
	var snap_test := tmp.path_join("pre_snap")
	var sr := FreeWatch.make_readonly_snapshot(dirs.game, "", dirs.godot_cache, snap_test, false)
	_check(sr.ok, "Pre-built snapshot created")
	_write_text(snap_test.path_join("sentinel_reuse.txt"), "kept")
	var spy_script := GDScript.new()
	spy_script.source_code = """extends Node
var captured_ctx := {}
func ask_free(_sys: String, _q: String, _imgs: Array = [], _m: String = "", _cfg: Dictionary = {}, call_ctx: Dictionary = {}) -> Dictionary:
	captured_ctx = call_ctx.duplicate(true)
	return {"raw": "{}"}
"""
	spy_script.reload()
	var spy_model := Node.new(); spy_model.set_script(spy_script)
	var fake_mhost := Node.new(); fake_mhost.set_script(GDScript.new())
	var fh_script := GDScript.new()
	fh_script.source_code = "extends Node\nvar model: Node\n"
	fh_script.reload()
	fake_mhost.set_script(fh_script); fake_mhost.set("model", spy_model)
	root.add_child(fake_mhost); fake_mhost.add_child(spy_model)
	var r_snap := await CleanMap.build_clean_map(host, proj, "", {
		"snap_dir": snap_test, "skip_sandbox_probe": true, "no_save": true,
		"model_host": fake_mhost, "provider": "chatgpt", "current_model": "gpt-5.4"
	})
	_check(r_snap.ok and FileAccess.file_exists(snap_test.path_join("sentinel_reuse.txt")), "build_clean_map reuses caller-supplied snap_dir without re-snapshotting")
	var got_ctx: Dictionary = spy_model.get("captured_ctx")
	_check(not got_ctx.is_empty() and bool(got_ctx.get("silent", false)), "build_clean_map passes silent non-empty call_ctx to model.ask_free")
	fake_mhost.queue_free()
	Sandbox.remove_tree(snap_test)

	board._clean_map.cancel()
	FreeMake.discard_overlay(ov)

	board.close_board()
	studio.queue_free()
	await process_frame
