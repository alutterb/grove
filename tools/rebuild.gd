extends SceneTree
# Rebuild the included RPG without touching your working world.
const Store = preload("res://addons/grove/workspace.gd")
const English = preload("res://addons/grove/english.gd")
func _init():
	var text = FileAccess.get_file_as_string("res://examples/last_relay.txt")
	var empty = Store.blank()
	var plan = English.plan(text,empty)
	var result = Store.apply(empty,plan)
	if result.has("error"):
		printerr(result.error)
		quit(1)
		return
	var raw = Store.encode(result.world)
	var target = "res://examples/last_relay.json"
	if "--refresh-sample" in OS.get_cmdline_user_args():
		var file = FileAccess.open(target,FileAccess.WRITE)
		file.store_string(raw)
		file.close()
	elif FileAccess.get_file_as_string(target) != raw:
		printerr("The shipped sample does not match the text.")
		quit(1)
		return
	print("PASS    ",plan.ops.size()," operations from English generated the same playable sample.")
	quit()
