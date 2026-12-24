extends "res://tests/clean_map_test.gd"

func _run_group(host: Node, tmp: String) -> void:
	await test_scenery_characters_and_areas(host, tmp)
	await test_every_visible_mesh_has_one_item(host, tmp)
