extends SceneTree
## Test whole proposals, including blank project preservation, references and
## collection snapshots. Every rejection must leave the source data identical.
const W=preload("res://addons/grove/workspace.gd")
const English=preload("res://addons/grove/english.gd")
const Brief=preload("res://addons/grove/brief.gd")
const Atelier=preload("res://runtime/atelier.gd")
const Migration=preload("res://runtime/migration.gd")
const START="Create a design named Orbit sized (2, 2, 2) at (-6, 0) with seed 3 and lagoon palette."
const STAND="Add a trim box named Stand to Orbit at (0, 0, 0) sized (1, 0.2, 1) with bevel 0.04."
const FORM="""Add a body rod named Stem to Orbit from (0, 0, 0) to (0, 1.6, 0) with radius 0.10 and tip 0.05.
Add a dark ball named Base to Orbit at (0, 0.28, 0) sized (0.8, 0.5, 0.8) rotated (0, 15, 0) relative to Stand varying 10 percent.
Add an accent ring named Rim to Orbit at (0, 0.7, 0) around y with radius 0.65 and tube 0.04 relative to Stem.
Add a light ball named Dots to Orbit at (0.65, 0, 0) sized (0.14, 0.14, 0.14) relative to Rim near only repeat 6 times around y at (0, 0, 0).
Add an accent box named Keys to Orbit at (-0.24, 0.09, 0.39) sized (0.10, 0.08, 0.10) mid and near repeat 3 times by (0.24, 0, 0)."""
const COPY="Create 12 copies of Orbit named Moons at (0, 0) in 4 columns spaced 3 meters with seed 8."
const FOCUS={"table":"props","id":"orbit","single_object":true}
var checks=0
var failures=0

func expect(ok:bool,label:String)->bool:
	checks+=1
	if not ok:
		printerr("FAILED: ",label)
		failures+=1
	return ok

func edit(w:Dictionary,request:String,focus:Dictionary={})->Dictionary:
	return W.apply(w,English.plan(request,w,focus))

func accept(w:Dictionary,request:String,focus:Dictionary={})->Dictionary:
	var result=edit(w,request,focus)
	expect(result.has("world"),"Apply · "+result.get("error","")+" · "+request.left(100))
	return result.get("world",{})

func reject(w:Dictionary,request:String,focus:Dictionary={}):
	var before=W.encode(w)
	var result=edit(w,request,focus)
	expect(result.has("error") and not result.get("error","").is_empty() and not result.has("world") and before==W.encode(w),"Refuse · "+request.left(120))

func create():
	var blank=W.blank()
	var request="\n".join([START,STAND,FORM])
	var w=accept(blank,request)
	if not w: return {}
	var brief=Brief.compile(request,blank)
	expect(brief.get("world")==w,"Brief and English agree · "+brief.get("error",""))
	var p=w.props.orbit
	var parts=p.mesh.design.parts
	expect(p.name=="Orbit" and p.pos==[-6.0,0.0] and p.mesh.design.title=="Orbit" and p.mesh.seed==3,"Object label, position, design and seed")
	expect(p.mesh.size==[2.0,2.0,2.0] and p.lod.near==10 and p.lod.far==30,"Size and LOD")
	if not expect(parts.size()==6,"Six named parts"):return {}
	expect(parts[0].bevel==0.04 and parts[0].channel=="trim" and parts[0].shape=="box","Beveled box")
	expect(parts[1].tip==0.05 and parts[1].radius==0.1 and parts[1].end[1]==1.6,"Tapered rod")
	expect(parts[2].anchor=="Stand" and parts[2].rotate[1]==15 and parts[2].vary==10,"Seeded anchor")
	expect(parts[3].axis=="y" and parts[3].tube==0.04 and parts[3].anchor=="Stem","Relative ring")
	expect(parts[4].copies==6 and parts[4].orbit.axis=="y" and parts[4].detail==2,"Circular array")
	expect(parts[5].copies==3 and parts[5].step[0]==0.24 and parts[5].detail==1,"Linear array")
	var reloaded=W.parse(W.encode(w))
	expect(W.verify(reloaded).has("world") and Migration.fingerprint(reloaded)==Migration.fingerprint(w),"Reopen")
	expect(blank.props.is_empty(),"Empty source")
	return reloaded

