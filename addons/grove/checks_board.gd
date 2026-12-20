@tool
extends Control
## A project-level list of checks, deliberately outside gameplay history.
const Checks=preload("res://addons/grove/game_checks.gd")
const Store=preload("res://addons/grove/workspace.gd")
const DEFAULT="Check the world."
var host
var previous
var body
var left
var status
var edit:CodeEdit
var list
var note
var heading
var bar
var run_button
var save_button
var close_button
var examples
var highlighted=false
var add_button
var add_goal
var path:String
var expected:String
var original:String
var revision:String
var report:Dictionary={}
var tested=""
var running=false
var stopping=false
var unreadable=false
var confirm=""

func open(editor):
	host=editor
	previous=get_viewport().gui_get_focus_owner()
	host.full_screen.hide()
	path=ProjectSettings.globalize_path(host.db.path).simplify_path().get_base_dir().path_join("checks.txt")
	revision=host.db.revision
	var sheet=host._card(self,host.INK,18,true,true)
	sheet.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	var page=host._box(sheet,true,true,true,14)
	var title=host._box(page,false,true,false,12)
	host._label(title,"GROVE",host.MINT,16)
	host._label(title,"/    Game checks",host.TEXT,20,true)
	close_button=host._button(title,"Back to scene",dismiss,false,"Esc")
	body=host._add(page,BoxContainer.new(),true,true)
	body.add_theme_constant_override("separation",16)
	left=_panel(body,host.PANEL,true)
	var section=host._box(left,false,true)
	host._label(section,"ENGLISH",host.MINT,13,true)
	status=host._label(section,"",host.SOFT,13)
	status.tooltip_text=path
	_wrap(left,"What should stay true?",host.TEXT,23)
	_wrap(left,"Write one check per line or add a rehearsal block. Test the saved world before saving these instructions.",host.SOFT,14)
	edit=host._add(left,CodeEdit.new(),true,true)
	edit.accessibility_name="English game checks"
	edit.gutters_draw_line_numbers=true
	edit.wrap_mode=TextEdit.LINE_WRAPPING_BOUNDARY
	edit.placeholder_text=DEFAULT
	edit.add_theme_constant_override("line_spacing",8)
	edit.add_theme_color_override("line_number_color",host.SOFT)
	host._entry(edit)
	host._font(edit,16)
	edit.add_theme_stylebox_override("normal",host._skin(host.INK,7,10,15,host.LINE))
	edit.add_theme_stylebox_override("focus",host._skin(host.INK,7,10,15,host.MINT))
	var add=host._box(left,false,true)
	add_goal=host._add(add,OptionButton.new(),true)
	add_goal.fit_to_longest_item=false
	add_goal.clip_text=true
	add_goal.accessibility_name="Choose a goal to test"
	host._style_button(add_goal)
	for id in host.db.world.get("goals",{}):
		var label=host.db.world.goals[id].get("name",id)
		var target=str(label)
		if "\n" in target or "\r" in target or '"' in target or target.length()>100 or Checks._objective(host.db.world,target).get("id")!="goal."+id:
			target="goal."+id
		add_goal.add_item(str(label) if target==label else target)
		add_goal.set_item_metadata(add_goal.item_count-1,"Complete %s within 60 seconds."%target)
	if not add_goal.item_count:add_goal.add_item("No goals yet")
	add_button=host._button(add,"+ Add goal",_append_goal)
	var hints=host._box(left,false,true)
	host._button(hints,"+ World",_append.bind(DEFAULT))
	host._button(hints,"+ Prop budget",_append.bind("Keep at most %d props."%maxi(1,host.db.world.props.size())))
	examples=host._button(hints,"Examples",_toggle_examples)
	_wrap(left,"Saving updates checks.txt beside the world. The game and its undo history stay intact.",host.SOFT,13).tooltip_text=path
	var right=host._box(body,true,true,true,10)
	var info=host._box(right,false,true)
	host._label(info,"SAVED WORLD",host.SOFT,13)
	host._label(info,host.db.world.get("title","World"),host.TEXT,14,true)
	host._label(info,"Revision  "+revision.left(9),host.SOFT,13)
	heading=host._label(right,"",host.TEXT,23,true)
	bar=host._box(right,false,true,false,4)
	var viewport=host._add(right,ScrollContainer.new(),true,true)
	viewport.horizontal_scroll_mode=ScrollContainer.SCROLL_MODE_DISABLED
	viewport.follow_focus=true
	list=host._box(viewport,true,true,false,9)
	var footer=host._box(page,false,true,false,9)
	note=host._label(footer,"",host.SOFT,14,true)
	save_button=host._button(footer,"Save checks",save,false,"Save the tested list alongside this world")
	run_button=host._button(footer,"Run checks",run_checks,true,"Ctrl or Cmd + Enter")
	resized.connect(_layout)
	_layout()
	_load()
	edit.text_changed.connect(_changed)
	edit.text_set.connect(_changed)
	edit.grab_focus()

