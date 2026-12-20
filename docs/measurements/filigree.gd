extends SceneTree
## Original two-row scalloped inlay. Each fan joins the next row at its
## concave edge. Distances are measured in the 256-unit design space.
## Run without arguments to check the shipped tiles. Use -- --write to rebuild.
const N=256
const PATH="res://imports/Filigree/"
const CREDIT="Grove · Filigree. Original procedural material supplied for reuse in your games."
const TEAL=Color("008782")
const LAGOON=Color("03474f")
const INK=Color("061d2d")
const GOLD=Color("e8a949")
const PALE=Color("ffdb85")
var field=PackedFloat32Array()
var albedo=Image.create(N,N,false,Image.FORMAT_RGB8)
var normal=Image.create(N,N,false,Image.FORMAT_RGB8)
var orm=Image.create(N,N,false,Image.FORMAT_RGB8)

func _sample(x:float,y:float)->Array:
	# Test the upper half of the next fan. The space between it and its
	# neighbours still belongs to the previous fan.
	var row=ceili(y/64.0)
	var dy=y-row*64.0
	var dx=fposmod(x-row*64.0+64.0,128.0)-64.0
	if dx*dx+dy*dy>4096.0:
		row-=1
		dy+=64.0
		dx=fposmod(x-row*64.0+64.0,128.0)-64.0
	dx=absf(dx)
	var top=64.0-Vector2(dx,minf(dy,0)).length()
	var bottom=Vector2(64.0-dx,64.0-dy).length()-64.0
	var seam=minf(top,bottom)
	var fan=Vector2(dx,50.0-dy)
	var angle=atan2(fan.x,fan.y)
	var sector=0.207
	var phase=fposmod(angle+sector*0.5,sector)-sector*0.5
	# Major bands, a finer offset wire and rays set into the enamel.
	var edge=seam-1.34
	var wire=absf(top-6.7)-0.74
	var ray=maxf(absf(sin(phase))*fan.length()-0.73,6.42-top)
	ray=maxf(ray,17.0-fan.length())
	var glint=absf(sin(phase))*fan.length()
	var sun=absf(fan.length()-23.0)-1.6
	var gem=dx+0.325*absf(dy+11.5)
	var bezel=absf(gem-9.3)-1.27
	var jewel=gem-4.8
	var line=minf(edge,wire)
	line=minf(line,minf(maxf(ray,9.0-gem),sun))
	line=minf(line,minf(bezel,jewel))
	var metal=1.0-smoothstep(-0.26,0.27,line)
	var bank=1.0-smoothstep(-0.66,0.96,line)
	var seam_shade=1.0-smoothstep(0.2,2.8,line)
	var groove=1.0-smoothstep(0.0,1.5,absf(line-0.95))
	var u=x*TAU/256.0
	var v=y*TAU/256.0
	var ripple=0.5+0.25*sin(u*5.0+v*2.0)+0.25*sin(u*8.0-v*3.0)
	var stroke=sin(71*u+96*v+0.9*sin(u*19.0))
	var scallop=0.5-0.5*cos(phase*TAU/sector)
	var stage=clampf((fan.length()-16.0)/95.0,0,1)
	var pigment=LAGOON.lerp(TEAL,clampf(0.12+0.55*stage+0.22*scallop+0.11*ripple,0,1))
	if top<6.7 or gem<9.3:pigment=INK.lerp(LAGOON,0.26)
	if glint<0.34 and top<6.7:pigment=INK
	pigment=pigment.lerp(INK,0.51*seam_shade)
	var insert=GOLD.lerp(PALE,clampf(0.19+0.46*ripple+0.09*stroke-0.25*line,0,1))
	var color=pigment.lerp(insert,metal)
	var h=0.38*bank-0.072*groove+0.053*scallop+0.018*ripple+0.006*stroke
	var rough=lerpf(0.24+0.09*ripple,0.22+0.049*stroke,metal)+0.12*groove
	return [color,h,Color(1.0-0.34*groove,rough,metal*0.96)]

func _generate():
	var span=N-1
	field.resize(span*span)
	for y in span:
		for x in span:
			var c=Color(0,0,0,0)
			var h=0.0
			var p=Color(0,0,0,0)
			for j in 3:
				for i in 3:
					var sample=_sample((x+(i-1)/3.0)*N/span,(y+(j-1)/3.0)*N/span)
					c+=sample[0]
					h+=sample[1]
					p+=sample[2]
			albedo.set_pixel(x,y,c/9.0)
			orm.set_pixel(x,y,p/9.0)
			field[y*span+x]=h/9.0
	for y in span:
		for x in span:
			var left=field[y*span+posmod(x-1,span)]
			var right=field[y*span+(x+1)%span]
			var top=field[posmod(y-1,span)*span+x]
			var bottom=field[((y+1)%span)*span+x]
			var n=Vector3((left-right)*1.26,(bottom-top)*1.26,1).normalized()
			normal.set_pixel(x,y,Color(0.5+0.5*n.x,0.5+0.5*n.y,0.5+0.5*n.z))
	for image in [albedo,normal,orm]:
		image.blit_rect(image,Rect2i(0,0,1,span),Vector2i(span,0))
		image.blit_rect(image,Rect2i(0,0,N,1),Vector2i(0,span))

func _initialize():
	_generate()
	var write="--write" in OS.get_cmdline_user_args()
	var maps={"albedo":albedo,"normal":normal,"orm":orm}
	if write:
		DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(PATH))
		var credit=FileAccess.open(PATH+"credit.txt",FileAccess.WRITE)
		if not credit:
			quit(1)
			return
		credit.store_line(CREDIT)
		credit.close()
	var ok=FileAccess.get_file_as_string(PATH+"credit.txt").strip_edges()==CREDIT
	for key in maps:
		var path=PATH+key+".png"
		if write and maps[key].save_png(path)!=OK:ok=false
		var actual=Image.new()
		if actual.load_png_from_buffer(FileAccess.get_file_as_bytes(path))!=OK or actual.get_data()!=maps[key].get_data():ok=false
		print(key," · ",FileAccess.get_sha256(path))
	print("Filigree · ","verified" if ok else "mismatch")
	quit(int(not ok))
