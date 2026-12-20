@tool
extends Control
## Project precise footprints from the same camera as the mesh preview.
const Profile=preload("res://addons/grove/level_profile.gd")
var board

func _ready():
	mouse_filter=Control.MOUSE_FILTER_IGNORE
	clip_contents=true

func _process(_dt):
	if board and is_visible_in_tree():queue_redraw()

func _pixel(pt:Vector2,h:float)->Vector2:
	var stage=board.stage
	return stage.camera.unproject_position(Vector3(pt.x,h,pt.y))*size/Vector2(stage.vp.size)

func _draw():
	if not board or size.x<5 or size.y<5:return
	var stage=board.stage
	var labels=[]
	for id in board.entries if stage.plan_view else [board.selected]:
		if not board.loaded(id) or not board.matches(id):continue
		var p=board.world.props[id]
		var h=board.base(id)
		var active=id==board.selected
		var col=Profile.tint(p)
		var box=PackedVector2Array()
		var skip=false
		var slope=Profile.shape(p) in Profile.SLOPES
		var corners=Profile.corners(p)
		for i in 4:
			var y=h+(p.level.rise if slope and i>=2 else 0)
			if stage.camera.is_position_behind(Vector3(corners[i].x,y,corners[i].y)):
				skip=true
				break
			box.append(_pixel(corners[i],y))
		if skip:continue
		var center=(box[0]+box[2])*0.5
		box.append(box[0])
		draw_polyline(box,col if active else Color(col,0.64),2.3 if active else 1.1,true)
		if not stage.plan_view:continue
		if slope:
			var a=(box[0]+box[1])/2
			var b=(box[2]+box[3])/2
			var v=(b-a).normalized()
			draw_line(a,b,col,2,true)
			draw_line(b,b-v*10+v.orthogonal()*6,col,2,true)
			draw_line(b,b-v*10-v.orthogonal()*6,col,2,true)
		if p.has("level") or active:
			labels.append([center,p.name,col,active])
	var occupied=[]
	var font=get_theme_default_font()
	for active in [true,false]:
		for label in labels:
			if label[3]!=active:continue
			var span=minf(144,font.get_string_size(label[1],HORIZONTAL_ALIGNMENT_LEFT,-1,13).x+16)
			var rect=Rect2(label[0]-Vector2(span*0.5,12),Vector2(span,24))
			if occupied.any(func(r):return rect.intersects(r)):continue
			occupied.append(rect)
			draw_rect(rect,label[2] if active else Color("101c23e0"))
			draw_string(font,rect.position+Vector2(6,17),label[1],HORIZONTAL_ALIGNMENT_CENTER,span-12,13,board.host.INK if active else label[2])
