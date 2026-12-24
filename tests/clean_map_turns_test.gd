extends "res://tests/clean_map_test.gd"

func _run_group(host: Node, tmp: String) -> void:
	await test_free_board_levels_picking_and_async(host, tmp, true)
