@tool
extends RefCounted
## Rehearse an uncommitted design in a second Godot process. Never share
## editor input, the active project file, saves or the running scene tree.
const Store=preload("res://addons/grove/workspace.gd")
const Explorer=preload("res://addons/grove/explorer.gd")
const WALK="res://tools/plan_walk.gd"
const WALL_MS=90000
var _route:Array=[]
const LevelWalk=preload("res://addons/grove/level_walk.gd")
const PREFIX="user://grove-play-"

var _mutex=Mutex.new()
var _cancelled=false
var _result:Dictionary
var _token:String
var _draft:Dictionary
var _objective:String
var _seconds:int
var _hash=""

static func _failure(reason:String,objective:String="",digest:String="")->Dictionary:
	return {"passed":false,"reason":reason,"objective":objective,"world_hash":digest,
		"events":[],"actions":[],"ticks":0,"legs":0,"meters":0.0,"input_changes":0}

static func _target(w:Dictionary,key:String)->String:
	if key.length()>97: return ""
	var parts=key.split(".")
	if parts.size()==1 and w.get("goals",{}) is Dictionary and w.get("goals",{}).has(key):
		return "goal."+key
	if parts.size()!=2: return ""
	if parts[0]=="goal" and w.get("goals",{}) is Dictionary and w.get("goals",{}).has(parts[1]): return key
	if w.get("quests") is Dictionary and w.quests.get(parts[0]) is Dictionary:
		var stages=w.quests[parts[0]].get("stages")
		if stages is Dictionary and stages.has(parts[1]): return key
	return ""

static func run(host:Node,world:Dictionary,goal_id:String,seconds:int=90,cancel:Callable=Callable(),route:Array=[])->Dictionary:
	if not is_instance_valid(host) or not host.is_inside_tree(): return _failure("Open a Grove editor to test the draft.")
	if seconds<1 or seconds>120: return _failure("Choose 1 to 120 seconds of game time.")
	var key="walk" if route else _target(world,goal_id)
	if not key: return _failure("Choose an existing goal or quest stage.")
	if not FileAccess.file_exists(WALK): return _failure("The desktop Grove project is required.",key)
	if cancel.is_valid() and cancel.call(): return _failure("Playtest cancelled.",key)
	var job=new()
	job._draft=world.duplicate(true)
	job._objective=key
	job._route=route.duplicate(true)
	job._seconds=seconds
	job._token=Crypto.new().generate_random_bytes(16).hex_encode()
	if job._token.length()!=32: return _failure("Could not reserve a private run.",key)
	var tree=host.get_tree()
	var task=WorkerThreadPool.add_task(job._work,false,"Grove draft playtest")
	if task<0: return _failure("Could not schedule the playtest.",key)
	while not WorkerThreadPool.is_task_completed(task):
		await tree.process_frame
		if not is_instance_valid(host) or not host.is_inside_tree() or (cancel.is_valid() and cancel.call()):
			job._mutex.lock()
			job._cancelled=true
			job._mutex.unlock()
	WorkerThreadPool.wait_for_task_completion(task)
	if job._cancelled: return _failure("Playtest cancelled.",key,job._hash)
	if world!=job._draft: return _failure("The draft changed while testing. Run it again.",key,job._hash)
	if job._result.is_empty(): return _failure("The playtest did not finish.",key,job._hash)
	return job._result

func _stopped()->bool:
	_mutex.lock()
	var value=_cancelled
	_mutex.unlock()
	return value

func _work():
	var folder=PREFIX+_token
	if DirAccess.make_dir_absolute(folder)!=OK:
		_result=_failure("Could not create a private playtest folder.",_objective)
		return
	_result=_launch(folder)
	for i in 20:
		if _clean(folder): return
		OS.delay_msec(25)
	_result=_failure("The private playtest folder could not be cleared.",_objective,_hash)

func _clean(folder:String)->bool:
	# Only our fresh directory and the known export subdirectories are owned.
	if folder!=PREFIX+_token or not _token or DirAccess.open("user://").is_link(folder.get_file()): return false
	var root=DirAccess.open(folder)
	if not root: return false
	root.include_hidden=true
	for child in root.get_directories():
		if child not in ["world.json.parts","world.json.grove-write"] or root.is_link(child): return false
		var sub=DirAccess.open(folder.path_join(child))
		if not sub: return false
		sub.include_hidden=true
		for file in sub.get_files(): sub.remove(file)
		sub=null
		if root.remove(child)!=OK: return false
	for file in root.get_files(): root.remove(file)
	root=null
	return DirAccess.remove_absolute(folder)==OK

