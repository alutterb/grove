@tool
extends LineEdit

var button:Button
var request = {}

func setup(studio,tools,submit:Callable):
	var bar = tools.get_parent()
	studio._entry(studio._add(bar,self,true))
	bar.move_child(self,tools.get_index())
	placeholder_text = "Describe the change and press Enter"
	hide()
	button = studio._button(tools,"Revise",_press.bind(submit))
	text_submitted.connect(func(_value): _press(submit))

func sync(pending:Dictionary,busy:bool):
	var current = pending.get("model_request",{})
	if not is_same(request,current):
		request = current
		clear()
		hide()
	button.visible = not request.is_empty()
	button.disabled = busy
	editable = not busy

func _press(submit:Callable):
	if not request or not editable: return
	if not visible:
		show()
		grab_focus()
		return
	var note = text.strip_edges()
	if note:
		# A failed reply must leave the proposal under review intact.
		submit.call(request.merged({"note":note},true))
	else:
		hide()
