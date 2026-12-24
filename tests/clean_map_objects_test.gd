extends "res://tests/clean_map_test.gd"

func _run_group(host: Node, tmp: String) -> void:
	var project := tmp.path_join("patrol")
	FreeMake.init_project(project)
	var game := project.path_join("game")
	_write_text(game.path_join("project.godot"), "config_version=5\n[application]\nconfig/name=\"Patrol\"\nrun/main_scene=\"res://main.tscn\"\n")
	_write_text(game.path_join("main.tscn"), "[gd_scene format=3]\n[ext_resource type=\"Script\" path=\"res://main.gd\" id=\"1\"]\n[node name=\"Patrol\" type=\"Node3D\"]\nscript=ExtResource(\"1\")\n")
	_write_text(game.path_join("main.gd"), """extends Node3D
var team := Node3D.new()
func _ready():
	add_child(team)
	for i in 3:
		var guard := CharacterBody3D.new()
		team.add_child(guard)
		guard.position.x = 3.0 * (i - 1)
		var body := MeshInstance3D.new()
		body.name = "Body"
		body.mesh = CapsuleMesh.new()
		guard.add_child(body)
	var mesh := BoxMesh.new()
	for x in [0, 1]:
		var tile := MeshInstance3D.new()
		tile.mesh = mesh
		tile.position = Vector3(x, 0, 5)
		add_child(tile)
	var batch := MultiMeshInstance3D.new()
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mesh
	mm.instance_count = 3
	mm.visible_instance_count = 2
	for i in 3: mm.set_instance_transform(i, Transform3D(Basis(), Vector3(3 - i, 0, 5)))
	batch.multimesh = mm
	add_child(batch)
func _process(dt):
	for guard in team.get_children(): guard.position.z += dt
""")
	var asked := []
	var answer := func(_sys, prompt, images):
		var rows: Array = JSON.parse_string(prompt.get_slice("Pass-1 items: ", 1).get_slice("\nCode:", 0))
		var kinds := rows.filter(func(row): return row.has("picture"))
		asked.append(kinds.size())
		_check(images.size() == 1 and kinds.size() == 1, "One representative for four touching tiles, including the two visible copies")
		if images.is_empty() or kinds.is_empty(): return {"raw": "{}"}
		var image := Image.new()
		_check(image.load_png_from_buffer(Marshalls.base64_to_raw(images[0].data)) == OK and image.get_pixel(48, 48) != image.get_pixel(2, 2), "The representative contains the tile")
		return {"raw": JSON.stringify({"names": {kinds[0].id: "Paving tile"}})}
	var result := await CleanMap.build_clean_map(host, project, "", {"ask_fn": answer})
	var map: Dictionary = result.map
	var fresh := map.duplicate(true)
	var kinds: Array = map.items.values().filter(func(it): return it.has("members"))
	_check(asked == [1] and kinds.size() == 1 and kinds[0].members.size() == 4, "Unbatched and batched shapes fold together without joining along the edge")
	if kinds.is_empty(): return
	var kind: Dictionary = kinds[0]
	var targets := CleanMap.level_pick_targets(map, map.levels[0].id)
	for i in 3:
		var path := "@Node3D#0/@CharacterBody3D#%d" % i
		var actors := targets.filter(func(t): return path in t.nodes)
		_check(actors.size() == 1 and actors[0].category == "character" and actors[0].pos[0] == 3 * (i - 1), "A walking guard resolves by sibling order at " + path)
		_check(targets.any(func(t): return path + "/Body" in t.nodes and t.get("parent_id") == actors[0].id), "The guard owns its body")
	var all := CleanMap.item_chat_context(map, kind.id)
	_check(all.nodes.size() == 2 and all.copies["@MultiMeshInstance3D#0"].size() == 2 and all.members.size() == 4, "The kind carries all four targets into chat")
	var picked := ""
	for id in kind.members:
		var one := CleanMap.item_chat_context(map, id)
		_check(one.name == "Paving tile" and one.members.is_empty() and one.nodes.size() + one.copies.size() == 1, "The model name reaches each individual target")
		if one.pos[0] == 3:
			_check(one.copies["@MultiMeshInstance3D#0"] == [0], "The rightmost tile is the first batch index")
			picked = id
	CleanMap.apply_user_rename(map, picked, "Trapdoor")
	CleanMap.apply_user_rename(map, kind.id, "Panels")
	var refreshed := CleanMap.reconcile(map, fresh)
	_check(refreshed.items[picked].name == "Trapdoor" and refreshed.items[kind.id].name == "Panels", "Member and kind have separate durable names")
	_check(kind.members.all(func(id): return id == picked or refreshed.items[id].name == "Panels"), "A kind rename leaves individual renames alone")
