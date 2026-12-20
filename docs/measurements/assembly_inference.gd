extends SceneTree
## Optional local inference on a scratch world. Requires an explicitly named
## model. Records the exact proposed solids and checks their compiled geometry.
const Store=preload("res://addons/grove/workspace.gd")
const English=preload("res://addons/grove/english.gd")
const Model=preload("res://addons/grove/model.gd")
const Atelier=preload("res://runtime/atelier.gd")
const REQUESTS=[
	"Assemble a snow figure with two stacked white snowballs, a large base and a smaller head. Use the light channel.",
	"Design a low bench from named parts. Use a wide wooden seat on two shorter box supports at opposite ends."
]
func _initialize():call_deferred("_run")
func _run():
	var models=OS.get_cmdline_user_args()
	if not models:
		printerr("Pass one or more loaded model names.")
		quit(1)
		return
	var original=Store.blank()
	var world=Store.apply(original,English.plan("Add a box named Canvas at (3, 1).",original)).world
	var m=Model.new()
	root.add_child(m)
	var results=[]
	for name in models:
		for phrase in REQUESTS:
			var entry={"prompt":phrase,"model":name}
			var plan=await m.request(phrase,world,{"table":"props","id":"canvas"},"auto",name)
			var change=plan if plan.has("error") else Store.apply(world,plan)
			if change.has("world"):
				var spec=change.world.props.canvas.mesh
				entry["design"]=spec.design
				entry["triangles"]=Atelier.mesh(spec).get_faces().size()/3
			else:entry["error"]=change.error
			print("TRIAL ",JSON.stringify(entry))
			results.append(entry)
	print("ASSEMBLY_INFERENCE ",JSON.stringify({"trials":results}))
	await process_frame
	m.free()
	quit()
