extends SceneTree

const Review=preload("res://addons/grove/change_review.gd")
const Store=preload("res://addons/grove/workspace.gd")
const English=preload("res://addons/grove/english.gd")
var checks=0
var failures=0

func check(ok:bool,label:String):
	checks+=1
	if not ok:
		failures+=1
		printerr("FAILED: "+label)

func _init():
	var w=Store.blank()
	w.props.block={"name":"Object 1","kind":"box","pos":[0,0],"zone":"main","box_size":[2.44,1.56,1]}
	var request="Turn this cube into an orbital research lab named Horizon with two machines and a desk."
	var ops=English.plan(request,w,{"table":"props","id":"block"}).ops
	var original=ops.duplicate(true)
	var shell="Turn Object 1 into room Horizon (2.44 × 1 m, 1.56 m high)"
	check(Review.lines([]).is_empty(),"No operations yet")
	check(Review.lines(ops.slice(0,1),w)==PackedStringArray([shell]),"Shell before furnishings arrive")
	check(Review.lines(ops.slice(0,2)+[null,{"op":"put","id":"partial"}],w)[0]==shell+" with Machine","Partial trailing operation")
	var summary=Review.lines(ops,w)
	check(summary.size()==1 and summary[0]==shell+" with Machine, Machine 2, Desk","Group the actual named objects")
	check(Review.lines(ops)[0].begins_with("Turn Block into room Horizon"),"Streaming without a saved world")
	var draft=Store.apply(w,{"ops":ops}).world
	var diff=Store.compare(w,draft)
	check(Review.describe(w,diff).text==summary[0],"Preview and operation summaries agree")
	check(Review.describe(w,diff).label=="Room Horizon","Short history label")
	check(ops==original and w.props.size()==1,"Formatting does not apply or edit operations")
	var mixed=[{"op":"project","value":{"title":"Visitors"}},{"op":"patch","table":"props","id":"block","value":{"pos":[1,2]}},{"op":"remove","table":"props","id":"block"}]
	check(Review.lines(mixed,w)==PackedStringArray(["Name the game Visitors","Move Object 1 to X 1.00 m, Z 2.00 m","Remove Object 1"]),"Other operations")
	mixed[1].value={"finish":{"pattern":"copper","metallic":0.38}}
	check(Review.lines(mixed,w)[1]=="Give Object 1 a copper finish","Describe the finish without its JSON")
	mixed[1].value={"pos":[1]}
	check(Review.lines(mixed,w)[1]=="Change position on Object 1","Wait for both coordinates")
	check(Review.lines([ops[1]],w)[0]=="Add Machine","Orphan child remains visible")
	check(Review.lines([{"op":"patch","table":"props","id":"block","value":{"level":{"shape":"room","width":null}}}],w).size()==1,"Incomplete dimensions")
	check(Review.detail([1.0700001716,19.3999996185])=="1.07, 19.40","Two decimal places")
	print("Change review · %d checks, %d failures"%[checks,failures])
	quit(int(failures>0))
