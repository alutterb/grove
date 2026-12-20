extends RefCounted
## Remove only recovery records made for a disposable test world.
const Recovery=preload("res://addons/grove/recovery.gd")

static func remove(path:String):
	if not path.begins_with("user://") or ".." in path:return
	var folder=Recovery.folder(path)
	for id in Recovery._entries(path):
		DirAccess.remove_absolute(folder.path_join(id))
	if DirAccess.dir_exists_absolute(folder):DirAccess.remove_absolute(folder)
