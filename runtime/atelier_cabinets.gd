@tool
extends RefCounted
## Joinery is built around a shadowed carcass. Rails and panels sit proud of it,
## leaving real recesses between adjacent drawers and between the two leaves.
## All fittings face +Z. The common builder fits the resulting bounds.

static func title(form:int)->String:
	return ["Sunburst armoire","Card catalogue","Travelling trunk","Book cabinet"][form]

static func size_for(form:int)->Array:
	return [[1.36,2.12,0.75],[1.52,1.28,0.65],[1.42,0.91,0.77],[1.58,1.86,0.62]][form]

static func _box(b,x,y,z,w,h,d,c,bevel=0.0):
	b.box(Vector3(x,y,z),Vector3(w,h,d),c,bevel if b.detail==2 else 0.0)

static func _frame(b,x,y,z,w,h,rail,c):
	for side in [-1,1]:
		_box(b,x+side*(w-rail)*0.5,y,z,rail,h,0.012,c)
		_box(b,x,y+side*(h-rail)*0.5,z,w-2*rail,rail,0.012,c)

# Individual drawer face. A stepped reveal, enclosed label and hanging pull
# separate the broad lacquer field from bright edges at close range.
static func _drawer(b,c,x,y,w,h,tone):
	_box(b,x,y,0.248,w,h,0.044,tone,0.007)
	if b.detail>0:
		_box(b,x,y,0.272,w-0.027,h-0.028,0.01,c.wood)
	if b.detail==2:
		_frame(b,x,y,0.278,w-0.036,h-0.037,0.007,c.rim)
		_box(b,x,y+0.028,0.281,0.11,0.03,0.012,c.metal)
		_box(b,x,y+0.028,0.288,0.093,0.019,0.006,c.paper)
		_box(b,x,y+0.028,0.292,0.052,0.004,0.003,c.deep)
	if c.boss:
		var pivot=Vector3(x,y-0.014,0.27)
		b.rod(pivot,pivot+Vector3.BACK*0.032,0.015,c.deep,6)
		b.rod(pivot+Vector3.BACK*0.025,pivot+Vector3.BACK*0.053,0.023,c.metal,8 if b.detail else 5,0.018)
		return
	var bar=clampf(w*c.bar,0.08,0.24)
	if b.detail>0:
		for side in [-1,1]:
			_box(b,x+side*bar*0.41,y-0.014,0.292,0.021,0.024,0.034,c.deep)
	_box(b,x,y-0.014,0.312 if b.detail else 0.295,bar,0.02,0.022 if b.detail else 0.056,c.metal,0.004)

static func _feet(b,c,height):
	for x in [-1,1]:
		for z in [-1,1]:
			var start=Vector3(x*c.splay,0,z*0.197)
			var end=Vector3(x*0.381,height,z*0.181)
			b.rod(start,end,0.035,c.deep,6 if b.detail else 4,0.052)
			if b.detail:
				b.rod(start,start.lerp(end,0.24),0.036,c.metal,8,0.041)
			if b.detail==2:
				_box(b,end.x,height-0.012,end.z,0.115,0.037,0.114,c.rim,0.008)
	_box(b,0,height,0,0.952,0.056,0.539,c.rim,0.009)
	if b.detail:
		_box(b,0,height+0.029,0,0.931,0.012,0.531,c.metal)

