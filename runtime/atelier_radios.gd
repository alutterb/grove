@tool
extends RefCounted
## Four receiver chassis. +Z faces the operator. The shared builder fits the
## completed case, including its aerial, handle, controls and rubber feet.
const FRONT = Vector3.BACK
const FIRE = Color("ff653b")
const PHOSPHOR = Color("98ffb9")

static func size_for(form:int)->Array:
	return [[1.48,1.17,0.52],[0.88,1.37,0.46],[1.39,1.23,0.58],[1.07,1.16,0.55]][form].duplicate()

static func title(form:int)->String:
	return ["Stereo portable","Shortwave receiver","Wave monitor","Cathedral radio"][form]

static func _box(b,x,y,z,w,h,d,c,edge=0.0):
	b.box(Vector3(x,y,z),Vector3(w,h,d),c,edge if b.detail==2 else 0.0)

static func _disc(b,x,y,z,r,depth,c,n=24):
	var a=Vector3(x,y,z)
	b.rod(a,a+FRONT*depth,r,c,[8,maxi(10,int(n*0.58)),n][b.detail])

static func _stripe(b,x,y,z,length,width,color,angle):
	b.box(Vector3(x,y,z),Vector3(length,width,0.007),color,0.0,Basis(FRONT,angle))

static func _knob(b,x,y,z,r,a):
	_disc(b,x,y,z,r,0.045,b.dark)
	_disc(b,x,y,z+0.035,r*0.81,0.070,b.accent)
	if b.detail==0:return
	_disc(b,x,y,z+0.103,r*0.70,0.008,b.trim)
	var u=Vector2.from_angle(a)
	_stripe(b,x+u.x*r*0.43,y+u.y*r*0.43,z+0.115,r*0.54,r*0.125,b.light,a)
	if b.detail<2:return
	for i in 11:
		var t=PI*(0.5+(i-5)*0.127)
		var v=Vector2.from_angle(t)*r*1.15
		_stripe(b,x+v.x,y+v.y,z+0.005,r*0.13,r*0.062,b.light if i<9 else FIRE,t)

static func _tuner(b,x,y,z,w,h):
	# The red needle travels across two tracks of calibration marks.
	_box(b,x,y,z+0.012,w,h,0.036,b.accent,0.012)
	_box(b,x,y,z+0.028,w-0.043,h-0.043,0.017,b.dark,0.006)
	if b.detail==0:return
	var pale=b.light.lerp(PHOSPHOR,0.37)
	var span=w-0.095
	_box(b,x,y,z+0.039,span,0.008,0.006,pale)
	if b.detail==2:
		var marks=clampi(roundi(16.0*span),6,20)*2
		for i in marks+1:
			var step=x-span*0.5+span*i/float(marks)
			var bar=(h-0.075)*(0.29 if i%4==0 else 0.13)
			_box(b,step,y+bar*0.5+0.014,z+0.040,0.006,bar,0.005,pale)
			if i%2==0:
				_box(b,step,y-bar*0.35-0.014,z+0.040,0.008,bar*0.65,0.005,b.accent)
	var needle=x+span*(0.76*fmod(b.seed*0.618+0.32,1.0)-0.38)
	_box(b,needle,y,z+0.049,0.018,h-0.054,0.009,FIRE)

static func _speaker(b,x,y,z,r,angle):
	_disc(b,x,y,z,r,0.046,b.accent,36)
	_disc(b,x,y,z+0.034,r*0.93,0.024,b.dark,36)
	if b.detail==0:return
	_disc(b,x,y,z+0.056,r*0.73,0.007,b.dark.lightened(0.11),32)
	_disc(b,x,y,z+0.062,r*0.39,0.009,b.dark,20)
	if b.detail==2:
		b.ring(Vector3(x,y,z+0.054),FRONT,r*0.76,r*0.035,b.dark.lightened(0.21),32,5)
		b.ring(Vector3(x,y,z+0.055),FRONT,r*0.905,r*0.022,b.light,32,4)
	var rows=(5+b.seed%3) if b.detail==2 else 3
	var reach=r*0.91
	for j in range(-rows,rows+1):
		var dy=reach*float(j)/(rows+0.72)
		var half=sqrt(reach*reach-dy*dy)
		var pos=Vector3(x-dy*sin(angle),y+dy*cos(angle),z+0.082)
		var bar_color=b.trim.lerp(b.accent,0.57) if j%3 else b.accent
		b.box(pos,Vector3(2.0*half+0.019,reach*0.4/rows,0.056),bar_color,0.0,Basis(FRONT,angle))

