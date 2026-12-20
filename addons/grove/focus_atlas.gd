@tool
extends Control
## Overviews are drawn from the routing index. No 3D object data is requested.
signal chosen(zone:String)
const INK=Color("0d171d")
const RULE=Color("314650")
const MINT=Color("8de4c1")
const SOFT=Color("a8bfc8")
const GOLD=Color("ffc67e")
var cards=[]
var hover=-1
var start=0
var rects=[]
var page_size=1
var arrows=[]
var current=""

func _ready():
	mouse_exited.connect(func():hover=-1;queue_redraw())
	clip_contents=true

func set_world(lens):
	cards.clear()
	rects.clear()
	var ids=lens.world.zones.keys()
	ids.sort()
	var lookup={}
	for id in ids:
		var card={"id":id,"title":lens.world.zones[id].name,"points":[],"pages":0,"gates":[],"count":0,"rect":Rect2()}
		lookup[id]=card
		cards.append(card)
	for page in lens.head.payloads:
		lookup[page.zone].pages+=1
	for obj in lens.world.props.values():
		var item=lookup[obj.zone]
		var pt=Vector2(obj.pos[0],obj.pos[1])
		if not item.count:item.rect=Rect2(pt,Vector2.ZERO)
		else:item.rect=item.rect.expand(pt)
		if obj.kind=="portal":item.gates.append(pt)
		elif item.points.size()<400:item.points.append(pt)
		item.count+=1
	start=0
	queue_redraw()

func focus(id:String):
	current=id
	for i in cards.size():
		if cards[i].id==id:
			start=i
			break
	queue_redraw()

func _text(at:Vector2,s:String,c:Color,px:int,width:float,align=HORIZONTAL_ALIGNMENT_LEFT):
	draw_string(ThemeDB.fallback_font,at,s,align,width,px,c)

func _draw():
	draw_rect(Rect2(Vector2.ZERO,size),INK)
	rects=[]
	arrows=[]
	if size.x<100 or size.y<100:return
	var columns=clampi(floori((size.x-18)/150.0),1,6)
	var rows=clampi(floori((size.y-53)/122.0),1,5)
	page_size=rows*columns
	start=clampi(start,0,maxi(0,cards.size()-1))
	start-=start%page_size
	var finish=mini(cards.size(),start+page_size)
	var unit=(size-Vector2(20,54))/Vector2(columns,rows)
	_text(Vector2(14,28),"ZONE ATLAS",MINT,13,size.x-150)
	_text(Vector2(0,28),"%d–%d  /  %d"%[start+1,finish,cards.size()],SOFT,13,size.x-94,HORIZONTAL_ALIGNMENT_RIGHT)
	for i in 2:
		var r=Rect2(size.x-80+i*36,8,30,27)
		arrows.append(r)
		draw_rect(r,RULE)
		var valid=(start>0 if i==0 else finish<cards.size())
		_text(r.position+Vector2(0,19),"‹" if i==0 else "›",MINT if valid else SOFT.darkened(.52),20,30,HORIZONTAL_ALIGNMENT_CENTER)
	for i in finish-start:
		var c=cards[start+i]
		var r=Rect2(Vector2(10,44)+Vector2(i%columns,floori(float(i)/columns))*unit,unit).grow(-4)
		rects.append(r)
		draw_rect(r,Color("1b3836") if c.id==current else (Color("233740") if hover==i else Color("16252c")))
		draw_rect(r,MINT if c.id==current or hover==i else RULE,false,1)
		var region=Rect2(r.position+Vector2(14,13),r.size-Vector2(28,68))
		var area=c.rect.size
		var scale_px=minf(region.size.x/maxf(1,area.x),region.size.y/maxf(1,area.y))
		if scale_px>0:
			draw_line(Vector2(region.position.x,region.get_center().y),Vector2(region.end.x,region.get_center().y),RULE)
			draw_line(Vector2(region.get_center().x,region.position.y),Vector2(region.get_center().x,region.end.y),RULE)
			var mid=c.rect.get_center()
			for pt in c.points:draw_circle(region.get_center()+(pt-mid)*scale_px,1.7,MINT,true,-1,true)
			for pt in c.gates:draw_circle(region.get_center()+(pt-mid)*scale_px,3.2,GOLD,true,-1,true)
		_text(r.position+Vector2(10,r.size.y-26),c.title,Color.WHITE,14,r.size.x-20)
		_text(r.position+Vector2(10,r.size.y-9),"%d objects  ·  %d pg"%[c.count,c.pages],SOFT,11,r.size.x-20)

func _turn(direction:int):
	if start+direction*page_size>=cards.size():return
	start=maxi(0,start+direction*page_size)
	hover=-1
	queue_redraw()

func _gui_input(e):
	if e is InputEventMouseMotion or e is InputEventMouseButton:
		var item=-1
		for i in rects.size():
			if rects[i].has_point(e.position):item=i
		if item!=hover:
			hover=item
			queue_redraw()
		mouse_default_cursor_shape=CURSOR_POINTING_HAND if item>=0 or e.position.y<40 else CURSOR_ARROW
		if e is InputEventMouseButton and e.pressed:
			if e.button_index==MOUSE_BUTTON_WHEEL_UP:_turn(-1)
			if e.button_index==MOUSE_BUTTON_WHEEL_DOWN:_turn(1)
			if e.button_index==MOUSE_BUTTON_LEFT:
				for i in arrows.size():
					if arrows[i].has_point(e.position):_turn(-1 if i==0 else 1)
				if item>=0 and start+item<cards.size():chosen.emit(cards[start+item].id)
			accept_event()
