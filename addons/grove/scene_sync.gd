@tool
extends RefCounted
## Bring edited Godot scenes into the game at the zone view's editor
## boundaries: switching to the Grove or 3D screen or to another scene tab,
## saving and running. Each changed source scene
## that passes Grove's checks is pinned again, and every prop that used its
## old copy moves to the new one, all as one Grove undo entry. A scene that
## fails keeps its approved copy, and a note says why.
const Store=preload("res://addons/grove/workspace.gd")
const Imported=preload("res://addons/grove/import_mesh.gd")
const SceneArt=preload("res://runtime/scene_art.gd")
# Source path -> its SHA-256 when a boundary last saw it.
static var seen={}

# Returns "" when every edited scene is in the game, else the reason, which
# also shows in Studio's note line. plugin.gd's _build cancels the run on a
# reason and names it in its toast.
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
	var taken={}
	var boxes={}
	for source in changed:
		var scene=Imported.read_scene(source)
		if scene.has("error"):
			notes.append("%s kept its approved version. %s"%[source.get_file(),scene.error])
			continue
		var copy=next.duplicate(true)
		for id in changed[source]:
			var mesh=scene.mesh.duplicate(true)
			var old=next.props[id].mesh
			if not boxes.has(old.sha256):
				var art=SceneArt.instance(old)
				boxes[old.sha256]=art.get("box")
				if art.has("node"): art.node.free()
			if boxes[old.sha256] is Vector3:
				var size=Vector3(mesh.size[0],mesh.size[1],mesh.size[2])*(Vector3(old.size[0],old.size[1],old.size[2])/boxes[old.sha256])
				mesh.size=[snappedf(size.x,0.0001),snappedf(size.y,0.0001),snappedf(size.z,0.0001)]
			Store.merge_record(copy.props[id],"props",{"mesh":mesh})
		var result=Store.verify(copy)
		if result.has("error"):
			notes.append("%s kept its approved version. %s"%[source.get_file(),result.error])
			continue
		next=result.world
		taken[source]=scene.mesh.sha256
	if taken:
		issue=screen.db.commit(next,screen.db.revision)
		if issue: return _report(screen,issue)
		seen.merge(taken,true)
		screen._refresh(true)
	if notes: return _report(screen,"\n".join(notes))
	screen._saved("Updated","%d Godot %s"%[taken.size(),"scene" if taken.size()==1 else "scenes"])
	return ""

# Source path -> IDs of the props pinned to another copy of it, for each
# source whose bytes changed since a boundary last saw them. A Grove undo or
# restore keeps its copy until the source changes. A moved or deleted
# source leaves its pinned copy in use.
static func _changed(world:Dictionary)->Dictionary:
	var current={}
	var changed={}
	for id in world.props:
		var mesh=world.props[id].get("mesh",{})
		if not mesh is Dictionary or mesh.get("profile")!="scene": continue
		if Store.Graph.Forge.validate(mesh): continue
		if not current.has(mesh.source):
			current[mesh.source]=FileAccess.get_sha256(mesh.source) if FileAccess.file_exists(mesh.source) else ""
		var sha=current[mesh.source]
		if sha!="" and sha!=mesh.sha256 and sha!=seen.get(mesh.source):
			if not changed.has(mesh.source): changed[mesh.source]=[]
			changed[mesh.source].append(id)
	for source in current:
		if not changed.has(source): seen[source]=current[source]
	return changed

static func _report(screen,reason:String)->String:
	screen._notify(reason,screen.AMBER)
	return reason
