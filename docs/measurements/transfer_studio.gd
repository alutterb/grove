extends "res://tests/coating_studio_test.gd"
## Run from the distributed project. Each command in the recorded command file is
## an independent edit of the imported sample. Studio uses a private workspace.
func exercise():
	await process_frame
	var stamp=FileAccess.get_sha256(path)
	await show_command("Import designs from Studio.zip.")
	if not check(screen.pending and screen.pending.world.props.size()==6,"Six previewed designs"):return
	check(screen.db.world.props.is_empty() and FileAccess.get_sha256(path)==stamp,"Import is a draft")
	screen._discard()
	check(screen.db.world.props.is_empty() and FileAccess.get_sha256(path)==stamp,"Discard leaves sky unchanged")
	await show_command("Import designs from Studio.zip.")
	screen._accept()
	await process_frame
	var loaded=Store.new(path)
	if not check(loaded.open()=="" and loaded.world.props.size()==6,"Load six restored props from disk"):return
	check(loaded.world.props.arcade.mesh.surfaces["part:inlays"].resolution==256,"Inlay maps in save")
	screen._history(true)
	check(screen.db.world.props.is_empty(),"Revert transfer in one step")
	screen._history(false)
	check(screen.db.world.props.size()==6,"Restore designs in one step")
	var lines=FileAccess.get_file_as_string("res://docs/measurements/05M-commands.txt").strip_edges().split("\n")
	var before=screen.db.revision
	for line in lines:
		var board=await show_command(line)
		if line.begins_with("Show collision") or line.begins_with("Inspect surfaces"):
			if not check(board and board.coat_page.visible and board.coat_item.id in line.to_lower(),line):return
			board.dismiss()
		else:
			if not check(screen.pending and screen.pending.diff.size()==1,line):return
			screen._discard()
		check(not screen.pending and screen.db.revision==before and screen.db.world.props.size()==6,"Draft only")
	check(lines.size()==42,"Check all six input groups")
	await show_command("Import material from Filigree onto part Foot of Orbit.")
	if not check(screen.pending and screen.pending.diff.size()==1,"Apply separate import"):return
	screen._accept()
	var current=Store.new(path)
	check(current.open()=="" and current.world.props.orbit.mesh.surfaces["part:foot"].pattern=="source","Save material")
	check(current.world.props.orbit.mesh.collision.exclude==["blades"],"Keep physics intact")
