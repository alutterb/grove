extends Node
## Locally synthesized cues and a jointed, low-poly first-person prop.
var _armed := false
var _show := true
var _tool: Node3D
var _ranged: Node3D
var _blade: Node3D
var _spark: OmniLight3D
var _socket: Node3D
var _players: Array[AudioStreamPlayer] = []
var _audio := {}
var _i := 0
var _recoil := 0.0
var _stride := Vector3.ZERO
var _time := 0.0

func _sound(frequency: float, end: float, duration: float, noise: float, decay: float) -> AudioStreamWAV:
	var stream = AudioStreamWAV.new()
	stream.mix_rate = 22050
	stream.format = AudioStreamWAV.FORMAT_16_BITS
	var bytes = PackedByteArray()
	var count = int(stream.mix_rate * duration)
	bytes.resize(count * 2)
	var rng = RandomNumberGenerator.new()
	rng.seed = 867
	var phase := 0.0
	var grain := 0.0
	for j in count:
		var t = float(j) / count
		phase += TAU * lerpf(frequency, end, sqrt(t)) / stream.mix_rate
		grain = grain * 0.71 + 0.29 * rng.randf_range(-1, 1)
		var tone = sin(phase) * 0.55 + sin(phase * 1.499) * 0.23 + sin(phase * 2.0) * 0.1
		var sample = lerpf(tone, grain, noise) * minf(1.0, t * 76) * pow(1 - t, decay)
		bytes.encode_s16(j * 2, clampi(roundi(sample * 27500), -32768, 32767))
	stream.data = bytes
	return stream

func _audio_bank() -> void:
	for j in 4:
		var p = AudioStreamPlayer.new()
		add_child(p)
		_players.append(p)
	_audio = {
		"open": _sound(332, 430, 0.11, 0.17, 1.7),
		"pickup": _sound(543, 1000, 0.27, 0.035, 1.2),
		"confirm": _sound(584, 585, 0.145, 0.02, 2.3),
		"locked": _sound(169, 118, 0.17, 0.2, 2),
		"travel": _sound(101, 431, 0.65, 0.67, 1.4),
		"hurt": _sound(214, 22, 0.39, 0.66, 3.5),
		"strike": _sound(190, 54, 0.24, 0.78, 3.6),
		"fire": _sound(950, 30, 0.4, 0.58, 5.7),
		"step": _sound(90, 33, 0.17, 0.88, 2.8)
	}

func cue(id: String) -> void:
	if not _audio.has(id):
		return
	var p = _players[_i]
	_i = (_i + 1) % _players.size()
	p.volume_db = {"step": -16.0, "fire": -6.0, "strike": -5.0, "hurt": -5.0}.get(id, -13.0)
	p.pitch_scale = randf_range(0.86, 1.13) if id == "step" else 1.0
	p.stream = _audio[id]
	p.play()

func _block(parent: Node3D, pos: Vector3, dimensions: Vector3, tint: Color, glow := false, tube := false) -> Node3D:
	var n = MeshInstance3D.new()
	if tube:
		var cylinder = CylinderMesh.new()
		cylinder.radial_segments = 10
		cylinder.top_radius = dimensions.x
		cylinder.bottom_radius = dimensions.x
		cylinder.height = dimensions.z
		n.mesh = cylinder
		n.rotation.x = PI / 2
	else:
		var mesh = BoxMesh.new()
		mesh.size = dimensions
		n.mesh = mesh
	var material = StandardMaterial3D.new()
	material.albedo_color = tint
	material.roughness = 0.74
	if glow:
		material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	n.material_override = material
	n.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	n.position = pos
	parent.add_child(n)
	return n

func build(camera: Camera3D) -> void:
	if DisplayServer.get_name() != "headless":
		_audio_bank()
	_tool = Node3D.new()
	camera.add_child(_tool)
	_ranged=Node3D.new()
	_tool.add_child(_ranged)
	var gunmetal = Color("#425261")
	var midnight = Color("#202d36")
	var bronze = Color("#c67436")
	var sand = Color("#dcb785")
	var glow = Color("#68efcf")
	_block(_ranged, Vector3(0, 0, -0.24), Vector3(0.027, 0, 0.28), gunmetal, false, true)
	_block(_ranged, Vector3(0, 0, -0.385), Vector3(0.037, 0, 0.056), midnight, false, true)
	_block(_ranged, Vector3(0, 0, -0.365), Vector3(0.038, 0, 0.009), sand, false, true)
	for j in 6:
		var z = -0.148 - 0.033 * j
		_block(_ranged, Vector3(0, 0, z), Vector3(0.036, 0, 0.022), bronze, false, true)
		_block(_ranged, Vector3(0, 0, z - 0.014), Vector3(0.031, 0, 0.005), glow, true, true)
	_block(_ranged, Vector3(0, -0.014, -0.04), Vector3(0.1, 0.102, 0.198), gunmetal)
	_block(_ranged, Vector3(0, -0.024, 0.058), Vector3(0.109, 0.085, 0.058), midnight)
	_block(_ranged, Vector3(0, 0.032, -0.035), Vector3(0.066, 0.028, 0.17), bronze)
	for i in 4:
		_block(_ranged, Vector3(0, 0.046, 0.011 - 0.023 * i), Vector3(0.046, 0.006, 0.012), midnight)
	_block(_ranged, Vector3(0, 0.04, 0.05), Vector3(0.056, 0.028, 0.022), midnight)
	_block(_ranged, Vector3(0, 0.045, 0.062), Vector3(0.042, 0.009, 0.003), glow, true)
	_block(_ranged, Vector3(-0.051, -0.005, -0.052), Vector3(0.01, 0.031, 0.133), sand)
	_block(_ranged, Vector3(0, -0.114, 0.016), Vector3(0.069, 0.12, 0.075), midnight).rotation.x = -0.32
	_block(_ranged, Vector3(0.005, -0.105, 0.03), Vector3(0.09, 0.078, 0.095), Color("#744730"))
	_socket = Node3D.new()
	_ranged.add_child(_socket)
	_socket.position.z = -0.42
	_spark = OmniLight3D.new()
	_spark.light_color = glow
	_spark.omni_range = 2.2
	_spark.light_energy = 0
	_socket.add_child(_spark)
	_tool.visible = false

