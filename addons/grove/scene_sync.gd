@tool
extends RefCounted
## Bring edited Godot scenes into the game at editor boundaries: switching
## to the Grove or 3D screen, saving and running. Each changed source scene
## that passes Grove's checks is pinned again, and every prop that used its
## old copy moves to the new one, all as one Grove undo entry. A scene that
## fails keeps its approved copy, and a note says why.
const Store=preload("res://addons/grove/workspace.gd")
const Imported=preload("res://addons/grove/import_mesh.gd")

static func on_screen(screen,screen_name:String):
	if screen_name in ["Grove","3D"]: boundary(screen)

# Returns "" when every edited scene is in the game, else the reason.
# plugin.gd's _build cancels the run on a reason.
static func boundary(screen)->String:
	if not is_instance_valid(screen) or screen.db.failure or screen.db.revision=="" or screen.focused: return ""
	var changed=_changed(screen.db.world)
	if changed.is_empty(): return ""
	if screen.busy or screen.pending or screen.request_context:
		return _report(screen,"Apply or discard the open review first. Grove has not taken the edited Godot scenes.")
	var issue=screen.db.check_disk()
	if issue: return _report(screen,issue)
	var next=screen.db.world
	var notes=PackedStringArray()
	var updated=0
	for source in changed:
		var scene=Imported.read_scene(source)
		if scene.has("error"):
			notes.append("%s kept its approved version. %s"%[source.get_file(),scene.error])
			continue
		var ops=[]
		for id in changed[source]: ops.append({"op":"patch","table":"props","id":id,"value":{"mesh":scene.mesh}})
		var result=Store.apply(next,{"ops":ops})
		if result.has("error"):
			notes.append("%s kept its approved version. %s"%[source.get_file(),result.error])
			continue
		next=result.world
		updated+=1
	if updated:
		issue=screen.db.commit(next,screen.db.revision)
		if issue: return _report(screen,issue)
		screen._refresh(true)
	if notes: return _report(screen,"\n".join(notes))
	screen._saved("Updated","%d Godot %s"%[updated,"scene" if updated==1 else "scenes"])
	return ""

# Source path -> IDs of the props pinned to an older copy of it. A moved or
# deleted source leaves its pinned copy in use.
static func _changed(world:Dictionary)->Dictionary:
	var current={}
	var changed={}
	for id in world.props:
		var mesh=world.props[id].get("mesh",{})
		if mesh.get("profile")!="scene": continue
		if not current.has(mesh.source):
			current[mesh.source]=FileAccess.get_sha256(mesh.source) if FileAccess.file_exists(mesh.source) else ""
		if current[mesh.source]!="" and current[mesh.source]!=mesh.sha256:
			if not changed.has(mesh.source): changed[mesh.source]=[]
			changed[mesh.source].append(id)
	return changed

static func _report(screen,reason:String)->String:
	screen._notify(reason,screen.AMBER)
	if Engine.is_editor_hint():
		EditorInterface.get_editor_toaster().push_toast(reason,EditorToaster.SEVERITY_WARNING)
	return reason
