@tool
extends RefCounted
## A small botanical collection. Each blade is a closed, folded shell with
## an arched midrib. All three detail levels share the same growth points.
const UP = Vector3.UP
const TURN = 2.399963229728653 # golden angle

static func title(form:int)->String:
	return ["Sunburst","Lotus","Orchid","Palm"][form]

static func size_for(form:int)->Array:
	return [[0.84,0.72,0.84],[1.24,1.26,1.22],[0.91,1.18,0.83],[1.60,2.08,1.55]][form].duplicate()

static func _rad(angle:float)->Vector3:
	return Vector3(cos(angle),0,sin(angle))

static func _pot(b, h:float, r:float):
	# Turned foot, slip-coated shell, inlaid frieze, lip and recessed soil.
	var clay:Color=b.body
	var edge:Color=b.trim.lerp(b.accent,0.45)
	var dark:Color=clay.lerp(b.dark,0.45)
	var soil=Color("553b32")
	var foot:float=[0.52,0.60,0.66,0.56][b.form]
	var belly:float=[0.90,0.95,0.80,0.87][b.form]
	var n:int=[8,16,32][b.detail]
	var profile=[[foot,0.0],[foot,0.09],[foot+0.08,0.10],[belly,0.42],[0.94,0.67],[0.95,0.78],[1.0,0.84],[1.0,0.96],[0.97,1.0],[0.89,1.0],[0.87,0.90]]
	var tones=[dark,edge,dark,clay,edge,dark,clay,edge,b.light,dark]
	if b.detail==0:
		profile=[[foot,0.0],[belly,0.44],[1.0,0.85],[0.97,1.0],[0.87,0.90]]
		tones=[dark,clay,edge,dark]
	for i in n:
		var left=_rad(TAU*i/n)
		var right=_rad(TAU*((i+1)%n)/n)
		var cast=1.0 if i%2==0 else 0.92
		for j in range(profile.size()-1):
			var a=left*profile[j][0]*r+UP*profile[j][1]*h
			var c=right*profile[j+1][0]*r+UP*profile[j+1][1]*h
			var d=right*profile[j][0]*r+UP*profile[j][1]*h
			var e=left*profile[j+1][0]*r+UP*profile[j+1][1]*h
			var tone:Color=tones[j].darkened(1.0-cast)
			if b.detail==2 and j==3:
				# Contrasting diamonds are part of the same watertight shell.
				var fill=b.light if i%4<2 else b.accent
				var u=a.lerp(e,0.5)
				var v=e.lerp(c,0.5)
				var w=c.lerp(d,0.5)
				var x=d.lerp(a,0.5)
				b.tri(a,u,x,tone)
				b.tri(u,e,v,tone)
				b.tri(v,c,w,tone)
				b.tri(x,w,d,tone)
				b.quad(u,v,w,x,fill.lerp(tone,0.23))
			elif b.detail==2 and j==2:
				var mid=e.lerp(c,0.5)
				b.tri(a,e,mid,tone)
				b.tri(a,mid,d,tone)
				b.tri(d,mid,c,tone)
			elif b.detail==2 and j==4:
				var mid=a.lerp(d,0.5)
				b.tri(mid,a,e,tone)
				b.tri(mid,e,c,tone)
				b.tri(mid,c,d,tone)
			else:
				b.quad(a,e,c,d,tone)
		b.tri(Vector3.ZERO,left*foot*r,right*foot*r,b.dark)
		b.tri(UP*h*0.90,(UP*h*0.90+right*r*0.87),(UP*h*0.90+left*r*0.87),soil)
	if b.detail==2:
		for i in 11:
			var p=_rad(i*TURN)*r*(0.52+0.18*sin(i*5.0))+UP*h*0.90
			b.ball(p,Vector3(0.155,0.09,0.13)*r,soil.lerp(b.trim,0.23+0.15*sin(i)),5,3)

