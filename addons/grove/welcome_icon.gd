@tool
extends Control
## Small vector symbols used by the Studio guide. Sized in logical UI pixels.
var symbol:String
var ink:Color

func _init(key:String,tint:Color,width:float=22):
	symbol=key
	ink=tint
	custom_minimum_size=Vector2.ONE*width
	mouse_filter=MOUSE_FILTER_IGNORE

func _line(coords:Array):
	var pts=PackedVector2Array()
	for i in range(0,coords.size()-1,2):
		pts.append(Vector2(coords[i],coords[i+1]))
	draw_polyline(pts,ink,1.8,true)

func _arc(x:float,y:float,radius:float,a:float=0,b:float=360):
	draw_arc(Vector2(x,y),radius,deg_to_rad(a),deg_to_rad(b),42,ink,1.8,true)

func _draw():
	var scale_factor=minf(size.x,size.y)/24.0
	draw_set_transform(size/2-Vector2.ONE*12*scale_factor,0,Vector2.ONE*scale_factor)
	match symbol:
		"grove":
			# Folded leaves with a vein of negative space.
			draw_colored_polygon(PackedVector2Array([Vector2(11,1),Vector2(23,1),Vector2(23,6),Vector2(14,15),Vector2(14,10),Vector2(19,5),Vector2(12,5),Vector2(8,9),Vector2(5,7)]),ink)
			draw_colored_polygon(PackedVector2Array([Vector2(1,8),Vector2(8,11),Vector2(12,15),Vector2(12,22),Vector2(5,19),Vector2(1,15)]),Color("d1f8cc"))
			draw_colored_polygon(PackedVector2Array([Vector2(14,18),Vector2(22,10),Vector2(22,16),Vector2(16,22),Vector2(14,22)]),ink)
		"ai":
			_line([10,4,12.2,10.6,19,13,12.2,15.4,10,22,7.8,15.4,1,13,7.8,10.6,10,4])
			_line([19,1,19,8])
			_line([15.5,4.5,22.5,4.5])
		"backups":
			_arc(12,12,9,207,501)
			_line([3,3,3,9,9,9])
			_line([12,6.7,12,12,16,15])
		"export":
			_line([3,13,3,21,21,21,21,13])
			_line([12,16,12,3])
			_line([6,9,12,3,18,9])
		"docs":
			_line([12,6,8,4,2,4,2,18,8,18,12,20,16,18,22,18,22,4,16,4,12,6,12,20])
		"support":
			_arc(12,12,9.5)
			_arc(12,12,4.25)
			for p in [Vector2(1,1),Vector2(-1,-1),Vector2(1,-1),Vector2(-1,1)]:
				draw_line(Vector2(12,12)+p*3,Vector2(12,12)+p*6.5,ink,1.8,true)
		"done":
			draw_circle(Vector2(12,12),11,ink,true,-1,true)
			draw_polyline(PackedVector2Array([Vector2(6.5,12),Vector2(10.5,16),Vector2(17.5,8)]),Color("13332c"),2.25,true)
		_:
			_arc(12,12,10.1)
			var font=ThemeDB.fallback_font
			draw_string(font,Vector2(0,17),symbol,HORIZONTAL_ALIGNMENT_CENTER,24,14,ink)
