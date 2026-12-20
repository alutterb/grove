extends SceneTree
## Exercise a freshly installed copy in a private user profile.
const Workspace=preload("res://addons/grove/workspace.gd")
const English=preload("res://addons/grove/english.gd")
const Standalone=preload("res://addons/grove/standalone.gd")

func _init():test.call_deferred()

func test():
	var args=OS.get_cmdline_user_args()
	if args.size()!=1 or not args[0].is_absolute_path():
		quit(2)
		return
	var workspace=Workspace.new()
	if workspace.open() or workspace.world.title!="Untitled":
		printerr("Expected a fresh project.")
		quit(1)
		return
	var scene=load("res://studio.tscn").instantiate()
	root.add_child(scene)
	for i in 5:await process_frame
	var request='Call the game "Light Trial".\nAdd a gold lantern named Fanlight at (0, 0).'
	var plan=English.plan(request,workspace.world,{})
	var changed=Workspace.apply(workspace.world,plan)
	if changed.has("error") or changed.world.props.size()!=1:
		printerr("Authoring failed ",changed.get("error",""))
		quit(1)
		return
	var status=Standalone.build(changed.world,args[0])
	if status.has("error"):
		printerr("Standalone export failed ",status.error)
		quit(1)
		return
	print("INSTALLED_EDITOR ",JSON.stringify(status))
	scene.free()
	quit()
