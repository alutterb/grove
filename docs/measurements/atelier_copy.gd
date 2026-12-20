extends SceneTree
## Re-compile the actual text offered by the generated tracker.
const Store=preload("res://addons/grove/workspace.gd")
const Brief=preload("res://addons/grove/brief.gd")
const English=preload("res://addons/grove/english.gd")
func _initialize():call_deferred("_run")
func _run():
	var html=FileAccess.get_file_as_string(OS.get_cmdline_user_args()[0])
	var json=html.get_slice('id="art-payload">',1).get_slice('</script>',0)
	var data=JSON.parse_string(json)
	if not data is Dictionary:
		printerr("No embedded art browser.")
		quit(1)
		return
	var w=Brief.compile(data.brief,Store.blank())
	if not w.has("world"):
		printerr(w)
		quit(1)
		return
	var empty=Store.blank()
	var set_world=Store.apply(empty,English.plan(data.workshop,empty))
	if set_world.has("error") or set_world.world.props.size()!=8:
		printerr(set_world.get("error","Expected eight designs"))
		quit(1)
		return
	var total=0
	for item in data.entries:
		var cmd=item.command
		var first=Store.blank()
		var result=Store.apply(first,English.plan(cmd,first))
		var b=Brief.compile(cmd,first)
		if not result.has("world") or result.world!=b.get("world") or not result.world.props.has(item.id):
			printerr("Mismatch for ",cmd," ",result.get("error",""))
			quit(1)
			return
		var source=set_world.world if item.record.mesh.kind=="assembly" else w.world
		var expected=source.props[item.id].duplicate(true)
		expected.pos=[0.0,0.0]
		expected.mesh.slot=0
		expected.mesh.collection=""
		if result.world.props[item.id]!=expected:
			printerr("Different design for ",cmd,"\n",expected,"\n",result.world.props[item.id])
			quit(1)
			return
		total+=1
	print("Verified ",total," single design prompts in English and Brief and both full collections.")
	quit(int(total!=20))
