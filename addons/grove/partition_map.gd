@tool
extends Control
## A spatial index of authored cells, independent of the current 3D mounts.
signal chosen(cell:Vector2i)
const PAPER=Color("101a20")
const RULE=Color("2b3c45")
const MINT=Color("87e4c2")
const GOLD=Color("ffc979")
const SOFT=Color("9cb2bd")
const WHITE=Color("ecf5f4")
const NONE=Vector2i(10000,10000)
var cells={}
var low:Vector2i
var high:Vector2i
var edge:int
var title:String
var origin:Vector2
var step:float
var spawn=null
var selected=NONE
var hover=NONE
var objects=[]
var gates=[]

func _ready():
	mouse_filter=Control.MOUSE_FILTER_STOP
	mouse_exited.connect(func(): hover=NONE;queue_redraw())
	clip_contents=true

func display(world:Dictionary,zone:String,entries:Array,focus:Dictionary):
	cells.clear()
	objects.clear()
	gates.clear()
	selected=NONE
	hover=NONE
	title=world.zones[zone].name
	edge=int(world.partition.get("size",32))
	spawn=Vector2(world.spawn[0],world.spawn[1])/edge if zone==world.start else null
	low=Vector2i(spawn.floor()) if spawn!=null else Vector2i.ZERO
	high=low
	var first=spawn==null
	for item in entries:
		if item.zone!=zone:continue
		var key=Vector2i(item.x,item.z)
		var row=cells.get_or_add(key,{"bytes":0,"count":0,"pages":0})
		row.bytes+=int(item.bytes)
		row.count+=int(item.count)
		row.pages+=1
		if first:
			low=key
			high=key
			first=false
		else:
			low=low.min(key)
			high=high.max(key)
	for id in world.props:
		var p=world.props[id]
		if p.zone!=zone:continue
		var pos=Vector2(p.pos[0],p.pos[1])/edge
		if p.kind=="portal": gates.append(pos)
		else: objects.append(pos)
		if focus.get("table")=="props" and focus.get("id")==id:selected=Vector2i(pos.floor())
	show()
	queue_redraw()

func _key(pos:Vector2)->Vector2i:
	if step<=0:return NONE
	var key=Vector2i(((pos-origin)/step).floor())+low
	return key if cells.has(key) else NONE

func _gui_input(event):
	if event is InputEventMouseMotion:
		hover=_key(event.position)
		mouse_default_cursor_shape=Control.CURSOR_POINTING_HAND if hover!=NONE else Control.CURSOR_ARROW
		queue_redraw()
	if event is InputEventMouseButton and event.button_index==MOUSE_BUTTON_LEFT and event.pressed:
		var key=_key(event.position)
		if key!=NONE:chosen.emit(key)
	accept_event()

func _label(p:Vector2,value:String,color:Color=WHITE,px:int=13,w:float=-1,align=HORIZONTAL_ALIGNMENT_LEFT):
	draw_string(ThemeDB.fallback_font,p,value,align,w,px,color)

func _draw():
	draw_rect(Rect2(Vector2.ZERO,size),PAPER)
	if size.x<100 or size.y<110:return
	var span=Vector2(high-low+Vector2i.ONE)
	var board=Vector2(size.x-72,size.y-112)
	step=minf(124.0,minf(board.x/span.x,board.y/span.y))
	if step<=0:return
	origin=((size-span*step)*0.5+Vector2(0,4)).round()
	_label(Vector2(18,26),title+"    /    "+str(edge)+" m cells",WHITE,15,size.x-94)
	_label(Vector2(size.x-60,26),"N  ↑",MINT,14)
	draw_line(Vector2(16,38),Vector2(size.x-16,38),RULE)
	for i in int(span.x)+1:
		var point=origin+Vector2(i*step,0)
		draw_line(point,point+Vector2(0,span.y*step),RULE)
		if step>=28 and i<span.x:_label(point+Vector2(0,-6),str(low.x+i),SOFT,11,step,HORIZONTAL_ALIGNMENT_CENTER)
	for i in int(span.y)+1:
		var point=origin+Vector2(0,i*step)
		draw_line(point,point+Vector2(span.x*step,0),RULE)
		if step>=24 and i<span.y:_label(point+Vector2(-35,step*0.5+4),str(low.y+i),SOFT,11,27,HORIZONTAL_ALIGNMENT_RIGHT)
	for key in cells:
		var rect=Rect2(origin+Vector2(key-low)*step,Vector2.ONE*step).grow(-minf(1.5,step*.12))
		var color=Color("204a46").lerp(Color("33896a"),minf(1.0,log(cells[key].count+1.0)/4))
		if key==hover:color=color.lightened(.16)
		draw_rect(rect,color)
		if key==selected or key==hover: draw_rect(rect,GOLD if key==selected else MINT,false,2)
	if step>=8:
		for pos in objects:
			draw_circle(origin+(pos-Vector2(low))*step,clampf(step*.04,1.35,3.6),MINT)
		for pos in gates:
			var g=origin+(pos-Vector2(low))*step
			draw_colored_polygon(PackedVector2Array([g+Vector2.UP*6,g+Vector2.RIGHT*6,g+Vector2.DOWN*6,g+Vector2.LEFT*6]),GOLD)
	if spawn!=null:
		var point=origin+(spawn-Vector2(low))*step
		draw_circle(point,5,WHITE)
		draw_circle(point,8,WHITE,false,1.5,true)
	var caption="Select a cell to inspect     ·     White  Start     ·     Gold  Portal"
	if hover!=NONE:
		var stats=cells[hover]
		caption="Cell %s    /    %d objects   ·   %d pages   ·   %.1f KiB"%[hover,stats.count,stats.pages,stats.bytes/1024.0]
	if not cells:caption="Add an object to put this zone on the map."
	_label(Vector2(18,size.y-14),caption,SOFT,12,size.x-34)