static func _mast(b,x,y,h,lean):
	var a=Vector3(x,y-0.01,-0.115)
	var base=a+Vector3.UP*0.09
	var top=base+Vector3(lean,h,0)
	b.rod(a,base,0.059,b.dark,8,0.044)
	b.rod(base,top,0.021,b.light,8,0.013)
	if b.detail>0:
		b.rod(base,base.lerp(top,0.48),0.027,b.accent,8,0.022)
		b.rod(base.lerp(top,0.46),base.lerp(top,0.53),0.032,b.dark)
	b.ball(top,Vector3.ONE*0.068,b.accent,8,4)

static func _handle(b,y,span):
	var width=span*0.5
	for side in [-1,1]:
		var x=side*width
		_box(b,x,y+0.03,0,0.15,0.075,0.19,b.accent,0.015)
		_box(b,x,y+0.155,0,0.062,0.26,0.107,b.trim,0.012)
		if b.detail:
			_disc(b,x,y+0.035,0.090,0.024,0.013,b.dark,10)
	_box(b,0,y+0.282,0,span+0.064,0.092,0.13,b.trim,0.024)
	if b.detail:
		_box(b,0,y+0.282,0,span*0.7,0.112,0.144,b.dark,0.027)
		for side in [-1,1]:
			_box(b,side*span*0.35,y+0.282,0,0.034,0.116,0.147,b.accent,0.015)

static func _chassis(b,width,height):
	# Separate wrap, rear cover and enamel front stand proud of one another.
	var mid=0.08+height*0.5
	var w=width*0.5
	if b.detail:
		_box(b,0,mid,-0.024,width,height,0.50,b.body,0.063)
	else:
		_box(b,0,mid,-0.016,width,height,0.536,b.body)
	if b.detail:
		_box(b,0,mid,0.204,width-0.04,height-0.04,0.068,b.accent,0.027)
		_box(b,0,mid,0.238,width-0.081,height-0.081,0.028,b.body.lerp(b.light,0.12),0.012)
		_box(b,0,mid,-0.273,width-0.13,height-0.15,0.031,b.dark,0.014)
		_box(b,0,mid,-0.29,width-0.17,height-0.19,0.017,b.trim)
		for side in [-1,1]:
			_box(b,side*w,mid,-0.038,0.024,0.38,0.29,b.trim,0.011)
			for j in 5:
				_box(b,side*(w+0.013),mid+0.054*(j-2),-0.038,0.014,0.022,0.212,b.dark)
		if b.detail==2:
			for i in 12:
				_box(b,(i-5.5)*(width-0.42)/12.0,mid+0.14,-0.301,0.025,0.187,0.012,b.dark)
			_box(b,0,mid-0.15,-0.304,0.34,0.135,0.016,b.dark)
			for j in 3:
				_box(b,0,mid-0.12-0.03*j,-0.315,0.24-0.034*j,0.009,0.008,b.light)
			for corner in [-1,1]:
				for side in [-1,1]:
					var xx=side*(w-0.095)
					var yy=mid+corner*(height*0.5-0.095)
					_disc(b,xx,yy,0.251,0.02,0.009,b.dark,8)
					_stripe(b,xx,yy,0.264,0.025,0.005,b.light,xx*yy*5.0)
	for side in [-1,1]:
		_box(b,side*(w-0.18),0.047,0,0.159,0.094,0.39,b.dark,0.022)
		if b.detail:
			_box(b,side*(w-0.18),0.074,0,0.172,0.02,0.415,b.accent)

static func _buttons(b,x,y,width,n):
	var dx=width/float(n)
	_box(b,x,y,0.279,width+0.023,0.103,0.062,b.dark,0.013)
	if b.detail:
		for j in n:
			_box(b,x+dx*(j-(n-1)*0.5),y,0.317,dx*0.82,0.073,0.058,FIRE if j==b.seed%n else b.light,0.009)

static func _display(b,x,y):
	var p=Vector3(x,y,0.251)
	_disc(b,x,y,0.232,0.461,0.086,b.dark,40)
	_disc(b,x,y,0.315,0.416,0.028,b.accent,40)
	_disc(b,x,y,0.342,0.392,0.021,Color("103637"),40)
	if b.detail==0:return
	if b.detail==2:
		# Registration grid behind the trace, inside the circular bezel.
		for j in range(-4,5):
			var aa=j*0.08
			var length=2*sqrt(0.377*0.377-aa*aa)
			var grid=Color("2c675c")
			_box(b,x+aa,y,0.365,0.006,length,0.004,grid)
			_box(b,x,y+aa,0.367,length,0.006,0.004,grid)
		b.ring(p+FRONT*0.105,FRONT,0.431,0.024,b.trim,36,6)
		for i in 20:
			var a=i*TAU/20
			_stripe(b,x+cos(a)*0.41,y+sin(a)*0.41,0.349,0.024,0.009,b.light,a)
	var segments=36 if b.detail==2 else 16
	var point=Vector3.ZERO
	for i in segments+1:
		var t=float(i)/segments
		var amp=sin(PI*t)*0.177
		var v=amp*sin(t*TAU*(1.5+0.5*(b.seed%5))+b.seed%10)
		var next=Vector3(x+(t-0.5)*0.693,y+v,0.381)
		if i>0:
			var delta=next-point
			b.box((next+point)*0.5,Vector3(delta.length()+0.004,0.015,0.011),PHOSPHOR,0.0,Basis(FRONT,atan2(delta.y,delta.x)))
		point=next

