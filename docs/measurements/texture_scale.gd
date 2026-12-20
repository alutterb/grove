extends "res://tests/partition_scale_test.gd"
## Reuse the exact weather dataset. Leave the shipped world unchanged.
## godot --headless --fixed-fps 60 --script docs/measurements/texture_scale.gd
const Bake=preload("res://addons/grove/texture_bake.gd")
const POLICY="""Enable texture streaming
Set texture resolution to 64 pixels
Set the texture budget to 130 KiB
Use 4 layers per atlas
Upload 1 texture per frame
Stream textures within 14 meters
Set texture compression to Zstd
Finish props.gauge_000_00 with weathered copper
Finish props.gauge_000_01 with glazed cobalt ceramic
Finish props.gauge_000_08 with polished jade marble
Finish props.gauge_000_09 with walnut oak"""

func _run():
	var w=_english(_design(),POLICY)
	if not w:
		quit(1)
		return
	var palette=[]
	for i in [0,1,8,9]:palette.append(w.props["gauge_000_%02d"%i].finish)
	# Repeat four English-authored finishes at each station. Each station
	# has a unique seed. Share texels across its 16 repeats per pattern.
	for i in STATIONS:
		for j in GAUGES:
			var spec=palette[(j%2)+2*((j>>3)%2)].duplicate()
			spec.seed=i
			w.props["gauge_%03d_%02d"%[i,j]].finish=spec
	var tiles=Bake.inventory(w)
	_expect(tiles.size()==STATIONS*4 and tiles.values().all(func(x):return x.users.size()==16),"384 export tiles")
	sandbox=ProjectSettings.globalize_path("user://texture-tour-%d-%d"%[OS.get_process_id(),Time.get_ticks_usec()])
	_expect(DirAccess.make_dir_absolute(sandbox)==OK,"new temporary directory")
	pack_path=sandbox.path_join("tour.pck")
	var issue=Pack.build(w,pack_path)
	if _expect(not issue,issue):
		var log=[]
		var args=["--headless","--no-header","--fixed-fps","60","--path",sandbox,
			"--main-pack",pack_path,"--script",ProjectSettings.globalize_path("res://docs/measurements/texture_tour.gd")]
		var code=OS.execute(OS.get_executable_path(),args,log,true)
		var report="".join(log).strip_edges()
		print(report)
		_expect(code==0 and "TEXTURE_TOUR " in report and "ERROR:" not in report and "leaked at exit" not in report,"packed, independent travel")
	_erase_temporary(sandbox)
	print("Texture scale · %d checks, %d failures"%[checks,failures])
	quit(int(failures>0))
