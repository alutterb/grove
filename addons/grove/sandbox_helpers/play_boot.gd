extends SceneTree
## Runs inside the closed bwrap Play box.
## 1) Captures Master bus audio (under --audio-driver Dummy) and streams raw
##    stereo float32 PCM over a private Unix domain socket so no host sound
##    daemon socket ever enters the box.
## 2) Logs runtime-created items (by grove_id/name + creator script) into the
##    private save folder so Grove knows items created while the game runs.

const AUDIO_SOCK := "/run/grove/audio.sock"
const RUNTIME_LOG_NAME := ".grove_runtime_items.jsonl"
const MAX_LEVEL_VISITS := 64
const MAX_RUNTIME_ENTRIES := 512

var _cap: AudioEffectCapture
var _sock: StreamPeerUDS
var _connected := false
var _started := false
var _quitting := false
var _seen_runtime := {}
var _seen_levels := {}
var _last_scene_path := ""
var _log_file: FileAccess
var _max_frames := 0
var _frame_count := 0

func _init() -> void:
	var args := OS.get_cmdline_user_args()
	var i := 0
	while i < args.size():
		match args[i]:
			"--max-frames":
				if i + 1 < args.size(): _max_frames = int(args[i + 1]); i += 1
		i += 1
	_ensure_capture()
	_connect_audio()
	var home_dir := OS.get_environment("HOME")
	var rt_path := home_dir.path_join(RUNTIME_LOG_NAME) if not home_dir.is_empty() else ("user://" + RUNTIME_LOG_NAME)
	_log_file = FileAccess.open(rt_path, FileAccess.WRITE)
	node_added.connect(_on_node_added)

func _ensure_capture() -> void:
	if _cap != null:
		var count := AudioServer.get_bus_effect_count(0)
		for idx in count:
			if AudioServer.get_bus_effect(0, idx) == _cap:
				return
	_cap = AudioEffectCapture.new()
	_cap.buffer_length = 0.25
	AudioServer.add_bus_effect(0, _cap, AudioServer.get_bus_effect_count(0))

func _connect_audio() -> void:
	if not FileAccess.file_exists(AUDIO_SOCK) and not DirAccess.dir_exists_absolute(AUDIO_SOCK.get_base_dir()):
		return
	var peer := StreamPeerUDS.new()
	if peer.connect_to_host(AUDIO_SOCK) == OK:
		_sock = peer

func _creator_from_stack() -> String:
	var st := get_stack()
	for frame in st:
		var src := str(frame.get("source", ""))
		if src.is_empty() or src.ends_with("play_boot.gd"):
			continue
		return "%s:%d" % [src, int(frame.get("line", 0))]
	return ""

func _record_level_visit(source: String, sc_path: String, nm: String, scr_path: String) -> void:
	if _log_file == null or _seen_levels.size() >= MAX_LEVEL_VISITS:
		return
	var key := "%s|%s|%s|%s" % [source, sc_path, nm, scr_path]
	if _seen_levels.has(key):
		return
	_seen_levels[key] = true
	_log_file.store_line(JSON.stringify({
		"event": "level_visit",
		"source": source,
		"scene": sc_path,
		"name": nm,
		"node_name": nm,
		"script": scr_path,
		"frame": _frame_count
	}))
	_log_file.flush()

func _has_skeleton(node: Node) -> bool:
	for ch in node.get_children():
		if ch is Skeleton3D:
			return true
	return false