func _launch(folder:String)->Dictionary:
	var started=Time.get_ticks_msec()
	_hash=Store.encode(_draft).sha256_text()
	if _stopped(): return _failure("Playtest cancelled.",_objective,_hash)
	# The private snapshot must retain integer/float identity, including in
	# multilingual strings, typed collections and full partitioned projects.
	var request=FileAccess.open(folder+"/request.bin",FileAccess.WRITE)
	if request==null: return _failure("Cannot stage the draft.",_objective,_hash)
	var ok=request.store_var({"route":_route,"world":_draft,"seconds":_seconds,"objective":_objective},false)
	request.close()
	if not ok: return _failure("Cannot write the draft.",_objective,_hash)
	var args=PackedStringArray(["--headless","--quiet","--no-header","--fixed-fps","60","--log-file",
		ProjectSettings.globalize_path(folder+"/player.log"),"--path",ProjectSettings.globalize_path("res://"),"--script",WALK,"--",_token])
	var pid=OS.create_process(OS.get_executable_path(),args)
	if pid<=0: return _failure("Godot could not start the desktop playtest.",_objective,_hash)
	while OS.is_process_running(pid):
		var stopped=_stopped()
		if stopped or Time.get_ticks_msec()-started>=WALL_MS:
			# Godot reaps the process with kill. Polling a reaped child is
			# an error on Unix. Retry folder removal below for open handles.
			OS.kill(pid)
			return _failure("Playtest cancelled." if stopped else "Playtest exceeded 90 seconds of wall time.",_objective,_hash)
		OS.delay_msec(15)
	var exit_code=OS.get_process_exit_code(pid)
	var log=FileAccess.open(folder+"/player.log",FileAccess.READ)
	if log:
		if log.get_length()>1048576: return _failure("The playtest produced too many diagnostics.",_objective,_hash)
		var messages=log.get_as_text()
		log.close()
		if "ERROR:" in messages or "leaked at exit" in messages:
			return _failure("Godot reported an error during this playtest. Check the draft and try again.",_objective,_hash)
	var f=FileAccess.open(folder+"/report.bin",FileAccess.READ)
	if not f or f.get_length()>4*1024*1024: return _failure("Godot exited without a usable playtest report.",_objective,_hash)
	var report=f.get_var(false)
	f.close()
	return _inspect(report,exit_code)

func _inspect(report:Variant,exit_code:int)->Dictionary:
	var invalid=_failure("Playtest evidence does not match this draft and objective.",_objective,_hash)
	if not report is Dictionary or report.get("nonce")!=_token: return invalid
	if report.get("error") is String: return _failure(report.error.left(320),_objective,_hash)
	if report.get("format")!=1 or report.get("engine")!=Engine.get_version_info().string: return invalid
	if report.get("world_hash")!=_hash or report.get("objective")!=_objective: return invalid
	if _route:
		if report.get("instruction")!="walk" or report.get("actions")!=_route:return invalid
	elif report.get("instruction")!="Complete %s within %d seconds"%[_objective,_seconds]: return invalid
	if not report.get("passed") is bool or not report.get("reason") is String: return invalid
	if exit_code!=(0 if report.passed else 1) or report.passed!=(report.reason==""): return invalid
	for k in ["ticks","legs","shape_queries","turn_ticks"]:
		if not report.get(k) is int or report[k]<0: return invalid
	if report.ticks>_seconds*60 or not report.get("meters") is float or report.meters<0 or not is_finite(report.meters): return invalid
	for k in ["inputs","events","actions"]:
		if not report.get(k) is Array: return invalid
	if report.events.size()>80 or report.events.size()>report.actions.size(): return invalid
	if report.get("signature")!=JSON.stringify([report.passed,report.reason,report.events,report.inputs]).sha256_text(): return invalid
	var last_tick=0
	for i in report.events.size():
		var event=report.events[i]
		if not event is Dictionary or not event.get("action") is Dictionary or event.action!=report.actions[i]: return invalid
		for side in ["start","end"]:
			var pose=event.get(side)
			if not pose is Dictionary or not _draft.zones.has(pose.get("zone")): return invalid
			if not pose.get("tick") is int or pose.tick<last_tick or pose.tick>report.ticks: return invalid
			last_tick=pose.tick
	last_tick=0
	var held={}
	for entry in report.inputs:
		if not entry is Array or entry.size()!=3 or not entry[0] is int or not entry[1] is int or entry[2] not in [0,1]: return invalid
		if entry[0]<last_tick or entry[0]>report.ticks or held.has(entry[1])==bool(entry[2]): return invalid
		last_tick=entry[0]
		if entry[2]: held[entry[1]]=true
		else: held.erase(entry[1])
	if held: return invalid
	if report.passed:
		if report.events.size()!=report.actions.size() or report.ticks==0: return invalid
		if _route:
			if report.legs!=_route.size():return invalid
			for i in _route.size():
				var finish=report.events[i].end
				if finish.zone!=_draft.start or not LevelWalk.reached(_route[i],finish):return invalid
			report.input_changes=report.inputs.size()
			report.erase("nonce")
			report.erase("inputs")
			return report
		if report.actions and not report.inputs: return invalid
		# Replay only validated declarative actions. Never inject data received
		# from the worker as input into the editor.
		var replay=Explorer.replay(_draft,report.actions)
		if replay.get("error"): return invalid
		var parts=_objective.split(".")
		if parts[0]=="goal":
			if replay.data.get("goals",{}).get(parts[1],0)!=_draft.goals[parts[1]].steps.size(): return invalid
		elif replay.data.quests.get(parts[0])!=parts[1]: return invalid
	report.input_changes=report.inputs.size()
	report.erase("nonce")
	report.erase("inputs")
	return report