func part_edits(w):
	var request="""Rename part Stand of it to Plinth.
Move part Stem of it by (0.1, 0.2, 0).
Move part Base of it to (0, 0.4, 0).
Rotate part Base of it by (0, 30, 0).
Resize part Plinth of it to (1, .25, 1).
Set the radius of part Stem of it to 0.12.
Set the channel of part Base of it to light.
Set the axis of part Rim of it to z.
Set the variation of part Base of it to 20 percent.
Set the detail of part Dots of it to mid and near.
Repeat part Keys of it 5 times around x at (0, 0, 0)."""
	var focused=accept(w,request,FOCUS)
	if not focused: return
	var parts=focused.props.orbit.mesh.design.parts
	expect(parts[0].name=="Plinth" and parts[0].size[1]==0.25 and parts[2].anchor=="Plinth","Stable anchor after rename")
	expect(parts[1].radius==0.12 and parts[1].start==[0.1,0.2,0.0] and parts[1].end==[0.1,1.8,0.0],"Both rod endpoints move")
	expect(parts[2].channel=="light" and parts[2].vary==20 and parts[2].rotate[1]==45 and parts[2].at[1]==0.4,"Shape and color edits")
	expect(parts[3].axis=="z" and parts[4].detail==1 and parts[5].orbit.axis=="x" and not parts[5].has("step"),"Change axis, visibility and array type")
	var second=accept(focused,"""Clear the repetition of part Keys of props.orbit.
Reset the anchor of part Base of Orbit.
Replace part Plinth of Orbit with a body ball at (0, 0, 0) sized (1, 0.2, 1).
Remove part Dots from Orbit.
Set the start of part Stem of Orbit to (0, 0, 0).
Set the end of part Stem of Orbit to (0, 2, 0).
Clear the tip of part Stem of Orbit.""")
	if not second:return
	var revised=second.props.orbit.mesh.design.parts
	expect(revised.size()==5 and revised[0].shape=="ball" and revised[0].name=="Plinth","Replace and delete")
	expect(not revised[4].has("copies") and not revised[4].has("orbit") and not revised[2].has("anchor"),"Clear optional settings")
	expect(not revised[1].has("tip") and revised[1].start[1]==0 and revised[1].end[1]==2,"Rod setters")
	expect(w.props.orbit.mesh.design.parts[0].name=="Stand","Original unchanged")