static func _case(b,c,lower,upper,open):
	var mid=(lower+upper)*0.5
	var h=upper-lower
	if open:
		_box(b,0,mid,-0.21,0.87,h,0.04,c.deep)
		_box(b,0,lower+0.095,0,0.86,0.19,0.46,c.deep)
	else:
		_box(b,0,mid,0,0.87,h,0.46,c.deep)
	for signum in [-1,1]:
		_box(b,signum*0.432,mid,0,0.046,h,0.538,c.rim,0.006)
		if b.detail:
			_box(b,signum*0.455,mid,0,0.012,h-0.09,0.397,c.wood)
			_box(b,signum*0.436,mid,0.268,0.009,h-0.073,0.009,c.metal)
		if b.detail==2:
			for side in [-1,1]:
				_box(b,signum*0.46,mid,side*0.202,0.01,h-0.066,0.014,c.rim)
				_box(b,signum*0.46,mid+side*(h*0.5-0.04),0,0.01,0.016,0.39,c.rim)
			for plank in range(-2,3):
				_box(b,signum*0.462,mid,0.07*plank,0.006,h-0.11,0.062,c.wood.lightened(absf(plank)*0.045))
	_box(b,0,upper+0.003,0,0.934,0.044,0.55,c.rim)
	_box(b,0,upper+0.044,0,1,0.054,0.593,c.wood,0.009)
	if b.detail:
		_box(b,0,upper+0.018,0,0.966,0.012,0.564,c.metal)
	if b.detail==2:
		for board in range(6):
			_box(b,0,upper+0.072,(board-2.5)*0.087,0.924,0.007,0.083,c.wood.lightened((board%3)*0.035))

static func _doors(b,c,base,ceiling):
	var y=(base+ceiling)*0.5
	var h=ceiling-base-0.053
	var rays=b.rng.randi_range(5,9)
	for side in [-1,1]:
		var x=side*0.204
		_box(b,x,y,0.248,0.4,h,0.043,c.wood,0.006)
		_box(b,x,y,0.272,0.333,h-0.064,0.013,c.paint)
		if b.detail:
			_frame(b,x,y,0.282,0.345,h-0.05,0.012,c.rim)
			for sy in [-1,1]:
				_box(b,side*0.4,y+h*0.336*sy,0.273,0.051,0.025,0.014,c.metal)
				b.rod(Vector3(side*0.405,y+h*0.336*sy-0.026,0.278),Vector3(side*0.405,y+h*0.336*sy+0.026,0.278),0.012,c.metal,6)
			for n in range(rays):
				var angle=lerpf(-1.25,1.25,n/float(rays-1))
				var a=Vector3(x,y,0.28)
				for sy in [-1,1]:
					var outer=a+Vector3(sin(angle)*0.14,sy*cos(angle)*(h*0.44-0.031),0)
					b.rod(a.lerp(outer,0.185),outer,0.0045,c.metal,4,0.002)
			if b.detail==2:
				_frame(b,x,y,0.281,0.303,h-0.095,0.005,c.metal)
				b.ring(Vector3(x,y,0.293),Vector3.BACK,0.064,0.007,c.paper,18,5)
				for sy in [-1,1]:
					b.box(Vector3(x,y+sy*(h*0.415-0.014),0.281),Vector3(0.033,0.033,0.009),c.metal,0,Basis(Vector3.BACK,PI/4))
				b.rod(Vector3(x,y,0.292),Vector3(x,y,0.3),0.023,c.rim,8,0.02)
				b.rod(Vector3(x,y,0.299),Vector3(x,y,0.307),0.015,c.paper,8,0.01)
		b.rod(Vector3(x,y,0.276),Vector3(x,y,0.294),0.05,c.metal,14 if b.detail else 6,0.039)
		_box(b,side*0.041,y-0.036,0.287,0.016,0.133,0.023,c.deep)
		_box(b,side*0.041,y-0.036,0.31,0.015,0.101,0.03,c.metal,0.005)
	# A stepped pediment breaks up the rectilinear silhouette.
	for i in range(c.crown):
		_box(b,0,ceiling+0.087+0.031*i,0,0.82-i*0.173,0.033,0.42-i*0.04,c.rim if i%2==0 else c.wood,0.005)
	if b.detail:
		_box(b,0,ceiling+0.086,0.213,0.74,0.007,0.01,c.metal)

static func _catalogue(b,c,base,ceiling):
	var cols=b.rng.randi_range(2,3)
	var rows=b.rng.randi_range(3,4)
	var w=0.814/cols
	var h=(ceiling-base-0.062)/rows
	for row in range(rows):
		for col in range(cols):
			var tone=c.paint.lightened(b.rng.randf_range(0,0.135))
			_drawer(b,c,(col-(cols-1)*0.5)*w,base+0.038+(row+0.5)*h,w-0.009,h-0.009,tone)

