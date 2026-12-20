@tool
extends RefCounted
## Walkable surfaces use the prop's absolute elevation as their datum.
## Visual meshes, physical shapes, navigation and budgets share one recipe.
const Architecture = preload("res://runtime/architecture.gd")
const DEFAULTS = {"doors":["front","back"],"rails":true,"windows":true,"roof":true,"style":"studio"}
const SHAPES = ["room","deck","bridge","stairs","ramp","tunnel"]
const SIDES = ["front","right","back","left"]
const SLOPES = ["stairs","ramp"]
const ENCLOSED = ["room","tunnel"]
const FINISHES = ["wood","stone","brick","metal","marble","plain"]
const DOOR = 2.4
const WALL = 0.18
const RAIL = 0.12
const SLAB = 0.18
const GUARD = 1.05

static func is_room(obj:Variant)->bool:
	return obj is Dictionary and obj.get("kind")=="level" and obj.get("level") is Dictionary and obj.level.get("shape")=="room"

static func _range(v:Variant,lo:float,hi:float)->bool:
	return (v is int or v is float) and is_finite(v) and v>=lo and v<=hi

static func validate(spec:Variant)->String:
	if not spec is Dictionary: return "Supply the shape, width, depth and rise of the level."
	for k in spec:
		if k not in ["shape","width","depth","rise","floor_finish","wall_finish"] and not DEFAULTS.has(k):
			return "Unknown level setting %s."%str(k)
	if spec.get("shape") not in SHAPES: return "Choose a room, deck, bridge, ramp, stairs or tunnel."
	for k in ["floor_finish","wall_finish"]:
		if not spec.has(k): continue
		if spec.shape!="room": return "Only rooms support %s."%k
		if spec[k] not in FINISHES: return "Choose wood, stone, brick, metal, marble or plain for %s."%k
	var minimum = 4 if spec.shape in ENCLOSED else 2
	for k in ["width","depth"]:
		if not _range(spec.get(k),minimum,64): return "Choose a %s of %d to 64 meters."%[k,minimum]
	if not _range(spec.get("rise"),2.6,12): return "Choose a rise of 2.6 to 12 meters."
	if spec.shape in SLOPES and spec.rise>spec.depth*0.65+0.0000001:
		return "Extend the run or lower the rise. The maximum climb is 0.65 m per horizontal meter."
	for k in ["rails","windows","roof"]:
		if not spec.get(k,DEFAULTS[k]) is bool: return "Set %s to true or false."%k
	if spec.get("style","studio") not in Architecture.STYLES: return "Choose studio, lodge, workshop or gallery."
	if spec.has("doors"):
		if not spec.doors is Array or spec.doors.size()>4: return "List up to four sides with doors."
		for side in spec.doors:
			if side not in SIDES or spec.doors.count(side)!=1: return "Choose each door once from front, right, back and left."
	return ""

static func radius(p:Dictionary)->float:
	return 0.5*Vector2(p.level.width,p.level.depth).length()+0.23

static func height_at(p:Dictionary,point:Vector2)->float:
	var q = (point-Vector2(p.pos[0],p.pos[1])).rotated(deg_to_rad(p.get("yaw",0)))
	var s:Dictionary = p.level
	if absf(q.x)>0.5*s.width+0.0001 or absf(q.y)>0.5*s.depth+0.0001: return INF
	if s.shape in SLOPES: return p.elevation+s.rise*clampf(0.5-q.y/s.depth,0,1)
	return p.elevation

static func _faces(s:Dictionary)->Array:
	var closed = s.shape in ENCLOSED
	var t = WALL if closed else RAIL
	var faces = []
	for i in 4:
		var side = i%2==1
		if not side and s.shape!="room": continue
		if not closed and not s.get("rails",true): continue
		var length:float = s.depth if side else s.width
		if side and s.shape=="room": length-=2*WALL
		var z:float = ((s.width if side else s.depth)-t)*0.5
		var door = s.shape=="room" and SIDES[i] in s.get("doors",DEFAULTS.doors)
		var spans = [[0.0,length]]
		if door:
			var half = (length-DOOR)*0.5
			var x = (half+DOOR)*0.5
			spans = [[-x,half],[x,half]]
		faces.append({"side":SIDES[i],"yaw":90*i,"offset":z,"length":length,"spans":spans,"door":door,"thick":t})
	return faces

