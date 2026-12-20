extends SceneTree
## Repartition the same authored fixtures without changing their mechanics.
## tools/partition_compatibility.py runs this script in a disposable project.
const Brief=preload("res://addons/grove/brief.gd")
const Store=preload("res://addons/grove/workspace.gd")
const Pack=preload("res://addons/grove/pack.gd")
const Migration=preload("res://runtime/migration.gd")
const SAMPLES=["sky_post","ridge_house","prism_garden","signal_atlas","sun_archive","relay_arena","tidewatch","crosswinds","glass_choir","salt_line","last_relay","first_light","glaze_study","night_signal"]
const REQUEST="Enable world partitioning. Set partition size to 8 meters. Set the page budget to 64 KiB. Prefetch 1 partition ring. Show partition stats."

# Round-trip both sides through the same numeric and key types as a JSON load.
# This preserves all data, including fields outside the gameplay fingerprint.
func _document(design:Dictionary)->String:
	var parsed=JSON.parse_string(JSON.stringify(design,"",true,true))
	return JSON.stringify(parsed,"",true,true) if parsed is Dictionary else ""

func _measure(key:String)->String:
	var original:Dictionary
	if key=="last_relay":
		original=Store.parse(FileAccess.get_file_as_string("res://examples/last_relay.json"))
	else:
		var brief=Brief.compile(FileAccess.get_file_as_string("res://examples/"+key+".brief.txt"),Store.blank())
		if brief.has("error"): return brief.error
		original=brief.world
	var before=Migration.fingerprint(original)
	# The packaged Sky Post interaction test checks its authored eight-page limit.
	var cap=8 if key=="sky_post" else 2
	var proposal=Brief.compile(REQUEST+" Cache %d world pages."%cap,original.duplicate(true))
	if proposal.has("error"):return proposal.error
	var candidate=proposal.world
	var cfg=candidate.get("partition",{})
	if cfg!={"size":8,"cache":cap,"page_kib":64,"prefetch":1,"monitor":true}:return "Settings changed unexpectedly."
	var path="user://"+key+".json"
	var err=Store.export_world(candidate,path)
	if err:return err
	var opened=Store.read_world(path)
	if opened.has("error"):return opened.error
	var saved=opened.world
	if _document(saved)!=_document(candidate) or Migration.fingerprint(saved)!=before:
		return "Reopened world or save identity changed."
	var flat=Brief.compile("Disable world partitioning.",saved.duplicate(true))
	if flat.has("error"):return flat.error
	original.erase("partition")
	var baseline=_document(original)
	if baseline=="" or _document(flat.world)!=baseline:return "Round trip changed the design."
	var location="user://"+key+"-flat.json"
	err=Store.export_world(flat.world,location)
	if err:return err
	if _document(Store.read_world(location).get("world",{}))!=baseline:return "Reopened flat design changed."
	err=Pack.build(saved,"res://"+key+".pck")
	if err:return err
	print("ROUNDTRIP ",JSON.stringify({"name":key,"title":saved.title,"props":saved.props.size(),"zones":saved.zones.size(),"capacity":cap,"fingerprint":before}))
	return ""

func _init():
	if OS.get_cmdline_user_args()!=PackedStringArray(["--isolated-copy"]) or not FileAccess.file_exists("res://.compatibility-scratch"):
		printerr("Run tools/partition_compatibility.py for a disposable project.")
		quit(1)
		return
	for key in SAMPLES:
		var issue=_measure(key)
		if issue:
			printerr(key+" · "+issue)
			quit(1)
			return
	quit(0)