func _layout():
	body.vertical=size.x<780
	left.get_parent().size_flags_stretch_ratio=1.15 if body.vertical else 0.85
	edit.custom_minimum_size.y=70 if body.vertical else 112

func _panel(parent,bg,tall:=false,edge=Color.TRANSPARENT):
	var card=host._card(parent,bg,14,true,tall)
	card.add_theme_stylebox_override("panel",host._skin(bg,8,16,13,edge))
	return host._box(card,true,true,tall,9)

func _wrap(parent,value,color,px=15):
	var label=host._label(parent,str(value),color,px,true)
	label.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
	label.text_overrun_behavior=TextServer.OVERRUN_NO_TRIMMING
	return label

func _notice(value:String,color):
	note.text=value
	note.tooltip_text=value
	host._font(note,14,color)

func _stamp()->String:
	var parent=DirAccess.open(path.get_base_dir())
	if not parent or parent.is_link(path.get_file()) or DirAccess.dir_exists_absolute(path):return ""
	if not FileAccess.file_exists(path):return "missing"
	var file=FileAccess.open(path,FileAccess.READ)
	if not file or file.get_length()>Checks.MAX_BYTES:return ""
	file.close()
	return FileAccess.get_sha256(path)

func _load():
	expected=_stamp()
	if expected=="missing":original=DEFAULT
	elif expected:
		var raw=FileAccess.get_file_as_bytes(path)
		var decoded=raw.get_string_from_utf8()
		if raw.has(0) or decoded.sha256_text()!=expected:expected=""
		else:original=decoded.replace("\r\n","\n").replace("\r","\n").trim_suffix("\n")
	unreadable=not expected
	edit.text=original
	_changed()
	if unreadable:
		_reset("Cannot open checks.txt",host.RED)
		_wrap(list,"Use a readable UTF-8 file of at most 16 KiB beside the world. Check for a link or another writer.",host.TEXT)
		_notice("Close this panel and check the file.",host.RED)

func _dirty()->bool:
	return edit.text!=original

func _controls():
	examples.disabled=running or unreadable
	edit.editable=not unreadable and not running
	run_button.text=("Stopping…" if stopping else "Stop test") if running else "Run checks"
	run_button.disabled=unreadable or stopping
	add_goal.disabled=not edit.editable or add_goal.get_item_metadata(0)==null
	add_button.disabled=add_goal.disabled
	close_button.disabled=running
	close_button.text="Discard edits" if confirm=="close" else "Back to scene"
	var eligible=report.has("passed") and not report.has("error") and tested==edit.text
	save_button.disabled=not edit.editable or not eligible or (not _dirty() and expected!="missing")
	save_button.text="Save anyway" if confirm=="save" else "Save checks"
	status.text="Unsaved changes" if _dirty() else ("New checks.txt" if expected=="missing" else "Saved in checks.txt")
	host._font(status,13,host.AMBER if _dirty() else host.SOFT)

func _reset(label,color):
	heading.text=label
	host._font(heading,23,color)
	for container in [list,bar]:
		for old in container.get_children():
			container.remove_child(old)
			old.queue_free()
	list.get_parent().scroll_vertical=0

func _unmark():
	if not highlighted:return
	# A newline inserted above a result also moves that result's background.
	for line in edit.get_line_count():
		if edit.get_line_background_color(line).a:edit.set_line_background_color(line,Color.TRANSPARENT)
	highlighted=false

func _changed():
	_unmark()
	confirm=""
	tested=""
	report={}
	_controls()
	_help()
	_notice("Run this draft to review the results." if _dirty() else "Tests run locally in a private copy.",host.SOFT)

func _append_goal():
	if not add_goal.disabled:_append(add_goal.get_item_metadata(add_goal.selected))

func _append(sentence:String):
	if not edit.editable:return
	edit.set_caret_line(edit.get_line_count()-1)
	edit.set_caret_column(edit.get_line(edit.get_caret_line()).length())
	edit.deselect()
	edit.insert_text_at_caret(("\n" if edit.text and not edit.text.ends_with("\n") else "")+sentence)
	edit.grab_focus()