static func _library(b,c,base,ceiling):
	var lower=base+0.194
	var cols=b.rng.randi_range(2,3)
	var rows=b.rng.randi_range(2,3)
	var w=0.813/cols
	var h=(ceiling-0.015-lower)/rows
	for col in range(cols):
		_drawer(b,c,(col-(cols-1)*0.5)*w,base+0.109,w-0.01,0.134,c.paint)
	var inks=[c.metal,c.paint,c.paper,c.rim,c.paint.darkened(0.32),c.paint.lightened(0.27)]
	for row in range(rows):
		var plank=lower+h*row
		_box(b,0,plank,0.02,0.84,0.034,0.499,c.wood,0.005)
		if b.detail:
			_box(b,0,plank,0.27,0.806,0.009,0.01,c.metal)
		var x=-0.401
		var count=b.rng.randi_range(6,9)
		var gap=b.rng.randi_range(1,count-1)
		for i in range(count):
			var bw=b.rng.randf_range(0.043,0.072)
			var bh=b.rng.randf_range(0.61,0.95)*(h-0.04)
			var z=b.rng.randf_range(0.158,0.233)
			var tone=inks[b.rng.randi_range(0,inks.size()-1)]
			if i==gap:
				var end=0.402-(count-i)*0.076
				var length=minf(end-x-0.024,0.214)
				if length>0.11:
					var volumes=b.rng.randi_range(2,4)
					for j in range(volumes):
						var spine=inks[(row+cols+j)%inks.size()]
						var middle=(x+end)*0.5+b.rng.randf_range(-0.01,0.01)
						var sy=plank+0.033+j*0.034
						_box(b,middle,sy,0.043,length,0.034,0.254,spine,0.002)
						if b.detail:
							_box(b,middle,sy,0.17,length-0.014,0.023,0.007,c.paper)
				x=end
			var xc=x+bw*0.5
			var y=plank+0.016
			_box(b,xc,y+bh*0.5,z-0.135,bw,bh,0.27,tone,0.003)
			if b.detail:
				_box(b,xc,y+bh-0.004,z-0.146,bw-0.012,0.01,0.236,c.paper)
				_box(b,xc,y+bh*0.75,z,bw-0.006,0.011,0.01,c.metal)
			if b.detail==2:
				_box(b,xc,y+bh*0.22,z,bw-0.006,0.007,0.01,c.rim)
				_box(b,xc,y+bh*0.56,z,bw*0.4,bh*0.14,0.01,c.paper)
			x+=bw+0.003

