extends SceneTree
const Studio = preload("res://addons/grove/studio.gd")
const Store = preload("res://addons/grove/workspace.gd")
var checks = 0
var failures = 0
var path = "user://grove-studio-b-%d.json"%Time.get_ticks_usec()
func _init(): call_deferred("run")
func check(ok,message):
	checks+=1
	if not ok:
		push_error(message)
		failures+=1
func run():
	var f = FileAccess.open(path,FileAccess.WRITE)
	f.store_string(Store.encode(Store.blank()))
	f.close()
	var s=Studio.new()
	s.db=Store.new(path)
	root.add_child(s)
	s.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	await process_frame
	check(not s.db.world.props and "Empty scene" in s.info.get_parsed_text(),"Start in the empty scene")
	var rev = s.db.revision
	s._follow("puzzle")
	check(s._input_mode=="brief" and not s.pending.replace and "Chord" in s.input.text,"Puzzle source ready for review")
	check(s.pending.world.goals.size()==3 and s.db.revision==rev and not s.db.world.has("goals"),"Preview has no saved side effects")
	s._test()
	check("goal.finish" in s.info.get_parsed_text(),"Review routes")
	s._follow("path:goal.finish")
	check("Tide" in s.info.get_parsed_text() and "Echo" in s.info.get_parsed_text(),"Reachability witness")
	s._select("goals","chord")
	check(s.focus.id=="chord" and "Tide" in s.info.get_parsed_text(),"Goal inspection")
	s._follow("changes")
	s._accept()
	check(s.db.world.title=="Glass Choir" and s.db.world.zones.size()==3,"Commit from review")
	s._select("props","tide")
	s.input.text="Color it red."
	s._submit()
	s._follow("carry")
	check(s.pending.has("uncarried") and s.pending.world.migrations.size()==1,"Approve upgrade")
	s._follow("carry")
	check(not s.pending.world.has("migrations"),"Remove approval")
	s._follow("carry")
	s._accept()
	check(s.db.world.has("migrations"),"Persist approved migration")
	s._history(true)
	check(not s.db.world.has("migrations"),"Undo removes approval")
	s._history(false)
	check(s.db.world.has("migrations"),"Redo restores it")
	s._file_command(13)
	check("Off   Combat" in s.info.get_parsed_text(),"Systems available")
	s._follow("switch:inventory")
	check(s.pending.world.modules.inventory and not s.pending.world.modules.combat,"Individual module control")
	s._discard()
	s._file_command(12)
	check(s.pending.replace and s.pending.world.title=="Salt Line" and "REPAIR" in s.info.get_parsed_text(),"Replacement highlighted with route repair")
	s._discard()
	check(s.db.world.title=="Glass Choir","Discard protects the current game")
	s._file_command(0)
	s._accept()
	s.input.text="Link Main to Arbor (oasis). Add a sign named Pine in Arbor. To win, enter Arbor then use Pine."
	s._submit()
	check(s.pending.world.zones.has("arbor") and s.pending.summary.routes.has("goal.finish"),"Author's own brief")
	s._discard()
	s.input.text="Link Main to Loft. Require permission is true for main_to_loft. To win, enter Loft."
	s._submit()
	check(not s.pending and "No route" in s.info.get_parsed_text(),"Refuse blocked design")
	s.free()
	await process_frame
	for suffix in ["",".bak",".grove-tmp"]:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(path+suffix))
	print("Brief UI ",checks," checks, ",failures," failures.")
	quit(1 if failures else 0)

