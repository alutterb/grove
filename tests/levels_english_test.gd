extends SceneTree
const English=preload("res://addons/grove/english.gd")
const Brief=preload("res://addons/grove/brief.gd")
const Model=preload("res://addons/grove/model.gd")
const Store=preload("res://addons/grove/workspace.gd")
const Levels=preload("res://runtime/levels.gd")
const DESIGN="""Build a 10 by 8 gallery room named Atrium in Main at (0, -8) at elevation 4.
Build a 4 by 8 staircase named Approach at (0, 0) from elevation 0 to 4 facing north.
Build a 4 by 10 footbridge named Span at (0, -17) at elevation 4 facing north.
Stack a room named Loft above Atrium.
Add a lantern named Star at (1, 0) at elevation 4.
Move Star onto Loft at (2, -7).
Build a 6 by 9 tunnel named Passage at (16, -8) at elevation 0.
Build a 4 by 12 ramp named Up at (20, 5) from elevation 4 to 8 facing east.
Build a 4 by 5 deck named Landing at (28, 5) at elevation 8.
Start in Main at (0, 7) at elevation 0."""
const TOWER="Build a five-story lodge building named Ray at (0, 0)."
const SCOPE={"table":"props","id":"loft"}
var checks=0
var failures=0

class Stub:
	extends "res://addons/grove/model.gd"
	var replies=[]
	var query=""
	func _ask(_cfg:Dictionary,_model:String,text:String)->Dictionary:
		query=text
		return {"raw":JSON.stringify(replies.pop_front())}

func _init():call_deferred("_run")

func check(ok:bool,label:String):
	checks+=1
	if not ok:
		failures+=1
		printerr("FAILED ",label)

func edit(w:Dictionary,s:String,scope:Dictionary={})->Dictionary:
	var plan=English.plan(s,w,scope)
	return plan if plan.has("error") else Store.apply(w,plan)

func world(w:Dictionary,s:String,scope:Dictionary={})->Dictionary:
	var out=edit(w,s,scope)
	check(out.has("world"),str(out.get("error","Compiled "+s.left(64))))
	return out.get("world",{})

func _author(w:Dictionary):
	var result=Brief.compile(DESIGN,Store.blank())
	check(result.get("world")==w,"English and Brief agree")
	check(result.get("tasks",[]).size()==1 and result.tasks[0].role=="structures","Specialist owns level and elevation edits")
	check(w.spawn_elevation==0 and w.spawn==[0.0,7.0],"World zero is a literal altitude")
	check(w.props.star.elevation==8 and w.props.star.pos==[2.0,-7.0],"Place object on upper story")
	check(w.props.loft.level.style=="gallery" and w.props.loft.level.roof and not w.props.atrium.level.roof,"Stack shares footprint and has one roof")
	check(w.props.approach.level.shape=="stairs" and w.props.span.level.shape=="bridge","Walkable vocabulary")
	check(w.props.up.yaw==-90 and Levels.height_at(w.props.up,Vector2(26,5))==8,"Facing east leads uphill")
	var changed=world(w,"""Resize it to 14 by 12.
Set the rise of it to 5.
Set the style of it to workshop.
Disable windows on it.
Disable roof on it.
Give it front and back doors.
Add a right door to it.
Remove the back door from it.
Rotate it to 90 degrees.
Paint it #a06bde.
Copy Loft as Twin at (22, 16) at elevation 0.
Set the style of Twin to lodge.
Set the depth of Twin to 10.
Set the width of Twin to 8.
Give Twin no doors.
Disable rails on Approach.
Enable rails on Landing.
Set the shape of Landing to footbridge.
Set the elevation of Star to 0.
Reset the elevation of Star.
Reset the spawn elevation.""",SCOPE)
	if changed:
		var p=changed.props.loft
		check(p.yaw==90 and p.color=="#a06bde" and p.level.style=="workshop","Targeted visual edits")
		check(p.level.rise==5 and p.level.width==14 and p.level.depth==12,"Targeted dimensions")
		check(p.level.doors==["front","right"] and not p.level.windows and not p.level.roof,"Structural edits retain geometry")
		var twin=changed.props.twin
		check(twin.level.style=="lodge" and twin.level.doors==[] and twin.level.width==8 and twin.level.depth==10 and twin.elevation==0 and twin.yaw==90,"Copy is independent")
		check(not changed.props.approach.level.rails and changed.props.landing.level.rails and changed.props.landing.level.shape=="bridge","Rail and shape controls")
		check(not changed.has("spawn_elevation") and not changed.props.star.has("elevation"),"Reset restores ground sampling")
	var portal=world(w,"""Add a portal named Gate at (1, -5) to Main at (2, -8).
Set the elevation of Gate to 4.
Set the arrival elevation of Gate to 8.
Set the spawn elevation to 4.
Move Star to (1, -7) at elevation 0.""")
	if portal:
		check(portal.props.gate.elevation==4 and portal.props.gate.arrival_elevation==8 and portal.spawn_elevation==4,"Independent departure and arrival")
		check(portal.props.star.elevation==0,"Move an existing prop to world zero")
		var grounded=world(portal,"Reset the arrival elevation of Gate.")
		check(grounded and not grounded.props.gate.has("arrival_elevation") and grounded.props.gate.elevation==4,"Reset portal destination only")
	var old=world(Store.blank(),"""Build a lodge named Cabin at (1, -4) at elevation 4.
Disable windows on Cabin.
Add a bridge named Span at (0, 0).
Dig a basin named Pond at (12, 12) by 2 meters with radius 6.
Set the depth of Pond to 3 meters.""")
	if old:check(old.props.cabin.kind=="building" and old.props.cabin.elevation==4 and not old.props.cabin.building.windows and old.props.span.kind=="bridge","Compatible building, terrain and decorative bridge")
	for bad in ["Build a 2 by 2 room named Small at (0,0)","Set the rise of Approach to 7","Reset the elevation of Loft","Move Star onto Loft at (23,4)","Set the elevation of Star to 300","Set the arrival elevation of Star to 4","Stack a room named Loft above Atrium","Copy Loft as Loft at (4,4)","Build a 13-story building named Tall at (0,0)","Add an enemy named Kai at (1,1) at elevation 3","Connect Landing to Atrium with a ramp named Long"]:
		check(edit(w,bad).has("error"),"Reject "+bad)

