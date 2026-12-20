extends SceneTree
## Refresh bundled sample voices and their timings on an authoring machine.
const Bake=preload("res://addons/grove/bake.gd")
const Brief=preload("res://addons/grove/brief.gd")
const Store=preload("res://addons/grove/workspace.gd")
func _init():
	for name in ["sun_archive","signal_atlas","night_signal"]:
		var result=Brief.compile(FileAccess.get_file_as_string("res://examples/"+name+".brief.txt"),Store.blank())
		if result.has("error"):
			printerr(result.error)
			quit(1)
			return
		var report=Bake.seed(result.world)
		print(name,"   ",report)
		if report.has("error") or report.unaligned or not report.aligned:
			quit(1)
			return
	quit()
