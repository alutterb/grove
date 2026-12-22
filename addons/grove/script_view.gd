@tool
extends RefCounted
## Game scripts in Studio: the review before Apply, the inspector and the
## editor. Every edit goes through the same world check and review as a
## model reply.
const Parse = preload("res://runtime/script_parse.gd")
const Store = preload("res://addons/grove/workspace.gd")

# Added, changed and removed scripts, with their full source, above the rest
# of the review.
static func review(host, before:Dictionary, after:Dictionary) -> void:
	var old = before.get("scripts", {})
	var draft = after.get("scripts", {})
	var changed = draft.keys().filter(func(id): return old.get(id) != draft[id])
	var removed = old.keys().filter(func(id): return not draft.has(id))
	if changed.is_empty() and removed.is_empty(): return
	host._text("SCRIPTS", host.AMBER, 12)
	host._text("Read this code before you apply. Grove runs it in its own interpreter, where it can only read and change the running game: health, flags, items, XP, the player's position and HUD text, and where objects, characters and enemies are, how they look, their health and copies of them. Your project stays as you wrote it. Check routes never presses script keys or runs ticks and falls.", host.SOFT, 13, 2)
	for id in changed:
		_show(host, draft[id], "new" if not old.has(id) else "changed")
	for id in removed:
		host._text("Removed   " + old[id].name, host.RED, 13)
	host._text("", host.SOFT, 6)

static func inspect(host, record:Dictionary, id:String) -> void:
	_show(host, record, "")
	if _editable(host): host._link("Edit script", {"edit_script":id})

# Edits start from the applied world, like every other edit in Studio.
static func _editable(host) -> bool:
	return not (host.busy or host.pending or host.request_context or host.focused)

static func _show(host, record:Dictionary, state:String) -> void:
	var program = Parse.parse(record.source)
	var lines = record.source.count("\n") + 1
	host._text("%s   ·   %d line%s%s" % [record.name, lines, "" if lines == 1 else "s", "   ·   " + state if state else ""], host.TEXT, 15)
	if program.has("error"):
		host._text(program.error, host.RED, 13)
	else:
		var info = Parse.summary(program)
		host._text("Listens for   " + (", ".join(info.listens) if info.listens else "nothing"), host.SOFT, 13)
		host._text("Changes   " + (", ".join(info.changes) if info.changes else "only its own variables"), host.SOFT, 13)
	host.info.push_mono()
	host._text(record.source, host.TEXT, 12, 2)
	host.info.pop()

# The source in an editable box. Preview edit checks it, then opens the usual
# review, so Apply saves it with undo.
static func edit(host, id:String) -> void:
	if not _editable(host): return
	var record = host.db.world.scripts[id]
	host._close_external()
	host._open_right("SCRIPT   /   " + record.name.to_upper())
	host._link("Back to details", "details")
	host._text("\nEdit the code below, then click Preview edit. Grove checks it the same way it checks the model's scripts.", host.SOFT, 13, 2)
	host.external = host._card(host.bar, host.INK, 6)
	var pane = host._box(host.external, true, true)
	var buttons = host._box(pane)
	var code = host._add(pane, CodeEdit.new(), true)
	code.name = "Source"
	code.text = record.source
	code.custom_minimum_size.y = 260
	host._entry(code)
	host._button(buttons, "Preview edit", func(): _preview(host, id, code.text), true)
	host._button(buttons, "Cancel", host._close_external)
	host.input.hide()

static func _preview(host, id:String, source:String) -> void:
	var plan = {"ops":[{"op":"patch","table":"scripts","id":id,"value":{"source":source}}]}
	var checked = Store.apply(host.db.world, plan)
	if checked.has("error"):
		# Keep the editor open so the author can fix the line.
		host._text(checked.error, host.RED, 13, 2)
		host._notify(checked.error, host.RED)
		return
	host._close_external()
	host._propose(plan)
