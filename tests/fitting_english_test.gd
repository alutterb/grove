extends SceneTree
## Fitting and motion snapshots use the normal preview, validation and revision flow.
const English=preload("res://addons/grove/english.gd")
const Brief=preload("res://addons/grove/brief.gd")
const Store=preload("res://addons/grove/workspace.gd")

const CAST="""Disable combat, inventory, progression and journal.
Start in Main at (0, 5).
Add a console named Dial at (1, 2).
Add an actor named Ada at (3, 2).
Rig Ada as a tall mechanic.
Give Ada a measured gait.
Set Ada's body width to 115%.
Set her leg length to 96%.
Attach a teal lantern to Ada's left hand.
Have Ada wave with her right hand.
Set Ada's motion speed to 1.25x.
Set Ada's motion strength to 80%.
Add an actor named Ivo at (-3, 2).
Rig Ivo as a compact pilot.
Give Ivo a lively gesture.
Give Ivo simple detail.
Attach a blue hat to Ivo's head.
Enable foot placement for Ivo."""
const REFIT="""Retarget Ada's motion to it.
Set their motion hand to left.
Set their body width to 110%.
Set their leg ratio to 1.02.
Attach a gold baton to their right hand.
Set their accessory color to #34c4a8.
Give it full detail."""
const IVO={"table":"actors","id":"ivo"}
var checks=0
var failures=0

func check(ok:bool,what:String):
	checks+=1
	if not ok:
		printerr("FAILED ",what)
		failures+=1

func preview(base:Dictionary,request:String,focus:Dictionary={})->Dictionary:
	var before=base.duplicate(true)
	var result=Store.apply(base,English.plan(request,base,focus))
	check(result.has("world"),result.get("error","English"))
	var brief=Brief.compile(request.replace("\n"," "),base,focus)
	check(brief.has("world") and brief.world==result.get("world"),brief.get("error","Brief agrees with English"))
	check(before==base,"Preview must leave the source untouched")
	return result.get("world",{})

func undo(world:Dictionary,next:Dictionary):
	var path="user://grove-refit-%s.json"%Time.get_ticks_usec()
	check(Store.export_world(world,path)=="","Write original cast")
	var db=Store.new(path)
	check(db.open()=="" and db.world==world,"Load original cast")
	var previous=db.revision
	check(db.commit(next,previous)=="" and db.world==next,"Commit the refit in one revision")
	check(db.commit(world,previous)!="","Reject a stale preview")
	check(db.travel(true)=="" and db.world==world,"Undo restores all details, proportions and accessories")
	check(db.travel(false)=="" and db.world==next,"Redo restores the motion snapshot")
	check(db.open()=="" and db.world==next,"Reopen saved motion and attachments")
	for suffix in ["",".bak",".grove-tmp"]:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(path+suffix))

func rejected(world:Dictionary):
	var before=world.duplicate(true)
	for bad in ["Set Ada's body width to 126%", "Set Ada's leg length to 89%", "Set Ada's motion speed to 3.1x", "Set Ada's motion amount to 24%", "Attach a red baton to Ivo's back", "Attach a red hat to Ada's right hand", "Have Ada touch Dial with her left hand", "Have Ivo touch Dial with his right hand.\nAttach a baton to Ivo's right hand", "Attach a #123 lantern to Ada's left hand"]:
		var batch="Set Ada's body width to 98%.\n"+bad+"."
		check(Store.apply(world,English.plan(batch,world)).has("world"),"Apply "+bad)
		check(Brief.compile(batch,world).has("world") and world==before,"Preview leaves input alone: "+bad)
	for bad in ["Set Ivo's motion hand to left", "Give Ada translucent detail", "Retarget Ivo's motion to Ada", "Retarget Ada's motion to Dial", "Copy Nobody's motion to Ada", "Have Dial wave", "Have Ada wave with a third hand"]:
		var batch="Set Ada's body width to 98%.\n"+bad+"."
		check(Store.apply(world,English.plan(batch,world)).has("error"),"Reject before publication: "+bad)
		check(Brief.compile(batch,world).has("error") and world==before,"Failed brief is atomic: "+bad)
	check(English.plan("Set their leg length to 98%.",world,{"table":"props","id":"dial"}).has("error"),"Selection must be an actor")

func _init():
	var world=preview(Store.parse(Store.encode(Store.blank())),CAST)
	if world:
		check(not true in world.modules.values(),"No gameplay system required")
		var source=world.actors.ada.rig
		check(source.accessory=={"item":"lantern","socket":"left hand","color":"#238f88"},"Lantern and color")
		check(source.motion.source=={"body":"tall","height":1.94,"leg_ratio":0.96,"width":1.15},"Snapshot fitted body")
		check(world.actors.ivo.rig.detail=="simple" and world.actors.ivo.rig.accessory.item=="hat","Simplify the recipient")
		var candidate=preview(world,REFIT,IVO)
		if candidate:
			var diff=Store.compare(world,candidate)
			check(diff.size()==1 and diff[0].record=="actors.ivo" and diff[0].field=="rig","Only recipient rig changes")
			var rig=candidate.actors.ivo.rig
			check(rig.motion.source==source.motion.source and rig.motion.clip=="wave","Transfer source motion, independent of recipient fit")
			check(rig.motion.speed==1.25 and rig.motion.amount==0.8 and rig.motion.hand=="left" and source.motion.hand=="right","Copied parameters with independent handedness")
			check(rig.body=="compact" and rig.gesture=="lively" and rig.style=="pilot" and rig.feet,"Existing fit, styling and IK retained")
			check(rig.width==1.1 and rig.leg_ratio==1.02 and rig.detail=="full","Recipient refitted separately")
			check(rig.accessory=={"item":"baton","socket":"right hand","color":"#34c4a8"},"Replace and recolor one accessory")
			undo(world,candidate)
			var revised=Store.apply(candidate,English.plan("Delete Ada.",candidate))
			check(revised.has("world") and revised.world.actors.ivo.rig==rig,"Deleting source preserves copied motion")
			check(Brief.compile("Delete Ada.",candidate).has("world"),"Keep requested deletion")
			var cleared=preview(candidate,"Remove their accessory.\nReset their body width.\nReset their leg length.\nClear their motion.\nReset their detail.",IVO)
			if cleared: check(cleared.actors.ivo.rig=={"style":"pilot","body":"compact","gesture":"lively","feet":true},"Reset just the edited fields")
		for clip in ["wave","salute","point","bow"]:
			var alt=preview(world,"Have it "+clip+" with the left hand.\nCopy the motion from Ivo to Ada.\nAttach a brown pack to Ada’s back.",IVO)
			if alt:
				check(alt.actors.ada.rig.motion.clip==clip and alt.actors.ada.rig.motion.hand=="left" and alt.actors.ada.rig.accessory.item=="pack","Transfer "+clip+" and attach a pack")
		var off=preview(world,"Remove Ada's rig.\nRemove Ada's accessory.\nClear Ada's motion.")
		if off: check(not off.actors.ada.has("rig"),"Removing absent accessories preserves unrigged actors")
		rejected(world)
	print("Fitting English · ",checks," checks, ",failures," failures · preview, brief, snapshot, reset and undo")
	quit(1 if failures else 0)
