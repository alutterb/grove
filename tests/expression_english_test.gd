extends SceneTree
## Actor defaults and per-line direction must survive localization, including
## a conditional change of speaker, without modifying the script or the voice.
const English=preload("res://addons/grove/english.gd")
const Brief=preload("res://addons/grove/brief.gd")
const Store=preload("res://addons/grove/workspace.gd")
const State=preload("res://runtime/state.gd")
const Speech=preload("res://runtime/speech.gd")
const Expressions=preload("res://runtime/expressions.gd")
const ACTOR={"table":"actors","id":"ada"}
const LINE={"table":"dialogue","id":"welcome"}
const SCRIPT="""Disable combat, journal, progression and inventory.
Add an actor named Ada at (0, 2).
Rig Ada as a tall traveler.
Give Ada a bright voice.
Add an actor named Ivo at (-2, 2).
Rig Ivo as a compact mechanic.
Give Ivo a deep voice.
Add an actor named Pat at (3, 2).
Add a console named Switch at (1, -1).
Add a line named Welcome for Ada: "Make Ivo look angry.".
Add a choice "Switch" to Welcome if ready is false then set ready true -> Welcome.
Add a choice "Okay" to Welcome.
Add variant Answer to Welcome spoken by Ivo when ready is true: "I am ready.".
Set dialogue language to es-MX.
Translate Welcome into es as "Haz que Ivo se vea enojado.".
Translate variant Answer of Welcome into es as "Estoy listo." """
const DIRECTION="""Make Ada look curious.
Make Ivo look happy at 80 percent.
Give Welcome a worried expression.
Set Welcome’s expression intensity to 40 percent."""
var checks=0
var failures=0

func check(ok:bool,why:String):
	checks+=1
	if not ok:
		failures+=1
		printerr("FAILED: "+why)

func preview(world:Dictionary,prompt:String,scope:Dictionary={})->Dictionary:
	var before=world.duplicate(true)
	var english=Store.apply(world,English.plan(prompt,world,scope))
	check(english.has("world"),english.get("error","English")+" · "+prompt.left(60))
	var brief=Brief.compile(prompt.replace("\n"," "),world,scope)
	check(brief.has("world") and brief.get("world")==english.get("world"),brief.get("error","Brief equals English")+" · "+prompt.left(60))
	check(world==before,"Preview leaves original intact")
	return english.get("world",{})

func branches(w:Dictionary,base:Dictionary):
	var state=State.new()
	state.reset(w)
	var row=Expressions.Locales.resolve(w,"welcome",state)
	check(row.speaker=="ada" and row.text=="Haz que Ivo se vea enojado.","Base translated script is unchanged")
	check(row.expression==w.dialogue.welcome.expression,"Localized line carries the same expression")
	check(Speech.describe(w,"welcome",state)==Speech.describe(base,"welcome",state),"Visual changes reuse the original speech")
	check(Expressions.resolve(w,"ada","welcome",state)=={"mood":"worried","intensity":0.4},"Speaker follows the line")
	check(Expressions.resolve(w,"ivo","welcome",state)=={"mood":"happy","intensity":0.8},"Listener keeps default")
	check(state.talk_to("ada")=="" and state.choose(0)=="" and state.data.flags.ready,"Change speakers through a dialogue choice")
	row=Expressions.Locales.resolve(w,"welcome",state)
	check(row.speaker=="ivo" and row.text=="Estoy listo.","Translated conditional line")
	check(Speech.describe(w,"welcome",state)==Speech.describe(base,"welcome",state),"Alternate recording is independent of direction")
	check(Expressions.resolve(w,"ivo","welcome",state).mood=="worried","Override follows the conditional speaker")
	check(Expressions.resolve(w,"ada","welcome",state).mood=="curious","Original speaker released")
	var posture=Expressions.resolve(w,"ivo")
	posture.mood="sad"
	check(Expressions.resolve(w,"ivo").mood=="happy","Pose editing cannot leak into the definition")
	var neutral=preview(w,"Set its expression to neutral.",LINE)
	if neutral:check(Expressions.resolve(neutral,"ada","welcome").mood=="neutral","Explicit neutral overrides the actor")
	var cleared=preview(w,"Clear the expression on this line.",LINE)
	if cleared:check(Expressions.resolve(cleared,"ivo","welcome",state).mood=="happy","Clearing inherits the current speaker's mood")

