@tool
extends SubViewportContainer
## A separate World3D, with no gameplay scripts or edits to the user's scene.
signal picked(table:String,id:String)
signal transform_requested(table:String,id:String,patch:Dictionary)
const Gizmo=preload("res://addons/grove/stage_gizmo.gd")
var gizmo
var cutaway_enabled=false:
	set(value):
		cutaway_enabled=value
		if gizmo:
			gizmo.visible=editing_enabled or cutaway_enabled
			gizmo.refresh()
var editing_enabled=false:
	set(value):
		if editing_enabled==value:return
		editing_enabled=value
		if gizmo:
			cancel_transform()
			gizmo.visible=value or cutaway_enabled
			gizmo.refresh()
const Nav = preload("res://runtime/navigation.gd")
var preview_window=Rect2()
var limited=false
const Settings = preload("res://runtime/settings.gd")
const Terrain = preload("res://runtime/terrain.gd")
var terrain_zone:Dictionary = {}
var extent:float = 45.0
const Art = preload("res://runtime/art.gd")
var art = Art.new()
const TextureStream=preload("res://runtime/texture_stream.gd")
var textures
var plan_view=false
var vp: SubViewport
var camera: Camera3D
var land: Node3D
var ring: MeshInstance3D
var pivot = Vector3(0,1.3,0)
var yaw = 0.0
var pitch = 0.17
var radius = 10.0
var zone = ""
var handles = {}
var snapshot = ""
var drag = Vector2.ZERO
var down = false
var selected = ""
var clock = 0.0
var preview_clip = ""
var preview_world={}
var preview_audio
var cam_spawn = Vector2(0,7)
const MOVE_KEYS = [KEY_W,KEY_A,KEY_S,KEY_D,KEY_UP,KEY_DOWN,KEY_LEFT,KEY_RIGHT]
var held = {}

func _ready():
	stretch = true
	mouse_filter = Control.MOUSE_FILTER_STOP
	focus_mode = Control.FOCUS_CLICK
	vp = SubViewport.new()
	vp.size = Vector2i(640,360)
	vp.own_world_3d = true
	vp.render_target_update_mode = SubViewport.UPDATE_WHEN_VISIBLE
	vp.handle_input_locally = true
	vp.physics_object_picking = false
	add_child(vp)
	camera = Camera3D.new()
	camera.fov = 57
	camera.far = 400
	camera.near = 0.035
	vp.add_child(camera)
	camera.current = true
	ring = MeshInstance3D.new()
	var torus = TorusMesh.new()
	torus.inner_radius = 0.6
	torus.outer_radius = 0.635
	ring.mesh = torus
	var mat = StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = Color("83ffcb")
	ring.material_override = mat
	ring.visible = false
	vp.add_child(ring)
	gizmo=Gizmo.new()
	gizmo.visible=editing_enabled or cutaway_enabled
	add_child(gizmo)
	gizmo.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_pose()

func cancel_transform():
	down=false
	if gizmo:gizmo.cancel()

# Compatibility GL queues radiance setup even when an editor view is replaced
# in the same frame. Keep each temporary sky alive through the first draw.
static func _finish_sky_upload(_sky:Sky) -> void:
	await RenderingServer.frame_post_draw