# Orient folded sections to the tangent of a quadratic curve. Ridged blades
# split their central fold into a contrasting vein at close range.
static func _blade(b, root:Vector3, reach:Vector3, bow:Vector3, side:Vector3, width:float, base:Color, tip:Color, fullness:float, rib:=false, small:=false):
	var steps:int=([1,2,3] if small else [2,3,5])[b.detail]
	var vein:bool=rib and b.detail==2
	var prev:Array=[]
	var cut:Color
	for i in range(1,steps+1):
		var t=float(i)/(steps+1)
		var center=root+reach*t+bow*(4.0*t*(1.0-t))
		var axis=(reach+bow*(4.0-8.0*t)).normalized()
		var normal=axis.cross(side).normalized()
		var span=axis.cross(-normal)
		var w=width*pow(sin(PI*t),fullness)
		var ridge=center+normal*w*0.21
		var cross_section=[center-span*w,ridge,center+span*w,center-normal*w*0.12]
		if vein:
			cross_section=[cross_section[0],ridge-span*w*0.065,ridge+span*w*0.065,cross_section[2],cross_section[3]]
		cut=base.lerp(tip,t)
		var bottom=cross_section.size()-1
		for k in cross_section.size():
			var l=(k+1)%cross_section.size()
			var tone:Color=cut.darkened(0.24) if k>=bottom-1 else (cut if k==0 else cut.lightened(0.075))
			if vein and k==1: tone=cut.lerp(Color("fff094"),0.54)
			if i==1: b.tri(root,cross_section[k],cross_section[l],tone)
			else: b.quad(prev[k],cross_section[k],cross_section[l],prev[l],tone)
			if i==steps: b.tri(cross_section[k],root+reach,cross_section[l],tone.lerp(tip,0.66))
		prev=cross_section

static func _rosette(b, origin:Vector3, phase:float):
	var jade:Color=Color("218d77").lerp(b.body,0.28)
	var leaves:int=b.rng.randi_range(29,37)
	b.rod(origin-UP*0.01,origin+UP*0.14,0.078,jade.darkened(0.48),8,0.026)
	for i in leaves:
		var t=float(i)/(leaves-1)
		var radial=_rad(phase+TURN*i)
		var distance=b.rng.randf_range(0.43,0.50)*(1.0-pow(t,1.7)*0.94)
		var height=0.145+0.34*t+b.rng.randf_range(-0.028,0.035)
		var leaf_base=origin+UP*t*0.12+radial*0.048*(1.0-t)
		var deep=jade.darkened(0.52-0.44*t)
		var tips=Color("b7d875").lerp(Color("73e1bb"),t)
		_blade(b,leaf_base,radial*distance+UP*height,UP*(0.032+t*0.024)-radial*0.054,UP.cross(radial),0.155-0.095*t,deep,tips,0.73,i%3==0)
	# Offset spire of coral buds.
	var lean=_rad(phase+0.2)*0.24
	var start=origin+UP*0.08
	var end=origin+lean+UP*0.67
	b.rod(start,end,0.018,jade,5+2*b.detail,0.008)
	for i in 7:
		var p=start.lerp(end,0.69+0.05*i)
		var d=_rad(i*TURN)*0.067
		var bud=Color("e44d54").lerp(Color("ffbb58"),i/7.0)
		_blade(b,p,d+UP*0.064,d*0.29,UP.cross(d).normalized(),0.046,bud,bud.lightened(0.37),0.42,false,true)

static func _bloom(b, p:Vector3, axis:Vector3, size:float, petal:Color, count:int, lotus:bool):
	var basis=axis.cross(Vector3.RIGHT).normalized()
	for i in count:
		var r=basis.rotated(axis,TAU*i/count)
		var outer:bool=i%2==0
		var lip=0.58 if outer else 0.96
		var sweep=1.0 if outer else 0.78
		var curl=axis*(-0.24 if lotus else 0.15)+r*0.085
		var reach=r*sweep+axis*(lip if lotus else 0.27)
		_blade(b,p,reach*size,curl*size,axis.cross(r),size*(0.33 if lotus else 0.51),petal.darkened(0.28),petal.lightened(0.36),0.55,false,true)
	b.ball(p+axis*size*0.18,Vector3.ONE*size*0.53,Color("f7b432"),4+2*b.detail,2+b.detail)
	if b.detail==2:
		for j in 5:
			var start=p+axis*size*0.14
			var end=start+(basis.rotated(axis,TAU*j/5.0)*0.20+axis*0.29)*size
			b.rod(start,end,size*0.046,Color("ffe185"),4,size*0.07)

static func _lotus(b, origin:Vector3, phase:float):
	var jade=Color("207c68").lerp(b.body,0.20)
	var n:int=b.rng.randi_range(13,16)
	for i in n:
		var r=_rad(phase+i*TURN)
		var height=b.rng.randf_range(0.15,0.38)
		var reach=b.rng.randf_range(0.32,0.47)
		var base=origin+r*reach*0.46+UP*height
		b.rod(origin+r*0.153-UP*0.038,base,0.012,jade,4+2*b.detail,0.008)
		_blade(b,base,r*reach*0.79+UP*(height*0.44-0.104),UP*0.066,UP.cross(r),0.14,jade.darkened(0.29),Color("98d584"),0.43,true)
	var num:int=b.rng.randi_range(3,5)
	for i in num:
		var r=_rad(phase+TAU*i/num)
		var top=origin+r*b.rng.randf_range(0.092,0.29)+UP*b.rng.randf_range(0.54,0.82)
		var bloom=Color("f04d77").lerp(Color("ff997a"),b.rng.randf_range(0.03,0.72))
		b.rod(origin+r*0.081-UP*0.038,top,0.015,jade,4+2*b.detail,0.009)
		_bloom(b,top,(UP+r*0.43).normalized(),b.rng.randf_range(0.155,0.225),bloom,10,true)