static func _dial(b,x,y,z,phase):
	# Inset signal meter with a rotating needle and a red overload sector.
	_box(b,x,y,z+0.012,0.435,0.337,0.036,b.trim,0.012)
	_box(b,x,y,z+0.028,0.389,0.295,0.017,b.light,0.006)
	if not b.detail:return
	for j in (17 if b.detail==2 else 9):
		var t=j/(16.0 if b.detail==2 else 8.0)
		var a=PI*(0.76-t*0.52)
		_stripe(b,x+0.195*cos(a),y-0.103+0.195*sin(a),z+0.041,0.043 if j%4==0 else 0.022,0.009,b.dark if t<0.78 else FIRE,a)
	var sweep=PI*(0.76-phase*0.52)
	_stripe(b,x+0.1*cos(sweep),y-0.103+0.1*sin(sweep),z+0.054,0.20,0.013,FIRE,sweep)
	_disc(b,x,y-0.103,z+0.042,0.026,0.021,b.dark,12)

static func _stereo(b,phase):
	_chassis(b,2.04,1.035)
	if b.seed&4:
		for side in [-1,1]:
			_mast(b,side*0.196,1.115,0.435+phase*0.065,side*(0.332+phase*0.325))
			_box(b,side*0.638,1.15,0,0.392,0.102,0.175,b.dark,0.022)
			for j in 3:
				_box(b,side*(0.526+j*0.11),1.201,0,0.082,0.065,0.133,b.accent if j==0 else b.light,0.015)
	else:
		_handle(b,1.115,0.78+phase*0.231)
		_mast(b,-0.81,1.115,0.35+phase*0.12,0.26+phase*0.29)
	for side in [-1,1]:
		_speaker(b,side*0.604,0.578,0.225,0.345,side*phase*0.51)
		_knob(b,side*0.116,0.317,0.249,0.082,PI*(0.48+side*(phase-0.38)))
		if b.detail:
			_box(b,side*0.585,0.986,0.255,0.494,0.022,0.017,b.accent)
	if b.seed&4:_dial(b,0,0.777,0.249,phase)
	else:_tuner(b,0,0.777,0.249,0.436,0.338)
	_buttons(b,0,0.497,0.383,5)

static func _shortwave(b,phase):
	_chassis(b,1.376,1.461)
	var sign_x=-1 if b.seed&4 else 1
	_mast(b,-0.492*sign_x,1.541,0.445+0.1*phase,sign_x*(0.25+0.52*phase))
	if b.seed&4:
		for y in [0.407,1.179]:
			_box(b,-0.763,y,-0.051,0.197,0.092,0.174,b.trim,0.022)
			_disc(b,-0.793,y,0.022,0.028,0.023,b.accent,10)
		_box(b,-0.837,0.793,-0.051,0.101,0.834,0.152,b.dark,0.03)
		_box(b,-0.837,0.793,-0.051,0.122,0.495,0.167,b.trim,0.023)
	_speaker(b,-0.182*sign_x,0.603,0.225,0.401,PI*(0.5 if sign_x>0 else 0.12*phase))
	_knob(b,0.416*sign_x,0.792,0.249,0.156,0.62+phase*3.12)
	_knob(b,0.416*sign_x,0.441,0.249,0.098,-0.27+phase*2.7)
	_tuner(b,0,1.238,0.247,1.092,0.279)
	_buttons(b,0.408*sign_x,0.253,0.252,3)
	for j in 3:
		var a=Vector3(sign_x*(0.091+0.184*j),1.531,0.004)
		b.rod(a,a+Vector3.UP*0.083,0.074,b.dark,12)
		if b.detail:
			b.rod(a+Vector3.UP*0.068,a+Vector3.UP*0.119,0.067,b.accent,12)
			_box(b,a.x,1.654,0.004,0.012,0.009,0.086,b.dark)