func edits(w:Dictionary):
	for mood in Expressions.MOODS:
		var result=preview(w,"Set their facial expression to "+mood+" at 60%.",ACTOR)
		if result:
			check(result.actors.ada.expression=={"mood":mood,"intensity":0.6},"Mood "+mood)
			check(result.dialogue==w.dialogue and result.actors.ivo==w.actors.ivo,"Selection isolation")
	for pair in [["Have her smile.","happy"],["Make him scowl.","angry"],["Make it look nervous.","worried"],
			["Give them a cheerful facial expression.","happy"],["Make this actor look startled.","surprised"],
			["Give the selected actor a puzzled expression.","curious"],["Make Ada frown.","sad"]]:
		var result=preview(w,pair[0],ACTOR)
		if result:check(result.actors.ada.expression=={"mood":pair[1],"intensity":1.0},"Alias and default "+pair[0])
	var zero=preview(w,"Set the expression intensity of Welcome to 0%.")
	if zero:check(zero.dialogue.welcome.expression.intensity==0.0,"Zero intensity")
	var restore=preview(w,"Clear Ada's expression.\nClear Welcome's expression.\nRemove Ada's rig.")
	if restore:check(not restore.actors.ada.has("rig") and not restore.dialogue.welcome.has("expression"),"Clear dependencies before removing the rig")
	var ambiguous=w.duplicate(true)
	ambiguous.actors.ada.name="Welcome"
	check(English.plan("Give Welcome a happy expression.",ambiguous).has("error"),"Ambiguous name")
	var exact=preview(ambiguous,"Give dialogue.welcome a happy expression at 0.75.")
	if exact:check(exact.dialogue.welcome.expression.intensity==0.75 and exact.actors==ambiguous.actors,"Explicit line ID disambiguates")

func invalid(w:Dictionary):
	var original=w.duplicate(true)
	for phrase in ["Make Pat look happy.", "Set the speaker of Welcome to Pat.", "Set the speaker of Welcome to Switch.", "Remove Ada's rig.", "Clear Ivo's expression.\nRemove Ivo's rig.", "Add variant Second to Welcome spoken by Pat when ready is false: \"Yes.\""]:
		var text="Make Ada look joyful.\n"+phrase
		check(Store.apply(w,English.plan(text,w)).has("world"),"Keep "+phrase)
		check(Brief.compile(text,w).has("world") and w==original,"Preview "+phrase)
	for phrase in ["Make Ada look ultraviolet.", "Set Welcome's expression intensity to 101%.", "Give Ada a worried expression at -1%.", "Make Ivo look sad at 1.1.", "Have Switch frown.", "Set the expression of Nobody to angry."]:
		var text="Make Ada look joyful.\n"+phrase
		check(Store.apply(w,English.plan(text,w)).has("error"),"Reject "+phrase)
		check(Brief.compile(text,w).has("error") and w==original,"Reject without committing "+phrase)
	for bad in [{},[],false,{"mood":"unknown"},{"mood":"happy","extra":false},{"mood":"sad","intensity":NAN},{"mood":"angry","intensity":INF},{"mood":"curious","intensity":true},{"mood":"happy","intensity":"0.8"}]:

		for ref in [ACTOR,LINE]:
			var broken=w.duplicate(true)
			broken[ref.table][ref.id].expression=bad
			check(Store.verify(broken).has("world"),"Keep custom "+ref.table+" expression")

	check(English.plan("Make this actor look happy.",w,LINE).has("error"),"Pronouns respect the selected record type")

func history(base:Dictionary,w:Dictionary):
	var path="user://faces-%s-%s.json"%[OS.get_process_id(),Time.get_ticks_usec()]
	check(Store.export_world(base,path)=="","Save initial cast")
	var db=Store.new(path)
	check(db.open()=="" and db.world==base,"Load the earlier cast")
	check(db.commit(w,db.revision)=="" and db.world==w,"Commit actor and line directions")
	check(db.travel(true)=="" and db.world==base,"Undo the complete edit")
	check(db.travel(false)=="" and db.world==w,"Redo the complete edit")
	check(db.open()=="" and db.world==w,"Reload persisted expression choices")
	for suffix in ["",".bak",".grove-tmp"]:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(path+suffix))

func _init():
	var base=preview(Store.parse(Store.encode(Store.blank())),SCRIPT)
	if base:
		check(not base.actors.ivo.has("expression") and base.dialogue.welcome.text=="Make Ivo look angry.","Quoted direction stays literal")
		check(Expressions.resolve(base,"ada")=={"mood":"neutral","intensity":1.0},"Older projects default to neutral")
		var world=preview(base,DIRECTION)
		if world:
			branches(world,base)
			edits(world)
			invalid(world)
			history(base,world)
	print("Expression English · %d checks, %d failures"%[checks,failures])
	quit(int(failures>0))
