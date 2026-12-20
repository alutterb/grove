@tool
extends Control
## Orthographic elevation of the loaded window, independent of the orbit camera.
signal picked(id:String)
signal isolated(height:float)
const MINT=Color("87e4c2")
const GOLD=Color("ffbf75")
const SKY=Color("81bcff")
const SOFT=Color("a2b5be")
const SLOPES=["ramp","stairs"]
const ROOMS=["room","tunnel"]
var board
var axis=0
var hits=[]
var ticks=[]
var lower=Vector2.ZERO
var scale_by=Vector2.ONE

static func meters(h:float)->String:
	return String.num(h,3)+" m"

static func shape(p:Dictionary)->String:
	return p.get("level",{}).get("shape",p.kind)

static func tint(p:Dictionary)->Color:
	if shape(p) in SLOPES:return GOLD
	if shape(p) in ROOMS:return SKY
	if p.has("level"):return MINT
	return Color("dbaff6")

static func corners(p:Dictionary)->PackedVector2Array:
	var points=PackedVector2Array()
	var at=Vector2(p.pos[0],p.pos[1])
	var level=p.get("level",{})
	var half=Vector2(level.get("width",0.8),level.get("depth",0.8))*0.5
	for pair in [Vector2(-1,1),Vector2(1,1),Vector2(1,-1),Vector2(-1,-1)]:
		points.append(at+(pair*half).rotated(-deg_to_rad(p.get("yaw",0))))
	return points

func project(x:float,y:float)->Vector2:
	return Vector2(64,size.y-18)+(Vector2(x,y)-lower)*scale_by

func _draw():
	hits.clear()
	ticks.clear()
	if not board or size.x<150 or size.y<60:return
	var bounds=Rect2()
	var ids=[]
	for id in board.entries:
		if not board.loaded(id):continue
		var p=board.world.props[id]
		var h=board.base(id)
		if not ids:bounds=Rect2(Vector2(p.pos[axis],h),Vector2.ZERO)
		for pt in corners(p):bounds=bounds.expand(Vector2(pt[axis],h))
		bounds=bounds.expand(Vector2(p.pos[axis],h+p.get("level",{}).get("rise",1)))
		ids.append(id)
	if not ids:
		draw_string(get_theme_default_font(),Vector2(64,36),"Build a room, staircase or deck to see its elevation here.",HORIZONTAL_ALIGNMENT_LEFT,-1,14,SOFT)
		return
	if board.selected in ids:
		ids.erase(board.selected)
		ids.append(board.selected)
	lower=bounds.position
	scale_by=Vector2((size.x-90)/maxf(1,bounds.size.x),-(size.y-35)/maxf(2,bounds.size.y))
	var last_y=INF
	var font=get_theme_default_font()
	for h in board.heights:
		if h<lower.y or h>bounds.end.y:continue
		var y=project(0,h).y
		if last_y-y<17 and h!=board.slice_y:continue
		last_y=y
		var col=MINT if board.slice_y==h else SOFT
		draw_line(Vector2(52,y),Vector2(size.x-8,y),Color(col,0.28),1.0,true)
		draw_string(font,Vector2(0,y+4),meters(h),HORIZONTAL_ALIGNMENT_RIGHT,45,12,col)
		ticks.append([Rect2(0,y-8,54,16),h])
	for id in ids:
		var p=board.world.props[id]
		var points=corners(p)
		var h=board.base(id)
		var rise=p.get("level",{}).get("rise",0.65)
		var a=project(points[0][axis],h)
		var b=a
		for pt in points:
			var x=project(pt[axis],h).x
			a.x=minf(a.x,x)
			b.x=maxf(b.x,x)
		var rect=Rect2(a,Vector2(maxf(3,b.x-a.x),-4)).abs()
		var active=id==board.selected
		var col=tint(p)
		if not board.matches(id):col.a=0.26
		if shape(p) in SLOPES:
			a=project((points[0][axis]+points[1][axis])/2,h)
			b=project((points[2][axis]+points[3][axis])/2,h+rise)
			rect=Rect2(a,b-a).abs().grow(3)
			draw_line(a,b,col,5 if active else 3,true)
			draw_circle(a,4,col)
			draw_circle(b,4,col)
			hits.append([a,b,id])
		else:
			if shape(p) in ROOMS or not p.has("level"):
				rect=Rect2(a,Vector2(maxf(4,b.x-a.x),minf(-5,scale_by.y*rise+4))).abs()
			draw_rect(rect,Color(col,col.a*(0.40 if active else 0.15)))
			draw_rect(rect,col,false,2 if active else 1)
			draw_line(a,b,col,3,true)
			hits.append([rect,id])
		if rect.size.x>60 and (shape(p) in ROOMS or active):
			var y=rect.get_center().y+4 if rect.size.y>20 and not shape(p) in SLOPES else rect.position.y-6
			if y<12:continue
			draw_string(font,Vector2(rect.position.x+5,y),p.name,HORIZONTAL_ALIGNMENT_CENTER,rect.size.x-10,12,Color.WHITE if active else col)

func _gui_input(event):
	if event is InputEventMouseButton and event.pressed and event.button_index==MOUSE_BUTTON_LEFT:
		for tick in ticks:
			if tick[0].has_point(event.position):
				isolated.emit(tick[1])
				return
		for i in range(hits.size()-1,-1,-1):
			var hit=hits[i]
			if hit.size()==3:
				if event.position.distance_to(Geometry2D.get_closest_point_to_segment(event.position,hit[0],hit[1]))>7:continue
			elif not hit[0].grow(3).has_point(event.position):continue
			picked.emit(hit[-1])
			return