# A tapered, double-bevel short blade. Only build this mesh if selected.
func _make_blade() -> void:
	_blade=Node3D.new()
	_tool.add_child(_blade)
	var gold=Color("#e7a661")
	var dark=Color("#23323e")
	var mint=Color("#69ffe4")
	_block(_blade,Vector3(0,-0.02,0),Vector3(0.034,0.18,0.03),dark)
	for i in 6:
		_block(_blade,Vector3(0,-0.09+i*0.024,0),Vector3(0.039,0.006,0.034),gold)
	_block(_blade,Vector3(0,-0.116,0),Vector3(0.046,0.021,0.046),gold)
	_block(_blade,Vector3(0,0.051,0),Vector3(0.149,0.018,0.036),gold)
	_block(_blade,Vector3(0,0.058,0),Vector3(0.055,0.044,0.046),dark)
	_block(_blade,Vector3(0,0.059,0.024),Vector3(0.016,0.016,0.004),mint,true).rotation.z=PI/4
	var shape=SurfaceTool.new()
	shape.begin(Mesh.PRIMITIVE_TRIANGLES)
	var tip=Vector3(0,0.493,0)
	for side in [-1.0,1.0]:
		for face in [-1.0,1.0]:
			var a=Vector3(0,0.07,0.011*face)
			var b=Vector3(side*0.025,0.07,0)
			var c=Vector3(side*0.018,0.400,0)
			var d=Vector3(0,0.415,0.008*face)
			var color=Color("#e7fafc" if side==face else "#70929b")
			for p in [a,b,c,a,c,d,d,c,tip]:
				shape.set_color(color)
				shape.add_vertex(p)
	shape.generate_normals()
	var metal=StandardMaterial3D.new()
	metal.cull_mode=BaseMaterial3D.CULL_DISABLED
	metal.vertex_color_use_as_albedo=true
	metal.roughness=0.29
	metal.metallic=0.25
	var blade=MeshInstance3D.new()
	blade.mesh=shape.commit()
	blade.material_override=metal
	blade.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_blade.add_child(blade)
	_block(_blade,Vector3(0,0.226,0.011),Vector3(0.004,0.26,0.003),mint,true)

func visible_weapon(show: bool) -> void:
	_show = show
	_tool.visible=_armed and _show

func set_armed(armed: bool,blade:=false) -> void:
	if blade and not _blade: _make_blade()
	if _blade: _blade.visible=blade
	_ranged.visible=not blade
	_armed = armed
	_tool.visible = armed and _show

func sway(phase: float, pace: float) -> void:
	_stride = Vector3(sin(phase), sin(phase * 2.0), 0) * pace * 0.0016

func strike() -> void:
	_recoil = 1
	cue("fire" if _armed and _ranged.visible else "strike")

func _process(dt: float) -> void:
	_time += dt
	_recoil = maxf(0, _recoil - dt * 5.8)
	if not _ranged.visible:
		var arc=sin(PI*_recoil)
		_tool.position=Vector3(0.165-0.13*arc,-0.18,-0.39-0.08*arc)+_stride
		_tool.rotation=Vector3(-0.65-0.59*arc,-0.14,0.28+1.6*arc)
		return
	_tool.position = Vector3(0.184, -0.185 + 0.002 * sin(_time * 2.0), -0.35 + _recoil * 0.055) + _stride
	_tool.rotation = Vector3(0.14 + _recoil * 0.13, 0.17, -0.085)
	_spark.light_energy = maxf(0, _recoil - 0.55) * 4.2

func burst(pos: Vector3, region: Node3D) -> void:
	for i in 13:
		var chip = _block(region, pos, Vector3.ONE * 0.075, Color("#ffb45c") if i % 2 else Color("#354b55"), i % 2 == 1)
		var tween = chip.create_tween()
		var arc = Vector3(randf_range(-1, 1), randf_range(-0.22, 0.85), randf_range(-1, 1))
		tween.tween_property(chip, "position", pos + arc, 0.15).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		tween.tween_property(chip, "position:y", 0.02, 0.36).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
		tween.parallel().tween_property(chip, "scale", Vector3.ONE * 0.01, 0.36)
		tween.tween_callback(chip.queue_free)