func render(w:Dictionary,place:String,focus:Dictionary,minute:float=-1):
	if not vp: return
	cancel_transform()
	preview_world=w
	w=preload("res://runtime/playable.gd").world(w)
	if not w.zones.has(place): place=w.start
	var changing = place != zone or terrain_zone.get("terrain")!=w.zones[place].get("terrain")
	terrain_zone = w.zones[place]
	extent = Settings.extent(w)
	zone = place
	var s = w.zones[zone].get("style","desert")
	cam_spawn = Vector2(w.spawn[0],w.spawn[1]) if w.start == zone else Vector2(0,7)
	var list = {}
	var stream=Settings.resolve(w).streaming
	limited=w.has("partition") and stream.enabled
	var rec=w.get(focus.get("table",""),{}).get(focus.get("id",""),{})
	if limited:
		var at=cam_spawn
		if rec.get("zone")==zone:
			at=Vector2(rec.pos[0],rec.pos[1])
		var edge=float(stream.size)
		var start=((at/edge).floor()-Vector2.ONE*stream.radius)*edge
		var rect=Rect2(start,Vector2.ONE*(stream.radius*2+1)*edge)
		if preview_window!=rect: changing=true
		preview_window=rect
	else: preview_window=Rect2()
	for t in ["props","actors","enemies"]:
		for id in w[t]:
			var obj=w[t][id]
			if obj.zone!=zone:continue
			if limited:
				var margin=Nav.radius(obj) if t=="props" else 0.0
				if not preview_window.grow(margin).has_point(Vector2(obj.pos[0],obj.pos[1])):continue
			list[t+"."+id]=obj
	var dynamic = w.has("simulation") and w.simulation.get("daylight",true)
	if minute<0: minute = w.get("simulation",{}).get("start",480)
	var key = JSON.stringify([zone,s,w.theme,list,w.items,extent,dynamic,terrain_zone.get("terrain"),w.get("textures")])
	if key != snapshot:
		snapshot = key
		_release_textures()
		if w.has("textures"):textures=TextureStream.new(TextureStream.Settings.config(w))
		if land: land.free()
		handles.clear()
		land = Node3D.new()
		vp.add_child(land)
		var building_sites=[]
		for obj in list.values():
			if obj.get("kind") in ["building","level"]: building_sites.append(Art.footprint(obj))
		art.environment(land,s,w.theme,extent,terrain_zone,building_sites)
		if DisplayServer.get_name()!="headless":
			_finish_sky_upload(land.get_node("Landscape/Atmosphere").environment.sky)
		vp.scaling_3d_scale = {"ps2":0.72,"pixel":0.32}.get(w.theme.get("graphics"),1.0)
		if s == "empty" and not terrain_zone.has("terrain"): _grid()
		for tag in list:
			var obj = list[tag]
			var model:Node3D
			match tag.get_slice(".",0):
				"props": model = art.prop(obj,w.items.get(obj.get("item",""),{}),true,textures!=null)
				"actors": model = art.actor(obj)
				"enemies": model = art.drone(obj)
			var y=float(obj.elevation) if obj.has("elevation") else Terrain.height(terrain_zone,Vector2(obj.pos[0],obj.pos[1]),extent)
			model.position = Vector3(obj.pos[0],y,obj.pos[1])
			model.rotation.y = deg_to_rad(float(obj.get("yaw",0)))
			model.scale = Vector3.ONE * float(obj.get("scale",1))
			land.add_child(model)
			if textures and obj.has("finish"):
				textures.mount(tag.trim_prefix("props."),model,obj.finish)
			var local = _local_box(model)
			handles[tag] = {"node":model,"box":model.transform*local,"local":local,"shell":obj.get("kind") in ["building","level"],"actor":not tag.begins_with("props.")}
			if obj.get("level",{}).get("shape")=="room":handles[tag].room=obj.level
		if changing: home()
		if changing and limited and rec.get("zone")==zone:
			frame_near(Vector2(rec.pos[0],rec.pos[1]))
	if dynamic: art.set_time(land,minute)
	selected = focus.get("table","")+"."+focus.get("id","")
	ring.visible = handles.has(selected) and not (cutaway_enabled and handles[selected].has("room"))
	if ring.visible:
		var b = handles[selected].box
		ring.position = handles[selected].node.position + Vector3.UP*0.04
		ring.scale = Vector3.ONE*clampf(max(b.size.x,b.size.z)*1.12,0.88,9)
	if editing_enabled or cutaway_enabled:gizmo.refresh()

func _grid():
	var lines = ImmediateMesh.new()
	var mat = StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.vertex_color_use_as_albedo = true
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	lines.surface_begin(Mesh.PRIMITIVE_LINES,mat)
	for axis in [Vector3.RIGHT,Vector3.BACK]:
		for n in range(-30,31):
			var middle = Vector3(axis.z,0,axis.x)*n
			var c = Color(0.6,0.77,0.8,0.25 if n%5 else 0.65)
			if n==0: c = Color("e8a471") if axis.x else Color("8bdbc8")
			lines.surface_set_color(c)
			lines.surface_add_vertex(middle-axis*30)
			lines.surface_add_vertex(middle+axis*30)
	lines.surface_end()
	var grid = MeshInstance3D.new()
	grid.mesh = lines
	land.add_child(grid)

func _local_box(node:Node3D) -> AABB:
	var bounds = AABB()
	var inverse=node.global_transform.affine_inverse()
	var first = true
	for child in node.find_children("*","MeshInstance3D",true,false):
		# Transparent contact shadows extend beyond the pickable geometry.
		if child.mesh and not child.mesh is PlaneMesh:
			var b = (inverse*child.global_transform) * child.get_aabb()
			bounds = b if first else bounds.merge(b)
			first = false
	return bounds.grow(0.055)

