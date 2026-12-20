@tool
extends Control
## Project the route as a continuous line over the 3D editor view, or as a
## height-by-distance profile. Each portal starts a new line strip.
const INK=Color("0c191f")
const MINT=Color("67f9cd")
const AMBER=Color("ffbc61")
const RED=Color("ff807a")
const WHITE=Color("d8efed")
var board
var profile=false

func _ready():
	mouse_filter=MOUSE_FILTER_STOP if profile else MOUSE_FILTER_IGNORE
	clip_contents=true
	if profile:mouse_default_cursor_shape=CURSOR_POINTING_HAND

func _gui_input(event):
	if not profile or not board:return
	if (event is InputEventMouseButton and event.button_index==MOUSE_BUTTON_LEFT and event.pressed) or (event is InputEventMouseMotion and event.button_mask&MOUSE_BUTTON_MASK_LEFT):
		board.seek(board.report.get("distance",0.0)*clampf((event.position.x-62.0)/maxf(1,size.x-82),0,1))
		accept_event()

func _draw():
	if not board or board.closed or size.x<82 or size.y<35:return
	if not board.report.has("path"):return
	if profile:_profile()
	else:_map()

func _screen(v:Vector3)->Vector2:
	var s=board.stage
	return s.camera.unproject_position(v+Vector3.UP*0.18)*size/Vector2(s.vp.size)

func _map():
	var camera=board.stage.camera
	var result=board.report
	for i in range(1,result.path.size()):
		var from=result.path[i-1]
		var to=result.path[i]
		if to.get("transfer",false) or from.zone!=board.zone:continue
		if camera.is_position_behind(from.v) or camera.is_position_behind(to.v):continue
		var a=_screen(from.v)
		var b=_screen(to.v)
		if a.distance_to(b)<0.4:continue
		draw_line(a,b,Color(INK,0.86),7,true)
		draw_line(a,b,Color(WHITE,0.85),3,true)
		if from.d<board.distance:
			var portion=clampf((board.distance-from.d)/maxf(0.001,to.d-from.d),0,1)
			draw_line(a,a.lerp(b,portion),MINT,4,true)
		if a.distance_to(b)>50:
			var c=a.lerp(b,0.5)
			var n=(b-a).normalized()
			var brush=MINT if (from.d+to.d)*0.5<=board.distance else WHITE
			if from.d>=board.leg_start-0.01 and to.d<=board.leg_end+0.01:
				draw_polyline(PackedVector2Array([c-n.rotated(0.61)*8,c+n*2,c-n.rotated(-0.61)*8]),INK,6,true)
				draw_polyline(PackedVector2Array([c-n.rotated(0.61)*8,c+n*2,c-n.rotated(-0.61)*8]),brush,3,true)
	var seen=[]
	for i in result.goals.size():
		var goal=result.goals[i]
		if goal.zone!=board.zone or camera.is_position_behind(goal.v) or i>result.completed:continue
		var failed=i>=result.completed
		var p=_screen(goal.v)
		if not failed and seen.any(func(v):return p.distance_to(v)<36):continue
		seen.append(p)
		var col=RED if failed else (MINT if goal.d<=board.distance+0.001 else WHITE)
		_stamp(p,"!" if failed else str(i+1),col)
	if camera.is_position_behind(board.pos):return
	var cursor=_screen(board.pos)
	draw_arc(cursor,19,0,TAU,36,INK,5,true)
	draw_arc(cursor,19,0,TAU,36,AMBER,2.5,true)
	var tag=board.world.actors[board.actor].name.left(16)+"   %.1f m"%board.pos.y
	var font=ThemeDB.fallback_font
	var w=font.get_string_size(tag,HORIZONTAL_ALIGNMENT_LEFT,-1,13).x+20
	var x=clampf(cursor.x-w*0.5,2,maxf(2,size.x-w-2))
	var y=clampf(cursor.y-68,2,size.y-30)
	var center=Vector2(x+w*0.5,y+28)
	draw_line(center,cursor+Vector2.UP*20,INK,3,true)
	draw_line(center,cursor+Vector2.UP*20,AMBER,1.4,true)
	draw_rect(Rect2(x,y,w,28),INK)
	draw_rect(Rect2(x,y,w,2),AMBER)
	draw_string(font,Vector2(x+10,y+19),tag,HORIZONTAL_ALIGNMENT_LEFT,-1,13,AMBER)

func _stamp(p:Vector2,label:String,col:Color):
	draw_circle(p,14,INK,true,-1,true)
	draw_circle(p,11,col,true,-1,true)
	draw_string(ThemeDB.fallback_font,p+Vector2(-11,4),label,HORIZONTAL_ALIGNMENT_CENTER,22,12,INK)

func _profile():
	var r=board.report
	var bottom=size.y-17
	var lo=INF
	var hi=-INF
	for p in r.path:
		lo=minf(lo,p.v.y)
		hi=maxf(hi,p.v.y)
	for p in r.goals:
		lo=minf(lo,p.v.y)
		hi=maxf(hi,p.v.y)
	if hi-lo<1:hi=lo+1
	var span=maxf(1.0,r.distance)
	var scale=Vector2((size.x-82)/span,(bottom-16)/(hi-lo))
	var origin=Vector2(62,bottom)
	var font=ThemeDB.fallback_font
	for i in 3:
		var h=lerpf(lo,hi,0.5*i)
		var y=bottom-(h-lo)*scale.y
		draw_string(font,Vector2(0,y+4),"%.1f m"%h,HORIZONTAL_ALIGNMENT_RIGHT,53,12,WHITE)
		draw_line(Vector2(62,y),Vector2(size.x-20,y),Color("3e555f"),1)
	for i in range(1,r.path.size()):
		var left=r.path[i-1]
		var right=r.path[i]
		var a=origin+Vector2(left.d,lo-left.v.y)*scale
		var b=origin+Vector2(right.d,lo-right.v.y)*scale
		if right.get("transfer",false):
			draw_dashed_line(a,b,AMBER,2,4,true,true)
			continue
		if b.x<=a.x:continue
		var col=MINT if right.d<=board.distance+0.001 else WHITE
		draw_colored_polygon(PackedVector2Array([a,b,Vector2(b.x,bottom+8),Vector2(a.x,bottom+8)]),Color(col,0.11))
		draw_line(a,b,col,2.5,true)
	for i in r.completed:
		var g=r.goals[i]
		var p=origin+Vector2(g.d,lo-g.v.y)*scale
		draw_circle(p,5,INK,true,-1,true)
		draw_circle(p,3,MINT if g.d<=board.distance else WHITE,true,-1,true)
	var at=origin+Vector2(board.distance,lo-board.pos.y)*scale
	draw_line(Vector2(at.x,4),Vector2(at.x,size.y-4),AMBER,1.5)
	draw_circle(at,7,INK,true,-1,true)
	draw_circle(at,5,AMBER,true,-1,true)
