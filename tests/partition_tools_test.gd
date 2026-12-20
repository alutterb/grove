extends SceneTree
## Run stock CLI commands in fresh processes against an isolated disk world.
const Store=preload("res://addons/grove/workspace.gd")
const Brief=preload("res://addons/grove/brief.gd")
const Walkthrough=preload("res://tools/walkthrough.gd")
const Profile=preload("res://tools/profile.gd")
const OPTIONS="Enable world partitioning. Set partition size to 8 meters. Cache 8 world pages. Prefetch 3 partition rings. Set the page budget to 128 KiB."
var checks=0
var failures=0

func expect(ok:bool,label:String):
	checks+=1
	if not ok:
		push_error(label)
		failures+=1

func command(tool:String,argv:Array,expected:int=0)->Dictionary:
	var lines=[]
	var args=["--headless","--no-header","--fixed-fps","60","--path",ProjectSettings.globalize_path("res://"),"--script","tools/"+tool+".gd","--"]+argv
	var rc=OS.execute(OS.get_executable_path(),args,lines,true)
	var raw="".join(lines).strip_edges()
	expect(rc==expected and not "ERROR:" in raw,tool+" exit "+str(rc)+" "+raw.left(220))
	var reader=JSON.new()
	var parsed=reader.parse(raw)==OK and reader.data is Dictionary
	expect(parsed,tool+" expected JSON "+raw.left(220))
	return reader.data if parsed else {}

func brief(name:String)->String:
	return FileAccess.get_file_as_string("res://examples/"+name+".brief.txt")+"\n"+OPTIONS+"\n"

func stage(name:String)->Dictionary:
	var design=Brief.compile(brief(name),Store.blank())
	expect(not design.has("error"),str(design.get("error","")))
	if design.has("error"): return {}
	var info=Walkthrough.stage_design(design.world)
	expect(not info.has("error"),str(info.get("error","")))
	if info.has("error"): return {}
	info.path=ProjectSettings.globalize_path(info.path)
	expect(DirAccess.dir_exists_absolute(info.path+".parts"),"Published adjacent immutable pages.")
	return info

func snapshot(path:String)->Dictionary:
	var result={"root":FileAccess.get_sha256(path)}
	for name in DirAccess.get_files_at(path+".parts"):
		result[name]=FileAccess.get_sha256((path+".parts").path_join(name))
	return result

func _trial():
	var sample=stage("signal_atlas")
	if not sample: return
	var path=sample.path
	var before=snapshot(path)
	var audit=command("audit",["--input",path,"--text","Audit goal Finish"])
	expect(audit.get("targets",{}).get("goal.finish",{}).get("replayed",false),"Cross-zone route replayed by the audit.")
	var report=path+".walk.json"
	var walk=command("walkthrough",[path,"Complete Finish","--report",report])
	expect(walk.get("passed",false) and walk.get("partition",{}).get("reads",0)>0,"Physical route streamed prop records.")
	var replay=command("walkthrough",["--replay",report,path])
	expect(replay.get("matched",false) and replay.get("passed",false),"Reopen the same manifest for physical replay.")
	var route="For 1 lap repeat talk to Pia, choose 1, use main_to_summit, use Beacon, use summit_to_main. Reload every 2 actions."
	var journey=command("endurance",[path,route,path+".laps.jsonl"])
	expect(journey.get("passed",false) and journey.reloads==2 and journey.regions.size()==2 and journey.partition.enabled,"Repeated route saved, then resumed across areas.")
	var fuzz=command("fuzz",["--input",path,"--text","Fuzz 2 sessions of 4 steps with seed 3","--report",path+".fuzz.json"])
	expect(fuzz.get("replayed")==2,"Two seeded sessions.")
	var again=command("fuzz",["--replay",path+".fuzz.json"])
	expect(again.get("replayed")==2,"Fuzz report is self contained.")
	expect(before==snapshot(path),"Commands preserved the input manifest and all original page bytes.")
	var pages=JSON.parse_string(FileAccess.get_file_as_string(path)).payloads
	var corrupt=path+".parts/"+pages.back().sha+".json"
	var f=FileAccess.open(corrupt,FileAccess.WRITE)
	f.store_string("{}")
	f.close()
	var broken=command("audit",["--input",path],1)
	expect(broken.has("error"),"A missing or corrupt remote page is an error even in an audit.")
	expect(Walkthrough.release_design(sample.folder),"Remove the entire private test run.")
	var arena=stage("relay_arena")
	if not arena: return
	var result=command("balance",[arena.path,"arc","1"])
	expect(result.get("runs",[]).size()==2,"Balance tool accepted a paged design.")
	expect(Walkthrough.release_design(arena.folder),"Remove the arena scratch directory.")

func _trace():
	var t=JSON.parse_string(FileAccess.get_file_as_string("res://docs/measurements/05D-pages.json"))
	if not t is Dictionary:
		expect(false,"Missing page capture.")
		return
	expect(t.route.profiler_sha256==FileAccess.get_sha256("res://tools/profile.gd"),"Capture matches this profiler.")
	var body=brief("tidewatch")
	expect(body.sha256_text()==t.route.source_sha256,"Capture uses the documented English brief.")
	var source=Brief.compile(body,Store.blank())
	expect(source.has("world") and Store.encode(source.world).sha256_text()==t.route.world_sha256,"Design matches the recorded world.")
	var config=Profile.request(t.request)
	expect(config.get("frames")==100 and t.trace.size()==config.frames,"Request covers 100 displayed frames.")
	var computed=Profile.summary(t.trace,t.baseline)
	var verdict=Profile.evaluate(computed,config.gates)
	expect(verdict.passed and computed.consecutive_draws,"Recomputed profile gates.")
	expect(computed.page_reads>0 and computed.page_evictions>0 and computed.page_prefetch_hits>0 and computed.page_worker_jobs>0,"Measured actual disk demand, eviction and read ahead.")
	expect(computed.resident_pages.max==8 and computed.pinned_props.max>0 and computed.page_prefetch_errors==0,"Page cap and active records.")
	var valid=true
	var last=t.baseline
	for frame in t.trace:
		for key in Profile.PAGE_TOTALS: valid=valid and frame[key]>=last[key]
		valid=valid and frame.page_peak<=8 and frame.resident_pages<=8 and frame.resident_pages<=frame.page_count
		valid=valid and frame.page_cache_bytes>0 and frame.page_cache_bytes<=frame.resident_pages*128*1024
		valid=valid and frame.pinned_props<=frame.mounted and frame.visible_draws>0 and frame.primitives>0
		last=frame
	expect(valid,"Every recorded frame has visible geometry and bounded page counters.")
	expect(Profile.evaluate({},config.gates).passed==false,"Unavailable counters cannot satisfy a gate.")
	print("Recorded GL route · %d reads, %d prefetch hits, %d evictions · %d resident pages max · %d pinned props max"%[computed.page_reads,computed.page_prefetch_hits,computed.page_evictions,computed.resident_pages.max,computed.pinned_props.max])

func _init():
	_trace()
	_trial()
	print("Partition tools · %d checks, %d failures"%[checks,failures])
	quit(int(failures>0))
