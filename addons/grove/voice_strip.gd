@tool
extends Control
## Shared audio and articulation ruler. Coordinates are in the final PCM timeline.
signal scrub(seconds:float)
const Phones=preload("res://runtime/phonemes.gd")
const MINT=Color("8ae3c2")
const FAINT=Color("7395a3")
const GOLD=Color("ffc787")
const INK=Color("0f191f")
var length_seconds:=0.0
var cursor:=0.0
var peaks:=PackedFloat32Array()
var events=[]
var dragging:=false

func load_audio(stream):
	length_seconds=stream.duration()
	events=stream.cues()
	peaks=stream.waveform(1400)
	mouse_default_cursor_shape=Control.CURSOR_POINTING_HAND if length_seconds else Control.CURSOR_ARROW
	custom_minimum_size.y=104
	cursor=0
	queue_redraw()

func _gui_input(event):
	if length_seconds<=0: return
	if event is InputEventMouseButton and event.button_index==MOUSE_BUTTON_LEFT:
		dragging=event.pressed
	elif not (event is InputEventMouseMotion and dragging): return
	scrub.emit(length_seconds*clampf(event.position.x/maxf(size.x,1),0,1))
	accept_event()

func _draw():
	var width=maxf(1,size.x)
	draw_rect(Rect2(Vector2.ZERO,size),INK)
	if not length_seconds:
		draw_string(get_theme_default_font(),Vector2(18,58),"No audio on this line",HORIZONTAL_ALIGNMENT_LEFT,-1,16,FAINT)
		return
	var at=width*cursor/length_seconds
	var baseline=0.42*size.y
	var extent=0.235*size.y
	var n=clampi(floori(width/2.5),1,peaks.size())
	for i in n:
		var x=width*i/n
		var h=maxf(1.0,extent*minf(1.0,1.3*peaks[floori(float(i)*peaks.size()/n)]))
		draw_rect(Rect2(x,baseline-h,1.8,2*h),MINT if x<at else FAINT)
	var ticks=maxi(1,floori(width/100))
	var step=maxf(0.25,ceilf(length_seconds/ticks*4)/4)
	var f=get_theme_default_font()
	for i in ceili(length_seconds/step):
		var x=i*step*width/length_seconds
		if x+44>width: break
		draw_string(f,Vector2(x+4,14),"%.2f"%[i*step],HORIZONTAL_ALIGNMENT_LEFT,-1,11,FAINT)
	var prev=0.0
	var row=0.705*size.y
	var frame=floori(cursor*Phones.RATE+1e-8)
	for item in events:
		var end=width*item[0]/(Phones.RATE*length_seconds)
		var active=frame<item[0] and at>=prev
		var span=end-prev
		draw_rect(Rect2(prev,row,maxf(0.3,span-1),size.y-row),GOLD if active else Color("213b42") if item[1]!="pau" else Color("17282e"))
		var tag=item[1].to_upper() if item[1]!="pau" else "·"
		if span>f.get_string_size(tag,HORIZONTAL_ALIGNMENT_LEFT,-1,12).x+4:
			draw_string(f,Vector2(prev,row+0.19*size.y),tag,HORIZONTAL_ALIGNMENT_CENTER,span,12,INK if active else MINT)
		prev=end
	draw_line(Vector2(at,0),Vector2(at,row),GOLD,2)
	draw_circle(Vector2(at,5),4,GOLD)
