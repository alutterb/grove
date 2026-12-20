@tool
extends Control
## Restores require review followed by a distinct confirmation. Opening this
## screen never creates backups or rewrites the project.
var host
var previous
var body
var action
var message
var cancel
var report={}
var selected={}
var cards={}

static func show_for(editor):
	if editor.busy or editor.request_context or editor.focused:return
	if editor.pending:
		editor._notify("Apply or discard your current proposal before opening backups.",editor.AMBER)
		return
	if editor.get_node_or_null("GroveRecovery"):return
	var board=preload("res://addons/grove/recovery_board.gd").new()
	board.name="GroveRecovery"
	editor.add_child(board)
	board.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	board.open(editor)

func _label(parent,text,color,size=15):
	var node=host._label(parent,text,color,size,true)
	node.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
	node.text_overrun_behavior=TextServer.OVERRUN_NO_TRIMMING
	return node

func _section(bg):
	return host._box(host._card(body,bg,16,true),true,true,false,8)

func open(editor):
	host=editor
	previous=get_viewport().gui_get_focus_owner()
	host.full_screen.hide()
	var sheet=host._card(self,host.INK,18,true,true)
	sheet.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	var page=host._box(sheet,true,true,true,12)
	var header=host._box(page,false,true,false,12)
	host._label(header,"GROVE",host.MINT,16)
	host._label(header,"/    Backups and recovery",host.TEXT,20,true)
	host._button(header,"Refresh",refresh)
	var back=host._button(header,"Back to scene",dismiss,false,"Esc")
	var scroller=host._add(page,ScrollContainer.new(),true,true)
	scroller.horizontal_scroll_mode=ScrollContainer.SCROLL_MODE_DISABLED
	scroller.follow_focus=true
	body=host._box(scroller,true,true,false,10)
	var footer=host._box(page,false,true,false,12)
	message=_label(footer,"",host.SOFT,14)
	cancel=host._button(footer,"Cancel",_cancel)
	action=host._button(footer,"Restore",_commit,true)
	refresh()
	back.grab_focus()

func _notice(text,color):
	message.text=text
	host._font(message,14,color)

func _cancel():
	if selected and cards.has(selected.id):
		var card=cards[selected.id]
		card.add_theme_stylebox_override("panel",host._skin(host.PANEL,0,16,16))
	selected={}
	cancel.hide()
	action.hide()
	_notice("Choose Review to see what an earlier version will replace.",host.SOFT)

func refresh():
	_cancel()
	cards.clear()
	for child in body.get_children():
		body.remove_child(child)
		child.queue_free()
	report=host.db.recovery_status()
	var current=_section(host.PANEL)
	_label(current,"ACTIVE PROJECT",host.MINT,13)
	_label(current,"Unable to open the project" if host.db.failure else str(host.db.world.get("title","Untitled")),host.TEXT,23)
	_label(current,report.status,host.AMBER if host.db.failure or report.busy else host.TEXT)
	_label(current,report.migration,host.SOFT,14)
	if report.interrupted:
		var warning=_section(host.PANEL)
		var row=host._box(warning,false,true,false,10)
		host._label(row,"Interrupted write",host.AMBER,19,true)
		host._button(row,"Review interruption",_interrupted,true)
		_label(warning,"Close any other Grove editor using this project. Review the interruption before saving or restoring.",host.TEXT)
	elif report.busy:
		_notice("A writer or an unavailable lock is blocking changes. Close the other editor, then refresh.",host.AMBER)
	_label(body,"Earlier versions",host.TEXT,21)
	_label(body,"Grove keeps five verified versions on this computer. Each includes the world, its pages and the saved checks. Player saves stay separate.",host.SOFT,14)
	if report.backups.is_empty():
		var empty=_section(host.PANEL)
		_label(empty,"No backups yet",host.TEXT,18)
		_label(empty,"Your first edit or change to game checks will save a copy of the previous version.",host.SOFT)
		_notice("Backups are stored beside the world file.",host.SOFT)
	for backup in report.backups:
		var card=_section(host.PANEL)
		cards[backup.id]=card.get_parent()
		var line=host._box(card,false,true,false,12)
		var details=host._box(line,true,true,false,6)
		_label(details,str(backup.title),host.TEXT,18)
		var checks="Checks included" if backup.checks else "No saved checks"
		if backup.id=="legacy":checks="Keep current checks"
		var facts=PackedStringArray([backup.time,backup.reason])
		if backup.get("contents",""):facts.append(backup.contents)
		facts.append(checks)
		facts.append(backup.revision.left(10))
		_label(details,"   ·   ".join(facts),host.SOFT,14)
		if backup.error:_label(details,backup.error.left(240),host.AMBER,14)
		var button=host._button(line,"Review",_review.bind(backup),false,"Review this version before replacing the active world")
		button.accessibility_name="Review "+str(backup.title)+" "+backup.time
		button.disabled=report.interrupted or report.busy or not backup.error.is_empty()

func _review(row:Dictionary):
	if row.error or report.interrupted or report.busy:return
	_cancel()
	selected=row
	cards[row.id].add_theme_stylebox_override("panel",host._skin(host.PANEL,0,15,15,host.MINT))
	var change="This version has no saved checks."
	if row.id=="legacy":change="The current checks stay in place."
	elif row.checks:change="The saved checks will also be restored."
	elif FileAccess.file_exists(host.db.Recovery.checks_path(host.db.path)):change="This will remove the current checks.txt."
	_notice("Restore “%s” (%s)? %s This clears Undo."%[row.title,row.revision.left(10),change],host.AMBER)
	cancel.show()
	action.text="Restore version"
	action.show()
	cancel.grab_focus()

func _interrupted():
	selected={"id":"interrupted"}
	_notice("Confirm all other editors are closed. Grove will finish any pending restore and release the writer lock.",host.AMBER)
	cancel.show()
	action.text="Finish recovery"
	action.show()
	cancel.grab_focus()

func _commit():
	if not selected:return
	var repair=selected.id=="interrupted"
	var issue=host.db.recover_interrupted(report.token) if repair else host.db.restore_snapshot(selected.id,report.token)
	if issue:
		refresh()
		_notice(issue.left(340),host.AMBER)
		return
	if host.db.failure:
		refresh()
		_notice("The interrupted write was cleared. Choose a verified version to restore.",host.AMBER)
		return
	dismiss()
	host._recovered()

func dismiss():
	host.full_screen.show()
	hide()
	if is_instance_valid(previous) and previous.is_visible_in_tree():previous.grab_focus()
	queue_free()

func _input(event):
	if not is_visible_in_tree() or not event is InputEventKey or not event.pressed or event.echo:return
	if event.keycode==KEY_ESCAPE:
		get_viewport().set_input_as_handled()
		if selected:_cancel()
		else:dismiss()

