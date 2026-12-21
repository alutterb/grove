@tool
extends RefCounted
## Wall runs are the single source of truth for rendering, physics, visibility
## and navigation. Exposed dimensions measure between wall centerlines.
const Terrain = preload("res://runtime/terrain.gd")
const STYLES = ["studio","lodge","gallery","workshop"]
const DEFAULTS = {"width":10, "depth":8, "height":4, "style":"studio", "doors":["front"], "door_width":2.4, "windows":true, "partition":"none", "roof":true, "occlusion":true}
const SIDES = ["front","right","back","left"]
const TINTS = ["trim_color","roof_color","floor_color"]
const THICK = 0.24
const PASSAGE = 2.65
const SILL = 1.05
const HEAD = 2.5
const VESTIBULE = 1.25

static func radius(p:Dictionary)->float:
	var spec = p.get("building",{})
	return Vector2(spec.get("width",10),spec.get("depth",8)).length()*0.5 + 0.75

static func _runs(c:Dictionary)->Array:
	var result = []
	for side in SIDES+["partition"]:
		var inner = side=="partition"
		if inner and c.partition=="none": continue
		var side_wall = side in ["left","right"] or (inner and c.partition=="along")
		var length:float = c.depth-THICK if side_wall else (c.width-THICK if inner else c.width+THICK)
		var yaw = (90 if side_wall else 0) if inner else SIDES.find(side)*90
		var offset:float = 0 if inner else (c.width if side_wall else c.depth)*0.5
		var gap:float = c.door_width if inner or side in c.doors else 0
		var strips = [[0.0,length]]
		if gap:
			var x = (length+gap)*0.25
			strips = [[-x,(length-gap)*0.5],[x,(length-gap)*0.5]]
			# Don't terminate a partition in the middle of an entrance.
			if inner:
				var ends = ["front","back"] if side_wall else ["left","right"]
				for i in 2:
					if ends[i] in c.doors:
						strips[i][0] += (0.5 if i==0 else -0.5)*VESTIBULE
						strips[i][1] -= VESTIBULE
		result.append({"side":side,"yaw":yaw,"offset":offset,"length":length,"gap":gap,"strips":strips})
	return result

## A window is a continuous obstacle at foot level. Above eye level a
## doorway has a lintel, which a human-size walker can safely pass under.
static func walls(p:Dictionary)->Array:
	var c = DEFAULTS.duplicate()
	c.merge(p.building,true)
	var out = []
	for run in _runs(c):
		var yaw:float = p.get("yaw",0)+run.yaw
		for segment in run.strips:
			var center = Vector2(p.pos[0],p.pos[1])+Vector2(segment[0],run.offset).rotated(-deg_to_rad(yaw))
			out.append({"pos":[center.x,center.y],"size":[segment[1],THICK],"yaw":yaw})
	return out

static func model(p:Dictionary,preview:bool=false)->Node3D:
	var cfg = DEFAULTS.duplicate()
	cfg.merge(p.building,true)
	return Shell.new().assemble(_runs(cfg),cfg,p.get("color",""),preview)