func _process(delta:float):
	if not is_visible_in_tree() or not land: return
	for key in held.keys():
		if not Input.is_physical_key_pressed(key): held.erase(key)
	var move := Vector3.ZERO
	var fwd := Vector3.FORWARD if plan_view else Vector3(-sin(yaw), 0.0, -cos(yaw))
	var right := Vector3.RIGHT if plan_view else Vector3(cos(yaw), 0.0, -sin(yaw))
	if held.has(KEY_W) or held.has(KEY_UP): move += fwd
	if held.has(KEY_S) or held.has(KEY_DOWN): move -= fwd
	if held.has(KEY_D) or held.has(KEY_RIGHT): move += right
	if held.has(KEY_A) or held.has(KEY_LEFT): move -= right
	if move.length_squared() > 0.0:
		pivot += move.normalized() * maxf(radius * 0.9, 4.0) * delta
		_pose()
	if textures:textures.tick(camera.position,{})
	clock += delta
	for k in handles:
		if handles[k].actor:
			var actor=handles[k].node
			var audition = preview_audio!=null and preview_audio.playing() and k=="actors."+preview_audio.speaker
			var talking = audition or (k==selected and preview_clip=="Talk")
			if actor.has_meta("grove_rig"): actor.set_meta("grove_guard",k==selected and preview_clip=="Guard")
			art.animate(actor,clock,k==selected and preview_clip=="Walk",talking)
			if actor.has_meta("grove_rig"): art.rig.contacts(actor,handles,true)
			if audition and actor.has_meta("grove_rig"):
				var direction=preload("res://runtime/expressions.gd").resolve(preview_world,preview_audio.speaker,preview_audio.line)
				art.rig.perform(actor,direction,preview_audio.face())

func home():
	yaw = 0
	pitch = 0.085 if not handles.is_empty() else 0.32
	pivot = Vector3(cam_spawn.x,1.3,cam_spawn.y-7)
	radius = 8.4
	if preview_world.get("start")==zone and preview_world.has("spawn_elevation"):
		pivot.y+=float(preview_world.spawn_elevation)
	elif terrain_zone.has("terrain"):
		pivot.z -= 3.0
		pivot.y = Terrain.height(terrain_zone,Vector2(pivot.x,pivot.z),extent)+0.8
		pitch = 0.43
		radius = 17
	_pose()

func frame_near(at:Vector2,span:float=13):
	pivot=Vector3(at.x,Terrain.height(terrain_zone,at,extent)+0.8,at.y)
	pitch=0.72
	yaw=0.1
	radius=clampf(span,6,78)
	_pose()

func frame_selected():
	if selected not in handles:
		home()
		return
	var b = handles[selected].box
	pivot = b.get_center()
	radius = clampf(b.size.length()*1.22,1.8,52)
	pitch = 0.87 if handles[selected].get("shell",false) else 0.14
	if cutaway_enabled and handles[selected].has("room"):_frame_room(handles[selected])
	_pose()

func _frame_room(entry:Dictionary):
	# Fit the oriented corners. Perspective makes the near floor project
	# farther than the opposite wall, so center the screen extents too.
	var aspect=size.x/maxf(1,size.y)
	if aspect<=0:return
	if plan_view:
		radius=maxf(entry.box.size.x/(aspect*0.76),entry.box.size.z/0.69)
		return
	var back=Vector3(sin(yaw)*cos(pitch),sin(pitch),cos(yaw)*cos(pitch))
	var axes=Basis.looking_at(-back)
	var slope=Vector2(aspect*0.76,0.69)*tan(deg_to_rad(camera.fov*0.5))
	var low=Vector2(INF,INF)
	var high=-low
	for i in 8:
		var corner=axes.transposed()*(entry.node.transform*entry.local.get_endpoint(i)-pivot)
		var at=Vector2(corner.x,corner.y)
		low=low.min(at-slope*corner.z)
		high=high.max(at+slope*corner.z)
	var fit=(high-low)*0.5/slope
	radius=maxf(fit.x,fit.y)
	var shift=(high+low)*0.5
	pivot+=axes.x*shift.x+axes.y*shift.y