func _toggle_examples():
	if not report.is_empty() and examples.text=="Results":
		_show_results()
	else:_help()

func _help():
	if running:return
	examples.text="Results" if report else "Examples"
	if heading.text=="Start with one expectation":return
	_reset("Start with one expectation",host.TEXT)
	for pair in [["WORLD","Check the world.","Validate the saved world, including linked records."],["OBJECT","Expect a lantern named Sol in Grove.","Replace the kind, name and location with your own."],["BUDGET","Keep at most 50 props.","Set a maximum across all scenes."],["PLAYTEST","Complete Return Signal within 60 seconds.","Choose a goal and add a time limit. The player walks and interacts in Godot."],["CONTINUITY","Expect no continuity findings.","Check unreachable content and project decisions that need review."],["DEPENDENCY","Expect a link from props.ledger to dialogue.greeting within 3 steps.","Track one link across future edits."],["LANDINGS","Check the landings.","Check support and clearance at spawn and portals."],["WALK","Walk to Hall then (0, -9) at elevation 4 within 20 seconds.","Verify a path through named surfaces or coordinates using player controls."],["PATROL","Check Ari's patrol.","Rehearse the selected patrol in isolation, including its return leg."],["SCHEDULE","Check Ari's schedule.","Check paths between daily destinations and back with the initial world conditions."],["ACTOR ROUTE","Check Ari's route to Crossing.","Check from the actor's start to the center of a walkable surface."],["REHEARSAL","Rehearse Opening.\nUse props.gate.\nExpect zone zones.hall.\nEnd rehearsal.","Test the sequence using game rules. This assumes free movement within a zone."]]:
		var tile=_panel(list,host.PANEL)
		host._label(tile,pair[0],host.MINT,12)
		_wrap(tile,pair[1],host.TEXT,16)
		_wrap(tile,pair[2],host.SOFT,13)
	_wrap(list,"Up to 32 checks and 4 player runs. Start a comment line with #.",host.SOFT,13)

func _line(number):
	edit.grab_focus()
	var n=clampi(number-1,0,edit.get_line_count()-1)
	edit.set_caret_line(n)
	edit.select(n,0,n,edit.get_line(n).length())
	edit.center_viewport_to_caret()

func _show_results():
	examples.text="Examples"
	_unmark()
	var passed=report.results.filter(func(r):return r.passed).size()
	var total=report.results.size()
	_reset("%d of %d passed"%[passed,total],host.MINT if report.passed else host.RED)
	var first_failure=null
	for row in report.results:
		var col=host.MINT if row.passed else host.RED
		highlighted=true
		edit.set_line_background_color(row.line-1,Color(col,0.09 if row.passed else 0.22))
		var span=host._add(bar,ColorRect.new(),true)
		span.color=col
		span.custom_minimum_size.y=6
		span.tooltip_text=row.request
		var tile=_panel(list,host.PANEL if row.passed else Color("352728"),false,Color.TRANSPARENT if row.passed else col)
		if not row.passed and first_failure==null:first_failure=tile.get_parent()
		var top=host._box(tile,false,true)
		host._label(top,"PASSED" if row.passed else "FAILED",col,12)
		if row.has("ticks"):
			host._label(top,"%.2f s   /   %d s     ·     %.2f m"%[row.ticks/60.0,row.limit,row.meters],host.TEXT,14,true)
		else:host._label(top,"",host.SOFT,13,true)
		host._button(top,"Line %d"%row.line,_line.bind(row.line),false,"Select this check in the editor")
		_wrap(tile,row.request,host.TEXT,16)
		var text=str(row.detail if row.passed else row.reason)
		if row.passed and row.has("ticks"):
			text="%d interactions     ·     %.2f s to spare"%[row.get("events",[]).size(),row.limit-row.ticks/60.0]
		if text:_wrap(tile,text,host.SOFT if row.passed else col,14)
		if row.get("events",[]):
			var zones=[]
			for ev in row.events:
				for z in [ev.start.zone,ev.end.zone]:
					if not zones or zones[-1]!=z:zones.append(z)
			var names=[]
			for z in zones:names.append(host.db.world.zones.get(z,{}).get("name",z))
			_wrap(tile,"   →   ".join(names),host.MINT,13)
	if first_failure:_reveal(first_failure)

