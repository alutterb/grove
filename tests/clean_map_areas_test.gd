extends "res://tests/clean_map_test.gd"

func _run_group(host: Node, tmp: String) -> void:
	await test_animated_figure_owner(host, tmp)
	await test_small_code_built_rooms_keep_their_objects(host, tmp)
	await test_gone_items_leave_the_list(tmp)
	await test_objects_and_areas_with_awkward_names_stay_listed(host, tmp)