static func _monitor(b,phase):
	_chassis(b,1.906,1.264)
	var sign_x=-1 if b.seed&4 else 1
	if b.seed&4:
		_box(b,0,1.383,-0.026,1.067,0.128,0.373,b.dark,0.029)
		var fins=7 if b.detail else 3
		for j in fins:
			var x=(j-(fins-1)*0.5)*0.934/fins
			_box(b,x,1.479,-0.026,0.558/fins,0.278-0.24*absf(x),0.271,b.trim,0.028)
			if b.detail:
				_box(b,x,1.516,-0.026,0.598/fins,0.024,0.285,b.accent)
	else:_handle(b,1.344,0.843)
	_display(b,-0.348*sign_x,0.712)
	_tuner(b,0.493*sign_x,1.016,0.25,0.566,0.292)
	_knob(b,0.358*sign_x,0.627,0.249,0.132,phase*PI)
	_knob(b,0.689*sign_x,0.627,0.249,0.104,1.16+phase*PI)
	_buttons(b,0.482*sign_x,0.352,0.54,6)
	for side in [-1,1]:
		var x=side*0.713
		var a=Vector3(x,1.32,0)
		b.rod(a,a+Vector3.UP*0.095,0.126,b.dark,12)
		b.rod(a+Vector3.UP*0.093,a+Vector3.UP*(0.205+0.084*phase),0.075,b.light,12)
		if b.detail:
			for j in 3:
				var at=a+Vector3.UP*(0.082+j*0.043)
				b.rod(at,at+Vector3.UP*0.022,0.115,b.accent if j==2 else b.trim,12)

static func _arch(b,r,z0,z1,c):
	if b.seed&4:
		# Three setbacks turn the round hood into a stepped crown.
		var widths=[2.0,1.6,1.08,0.705]
		var floors=[0.0,0.52,0.765,0.947,1.055]
		for j in 4:
			var y=0.849+r*(floors[j+1]+floors[j])*0.5
			_box(b,0,y,(z0+z1)*0.5,r*widths[j],r*(floors[j+1]-floors[j]),z1-z0,c)
		return
	# A half-round hood with a real curved return, closed at its base.
	var a=Vector3(0,0.849,z0)
	var d=Vector3(0,0.849,z1)
	var sides=[8,14,28][b.detail]
	var u=Vector3.RIGHT*r
	for i in range(1,sides+1):
		var v=Vector3(cos(PI*i/sides),sin(PI*i/sides),0)*r
		b.quad(d+u,a+u,a+v,d+v,c)
		b.tri(d,d+u,d+v,c)
		b.tri(a,a+v,a+u,c)
		u=v
	b.quad(a-Vector3.RIGHT*r,a+Vector3.RIGHT*r,d+Vector3.RIGHT*r,d-Vector3.RIGHT*r,c)

static func _cathedral(b,phase):
	_box(b,0,0.082,0,1.61,0.164,0.69,b.trim,0.037)
	_box(b,0,0.495,-0.012 if b.detail else 0.003,1.48,0.708,0.590 if b.detail else 0.62,b.body)
	_arch(b,0.74,-0.307,0.283,b.body)
	if b.detail:
		_box(b,0,0.521,0.283,1.36,0.656,0.037,b.accent)
		_box(b,0,0.524,0.300,1.294,0.65,0.025,b.trim)
		_arch(b,0.68,0.280,0.3015,b.accent)
		_arch(b,0.647,0.298,0.3125,b.trim)
		_box(b,0,0.157,0,1.56,0.054,0.642,b.accent,0.015)
		_box(b,0,0.629,-0.306,1.18,0.688,0.031,b.trim)
		for j in range(-4,5):
			_box(b,j*0.101,0.645,-0.319,0.044,0.452,0.019,b.dark,0.009)
	for side in [-1,1]:
		var x=side*0.566
		_box(b,x,0.739,0.317,0.104,0.898,0.096,b.body,0.021)
		_box(b,x,0.309,0.339,0.147,0.227,0.122,b.trim,0.021)
		_box(b,x,1.171,0.325,0.132,0.064,0.112,b.accent,0.019)
		if b.detail:
			for j in range(-1,2):
				_box(b,x+j*0.031,0.774,0.364,0.013,0.706,0.013,b.accent)
		_knob(b,side*0.378,0.331,0.3095,0.104,phase*PI+side*0.83)
	_tuner(b,0,0.339,0.305,0.475,0.191)
	_speaker(b,0,0.964,0.279,0.471,PI*0.5 if phase>0.34 else 0.0)
	if b.detail:
		for side in [-1,1]:
			_box(b,0,0.964+side*0.098,0.374,0.914,0.024,0.034,b.trim)
		_disc(b,0,0.964,0.354,0.115,0.048,b.accent,16)
		_disc(b,0,0.964,0.402,0.087,0.016,b.body,16)
		_stripe(b,0,0.964,0.421,0.081,0.081,b.light,PI*0.25)

static func build(b):
	var phase=b.rng.randf_range(0.04,0.96)
	match b.form:
		0:_stereo(b,phase)
		1:_shortwave(b,phase)
		2:_monitor(b,phase)
		3:_cathedral(b,phase)