func _reveal(node):
	await get_tree().process_frame
	await get_tree().process_frame
	if is_instance_valid(node) and node.get_parent()==list:list.get_parent().ensure_control_visible(node)

func _blocked(message):
	_unmark()
	examples.text="Examples"
	report={}
	tested=""
	_reset("Review needed",host.RED)
	_wrap(list,message,host.TEXT)
	_notice(message,host.RED)
	_controls()

func _stale()->String:
	if host.db.revision!=revision or host.db.check_disk():
		return "World changed. Reopen the project and run your checks again."
	if _stamp()!=expected:
		return "Checks changed on disk. Copy your edits, then reopen Game checks."
	return ""

func run_checks():
	if running:
		stopping=true
		_controls()
		return
	if unreadable:return
	confirm=""
	report={}
	var issue=_stale()
	if issue:
		_blocked(issue)
		return
	var text=edit.text
	var parsed=Checks.parse(text)
	if parsed.has("error"):
		_blocked(parsed.error)
		return
	var snapshot=Store.read_world(host.db.path)
	if snapshot.get("revision","")!=revision:
		_blocked("The saved world could not be verified. Reload the project.")
		return
	_unmark()
	examples.text="Examples"
	running=true
	_controls()
	_reset("Running %d checks…"%parsed.checks.size(),host.MINT)
	_wrap(list,"The player uses a private copy of your saved world. You can stop this run without changing the game.",host.SOFT)
	_notice("Waiting for Godot…",host.SOFT)
	var result=await Checks.run(self,snapshot.world,text,func():return stopping)
	running=false
	var stopped=stopping
	stopping=false
	if stopped:
		_blocked("Stopped. Run again when ready.")
		return
	issue=_stale()
	if issue or text!=edit.text:
		_blocked(issue if issue else "Instructions changed. Run the draft again.")
		return
	if result.has("error"):
		_blocked(result.error)
		return
	tested=text
	report=result
	_show_results()
	_controls()
	_notice("All checks passed." if result.passed else "Review failed checks before saving.",host.MINT if result.passed else host.RED)

func _serialized()->String:
	if tested.ends_with("\n") or tested.to_utf8_buffer().size()==Checks.MAX_BYTES:return tested
	return tested+"\n"

func _write()->String:
	var issue=_stale()
	if issue:return issue
	issue=Store.Recovery.capture(host.db.path,revision,"Checks edit")
	if issue:return issue
	var temp=path+".grove-tmp-"+Crypto.new().generate_random_bytes(12).hex_encode()
	var raw=_serialized()
	var file=FileAccess.open(temp,FileAccess.WRITE)
	if not file:return "Cannot stage checks beside the world."
	var ok=file.store_string(raw)
	file.close()
	if not ok or FileAccess.get_sha256(temp)!=raw.sha256_text():issue="Could not verify staged checks."
	if not issue:issue=_stale()
	if not issue and DirAccess.rename_absolute(temp,path)!=OK:issue="Could not replace checks.txt."
	if issue:DirAccess.remove_absolute(temp)
	return issue

func save():
	if save_button.disabled or running or tested!=edit.text or not report.has("passed"):return
	if not report.passed and confirm!="save":
		confirm="save"
		_notice("These checks will fail in the next build. Save anyway to confirm.",host.AMBER)
		_controls()
		return
	confirm=""
	var issue=Store.Recovery.reserve(host.db.path)
	if issue:
		_blocked(issue)
		return
	issue=_write()
	Store.Recovery.release(host.db.path)
	if issue:
		_blocked(issue)
		return
	original=tested
	expected=_serialized().sha256_text()
	_controls()
	_notice("Saved in checks.txt. The game is unchanged.",host.MINT)

func dismiss():
	if running:return
	if _dirty() and confirm!="close":
		confirm="close"
		_notice("Leave without saving? Choose Discard edits to confirm.",host.AMBER)
		_controls()
		return
	host.checks_board=null
	host.full_screen.show()
	if is_instance_valid(previous) and previous.is_visible_in_tree():previous.grab_focus()
	hide()
	queue_free()

func _input(event):
	if not is_visible_in_tree() or not event is InputEventKey or not event.pressed or event.echo:return
	if event.keycode==KEY_ESCAPE:
		get_viewport().set_input_as_handled()
		if running:
			if not stopping:run_checks()
		else:dismiss()
	elif event.keycode==KEY_ENTER and event.is_command_or_control_pressed():
		get_viewport().set_input_as_handled()
		if not running:run_checks()

