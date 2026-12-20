extends SceneTree
## Analytic sweeps on cold partition records and real generated shape dimensions.
const State=preload("res://runtime/state.gd")
const Nav=preload("res://runtime/navigation.gd")
const Store=preload("res://addons/grove/workspace.gd")
const Parts=preload("res://runtime/partitions.gd")
const Art=preload("res://runtime/art.gd")
const Atelier=preload("res://runtime/atelier.gd")
const Terrain=preload("res://runtime/terrain.gd")
const Sweep=preload("res://runtime/floor_clearance.gd")
var state=State.new()
var nav=Nav.new()
var sweep=Sweep.new()
var checks=0
var failures=0

func check(ok:bool,label:String):
	checks+=1
	if not ok:
		failures+=1
		if failures<9:push_error(label)

func prop(kind:String,pos:Vector2,y:float,yaw=0.0)->Dictionary:
	return {"kind":kind,"zone":"main","name":"Fixture","pos":[pos.x,pos.y],"elevation":y,"yaw":yaw}

func piece(shape:String,pos:Vector2,y:float,yaw=0.0)->Dictionary:
	var p=prop("level",pos,y,yaw)
	p.level={"shape":shape,"width":6,"depth":8,"rise":4}
	return p

func prepare(records:Array,margin=0.45,terrain={}):
	var w=Store.blank()
	w.simulation={"clearance":margin}
	if terrain:w.zones.main.terrain=terrain
	for i in records.size():w.props["p"+str(i)]=Parts.project_prop(records[i])
	state.reset(w)
	nav.setup(state)
	sweep.setup(state,nav)

func ray(a:Vector2,y:float,b:Vector2,h:float)->bool:
	return sweep.clear("main",a,y,b,h)

func shapes():
	# The dimensions must still agree if the procedural art changes.
	var art=Art.new()
	for kind in Nav.SIZE:
		var p=prop(kind,Vector2.ZERO,4)
		var model=art.prop(p)
		var collider=model.find_children("*","CollisionShape3D",true,false)[0]
		var size=collider.shape.size
		check(absf(size.y-Sweep.HEIGHTS[kind])<0.0001 and Vector2(size.x,size.z).is_equal_approx(Nav.SIZE[kind]),"Size of "+kind)
		model.free()
		p.scale=1.3
		prepare([p])
		for y in [0.0,2.1,4.0,4.0+size.y*1.3-0.1,4.0+size.y*1.3+0.1]:
			check(ray(Vector2(-6,0),y,Vector2(6,0),y)==(y<2.2 or y>4+size.y*1.3),"Vertical extent of "+kind)
	var pickup=prop("pickup",Vector2.ZERO,4)
	pickup.item="lamp"
	prepare([pickup])
	check(ray(Vector2.ZERO,4,Vector2.ZERO,4),"Pickup has no solid collider")
	var wall=prop("wall",Vector2(1,-2),4,23)
	prepare([wall])
	var a=Vector2(1,5)
	var b=Vector2(1,-8)
	check(not ray(a,4,b,4),"Yawed wall blocks")
	var corners=sweep.corners("main",a,4,b,4)
	check(corners.size()==4,"Four potential detours")
	for c in corners:check(ray(c,4,c,4),"Candidates are beyond clearance")
	check(not sweep.corners("main",a,0,b,0),"Other floors do not generate detours")
	prepare([prop("tower",Vector2.ZERO,0)])
	check(ray(Vector2(-8,0),0,Vector2(8,0),10),"Travel reaches sufficient headroom before reaching tower")
	check(not ray(Vector2(-8,0),0,Vector2(8,0),8),"Ascending diagonal hits obstacle at first edge")
	check(not ray(Vector2(8,0),8,Vector2(-8,0),0),"Descending diagonal hits obstacle at last edge")

