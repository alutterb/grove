extends "res://tests/clean_map_test.gd"

func _run_group(host: Node, tmp: String) -> void:
	await test_stable_ids_gone_and_renames(host, tmp)
	await test_names_survive_plain_refreshes(host, tmp)
	await test_unsent_naming_request_is_dropped(host, tmp)
	await test_cancel_rename_and_switch(host, tmp)