func _on_node_added(node: Node) -> void:
	if not _started or _log_file == null:
		return
	if node == root or node == current_scene:
		return
	var cur_sc := str(current_scene.scene_file_path) if current_scene else ""
	if node.get_parent() == current_scene and (node is Node3D or node is Node2D):
		var n_scr: Script = node.get_script()
		var n_scr_p := str(n_scr.resource_path) if n_scr != null else ""
		var nm_l := str(node.name)
		if not nm_l.begins_with("@") and not (node is Camera3D or node is Light3D or node is WorldEnvironment or node is AudioStreamPlayer3D):
			if not n_scr_p.is_empty() and not _has_skeleton(node):
				_record_level_visit("node", cur_sc, nm_l, n_scr_p)
	var gid := str(node.get_meta("grove_id", ""))
	if gid.is_empty(): gid = str(node.get_meta("character_id", ""))
	if gid.is_empty(): gid = str(node.get_meta("item_id", ""))
	var scene_src := str(node.scene_file_path)
	var is_3d := node is Node3D
	if gid.is_empty() and not (is_3d and (not scene_src.is_empty() or node is CharacterBody3D or node is RigidBody3D or node is StaticBody3D or node is Area3D)):
		return
	var creator := _creator_from_stack()
	var item_key := gid if not gid.is_empty() else (scene_src if not scene_src.is_empty() else str(node.name))
	var sig := "%s|%s|%s" % [item_key, node.get_class(), creator]
	if not _seen_runtime.has(sig) and _seen_runtime.size() >= MAX_RUNTIME_ENTRIES:
		return
	_seen_runtime[sig] = int(_seen_runtime.get(sig, 0)) + 1
	var entry := {
		"grove_id": gid,
		"name": str(node.name),
		"type": node.get_class(),
		"scene": scene_src,
		"creator": creator,
		"place": cur_sc,
		"count": _seen_runtime[sig]
	}
	if node is Node3D:
		var p: Vector3 = node.position
		entry.pos = [snappedf(p.x, 0.001), snappedf(p.y, 0.001), snappedf(p.z, 0.001)]
	_log_file.store_line(JSON.stringify(entry))
	_log_file.flush()

func _pump_audio() -> void:
	if _sock == null:
		return
	_sock.poll()
	var st := _sock.get_status()
	if st == StreamPeerSocket.STATUS_ERROR or st == StreamPeerSocket.STATUS_NONE:
		_sock = null
		_connected = false
		return
	if st != StreamPeerSocket.STATUS_CONNECTED:
		return
	if not _connected:
		_connected = true
		var hdr := PackedByteArray()
		hdr.resize(8)
		hdr.encode_u32(0, 0x47525641) # "GRVA"
		hdr.encode_u32(4, int(AudioServer.get_mix_rate()))
		_sock.put_data(hdr)
	_ensure_capture()
	var n := _cap.get_frames_available()
	if n <= 0:
		return
	var chunk := _cap.get_buffer(n)
	if chunk.is_empty():
		return
	var raw := chunk.to_byte_array()
	var err := _sock.put_data(raw)
	if err != OK:
		_sock = null
		_connected = false

func _process(_dt: float) -> bool:
	if _quitting:
		return false
	if not _started:
		_started = true
		var main_scene := str(ProjectSettings.get_setting("application/run/main_scene", ""))
		if main_scene.is_empty():
			printerr("GROVE_PLAY_ERROR: project.godot has no application/run/main_scene.")
			quit(2)
			return true
		var err := change_scene_to_file(main_scene)
		if err != OK:
			printerr("GROVE_PLAY_ERROR: failed to load main scene %s (err %d)." % [main_scene, err])
			quit(3)
			return true
	_frame_count += 1
	if current_scene != null:
		var cur_p := str(current_scene.scene_file_path)
		if not cur_p.is_empty() and cur_p != _last_scene_path:
			_last_scene_path = cur_p
			var c_scr: Script = current_scene.get_script()
			_record_level_visit("scene", cur_p, str(current_scene.name), str(c_scr.resource_path) if c_scr != null else "")
	_pump_audio()
	if _max_frames > 0 and _frame_count >= _max_frames:
		var perf := {
			"fps": snappedf(Engine.get_frames_per_second(), 0.1),
			"triangles": int(Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME)),
			"draw_calls": int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME))
		}
		print("GROVE_PLAY_PERF ", JSON.stringify(perf))
		if _log_file: _log_file.close()
		_quitting = true
		if not ("--quit-after" in OS.get_cmdline_args()):
			quit(0)
		return false
	return false