## Each building has one static body, an optional combined wall occluder,
## and three vertex-colored draw batches independent of its dimensions.
class Shell:
	const UP = Vector3.UP
	const RIGHT = Vector3.RIGHT
	const FRONT = Vector3.BACK
	const PALETTES = {
		"studio":["e3d2ad","295363","73d1c6","1b3848","9e7657"],
		"lodge":["c6824f","583538","ffc67d","264d53","835442"],
		"gallery":["f1ddbc","a06445","58b9b6","885037","b69a78"],
		"workshop":["718993","273946","ffac48","334453","716d6b"]
	}
	var root = Node3D.new()
	var body = StaticBody3D.new()
	var outer:Color
	var wood:Color
	var accent:Color
	var top:Color
	var paving:Color
	var c:Dictionary
	var batches = {}
	var occluder_points = PackedVector3Array()
	var occluder_indices = PackedInt32Array()
	var use_occluder = false
	var wall_basis = Basis.IDENTITY
	var offset = 0.0

	func _quad(a:Vector3,b:Vector3,d:Vector3,e:Vector3,tint:Color,group:String):
		if not batches.has(group):
			var tool = SurfaceTool.new()
			tool.begin(Mesh.PRIMITIVE_TRIANGLES)
			batches[group] = tool
		var builder:SurfaceTool = batches[group]
		builder.set_normal((d-a).cross(b-a).normalized())
		builder.set_color(tint)
		var w = a.distance_to(e)
		var h = a.distance_to(b)
		builder.set_uv(Vector2(0,h))
		builder.add_vertex(a)
		builder.set_uv(Vector2.ZERO)
		builder.add_vertex(b)
		builder.set_uv(Vector2(w,0))
		builder.add_vertex(d)
		if a!=e:
			builder.set_uv(Vector2(0,h))
			builder.add_vertex(a)
			builder.set_uv(Vector2(w,0))
			builder.add_vertex(d)
			builder.set_uv(Vector2(w,h))
			builder.add_vertex(e)

	func _block(center:Vector3, size:Vector3, color:Color, group:String="Trim", axes:Basis=Basis.IDENTITY):
		var x = axes.x*(size.x*0.5)
		var y = axes.y*(size.y*0.5)
		var z = axes.z*(size.z*0.5)
		_quad(center-x-y+z,center-x+y+z,center+x+y+z,center+x-y+z,color,group)
		_quad(center+x-y-z,center+x+y-z,center-x+y-z,center-x-y-z,color,group)
		_quad(center+x-y+z,center+x+y+z,center+x+y-z,center+x-y-z,color,group)
		_quad(center-x-y-z,center-x+y-z,center-x+y+z,center-x-y+z,color,group)
		_quad(center-x+y+z,center-x+y-z,center+x+y-z,center+x+y+z,color,group)
		_quad(center+x-y+z,center+x-y-z,center-x-y-z,center-x-y+z,color,group)

	func _collider(center:Vector3,size:Vector3,axes:Basis):
		var node = CollisionShape3D.new()
		var shape = BoxShape3D.new()
		shape.size = size
		node.shape = shape
		node.transform = Transform3D(axes,center)
		body.add_child(node)

	func _panel(x:float,y:float,z:float,width:float,height:float,depth:float,tint:Color,group:String="Trim"):
		_block(wall_basis*Vector3(x,y,z+offset),Vector3(width,height,depth),tint,group,wall_basis)

	func _solid(x:float,y:float,width:float,h:float):
		var center = wall_basis*Vector3(x,y,offset)
		var size = Vector3(width,h,THICK)
		_collider(center,size,wall_basis)
		_block(center,size,outer,"Walls",wall_basis)
		if use_occluder:
			# Inscribe each occluder strictly inside solid masonry. The same
			# two-sided plane never spans an aperture or a decorative overhang.
			var start = occluder_points.size()
			var u = wall_basis.x*(width*0.5-0.006)
			var v = UP*(h*0.5-0.006)
			occluder_points.append_array([center-u-v,center-u+v,center+u+v,center+u-v])
			for index in [0,1,2,0,2,3,2,1,0,3,2,0]: occluder_indices.append(start+index)

	func _strip(mid:float,width:float,inner:bool):
		var h:float = c.height
		if not c.windows or inner or width<2.0:
			_solid(mid,h*0.5,width,h)
		else:
			_solid(mid,SILL*0.5,width,SILL)
			_solid(mid,(h+HEAD)*0.5,width,h-HEAD)
			var count = maxi(1,roundi(width/3.7))
			var bay = width/count
			var light = minf(bay-0.78,bay*0.62)
			var mullion = bay-light
			for i in count+1:
				var x = mid-width*0.5+bay*i
				var segment = mullion
				if i==0 or i==count:
					x += (1 if i==0 else -1)*mullion*0.25
					segment *= 0.5
				_solid(x,(SILL+HEAD)*0.5,segment,HEAD-SILL)
			for i in count:
				var x = mid-width*0.5+bay*(i+0.5)
				for dir in [-1,1]:
					_panel(x+dir*(light*0.5+0.04),(SILL+HEAD)*0.5,0,0.08,HEAD-SILL,0.29,wood)
				_panel(x,SILL-0.065,0,light+0.4,0.13,0.36,wood)
				_panel(x,HEAD+0.085,0,light+0.32,0.17,0.32,wood)
				_panel(x,HEAD+0.12,0.165,light+0.16,0.045,0.026,accent)
		_panel(mid,0.13,0,width,0.25,0.28,wood)
		_panel(mid,0.34,0,width,0.045,0.265,accent)
		if c.style=="lodge":
			var rows = floori((h-HEAD-0.22)/0.26)
			for i in rows: _panel(mid,HEAD+0.23+i*0.26,0.125,width,0.025,0.025,wood)
			for i in 3: _panel(mid,0.46+i*0.2,0.125,width,0.02,0.025,wood)
		if c.style=="workshop":
			for i in floori(width/0.3):
				_panel(mid-width*0.5+0.15+i*0.3,0.59,0.126,0.045,0.4,0.02,wood)

	func _wall(run:Dictionary):
		wall_basis = Basis(UP,deg_to_rad(run.yaw))
		offset = run.offset
		var h:float = c.height
		for strip in run.strips: _strip(strip[0],strip[1],run.side=="partition")
		var w:float = run.gap
		if w:
			_solid(0,(PASSAGE+h)*0.5,w,h-PASSAGE)
			for dir in [-1,1]:
				var x = dir*(w*0.5+0.084)
				_panel(x,PASSAGE*0.5,0,0.16,PASSAGE,0.345,wood)
				_panel(x,1.55,0,0.06,0.86,0.36,accent)
				_panel(x,0.24,0,0.17,0.48,0.41,top)
			if c.style=="lodge":
				for i in floori((h-HEAD-0.22)/0.26):
					_panel(0,HEAD+0.23+i*0.26,0.125,w,0.025,0.025,wood)
			_panel(0,PASSAGE+0.092,0,w+0.54,0.18,0.39,wood)
			_panel(0,PASSAGE+0.092,0,w*0.68,0.065,0.41,Color("ffe1a1"),"Lamps")
		_panel(0,h-0.135,0,run.length,0.21,0.316,wood)
		_panel(0,h-0.26,0,run.length,0.047,0.305,accent)
		if run.side!="partition":
			for dir in [-1,1]:
				var x = dir*(run.length*0.5-0.12)
				_panel(x,h*0.5,0,0.21,h,0.362,wood)
				_panel(x,0.52,0,0.23,0.14,0.38,accent)

	func _floor(w:float,d:float):
		# A thin finish over the region's existing, level collision surface.
		_block(Vector3(0,-0.107,0),Vector3(w+0.38,0.232,d+0.38),paving.darkened(0.28))
		var n = ceili(d/(1.3 if c.style=="gallery" else 0.5))
		var pitch = d/n
		for i in n:
			var z = -d*0.5+pitch*(i+0.5)
			_block(Vector3(0,0.01,z),Vector3(w,0.012,pitch-0.016),paving.lerp(outer,0.04*((i*3)%4)))
		for s in [-1,1]:
			_block(Vector3(s*(w*0.5-0.49),0.018,0),Vector3(0.055,0.008,d-0.96),accent)
			_block(Vector3(0,0.018,s*(d*0.5-0.49)),Vector3(w-0.96,0.008,0.055),accent)
		_collider(Vector3(0,-0.107,0),Vector3(w+0.38,0.232,d+0.38),Basis.IDENTITY)

	func _roof(w:float,d:float,h:float):
		var ceiling = Vector3(0,h+0.045,0)
		_collider(ceiling,Vector3(w+0.48,0.09,d+0.48),Basis.IDENTITY)
		_block(ceiling,Vector3(w+0.48,0.09,d+0.48),wood)
		if c.style=="lodge":
			var rise = minf(3.0,0.31*w)
			var angle = atan2(rise,w*0.5)
			for s in [-1,1]:
				var ridge = Vector3(0,h+rise+0.09,s*d*0.5)
				var a = Vector3(-s*(w*0.5),h+0.09,s*d*0.5)
				var b = Vector3(s*(w*0.5),h+0.09,s*d*0.5)
				_quad(a,ridge,b,a,wood,"Trim")
				# Exposed gable timbers and a louvered attic vent.
				var front = s*(d*0.5+0.044)
				for sign_x in [-1,1]:
					var brace = Basis(FRONT,sign_x*atan2(rise*0.32,w*0.16))
					var midpoint = Vector3(sign_x*w*0.15,h+rise*0.33,front)
					_block(midpoint,Vector3(Vector2(w*0.16,rise*0.32).length(),0.1,0.06),outer,"Trim",brace)
				_block(Vector3(0,h+rise*0.46,front),Vector3(0.16,rise*0.87,0.08),outer)
				_block(Vector3(0,h+rise*0.43,front+s*0.055),Vector3(1.18,0.87,0.14),top)
				for i in 5:
					_block(Vector3(0,h+rise*0.43+(i-2)*0.145,front+s*0.13),Vector3(1.02,0.064,0.1),accent)
				var slope = Basis(FRONT,-s*angle)
				var half = Vector2(w*0.5,rise).length()
				var middle = Vector3(0,h+rise+0.13,0)+slope.x*s*(half*0.5+0.2)
				_block(middle,Vector3(half+0.4,0.15,d+0.8),top,"Trim",slope)
				for i in ceili(half/0.66):
					var origin = middle+slope.y*0.084+slope.x*s*(-half*0.5+0.66*i)
					_block(origin,Vector3(0.09,0.04,d+0.83),top.lightened(0.14),"Trim",slope)
			_block(Vector3(0,h+rise+0.21,0),Vector3(0.24,0.19,d+0.84),wood)
		else:
			_block(Vector3(0,h+0.15,0),Vector3(w+0.74,0.14,d+0.74),top)
			_block(Vector3(0,h+0.265,0),Vector3(w+0.26,0.102,d+0.26),accent)
			_block(Vector3(0,h+0.345,0),Vector3(w+0.12,0.105,d+0.12),wood)
			if c.style=="workshop":
				for s in [-1,1]:
					var x = s*w*0.3
					_block(Vector3(x,h+0.72,0),Vector3(0.82,0.68,d*0.66),top)
					for n in 5:
						_block(Vector3(x,h+0.82,(n-2)*d*0.12),Vector3(0.9,0.6,0.08),wood)
			if c.style=="gallery":
				_block(Vector3(0,h+0.55,0),Vector3(w*0.62,0.32,d*0.62),outer)
				_block(Vector3(0,h+0.77,0),Vector3(w*0.47,0.17,d*0.47),top)
		for s in [-1,1]:
			_block(Vector3(0,h-0.072,s*d*0.24),Vector3(w,0.18,0.2),wood)
			_block(Vector3(0,h-0.174,s*d*0.24),Vector3(w*0.66,0.035,0.14),Color("ffe1a1"),"Lamps")

	func assemble(runs:Array,cfg:Dictionary,paint:String,preview:bool)->Node3D:
		c = cfg
		root.name = "Building"
		root.add_child(body)
		var colors = PALETTES[c.style]
		outer = Color(paint if paint else colors[0])
		wood = Color(c.get("trim_color",colors[1]))
		accent = Color(colors[2])
		top = Color(c.get("roof_color",colors[3]))
		paving = Color(c.get("floor_color",colors[4]))
		use_occluder = c.occlusion and not preview
		for run in runs: _wall(run)
		_floor(c.width,c.depth)
		if c.roof and not preview: _roof(c.width,c.depth,c.height)
		if use_occluder:
			var occluder = OccluderInstance3D.new()
			var source = ArrayOccluder3D.new()
			source.set_arrays(occluder_points,occluder_indices)
			occluder.occluder = source
			root.add_child(occluder)
		for group in batches:
			var material = StandardMaterial3D.new()
			material.vertex_color_use_as_albedo = true
			material.vertex_color_is_srgb = true
			material.roughness = 0.85
			if group=="Lamps": material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			var batch:SurfaceTool = batches[group]
			batch.set_material(material)
			batch.index()
			var node = MeshInstance3D.new()
			node.mesh = batch.commit()
			node.name = group
			if group!="Walls": node.set_meta("skip_finish",true)
			root.add_child(node)
		return root