func floors():
	for angle in [0,23,90,138,-16,180,-90,270]:
		var right=Vector2.from_angle(-deg_to_rad(angle))
		var down=Vector2(-right.y,right.x)
		var mid=Vector2(-8.25,8.75)
		var room=piece("room",mid,4,angle)
		room.level.doors=["front"]
		prepare([room])
		check(ray(mid,4,mid+down*7,4),"Enter rotated room")
		check(not ray(mid,4,mid-down*7,4),"Closed back")
		check(not ray(mid,4,mid+right*6,4),"Closed side")
		check(not ray(mid,5,mid+down*7,5),"Upper lintel")
		check(ray(mid,0,mid+right*6,0),"Below suspended room")
		check(ray(mid,8,mid+right*6,8),"Above room")
		check(not ray(mid,6.4,mid,6.4),"Overhead roof")
		room.level.roof=false
		prepare([room])
		check(ray(mid,6.4,mid,6.4),"Roof removed")
		var stairs=piece("stairs",mid,0,angle)
		var landing=piece("deck",mid-down*8,4,angle)
		prepare([stairs,landing])
		check(ray(mid+down*6,0,mid+down*4,0),"Ramp seam, bottom")
		check(ray(mid+down*4,0,mid-down*4,4),"Ramp ascent")
		check(ray(mid-down*4,4,mid+down*4,0),"Ramp descent")
		check(ray(mid-down*4,4,mid-down*8,4),"Ramp seam, top")
		check(not ray(mid+down*6,0,mid-down*6,0),"Reject walk through slope")
		check(not ray(mid,2,mid+right*4,2),"Inclined handrail")
		check(ray(mid-down*3,0,mid-down*3+right*4,0),"Under the high end of a ramp")
		check(not ray(mid+down*3,0,mid+down*3+right*4,0),"Low ramp underside")
		stairs.level.rails=false
		prepare([stairs])
		check(ray(mid,2,mid+right*4,2),"Handrail removal")
	var bridge=piece("bridge",Vector2.ZERO,4)
	prepare([bridge])
	check(ray(Vector2.LEFT*6,0,Vector2.RIGHT*6,0),"Under bridge at street level")
	check(not ray(Vector2.LEFT*6,4,Vector2.RIGHT*6,4),"Guard rails at deck level")
	check(ray(Vector2.UP*6,4,Vector2.DOWN*6,4),"Across bridge")
	check(not ray(Vector2.LEFT*6,2.3,Vector2.RIGHT*6,2.3),"Insufficient overhead clearance")
	prepare([piece("room",Vector2.ZERO,0)],1.2)
	check(not ray(Vector2.ZERO,0,Vector2.DOWN*6,0),"Authored clearance can close a narrow exit")
	var house=prop("building",Vector2.ZERO,4,90)
	house.building={"doors":["front"]}
	prepare([house])
	check(ray(Vector2.ZERO,4,Vector2.RIGHT*8,4),"Older building front")
	check(not ray(Vector2.ZERO,4,Vector2.LEFT*8,4),"Older building back")
	check(not ray(Vector2.ZERO,5,Vector2.RIGHT*8,5),"Older building header")

func gates():
	var gate=prop("portal",Vector2.ZERO,4)
	gate.requires={"flags":{"ready":true}}
	gate.to="main"
	gate.arrival=[0,9]
	prepare([gate])
	var a=Vector2.UP*3
	var b=Vector2.DOWN*3
	check(not ray(a,4,b,4),"Gate requires flag")
	check(ray(a,0,b,0),"Street below gate stays clear")
	state.data.flags.ready=true
	check(ray(a,4,b,4),"Gate can open without reindexing")
	check(not ray(a+Vector2.RIGHT,4,b+Vector2.RIGHT,4),"Open gate still has posts")
	check(not ray(a,5.6,b,5.6),"Open gate still has a lintel")
	state.data.flags.ready=false
	check(not ray(a,4,b,4),"Reclosing a conditional gate")

func cutouts():
	var mesh=Atelier.recipe("assembly",1,"lagoon")
	mesh.size=[3,3,0.4]
	mesh.design.title="Walkthrough"
	mesh.design.parts=[
		{"name":"Post","shape":"box","channel":"body","at":[-1.25,1.5,0],"size":[0.5,3,0.4],"copies":2,"step":[2.5,0,0]},
		{"name":"Head","shape":"box","channel":"accent","at":[0,2.75,0],"size":[3,0.5,0.4]}]
	mesh.collision={"mode":"fitted","level":2}
	var prop_mesh=prop("box",Vector2.ZERO,4,90)
	prop_mesh.mesh=mesh
	prepare([prop_mesh])
	check(ray(Vector2.LEFT*3,4,Vector2.RIGHT*3,4),"Fitted arch opening")
	check(not ray(Vector2.LEFT*3,5,Vector2.RIGHT*3,5),"Fitted lintel")
	check(not ray(Vector2.LEFT*3+Vector2.DOWN,4,Vector2.RIGHT*3+Vector2.DOWN,4),"Fitted post")
	mesh.erase("collision")
	prepare([prop_mesh])
	check(not ray(Vector2.LEFT*3,4,Vector2.RIGHT*3,4),"Bounds collision closes arch")

