extends "res://tests/clean_map_test.gd"

func _run_group(_host: Node, tmp: String) -> void:
	await test_fresh_board_naming_and_tree(tmp)