static func walls(p:Dictionary)->Array:
	var s:Dictionary=p.level
	if s.shape in SLOPES:
		return [{"pos":p.pos,"size":[s.width,s.depth],"yaw":p.get("yaw",0)}]
	var out=[]
	for face in _faces(s):
		var yaw:float=p.get("yaw",0)+face.yaw
		for span in face.spans:
			var at=Vector2(p.pos[0],p.pos[1])+Vector2(span[0],face.offset).rotated(-deg_to_rad(yaw))
			out.append({"pos":[at.x,at.y],"size":[span[1],face.thick],"yaw":yaw})
	return out

static func model(p:Dictionary,preview:bool=false,room_paint:Callable=Callable())->Node3D:
	var builder=Kit.new()
	builder.draw(p,DEFAULTS.merged(p.level,true),preview,_faces(p.level))
	return builder.finish(room_paint)

static func triangles(p:Dictionary)->int:
	var builder=Kit.new()
	builder.count_only=true
	builder.draw(p,DEFAULTS.merged(p.level,true),false,_faces(p.level))
	builder.root.free()
	return builder.count

class Kit extends Architecture.Shell:
	const TINTS={"wood":Color("e0c09d"),"stone":Color("d7d5cd"),"brick":Color("f1dbcd"),
		"metal":Color("a6b5c4"),"marble":Color("fffbef"),"plain":Color("d4cebf")}
	var count_only=false
	var count=0
	var width:float
	var depth:float
	var rise:float
	var run:float
	var middle:Vector3
	var slope:Basis
	var lantern:Color
	var climb:float
	var cut_side=""

	func box(center:Vector3,size:Vector3,color:Color,group:String="Trim",axes:Basis=Basis.IDENTITY):
		if count_only: count+=12
		else: _block(center,size,color,group if cut_side.is_empty() else group+"_"+cut_side,axes)

	func hit(center:Vector3,size:Vector3,axes:Basis=Basis.IDENTITY):
		if not count_only: _collider(center,size,axes)

	# Keep both end caps vertical. A tilted box projects beyond the lower
	# landing and leaves an inward-facing lip below the higher one.
	func sloping_hit(x:float,w:float,bottom:float,h:float):
		if count_only: return
		if climb==0:
			hit(Vector3(x,bottom+h*0.5,0),Vector3(w,h,depth))
			return
		var points=PackedVector3Array()
		for side in [-1,1]:
			for end in [0,1]:
				for layer in [0,1]:
					points.append(Vector3(x+side*w*0.5,bottom+layer*h+end*climb,depth*(0.5-end)))
		var node=CollisionShape3D.new()
		var hull=ConvexPolygonShape3D.new()
		hull.points=points
		node.shape=hull
		body.add_child(node)

	func draw(p:Dictionary,cfg:Dictionary,preview:bool,faces:Array):
		c=cfg
		width=c.width
		depth=c.depth
		rise=c.rise
		climb=rise if c.shape in SLOPES else 0.0
		run=Vector2(depth,climb).length()
		slope=Basis(RIGHT,atan2(climb,depth))
		middle=UP*climb*0.5
		root.name="Level"+c.shape.capitalize()
		body.set_meta("grove_level",true)
		if climb: body.set_meta("grove_slope",true)
		root.add_child(body)
		var palette=PALETTES[c.style]
		outer=Color(p.get("color",palette[0]))
		if c.has("wall_finish") and not p.has("color"): outer=TINTS[c.wall_finish]
		wood=Color(palette[1])
		accent=Color(palette[2])
		top=Color(palette[3])
		paving=Color(palette[4])
		lantern=accent.lightened(0.42)
		if c.style=="gallery":
			wood=Color("914e39")
			accent=Color("31918b")
			top=Color("3e555c")
		sloping_hit(0,width,-SLAB,SLAB)
		box(middle-UP*(SLAB*0.5+0.004),Vector3(width,(SLAB-0.008)*slope.y.y,run),top,"Trim",slope)
		flooring()
		if c.shape in ENCLOSED:
			for face in faces:
				if preview: cut_side=face.side
				facade(face)
			cut_side=""
			if c.roof and not preview: ceiling()
		elif c.rails: rails()

	func inlay(x:float,z:float,w:float,d:float,tint:Color,y:float=0.019):
		box(middle+slope*Vector3(x,y,z),Vector3(w,0.008,d),tint,"Trim",slope)

	func flooring():
		if c.shape=="bridge":
			# Stiffeners and downlights ornament the soffit over a second path.
			for side in [-1,1]:
				var at=Vector3(side*(width*0.5-0.18),-SLAB,0)
				box(at,Vector3(0.23,0.09,depth),wood)
				box(at-UP*0.05,Vector3(0.061,0.015,depth-0.1),accent)
			var ribs=ceili(depth/2.5)
			for i in ribs:
				var at=Vector3(0,-SLAB-0.009,depth*((i+0.5)/ribs-0.5))
				box(at,Vector3(width-0.48,0.055,0.25),wood)
				box(at-UP*0.032,Vector3(width*0.42,0.018,0.1),lantern,"Lamps")
		if c.shape=="stairs":
			var step_count=ceili(rise/0.18)
			var tread=depth/step_count
			var step=rise/step_count
			for i in step_count:
				var pt=Vector3(0,step*(i+1),depth*0.5-tread*(i+0.5))
				box(pt-UP*(step*0.5+0.026),Vector3(width,step+0.052,tread),outer.darkened(0.09+0.025*(i%2)),"Surface")
				var nose=pt+FRONT*(tread*0.5-0.035)
				box(nose-UP*0.011,Vector3(width-0.04,0.032,0.069),wood)
				box(nose+UP*0.006,Vector3(width-0.35,0.009,0.043),accent)
				if i%4==0:
					box(nose+FRONT*0.035-UP*(step*0.5),Vector3(width*0.26,0.039,0.009),lantern,"Lamps")
			return
		if c.has("floor_finish"):
			# One continuous surface above terrain, below the contact shadows.
			# The finish supplies its own seams without raised style inlays.
			box(-UP*0.008,Vector3(width,0.024,depth),TINTS[c.floor_finish].darkened(0.12),"Floor")
			return
		var pitch={"studio":0.78,"lodge":0.36,"workshop":0.59,"gallery":1.4}[c.style]
		var n=ceili(run/pitch)
		var tint=outer if c.shape not in ENCLOSED else paving
		for i in n:
			var z=run*((i+0.5)/n-0.5)
			box(middle+slope*Vector3(0,0.002,z),Vector3(width,0.024,run/n-0.014),tint.darkened(0.12+0.022*(i*3%4)),"Surface",slope)
		if c.shape=="deck" or c.shape in ENCLOSED:
			for end in [-1,1]:
				inlay(0,end*(run*0.5-0.34),width-0.83,0.14,wood)
				inlay(0,end*(run*0.5-0.34),width-0.83,0.048,accent,0.028)
		if c.style=="workshop":
			for end in [-1,1]:
				var z=end*(run*0.5-0.21)
				var count_x=ceili((width-1)/0.39)
				var pitch_x=(width-1)/count_x
				inlay(0,z,width-0.89,0.31,top,0.034)
				for i in count_x:
					var at=middle+slope*Vector3((i+0.5-count_x*0.5)*pitch_x,0.044,z)
					box(at,Vector3(pitch_x*0.38,0.01,0.254),accent,"Trim",slope*Basis(UP,0.48))
			if climb:
				var arrows=ceili(run/3)
				for i in arrows:
					for side in [-1,1]:
						var at=middle+slope*Vector3(side*0.21,0.025,run*((i+0.5)/arrows-0.5))
						box(at,Vector3(0.52,0.012,0.1),accent,"Trim",slope*Basis(UP,-side*0.54))
		if c.style=="gallery":
			var bays=ceili(width/1.4)
			for i in range(1,bays): inlay(width*(float(i)/bays-0.5),0,0.016,run,top,0.017)
		if c.shape=="deck" or (c.style=="gallery" and c.shape=="room"):
			# Diamond medallion fitted to the landing.
			var scale=minf(1.5,minf(width,depth)*0.22)
			for i in 4:
				var d=scale*[1.0,0.91,0.68,0.47][i]
				box(UP*(0.03+0.009*i),Vector3(d,0.009,d),[top,accent,wood,lantern][i],"Trim",Basis(UP,PI*0.25))
		for s in [-1,1]:
			inlay(s*(width*0.5-0.34),0,0.14,run-0.04,wood)
			inlay(s*(width*0.5-0.34),0,0.048,run-0.06,accent,0.028)

	func rails():
		var n=ceili(depth/2.4)
		var span=(run-0.22)/n
		for side in [-1,1]:
			var x=side*(width-RAIL)*0.5
			sloping_hit(x,RAIL,0,GUARD)
			var base=middle+RIGHT*x
			for i in n+1:
				var pt=base+slope.z*(span*(i-n*0.5))
				box(pt+UP*0.48,Vector3(0.126,1.02,0.126),wood)
				box(pt+UP*0.12,Vector3(0.177,0.21,0.19),top)
				if c.style=="lodge":
					box(pt+UP*0.84,Vector3(0.17,0.066,0.17),accent)
					box(pt+UP*1.105,Vector3(0.139,0.184,0.139),lantern,"Lamps")
					box(pt+UP*1.22,Vector3(0.215,0.058,0.215),wood)
					box(pt+UP*1.269,Vector3(0.118,0.06,0.118),top)
				else:
					box(pt+UP*1.046,Vector3(0.158,0.072,0.158),lantern,"Lamps")
				if i==n: continue
				var center=pt+slope.z*(span*0.5)
				if c.style=="workshop" or c.style=="lodge":
					var diagonal=slope.z*span+UP*(0.68 if i%2 else -0.68)
					var angle=atan2(-diagonal.y,diagonal.z)
					box(center+UP*0.565,Vector3(0.065,0.083,diagonal.length()),wood,"Trim",Basis(RIGHT,angle))
				elif c.style=="gallery":
					for j in [-1,0,1]:
						box(center+UP*0.55+slope.z*j*span*0.25,Vector3(0.071,0.77,0.071),outer)
			for h in [0.15,0.56,0.98]:
				var color=accent if h==0.56 else wood
				if h==0.56 and c.style=="lodge": continue
				box(base+UP*h,Vector3(0.107,0.075,run),color,"Trim",slope)
			box(base+UP*1.024,Vector3(0.141,0.025,run),accent,"Trim",slope)

	func panel(x:float,y:float,z:float,w:float,h:float,d:float,tint:Color,group:String="Trim"):
		box(wall_basis*Vector3(x,y,z+offset),Vector3(w,h,d),tint,group,wall_basis)

	func wall(x:float,y:float,w:float,h:float):
		hit(wall_basis*Vector3(x,y,offset),Vector3(w,h,WALL),wall_basis)
		panel(x,y,0,w,h,WALL,outer,"Wall" if c.has("wall_finish") else "Surface")

	# Each bay is repeated on both the interior and the exterior. Keep
	# decorations above the lintel or within the footprint of a solid pier.
	func crown(x:float,w:float,head:float,height:float):
		var band=height-head
		if band<0.57: return
		var y=(head+height)*0.5
		var half=minf(0.34,minf(w*0.27,band*0.31))
		match c.style:
			"gallery":
				for sign_x in [-1,1]:
					panel(x+sign_x*w*0.301,y,0,w*0.29,0.053,0.225,wood)
				for i in 3:
					var d=half*[1.43,1.13,0.67][i]
					box(wall_basis*Vector3(x,y,offset),Vector3(d,d,0.205+i*0.016),[top,accent,lantern][i],
						"Lamps" if i==2 else "Trim",wall_basis*Basis(FRONT,PI*0.25))
			"lodge":
				for sign_x in [-1,1]:
					box(wall_basis*Vector3(x+sign_x*w*0.22,y,offset),Vector3(0.113,Vector2(w*0.39,band*0.76).length(),0.228),wood,
						"Trim",wall_basis*Basis(FRONT,sign_x*atan2(w*0.39,band*0.76)))
				panel(x,y,0,0.115,band,0.241,wood)
			"workshop":
				panel(x,y,0,w*0.68,half*1.5,0.203,top)
				for i in [-1,0,1]:
					panel(x,y+half*i*0.43,0,w*0.56,half*0.184,0.23,outer)
				for sign_x in [-1,1]:
					panel(x+sign_x*w*0.389,y,0,0.056,half*1.5,0.22,accent)
			"studio":
				panel(x,y,0,w*0.66,half*0.86,0.225,wood)
				panel(x,y,0,w*0.54,half*0.22,0.235,lantern,"Lamps")

	func facade(face:Dictionary):
		wall_basis=Basis(UP,deg_to_rad(face.yaw))
		offset=face.offset
		var head=minf(2.55,rise-0.34)
		var height=rise-SLAB if c.roof else rise
		for span in face.spans:
			var n=ceili(span[1]/4.0)
			var w:float=span[1]/n
			for i in n:
				var x=span[0]+(i+0.5-n*0.5)*w
				crown(x,w,head,height)
				if c.windows and w>=2.0:
					wall(x,0.5,w,1.0)
					wall(x,(head+height)*0.5,w,height-head)
					for side in [-1,1]:
						var col=x+side*(w*0.5-0.18)
						wall(col,(head+1)*0.5,0.36,head-1)
						panel(col,height*0.5,0,0.15,height,0.24,wood)
						if c.style=="gallery":
							panel(col,head-0.12,0,0.292,0.18,0.305,top)
							panel(col,head-0.25,0,0.233,0.064,0.274,accent)
							panel(col,1.18,0,0.284,0.218,0.305,top)
							panel(col,1.32,0,0.233,0.055,0.274,accent)
					panel(x,1.0,0,w-0.31,0.106,0.29,wood)
					panel(x,head,0,w-0.31,0.106,0.28,wood)
				else:
					wall(x,height*0.5,w,height)
					panel(x-w*0.5+0.07,height*0.5,0,0.14,height,0.228,wood)
				panel(x,0.13,0,w,0.22,0.23,wood)
				panel(x,0.32,0,w,0.055,0.201,accent)
		if face.door:
			wall(0,(head+height)*0.5,DOOR,height-head)
			crown(0,DOOR,head,height)
			for s in [-1,1]:
				panel(s*(DOOR*0.5+0.12),head*0.5,0,0.24,head,0.34,wood)
				panel(s*(DOOR*0.5+0.12),0.265,0,0.244,0.53,0.386,top)
				panel(s*(DOOR*0.5+0.12),0.57,0,0.241,0.059,0.372,accent)
				panel(s*(DOOR*0.5+0.12),head*0.71,0,0.061,0.72,0.355,lantern,"Lamps")
			panel(0,head+0.07,0,DOOR+0.5,0.14,0.34,wood)
			panel(0,head+0.07,0,DOOR*0.6,0.067,0.352,lantern,"Lamps")
		panel(0,height-0.06,0,face.length,0.12,0.373,top)
		if height-head>0.5:
			panel(0,height-0.196,0,face.length,0.144,0.313,wood)
			panel(0,height-0.154,0,face.length,0.048,0.335,accent)
			panel(0,head+0.111,0,face.length,0.123,0.253,wood)

	func ceiling():
		var at=UP*(rise-SLAB*0.5)
		var size=Vector3(width,SLAB,depth)
		hit(at,size)
		box(at,size,top)
		for side in [-1,1]:
			box(Vector3((width*0.5-0.21)*side,rise,0),Vector3(0.14,0.018,depth-0.28),accent)
			box(Vector3(0,rise,(depth*0.5-0.21)*side),Vector3(width-0.56,0.018,0.14),accent)
		for i in ceili(depth/1.2):
			var d=depth/ceili(depth/1.2)
			box(Vector3(0,rise+0.002,(i+0.5)*d-depth*0.5),Vector3(width-0.62,0.008,d-0.035),top.lightened(0.095))
		var n=ceili(depth/3.0)
		for i in n:
			var pt=UP*(rise-SLAB)+FRONT*depth*((i+0.5)/n-0.5)
			box(pt-UP*0.054,Vector3(width-WALL*2,0.108,0.22),wood)
			box(pt-UP*0.116,Vector3(width*0.47,0.025,0.12),lantern,"Lamps")

	func finish(room_paint:Callable)->Node3D:
		for group in batches:
			var material:StandardMaterial3D
			# Explicit surface finishes keep their own batches and take
			# precedence over an optional whole-prop finish.
			if group=="Floor" and room_paint.is_valid():
				material=room_paint.call(c.floor_finish)
			elif group.begins_with("Wall") and room_paint.is_valid():
				material=room_paint.call(c.wall_finish)
			else:
				material=StandardMaterial3D.new()
				material.vertex_color_use_as_albedo=true
				material.vertex_color_is_srgb=true
				material.roughness=0.85
				if group.begins_with("Lamps"): material.shading_mode=BaseMaterial3D.SHADING_MODE_UNSHADED
			var batch:SurfaceTool=batches[group]
			batch.set_material(material)
			batch.index()
			var node=MeshInstance3D.new()
			node.mesh=batch.commit()
			node.name=group
			if not group.begins_with("Surface"): node.set_meta("skip_finish",true)
			if "_" in group: node.set_meta("face",group.get_slice("_",1))
			root.add_child(node)
		return root