func terrain():
	var cfg={"biome":"meadow","features":[{"id":"hill","kind":"hill","height":4,"pos":[0,0],"radius":2}]}
	prepare([],0.45,cfg)
	check(not ray(Vector2.LEFT*8,0,Vector2.RIGHT*8,0),"Reject terrain penetration between clear endpoints")
	check(ray(Vector2.LEFT*8,4,Vector2.RIGHT*8,4),"Pass over terrain")
	check(ray(Vector2.LEFT,2,Vector2.ZERO,4),"Reach hilltop along heightfield edge")
	check(not ray(Vector2(-1,0),2,Vector2(0,-1),2),"Detect a diagonal ridge within a single cell")
	check(not ray(Vector2(0,0),NAN,Vector2(0,0),0),"Malformed altitude")
	check(not ray(Vector2(80,0),4,Vector2.ZERO,4),"Out of bounds")
	check(not sweep.clear("unknown",Vector2.ZERO,0,Vector2.ZERO,0),"Unknown space")

func seams():
	for angle in [0,45,-90,180]:
		var front=Vector2.DOWN.rotated(-deg_to_rad(angle))
		var mid=Vector2(3,2)
		var ramp=piece("ramp",mid,0,angle)
		var room=piece("room",mid-front*8,0,angle)
		room.level.roof=false
		room.level.doors=[]
		var deck=piece("deck",mid-front*8,4,angle)
		prepare([ramp,room,deck])
		var bottom=mid+front*4
		var top=mid-front*4
		check(ray(bottom,0,top,4),"Ascend onto deck flush with room")
		check(ray(top,4,bottom,0),"Descend from deck flush with room")
		check(ray(top+front*0.2,3.9,top+front*0.2,3.9),"Upper ramp near supporting wall")
		check(not ray(top-front*0.1,3.99,top-front*0.1,3.99),"Wall remains solid immediately below deck")
		room.level.rise=4.1
		prepare([ramp,room,deck])
		check(not ray(bottom,0,top,4),"Overhanging wall at ramp exit")

func spatial_index():
	# Compare the bin traversal with exhaustive sweeps, including rays on
	# cell boundaries and zero-length components, in both directions.
	var rng=RandomNumberGenerator.new()
	rng.seed=84353
	var props=[]
	for i in 80:
		var pos=Vector2(rng.randf_range(-30,30),rng.randf_range(-30,30))
		props.append(prop("box" if i%3==0 else "wall",pos,rng.randf_range(0,10),rng.randf_range(-180,180)))
	prepare(props)
	var solids={}
	for cell in sweep._cells.main.values():
		for shape in cell:solids[shape]=true
	var hits=0
	for i in 300:
		var a=Vector2(rng.randf_range(-38,38),rng.randf_range(-38,38))
		var b=Vector2(rng.randf_range(-38,38),rng.randf_range(-38,38))
		var y=rng.randf_range(0,12)
		var h=rng.randf_range(0,12)
		if i%5==0:a=a.snapped(Vector2(8,8))
		if i%3==0:b.x=a.x
		if i%4==0:b.y=a.y
		if i%2==0:h=y
		var expected=true
		for shape in solids:
			if shape.intersects(a,y,b,h):
				expected=false
				hits+=1
				break
		check(ray(a,y,b,h)==expected,"Index sweep "+str(i))
		check(ray(b,h,a,y)==expected,"Index reverse sweep "+str(i))
	check(hits>0 and hits<300,"Index exercises both outcomes")

func _init():
	seams()
	spatial_index()
	shapes()
	floors()
	gates()
	cutouts()
	terrain()
	print("Floor clearance · %d checks, %d failures"%[checks,failures])
	quit(int(failures>0))
