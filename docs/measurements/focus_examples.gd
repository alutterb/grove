extends SceneTree
## Independent cross-genre acceptance route. Use a disposable target under user://.
const Brief=preload("res://addons/grove/brief.gd")
const Store=preload("res://addons/grove/workspace.gd")
const Session=preload("res://addons/grove/focus_session.gd")
const Parts=preload("res://runtime/partitions.gd")
const English=preload("res://addons/grove/english.gd")
const Words=preload("res://addons/grove/focus_english.gd")
const SAMPLES=["sky_post","ridge_house","prism_garden","signal_atlas","sun_archive","relay_arena","tidewatch","crosswinds","glass_choir","salt_line","last_relay","first_light","glaze_study","night_signal"]
var scratch="user://focus-samples-%d-%d"%[OS.get_process_id(),Time.get_ticks_usec()]
var observed=[]

func _trial(key:String)->String:
	var source=Store.blank()
	if key=="last_relay":
		source=Store.parse(FileAccess.get_file_as_string("res://examples/last_relay.json"))
	else:
		var build=Brief.compile(FileAccess.get_file_as_string("res://examples/"+key+".brief.txt"),source)
		if build.has("error"):return build.error
		source=build.world
	var config=Brief.compile("Enable world partitioning. Set partition size to 8 meters. Cache 2 world pages.",source)
	if config.has("error"):return config.error
	var path=scratch+"/"+key+".json"
	var err=Store.export_world(config.world,path)
	if err:return err
	var full=Store.new(path)
	err=full.open()
	if err:return err
	var editor=Session.new()
	err=editor.open(path)
	if err:return err
	if editor.lens.stats().reads!=0:return "Unexpected early page read."
	var target=""
	for id in full.world.props:
		if full.world.props[id].kind!="portal":
			target=id
			break
	if not target:return "No editable prop in sample."
	var original=full.revision
	var text="Color it amber." if full.world.props[target].get("color","")!="#e5983d" else "Color it red."
	var expected=Store.apply(full.world,English.plan(text,full.world,{"table":"props","id":target}))
	if expected.has("error"):return expected.error
	var raw=Parts.prepare(expected.world).raw
	var words=Words.parse("Cache 2 editor pages. Preview up to 4 objects. Focus on props."+target+". "+text)
	if words.has("error"):return words.error
	var proposal=editor.commands(words.ops)
	if proposal.has("error"):return proposal.error
	if editor.pending.diff.size()!=1 or editor.pending.diff[0].field!="color":return "Unexpected scope."
	var preview=editor.preview()
	if preview.has("error"):return preview.error
	if not preview.world.props.has(target) or preview.world.props.size()>4 or editor.lens.stats().peak>2:return "Preview did not respect limits."
	var reads=editor.lens.stats().reads
	err=editor.publish()
	if err:return err
	var changed=editor.store.revision
	if FileAccess.get_file_as_string(path)!=raw or changed==original:return "Focused manifest differs from full compilation."
	var check=Store.read_world(path)
	if check.has("error"):return check.error
	if check.world!=Store.parse(Store.encode(expected.world)):return "Different design."
	err=editor.travel(true)
	if err or editor.store.revision!=original:return "Undo failed. "+err
	err=editor.travel(false)
	if err or editor.store.revision!=changed:return "Redo failed. "+err
	observed.append({"sample":key,"title":source.title,"prop":target,"reads":reads,"change":text,"initial":original,"saved":changed,"restored":true})
	return ""

func _cleanup(path:String):
	for file in DirAccess.get_files_at(path):DirAccess.remove_absolute(path.path_join(file))
	for folder in DirAccess.get_directories_at(path):_cleanup(path.path_join(folder))
	DirAccess.remove_absolute(path)

func _init():
	if DirAccess.make_dir_absolute(scratch)!=OK:
		quit(1)
		return
	for key in SAMPLES:
		var problem=_trial(key)
		if problem:
			push_error(key+" · "+problem)
			_cleanup(scratch)
			quit(1)
			return
		print("Verified focused edit, full compilation, reopen and history · ",key)
	_cleanup(scratch)
	print("FOCUS_SAMPLES ",JSON.stringify(observed))
	quit(0)