func copies(w):
	var batch=accept(w,COPY)
	if not batch:return
	expect(batch.props.size()==13 and batch.props.moons_12.pos==[9.0,6.0],"Grid extent")
	for i in 12:
		var mesh=batch.props["moons_"+str(i+1)].mesh
		expect(mesh.seed==8+i and mesh.slot==i+1 and mesh.collection=="Moons" and mesh.design==w.props.orbit.mesh.design,"Independent slot "+str(i+1))
	var changed=accept(batch,"""Lock the design of Moons 2.
Set the channel of part Stand of the Moons collection to light.
Give the Moons collection the dune palette.
Set the trim color of Moons 4 to #124578.
Set the seed of the Moons collection to 90.
Set the LOD distances of the Moons collection to 7 and 24 meters.
Move part Rim of Orbit by (0, 0.5, 0).""")
	if not changed:return
	expect(changed.props.moons_2.mesh.seed==91 and changed.props.moons_2.mesh.palette=="dune","Explicit edits reach locked members")
	expect(changed.props.moons_4.mesh.design.parts[0].channel=="light" and changed.props.moons_4.mesh.seed==93,"Reseeding keeps part edits")
	expect(batch.props.moons_4.mesh.design.parts[0].channel=="trim" and changed.props.orbit.mesh.design.parts[0].channel=="trim","Source and prior revision intact")
	var refreshed=accept(changed,"Copy the design of Orbit to the Moons collection.")
	if not refreshed:return
	expect(refreshed.props.moons_2!=changed.props.moons_2,"Refresh includes locked members")
	for i in 12:
		if i==1:continue
		var key="moons_"+str(i+1)
		var expected=changed.props[key].duplicate(true)
		expected.mesh.design=changed.props.orbit.mesh.design
		expect(refreshed.props[key]==expected,"Only parts and design title refresh · "+key)
	var connected=accept(refreshed,"""Add a console named Switch at (-4, 2).
Add a goal named Listen: use Switch.
Copy the design of Orbit to Switch.
Create a copy of Orbit named Solo at (-2, 4).""")
	if not connected:return
	expect(connected.props.switch.kind=="console" and connected.goals.has("listen") and connected.props.switch.mesh.design==connected.props.orbit.mesh.design,"Gameplay identity")
	expect(connected.props.solo.mesh.slot==0 and not connected.props.solo.mesh.collection and connected.props.solo.mesh.seed==3,"Standalone duplicate")
	accept(changed,"Move part Rim of Moons 2 to (0, 1, 0)")
	reject(changed,"Move part Rim of the Moons collection to (0, 1, 0)",FOCUS)
	reject(changed,"Remove part Keys from Moons 12\nRename part Keys of the Moons collection to Teeth")
	reject(changed,"Copy the design of Orbit to Moons 1",FOCUS)

func safeguards(w):
	accept(W.blank(),START)
	reject(w,COPY,FOCUS)
	for command in ["Rename part Stem of Orbit to BASE", "Set the channel of part Rim of Orbit to ultraviolet", "Set the end of part Stem of Orbit to (0, 0, 0)", "Rotate part Stem of Orbit to (0, 15, 0)", "Resize part Stand of Orbit to (0,1,1)", "Set the axis of part Rim of Orbit to q", "Set the variation of part Dots of Orbit to 46 percent", "Set the radius of part Rim of Orbit to 0.01", "Repeat part Keys of Orbit 2 times by (0,0,0)", "Repeat part Dots of Orbit 33 times around y at (0,0,0)", "Repeat part Rim of Orbit 32 times by (0, 1, 0)", "Add an accent ball named Hull to Orbit at (0,0,0) sized (1,1,1) with bevel 0.02", "Create 3 copies of Orbit named TooClose spaced 0.5 meters", "Create 2 copies of Orbit named TooHigh with seed 65535", "Create 65 copies of Orbit named TooMany", "Lock the design of Orbit\nRemove part Keys from Orbit", "Remove part Stem from Orbit", "Set the anchor of part Stem of Orbit to Rim", "Move part Stem of Orbit to (0, 2, 1)", "Add a body box named Spur to Orbit at (0,0,0) sized (1,1,1) with bevel 0.01 and bevel 0.02"]:
		accept(w,command)
	for command in ["Move part Missing of Orbit by (0, 1, 1)", "Add a dark box named Stand to Orbit at (1,1,1) sized (1,1,1)", "Create copies of Orbit named Unknown", "Add a cabinet named Cedar\nRemove part Stand from Cedar"]:
		reject(w,command)
	var single=accept(W.blank(),START+"\n"+STAND)
	if single:
		accept(single,"Remove part Stand from Orbit")
		accept(single,"Set the detail of part Stand of Orbit to near only")

func _initialize():
	var before=FileAccess.get_sha256(W.WORLD)
	var w=create()
	if w:
		part_edits(w)
		copies(w)
		safeguards(w)
	expect(FileAccess.get_sha256(W.WORLD)==before,"Active project untouched")
	print("Assembly English · %d checks, %d failures"%[checks,failures])
	quit(int(failures>0))
