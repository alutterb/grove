extends "res://tests/clean_map_test.gd"

func _run_group(host: Node, tmp: String) -> void:
	await test_code_shapes_backdrops_and_shared_names(host, tmp)
	await test_play_visits_chat_context_and_overlay(host, tmp)