func _pose():
	if gizmo and gizmo.active:cancel_transform()
	if cutaway_enabled and gizmo:gizmo.update_walls()
	if plan_view:
		camera.projection=Camera3D.PROJECTION_ORTHOGONAL
		camera.size=radius
		camera.position=pivot+Vector3.UP*475
		camera.far=1000
		camera.look_at(pivot,Vector3.FORWARD)
		if editing_enabled and gizmo:gizmo._layout()
		return
	camera.projection=Camera3D.PROJECTION_PERSPECTIVE
	camera.position = pivot + radius*Vector3(sin(yaw)*cos(pitch),sin(pitch),cos(yaw)*cos(pitch))
	if pivot.y>=0: camera.position.y = maxf(camera.position.y,Terrain.height(terrain_zone,Vector2(camera.position.x,camera.position.z),extent)+0.17)
	if (camera.position-pivot).length() > 0.01:
		camera.look_at(pivot,Vector3.UP)
	if editing_enabled and gizmo:gizmo._layout()

func _gui_input(event):
	if not camera or not is_inside_tree(): return
	if editing_enabled and gizmo.route(event):
		accept_event()
		return
	if event is InputEventMouseButton:
		if event.pressed and event.button_index in [MOUSE_BUTTON_WHEEL_UP,MOUSE_BUTTON_WHEEL_DOWN]:
			radius = clampf(radius*(0.87 if event.button_index == MOUSE_BUTTON_WHEEL_UP else 1.15),0.6,500)
			_pose()
		elif event.button_index == MOUSE_BUTTON_LEFT:
			if event.pressed:
				down = true
				drag = Vector2.ZERO
			elif down and drag.length() < 5.0:
				_select(event.position)
				if event.double_click: frame_selected()
			if not event.pressed: down = false
			if event.double_click: frame_selected()
		accept_event()
	elif event is InputEventMouseMotion and ((down and event.button_mask & MOUSE_BUTTON_MASK_LEFT) or event.button_mask & MOUSE_BUTTON_MASK_MIDDLE):
		drag += event.relative
		if plan_view or event.shift_pressed or event.button_mask & MOUSE_BUTTON_MASK_MIDDLE:
			var speed = 1.08*radius/maxf(size.y,1)
			pivot += (-camera.global_basis.x*event.relative.x+camera.global_basis.y*event.relative.y)*speed
			if not plan_view: pivot.y = maxf(pivot.y,-128)
		else:
			yaw -= event.relative.x*0.008
			pitch = clampf(pitch+event.relative.y*0.006,-0.8,1.48)
		_pose()
		accept_event()
	elif event is InputEventKey and event.physical_keycode in MOVE_KEYS and not (event.ctrl_pressed or event.alt_pressed or event.meta_pressed):
		if event.pressed: held[event.physical_keycode] = true
		accept_event()

func _notification(what):
	if what == NOTIFICATION_FOCUS_EXIT or what == NOTIFICATION_WM_WINDOW_FOCUS_OUT: held.clear()

func _hit(pixel:Vector2)->Dictionary:
	if size.x * size.y < 1: return {}
	var coords = pixel * Vector2(vp.size) / size
	var origin = camera.project_ray_origin(coords)
	var ray = camera.project_ray_normal(coords)
	var near = INF
	var best = {}
	for k in handles:
		if not handles[k].node.visible: continue
		var entry=handles[k]
		if entry.box.intersects_ray(origin,ray)==null:continue
		var inverse=entry.node.transform.affine_inverse()
		var hit=entry.local.intersects_ray(inverse*origin,inverse.basis*ray)
		if hit==null:continue
		hit=entry.node.transform*hit
		# A roofless structure's enclosing box also contains every object in
		# the room. Leave those interior objects selectable through the roof.
		var distance=origin.distance_to(hit) + (10000 if handles[k].get("shell",false) else 0)
		if distance < near:
			near = distance
			best = {"tag":k,"point":hit}
	return best

func _select(pixel:Vector2):
	var best = _hit(pixel)
	if best: picked.emit(best.tag.get_slice(".",0),best.tag.get_slice(".",1))
	else: picked.emit("zones",zone)

func _release_textures():
	if textures:textures.close()
	textures=null

func _exit_tree():
	_release_textures()
	snapshot=""

func reset_scene():
	cancel_transform()
	_release_textures()
	if is_instance_valid(land):land.free()
	land=null
	handles.clear()
	snapshot=""
	zone=""
	selected=""
	terrain_zone={}
	if ring:ring.hide()
	if gizmo:gizmo.refresh()