func _tower():
	var w=world(Store.blank(),TOWER)
	if not w:return
	check(w.props.size()==22 and w.props.ray_5.elevation==16 and w.props.ray_5.level.roof,"Five stories and four independent flights")
	for i in 4:
		var num=str(i+1)
		var lower=w.props["ray_"+num]
		var upper=w.props["ray_"+str(i+2)]
		var stairs=w.props["ray_stairs_"+num]
		var bridge=w.props["ray_bridge_"+num]
		check(lower.level.style=="lodge" and not lower.level.roof and Levels.SIDES[(i+1)%4] in upper.level.doors,"Aligned door "+num)
		check(stairs.elevation==4*i and stairs.yaw==90*i-90 and bridge.yaw==90*i and bridge.elevation==upper.elevation,"Exterior run "+num)
	var changed=world(w,"Give Ray 5 front and left doors.")
	check(changed and changed.props.ray_4==w.props.ray_4 and changed.props.ray_5.level.doors==["front","left"],"Edit one room independently")

func _connect():
	var text="""Build an 8 by 8 room named Low at (-8, 0).
Build a 4 by 4 deck named High at (6, 0) at elevation 4.
Connect High to Low with a ramp named Climb.
Copy High as Far at (6, -16).
Connect High to Far with a footbridge named Walk."""
	var w=world(Store.blank(),text)
	if not w:return
	var p=w.props.climb
	check(p.pos==[0.0,0.0] and p.level.depth==8 and p.elevation==0 and p.level.rise==4 and p.yaw==-90,"Connect unequal footprints from low to high")
	check("right" in w.props.low.level.doors and not w.props.high.level.rails,"Open endpoints")
	check(w.props.walk.level.shape=="bridge" and w.props.walk.level.depth==12,"Connect equal elevations")
	check(Brief.compile(text,Store.blank()).get("world")==w,"Brief distinguishes physical connectors from zone routes")

func _model(w:Dictionary):
	for s in [TOWER,"Build a ramp","Add a footbridge","Set the spawn elevation to 3","Stack a room named Loft above Hall"]:
		check(Model.role_for(s)=="structures","Auto role "+s)
	check(Model.role_for("Disable windows on it",SCOPE,w)=="structures","Selection routes by record kind")
	check(Model.role_for("Disable windows on it",SCOPE)=="architecture","Preserve two-argument fallback")
	check(Model.role_for('Make it say "use the ramp"',SCOPE,w)=="writing","Quote stays inert")
	var prompt=Model.prompt(TOWER,Store.blank(),{})
	check('"commands"' in prompt and "lodge" in prompt and TOWER in prompt,"External command contract")
	var reply=Store.parse('{"commands":["Build a five-story lodge building named Ray at (0, 0).","Set the style of Ray 5 to gallery."]}')
	var plan=Model.structure_plan(reply,Store.blank())
	check(plan.get("ops",[]).size()==23 and Store.apply(Store.blank(),plan).has("world"),"External JSON compiles to editable records")
	check(Model.structure_plan(plan,Store.blank())==plan,"Ordinary ops accepted")
	for bad in [{},{"commands":[]},{"commands":[null]},{"command":"Add a zone named Unrelated"},{"ops":[{"op":"project","value":{"title":"Renamed"}}]},{"command":TOWER,"ops":[]}]:
		check(Model.structure_plan(bad,w).has("error"),"Reject malformed or unrelated replies")
	var stub=Stub.new()
	root.add_child(stub)
	stub.replies=[{"command":"Disable windows on it."},{"command":TOWER},{"command":"Set the spawn elevation to 4."}]
	var answer=await stub.request("Take out its windows",w,SCOPE)
	check(answer==English.plan("Disable windows on it.",w,SCOPE) and "commands" in stub.query,"Local response follows the same compiler")
	var team=await Brief.team("@structures new: Design five floors.\n@structures world: Start four meters up.",Store.blank(),{},stub)
	check(team.has("world") and team.world.props.size()==22 and team.world.spawn_elevation==4,"Team uses selected specialist for new geometry and spawn")
	stub.queue_free()

func _run():
	var empty=Store.blank()
	var w=world(empty,DESIGN)
	check(empty.props.is_empty(),"Plans never mutate the original")
	if w:
		_author(w)
		_tower()
		_connect()
		await _model(w)
	print("Walkable structure language · %d checks, %d failures"%[checks,failures])
	quit(1 if failures else 0)