static func _trunk(b,c,base):
	var spring=b.rng.randf_range(0.639,0.714)
	var radius=0.261
	var height=spring-base
	var y=(spring+base)*0.5
	var boards=b.rng.randi_range(3,5)
	var band=b.rng.randf_range(0.224,0.33)
	_box(b,0,y,0,0.92,height,0.489,c.deep)
	for n in range(boards):
		var step=(height-0.073)/boards
		var tone=c.wood.lightened(b.rng.randf_range(0,0.115))
		_box(b,0,base+0.029+step*(n+0.5),0,0.93,step-0.006,0.513,tone,0.006)
	_box(b,0,spring-0.018,0,0.97,0.05,0.54,c.rim,0.008)
	if b.detail:
		_box(b,0,spring-0.051,0,0.947,0.018,0.531,c.metal)
	# Barrel lid, with an actual curved shell and separate binding straps.
	var segments=[6,10,16][b.detail]
	var center=Vector3(0,spring+0.004,0)
	var half=Vector3(0.459,0,0)
	b.quad(center-half-Vector3.BACK*radius,center+half-Vector3.BACK*radius,
		center+half+Vector3.BACK*radius,center-half+Vector3.BACK*radius,c.deep)
	var delta=PI/segments
	var cap=b.rng.randf_range(0.85,0.99)
	for i in range(segments):
		var a=delta*i-PI*0.5
		var lo=center+Vector3(0,cos(a)*cap,sin(a))*radius
		var hi=center+Vector3(0,cos(a+delta)*cap,sin(a+delta))*radius
		var slope=hi-lo
		var axis=Basis(Vector3.RIGHT,atan2(-slope.y,slope.z))
		b.quad(lo-half,hi-half,hi+half,lo+half,c.deep)
		b.tri(center+half,lo+half,hi+half,c.rim)
		b.tri(center-half,hi-half,lo-half,c.rim)
		var mid=(lo+hi)*0.5
		b.box(mid,Vector3(0.933,0.017,slope.length()*0.93),c.paint.lightened((i%3)*0.037),0,axis)
		for side in [-1,1]:
			b.box(mid+Vector3(side*band,0,0)+axis.y*0.013,Vector3(0.063,0.018,slope.length()*1.09),c.rim,0,axis)
			if b.detail==2:
				b.box(mid+Vector3(side*band,0,0)+axis.y*0.023,Vector3(0.014,0.006,slope.length()*1.11),c.metal,0,axis)
	for side in [-1,1]:
		_box(b,side*0.512,y+0.012,0,0.024,0.035,0.232,c.deep,0.007)
		for z in [-1,1]:
			_box(b,side*0.484,y+0.012,z*0.097,0.056,0.039,0.041,c.metal)
		_box(b,side*band,y,0,0.063,height,0.563,c.rim)
		if b.detail:
			_box(b,side*band,y,0,0.014,height,0.572,c.metal)
			_box(b,side*0.462,y,0,0.039,height+0.014,0.528,c.rim)
			for edge in [-1,1]:
				_box(b,side*0.432,base+0.076,edge*0.264,0.098,0.084,0.021,c.metal)
				_box(b,side*0.482,base+0.076,edge*0.219,0.026,0.084,0.111,c.metal)
				if b.detail==2:
					_box(b,side*0.456,base+0.055,edge*0.269,0.044,0.075,0.022,c.rim)
					_box(b,side*0.482,y,edge*0.218,0.019,height-0.12,0.032,c.metal)
		if b.detail==2:
			for t in [0.14,0.34,0.72,0.91]:
				var rivet=Vector3(side*band,base+height*t,0.286)
				b.rod(rivet,rivet+Vector3.BACK*0.011,0.016,c.paper,8,0.009)
			var point=Vector3(side*0.459,spring+0.053,0)
			b.rod(point,point+Vector3.RIGHT*side*0.021,0.049,c.metal,8,0.032)
	_box(b,0,spring-0.039,0.272,0.138,0.255,0.045,c.deep,0.012)
	_box(b,0,spring-0.022,0.3,0.103,0.192,0.032,c.metal,0.009)
	if b.detail:
		b.rod(Vector3(0,spring,0.314),Vector3(0,spring,0.323),0.021,c.deep,8)
		_box(b,0,spring-0.029,0.32,0.019,0.051,0.009,c.deep)

static func build(b):
	var c={
		"deep":b.dark,"rim":b.trim.darkened(0.37),"metal":b.accent,"paper":b.light,
		"wood":b.trim.lerp(b.body,0.14),"paint":b.body,
		"splay":b.rng.randf_range(0.358,0.443),"bar":b.rng.randf_range(0.32,0.51),
		"crown":b.rng.randi_range(2,4),"boss":b.rng.randi_range(0,1)==1
	}
	var base=b.rng.randf_range(0.081,0.139)
	_feet(b,c,base)
	if b.form==2:
		_trunk(b,c,base)
		return
	var ceiling=0.842 if b.form==0 else 0.927
	_case(b,c,base,ceiling,b.form==3)
	match b.form:
		0: _doors(b,c,base,ceiling)
		1: _catalogue(b,c,base,ceiling)
		3: _library(b,c,base,ceiling)