static func _orchid(b, origin:Vector3, phase:float):
	var jade=Color("235637").lerp(b.body,0.28)
	for i in 11:
		var r=_rad(phase+TURN*i)
		var spread=b.rng.randf_range(0.23,0.50)
		var tip=b.rng.randf_range(0.11,0.30)
		_blade(b,origin+r*0.059-UP*0.028,r*spread+UP*tip,UP*0.11,UP.cross(r),spread*0.24,jade,Color("9fc351"),0.47,true)
	for k in 5:
		var radial=_rad(phase+TURN*k)
		_blade(b,origin+radial*0.036-UP*0.014,radial*0.19+UP*0.35,UP*0.047-radial*0.048,UP.cross(radial),0.067,jade,Color("729d52"),0.66,true)
	for j in 2:
		var sign_x=1 if j==0 else -1
		var r=Vector3(sign_x,0,0).rotated(UP,0.35*sin(phase))
		var height=b.rng.randf_range(0.91,1.04)-j*0.24
		var tint=Color("ad358c").lerp(Color("f56150"),b.rng.randf_range(0.0,0.79))
		var p=origin+r*0.046-UP*0.018
		for i in range(1,9):
			var t=i/8.0
			var next=origin+r*(0.045+0.425*t*t)+UP*height*sin(t*1.92)
			b.rod(p.lerp(next,-0.03),next,0.014-0.005*t,jade,4+b.detail)
			if i>=4 and i<8:
				var dir=(Vector3.BACK+UP*0.36+r*(0.46 if i%2==0 else -0.46)).normalized()
				var flower=next+dir*0.072
				b.rod(next,flower,0.008,jade,4+b.detail)
				_bloom(b,flower,dir,0.121-0.009*(i-4),tint,6,false)
			p=next
		b.ball(p,Vector3(0.062,0.081,0.062),tint.lightened(0.26),4+2*b.detail,2+b.detail)

static func _palm(b, origin:Vector3, phase:float):
	var jade=Color("1b6947").lerp(b.body,0.28)
	var bark=b.trim.lerp(Color("856233"),0.46)
	var joints=[]
	for i in 7:
		var t=i/6.0
		var p=origin+UP*t*0.79+_rad(phase)*sin(PI*t)*0.078
		if i:
			var prev:Vector3=joints[-1]
			b.rod(prev.lerp(p,-0.035),p,0.079-0.023*t,bark,6+3*b.detail,0.066-0.023*t)
			if b.detail==2: b.rod(p-UP*0.022,p+UP*0.02,0.068-0.022*t,bark.darkened(0.36),12,0.086-0.022*t)
		joints.append(p)
	var n:int=b.rng.randi_range(9,11)
	for i in n:
		var t=float(i)/n
		var r=_rad(phase+TURN*i)
		var side=UP.cross(r)
		var end=r*b.rng.randf_range(0.66,0.84)*(1.0-t*0.69)+UP*(-0.17+0.96*t)
		var root:Vector3=joints[-1]
		var arch=UP*(0.29-t*0.12)
		var p=root
		var pairs:int=[3,4,6][b.detail]
		for j in range(1,pairs+1):
			var u=float(j)/(pairs+1)
			var next=root+end*u+arch*(4.0*u*(1.0-u))
			b.rod(p,next,0.014-0.008*u,jade.lightened(0.12),4+b.detail)
			for sign_x in [1.0,-1.0]:
				var length_factor=1.06-0.43*u
				var reach=(r*0.17+side*sign_x*(0.235-0.033*t)+UP*(0.05+0.095*t-0.34*u))*length_factor
				var width:float=[0.115,0.087,0.065][b.detail]
				_blade(b,next,reach,UP*0.039,UP.cross(reach).normalized(),width*length_factor,jade.darkened(0.32-t*0.18),Color("85c96b"),0.86,false,true)
			p=next
		_blade(b,p,root+end-p+r*0.094,UP*0.025,side,0.064,jade,Color("b4d86b"),0.69,false,true)

static func build(b):
	var h:float=[0.30,0.43,0.40,0.55][b.form]
	var r:float=[0.33,0.39,0.25,0.34][b.form]
	var origin=UP*h*0.896
	var phase:float=b.rng.randf_range(0.0,TAU)
	_pot(b,h,r)
	match b.form:
		0: _rosette(b,origin,phase)
		1: _lotus(b,origin,phase)
		2: _orchid(b,origin,phase)
		3: _palm(b,origin,phase)
