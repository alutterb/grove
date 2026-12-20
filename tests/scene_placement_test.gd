extends SceneTree
const Store=preload("res://addons/grove/workspace.gd")
const Placement=preload("res://addons/grove/scene_placement.gd")
var checks=0
var failures=0

func check(ok:bool,label:String):
	checks+=1
	if not ok:
		failures+=1
		printerr("FAILED: "+label)

func _init():
	var w=Store.blank()
	w.props.hall={"kind":"level","name":"Hall","zone":"main","pos":[0,0],"elevation":0,"yaw":45,
		"level":{"shape":"room","width":12,"depth":4,"rise":4}}
	var box={"kind":"box","name":"Crate","zone":"main","pos":[4,4]}
	w.props.crate=box
	var diff=[{"record":"props.crate","field":"pos"}]
	check(Placement.warnings(w,diff).is_empty(),"Free corner of a rotated room's bounding box")
	box.pos=[4,-4]
	check(Placement.warnings(w,diff)==["Crate overlaps room Hall."],"Rotated room interior")
	box.room_id="hall"
	check(Placement.warnings(w,diff).is_empty(),"Ignore the furnishing's own room")
	box.erase("room_id")
	box.zone="elsewhere"
	box.elevation=0
	check(Placement.warnings(w,diff).is_empty(),"Other zone")
	box.zone="main"
	box.elevation=4
	check(Placement.warnings(w,diff).is_empty(),"Separate floors")
	box.elevation=0
	box.pos=[0,0]
	check(Placement.warnings(w,[{"record":"props.crate","field":"color"}]).is_empty(),"No repeat warning for a color edit")
	w.props.hall.yaw=0
	box.pos=[7,0]
	box.box_size=[1,1,4]
	box.yaw=90
	check(not Placement.warnings(w,diff).is_empty(),"Rotated box reaches across wall")
	box.yaw=0
	box.scale=2
	check(Placement.warnings(w,diff).is_empty(),"Touching edges are not overlaps")
	box.scale=3
	check(not Placement.warnings(w,diff).is_empty(),"Scaled box footprint crosses wall")
	var second=w.props.hall.duplicate(true)
	second.name="Lab"
	second.pos=[11,3]
	w.props.lab=second
	var rooms=[{"record":"props.lab","field":"Add"},{"record":"props.hall","field":"level"}]
	check(Placement.warnings(w,rooms).size()==1,"One warning for an overlapping room pair")
	second.pos=[12,3]
	check(Placement.warnings(w,rooms).is_empty(),"Neighboring rooms share one edge")
	w.props.hall.level.width=64
	w.props.hall.level.depth=64
	var spot=Placement.free_spot(w,"main",Vector2.ZERO,45)
	check(spot.is_finite() and maxf(absf(spot.x),absf(spot.y))>32.5,"Search beyond a large room")
	check(Placement.free_spot(w,"main",Vector2.ZERO,5)==Vector2.INF,"No fallback inside a full site")
	print("Scene placement · %d checks, %d failures"%[checks,failures])
	quit(int(failures>0))
